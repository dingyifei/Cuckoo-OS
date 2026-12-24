// The Navigation page's destination search (MapKitNavigationUI.m) with the real UIKit (Mac Catalyst) over the real navigation service. The
// searches, the routes, the position, the glasses and the question before a drive are stand-ins. What it pins: an ordinary search sets the
// destination and plans; the answer of an older search changes nothing after a newer search, a pin, Start or Apple Maps, also while the
// question before a drive is open and whether MapKit lets a cancelled search answer or not; with no position to start from a new choice shows no
// route until there is one; and the field names the destination that the trip goes to.
#import <UIKit/UIKit.h>
#import <MapKit/MapKit.h>
#import <CoreLocation/CoreLocation.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)
// A search that answers when the test says so. A cancelled one can still answer, or (CancelAnswers) answers with an error at once.
@interface Finder:NSObject
@property(copy) MKLocalSearchCompletionHandler done;
- (instancetype)initWithRequest:(MKLocalSearchRequest *)request;
@end
static NSMutableArray<Finder *> *Finders;static BOOL CancelAnswers;
@implementation Finder
- (instancetype)initWithRequest:(MKLocalSearchRequest *)request{(void)request;return [super init];}
- (void)startWithCompletionHandler:(MKLocalSearchCompletionHandler)done{self.done=done;[Finders addObject:self];}
- (void)cancel{if(CancelAnswers&&self.done){MKLocalSearchCompletionHandler done=self.done;self.done=nil;done(nil,[NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil]);}}
@end
#define MKLocalSearch Finder
#include "../MapKitNavigationUI.m"
#undef MKLocalSearch
#import "ProtocolContext.h"
#import "MusicPlayer.h"
#import "DisplayPhoneUI.h"
#import "TIOScreenHold.h"

// ---- What the page links to
static void(^Yes)(void);
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){(void)from;(void)title;(void)message;(void)action;(void)destructive;Yes=[confirmed copy];}
void TIOAskGlasses(UIViewController *page){(void)page;}
void TNVLifecycle(NSString *event){(void)event;}
void TNVReplayPaused(BOOL paused){(void)paused;}
BOOL TNVAlways(void){return NO;}
void TNVSetAlways(BOOL on){(void)on;}
NSNotificationName const TIOProtocolLinkDidChangeNotification=@"link",TIOProtocolDeviceDidChangeNotification=@"device";
// Only the app's own seams reach these, and the test has its own.
BOOL TDPPhoneNavigationStart(NSDictionary *frame){(void)frame;abort();}
void TDPPhoneNavigationOffer(NSDictionary *frame){(void)frame;abort();}
void TDPPhoneNavigationPump(void){abort();}
void TDPPhoneNavigationStop(void){abort();}
BOOL TDPPhoneNavigationCanStart(void){abort();}
NSString *TDPPhoneNavigationRefusal(void){abort();}
NSDictionary *TDPPhoneNavigationStatus(void){abort();}
NSDictionary *TIOSubtitleNavigationStatus(void){abort();}
BOOL TIOGlassesUnasked(void){abort();}
TIOProtocolLink TIOProtocolLinkState(void){abort();}
void TIOScreenHold(NSString *owner,BOOL on){(void)owner;(void)on;abort();}
BOOL TMMusicPauseForOTA(void){abort();}
@implementation TMPlayer
@end

@interface Place:CLLocationManager
@end
@implementation Place
- (CLAuthorizationStatus)authorizationStatus{return kCLAuthorizationStatusAuthorizedWhenInUse;}
- (CLAccuracyAuthorization)accuracyAuthorization{return CLAccuracyAuthorizationFullAccuracy;}
- (void)requestWhenInUseAuthorization{}
- (void)startUpdatingLocation{}
- (void)stopUpdatingLocation{}
@end
@interface Step:MKRouteStep
@property MKPolyline *line;
@end
@implementation Step
- (MKPolyline *)polyline{return self.line;}
- (NSString *)instructions{return @"Head north";}
- (CLLocationDistance)distance{return 900;}
@end
@interface Way:MKRoute
@property Step *step;
@end
@implementation Way
- (MKPolyline *)polyline{return self.step.line;}
- (NSArray<MKRouteStep *> *)steps{return @[self.step];}
- (NSTimeInterval)expectedTravelTime{return 600;}
- (CLLocationDistance)distance{return 900;}
@end
static MKRoute *Route(void){CLLocationCoordinate2D c[2]={{37.7955,-122.3937},{37.8024,-122.4058}};Way *w=[Way new];w.step=[Step new];w.step.line=[MKPolyline polylineWithCoordinates:c count:2];return w;}
static unsigned Routes,Alerts;static TIONavigationService *Service;static TIOMapKitNavigationPanel *Page;
@interface TIOMapKitNavigationPanel (Told) @end
@implementation TIOMapKitNavigationPanel (Told)
- (void)presentViewController:(UIViewController *)v animated:(BOOL)animated completion:(void(^)(void))done{(void)animated;(void)done;CHECK([v isKindOfClass:UIAlertController.class]);Alerts++;}
@end
@interface Found:MKLocalSearchResponse
@property NSArray<MKMapItem *> *items;
@end
@implementation Found
- (NSArray<MKMapItem *> *)mapItems{return self.items;}
@end
@interface Finger:UILongPressGestureRecognizer
@end
@implementation Finger
- (UIGestureRecognizerState)state{return UIGestureRecognizerStateBegan;}
- (CGPoint)locationInView:(UIView *)view{(void)view;return CGPointMake(100,300);}
@end
static NSString *const A=@"Coit Tower",*const B=@"Pier 39",*const C=@"City Hall";
static Finder *Search(void){[Page runSearch:[MKLocalSearchRequest new]];return Finders.lastObject;}
static void Answer(Finder *f,NSString *name){   /* nil: nothing found */
    MKLocalSearchCompletionHandler done=f.done;f.done=nil;if(!done)return;
    Found *r=[Found new];MKMapItem *item=[[MKMapItem alloc]initWithPlacemark:[[MKPlacemark alloc]initWithCoordinate:CLLocationCoordinate2DMake(37.8024,-122.4058)]];item.name=name;r.items=name?@[item]:@[];done(r,nil);
}
static BOOL Shows(NSString *name){return [Service.destinationName isEqual:name]&&[Page.search.text isEqual:name]&&[Page.destinationPin.title isEqual:name];}
// A page of its own with a route planned to A, by a search.
static void Planned(NSInteger mode){
    TIONavigationSeams *s=[TIONavigationSeams new];
    s.glassesStart=^BOOL(NSDictionary *frame){(void)frame;return YES;};s.glassesOffer=^(NSDictionary *frame){(void)frame;};s.glassesPump=^{};s.glassesStop=^{};
    s.glassesStatus=^NSDictionary *{return @{@"active":@YES,@"busy":@NO,@"failed":@NO,@"note":@""};};s.captionsStatus=^NSDictionary *{return @{@"phase":@"idle"};};
    s.clock=^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;};s.appState=^NSString *{return @"active";};s.backgroundLocation=^BOOL{return NO;};s.holdScreen=^(BOOL on){(void)on;};
    s.directions=^(MKDirectionsRequest *request,void(^done)(MKRoute *,NSError *)){(void)request;Routes++;done(Route(),nil);};
    s.openMaps=^BOOL(NSArray *items,NSDictionary *options){(void)items;(void)options;return YES;};s.locator=[Place new];
    Service=[[TIONavigationService alloc]initWithSeams:s];Finders=[NSMutableArray new];Routes=Alerts=0;Yes=nil;
    Page=(TIOMapKitNavigationPanel *)TIOMapKitNavigationController();[Page loadViewIfNeeded];Page.modeControl.selectedSegmentIndex=mode;
    [Service locationManager:s.locator didUpdateLocations:@[[[CLLocation alloc]initWithCoordinate:CLLocationCoordinate2DMake(37.7955,-122.3937) altitude:0 horizontalAccuracy:5 verticalAccuracy:-1 course:-1 speed:0 timestamp:NSDate.date]]];
    Answer(Search(),A);CHECK(Shows(A)&&Routes==1&&Service.guide&&!Service.planning&&!Alerts);
}
static void Run(void){
    // A newer choice stands: a pin, or another search, whichever answer comes first.
    Planned(ModeWalk);Finder *b=Search();[Page longPress:[Finger new]];NSString *pin=Service.destinationName;CHECK(pin.length&&![pin isEqual:A]&&Shows(pin)&&Routes==2);
    CLLocationCoordinate2D at=Service.destination.placemark.coordinate;Answer(b,B);CHECK(Shows(pin)&&Routes==2&&Service.destination.placemark.coordinate.latitude==at.latitude&&!Alerts);
    Planned(ModeWalk);b=Search();Finder *c=Search();Answer(b,B);CHECK(Shows(A)&&Routes==1);Answer(c,C);CHECK(Shows(C)&&Routes==2&&!Alerts);
    Planned(ModeWalk);b=Search();c=Search();Answer(c,C);Answer(b,nil);CHECK(Shows(C)&&Routes==2&&!Alerts);
    // Nothing found is still said for the search that counts, and the next one works.
    Planned(ModeWalk);Answer(Search(),nil);CHECK(Alerts==1&&Shows(A));Answer(Search(),B);CHECK(Shows(B)&&Routes==2);
    // Away for over two minutes, then another destination, or Drive: no route of the old choice under the new one, not on the map either. The next position plans it.
    CLLocation *(^seen)(double)=^(double ago){return [[CLLocation alloc]initWithCoordinate:CLLocationCoordinate2DMake(37.7955,-122.3937) altitude:0 horizontalAccuracy:5 verticalAccuracy:-1 course:-1 speed:0 timestamp:[NSDate dateWithTimeIntervalSinceNow:-ago]];};
    for(int drive=0;drive<2;drive++){
        Planned(ModeWalk);CHECK(Page.line&&[Page.map.overlays containsObject:Page.line]);[Service setValue:seen(130) forKey:@"fix"];
        if(drive){Page.modeControl.selectedSegmentIndex=ModeDrive;[Page optionsChanged];}else [Page longPress:[Finger new]];
        NSString *name=Service.destinationName;CHECK([name isEqual:A]==(drive==1)&&Shows(name)&&!Service.guide&&!Service.route&&!Page.line&&!Page.map.overlays.count&&!Page.startButton.enabled&&Routes==1&&[Service.note isEqual:TIOText(@"nav.note.waitLive")]);
        [Page start];if(Yes)Yes();Yes=nil;CHECK(!Service.navigating);
        [Service locationManager:Service.seams.locator didUpdateLocations:@[seen(0)]];CHECK(Shows(name)&&Service.guide&&Page.line&&Page.startButton.enabled&&Routes==2);
    }
    // Start before a drive asks first. The answer comes while the question is open: the trip goes where the page said.
    Planned(ModeDrive);Page.search.text=B;b=Search();[Page start];CHECK(Yes&&!Service.navigating&&Shows(A));Answer(b,B);CHECK(Shows(A)&&Routes==1&&!Service.planning);
    Yes();CHECK(Service.navigating&&Shows(A)&&Routes==1&&!Alerts);[Service endTrip];
    // The same question, answered with Cancel: another search is as good as before.
    Planned(ModeDrive);[Page start];CHECK(Yes!=nil);Yes=nil;Answer(Search(),B);CHECK(Shows(B)&&Routes==2);
    // Without a question, and through Apple Maps.
    Planned(ModeWalk);Page.search.text=B;b=Search();[Page start];CHECK(Service.navigating&&Shows(A));Answer(b,B);CHECK(Shows(A)&&Routes==1&&!Alerts);[Service endTrip];
    Planned(ModeDrive);Page.search.text=B;b=Search();[Page appleMapsTapped];CHECK(Yes&&Shows(A));Answer(b,B);CHECK(Shows(A)&&Routes==1);Yes();CHECK(Service.navigating&&Shows(A));[Service endTrip];
}
int main(void){@autoreleasepool{
    [NSUserDefaults.standardUserDefaults setVolatileDomain:@{@"TurboMapKitNearbyRoadsV3":@NO,@"TurboMapKitSimulateV1":@NO} forName:NSArgumentDomain];   // no road map, the live position; nothing is written
    TIOSetUILanguageOverride(@"en");
    method_setImplementation(class_getClassMethod(TIONavigationService.class,@selector(shared)),imp_implementationWithBlock(^id(id me){(void)me;return Service;}));
    Run();CancelAnswers=YES;Run();
    printf("NavigationPageTests: PASS (%u checks)\n",Checks);
}return 0;}
