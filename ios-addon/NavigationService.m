#import "NavigationService.h"
#import "TIOScreenHold.h"
#import "NavigationNotice.h"
#import "TIOLanguage.h"
#import "RoadMap.h"
#include "near_roads.h"
#import "NativeNavigation.h"
#import "NativeNavigationUI.h"
#import "NavigationSubtitleHUD.h"
#import "NavigationTrace.h"
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#import "DisplayPhoneUI.h"
#import "MusicPlayer.h"
#import "ProtocolContext.h"
#import "TIOConfirm.h"
#import "ResearchUI.h"
#else
// The macOS host test has no UIKit; it posts the names UIKit uses. macOS has no when-in-use authorization, so the
// host build gives the name iOS's value.
static NSString *const UIApplicationWillResignActiveNotification=@"UIApplicationWillResignActiveNotification";
static NSString *const UIApplicationDidBecomeActiveNotification=@"UIApplicationDidBecomeActiveNotification";
static NSString *const UIApplicationDidEnterBackgroundNotification=@"UIApplicationDidEnterBackgroundNotification";
static NSString *const TIOProtocolDeviceDidChangeNotification=@"TIOProtocolDeviceDidChange";
static NSString *const TIOProtocolLinkDidChangeNotification=@"TIOProtocolLinkDidChange";
#define kCLAuthorizationStatusAuthorizedWhenInUse ((CLAuthorizationStatus)4)
#endif
#include <math.h>
// MKPlacemark is deprecated on newer SDKs but is the iOS 16 way to build a map item.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static NSString *const RoadsKey=@"TurboMapKitNearbyRoadsV3"; // V3: route corridor saved on the phone for dead zones; asks again
static NSString *const AreaKey=@"TurboMapKitNearbyAreaV1";     // the switch "Map without a route": the yes to asking for the map of the area
static NSString *const SourceKey=@"TurboMapKitSimulateV1";   // the Position choice; unset is Live
NSString *const TIONavigationServiceDidChangeNotification=TIONavigationNoticeName;
// Automatic reconnect. A return to the front (or the glasses coming back while in front) opens a window of
// kAutoWindow seconds with kAutoAttempts attempts: the first at once, the next kAutoGaps seconds after the one before
// (0, 3 and 8 s when nothing blocks them). An attempt waits, uncounted, while a start would be refused; the window
// outlasts a failed session's unresolved file (TNVAbandonFileSeconds, 90 s). It opens only with a trip running, and
// closes when the app leaves the front, when the glasses accept an attempt's START, when the attempts are spent or when
// the trip ends. No attempt follows a failure that was the glasses answering that the session is gone (NO_SESSION,
// STALE): the phone cannot tell a page closed there on purpose from a restart or another page taking over. A start the phone only handed to its file
// sender proves nothing: the sender's refusal, the 8 s deadline and the glasses' BUSY or STALE all come later.
enum{kAutoAttempts=3};static const NSTimeInterval kAutoGaps[kAutoAttempts-1]={3,5},kAutoWindow=120;
static double SimSpeed(NSInteger mode){return mode==ModeDrive?11:mode==ModeCycle?4.5:1.4;}
static MKDirectionsTransportType Transport(NSInteger mode){return mode==ModeDrive?MKDirectionsTransportTypeAutomobile:mode==ModeCycle?MKDirectionsTransportTypeCycling:MKDirectionsTransportTypeWalking;}
// A printf template from the string table: a plain wrapper keeps clang from treating the key as the format.
static NSString *FormatIn(NSString *key,NSString *lang){return TIOTextForLanguage(key,lang);}
static NSString *FormatText(NSString *key){return FormatIn(key,TIOUILanguage());}
static NSString *GlassesFormat(NSString *key){return FormatIn(key,TIOGlassesLanguage());}
NSString *TIONavMetersIn(double m,NSString *lang){if(!isfinite(m)||m<0)return @"—";if(m>=1000)return [NSString stringWithFormat:FormatIn(/*i18n:id*/@"nav.unit.km",lang),m/1000];long r=m<50?lround(m):lround(m/10)*10;return [NSString stringWithFormat:FormatIn(/*i18n:id*/@"nav.unit.m",lang),r];}
NSString *TIONavMeters(double m){return TIONavMetersIn(m,TIOUILanguage());}
NSString *TIONavMinutes(double s){if(!isfinite(s)||s<0)return @"—";long m=MAX(1,lround(ceil(s/60)));return m>=60?[NSString stringWithFormat:FormatText(@"nav.unit.hmin"),m/60,m%60]:[NSString stringWithFormat:FormatText(@"nav.unit.min"),m];}
NSString *TIONavTurnText(NSInteger icon){return TIOText(TIOGuideTurnKey(icon));}
NSString *TIONavWords(NSString *key,NSString *number,NSString *lang){NSString *words=TIOTextForLanguage(key,lang);return number.length?[words stringByReplacingOccurrencesOfString:@"%@" withString:number]:words;}
// The turn of a frame for the glasses, in their language, and what it was made of.
static NSDictionary *Turn(NSString *key,NSString *number){return @{@"turn":TIONavWords(key,number,TIOGlassesLanguage()),@"turnKey":key,@"turnNumber":number?:@""};}
NSString *TIONavigationCaptionsBusy(NSDictionary *status){
    if([status[@"phase"] isEqual:@"idle"])return nil;
    return TIOText([status[@"liveCaption"] boolValue]?@"nav.busy.captions":@"nav.busy.subtitleHUD");
}
static NSString *GlassesBusy(TIONavigationSeams *seams){return TIONavigationCaptionsBusy(seams.captionsStatus());}
static NSArray *Coordinates(MKPolyline *line){
    NSUInteger n=line.pointCount;if(!n||n>200000)return @[];CLLocationCoordinate2D *c=calloc(n,sizeof *c);if(!c)return @[];
    [line getCoordinates:c range:NSMakeRange(0,n)];NSMutableArray *out=[NSMutableArray arrayWithCapacity:n];
    for(NSUInteger i=0;i<n;i++)[out addObject:@[@(c[i].latitude),@(c[i].longitude)]];free(c);return out;
}
static TIOGuideRoute *GuideRoute(MKRoute *route){
    NSMutableArray *steps=[NSMutableArray new];
    for(MKRouteStep *s in route.steps){NSArray *points=Coordinates(s.polyline);if(points.count)[steps addObject:[TIOGuideStep stepWithPoints:points instructions:s.instructions]];}
    return [TIOGuideRoute routeWithSteps:steps expectedSeconds:route.expectedTravelTime];
}

@interface TIONavigationSummary()
@property(nonatomic,readwrite) BOOL running,simulated,arrived;
@property(nonatomic,readwrite,copy) NSString *destinationName,*title,*detail,*glassesText;
@property(nonatomic,readwrite) NSInteger minutesLeft;
@property(nonatomic,readwrite) TIONavigationGlasses glasses;
@end
@implementation TIONavigationSummary
- (instancetype)init{if((self=[super init]))_minutesLeft=-1;return self;}
static BOOL Same(id a,id b){return a==b||[a isEqual:b];}
// What is posted at once (a trip starting, ending or arriving, the glasses lost or back), as against the numbers.
- (BOOL)sameEvent:(TIONavigationSummary *)o{return o&&o.running==_running&&o.simulated==_simulated&&o.arrived==_arrived&&o.glasses==_glasses&&Same(o.destinationName,_destinationName);}
- (BOOL)isEqual:(id)object{
    TIONavigationSummary *o=object;
    return [o isKindOfClass:TIONavigationSummary.class]&&[self sameEvent:o]&&o.minutesLeft==_minutesLeft&&Same(o.title,_title)&&Same(o.detail,_detail)&&Same(o.glassesText,_glassesText);
}
- (NSUInteger)hash{return _title.hash^_detail.hash^(NSUInteger)_glasses;}
@end
NSDictionary<NSString *,NSString *> *TIONavigationStrip(TIONavigationSummary *m){
    if(!m.running)return nil;NSString *detail=m.detail?:@"";
    if(m.glasses==TIONavigationGlassesLost&&!m.arrived){
        NSString *left=m.minutesLeft>=0?[NSString stringWithFormat:FormatText(@"nav.summary.left"),TIONavMinutes(m.minutesLeft*60)]:nil;
        detail=left?[NSString stringWithFormat:@"%@ · %@",m.glassesText,left]:m.glassesText?:@"";
    }
    return @{@"symbol":m.arrived?@"flag.fill":@"location.north.fill",@"title":m.title?:@"",@"detail":detail};
}
void TIONavigationEndOutsidePage(TIONavigationService *service){if(service.navigating)[service endTripWithReason:@"ended-outside-page"];}

#if TARGET_OS_IPHONE
static NSString *AppState(void){switch(UIApplication.sharedApplication.applicationState){case UIApplicationStateActive:return @"active";case UIApplicationStateInactive:return @"inactive";default:return @"background";}}
#endif
@implementation TIONavigationSeams
+ (instancetype)appSeams{
    TIONavigationSeams *s=[self new];
    s.clock=^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;};
    s.directions=^(MKDirectionsRequest *request,void(^done)(MKRoute *,NSError *)){
        [[[MKDirections alloc]initWithRequest:request] calculateDirectionsWithCompletionHandler:^(MKDirectionsResponse *response,NSError *error){done(response.routes.firstObject,error);}];
    };
    s.openMaps=^BOOL(NSArray<MKMapItem *> *items,NSDictionary *options){return [MKMapItem openMapsWithItems:items launchOptions:options];};
    CLLocationManager *locator=s.locator=[CLLocationManager new];
    s.retryGaps=@[@15,@30,@60];
#if TARGET_OS_IPHONE
    s.glassesStart=^BOOL(NSDictionary *frame){return TDPPhoneNavigationStart(frame);};
    s.glassesOffer=^(NSDictionary *frame){TDPPhoneNavigationOffer(frame);};
    s.glassesPump=^{TDPPhoneNavigationPump();};
    s.glassesStop=^{TDPPhoneNavigationStop();};
    s.glassesStatus=^NSDictionary *{return TDPPhoneNavigationStatus();};
    s.glassesCanStart=^BOOL{return TDPPhoneNavigationCanStart();};
    s.glassesRefusal=^NSString *{return TDPPhoneNavigationRefusal();};
    s.glassesUnasked=^BOOL{return TIOGlassesUnasked();};
    s.musicOpen=^BOOL{return !TMMusicPauseForOTA();}; // never true during a firmware stage: no CLOSE is sent in one
    s.closeMusic=^{[TMPlayer.shared closeForTrip];}; // this once: the saved "show on glasses" choice stays, and MusicPlayer.m lets no new song open the page during a trip
    s.linkUp=^BOOL{return TIOProtocolLinkState()==TIOProtocolLinkUp;};
    s.captionsStatus=^NSDictionary *{return TIOSubtitleNavigationStatus();};
    s.appState=^NSString *{return AppState();};
    // The host app is expected to declare the location background mode; check rather than assume, since
    // enabling background updates without it raises an exception.
    s.backgroundLocation=^BOOL{id m=[NSBundle.mainBundle objectForInfoDictionaryKey:@"UIBackgroundModes"];return [m isKindOfClass:NSArray.class]&&[m containsObject:@"location"];};
    s.holdScreen=^(BOOL on){TIOScreenHold(@"navigation",on);};
    s.compass=^(BOOL on){if(on)[locator startUpdatingHeading];else [locator stopUpdatingHeading];};
    s.requests=TIOMapRequests.shared;
    // The page's switch or button asks, so the question comes up over the page.
    s.confirm=^(NSString *title,NSString *message,NSString *action,void(^yes)(void)){
        id page=TIONavigationService.existing.delegate;TIOConfirm([page isKindOfClass:UIViewController.class]?page:nil,title,message,action,NO,yes);};
#endif
    return s;
}
@end

@interface TIONavigationService()
@property(nonatomic,readwrite) MKMapItem *destination;
@property(nonatomic,readwrite,copy) NSString *destinationName;
@property(copy) NSString *destinationKey;                // not nil: destinationName is our own text
@property(nonatomic,readwrite) CLLocationCoordinate2D simStart,simPosition;
@property(nonatomic,readwrite) BOOL hasSimStart,hasSimPosition;
@property(nonatomic,readwrite) MKRoute *route;
@property(nonatomic,readwrite) TIOGuideRoute *guide;
@property(nonatomic,readwrite) CLLocation *fix;
@property(nonatomic) BOOL planWaits; // for a position to start from (-planWaitsForPosition)
@property(nonatomic,readwrite) BOOL planning,navigating,simulated,rerouting,arrived,glassesTried,inBackground;
@property(nonatomic,readwrite) NSInteger mode;
@property(nonatomic,readwrite) NSDictionary *display;
@property BOOL weak,simPaused,glassesStarted,positionLost; // positionLost: the glasses were told there is no GPS
@property(copy) NSString *lostLanguage;                  // the language they were told it in
@property NSTimeInterval lastFixAt;                      // the last fix guidance used
@property BOOL noRoute;                                  // off the route, and the last search for a new one failed
@property TIOGuideRest rest;                             // where the trip stands still near its end
@property NSTimeInterval anyFixAt;                       // the last fix of any kind, also one too poor for guidance
@property NSUInteger generation;
@property NSInteger snapStep;
@property TIOGuideRerouteState reroute;
@property NSTimeInterval simElapsed,simLastTick,lastOffer,firstFrameAt,weakSince;
@property TIORoadMap *roadMap;
@property NSTimer *timer;
@property CLLocationManager *locator;
@property BOOL openMapsPending;
@property NSTimeInterval openMapsAt,lastTrace;
@property NSUInteger offers,fixes;
@property TIONavigationTrace *trace;   // made at the first trip start
// Who is looking: the page on screen keeps the tick and location running and, during a trip, the screen on.
@property BOOL pageVisible,holdingScreen;
@property NSArray<NSString *> *pendingAlert;
// Automatic reconnect: the open window's end (0 when closed), the earliest next attempt, and whether the next start is one.
@property(nonatomic,readwrite) NSUInteger reconnectAttempts;
@property NSTimeInterval autoUntil,autoNextAt,lastPost;
// glassesAccepted: the glasses took a START of this trip. Every later one, Reconnect glasses too, tells them that it goes on with a trip they had
// (frame[@"resume"], NativeNavigation.h), so that a page the wearer closed stays closed. A new trip opens the page.
@property BOOL glassesAccepted;
@property BOOL autoStart,glassesEverStarted,autoAwaiting; // autoAwaiting: an automatic attempt's session, START not yet accepted
// The glasses answered that the trip's session is gone (sessionGone): no automatic reconnect until the user reconnects or starts a trip.
@property BOOL glassesGone;
// The slow retry: when the next attempt is due (0: none set), and the attempts since the glasses last accepted a frame.
@property NSTimeInterval retryAt;
@property NSUInteger retries;
@property NSTimeInterval musicAskedAt,musicGoneAt; // the music page: when this start asked to close it, and when it was gone (0: not)
@property(nonatomic,readwrite,copy) NSString *endReason;
@property(nonatomic,readwrite) NSDate *endedAt;
@property TIONavigationSummary *posted;   // what the last notification announced
// The map without a route. nearAsked: when the glasses asked for it (0: they didn't, or they have it). nearSeen: when their page was last known to be up.
@property(nonatomic,readwrite) BOOL nearby;
@property BOOL nearUp,nearOff,nearTook;                    // the page was up once; location is not allowed; a trip took the session over and waits to see the page still up
@property NSTimeInterval nearAsked,nearSeen,nearStartedAt,nearAt,nearOffered,compassAt;
@property CLLocation *nearFix;                             // the last good fix, taken at nearAt
@property double compass,compassError;
@property(copy) void(^compassWatcher)(double,double);
@property NSTimeInterval nearSince;                        // when it was last asked for, by the button, a yes or the glasses
@property(weak) id nearQuestion;                           // not nil while the question that turns the map without a route on is open
@property NSUInteger nearCount;                            // the session's scenes when the trip took over
@end

@implementation TIONavigationService{
    NRHeading _nearHeading;
    double _way; // the direction this trip last moved in, -1 at its start. Standing or slow, it is still on that way, not on one that comes back beside it
}
static TIONavigationService *Shared;
+ (instancetype)shared{
    NSAssert(NSThread.isMainThread,@"main only");static dispatch_once_t once;
    dispatch_once(&once,^{Shared=[[TIONavigationService alloc]initWithSeams:[TIONavigationSeams appSeams]];});return Shared;
}
+ (instancetype)existing{NSAssert(NSThread.isMainThread,@"main only");return Shared;}
- (instancetype)initWithSeams:(TIONavigationSeams *)seams{
    if(!(self=[super init]))return nil;_seams=seams;
    self.roadMap=[[TIORoadMap alloc]initWithWGS84ToMap:^NSArray *(double lat,double lon){return @[@(lat),@(lon)];}];
    self.roadMap.enabled=[NSUserDefaults.standardUserDefaults boolForKey:RoadsKey];self.reroute=TIOGuideRerouteInitial();
    self.locator=seams.locator;self.locator.delegate=self;self.locator.desiredAccuracy=kCLLocationAccuracyBest;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resignActive) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(becomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(enterBackground) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(glassesCameBack) name:TIOProtocolDeviceDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(linkChanged) name:TIOProtocolLinkDidChangeNotification object:nil];
    self.posted=[self summary];
    return self;
}
- (void)dealloc{[self.timer invalidate];[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)changed{[self.delegate navigationServiceChanged:self];[self publish];}
// The service never presents anything: what would have been an alert waits here until the page is on screen.
- (void)leaveAlert:(NSString *)title message:(NSString *)message{self.pendingAlert=@[title,message];[self changed];}
- (NSArray<NSString *> *)takePendingAlert{NSArray *alert=self.pendingAlert;self.pendingAlert=nil;return alert;}
- (BOOL)ticking{return self.timer.valid;}
- (BOOL)roadsEnabled{return self.roadMap.enabled;}
- (NSDictionary *)roadCoverage{return self.roadMap.coverageStatus;}
- (NSDictionary *)glassesStatus{return self.seams.glassesStatus();}

#pragma mark Page
- (void)attachPage:(id<TIONavigationServiceDelegate>)page{self.delegate=page;if(!self.navigating)[self forgetPlan];}
- (void)pageWillAppear:(id<TIONavigationServiceDelegate>)page{self.delegate=page;self.pageVisible=YES;[self settle];[self startLocating];}
- (void)pageClosed{
    // Leaving the page or closing Turbo does not end a trip: the trip keeps its tick and location updates here.
    TNVLifecycle(@"mapkit-panel-closed");self.pageVisible=NO;self.delegate=nil;
    if(!self.navigating&&!self.nearby)[self.roadMap reset];
    if(!self.navigating){[self.roadMap forgetSavedRoads];[self forgetPlan];}
    [self settle];
}
// The page is held weakly. One that went away without -pageClosed (the page's -dealloc and every tick ask) is closed
// here, so a missed close cannot keep the tick and location updates running for ever.
- (void)checkPage{if(self.pageVisible&&!self.delegate)[self pageClosed];}
// What a new page started from when it held the trip itself: no destination, route, fix or notes.
- (void)forgetPlan{
    self.generation++;self.planning=NO;self.rerouting=NO;self.destination=nil;self.destinationName=self.destinationKey=nil;self.route=nil;self.guide=nil;self.planWaits=NO;self.hasSimStart=NO;
    self.fix=nil;if(!self.nearNote)self.note=nil;if(!self.nearby)self.display=nil;self.inBackground=NO;self.openMapsPending=NO;self.pendingAlert=nil;
    if(!self.nearby)self.roadMap.enabled=[NSUserDefaults.standardUserDefaults boolForKey:RoadsKey];self.reroute=TIOGuideRerouteInitial();
}
// Resources follow need: the tick and location updates run while the page is on screen or a trip runs, and
// nothing runs when neither is true. The screen is kept on only while the page shows a running trip.
- (void)settle{
    BOOL want=self.pageVisible||self.navigating||self.nearby;
    if(want&&!self.timer){__weak typeof(self) weak=self;self.timer=[NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t){[weak tick];}];[NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];}
    if(!want){[self.timer invalidate];self.timer=nil;}
    if(!self.pageVisible&&!self.navigating&&!(self.nearby&&self.areaAllowed))[self.locator stopUpdatingLocation]; // the words that the map is off need no position
    BOOL hold=self.navigating&&self.pageVisible;
    if(hold!=self.holdingScreen){self.holdingScreen=hold;self.seams.holdScreen(hold);}
}

#pragma mark Location
- (void)startLocating{
    CLAuthorizationStatus s=self.locator.authorizationStatus;
    if(s==kCLAuthorizationStatusNotDetermined){[self.locator requestWhenInUseAuthorization];return;}
    if(s==kCLAuthorizationStatusAuthorizedWhenInUse||s==kCLAuthorizationStatusAuthorizedAlways){[self.delegate navigationService:self showsUserLocation:YES];[self.locator startUpdatingLocation];}
}
- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager{
    CLAuthorizationStatus s=manager.authorizationStatus;BOOL ok=s==kCLAuthorizationStatusAuthorizedWhenInUse||s==kCLAuthorizationStatusAuthorizedAlways;
    if(ok){BOOL near=self.nearby&&self.areaAllowed;self.nearOff=NO;if(self.pageVisible||self.navigating||near)[self startLocating];if(near)[self locateInBackground];} // with no page, no trip and no map nothing runs
    else if(s!=kCLAuthorizationStatusNotDetermined){[self.delegate navigationService:self showsUserLocation:NO];if(self.navigating&&!self.simulated)[self stopNavigation:TIOText(@"nav.note.locationOff") reason:@"location-off"];self.nearOff=YES;}
    TIOMapRequests *r=self.seams.requests;if(self.nearby&&s!=kCLAuthorizationStatusNotDetermined&&[r.why isEqual:@"location-question"])[r now:[self nearReason]];
}
- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations{
    CLLocation *l=locations.lastObject;if(!l||l.horizontalAccuracy<0||fabs(l.timestamp.timeIntervalSinceNow)>4)return;
    BOOL awaited=!self.fix||self.planWaits;self.fix=l;self.planWaits=NO;
    if(awaited)[self.delegate navigationServiceFirstFix:self]; // the page centers the map, or plans a destination chosen while there was no position to start from
    if(self.nearby){if(self.areaAllowed)[self nearFix:l];return;}
    if(!self.navigating||self.simulated||self.arrived)return;
    NSTimeInterval now=self.seams.clock();self.anyFixAt=now;
    if(l.horizontalAccuracy>50){if(!self.weakSince)self.weakSince=now;if(now-self.weakSince>5&&!self.weak){self.weak=YES;self.note=TIOText(@"nav.note.weak");[self changed];}}
    else{self.weakSince=0;if(self.weak){self.weak=NO;self.note=nil;}}
    if(self.weak||l.horizontalAccuracy>80)return;
    self.lastFixAt=now;if(self.positionLost){self.positionLost=NO;if([self.note isEqual:TIOText(@"nav.note.weak")])self.note=nil;[self traceEvent:@"position-back"];}
    self.fixes++;[self updateAt:l.coordinate.latitude lon:l.coordinate.longitude course:l.course speed:l.speed now:now];
    self.seams.glassesPump(); // timers may be coalesced in the background; fixes keep the glasses fed
    [self publish];
}

// No usable fix for a while (a tunnel, a garage, deep indoors). The last frame would otherwise stay on the glasses looking
// current, and the keep-alive repeats it every 11 s, so "Turn right, 200 m" would still be there long after the turn. Say
// so once, and keep what is still true: the next turn and its road. The glasses hide the distance of such a frame (TN_NO_GPS,
// nav_runtime.h). Guidance comes back with the next good fix.
// Near the end it is the arrival (endsWithoutGPS): inside the building or the garage there is no fix that could say so.
static double NearEnd(NSInteger mode){return mode==ModeDrive?150:60;}
static const NSTimeInterval kEndNoGPS=45,kEndRestDrive=120,kEndRest=90;
// The way left counts too: across the road or behind the block the end is near in a straight line with kilometres still to go.
- (BOOL)restsNearEnd:(double)lat lon:(double)lon remaining:(double)remaining now:(NSTimeInterval)now{
    NSArray *end=self.guide.points.lastObject;double near=NearEnd(self.mode);
    if(remaining>2*near||TIOGuideDistance(lat,lon,[end[0] doubleValue],[end[1] doubleValue])>near){_rest.since=-1;return NO;}
    return TIOGuideResting(&_rest,lat,lon,now,20,self.mode==ModeDrive?kEndRestDrive:kEndRest);
}
static const double kMoving=2; // m/s, for TIOGuideSnapMoving: the way it is given counts as a movement
// The same with no fix to go by, from the last fix guidance used and on the route as it is now: a search may have found a new one
// since. Off the route with no new one to be had (the car park of a place without signal) the straight line counts, within the
// same limit on the way left as above. Poor fixes that still come are no garage: it then takes as long as standing there with good
// ones. And the newest fix, however poor, must not lie clear of the end: the trip may have gone on past it.
- (BOOL)endsWithoutGPS:(NSTimeInterval)now{
    NSTimeInterval need=now-self.anyFixAt>=kEndNoGPS?kEndNoGPS:self.mode==ModeDrive?kEndRestDrive:kEndRest;
    NSArray *at=self.display[@"tnrLocation"],*end=self.guide.points.lastObject;if(self.rerouting||now-self.lastFixAt<need||at.count!=2||!end)return NO;
    double lat=[at[0] doubleValue],lon=[at[1] doubleValue],endLat=[end[0] doubleValue],endLon=[end[1] doubleValue],near=NearEnd(self.mode);
    CLLocationCoordinate2D newest=self.fix.coordinate;if(TIOGuideDistance(newest.latitude,newest.longitude,endLat,endLon)>2*near+self.fix.horizontalAccuracy)return NO;
    double left=TIOGuideProgress(self.guide,TIOGuideSnapMoving(self.guide,lat,lon,self.snapStep,_way,kMoving)).remainingMeters;
    return self.noRoute?left<=2*near&&TIOGuideDistance(lat,lon,endLat,endLon)<=near:left<=near;
}
static const NSTimeInterval kNoGPSMoving=8,kNoGPSSlow=20; // at more than 3 m/s, and on foot or standing (where iOS may pause between fixes)
- (void)checkPosition:(NSTimeInterval)now{
    NSDictionary *d=self.display;if(!self.navigating||self.simulated||self.arrived||!d)return;NSTimeInterval gone=now-self.lastFixAt;
    if([self endsWithoutGPS:now]){
        NSMutableDictionary *f=[d mutableCopy];[f addEntriesFromDictionary:@{@"icon":@(TIOGuideIconArrive),@"meters":@0,@"remainingMeters":@0,@"remainingSeconds":@0,@"tnrHold":@YES}];[self nameEndIn:f];[f addEntriesFromDictionary:Turn(/*i18n:id*/@"nav.turn.arrive",nil)];
        self.display=f;if(self.glassesStarted){self.seams.glassesOffer(f);self.offers++;}[self arriveWithFrame:f];return;}
    // The glasses can take another language meanwhile: the words go out once more in it. The "Passing" line stays until the next fix: it goes
    // with the map, and a held frame leaves that alone.
    NSString *lang=TIOGlassesLanguage();BOOL again=self.positionLost;
    if(again?!self.glassesStarted||[lang isEqual:self.lostLanguage]:gone<([d[@"navSpeed"] doubleValue]>3?kNoGPSMoving:kNoGPSSlow))return;
    self.lostLanguage=lang;if(!again){self.positionLost=YES;self.note=TIOText(@"nav.note.weak");[self traceEvent:@"position-lost"];}
    if(self.glassesStarted){
        // "No GPS" is what the glasses know the state by (nav_runtime.h), so it goes out as it is in every language; they show words of their own for
        // it. The turn moves to the line below, made again: the language can have changed since the last fix.
        NSMutableDictionary *f=[d mutableCopy];NSString *key=d[@"turnKey"],*turn=key.length?TIONavWords(key,d[@"turnNumber"],lang):d[@"turn"],*road=d[@"roadKey"]?TIOGlassesText(d[@"roadKey"]):d[@"road"];BOOL known=[d[@"icon"] integerValue]!=TIOGuideIconUnknown;
        f[@"icon"]=@(TIOGuideIconUnknown);f[@"turn"]=@TN_NO_GPS;f[@"turnKey"]=f[@"turnNumber"]=nil;f[@"road"]=!known?@"":road.length?[NSString stringWithFormat:@"%@ · %@",turn,road]:turn;
        f[@"tnrHold"]=@YES;self.seams.glassesOffer(f);self.offers++;}
    if(!again)[self changed];
}

#pragma mark Destination
// A running trip keeps its destination: a search on the page can answer after the start.
- (void)setDestination:(MKMapItem *)item name:(NSString *)name{if(self.navigating)return;self.destination=item;self.destinationName=name;self.destinationKey=nil;}
- (void)setDestination:(MKMapItem *)item nameKey:(NSString *)key{if(self.navigating)return;[self setDestination:item name:TIOText(key)];self.destinationKey=key;}
// The line under "Arrive" in a frame for the glasses: the name of the place, or our words for one without a name.
- (void)nameEndIn:(NSMutableDictionary *)f{NSString *key=self.destinationKey;f[@"roadKey"]=key;f[@"road"]=key?TIOGlassesText(key):self.destinationName?:@"";}
- (void)setSimulationStart:(CLLocationCoordinate2D)start{self.simStart=start;self.hasSimStart=YES;}
- (void)clearSimulationStart{self.hasSimStart=NO;}

#pragma mark Routing
// Not during a trip: planning drops the route until the answer comes, and with no route found the trip would be left without one.
- (void)planFrom:(CLLocationCoordinate2D)from mode:(NSInteger)mode{if(self.navigating)return;[self calculateFrom:from mode:mode reroute:NO];}
// The route on the page, or the search under way, is for what was chosen before: none of it is for the destination or mode that waits now.
- (void)planWaitsForPosition{
    if(self.navigating||!self.destination)return;self.generation++;self.planning=NO;self.route=nil;self.guide=nil;self.planWaits=YES;[self changed];
}
- (void)calculateFrom:(CLLocationCoordinate2D)from mode:(NSInteger)mode reroute:(BOOL)reroute{
    if(!self.destination)return;NSUInteger g=++self.generation;self.planning=!reroute;self.planWaits=NO;if(!reroute){self.route=nil;self.guide=nil;}
    MKDirectionsRequest *r=[MKDirectionsRequest new];r.source=[[MKMapItem alloc]initWithPlacemark:[[MKPlacemark alloc]initWithCoordinate:from]];r.destination=self.destination;
    r.transportType=Transport(mode);r.requestsAlternateRoutes=NO;
    if(!reroute){self.note=TIOText(@"nav.note.finding");[self changed];}
    self.seams.directions(r,^(MKRoute *route,NSError *error){
        if(g!=self.generation)return;TIOGuideRoute *guide=route?GuideRoute(route):nil;
        if(reroute)[self traceEvent:guide?@"reroute-found":@"reroute-failed"];
        self.noRoute=reroute&&!guide;
        if(!guide){self.planning=NO;self.rerouting=NO;self.note=reroute?TIOText(@"nav.note.rerouteFail"):error.localizedDescription.length?[NSString stringWithFormat:FormatText(@"nav.note.noRouteWhy"),error.localizedDescription]:TIOText(@"nav.note.noRoute");[self changed];return;}
        self.route=route;self.guide=guide;self.planning=NO;self.snapStep=0;
        // Save the street map along the whole route now (often still on Wi-Fi); a reroute adds its new corridor. While the map without a route
        // uses the street map, its end does this.
        if([NSUserDefaults.standardUserDefaults boolForKey:RoadsKey]){if(!reroute&&!self.navigating)[self.roadMap forgetSavedRoads];if(!self.nearby){self.roadMap.allowNetwork=YES;[self.roadMap prefetchRoute:guide.points];}}
        if(reroute){self.rerouting=NO;self.note=TIOText(@"nav.note.newRoute");}
        else self.note=nil;
        [self.delegate navigationService:self foundRoute:reroute]; // the page draws the new line
        [self changed];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,45*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(g==self.generation&&(self.planning||self.rerouting)){if(self.rerouting){self.noRoute=YES;[self traceEvent:@"reroute-timeout"];}self.planning=NO;self.rerouting=NO;self.note=TIOText(@"nav.note.timeout");[self changed];}});
}

#pragma mark Navigation
// With Precise Location off iOS gives positions kilometres wide. None of them is good enough for a frame, so the glasses would wait for one for ever.
- (BOOL)refusesRoughLocation{
    CLAuthorizationStatus s=self.locator.authorizationStatus;
    if(s==kCLAuthorizationStatusNotDetermined||self.locator.accuracyAuthorization!=CLAccuracyAuthorizationReducedAccuracy)return NO;
    [self leaveAlert:TIOText(@"nav.alert.precise.title") message:TIOText(@"nav.alert.precise.message")];return YES;
}
- (void)startSimulated:(BOOL)sim mode:(NSInteger)mode{
    if(self.navigating||!self.guide||self.planning)return;
    if(!sim){CLAuthorizationStatus s=self.locator.authorizationStatus;if(s!=kCLAuthorizationStatusAuthorizedWhenInUse&&s!=kCLAuthorizationStatusAuthorizedAlways){[self leaveAlert:TIOText(@"nav.alert.location.title") message:TIOText(@"nav.alert.location.message")];return;}
        if([self refusesRoughLocation])return;}
    [self.seams.requests done:@"route"];
    BOOL up=self.nearby&&[self leaveNearby];
    self.navigating=YES;self.simulated=sim;self.mode=mode;self.arrived=NO;self.rerouting=NO;self.weak=NO;self.weakSince=0;self.positionLost=NO;self.noRoute=NO;self.rest=(TIOGuideRest){0,0,-1};self.lastFixAt=self.anyFixAt=self.seams.clock();self.snapStep=0;_way=-1;self.reroute=TIOGuideRerouteInitial();
    self.simElapsed=0;self.simLastTick=self.seams.clock();self.simPaused=NO;self.lastOffer=0;self.firstFrameAt=0;self.glassesStarted=NO;self.glassesTried=NO;self.display=nil;self.hasSimPosition=NO;self.pendingAlert=nil;
    self.glassesEverStarted=NO;self.glassesAccepted=NO;self.autoStart=NO;self.glassesGone=NO;self.retryAt=0;self.retries=0;self.musicAskedAt=0;self.nearTook=NO;
    self.roadMap.enabled=[NSUserDefaults.standardUserDefaults boolForKey:RoadsKey];self.roadMap.allowNetwork=self.roadMap.enabled;
    if(self.roadMap.enabled)[self.roadMap prefetchRoute:self.guide.points]; // the end of an earlier trip on this plan deleted its streets; saved ones are not asked for again
    if(up){self.glassesStarted=self.glassesTried=self.glassesEverStarted=self.nearTook=YES;self.nearCount=0;} // the page is up: the trip goes on in its session, a second START would be refused
    self.locator.desiredAccuracy=kCLLocationAccuracyBestForNavigation;self.locator.distanceFilter=kCLDistanceFilterNone;
    self.locator.activityType=self.mode==ModeDrive?CLActivityTypeAutomotiveNavigation:self.mode==ModeCycle?CLActivityTypeOtherNavigation:CLActivityTypeFitness;
    [self locateInBackground];
    self.offers=0;self.fixes=0;[self startTrace];
    self.note=!self.seams.backgroundLocation()?TIOText(@"nav.note.keepUnlocked"):sim?TIOText(@"nav.note.simulating"):TIOText(@"nav.note.navigating");
    [self settle];[self changed]; // settle keeps the screen on while the page shows the trip
}
- (void)locateInBackground{
    // Keep running behind Apple Maps or the lock screen. Location updates keep the process alive,
    // which also keeps the simulation timer and the glasses transport running.
    if(self.seams.backgroundLocation()){self.locator.allowsBackgroundLocationUpdates=YES;self.locator.pausesLocationUpdatesAutomatically=NO;
#if TARGET_OS_IPHONE
        self.locator.showsBackgroundLocationIndicator=YES;
#endif
        [self.locator startUpdatingLocation];}
}
- (void)endTrip{[self endTripWithReason:@"end-button"];}
// With no trip there is nothing to end: the glasses session may then be another owner's, so it is not stopped either.
- (void)endTripWithReason:(NSString *)reason{if(!self.navigating)return;[self stopNavigation:TIOText(@"nav.note.ended") reason:reason.length?reason:@"unnamed"];}
// Every trip end comes here with why: end-button, the word an -endTripWithReason: caller gave, arrived or location-off.
- (void)stopNavigation:(NSString *)message reason:(NSString *)reason{
    BOOL was=self.navigating;self.navigating=NO;self.generation++;self.rerouting=NO;self.weak=NO;self.simPaused=NO;
    self.seams.glassesStop(); // also asks a failed session to send its one farewell STOP
    self.glassesStarted=NO;self.glassesTried=NO;[self.roadMap reset];if(was)[self.roadMap forgetSavedRoads]; // a trip's route corridor is not kept after it ends
    if(was){[self locateInFront];
        self.endReason=reason;self.endedAt=NSDate.date;[self endTrace:reason];}
    self.glassesAccepted=NO;self.openMapsPending=NO;self.autoUntil=0;self.autoAwaiting=NO;self.retryAt=0;self.retries=0; // no automatic reconnect after a trip ends
    if(message)self.note=message;[self settle];[self changed]; // settle gives the screen back and, with no page, stops the tick and location
}
- (void)locateInFront{
    self.locator.desiredAccuracy=kCLLocationAccuracyBest;
    if(self.seams.backgroundLocation()){self.locator.allowsBackgroundLocationUpdates=NO;self.locator.pausesLocationUpdatesAutomatically=YES;}
}
- (void)resignActive{
    self.autoUntil=0; // no automatic reconnect while the app is not active
    [self followCompass:NO];if(self.compassWatcher)self.compassWatcher(0,-1); // its last heading is not the phone's any more
    if(!self.navigating)return;[self traceEvent:@"inactive"];
    // Without the background mode the process will be suspended: pause cleanly instead.
    if(self.simulated&&!self.seams.backgroundLocation()){self.simPaused=YES;TNVReplayPaused(YES);}
}
- (void)enterBackground{if(!self.navigating&&!self.nearby)return;self.inBackground=YES;TNVLifecycle(@"mapkit-background");[self traceEvent:@"background"];}
- (void)becomeActive{
    self.inBackground=NO; // on every return: a trip that ended in the background must not leave the page's refresh off
    if(self.nearby){TNVLifecycle(@"mapkit-foreground");[self followCompass:YES];}
    else if(!self.navigating&&self.nearAsked)[self glassesWait];
    if(self.compassWatcher&&!self.nearby&&self.seams.compass)self.seams.compass(YES);
    if(self.navigating){TNVLifecycle(@"mapkit-foreground");[self traceEvent:@"active"];}
    if(self.simPaused){self.simPaused=NO;TNVReplayPaused(NO);}
    self.simLastTick=self.seams.clock();
    // A return to the front with a trip running: a new set of automatic attempts. With no trip the window stays shut,
    // and a trip started later connects through its own start.
    self.reconnectAttempts=0;self.autoNextAt=0;if(self.navigating)[self openReconnectWindow];
}
// The app sends to a device again after it had let go of it, or to another one. In front, attempts not yet spent may use them, keeping their spacing.
- (void)glassesCameBack{
    if(!self.navigating)return;if([self.seams.appState() isEqual:@"active"])[self openReconnectWindow];
    self.retries=0;if(self.retryAt)self.retryAt=MIN(self.retryAt,self.seams.clock()+2); // no need to wait out a long gap
}
// The link itself dropped or returned; the device stays the same, so the notice above does not come. Back: the next try is
// 2 s away, in front too, however long one has been due. A START sent into a link that is still coming up can lose its file,
// and that costs a minute and a half.
- (void)linkChanged{
    if(!self.navigating||!self.seams.linkUp||!self.seams.linkUp())return;NSTimeInterval next=self.seams.clock()+2;
    self.retries=0;if(self.retryAt)self.retryAt=next;
    if([self.seams.appState() isEqual:@"active"]){self.autoNextAt=MAX(self.autoNextAt,next);[self openReconnectWindow];}
}
- (void)openReconnectWindow{
    self.autoUntil=self.seams.clock()+kAutoWindow;
    if(self.navigating&&!self.arrived&&self.glassesTried&&!self.glassesStarted){
        NSString *lost=TIOText(@"nav.note.lost"),*again=TIOText(@"nav.note.reconnecting"),*ask=TIOText(@"hub.ask.message");
        if([self unasked]){if([self.note isEqual:lost]||[self.note isEqual:again])[self askFirst];} // once: the note is the question's then
        else if([self.note isEqual:lost]||[self.note isEqual:ask])self.note=[self reconnectPending]?again:lost;
    }
    [self autoReconnect];[self changed];
}
// Glasses that are connected but not asked yet (the gate in ProtocolContext.h): nothing of ours reaches them, so no check of the
// glasses and no reconnect helps. The note says so in the hub's words, and the page puts the hub's question; with no page on screen
// the hub asks before it opens one. The answer comes as TIOProtocolDeviceDidChange, and -glassesCameBack brings the route back, with
// all its attempts, and also after a session gone on the glasses: they are other glasses, or have another system since.
- (BOOL)unasked{return self.seams.glassesUnasked&&self.seams.glassesUnasked();}
- (void)askFirst{
    self.note=TIOText(@"hub.ask.message");self.glassesGone=NO;self.reconnectAttempts=0;self.autoNextAt=0;
    if(self.pageVisible)[self leaveAlert:TIOText(@"hub.ask.title") message:self.note];
}
- (BOOL)reconnectPending{return !self.glassesGone&&![self unasked]&&self.autoUntil>self.seams.clock()&&self.reconnectAttempts<kAutoAttempts&&[self.seams.appState() isEqual:@"active"];}
// One automatic attempt, when one is due and nothing would refuse it. The tick, a return to the front and the glasses
// coming back call this. An attempt does what Reconnect glasses does: the next frame starts the session.
- (void)autoReconnect{
    if(!self.autoUntil)return;NSTimeInterval now=self.seams.clock();
    if(now>=self.autoUntil||self.reconnectAttempts>=kAutoAttempts){ // the window is over: say so if the glasses are still lost
        self.autoUntil=0;
        if(self.navigating&&!self.arrived&&self.glassesTried&&!self.glassesStarted&&[self.note isEqual:TIOText(@"nav.note.reconnecting")]){self.note=TIOText(@"nav.note.lost");[self changed];}
        return;}
    // No trip; the trip's first start or an attempt is still to come; a session runs; the glasses said its session is
    // gone (maybe closed there on purpose: the phone cannot tell); or it is too soon.
    if(!self.navigating||self.arrived||!self.glassesTried||self.glassesStarted||self.glassesGone||now+0.001<self.autoNextAt)return; // 1 ms: the tick's clock steps are not exact
    if(![self.seams.appState() isEqual:@"active"]||GlassesBusy(self.seams)||!self.seams.glassesCanStart||!self.seams.glassesCanStart())return; // waits, uncounted
    self.reconnectAttempts++;self.autoNextAt=self.reconnectAttempts<kAutoAttempts?now+kAutoGaps[self.reconnectAttempts-1]:now;
    self.autoStart=YES;self.glassesTried=NO;self.firstFrameAt=0;self.note=TIOText(@"nav.note.reconnecting");[self traceEvent:@"auto-reconnect"];[self changed];
}
// The slow retry (NavigationService.h). It starts a session the way an automatic attempt does: the next frame sends it.
// A glasses page that is still up with the old route answers BUSY until it has gone dark (about a minute on firmware
// before the one that lets a newer START take over), so the attempts go on instead of stopping after three.
- (void)slowRetry{
    NSArray<NSNumber *> *gaps=self.seams.retryGaps;
    if(!gaps.count||!self.navigating||self.arrived||self.simPaused||!self.glassesTried||self.glassesStarted||self.glassesGone){self.retryAt=0;return;}
    if([self reconnectPending])return; // in front, the quick attempts of a return go first
    NSTimeInterval now=self.seams.clock();
    if(!self.retryAt){self.retryAt=now+gaps[MIN(self.retries,gaps.count-1)].doubleValue;return;}
    if(now+0.001<self.retryAt||GlassesBusy(self.seams)||!self.seams.glassesCanStart||!self.seams.glassesCanStart())return; // waits; goes as soon as nothing refuses it
    if(![self mayStartGlasses])return;
    self.retries++;self.retryAt=0;self.autoStart=YES;self.glassesTried=NO;self.firstFrameAt=0;self.note=TIOText(@"nav.note.reconnecting");[self traceEvent:@"slow-retry"];[self changed];
}
// A START goes out while the app is in front, or behind a lock or another app when location keeps it running there. The
// frames of a running session already go out that way. Without the background mode the process is about to be suspended.
- (BOOL)mayStartGlasses{return [self.seams.appState() isEqual:@"active"]||self.seams.backgroundLocation();}
// The timer calls this 10 times a second; a host test drives it directly.
- (void)tick{
    [self checkPage];self.seams.glassesPump();NSTimeInterval now=self.seams.clock();
    if(self.navigating&&self.simulated&&!self.simPaused&&!self.arrived&&self.guide){
        self.simElapsed+=MAX(0,now-self.simLastTick);self.simLastTick=now;
        if(now-self.lastOffer>=0.2){TIOGuidePose p=TIOGuideSimulate(self.guide,self.simElapsed,SimSpeed(self.mode));self.simPosition=CLLocationCoordinate2DMake(p.lat,p.lon);self.hasSimPosition=YES;
            [self.delegate navigationService:self simulatedTo:self.simPosition]; // the page moves its marker and follows it
            [self updateAt:p.lat lon:p.lon course:p.heading speed:SimSpeed(self.mode) now:now];}
    }
    if(self.glassesStarted&&!self.nearby){NSDictionary *s=self.seams.glassesStatus();
        // Also when the session failed since the last tick. Not while the trip runs in the map's session (nearTook): that START was not this trip's,
        // and if its page turns out to be closed the trip's own START must open it (checkTakeover).
        if(!self.nearTook&&([s[@"snapshots"] unsignedIntegerValue]||[s[@"inFlightAck"] boolValue]))self.glassesAccepted=YES;
        if([s[@"failed"] boolValue]||(![s[@"active"] boolValue]&&![s[@"busy"] boolValue])){self.glassesStarted=NO;self.autoAwaiting=NO;
            if([s[@"failed"] boolValue]&&[s[@"sessionGone"] boolValue])self.glassesGone=YES; // a reply, not a timeout or a lost link
            [self traceEvent:@"glasses-lost" with:@{@"glassesNote":s[@"note"]?:@"",@"sessionGone":@(self.glassesGone)}]; // not a trip end; the session's note says why (deadline, device changed, file submit failed, the glasses' reply)
            if(self.navigating&&!self.arrived){if([self unasked])[self askFirst];else self.note=[self reconnectPending]?TIOText(@"nav.note.reconnecting"):TIOText(@"nav.note.lost");}}
        // The glasses accepted the attempt's START (committed, or acknowledged OK while its file result is pending): the window closes.
        else if(self.autoAwaiting&&[s[@"active"] boolValue]&&([s[@"snapshots"] unsignedIntegerValue]||[s[@"inFlightAck"] boolValue])){self.autoAwaiting=NO;self.autoUntil=0;[self traceEvent:@"glasses-accepted"];}
        if(self.glassesStarted&&self.retries&&[s[@"snapshots"] unsignedIntegerValue])self.retries=0;}
    if(self.nearTook)[self checkTakeover];if(self.nearby)[self nearTick:now];
    [self autoReconnect];[self slowRetry];if(self.lastFixAt)[self checkPosition:now]; // 0: no trip was started here (the preview's stub)
    if(self.openMapsPending)[self handOffWhenReady:now];
    if(self.navigating&&now-self.lastTrace>=2)[self traceEvent:@"tick"];
    [self.delegate navigationServiceTicked:self]; // the page's map-saving progress and its redraw
    [self publish];
}
- (void)updateAt:(double)lat lon:(double)lon course:(double)course speed:(double)speed now:(NSTimeInterval)now{
    if(!self.navigating||self.arrived||!self.guide)return;self.lastOffer=now;
    if(course>=0&&speed>0.5)_way=course;
    // Moving without a course it may have turned round since: then the nearest line counts.
    TIOGuideSnapResult s=TIOGuideSnapMoving(self.guide,lat,lon,self.snapStep,course>=0||!(speed>1)?_way:-1,kMoving);
    // A poor fix may lie this far off by itself: no new route for that (a street between tall buildings).
    double off=self.simulated?0:s.offRoute-TIOGuideFixSlack(self.fix.horizontalAccuracy);
    if(self.noRoute&&off<=TIOGuideOffRouteMeters){self.noRoute=NO;if([self.note isEqual:TIOText(@"nav.note.rerouteFail")]||[self.note isEqual:TIOText(@"nav.note.timeout")])self.note=nil;} // back on the old route
    if(!self.simulated&&!self.rerouting&&TIOGuideShouldReroute(&_reroute,off,now)){self.rerouting=YES;self.note=TIOText(@"nav.note.offRoute");[self traceEvent:@"reroute"];[self calculateFrom:CLLocationCoordinate2DMake(lat,lon) mode:self.mode reroute:YES];}
    if(s.offRoute<=TIOGuideOffRouteMeters)self.snapStep=s.step;
    // The last 25 m are often not reached: the car park, the platform, the door round the corner. Standing near the end is the end.
    TIOGuideProgressResult p=TIOGuideProgress(self.guide,s);
    BOOL arrive=TIOGuideArrived(self.guide,s,lat,lon)||(self.simulated?TIOGuideSimulate(self.guide,self.simElapsed,SimSpeed(self.mode)).done:[self restsNearEnd:lat lon:lon remaining:p.remainingMeters now:now]);
    NSInteger icon=arrive?TIOGuideIconArrive:self.rerouting||self.noRoute?TIOGuideIconUnknown:TIOGuideIcon(self.guide,s.step);
    // No new route to be had (no signal): the nearest turn of a route that is streets away would be a wrong turn here. Say how far off it is.
    BOOL lost=self.noRoute&&!self.rerouting&&!arrive;
    NSString *number=nil,*key=self.rerouting&&!arrive?/*i18n:id*/@"nav.turn.rerouting":lost?/*i18n:id*/@"nav.turn.offRoute":TIOGuideStepKey(self.guide,s.step,icon,&number);
    NSString *road=icon==TIOGuideIconArrive||self.rerouting||lost?@"":TIOGuideManeuverRoad(self.guide,s.step);
    // Show the matched position when close to the route; the raw fix when clearly off it.
    BOOL matched=s.offRoute<=15;double plat=matched?s.lat:lat,plon=matched?s.lon:lon;
    NSArray *ahead=TIOGuideUpcoming(self.guide,s,512);
    NSMutableDictionary *f=[@{@"phase":@"navigating",@"icon":@(icon),@"meters":@(arrive?0:TIOGuideRoundMeters(lost?s.offRoute:p.toManeuver)),@"road":road,@"remainingMeters":@(arrive?0:TIOGuideRoundMeters(p.remainingMeters)),@"remainingSeconds":@(arrive?0:60*(long)ceil(p.remainingSeconds/60)),
        @"simulated":@(self.simulated),@"segment":@(s.step),@"observedAt":@(NSDate.date.timeIntervalSince1970),@"tnrSource":self.simulated?@"mapkit-simulation":@"mapkit-realtime"} mutableCopy];
    if(icon==TIOGuideIconArrive)[self nameEndIn:f];
    [f addEntriesFromDictionary:Turn(key,number)];[f addEntriesFromDictionary:TNVNormalizeCoordinates(ahead)];
    f[@"navSpeed"]=@(isfinite(speed)&&speed>=0?speed:0);f[@"tnrLocation"]=@[@(plat),@(plon)];f[@"tnrLocationAt"]=@(self.simulated?now:now-MAX(0,-self.fix.timestamp.timeIntervalSinceNow));f[@"navHeading"]=@((unsigned)lround(TIOGuideHeading(course,speed,s.bearing))%360);
    f[@"tnrCurrentRoad"]=s.step>0?TIOGuideFullRoadName(self.guide.steps[s.step-1].instructions):(self.guide.initialRoad?:@"");
    f[@"tnrNextRoad"]=TIOGuideFullRoadName(self.guide.steps[s.step].instructions);
    f[@"tnrRoute"]=self.guide.points;f[@"tnrRouteStart"]=@(s.segment);
    NSDictionary *frame=[self.roadMap decorate:f coordinates:ahead];self.display=frame;
    if(!self.firstFrameAt)self.firstFrameAt=now;
    if(self.glassesStarted){self.seams.glassesOffer(frame);self.offers++;}
    else if(!self.glassesTried&&(!self.roadMap.enabled||frame[@"tnrScene"]||now-self.firstFrameAt>5))[self startGlasses:frame];
    if(arrive)[self arriveWithFrame:frame];
}
// YES while a start the user asked for waits for the glasses' music page to close. The page needs a moment after its answer
// until it is off the glasses, and a START in that moment would be refused.
static const NSTimeInterval kMusicWait=6,kMusicSettle=1;
- (BOOL)waitsForMusic:(NSTimeInterval)now{
    if(!self.seams.musicOpen||!self.seams.closeMusic)return NO;BOOL open=self.seams.musicOpen();
    if(!self.musicAskedAt){if(!open)return NO;self.musicAskedAt=self.openMapsAt=now;self.musicGoneAt=0;self.seams.closeMusic();[self traceEvent:@"music-close"];return YES;}
    if(now-self.musicAskedAt>=kMusicWait)return NO;
    if(open){self.musicGoneAt=0;return YES;}
    if(!self.musicGoneAt)self.musicGoneAt=now;return now-self.musicGoneAt<kMusicSettle;
}
- (void)startGlasses:(NSDictionary *)frame{
    if(![self mayStartGlasses])return;NSString *busy=GlassesBusy(self.seams);NSTimeInterval now=self.seams.clock();
    // A start the user asked for waits for the music page, and for the old session's STOP (Reconnect glasses while the route runs, a trip
    // right after another): until that is through, or its 8 s are over, the start would be refused with an alert.
    // Glasses not asked yet answer neither: the hub's question comes at once, and the page closes when they have answered it.
    if(!busy&&!self.autoStart&&([self waitsForMusic:now]||[self.seams.glassesStatus()[@"active"] boolValue])&&![self unasked])return; // glassesTried stays NO: the next frame asks again
    if(self.musicAskedAt)self.openMapsAt=now; // Apple Maps waits for the close (above), and from here for the answer to this start
    self.glassesTried=YES;BOOL automatic=self.autoStart;self.autoStart=NO;
    if(busy){self.note=[[busy stringByAppendingString:@" "] stringByAppendingString:TIOText(@"nav.busy.suffix")];[self traceEvent:@"glasses-start" with:@{@"automatic":@(automatic),@"captionsBusy":@YES}];return;}
    // The phone's own try was decided while nothing refused it, but it goes with the next fix, which a GPS gap can put minutes later.
    // Ask again: a START into a link that dropped meanwhile loses its file. Not sent, it is due again as soon as nothing refuses it.
    if(automatic&&!self.seams.glassesCanStart()){self.retryAt=self.seams.clock();if([self unasked])[self askFirst];else self.note=[self reconnectPending]?TIOText(@"nav.note.reconnecting"):TIOText(@"nav.note.lost");[self traceEvent:@"glasses-start" with:@{@"automatic":@YES,@"held":@YES}];return;}
    BOOL resume=self.glassesAccepted;if(resume){NSMutableDictionary *again=[frame mutableCopy];again[@"resume"]=@YES;frame=again;}
    self.glassesStarted=self.seams.glassesStart(frame);self.autoAwaiting=automatic&&self.glassesStarted; // the window stays open until the glasses accept (the tick)
    [self traceEvent:@"glasses-start" with:@{@"automatic":@(automatic),@"resume":@(resume),@"glassesNote":self.glassesStarted?@"":self.seams.glassesStatus()[@"note"]?:@""}];
    if(self.glassesStarted&&[self.pendingAlert.firstObject isEqual:TIOText(@"nav.alert.glasses.title")])self.pendingAlert=nil; // "Glasses didn't start", left by an earlier try and not shown yet
    if(self.glassesStarted){self.glassesEverStarted=YES;if([self.note isEqual:TIOText(@"nav.note.reconnecting")])self.note=nil;}
    else if([self unasked])[self askFirst];
    else if(automatic)self.note=[self reconnectPending]?TIOText(@"nav.note.reconnecting"):TIOText(@"nav.note.lost"); // no alert: the next attempt or the note says it
    else [self leaveAlert:TIOText(@"nav.alert.glasses.title") message:TIOText(@"nav.alert.glasses.message")];
}
- (void)arriveWithFrame:(NSDictionary *)frame{
    self.arrived=YES;self.note=[NSString stringWithFormat:FormatText(@"nav.note.arrived"),self.destinationName?:TIOText(@"nav.dest.yours")];[self traceEvent:@"arrived"];[self changed];NSUInteger g=self.generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(g==self.generation&&self.arrived)[self stopNavigation:self.note reason:@"arrived"];});
}

#pragma mark Apple Maps hand-off
- (void)openAppleMapsAfterGlasses{
    self.openMapsPending=YES;self.openMapsAt=self.seams.clock();self.note=TIOText(@"nav.note.connectingMaps");[self changed];
}
// Handing the START to the file sender is not the glasses having it, and Apple Maps opened on a refusal would cover
// the message that says why the glasses stay dark. So: open once the glasses answered OK, or after 8 s without an
// answer; stay here when they refused.
- (void)handOffWhenReady:(NSTimeInterval)now{
    if(self.glassesTried&&!self.glassesStarted){
        self.openMapsPending=NO;[self traceEvent:@"maps-held"];
        if([self.note isEqual:TIOText(@"nav.note.connectingMaps")]){self.note=TIOText(@"nav.note.navigating");[self changed];}
        else if(self.glassesEverStarted&&![self unasked])[self leaveAlert:TIOText(@"nav.alert.glasses.title") message:TIOText(@"nav.alert.glasses.message")]; // refused by the glasses' own answer; a refusal on the phone has left its alert already, and glasses not asked yet have the hub's question
        return;}
    NSDictionary *s=self.glassesStarted?self.seams.glassesStatus():nil;
    if([s[@"snapshots"] unsignedIntegerValue]||[s[@"inFlightAck"] boolValue]||now-self.openMapsAt>8){self.openMapsPending=NO;[self openAppleMaps];}
}
- (void)openAppleMaps{
    if(!self.destination)return;NSString *mode=self.mode==ModeDrive?MKLaunchOptionsDirectionsModeDriving:self.mode==ModeCycle?MKLaunchOptionsDirectionsModeCycling:MKLaunchOptionsDirectionsModeWalking;
    [self traceEvent:@"open-apple-maps"];
    BOOL ok=self.seams.openMaps(@[[MKMapItem mapItemForCurrentLocation],self.destination],@{MKLaunchOptionsDirectionsModeKey:mode});
    if(!ok)[self leaveAlert:TIOText(@"nav.alert.maps.title") message:TIOText(@"nav.alert.maps.message")];
}

#pragma mark Glasses and roads
- (BOOL)reconnect{
    if(self.glassesTried&&[self unasked]){[self traceEvent:@"reconnect-unasked"];[self askFirst];return YES;} // before "busy": waiting wouldn't help
    NSDictionary *status=self.seams.glassesStatus(); // a failed session's unresolved file blocks only until it is abandoned
    if([status[@"busy"] boolValue]&&![status[@"fileAbandoned"] boolValue]){[self traceEvent:@"reconnect-refused"];return NO;}
    if([self.seams.glassesStatus()[@"active"] boolValue])self.seams.glassesStop();
    self.glassesStarted=NO;self.glassesTried=NO;self.autoStart=NO;self.glassesGone=NO;self.musicAskedAt=0;self.firstFrameAt=0;self.note=TIOText(@"nav.note.reconnecting");[self traceEvent:@"reconnect"];[self changed];return YES;
}
#pragma mark Without a route
static const NSTimeInterval kNearKeep=1800,kNearKeepOff=15,kNearAsk=60,kNearOld=10,kNearGone=60;
// The running map's own note: no good position yet, or lost on the glasses. A page opened now still shows it.
- (BOOL)nearNote{return self.nearby&&([self.note isEqual:TIOText(@"nav.near.wait")]||[self.note isEqual:TIOText(@"nav.near.lost")]);}
- (BOOL)areaAllowed{return [NSUserDefaults.standardUserDefaults boolForKey:AreaKey];}
- (void)setAreaAllowed:(BOOL)allowed{
    if(allowed==self.areaAllowed)return;
    BOOL up=[self nearShown];[self endNearby]; // turned off, the map ends; turned on, the words that it was off
    [NSUserDefaults.standardUserDefaults setBool:allowed forKey:AreaKey];
    if(!allowed)[self.roadMap forgetArea];
    // The map only takes the place of words that are still on the glasses. Their session here outlives the page, and a START then would open one the wearer
    // has closed. The map gets a session of its own, so that the minute without a position counts for it.
    else if(up)[self beginNearby];
    [self changed];
}
// Its page is on the glasses, as far as their last answer says.
- (BOOL)nearShown{NSDictionary *s=self.seams.glassesStatus();return self.nearby&&self.glassesStarted&&[s[@"active"] boolValue]&&[s[@"pageUp"] boolValue];}
// How far a question of the glasses has got while no START is out.
- (NSString *)nearReason{
    if(!self.areaAllowed)return @"switched-off";if(self.locator.authorizationStatus==kCLAuthorizationStatusNotDetermined)return @"location-question";
    return self.nearOff?@"location-off":self.nearFix?@"before-send":@"no-position";
}
// Only words to say, no position needed: the switch is off, or location isn't allowed.
- (BOOL)nearWords{return self.nearOff||!self.areaAllowed;}
- (void)showNearby{
    if(self.nearby||self.navigating)return;[self.seams.requests done:nil]; // what the button starts answers no question of the glasses
    CLAuthorizationStatus s=self.locator.authorizationStatus;
    if(s==kCLAuthorizationStatusDenied||s==kCLAuthorizationStatusRestricted){[self leaveAlert:TIOText(@"nav.alert.location.title") message:TIOText(@"nav.alert.location.message")];return;}
    if([self refusesRoughLocation])return;
    self.nearAsked=0;if(self.areaAllowed)[self beginNearby];else [self askForArea:YES];
}
// Asked each time the map without a route is turned on, by the switch or by the button (show: a yes starts the map too, however long it took), one
// question at a time. It is open for as long as something holds its yes: the sheet lets go of it on Turn on, Cancel and a swipe, and so does a sheet
// that never came up.
- (void)askForArea{[self askForArea:NO];}
- (void)askForArea:(BOOL)show{
    if(_nearQuestion)return;
    NSObject *open=[NSObject new];self.nearQuestion=open;__weak typeof(self) weak=self;
    self.seams.confirm(TIOText(@"nav.near.ask.title"),TIOText(@"nav.near.ask.message"),TIOText(@"nav.near.ask.on"),^{
        (void)open;[weak setAreaAllowed:YES];if(show)[weak beginNearby];});
}
// The wearer opened Navigation on the glasses, or pressed there again, and nothing runs on them.
- (void)glassesAsked{
    NSTimeInterval now=self.seams.clock();TIOMapRequests *r=self.seams.requests;NSString *app=self.seams.appState();
    if(self.navigating){[r noteIn:app why:@"route"];if(!self.arrived&&self.glassesTried)[self reconnect];return;} // the trip they lost
    if(self.nearby&&self.glassesStarted&&now-self.nearStartedAt<10&&!self.nearUp){ // the answer to the press before is on its way
        if(!r.why&&self.areaAllowed)[r askedIn:app why:@"no-answer"]; // or to the button's START: then this press is the first
        return;}
    self.nearAsked=self.nearSince=now;
    // With the switch off no map comes of it, whatever becomes of the words that say so: it is over with that reason.
    [r askedIn:app why:self.nearby||!self.areaAllowed?[self nearReason]:@"background"];if(!self.areaAllowed)[r done:nil];
    if(self.nearby){if([self.seams.glassesStatus()[@"active"] boolValue])self.seams.glassesStop();self.glassesStarted=self.glassesTried=self.nearUp=NO;self.firstFrameAt=0;self.musicAskedAt=0;[self nearFrame:now];return;}
    [self glassesWait];
}
// With the app behind another one location may not be started: the request waits for the user to bring it to the front.
- (void)glassesWait{
    if(self.seams.clock()-self.nearAsked>kNearAsk){self.nearAsked=0;[self.seams.requests done:nil];return;}
    if([self.seams.appState() isEqual:@"active"])[self beginNearby];
}
// With the switch off only the words for the glasses that say so: no location, no compass, no street map.
- (void)beginNearby{
    if(self.nearby||self.navigating)return;BOOL on=self.areaAllowed;NSTimeInterval now=self.seams.clock();CLAuthorizationStatus s=self.locator.authorizationStatus;
    self.nearby=YES;self.nearUp=self.nearTook=NO;self.nearOff=s==kCLAuthorizationStatusDenied||s==kCLAuthorizationStatusRestricted;self.nearSeen=self.nearSince=now;self.nearStartedAt=self.nearOffered=0;self.nearFix=nil;self.compassAt=0;_nearHeading=(NRHeading){0};
    [self.seams.requests now:[self nearReason]];
    self.glassesStarted=self.glassesTried=NO;self.firstFrameAt=0;self.musicAskedAt=0;self.display=nil;self.pendingAlert=nil;
    if(on){
        [self.roadMap reset];self.roadMap.area=YES;self.roadMap.enabled=YES;self.roadMap.allowNetwork=YES;
        self.locator.desiredAccuracy=kCLLocationAccuracyBest;self.locator.distanceFilter=kCLDistanceFilterNone;self.locator.activityType=CLActivityTypeFitness;
    }
    self.note=nil;[self settle];
    if(on){[self startLocating];if(!self.nearOff)[self locateInBackground];[self followCompass:YES];}
    if(on&&self.fix&&-self.fix.timestamp.timeIntervalSinceNow<kNearOld)[self nearFix:self.fix];else [self nearFrame:now]; // the page has located already
    [self changed];
}
- (void)endNearby{if(!self.nearby)return;[self.seams.requests done:@"ended-here"];[self endNearby:nil];}
- (void)endNearby:(NSString *)note{
    [self.seams.requests done:nil];
    self.seams.glassesStop();self.glassesStarted=self.glassesTried=NO;[self leaveNearby];self.note=note;[self settle];[self changed];
}
// Gives back what it used. YES: its page is up on the glasses.
- (BOOL)leaveNearby{
    BOOL up=[self nearShown];
    self.nearby=NO;self.nearAsked=0;self.nearFix=nil;self.display=nil;[self followCompass:NO];[self locateInFront];
    [self.roadMap reset];self.roadMap.area=NO;self.roadMap.enabled=[NSUserDefaults.standardUserDefaults boolForKey:RoadsKey];
    if(self.guide&&self.pageVisible&&self.roadMap.enabled){self.roadMap.allowNetwork=YES;[self.roadMap prefetchRoute:self.guide.points];} // planned while the map ran
    if(!up&&self.glassesStarted)self.seams.glassesStop(); // the trip's own START opens the page
    return up;
}
// The wearer may have closed the page in the seconds before a trip took its session over. The trip's first answer says so: then it starts a session of its own.
- (void)checkTakeover{
    NSDictionary *s=self.seams.glassesStatus();if(!self.navigating||!self.glassesStarted){self.nearTook=NO;return;}
    if(!self.nearCount){self.nearCount=[s[@"snapshots"] unsignedIntegerValue]+1;return;}
    if([s[@"snapshots"] unsignedIntegerValue]<self.nearCount||[s[@"busy"] boolValue])return;
    self.nearTook=NO;if(![s[@"pageUp"] boolValue])[self reconnect];
}
// The compass of the phone counts only while the app is in front: the phone is then in the hand, not in a pocket.
- (void)followCompass:(BOOL)on{
    self.compassAt=0;if(self.seams.compass)self.seams.compass(on&&self.nearby&&self.areaAllowed&&[self.seams.appState() isEqual:@"active"]);
}
- (void)watchCompass:(void(^)(double,double))watcher{self.compassWatcher=watcher;if(!self.nearby&&self.seams.compass)self.seams.compass(watcher!=nil);}
- (void)locationManager:(CLLocationManager *)manager didUpdateHeading:(CLHeading *)h{if(self.compassWatcher)self.compassWatcher(h.magneticHeading,h.headingAccuracy);self.compass=h.trueHeading;self.compassError=h.trueHeading<0?-1:h.headingAccuracy;self.compassAt=self.seams.clock();}
- (void)nearFix:(CLLocation *)l{
    TIOMapRequests *r=self.seams.requests;BOOL waits=[r.why isEqual:@"no-position"]||[r.why isEqual:@"rough-position"];
    if(l.horizontalAccuracy>50){if(waits)[r now:@"rough-position"];return;}
    NSTimeInterval now=self.seams.clock();self.nearFix=l;self.nearAt=now-MAX(0,-l.timestamp.timeIntervalSinceNow);if(waits)[r now:@"before-send"];
    [self nearFrame:now];self.seams.glassesPump();
}
// Why a session that has ended did. It can also end for a reason that sets none of these: the words for that stay general.
static NSString *StopReason(NSDictionary *s){
    switch([s[@"refused"] unsignedIntValue]){
        case TN_BAD_PACKET:return @"glasses-older";case TN_UNAUTHORIZED:return @"glasses-unpaired";case TN_BUSY:return @"glasses-busy";
        case TN_UI_FAILED:return @"glasses-page";case TN_STALE:case TN_NO_SESSION:return @"glasses-ended";}
    if([s[@"sessionGone"] boolValue])return @"glasses-ended";NSString *why=s[@"stopped"];return why.length?why:@"phone-refused";
}
- (void)nearTick:(NSTimeInterval)now{
    TIOMapRequests *r=self.seams.requests;
    if(self.glassesStarted){
        NSDictionary *s=self.seams.glassesStatus();
        if([s[@"pageUp"] boolValue]&&[s[@"active"] boolValue]){self.nearSeen=now;self.nearUp=YES;self.nearAsked=0;[r done:self.nearOff?@"location-off":@"shown"];}
        else if([s[@"active"] boolValue]&&[s[@"snapshots"] unsignedIntegerValue])[r now:@"page-dark"];
        if([s[@"failed"] boolValue]||(![s[@"active"] boolValue]&&![s[@"busy"] boolValue])){
            [r done:StopReason(s)];self.glassesStarted=NO;unsigned why=[s[@"refused"] unsignedIntValue];
            // Once its page was up, or when the glasses asked and their answer got lost, it stays ready for the next press there. Refused at the start it is over.
            if(!self.nearUp&&(why||!self.nearAsked)){
                BOOL quiet=self.nearAsked!=0;[self endNearby:nil];
                if(why==TN_BAD_PACKET)[self leaveAlert:TIOText(@"kit.unavailable.firmware") message:TIOText(@"kit.unavailable.firmwareDetail")];
                else if(!quiet)[self leaveAlert:TIOText(@"nav.alert.glasses.title") message:TIOText(@"nav.alert.glasses.message")];
                return;}
            self.note=TIOText(@"nav.near.lost");[self changed];
        }
    }
    // A minute without a first START and it is over, so that nothing lights up long after the press. The system's own question for location takes its
    // time, and the answer to it counts as the request.
    if(self.areaAllowed&&self.locator.authorizationStatus==kCLAuthorizationStatusNotDetermined){self.nearSince=now;self.nearAsked=0;}
    else if(!self.nearStartedAt){
        if(now-self.nearSince>kNearAsk){
            BOOL blocked=self.nearFix||self.nearWords,quiet=self.nearAsked!=0;[self endNearby:blocked?nil:TIOText(@"nav.near.noFix")];
            if(blocked&&!quiet)[self leaveAlert:TIOText(@"nav.alert.glasses.title") message:TIOText(@"nav.alert.glasses.message")];
            return;}
        if(!self.nearFix&&!self.nearWords&&!self.note&&now-self.nearSince>5){self.note=TIOText(@"nav.near.wait");[self changed];}
    }
    if(now-self.nearSeen>(self.nearWords?kNearKeepOff:kNearKeep)){
        if(!self.nearWords&&self.nearAsked&&now-self.nearAsked<=kNearAsk)[r now:@"time-over"]; // an older request that is still open keeps what held it up
        [self endNearby:nil];return;}
    if(now-self.nearOffered>=1)[self nearFrame:now]; // between fixes: the phone turning, and the position growing old
}
// The glasses cut a line that is too wide, without a mark. Their estimate of a width (est_px in the firmware's nav_view.c), here at 16 px, the smallest size.
static double LensWidth(NSString *s){
    double u=0;for(NSUInteger i=0;i<s.length;i++){unichar c=[s characterAtIndex:i];
        u+=c==0xb7?34:c>=0x80?100:strchr(" .,:;'",c)?28:strchr("ilj!|",c)?26:strchr("ftrI-()",c)?36:c=='m'?88:strchr("wMW",c)?90:c>='A'&&c<='Z'?68:56;}
    return u*16/100;
}
// A street's name in its line (in, with %@ for the name; nil: the name alone), shortened until the line fits.
static NSString *LensLine(NSString *name,NSString *(^in)(NSString *),double width,NSUInteger bytes){
    NSString *line=in?in(name):name,*cut=name;
    while(cut.length&&(LensWidth(line)>width||[line lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>bytes)){
        cut=[cut substringToIndex:[cut rangeOfComposedCharacterSequenceAtIndex:cut.length-1].location];NSString *s=[[cut stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] stringByAppendingString:@"…"];line=in?in(s):s;}
    return line;
}
static const double kLensMiddle=324,kLensUnder=264,kLensWhole=246; // the middle line, the line under the number, and the line of the whole width (308 at 20 px)
static NSString *NearMeters(double m){return TIONavMetersIn(m<100?5*lround(m/5):m,TIOGlassesLanguage());}
// Every text here is for the glasses, in their language. What the page says beside it (note) is in its own.
- (void)nearFrame:(NSTimeInterval)now{
    self.nearOffered=now;NSTimeInterval age=now-self.nearAt;NSMutableDictionary *f=[@{@"phase":@"nearby",@"meters":@0,@"nearbyWays":@0,@"nearbyLost":@NO,@"nearbyAnswer":@(self.nearAsked!=0),@"turn":@"",@"road":@"",@"tnrPassing":@"",@"tnrSource":@"mapkit-realtime"} mutableCopy];
    BOOL whole=YES; // what there is to say, or the 2 s the streets get to come from the phone's files or the network
    if(!self.areaAllowed){f[@"road"]=TIOGlassesText(/*i18n:id*/@"nav.near.shut");f[@"turn"]=TIOGlassesText(/*i18n:id*/@"nav.near.shutHow");}
    else if(self.nearOff)f[@"turn"]=TIOGlassesText(/*i18n:id*/@"nav.near.off");
    else if(!self.nearFix)return;
    else if(age>(self.nearFix.speed>.5?kNearOld:kNoGPSSlow)){ // standing, iOS may leave out fixes
        NSDateFormatter *c=[NSDateFormatter new];c.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];c.dateFormat=@"HH:mm";
        f[@"turn"]=[NSString stringWithFormat:GlassesFormat(/*i18n:id*/@"nav.near.old"),[c stringFromDate:self.nearFix.timestamp]];if(age<=kNearGone)f[@"tnrHold"]=@YES;
    }else{
        CLLocation *l=self.nearFix;BOOL compass=self.compassAt&&now-self.compassAt<5;double way=nr_heading(&_nearHeading,now,l.speed,l.course,l.courseAccuracy,compass?self.compass:-1,compass?self.compassError:-1);
        f[@"tnrLocation"]=@[@(l.coordinate.latitude),@(l.coordinate.longitude)];f[@"tnrLocationAt"]=@(self.nearAt);f[@"nearAccuracy"]=@(l.horizontalAccuracy);f[@"navHeading"]=@(way);f[@"navSpeed"]=@(MAX(0,l.speed));
        NSDictionary *d=[self.roadMap nearby:f];NRState state=[d[@"nearState"] intValue];if(state==NR_WEAK&&self.display)return;f=[d mutableCopy];whole=state!=NR_NO_ROADS&&f[@"tnrScene"];
        if(age>3.5)f[@"tnrHold"]=@YES; // the glasses keep the map they have; a position this old is not sent
        NSString *street=f[@"nearStreet"]?:@"";f[@"tnrPassing"]=street;double metres=[f[@"nearMetres"] doubleValue];
        switch(state){
            case NR_AHEAD:
                f[@"meters"]=@(metres<100?5*lround(metres/5):10*lround(metres/10));f[@"nearbyWays"]=f[@"nearWays"];f[@"turn"]=LensLine(f[@"nearCross"]?:@"",nil,kLensUnder,TN_TURN_MAX);
                if([f[@"nearThen"] length]){NSString *far=NearMeters([f[@"nearThenMetres"] doubleValue]);f[@"road"]=LensLine(f[@"nearThen"],^(NSString *name){return [NSString stringWithFormat:GlassesFormat(/*i18n:id*/@"nav.near.then"),name,far];},kLensMiddle,TN_ROAD_MAX);}
                break;
            case NR_DEAD_END:f[@"turn"]=[NSString stringWithFormat:GlassesFormat(/*i18n:id*/@"nav.near.ends"),NearMeters([f[@"nearEnd"] doubleValue])];break;
            case NR_CLEAR:f[@"nearbyWays"]=@1;break;
            case NR_ON_ROAD:f[@"nearbyLost"]=@YES;f[@"turn"]=LensLine(street,nil,kLensWhole,TN_TURN_MAX);f[@"road"]=TIOGlassesText(/*i18n:id*/@"nav.near.walk");f[@"tnrPassing"]=@"";break;
            case NR_OFF_ROAD:f[@"nearbyLost"]=@YES;f[@"turn"]=TIOGlassesText(/*i18n:id*/@"nav.near.none");break;
            default:f[@"turn"]=TIOGlassesText(/*i18n:id*/@"nav.near.noMap");
        }
    }
    self.display=f;if(!self.firstFrameAt)self.firstFrameAt=now;
    if(self.glassesStarted)self.seams.glassesOffer(f);else if(!self.glassesTried&&(whole||now-self.firstFrameAt>=2))[self startNearby:f now:now];
}
// One START for the button or for each press on the glasses; nothing starts it again by itself.
- (void)startNearby:(NSDictionary *)frame now:(NSTimeInterval)now{
    TIOMapRequests *r=self.seams.requests;if(![self mayStartGlasses]){[r now:@"background"];return;}BOOL asked=self.nearAsked!=0;
    if(asked&&now-self.nearAsked>kNearAsk){self.nearAsked=0;self.glassesTried=YES;[r done:nil];return;} // the wearer has long looked away
    NSString *busy=GlassesBusy(self.seams);NSDictionary *s=self.seams.glassesStatus();
    if(!busy&&![self unasked]){
        BOOL music=[self waitsForMusic:now];
        if(music||[s[@"active"] boolValue]||([s[@"busy"] boolValue]&&![s[@"fileAbandoned"] boolValue])){[r now:music?@"music-page":@"session-busy"];return;}} // the next frame tries again
    self.glassesTried=YES;
    if(!busy&&self.seams.glassesStart(frame)){
        self.glassesStarted=YES;self.nearStartedAt=now;if(self.nearNote)self.note=nil;[r now:@"no-answer"];[self changed];return;}
    [r done:busy?@"captions":self.seams.glassesRefusal?self.seams.glassesRefusal():@"phone-refused"];
    if(asked)return; // their page says "No position"; a press there asks again
    [self endNearby:busy?[[busy stringByAppendingString:@" "] stringByAppendingString:TIOText(@"nav.busy.suffix")]:nil];
    if([self unasked])[self askFirst];else if(!busy)[self leaveAlert:TIOText(@"nav.alert.glasses.title") message:TIOText(@"nav.alert.glasses.message")];
}
#pragma mark Published state
- (TIONavigationGlasses)glassesState{
    if(!self.navigating)return TIONavigationGlassesNone;if(self.glassesStarted)return TIONavigationGlassesConnected;
    return !self.glassesTried||[self reconnectPending]?TIONavigationGlassesReconnecting:TIONavigationGlassesLost;
}
- (TIONavigationSummary *)summary{
    TIONavigationSummary *m=[TIONavigationSummary new];if(!self.navigating)return m;
    m.running=YES;m.simulated=self.simulated;m.arrived=self.arrived;m.destinationName=self.destinationName;m.glasses=[self glassesState];
    m.glassesText=m.glasses==TIONavigationGlassesConnected?TIOText(@"nav.glasses.connected"):m.glasses==TIONavigationGlassesLost?TIOText(@"nav.glasses.notConnected"):self.glassesEverStarted?TIOText(@"nav.note.reconnecting"):TIOText(@"nav.glasses.connecting");
    NSString *name=self.destinationName?:TIOText(@"nav.dest.yours");
    // Arrived: no time left to show; the summary says the trip has arrived instead of "0 min" for the 3 s until it ends.
    if(self.arrived){m.title=[NSString stringWithFormat:FormatText(@"nav.summary.arrived"),name];m.detail=@"";return m;}
    m.title=[NSString stringWithFormat:FormatText(self.simulated?@"nav.summary.simulating":@"nav.summary.navigating"),name];
    NSDictionary *d=self.display;double seconds=d?[d[@"remainingSeconds"] doubleValue]:self.route?self.route.expectedTravelTime:-1;
    NSMutableArray *parts=[NSMutableArray new];
    if(d)[parts addObject:self.rerouting?TIOText(@"nav.turn.rerouting"):self.noRoute?TIOText(@"nav.turn.offRoute"):[NSString stringWithFormat:FormatText(@"nav.summary.turn"),TIONavTurnText([d[@"icon"] integerValue]),TIONavMeters([d[@"meters"] doubleValue])]];
    if(isfinite(seconds)&&seconds>=0){
        NSString *left=[NSString stringWithFormat:FormatText(@"nav.summary.left"),TIONavMinutes(seconds)];[parts addObject:left];
        m.minutesLeft=MAX(1,lround(ceil(seconds/60)));
    }
    m.detail=[parts componentsJoinedByString:@" · "];
    return m;
}
// At once for an event, and at most once a second while only the numbers change (the tick posts what waited).
- (void)publish{
    TIONavigationSummary *now=[self summary],*last=self.posted;if([now isEqual:last])return;
    NSTimeInterval t=self.seams.clock();if([now sameEvent:last]&&t-self.lastPost<1)return;
    self.posted=now;self.lastPost=t;
    [NSNotificationCenter.defaultCenter postNotificationName:TIONavigationServiceDidChangeNotification object:self userInfo:@{TIONavigationNoticeRunning:@(now.running)}];
}
- (BOOL)roadsAllowed{return [NSUserDefaults.standardUserDefaults boolForKey:RoadsKey];}
- (void)setRoadsAllowed:(BOOL)allowed{
    [NSUserDefaults.standardUserDefaults setBool:allowed forKey:RoadsKey];
    if(!allowed)[self.roadMap forgetSavedRoads];
    if(self.roadMap.area)return; // the map without a route uses the street map now; its end sets it back (leaveNearby)
    self.roadMap.enabled=allowed;self.roadMap.allowNetwork=allowed;if(allowed&&self.guide)[self.roadMap prefetchRoute:self.guide.points];
}
// Kept across opens of the page, so Live stays the source until the user picks Simulate. A running trip keeps its own.
- (BOOL)simulationChosen{return [NSUserDefaults.standardUserDefaults boolForKey:SourceKey];}
- (void)setSimulationChosen:(BOOL)chosen{[NSUserDefaults.standardUserDefaults setBool:chosen forKey:SourceKey];}

#pragma mark Background trace
// Evidence for the unresolved background stall: what the app, location and glasses transport were doing, sampled every
// 2 s, and each lifecycle event. NavigationTrace.h has the file format. No coordinates are stored.
- (NSMutableDictionary *)traceLine:(NSString *)event{
    self.lastTrace=self.seams.clock();NSDictionary *s=self.seams.glassesStatus();
    NSMutableDictionary *e=[@{@"event":event,@"t":@(round(self.lastTrace*10)/10),@"app":self.seams.appState(),@"fixes":@(self.fixes),@"offers":@(self.offers),@"glassesStarted":@(self.glassesStarted),@"simulated":@(self.simulated),@"rerouting":@(self.rerouting),@"weak":@(self.weak)} mutableCopy];
    if(self.fix)e[@"fixAge"]=@(round(-self.fix.timestamp.timeIntervalSinceNow*10)/10);
    NSDictionary *roads=self.roadMap.coverageStatus;e[@"roadsOn"]=@(self.roadMap.enabled);e[@"roadFeatures"]=roads[@"features"]?:@0;e[@"roadRequests"]=roads[@"requests"]?:@0;e[@"roadLoading"]=roads[@"requestInFlight"]?:@NO;e[@"tilesWanted"]=roads[@"tiles"][@"wanted"]?:@0;e[@"tilesSaved"]=roads[@"tiles"][@"saved"]?:@0;e[@"tilesFailed"]=roads[@"tiles"][@"failed"]?:@0;e[@"tileBytes"]=roads[@"tiles"][@"downloadedBytes"]?:@0;
    for(NSString *k in @[@"active",@"busy",@"failed",@"snapshots",@"maps",@"poses",@"ackMs",@"fileMs",@"poseAgeMs",@"replayPaused",@"inFlightOp",@"files",@"backoff",@"mapPaths",@"mapLabels"])if(s[k])e[k]=s[k];
    return e;
}
- (void)traceEvent:(NSString *)event{[self traceEvent:event with:nil];}
// Ticks wait in the trace's memory; anything else is a lifecycle event and is written at once with them.
- (void)traceEvent:(NSString *)event with:(NSDictionary *)extra{
    if(!self.trace.open)return;NSMutableDictionary *e=[self traceLine:event];if(extra)[e addEntriesFromDictionary:extra];
    if([event isEqual:@"tick"])[self.trace tick:e];else [self.trace event:e];
}
// The trip's first line carries what the old file's header held: build, background mode and the wall time.
- (void)startTrace{
    if(!self.trace)self.trace=[[TIONavigationTrace alloc]initWithDirectory:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon"] files:[TIONavigationTraceDiskFiles new] clock:self.seams.clock];
    NSMutableDictionary *e=[self traceLine:self.simulated?@"start-simulation":@"start-live"];
    [e addEntriesFromDictionary:@{@"build":@"MAPKIT-NAV-07",@"backgroundLocationMode":@(self.seams.backgroundLocation()),@"time":@(NSDate.date.timeIntervalSince1970)}];
    [self.trace startTrip:e];
}
- (void)endTrace:(NSString *)reason{
    if(!self.trace.open)return;NSMutableDictionary *e=[self traceLine:@"end"];e[@"reason"]=reason;e[@"time"]=@(self.endedAt.timeIntervalSince1970);[self.trace endTrip:e];
}
@end
#if TARGET_OS_IPHONE
// The wearer can open Navigation on the glasses before anything on the phone has made the service.
__attribute__((constructor)) static void FollowGlasses(void){
    [NSNotificationCenter.defaultCenter addObserverForName:TIONavigationAskedName object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){[TIONavigationService.shared glassesAsked];}];
    [NSNotificationCenter.defaultCenter addObserverForName:TIONavigationAskDroppedName object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){[TIOMapRequests.shared noteIn:AppState() why:n.object];}]; // no service for these: nothing is to be done
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){[TIORoadMap expireSavedRoads];}]; // saved streets go after 24 hours, also when they aren't used again
}
#endif
