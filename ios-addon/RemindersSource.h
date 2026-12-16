#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// The only addon file that imports EventKit. It reads reminders into RemindersModel's plain dictionaries and writes one
// thing back: a reminder's completion. No entitlement is needed; the host app's Info.plist already carries
// NSRemindersFullAccessUsageDescription and NSRemindersUsageDescription (stock 1.0.21 and 1.0.37), and the addon runs
// inside the host, so it shares the host's grant. It asks for access only when called to, with the host's own string.
// Titles and list names are the owner's text: nothing here logs them.
typedef NS_ENUM(NSInteger,TIORemindersAccess){
    TIORemindersAccessNotDetermined=0,
    TIORemindersAccessDenied,
    TIORemindersAccessRestricted,
    TIORemindersAccessWriteOnly,   // iOS 17 and later: write-only reminders access cannot read; treated as no access
    TIORemindersAccessFull,
};
FOUNDATION_EXPORT TIORemindersAccess TIORemindersAuthorization(void);
// Asks once (iOS 17+: full access; iOS 16: the older request). `done` runs on the main queue.
FOUNDATION_EXPORT void TIORemindersRequestAccess(void (^done)(TIORemindersAccess access));
// The reminder lists, [{id, title}], for the picker. Empty without full access.
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIORemindersLists(void);
// The open reminders and those completed since the start of today, in the given lists (nil: every list), as
// RemindersModel dictionaries. `done` runs on the main queue; nil without full access, when EventKit could not read
// them, or when lists are given and none of them exists any more. Nil must never be taken for an empty list.
// everyList: the other lists are read too, and their reminders carry `unchosen`; none does when a given list no longer
// exists, as a full sync gives the lists new identifiers.
FOUNDATION_EXPORT void TIORemindersFetch(NSArray<NSString *> *_Nullable listIDs,BOOL everyList,void (^done)(NSArray<NSDictionary *> *_Nullable reminders));
// Sets one reminder's completion: found by its local id, else by its external id when exactly one reminder has it.
FOUNDATION_EXPORT BOOL TIORemindersSetCompleted(NSString *identifier,NSString *ext,BOOL completed);
// Posted on the main queue when EventKit reports a change to its store; the caller fetches again.
FOUNDATION_EXPORT NSNotificationName const TIORemindersDidChangeNotification;
FOUNDATION_EXPORT void TIORemindersObserveChanges(void);
NS_ASSUME_NONNULL_END
