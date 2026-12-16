#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// Reminders on the glasses: the part that knows this phone (user defaults, EventKit through RemindersSource.h). Main
// queue only.

// The page's facts (RemindersPage.h), read again now. `done` gets them at once without counts, then once more with them.
FOUNDATION_EXPORT void TIORemindersPageFacts(void (^done)(NSDictionary *facts));
FOUNDATION_EXPORT void TIORemindersSetList(NSString *list,BOOL on);
NS_ASSUME_NONNULL_END
