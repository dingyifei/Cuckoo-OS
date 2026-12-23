#import <Foundation/Foundation.h>
@interface TIORoadMap : NSObject<NSURLSessionDataDelegate>
@property BOOL enabled,allowNetwork;
@property(readonly) NSString *note;
- (instancetype)initWithWGS84ToMap:(NSArray *(^)(double lat,double lon))convert;
- (NSDictionary *)decorate:(NSDictionary *)frame coordinates:(NSArray *)coords;
- (void)reset;
- (NSDictionary *)coverageStatus; // regions, features, requests, requestInFlight
#if TIO_MAPKIT_ENABLED
- (void)prefetchRoute:(NSArray *)coords; // save the route corridor's tiles now, for dead zones later
- (void)forgetSavedRoads;                  // delete this trip's saved tiles, and what an earlier run of the app left of one
// The map without a route. `area` YES: streets come from the saved map of the area, its own folder, kept 24 hours from its download, and not from a
// trip's. The caller sets it, with enabled and allowNetwork, before the first -nearby:, and takes it back before a trip starts.
@property(nonatomic) BOOL area;
// frame: tnrLocation and tnrLocationAt as for -decorate:, nearAccuracy in metres, navHeading in degrees or -1 when the way is not known, navSpeed.
// Returns it with what near_roads.h found: nearState (NRState), nearStreet, nearCross, nearMetres, nearWays (NRJunction.arms), nearThen and
// nearThenMetres for the intersection after it, nearEnd for a street that ends; names are in the language of the glasses (TIOGlassesLanguage),
// "" when there is none. And with the map: tnrScene, tnrScene2, tnrPose, tnrPoseAt and tnrSpeed, without a route and with few streets, when there are any.
- (NSDictionary *)nearby:(NSDictionary *)frame;
- (void)forgetArea;                        // delete the saved map of the area
+ (void)expireSavedRoads;                  // delete what is older than 24 hours of it, and of a trip's tiles that an earlier run of the app left
#endif
@end
