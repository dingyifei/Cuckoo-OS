// The app around MediaRuntime.m for its host tests (MediaCapsGateTests.m, MediaLatchTests.m): the protocol, OTA and
// presence hooks, a diagnostics status model behind the caps source, and virtual time. The runtime's timers go through
// TIOMediaSetTimeSource, so a test advances the clock and runs every due timer in order (Advance): no wall-clock waits.
// The copy of the switch that C37 stored is NO in the process's argument domain for the whole run (parallel runs of the same binary
// cannot change it): the app keeps no copy and must never read it. TMG25's remote commands (TMQ1 op 3, MediaRemote.m) are kept in
// RemoteSent, apart from the switch's and the counters' records in Sent, so the switch tests count what they always counted;
// Business15 counts both.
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

NSString *const UIApplicationWillEnterForegroundNotification=@"UIApplicationWillEnterForegroundNotification";
NSString *const UIApplicationDidBecomeActiveNotification=@"UIApplicationDidBecomeActiveNotification";
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return UIBackgroundTaskInvalid;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
NSString *const TIOProtocolDeviceDidChangeNotification=@"TIOProtocolDeviceDidChange";
NSString *const TIOProtocolLinkDidChangeNotification=@"TIOProtocolLinkDidChange";
static NSString *Device;static TIOProtocolLink Link=TIOProtocolLinkUp;
static double VNow=1000;   // virtual time (below)
static NSMutableArray<NSData *> *Sent;static NSMutableArray<NSNumber *> *SentAt;static NSUInteger Business15;   // SentAt: VNow of each Sent
static NSMutableArray<NSData *> *RemoteSent;static NSMutableArray<NSNumber *> *RemoteSentAt;   // op 3 records and their VNow
static BOOL RefuseSend;   // the transport refuses (nothing recorded)
static BOOL IsRemote(NSData *d){uint8_t raw[32];TMQCommand q;return tms_uncarrier(d.bytes,d.length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_REMOTE;}
NSString *TIOProtocolDevice(void){return Device;}
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
BOOL TIOProtocolSendBusiness(TIOFeature feature,NSInteger business,NSData *payload){
 if(RefuseSend)return NO;
 if(business==15)Business15++;
 if(IsRemote(payload)){[RemoteSent addObject:payload];[RemoteSentAt addObject:@(VNow)];}else{[Sent addObject:payload];[SentAt addObject:@(VNow)];}
 return YES;
}
static int OTAStage;   // a firmware stage in progress (non-zero) keeps status asks and counter reads off
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@(OTAStage)};}
static BOOL Away;   // the app in the background: the switch link and the counter reads refuse, the remote link does not
BOOL TIOAppPresenceAllows(NSInteger state){return !Away;}
@implementation TIOAppPresence
- (instancetype)initWithCenter:(NSNotificationCenter *)center left:(void(^)(void))left back:(void(^)(void))back{return [super init];}
@end

// ---- Virtual time ----------------------------------------------------------------------------------------------------------
static NSMutableArray<NSArray *> *Timers;   // [due, block], in the order set
static void Drain(void){for(int i=0;i<8;i++)CFRunLoopRunInMode(kCFRunLoopDefaultMode,0,true);}   // posted changes (dispatch_async)
static void Advance(double seconds){
 double end=VNow+seconds;Drain();
 for(;;){
  NSUInteger best=NSNotFound;double due=0;
  for(NSUInteger i=0;i<Timers.count;i++){double t=[Timers[i][0]doubleValue];if(t<=end&&(best==NSNotFound||t<due)){best=i;due=t;}}
  if(best==NSNotFound)break;
  dispatch_block_t b=Timers[best][1];[Timers removeObjectAtIndex:best];if(due>VNow)VNow=due;b();Drain();
 }
 VNow=end;Drain();
}

// ---- The diagnostics status, as TDGlassesCapsAfter() and TDGlassesCapsRefresh() give it ------------------------------------
// Caps of the current peer's last status when it arrived at or after `after` and is fresh, else 0. A refresh is answered at
// once with RefreshCaps (0: no answer); Refusing makes it refuse to start (the app not active). Asks are recorded.
static uint32_t StatusCaps,RefreshCaps;static double StatusAt=-1;static NSString *StatusPeer;static BOOL Stale,Refusing;
static NSMutableArray<NSNumber *> *Asks;
static void Status(uint32_t caps){StatusCaps=caps;StatusAt=VNow;StatusPeer=Device;Stale=NO;}
static NSUInteger Changes;
static void HarnessStart(void){
 Sent=[NSMutableArray new];SentAt=[NSMutableArray new];RemoteSent=[NSMutableArray new];RemoteSentAt=[NSMutableArray new];Timers=[NSMutableArray new];Asks=[NSMutableArray new];
 NSUserDefaults *d=NSUserDefaults.standardUserDefaults;[d setVolatileDomain:@{@"TurboMediaAnyAppV1":@NO} forName:NSArgumentDomain];
 CHECK([d objectForKey:@"TurboMediaAnyAppV1"]&&![d boolForKey:@"TurboMediaAnyAppV1"]);   // C37's stored off, which the app ignores
 TIOMediaSetTimeSource(^double{return VNow;},^(double seconds,dispatch_block_t block){[Timers addObject:@[@(VNow+seconds),[block copy]]];});
 TIOMediaSetCapsSource(^uint32_t(double after){return !Stale&&StatusAt>=0&&StatusAt>=after&&[StatusPeer isEqual:Device]?StatusCaps:0;},
                       ^BOOL{if(Refusing)return NO;[Asks addObject:@(VNow)];if(RefreshCaps)Status(RefreshCaps);return YES;});
 [NSNotificationCenter.defaultCenter addObserverForName:TIOMediaDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){Changes++;}];
}
static void Post(NSString *name){[NSNotificationCenter.defaultCenter postNotificationName:name object:nil];Drain();}
// Link and device events happen 10 ms after whatever came before (a status sample is never at the very instant of a clear).
static void SetLink(TIOProtocolLink l){Advance(0.01);Link=l;Post(TIOProtocolLinkDidChangeNotification);}
static void SetDevice(NSString *peer){Advance(0.01);Device=peer;Post(TIOProtocolDeviceDidChangeNotification);}
// A drop and reconnect to another (or the same) device id: the device goes away and comes back.
static void Reconnect(NSString *peer){SetLink(TIOProtocolLinkDown);SetDevice(nil);SetLink(TIOProtocolLinkUp);SetDevice(peer);}
static BOOL Carries(NSData *d,const char *tag){return [d rangeOfData:[NSData dataWithBytes:tag length:4] options:0 range:NSMakeRange(0,d.length)].location!=NSNotFound;}
static NSUInteger Requests(void){NSUInteger n=0;for(NSData *d in Sent)if(Carries(d,"TMS:")||Carries(d,"TMR:"))n++;return n;}
// The glasses answer the last TMS: request (switch on unless AnswerOff, live as given), so the link is free for the next one.
static void AnswerSwitch(uint8_t on,unsigned live){
 NSData *w=Sent.lastObject;uint8_t raw[32];TMQCommand q;CHECK(w&&tms_uncarrier(w.bytes,w.length,raw,false)&&tmq_decode(raw,32,&q));
 TMRReply r={q.request,q.op,on,TMR_OK,(uint8_t)live};uint8_t out[32],wire[74];tmr_encode(out,&r);tms_carrier(wire,out,true);
 CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}));Drain();
}
static void AnswerLive(unsigned live){AnswerSwitch(1,live);}
static void AnswerLast(void){AnswerLive(TMR_LIVE_RUNNING);}
static void AnswerOff(void){AnswerSwitch(0,TMR_LIVE_OFF);}
// TMN1 records as the glasses' uplink sends them (business 15, turbo_media_v1).
static NSDictionary *MediaEvent(NSString *peer,const TMNRecord *r){
 uint8_t raw[32],pb[200];CHECK(tmn_encode(raw,r));size_t n=tmn_uplink(pb,sizeof pb,raw);CHECK(n);
 return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":peer,@"payload":[NSData dataWithBytes:pb length:n]}};
}
static void Play(uint32_t generation){
 TMNRecord t={0};t.kind=TMN_TRACK;t.pages=1;t.generation=generation;t.duration_ms=200000;t.text_pages[0]=1;CHECK(TIOMediaConsume(MediaEvent(Device,&t)));
 TMNRecord title={.kind=TMN_TITLE,.pages=1,.generation=generation,.text={'A'}};CHECK(TIOMediaConsume(MediaEvent(Device,&title)));
 TMNRecord s={0};s.kind=TMN_STATE;s.pages=1;s.generation=generation;s.play=TMN_PLAY_PLAYING;s.rate100=100;CHECK(TIOMediaConsume(MediaEvent(Device,&s)));
 Drain();
}
// TMG25: the op 3 record RemoteSent[i] (CHECKed), and the glasses' op 3 answer to it from `peer` with this result, status, flags and
// supported mask (live RUNNING).
static TMQCommand RemoteAt(NSUInteger i){uint8_t raw[32];TMQCommand q;CHECK(i<RemoteSent.count&&tms_uncarrier(RemoteSent[i].bytes,RemoteSent[i].length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_REMOTE);return q;}
static NSDictionary *RemoteReplyEvent(NSString *peer,TMQCommand q,uint8_t result,uint8_t status,uint8_t flags,uint16_t supported){
 TMRReply r={.request=q.request,.op=TMQ_REMOTE,.result=result,.live=TMR_LIVE_RUNNING,.command=q.command,.origin=q.origin,.status=status,.flags=flags,.supported=supported};
 uint8_t out[32],wire[74];tmr_encode(out,&r);tms_carrier(wire,out,true);
 return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}};
}
