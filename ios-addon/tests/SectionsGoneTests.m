// Pages that lose sections with the real UIKit (Mac Catalyst): Battery, All readings, Battery lab, Glasses lock, Reminders and the test bench,
// while they open or are shown and the glasses disconnect, access to the reminders is taken away, or the glasses' version becomes known.
// UIKit counts a page's sections early and asks for them later, also when a header is set, so the old ones must be there until the reload.
// Reminders also: it opens the store of the reminders only with access to them. Flash copy has the same check in its own test. Glasses lock also: a page that opens sends one QUERY, and nothing without glasses.
#import <UIKit/UIKit.h>
#import "BatteryInfoUI.h"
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
BOOL TIOFeatureOn(TIOFeature feature){(void)feature;return YES;}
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
@implementation TFFocusBridge
+ (instancetype)shared{return nil;}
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
int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");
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
 printf("sections-gone: PASS, %u checks\n",Checks);
}return 0;}
