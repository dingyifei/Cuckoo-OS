#import "GlassesLogProbe.h"
#import "GlassesLogGate.h"
#import "GlassesLogContract.h"
#import "CrashRecord.h"
#import "A2UIProbe.h"
#import "ProtocolContext.h"
#import "TIOConfirm.h"
#import "TIOKit.h"
#import "TIODesign.h"
#import "TIOLanguage.h"
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <CommonCrypto/CommonDigest.h>

// Developer › Crash record (C35). On a tap and a confirm, the phone sends the stock "log task" request once (business
// 11, PbMsg type 16), the way the RayNeo app asks for glasses logs. The glasses answer with an ACK naming a task, pack
// their logs into venus_<n>_log.tar.lz4 and send it; the stock receiver saves it under tmp/ShareFileRecevier. The ACK
// and the file events of that task never reach Flutter (GlassesLogGate). The archive is copied with its MD5 checked,
// read (CrashRecord.h), and deleted: only the crash record is kept, in this app's own folder. The original stays where
// the stock receiver put it; the stock SDK empties that folder at its next start. Nothing is uploaded, and nothing is
// sent to the glasses but the one request: the glasses' crash slot is only read, never cleared.

static NSString *const kChanged = @"TIOCrashRecordChanged";
static const NSUInteger kArchiveCopyMax = 64u << 20;
static const NSTimeInterval kRouteFresh = 120, kAckWait = 90, kRoundWait = 600, kStockQuiet = 120;

typedef NS_ENUM(NSInteger, TIOCrashPhase) { TIOCrashIdle, TIOCrashAsking, TIOCrashPreparing, TIOCrashReceiving, TIOCrashReading };

static NSDictionary *Route;                       // the stock sendMessage arguments, payload removed
static NSString *Device;
static NSTimeInterval RouteAt, StockTaskAt, Started;
static TIOCrashPhase Phase;
static NSString *Problem;                         // why the last fetch ended without a record
static NSDictionary *Record;                      // record.json
static BOOL Injecting;
static void *OwnCall;

#pragma mark Files

static NSURL *Directory(void) {
    NSURL *u = [[NSURL fileURLWithPath:NSHomeDirectory()] URLByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/CrashRecord" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:u withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0700} error:nil];
    [u setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    return u.URLByResolvingSymlinksInPath;
}
static NSURL *FileURL(NSString *name) { return [Directory() URLByAppendingPathComponent:name]; }
static BOOL WriteFile(NSString *name, NSData *data) {
    NSURL *u = FileURL(name);
    if (![data writeToURL:u options:NSDataWritingAtomic error:nil]) return NO;
    [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions: @0600, NSFileProtectionKey: NSFileProtectionCompleteUntilFirstUserAuthentication} ofItemAtPath:u.path error:nil];
    return YES;
}
static BOOL WriteJSON(NSString *name, NSDictionary *object) {
    NSData *b = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil];
    return b && WriteFile(name, b);
}
static NSDictionary *ReadJSON(NSString *name) {
    NSData *b = [NSData dataWithContentsOfURL:FileURL(name)];
    id o = b ? [NSJSONSerialization JSONObjectWithData:b options:0 error:nil] : nil;
    return [o isKindOfClass:NSDictionary.class] ? o : nil;
}
static NSString *SHA256Hex(NSData *b) {
    unsigned char h[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(b.bytes, (CC_LONG)b.length, h);
    NSMutableString *s = [NSMutableString new];
    for (unsigned i = 0; i < sizeof(h); i++) [s appendFormat:@"%02x", h[i]];
    return s;
}

#pragma mark Gate

static BOOL SaveGate(NSDictionary *snapshot) { return WriteJSON(@"gate.json", snapshot); }
static TIOGlassesLogGate *Gate(void) {
    static TIOGlassesLogGate *g;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        g = [[TIOGlassesLogGate alloc] initWithSnapshot:ReadJSON(@"gate.json")];
        // A round open at launch died with the last run: its transfer cannot finish now.
        if (g.roundOpen) [g closeWithPersist:^BOOL(NSDictionary *next) { return SaveGate(next); }];
        // An archive copy left by a run that ended while reading it holds the glasses' whole logs: it goes.
        NSFileManager *fm = NSFileManager.defaultManager;
        for (NSURL *u in [fm contentsOfDirectoryAtURL:Directory() includingPropertiesForKeys:nil options:0 error:nil])
            if ([u.lastPathComponent hasPrefix:@"research-"]) [fm removeItemAtURL:u error:nil];
    });
    return g;
}

#pragma mark Wire log

static void Note(NSString *kind, NSDictionary *fields) {
#if TIO_WIRE_LOG
    // Counts, codes and states only: never the text, the device, the task or a path.
    if (TIOWireLogActive()) TIOWireLogNativeNote([@"crashRecord." stringByAppendingString:kind], fields ?: @{});
#else
    (void)kind; (void)fields;
#endif
}

#pragma mark Flow (main queue)

static void Changed(void) { [NSNotificationCenter.defaultCenter postNotificationName:kChanged object:nil]; }

static void LoadRecord(void) { Record = ReadJSON(@"record.json"); }

// The whole record text (at most TIOCrashTextMaxBytes), for the full record page.
static NSString *FullText(void) {
    NSFileHandle *h = [NSFileHandle fileHandleForReadingFromURL:FileURL(@"glasses-crash-record.txt") error:nil];
    NSData *b = [h readDataUpToLength:TIOCrashTextMaxBytes error:nil];
    [h closeFile];
    return b ? ([[NSString alloc] initWithData:b encoding:NSUTF8StringEncoding] ?: TIOCrashText(b)) : nil;
}

static void Finish(NSString *problemKey, NSDictionary *fields) {
    if (Gate().roundOpen) [Gate() closeWithPersist:^BOOL(NSDictionary *next) { return SaveGate(next); }];
    Phase = TIOCrashIdle;
    Problem = problemKey ? TIOText(problemKey) : nil;
    if (problemKey) {
        NSMutableDictionary *f = [@{@"reason": problemKey} mutableCopy];
        if (fields) [f addEntriesFromDictionary:fields];
        Note(@"problem", f);
    }
    Changed();
}

// Copy the archive (its MD5 checked against the receiver's cache name), read it, keep the record, delete the copy.
static void Read(NSDictionary *candidate) {
    Phase = TIOCrashReading;
    Changed();
    NSDictionary *previous = Record;
    NSURL *dir = Directory(), *home = [NSURL fileURLWithPath:NSHomeDirectory()];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURL *copy = TIOGlassesLogCopy(candidate, home, dir, kArchiveCopyMax);
        NSData *archive = copy ? [NSData dataWithContentsOfURL:copy options:NSDataReadingMappedIfSafe error:nil] : nil;
        NSString *why = nil;
        NSDictionary *read = archive ? TIOCrashArchiveRead(archive, &why) : nil;
        NSUInteger archiveBytes = archive.length;
        archive = nil;
        if (copy) [NSFileManager.defaultManager removeItemAtURL:copy error:nil];
        NSMutableDictionary *saved = nil;
        BOOL wrote = NO;
        if (read) {
            saved = [@{@"result": read[@"result"], @"fetchedAt": @(NSDate.date.timeIntervalSince1970), @"members": read[@"members"] ?: @0} mutableCopy];
            for (NSString *k in @[@"name", @"time", @"why", @"textBytes", @"faultLines"]) if (read[k]) saved[k] = read[k];
            // The new file first (an atomic replace), then record.json, then the other kind's file: a failed or cut
            // save never leaves record.json naming a file that is gone.
            NSFileManager *fm = NSFileManager.defaultManager;
            if ([read[@"result"] isEqual:@"found"]) {
                NSData *text = [read[@"text"] dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
                saved[@"textSHA256"] = SHA256Hex(text);
                if ([previous[@"textSHA256"] isEqual:saved[@"textSHA256"]]) saved[@"same"] = @YES;
                wrote = WriteFile(@"glasses-crash-record.txt", text);
            } else if ([read[@"result"] isEqual:@"unreadable"]) {
                wrote = WriteFile(@"glasses-crash-record.lz4", read[@"record"]);
            } else {
                wrote = YES;
            }
            wrote = wrote && WriteJSON(@"record.json", saved);
            if (wrote && ![read[@"result"] isEqual:@"found"]) [fm removeItemAtURL:FileURL(@"glasses-crash-record.txt") error:nil];
            if (wrote && ![read[@"result"] isEqual:@"unreadable"]) [fm removeItemAtURL:FileURL(@"glasses-crash-record.lz4") error:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            Note(@"file", @{@"copied": @(copy != nil), @"bytes": @(archiveBytes)});
            if (!copy) { Finish(@"crashRecord.problem.copy", nil); return; }
            if (!read) { Finish(@"crashRecord.problem.archive", @{@"why": why ?: @""}); return; }
            if (!wrote) { Finish(@"crashRecord.problem.save", nil); return; }
            Note(@"read", @{@"result": saved[@"result"], @"members": saved[@"members"], @"textBytes": saved[@"textBytes"] ?: @0,
                            @"faultLines": @([saved[@"faultLines"] count]), @"same": saved[@"same"] ?: @NO});
            LoadRecord();
            Finish(nil, nil);
        });
    });
}

static void HandleDecision(NSDictionary *d) {
    if ([d[@"retired"] boolValue] || [d[@"awaitingAck"] boolValue]) return;
    if ([d[@"mismatch"] boolValue]) { Note(@"mismatch", nil); return; }
    NSDictionary *ack = d[@"ack"];
    if (ack) {
        NSNumber *status = ack[@"status"];
        BOOL task = [ack[@"taskID"] length] > 0;
        Note(@"ack", @{@"status": status ?: @-1, @"hasTask": @(task)});
        if ([status isEqual:@0] && task) { if (Phase == TIOCrashAsking) { Phase = TIOCrashPreparing; Changed(); } }
        else if ([status isEqual:@1]) { Finish(@"crashRecord.problem.busy", nil); return; }
        else if ([status isEqual:@4]) { Finish(@"crashRecord.problem.failed", nil); return; }
        else { Finish(@"crashRecord.problem.status", @{@"status": status ?: @-1}); return; }
    }
    if ([d[@"failed"] boolValue]) { Finish(@"crashRecord.problem.transfer", nil); return; }
    if (d[@"candidate"]) { Read(d[@"candidate"]); return; }
    if (!ack && Phase == TIOCrashPreparing) { Phase = TIOCrashReceiving; Changed(); }
}

/* RayNeo's connection is asked for at each send and never kept: it is there only while this feature may send. The route is that of the
 * last call seen, so it counts only while it names the glasses connected now. */
static id Connection(void) {
    return Device && [Device isEqual:TIOProtocolDevice()] ? TIOProtocolPlugin(TIOFeature_crashRecord) : nil;
}
static BOOL Ready(void) {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    return Connection() && Route && Device.length && UIApplication.sharedApplication.applicationState == UIApplicationStateActive && now - RouteAt >= 0 && now - RouteAt < kRouteFresh;
}
static BOOL Busy(void) { return Phase != TIOCrashIdle || Gate().roundOpen; }

static void Start(void) {
    if (Busy()) return;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (!Ready()) { Finish(@"crashRecord.problem.notReady", nil); return; }
    if (StockTaskAt > 0 && now - StockTaskAt < kStockQuiet) { Finish(@"crashRecord.problem.stock", nil); return; }
    id plugin = Connection();
    Class typed = NSClassFromString(@"FlutterStandardTypedData"), cls = NSClassFromString(@"FlutterMethodCall");
    SEL make = NSSelectorFromString(@"methodCallWithMethodName:arguments:"), bytes = NSSelectorFromString(@"typedDataWithBytes:"), handle = NSSelectorFromString(@"handleMethodCall:result:");
    if (![typed respondsToSelector:bytes] || ![cls respondsToSelector:make] || ![plugin respondsToSelector:handle]) { Finish(@"crashRecord.problem.notSent", nil); return; }
    NSString *device = Device;
    if (![Gate() beginForDevice:device persist:^BOOL(NSDictionary *next) { return SaveGate(next); }]) { Finish(@"crashRecord.problem.save", nil); return; }
    // The glasses read only the type; the JSON is the stock app's request, unchanged.
    uint32_t sequence = arc4random_uniform(0x3fffffff) + 1;
    NSData *packet = TIOA2UIPacket(16, sequence, @{@"cmd": @"start_log_task", @"payload": @{@"value": @0, @"mode": @0, @"data": @""}});
    NSMutableDictionary *args = [Route mutableCopy];
    args[@"businessId"] = @11;
    args[@"deviceId"] = device;
    args[@"payload"] = ((id (*)(id, SEL, id))objc_msgSend)(typed, bytes, packet);
    id call = ((id (*)(id, SEL, id, id))objc_msgSend)(cls, make, @"rayneonet_sendMessage", args);
    Started = now;
    NSTimeInterval round = Started;
    Phase = TIOCrashAsking;
    Problem = nil;
    Note(@"request", @{@"sequence": @(sequence)});
    Changed();
    Injecting = YES;
    OwnCall = (__bridge void *)call;
    @try {
        ((void (*)(id, SEL, id, id))objc_msgSend)(plugin, handle, call, [^(id r) {
            dispatch_async(dispatch_get_main_queue(), ^{
                // An unconfirmed send is not a failed one: the glasses may still answer. The 90 s wait decides.
                BOOL sent = [r isKindOfClass:NSDictionary.class] && [r[@"success"] isEqual:@YES];
                if (Started == round) Note(@"sent", @{@"confirmed": @(sent)});
            });
        } copy]);
    } @catch (NSException *e) {
        Finish(@"crashRecord.problem.notSent", nil);
    } @finally {
        Injecting = NO;
        OwnCall = NULL;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAckWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (Started == round && Phase == TIOCrashAsking) Finish(@"crashRecord.problem.noAnswer", nil);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRoundWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (Started == round && (Phase == TIOCrashPreparing || Phase == TIOCrashReceiving)) Finish(@"crashRecord.problem.timeout", nil);
    });
}

#pragma mark Hook entry points

void TIOGlassesLogObserveCall(id plugin, NSString *method, NSDictionary *args) {
    if (!NSThread.isMainThread || ![method isEqual:@"rayneonet_sendMessage"] || ![args[@"deviceId"] isKindOfClass:NSString.class] || ![args[@"businessId"] isKindOfClass:NSNumber.class]) return;
    if (Injecting) return;
    BOOL wasReady = Ready();
    (void)plugin;
    Device = args[@"deviceId"];
    NSMutableDictionary *r = [args mutableCopy];
    [r removeObjectForKey:@"payload"];
    Route = r;
    RouteAt = NSDate.date.timeIntervalSince1970;
    if ([args[@"businessId"] isEqual:@11]) {
        id p = args[@"payload"];
        NSData *bytes = [p isKindOfClass:NSData.class] ? p : nil;
        if (!bytes) { @try { id d = [p valueForKey:@"data"]; if ([d isKindOfClass:NSData.class]) bytes = d; } @catch (NSException *e) {} }
        if ([TIOA2UIDecode(bytes)[@"type"] isEqual:@16]) {
            // The RayNeo app asked for glasses logs itself: the next ACK answers it, not a fetch that got no answer.
            StockTaskAt = RouteAt;
            [Gate() stockRequestForDevice:Device persist:^BOOL(NSDictionary *next) { return SaveGate(next); }];
        }
    }
    if (!wasReady && Ready()) Changed();   // the Fetch row comes back
}

BOOL TIOGlassesLogBlockCall(id call) {
    if ((__bridge void *)call == OwnCall || (Injecting && NSThread.isMainThread)) return NO;   // our own request
    id args = nil, method = nil;
    @try { args = [call valueForKey:@"arguments"]; method = [call valueForKey:@"method"]; } @catch (NSException *e) { return NO; }
    if (![method isEqual:@"rayneonet_sendMessage"] || ![args isKindOfClass:NSDictionary.class] || ![args[@"businessId"] isEqual:@11]) return NO;
    id p = args[@"payload"];
    NSData *bytes = [p isKindOfClass:NSData.class] ? p : nil;
    if (!bytes) { @try { id d = [p valueForKey:@"data"]; if ([d isKindOfClass:NSData.class]) bytes = d; } @catch (NSException *e) {} }
    // While a fetch is open, a second log task from the RayNeo app would be refused by the glasses (busy) and could
    // take this round's ACK; it is held back.
    return [TIOA2UIDecode(bytes)[@"type"] isEqual:@16] && [Gate() ownsRequestForDevice:args[@"deviceId"]];
}

BOOL TIOGlassesLogConsumeEvent(NSDictionary *event) {
    // Decided here, before Flutter gets the event.
    NSDictionary *decision;
    TIOGlassesLogGate *g = Gate();
    @synchronized(g) {
        NSDictionary *before = g.snapshot;
        decision = [g accept:event];
        if (![decision[@"consume"] boolValue]) return NO;
        if (![before isEqual:g.snapshot]) SaveGate(g.snapshot);
    }
    dispatch_async(dispatch_get_main_queue(), ^{ HandleDecision(decision); });
    return YES;
}

#pragma mark Page

static NSString *StateWord(void) {
    switch (Phase) {
        case TIOCrashAsking: return TIOText(@"crashRecord.state.asking");
        case TIOCrashPreparing: return TIOText(@"crashRecord.state.preparing");
        case TIOCrashReceiving: return TIOText(@"crashRecord.state.receiving");
        case TIOCrashReading: return TIOText(@"crashRecord.state.reading");
        case TIOCrashIdle: break;
    }
    if (Problem) return TIOText(@"crashRecord.state.failed");
    NSString *result = Record[@"result"];
    if ([result isEqual:@"found"]) return TIOText(@"crashRecord.state.found");
    if ([result isEqual:@"none"]) return TIOText(@"crashRecord.state.none");
    if ([result isEqual:@"unreadable"]) return TIOText(@"crashRecord.state.unreadable");
    return TIOText(@"crashRecord.state.notFetched");
}

static NSString *StateDetail(void) {
    if (Phase != TIOCrashIdle) return nil;
    NSMutableArray *lines = [NSMutableArray new];
    if (Problem) [lines addObject:Problem];
    NSString *result = Record[@"result"];
    if ([Record[@"time"] isKindOfClass:NSString.class]) [lines addObject:[NSString stringWithFormat:TIOText(@"crashRecord.detail.time"), Record[@"time"]]];
    if ([result isEqual:@"none"]) [lines addObject:TIOText(@"crashRecord.detail.none")];
    if ([result isEqual:@"unreadable"] && [Record[@"why"] isKindOfClass:NSString.class]) [lines addObject:[NSString stringWithFormat:TIOText(@"crashRecord.detail.why"), Record[@"why"]]];
    if ([Record[@"fetchedAt"] isKindOfClass:NSNumber.class]) {
        NSDate *at = [NSDate dateWithTimeIntervalSince1970:[Record[@"fetchedAt"] doubleValue]];
        [lines addObject:[NSString stringWithFormat:TIOText(@"crashRecord.detail.fetched"), [NSDateFormatter localizedStringFromDate:at dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]]];
    }
    if ([Record[@"same"] boolValue]) [lines addObject:TIOText(@"crashRecord.detail.same")];
    return lines.count ? [lines componentsJoinedByString:@"\n"] : nil;
}

static NSURL *ShareFile(void) {
    NSString *result = Record[@"result"];
    NSString *name = [result isEqual:@"found"] ? @"glasses-crash-record.txt" : [result isEqual:@"unreadable"] ? @"glasses-crash-record.lz4" : nil;
    NSURL *u = name ? FileURL(name) : nil;
    return u && [NSFileManager.defaultManager fileExistsAtPath:u.path] ? u : nil;
}

// The whole record, in a scrolling text view that lays out only what is on screen.
@interface TIOCrashRecordTextPage : UIViewController
@end

@implementation TIOCrashRecordTextPage
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = TIOText(@"crashRecord.fullText");
    UITextView *t = [[UITextView alloc] initWithFrame:self.view.bounds];
    t.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    t.editable = NO;
    t.font = TIODesignMonospacedDigitFont(TIODesignTextStyleFootnote);
    t.adjustsFontForContentSizeCategory = YES;
    t.textColor = TIODesignColor(TIODesignColorLabel);
    t.backgroundColor = TIODesignColor(TIODesignColorBg);
    t.textContainerInset = UIEdgeInsetsMake(16, 16, 16, 16);
    t.accessibilityIdentifier = @"crash-record-text";
    t.text = FullText() ?: @"";
    [self.view addSubview:t];
}
@end

@interface TIOCrashRecordPage : UITableViewController
@end

@implementation TIOCrashRecordPage
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = TIOText(@"hub.row.glassesLog");
    TIOAttachInfo(self, TIOText(@"hub.row.glassesLog"), TIOText(@"crashRecord.info"));
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:kChanged object:nil];
    (void)Gate();
    if (Phase == TIOCrashIdle) LoadRecord();
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self.tableView reloadData]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)refresh { [self.tableView reloadData]; }

- (NSArray<NSString *> *)sections {
    NSMutableArray *s = [@[@"record"] mutableCopy];
    if (Phase == TIOCrashIdle && ShareFile()) [s addObject:@"share"];
    if (Phase == TIOCrashIdle && [Record[@"result"] isEqual:@"found"]) [s addObjectsFromArray:@[@"faults", @"text"]];
    return s;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)v { return (NSInteger)self.sections.count; }
- (NSInteger)tableView:(UITableView *)v numberOfRowsInSection:(NSInteger)s { return [self.sections[(NSUInteger)s] isEqual:@"record"] ? 2 : 1; }
- (NSString *)tableView:(UITableView *)v titleForHeaderInSection:(NSInteger)s {
    NSString *k = self.sections[(NSUInteger)s];
    if ([k isEqual:@"faults"]) return TIOText(@"crashRecord.faultLines");
    return nil;
}
- (NSString *)tableView:(UITableView *)v titleForFooterInSection:(NSInteger)s {
    return [self.sections[(NSUInteger)s] isEqual:@"record"] ? TIOText(@"crashRecord.footer") : nil;
}

- (UITableViewCell *)textCell:(NSString *)text identifier:(NSString *)identifier {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    c.accessibilityIdentifier = identifier;
    // One selectable block: long lines wrap; select or long-press to copy.
    UITextView *t = [UITextView new];
    t.translatesAutoresizingMaskIntoConstraints = NO;
    t.editable = NO; t.selectable = YES; t.scrollEnabled = NO;
    t.backgroundColor = UIColor.clearColor;
    t.font = TIODesignMonospacedDigitFont(TIODesignTextStyleFootnote);
    t.adjustsFontForContentSizeCategory = YES;
    t.textColor = TIODesignColor(TIODesignColorLabel);
    t.textContainerInset = UIEdgeInsetsZero;
    t.textContainer.lineFragmentPadding = 0;
    t.text = text;
    [c.contentView addSubview:t];
    UILayoutGuide *m = c.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[[t.leadingAnchor constraintEqualToAnchor:m.leadingAnchor], [t.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],
                                              [t.topAnchor constraintEqualToAnchor:m.topAnchor], [t.bottomAnchor constraintEqualToAnchor:m.bottomAnchor]]];
    return c;
}

- (UITableViewCell *)tableView:(UITableView *)v cellForRowAtIndexPath:(NSIndexPath *)p {
    NSString *k = self.sections[(NSUInteger)p.section];
    if ([k isEqual:@"faults"]) {
        NSArray *lines = Record[@"faultLines"];
        return [self textCell:[lines isKindOfClass:NSArray.class] && lines.count ? [lines componentsJoinedByString:@"\n"] : TIOText(@"crashRecord.noFaultLines") identifier:@"crash-record-faults"];
    }
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:k];
    if ([k isEqual:@"text"]) {
        TIOKitValueRow(c, TIOText(@"crashRecord.fullText"), nil);
        c.accessibilityIdentifier = @"crash-record-full";
        return c;
    }
    if ([k isEqual:@"share"]) {
        TIOKitActionRow(c, TIOText(@"crashRecord.share"));
        c.accessibilityIdentifier = @"crash-record-share";
        return c;
    }
    if (p.row == 0) {
        TIOKitValueRow(c, TIOText(@"crashRecord.status"), StateWord());
        TIOKitRowSetDetail(c, StateDetail());
        c.accessoryType = UITableViewCellAccessoryNone;   // read-only: it opens nothing
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        c.accessibilityIdentifier = @"crash-record-status";
        return c;
    }
    if (Busy()) TIOKitUnavailableRow(c, TIOText(@"crashRecord.fetch"), StateWord());
    else if (!Ready()) TIOKitUnavailableRow(c, TIOText(@"crashRecord.fetch"), TIOText(@"crashRecord.notReady"));
    else TIOKitActionRow(c, TIOText(@"crashRecord.fetch"));
    c.accessibilityIdentifier = @"crash-record-fetch";
    return c;
}

- (void)tableView:(UITableView *)v didSelectRowAtIndexPath:(NSIndexPath *)p {
    [v deselectRowAtIndexPath:p animated:YES];
    NSString *k = self.sections[(NSUInteger)p.section];
    if ([k isEqual:@"record"] && p.row == 1 && !Busy()) {
        // The row was drawn while the glasses were talking; if they have gone quiet since, say why nothing starts.
        if (!Ready()) { Finish(@"crashRecord.problem.notReady", nil); return; }
        TIOConfirm(self, TIOText(@"crashRecord.confirm.title"), TIOText(@"crashRecord.confirm.message"), TIOText(@"crashRecord.confirm.action"), NO, ^{ Start(); });
        return;
    }
    if ([k isEqual:@"text"]) {
        [self.navigationController pushViewController:[TIOCrashRecordTextPage new] animated:YES];
        return;
    }
    if ([k isEqual:@"share"]) {
        NSURL *file = ShareFile();
        if (!file) { [self refresh]; return; }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
        UITableViewCell *cell = [v cellForRowAtIndexPath:p];
        share.popoverPresentationController.sourceView = cell ?: self.view;
        share.popoverPresentationController.sourceRect = cell ? cell.bounds : CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
        [self presentViewController:share animated:YES completion:nil];
    }
}
@end

UIViewController *TIOGlassesLogController(void) { return [[TIOCrashRecordPage alloc] initWithStyle:UITableViewStyleInsetGrouped]; }
