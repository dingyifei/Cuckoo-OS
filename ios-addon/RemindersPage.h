#import <Foundation/Foundation.h>
#import "RemindersSource.h"
NS_ASSUME_NONNULL_BEGIN
// What the Reminders page shows, as plain data: RemindersUI.m draws it, the host test reads it. Counts and list names
// only; a reminder's title never reaches this page.
//
// Facts (every key optional but access):
//   access   NSNumber, TIORemindersAccess
//   lists    [{id, title, on}], the reminder lists and whether each is chosen
//   counts   {open, done, dropped, untitled, bytes, messages}, NSNumbers (TIORemindersCounts); nil while they are read
//   failed   NSNumber BOOL: the reminders could not be read
//   gone     NSNumber BOOL: lists were chosen and iOS knows none of them any more (TIORemindersListsGone)
//   mode     NSNumber, TIORemindersMode; absent where nothing can be taken over (no switch then)
//   busy, link  NSNumber BOOL: a push is under way; glasses are there to take one
//   silent   NSNumber BOOL: switched off, but the glasses left the user's question without an answer, as RayNeo's own firmware does
//   lastSent NSDate of the last list that went to glasses that answered
//   due      NSNumber BOOL: due-date order
//
// Sections in order: {id, title, footer, rows}. A row is {id, kind, title, value?, detail?, on?, list?}; kind is
//   "value"   text only
//   "switch"  on, and for a list its identifier under list
//   "action"  a command
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIORemindersPageSections(NSDictionary *facts);
// The numbers of a plan (TIORemindersPlanInOrder) and of the messages that would carry it.
FOUNDATION_EXPORT NSDictionary *TIORemindersCounts(NSDictionary *plan);
// The page's (i).
FOUNDATION_EXPORT NSString *TIORemindersPageInfo(void);

// The lists to read. Nothing stored: every list (nil). After the first change only the stored ones count, so a list made
// later, or one iOS gives a new identifier, stays off the glasses until it is chosen.
FOUNDATION_EXPORT NSArray<NSString *> *_Nullable TIORemindersChosenLists(id _Nullable stored);
// Lists were chosen and none of them is among the lists there are. Their reminders count as not readable, not as none.
FOUNDATION_EXPORT BOOL TIORemindersListsGone(id _Nullable stored,NSArray<NSDictionary *> *lists);
// The value to store after one list was switched, given every list there is.
FOUNDATION_EXPORT NSArray<NSString *> *TIORemindersListsAfter(id _Nullable stored,NSArray<NSDictionary *> *lists,NSString *list,BOOL on);

// At most this many open reminders are sent: every change sends the whole list again, and the glasses' dashboard shows 18.
FOUNDATION_EXPORT const NSUInteger TIORemindersSendCap;       // 100
// One message's JSON is at most this long.
FOUNDATION_EXPORT const NSUInteger TIORemindersMessageBudget; // 8192
NS_ASSUME_NONNULL_END
