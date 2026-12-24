// The Music page (MusicUI.m) with the real UIKit (Mac Catalyst), driven through its table data source, with the player and the
// media runtime replaced by the stubs below. What it pins, by behaviour:
// - Now playing is always the first section, and a page without a glasses song shows the status row alone with the why-line for
//   glasses that cannot show music from other apps (not connected, the firmware line, checking); under a glasses song there is none.
// - The controls row is built once: the controls cell shows the same TMMusicControlsRow object on every cellForRow, so no button is
//   replaced under a finger or VoiceOver's focus (music-controls-row pins that the row keeps its buttons on an update).
#import <UIKit/UIKit.h>
#import "MusicPlayer.h"
#import "MusicControlsRow.h"
#import "MediaSwitch.h"
#import "TIOLanguage.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- The media runtime as the page reads it -------------------------------------------------------------------------------
static BOOL Supported;static NSString *Reason;
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
BOOL TIOMediaSupported(void){return Supported;}
NSString *TIOMediaUnsupportedReason(void){return Supported?nil:Reason;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"known":@YES,@"on":@YES,@"live":@3,@"notUpdating":@NO};}
void TIOMediaRefresh(void){}
void TIOMediaPageVisible(BOOL visible){(void)visible;}

// ---- The player as the page reads it ----------------------------------------------------------------------------------------
NSNotificationName const TMPlayerControlDidChangeNotification=@"TMPlayerControlDidChange";
static BOOL GlassesSong,GlassesControls;
@implementation TMPlayer
@synthesize mode,glasses,panelVisible,covers;
+ (instancetype)shared{static TMPlayer *p;static dispatch_once_t once;dispatch_once(&once,^{p=[TMPlayer new];});return p;}
- (NSDictionary *)song{return GlassesSong?@{@"name":@"Morning Signal",@"artist":@"Example Artist"}:nil;}
- (NSArray *)lyrics{return nil;}
- (UIImage *)cover{return nil;}
- (BOOL)playing{return YES;}
- (double)position{return 64;}
- (double)duration{return 201;}
- (NSString *)status{return GlassesSong?@"Playing":@"Nothing playing";}
- (NSString *)bridgeStatus{return @"Not synced yet";}
- (BOOL)glassesSource{return GlassesSong;}
- (BOOL)glassesControls{return GlassesSong&&GlassesControls;}
- (BOOL)controlEnabled:(NSInteger)which{(void)which;return YES;}
- (BOOL)shownPlaying{return YES;}
- (void)play:(BOOL)value{(void)value;}
- (void)step:(NSInteger)delta{(void)delta;}
- (void)pressControl:(NSInteger)which{(void)which;}
- (void)showOnGlasses{}
- (void)hideGlasses{}
- (void)refreshNow{}
- (BOOL)benchActive{return NO;}
- (BOOL)benchShowTitle:(NSString *)title artist:(NSString *)artist playing:(BOOL)playing positionMs:(uint32_t)position durationMs:(uint32_t)duration lyrics:(NSArray *)lyrics{return NO;}
- (void)benchStop{}
@end

@interface NSObject (MusicPage)
- (UIViewController *)timeoutChoice;
@end
static TMMusicControlsRow *RowIn(UITableViewCell *cell){
 for(UIView *v in cell.contentView.subviews)if([v isKindOfClass:TMMusicControlsRow.class])return (TMMusicControlsRow *)v;
 return nil;
}

int main(void){@autoreleasepool{
 UITableViewController *page=(UITableViewController *)TMMusicController();
 UITableView *table=page.tableView;(void)page.view;
 NSIndexPath *(^at)(NSInteger,NSInteger)=^(NSInteger row,NSInteger section){return [NSIndexPath indexPathForRow:row inSection:section];};

 // 1. No glasses song, glasses that cannot show music from other apps: Now playing first, its status row alone, with why.
 GlassesSong=NO;Supported=NO;
 NSDictionary *why=@{@"notConnected":TIOText(@"kit.unavailable.notConnected"),@"firmware":TIOText(@"music.anyApp.refused"),@"checking":TIOText(@"music.anyApp.checking")};
 for(NSString *reason in @[@"notConnected",@"firmware",@"checking"]){
  Reason=reason;
  CHECK([page numberOfSectionsInTableView:table]>=3);
  CHECK([[page tableView:table titleForHeaderInSection:0] isEqual:TIOText(@"music.nowPlaying")]);
  CHECK([page tableView:table numberOfRowsInSection:0]==1);
  NSString *text=[page tableView:table cellForRowAtIndexPath:at(0,0)].textLabel.text;
  CHECK([text hasPrefix:@"Nothing playing · Not synced yet"]);
  CHECK([text hasSuffix:[@"\n" stringByAppendingString:why[reason]]]);
  printf("no glasses song, %s: \"%s\"\n",reason.UTF8String,[text stringByReplacingOccurrencesOfString:@"\n" withString:@" / "].UTF8String);
 }
 // A glasses song: no why-line under it (a song needs the glasses' feed).
 GlassesSong=YES;Reason=@"notConnected";
 CHECK([page tableView:table numberOfRowsInSection:0]==2);
 NSString *status=[page tableView:table cellForRowAtIndexPath:at(1,0)].textLabel.text;
 CHECK([status isEqual:@"Playing · Not synced yet"]);

 // 2. The controls row (a glasses song, op 3 answered): built once, the same object in the controls cell on every cellForRow.
 Supported=YES;GlassesControls=YES;
 CHECK([page tableView:table numberOfRowsInSection:0]==3);
 TMMusicControlsRow *first=RowIn([page tableView:table cellForRowAtIndexPath:at(1,0)]);
 CHECK(first!=nil&&first.buttons.count==3);
 for(int i=0;i<5;i++){
  UITableViewCell *cell=[page tableView:table cellForRowAtIndexPath:at(1,0)];
  CHECK(RowIn(cell)==first);
 }
 printf("controls row: one TMMusicControlsRow across 6 cellForRow calls\n");
 // 3. Screen timeout's list says under Never that the page goes dark when nothing plays, in both languages; the other two mean what they say.
 UITableViewController *choice=(UITableViewController *)[(id)page timeoutChoice];(void)choice.view;
 UITableViewCell *(^option)(NSInteger)=^(NSInteger row){return [choice tableView:choice.tableView cellForRowAtIndexPath:at(row,0)];};
 CHECK([option(0).textLabel.text isEqual:@"Never"]&&[option(0).detailTextLabel.text isEqual:@"Dark after 1 min with nothing playing"]&&[option(0).accessibilityValue isEqual:option(0).detailTextLabel.text]);
 CHECK(!option(1).detailTextLabel.text.length&&!option(2).detailTextLabel.text.length);
 CHECK([TIOTextForLanguage(@"music.timeout.always.detail",TIOLangChinese) isEqual:@"没有播放时，1 分钟后息屏"]);
 printf("music-panel: PASS (%u checks)\n",Checks);
}return 0;}
