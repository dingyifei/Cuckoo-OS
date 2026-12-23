#import "WireLogUI.h"
#import "WireLog.h"
#import "TIOLanguage.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "ResearchUI.h"
#import "HostCompatibility.h"
#import "GlassesChannelHook.h"
#import "FlashDumpUI.h"
#import "OwnWindow.h"

// TIOText carries a format attribute; these keys hold printf formats, so they go through a plain NSString.
static NSString *Fmt(NSString *key) { NSString *f = TIOText(key); return f; }

// ---- recording pill: a click-through window above everything, shown while the recorder is active ----
// While a handler setter is not hooked the pill says the recording is incomplete, and grows to fit that text.
static UIWindow *Pill;
static UILabel *PillLabel;

static CGRect PillFrame(UIWindowScene *scene) {
    UIWindow *host = scene.keyWindow ?: scene.windows.firstObject;
    CGFloat width = 64;
    if (PillLabel) width = MAX(width, ceil([PillLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, 18)].width) + 16);
    return CGRectMake(8 + host.safeAreaInsets.left, 2 + host.safeAreaInsets.top, width, 18);
}

static void SyncPillText(void) {
    NSString *text = TIOWireLogPillText();
    if ([PillLabel.text isEqualToString:text]) return;
    PillLabel.text = text;
    PillLabel.accessibilityLabel = TIOWireLogPillAccessibility();
}

static void SyncPill(void) {
    BOOL on = TIOWireLogActive();
    if (!on) { Pill.hidden = YES; return; }
    // The window of a scene that went away would never be drawn again: it is hidden and let go, and a new one is made below.
    if (Pill && (!Pill.windowScene || ![UIApplication.sharedApplication.connectedScenes containsObject:Pill.windowScene])) { Pill.hidden = YES; Pill = nil; PillLabel = nil; }
    if (Pill) { SyncPillText(); Pill.frame = PillFrame(Pill.windowScene); Pill.hidden = NO; return; }
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState != UISceneActivationStateUnattached) { scene = (UIWindowScene *)s; break; }
    if (!scene) return; // no scene yet: the poll below retries
    // The window is only as big as the pill and never key, so it cannot take over the status bar or any touches.
    UIWindow *w = [[TIOOwnWindow alloc] initWithWindowScene:scene];   // never key (OwnWindow.h)
    w.windowLevel = UIWindowLevelAlert + 100;
    w.userInteractionEnabled = NO;
    w.backgroundColor = UIColor.clearColor;
    UIViewController *vc = [UIViewController new];
    vc.view.userInteractionEnabled = NO;
    w.rootViewController = vc;
    UILabel *label = [[UILabel alloc] initWithFrame:vc.view.bounds];
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    label.font = TIODesignFontWeight(TIODesignTextStyleCaption, UIFontWeightBold);
    label.textColor = TIODesignColor(TIODesignColorOnAccent);
    label.backgroundColor = TIODesignColor(TIODesignColorStatusDanger);
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.cornerRadius = 9; label.layer.masksToBounds = YES;
    label.isAccessibilityElement = YES;
    label.accessibilityIdentifier = @"wirelog-pill";
    [vc.view addSubview:label];
    PillLabel = label;
    SyncPillText();
    w.frame = PillFrame(scene);
    w.hidden = NO;
    Pill = w;
}

void TIOWireLogUIInstall(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static NSTimer *poll;
        if (poll) return;
        SyncPill();
        poll = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { SyncPill(); }];
    });
}

NSString *TIOWireLogStatusLine(void) {
    NSDictionary *s = TIOWireLogLiveStatus(); // counters only; the hub asks for this on every redraw
    if (![s[@"active"] boolValue]) return TIOText(@"hub.status.wireLog.off");
    return [NSString stringWithFormat:Fmt(@"hub.status.wireLog.on"), (unsigned long)[s[@"records"] unsignedLongLongValue]];
}

// ---- screen ----
// SecCalls stands last: nothing of ours should go out before a tap, and this is where the user sees it. The two counts are since the launch, recording or not.
enum { SecRecord, SecStart, SecFiles, SecCalls, SecCount };

@interface TIOWireLogPanel : UITableViewController
@property (nonatomic, strong) NSTimer *refresh;
@property (nonatomic, copy) NSDictionary *cached; // full status; refreshed once a second off the main thread
@end

@implementation TIOWireLogPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = TIOText(@"hub.row.wireLog");
    TIOAttachInfo(self, TIOText(@"hub.row.wireLog"), TIOText(@"wirelog.info.body"));
    self.tableView.accessibilityIdentifier = @"wirelog-table";
    self.cached = TIOWireLogStatus();
}
- (void)refreshStatus {
    __weak typeof(self) weak = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSDictionary *fresh = TIOWireLogStatus(); // lists the folder: never on the main thread
        dispatch_async(dispatch_get_main_queue(), ^{ weak.cached = fresh; [weak.tableView reloadData]; });
    });
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    __weak typeof(self) weak = self;
    self.refresh = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { [weak refreshStatus]; }];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.refresh invalidate]; self.refresh = nil; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return SecCount; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == SecFiles || s == SecCalls ? 2 : 1; }
// What the file holds is said once, in the confirm that turns recording on; the details are behind the (i).
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == SecRecord) return nil;
    if (s == SecStart) return TIOText(@"wirelog.footer.start");
    if (s == SecCalls) return nil;
    return TIOText(@"wirelog.footer.files");
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    // Live counters are cheap; the folder listing (files, totalBytes) comes from the once-a-second cache.
    NSMutableDictionary *s = [self.cached mutableCopy] ?: [NSMutableDictionary new];
    [s addEntriesFromDictionary:TIOWireLogLiveStatus()];
    BOOL active = [s[@"active"] boolValue];
    cell.detailTextLabel.numberOfLines = 0;
    if (ip.section == SecRecord) {
        cell.textLabel.text = TIOText(@"wirelog.record");
        NSString *why = s[@"disabledReason"];
        NSString *detail = why.length ? [NSString stringWithFormat:Fmt(@"wirelog.stopped.error"), why]
            : [NSString stringWithFormat:Fmt(@"wirelog.status"), (unsigned long)[s[@"records"] unsignedLongLongValue], (unsigned long)[s[@"dropped"] unsignedLongLongValue], [s[@"file"] length] ? s[@"file"] : @"-"];
        // Said whether or not it records, so the user knows before switching it on.
        NSString *incomplete = TIOWireLogIncompleteLine();
        if (incomplete) detail = [NSString stringWithFormat:@"%@\n%@", detail, incomplete];
        cell.detailTextLabel.text = detail;
        UISwitch *sw = [UISwitch new]; sw.on = active; sw.accessibilityLabel = cell.textLabel.text; sw.accessibilityIdentifier = @"wirelog-switch";
        [sw addTarget:self action:@selector(toggleRecording:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
    } else if (ip.section == SecStart) {
        cell.textLabel.text = TIOText(@"wirelog.autostart");
        UISwitch *sw = [UISwitch new]; sw.on = TIOWireLogAutoStartEnabled(); sw.accessibilityLabel = cell.textLabel.text; sw.accessibilityIdentifier = @"wirelog-autostart";
        [sw addTarget:self action:@selector(toggleAutoStart:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
    } else if (ip.section == SecCalls) {
        NSDictionary *calls = TIOGlassesChannelTrafficStatus();
        cell.textLabel.text = ip.row == 0 ? [NSString stringWithFormat:Fmt(@"wirelog.ownCalls"), (unsigned long)[calls[@"cuckooCalls"] unsignedLongLongValue]]
            : [NSString stringWithFormat:Fmt(@"wirelog.unknownCalls"), (unsigned long)[calls[@"unknownCalls"] unsignedLongLongValue]];
        cell.accessibilityIdentifier = ip.row == 0 ? @"wirelog-own-calls" : @"wirelog-unknown-calls";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (ip.row == 0) {
        cell.textLabel.text = TIOText(@"wirelog.export");
        cell.detailTextLabel.text = [NSString stringWithFormat:Fmt(@"wirelog.files"), (unsigned long)[s[@"files"] unsignedIntegerValue],
                                     [NSByteCountFormatter stringFromByteCount:(long long)[s[@"totalBytes"] unsignedLongLongValue] countStyle:NSByteCountFormatterCountStyleFile]];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.accessibilityIdentifier = @"wirelog-export";
    } else {
        cell.textLabel.text = TIOText(@"wirelog.delete");
        cell.textLabel.textColor = TIODesignColor(TIODesignColorStatusDanger);
        cell.accessibilityIdentifier = @"wirelog-delete";
    }
    TIOStyleResearchCell(cell);
    return cell;
}
// Turning recording on, now or at every launch, asks first: the switch goes back off and turns on only on Record.
// Turning it off takes effect at once. Turning it on is refused while a flash copy runs (or the installer mark is read), the other way round from
// FlashDump's refusal (flashDump.problem.recording); asked again on Record, since a copy may have started meanwhile.
- (void)toggleRecording:(UISwitch *)sw {
    if (!sw.on) { TIOWireLogStop(); TIOWireLogUIInstall(); [self refreshStatus]; return; }
    sw.on = NO;
    if (TIOFlashDumpRunning()) { TIONotice(self, TIOText(@"wirelog.record"), TIOText(@"wirelog.record.flashCopy")); return; }
    __weak typeof(self) weak = self;
    TIOConfirm(self, TIOText(@"wirelog.record.title"), TIOText(@"wirelog.record.message"), TIOText(@"wirelog.record.action"), NO, ^{
        if (TIOFlashDumpRunning()) { TIONotice(weak, TIOText(@"wirelog.record"), TIOText(@"wirelog.record.flashCopy")); return; }
        TIOWireLogStart(); TIOWireLogUIInstall(); [weak refreshStatus];
    });
}
- (void)toggleAutoStart:(UISwitch *)sw {
    if (!sw.on) { TIOWireLogSetAutoStart(NO); return; }
    sw.on = NO;
    __weak typeof(self) weak = self;
    TIOConfirm(self, TIOText(@"wirelog.autostart.title"), TIOText(@"wirelog.record.message"), TIOText(@"wirelog.autostart.action"), NO, ^{
        TIOWireLogSetAutoStart(YES); [weak.tableView reloadData];
    });
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != SecFiles) return;
    if (ip.row == 0) [self exportFromRect:[t rectForRowAtIndexPath:ip]];
    else [self deleteAll];
}
- (void)exportFromRect:(CGRect)rect {
    __weak typeof(self) weak = self;
    TIOWireLogFlush(^{
        NSArray<NSURL *> *files = TIOWireLogFiles();
        if (!files.count) { TIONotice(weak, TIOText(@"wirelog.export"), TIOText(@"wirelog.export.none")); return; }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:files applicationActivities:nil];
        share.popoverPresentationController.sourceView = weak.tableView;
        share.popoverPresentationController.sourceRect = rect;
        [weak presentViewController:share animated:YES completion:nil];
    });
}
- (void)deleteAll {
    if (TIOWireLogActive()) { TIONotice(self, TIOText(@"wirelog.delete"), TIOText(@"wirelog.delete.running")); return; }
    __weak typeof(self) weak = self;
    TIOConfirm(self, TIOText(@"wirelog.delete.title"), TIOText(@"wirelog.delete.message"), TIOText(@"wirelog.delete"), YES, ^{
        for (NSURL *u in TIOWireLogFiles()) [NSFileManager.defaultManager removeItemAtURL:u error:nil];
        [weak.tableView reloadData];
    });
}
@end

UIViewController *TIOWireLogController(void) { return [[TIOWireLogPanel alloc] initWithStyle:UITableViewStyleInsetGrouped]; }
