#import <UIKit/UIKit.h>
#import "GlassesLock.h"
/* The "Glasses lock" page (docs/lock-design.md §4). */
UIViewController *TIOGlassesLockController(void);
/* Replies (TKA:) are routed to the app's one lock link through this. */
BOOL TIOGlassesLockConsume(NSDictionary *event);
/* Posted on the main queue each time the glasses accepted an unlock from this phone. */
FOUNDATION_EXPORT NSString *const TIOGlassesUnlockedNotification;
/* Hub row: always shown (device feedback 5); the page explains when there are no glasses or they lack the lock. The
 * subtitle is the state of the last QUERY (nil before one). TIOGlassesLockHubVisible says whether the connected glasses
 * may have the lock (live caps, seen before, or not yet known: no sample and no unanswered QUERY). TIOGlassesLockHubRefresh asks for a status sample when no capability bits
 * are known, at most every TDGlassesCapsRefreshSeconds, and reloads the hub once it may have arrived. */
BOOL TIOGlassesLockHubVisible(void);
NSString *TIOGlassesLockHubStatus(void);
void TIOGlassesLockHubRefresh(void);
/* "Stay unlocked while worn": on every connection, while the switch is on, send MOTION_ON to glasses that report
 * "motion supported", and count early link drops (§7). Nothing is sent while the switch is off. */
void TIOGlassesLockStart(void);
/* Developer › Glasses runtime, its part "Head motion" (GlassesLock.h, TIOLockCheck): asks the glasses once, and the rows as of now. */
void TIOGlassesLockReadCheck(void);
NSArray<NSArray<NSString *> *> *TIOGlassesLockCheckRows(void);
#if TIO_UI_PREVIEW
/* fixture: @"off", @"unlocked", @"locked", @"wrong" (locked, 3 wrong tries since the last unlock), @"saved" and @"failed"
 * (unlocked, After folding set to 10 min on the page: stored, or answered "could not save"), @"unread" (no answer to
 * read), @"update" (a glasses update was started, so nothing is sent), @"nomotion" (unlocked, "Stay unlocked while worn"
 * on, glasses without head motion), @"unsupported" (glasses without the lock) or @"none" (no glasses). The page, link and codec are the real ones;
 * only the glasses are simulated. "saved" and "failed" pick the value on the real timer list page. */
UIViewController *TIOGlassesLockPreviewController(NSString *fixture);
/* The commands the canned glasses of the last fixture were sent, in order (QUERY, SET_TIME, ...). */
NSArray<NSString *> *TIOGlassesLockPreviewSent(void);
#endif
