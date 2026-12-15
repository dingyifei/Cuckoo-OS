#import "MusicHTTP.h"
#include <stdint.h>
static const NSUInteger TMHTTPMaxBody=4*1024*1024;
static NSError *TMHTTPError(NSInteger code){return [NSError errorWithDomain:NSURLErrorDomain code:code userInfo:nil];}
@interface TMHTTPTransaction:NSObject
- (instancetype)initWithDone:(TMHTTPDone)done cancel:(dispatch_block_t)cancel;
- (BOOL)acceptResponse:(NSURLResponse *)response;
- (void)appendData:(NSData *)data;
- (void)finishWithError:(NSError *)error;
- (void)refuseRedirect;
- (NSUInteger)bufferedLength;
@end
@implementation TMHTTPTransaction{
 NSMutableData *_body;NSHTTPURLResponse *_response;TMHTTPDone _done;dispatch_block_t _cancel;BOOL _finished;NSUInteger _bufferedLengthAtFinish;
}
- (instancetype)initWithDone:(TMHTTPDone)done cancel:(dispatch_block_t)cancel{if((self=[super init])){_body=[NSMutableData data];_done=[done copy];_cancel=[cancel copy];}return self;}
- (void)finishOnceWithError:(NSError *)error{if(_finished)return;_finished=YES;NSError *e=error;if(!e&&!_response)e=TMHTTPError(NSURLErrorBadServerResponse);NSData *data=e?nil:_body;_bufferedLengthAtFinish=_body.length;NSHTTPURLResponse *response=_response;TMHTTPDone done=_done;_done=nil;_cancel=nil;_body=nil;dispatch_async(dispatch_get_main_queue(),^{if(done)done(data,response,e);});}
- (void)abortWithError:(NSError *)error{if(_finished)return;dispatch_block_t cancel=_cancel;[self finishOnceWithError:error];if(cancel)cancel();}
- (BOOL)acceptResponse:(NSURLResponse *)response{if(_finished)return NO;if(![response isKindOfClass:NSHTTPURLResponse.class]){[self abortWithError:TMHTTPError(NSURLErrorBadServerResponse)];return NO;}if(response.expectedContentLength>=0&&(uint64_t)response.expectedContentLength>TMHTTPMaxBody){[self abortWithError:TMHTTPError(NSURLErrorDataLengthExceedsMaximum)];return NO;}_response=(id)response;return YES;}
- (void)appendData:(NSData *)data{if(_finished||!data.length)return;if(data.length>TMHTTPMaxBody-_body.length){[self abortWithError:TMHTTPError(NSURLErrorDataLengthExceedsMaximum)];return;}[_body appendData:data];}
- (void)finishWithError:(NSError *)error{[self finishOnceWithError:error];}
- (NSUInteger)bufferedLength{return _body?_body.length:_bufferedLengthAtFinish;}
- (void)refuseRedirect{[self abortWithError:TMHTTPError(NSURLErrorHTTPTooManyRedirects)];}
@end
@interface TMHTTPDelegate:NSObject<NSURLSessionDataDelegate>
- (void)registerTransaction:(TMHTTPTransaction *)transaction forTask:(NSURLSessionTask *)task;
@end
@implementation TMHTTPDelegate{NSMutableDictionary<NSNumber *,TMHTTPTransaction *> *_transactions;dispatch_queue_t _stateQueue;}
- (instancetype)init{if((self=[super init])){_transactions=[NSMutableDictionary new];_stateQueue=dispatch_queue_create("io.turboio.http.state",DISPATCH_QUEUE_SERIAL);}return self;}
- (NSNumber *)key:(NSURLSessionTask *)task{return @(task.taskIdentifier);}
- (void)registerTransaction:(TMHTTPTransaction *)transaction forTask:(NSURLSessionTask *)task{dispatch_sync(_stateQueue,^{self->_transactions[[self key:task]]=transaction;});}
- (TMHTTPTransaction *)transactionForTask:(NSURLSessionTask *)task{__block TMHTTPTransaction *tx;dispatch_sync(_stateQueue,^{tx=self->_transactions[[self key:task]];});return tx;}
- (void)removeTransactionForTask:(NSURLSessionTask *)task{dispatch_sync(_stateQueue,^{[self->_transactions removeObjectForKey:[self key:task]];});}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler{[[self transactionForTask:task] refuseRedirect];completionHandler(nil);}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler{TMHTTPTransaction *tx=[self transactionForTask:task];completionHandler(tx&&[tx acceptResponse:response]?NSURLSessionResponseAllow:NSURLSessionResponseCancel);}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data{[[self transactionForTask:task] appendData:data];}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error{TMHTTPTransaction *tx=[self transactionForTask:task];[tx finishWithError:error];[self removeTransactionForTask:task];}
@end
TMHTTP TMDefaultHTTP(void){static NSURLSession *session;static TMHTTPDelegate *delegate;static dispatch_once_t once;dispatch_once(&once,^{NSURLSessionConfiguration *c=NSURLSessionConfiguration.ephemeralSessionConfiguration;c.HTTPShouldSetCookies=NO;c.HTTPCookieStorage=nil;c.URLCache=nil;c.timeoutIntervalForRequest=15;c.timeoutIntervalForResource=30;delegate=[TMHTTPDelegate new];session=[NSURLSession sessionWithConfiguration:c delegate:delegate delegateQueue:NSOperationQueue.mainQueue];});return ^(NSURLRequest *request,TMHTTPDone done){NSURLSessionDataTask *task=[session dataTaskWithRequest:request];TMHTTPTransaction *tx=[[TMHTTPTransaction alloc]initWithDone:done cancel:^{[task cancel];}];[delegate registerTransaction:tx forTask:task];[task resume];};}
