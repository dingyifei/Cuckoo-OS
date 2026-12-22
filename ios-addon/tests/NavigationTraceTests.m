#import "NavigationTrace.h"
#import "TIOLanguage.h"
#include <assert.h>
#include <stdio.h>
#include <sys/stat.h>
// The navigation trace is appended, never rewritten. A simulated two-hour trip with an injected clock and a counting
// file layer stays under a stated byte bound; ticks are flushed with lifecycle events or once a minute; one trip's file
// is capped; two trips are kept; every trip ends with an end line, written late as "unrecorded" when the process died.
// And the list of the glasses' map requests, which the same files hold.

// The disk, with every write counted. Only appends write bytes; nothing else in the protocol can.
@interface CountingFiles:TIONavigationTraceDiskFiles
@property unsigned long long bytes;
@property NSUInteger appends;
@property NSMutableArray<NSArray *> *log;   // [time, bytes] per append to the trip file
@property NSTimeInterval(^clock)(void);
@end
@implementation CountingFiles
- (BOOL)append:(NSData *)data toFile:(NSString *)path{
    self.bytes+=data.length;self.appends++;[self.log addObject:@[@(self.clock()),@(data.length)]];return [super append:data toFile:path];
}
@end

static NSArray<NSDictionary *> *Lines(NSString *path){
    NSString *text=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];assert(text&&[text hasSuffix:@"\n"]);
    NSMutableArray *out=[NSMutableArray new];
    for(NSString *l in [[text substringToIndex:text.length-1] componentsSeparatedByString:@"\n"]){id o=[NSJSONSerialization JSONObjectWithData:[l dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];assert([o isKindOfClass:NSDictionary.class]);[out addObject:o];}
    return out;
}
static unsigned long long FileSize(NSString *path){return [[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil] fileSize];}
static mode_t Mode(NSString *path){struct stat st;assert(!stat(path.fileSystemRepresentation,&st));return st.st_mode&0777;}
// A tick line as TIONavigationService writes it, every key present and the numbers as wide as a long trip makes them.
static NSDictionary *Tick(NSTimeInterval t){
    return @{@"event":@"tick",@"t":@(round(t*10)/10),@"app":@"background",@"fixes":@(7200),@"offers":@(36000),@"glassesStarted":@YES,@"simulated":@NO,@"rerouting":@NO,@"weak":@NO,@"fixAge":@(0.4),
        @"roadsOn":@YES,@"roadFeatures":@(18234),@"roadRequests":@(412),@"roadLoading":@NO,@"tilesWanted":@(640),@"tilesSaved":@(612),@"tilesFailed":@(28),@"tileBytes":@(48123456),
        @"active":@YES,@"busy":@YES,@"failed":@NO,@"snapshots":@(36000),@"maps":@(1800),@"poses":@(34200),@"ackMs":@(812.3456789012345),@"fileMs":@(1534.123456789012),@"poseAgeMs":@(240.5678901234567),
        @"replayPaused":@NO,@"inFlightOp":@(3),@"files":@(36000),@"backoff":@(0.5),@"mapPaths":@(48),@"mapLabels":@(12)};
}
static NSDictionary *Event(NSString *name,NSTimeInterval t){NSMutableDictionary *e=[Tick(t) mutableCopy];e[@"event"]=name;return e;}
static NSData *Json(NSDictionary *d){return [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];}

// The list of the glasses' map requests (TIOMapRequests), each entry with its time, where the app was and how far it got.
static NSArray *Whys(TIOMapRequests *r){return [r.recent valueForKey:@"why"];}
static NSString *Text(NSString *path){return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];}
static void Put(NSString *path,NSString *text){assert([text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:nil]);}
static void Requests(NSString *root){
    NSString *folder=[root stringByAppendingPathComponent:@"Requests"],*path=[folder stringByAppendingPathComponent:@"map-requests.json"];
    TIOMapRequests *(^Open)(void)=^TIOMapRequests *{return [[TIOMapRequests alloc]initWithPath:path];};
    // Nothing is written before the first request, and nothing is under way.
    TIOMapRequests *r=Open();assert(!r.recent.count&&!r.why);[r now:@"shown"];[r done:@"shown"];assert(!r.recent.count&&![NSFileManager.defaultManager fileExistsAtPath:folder]);
    // Each step replaces the reason, in the file too, so that the last one is there when the app is closed. The end keeps it or gives the last one.
    double before=floor(NSDate.date.timeIntervalSince1970);[r askedIn:@"background" why:@"background"];assert([r.why isEqual:@"background"]&&[Whys(Open()) isEqual:@[@"background"]]&&Mode(path)==0600&&Mode(folder)==0700);
    [r now:@"no-position"];assert([Whys(Open()) isEqual:@[@"no-position"]]);Put(path,@"untouched");[r now:@"no-position"];assert([Text(path) isEqual:@"untouched"]); // the same reason again writes nothing
    [r done:@"no-position"];assert(!r.why&&[Text(path) isEqual:@"untouched"]);[r now:@"shown"];assert([Whys(r) isEqual:@[@"no-position"]]);
    [r askedIn:@"active" why:@"music-page"];[r done:@"shown"];[r askedIn:@"inactive" why:@"gate"];[r done:nil];r=Open();NSDictionary *first=r.recent.lastObject;
    assert([Whys(r) isEqual:(@[@"gate",@"shown",@"no-position"])]&&[[r.recent valueForKey:@"app"] isEqual:(@[@"inactive",@"active",@"background"])]&&first.count==3&&[first[@"time"] doubleValue]>=before&&[first[@"time"] doubleValue]<=NSDate.date.timeIntervalSince1970+1);
    // One that is over at once leaves the one under way as it is.
    [r askedIn:@"active" why:@"no-position"];[r noteIn:@"active" why:@"other-glasses"];assert([r.why isEqual:@"no-position"]);[r done:@"shown"];assert(([Whys(Open()) isEqual:@[@"other-glasses",@"shown",@"gate",@"shown",@"no-position"]]));
    // The newest 30 are kept.
    for(NSUInteger i=0;i<=TIOMapRequestKeep;i++)[r noteIn:@"active" why:[NSString stringWithFormat:@"n%lu",(unsigned long)i]];
    r=Open();assert(TIOMapRequestKeep==30&&r.recent.count==30&&[r.recent.firstObject[@"why"] isEqual:@"n30"]&&[r.recent.lastObject[@"why"] isEqual:@"n1"]);

    // From the file only the three keys, and only entries that have them. Anything else in it is an empty list.
    Put(path,@"[{\"time\":5,\"app\":\"active\",\"why\":\"gate\",\"street\":\"Main\"},{\"time\":\"5\",\"app\":\"active\",\"why\":\"gate\"},{\"time\":5,\"app\":1,\"why\":\"gate\"},{\"time\":5,\"app\":\"active\"},7]");
    r=Open();assert([r.recent isEqual:(@[@{@"time":@5,@"app":@"active",@"why":@"gate"}])]);[r noteIn:@"active" why:@"shown"];assert(![Text(path) containsString:@"Main"]&&Open().recent.count==2);
    for(NSString *odd in @[@"{\"time\":5}",@"not JSON",@""]){Put(path,odd);assert(!Open().recent.count);}
    // A file that can't be read yet, as before the first unlock, is not written over. Once it can be, its entries are back, before the new ones.
    Put(path,@"[{\"time\":5,\"app\":\"active\",\"why\":\"gate\"}]");assert(!chmod(path.fileSystemRepresentation,0));r=Open();[r askedIn:@"background" why:@"background"];
    assert([Whys(r) isEqual:@[@"background"]]&&Mode(path)==0);assert(!chmod(path.fileSystemRepresentation,0600));assert([Whys(Open()) isEqual:@[@"gate"]]);[r now:@"no-position"];
    assert([r.why isEqual:@"no-position"]&&([Whys(r) isEqual:@[@"no-position",@"gate"]])&&([Whys(Open()) isEqual:@[@"no-position",@"gate"]]));

    // The lines of the list: the newest first, the time, in front or not, and the reason's words. A reason this build doesn't know is shown as it is.
    NSArray<NSString *> *lines=TIOMapRequestLines(@[@{@"time":@1766361600,@"app":@"active",@"why":@"shown"},@{@"time":@1766361000,@"app":@"inactive",@"why":@"from later"},@{@"time":@1766360000,@"app":@"active",@"why":@"gate"}],2);
    NSString *opened=[@[@" · ",TIOText(@"nav.asked.front"),@"\n",TIOText(@"nav.asked.shown")] componentsJoinedByString:@""],*later=[@[@" · ",TIOText(@"nav.asked.behind"),@"\nfrom later"] componentsJoinedByString:@""];
    assert(lines.count==2&&[lines[0] hasSuffix:opened]&&lines[0].length>opened.length&&[lines[1] hasSuffix:later]);
    // Every reason has words in both languages. Where they name a button or a switch, it is called that.
    NSArray<NSString *> *reasons=TIOMapRequestReasons();assert(reasons.count==30&&[NSSet setWithArray:reasons].count==30);
    for(NSString *lang in @[TIOLangEnglish,TIOLangChinese]){
        NSString *(^Say)(NSString *)=^NSString *(NSString *key){NSString *text=TIOTextForLanguage(key,lang);assert(text.length&&![text isEqual:key]);return text;};
        for(NSString *why in reasons)Say([@"nav.asked." stringByAppendingString:why]);
        for(NSString *key in @[@"nav.menu.asked",@"nav.asked.none",@"nav.asked.kept",@"nav.asked.front",@"nav.asked.behind"])Say(key);
        assert([Say(@"nav.asked.gate") containsString:Say(@"hub.ask.ask")]&&[Say(@"nav.asked.switched-off") containsString:Say(@"nav.near.title")]);
        for(NSString *key in @[@"nav.asked.switched-off",@"nav.near.first"])assert([Say(key) containsString:Say(@"nav.options.title")]);
        assert([Say(@"nav.asked.kept") containsString:@(TIOMapRequestKeep).stringValue]);
    }
}

int main(void){@autoreleasepool{
    NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *dir=[root stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon"];
    __block NSTimeInterval now=500000;NSTimeInterval(^clock)(void)=^NSTimeInterval{return now;}; // system uptime, about six days
    CountingFiles *files=[CountingFiles new];files.log=[NSMutableArray new];files.clock=clock;
    TIONavigationTrace *trace=[[TIONavigationTrace alloc]initWithDirectory:dir files:files clock:clock];
    assert([trace.path isEqual:[dir stringByAppendingPathComponent:@"mapkit-navigation-trace.jsonl"]]&&[trace.previousPath isEqual:[dir stringByAppendingPathComponent:@"mapkit-navigation-trace-previous.jsonl"]]);
    // Nothing is written with no trip.
    [trace tick:Tick(now)];[trace event:Event(@"inactive",now)];[trace endTrip:Event(@"end",now)];assert(files.appends==0&&!trace.open);
    // The old format's file goes away at the first start.
    assert([NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]);
    NSString *legacy=[dir stringByAppendingPathComponent:@"mapkit-navigation-trace.json"];assert([@"{}" writeToFile:legacy atomically:NO encoding:NSUTF8StringEncoding error:nil]);

    // 1. A two-hour trip: a tick every 2 s, lifecycle events a few times an hour, then the end line.
    NSMutableDictionary *header=[Event(@"start-live",now) mutableCopy];[header addEntriesFromDictionary:@{@"build":@"MAPKIT-NAV-07",@"backgroundLocationMode":@YES,@"time":@(1764720000)}];
    [trace startTrip:header];assert(trace.open&&files.appends==1&&![NSFileManager.defaultManager fileExistsAtPath:legacy]);
    assert(Mode(dir)==0700&&Mode(trace.path)==0600);
    NSString *protection=[NSFileManager.defaultManager attributesOfItemAtPath:trace.path error:nil][NSFileProtectionKey];
    assert(!protection||[protection isEqual:NSFileProtectionCompleteUntilFirstUserAuthentication]); // macOS may not report it
    NSArray *cycle=@[@"inactive",@"background",@"glasses-lost",@"auto-reconnect",@"glasses-start",@"active",@"reroute",@"reroute-found"];
    NSMutableArray<NSString *> *events=[NSMutableArray new];NSUInteger ticks=0,longest=0;NSTimeInterval start=now;
    // The old writer, for scale: every 5 s it rewrote the last 900 lines whole.
    NSMutableArray<NSNumber *> *lineSizes=[NSMutableArray arrayWithObject:@(Json(header).length+1)];unsigned long long oldBytes=0;NSTimeInterval oldSave=now;
    for(NSUInteger step=1;step<=3600;step++){
        now=start+2.0*step;
        if(step%300==0){NSString *name=cycle[(step/300)%cycle.count];NSUInteger appends=files.appends;[trace event:Event(name,now)];[events addObject:name];[lineSizes addObject:@(Json(Event(name,now)).length+1)];
            assert(files.appends==appends+1&&[files.log.lastObject[0] doubleValue]==now);} // an event goes out at once, with the waiting ticks
        NSDictionary *tick=Tick(now);longest=MAX(longest,Json(tick).length);[trace tick:tick];ticks++;[lineSizes addObject:@(Json(tick).length+1)];
        if(now-oldSave>=5){oldSave=now;NSUInteger from=lineSizes.count>900?lineSizes.count-900:0;for(NSUInteger i=from;i<lineSizes.count;i++)oldBytes+=lineSizes[i].unsignedLongLongValue;}
    }
    NSDictionary *endLine=@{@"event":@"end",@"reason":@"end-button",@"t":@(now),@"time":@(1764727200)};
    [trace endTrip:endLine];assert(!trace.open);
    // Between events, ticks reach the disk at most once a minute.
    NSArray *log=files.log;for(NSUInteger i=1;i<log.count-1;i++){double gap=[log[i][0] doubleValue]-[log[i-1][0] doubleValue];if(fmod([log[i][0] doubleValue]-start,600)!=0)assert(gap>=TIONavigationTraceFlushSeconds-1e-9);}
    assert(files.appends<=1+7200/TIONavigationTraceFlushSeconds+events.count+1);
    // The bound: under 3 MiB for two hours (the old writer: hundreds of MB). Every byte written is in the file once.
    const unsigned long long Bound=3ull<<20;
    printf("two-hour trip: %llu bytes in %lu appends (bound %llu); the old writer: %llu bytes; longest tick line %lu bytes\n",files.bytes,(unsigned long)files.appends,Bound,oldBytes,(unsigned long)longest);
    assert(longest<800&&files.bytes<Bound&&oldBytes>200*files.bytes&&files.bytes==FileSize(trace.path)&&files.bytes==trace.tripBytes);
    NSArray<NSDictionary *> *lines=Lines(trace.path);assert(lines.count==1+ticks+events.count+1);
    assert([lines[0][@"event"] isEqual:@"start-live"]&&[lines[0][@"build"] isEqual:@"MAPKIT-NAV-07"]&&[lines[0][@"backgroundLocationMode"] isEqual:@YES]&&lines[0][@"time"]);
    assert([lines.lastObject isEqual:endLine]);
    NSMutableArray *seen=[NSMutableArray new];for(NSDictionary *l in lines)if(![l[@"event"] isEqual:@"tick"]&&l!=lines.firstObject&&l!=lines.lastObject)[seen addObject:l[@"event"]];assert([seen isEqual:events]);
    // Lines are in time order.
    double last=0;for(NSDictionary *l in lines){assert([l[@"t"] doubleValue]>=last);last=[l[@"t"] doubleValue];}

    // 2. Two trips are kept. A trip that ended keeps its file unchanged as the previous one.
    NSData *tripA=[NSData dataWithContentsOfFile:trace.path];
    now+=100;[trace startTrip:Event(@"start-simulation",now)];
    assert([[NSData dataWithContentsOfFile:trace.previousPath] isEqual:tripA]&&Lines(trace.path).count==1);
    now+=2;[trace tick:Tick(now)];now+=2;[trace event:Event(@"background",now)];now+=2;[trace tick:Tick(now)];
    // The process dies (a new writer, nothing in memory). The next start closes trip B in its own file, then rotates; trip A goes.
    TIONavigationTrace *after=[[TIONavigationTrace alloc]initWithDirectory:dir files:files clock:clock];now+=500;
    [after startTrip:Event(@"start-live",now)];
    NSArray<NSDictionary *> *b=Lines(after.previousPath);
    assert(b.count==4&&[b[0][@"event"] isEqual:@"start-simulation"]&&[b[2][@"event"] isEqual:@"background"]); // the tick after the event never left memory
    assert([b.lastObject[@"event"] isEqual:@"end"]&&[b.lastObject[@"reason"] isEqual:@"unrecorded"]&&[b.lastObject[@"t"] doubleValue]==now&&b.lastObject[@"time"]);
    assert(Lines(after.path).count==1&&Mode(after.previousPath)==0600);
    NSArray *names=[[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil] sortedArrayUsingSelector:@selector(compare:)];
    assert([names isEqual:(@[@"mapkit-navigation-trace-previous.jsonl",@"mapkit-navigation-trace.jsonl"])]);
    // A write cut off in the middle of a line: the unrecorded end starts on a line of its own.
    assert([files append:[@"{\"event\":\"tick\",\"t\":12" dataUsingEncoding:NSUTF8StringEncoding] toFile:after.path]);
    TIONavigationTrace *third=[[TIONavigationTrace alloc]initWithDirectory:dir files:files clock:clock];now+=10;[third startTrip:Event(@"start-live",now)];
    NSString *text=[NSString stringWithContentsOfFile:third.previousPath encoding:NSUTF8StringEncoding error:nil];NSArray *parts=[text componentsSeparatedByString:@"\n"];
    assert(parts.count==4&&[parts[1] isEqual:@"{\"event\":\"tick\",\"t\":12"]&&[parts[3] isEqual:@""]);
    NSDictionary *late=[NSJSONSerialization JSONObjectWithData:[parts[2] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];assert([late[@"reason"] isEqual:@"unrecorded"]);
    [third endTrip:@{@"event":@"end",@"reason":@"arrived",@"t":@(now)}];

    // 3. A long trip: ticks stop at the tick cap with one line saying so; lifecycle events and the end line go on.
    TIONavigationTrace *longTrip=[[TIONavigationTrace alloc]initWithDirectory:dir files:files clock:clock];[longTrip startTrip:Event(@"start-live",now)];
    NSUInteger kept=0;for(NSUInteger step=1;step<=12*1800;step++){now+=2;[longTrip tick:Tick(now)];if(!longTrip.droppedTicks)kept=step;if(step%1800==0)[longTrip event:Event(@"inactive",now)];}
    assert(longTrip.droppedTicks>0&&longTrip.droppedTicks+kept==12*1800);
    [longTrip endTrip:@{@"event":@"end",@"reason":@"location-off",@"t":@(now)}];
    NSArray<NSDictionary *> *longLines=Lines(longTrip.path);NSUInteger capped=0,inactive=0;for(NSDictionary *l in longLines){capped+=[l[@"event"] isEqual:@"ticks-capped"];inactive+=[l[@"event"] isEqual:@"inactive"];}
    assert(capped==1&&inactive==12&&[longLines.lastObject[@"reason"] isEqual:@"location-off"]&&[longLines.lastObject[@"droppedTicks"] unsignedIntegerValue]==longTrip.droppedTicks);
    assert(FileSize(longTrip.path)<=TIONavigationTraceTickCap+13*1000&&FileSize(longTrip.path)==longTrip.tripBytes);
    // Lifecycle events stop at the event cap; the end line is still written.
    TIONavigationTrace *flood=[[TIONavigationTrace alloc]initWithDirectory:dir files:files clock:clock];[flood startTrip:Event(@"start-live",now)];
    while(!flood.droppedEvents){now+=0.1;[flood event:Event(@"reroute",now)];}
    for(int i=0;i<100;i++)[flood event:Event(@"reroute",now)];
    assert(flood.droppedEvents==101&&flood.tripBytes<=TIONavigationTraceEventCap);
    [flood endTrip:@{@"event":@"end",@"reason":@"end-button",@"t":@(now)}];
    NSDictionary *floodEnd=Lines(flood.path).lastObject;assert([floodEnd[@"reason"] isEqual:@"end-button"]&&[floodEnd[@"droppedEvents"] isEqual:@101]);
    // A line that is not JSON is left out rather than raising.
    TIONavigationTrace *odd=[[TIONavigationTrace alloc]initWithDirectory:dir files:files clock:clock];[odd startTrip:Event(@"start-live",now)];unsigned long long before=odd.tripBytes;
    [odd event:@{@"event":@"bad",@"t":@(NAN)}];assert(odd.tripBytes==before);
    // An end line that is not JSON still ends the trip with its reason: event, reason, t and time, marked partial.
    NSMutableDictionary *badEnd=[Event(@"end",now) mutableCopy];badEnd[@"reason"]=@"end-button";badEnd[@"fixAge"]=@(NAN);badEnd[@"time"]=@(1.75e9);
    [odd endTrip:badEnd];NSDictionary *oddEnd=Lines(odd.path).lastObject;
    assert(!odd.open&&[oddEnd isEqual:(@{@"event":@"end",@"reason":@"end-button",@"partial":@YES,@"t":@(round(now*10)/10),@"time":@(1.75e9)})]);
    // A time that is not finite either: the wall clock stands in, the reason stays.
    TIONavigationTrace *odder=[[TIONavigationTrace alloc]initWithDirectory:dir files:files clock:clock];[odder startTrip:Event(@"start-live",now)];
    NSTimeInterval wall=NSDate.date.timeIntervalSince1970;[odder endTrip:@{@"event":@"end",@"reason":@"arrived",@"t":@(now),@"time":@(INFINITY)}];
    NSDictionary *odderEnd=Lines(odder.path).lastObject;assert([odderEnd[@"reason"] isEqual:@"arrived"]&&[odderEnd[@"time"] doubleValue]>=wall&&[odderEnd[@"partial"] isEqual:@YES]);
    // The next start finds that trip ended: no unrecorded end is added after it.
    TIONavigationTrace *after2=[[TIONavigationTrace alloc]initWithDirectory:dir files:files clock:clock];[after2 startTrip:Event(@"start-live",now)];
    assert([Lines(after2.previousPath).lastObject isEqual:odderEnd]);

    Requests(root);
    assert([NSFileManager.defaultManager removeItemAtPath:root error:nil]);
    puts("PASS map requests: the newest 30 with time, app and reason, each step in the file at once, an unreadable file kept, words for every reason");
    printf("PASS navigation trace: appended only, %lu bytes for a two-hour trip (bound %llu), flushed with events or once a minute, capped per trip, two trips kept, every trip ends with an end line\n",(unsigned long)tripA.length,Bound);
}return 0;}
