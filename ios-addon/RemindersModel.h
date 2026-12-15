#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// Apple Reminders as the truth of the glasses' to-do list, as pure functions. The EventKit side (RemindersSource.m)
// hands over plain dictionaries; nothing here touches EventKit, a file, a hook or the link.
//
// A reminder dictionary, as RemindersSource builds it:
//   id         calendarItemIdentifier (required, non-empty)
//   ext        calendarItemExternalIdentifier ("" when EventKit has none)
//   title      NSString
//   completed  BOOL (NSNumber)
//   completedAt, due, created, modified   NSDate, each optional
//   priority   0 none, 1 (highest) ... 9 (lowest), EventKit's scale; 1 to 4 is "high", and only that is important
//   occurrence only when it repeats: the date it stands at (TIORemindersOccurrence). Completing it moves it on to the next.
//
// The glasses' limits the plan keeps (stock 1.0.6.11, surveys 03 and 06a with their checks): at most 999 open to-dos
// (more are dropped silently on the glasses), a stored title of at most 800 bytes, no due time, no repeat rule, no
// list, no notes. eventID is read with strtoull, so any decimal up to 2^64-1 parses; the plan uses 53 bits so the ID
// also survives a double in any JSON reader on the way.

FOUNDATION_EXPORT const NSUInteger TIORemindersOpenCap;   // 999
FOUNDATION_EXPORT const NSUInteger TIORemindersDoneCap;   // reminders completed today, sent as done so a tick stays visible

// The eventID of a key: the low 53 bits of SHA-256("tio-reminder:" + key), never 0.
FOUNDATION_EXPORT unsigned long long TIORemindersEventID(NSString *key);

// The date of a repeating reminder, from its due date's components: "yyyy-MM-dd HH:mm", "" without a due date.
FOUNDATION_EXPORT NSString *TIORemindersOccurrence(NSDateComponents *_Nullable due);

// The title the glasses get: control characters and line breaks become spaces, runs of spaces become one, the ends
// are trimmed, and the text is cut on a composed-character boundary at 200 characters, 240 UTF-16 units or 800 bytes
// of UTF-8, whichever comes first (the firmware clamps raw bytes and could split a character). Nil when nothing is left.
FOUNDATION_EXPORT NSString *_Nullable TIORemindersClampTitle(NSString *title);

// The rows for one full push, in display order: open reminders by due date (none last), then priority (none last),
// then creation, at most openCap (0 means TIORemindersOpenCap, more than that is lowered to it); then the reminders
// completed since the start of `now`'s day in `calendar`, newest first, at most TIORemindersDoneCap. Older completed
// reminders are left out. Returns:
//   rows         TIOTodoRowBody dictionaries
//   map          wireId (decimal string) -> {id, ext, occurrence if it repeats}, for writing a tick back; ext is "" when
//                another reminder has the same one, so it can never lead to the wrong reminder
//   open, done   counts sent; dropped (open over the cap), untitled, invalid, collisions (counts left out)
//   fingerprint  SHA-256 hex of the rows; day  "yyyy-MM-dd" of `now` in `calendar`
//   order        "stable" or "due" (TIORemindersPlanInOrder)
FOUNDATION_EXPORT NSDictionary *TIORemindersPlan(NSArray<NSDictionary *> *reminders,NSDate *now,NSCalendar *calendar,NSUInteger openCap);

// The order the lens shows. The glasses draw open rows important first, then by ascending eventID, whatever order a
// push sends (emulator run 50-reminders-design-emu-todo, REMINDERS.md section 4), and the dashboard keeps only the
// first 18 of them (stock 1.0.6.11 DashboardManager). The user picks one of two (owner decision 2026-12-14, "make it a
// toggle"; phone setting TIORemindersOrderSettingKey, default stable):
//   Stable  each reminder keeps its hashed eventID (TIORemindersEventID) from push to push. A tick from any earlier
//           push still finds its reminder. The lens order is the IDs' order, which looks random.
//   Due     row i of a push (the display order above: open by due date, then done) gets (chunkId << 11) | (i + 1), so
//           the lens follows due date (important rows still first: the glasses' rule). Every push hands out new IDs;
//           a tick on the previous push's IDs still resolves through the state's prev map, an older one is unknown
//           (nil: push again), and no ID ever names a second reminder. The rows, counts and map keys follow the IDs;
//           the fingerprint covers the rank alone, so a new chunkId with the same reminders does not ask for a push.
// A flip changes the fingerprint, so the next check pushes the whole list once (and a type 7 for the done rows the
// glasses keep, TIORemindersStaleDone, as for any push).
typedef NS_ENUM(NSUInteger,TIORemindersOrder){TIORemindersOrderStable=0,TIORemindersOrderDue=1};
FOUNDATION_EXPORT NSString *const TIORemindersOrderSettingKey;               // the phone setting's key: "TIORemindersOrder"
// The stored setting's value, "due" or "stable"; anything else, including nothing stored, is Stable.
FOUNDATION_EXPORT TIORemindersOrder TIORemindersOrderFromSetting(id _Nullable value);
FOUNDATION_EXPORT NSString *TIORemindersOrderSettingValue(TIORemindersOrder order);
// TIORemindersPlan in either order. Due order needs the chunkId the push will use (1 to 2^31-1, TIORemindersNextChunk);
// Stable ignores it. Nil for Due with chunkId 0 or above 2^31-1, or for an unknown order.
FOUNDATION_EXPORT NSDictionary *_Nullable TIORemindersPlanInOrder(NSArray<NSDictionary *> *reminders,NSDate *now,NSCalendar *calendar,
                                                                  NSUInteger openCap,TIORemindersOrder order,uint32_t chunkId);

// What a glasses tick asks of Reminders. `tick` is TIOTodoPhysicalStatus's dictionary, `map` the merged map of the
// last pushes (TIORemindersStateMap), `byID` the current reminders keyed by id.
//   {id, ext, completed}  the reminder to write
//   @{}                   the reminder already has that state: nothing to write
//   nil                   the ID is not ours, the reminder is gone, or it repeats and that date is past: push the list again
FOUNDATION_EXPORT NSDictionary *_Nullable TIORemindersTickWrite(NSDictionary *tick,NSDictionary *map,NSDictionary *byID);

// Ticks made on the glasses while the phone was away, from a type 16 reply (TIOTodoQueryReply's dictionary). A row the
// glasses hold as done, with an offline time later than the reminder's last change on the phone, completes that
// reminder. Nothing else in the reply changes Reminders: an open row for a completed reminder, a missing row or an
// unknown row is the phone's to correct with the next push. Times in milliseconds or seconds are both read (a value
// of 10^11 or more is taken as milliseconds). A repeating reminder that has moved on to another date is left alone.
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIORemindersOfflineWrites(NSDictionary *reply,NSDictionary *map,NSDictionary *byID);

// Done rows a full push would leave on the glasses. A type 6 does not only carry the list: the glasses append back
// every row they hold as done that is absent from the batch, when that row has an offline time or while their
// keepForPage flag is set (stock 1.0.6.11, survey 06a A2 and its check). So a reminder ticked offline and then deleted
// on the phone, or one completed before today, would come back as a done row and stay. keepForPage cannot be seen from
// the phone, so every done row of the reply that `plan` does not carry counts, with or without an offline time and
// whoever sent it. Open rows do not: the type 6 drops them. Returns their eventIDs as NSNumbers, ascending and unique,
// for TIOTodoDeleteBodies (type 7, which erases by ID whatever the status) right after the push. `reply` is
// TIOTodoQueryReply's dictionary with the items of every batch of one answer; `plan` is the TIORemindersPlan pushed,
// taken after TIORemindersOfflineWrites was applied (a ticked reminder is then a done-today row the plan carries).
FOUNDATION_EXPORT NSArray<NSNumber *> *TIORemindersStaleDone(NSDictionary *reply,NSDictionary *plan);

// The addon's sync state, stored as a small JSON file in the app's own Library: version 1, the last pushed fingerprint
// and day, the last chunkId, the map of the last push and of the one before it (a late tick on an older ID still
// maps). No titles. Decode returns nil for anything malformed or oversized; the caller then starts from nothing.
FOUNDATION_EXPORT NSData *_Nullable TIORemindersStateEncode(NSDictionary *state);
FOUNDATION_EXPORT NSDictionary *_Nullable TIORemindersStateDecode(NSData *data);
FOUNDATION_EXPORT NSDictionary *TIORemindersStateAfterPush(NSDictionary *_Nullable state,NSDictionary *plan,uint32_t chunkId);
FOUNDATION_EXPORT NSDictionary *TIORemindersStateMap(NSDictionary *_Nullable state);
// The chunkId for the next push: one more than the last, wrapping from 2^31-1 to 1.
FOUNDATION_EXPORT uint32_t TIORemindersNextChunk(NSDictionary *_Nullable state);
// Push when the link came up (the stock app or a reboot may have replaced the list), when the rows changed, or on the
// first look of a new day (completed-today rows must go).
FOUNDATION_EXPORT BOOL TIORemindersNeedsPush(NSDictionary *_Nullable state,NSDictionary *plan,BOOL linkCameUp);
NS_ASSUME_NONNULL_END
