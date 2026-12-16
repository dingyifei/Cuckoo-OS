#import <Foundation/Foundation.h>
/* Who needs the screen to stay on. iOS has one flag for it (UIApplication.idleTimerDisabled), so this is the only place that
 * writes it: each feature takes and gives back its own hold by name, and the screen may lock by itself again only when the last
 * one is gone. Then the flag gets the value it had before the first one, which may be the RayNeo app's own.
 * Taking a hold again is harmless and sets the flag again, should the RayNeo app have cleared it. Main thread only. */
NS_ASSUME_NONNULL_BEGIN
void TIOScreenHold(NSString *who,BOOL on);
BOOL TIOScreenHeld(NSString *who);
/* The flag itself; UIApplication's unless a test sets its own. */
void TIOScreenHoldSetFlag(BOOL (^read)(void),void (^write)(BOOL on));
NS_ASSUME_NONNULL_END
