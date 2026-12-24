// One installer reading on a host without features (RayNeo AI 1.0.37), from the tap to the answer, with both real ends at once:
// the connection hook (GlassesChannelHook.m), the router (DisplayPhoneUI.m) and ProtocolContext.m on one side, the reading
// (InstallerCheck.m, InstallerMark.m, FlashDump.m, its wiring in FlashDumpUI.m) and the status question (TDPhoneBridge.m) on the other.
// FeaturesOffHookTests.m runs the hook with a stand-in for the reading, InstallerCheckTests.m the reading with a stand-in for the hook.
// What it pins: a tap sends the status question, then the reading's 13 requests, and nothing else goes out; without a tap, without a
// running reading or from another session, an answer or a file of the flash copy ends at the hook: RayNeo AI does not get it, no
// reader of ours acts on it, nothing is sent and the file is left alone. RayNeo AI's own files go on to it all the time.
// The stock app's side and the readers that stay still are FeaturesOffHookTests.m's; its stand-ins for the real parts get other names.
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDump.h"
#import "FlashDumpUI.h"
#import "InstallerCheck.h"
#import "TDPhoneBridge.h"
#import "TDPhoneReply.h"
#import "GlassesVersion.h"
#define TIOFlashDumpIsReply HookTestFlashDumpIsReply
#define TIOFlashDumpConsume HookTestFlashDumpConsume
#define TIOFlashDumpOwnsFile HookTestFlashDumpOwnsFile
#define TIOFlashDumpConsumeFile HookTestFlashDumpConsumeFile
#define TIOInstallerCheckConsume HookTestInstallerCheckConsume
#define TIOInstallerCheckConsumeFile HookTestInstallerCheckConsumeFile
#define TDPhoneReply HookTestPhoneReply
#define TDDiagnosticsConsume HookTestDiagnosticsConsume
#define TDGlassesHeard HookTestGlassesHeard
#define TDDiagnosticsPauseForOTA HookTestDiagnosticsPauseForOTA
#define main HookTestMain
int HookTestMain(int argc,char **argv);
#include "tests/FeaturesOffHookTests.m"
#undef TIOFlashDumpIsReply
#undef TIOFlashDumpConsume
#undef TIOFlashDumpOwnsFile
#undef TIOFlashDumpConsumeFile
#undef TIOInstallerCheckConsume
#undef TIOInstallerCheckConsumeFile
#undef TDPhoneReply
#undef TDDiagnosticsConsume
#undef TDGlassesHeard
#undef TDDiagnosticsPauseForOTA
#undef main
#import "TIOLanguage.h"
#include "command.h"
#include "diagnostics.h"
#include "dump_codec.h"
#include "knob_calibration.h"
#import <CommonCrypto/CommonDigest.h>

// ---- What the real parts link to beside the hook test's stand-ins ---------------------------------------------------------------
NSUInteger TIOOTAFlashLinkChanges(void){return Drops;}
static NSString *(^Refuses)(NSString *);void TIOOTAFlashSetInstallerCheck(NSString *(^check)(NSString *)){Refuses=[check copy];}
void TIOMenuLayoutSetCapsSource(uint32_t(^caps)(void)){(void)caps;}
void TIOMediaSetCapsSource(uint32_t(^caps)(double),BOOL(^refresh)(void)){(void)caps;(void)refresh;}
void TIOLanguageFlagSync(void){}
void TIOGlassesLockReadCheck(void){}
NSArray<NSArray<NSString *> *> *TIOGlassesLockCheckRows(void){return @[];}
TIOGlassesSystem TIOGlassesSystemNow(void){return TIOGlassesSystemOld;} NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem system){(void)system;return key;}
void TIONotice(UIViewController *h,NSString *t,NSString *m){(void)h;(void)t;(void)m;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}

// ---- The glasses ----------------------------------------------------------------------------------------------------------------
static NSMutableArray<NSData *> *Out;static NSMutableArray<NSString *> *Kinds;   // every call that reached RayNeo's connection
static void Connection(id self,SEL cmd,FlutterMethodCall *call,id result){
 (void)self;(void)cmd;NSDictionary *a=call.arguments;CHECK([a[@"deviceId"] isEqual:Peer]);[ToPlugin addObject:call];
 if([call.method isEqual:@"rayneonet_sendFile"]){[Kinds addObject:[a[@"filePath"] lastPathComponent]];[Out addObject:[NSData dataWithContentsOfFile:a[@"filePath"]]?:[NSData data]];}
 else{id p=a[@"payload"];[Kinds addObject:[NSString stringWithFormat:@"business %@",a[@"businessId"]]];[Out addObject:[p isKindOfClass:NSData.class]?p:[p data]];}
 if(result)((void(^)(id))result)(@{@"success":@YES,@"taskId":[NSString stringWithFormat:@"native-%lu",(unsigned long)Out.count]});
}
static TDDCommand Request(NSUInteger i){uint8_t raw[32];TDDCommand q={0};CHECK(i<Out.count&&[Kinds[i] isEqual:@"business 15"]&&TIOInstallerMarkRequest(Out[i])&&tdd_uncarrier(Out[i].bytes,Out[i].length,raw,false)&&tdq_decode(raw,32,&q));return q;}
static NSDictionary *Business15(NSData *payload){return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":[FlutterStandardTypedData typedDataWithBytes:payload]}};}
static NSDictionary *Reply(TDDReply r){uint8_t raw[32],out[74];tdr_encode(raw,&r);tdd_carrier(out,raw,true);return Business15([NSData dataWithBytes:out length:74]);}
// The glasses' answer to one request of the reading. Their session is 9.
static NSDictionary *AnswerTo(TDDCommand q){
 TDDReply r={.session=9,.sequence=q.sequence,.op=q.op,.region=q.region};
 if(q.op==TDD_OP_HELLO){r.a=TDD_REGIONS;r.b=TDD_SEGMENT_MAX;}else if(q.op==TDD_OP_REGION){r.a=tdd_regions[q.region].bytes;r.b=tdd_regions[q.region].align;r.c=tdd_regions[q.region].flags;}else{r.a=q.offset;r.b=q.length;}
 return Reply(r);
}
static NSDictionary *Status(TDCommand q){
 TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=q.session,.sequence=q.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT};memset(s.build_sha,0x44,32);
 uint8_t raw[TD_WIRE_BYTES];CHECK(td_encode(&s,raw,sizeof raw));NSMutableString *hex=[NSMutableString new];for(NSUInteger i=0;i<sizeof raw;i++)[hex appendFormat:@"%02x",raw[i]];
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26,0xb4,4} length:7];[pb appendData:[[NSString stringWithFormat:@"{\"cmd\":\"turbo_diagnostics_v1\",\"payload\":{\"data\":\"%@\"}}",hex] dataUsingEncoding:NSUTF8StringEncoding]];return Business15(pb);
}
// The record's file as RayNeo's receiver leaves it: named by its MD5, copy A in use.
static NSDictionary *RecordFile(uint32_t session,uint32_t sequence,NSString *from){
 NSMutableData *b=[NSMutableData dataWithLength:512];memset(b.mutableBytes,0xff,512);unsigned char h[16];CC_MD5(b.bytes,512,h);NSMutableString *md5=[NSMutableString new];for(int i=0;i<16;i++)[md5 appendFormat:@"%02X",h[i]];
 NSString *folder=[NSHomeDirectory() stringByAppendingPathComponent:@"tmp/ShareFileRecevier"],*path=[folder stringByAppendingPathComponent:md5];
 CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil]&&[b writeToFile:path atomically:NO]);
 return @{@"eventType":@"fileShareSuccess",@"role":@"receiver",@"taskId":[NSString stringWithFormat:@"74696f64756d7031%08x%08x",session,sequence],@"device":@{@"id":from},@"filePath":path,@"fileName":[NSString stringWithFormat:@"tio-dump1.%08x.%08x.7.180000.200.c0.u0.bin",session,sequence],@"chunkData":[FlutterStandardTypedData typedDataWithBytes:b]};
}
static BOOL There(NSDictionary *file){return [NSFileManager.defaultManager fileExistsAtPath:file[@"filePath"]];}
// Something of the flash copy arrives that the reading has not asked for: it ends at the hook and changes nothing.
static void Ignored(NSDictionary *event){
 NSUInteger sent=Out.count;TIOInstallerStand stand=TIOInstallerCheckStand();BOOL running=TIOInstallerMarkShared().reader.running;
 Receive(event);Spin(0.02);CHECK(ToDart.count==0);CHECK(Seen.count==0);CHECK(Out.count==sent);CHECK(TIOInstallerCheckStand()==stand);CHECK(TIOInstallerMarkShared().reader.running==running);
 if(event[@"filePath"])CHECK(There(event));
}
// No message of the glasses to our decoder, although it carries the session and the number that the reading waits for: "this part ended" with
// the result "well", which they never send, and the answer itself with one byte changed. Nothing here reacts, and RayNeo AI gets it like any
// other message that isn't ours.
static void PassesOn(NSDictionary *event){
 NSUInteger sent=Out.count;TIOInstallerStand stand=TIOInstallerCheckStand();TIOInstallerCopy copy=TIOInstallerCopyNow();NSString *text=TIOInstallerCheckText(),*gate=Refuses(Peer);BOOL running=TIOInstallerMarkShared().reader.running;
 CHECK(running&&gate.length);Receive(event);Spin(0.02);CHECK(ToDart.count==1);CHECK(Seen.count==0);CHECK(Out.count==sent);
 CHECK(TIOInstallerCheckStand()==stand&&TIOInstallerCopyNow()==copy);CHECK([TIOInstallerCheckText() isEqual:text]);CHECK([Refuses(Peer) isEqual:gate]);CHECK(TIOInstallerMarkShared().reader.running);
}
static void PassesOnBoth(TDDCommand q){
 PassesOn(Reply((TDDReply){.op=TDD_OP_END,.result=TDD_R_OK,.session=9,.sequence=q.sequence,.region=q.region,.a=q.offset,.b=q.length}));
 NSDictionary *whole=AnswerTo(q);NSMutableData *one=[[(FlutterStandardTypedData *)whole[@"message"][@"payload"] data] mutableCopy];
 uint8_t *digit=(uint8_t *)one.mutableBytes+10+2*16;*digit=*digit=='0'?'1':'0';PassesOn(Business15(one));   // the first of the answer's numbers; its checksum no longer fits
}
static void IgnoresAll(uint32_t session,uint32_t sequence){
 // The last one tells how a part broke off, so it carries a reason: "ended well" is no message of the glasses and no reply to our decoder.
 for(unsigned op=TDD_OP_HELLO;op<=TDD_OP_END;op++)Ignored(Reply((TDDReply){.op=(uint8_t)op,.result=op==TDD_OP_END?TDD_R_TIMEOUT:TDD_R_OK,.session=session,.sequence=sequence}));
 Ignored(RecordFile(session,sequence,Peer));Ignored(RecordFile(session,sequence,@"glasses-2"));
}
static void OthersGoOn(void){   // RayNeo AI's own file, and a message of ours that no reader may take here
 NSUInteger sent=Out.count;Receive(@{@"eventType":@"fileShareSuccess",@"role":@"receiver",@"taskId":@"0123456789abcdef0123456789abcdef",@"device":@{@"id":Peer},@"fileName":@"lifelog.bin"});CHECK(ToDart.count==1&&Seen.count==0);
 Receive(Message(15,@"music"));CHECK(ToDart.count==0&&Seen.count==0&&Out.count==sent);
}

int main(void){@autoreleasepool{
 Features=NO;TIOSetUILanguageOverride(@"en");Seen=[NSMutableArray new];ToPlugin=[NSMutableArray new];ToDart=[NSMutableArray new];Events=[NSMutableDictionary new];Out=[NSMutableArray new];Kinds=[NSMutableArray new];
 Class bridge=objc_allocateClassPair(NSObject.class,"rayneo_venus_sdk_plugin.RayneoNetPluginBridge",0),engine=objc_allocateClassPair(NSObject.class,"FlutterEngine",0);
 class_addMethod(bridge,NSSelectorFromString(@"handleMethodCall:result:"),(IMP)Connection,"v@:@@");class_addMethod(engine,NSSelectorFromString(@"sendOnChannel:message:binaryReply:"),(IMP)EngineSend,"v@:@@@");
 objc_registerClassPair(bridge);objc_registerClassPair(engine);CHECK(TIOInstallGlassesChannelHook());Bridge=[bridge new];Engine=[engine new];
 Receive(LinkEvent(YES));StockCall(20);CHECK(Out.count==1&&!TIOProtocolDevice()&&[TIOProtocolConnectedDevice() isEqual:Peer]&&TIOProtocolLinkState()==TIOProtocolLinkUp&&!TIOProtocolPlugin(TIOFeature_flashCopy));   // connected, not known yet
 [Out removeAllObjects];[Kinds removeAllObjects];CHECK(Refuses&&Refuses(Peer));

 // 1. No tap yet: nothing goes out, also when the page looks, and nothing that comes in is taken.
 TIOInstallerCheckLook();IgnoresAll(9,1);OthersGoOn();CHECK(Out.count==0&&TIOInstallerCheckStand()==TIOInstallerStandNotKnown);

 // 2. The tap: the status question alone. The glasses' answer comes in through the hook, and the page's next look starts the reading.
 TIOInstallerCheckRead();Spin(0.05);TDCommand q={0};CHECK([Kinds isEqual:@[@"turbo-diagnostics.tdg"]]&&td_command_decode(Out[0].bytes,Out[0].length,&q)&&q.op==TDQ_STATUS);
 TIOInstallerCheckLook();CHECK(Out.count==1);IgnoresAll(9,1);
 Receive(Status(q));CHECK(ToDart.count==0&&(TDGlassesCaps()&TD_CAP_FLASH_DUMP)&&Out.count==1&&TIOGlassesOpen());   // the tapped answer made them known
 TIOInstallerCheckLook();CHECK(Out.count==2&&Request(1).op==TDD_OP_HELLO&&TIOInstallerCheckStand()==TIOInstallerStandReading);

 // 3. The reading: the greeting, a row for each region, the record. In between an answer to another request or from another session.
 for(NSUInteger i=1;i<=12;i++){
  TDDCommand a=Request(i);CHECK(Out.count==i+1&&a.op==(i==1?TDD_OP_HELLO:i<12?TDD_OP_REGION:TDD_OP_SEGMENT));if(i>1&&i<12)CHECK(a.region==i-2);
  Ignored(Reply((TDDReply){.op=a.op,.session=9,.sequence=a.sequence+1,.region=a.region}));if(i>1)Ignored(Reply((TDDReply){.op=a.op,.session=8,.sequence=a.sequence,.region=a.region}));
  PassesOnBoth(a);Receive(AnswerTo(a));CHECK(ToDart.count==0&&Seen.count==0);
 }
 TDDCommand record=Request(12);CHECK(record.region==TDD_REGION_NOR&&record.offset==0x180000&&record.length==512&&Out.count==13);PassesOnBoth(record);   // also while its file is on the way
 Ignored(RecordFile(8,record.sequence,Peer));Ignored(RecordFile(9,record.sequence,@"glasses-2"));OthersGoOn();
 NSDictionary *own=RecordFile(9,record.sequence,Peer);Receive(own);Spin(0.05);
 CHECK(ToDart.count==0&&Seen.count==0&&!There(own)&&Out.count==14&&Request(13).op==TDD_OP_CANCEL&&TIOInstallerCheckStand()==TIOInstallerStandA&&!Refuses(Peer)&&Refuses(@"glasses-2"));

 // 4. Over: the same session's late answers and its file again change nothing, and nothing more goes out by itself.
 IgnoresAll(9,record.sequence);IgnoresAll(9,Request(13).sequence);OthersGoOn();TIOInstallerCheckLook();Spin(1.2);CHECK(Out.count==14&&TIOInstallerCheckStand()==TIOInstallerStandA);

 // 5. The glasses go away in the middle of a second reading. The status is known, so it starts at once; its file comes too late.
 TIOInstallerCheckRead();CHECK(Out.count==15);for(NSUInteger i=14;i<=25;i++)Receive(AnswerTo(Request(i)));TDDCommand last=Request(25);CHECK(Out.count==26&&last.op==TDD_OP_SEGMENT);
 Receive(LinkEvent(NO));Spin(0.05);CHECK(ToDart.count==1&&!TIOInstallerMarkShared().reader.running&&Refuses(Peer));
 Receive(LinkEvent(YES));Spin(0.05);NSUInteger all=Out.count;for(NSUInteger i=26;i<all;i++)CHECK(Request(i).op==TDD_OP_CANCEL);
 IgnoresAll(9,last.sequence);TIOInstallerCheckLook();Spin(1.2);CHECK(Out.count==all&&Refuses(Peer)&&TIOInstallerCopyNow()==TIOInstallerCopyNotRead);
 printf("PASS: features off: one tap, the status question and 13 requests through the real hook; nothing else out, nothing else in (%u checks)\n",Checks);
}return 0;}
