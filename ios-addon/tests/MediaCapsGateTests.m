// TMG24 music from any app on a TMG23 (caps without TD_CAP_PHONE_MEDIA): the app's runtime (MediaRuntime.m, unchanged) says
// unsupported, the source stays unavailable and no TMS: request goes to the glasses, also with the switch stored on, on a
// reconnect and when the caps are learned only after the reconnect. With bit 15 the same runtime asks. The Music screen's
// "Music from any app" section is built from TIOMediaSupported() alone; MusicUI.m does not build on the host, so that
// rule is checked in its source text (argv[1]).
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "MediaSwitch.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "AppPresence.h"
#include "diagnostics.h"
#include "media_codec.h"
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- The app around the runtime ---------------------------------------------------------------------------------------------
NSString *const UIApplicationWillEnterForegroundNotification=@"UIApplicationWillEnterForegroundNotification";
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return UIBackgroundTaskInvalid;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
NSString *const TIOProtocolDeviceDidChangeNotification=@"TIOProtocolDeviceDidChange";
NSString *const TIOProtocolLinkDidChangeNotification=@"TIOProtocolLinkDidChange";
static NSString *Device;static TIOProtocolLink Link=TIOProtocolLinkUp;
static NSMutableArray<NSData *> *Sent;static NSUInteger Business15;
NSString *TIOProtocolDevice(void){return Device;}
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
BOOL TIOProtocolSendBusiness(NSInteger business,NSData *payload){if(business==15)Business15++;[Sent addObject:payload];return YES;}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
BOOL TIOAppPresenceAllows(NSInteger state){return YES;}
@implementation TIOAppPresence
- (instancetype)initWithCenter:(NSNotificationCenter *)center left:(void(^)(void))left back:(void(^)(void))back{return [super init];}
@end

// The glasses' caps as TDGlassesCaps() gives them: 0 until a status arrives. A refresh is answered by the next status.
static uint32_t Caps,CapsAfterRefresh;static NSUInteger Refreshes;
static void Spin(double seconds){[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];}
static void Post(NSString *name){[NSNotificationCenter.defaultCenter postNotificationName:name object:nil];}
static void Reconnect(NSString *peer){
 Link=TIOProtocolLinkDown;Post(TIOProtocolLinkDidChangeNotification);
 Device=nil;Post(TIOProtocolDeviceDidChangeNotification);
 Link=TIOProtocolLinkUp;Post(TIOProtocolLinkDidChangeNotification);
 Device=peer;Post(TIOProtocolDeviceDidChangeNotification);
}
static BOOL Carries(NSData *d,const char *tag){return [d rangeOfData:[NSData dataWithBytes:tag length:4] options:0 range:NSMakeRange(0,d.length)].location!=NSNotFound;}
static NSUInteger Requests(void){NSUInteger n=0;for(NSData *d in Sent)if(Carries(d,"TMS:")||Carries(d,"TMR:"))n++;return n;}

static void SectionRule(const char *path){
 NSString *src=[NSString stringWithContentsOfFile:@(path) encoding:NSUTF8StringEncoding error:nil];CHECK(src.length);
 // Exactly one place adds the section, and it is guarded by TIOMediaSupported().
 NSString *add=@"[list addObject:@(TMMusicSectionAnyApp)]";
 CHECK([src componentsSeparatedByString:add].count==2);
 CHECK([src containsString:[@"if (TIOMediaSupported()) " stringByAppendingString:add]]);
 // A change of support rebuilds the sections while the screen is open.
 CHECK([src containsString:@"TIOMediaSupported() != self.previousMediaSupported"]);
}

int main(int argc,char **argv){
 @autoreleasepool{
  CHECK(argc==2);SectionRule(argv[1]);
  Sent=[NSMutableArray new];
  NSUserDefaults *d=NSUserDefaults.standardUserDefaults;[d setBool:YES forKey:@"TurboMediaAnyAppV1"];   // the switch stored on
  const uint32_t tmg23=TD_CAPS_TMG20;   // TMG21 to TMG23 added no caps bit
  CHECK(!(tmg23&TD_CAP_PHONE_MEDIA)&&(TD_CAPS_TMG24&TD_CAP_PHONE_MEDIA));
  TIOMediaSetCapsSource(^uint32_t{return Caps;},^BOOL{Refreshes++;Caps=CapsAfterRefresh;return YES;});
  Device=@"peer-a";Caps=tmg23;
  TIOMediaStart();

  // TMG23, caps known: unsupported, no source, nothing asked: on start, on the Music screen opening, on a reconnect.
  CHECK(!TIOMediaSupported());CHECK(TIOMediaSwitchOn());CHECK(!TIOMediaSourceAvailable());
  TIOMediaRefresh();Spin(0.2);
  Reconnect(@"peer-a");Spin(5.5);   // the device-change path refreshes 5 s after a new peer
  Reconnect(@"peer-b");Spin(5.5);
  TIOMediaRefresh();Spin(0.2);
  CHECK(Sent.count==0&&Business15==0&&Requests()==0);CHECK(Refreshes==0);
  CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // TMG23, caps learned only after the reconnect: the runtime asks for a status once and still sends no request.
  Caps=0;CapsAfterRefresh=tmg23;
  Reconnect(@"peer-c");Spin(5.5);CHECK(Refreshes==1);Spin(4.5);   // the request would go 4 s after the refresh
  TIOMediaRefresh();Spin(0.2);   // within TDGlassesCapsRefreshSeconds: not asked again
  CHECK(Refreshes==1);CHECK(Sent.count==0&&Business15==0&&Requests()==0);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // TMG24 (bit 15): supported, and the same entry points send a TMS: query on business 15.
  Caps=TD_CAPS_TMG24;CHECK(TIOMediaSupported());
  TIOMediaRefresh();Spin(0.2);
  CHECK(Sent.count==1&&Business15==1&&Carries(Sent[0],"TMS:"));
  uint8_t raw[32];CHECK(tms_uncarrier(Sent[0].bytes,Sent[0].length,raw,false));
  [d removeObjectForKey:@"TurboMediaAnyAppV1"];
  printf("media-caps-gate: PASS (%u checks)\n",Checks);
 }
 return 0;
}
