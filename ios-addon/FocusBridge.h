#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSDictionary *TFDecodeReply(NSDictionary *);
FOUNDATION_EXPORT BOOL TFFocusConsume(NSDictionary *);
FOUNDATION_EXPORT BOOL TFFocusIdleForOTA(void);
// The same for a feature that is off: asks the bridge only if it was made before, and never makes it.
FOUNDATION_EXPORT BOOL TFFocusIdleForOTAIfMade(void);
@interface TFFocusBridge:NSObject
+ (instancetype)shared;
@property(readonly) NSDictionary *snapshot;
@property(readonly) NSString *note;
@property(readonly) BOOL busy,ready;
/* A start without a fresh status asks the glasses first and goes out by itself only when their answer says that no round runs or is paused.
 * starting: such a start waits for that answer. asking: a question is out, and a start may join it. startNote: why the last start did not
 * happen or was not confirmed, until the next command, a round on the glasses or a change of their timer; nil otherwise. While a round is
 * there it is nil: note says why the start was refused, and the round itself is what the page shows. */
@property(readonly) BOOL starting,asking;
@property(readonly) NSString *startNote;
@property(readonly) double remaining;
- (void)query;
- (void)perform:(unsigned)op seconds:(unsigned)seconds phase:(unsigned)phase;
- (void)cancelStart;   // the user did something else: a start that still waits is dropped, and startNote with it
- (void)pump;
- (BOOL)consume:(NSDictionary *)event;
@end
