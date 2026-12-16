#import <UIKit/UIKit.h>
#import "BatteryInfo.h"
#import "TIOKitModel.h"
/* The "Battery" page (docs/battery-design.md §5): two gauges, the charge limit and the Health table; All readings behind it. */
UIViewController *TIOBatteryController(void);
/* Developer › Battery lab: the chip flags, the charge limit's details and report switch, the hold measurement, the battery
 * log and the raw values, as the Battery page had them. */
UIViewController *TIOBatteryLabController(void);
/* Replies (TBA:) are routed to the app's one battery link through this. */
BOOL TIOBatteryConsume(NSDictionary *event);
/* The charge limit's re-arm (O1, docs/battery-design.md section 9): the glasses keep the limit in RAM only, so the phone
 * sends its setting each time glasses connect (5 s after, once their capability bits are known) and each time the app
 * comes to the front with glasses connected that have not had it yet. Retries a refused or unanswered send 3 times,
 * 2 s apart. Sends nothing to glasses without TD_CAP_BATTERY_LIMIT. Also reads page 0 of each chip once per connection
 * for the Home card's levels (TIOBatteryLink readLevels), and again on a return to the app while none is known. */
void TIOChargeLimitStart(void);
void TIOBatteryLevelsStart(void);   /* the Home card's levels, read after a connection */
/* Posted on the main queue whenever the charge limit's state changes: a change sent or answered, a reply, a retry. */
FOUNDATION_EXPORT NSString *const TIOChargeLimitDidChangeNotification;
/* The Glasses page's Charge limit row: the chosen level ("80%" or "Off"), why it cannot be chosen now (no glasses connected, their
 * capability bits not read yet, or firmware without the limit; nil when it can), where the level is (TIOKitSaveState), why its last change did not reach
 * them, Retry, and the same list of levels the Battery page opens. Memory only, except the list's choice and Retry, which
 * send as the Battery page does. */
NSString *TIOChargeLimitValue(void);
NSString *TIOChargeLimitUnavailableReason(void);
TIOKitSaveState TIOChargeLimitSaveState(void);
NSString *TIOChargeLimitNote(void);
void TIOChargeLimitRetry(void);
UIViewController *TIOChargeLimitChoiceController(void);
/* What the phone already holds about the connected glasses' battery, for the glasses status card: each side's level as
 * the glasses show it (TIOBatteryCardLevels: the last readout, else a LEVEL word just read; both sides or none; -1 for
 * none) and, while the
 * glasses hold a charge limit, its state in words (nil otherwise), followed by "Last levels the glasses read" when the
 * levels are LIMIT words the glasses did not just read. Memory only: it sends nothing and starts no readout. */
/* lineTaken: the card shows another notice in place of this line (TIOBatteryCardLevelsForLine). */
void TIOBatteryCachedState(NSInteger *left,NSInteger *right,NSString **line,BOOL lineTaken);
#if TIO_UI_PREVIEW
/* fixture: the Battery page with @"ok" (both sides read, TMG19), @"tmg18" (TMG18 glasses: 4 pages, no hold), @"limit"
 * (TMG20 glasses holding both sides at 80 %), @"right-unreadable" (the right chip answers no register) or @"unsupported"
 * (glasses without the readout); Battery lab with @"holding" (TMG19 during a hold), @"recording" (the log on, one sample
 * taken) or @"lab" (as limit, the raw values open); All readings with @"readings" (as ok); @"limit-choice" (as limit,
 * with the level list open over the page; a navigation controller). The pages, link and codec are the real ones; only the
 * glasses are simulated. */
UIViewController *TIOBatteryPreviewController(NSString *fixture);
#endif
