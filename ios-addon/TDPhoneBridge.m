#import "TDPhoneBridge.h"
#import "TDPhoneUI.h"
#import "TDPhoneReply.h"
#import "TIOGlassesFileTransport.h"
#import "ProtocolContext.h"
#import "GlassesKnown.h"
#import "FeatureList.h"
#import "ExperimentalOTAFlash.h"
#import "command.h"
#import "MusicBridge.h"
#import "NativeNavigation.h"
#import "MenuLayout.h"
#import "MediaSwitch.h"
#import "TIOLanguage.h"
#import <objc/message.h>
@interface TDDriver:NSObject
@property(nonatomic,strong) TDPhoneStore *store;
@property(nonatomic,strong) TDPhoneRun *run;
@property(nonatomic,strong) TDRuntimeSession *runtime;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) id backgroundObserver,foregroundObserver,linkObserver,lostObserver;
@property(nonatomic,copy) NSDictionary *lastMusic,*lastNavigation;
@property(nonatomic,strong) TIOGlassesFileTransport *transport;
@property(nonatomic,copy) NSString *peer,*task,*nativeTask;
@property(nonatomic,strong) NSMutableArray *early;
@property(nonatomic) uint32_t sid;
@property(nonatomic) BOOL pendingStop,wasKnown;   // wasKnown: before the last status question ended
- (BOOL)send:(TDCommand)q;
- (BOOL)start:(uint32_t)s lease:(uint32_t)lease;
- (void)stop;
- (BOOL)consume:(NSDictionary *)e;
@end
/* What may go to the glasses: every valid command where calibration and collection are on and the glasses are known, only the status
 * question elsewhere. */
static BOOL Tools(void){return TIOFeatureOn(TIOFeature_runtimeTools)&&TIOGlassesOpen();}
static BOOL Passes(NSData *packet){TDCommand q;return Tools()?td_command_decode(packet.bytes,packet.length,&q):TDStatusQuestion(packet);}
static void SilentChanged(void);
static void(^Told)(NSString *,TDStatusEnding,BOOL);
void TDGlassesSetEnded(void(^ended)(NSString *pair,TDStatusEnding ending,BOOL tapped)){Told=[ended copy];}
@implementation TDDriver
- (instancetype)init{if((self=[super init])){
 _peer=[TIOProtocolConnectedDevice() copy]?:@"";_store=[[TDPhoneStore alloc]initWithDevice:_peer];NSString *peer=_peer;
 NSURL *root=[NSURL fileURLWithPath:[NSHomeDirectory()stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/DiagnosticsTDG1"]];
 _transport=[[TIOGlassesFileTransport alloc]initWithRoot:root device:peer currentDevice:^{return TIOProtocolConnectedDevice();} call:^BOOL(NSString *method,NSDictionary *args,void(^done)(id)){
  if(!peer.length||![peer isEqual:TIOProtocolConnectedDevice()]||[TIOOTAFlashStatus()[@"stage"]unsignedIntegerValue]!=0)return NO;
  id plugin=TIOProtocolStatusPlugin();Class cls=NSClassFromString(@"FlutterMethodCall");SEL make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
  if(!plugin||![cls respondsToSelector:make]||![plugin respondsToSelector:handle])return NO;
  @try{id c=((id(*)(id,SEL,id,id))objc_msgSend)(cls,make,method,args);((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,c,[done copy]);return YES;}@catch(NSException *e){return NO;}
 } fileName:@"turbo-diagnostics.tdg" validator:^BOOL(NSData *d){return Passes(d);}];
 __weak typeof(self) weak=self;
 NSURL *reports=[NSURL fileURLWithPath:[NSHomeDirectory()stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/DiagnosticsReports-v2"] isDirectory:YES];
 _run=[[TDPhoneRun alloc]initWithStore:_store root:reports clock:^{return NSProcessInfo.processInfo.systemUptime;} sendStart:^BOOL(uint32_t sid,uint32_t lease){return [weak start:sid lease:lease];} sendStop:^{[weak stop];}];
 _runtime=[[TDRuntimeSession alloc]initWithPeer:^{return TIOProtocolConnectedDevice();} allowed:^BOOL{return UIApplication.sharedApplication.applicationState==UIApplicationStateActive&&[TIOOTAFlashStatus()[@"stage"]unsignedIntegerValue]==0;} clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(TDCommand q){return [weak send:q];}];
 _runtime.open=^BOOL{return TIOGlassesOpen();};
 /* What the memory of known glasses learns from a question; the other endings tell it nothing. */
 _runtime.ended=^(TDStatusEnding ending,NSString *build,BOOL tapped){
  if(Told)Told(peer,ending,tapped);   /* first: the wizard wants to know whether the glasses were known */
  if(!TIOHostAsksFirst())return;
  weak.wasKnown=[TIOGlassesKnown.shared known:peer];
  if(ending==TDStatusAnswered&&build)[TIOGlassesKnown.shared answered:peer build:build tapped:tapped linkSeen:TIOProtocolLinkState()!=TIOProtocolLinkUnknown];
  else if(ending==TDStatusSilent)[TIOGlassesKnown.shared silent:peer tapped:tapped];
 };
 _runtime.silentChanged=^{SilentChanged();};
 _timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){(void)timer;TDDriver *s=weak;if(!s)return;if(s.run.active&&(![s.peer isEqual:TIOProtocolConnectedDevice()]||!Tools()))[s.run stop:@"peer_context_changed"];[s.run poll];[s.runtime poll];}];
 _backgroundObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak.run event:@"app_background" fields:@{}];[weak.run checkpoint];[weak.runtime invalidate];}];
 _foregroundObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak.run poll];[weak.runtime poll];[weak.run event:@"app_foreground" fields:@{}];[weak.run checkpoint];}];
 _linkObserver=[NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak.runtime linkChanged:TIOProtocolLinkState()==TIOProtocolLinkDown];}];
 /* That one is about all glasses together: while others are up it says nothing when these go. */
 _lostObserver=[NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){TDDriver *s=weak;if([s.peer isEqual:n.object])[s.runtime linkChanged:YES];}];
 }return self;}
- (void)dealloc{[_timer invalidate];if(_linkObserver)[NSNotificationCenter.defaultCenter removeObserver:_linkObserver];if(_lostObserver)[NSNotificationCenter.defaultCenter removeObserver:_lostObserver];if(_backgroundObserver)[NSNotificationCenter.defaultCenter removeObserver:_backgroundObserver];if(_foregroundObserver)[NSNotificationCenter.defaultCenter removeObserver:_foregroundObserver];}
- (BOOL)send:(TDCommand)q{
 if(self.task||![self.peer isEqual:TIOProtocolConnectedDevice()]||[TIOOTAFlashStatus()[@"stage"]unsignedIntegerValue]!=0)return NO;
 uint8_t raw[24];if(!td_command_encode(q,raw,24))return NO;
 if(!Passes([NSData dataWithBytes:raw length:24]))return NO;   // before anything is marked as under way: a file never sent must not hold the wizard
 NSString *task=NSUUID.UUID.UUIDString;self.task=task;self.nativeTask=nil;self.early=[NSMutableArray new];[self.runtime fileStarted];__weak typeof(self) weak=self;
 [self.transport send:[NSData dataWithBytes:raw length:24] task:task submitted:^(BOOL ok,NSString *native){TDDriver *s=weak;if(!s||![s.task isEqual:task])return;
  [s.run event:@"file_submitted" fields:@{@"success":@(ok)}];
  if(!ok){[s.runtime fileNotAccepted];[s.run stop:@"submit_failed"];return;} // uncertain native ownership: keep file and block new transfers
  s.nativeTask=native;NSArray *events=[s.early copy];[s.early removeAllObjects];for(NSDictionary *e in events)[s consume:e];
 }];return YES;
}
- (BOOL)start:(uint32_t)s lease:(uint32_t)lease{if(self.task||![self.peer isEqual:TIOProtocolConnectedDevice()]||[TIOOTAFlashStatus()[@"stage"]unsignedIntegerValue]!=0)return NO;self.sid=s;self.pendingStop=NO;self.lastMusic=self.lastNavigation=nil;return [self send:(TDCommand){TDQ_START,s,1,lease}];}
- (void)stop{if(!self.sid)return;if(self.task){self.pendingStop=YES;return;}(void)[self send:(TDCommand){TDQ_STOP,self.sid,2,0}];}
/* What an accepted answer says beside its sample: a status answer names its pair and, when the glasses know it, the language of their pages. */
static NSDictionary *Answered(NSString *peer,const TDSample *s){
 if(s->kind!=TD_STATUS)return nil;
 return s->extension_valid&TD_EXT_LANGUAGE?@{@"device":peer,@"language":@(s->language),@"language_source":@(s->language_source)}:@{@"device":peer};
}
- (BOOL)consume:(NSDictionary *)e{
 if(![e isKindOfClass:NSDictionary.class])return NO;
 NSData *raw=TDPhoneReply(e);if(raw){NSString *peer=e[@"message"][@"deviceId"];TDSample sample;BOOL accepted=td_decode(raw.bytes,raw.length,&sample)&&(sample.kind==TD_SAMPLE?[self.run receive:raw device:peer]:[self.runtime receive:raw device:peer]);if(!accepted)[self.run event:@"reply_rejected" fields:@{}];else if(sample.kind!=TD_SAMPLE)[NSNotificationCenter.defaultCenter postNotificationName:TDGlassesStatusDidChangeNotification object:nil userInfo:Answered(peer,&sample)];return YES;}
 // Passive, validated metadata only. Do not consume business replies or save titles/lyrics/roads.
 if(self.run.active&&[e[@"message"]isKindOfClass:NSDictionary.class]&&[e[@"message"][@"deviceId"]isEqual:self.peer]){
  NSDictionary *music=nil;TNReply nav={0};
  if(TMMusicReply(e,&music)){
   NSDictionary *state=@{@"event_code":music[@"event"],@"result":music[@"result"],@"active":music[@"active"],@"awake":music[@"awake"]};
   if(![state isEqual:self.lastMusic]){[self.run event:@"music_reply" fields:state];self.lastMusic=state;}
  }else if(TNVDecodeReply(e,&nav)){
   NSDictionary *state=@{@"result":@(nav.result),@"active":@(nav.active),@"awake":@(nav.awake),@"stale":@(nav.stale),@"mode":@(nav.mode)};
   if(![state isEqual:self.lastNavigation]){[self.run event:@"navigation_reply" fields:state];self.lastNavigation=state;}
  }
 }
 NSString *type=e[@"eventType"];if(![@[@"fileShareSuccess",@"fileShareFailed"]containsObject:type]||![e[@"device"]isKindOfClass:NSDictionary.class]||![e[@"device"][@"id"]isEqual:self.peer]||![e[@"role"]isEqual:@"sender"]||!self.task)return NO;
 if(!self.nativeTask){if(self.early.count<8)[self.early addObject:e];return NO;}
 if(![e[@"taskId"]isEqual:self.nativeTask]||![e[@"fileName"]isEqual:@"turbo-diagnostics.tdg"])return NO;
 [self.run event:[type isEqual:@"fileShareFailed"]?@"file_failed":@"file_finished" fields:@{}];
 if([type isEqual:@"fileShareFailed"]){[self.runtime transportFailed];[self.run stop:@"transfer_failed"];}else [self.runtime fileDelivered];
 [self.transport cleanup:self.task];self.task=self.nativeTask=nil;
 if(self.pendingStop){self.pendingStop=NO;[self stop];}self.runtime.fileBusy=self.task!=nil;return YES;
}
@end
static TDDriver *Driver;
NSString *const TDGlassesStatusDidChangeNotification=@"TDGlassesStatusDidChange",*const TDGlassesSilentDidChangeNotification=@"TDGlassesSilentDidChange";
uint32_t TDGlassesCaps(void){return Driver&&[Driver.peer isEqual:TIOProtocolDevice()]?[Driver.runtime glassesCaps]:0;}
NSString *TDGlassesBuild(void){return Driver&&[Driver.peer isEqual:TIOProtocolDevice()]?[Driver.runtime glassesBuild]:nil;}
uint32_t TDGlassesCapsAfter(double uptime){return Driver&&[Driver.peer isEqual:TIOProtocolDevice()]?[Driver.runtime glassesCapsAfter:uptime]:0;}
int TDGlassesBackupRefresh(void){return Driver&&[Driver.peer isEqual:TIOProtocolConnectedDevice()]?[Driver.runtime backupRefresh]:-1;}
NSString *TDGlassesBackupLook(void){return Driver&&[Driver.peer isEqual:TIOProtocolConnectedDevice()]?[Driver.runtime backupLook]:nil;}
NSString *TDGlassesFirmware(void){return Driver&&[Driver.peer isEqual:TIOProtocolConnectedDevice()]?[Driver.runtime glassesFirmware]:nil;}
BOOL TDGlassesReportTMG8Caps(void){return (TDGlassesCaps()&TD_CAP_MENU_CAROUSEL)!=0;}
BOOL TDGlassesReportTMG9DetentCaps(void){return (TDGlassesCaps()&TD_CAP_KNOB_DETENT)!=0;}
uint32_t TDGlassesDetent(void){return Driver&&[Driver.peer isEqual:TIOProtocolDevice()]?[Driver.runtime glassesDetent]:0;}
/* Features ask for the glasses' abilities by themselves; while none of those that do is on, only the page asks, on a tap. */
static BOOL FeaturesAsk(void){
 const TIOFeature asking[]={TIOFeature_lock,TIOFeature_stayUnlocked,TIOFeature_battery,TIOFeature_chargeLimit,TIOFeature_menu,TIOFeature_board,TIOFeature_flashCopy,TIOFeature_glassesShell,TIOFeature_screenshot,TIOFeature_music};
 for(unsigned i=0;i<sizeof asking/sizeof asking[0];i++)if(TIOFeatureOn(asking[i]))return YES;
 return NO;
}
/* The driver belongs to one pair; a file still under way keeps the old one. */
static void Follow(void){if(!Driver||(!Driver.task&&![Driver.peer isEqual:TIOProtocolConnectedDevice()])){[Driver.run stop:@"peer_context_changed"];Driver=[TDDriver new];}}
BOOL TDGlassesCapsRefresh(void){
 if(!FeaturesAsk()||!TIOGlassesOpen())return NO;
 Follow();return [Driver.runtime query];
}
TDInstall TDGlassesInstall(void){
 NSDictionary *flash=TIOOTAFlashStatus();
 switch([flash[@"stage"]unsignedIntegerValue]){case 0:return TDInstallNone;case 1:return TDInstallConfirmed;
  /* The glasses said no to the start: the gate still waits, but they won't restart (as in TIOOTAWizardSnapshot). */
  case 2:return TIOHostAsksFirst()&&TIOGlassesKnown.shared.startRefused&&![flash[@"validatedSlices"]integerValue]?TDInstallStopped:TDInstallStarted;
  default:return TDInstallStopped;}
}
TDAsked TDGlassesAsk(void){
 switch(TDGlassesInstall()){case TDInstallNone:break;case TDInstallConfirmed:return TDAskedInstallConfirmed;case TDInstallStarted:return TDAskedInstallStarted;case TDInstallStopped:return TDAskedInstallStopped;}
 if(!TIOProtocolConnectedDevice().length||TIOProtocolLinkState()==TIOProtocolLinkDown)return TDAskedNoGlasses;   /* a lost link can't tell silence from absence */
 Follow();return [Driver.runtime ask]?TDAskedOut:TDAskedNotNow;
}
BOOL TDGlassesRefused(void){return Driver&&[Driver.peer isEqual:TIOProtocolConnectedDevice()]&&Driver.runtime.refused;}
static NSString *Ours;   /* the pair that sent a message of our firmware's since it connected */
static void SilentChanged(void){dispatch_async(dispatch_get_main_queue(),^{[NSNotificationCenter.defaultCenter postNotificationName:TDGlassesSilentDidChangeNotification object:nil];});}
void TDGlassesHeard(NSDictionary *e){
 static dispatch_once_t once;dispatch_once(&once,^{[NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:nil usingBlock:^(NSNotification *n){if([Ours isEqual:n.object])Ours=nil;}];});
 NSDictionary *m=e[@"message"];id pair=m[@"deviceId"],data=m[@"payload"];
 if(![m[@"businessId"]isEqual:@15]||![pair isKindOfClass:NSString.class]||[pair isEqual:Ours]||![data isKindOfClass:NSData.class])return;
 /* By its first bytes alone: also a message that this build can't read. */
 NSData *start=[@"{\"cmd\":\"turbo_" dataUsingEncoding:NSUTF8StringEncoding];
 if([data rangeOfData:start options:0 range:NSMakeRange(0,MIN([data length],(NSUInteger)32))].location!=NSNotFound){Ours=[pair copy];SilentChanged();}
}
BOOL TDGlassesSilent(void){
 return Driver&&![Driver.peer isEqual:Ours]&&[Driver.peer isEqual:TIOProtocolConnectedDevice()]&&!TIOGlassesOpen()&&TIOProtocolLinkState()!=TIOProtocolLinkDown&&TDGlassesInstall()==TDInstallNone&&Driver.runtime.silent&&!Driver.wasKnown;
}
BOOL TDGlassesAsking(void){return Driver.runtime.pending;}
BOOL TDGlassesInstallStarted(void){return [TIOOTAFlashStatus()[@"stage"]unsignedIntegerValue]>=2;}
NSString *TDAskedText(TDAsked asked){
 switch(asked){
  case TDAskedInstallConfirmed:return TIOText(@"runtime.ask.installConfirmed");case TDAskedInstallStarted:return TIOText(@"runtime.ask.installStarted");
  case TDAskedInstallStopped:return TIOText(@"runtime.ask.installStopped");case TDAskedNoGlasses:return TIOText(@"runtime.ask.noGlasses");
  case TDAskedNotNow:return TIOText(@"runtime.ask.notNow");default:return nil;}
}
NSString *TDGlassesAskProblem(void){
 if(TIOGlassesOpen()||TDGlassesAsking())return nil;
 NSString *text=TDStatusEndingText(Driver.runtime.ending);if(text)return text;
 /* An answer that names no build is none of ours. Any other one came after a lost link, or RayNeo went on to other glasses. */
 NSString *build=Driver.runtime.status[@"identity"][@"build"];BOOL other=Driver.runtime.ending==TDStatusAnswered&&build.length&&![build stringByReplacingOccurrencesOfString:@"0" withString:@""].length;
 return other?TIOText(@"hub.ask.other"):TDStatusEndingText(TDStatusInterrupted);
}
TDRuntimeSession *TDGlassesSession(TDPhoneRun **run){if(run)*run=Driver.run;return Driver.runtime;}
@interface TDDriver (TIOCaps) @end
@implementation TDDriver (TIOCaps)
/* The menu layout link reads the glasses' capability bits from the diagnostics status; it never asks for them itself. */
+ (void)load{TIOMenuLayoutSetCapsSource(^uint32_t{return TDGlassesCaps();});TIOMediaSetCapsSource(^uint32_t(double after){return TDGlassesCapsAfter(after);},^BOOL{return TDGlassesCapsRefresh();});}
@end
UIViewController *TDDiagnosticsController(void){
 Follow();return TDPhoneController(Driver.run,Driver.runtime,!Tools());
}
BOOL TDDiagnosticsConsume(NSDictionary *e){return Driver?[Driver consume:e]:TDPhoneReply(e)!=nil;}
BOOL TDDiagnosticsPauseForOTA(void){if(!NSThread.isMainThread)return NO;return !Driver||(!Driver.task&&!Driver.run.active&&[Driver.runtime idleForOTA]);}
