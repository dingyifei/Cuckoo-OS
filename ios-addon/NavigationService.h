#import <Foundation/Foundation.h>
#import <MapKit/MapKit.h>
#import <CoreLocation/CoreLocation.h>
#import "NavigationGuidance.h"
// Apple Maps navigation (TIO_MAPKIT_ENABLED builds): a trip belongs to this service, not to the Navigation page.
// One service for the process, main thread only. It owns everything a running trip needs (route, location, tick,
// rerouting, road map, the frames for the glasses and the glasses session); the page is a view of it. Leaving the
// page, closing Turbo, the background and the lock screen do not end a trip. It ends when the user ends it
// (-endTrip, or -endTripWithReason: from elsewhere), on arrival, or when location access goes away during a live trip.
enum {ModeWalk=0,ModeCycle=1,ModeDrive=2}; // travel modes, in the order of the Walk/Cycle/Drive control
@class TIONavigationService,TIOMapRequests;

// What the service reaches outside itself. +appSeams are the app's: the glasses session in DisplayPhoneUI, the
// uptime clock, UIApplication, MapKit directions and a location manager. A macOS host test passes its own.
@interface TIONavigationSeams:NSObject
@property(nonatomic,copy) BOOL(^glassesStart)(NSDictionary *frame);
@property(nonatomic,copy) void(^glassesOffer)(NSDictionary *frame);
@property(nonatomic,copy) void(^glassesPump)(void);
@property(nonatomic,copy) void(^glassesStop)(void);
@property(nonatomic,copy) NSDictionary *(^glassesStatus)(void);
@property(nonatomic,copy) BOOL(^glassesCanStart)(void);           // a start would not be refused before trying (music page, session, flash, no glasses)
@property(nonatomic,copy) NSString *(^glassesRefusal)(void);       // why glassesStart has just said no, a reason of TIOMapRequests (NavigationTrace.h)
@property(nonatomic,copy) BOOL(^glassesUnasked)(void);            // TIOGlassesUnasked: connected, but Cuckoo OS hasn't asked them yet; never in the preview app
@property(nonatomic,copy) BOOL(^musicOpen)(void);                 // the glasses' music page is open (or has a packet out): a start would be refused for it
@property(nonatomic,copy) void(^closeMusic)(void);                // asks the glasses to close that page; the music plays on
@property(nonatomic,copy) BOOL(^linkUp)(void);                    // the app reports the glasses connected (TIOProtocolLinkUp)
@property(nonatomic,copy) NSDictionary *(^captionsStatus)(void);   // the captions session, which can hold the glasses
@property(nonatomic,copy) NSTimeInterval(^clock)(void);            // system uptime
@property(nonatomic,copy) NSString *(^appState)(void);             // active, inactive or background
@property(nonatomic,copy) BOOL(^backgroundLocation)(void);         // the host app declares the location background mode
@property(nonatomic,copy) NSArray<NSNumber *> *retryGaps;         // seconds before each slow retry of lost glasses, the last one repeating; nil: no slow retry
@property(nonatomic,copy) void(^holdScreen)(BOOL on);             // TIOScreenHold
@property(nonatomic,copy) void(^directions)(MKDirectionsRequest *request,void(^done)(MKRoute *route,NSError *error));
@property(nonatomic,copy) BOOL(^openMaps)(NSArray<MKMapItem *> *items,NSDictionary *options);
@property(nonatomic,copy) void(^confirm)(NSString *title,NSString *message,NSString *action,void(^yes)(void)); // TIOConfirm over the Navigation page, which asks; holds `yes` no longer than the question is open
@property(nonatomic,copy) void(^compass)(BOOL on);                // the locator's heading updates, which macOS doesn't have
@property(nonatomic,strong) CLLocationManager *locator;
@property(nonatomic,strong) TIOMapRequests *requests;             // where each question of the glasses for the map is noted, with how far it got; nil: nowhere
+ (instancetype)appSeams;
@end

// Posted on the main thread when a trip starts, ends or arrives, when it loses or regains the glasses, and at most once
// a second while its numbers change. Other screens read -summary; code that cannot link the service (MusicPlayer.m) reads the
// userInfo described in NavigationNotice.h, under the same name.
extern NSString *const TIONavigationServiceDidChangeNotification;
typedef NS_ENUM(NSInteger,TIONavigationGlasses){TIONavigationGlassesNone,TIONavigationGlassesConnected,TIONavigationGlassesReconnecting,TIONavigationGlassesLost};
// A running trip as other screens show it. Text is in the UI language.
@interface TIONavigationSummary:NSObject
@property(nonatomic,readonly) BOOL running,simulated,arrived;
@property(nonatomic,readonly,copy) NSString *destinationName;
@property(nonatomic,readonly,copy) NSString *title;        // "Navigating to Coit Tower"; nil with no trip
@property(nonatomic,readonly,copy) NSString *detail;       // "Turn left in 120 m · 11 min left"
@property(nonatomic,readonly,copy) NSString *glassesText;  // "Glasses not connected"
@property(nonatomic,readonly) NSInteger minutesLeft;       // 1 or more; -1 when not known or arrived
@property(nonatomic,readonly) TIONavigationGlasses glasses;
@end
// Home's running strip for a trip, from a summary: symbol, title and detail (TIOKitRunningItem's words); nil with no
// trip. With the glasses lost the detail says so before the time left.
FOUNDATION_EXPORT NSDictionary<NSString *,NSString *> *TIONavigationStrip(TIONavigationSummary *summary);
// The strip's End: ends a running trip as ended outside its page ("ended-outside-page"), with no confirm. Pressed again,
// or once the trip is over, it does nothing, so one press sends one STOP.
FOUNDATION_EXPORT void TIONavigationEndOutsidePage(TIONavigationService *service);
// What holds the glasses while the captions session (seams.captionsStatus) is not idle, named as its own page names it:
// Live captions with glasses sync, else the Developer subtitle navigation test. nil while idle; a start then waits.
FOUNDATION_EXPORT NSString *TIONavigationCaptionsBusy(NSDictionary *captionsStatus);
// The page's formatters, shared with the summary, in the UI language. The lines for the glasses are in theirs (TIOGlassesLanguage): a frame has its
// turn words in that language under "turn", and beside them what they were made of, "turnKey" and "turnNumber" (TIOGuideStepKey), for the page.
// Where "road" is our words for a destination without a name, "roadKey" is their key, also for the page.
NSString *TIONavMeters(double meters);
NSString *TIONavMetersIn(double meters,NSString *lang);
NSString *TIONavWords(NSString *key,NSString *number,NSString *lang);   // number stands where the text has a place for it
NSString *TIONavMinutes(double seconds);
NSString *TIONavTurnText(NSInteger icon);

// How the page learns of changes. The page reads the service's properties and never sets trip state.
@protocol TIONavigationServiceDelegate<NSObject>
- (void)navigationServiceChanged:(TIONavigationService *)service;                                     // state or note changed: redraw
- (void)navigationServiceTicked:(TIONavigationService *)service;                                      // every tick, 10 a second
- (void)navigationService:(TIONavigationService *)service simulatedTo:(CLLocationCoordinate2D)position; // the simulated position moved
- (void)navigationService:(TIONavigationService *)service foundRoute:(BOOL)reroute;                   // service.route is a new route
- (void)navigationServiceFirstFix:(TIONavigationService *)service;                                    // the first location fix since the plan was forgotten, or while a plan waits for one
- (void)navigationService:(TIONavigationService *)service showsUserLocation:(BOOL)shows;
@end

@interface TIONavigationService:NSObject<CLLocationManagerDelegate>
+ (instancetype)shared;
+ (instancetype)existing;   // the shared service if something has made it, without making it (nil means no trip)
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
@property(nonatomic) BOOL simulationChosen;                         // the saved Position choice: Simulate, else Live (the default); a trip is given its source at its start
- (NSDictionary *)roadCoverage;
- (NSDictionary *)glassesStatus;
// The page. Each open builds a new page: attaching it with no trip running forgets the last plan, so the page
// starts empty as it always did; with a trip running the page shows that trip.
- (void)attachPage:(id<TIONavigationServiceDelegate>)page;
- (void)pageWillAppear:(id<TIONavigationServiceDelegate>)page;
- (void)pageClosed;
- (void)checkPage;   // the page is held weakly: one that went away without -pageClosed is closed now (its -dealloc calls this; so does every tick)
- (NSArray<NSString *> *)takePendingAlert;  // a title and message the trip logic left for the page, handed out once
// Planning before a start. During a trip the destination and the route stay: -setDestination: and -planFrom: then do nothing.
- (void)setDestination:(MKMapItem *)item name:(NSString *)name;
- (void)setDestination:(MKMapItem *)item nameKey:(NSString *)key;   // one without a name (a dropped pin): our words for it, in the UI language on the page and in theirs on the glasses
- (void)setSimulationStart:(CLLocationCoordinate2D)start;
- (void)clearSimulationStart;
- (void)planFrom:(CLLocationCoordinate2D)from mode:(NSInteger)mode;
- (void)planWaitsForPosition;        // there is no position to plan from, or only an old one: an earlier route goes, and the next fix comes as navigationServiceFirstFix:
// The trip.
- (void)startSimulated:(BOOL)simulated mode:(NSInteger)mode;
- (void)endTrip;                     // the End button; with no trip running both do nothing (no STOP to the glasses)
- (void)endTripWithReason:(NSString *)reason;   // any other caller: a short word for why
// Why the last trip ended, and when; kept until the next trip ends. end-button (-endTrip), the word an
// -endTripWithReason: caller gave, arrived, or location-off. The trace's end line says the same.
@property(nonatomic,readonly,copy) NSString *endReason;
@property(nonatomic,readonly) NSDate *endedAt;
- (TIONavigationSummary *)summary;
// Automatic reconnect: when the app comes to the front, or the glasses come back while it is in front, with a trip
// running, a trip whose glasses session is not running gets it restarted, at most three times per return (at once, then
// 3 s and 5 s after the attempt before), never while the app is not active, the captions hold the glasses or a start
// would be refused, and never after the glasses answered that the session is gone (NO_SESSION or STALE: their page may
// have been closed on purpose) until the user reconnects. A trip end closes the window. With two pairs: RayNeo turning to one that isn't asked
// yet forgets that answer, so a return to the first pair may start the route there again.
// The slow retry covers what those attempts do not: glasses lost with the phone locked or in a pocket, lost in front with
// no return, or refused at the trip's start (the music page was open). One attempt after seams.retryGaps[0] seconds, then
// further apart, for as long as the trip runs. The same refusals make it wait; it never follows a "session is gone"
// either. In the background it needs the location background mode, which is what keeps the app running there.
// After a lost link it can be later than that. The session ends when the link is reported down and sends nothing more, but a file that
// was under way by then may be lost: while it has no result no START may go out, until the file sender gives the file up or
// TNVAbandonFileSeconds (90 s) have passed since the failure. Nothing is tried while
// the link is known to be down, and the next try is 2 s after it is back.
// A start the user asked for (a new trip, Reconnect glasses) first closes the glasses' music page, which would refuse it, and
// goes out 1 s after the page is gone (and once the STOP of a session it replaces is through). When it has not gone after 6 s the start is tried all the same and its refusal leaves the
// alert. The automatic attempts never close anything, they wait while the page is up. So during a trip no new song opens it
// (MusicPlayer.m, songMayOpen); only the user does, with Resume on the glasses or the switch on the phone.
// Glasses that Cuckoo OS hasn't asked yet get nothing: a start, a lost session, the gate closing after one and -reconnect then leave the hub's question for the page.
@property(nonatomic,readonly) NSUInteger reconnectAttempts;   // automatic attempts since the app last came to the front
- (void)openAppleMapsAfterGlasses;   // after a live start: hand off to Apple Maps once the glasses accepted the start, or after 8 s without an answer; not when they refused it
- (void)openAppleMaps;
- (BOOL)reconnect;                   // NO when the glasses are busy; then nothing was done
- (void)tick;
// The map without a route ("Show where I am"): the street, the next intersection and a few streets around, on the glasses' Navigation page.
// It starts from the page's button, or when the wearer opens Navigation on the glasses with nothing running there (-glassesAsked); never by itself.
// From the glasses it needs the app in front; a request that comes while it isn't waits a minute for it. It needs the page's switch "Map without a
// route" (areaAllowed, off at first). The user is asked on the phone only, when the switch or the button turns it on. With it off the glasses get
// words that say so, and location stays unused. Nearby roads is a setting of its own, for trips.
// The glasses close their page after two minutes; the session, with location, goes on for 30 minutes after that, so that the tile brings the page back
// with the phone in a pocket. Nothing sent to the glasses a minute after the request (no good position, or they can't take it): it is over, so it never
// opens there later by itself. Lost on the glasses, the note says how to bring it back there. -endNearby (the page's End) stops it at once. A trip takes its place, in the same session when the page is up.
// Glasses with older firmware refuse it with an answer nothing else gets; the page then says so.
@property(nonatomic,readonly) BOOL nearby;
@property(nonatomic,readonly) BOOL areaAllowed;
- (void)setAreaAllowed:(BOOL)allowed;   // off ends the map, on the glasses too, and deletes the saved area; on starts the map only in place of the words that it is off, while they are on the glasses
- (void)askForArea;                     // the switch: asks, and a yes turns it on
- (void)showNearby;
- (void)glassesAsked;
- (void)endNearby;
// The phone's magnetic heading for Developer > Heading test, through the same compass; error below 0: none. nil ends it. It asks for no
// permission and uses no location. The map without a route has the compass for itself while it runs. While the app is not active the
// compass is off: the watcher is told that there is no heading, and gets headings again when the app is back.
- (void)watchCompass:(void(^)(double magnetic,double error))watcher;
@end
