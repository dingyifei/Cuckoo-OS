// The stock app's side for the tests of a host without features: stand-ins for the Flutter classes our senders look up by
// name, and for RayNeo's connection plugin, which counts every call that reaches it. The addon's own sources run unchanged.
#import <Foundation/Foundation.h>
#import "HostCompatibility.h"
#import "ProtocolContext.h"
#import "KnownForTests.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

static BOOL Features;   // yes: every feature, and nothing is asked first (TIOHostAsksFirst), the control; no: two names only, for the status question
static BOOL Gate;       // with Features: as on the phone, so glasses that aren't known get nothing (the gate in ProtocolContext.h)
static NSInteger Only=-1;   // with Features: this one feature and those two, nothing else
static NSInteger Without=-1;   // with Features: every feature but this one
BOOL TIOFeatureOn(TIOFeature f){return f==TIOFeature_base||f==TIOFeature_status||(Features&&(Only<0||f==Only)&&f!=Without);}
BOOL TIOHostAsksFirst(void){return !Features||Gate;}
NSString *TIOHostProfile(void){return TIOHostAsksFirst()?@"ios1037":nil;}   // Addon.m's; only a build that is no host asks nothing first

@interface FlutterMethodCall:NSObject
@property(nonatomic,copy) NSString *method;
@property(nonatomic,strong) id arguments;
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments;
@end
@implementation FlutterMethodCall
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments{FlutterMethodCall *c=[self new];c.method=method;c.arguments=arguments;return c;}
@end
@interface FlutterStandardTypedData:NSObject
@property(nonatomic,strong) NSData *data;
+ (instancetype)typedDataWithBytes:(NSData *)data;
@end
@implementation FlutterStandardTypedData
+ (instancetype)typedDataWithBytes:(NSData *)data{FlutterStandardTypedData *t=[self new];t.data=data;return t;}
@end

static NSMutableArray<NSString *> *Calls;   // "business 15" for a message, the file's name for a file
static NSMutableArray<NSData *> *Payloads;  // what each call carried
static NSString *const Peer=@"glasses-1";
@interface StockPlugin:NSObject
- (void)handleMethodCall:(FlutterMethodCall *)call result:(void(^)(id))result;
@end
@implementation StockPlugin
- (void)handleMethodCall:(FlutterMethodCall *)call result:(void(^)(id))result{
 NSDictionary *a=call.arguments;CHECK([a[@"deviceId"] isEqual:Peer]);
 if([call.method isEqual:@"rayneonet_sendFile"]){[Calls addObject:[a[@"filePath"] lastPathComponent]];[Payloads addObject:[NSData dataWithContentsOfFile:a[@"filePath"]]?:[NSData data]];}
 else{CHECK([call.method isEqual:@"rayneonet_sendMessage"]);[Calls addObject:[NSString stringWithFormat:@"business %@",a[@"businessId"]]];[Payloads addObject:[a[@"payload"] data]?:[NSData data]];}
 if(result)result(@{@"success":@YES,@"taskId":[NSString stringWithFormat:@"native-%lu",(unsigned long)Calls.count]});
}
@end
static StockPlugin *Plugin;
static NSDictionary *LinkEvent(BOOL up){return @{@"eventType":@"bleStateChanged",@"newState":up?@"connected":@"disconnected",@"device":@{@"id":Peer,@"isConnected":@(up)}};}
// The stock app connects and sends its first message, which the hook shows to ProtocolContext.
static void StockConnects(void){
 if(!Calls){Calls=[NSMutableArray new];Payloads=[NSMutableArray new];}
 if(!Plugin)Plugin=[StockPlugin new];
 TIOProtocolObserveLink(LinkEvent(YES));TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":Peer,@"businessId":@20});
 CHECK([TIOProtocolConnectedDevice() isEqual:Peer]&&TIOProtocolLinkState()==TIOProtocolLinkUp);
}
// The glasses answered a tapped question, or their entry goes: what the gate follows.
__unused static void Known(BOOL yes){if(yes)[TIOGlassesKnown.shared answered:Peer build:[@"" stringByPaddingToLength:64 withString:@"4" startingAtIndex:0] tapped:YES linkSeen:YES];else [TIOGlassesKnown.shared forget:Peer];}
static void Spin(double seconds){CFRunLoopRunInMode(kCFRunLoopDefaultMode,seconds,false);}
