// Pages that lose sections with the real UIKit (Mac Catalyst): Battery, All readings, Battery lab, Glasses lock, Reminders and the test bench,
// while they open or are shown and the glasses disconnect, access to the reminders is taken away, or the glasses' version becomes known.
// UIKit counts a page's sections early and asks for them later, also when a header is set, so the old ones must be there until the reload.
// Reminders also: it opens the store of the reminders only with access to them. Flash copy has the same check in its own test. Glasses lock also: a page that opens sends one QUERY, and nothing without glasses.
#import <UIKit/UIKit.h>
#import "BatteryInfoUI.h"
#import "TIODesign.h"
#include "diagnostics.h"
#import "GlassesLockUI.h"
#import "GlassesTestBenchUI.h"
#import "GlassesVersion.h"
#import "RemindersPage.h"
#import "RemindersRuntime.h"
#import "RemindersSource.h"
#import "RemindersSync.h"
#import "RemindersUI.h"
#import "ResearchUI.h"
#import "TDPhoneBridge.h"
#import "TIOConfirm.h"
#import "TIOKit.h"
#import "TIOLanguage.h"
#import "ExperimentalOTAFlash.h"
#import "FocusBridge.h"
#import "GlassesKnown.h"
#import "MusicPlayer.h"
#import "ProtocolContext.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)
extern UIViewController *TIOBatteryPreviewController(NSString *),*TIOGlassesLockPreviewController(NSString *),*TIORemindersPreviewController(NSDictionary *);
extern NSArray<NSString *> *TIOGlassesLockPreviewSent(void);

// ---- The app around the pages
static BOOL Refuse;   // the glasses' version is known, and that one takes no cards
TIOGlassesSystem TIOGlassesSystemNow(void){return Refuse?TIOGlassesSystem10722:TIOGlassesSystemUnknown;}
NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem system){(void)system;return key;}
static BOOL FocusOff;
BOOL TIOFeatureOn(TIOFeature feature){return !(FocusOff&&feature==TIOFeature_focus);}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
uint32_t TDGlassesCaps(void){return 0;}
BOOL TDGlassesCapsRefresh(void){return NO;}
void TIOHubReload(void){}
void TIOStyleResearchTable(UITableViewController *c){(void)c;}
void TIOStyleResearchCell(UITableViewCell *c){(void)c;}
UINavigationController *TIOCreateTurboHub(UIViewController *root){return [[UINavigationController alloc]initWithRootViewController:root];}
dispatch_block_t TIOGlassesFirmwareOpener(UIViewController *page){(void)page;return nil;}
void TIONotice(UIViewController *from,NSString *title,NSString *message){(void)from;(void)title;(void)message;}
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,dispatch_block_t confirmed){(void)from;(void)title;(void)message;(void)action;(void)destructive;(void)confirmed;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}
NSString *const TIOProtocolDeviceDidChangeNotification=@"TIOProtocolDeviceDidChange",*const TIOProtocolGlassesLostNotification=@"TIOProtocolGlassesLost",*const TIOProtocolLinkDidChangeNotification=@"TIOProtocolLinkDidChange";
NSString *TIOProtocolDevice(void){return nil;}
TIOProtocolLink TIOProtocolLinkState(void){return TIOProtocolLinkDown;}
BOOL TIOProtocolSendBusiness(TIOFeature feature,NSInteger business,NSData *payload){(void)feature;(void)business;(void)payload;abort();}   // the pages talk to made-up glasses only
NSString *const TIORemindersDidChangeNotification=@"TIORemindersDidChange",*const TIORemindersStatusDidChangeNotification=@"TIORemindersStatusDidChange";
static NSUInteger Observes;static TIORemindersAccess Access;   // how often the page opened the reminders' store, and what iOS allows
void TIORemindersObserveChanges(void){Observes++;}
TIORemindersAccess TIORemindersAuthorization(void){return Access;}
void TIORemindersPageFacts(void(^done)(NSDictionary *)){(void)done;}
void TIORemindersRequestAccess(void(^done)(TIORemindersAccess)){(void)done;}
void TIORemindersSetList(NSString *list,BOOL on){(void)list;(void)on;}
void TIORemindersSetShown(BOOL on){(void)on;}
void TIORemindersSetDueOrder(BOOL due){(void)due;}
void TIORemindersGiveBack(void){}
BOOL TDCBenchInstall(NSString *text){(void)text;return NO;}
BOOL TDCBenchRemove(void){return NO;}
NSString *TDCBenchNote(void){return @"";}
@implementation TIOGlassesKnown
+ (instancetype)shared{return nil;}
@end
static unsigned Bridges,Cancels;   // how often the bench asked for the focus timer's bridge, and dropped a start that waits
@implementation TFFocusBridge
+ (instancetype)shared{Bridges++;static TFFocusBridge *b;return b?:(b=[self new]);}
- (NSDictionary *)snapshot{return nil;} - (NSString *)note{return @"";} - (BOOL)ready{return NO;} - (double)remaining{return 0;}
- (void)cancelStart{Cancels++;}
@end
@implementation TMPlayer
+ (instancetype)shared{return nil;}
@end

/* Opened as a push does it: loaded and counted, its rows not asked for yet. */
static UITableViewController *Opened(UIViewController *c,NSInteger sections){
 UITableViewController *page=(UITableViewController *)c;[page loadViewIfNeeded];page.view.frame=CGRectMake(0,0,390,800);
 if(page.tableView.numberOfSections!=sections)fprintf(stderr,"%s has %ld sections\n",NSStringFromClass(page.class).UTF8String,(long)page.tableView.numberOfSections);
 CHECK(page.tableView.numberOfSections==sections);return page;
}

static UIView *Named(UIView *view,NSString *name){if([view.accessibilityIdentifier isEqual:name])return view;for(UIView *v in view.subviews){UIView *found=Named(v,name);if(found)return found;}return nil;}
static BOOL Says(UIView *view,NSString *key){if([view isKindOfClass:UILabel.class]&&[((UILabel *)view).text isEqual:TIOText(key)])return YES;for(UIView *v in view.subviews)if(Says(v,key))return YES;return NO;}
/* A pill's tone, by its symbol's color. */
static UIColor *Tone(UIView *view){if([view isKindOfClass:UIImageView.class])return [view.tintColor resolvedColorWithTraitCollection:UITraitCollection.currentTraitCollection];for(UIView *v in view.subviews){UIColor *c=Tone(v);if(c)return c;}return nil;}
/* The Battery page after a finished "Charge to full this time", off the charger: glasses up to 1.0.7.22.1 still report it (flag 2) next to WHY
   "no charger" on both sides. The page says they are not on a charger and offers a new full charge; one asked for there can be canceled. */
static void FinishedFullCharge(void){
 __block TBQCommand last={0};__block uint16_t flags=2,why=TBL_WHY_NO_SOURCE;__block __weak TIOBatteryLink *weak=nil;NSString *peer=@"glasses-full";
 TIOBatteryLink *link=[[TIOBatteryLink alloc]initWithPeer:^{return peer;} allowed:^BOOL{return YES;} caps:^uint32_t{return TD_CAPS_TMG20;} send:^BOOL(NSData *data){
  uint8_t raw[32],wire[74];TBQCommand q;CHECK(tba_uncarrier(data.bytes,data.length,raw,false)&&tbq_decode(raw,32,&q));last=q;
  TBAReply r={.request=(uint16_t)q.request,.result=TBA_R_OK,.chip=q.chip,.page=q.page};
  if(q.op==TBQ_OP_LIMIT){r.op=q.op;r.valid=TBL_VALID;r.words[TBL_W_TARGET]=80;r.words[TBL_W_FLAGS]=flags;r.words[TBL_W_WHY_LEFT]=r.words[TBL_W_WHY_RIGHT]=why;}
  else for(unsigned i=0;i<TBA_WORDS;i++)if(tba_regs[q.page][i]!=TBA_NONE){r.valid|=(uint8_t)(1u<<i);r.words[i]=0x4000;}
  tba_encode(raw,&r);tba_carrier(wire,raw,true);
  [weak consume:@{@"eventType":@"messageReceived",@"message":@{@"deviceId":peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}];return YES;}];weak=link;
 UITableViewController *page=(UITableViewController *)TIOBatteryPreviewController(@"limit");[page loadViewIfNeeded];page.view.frame=CGRectMake(0,0,390,800);[page setValue:link forKey:@"link"];
 UIView *(^pill)(void)=^{return Named(page.tableView.tableHeaderView,@"battery-status");};NSIndexPath *full=[NSIndexPath indexPathForRow:1 inSection:0];
 UITableViewCell *(^row)(void)=^{UITableViewCell *c=[page tableView:page.tableView cellForRowAtIndexPath:full];CHECK([c.accessibilityIdentifier isEqual:@"battery-limit-full"]);return c;};
 [page viewWillAppear:YES];CHECK(link.limitKnown&&Says(pill(),@"battery.limit.status.idle")&&Says(row(),@"battery.row.limitFull"));
 CHECK([Tone(pill()) isEqual:Tone(TIODesignStatusPill(TIODesignStatusNeutral,@"x"))]&&![Tone(pill()) isEqual:Tone(TIODesignStatusPill(TIODesignStatusOk,@"x"))]);
 [page tableView:page.tableView didSelectRowAtIndexPath:full];CHECK(last.op==TBQ_OP_LIMIT&&last.flags==TBL_F_FULL_SET&&Says(pill(),@"battery.limit.status.idle")&&Says(row(),@"battery.row.limitFullCancel"));
 [page tableView:page.tableView didSelectRowAtIndexPath:full];CHECK(last.flags==TBL_F_FULL_CLEAR&&Says(row(),@"battery.row.limitFull"));
 /* On the charger the full charge is in force. */
 why=TBL_WHY_FULL_ONCE;[page viewWillAppear:YES];CHECK(Says(pill(),@"battery.limit.status.full")&&Says(row(),@"battery.row.limitFullCancel"));
}
int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");
 FinishedFullCharge();
 /* The glasses are gone when the page appears: it asks them again and shows that none are connected. */
 for(NSArray *kind in @[@[@"ok",@3],@[@"readings-tmg18",@3],@[@"lab",@6]]){
  UITableViewController *page=Opened(TIOBatteryPreviewController(kind[0]),[kind[1] integerValue]);[page setValue:[TIOBatteryPreviewController(@"none") valueForKey:@"link"] forKey:@"link"];
  [page viewWillAppear:YES];CHECK(page.tableView.numberOfSections==0&&page.tableView.tableHeaderView);
 }
 UITableViewController *lock=Opened(TIOGlassesLockPreviewController(@"unlocked"),1);CHECK(!TIOGlassesLockPreviewSent().count);[lock viewWillAppear:YES];CHECK([TIOGlassesLockPreviewSent() isEqual:@[@"QUERY"]]&&lock.tableView.numberOfSections==1);
 lock=Opened(TIOGlassesLockPreviewController(@"unlocked"),1);[lock setValue:[TIOGlassesLockPreviewController(@"none") valueForKey:@"link"] forKey:@"link"];
 [lock viewWillAppear:YES];CHECK(lock.tableView.numberOfSections==0&&lock.tableView.tableHeaderView&&!TIOGlassesLockPreviewSent().count);

 /* The same on a page that is shown already: a new header makes the table ask for its first section again, before the reload. */
 lock=Opened(TIOGlassesLockPreviewController(@"unlocked"),1);[lock viewWillAppear:YES];[lock.tableView reloadData];[lock.view layoutIfNeeded];[lock setValue:[TIOGlassesLockPreviewController(@"none") valueForKey:@"link"] forKey:@"link"];
 ((void(*)(id,SEL))[lock methodForSelector:NSSelectorFromString(@"refresh")])(lock,NSSelectorFromString(@"refresh"));CHECK(lock.tableView.numberOfSections==0&&lock.tableView.tableHeaderView);

 NSDictionary *all=@{@"access":@(TIORemindersAccessFull),@"lists":@[@{@"id":@"1",@"title":@"Groceries",@"on":@YES}],@"mode":@(TIORemindersModeOn),@"link":@YES,@"counts":@{@"open":@1,@"done":@0,@"dropped":@0,@"untitled":@0,@"bytes":@10,@"messages":@1}};
 UITableViewController *reminders=(UITableViewController *)TIORemindersPreviewController(all);[reminders loadViewIfNeeded];reminders.view.frame=CGRectMake(0,0,390,800);NSInteger had=reminders.tableView.numberOfSections;
 ((void(*)(id,SEL,id))[reminders methodForSelector:NSSelectorFromString(@"show:")])(reminders,NSSelectorFromString(@"show:"),@{@"access":@(TIORemindersAccessDenied)});CHECK(had>reminders.tableView.numberOfSections);

 /* The page itself, opened before iOS gave access: the store stays closed until then, also when the RayNeo app asked for the access. */
 UIViewController *asks=TIORemindersController();[asks loadViewIfNeeded];[asks viewWillAppear:YES];CHECK(!Observes);
 Access=TIORemindersAccessFull;[NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];CHECK(Observes==1);

 Refuse=NO;UITableViewController *bench=(UITableViewController *)TIOGlassesTestBenchController();[bench loadViewIfNeeded];bench.view.frame=CGRectMake(0,0,390,800);had=bench.tableView.numberOfSections;Refuse=YES;
 ((void(*)(id,SEL))[bench methodForSelector:NSSelectorFromString(@"tick")])(bench,NSSelectorFromString(@"tick"));CHECK(had>bench.tableView.numberOfSections&&bench.tableView.numberOfSections>0);
 /* A start on the bench that still waits for the glasses is dropped when the bench goes; with the timer's feature off its bridge isn't made. */
 Cancels=0;[bench viewDidDisappear:NO];CHECK(Cancels==1);FocusOff=YES;Bridges=0;[bench viewDidDisappear:NO];CHECK(!Bridges&&Cancels==1);
 printf("sections-gone: PASS, %u checks\n",Checks);
}return 0;}
