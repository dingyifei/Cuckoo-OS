// Music while navigating. Three layers, all against the unchanged phone sources and the byte-shared glasses runtimes
// (nav_runtime.c = TNV1/TNR, music.c = TMU1):
//   1. TNVSession pump interleaving on a fake clock: never two files in flight, STOP and urgent UPDATE never yield, the
//      non-urgent slot is yielded once per window and music gets a turn within a bounded number of nav sends, 8 s deadline intact.
//   2. TMMusicBridge: TM_BUSY on any op and TM_NO_SESSION on CLOCK/COVER/LYRICS/CLOSE rest the bridge (not failed) and the glasses'
//      TM_RESUME reopens it; BAD and STALE stay fatal.
//   3. End to end on real time: NativeNavigationUI (TNVStart/Offer/Pump/Stop) and MusicPlayer (setGlasses -> showOnGlasses) against a
//      glasses model, including the TMG8 background route (tn_detach): showOnGlasses sends TM_OPEN and never reports "blocked".
// MusicPlayer.m and NativeNavigationUI.m compile unchanged against tests/shims/UIKit/UIKit.h.
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import <objc/runtime.h>
#import "NativeNavigationUI.h"
#import "NativeNavigation.h"
#import "NavigationNotice.h"
#import "ProtocolContext.h"
#import "TIOLanguage.h"
#import "GlassesBench.h"
#import "CoverLookup.h"
#include "music.h"
#include "nav_runtime.h"
#include <assert.h>
#include <stdio.h>

// ---- UIKit shim implementation and the app seams the two sources reach for ------------------------------------------------
NSString *const UIApplicationWillEnterForegroundNotification=@"UIApplicationWillEnterForegroundNotification";
@implementation UIImage
+ (instancetype)imageWithCGImage:(CGImageRef)image{return [self new];}
- (CGImageRef)CGImage{return NULL;}
@end
@implementation UIViewController
@end
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return 1;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
static NSString *Root;
NSString *NSHomeDirectory(void){assert(Root.length);return Root;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
static NSUInteger OTAStage;
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@(OTAStage)};}
static id Plugin;
#import "ProtocolContext.h"
static TIOProtocolLink Link=TIOProtocolLinkUp;
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
NSString *const TIOProtocolLinkDidChangeNotification=@"linkChange";
id TIOProtocolPlugin(TIOFeature feature){return Plugin;}
NSString *TIOProtocolDevice(void){return @"peer";}
void TDPDiagConfigure(NSURL *url){(void)url;}
// Music from any app (MediaRuntime.m) is not linked here: the feed is faked by FeedTrack below, the player's only song source.
static uint32_t Caps;
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSDictionary *FeedTrack;static BOOL FeedEmpty;   // the song; the glasses say that nothing plays
void TIOMediaAskForSong(void){}
BOOL TIOMediaSourceAvailable(void){return FeedTrack||FeedEmpty;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"noSong":@(FeedEmpty)};}
BOOL TIOMediaSupported(void){return NO;}
static unsigned RemoteAsked;   // TMG25 op 3 (MediaRemote.h): the empty page and the demo song never ask for one
BOOL TIOMediaRemoteSend(uint8_t command,uint8_t origin){RemoteAsked++;return YES;}
NSNotificationName const TIOMediaRemoteDidAnswerNotification=@"TIOMediaRemoteDidAnswer";
BOOL TIOMediaRemoteAllows(uint8_t command){return YES;}
NSDictionary *TIOMediaRemoteState(void){return @{@"support":@3,@"busy":@NO};}   // TIOMediaRemoteNo: no controls row here
uint32_t TDGlassesCaps(void){return Caps;}   // the music note's input (MusicPlayer.m)
NSDictionary *TIOMediaNowPlaying(void){return FeedTrack;}

static uint32_t U32(const uint8_t *p){uint32_t v;memcpy(&v,p,4);return v;}
static void Put(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static NSTimeInterval Uptime(void){return NSProcessInfo.processInfo.systemUptime;}

// ---- Wire helpers (the same shapes the glasses send) -------------------------------------------------------------------------
static NSDictionary *Message(NSString *cmd,const uint8_t raw[32]){
 NSMutableString *hex=[NSMutableString new];for(int i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":cmd,@"payload":@{@"value":@0,@"mode":@0,@"data":hex}} options:0 error:nil];
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26} length:5];NSUInteger n=json.length;do{uint8_t v=n&127;n>>=7;if(n)v|=128;[pb appendBytes:&v length:1];}while(n);[pb appendData:json];
 return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer",@"businessId":@15,@"payload":pb}};
}
static NSDictionary *NavReply(NSData *packet,unsigned result,BOOL active,BOOL awake){
 const uint8_t *p=packet.bytes;uint8_t raw[32];tn_reply_encode(raw,32,(TNReply){.result=result,.sid=U32(p+8),.sequence=U32(p+12),.active=active,.awake=awake});
 if(p[5]==TN_QUERY){raw[24]=3;Put(raw+28,tn_crc(raw,28));}
 return Message(@"turbo_nav_v1",raw);
}
static NSDictionary *MusicReply(unsigned event,unsigned result,unsigned flags,uint32_t sid,uint32_t gen,uint32_t seq,uint32_t request){
 uint8_t raw[32]={'T','M','A','1',1};raw[5]=event;raw[6]=result;raw[7]=flags;Put(raw+8,sid);Put(raw+12,gen);Put(raw+16,seq);Put(raw+20,request);Put(raw+28,tm_crc(raw,28));
 return Message(@"turbo_music_v1",raw);
}
static NSDictionary *FileEvent(NSString *native,NSString *name){return @{@"eventType":@"fileShareSuccess",@"device":@{@"id":@"peer"},@"taskId":native,@"fileName":name,@"role":@"sender"};}
static NSDictionary *Frame(unsigned meters,int icon){return @{@"phase":@"navigating",@"icon":@(icon),@"meters":@(meters),@"remainingMeters":@(meters+1000),@"remainingSeconds":@600,@"road":@"Road",@"turn":@"Turn right",@"navPoints":@[@[@100,@900],@[@100,@500],@[@900,@500]],@"navHeading":@90};}
static unsigned Op(NSData *packet){return ((const uint8_t *)packet.bytes)[5];}

// =================================================================================================================================
// 1. TNVSession pump interleaving on a fake clock
// =================================================================================================================================
typedef struct{BOOL holds,waits;}Peer;
static void Walk30(BOOL contended,unsigned out[3]){
 __block NSTimeInterval now=100;__block NSData *wire;__block TNVSubmitted submit;__block unsigned n=0;__block BOOL holds=NO,waits=contended;__block NSTimeInterval holdUntil=0,quietUntil=0;
  __block unsigned musicTurns=0,sinceTurn=0,maxSinceTurn=0,navSends=0;
  TNVSession *s=[[TNVSession alloc]initWithDevice:@"peer" session:44 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted d){assert(!holds);assert(!wire);wire=b;submit=d;n++;} cleanup:nil];
  s.peerFileInFlight=^{return holds;};s.peerWaiting=^{return waits;};
  uint8_t map[32]={0};map[0]=1;map[4]=320&255;map[5]=320>>8;map[6]=1;map[8]=2;map[16]=2;map[18]=6;int16_t pts[4]={0,0,2000,0};memcpy(map+24,pts,8);NSData *mapData=[NSData dataWithBytes:map length:32];
  NSDictionary *(^Walk)(double)=^NSDictionary *(double along){uint8_t pose[12]={0};pose[0]=1;int16_t x=(int16_t)lround(along*4),y=0;pose[8]=90;memcpy(pose+4,&x,2);memcpy(pose+6,&y,2);
   long meters=lround((500-along)/10)*10;return @{@"phase":@"navigating",@"icon":@3,@"meters":@(meters),@"remainingMeters":@(meters+200),@"remainingSeconds":@600,@"road":@"Main St",@"turn":@"Turn right",@"navPoints":@[@[@512,@(1023-(int)lround(along))],@[@512,@0]],@"navHeading":@90,@"tnrScene":mapData,@"tnrPose":[NSData dataWithBytes:pose length:12],@"tnrPoseAt":@(now)};};
  assert([s start:Walk(0) always:NO]);double offerAt=-1;unsigned lastYields=0;
  for(unsigned tick=0;tick<600;tick++){   // 30 s at 50 ms
   double t=tick*0.05;if(t-offerAt>=0.2-1e-9){offerAt=t;[s offer:Walk(1.4*t)];}
   if(wire){navSends++;sinceTurn++;maxSinceTurn=MAX(maxSinceTurn,sinceTurn);NSString *native=[NSString stringWithFormat:@"nav-%u",n];NSData *w=wire;wire=nil;submit(YES,native);[s consume:NavReply(w,TN_OK,YES,YES)];[s consume:FileEvent(native,@"turbo-navigation.tnv")];assert(!s.busy);}
   if(holds&&now>=holdUntil){holds=NO;quietUntil=now+0.2;waits=NO;}
   if(contended&&!waits&&!holds&&now>=quietUntil)waits=YES;
   [s pump];now+=0.05;
   unsigned y=[s.status[@"yields"] unsignedIntValue];if(y>lastYields){lastYields=y;assert(!wire);musicTurns++;sinceTurn=0;holds=YES;waits=NO;holdUntil=now+0.3;}   // music takes the slot nav yielded
  }
  assert(![s.status[@"failed"] boolValue]);out[0]=navSends;out[1]=musicTurns;out[2]=maxSinceTurn;
}
static void SessionTests(void){
 // Routine UPDATE yields one window; urgent UPDATE, STOP and the 8 s deadline do not.
 {__block NSTimeInterval now=100;__block NSData *wire;__block TNVSubmitted submit;__block unsigned n=0;__block BOOL holds=NO,waits=NO;
  TNVSession *s=[[TNVSession alloc]initWithDevice:@"peer" session:41 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted d){wire=b;submit=d;n++;} cleanup:nil];
  s.peerFileInFlight=^{return holds;};s.peerWaiting=^{return waits;};
  void(^Settle)(void)=^{NSString *native=[NSString stringWithFormat:@"nav-%u",n];submit(YES,native);[s consume:NavReply(wire,TN_OK,YES,YES)];[s consume:FileEvent(native,@"turbo-navigation.tnv")];assert(!s.busy);wire=nil;};
  holds=YES;assert(![s start:Frame(90,3) always:NO]);assert(!s.active&&n==0&&!s.busy);   // a music file in flight: nothing is sent, no half-started session
  holds=NO;assert([s start:Frame(90,3) always:NO]);assert(n==1&&s.fileInFlight&&Op(wire)==TN_START);Settle();assert(!s.fileInFlight);
  // Routine change, music waiting: the slot is yielded for the window, then taken.
  waits=YES;now+=1.1;[s offer:Frame(80,3)];[s pump];assert(n==1&&[s.status[@"yields"] unsignedIntValue]==1);
  now+=0.2;[s pump];assert(n==1);now+=0.15;[s pump];assert(n==1);
  now+=0.2;[s pump];assert(n==2&&Op(wire)==TN_UPDATE&&[s.status[@"yields"] unsignedIntValue]==1);Settle();
  // Music holds the link: even a due STOP waits, and goes the moment the link is free.
  holds=YES;[s stop];assert(n==2&&s.active);now+=0.5;[s pump];assert(n==2);holds=NO;now+=1.2;[s pump];assert(n==3&&Op(wire)==TN_STOP);
  submit(YES,@"nav-stop");[s consume:NavReply(wire,TN_OK,NO,YES)];[s consume:FileEvent(@"nav-stop",@"turbo-navigation.tnv")];assert(!s.active&&!s.busy);}
 // Urgent UPDATE (new icon) and STOP are sent at once with music waiting; the 8 s deadline still fails a silent packet.
 {__block NSTimeInterval now=100;__block NSData *wire;__block TNVSubmitted submit;__block unsigned n=0;
  TNVSession *s=[[TNVSession alloc]initWithDevice:@"peer" session:42 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted d){wire=b;submit=d;n++;} cleanup:nil];
  s.peerFileInFlight=^{return NO;};s.peerWaiting=^{return YES;};
  void(^Settle)(void)=^{NSString *native=[NSString stringWithFormat:@"nav-%u",n];submit(YES,native);[s consume:NavReply(wire,TN_OK,YES,YES)];[s consume:FileEvent(native,@"turbo-navigation.tnv")];assert(!s.busy);};
  assert([s start:Frame(90,3) always:NO]);Settle();
  now+=1.1;[s offer:Frame(90,2) /* turn icon changed: urgent */];[s pump];assert(n==2&&Op(wire)==TN_UPDATE&&[s.status[@"yields"] unsignedIntValue]==0);Settle();
  now+=1.1;[s offer:Frame(70,2)];[s pump];assert(n==2);                      // routine: yields
  [s stop];assert(n==3&&Op(wire)==TN_STOP);                                   // STOP never yields
  now+=8.1;[s pump];assert(!s.active&&[s.status[@"failed"] boolValue]);}    // the 8 s ack deadline is untouched by the hooks
 // A failed session keeps an uncertain file but does not hold the link against music.
 {__block NSTimeInterval now=100;__block TNVSubmitted submit;
  TNVSession *s=[[TNVSession alloc]initWithDevice:@"peer" session:43 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted d){submit=d;} cleanup:nil];
  assert([s start:Frame(90,3) always:NO]);assert(s.fileInFlight);now+=8.1;[s pump];assert([s.status[@"failed"] boolValue]&&!s.fileInFlight&&s.busy);}
 // Walking route with pose corrections, 30 s: with music uncontended, then with music always waiting (it takes the link for 0.3 s
 // whenever nav yields). Bounded nav sends between music turns, nav not starved, never a nav send while music holds the link.
 {unsigned free[3],busy[3];Walk30(NO,free);Walk30(YES,busy);
  printf("  walking route, 30 s: uncontended %u nav sends; with music waiting %u nav sends, %u music turns, max %u nav sends between music turns\n",free[0],busy[0],busy[1],busy[2]);
  assert(free[1]==0);
  assert(busy[1]>=10);                 // music keeps getting slots
  assert(busy[2]<=8);                  // ... within a bounded number of nav sends
  assert(busy[0]*10>=free[0]*6);}      // ... and navigation keeps at least 60% of its uncontended sends
}

// =================================================================================================================================
// The glasses model: files cross a fake native link, one at a time; replies come from the byte-shared runtimes
// =================================================================================================================================
@interface FlutterMethodCall:NSObject
@property(nonatomic,copy) NSString *method;@property(nonatomic,copy) NSDictionary *args;
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments;
@end
@implementation FlutterMethodCall
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments{FlutterMethodCall *c=[self new];c.method=method;c.args=arguments;return c;}
@end
static NSMutableArray *Pending;            // files accepted by the link, not yet delivered
static unsigned FilesInFlight,MaxInFlight,Natives;
static NSMutableArray *Log;                // "N<op>" / "M<op>" in link order
static TNRuntime GN;static TNUI GU;static TMMusic *GM;
static unsigned MusicOps[8];               // files per music op
static TMMusicBridge *TB;                  // bridge under direct test; nil = the player's own bridge
static NSDictionary *(^MusicOverride)(unsigned op,NSData *packet);   // return a reply to force the glasses' answer
static NSTimeInterval LinkDelay=0.12;
static bool ok_avail(void *c){return true;}
static bool ok_enter(void *c,const TNScene *s){return true;}
static bool ok_render(void *c,const TNScene *s,bool st){return true;}
static bool ok_power(void *c,enum TNPower p){return true;}
static void ok_leave(void *c){}
static BOOL NavPageVisible(void){return GN.active&&!GN.hidden;}
@interface FakePlugin:NSObject
@end
@implementation FakePlugin
- (void)handleMethodCall:(FlutterMethodCall *)call result:(void(^)(id))result{
 assert([call.method isEqual:@"rayneonet_sendFile"]);
 NSString *path=call.args[@"filePath"];NSData *data=[NSData dataWithContentsOfFile:path];assert(data.length>=32);
 NSString *name=path.lastPathComponent;BOOL nav=[name isEqual:@"turbo-navigation.tnv"];assert(nav||[name isEqual:@"turbo-music.tmu"]);
 FilesInFlight++;MaxInFlight=MAX(MaxInFlight,FilesInFlight);   // the link carries one file at a time; the test fails on any overlap
 NSString *native=[NSString stringWithFormat:@"native-%u",++Natives];
 [Pending addObject:@{@"nav":@(nav),@"data":data,@"native":native,@"at":@(Uptime())}];
 [Log addObject:[NSString stringWithFormat:@"%@%u",nav?@"N":@"M",((const uint8_t *)data.bytes)[5]]];
 if(!nav)MusicOps[((const uint8_t *)data.bytes)[5]&7]++;
 result(@{@"success":@YES,@"taskId":native});
}
@end
static void Route(NSDictionary *e){
 if(TB){if([TB consume:e])return;}else if(TMMusicConsume(e))return;
 TNVConsume(e);
}
static uint32_t Tick32(void){return (uint32_t)(Uptime()*1000);}
static void Deliver(void){
 NSTimeInterval now=Uptime();
 while(Pending.count){
  NSDictionary *f=Pending[0];if(now-[f[@"at"] doubleValue]<LinkDelay)break;[Pending removeObjectAtIndex:0];FilesInFlight--;
  NSData *data=f[@"data"];NSString *native=f[@"native"];
  if([f[@"nav"] boolValue]){
   TNReply r=tn_receive(&GN,&GU,data.bytes,data.length,Tick32(),true);
   Route(FileEvent(native,@"turbo-navigation.tnv"));Route(NavReply(data,r.result,r.active,r.awake));
  }else{
   TMPacket p;assert(tm_decode(data.bytes,data.length,&p));enum TMResult result;
   NSDictionary *forced=MusicOverride?MusicOverride(p.op,data):nil;
   if(forced){Route(FileEvent(native,@"turbo-music.tmu"));Route(forced);continue;}
   // music_service.c: OPEN is answered BUSY while the navigation page is on screen; tm_receive decides everything else.
   if(p.op==TM_OPEN&&NavPageVisible())result=TM_BUSY;else result=tm_receive(GM,&p,Tick32());
   Route(FileEvent(native,@"turbo-music.tmu"));
   Route(MusicReply(TM_ACK,result,(GM->active?1:0)|(GM->awake?2:0),p.sid,p.generation,p.sequence,0));
  }
 }
}
static void Spin(NSTimeInterval seconds){
 NSDate *end=[NSDate dateWithTimeIntervalSinceNow:seconds];
 while(end.timeIntervalSinceNow>0){[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];if(TB)[TB pump];Deliver();}
}
// Time in turns of a timer like the phone's own pump (0.05 s, on the main run loop, as TNVPump's). All the work here is on the main thread, so a
// machine that stops the test or gives it little time leaves out turns of both alike: a limit in turns holds on any machine.
static NSTimeInterval Turned(void){
 static NSTimer *timer;static unsigned turns;
 if(!timer){timer=[NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t){turns++;}];[NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];}
 return turns*0.05;
}
static BOOL SpinUntil(NSTimeInterval limit,BOOL(^done)(void)){
 NSTimeInterval end=Turned()+limit;
 while(Turned()<end){if(done())return YES;Spin(0.02);}
 return done();
}
static void ResetGlasses(void){
 [Pending removeAllObjects];[Log removeAllObjects];FilesInFlight=0;memset(MusicOps,0,sizeof MusicOps);
 tn_init(&GN);GU=(TNUI){NULL,ok_avail,ok_enter,ok_render,ok_power,ok_leave};memset(GM,0,sizeof *GM);MusicOverride=nil;
}

// =================================================================================================================================
// 2. TMMusicBridge: BUSY / NO_SESSION rest the bridge; the glasses' RESUME reopens it; BAD / STALE stay fatal
// =================================================================================================================================
static NSData *Cover(void){NSMutableData *d=[NSMutableData dataWithLength:TM_COVER_BYTES];memset(d.mutableBytes,0x55,d.length);return d;}
static NSArray *Rows(unsigned n){NSMutableArray *a=[NSMutableArray new];for(unsigned i=0;i<n;i++)[a addObject:@{@"ms":@(i*1000),@"text":[NSString stringWithFormat:@"line %u",i]}];return a;}
static TMMusicBridge *NewBridge(void){
 TMMusicBridge *b=[TMMusicBridge new];__weak TMMusicBridge *weak=b;
 b.snapshot=^NSDictionary *{return @{@"title":@"Song",@"artist":@"Artist",@"position":@0,@"duration":@200000,@"playing":@YES,@"mode":@0,@"request":@0};};
 // What MusicPlayer does with the glasses' Resume request (resumeFromGlasses -> finishResume -> showOnGlasses -> reopen).
 b.command=^(NSDictionary *q){if([q[@"event"] unsignedIntValue]==TM_RESUME)[weak reopen];};return b;
}
static void BridgeTests(void){
 // BUSY on OPEN: the navigation page is on screen. Not failed, not retrying, and recoverable.
 ResetGlasses();TB=NewBridge();[TB openWithCover:Cover() lyrics:Rows(3)];assert(TB.active);
 {TNScene sc;assert(TNVScene(Frame(90,3),NO,&sc));uint8_t b[512];size_t len=tn_encode(b,sizeof b,TN_START,500,1,&sc);assert(len&&tn_receive(&GN,&GU,b,len,1,true).result==TN_OK);assert(NavPageVisible());}   // the nav page is on screen
 assert(SpinUntil(3,^BOOL{return !TB.active&&!TB.busy;}));
 assert(MusicOps[TM_OPEN]==1&&MusicOps[TM_COVER]==0&&MusicOps[TM_LYRICS]==0&&MusicOps[TM_CLOCK]==0);
 assert([TB.note isEqual:TIOText(@"music.bridge.busy")]);
 Spin(0.6);assert(MusicOps[TM_OPEN]==1&&!TB.busy);                       // no retry loop
 // The page closes (TMG8 close_page); the glasses' Resume request reopens through -reopen, and assets then flow.
 assert(tn_detach(&GN,&GU)&&!NavPageVisible());
 Route(MusicReply(TM_RESUME,TM_OK,0,0,0,0,7));                            // TM_RESUME is accepted for any sid/generation
 assert(TB.active);
 assert(SpinUntil(5,^BOOL{return GM->cover_ready&&GM->lyrics_ready&&!TB.busy;}));
 assert(GM->active&&MusicOps[TM_OPEN]==2);
 // NO_SESSION on CLOCK / COVER / LYRICS / CLOSE: the glasses closed the music page (their state is not active). BUSY on one of them: the glasses
 // have no menu and so no page (music_service.c answers every op so then); what they had of the song is gone, and RESUME sends it again.
 struct{unsigned op;const char *name;}cases[]={{TM_CLOCK,"CLOCK"},{TM_COVER,"COVER"},{TM_LYRICS,"LYRICS"},{TM_CLOSE,"CLOSE"}};
 for(unsigned k=0;k<8;k++){unsigned i=k%4,result=k<4?TM_NO_SESSION:TM_BUSY;
  ResetGlasses();TB=NewBridge();unsigned op=cases[i].op;__block BOOL fired=NO;
  MusicOverride=^NSDictionary *(unsigned o,NSData *packet){
   const uint8_t *p=packet.bytes;if(o==TM_OPEN)return nil;if(o!=op)return nil;fired=YES;
   return MusicReply(TM_ACK,result,0,U32(p+8),U32(p+12),U32(p+16),0);};
  [TB openWithCover:Cover() lyrics:Rows(3)];
  if(op==TM_CLOSE){assert(SpinUntil(5,^BOOL{return GM->cover_ready&&GM->lyrics_ready&&!TB.busy;}));[TB close];}
  else if(op==TM_CLOCK){assert(SpinUntil(5,^BOOL{return GM->cover_ready&&GM->lyrics_ready&&!TB.busy;}));[TB changed];}   // clock re-sync request
  assert(SpinUntil(5,^BOOL{return fired&&!TB.busy;}));
  assert(!TB.active);assert([TB.note isEqual:TIOText(@"music.bridge.noSession")]);
  unsigned before=MusicOps[TM_OPEN];MusicOverride=nil;memset(GM,0,sizeof *GM);
  Route(MusicReply(TM_RESUME,TM_OK,0,0,0,0,100+k));assert(TB.active);                  // recoverable, not failed
  assert(SpinUntil(5,^BOOL{return MusicOps[TM_OPEN]==before+1&&GM->cover_ready&&GM->lyrics_ready&&!TB.busy;}));
  printf("  %s on %s: rested, reopened by RESUME\n",k<4?"NO_SESSION":"BUSY",cases[i].name);
 }
 // BAD and STALE stay fatal for every op; NO_SESSION on OPEN stays fatal.
 struct{unsigned result;unsigned op;const char *name;}fatal[]={{TM_BAD,TM_OPEN,"BAD/OPEN"},{TM_STALE,TM_OPEN,"STALE/OPEN"},{TM_BAD,TM_COVER,"BAD/COVER"},{TM_STALE,TM_LYRICS,"STALE/LYRICS"},{TM_NO_SESSION,TM_OPEN,"NO_SESSION/OPEN"}};
 for(unsigned i=0;i<5;i++){
  ResetGlasses();TB=NewBridge();unsigned op=fatal[i].op,result=fatal[i].result;
  MusicOverride=^NSDictionary *(unsigned o,NSData *packet){
   const uint8_t *p=packet.bytes;if(o!=op)return nil;
   return MusicReply(TM_ACK,result,0,U32(p+8),U32(p+12),U32(p+16),0);};
  [TB openWithCover:Cover() lyrics:Rows(3)];
  assert(SpinUntil(5,^BOOL{return !TB.active&&MusicOps[op]>=1;}));Spin(0.3);
  unsigned opens=MusicOps[TM_OPEN];MusicOverride=nil;
  assert(![TB.note isEqual:TIOText(@"music.bridge.busy")]&&![TB.note isEqual:TIOText(@"music.bridge.noSession")]);
  Spin(0.6);assert(!TB.active&&MusicOps[TM_OPEN]==opens); // hard failures never retry by themselves
  printf("  %s: still fatal\n",fatal[i].name);
 }
 // The bridge never sends while the peer (navigation) holds the link.
 ResetGlasses();TB=NewBridge();__block BOOL held=YES;TB.peerFileInFlight=^{return held;};[TB openWithCover:Cover() lyrics:Rows(3)];
 Spin(0.5);assert(Log.count==0&&TB.active&&TB.waiting&&!TB.fileInFlight);held=NO;assert(SpinUntil(2,^BOOL{return Log.count>0;}));
 assert(SpinUntil(5,^BOOL{return GM->cover_ready&&!TB.busy;}));
 TB=nil;
}

// =================================================================================================================================
// 3. End to end, real time: NativeNavigationUI + MusicPlayer against the glasses model
// =================================================================================================================================
static void EndToEnd(void){
 ResetGlasses();TB=nil;
 TMPlayer *player=TMPlayer.shared;assert(player.status.length);
 NSString *blocked=TIOText(@"music.status.blocked");
 // (a) Reverse gate: with the glasses music page open, TNVStart is refused and says why.
 player.glasses=YES;assert(SpinUntil(3,^BOOL{return GM->active&&MusicOps[TM_OPEN]>=1;}));assert(![player.status isEqual:blocked]);
 assert(!TNVStart(Frame(90,3)));assert([TNVStatus()[@"note"] isEqual:TIOText(@"nav.blockedByMusic")]);
 player.glasses=NO;assert(SpinUntil(3,^BOOL{return MusicOps[TM_CLOSE]>=1&&TMMusicPauseForOTA();}));
 assert([TNVStatus()[@"note"] isEqual:TIOText(@"TNV1专用固件：手机开始导航后可自动打开眼镜页面")]);   // the note clears with the cause
 // (b) Navigation page on screen: music OPEN is sent, the glasses answer BUSY, the player is not "blocked" and not failed.
 tn_init(&GN);GU=(TNUI){NULL,ok_avail,ok_enter,ok_render,ok_power,ok_leave};[Pending removeAllObjects];[Log removeAllObjects];
 assert(TNVStart(Frame(90,3)));assert(SpinUntil(3,^BOOL{return NavPageVisible()&&![TNVStatus()[@"busy"] boolValue];}));
 assert(!TNVPauseForOTA());   // the predicate that would block showOnGlasses is false: a session is active
 unsigned opensBefore=MusicOps[TM_OPEN];
 player.glasses=YES;
 assert(![player.status isEqual:blocked]);
 assert(SpinUntil(3,^BOOL{return MusicOps[TM_OPEN]==opensBefore+1&&!TMMusicFileInFlight();}));
 // The music page was closed by us in (a) moments ago, so the BUSY may be retried (MusicBridge.m: at most 3 times, within
 // 2 s of that CLOSE). The bridge then rests with the busy note and stays rested.
 assert(SpinUntil(4,^BOOL{return [player.bridgeStatus isEqual:TIOText(@"music.bridge.busy")]&&TMMusicPauseForOTA();}));   // rested: OTA/idle gate sees it idle
 unsigned opensRested=MusicOps[TM_OPEN];assert(opensRested>=opensBefore+1&&opensRested<=opensBefore+4);
 Spin(0.8);assert(MusicOps[TM_OPEN]==opensRested&&[player.bridgeStatus isEqual:TIOText(@"music.bridge.busy")]);
 // (c) TMG8 close_page: the page closes, the route stays. showOnGlasses (via the glasses' RESUME) now reaches an open music page.
 assert(tn_detach(&GN,&GU));assert(!TNVPauseForOTA());
 Route(MusicReply(TM_RESUME,TM_OK,0,0,0,0,31));
 assert(SpinUntil(3,^BOOL{return GM->active&&MusicOps[TM_OPEN]==opensRested+1;}));assert(![player.status isEqual:blocked]);
 // (d) Interleave: the player pushes cover + lyrics while navigation keeps sending UPDATEs. One file at a time throughout.
 // A new track: the player owns a new ticket, cover and lyrics, so it opens a new generation and pushes them (7 more files).
 [player setValue:@{@"title":@"Song",@"artist":@"Artist",@"progress_ms":@0,@"duration_ms":@200000,@"playing":@YES} forKey:@"_state"];
 [player setValue:Cover() forKey:@"_gray"];[player setValue:Rows(24) forKey:@"_lyrics"];[player setValue:@([[player valueForKey:@"_ticket"] unsignedIntegerValue]+1) forKey:@"_ticket"];
 [player showOnGlasses];
 unsigned navBefore=0;for(NSString *l in Log)if([l hasPrefix:@"N"])navBefore++;
 NSTimeInterval startedAt=Turned();unsigned meters=800;
 while(Turned()-startedAt<6&&!(GM->cover_ready&&GM->lyrics_ready)){TNVOffer(Frame(meters-=10,3));Spin(0.25);}
 assert(GM->cover_ready&&GM->lyrics_ready);
 NSTimeInterval musicDone=Turned()-startedAt;
 // Keep going so navigation provably continues after the burst, then count.
 for(unsigned i=0;i<12;i++){TNVOffer(Frame(meters-=10,3));Spin(0.25);}
 unsigned navAfter=0;for(NSString *l in Log)if([l hasPrefix:@"N"])navAfter++;
 assert(MaxInFlight==1);                                           // never two files on the link
 assert(navAfter>=navBefore+3);                                    // navigation was not starved by the cover burst
 assert([TNVStatus()[@"failed"] boolValue]==NO);
 printf("  end to end: music assets complete in %.1f s while navigation sent %u UPDATE/other files, max %u in flight\n",musicDone,navAfter-navBefore,MaxInFlight);
 // (e) STOP is prompt with music active.
 NSUInteger logged=Log.count;NSTimeInterval stopAt=Turned();NSString *stop=[NSString stringWithFormat:@"N%u",TN_STOP];
 NSUInteger(^before)(void)=^NSUInteger{return [Log indexOfObject:stop inRange:NSMakeRange(logged,Log.count-logged)];};
 TNVStop();assert(SpinUntil(2,^BOOL{return before()!=NSNotFound;}));
 printf("  STOP on the link %.2f s after the request, behind %lu other files\n",Turned()-stopAt,(unsigned long)(before()-logged));assert(Turned()-stopAt<1.5&&before()-logged<=1);   // at most the one that was on its way
 assert(SpinUntil(2,^BOOL{return ![TNVStatus()[@"active"] boolValue]&&![TNVStatus()[@"busy"] boolValue];}));
 player.glasses=NO;Spin(0.6);
}


// =================================================================================================================================
// 4. Glasses test bench: the fake now-playing song goes through the same bridge (TMU1) and the glasses model
// =================================================================================================================================
static void BenchTests(void){
 ResetGlasses();TB=nil;
 TMPlayer *player=TMPlayer.shared;NSString *blocked=TIOText(@"music.status.blocked");
 // A long lyric fixture: OPEN reaches the glasses, then the two lyric rows, each clipped to 240 B; the song is the demo one.
 NSDictionary *fixture=nil;for(NSDictionary *f in TGBLyricFixtures())if([f[@"id"] isEqual:@"enell"])fixture=f;assert(fixture);
 assert(!player.benchActive);
 assert([player benchShowTitle:@"Demo song" artist:@"Bench" playing:NO positionMs:TGB_LYRIC_POSITION_MS durationMs:TGB_LYRIC_DURATION_MS lyrics:TGBLyricRows(fixture)]);
 assert(player.benchActive&&[player.status isEqual:TIOText(@"music.status.demo")]&&![player.status isEqual:blocked]);
 assert(SpinUntil(5,^BOOL{return GM->active&&GM->lyrics_ready&&!TMMusicFileInFlight();}));
 assert(!strcmp(GM->title,"Demo song")&&!strcmp(GM->artist,"Bench")&&!GM->playing&&GM->line_count==2);
 char text[TM_LYRIC_BYTES];tm_text(GM,0,text,sizeof text);assert(strlen(text)>200&&strlen(text)<=TGB_LYRIC_CAP);
 assert([[NSString stringWithUTF8String:text] isEqual:TGBLyricRows(fixture)[0][@"text"]]);
 tm_text(GM,1,text,sizeof text);assert(!strcmp(text,"Hold on to the light"));
 assert(tm_position(GM,Tick32())>=TGB_LYRIC_POSITION_MS-200&&tm_position(GM,Tick32())<TGB_LYRIC_POSITION_MS+1500);   // paused near 0:05
 // The glasses' play and pause keys move the demo clock and never leave the phone (no op 3, no network).
 uint32_t sid=GM->sid,gen=GM->generation;
 Route(MusicReply(TM_PLAY,TM_OK,1,sid,gen,0,61));assert(SpinUntil(2,^BOOL{return player.playing;}));
 Route(MusicReply(TM_PAUSE,TM_OK,1,sid,gen,0,62));assert(SpinUntil(2,^BOOL{return !player.playing;}));
 Route(MusicReply(TM_NEXT,TM_OK,1,sid,gen,0,63));Route(MusicReply(TM_PREV,TM_OK,1,sid,gen,0,64));Spin(0.3);
 assert(player.benchActive&&[player.song[@"name"] isEqual:@"Demo song"]);
 [player play:YES];[player step:1];Spin(0.2);assert(!RemoteAsked&&!player.playing&&[player.status isEqual:TIOText(@"music.status.paused")]&&player.position<10);   // the Music panel's own controls do nothing while the demo is up
 // TM_RESUME (the glasses reopened the page) shows the demo song again.
 unsigned opens=MusicOps[TM_OPEN];Route(MusicReply(TM_RESUME,TM_OK,0,0,0,0,65));
 assert(SpinUntil(3,^BOOL{return MusicOps[TM_OPEN]==opens+1&&GM->active&&!TMMusicFileInFlight();}));
 // Showing another fixture opens a new generation with the new lyrics.
 NSDictionary *zh=nil;for(NSDictionary *f in TGBLyricFixtures())if([f[@"id"] isEqual:@"zh4"])zh=f;
 assert([player benchShowTitle:@"Demo song" artist:@"Bench" playing:YES positionMs:65000 durationMs:TGB_LYRIC_DURATION_MS lyrics:TGBLyricRows(zh)]);
 assert(SpinUntil(5,^BOOL{return GM->generation!=gen&&GM->lyrics_ready&&GM->playing&&!TMMusicFileInFlight();}));
 tm_text(GM,0,text,sizeof text);assert([[NSString stringWithUTF8String:text] isEqual:zh[@"current"]]);
 // Stop closes the glasses page and hands the player back.
 unsigned closes=MusicOps[TM_CLOSE];[player benchStop];assert(!player.benchActive&&!player.song);
 assert(SpinUntil(3,^BOOL{return MusicOps[TM_CLOSE]==closes+1&&!GM->active;}));
 // A firmware stage blocks it: nothing is sent and the status says why.
 ResetGlasses();OTAStage=2;
 assert(![player benchShowTitle:@"Demo song" artist:@"Bench" playing:NO positionMs:0 durationMs:TGB_LYRIC_DURATION_MS lyrics:TGBLyricRows(fixture)]);
 Spin(0.4);assert(!player.benchActive&&[player.status isEqual:blocked]&&Log.count==0);OTAStage=0;
 // A lens RESUME during a firmware stage, its request id repeated three times while no session is up (each copy reaches
 // the player): nothing is sent and no file is in flight. Back at stage 0, one more copy opens the page once.
 ResetGlasses();OTAStage=2;
 for(unsigned i=0;i<3;i++){Route(MusicReply(TM_RESUME,TM_OK,0,0,0,0,66));Spin(0.1);}
 Spin(0.4);BOOL stageQuiet=Log.count==0&&!TMMusicFileInFlight();OTAStage=0;
 Route(MusicReply(TM_RESUME,TM_OK,0,0,0,0,66));
 BOOL openedOnce=SpinUntil(3,^BOOL{return MusicOps[TM_OPEN]==1&&GM->active&&GM->lyrics_ready&&!TMMusicFileInFlight();});Spin(0.3);openedOnce&=MusicOps[TM_OPEN]==1;
 printf("  RESUME copies during a firmware stage: nothing sent %d; at stage 0 one OPEN %d\n",stageQuiet,openedOnce);
 assert(stageQuiet&&openedOnce);
 // Leave as the bench left it: the page closed and nothing in flight (the next test resets the glasses model).
 player.glasses=NO;assert(SpinUntil(3,^BOOL{return !GM->active&&!TMMusicFileInFlight()&&!Pending.count;}));
 printf("  test bench song: lyric rows clipped to 240 B on the glasses, play/pause local, RESUME reopens, stop closes, OTA stage blocks\n");
}

// T7: lens keys on the empty page (no song from the glasses): NEXT is acknowledged by the next CLOCK and asks for no op 3, and
// nothing else plays it.
static void EmptyPageKeys(void){
 ResetGlasses();TB=nil;FeedTrack=nil;
 TMPlayer *p=TMPlayer.shared;p.glasses=YES;assert(SpinUntil(2,^BOOL{return GM->active&&!TMMusicFileInFlight();}));Spin(.5);assert(!p.song);
 unsigned clocks=MusicOps[TM_CLOCK];RemoteAsked=0;Route(MusicReply(TM_NEXT,TM_OK,3,GM->sid,GM->generation,0,377));
 BOOL ack=SpinUntil(.3,^BOOL{return GM->event_ack==377;});
 printf("T7 empty page NEXT: CLOCK acks %d, op 3 asked %u\n",ack,RemoteAsked);assert(ack&&MusicOps[TM_CLOCK]==clocks+1&&!RemoteAsked&&!p.song);
}
static void FeedSong(NSString *title){
 FeedTrack=@{@"title":title,@"artist":@"",@"album":@"",@"duration_ms":@42000,@"progress_ms":@0,@"playing":@YES,@"rate":@1};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
}
static void ExplicitRecovery(void){
 ResetGlasses();TB=nil;TMPlayer *p=TMPlayer.shared;
 // No outside lookup in this test: lyrics and album covers off (main() also makes any cover request abort).
 [NSUserDefaults.standardUserDefaults setBool:NO forKey:@"TurboSpotifyLyricsV1"];[NSUserDefaults.standardUserDefaults setBool:NO forKey:TMMusicCoversKey];[p refreshNow];
 p.glasses=YES;FeedSong(@"First");assert(SpinUntil(3,^BOOL{return GM->active&&!strcmp(GM->title,"First")&&!TMMusicFileInFlight();}));
 uint32_t old=GM->sid;MusicOverride=^NSDictionary *(unsigned op,NSData *data){const uint8_t *b=data.bytes;
  return op==TM_OPEN?MusicReply(TM_ACK,TM_BAD,0,U32(b+8),U32(b+12),U32(b+16),0):nil;};
 FeedSong(@"Refused");assert(SpinUntil(3,^BOOL{return [p.bridgeStatus isEqual:[NSString stringWithFormat:TIOText(@"眼镜拒绝音乐包（%@）"),@(TM_BAD)]];}));
 MusicOverride=nil;unsigned opens=MusicOps[TM_OPEN];FeedSong(@"Replacement");Spin(.4);unsigned automatic=MusicOps[TM_OPEN]-opens;
 uint32_t beforeUser=GM->sid;p.glasses=YES;BOOL recovered=SpinUntil(2,^BOOL{return GM->sid>old&&GM->sid>beforeUser&&!strcmp(GM->title,"Replacement");});
 printf("X6 automatic OPENs %u, user OPEN with new sid %d\n",automatic,recovered);
 assert(automatic==0&&recovered&&MusicOps[TM_OPEN]==opens+1);FeedTrack=nil;
}
// A song change on a trip. The trip's start closes the music page, and while the route is away from the glasses nothing there keeps
// the next song from opening it again; the route cannot start while it is up. Only the glasses' own Resume may open it.
static void TripNotice(BOOL running){[NSNotificationCenter.defaultCenter postNotificationName:TIONavigationNoticeName object:nil userInfo:@{TIONavigationNoticeRunning:@(running)}];}
static BOOL MusicShows(const char *title){return GM->active&&!strcmp(GM->title,title)&&!TMMusicFileInFlight()&&!Pending.count;}
static BOOL MusicGone(void){return !GM->active&&TMMusicPauseForOTA()&&!Pending.count;}
static void SongOnTrip(void){
 TMPlayer *p=TMPlayer.shared;assert(SpinUntil(5,^BOOL{return !TMMusicFileInFlight()&&!Pending.count;}));ResetGlasses();TB=nil;
 p.glasses=YES;FeedSong(@"Before");assert(SpinUntil(3,^BOOL{return MusicShows("Before");}));
 // The start closes the page; a song that changes while the CLOSE is on its way does not bring it back.
 unsigned opens=MusicOps[TM_OPEN];TripNotice(YES);[p hideGlasses];FeedSong(@"During the close");
 assert(SpinUntil(3,^BOOL{return MusicGone();}));Spin(.6);assert(MusicOps[TM_OPEN]==opens&&TNVCanStart());
 // The route runs, then the glasses lose it. The next song leaves the glasses free for the retry.
 assert(TNVStart(Frame(90,3)));assert(SpinUntil(3,^BOOL{return NavPageVisible()&&![TNVStatus()[@"busy"] boolValue];}));
 tn_init(&GN);TNVOffer(Frame(80,2));assert(SpinUntil(4,^BOOL{return [TNVStatus()[@"failed"] boolValue]&&![TNVStatus()[@"busy"] boolValue];}));
 FeedSong(@"Route away");Spin(.6);assert(MusicOps[TM_OPEN]==opens&&MusicGone()&&TNVCanStart());
 // Resume on the glasses opens the page, and an open page follows the songs.
 Route(MusicReply(TM_RESUME,TM_OK,0,0,0,0,401));assert(SpinUntil(3,^BOOL{return MusicShows("Route away");}));
 FeedSong(@"On the open page");assert(SpinUntil(3,^BOOL{return MusicShows("On the open page");}));
 // After the trip a song opens it again.
 [p hideGlasses];assert(SpinUntil(3,^BOOL{return MusicGone();}));TripNotice(NO);
 FeedSong(@"After the trip");assert(SpinUntil(3,^BOOL{return MusicShows("After the trip");}));
 puts("  a song change on a trip opens no music page, Resume does, and after the trip a song does");
 p.glasses=NO;assert(SpinUntil(3,^BOOL{return MusicGone();}));
 // A failed music connection holds its packet and refuses every trip start. The start the user asks for clears it.
 p.glasses=YES;FeedSong(@"Fine");assert(SpinUntil(3,^BOOL{return MusicShows("Fine");}));
 MusicOverride=^NSDictionary *(unsigned op,NSData *data){const uint8_t *b=data.bytes;return op==TM_OPEN?MusicReply(TM_ACK,TM_BAD,0,U32(b+8),U32(b+12),U32(b+16),0):nil;};
 FeedSong(@"Stuck");assert(SpinUntil(3,^BOOL{return [p.bridgeStatus isEqual:[NSString stringWithFormat:TIOText(@"眼镜拒绝音乐包（%@）"),@(TM_BAD)]];}));MusicOverride=nil;
 [p hideGlasses];Spin(.3);assert(!TMMusicPauseForOTA()&&!TNVCanStart());
 // The glasses never took the song "Stuck", so the page of the song before is still up there, and it goes too.
 assert(GM->active);[p closeForTrip];assert(SpinUntil(3,^BOOL{return MusicGone();})&&TNVCanStart());
 p.glasses=NO;ResetGlasses();FeedTrack=nil;
}
// 5. Which songs bring the page up, with the player, the real bridge and the glasses model: link and feed go and come back.
static void Feed(NSString *title,BOOL playing){
 FeedEmpty=!title;FeedTrack=title?@{@"title":title,@"artist":@"",@"album":@"",@"duration_ms":@42000,@"progress_ms":@0,@"playing":@(playing),@"rate":@(playing?1:0)}:nil;
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
}
static void LinkTo(TIOProtocolLink state){   // MediaRuntime.m clears the feed when the link is lost; the glasses close their page (music_service.c tick)
 Link=state;if(state==TIOProtocolLinkDown){FeedTrack=nil;FeedEmpty=NO;}
 [NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
}
static void ByItself(void){
 TMPlayer *p=TMPlayer.shared;ResetGlasses();TB=nil;p.glasses=YES;Feed(@"Page song",YES);assert(SpinUntil(3,^BOOL{return MusicShows("Page song");}));
 // The link is lost with the song's page open, and comes back: no OPEN, and none for the same song paused. It plays: the page opens.
 for(int told=0;told<2;told++){   // told: the glasses say after the reconnect that their page has closed; without it the bridge still believes it is up
  unsigned opens=MusicOps[TM_OPEN];LinkTo(TIOProtocolLinkDown);GM->active=GM->awake=false;Spin(.5);assert(MusicOps[TM_OPEN]==opens&&!p.song);
  LinkTo(TIOProtocolLinkUp);if(told)Route(MusicReply(TM_VIEW_CLOSED,TM_BUSY,0,GM->sid,GM->generation,GM->sequence,500));
  Spin(.4);assert(MusicOps[TM_OPEN]==opens);Feed(@"Page song",NO);Spin(.8);
  printf("L1 link lost and back%s: OPEN %u, the paused song after it: page %s\n",told?", close told":"",MusicOps[TM_OPEN]-opens,GM->active?"up":"closed");
  assert(MusicOps[TM_OPEN]==opens&&!GM->active&&[p.song[@"name"] isEqual:@"Page song"]);
  Feed(@"Page song",YES);assert(SpinUntil(3,^BOOL{return MusicShows("Page song");})&&MusicOps[TM_OPEN]==opens+1);
 }
 // A song that is not playing follows on a lit page, and leaves a dark one dark until it plays.
 Feed(@"Next, paused",NO);assert(SpinUntil(3,^BOOL{return MusicShows("Next, paused");})&&!GM->playing);
 GM->awake=false;unsigned opens=MusicOps[TM_OPEN];Feed(@"In the dark",NO);Spin(.8);assert(MusicOps[TM_OPEN]==opens&&GM->active&&!GM->awake);
 Feed(@"In the dark",YES);assert(SpinUntil(3,^BOOL{return MusicShows("In the dark");})&&GM->awake);
 // The song is gone: the card on a lit page. A dark page stays dark, and the wearer's press on it shows the card.
 const char *card=TIOGlassesText(@"music.anyApp.idleTitle").UTF8String;Feed(nil,NO);assert(SpinUntil(3,^BOOL{return MusicShows(card);}));
 Feed(@"One more",YES);assert(SpinUntil(3,^BOOL{return MusicShows("One more");}));
 GM->awake=false;opens=MusicOps[TM_OPEN];Feed(nil,NO);Spin(.8);assert(MusicOps[TM_OPEN]==opens&&!GM->awake);
 Route(MusicReply(TM_RESUME,TM_OK,3,GM->sid,GM->generation,0,501));assert(SpinUntil(3,^BOOL{return MusicShows(card);})&&MusicOps[TM_OPEN]==opens+1&&GM->awake);
 // The feed stops while the link stays up: the page keeps the whole song, also when a key makes a clock packet, and its clock runs on.
 Feed(@"Kept",YES);assert(SpinUntil(3,^BOOL{return MusicShows("Kept");}));Spin(.5);uint32_t gen=GM->generation;opens=MusicOps[TM_OPEN];
 FeedTrack=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.4);assert(!p.song);
 Route(MusicReply(TM_NEXT,TM_OK,3,GM->sid,GM->generation,0,502));assert(SpinUntil(2,^BOOL{return GM->event_ack==502;}));
 printf("L2 a stopped feed and a clock packet: '%s', playing %d, at %u ms\n",GM->title,GM->playing,GM->anchor_ms);
 assert(!strcmp(GM->title,"Kept")&&!GM->artist[0]&&GM->playing&&GM->anchor_ms>=800&&GM->anchor_ms<8000&&GM->duration_ms==42000&&GM->generation==gen&&MusicOps[TM_OPEN]==opens);
 // PLAY in that state sends no card, and a press on the dark page lights it with the same song.
 Route(MusicReply(TM_PLAY,TM_OK,3,GM->sid,GM->generation,0,520));assert(SpinUntil(2,^BOOL{return GM->event_ack==520;}));Spin(.4);
 assert(!strcmp(GM->title,"Kept")&&GM->generation==gen&&MusicOps[TM_OPEN]==opens);
 GM->awake=false;Route(MusicReply(TM_RESUME,TM_OK,1,GM->sid,GM->generation,0,521));assert(SpinUntil(3,^BOOL{return MusicOps[TM_OPEN]==opens+1&&GM->awake;}));Spin(.4);
 assert(!strcmp(GM->title,"Kept")&&GM->generation==gen&&MusicOps[TM_OPEN]==opens+1);opens=MusicOps[TM_OPEN];
 // It is back, paused, and the page is dark by now: the clock packets still say the song that the page holds. The next word that nothing plays likewise.
 GM->awake=false;for(int k=0;k<2;k++){Feed(k?nil:@"Not shown",NO);Spin(.5);Route(MusicReply(TM_NEXT,TM_OK,1,GM->sid,GM->generation,0,503+k));
  assert(SpinUntil(2,^BOOL{return GM->event_ack==503u+k;})&&!strcmp(GM->title,"Kept")&&GM->generation==gen&&!GM->awake&&MusicOps[TM_OPEN]==opens);}
 // The glasses come back without a menu (restarted, and folded or in another app): they answer BUSY to the first packet, the look at the page or an
 // overdue clock. The bridge rests, and the next song that plays opens the page.
 for(int k=0;k<2;k++){
  Feed(@"Up",YES);assert(SpinUntil(3,^BOOL{return MusicShows("Up");}));LinkTo(TIOProtocolLinkDown);memset(GM,0,sizeof *GM);Spin(.3);__block unsigned asked=0;opens=MusicOps[TM_OPEN];
  MusicOverride=^NSDictionary *(unsigned op,NSData *data){asked=op;const uint8_t *b=data.bytes;return MusicReply(TM_ACK,TM_BUSY,0,U32(b+8),U32(b+12),U32(b+16),0);};
  if(k)[[p valueForKey:@"bridge"] setValue:@0 forKey:@"lastClock"];
  LinkTo(TIOProtocolLinkUp);if(k)Spin(.5);Feed(@"Up",NO);Spin(.8);
  printf("L3 no menu after the reconnect: op %u is BUSY, note '%s'\n",asked,p.bridgeStatus.UTF8String);
  assert(asked==(k?TM_CLOCK:TM_QUERY)&&MusicOps[TM_OPEN]==opens&&MusicGone()&&[p.bridgeStatus isEqual:TIOText(@"music.bridge.noSession")]);
  MusicOverride=nil;Feed(@"Up again",YES);assert(SpinUntil(3,^BOOL{return MusicShows("Up again");}));
 }
 // The back key on an older page counts: on the song before, while the next one's OPEN waits, and on a page from before the app started again, while
 // the bridge has none up. No later song opens the page; "Show on glasses" does.
 for(int k=0;k<2;k++){
  Feed(k?@"Page of before":@"Song before",YES);assert(SpinUntil(3,^BOOL{return MusicShows(k?"Page of before":"Song before");}));Spin(.3);
  uint32_t sid=GM->sid,gen=GM->generation;opens=MusicOps[TM_OPEN];TMMusicBridge *bridge=[p valueForKey:@"bridge"];
  if(k)Route(MusicReply(TM_VIEW_CLOSED,TM_BUSY,0,sid--,gen,0,529));else{[bridge changed];assert(SpinUntil(2,^BOOL{return TMMusicFileInFlight();}));Feed(@"Next, waiting",YES);assert(MusicOps[TM_OPEN]==opens);}
  assert(bridge.active==!k);GM->active=GM->awake=false;for(int i=0;i<3;i++)Route(MusicReply(TM_VIEW_CLOSED,TM_OK,0,sid,gen,0,530+k));
  BOOL noted=[NSUserDefaults.standardUserDefaults boolForKey:@"TurboMusicClosedByWearerV1"];Spin(.8);unsigned waited=MusicOps[TM_OPEN]-opens;Feed(@"Next but one",YES);Spin(.8);
  printf("L4 Back on %s: noted %d, OPEN %u, the song after it: page %s\n",k?"a page of an earlier start":"the song before",noted,waited,GM->active?"up":"closed");
  assert(noted&&MusicOps[TM_OPEN]==opens&&!GM->active);
  p.glasses=YES;assert(SpinUntil(3,^BOOL{return MusicShows("Next but one");})&&![NSUserDefaults.standardUserDefaults boolForKey:@"TurboMusicClosedByWearerV1"]);
 }
 // A bridge that failed takes no song. It is not counted as shown: once the bridge is right again it opens the page when it next starts to play.
 MusicOverride=^NSDictionary *(unsigned op,NSData *data){const uint8_t *b=data.bytes;return MusicReply(TM_ACK,TM_BAD,0,U32(b+8),U32(b+12),U32(b+16),0);};
 Feed(@"Refused",YES);assert(SpinUntil(3,^BOOL{return ![[p valueForKey:@"bridge"] active];}));MusicOverride=nil;
 Feed(@"Missed",YES);Spin(.4);assert(![[p valueForKey:@"bridge"] active]);assert([[p valueForKey:@"bridge"] recover]);
 Feed(@"Missed",NO);Spin(.4);assert(!MusicShows("Missed"));Feed(@"Missed",YES);assert(SpinUntil(3,^BOOL{return MusicShows("Missed");}));
 puts("  a page comes up by itself only for a song that plays; a lit page follows paused songs and shows the empty card");
 p.glasses=NO;assert(SpinUntil(3,^BOOL{return MusicGone();}));FeedEmpty=NO;ResetGlasses();
}
int main(int argc,char **argv){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"music-nav-%d",getpid()]];
 [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 Pending=[NSMutableArray new];Log=[NSMutableArray new];GM=calloc(1,sizeof *GM);Plugin=[FakePlugin new];
 // MusicHTTP.m is linked here (the real transport): the album-cover lookup gets one that fails the test instead.
 TMCoverLookup *noNetwork=[[TMCoverLookup alloc]initWithHTTP:^(NSURLRequest *req,TMHTTPDone done){fprintf(stderr,"FAIL: album-cover request to %s\n",req.URL.host.UTF8String);abort();}
  region:^NSString *{return @"us";} clock:^NSTimeInterval{return 0;}];
 method_setImplementation(class_getClassMethod(TMCoverLookup.class,@selector(shared)),imp_implementationWithBlock(^id(id receiver){return noNetwork;}));
 puts("session pump interleaving");SessionTests();
 puts("music bridge BUSY / NO_SESSION");BridgeTests();
 puts("navigation + music end to end");EndToEnd();
 puts("glasses test bench demo song");BenchTests();EmptyPageKeys();ExplicitRecovery();
 puts("song changes on a trip");SongOnTrip();
 puts("which songs open the page");ByItself();
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 [NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 puts("PASS music while navigating: showOnGlasses with an active session, BUSY/NO_SESSION rest, one file in flight, STOP and urgent UPDATE never yield, a song change opens no music page during a trip");
}return 0;}
