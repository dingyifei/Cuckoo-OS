#import "MediaSwitch.h"
#import "MediaFeed.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "AppPresence.h"
#import "TDPhoneRun.h"
#include "diagnostics.h"
#import <UIKit/UIKit.h>
/* The app's switch link and feed. The phone keeps the glasses' last stored switch value (off by default) so the music
 * player can decide before the first reply of a session. */
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSString *const StoredKey=@"TurboMediaAnyAppV1";
static uint32_t(^CapsSource)(double after);
static BOOL(^CapsRefresh)(void);
static BOOL Wanted,HasWanted;   // the value the page shows while a SET is in flight
void TIOMediaSetCapsSource(uint32_t(^caps)(double after),BOOL(^refresh)(void)){CapsSource=[caps copy];CapsRefresh=[refresh copy];}
/* TD_CAP_PHONE_MEDIA, latched for the current peer and link. The caps of a status sample read 0 once the sample is older
 * than TDGlassesCapsFreshSeconds and nothing asks again during playback, so the bit itself is kept: set only by a status
 * with the bit that arrived after the last clear, cleared by a link drop, a device change, another peer, and any fresh
 * status without it. A sample from before a clear never counts again, so glasses that came back as TMG23 (a rollback)
 * are not asked anything until a status of theirs says otherwise. Main queue only. */
static BOOL Latched;static NSString *LatchedPeer;static double ClearedAt;
static double CapsAsked;   // the last caps refresh; a clear lets the next refresh ask at once
static void Unlatch(void){Latched=NO;LatchedPeer=nil;ClearedAt=NSProcessInfo.processInfo.systemUptime;CapsAsked=0;}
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
  } clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(NSData *data){return TIOProtocolSendBusiness(15,data);}];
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
  feed=[[TIOMediaFeed alloc]initWithClock:^{return NSProcessInfo.processInfo.systemUptime;} query:^{(void)[Link() query];}];
  feed.changed=^{Post();};
 });
 return feed;
}
BOOL TIOMediaSupported(void){
 NSString *peer=TIOProtocolDevice();
 if(LatchedPeer&&![LatchedPeer isEqual:peer])Unlatch();
 uint32_t caps=StatusCaps();
 if(caps){Latched=(caps&TD_CAP_PHONE_MEDIA)!=0&&peer.length>0;LatchedPeer=Latched?[peer copy]:nil;}
 return Latched;
}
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
 double now=NSProcessInfo.processInfo.systemUptime;
 if(!CapsSource||StatusCaps()||!CapsRefresh||(CapsAsked>0&&now-CapsAsked<TDGlassesCapsRefreshSeconds))return;
 CapsAsked=now;if(!CapsRefresh())return;
 // The status answer takes a moment; ask for the switch once the caps may be known.
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(TIOMediaSupported())(void)[Link() query];Post();});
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
 if([Link() consume:e])return YES;
 return [Feed() consume:e peer:TIOProtocolDevice()];
}
void TIOMediaStart(void){
 NSCAssert(NSThread.isMainThread,@"main only");static dispatch_once_t once;
 dispatch_once(&once,^{
  (void)Link();(void)Feed();NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
  __block NSString *last=[TIOProtocolDevice() copy];__block NSUInteger epoch=0;
  // A link drop or another device ends what the feed knows; a reconnect asks again once the caps can be known.
  [center addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   if(TIOProtocolLinkState()==TIOProtocolLinkDown){Unlatch();[Feed() clear];[Link() cancel];}
  }];
  [center addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   NSString *peer=[TIOProtocolDevice() copy];if([peer isEqual:last]||(!peer.length&&!last.length))return;
   last=peer;Unlatch();[Feed() clear];NSUInteger mine=++epoch;Post();
   if(!peer.length||![NSUserDefaults.standardUserDefaults boolForKey:StoredKey])return;
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(mine==epoch&&[TIOProtocolDevice() isEqual:peer])TIOMediaRefresh();});
  }];
  /* Control Center or a call only interrupts (AppPresence.h): a request under way finishes; a real background drops it. */
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:center left:^{[Link() cancel];} back:nil];
 });
}
