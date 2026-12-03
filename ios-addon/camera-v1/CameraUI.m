#import "CameraUI.h"
#import "TIOLanguage.h"
#import "CameraLink.h"
#import "CameraImage.h"
#import "CameraCapture.h"
#include "CameraProfiles.h"
#import "camera.h"
#import "../ProtocolContext.h"
#import "../ExperimentalOTAFlash.h"
#import "../DisplayPhoneUI.h"
#import "../ResearchUI.h"
#import "../TIODesign.h"
#import "../TIOKit.h"
#import "../TIOConfirm.h"
#import "../AppPresence.h"
#import <AVFoundation/AVFoundation.h>
#import <Photos/Photos.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>
#import <objc/message.h>
#include <stdatomic.h>
#include <math.h>
extern BOOL TDPPhoneAutomaticIdle(void);
_Static_assert(TC_PREVIEW_PROFILES==4,"one quality name per preview profile");
/* A keyed format string (TIOText checks the key, not the text, as a format). */
static NSString *Fmt(NSString *key,...){va_list a;va_start(a,key);NSString *s=[[NSString alloc]initWithFormat:TIOText(key) locale:NSLocale.currentLocale arguments:a];va_end(a);return s;}
static NSString *ZoomWord(double zoom){return [NSString stringWithFormat:@"%.1f×",zoom];}
/* Quality is named for what the user gets; the description comes from the profile table: picture size, grey levels and
 * the longest a frame may take. */
static NSString *QualityName(unsigned index){NSArray<NSString *> *names=@[TIOText(@"camera.quality.fast"),TIOText(@"camera.quality.balanced"),TIOText(@"camera.quality.sharp"),TIOText(@"camera.quality.detailed")];return names[MIN(index,TC_PREVIEW_PROFILES-1)];}
static NSString *QualityDetail(unsigned index){const TCPreviewProfile *p=tc_preview_profile(index);
 NSString *size=TIOText(p->width>=TC_WIDTH?@"camera.quality.size.full":p->width>TC_WIDTH/2?@"camera.quality.size.medium":@"camera.quality.size.small");
 return Fmt(@"camera.quality.detail",size,1u<<p->bits,p->frameSeconds);}
static NSString *CountdownName(NSInteger index){unsigned seconds[]={0,3,5,10};unsigned s=seconds[MAX(0,MIN(3,index))];return s?Fmt(@"camera.countdown.seconds",s):TIOText(@"camera.countdown.off");}
/* The help the page used to print under its controls, behind its (i) now. */
static NSString *InfoBody(void){return [@[TIOText(@"camera.info.crown"),TIOText(@"camera.info.quality"),TIOText(@"camera.info.view"),TIOText(@"camera.info.running"),TIOText(@"camera.info.privacy")] componentsJoinedByString:@"\n\n"];}
static void Title(UIButton *button,NSString *title){UIButtonConfiguration *c=button.configuration;if([c.title isEqual:title])return;c.title=title;button.configuration=c;button.accessibilityLabel=title;}
/* The viewfinder keeps the camera's preview layer at its own size whenever it is laid out. */
@interface TCViewfinder:UIView
@end
@implementation TCViewfinder
- (void)layoutSubviews{[super layoutSubviews];[CATransaction begin];[CATransaction setDisableActions:YES];
 for(CALayer *layer in self.layer.sublayers)if([layer isKindOfClass:AVCaptureVideoPreviewLayer.class])layer.frame=self.bounds;[CATransaction commit];}
@end
/* Zoom keeps its slider, inside its row: title and zoom above it, the zoom under the title at the accessibility sizes. The
 * row is one VoiceOver element that steps by 0.5; the slider itself is hidden from VoiceOver. */
@interface TCZoomCell:UITableViewCell
- (instancetype)initWithSlider:(UISlider *)slider;
- (void)refresh;
@end
@implementation TCZoomCell{UISlider *_slider;UILabel *_title,*_value;UIStackView *_line;}
- (instancetype)initWithSlider:(UISlider *)slider{
 if(!(self=[super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil]))return nil;
 _slider=slider;_title=[UILabel new];_value=[UILabel new];
 for(UILabel *l in @[_title,_value]){l.font=TIODesignFont(TIODesignTextStyleBody);l.adjustsFontForContentSizeCategory=YES;l.numberOfLines=0;}
 _value.textColor=TIODesignColor(TIODesignColorLabelSecondary);[_value setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];[_value setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 _line=[[UIStackView alloc]initWithArrangedSubviews:@[_title,_value]];_line.spacing=TIOSpace3;
 UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[_line,slider]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=TIOSpace1;stack.translatesAutoresizingMaskIntoConstraints=NO;[self.contentView addSubview:stack];
 UILayoutGuide *g=self.contentView.layoutMarginsGuide;NSLayoutConstraint *bottom=[stack.bottomAnchor constraintEqualToAnchor:g.bottomAnchor];bottom.priority=UILayoutPriorityRequired-1;
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:g.topAnchor],bottom,[stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor]]];
 slider.accessibilityElementsHidden=YES;self.selectionStyle=UITableViewCellSelectionStyleNone;self.isAccessibilityElement=YES;self.accessibilityIdentifier=@"camera-zoom";
 [self refresh];return self;
}
- (void)refresh{BOOL ax=UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
 _title.text=TIOText(@"camera.zoom");_value.text=ZoomWord(_slider.value);_title.textColor=TIODesignColor(_slider.enabled?TIODesignColorLabel:TIODesignColorLabelTertiary);
 _line.axis=ax?UILayoutConstraintAxisVertical:UILayoutConstraintAxisHorizontal;_line.spacing=ax?TIOSpace1/2:TIOSpace3;_line.alignment=ax?UIStackViewAlignmentLeading:UIStackViewAlignmentFirstBaseline;_value.textAlignment=ax?NSTextAlignmentNatural:NSTextAlignmentRight;}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];[self refresh];}
- (NSString *)accessibilityLabel{return _title.text;}
- (NSString *)accessibilityValue{return _value.text;}
- (UIAccessibilityTraits)accessibilityTraits{return UIAccessibilityTraitAdjustable|(_slider.enabled?0:UIAccessibilityTraitNotEnabled);}
- (void)step:(float)by{if(!_slider.enabled)return;float v=MAX(_slider.minimumValue,MIN(_slider.maximumValue,_slider.value+by));if(v==_slider.value)return;_slider.value=v;[_slider sendActionsForControlEvents:UIControlEventValueChanged];}
- (void)accessibilityIncrement{[self step:.5f];}
- (void)accessibilityDecrement{[self step:-.5f];}
@end
@interface TCView:UITableViewController<AVCaptureVideoDataOutputSampleBufferDelegate,AVCapturePhotoCaptureDelegate>{
 atomic_bool _wantFrames,_mailboxPending,_landscape;double _lastSample;atomic_uint _generation,_previewProfile,_formatRevision;
}
@property(nonatomic) AVCaptureSession *session;
@property(nonatomic) AVCaptureDevice *device;
@property(nonatomic) AVCapturePhotoOutput *photo;
@property(nonatomic) AVCaptureVideoDataOutput *video;
@property(nonatomic) AVCaptureVideoPreviewLayer *preview;
@property(nonatomic) dispatch_queue_t captureQueue,frameQueue;
@property(nonatomic) CIContext *ci;
@property(nonatomic) TCCameraLink *link;
@property(nonatomic) NSTimer *timer,*restartTimer;
@property(nonatomic) UILabel *status,*countLabel;
@property(nonatomic) UIView *previewBox,*top;
@property(nonatomic) UIImageView *placeholder;
@property(nonatomic) UIButton *startButton,*stopButton;   /* the one primary button (Start camera, then Take photo) and Stop */
@property(nonatomic) NSInteger delay;                     /* the countdown: 0 none, 1 3 s, 2 5 s, 3 10 s */
@property(nonatomic) UISlider *zoomSlider;
@property(nonatomic) TCZoomCell *zoomCell;
@property(nonatomic,copy) NSString *peer;
@property(nonatomic,copy) NSString *failure;
@property(nonatomic,copy) NSString *stopNote; /* why the camera stopped by itself (background, session interrupted); the button then says Start camera again */
@property(nonatomic) unsigned phase;
@property(nonatomic) BOOL wants,configured,capturing,previousIdle,configuredIdle,shutterReady;
@property(nonatomic) double countdown,reviewUntil,captureStartedAt,lastDiagnosticAt;
- (void)stop;
- (void)restartWait;
- (void)updateButtons;
- (void)setNote:(NSString *)note;
- (void)choose:(NSInteger)row;
- (NSDictionary *)counters;
@end
static TCView *Active;
static double CameraCooldown;
static NSDictionary *LastCounters;   /* the last session's counters, for Developer > Camera counters */
static void Report(NSString *event,NSError *error){
 NSDictionary *row=@{@"build":@"TCM1-PHONE-04",@"timestamp":@(NSDate.date.timeIntervalSince1970),@"event":event?:@"",
  @"photoCallbacksReady":@(TCPhotoDelegateReady(TCView.class)),@"videoCallbackReady":@([TCView instancesRespondToSelector:@selector(captureOutput:didOutputSampleBuffer:fromConnection:)]),@"error":error.localizedDescription?:@""};
 static dispatch_queue_t queue;static dispatch_once_t once;dispatch_once(&once,^{queue=dispatch_queue_create("io.turboio.camera.diagnostics",DISPATCH_QUEUE_SERIAL);});
 dispatch_sync(queue,^{@autoreleasepool{NSURL *dir=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/CameraTCM1"] isDirectory:YES];
  if([NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]){
   [dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];NSURL *file=[dir URLByAppendingPathComponent:@"last-state.json"];
   NSData *data=[NSJSONSerialization dataWithJSONObject:row options:NSJSONWritingPrettyPrinted error:nil];[data writeToURL:file options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];[NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:file.path error:nil];
  }}});
}
void TCCameraReportLoaded(void){Report(@"loaded-without-opening-camera",nil);}
static double Now(void){return NSProcessInfo.processInfo.systemUptime;}
/* Inactive is allowed: Control Center, a banner or a call only interrupt, and the preview keeps going (AppPresence.h). */
static BOOL Gate(void){return [TIOOTAFlashStatus()[@"stage"]isEqual:@0]&&TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState);}
static BOOL Send(NSData *wire,NSString *peer){
 if(!Gate()||![peer isEqual:TIOProtocolDevice()])return NO;
 id plugin=TIOProtocolPlugin();Class td=NSClassFromString(@"FlutterStandardTypedData"),mc=NSClassFromString(@"FlutterMethodCall");SEL wrap=NSSelectorFromString(@"typedDataWithBytes:"),make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
 if(!plugin||![plugin respondsToSelector:handle]||![td respondsToSelector:wrap]||![mc respondsToSelector:make])return NO;
 NSMutableDictionary *args=[TIOProtocolRoute(15)mutableCopy];if(![args[@"deviceId"]isEqual:peer])return NO;
 args[@"payload"]=((id(*)(id,SEL,id))objc_msgSend)(td,wrap,wire);
 @try{id call=((id(*)(id,SEL,id,id))objc_msgSend)(mc,make,@"rayneonet_sendMessage",args);((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[^(id r){(void)r;} copy]);return YES;}@catch(NSException *e){return NO;}
}
/* Fit entire source, never fill/crop. Black bars are encoded, so a portrait
 * phone frame remains a portrait frame within the landscape glasses viewport. */
@implementation TCView
- (instancetype)init{return [super initWithStyle:UITableViewStyleInsetGrouped];}
/* The page: the viewfinder, one primary button (Start camera, then Take photo with Stop under it), a status line, and the
 * options as rows. The help is behind (i); the frame and packet counters are on Developer > Camera counters. */
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"hub.row.camera");TIODesignStyleTable(self);
 atomic_init(&_wantFrames,false);atomic_init(&_mailboxPending,false);atomic_init(&_generation,0);atomic_init(&_formatRevision,0);
 /* A user who never chose a quality gets TC_PREVIEW_DEFAULT, the fastest; a stored choice is kept. Only a choice is stored,
  * and it is marked as one, because earlier builds stored their default on every open (tc_preview_start_profile). */
 NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;NSInteger stored=[defaults objectForKey:@"TCCameraPreviewProfile"]?[defaults integerForKey:@"TCCameraPreviewProfile"]:-1;
 unsigned profile=tc_preview_start_profile((long)stored,[defaults boolForKey:@"TCCameraPreviewProfileChosen"]);atomic_init(&_previewProfile,profile);
 atomic_init(&_landscape,[defaults boolForKey:@"TCCameraLandscape"]);
 NSNumber *saved=[defaults objectForKey:@"TCCameraDelay"];self.delay=saved?MAX(0,MIN(3,saved.integerValue)):1;
 self.captureQueue=dispatch_queue_create("io.turboio.camera.capture",DISPATCH_QUEUE_SERIAL);self.frameQueue=dispatch_queue_create("io.turboio.camera.frames",DISPATCH_QUEUE_SERIAL);self.ci=[CIContext contextWithOptions:@{kCIContextCacheIntermediates:@NO}];
 // The viewfinder is lens black in both appearances, so its symbol takes the dark appearance's grey.
 self.previewBox=[TCViewfinder new];self.previewBox.backgroundColor=TIODesignColor(TIODesignColorLensBlack);self.previewBox.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;self.previewBox.isAccessibilityElement=NO;self.previewBox.layer.cornerRadius=TIORadiusMD;self.previewBox.layer.cornerCurve=kCACornerCurveContinuous;self.previewBox.clipsToBounds=YES;
 self.placeholder=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"camera" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:40 weight:UIImageSymbolWeightRegular]]];self.placeholder.tintColor=TIODesignColor(TIODesignColorLabelTertiary);self.placeholder.isAccessibilityElement=NO;
 self.countLabel=[UILabel new];self.countLabel.font=TIODesignMonospacedDigitFontMagnified(TIODesignTextStyleLargeTitle,2,120);self.countLabel.adjustsFontSizeToFitWidth=YES;self.countLabel.adjustsFontForContentSizeCategory=YES;self.countLabel.textAlignment=NSTextAlignmentCenter;self.countLabel.textColor=TIODesignColor(TIODesignColorLensFull);self.countLabel.isAccessibilityElement=NO;self.countLabel.userInteractionEnabled=NO;
 for(UIView *v in @[self.placeholder,self.countLabel]){v.translatesAutoresizingMaskIntoConstraints=NO;[self.previewBox addSubview:v];}
 self.status=[UILabel new];self.status.numberOfLines=0;self.status.textAlignment=NSTextAlignmentCenter;self.status.textColor=TIODesignColor(TIODesignColorLabelSecondary);self.status.font=TIODesignFont(TIODesignTextStyleFootnote);self.status.adjustsFontForContentSizeCategory=YES;self.status.accessibilityTraits|=UIAccessibilityTraitUpdatesFrequently;self.status.accessibilityIdentifier=@"camera-status";self.status.text=TIOText(@"camera.hint");
 self.zoomSlider=[UISlider new];self.zoomSlider.minimumValue=1;self.zoomSlider.maximumValue=6;self.zoomSlider.value=1;self.zoomSlider.enabled=NO;self.zoomSlider.accessibilityLabel=TIOText(@"camera.zoom");self.zoomSlider.minimumTrackTintColor=TIOAccent();[self.zoomSlider.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;[self.zoomSlider addTarget:self action:@selector(zoomChanged) forControlEvents:UIControlEventValueChanged];
 self.zoomCell=[[TCZoomCell alloc]initWithSlider:self.zoomSlider];
 self.startButton=[self button:TIOText(@"camera.action.start") role:TIODesignButtonPrimary action:@selector(primaryTapped)];self.startButton.accessibilityIdentifier=@"camera-primary";
 self.stopButton=[self button:TIOText(@"camera.action.stop") role:TIODesignButtonSecondary action:@selector(stopTapped)];self.stopButton.accessibilityIdentifier=@"camera-stop";
 UIView *note=[UIView new];self.status.translatesAutoresizingMaskIntoConstraints=NO;[note addSubview:self.status];
 UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[self.previewBox,self.startButton,self.stopButton,note]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=TIOSpace3;stack.translatesAutoresizingMaskIntoConstraints=NO;
 // The header takes the grouped table's margins, so the viewfinder and the buttons line up with the Options group.
 self.top=[UIView new];self.top.preservesSuperviewLayoutMargins=YES;self.top.directionalLayoutMargins=NSDirectionalEdgeInsetsZero;[self.top addSubview:stack];UIView *box=self.previewBox;
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:self.top.topAnchor constant:TIOSpace2],[stack.bottomAnchor constraintEqualToAnchor:self.top.bottomAnchor constant:-TIOSpace1],
  [stack.leadingAnchor constraintEqualToAnchor:self.top.layoutMarginsGuide.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:self.top.layoutMarginsGuide.trailingAnchor],
  [box.heightAnchor constraintEqualToAnchor:box.widthAnchor multiplier:.75],[self.placeholder.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],[self.placeholder.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
  [self.countLabel.topAnchor constraintEqualToAnchor:box.topAnchor],[self.countLabel.bottomAnchor constraintEqualToAnchor:box.bottomAnchor],[self.countLabel.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[self.countLabel.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],
  [self.status.topAnchor constraintEqualToAnchor:note.topAnchor],[self.status.bottomAnchor constraintEqualToAnchor:note.bottomAnchor],[self.status.leadingAnchor constraintEqualToAnchor:note.leadingAnchor constant:TIOSpace4],[self.status.trailingAnchor constraintEqualToAnchor:note.trailingAnchor constant:-TIOSpace4]]];
 self.tableView.tableHeaderView=self.top;TIOAttachInfo(self,TIOText(@"camera.info.title"),InfoBody());
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(enteredBackground) name:UIApplicationDidEnterBackgroundNotification object:nil];[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interrupted:) name:AVCaptureSessionWasInterruptedNotification object:nil];[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interrupted:) name:AVCaptureSessionRuntimeErrorNotification object:nil];
 [self updateButtons];
}
- (UIButton *)button:(NSString *)title role:(TIODesignButtonRole)role action:(SEL)action{UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:title forState:UIControlStateNormal];TIODesignStyleButton(b,role);b.accessibilityLabel=title;[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;}
/* The header is a table header: it is measured again when its words or its buttons change. */
- (void)fitHeader{UIView *header=self.top;CGFloat width=self.tableView.bounds.size.width;if(!header||width<=0)return;
 CGSize size=[header systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
 if(fabs(header.frame.size.height-size.height)>.5||fabs(header.frame.size.width-width)>.5){header.frame=CGRectMake(0,0,width,size.height);self.tableView.tableHeaderView=header;}}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];[self fitHeader];}
/* The status line: what the camera or the glasses are doing, or why the camera stopped. Set on every tick, measured only
 * when the words change. */
- (void)setNote:(NSString *)note{if([self.status.text isEqual:note])return;self.status.text=note;[self fitHeader];}
/* While the camera runs (from the tap on Start camera) the primary button takes photos and Stop shows; otherwise it starts
 * the camera, and after a stop the user did not ask for it carries restartWait's words. */
- (void)updateButtons{BOOL on=self.wants;self.stopButton.hidden=!on;self.placeholder.hidden=on;
 if(on){Title(self.startButton,TIOText(@"拍照"));self.startButton.enabled=self.shutterReady;}
 else if(!self.stopNote){Title(self.startButton,TIOText(@"camera.action.start"));self.startButton.enabled=YES;}
 self.zoomSlider.enabled=on&&self.shutterReady;[self.zoomCell refresh];[self fitHeader];}
- (void)primaryTapped{if(self.wants)[self shutter];else [self startOrStop];}
- (void)stopTapped{if(self.wants)[self stop];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];if(self.stopNote&&!self.wants)[self restartWait];}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self stop];[self.restartTimer invalidate];self.restartTimer=nil;}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];[self.timer invalidate];[self.restartTimer invalidate];}
#pragma mark Options
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return 1;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return 4;}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section{return TIOText(@"camera.options");}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section{return TIOText(@"camera.options.footer");}
- (NSString *)optionValue:(NSInteger)row{
 if(row==0)return QualityName(atomic_load(&_previewProfile));
 if(row==1)return TIOText(atomic_load(&_landscape)?@"camera.view.landscape":@"camera.view.portrait");
 return CountdownName(self.delay);}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)ip{
 if(ip.row==3){[self.zoomCell refresh];return self.zoomCell;}
 UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"camera-option"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"camera-option"];
 NSArray<NSString *> *titles=@[TIOText(@"camera.quality"),TIOText(@"camera.orientation"),TIOText(@"camera.countdown")];
 TIOKitValueRow(cell,titles[ip.row],[self optionValue:ip.row]);cell.accessibilityIdentifier=@[@"camera-quality",@"camera-view",@"camera-countdown"][ip.row];return cell;}
- (BOOL)tableView:(UITableView *)tableView shouldHighlightRowAtIndexPath:(NSIndexPath *)ip{return ip.row<3;}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)ip{[tableView deselectRowAtIndexPath:ip animated:YES];if(ip.row<3)[self choose:ip.row];}
/* The choice page opens as a sheet over the page: pushing it would make this page disappear, and that stops the camera. */
- (void)choose:(NSInteger)row{
 NSMutableArray<TIOKitChoice *> *choices=[NSMutableArray new];NSInteger current;NSString *title,*footer=nil;
 if(row==0){for(unsigned i=0;i<TC_PREVIEW_PROFILES;i++)[choices addObject:[TIOKitChoice choiceWithTitle:QualityName(i) detail:QualityDetail(i)]];current=atomic_load(&_previewProfile);title=TIOText(@"camera.quality");footer=TIOText(@"camera.quality.footer");}
 else if(row==1){[choices addObject:[TIOKitChoice choiceWithTitle:TIOText(@"camera.view.portrait") detail:TIOText(@"camera.view.portrait.detail")]];[choices addObject:[TIOKitChoice choiceWithTitle:TIOText(@"camera.view.landscape") detail:TIOText(@"camera.view.landscape.detail")]];current=atomic_load(&_landscape)?1:0;title=TIOText(@"camera.orientation");}
 else{for(NSInteger i=0;i<4;i++)[choices addObject:[TIOKitChoice choiceWithTitle:CountdownName(i) detail:nil]];current=self.delay;title=TIOText(@"camera.countdown");}
 __weak TCView *weak=self;TIOKitChoiceController *page=[[TIOKitChoiceController alloc]initWithTitle:title model:[[TIOKitChoiceModel alloc]initWithChoices:choices current:current] footer:footer chose:^(NSInteger index){[weak chose:index row:row];}];
 page.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(closeChoice)];
 UINavigationController *sheet=[[UINavigationController alloc]initWithRootViewController:page];sheet.modalPresentationStyle=UIModalPresentationPageSheet;
 UISheetPresentationController *presentation=sheet.sheetPresentationController;presentation.detents=@[UISheetPresentationControllerDetent.mediumDetent,UISheetPresentationControllerDetent.largeDetent];presentation.prefersGrabberVisible=YES;presentation.preferredCornerRadius=16;
 // At the accessibility sizes half a screen holds about one option, so the sheet opens at full height.
 if(UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory))presentation.selectedDetentIdentifier=UISheetPresentationControllerDetentIdentifierLarge;
 [self presentViewController:sheet animated:YES completion:nil];}
- (void)closeChoice{[self dismissViewControllerAnimated:YES completion:nil];}
- (void)chose:(NSInteger)index row:(NSInteger)row{
 if(row==0)[self setProfile:(unsigned)MAX(0,index)];
 else if(row==1)[self setLandscape:index==1];
 else{self.delay=MAX(0,MIN(3,index));[NSUserDefaults.standardUserDefaults setInteger:self.delay forKey:@"TCCameraDelay"];}
 [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:row inSection:0]] withRowAnimation:UITableViewRowAnimationNone];}
- (void)setProfile:(unsigned)index{unsigned i=MIN(TC_PREVIEW_PROFILES-1,index);atomic_store(&_previewProfile,i);atomic_fetch_add(&_formatRevision,1);[NSUserDefaults.standardUserDefaults setInteger:i forKey:@"TCCameraPreviewProfile"];[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"TCCameraPreviewProfileChosen"];}
/* Not while a photo is being taken or counted down: the row then keeps the direction in use. */
- (void)setLandscape:(BOOL)landscape{if(self.capturing||self.countdown>0)return;
 atomic_store(&_landscape,landscape);atomic_fetch_add(&_formatRevision,1);[NSUserDefaults.standardUserDefaults setBool:landscape forKey:@"TCCameraLandscape"];
 AVCaptureVideoOrientation orientation=landscape?AVCaptureVideoOrientationLandscapeRight:AVCaptureVideoOrientationPortrait;
 if(self.preview.connection.isVideoOrientationSupported)self.preview.connection.videoOrientation=orientation;
 dispatch_async(self.captureQueue,^{if(!self.configured)return;AVCaptureConnection *vc=[self.video connectionWithMediaType:AVMediaTypeVideo],*pc=[self.photo connectionWithMediaType:AVMediaTypeVideo];if(vc.isVideoOrientationSupported)vc.videoOrientation=orientation;if(pc.isVideoOrientationSupported)pc.videoOrientation=orientation;});}
#pragma mark Camera
/* The capture session was interrupted or failed: stopped, and the primary button starts it again. */
- (void)interrupted:(NSNotification *)n{if(n.object&&n.object!=self.session)return;
 dispatch_async(dispatch_get_main_queue(),^{if(self.wants){Report(@"interrupted-and-stopped",nil);[self haltWith:TIOText(@"相机被中断或手机进入后台，已停止；请重新开启。")];}});}
/* The app really left (not Control Center or a call, which only make it inactive): nothing goes to the glasses or the
 * camera in the background, so it stops, and coming back shows that, with one tap on the primary button to start again. */
- (void)enteredBackground{if(!self.wants)return;Report(@"background-stopped",nil);[self haltWith:TIOText(@"camera.stopped.background")];}
- (void)haltWith:(NSString *)note{self.stopNote=note;[self stop];[self setNote:note];}
/* A stop the user did not ask for: from the background the close cannot reach the glasses, so they hold the camera link
 * until CameraCooldown (up to 32 s, longer if a reply was due). Until then the start would be refused, so the button is
 * off and counts down; after that it says Start camera again and one tap starts the camera. */
- (void)restartWait{double left=CameraCooldown-Now();BOOL waiting=self.stopNote&&!self.wants&&(left>0||self.link.active);
 if(!waiting){[self.restartTimer invalidate];self.restartTimer=nil;self.startButton.enabled=YES;if(self.stopNote&&!self.wants)Title(self.startButton,TIOText(@"camera.action.startAgain"));[self fitHeader];return;}
 self.startButton.enabled=NO;Title(self.startButton,self.link.active?TIOText(@"camera.action.startAgain"):Fmt(@"camera.action.startAgainIn",(unsigned)ceil(left)));[self fitHeader];   /* the longer words can take more lines */
 if(!self.restartTimer){__weak TCView *w=self;self.restartTimer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){(void)t;[w restartWait];}];[NSRunLoop.mainRunLoop addTimer:self.restartTimer forMode:NSRunLoopCommonModes];}}
- (void)startOrStop{if(self.wants){[self stop];return;}if(self.capturing){[self setNote:TIOText(@"上一张照片还在保存，请稍候。")];return;}
 if(!TCPhotoDelegateReady(self.class)){[self setNote:TIOText(@"照片处理回调未通过检查，未开启相机；请更新手机端。")];Report(@"callback-contract-rejected",nil);return;}
 if(self.stopNote&&(Now()<CameraCooldown||self.link.active)){[self restartWait];return;}   /* the glasses still hold the last link: keep the restart label */
 if(!TDPPhoneAutomaticIdle()||!Gate()||!TIOProtocolDevice().length){[self setNote:TIOText(@"请先连接眼镜、结束其他任务并退出升级保护；未启动相机。")];return;}
 /* Clear the stop note only now that the start can go ahead, so a refused tap keeps saying how to restart. */
 self.stopNote=nil;[self.restartTimer invalidate];self.restartTimer=nil;
 self.wants=YES;self.failure=nil;Active=self;unsigned gen=atomic_fetch_add(&_generation,1)+1;[self setNote:TIOText(@"正在请求相机和照片保存权限…")];[self updateButtons];
 void(^ready)(void)=^{dispatch_async(dispatch_get_main_queue(),^{if(!self.wants||atomic_load(&self->_generation)!=gen)return;[self configure];});};
 [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL ok){if(!ok){dispatch_async(dispatch_get_main_queue(),^{[self stop];[self setNote:TIOText(@"未获得相机权限，请在系统设置中开启。")];});return;}
  [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status){if(status!=PHAuthorizationStatusAuthorized&&status!=PHAuthorizationStatusLimited){dispatch_async(dispatch_get_main_queue(),^{[self stop];[self setNote:TIOText(@"需要允许保存照片后才能拍照，未启动相机。")];});return;}ready();}];}];
}
- (void)configure{
 unsigned gen=atomic_load(&_generation);dispatch_async(self.captureQueue,^{@autoreleasepool{
  if(!self.wants||gen!=atomic_load(&self->_generation))return;
  if(!self.configured){
   AVCaptureSession *session=[AVCaptureSession new];[session beginConfiguration];session.sessionPreset=AVCaptureSessionPresetPhoto;
   AVCaptureDevice *device=[AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera mediaType:AVMediaTypeVideo position:AVCaptureDevicePositionBack];NSError *error=nil;AVCaptureDeviceInput *input=device?[AVCaptureDeviceInput deviceInputWithDevice:device error:&error]:nil;
   AVCapturePhotoOutput *photo=[AVCapturePhotoOutput new];AVCaptureVideoDataOutput *video=[AVCaptureVideoDataOutput new];video.alwaysDiscardsLateVideoFrames=YES;video.videoSettings=@{(NSString *)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)};
   if(!input||![session canAddInput:input]||![session canAddOutput:photo]||![session canAddOutput:video]){[session commitConfiguration];dispatch_async(dispatch_get_main_queue(),^{[self stop];[self setNote:TIOText(@"此设备的相机配置不可用。")];});return;}
   [session addInput:input];[session addOutput:photo];[session addOutput:video];[video setSampleBufferDelegate:self queue:self.frameQueue];
   AVCaptureConnection *vc=[video connectionWithMediaType:AVMediaTypeVideo],*pc=[photo connectionWithMediaType:AVMediaTypeVideo];AVCaptureVideoOrientation orientation=atomic_load(&self->_landscape)?AVCaptureVideoOrientationLandscapeRight:AVCaptureVideoOrientationPortrait;if(vc.isVideoOrientationSupported)vc.videoOrientation=orientation;if(pc.isVideoOrientationSupported)pc.videoOrientation=orientation;
   [session commitConfiguration];self.session=session;self.device=device;self.photo=photo;self.video=video;self.configured=YES;
  }
  [self.session startRunning];dispatch_async(dispatch_get_main_queue(),^{if(!self.wants||gen!=atomic_load(&self->_generation))return;
   self.preview=[AVCaptureVideoPreviewLayer layerWithSession:self.session];self.preview.videoGravity=AVLayerVideoGravityResizeAspect;if(self.preview.connection.isVideoOrientationSupported)self.preview.connection.videoOrientation=atomic_load(&self->_landscape)?AVCaptureVideoOrientationLandscapeRight:AVCaptureVideoOrientationPortrait;[self.previewBox.layer insertSublayer:self.preview atIndex:0];[self.previewBox setNeedsLayout];
   self.zoomSlider.maximumValue=MIN(6.0,self.device.maxAvailableVideoZoomFactor);self.zoomSlider.minimumValue=MAX(1.0,self.device.minAvailableVideoZoomFactor);self.zoomSlider.value=self.device.videoZoomFactor;
   self.peer=[TIOProtocolDevice()copy];NSString *peer=self.peer;__weak TCView *weak=self;self.link=[[TCCameraLink alloc]initWithPeer:peer sender:^BOOL(NSData *d){return Send(d,peer);} clock:^double{return Now();}];
   self.link.action=^(unsigned op,uint32_t v){TCView *s=weak;if(!s||!s.wants)return;if(op==TC_SHUTTER)[s shutter];else if(op==TC_ZOOM){s.zoomSlider.value=MAX(s.zoomSlider.minimumValue,MIN(s.zoomSlider.maximumValue,s.zoomSlider.value+(v?.1:-.1)));[s zoomChanged];}else if(op==TC_CANCEL){s.countdown=0;s.phase=TC_LIVE;s.countLabel.text=@"";}else if(op==TC_EXIT)[s stop];};
   self.phase=TC_LIVE;self.previousIdle=UIApplication.sharedApplication.idleTimerDisabled;self.configuredIdle=YES;UIApplication.sharedApplication.idleTimerDisabled=YES;[self.link start];self.shutterReady=YES;[self updateButtons];
   self.timer=[NSTimer timerWithTimeInterval:.025 repeats:YES block:^(NSTimer *t){(void)t;[weak tick];}];[NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
  });
 }});
}
- (void)stop{
 if(!self.wants&&!self.link.active)return;self.wants=NO;atomic_fetch_add(&_generation,1);atomic_store(&_wantFrames,false);self.countdown=0;self.countLabel.text=@"";self.shutterReady=NO;
 if(self.link.active)CameraCooldown=Now()+32;[self.link close];if(self.configuredIdle){UIApplication.sharedApplication.idleTimerDisabled=self.previousIdle;self.configuredIdle=NO;}
 AVCaptureSession *session=self.session;dispatch_async(self.captureQueue,^{[session stopRunning];});[self.preview removeFromSuperlayer];self.preview=nil;
 if(self.link)LastCounters=[self counters];
 [self updateButtons];if(!self.link.active){[self.timer invalidate];self.timer=nil;if(Active==self)Active=nil;}
 if(self.stopNote)[self restartWait];
}
- (void)zoomChanged{[self.zoomCell refresh];
 if(!self.wants||self.capturing||self.countdown>0)return;double value=self.zoomSlider.value;AVCaptureDevice *device=self.device;
 dispatch_async(self.captureQueue,^{NSError *e=nil;if([device lockForConfiguration:&e]){CGFloat v=MAX(device.minAvailableVideoZoomFactor,MIN(device.maxAvailableVideoZoomFactor,value));[device rampToVideoZoomFactor:v withRate:3];[device unlockForConfiguration];}});
}
- (void)shutter{
 if(!self.wants||self.capturing||self.countdown>0||!self.link.ready||self.link.reviewBusy)return;self.failure=nil;unsigned durations[]={0,3,5,10};NSInteger i=self.delay;unsigned secs=durations[MAX(0,MIN(3,i))];self.countdown=Now()+secs;self.phase=TC_COUNTDOWN;if(!secs)[self takePhoto];
}
- (void)takePhoto{
 if(!self.wants||self.capturing)return;self.countdown=0;self.capturing=YES;self.captureStartedAt=Now();self.phase=TC_CAPTURING;self.countLabel.text=@"";atomic_store(&_wantFrames,false);unsigned gen=atomic_load(&_generation);
 Report(@"shutter-submit-start",nil);dispatch_async(self.captureQueue,^{if(gen!=atomic_load(&self->_generation)){dispatch_async(dispatch_get_main_queue(),^{self.capturing=NO;});return;}NSError *error=nil;
  BOOL ok=self.session.running&&TCSubmitPhoto(self.photo,self,&error);Report(ok?@"shutter-accepted":@"shutter-rejected",error);
  if(!ok)dispatch_async(dispatch_get_main_queue(),^{if(gen!=atomic_load(&self->_generation))return;[self captureFailed:error?:[NSError errorWithDomain:@"TurboIO.CameraCapture" code:4 userInfo:@{NSLocalizedDescriptionKey:TIOText(@"相机会话已停止，本次没有拍照。")}]];});});
}
- (void)captureFailed:(NSError *)error{self.capturing=NO;self.phase=TC_ERROR;self.failure=error.localizedDescription;Report(@"capture-failed",error);unsigned gen=atomic_load(&_generation);
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{if(self.wants&&gen==atomic_load(&self->_generation)&&self.phase==TC_ERROR)self.phase=TC_LIVE;});}
/* What Developer > Camera counters shows: the profile in use and the link's frame and packet counts. */
- (NSDictionary *)counters{const TCPreviewProfile *p=tc_preview_profile(atomic_load(&_previewProfile));TCCameraLink *l=self.link;
 return @{@"running":@(self.wants),@"zoom":@(self.device?self.device.videoZoomFactor:1),@"width":@(p->width),@"height":@(p->height),@"shades":@(1u<<p->bits),@"frames":@(l.frames),
  @"lastWidth":@(l.lastFrameWidth),@"lastHeight":@(l.lastFrameHeight),@"lastSeconds":@(l.lastFrameSeconds),@"lastBytes":@(l.lastFrameBytes),@"lastPackets":@(l.lastFramePackets),@"bytes":@(l.bytes),@"dropped":@(l.dropped)};}
- (void)tick{
 if(self.wants&&!TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState))[self enteredBackground];   /* a tick can come before the notification */
 if(self.wants&&(!Gate()||![self.peer isEqual:TIOProtocolDevice()])){[self.link invalidate:TIOText(@"连接或升级保护状态改变，已停止预览")];[self stop];}
 double now=Now();if(self.countdown>0){if(now>=self.countdown)[self takePhoto];else self.countLabel.text=[NSString stringWithFormat:@"%u",(unsigned)ceil(self.countdown-now)];}
 if(self.wants&&self.capturing&&now-self.captureStartedAt>20){self.failure=TIOText(@"拍摄或保存超时，已停止取景；照片仍可能完成保存，不会自动补拍。");Report(@"capture-timeout-no-retry",nil);[self stop];[self setNote:self.failure];}
 if(self.phase==TC_SAVED&&!self.link.reviewBusy){if(self.reviewUntil==0)self.reviewUntil=now+3;else if(now>self.reviewUntil){self.phase=TC_LIVE;self.reviewUntil=0;}}
 [self.link state:self.phase zoom:(unsigned)lround(self.device.videoZoomFactor*100) remaining:self.countdown>0?(unsigned)MIN(10000,ceil(MAX(0,self.countdown-now))*1000):0];[self.link tick];
 atomic_store(&_wantFrames,self.wants&&self.link.ready&&(self.phase==TC_LIVE||self.phase==TC_COUNTDOWN));
 [self setNote:self.stopNote?:self.failure?:self.link.note];
 if(self.wants&&now-self.lastDiagnosticAt>=2){self.lastDiagnosticAt=now;NSDictionary *stats=@{@"build":@"TCM1-PHONE-04",@"timestamp":@(NSDate.date.timeIntervalSince1970),@"selectedProfile":@(atomic_load(&_previewProfile)),@"phase":@(self.phase),@"landscape":@(atomic_load(&_landscape)),@"framesCommitted":@(self.link.frames),@"lastWidth":@(self.link.lastFrameWidth),@"lastHeight":@(self.link.lastFrameHeight),@"lastBits":@(self.link.lastFrameBits),@"lastFrameSeconds":@(self.link.lastFrameSeconds),@"lastFrameBytes":@(self.link.lastFrameBytes),@"lastFramePackets":@(self.link.lastFramePackets),@"dropped":@(self.link.dropped),@"capturing":@(self.capturing),@"error":self.failure?:@""};
  NSURL *dir=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/CameraTCM1"] isDirectory:YES];NSURL *file=[dir URLByAppendingPathComponent:@"performance.json"];NSData *data=[NSJSONSerialization dataWithJSONObject:stats options:NSJSONWritingPrettyPrinted error:nil];[data writeToURL:file options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];[NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:file.path error:nil];}
 if(!self.link.active){if(self.link.closedCleanly)CameraCooldown=0;else CameraCooldown=MAX(CameraCooldown,Now()+32);LastCounters=[self counters];[self setNote:self.stopNote?:self.link.note];[self stop];[self.timer invalidate];self.timer=nil;if(Active==self)Active=nil;}
}
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sample fromConnection:(AVCaptureConnection *)connection{
 (void)output;(void)connection;if(!atomic_load(&_wantFrames))return;const TCPreviewProfile *profile=tc_preview_profile(atomic_load(&_previewProfile));double now=Now();if(now-_lastSample<profile->sampleSeconds||atomic_exchange(&_mailboxPending,true))return;_lastSample=now;unsigned gen=atomic_load(&_generation),revision=atomic_load(&_formatRevision);unsigned w=profile->width,h=profile->height,bits=profile->bits;
 @autoreleasepool{CVPixelBufferRef pixels=CMSampleBufferGetImageBuffer(sample);if(!pixels){atomic_store(&_mailboxPending,false);return;}CIImage *ci=[CIImage imageWithCVPixelBuffer:pixels];CGRect extent=ci.extent;
  /* Downscale before CGImage creation: never allocate a full-resolution RGB preview. */
  CGFloat scale=MIN(w/extent.size.width,h/extent.size.height);CIImage *small=[ci imageByApplyingTransform:CGAffineTransformMakeScale(scale,scale)];CGImageRef cg=[self.ci createCGImage:small fromRect:small.extent];NSData *d=TCEncodeImage(cg,w,h,bits);if(cg)CGImageRelease(cg);if(!d){atomic_store(&_mailboxPending,false);return;}
  dispatch_async(dispatch_get_main_queue(),^{atomic_store(&self->_mailboxPending,false);if(gen==atomic_load(&self->_generation)&&revision==atomic_load(&self->_formatRevision)&&self.wants&&(self.phase==TC_LIVE||self.phase==TC_COUNTDOWN))[self.link offer:d width:w height:h bits:bits review:NO];});
 }
}
- (void)captureOutput:(AVCapturePhotoOutput *)output didFinishProcessingPhoto:(AVCapturePhoto *)photo error:(NSError *)error{
 (void)output;Report(@"photo-processing-callback",error);NSData *data=error?nil:[photo fileDataRepresentation];if(!data){dispatch_async(dispatch_get_main_queue(),^{[self captureFailed:error?:[NSError errorWithDomain:@"TurboIO.CameraCapture" code:5 userInfo:@{NSLocalizedDescriptionKey:TIOText(@"拍照失败，未生成照片。")}]];});return;}
 // Save accepted shots even if the user leaves while processing; no extra capture.
 [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{PHAssetCreationRequest *r=[PHAssetCreationRequest creationRequestForAsset];[r addResourceWithType:PHAssetResourceTypePhoto data:data options:nil];} completionHandler:^(BOOL saved,NSError *saveError){(void)saveError;
  dispatch_async(self.frameQueue,^{@autoreleasepool{CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);CGImageRef thumb=source?CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,(__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@256}):NULL;
   NSData *d=TCEncodeImage(thumb,256,144,4);if(thumb)CGImageRelease(thumb);if(source)CFRelease(source);
   dispatch_async(dispatch_get_main_queue(),^{self.capturing=NO;Report(saved?@"photo-saved":@"photo-save-failed",saveError);if(!self.wants)return;self.phase=saved?TC_SAVED:TC_ERROR;self.reviewUntil=0;
    if(saved&&d)[self.link offer:d width:256 height:144 bits:4 review:YES];else self.failure=saved?TIOText(@"原片已保存，缩略图生成失败。"):TIOText(@"保存照片失败，请检查照片权限和存储空间。");});
  }});
 }];
}
- (void)captureOutput:(AVCapturePhotoOutput *)output didFinishCaptureForResolvedSettings:(AVCaptureResolvedPhotoSettings *)settings error:(NSError *)error{
 (void)output;(void)settings;Report(@"capture-completed-callback",error);if(error)dispatch_async(dispatch_get_main_queue(),^{if(self.capturing)[self captureFailed:error];});
}
@end
UIViewController *TCCameraController(void){return Active?:[TCView new];}
BOOL TCCameraIdleForOTA(void){return Now()>=CameraCooldown&&(!Active||(!Active.wants&&!Active.link.active&&!Active.capturing));}
BOOL TCCameraRouteReply(NSDictionary *e,void(^done)(BOOL)){
 if(!TCCameraIsReply(e))return NO;void(^work)(void)=^{BOOL owned=[Active.link consume:e];if(done)done(owned||TCCameraIsReply(e));};if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);return YES;
}
/* The stock app's link events, under the names it really sends (TCCameraLinkLost): the camera's own glasses gone stops it.
 * It ends like the tick's unclean close: the glasses may still hold the camera link, so the 32 s cooldown keeps the OTA
 * idle check and Start camera waiting, and the page shows why it stopped (haltWith, then restartWait counts down). */
void TCCameraObserveConnection(NSDictionary *e){TCView *view=Active;if(!TCCameraLinkLost(e,view.peer))return;
 NSString *note=TIOText(@"蓝牙连接中断，已停止相机，不自动续拍");CameraCooldown=MAX(CameraCooldown,Now()+32);[view.link invalidate:note];[view haltWith:note];}

#pragma mark Developer > Camera counters
/* The frame and packet counters the camera page used to print under its buttons. The camera stops when its page goes, so
 * this is the last session's counts (live only while its link still closes); nil before the first since the app started. */
static NSDictionary *Counters(void){return Active.link.active?[Active counters]:LastCounters;}
@interface TCCountersPage:UITableViewController
@property(nonatomic) NSDictionary *counters;
@property(nonatomic) NSTimer *timer;
@end
@implementation TCCountersPage
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"hub.row.cameraCounters");TIODesignStyleTable(self);}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self reload];__weak TCCountersPage *weak=self;
 [self.timer invalidate];self.timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){(void)t;[weak reload];}];}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.timer invalidate];self.timer=nil;}
- (void)dealloc{[_timer invalidate];}
- (void)reload{self.counters=Counters();
 if(self.counters)self.tableView.backgroundView=nil;
 else if(!self.tableView.backgroundView){UIView *empty=TIODesignEmptyState(@"camera",TIOText(@"camera.counters.none"),TIOText(@"camera.counters.none.detail"),nil,nil),*holder=[UIView new];
  empty.translatesAutoresizingMaskIntoConstraints=NO;[holder addSubview:empty];
  [NSLayoutConstraint activateConstraints:@[[empty.centerYAnchor constraintEqualToAnchor:holder.centerYAnchor],[empty.leadingAnchor constraintEqualToAnchor:holder.leadingAnchor],[empty.trailingAnchor constraintEqualToAnchor:holder.trailingAnchor]]];
  self.tableView.backgroundView=holder;}
 [self.tableView reloadData];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return self.counters?1:0;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return 7;}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section{return TIOText([self.counters[@"running"] boolValue]?@"camera.counters.running":@"camera.counters.last");}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)ip{
 NSDictionary *c=self.counters;UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"camera-counter"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"camera-counter"];
 NSArray<NSString *> *titles=@[TIOText(@"camera.zoom"),TIOText(@"camera.quality"),TIOText(@"camera.counters.frames"),TIOText(@"camera.counters.lastFrame"),TIOText(@"camera.counters.lastSize"),TIOText(@"camera.counters.total"),TIOText(@"camera.counters.dropped")];
 NSArray<NSString *> *values=@[ZoomWord([c[@"zoom"] doubleValue]),Fmt(@"camera.counters.profile",[c[@"width"] unsignedIntValue],[c[@"height"] unsignedIntValue],[c[@"shades"] unsignedIntValue]),
  [NSString stringWithFormat:@"%lu",(unsigned long)[c[@"frames"] unsignedIntegerValue]],Fmt(@"camera.counters.lastFrame.value",[c[@"lastWidth"] unsignedIntValue],[c[@"lastHeight"] unsignedIntValue],[c[@"lastSeconds"] doubleValue]),
  Fmt(@"camera.counters.lastSize.value",[c[@"lastBytes"] doubleValue]/1024.0,(unsigned long)[c[@"lastPackets"] unsignedIntegerValue]),Fmt(@"camera.counters.total.value",[c[@"bytes"] doubleValue]/1024.0),
  [NSString stringWithFormat:@"%lu",(unsigned long)[c[@"dropped"] unsignedIntegerValue]]];
 cell.textLabel.text=titles[ip.row];cell.detailTextLabel.text=values[ip.row];cell.selectionStyle=UITableViewCellSelectionStyleNone;cell.accessibilityIdentifier=[NSString stringWithFormat:@"camera-counter-%ld",(long)ip.row];
 TIODesignStyleRow(cell);return cell;}
@end
UIViewController *TCCameraCountersController(void){return [[TCCountersPage alloc]initWithStyle:UITableViewStyleInsetGrouped];}

#if TIO_UI_PREVIEW
void TCCameraPreviewFixture(UIViewController *page,NSString *fixture){
 if(![page isKindOfClass:TCView.class])return;TCView *view=(TCView *)page;[view loadViewIfNeeded];
 if([fixture isEqual:@"running"]){view.wants=YES;view.shutterReady=YES;[view updateButtons];[view setNote:TIOText(@"眼镜取景器已连接 · 低帧率压缩预览")];}
 else if([fixture isEqual:@"stopped"]){CameraCooldown=Now()+23;view.stopNote=TIOText(@"camera.stopped.background");[view setNote:view.stopNote];[view restartWait];}
 else if([fixture isEqual:@"linklost"]){   /* the running camera, then the real observer with the event shape TCCameraLinkLost reads */
  NSString *peer=@"preview-glasses";view.peer=peer;view.link=[[TCCameraLink alloc]initWithPeer:peer sender:^BOOL(NSData *d){(void)d;return YES;} clock:^double{return Now();}];[view.link start];
  view.wants=YES;view.shutterReady=YES;Active=view;[view updateButtons];[view setNote:TIOText(@"眼镜取景器已连接 · 低帧率压缩预览")];
  TCCameraObserveConnection(@{@"eventType":@"bleStateChanged",@"device":@{@"id":peer,@"isConnected":@NO}});}
 else if([fixture isEqual:@"quality"])[view choose:0];
}
#endif
