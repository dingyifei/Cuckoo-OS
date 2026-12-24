#import <Foundation/Foundation.h>
#import "RemindersModel.h"
NS_ASSUME_NONNULL_BEGIN
// Apple Reminders in the place of the RayNeo app's to-do list on the glasses: which messages that takes over, and the
// order in which the list goes out. Foundation only; RemindersRuntime.m supplies EventKit, the link, the clock and the
// file, the host test supplies fakes. Main queue only, except where a property is atomic.

// ---- Which messages ----
// Whether a to-do message of the RayNeo app stays on the phone while Reminders owns the list. To-dos: one (type 2), the
// list (6), both lists at once (8, which the app is not known to send), a delete that names to-dos only (7), the to-do
// source's state (9) and a question that covers to-dos (15). The calendar shares the business and passes: 1, 3, 5, and
// 7, 9 and 15 that are about it. A delete that names both passes: the app's to-dos are not on the glasses then, so their
// IDs match nothing.
FOUNDATION_EXPORT BOOL TIORemindersHoldsStockSend(NSData *payload);

// What a message from the glasses is. Everything but Pass is kept from the RayNeo app: it would take ticks for IDs it
// never sent, or merge the reminders into its own list.
typedef NS_ENUM(NSInteger,TIORemindersEvent){
    TIORemindersEventPass=0,   // not about to-dos, or the answer to a question of the app's own
    TIORemindersEventTick,     // type 4
    TIORemindersEventReply,    // type 16, the answer to our question
    TIORemindersEventReceipt,  // type 14 for our delete
    TIORemindersEventDrop,     // about to-dos, and nobody asked
};
// asked: our question (type 15) waits for its answer. deleting: the chunkId of our last delete, 0 for none.
FOUNDATION_EXPORT TIORemindersEvent TIORemindersEventOf(NSData *payload,BOOL asked,uint32_t deleting);

// ---- The sequence ----
typedef NS_ENUM(NSInteger,TIORemindersMode){
    TIORemindersModeOff=0,   // the RayNeo app owns the list; nothing here runs
    TIORemindersModeOn,
    TIORemindersModeClearing // switched off, but the reminders are still on the glasses: ticks made there are written to
                             // Reminders, then the rows go, and only then may the RayNeo app talk about to-dos again, so
                             // it never reads them back into its own list
};

// One push: the reminders are read; when the rows or the day changed, or the link came up, or a tick named no reminder,
// the glasses are asked for their list (type 15), the rows ticked there without the phone are completed in Reminders,
// and then the glasses get ours (type 6, one or more messages) and a delete (type 7)
// for the done rows they would keep on their own. A question without an answer is asked three times; then the list goes
// out without the delete, and once more at the next look. Changes during a push start another one after it. Anything that fails leaves the glasses as
// they are and is tried again: after a while, at the next link, and at every later change.
@interface TIORemindersSync : NSObject
- (instancetype)initWithMode:(TIORemindersMode)mode NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

// Set all of these before the first call.
@property(nonatomic,copy) BOOL (^ready)(void);                 // glasses connected and nothing else (a firmware update) has the link
@property(nonatomic,copy) BOOL (^send)(NSData *payload);       // one business 22 message; NO when it did not go out
@property(nonatomic,copy) void (^fetch)(BOOL everyList,void (^done)(NSArray<NSDictionary *> *_Nullable reminders));   // everyList: the others too, marked `unchosen`; nil: could not be read
@property(nonatomic,copy) BOOL (^complete)(NSString *ident,NSString *ext,BOOL completed);
@property(nonatomic,copy) TIORemindersOrder (^order)(void);
@property(nonatomic,copy) NSDate *(^now)(void);
@property(nonatomic,copy) NSCalendar *(^calendar)(void);
@property(nonatomic,copy) void (^after)(NSTimeInterval seconds,dispatch_block_t block);
@property(nonatomic,copy) void (^save)(TIORemindersMode mode,NSDictionary *_Nullable state);   // state nil: forget it
@property(nonatomic,copy) void (^changed)(void);               // anything the page shows
@property(nonatomic,copy,nullable) NSDictionary *state;        // TIORemindersStateDecode's, as last saved

@property(atomic,readonly) TIORemindersMode mode;
@property(atomic,readonly) BOOL asked;
@property(atomic,readonly) uint32_t deleting;
@property(nonatomic,readonly) BOOL busy;
@property(nonatomic,readonly) BOOL unread;                     // the last look at the reminders failed
@property(nonatomic,readonly,nullable) NSDate *lastSent;       // the last list that went to glasses that answered; nil after one that did not

- (void)turnOn;
- (void)turnOff;
- (void)giveBack;                               // Clearing for glasses that no longer take our messages: off at once, the rest as it is
- (void)linkCameUp;
- (void)linkWentDown;
- (void)check;                                  // the reminders, the lists, the order or the day may have changed
- (void)glassesSent:(TIORemindersEvent)kind payload:(NSData *)payload tick:(nullable NSDictionary *)tick;   // tick: TIOTodoPhysicalStatus
@end
NS_ASSUME_NONNULL_END
