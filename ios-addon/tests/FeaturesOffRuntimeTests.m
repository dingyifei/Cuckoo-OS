// Glasses runtime, the one page that may still ask the glasses something on a host without features. The real page
// (TDPhoneUI.m, Mac Catalyst's UIKit), the real TDPhoneBridge.m, session and file transport and ProtocolContext.m.
// argv: off | on | gate | look. Off: opening the page sends nothing and says so; one tap on Refresh status sends one file, the status question;
// the language row, the wheel calibration, the collection, the integrity part and sharing are not there, and their commands do
// not go out when the code behind them is called anyway; without an answer the page says what to do. On: the whole page.
// look: the firmware wizard's look at the recovery backup (OTAWizardLook.m) and the one way to authorize, over the same real parts.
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
#import "OTAWizardLook.h"
#import "OTAWizardModel.h"
#include "knob_calibration.h"
#include "backup_word.h"

BOOL TIOOTAAutoUpdateDisabled(NSDictionary *prefs){(void)prefs;return YES;}
static int Backup=-1;   // the state of the recovery backup in the next answer (TDBackupRefresh), -1: none reported
static BOOL Time;static uint8_t Present=7;   // the next answer's backup ran out of time, after this many of its 7 files
static int Stage,Slices;NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@(Stage),@"validatedSlices":@(Slices)};}
void TDPDiagRecord(NSString *event,NSDictionary *values){(void)event;(void)values;}
BOOL TMMusicReply(NSDictionary *e,NSDictionary **out){(void)e;(void)out;return NO;}
BOOL TNVDecodeReply(NSDictionary *e,TNReply *out){(void)e;(void)out;return NO;}
void TIOMenuLayoutSetCapsSource(uint32_t(^caps)(void)){(void)caps;}
void TIOMediaSetCapsSource(uint32_t(^caps)(double),BOOL(^refresh)(void)){(void)caps;(void)refresh;}
TIOGlassesSystem TIOGlassesSystemNow(void){return TIOGlassesSystemOld;} NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem system){(void)system;return key;}   // glasses on 1.0.6.11: the page has its old rows and texts
static NSUInteger MotionReads;void TIOGlassesLockReadCheck(void){MotionReads++;}
NSArray<NSArray<NSString *> *> *TIOGlassesLockCheckRows(void){return @[@[@"Head motion",@"On",@"runtime-motion"]];}
static NSUInteger Synced;void TIOLanguageFlagSync(void){Synced++;}
void TIONotice(UIViewController *h,NSString *t,NSString *m){(void)h;(void)t;(void)m;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}   // the (i) beside the share button

static UITableViewController *Page;
static NSString *Intro(void){return [[Page valueForKey:@"intro"] text];}
static UITableViewCell *Cell(NSInteger section,NSInteger row){return [Page tableView:Page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];}
static NSArray<NSString *> *Headers(void){NSMutableArray *a=[NSMutableArray new];for(NSInteger i=0;i<[Page numberOfSectionsInTableView:Page.tableView];i++)[a addObject:[Page tableView:Page.tableView titleForHeaderInSection:i]];return a;}
// Every row's title and, where a switch stands in the row, the word "switch"; and the identifiers of the rows that act.
static NSArray<NSString *> *Titles(void){NSMutableArray *a=[NSMutableArray new];for(NSInteger s=0;s<[Page numberOfSectionsInTableView:Page.tableView];s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++){UITableViewCell *c=Cell(s,r);[a addObject:c.textLabel.text?:@""];if(c.accessibilityIdentifier)[a addObject:c.accessibilityIdentifier];if([c.accessoryView isKindOfClass:UISwitch.class])[a addObject:@"switch"];}return a;}
// The row "Firmware and build", and what it says with a name and a code, without a counted answer, and while a question is out.
static NSString *Firmware(void){return Cell(0,1).detailTextLabel.text;}
static BOOL Runs(NSString *name,NSString *code){return [Firmware() isEqual:[NSString stringWithFormat:@"%@\n%@",name,code]];}
static BOOL NotKnown(void){return [Firmware() isEqual:@"Not known"];}
static BOOL Reading(void){return [Firmware() isEqual:TIOText(@"tmg4.runtime.state.querying")];}
static NSString *Digits(NSString *digit){return [@"" stringByPaddingToLength:64 withString:digit startingAtIndex:0];}
static void Tap(NSInteger section,NSInteger row){[Page tableView:Page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];Spin(0.05);}
static TDCommand Last(void){TDCommand q={0};NSData *d=Payloads.lastObject;CHECK(d.length==TDQ_BYTES&&td_command_decode(d.bytes,d.length,&q));return q;}
// The file went through, and the glasses with Cuckoo OS answer the last question.
static void FileEnds(BOOL well){Spin(0.05);/* RayNeo's answer to the call comes first */CHECK(TDDiagnosticsConsume(@{@"eventType":well?@"fileShareSuccess":@"fileShareFailed",@"device":@{@"id":Peer},@"role":@"sender",@"taskId":[NSString stringWithFormat:@"native-%lu",(unsigned long)Calls.count],@"fileName":@"turbo-diagnostics.tdg"}));}
static void FileDone(void){FileEnds(YES);}
static unsigned Result;static uint8_t BuildByte=0x44;static NSString *BuildCode;   // the build of the next answer: 32 times one byte, or these 64 hex digits
static TDCommand Asked;   // Asked: an older question to answer instead of the last one
static int Language=-1;static uint8_t Source;   // the language the next answer names, and where it is from; -1: none named
static void Answer(uint32_t state){
 TDCommand q=Asked.session?Asked:Last();TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=q.session,.sequence=q.sequence,.caps=TD_CAPS_SENT|state,.detent=TK_DETENT_DEFAULT,.calibration_result=Result};memset(s.build_sha,BuildByte,32);
 for(unsigned i=0;BuildCode&&i<32;i++)s.build_sha[i]=(uint8_t)strtoul([BuildCode substringWithRange:NSMakeRange(2*i,2)].UTF8String,NULL,16);
 if(Backup>=0){s.extension_valid=TD_EXT_BACKUP;s.backup=(TDBackupWord){.flags=TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME|(Time?TD_BK_TIME:0)|(uint32_t)Backup<<TD_BK_REFRESH_SHIFT,.items=7,.members=7,.present=Present,.bytes=13115972u,.free_kib=5000,.total_kib=18432,.ms=40};}
 if(Language>=0){s.extension_valid|=TD_EXT_LANGUAGE;s.language=(uint8_t)Language;s.language_source=Source;}
 uint8_t raw[TD_WIRE_BYTES];CHECK(td_encode(&s,raw,sizeof raw));NSMutableString *hex=[NSMutableString new];for(NSUInteger i=0;i<sizeof raw;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[[NSString stringWithFormat:@"{\"cmd\":\"turbo_diagnostics_v1\",\"payload\":{\"data\":\"%@\"}}",hex] dataUsingEncoding:NSUTF8StringEncoding];CHECK(json.length==564);
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26,0xb4,4} length:7];[pb appendData:json];
 CHECK(TDDiagnosticsConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":pb}}));
}
static void Refresh(void){Spin(1.2);}   // the page's own timer
static BOOL InMemory(void){return [TIOGlassesKnown.shared known:Peer];}
// What an accepted answer tells those who wait for it: the pair, and the language of the glasses' pages only when they name it.
static void Posts(void){
 NSMutableArray *posts=[NSMutableArray new];id token=[NSNotificationCenter.defaultCenter addObserverForName:TDGlassesStatusDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){[posts addObject:n.userInfo?:@{}];}];
 void(^ask)(void)=^{[posts removeAllObjects];CHECK(TDGlassesCapsRefresh());FileDone();Answer(0);};
 ask();CHECK([posts isEqual:@[@{@"device":Peer}]]);
 const struct {int language;uint8_t source;NSString *from;} said[]={{1,1,@"tmg4.runtime.fromRayNeo"},{0,1,@"tmg4.runtime.fromRayNeo"},{1,2,@"tmg4.runtime.saved"},{0,0,@"tmg4.runtime.default"}};
 for(int i=0;i<4;i++){
  Language=said[i].language;Source=said[i].source;ask();CHECK(([posts isEqual:@[@{@"device":Peer,@"language":@(Language),@"language_source":@(Source)}]]));
  CHECK(([Cell(0,4).detailTextLabel.text isEqual:[NSString stringWithFormat:@"%@ · %@",TIOText(Language?@"tmg4.runtime.lang.zh":@"tmg4.runtime.lang.en"),TIOText(said[i].from)]]));
 }
 // "Blocked" is an accepted answer too. One to an older question is none, and says nothing.
 Language=1;Source=1;Result=TK_BLOCKED;ask();Result=TK_OK;CHECK(([posts isEqual:@[@{@"device":Peer,@"language":@1,@"language_source":@1}]]));
 Asked=Last();[posts removeAllObjects];CHECK(TDGlassesCapsRefresh());FileDone();Answer(0);CHECK(!posts.count);Asked=(TDCommand){0};Answer(0);CHECK(posts.count==1);
 Language=-1;[NSNotificationCenter.defaultCenter removeObserver:token];
}
static void Gates(void){
 TDRuntimeSession *(^session)(void)=^TDRuntimeSession *{return TDGlassesSession(NULL);};
 // Opening the page asks nothing, and the automatic question is refused and leaves nothing open.
 CHECK(Calls.count==0&&!TDGlassesCapsRefresh()&&Calls.count==0&&TDDiagnosticsPauseForOTA()&&Headers().count==3);
 // 1. One tap, one file. The answer opens the gate, features may then ask by themselves, and a new page has every part and asks nothing.
 Tap(0,0);CHECK(Calls.count==1&&Last().op==TDQ_STATUS&&!TIOGlassesOpen());FileDone();Answer(0);CHECK(TIOGlassesOpen()&&InMemory()&&TDGlassesCaps());
 Refresh();CHECK(Headers().count==7&&Page.navigationItem.rightBarButtonItem&&Calls.count==1);   // the same page, now whole
 [Page viewWillDisappear:NO];Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(0.1);CHECK(Headers().count==7&&Calls.count==1&&!MotionReads);   // opening asks nothing here, the head-motion check neither
 CHECK(TDGlassesCapsRefresh()&&Calls.count==2);FileDone();Answer(0);CHECK(TIOGlassesOpen());
 // 2. The entry goes: the features see no glasses at once, and calibration and collection go out no more. The page still shows the status.
 Known(NO);CHECK(!TIOGlassesOpen()&&!TDGlassesCaps()&&!TDGlassesBuild()&&TDGlassesBackupLook()&&!TDGlassesCapsRefresh()&&![session() beginCalibration]&&Calls.count==2&&TDDiagnosticsPauseForOTA());
 // 3. "Blocked" opens it: it names the build.
 BuildByte=0x55;CHECK(TDGlassesAsk()==TDAskedOut&&Calls.count==3&&!TDGlassesAskProblem());FileDone();Result=TK_BLOCKED;Answer(0);Result=TK_OK;BuildByte=0x44;CHECK(TIOGlassesOpen()&&InMemory()&&!TDGlassesAskProblem()&&TDGlassesRefused());
 Refresh();CHECK([Cell(0,0).detailTextLabel.text isEqual:TIOText(@"tmg4.runtime.state.blocked")]&&Runs(@"Cuckoo OS, unknown build",Digits(@"5")));
 // 4. A build of zeros is not ours: it closes the gate, and opens none.
 BuildByte=0;CHECK(TDGlassesAsk()==TDAskedOut);FileDone();Answer(0);CHECK(!TDGlassesRefused()&&!TIOGlassesOpen()&&!InMemory()&&[TDGlassesAskProblem() isEqual:TIOText(@"hub.ask.other")]&&NotKnown());
 CHECK(TDGlassesAsk()==TDAskedOut);FileDone();Answer(0);CHECK(!TIOGlassesOpen());BuildByte=0x44;
 // 5. An answer to an older question opens nothing.
 Asked=Last();CHECK(TDGlassesAsk()==TDAskedOut);FileDone();Answer(0);CHECK(!TIOGlassesOpen()&&session().pending);Asked=(TDCommand){0};Answer(0);CHECK(TIOGlassesOpen());
 // 6. The file fails, or the link is lost: the entry stays, also when an answer comes after the loss; a lost link's answer makes none either.
 CHECK(TDGlassesAsk()==TDAskedOut);FileEnds(NO);CHECK(session().ending==TDStatusNotDelivered&&TIOGlassesOpen()&&TDDiagnosticsPauseForOTA());
 CHECK(TDGlassesAsk()==TDAskedOut);FileDone();TIOProtocolObserveLink(LinkEvent(NO));TIOProtocolObserveLink(LinkEvent(YES));Spin(4.2);CHECK(session().ending==TDStatusInterrupted&&TIOGlassesOpen());
 Known(NO);CHECK(TDGlassesAsk()==TDAskedOut);TIOProtocolObserveLink(LinkEvent(NO));TIOProtocolObserveLink(LinkEvent(YES));FileDone();Answer(0);CHECK(session().ending==TDStatusAnswered&&!TIOGlassesOpen()&&[TDGlassesAskProblem() isEqual:TIOText(@"runtime.ask.interrupted")]);
 // Others are up meanwhile, so the link as a whole never goes down: these glasses' loss counts all the same. While none is up nothing is asked.
 NSDictionary *(^others)(BOOL)=^NSDictionary *(BOOL up){NSMutableDictionary *e=[LinkEvent(up) mutableCopy];e[@"device"]=@{@"id":@"glasses-2",@"isConnected":@(up)};return e;};
 Known(YES);TIOProtocolObserveLink(others(YES));CHECK(TDGlassesAsk()==TDAskedOut);FileDone();TIOProtocolObserveLink(LinkEvent(NO));CHECK(TIOProtocolLinkState()==TIOProtocolLinkUp);TIOProtocolObserveLink(LinkEvent(YES));Spin(4.2);
 CHECK(session().ending==TDStatusInterrupted&&TIOGlassesOpen()&&InMemory());TIOProtocolObserveLink(others(NO));
 NSUInteger none=Calls.count;TIOProtocolObserveLink(LinkEvent(NO));CHECK(TDGlassesAsk()==TDAskedNoGlasses&&Calls.count==none);TIOProtocolObserveLink(LinkEvent(YES));
 // 7. Silent. An automatic question that nobody answers costs known glasses nothing; a tapped one closes the gate, 3 s after the file's
 //    end and not before; a tap on an open automatic question makes it a tapped one, without a second file.
 Known(YES);NSUInteger calls=Calls.count;CHECK(TDGlassesCapsRefresh());FileDone();Spin(4.2);CHECK(session().ending==TDStatusSilent&&TIOGlassesOpen()&&Calls.count==calls+1);
 CHECK(TDGlassesCapsRefresh()&&TDGlassesAsk()==TDAskedOut&&Calls.count==calls+2);Spin(3.5);CHECK(session().pending&&TIOGlassesOpen());FileDone();Spin(2);CHECK(session().pending&&TIOGlassesOpen());
 Spin(2.2);CHECK(session().ending==TDStatusSilent&&!TIOGlassesOpen()&&!InMemory());
 // 8. While an install is confirmed, started or stopped no question goes out, and the caller learns which it is.
 calls=Calls.count;const TDAsked stages[]={TDAskedInstallConfirmed,TDAskedInstallStarted,TDAskedInstallStopped};
 CHECK(TDGlassesInstall()==TDInstallNone&&Calls.count==calls);
 for(Stage=1;Stage<=3;Stage++){CHECK(TDGlassesInstall()==(TDInstall)Stage&&Calls.count==calls&&TDGlassesAsk()==stages[Stage-1]&&Calls.count==calls);Tap(0,0);CHECK(Calls.count==calls&&[Intro() isEqual:TDAskedText(stages[Stage-1])]);}Stage=0;
 // 9. The page was opened with one pair, RayNeo goes on to another: the tap asks the new one, and the page shows its answer.
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});CHECK(TDGlassesAsk()==TDAskedNoGlasses);
 Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];StockConnects();Tap(0,0);CHECK(Calls.count==calls+1&&[Page valueForKey:@"runtime"]==session());
 // 10. No word of the file: RayNeo may still hold it, so it is stuck after 15 s, the wizard stays shut and the entry stays.
 Known(YES);Spin(16.5);CHECK(session().ending==TDStatusStuck&&TIOGlassesOpen()&&!TDDiagnosticsPauseForOTA()&&TDGlassesAsk()==TDAskedNotNow);FileDone();CHECK(TDDiagnosticsPauseForOTA());
 // 11. On this host the page asks nothing by itself, and an automatic answer that ran out of time starts no repeat; the
 //     user's tapped one does, one question about 1 s later, and the page says how far the check got. The same count again ends the
 //     run with the ran-out-of-time text.
 [Page viewWillAppear:NO];Spin(1.2);calls=Calls.count;
 Backup=0;Time=YES;Present=3;CHECK(TDGlassesCapsRefresh()&&Calls.count==calls+1);FileDone();Answer(0);Spin(3.2);CHECK(Calls.count==calls+1);
 Tap(0,0);CHECK(Calls.count==calls+2);FileDone();Answer(0);Spin(2.4);CHECK(Calls.count==calls+3&&Last().op==TDQ_STATUS);
 CHECK(([Cell(1,0).detailTextLabel.text isEqual:[NSString stringWithFormat:TIOText(@"backup.reason.checking"),3u,7u]]));
 FileDone();Answer(0);Spin(3.2);CHECK((Calls.count==calls+3&&[Cell(1,0).detailTextLabel.text isEqual:[NSString stringWithFormat:TIOText(@"backup.reason.time"),3u,7u]]));
 Backup=-1;Time=NO;Present=7;
 // 12. What the answers tell the rest of the app.
 Posts();
 // 13. A released build has its name, until the link changes, also while the pair is still known: the same glasses may come back with other
 //     firmware. A link lost while the question is out leaves nothing to wait for on this page.
 NSString *tmg27=@"d05c7eca8d0ec9ad23acfc16f96dec332f8b96fd5d9f05793ca6ccf2cd04c638";
 BuildCode=tmg27;CHECK(TDGlassesAsk()==TDAskedOut&&Reading());FileDone();Answer(0);CHECK(Runs(@"Cuckoo OS TMG27",tmg27));
 TIOProtocolObserveLink(LinkEvent(NO));CHECK(NotKnown());TIOProtocolObserveLink(LinkEvent(YES));CHECK(NotKnown()&&InMemory()&&[session().status[@"identity"][@"build"] isEqual:tmg27]);
 CHECK(TDGlassesAsk()==TDAskedOut&&Reading());TIOProtocolObserveLink(LinkEvent(NO));CHECK(session().pending&&NotKnown());TIOProtocolObserveLink(LinkEvent(YES));CHECK(NotKnown());FileDone();Answer(0);CHECK(NotKnown());
 CHECK(TDGlassesAsk()==TDAskedOut);FileDone();Answer(0);CHECK(Runs(@"Cuckoo OS TMG27",tmg27));BuildCode=nil;
 printf("PASS: the gate and the status question (%u checks)\n",Checks);
}

// What step 3 shows and allows now, with all else ready.
static NSDictionary *Wizard(void){NSMutableDictionary *in=[TIOOTAWizardFixture(@"ready-authorize") mutableCopy];[in addEntriesFromDictionary:TIOOTALookInputs()];return TIOOTAWizardSnapshot(in);}
static BOOL Says(NSString *key){return [[Wizard()[@"lookView"][@"text"] firstObject] isEqual:key];}
static BOOL Can(void){return [Wizard()[@"canAuthorize"] boolValue];}
static NSString *GoOn(void){return Wizard()[@"lookView"][@"goOn"];}
// The flash gate as a block that counts. Returns why nothing was authorized, nil when it was.
static int Authorized;
static NSString *Refused(BOOL gate){
 NSError *e=nil;int before=Authorized;BOOL ok=TIOOTALookAuthorize(^BOOL(NSError **error){Authorized++;if(!gate)*error=[NSError errorWithDomain:@"gate" code:1 userInfo:@{NSLocalizedDescriptionKey:@"the gate"}];return gate;},&e);
 CHECK(ok==(e==nil)&&(!ok||Authorized==before+1));return ok?nil:e.localizedDescription;
}
static void CheckAnswers(int state){Backup=state;CHECK(!TIOOTALookCheck());CHECK(Says(@"ota.look.reading")&&!Can()&&!Wizard()[@"lookView"][@"check"]);FileDone();Answer(0);}
static NSUInteger Stored(void){return [[[[NSUserDefaults alloc]initWithSuiteName:KnownSuite] dictionaryForKey:@"known.v1"] count];}   // what RayNeo would read after a restart
static NSDictionary *Seen(void){return TIOOTALookInputs()[@"lookSeen"];}
static void GoOnNow(void){TIOOTALookGoOn(Seen());}
// The card's "Firmware now" beside all that: what it says, and that nothing the wizard decides changes with it.
static void FirmwareLine(void){
 NSString *tmg27=@"d05c7eca8d0ec9ad23acfc16f96dec332f8b96fd5d9f05793ca6ccf2cd04c638",*named=@"Cuckoo OS TMG27",*other=@"Cuckoo OS, unknown build",*none=@"Not known",*reading=TIOText(@"tmg4.runtime.state.querying");
 BOOL (^says)(NSString *)=^BOOL(NSString *text){return [TIOOTALookFirmware() isEqual:text];};
 BuildCode=tmg27;CheckAnswers(TD_RF_VERIFIED);NSDictionary *inputs=TIOOTALookInputs();CHECK(says(named)&&Can());
 CHECK(([[inputs.allKeys sortedArrayUsingSelector:@selector(compare:)] isEqual:@[@"look",@"lookDevice",@"lookKnown",@"lookNeeded",@"lookOverdue",@"lookSeen",@"startRefused"]]));   // it is no input of the wizard
 CHECK(TDGlassesCapsRefresh()&&says(reading));FileDone();Answer(0);CHECK(says(named));   // an automatic question, too
 TIOProtocolObserveLink(LinkEvent(NO));CHECK(says(none));TIOProtocolObserveLink(LinkEvent(YES));CHECK(says(none)&&!Can());
 BuildCode=nil;CheckAnswers(TD_RF_VERIFIED);CHECK(says(other)&&Can());   // a build that no release has doesn't hold the wizard back
 Stage=1;CHECK(says(none));Stage=0;CHECK(says(none));
 for(NSString *code in @[tmg27,Digits(@"4")]){BuildCode=code;CheckAnswers(TD_RF_VERIFIED);CHECK(!TIOOTALookCheck());FileDone();Result=TK_BLOCKED;Backup=-1;Answer(0);Result=TK_OK;CHECK(Says(@"ota.look.blocked")&&!Can()&&says(code==tmg27?named:other));}
 BuildCode=nil;CHECK(!TIOOTALookCheck()&&says(reading));FileDone();Spin(4.2);CHECK(says(none));
}
static void Looks(void){
 TIOGlassesKnown *memory=TIOGlassesKnown.shared;NSString *changed=TIOText(@"ota.look.changed");
 // 1. Nothing asked, no version read: no pair to go on for. Opening the wizard asks nothing.
 CHECK([TIOOTALookFirmware() isEqual:@"Not known"]);CHECK(Says(@"ota.look.none")&&!Can()&&[Refused(YES) isEqual:TIOText(@"ota.installer.otherGlasses")]);GoOnNow();CHECK(!Can());
 CHECK(Calls.count==0&&!TIOOTALookCheck());FileDone();Spin(4.2);CHECK(Says(@"ota.look.silent"));GoOnNow();CHECK(!Can());   // a check before the version is read shows its result
 [memory versionRead:@"1.0.6.11" pair:Peer];CHECK(Says(@"ota.look.silent")&&[GoOn() isEqual:@"ota.look.goOn"]&&!Can()&&[Refused(YES) isEqual:changed]&&Calls.count==1);
 // 2. Original firmware on glasses that answered in an earlier run: silent, which costs them their entry, and the page still says that they
 //    answered before. Then the user goes on.
 Known(YES);CHECK(!TIOOTALookCheck()&&Calls.count==2);FileDone();Spin(4.2);CHECK(Says(@"ota.look.silentKnown")&&!InMemory()&&!Can());GoOnNow();CHECK(Can());
 // Without a connection nothing is authorized, whatever was chosen. When RayNeo goes on to other glasses the choice is over, also once it is back.
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});CHECK(!TIOProtocolConnectedDevice()&&[Refused(YES) isEqual:TIOText(@"ota.installer.otherGlasses")]);StockConnects();CHECK(Can());
 TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":@"glasses-2",@"businessId":@20});CHECK(Says(@"ota.installer.otherGlasses")&&!Can());StockConnects();CHECK(!Can()&&[Refused(YES) isEqual:changed]);GoOnNow();CHECK(Can());
 // 3. The file fails: its own text, and the choice stands. A tap that can't ask says why.
 CHECK(!TIOOTALookCheck());CHECK(!Can());FileEnds(NO);CHECK(Says(@"runtime.ask.notDelivered")&&Can());
 Stage=1;CHECK([TIOOTALookCheck() isEqual:TIOText(@"runtime.ask.installConfirmed")]);Stage=0;
 // 4. The answers. Verified alone settles by itself; the app left or the link changed: it has to be looked at again.
 CheckAnswers(TD_RF_VERIFIED);CHECK(Says(@"ota.look.verified")&&Can()&&InMemory());[TDGlassesSession(NULL) invalidate];CHECK(Says(@"ota.look.stale")&&!Can()&&[Refused(YES) isEqual:changed]);
 CheckAnswers(TD_RF_VERIFIED);CHECK(Can());TIOProtocolObserveLink(LinkEvent(NO));TIOProtocolObserveLink(LinkEvent(YES));CHECK([Refused(YES) isEqual:changed]&&Says(@"ota.look.stale"));
 CheckAnswers(TD_RF_OLDER);CHECK(Says(@"ota.look.previous")&&[GoOn() isEqual:@"ota.look.goOnAnyway"]&&!Can());GoOnNow();CHECK(Can()&&Says(@"ota.look.previous"));   // the row stays
 CheckAnswers(TD_RF_OLDER);CHECK(Can());   // the same answer again keeps the choice, also with the page looking on while the question is open
 // "Go on" that arrives while a question is open is about the row before it: nothing is chosen, not even when the same answer comes.
 CheckAnswers(TD_RF_VERIFIED);CheckAnswers(TD_RF_OLDER);CHECK(!Can());NSDictionary *early=Seen();CHECK(!TIOOTALookCheck());TIOOTALookGoOn(early);FileDone();Answer(0);CHECK(Says(@"ota.look.previous")&&!Can());
 // "Go on" was tapped on another row than the one that stands when its question is answered: nothing is chosen. Nor for another pair.
 NSDictionary *seen=Seen();CheckAnswers(-1);CHECK(Says(@"ota.look.unknown")&&!Can());   // glasses that report no backup
 TIOOTALookGoOn(seen);CHECK(!Can());TIOOTALookGoOn(nil);CHECK(!Can());seen=Seen();[memory versionRead:@"1.0.6.11" pair:@"glasses-2"];TIOOTALookGoOn(seen);[memory versionRead:@"1.0.6.11" pair:Peer];CHECK(!Can());TIOOTALookGoOn(seen);CHECK(Can());
 // 5. While the confirm is open an automatic question goes out, and its answer says "running": refused both times. The gate isn't asked.
 CheckAnswers(TD_RF_VERIFIED);CHECK(Can()&&TDGlassesCapsRefresh());int asked=Authorized;CHECK([Refused(YES) isEqual:TIOText(@"ota.look.reading")]&&Wizard()[@"lookView"][@"check"]);
 Backup=TD_RF_RUNNING;FileDone();Answer(0);CHECK([Refused(YES) isEqual:changed]&&Says(@"ota.look.running")&&!GoOn()&&Authorized==asked);
 // 6. Stalled: an automatic answer takes "Go on" away as a tapped one does. A tap on an open automatic question counts as tapped.
 CheckAnswers(TD_RF_VERIFIED);CHECK(TDGlassesCapsRefresh());Backup=TD_RF_STALLED;FileDone();Answer(0);CHECK(Says(@"ota.look.running")&&!GoOn()&&!Can());
 NSUInteger calls=Calls.count;CHECK(TDGlassesCapsRefresh()&&!TIOOTALookCheck()&&Calls.count==calls+1&&!Wizard()[@"lookView"][@"check"]);FileDone();Answer(0);CHECK(Says(@"ota.look.running")&&!GoOn());
 // 7. "Blocked" names no backup and doesn't get old.
 CheckAnswers(TD_RF_VERIFIED);CHECK(!TIOOTALookCheck());FileDone();Result=TK_BLOCKED;Backup=-1;Answer(0);Result=TK_OK;CHECK(Says(@"ota.look.blocked")&&!GoOn());[TDGlassesSession(NULL) invalidate];CHECK(Says(@"ota.look.blocked"));
 FirmwareLine();
 // 8. The version was read from another pair last: that pair has no look, and it isn't the one connected.
 CheckAnswers(TD_RF_VERIFIED);[memory versionRead:@"1.0.6.11" pair:@"glasses-2"];CHECK(Says(@"ota.installer.otherGlasses")&&!GoOn()&&!Can()&&[Refused(YES) isEqual:TIOText(@"ota.installer.otherGlasses")]);
 GoOnNow();CHECK([Refused(YES) isEqual:TIOText(@"ota.installer.otherGlasses")]);[memory versionRead:@"1.0.6.11" pair:Peer];
 // 9. The gate refuses: its text, and the memory stays. It authorizes: every pair is gone, also for a new reader.
 CheckAnswers(TD_RF_VERIFIED);[memory answered:@"glasses-2" build:[@"" stringByPaddingToLength:64 withString:@"5" startingAtIndex:0] tapped:YES linkSeen:YES];CHECK(Stored()==2);
 CHECK([Refused(NO) isEqual:@"the gate"]&&Stored()==2&&TIOGlassesOpen());CHECK(!Refused(YES)&&Stored()==0&&!TIOGlassesOpen());
 // So all through the install the glasses are connected and count as never asked, and no question can change that: BoardWords.m puts a started and a stopped one first.
 calls=Calls.count;for(Stage=1;Stage<=3;Stage++)CHECK(TDGlassesInstall()==(TDInstall)Stage&&!TIOGlassesOpen()&&TIOProtocolConnectedDevice().length&&TDGlassesAsk()!=TDAskedOut&&!TDGlassesCapsRefresh()&&Calls.count==calls);
 Stage=2;memory.startRefused=YES;CHECK(TDGlassesInstall()==TDInstallStopped&&!TIOGlassesOpen());memory.startRefused=NO;Stage=0;
 // 10. Glasses that answered before and are silent now.
 CHECK(!TIOOTALookCheck());FileDone();Spin(4.2);CHECK(Says(@"ota.look.silentKnown"));
 // 11. The file never ends. Once that stands on the page the asked pair is forgotten; nothing can be authorized until the file ends.
 CheckAnswers(TD_RF_VERIFIED);CHECK(InMemory()&&!TIOOTALookCheck());TIOOTALookStuckShown();CHECK(InMemory());Spin(16.5);CHECK(Says(@"ota.look.onItsWay")&&!Can()&&InMemory()&&[Refused(YES) isEqual:TIOText(@"ota.look.onItsWay")]);
 TIOOTALookStuckShown();CHECK(!InMemory());FileDone();CHECK(Says(@"ota.look.stale"));
 // 12. Something still ran when the gate closed: that comes before everything, also before a good answer, until RayNeo is opened again.
 CheckAnswers(TD_RF_VERIFIED);CHECK(Can());TIOGlassesSetBusyCheck(^BOOL{return YES;});Known(NO);CHECK(Says(@"ota.look.busy")&&!Can()&&!GoOn()&&[Refused(YES) isEqual:TIOText(@"ota.look.busy")]);
 // The glasses' no to the start, as GlassesVersion.m notes it, reaches the page.
 CHECK([TIOOTALookInputs()[@"startRefused"] isEqual:@NO]);Stage=2;CHECK(TDGlassesInstall()==TDInstallStarted&&TDGlassesAsk()==TDAskedInstallStarted);memory.startRefused=YES;CHECK([TIOOTALookInputs()[@"startRefused"] isEqual:@YES]&&TDGlassesInstall()==TDInstallStopped&&TDGlassesAsk()==TDAskedInstallStopped);
 // Once a part was sent the refusal is of an earlier start.
 Slices=1;CHECK(TDGlassesInstall()==TDInstallStarted&&TDGlassesAsk()==TDAskedInstallStarted);Slices=0;memory.startRefused=NO;Stage=0;CHECK(TDGlassesInstall()==TDInstallNone);
 // 13. A build that asks nothing first has no look: the gate alone decides there.
 Gate=NO;asked=Authorized;CHECK([TIOOTALookInputs() isEqual:@{@"lookNeeded":@NO}]&&Can()&&!Wizard()[@"lookView"]&&!Refused(YES)&&Authorized==asked+1);
 printf("PASS: the wizard's look and the one way to authorize (%u checks)\n",Checks);
}

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"off")||!strcmp(argv[1],"on")||!strcmp(argv[1],"gate")||!strcmp(argv[1],"look")));Features=strcmp(argv[1],"off")!=0;BOOL look=!strcmp(argv[1],"look");Gate=look||!strcmp(argv[1],"gate");
 TIOSetUILanguageOverride(@"en");StockConnects();
 if(look){Looks();return 0;}
 Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(1.3);   // its refresh timer runs once
 TDRuntimeSession *runtime=[Page valueForKey:@"runtime"];TDPhoneRun *run=[Page valueForKey:@"run"];
 if(Gate){Gates();return 0;}
 NSArray *acting=@[@"language-sync",@"knob-start",@"knob-finish",@"knob-cancel",@"switch"];
 if(Features){
  // As before: the page asks at once, has its six parts and the head-motion check, the share button and every action.
  CHECK([Calls isEqual:@[@"turbo-diagnostics.tdg"]]&&Last().op==TDQ_STATUS);
  CHECK(Headers().count==7&&[Page tableView:Page.tableView numberOfRowsInSection:6]==1&&[Cell(6,0).accessibilityIdentifier isEqual:@"runtime-motion"]&&MotionReads==1);Refresh();CHECK(MotionReads==1);   // the page's redraw asks nothing
  CHECK(Page.navigationItem.rightBarButtonItem!=nil&&[Intro() isEqual:TIOText(@"tmg4.runtime.intro")]);
  CHECK([[Page tableView:Page.tableView titleForFooterInSection:0] isEqual:TIOText(@"tmg4.runtime.footer")]);
  for(NSString *a in acting)CHECK([Titles() containsObject:a]);CHECK([Page tableView:Page.tableView numberOfRowsInSection:0]==8);
  FileDone();Answer(TD_STATE_OWN_BTC|TD_CAP_WEAR_PROBE);CHECK([Cell(0,8).accessibilityIdentifier isEqual:@"runtime-spare-bluetooth"]&&[Page tableView:Page.tableView numberOfRowsInSection:0]==10&&[Cell(0,9).accessibilityIdentifier isEqual:@"runtime-wear"]);Tap(0,9);CHECK(Calls.count==1);   // the wear line does nothing
  Tap(6,0);CHECK(MotionReads==1);Tap(0,0);CHECK(MotionReads==2);FileDone();Answer(TD_CAP_WEAR_PROBE);CHECK(Calls.count==2&&[Page tableView:Page.tableView numberOfRowsInSection:0]==9&&[Cell(0,8).accessibilityIdentifier isEqual:@"runtime-wear"]);   // without the Bluetooth line it stands one row higher
  Tap(0,0);FileDone();Answer(0);CHECK(Calls.count==3&&[Page tableView:Page.tableView numberOfRowsInSection:0]==8);   // newer firmware has no wear-chip check, and the page no line for it
  Tap(0,7);CHECK(Synced==1);Tap(2,2);CHECK(Calls.count==4&&Last().op==TDQ_KNOB_START);
  printf("PASS: features on: the page asks when it opens and keeps its six parts, with the head-motion check after them (%u checks)\n",Checks);return 0;
 }
 // 1. Open, unused: nothing went out, and the line on top says so. Three parts, nothing that acts but Refresh status, no share.
 CHECK(Calls.count==0&&TDDiagnosticsPauseForOTA());CHECK([Intro() isEqual:TIOText(@"runtime.recorder.intro")]&&[Intro() containsString:@"Nothing is asked until you tap"]);
 CHECK([Headers() isEqual:(@[TIOText(@"tmg4.runtime.status"),TIOText(@"backup.title"),TIOText(@"资源与耗时")])]);
 CHECK([[Page tableView:Page.tableView titleForFooterInSection:0] isEqual:TIOText(@"runtime.recorder.footer")]&&Page.navigationItem.rightBarButtonItem==nil);
 CHECK([Page tableView:Page.tableView numberOfRowsInSection:0]==7&&[Cell(0,0).accessibilityIdentifier isEqual:@"runtime-refresh"]);
 for(NSString *a in acting)CHECK(![Titles() containsObject:a]);CHECK(![Titles() containsObject:TIOText(@"tmg4.runtime.sync")]);
 CHECK(NotKnown());   // the firmware is named only by an answer
 // 2. Every row but the first does nothing when tapped.
 for(NSInteger s=0;s<3;s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++)if(s||r)Tap(s,r);
 CHECK(Calls.count==0&&Synced==0&&!MotionReads);
 // 3. One tap, one file: the status question. Glasses with Cuckoo OS answer it; the Bluetooth line then stands in the last row.
 Tap(0,0);CHECK([Calls isEqual:@[@"turbo-diagnostics.tdg"]]&&Last().op==TDQ_STATUS);CHECK([Intro() isEqual:TIOText(@"runtime.recorder.intro")]&&Reading());
 Tap(0,0);CHECK(Calls.count==1);   // one question at a time
 FileDone();Answer(TD_STATE_OWN_BTC|TD_CAP_WEAR_PROBE);Refresh();CHECK(Calls.count==1&&TDDiagnosticsPauseForOTA()&&[Intro() isEqual:TIOText(@"runtime.recorder.intro")]);
 CHECK(Runs(@"Cuckoo OS, unknown build",Digits(@"4"))&&[Page tableView:Page.tableView numberOfRowsInSection:0]==9&&[Cell(0,7).accessibilityIdentifier isEqual:@"runtime-spare-bluetooth"]&&[Cell(0,8).accessibilityIdentifier isEqual:@"runtime-wear"]);
 // From the confirmed install on no firmware is named, and once it has started the other rows of the last answer go too: they are of the
 // firmware before it. When the install is over the firmware still has no name until the glasses are asked again.
 for(Stage=1;Stage<=3;Stage++)CHECK(NotKnown()&&[Cell(0,2).detailTextLabel.text isEqual:TIOText(@"未测")]==(Stage>=2));
 Stage=0;CHECK(NotKnown()&&![Cell(0,2).detailTextLabel.text isEqual:TIOText(@"未测")]);
 // 4. The commands of the parts that are gone do not go out either, and none of them leaves the wizard closed.
 CHECK(![runtime beginCalibration]);[runtime finishCalibration];[runtime cancelCalibration];CHECK(![run start]);[run stop:@"user_stop"];CHECK(!TDGlassesCapsRefresh());Spin(0.1);
 CHECK(Calls.count==1&&TDDiagnosticsPauseForOTA());
 // 5. Glasses with the original firmware: the file arrives, no answer within 3 s. The page says what to do before the wizard.
 Tap(0,0);CHECK(Calls.count==2&&Last().op==TDQ_STATUS&&[Intro() isEqual:TIOText(@"runtime.recorder.intro")]);
 FileDone();Spin(4.2);CHECK(Calls.count==2&&runtime.unanswered&&runtime.ending==TDStatusSilent&&[Intro() isEqual:TIOText(@"ota.look.silent")]);
 CHECK(NotKnown()&&[Cell(0,2).detailTextLabel.text isEqual:TIOText(@"未测")]);   // the code from before doesn't stand beside "No answer"
 CHECK(TDDiagnosticsPauseForOTA());   // the file is through, so nothing holds the wizard back
 // 6. The page goes and comes back: nothing is asked, the advice is still there.
 [Page viewWillDisappear:NO];Page=(UITableViewController *)TDDiagnosticsController();[Page loadViewIfNeeded];[Page viewWillAppear:NO];Spin(1.2);
 CHECK(Calls.count==2&&[Intro() isEqual:TIOText(@"ota.look.silent")]);
 // 7. A tapped answer that ran out of time asks nothing more here: without the runtime tools nothing goes out by itself.
 Backup=0;Time=YES;Present=3;Tap(0,0);CHECK(Calls.count==3);FileDone();Answer(0);Spin(3.2);CHECK(Calls.count==3);Backup=-1;Time=NO;Present=7;
 printf("PASS: features off: 0 calls on opening, one per tap, the status question alone (%u checks)\n",Checks);
}return 0;}
