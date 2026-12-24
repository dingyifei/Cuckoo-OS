#import "GlassesShotUI.h"
#import "GlassesShot.h"
#import "AppPresence.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDumpUI.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOKitModel.h"
#import "TIOLanguage.h"
#import "TIOScreenHold.h"
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif
#import <Photos/Photos.h>
#import <UIKit/UIKit.h>

static NSString *const ShotChanged=@"TIOGlassesShotChanged";
static NSTimer *Clock;   /* only while a try runs */
#if TIO_UI_PREVIEW
static TIOGlassesShot *Canned;   /* the shot- screens' model */
#endif
static void Changed(void){[NSNotificationCenter.defaultCenter postNotificationName:ShotChanged object:nil];}
/* RayNeo's app can live for days, so the age is looked at whenever the app hears something: not only at a start and when the page opens. */
static void Expire(TIOGlassesShot *s){if(s.picture)[s expire];}
static BOOL Installing(void){id stage=TIOOTAFlashStatus()[@"stage"];return ![stage isKindOfClass:NSNumber.class]||[stage doubleValue]!=0;}
static TIOGlassesShot *Shot(void){
#if TIO_UI_PREVIEW
 if(Canned)return Canned;
#endif
 static TIOGlassesShot *shot;static dispatch_once_t once;
 dispatch_once(&once,^{
  NSURL *home=[NSURL fileURLWithPath:NSHomeDirectory()];
  shot=[[TIOGlassesShot alloc]initWithDirectory:[home URLByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/Screenshot" isDirectory:YES] sandbox:home];__weak TIOGlassesShot *weak=shot;
  shot.peer=^NSString *{return TIOProtocolLinkState()==TIOProtocolLinkDown?nil:TIOProtocolDevice();};   /* known glasses only */
  shot.allowed=^BOOL{return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState);};
  shot.installing=^BOOL{return Installing();};shot.copying=^BOOL{return TIOFlashDumpRunning();};shot.caps=^uint32_t{return TDGlassesCaps();};
  shot.send=^BOOL(NSData *carrier,NSString *peer){return TIOGlassesShotSend(carrier,peer);};
#if TIO_WIRE_LOG
  shot.ended=^(NSDictionary *fields){TIOWireLogNativeNote([fields[@"result"] isEqual:TIOGlassesShotOK]?@"screenshot taken":@"screenshot failed",fields);};   /* the picture itself never gets there */
#endif
  shot.changed=^{
   BOOL on=weak.running;TIOScreenHold(@"glasses-screenshot",on);   /* the wearer looks at the glasses, and a phone that locks ends the try */
   if(on!=(Clock!=nil)){[Clock invalidate];Clock=on?[NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t){(void)t;[weak tick];if(weak.running)TIOScreenHold(@"glasses-screenshot",YES);}]:nil;}   /* again, as RayNeo's app may clear the flag */
   Changed();
  };
  NSNotificationCenter *c=NSNotificationCenter.defaultCenter;
  [c addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;if(TIOProtocolLinkState()==TIOProtocolLinkDown)[weak linkDown];Expire(weak);Changed();}];
  for(NSString *name in @[TIOProtocolDeviceDidChangeNotification,TDGlassesStatusDidChangeNotification])[c addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;Expire(weak);Changed();}];
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:c left:^{[weak cancel];} back:^{Expire(weak);Changed();}];
 });
 return shot;
}
void TIOGlassesShotStart(void){(void)Shot();}   /* making the model looks at the folder */
BOOL TIOGlassesShotConsume(NSDictionary *event){return TIOGlassesShotIsReply(event)&&[Shot() consume:event];}
BOOL TIOGlassesShotConsumeFile(NSDictionary *event){
 if(!TIOGlassesShotOwnsFile(event))return NO;
 NSMutableDictionary *e=[event mutableCopy];[e removeObjectForKey:@"chunkData"];   /* the bytes come from the finished file */
 dispatch_async(dispatch_get_main_queue(),^{[Shot() fileEvent:e];});return YES;
}

static NSString *Why(NSString *result){return TIOText([@"shot.problem." stringByAppendingString:result]);}
static NSString *StateWord(TIOGlassesShot *s){
 if(s.state==TIOGlassesShotCounting){NSString *format=TIOText(@"shot.state.counting");return [NSString stringWithFormat:format,s.secondsLeft];}   /* "In %u s" */
 return TIOText(s.running?@"shot.state.taking":@"shot.state.failed");
}
static NSString *EyeWord(unsigned eye){return TIOText(eye==TDD_EYE_RIGHT?@"shot.eye.right":@"shot.eye.left");}
static NSString *TakenAt(TIOGlassesShotPicture *p){return [NSDateFormatter localizedStringFromDate:p.at dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterMediumStyle];}

/* The picture on black, below the row that says when it was taken: as the first of its group it would lose its corners to the round ones. Each of its pixels is a square
 * of the same size: as many whole screen pixels as fit, and no smoothing. */
@interface TIOGlassesShotCell:UITableViewCell
- (void)show:(TIOGlassesShotPicture *)picture;
@end
@implementation TIOGlassesShotCell{UIImageView *_view;TIOGlassesShotPicture *_shown;NSLayoutConstraint *_width;}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier{
 if((self=[super initWithStyle:style reuseIdentifier:identifier])){
  self.selectionStyle=UITableViewCellSelectionStyleNone;self.contentView.backgroundColor=TIODesignColor(TIODesignColorLensBlack);   /* the table paints over the cell's own background */
  _view=[UIImageView new];_view.translatesAutoresizingMaskIntoConstraints=NO;_view.layer.magnificationFilter=kCAFilterNearest;_view.layer.minificationFilter=kCAFilterNearest;_view.contentMode=UIViewContentModeScaleToFill;[self.contentView addSubview:_view];
  _width=[_view.widthAnchor constraintEqualToConstant:TDD_SHOT_WIDTH/2.0];UIView *in=self.contentView;NSLayoutConstraint *bottom=[_view.bottomAnchor constraintEqualToAnchor:in.bottomAnchor constant:-TIOSpace2];bottom.priority=999;   /* the table's own height for a cell is not exact */
  [NSLayoutConstraint activateConstraints:@[_width,[_view.heightAnchor constraintEqualToAnchor:_view.widthAnchor multiplier:TDD_SHOT_HEIGHT/(double)TDD_SHOT_WIDTH],[_view.centerXAnchor constraintEqualToAnchor:in.centerXAnchor],[_view.topAnchor constraintEqualToAnchor:in.topAnchor constant:TIOSpace2],bottom]];
  _view.isAccessibilityElement=YES;_view.accessibilityTraits=UIAccessibilityTraitImage;self.accessibilityElements=@[_view];   /* one element a row, as every other row */
 }
 return self;
}
- (void)fit:(CGFloat)room{
 CGFloat scale=MAX(self.traitCollection.displayScale,1.0),times=floor(room*scale/TDD_SHOT_WIDTH),width=times>=1?times*TDD_SHOT_WIDTH/scale:room;
 if(width>0&&fabs(width-_width.constant)>0.01)_width.constant=width;
}
- (CGSize)systemLayoutSizeFittingSize:(CGSize)size withHorizontalFittingPriority:(UILayoutPriority)h verticalFittingPriority:(UILayoutPriority)v{[self fit:size.width];return [super systemLayoutSizeFittingSize:size withHorizontalFittingPriority:h verticalFittingPriority:v];}
- (void)layoutSubviews{[super layoutSubviews];[self fit:self.contentView.bounds.size.width];}
- (void)show:(TIOGlassesShotPicture *)p{if(p!=_shown){_shown=p;_view.image=p?[UIImage imageWithData:p.png]:nil;}_view.accessibilityLabel=p?[NSString stringWithFormat:@"%@, %@",TIOText(@"shot.picture"),EyeWord(p.head.eye)]:nil;_view.accessibilityValue=p?TakenAt(p):nil;}
@end

@interface TIOGlassesShotPage:UITableViewController @end
@implementation TIOGlassesShotPage{NSTimer *_look;NSArray<NSArray<NSString *> *> *_rows;NSArray *_drawn;NSString *_saved;TIOGlassesShotPicture *_savedOf;}
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.glassesShot");TIOAttachInfo(self,TIOText(@"hub.row.glassesShot"),TIOText(@"shot.info"));
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:ShotChanged object:nil];
}
/* The glasses' caps age out (TDPhoneRun.h). While the page shows and nothing runs they are asked for again, as the Flash copy page
 * does: the status question, not a screenshot. */
- (void)look{
 static NSTimeInterval asked;NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 if(!Shot().running&&!TIOFlashDumpRunning()&&!Installing()&&!TDGlassesCaps()&&TIOProtocolDevice().length&&(asked<=0||now-asked>=20)){asked=now;(void)TDGlassesCapsRefresh();}
 Expire(Shot());[self refresh];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[Shot() expire];[self look];__weak typeof(self) weak=self;[_look invalidate];_look=[NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t){(void)t;[weak look];}];}
/* Leaving the page ends a try; the eye's list and a sheet over the page do not. */
- (void)viewDidDisappear:(BOOL)animated{
 [super viewDidDisappear:animated];[_look invalidate];_look=nil;
 if(self.isMovingFromParentViewController||self.isBeingDismissed||self.navigationController.isBeingDismissed)[Shot() cancel];
}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
/* The picture there is, unless a try runs: then it is out of the way, and can't be taken for the new one. After a try that failed it is
 * back under a title that says that it is an earlier one. */
- (NSArray<NSArray<NSString *> *> *)rowsNow{
 TIOGlassesShot *s=Shot();if(s.running)return @[@[@"status",@"stop"]];
 NSMutableArray *all=[NSMutableArray arrayWithObject:s.problem?@[@"status",@"eye",@"take",@"later"]:@[@"eye",@"take",@"later"]];
 if(s.picture)[all addObject:@[@"taken",@"picture",@"save",@"share",@"delete"]];
 return all;
}
- (void)refresh{
 TIOGlassesShot *s=Shot();if(_savedOf!=s.picture){_saved=nil;_savedOf=s.picture;}
 NSArray *now=@[[self rowsNow],s.problem?:@"",[s refusal]?:@"",s.picture?TakenAt(s.picture):@"",_saved?:@""];
 /* The same rows are filled in place, so a press and VoiceOver's focus survive the countdown. */
 if(![now isEqual:_drawn]){TIOKitReadRows(self.tableView);_drawn=now;_rows=now[0];[self.tableView reloadData];return;}
 for(UITableViewCell *c in self.tableView.visibleCells){NSIndexPath *p=[self.tableView indexPathForCell:c];if(p)[self fill:c row:_rows[(NSUInteger)p.section][(NSUInteger)p.row]];}
}
- (NSArray<NSString *> *)rows:(NSInteger)section{if(!_rows)_rows=[self rowsNow];return _rows[(NSUInteger)section];}
- (BOOL)applies:(NSString *)row{for(NSArray *s in [self rowsNow])if([s containsObject:row])return YES;return NO;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)v{if(!_rows)_rows=[self rowsNow];return (NSInteger)_rows.count;}
- (NSInteger)tableView:(UITableView *)v numberOfRowsInSection:(NSInteger)s{return (NSInteger)[self rows:s].count;}
- (NSString *)tableView:(UITableView *)v titleForHeaderInSection:(NSInteger)s{return s?TIOText(Shot().problem?@"shot.earlier":@"shot.picture"):nil;}
- (NSString *)tableView:(UITableView *)v titleForFooterInSection:(NSInteger)s{return s?nil:TIOText(@"shot.footer");}
- (void)fill:(UITableViewCell *)c row:(NSString *)k{
 TIOGlassesShot *s=Shot();TIOGlassesShotPicture *p=s.picture;
 if([k isEqual:@"picture"]){[(TIOGlassesShotCell *)c show:p];return;}
 if([k isEqual:@"eye"]){TIOKitValueRow(c,TIOText(@"shot.eye"),EyeWord(s.eye));return;}
 if([k isEqual:@"take"]||[k isEqual:@"later"]){
  BOOL take=[k isEqual:@"take"];NSString *title=TIOText(take?@"shot.take":@"shot.later"),*no=[s refusal];if(!no){TIOKitActionRow(c,title);return;}
  /* A word or two stand at the row's end, a sentence under the title, and that only once. */
  NSString *why=Why(no);BOOL sentence=[why hasSuffix:@"."]||[why hasSuffix:@"。"];TIOKitUnavailableRow(c,title,sentence?@"":why);if(sentence&&take)TIOKitRowSetDetail(c,why);return;
 }
 if([k isEqual:@"stop"]){TIOKitActionRow(c,TIOText(@"shot.stop"));return;}
 if([k isEqual:@"save"]){TIOKitActionRow(c,TIOText(@"shot.save"));TIOKitRowSetDetail(c,_saved);return;}
 if([k isEqual:@"share"]){TIOKitActionRow(c,TIOText(@"shot.share"));return;}
 if([k isEqual:@"delete"]){TIOKitDestructiveRow(c,TIOText(@"shot.delete"));return;}
 if([k isEqual:@"status"]){TIOKitValueRow(c,TIOText(@"shot.status"),StateWord(s));TIOKitRowSetDetail(c,s.running||!s.problem?nil:Why(s.problem));}
 else if(p){TIOKitValueRow(c,TIOText(@"shot.taken"),TakenAt(p));TIOKitRowSetDetail(c,p.black?[NSString stringWithFormat:@"%@\n%@",EyeWord(p.head.eye),TIOText(@"shot.black")]:EyeWord(p.head.eye));}
 c.accessoryType=UITableViewCellAccessoryNone;c.selectionStyle=UITableViewCellSelectionStyleNone;
}
- (UITableViewCell *)tableView:(UITableView *)v cellForRowAtIndexPath:(NSIndexPath *)p{
 NSString *k=[self rows:p.section][(NSUInteger)p.row];
 UITableViewCell *c=[[([k isEqual:@"picture"]?TIOGlassesShotCell.class:UITableViewCell.class) alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:k];
 c.accessibilityIdentifier=[@"glasses-shot-" stringByAppendingString:k];[self fill:c row:k];return c;
}
- (void)chooseEye{
 TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:@[[TIOKitChoice choiceWithTitle:EyeWord(TDD_EYE_LEFT) detail:nil],[TIOKitChoice choiceWithTitle:EyeWord(TDD_EYE_RIGHT) detail:nil]] current:(NSInteger)Shot().eye];__weak typeof(self) weak=self;
 [self.navigationController pushViewController:[[TIOKitChoiceController alloc]initWithTitle:TIOText(@"shot.eye") model:model footer:TIOText(@"shot.eye.footer") chose:^(NSInteger index){Shot().eye=(unsigned)index;[weak refresh];}] animated:YES];
}
- (void)savedLine:(NSString *)key of:(TIOGlassesShotPicture *)p{if(Shot().picture!=p)return;_saved=TIOText(key);_savedOf=p;[self refresh];}
/* Into Photos, which asks for leave to add the first time. */
- (void)save{
 TIOGlassesShotPicture *p=Shot().picture;NSData *png=p.png;if(!png)return;__weak typeof(self) weak=self;
 [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status){
  if(status!=PHAuthorizationStatusAuthorized&&status!=PHAuthorizationStatusLimited){dispatch_async(dispatch_get_main_queue(),^{[weak savedLine:@"shot.save.denied" of:p];});return;}
  [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{[[PHAssetCreationRequest creationRequestForAsset] addResourceWithType:PHAssetResourceTypePhoto data:png options:nil];} completionHandler:^(BOOL ok,NSError *e){(void)e;dispatch_async(dispatch_get_main_queue(),^{[weak savedLine:ok?@"shot.save.done":@"shot.save.failed" of:p];});}];
 }];
}
- (void)tableView:(UITableView *)v didSelectRowAtIndexPath:(NSIndexPath *)p{
 [v deselectRowAtIndexPath:p animated:YES];NSString *k=[self rows:p.section][(NSUInteger)p.row];TIOGlassesShot *s=Shot();
 if(![self applies:k]){[self refresh];return;}   /* drawn before the last change */
 if([k isEqual:@"eye"]){[self chooseEye];return;}
 if([k isEqual:@"take"]){if([s refusal])[self refresh];else (void)[s take];return;}
 if([k isEqual:@"later"]){if([s refusal])[self refresh];else (void)[s takeLater];return;}
 if([k isEqual:@"stop"]){[s cancel];return;}
 if([k isEqual:@"save"]){[self save];return;}
 if([k isEqual:@"share"]&&s.file){
  UIActivityViewController *sheet=[[UIActivityViewController alloc]initWithActivityItems:@[s.file] applicationActivities:nil];UITableViewCell *c=[v cellForRowAtIndexPath:p];
  sheet.popoverPresentationController.sourceView=c?:self.view;sheet.popoverPresentationController.sourceRect=c?c.bounds:CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);[self presentViewController:sheet animated:YES completion:nil];return;
 }
 if([k isEqual:@"delete"])TIOConfirm(self,TIOText(@"shot.delete.title"),TIOText(@"shot.delete.message"),TIOText(@"shot.delete"),YES,^{(void)[Shot() remove];});
}
@end
UIViewController *TIOGlassesShotController(void){return [[TIOGlassesShotPage alloc]initWithStyle:UITableViewStyleInsetGrouped];}
#if TIO_UI_PREVIEW
extern TIOGlassesShot *TIOGlassesShotFixture(NSString *name);   /* preview/GlassesShotFixtures.m */
UIViewController *TIOGlassesShotPreviewController(NSString *fixture){
 Canned=TIOGlassesShotFixture(fixture);if(!Canned)return nil;Canned.changed=^{Changed();};
 return TIOGlassesShotController();
}
#endif
