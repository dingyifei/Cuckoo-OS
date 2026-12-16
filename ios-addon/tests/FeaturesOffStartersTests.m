// C41: what language, "stay unlocked while worn", the charge limit and the battery levels send by themselves once glasses connect. The
// owner's stored settings are there (C39's, as after the update), all four starters run, and nobody taps anything.
// argv: gate | on | off.
// gate: the names are on as on 1.0.37, the glasses are not known: 0 calls, not even the question for their abilities. They become known:
// each starter sends its message. Their entry goes: silence again, also from the timers that were running. Known again: each sends again.
// on: a host that doesn't ask first (1.0.21) sends all of them without any answer. off: the names are off, the glasses known: 0 calls.
// The waits are real: the starters' delays are 2, 3 and 5 s. The limit's slow tries (30 s) are not waited for.
#import "FeaturesOffHarness.h"
#import <UIKit/UIKit.h>
#import "LanguageFlag.h"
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
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
static NSUInteger Asked;
uint32_t TDGlassesCaps(void){return TIOProtocolDevice().length?TD_CAPS_TMG24:0;}   // the glasses' abilities, as far as features see the glasses
BOOL TDGlassesCapsRefresh(void){Asked++;return NO;}
void TIOHubReload(void){}
void TIOStyleResearchTable(UITableViewController *controller){(void)controller;}
void TIOStyleResearchCell(UITableViewCell *cell){(void)cell;}
UINavigationController *TIOCreateTurboHub(UIViewController *root){(void)root;return nil;}
dispatch_block_t TIOGlassesFirmwareOpener(UIViewController *page){(void)page;return nil;}
void TIONotice(UIViewController *from,NSString *title,NSString *message){(void)from;(void)title;(void)message;}
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,dispatch_block_t confirmed){(void)from;(void)title;(void)message;(void)action;(void)destructive;(void)confirmed;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}

// ---- Settings of this test program's own, under the names the app uses, removed at the end ----------------------------------
static NSString *const LockSuite=@"org.turboio.addon.lock",*const BatterySuite=@"org.turboio.addon.battery";
static NSString *OwnName(NSString *suite){return [NSString stringWithFormat:@"org.turboio.tests.starters.%d.%@",getpid(),suite.pathExtension];}
typedef __attribute__((ns_returns_retained)) id (*SuiteInit)(__attribute__((ns_consumed)) id,SEL,NSString *);
static SuiteInit StockInit;
static __attribute__((ns_returns_retained)) id OwnInit(__attribute__((ns_consumed)) id self,SEL cmd,NSString *suite){
 return StockInit(self,cmd,[suite isEqual:LockSuite]||[suite isEqual:BatterySuite]?OwnName(suite):suite);
}
static void RemoveOwn(void){@autoreleasepool{for(NSString *suite in @[LockSuite,BatterySuite])[[NSUserDefaults new] removePersistentDomainForName:OwnName(suite)];}}
static void OwnerSettings(void){
 Method m=class_getInstanceMethod(NSUserDefaults.class,@selector(initWithSuiteName:));StockInit=(SuiteInit)method_getImplementation(m);method_setImplementation(m,(IMP)OwnInit);
 RemoveOwn();atexit(RemoveOwn);
 NSUserDefaults *lock=[[NSUserDefaults alloc]initWithSuiteName:LockSuite],*battery=[[NSUserDefaults alloc]initWithSuiteName:BatterySuite];
 [lock setBool:YES forKey:@"stayUnlockedWorn"];[lock setObject:@[Peer] forKey:@"lockPeers"];[battery setObject:@80 forKey:@"chargeLimitShown"];
 CHECK([[[NSUserDefaults alloc]initWithSuiteName:OwnName(LockSuite)] boolForKey:@"stayUnlockedWorn"]);   // it really is ours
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
// The glasses answer the lock's question, once each: only then does "stay unlocked" go out. Everything else stays unanswered.
static NSUInteger Seen;
static void Answer(void){
 for(;Seen<Payloads.count;Seen++){
  TLKCommand q;if(!Lock(Payloads[Seen],&q)||q.op!=TLK_OP_QUERY)continue;
  TLKReply r={.request=q.request,.token=7,.client=q.client,.op=q.op,.result=TLK_R_OK,.flags=TLK_F_ENABLED|TLK_F_MOTION_SUPPORTED,.fold_min=1,.idle_min=5};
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
int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"gate")||!strcmp(argv[1],"on")||!strcmp(argv[1],"off")));Gate=!strcmp(argv[1],"gate");Features=strcmp(argv[1],"off")!=0;
 OwnerSettings();
 TIOLanguageFlagStart();TIOGlassesLockStart();TIOChargeLimitStart();TIOBatteryLevelsStart();   // as Addon.m, here also with the names off
 StockConnects();
 if(Gate){
  CHECK(!Sent(8).count&&Asked==0&&!TIOGlassesOpen());   // connected, not known
  Known(YES);CHECK(AllSent(8));
  Known(NO);CHECK(!Sent(8).count&&Asked==0);
  Known(YES);CHECK(AllSent(8));
 }else{
  if(!Features)Known(YES);
  CHECK(Features?AllSent(8):!Sent(8).count);
 }
 printf("PASS: starters, %s: %lu messages (%u checks)\n",argv[1],(unsigned long)Calls.count,Checks);
}return 0;}
