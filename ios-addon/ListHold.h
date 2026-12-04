#import <Foundation/Foundation.h>
#import "ListHoldRules.h"

NS_ASSUME_NONNULL_BEGIN

// The teleprompter list hold (C34; ListHoldRules.h has the rules). Main queue only.
//
// On each new glasses connection the verdict starts Unknown and the phone asks the glasses for their diagnostics status
// (TDGlassesCapsRefresh, the same read the lock and the charge limit make on connect), whose sample carries the build
// identity. Until that identity is read and is not TMG21's, the stock app's replies to the glasses' teleprompter list
// request, when the list has entries, are answered {"success": YES} without reaching the glasses; the chunks of the
// newest list are kept. Once the identity reads Safe, the kept chunks go to the glasses in the order they came and later
// replies pass straight through. With TMG21 on the glasses, or no identity at all (glasses with no Turbo diagnostics,
// the app in the background, a flash under way), they stay held for the whole connection, and the glasses show no
// teleprompter documents. Kept chunks are dropped when the glasses change or the link drops.

// Starts the connection observer. Call once on the main queue after the channel hook is installed.
FOUNDATION_EXPORT void TIOListHoldStart(void);

// From the channel hook, before the stock bridge sees the call. YES: the call was held and `reply` has been answered,
// so the caller must not forward it. `forward` later sends a kept call to the stock bridge through the flash guard
// again, with a reply that ignores its value.
FOUNDATION_EXPORT BOOL TIOListHoldIntercept(id call, id _Nullable reply, void (^forward)(id call));

// The connected glasses' verdict, or Unknown with no glasses.
FOUNDATION_EXPORT TIOListHoldVerdict TIOListHoldCurrentVerdict(void);
// A one-line notice while sends are being held for connected glasses, else nil.
FOUNDATION_EXPORT NSString *_Nullable TIOListHoldNotice(void);
// Counts for the load report and the wire log: held, released, passed, kept.
FOUNDATION_EXPORT NSDictionary *TIOListHoldStatus(void);

NS_ASSUME_NONNULL_END
