#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// Reminders on the glasses: the part that knows this phone (user defaults, EventKit through RemindersSource.h, the
// glasses link, the state file) around TIORemindersSync. Main queue only, except the three the channel hook calls.

// Once, after the channel hook is in. Nothing is stored at first, so it stays off until the page's switch is used.
FOUNDATION_EXPORT void TIORemindersStart(void);

// The page's facts (RemindersPage.h), read again now. `done` gets them at once without counts, then once more with them.
FOUNDATION_EXPORT void TIORemindersPageFacts(void (^done)(NSDictionary *facts));
FOUNDATION_EXPORT void TIORemindersSetList(NSString *list,BOOL on);
FOUNDATION_EXPORT void TIORemindersSetShown(BOOL on);      // the takeover
// The list goes back to the RayNeo app without an answer of the glasses. Only while the fact `silent` says YES; else nothing happens.
FOUNDATION_EXPORT void TIORemindersGiveBack(void);
FOUNDATION_EXPORT void TIORemindersSetDueOrder(BOOL due);
FOUNDATION_EXPORT NSString *_Nullable TIORemindersHubStatus(void);   // "On" or "Off"; nil where nothing can be taken over
// Library/Application Support/TurboIOPrivateAddon/reminders-state.json: written (kept out of backups) or, for nil, removed. Save's
// writer; a function of its own for the host test.
FOUNDATION_EXPORT void TIORemindersWriteStateFile(NSData *_Nullable data);
// Posted when what the page shows about the glasses may have changed.
FOUNDATION_EXPORT NSNotificationName const TIORemindersStatusDidChangeNotification;

// The channel hook (GlassesChannelHook.m), any thread.
// A call on its way to the glasses. YES: a to-do message of the RayNeo app stays here; it was answered as sent.
FOUNDATION_EXPORT BOOL TIORemindersHoldCall(id call,id _Nullable reply);
// YES while the call passing the hook is our own.
FOUNDATION_EXPORT BOOL TIORemindersIsSending(void);
// A messageReceived event from the glasses, its payload as NSData. YES: it stays from the RayNeo app.
FOUNDATION_EXPORT BOOL TIORemindersConsume(NSDictionary *event);
NS_ASSUME_NONNULL_END
