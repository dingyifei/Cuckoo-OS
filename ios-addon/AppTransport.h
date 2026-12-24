#import <Foundation/Foundation.h>
BOOL TAPIsScopedCall(NSString *method,NSDictionary *arguments);
@interface TAPFileTransport:NSObject
- (instancetype)initWithRoot:(NSURL *)root device:(NSString *)device
              currentDevice:(NSString *(^)(void))current
                       call:(BOOL(^)(NSString *,NSDictionary *,void(^)(id)))call;
// unsent: the file did not go out for certain (the call was never made, or RayNeo refused it), and its folder is gone again.
// With neither ok nor unsent RayNeo may still have the file, and its folder stays.
- (void)send:(NSData *)packet task:(NSString *)task submitted:(void(^)(BOOL ok,NSString *native,BOOL unsent))done;
- (void)cleanup:(NSString *)task;
@end
