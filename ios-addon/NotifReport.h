#import <Foundation/Foundation.h>
// What Developer > Notification counts shows and copies, made from TIONotifLedger's counters (NotifLedger.h). No UIKit, no
// state and no device: the same counters always give the same groups.
NS_ASSUME_NONNULL_BEGIN
// Notifications whose copy could be read: first-time content and repeats. What the page shows as Notifications.
FOUNDATION_EXPORT long long TIONotifReportTotal(NSDictionary<NSString *, NSNumber *> *counters);
// NO until a copy arrived, readable or not: the page then shows its empty state.
FOUNDATION_EXPORT BOOL TIONotifReportHasData(NSDictionary<NSString *, NSNumber *> *counters);
// The groups in page order, each {key, title, rows}; each row {key, title, value}, all texts localized. Every group and
// every row is always there, a zero included, so two looks at the page can be compared line by line. since: when counting
// started, shown in the phone's own date style; nil leaves that row out.
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIONotifReportGroups(NSDictionary<NSString *, NSNumber *> *counters, NSDate *_Nullable since);
// The lines the page lists under Latest, localized: the first eight of the ledger's recent arrivals, which are the newest.
// Each says how long it took, the app's identifier, the three lengths and what stood out, in the words of the rows above.
FOUNDATION_EXPORT NSArray<NSString *> *TIONotifReportLatest(NSArray<NSDictionary<NSString *, id> *> *recent);
// The text Copy counts puts on the clipboard: the two times (UTC) and every counter that is not 0, by its code name, one
// per line, sorted. Numbers only: no app id, no notification text, nothing that names the phone or the glasses.
FOUNDATION_EXPORT NSString *TIONotifReportText(NSDictionary<NSString *, NSNumber *> *counters, NSDate *_Nullable since, NSDate *now);
NS_ASSUME_NONNULL_END
