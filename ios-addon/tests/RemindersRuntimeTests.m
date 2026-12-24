// Apple Reminders on the glasses on RayNeo AI 1.0.37: the real runtime, rules and connection (RemindersRuntime.m, RemindersSync.m,
// ProtocolContext.m) on stand-ins for EventKit and for RayNeo's connection, with the glasses' first answer still to come.
// What it pins: until the page's switch is on no reminder is read, not for the page either, although iOS gave RayNeo AI access, and the
// RayNeo app's to-dos pass; glasses that aren't known get nothing; once they are known and the switch is on, the question goes out.
// Then the way back to RayNeo's own firmware, with the real status question (TDPhoneBridge.m, TDPhoneRun.m): switched off there, the list
// can be given back by hand, and that is offered only after the glasses took the user's question without an answer. Never before it, while it
// is out, with firmware of ours on the glasses, also one whose answer this build can't read, or once that silence no longer counts.
// In real time: a list goes out 2 s after the link, and a question waits 3 s for its answer.
#import "FeaturesOffHarness.h"
#import "ExperimentalOTAFlash.h"
#import "MediaSwitch.h"
#import "MenuLayout.h"
#import "MusicBridge.h"
#import "NativeNavigation.h"
#import "RemindersPage.h"
#import "RemindersRuntime.h"
#import "RemindersSource.h"
#import "RemindersSync.h"
#import "TDPhoneBridge.h"
#import "TDPhoneUI.h"
#import "TodoCodec.h"
#import "TodoProtocol.h"
#include "command.h"
#include "diagnostics.h"
#include "knob_calibration.h"

static NSUInteger Reads;   // how often the reminders themselves were read
NSNotificationName const TIORemindersDidChangeNotification=@"TIORemindersDidChange";
TIORemindersAccess TIORemindersAuthorization(void){return TIORemindersAccessFull;}
NSArray<NSDictionary *> *TIORemindersLists(void){return @[@{@"id":@"L1",@"title":@"One"}];}
void TIORemindersFetch(NSArray<NSString *> *lists,BOOL everyList,void(^done)(NSArray<NSDictionary *> *)){(void)lists;(void)everyList;Reads++;dispatch_async(dispatch_get_main_queue(),^{done(@[@{@"id":@"r1",@"title":@"synthetic",@"completed":@NO}]);});}
BOOL TIORemindersSetCompleted(NSString *ident,NSString *ext,BOOL completed){(void)ident;(void)ext;(void)completed;return YES;}
void TIORemindersObserveChanges(void){}
static NSUInteger Stage;NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@(Stage)};}
// What Glasses runtime links to beside the status question.
void TDPDiagRecord(NSString *event,NSDictionary *values){(void)event;(void)values;}
BOOL TMMusicReply(NSDictionary *e,NSDictionary **out){(void)e;(void)out;return NO;}
BOOL TNVDecodeReply(NSDictionary *e,TNReply *out){(void)e;(void)out;return NO;}
void TIOMenuLayoutSetCapsSource(uint32_t(^caps)(void)){(void)caps;}
void TIOMediaSetCapsSource(uint32_t(^caps)(double),BOOL(^refresh)(void)){(void)caps;(void)refresh;}
UIViewController *TDPhoneController(TDPhoneRun *run,TDRuntimeSession *runtime,BOOL statusOnly){(void)run;(void)runtime;(void)statusOnly;return nil;}

static NSArray<NSNumber *> *Sent(void){   // the types of the to-do messages that reached RayNeo's connection
 NSMutableArray *types=[NSMutableArray new];
 for(NSUInteger i=0;i<Calls.count;i++)if([Calls[i] isEqual:@"business 22"])[types addObject:TIOTodoEnvelope(Payloads[i])[@"type"]];
 return types;
}
static BOOL Held(void){   // the RayNeo app sends its list
 id call=[FlutterMethodCall methodCallWithMethodName:@"rayneonet_sendMessage" arguments:@{@"deviceId":Peer,@"businessId":@22,@"payload":[FlutterStandardTypedData typedDataWithBytes:TIOTodoFrame(6,TIOTodoListBodies(@[],1,8192)[0])]}];
 __block id answer=nil;BOOL held=TIORemindersHoldCall(call,^(id v){answer=v;});CHECK(!held||[answer[@"success"] isEqual:@YES]);return held;
}
static NSDictionary *Page(void){__block NSDictionary *last=nil;TIORemindersPageFacts(^(NSDictionary *f){last=f;});Spin(0.05);return last;}
// reminders-state.json is kept out of backups; its folder is not. inode: the file's number, to tell a rewrite.
static NSString *StatePath(void){return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/reminders-state.json"];}
static BOOL Excluded(NSString *path){NSNumber *v=nil;[[NSURL fileURLWithPath:path] getResourceValue:&v forKey:NSURLIsExcludedFromBackupKey error:nil];return v.boolValue;}
static NSNumber *Inode(void){return [NSFileManager.defaultManager attributesOfItemAtPath:StatePath() error:nil][NSFileSystemFileNumber];}
// ---- Back on RayNeo's own firmware ----
static BOOL Offered(void){for(NSDictionary *s in TIORemindersPageSections(Page()))for(NSDictionary *r in s[@"rows"])if([r[@"id"] isEqual:@"giveBack"])return YES;return NO;}
static TIORemindersMode Mode(void){return [Page()[@"mode"] integerValue];}
static TDCommand Question;   // the last one that went out
static void Ask(void){
 CHECK(TDGlassesAsk()==TDAskedOut);NSData *d=Payloads.lastObject;CHECK([Calls.lastObject isEqual:@"turbo-diagnostics.tdg"]&&td_command_decode(d.bytes,d.length,&Question));Spin(0.05);
}
static void FileEnds(BOOL well){CHECK(TDDiagnosticsConsume(@{@"eventType":well?@"fileShareSuccess":@"fileShareFailed",@"device":@{@"id":Peer},@"role":@"sender",@"taskId":[NSString stringWithFormat:@"native-%lu",(unsigned long)Calls.count],@"fileName":@"turbo-diagnostics.tdg"}));}
static NSUInteger Told;      // how often the page heard that it has to look again
// The glasses take the question and say nothing. known: they were known until now, and then that is not enough.
static void Silence(BOOL known){
 Ask();CHECK(!Offered());FileEnds(YES);Spin(2);CHECK(TDGlassesAsking()&&!Offered());NSUInteger told=Told;Spin(1.2);CHECK(!TDGlassesAsking());Spin(0.05);CHECK(!TIOGlassesOpen()&&Told>told&&Offered()==!known);
}
// A message as the hook hands it on: Glasses runtime reads the status answer, and everything is heard. readable: else with a bit this build doesn't know.
static void Answer(BOOL readable){
 TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=Question.session,.sequence=Question.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT};memset(s.build_sha,0x44,32);
 uint8_t raw[TD_WIRE_BYTES];CHECK(td_encode(&s,raw,sizeof raw));if(!readable)raw[0]^=1;
 NSMutableString *hex=[NSMutableString new];for(NSUInteger i=0;i<sizeof raw;i++)[hex appendFormat:@"%02x",raw[i]];
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26,0xb4,4} length:7];[pb appendData:[[NSString stringWithFormat:@"{\"cmd\":\"turbo_diagnostics_v1\",\"payload\":{\"data\":\"%@\"}}",hex] dataUsingEncoding:NSUTF8StringEncoding]];
 NSDictionary *e=@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":pb}};
 TDGlassesHeard(e);CHECK(TDDiagnosticsConsume(e)==readable);Spin(0.05);
}
static void Relink(void){TIOProtocolObserveLink(LinkEvent(NO));CHECK(!Offered());TIOProtocolObserveLink(LinkEvent(YES));Spin(0.05);}
static void BackOnStock(void){
 [NSNotificationCenter.defaultCenter addObserverForName:TIORemindersStatusDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;Told++;}];
 // A list is on the glasses, then the switch goes off. Known glasses are being cleared as always: nothing to give back, and a stray call does nothing.
 Known(YES);TIORemindersSetShown(YES);Spin(1);
 CHECK(TIORemindersConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@22,@"deviceId":Peer,@"payload":TIOTodoFrame(16,@{@"batchNo":@1,@"isLastBatch":@YES,@"needFullData":@NO,@"chunkInfo":@{},@"dataList":@[]})}}));
 Spin(1);CHECK([Sent() containsObject:@6]);
 TIORemindersSetShown(NO);CHECK(Mode()==TIORemindersModeClearing&&!Offered());TIORemindersGiveBack();CHECK(Mode()==TIORemindersModeClearing&&Held());
 // An install was authorized, and the glasses come back: not known, and nobody has asked them. It may be our own firmware.
 Known(NO);Relink();CHECK(Mode()==TIORemindersModeClearing&&!Offered()&&Held());
 // It is: the answer opens the gate, and the clearing goes on by itself.
 Ask();FileEnds(YES);CHECK(!Offered());Answer(YES);CHECK(TIOGlassesOpen()&&!Offered());
 // Known until the question: one lost answer doesn't say that the firmware is another one. A second one counts.
 Relink();Silence(YES);Silence(NO);Relink();
 // Our firmware with an answer that this build can't read counts as no answer, and still it is ours.
 Ask();FileEnds(YES);Answer(NO);Spin(3.4);CHECK(!TDGlassesAsking()&&!TIOGlassesOpen()&&!Offered());TIORemindersGiveBack();CHECK(Mode()==TIORemindersModeClearing);Relink();
 // A question whose file failed says nothing.
 Ask();FileEnds(NO);Spin(0.05);CHECK(!TDGlassesAsking()&&!Offered());
 // Silent: offered. Each of these ends it: an answer that comes too late, the app leaving the screen, other glasses, an install, a lost link.
 Silence(NO);Answer(YES);CHECK(!Offered());Relink();
 Silence(NO);NSUInteger told=Told;[NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];Spin(0.05);CHECK(!Offered()&&Told>told);
 Silence(NO);TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":@"glasses-2",@"businessId":@20});CHECK(!Offered());told=Told;Spin(1.2);CHECK(Told>told);TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":Peer,@"businessId":@20});CHECK(!Offered());
 Silence(NO);Stage=1;CHECK(!Offered());TIORemindersGiveBack();Stage=0;CHECK(Mode()==TIORemindersModeClearing);
 // Until it is used the RayNeo app's list stays here. Then it passes, nothing of ours went out for it, and the state is forgotten.
 Silence(NO);CHECK(Held()&&[NSFileManager.defaultManager fileExistsAtPath:StatePath()]);NSUInteger sent=Sent().count;
 TIORemindersGiveBack();Spin(0.05);
 CHECK(Mode()==TIORemindersModeOff&&!Offered()&&!Held()&&Sent().count==sent&&![NSFileManager.defaultManager fileExistsAtPath:StatePath()]);
}
static void Forget(void){for(NSString *k in @[@"TIORemindersMode",@"TIORemindersLists"])[NSUserDefaults.standardUserDefaults removeObjectForKey:k];}

int main(void){@autoreleasepool{
 CHECK([NSHomeDirectory() containsString:@"catalyst-home"]);Forget();atexit(Forget);Features=Gate=YES;
 [NSFileManager.defaultManager removeItemAtPath:StatePath() error:nil];
 TIORemindersStart();StockConnects();Known(YES);Spin(2.5);
 // Off, with access to Reminders and with known glasses: nothing read, nothing sent, nothing held. The page shows the lists alone.
 CHECK(!Sent().count&&!Held());
 NSDictionary *page=Page();CHECK([page[@"lists"] count]==1&&!page[@"counts"]&&!page[@"failed"]&&Reads==0);
 // On, but the glasses aren't known (they were flashed, say): they get nothing, and the RayNeo app's list stays here.
 Known(NO);TIORemindersSetShown(YES);Spin(2.5);
 CHECK(!Sent().count&&Held());
 // Known again: the state and the question, by itself.
 Known(YES);Spin(2.5);
 CHECK([Sent() isEqual:(@[@9,@15])]&&Reads>0);
 CHECK([Page()[@"counts"][@"open"] isEqual:@1]);
 // The glasses' answer stays from the RayNeo app; another question's doesn't.
 CHECK(!TIORemindersConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@21,@"deviceId":Peer,@"payload":[NSData data]}}));
 TIORemindersSetShown(NO);Spin(0.05);CHECK(!Held());
 // The state file Save writes is out of backups after a write and after a rewrite (a new file); its folder is not; nil removes it.
 NSData *keep=[NSFileManager.defaultManager contentsAtPath:StatePath()];
 TIORemindersWriteStateFile([@"{\"a\":1}" dataUsingEncoding:NSUTF8StringEncoding]);NSNumber *first=Inode();
 CHECK(first&&Excluded(StatePath())&&!Excluded(StatePath().stringByDeletingLastPathComponent));
 TIORemindersWriteStateFile([@"{\"a\":2}" dataUsingEncoding:NSUTF8StringEncoding]);
 CHECK(Inode()&&![Inode() isEqual:first]&&Excluded(StatePath())&&!Excluded(StatePath().stringByDeletingLastPathComponent));
 TIORemindersWriteStateFile(keep);CHECK(keep?Excluded(StatePath()):![NSFileManager.defaultManager fileExistsAtPath:StatePath()]);
 BackOnStock();
 printf("PASS: reminders runtime: nothing read, sent or held before the switch is on, nothing to glasses that aren't known, the question once they are, and the list given back by hand only to glasses that left the user's question without an answer (%u checks)\n",Checks);
}return 0;}
