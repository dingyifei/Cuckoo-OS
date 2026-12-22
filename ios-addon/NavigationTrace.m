#import "NavigationTrace.h"
#import "TIOLanguage.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <unistd.h>
#include <math.h>
// A tick line is about 600 bytes and comes every 2 s, so 4 MiB of ticks is about 3.5 hours of trip. Lifecycle events
// come a few times a minute at most; the extra MiB keeps them for the rest of a long trip after the ticks stop.
const unsigned long long TIONavigationTraceTickCap=4ull<<20,TIONavigationTraceEventCap=5ull<<20;
const NSTimeInterval TIONavigationTraceFlushSeconds=60;
static NSString *const TraceName=@"mapkit-navigation-trace.jsonl",*const PreviousName=@"mapkit-navigation-trace-previous.jsonl";
static NSString *const LegacyName=@"mapkit-navigation-trace.json"; // the rewritten file of builds before MAPKIT-NAV-07
static const NSUInteger TailBytes=16384;                           // an end line is well under this

@implementation TIONavigationTraceDiskFiles
- (BOOL)makeDirectory:(NSString *)path{return [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];}
- (BOOL)append:(NSData *)data toFile:(NSString *)path{
    NSFileManager *fm=NSFileManager.defaultManager;
    // A new file gets its mode and protection class before it holds anything.
    if(![fm fileExistsAtPath:path]&&![fm createFileAtPath:path contents:nil attributes:@{NSFilePosixPermissions:@0600,NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication}])return NO;
    int fd=open(path.fileSystemRepresentation,O_WRONLY|O_APPEND|O_CLOEXEC);if(fd<0)return NO;
    const uint8_t *p=data.bytes;size_t left=data.length;
    while(left){ssize_t n=write(fd,p,left);if(n<0){if(errno==EINTR)continue;break;}p+=n;left-=(size_t)n;}
    close(fd);return !left;
}
- (NSData *)tailOfFile:(NSString *)path length:(NSUInteger)length{
    NSFileHandle *h=[NSFileHandle fileHandleForReadingAtPath:path];if(!h)return nil;
    unsigned long long size=0;if(![h seekToEndReturningOffset:&size error:nil]){[h closeAndReturnError:nil];return nil;}
    [h seekToOffset:size>length?size-length:0 error:nil];NSData *d=[h readDataToEndOfFileAndReturnError:nil];[h closeAndReturnError:nil];return d?:[NSData data];
}
- (BOOL)moveFile:(NSString *)from to:(NSString *)to{return rename(from.fileSystemRepresentation,to.fileSystemRepresentation)==0;}
- (void)removeFile:(NSString *)path{[NSFileManager.defaultManager removeItemAtPath:path error:nil];}
@end

static NSData *Line(NSDictionary *line){
    if(![NSJSONSerialization isValidJSONObject:line])return nil; // a NaN would raise; such a line is left out
    NSMutableData *d=[[NSJSONSerialization dataWithJSONObject:line options:0 error:nil] mutableCopy];[d appendBytes:"\n" length:1];return d;
}
// Whether a file's tail ends with a complete end line. *partial: the last line was cut off (the process died in a write).
static BOOL EndsTrip(NSData *tail,BOOL *partial){
    *partial=NO;NSUInteger n=tail.length;if(!n)return YES;const char *b=tail.bytes;
    if(b[n-1]!='\n'){*partial=YES;return NO;}
    NSUInteger start=n-1;while(start>0&&b[start-1]!='\n')start--;
    id o=[NSJSONSerialization JSONObjectWithData:[tail subdataWithRange:NSMakeRange(start,n-1-start)] options:0 error:nil];
    return [o isKindOfClass:NSDictionary.class]&&[o[@"event"] isEqual:@"end"];
}

@interface TIONavigationTrace()
@property(nonatomic,readwrite) BOOL open;
@property(nonatomic,readwrite) unsigned long long tripBytes;
@property(nonatomic,readwrite) NSUInteger droppedTicks,droppedEvents;
@end
@implementation TIONavigationTrace{
    NSString *_directory;id<TIONavigationTraceFiles> _files;NSTimeInterval(^_clock)(void);
    NSMutableData *_pending;NSTimeInterval _lastWrite;
}
- (instancetype)initWithDirectory:(NSString *)directory files:(id<TIONavigationTraceFiles>)files clock:(NSTimeInterval(^)(void))clock{
    if(!(self=[super init]))return nil;
    _directory=[directory copy];_files=files;_clock=[clock copy];_pending=[NSMutableData new];
    _path=[directory stringByAppendingPathComponent:TraceName];_previousPath=[directory stringByAppendingPathComponent:PreviousName];
    return self;
}
- (BOOL)write:(NSData *)data{
    _lastWrite=_clock();BOOL ok=data.length&&[_files append:data toFile:_path];if(ok)self.tripBytes+=data.length;return ok;
}
// The waiting ticks and then line, in one append. The ticks are let go even when the write fails: memory stays bounded.
- (void)flushWith:(NSData *)line{
    NSMutableData *d=_pending;_pending=[NSMutableData new];if(line)[d appendData:line];if(d.length)[self write:d];
}
- (void)startTrip:(NSDictionary *)header{
    if(self.open)[self flushWith:nil]; // not expected: the service ends a trip before it starts one; the check below closes it
    self.open=NO;[_files makeDirectory:_directory];[_files removeFile:[_directory stringByAppendingPathComponent:LegacyName]];
    NSData *tail=[_files tailOfFile:_path length:TailBytes];BOOL partial;
    if(tail&&!EndsTrip(tail,&partial)){ // the last trip stopped with its process: say so in its own file
        NSMutableData *d=[NSMutableData new];if(partial)[d appendBytes:"\n" length:1];
        [d appendData:Line(@{@"event":@"end",@"reason":@"unrecorded",@"t":@(round(_clock()*10)/10),@"time":@(NSDate.date.timeIntervalSince1970)})];
        [_files append:d toFile:_path];
    }
    if(tail)[_files moveFile:_path to:_previousPath];
    self.tripBytes=0;self.droppedTicks=0;self.droppedEvents=0;_pending=[NSMutableData new];self.open=YES;
    NSData *line=Line(header);if(line)[self write:line];
}
- (void)tick:(NSDictionary *)line{
    if(!self.open)return;NSData *d=Line(line);if(!d)return;
    if(self.tripBytes+_pending.length+d.length>TIONavigationTraceTickCap){
        // Past the cap ticks are counted, not kept; one line marks where they stop.
        if(!self.droppedTicks++)[self event:@{@"event":@"ticks-capped",@"t":@(round(_clock()*10)/10),@"cap":@(TIONavigationTraceTickCap)}];
        return;}
    [_pending appendData:d];
    if(_clock()-_lastWrite>=TIONavigationTraceFlushSeconds)[self flushWith:nil];
}
- (void)event:(NSDictionary *)line{
    if(!self.open)return;NSData *d=Line(line);if(!d)return;
    if(self.tripBytes+_pending.length+d.length>TIONavigationTraceEventCap){self.droppedEvents++;[self flushWith:nil];return;}
    [self flushWith:d];
}
- (void)endTrip:(NSDictionary *)line{
    if(!self.open)return;NSMutableDictionary *e=[line mutableCopy];
    if(self.droppedTicks)e[@"droppedTicks"]=@(self.droppedTicks);if(self.droppedEvents)e[@"droppedEvents"]=@(self.droppedEvents);
    // A line that cannot be written (a value that is not finite) would leave the trip unended, and the next start would
    // call it unrecorded. The end and its reason go out anyway, with only what is sure to serialise.
    NSData *d=Line(e);
    if(!d){NSMutableDictionary *m=[@{@"event":@"end",@"partial":@YES} mutableCopy];double t=round(_clock()*10)/10;if(isfinite(t))m[@"t"]=@(t);
        if([e[@"reason"] isKindOfClass:NSString.class])m[@"reason"]=e[@"reason"];
        id time=e[@"time"];m[@"time"]=[time isKindOfClass:NSNumber.class]&&isfinite([time doubleValue])?time:@(NSDate.date.timeIntervalSince1970);
        d=Line(m);}
    [self flushWith:d];self.open=NO;
}
@end

const NSUInteger TIOMapRequestKeep=30;
NSArray<NSString *> *TIOMapRequestReasons(void){
    return @[
        // Before the request reached the navigation service, or kept from starting.
        @"gate",@"no-glasses",@"other-glasses",@"route",@"background",@"switched-off",
        // Waiting for a position.
        @"location-question",@"location-off",@"no-position",@"rough-position",@"before-send",
        // Held or refused on the phone.
        @"music-page",@"captions",@"session-busy",@"firmware-update",@"display-busy",@"phone-refused",
        // On the way.
        @"file-failed",@"file-stuck",@"link-lost",@"no-answer",
        // The glasses' answer.
        @"glasses-older",@"glasses-unpaired",@"glasses-busy",@"glasses-page",@"glasses-ended",@"page-dark",
        @"ended-here",@"time-over",@"shown"];
}
NSArray<NSString *> *TIOMapRequestLines(NSArray<NSDictionary *> *recent,NSUInteger most){
    NSMutableArray *lines=[NSMutableArray new];
    for(NSDictionary *e in recent){
        if(lines.count>=most)break;NSString *why=e[@"why"];
        NSString *at=[NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:[e[@"time"] doubleValue]] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle];
        [lines addObject:[NSString stringWithFormat:@"%@ · %@\n%@",at,TIOText([e[@"app"] isEqual:@"active"]?@"nav.asked.front":@"nav.asked.behind"),[TIOMapRequestReasons() containsObject:why]?TIOText([@"nav.asked." stringByAppendingString:why]):why]];
    }
    return lines;
}
@implementation TIOMapRequests{
    NSString *_path;BOOL _loaded;
    NSMutableArray<NSMutableDictionary *> *_entries;   // the oldest first
    NSMutableDictionary *_open;                        // the entry of the request under way
}
+ (instancetype)shared{
    NSAssert(NSThread.isMainThread,@"main only");static TIOMapRequests *shared;static dispatch_once_t once;
    dispatch_once(&once,^{shared=[[self alloc]initWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/map-requests.json"]];});return shared;
}
- (instancetype)initWithPath:(NSString *)path{if((self=[super init])){_path=[path copy];_entries=[NSMutableArray new];}return self;}
// The entries of the file, before those made since the start. NO: it is there but can't be read (the phone wasn't unlocked since it was switched on).
// It is then left as it is, and the next change tries again.
- (BOOL)load{
    if(_loaded)return YES;NSError *error;NSData *data=[NSData dataWithContentsOfFile:_path options:0 error:&error];
    if(!data&&!([error.domain isEqual:NSCocoaErrorDomain]&&error.code==NSFileReadNoSuchFileError))return NO;
    id stored=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;NSMutableArray *old=[NSMutableArray new];
    if([stored isKindOfClass:NSArray.class])for(NSDictionary *e in stored){
        if(![e isKindOfClass:NSDictionary.class])continue;NSNumber *time=e[@"time"];NSString *app=e[@"app"],*why=e[@"why"];
        if([time isKindOfClass:NSNumber.class]&&isfinite(time.doubleValue)&&[app isKindOfClass:NSString.class]&&[why isKindOfClass:NSString.class])[old addObject:[@{@"time":time,@"app":app,@"why":why} mutableCopy]];
    }
    [_entries replaceObjectsInRange:NSMakeRange(0,0) withObjectsFromArray:old];_loaded=YES;[self trim];return YES;
}
- (void)trim{if(_entries.count>TIOMapRequestKeep)[_entries removeObjectsInRange:NSMakeRange(0,_entries.count-TIOMapRequestKeep)];}
// A write that fails is let go: the next change writes the whole list again.
- (void)save{
    if(![self load])return;NSData *data=[NSJSONSerialization dataWithJSONObject:_entries options:0 error:nil];NSFileManager *files=NSFileManager.defaultManager;
    [files createDirectoryAtPath:_path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
    if([data writeToFile:_path options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil])[files setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:_path error:nil];
}
- (NSMutableDictionary *)add:(NSString *)app why:(NSString *)why{
    NSMutableDictionary *e=[@{@"time":@(floor(NSDate.date.timeIntervalSince1970)),@"app":app,@"why":why} mutableCopy];[_entries addObject:e];[self trim];[self save];return e;
}
- (NSString *)why{return _open[@"why"];}
- (NSArray<NSDictionary *> *)recent{[self load];return [[NSArray alloc]initWithArray:_entries.reverseObjectEnumerator.allObjects copyItems:YES];}
- (void)askedIn:(NSString *)app why:(NSString *)why{_open=[self add:app why:why];}
- (void)noteIn:(NSString *)app why:(NSString *)why{[self add:app why:why];}
- (void)now:(NSString *)why{if(!_open||[_open[@"why"] isEqual:why])return;_open[@"why"]=why;[self save];}
- (void)done:(NSString *)why{if(why)[self now:why];_open=nil;}
@end
