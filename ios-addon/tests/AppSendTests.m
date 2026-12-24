// What becomes of a command to the glasses' app slots (AppBridge.m and AppTransport.m, unchanged) by RayNeo's answer: its folder, and whether
// it holds a firmware update back (needsReadback). A command that was never sent, that RayNeo refused, or a query that failed leaves neither.
// One whose result is unknown (no answer in 60 s, an answer that says nothing, a call that threw, other glasses in between) leaves both.
// The 60 s are test.py's seam: dispatch_after is TIOTestAfter here.
#import <UIKit/UIKit.h>
#import "AppBridge.h"
#import "ExperimentalOTAFlash.h"
#import "FeatureList.h"
#import "ProtocolContext.h"
#include <stdio.h>
#include <stdlib.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#__VA_ARGS__);abort();} } while(0)
static NSString *Home,*Peer=@"glasses";static id Plugin;
NSString *TIOTestHome(void){return Home;}
BOOL TIOFeatureOn(TIOFeature f){return YES;}
NSString *TIOProtocolDevice(void){return Peer;} id TIOProtocolPlugin(TIOFeature f){return Plugin;}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return UIBackgroundTaskInvalid;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
static dispatch_block_t Minute;   // the bridge's last 60 s timer
void TIOTestAfter(dispatch_time_t when,dispatch_queue_t queue,dispatch_block_t block){Minute=[block copy];}

// RayNeo's side: the last call, and the answer it gives at once (none: Answer stays nil and the call is only kept).
@interface FlutterMethodCall:NSObject
@property NSString *method;@property NSDictionary *arguments;
+ (instancetype)methodCallWithMethodName:(NSString *)m arguments:(NSDictionary *)a;
@end
@implementation FlutterMethodCall
+ (instancetype)methodCallWithMethodName:(NSString *)m arguments:(NSDictionary *)a{FlutterMethodCall *c=[self new];c.method=m;c.arguments=a;return c;}
@end
@interface FlutterError:NSObject
@end
@implementation FlutterError
@end
static unsigned Calls;static NSDictionary *Args;static void(^Result)(id);static id(^Answer)(void);static BOOL Throws;
@interface FakePlugin:NSObject
@end
@implementation FakePlugin
- (void)handleMethodCall:(FlutterMethodCall *)c result:(void(^)(id))r{
 Calls++;Args=c.arguments;Result=r;CHECK([c.method isEqual:@"rayneonet_sendFile"]&&[NSFileManager.defaultManager fileExistsAtPath:Args[@"filePath"]]);
 if(Throws)[NSException raise:@"fixture" format:@"x"];if(Answer)r(Answer());
}
@end
static void Pump(void){__block BOOL done=NO;dispatch_async(dispatch_get_main_queue(),^{done=YES;});while(!done)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.01]];}   // everything queued before it has run
static NSString *Root(void){return [Home stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/AppsTAP1"];}
static NSUInteger Kept(void){return [NSFileManager.defaultManager contentsOfDirectoryAtPath:Root() error:nil].count;}
static BOOL Mine(void){return [NSFileManager.defaultManager fileExistsAtPath:Args[@"filePath"]];}   // the last call's file
static id Yes(void){return @{@"success":@YES,@"taskId":[@"n-" stringByAppendingString:Args[@"taskId"]]};}
static void Share(NSString *type){[TAPPhoneBridge.shared observe:@{@"eventType":type,@"role":@"sender",@"device":@{@"id":Peer},@"taskId":Yes()[@"taskId"],@"fileName":@"turbo-app.tax"}];}
static void P32(uint8_t *p,uint32_t v){for(int i=0;i<4;i++)p[i]=v>>(8*i);}
static void Reply(void){   // the glasses' receipt for the last call: one app, "demo", in slot 0
 NSData *sent=[NSData dataWithContentsOfFile:Args[@"filePath"]];uint8_t b[376]={0};memcpy(b,"TAR1",4);b[6]=b[7]=255;memcpy(b+8,(const uint8_t *)sent.bytes+8,4);P32(b+12,9);memcpy(b+16,b+8,4);P32(b+20,376);
 uint8_t *s=b+24;s[0]=1;s[1]=4;s[2]=4;s[4]=1;s[6]=12;P32(s+8,1);memcpy(s+16,"demo",4);memcpy(s+40,"Demo",4);
 NSMutableString *hex=[NSMutableString new];for(int i=0;i<376;i++)[hex appendFormat:@"%02x",b[i]];
 NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_app_v1",@"payload":@{@"data":hex}} options:0 error:nil];
 uint8_t head[]={8,1,16,6,26,(uint8_t)(json.length&127)|128,(uint8_t)(json.length>>7)};NSMutableData *d=[NSMutableData dataWithBytes:head length:sizeof head];[d appendData:json];
 [TAPPhoneBridge.shared observe:@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":d}}];
}
static void Good(void){Answer=^{return Yes();};NSUInteger before=Kept();unsigned calls=Calls;[TAPPhoneBridge.shared query];Pump();Reply();Share(@"fileShareSuccess");CHECK(Calls==calls+1&&TAPPhoneBridge.shared.ready&&!TAPPhoneBridge.shared.needsReadback&&!Mine()&&Kept()==before);}
static void Stop(void){TAPPhoneBridge *b=TAPPhoneBridge.shared;[b operate:4 slot:0 expected:b.snapshot[@"slots"][0]];Pump();}

int main(void){@autoreleasepool{
 NSFileManager *fm=NSFileManager.defaultManager;Home=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"app-send-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 // 1. 32 folders of earlier runs, the limit: the first query goes out, and they are gone. Anything else in there stays.
 for(int i=0;i<32;i++){NSString *d=[Root() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];CHECK([fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil]&&[@"x" writeToFile:[d stringByAppendingPathComponent:@"turbo-app.tax"] atomically:NO encoding:NSUTF8StringEncoding error:nil]);}
 CHECK([fm createDirectoryAtPath:[Root() stringByAppendingPathComponent:@"notes"] withIntermediateDirectories:NO attributes:nil error:nil]);
 TAPPhoneBridge *b=TAPPhoneBridge.shared;Plugin=[FakePlugin new];[b query];Pump();CHECK(Calls==1&&b.busy&&Mine()&&Kept()==2);
 // 2. No answer in 60 s: unknown. The file stays and an update waits, until a query succeeds; that takes only its own folder along.
 NSString *late=Args[@"filePath"];void(^lateResult)(id)=Result;Minute();CHECK(!b.busy&&b.needsReadback&&Mine());
 Good();CHECK([fm fileExistsAtPath:late]&&Kept()==2);
 // Other glasses, and back: a new transport for the same folder, which clears nothing of this run.
 Peer=@"other";Good();Peer=@"glasses";Good();CHECK([fm fileExistsAtPath:late]&&Kept()==2);
 // 3. Refused by RayNeo: 33 times in one run nothing is left, no update waits, and the next one goes out.
 for(int i=0;i<33;i++){Answer=i%2?^id{return [FlutterError new];}:^id{return @{@"success":@NO};};unsigned calls=Calls;[b query];CHECK(b.busy);Pump();CHECK(Calls==calls+1&&!b.busy&&!b.ready&&!b.needsReadback&&!Mine()&&Kept()==2);}
 Good();
 // Never called, for RayNeo's part was not there.
 Plugin=nil;unsigned calls=Calls;[b query];Pump();CHECK(Calls==calls&&!b.busy&&!b.needsReadback&&Kept()==2&&![b.note containsString:@"未知"]);Plugin=[FakePlugin new];
 // Taken, and then the transfer failed: before RayNeo's number is known, and after.
 Answer=^{return Yes();};[b query];Share(@"fileShareFailed");Pump();CHECK(!b.busy&&!b.needsReadback&&!Mine()&&Kept()==2);
 [b query];Pump();CHECK(b.busy&&Mine());Share(@"fileShareFailed");CHECK(!b.busy&&!b.needsReadback&&!Mine()&&Kept()==2);
 // 4. The answers that say nothing, and a call that threw: unknown. A refusal after that does not make it known; a good query does.
 NSArray *open=@[^id{return nil;},^id{return NSNull.null;},^id{return @{@"success":@YES};},^id{return @{};},^id{return @"no";}];NSUInteger kept=Kept();
 for(NSUInteger i=0;i<=open.count;i++){
  Throws=i==open.count;Answer=Throws?nil:open[i];[b query];Pump();CHECK(!b.busy&&b.needsReadback&&Mine()&&Kept()==++kept);Throws=NO;
  Answer=^id{return @{@"success":@NO};};[b query];Pump();CHECK(!b.busy&&b.needsReadback&&!Mine()&&Kept()==kept);
  Good();
 }
 // The connection changes while one is out: unknown.
 Answer=^{return Yes();};[b query];Pump();Peer=@"other";Share(@"fileShareFailed");CHECK(!b.busy&&b.needsReadback&&Mine()&&Kept()==++kept);Peer=@"glasses";Good();
 // A refusal that comes after the 60 s takes the folder along; the update still waits for a query.
 Answer=nil;[b query];Pump();Minute();CHECK(b.needsReadback&&Mine());Result(@{@"success":@NO});Pump();CHECK(b.needsReadback&&!Mine()&&Kept()==kept);Good();
 // 5. A command that changes something: refused leaves nothing; a failed transfer takes the folder along, and the update waits for a query.
 Answer=^id{return @{@"success":@NO};};Stop();CHECK(!b.busy&&!b.needsReadback&&!Mine()&&Kept()==kept);Good();
 Answer=^{return Yes();};Stop();CHECK(b.busy&&Mine());Share(@"fileShareFailed");CHECK(!b.busy&&b.needsReadback&&!Mine()&&Kept()==kept);Good();
 Stop();Minute();CHECK(b.needsReadback&&Mine()&&Kept()==++kept);
 // The first unknown one is still there.
 CHECK([fm fileExistsAtPath:late]);lateResult(nil);
 [fm removeItemAtPath:Home error:nil];puts("PASS app sends: what was refused or never sent leaves no folder and holds no update back, an unknown result does both");
}return 0;}
