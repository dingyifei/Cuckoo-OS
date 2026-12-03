#import <Foundation/Foundation.h>
/* An interruption is not a stop. Control Center, a pulled-down notification, an incoming call or a permission alert only
 * make the app inactive (UIApplicationWillResignActive): the process keeps running, so a glasses read or a capture under
 * way finishes normally. Work that must end when the app leaves ends when it really enters the background
 * (UIApplicationDidEnterBackground), and a page that lost a read to that reads again once the app is active again.
 * Developer tools that stop as soon as the app leaves the front (the battery log, Clench Lab, the subtitle HUD) keep
 * their own observers and do not use this. Main thread only, as UIKit posts these notifications. */

/* YES while the app may talk to the glasses: active or inactive, not in the background (a UIApplicationState value). */
BOOL TIOAppPresenceAllows(NSInteger applicationState);

@interface TIOAppPresence:NSObject
/* left runs when the app enters the background; back when it is active again after that (never after an interruption
 * alone). Either may be nil. The observers live as long as this object. */
- (instancetype)initWithCenter:(NSNotificationCenter *)center left:(void(^)(void))left back:(void(^)(void))back;
/* In the background, or back from it but not yet active. */
@property(nonatomic,readonly) BOOL away;
@end
