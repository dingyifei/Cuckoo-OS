#import "HeadingProbeUI.h"
#import "HeadingProbe.h"
#import "AppPresence.h"
#import "ProtocolContext.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOKitModel.h"
#import "TIOLanguage.h"
#import "TIOScreenHold.h"
#if TIO_MAPKIT_ENABLED
#import "NavigationService.h"
#endif
#import <CoreMotion/CoreMotion.h>
#import <UIKit/UIKit.h>

static NSString *const HeadingChanged=@"TIOHeadingProbeChanged";
static NSTimer *Clock;   /* only while a session runs */
#if TIO_UI_PREVIEW
static TIOHeadingProbe *Canned;   /* the heading- screens' model */
#endif
static void Changed(void){[NSNotificationCenter.defaultCenter postNotificationName:HeadingChanged object:nil];}
static TIOHeadingProbe *Test(void){
#if TIO_UI_PREVIEW
 if(Canned)return Canned;
#endif
 static TIOHeadingProbe *test;static dispatch_once_t once;
 dispatch_once(&once,^{
  test=[TIOHeadingProbe new];__weak TIOHeadingProbe *weak=test;
  test.peer=^NSString *{return TIOProtocolLinkState()==TIOProtocolLinkDown?nil:TIOProtocolDevice();};   /* known glasses only */
  test.allowed=^BOOL{return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState);};
  test.hold=^NSString *{return TIOHeadingProbeHold();};
  test.send=^BOOL(NSData *command,NSString *peer){return TIOHeadingProbeSend(command,peer);};
  /* How the phone is held needs no permission: iOS asks only for steps and activity. */
  CMMotionManager *held=[CMMotionManager new];held.deviceMotionUpdateInterval=0.2;
  test.compass=^(BOOL on){
   if(on&&held.deviceMotionAvailable)[held startDeviceMotionUpdates];else [held stopDeviceMotionUpdates];
#if TIO_MAPKIT_ENABLED
   [TIONavigationService.shared watchCompass:on?^(double degrees,double error){[weak phoneHeading:degrees error:error];}:nil];
#endif
  };
  test.tilt=^BOOL(double *pitch,double *roll){
   CMAttitude *a=held.deviceMotion.attitude;if(!a)return NO;
   *pitch=a.pitch*180/M_PI;*roll=a.roll*180/M_PI;return YES;
  };
  test.changed=^{
   /* The wearer looks around and doesn't touch the phone, and a phone that locks ends the test. */
   BOOL on=weak.running;TIOScreenHold(@"heading-test",on);
   if(on!=(Clock!=nil)){[Clock invalidate];Clock=on?[NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *t){(void)t;[weak tick];}]:nil;}
   Changed();
  };
  NSNotificationCenter *c=NSNotificationCenter.defaultCenter;
  for(NSString *name in @[TIOProtocolLinkDidChangeNotification,TIOProtocolDeviceDidChangeNotification])[c addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak peerChanged];Changed();}];
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:c left:^{[weak background];} back:^{Changed();}];
 });
 return test;
}
BOOL TIOHeadingProbeConsume(NSDictionary *event){return TIOHeadingProbeIsReply(event)&&[Test() consume:event];}

static NSString *StateWord(TIOHeadingProbe *t){
 return TIOText(!t.running?@"headingProbe.state.off":t.stalled?@"headingProbe.state.stalled":t.count?@"headingProbe.state.running":t.silent?(t.accepted?@"headingProbe.state.noValues":@"headingProbe.state.silent"):@"headingProbe.state.waiting");
}
static NSString *StateDetail(TIOHeadingProbe *t){return t.silent?TIOText(t.accepted?@"headingProbe.silent.accepted":@"headingProbe.silent"):t.running?[t adviceText]:[t problemText];}
static NSString *const None=@"–";
static NSString *Format(NSString *key){return TIOText(key);}   /* as in HeadingProbe.m */
static NSString *Seconds(NSTimeInterval s){return [NSString stringWithFormat:Format(@"headingProbe.seconds"),s];}
static NSString *ValueOf(TIOHeadingProbe *t,NSString *row){
 THDValue v=t.value;
 if([row isEqual:@"first"])return t.firstValid<0?None:Seconds(t.firstValid);
 if([row isEqual:@"difference"])return t.hasPair?TIOHeadingDifference(t.difference):None;
 if(!t.hasValue)return None;
 if([row isEqual:@"valid"])return TIOText(v.valid?@"headingProbe.yes":@"headingProbe.no");
 if([row isEqual:@"confidence"])return TIOHeadingConfidence(v.confidence);
 if([row isEqual:@"mode"])return TIOHeadingMode(v.mode);
 if([row isEqual:@"reason"])return TIOHeadingReason(v);
 if([row isEqual:@"turn"])return TIOHeadingTurn(v);
 if([row isEqual:@"ready"])return TIOHeadingYesNo(v.calibrated);
 if([row isEqual:@"cells"])return [NSString stringWithFormat:Format(@"headingProbe.cells"),(unsigned)v.cells,(unsigned)THD_CELLS];
 if([row isEqual:@"restarts"])return @(t.restarts).stringValue;
 if([row isEqual:@"quality"])return TIOHeadingConfidence(v.quality);
 if([row isEqual:@"sensor"])return TIOHeadingSensor(v.sensor);
 if([row isEqual:@"age"])return Seconds(t.age);
 if([row isEqual:@"rate"])return [NSString stringWithFormat:@"%.1f",t.rate];
 /* The rest comes with the glasses' word on their calibration, about once a second. */
 THDDiagnostics d=t.diagnostics;if(!t.hasDiagnostics)return None;
 if([row isEqual:@"stage"])return TIOHeadingStage(d.stage);
 if([row isEqual:@"sideways"])return TIOHeadingRange(d.turn,d.next,YES);
 if([row isEqual:@"upDown"])return TIOHeadingRange(d.tilt,d.next,NO);
 if([row isEqual:@"try"])return TIOHeadingTry(d);
 unsigned long not=0;for(unsigned i=THD_READING_TAKEN;i<THD_READINGS;i++)not+=d.count[i];
 return [NSString stringWithFormat:Format(@"headingProbe.readings"),(unsigned long)d.count[0],not];   /* readings */
}

/* One direction: whose it is, an arrow with north at the top, and the degrees. One VoiceOver element. */
@interface TIOHeadingDial:UIStackView @end
@implementation TIOHeadingDial{UIImageView *_arrow;UILabel *_degrees;NSString *_name;}
- (instancetype)initWithName:(NSString *)name{
 if((self=[super initWithFrame:CGRectZero])){
  _name=name;self.axis=UILayoutConstraintAxisVertical;self.alignment=UIStackViewAlignmentCenter;self.spacing=TIOSpace2;
  UILabel *title=[UILabel new];title.text=name;title.font=TIODesignFont(TIODesignTextStyleSubheadline);title.textColor=TIODesignColor(TIODesignColorLabelSecondary);title.adjustsFontForContentSizeCategory=YES;
  _arrow=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"arrow.up" withConfiguration:[UIImageSymbolConfiguration configurationWithFont:TIODesignFont(TIODesignTextStyleLargeTitle)]]];_arrow.contentMode=UIViewContentModeCenter;
  _degrees=[UILabel new];_degrees.font=TIODesignMonospacedDigitFont(TIODesignTextStyleTitle2);_degrees.adjustsFontForContentSizeCategory=YES;
  for(UIView *v in @[title,_arrow,_degrees])[self addArrangedSubview:v];
  self.isAccessibilityElement=YES;self.accessibilityLabel=name;
 }
 return self;
}
- (void)show:(BOOL)known degrees:(double)degrees{
 _arrow.transform=CGAffineTransformMakeRotation((CGFloat)(known?degrees*M_PI/180:0));_arrow.tintColor=TIODesignColor(known?TIODesignColorAccent:TIODesignColorLabelTertiary);
 _degrees.text=known?TIOHeadingDegrees(degrees):None;_degrees.textColor=TIODesignColor(known?TIODesignColorLabel:TIODesignColorLabelTertiary);self.accessibilityValue=known?_degrees.text:TIOText(@"headingProbe.unknown");
}
@end
@interface TIOHeadingDialsCell:UITableViewCell
@property(nonatomic,readonly) TIOHeadingDial *glasses,*phone;
@end
@implementation TIOHeadingDialsCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier{
 if((self=[super initWithStyle:style reuseIdentifier:identifier])){
  self.selectionStyle=UITableViewCellSelectionStyleNone;TIODesignStyleRow(self);
  _glasses=[[TIOHeadingDial alloc]initWithName:TIOText(@"headingProbe.glasses")];_phone=[[TIOHeadingDial alloc]initWithName:TIOText(@"headingProbe.phone")];
  UIStackView *both=[[UIStackView alloc]initWithArrangedSubviews:@[_glasses,_phone]];both.translatesAutoresizingMaskIntoConstraints=NO;both.distribution=UIStackViewDistributionFillEqually;both.spacing=TIOSpace4;
  if(UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory)){both.axis=UILayoutConstraintAxisVertical;both.distribution=UIStackViewDistributionFill;}
  [self.contentView addSubview:both];UILayoutGuide *m=self.contentView.layoutMarginsGuide;
  [NSLayoutConstraint activateConstraints:@[[both.leadingAnchor constraintEqualToAnchor:m.leadingAnchor],[both.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],[both.topAnchor constraintEqualToAnchor:m.topAnchor],[both.bottomAnchor constraintEqualToAnchor:m.bottomAnchor]]];
 }
 return self;
}
@end

@interface TIOHeadingProbePage:UITableViewController @end
@implementation TIOHeadingProbePage{NSArray<NSArray<NSString *> *> *_rows;NSArray *_drawn;NSString *_copied;}
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.headingProbe");TIOAttachInfo(self,TIOText(@"hub.row.headingProbe"),TIOText(@"headingProbe.info"));
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:HeadingChanged object:nil];(void)Test();
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refresh];}
/* Leaving the page ends the session and forgets everything; a sheet over it does neither. */
- (void)viewDidDisappear:(BOOL)animated{
 [super viewDidDisappear:animated];
 if(self.isMovingFromParentViewController||self.isBeingDismissed||self.navigationController.isBeingDismissed)[Test() close];
}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (NSArray<NSArray<NSString *> *> *)rowsNow{
 TIOHeadingProbe *t=Test();NSMutableArray<NSString *> *marks=[NSMutableArray new];
 for(NSUInteger i=0;i<t.marks.count;i++)[marks addObject:[NSString stringWithFormat:@"mark-%lu",(unsigned long)i]];
 if(t.count)[marks addObject:@"copy"];
 NSArray *all=@[@[@"status",t.running?@"stop":@"start"],@[@"dials",@"difference",@"mark"],@[@"valid",@"reason",@"turn",@"confidence",@"mode",@"age",@"rate",@"first"],@[@"ready",@"stage",@"sideways",@"upDown",@"cells",@"try",@"readings",@"restarts",@"quality",@"sensor"]];
 return marks.count?[all arrayByAddingObject:marks]:all;
}
/* A line's length without its digits: the degrees in it change every second, and that changes no height. */
static NSString *Shape(NSString *line){return [line stringByReplacingOccurrencesOfString:@"[0-9]" withString:@"0" options:NSRegularExpressionSearch range:NSMakeRange(0,line.length)];}
/* The same rows are filled in place, so a press and VoiceOver's focus survive the five redraws a second. A line that comes or goes
 * under a title changes the row's height, which takes a reload. */
- (void)refresh{
 TIOHeadingProbe *t=Test();NSArray *now=@[[self rowsNow],Shape(StateDetail(t)?:@""),t.hasDiagnostics?TIOHeadingTry(t.diagnostics):@"",(t.running?nil:[t refusal])?:@"",_copied?:@""];
 if(![now isEqual:_drawn]){TIOKitReadRows(self.tableView);_drawn=now;_rows=now[0];[self.tableView reloadData];return;}
 for(UITableViewCell *c in self.tableView.visibleCells){NSIndexPath *p=[self.tableView indexPathForCell:c];if(p)[self fill:c row:_rows[(NSUInteger)p.section][(NSUInteger)p.row]];}
}
- (NSArray<NSString *> *)rows:(NSInteger)section{if(!_rows)_rows=[self rowsNow];return _rows[(NSUInteger)section];}
- (BOOL)applies:(NSString *)row{for(NSArray *s in [self rowsNow])if([s containsObject:row])return YES;return NO;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)v{(void)[self rows:0];return (NSInteger)_rows.count;}
- (NSInteger)tableView:(UITableView *)v numberOfRowsInSection:(NSInteger)s{return (NSInteger)[self rows:s].count;}
- (NSString *)tableView:(UITableView *)v titleForHeaderInSection:(NSInteger)s{return s?TIOText(@[@"headingProbe.direction",@"headingProbe.values",@"headingProbe.calibration",@"headingProbe.marks"][(NSUInteger)s-1]):nil;}
- (NSString *)tableView:(UITableView *)v titleForFooterInSection:(NSInteger)s{return s==2||s==3?nil:TIOText(s==0?@"headingProbe.how":s==1?@"headingProbe.direction.footer":@"headingProbe.marks.footer");}
- (void)fill:(UITableViewCell *)c row:(NSString *)k{
 TIOHeadingProbe *t=Test();
 if([k isEqual:@"dials"]){
  TIOHeadingDialsCell *d=(TIOHeadingDialsCell *)c;[d.glasses show:t.hasValue&&t.value.valid degrees:t.value.heading];[d.phone show:t.hasPhone degrees:t.phone];return;
 }
 if([k isEqual:@"start"]){
  NSString *no=[t refusal];if(!no){TIOKitActionRow(c,TIOText(@"headingProbe.start"));return;}
  NSString *why=TIOText(no);BOOL sentence=[why hasSuffix:@"."]||[why hasSuffix:@"。"];TIOKitUnavailableRow(c,TIOText(@"headingProbe.start"),sentence?@"":why);if(sentence)TIOKitRowSetDetail(c,why);return;
 }
 if([k isEqual:@"stop"]){TIOKitActionRow(c,TIOText(@"headingProbe.stop"));return;}
 if([k isEqual:@"mark"]){if(t.canMark)TIOKitActionRow(c,TIOText(@"headingProbe.mark"));else TIOKitUnavailableRow(c,TIOText(@"headingProbe.mark"),TIOText(t.full?@"headingProbe.mark.full":@"headingProbe.mark.waits"));return;}
 if([k isEqual:@"copy"]){TIOKitActionRow(c,TIOText(@"headingProbe.copy"));TIOKitRowSetDetail(c,_copied);return;}
 if([k hasPrefix:@"mark-"]){
  NSUInteger i=(NSUInteger)[k substringFromIndex:5].integerValue;if(i>=t.marks.count)return;
  TIOKitValueRow(c,[NSString stringWithFormat:Format(@"headingProbe.mark.number"),(unsigned long)i+1],t.marks[i].valid?TIOHeadingDifference(t.marks[i].difference):None);TIOKitRowSetDetail(c,TIOHeadingMarkText(t.marks[i]));
 }
 else if([k isEqual:@"status"]){TIOKitValueRow(c,TIOText(@"headingProbe.status"),StateWord(t));TIOKitRowSetDetail(c,StateDetail(t));}
 else TIOKitValueRow(c,TIOText([@"headingProbe.row." stringByAppendingString:k]),ValueOf(t,k));
 c.accessoryType=UITableViewCellAccessoryNone;c.selectionStyle=UITableViewCellSelectionStyleNone;
}
- (UITableViewCell *)tableView:(UITableView *)v cellForRowAtIndexPath:(NSIndexPath *)p{
 NSString *k=[self rows:p.section][(NSUInteger)p.row];
 UITableViewCell *c=[[([k isEqual:@"dials"]?TIOHeadingDialsCell.class:UITableViewCell.class) alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:k];
 c.accessibilityIdentifier=[@"heading-probe-" stringByAppendingString:k];[self fill:c row:k];return c;
}
- (void)tableView:(UITableView *)v didSelectRowAtIndexPath:(NSIndexPath *)p{
 [v deselectRowAtIndexPath:p animated:YES];NSString *k=[self rows:p.section][(NSUInteger)p.row];TIOHeadingProbe *t=Test();
 if(![self applies:k]){[self refresh];return;}   /* drawn before the last change */
 if([k isEqual:@"start"]){if(![t refusal]){_copied=nil;(void)[t start];}else [self refresh];}
 else if([k isEqual:@"stop"])[t stop];
 else if([k isEqual:@"mark"]){_copied=nil;(void)[t mark];}
 else if([k isEqual:@"copy"]){UIPasteboard.generalPasteboard.string=[t text];_copied=TIOText(@"headingProbe.copied");[self refresh];}
}
@end
UIViewController *TIOHeadingProbeController(void){return [[TIOHeadingProbePage alloc]initWithStyle:UITableViewStyleInsetGrouped];}
#if TIO_UI_PREVIEW
extern TIOHeadingProbe *TIOHeadingProbeFixture(NSString *name);   /* preview/HeadingProbeFixtures.m */
UIViewController *TIOHeadingProbePreviewController(NSString *fixture){
 Canned=TIOHeadingProbeFixture(fixture);if(!Canned)return nil;Canned.changed=^{Changed();};
 return TIOHeadingProbeController();
}
#endif
