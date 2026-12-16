// C40: whose call it is, in the wire log and in the counts on its page, through the real hook (GlassesChannelHook.m), the real flash
// gate (ExperimentalOTAFlash.m with test.py's host seams), the real teleprompter hold, ProtocolContext.m, WireLog.m and WireLogUI.m.
// argv: 1037 | 1021 <StockReply dylib>. The stock app's calls carry a reply block from that library, ours one from this program.
// 1037, no features: one call of RayNeo's, one of ours and one without a reply block count apart, and the log says the same. The two
// paths on which the addon hands a stock call on in another form leave it RayNeo's: the gate's checked copy of a teleprompter file,
// and a teleprompter list, which the hold does not keep back there because nothing starts it. So 0 cuckoo calls means 0 calls of ours.
// 1021, features on: the hold is started as Load does, and the list it sends on later does read as cuckoo. That is why the hold must
// not run on the 1.0.37 host, and it shows that the check above can fail. The page has no counts there, as before C40.
#import "FeaturesOffHarness.h"
#import <UIKit/UIKit.h>
#import "GlassesChannelHook.h"
#import "WireLog.h"
#import "WireLogUI.h"
#import "ListHold.h"
#import "TDPhoneBridge.h"
#import "DownloadOnlySafety.h"
#import "ExperimentalOTAFlash.h"
#import "ExperimentalOTAFeed.h"
#import "A2UIProbe.h"
#import "Brightness.h"
#import "DashboardCard.h"
#import "EditorTransport.h"
#import "AppBridge.h"
#import "FlashDump.h"
#import "FlashDumpUI.h"
#import "InstallerCheck.h"
#import "GlassesLogProbe.h"
#import "SyslogPullUI.h"
#import "SubtitleHUD.h"
#import "TodoRuntime.h"
#import "TodoProtocol.h"
#import "camera-v1/CameraUI.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#import "TIOLanguage.h"
#import "TMG4WizardHost.h"
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>

// ---- Readers that this test does not look at (FeaturesOffHookTests.m does) ---------------------------------------------------------
void TCCameraObserveConnection(NSDictionary *e){(void)e;} void TIOBrightnessObserveEvent(NSDictionary *e){(void)e;} void TIOA2UIObserveEvent(NSDictionary *e){(void)e;}
void TDCObserveEvent(NSDictionary *e){(void)e;} void TCEObserveEvent(NSDictionary *e){(void)e;} void TAPObserveEvent(NSDictionary *e){(void)e;} void TIOSubtitleObserveEvent(NSDictionary *e){(void)e;}
NSDictionary *TIOTodoPhysicalStatus(NSDictionary *e){(void)e;return nil;} void TIOTodoObservePhysical(NSDictionary *p){(void)p;} void TIOTodoObserveSnapshotMessage(NSDictionary *a){(void)a;}
void TIOA2UIObserveCall(id p,NSString *m,NSDictionary *a){(void)p;(void)m;(void)a;} void TIOGlassesLogObserveCall(id p,NSString *m,NSDictionary *a){(void)p;(void)m;(void)a;}
void TIOSyslogObserveCall(id p,NSString *m,NSDictionary *a){(void)p;(void)m;(void)a;} void TIOSubtitleObserveCall(id p,NSString *m,NSDictionary *a){(void)p;(void)m;(void)a;}
BOOL TIOGlassesLogBlockCall(id c){(void)c;return NO;} BOOL TIOGlassesLogConsumeEvent(NSDictionary *e){(void)e;return NO;} BOOL TIOSyslogCapturing(void){return NO;} void TIOSyslogObserveEvent(NSDictionary *e){(void)e;}
BOOL TIOFlashDumpOwnsFile(NSDictionary *e){(void)e;return NO;} static NSUInteger DumpFiles;
static BOOL DumpFile(NSDictionary *e){if(![[e[@"taskId"] description] hasPrefix:@"74696f64756d7031"])return NO;DumpFiles++;return YES;}
BOOL TIOFlashDumpConsumeFile(NSDictionary *e){return DumpFile(e);} BOOL TIOInstallerCheckConsumeFile(NSDictionary *e){return DumpFile(e);}
static NSMutableDictionary<NSData *,id> *Events;   // the codec's messages by their bytes
@interface FlutterStandardMethodCodec:NSObject
@end
@implementation FlutterStandardMethodCodec
+ (instancetype)sharedInstance{static id c;static dispatch_once_t once;dispatch_once(&once,^{c=[self new];});return c;}
- (id)decodeEnvelope:(NSData *)message{return Events[message];}
@end
void TIOStyleResearchCell(UITableViewCell *c){(void)c;} void TIOAttachInfo(UIViewController *v,NSString *t,NSString *b){(void)v;(void)t;(void)b;} void TIONotice(UIViewController *v,NSString *t,NSString *m){(void)v;(void)t;(void)m;}
void TIOConfirm(UIViewController *h,NSString *t,NSString *m,NSString *a,BOOL d,void(^go)(void)){(void)h;(void)t;(void)m;(void)a;(void)d;(void)go;}
NSDictionary *TIOExperimentalOTAFeedStatus(void){return @{};} BOOL TDPPhonePauseForOTA(void){return YES;}

// ---- The host, as the gate reads it ----------------------------------------------------------------------------------------------
static NSDictionary *Host;static const struct mach_header *Image;static NSString *Home;
NSString *TMG4Home(void){return Home;} NSTimeInterval TMG4Now(void){return 100;} NSDictionary *TMG4HostInfo(void){return Host;} NSDictionary *TMG4Prefs(void){return @{};} const struct mach_header *TMG4MainImage(void){return Image;}
static const struct mach_header *FakeImage(NSString *uuid){
 static struct {struct mach_header_64 h;struct uuid_command u;} f;f.h.magic=MH_MAGIC_64;f.h.filetype=MH_EXECUTE;f.h.ncmds=1;f.h.sizeofcmds=sizeof f.u;f.u.cmd=LC_UUID;f.u.cmdsize=sizeof f.u;
 [[[NSUUID alloc]initWithUUIDString:uuid] getUUIDBytes:f.u.uuid];return (const struct mach_header *)&f;
}
// The glasses' build, for the hold's verdict: not TMG21.
static NSString *Build;
NSString *TDGlassesBuildAfter(double uptime){(void)uptime;return Build;} BOOL TDGlassesCapsRefresh(void){Build=[@"" stringByPaddingToLength:64 withString:@"4" startingAtIndex:0];return YES;}

// ---- The stock app ------------------------------------------------------------------------------------------------------------------
static NSMutableArray *ToPlugin;
static void BridgeMethod(id self,SEL cmd,id call,id result){(void)self;(void)cmd;[ToPlugin addObject:call];if(result)((void(^)(id))result)(@{@"success":@YES});}
static NSUInteger ToDart;
static void EngineSend(id self,SEL cmd,NSString *c,NSData *m,id r){(void)self;(void)cmd;(void)c;(void)m;(void)r;ToDart++;}
static id Bridge,Engine;static void(^(*MakeStockReply)(void(^)(id)))(id);static NSUInteger Answers;
static void Send(NSString *method,NSDictionary *args,id reply){((void(*)(id,SEL,id,id))objc_msgSend)(Bridge,NSSelectorFromString(@"handleMethodCall:result:"),[FlutterMethodCall methodCallWithMethodName:method arguments:args],reply);Spin(0.01);}
static void Stock(NSString *method,NSDictionary *args){NSUInteger before=Answers;Send(method,args,MakeStockReply(^(id v){(void)v;Answers++;}));CHECK(Answers==before+1);}
static NSDictionary *Message(int business,NSData *payload){return @{@"deviceId":Peer,@"businessId":@(business),@"payload":[FlutterStandardTypedData typedDataWithBytes:payload]};}
// A full teleprompter list with one document (ListHoldRules.h).
static NSDictionary *List(void){
 NSData *j=[@"{\"action\":2,\"type\":1,\"total\":1,\"chunkinfo\":{\"chunkid\":1,\"total_items\":1,\"islast\":true},\"items\":[{\"did\":\"d1\",\"title\":\"A talk about three things that matter\"}]}" dataUsingEncoding:NSUTF8StringEncoding];CHECK(j.length>127&&j.length<16384);
 NSMutableData *d=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,1,26,(uint8_t)(j.length&127)|128,(uint8_t)(j.length>>7)} length:7];[d appendData:j];return Message(20,d);
}
static NSUInteger Traffic(NSString *key){return [TIOGlassesChannelTrafficStatus()[key] unsignedIntegerValue];}
static NSArray<NSDictionary *> *Records(NSURL *dir){
 NSMutableArray *out=[NSMutableArray new];
 for(NSString *n in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil] sortedArrayUsingSelector:@selector(compare:)])
  for(NSString *line in [[NSString stringWithContentsOfFile:[dir.path stringByAppendingPathComponent:n] encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"])if(line.length)[out addObject:[NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]];
 return out;
}

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==3&&(!strcmp(argv[1],"1037")||!strcmp(argv[1],"1021")));BOOL recorder=!strcmp(argv[1],"1037");Features=!recorder;
 void *library=dlopen(argv[2],RTLD_NOW);CHECK(library);MakeStockReply=dlsym(library,"StockReply");CHECK(MakeStockReply);
 Host=@{@"CFBundleIdentifier":@"com.rayneo.venus.pub",@"CFBundleShortVersionString":recorder?@"1.0.37":@"1.0.21",@"CFBundleVersion":recorder?@"557":@"1",@"TIOHostProfile":recorder?@"ios1037":@"ios1021"};
 Image=FakeImage(recorder?@"539482CD-EB3C-3A17-B4F2-620F527DF8A0":@"74DA0780-DCF0-384F-9E84-1AC12F56CDF5");CHECK(TIOHostFullImageMatches(Image,Host)&&TIOHostFeatureImageMatches(Image,Host)==Features);
 NSFileManager *fm=NSFileManager.defaultManager;NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"origin-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 char real[PATH_MAX];CHECK([fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil]&&realpath(root.UTF8String,real));Home=@(real);
 NSString *load=[NSTemporaryDirectory() stringByAppendingPathComponent:@"TurboIOPrivateAddon-load.txt"];CHECK([@"" writeToFile:load atomically:YES encoding:NSUTF8StringEncoding error:nil]);
 ToPlugin=[NSMutableArray new];TIOSetUILanguageOverride(@"en");
 Class bridge=objc_allocateClassPair(NSObject.class,"rayneo_venus_sdk_plugin.RayneoNetPluginBridge",0),engine=objc_allocateClassPair(NSObject.class,"FlutterEngine",0);
 class_addMethod(bridge,NSSelectorFromString(@"handleMethodCall:result:"),(IMP)BridgeMethod,"v@:@@");class_addMethod(engine,NSSelectorFromString(@"sendOnChannel:message:binaryReply:"),(IMP)EngineSend,"v@:@@@");
 objc_registerClassPair(bridge);objc_registerClassPair(engine);Bridge=[bridge new];Engine=[engine new];Events=[NSMutableDictionary new];
 NSURL *logs=[NSURL fileURLWithPath:[Home stringByAppendingPathComponent:@"logs"]];TIOWireLogConfigure(logs,0,0);CHECK(TIOInstallGlassesChannelHook()&&TIOWireLogStart());
 if(Features)TIOListHoldStart();   // Addon.m Load: only with features on (package.test.mjs)

 // 1. The stock app's ordinary call, its teleprompter file and its teleprompter list.
 TIOProtocolObserveLink(LinkEvent(YES));Stock(@"rayneonet_sendMessage",Message(7,[NSData dataWithBytes:"a" length:1]));
 NSString *task=@"0F8B7C1E-52D4-4B7A-9C55-0A1B2C3D4E5F",*folder=[Home stringByAppendingPathComponent:@"Library/Application Support/user_42/teleprompter"],*file=[folder stringByAppendingPathComponent:task];
 CHECK([fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil]&&[[@"A talk" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:file atomically:NO]);
 NSDictionary *send=@{@"deviceId":Peer,@"filePath":file,@"taskId":task};Stock(@"rayneonet_sendFile",send);
 CHECK(ToPlugin.count==2&&[[ToPlugin[1] method] isEqual:@"rayneonet_sendFile"]&&[[ToPlugin[1] arguments] isEqual:send]);   // the gate let its copy through
 Stock(@"rayneonet_sendMessage",List());CHECK(ToPlugin.count==(recorder?3:2));   // held only where the hold runs
 for(int i=0;i<60&&ToPlugin.count<3;i++)Spin(0.1);CHECK(ToPlugin.count==3);   // and sent on once the glasses' build is known
 CHECK(Traffic(@"stockCalls")==3&&Traffic(@"cuckooCalls")==0&&Traffic(@"unknownCalls")==0&&TIOGlassesChannelStockTrafficSeen());
 // 2. One call without a reply block, one of ours.
 Send(@"rayneonet_sendMessage",Message(7,[NSData data]),nil);CHECK(Traffic(@"cuckooCalls")==0&&Traffic(@"unknownCalls")==1);
 Send(@"rayneonet_sendMessage",Message(15,[NSData data]),^(id v){(void)v;});CHECK(Traffic(@"stockCalls")==3&&Traffic(@"cuckooCalls")==1&&Traffic(@"unknownCalls")==1);
 CHECK(ToPlugin.count==5);

 // The installer record's file, as it comes in on this host (InstallerCheck.m): its 512 bytes pass the recorder, which keeps nothing of
 // the event, and then end at the hook. The same bytes in a file of RayNeo's are recorded and go on: so the check can fail.
 NSMutableData *record=[NSMutableData dataWithLength:512];memset(record.mutableBytes,0xff,512);memcpy((char *)record.mutableBytes+4,"ZZZZ",4);
 for(NSString *type in @[@"fileShareProgress",@"fileShareSuccess"])for(NSString *id_ in @[@"74696f64756d70310000000900000005",@"0123456789abcdef0123456789abcdef"]){
  NSMutableData *m=[[NSString stringWithFormat:@"%@ %@ ",type,id_] dataUsingEncoding:NSUTF8StringEncoding].mutableCopy;[m appendData:record];Events[m]=@{@"eventType":type,@"role":@"receiver",@"taskId":id_,@"fileName":@"f.bin",@"device":@{@"id":Peer},@"chunkData":record};
  NSUInteger dart=ToDart,files=DumpFiles;BOOL own=[id_ hasPrefix:@"7469"];((void(*)(id,SEL,id,id,id))objc_msgSend)(Engine,NSSelectorFromString(@"sendOnChannel:message:binaryReply:"),@"com.rayneo/sdk/rayneonet_event",m,nil);Spin(0.01);
  CHECK(ToDart==dart+(own?0:1)&&DumpFiles==files+(own?1:0));
 }

 // 3. The log says the same, for the call, its copy and its result.
 TIOWireLogStop();TIOWireLogDrainForTest();NSMutableArray *calls=[NSMutableArray new],*copies=[NSMutableArray new];NSMutableDictionary *bySeq=[NSMutableDictionary new];
 for(NSDictionary *r in Records(logs)){
  if([r[@"dir"] isEqual:@"d2n.call"]){CHECK(r[@"origin"]);[calls addObject:r[@"origin"]];bySeq[r[@"seq"]]=r[@"origin"];}
  if([r[@"dir"] isEqual:@"d2n.forwarded"]){[copies addObject:r[@"origin"]];CHECK([bySeq[r[@"callSeq"]] isEqual:r[@"origin"]]);}
  if([r[@"dir"] isEqual:@"d2n.result"])CHECK([bySeq[r[@"callSeq"]] isEqual:r[@"origin"]]);
 }
 NSUInteger events=0;for(NSDictionary *r in Records(logs))if([r[@"dir"] hasPrefix:@"n2d"])events++;CHECK(events==2);   // RayNeo's two file events, neither of ours
 CHECK([copies isEqual:@[@"rayneo"]]);   // the teleprompter file
 NSArray *apart=@[@"rayneo",@"rayneo",@"rayneo",@"unknown",@"cuckoo"],*kept=@[@"rayneo",@"rayneo",@"rayneo",@"cuckoo",@"unknown",@"cuckoo"];   // 1021: the kept list, sent on
 CHECK([calls isEqual:recorder?apart:kept]);

 // 4. The page and the load file.
 UITableViewController *page=(UITableViewController *)TIOWireLogController();NSInteger sections=[page numberOfSectionsInTableView:page.tableView];CHECK(sections==(recorder?4:3));
 if(recorder){
  CHECK([page tableView:page.tableView numberOfRowsInSection:3]==2);NSString *(^row)(NSInteger)=^(NSInteger r){return [page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:3]].textLabel.text;};
  CHECK([row(0) isEqual:@"Sent by Cuckoo OS since launch: 1"]&&[row(1) isEqual:@"Sender not known since launch: 1"]);
 }
 NSString *text=[NSString stringWithContentsOfFile:load encoding:NSUTF8StringEncoding error:nil];
 CHECK([text containsString:@"stockTraffic=1; first stock call rayneonet_sendMessage"]);
 CHECK([text containsString:@"cuckooCalls=1; first cuckoo call rayneonet_sendMessage"]==recorder&&[text containsString:@"unknownCalls=1; first unknown call rayneonet_sendMessage"]==recorder);
 [fm removeItemAtPath:root error:nil];
 printf("PASS: %s: 3 calls of RayNeo's, 1 of ours, 1 unknown, the same in the counts and the log%s (%u checks)\n",argv[1],recorder?"; a teleprompter file and list stay RayNeo's":"; a held list sent on later reads as ours",Checks);
}return 0;}
