#import <Foundation/Foundation.h>
#import "nav_runtime.h"
typedef void(^TNVSubmitted)(BOOL,NSString *);
BOOL TNVDecodeReply(NSDictionary *,TNReply *);
BOOL TNVScene(NSDictionary *,BOOL,TNScene *);
BOOL TNVAsksForMap(NSDictionary *event); // the wearer opened Navigation on the glasses with no session running
NSDictionary *TNVNormalizeCoordinates(NSArray *);
extern const NSTimeInterval TNVAbandonFileSeconds;
@interface TNVSession:NSObject
- (instancetype)initWithDevice:(NSString *)device session:(uint32_t)sid clock:(NSTimeInterval(^)(void))clock sender:(void(^)(NSData *,NSString *,TNVSubmitted))sender cleanup:(void(^)(NSString *))cleanup;
// frame[@"resume"]: @YES when the glasses already accepted this trip (a reconnect). The START says so to glasses that know the flag; with their
// page closed by the wearer they then keep it closed and take the trip on the tile: an answer with active and without awake, which is accepted.
- (BOOL)start:(NSDictionary *)frame always:(BOOL)always;
- (void)offer:(NSDictionary *)frame;
- (void)setAlways:(BOOL)always;
- (void)stop;
- (void)setReplayPaused:(BOOL)paused;
- (void)backgroundDrainExpired;
- (void)disconnect;
- (void)setBackground:(BOOL)background; // background apps get the slower pose rate
- (void)pump;
- (BOOL)consume:(NSDictionary *)event;
@property(nonatomic,readonly) BOOL active,busy;
// One native file in flight across navigation (TNV1) and music (TMU1): both share the phone's single BLE file link.
// peerFileInFlight: the other feature owns the link now, send nothing. peerWaiting: it has a packet ready, so a
// non-urgent slot (pose, passing, routine UPDATE) may be given to it once per window. STOP and urgent UPDATE never yield.
@property(nonatomic,copy) BOOL(^peerFileInFlight)(void);
@property(nonatomic,copy) BOOL(^peerWaiting)(void);
// Asked at every pump, set before -start:. YES: the link to the glasses is reported down. When that becomes so the session ends
// at once as after -disconnect, and a farewell STOP waits until the link has been back for 2 s.
@property(nonatomic,copy) BOOL(^linkDown)(void);
@property(nonatomic,readonly) BOOL fileInFlight;
// A new session may replace this one: it is not active, and it is not busy, or it failed and its unresolved file has
// passed TNVAbandonFileSeconds (NativeNavigation.m says why that is safe). busy keeps its meaning for the OTA gates.
@property(nonatomic,readonly) BOOL replaceable,fileAbandoned;
@property(nonatomic,readonly) BOOL failed;
// The session failed on a reply from the glasses that its session is gone: NO_SESSION, STALE, or OK with the session not
// active. Not set by a timeout, a link loss or a file failure. The navigation service does not reconnect by itself after it.
@property(nonatomic,readonly) BOOL sessionGone;
// Its "stopped" says why the phone ended the session: file-failed, file-stuck (no result for the file in time), no-answer or link-lost. Empty for
// any other end; "refused" and "sessionGone" are the glasses' part.
@property(nonatomic,readonly) NSDictionary *status;
@end

// TNVPauseForOTA (NativeNavigationUI.m), here so a host test reaches it. NativeNavigationUI.m holds one session at a
// time. Before the 90 s bound a failed session with an unresolved file stayed busy, so it was never replaced and
// TNVPauseForOTA said NO until that file got its result or Turbo restarted. Replacing it (TNVReplacingLeavesFile) now
// drops the only object that would see that result, so the replacement is remembered (fileLeftBehind, for the life of
// the process) and the answer stays NO until Turbo restarts: never YES where it was NO before.
BOOL TNVReplacingLeavesFile(TNVSession *old);
BOOL TNVPauseForOTARule(TNVSession *current,BOOL fileLeftBehind);

// native-navigation-status.json, offered from TNVPump (20 times a second), TNVStart and TNVStop. It is for reading off
// the phone; nothing in the repository reads it. Its content changes with every packet, and a full rewrite every second
// (about 7200 for a two-hour trip) was steady disk load during a trip. It is written when its content other than the
// timestamp changed and the last write is at least TNVStatusFileSeconds old, and at once when the session's phase
// changes (a new session, active, failed) or after -mark (a start or a stop): about 720 writes for a two-hour trip,
// plus one per start, stop or failure. The content is built at most once a second unless a write is due at once.
extern const NSTimeInterval TNVStatusFileSeconds;
@interface TNVStatusFile:NSObject
- (instancetype)initWithClock:(NSTimeInterval(^)(void))clock write:(void(^)(NSData *json))write;
- (void)mark;   // a start or a stop: the next -update: writes at once
- (void)update:(NSDictionary *(^)(void))status phase:(NSString *)phase;   // status without its timestamp; the file adds it
@property(nonatomic,readonly) NSUInteger writes;
@end
