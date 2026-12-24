#import "MediaSwitch.h"
#import "MediaRemote.h"
#import "MediaFeed.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "AppPresence.h"
#import "TDPhoneRun.h"
#include "diagnostics.h"
#import <UIKit/UIKit.h>
#if TIO_WIRE_LOG
#import "WireLog.h"
#import "MusicPlayer.h"
#endif
/* The app's switch link and feed. Before the glasses' first reply the switch reads on. The phone keeps no copy of it:
 * a stored off would stop the status asks after a link-up, a device change and the app becoming active. App releases up to
 * C37 stored one (TurboMediaAnyAppV1); it is removed once at start.
 */
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSString *const LegacyStoredKey=@"TurboMediaAnyAppV1";   // C37 and earlier; only ever removed now
static uint32_t(^CapsSource)(double after);
static BOOL(^CapsRefresh)(void);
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
 unsigned long records,good,bad,otherPeer,notLive,replies,requests,requestsFailed,remoteRequests,remoteFailed,remoteReplies;
 double lastRecordAt,lastReplyAt;uint8_t replyOp,replyOn,replyResult,replyLive;int latchBy;
} Counts={.lastRecordAt=-1,.lastReplyAt=-1};
static void StopAsking(void),StopQuerying(void),QueryUntilAnswered(void),RemoteProbe(void);
static TIOMediaRemoteLink *Remote(void);
#if TIO_WIRE_LOG
static void StopCounterRead(void);
#endif
static BOOL Answered;   // a switch reply from the current glasses arrived on this link (cleared with the latch)
/* What the Music page's why-line knows of these glasses on this link (TIOMediaUnsupportedReason): a status of theirs said no
 * (kept after the status ages out: age alone never brings back "checking"), and when the first status ask went out. */
static BOOL StatusSaidNo;static double FirstAskAt;
static unsigned AskedTimes;   // AskForSet, for one song on this link
static void Unlatch(void){
 Latched=NO;LatchedPeer=nil;ClearedAt=Now();Counts.latchBy=LatchByNone;StopAsking();Answered=NO;StopQuerying();
 StatusSaidNo=NO;FirstAskAt=0;AskedTimes=0;
 [Remote() reset];   // support is learned again on the next link
#if TIO_WIRE_LOG
 StopCounterRead();   // a counter read in progress ends with the latch
#endif
}
static uint32_t StatusCaps(void){return CapsSource?CapsSource(ClearedAt):0;}   // a fresh status of this peer since the last clear, or 0
static void Post(void){dispatch_async(dispatch_get_main_queue(),^{[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];});}
static TIOMediaFeed *Feed(void);
static BOOL LastOn;
static BOOL Foreground(void){return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState);}
static BOOL OutsideUpdate(void){id stage=TIOOTAFlashStatus()[@"stage"];return [stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;}
static TIOMediaSwitchLink *Link(void){
 static TIOMediaSwitchLink *link;static dispatch_once_t once;
 dispatch_once(&once,^{
  LastOn=YES;
  link=[[TIOMediaSwitchLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{return Foreground()&&OutsideUpdate();} clock:^{return Now();} send:^BOOL(NSData *data){
   BOOL sent=TIOProtocolSendBusiness(TIOFeature_music,15,data);Counts.requests++;if(!sent)Counts.requestsFailed++;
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
    if(!l)return;
    BOOL on=TIOMediaSwitchOn();if(LastOn&&!on)[Feed() clear];LastOn=on;
    [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
   });
  };
 });
 return link;
}
/* The feed's own question, for a song whose set the phone missed. The glasses send a set once per song and link, and iOS often starts the app
 * in the background, where its first records come before RayNeo's first message names the glasses. So this one request, the switch query as
 * always, may also go out in the background: only to latched glasses on a live link, never during a firmware stage, and there no more than
 * three times for one song. Every other query on this link stays in the foreground. */
static const unsigned BackgroundAsks=3;
static uint32_t AskedSong;
static BOOL LinkReady(void);
static BOOL AskForSet(void){
 uint32_t song=Feed().wanted;if(song!=AskedSong){AskedSong=song;AskedTimes=0;}
 if(!Foreground()&&AskedTimes>=BackgroundAsks)return NO;
 if(![Link() queryWhen:^BOOL{return LinkReady();}])return NO;
 AskedTimes++;return YES;
}
static void(^MakePlayer)(void);
void TIOMediaSetPlayer(void(^make)(void)){MakePlayer=[make copy];}
static TIOMediaFeed *Feed(void){
 static TIOMediaFeed *feed;static dispatch_once_t once;
 dispatch_once(&once,^{
  feed=[[TIOMediaFeed alloc]initWithClock:^{return NSProcessInfo.processInfo.systemUptime;} query:^{(void)AskForSet();}];
  feed.changed=^{if(MakePlayer&&TIOMediaNowPlaying())MakePlayer();Post();};   // a player made here still gets the notice
 });
 return feed;
}
BOOL TIOMediaSupported(void){
 NSString *peer=TIOProtocolDevice();
 if(LatchedPeer&&![LatchedPeer isEqual:peer])Unlatch();
 uint32_t caps=StatusCaps();
 if(caps){Latched=(caps&TD_CAP_PHONE_MEDIA)!=0&&peer.length>0;LatchedPeer=Latched?[peer copy]:nil;Counts.latchBy=Latched?LatchByStatus:LatchByNone;StatusSaidNo=!Latched;}
 return Latched;
}
/* Asking for a status until one of this link arrives: after the link comes up, a device change or the app becoming active,
 * and when the Music page opens. Asks go out at the start and then after gaps of 5, 10, 20, 40, 80 and from then on
 * TDGlassesCapsRefreshSeconds (120 s), so glasses that never answer (stock firmware) get at most one ask per 120 s once
 * the gaps have grown, and TMG23 glasses, which answer the first, get one. When a status
 * arrives: the latch follows it, the change is posted, and with bit 15 the switch query goes out (and is repeated until
 * answered, below). A record latch alone sends nothing. The diagnostics read refuses while the app is not active; the ask
 * is then simply tried again. */
static NSUInteger AskEpoch;static BOOL Asking;static double AskGap,NextAsk;
static const double AskFirstGap=5;
static void StopAsking(void){AskEpoch++;Asking=NO;}
static BOOL LinkLive(void){return TIOProtocolDevice().length&&TIOProtocolLinkState()!=TIOProtocolLinkDown;}
// What may go out in the background too: an unlatched phone sends no TMS:.
static BOOL LinkReady(void){return LinkLive()&&!AwaitLinkUp&&TIOMediaSupported()&&OutsideUpdate();}
static void AskTick(NSUInteger epoch){
 if(epoch!=AskEpoch)return;
 if(!LinkLive()){Asking=NO;return;}
 if(StatusCaps()){Asking=NO;if(TIOMediaSupported())QueryUntilAnswered();Post();return;}
 double now=Now();
 if(now>=NextAsk){if(CapsRefresh&&CapsRefresh()&&FirstAskAt<=0)FirstAskAt=now;NextAsk=now+AskGap;AskGap=MIN(AskGap*2,(double)TDGlassesCapsRefreshSeconds);}
 After(1,^{AskTick(epoch);});
}
static void StartAsking(double first){
 if(Asking||!CapsRefresh||!LinkLive()||StatusCaps())return;
 Asking=YES;AskGap=AskFirstGap;NextAsk=Now()+first;NSUInteger epoch=++AskEpoch;
 if(first<=0)AskTick(epoch);else After(first,^{AskTick(epoch);});
}
/* The switch query until this link's reply. A QUERY the runtime sends (a status with bit 15 arriving, the Music page opening,
 * the app becoming active) goes out now, and while latched with no reply from these glasses on this link it goes out again
 * on the status asks' back-off (5, 10, 20, 40, 80, then every 120 s): a lost reply, or a request dropped when the app left
 * the foreground, cannot leave glasses that store off reading on. A reply from this link ends it; a link drop, a device
 * change or another peer clears the reply and stops it (Unlatch). Only ever a QUERY, and only while latched: glasses that are
 * not latched get nothing. A request the link refuses (one in flight, the app not active, a firmware stage) waits for the
 * next gap. */
static NSUInteger QueryEpoch;static double QueryGap,NextQuery;
static void StopQuerying(void){QueryEpoch++;}
static void QueryTick(NSUInteger epoch){
 if(epoch!=QueryEpoch||Answered||!LinkLive()||!TIOMediaSupported())return;
 double now=Now();
 if(now>=NextQuery){(void)[Link() query];NextQuery=now+QueryGap;QueryGap=MIN(QueryGap*2,(double)TDGlassesCapsRefreshSeconds);}
 After(1,^{QueryTick(epoch);});
}
static void QueryUntilAnswered(void){
 StopQuerying();
 if(!TIOMediaSupported())return;
 (void)[Link() query];
 RemoteProbe();
 if(Answered)return;   // this link has its reply: the one query refreshes it
 NextQuery=Now()+AskFirstGap;QueryGap=AskFirstGap*2;NSUInteger epoch=QueryEpoch;After(1,^{QueryTick(epoch);});
}
BOOL TIOMediaSwitchOn(void){TIOMediaSwitchLink *l=Link();return l.known?l.on:YES;}   // the glasses' reply decides; before it, on
/* TMG25 controls (MediaRemote.h): the one remote link. A send needs the latch, a live link and no firmware stage; it is not held
 * back in the background, where the phone usually is when a lens key arrives. Its probe goes out once per link once latched (a
 * status with bit 15, a TMN1 record), and again when the Music page opens and the last answer is 30 s old. */
NSNotificationName const TIOMediaRemoteDidAnswerNotification=@"TIOMediaRemoteDidAnswer";
static const double RemoteReprobeAge=30;
static TIOMediaRemoteLink *Remote(void){
 static TIOMediaRemoteLink *remote;static dispatch_once_t once;
 dispatch_once(&once,^{
  remote=[[TIOMediaRemoteLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{return LinkReady();} clock:^{return Now();} after:^(double seconds,dispatch_block_t block){After(seconds,block);} send:^BOOL(NSData *data){
   BOOL sent=TIOProtocolSendBusiness(TIOFeature_music,15,data);Counts.remoteRequests++;if(!sent)Counts.remoteFailed++;
#if TIO_WIRE_LOG
   // As the switch query: the addon sends past the channel the wire log records, so the request's numbers are noted.
   uint8_t raw[32];TMQCommand q;
   if(tms_uncarrier(data.bytes,data.length,raw,false)&&tmq_decode(raw,32,&q))TIOWireLogNativeNote(@"media.tms",@{@"request":@(q.request),@"op":@(q.op),@"command":@(q.command),@"origin":@(q.origin),@"sent":@(sent)});
#endif
   return sent;
  }];
  remote.changed=^{Post();};
  remote.answered=^(NSDictionary *last){
   dispatch_async(dispatch_get_main_queue(),^{[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaRemoteDidAnswerNotification object:nil userInfo:last];});
  };
 });
 return remote;
}
static void RemoteProbe(void){if(TIOMediaSupported())(void)[Remote() probe];}
// A lens key or a press on glasses that read "no controls" asks the list again (a probe, never op 3; at most once per
// RemoteKeyReprobeAge), so one lost probe answer does not leave the keys dead until the Music page opens. The key itself is not sent.
static const double RemoteKeyReprobeAge=10;
BOOL TIOMediaRemoteSend(uint8_t command,uint8_t origin){
 NSCAssert(NSThread.isMainThread,@"main only");
 if([Remote() send:command origin:origin])return YES;
 if(Remote().support==TIOMediaRemoteNo&&TIOMediaSupported())(void)[Remote() reprobe:RemoteKeyReprobeAge];
 return NO;
}
BOOL TIOMediaRemoteAllows(uint8_t command){return [Remote() allows:command];}
NSDictionary *TIOMediaRemoteState(void){
 TIOMediaRemoteLink *r=Remote();NSMutableDictionary *d=[@{@"support":@(r.support),@"flags":@(r.flags),@"live":@(r.live),@"supported":@(r.supported),@"busy":@(r.busy)} mutableCopy];
 if(r.last)d[@"last"]=r.last;
 return d;
}
static BOOL FeedNotUpdating(void){
 // A switch reply is a point-in-time sample. Only a stopped STATE suspends this feed.
 return [Feed().state[@"stopped"] boolValue];
}
NSDictionary *TIOMediaSwitchStatus(void){
 NSMutableDictionary *s=[Link().status mutableCopy];
 s[@"notUpdating"]=@(FeedNotUpdating());
 s[@"noSong"]=@(Feed().track&&!FeedNotUpdating()&&!TIOMediaNowPlaying());
 return s;
}
void TIOMediaRefresh(void){
 NSCAssert(NSThread.isMainThread,@"main only");
 if(!TIOProtocolDevice().length)return;
 if(TIOMediaSupported()){QueryUntilAnswered();(void)[Remote() reprobe:RemoteReprobeAge];return;}
 StartAsking(0);   // nothing while a status of this link says no, or while asking already
}
/* While the Music page is on screen and the glasses' last answer was on + WAITING (the boot guard has not decided "on" yet,
 * or music from any app did not start on this start), the switch is asked again every 5 s, so the page's waiting line goes
 * once the glasses start it. Nothing is asked while the page is hidden or once the answer is something else. */
static BOOL PageVisible;static NSUInteger PageEpoch;
static const double WaitingRequery=5;
static void WaitingTick(NSUInteger epoch){
 if(epoch!=PageEpoch||!PageVisible)return;
 TIOMediaSwitchLink *l=Link();
 if(TIOMediaSupported()&&l.known&&l.on&&l.live==TMR_LIVE_WAITING&&!l.busy)(void)[l query];
 After(WaitingRequery,^{WaitingTick(epoch);});
}
void TIOMediaPageVisible(BOOL visible){
 NSCAssert(NSThread.isMainThread,@"main only");
 if(visible==PageVisible)return;
 PageVisible=visible;NSUInteger epoch=++PageEpoch;
 if(visible)After(WaitingRequery,^{WaitingTick(epoch);});
}
BOOL TIOMediaSourceAvailable(void){return TIOMediaSupported()&&TIOMediaSwitchOn();}
/* The status ask's answer limit: the longest a question can stay open (TDPhoneRun.h). A status reply
 * after it is not taken, so a first ask unanswered by then will not be answered: stock firmware and builds before the status
 * never answer it. */
static const double AskAnswerLimit=TDStatusFileSeconds+TDAnswerSeconds;
NSString *TIOMediaUnsupportedReason(void){
 if(TIOMediaSupported())return nil;
 if(!LinkLive())return @"notConnected";
 // A status of this link said no (fresh, or aged out since: the last known reason stays until a new answer), or the first
 // ask went unanswered past its limit: these glasses cannot show music from other apps. "checking" only before that.
 if(StatusSaidNo||(FirstAskAt>0&&Now()-FirstAskAt>=AskAnswerLimit))return @"firmware";
 return @"checking";
}
NSDictionary *TIOMediaNowPlaying(void){
 // No song: no set, a set with no text (it cleared), or a feed the glasses marked stopped (only the feed's own flag hides it).
 TIOMediaFeed *f=Feed();NSDictionary *t=f.track,*s=f.state;if(FeedNotUpdating()||(![t[@"title"] length]&&![t[@"artist"] length]&&![t[@"album"] length]))return nil;
 double position=[f positionMsAt:NSProcessInfo.processInfo.systemUptime];
 return @{@"title":t[@"title"],@"artist":t[@"artist"],@"album":t[@"album"],@"duration_ms":t[@"duration_ms"],@"generation":t[@"generation"],@"truncated":t[@"truncated"]?:@0,@"stateDue":@(f.stateDue),
          @"progress_ms":@(position<0?0:position),@"playing":@([s[@"playing"]boolValue]),@"rate":@(s?[s[@"stopped"]boolValue]?0:[s[@"rate"]doubleValue]:0)};
}
#if TIO_WIRE_LOG
static BOOL CountersPage(NSDictionary *e,TMCPage *out);
static BOOL ConsumeCounters(NSDictionary *e);
#endif
BOOL TIOMediaIsMessage(NSDictionary *e){
#if TIO_WIRE_LOG
 if(CountersPage(e,NULL))return YES;
#endif
 return TIOMediaSwitchIsReply(e)||TIOMediaFeedMessage(e,NULL,NULL);
}
// A well-formed record of these glasses on a live link: only TMG24 and later send one.
static void LatchByOwnRecord(NSString *peer){
 if(LatchedPeer&&![LatchedPeer isEqual:peer])Unlatch();
 if(!Latched){Latched=YES;LatchedPeer=[peer copy];Counts.latchBy=LatchByRecord;Post();RemoteProbe();}
}
static NSString *EarlyPeer;static uint32_t EarlySong;   // TIOMediaHeardEarly: the last such record's pair and song
void TIOMediaHeardEarly(NSDictionary *e){
 NSCAssert(NSThread.isMainThread,@"main only");
 TMNRecord r;BOOL decoded=NO;if(!TIOMediaFeedMessage(e,&r,&decoded)||!decoded||AwaitLinkUp||TIOProtocolLinkState()==TIOProtocolLinkDown)return;
 id pair=e[@"message"][@"deviceId"];if(![pair isKindOfClass:NSString.class]||![pair length])return;
 EarlyPeer=[pair copy];EarlySong=r.generation;
}
static void TakeEarly(NSString *peer){
 if(!peer.length||!EarlyPeer)return;
 BOOL same=[EarlyPeer isEqual:peer];EarlyPeer=nil;if(!same)return;
 LatchByOwnRecord(peer);[Feed() expect:EarlySong];
}
void TIOMediaAskForSong(void){
 NSCAssert(NSThread.isMainThread,@"main only");
 if(!Feed().track||Feed().wanted)(void)AskForSet();
}
BOOL TIOMediaConsume(NSDictionary *e){
 NSCAssert(NSThread.isMainThread,@"main only");
#if TIO_WIRE_LOG
 if(ConsumeCounters(e))return YES;
#endif
 if([Remote() consume:e]){if([e[@"message"][@"deviceId"]isEqual:TIOProtocolDevice()])Counts.remoteReplies++;return YES;}
 TMRReply reply;
 if(TIOMediaSwitchDecodeReply(e,&reply)&&[e[@"message"][@"deviceId"]isEqual:TIOProtocolDevice()]){Counts.replies++;Counts.lastReplyAt=Now();Counts.replyOp=reply.op;Counts.replyOn=reply.on;Counts.replyResult=reply.result;Counts.replyLive=reply.live;}
 NSUInteger answers=Link().answers;
 if([Link() consume:e]){if(Link().answers!=answers){Answered=YES;StopQuerying();}return YES;}
 TMNRecord record;BOOL decoded=NO;NSString *peer=TIOProtocolDevice();
 if(!TIOMediaFeedMessage(e,&record,&decoded))return NO;
 Counts.records++;Counts.lastRecordAt=Now();
 if(!decoded)Counts.bad++;
 else if(!peer.length||![e[@"message"][@"deviceId"]isEqual:peer])Counts.otherPeer++;
 else if(AwaitLinkUp||TIOProtocolLinkState()==TIOProtocolLinkDown)Counts.notLive++;
 else Counts.good++;
 // A well-formed record from the current peer on a live link (after a drop: once it is reported up again) latches first,
 // so the feed and the player take it at once.
 if(decoded&&peer.length&&[e[@"message"][@"deviceId"]isEqual:peer]&&!AwaitLinkUp&&TIOProtocolLinkState()!=TIOProtocolLinkDown)LatchByOwnRecord(peer);
 // The feed holds one pair's songs: another pair's first record can come before the notice of the change.
 static NSString *feedPeer;
 if(decoded&&peer.length&&[e[@"message"][@"deviceId"]isEqual:peer]&&![feedPeer isEqual:peer]){if(feedPeer)[Feed() clear];feedPeer=[peer copy];}
 return [Feed() consume:e peer:peer];
}
void TIOMediaStart(void){
 NSCAssert(NSThread.isMainThread,@"main only");static dispatch_once_t once;
 dispatch_once(&once,^{
  [NSUserDefaults.standardUserDefaults removeObjectForKey:LegacyStoredKey];
  (void)Link();(void)Feed();NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
  __block NSString *last=[TIOProtocolDevice() copy];
  // A link drop or another device ends what the feed knows; when the link is back, or another device is there, ask for
  // a status (first ask 5 s later). Records latch again only after the link is back up.
  [center addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   TIOProtocolLink state=TIOProtocolLinkState();
   if(state==TIOProtocolLinkDown){Unlatch();AwaitLinkUp=YES;EarlyPeer=nil;[Feed() clear];[Link() cancel];return;}
   if(state==TIOProtocolLinkUp){AwaitLinkUp=NO;StartAsking(AskFirstGap);}
  }];
  [center addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   NSString *peer=[TIOProtocolDevice() copy];
   if(![peer isEqual:last]&&(peer.length||last.length)){
    last=peer;
    // This notice can come after the first records of the very glasses it is about: what they said stays.
    if(!(peer.length&&Counts.latchBy==LatchByRecord&&[LatchedPeer isEqual:peer])){Unlatch();[Feed() clear];}
    Post();if(peer.length)StartAsking(AskFirstGap);
   }
   TakeEarly(peer);
  }];
  // Back in the foreground: asks made in the background were refused, so start again from the first gap. Latched glasses
  // that have not answered the switch query on this link are asked it now, and on the back-off again until they do; the others only for
  // a song that is still missing.
  [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   if(StatusCaps()||Latched){if(!TIOMediaSupported())return;if(!Answered)QueryUntilAnswered();else if(Feed().wanted)(void)AskForSet();return;}
   StopAsking();StartAsking(0);
  }];
  /* Control Center or a call only interrupts (AppPresence.h): a request under way finishes; a real background drops it. */
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:center left:^{[Link() cancel];} back:nil];
 });
}
#if TIO_WIRE_LOG
/* The glasses' own counters (TMQ1 op 2, one TMC1 page per request; media_codec.h TMC_W_*), read page by page for the
 * rows while the Music page is open. Only glasses latched with bit 15 are asked (a TMG23 never gets a TMS:), only in the
 * foreground and outside a firmware stage, as the switch link. Each request and page is noted in the wire log (media.tms,
 * media.counters). Firmware without counters does not answer: the read stops after 3 s and is tried again 30 s later. */
static struct {uint32_t words[TMC_WORDS],scratch[TMC_WORDS];uint32_t request;unsigned next,pages,epoch;BOOL have,reading,unanswered;double readAt,sentAt,tryAt;NSString *peer;} Glasses;
static uint32_t CounterRequest;
static BOOL CountersAllowed(void){
 id stage=TIOOTAFlashStatus()[@"stage"];
 return TIOMediaSupported()&&TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState)&&[stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
}
static void SendCounterPage(unsigned page){
 if(++CounterRequest==0)++CounterRequest;
 TMQCommand q={.request=CounterRequest,.op=TMQ_COUNTERS,.on=(uint8_t)page};uint8_t raw[32],wire[74];tmq_encode(raw,&q);tms_carrier(wire,raw,false);
 Glasses.request=q.request;Glasses.sentAt=Now();NSUInteger epoch=++Glasses.epoch;
 BOOL sent=TIOProtocolSendBusiness(TIOFeature_music,15,[NSData dataWithBytes:wire length:sizeof wire]);
 TIOWireLogNativeNote(@"media.tms",@{@"request":@(q.request),@"op":@(q.op),@"on":@(q.on),@"sent":@(sent)});
 if(!sent){Glasses.reading=NO;Glasses.tryAt=Now()+30;Post();return;}
 After(3,^{if(Glasses.reading&&Glasses.epoch==epoch){Glasses.reading=NO;Glasses.unanswered=YES;Glasses.tryAt=Now()+30;Post();}});
}
void TIOMediaWireLogReadCounters(BOOL now){
 NSCAssert(NSThread.isMainThread,@"main only");
 if(Glasses.reading||!CountersAllowed())return;
 double t=Now();if(!now&&(t<Glasses.tryAt||(Glasses.have&&t-Glasses.readAt<5)))return;
 if(Glasses.peer&&![Glasses.peer isEqual:TIOProtocolDevice()]){memset(Glasses.words,0,sizeof Glasses.words);Glasses.have=NO;}
 Glasses.reading=YES;Glasses.next=0;Glasses.unanswered=NO;Glasses.peer=[TIOProtocolDevice() copy];memset(Glasses.scratch,0,sizeof Glasses.scratch);SendCounterPage(0);
}
static BOOL CountersPage(NSDictionary *e,TMCPage *out){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"payload"]isKindOfClass:NSData.class])return NO;
 NSData *wire=m[@"payload"];uint8_t raw[32];TMCPage c;
 if(!tms_uncarrier(wire.bytes,wire.length,raw,true)||!tmc_decode(raw,32,&c))return NO;
 if(out)*out=c;return YES;
}
static void StopReading(void){Glasses.reading=NO;Glasses.epoch++;Glasses.tryAt=Now()+30;Post();}
static void StopCounterRead(void){if(Glasses.reading)StopReading();}
static BOOL ConsumeCounters(NSDictionary *e){
 TMCPage c;if(!CountersPage(e,&c))return NO;
 TIOWireLogNativeNote(@"media.counters",@{@"request":@(c.request),@"page":@(c.page),@"pages":@(c.pages),@"w0":@(c.words[0]),@"w1":@(c.words[1]),@"w2":@(c.words[2]),@"w3":@(c.words[3])});
 if(!Glasses.reading||c.request!=Glasses.request||c.page!=Glasses.next||![e[@"message"][@"deviceId"]isEqual:Glasses.peer])return YES;   // ours, not the one awaited
 for(unsigned i=0;i<TMC_WORDS_PER_PAGE;i++){unsigned w=c.page*TMC_WORDS_PER_PAGE+i;if(w<TMC_WORDS)Glasses.scratch[w]=c.words[i];}
 Glasses.next++;
 if(Glasses.next>=c.pages||Glasses.next>=TMC_PAGES){   // complete: the rows take the whole set at once
  memcpy(Glasses.words,Glasses.scratch,sizeof Glasses.words);Glasses.pages=c.pages;
  Glasses.reading=NO;Glasses.have=YES;Glasses.readAt=Now();Glasses.tryAt=0;Glasses.epoch++;Post();
 }
 // The next page goes out only under the same rules as the first: still latched, foreground, no firmware stage, the
 // same glasses. Otherwise the read ends here (tried again 30 s later).
 else if(CountersAllowed()&&[Glasses.peer isEqual:TIOProtocolDevice()])SendCounterPage(Glasses.next);
 else StopReading();
 return YES;
}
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
static NSString *Status8(unsigned v){return v==0xff?@"-":[NSString stringWithFormat:@"%u",v];}
static unsigned B(uint32_t w,unsigned i){return (w>>(8*i))&255u;}
static NSString *Pick(NSArray<NSString *> *names,unsigned v){return v<names.count?names[v]:[NSString stringWithFormat:@"%u",v];}
static NSString *StepName(unsigned site){   // TMC_FAIL_* order (media_codec.h)
 return Pick(@[@"none",@"search call",@"search result",@"subscribe call",@"track write call",@"player write call",@"subscribe done",@"track write done",@"player write done",@"unexpected",@"EU find"],site);
}
/* What the counters say in plain words, first match wins. The AMS phase numbers are media_ams.h's TMAPhase (5 READY). */
static NSString *GlassesDiagnosis(const uint32_t *w,NSArray *blocked,unsigned pages){
 unsigned install=B(w[TMC_W_INSTALL],0),live=B(w[TMC_W_STATE],0),phase=B(w[TMC_W_STATE],3),site=B(w[TMC_W_FAIL],0),off=B(w[TMC_W_FAIL],3);
 if(install==TMC_INSTALL_REFUSED_LITERALS||install==TMC_INSTALL_REFUSED_WORDS)return @"Not installed: this firmware's stock code differs from what the music hook expects.";
 if(!B(w[TMC_W_INSTALL],3))return @"Off on the glasses: the switch they stored is off.";
 if(install==TMC_INSTALL_NONE)return !B(w[TMC_W_INSTALL],1)?@"Not installed yet: waiting for the boot guard's decision (or the guard tripped on this boot).":
  !B(w[TMC_W_INSTALL],2)?@"Not installed: the lock anchor is missing.":@"Not installed yet.";
 if(site||off)return [NSString stringWithFormat:@"AMS stopped for this boot (%@). It starts again after the glasses restart.",site?@"a Bluetooth step failed: see Feed glasses failure":off==TMC_OFF_DEADLINE?@"no answer within 5 s, on firmware before the overdue mark":off==TMC_OFF_SWITCH?@"switched off":@"lock anchor lost"];
 if(phase==5){
  unsigned sent=w[TMC_W_SENT_STATE]+w[TMC_W_SENT_TITLE]+w[TMC_W_SENT_ARTIST]+w[TMC_W_SENT_ALBUM]+w[TMC_W_SENT_TRACK];
  NSString *running=sent?@"AMS running and records sent to the phone.":w[TMC_W_SEND_FAILS]?[NSString stringWithFormat:@"AMS running, but no record reached the phone: the glasses' link refused %u send(s).",w[TMC_W_SEND_FAILS]]:
   @"AMS running, but no record sent yet: the iPhone has sent no song information since it started.";
  // TMG25 (page 13): running with no Remote Command found on this link means no controls for any app.
  // No Remote Command handle: the iPhone offered none only when the lookup itself succeeded (byte 0); a lookup that returned an
  // error says so with its number; 0xff is "not yet" and says nothing.
  if(pages>TMC_W_RC/TMC_WORDS_PER_PAGE&&!(w[TMC_W_RC]&0xffffu)){
   unsigned lookup=B(w[TMC_W_RC],2);
   if(!lookup)running=[running stringByAppendingString:@" The iPhone offered no Remote Command on this link: no controls."];
   else if(lookup!=0xff)running=[running stringByAppendingFormat:@" The Remote Command lookup failed (status 0x%02x): no controls.",lookup];
  }
  return running;
 }
 // Why the start check has not passed, or that it has not been tried (it runs only after an ANCS write or subscribe completion).
 NSString *last=blocked.count?[NSString stringWithFormat:@"last blocked by %@",[blocked componentsJoinedByString:@", "]]:@"no ANCS write or subscribe completion yet";
 if(!w[TMC_W_START_FIRES]&&!w[TMC_W_SEARCHES]){
  if(!w[TMC_W_ADOPTIONS])return @"Installed, but AMS never started: no ANCS event since install. It waits for the iPhone's next notification (or a reconnect).";
  return [NSString stringWithFormat:@"Installed and the iPhone link adopted, but AMS never started: the start check has not passed (%@).",last];
 }
 // ANCS restarted discovery (Service Changed) and AMS paused on this link; the glasses resume it at the iPhone's next answer, a failure waits for a reconnect.
 if(phase==6){
  // From TMG27 a failed search also stops AMS on its link only, and from 1.0.7.22.2 a refused or failed setup step too (word 47,
  // 0 before), with no failure site. The counts are per boot, so one of them is the sure cause only when it is counted alone;
  // otherwise each kind counted is named.
  unsigned stops=w[TMC_W_OFF_PHASE]>>8,absent=w[TMC_W_AMS_ABSENT],refused=w[TMC_W_DISCOVER_FAILS],ended=B(w[TMC_W_LINK_FAIL],3);
  NSString *step=[NSString stringWithFormat:@"a Bluetooth step failed (last: %@, status %@; %u on this boot)",StepName(B(w[TMC_W_LINK_FAIL],0)),Status8(B(w[TMC_W_LINK_FAIL],2)),ended];
  if(!stops&&!absent&&!refused&&ended)return [NSString stringWithFormat:@"AMS stopped on the current link: %@. The next connection starts again.",step];
  NSString *orStep=ended?[NSString stringWithFormat:@" Or %@: then the next connection starts again.",step]:@"";
  if(!stops&&(absent||refused))return [NSString stringWithFormat:@"AMS stopped on the current link: the search for the iPhone's media service ended without it (%u on this boot) or was refused (%u). The next connection searches again.%@",absent,refused,orStep];
  NSString *paused=[NSString stringWithFormat:@"AMS paused or stopped on the current link: ANCS restarted discovery (Service Changed stops %u). The glasses resume by themselves at the iPhone's next answer; after a failure it waits for a reconnect.",stops];
  if(absent||refused)paused=[paused stringByAppendingFormat:@" Or the search for the iPhone's media service ended without it (%u on this boot) or was refused (%u): then the next connection searches again.",absent,refused];
  return [paused stringByAppendingString:orStep];
 }
 // The counters cover the whole boot: AMS that started before a disconnect leaves starts behind while the phase is idle
 // again (a new link adopted or not yet). The block bits are boot-wide too, so they are named as such.
 if(phase==0)return [NSString stringWithFormat:@"AMS started earlier on this boot (%u link(s) adopted, %u start(s)), but has not started since the last disconnect (%@).",
  w[TMC_W_ADOPTIONS],w[TMC_W_START_FIRES],blocked.count?[@"last block this boot: " stringByAppendingString:[blocked componentsJoinedByString:@", "]]:@"no start check blocked this boot"];
 // From TMG24 a step past 30 s is only marked overdue and keeps waiting for the iPhone's answer. The overdue words are per
 // boot, so the mark must be this link's. Subscribe and the writes: the mark comes after this link's
 // subscribe call (word 40, stamped by every call). The search has no start tick: a mark older than the last subscribe call
 // or AMS result is an earlier link's; a newer one may still be, so that line says "this link or an earlier one".
 { unsigned op=B(w[TMC_W_PLAYER_OVERDUE],3);uint32_t om=w[TMC_W_OVERDUE_MS],sub=w[TMC_W_SUBSCRIBE_MS];
  if(B(w[TMC_W_PLAYER_OVERDUE],2)&&op==phase){
   if(phase>=2&&phase<=4&&sub&&om>=sub)
    return [NSString stringWithFormat:@"AMS waiting for the iPhone: step %u has gone past 30 s (at %u ms). It goes on when the iPhone answers, or on the next link.",phase,om];
   if(phase==1&&om>=sub&&om>=w[TMC_W_RESULT_MS])
    return [NSString stringWithFormat:@"AMS searching: a search went past 30 s on this boot (last at %u ms), on this link or an earlier one. It goes on when the iPhone answers, or on the next link.",om];
  } }
 return live==TMR_LIVE_RUNNING?@"AMS running.":[NSString stringWithFormat:@"AMS starting: %u search(es), %u AMS result(s).",w[TMC_W_SEARCHES],w[TMC_W_AMS_RESULTS]];
}
static NSString *Hex8(unsigned v){return v==0xff?@"-":[NSString stringWithFormat:@"0x%02x",v];}   // an ATT status as the peer studies write it
static NSString *Ms16(uint32_t start,uint32_t d){return !start||d==0xffffu?@"-":[NSString stringWithFormat:@"+%u ms",d];}
/* TMG25 remote commands, counter page 13 (words 52-55, media_codec.h TMC_W_RC*). Firmware before TMG25 answers the pages below the
 * `pages` its replies carry (11 or 13 on TMG24 builds), so there the row says not available; a set read with fewer pages never
 * shows zeros as counts.
 * The TMG25 fix's meanings: word 52's top byte is the subscribe completion's status, or the return of a subscribe call refused at
 * once (0 sent as 0xfe; 0xff still "not yet"); word 54 byte 2 counts every command answered without a write the iPhone saw
 * (stale, not ready, unsupported, busy, a write call refused at once); byte 3 the completions with a non-zero status. */
static NSString *ControlsRow(const uint32_t *w,unsigned pages){
 if(pages<=TMC_W_RC/TMC_WORDS_PER_PAGE)return @"not available: the glasses' firmware has no remote commands (before TMG25)";
 uint32_t rc=w[TMC_W_RC],list=w[TMC_W_RC_LIST],n=w[TMC_W_RC_COUNTS],last=w[TMC_W_RC_LAST];
 return [NSString stringWithFormat:@"Remote Command %@ (lookup %@, subscribe completion or refused call %@); list %@, notifications %u; writes %u, completions %u, answered without a write %u, failed %u; last status %@, hand-off %u ms, write to completion %@",
  rc&0xffffu?[NSString stringWithFormat:@"handle 0x%04x",rc&0xffffu]:@"not found",Hex8(B(rc,2)),Hex8(B(rc,3)),
  B(list,2)?[NSString stringWithFormat:@"0x%04x",list&0xffffu]:@"not known",B(list,3),B(n,0),B(n,1),B(n,2),B(n,3),
  Hex8(B(last,0)),B(last,1),(last>>16)==0xffffu?@"-":[NSString stringWithFormat:@"%u ms",last>>16]];
}
/* The phone's own side of the remote link: what the probe found and the last command's outcome (MediaRemote.h). */
static NSString *RemoteRow(void){
 NSDictionary *s=TIOMediaRemoteState();NSArray *supports=@[@"not asked",@"asking",@"yes",@"no answer (firmware before TMG25)"];
 NSArray *outcomes=@[@"pending",@"ok",@"no answer",@"not done",@"unsupported",@"busy",@"not ready",@"not sent",@"not sent to the iPhone (stale)"];
 NSArray *commands=@[@"play",@"pause",@"toggle",@"next",@"previous"];
 unsigned support=[s[@"support"] unsignedIntValue],flags=[s[@"flags"] unsignedIntValue];NSDictionary *last=s[@"last"];
 NSString *head=[NSString stringWithFormat:@"%@%@, %lu sent (%lu failed), %lu replies",support<supports.count?supports[support]:@"?",
  support==TIOMediaRemoteYes?[NSString stringWithFormat:@" (flags %u, list 0x%04x)",flags,[s[@"supported"] unsignedIntValue]]:@"",
  Counts.remoteRequests,Counts.remoteFailed,Counts.remoteReplies];
 if(!last)return head;
 unsigned command=[last[@"command"] unsignedIntValue],outcome=[last[@"outcome"] unsignedIntValue];int result=[last[@"result"] intValue];
 return [head stringByAppendingFormat:@"; last %@ from the %@: %@%@, result %@, status %@, %.0f s ago",command<commands.count?commands[command]:@"?",
  [last[@"origin"] unsignedIntValue]==TMQ_FROM_LENS?@"lens":@"phone",outcome<outcomes.count?outcomes[outcome]:@"?",[last[@"late"] boolValue]?@" (late)":@"",
  result<0?@"-":[NSString stringWithFormat:@"%d",result],result<0?@"-":[NSString stringWithFormat:@"0x%02x",[last[@"status"] unsignedIntValue]],Now()-[last[@"at"] doubleValue]];   // a reply's status always as a number (0xff included)
}
static NSString *StepsRow(const uint32_t *w){
 uint32_t s=w[TMC_W_SUBSCRIBE_MS],dd=w[TMC_W_DONE_DELTAS],po=w[TMC_W_PLAYER_OVERDUE];unsigned over=B(po,2);
 return [NSString stringWithFormat:@"subscribe call at %@; subscribe done %@, track done %@, player done %@; overdue %u%@",
  s?[NSString stringWithFormat:@"%u ms",s]:@"-",Ms16(s,dd&0xffffu),Ms16(s,dd>>16),Ms16(s,po&0xffffu),over,
  over?[NSString stringWithFormat:@" (last in phase %u at %u ms)",B(po,3),w[TMC_W_OVERDUE_MS]]:@""];
}
// The glasses' counters as rows: numbers and fixed names only.
static NSArray<NSArray<NSString *> *> *GlassesRows(void){
 double t=Now();
 // Glasses that answered a read before keep its rows; an unanswered re-read then says so and gives that read's age.
 NSString *read=Glasses.reading?@"reading":
  !Glasses.have?(Glasses.unanswered?@"no answer (firmware without counters?)":TIOMediaSupported()?@"not read yet":@"not read: needs bit 15"):
  [NSString stringWithFormat:Glasses.unanswered?@"no answer to the last re-read; showing the read from %.0f s ago, %u pages":@"%.0f s ago, %u pages",t-Glasses.readAt,Glasses.pages];
 if(Glasses.have&&!Glasses.reading&&![Glasses.peer isEqual:TIOProtocolDevice()]){memset(Glasses.words,0,sizeof Glasses.words);Glasses.have=NO;read=@"not read yet (other glasses)";}
 if(!Glasses.have)return @[@[@"Feed glasses counters",read]];
 const uint32_t *w=Glasses.words;
 NSArray *installs=@[@"not yet",@"done",@"refused (stock literals)",@"refused (table words)"],*lives=@[@"off",@"waiting",@"installed, not running on this link yet",@"running",@"restart",@"refused"];
 NSArray *offs=@[@"none",@"5 s deadline (firmware before the overdue mark)",@"anchor",@"switch off"];
 unsigned bits=B(w[TMC_W_EVIDENCE_KIND],1);NSMutableArray *why=[NSMutableArray new];
 if(bits&TMC_BLOCK_STATUS)[why addObject:@"status"];if(bits&TMC_BLOCK_PHASE)[why addObject:@"phase"];if(bits&TMC_BLOCK_EVIDENCE)[why addObject:@"evidence"];
 if(bits&TMC_BLOCK_BUSY)[why addObject:@"busy"];if(bits&TMC_BLOCK_DISABLED)[why addObject:@"disabled"];
 uint32_t fw=w[TMC_W_FAIL],link=w[TMC_W_LINK_FAIL];
 NSString *failure=!B(fw,0)&&!B(fw,3)?@"none":[NSString stringWithFormat:@"%@ (phase %u, status %@, at %u ms); off: %@ (phase %u, at %u ms)",StepName(B(fw,0)),B(fw,1),Status8(B(fw,2)),
  w[TMC_W_FAIL_MS],Pick(offs,B(fw,3)),w[TMC_W_OFF_PHASE]&255u,w[TMC_W_OFF_MS]];
 // The first part is what turned music off for the boot. From 1.0.7.22.2 a refused or failed step ends it on one link only (word 47).
 if(B(link,3))failure=[failure stringByAppendingFormat:@"; ended on one link: %@ (phase %u, status %@), %u on this boot",StepName(B(link,0)),B(link,1),Status8(B(link,2)),B(link,3)];
 NSArray *rows=@[@[@"Feed glasses counters",read],@[@"Feed glasses diagnosis",GlassesDiagnosis(w,why,Glasses.pages)],
  @[@"Feed glasses install",[NSString stringWithFormat:@"%@, guard %@ (%u ms), installed at %u ms, anchor %@, switch %@, live %@, phase %u",Pick(installs,B(w[TMC_W_INSTALL],0)),
    B(w[TMC_W_INSTALL],1)?@"seen":@"not seen",w[TMC_W_GUARD_MS],w[TMC_W_INSTALL_MS],B(w[TMC_W_INSTALL],2)?@"ok":@"absent",B(w[TMC_W_INSTALL],3)?@"on":@"off",
    Pick(lives,B(w[TMC_W_STATE],0)),B(w[TMC_W_STATE],3)]],
  @[@"Feed glasses AMS start",[NSString stringWithFormat:@"links adopted %u, evidence %u (kind %u), starts %u, blocked %u (last: %@)",w[TMC_W_ADOPTIONS],w[TMC_W_EVIDENCE],
    B(w[TMC_W_EVIDENCE_KIND],0),w[TMC_W_START_FIRES],w[TMC_W_START_BLOCKED],why.count?[why componentsJoinedByString:@", "]:@"-"]],
  // TMG24 (94, 97, 99): the AMS result's tick (word 38) and, in word 39, the events passed to ANCS while searching (16 bits), our
  // leading completion passed because ANCS was busy, while searching or after the busy stop (byte 2, not part of the first count) and the status of the completion claimed before the result
  // (byte 3, 0xff: none). Firmware before TMG24 reads 0 there.
  @[@"Feed glasses discovery",[NSString stringWithFormat:@"searches %u (call fails %u), AMS results %u (last at %@), completions claimed %u (status %@), passed while searching %u, absent %u; our completion passed to a busy ANCS %u",
    w[TMC_W_SEARCHES],w[TMC_W_DISCOVER_FAILS],w[TMC_W_AMS_RESULTS],w[TMC_W_RESULT_MS]?[NSString stringWithFormat:@"%u ms",w[TMC_W_RESULT_MS]]:@"-",
    w[TMC_W_COMPLETIONS],w[TMC_W_COMPLETIONS]?Status8(B(w[TMC_W_SEARCH_PASSED],3)):@"-",w[TMC_W_SEARCH_PASSED]&0xffffu,w[TMC_W_AMS_ABSENT],B(w[TMC_W_SEARCH_PASSED],2)]],
  @[@"Feed glasses subscribe",[NSString stringWithFormat:@"EU find %@, found %@, subscribe call %@, done %@",Status8(B(w[TMC_W_SUBSCRIBE],0)),B(w[TMC_W_SUBSCRIBE],3)?@"yes":@"no",
    Status8(B(w[TMC_W_SUBSCRIBE],1)),Status8(B(w[TMC_W_SUBSCRIBE],2))]],
  // TMG24, words 40-43: the subscribe call's tick, each step's completion latency (16-bit ms, 0xffff = not yet), the
  // steps marked overdue (past 30 s; they keep waiting) and the last one's phase and tick. Firmware before TMG24 reads 0.
  @[@"Feed glasses steps",StepsRow(w)],
  @[@"Feed glasses writes",[NSString stringWithFormat:@"track call %@, done %@; player call %@, done %@; ready %u (at %u ms)",Status8(B(w[TMC_W_WRITES],0)),Status8(B(w[TMC_W_WRITES],1)),
    Status8(B(w[TMC_W_WRITES],2)),Status8(B(w[TMC_W_WRITES],3)),w[TMC_W_READY],w[TMC_W_READY_MS]]],
  @[@"Feed glasses failure",[failure stringByAppendingFormat:@"; Service Changed stops %u",w[TMC_W_OFF_PHASE]>>8]],
  @[@"Feed glasses notifications",[NSString stringWithFormat:@"%u: dropped %u, parse errors %u, ignored %u, applied %u%@",w[TMC_W_NOTIFIES],w[TMC_W_NOTIFY_DROPPED],
    w[TMC_W_PARSE_ERRORS],w[TMC_W_IGNORED],w[TMC_W_APPLIED],Glasses.pages>11?[NSString stringWithFormat:@", first rejected 0x%08x, last 0x%08x at %u ms",
      w[TMC_W_BAD_FIRST],w[TMC_W_BAD_LAST],w[TMC_W_BAD_LAST_MS]]:@""]],
  @[@"Feed glasses records sent",[NSString stringWithFormat:@"state %u, title %u, artist %u, album %u, track %u; refused %u, busy reads %u",w[TMC_W_SENT_STATE],
    w[TMC_W_SENT_TITLE],w[TMC_W_SENT_ARTIST],w[TMC_W_SENT_ALBUM],w[TMC_W_SENT_TRACK],w[TMC_W_SEND_FAILS],w[TMC_W_SNAPSHOT_BUSY]]],
  @[@"Feed glasses clock",[NSString stringWithFormat:@"%u ms at read, reads %u, events ours %u, switch generation %u",w[TMC_W_NOW_MS],w[TMC_W_READS],w[TMC_W_CLAIMED],w[TMC_W_SWITCH_GEN]]],
  @[@"Feed glasses controls",ControlsRow(w,Glasses.pages)]];
 // Words 56-63, the music wake-up measurement (pages 14 and 15; firmware before it sends 14 pages, so no row): counts since
 // boot, read twice and subtracted for a run. Halves saturate at 65535. Send ticks count on any link; the quiet sends and the
 // windows count over BLE only (media_codec.h).
 if(Glasses.pages>14)rows=[rows arrayByAddingObject:@[@"Feed glasses wake-ups",[NSString stringWithFormat:
  @"AMS updates: track %u (unchanged %u), player %u (unchanged %u), groups %u; ANCS notifications %u, writes %u; feed send ticks %u (over BLE after %u s quiet: %u), BLE link windows %u s; screen-off ticks %u over %u s",
  w[TMC_W_EU_KINDS]&0xffffu,w[TMC_W_EU_SAME]&0xffffu,w[TMC_W_EU_KINDS]>>16,w[TMC_W_EU_SAME]>>16,w[TMC_W_EU_GROUPS],w[TMC_W_ANCS_EVENTS]&0xffffu,w[TMC_W_ANCS_EVENTS]>>16,
  w[TMC_W_UPLINK]&0xffffu,(unsigned)TMC_LINK_IDLE_MS/1000,w[TMC_W_UPLINK]>>16,w[TMC_W_UPLINK_FAST_MS]/1000,w[TMC_W_DARK_TICKS],w[TMC_W_DARK_MS]/1000]]];
 return rows;
}
static NSString *Age(NSNumber *seconds){double s=seconds.doubleValue;return s<0?@"never":[NSString stringWithFormat:@"%.0f s ago",s];}
NSArray<NSArray<NSString *> *> *TIOMediaWireLogRows(void){
 NSDictionary *d=TIOMediaWireLogSnapshot();
 NSDictionary *whys=@{@"record":@"on, from a record",@"status":@"on, from status bit 15",@"noGlasses":@"off, no glasses",@"linkDown":@"off, link down",
                      @"awaitingLinkUp":@"off, waiting for link-up",@"statusWithoutBit":@"off, status without bit 15",@"noStatus":@"off, no status yet"};
 NSArray *results=@[@"ok",@"blocked",@"invalid",@"storage",@"unavailable"],*lives=@[@"off",@"waiting",@"installed, not running on this link yet",@"running",@"restart",@"refused"];
 unsigned result=[d[@"replyResult"]unsignedIntValue],live=[d[@"replyLive"]unsignedIntValue];
 NSString *reply=[d[@"lastReplyAge"]doubleValue]<0?@"none":[NSString stringWithFormat:@"%@, on %@, %@, live %@, %@",[d[@"replyOp"]unsignedIntValue]?@"set":@"query",
  [d[@"replyOn"]boolValue]?@"yes":@"no",result<results.count?results[result]:[NSString stringWithFormat:@"%u",result],
  live<lives.count?lives[live]:[NSString stringWithFormat:@"%u",live],Age(d[@"lastReplyAge"])];
 TMPlayer *player=TMPlayer.shared;
 NSString *source=player.benchActive?@"demo: test song is active":
                  player.glassesSource?@"glasses: the phone's any-app song is selected":
                  @"none: no song is selected";
 NSArray *base=@[@[@"Feed latch",whys[d[@"why"]]],
          @[@"Feed status asks",[d[@"asking"]boolValue]?[NSString stringWithFormat:@"asking, next in %.0f s",[d[@"nextAsk"]doubleValue]]:@"not asking"],
          @[@"Feed records",[NSString stringWithFormat:@"%@: good %@, bad %@, other glasses %@, link not up %@",d[@"records"],d[@"good"],d[@"bad"],d[@"otherPeer"],d[@"notLive"]]],
          @[@"Feed last record",Age(d[@"lastRecordAge"])],
          @[@"Feed songs",[NSString stringWithFormat:@"complete %@, dropped %@, pending %@, resend asks %@",d[@"setsComplete"],d[@"setsDropped"],d[@"pendingSets"],d[@"resendQueries"]]],
          @[@"Feed switch requests",[NSString stringWithFormat:@"%@ sent (%@ failed), %@ replies",d[@"requests"],d[@"requestsFailed"],d[@"replies"]]],
          @[@"Feed last reply",reply],@[@"Feed controls",RemoteRow()],@[@"Feed player",source]];
 return [base arrayByAddingObjectsFromArray:GlassesRows()];
}
#endif
