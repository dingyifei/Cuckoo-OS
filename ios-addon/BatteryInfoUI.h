#import <UIKit/UIKit.h>
#import "BatteryInfo.h"
/* The "Battery" page (docs/battery-design.md §5). */
UIViewController *TIOBatteryController(void);
/* Replies (TBA:) are routed to the app's one battery link through this. */
BOOL TIOBatteryConsume(NSDictionary *event);
#if TIO_UI_PREVIEW
/* fixture: @"ok" (both sides read, TMG19), @"tmg18" (TMG18 glasses: 4 pages, no hold), @"holding" (TMG19 during a
 * hold), @"right-unreadable" (the right chip answers no register) or @"unsupported" (glasses without the readout). The page, link and codec are the real ones; only the glasses are simulated. */
UIViewController *TIOBatteryPreviewController(NSString *fixture);
#endif
