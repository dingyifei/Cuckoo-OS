// C40: Authorize in the stock flash wizard on a host without features starts nothing of ours, and still waits for the one page of ours that
// is there. The real flash gate (ExperimentalOTAFlash.m with test.py's host seams), the real idle check of our pages (TDPPhonePauseForOTA in
// DisplayPhoneUI.m) and the real Glasses runtime (TDPhoneBridge.m, its page, session and file transport). The other pages are stand-ins
// that write down that they were asked, because the real ones start when asked (the music player its timer, observers and the display
// diagnostics file, which then records every sendFile of the stock app).
// argv: 1037 | 1021. 1037, no features: Authorize asks none of the other pages and creates no app bridge; it refuses with the pause text only
// while Glasses runtime's diagnostics read runs, and goes on to its next check when that page is not there or idle. 1021, features on:
// every page is asked as before C40, and a busy one refuses with that text, Glasses runtime's open read included.
#import "FeaturesOffHarness.h"
#import <UIKit/UIKit.h>
// Every header DisplayPhoneUI.m imports, so that each stand-in below is checked against its real declaration.
#import "camera-v1/CameraUI.h"
#import "AppBridge.h"
#import "BatteryInfoUI.h"
#import "DisplayDiagnostics.h"
#import "DisplayHUDRenderer.h"
#import "DisplayNavigation.h"
#import "DisplayPhoneSession.h"
#import "DisplayPhoneTransport.h"
#import "DisplayPhoneUI.h"
#import "ExperimentalOTAFlash.h"
#import "ExperimentalOTAFeed.h"
#import "FlashDump.h"
#import "FlashDumpUI.h"
#import "FocusBridge.h"
#import "GlassesLockUI.h"
#import "ImageUploadUI.h"
#import "InstallerCheck.h"
#import "LanguageFlag.h"
#import "MediaSwitch.h"
#import "MenuLayout.h"
#import "MusicBridge.h"
#import "MusicPlayer.h"
#import "NativeNavigation.h"
#import "NativeNavigationUI.h"
#import "TDPhoneBridge.h"
#import "TDPhoneReply.h"
#import "TIOConfirm.h"
#import "TodoRuntime.h"
#import "display_carrier.h"
#import "TMG4WizardHost.h"
#import "AppTransport.h"
#import "ImageUploadTransport.h"
#import "TIOGlassesFileTransport.h"
#import "TNVTransport.h"
#import "TIOLanguage.h"
#import "ExperimentalOTAGuard.h"
#import "HostCompatibility.h"
#import "TDPhoneRun.h"
#include "knob_calibration.h"
#include <mach-o/loader.h>

static NSMutableArray<NSString *> *Asked;   // our pages that were asked, in order
static void Ask(NSString *who){[Asked addObject:who];}
static int Busy;   // the page that says it is busy (0: none)

// ---- The pages TDPPhonePauseForOTA asks, and the app bridge the gate asks before it ---------------------------------------------------
// (Glasses runtime's TDDiagnosticsPauseForOTA is the real one, between navigation and music.)
BOOL TCCameraIdleForOTA(void){Ask(@"camera");return Busy!=1;}
BOOL TFFocusIdleForOTA(void){Ask(@"focus");return Busy!=2;}
BOOL TNVPauseForOTA(void){Ask(@"navigation");return Busy!=3;}
BOOL TMMusicPauseForOTA(void){Ask(@"music");return Busy!=4;}   // the real one creates the music player
@implementation TAPPhoneBridge
+ (instancetype)shared{Ask(@"apps");return nil;}
@end
@implementation TDPPhoneSession
@end
@implementation TDPPhoneTransport
@end

// ---- The rest of DisplayPhoneUI.m, not used here ---------------------------------------------------------------------------------
BOOL TIOLanguageFlagIsReply(NSDictionary *e){(void)e;return NO;} BOOL TIOLanguageFlagConsume(NSDictionary *e){(void)e;return NO;}
BOOL TIOMenuLayoutIsReply(NSDictionary *e){(void)e;return NO;} BOOL TIOMenuLayoutConsume(NSDictionary *e){(void)e;return NO;}
BOOL TIOGlassesLockIsReply(NSDictionary *e){(void)e;return NO;} BOOL TIOGlassesLockConsume(NSDictionary *e){(void)e;return NO;}
BOOL TIOBatteryIsReply(NSDictionary *e){(void)e;return NO;} BOOL TIOBatteryConsume(NSDictionary *e){(void)e;return NO;}
BOOL TIOFlashDumpIsReply(NSDictionary *e){(void)e;return NO;} BOOL TIOFlashDumpConsume(NSDictionary *e){(void)e;return NO;}
BOOL TIOMediaIsMessage(NSDictionary *e){(void)e;return NO;} BOOL TIOMediaConsume(NSDictionary *e){(void)e;return NO;}
NSDictionary *TFDecodeReply(NSDictionary *e){(void)e;return nil;} BOOL TFFocusConsume(NSDictionary *e){(void)e;return NO;}
BOOL TMMusicReply(NSDictionary *e,NSDictionary **out){(void)e;(void)out;return NO;} BOOL TMMusicConsume(NSDictionary *e){(void)e;return NO;}
BOOL TNVDecodeReply(NSDictionary *e,TNReply *out){(void)e;(void)out;return NO;} BOOL TNVConsume(NSDictionary *e){(void)e;return NO;}
bool tdp_carrier_decode(unsigned business,const uint8_t *p,size_t n,TDPReply *r){(void)business;(void)p;(void)n;(void)r;return false;}
BOOL TCCameraRouteReply(NSDictionary *e,void(^done)(BOOL)){(void)e;(void)done;return NO;}
BOOL TIOInstallerCheckConsume(NSDictionary *e){(void)e;return NO;}
void TDPDiagEnvelope(id e){(void)e;} void TDPDiagRecord(NSString *e,NSDictionary *v){(void)e;(void)v;} void TDPDiagConfigure(NSURL *u){(void)u;Ask(@"display diagnostics file");}
NSDictionary *TIOTodoRuntimeStatus(void){return @{};}
BOOL TNVCanStart(void){return NO;} void TNVOffer(NSDictionary *f){(void)f;} void TNVPump(void){}
BOOL TNVStart(NSDictionary *f){(void)f;return NO;} NSDictionary *TNVStatus(void){return @{};} void TNVStop(void){}
UIViewController *TIOImageUploadLabController(void){return nil;}
// The rest of Glasses runtime's page (as in FeaturesOffRuntimeTests.m).
void TIOMenuLayoutSetCapsSource(uint32_t(^caps)(void)){(void)caps;}
void TIOMediaSetCapsSource(uint32_t(^caps)(double),BOOL(^refresh)(void)){(void)caps;(void)refresh;}
void TIOLanguageFlagSync(void){}
void TIONotice(UIViewController *h,NSString *t,NSString *m){(void)h;(void)t;(void)m;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}
void TIOConfirm(UIViewController *h,NSString *t,NSString *m,NSString *a,BOOL d,void(^go)(void)){(void)h;(void)t;(void)m;(void)a;(void)d;(void)go;}

// The gate's scoped senders: none of them sends here (TIOGlassesFileIsScopedCall is the real one, Glasses runtime's).
BOOL TAPIsScopedCall(NSString *m,NSDictionary *a){(void)m;(void)a;return NO;} BOOL TDPPhoneIsScopedCall(NSString *m,NSDictionary *a){(void)m;(void)a;return NO;}
BOOL TIOImageUploadIsScopedCall(NSString *m,NSDictionary *a){(void)m;(void)a;return NO;}
BOOL TNVIsScopedCall(NSString *m,NSDictionary *a){(void)m;(void)a;return NO;}

// ---- The host, as the gate reads it ----------------------------------------------------------------------------------------------
static NSDictionary *Host;static const struct mach_header *Image;static NSString *Home;
NSString *TMG4Home(void){return Home;} NSTimeInterval TMG4Now(void){return 100;} NSDictionary *TMG4HostInfo(void){return Host;} const struct mach_header *TMG4MainImage(void){return Image;}
NSDictionary *TMG4Prefs(void){return @{@"fixture_ota_firmware_auto_update":@NO};}
NSDictionary *TIOExperimentalOTAFeedStatus(void){return @{@"bootstrapEligible":@YES,@"running":@YES,@"healthPassed":@YES,@"foreignRequests":@0};}
static const struct mach_header *FakeImage(NSString *uuid){
 static struct {struct mach_header_64 h;struct uuid_command u;} f;f.h.magic=MH_MAGIC_64;f.h.filetype=MH_EXECUTE;f.h.ncmds=1;f.h.sizeofcmds=sizeof f.u;f.u.cmd=LC_UUID;f.u.cmdsize=sizeof f.u;
 [[[NSUUID alloc]initWithUUIDString:uuid] getUUIDBytes:f.u.uuid];return (const struct mach_header *)&f;
}

// Glasses runtime: open its page, tap Refresh status (one file, the status question), and the glasses' answer (FeaturesOffRuntimeTests.m).
static UITableViewController *Page;
static void OpenRuntime(void){Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(1.3);}
static void Tap(NSInteger section,NSInteger row){[Page tableView:Page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];Spin(0.05);}
static TDCommand Last(void){TDCommand q={0};NSData *d=Payloads.lastObject;CHECK(d.length==TDQ_BYTES&&td_command_decode(d.bytes,d.length,&q));return q;}
static void FileDone(void){CHECK(TDDiagnosticsConsume(@{@"eventType":@"fileShareSuccess",@"device":@{@"id":Peer},@"role":@"sender",@"taskId":[NSString stringWithFormat:@"native-%lu",(unsigned long)Calls.count],@"fileName":@"turbo-diagnostics.tdg"}));}
static void Answer(uint32_t state){
 TDCommand q=Last();TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=q.session,.sequence=q.sequence,.caps=TD_CAPS_SENT|state,.detent=TK_DETENT_DEFAULT};memset(s.build_sha,0x44,32);
 uint8_t raw[TD_WIRE_BYTES];CHECK(td_encode(&s,raw,sizeof raw));NSMutableString *hex=[NSMutableString new];for(NSUInteger i=0;i<sizeof raw;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[[NSString stringWithFormat:@"{\"cmd\":\"turbo_diagnostics_v1\",\"payload\":{\"data\":\"%@\"}}",hex] dataUsingEncoding:NSUTF8StringEncoding];CHECK(json.length==564);
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26,0xb4,4} length:7];[pb appendData:json];
 CHECK(TDDiagnosticsConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":pb}}));
}
static NSString *Paused;
// Authorize once: what it asked on the way, and whether it stopped at the pause. No version was read, so it is refused in any case.
static BOOL AuthorizePaused(void){[Asked removeAllObjects];NSError *e=nil;CHECK(!TIOOTAFlashAuthorize(&e)&&e.localizedDescription.length&&[TIOOTAFlashStatus()[@"stage"] intValue]==0);return [e.localizedDescription isEqual:Paused];}
static void NothingAsked(void){if(Asked.count)fprintf(stderr,"asked on the host without features: %s\n",[Asked componentsJoinedByString:@", "].UTF8String);CHECK(Asked.count==0);}

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"1037")||!strcmp(argv[1],"1021")));BOOL host1037=!strcmp(argv[1],"1037");Features=!host1037;
 Host=@{@"CFBundleIdentifier":@"com.rayneo.venus.pub",@"CFBundleShortVersionString":host1037?@"1.0.37":@"1.0.21",@"CFBundleVersion":host1037?@"557":@"1",@"TIOHostProfile":host1037?@"ios1037":@"ios1021"};
 Image=FakeImage(host1037?@"539482CD-EB3C-3A17-B4F2-620F527DF8A0":@"74DA0780-DCF0-384F-9E84-1AC12F56CDF5");
 CHECK(TIOHostFullImageMatches(Image,Host)&&TIOHostFeatureImageMatches(Image,Host)==Features);   // what Addon.m's TIOHostFeaturesOn answers
 NSFileManager *fm=NSFileManager.defaultManager;Home=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"authorize-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 CHECK([fm createDirectoryAtPath:Home withIntermediateDirectories:YES attributes:nil error:nil]);
 Asked=[NSMutableArray new];TIOSetUILanguageOverride(@"en");TIOOTARecordTransportHookReady();CHECK(TIOOTAFullHost()&&TIOOTAFlashProtected());
 Paused=TIOText(@"显示文件仍在传输或结果未知，请等待终态；未开放升级。若任务无法收尾，先退出显示页并重启 App 重新检查。");StockConnects();
 if(!Features){
  // 1. Glasses runtime not opened (no driver), and every other page "busy": nothing asked, nothing created, on to the next check.
  for(Busy=0;Busy<=4;Busy++){CHECK(!AuthorizePaused());NothingAsked();}
  // 2. The page open and idle (opening it asks nothing without features): the same.
  OpenRuntime();CHECK(Calls.count==0&&TDDiagnosticsPauseForOTA());CHECK(!AuthorizePaused());NothingAsked();
  // 3. Its diagnostics read running (one tap, one file, the status question, no answer yet): refused with the pause text.
  Tap(0,0);CHECK(Calls.count==1&&Last().op==TDQ_STATUS&&!TDDiagnosticsPauseForOTA());CHECK(AuthorizePaused());NothingAsked();
  // 4. The file went through and the glasses answered: idle again, on to the next check.
  FileDone();Answer(TD_STATE_OWN_BTC);Spin(1.2);CHECK(TDDiagnosticsPauseForOTA()&&!AuthorizePaused());NothingAsked();
 }else{
  NSArray *all=@[@"apps",@"apps",@"camera",@"focus",@"navigation",@"music"];   // the bridge twice: busy, then needsReadback
  for(Busy=0;Busy<=4;Busy++){CHECK(AuthorizePaused()==(Busy!=0));CHECK([Asked isEqual:[all subarrayWithRange:NSMakeRange(0,Busy?2+Busy:all.count)]]);}   // in order, up to the busy one
  // Glasses runtime asks at once when it opens with features; while that read runs Authorize stops there, before the music player.
  Busy=0;OpenRuntime();CHECK(Calls.count==1&&!TDDiagnosticsPauseForOTA());CHECK(AuthorizePaused());CHECK([Asked isEqual:[all subarrayWithRange:NSMakeRange(0,5)]]);
 }
 [fm removeItemAtPath:Home error:nil];
 printf("PASS: %s: %s (%u checks)\n",argv[1],Features?"features on: Authorize asks the app bridge and every page, and a busy one refuses, Glasses runtime included":"no features: Authorize asks only Glasses runtime, refuses while its read runs, and starts nothing",Checks);
}return 0;}
