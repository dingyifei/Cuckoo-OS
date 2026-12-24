// The Focus timer page (FocusUI.inc) with the real UIKit (Mac Catalyst), driven through its controls: a length chosen while the glasses' timer is
// selected is the phone timer's length too, unless the phone has a session of its own; and choosing it sends the glasses nothing.
#import <UIKit/UIKit.h>
#import "FocusBridge.h"
#import "ResearchUI.h"
#import "TIOLanguage.h"
#import "focus.h"
#include <stdio.h>
#include <stdlib.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#__VA_ARGS__);abort();} } while(0)
#include "FocusUI.inc"
static unsigned Commands;   // to the glasses, other than a query
// What the bridge says, and what the page asked of it last.
static struct {unsigned status;BOOL none,stale,busy,asking,starting;__unsafe_unretained NSString *startNote;} Says;
static unsigned Queries,Cancels,Op,Seconds;
static TFFocusBridge *Bridge;
@implementation TFFocusBridge
+ (instancetype)shared{if(!Bridge)Bridge=[self new];return Bridge;}
- (NSDictionary *)snapshot{return Says.none?nil:@{@"status":@(Says.status)};} - (NSString *)note{return @"note";} - (BOOL)busy{return Says.busy;} - (BOOL)ready{return !Says.none&&!Says.stale;} - (double)remaining{return 0;}
- (BOOL)starting{return Says.starting;} - (BOOL)asking{return Says.asking;} - (NSString *)startNote{return Says.startNote;} - (void)cancelStart{Cancels++;}
- (void)query{Queries++;} - (void)pump{} - (BOOL)consume:(NSDictionary *)e{return NO;}
- (void)perform:(unsigned)op seconds:(unsigned)s phase:(unsigned)p{Commands++;Op=op;Seconds=s;}
@end
UIColor *TIOInk(void){return UIColor.blackColor;} UIColor *TIOPaper(void){return UIColor.whiteColor;} UIColor *TIOAccent(void){return UIColor.blueColor;}
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){confirmed();}
void TIOChoose(UIViewController *from,NSString *title,NSString *message,NSArray<NSString *> *options,NSInteger selected,NSIndexSet *destructive,void(^chosen)(NSInteger)){}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){}
static NSUserDefaults *Prefs;static TIOFocus *Page;
// The page on a store with this length and phone timer.
static void Fresh(int minutes,double end,double remaining){
 for(NSString *k in Prefs.dictionaryRepresentation)[Prefs removeObjectForKey:k];
 [Prefs setInteger:minutes forKey:@"minutes"];[Prefs setDouble:end forKey:@"end"];[Prefs setDouble:remaining forKey:@"remaining"];
 Page=[TIOFocus new];Page.prefs=Prefs;[Page loadViewIfNeeded];
}
static void Target(BOOL glasses){Page.target.selectedSegmentIndex=glasses;[Page changeTarget];}
static void Tap(int minutes){NSUInteger i=[Page.durations indexOfObject:@(minutes)];CHECK(i!=NSNotFound);Page.duration.selectedSegmentIndex=i;[Page changeDuration];}
static BOOL Clock(NSString *text,BOOL reset){return [Page.clockLabel.text isEqual:text]&&Page.resetButton.hidden==!reset;}
static double Left(void){return [Prefs doubleForKey:@"end"]-NSDate.date.timeIntervalSince1970;}
static BOOL Button(NSString *key,BOOL enabled){[Page refresh];return [Page.toggle.configuration.title isEqual:TIOText(key)]&&Page.toggle.enabled==enabled;}
// The glasses' timer: the big button.
static void Glasses(void){
 Fresh(25,0,1500);Target(YES);
 // It says Start with a fresh status, an old one and none, and one tap asks for a start.
 for(int i=0;i<5;i++){
  memset(&Says,0,sizeof Says);Says.status=(unsigned[]){TF_IDLE,TF_IDLE,TF_DONE,TF_STOPPED,TF_IDLE}[i];Says.stale=i>0;Says.none=i==4;
  CHECK(Button(@"开始专注",YES));Commands=Queries=0;[Page toggleTimer];CHECK(Commands==1&&!Queries&&Op==TF_START&&Seconds==25*60);
 }
 // While the page's own question is out it can be tapped; while a start waits it can't.
 memset(&Says,0,sizeof Says);Says.none=Says.busy=Says.asking=YES;CHECK(Button(@"开始专注",YES)&&[Page.status.text isEqual:TIOText(@"focus.glasses.unknown")]);
 Says.starting=YES;CHECK(Button(@"开始专注",NO)&&[Page.status.text isEqual:TIOText(@"focus.start.asking")]);
 // Another command out: no tap. Why a start did not happen stands under the title, once.
 memset(&Says,0,sizeof Says);Says.busy=YES;CHECK(Button(@"开始专注",NO));
 memset(&Says,0,sizeof Says);Says.none=YES;Says.startNote=TIOText(@"focus.start.noAnswer");CHECK(Button(@"开始专注",YES)&&[Page.status.text isEqual:Says.startNote]&&![Page.eyeNote.text containsString:@"note"]&&![Page.eyeNote.text hasPrefix:@"\n"]);
 // Without such a reason the title says what the glasses' timer does, with the bridge's note below.
 for(int i=0;i<4;i++){memset(&Says,0,sizeof Says);Says.status=(unsigned[]){TF_RUNNING,TF_PAUSED,TF_DONE,TF_STOPPED}[i];[Page refresh];CHECK([Page.status.text isEqual:TIOText(@[@"专注中",/*i18n:ui*/@"已暂停",@"这一轮完成了",@"准备开始"][i])]&&[Page.eyeNote.text hasPrefix:@"note"]);}
 // A round on the glasses: Pause and Continue with a fresh status; an old one is only asked for again, never a start.
 for(int paused=0;paused<2;paused++){
  memset(&Says,0,sizeof Says);Says.status=paused?TF_PAUSED:TF_RUNNING;CHECK(Button(paused?@"继续":@"暂停",YES));Commands=Queries=0;[Page toggleTimer];CHECK(Commands==1&&Op==(paused?TF_RESUME:TF_PAUSE)&&!Seconds);
  Says.stale=YES;CHECK(Button(@"连接并刷新状态",YES));Commands=Queries=0;[Page toggleTimer];CHECK(!Commands&&Queries==1);
  Says.busy=Says.asking=YES;CHECK(Button(@"连接并刷新状态",NO));
 }
 // Anything else on the page drops a start that waits.
 memset(&Says,0,sizeof Says);Says.busy=Says.asking=Says.starting=YES;void(^others[])(void)={^{Target(YES);},^{Tap(45);},^{[Page useMinutes:40];},^{[Page peek];},^{[Page more];},^{[Page viewDidDisappear:NO];}};
 for(unsigned i=0;i<sizeof others/sizeof *others;i++){Cancels=0;others[i]();CHECK(Cancels>=1);}
 memset(&Says,0,sizeof Says);Commands=0;
}
int main(void){@autoreleasepool{
 NSString *suite=[@"org.turboio.test.focus-" stringByAppendingString:NSUUID.UUID.UUIDString];Prefs=[[NSUserDefaults alloc]initWithSuiteName:suite];
 // No session: the length goes along, from the choice and from the form, and Start runs it.
 Fresh(25,0,1500);Target(YES);Tap(45);CHECK(Clock(@"45:00",NO));Target(NO);CHECK(Clock(@"45:00",NO));[Page toggleTimer];CHECK(Left()>44*60&&Left()<=45*60);
 Fresh(25,0,1500);Target(YES);[Page useMinutes:40];CHECK(Page.durations[Page.duration.selectedSegmentIndex].intValue==40);Target(NO);CHECK(Clock(@"40:00",NO));
 // A round that is over: the same.
 Fresh(25,0,0);Target(YES);Tap(15);Target(NO);CHECK(Clock(@"15:00",NO));
 // A paused and a running phone session keep their time; the new length is for the next one.
 Fresh(25,0,600);Target(YES);Tap(45);Target(NO);CHECK(Clock(@"10:00",YES));[Page reset];CHECK(Clock(@"45:00",NO));
 Fresh(25,NSDate.date.timeIntervalSince1970+600,1500);Target(YES);Tap(45);Target(NO);CHECK(Left()>590&&Left()<=600&&!Page.resetButton.hidden);
 // The phone timer alone, as before.
 Fresh(25,0,1500);Tap(45);CHECK(Clock(@"45:00",NO));Fresh(25,0,600);Tap(45);CHECK(Clock(@"10:00",YES));
 CHECK(!Commands);
 Glasses();
 [Prefs removePersistentDomainForName:suite];puts("PASS focus timer page: a length chosen for the glasses is the phone's too, a phone session keeps its time; one tap starts the glasses' timer");
}return 0;}
