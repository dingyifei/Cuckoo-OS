// "Pause music for the assistant": the stock answer player and our own spoken answers play under Playback with no
// options (other audio pauses), and the session is deactivated with NotifyOthersOnDeactivation when the turn ends
// (other audio may resume). Rules and the turn model: AssistantAudioCore.h, which also names the stock player's session
// options, read from the RayNeo AI 1.0.21 binary. What happens in a car is not established.
#import "AssistantAudio.h"
#import "HostCompatibility.h"
#import <AVFAudio/AVFAudio.h>
#import <CallKit/CallKit.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif

NSString *const TIOAssistantAudioPrefKey=@"assistantPausesMusic";

static NSUserDefaults *Prefs(void) {
    static NSUserDefaults *prefs;static dispatch_once_t once;
    dispatch_once(&once,^{prefs=[[NSUserDefaults alloc]initWithSuiteName:@"io.turboio.official-private-addon"];});
    return prefs;
}
BOOL TIOAssistantAudioPausesMusic(void) {
    return [Prefs() objectForKey:TIOAssistantAudioPrefKey]?[Prefs() boolForKey:TIOAssistantAudioPrefKey]:YES;
}
void TIOAssistantAudioSetPausesMusic(BOOL on) {[Prefs() setBool:on forKey:TIOAssistantAudioPrefKey];}

// ---- state ----
// Read from any thread: the last assistant activity (system uptime), whether a call is active, how many eligible
// stock onCreate: calls are running, and how many category calls were rewritten.
static _Atomic double LastActivity;
static _Atomic double LastPlayerEvent;   // any stock player hook, onPlayAudio: included (the stall guard)
static atomic_bool CallActive;
static atomic_int CreateWindow;
static atomic_ulong Rewrites;
// Main queue only.
static TIOAATurn Turn;
static NSUInteger TimerGeneration,WatchGeneration,PutBackGeneration;
static NSString *InstallState=@"not called";

static double Uptime(void) {return NSProcessInfo.processInfo.systemUptime;}

static TIOAASession Snapshot(AVAudioSession *s) {
    NSString *c=s.category;
    TIOAACategory category=[c isEqualToString:AVAudioSessionCategoryPlayback]?TIOAACategoryPlayback:
        [c isEqualToString:AVAudioSessionCategoryPlayAndRecord]?TIOAACategoryPlayAndRecord:
        [c isEqualToString:AVAudioSessionCategoryRecord]?TIOAACategoryRecord:
        [c isEqualToString:AVAudioSessionCategoryMultiRoute]?TIOAACategoryMultiRoute:TIOAACategoryOther;
    return (TIOAASession){category,[s.mode isEqualToString:AVAudioSessionModeDefault],(unsigned long)s.categoryOptions};
}
static BOOL OursShape(TIOAASession s) {return TIOAAStillOurs(true,s);}
// Playback, default mode, no options: not mixable, so other audio pauses when the session activates.
static BOOL SetOurs(AVAudioSession *s,NSError **error) {
    return [s setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:error];
}

// ---- calls ----
@interface TIOAssistantCallWatch : NSObject <CXCallObserverDelegate>
@property(nonatomic,strong) CXCallObserver *observer;
@end
@implementation TIOAssistantCallWatch
- (void)update {
    BOOL active=NO;for(CXCall *call in self.observer.calls)if(!call.hasEnded)active=YES;
    atomic_store(&CallActive,active);
}
- (void)callObserver:(CXCallObserver *)observer callChanged:(CXCall *)call {[self update];}
@end
static void WatchCalls(void) {
    static TIOAssistantCallWatch *watch;static dispatch_once_t once;
    dispatch_once(&once,^{watch=[TIOAssistantCallWatch new];watch.observer=[CXCallObserver new];
        [watch.observer setDelegate:watch queue:dispatch_get_main_queue()];[watch update];});
}

// ---- the teleprompter's volume keys on RayNeo AI 1.0.37 ----
// Its Runner.SystemVolumeDriver starts from Ambient, SoloAmbient or a mixable session. On our Playback with no options
// it gives up without an error, and every later try meets the same session. 1.0.21 sets Ambient whatever it finds, so
// nothing here runs there.
static BOOL KeysGiveUp(void) {return [TIOHostProfile() isEqual:TIO_HOST_PROFILE_1037_FULL];}
static __weak id KeyInterceptor;   // the Runner.VolumeKeyInterceptor that last got a listener
static id (*OriginalKeyListen)(id,SEL,id,id);
static id KeyListenHook(id self,SEL cmd,id arguments,id sink) {KeyInterceptor=self;return OriginalKeyListen(self,cmd,arguments,sink);}
// Swift Bools, one byte each. The interceptor keeps the driver on while both are set (its reconcile()): the first is
// setEnabled on venus/volume_key, the second an open venus/volume_key_events stream.
static BOOL KeyFlag(id keys,const char *name) {
    Ivar flag=class_getInstanceVariable([keys class],name);
    return flag&&*((const uint8_t *)(__bridge const void *)keys+ivar_getOffset(flag))==1;
}
static BOOL VolumeKeysOn(void) {id keys=KeyInterceptor;return keys&&KeyFlag(keys,"requestedByDart")&&KeyFlag(keys,"hasListener");}

// ---- wire log (wire-log builds only): session state as port types and flags, never port names or identifiers ----
#if TIO_WIRE_LOG
static NSArray *PortTypes(NSArray<AVAudioSessionPortDescription *> *ports) {
    NSMutableArray *types=[NSMutableArray new];for(AVAudioSessionPortDescription *p in ports)[types addObject:p.portType?:@"?"];
    return types;
}
static NSDictionary *SessionFields(AVAudioSession *s) {
    return @{@"category":s.category?:@"",@"mode":s.mode?:@"",@"options":@(s.categoryOptions),
        @"inputs":PortTypes(s.currentRoute.inputs),@"outputs":PortTypes(s.currentRoute.outputs),
        @"otherAudioPlaying":@(s.isOtherAudioPlaying),@"silenceHint":@(s.secondaryAudioShouldBeSilencedHint)};
}
// Main queue (reads Turn).
static void Note(NSString *kind,NSDictionary *extra) {
    if(!TIOWireLogActive())return;
    NSMutableDictionary *fields=[@{@"session":SessionFields(AVAudioSession.sharedInstance),
        @"turn":@{@"owned":@(Turn.owned),@"playing":@(Turn.playing),@"sendFinished":@(Turn.sendFinished),
            @"complete":@(Turn.complete),@"speaking":@(Turn.speaking)},
        @"setting":@(TIOAssistantAudioPausesMusic()),@"call":@(atomic_load(&CallActive))} mutableCopy];
    if(extra)[fields addEntriesFromDictionary:extra];
    TIOWireLogNativeNote(kind,fields);
}
// A refused setup (any thread): the options before, after the refusal and now, whether the session got its own setup back, and iOS's two error numbers.
static void NoteRefusal(NSString *at,AVAudioSession *s,TIOAASession before,TIOAASession refused,NSError *refusal,BOOL back,NSError *backError) {
    NSDictionary *fields=@{@"at":at,@"optionsBefore":@(before.options),@"optionsRefused":@(refused.options),@"optionsPutBack":@(s.categoryOptions),
        @"putBack":@(back),@"categoryError":@(refusal.code),@"putBackError":@(backError.code)};
    if(NSThread.isMainThread)Note(@"session.refused",fields);else dispatch_async(dispatch_get_main_queue(),^{Note(@"session.refused",fields);});
}
static void WatchSessionNotifications(void) {
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;NSOperationQueue *main=NSOperationQueue.mainQueue;
    [center addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:main usingBlock:^(NSNotification *n){
        AVAudioSessionRouteDescription *previous=n.userInfo[AVAudioSessionRouteChangePreviousRouteKey];
        Note(@"session.routeChange",@{@"reason":n.userInfo[AVAudioSessionRouteChangeReasonKey]?:@-1,
            @"previousInputs":PortTypes(previous.inputs),@"previousOutputs":PortTypes(previous.outputs)});
    }];
    [center addObserverForName:AVAudioSessionInterruptionNotification object:nil queue:main usingBlock:^(NSNotification *n){
        Note(@"session.interruption",@{@"type":n.userInfo[AVAudioSessionInterruptionTypeKey]?:@-1,
            @"options":n.userInfo[AVAudioSessionInterruptionOptionKey]?:@0,
            @"reason":n.userInfo[AVAudioSessionInterruptionReasonKey]?:@-1});
    }];
}
#else
static void Note(NSString *kind,NSDictionary *extra) {}
static void NoteRefusal(NSString *at,AVAudioSession *s,TIOAASession before,TIOAASession refused,NSError *refusal,BOOL back,NSError *backError) {}
#endif

// iOS can refuse our shape while the app is in the background (560557684, cannot interrupt others) and still clear the
// options of the session it leaves in place. That session has no Bluetooth headphones and no mixing, and every later answer
// takes it for someone else's. So it gets back at once what it had: one try, whatever iOS answers.
static BOOL SetOursOrPutBack(AVAudioSession *s,NSString *at,NSError **error) {
    NSString *category=s.category,*mode=s.mode;AVAudioSessionCategoryOptions options=s.categoryOptions;
    TIOAASession before=Snapshot(s);NSError *refusal=nil,*backError=nil;
    if(SetOurs(s,&refusal))return YES;
    TIOAASession refused=Snapshot(s);
    BOOL back=TIOAARefusalPutsBack(before,refused)&&[s setCategory:category mode:mode options:options error:&backError];
    NoteRefusal(at,s,before,refused,refusal,back,backError);
    if(error)*error=refusal;
    return NO;
}

// ---- the release timer (main queue) ----
static void Fire(void);
static void Arm(TIOAATimer timer) {
    if(timer==TIOAATimerKeep)return;
    NSUInteger generation=++TimerGeneration;
    if(timer==TIOAATimerCancel)return;
    double delay=timer==TIOAATimerEnd?TIOAAEndSeconds:TIOAAFallbackSeconds;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(generation==TimerGeneration)Fire();
    });
}
static void Fire(void) {
    AVAudioSession *session=AVAudioSession.sharedInstance;
    TIOAAFire fire=TIOAAOnTimer(&Turn,atomic_load(&CallActive),Snapshot(session));
    NSError *error=nil;BOOL ok=YES;
    if(fire==TIOAAFireRelease)ok=[session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:&error];
    else if(fire==TIOAAFireRetry)Arm(TIOAATimerFallback);
    // Also after a NO: with a player still running iOS deactivates the session all the same and only reports it as busy.
    BOOL rest=KeysGiveUp()&&TIOAARests(fire,Uptime()-atomic_load(&LastPlayerEvent),Snapshot(session))&&
        [session setCategory:AVAudioSessionCategorySoloAmbient mode:AVAudioSessionModeDefault options:0 error:nil];
    if(fire!=TIOAAFireNothing)Note(@"release",@{@"fire":@(TIOAAFireName(fire)),@"ok":@(ok),@"error":@(error.code),@"rest":@(rest)});
}
// Moves the turn on the main queue. Wake, player and response events also refresh the wake window.
static void Watch(void);
static void Step(TIOAAEvent event,BOOL took,NSDictionary *extra) {
    void (^work)(void)=^{
        if(event!=TIOAAEventSpeechBegin&&event!=TIOAAEventSpeechEnd)atomic_store(&LastActivity,Uptime());
        TIOAATimer timer=TIOAATurnStep(&Turn,event,took);Arm(timer);Watch();
        NSMutableDictionary *fields=[@{@"timer":@(timer)} mutableCopy];if(extra)[fields addEntriesFromDictionary:extra];
        Note(@(TIOAAEventName(event)),fields);
    };
    if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);
}
// The stall guard (main queue): while we own the session and the player plays, a player quiet for
// TIOAAWatchdogSeconds ends the playing state, so a player that never reports its end cannot hold the music.
static void Watch(void) {
    NSUInteger generation=++WatchGeneration;
    double period=TIOAAWatchdogSeconds(&Turn);if(period<=0)return;
    double wait=MAX(0.5,period-(Uptime()-atomic_load(&LastPlayerEvent)));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(generation!=WatchGeneration)return;
        double now=TIOAAWatchdogSeconds(&Turn);if(now<=0)return;
        if(Uptime()-atomic_load(&LastPlayerEvent)>=now)Step(TIOAAEventStall,NO,nil);else Watch();
    });
}

// ---- AI listener events ----
void TIOAssistantAudioWake(void) {atomic_store(&LastActivity,Uptime());Step(TIOAAEventWake,NO,nil);}
void TIOAssistantAudioResponseComplete(void) {
    Step(TIOAAEventComplete,NO,nil);
#if TIO_WIRE_LOG
    for(NSNumber *after in @[@5,@30])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,after.longLongValue*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            Note(@"response.complete.after",@{@"seconds":after});});
#endif
}

// ---- the stock answer player ----
static BOOL (*OriginalCreate)(id,SEL,id);
static BOOL (*OriginalPlayAudio)(id,SEL,id);
static BOOL (*OriginalStart)(id,SEL);
static BOOL (*OriginalSendFinish)(id,SEL);
static void (*OriginalDrained)(id,SEL);
static BOOL (*OriginalDestroy)(id,SEL);
static BOOL (*OriginalSetCategory)(id,SEL,NSString *,NSUInteger,NSError **);

// Inside an eligible stock onCreate: the player's own PlayAndRecord request (options exactly 0x29) becomes Playback,
// so the session never takes the car's voice path. If iOS refuses that, the player's own request is made after all.
// Everyone else's call passes through unchanged.
static BOOL SetCategoryHook(id self,SEL cmd,NSString *category,NSUInteger options,NSError **error) {
    if(atomic_load(&CreateWindow)>0&&[category isEqualToString:AVAudioSessionCategoryPlayAndRecord]&&options==TIOAAStockPlayerOptions){
        TIOAASession before=Snapshot(self);NSError *refusal=nil,*stockError=nil;
        if(SetOurs(self,&refusal)){atomic_fetch_add(&Rewrites,1);return YES;}
        TIOAASession refused=Snapshot(self);
        BOOL stock=OriginalSetCategory(self,cmd,category,options,&stockError);
        NoteRefusal(@"player.category",self,before,refused,refusal,stock,stockError);
        if(!stock&&error)*error=stockError;
        return stock;
    }
    return OriginalSetCategory(self,cmd,category,options,error);
}
static void PlayerEvent(void) {atomic_store(&LastPlayerEvent,Uptime());}
static BOOL CreateHook(id self,SEL cmd,id argument) {
    PlayerEvent();
    AVAudioSession *session=AVAudioSession.sharedInstance;
    TIOAASession before=Snapshot(session);
    TIOAAReason reason=TIOAAEligibility(TIOAssistantAudioPausesMusic(),TIOAAWakeRecent(Uptime(),atomic_load(&LastActivity)),atomic_load(&CallActive),VolumeKeysOn(),before);
    if(reason!=TIOAAEligible){
        BOOL result=OriginalCreate(self,cmd,argument);
        Step(TIOAAEventCreate,NO,@{@"reason":@(TIOAAReasonName(reason))});
        return result;
    }
    unsigned long rewrites=atomic_load(&Rewrites);
    atomic_fetch_add(&CreateWindow,1);
    BOOL result;
    @try {result=OriginalCreate(self,cmd,argument);}
    @finally {atomic_fetch_sub(&CreateWindow,1);}
    // The player skips its category call when PlayAndRecord is already set (an earlier stock answer left it), and
    // the rewrite needs the call; set Playback here in that case. Then activate even while other audio plays
    // (stock activates only when none does): Playback is not mixable, so that pauses it.
    NSError *categoryError=nil,*activationError=nil;
    BOOL ours=OursShape(Snapshot(session))||SetOursOrPutBack(session,@"player.create",&categoryError);
    BOOL active=ours&&[session setActive:YES error:&activationError];
    Step(TIOAAEventCreate,ours,@{@"reason":@(TIOAAReasonName(reason)),@"rewritten":@(atomic_load(&Rewrites)!=rewrites),
        @"ours":@(ours),@"active":@(active),@"categoryError":@(categoryError.code),@"activationError":@(activationError.code)});
    return result;
}
static BOOL StartHook(id self,SEL cmd) {PlayerEvent();BOOL result=OriginalStart(self,cmd);Step(TIOAAEventStart,NO,nil);return result;}
// Every audio chunk: only the stall guard's clock, no main-queue work.
static BOOL PlayAudioHook(id self,SEL cmd,id data) {PlayerEvent();return OriginalPlayAudio(self,cmd,data);}
// Before the original: it may call handleBufferQueueDrained itself, and that event must come after this one.
static BOOL SendFinishHook(id self,SEL cmd) {PlayerEvent();Step(TIOAAEventSendFinish,NO,nil);return OriginalSendFinish(self,cmd);}
static void DrainedHook(id self,SEL cmd) {PlayerEvent();OriginalDrained(self,cmd);Step(TIOAAEventDrained,NO,nil);}
static BOOL DestroyHook(id self,SEL cmd) {PlayerEvent();BOOL result=OriginalDestroy(self,cmd);Step(TIOAAEventDestroy,NO,nil);return result;}

// The same check the addon makes before every hook: argument count, return type and argument types.
static BOOL Signature(Method m,NSUInteger argc,const char *returnTypes,NSArray<NSString *> *types) {
    if(!m||method_getNumberOfArguments(m)!=argc)return NO;
    char *r=method_copyReturnType(m);BOOL ok=r&&strchr(returnTypes,r[0])!=NULL;free(r);
    for(NSUInteger i=2;i<argc;i++){char *t=method_copyArgumentType(m,(unsigned)i);
        if(!t||![types[i-2] containsString:[NSString stringWithFormat:@"%c",t[0]]])ok=NO;free(t);}
    return ok;
}
BOOL TIOAssistantAudioInstall(void) {
    static BOOL called,installed;if(called)return installed;called=YES;
    Class player=NSClassFromString(@"RayNeoAudioPlayerAdapterImpl");
    Method create=class_getInstanceMethod(player,NSSelectorFromString(@"onCreate:")),start=class_getInstanceMethod(player,NSSelectorFromString(@"onStart")),
        playAudio=class_getInstanceMethod(player,NSSelectorFromString(@"onPlayAudio:")),
        sendFinish=class_getInstanceMethod(player,NSSelectorFromString(@"onSendFinish")),drained=class_getInstanceMethod(player,NSSelectorFromString(@"handleBufferQueueDrained")),
        destroy=class_getInstanceMethod(player,NSSelectorFromString(@"onDestroy"));
    // The method on the shared session's own class (a private subclass would override AVAudioSession's).
    Method category=class_getInstanceMethod(object_getClass(AVAudioSession.sharedInstance),@selector(setCategory:withOptions:error:));
    Class keys=KeysGiveUp()?NSClassFromString(@"Runner.VolumeKeyInterceptor"):Nil;
    Method listen=class_getInstanceMethod(keys,NSSelectorFromString(@"onListenWithArguments:eventSink:"));
    NSString *failure=!player?@"RayNeoAudioPlayerAdapterImpl missing":
        !Signature(create,3,"Bc",@[@"@"])?@"onCreate: missing or signature mismatch":
        !Signature(start,2,"Bc",@[])?@"onStart missing or signature mismatch":
        !Signature(playAudio,3,"Bc",@[@"@"])?@"onPlayAudio: missing or signature mismatch":
        !Signature(sendFinish,2,"Bc",@[])?@"onSendFinish missing or signature mismatch":
        !Signature(drained,2,"v",@[])?@"handleBufferQueueDrained missing or signature mismatch":
        !Signature(destroy,2,"Bc",@[])?@"onDestroy missing or signature mismatch":
        !Signature(category,5,"Bc",@[@"@",@"Q",@"^"])?@"AVAudioSession setCategory:withOptions:error: missing or signature mismatch":
        KeysGiveUp()&&(!Signature(listen,4,"@",@[@"@",@"@"])||!class_getInstanceVariable(keys,"requestedByDart")||!class_getInstanceVariable(keys,"hasListener"))?
            @"Runner.VolumeKeyInterceptor missing or different":nil;
    if(failure){InstallState=[@"not installed: " stringByAppendingString:failure];return NO;}
    WatchCalls();
    OriginalSetCategory=(void *)method_setImplementation(category,(IMP)SetCategoryHook);
    OriginalCreate=(void *)method_setImplementation(create,(IMP)CreateHook);
    OriginalStart=(void *)method_setImplementation(start,(IMP)StartHook);
    OriginalPlayAudio=(void *)method_setImplementation(playAudio,(IMP)PlayAudioHook);
    OriginalSendFinish=(void *)method_setImplementation(sendFinish,(IMP)SendFinishHook);
    OriginalDrained=(void *)method_setImplementation(drained,(IMP)DrainedHook);
    OriginalDestroy=(void *)method_setImplementation(destroy,(IMP)DestroyHook);
    if(listen)OriginalKeyListen=(void *)method_setImplementation(listen,(IMP)KeyListenHook);
#if TIO_WIRE_LOG
    WatchSessionNotifications();
#endif
    InstallState=@"installed";installed=YES;
    return YES;
}
NSString *TIOAssistantAudioInstallState(void) {return InstallState;}

// ---- our own spoken answers ----
TIOAssistantSpeech TIOAssistantAudioSpeechBegin(BOOL (^routeOK)(void)) {
    WatchCalls();
    AVAudioSession *session=AVAudioSession.sharedInstance;
    TIOAAReason reason=TIOAAEligibility(TIOAssistantAudioPausesMusic(),true,atomic_load(&CallActive),VolumeKeysOn(),Snapshot(session));
    if(reason!=TIOAAEligible){Note(@"speech.unmanaged",@{@"reason":@(TIOAAReasonName(reason))});return TIOAssistantSpeechUnmanaged;}
    NSError *categoryError=nil,*activationError=nil;
    NSString *category=session.category,*mode=session.mode;AVAudioSessionCategoryOptions options=session.categoryOptions;
    BOOL took=!OursShape(Snapshot(session));
    if(took&&!SetOursOrPutBack(session,@"speech",&categoryError)){
        Note(@"speech.unmanaged",@{@"categoryError":@(categoryError.code)});return TIOAssistantSpeechUnmanaged;}
    // Nothing will play and no release comes: on 1.0.37 the session gets back what it had (our shape stops the volume keys). Not at once:
    // headphones may show up as a route only a moment later, and the next piece of the answer then finds our shape already set and is spoken.
    // Only the newest one acts: after a release in between, an older one would come too early and with an older category.
    TIOAssistantSpeech (^noAudio)(void)=^TIOAssistantSpeech{
        NSUInteger generation=took?++PutBackGeneration:0;
        if(took&&KeysGiveUp())dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            if(generation==PutBackGeneration&&TIOAAPutsBack(took,Turn.owned,Uptime()-atomic_load(&LastPlayerEvent),Snapshot(session)))
                [session setCategory:category mode:mode options:options error:nil];
        });
        return TIOAssistantSpeechNoAudio;
    };
    // The route is read after the category is set, before anything is activated.
    if(routeOK&&!routeOK()){Note(@"speech.noRoute",nil);return noAudio();}
    if(![session setActive:YES error:&activationError]){Note(@"speech.noRoute",@{@"activationError":@(activationError.code)});return noAudio();}
    Step(TIOAAEventSpeechBegin,YES,nil);
    return TIOAssistantSpeechManaged;
}
void TIOAssistantAudioSpeechEnd(void) {Step(TIOAAEventSpeechEnd,NO,nil);}
