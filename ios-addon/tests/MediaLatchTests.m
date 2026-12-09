// TMG24 music from any app: TD_CAP_PHONE_MEDIA latched for the current peer and link (MediaRuntime.m). A status sample's caps
// read 0 once it is older than TDGlassesCapsFreshSeconds; the song must not drop then. The latch is set only by a status with
// the bit that arrived after the last clear, and cleared by a link drop, a device change, another peer and a fresh status
// without the bit, so glasses that come back as TMG23 (a rollback) are never sent a TMS: request.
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

// ---- The app around the runtime (as MediaCapsGateTests.m) -------------------------------------------------------------------
NSString *const UIApplicationWillEnterForegroundNotification=@"UIApplicationWillEnterForegroundNotification";
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return UIBackgroundTaskInvalid;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
NSString *const TIOProtocolDeviceDidChangeNotification=@"TIOProtocolDeviceDidChange";
NSString *const TIOProtocolLinkDidChangeNotification=@"TIOProtocolLinkDidChange";
static NSString *Device;static TIOProtocolLink Link=TIOProtocolLinkUp;static NSMutableArray<NSData *> *Sent;
NSString *TIOProtocolDevice(void){return Device;}
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
BOOL TIOProtocolSendBusiness(NSInteger business,NSData *payload){[Sent addObject:payload];return YES;}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
BOOL TIOAppPresenceAllows(NSInteger state){return YES;}
@implementation TIOAppPresence
- (instancetype)initWithCenter:(NSNotificationCenter *)center left:(void(^)(void))left back:(void(^)(void))back{return [super init];}
@end

// The diagnostics status as TDGlassesCapsAfter() reads it: the last status of the current peer, while fresh, when it arrived
// at or after `after`. Stale models TDGlassesCapsFreshSeconds passing. A refresh is answered with RefreshCaps (0: no answer).
static uint32_t StatusCaps,RefreshCaps;static double StatusAt=-1;static NSString *StatusPeer;static BOOL Stale;static NSUInteger Refreshes;
static void Status(uint32_t caps){StatusCaps=caps;StatusAt=NSProcessInfo.processInfo.systemUptime;StatusPeer=Device;Stale=NO;}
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
static void SetLink(TIOProtocolLink l){Link=l;Post(TIOProtocolLinkDidChangeNotification);}
static void SetDevice(NSString *peer){Device=peer;Post(TIOProtocolDeviceDidChangeNotification);}
static NSUInteger Requests(void){NSUInteger n=0;NSData *tag=[NSData dataWithBytes:"TMS:" length:4];for(NSData *d in Sent)if([d rangeOfData:tag options:0 range:NSMakeRange(0,d.length)].location!=NSNotFound)n++;return n;}
static NSDictionary *MediaEvent(const TMNRecord *r){
 uint8_t raw[32],pb[200];CHECK(tmn_encode(raw,r));size_t n=tmn_uplink(pb,sizeof pb,raw);CHECK(n);
 return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Device,@"payload":[NSData dataWithBytes:pb length:n]}};
}
static void Play(uint32_t generation){
 TMNRecord t={0};t.kind=TMN_TRACK;t.pages=1;t.generation=generation;t.duration_ms=200000;CHECK(TIOMediaConsume(MediaEvent(&t)));
 TMNRecord s={0};s.kind=TMN_STATE;s.pages=1;s.generation=generation;s.play=TMN_PLAY_PLAYING;s.rate100=100;CHECK(TIOMediaConsume(MediaEvent(&s)));
}

int main(void){
 @autoreleasepool{
  Sent=[NSMutableArray new];
  // The switch stored on, in this process's argument domain: it is read before the app's own domain and is not shared on
  // disk, so another run of this binary (test.py in parallel) cannot change it under this one.
  NSUserDefaults *d=NSUserDefaults.standardUserDefaults;[d setVolatileDomain:@{@"TurboMediaAnyAppV1":@YES} forName:NSArgumentDomain];
  CHECK([d boolForKey:@"TurboMediaAnyAppV1"]);
  const uint32_t tmg23=TD_CAPS_TMG20,tmg24=TD_CAPS_TMG24;
  TIOMediaSetCapsSource(^uint32_t(double after){return !Stale&&StatusAt>=0&&StatusAt>=after&&[StatusPeer isEqual:Device]?StatusCaps:0;},
                        ^BOOL{Refreshes++;ChangesAtRefresh=Changes;if(RefreshCaps)Status(RefreshCaps);return YES;});
  [NSNotificationCenter.defaultCenter addObserverForName:TIOMediaDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){Changes++;}];
  Device=@"peer-a";TIOMediaStart();
  CHECK(!TIOMediaSupported());   // no status yet

  // 1. The stale sample: a TMG24 status, a song, then the sample ages out. The bit, the source and the song stay.
  Status(tmg24);CHECK(TIOMediaSupported()&&TIOMediaSourceAvailable());
  Play(5);CHECK(TIOMediaNowPlaying()!=nil);
  Stale=YES;CHECK(TIOMediaSupported()&&TIOMediaSourceAvailable());
  Play(6);CHECK(TIOMediaNowPlaying()!=nil&&[TIOMediaNowPlaying()[@"generation"]isEqual:@6]);
  Spin(0.2);CHECK(TIOMediaSupported()&&TIOMediaSourceAvailable()&&TIOMediaNowPlaying()!=nil);   // after the posted change

  // 2. A fresh status without the bit (same peer, same link) clears it at once.
  Status(tmg23);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());
  Stale=YES;CHECK(!TIOMediaSupported());   // and an aged-out sample brings nothing back
  Status(tmg24);CHECK(TIOMediaSupported());

  // 3. A link drop clears it; the TMG24 sample from before the drop is still fresh but no longer counts after the link is
  // back. The Music page's refresh asks for a status (no answer here) and sends no request; a new status sets it again.
  NSUInteger refreshes=Refreshes;
  SetLink(TIOProtocolLinkDown);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable()&&TIOMediaNowPlaying()==nil);
  SetLink(TIOProtocolLinkUp);CHECK(!TIOMediaSupported());
  TIOMediaRefresh();CHECK(Refreshes==refreshes+1);ChainEnd();   // the query would go 4 s after the refresh
  CHECK(Sent.count==0&&!TIOMediaSupported());
  Status(tmg24);CHECK(TIOMediaSupported());

  // 4. A device change clears it: another peer, and back to the first one with its old sample still fresh.
  refreshes=Refreshes;
  SetDevice(@"peer-b");CHECK(!TIOMediaSupported());
  UNTIL(Refreshes==refreshes+1);ChainEnd();   // the device-change refresh (stored on), unanswered
  SetDevice(@"peer-a");CHECK(!TIOMediaSupported());
  UNTIL(Refreshes==refreshes+2);ChainEnd();
  CHECK(Sent.count==0&&!TIOMediaSupported());
  Status(tmg24);CHECK(TIOMediaSupported());
  // Away and back with no read in between: the device-change notifications alone clear it.
  refreshes=Refreshes;SetDevice(@"peer-b");SetDevice(@"peer-a");CHECK(!TIOMediaSupported());
  UNTIL(Refreshes==refreshes+1);ChainEnd();CHECK(Sent.count==0);   // one refresh: the later peer's
  Status(tmg24);CHECK(TIOMediaSupported());

  // 5. Another peer without a notification (TIOProtocolDevice() moved on): cleared on the next read, and the first peer's
  // old sample does not count when it comes back.
  Device=@"peer-b";CHECK(!TIOMediaSupported());
  Device=@"peer-a";CHECK(!TIOMediaSupported());
  Status(tmg24);CHECK(TIOMediaSupported());

  // 6. Rollback: the glasses were TMG24 (latched, switch stored on), drop, come back as TMG23 within the fresh window of the
  // old sample. Reconnect, the device-change refresh and the Music page's refresh send no TMS: request.
  SetLink(TIOProtocolLinkDown);SetDevice(nil);RefreshCaps=tmg23;
  refreshes=Refreshes;SetLink(TIOProtocolLinkUp);SetDevice(@"peer-a");CHECK(!TIOMediaSupported());
  UNTIL(Refreshes==refreshes+1);ChainEnd();
  TIOMediaRefresh();CHECK(Refreshes==refreshes+1);   // answered: not asked again
  CHECK(Sent.count==0&&Requests()==0);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // 7. The same reconnect to glasses that are still TMG24: the switch query goes out once the new status says so.
  RefreshCaps=tmg24;SetLink(TIOProtocolLinkDown);SetDevice(nil);SetLink(TIOProtocolLinkUp);SetDevice(@"peer-a");
  UNTIL(TIOMediaSupported()&&Sent.count==1);CHECK(Requests()==1);
  printf("media-latch: PASS (%u checks)\n",Checks);
 }
 return 0;
}
