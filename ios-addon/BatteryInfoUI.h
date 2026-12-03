#import <UIKit/UIKit.h>
#import "BatteryInfo.h"
/* The "Battery" page (docs/battery-design.md §5). */
UIViewController *TIOBatteryController(void);
/* Replies (TBA:) are routed to the app's one battery link through this. */
BOOL TIOBatteryConsume(NSDictionary *event);
/* The charge limit's re-arm (O1, docs/battery-design.md section 9): the glasses keep the limit in RAM only, so the phone
 * sends its setting each time glasses connect (5 s after, once their capability bits are known) and each time the app
 * comes to the front with glasses connected that have not had it yet. Retries a refused or unanswered send 3 times,
 * 2 s apart. Sends nothing to glasses without TD_CAP_BATTERY_LIMIT. */
void TIOChargeLimitStart(void);
/* What the phone already holds about the connected glasses' battery, for the glasses status card: each side's level as
 * the glasses show it (from the last charge limit reply, else from the last readout; -1 when neither read that side) and,
 * while the glasses hold a charge limit, its state in words (nil otherwise). Memory only: it sends nothing and starts no
 * readout. */
void TIOBatteryCachedState(NSInteger *left,NSInteger *right,NSString **line);
#if TIO_UI_PREVIEW
/* fixture: @"ok" (both sides read, TMG19), @"tmg18" (TMG18 glasses: 4 pages, no hold), @"holding" (TMG19 during a
 * hold), @"limit" (TMG20 glasses holding both sides at 80 %), @"right-unreadable" (the right chip answers no register) or
 * @"unsupported" (glasses without the readout). The page, link and codec are the real ones; only the glasses are simulated. */
UIViewController *TIOBatteryPreviewController(NSString *fixture);
#endif
