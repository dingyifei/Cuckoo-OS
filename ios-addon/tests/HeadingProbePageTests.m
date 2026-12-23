// Developer > Heading test with the real UIKit (Mac Catalyst): the page (HeadingProbeUI.m), its model (HeadingProbe.m) and its sender
// (HeadingProbeSend.m) wired as in the app, with stand-ins for RayNeo's connection, the glasses and the navigation service. What it
// pins: opening the page sends nothing; Start is greyed with the reason without glasses, during a trip, the map without a route, a
// flash copy and a firmware update; a tap sends one START on business 0x58 under the feature's name; the answers, the phone's
// compass and the difference are shown; a refused START, a START without a value after it and values that stop each have their line; values without a direction have their reason, the
// turn and what the glasses say about their calibration, without a reload for each new degree; the phone's screen stays on exactly while a test runs; Mark and Copy; leaving the page and the background each send the STOP, a sheet over the page
// does not; and the sender takes nothing but the two commands, for nobody but the glasses connected now.
#import <UIKit/UIKit.h>
#import "HeadingProbe.h"
#import "HeadingProbeUI.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDumpUI.h"
#import "NavigationService.h"
#import "TIOConfirm.h"
#import "TIOLanguage.h"
#import "TIOScreenHold.h"
#import <objc/runtime.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)
// ---- What the page links to
NSNotificationName const TIOProtocolLinkDidChangeNotification=@"link",TIOProtocolDeviceDidChangeNotification=@"device";
static TIOProtocolLink Link=TIOProtocolLinkUp;static NSString *Device;static NSDictionary *Stage;static BOOL Copying;static NSMutableArray<NSData *> *Sent;
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
NSString *TIOProtocolDevice(void){return Device;}
BOOL TIOProtocolSendBusiness(TIOFeature feature,NSInteger business,NSData *payload){CHECK(feature==TIOFeature_headingProbe&&business==0x58);[Sent addObject:payload];return YES;}
NSDictionary *TIOOTAFlashStatus(void){return Stage;}
BOOL TIOFlashDumpRunning(void){return Copying;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;CHECK(title.length&&body.length&&![body hasPrefix:@"headingProbe."]);}
static BOOL Trip,Map;static void (^Watcher)(double,double);
@implementation TIONavigationService
+ (instancetype)shared{static id s;static dispatch_once_t once;dispatch_once(&once,^{s=((id(*)(id,SEL))class_createInstance)(self,0);});return s;}
+ (instancetype)existing{return self.shared;}
- (instancetype)initWithSeams:(TIONavigationSeams *)seams{(void)seams;return nil;}
- (BOOL)navigating{return Trip;}
- (BOOL)nearby{return Map;}
- (void)watchCompass:(void(^)(double,double))watcher{Watcher=[watcher copy];}
@end
// The clipboard is the Mac's own, so a stand-in takes what the page copies.
static NSString *Copied;
@interface Clipboard:NSObject @end
@implementation Clipboard
- (void)setString:(NSString *)text{Copied=[text copy];}
@end
// ---- The page as the table sees it
static UITableViewController *Page;
static NSIndexPath *Find(NSString *row){
 for(NSInteger s=0;s<[Page numberOfSectionsInTableView:Page.tableView];s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++){
  NSIndexPath *p=[NSIndexPath indexPathForRow:r inSection:s];if([[Page tableView:Page.tableView cellForRowAtIndexPath:p].accessibilityIdentifier isEqual:[@"heading-probe-" stringByAppendingString:row]])return p;}
 return nil;
}
static void Words(UIView *v,NSMutableArray *to){if([v isKindOfClass:UILabel.class]&&((UILabel *)v).text.length)[to addObject:((UILabel *)v).text];for(UIView *w in v.subviews)Words(w,to);}
static NSString *Shown(NSString *row){NSIndexPath *p=Find(row);CHECK(p);UITableViewCell *c=[Page tableView:Page.tableView cellForRowAtIndexPath:p];NSMutableArray *all=[NSMutableArray new];Words(c,all);if(c.accessibilityValue)[all addObject:c.accessibilityValue];return [all componentsJoinedByString:@"|"];}
static BOOL Says(NSString *row,NSString *key){return [Shown(row) containsString:TIOText(key)];}
static void Tap(NSString *row){NSIndexPath *p=Find(row);CHECK(p);[Page tableView:Page.tableView didSelectRowAtIndexPath:p];}
static void Open(void){Page=(UITableViewController *)TIOHeadingProbeController();[Page loadViewIfNeeded];[Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];}
static void Spin(double s){CFRunLoopRunInMode(kCFRunLoopDefaultMode,s,false);}
static THDCommand Last(void){THDCommand c;CHECK(Sent.count&&thd_command_decode(Sent.lastObject.bytes,Sent.lastObject.length,&c));return c;}
static void Answer(float heading){
 uint32_t session=Last().session;uint8_t p[THD_VALUE]={'N','V',1,THD_VALUES};float sure=0.5f;memcpy(p+4,&session,4);p[12]=THD_VALUE_BODY;memcpy(p+THD_HEADER+8,&heading,4);p[THD_HEADER+0x1e]=1;memcpy(p+THD_HEADER+0x22,&sure,4);p[THD_HEADER+0x26]=THD_MODE_GYRO;
 CHECK(TIOHeadingProbeConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@0x58,@"payload":[NSData dataWithBytes:p length:sizeof p]}}));
}
static void Invalid(uint8_t reason,uint16_t cells,float yaw,float pitch){
 uint32_t session=Last().session;uint8_t p[THD_VALUE]={'N','V',1,THD_VALUES},*b=p+THD_HEADER;memcpy(p+4,&session,4);p[12]=THD_VALUE_BODY;memcpy(b+0x0c,&yaw,4);memcpy(b+0x10,&pitch,4);memcpy(b+0x1c,&cells,2);b[0x20]=THD_SENSOR_ST;b[0x21]=reason;
 CHECK(TIOHeadingProbeConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@0x58,@"payload":[NSData dataWithBytes:p length:sizeof p]}}));
}
static void Details(float turn,float tilt,uint8_t next,uint8_t result){
 uint32_t session=Last().session,used=20,row=5;uint8_t p[THD_DIAGNOSTICS]={'N','V',1,THD_DETAILS},*b=p+THD_HEADER;memcpy(p+4,&session,4);p[12]=THD_DIAGNOSTICS_BODY;memcpy(b+0x40,&turn,4);memcpy(b+0x44,&tilt,4);
 b[0x51]=1;b[0x58]=next?next-1:3;b[0x59]=next;b[0x5b]=result;b[0xb9]=result==THD_TRY_REFUSED?THD_CAUSE_MISFIT:0;memcpy(b+0x7f,&used,4);memcpy(b+0x9b,&row,4);
 CHECK(TIOHeadingProbeConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@0x58,@"payload":[NSData dataWithBytes:p length:sizeof p]}}));
}
static NSString *Of(long is,long need){return [NSString stringWithFormat:TIOText(@"headingProbe.range"),is,need];}
static BOOL Awake;
static BOOL Held(BOOL on){return Awake==on&&TIOScreenHeld(@"heading-test")==on;}
static void Result(int16_t result){
 THDCommand c=Last();uint8_t p[THD_RESULT]={'N','V',1,THD_RESULTS};memcpy(p+4,&c.session,4);p[12]=THD_RESULT_BODY;memcpy(p+THD_HEADER,&c.request,4);memcpy(p+THD_HEADER+4,&result,2);p[THD_HEADER+6]=c.type;p[THD_HEADER+8]=!result;
 CHECK(TIOHeadingProbeConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@0x58,@"payload":[NSData dataWithBytes:p length:sizeof p]}}));
}
int main(void){@autoreleasepool{
 Sent=[NSMutableArray new];Stage=@{@"stage":@0};Clipboard *board=[Clipboard new];method_setImplementation(class_getClassMethod(UIPasteboard.class,@selector(generalPasteboard)),imp_implementationWithBlock(^id(id me){(void)me;return board;}));
 TIOScreenHoldSetFlag(^BOOL{return Awake;},^(BOOL on){Awake=on;});
 Open();CHECK(Held(NO)&&!Sent.count&&Says(@"start",@"headingProbe.problem.away")&&!Find(@"copy"));Tap(@"start");CHECK(!Sent.count);
 Device=@"glasses-1";Link=TIOProtocolLinkDown;CHECK(Says(@"start",@"headingProbe.problem.away"));Link=TIOProtocolLinkUp;
 struct {BOOL *on;__unsafe_unretained NSString *why;} holds[]={{&Trip,@"headingProbe.problem.trip"},{&Map,@"headingProbe.problem.trip"},{&Copying,@"headingProbe.problem.copying"}};
 for(unsigned i=0;i<3;i++){*holds[i].on=YES;CHECK(Says(@"start",holds[i].why));Tap(@"start");CHECK(!Sent.count);*holds[i].on=NO;}
 for(NSDictionary *stage in @[@{@"stage":@1},@{}]){Stage=stage;CHECK(Says(@"start",@"headingProbe.problem.installing"));Tap(@"start");CHECK(!Sent.count);}Stage=@{@"stage":@0};
 // The run. The trip starts while the phone's compass is on, and ends it with a STOP at the next look.
 Tap(@"start");CHECK(Sent.count==1&&Last().type==THD_START&&Watcher&&Find(@"stop")&&!Find(@"start")&&Says(@"status",@"headingProbe.state.waiting")&&Held(YES));Awake=NO;Spin(0.3);CHECK(Held(YES));   // RayNeo's app may clear the flag
 Answer(100);Watcher(90,3);Spin(0.3);
 CHECK([Shown(@"dials") containsString:@"100°"]&&[Shown(@"dials") containsString:@"90°"]&&[Shown(@"difference") containsString:@"+10°"]&&Says(@"valid",@"headingProbe.yes")&&Says(@"mode",@"headingProbe.mode.gyro")&&[Shown(@"confidence") containsString:@"0.50"]&&Says(@"status",@"headingProbe.state.running"));
 Answer(100);Watcher(90,3);Tap(@"mark");CHECK(Find(@"mark-0")&&[Shown(@"mark-0") containsString:@"+10°"]);Tap(@"copy");CHECK(Says(@"copy",@"headingProbe.copied")&&[Copied containsString:@"+10°"]&&![Copied containsString:Device]);
 Trip=YES;Spin(0.3);CHECK(Held(NO)&&Sent.count==2&&Last().type==THD_STOP&&!Watcher&&Says(@"status",@"headingProbe.problem.trip"));Trip=NO;
 // No answer: the line under the status changes a row's height, so the table reloads once for it; the looks before and after don't.
 Tap(@"start");static unsigned reloads;Method m=class_getInstanceMethod(UITableView.class,@selector(reloadData));IMP was=method_getImplementation(m);method_setImplementation(m,imp_implementationWithBlock(^(UITableView *v){reloads++;((void(*)(id,SEL))was)(v,@selector(reloadData));}));
 Spin(1);CHECK(!reloads);Spin(4.5);CHECK(reloads==1&&Says(@"status",@"headingProbe.silent")&&Find(@"stop")&&Held(YES));Spin(0.5);CHECK(reloads==1);method_setImplementation(m,was);Tap(@"stop");CHECK(Held(NO)&&Sent.count==4&&Last().type==THD_STOP);[Sent removeLastObject];[Sent removeLastObject];
 // Refused: the page says so at once, with the number, and Start is back without a STOP.
 for(int code=-2;code>=-5;code-=3){
  Tap(@"start");Result((int16_t)code);NSString *line=[NSString stringWithFormat:TIOText(code==THD_BUSY?@"headingProbe.refused.busy":@"headingProbe.refused"),code];
  CHECK(Sent.count==3&&Last().type==THD_START&&!Watcher&&Find(@"start")&&!Find(@"stop")&&Says(@"status",@"headingProbe.state.off")&&[Shown(@"status") containsString:line]&&Held(NO));[Sent removeLastObject];
 }
 // Taken without a value, then values that stop and come back.
 Tap(@"start");Result(0);Spin(5.3);CHECK(Says(@"status",@"headingProbe.state.noValues")&&Says(@"status",@"headingProbe.silent.accepted")&&!Says(@"status",@"headingProbe.state.silent"));
 Answer(10);Spin(0.3);CHECK(Says(@"status",@"headingProbe.state.running"));Spin(3);CHECK(Says(@"status",@"headingProbe.state.stalled")&&!Says(@"status",@"headingProbe.state.running"));
 Answer(11);Spin(0.3);CHECK(Says(@"status",@"headingProbe.state.running"));Tap(@"stop");CHECK(Sent.count==4&&Last().type==THD_STOP);[Sent removeLastObject];[Sent removeLastObject];
 // Values without a direction: that they come, why they don't count, what to do, how far the calibration is, and that the sensors work.
 Tap(@"start");CHECK([Shown(@"cells") containsString:@"–"]&&[Shown(@"turn") containsString:@"–"]);Watcher(90,3);Invalid(THD_REASON_CALIBRATION,0,0,0);Spin(0.3);
 CHECK(Says(@"status",@"headingProbe.state.running")&&[Shown(@"status") containsString:([NSString stringWithFormat:TIOText(@"headingProbe.wait.look"),4u])]&&[Shown(@"sideways") containsString:@"–"]&&[Shown(@"try") containsString:@"–"]&&[Shown(@"stage") containsString:@"–"]&&Says(@"valid",@"headingProbe.no")&&Says(@"reason",@"headingProbe.reason.4")&&Says(@"ready",@"headingProbe.no"));
 Invalid(THD_REASON_CALIBRATION,7,10,0);Invalid(THD_REASON_CALIBRATION,8,-35,12);Spin(0.3);CHECK([Shown(@"cells") containsString:([NSString stringWithFormat:TIOText(@"headingProbe.cells"),8u,(unsigned)THD_CELLS])]&&[Shown(@"sensor") containsString:@"ST"]&&[Shown(@"restarts") containsString:@"0"]);
 CHECK([Shown(@"turn") containsString:([NSString stringWithFormat:TIOText(@"headingProbe.turn.right"),35l])]);
 // The glasses' own word: how far it is, that they refused one, with the cause, and the next stage. New degrees alone reload nothing.
 Details(12,4,1,0);Spin(0.3);CHECK([Shown(@"sideways") containsString:Of(12,30)]&&[Shown(@"upDown") containsString:Of(4,15)]&&[Shown(@"status") containsString:Of(4,15)]&&Says(@"try",@"headingProbe.try.none")&&[Shown(@"stage") containsString:([NSString stringWithFormat:TIOText(@"headingProbe.cells"),0u,3u])]&&[Shown(@"readings") containsString:([NSString stringWithFormat:TIOText(@"headingProbe.readings"),20ul,5ul])]);
 IMP plain=method_setImplementation(m,imp_implementationWithBlock(^(UITableView *v){reloads++;((void(*)(id,SEL))was)(v,@selector(reloadData));}));reloads=0;
 for(int i=0;i<3;i++){Invalid(THD_REASON_CALIBRATION,8,-35,12);Details(13+i,5+i,1,0);Spin(0.3);}CHECK(!reloads&&[Shown(@"status") containsString:Of(15,30)]);method_setImplementation(m,plain);
 Details(35,20,1,THD_TRY_REFUSED);Spin(0.3);NSString *why=TIOText(@"headingProbe.cause.4");CHECK([Shown(@"status") containsString:([NSString stringWithFormat:TIOText(@"headingProbe.wait.refused"),why])]&&[Shown(@"try") containsString:([NSString stringWithFormat:TIOText(@"headingProbe.try.refused"),why])]);
 Details(35,20,2,THD_TRY_ACCEPTED);Spin(0.3);CHECK([Shown(@"sideways") containsString:Of(35,40)]&&[Shown(@"upDown") containsString:Of(20,25)]&&Says(@"try",@"headingProbe.try.accepted")&&!Says(@"try",@"headingProbe.try.none"));Details(70,45,0,THD_TRY_ACCEPTED);Spin(0.3);CHECK([Shown(@"sideways") containsString:@"70°"]&&![Shown(@"sideways") containsString:@"60°"]);
 // A mark takes only a reading of the last seconds, and on a busy machine the waits above take longer than that: a new one right before it.
 CHECK([Shown(@"difference") containsString:@"–"]);Watcher(90,3);Invalid(THD_REASON_CALIBRATION,8,-35,12);Tap(@"mark");CHECK(Find(@"mark-0")&&[Shown(@"mark-0") containsString:TIOText(@"headingProbe.reason.4")]);Tap(@"copy");CHECK([Copied containsString:TIOText(@"headingProbe.reason.4")]&&![Copied containsString:Device]&&[Copied containsString:TIOText(@"headingProbe.text.held.unknown")]);
 Tap(@"stop");CHECK(Held(NO)&&Sent.count==4&&Last().type==THD_STOP);[Sent removeLastObject];[Sent removeLastObject];
 // The background, and an interruption that is none.
 Tap(@"start");[NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];CHECK(Sent.count==3&&Held(YES));
 [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];CHECK(Sent.count==4&&Last().type==THD_STOP&&!Watcher&&Held(NO));[NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];Spin(0.05);CHECK(Sent.count==4);
 // Other glasses.
 Tap(@"start");CHECK(Sent.count==5);Device=@"glasses-2";[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolDeviceDidChangeNotification object:nil];Spin(0.05);CHECK(Held(NO)&&Sent.count==5&&!Watcher&&Says(@"status",@"headingProbe.problem.peer"));
 Device=@"glasses-1";[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolDeviceDidChangeNotification object:nil];Spin(0.05);CHECK(Sent.count==6&&Last().type==THD_STOP);
 // The gate closes on the same glasses and opens again, with their link up all the time.
 Tap(@"start");CHECK(Sent.count==7);uint32_t kept=Last().session;Device=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolDeviceDidChangeNotification object:nil];Spin(0.05);CHECK(Held(NO)&&Sent.count==7&&!Watcher&&Says(@"status",@"headingProbe.problem.dropped"));
 Device=@"glasses-1";[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolDeviceDidChangeNotification object:nil];Spin(0.05);CHECK(Sent.count==8&&Last().type==THD_STOP&&Last().session==kept);[Sent removeLastObject];[Sent removeLastObject];
 // A sheet over the page changes nothing; leaving it stops and forgets.
 Tap(@"start");CHECK(Sent.count==7);[Page beginAppearanceTransition:NO animated:NO];[Page endAppearanceTransition];CHECK(Sent.count==7&&Held(YES));
 // Without a window UIKit runs no pop, so the page's class is swapped for one that says it is being popped (GlassesShellPageTests.m).
 Class page=object_getClass(Page),moving=objc_allocateClassPair(page,"HeadingProbePageLeaving",0);class_addMethod(moving,@selector(isMovingFromParentViewController),imp_implementationWithBlock(^BOOL(id me){(void)me;return YES;}),"B@:");objc_registerClassPair(moving);
 [Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];object_setClass(Page,moving);[Page beginAppearanceTransition:NO animated:NO];[Page endAppearanceTransition];object_setClass(Page,page);
 CHECK(Held(NO)&&Sent.count==8&&Last().type==THD_STOP&&!Watcher&&!Find(@"copy")&&!Find(@"mark-0"));
 // The sender: the two commands, for the glasses connected now, and a START only while nothing holds it; a STOP always.
 uint8_t p[THD_COMMAND];THDCommand c={.type=THD_START,.session=7};thd_command(p,&c);NSData *start=[NSData dataWithBytes:p length:sizeof p];c.type=THD_STOP;thd_command(p,&c);NSData *stop=[NSData dataWithBytes:p length:sizeof p];p[3]=3;NSData *other=[NSData dataWithBytes:p length:sizeof p];
 [Sent removeAllObjects];CHECK(TIOHeadingProbeSend(start,Device)&&TIOHeadingProbeSend(stop,Device)&&Sent.count==2);
 CHECK(!TIOHeadingProbeSend(other,Device)&&!TIOHeadingProbeSend([NSData data],Device)&&!TIOHeadingProbeSend((id)@"x",Device)&&!TIOHeadingProbeSend(start,@"glasses-2")&&!TIOHeadingProbeSend(stop,(id)nil));
 Stage=@{@"stage":@2};CHECK(!TIOHeadingProbeSend(start,Device)&&Sent.count==2);CHECK(TIOHeadingProbeSend(stop,Device)&&Sent.count==3);Stage=@{@"stage":@0};
 __block BOOL off=YES;dispatch_semaphore_t done=dispatch_semaphore_create(0);[NSThread detachNewThreadWithBlock:^{off=TIOHeadingProbeSend(start,Device);dispatch_semaphore_signal(done);}];dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);CHECK(!off);
 // The marks go when a new run starts. A page that is just being opened, its table counted and not read, has a group less; and a row that is
 // still drawn on a page that has not heard of it does nothing.
 Open();Tap(@"start");Answer(100);Watcher(90,3);Tap(@"mark");Tap(@"stop");CHECK(Find(@"copy"));UITableViewController *old=Page,*next=(UITableViewController *)TIOHeadingProbeController();
 [next loadViewIfNeeded];next.view.frame=CGRectMake(0,0,390,800);CHECK(next.tableView.numberOfSections==5);NSIndexPath *copy=Find(@"copy"),*gone=Find(@"stop")?:Find(@"start");CHECK(gone);[NSNotificationCenter.defaultCenter removeObserver:old];
 Page=next;Tap(@"start");CHECK(next.tableView.numberOfSections==4);Page=old;CHECK(Find(@"copy"));Copied=nil;[old tableView:old.tableView didSelectRowAtIndexPath:copy];CHECK(!Copied&&!Find(@"copy"));
 Page=next;Tap(@"stop");CHECK(Last().type==THD_STOP);
 printf("HeadingProbePageTests: PASS (%u checks)\n",Checks);
}return 0;}
