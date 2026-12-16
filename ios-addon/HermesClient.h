// Carries out what HermesTurn decides for each question: the requests to Hermes' Runs API over one URL session, the
// waiting, and the run ids that outlive the app. The key is asked for at every request and kept nowhere here. Main queue
// only.
#import "HermesWire.h"

NS_ASSUME_NONNULL_BEGIN
@class TIOHermesTask;
// While the turn is open: new text in answer (show 0), or one or more of the machine's Show actions. After the one that
// ends the turn (TIOHermesEndsTurn), and after stop, nothing more comes.
typedef void (^TIOHermesUpdate)(TIOHermesTask *task, unsigned show, TIOHermesProblem problem);

// One question and its run.
@interface TIOHermesTask : NSObject
@property(nonatomic,readonly) TIOHermesAnswer *answer;   // also filled after the turn is over
@property(nonatomic,readonly) TIOHermesPhase phase;
- (void)stop;                                            // the answer is not wanted any more, with or without an open turn
@end

@interface TIOHermesClient : NSObject
// store: where the conversation name and the run ids are. address: TIOHermesBase's, or nil without one. key: the key kept
// for that address. Without a valid pair nothing is sent.
- (instancetype)initWithStore:(NSUserDefaults *)store address:(NSURL * _Nullable (^)(void))address key:(NSString * _Nullable (^)(NSURL *base))key;
// After the turn is over: the machine's Notify actions.
@property(nonatomic,copy,nullable) void (^notify)(TIOHermesTask *task, unsigned notify, TIOHermesProblem problem);
@property(nonatomic,readonly) NSArray<TIOHermesTask *> *tasks;   // every run that has not ended, the oldest first
// nil for a question that cannot be sent: no valid address and key, or no text. update is never called from inside ask.
- (nullable TIOHermesTask *)ask:(NSString *)question update:(TIOHermesUpdate)update;
// Once, when the app starts: goes on with the runs that were stored. Without any it sends nothing.
- (void)restore;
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
@end
NS_ASSUME_NONNULL_END
