#import <Foundation/Foundation.h>
// Provider-neutral guidance over [lat,lon] polylines. Foundation only: MapKit
// conversion lives in NavigationService.m so this file stays unit-testable.
// Icons use the AMap numbering already mapped to TNIcon by TNVScene.
enum {TIOGuideIconUnknown=0,TIOGuideIconLeft=2,TIOGuideIconRight=3,TIOGuideIconSlightLeft=4,TIOGuideIconSlightRight=5,TIOGuideIconSharpLeft=6,TIOGuideIconSharpRight=7,TIOGuideIconUTurn=8,TIOGuideIconStraight=9,TIOGuideIconRoundabout=11,TIOGuideIconArrive=15};
FOUNDATION_EXPORT const double TIOGuideOffRouteMeters,TIOGuideArriveMeters;

@interface TIOGuideStep : NSObject
@property(readonly) NSArray<NSArray<NSNumber *> *> *points;
@property(readonly) NSString *instructions;
+ (instancetype)stepWithPoints:(NSArray *)points instructions:(NSString *)instructions;
@end

// A step's instructions describe the maneuver at its start; its polyline is the
// travel after that maneuver. While on step k, the next maneuver is step k+1.
@interface TIOGuideRoute : NSObject
@property(readonly) NSArray<TIOGuideStep *> *steps;
@property(readonly) double totalMeters,expectedSeconds;
@property(readonly) NSString *initialRoad;
@property(readonly) NSArray<NSArray<NSNumber *> *> *points;
+ (instancetype)routeWithSteps:(NSArray<TIOGuideStep *> *)steps expectedSeconds:(double)seconds;
@end

typedef struct {NSInteger step;NSUInteger segment;double offRoute,along,lat,lon,bearing;} TIOGuideSnapResult;
typedef struct {double toManeuver,remainingMeters,remainingSeconds;} TIOGuideProgressResult;
typedef struct {double lat,lon,heading;BOOL done;} TIOGuidePose;
typedef struct {unsigned strikes,count;double lastAt;} TIOGuideRerouteState;

double TIOGuideDistance(double lat1,double lon1,double lat2,double lon2);
// Searches hintStep and the next step; the full route only when that window is off-route.
TIOGuideSnapResult TIOGuideSnap(TIOGuideRoute *route,double lat,double lon,NSInteger hintStep);
// The same for a position in motion. After a U-turn the way back lies beside the way there, and the position's own error can put it on the wrong
// one. Moving against the line of the next step, it stays on hintStep as long as that is no more than TIOGuideOffRouteMeters away. course in degrees,
// speed in m/s; without a valid course, or at 1 m/s and less, it is TIOGuideSnap.
TIOGuideSnapResult TIOGuideSnapMoving(TIOGuideRoute *route,double lat,double lon,NSInteger hintStep,double course,double speed);
TIOGuideProgressResult TIOGuideProgress(TIOGuideRoute *route,TIOGuideSnapResult snap);
// Snapped point through the end of the next step, capped at max; always >=2 points.
NSArray<NSArray<NSNumber *> *> *TIOGuideUpcoming(TIOGuideRoute *route,TIOGuideSnapResult snap,NSUInteger max);
// Icon for the maneuver at the end of step k (arrive on the last step). Apple's own words decide the side when they name one
// ("Turn right", "Keep left", "exit on the right"); the bend of the route line decides only when they name none. A motorway exit
// without a side in its words gets the side on which the line splits off, or the straight arrow when the line does not settle it.
// The words are read in English and in Chinese (zh-Hans, zh-Hant and zh-HK). In another language a turn of 45 degrees or more, and a slight one that
// is no split of a motorway, come from the line; anything else is TIOGuideIconUnknown, "Follow the route".
NSInteger TIOGuideIcon(TIOGuideRoute *route,NSInteger step);
// The words are keys of the string table (nav.turn.*), so that the glasses and the page can each have them in their own language
// (TIONavWords in NavigationService.h). The icon's words:
NSString *TIOGuideTurnKey(NSInteger icon);
// The instruction for that maneuver: "Take exit 432B", "Take the ramp", "Keep left", else the icon's words. number gets the exit's
// number, "432B", for the one text that has a place for it (nav.turn.exitNumber); nil with any other.
NSString *TIOGuideStepKey(TIOGuideRoute *route,NSInteger k,NSInteger icon,NSString **number);
NSString *TIOGuideRoadName(NSString *instructions);
NSString *TIOGuideFullRoadName(NSString *instructions);
// Road entered at the end of step k, or the place it leads toward when the text names no road (a motorway exit). MapKit step
// text describes the maneuver at the end of the step's polyline.
NSString *TIOGuideManeuverRoad(TIOGuideRoute *route,NSInteger k);
NSString *TIOGuideAbbreviate(NSString *name);
double TIOGuideHeading(double course,double speed,double segmentBearing);
// Display-sized distance steps, so the glasses get a new number only when it visibly changes.
long TIOGuideRoundMeters(double meters);
TIOGuideRerouteState TIOGuideRerouteInitial(void);
// YES on the third fix in a row off the route: at most every 30 s for a trip's first ten searches, then every 2 minutes. It never
// stops asking: with no signal every search fails, and ten failures take five minutes.
BOOL TIOGuideShouldReroute(TIOGuideRerouteState *state,double offRoute,double now);
// How much of a distance off the route may be the fix's own error, in metres: 0 up to 20 m of accuracy, 30 at most.
double TIOGuideFixSlack(double horizontalAccuracy);
BOOL TIOGuideArrived(TIOGuideRoute *route,TIOGuideSnapResult snap,double lat,double lon);
// Standing: YES once every position since `since` lay within radius metres of the first one, for at least `seconds`.
typedef struct {double lat,lon,since;} TIOGuideRest; // since < 0: no spot yet
BOOL TIOGuideResting(TIOGuideRest *rest,double lat,double lon,double now,double radius,double seconds);
TIOGuidePose TIOGuideSimulate(TIOGuideRoute *route,double elapsed,double metersPerSecond);
