// Carries out what HermesTurn decides for each question: the requests to Hermes' Runs API over one URL session, the
// waiting, and the run ids that outlive the app. The key is asked for at every request and kept nowhere here. Main queue
// only.
#import "HermesWire.h"

NS_ASSUME_NONNULL_BEGIN
@class TIOHermesTask;
// While the turn is open: new text in answer (show 0), or one or more of the machine's Show actions. After the one that
// ends the turn (TIOHermesEndsTurn), and after stop, nothing more comes.
typedef void (^TIOHermesUpdate)(TIOHermesTask *task, unsigned show, TIOHermesProblem problem);

// What -tasks, -answers or a task's wants hold has changed. The object is the client.
FOUNDATION_EXPORT NSNotificationName const TIOHermesDidChangeNotification;

// One question and its run.
@interface TIOHermesTask : NSObject
@property(nonatomic,readonly,nullable) NSString *question;   // in memory only: nil for a run found after a restart
@property(nonatomic,readonly) NSDate *asked;
@property(nonatomic,readonly,nullable) NSString *ident;      // the run id, once there is one
@property(nonatomic,readonly) TIOHermesProblem problem;      // how it ended; TIOHermesNoProblem also while it runs or after a stop
@property(nonatomic,readonly) TIOHermesProblem why;          // in Waiting: why Hermes did not take the question the last time
@property(nonatomic,readonly,nullable) TIOHermesNews *wants; // the permission Hermes waits for, with command and detail
// Gives or refuses that permission, this once. line: the string key of what went wrong, nil when Hermes has the answer.
- (void)allow:(BOOL)allow done:(void (^)(NSString * _Nullable line))done;
@property(nonatomic,readonly) TIOHermesAnswer *answer;   // also filled after the turn is over
@property(nonatomic,readonly) TIOHermesPhase phase;
- (void)stop;                                            // the answer is not wanted any more, with or without an open turn; deletes a kept question
@end

@interface TIOHermesClient : NSObject
// store: where the conversation name and the run ids are. address: TIOHermesBase's, or nil without one. key: the key kept
// for that address. Without a valid pair nothing is sent.
- (instancetype)initWithStore:(NSUserDefaults *)store address:(NSURL * _Nullable (^)(void))address key:(NSString * _Nullable (^)(NSURL *base))key;
// Where questions are kept that Hermes can't take now. nil: none is kept.
@property(nonatomic,copy,nullable) NSURL *waitingFile;
// After the turn is over: the machine's Notify actions.
@property(nonatomic,copy,nullable) void (^notify)(TIOHermesTask *task, unsigned notify, TIOHermesProblem problem);
@property(nonatomic,readonly) NSArray<TIOHermesTask *> *tasks;   // every run that has not ended, the oldest first
// The last 25 that ended with an answer, or in the background, the newest first. In memory only.
@property(nonatomic,readonly) NSArray<TIOHermesTask *> *answers;
- (void)clearAnswers;
// nil for a question that cannot be sent: no valid address and key, or no text. update is never called from inside ask.
- (nullable TIOHermesTask *)ask:(NSString *)question update:(TIOHermesUpdate)update;
// Once, when the app starts: goes on with the runs and the questions that were stored. Without any it sends nothing.
- (void)restore;
// The app is in front, or a page of Hermes is: the kept questions go out now.
- (void)tryWaiting;
- (void)forgetWaiting;
// Another key for the same address. Hermes knows the starts of one key only, so a question that may have arrived under the old
// one could be asked twice under the new: it is given up, with a notification.
- (void)keyChanged;
// The next question starts another conversation. Hermes keeps the old one.
- (void)newConversation;
// Remove, or another address: each run that may still work gets one stop with the key it was started with, and nothing of
// them is followed up or stored any longer.
- (void)forgetAllWithKey:(nullable NSString *)key;
// Test connection: one question to what was typed, before anything is saved. TIOHermesNoProblem: a Hermes the client can use.
- (void)testAddress:(NSURL *)base key:(NSString *)key done:(void (^)(TIOHermesProblem problem))done;
// For tests: the machine's times, the clock (seconds, going on while the phone sleeps) and the timer.
@property(nonatomic) TIOHermesRules rules;
@property(nonatomic,copy) double (^clock)(void);
@property(nonatomic,copy) void (^after)(double seconds, dispatch_block_t work);
#if TIO_UI_PREVIEW
// A made-up task for the preview: in the background, or ended with an answer or a problem. Nothing is asked of any server.
- (void)previewTask:(NSString *)question wants:(nullable TIOHermesNews *)wants answer:(nullable NSString *)answer problem:(TIOHermesProblem)problem;
- (void)previewWaiting:(NSString *)question;   // and a made-up question that waits to be sent
#endif
@end

// The start of a text on one line: at most limit characters, then …
FOUNDATION_EXPORT NSString *TIOHermesExcerpt(NSString *text, NSUInteger limit);
// The notification for one of the machine's Notify actions: title and body, in the app's language. An answer that comes ten
// minutes after its question or later names the time of the question, never its words. The first 100 characters
// of the answer are the most it says; a permission question says nothing of what Hermes wants, since it can be read on the
// lock screen and on the glasses.
FOUNDATION_EXPORT NSDictionary<NSString *,NSString *> *TIOHermesNotice(TIOHermesTask *task, unsigned notify, TIOHermesProblem problem);
NS_ASSUME_NONNULL_END
