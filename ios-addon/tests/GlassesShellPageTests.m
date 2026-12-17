// Developer > Glasses shell with the real UIKit (Mac Catalyst): the page (GlassesShellUI.m), its model (GlassesShell.m) and its
// sender (GlassesShellSend.m) wired as in the app, with stand-ins for RayNeo's connection and the glasses' status, driven through
// the table's data source and delegate. What it pins:
// - the Developer row's reason: not connected, not read yet (and the status question asked at most once in 20 s), needs newer
//   firmware without caps bit 22, none with it;
// - the switch is off until the owner confirms, is stored, and turning it on or off sends nothing but a CLOSE;
// - without bit 22 every command is greyed with why, and a tap sends nothing; a command with a path asks for it first;
// - a tap sends through the one sender under the feature's name, the answer fills the output group, Save writes one 0600 file;
// - the sender takes only a valid TSQ: request and only while the update gate is at stage 0, no flash copy runs and the backup
//   refresh is neither running nor stuck; the reader takes only our replies;
// - the page's 3 s look redraws only when something it shows changed, so a selection in the output survives.
// - a path or byte count typed in the alert is what Run sends (Cancel sends nothing); leaving the page sends CLOSE and forgets
//   the output, a sheet over it does neither.
#import <UIKit/UIKit.h>
#import "GlassesShell.h"
#import "GlassesShellUI.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDumpUI.h"
#import "TIOConfirm.h"
#import "TIOKitModel.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#include <sys/stat.h>
#import <objc/message.h>
#import <objc/runtime.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)

// ---- What the page links to
NSNotificationName const TIOProtocolLinkDidChangeNotification=@"link";
NSString *const TDGlassesStatusDidChangeNotification=@"status";
static TIOProtocolLink Link=TIOProtocolLinkUp;static NSString *Device=@"glasses-1";static uint32_t Caps=TD_CAPS_SENT;static NSDictionary *Stage;static unsigned CapsAsked;
static NSMutableArray<NSData *> *Sent;static NSMutableArray<NSNumber *> *Names;
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
NSString *TIOProtocolDevice(void){return Device;}
BOOL TIOProtocolSendBusiness(TIOFeature feature,NSInteger business,NSData *payload){[Names addObject:@(feature)];CHECK(business==15);[Sent addObject:payload];return YES;}
NSDictionary *TIOOTAFlashStatus(void){return Stage;}
static BOOL Copying;static int Refresh=-1;
BOOL TIOFlashDumpRunning(void){return Copying;}
uint32_t TDGlassesCaps(void){return Caps;}
int TDGlassesBackupRefresh(void){return Refresh;}
BOOL TDGlassesCapsRefresh(void){CapsAsked++;return YES;}
static NSString *Asked;static void (^Yes)(void);
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){(void)from;(void)message;(void)action;(void)destructive;Asked=title;Yes=[confirmed copy];}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}

// ---- The glasses: they answer every request in the order sent
static NSUInteger Read;
static TSHRequest Request(NSUInteger i){uint8_t raw[TSH_RAW];TSHRequest q;CHECK(tsq_uncarrier(Sent[i].bytes,Sent[i].length,raw)&&tsq_decode(raw,TSH_RAW,&q));return q;}
static NSDictionary *Event(NSString *device,TSHReply r){
 uint8_t raw[TSH_REPLY_MAX],wire[TSH_WIRE_MAX];size_t m=tsr_envelope(wire,raw,tsr_encode(raw,&r));
 return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":device,@"payload":[NSData dataWithBytes:wire length:m]}};
}
static const char Version[]="build=4444 stock=1.0.7.22 label=EMU-ONLY-SHA1\n";
static void Answer(void){
 while(Read<Sent.count){
  TSHRequest q=Request(Read++);TSHReply r={.session=q.session,.sequence=q.sequence,.op=q.op,.cmd=q.cmd};
  if(q.op==TSH_OP_OPEN){uint32_t w[2]={TSH_LEASE_S,TSH_CAPS};r.session=77;r.length=8;r.total=8;r.flags=TSH_F_LAST;memcpy(r.payload,w,8);}
  else if(q.op==TSH_OP_RUN){r.length=sizeof Version-1;r.total=r.length;r.flags=TSH_F_LAST;memcpy(r.payload,Version,r.length);}
  CHECK(TIOGlassesShellConsume(Event(Device,r)));
 }
}

// ---- The page as the table sees it
static UITableViewController *Page;
static UITableViewController *Open(void){Page=(UITableViewController *)TIOGlassesShellController();[Page loadViewIfNeeded];[Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];return Page;}
static void Draw(void){((void(*)(id,SEL))[Page methodForSelector:NSSelectorFromString(@"refresh")])(Page,NSSelectorFromString(@"refresh"));}
static NSInteger Groups(void){return [Page numberOfSectionsInTableView:Page.tableView];}
static UITableViewCell *Cell(NSIndexPath *p){return [Page tableView:Page.tableView cellForRowAtIndexPath:p];}
static NSIndexPath *Find(NSString *row){
 for(NSInteger s=0;s<Groups();s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++){NSIndexPath *p=[NSIndexPath indexPathForRow:r inSection:s];if([Cell(p).accessibilityIdentifier isEqual:[@"glasses-shell-" stringByAppendingString:row]])return p;}
 return nil;
}
static void Words(UIView *v,NSMutableArray *to){
 if([v isKindOfClass:UILabel.class]&&((UILabel *)v).text.length)[to addObject:((UILabel *)v).text];
 if([v isKindOfClass:UITextView.class]&&((UITextView *)v).text.length)[to addObject:((UITextView *)v).text];
 for(UIView *w in v.subviews)Words(w,to);
}
static NSString *Shown(NSString *row){NSMutableArray *all=[NSMutableArray new];Words(Cell(Find(row)),all);return [all componentsJoinedByString:@"|"];}
static void Tap(NSString *row){Asked=nil;Yes=nil;[Page tableView:Page.tableView didSelectRowAtIndexPath:Find(row)];}
static UISwitch *Toggle(void){return (UISwitch *)Cell(Find(@"switch")).accessoryView;}
static void Flip(BOOL on){UITableViewCell *c=Cell(Find(@"switch"));UISwitch *s=(UISwitch *)c.accessoryView;CHECK([s isKindOfClass:UISwitch.class]);Asked=nil;Yes=nil;s.on=on;for(id t in s.allTargets)for(NSString *a in [s actionsForTarget:t forControlEvent:UIControlEventValueChanged])((void(*)(id,SEL,id))objc_msgSend)(t,NSSelectorFromString(a),s);(void)c;}   // as UIKit would, without an application to send through; the cell holds the row that takes it
static NSArray<NSString *> *const Commands(void){return @[@"cmd-version",@"cmd-uptime",@"cmd-free",@"cmd-df",@"cmd-ls",@"cmd-stat",@"cmd-cat",@"cmd-ps",@"cmd-log",@"cmd-peek32",@"cmd-brstate"];}
static NSUserDefaults *Stored(void){return [[NSUserDefaults alloc]initWithSuiteName:TIOGlassesShellSuite];}
static TSHRequest Last(void){return Request(Sent.count-1);}
// Table reloads, counted: the page's 3 s look must not redraw (and so drop a selection in the output) while nothing changed.
static unsigned Reloads;
static void CountReloads(void){
 Method m=class_getInstanceMethod(UITableView.class,@selector(reloadData));IMP was=method_getImplementation(m);
 method_setImplementation(m,imp_implementationWithBlock(^(UITableView *v){Reloads++;((void(*)(id,SEL))was)(v,@selector(reloadData));}));
}
// Alerts the page presents, caught before UIKit (there is no window to show them in).
static UIAlertController *Alert;
static void CatchAlerts(void){
 Method m=class_getInstanceMethod(UIViewController.class,@selector(presentViewController:animated:completion:));
 method_setImplementation(m,imp_implementationWithBlock(^(UIViewController *from,UIViewController *shown,BOOL animated,void(^done)(void)){(void)from;(void)animated;(void)done;if([shown isKindOfClass:UIAlertController.class])Alert=(UIAlertController *)shown;}));
}
// Types into the alert and taps its action with this title, as UIKit would.
static void AlertTap(NSString *text,NSString *title){
 CHECK(Alert&&Alert.textFields.count==1);Alert.textFields.firstObject.text=text;
 for(UIAlertAction *a in Alert.actions)if([a.title isEqual:title]){void(^h)(UIAlertAction *)=[a valueForKey:@"handler"];if(h)h(a);}
 Alert=nil;
}
static void Look(void){((void(*)(id,SEL))[Page methodForSelector:NSSelectorFromString(@"look")])(Page,NSSelectorFromString(@"look"));}

int main(void){@autoreleasepool{
 Sent=[NSMutableArray new];Names=[NSMutableArray new];Stage=@{@"stage":@0};
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:TIOGlassesShellSuite];
 // The Developer row.
 Device=nil;CHECK([TIOGlassesShellUnavailableReason() isEqual:TIOKitUnavailableReason(TIOKitUnavailableNotConnected)]);
 // Not while a flash copy runs or the update gate is past stage 0, as Flash copy's page (fix check NIT 2); the row still says why.
 Device=@"glasses-1";Caps=0;Copying=YES;CHECK([TIOGlassesShellUnavailableReason() isEqual:TIOText(@"shell.unread")]&&CapsAsked==0);Copying=NO;
 Stage=@{@"stage":@2};CHECK(TIOGlassesShellUnavailableReason()&&CapsAsked==0);Stage=@{};CHECK(TIOGlassesShellUnavailableReason()&&CapsAsked==0);Stage=@{@"stage":@0};
 CHECK([TIOGlassesShellUnavailableReason() isEqual:TIOText(@"shell.unread")]&&CapsAsked==1);CHECK(TIOGlassesShellUnavailableReason()&&CapsAsked==1);   // asked once in 20 s
 Caps=TD_CAPS_SENT&~TD_CAP_SHELL_A;CHECK([TIOGlassesShellUnavailableReason() isEqual:TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware)]);
 Caps=TD_CAPS_SENT;CHECK(!TIOGlassesShellUnavailableReason());
 // Off: the switch alone. On asks first, and stays off until the answer.
 Open();CHECK(Groups()==1&&!Toggle().on&&![Stored() boolForKey:@"readOnlyOn"]);
 Flip(YES);CHECK([Asked isEqual:TIOText(@"shell.confirm.title")]&&Yes&&Groups()==1&&!Toggle().on&&![Stored() boolForKey:@"readOnlyOn"]);
 Yes();CHECK(Groups()==3&&Toggle().on&&[Stored() boolForKey:@"readOnlyOn"]&&Sent.count==0);
 CHECK([Page tableView:Page.tableView titleForHeaderInSection:2]&&[Page tableView:Page.tableView titleForFooterInSection:0].length&&[Page tableView:Page.tableView titleForFooterInSection:2].length);
 for(NSString *c in Commands())CHECK(Find(c)&&Cell(Find(c)).userInteractionEnabled);
 CHECK([Shown(@"status") containsString:TIOText(@"shell.state.ready")]&&[Shown(@"cmd-peek32") hasPrefix:@"peek32 0x40080000"]);
 // Glasses without the bit: every command greyed with why; a tap sends nothing.
 Caps=TD_CAPS_SENT&~TD_CAP_SHELL_A;Draw();
 for(NSString *c in Commands()){CHECK(!Cell(Find(c)).userInteractionEnabled&&[Shown(c) containsString:TIOText(@"shell.problem.caps")]);Tap(c);}
 CHECK(Sent.count==0);
 Caps=TD_CAPS_SENT;Draw();
 // A command with a path or a byte count asks for it before anything goes out.
 for(NSString *c in @[@"cmd-ls",@"cmd-stat",@"cmd-cat",@"cmd-log"]){Tap(c);CHECK(Sent.count==0);}
 // A tap: OPEN, then RUN, through the one sender under the feature's name; the answer fills the output group.
 Tap(@"cmd-version");CHECK(Sent.count==1&&Request(0).op==TSH_OP_OPEN&&Find(@"stop")&&[Shown(@"status") containsString:TIOText(@"shell.state.running")]);
 Answer();CHECK(Sent.count==2&&Request(1).op==TSH_OP_RUN&&Request(1).cmd==TSH_CMD_VERSION&&Request(1).session==77);
 for(NSNumber *n in Names)CHECK(n.integerValue==TIOFeature_glassesShell);
 CHECK(!Find(@"stop")&&Find(@"output")&&Find(@"save")&&[Shown(@"output") containsString:@"label=EMU-ONLY-SHA1"]&&[Shown(@"status") containsString:TIOText(@"shell.state.done")]);
 // The 3 s look redraws only what changed: with nothing new the output view stays, so a selection in it stays too (review FIX 3).
 CountReloads();unsigned reloads=Reloads;Look();Look();CHECK(Reloads==reloads);
 Caps=TD_CAPS_SENT&~TD_CAP_SHELL_A;Look();CHECK(Reloads==reloads+1);Caps=TD_CAPS_SENT;Look();CHECK(Reloads==reloads+2&&[Shown(@"output") containsString:@"label=EMU-ONLY-SHA1"]);
 // The page's own look asks for unread caps, but not during a copy or an update either (fix check NIT 2).
 Caps=0;unsigned asked=CapsAsked;Copying=YES;Look();CHECK(CapsAsked==asked);Copying=NO;Stage=@{@"stage":@1};Look();CHECK(CapsAsked==asked);Stage=@{@"stage":@0};
 Look();CHECK(CapsAsked==asked+1);Caps=TD_CAPS_SENT;Look();
 // Save: one file, 0600, in a 0700 folder excluded from backup.
 Tap(@"save");NSURL *folder=[[NSURL fileURLWithPath:NSHomeDirectory()] URLByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/GlassesShell"],*file=[folder URLByAppendingPathComponent:@"last-output"];
 struct stat st;CHECK(!stat(file.fileSystemRepresentation,&st)&&(st.st_mode&0777)==0600&&!stat(folder.fileSystemRepresentation,&st)&&(st.st_mode&0777)==0700);
 CHECK([[NSData dataWithContentsOfURL:file] isEqual:[NSData dataWithBytes:Version length:sizeof Version-1]]&&[Shown(@"save") containsString:TIOText(@"shell.saved")]);
 NSNumber *excluded;CHECK([folder getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil]&&excluded.boolValue);
 // The sender: a valid request, at stage 0 only, never anything else; the reader: our replies only, of these glasses only.
 NSData *request=Sent[1];NSUInteger before=Sent.count;
 for(NSDictionary *stage in @[@{@"stage":@1},@{@"stage":@2},@{@"stage":@3},@{}]){Stage=stage;CHECK(!TIOGlassesShellSend(request)&&Sent.count==before);}
 Stage=@{@"stage":@1};Draw();CHECK([Shown(@"cmd-uptime") containsString:TIOText(@"shell.problem.installing")]&&!Cell(Find(@"cmd-uptime")).userInteractionEnabled);Tap(@"cmd-uptime");CHECK(Sent.count==before);Stage=@{@"stage":@0};Draw();
 // Nor while a flash copy runs or the backup refresh runs or is stuck, whatever the request, a CLOSE too (review round, BLOCKER 1).
 uint8_t raw[TSH_RAW],carrier[TSH_CARRIER];tsq_encode(raw,&(TSHRequest){.op=TSH_OP_CLOSE,.session=77,.sequence=1});tsq_carrier(carrier,raw);NSData *close=[NSData dataWithBytes:carrier length:TSH_CARRIER];
 Copying=YES;CHECK(!TIOGlassesShellSend(request)&&!TIOGlassesShellSend(close)&&Sent.count==before);Copying=NO;
 for(int i=0;i<2;i++){Refresh=i?TD_RF_STALLED:TD_RF_RUNNING;CHECK(!TIOGlassesShellSend(request)&&!TIOGlassesShellSend(close)&&Sent.count==before);}
 for(int state=TD_RF_OLD_STYLE;state<=TD_RF_NOT_KNOWN;state++)if(state!=TD_RF_RUNNING&&state!=TD_RF_STALLED){Refresh=state;CHECK(TIOGlassesShellSend(close)&&Sent.count==before+1);[Sent removeLastObject];[Names removeLastObject];}
 Refresh=-1;
 CHECK(!TIOGlassesShellSend([request subdataWithRange:NSMakeRange(0,73)])&&!TIOGlassesShellSend([@"TDQ:" dataUsingEncoding:NSUTF8StringEncoding])&&Sent.count==before);
 CHECK(TIOGlassesShellSend(request)&&Sent.count==before+1);[Sent removeLastObject];[Names removeLastObject];
 CHECK(!TIOGlassesShellConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Device,@"payload":request}}));   // a request is no reply
 Tap(@"cmd-uptime");CHECK(Sent.count==before+1);TSHRequest q=Last();
 TSHReply other={.session=q.session,.sequence=q.sequence,.op=q.op,.cmd=q.cmd,.length=3,.total=3,.flags=TSH_F_LAST};memcpy(other.payload,"zzz",3);
 CHECK(TIOGlassesShellConsume(Event(@"glasses-2",other))&&Find(@"stop"));   // taken, and dropped
 Read=Sent.count-1;Answer();CHECK(!Find(@"stop")&&[Shown(@"output") containsString:@"label=EMU-ONLY-SHA1"]&&![Shown(@"output") containsString:@"zzz"]);
 // The glasses go away while a command is open: it ends with why.
 Tap(@"cmd-uptime");CHECK(Find(@"stop"));Link=TIOProtocolLinkDown;[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];
 CHECK(!Find(@"stop")&&[Shown(@"status") containsString:TIOText(@"shell.problem.dropped")]);Link=TIOProtocolLinkUp;Read=Sent.count;
 // A command with a path: the alert's Run sends the path the owner typed, in pieces, then RUN; Cancel sends nothing (review NIT 5).
 CatchAlerts();before=Sent.count;Tap(@"cmd-ls");AlertTap(@"/mnt/nand_ota",TIOText(@"common.cancel"));CHECK(Sent.count==before);
 Tap(@"cmd-ls");CHECK([Alert.message isEqual:TIOText(@"shell.path.message")]);AlertTap(@"/mnt//nand_ota/",TIOText(@"shell.run"));
 CHECK(Sent.count>before);Answer();
 {NSMutableArray *ops=[NSMutableArray new];for(NSUInteger i=before;i<Sent.count;i++)if(Request(i).op!=TSH_OP_OPEN)[ops addObject:@(Request(i).op)];
  CHECK([ops isEqual:(@[@(TSH_OP_PATH),@(TSH_OP_PATH),@(TSH_OP_RUN)])]&&Last().cmd==TSH_CMD_LS&&!Find(@"stop")&&[Shown(@"status") containsString:@"ls /mnt/nand_ota"]);}
 Tap(@"cmd-log");CHECK([Alert.message isEqual:TIOText(@"shell.log.message")]);before=Sent.count;AlertTap(@"300",TIOText(@"shell.run"));
 CHECK(Sent.count==before+1&&Last().op==TSH_OP_RUN&&Last().cmd==TSH_CMD_LOG&&Last().arg==300);Answer();
 Tap(@"cmd-log");before=Sent.count;AlertTap(@"",TIOText(@"shell.run"));CHECK(Sent.count==before+1&&Last().arg==TSH_LOG_DEFAULT);Answer();
 // Leaving the page: CLOSE, and the output is forgotten. Without a window UIKit runs no pop, so the page's class is swapped for one
 // whose isMovingFromParentViewController says YES, as a pop sets it, and the disappearance is driven by hand.
 Tap(@"cmd-version");Answer();CHECK(Find(@"output"));
 Class page=object_getClass(Page),moving=objc_allocateClassPair(page,"GlassesShellPageLeaving",0);
 class_addMethod(moving,@selector(isMovingFromParentViewController),imp_implementationWithBlock(^BOOL(id me){(void)me;return YES;}),"B@:");objc_registerClassPair(moving);
 before=Sent.count;object_setClass(Page,moving);[Page beginAppearanceTransition:NO animated:NO];[Page endAppearanceTransition];object_setClass(Page,page);
 CHECK(Sent.count==before+1&&Last().op==TSH_OP_CLOSE&&Last().session==77);Draw();CHECK(!Find(@"output")&&[Shown(@"status") containsString:TIOText(@"shell.state.ready")]);
 // A sheet over the page, or the app in the background, is no leaving: nothing is sent and the output stays.
 [Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];Tap(@"cmd-version");Answer();before=Sent.count;
 [Page beginAppearanceTransition:NO animated:NO];[Page endAppearanceTransition];CHECK(Sent.count==before&&Find(@"output"));
 [Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];
 // Off: the output goes and the session is closed (a new one is opened after the drop, then closed).
 Tap(@"cmd-version");Answer();CHECK(Find(@"output"));before=Sent.count;
 Flip(NO);CHECK(!Asked&&Groups()==1&&![Stored() boolForKey:@"readOnlyOn"]&&Sent.count==before+1&&Last().op==TSH_OP_CLOSE&&Last().session==77);
 printf("GlassesShellPageTests: PASS (%u checks, %lu requests)\n",Checks,(unsigned long)Sent.count);
}return 0;}
