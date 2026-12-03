#import <Foundation/Foundation.h>
// Call only after the user explicitly confirms idle. No transport capability is required.
BOOL TIOCaptionInputAllowed(NSString *phase,BOOL pending,BOOL externalConflict);
// Isolated, bounded experiment. Caller supplies only an observed preview/stop contract.
NSData *TIOSubtitlePacket(NSUInteger type, NSDictionary *json);
NSDictionary *TIOSubtitleEnvelope(NSData *data);
// Official preview and finishPreviewTranslate use different IDs. Reuse only
// the exact observed terminal command schema, never the official target ID.
NSDictionary *TIOSubtitleStopContract(NSDictionary *observed,NSString *previewSID);
@interface TIOSubtitleTrial : NSObject
@property(copy) BOOL (^send)(NSUInteger, NSDictionary *);
@property(copy) void (^changed)(void);
@property(copy) NSString *sid, *phase, *note;
@property NSUInteger frame, audioPackets;
@property NSTimeInterval began, deadline, lastText;
@property(readonly) BOOL navigation;
@property(readonly) BOOL liveCaption;
- (BOOL)startWithPreview:(NSDictionary *)preview stop:(NSDictionary *)stop now:(NSTimeInterval)now;
- (BOOL)startNavigationWithPreview:(NSDictionary *)preview stop:(NSDictionary *)stop now:(NSTimeInterval)now;
- (BOOL)startLiveCaptionWithPreview:(NSDictionary *)preview stop:(NSDictionary *)stop now:(NSTimeInterval)now;
- (BOOL)sendNavigationText:(NSString *)text now:(NSTimeInterval)now;
- (BOOL)nextAt:(NSTimeInterval)now;
- (void)receive:(NSDictionary *)envelope now:(NSTimeInterval)now;
- (void)stop:(NSString *)reason now:(NSTimeInterval)now;
- (void)tick:(NSTimeInterval)now;
- (BOOL)active;
@end
/* Leaving the front. Control Center, a banner or a call only make the app inactive: a live-caption session goes on, and
 * stops when the app enters the background. The developer test and navigation stop as soon as the app is inactive. */
BOOL TIOSubtitleOutlastsInterruption(TIOSubtitleTrial *trial);
/* The exit (type 3) always goes out, so the lens is let go; anything else needs the app in front, or only inactive (not in
 * the background) for a live-caption session. */
BOOL TIOSubtitleMaySend(NSUInteger type,TIOSubtitleTrial *trial,BOOL appActive,BOOL appBackground);
