#import "WeatherHold.h"
#import <UIKit/UIKit.h>
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#import "ExperimentalOTAFlash.h"
#import "TIOLanguage.h"
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif

// The identity read: first ask 1.5 s after the glasses connect, then look for the sample every second and ask again
// every 4 s, for up to 30 s. Coming back to the foreground with the verdict still Unknown starts the reads again.
static const double FirstAsk=1.5,AskEvery=4.0,ReadFor=30.0;

static NSString *Peer;                       // the glasses this verdict and these kept calls belong to
static TIOWeatherHoldVerdict Verdict;
static double Since;                         // when this verdict's connection began: older status samples do not count
static NSUInteger Epoch;                     // bumped on every reset; stale timers see it and stop
static NSMutableArray<NSDictionary *> *Kept; // {cmd, call, forward}, at most one per command, in arrival order
static NSUInteger Held,Released,Passed;
static BOOL Started,HeldHere;                // HeldHere: something was held on this connection

static NSString *Device(id call){
    id args=nil;@try{args=[call valueForKey:@"arguments"];}@catch(__unused NSException *e){return nil;}
    id device=[args isKindOfClass:NSDictionary.class]?((NSDictionary *)args)[@"deviceId"]:nil;
    return [device isKindOfClass:NSString.class]?device:nil;
}

static void Note(NSString *what,NSDictionary *fields){
#if TIO_WIRE_LOG
    NSMutableDictionary *f=[fields?:@{} mutableCopy];f[@"what"]=what;f[@"verdict"]=TIOWeatherHoldVerdictName(Verdict);
    TIOWireLogNativeNote(@"weather.hold",f);
#else
    (void)what;(void)fields;
#endif
}

static void Release(void){
    if(Verdict!=TIOWeatherHoldSafe||!Kept.count)return;
    NSArray *calls=[Kept copy];[Kept removeAllObjects];
    for(NSDictionary *k in calls){
        Released++;Note(@"release",@{@"cmd":k[@"cmd"]});
        ((void(^)(id))k[@"forward"])(k[@"call"]);
    }
}

static void SetVerdict(TIOWeatherHoldVerdict v){
    if(v==Verdict)return;
    Verdict=v;Note(@"verdict",@{});
    Release();
}

static BOOL LinkUp(void){return TIOProtocolLinkState()!=TIOProtocolLinkDown;}

static void Read(NSUInteger epoch,double started,double lastAsk){
    if(epoch!=Epoch||Verdict!=TIOWeatherHoldUnknown||!Peer.length||![Peer isEqual:TIOProtocolDevice()]||!LinkUp())return;
    // Only a status sample that arrived on this connection counts: the glasses may have been flashed since the last one.
    TIOWeatherHoldVerdict v=TIOWeatherHoldVerdictForBuild(TDGlassesBuildAfter(Since));
    if(v!=TIOWeatherHoldUnknown){SetVerdict(v);return;}
    double now=NSProcessInfo.processInfo.systemUptime;
    if(now-started>ReadFor){Note(@"unread",@{});return;}
    // No asking during a flash (the diagnostics read refuses then too) or while the app is in the background.
    BOOL quiet=[TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue]!=0||
               UIApplication.sharedApplication.applicationState!=UIApplicationStateActive;
    if(!quiet&&(lastAsk<=0||now-lastAsk>=AskEvery)){(void)TDGlassesCapsRefresh();lastAsk=now;}
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)NSEC_PER_SEC),dispatch_get_main_queue(),^{Read(epoch,started,lastAsk);});
}

static void StartReads(double delay){
    NSUInteger epoch=Epoch;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        Read(epoch,NSProcessInfo.processInfo.systemUptime,0);
    });
}

// A new connection: other glasses, or the link going down or coming up (a flash restarts the glasses on the same
// device id). The verdict starts over and kept calls, which belong to the old connection, are dropped.
static void Reset(NSString *why){
    Epoch++;
    if(Kept.count)Note(@"drop",@{@"kept":@(Kept.count),@"why":why});
    [Kept removeAllObjects];Verdict=TIOWeatherHoldUnknown;HeldHere=NO;Since=NSProcessInfo.processInfo.systemUptime;
    if(Peer.length&&LinkUp())StartReads(FirstAsk);
}

static void PeerChanged(void){
    NSString *now=[TIOProtocolDevice() copy];
    if((!now.length&&!Peer.length)||[now isEqual:Peer])return;
    Peer=now;Reset(@"device");
}

void TIOWeatherHoldStart(void){
    NSCAssert(NSThread.isMainThread,@"main only");
    static dispatch_once_t once;
    dispatch_once(&once,^{
        Kept=[NSMutableArray new];Started=YES;
        [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){PeerChanged();}];
        [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolLinkDidChangeNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){PeerChanged();Reset(@"link");}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){
            PeerChanged();
            if(Peer.length&&LinkUp()&&Verdict==TIOWeatherHoldUnknown){Epoch++;StartReads(0);}
        }];
        Peer=[TIOProtocolDevice() copy];Reset(@"start");
    });
}

BOOL TIOWeatherHoldIntercept(id call,id reply,void (^forward)(id call)){
    if(!Started)return NO;
    id method=nil,args=nil;
    @try{method=[call valueForKey:@"method"];args=[call valueForKey:@"arguments"];}@catch(__unused NSException *e){return NO;}
    NSString *cmd=TIOWeatherHoldCommandOf(method,args);
    if(!cmd)return NO;
    if(!NSThread.isMainThread){
        // The channel hook already runs on the main queue; anything else is held without being kept.
        Held++;if(reply)((void(^)(id))reply)(@{@"success":@YES});return YES;
    }
    PeerChanged();
    if(Verdict==TIOWeatherHoldSafe&&[Device(call) isEqual:Peer]){Passed++;return NO;}
    Held++;HeldHere=YES;
    BOOL keep=Peer.length&&[Device(call) isEqual:Peer]&&forward;
    if(keep){
        NSUInteger i=[Kept indexOfObjectPassingTest:^BOOL(NSDictionary *k,__unused NSUInteger n,__unused BOOL *stop){return [k[@"cmd"] isEqual:cmd];}];
        if(i!=NSNotFound)[Kept removeObjectAtIndex:i];
        [Kept addObject:@{@"cmd":cmd,@"call":call,@"forward":[forward copy]}];
    }
    Note(@"hold",@{@"cmd":cmd,@"kept":@(keep)});
    if(reply)((void(^)(id))reply)(@{@"success":@YES});
    return YES;
}

TIOWeatherHoldVerdict TIOWeatherHoldCurrentVerdict(void){
    return Peer.length&&[Peer isEqual:TIOProtocolDevice()]?Verdict:TIOWeatherHoldUnknown;
}

NSString *TIOWeatherHoldNotice(void){
    if(!TIOProtocolDevice().length)return nil;
    switch(TIOWeatherHoldCurrentVerdict()){
        case TIOWeatherHoldSafe:return nil;
        case TIOWeatherHoldUnsafe:return TIOText(@"weatherHold.notice.tmg21");
        case TIOWeatherHoldUnknown:return HeldHere?TIOText(@"weatherHold.notice.unknown"):nil;
    }
    return nil;
}

NSDictionary *TIOWeatherHoldStatus(void){
    if(!Started)return @{@"started":@NO};
    return @{@"started":@YES,@"verdict":TIOWeatherHoldVerdictName(TIOWeatherHoldCurrentVerdict()),@"held":@(Held),@"released":@(Released),
             @"passed":@(Passed),@"kept":@(Kept.count)};
}
