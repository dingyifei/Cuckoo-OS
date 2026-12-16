// The tiles of the Menu and wheel page and of its Tile order page (MenuLayoutUI.m) with the real UIKit (Mac Catalyst), the real link and
// codecs; only the glasses are simulated. What it pins: Tuner is listed, counted and drawn only for glasses that answer in version 4; its
// switch, a move and Restore are stored in that version; before an answer, and on every older version, the page lists six tiles.
#include "../MenuLayoutUI.m"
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
static TIOGlassesSystem System=TIOGlassesSystemUnknown;
TIOGlassesSystem TIOGlassesSystemNow(void){return System;} NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem s){(void)s;return key;}
void TIOAttachInfo(UIViewController *vc,NSString *t,NSString *b){(void)vc;(void)t;(void)b;}
void TIOConfirm(UIViewController *h,NSString *t,NSString *m,NSString *a,BOOL d,void(^go)(void)){(void)h;(void)t;(void)m;(void)a;(void)d;go();}   // the person says yes
void TIOStyleResearchTable(UITableViewController *c){(void)c;} void TIOStyleResearchCell(UITableViewCell *c){(void)c;}
UINavigationController *TIOCreateTurboHub(UIViewController *root){return [[UINavigationController alloc]initWithRootViewController:root];}

static NSIndexPath *At(NSInteger row,NSInteger section){return [NSIndexPath indexPathForRow:row inSection:section];}
static UITableViewCell *Cell(TIOTileEditor *page,NSInteger row){return [page tableView:page.tableView cellForRowAtIndexPath:At(row,1)];}
static NSArray<NSString *> *Names(TIOTileEditor *page){
 NSMutableArray *all=[NSMutableArray new];NSInteger n=[page tableView:page.tableView numberOfRowsInSection:1];
 for(NSInteger i=0;i<n;i++){
  UITableViewCell *c=Cell(page,i);[all addObject:c.textLabel.text?:@""];
  CHECK((c.accessoryView==nil)==(i==(NSInteger)[all indexOfObject:@"Camera"]));   // every tile but Camera has a switch
 }
 return all;
}
static void Switch(TIOTileEditor *page,NSString *name){
 NSUInteger row=[Names(page) indexOfObject:name];CHECK(row!=NSNotFound);UISwitch *s=(UISwitch *)Cell(page,(NSInteger)row).accessoryView;
 CHECK(s.enabled);s.on=!s.on;[page visibility:s];
}
static TIOTileEditor *Open(TIOTileLayoutLink *link){TIOTileEditor *page=[[TIOTileEditor alloc]initWithStyle:UITableViewStyleInsetGrouped];page.link=link;[page loadViewIfNeeded];[page viewWillAppear:NO];return page;}
/* The Menu and wheel page over the same glasses: the number in its tile row, and the picture ids. */
static TIOMenuLayoutUI *Menu(TIOTileLayoutLink *link){
 TIOMenuLayoutUI *c=[[TIOMenuLayoutUI alloc]initWithStyle:UITableViewStyleInsetGrouped];c.tileLink=link;c.system=^TIOGlassesSystem{return System;};
 c.link=[[TIOMenuLayoutLink alloc]initWithPeer:^{return @"g";} allowed:^BOOL{return NO;} clock:^{return 1.0;} caps:^uint32_t{return 0;} send:^BOOL(NSData *d){(void)d;return NO;}];
 [c loadViewIfNeeded];[c viewWillAppear:NO];[c viewDidAppear:NO];return c;
}

int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");
 const TIOTileGlasses *const glasses[]={&TIOTileGlassesV1,&TIOTileGlassesV2,&TIOTileGlassesV3,&TIOTileGlassesV4};
 NSArray *old=@[@"Camera",@"My Apps",@"Pomodoro",@"Music",@"Navigation",@"Display Test"],*now=@[@"Camera",@"My Apps",@"Pomodoro",@"Music",@"Cuckoo Nav",@"Cuckoo Display"];
 NSArray *tuner=@[@"Camera",@"My Apps",@"Tuner",@"Pomodoro",@"Music",@"Cuckoo Nav",@"Cuckoo Display"];
 for(unsigned version=1;version<=4;version++){
  System=version<3?TIOGlassesSystemOld:TIOGlassesSystem10722;
  NSArray *want=version<3?old:version==3?now:tuner;
  // The order on the glasses is the built-in one turned round, nothing hidden.
  TIOTileLayoutLink *link=PreviewTileLink(glasses[version-1],0,NO);TIOTileEditor *page=Open(link);
  CHECK(link.model==version&&[Names(page) isEqual:want]);
  // Hide My Apps, move the third tile to the top, save: the glasses have it, and a page opened again shows it.
  Switch(page,@"My Apps");
  if(version==4)Switch(page,@"Tuner");
  [page tableView:page.tableView moveRowAtIndexPath:At(2,1) toIndexPath:At(0,1)];
  [page tableView:page.tableView didSelectRowAtIndexPath:At(0,2)];
  CHECK([link.note isEqual:TIOText(@"tmg4.tiles.saved")]&&link.hidden==(version==4?0x30u:0x10u));
  [page viewWillDisappear:NO];CHECK(link.model==0);page=Open(link);
  NSMutableArray *moved=[want mutableCopy];[moved removeObjectAtIndex:2];[moved insertObject:want[2] atIndex:0];
  CHECK([Names(page) isEqual:moved]&&link.hidden==(version==4?0x30u:0x10u));
  [page viewWillDisappear:NO];
  // The Menu and wheel page: how many are shown, and the picture.
  TIOMenuLayoutUI *menu=Menu(link);CHECK(menu.tilesAnswered&&[[menu tilesShown] isEqual:@"5 shown"]);
  CHECK(![menu.lens.visible containsObject:@(TIOMenuLensTuner)]);[menu viewWillDisappear:NO];
  // Restore: the built-in order of this version, everything shown, stored.
  page=Open(link);[page tableView:page.tableView didSelectRowAtIndexPath:At(2,2)];
  CHECK([link.note isEqual:TIOText(@"tmg4.tiles.saved")]&&link.hidden==0&&[Names(page) isEqual:want.reverseObjectEnumerator.allObjects]);
  [page viewWillDisappear:NO];
  menu=Menu(link);CHECK([[menu tilesShown] isEqual:version==4?@"7 shown":@"6 shown"]&&[menu.lens.visible containsObject:@(TIOMenuLensTuner)]==(version==4));
  [menu viewWillDisappear:NO];
 }
 // Glasses with 1.0.7.22 that say nothing: six tiles, no switch works, and no Tuner, on the page and in the picture.
 TIOTileLayoutLink *silent=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"g";} allowed:^BOOL{return YES;} clock:^{return 1.0;} send:^BOOL(NSData *d){(void)d;return YES;}];
 TIOTileEditor *page=Open(silent);CHECK(silent.busy&&[Names(page) isEqual:now.reverseObjectEnumerator.allObjects]&&!((UISwitch *)Cell(page,0).accessoryView).enabled);
 CHECK(!Cell(page,6).accessoryView&&!Cell(page,6).textLabel.text.length);   // a seventh row the table still has from before the glasses were lost
 [page viewWillDisappear:NO];
 // The glasses lose the tuner while the page has an unsaved edit: the edit keeps its seven names until they are read again.
 __block TIOTileLayoutLink *four=PreviewTileLink(&TIOTileGlassesV4,0,NO);page=Open(four);Switch(page,@"Tuner");
 page.readSucceeded=NO;[four cancel];CHECK(four.model==0&&[Names(page) isEqual:tuner]);
 page.link=PreviewTileLink(&TIOTileGlassesV3,0,NO);[page read];CHECK([Names(page) isEqual:now]&&!page.edited);
 [page viewWillDisappear:NO];
 printf("PASS: Tile order and the menu picture: Tuner only with version 4, stored and read back in versions 1 to 4 (%u checks)\n",Checks);
}return 0;}
