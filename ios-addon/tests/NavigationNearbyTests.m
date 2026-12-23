#define main NavigationServiceMain
#include "NavigationServiceTests.m"
#undef main
#import "RoadMap.h"
#import "RoadTiles.h"
#import "NavigationTrace.h"
#include "nav_runtime.h"
#include "near_roads.h"
#import <objc/runtime.h>
// The map without a route through TIONavigationService: its switch and the question that turns it on, who may start it, what each state says, when it ends,
// a trip taking its place, and the list of the glasses' questions. The world, the locator and the page are those of NavigationServiceTests.m; the tile store is a stand-in and answers nothing.
@interface TIORoadMap(Test)
- (void)installFeatures:(NSArray *)features bbox:(NSArray *)bbox;
@end
// Records what CoreLocation would refuse in a process without the background mode.
@interface NearLocator:FakeLocator
@property BOOL behind;
@end
@implementation NearLocator
- (void)setAllowsBackgroundLocationUpdates:(BOOL)on{self.behind=on;}
@end
static NSMutableArray<NSURL *> *Stores;static NSUInteger Fetches;
static id StandIn(id self,SEL _cmd,NSURL *dir){
    [Stores addObject:dir];NSURL *here=[[NSURL fileURLWithPath:Home] URLByAppendingPathComponent:dir.lastPathComponent isDirectory:YES];
    return [[TIORoadTileStore alloc]initWithDirectory:here fetch:^(NSURL *url,void(^done)(NSData *)){Fetches++;done(nil);}];
}
static NSArray *Caches(id self,SEL _cmd,NSSearchPathDirectory d,NSSearchPathDomainMask m){return @[[[NSURL fileURLWithPath:Home] URLByAppendingPathComponent:@"Caches" isDirectory:YES]];}
static NSMutableDictionary *Glasses;   // what the session reports
static NSMutableArray<NSString *> *Asked;static void(^Yes)(void);static BOOL Compass,Background;static NSUInteger Musics;static BOOL Music;
// The list of the glasses' questions, a file of its own for each service, and the reason a refused START gives. Every look at the list reads the file: it
// holds what the service has, three keys in each entry and nothing about a place.
static TIOMapRequests *List;static NSString *ListPath,*Refusal;static NSMutableSet<NSString *> *Reached;
static NSArray<NSString *> *Listed(void){
    NSData *data=[NSData dataWithContentsOfFile:ListPath];if(!data){assert(!List.recent.count);return @[];}
    NSString *text=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];for(NSString *place in @[@"37.7",@"122.4",@"Main",@"Oak",@"Elm"])assert(![text containsString:place]);
    NSArray<NSDictionary *> *stored=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];for(NSDictionary *e in stored)assert(e.count==3&&e[@"time"]&&e[@"app"]&&e[@"why"]);
    stored=stored.reverseObjectEnumerator.allObjects;assert([stored isEqual:List.recent]);NSArray *whys=[stored valueForKey:@"why"];[Reached addObjectsFromArray:whys];return whys;
}
static BOOL Lists(NSString *whys){return [[Listed() componentsJoinedByString:@" "] isEqual:whys];} // the newest first
static TIONavigationSeams *Seams(World *w){
    TIONavigationSeams *s=[w seams];BOOL(^start)(NSDictionary *)=s.glassesStart;void(^stop)(void)=s.glassesStop;
    s.glassesStart=^BOOL(NSDictionary *f){BOOL ok=start(f);Glasses=[@{@"active":@(ok),@"busy":@NO,@"failed":@NO,@"snapshots":@1} mutableCopy];return ok;};
    s.glassesStop=^{stop();Glasses[@"active"]=@NO;Glasses[@"pageUp"]=@NO;};s.glassesStatus=^NSDictionary *{return [Glasses copy]?:@{};};
    s.glassesCanStart=^BOOL{return YES;};s.backgroundLocation=^BOOL{return Background;};s.compass=^(BOOL on){Compass=on;};s.musicOpen=^BOOL{return Music;};s.closeMusic=^{Musics++;Music=NO;};
    s.confirm=^(NSString *title,NSString *message,NSString *action,void(^yes)(void)){[Asked addObject:title];assert(message.length&&action.length);Yes=yes;};
    if(List)(void)Listed();static int lists;ListPath=[Home stringByAppendingPathComponent:[NSString stringWithFormat:@"requests-%d.json",++lists]];s.requests=List=[[TIOMapRequests alloc]initWithPath:ListPath];Refusal=nil;s.glassesRefusal=^NSString *{return Refusal;};return s;
}
static void Close(BOOL allow){void(^yes)(void)=Yes;Yes=nil;if(allow)yes();} // the sheet goes, as TIOConfirm's does: nothing holds the yes any more
static const double Lat=37.78,Lon=-122.41;
static CLLocationCoordinate2D At(double x,double y){return CLLocationCoordinate2DMake(Lat+y/111319.49,Lon+x/(111319.49*cos(Lat*M_PI/180)));}
static CLLocation *Walk(double x,double y,double accuracy,double course,double speed,double age){
    return [[CLLocation alloc]initWithCoordinate:At(x,y) altitude:0 horizontalAccuracy:accuracy verticalAccuracy:-1 course:course courseAccuracy:course<0?-1:5 speed:speed speedAccuracy:.1 timestamp:[NSDate dateWithTimeIntervalSinceNow:-age]];
}
static NSDictionary *Street(NSString *name,double x,double y,double xx,double yy){
    CLLocationCoordinate2D a=At(x,y),b=At(xx,yy);return @{@"properties":@{@"kind":@"road",@"highway":@"residential",@"name":name},@"geometry":@{@"type":@"LineString",@"coordinates":@[@[@(a.longitude),@(a.latitude)],@[@(b.longitude),@(b.latitude)]]}};
}
static NSArray *Town(void){return @[Street(@"Main",-690,0,690,0),Street(@"Oak",82,-300,82,300),Street(@"Elm",170,-300,170,300)];}
static void Streets(TIONavigationService *s,NSArray *features){CLLocationCoordinate2D a=At(-700,-700),b=At(700,700);[[s valueForKey:@"roadMap"] setValue:nil forKey:@"_regions"];[[s valueForKey:@"roadMap"] setValue:@NO forKey:@"_partial"];[[s valueForKey:@"roadMap"] installFeatures:features bbox:@[@(a.latitude),@(a.longitude),@(b.latitude),@(b.longitude)]];}
static void See(TIONavigationService *s,World *w,CLLocation *l){w.now+=1;[s locationManager:w.locator didUpdateLocations:@[l]];}
static NSDictionary *Last(World *w){return w.offers.lastObject;}
static NSString *Say(NSString *key,NSString *a,NSString *b){return [NSString stringWithFormat:FormatText(key),a,b];}
static void PageUp(TIONavigationService *s,BOOL up){Glasses[@"pageUp"]=@(up);[s tick];}

static void Front(void){[NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];}
static World *Fresh(BOOL allowed,BOOL roads,TIONavigationService *__strong *s){
    NSUserDefaults *u=NSUserDefaults.standardUserDefaults;[u setBool:allowed forKey:@"TurboMapKitNearbyAreaV1"];[u setBool:roads forKey:@"TurboMapKitNearbyRoadsV3"];Glasses=nil;[Asked removeAllObjects];[Stores removeAllObjects];
    World *w=[World new];w.locator=[NearLocator new];w.locator.status=kCLAuthorizationStatusAuthorizedAlways;*s=[[TIONavigationService alloc]initWithSeams:Seams(w)];return w;
}
// A frame that says the switch is off, and nothing about where the phone is.
static BOOL SaysOff(NSDictionary *f){return [f[@"phase"] isEqual:@"nearby"]&&[f[@"road"] isEqual:TIOText(@"nav.near.shut")]&&[f[@"turn"] isEqual:TIOText(@"nav.near.shutHow")]&&!f[@"tnrLocation"]&&!f[@"tnrScene"]&&!f[@"tnrPose"]&&![f[@"nearbyWays"] intValue]&&![f[@"nearbyLost"] boolValue];}
static BOOL Unlocated(World *w){return !w.locator.updating&&!((NearLocator *)w.locator).behind&&!w.locator.requests&&!Compass&&!Stores.count;}
static NSURL *AreaTile(void){ // a saved tile of the area
    NSURL *area=[[NSURL fileURLWithPath:Home] URLByAppendingPathComponent:@"Caches/TurboIOPrivateAddon/RoadArea" isDirectory:YES],*tile=[area URLByAppendingPathComponent:@"14-1-1.tile"];
    assert([NSFileManager.defaultManager createDirectoryAtURL:area withIntermediateDirectories:YES attributes:nil error:nil]&&[@"x" writeToURL:tile atomically:YES encoding:NSUTF8StringEncoding error:nil]);return tile;
}
static BOOL Saved(NSURL *tile){return [NSFileManager.defaultManager fileExistsAtPath:tile.path];}
static void Wait(TIONavigationService *s,World *w){for(int i=0;i<30;i++){w.now+=.3;[s tick];}} // a trip gives its streets five seconds before its START

// The glasses ask with the app in front and a good position comes: the START is out.
static World *Out(TIONavigationService *__strong *s){World *w=Fresh(YES,NO,s);[*s glassesAsked];Streets(*s,Town());See(*s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==1&&Lists(@"no-answer"));return w;}
static void Requests(void){
    TIONavigationService *s;World *w;
    // The app isn't in front: that is the reason until it comes there, and for good after a minute. In time the same entry goes on; it still says where the app was.
    w=Fresh(YES,NO,&s);w.app=@"background";[s glassesAsked];assert(Lists(@"background")&&List.why);w.now+=61;w.app=@"active";Front();assert(Lists(@"background")&&!List.why);
    w=Fresh(YES,NO,&s);w.app=@"background";[s glassesAsked];w.now+=59;w.app=@"active";Front();assert(Lists(@"no-position"));Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));PageUp(s,YES);assert(Lists(@"shown")&&!List.why&&[List.recent[0][@"app"] isEqual:@"background"]);
    // Asked again meanwhile: the first keeps its reason, the second goes on.
    w=Fresh(YES,NO,&s);w.app=@"inactive";[s glassesAsked];w.now+=5;[s glassesAsked];w.app=@"active";Front();assert(Lists(@"no-position background")&&[List.recent[1][@"app"] isEqual:@"inactive"]);
    w=Fresh(YES,NO,&s);[s glassesAsked];w.now+=3;[s glassesAsked];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));PageUp(s,YES);assert(w.starts.count==1&&Lists(@"shown no-position"));
    // In front when they asked, behind when the position came, in an app that may not locate there.
    w=Fresh(YES,NO,&s);Background=NO;[s glassesAsked];Streets(s,Town());w.app=@"background";See(s,w,Walk(0,5,5,90,1.4,0));assert(!w.starts.count&&Lists(@"background")&&[List.recent[0][@"app"] isEqual:@"active"]);Background=YES;
    // What the button starts is no question of the glasses, and doesn't go on with an old one.
    w=Fresh(YES,NO,&s);[s showNearby];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));PageUp(s,YES);[s endNearby];assert(w.starts.count==1&&Lists(@""));
    w.app=@"background";[s glassesAsked];w.now+=61;w.app=@"active";[s showNearby];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));PageUp(s,YES);assert(w.starts.count==2&&Lists(@"background"));

    // The switch is off: that is the result, though the words that say so are on their way, held, refused or on the glasses. A second press on the way adds nothing.
    w=Fresh(NO,NO,&s);[s glassesAsked];assert(w.starts.count==1&&Lists(@"switched-off")&&!List.why);w.now+=1;[s glassesAsked];PageUp(s,YES);assert(Lists(@"switched-off"));
    PageUp(s,NO);w.now+=5;[s glassesAsked];assert(w.starts.count==2&&Lists(@"switched-off switched-off"));PageUp(s,YES);
    // Turned on over the words, the map that takes their place was asked for on the phone. A press while its START is out is a question again.
    [s setAreaAllowed:YES];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==3&&Lists(@"switched-off switched-off"));w.now+=1;[s glassesAsked];w.now+=1;[s glassesAsked];
    assert(w.starts.count==3&&Lists(@"no-answer switched-off switched-off"));PageUp(s,YES);assert(Lists(@"shown switched-off switched-off"));
    w=Fresh(NO,NO,&s);w.app=@"background";[s glassesAsked];assert(Lists(@"switched-off"));w.app=@"active";Front();PageUp(s,YES);assert(w.starts.count==1&&Lists(@"switched-off")&&[List.recent[0][@"app"] isEqual:@"background"]);
    w=Fresh(NO,NO,&s);w.locator.status=kCLAuthorizationStatusNotDetermined;Music=YES;[s glassesAsked];w.now+=1;[s tick];assert(!w.starts.count&&Lists(@"switched-off"));for(int i=0;i<3;i++){w.now+=1;[s tick];}
    Glasses[@"active"]=@NO;Glasses[@"failed"]=@YES;Glasses[@"refused"]=@(TN_BUSY);[s tick];assert(w.starts.count==1&&!s.nearby&&Lists(@"switched-off"));

    // Location: iOS asks; allowed, the position is next; not allowed, the glasses say so, and that stays.
    for(int i=0;i<2;i++){w=Fresh(YES,NO,&s);w.locator.status=kCLAuthorizationStatusNotDetermined;[s glassesAsked];for(int t=0;t<70;t++){w.now+=1;[s tick];}assert(Lists(@"location-question"));
        w.locator.status=i?kCLAuthorizationStatusDenied:kCLAuthorizationStatusAuthorizedAlways;[s locationManagerDidChangeAuthorization:w.locator];assert(Lists(i?@"location-off":@"no-position"));}
    w=Fresh(YES,NO,&s);w.locator.status=kCLAuthorizationStatusDenied;[s glassesAsked];assert(w.starts.count==1);PageUp(s,YES);assert(Lists(@"location-off")&&!List.why);
    // Positions: none, only rough ones, and a good one, which a rough one after it doesn't take back.
    for(int i=0;i<2;i++){w=Fresh(YES,NO,&s);[s glassesAsked];for(int t=0;t<62;t++){w.now+=1;if(i)[s locationManager:w.locator didUpdateLocations:@[Walk(0,5,80,-1,0,0)]];[s tick];}assert(!s.nearby&&!w.starts.count&&Lists(i?@"rough-position":@"no-position")&&!List.why);}
    w=Fresh(YES,NO,&s);[s glassesAsked];See(s,w,Walk(0,5,80,-1,0,0));assert(Lists(@"rough-position"));See(s,w,Walk(0,5,5,90,1.4,0));assert(!w.starts.count&&Lists(@"before-send"));See(s,w,Walk(0,5,80,-1,0,0));assert(Lists(@"before-send"));
    // The page on the phone had located already.
    w=Fresh(YES,NO,&s);[s locationManager:w.locator didUpdateLocations:@[Walk(0,5,80,-1,0,0)]];[s glassesAsked];assert(Lists(@"rough-position"));

    // Held on the phone. The music page that doesn't close: asked once to, waited for, and then the refusal says it.
    w=Fresh(YES,NO,&s);Music=YES;Musics=0;s.seams.closeMusic=^{Musics++;};[s glassesAsked];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));assert(Lists(@"music-page")&&List.why);
    w.accept=NO;Refusal=@"music-page";for(int i=0;i<7;i++)See(s,w,Walk(0,5,5,90,1.4,0));assert(Musics==1&&w.starts.count==1&&Lists(@"music-page")&&!List.why);Music=NO;
    w=Fresh(YES,NO,&s);s.seams.captionsStatus=^NSDictionary *{return @{@"phase":@"live"};};[s glassesAsked];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));assert(!w.starts.count&&Lists(@"captions")&&!List.why);
    w=Fresh(YES,NO,&s);Glasses=[@{@"active":@NO,@"busy":@YES} mutableCopy];[s glassesAsked];Streets(s,Town());for(int i=0;i<62;i++){See(s,w,Walk(0,5,5,90,1.4,0));[s tick];}assert(!s.nearby&&!w.starts.count&&Lists(@"session-busy")&&!List.why);
    // Refused there: the reason is what the phone says of it.
    for(NSString *why in @[@"gate",@"no-glasses",@"music-page",@"session-busy",@"firmware-update",@"display-busy",@"phone-refused",@""]){
        w=Fresh(YES,NO,&s);w.accept=NO;Refusal=why;if(!why.length)s.seams.glassesRefusal=nil;[s glassesAsked];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==1&&Lists(why.length?why:@"phone-refused")&&!List.why);}

    // The START is out. What came back, or why nothing did.
    NSArray *answers=@[@"glasses-older",@"glasses-unpaired",@"glasses-busy",@"glasses-ended",@"glasses-page",@"glasses-ended"];
    for(unsigned i=0;i<answers.count;i++){w=Out(&s);[Glasses addEntriesFromDictionary:@{@"active":@NO,@"failed":@YES,@"refused":@(i+1),@"stopped":@"link-lost"}];[s tick];assert(Lists(answers[i])&&!List.why);}
    w=Out(&s);[Glasses addEntriesFromDictionary:@{@"active":@NO,@"failed":@YES,@"sessionGone":@YES}];[s tick];assert(Lists(@"glasses-ended"));
    for(NSString *why in @[@"file-failed",@"file-stuck",@"link-lost",@"no-answer",@""]){w=Out(&s);[Glasses addEntriesFromDictionary:@{@"active":@NO,@"failed":@YES,@"stopped":why}];[s tick];assert(Lists(why.length?why:@"phone-refused")&&!List.why);}
    w=Out(&s);Glasses[@"snapshots"]=@0;w.now+=5;[s tick];assert(Lists(@"no-answer"));Glasses[@"snapshots"]=@1;[s tick];assert(Lists(@"page-dark"));PageUp(s,YES);assert(Lists(@"shown")&&!List.why);
    // A second press on the way is the same question. One after the map was lost is a new one.
    w=Out(&s);w.now+=9;[s glassesAsked];assert(Lists(@"no-answer"));PageUp(s,YES);Glasses[@"failed"]=@YES;Glasses[@"active"]=@NO;[s tick];assert(Lists(@"shown"));[s glassesAsked];assert(w.starts.count==2&&Lists(@"no-answer shown"));

    // Ended before it was up: by End, by the switch, by a trip, or by the map's 30 minutes. During a trip the glasses get the trip.
    w=Fresh(YES,NO,&s);[s glassesAsked];[s endNearby];assert(Lists(@"ended-here")&&!List.why);w=Out(&s);[s setAreaAllowed:NO];assert(Lists(@"ended-here")&&!List.why);
    w=Out(&s);Plan(s,w,ModeWalk);[s startSimulated:YES mode:ModeWalk];assert(Lists(@"route")&&!List.why);Wait(s,w);NSUInteger starts=w.starts.count;[s glassesAsked];Wait(s,w);assert(w.starts.count==starts+1&&Lists(@"route route")&&!List.why);[s endTrip];
    w=Out(&s);PageUp(s,YES);PageUp(s,NO);w.now+=1799;[s tick];[s glassesAsked];assert(s.nearby&&Lists(@"no-answer shown"));w.now+=2;[s tick];assert(!s.nearby&&Lists(@"time-over shown")&&!List.why);
    // The 30 minutes are the reason only of a request made in their last one. An older one keeps its own: the glasses' page never opened, or iOS still asks for location.
    w=Out(&s);[s tick];assert(Lists(@"page-dark"));w.now+=1801;[s tick];assert(!s.nearby&&Lists(@"page-dark")&&!List.why);
    w=Fresh(YES,NO,&s);w.locator.status=kCLAuthorizationStatusNotDetermined;[s glassesAsked];w.now+=1799;[s tick];assert(s.nearby&&List.why);w.now+=2;[s tick];assert(!s.nearby&&Lists(@"location-question")&&!List.why);
    // The words that location is off end after 15 seconds without their page, and leave the reason too.
    w=Fresh(YES,NO,&s);w.locator.status=kCLAuthorizationStatusDenied;Glasses=[@{@"active":@NO,@"busy":@YES} mutableCopy];[s glassesAsked];for(int i=0;i<16;i++){assert(s.nearby&&Lists(@"session-busy"));w.now+=1;[s tick];}assert(!s.nearby&&!w.starts.count&&Lists(@"session-busy")&&!List.why);
    // Asked again after the page closed, and held for longer than a minute: that request is over, while the map waits for the next press.
    w=Out(&s);PageUp(s,YES);PageUp(s,NO);w.now+=20;Glasses[@"busy"]=@YES;[s glassesAsked];for(int i=0;i<59;i++)See(s,w,Walk(0,5,5,90,1.4,0));assert(List.why&&Lists(@"session-busy shown"));
    for(int i=0;i<11;i++)See(s,w,Walk(0,5,5,90,1.4,0));assert(s.nearby&&w.starts.count==1&&!List.why&&Lists(@"session-busy shown"));
    // Every reason was seen here but the one that never comes this far.
    [Reached addObject:@"other-glasses"];assert([Reached isEqual:[NSSet setWithArray:TIOMapRequestReasons()]]);
}

// A street with a name in each language.
static NSDictionary *Named(NSString *en,NSString *zh,double x,double y,double xx,double yy){
    NSMutableDictionary *f=[Street(@"?",x,y,xx,yy) mutableCopy],*p=[f[@"properties"] mutableCopy];p[@"name:en"]=en;p[@"name:zh"]=zh;f[@"properties"]=p;return f;
}
// What the glasses show is in their language, the streets' names too. What the page says is in its own: here always the other one.
static void MapInTheGlassesLanguage(void){
    NSDictionary *main=Named(@"Main",@"中山路",-690,0,690,0),*oak=Named(@"Oak",@"橡树街",82,-300,82,300),*elm=Named(@"Elm",@"榆树街",170,-300,170,300);
    for(int zh=0;zh<2;zh++){
        NSString *(^in)(NSString *,NSString *)=^(NSString *e,NSString *z){return zh?z:e;};NSString *page=zh?TIOLangEnglish:TIOLangChinese;
        TIOSetUILanguageOverride(page);TIOSetGlassesOwnLanguage(zh?TIOLangChinese:TIOLangEnglish);TIONavigationService *s;World *w=Fresh(NO,NO,&s);
        [s glassesAsked];NSDictionary *f=w.starts.lastObject;assert([f[@"road"] isEqual:in(@"Map without a route is off on the phone",@"无路线时的地图已关闭")]&&[f[@"turn"] isEqual:in(@"Turn it on in Cuckoo, Navigation",@"请在手机咕咕的导航页面开启")]);
        w=Fresh(YES,NO,&s);w.locator.status=kCLAuthorizationStatusDenied;[s glassesAsked];assert([w.starts.lastObject[@"turn"] isEqual:in(@"Location is off for RayNeo AI",@"RayNeo AI 的定位已关闭")]);
        w=Fresh(YES,NO,&s);[s glassesAsked];See(s,w,Walk(0,5,5,90,1.4,0));w.now+=2;[s tick];assert([w.starts.lastObject[@"turn"] isEqual:in(@"No map here yet",@"此处还没有地图")]);PageUp(s,YES);
        Streets(s,@[main,oak,elm]);See(s,w,Walk(0,5,5,90,1.4,0));f=Last(w);assert([f[@"turn"] isEqual:in(@"Oak",@"橡树街")]&&[f[@"tnrPassing"] isEqual:in(@"Main",@"中山路")]&&[f[@"road"] isEqual:in(@"then Elm · 170 m",@"然后 榆树街 · 170 米")]);
        // Set anew while the map runs: the next frame has the other language.
        TIOSetGlassesOwnLanguage(page);w.now+=1;[s tick];f=Last(w);assert([f[@"turn"] isEqual:in(@"橡树街",@"Oak")]&&[f[@"road"] isEqual:in(@"然后 榆树街 · 170 米",@"then Elm · 170 m")]);TIOSetGlassesOwnLanguage(zh?TIOLangChinese:TIOLangEnglish);
        See(s,w,Walk(-200,-150,5,90,1.4,0));assert([Last(w)[@"turn"] isEqual:in(@"No street near",@"附近没有街道")]);
        Streets(s,@[Named(@"Main",@"中山路",-400,0,90,0)]);for(int i=0;i<3;i++)See(s,w,Walk(i?10:5,5,5,90,1.4,0));assert([Last(w)[@"turn"] isEqual:in(@"Street ends · 80 m",@"道路尽头 · 80 米")]);
        w.now+=65;[s setValue:@0 forKey:@"compassAt"];See(s,w,Walk(0,5,5,-1,0,0));f=Last(w);assert([f[@"turn"] isEqual:in(@"Main",@"中山路")]&&[f[@"road"] isEqual:in(@"Walk a few steps for the direction",@"走几步即可判断方向")]);
        w.now+=21;[s tick];NSString *old=Last(w)[@"turn"];assert(zh?[old hasSuffix:@" 的位置"]:[old hasPrefix:@"Position from "]);
        Glasses[@"failed"]=@YES;Glasses[@"active"]=Glasses[@"pageUp"]=@NO;[s tick];assert([s.note isEqual:TIOTextForLanguage(@"nav.near.lost",page)]);[s endNearby];
    }
    TIOSetUILanguageOverride(@"auto");TIOSetGlassesOwnLanguage(nil);
}

int main(void){@autoreleasepool{
    Home=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];assert([NSFileManager.defaultManager createDirectoryAtPath:Home withIntermediateDirectories:NO attributes:nil error:nil]);
    Lifecycle=[NSMutableArray new];ReplayPaused=[NSMutableArray new];Stores=[NSMutableArray new];Asked=[NSMutableArray new];Reached=[NSMutableSet new];
    method_setImplementation(class_getInstanceMethod(TIORoadMap.class,NSSelectorFromString(@"storeAt:")),(IMP)StandIn);
    method_setImplementation(class_getInstanceMethod(NSFileManager.class,@selector(URLsForDirectory:inDomains:)),(IMP)Caches);
    NSUserDefaults *u=NSUserDefaults.standardUserDefaults;NSString *domain=NSProcessInfo.processInfo.processName;[u removePersistentDomainForName:domain];
    World *w=[World new];w.locator=[NearLocator new];w.locator.status=kCLAuthorizationStatusAuthorizedAlways;TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:Seams(w)];Page *page=[Page new];Spin(.1);

    // Off at first. The button asks; without a yes nothing is asked for and nothing starts.
    [s attachPage:page];[s pageWillAppear:page];[s showNearby];assert(Asked.count==1&&!s.nearby&&!s.areaAllowed&&!Stores.count&&!w.starts.count);
    Close(YES);assert(s.nearby&&s.areaAllowed&&w.locator.updating&&Compass);
    // With no position there is nothing to say. The first one goes out with its streets, or after two seconds without them.
    w.now+=30;[s tick];assert(!w.starts.count);See(s,w,Walk(0,5,5,90,1.4,0));assert(!w.starts.count);Spin(.3);assert(Fetches&&Stores.count==1&&[Stores[0].lastPathComponent isEqual:@"RoadArea"]);
    w.now+=2;[s tick];assert(w.starts.count==1&&[w.starts[0][@"phase"] isEqual:@"nearby"]&&[w.starts[0][@"turn"] isEqual:TIOText(@"nav.near.noMap")]&&!w.starts[0][@"resume"]&&![w.starts[0][@"nearbyAnswer"] boolValue]);
    Streets(s,Town());PageUp(s,YES);See(s,w,Walk(0,5,5,90,1.4,0));NSDictionary *f=Last(w);
    assert([f[@"meters"] isEqual:@80]&&[f[@"nearbyWays"] intValue]==0x1011&&![f[@"nearbyLost"] boolValue]&&[f[@"turn"] isEqual:@"Oak"]&&[f[@"tnrPassing"] isEqual:@"Main"]&&[f[@"road"] isEqual:Say(@"nav.near.then",@"Elm",TIONavMeters(170))]&&f[@"tnrScene"]&&f[@"tnrPose"]);
    TNScene scene;assert(TNVScene(f,NO,&scene)&&scene.nearby&&scene.distance_m==80);
    See(s,w,Walk(81.5,5,5,90,1.4,0));assert([Last(w)[@"meters"] isEqual:@0]&&[Last(w)[@"turn"] isEqual:@"Oak"]); // at the corner: no number
    See(s,w,Walk(200,5,5,90,1.4,0));f=Last(w);assert([f[@"nearbyWays"] isEqual:@1]&&![f[@"turn"] length]&&![f[@"road"] length]&&[f[@"tnrPassing"] isEqual:@"Main"]); // nothing within 400 m: the way goes on
    // Standing: the last way holds for a minute, then the ring and what to do.
    See(s,w,Walk(0,5,5,90,1.4,0));w.now+=50;See(s,w,Walk(0,5,5,-1,0,0));assert([Last(w)[@"turn"] isEqual:@"Oak"]);
    w.now+=15;[s setValue:@0 forKey:@"compassAt"];See(s,w,Walk(0,5,5,-1,0,0));f=Last(w);assert([f[@"nearbyLost"] boolValue]&&[f[@"turn"] isEqual:@"Main"]&&[f[@"road"] isEqual:TIOText(@"nav.near.walk")]&&![f[@"meters"] intValue]&&![f[@"tnrPassing"] length]);
    // The phone in the hand has a compass; it says the way between two fixes, and not for longer than five seconds.
    [s setValue:@270 forKey:@"compass"];[s setValue:@10 forKey:@"compassError"];[s setValue:@(w.now) forKey:@"compassAt"];w.now+=1;[s tick];assert(![Last(w)[@"nearbyLost"] boolValue]&&[Last(w)[@"nearbyWays"] intValue]);
    // No position: after 10 s its time, with the glasses' map held; after a minute the words only.
    See(s,w,Walk(0,5,5,90,1.4,0));NSDateFormatter *clock=[NSDateFormatter new];clock.dateFormat=@"HH:mm";clock.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];NSString *old=Say(@"nav.near.old",[clock stringFromDate:((CLLocation *)[s valueForKey:@"nearFix"]).timestamp],nil);
    w.now+=5;[s tick];assert([Last(w)[@"turn"] isEqual:@"Oak"]&&[Last(w)[@"tnrHold"] boolValue]);See(s,w,Walk(0,5,80,90,1.4,0));assert([Last(w)[@"turn"] isEqual:@"Oak"]);w.now+=5;[s tick];
    f=Last(w);assert([f[@"turn"] isEqual:old]&&[f[@"tnrHold"] boolValue]&&!f[@"tnrScene"]&&![f[@"meters"] intValue]);w.now+=50;[s tick];assert([Last(w)[@"turn"] isEqual:old]&&!Last(w)[@"tnrHold"]);
    See(s,w,Walk(0,5,5,90,1.4,0));assert([Last(w)[@"turn"] isEqual:@"Oak"]);
    See(s,w,Walk(-200,-150,5,90,1.4,0));assert([Last(w)[@"turn"] isEqual:TIOText(@"nav.near.none")]&&[Last(w)[@"nearbyLost"] boolValue]);
    Streets(s,@[Street(@"Main",-400,0,90,0)]);See(s,w,Walk(5,5,5,90,1.4,0));See(s,w,Walk(10,5,5,90,1.4,0));See(s,w,Walk(10,5,5,90,1.4,0));assert([Last(w)[@"turn"] isEqual:Say(@"nav.near.ends",TIONavMeters(80),nil)]&&![Last(w)[@"nearbyWays"] intValue]);

    // The page closes on the phone and the app goes away: it goes on, without the compass, and its streets stay. Home shows no trip.
    Streets(s,Town());[s pageClosed];assert(s.nearby&&s.ticking&&w.locator.updating&&!s.summary.running);See(s,w,Walk(0,5,5,90,1.4,0));assert([Last(w)[@"turn"] isEqual:@"Oak"]);
    w.app=@"background";[NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillResignActiveNotification" object:nil];assert(!Compass);
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidEnterBackgroundNotification" object:nil];assert(s.inBackground);
    // Its page on the glasses closes: 30 minutes later it ends, with location; opened again in between they start anew.
    PageUp(s,NO);w.now+=1700;[s tick];assert(s.nearby);PageUp(s,YES);PageUp(s,NO);w.now+=1799;[s tick];assert(s.nearby&&!w.stops);w.now+=2;[s tick];
    assert(!s.nearby&&w.stops==1&&!w.locator.updating&&!s.ticking&&!s.display&&w.starts.count==1);
    // And never comes back by itself.
    w.app=@"active";[NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];[NSNotificationCenter.defaultCenter postNotificationName:@"TIOProtocolDeviceDidChange" object:nil];[s tick];assert(!s.nearby&&w.starts.count==1);

    Background=YES; // the app may locate with the phone in a pocket
    // The glasses ask: at once with the app in front, else when it comes there within a minute. One START for each question, marked as its answer; the yes stays.
    [s glassesAsked];assert(s.nearby&&Asked.count==1&&Compass&&((NearLocator *)w.locator).behind);Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==2&&[w.starts[1][@"nearbyAnswer"] boolValue]&&[w.starts[1][@"turn"] isEqual:@"Oak"]);
    [s glassesAsked];See(s,w,Walk(1,5,5,90,1.4,0));assert(w.starts.count==2&&w.stops==1);PageUp(s,YES);w.now+=1;[s tick];assert(![Last(w)[@"nearbyAnswer"] boolValue]); // pressed twice while the answer is on its way; then it is theirs
    // The session is lost with the phone in a pocket. Nothing starts it again but the next press on the tile.
    w.app=@"background";Glasses[@"failed"]=@YES;Glasses[@"active"]=@NO;[s tick];for(int i=0;i<40;i++){See(s,w,Walk(i,5,5,90,1.4,0));[s tick];}assert(s.nearby&&w.starts.count==2);
    [s glassesAsked];assert(w.starts.count==3&&[w.starts[2][@"nearbyAnswer"] boolValue]);PageUp(s,YES);
    // End stops everything at once.
    [s endNearby];assert(!s.nearby&&w.stops==2&&!w.locator.updating&&!Compass&&!((NearLocator *)w.locator).behind);
    [s glassesAsked];assert(!s.nearby);w.now+=59;w.app=@"active";[NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];assert(s.nearby);[s endNearby];
    w.app=@"background";[s glassesAsked];w.now+=61;w.app=@"active";[NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];assert(!s.nearby);

    // Refused at the start, it is over. Older glasses get the words for it, others the usual ones; only for the button, not for a press on the glasses.
    [s attachPage:page];[s pageWillAppear:page];
    for(int i=0;i<3;i++){[s takePendingAlert];if(i<2)[s showNearby];else [s glassesAsked];Streets(s,Town());NSUInteger n=w.starts.count;See(s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==n+1);
        Glasses[@"active"]=@NO;Glasses[@"failed"]=@YES;Glasses[@"refused"]=@(i?TN_BUSY:TN_BAD_PACKET);[s tick];NSArray *alert=[s takePendingAlert];assert(!s.nearby);
        assert(i==2?!alert:[alert[0] isEqual:TIOText(i?@"nav.alert.glasses.title":@"kit.unavailable.firmware")]);}
    // The music page closes first, as for a trip.
    Music=YES;[s showNearby];Streets(s,Town());NSUInteger starts=w.starts.count;See(s,w,Walk(0,5,5,90,1.4,0));assert(Musics==1&&w.starts.count==starts);See(s,w,Walk(0,5,5,90,1.4,0));See(s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==starts+1);

    // A trip while its page is up: the same session, no second START and no STOP, and the trip's streets in their own folder.
    [u setBool:YES forKey:@"TurboMapKitNearbyRoadsV3"];PageUp(s,YES);NSUInteger stops=w.stops;[Stores removeAllObjects];NSNumber *(^wanted)(void)=^NSNumber *{return s.roadCoverage[@"tiles"][@"wanted"];};NSNumber *before=wanted();Plan(s,w,ModeWalk);assert(s.nearby&&!Stores.count&&before.intValue&&[wanted() isEqual:before]);
    [s startSimulated:YES mode:ModeWalk];assert(s.navigating&&!s.nearby&&Stores.count==1&&[Stores[0].lastPathComponent isEqual:@"RoadTiles"]&&!Compass);
    w.now+=.3;[s tick];assert(w.starts.count==starts+1&&w.stops==stops&&[Last(w)[@"phase"] isEqual:@"navigating"]&&!Last(w)[@"tnrHold"]);
    Glasses[@"snapshots"]=@5;w.now+=1;[s tick];assert(w.starts.count==starts+1&&w.stops==stops);
    // Once the glasses showed the trip there, a reconnect goes on with it (NavigationReconnectTests.m has the other STARTs).
    w.now+=1;[s tick];assert([s reconnect]);stops=w.stops;Wait(s,w);assert(w.starts.count==starts+2&&[w.starts.lastObject[@"resume"] isEqual:@YES]);[s endTrip];assert(w.stops==stops+1);
    // The wearer had closed it a moment before: the trip's first answer says so, and it opens a page of its own.
    [s showNearby];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));starts=w.starts.count;PageUp(s,YES);[s startSimulated:YES mode:ModeWalk];w.now+=.3;[s tick];Glasses[@"snapshots"]=@5;Glasses[@"pageUp"]=@NO;stops=w.stops;
    w.now+=1;[s tick];assert(w.stops==stops+1);Wait(s,w);assert(w.starts.count==starts+1&&[w.starts.lastObject[@"phase"] isEqual:@"navigating"]&&!w.starts.lastObject[@"resume"]&&s.navigating);[s endTrip]; // a new trip: no resume, or the glasses would keep the page closed
    // Its page is known to be closed: the session ends first, and the trip starts as always.
    [s showNearby];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));starts=w.starts.count;stops=w.stops;PageUp(s,NO);[s startSimulated:YES mode:ModeWalk];assert(w.stops==stops+1);Wait(s,w);assert(w.starts.count==starts+1&&[w.starts.lastObject[@"phase"] isEqual:@"navigating"]);
    // During a trip the button does nothing, and a question from the glasses brings the trip back to them.
    [s showNearby];assert(!s.nearby);starts=w.starts.count;[s glassesAsked];assert(!s.nearby);Wait(s,w);assert(w.starts.count==starts+1&&[w.starts.lastObject[@"phase"] isEqual:@"navigating"]);[s endTrip];assert(!s.nearby);

    // Location off: the page says it in the phone's alert; the glasses that asked get the words, and it ends when their page has closed.
    [s pageClosed];w.locator.status=kCLAuthorizationStatusDenied;[s takePendingAlert];[s showNearby];assert(!s.nearby&&[[s takePendingAlert][0] isEqual:TIOText(@"nav.alert.location.title")]);
    starts=w.starts.count;[s glassesAsked];assert(w.starts.count==starts+1&&[w.starts.lastObject[@"turn"] isEqual:TIOText(@"nav.near.off")]&&!w.locator.updating);PageUp(s,YES);w.now+=100;[s tick];assert(s.nearby);PageUp(s,NO);w.now+=16;[s tick];assert(!s.nearby);
    w.locator.status=kCLAuthorizationStatusAuthorizedAlways;[s locationManagerDidChangeAuthorization:w.locator];
    // Nearby roads is a setting for trips: the running map, its switch and the area's map stay. The switch off ends it and deletes the area's map; the button asks again.
    [s attachPage:page];[s pageWillAppear:page];[s showNearby];assert(s.nearby&&Asked.count==1);NSURL *tile=AreaTile();
    [s setRoadsAllowed:NO];assert(!s.roadsAllowed&&s.nearby&&s.areaAllowed&&s.roadsEnabled&&Saved(tile));[s setRoadsAllowed:YES];assert(s.nearby&&s.roadsEnabled);[s setRoadsAllowed:NO];
    stops=w.stops;[s setAreaAllowed:NO];assert(!s.nearby&&!s.areaAllowed&&!s.roadsEnabled&&w.stops==stops+1&&!Saved(tile));[s showNearby];assert(Asked.count==2);Close(NO);assert(!s.nearby&&!s.areaAllowed);[s pageClosed];
    assert(!s.ticking&&!w.locator.updating);

    // Switch off and the glasses ask: they get the words that say so. The phone asks nothing, doesn't locate, and has no street map; also when iOS allows
    // location then, the app comes back to the front or a position arrives.
    w=Fresh(NO,NO,&s);[s glassesAsked];assert(s.nearby&&!Asked.count&&w.starts.count==1&&SaysOff(w.starts[0])&&[w.starts[0][@"nearbyAnswer"] boolValue]&&Unlocated(w)&&!s.roadsEnabled);
    [s locationManagerDidChangeAuthorization:w.locator];Front();See(s,w,Walk(0,5,5,90,1.4,0));assert(!w.offers.count);w.now+=1;[s tick];assert(w.starts.count==1&&SaysOff(Last(w))&&Unlocated(w));
    // The page on the phone locates for its own map; closed while the words are up, it stops. The words end 15 seconds after their page closed.
    [s attachPage:page];[s pageWillAppear:page];assert(w.locator.updating);PageUp(s,YES);for(int i=0;i<62;i++){w.now+=1;[s tick];}[s pageClosed];assert(s.nearby&&s.ticking&&Unlocated(w)&&!s.note);
    PageUp(s,NO);w.now+=14;[s tick];assert(s.nearby);w.now+=2;[s tick];assert(!s.nearby&&w.stops==1&&!s.ticking&&w.starts.count==1);
    // Location not decided yet: iOS isn't asked, and the words are still an answer after the music page has closed.
    w=Fresh(NO,NO,&s);w.locator.status=kCLAuthorizationStatusNotDetermined;Music=YES;[s glassesAsked];assert(!w.starts.count);for(int i=0;i<3;i++){w.now+=1;[s tick];}assert(w.starts.count==1&&SaysOff(w.starts[0])&&[w.starts[0][@"nearbyAnswer"] boolValue]&&Unlocated(w));[s endNearby];
    // A session still ending on the glasses: the words wait for it, and the phone's page says nothing about a position.
    w=Fresh(NO,NO,&s);Glasses=[@{@"active":@NO,@"busy":@YES} mutableCopy];[s glassesAsked];for(int i=0;i<8;i++){w.now+=1;[s tick];}assert(s.nearby&&!w.starts.count&&!s.note);Glasses=nil;w.now+=1;[s tick];assert(w.starts.count==1&&SaysOff(w.starts[0]));[s endNearby];
    // The app isn't in front: the words wait a minute for it.
    for(int i=0;i<2;i++){w=Fresh(NO,NO,&s);w.app=@"background";[s glassesAsked];assert(!s.nearby&&!w.starts.count);w.now+=i?61:59;w.app=@"active";Front();assert(s.nearby==!i&&w.starts.count==(i?0:1)&&(i||SaysOff(w.starts[0])));[s endNearby];}

    // The switch asks each time, one question at a time. A yes only turns it on, and the page is told: nothing starts, locates or asks for tiles.
    w=Fresh(NO,NO,&s);[s attachPage:page];[s askForArea];[s askForArea];[s showNearby];assert(Asked.count==1);Close(NO);assert(!s.areaAllowed);[s askForArea];assert(Asked.count==2);NSUInteger told=page.changes;Close(YES);assert(page.changes==told+1&&s.areaAllowed&&!s.nearby&&!s.ticking&&!w.starts.count&&!w.stops&&Unlocated(w));
    [s setAreaAllowed:NO];assert(!s.areaAllowed&&Asked.count==2);[s askForArea];assert(Asked.count==3);Close(NO);
    // Turned on while the glasses show the words, also after more than a minute: the map takes their place, as from the button.
    [s glassesAsked];PageUp(s,YES);[s askForArea];for(int i=0;i<62;i++){w.now+=1;[s tick];}assert(w.starts.count==1&&!w.stops);Close(YES);assert(s.nearby&&w.stops==1&&w.locator.updating&&Compass);
    Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));f=w.starts.lastObject;assert(w.starts.count==2&&[f[@"turn"] isEqual:@"Oak"]&&![f[@"nearbyAnswer"] boolValue]);
    // Turned off while the map runs: over at once. The next press on the glasses gets the words, with no question.
    PageUp(s,YES);[s setAreaAllowed:NO];assert(!s.nearby&&w.stops==2&&!w.locator.updating&&!((NearLocator *)w.locator).behind&&!Compass&&!s.ticking);[s setAreaAllowed:NO];assert(w.stops==2);
    [s glassesAsked];assert(w.starts.count==3&&SaysOff(w.starts[2])&&Asked.count==4&&!w.locator.updating);
    // Turned on over the words with no position to be had: after a minute it is over, like any start of the map.
    PageUp(s,YES);[s setValue:nil forKey:@"fix"];[s setAreaAllowed:YES];assert(s.nearby&&w.locator.updating);for(int i=0;i<62;i++){w.now+=1;[s tick];}assert(!s.nearby&&[s.note isEqual:TIOText(@"nav.near.noFix")]&&w.starts.count==3&&!w.locator.updating);
    // Turned on with location off: the glasses then say that.
    [s setAreaAllowed:NO];w.locator.status=kCLAuthorizationStatusDenied;[s glassesAsked];assert(SaysOff(w.starts.lastObject));PageUp(s,YES);[s setAreaAllowed:YES];assert(s.areaAllowed&&w.starts.count==5&&[w.starts[4][@"turn"] isEqual:TIOText(@"nav.near.off")]&&![w.starts[4][@"road"] length]);[s endNearby];
    // Turned on when the words are no longer on the glasses, or never came there: nothing starts, though the phone's session for them still runs.
    for(int i=0;i<2;i++){w=Fresh(NO,NO,&s);w.accept=!i;[s glassesAsked];assert(w.starts.count==1);if(!i){PageUp(s,YES);PageUp(s,NO);}for(int t=0;t<5;t++){w.now+=1;[s tick];}assert(s.nearby);
        [s setAreaAllowed:YES];assert(s.areaAllowed&&!s.nearby&&!s.ticking&&w.starts.count==1&&Unlocated(w));}
    // Turned off during a trip: the trip goes on in its session, and only the area's map goes.
    w=Fresh(YES,NO,&s);Plan(s,w,ModeWalk);[s startSimulated:YES mode:ModeWalk];Wait(s,w);assert(w.starts.count==1);tile=AreaTile();stops=w.stops;NSUInteger offers=w.offers.count;
    [s setAreaAllowed:NO];Wait(s,w);assert(s.navigating&&!s.areaAllowed&&!Saved(tile)&&w.stops==stops&&w.starts.count==1&&w.offers.count>offers&&[Last(w)[@"phase"] isEqual:@"navigating"]);[s endTrip];

    // Precise Location off: the button says so, with its switch off too, before any question. Before iOS has asked for location at all it starts as always.
    for(int i=0;i<2;i++){w=Fresh(!i,NO,&s);w.locator.rough=YES;[s showNearby];assert(!s.nearby&&!Asked.count&&Unlocated(w)&&[[s takePendingAlert] isEqual:(@[TIOText(@"nav.alert.precise.title"),TIOText(@"nav.alert.precise.message")])]);}
    w=Fresh(YES,NO,&s);w.locator.rough=YES;w.locator.status=kCLAuthorizationStatusNotDetermined;[s showNearby];assert(s.nearby&&w.locator.requests&&![s takePendingAlert]);[s endNearby];
    // The button's yes came after more than a minute: switched on, and it starts as always. After a No only a new press asks.
    w=Fresh(NO,NO,&s);[s showNearby];Close(NO);w.now+=5;Front();assert(Asked.count==1&&!s.nearby);[s showNearby];assert(Asked.count==2);w.now+=62;Close(YES);assert(s.areaAllowed&&s.nearby);
    Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==1&&![w.starts[0][@"nearbyAnswer"] boolValue]);[s endNearby];
    // The system's question for location doesn't use up the minute.
    w=Fresh(YES,NO,&s);w.locator.status=kCLAuthorizationStatusNotDetermined;[s glassesAsked];for(int i=0;i<100;i++){w.now+=1;[s tick];}assert(s.nearby);
    w.locator.status=kCLAuthorizationStatusAuthorizedAlways;[s locationManagerDidChangeAuthorization:w.locator];Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==1);[s endNearby];

    // No good position: a word after five seconds, and after a minute it is over, with a word, so that nothing lights up later. The same for the glasses' question.
    for(int i=0;i<2;i++){w=Fresh(YES,NO,&s);[s attachPage:page];[s pageWillAppear:page];if(i)[s glassesAsked];else [s showNearby];assert(!s.note);
        for(int t=0;t<58;t++){See(s,w,Walk(0,5,80,-1,0,0));[s tick];}assert(s.nearby&&[s.note isEqual:TIOText(@"nav.near.wait")]);[s attachPage:page];assert([s.note isEqual:TIOText(@"nav.near.wait")]);
        for(int t=0;t<4;t++){See(s,w,Walk(0,5,80,-1,0,0));[s tick];}assert(!s.nearby&&[s.note isEqual:TIOText(@"nav.near.noFix")]&&![s takePendingAlert]);See(s,w,Walk(0,5,5,90,1.4,0));w.now+=3;[s tick];assert(!w.starts.count);[s pageClosed];assert(!w.locator.updating);}
    // A position in time: the word goes with the start.
    w=Fresh(YES,NO,&s);[s showNearby];w.now+=10;[s tick];assert(s.note);Streets(s,Town());See(s,w,Walk(0,5,5,90,1.4,0));assert(w.starts.count==1&&!s.note);
    // Standing still, iOS may leave out fixes: the words stay for 20 seconds.
    PageUp(s,YES);See(s,w,Walk(0,5,5,-1,0,0));w.now+=19;[s tick];assert([Last(w)[@"turn"] isEqual:@"Oak"]);w.now+=2;[s tick];assert(![Last(w)[@"turn"] isEqual:@"Oak"]&&![Last(w)[@"nearbyWays"] intValue]);
    // Lost on the glasses while the map runs: the page says how to bring it back, also one opened later. A press there does, and the word goes.
    See(s,w,Walk(0,5,5,90,1.4,0));Glasses[@"failed"]=@YES;Glasses[@"active"]=Glasses[@"pageUp"]=@NO;[s tick];assert(s.nearby&&[s.note isEqual:TIOText(@"nav.near.lost")]&&w.starts.count==1);
    [s attachPage:page];assert([s.note isEqual:TIOText(@"nav.near.lost")]);[s glassesAsked];assert(w.starts.count==2&&!s.note);
    // A name too wide for the glasses, also for the line under the number, is shortened.
    Streets(s,@[Street(@"Main",-690,0,690,0),Street(@"Saint Bartholomew Monastery Avenue North",82,-300,82,300)]);for(int i=0;i<3;i++)See(s,w,Walk(i,5,5,90,1.4,0));assert([Last(w)[@"turn"] hasPrefix:@"Saint"]&&[Last(w)[@"turn"] hasSuffix:@"…"]);[s endNearby];
    // The same for the own street when the way is not known: it has the whole width left of the map.
    w=Fresh(YES,NO,&s);[s showNearby];Streets(s,@[Street(@"Saint Bartholomew Monastery Avenue North",-690,0,690,0)]);See(s,w,Walk(0,5,5,-1,0,0));
    f=w.starts.lastObject;assert(w.starts.count==1&&[f[@"nearbyLost"] boolValue]&&[f[@"turn"] hasPrefix:@"Saint"]&&[f[@"turn"] hasSuffix:@"…"]&&[f[@"road"] isEqual:TIOText(@"nav.near.walk")]);[s endNearby];

    // A route planned while the map runs: its streets are saved when the map ends, in the trip's folder, and the trip finds them.
    w=Fresh(YES,YES,&s);[s attachPage:page];[s pageWillAppear:page];[s showNearby];Plan(s,w,ModeWalk);assert(!Stores.count);[s endNearby];
    assert(Stores.count==1&&[Stores[0].lastPathComponent isEqual:@"RoadTiles"]&&[s.roadCoverage[@"tiles"][@"wanted"] intValue]);[s pageClosed];
    // The end of a trip deletes its streets. The same plan started once more saves them again; with nearby roads off none are asked for.
    for(int i=0;i<2;i++){w=Fresh(NO,YES,&s);[s attachPage:page];[s pageWillAppear:page];Plan(s,w,ModeWalk);TIONavigationService *trip=s;int(^streets)(void)=^int{return [trip.roadCoverage[@"tiles"][@"wanted"] intValue];};int along=streets();assert(along);
        [s startSimulated:!i mode:ModeWalk];assert(streets()==along);[s endTrip];assert(s.guide&&!streets());if(i)[s setRoadsAllowed:NO];
        [s startSimulated:!i mode:ModeWalk];assert(s.navigating&&streets()==(i?0:along)&&Stores.count==1&&[Stores[0].lastPathComponent isEqual:@"RoadTiles"]);[s endTrip];[s pageClosed];}
    // The line of the street after the next: a long name is shortened, and the metres stay.
    w=Fresh(YES,NO,&s);[s showNearby];Streets(s,@[Street(@"Main",-690,0,690,0),Street(@"Kowloon Park Drive West",82,-300,82,300),Street(@"Saint Bartholomew Monastery Avenue North",170,-300,170,300)]);for(int i=0;i<3;i++)See(s,w,Walk(0,5,5,90,1.4,0));
    NSString *far=Last(w)[@"road"],*met=Last(w)[@"turn"];assert([far containsString:@"Saint Bartholomew"]&&[far containsString:@"…"]&&[far hasSuffix:TIONavMeters(170)]&&[met hasPrefix:@"Kowloon"]&&![met containsString:@"…"]);[s endNearby];
    // Heading test has the compass alone: no location and no permission question. The map without a route takes it over and gives it back to nobody.
    w=Fresh(YES,NO,&s);void(^look)(double,double)=^(double d,double e){(void)d;(void)e;};[s watchCompass:look];assert(Compass&&!w.locator.updating&&!w.locator.requests&&!s.nearby&&!w.starts.count);[s watchCompass:nil];assert(Unlocated(w));
    [s watchCompass:look];[s showNearby];assert(s.nearby&&Compass);[s watchCompass:nil];assert(Compass);[s endNearby];assert(!Compass);
    // Control Center, a banner: the compass is off, the watcher is told so, and it comes back with the app. Without a watcher it stays off.
    __block int looks=0;__block double sure=0;[s watchCompass:^(double d,double e){(void)d;looks++;sure=e;}];assert(Compass&&!looks);
    [NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillResignActiveNotification" object:nil];assert(!Compass&&looks==1&&sure<0);Front();assert(Compass&&looks==1&&!s.nearby&&!w.locator.updating);
    [s watchCompass:nil];[NSNotificationCenter.defaultCenter postNotificationName:@"UIApplicationWillResignActiveNotification" object:nil];Front();assert(!Compass&&looks==1&&Unlocated(w));
    Requests();MapInTheGlassesLanguage();
    // The words, in both languages, whole within what a scene carries.
    NSDictionary *words=@{@"nav.near.walk":@[@"Walk a few steps for the direction",@"走几步即可判断方向"],@"nav.near.none":@[@"No street near",@"附近没有街道"],@"nav.near.noMap":@[@"No map here yet",@"此处还没有地图"],@"nav.near.off":@[@"Location is off for RayNeo AI",@"RayNeo AI 的定位已关闭"],
        @"nav.near.shut":@[@"Map without a route is off on the phone",@"无路线时的地图已关闭"],@"nav.near.shutHow":@[@"Turn it on in Cuckoo, Navigation",@"请在手机咕咕的导航页面开启"],
        @"nav.near.then":@[@"then Elm · 140 m",@"然后 Elm · 140 m"],@"nav.near.ends":@[@"Street ends · Elm",@"道路尽头 · Elm"],@"nav.near.old":@[@"Position from Elm",@"Elm 的位置"]};
    for(NSString *key in words)for(int i=0;i<2;i++){NSString *format=TIOTextForLanguage(key,i?TIOLangChinese:TIOLangEnglish),*said=[NSString stringWithFormat:format,@"Elm",@"140 m"];assert([said isEqual:words[key][i]]);
        NSDictionary *one=@{@"phase":@"nearby",@"meters":@0,@"nearbyWays":@0,@"turn":said,@"road":said};TNScene t;assert(TNVScene(one,NO,&t)&&!strcmp(t.turn,said.UTF8String)&&!strcmp(t.road,said.UTF8String));}
    [u removePersistentDomainForName:domain];[NSFileManager.defaultManager removeItemAtPath:Home error:nil];
    puts("PASS the map without a route: off until its switch or the button asked and got a yes, started by the button or the glasses only, words while it is off, each state's words, 30 minutes after its page closed, End, older glasses, a trip in the same session or its own, location off; each question of the glasses listed with how far it got, and no position");
}return 0;}
