#import <Foundation/Foundation.h>
#include <stdint.h>
// Main-queue only. The clock is monotonic seconds; send reports submission, not ACK.
@interface TIOLanguageFlagLink : NSObject
@property(nonatomic,readonly) BOOL busy;
@property(nonatomic,readonly) NSDictionary *status;
// Called when status[@"state"] changes. It can run inside -status, so whoever shows the state reloads it later, not from here.
@property(nonatomic,copy) void(^changed)(void);
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send;
- (void)pushLanguage:(uint8_t)lang;
// Explicit user retry; automatic pushes keep their existing suppression.
- (void)syncLanguage:(uint8_t)lang;
- (BOOL)consume:(NSDictionary *)event;
// Drops in-flight and queued values. A later explicit push is a new attempt.
- (void)cancel;
@end
BOOL TIOLanguageFlagIsReply(NSDictionary *);
BOOL TIOLanguageFlagConsume(NSDictionary *);
void TIOLanguageFlagStart(void);
NSDictionary *TIOLanguageFlagStatus(void);
// Posted on the main queue, after the fact, when the link's state changes: a confirmation, a send, a refusal, a cancel.
FOUNDATION_EXPORT NSNotificationName const TIOLanguageFlagDidChangeNotification;

void TIOLanguageFlagSync(void);

// Which language each pair of glasses says its pages use, kept over a restart: a status answer comes some seconds after the connection.
@interface TIOGlassesLanguageStore : NSObject
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
- (NSString *)languageOf:(NSString *)pair;   // TIOLangEnglish, TIOLangChinese, or nil: not known
- (BOOL)knowsAny;                            // the language of at least one pair is kept
// An accepted status answer of the pair. Only the source "RayNeo's language" (TLG_SOURCE_GLASSES) names a language to follow; anything
// else, as from firmware that follows this app's language, deletes what was kept.
- (void)answered:(NSString *)pair language:(NSNumber *)language source:(NSNumber *)source;
// RayNeo AI tells the glasses a language. Only glasses that already said they follow it are changed.
- (void)rayNeoSent:(NSString *)lang pair:(NSString *)pair;
@end
// RayNeo AI's own message that sets the language of the glasses, as a call to its plugin: en or zh, with the pair it goes to. Anything
// else, our own messages too, is nil.
NSString *TIORayNeoLanguageChange(NSString *method,NSDictionary *args,NSString **pair);
// Every call that goes to the glasses, on the main thread (GlassesChannelHook.m). It reads that one message and changes no call.
void TIOLanguageFlagObserveCall(id plugin,NSString *method,NSDictionary *args);
// Whether the glasses use the language RayNeo AI sets for them, for the line on the Language page. Until a pair is in use after the app's
// start, the language kept of any pair says it; TIOGlassesOwnLanguage() is still nil then. Main thread.
BOOL TIOGlassesFollowRayNeo(void);
