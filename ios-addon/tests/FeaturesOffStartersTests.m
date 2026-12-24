// What language, "stay unlocked while worn", the charge limit and the battery levels send by themselves once glasses connect. The
// user's stored settings are there (as after an update of the app), all four starters run, and nobody taps anything.
// argv: gate | on | off | drops | pin.
// gate: the names are on as on 1.0.37, the glasses are not known: 0 calls, not even the question for their abilities. They become known:
// each starter sends its message. Their entry goes: silence again, also from the timers that were running. Known again: each sends again.
// on: a build that asks nothing first sends all of them without any answer. off: the names are off, the glasses known: 0 calls.
// drops: "stay unlocked while worn" counts a link lost soon after it was switched on, also when the same glasses come back, and goes off
// after two in a row. A link lost while an update is started doesn't count.
// pin: the user turns the lock on, on its page: glasses whose head motion is off get "stay unlocked" right after the PIN, if it is wanted.
// Then Dismiss there clears only the wrong tries that the card shows.
// The waits are real: the starters' delays are 2, 3 and 5 s. The limit's slow tries (30 s) are not waited for.
#import "FeaturesOffHarness.h"
#import <UIKit/UIKit.h>
#import "LanguageFlag.h"
#import "TIOLanguage.h"
#import "GlassesLockUI.h"
#import "GlassesLock.h"
#import "BatteryInfoUI.h"
#import "BatteryInfo.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#import "TDPhoneBridge.h"
#import "ExperimentalOTAFlash.h"
#include "lang_flag.h"
#include "lock_codec.h"
#include "battery_codec.h"
#include "diagnostics.h"

// ---- The app around the starters -------------------------------------------------------------------------------------------
static BOOL Updating;
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":Updating?@2:@0,@"started":@(Updating)};}
static NSUInteger Asked;
uint32_t TDGlassesCaps(void){return TIOProtocolDevice().length?TD_CAPS_TMG24:0;}   // the glasses' abilities, as far as features see the glasses
BOOL TDGlassesCapsRefresh(void){Asked++;return NO;}
NSString *const TDGlassesStatusDidChangeNotification=@"TDGlassesStatusDidChange";
void TIOHubReload(void){}
void TIOStyleResearchTable(UITableViewController *controller){(void)controller;}
void TIOStyleResearchCell(UITableViewCell *cell){(void)cell;}
UINavigationController *TIOCreateTurboHub(UIViewController *root){(void)root;return nil;}
dispatch_block_t TIOGlassesFirmwareOpener(UIViewController *page){(void)page;return nil;}
void TIONotice(UIViewController *from,NSString *title,NSString *message){(void)from;(void)title;(void)message;}
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,dispatch_block_t confirmed){(void)from;(void)title;(void)message;(void)action;(void)destructive;(void)confirmed;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}

// ---- Settings of this test program's own, under the names the app uses, removed at the end ----------------------------------
static NSString *const LockSuite=@"org.turboio.addon.lock",*const BatterySuite=@"org.turboio.addon.battery",*const GlassesSuite=@"org.turboio.addon.glasses",*const PageSuite=@"io.turboio.official-private-addon";   // the last holds the language chosen for the pages
static NSString *OwnName(NSString *suite){return [NSString stringWithFormat:@"org.turboio.tests.starters.%d.%@",getpid(),suite.pathExtension];}
typedef __attribute__((ns_returns_retained)) id (*SuiteInit)(__attribute__((ns_consumed)) id,SEL,NSString *);
static SuiteInit StockInit;
static __attribute__((ns_returns_retained)) id OwnInit(__attribute__((ns_consumed)) id self,SEL cmd,NSString *suite){
 return StockInit(self,cmd,[@[LockSuite,BatterySuite,GlassesSuite,PageSuite] containsObject:suite]?OwnName(suite):suite);
}
static void RemoveOwn(void){@autoreleasepool{for(NSString *suite in @[LockSuite,BatterySuite,GlassesSuite,PageSuite])[[NSUserDefaults new] removePersistentDomainForName:OwnName(suite)];}}
static void OwnerSettings(void){
 Method m=class_getInstanceMethod(NSUserDefaults.class,@selector(initWithSuiteName:));StockInit=(SuiteInit)method_getImplementation(m);method_setImplementation(m,(IMP)OwnInit);
 RemoveOwn();atexit(RemoveOwn);
 NSUserDefaults *lock=[[NSUserDefaults alloc]initWithSuiteName:LockSuite],*battery=[[NSUserDefaults alloc]initWithSuiteName:BatterySuite];
 [lock setBool:YES forKey:@"stayUnlockedWorn"];[lock setObject:@[Peer] forKey:@"lockPeers"];[battery setObject:@80 forKey:@"chargeLimitShown"];
 CHECK([[[NSUserDefaults alloc]initWithSuiteName:OwnName(LockSuite)] boolForKey:@"stayUnlockedWorn"]);   // it really is ours
 [[[NSUserDefaults alloc]initWithSuiteName:GlassesSuite] setObject:@{Peer:@"zh"} forKey:@"language.v1"];TIOSetUILanguageOverride(@"en");   // the glasses said Chinese last time
}
// The glasses' answer to a status question, as TDPhoneBridge.m posts it; language nil: they named none.
static void Status(NSString *pair,NSNumber *language,NSNumber *source){
 NSMutableDictionary *said=[@{@"device":pair} mutableCopy];said[@"language"]=language;said[@"language_source"]=source;
 [NSNotificationCenter.defaultCenter postNotificationName:TDGlassesStatusDidChangeNotification object:nil userInfo:said];
}
static BOOL Lines(NSString *lang){CHECK([TIOUILanguage() isEqual:@"en"]);return [TIOGlassesLanguage() isEqual:lang];}
// RayNeo AI sets the language of the glasses.
static void RayNeoSets(NSString *code){
 NSData *json=[[NSString stringWithFormat:@"{\"cmd\":\"language_change\",\"payload\":{\"data\":\"{\\\"currentLang\\\":\\\"%@\\\"}\"}}",code] dataUsingEncoding:NSUTF8StringEncoding];CHECK(json.length<128);
 NSMutableData *d=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,5,0x1a,(uint8_t)json.length} length:6];[d appendData:json];
 TIOLanguageFlagObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":Peer,@"businessId":@15,@"payload":[FlutterStandardTypedData typedDataWithBytes:d]});
}
// The language of the lines for the glasses: what their status answers and RayNeo's own message say, each pair for itself. The change of
// the pair is told a moment later (ProtocolContext.m), so each one is waited for.
static void FollowsTheGlasses(void){
 Spin(0.05);CHECK(Lines(@"zh")&&TIOGlassesFollowRayNeo());   // kept from last time, before any answer
 Status(Peer,@0,@1);CHECK(Lines(@"en")&&[TIOGlassesOwnLanguage() isEqual:@"en"]);Status(Peer,@1,@1);CHECK(Lines(@"zh"));
 Status(@"glasses-2",@0,@1);CHECK(Lines(@"zh"));   // another pair's answer is about that pair
 [NSNotificationCenter.defaultCenter postNotificationName:TDGlassesStatusDidChangeNotification object:nil];CHECK(Lines(@"zh"));   // an answer that names no pair
 RayNeoSets(@"en-US");CHECK(Lines(@"en"));RayNeoSets(@"zh-TW");CHECK(Lines(@"zh"));
 // No pair in use: the language stays. The other pair brings its own.
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});Spin(0.05);Status(@"glasses-2",@0,@1);CHECK(!TIOProtocolDevice()&&Lines(@"zh")&&TIOGlassesFollowRayNeo());
 TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":@"glasses-2",@"businessId":@20});Spin(0.05);CHECK([TIOProtocolDevice() isEqual:@"glasses-2"]&&Lines(@"en"));
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":@"glasses-2"});StockConnects();Spin(0.05);CHECK(Lines(@"zh"));
 // Firmware that follows this app says source 2, or names no language: the lines follow this app again, and RayNeo's message changes nothing.
 // The Language page says so too, although the language of glasses-2 is still kept, and it stays so once they are gone.
 for(int i=0;i<2;i++){Status(Peer,@1,@1);CHECK(Lines(@"zh"));Status(Peer,i?nil:@1,i?nil:@2);CHECK(Lines(@"en")&&!TIOGlassesOwnLanguage()&&!TIOGlassesFollowRayNeo());RayNeoSets(@"zh-CN");CHECK(Lines(@"en"));}
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});Spin(0.05);CHECK(!TIOProtocolDevice()&&!TIOGlassesFollowRayNeo());StockConnects();Spin(0.05);CHECK(!TIOGlassesFollowRayNeo());
}

// ---- What went out ----------------------------------------------------------------------------------------------------------
static BOOL Lock(NSData *d,TLKCommand *q){uint8_t raw[32];return tlk_uncarrier(d.bytes,d.length,raw,false)&&tlk_decode(raw,32,q);}
static NSString *Kind(NSData *d){
 uint8_t raw[32];TLKCommand lock;TBQCommand battery;TLGCommand language;
 if(Lock(d,&lock))return lock.op==TLK_OP_QUERY?@"lock question":lock.op==TLK_OP_MOTION_ON?@"stay unlocked":@"?";
 if(tba_uncarrier(d.bytes,d.length,raw,false)&&tbq_decode(raw,32,&battery)){
  if(battery.op==TBQ_OP_READ_PAGE)return @"battery levels";
  if(battery.op==TBQ_OP_LIMIT&&battery.flags==TBL_F_QUERY)return @"limit question";
  return battery.op==TBQ_OP_LIMIT&&battery.target==TIOBatteryLimitWireTarget(80)&&!battery.flags?@"charge limit":@"?";
 }
 return tlg_uncarrier(d.bytes,d.length,raw,false)&&tlg_decode(raw,32,&language)&&language.op==TLG_SET?@"language":@"?";
}
// The glasses answer the lock's question, once each: only then does "stay unlocked" go out. Changes they answer only while Accepts.
// Everything else stays unanswered.
static NSUInteger Seen;static BOOL Accepts;static uint8_t Wrong;static uint8_t LockFlags=TLK_F_ENABLED|TLK_F_MOTION_SUPPORTED;
static void Answer(void){
 for(;Seen<Payloads.count;Seen++){
  TLKCommand q;if(!Lock(Payloads[Seen],&q)||(q.op!=TLK_OP_QUERY&&!Accepts))continue;
  if(q.op==TLK_OP_SET_PIN)LockFlags|=TLK_F_ENABLED;if(q.op==TLK_OP_MOTION_ON)LockFlags|=TLK_F_MOTION;if(q.op==TLK_OP_ACK_FAILURES)Wrong=0;
  TLKReply r={.request=q.request,.token=q.op==TLK_OP_QUERY?7:0,.client=q.client,.op=q.op,.result=TLK_R_OK,.flags=LockFlags,.fold_min=1,.idle_min=5,.unacked=Wrong};
  uint8_t raw[32],wire[74];tlk_reply_encode(raw,&r);CHECK(tlk_reply_decode(raw,32,&r));tlk_carrier(wire,raw,true);
  CHECK(TIOGlassesLockConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}));
 }
}
static NSSet<NSString *> *Sent(double seconds){
 NSUInteger from=Calls.count;for(double end=NSProcessInfo.processInfo.systemUptime+seconds;NSProcessInfo.processInfo.systemUptime<end;){Spin(0.05);Answer();}
 NSMutableSet *kinds=[NSMutableSet new];for(NSUInteger i=from;i<Calls.count;i++){CHECK([Calls[i] isEqual:@"business 15"]);[kinds addObject:Kind(Payloads[i])];}return kinds;
}
// Every starter sent its own message and nothing else did. A limit without an answer is followed by one question, maybe within the wait.
static BOOL AllSent(double seconds){
 NSMutableSet *kinds=[Sent(seconds) mutableCopy];[kinds removeObject:@"limit question"];
 return [kinds isEqual:[NSSet setWithArray:@[@"language",@"lock question",@"stay unlocked",@"charge limit",@"battery levels"]]];
}
static NSUserDefaults *LockSettings(void){return [[NSUserDefaults alloc]initWithSuiteName:LockSuite];}
// The glasses restart: the link goes and comes back under the same id, with head motion off.
static void Lost(void){TIOProtocolObserveLink(LinkEvent(NO));Spin(0.05);LockFlags&=(uint8_t)~TLK_F_MOTION;}
static BOOL SwitchedOn(void){return [Sent(5.6) containsObject:@"stay unlocked"]&&(LockFlags&TLK_F_MOTION);}
static void Drops(void){
 Accepts=YES;CHECK(SwitchedOn());
 Lost();CHECK([LockSettings() integerForKey:@"earlyDrops"]==1&&[LockSettings() boolForKey:@"stayUnlockedWorn"]);
 TIOProtocolObserveLink(LinkEvent(YES));CHECK(SwitchedOn());
 Updating=YES;Lost();Updating=NO;CHECK([LockSettings() integerForKey:@"earlyDrops"]==1&&[LockSettings() boolForKey:@"stayUnlockedWorn"]);
 TIOProtocolObserveLink(LinkEvent(YES));CHECK(SwitchedOn());
 Lost();CHECK(![LockSettings() boolForKey:@"stayUnlockedWorn"]&&[LockSettings() boolForKey:@"offAfterDrops"]);
 TIOProtocolObserveLink(LinkEvent(YES));CHECK(![Sent(5.6) containsObject:@"stay unlocked"]);
}
// The alert with the two PIN fields, caught before UIKit (there is no window to show it in).
static UIAlertController *Alert;
static void CatchAlerts(void){
 method_setImplementation(class_getInstanceMethod(UIViewController.class,@selector(presentViewController:animated:completion:)),
  imp_implementationWithBlock(^(UIViewController *from,UIViewController *shown,BOOL animated,void(^done)(void)){(void)from;(void)animated;(void)done;if([shown isKindOfClass:UIAlertController.class])Alert=(UIAlertController *)shown;}));
}
// The lock commands that turning the lock on sent, in order.
static NSArray<NSNumber *> *TurnOn(UIViewController *page){
 UISwitch *on=[UISwitch new];on.on=YES;Alert=nil;SEL changed=NSSelectorFromString(@"enableChanged:");CHECK([page respondsToSelector:changed]);
 ((void(*)(id,SEL,id))[page methodForSelector:changed])(page,changed,on);CHECK(Alert.textFields.count==2);
 for(UITextField *f in Alert.textFields)f.text=@"1234";
 NSUInteger from=Payloads.count;
 for(UIAlertAction *a in Alert.actions)if([a.title isEqual:TIOText(@"lock.pin.set")]){void(^h)(UIAlertAction *)=[a valueForKey:@"handler"];h(a);}
 for(int i=0;i<20;i++){Spin(0.05);Answer();}
 NSMutableArray *ops=[NSMutableArray new];TLKCommand q;for(NSUInteger i=from;i<Payloads.count;i++)if(Lock(Payloads[i],&q)&&q.op!=TLK_OP_QUERY)[ops addObject:@(q.op)];return ops;
}
// Dismiss on the lock's page, and the lock commands that it sent. The card's line of wrong tries is read with it.
static NSArray<NSNumber *> *Dismiss(UIViewController *page){
 SEL dismiss=NSSelectorFromString(@"dismissFailures");NSUInteger from=Payloads.count;CHECK([page respondsToSelector:dismiss]);((void(*)(id,SEL))[page methodForSelector:dismiss])(page,dismiss);
 for(int i=0;i<10;i++){Spin(0.05);Answer();}
 NSMutableArray *ops=[NSMutableArray new];TLKCommand q;for(NSUInteger i=from;i<Payloads.count;i++)if(Lock(Payloads[i],&q))[ops addObject:@(q.op)];return ops;
}
static BOOL Warns(UIViewController *page,unsigned tries){
 NSString *many=TIOText(@"lock.wrong.many"),*warning=[page valueForKeyPath:@"card.face.warning"];return tries?[warning isEqual:[NSString stringWithFormat:many,tries]]:!warning;
}
static void Pin(void){
 const uint8_t off=TLK_F_MOTION_SUPPORTED;CatchAlerts();Accepts=YES;LockFlags=off;
 CHECK(![Sent(5.6) containsObject:@"stay unlocked"]);   // connected with the lock off: nothing to switch on
 UIViewController *page=TIOGlassesLockController();[page loadViewIfNeeded];[page viewWillAppear:NO];for(int i=0;i<10;i++){Spin(0.05);Answer();}
 CHECK([TurnOn(page) isEqual:(@[@(TLK_OP_SET_PIN),@(TLK_OP_MOTION_ON)])]&&LockFlags==(off|TLK_F_ENABLED|TLK_F_MOTION));
 for(int k=0;k<2;k++){   // head motion still on, or the switch off: the PIN alone
  LockFlags=k?off:off|TLK_F_MOTION;[LockSettings() setBool:!k forKey:@"stayUnlockedWorn"];[page viewWillAppear:NO];for(int i=0;i<10;i++){Spin(0.05);Answer();}
  CHECK([TurnOn(page) isEqual:(@[@(TLK_OP_SET_PIN)])]);
 }
 // Dismiss clears only the count on the card. A wrong try since is shown instead, also when the link has read it and the page has not drawn it.
 Wrong=3;[page viewWillAppear:NO];for(int i=0;i<10;i++){Spin(0.05);Answer();}
 CHECK(Warns(page,3));
 Wrong=4;CHECK([Dismiss(page) isEqual:(@[@(TLK_OP_QUERY)])]&&Wrong==4&&Warns(page,4));
 Wrong=5;[(TIOGlassesLockLink *)[page valueForKey:@"link"] query:nil];Spin(0.05);Answer();CHECK(Warns(page,4));
 CHECK([Dismiss(page) isEqual:(@[@(TLK_OP_QUERY)])]&&Wrong==5&&Warns(page,5));
 // A lower count is made of other tries: those on the card were cleared without the page knowing it, and two are new.
 Wrong=2;CHECK([Dismiss(page) isEqual:(@[@(TLK_OP_QUERY)])]&&Wrong==2&&Warns(page,2));
 CHECK([Dismiss(page) isEqual:(@[@(TLK_OP_QUERY),@(TLK_OP_ACK_FAILURES)])]&&!Wrong&&Warns(page,0));
}
int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"gate")||!strcmp(argv[1],"on")||!strcmp(argv[1],"off")||!strcmp(argv[1],"drops")||!strcmp(argv[1],"pin")));Gate=!strcmp(argv[1],"gate");Features=strcmp(argv[1],"off")!=0;
 OwnerSettings();
 TIOLanguageFlagStart();TIOGlassesLockStart();TIOChargeLimitStart();TIOBatteryLevelsStart();   // as Addon.m, here also with the names off
 // The glasses are off since the app started. The Language page knows from last time whose language they use; the lines for them wait.
 Spin(0.05);CHECK(TIOGlassesFollowRayNeo()&&!TIOGlassesOwnLanguage()&&Lines(@"en"));
 StockConnects();
 if(!strcmp(argv[1],"drops"))Drops();
 else if(!strcmp(argv[1],"pin"))Pin();
 else if(Gate){
  CHECK(!Sent(8).count&&Asked==0&&!TIOGlassesOpen()&&Lines(@"en"));   // connected, not known
  Known(YES);CHECK(AllSent(8)&&Lines(@"zh"));
  Known(NO);CHECK(!Sent(8).count&&Asked==0);
  Known(YES);CHECK(AllSent(8));
 }else{
  if(!Features)Known(YES);else{NSUInteger asked=Asked;FollowsTheGlasses();CHECK(Asked==asked&&!Calls.count);}   // it asks and sends nothing
  CHECK(Features?AllSent(8):!Sent(8).count);
 }
 printf("PASS: starters, %s: %lu messages (%u checks)\n",argv[1],(unsigned long)Calls.count,Checks);
}return 0;}
