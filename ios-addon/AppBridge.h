#import <Foundation/Foundation.h>
@interface TAPPhoneBridge:NSObject
@property(nonatomic,readonly) NSString *note,*peer;
@property(nonatomic,readonly) NSDictionary *snapshot;
@property(nonatomic,readonly) BOOL busy,ready,needsReadback;
+ (instancetype)shared;
// The one the flash gate asks whether it is idle. With the apps feature on: the shared one. Off: the shared one if it was made before, else
// nil, which waits for nothing. So asking makes no bridge for a feature that is off, and one that is still busy is always asked.
+ (instancetype)askedForOTA;
- (void)query;
// User approval and the exact shown package/target precede mutation.
- (void)install:(NSDictionary *)package;
- (void)operate:(unsigned)op slot:(unsigned)slot expected:(NSDictionary *)target;
- (void)observe:(NSDictionary *)event;
@end
void TAPObserveEvent(NSDictionary *event);
