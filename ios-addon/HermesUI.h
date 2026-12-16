// The pages of Hermes: Settings › Hermes with its connection form. What they do to the assistant goes through
// the host, which Addon.m fills; the client is the assistant's own.
#import <UIKit/UIKit.h>
#import "HermesClient.h"

NS_ASSUME_NONNULL_BEGIN
@interface TIOHermesHost : NSObject
@property(nonatomic) TIOHermesClient *client;
@property(nonatomic,copy) NSURL * _Nullable (^address)(void);              // as saved
@property(nonatomic,copy) NSString *(^key)(NSURL *base);                   // the key saved for an address, "" without one
@property(nonatomic,copy) NSDictionary<NSString *,NSString *> * _Nullable (^save)(NSString *address, NSString *key);   // nil, or the errors by field
@property(nonatomic,copy) BOOL (^remove)(void);                            // NO: the Keychain kept the key and nothing was removed
@property(nonatomic,copy) BOOL (^chosen)(void);                            // Answer with is on Hermes
@property(nonatomic,copy) void (^choose)(BOOL on);                         // on, or back to the RayNeo assistant
@end

FOUNDATION_EXPORT UIViewController *TIOHermesController(TIOHermesHost *host);
NS_ASSUME_NONNULL_END
