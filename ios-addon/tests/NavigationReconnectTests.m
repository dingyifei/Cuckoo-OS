#import "NavigationService.h"
#import "NavigationGuidance.h"
#import "NativeNavigation.h"
#import "TIOLanguage.h"
#include <assert.h>
#include <math.h>
// MKPlacemark is deprecated on newer SDKs; the service still builds its map items with it.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
// The glasses reconnect by themselves, and a trip is visible outside its page. Three parts, on macOS with fakes:
//  1. TNVSession: a failed session's unresolved file blocks a new session for TNVAbandonFileSeconds, never longer and
//     never less, and a phone that starts sessions by that rule never has two navigation files in flight.
//  2. TIONavigationService's automatic reconnect with an injected clock: attempts at 0, 3 and 8 s, at most three per
//     return to the front, reset at the next return; none while not active, blocked, busy, with no trip, or once a
//     session runs; the glasses coming back while in front. Glasses that Cuckoo OS hasn't asked yet (RayNeo AI 1.0.37).
//     Then the slow retry: with the phone locked too, after 15, 30 and then every 60 s, for as long as the trip runs.
//     Then an ordinary link drop: no try while it is down, 2 s after it is back, and not before the lost file is given up.
//  3. The summary other screens show, in English and Chinese, and the change notification's pacing.
// Built with -DTIO_MAPKIT_ENABLED=1 -DNSHomeDirectory=TIOTestHome.
static NSString *Home;
NSString *NSHomeDirectory(void){assert(Home.length);return Home;}
void TNVLifecycle(NSString *event){}
void TNVReplayPaused(BOOL paused){}

#pragma mark 1. The busy bound
static NSDictionary *SessionFrame(void){return @{@"phase":@"navigating",@"icon":@3,@"meters":@80,@"remainingMeters":@1200,@"remainingSeconds":@600,@"road":@"Battery Street",@"turn":@"Turn right",@"navPoints":@[@[@100,@900],@[@100,@500],@[@900,@500]],@"navHeading":@90};}
static NSDictionary *FileResult(NSString *native){return @{@"eventType":@"fileShareSuccess",@"device":@{@"id":@"peer"},@"taskId":native,@"fileName":@"turbo-navigation.tnv",@"role":@"sender"};}
static void BusyBound(void){
    __block NSTimeInterval now=100;__block TNVSubmitted submit;__block NSUInteger sends=0;
    TNVSession *(^Make)(uint32_t)=^TNVSession *(uint32_t sid){return [[TNVSession alloc]initWithDevice:@"peer" session:sid clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){sends++;submit=done;} cleanup:nil];};
    assert(TNVAbandonFileSeconds==90);
    // The phone's file sender takes the START, then nothing comes back: the 8 s deadline fails the session with its file unresolved.
    TNVSession *a=Make(20);assert([a start:SessionFrame() always:NO]);submit(YES,@"native-a");
    assert(a.active&&a.busy&&a.fileInFlight&&!a.replaceable);
    now+=7.9;[a pump];assert(a.active&&!a.replaceable);
    now+=0.2;[a pump];NSTimeInterval failedAt=now;
    assert(!a.active&&[a.status[@"failed"] boolValue]&&a.busy&&!a.fileInFlight&&!a.replaceable&&![a.status[@"fileAbandoned"] boolValue]);
    now=failedAt+TNVAbandonFileSeconds-0.01;[a pump];assert(!a.replaceable&&![a.status[@"fileAbandoned"] boolValue]);
    now=failedAt+TNVAbandonFileSeconds;assert(a.replaceable&&[a.status[@"fileAbandoned"] boolValue]);
    assert(a.busy&&[a.status[@"busy"] boolValue]&&!a.fileInFlight); // busy keeps its meaning: the OTA gates still wait for that file
    [a consume:FileResult(@"native-a")];assert(!a.busy&&a.replaceable&&![a.status[@"fileAbandoned"] boolValue]); // a late result still settles it
    // The file's own result after the failure frees the session at once, as before.
    TNVSession *b=Make(21);assert([b start:SessionFrame() always:NO]);submit(YES,@"native-b");now+=8.1;[b pump];assert(!b.replaceable);
    [b consume:FileResult(@"native-b")];assert(!b.busy&&b.replaceable);
    // The sender refusing the file frees it at once too.
    TNVSession *c=Make(22);assert([c start:SessionFrame() always:NO]);submit(NO,nil);assert(!c.busy&&c.replaceable&&[c.status[@"failed"] boolValue]);
    // The farewell STOP of a failed session is a file in flight: not replaceable while it is out, and its own failure starts a new bound.
    [b stop];assert(b.active&&b.busy&&!b.replaceable);submit(YES,@"native-stop");now+=8.1;[b pump];NSTimeInterval stopFailed=now;
    assert(!b.active&&b.busy&&!b.replaceable);now=stopFailed+TNVAbandonFileSeconds;assert(b.replaceable);

    // A phone that asks every 0.5 s to start a session, by TNVStart's rule (only when the current one can be replaced),
    // over a link that loses every file. Whenever a new file goes out, every earlier file has either its result or a
    // failure at least TNVAbandonFileSeconds old, measured here from the pump that saw it fail: never two in flight.
    NSMutableArray<TNVSession *> *old=[NSMutableArray new];NSMutableArray<NSNumber *> *failSeen=[NSMutableArray new],*startAt=[NSMutableArray new];
    TNVSession *current=nil;uint32_t sid=30;NSTimeInterval end=now+500;
    while(now<end){
        now+=0.5;[current pump];
        if(current&&[current.status[@"failed"] boolValue]&&failSeen.count<old.count)[failSeen addObject:@(now)];
        if(current&&!current.replaceable)continue;
        for(NSUInteger i=0;i<old.count;i++){TNVSession *o=old[i];assert(!o.active);if(o.busy)assert(i<failSeen.count&&now-failSeen[i].doubleValue>=TNVAbandonFileSeconds-1e-9);}
        TNVSession *next=Make(++sid);NSUInteger before=sends;
        if([next start:SessionFrame() always:NO]){assert(sends==before+1);submit(YES,[NSString stringWithFormat:@"native-%u",sid]);[old addObject:next];[startAt addObject:@(now)];current=next;}
    }
    assert(startAt.count>=5);
    for(NSUInteger i=1;i<startAt.count;i++)assert(startAt[i].doubleValue-startAt[i-1].doubleValue>=8+TNVAbandonFileSeconds); // the 8 s deadline, then the bound
}

#pragma mark 2 and 3. The service
@interface FakeLocator:CLLocationManager
@end
@implementation FakeLocator
- (CLAuthorizationStatus)authorizationStatus{return kCLAuthorizationStatusAuthorizedAlways;}
- (void)requestWhenInUseAuthorization{}
- (void)startUpdatingLocation{}
- (void)stopUpdatingLocation{}
- (void)setAllowsBackgroundLocationUpdates:(BOOL)allow{}         // CoreLocation refuses these in a plain test program
- (void)setPausesLocationUpdatesAutomatically:(BOOL)pauses{}
@end
@interface FakeStep:MKRouteStep
@property MKPolyline *line;
@property NSString *text;
@end
@implementation FakeStep
- (MKPolyline *)polyline{return self.line;}
- (NSString *)instructions{return self.text;}
@end
@interface FakeRoute:MKRoute
@property MKPolyline *line;
@property NSArray<MKRouteStep *> *list;
@end
@implementation FakeRoute
- (MKPolyline *)polyline{return self.line;}
- (NSArray<MKRouteStep *> *)steps{return self.list;}
- (NSTimeInterval)expectedTravelTime{return 1000;}
- (CLLocationDistance)distance{return 1400;}
@end
static const double Trip[4][2]={{37.7955,-122.3937},{37.7990,-122.3996},{37.8008,-122.4040},{37.8024,-122.4058}};
static FakeRoute *TripRoute(void){
    NSArray *text=@[@"Head northwest on The Embarcadero",@"Turn left onto Battery Street",@"Turn right onto Filbert Street",@"Arrive at Coit Tower"];
    CLLocationCoordinate2D c[4];NSMutableArray *steps=[NSMutableArray new];for(int i=0;i<4;i++)c[i]=CLLocationCoordinate2DMake(Trip[i][0],Trip[i][1]);
    for(int i=0;i<4;i++){FakeStep *s=[FakeStep new];CLLocationCoordinate2D two[2]={c[i],c[MIN(i+1,3)]};s.line=[MKPolyline polylineWithCoordinates:two count:2];s.text=text[i];[steps addObject:s];}
    FakeRoute *r=[FakeRoute new];r.line=[MKPolyline polylineWithCoordinates:c count:4];r.list=steps;return r;
}

// The world the service sees. canStart is what TNVStart would say before trying (the music page, a flash, no glasses);
// the session's own state (active, failed, busy, abandoned) blocks a start the same way TNVSession.replaceable does.
// confirm: the glasses accept a START (its snapshot commits). Without it a start is only handed to the file sender, as in
// the app, where the sender's refusal, the 8 s deadline or the glasses' BUSY arrive later as a failure.
@interface World:NSObject
@property NSTimeInterval now;
@property NSString *app,*captions;
@property BOOL accept,active,failed,busy,abandoned,canStart,idle,confirm,gone,background,linkUp,music,slowStop,unasked,late;   // late: the failed session had its START taken; gone: the failure was the glasses' NO_SESSION or STALE; background: the location background mode; unasked: the gate is closed on them
@property NSArray<NSNumber *> *retryGaps;   // nil: no slow retry, so the quick attempts are seen alone
@property NSMutableArray<NSNumber *> *starts;   // the clock at each glasses start
@property NSMutableArray<NSNumber *> *resumes;   // whether each said that the glasses already had the trip
@property NSUInteger stops,opens,closes;   // opens: hand-offs to Apple Maps
@property NSMutableArray *answers;
@end
@implementation World
- (instancetype)init{if((self=[super init])){_now=1000;_app=@"active";_captions=@"idle";_accept=YES;_canStart=YES;_confirm=YES;_linkUp=YES;_starts=[NSMutableArray new];_resumes=[NSMutableArray new];_answers=[NSMutableArray new];}return self;}
- (TIONavigationSeams *)seams{
    TIONavigationSeams *s=[TIONavigationSeams new];World *w=self;
    s.glassesStart=^BOOL(NSDictionary *frame){BOOL ok=w.accept&&!w.music;[w.starts addObject:@(w.now)];[w.resumes addObject:@([frame[@"resume"] isEqual:@YES])];w.active=ok;w.failed=!ok;w.gone=NO;return ok;};
    s.glassesOffer=^(NSDictionary *frame){};
    s.glassesPump=^{};
    s.glassesStop=^{w.stops++;if(!w.slowStop)w.active=NO;}; // slowStop: the STOP is still on its way
    s.glassesStatus=^NSDictionary *{return @{@"active":@(w.active),@"busy":@(w.busy),@"failed":@(w.failed),@"fileAbandoned":@(w.abandoned),@"sessionGone":@(w.gone),@"snapshots":@((w.active&&w.confirm)||w.late?1:0)};};
    s.glassesCanStart=^BOOL{return w.canStart&&!w.music&&w.linkUp&&!w.active&&(!w.busy||w.abandoned);};
    s.linkUp=^BOOL{return w.linkUp;};s.musicOpen=^BOOL{return w.music;};s.closeMusic=^{w.closes++;};
    s.glassesUnasked=^BOOL{return w.unasked;};
    s.captionsStatus=^NSDictionary *{return @{@"phase":w.captions};};
    s.clock=^NSTimeInterval{return w.now;};
    s.appState=^NSString *{return w.app;};
    s.backgroundLocation=^BOOL{return w.background;};s.retryGaps=w.retryGaps;
    s.holdScreen=^(BOOL on){w.idle=on;};
    s.directions=^(MKDirectionsRequest *request,void(^done)(MKRoute *,NSError *)){[w.answers addObject:[done copy]];};
    s.openMaps=^BOOL(NSArray *items,NSDictionary *options){w.opens++;return YES;};
    s.locator=[FakeLocator new];
    return s;
}
@end
static void Post(NSString *name){[NSNotificationCenter.defaultCenter postNotificationName:name object:nil];}
static void Leave(World *w){w.app=@"inactive";Post(@"UIApplicationWillResignActiveNotification");w.app=@"background";Post(@"UIApplicationDidEnterBackgroundNotification");}
static void Return(World *w){w.app=@"active";Post(@"UIApplicationDidBecomeActiveNotification");}
static void GlassesFail(World *w){w.active=NO;w.failed=YES;}
// Ticks every 0.1 s, as the timer does. attempts gets the clock at each automatic attempt a tick makes.
static void Run(TIONavigationService *s,World *w,double seconds,NSMutableArray<NSNumber *> *attempts){
    for(int i=0;i<(int)lround(seconds*10);i++){NSUInteger n=s.reconnectAttempts;w.now+=0.1;[s tick];if(attempts&&s.reconnectAttempts>n)[attempts addObject:@(w.now)];}
}
static void StartTrip(TIONavigationService *s,World *w,BOOL simulated){
    [s setDestination:[[MKMapItem alloc]initWithPlacemark:[[MKPlacemark alloc]initWithCoordinate:CLLocationCoordinate2DMake(Trip[3][0],Trip[3][1])]] name:@"Coit Tower"];
    [s setSimulationStart:CLLocationCoordinate2DMake(Trip[0][0],Trip[0][1])];[s planFrom:CLLocationCoordinate2DMake(Trip[0][0],Trip[0][1]) mode:ModeWalk];
    void(^done)(MKRoute *,NSError *)=w.answers.lastObject;[w.answers removeLastObject];done(TripRoute(),nil);assert(s.guide);
    [s startSimulated:simulated mode:ModeWalk];assert(s.navigating);
}
static BOOL Near(NSNumber *a,double b){return fabs(a.doubleValue-b)<=0.11;}
// A good fix at the trip's start: on a live trip only a fix makes a frame, and a start goes out with a frame.
static void GiveFix(TIONavigationService *s){
    [s locationManager:s.seams.locator didUpdateLocations:@[[[CLLocation alloc]initWithCoordinate:CLLocationCoordinate2DMake(Trip[0][0],Trip[0][1]) altitude:0 horizontalAccuracy:5 verticalAccuracy:-1 course:0 speed:1 timestamp:NSDate.date]]];
}

static void Reconnect(void){
    World *w=[World new];TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];
    NSMutableArray<NSNumber *> *attempts=[NSMutableArray new];
    // A trip with the glasses: the first start is the trip's own, not an attempt.
    StartTrip(s,w,YES);Run(s,w,1,attempts);assert(w.starts.count==1&&w.active&&s.reconnectAttempts==0&&s.summary.glasses==TIONavigationGlassesConnected);

    // Lock: the session fails behind it. Nothing is attempted while the app is not active, however long.
    Leave(w);GlassesFail(w);Run(s,w,60,attempts);
    assert(w.starts.count==1&&!attempts.count&&s.summary.glasses==TIONavigationGlassesLost&&[s.note isEqual:TIOText(@"nav.note.lost")]);
    // Back in front while a start would be refused (the music page): the attempts wait, uncounted.
    w.canStart=NO;Return(w);Run(s,w,10,attempts);
    assert(w.starts.count==1&&!attempts.count&&s.summary.glasses==TIONavigationGlassesReconnecting&&[s.note isEqual:TIOText(@"nav.note.reconnecting")]);
    // Unblocked, but the glasses keep refusing: three attempts at 0, 3 and 8 s, each one start, no alert, then no more.
    w.canStart=YES;w.accept=NO;NSTimeInterval t0=w.now;Run(s,w,200,attempts);
    assert(attempts.count==3&&Near(attempts[0],t0+0.1)&&Near(attempts[1],attempts[0].doubleValue+3)&&Near(attempts[2],attempts[0].doubleValue+8));
    assert(w.starts.count==4&&!s.takePendingAlert&&s.reconnectAttempts==3);
    for(int i=0;i<3;i++)assert(w.starts[1+i].doubleValue-attempts[i].doubleValue<=0.31); // the next frame starts the session
    assert(s.summary.glasses==TIONavigationGlassesLost&&[s.note isEqual:TIOText(@"nav.note.lost")]);

    // The next return resets the count and attempts at once (inside the return itself). This attempt connects; once a
    // session runs nothing more is attempted.
    Leave(w);w.accept=YES;Return(w);assert(s.reconnectAttempts==1);Run(s,w,30,attempts);
    assert(s.reconnectAttempts==1&&w.starts.count==5&&w.active&&s.summary.glasses==TIONavigationGlassesConnected&&!s.note);
    // A failure in front with no return and no glasses event is left to the user (Reconnect glasses), not retried.
    GlassesFail(w);Run(s,w,30,attempts);assert(s.reconnectAttempts==1&&w.starts.count==5&&s.summary.glasses==TIONavigationGlassesLost);
    // The glasses come back while in front: an attempt not yet spent goes at once (its spacing has passed).
    Post(@"TIOProtocolDeviceDidChange");assert(s.reconnectAttempts==2);Run(s,w,1,attempts);assert(s.reconnectAttempts==2&&w.starts.count==6&&w.active);
    // The glasses coming back while not active do nothing.
    Leave(w);GlassesFail(w);Run(s,w,1,attempts);Post(@"TIOProtocolDeviceDidChange");Run(s,w,10,attempts);assert(s.reconnectAttempts==2&&w.starts.count==6);

    // Captions holding the glasses: no attempt until they let go.
    w.captions=@"running";Return(w);Run(s,w,10,attempts);assert(s.reconnectAttempts==0&&w.starts.count==6);
    w.captions=@"idle";Run(s,w,1,attempts);assert(s.reconnectAttempts==1&&w.starts.count==7&&w.active);
    // A failed session's unresolved file blocks until it is abandoned; the attempt goes then, inside the window.
    Leave(w);GlassesFail(w);w.busy=YES;Return(w);Run(s,w,30,attempts);assert(s.reconnectAttempts==0&&w.starts.count==7);
    assert(![s reconnect]); // Reconnect glasses says busy, as before
    w.abandoned=YES;Run(s,w,1,attempts);assert(s.reconnectAttempts==1&&w.starts.count==8);w.busy=w.abandoned=NO;
    // The window ends 120 s after the return: a start that becomes possible later is not attempted.
    Leave(w);GlassesFail(w);w.canStart=NO;Return(w);Run(s,w,125,attempts);w.canStart=YES;Run(s,w,10,attempts);
    assert(s.reconnectAttempts==0&&w.starts.count==8&&s.summary.glasses==TIONavigationGlassesLost&&[s.note isEqual:TIOText(@"nav.note.lost")]);
    // The manual Reconnect stays: the next frame starts the session.
    assert([s reconnect]);Run(s,w,1,attempts);assert(w.starts.count==9&&w.active&&s.reconnectAttempts==0);

    // An attempt that is handed off but never accepted (the link still waking up after a lock) keeps the window open:
    // the first fails 2 s later, the second's file never resolves (the 8 s deadline, busy until the bound), and the
    // third goes once that file is abandoned, still inside the window. Then the glasses are lost, and nothing more.
    Leave(w);GlassesFail(w);Run(s,w,1,attempts);w.confirm=NO;Return(w);NSTimeInterval back=w.now;[attempts removeAllObjects];
    assert(s.reconnectAttempts==1);Run(s,w,2,attempts);assert(w.starts.count==10&&w.active&&s.summary.glasses==TIONavigationGlassesConnected);
    GlassesFail(w);Run(s,w,0.1,attempts);assert(s.summary.glasses==TIONavigationGlassesReconnecting&&[s.note isEqual:TIOText(@"nav.note.reconnecting")]);
    Run(s,w,1.5,attempts);assert(attempts.count==1&&Near(attempts[0],back+3)&&s.reconnectAttempts==2&&w.starts.count==11&&w.active);
    Run(s,w,8,attempts);GlassesFail(w);w.busy=YES;Run(s,w,60,attempts);assert(s.reconnectAttempts==2&&w.starts.count==11&&s.summary.glasses==TIONavigationGlassesReconnecting);
    w.abandoned=YES;Run(s,w,1,attempts);assert(s.reconnectAttempts==3&&attempts.count==2&&w.starts.count==12&&w.now-back<120);
    w.busy=w.abandoned=NO;GlassesFail(w);Run(s,w,0.1,attempts);assert(s.summary.glasses==TIONavigationGlassesLost&&[s.note isEqual:TIOText(@"nav.note.lost")]);
    Run(s,w,100,attempts);assert(s.reconnectAttempts==3&&w.starts.count==12&&!s.takePendingAlert);
    // The window closes when the glasses accept an attempt's START, not when it is handed off: a later failure waits for the user.
    Leave(w);Return(w);Run(s,w,1,attempts);assert(s.reconnectAttempts==1&&w.starts.count==13&&w.active);
    Run(s,w,5,attempts);w.confirm=YES;Run(s,w,0.1,attempts);GlassesFail(w);Run(s,w,30,attempts);
    assert(s.reconnectAttempts==1&&w.starts.count==13&&s.summary.glasses==TIONavigationGlassesLost);
    assert([s reconnect]);Run(s,w,1,attempts);assert(w.starts.count==14&&w.active);

    // The glasses answer that the session is gone (NO_SESSION or STALE; their page may have been closed on purpose, and
    // the phone cannot tell): no automatic attempt at this return, the next, or the glasses coming back, and the note
    // says lost, not reconnecting. The manual Reconnect still works and clears it.
    w.gone=YES;GlassesFail(w);Run(s,w,0.1,attempts);assert(s.summary.glasses==TIONavigationGlassesLost&&[s.note isEqual:TIOText(@"nav.note.lost")]);
    Leave(w);Return(w);Run(s,w,30,attempts);Post(@"TIOProtocolDeviceDidChange");Run(s,w,10,attempts);
    assert(s.reconnectAttempts==0&&w.starts.count==14&&s.summary.glasses==TIONavigationGlassesLost&&[s.note isEqual:TIOText(@"nav.note.lost")]);
    Leave(w);Return(w);Run(s,w,10,attempts);assert(s.reconnectAttempts==0&&w.starts.count==14);
    assert([s reconnect]);Run(s,w,1,attempts);assert(w.starts.count==15&&w.active&&!w.gone);
    // A timeout or a lost link after that is retried as before (the window of the last return is still open).
    GlassesFail(w);Run(s,w,1,attempts);assert(s.reconnectAttempts==1&&w.starts.count==16&&w.active);

    // No trip: a return attempts nothing, and opens no window.
    [s endTripWithReason:@"test"];assert(!s.navigating&&[s.endReason isEqual:@"test"]&&s.summary.glasses==TIONavigationGlassesNone);
    Leave(w);GlassesFail(w);Return(w);Run(s,w,10,attempts);assert(s.reconnectAttempts==0&&w.starts.count==16&&[[s valueForKey:@"autoUntil"] doubleValue]==0);
    Post(@"TIOProtocolDeviceDidChange");assert([[s valueForKey:@"autoUntil"] doubleValue]==0);
    // So a trip started soon after connects through its own start, and a failure in front waits for the next return.
    StartTrip(s,w,YES);Run(s,w,1,attempts);assert(w.starts.count==17&&w.active&&s.reconnectAttempts==0);
    GlassesFail(w);Run(s,w,30,attempts);assert(s.reconnectAttempts==0&&w.starts.count==17&&s.summary.glasses==TIONavigationGlassesLost);
    // Ending a trip closes an open window: no attempt reaches the next trip.
    w.confirm=NO;Leave(w);Return(w);assert(s.reconnectAttempts==1);Run(s,w,1,attempts);assert(w.starts.count==18&&w.active);
    GlassesFail(w);Run(s,w,0.1,attempts);assert(s.summary.glasses==TIONavigationGlassesReconnecting); // the window is open: two attempts to come
    [s endTripWithReason:@"test"];assert([[s valueForKey:@"autoUntil"] doubleValue]==0);w.confirm=YES;
    StartTrip(s,w,YES);Run(s,w,1,attempts);assert(w.starts.count==19&&w.active);
    GlassesFail(w);Run(s,w,30,attempts);assert(s.reconnectAttempts==1&&w.starts.count==19&&s.summary.glasses==TIONavigationGlassesLost);
    [s endTripWithReason:@"test"];
}

// The gate (ProtocolContext.h): while it is closed a start is refused, as without glasses. Opening and closing post the device notice.
static void Gate(World *w,BOOL open){w.unasked=!open;w.canStart=w.accept=open;Post(@"TIOProtocolDeviceDidChange");}
@interface Page:NSObject<TIONavigationServiceDelegate>
@end
@implementation Page
- (void)navigationServiceChanged:(TIONavigationService *)service{}
- (void)navigationServiceTicked:(TIONavigationService *)service{}
- (void)navigationService:(TIONavigationService *)service simulatedTo:(CLLocationCoordinate2D)position{}
- (void)navigationService:(TIONavigationService *)service foundRoute:(BOOL)reroute{}
- (void)navigationServiceFirstFix:(TIONavigationService *)service{}
- (void)navigationService:(TIONavigationService *)service showsUserLocation:(BOOL)shows{}
@end
static void Unasked(void){
    World *w=[World new];TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];Page *page=[Page new];
    NSString *ask=TIOText(@"hub.ask.message");NSArray *question=@[TIOText(@"hub.ask.title"),ask];
    BOOL (^Says)(NSUInteger)=^BOOL(NSUInteger starts){return w.starts.count==starts&&s.reconnectAttempts==0&&s.summary.glasses==TIONavigationGlassesLost&&[s.note isEqual:ask];};
    [s attachPage:page];[s pageWillAppear:page];Gate(w,NO);
    // Start: the hub's question in place of "check that the glasses are connected", once.
    StartTrip(s,w,YES);Run(s,w,1,nil);assert(Says(1)&&[[s takePendingAlert] isEqual:question]);
    Run(s,w,10,nil);assert(Says(1)&&!s.takePendingAlert);
    // Reconnect glasses puts it again at once, also while an old file would make it say busy, and starts nothing.
    w.busy=YES;assert([s reconnect]&&[[s takePendingAlert] isEqual:question]);w.busy=NO;Run(s,w,10,nil);assert(Says(1)&&!s.takePendingAlert);
    // Other glasses, not asked either, and a return to the front: no "Reconnecting".
    Gate(w,NO);assert(Says(1));Leave(w);Return(w);Run(s,w,10,nil);assert(Says(1)&&!s.takePendingAlert);
    // The answer opens the gate: the route goes to the glasses by itself.
    Gate(w,YES);assert(s.reconnectAttempts==1&&[s.note isEqual:TIOText(@"nav.note.reconnecting")]);
    Run(s,w,1,nil);assert(w.starts.count==2&&w.active&&!s.note&&s.summary.glasses==TIONavigationGlassesConnected&&!s.takePendingAlert);
    // The gate closes during the trip, which ends the session: the question, not "Lost the glasses connection".
    Gate(w,NO);GlassesFail(w);Run(s,w,0.1,nil);assert(Says(2)&&[[s takePendingAlert] isEqual:question]);
    Run(s,w,130,nil);assert(Says(2)&&!s.takePendingAlert);
    // With all attempts spent and the session gone on the glasses, the answer to a question behind Reconnect still brings the route back.
    [s setValue:@3 forKey:@"reconnectAttempts"];[s setValue:@YES forKey:@"glassesGone"];
    assert([s reconnect]&&s.takePendingAlert);Gate(w,YES);Run(s,w,1,nil);assert(w.starts.count==3&&w.active);
    // Lost first (glasses that restarted with another system, and said the session is gone), and the gate closes after that: the
    // question too, once. Its answer brings "Reconnecting" while a start must wait, and then the route.
    w.gone=YES;GlassesFail(w);Run(s,w,0.1,nil);assert([s.note isEqual:TIOText(@"nav.note.lost")]&&!s.takePendingAlert);
    Gate(w,NO);assert(Says(3)&&[[s takePendingAlert] isEqual:question]);Gate(w,NO);Leave(w);Return(w);Run(s,w,10,nil);assert(Says(3)&&!s.takePendingAlert);
    w.busy=YES;Gate(w,YES);assert([s.note isEqual:TIOText(@"nav.note.reconnecting")]);w.busy=NO;Run(s,w,1,nil);assert(w.starts.count==4&&w.active);
    // No page on screen: the note alone, for the hub asks before it opens the page. Also when the gate closes after the loss.
    assert(s.delegate==page);[s pageClosed];Gate(w,NO);GlassesFail(w);Run(s,w,0.1,nil);assert(Says(4)&&!s.takePendingAlert);
    Gate(w,YES);Run(s,w,1,nil);assert(w.starts.count==5&&w.active);GlassesFail(w);Run(s,w,0.1,nil);Gate(w,NO);assert(Says(5)&&!s.takePendingAlert);
    [s endTripWithReason:@"test"];assert(!s.takePendingAlert);
    // A live trip in a GPS gap: the phone's own try is decided while the gate is open, and the gate closes before the next fix. The question too.
    Gate(w,YES);[s pageWillAppear:page];StartTrip(s,w,NO);GiveFix(s);assert(w.starts.count==6&&w.active);
    Leave(w);GlassesFail(w);Run(s,w,0.1,nil);Return(w);assert(!s.glassesTried&&s.reconnectAttempts==1);
    Gate(w,NO);GiveFix(s);assert(s.glassesTried&&Says(6)&&[[s takePendingAlert] isEqual:question]);
    Gate(w,YES);GiveFix(s);assert(w.starts.count==7&&w.active&&!s.takePendingAlert);[s endTripWithReason:@"test"];
    // Apple Maps is to open, the START is handed over, and the gate closes before the glasses answer: the question alone, not "Glasses didn't start".
    w.confirm=NO;StartTrip(s,w,YES);[s openAppleMapsAfterGlasses];Run(s,w,1,nil);assert(w.starts.count==8&&w.active&&!w.opens);
    Gate(w,NO);GlassesFail(w);Run(s,w,1,nil);assert(Says(8)&&!w.opens&&[[s takePendingAlert] isEqual:question]);[s endTripWithReason:@"test"];
    // The music page was up when the gate closed: the question comes at once, not after the 6 s a start waits for that page, which is asked to close all the same.
    w.confirm=w.music=YES;StartTrip(s,w,YES);Run(s,w,0.5,nil);assert(w.closes==1&&Says(9)&&[[s takePendingAlert] isEqual:question]);
    Gate(w,YES);Run(s,w,1,nil);assert(w.starts.count==9);w.music=NO;Run(s,w,0.5,nil);assert(w.starts.count==10&&w.active);[s endTripWithReason:@"test"];
    assert(s.delegate==page); // the service holds the page weakly: this keeps it to the end
}

// The slow retry: what happens on a trip with the phone in a pocket. The quick attempts above need the app in front.
static void SlowRetry(void){
    assert([[TIONavigationSeams appSeams].retryGaps isEqual:(@[@15,@30,@60])]); // the app has it on
    World *w=[World new];w.background=YES;w.retryGaps=@[@15,@30,@60];TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];
    // Start, then straight to Apple Maps or the lock screen before the first frame: the glasses start all the same.
    StartTrip(s,w,YES);Leave(w);Run(s,w,1,nil);assert(w.starts.count==1&&w.active&&s.summary.glasses==TIONavigationGlassesConnected);
    // Locked, the link drops: nothing for 15 s, then one start, which the glasses accept.
    GlassesFail(w);Run(s,w,14.5,nil);assert(w.starts.count==1&&s.summary.glasses==TIONavigationGlassesLost);
    Run(s,w,1.5,nil);assert(w.starts.count==2&&w.active&&s.reconnectAttempts==0&&s.summary.glasses==TIONavigationGlassesConnected);
    Run(s,w,60,nil);assert(w.starts.count==2); // connected: no more
    // Refused each time: 15, 30, 60, 60 s apart and on, never an alert.
    w.accept=NO;GlassesFail(w);NSTimeInterval last=w.now;Run(s,w,200,nil);
    const double gaps[]={15,30,60,60};assert(w.starts.count==6);
    for(int i=0;i<4;i++){double gap=w.starts[2+i].doubleValue-last;assert(gap>=gaps[i]&&gap<=gaps[i]+1);last=w.starts[2+i].doubleValue;}
    assert(!s.takePendingAlert&&s.navigating);
    // The link comes back during a long gap: the next try is 2 s away, not a minute.
    Run(s,w,5,nil);NSUInteger n=w.starts.count;Post(@"TIOProtocolDeviceDidChange");w.accept=YES;Run(s,w,2.5,nil);assert(w.starts.count==n+1&&w.active);
    Run(s,w,1,nil);
    // While a start would be refused (the music page, a flash, no glasses) it waits without trying, and goes once nothing does.
    n=w.starts.count;w.canStart=NO;GlassesFail(w);Run(s,w,200,nil);assert(w.starts.count==n);w.canStart=YES;Run(s,w,0.5,nil);assert(w.starts.count==n+1&&w.active);
    w.captions=@"running";GlassesFail(w);Run(s,w,60,nil);assert(w.starts.count==n+1);w.captions=@"idle";Run(s,w,0.5,nil);assert(w.starts.count==n+2&&w.active);
    // The glasses said the session is gone: left to the user, as before.
    [s endTripWithReason:@"test"];StartTrip(s,w,YES);Run(s,w,1,nil);assert(w.active); // a new trip: the simulated one would arrive below
    n=w.starts.count;w.gone=YES;GlassesFail(w);Run(s,w,300,nil);assert(w.starts.count==n&&s.summary.glasses==TIONavigationGlassesLost);
    Return(w);Run(s,w,30,nil);assert(w.starts.count==n);assert([s reconnect]);Run(s,w,1,nil);assert(w.starts.count==n+1&&w.active);
    // In front, once the return's window is over, a loss is retried too (a phone on a handlebar or in a car).
    Run(s,w,130,nil);GlassesFail(w);Run(s,w,14.5,nil);assert(w.starts.count==n+1);Run(s,w,1.5,nil);assert(w.starts.count==n+2&&w.active&&s.reconnectAttempts==0);
    // A trip's end stops it.
    GlassesFail(w);Run(s,w,5,nil);[s endTripWithReason:@"test"];n=w.starts.count;Run(s,w,200,nil);assert(w.starts.count==n);
    // Refused at the trip's start (the music page is open on the glasses): the alert is left, and when the page closes the
    // glasses start by themselves; an alert nobody saw is withdrawn, since it is no longer true.
    w.accept=NO;StartTrip(s,w,YES);Run(s,w,1,nil);assert(w.starts.count==n+1&&[s valueForKey:@"pendingAlert"]);
    w.accept=YES;w.canStart=NO;Run(s,w,100,nil);assert(w.starts.count==n+1);w.canStart=YES;Run(s,w,0.5,nil);assert(w.starts.count==n+2&&w.active&&!s.takePendingAlert);
    [s endTripWithReason:@"test"];
    // Without the location background mode the app is about to be suspended: a fix that still comes behind the lock starts nothing, neither
    // the trip's first start nor, after a loss, a retry. In front the first start goes with the next fix.
    w.background=NO;StartTrip(s,w,NO);n=w.starts.count;Leave(w);GiveFix(s);assert(w.starts.count==n&&!s.glassesTried);
    Return(w);GiveFix(s);assert(w.starts.count==n+1&&w.active);
    Leave(w);GlassesFail(w);for(int i=0;i<10;i++){Run(s,w,10,nil);GiveFix(s);}assert(w.starts.count==n+1&&s.glassesTried);[s endTripWithReason:@"test"];
}

// An ordinary link drop, as ProtocolContext.m announces it: TIOProtocolLinkDidChange, with the device unchanged.
static void SetLink(World *w,BOOL up){w.linkUp=up;Post(@"TIOProtocolLinkDidChange");}
static void LinkDrop(void){
    World *w=[World new];w.background=YES;w.retryGaps=@[@15,@30,@60];TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];
    SetLink(w,NO);SetLink(w,YES);assert(![[s valueForKey:@"autoUntil"] doubleValue]&&![[s valueForKey:@"autoNextAt"] doubleValue]); // no trip: no window opens and no try is set
    StartTrip(s,w,YES);Run(s,w,1,nil);Leave(w);assert(w.starts.count==1&&w.active);
    // The phone in a pocket, the link gone for 10 s with a file on its way. The link is back long before the file is given up,
    // and no START goes out until then: the route returns up to a minute and a half after the failure, not after 15 s.
    GlassesFail(w);w.busy=YES;SetLink(w,NO);Run(s,w,10,nil);SetLink(w,YES);Run(s,w,79,nil);assert(w.starts.count==1&&s.summary.glasses==TIONavigationGlassesLost);
    w.abandoned=YES;Run(s,w,0.5,nil);assert(w.starts.count==2&&w.active);w.busy=w.abandoned=NO;Run(s,w,1,nil);
    // No file on its way, the link gone for 40 s: no try into the dead link, then one 2 s after it is back, though it was due long before.
    GlassesFail(w);SetLink(w,NO);Run(s,w,40,nil);assert(w.starts.count==2);
    SetLink(w,YES);Run(s,w,1.5,nil);assert(w.starts.count==2);Run(s,w,1,nil);assert(w.starts.count==3&&w.active&&s.reconnectAttempts==0);
    // The same in front, where the quick attempts do it.
    Return(w);Run(s,w,1,nil);GlassesFail(w);SetLink(w,NO);Run(s,w,5,nil);assert(w.starts.count==3&&s.reconnectAttempts==0);
    SetLink(w,YES);Run(s,w,1.5,nil);assert(w.starts.count==3);Run(s,w,1,nil);assert(w.starts.count==4&&w.active&&s.reconnectAttempts==1);
    // A link that returns under a running session starts nothing.
    SetLink(w,NO);SetLink(w,YES);Run(s,w,5,nil);assert(w.starts.count==4&&s.reconnectAttempts==1);[s endTripWithReason:@"test"];
    // A live trip in a tunnel: the retry is decided with the link up, then the link drops, and the next fix comes before it is back.
    // Nothing goes into the dead link; the glasses read as lost, and the try goes with the first fix from 2 s after the link is back.
    StartTrip(s,w,NO);GiveFix(s);assert(w.starts.count==5&&w.active);Leave(w);GlassesFail(w);Run(s,w,16,nil);assert(w.starts.count==5&&!s.glassesTried);
    SetLink(w,NO);GiveFix(s);assert(w.starts.count==5&&s.glassesTried&&s.summary.glasses==TIONavigationGlassesLost&&[s.note isEqual:TIOText(@"nav.note.lost")]);
    Run(s,w,30,nil);SetLink(w,YES);Run(s,w,1.5,nil);GiveFix(s);assert(w.starts.count==5);Run(s,w,1,nil);GiveFix(s);assert(w.starts.count==6&&w.active);[s endTripWithReason:@"test"];
}

// Which STARTs say that the glasses already had the trip: every one after they took one of this trip, and no other.
static void Resume(void){
    World *w=[World new];w.background=YES;w.retryGaps=@[@15,@30,@60];TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];
    BOOL(^Said)(NSArray *)=^BOOL(NSArray *want){if(![w.resumes isEqual:want]){fprintf(stderr,"resumes %s\n",w.resumes.description.UTF8String);return NO;}return YES;};
    // A first START, then a retry of one the glasses never took: neither goes on with anything.
    w.confirm=NO;StartTrip(s,w,YES);Run(s,w,1,nil);assert(Said(@[@NO]));GlassesFail(w);Run(s,w,16,nil);assert(Said(@[@NO,@NO])&&w.active);
    // They take that one. The link drops and comes back: the quick attempt in front says so.
    w.confirm=YES;Run(s,w,1,nil);GlassesFail(w);SetLink(w,NO);Run(s,w,5,nil);SetLink(w,YES);Run(s,w,3,nil);assert(Said(@[@NO,@NO,@YES])&&w.active&&s.reconnectAttempts==1);
    // So do the slow retry behind a lock, one after a retry that was not taken, and Reconnect glasses.
    Run(s,w,1,nil);Leave(w);w.confirm=NO;GlassesFail(w);Run(s,w,16,nil);assert(Said(@[@NO,@NO,@YES,@YES]));GlassesFail(w);Run(s,w,31,nil);assert(Said(@[@NO,@NO,@YES,@YES,@YES]));
    w.confirm=YES;Run(s,w,1,nil);w.app=@"active";assert([s reconnect]);Run(s,w,1,nil);assert(Said(@[@NO,@NO,@YES,@YES,@YES,@YES])&&w.active);
    // A new trip is a new trip, also right after that one, and also when the last one never ended on the glasses.
    [s endTripWithReason:@"test"];[w.resumes removeAllObjects];StartTrip(s,w,YES);Run(s,w,1,nil);assert(Said(@[@NO])&&w.active);
    GlassesFail(w);[s endTripWithReason:@"test"];StartTrip(s,w,YES);Run(s,w,1,nil);assert(Said(@[@NO,@NO]));[s endTripWithReason:@"test"];
    // Taken and lost again between two ticks: it was taken.
    [w.resumes removeAllObjects];w.confirm=NO;StartTrip(s,w,YES);Run(s,w,1,nil);w.late=YES;GlassesFail(w);Run(s,w,0.1,nil);w.late=NO;Run(s,w,16,nil);assert(Said(@[@NO,@YES]));[s endTripWithReason:@"test"];
}

// Apple Maps after a start: only once the glasses have the trip, so a refusal is read here and not behind Apple Maps.
static void HandOff(void){
    World *w=[World new];TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];
    w.confirm=NO;StartTrip(s,w,YES);[s openAppleMapsAfterGlasses];Run(s,w,1,nil);assert(w.starts.count==1&&!w.opens); // handed over, not answered
    w.confirm=YES;Run(s,w,0.1,nil);assert(w.opens==1);Run(s,w,20,nil);assert(w.opens==1);[s endTripWithReason:@"test"];
    // Refused on the phone (the music page): Turbo stays in front with its alert.
    w.accept=NO;StartTrip(s,w,YES);[s openAppleMapsAfterGlasses];Run(s,w,20,nil);
    assert(w.opens==1&&s.navigating&&[s.note isEqual:TIOText(@"nav.note.navigating")]&&[s.takePendingAlert.firstObject isEqual:TIOText(@"nav.alert.glasses.title")]);[s endTripWithReason:@"test"];
    // Refused by the glasses' answer: the same, with an alert of its own.
    w.accept=YES;w.confirm=NO;StartTrip(s,w,YES);[s openAppleMapsAfterGlasses];Run(s,w,1,nil);assert(w.active&&w.opens==1);
    GlassesFail(w);Run(s,w,20,nil);assert(w.opens==1&&[s.note isEqual:TIOText(@"nav.note.lost")]&&[s.takePendingAlert.firstObject isEqual:TIOText(@"nav.alert.glasses.title")]);[s endTripWithReason:@"test"];
    // No answer at all: Apple Maps opens after 8 s, as before.
    StartTrip(s,w,YES);[s openAppleMapsAfterGlasses];Run(s,w,7.5,nil);assert(w.opens==1);Run(s,w,1,nil);assert(w.opens==2);[s endTripWithReason:@"test"];
}

// The glasses' music page is open when the user starts a trip: the phone closes it, and the route follows.
static void MusicPage(void){
    World *w=[World new];w.background=YES;w.retryGaps=@[@15,@30,@60];TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];
    // Asked once, no start while the page is there, then one 1 s after it is gone; Apple Maps opens over a running route.
    w.music=YES;StartTrip(s,w,YES);[s openAppleMapsAfterGlasses];Run(s,w,2,nil);
    assert(w.closes==1&&!w.starts.count&&!w.opens&&!s.glassesTried&&s.summary.glasses==TIONavigationGlassesReconnecting);
    w.music=NO;Run(s,w,0.8,nil);assert(!w.starts.count);Run(s,w,0.7,nil);assert(w.starts.count==1&&w.active&&w.opens==1&&w.closes==1&&!s.takePendingAlert);
    [s endTripWithReason:@"test"];
    // It does not close: after 6 s the start is refused, with the alert as before, and Apple Maps stays shut.
    w.music=YES;StartTrip(s,w,YES);[s openAppleMapsAfterGlasses];Run(s,w,5.5,nil);assert(w.closes==2&&w.starts.count==1);
    Run(s,w,1,nil);assert(w.starts.count==2&&w.opens==1&&[s.takePendingAlert.firstObject isEqual:TIOText(@"nav.alert.glasses.title")]);
    // The phone's own tries close nothing and wait, however long the page is up; once it is gone the route comes.
    Run(s,w,120,nil);assert(w.starts.count==2&&w.closes==2&&s.glassesTried);w.music=NO;Run(s,w,0.5,nil);assert(w.starts.count==3&&w.active);
    // Reconnect glasses is the user's word again.
    w.music=YES;assert([s reconnect]);Run(s,w,0.5,nil);assert(w.closes==3&&w.starts.count==3);
    w.music=NO;Run(s,w,1.5,nil);assert(w.starts.count==4&&w.active);[s endTripWithReason:@"test"];
    // So it is while a try of the phone's own still waits for a fix: the page is closed for it too.
    StartTrip(s,w,NO);GiveFix(s);assert(w.starts.count==5&&w.active);GlassesFail(w);Run(s,w,16,nil);assert(!s.glassesTried);
    w.music=YES;assert([s reconnect]);GiveFix(s);assert(w.closes==4&&w.starts.count==5&&!s.glassesTried);
    w.music=NO;GiveFix(s);w.now+=1.1;GiveFix(s);assert(w.starts.count==6&&w.active);[s endTripWithReason:@"test"];
    // Captions hold the glasses: the start is refused for them, and the music page is left alone.
    w.music=YES;w.captions=@"running";StartTrip(s,w,YES);Run(s,w,2,nil);assert(w.closes==4&&s.glassesTried&&w.starts.count==6);[s endTripWithReason:@"test"];
    // Reconnect glasses while the route runs: the old session's STOP is still on its way and would refuse the start. The start waits, no alert.
    w.music=NO;w.captions=@"idle";StartTrip(s,w,YES);Run(s,w,1,nil);assert(w.starts.count==7&&w.active);
    w.slowStop=YES;assert([s reconnect]&&w.active);Run(s,w,1,nil);assert(w.starts.count==7&&!s.glassesTried);
    w.slowStop=NO;w.active=NO;Run(s,w,0.5,nil);assert(w.starts.count==8&&w.active&&!s.takePendingAlert);[s endTripWithReason:@"test"];
    // A first fix 6 s after the tap, then a page that takes 5 s to close: Apple Maps does not open meanwhile, but on the answer to the start
    // that follows, or 8 s after it without one.
    w.music=YES;w.confirm=NO;NSUInteger n=w.opens;StartTrip(s,w,NO);[s openAppleMapsAfterGlasses];Run(s,w,6,nil);GiveFix(s);assert(w.closes==5);
    Run(s,w,4,nil);assert(w.opens==n&&w.starts.count==8);w.music=NO;GiveFix(s);Run(s,w,1.1,nil);GiveFix(s);assert(w.starts.count==9);
    Run(s,w,7.5,nil);assert(w.opens==n);Run(s,w,1,nil);assert(w.opens==n+1);[s endTripWithReason:@"test"];
}

static void Summary(void){
    NSString *language=TIOUILanguageOverride();
    World *w=[World new];TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];
    NSMutableArray<NSArray *> *posts=[NSMutableArray new]; // clock, summary and userInfo at each notification
    id token=[NSNotificationCenter.defaultCenter addObserverForName:TIONavigationServiceDidChangeNotification object:s queue:nil usingBlock:^(NSNotification *n){[posts addObject:@[@(w.now),[s summary],n.userInfo?:@{}]];}];
    // The tray reads the notice by name and userInfo only (NavigationNotice.h): the same name, the summary's running, minutes
    // and arrival. Minutes are never 0: at least 1 under way, -1 when not known or arrived.
    assert([TIONavigationServiceDidChangeNotification isEqualToString:@"TIONavigationServiceDidChange"]);
    void (^NoticeMatches)(void)=^{for(NSArray *p in posts){TIONavigationSummary *at=p[1];
        assert([p[2] isEqual:(@{@"running":@(at.running),@"minutesLeft":@(at.minutesLeft),@"arrived":@(at.arrived)})]&&at.minutesLeft!=0&&at.minutesLeft>=-1);}};
    TIOSetUILanguageOverride(@"en");
    assert(!s.summary.running&&!s.summary.title&&s.summary.minutesLeft==-1&&s.summary.glasses==TIONavigationGlassesNone&&!TIONavigationStrip(s.summary)&&!TIONavigationStrip(nil));
    // A live trip: the numbers come from the last frame.
    StartTrip(s,w,NO);assert(posts.count==1&&[posts[0][1] running]&&[posts[0][2][@"running"] isEqual:@YES]);
    [s setValue:@{@"icon":@(TIOGuideIconLeft),@"meters":@120,@"remainingSeconds":@660} forKey:@"display"];
    TIONavigationSummary *m=s.summary;
    assert(m.running&&!m.simulated&&!m.arrived&&[m.destinationName isEqual:@"Coit Tower"]&&m.minutesLeft==11);
    assert([m.title isEqual:@"Navigating to Coit Tower"]&&[m.detail isEqual:@"Turn left in 120 m · 11 min left"]);
    assert(m.glasses==TIONavigationGlassesReconnecting&&[m.glassesText isEqual:@"Connecting glasses…"]);
    // Home's strip for it: the summary's title and detail line.
    assert([TIONavigationStrip(m) isEqual:(@{@"symbol":@"location.north.fill",@"title":@"Navigating to Coit Tower",@"detail":@"Turn left in 120 m · 11 min left"})]);
    TIOSetUILanguageOverride(@"zh");m=s.summary;
    assert([m.title isEqual:@"正在导航前往Coit Tower"]&&[m.detail isEqual:@"120 米后左转 · 剩余 11 分钟"]&&[m.glassesText isEqual:@"正在连接眼镜…"]);
    assert([TIONavigationStrip(m) isEqual:(@{@"symbol":@"location.north.fill",@"title":@"正在导航前往Coit Tower",@"detail":@"120 米后左转 · 剩余 11 分钟"})]);
    // Numbers that change every 0.1 s are announced at most once a second.
    TIOSetUILanguageOverride(@"en");[posts removeAllObjects];
    for(int i=0;i<50;i++){w.now+=0.1;[s setValue:@{@"icon":@(TIOGuideIconLeft),@"meters":@(500-10*i),@"remainingSeconds":@660} forKey:@"display"];[s tick];}
    assert(posts.count>=4&&posts.count<=6);for(NSUInteger i=1;i<posts.count;i++)assert([posts[i][0] doubleValue]-[posts[i-1][0] doubleValue]>=1-1e-9);
    assert([posts.lastObject[2] isEqual:(@{@"running":@YES,@"minutesLeft":@11,@"arrived":@NO})]);
    [s endTripWithReason:@"test"];assert(![posts.lastObject[1] running]&&[posts.lastObject[2] isEqual:(@{@"running":@NO,@"minutesLeft":@-1,@"arrived":@NO})]&&!TIONavigationStrip(s.summary));
    NoticeMatches();

    // A simulated trip: connected, then the glasses lost (no return, so no attempt), each announced at once.
    w.now+=5;[posts removeAllObjects];StartTrip(s,w,YES);assert(posts.count==1);
    w.now+=0.3;[s tick];assert(posts.count==2&&[posts[1][1] glasses]==TIONavigationGlassesConnected);
    m=s.summary;assert(m.simulated&&[m.title isEqual:@"Simulating a trip to Coit Tower"]&&[m.glassesText isEqual:@"Glasses connected"]&&m.minutesLeft>0&&[m.detail hasSuffix:@" min left"]);
    NSDictionary *strip=TIONavigationStrip(m);
    assert([strip[@"symbol"] isEqual:@"location.north.fill"]&&[strip[@"title"] isEqual:@"Simulating a trip to Coit Tower"]&&[strip[@"detail"] isEqual:m.detail]&&strip.count==3);
    TIOSetUILanguageOverride(@"zh");m=s.summary;assert([m.title isEqual:@"正在模拟前往Coit Tower"]&&[m.glassesText isEqual:@"眼镜已连接"]&&[m.detail containsString:@" · 剩余 "]);
    assert([TIONavigationStrip(m)[@"title"] isEqual:@"正在模拟前往Coit Tower"]&&[TIONavigationStrip(m)[@"detail"] isEqual:m.detail]);
    TIOSetUILanguageOverride(@"en");GlassesFail(w);NSUInteger before=posts.count;w.now+=0.1;[s tick];
    assert(posts.count==before+1&&[posts.lastObject[1] glasses]==TIONavigationGlassesLost);
    m=s.summary;assert(m.running&&m.glasses==TIONavigationGlassesLost&&[m.glassesText isEqual:@"Glasses not connected"]);
    // With the glasses lost the strip says so before the time left, in place of the next turn.
    NSString *left=[NSString stringWithFormat:@"Glasses not connected · %ld min left",(long)m.minutesLeft];
    assert([TIONavigationStrip(m) isEqual:(@{@"symbol":@"location.north.fill",@"title":@"Simulating a trip to Coit Tower",@"detail":left})]);
    TIOSetUILanguageOverride(@"zh");assert([s.summary.glassesText isEqual:@"眼镜未连接"]);
    assert([TIONavigationStrip(s.summary)[@"detail"] isEqual:([NSString stringWithFormat:@"眼镜未连接 · 剩余 %ld 分钟",(long)m.minutesLeft])]);
    // Arrival: announced at once, as arrived with no minutes, so the tray never shows "0 min" for the 3 s before the end.
    TIOSetUILanguageOverride(@"en");before=posts.count;w.now+=5000;[s tick];
    m=s.summary;assert(s.arrived&&m.arrived&&posts.count>before&&[posts.lastObject[1] arrived]&&[posts.lastObject[2] isEqual:(@{@"running":@YES,@"minutesLeft":@-1,@"arrived":@YES})]);
    assert([m.title isEqual:@"Arrived at Coit Tower"]&&m.minutesLeft==-1&&!m.detail.length);
    assert([TIONavigationStrip(m) isEqual:(@{@"symbol":@"flag.fill",@"title":@"Arrived at Coit Tower",@"detail":@""})]);
    TIOSetUILanguageOverride(@"zh");assert([s.summary.title isEqual:@"已到达Coit Tower"]&&[TIONavigationStrip(s.summary)[@"title"] isEqual:@"已到达Coit Tower"]);
    [s endTripWithReason:@"test"];assert(![posts.lastObject[1] running]&&!TIONavigationStrip(s.summary));
    NoticeMatches();
    [NSNotificationCenter.defaultCenter removeObserver:token];TIOSetUILanguageOverride(language);
}

int main(void){@autoreleasepool{
    Home=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];assert([NSFileManager.defaultManager createDirectoryAtPath:Home withIntermediateDirectories:NO attributes:nil error:nil]);
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{@"TurboMapKitNearbyRoadsV3":@NO} forName:NSArgumentDomain]; // roads off, nothing written
    TIOSetUILanguageOverride(@"en");
    BusyBound();Reconnect();Unasked();SlowRetry();LinkDrop();Resume();HandOff();MusicPage();Summary();
    assert([NSFileManager.defaultManager removeItemAtPath:Home error:nil]);
    puts("PASS navigation reconnect: a failed file blocks a new session for 90 s and never two files are in flight; automatic attempts at 0, 3 and 8 s, at most three per return, none while inactive, blocked, busy, with no trip, once a session runs or after the glasses said the session is gone, and no window without a trip or after a trip ends; the slow retry after 15, 30 and then every 60 s with the phone locked or in front, waiting while a start would be refused, none after a gone session or a trip's end; every START after the glasses took one of the trip says so, Reconnect too, a first one or a new trip's does not; after a link drop no try while it is down, 2 s after it is back, and not before the lost file is given up; glasses not asked yet bring the hub's question at a start, behind Reconnect and when the gate closes during a trip, and the route once they answered; Apple Maps opens once the glasses accepted the start or after 8 s, never on a refusal; a start the user asked for closes the music page first and goes 1 s after it is gone, or is refused after 6 s; the trip summary in English and Chinese, announced at once for events and at most once a second for numbers");
}return 0;}
