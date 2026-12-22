#import "LanguageFlag.h"
#import "TIOLanguage.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "AppPresence.h"
#import "TDPhoneBridge.h"
#import <UIKit/UIKit.h>
static TIOLanguageFlagLink *Link(void){
 static TIOLanguageFlagLink *link;static dispatch_once_t once;
 dispatch_once(&once,^{link=[[TIOLanguageFlagLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{
  id stage=TIOOTAFlashStatus()[@"stage"];
  return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState)&&[stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
 } clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(NSData *data){return TIOProtocolSendBusiness(TIOFeature_glassesLanguage,15,data);}];
  // Developer's Language status row shows the link's state and learns of a change from here, posted after -status has returned.
  link.changed=^{dispatch_async(dispatch_get_main_queue(),^{[NSNotificationCenter.defaultCenter postNotificationName:TIOLanguageFlagDidChangeNotification object:nil];});};
 });return link;
}
NSNotificationName const TIOLanguageFlagDidChangeNotification=@"TIOLanguageFlagDidChange";
static NSUInteger PushEpoch;
static void SchedulePush(void){
 NSCAssert(NSThread.isMainThread,@"main only");NSUInteger epoch=++PushEpoch;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
  if(epoch!=PushEpoch)return;
  [Link() pushLanguage:TIOGlassesLanguageCode(TIOUILanguage())];
 });
}
// Made on first use: the hook can show a call before TIOLanguageFlagStart runs.
static TIOGlassesLanguageStore *Store(void){
 static TIOGlassesLanguageStore *store;static dispatch_once_t once;
 dispatch_once(&once,^{store=[[TIOGlassesLanguageStore alloc]initWithDefaults:[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.glasses"]];});return store;
}
// What is known of the pair in use becomes the language of the lines for the glasses. With no pair it stays, so that a short loss of the
// link doesn't switch the language of a running trip.
static BOOL PairSeen;   // a pair was in use since the app started
static void TakeOver(void){NSString *pair=TIOProtocolDevice();if(pair.length){PairSeen=YES;TIOSetGlassesOwnLanguage([Store() languageOf:pair]);}}
BOOL TIOGlassesFollowRayNeo(void){return TIOGlassesOwnLanguage()||(!PairSeen&&[Store() knowsAny]);}
void TIOLanguageFlagObserveCall(id plugin,NSString *method,NSDictionary *args){
 NSString *pair=nil,*lang=TIORayNeoLanguageChange(method,args,&pair);if(!lang)return;
 [Store() rayNeoSent:lang pair:pair];TakeOver();
}
void TIOLanguageFlagStart(void){
 NSCAssert(NSThread.isMainThread,@"main only");static dispatch_once_t once;
 dispatch_once(&once,^{
  (void)Link();NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
  TakeOver();
  [center addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){TakeOver();}];
  [center addObserverForName:TDGlassesStatusDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   id pair=n.userInfo[@"device"];if(![pair isKindOfClass:NSString.class])return;
   [Store() answered:pair language:n.userInfo[@"language"] source:n.userInfo[@"language_source"]];TakeOver();
  }];
  for(NSString *name in @[UIApplicationDidBecomeActiveNotification,TIOUILanguageDidChangeNotification,TIOProtocolDeviceDidChangeNotification]){
   [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){SchedulePush();}];
  }
  // Control Center or a call only interrupts (AppPresence.h): a push under way finishes; a real background drops it and
  // the push scheduled for it. didBecomeActive above pushes again, after an interruption as after a background.
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:center left:^{++PushEpoch;[Link() cancel];} back:nil];
  // Installation can happen after didBecomeActive; the first peer notification
  // supplies the target when the cold-launch push finds none.
  SchedulePush();
 });
}
BOOL TIOLanguageFlagConsume(NSDictionary *e){return [Link() consume:e];}
NSDictionary *TIOLanguageFlagStatus(void){return Link().status;}

void TIOLanguageFlagSync(void){NSCAssert(NSThread.isMainThread,@"main only");[Link() syncLanguage:TIOGlassesLanguageCode(TIOUILanguage())];}
