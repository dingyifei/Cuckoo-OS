#import "BoardSend.h"
#import "BoardWidgets.h"
#import "AppPresence.h"
#import "ExperimentalOTAFlash.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#include "board/tb_cfg.h"
#import <UIKit/UIKit.h>
NSString *const TIOBoardDidChangeNotification=@"TIOBoardDidChange";
static TIOBoardDraft *Drafts;static TIOBoardLink *Link;
static NSTimer *Clock;                            /* only while something is out */
static BOOL Asking,WantsList;                     /* a page asked for the status; and would like the widget list once that says that they take a layout */
static NSString *Seen;static BOOL Takes,Gone;     /* Seen: the pair that Takes is about. Gone: its link is being taken down right now */
static NSMutableDictionary<NSString *,NSNumber *> *Lost;   /* pair -> uptime of its last lost link: it may come back with other firmware */

static double Uptime(void){return NSProcessInfo.processInfo.systemUptime;}
/* RayNeo goes on naming glasses that are out of range. */
static NSString *Pair(void){return Gone||TIOProtocolLinkState()==TIOProtocolLinkDown?nil:TIOProtocolDevice();}
static BOOL Allowed(void){
 id stage=TIOOTAFlashStatus()[@"stage"];
 return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState)&&[stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
}
TIOBoardAbility TIOBoardAbilityNow(void){
 NSString *pair=Pair();if(pair&&![pair isEqual:Seen]){Seen=[pair copy];Takes=NO;}
 return TIOBoardAbilityOf(pair!=nil,pair?TDGlassesCapsAfter(Lost[pair].doubleValue):0,TDGlassesAsking(),&Takes);
}
/* The one place where bytes of the layout go to the glasses: requests of this family and our question for the widget list, never during an
 * update, and never to glasses that did not say that they take a layout. */
static BOOL Deliver(NSData *wire){
 if(!NSThread.isMainThread||!Allowed()||TIOBoardAbilityNow()!=TIOBoardAbilityReady)return NO;
 uint8_t raw[TB_CFG_RAW_MAX];TBCfgPacket q;size_t n=tb_cfg_unwrap(wire.bytes,wire.length,raw,sizeof raw,false);
 if(!(n&&tb_cfg_decode(raw,n,&q,false))&&!TIOBoardWidgetsIsQuestion(wire))return NO;
 return TIOProtocolSendBusiness(TIOFeature_board,15,wire);
}

static void Tick(void);
/* What is still out, and what can go out now. */
static void Look(void){
 if(Asking&&!TDGlassesAsking())Asking=NO;
 if(WantsList){
  BOOL now=Allowed()&&TIOBoardAbilityNow()==TIOBoardAbilityReady;if(now||!Asking)WantsList=NO;
  if(now)(void)TIOBoardWidgetsAsk(^BOOL(NSData *question){return Deliver(question);});
 }
 BOOL on=Link.busy||Asking||TIOBoardWidgetsAsking();if(on==(Clock!=nil))return;
 if(!on){[Clock invalidate];Clock=nil;return;}
 Clock=[NSTimer timerWithTimeInterval:.25 repeats:YES block:^(NSTimer *timer){(void)timer;Tick();}];
 [NSRunLoop.mainRunLoop addTimer:Clock forMode:NSRunLoopCommonModes];   /* also while a finger scrolls */
}
static void Changed(void){Look();[NSNotificationCenter.defaultCenter postNotificationName:TIOBoardDidChangeNotification object:nil];}
/* A status question that ends without an answer tells nobody, so its end is looked for here. */
static void Tick(void){BOOL asked=Asking;[Link tick];Look();if(asked&&!Asking)Changed();}
/* The glasses, their link or their status changed. */
static void Heard(void){if(!Link)return;[Link tick];Changed();}
static void LinkLost(NSString *pair){
 if(![pair isKindOfClass:NSString.class])return;
 if(!Lost)Lost=[NSMutableDictionary new];Lost[pair]=@(Uptime());
 if([pair isEqual:Seen]){Takes=NO;Gone=YES;[Link tick];Gone=NO;}   /* also while other glasses keep the link state up */
 Heard();
}
/* From the start of the app: a loss before the first page counts too. */
__attribute__((constructor)) static void Listen(void){@autoreleasepool{
 NSNotificationCenter *c=NSNotificationCenter.defaultCenter;NSOperationQueue *main=NSOperationQueue.mainQueue;
 [c addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:main usingBlock:^(NSNotification *n){LinkLost(n.object);}];
 for(NSString *name in @[TIOProtocolDeviceDidChangeNotification,TIOProtocolLinkDidChangeNotification,TDGlassesStatusDidChangeNotification])[c addObserverForName:name object:nil queue:main usingBlock:^(NSNotification *n){(void)n;Heard();}];
 TIOBoardWidgetsSetUp(^{return Pair();},^{return Uptime();},^{Changed();});
}}
/* The link opens the draft of the glasses connected now. */
static void Make(void){
 static dispatch_once_t once;dispatch_once(&once,^{
  NSURL *folder=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/BoardLayouts-v1"] isDirectory:YES];
  Drafts=[[TIOBoardDraft alloc]initWithFolder:folder defaults:[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.board"]];
  Link=[[TIOBoardLink alloc]initWithPeer:^{return Pair();} allowed:^{return Allowed();} can:^BOOL{return TIOBoardAbilityNow()==TIOBoardAbilityReady;} clock:^{return Uptime();} send:^BOOL(NSData *wire){return Deliver(wire);} drafts:Drafts];
  Link.changed=^{Changed();};
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:^{[Link leave];[Drafts flush];} back:^{Heard();}];(void)presence;
 });
}
TIOBoardDraft *TIOBoardDraftShared(void){Make();return Drafts;}
TIOBoardLink *TIOBoardLinkShared(void){Make();return Link;}
BOOL TIOBoardAskGlasses(void){
 Make();BOOL out=Pair()&&TDGlassesCapsRefresh();
 Asking=TDGlassesAsking();WantsList=YES;Changed();return out;
}
BOOL TIOBoardConsume(NSDictionary *event){
 if(TIOBoardWidgetsConsume(event)){Look();return YES;}
 return TIOBoardIsReply(event)&&(!Link||[Link consume:event]);
}
BOOL TIOBoardIdleForOTA(void){return !Link.busy&&!TIOBoardWidgetsAsking();}
