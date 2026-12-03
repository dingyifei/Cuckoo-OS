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
