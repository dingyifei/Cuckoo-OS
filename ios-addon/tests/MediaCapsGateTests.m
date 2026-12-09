// TMG24 music from any app on a TMG23 (caps without TD_CAP_PHONE_MEDIA): the app's runtime (MediaRuntime.m, unchanged) says
// unsupported, the source stays unavailable and no TMS: request goes to the glasses, also with the switch stored on and on
// reconnects, where the caps are learned again from a new status. With bit 15 the same runtime asks. The Music screen's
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

// The glasses' caps as TDGlassesCapsAfter() gives them: those of the current peer's last status when it arrived at or after
// `after`, else 0. A refresh is answered by a status with CapsAfterRefresh (none while it is 0).
static uint32_t StatusCaps,CapsAfterRefresh;static double StatusAt=-1;static NSString *StatusPeer;static NSUInteger Refreshes;
static void Status(uint32_t caps){StatusCaps=caps;StatusAt=NSProcessInfo.processInfo.systemUptime;StatusPeer=Device;}
static void Spin(double seconds){[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];}
// No fixed waits: the runtime's timers (5 s after a device change, 4 s after a caps refresh) are real dispatch_after timers,
// so a positive check waits for its condition (UNTIL, at most 30 s) and a negative check first waits for the end of the
// chain it is about: the caps refresh requested, then the change notification the runtime posts 4 s after it (ChainEnd).
static NSUInteger Changes,ChangesAtRefresh;
static void Until(BOOL(^cond)(void),const char *what,int line){
 NSDate *end=[NSDate dateWithTimeIntervalSinceNow:30];
 while(!cond()){if(end.timeIntervalSinceNow<0){fprintf(stderr,"FAIL %s:%d: timed out: %s\n",__FILE__,line,what);abort();}Spin(0.05);}
}
#define UNTIL(x) do { Checks++; Until(^BOOL{return (x);},#x,__LINE__); } while(0)
static void ChainEnd(void){NSUInteger at=ChangesAtRefresh;UNTIL(Changes>at);}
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
 // The footer: a failed query (the page opening) gets the neutral line, a failed SET the "did not confirm" one.
 CHECK([src containsString:@"[status[@\"op\"] isEqual:@(TMQ_QUERY)] ? @\"music.anyApp.queryFailed\" : @\"music.anyApp.failed\""]);
 // A change of support rebuilds the sections while the screen is open.
 CHECK([src containsString:@"TIOMediaSupported() != self.previousMediaSupported"]);
}

int main(int argc,char **argv){
 @autoreleasepool{
  CHECK(argc==2);SectionRule(argv[1]);
  Sent=[NSMutableArray new];
  // The switch stored on, in this process's argument domain: it is read before the app's own domain and is not shared on
  // disk, so another run of this binary (test.py in parallel) cannot change it under this one.
  NSUserDefaults *d=NSUserDefaults.standardUserDefaults;[d setVolatileDomain:@{@"TurboMediaAnyAppV1":@YES} forName:NSArgumentDomain];
  CHECK([d boolForKey:@"TurboMediaAnyAppV1"]);
  const uint32_t tmg23=TD_CAPS_TMG20;   // TMG21 to TMG23 added no caps bit
  CHECK(!(tmg23&TD_CAP_PHONE_MEDIA)&&(TD_CAPS_TMG24&TD_CAP_PHONE_MEDIA));
  TIOMediaSetCapsSource(^uint32_t(double after){return StatusAt>=0&&StatusAt>=after&&[StatusPeer isEqual:Device]?StatusCaps:0;},
                        ^BOOL{Refreshes++;ChangesAtRefresh=Changes;if(CapsAfterRefresh)Status(CapsAfterRefresh);return YES;});
  [NSNotificationCenter.defaultCenter addObserverForName:TIOMediaDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){Changes++;}];
  Device=@"peer-a";Status(tmg23);CapsAfterRefresh=tmg23;
  TIOMediaStart();

  // TMG23, caps known: unsupported, no source, nothing asked: on start, on the Music screen opening.
  CHECK(!TIOMediaSupported());CHECK(TIOMediaSwitchOn());CHECK(!TIOMediaSourceAvailable());
  TIOMediaRefresh();CHECK(Refreshes==0);
  CHECK(TIOMediaNowPlaying()==nil);(void)TIOMediaSwitchStatus();   // reading the page's values sends nothing either
  // Reconnects to the same and another peer: 5 s after the new peer the runtime asks for a status (the old one no longer
  // counts) and would send the switch query 4 s after that; the TMG23 status keeps it unsupported.
  Reconnect(@"peer-a");UNTIL(Refreshes==1);ChainEnd();
  Reconnect(@"peer-b");UNTIL(Refreshes==2);ChainEnd();
  TIOMediaRefresh();CHECK(Refreshes==2);   // a status of this link is known: not asked again
  CHECK(Sent.count==0&&Business15==0&&Requests()==0);
  CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // TMG23 with no status yet after a reconnect: asked once, nothing sent while unknown, nor once it arrives.
  CapsAfterRefresh=0;Reconnect(@"peer-c");UNTIL(Refreshes==3);ChainEnd();
  TIOMediaRefresh();CHECK(Refreshes==3);   // within TDGlassesCapsRefreshSeconds: not asked again
  Status(tmg23);TIOMediaRefresh();
  CHECK(Sent.count==0&&Business15==0&&Requests()==0);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // TMG24 (bit 15): supported, and the same entry points send a TMS: query on business 15.
  Status(TD_CAPS_TMG24);CHECK(TIOMediaSupported());
  TIOMediaRefresh();
  CHECK(Sent.count==1&&Business15==1&&Carries(Sent[0],"TMS:"));
  uint8_t raw[32];CHECK(tms_uncarrier(Sent[0].bytes,Sent[0].length,raw,false));
  printf("media-caps-gate: PASS (%u checks)\n",Checks);
 }
 return 0;
}
