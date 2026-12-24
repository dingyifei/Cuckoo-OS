// Who reads the stock app's traffic on a host without features. The real connection hook (GlassesChannelHook.m with
// MethodHookStages.h), the real router of our own formats (DisplayPhoneUI.m) and the real ProtocolContext.m, on stand-ins for the
// Flutter engine and RayNeo's bridge. Every reader of ours is a stub here that writes down that it was called.
// argv: off | on. Off: only the version read, the connection state and Glasses runtime read; a message or file in one of our own
// formats ends at the hook without any reaction; everything else reaches the stock app once and unchanged, log traffic included;
// the stock app's calls go through unchanged and none is held back. On: every reader is called.
// gate: the names are on, the glasses not known. Our own messages end at the hook and nobody reacts, only Glasses runtime reads; the end
// of a file still reaches its owner. A log request of RayNeo's that an open crash record fetch holds back is refused, and then ends
// with one made-up "failed" answer, which 1.0.21 (on) never gets. Known: every reader again. What runs on the glasses when the entry goes is noted, one case each.
#import "FeaturesOffHarness.h"
#import "GlassesChannelHook.h"
// Every header the two files import, so that each stand-in below is checked against its real declaration.
#import "A2UIProbe.h"
#import "AppBridge.h"
#import "BatteryInfoUI.h"
#import "BoardSend.h"
#import "BoardWidgets.h"
#import "Brightness.h"
#import "ClenchLab.h"
#import "DashboardCard.h"
#import "DisplayDiagnostics.h"
#import "DisplayHUDRenderer.h"
#import "DisplayNavigation.h"
#import "DisplayPhoneSession.h"
#import "DisplayPhoneTransport.h"
#import "DisplayPhoneUI.h"
#import "DownloadOnlySafety.h"
#import "EditorTransport.h"
#import "ExperimentalOTAFlash.h"
#import "ExperimentalOTAGuard.h"
#import "FlashDump.h"
#import "FlashDumpUI.h"
#import "GlassesShell.h"
#import "GlassesShellUI.h"
#import "GlassesShot.h"
#import "GlassesShotUI.h"
#import "HeadingProbe.h"
#import "HeadingProbeUI.h"
#import "FocusBridge.h"
#import "GlassesLockUI.h"
#import "GlassesLogProbe.h"
#import "GlassesLogContract.h"
#import "ImageUploadUI.h"
#import "InstallerCheck.h"
#import "LanguageFlag.h"
#import "MediaSwitch.h"
#import "MenuLayout.h"
#import "MusicBridge.h"
#import "MusicPlayer.h"
#import "NativeNavigation.h"
#import "NativeNavigationUI.h"
#import "NavigationNotice.h"
#import "NotifLedgerHook.h"
#import "RemindersRuntime.h"
#import "SubtitleHUD.h"
#import "SyslogPullUI.h"
#import "TDPhoneBridge.h"
#import "TDPhoneReply.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOLanguage.h"
#import "TodoProtocol.h"
#import "TodoRuntime.h"
#import "camera-v1/CameraUI.h"
#import "display_carrier.h"
#import <objc/runtime.h>
#import <objc/message.h>

static NSMutableArray<NSString *> *Seen;   // the readers called, in order
static void See(NSString *who){@synchronized(Seen){[Seen addObject:who];}}
static NSString *Tag(id e){id p=[e isKindOfClass:NSDictionary.class]&&[e[@"message"] isKindOfClass:NSDictionary.class]?e[@"message"][@"payload"]:nil;return [p isKindOfClass:NSData.class]?[[NSString alloc]initWithData:p encoding:NSUTF8StringEncoding]:nil;}

// ---- Our readers --------------------------------------------------------------------------------------------------------------
// A format's decoder knows its own tag; its reader writes down that it ran and takes a message with that tag.
#define FORMAT(tag,is,consume) BOOL is(NSDictionary *e){return [Tag(e) isEqual:@tag];} BOOL consume(NSDictionary *e){if(![Tag(e) isEqual:@tag])return NO;See(@tag);return YES;}
FORMAT("language",TIOLanguageFlagIsReply,TIOLanguageFlagConsume)
FORMAT("menu",TIOMenuLayoutIsReply,TIOMenuLayoutConsume)
// The dashboard's layout: its own answers, and the answer to our question for RayNeo's widget list, which one reader takes.
BOOL TIOBoardIsReply(NSDictionary *e){return [Tag(e) isEqual:@"layout"];} BOOL TIOBoardWidgetsIsOurs(NSDictionary *e){return [Tag(e) isEqual:@"our widget list"];}
BOOL TIOBoardConsume(NSDictionary *e){if(!TIOBoardIsReply(e)&&!TIOBoardWidgetsIsOurs(e))return NO;See(Tag(e));return YES;}
FORMAT("lock",TIOGlassesLockIsReply,TIOGlassesLockConsume)
FORMAT("battery",TIOBatteryIsReply,TIOBatteryConsume)
FORMAT("screenshot",TIOGlassesShotIsReply,TIOGlassesShotConsume)
// The screenshot's messages and files have the flash copy's form, so the flash copy would take them: the screenshot must be asked first.
BOOL TIOFlashDumpIsReply(NSDictionary *e){return [Tag(e) isEqual:@"flash copy"]||[Tag(e) isEqual:@"screenshot"];}
BOOL TIOFlashDumpConsume(NSDictionary *e){if(!TIOFlashDumpIsReply(e))return NO;See(@"flash copy");return YES;}
FORMAT("shell",TIOGlassesShellIsReply,TIOGlassesShellConsume)
FORMAT("heading",TIOHeadingProbeIsReply,TIOHeadingProbeConsume)
FORMAT("any-app music",TIOMediaIsMessage,TIOMediaConsume)
static NSUInteger EarlySongs;void TIOMediaHeardEarly(NSDictionary *e){CHECK(!TIOGlassesOpen());EarlySongs+=[Tag(e) isEqual:@"any-app music"];}
NSDictionary *TFDecodeReply(NSDictionary *e){return [Tag(e) isEqual:@"focus"]?e:nil;}
BOOL TFFocusConsume(NSDictionary *e){if([e[@"fileName"] isEqual:@"focus.file"]){See(@"focus file");return YES;}if(![Tag(e) isEqual:@"focus"])return NO;See(@"focus");return YES;}
NSData *TDPhoneReply(NSDictionary *e){return [Tag(e) isEqual:@"diagnostics"]?e[@"message"][@"payload"]:nil;}
BOOL TDDiagnosticsConsume(NSDictionary *e){if(![Tag(e) isEqual:@"diagnostics"])return NO;See(@"diagnostics");return YES;}
BOOL TMMusicReply(NSDictionary *e,NSDictionary **out){(void)out;return [Tag(e) isEqual:@"music"];}
BOOL TMMusicConsume(NSDictionary *e){if(![Tag(e) isEqual:@"music"])return NO;See(@"music");return YES;}
// "navigation" answers a packet, and the stub leaves out as it is; "map question" has session and sequence 0, as the glasses' question for the map without a route.
BOOL TNVDecodeReply(NSDictionary *e,TNReply *out){BOOL asks=[Tag(e) isEqual:@"map question"];if(asks&&out)out->sid=out->sequence=0;return asks||[Tag(e) isEqual:@"navigation"];}
BOOL TNVConsume(NSDictionary *e){if(![Tag(e) isEqual:@"navigation"])return NO;See(@"navigation");return YES;}
bool tdp_carrier_decode(unsigned business,const uint8_t *p,size_t n,TDPReply *r){(void)r;return business==15&&n==7&&!memcmp(p,"display",7);}
BOOL TCCameraRouteReply(NSDictionary *e,void(^done)(BOOL)){if(![Tag(e) isEqual:@"camera"])return NO;done(YES);return YES;}
void TCCameraObserveConnection(NSDictionary *e){(void)e;See(@"camera connection");}
BOOL TIOFlashDumpOwnsFile(NSDictionary *e){return [@[@"flash-copy.part",@"screenshot.part"] containsObject:e[@"fileName"]?:@""];}
BOOL TIOGlassesShotConsumeFile(NSDictionary *e){if(![e[@"fileName"] isEqual:@"screenshot.part"])return NO;See(@"screenshot file");return YES;}
BOOL TIOFlashDumpConsumeFile(NSDictionary *e){if(!TIOFlashDumpOwnsFile(e))return NO;See(@"flash copy file");return YES;}
static BOOL Reading;   // the installer reading (InstallerCheckTests.m) runs: only then it takes a reply; every dump file ends with it
BOOL TIOInstallerCheckConsume(NSDictionary *e){if(!Reading||![Tag(e) isEqual:@"flash copy"])return NO;See(@"installer reading");return YES;}
BOOL TIOInstallerCheckConsumeFile(NSDictionary *e){if(!TIOFlashDumpOwnsFile(e))return NO;See(@"installer file");return YES;}
void TIOBrightnessObserveEvent(NSDictionary *e){(void)e;See(@"brightness");}
static NSUInteger Versions,Heard;
void TDGlassesHeard(NSDictionary *e){CHECK(NSThread.isMainThread&&[e[@"message"][@"payload"] isKindOfClass:NSData.class]);Heard++;}   // on every host too: whether the glasses sent anything of ours (RemindersRuntimeTests.m)
void TIOGlassesVersionObserveEvent(NSDictionary *e){CHECK(NSThread.isMainThread);Versions++;}   // reads the version on every host, for texts and the memory of known glasses (GlassesVersionTests.m), and sends nothing
void TIOA2UIObserveEvent(NSDictionary *e){(void)e;See(@"a2ui");}
void TDCObserveEvent(NSDictionary *e){(void)e;See(@"dashboard card");}
void TCEObserveEvent(NSDictionary *e){(void)e;See(@"dashboard editor");}
void TIOBoardObserveEvent(NSDictionary *e){(void)e;See(@"widget list");}
void TAPObserveEvent(NSDictionary *e){(void)e;See(@"apps");}
void TIOSubtitleObserveEvent(NSDictionary *e){(void)e;See(@"captions");}
void TIONotifLedgerObserveEvent(NSDictionary *e){(void)e;See(@"notification counts");}
NSDate *TIONotifLedgerCountingSince(void){return nil;}
NSDictionary *TIOTodoPhysicalStatus(NSDictionary *e){(void)e;See(@"to-do status");return @{};}
void TIOTodoObservePhysical(NSDictionary *p){(void)p;}
void TIOTodoObserveSnapshotMessage(NSDictionary *a){(void)a;See(@"to-do list");}
// Reminders in the place of the RayNeo app's to-do list: Owns while its switch is on, Ours while the call in the hook is its own.
static BOOL Owns,Ours;
BOOL TIORemindersIsSending(void){return Ours;}
BOOL TIORemindersHoldCall(id call,id reply){See(@"reminders call");if(!Owns||Ours||![[call valueForKey:@"arguments"][@"businessId"] isEqual:@22])return NO;if(reply)((void(^)(id))reply)(@{@"success":@YES});return YES;}
BOOL TIORemindersConsume(NSDictionary *e){See(@"reminders");return Owns&&[e[@"message"][@"businessId"] isEqual:@22];}
void TIOA2UIObserveCall(id plugin,NSString *m,NSDictionary *a){(void)plugin;(void)m;(void)a;See(@"a2ui call");}
void TIOGlassesLogObserveCall(id plugin,NSString *m,NSDictionary *a){(void)plugin;(void)m;(void)a;See(@"crash record call");}
void TIOSyslogObserveCall(id plugin,NSString *m,NSDictionary *a){(void)plugin;(void)m;(void)a;See(@"sensor log call");}
void TIOSubtitleObserveCall(id plugin,NSString *m,NSDictionary *a){(void)plugin;(void)m;(void)a;See(@"captions call");}
void TIOLanguageFlagObserveCall(id plugin,NSString *m,NSDictionary *a){(void)plugin;(void)m;(void)a;See(@"language call");}
// A crash record fetch left open by an earlier build: it holds back the stock app's log requests and takes their answers.
static BOOL LogFetchOpen;
BOOL TIOGlassesLogBlockCall(id call){return LogFetchOpen&&[[call valueForKey:@"arguments"][@"businessId"] isEqual:@11];}
BOOL TIOGlassesLogConsumeEvent(NSDictionary *e){return LogFetchOpen&&[e[@"message"][@"businessId"] isEqual:@11];}
BOOL TIOSyslogCapturing(void){return YES;}
void TIOSyslogObserveEvent(NSDictionary *e){(void)e;See(@"sensor log");}
BOOL TIOClenchTapActive(void){return YES;}
void TIOClenchTapChannel(id c,NSUInteger n){(void)c;(void)n;See(@"clench channel");}
void TIOClenchTapEvent(NSDictionary *e,NSTimeInterval at){(void)e;(void)at;See(@"clench event");}
BOOL TIOImageUploadLabConsumeFileEvent(NSDictionary *e){(void)e;See(@"image file");return NO;}
void TDPDiagEnvelope(id e){(void)e;See(@"display diagnostics");}
void TDPDiagRecord(NSString *e,NSDictionary *v){(void)e;(void)v;}
void TDPDiagConfigure(NSURL *u){(void)u;}

// ---- The gate: it lets everything here through, and reads every message of the glasses -------------------------------------------
static NSUInteger VersionReads;
BOOL TIOOTAFlashBlockCallSnapshot(id call,NSDictionary **t){(void)call;(void)t;return NO;}
void TIOOTAFlashNoteRefused(id call){(void)call;}
id TIOStockTeleprompterForwardCall(NSDictionary *s){(void)s;return nil;}
void TIOOTAFlashObserveEvent(NSDictionary *e){(void)e;VersionReads++;}
static NSUInteger Drops;void TIOOTAFlashObserveLink(NSDictionary *e){if([e[@"eventType"] isEqual:@"bleStateChanged"]&&![e[@"device"][@"isConnected"] boolValue])Drops++;}
static int Stage;NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@(Stage)};}
void TIOOTARecordTransportHookReady(void){}
// ---- The rest of DisplayPhoneUI.m's pages, not used here ------------------------------------------------------------------------
static int Busy;   // which of these says that it is not idle (0: none)
BOOL TCCameraIdleForOTA(void){return Busy!=1;} BOOL TDDiagnosticsPauseForOTA(void){return Busy!=2;} static BOOL FocusRuns,MusicRuns,NavigationRuns,AppWaits;static NSUInteger Made;   // questions that make the page they ask
BOOL TFFocusIdleForOTA(void){Made++;return Busy!=3&&!FocusRuns;} BOOL TFFocusIdleForOTAIfMade(void){return Busy!=3;}
BOOL TMMusicPauseForOTA(void){Made++;return Busy!=4&&!MusicRuns;} BOOL TMMusicPauseForOTAIfMade(void){return Busy!=4;} BOOL TIOBoardIdleForOTA(void){return Busy!=6;} NSDictionary *TIOTodoRuntimeStatus(void){return @{};}
BOOL TNVCanStart(void){return NO;} void TNVOffer(NSDictionary *f){(void)f;} BOOL TNVPauseForOTA(void){return Busy!=5&&!NavigationRuns;} void TNVPump(void){}
static NSDictionary *Session;BOOL TNVStart(NSDictionary *f){(void)f;return NO;} NSDictionary *TNVStatus(void){return Session?:@{};} void TNVStop(void){}
UIViewController *TIOImageUploadLabController(void){return nil;}
void TIOConfirm(UIViewController *h,NSString *t,NSString *m,NSString *a,BOOL d,void(^go)(void)){}
@implementation TAPPhoneBridge
+ (instancetype)shared{static TAPPhoneBridge *b;static dispatch_once_t once;dispatch_once(&once,^{b=[TAPPhoneBridge new];});return b;}
+ (instancetype)askedForOTA{return nil;}
- (BOOL)busy{return NO;}
- (BOOL)needsReadback{return AppWaits;}
@end
@implementation TDPPhoneSession
@end
@implementation TDPPhoneTransport
@end

// ---- The stock app ---------------------------------------------------------------------------------------------------------------
static NSMutableArray *ToPlugin,*ToDart;   // what reached RayNeo's plugin and the stock app's Dart side
static NSString *DartChannel;static NSUInteger DartAtAnswer;   // the last message's channel; how many messages were there when a call was answered
static void BridgeMethod(id self,SEL cmd,id call,id result){(void)self;(void)cmd;[ToPlugin addObject:call];if(result)((void(^)(id))result)(@{@"success":@YES});}
static void EngineSend(id self,SEL cmd,NSString *channel,NSData *message,id reply){(void)self;(void)cmd;(void)reply;DartChannel=channel;[ToDart addObject:message];}
static NSMutableDictionary<NSData *,id> *Events;   // the codec's messages by their bytes
@interface FlutterStandardMethodCodec:NSObject
@end
@implementation FlutterStandardMethodCodec
+ (instancetype)sharedInstance{static id c;static dispatch_once_t once;dispatch_once(&once,^{c=[self new];});return c;}
- (id)decodeEnvelope:(NSData *)message{return Events[message];}
- (NSData *)encodeSuccessEnvelope:(id)event{NSData *message=[@"made up" dataUsingEncoding:NSUTF8StringEncoding];Events[message]=event;return message;}
@end
static id Bridge,Engine;
static NSTimeInterval Uptime;static NSTimeInterval FakeUptime(id self,SEL cmd){(void)self;(void)cmd;return Uptime;}
static void Receive(NSDictionary *event){
 static unsigned serial;NSData *message=[[NSString stringWithFormat:@"message %u",++serial] dataUsingEncoding:NSUTF8StringEncoding];Events[message]=event;
 [Seen removeAllObjects];[ToDart removeAllObjects];
 ((void(*)(id,SEL,id,id,id))objc_msgSend)(Engine,NSSelectorFromString(@"sendOnChannel:message:binaryReply:"),@"com.rayneo/rayneonet_event",message,nil);Spin(0.005);
 if(ToDart.count)CHECK(ToDart.count==1&&ToDart[0]==message);   // at most once, and the same bytes
}
static NSDictionary *Message(int business,NSString *tag){return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@(business),@"deviceId":Peer,@"payload":[FlutterStandardTypedData typedDataWithBytes:[tag dataUsingEncoding:NSUTF8StringEncoding]]}};}
static NSDictionary *File(NSString *name){return @{@"eventType":@"fileShareSuccess",@"device":@{@"id":Peer},@"role":@"sender",@"taskId":@"t",@"fileName":name};}
static id StockCall(int business){
 FlutterMethodCall *call=[FlutterMethodCall methodCallWithMethodName:@"rayneonet_sendMessage" arguments:@{@"deviceId":Peer,@"businessId":@(business),@"payload":[NSData data]}];
 [Seen removeAllObjects];[ToPlugin removeAllObjects];__block id answer=nil;
 ((void(*)(id,SEL,id,id))objc_msgSend)(Bridge,NSSelectorFromString(@"handleMethodCall:result:"),call,^(id value){answer=value;DartAtAnswer=ToDart.count;});Spin(0.005);
 if(ToPlugin.count)CHECK(ToPlugin.count==1&&ToPlugin[0]==call);return answer;
}

// The glasses' question for the map without a route while the gate is closed: nobody of ours reads it and the stock app doesn't see it, and one notice says why nothing comes of it.
static NSString *AskMap(NSString *device){
 NSMutableDictionary *e=[Message(15,@"map question") mutableCopy],*m=[e[@"message"] mutableCopy];m[@"deviceId"]=device;e[@"message"]=m;__block NSString *why=nil;
 id token=[NSNotificationCenter.defaultCenter addObserverForName:TIONavigationAskDroppedName object:nil queue:nil usingBlock:^(NSNotification *n){CHECK(!why);why=n.object;}];
 Receive(e);[NSNotificationCenter.defaultCenter removeObserver:token];CHECK(ToDart.count==0&&!TIOGlassesOpen()&&![Seen containsObject:@"navigation"]);return why;
}
// One process for each case: the note stays until the app is closed.
static void Closing(NSString *what){
 StockCall(20);Known(YES);CHECK(TIOGlassesOpen()&&!TIOGlassesBusyAtClosing());
 FocusRuns=[what isEqual:@"focus"];NavigationRuns=[what isEqual:@"navigation"];MusicRuns=[what isEqual:@"music"];AppWaits=[what isEqual:@"app"];
 Known(NO);CHECK(!TIOGlassesOpen()&&TIOGlassesBusyAtClosing()==![what isEqual:@"nothing"]);
 printf("PASS: closing with %s running: %s\n",what.UTF8String,TIOGlassesBusyAtClosing()?"noted":"no note");
}
int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2||(argc==3&&!strcmp(argv[1],"closing")));Gate=!strcmp(argv[1],"gate")||argc==3;Features=Gate||!strcmp(argv[1],"on");CHECK(Features||!strcmp(argv[1],"off"));
 Seen=[NSMutableArray new];ToPlugin=[NSMutableArray new];ToDart=[NSMutableArray new];Events=[NSMutableDictionary new];
 Class bridge=objc_allocateClassPair(NSObject.class,"rayneo_venus_sdk_plugin.RayneoNetPluginBridge",0),engine=objc_allocateClassPair(NSObject.class,"FlutterEngine",0);
 class_addMethod(bridge,NSSelectorFromString(@"handleMethodCall:result:"),(IMP)BridgeMethod,"v@:@@");class_addMethod(engine,NSSelectorFromString(@"sendOnChannel:message:binaryReply:"),(IMP)EngineSend,"v@:@@@");
 objc_registerClassPair(bridge);objc_registerClassPair(engine);CHECK(TIOInstallGlassesChannelHook());Bridge=[bridge new];Engine=[engine new];

 if(argc==3){Closing(@(argv[2]));return 0;}
 NSArray *formats=@[@"language",@"menu",@"layout",@"our widget list",@"lock",@"battery",@"flash copy",@"screenshot",@"shell",@"heading",@"focus",@"diagnostics",@"music",@"any-app music",@"navigation",@"camera"];
 if(Gate){
  CHECK([AskMap(Peer) isEqual:@"no-glasses"]&&[TDPPhoneNavigationRefusal() isEqual:@"no-glasses"]);
  // A song record before RayNeo's first message ends here too, and is noted, with music on. Once glasses are there that aren't known (all of the below), none is.
  Only=TIOFeature_navigation;Receive(Message(15,@"any-app music"));CHECK(!EarlySongs);Only=-1;Receive(Message(15,@"any-app music"));CHECK(EarlySongs==1&&ToDart.count==0&&![Seen containsObject:@"any-app music"]);
  StockCall(20);CHECK(!TIOGlassesOpen()&&!TIOProtocolDevice()&&[TIOProtocolConnectedDevice() isEqual:Peer]);
  CHECK([AskMap(Peer) isEqual:@"gate"]&&[TDPPhoneNavigationRefusal() isEqual:@"gate"]);
  Only=TIOFeature_music;CHECK(!AskMap(Peer));Only=TIOFeature_navigation;CHECK([AskMap(Peer) isEqual:@"gate"]);Only=-1;   // without navigation nothing is listed
  CHECK([AskMap(@"glasses-2") isEqual:@"other-glasses"]);StockCall(20);   // RayNeo's own context lets go of the pair at a message from another one
  __block unsigned dropped=0;id token=[NSNotificationCenter.defaultCenter addObserverForName:TIONavigationAskDroppedName object:nil queue:nil usingBlock:^(NSNotification *n){dropped++;}];
  for(NSString *tag in [formats arrayByAddingObject:@"display"]){
   Receive(Message(15,tag));CHECK(ToDart.count==0&&!TIOGlassesOpen());   // it ends here, and no message opens the gate
   for(NSString *other in formats)CHECK([Seen containsObject:other]==([other isEqual:tag]&&[tag isEqual:@"diagnostics"]));
  }
  Reading=YES;Receive(Message(15,@"flash copy"));CHECK(ToDart.count==0&&[Seen containsObject:@"installer reading"]);Reading=NO;   // the installer reading starts with the question that makes glasses known
  Receive(File(@"focus.file"));CHECK(ToDart.count==0&&[Seen containsObject:@"focus file"]);Receive(File(@"flash-copy.part"));CHECK([Seen containsObject:@"flash copy file"]);
  Receive(Message(20,@"stock"));CHECK(ToDart.count==1);Receive(Message(15,@"stock"));CHECK(ToDart.count==1);
  CHECK(!dropped&&EarlySongs==1);[NSNotificationCenter.defaultCenter removeObserver:token];   // no other message is taken for the question
  Known(YES);
  // Why a START of navigation is refused.
  CHECK([TDPPhoneNavigationRefusal() isEqual:@"phone-refused"]);Session=@{@"active":@YES};CHECK([TDPPhoneNavigationRefusal() isEqual:@"session-busy"]);
  Session=@{@"busy":@YES,@"fileAbandoned":@YES};CHECK([TDPPhoneNavigationRefusal() isEqual:@"phone-refused"]);Session=@{@"busy":@YES};CHECK([TDPPhoneNavigationRefusal() isEqual:@"session-busy"]);
  MusicRuns=YES;CHECK([TDPPhoneNavigationRefusal() isEqual:@"music-page"]);Stage=1;CHECK([TDPPhoneNavigationRefusal() isEqual:@"firmware-update"]);Stage=0;MusicRuns=NO;Session=nil;
  CHECK(TIOGlassesOpen());for(NSString *tag in formats){Receive(Message(15,tag));CHECK(ToDart.count==0&&([tag isEqual:@"camera"]||[Seen containsObject:tag]));}
  // The open fetch refuses RayNeo's log request, then its Dart side gets one failed answer for the pair, past the fetch, which would take it.
  LogFetchOpen=YES;[ToDart removeAllObjects];id answer=StockCall(11);CHECK(ToPlugin.count==0&&[answer[@"success"] isEqual:@NO]&&DartAtAnswer==0&&ToDart.count==1&&[DartChannel isEqual:@"com.rayneo/rayneonet_event"]);
  NSMutableDictionary *made=[Events[ToDart[0]] mutableCopy],*m=[made[@"message"] mutableCopy];CHECK([m[@"payload"] isKindOfClass:FlutterStandardTypedData.class]);m[@"payload"]=[m[@"payload"] data];made[@"message"]=m;
  NSDictionary *ack=TIOGlassesLogAck(made,Peer);CHECK([ack[@"status"] isEqual:@4]&&[ack[@"taskID"] isEqual:@""]&&TIOGlassesLogConsumeEvent(made));
  LogFetchOpen=NO;[ToDart removeAllObjects];StockCall(11);CHECK(ToPlugin.count==1&&ToDart.count==0);   // one that goes to the glasses gets theirs alone
  printf("PASS: gate: our messages end without a reaction, file ends reach their owner, a held log request gets one failed answer (%u checks)\n",Checks);return 0;
 }
 // 1. The stock app's calls: forwarded as they came. The connection is remembered, for Glasses runtime only when features are off.
 CHECK([StockCall(20)[@"success"] isEqual:@YES]&&ToPlugin.count==1);
 CHECK([Seen isEqual:(Features?@[@"a2ui call",@"crash record call",@"sensor log call",@"captions call",@"language call",@"reminders call"]:@[])]);
 CHECK([TIOProtocolConnectedDevice() isEqual:Peer]&&TIOProtocolStatusPlugin()==Bridge&&TIOProtocolPlugin(TIOFeature_music)==(Features?Bridge:nil));
 if(!Features)Known(YES);   // from here on it is the names that keep the readers still, not the gate
 StockCall(22);CHECK(ToPlugin.count==1&&[Seen containsObject:@"to-do list"]==Features);
 // While Reminders owns the to-do list, the stock app's to-dos stay here, answered as sent, and what the glasses say about to-dos stays
 // from it. Our own list goes out, and is not taken for the stock app's. Without the name none of it happens.
 Owns=YES;id sent=StockCall(22);CHECK(ToPlugin.count==(Features?0:1)&&[sent[@"success"] isEqual:@YES]&&![Seen containsObject:@"to-do list"]);
 Receive(Message(22,@"stock"));CHECK(ToDart.count==(Features?0:1));StockCall(21);CHECK(ToPlugin.count==1);Receive(Message(21,@"stock"));CHECK(ToDart.count==1);
 Ours=YES;StockCall(22);CHECK(ToPlugin.count==1&&![Seen containsObject:@"to-do list"]);Owns=Ours=NO;
 // A crash record fetch that an earlier build left open holds nothing back, and the answers reach the stock app.
 Receive(Message(20,@"stock"));[ToDart removeAllObjects];
 LogFetchOpen=YES;id answer=StockCall(11);CHECK(ToPlugin.count==(Features?0:1)&&[answer[@"success"] isEqual:@(!Features)]&&ToDart.count==0);   // 1.0.21 gets no made-up answer
 Receive(Message(11,@"log"));CHECK(ToDart.count==(Features?0:1));LogFetchOpen=NO;

 // 2. Every format of ours ends at the hook. With features its reader runs; without, only Glasses runtime's does.
 for(NSString *tag in formats){
  NSUInteger heard=Heard;Receive(Message(15,tag));CHECK(ToDart.count==0&&Heard==heard+1);
  if(Features){if(![tag isEqual:@"camera"])CHECK([Seen containsObject:tag]);}
  else CHECK([Seen isEqual:([tag isEqual:@"diagnostics"]?@[@"diagnostics"]:@[])]);
 }
 // An answer to our own heading session comes on stock's business 0x58 and ends here the same way; anything else there goes on.
 Receive(Message(0x58,@"heading"));CHECK(ToDart.count==0&&[Seen containsObject:@"heading"]==Features);Receive(Message(0x58,@"stock"));CHECK(ToDart.count==1&&![Seen containsObject:@"heading"]);
 // While the installer reading runs it gets its replies without features too, and nothing else of ours wakes up. With features the copy's page routes them.
 Reading=YES;for(NSString *tag in formats){Receive(Message(15,tag));CHECK(ToDart.count==0);if(!Features)CHECK([Seen isEqual:([tag isEqual:@"diagnostics"]?@[@"diagnostics"]:[tag isEqual:@"flash copy"]?@[@"installer reading"]:@[])]);else CHECK(![Seen containsObject:@"installer reading"]);}Reading=NO;
 // A display frame's answer: no page is open, so with features nobody takes it and the stock app gets it, as before.
 Receive(Message(15,@"display"));CHECK(ToDart.count==(Features?1:0));if(!Features)CHECK(Seen.count==0);

 // 3. The stock app's own messages, on our business number too, arrive once and unchanged; nobody of ours reads them when off.
 NSUInteger reads=VersionReads,versions=Versions,heard=Heard;
 for(NSNumber *business in @[@7,@9,@15,@19,@20,@22]){
  Receive(Message(business.intValue,@"stock"));CHECK(ToDart.count==1);
  if(Features)CHECK([Seen containsObject:@"a2ui"]&&[Seen containsObject:@"captions"]&&[Seen containsObject:@"to-do status"]&&[Seen containsObject:@"sensor log"]&&[Seen containsObject:@"clench event"]&&[Seen containsObject:@"display diagnostics"]);
  else CHECK(Seen.count==0);
 }
 CHECK(VersionReads-reads==6&&Versions-versions==5&&Heard-heard==6);   // the flash gate's version read sees them all, features or not, ours all but business 20

 // 4. Files. The stock app's own go on to it; a part of a flash copy ends here.
 Receive(File(@"lifelog.bin"));CHECK(ToDart.count==1);if(!Features)CHECK(Seen.count==0);else CHECK([Seen containsObject:@"apps"]&&[Seen containsObject:@"image file"]);
 Receive(File(@"flash-copy.part"));CHECK(ToDart.count==0);CHECK([Seen containsObject:@"flash copy file"]==Features&&[Seen containsObject:@"installer file"]==!Features);if(!Features)CHECK(Seen.count==1);
 Receive(File(@"screenshot.part"));CHECK(ToDart.count==0);CHECK([Seen containsObject:@"screenshot file"]==Features&&![Seen containsObject:@"flash copy file"]&&[Seen containsObject:@"installer file"]==!Features);   // a screenshot's, which with it off is still no file for the stock app

 // 5. The connection state is followed on both; the camera's own reader only with features.
 Receive(LinkEvent(NO));CHECK(TIOProtocolLinkState()==TIOProtocolLinkDown&&ToDart.count==1&&Drops==1);CHECK([Seen containsObject:@"camera connection"]==Features);
 if(!Features)CHECK(Seen.count==0);
 // A loss without a link event, through the hook: the failed file says it, and only while no firmware update was authorized. The flash gate's own
 // reader (TIOOTAFlashObserveLink) gets what it got before.
 {__block NSUInteger lost=0;id token=[NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;lost++;}];
  NSMutableDictionary *failed=[File(@"turbo-navigation.tnv") mutableCopy];failed[@"eventType"]=@"fileShareFailed";failed[@"device"]=@{@"id":Peer,@"isConnected":@NO};
  Uptime=NSProcessInfo.processInfo.systemUptime+100;Method m=class_getInstanceMethod(object_getClass(NSProcessInfo.processInfo),@selector(systemUptime));IMP real=method_setImplementation(m,(IMP)FakeUptime);
  Receive(LinkEvent(YES));CHECK(TIOProtocolLinkState()==TIOProtocolLinkUp);Uptime+=10;
  for(Stage=1;Stage<=3;Stage++){Receive(failed);CHECK(TIOProtocolLinkState()==TIOProtocolLinkUp&&!lost);}
  Stage=2;Receive(LinkEvent(NO));CHECK(TIOProtocolLinkState()==TIOProtocolLinkDown&&lost==1&&Drops==2);Uptime+=10;Receive(Message(7,@"stock"));CHECK(TIOProtocolLinkState()==TIOProtocolLinkDown);
  Receive(LinkEvent(YES));Uptime+=10;Stage=0;Receive(failed);Receive(failed);CHECK(TIOProtocolLinkState()==TIOProtocolLinkDown&&lost==2&&Drops==2);
  Uptime+=10;Receive(Message(7,@"stock"));CHECK(TIOProtocolLinkState()==TIOProtocolLinkUp&&lost==2);
  Receive(LinkEvent(NO));Drops=1;[NSNotificationCenter.defaultCenter removeObserver:token];method_setImplementation(m,real);}
 // 6. The idle check that Authorize asks (the real one). With features off nothing of all the traffic above is left open in it, so it says
 // yes, again and again; each part that is busy still makes it say no, its feature off or not, and so does another thread. The focus bridge
 // and the music player are asked in the way that does not make them (features-off-authorize has the real ones).
 if(!Features){
  Made=0;for(int i=0;i<3;i++)CHECK(TDPPhonePauseForOTA());
  for(Busy=1;Busy<=6;Busy++)CHECK(!TDPPhonePauseForOTA());
  Busy=0;CHECK(TDPPhonePauseForOTA()&&Made==0);
  __block BOOL other=YES;dispatch_semaphore_t done=dispatch_semaphore_create(0);[NSThread detachNewThreadWithBlock:^{other=TDPPhonePauseForOTA();dispatch_semaphore_signal(done);}];dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);CHECK(!other);
 }
 // 7. One name on at a time: only its readers run, whatever comes; and every format of ours still ends here, the display's too.
 if(Features){
  NSDictionary *formatOf=@{@"language":@(TIOFeature_glassesLanguage),@"menu":@(TIOFeature_menu),@"layout":@(TIOFeature_board),@"our widget list":@(TIOFeature_board),@"lock":@(TIOFeature_lock),@"battery":@(TIOFeature_battery),@"flash copy":@(TIOFeature_flashCopy),@"screenshot":@(TIOFeature_screenshot),@"shell":@(TIOFeature_glassesShell),@"heading":@(TIOFeature_headingProbe),@"focus":@(TIOFeature_focus),@"music":@(TIOFeature_music),@"any-app music":@(TIOFeature_music),@"navigation":@(TIOFeature_navigation)};
  NSDictionary *eventOf=@{@"brightness":@(TIOFeature_display),@"display diagnostics":@(TIOFeature_display),@"a2ui":@(TIOFeature_cards),@"dashboard card":@(TIOFeature_cards),@"dashboard editor":@(TIOFeature_cards),@"widget list":@(TIOFeature_board),@"apps":@(TIOFeature_apps),@"captions":@(TIOFeature_captions),@"notification counts":@(TIOFeature_notifCounts),@"to-do status":@(TIOFeature_todoList),@"sensor log":@(TIOFeature_sensorLog),@"clench event":@(TIOFeature_clench)};
  NSDictionary *callOf=@{@"a2ui call":@(TIOFeature_cards),@"crash record call":@(TIOFeature_crashRecord),@"sensor log call":@(TIOFeature_sensorLog),@"captions call":@(TIOFeature_captions),@"language call":@(TIOFeature_glassesLanguage),@"to-do list":@(TIOFeature_todoList)};
  NSDictionary *alsoOf=@{@"language":@-1,@"menu":@-1,@"layout":@-1,@"our widget list":@-1,@"lock":@(TIOFeature_stayUnlocked),@"battery":@(TIOFeature_chargeLimit),@"flash copy":@-1,@"screenshot":@-1,@"shell":@-1,@"heading":@-1,@"focus":@-1,@"music":@-1,@"any-app music":@-1,@"navigation":@-1};   // two rows have a name of their own and share a format
  for(Only=0;Only<TIOFeatureCount;Only++){
   for(NSString *tag in formatOf){Receive(Message(15,tag));CHECK(ToDart.count==0);CHECK([Seen containsObject:tag]==([formatOf[tag]integerValue]==Only||Only==[alsoOf[tag]integerValue]));}
   Receive(Message(15,@"diagnostics"));CHECK(ToDart.count==0&&[Seen containsObject:@"diagnostics"]);Receive(Message(15,@"display"));CHECK(ToDart.count==0);
   Receive(Message(20,@"stock"));CHECK(ToDart.count==1);for(NSString *who in eventOf)CHECK([Seen containsObject:who]==([eventOf[who]integerValue]==Only));
   StockCall(22);CHECK(ToPlugin.count==1);for(NSString *who in callOf)CHECK([Seen containsObject:who]==([callOf[who]integerValue]==Only));
   Receive(LinkEvent(YES));CHECK([Seen containsObject:@"camera connection"]==(Only==TIOFeature_camera));
   Receive(Message(22,@"stock"));CHECK(ToDart.count==1&&[Seen containsObject:@"reminders"]==(Only==TIOFeature_reminders));StockCall(22);CHECK([Seen containsObject:@"reminders call"]==(Only==TIOFeature_reminders));
  }
  Only=-1;
  // One name off alone: a message in its format still ends here, though every other reader is on.
  for(NSString *tag in formatOf){Without=[formatOf[tag]integerValue];Receive(Message(15,tag));CHECK(ToDart.count==0&&[Seen containsObject:tag]==([alsoOf[tag]integerValue]>=0));}
  Without=TIOFeature_display;Receive(Message(15,@"display"));CHECK(ToDart.count==0);Without=-1;
 }
 printf("PASS: features %s: %lu own formats, stock messages, files, calls and the link (%u checks)\n",argv[1],(unsigned long)formats.count,Checks);
}return 0;}
