// TMMusicBridge (MusicBridge.m) after its own CLOSE. The glasses answer OPEN with TM_BUSY while their music page is still
// closing (music_service.c: c->closing until the renderer is idle). An OPEN refused BUSY within 2 s of a completed CLOSE is
// tried again 0.5 s later, at most 3 times; any other BUSY (the navigation page, no recent CLOSE) goes quiet as before. A
// -reopen asked for while the CLOSE is in flight survives the CLOSE's completion; a -close asked for later wins over a retry.
// -closeForTrip closes the page after a lost packet too. -whenAwake: looks at the page and changes nothing there; a lost link takes back an
// OPEN that has not gone out. The back key on an older page counts, once.
// Virtual time: the bridge's clock and the link run on VNow, the glasses model answers from music.c. No wall-clock waits.
#import "MusicBridge.h"
#import "ProtocolContext.h"
#import "TIOLanguage.h"
#include "music.h"
#include "diagnostics.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- The app seams MusicBridge.m reaches for ---------------------------------------------------------------------------------
static NSString *Root;
NSString *NSHomeDirectory(void){return Root;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
static NSString *Peer=@"peer";static TIOProtocolLink Link=TIOProtocolLinkUp;
NSString *TIOProtocolDevice(void){return Peer;}
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
NSString *const TIOProtocolLinkDidChangeNotification=@"linkChange";
static id Plugin;
id TIOProtocolPlugin(TIOFeature feature){return Plugin;}
void TDPDiagConfigure(NSURL *url){(void)url;}

// ---- Virtual time and the link -----------------------------------------------------------------------------------------------
static double VNow=1000;
static void Drain(void){for(int i=0;i<8;i++)CFRunLoopRunInMode(kCFRunLoopDefaultMode,0,true);}   // the transport's submitted callback (dispatch_async)
static double LinkDelay=.12;               // a file reaches the glasses this long after the bridge hands it over
static NSMutableArray<NSDictionary *> *Pending;
static unsigned Natives;
@interface FlutterMethodCall:NSObject
@property(nonatomic,copy) NSString *method;@property(nonatomic,copy) NSDictionary *args;
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments;
@end
@implementation FlutterMethodCall
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments{FlutterMethodCall *c=[self new];c.method=method;c.args=arguments;return c;}
@end
@interface FakePlugin:NSObject
@end
@implementation FakePlugin
- (void)handleMethodCall:(FlutterMethodCall *)call result:(void(^)(id))result{
 CHECK([call.method isEqual:@"rayneonet_sendFile"]);CHECK(Pending.count==0);   // one file at a time
 NSData *data=[NSData dataWithContentsOfFile:call.args[@"filePath"]];CHECK(data.length>=32);
 NSString *native=[NSString stringWithFormat:@"native-%u",++Natives];
 [Pending addObject:@{@"data":data,@"native":native,@"at":@(VNow)}];
 result(@{@"success":@YES,@"taskId":native});
}
@end

// ---- Wire helpers (the shapes the glasses send) --------------------------------------------------------------------------------
static uint32_t U32(const uint8_t *p){uint32_t v;memcpy(&v,p,4);return v;}
static void Put(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static NSDictionary *MusicReply(unsigned event,unsigned result,unsigned flags,uint32_t sid,uint32_t gen,uint32_t seq,uint32_t request){
 uint8_t raw[32]={'T','M','A','1',1};raw[5]=event;raw[6]=result;raw[7]=flags;Put(raw+8,sid);Put(raw+12,gen);Put(raw+16,seq);Put(raw+20,request);Put(raw+28,tm_crc(raw,28));
 NSMutableString *hex=[NSMutableString new];for(int i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_music_v1",@"payload":@{@"value":@0,@"mode":@0,@"data":hex}} options:0 error:nil];
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26} length:5];NSUInteger n=json.length;do{uint8_t v=n&127;n>>=7;if(n)v|=128;[pb appendBytes:&v length:1];}while(n);[pb appendData:json];
 return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer",@"businessId":@15,@"payload":pb}};
}
static NSDictionary *FileEvent(NSString *native){return @{@"eventType":@"fileShareSuccess",@"device":@{@"id":@"peer"},@"taskId":native,@"fileName":@"turbo-music.tmu",@"role":@"sender"};}

// ---- The glasses: music.c decides, plus music_service.c's two BUSY reasons for OPEN ---------------------------------------
static TMMusic GM;
static double ClosingFor,ClosingUntil=-1;  // a CLOSE leaves the page closing this long
static BOOL OtherPage;                     // another page (navigation) holds the glasses: OPEN is always BUSY
typedef struct{unsigned op,result;double at;uint32_t sid,seq,off,req;}Seen;
static Seen Log[512];static unsigned Logged;
static TMMusicBridge *TB;
static void Deliver(void){
 while(Pending.count&&VNow-[Pending[0][@"at"]doubleValue]>=LinkDelay-1e-9){
  NSDictionary *f=Pending[0];[Pending removeObjectAtIndex:0];NSData *data=f[@"data"];
  TMPacket p;CHECK(tm_decode(data.bytes,data.length,&p));enum TMResult r;
  if(p.op==TM_OPEN&&(OtherPage||VNow<ClosingUntil))r=TM_BUSY;
  else{r=tm_receive(&GM,&p,(uint32_t)(VNow*1000));if(p.op==TM_CLOSE&&r==TM_OK)ClosingUntil=VNow+ClosingFor;}
  CHECK(Logged<512);Log[Logged++]=(Seen){p.op,r,VNow,p.sid,p.sequence,p.offset,(p.op==TM_OPEN||p.op==TM_CLOCK)?U32(p.data+12):0};
  [TB consume:FileEvent(f[@"native"])];[TB consume:MusicReply(TM_ACK,r,(GM.active?1:0)|(GM.awake?2:0),p.sid,p.generation,p.sequence,0)];
  Drain();
 }
}
static void Step(double seconds){for(double end=VNow+seconds;VNow<end-1e-9;){VNow+=.01;Drain();[TB pump];Drain();Deliver();}}
static unsigned Count(unsigned from,unsigned op,int result){unsigned n=0;for(unsigned i=from;i<Logged;i++)if(Log[i].op==op&&(result<0||Log[i].result==(unsigned)result))n++;return n;}
static const Seen *Nth(unsigned from,unsigned op,unsigned k){for(unsigned i=from;i<Logged;i++)if(Log[i].op==op&&!k--)return &Log[i];return NULL;}

static void Fresh(void){
 memset(&GM,0,sizeof GM);ClosingFor=0;ClosingUntil=-1;OtherPage=NO;LinkDelay=.12;[Pending removeAllObjects];
 TB=[TMMusicBridge new];TB.clock=^NSTimeInterval{return VNow;};
 TB.snapshot=^NSDictionary *{return @{@"title":@"Song",@"artist":@"Artist",@"position":@0,@"duration":@200000,@"playing":@YES,@"mode":@0,@"request":@0};};
 [TB openWithCover:nil lyrics:nil];Step(1);
 CHECK(GM.active&&TB.active&&!TB.busy&&Count(0,TM_OPEN,TM_OK)>=1);
}
// Close the page and step until the CLOSE completes (the next send may go 0.12 s later); returns the log index after it.
static unsigned Closed(void){[TB close];CHECK(TB.busy);for(int i=0;i<300&&TB.busy;i++)Step(.01);CHECK(!TB.active&&!TB.busy&&!GM.active&&Log[Logged-1].op==TM_CLOSE&&Log[Logged-1].result==TM_OK);return Logged;}

static unsigned Request,Controls;
static void Lens(void){
 Request=Controls=0;
 TB.snapshot=^NSDictionary *{return @{@"request":@(Request)};};
 TB.command=^(NSDictionary *q){Request=[q[@"request"] unsignedIntValue];if([q[@"event"] unsignedIntValue]==TM_RESUME)[TB reopen];else Controls++;};
}
static void LostOpen(void){[TB openWithCover:nil lyrics:nil];Drain();[Pending removeAllObjects];VNow+=16;[TB pump];}
static BOOL Recovery(unsigned k){
 Fresh();Lens();unsigned at=Logged;uint32_t old=GM.sid;
 if(k==1){
  [TB assetsCover:[NSMutableData dataWithLength:TM_COVER_BYTES] lyrics:@[@{@"ms":@0,@"text":@"line"}]];Step(3);
  GM.active=false;[TB changed];Step(.3);at=Logged;Peer=nil;[TB pump];[TB pump];Peer=@"peer";
  [TB consume:MusicReply(TM_RESUME,TM_OK,2,old,GM.generation,0,55)];Step(.3);BOOL open=GM.active&&GM.sid==old&&GM.event_ack==55;Step(3);
  const Seen *cover=Nth(at,TM_COVER,0),*lyrics=Nth(at,TM_LYRICS,0);
  return open&&cover&&!cover->off&&lyrics&&!lyrics->off&&GM.cover_ready&&GM.lyrics_ready;
 }
 if(k==2||k==3||k==8){
  if(k==8){[TB openWithCover:nil lyrics:nil];Drain();NSData *d=Pending[0][@"data"];TMPacket p;CHECK(tm_decode(d.bytes,d.length,&p));
   [Pending removeAllObjects];[TB consume:MusicReply(TM_ACK,TM_BAD,0,p.sid,p.generation,p.sequence,0)];}
  else LostOpen();
  BOOL failed=!TB.active&&(k==8?[TB.note isEqual:[NSString stringWithFormat:TIOText(@"眼镜拒绝音乐包（%@）"),@(TM_BAD)]]:TB.note.length>0);at=Logged;
  if(k==3){
   [NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];
   BOOL clear=!TB.busy&&!TB.active&&[TB.note isEqual:TMMusicIdleNote(TMGlassesMusicUnknown)];
   Step(.3);return failed&&clear&&!Pending.count&&Logged==at;   // the user's separate Show action is exercised by X6

  }
  [TB consume:MusicReply(TM_RESUME,TM_OK,2,old,0,0,56)];Step(.3);
  const Seen *o=Nth(at,TM_OPEN,0);return failed&&o&&o->sid>old&&o->seq==1&&o->req==56&&o->result==TM_OK;
 }
 if(k==4){Link=TIOProtocolLinkDown;[TB changed];Step(2);BOOL quiet=Logged==at&&Pending.count==0;
  Link=TIOProtocolLinkUp;Step(.3);return quiet&&Count(at,TM_CLOCK,TM_OK)==1;}
 if(k==7){LostOpen();uint32_t gen=GM.generation;
  [NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];
  [TB consume:MusicReply(TM_PAUSE,TM_OK,3,old,gen,0,71)];Step(.3);
  BOOL restored=GM.sid>old&&GM.event_ack==71&&Controls==0&&Count(at,TM_OPEN,TM_OK)==1;
  unsigned before=Logged;[TB consume:MusicReply(TM_PAUSE,TM_OK,3,GM.sid,GM.generation+1,0,72)];Step(.3);
  return restored&&Controls==0&&GM.event_ack==71&&before==Logged;}
 if(k==9){
  // L3-3: no session (the page was closed). The first RESUME reaches the player, which opens nothing (it dropped the
  // resume); the lens's retry with the same request id reaches it again and opens; once that OPEN is queued, a further copy
  // is dropped as a duplicate.
  Closed();__block unsigned resumes=0;__block BOOL opens=NO;
  TB.command=^(NSDictionary *q){if([q[@"event"] unsignedIntValue]!=TM_RESUME)return;resumes++;Request=[q[@"request"] unsignedIntValue];if(opens)[TB reopen];};
  [TB consume:MusicReply(TM_RESUME,TM_OK,2,0,0,0,90)];Step(.3);BOOL first=resumes==1&&!TB.active;
  opens=YES;at=Logged;[TB consume:MusicReply(TM_RESUME,TM_OK,2,0,0,0,90)];BOOL retried=resumes==2&&TB.active;
  [TB consume:MusicReply(TM_RESUME,TM_OK,2,0,0,0,90)];Step(.3);
  printf("L3-3 repeated RESUME without a session: first dropped by the player %d, retry opens %d, copy after the OPEN dropped %d\n",
   first,retried,resumes==2&&Count(at,TM_OPEN,TM_OK)==1&&GM.event_ack==90);
  return first&&retried&&resumes==2&&Count(at,TM_OPEN,TM_OK)==1&&GM.event_ack==90;
 }
 for(unsigned i=0;i<2;i++){GM.active=false;[TB changed];Step(.3);
  [TB consume:MusicReply(i?TM_PREV:TM_PAUSE,TM_OK,2,0,0,0,60+i)];Step(.3);
  if(!GM.active||GM.event_ack!=60+i||Controls)return NO;}
 return YES;
}
int main(void){
 @autoreleasepool{
  Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"music-bridge-busy-%d",getpid()]];
  [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
  Plugin=[FakePlugin new];Pending=[NSMutableArray new];
  NSString *busy=TIOText(@"music.bridge.busy");

  BOOL recovered=YES;
  for(NSNumber *n in @[@1,@2,@3,@4,@5,@7,@8]){BOOL ok=Recovery(n.unsignedIntValue);printf("T%u bridge recovery: %s\n",n.unsignedIntValue,ok?"PASS":"FAIL");recovered&=ok;}
  recovered&=Recovery(9);
  CHECK(recovered);
  // 0. The note before anything is synced, per what the phone knows of the glasses. A status was read (any caps: every
  //    firmware that answers one has TMU1) or music from any app is latched: nothing sent yet. No status (caps 0): a
  //    neutral "not synced yet". Neither says the glasses need newer firmware.
  {
   NSString *present=TIOText(@"music.bridge.idle"),*unknown=TIOText(@"music.bridge.idleUnknown");
   CHECK(![present isEqual:@"music.bridge.idle"]&&![unknown isEqual:@"music.bridge.idleUnknown"]&&![present isEqual:unknown]);   // translated, distinct
   for(NSString *s in @[present,unknown])CHECK(![s containsString:@"固件"]&&![s.lowercaseString containsString:@"firmware"]);
   struct{uint32_t caps;BOOL latched;TMGlassesMusic want;}cases[]={
    {TD_CAPS_TMG24,NO,TMGlassesMusicPresent},{TD_CAPS_TMG20,NO,TMGlassesMusicPresent},
    {0,YES,TMGlassesMusicPresent},{0,NO,TMGlassesMusicUnknown}};
   for(unsigned i=0;i<sizeof cases/sizeof cases[0];i++)CHECK(TMGlassesMusicFor(cases[i].caps,cases[i].latched)==cases[i].want);
   CHECK([TMMusicIdleNote(TMGlassesMusicPresent) isEqual:present]&&[TMMusicIdleNote(TMGlassesMusicUnknown) isEqual:unknown]);
   // The bridge's own note asks its owner; unset, it is the neutral one.
   TMMusicBridge *b=[TMMusicBridge new];CHECK([b.note isEqual:unknown]);
   __block TMGlassesMusic now=TMGlassesMusicPresent;b.glassesMusic=^TMGlassesMusic{return now;};CHECK([b.note isEqual:present]);
   now=TMGlassesMusicUnknown;CHECK([b.note isEqual:unknown]);
  }

  // 1. Our own CLOSE, then an OPEN while the page is still closing: BUSY, one retry 0.5 s after the answer, accepted.
  Fresh();ClosingFor=.4;unsigned at=Closed();
  [TB reopen];CHECK(TB.active);Step(3);
  CHECK(Count(at,TM_OPEN,-1)==2&&Nth(at,TM_OPEN,0)->result==TM_BUSY&&Nth(at,TM_OPEN,1)->result==TM_OK);
  double gap=Nth(at,TM_OPEN,1)->at-Nth(at,TM_OPEN,0)->at;CHECK(gap>=.5+LinkDelay-1e-6&&gap<.5+LinkDelay+.05);
  CHECK(TB.active&&!TB.busy&&GM.active&&![TB.note isEqual:busy]);
  // The same through -openWithCover: (a new generation, as when the song from the glasses changes or the test bench's demo song
  // starts: MusicPlayer.m's track and demo paths).
  at=Closed();[TB openWithCover:nil lyrics:nil];Step(3);
  CHECK(Count(at,TM_OPEN,TM_BUSY)==1&&Count(at,TM_OPEN,TM_OK)==1&&GM.active&&TB.active);

  // 2. Bounded. A page that stays closing: the first OPEN and 3 retries, then quiet with the usual note, nothing more. On a
  // fast link (50 ms) the fourth BUSY is still inside the 2 s window, so the limit is what stops it.
  Fresh();ClosingFor=60;LinkDelay=.05;at=Closed();double closed=Log[at-1].at;[TB reopen];Step(10);
  CHECK(Nth(at,TM_OPEN,3)&&Nth(at,TM_OPEN,3)->at-closed<2);
  CHECK(Count(at,TM_OPEN,-1)==4&&Count(at,TM_OPEN,TM_BUSY)==4);
  for(unsigned k=1;k<4;k++){double g=Nth(at,TM_OPEN,k)->at-Nth(at,TM_OPEN,k-1)->at;CHECK(g>=.5+LinkDelay-1e-6&&g<.5+LinkDelay+.05);}
  CHECK(!TB.active&&!TB.busy&&[TB.note isEqual:busy]);Step(30);CHECK(Count(at,TM_OPEN,-1)==4);
  // A RESUME (-reopen) in the middle of the retries starts the count again; the window still ends it.
  Fresh();ClosingFor=60;LinkDelay=.05;at=Closed();closed=Log[at-1].at;[TB reopen];Step(.75);
  CHECK(Count(at,TM_OPEN,TM_BUSY)==2&&TB.active&&!TB.busy);[TB reopen];Step(10);
  CHECK(Count(at,TM_OPEN,-1)==5&&Nth(at,TM_OPEN,3)->at-closed<2&&Nth(at,TM_OPEN,4)->at-closed>=2&&!TB.active);
  // The same with a new generation (-openWithCover:) in the middle.
  Fresh();ClosingFor=60;LinkDelay=.05;at=Closed();closed=Log[at-1].at;[TB reopen];Step(.75);
  CHECK(Count(at,TM_OPEN,TM_BUSY)==2&&TB.active&&!TB.busy);[TB openWithCover:nil lyrics:nil];Step(10);
  CHECK(Count(at,TM_OPEN,-1)==5&&Nth(at,TM_OPEN,3)->at-closed<2&&Nth(at,TM_OPEN,4)->at-closed>=2&&!TB.active);
  // ... and the 2 s window: on a slow link the third BUSY comes back more than 2 s after the CLOSE, so it is the last.
  Fresh();ClosingFor=60;LinkDelay=.6;at=Closed();double closedAt=Log[at-1].at;[TB reopen];Step(10);
  CHECK(Count(at,TM_OPEN,-1)==3&&Nth(at,TM_OPEN,1)->at-closedAt<2&&Nth(at,TM_OPEN,2)->at-closedAt>=2);
  CHECK(!TB.active&&[TB.note isEqual:busy]);
  // A RESUME from the glasses (-reopen) starts a fresh count once the page is free.
  ClosingFor=0;ClosingUntil=-1;at=Logged;[TB reopen];Step(2);CHECK(Count(at,TM_OPEN,TM_OK)==1&&GM.active&&TB.active);

  // 3. No recent CLOSE of ours: unchanged, one OPEN and quiet.
  Fresh();OtherPage=YES;at=Logged;[TB openWithCover:nil lyrics:nil];Step(10);      // navigation on screen, no CLOSE at all
  CHECK(Count(at,TM_OPEN,-1)==1&&Count(at,TM_OPEN,TM_BUSY)==1&&!TB.active&&[TB.note isEqual:busy]);
  Fresh();at=Closed();Step(3);OtherPage=YES;[TB reopen];Step(10);                  // the CLOSE was 3 s ago
  CHECK(Count(at,TM_OPEN,-1)==1&&!TB.active&&[TB.note isEqual:busy]);

  // 4. -reopen while the CLOSE is still in flight ("Show on glasses" off and on again): the CLOSE completes, the bridge stays
  // active and the OPEN follows. With the page closing it is BUSY and retried.
  Fresh();at=Logged;[TB close];CHECK(TB.busy&&Pending.count==1);[TB reopen];CHECK(TB.active);Step(2);
  CHECK(Nth(at,TM_CLOSE,0)&&Nth(at,TM_CLOSE,0)->result==TM_OK&&Count(at,TM_OPEN,TM_OK)==1&&Nth(at,TM_OPEN,0)->at>Nth(at,TM_CLOSE,0)->at);
  CHECK(TB.active&&GM.active&&!TB.busy);
  Fresh();ClosingFor=.4;at=Logged;[TB close];[TB reopen];Step(3);
  CHECK(Count(at,TM_OPEN,TM_BUSY)==1&&Count(at,TM_OPEN,TM_OK)==1&&TB.active&&GM.active);
  // CLOSE, then a new generation's OPEN while the CLOSE is in flight (a track change right after the page closed).
  Fresh();ClosingFor=.4;at=Logged;[TB close];CHECK(TB.busy);[TB openWithCover:nil lyrics:nil];Step(3);
  CHECK(Count(at,TM_CLOSE,TM_OK)==1&&Count(at,TM_OPEN,TM_BUSY)==1&&Count(at,TM_OPEN,TM_OK)==1&&TB.active&&GM.active);
  // Off, on and off again while the CLOSE is in flight: the last word is close, so nothing follows the CLOSE.
  Fresh();at=Logged;[TB close];[TB reopen];[TB close];Step(5);CHECK(Count(at,TM_CLOSE,-1)==1&&Count(at,TM_OPEN,-1)==0&&!TB.active);
  // The glasses closed the page on their own and said nothing (TMG26 and older): the CLOSE
  // is answered NO_SESSION. A -reopen during it still goes out, and that refusal starts no retry window.
  Fresh();GM.active=false;at=Logged;[TB close];[TB reopen];Step(2);
  CHECK(Count(at,TM_CLOSE,TM_NO_SESSION)==1&&Count(at,TM_OPEN,TM_OK)==1&&TB.active&&GM.active);
  Fresh();GM.active=false;at=Logged;[TB close];Step(.3);CHECK(Count(at,TM_CLOSE,TM_NO_SESSION)==1&&!TB.active);
  OtherPage=YES;[TB reopen];Step(5);CHECK(Count(at,TM_OPEN,-1)==1&&!TB.active);   // no CLOSE of ours completed: no retry
  // ... also when the refused CLOSE belongs to an older generation (-openWithCover: while it was in flight).
  Fresh();GM.active=false;OtherPage=YES;at=Logged;[TB close];[TB openWithCover:nil lyrics:nil];Step(5);
  CHECK(Count(at,TM_CLOSE,TM_NO_SESSION)==1&&Count(at,TM_OPEN,-1)==1&&!TB.active&&[TB.note isEqual:busy]);
  // Without a reopen the CLOSE still ends the session: nothing follows it.
  Fresh();at=Closed();Step(5);CHECK(Logged==at&&!TB.active);

  // 5. A -close after the BUSY wins over the pending retry: no OPEN after it.
  Fresh();ClosingFor=60;at=Closed();[TB reopen];Step(.3);
  CHECK(Count(at,TM_OPEN,TM_BUSY)==1&&TB.active&&!TB.busy);   // the retry is waiting
  [TB close];Step(5);CHECK(Count(at,TM_OPEN,-1)==1&&!TB.active);
  // ... and a -close while that OPEN is in flight: the BUSY answer goes quiet, no retry.
  Fresh();ClosingFor=60;at=Closed();Step(.2);[TB reopen];CHECK(TB.busy&&Pending.count==1&&Count(at,TM_OPEN,-1)==0);
  [TB close];Step(5);CHECK(Count(at,TM_OPEN,-1)==1&&!TB.active);

  // 6. A trip's start closes the page (-closeForTrip) also after a lost packet, which fails the bridge. A clock was lost: one CLOSE.
  Fresh();[TB changed];Drain();[Pending removeAllObjects];VNow+=16;[TB pump];CHECK(TB.busy&&!TB.active&&GM.active);
  at=Logged;[TB closeForTrip];CHECK(TB.closing);Step(1);CHECK(Count(at,TM_CLOSE,-1)==1&&!GM.active&&!TB.active&&!TB.busy);
  // The next song's OPEN was lost, so the glasses still show the song before: the second CLOSE names that one. A later OPEN works as before.
  Fresh();LostOpen();CHECK(TB.busy&&GM.active);at=Logged;[TB closeForTrip];Step(1);
  CHECK(Count(at,TM_CLOSE,TM_NO_SESSION)==1&&Count(at,TM_CLOSE,TM_OK)==1&&!GM.active&&!TB.active&&!TB.busy);
  [TB reopen];Step(1);CHECK(GM.active&&TB.active&&!TB.busy);
  // The glasses had closed the page themselves: nothing opens, and the bridge is at rest.
  Fresh();LostOpen();GM.active=false;at=Logged;[TB closeForTrip];Step(1);
  CHECK(Count(at,TM_CLOSE,TM_NO_SESSION)==2&&Count(at,TM_OPEN,-1)==0&&!TB.active&&!TB.busy);
  // The same, and that OPEN had arrived, only its answer was lost: the second CLOSE is STALE, which is no failure here.
  Fresh();[TB openWithCover:nil lyrics:nil];Drain();{NSData *d=Pending[0][@"data"];TMPacket p;CHECK(tm_decode(d.bytes,d.length,&p)&&tm_receive(&GM,&p,(uint32_t)(VNow*1000))==TM_OK);}
  [Pending removeAllObjects];VNow+=16;[TB pump];GM.active=false;at=Logged;[TB closeForTrip];Step(1);
  CHECK(Count(at,TM_CLOSE,TM_NO_SESSION)==1&&Count(at,TM_CLOSE,TM_STALE)==1&&!TB.active&&!TB.busy&&[TB.note isEqual:TIOText(@"music.bridge.noSession")]);
  // No answer to this CLOSE either: after 4 s the phone forgets the page, so that the trip can start.
  Fresh();LostOpen();[TB closeForTrip];Drain();CHECK(Pending.count==1);[Pending removeAllObjects];Step(3.9);CHECK(TB.busy);Step(.2);CHECK(!TB.busy&&!TB.active);
  // Asked again while that CLOSE is out (Reconnect glasses tapped, a trip ended and begun again): it stays the same 4 s.
  Fresh();LostOpen();[TB closeForTrip];Drain();[Pending removeAllObjects];Step(2);at=Logged;[TB closeForTrip];CHECK(TB.closing);Step(2.1);CHECK(!TB.busy&&!TB.active&&Logged==at);
  // Show on glasses, or a new song, between the two CLOSEs: the page opens, and the next CLOSE names that page, not the old one.
  for(int k=0;k<2;k++){
   Fresh();LostOpen();at=Logged;[TB closeForTrip];for(int i=0;i<100&&!Count(at,TM_CLOSE,TM_NO_SESSION);i++)Step(.01);CHECK(TB.closing&&!TB.busy);
   if(k)[TB openWithCover:nil lyrics:nil];else [TB reopen];Step(1);CHECK(GM.active&&TB.active&&Count(at,TM_CLOSE,-1)==1);
   Closed();
  }
  // Only the answer to a part of the cover was lost, so the glasses have more of it than the phone knows. The next OPEN starts it over.
  Fresh();[TB assetsCover:[NSMutableData dataWithLength:TM_COVER_BYTES] lyrics:nil];[TB pump];Drain();CHECK(Pending.count==1);
  {NSData *d=Pending[0][@"data"];TMPacket p;CHECK(tm_decode(d.bytes,d.length,&p)&&p.op==TM_COVER&&tm_receive(&GM,&p,(uint32_t)(VNow*1000))==TM_OK);}
  [Pending removeAllObjects];VNow+=16;[TB pump];[TB closeForTrip];Step(1);CHECK(!GM.active&&!TB.active);[TB reopen];Step(3);CHECK(GM.active&&GM.cover_ready&&TB.active);
  // No packet lost, but the page is closed before the next song's OPEN has gone out: again the song before is the one to name.
  Fresh();at=Logged;[TB changed];[TB openWithCover:nil lyrics:nil];[TB close];Step(1);
  CHECK(Count(at,TM_CLOSE,TM_OK)==1&&Count(at,TM_OPEN,-1)==0&&!GM.active&&!TB.active);

  // 7. The glasses say that the page closed (event 6): the note says so at once, and nothing more is sent. The back key (TM_OK) leaves the
  // lyrics and the cover on the glasses, so opening the same song again sends neither. A page that closed by itself (TM_BUSY) can have gone
  // together with the glasses' menu and all they held: opening the same song again sends both.
  Logged=0;
  for(int itself=0;itself<2;itself++){
   Fresh();[TB assetsCover:[NSMutableData dataWithLength:TM_COVER_BYTES] lyrics:@[@{@"ms":@0,@"text":@"line"}]];Step(4);
   NSString *closedNote=TIOText(@"music.bridge.noSession");CHECK(GM.lyrics_ready&&GM.cover_ready&&!TB.busy&&![TB.note isEqual:closedNote]);
   GM.active=GM.awake=false;at=Logged;
   [TB consume:MusicReply(TM_VIEW_CLOSED,itself?TM_BUSY:TM_OK,0,GM.sid,GM.generation,GM.sequence,80)];
   CHECK(!TB.active&&[TB.note isEqual:closedNote]);Step(25);CHECK(Logged==at&&[TB.note isEqual:closedNote]);
   if(itself)memset(&GM,0,sizeof GM);
   [TB reopen];Step(4);CHECK(TB.active&&GM.active&&GM.lyrics_ready&&GM.cover_ready&&Count(at,TM_OPEN,-1)==1);
   CHECK((Count(at,TM_LYRICS,-1)>0)==itself&&(Count(at,TM_COVER,-1)>0)==itself);
  }

  // 8. -whenAwake: one QUERY, and the word comes once, only for a page that is up and lit. Nothing on the glasses changes.
  __block unsigned lit=0;void(^then)(void)=^{lit++;};
  void(^link)(TIOProtocolLink)=^(TIOProtocolLink state){Link=state;[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];};
  Fresh();Step(1);{at=Logged;uint32_t wake=GM.wake_tick,gen=GM.generation;[TB whenAwake:then];CHECK(!lit);Step(3);
   CHECK(lit==1&&Logged==at+1&&Log[at].op==TM_QUERY&&Log[at].result==TM_OK&&GM.wake_tick==wake&&GM.generation==gen&&TB.active);}
  lit=0;GM.awake=false;at=Logged;[TB whenAwake:then];Step(3);CHECK(!lit&&Count(at,TM_QUERY,TM_OK)==1&&Logged==at+1&&!GM.awake&&TB.active);   // dark: it stays dark
  GM.active=false;at=Logged;[TB whenAwake:then];Step(3);CHECK(!lit&&Count(at,TM_QUERY,TM_NO_SESSION)==1&&Logged==at+1&&!TB.active);   // closed: the bridge rests
  at=Logged;[TB whenAwake:then];Step(3);CHECK(!lit&&Logged==at);   // nothing is sent for a page the bridge knows closed
  [TB reopen];Step(1);CHECK(GM.active&&TB.active&&!lit);
  // The word may open the next song at once. Asked twice, the last one counts, and one that was asked before an OPEN or a CLOSE is forgotten.
  Fresh();Step(1);at=Logged;{__block unsigned old=0;[TB whenAwake:^{old++;}];[TB whenAwake:^{lit++;[TB openWithCover:nil lyrics:nil];}];Step(2);CHECK(!old&&lit==1&&Count(at,TM_OPEN,TM_OK)==1);}
  for(int k=0;k<2;k++){Fresh();Step(1);lit=0;[TB changed];[TB whenAwake:then];if(k)[TB close];else [TB reopen];Step(3);CHECK(!lit&&TB.active==!k);}
  // The wearer closes the page while the look's answer is in and its file event is not yet: no word.
  Fresh();Step(1);lit=0;[TB whenAwake:then];Drain();CHECK(Pending.count==1);{NSDictionary *f=Pending[0];[Pending removeAllObjects];TMPacket p;CHECK(tm_decode([f[@"data"] bytes],[f[@"data"] length],&p)&&p.op==TM_QUERY&&tm_receive(&GM,&p,(uint32_t)(VNow*1000))==TM_OK);
   [TB consume:MusicReply(TM_ACK,TM_OK,3,p.sid,p.generation,p.sequence,0)];GM.active=GM.awake=false;[TB consume:MusicReply(TM_VIEW_CLOSED,TM_OK,0,p.sid,p.generation,p.sequence,81)];
   at=Logged;[TB consume:FileEvent(f[@"native"])];Step(3);CHECK(!lit&&!TB.active&&!TB.busy&&Logged==at);}
  // The link is lost before the look went out, and while it is out: no word, and at link-up nothing but the regular clock.
  Fresh();Step(1);lit=0;[TB changed];[TB whenAwake:then];link(TIOProtocolLinkDown);at=Logged;Step(1);link(TIOProtocolLinkUp);Step(3);CHECK(!lit&&!Count(at,TM_QUERY,-1)&&!Count(at,TM_OPEN,-1));
  Fresh();Step(1);[TB whenAwake:then];CHECK(TB.busy);link(TIOProtocolLinkDown);Step(1);link(TIOProtocolLinkUp);Step(3);CHECK(!lit&&!TB.busy);

  // 9. An OPEN that has not gone out when the link is lost: it never does. The page went with the link, so the next OPEN of the song sends its lyrics again.
  for(int k=0;k<2;k++){
   Fresh();[TB assetsCover:nil lyrics:@[@{@"ms":@0,@"text":@"line"}]];Step(2);CHECK(GM.lyrics_ready);at=Logged;
   [TB changed];CHECK(TB.busy);if(k)[TB openWithCover:nil lyrics:@[@{@"ms":@0,@"text":@"next"}]];else [TB reopen];
   link(TIOProtocolLinkDown);memset(&GM,0,sizeof GM);Step(2);CHECK(!TB.active&&!Count(at,TM_OPEN,-1));link(TIOProtocolLinkUp);Step(5);CHECK(!Count(at,TM_OPEN,-1)&&!GM.active&&!TB.busy);
   [TB reopen];Step(3);CHECK(GM.active&&GM.lyrics_ready&&Count(at,TM_OPEN,TM_OK)==1);
  }
  // An OPEN that is out when the link is lost is out: when its answer still comes, the page is up. One asked for while the link is down (the switch) waits for it.
  Fresh();[TB openWithCover:nil lyrics:nil];CHECK(TB.busy);link(TIOProtocolLinkDown);Step(1);CHECK(GM.active&&TB.active&&!TB.busy);link(TIOProtocolLinkUp);
  at=Logged;[TB close];Step(1);link(TIOProtocolLinkDown);[TB reopen];Step(1);CHECK(!Count(at,TM_OPEN,-1));link(TIOProtocolLinkUp);Step(1);CHECK(Count(at,TM_OPEN,TM_OK)==1&&TB.active);
  // The lost link does not take back a CLOSE.
  Fresh();[TB changed];[TB close];link(TIOProtocolLinkDown);Step(1);CHECK(GM.active&&TB.closing);link(TIOProtocolLinkUp);Step(1);CHECK(!GM.active&&!TB.active);

  // 10. The wearer closes a page that is not the bridge's newest one: the glasses put the numbers of the page's own song into the event, and send
  // it up to three times. The owner hears of it once, and the page that was on its way does not stay.
  __block unsigned told=0;void(^count)(NSDictionary *)=^(NSDictionary *q){if([q[@"event"] unsignedIntValue]==TM_VIEW_CLOSED)told++;};
  void(^back)(uint32_t,uint32_t,unsigned,uint32_t)=^(uint32_t sid,uint32_t gen,unsigned result,uint32_t request){for(int i=0;i<3;i++)[TB consume:MusicReply(TM_VIEW_CLOSED,result,0,sid,gen,1,request)];};
  NSArray *next=@[@{@"ms":@0,@"text":@"next"}];
  // The next song's OPEN waits behind a clock packet: it never goes out. Opened again, the song has its lyrics.
  Fresh();TB.command=count;Step(1);{at=Logged;uint32_t sid=GM.sid,gen=GM.generation;[TB changed];CHECK(TB.busy);[TB openWithCover:nil lyrics:next];
   GM.active=GM.awake=false;told=0;back(sid,gen,TM_OK,90);CHECK(told==1&&!TB.active&&[TB.note isEqual:TIOText(@"music.bridge.noSession")]);
   Step(25);CHECK(told==1&&Logged==at+1&&Log[at].op==TM_CLOCK&&!TB.busy&&!GM.active);
   [TB reopen];Step(2);CHECK(GM.active&&GM.lyrics_ready&&TB.active&&Count(at,TM_OPEN,TM_OK)==1);}
  // That OPEN is out: a CLOSE follows it, also when a third song waits behind it already. The page is still closing when it arrives: BUSY, and quiet.
  for(int k=0;k<3;k++){
   Fresh();TB.command=count;Step(1);at=Logged;uint32_t sid=GM.sid,gen=GM.generation;[TB openWithCover:nil lyrics:next];CHECK(TB.busy);if(k==1)[TB openWithCover:nil lyrics:next];
   GM.active=GM.awake=false;if(k==2)ClosingUntil=VNow+.4;told=0;back(sid,gen,TM_OK,91);CHECK(told==1);Step(25);
   CHECK(told==1&&!GM.active&&!TB.active&&!TB.busy&&Count(at,TM_OPEN,-1)==1&&Count(at,TM_CLOSE,TM_OK)==(k<2)&&!Count(at,TM_CLOCK,-1));
   [TB reopen];Step(2);CHECK(GM.active&&GM.lyrics_ready&&TB.active&&!TB.busy);
  }
  // A page from before the app started again, and nothing opened since.
  memset(&GM,0,sizeof GM);TB=[TMMusicBridge new];TB.clock=^NSTimeInterval{return VNow;};TB.command=count;at=Logged;told=0;back(5,3,TM_OK,92);
  CHECK(told==1&&!TB.active);Step(3);CHECK(Logged==at&&told==1);
  // The newer page is confirmed: a late copy of the old close changes nothing, not even when it comes once more while the next song waits.
  Fresh();TB.command=count;{uint32_t sid=GM.sid,gen=GM.generation;[TB openWithCover:nil lyrics:nil];Step(1);CHECK(GM.active&&GM.generation==gen+1);told=0;at=Logged;
   back(sid,gen,TM_OK,93);CHECK(!told&&TB.active);[TB openWithCover:nil lyrics:nil];back(sid,gen,TM_OK,93);Step(2);CHECK(!told&&TB.active&&GM.active&&GM.generation==gen+2&&!Count(at,TM_CLOSE,-1));}
  // An older page that closed by itself (TM_BUSY) is not the wearer's word: the next song's OPEN goes on, waiting or out.
  for(int k=0;k<2;k++){Fresh();TB.command=count;Step(1);uint32_t sid=GM.sid,gen=GM.generation;if(k)[TB changed];[TB openWithCover:nil lyrics:nil];GM.active=GM.awake=false;told=0;back(sid,gen,TM_BUSY,94);
   Step(2);CHECK(!told&&TB.active&&GM.active&&GM.generation==gen+1);}

  [NSFileManager.defaultManager removeItemAtPath:Root error:nil];
  printf("music-bridge-busy: PASS (%u checks)\n",Checks);
 }
 return 0;
}
