// C40: Glasses runtime, the one page that may still ask the glasses something on a host without features. The real page
// (TDPhoneUI.m, Mac Catalyst's UIKit), the real TDPhoneBridge.m, session and file transport and ProtocolContext.m.
// argv: off | on. Off: opening the page sends nothing and says so; one tap on Refresh status sends one file, the status question;
// the language row, the wheel calibration, the collection, the integrity part and sharing are not there, and their commands do
// not go out when the code behind them is called anyway; without an answer the page says what to do. On: the page as before C40.
// gate: every name is on as on 1.0.37 one day. What a tapped question's ending does to the gate, with the real memory of known glasses.
#import "FeaturesOffHarness.h"
#import <UIKit/UIKit.h>
#import "TDPhoneBridge.h"
#import "TDPhoneRun.h"
#import "TIOLanguage.h"
#import "TIOConfirm.h"
#import "LanguageFlag.h"
#import "MusicBridge.h"
#import "MenuLayout.h"
#import "MediaSwitch.h"
#import "NativeNavigation.h"
#import "ExperimentalOTAFlash.h"
#import "GlassesVersion.h"
#include "knob_calibration.h"

static int Stage;NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@(Stage)};}
void TDPDiagRecord(NSString *event,NSDictionary *values){(void)event;(void)values;}
BOOL TMMusicReply(NSDictionary *e,NSDictionary **out){(void)e;(void)out;return NO;}
BOOL TNVDecodeReply(NSDictionary *e,TNReply *out){(void)e;(void)out;return NO;}
void TIOMenuLayoutSetCapsSource(uint32_t(^caps)(void)){(void)caps;}
void TIOMediaSetCapsSource(uint32_t(^caps)(double),BOOL(^refresh)(void)){(void)caps;(void)refresh;}
TIOGlassesSystem TIOGlassesSystemNow(void){return TIOGlassesSystemOld;} NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem system){(void)system;return key;}   // glasses on 1.0.6.11: the page has its old rows and texts
static NSUInteger Synced;void TIOLanguageFlagSync(void){Synced++;}
void TIONotice(UIViewController *h,NSString *t,NSString *m){(void)h;(void)t;(void)m;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}   // the (i) beside the share button

static UITableViewController *Page;
static NSString *Intro(void){return [[Page valueForKey:@"intro"] text];}
static UITableViewCell *Cell(NSInteger section,NSInteger row){return [Page tableView:Page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];}
static NSArray<NSString *> *Headers(void){NSMutableArray *a=[NSMutableArray new];for(NSInteger i=0;i<[Page numberOfSectionsInTableView:Page.tableView];i++)[a addObject:[Page tableView:Page.tableView titleForHeaderInSection:i]];return a;}
// Every row's title and, where a switch stands in the row, the word "switch"; and the identifiers of the rows that act.
static NSArray<NSString *> *Titles(void){NSMutableArray *a=[NSMutableArray new];for(NSInteger s=0;s<[Page numberOfSectionsInTableView:Page.tableView];s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++){UITableViewCell *c=Cell(s,r);[a addObject:c.textLabel.text?:@""];if(c.accessibilityIdentifier)[a addObject:c.accessibilityIdentifier];if([c.accessoryView isKindOfClass:UISwitch.class])[a addObject:@"switch"];}return a;}
static void Tap(NSInteger section,NSInteger row){[Page tableView:Page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];Spin(0.05);}
static TDCommand Last(void){TDCommand q={0};NSData *d=Payloads.lastObject;CHECK(d.length==TDQ_BYTES&&td_command_decode(d.bytes,d.length,&q));return q;}
// The file went through, and the glasses with Cuckoo OS answer the last question.
static void FileEnds(BOOL well){Spin(0.05);/* RayNeo's answer to the call comes first */CHECK(TDDiagnosticsConsume(@{@"eventType":well?@"fileShareSuccess":@"fileShareFailed",@"device":@{@"id":Peer},@"role":@"sender",@"taskId":[NSString stringWithFormat:@"native-%lu",(unsigned long)Calls.count],@"fileName":@"turbo-diagnostics.tdg"}));}
static void FileDone(void){FileEnds(YES);}
static unsigned Result;static uint8_t BuildByte=0x44;static TDCommand Asked;   // Asked: an older question to answer instead of the last one
static void Answer(uint32_t state){
 TDCommand q=Asked.session?Asked:Last();TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=q.session,.sequence=q.sequence,.caps=TD_CAPS_SENT|state,.detent=TK_DETENT_DEFAULT,.calibration_result=Result};memset(s.build_sha,BuildByte,32);
 uint8_t raw[TD_WIRE_BYTES];CHECK(td_encode(&s,raw,sizeof raw));NSMutableString *hex=[NSMutableString new];for(NSUInteger i=0;i<sizeof raw;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[[NSString stringWithFormat:@"{\"cmd\":\"turbo_diagnostics_v1\",\"payload\":{\"data\":\"%@\"}}",hex] dataUsingEncoding:NSUTF8StringEncoding];CHECK(json.length==564);
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26,0xb4,4} length:7];[pb appendData:json];
 CHECK(TDDiagnosticsConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":pb}}));
}
static void Refresh(void){Spin(1.2);}   // the page's own timer
static BOOL InMemory(void){return [TIOGlassesKnown.shared known:Peer];}
static void Gates(void){
 TDRuntimeSession *(^session)(void)=^TDRuntimeSession *{return TDGlassesSession(NULL);};
 // Opening the page asks nothing, and the automatic question is refused and leaves nothing open.
 CHECK(Calls.count==0&&!TDGlassesCapsRefresh()&&Calls.count==0&&TDDiagnosticsPauseForOTA()&&Headers().count==3);
 // 1. One tap, one file. The answer opens the gate, features may then ask by themselves, and a new page has every part and asks nothing.
 Tap(0,0);CHECK(Calls.count==1&&Last().op==TDQ_STATUS&&!TIOGlassesOpen());FileDone();Answer(0);CHECK(TIOGlassesOpen()&&InMemory()&&TDGlassesCaps());
 Refresh();CHECK(Headers().count==6&&Page.navigationItem.rightBarButtonItem&&Calls.count==1);   // the same page, now whole
 [Page viewWillDisappear:NO];Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(0.1);CHECK(Headers().count==6&&Calls.count==1);
 CHECK(TDGlassesCapsRefresh()&&Calls.count==2);FileDone();Answer(0);CHECK(TIOGlassesOpen());
 // 2. The entry goes: the features see no glasses at once, and calibration and collection go out no more. The page still shows the status.
 Known(NO);CHECK(!TIOGlassesOpen()&&!TDGlassesCaps()&&!TDGlassesBuild()&&TDGlassesBackupLook()&&!TDGlassesCapsRefresh()&&![session() beginCalibration]&&Calls.count==2&&TDDiagnosticsPauseForOTA());
 // 3. "Blocked" opens it: it names the build.
 BuildByte=0x55;CHECK(TDGlassesAsk()==TDAskedOut&&Calls.count==3&&!TDGlassesAskProblem());FileDone();Result=TK_BLOCKED;Answer(0);Result=TK_OK;BuildByte=0x44;CHECK(TIOGlassesOpen()&&InMemory()&&!TDGlassesAskProblem());
 Refresh();CHECK([Cell(0,0).detailTextLabel.text isEqual:TIOText(@"tmg4.runtime.state.blocked")]&&[Cell(0,1).detailTextLabel.text containsString:@"5555"]);
 // 4. A build of zeros is not ours: it closes the gate, and opens none.
 BuildByte=0;CHECK(TDGlassesAsk()==TDAskedOut);FileDone();Answer(0);CHECK(!TIOGlassesOpen()&&!InMemory()&&[TDGlassesAskProblem() isEqual:TIOText(@"hub.ask.other")]);
 CHECK(TDGlassesAsk()==TDAskedOut);FileDone();Answer(0);CHECK(!TIOGlassesOpen());BuildByte=0x44;
 // 5. An answer to an older question opens nothing.
 Asked=Last();CHECK(TDGlassesAsk()==TDAskedOut);FileDone();Answer(0);CHECK(!TIOGlassesOpen()&&session().pending);Asked=(TDCommand){0};Answer(0);CHECK(TIOGlassesOpen());
 // 6. The file fails, or the link is lost: the entry stays, also when an answer comes after the loss; a lost link's answer makes none either.
 CHECK(TDGlassesAsk()==TDAskedOut);FileEnds(NO);CHECK(session().ending==TDStatusNotDelivered&&TIOGlassesOpen()&&TDDiagnosticsPauseForOTA());
 CHECK(TDGlassesAsk()==TDAskedOut);FileDone();TIOProtocolObserveLink(LinkEvent(NO));TIOProtocolObserveLink(LinkEvent(YES));Spin(4.2);CHECK(session().ending==TDStatusInterrupted&&TIOGlassesOpen());
 Known(NO);CHECK(TDGlassesAsk()==TDAskedOut);TIOProtocolObserveLink(LinkEvent(NO));TIOProtocolObserveLink(LinkEvent(YES));FileDone();Answer(0);CHECK(session().ending==TDStatusAnswered&&!TIOGlassesOpen());
 // 7. Silent. An automatic question that nobody answers costs known glasses nothing; a tapped one closes the gate, 3 s after the file's
 //    end and not before; a tap on an open automatic question makes it a tapped one, without a second file.
 Known(YES);NSUInteger calls=Calls.count;CHECK(TDGlassesCapsRefresh());FileDone();Spin(4.2);CHECK(session().ending==TDStatusSilent&&TIOGlassesOpen()&&Calls.count==calls+1);
 CHECK(TDGlassesCapsRefresh()&&TDGlassesAsk()==TDAskedOut&&Calls.count==calls+2);Spin(3.5);CHECK(session().pending&&TIOGlassesOpen());FileDone();Spin(2);CHECK(session().pending&&TIOGlassesOpen());
 Spin(2.2);CHECK(session().ending==TDStatusSilent&&!TIOGlassesOpen()&&!InMemory());
 // 8. While an install is confirmed, started or stopped no question goes out, and the caller learns which it is.
 calls=Calls.count;const TDAsked stages[]={TDAskedInstallConfirmed,TDAskedInstallStarted,TDAskedInstallStopped};
 for(Stage=1;Stage<=3;Stage++){CHECK(TDGlassesAsk()==stages[Stage-1]&&Calls.count==calls);Tap(0,0);CHECK(Calls.count==calls&&[Intro() isEqual:TDAskedText(stages[Stage-1])]);}Stage=0;
 // 9. The page was opened with one pair, RayNeo goes on to another: the tap asks the new one, and the page shows its answer.
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});CHECK(TDGlassesAsk()==TDAskedNoGlasses);
 Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];StockConnects();Tap(0,0);CHECK(Calls.count==calls+1&&[Page valueForKey:@"runtime"]==session());
 // 10. No word of the file: RayNeo may still hold it, so it is stuck after 15 s, the wizard stays shut and the entry stays.
 Known(YES);Spin(16.5);CHECK(session().ending==TDStatusStuck&&TIOGlassesOpen()&&!TDDiagnosticsPauseForOTA()&&TDGlassesAsk()==TDAskedNotNow);FileDone();CHECK(TDDiagnosticsPauseForOTA());
 printf("PASS: the gate and the status question (%u checks)\n",Checks);
}

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"off")||!strcmp(argv[1],"on")||!strcmp(argv[1],"gate")));Features=strcmp(argv[1],"off")!=0;Gate=!strcmp(argv[1],"gate");
 TIOSetUILanguageOverride(@"en");StockConnects();
 Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(1.3);   // its refresh timer runs once
 TDRuntimeSession *runtime=[Page valueForKey:@"runtime"];TDPhoneRun *run=[Page valueForKey:@"run"];
 if(Gate){Gates();return 0;}
 NSArray *acting=@[@"language-sync",@"knob-start",@"knob-finish",@"knob-cancel",@"switch"];
 if(Features){
  // As before: the page asks at once, has its six parts, the share button and every action.
  CHECK([Calls isEqual:@[@"turbo-diagnostics.tdg"]]&&Last().op==TDQ_STATUS);
  CHECK(Headers().count==6&&Page.navigationItem.rightBarButtonItem!=nil&&[Intro() isEqual:TIOText(@"tmg4.runtime.intro")]);
  CHECK([[Page tableView:Page.tableView titleForFooterInSection:0] isEqual:TIOText(@"tmg4.runtime.footer")]);
  for(NSString *a in acting)CHECK([Titles() containsObject:a]);CHECK([Page tableView:Page.tableView numberOfRowsInSection:0]==8);
  FileDone();Answer(TD_STATE_OWN_BTC);CHECK([Cell(0,8).accessibilityIdentifier isEqual:@"runtime-spare-bluetooth"]);
  Tap(0,7);CHECK(Synced==1);Tap(2,2);CHECK(Calls.count==2&&Last().op==TDQ_KNOB_START);
  printf("PASS: features on: the page asks when it opens and keeps its six parts (%u checks)\n",Checks);return 0;
 }
 // 1. Open, unused: nothing went out, and the line on top says so. Three parts, nothing that acts but Refresh status, no share.
 CHECK(Calls.count==0&&TDDiagnosticsPauseForOTA());CHECK([Intro() isEqual:TIOText(@"runtime.recorder.intro")]&&[Intro() containsString:@"Nothing is asked until you tap"]);
 CHECK([Headers() isEqual:(@[TIOText(@"tmg4.runtime.status"),TIOText(@"backup.title"),TIOText(@"资源与耗时")])]);
 CHECK([[Page tableView:Page.tableView titleForFooterInSection:0] isEqual:TIOText(@"runtime.recorder.footer")]&&Page.navigationItem.rightBarButtonItem==nil);
 CHECK([Page tableView:Page.tableView numberOfRowsInSection:0]==7&&[Cell(0,0).accessibilityIdentifier isEqual:@"runtime-refresh"]);
 for(NSString *a in acting)CHECK(![Titles() containsObject:a]);CHECK(![Titles() containsObject:TIOText(@"tmg4.runtime.sync")]);
 // 2. Every row but the first does nothing when tapped.
 for(NSInteger s=0;s<3;s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++)if(s||r)Tap(s,r);
 CHECK(Calls.count==0&&Synced==0);
 // 3. One tap, one file: the status question. Glasses with Cuckoo OS answer it; the Bluetooth line then stands in the last row.
 Tap(0,0);CHECK([Calls isEqual:@[@"turbo-diagnostics.tdg"]]&&Last().op==TDQ_STATUS);CHECK([Intro() isEqual:TIOText(@"runtime.recorder.intro")]);
 Tap(0,0);CHECK(Calls.count==1);   // one question at a time
 FileDone();Answer(TD_STATE_OWN_BTC);Refresh();CHECK(Calls.count==1&&TDDiagnosticsPauseForOTA()&&[Intro() isEqual:TIOText(@"runtime.recorder.intro")]);
 CHECK([Cell(0,1).detailTextLabel.text hasPrefix:@"TMG6"]&&[Page tableView:Page.tableView numberOfRowsInSection:0]==8&&[Cell(0,7).accessibilityIdentifier isEqual:@"runtime-spare-bluetooth"]);
 // 4. The commands of the parts that are gone do not go out either, and none of them leaves the wizard closed.
 CHECK(![runtime beginCalibration]);[runtime finishCalibration];[runtime cancelCalibration];CHECK(![run start]);[run stop:@"user_stop"];CHECK(!TDGlassesCapsRefresh());Spin(0.1);
 CHECK(Calls.count==1&&TDDiagnosticsPauseForOTA());
 // 5. Glasses with the original firmware: the file arrives, no answer within 3 s. The page says what to do before the wizard.
 Tap(0,0);CHECK(Calls.count==2&&Last().op==TDQ_STATUS&&[Intro() isEqual:TIOText(@"runtime.recorder.intro")]);
 FileDone();Spin(4.2);CHECK(Calls.count==2&&runtime.unanswered&&runtime.ending==TDStatusSilent&&[Intro() isEqual:TIOText(@"ota.look.silent")]);
 CHECK(TDDiagnosticsPauseForOTA());   // the file is through, so nothing holds the wizard back
 // 6. The page goes and comes back: nothing is asked, the advice is still there.
 [Page viewWillDisappear:NO];Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(1.2);
 CHECK(Calls.count==2&&[Intro() isEqual:TIOText(@"ota.look.silent")]);
 printf("PASS: features off: 0 calls on opening, one per tap, the status question alone (%u checks)\n",Checks);
}return 0;}
