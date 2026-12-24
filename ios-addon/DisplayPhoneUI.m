#import "camera-v1/CameraUI.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOLanguage.h"
#import "DisplayPhoneUI.h"
#import "AppBridge.h"
#import "TodoRuntime.h"
#import "MenuLayout.h"
#import "GlassesLockUI.h"
#import "FlashDump.h"
#import "FlashDumpUI.h"
#import "GlassesShell.h"
#import "GlassesShellUI.h"
#import "GlassesShot.h"
#import "GlassesShotUI.h"
#import "HeadingProbe.h"
#import "HeadingProbeUI.h"
#import "InstallerCheck.h"
#import "BatteryInfoUI.h"
#import "BoardSend.h"
#import "BoardWidgets.h"
#import "LanguageFlag.h"
#import "MediaSwitch.h"
#import "MusicPlayer.h"
#import "FocusBridge.h"
#import "MusicBridge.h"
#import "TDPhoneBridge.h"
#import "TDPhoneReply.h"
#import "DisplayPhoneSession.h"
#import "DisplayPhoneTransport.h"
#import "DisplayDiagnostics.h"
#import "DisplayNavigation.h"
#import "DisplayHUDRenderer.h"
#import "NativeNavigationUI.h"
#import "NativeNavigation.h"
#import "NavigationNotice.h"
#import "ExperimentalOTAFlash.h"
#import "display_carrier.h"
#import "ProtocolContext.h"
#if TIO_IMAGE_RX_LAB
#import "ImageUploadUI.h"
#endif
#import <objc/message.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
static TDPPhoneSession *Session;
static TDPPhoneTransport *Transport;
static TDPNavFeed *NavFeed;

// Read-only guards: do not stop any user task.
BOOL TDPPhoneCaptionInputIdle(void){return NSThread.isMainThread&&[TIOOTAFlashStatus()[@"stage"] integerValue]==0&&!Session.busy&&!Session.ready&&!NavFeed.active&&TNVPauseForOTA();}
BOOL TDPPhoneAutomaticIdle(void){
 if(!TCCameraIdleForOTA())return NO;
 if(!NSThread.isMainThread||[TIOOTAFlashStatus()[@"stage"] integerValue]!=0||

    !TFFocusIdleForOTA()||
    Session.busy||NavFeed.active||!TNVPauseForOTA()||!TDDiagnosticsPauseForOTA()||
    !TMMusicPauseForOTA()||
    TAPPhoneBridge.shared.busy||TAPPhoneBridge.shared.needsReadback||
    [TIOTodoRuntimeStatus()[@"busy"] boolValue])return NO;
 return YES;
}
// Part of the flash gate: every page is asked, whether its feature is on or off, and one that is busy refuses. The focus bridge and the music
// player are made by the question itself, so with their feature off only one that was made before is asked: one that never was has nothing
// running. The others (camera, display session, navigation, Glasses runtime, the dashboard's layout) only look at what is there.
BOOL TDPPhonePauseForOTA(void){
 if(!TCCameraIdleForOTA())return NO;
 if(!NSThread.isMainThread||!(TIOFeatureOn(TIOFeature_focus)?TFFocusIdleForOTA():TFFocusIdleForOTAIfMade())||Session.busy||NavFeed.active||!TNVPauseForOTA()||!TDDiagnosticsPauseForOTA()||!TIOBoardIdleForOTA())return NO;
 if(!(TIOFeatureOn(TIOFeature_music)?TMMusicPauseForOTA():TMMusicPauseForOTAIfMade()))return NO;
 [Session setForegroundActive:NO];return YES;
}
static NSString *Peer;
static BOOL PeerInvalidated;
static void CheckPeer(void){if(!PeerInvalidated&&Peer&&![TIOProtocolDevice() isEqual:Peer]){PeerInvalidated=YES;[Session disconnect];}}
// One of our own message formats, by its bytes alone (business 15), or an answer of stock's heading channel to our own session.
static BOOL OwnMessage(NSDictionary *event){
 if(TIOHeadingProbeIsReply(event))return YES;
 if(![event isKindOfClass:NSDictionary.class]||![event[@"eventType"] isEqual:@"messageReceived"])return NO;
 NSDictionary *m=event[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@15]||![m[@"payload"] isKindOfClass:NSData.class])return NO;
 NSData *data=m[@"payload"];TDPReply r;
 return TIOLanguageFlagIsReply(event)||TIOMenuLayoutIsReply(event)||TIOBoardIsReply(event)||TIOBoardWidgetsIsOurs(event)||TIOGlassesLockIsReply(event)||TIOBatteryIsReply(event)||TIOGlassesShotIsReply(event)||TIOFlashDumpIsReply(event)||TIOGlassesShellIsReply(event)||TFDecodeReply(event)||TDPhoneReply(event)||TMMusicReply(event,NULL)||TIOMediaIsMessage(event)||TNVDecodeReply(event,NULL)||tdp_carrier_decode(15,data.bytes,data.length,&r);
}
// With every reader on, a message of ours that none of them takes goes on to the stock app, as it always did on 1.0.21.
static BOOL AllReadersOn(void){
 const TIOFeature readers[]={TIOFeature_glassesLanguage,TIOFeature_menu,TIOFeature_board,TIOFeature_lock,TIOFeature_battery,TIOFeature_flashCopy,TIOFeature_glassesShell,TIOFeature_headingProbe,TIOFeature_screenshot,TIOFeature_focus,TIOFeature_music,TIOFeature_navigation,TIOFeature_display};
 for(unsigned i=0;i<sizeof readers/sizeof readers[0];i++)if(!TIOFeatureOn(readers[i]))return NO;
 return YES;
}
/* What the gate asks before it closes (ProtocolContext.h): does something of ours still run on the glasses, or wait for their word?
 * The checks of TDPPhonePauseForOTA, without those that keep their own lock and without the one that changes the session. */
static BOOL RunsOnGlasses(void){
 TAPPhoneBridge *apps=TIOFeatureOn(TIOFeature_apps)?TAPPhoneBridge.shared:nil;
 return (TIOFeatureOn(TIOFeature_focus)&&!TFFocusIdleForOTA())||(TIOFeatureOn(TIOFeature_navigation)&&!TNVPauseForOTA())||(TIOFeatureOn(TIOFeature_music)&&!TMMusicPauseForOTA())||apps.busy||apps.needsReadback;
}
__attribute__((constructor)) static void AskBeforeClosing(void){TIOGlassesSetBusyCheck(^BOOL{return RunsOnGlasses();});}
// The glasses' question for the map without a route, while the gate is closed: it still ends here, and only the list of map requests hears why.
static void AskWhileClosed(NSDictionary *e){
 TNReply q={.sid=1};if(!TIOFeatureOn(TIOFeature_navigation)||!TNVDecodeReply(e,&q)||q.sid||q.sequence)return;
 [NSNotificationCenter.defaultCenter postNotificationName:TIONavigationAskDroppedName object:TIOProtocolWhyAbsent(e[@"message"][@"deviceId"]?:@"")];
}
// The glasses name the song once per link, and that can come before RayNeo's first message, which opens the gate for glasses that are known.
// With glasses there that aren't known nothing is noted.
static void HeardBeforeRayNeo(NSDictionary *e){
 if(TIOFeatureOn(TIOFeature_music)&&[TIOProtocolWhyAbsent(nil) isEqual:@"no-glasses"])TIOMediaHeardEarly(e);
}
BOOL TDPPhoneConsumeEvent(NSDictionary *e){
 NSCAssert(NSThread.isMainThread,@"main only");
 // Glasses that aren't known: only the status answer is read, and the installer reading's own answers while it runs. The end of a file goes on to its owner below, or it would count as
 // under way until RayNeo is closed and keep the wizard shut.
 if(!TIOGlassesOpen()&&[e[@"eventType"] isEqual:@"messageReceived"]){AskWhileClosed(e);HeardBeforeRayNeo(e);return TDDiagnosticsConsume(e)||TIOInstallerCheckConsume(e)||OwnMessage(e);}
 // Each reader under its feature's name; Glasses runtime reads on every host. A message of a feature that is off still ends here, so
 // the stock app never sees one, but nothing of ours reacts to it: the music reader, for one, would answer it.
 BOOL display=TIOFeatureOn(TIOFeature_display),music=TIOFeatureOn(TIOFeature_music);
 if(display)CheckPeer();
 if(TIOFeatureOn(TIOFeature_glassesLanguage)&&TIOLanguageFlagConsume(e))return YES;
 if(TIOFeatureOn(TIOFeature_menu)&&TIOMenuLayoutConsume(e))return YES;
 if(TIOFeatureOn(TIOFeature_board)&&TIOBoardConsume(e))return YES;
 if((TIOFeatureOn(TIOFeature_lock)||TIOFeatureOn(TIOFeature_stayUnlocked))&&TIOGlassesLockConsume(e))return YES;
 if((TIOFeatureOn(TIOFeature_battery)||TIOFeatureOn(TIOFeature_chargeLimit))&&TIOBatteryConsume(e))return YES;
 if(TIOFeatureOn(TIOFeature_screenshot)&&TIOGlassesShotConsume(e))return YES;   // before the flash copy, whose message format it uses
 if(TIOFeatureOn(TIOFeature_flashCopy)?TIOFlashDumpConsume(e):TIOInstallerCheckConsume(e))return YES;   // the installer reading takes its own answers also without the copy page
 if(TIOFeatureOn(TIOFeature_glassesShell)&&TIOGlassesShellConsume(e))return YES;
 if(TIOFeatureOn(TIOFeature_headingProbe)&&TIOHeadingProbeConsume(e))return YES;
 if(TDDiagnosticsConsume(e))return YES;
 if(TIOFeatureOn(TIOFeature_focus)&&TFFocusConsume(e))return YES;
 if(music&&TIOMediaConsume(e))return YES;
 if(music&&TMMusicConsume(e))return YES;
 if(TIOFeatureOn(TIOFeature_navigation)&&TNVConsume(e))return YES;
 if(display&&[Session consumeEvent:e])return YES;
 return !AllReadersOn()&&OwnMessage(e);
}
BOOL TDPPhoneRouteReply(NSDictionary *event,void(^completion)(BOOL)){
 if(!OwnMessage(event))return NO;
 NSDictionary *snapshot=[event copy];void(^work)(void)=^{completion(TDPPhoneConsumeEvent(snapshot));};
 if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);return YES;
}
static BOOL Setup(void){
 if(!TNVPauseForOTA()||!TDDiagnosticsPauseForOTA()||!TMMusicPauseForOTA())return NO;
 NSString *device=TIOProtocolDevice();if(!device.length)return NO;
 if(Session&&[Peer isEqual:device]){PeerInvalidated=NO;return YES;}
 if(Session.busy)return NO; // Never discard uncertain native-file ownership.
 Peer=[device copy];PeerInvalidated=NO;NSString *pinned=Peer;
 // Separate bounded experiment spool. Preserve prior builds' uncertain files.
 NSURL *root=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/DisplayTDP1-PHONE06"] isDirectory:YES];
 Transport=[[TDPPhoneTransport alloc]initWithRoot:root device:pinned currentDevice:^{return TIOProtocolDevice();} call:^BOOL(NSString *method,NSDictionary *args,void(^result)(id)){
  if(!NSThread.isMainThread||![TIOProtocolDevice() isEqual:pinned])return NO;
  id plugin=TIOProtocolPlugin(TIOFeature_display);Class cls=NSClassFromString(@"FlutterMethodCall");SEL make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
  if(!plugin||![cls respondsToSelector:make]||![plugin respondsToSelector:handle])return NO;
  @try{id call=((id(*)(id,SEL,id,id))objc_msgSend)(cls,make,method,args);((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[result copy]);return YES;}@catch(NSException *e){return NO;}
 }];
 TDPPhoneTransport *carrier=Transport;
 Session=[[TDPPhoneSession alloc]initWithDevice:pinned clock:^{return NSProcessInfo.processInfo.systemUptime;} sender:^(NSData *p,NSString *task,TDPSubmitted done){[carrier send:p task:task submitted:done];}];return Session!=nil;
}
static UIImage *NavigationImage(BOOL left,unsigned meters){
 UIGraphicsImageRendererFormat *f=[UIGraphicsImageRendererFormat defaultFormat];f.scale=1;f.opaque=YES;
 return [[[UIGraphicsImageRenderer alloc]initWithSize:CGSizeMake(512,128) format:f] imageWithActions:^(UIGraphicsImageRendererContext *r){
  [UIColor.blackColor setFill];UIRectFill(CGRectMake(0,0,512,128));[UIColor.whiteColor setStroke];
  UIBezierPath *arrow=[UIBezierPath bezierPath];[arrow moveToPoint:CGPointMake(45,100)];[arrow addLineToPoint:CGPointMake(45,46)];[arrow addLineToPoint:CGPointMake(left?14:82,46)];[arrow moveToPoint:CGPointMake(left?30:66,30)];[arrow addLineToPoint:CGPointMake(left?14:82,46)];[arrow addLineToPoint:CGPointMake(left?30:66,62)];arrow.lineWidth=7;arrow.lineJoinStyle=kCGLineJoinRound;[arrow stroke];
  [[NSString stringWithFormat:TIOText(@"%u 米"),meters] drawAtPoint:CGPointMake(102,5) withAttributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:42],NSForegroundColorAttributeName:UIColor.whiteColor}];
  [(left?TIOText(@"前方左转 · 测试道路"):TIOText(@"前方右转 · 测试道路")) drawAtPoint:CGPointMake(103,59) withAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:23 weight:UIFontWeightMedium],NSForegroundColorAttributeName:UIColor.whiteColor}];
  [TIOText(@"TURBO IO · 本机布局示例 7392") drawAtPoint:CGPointMake(103,100) withAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:13],NSForegroundColorAttributeName:UIColor.lightGrayColor}];
  [[UIColor colorWithWhite:0.3 alpha:1] setStroke];UIBezierPath *map=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(396,8,108,112) cornerRadius:8];map.lineWidth=2;[map stroke];
  UIBezierPath *streets=[UIBezierPath bezierPath];for(int i=0;i<3;i++){[streets moveToPoint:CGPointMake(404,30+i*30)];[streets addLineToPoint:CGPointMake(496,30+i*30)];[streets moveToPoint:CGPointMake(414+i*32,16)];[streets addLineToPoint:CGPointMake(414+i*32,111)];}streets.lineWidth=1;[streets stroke];
  [UIColor.whiteColor setStroke];UIBezierPath *route=[UIBezierPath bezierPath];[route moveToPoint:CGPointMake(445,106)];[route addLineToPoint:CGPointMake(445,60)];[route addLineToPoint:CGPointMake(left?407:491,60)];route.lineWidth=4;[route stroke];
 }];
}
static NSData *Gray(UIImage *image){
 if(!image.CGImage)return nil;NSMutableData *p=[NSMutableData dataWithLength:TDP_PIXELS];CGColorSpaceRef cs=CGColorSpaceCreateDeviceGray();
 CGContextRef ctx=CGBitmapContextCreate(p.mutableBytes,512,128,8,512,cs,kCGImageAlphaNone);CGColorSpaceRelease(cs);if(!ctx)return nil;
 CGContextDrawImage(ctx,CGRectMake(0,0,512,128),image.CGImage);CGContextRelease(ctx);return p;
}
static UIImage *GrayPreview(NSData *data){
 if(data.length!=TDP_PIXELS)return nil;CGColorSpaceRef color=CGColorSpaceCreateDeviceGray();CGDataProviderRef provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
 CGImageRef im=CGImageCreate(512,128,8,8,512,color,kCGImageAlphaNone,provider,NULL,false,kCGRenderingIntentDefault);UIImage *image=im?[UIImage imageWithCGImage:im]:nil;
 if(im)CGImageRelease(im);CGDataProviderRelease(provider);CGColorSpaceRelease(color);return image;
}
static void SaveNavStatus(void){
 if(!NavFeed)return;NSMutableDictionary *d=[NavFeed.status mutableCopy];d[@"build"]=@"NAVIGATION-PHONE-01";d[@"timestamp"]=@(NSDate.date.timeIntervalSince1970);
 NSString *path=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/display-navigation-status.json"];
 [[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingSortedKeys error:nil] writeToFile:path options:NSDataWritingAtomic error:nil];[NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:path error:nil];
}
// No check that the app is in front: only the navigation service calls these two, during a trip, and it decides whether a START may
// go out behind a lock or another app (NavigationService.m, -mayStartGlasses).
BOOL TDPPhoneNavigationStart(NSDictionary *frame){
 if(NavFeed.active||Session.busy)return NO;
 [Session setForegroundActive:NO];return TNVStart(frame);
}
BOOL TDPPhoneNavigationCanStart(void){return !NavFeed.active&&!Session.busy&&TNVCanStart();}
NSString *TDPPhoneNavigationRefusal(void){
 if([TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue])return @"firmware-update";
 NSString *away=TIOProtocolWhyAbsent(nil);if(away)return away;
 if(NavFeed.active||Session.busy)return @"display-busy";
 if(!TMMusicPauseForOTA())return @"music-page";
 NSDictionary *s=TNVStatus();
 return [s[@"active"] boolValue]||([s[@"busy"] boolValue]&&![s[@"fileAbandoned"] boolValue])?@"session-busy":@"phone-refused";
}
void TDPPhoneNavigationOffer(NSDictionary *frame){TNVOffer(frame);}
void TDPPhoneNavigationPump(void){TNVPump();}
void TDPPhoneNavigationStop(void){TNVStop();}
NSDictionary *TDPPhoneNavigationStatus(void){return TNVStatus();}
@interface TDPPhonePage:UITableViewController<UIDocumentPickerDelegate>
@property(nonatomic,strong) UIImage *preview;
@property(nonatomic,strong) NSData *pixels;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,copy) NSString *note;
@property(nonatomic) BOOL visible,loading,left;
@property(nonatomic) BOOL refreshPending;
@property(nonatomic) NSTimeInterval lastRefresh;
@property(nonatomic) unsigned meters;
@end
@implementation TDPPhonePage
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.displayPhone");self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=76;
 TDPDiagConfigure([NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/display-phone-diagnostics.json"]]);
 self.note=TIOText(@"保留TDP1传图测试。先在眼镜进入Cuckoo Display SID页面，再查询。原生导航请从导航页开启。本包的TNV1升级需另行明确授权，默认锁定。");
 self.meters=80;self.preview=NavigationImage(NO,self.meters);self.pixels=Gray(self.preview);
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(suspend) name:UIApplicationWillResignActiveNotification object:nil];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resume) name:UIApplicationDidBecomeActiveNotification object:nil];
 __weak typeof(self) weak=self;
 self.timer=[NSTimer scheduledTimerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t){
  TDPPhonePage *s=weak;if(!s)return;
  CheckPeer();[Session tick];[s refreshStatusIfDue];
 }];
 [self bind];
}
- (void)bind{__weak typeof(self) weak=self;Session.changed=^{TDPPhonePage *s=weak;if(!s)return;s.note=Session.state;s.refreshPending=YES;[s refreshStatusIfDue];};}
- (void)refreshStatusIfDue {
 if(!self.refreshPending)return;
 NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 if(Session.busy&&now-self.lastRefresh<0.25)return;
 self.refreshPending=NO;self.lastRefresh=now;[self.tableView reloadData];[self saveStatus];
}
- (void)viewDidAppear:(BOOL)animated{[super viewDidAppear:animated];self.visible=YES;[self resume];[self saveStatus];}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];self.visible=NO;[self suspend];}
- (void)suspend{[Session setForegroundActive:NO];}
- (void)resume{if(self.visible&&UIApplication.sharedApplication.applicationState==UIApplicationStateActive)[Session setForegroundActive:YES];}
- (void)dealloc{[_timer invalidate];[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)saveStatus{
 NSString *root=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon"];
 [NSFileManager.defaultManager createDirectoryAtPath:root withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
 NSDictionary *d=@{@"build":@"NAVIGATION-PHONE-01",@"timestamp":@(NSDate.date.timeIntervalSince1970),@"pid":@(NSProcessInfo.processInfo.processIdentifier),@"otaStage":TIOOTAFlashStatus()[@"stage"]?:@0,@"state":Session.state?:@"not_queried",@"ready":@(Session.ready),@"busy":@(Session.busy),@"sid":@(Session.sessionID),@"revision":@(Session.revision),@"chunks":@(Session.completedChunks),@"frameActive":@(Session.frameActive),@"frameElapsed":@(Session.frameElapsed),@"deltaActive":@(Session.deltaActive),@"deltaTotal":@(Session.deltaTotal),@"deltaCompleted":@(Session.completedRects),@"deltaElapsed":@(Session.deltaElapsed),@"pixelBaseline":@(Session.hasPixelBaseline),@"firmwareDetection":@"query-reply-only",@"physicalDisplayVerified":@NO};
 NSString *path=[root stringByAppendingPathComponent:@"display-phone-status.json"];
 [[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingSortedKeys error:nil] writeToFile:path options:NSDataWritingAtomic error:nil];
 [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:path error:nil];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return 4;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{
#if TIO_IMAGE_RX_LAB
 return s==0?2:s==1?4:s==2?3:4;
#else
 return s==0?2:s==1?4:s==2?2:4;
#endif
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return @[TIOText(@"连接与能力 · 必须真实回执"),TIOText(@"手机绘图 · 不改变眼镜固件"),TIOText(@"测试与退出"),TIOText(@"低延迟实验 · 只传变化区域")][s];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.textLabel.numberOfLines=c.detailTextLabel.numberOfLines=0;c.detailTextLabel.textColor=UIColor.secondaryLabelColor;
 if(ip.section==0){c.textLabel.text=ip.row?TIOText(@"1 · 查询眼镜 SID"):TIOText(@"DISPLAY PHONE 06 · 诊断");c.detailTextLabel.text=ip.row?TIOText(@"先在眼镜进入 Cuckoo Display SID 页面。只查询一次，5秒无匹配回执停止；不根据旧提示猜测固件版本。"):self.note;c.imageView.image=[UIImage systemImageNamed:ip.row?@"antenna.radiowaves.left.and.right":@"checkmark.shield"];}
 if(ip.section==1){NSArray *titles=@[TIOText(@"导航布局 · 本机预览"),TIOText(@"切换左转 / 右转示例"),TIOText(@"从文件选择 PNG / JPEG / HEIC"),TIOText(@"2 · 发送完整画布（64 KiB）")];c.textLabel.text=titles[ip.row];
  if(ip.row==0){
   c.textLabel.text=nil;c.detailTextLabel.text=nil;UIImageView *v=[[UIImageView alloc]initWithImage:self.preview];v.contentMode=UIViewContentModeScaleAspectFit;v.backgroundColor=TIODesignColor(TIODesignColorLensBlack);v.layer.cornerRadius=10;v.clipsToBounds=YES;
   UILabel *label=[UILabel new];label.text=TIOText(@"512×128 灰度 · 手机布局预览\n箭头 / 距离 / 路名 / 示意小地图\n不是实时导航，也不是眼镜截图");label.numberOfLines=0;label.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];label.textColor=UIColor.secondaryLabelColor;
   UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[v,label]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;[c.contentView addSubview:stack];
   [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:16],[stack.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-16],[stack.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:16],[stack.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-16],[v.heightAnchor constraintEqualToAnchor:v.widthAnchor multiplier:0.25]]];
  }
  else if(ip.row==3)c.detailTextLabel.text=TIOText(@"单帧139块；此前真机约20秒。完整校验后才换画面，25秒未完成停止。首次发送后建立局部更新基线。");
  else c.detailTextLabel.text=self.loading?TIOText(@"正在本机解码…"):TIOText(@"只修改手机预览，不自动发送");
 }
 if(ip.section==2){
  c.textLabel.text=@[TIOText(@"3 · 发送 20×20 测试标记"),TIOText(@"关闭眼镜测试页")
#if TIO_IMAGE_RX_LAB
  ,TIOText(@"返回 N8W 旧版传图")
#endif
  ][ip.row];
  c.detailTextLabel.text=ip.row==0?Session.state?:TIOText(@"尚未查询"):
#if TIO_IMAGE_RX_LAB
  ip.row==1?TIOText(@"需要会话有效且无在途任务；退出手机页会停止续租，不保证镜片立即关闭"):TIOText(@"保留 FIX 01，使用人工 SID；无需新固件");
#else
  TIOText(@"需要会话有效且无在途任务；退出手机页会停止续租，不保证镜片立即关闭");
#endif
 }
 if(ip.section==3){
  c.textLabel.text=@[TIOText(@"4 · 距离 80 / 60 米切换并局部发送"),TIOText(@"5 · 左右转切换并局部发送"),TIOText(@"6 · 重发同图（应为零传输）"),TIOText(@"像素基线与局部传输状态")][ip.row];
  c.detailTextLabel.text=ip.row==3?[NSString stringWithFormat:TIOText(@"基线%@ · %lu/%lu块 · %.2f秒\n%@"),Session.hasPixelBaseline?TIOText(@"已确认"):TIOText(@"无效"),(unsigned long)Session.completedRects,(unsigned long)Session.deltaTotal,Session.deltaElapsed,Session.state?:TIOText(@"未查询")]:TIOText(@"先成功发送一次完整导航示例图，再点本项。只发送差异，最多32块；不是实时导航，不自动连续发送。");
 }
 BOOL action=!(ip.section==0&&ip.row==0)&&!(ip.section==1&&ip.row==0)&&!(ip.section==3&&ip.row==3);if(action){c.textLabel.textColor=TIODesignColor(TIODesignColorAccent);c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;}return c;
}
- (void)result:(BOOL)ok {if(!ok){self.note=Session.state?:TIOText(@"未发送：请先连接并进入眼镜 咕咕显示 页面，再查询 SID。");[self.tableView reloadData];} [self saveStatus];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];if(self.loading)return;
 if(p.section==0&&p.row==1){if(!Setup()){self.note=TIOText(@"没有当前官方连接，或旧任务结果未知。请在官方设备页确认连接，不会创建第二个蓝牙连接。");[t reloadData];return;}[self bind];[self resume];[self result:[Session query]];}
 if(p.section==1&&p.row==1){self.left=!self.left;self.preview=NavigationImage(self.left,self.meters);self.pixels=Gray(self.preview);[t reloadData];}
 if(p.section==1&&p.row==2){UIDocumentPickerViewController *c=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[UTTypePNG,UTTypeJPEG,UTTypeHEIC] asCopy:YES];c.delegate=self;[self presentViewController:c animated:YES completion:nil];}
 if(p.section==1&&p.row==3){if(!Session.ready||Session.busy){[self result:NO];return;}
  __weak typeof(self) weak=self;TIOConfirm(self,TIOText(@"common.ui.displayPhone.send.title"),TIOText(@"common.ui.displayPhone.send.message"),TIOText(@"common.ui.displayPhone.send.action"),NO,^{[weak result:[Session sendFrame:weak.pixels]];});
 }
 if(p.section==2&&p.row==0)[self result:[Session sendTestRect]];
 if(p.section==2&&p.row==1)[self result:[Session closePage]];
#if TIO_IMAGE_RX_LAB
 if(p.section==2&&p.row==2)[self.navigationController pushViewController:TIOImageUploadLabController() animated:YES];
#endif
 if(p.section==3&&p.row<3){
  BOOL left=p.row==1?!self.left:self.left;unsigned meters=p.row==0?(self.meters==80?60:80):self.meters;
  UIImage *preview=p.row==2?self.preview:NavigationImage(left,meters);NSData *pixels=p.row==2?self.pixels:Gray(preview);
  BOOL ok=[Session sendChangedPixels:pixels];if(ok){self.left=left;self.meters=meters;self.preview=preview;self.pixels=pixels;[t reloadData];}[self result:ok];
 }
}
- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls{
 NSURL *url=urls.firstObject;if(!url)return;self.loading=YES;[self.tableView reloadData];
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  BOOL scoped=[url startAccessingSecurityScopedResource];UIImage *im=nil;NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
  if([attrs[NSFileType] isEqual:NSFileTypeRegular]&&[attrs[NSFileSize] unsignedLongLongValue]<=20*1024*1024){
   CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)url,(__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache:@NO});
   if(src){CFStringRef type=CGImageSourceGetType(src);BOOL allowed=type&&(CFEqual(type,CFSTR("public.png"))||CFEqual(type,CFSTR("public.jpeg"))||CFEqual(type,CFSTR("public.heic")));
    NSDictionary *props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));uint64_t w=[props[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedLongLongValue],h=[props[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedLongLongValue];
    if(allowed&&w&&h&&w<=16000000&&h<=16000000&&w<=16000000/h&&CGImageSourceGetCount(src)==1){
     CGImageRef thumb=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,(__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@512});
     if(thumb){UIImage *small=[UIImage imageWithCGImage:thumb];UIGraphicsImageRendererFormat *f=[UIGraphicsImageRendererFormat defaultFormat];f.scale=1;f.opaque=YES;
      im=[[[UIGraphicsImageRenderer alloc]initWithSize:CGSizeMake(512,128) format:f] imageWithActions:^(UIGraphicsImageRendererContext *r){[TIODesignColor(TIODesignColorLensBlack) setFill];UIRectFill(CGRectMake(0,0,512,128));CGFloat s=MIN(512/small.size.width,128/small.size.height);[small drawInRect:CGRectMake((512-small.size.width*s)/2,(128-small.size.height*s)/2,small.size.width*s,small.size.height*s)];}];CGImageRelease(thumb);
     }
    }CFRelease(src);
   }
  }
  if(scoped)[url stopAccessingSecurityScopedResource];NSData *gray=Gray(im);
  dispatch_async(dispatch_get_main_queue(),^{self.loading=NO;if(gray){self.preview=GrayPreview(gray);self.pixels=gray;self.note=TIOText(@"已本机缩图，没有发送。");}else self.note=TIOText(@"文件不可用或超限：请先在文件 App 下载到本机，限单帧 PNG/JPEG/HEIC、16MP/20MiB。");[self.tableView reloadData];});
 });
}
@end
UIViewController *TDPPhoneController(void){return [[TDPPhonePage alloc]initWithStyle:UITableViewStyleInsetGrouped];}
