#import "NavigationService.h"
#import "LaterClock.h"
#import "NavigationGuidance.h"
#import "NativeNavigation.h"
#import "TIOLanguage.h"
#include <assert.h>
#include <math.h>
// MKPlacemark is deprecated on newer SDKs; the service still builds its map items with it.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
// A trip belongs to TIONavigationService, not to the Navigation page. This drives the service through its seams on
// macOS, with no UIKit, network or glasses: the page's calls (attach, appear, close) are made by hand, the glasses
// session, clock, app state, screen and route search are fakes, and the location manager is a subclass that only
// records. Built with -DTIO_MAPKIT_ENABLED=1 -DNSHomeDirectory=TIOTestHome.
static NSString *Home;
NSString *NSHomeDirectory(void){assert(Home.length);return Home;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
// NativeNavigationUI.m (UIKit) is not linked: record the lifecycle marks the service leaves at its moments.
static NSMutableArray<NSString *> *Lifecycle;static NSMutableArray<NSNumber *> *ReplayPaused;
void TNVLifecycle(NSString *event){[Lifecycle addObject:event];}
void TNVReplayPaused(BOOL paused){[ReplayPaused addObject:@(paused)];}
static NSString *FormatText(NSString *key){return TIOText(key);}

@interface FakeLocator:CLLocationManager
@property CLAuthorizationStatus status;
@property BOOL updating,rough;   // rough: Precise Location is off
@property NSUInteger starts,requests;
@end
@implementation FakeLocator
- (CLAuthorizationStatus)authorizationStatus{return self.status;}
- (CLAccuracyAuthorization)accuracyAuthorization{return self.rough?CLAccuracyAuthorizationReducedAccuracy:CLAccuracyAuthorizationFullAccuracy;}
- (void)requestWhenInUseAuthorization{self.requests++;}
- (void)startUpdatingLocation{self.updating=YES;self.starts++;}
- (void)stopUpdatingLocation{self.updating=NO;}
@end
// MKRoute and MKRouteStep have no public initialisers with values: subclasses supply what GuideRoute reads.
@interface FakeStep:MKRouteStep
@property MKPolyline *line;
@property NSString *text;
@end
@implementation FakeStep
- (MKPolyline *)polyline{return self.line;}
- (NSString *)instructions{return self.text;}
- (CLLocationDistance)distance{return 100;}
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
static FakeRoute *Route(const double (*points)[2],NSUInteger count,NSArray<NSString *> *instructions){
    CLLocationCoordinate2D c[8];NSMutableArray *steps=[NSMutableArray new];for(NSUInteger i=0;i<count;i++)c[i]=CLLocationCoordinate2DMake(points[i][0],points[i][1]);
    for(NSUInteger i=0;i<count;i++){FakeStep *s=[FakeStep new];CLLocationCoordinate2D two[2]={c[i],c[MIN(i+1,count-1)]};s.line=[MKPolyline polylineWithCoordinates:two count:2];s.text=instructions[i];[steps addObject:s];}
    FakeRoute *r=[FakeRoute new];r.line=[MKPolyline polylineWithCoordinates:c count:count];r.list=steps;return r;
}
static const double Trip[4][2]={{37.7955,-122.3937},{37.7990,-122.3996},{37.8008,-122.4040},{37.8024,-122.4058}};
static FakeRoute *TripRoute(void){return Route(Trip,4,@[@"Head northwest on The Embarcadero",@"Turn left onto Battery Street",@"Turn right onto Filbert Street",@"Arrive at Coit Tower"]);}
static const double Detour[2][2]={{37.8055,-122.3937},{37.8024,-122.4058}};
static FakeRoute *DetourRoute(void){return Route(Detour,2,@[@"Head west on Bay Street",@"Arrive at Coit Tower"]);}
static CLLocation *Fix(double lat,double lon,double accuracy,double course,double speed){
    return [[CLLocation alloc]initWithCoordinate:CLLocationCoordinate2DMake(lat,lon) altitude:0 horizontalAccuracy:accuracy verticalAccuracy:-1 course:course speed:speed timestamp:NSDate.date];
}

// Out 880 m and back on a parallel street: the start lies 100 m from the end in a straight line, 1.9 km by the way.
static const double Loop[4][2]={{37.8000,-122.4100},{37.8000,-122.4000},{37.8009,-122.4000},{37.8009,-122.4100}};
static FakeRoute *LoopRoute(void){return Route(Loop,4,@[@"Head east on Bay Street",@"Turn left onto Hyde Street",@"Turn left onto North Point Street",@"Arrive at Coit Tower"]);}
// Round the block to the trip's end from the car park 60 m north of it: 540 m.
static const double Around[5][2]={{37.8030,-122.4058},{37.8042,-122.4058},{37.8042,-122.4070},{37.8024,-122.4070},{37.8024,-122.4058}};
static FakeRoute *AroundRoute(void){return Route(Around,5,@[@"Head north on Kearny Street",@"Turn left onto Bay Street",@"Turn left onto Grant Avenue",@"Turn left onto Lombard Street",@"Arrive at Coit Tower"]);}

// The world the service sees.
@interface World:NSObject
@property NSTimeInterval now;
@property NSString *app,*note;   // note: the session's footnote, as its status reports it
@property BOOL idle,accept,active;
@property NSMutableArray<NSDictionary *> *starts,*offers;
@property NSUInteger stops,pumps,opens;
@property NSMutableArray<MKDirectionsRequest *> *requests;
@property NSMutableArray *answers;   // route searches not yet answered: MapKit answers later, on the main queue
@property FakeLocator *locator;
@end
@implementation World
- (instancetype)init{if((self=[super init])){_now=1000;_app=@"active";_accept=YES;_starts=[NSMutableArray new];_offers=[NSMutableArray new];_requests=[NSMutableArray new];_answers=[NSMutableArray new];_locator=[FakeLocator new];}return self;}
- (TIONavigationSeams *)seams{
    TIONavigationSeams *s=[TIONavigationSeams new];World *w=self;
    s.glassesStart=^BOOL(NSDictionary *frame){[w.starts addObject:frame];w.active=w.accept;return w.accept;};
    s.glassesOffer=^(NSDictionary *frame){[w.offers addObject:frame];};
    s.glassesPump=^{w.pumps++;};
    s.glassesStop=^{w.stops++;w.active=NO;};
    s.glassesStatus=^NSDictionary *{return @{@"active":@(w.active),@"busy":@NO,@"failed":@NO,@"note":w.note?:@""};};
    s.captionsStatus=^NSDictionary *{return @{@"phase":@"idle"};};
    s.clock=^NSTimeInterval{return w.now;};
    s.appState=^NSString *{return w.app;};
    s.backgroundLocation=^BOOL{return NO;};
    s.holdScreen=^(BOOL on){w.idle=on;};
    s.directions=^(MKDirectionsRequest *request,void(^done)(MKRoute *,NSError *)){[w.requests addObject:request];[w.answers addObject:[done copy]];};
    s.openMaps=^BOOL(NSArray *items,NSDictionary *options){w.opens++;return YES;};
    s.locator=w.locator;
    return s;
}
- (void)answer:(MKRoute *)route{assert(self.answers.count);void(^done)(MKRoute *,NSError *)=self.answers.firstObject;[self.answers removeObjectAtIndex:0];done(route,nil);}
@end

// What a page would be told.
@interface Page:NSObject<TIONavigationServiceDelegate>
@property NSUInteger changes,ticks,moves,firstFixes;
@property NSMutableArray<NSNumber *> *routes;
@property BOOL shows;
@end
@implementation Page
- (instancetype)init{if((self=[super init]))_routes=[NSMutableArray new];return self;}
- (void)navigationServiceChanged:(TIONavigationService *)service{self.changes++;}
- (void)navigationServiceTicked:(TIONavigationService *)service{self.ticks++;}
- (void)navigationService:(TIONavigationService *)service simulatedTo:(CLLocationCoordinate2D)position{self.moves++;}
- (void)navigationService:(TIONavigationService *)service foundRoute:(BOOL)reroute{[self.routes addObject:@(reroute)];}
- (void)navigationServiceFirstFix:(TIONavigationService *)service{self.firstFixes++;}
- (void)navigationService:(TIONavigationService *)service showsUserLocation:(BOOL)shows{self.shows=shows;}
@end

static NSString *TracePath(NSString *name){return [[Home stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon"] stringByAppendingPathComponent:name];}
static NSArray<NSDictionary *> *TraceLines(NSString *name){
    NSString *text=[NSString stringWithContentsOfFile:TracePath(name) encoding:NSUTF8StringEncoding error:nil];assert([text hasSuffix:@"\n"]);NSMutableArray *out=[NSMutableArray new];
    for(NSString *l in [[text substringToIndex:text.length-1] componentsSeparatedByString:@"\n"]){NSDictionary *o=[NSJSONSerialization JSONObjectWithData:[l dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];assert([o isKindOfClass:NSDictionary.class]);[out addObject:o];}
    return out;
}
static NSArray<NSString *> *TraceEvents(NSArray<NSDictionary *> *lines){return [lines valueForKey:@"event"];}
static int Mode(NSString *name){return [[NSFileManager.defaultManager attributesOfItemAtPath:TracePath(name) error:nil][NSFilePosixPermissions] intValue];}
static void Spin(NSTimeInterval seconds){NSDate *until=[NSDate dateWithTimeIntervalSinceNow:seconds];while(until.timeIntervalSinceNow>0)CFRunLoopRunInMode(kCFRunLoopDefaultMode,until.timeIntervalSinceNow,false);}
static double Elapsed(TIONavigationService *s){return [[s valueForKey:@"simElapsed"] doubleValue];}

// The frame -updateAt: builds for these inputs, written out again from the pure helpers it calls (NavigationGuidance
// and TNVNormalizeCoordinates). The road map is off, so TIORoadMap returns the frame unchanged. *hint is the snap step
// the service carries between frames. observedAt (wall time) is checked against the clock separately.
static NSDictionary *Expected(TIOGuideRoute *guide,NSInteger *hint,double lat,double lon,double course,double speed,NSTimeInterval locationAt,BOOL simulated,BOOL simDone,BOOL rerouting,NSString *destination){
    TIOGuideSnapResult s=TIOGuideSnapMoving(guide,lat,lon,*hint,course,speed);if(s.offRoute<=TIOGuideOffRouteMeters)*hint=s.step;
    BOOL arrive=TIOGuideArrived(guide,s,lat,lon)||(simulated&&simDone);
    TIOGuideProgressResult p=TIOGuideProgress(guide,s);NSInteger icon=arrive?TIOGuideIconArrive:rerouting?TIOGuideIconUnknown:TIOGuideIcon(guide,s.step);
    NSString *key=rerouting&&!arrive?@"nav.turn.rerouting":TIOGuideTurnKey(icon),*turn=TIOTextForLanguage(key,TIOLangEnglish); // the glasses are set to English (main); no step of the route here is an exit
    NSString *road=icon==TIOGuideIconArrive?(destination?:@""):rerouting?@"":TIOGuideManeuverRoad(guide,s.step);
    BOOL matched=s.offRoute<=15;double plat=matched?s.lat:lat,plon=matched?s.lon:lon;
    NSArray *ahead=TIOGuideUpcoming(guide,s,512);
    NSMutableDictionary *f=[@{@"phase":@"navigating",@"icon":@(icon),@"meters":@(arrive?0:TIOGuideRoundMeters(p.toManeuver)),@"turn":turn,@"turnKey":key,@"turnNumber":@"",@"road":road,@"remainingMeters":@(arrive?0:TIOGuideRoundMeters(p.remainingMeters)),
        @"remainingSeconds":@(arrive?0:60*(long)ceil(p.remainingSeconds/60)),@"simulated":@(simulated),@"segment":@(s.step),@"tnrSource":simulated?@"mapkit-simulation":@"mapkit-realtime"} mutableCopy];
    [f addEntriesFromDictionary:TNVNormalizeCoordinates(ahead)];
    f[@"navSpeed"]=@(isfinite(speed)&&speed>=0?speed:0);f[@"tnrLocation"]=@[@(plat),@(plon)];f[@"tnrLocationAt"]=@(locationAt);f[@"navHeading"]=@((unsigned)lround(TIOGuideHeading(course,speed,s.bearing))%360);
    f[@"tnrCurrentRoad"]=s.step>0?TIOGuideFullRoadName(guide.steps[s.step-1].instructions):(guide.initialRoad?:@"");
    f[@"tnrNextRoad"]=TIOGuideFullRoadName(guide.steps[s.step].instructions);
    f[@"tnrRoute"]=guide.points;f[@"tnrRouteStart"]=@(s.segment);
    return f;
}
// Every key equal; observedAt inside the wall-clock window; tnrLocationAt within slack for a live fix (its age is read twice).
static void SameFrame(NSDictionary *got,NSDictionary *want,NSTimeInterval wallBefore,NSTimeInterval wallAfter,double slack){
    NSMutableDictionary *g=[got mutableCopy],*w=[want mutableCopy];double observed=[g[@"observedAt"] doubleValue];
    assert(observed>=wallBefore&&observed<=wallAfter);[g removeObjectForKey:@"observedAt"];
    if(slack>0){assert(fabs([g[@"tnrLocationAt"] doubleValue]-[w[@"tnrLocationAt"] doubleValue])<=slack);[g removeObjectForKey:@"tnrLocationAt"];[w removeObjectForKey:@"tnrLocationAt"];}
    NSMutableSet *keys=[NSMutableSet setWithArray:g.allKeys];[keys addObjectsFromArray:w.allKeys];
    for(NSString *k in keys)if(![g[k] isEqual:w[k]]){fprintf(stderr,"frame key %s: offered %s, expected %s\n",k.UTF8String,[g[k] description].UTF8String,[w[k] description].UTF8String);abort();}
}
static MKMapItem *Destination(void){return [[MKMapItem alloc]initWithPlacemark:[[MKPlacemark alloc]initWithCoordinate:CLLocationCoordinate2DMake(Trip[3][0],Trip[3][1])]];}
static CLLocationCoordinate2D Start(void){return CLLocationCoordinate2DMake(Trip[0][0],Trip[0][1]);}
// The page plans the trip: destination, simulation start, route search answered.
static void Plan(TIONavigationService *s,World *w,NSInteger mode){
    [s setDestination:Destination() name:@"Coit Tower"];[s setSimulationStart:Start()];[s planFrom:Start() mode:mode];
    assert(s.planning&&[s.note isEqual:TIOText(@"nav.note.finding")]);[w answer:TripRoute()];assert(!s.planning&&s.guide&&!s.note);
}

// The words of a trip are in the language of the glasses: here Chinese, with the page in English. The page has the same words in its own.
static void InTheGlassesLanguage(void){
    TIOSetUILanguageOverride(TIOLangEnglish);TIOSetGlassesOwnLanguage(TIOLangChinese);
    World *w=[World new];w.locator.status=kCLAuthorizationStatusAuthorizedAlways;TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];Page *page=[Page new];[s attachPage:page];[s pageWillAppear:page];
    __block BOOL dropped=NO; // the destination is a dropped pin, without a name of its own
    void(^start)(void)=^{if(dropped)[s setDestination:Destination() nameKey:@"nav.dest.pin"];else [s setDestination:Destination() name:@"Coit Tower"];[s planFrom:Start() mode:ModeDrive];
        [w answer:Route(Trip,4,@[@"Take exit 432B toward San Francisco",@"Take the ramp onto Battery Street",@"Keep right at the fork",@"Arrive at Coit Tower"])];[s startSimulated:NO mode:ModeDrive];};
    void(^at)(NSInteger,double,double)=^(NSInteger leg,double part,double speed){w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(Trip[leg][0]+part*(Trip[leg+1][0]-Trip[leg][0]),Trip[leg][1]+part*(Trip[leg+1][1]-Trip[leg][1]),5,300,speed)]];};
    BOOL(^says)(NSString *,NSString *,NSString *,NSString *)=^BOOL(NSString *turn,NSString *key,NSString *number,NSString *shown){
        NSDictionary *f=w.offers.count?w.offers.lastObject:w.starts.lastObject;TNScene t;assert([f isEqual:s.display]&&TNVScene(f,NO,&t)&&!strcmp(t.turn,turn.UTF8String));
        return [f[@"turn"] isEqual:turn]&&[f[@"turnKey"] isEqual:key]&&[f[@"turnNumber"] isEqual:number]&&[TIONavWords(f[@"turnKey"],f[@"turnNumber"],TIOUILanguage()) isEqual:shown];};
    start();at(0,.3,10);assert(w.starts.count==1&&says(@"从 432B 出口驶出",@"nav.turn.exitNumber",@"432B",@"Take exit 432B")&&[s.summary.detail containsString:@" m"]);
    // No position: the signal the glasses know, never a word of ours, and under it the turn in their language, also when that changed since the last fix.
    BOOL(^lost)(NSString *)=^BOOL(NSString *road){w.now+=9;[s tick];NSDictionary *f=w.offers.lastObject;return [f[@"turn"] isEqual:@"No GPS"]&&!f[@"turnKey"]&&!f[@"turnNumber"]&&[f[@"road"] isEqual:road]&&[s.display[@"turnKey"] isEqual:@"nav.turn.exitNumber"]&&[s.note isEqual:TIOTextForLanguage(@"nav.note.weak",TIOLangEnglish)];};
    assert(lost(@"从 432B 出口驶出 · San Francisco"));
    // Another language while there is no position: the same goes out once more in it, and no more after that.
    NSUInteger told=w.offers.count;TIOSetGlassesOwnLanguage(TIOLangEnglish);assert(lost(@"Take exit 432B · San Francisco")&&w.offers.count==told+1);
    for(int i=0;i<60;i++){w.now+=1;[s tick];}assert(w.offers.count==told+1&&[w.offers.lastObject[@"tnrHold"] isEqual:@YES]);TIOSetGlassesOwnLanguage(TIOLangChinese);
    at(0,.3,10);assert(says(@"从 432B 出口驶出",@"nav.turn.exitNumber",@"432B",@"Take exit 432B"));
    TIOSetGlassesOwnLanguage(TIOLangEnglish);assert([s.display[@"turn"] isEqual:@"从 432B 出口驶出"]&&lost(@"Take exit 432B · San Francisco"));
    at(0,.4,10);assert(says(@"Take exit 432B",@"nav.turn.exitNumber",@"432B",@"Take exit 432B"));TIOSetGlassesOwnLanguage(TIOLangChinese);
    at(1,.5,10);assert(says(@"进入匝道",@"nav.turn.ramp",@"",@"Take the ramp"));
    // Off the route: searching, and with no route to be had.
    for(int i=0;i<3;i++){w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(Detour[0][0],Detour[0][1],5,0,10)]];}assert(s.rerouting&&says(@"正在重新规划…",@"nav.turn.rerouting",@"",@"Rerouting…"));
    [w answer:nil];w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(Detour[0][0],Detour[0][1],5,0,10)]];assert(says(@"已偏离路线",@"nav.turn.offRoute",@"",@"Off route")&&[s.note isEqual:TIOTextForLanguage(@"nav.note.rerouteFail",TIOLangEnglish)]);
    // The arrival, with a position and without one.
    at(2,1,5);assert(s.arrived&&says(@"到达",@"nav.turn.arrive",@"",@"Arrive"));[s endTripWithReason:@"test"];w.active=NO;
    start();at(2,.8,3);w.now+=46;[s tick];assert(s.arrived&&says(@"到达",@"nav.turn.arrive",@"",@"Arrive")&&[w.offers.lastObject[@"tnrHold"] isEqual:@YES]);[s endTripWithReason:@"test"];w.active=NO;
    // A destination without a name of its own: our words for it, on the last leg, without a position there and at the arrival, are in the language of
    // the glasses. The page's are in this app's: the name, the note and, by the key in the frame, the line it shows.
    BOOL(^pin)(NSString *)=^BOOL(NSString *road){NSDictionary *f=w.offers.lastObject;return [f[@"road"] isEqual:road]&&[s.display[@"roadKey"] isEqual:@"nav.dest.pin"]&&[s.destinationName isEqual:@"Dropped pin"];};
    dropped=YES;start();at(0,.3,10);assert(!s.display[@"roadKey"]);at(2,.4,10);assert(pin(@"放置的图钉"));
    w.now+=9;[s tick];assert(pin(@"到达 · 放置的图钉"));TIOSetGlassesOwnLanguage(TIOLangEnglish);[s tick];assert(pin(@"Arrive · Dropped pin"));TIOSetGlassesOwnLanguage(TIOLangChinese);
    at(2,1,5);assert(s.arrived&&pin(@"放置的图钉")&&[s.note containsString:@"Dropped pin"]);[s endTripWithReason:@"test"];w.active=NO;
    start();at(2,.8,3);w.now+=46;[s tick];assert(s.arrived&&pin(@"放置的图钉")&&[s.note containsString:@"Dropped pin"]);[s endTripWithReason:@"test"];w.active=NO;
    dropped=NO;start();at(2,1,5);assert(s.arrived&&[s.display[@"road"] isEqual:@"Coit Tower"]&&!s.display[@"roadKey"]);[s endTripWithReason:@"test"];w.active=NO; // a name of its own stays as it is
    // Glasses that name no language: this app's.
    TIOSetGlassesOwnLanguage(nil);start();at(0,.3,10);w.now+=.1;at(0,.31,10);assert(says(@"Take exit 432B",@"nav.turn.exitNumber",@"432B",@"Take exit 432B"));
    TIOSetUILanguageOverride(@"auto");at(0,.32,10);assert(says(@"从 432B 出口驶出",@"nav.turn.exitNumber",@"432B",@"从 432B 出口驶出"));[s endTripWithReason:@"test"];[s pageClosed];
}

// Another destination is chosen while the last position is too old to start from: the route to the first one goes, its search under way answers for
// nothing, and the page is told of the next fix, once.
static void ANewDestinationWaits(void){
    World *w=[World new];w.locator.status=kCLAuthorizationStatusAuthorizedAlways;TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];Page *page=[Page new];[s attachPage:page];[s pageWillAppear:page];
    void(^fix)(void)=^{[s locationManager:w.locator didUpdateLocations:@[Fix(Trip[0][0],Trip[0][1],5,0,0)]];};
    fix();assert(page.firstFixes==1);Plan(s,w,ModeWalk);fix();assert(page.firstFixes==1&&s.guide);
    [s setDestination:Destination() name:@"Twin Peaks"];[s planWaitsForPosition];assert(!s.guide&&!s.route&&!s.planning);[s startSimulated:NO mode:ModeWalk];assert(!s.navigating);
    fix();assert(page.firstFixes==2);fix();assert(page.firstFixes==2);
    [s planFrom:Start() mode:ModeWalk];[s setDestination:Destination() name:@"Pier 39"];[s planWaitsForPosition];[w answer:TripRoute()];assert(!s.guide&&!s.planning); // the search for Twin Peaks answers late
    [s planFrom:Start() mode:ModeWalk];[w answer:TripRoute()];fix();assert(s.guide&&page.firstFixes==2); // a start on the map: nothing waits any more
    [s startSimulated:NO mode:ModeWalk];[s planWaitsForPosition];assert(s.navigating&&s.guide);[s endTripWithReason:@"test"];[s pageClosed];
}

// A search on the page can answer after Start. The trip keeps its destination, its route and its place on it, and no other route is searched for.
static void TheTripKeepsItsPlan(void){
    World *w=[World new];w.locator.status=kCLAuthorizationStatusAuthorizedAlways;TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];Page *page=[Page new];[s attachPage:page];[s pageWillAppear:page];
    Plan(s,w,ModeDrive);[s startSimulated:NO mode:ModeDrive];
    void(^at)(void)=^{w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix((Trip[1][0]+Trip[2][0])/2,(Trip[1][1]+Trip[2][1])/2,5,300,10)]];};
    at();MKMapItem *to=s.destination;TIOGuideRoute *guide=s.guide;NSDictionary *before=s.display;assert([before[@"segment"] isEqual:@1]&&w.requests.count==1);
    MKMapItem *other=[[MKMapItem alloc]initWithPlacemark:[[MKPlacemark alloc]initWithCoordinate:CLLocationCoordinate2DMake(Detour[0][0],Detour[0][1])]];
    [s setDestination:other name:@"Pier 39"];[s setDestination:other nameKey:@"nav.dest.pin"];[s planFrom:Start() mode:ModeWalk];
    assert(s.navigating&&s.destination==to&&[s.destinationName isEqual:@"Coit Tower"]&&s.guide==guide&&s.route&&!s.planning&&w.requests.count==1);
    NSUInteger offers=w.offers.count;at();assert(w.offers.count==offers+1&&[s.display[@"turn"] isEqual:before[@"turn"]]&&[s.display[@"segment"] isEqual:@1]&&!s.display[@"roadKey"]);
    // Off the route it still finds its own new one, and after its end the page can plan again.
    for(int i=0;i<3;i++){w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(Detour[0][0],Detour[0][1],5,0,10)]];}assert(s.rerouting&&w.requests.count==2&&w.requests.lastObject.destination==to);[w answer:DetourRoute()];assert(s.guide&&s.guide!=guide);
    [s endTripWithReason:@"test"];[s setDestination:other name:@"Pier 39"];[s planFrom:Start() mode:ModeWalk];assert(s.destination==other&&s.planning&&w.requests.count==3);[s pageClosed];
}

// Up a street, a U-turn, and back on its other side, 12 m away, to a destination half way down.
static void PastTheDestinationToTheUTurn(void){
    const double lat0=37.79,lon0=-122.41,k=111319.49*cos(lat0*M_PI/180);CLLocationCoordinate2D(^at)(double,double)=^(double x,double y){return CLLocationCoordinate2DMake(lat0+y/111319.49,lon0+x/k);};
    CLLocationCoordinate2D line[4]={at(0,0),at(0,600),at(12,600),at(12,300)};FakeStep *up=[FakeStep new],*down=[FakeStep new];FakeRoute *route=[FakeRoute new];
    up.line=[MKPolyline polylineWithCoordinates:line count:2];up.text=@"Make a U-turn";down.line=[MKPolyline polylineWithCoordinates:line+1 count:3];down.text=@"The destination is on your right";route.line=[MKPolyline polylineWithCoordinates:line count:4];route.list=@[up,down];
    World *w=[World new];w.locator.status=kCLAuthorizationStatusAuthorizedAlways;TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];Page *page=[Page new];[s attachPage:page];[s pageWillAppear:page];
    [s setDestination:[[MKMapItem alloc]initWithPlacemark:[[MKPlacemark alloc]initWithCoordinate:line[3]]] name:@"Coit Tower"];[s planFrom:line[0] mode:ModeWalk];[w answer:route];[s startSimulated:NO mode:ModeWalk];
    void(^go)(double,double,double)=^(double x,double y,double course){w.now+=1;CLLocationCoordinate2D c=at(x,y);[s locationManager:w.locator didUpdateLocations:@[Fix(c.latitude,c.longitude,8,course,1.4)]];};
    // The error puts it nearer to the way back, right beside the destination: the U-turn is still to come, and the trip goes on.
    for(int y=0;y<=590;y+=10){go(y<100?0:7,y,0);assert(!s.arrived&&[s.display[@"segment"] isEqual:@0]&&[s.display[@"icon"] isEqual:@(TIOGuideIconUTurn)]);}
    // Fixes that stop there are no arrival either, also with an error so large that the position is shown as it came.
    go(16,300,0);w.now+=46;[s tick];assert(!s.arrived&&[w.offers.lastObject[@"turn"] isEqual:@"No GPS"]);
    // Turned round, it is on the way back, and there the destination is the end.
    go(0,595,0);go(6,600,90);for(int y=590;y>330;y-=10){go(12,y,180);assert(!s.arrived&&[s.display[@"segment"] isEqual:@1]);}
    go(12,310,180);assert(s.arrived);[s endTripWithReason:@"test"];w.active=NO;
    // The same trip up the street with stops, or slowly: a fix that tells no way, or a slow one, doesn't take the way back either.
    __block double error=7;void(^fix)(double,double,double,double)=^(double x,double y,double course,double speed){w.now+=1;CLLocationCoordinate2D c=at(x,y);[s locationManager:w.locator didUpdateLocations:@[Fix(c.latitude,c.longitude,8,course,speed)]];};
    BOOL(^turnAhead)(void)=^BOOL{return !s.arrived&&[s.display[@"segment"] isEqual:@0]&&[s.display[@"icon"] isEqual:@(TIOGuideIconUTurn)];};
    void(^start)(void)=^{[s startSimulated:NO mode:ModeWalk];assert(s.navigating&&!s.arrived);};
    void(^back)(void)=^{fix(0,595,0,1.4);fix(6,600,90,1.4);for(int y=590;y>330;y-=10){fix(12,y,180,1.4);assert(!s.arrived&&[s.display[@"segment"] isEqual:@1]);}fix(12,310,180,1.4);assert(s.arrived);[s endTripWithReason:@"test"];w.active=NO;};
    for(int stop=310;stop<=450;stop+=140){
        start();for(int y=0;y<=590;y+=10){fix(y<100?0:error,y,0,1.4);assert(turnAhead());if(y==stop)for(int i=0;i<3;i++){fix(error,y,-1,0);assert(turnAhead());}}
        back();
    }
    start();for(double y=0;y<=590;y+=.9){fix(y<100?0:error,y,0,.9);assert(turnAhead());}back();
    error=4;start();for(int y=0;y<=590;y+=10){fix(y<100?0:error,y,y%50?0:-1,y%50?1.4:0);assert(turnAhead());}back();
    // Round the turn while the phone gives no course: moving, he is where he is nearest.
    start();for(int y=0;y<=590;y+=10)fix(0,y,0,1.4);
    for(int y=590;y>330;y-=10){fix(12,y,-1,1.4);assert(!s.arrived&&[s.display[@"segment"] isEqual:@1]);}fix(12,310,-1,1.4);assert(s.arrived);[s endTripWithReason:@"test"];w.active=NO;
    // A new trip knows no way of the one before: this one begins on the way back.
    start();fix(12,560,-1,0);assert([s.display[@"segment"] isEqual:@1]);[s endTripWithReason:@"test"];[s pageClosed];
}

// With Precise Location off every position is kilometres wide: a live trip doesn't start and the page says what to turn on. A simulated one needs no position.
static void NeedsPreciseLocation(void){
    World *w=[World new];w.locator.status=kCLAuthorizationStatusAuthorizedAlways;w.locator.rough=YES;TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];Page *page=[Page new];[s attachPage:page];[s pageWillAppear:page];
    NSArray *says=@[TIOText(@"nav.alert.precise.title"),TIOText(@"nav.alert.precise.message")];for(NSString *text in says)assert(![text hasPrefix:@"nav."]);
    Plan(s,w,ModeWalk);NSUInteger told=page.changes;[s startSimulated:NO mode:ModeWalk];assert(!s.navigating&&s.guide&&page.changes>told&&[[s takePendingAlert] isEqual:says]&&![s takePendingAlert]);
    [s startSimulated:YES mode:ModeWalk];assert(s.navigating&&![s takePendingAlert]);[s endTripWithReason:@"test"];
    w.locator.rough=NO;[s startSimulated:NO mode:ModeWalk];assert(s.navigating&&![s takePendingAlert]);[s endTripWithReason:@"test"];
    // Without the permission it is still the permission that is asked for.
    w.locator.rough=YES;w.locator.status=kCLAuthorizationStatusDenied;[s startSimulated:NO mode:ModeWalk];assert(!s.navigating&&[[s takePendingAlert][0] isEqual:TIOText(@"nav.alert.location.title")]);[s pageClosed];
}

int main(void){@autoreleasepool{
    TIOSetGlassesOwnLanguage(TIOLangEnglish); // the page's texts are Chinese here
    Home=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];assert([NSFileManager.defaultManager createDirectoryAtPath:Home withIntermediateDirectories:NO attributes:nil error:nil]);
    Lifecycle=[NSMutableArray new];ReplayPaused=[NSMutableArray new];
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{@"TurboMapKitNearbyRoadsV3":@NO} forName:NSArgumentDomain]; // roads off, nothing written
    World *w=[World new];w.locator.status=kCLAuthorizationStatusAuthorizedAlways;
    TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:[w seams]];Page *page=[Page new];
    Spin(0.1); // CoreLocation may report the authorization once the delegate is set; with no page and no trip it starts nothing
    assert(w.locator.delegate==s);

    // No trip and no page: no tick, no location updates, the screen left alone.
    assert(!s.ticking&&!w.locator.updating&&!w.idle&&!s.navigating);
    // A page opens and closes with no trip: it runs only while on screen, never holds the screen, sends no STOP.
    [s attachPage:page];[s pageWillAppear:page];assert(s.ticking&&w.locator.updating&&page.shows&&!w.idle);
    [s pageClosed];assert(!s.ticking&&!w.locator.updating&&!w.idle&&w.stops==0&&!s.delegate&&[Lifecycle.lastObject isEqual:@"mapkit-panel-closed"]);

    // Plan and start a simulated trip on the page. The route search runs in the service, in the page's mode.
    [s attachPage:page];[s pageWillAppear:page];
    [s locationManager:w.locator didUpdateLocations:@[Fix(Trip[0][0],Trip[0][1],5,0,0)]];assert(page.firstFixes==1&&s.fix);
    Plan(s,w,ModeWalk);assert(w.requests.lastObject.transportType==MKDirectionsTransportTypeWalking&&[page.routes isEqual:@[@NO]]);
    // GuideRoute read the steps' polylines (MapKit keeps them as map points, so coordinates come back to within 1e-9);
    // the zero-length arrival step carries no geometry and is left out.
    NSArray *first=s.guide.points.firstObject;assert(s.guide.steps.count==3&&s.guide.points.count==4&&[s.guide.steps[1].instructions isEqual:@"Turn left onto Battery Street"]);
    assert(fabs([first[0] doubleValue]-Trip[0][0])<1e-9&&fabs([first[1] doubleValue]-Trip[0][1])<1e-9);
    [s startSimulated:YES mode:ModeWalk];
    assert(s.navigating&&s.simulated&&s.mode==ModeWalk&&s.ticking&&w.idle&&[s.note isEqual:TIOText(@"nav.note.keepUnlocked")]); // the page shows the trip: the screen stays on

    // Frames: what reaches the glasses is what the pure helpers give for the same route and positions.
    NSInteger hint=0;NSTimeInterval before,after;
    w.now+=0.3;before=NSDate.date.timeIntervalSince1970;[s tick];after=NSDate.date.timeIntervalSince1970;
    assert(w.starts.count==1&&w.offers.count==0&&page.moves==1&&s.hasSimPosition);
    TIOGuidePose pose=TIOGuideSimulate(s.guide,Elapsed(s),1.4);
    SameFrame(w.starts[0],Expected(s.guide,&hint,pose.lat,pose.lon,pose.heading,1.4,w.now,YES,pose.done,NO,@"Coit Tower"),before,after,0);
    assert([s.display isEqual:w.starts[0]]&&s.simPosition.latitude==pose.lat&&s.simPosition.longitude==pose.lon);
    w.now+=0.1;[s tick];assert(w.offers.count==0); // a new frame every 0.2 s
    w.now+=0.15;before=NSDate.date.timeIntervalSince1970;[s tick];after=NSDate.date.timeIntervalSince1970;assert(w.offers.count==1);
    pose=TIOGuideSimulate(s.guide,Elapsed(s),1.4);
    SameFrame(w.offers[0],Expected(s.guide,&hint,pose.lat,pose.lon,pose.heading,1.4,w.now,YES,pose.done,NO,@"Coit Tower"),before,after,0);
    w.now+=550;before=NSDate.date.timeIntervalSince1970;[s tick];after=NSDate.date.timeIntervalSince1970;assert(w.offers.count==2); // about 770 m along: the second step
    pose=TIOGuideSimulate(s.guide,Elapsed(s),1.4);assert(!pose.done);
    SameFrame(w.offers[1],Expected(s.guide,&hint,pose.lat,pose.lon,pose.heading,1.4,w.now,YES,pose.done,NO,@"Coit Tower"),before,after,0);
    assert([w.offers[1][@"segment"] integerValue]>0);

    // The page closes, then Turbo closes: still navigating, no STOP, the tick still runs, the screen is given back.
    [s pageClosed];assert(s.navigating&&s.ticking&&w.locator.updating&&!w.idle&&w.stops==0);
    [NSNotificationCenter.defaultCenter postNotificationName:@"TIOResearchClosed" object:nil];
    NSUInteger pumps=w.pumps,ticks=page.ticks;Spin(0.35);
    assert(s.navigating&&w.stops==0&&w.pumps>pumps&&page.ticks==ticks); // the timer ticks with no page attached
    // Opening Navigation during the trip shows that trip: nothing is forgotten, and the screen is held again.
    [s attachPage:page];assert(s.navigating&&[s.destinationName isEqual:@"Coit Tower"]&&s.guide&&s.route&&s.hasSimStart&&s.display);
    [s pageWillAppear:page];assert(w.idle&&s.delegate==page);

    // Resign active, background, active: the trip survives and the simulation clock does not jump across the pause.
    double elapsed=Elapsed(s);
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillResignActiveNotification" object:nil];assert([ReplayPaused isEqual:@[@YES]]);
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidEnterBackgroundNotification" object:nil];assert(s.inBackground&&[Lifecycle.lastObject isEqual:@"mapkit-background"]);
    w.now+=600;[s tick];assert(Elapsed(s)==elapsed&&s.navigating);
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];
    assert([ReplayPaused isEqual:(@[@YES,@NO])]&&!s.inBackground&&[Lifecycle.lastObject isEqual:@"mapkit-foreground"]);
    w.now+=0.25;[s tick];assert(fabs(Elapsed(s)-(elapsed+0.25))<1e-9&&s.navigating);

    // End from outside the page: exactly one STOP, idle, nothing left running, the trace's last line says why.
    [s pageClosed];assert(s.navigating&&!w.idle);
    NSDate *wallBefore=NSDate.date;[s endTrip];
    assert(w.stops==1&&!s.navigating&&!s.ticking&&!w.locator.updating&&!w.idle&&[s.note isEqual:TIOText(@"nav.note.ended")]);
    assert([s.endReason isEqual:@"end-button"]&&[s.endedAt timeIntervalSinceDate:wallBefore]>=0&&s.endedAt.timeIntervalSinceNow<=0);
    NSArray<NSDictionary *> *trace=TraceLines(@"mapkit-navigation-trace.jsonl");
    assert([trace.firstObject[@"event"] isEqual:@"start-simulation"]&&[trace.firstObject[@"build"] isEqual:@"MAPKIT-NAV-07"]&&[trace.firstObject[@"backgroundLocationMode"] isEqual:@NO]&&trace.firstObject[@"time"]);
    assert([trace.lastObject[@"event"] isEqual:@"end"]&&[trace.lastObject[@"reason"] isEqual:@"end-button"]&&[trace.lastObject[@"time"] isEqual:@(s.endedAt.timeIntervalSince1970)]);
    NSArray *lifecycle=[TraceEvents(trace) filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != 'tick'"]];
    assert([lifecycle isEqual:(@[@"start-simulation",@"glasses-start",@"inactive",@"background",@"active",@"end"])]&&[TraceEvents(trace) containsObject:@"tick"]);
    assert(Mode(@"mapkit-navigation-trace.jsonl")==0600);
    for(NSDictionary *l in trace)for(NSString *k in l)assert(![k hasPrefix:@"tnr"]&&![k hasPrefix:@"nav"]&&![l[k] isKindOfClass:NSArray.class]&&![l[k] isKindOfClass:NSDictionary.class]); // no coordinates: only plain values
    // A tick line is the size the trace test's bound assumes (under 800 bytes).
    for(NSDictionary *l in trace)assert([NSJSONSerialization dataWithJSONObject:l options:0 error:nil].length<800);
    // A new page after a trip that ended away from it starts empty, as a page always did.
    [s attachPage:page];assert(!s.destination&&!s.guide&&!s.fix&&!s.note&&!s.hasSimStart);

    // Arrival ends the trip by itself, 3 s after the arrival frame, with no page on screen.
    [s pageWillAppear:page];Plan(s,w,ModeWalk);[s startSimulated:YES mode:ModeWalk];
    w.now+=0.3;[s tick];assert(w.starts.count==2);
    [s pageClosed];NSUInteger offers=w.offers.count;
    w.now+=5000;[s tick];
    assert(s.arrived&&s.navigating&&w.offers.count==offers+1&&[w.offers.lastObject[@"icon"] isEqual:@(TIOGuideIconArrive)]&&[w.offers.lastObject[@"meters"] isEqual:@0]);
    NSString *arrived=[NSString stringWithFormat:FormatText(@"nav.note.arrived"),@"Coit Tower"];assert([s.note isEqual:arrived]);
    Pass(2.9);assert(s.navigating&&w.stops==1);
    Pass(0.2);assert(!s.navigating&&w.stops==2&&[s.note isEqual:arrived]&&!s.ticking&&!w.locator.updating&&!w.idle);
    // The trip before is now the previous file, unchanged; this one ends with arrived.
    assert([TraceLines(@"mapkit-navigation-trace-previous.jsonl") isEqual:trace]&&[s.endReason isEqual:@"arrived"]);
    trace=TraceLines(@"mapkit-navigation-trace.jsonl");
    assert([TraceEvents(trace) containsObject:@"arrived"]&&[trace.lastObject[@"event"] isEqual:@"end"]&&[trace.lastObject[@"reason"] isEqual:@"arrived"]);

    // The glasses refuse to start: the phone keeps navigating, and the alert waits for the page instead of showing.
    [s attachPage:page];[s pageWillAppear:page];Plan(s,w,ModeWalk);w.accept=NO;
    [s startSimulated:YES mode:ModeWalk];w.now+=0.3;[s tick];
    assert(w.starts.count==3&&s.navigating&&s.glassesTried);
    assert([[s takePendingAlert] isEqual:(@[TIOText(@"nav.alert.glasses.title"),TIOText(@"nav.alert.glasses.message")])]&&![s takePendingAlert]);
    [s endTrip];assert(w.stops==3&&!s.navigating&&s.ticking); // the page is still on screen
    [s pageClosed];assert(!s.ticking&&!w.locator.updating);
    w.accept=YES;

    // A live trip: fixes drive the frames, rerouting runs in the trip's mode, and losing location access ends it.
    [s attachPage:page];[s pageWillAppear:page];
    [s locationManager:w.locator didUpdateLocations:@[Fix(Trip[0][0],Trip[0][1],5,0,0)]];assert(page.firstFixes==2);
    Plan(s,w,ModeDrive);assert(w.requests.lastObject.transportType==MKDirectionsTransportTypeAutomobile);
    [s startSimulated:NO mode:ModeDrive];
    assert(s.navigating&&!s.simulated&&w.locator.activityType==CLActivityTypeAutomotiveNavigation&&w.locator.desiredAccuracy==kCLLocationAccuracyBestForNavigation&&w.idle);
    hint=0;double lat=Trip[0][0]+.3*(Trip[1][0]-Trip[0][0]),lon=Trip[0][1]+.3*(Trip[1][1]-Trip[0][1]);
    w.now+=1;CLLocation *fix=Fix(lat,lon,5,300,10);before=NSDate.date.timeIntervalSince1970;[s locationManager:w.locator didUpdateLocations:@[fix]];after=NSDate.date.timeIntervalSince1970;
    assert(w.starts.count==4);
    SameFrame(w.starts.lastObject,Expected(s.guide,&hint,lat,lon,300,10,w.now-MAX(0,-fix.timestamp.timeIntervalSinceNow),NO,NO,NO,@"Coit Tower"),before,after,0.5);
    // Weak signal: a poor fix still gives a frame; after 5 s of them a note and no frames; a good fix clears the note.
    offers=w.offers.count;w.now+=1;fix=Fix(lat,lon,60,300,10);before=NSDate.date.timeIntervalSince1970;[s locationManager:w.locator didUpdateLocations:@[fix]];after=NSDate.date.timeIntervalSince1970;
    assert(w.offers.count==offers+1);SameFrame(w.offers.lastObject,Expected(s.guide,&hint,lat,lon,300,10,w.now-MAX(0,-fix.timestamp.timeIntervalSinceNow),NO,NO,NO,@"Coit Tower"),before,after,0.5);
    w.now+=6;[s locationManager:w.locator didUpdateLocations:@[Fix(lat,lon,60,300,10)]];assert(w.offers.count==offers+1&&[s.note isEqual:TIOText(@"nav.note.weak")]);
    w.now+=1;fix=Fix(lat,lon,5,300,10);before=NSDate.date.timeIntervalSince1970;[s locationManager:w.locator didUpdateLocations:@[fix]];after=NSDate.date.timeIntervalSince1970;
    assert(!s.note&&w.offers.count==offers+2);SameFrame(w.offers.lastObject,Expected(s.guide,&hint,lat,lon,300,10,w.now-MAX(0,-fix.timestamp.timeIntervalSinceNow),NO,NO,NO,@"Coit Tower"),before,after,0.5);
    // No position at all (a tunnel). The glasses are told once, after 8 s at this speed, with the next turn kept as words;
    // the map is held, the phone's own last numbers stay, and the next good fix brings guidance back.
    NSDictionary *known=w.offers.lastObject;offers=w.offers.count;w.now+=7;[s tick];assert(w.offers.count==offers&&!s.note);
    w.now+=2;[s tick];NSDictionary *blind=w.offers.lastObject;assert(w.offers.count==offers+1&&[s.note isEqual:TIOText(@"nav.note.weak")]);
    assert([blind[@"turn"] isEqual:@"No GPS"]&&[blind[@"icon"] isEqual:@(TIOGuideIconUnknown)]&&[blind[@"tnrHold"] isEqual:@YES]);
    NSString *still=[NSString stringWithFormat:@"%@ · %@",known[@"turn"],known[@"road"]];assert([known[@"road"] length]&&[blind[@"road"] isEqual:still]&&[s.display isEqual:known]);
    TNScene words;assert(TNVScene(blind,NO,&words)&&words.icon==TN_UNKNOWN); // the glasses take it
    assert(tn_no_gps(words.turn)&&[blind[@"meters"] isEqual:known[@"meters"]]&&TNVScene(known,NO,&words)&&!tn_no_gps(words.turn)); // the last distance goes along, and the glasses know not to show it
    w.now+=60;[s tick];assert(w.offers.count==offers+1);
    fix=Fix(lat,lon,5,300,10);before=NSDate.date.timeIntervalSince1970;[s locationManager:w.locator didUpdateLocations:@[fix]];after=NSDate.date.timeIntervalSince1970;
    assert(!s.note&&w.offers.count==offers+2);SameFrame(w.offers.lastObject,Expected(s.guide,&hint,lat,lon,300,10,w.now-MAX(0,-fix.timestamp.timeIntervalSinceNow),NO,NO,NO,@"Coit Tower"),before,after,0.5);
    // Standing still, where fixes may come seldom, it takes 20 s.
    w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(lat,lon,5,300,0)]];offers=w.offers.count;w.now+=19;[s tick];assert(w.offers.count==offers);
    w.now+=2;[s tick];assert(w.offers.count==offers+1&&[w.offers.lastObject[@"turn"] isEqual:@"No GPS"]);
    w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(lat,lon,5,300,10)]];assert(!s.note&&[w.offers.lastObject[@"turn"] isEqual:known[@"turn"]]);
    // Three fixes well off the route: the third starts a reroute, and its frame says so.
    double far=Detour[0][0];
    for(int i=0;i<3;i++){w.now+=1;fix=Fix(far,Detour[0][1],5,0,10);before=NSDate.date.timeIntervalSince1970;[s locationManager:w.locator didUpdateLocations:@[fix]];after=NSDate.date.timeIntervalSince1970;
        SameFrame(w.offers.lastObject,Expected(s.guide,&hint,far,Detour[0][1],0,10,w.now-MAX(0,-fix.timestamp.timeIntervalSinceNow),NO,NO,i==2,@"Coit Tower"),before,after,0.5);}
    assert(s.rerouting&&[s.note isEqual:TIOText(@"nav.note.offRoute")]&&[w.offers.lastObject[@"turn"] isEqual:@"Rerouting…"]);
    assert(w.requests.lastObject.transportType==MKDirectionsTransportTypeAutomobile&&fabs(w.requests.lastObject.source.placemark.coordinate.latitude-far)<1e-9);
    [w answer:DetourRoute()];
    assert(!s.rerouting&&[s.note isEqual:TIOText(@"nav.note.newRoute")]&&s.guide.steps.count==1&&s.guide.points.count==2&&[page.routes.lastObject isEqual:@YES]&&s.navigating);
    // Off the route with no signal: every search fails. The glasses say Off route and how far, not a turn of a route that is
    // streets away, and the searches go on: every 30 s, and after ten every 2 minutes.
    double offLat=Trip[0][0],offLon=Trip[0][1];NSUInteger asked=w.requests.count;w.now+=31;
    void(^Off)(void)=^{for(int i=0;i<3;i++){w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(offLat,offLon,5,0,10)]];}};
    Off();assert(s.rerouting&&w.requests.count==asked+1);[w answer:nil];assert(!s.rerouting&&[s.note isEqual:TIOText(@"nav.note.rerouteFail")]);
    w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(offLat,offLon,5,0,10)]];NSDictionary *off=w.offers.lastObject;
    long away=TIOGuideRoundMeters(TIOGuideSnap(s.guide,offLat,offLon,0).offRoute);
    assert([off[@"turn"] isEqual:@"Off route"]&&[off[@"icon"] isEqual:@(TIOGuideIconUnknown)]&&[off[@"road"] isEqual:@""]&&away>500&&[off[@"meters"] isEqual:@(away)]);
    assert([s.summary.detail hasPrefix:TIOText(@"nav.turn.offRoute")]);
    w.now+=30;Off();assert(s.rerouting&&w.requests.count==asked+2&&[w.offers.lastObject[@"turn"] isEqual:@"Rerouting…"]);
    for(int i=0;i<12;i++){[w answer:nil];w.now+=121;Off();assert(s.rerouting&&w.requests.count==asked+3+i);}
    // Back on the old route: its turns again, and the note goes.
    [w answer:nil];w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(Detour[0][0],Detour[0][1],5,0,10)]];
    assert(!s.note&&![w.offers.lastObject[@"turn"] isEqual:@"Off route"]&&w.requests.count==asked+14);
    // A poor fix beside the route is the fix's own error, not a wrong turn: 55 m off with 50 m accuracy asks for nothing.
    double beside=Detour[0][0]+55/111319.49;w.now+=200;for(int i=0;i<4;i++){w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(beside,Detour[0][1],50,0,10)]];}
    assert(w.requests.count==asked+14&&!s.rerouting);
    // Location access revoked during the live trip ends it with the existing note.
    w.locator.status=kCLAuthorizationStatusDenied;[s locationManagerDidChangeAuthorization:w.locator];
    assert(!s.navigating&&w.stops==4&&[s.note isEqual:TIOText(@"nav.note.locationOff")]&&!page.shows&&!w.idle);
    assert([s.endReason isEqual:@"location-off"]);trace=TraceLines(@"mapkit-navigation-trace.jsonl");
    assert([trace.firstObject[@"event"] isEqual:@"start-live"]&&[trace.lastObject[@"reason"] isEqual:@"location-off"]);
    NSArray *events=TraceEvents(trace);assert([events indexOfObject:@"reroute"]<[events indexOfObject:@"reroute-found"]&&[events indexOfObject:@"reroute-found"]<events.count-1);
    [s pageClosed];assert(!s.ticking&&!w.locator.updating&&!w.idle);
    // With no page and no trip, location access coming back starts nothing.
    w.locator.status=kCLAuthorizationStatusAuthorizedAlways;NSUInteger starts=w.locator.starts;[s locationManagerDidChangeAuthorization:w.locator];
    assert(!w.locator.updating&&w.locator.starts==starts&&!s.ticking);

    // A glasses session lost mid-trip is not a trip end: the trace logs it with the session's note, and the trip goes on
    // until another screen ends it (-endTripWithReason:), which leaves that caller's word.
    [s attachPage:page];[s pageWillAppear:page];Plan(s,w,ModeWalk);[s startSimulated:YES mode:ModeWalk];[s pageClosed];
    w.now+=0.3;[s tick];assert(w.starts.count==5&&w.active);
    w.active=NO;w.note=@"Navigation protocol timed out";w.now+=0.3;[s tick];assert(s.navigating&&[s.endReason isEqual:@"location-off"]); // still the last trip's
    [s endTripWithReason:@"home-row"];assert(!s.navigating&&[s.endReason isEqual:@"home-row"]&&w.stops==5);
    trace=TraceLines(@"mapkit-navigation-trace.jsonl");NSUInteger lost=[TraceEvents(trace) indexOfObject:@"glasses-lost"];
    assert(lost!=NSNotFound&&[trace[lost][@"glassesNote"] isEqual:@"Navigation protocol timed out"]&&[trace[lost][@"sessionGone"] isEqual:@NO]&&[trace.lastObject[@"reason"] isEqual:@"home-row"]);
    assert([[TraceEvents(trace) filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF == 'end'"]] count]==1);
    // Ending with no trip running records nothing new and does nothing: no STOP reaches a glasses session it does not own.
    NSDate *ended=s.endedAt;w.active=YES;[s endTripWithReason:@"again"];[s endTrip];
    assert([s.endReason isEqual:@"home-row"]&&s.endedAt==ended&&[TraceLines(@"mapkit-navigation-trace.jsonl") isEqual:trace]&&w.stops==5&&w.active);
    w.active=NO;
    // Home's strip End: one STOP however often it is pressed, with its word in the trace; with no trip it sends nothing.
    NSUInteger stops=w.stops;TIONavigationEndOutsidePage(s);TIONavigationEndOutsidePage(nil);assert(w.stops==stops&&[s.endReason isEqual:@"home-row"]);
    [s attachPage:page];[s pageWillAppear:page];Plan(s,w,ModeWalk);[s startSimulated:YES mode:ModeWalk];[s pageClosed];w.now+=0.3;[s tick];assert(s.navigating);
    TIONavigationEndOutsidePage(s);TIONavigationEndOutsidePage(s);
    assert(!s.navigating&&w.stops==stops+1&&[s.endReason isEqual:@"ended-outside-page"]&&[TraceLines(@"mapkit-navigation-trace.jsonl").lastObject[@"reason"] isEqual:@"ended-outside-page"]);
    w.active=NO;

    // A live trip that stops short of its end. Parked 100 m away, the last 25 m never come: two minutes of standing there is the arrival.
    [s attachPage:page];[s pageWillAppear:page];[s locationManager:w.locator didUpdateLocations:@[Fix(Trip[0][0],Trip[0][1],5,0,0)]];
    Plan(s,w,ModeDrive);[s startSimulated:NO mode:ModeDrive];
    double leg=TIOGuideDistance(Trip[2][0],Trip[2][1],Trip[3][0],Trip[3][1]),at=1-100/leg;
    #define SHORT_LAT (Trip[2][0]+at*(Trip[3][0]-Trip[2][0]))
    #define SHORT_LON (Trip[2][1]+at*(Trip[3][1]-Trip[2][1]))
    w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,8,0,9)]];
    for(int i=0;i<11;i++){w.now+=10;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,8,0,0)]];assert(!s.arrived);}
    w.now+=10;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,8,0,0)]];
    assert(s.arrived&&[w.offers.lastObject[@"icon"] isEqual:@(TIOGuideIconArrive)]&&[w.offers.lastObject[@"meters"] isEqual:@0]&&[s.note isEqual:arrived]);[s endTripWithReason:@"test"];w.active=NO;
    // On foot 100 m away is still on the way, however long the wait.
    Plan(s,w,ModeWalk);[s startSimulated:NO mode:ModeWalk];for(int i=0;i<30;i++){w.now+=10;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,8,0,0)]];}assert(!s.arrived&&!s.rerouting);
    // 40 m away the fixes stop, inside the building: No GPS first, then the arrival.
    at=1-40/leg;w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,8,0,1.2)]];
    w.now+=21;[s tick];assert(!s.arrived&&[w.offers.lastObject[@"turn"] isEqual:@"No GPS"]);w.now+=20;[s tick];assert(!s.arrived);
    w.now+=5;[s tick];assert(s.arrived&&[w.offers.lastObject[@"turn"] isEqual:@"Arrive"]&&[w.offers.lastObject[@"road"] isEqual:@"Coit Tower"]&&[w.offers.lastObject[@"tnrHold"] isEqual:@YES]);
    [s endTripWithReason:@"test"];w.active=NO;
    // Standing across the road from the end with the whole way still to drive (a jam, a level crossing): not the arrival, however long.
    [s planFrom:CLLocationCoordinate2DMake(Loop[0][0],Loop[0][1]) mode:ModeDrive];[w answer:LoopRoute()];[s startSimulated:NO mode:ModeDrive];assert(s.navigating);
    assert(TIOGuideDistance(Loop[0][0],Loop[0][1],Loop[3][0],Loop[3][1])<150);
    for(int i=0;i<30;i++){w.now+=10;[s locationManager:w.locator didUpdateLocations:@[Fix(Loop[0][0],Loop[0][1],8,90,0)]];}
    assert(!s.arrived&&!s.rerouting&&[w.offers.lastObject[@"remainingMeters"] doubleValue]>1500);
    // The same spot near the end of the way back is the end.
    for(int i=0;i<14;i++){w.now+=10;[s locationManager:w.locator didUpdateLocations:@[Fix(Loop[3][0],Loop[3][1]+0.0011,8,270,0)]];}assert(s.arrived);
    [s endTripWithReason:@"test"];w.active=NO;
    // The car park beside the end, 60 m off the route: a search for a new route starts, then the garage takes the GPS.
    at=1-40/leg;void(^CarPark)(void)=^{
        Plan(s,w,ModeDrive);[s startSimulated:NO mode:ModeDrive];w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,8,0,3)]];
        for(int i=0;i<3;i++){w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(Trip[3][0]+60/111319.49,Trip[3][1],8,0,3)]];}assert(s.rerouting&&!s.arrived);};
    // No signal either, so the search fails: the arrival all the same.
    CarPark();[w answer:nil];assert(!s.rerouting);w.now+=44;[s tick];assert(!s.arrived&&[w.offers.lastObject[@"turn"] isEqual:@"No GPS"]);
    w.now+=2;[s tick];assert(s.arrived&&[w.offers.lastObject[@"turn"] isEqual:@"Arrive"]);[s endTripWithReason:@"test"];w.active=NO;
    // The search finds a new route, 540 m round the block: that counts, not the nothing that was left of the old one.
    CarPark();[w answer:AroundRoute()];w.now+=60;[s tick];assert(!s.arrived);[s endTripWithReason:@"test"];w.active=NO;
    // Off the route with no new one, 110 m from the end but with 1.9 km to go: lost, not there.
    [s planFrom:CLLocationCoordinate2DMake(Loop[0][0],Loop[0][1]) mode:ModeDrive];[w answer:LoopRoute()];[s startSimulated:NO mode:ModeDrive];
    for(int i=0;i<3;i++){w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(Loop[0][0],Loop[0][1]-0.00052,8,90,3)]];}
    assert(s.rerouting);[w answer:nil];w.now+=60;[s tick];assert(!s.arrived);[s endTripWithReason:@"test"];w.active=NO;
    // A jam between tall buildings, 140 m before the end. Poor fixes go on coming, so 45 s are not enough; it takes the two minutes of standing.
    at=1-140/leg;Plan(s,w,ModeDrive);[s startSimulated:NO mode:ModeDrive];w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,8,0,9)]];
    for(int i=0;i<23;i++){w.now+=5;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,90,0,0)]];[s tick];assert(!s.arrived);}
    for(int i=0;i<2;i++){w.now+=5;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,90,0,0)]];[s tick];}assert(s.arrived);[s endTripWithReason:@"test"];w.active=NO;
    // The same, but the poor fixes move on past the end: the trip goes on, also when they stop.
    Plan(s,w,ModeDrive);[s startSimulated:NO mode:ModeDrive];w.now+=1;[s locationManager:w.locator didUpdateLocations:@[Fix(SHORT_LAT,SHORT_LON,8,0,9)]];
    for(int i=0;i<40;i++){w.now+=5;[s locationManager:w.locator didUpdateLocations:@[Fix(Trip[3][0]+0.01,Trip[3][1],90,0,9)]];[s tick];}
    w.now+=60;[s tick];assert(!s.arrived);[s endTripWithReason:@"test"];w.active=NO;[s pageClosed];
    #undef SHORT_LAT
    #undef SHORT_LON

    // A missed close: the page goes away without -pageClosed. The service holds it weakly, and the next tick (or the
    // page's -dealloc, through -checkPage) closes it, so the tick and location updates do not run on for ever.
    @autoreleasepool{Page *gone=[Page new];[s attachPage:gone];[s pageWillAppear:gone];assert(s.ticking&&w.locator.updating);}
    assert(!s.delegate&&s.ticking);[s tick];assert(!s.ticking&&!w.locator.updating&&!w.idle&&[Lifecycle.lastObject isEqual:@"mapkit-panel-closed"]);
    @autoreleasepool{Page *gone=[Page new];[s attachPage:gone];[s pageWillAppear:gone];}
    [s checkPage];assert(!s.ticking&&!w.locator.updating);
    // During a trip a vanished page gives the screen back and the trip runs on; a page that is still there is left alone.
    [s attachPage:page];[s pageWillAppear:page];Plan(s,w,ModeWalk);[s startSimulated:YES mode:ModeWalk];[s checkPage];assert(s.delegate==page&&w.idle);
    @autoreleasepool{Page *gone=[Page new];[s attachPage:gone];[s pageWillAppear:gone];assert(w.idle);}
    w.now+=0.3;[s tick];assert(s.navigating&&s.ticking&&!w.idle&&!s.delegate);

    // A trip that ends in the background: the return to the front clears inBackground, so the page refreshes again.
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillResignActiveNotification" object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidEnterBackgroundNotification" object:nil];assert(s.inBackground);
    [s endTripWithReason:@"home-row"];assert(!s.navigating&&s.inBackground);
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];assert(!s.inBackground);

    // The note names what holds the glasses as its own page does: Live captions, or the Developer subtitle navigation test.
    assert(!TIONavigationCaptionsBusy(@{@"phase":@"idle",@"liveCaption":@YES}));
    for(NSString *phase in @[@"starting",@"ready",@"stopping",@"uncertain"]){
        assert([TIONavigationCaptionsBusy(@{@"phase":phase,@"navigation":@YES,@"liveCaption":@YES}) isEqual:TIOText(@"nav.busy.captions")]);
        assert([TIONavigationCaptionsBusy(@{@"phase":phase,@"navigation":@YES,@"liveCaption":@NO}) isEqual:TIOText(@"nav.busy.subtitleHUD")]);
    }
    assert([TIONavigationCaptionsBusy(nil) isEqual:TIOText(@"nav.busy.subtitleHUD")]); // no status: still waits, as before
    assert([TIOTextForLanguage(@"nav.busy.captions",@"en") hasPrefix:@"Live captions"]&&[TIOTextForLanguage(@"nav.busy.captions",@"zh") hasPrefix:@"实时字幕"]);
    assert([TIOTextForLanguage(@"nav.busy.subtitleHUD",@"en") hasPrefix:TIOTextForLanguage(@"hub.row.subtitleHUD",@"en")]&&[TIOTextForLanguage(@"nav.busy.subtitleHUD",@"zh") hasPrefix:TIOTextForLanguage(@"hub.row.subtitleHUD",@"zh")]);

    InTheGlassesLanguage();ANewDestinationWaits();TheTripKeepsItsPlan();PastTheDestinationToTheUTurn();NeedsPreciseLocation();
    assert([NSFileManager.defaultManager removeItemAtPath:Home error:nil]);
    puts("PASS navigation service: trips outlive the page and Turbo, end only by End, another caller, arrival or lost location, each with its reason in the service and the trace; frames unchanged; with no position the glasses say No GPS once and guidance returns with the next fix; standing near the end, or no position there, is the arrival; nothing runs when idle, also after a page vanished without closing; End with no trip does nothing; Home's End sends one STOP; the return to the front clears the background flag; the busy note names Live captions or the subtitle navigation test");
}return 0;}
