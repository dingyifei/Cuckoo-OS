// The Lyrics lead row on the Music page (MusicUI.m, real UIKit on Mac Catalyst), with the kit's rows replaced by recorders: one kept
// cell below the lyrics switch, a stepper from 0 to 3000 ms in steps of 250 that shows "Off" or the seconds, no new stepper under a
// finger, the settled value goes to the player, and the row is greyed while lyrics are off, also when a song came or went since the
// page last counted its rows. That the stepper waits for the last tap and keeps a waiting one through a reload is TIOKit's (its
// own tests).
#import <UIKit/UIKit.h>
#import "MusicPlayer.h"
#import "MusicControlsRow.h"
#import "MediaSwitch.h"
#import "TIOLanguage.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import <objc/runtime.h>
#include <dlfcn.h>
#include <stdio.h>
static unsigned Checks,Failed;
#define CHECK(x) do { Checks++; if(!(x)){Failed++;fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);} } while(0)

NSString *TIOText(NSString *key){return [key isEqual:@"music.lyrics.lead.value"]?@"%@ seconds":key;}
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
BOOL TIOMediaSupported(void){return YES;}
NSString *TIOMediaUnsupportedReason(void){return nil;}
NSDictionary *TIOMediaSwitchStatus(void){return @{};}
void TIOMediaRefresh(void){}
void TIOMediaPageVisible(BOOL visible){}
NSNotificationName const TMPlayerControlDidChangeNotification=@"TMPlayerControlDidChange";
static unsigned Refreshes;static BOOL Song,SongGoes;   // SongGoes: the next refreshNow drops the song
@implementation TMPlayer
+ (instancetype)shared{static TMPlayer *p;static dispatch_once_t once;dispatch_once(&once,^{p=[TMPlayer new];});return p;}
- (void)refreshNow{Refreshes++;if(SongGoes)Song=SongGoes=NO;}
- (BOOL)glassesSource{return Song;}
- (BOOL)controlEnabled:(NSInteger)which{return NO;}
- (void)play:(BOOL)value{}
- (void)step:(NSInteger)delta{}
- (void)pressControl:(NSInteger)which{}
- (void)showOnGlasses{}
- (void)hideGlasses{}
- (BOOL)benchShowTitle:(NSString *)title artist:(NSString *)artist playing:(BOOL)playing positionMs:(uint32_t)position durationMs:(uint32_t)duration lyrics:(NSArray *)lyrics{return NO;}
- (void)benchStop{}
@end
@implementation TMMusicControlsRow
- (instancetype)initWithLabels:(NSArray<NSString *> *)labels{return [super initWithFrame:CGRectZero];}
- (void)showPlaying:(BOOL)playing playingValue:(NSString *)playingValue pausedValue:(NSString *)pausedValue enabled:(BOOL(^)(NSInteger))enabled{}
@end
UIColor *TIODesignColor(TIODesignColorToken token){return UIColor.labelColor;}
void TIODesignStyleRow(UITableViewCell *cell){}
void TIODesignStyleTable(UITableViewController *controller){}
@implementation TIOKitChoice
@end
@implementation TIOKitChoiceModel
@end
@implementation TIOKitChoiceController
@end
void TIOKitValueRow(UITableViewCell *cell,NSString *title,NSString *value){}

// ---- The two kinds of row the setting can be, recorded -------------------------------------------------------------------------
@interface TouchedStepper:UIStepper
@property(nonatomic) BOOL touched;
@end
@implementation TouchedStepper
- (BOOL)isTracking{return self.touched;}
@end
static unsigned Steppers,Greyed;static UITableViewCell *RowCell;static NSString *RowTitle,*RowReason;static TouchedStepper *Row;
static NSString *(^Format)(double);static void(^Settled)(double);
UIStepper *TIOKitStepperRow(UITableViewCell *cell,NSString *title,double value,double minimum,double maximum,double step,NSString *(^format)(double),void(^settled)(double)){
 Steppers++;RowCell=cell;RowTitle=title;Format=format;Settled=settled;Row=[TouchedStepper new];Row.minimumValue=minimum;Row.maximumValue=maximum;Row.stepValue=step;Row.value=value;return Row;
}
void TIOKitUnavailableRow(UITableViewCell *cell,NSString *title,NSString *reason){Greyed++;RowCell=cell;RowTitle=title;RowReason=reason;}

// The user flips the switch. A process with no running UIApplication routes no control events, so its targets are called directly.
static void Flip(UISwitch *toggle,BOOL on){
 toggle.on=on;
 for(id target in toggle.allTargets)for(NSString *action in [toggle actionsForTarget:target forControlEvent:UIControlEventValueChanged]){
  SEL sel=NSSelectorFromString(action);((void(*)(id,SEL,id))[target methodForSelector:sel])(target,sel,toggle);}
}

// The page's table as on screen. A window needs a running UIApplication, so the page's own code (this binary) is told that the table
// is in one, and UIKit, which asks too, gets the truth.
static unsigned Measured;
@interface ShownTable:UITableView
@end
@implementation ShownTable
- (UIWindow *)window{
 Dl_info from,here;BOOL page=dladdr(__builtin_return_address(0),&from)&&dladdr(&Measured,&here)&&from.dli_fbase==here.dli_fbase;
 return page?(UIWindow *)self:super.window;
}
- (void)performBatchUpdates:(void(NS_NOESCAPE ^)(void))updates completion:(void(^)(BOOL))completion{Measured++;[super performBatchUpdates:updates completion:completion];}
@end

int main(void){@autoreleasepool{
 NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;NSString *lyricsKey=@"TurboSpotifyLyricsV1";
 [defaults setBool:YES forKey:lyricsKey];TMPlayer.shared.lyricsLead=750;
 UITableViewController *page=(UITableViewController *)TMMusicController();UITableView *table=page.tableView;(void)page.view;
 UITableViewCell *(^cell)(NSInteger)=^(NSInteger row){return [page tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:1]];};

 // The last row of the Glasses section, right below the lyrics switch; the footer is still the one sentence about lrclib.
 CHECK([page tableView:table numberOfRowsInSection:1]==4&&[[page tableView:table titleForFooterInSection:1] isEqual:@"music.lyrics.footer"]);
 UISwitch *lyrics=(UISwitch *)cell(2).accessoryView;CHECK([lyrics isKindOfClass:UISwitch.class]&&[lyrics.accessibilityLabel isEqual:@"music.lyrics.toggle"]);
 UITableViewCell *kept=cell(3);
 CHECK(kept==RowCell&&Steppers==1&&!Greyed&&[RowTitle isEqual:@"music.lyrics.lead"]&&[kept.accessibilityIdentifier isEqual:@"music-lyrics-lead"]);
 CHECK(Row.minimumValue==0&&Row.maximumValue==3000&&Row.stepValue==250&&Row.value==750);
 NSArray *shown=@[@0,@"kit.off",@250,@"0.25 seconds",@500,@"0.5 seconds",@1000,@"1 seconds",@2750,@"2.75 seconds",@3000,@"3 seconds"];
 for(NSUInteger i=0;i<shown.count;i+=2)CHECK(Format&&[Format([shown[i] doubleValue]) isEqual:shown[i+1]]);

 // A reload (one per media notification) keeps the cell, and leaves the stepper alone while a finger is on it.
 CHECK(cell(3)==kept&&Steppers==2);
 TouchedStepper *held=Row;held.touched=YES;CHECK(cell(3)==kept&&Steppers==2&&Row==held);
 held.touched=NO;CHECK(cell(3)==kept&&Steppers==3);

 // The settled value goes to the player, also when the page is gone by then.
 if(Settled)Settled(1250);CHECK(TMPlayer.shared.lyricsLead==1250);CHECK(cell(3)==kept&&Row.value==1250);

 // Lyrics off: the same row at once, greyed, with the reason in the value's place. On again: the stepper is back.
 unsigned steppers=Steppers,refreshes=Refreshes;Flip(lyrics,NO);
 CHECK(Refreshes==refreshes+1&&Greyed==1&&RowCell==kept&&[RowTitle isEqual:@"music.lyrics.lead"]&&[RowReason isEqual:@"music.lyrics.off"]);
 CHECK(cell(3)==kept&&Greyed==2&&Steppers==steppers);
 Flip(lyrics,YES);CHECK(Refreshes==refreshes+2&&Greyed==2&&Steppers==steppers+1&&RowCell==kept&&Row.value==1250);

 // The same flip while the table's rows are behind the player's: the player took a song and posted nothing (the page finds it at its
 // next tick), or the song goes inside refreshNow. The page has to count again before it lets the table measure; UIKit throws if not.
 for(int goes=0;goes<2;goes++){
  [defaults setBool:YES forKey:lyricsKey];Song=goes;
  UITableViewController *open=(UITableViewController *)TMMusicController();UITableView *rows=open.tableView;
  object_setClass(rows,ShownTable.class);rows.frame=CGRectMake(0,0,402,874);[open viewWillAppear:NO];[rows layoutIfNeeded];
  UISwitch *toggle=(UISwitch *)[rows cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:1]].accessoryView;
  if(goes)SongGoes=YES;else Song=YES;
  CHECK([rows numberOfRowsInSection:0]==(goes?2:1)&&[toggle isKindOfClass:UISwitch.class]);
  Measured=0;unsigned greyed=Greyed;NSException *thrown=nil;@try{Flip(toggle,NO);}@catch(NSException *e){thrown=e;fprintf(stderr,"%s\n",e.reason.UTF8String);}
  CHECK(!thrown&&Measured==1);CHECK(Song==!goes&&[rows numberOfRowsInSection:0]==(goes?1:2)&&Greyed>greyed);
  [open viewWillDisappear:NO];
 }

 [defaults removeObjectForKey:lyricsKey];
 if(Failed){fprintf(stderr,"music-lead-row: %u of %u checks failed\n",Failed,Checks);return 1;}
 printf("music-lead-row: PASS (%u checks)\n",Checks);
}return 0;}
