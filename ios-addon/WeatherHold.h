#import <Foundation/Foundation.h>
#import "WeatherHoldRules.h"

NS_ASSUME_NONNULL_BEGIN

// The weather and clock hold (C34; WeatherHoldRules.h has the rules). Main queue only.
//
// On each new glasses connection the verdict starts Unknown and the phone asks the glasses for their diagnostics status
// (TDGlassesCapsRefresh, the same read the lock and the charge limit make on connect), whose sample carries the build
// identity. Until that identity is read and is not TMG21's, the stock app's three business-15 weather and clock sends
// are answered {"success": YES} without reaching the glasses; the newest call of each command is kept. Once the
// identity reads Safe, the kept calls go to the glasses in the order they came and later ones pass straight through.
// With TMG21 on the glasses, or no identity at all (glasses with no Turbo diagnostics, the app in the background, a
// flash under way), they stay held for the whole connection. Kept calls are dropped when the glasses change.

// Starts the connection observer. Call once on the main queue after the channel hook is installed.
FOUNDATION_EXPORT void TIOWeatherHoldStart(void);

// From the channel hook, before the stock bridge sees the call. YES: the call was held and `reply` has been answered,
// so the caller must not forward it. `forward` later sends a kept call to the stock bridge through the flash guard
// again, with a reply that ignores its value.
FOUNDATION_EXPORT BOOL TIOWeatherHoldIntercept(id call, id _Nullable reply, void (^forward)(id call));

// The connected glasses' verdict, or Unknown with no glasses.
FOUNDATION_EXPORT TIOWeatherHoldVerdict TIOWeatherHoldCurrentVerdict(void);
// A one-line notice while sends are being held for connected glasses, else nil.
FOUNDATION_EXPORT NSString *_Nullable TIOWeatherHoldNotice(void);
// Counts for the load report and the wire log: held, released, passed.
FOUNDATION_EXPORT NSDictionary *TIOWeatherHoldStatus(void);

NS_ASSUME_NONNULL_END
