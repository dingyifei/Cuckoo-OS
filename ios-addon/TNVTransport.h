#import "NativeNavigation.h"
BOOL TNVIsScopedCall(NSString *,NSDictionary *);
@interface TNVTransport:NSObject
- (instancetype)initWithRoot:(NSURL *)root device:(NSString *)device currentDevice:(NSString *(^)(void))current call:(BOOL(^)(NSString *,NSDictionary *,void(^)(id)))call;
- (void)send:(NSData *)packet task:(NSString *)task submitted:(TNVSubmitted)done;
- (void)cleanup:(NSString *)task;
// Every file result of RayNeo's comes here, on the main thread. The folder of a file that one of these transports sent goes with its own final
// result, delivered or failed, also when its session or transport is long gone. A file without a result keeps its folder until the next app launch.
+ (void)fileResult:(NSDictionary *)event;
@end
