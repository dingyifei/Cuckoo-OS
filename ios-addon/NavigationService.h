#import <Foundation/Foundation.h>
#import <MapKit/MapKit.h>
#import <CoreLocation/CoreLocation.h>
#import "NavigationGuidance.h"
// Apple Maps navigation (TIO_MAPKIT_ENABLED builds): a trip belongs to this service, not to the Navigation page.
// One service for the process, main thread only. It owns everything a running trip needs (route, location, tick,
// rerouting, road map, the frames for the glasses and the glasses session); the page is a view of it. Leaving the
// page, closing Turbo, the background and the lock screen do not end a trip. It ends when the user ends it
// (-endTrip), on arrival, or when location access goes away during a live trip.
enum {ModeWalk=0,ModeCycle=1,ModeDrive=2}; // travel modes, in the order of the Walk/Cycle/Drive control
@class TIONavigationService;

// What the service reaches outside itself. +appSeams are the app's: the glasses session in DisplayPhoneUI, the
// uptime clock, UIApplication, MapKit directions and a location manager. A macOS host test passes its own.
@interface TIONavigationSeams:NSObject
@property(nonatomic,copy) BOOL(^glassesStart)(NSDictionary *frame);
@property(nonatomic,copy) void(^glassesOffer)(NSDictionary *frame);
@property(nonatomic,copy) void(^glassesPump)(void);
@property(nonatomic,copy) void(^glassesStop)(void);
@property(nonatomic,copy) NSDictionary *(^glassesStatus)(void);
@property(nonatomic,copy) NSDictionary *(^captionsStatus)(void);   // the captions session, which can hold the glasses
@property(nonatomic,copy) NSTimeInterval(^clock)(void);            // system uptime
@property(nonatomic,copy) NSString *(^appState)(void);             // active, inactive or background
@property(nonatomic,copy) BOOL(^backgroundLocation)(void);         // the host app declares the location background mode
@property(nonatomic,copy) BOOL(^idleTimerDisabled)(void);
@property(nonatomic,copy) void(^setIdleTimerDisabled)(BOOL disabled);
@property(nonatomic,copy) void(^directions)(MKDirectionsRequest *request,void(^done)(MKRoute *route,NSError *error));
@property(nonatomic,copy) BOOL(^openMaps)(NSArray<MKMapItem *> *items,NSDictionary *options);
@property(nonatomic,strong) CLLocationManager *locator;
+ (instancetype)appSeams;
@end

// How the page learns of changes. The page reads the service's properties and never sets trip state.
@protocol TIONavigationServiceDelegate<NSObject>
- (void)navigationServiceChanged:(TIONavigationService *)service;                                     // state or note changed: redraw
- (void)navigationServiceTicked:(TIONavigationService *)service;                                      // every tick, 10 a second
- (void)navigationService:(TIONavigationService *)service simulatedTo:(CLLocationCoordinate2D)position; // the simulated position moved
- (void)navigationService:(TIONavigationService *)service foundRoute:(BOOL)reroute;                   // service.route is a new route
- (void)navigationServiceFirstFix:(TIONavigationService *)service;                                    // the first location fix since the plan was forgotten
- (void)navigationService:(TIONavigationService *)service showsUserLocation:(BOOL)shows;
@end

@interface TIONavigationService:NSObject<CLLocationManagerDelegate>
+ (instancetype)shared;
- (instancetype)initWithSeams:(TIONavigationSeams *)seams NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@property(nonatomic,weak) id<TIONavigationServiceDelegate> delegate;
@property(nonatomic,readonly) TIONavigationSeams *seams;
// The plan and the trip, as the page shows them.
@property(nonatomic,readonly) MKMapItem *destination;
@property(nonatomic,readonly,copy) NSString *destinationName;
@property(nonatomic,readonly) CLLocationCoordinate2D simStart;
@property(nonatomic,readonly) BOOL hasSimStart;
@property(nonatomic,readonly) MKRoute *route;
@property(nonatomic,readonly) TIOGuideRoute *guide;
@property(nonatomic,readonly) CLLocation *fix;
@property(nonatomic,readonly) BOOL planning,navigating,simulated,rerouting,arrived,glassesTried,inBackground;
@property(nonatomic,readonly) NSInteger mode;
@property(nonatomic,readonly) NSDictionary *display;                // the last frame built for the glasses
@property(nonatomic,readonly) CLLocationCoordinate2D simPosition;   // where the simulation is, once hasSimPosition
@property(nonatomic,readonly) BOOL hasSimPosition;
@property(nonatomic,copy) NSString *note;                           // the footnote; the page sets its own hints in it too
@property(nonatomic,readonly) BOOL ticking;                         // the tick is scheduled
@property(nonatomic,readonly) BOOL roadsEnabled;                    // the road map is on now
@property(nonatomic,readonly) BOOL roadsAllowed;                    // the saved nearby-roads choice
- (void)setRoadsAllowed:(BOOL)allowed;
- (NSDictionary *)roadCoverage;
- (NSDictionary *)glassesStatus;
// The page. Each open builds a new page: attaching it with no trip running forgets the last plan, so the page
// starts empty as it always did; with a trip running the page shows that trip.
- (void)attachPage:(id<TIONavigationServiceDelegate>)page;
- (void)pageWillAppear:(id<TIONavigationServiceDelegate>)page;
- (void)pageClosed;
- (NSArray<NSString *> *)takePendingAlert;  // a title and message the trip logic left for the page, handed out once
// Planning before a start.
- (void)setDestination:(MKMapItem *)item name:(NSString *)name;
- (void)setSimulationStart:(CLLocationCoordinate2D)start;
- (void)clearSimulationStart;
- (void)planFrom:(CLLocationCoordinate2D)from mode:(NSInteger)mode;
// The trip.
- (void)startSimulated:(BOOL)simulated mode:(NSInteger)mode;
- (void)endTrip;                     // the End button, and the way for any other caller to end a trip
- (void)openAppleMapsAfterGlasses;   // after a live start: hand off to Apple Maps once the glasses session has had its try
- (void)openAppleMaps;
- (BOOL)reconnect;                   // NO when the glasses are busy; then nothing was done
- (void)tick;
@end
