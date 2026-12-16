// Fast turns on the Menu and wheel page (MenuLayoutUI.m) with the real UIKit (Mac Catalyst), the real links and codecs; only the glasses
// are simulated. What it pins: the level shows once it is read, also when the glasses' status came after the page's first read and
// when that first read failed; a level chosen in the list page is sent only once this page is back, and counts as saved by the glasses'
// reply; neither the second read nor the write goes out while the menu picture's tiles are being read.
#include "../MenuLayoutUI.m"
#include "diagnostics.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- What the page links to
NSString *const TIOProtocolLinkDidChangeNotification=@"link";
NSString *TIOProtocolDevice(void){return nil;} id TIOProtocolPlugin(TIOFeature f){(void)f;return nil;} NSDictionary *TIOProtocolRoute(NSInteger b){(void)b;return nil;}
TIOProtocolLink TIOProtocolLinkState(void){return TIOProtocolLinkUp;} void TIOProtocolObserveLink(NSDictionary *e){(void)e;}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
NSString *TDGlassesFirmware(void){return nil;} BOOL TDGlassesCapsRefresh(void){return NO;} uint32_t TDGlassesDetent(void){return 0;} uint32_t TDGlassesCaps(void){return 0;} void TIOGlassesLockHubRefresh(void){}
TIOGlassesSystem TIOGlassesSystemNow(void){return TIOGlassesSystem10722;} NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem s){(void)s;return key;}
void TIOAttachInfo(UIViewController *vc,NSString *t,NSString *b){(void)vc;(void)t;(void)b;}
void TIOConfirm(UIViewController *h,NSString *t,NSString *m,NSString *a,BOOL d,void(^go)(void)){(void)h;(void)t;(void)m;(void)a;(void)d;(void)go;}
void TIOStyleResearchTable(UITableViewController *c){(void)c;} void TIOStyleResearchCell(UITableViewCell *c){(void)c;}
UINavigationController *TIOCreateTurboHub(UIViewController *root){return [[UINavigationController alloc]initWithRootViewController:root];}

static void Spin(double seconds){CFRunLoopRunInMode(kCFRunLoopDefaultMode,seconds,false);}
static void Show(TIOMenuLayoutUI *page){[page loadViewIfNeeded];[page viewWillAppear:NO];[page viewDidAppear:NO];}
static void Leave(TIOMenuLayoutUI *page){[page viewWillDisappear:NO];[page viewDidDisappear:NO];}
static NSString *Spoken(UIView *v){   // a kit row's element holds its value for VoiceOver
 if(v.isAccessibilityElement&&v.accessibilityValue.length)return v.accessibilityValue;
 for(UIView *s in v.subviews){NSString *t=Spoken(s);if(t)return t;}return nil;
}
static NSString *Row(TIOMenuLayoutUI *page){return Spoken([page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:SectionWheel]].contentView);}

int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");
 // The preview's canned glasses: the status that names the setting comes after the page's first read.
 NSDictionary *want=@{@"knob-fast":@"Normal",@"knob-fast-saved":[NSString stringWithFormat:@"Strong, %@",TIOKitSaveStateText(TIOKitSaveSaved)],@"knob-fast-late":@"Normal",@"knob-tmg9":TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware)};
 for(NSString *fixture in want){
  TIOMenuLayoutUI *page=(TIOMenuLayoutUI *)TIOMenuLayoutPreviewController(fixture);Show(page);Spin(2.5);
  if(![Row(page) isEqual:want[fixture]])fprintf(stderr,"%s: %s\n",fixture.UTF8String,Row(page).UTF8String);
  CHECK([Row(page) isEqual:want[fixture]]&&page.saved==TIOMenuLayoutSaveNone);Leave(page);
 }
 // Glasses whose tiles do not answer: the tiles' questions last several seconds.
 __block uint32_t caps=TD_CAPS_TMG9;__block uint8_t stored=TML_FAST_NORMAL+1;__block __weak TIOMenuLayoutLink *weak=nil;NSMutableArray<NSNumber *> *sent=[NSMutableArray new];   // per command: op, or 10 + the level written
 TIOMenuLayoutLink *link=[[TIOMenuLayoutLink alloc]initWithPeer:^{return @"g";} allowed:^BOOL{return YES;} clock:^{return NSProcessInfo.processInfo.systemUptime;} caps:^uint32_t{return caps;} send:^BOOL(NSData *data){
  TMLCommand q;uint8_t raw[32],wire[74];CHECK(tml_uncarrier(data.bytes,data.length,raw,false)&&tml_decode(raw,32,&q));[sent addObject:@(q.fast?10+q.fast-1:q.op)];if(q.fast)stored=q.fast;
  TMLState s={.token=q.op==TML_QUERY?99:0,.stored={.rows=2,.generation=7,.fast=stored}};tml_reply(raw,&s,&q,TML_OK);tml_carrier(wire,raw,true);
  [weak consume:@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"g",@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}];return YES;
 }];weak=link;
 TIOMenuLayoutUI *page=[[TIOMenuLayoutUI alloc]initWithStyle:UITableViewStyleInsetGrouped];page.link=link;
 page.tileLink=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"g";} allowed:^BOOL{return YES;} clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(NSData *d){(void)d;return YES;}];
 UINavigationController *nav=[[UINavigationController alloc]initWithRootViewController:[UIViewController new]];[nav pushViewController:page animated:NO];
 Show(page);CHECK(page.readingTiles&&[sent isEqual:@[@(TML_QUERY)]]);
 caps|=TD_CAP_KNOB_FAST;[page tick];CHECK(page.readingTiles&&sent.count==1&&link.fastTurnsUnread);   // due, and waits
 for(int i=0;i<12&&page.readingTiles;i++)Spin(1);
 Spin(1.5);CHECK(!page.readingTiles&&sent.count==2&&link.fastTurns==TML_FAST_NORMAL&&[Row(page) isEqual:@"Normal"]);
 // The list page: what it chose waits until this page is back and has read the glasses, then goes out once.
 [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:SectionWheel]];
 CHECK([nav.topViewController isKindOfClass:TIOKitChoiceController.class]);Leave(page);CHECK(page.away);
 page.fastPick=TML_FAST_STRONG;page.fastWaits=YES;page.fastSave=TIOKitSaveSending;[page sendFast];CHECK(sent.count==2);
 [nav popViewControllerAnimated:NO];Show(page);
 CHECK([sent isEqual:(@[@(TML_QUERY),@(TML_QUERY),@(TML_QUERY),@(10+TML_FAST_STRONG)])]&&page.fastSave==TIOKitSaveSaved&&link.fastTurns==TML_FAST_STRONG&&[Row(page) hasPrefix:@"Strong"]);
 CHECK(page.readingTiles);page.fastPick=TML_FAST_OFF;page.fastWaits=YES;[page sendFast];CHECK(sent.count==4&&page.fastWaits);   // the tiles are being read again: the write waits
 Leave(page);
 printf("PASS: fast turns row: read late, read again, chosen, saved, and never over the tiles' read (%u checks)\n",Checks);
}return 0;}
