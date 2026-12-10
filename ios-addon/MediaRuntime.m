#import "MediaSwitch.h"
#import "MediaFeed.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "AppPresence.h"
#import "TDPhoneRun.h"
#include "diagnostics.h"
#import <UIKit/UIKit.h>
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif
/* The app's switch link and feed. The phone keeps the glasses' last stored switch value (off by default) so the music
 * player can decide before the first reply of a session. */
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSString *const StoredKey=@"TurboMediaAnyAppV1";
static uint32_t(^CapsSource)(double after);
static BOOL(^CapsRefresh)(void);
static BOOL Wanted,HasWanted;   // the value the page shows while a SET is in flight
void TIOMediaSetCapsSource(uint32_t(^caps)(double after),BOOL(^refresh)(void)){CapsSource=[caps copy];CapsRefresh=[refresh copy];}
// The runtime's clock and timers (systemUptime and dispatch_after on the main queue); host tests replace both.
static double(^ClockSource)(void);static void(^AfterSource)(double seconds,dispatch_block_t block);
void TIOMediaSetTimeSource(double(^clock)(void),void(^after)(double seconds,dispatch_block_t block)){ClockSource=[clock copy];AfterSource=[after copy];}
static double Now(void){return ClockSource?ClockSource():NSProcessInfo.processInfo.systemUptime;}
static void After(double seconds,dispatch_block_t block){
 if(AfterSource){AfterSource(seconds,block);return;}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),block);
}
/* TD_CAP_PHONE_MEDIA, latched for the current peer and link. The caps of a status sample read 0 once the sample is older
 * than TDGlassesCapsFreshSeconds and nothing asks again during playback, so the bit itself is kept. It is set by a status
 * with the bit that arrived after the last clear, or by a turbo_media_v1 record (TMN1) from the current peer on this link:
 * only TMG24 firmware with the switch on sends one, and it needs no ask, so it also works in the background and after a
 * same-glasses reconnect (the glasses send their set again when the link comes up). It is cleared by a link drop, a
 * device change, another peer, and any fresh status without the bit. A status from before a clear never counts again, and
 * after a link drop a record counts only once the link is reported up again, so glasses that came back as TMG23 (a
 * rollback) are not asked anything until a status of theirs says otherwise. Main queue only. */
static BOOL Latched,AwaitLinkUp;static NSString *LatchedPeer;static double ClearedAt;
/* What the wire-log build's feed rows show (TIOMediaWireLogSnapshot): counts of turbo_media_v1 messages and TMR: replies, the
 * last of each, TMS: requests sent, and what set the latch. Numbers only, in every build (a few increments); only wire-log
 * builds read them. Main queue only. */
enum {LatchByNone,LatchByStatus,LatchByRecord};
static struct {
 unsigned long records,good,bad,otherPeer,notLive,replies,requests,requestsFailed;
 double lastRecordAt,lastReplyAt;uint8_t replyOp,replyOn,replyResult,replyLive;int latchBy;
} Counts={.lastRecordAt=-1,.lastReplyAt=-1};
static void StopAsking(void);
static void Unlatch(void){Latched=NO;LatchedPeer=nil;ClearedAt=Now();Counts.latchBy=LatchByNone;StopAsking();}
static uint32_t StatusCaps(void){return CapsSource?CapsSource(ClearedAt):0;}   // a fresh status of this peer since the last clear, or 0
static void Post(void){dispatch_async(dispatch_get_main_queue(),^{[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];});}
static TIOMediaFeed *Feed(void);
static BOOL LastOn;
static TIOMediaSwitchLink *Link(void){
 static TIOMediaSwitchLink *link;static dispatch_once_t once;
 dispatch_once(&once,^{
  LastOn=[NSUserDefaults.standardUserDefaults boolForKey:StoredKey];
  link=[[TIOMediaSwitchLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{
   id stage=TIOOTAFlashStatus()[@"stage"];
   return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState)&&[stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
  } clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(NSData *data){
   BOOL sent=TIOProtocolSendBusiness(15,data);Counts.requests++;if(!sent)Counts.requestsFailed++;
#if TIO_WIRE_LOG
   // The addon sends TMS: itself, past the channel the wire log records: note the request's numbers so it pairs with its reply.
   uint8_t raw[32];TMQCommand q;
   if(tms_uncarrier(data.bytes,data.length,raw,false)&&tmq_decode(raw,32,&q))TIOWireLogNativeNote(@"media.tms",@{@"request":@(q.request),@"op":@(q.op),@"on":@(q.on),@"sent":@(sent)});
#endif
   return sent;
  }];
  __weak TIOMediaSwitchLink *weak=link;
  link.changed=^{
   TIOMediaSwitchLink *l=weak;
   // Read the fields after -status has returned: changed can run inside it.
   dispatch_async(dispatch_get_main_queue(),^{
    if(!l)return;NSDictionary *s=l.status;
    if([s[@"known"]boolValue]){BOOL on=[s[@"on"]boolValue];if(on!=[NSUserDefaults.standardUserDefaults boolForKey:StoredKey])[NSUserDefaults.standardUserDefaults setBool:on forKey:StoredKey];}
    if(!l.busy)HasWanted=NO;
    BOOL on=TIOMediaSwitchOn();if(LastOn&&!on)[Feed() clear];LastOn=on;
    [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
   });
  };
 });
 return link;
}
static TIOMediaFeed *Feed(void){
 static TIOMediaFeed *feed;static dispatch_once_t once;
 dispatch_once(&once,^{
  // The feed asks the glasses to send a missing set again only while latched: an unlatched phone sends no TMS:.
  feed=[[TIOMediaFeed alloc]initWithClock:^{return NSProcessInfo.processInfo.systemUptime;} query:^{if(TIOMediaSupported())(void)[Link() query];}];
  feed.changed=^{Post();};
 });
 return feed;
}
BOOL TIOMediaSupported(void){
 NSString *peer=TIOProtocolDevice();
 if(LatchedPeer&&![LatchedPeer isEqual:peer])Unlatch();
 uint32_t caps=StatusCaps();
 if(caps){Latched=(caps&TD_CAP_PHONE_MEDIA)!=0&&peer.length>0;LatchedPeer=Latched?[peer copy]:nil;Counts.latchBy=Latched?LatchByStatus:LatchByNone;}
 return Latched;
}
/* Asking for a status until one of this link arrives: after the link comes up, a device change or the app becoming active
 * (each while the switch is stored on), and when the Music page opens. Asks go out at the start and then after gaps of 5,
 * 10, 20, 40, 80 and from then on TDGlassesCapsRefreshSeconds (120 s), so glasses that never answer (stock firmware) get
 * at most one ask per 120 s once the gaps have grown, and TMG23 glasses, which answer the first, get one. When a status
 * arrives: the latch follows it, the change is posted, and with bit 15 the switch query goes out once. A record latch
 * alone sends nothing. The diagnostics read refuses while the app is not active; the ask is then simply tried again. */
static NSUInteger AskEpoch;static BOOL Asking;static double AskGap,NextAsk;
static const double AskFirstGap=5;
static void StopAsking(void){AskEpoch++;Asking=NO;}
static BOOL LinkLive(void){return TIOProtocolDevice().length&&TIOProtocolLinkState()!=TIOProtocolLinkDown;}
static void AskTick(NSUInteger epoch){
 if(epoch!=AskEpoch)return;
 if(!LinkLive()){Asking=NO;return;}
 if(StatusCaps()){Asking=NO;if(TIOMediaSupported())(void)[Link() query];Post();return;}
 double now=Now();
 if(now>=NextAsk){if(CapsRefresh)(void)CapsRefresh();NextAsk=now+AskGap;AskGap=MIN(AskGap*2,(double)TDGlassesCapsRefreshSeconds);}
 After(1,^{AskTick(epoch);});
}
static void StartAsking(double first){
 if(Asking||!CapsRefresh||!LinkLive()||StatusCaps())return;
 Asking=YES;AskGap=AskFirstGap;NextAsk=Now()+first;NSUInteger epoch=++AskEpoch;
 if(first<=0)AskTick(epoch);else After(first,^{AskTick(epoch);});
}
static BOOL StoredOn(void){return [NSUserDefaults.standardUserDefaults boolForKey:StoredKey];}
BOOL TIOMediaSwitchOn(void){TIOMediaSwitchLink *l=Link();return l.known?l.on:[NSUserDefaults.standardUserDefaults boolForKey:StoredKey];}
NSDictionary *TIOMediaSwitchStatus(void){
 NSMutableDictionary *s=[Link().status mutableCopy];
 s[@"wanted"]=@(HasWanted&&Link().busy?Wanted:TIOMediaSwitchOn());
 return s;
}
void TIOMediaSwitchSet(BOOL on){
 NSCAssert(NSThread.isMainThread,@"main only");
 Wanted=on;HasWanted=YES;
 if(!on){[Feed() clear];}   // off stops the glasses source at once, whatever the reply
 [Link() setOn:on];
 if(!Link().busy)HasWanted=NO;
 Post();
}
void TIOMediaRefresh(void){
 NSCAssert(NSThread.isMainThread,@"main only");
 if(!TIOProtocolDevice().length)return;
 if(TIOMediaSupported()){(void)[Link() query];return;}
 StartAsking(0);   // nothing while a status of this link says no, or while asking already
}
BOOL TIOMediaSourceAvailable(void){return TIOMediaSupported()&&TIOMediaSwitchOn();}
NSDictionary *TIOMediaNowPlaying(void){
 TIOMediaFeed *f=Feed();NSDictionary *t=f.track,*s=f.state;if(!t)return nil;
 double position=[f positionMsAt:NSProcessInfo.processInfo.systemUptime];
 return @{@"title":t[@"title"],@"artist":t[@"artist"],@"album":t[@"album"],@"duration_ms":t[@"duration_ms"],@"generation":t[@"generation"],
          @"progress_ms":@(position<0?0:position),@"playing":@([s[@"playing"]boolValue]),@"rate":@(s?[s[@"stopped"]boolValue]?0:[s[@"rate"]doubleValue]:0)};
}
BOOL TIOMediaIsMessage(NSDictionary *e){return TIOMediaSwitchIsReply(e)||TIOMediaFeedMessage(e,NULL,NULL);}
BOOL TIOMediaConsume(NSDictionary *e){
 NSCAssert(NSThread.isMainThread,@"main only");
 TMRReply reply;
 if(TIOMediaSwitchDecodeReply(e,&reply)){Counts.replies++;Counts.lastReplyAt=Now();Counts.replyOp=reply.op;Counts.replyOn=reply.on;Counts.replyResult=reply.result;Counts.replyLive=reply.live;}
 if([Link() consume:e])return YES;
 TMNRecord record;BOOL decoded=NO;NSString *peer=TIOProtocolDevice();
 if(!TIOMediaFeedMessage(e,&record,&decoded))return NO;
 Counts.records++;Counts.lastRecordAt=Now();
 if(!decoded)Counts.bad++;
 else if(!peer.length||![e[@"message"][@"deviceId"]isEqual:peer])Counts.otherPeer++;
 else if(AwaitLinkUp||TIOProtocolLinkState()==TIOProtocolLinkDown)Counts.notLive++;
 else Counts.good++;
 // A well-formed record from the current peer on a live link (after a drop: once it is reported up again) latches first,
 // so the feed and the player take it at once.
 if(decoded&&peer.length&&[e[@"message"][@"deviceId"]isEqual:peer]&&!AwaitLinkUp&&TIOProtocolLinkState()!=TIOProtocolLinkDown){
  if(LatchedPeer&&![LatchedPeer isEqual:peer])Unlatch();
  if(!Latched){Latched=YES;LatchedPeer=[peer copy];Counts.latchBy=LatchByRecord;Post();}
 }
 return [Feed() consume:e peer:peer];
}
void TIOMediaStart(void){
 NSCAssert(NSThread.isMainThread,@"main only");static dispatch_once_t once;
 dispatch_once(&once,^{
  (void)Link();(void)Feed();NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
  __block NSString *last=[TIOProtocolDevice() copy];
  // A link drop or another device ends what the feed knows; when the link is back, or another device is there, ask for
  // a status (first ask 5 s later) while the switch is stored on. Records latch again only after the link is back up.
  [center addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   TIOProtocolLink state=TIOProtocolLinkState();
   if(state==TIOProtocolLinkDown){Unlatch();AwaitLinkUp=YES;[Feed() clear];[Link() cancel];return;}
   if(state==TIOProtocolLinkUp){AwaitLinkUp=NO;if(StoredOn())StartAsking(AskFirstGap);}
  }];
  [center addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   NSString *peer=[TIOProtocolDevice() copy];if([peer isEqual:last]||(!peer.length&&!last.length))return;
   last=peer;Unlatch();[Feed() clear];Post();
   if(peer.length&&StoredOn())StartAsking(AskFirstGap);
  }];
  // Back in the foreground: asks made in the background were refused, so start again from the first gap.
  [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   if(!StoredOn()||StatusCaps()||Latched)return;
   StopAsking();StartAsking(0);
  }];
  /* Control Center or a call only interrupts (AppPresence.h): a request under way finishes; a real background drops it. */
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:center left:^{[Link() cancel];} back:nil];
 });
}
#if TIO_WIRE_LOG
NSDictionary *TIOMediaWireLogSnapshot(void){
 NSCAssert(NSThread.isMainThread,@"main only");
 BOOL latched=TIOMediaSupported();double now=Now();TIOMediaFeed *f=Feed();uint32_t caps=StatusCaps();
 // Why the latch is off, in the order that decides it.
 NSString *why=latched?(Counts.latchBy==LatchByRecord?@"record":@"status"):!TIOProtocolDevice().length?@"noGlasses":
  TIOProtocolLinkState()==TIOProtocolLinkDown?@"linkDown":AwaitLinkUp?@"awaitingLinkUp":caps?@"statusWithoutBit":@"noStatus";
 return @{@"latched":@(latched),@"why":why,@"asking":@(Asking),@"nextAsk":@(Asking?MAX(0,NextAsk-now):-1),
          @"records":@(Counts.records),@"good":@(Counts.good),@"bad":@(Counts.bad),@"otherPeer":@(Counts.otherPeer),@"notLive":@(Counts.notLive),
          @"lastRecordAge":@(Counts.lastRecordAt<0?-1:now-Counts.lastRecordAt),
          @"setsComplete":@(f.setsComplete),@"setsDropped":@(f.setsDropped),@"pendingSets":@(f.pendingSets),@"resendQueries":@(f.resendQueries),
          @"requests":@(Counts.requests),@"requestsFailed":@(Counts.requestsFailed),@"replies":@(Counts.replies),
          @"lastReplyAge":@(Counts.lastReplyAt<0?-1:now-Counts.lastReplyAt),@"replyOp":@(Counts.replyOp),@"replyOn":@(Counts.replyOn),
          @"replyResult":@(Counts.replyResult),@"replyLive":@(Counts.replyLive),@"switchOn":@(TIOMediaSwitchOn())};
}
static NSString *Age(NSNumber *seconds){double s=seconds.doubleValue;return s<0?@"never":[NSString stringWithFormat:@"%.0f s ago",s];}
NSArray<NSArray<NSString *> *> *TIOMediaWireLogRows(void){
 NSDictionary *d=TIOMediaWireLogSnapshot();
 NSDictionary *whys=@{@"record":@"on, from a record",@"status":@"on, from status bit 15",@"noGlasses":@"off, no glasses",@"linkDown":@"off, link down",
                      @"awaitingLinkUp":@"off, waiting for link-up",@"statusWithoutBit":@"off, status without bit 15",@"noStatus":@"off, no status yet"};
 NSArray *results=@[@"ok",@"blocked",@"invalid",@"storage",@"unavailable"],*lives=@[@"off",@"waiting",@"installed",@"running",@"restart",@"refused"];
 unsigned result=[d[@"replyResult"]unsignedIntValue],live=[d[@"replyLive"]unsignedIntValue];
 NSString *reply=[d[@"lastReplyAge"]doubleValue]<0?@"none":[NSString stringWithFormat:@"%@, on %@, %@, live %@, %@",[d[@"replyOp"]unsignedIntValue]?@"set":@"query",
  [d[@"replyOn"]boolValue]?@"yes":@"no",result<results.count?results[result]:[NSString stringWithFormat:@"%u",result],
  live<lives.count?lives[live]:[NSString stringWithFormat:@"%u",live],Age(d[@"lastReplyAge"])];
 return @[@[@"Feed latch",whys[d[@"why"]]],
          @[@"Feed status asks",[d[@"asking"]boolValue]?[NSString stringWithFormat:@"asking, next in %.0f s",[d[@"nextAsk"]doubleValue]]:@"not asking"],
          @[@"Feed records",[NSString stringWithFormat:@"%@: good %@, bad %@, other glasses %@, link not up %@",d[@"records"],d[@"good"],d[@"bad"],d[@"otherPeer"],d[@"notLive"]]],
          @[@"Feed last record",Age(d[@"lastRecordAge"])],
          @[@"Feed songs",[NSString stringWithFormat:@"complete %@, dropped %@, pending %@, resend asks %@",d[@"setsComplete"],d[@"setsDropped"],d[@"pendingSets"],d[@"resendQueries"]]],
          @[@"Feed switch requests",[NSString stringWithFormat:@"%@ sent (%@ failed), %@ replies",d[@"requests"],d[@"requestsFailed"],d[@"replies"]]],
          @[@"Feed last reply",reply]];
}
#endif
