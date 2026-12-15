#import <Foundation/Foundation.h>
typedef void(^TMHTTPDone)(NSData *body,NSHTTPURLResponse *response,NSError *error);
typedef void(^TMHTTP)(NSURLRequest *request,TMHTTPDone done);
FOUNDATION_EXPORT TMHTTP TMDefaultHTTP(void);
