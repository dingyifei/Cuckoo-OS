// C40: Glasses runtime, the one page that may still ask the glasses something on a host without features. The real page
// (TDPhoneUI.m, Mac Catalyst's UIKit), the real TDPhoneBridge.m, session and file transport and ProtocolContext.m.
// argv: off | on. Off: opening the page sends nothing and says so; one tap on Refresh status sends one file, the status question;
// the language row, the wheel calibration, the collection, the integrity part and sharing are not there, and their commands do
// not go out when the code behind them is called anyway; without an answer the page says what to do. On: the page as before C40.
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

NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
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
static void FileDone(void){CHECK(TDDiagnosticsConsume(@{@"eventType":@"fileShareSuccess",@"device":@{@"id":Peer},@"role":@"sender",@"taskId":[NSString stringWithFormat:@"native-%lu",(unsigned long)Calls.count],@"fileName":@"turbo-diagnostics.tdg"}));}
static void Answer(uint32_t state){
 TDCommand q=Last();TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=q.session,.sequence=q.sequence,.caps=TD_CAPS_SENT|state,.detent=TK_DETENT_DEFAULT};memset(s.build_sha,0x44,32);
 uint8_t raw[TD_WIRE_BYTES];CHECK(td_encode(&s,raw,sizeof raw));NSMutableString *hex=[NSMutableString new];for(NSUInteger i=0;i<sizeof raw;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[[NSString stringWithFormat:@"{\"cmd\":\"turbo_diagnostics_v1\",\"payload\":{\"data\":\"%@\"}}",hex] dataUsingEncoding:NSUTF8StringEncoding];CHECK(json.length==564);
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26,0xb4,4} length:7];[pb appendData:json];
 CHECK(TDDiagnosticsConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":pb}}));
}
static void Refresh(void){Spin(1.2);}   // the page's own timer

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"off")||!strcmp(argv[1],"on")));Features=!strcmp(argv[1],"on");
 TIOSetUILanguageOverride(@"en");StockConnects();
 Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(1.3);   // its refresh timer runs once
 TDRuntimeSession *runtime=[Page valueForKey:@"runtime"];TDPhoneRun *run=[Page valueForKey:@"run"];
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
 // 5. Glasses with the original firmware: no answer within 3 s. The page says what to do before the wizard, and the wizard stays
 //    closed while the file may still be under way.
 Tap(0,0);CHECK(Calls.count==2&&Last().op==TDQ_STATUS&&[Intro() isEqual:TIOText(@"runtime.recorder.intro")]);
 Spin(4.2);CHECK(Calls.count==2&&runtime.unanswered&&[Intro() isEqual:TIOText(@"runtime.recorder.noAnswer")]&&[Intro() containsString:@"Close RayNeo completely"]);
 CHECK(!TDDiagnosticsPauseForOTA());
 // 6. The page goes and comes back: nothing is asked, the advice is still there.
 [Page viewWillDisappear:NO];Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(1.2);
 CHECK(Calls.count==2&&[Intro() isEqual:TIOText(@"runtime.recorder.noAnswer")]);
 printf("PASS: features off: 0 calls on opening, one per tap, the status question alone (%u checks)\n",Checks);
}return 0;}
