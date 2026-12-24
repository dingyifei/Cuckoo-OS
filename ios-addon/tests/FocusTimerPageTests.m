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
static TFFocusBridge *Bridge;
@implementation TFFocusBridge
+ (instancetype)shared{if(!Bridge)Bridge=[self new];return Bridge;}
- (NSDictionary *)snapshot{return @{@"status":@(TF_IDLE)};} - (NSString *)note{return @"";} - (BOOL)busy{return NO;} - (BOOL)ready{return YES;} - (double)remaining{return 0;}
- (void)query{} - (void)pump{} - (BOOL)consume:(NSDictionary *)e{return NO;}
- (void)perform:(unsigned)op seconds:(unsigned)s phase:(unsigned)p{Commands++;}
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
 [Prefs removePersistentDomainForName:suite];puts("PASS focus timer page: a length chosen for the glasses is the phone's too, a phone session keeps its time");
}return 0;}
