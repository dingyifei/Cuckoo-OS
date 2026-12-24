#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSURL * _Nullable TIOValidateEndpoint(NSString *input);
// Why TIOValidateEndpoint refuses an address: invalid (not a URL), scheme, host, login (user or password), query, fragment
// or path; nil exactly when it accepts it. The Custom model page names that rule under the field.
FOUNDATION_EXPORT NSString * _Nullable TIOEndpointProblem(NSString *input);
// What answers a voice turn the addon takes over, by the stored Answer with choice (0 RayNeo assistant, 1 test replies,
// 2 Custom model, 3 Apple on-device, 4 Hermes), as TIORequest runs it: the choice itself; Apple on-device for a Custom model
// or Hermes turn that is not set up when the Apple fallback is on and the model is available; or -1 when the turn gets only
// an error reply (one of the two not set up otherwise, Apple on-device while the model is not available). ready: what the
// stored choice needs is there, for Custom model TIOCustomModelProblem, for Hermes its address and key. A Hermes turn never
// goes to the Custom model.
FOUNDATION_EXPORT NSInteger TIOAnswerModeInEffect(NSInteger mode, BOOL ready, BOOL appleAvailable, BOOL appleFallback);
// Whether TIOAnswerModeInEffect's result depends on the Apple model being available: the stored choice is Apple on-device,
// or Custom model or Hermes is not set up and the Apple fallback is on. Asking loads the Apple module, so callers ask only then.
FOUNDATION_EXPORT BOOL TIOAnswerModeNeedsApple(NSInteger mode, BOOL ready, BOOL appleFallback);
// Test replies turned off: the choice it replaced when that choice still answers by itself, else the RayNeo assistant (0).
FOUNDATION_EXPORT NSInteger TIOAnswerModeAfterTestReplies(NSInteger before, BOOL ready, BOOL appleAvailable, BOOL appleFallback);
// Why a Custom model turn would stop before sending, by TIORequest's own test (a valid endpoint, a model name it can send,
// a key stored for that endpoint): @"unset" for the endpoint or model, @"noKey" for the key, nil when it can send.
FOUNDATION_EXPORT NSString * _Nullable TIOCustomModelProblem(NSString *endpoint, NSString *model, NSString *key);
// The line under Test search: how the test ended (the error, a reply with or without a web search) and, as the Developer
// test it replaced did, how many search requests the model made.
FOUNDATION_EXPORT NSString *TIOSearchTestResult(NSString * _Nullable error, NSUInteger searches, NSTimeInterval seconds);
FOUNDATION_EXPORT NSDictionary * _Nullable TIOChatRequest(NSString *model, NSString *question);
FOUNDATION_EXPORT NSString *TIOSystemPrompt(NSString *model);
FOUNDATION_EXPORT NSString *TIOScriptLanguage(NSString * _Nullable text, NSString * _Nullable fallback);
FOUNDATION_EXPORT NSString *TIOSanitizeAboutMe(NSString * _Nullable text);
FOUNDATION_EXPORT void TIOSetUserProfile(NSString * _Nullable aboutMe);
FOUNDATION_EXPORT NSString *TIOSystemPromptWithProfile(NSString *model, NSString * _Nullable aboutMe);
FOUNDATION_EXPORT NSDictionary * _Nullable TIOChatRequestWithHistory(NSString *model, NSString *question, NSArray<NSDictionary *> *history);

// Successful user/assistant pairs only, newest 50 messages. In-memory, no disk IO.
@interface TIOConversationHistory : NSObject
- (NSArray<NSDictionary *> *)snapshot;
// Without what was asked while Hermes was chosen, and without the answers that were given with such a turn in view. That was
// meant for the user's own server, so it goes to no other service.
- (NSArray<NSDictionary *> *)snapshotWithoutHermes;
- (void)appendQuestion:(NSString *)question answer:(NSString *)answer;
- (void)appendQuestion:(NSString *)question answer:(NSString *)answer hermes:(BOOL)hermes;
- (void)clear;
@end
FOUNDATION_EXPORT BOOL TIOIsEligibleChat(NSString *domain, NSString *intent, NSString *sub, BOOL offline, BOOL hasCommand);
// Empty previous output is valid: NSString hasPrefix:@"" returns NO.
FOUNDATION_EXPORT NSString * _Nullable TIOAppendDelta(NSString *previous, NSString *current);
FOUNDATION_EXPORT BOOL TIOIsVoiceExitCommand(NSString *text);

// Response EOF alone never closes a window. A separately observed waiting
// transition arms this gate. Tokens invalidate stale timers/results on speech.
@interface TIOIdleExitGate : NSObject
@property(nonatomic, readonly) NSUInteger token;
@property(nonatomic, readonly) NSTimeInterval deadline;
- (NSUInteger)beginTurn;
- (void)responseFinishedForToken:(NSUInteger)token;
- (BOOL)beginWaitingForToken:(NSUInteger)token atTime:(NSTimeInterval)now delay:(NSTimeInterval)delay;
- (BOOL)shouldExitForToken:(NSUInteger)token atTime:(NSTimeInterval)now;
- (void)cancel;
@end

// Bounded SSE parser. Never logs server payloads or credentials.
@interface TIOSSEParser : NSObject
@property(nonatomic, readonly) BOOL done;
@property(nonatomic, readonly) BOOL failed;
@property(nonatomic, readonly) NSString *answer;
- (BOOL)append:(NSData *)data;
@end

// Independent archive: no mutation of the official database. Only final texts.
@interface TIOTranscriptArchive : NSObject
- (instancetype)initWithDirectory:(NSURL *)directory;
- (BOOL)recordText:(NSString *)text round:(NSString *)round role:(NSString *)role at:(NSDate *)date error:(NSError **)error;
// Every text saved so far, oldest first, each with at, role and text. Empty when nothing was saved, nil when a file can't be read.
- (nullable NSArray<NSDictionary *> *)savedRows:(NSError **)error;
- (nullable NSArray<NSURL *> *)exportAt:(NSDate *)date error:(NSError **)error;
@end
// Writes a text into a new folder of its own under root, which is kept out of backups. nil: it can't be written, or root is a link.
FOUNDATION_EXPORT NSURL * _Nullable TIOSavePrivateNote(NSURL *root,NSString *name,NSString *text);
NS_ASSUME_NONNULL_END
