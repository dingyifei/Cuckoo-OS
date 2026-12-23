#import "FlashDumpUI.h"
#import "FlashDump.h"
#import "AppPresence.h"
#import "ExperimentalOTAFlash.h"
#import "InstallerCheck.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOLanguage.h"
#import "TIOScreenHold.h"
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif
#import <UIKit/UIKit.h>

static NSString *const DumpChanged=@"TIOFlashDumpChanged";
static NSTimer *Clock;   /* only while a run is open */
#if TIO_UI_PREVIEW
static TIOFlashDump *Canned;   /* the flashcopy- screens' copy */
static TIOInstallerMark *CannedMark;
#endif
static TIOInstallerMark *TheMark;   /* made with the copy */
static TIOFlashDump *Dump(void);
static TIOInstallerMark *Mark(void){
#if TIO_UI_PREVIEW
 if(CannedMark)return CannedMark;
#endif
 (void)Dump();return TheMark;
}
/* The glasses answer one of the two at a time. */
static void Pair(TIOFlashDump *copy,TIOInstallerMark *mark){
 __weak TIOFlashDump *c=copy,*r=mark.reader;copy.other=^NSString *{return r.running?@"flashDump.problem.reading":nil;};mark.reader.other=^NSString *{return c.running?@"flashDump.installer.copying":nil;};
}
static TIOFlashDump *Running(void){return Mark().reader.running?Mark().reader:Dump();}   /* the one that runs, or the copy */
static TIOFlashDump *Dump(void){
#if TIO_UI_PREVIEW
 if(Canned)return Canned;
#endif
 static TIOFlashDump *dump;static dispatch_once_t once;
 dispatch_once(&once,^{
  NSURL *home=[NSURL fileURLWithPath:NSHomeDirectory()];
  dump=[[TIOFlashDump alloc]initWithDirectory:[home URLByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/FlashDump" isDirectory:YES] sandbox:home];
  dump.peer=^NSString *{return TIOProtocolLinkState()==TIOProtocolLinkDown?nil:TIOProtocolDevice();};
  dump.allowed=^BOOL{id stage=TIOOTAFlashStatus()[@"stage"];return UIApplication.sharedApplication.applicationState!=UIApplicationStateBackground&&[stage isKindOfClass:NSNumber.class];};
  dump.installing=^BOOL{id stage=TIOOTAFlashStatus()[@"stage"];return [stage isKindOfClass:NSNumber.class]&&[stage doubleValue]!=0;};
  dump.caps=^uint32_t{return TDGlassesCaps();};dump.backupRefresh=^int{return TDGlassesBackupRefresh();};dump.firmware=^NSDictionary *{NSString *b=TDGlassesBuild();return b?@{@"build":b}:nil;};dump.send=^BOOL(NSData *d){return TIOProtocolSendBusiness(TIOFeature_flashCopy,15,d);};
#if TIO_WIRE_LOG
  dump.recording=^BOOL{return TIOWireLogActive();};
#endif
  __weak TIOFlashDump *weak=dump;
  /* No recording block: the wire log may run, the record holds nothing personal. */
  TIOInstallerMark *mark=TheMark=[[TIOInstallerMark alloc]initWithSandbox:home];TIOFlashDump *reader=mark.reader;
  reader.peer=^NSString *{return TIOProtocolLinkState()==TIOProtocolLinkDown?nil:TIOProtocolConnectedDevice();};   /* it starts with the question that makes glasses known */
  reader.allowed=dump.allowed;reader.installing=dump.installing;reader.caps=dump.caps;reader.firmware=dump.firmware;reader.send=^BOOL(NSData *d){return TIOInstallerMarkSend(d);};mark.changes=^NSUInteger{return TIOOTAFlashLinkChanges();};Pair(dump,mark);
  dump.changed=reader.changed=^{
   BOOL on=Running().running;if(on!=(Clock!=nil)){
    [Clock invalidate];Clock=on?[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){(void)t;[Running() tick];if(Running().running)TIOScreenHold(@"flash-copy",YES);}]:nil;TIOScreenHold(@"flash-copy",on);}
   [NSNotificationCenter.defaultCenter postNotificationName:DumpChanged object:nil];
  };
  NSNotificationCenter *c=NSNotificationCenter.defaultCenter;
  /* These only ever end a run. */
  [c addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;if(TIOProtocolLinkState()==TIOProtocolLinkDown){[weak linkDown];[mark linkDown];[NSNotificationCenter.defaultCenter postNotificationName:DumpChanged object:nil];}}];
  [c addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){[mark lost:n.object];[NSNotificationCenter.defaultCenter postNotificationName:DumpChanged object:nil];}];   /* the mark only: the copy counts its own drops */
  [c addObserverForName:TDGlassesStatusDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak noteGlasses];[mark noteGlasses];[NSNotificationCenter.defaultCenter postNotificationName:DumpChanged object:nil];}];
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:c left:^{[weak cancel];[mark.reader cancel];} back:nil];
 });
 return dump;
}
BOOL TIOFlashDumpRunning(void){return Running().running;}
TIOInstallerCopy TIOInstallerCopyNow(void){return Mark().inUse;}
TIOInstallerMark *TIOInstallerMarkShared(void){return Mark();}
BOOL TIOFlashDumpConsume(NSDictionary *event){return TIOFlashDumpIsReply(event)&&[Running() consume:event];}
BOOL TIOFlashDumpConsumeFile(NSDictionary *event){
 if(!TIOFlashDumpOwnsFile(event))return NO;
 NSDictionary *e=TIOFlashDumpEventForMain(event);   /* the bytes come from the finished file; their count moves the amount shown */
 dispatch_async(dispatch_get_main_queue(),^{[Running() fileEvent:e];});return YES;   /* a late file of the other is none of its own: it removes it */
}
static NSString *Region(unsigned r){
 static NSString *const key[TDD_REGIONS]={@"flashDump.region.list",@"flashDump.region.map",@"flashDump.region.font",@"flashDump.region.resourceA",@"flashDump.region.resourceB",@"flashDump.region.data",@"flashDump.region.backup",@"flashDump.region.nor",@"flashDump.region.spare",@"flashDump.region.chip"};
 return r<TDD_REGIONS?TIOText(key[r]):@"";
}
static NSString *Megabytes(uint64_t n){return [NSString stringWithFormat:@"%.1f MB",n/1048576.0];}
/* The part asked for or arriving now, in words: its region, and which of the region's parts when it has more than one. */
static NSString *PartWords(TIOFlashDump *d){
 NSString *format=TIOText(@"flashDump.detail.part");   /* "%@, part %u of %u" */
 return d.partCount>1?[NSString stringWithFormat:format,Region(d.currentRegion),d.partNumber,d.partCount]:Region(d.currentRegion);
}
/* How much is copied: with the part that arrives now (bytesShown), and a whole percent that reads 100 only when all is there. */
static NSString *Amount(TIOFlashDump *d){
 uint64_t shown=d.bytesShown,total=d.bytesTotal;unsigned percent=total?(unsigned)MIN((uint64_t)100,shown*100/total):0;NSString *format=TIOText(@"flashDump.detail.amount");   /* "%@ of %@ (%u %%)" */
 return [NSString stringWithFormat:format,Megabytes(shown),Megabytes(total),percent];
}
/* This copy cannot go on: the page offers only to delete it and start again. A finished copy of another firmware is whole, so
 * it stays what it is until a part of it turns out not to match. */
static BOOL Changed(TIOFlashDump *d){return d.started&&!d.running&&(d.outdated||(!d.finished&&d.otherFirmware));}
static NSString *StateWord(TIOFlashDump *d){
 if(Changed(d))return TIOText(@"flashDump.state.outdated");
 if(d.running)return d.comparing||d.state==TIOFlashDumpGreeting||d.state==TIOFlashDumpChecking?TIOText(@"flashDump.state.checking"):TIOText(@"flashDump.state.reading");
 if(d.finished&&d.otherFirmware)return TIOText(@"flashDump.state.finishedOther");   /* not a copy of what runs now */
 if(d.finished)return TIOText(d.unstable||d.lostPages?@"flashDump.state.gaps":@"flashDump.state.finished");
 return TIOText(d.started?@"flashDump.state.paused":@"flashDump.state.none");
}
static NSString *Measured(TIOFlashDump *d){
 return d.measuredSeconds?[NSString stringWithFormat:TIOText(@"flashDump.detail.measured"),Megabytes((uint64_t)d.measuredBytes),d.measuredSeconds,ceil([d secondsLeftWithPersonal:d.personal]/60),ceil([d secondsLeftWithPersonal:YES]/60)]:nil;
}
static NSString *WithMeasured(NSString *text){NSString *m=Measured(Dump());return m?[NSString stringWithFormat:@"%@\n\n%@",m,text]:text;}
static NSString *StateDetail(TIOFlashDump *d){
 NSMutableArray *l=[NSMutableArray new];if(Changed(d))return TIOText(@"flashDump.problem.changed");
 if(d.problem)[l addObject:TIOText(d.problem)];
 if(d.running&&d.partCount)[l addObject:PartWords(d)];
 if(d.started)[l addObject:Amount(d)];
 if(d.running&&d.bytesPerSecond>0)[l addObject:[NSString stringWithFormat:TIOText(@"flashDump.detail.rate"),d.bytesPerSecond/1024,ceil((d.bytesTotal-d.bytesShown)/d.bytesPerSecond/60)]];
 if(!d.running&&!d.finished&&Measured(d))[l addObject:Measured(d)];
 if(d.lostPages)[l addObject:d.lostPages==1?TIOText(@"flashDump.detail.lost.one"):[NSString stringWithFormat:TIOText(@"flashDump.detail.lost"),d.lostPages]];
 if(d.unstable)[l addObject:d.unstable==1?TIOText(@"flashDump.detail.unstable.one"):[NSString stringWithFormat:TIOText(@"flashDump.detail.unstable"),d.unstable]];
 return l.count?[l componentsJoinedByString:@"\n"]:nil;
}
static NSString *MarkWord(TIOInstallerCopy c){
 return TIOText(c==TIOInstallerCopyA?@"flashDump.installer.a":c==TIOInstallerCopyB?@"flashDump.installer.b":c==TIOInstallerCopyUnclear?@"flashDump.installer.unclear":@"flashDump.installer.notRead");
}
static NSString *MarkDetail(TIOInstallerMark *m){
 if(m.reader.running)return TIOText(@"flashDump.state.checking");
 if(m.inUse==TIOInstallerCopyUnclear)return TIOText(@"flashDump.installer.unclear.detail");
 NSString *p=m.reader.problem;return p?TIOText([p isEqual:@"flashDump.problem.noTemperature"]?@"flashDump.installer.noTemperature":p):nil;   /* the copy's text speaks of the copy */
}

/* An action that cannot be taken now. A word or two stand at the row's end; a sentence there would be a narrow column of many
 * lines, so it goes under the title. */
static void Refused(UITableViewCell *c,NSString *title,NSString *key){
 NSString *why=TIOText(key);BOOL sentence=[why hasSuffix:@"."]||[why hasSuffix:@"。"];
 TIOKitUnavailableRow(c,title,sentence?@"":why);if(sentence)TIOKitRowSetDetail(c,why);
}
@interface TIOFlashDumpPage:UITableViewController @end
@implementation TIOFlashDumpPage{NSTimer *_look;NSArray<NSArray<NSString *> *> *_rows;}
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.flashDump");TIOAttachInfo(self,TIOText(@"hub.row.flashDump"),TIOText(@"flashDump.info"));
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:DumpChanged object:nil];(void)Dump();
}
/* The glasses' caps age out (TDPhoneRun.h). While the page shows and no run is open they are asked for again: the status
 * read every glasses page makes, not a dump command. */
- (void)look{
 static NSTimeInterval asked;NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(TIOFlashDumpRunning())return;
 if(!TDGlassesCaps()&&TIOProtocolDevice().length&&(asked<=0||now-asked>=20)){asked=now;(void)TDGlassesCapsRefresh();}
 [self refresh];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self look];__weak typeof(self) weak=self;[_look invalidate];_look=[NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t){(void)t;[weak look];}];}
- (void)viewDidDisappear:(BOOL)animated{[super viewDidDisappear:animated];[_look invalidate];_look=nil;}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
/* The rows that fit the copy and the glasses now. The glasses' answers change this at any moment, so the table is never asked
 * about it directly: it draws, answers taps and writes its footers from _rows, taken when it reloads. A group without rows
 * isn't in the list: iOS keeps about 35 points for an empty section, whatever heights the table is given, and Installer stands
 * below two that are often empty. So a group goes by its first row, never by its number. */
- (NSArray<NSArray<NSString *> *> *)rowsNow{
 TIOFlashDump *d=Dump();NSArray *installer=@[@"installer",Mark().reader.running?@"installer-stop":@"installer-read"];if(Changed(d))return @[@[@"status",@"again"],installer];
 NSMutableArray *all=[NSMutableArray arrayWithObject:@[@"status",@"backup",d.running?@"stop":d.switchedOff?@"switchOn":@"run"]];
 if(!d.running&&!d.personal&&d.backupDone)[all addObject:@[@"personal"]];
 if(d.started&&!d.running)[all addObject:@[@"share",@"delete"]];
 [all addObject:installer];return all;
}
- (void)refresh{[Dump() noteGlasses];[Mark() noteGlasses];TIOKitReadRows(self.tableView);_rows=[self rowsNow];[self.tableView reloadData];}
- (NSArray<NSArray<NSString *> *> *)groups{if(!_rows){[Dump() noteGlasses];_rows=[self rowsNow];}return _rows;}
- (NSArray<NSString *> *)rows:(NSInteger)section{return [self groups][(NSUInteger)section];}
- (BOOL)applies:(NSString *)row{[Dump() noteGlasses];for(NSArray *s in [self rowsNow])if([s containsObject:row])return YES;return NO;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)v{return (NSInteger)[self groups].count;}
- (NSInteger)tableView:(UITableView *)v numberOfRowsInSection:(NSInteger)s{return (NSInteger)[self rows:s].count;}
- (NSString *)tableView:(UITableView *)v titleForHeaderInSection:(NSInteger)s{return [[self rows:s].firstObject isEqual:@"installer"]?TIOText(@"flashDump.installer.title"):nil;}
- (NSString *)tableView:(UITableView *)v titleForFooterInSection:(NSInteger)s{
 NSString *first=[self rows:s].firstObject;
 return TIOText([first isEqual:@"installer"]?@"flashDump.installer.footer":[first isEqual:@"personal"]?@"flashDump.personal.footer":[first isEqual:@"share"]?@"flashDump.share.footer":@"flashDump.footer");
}
- (UITableViewCell *)tableView:(UITableView *)v cellForRowAtIndexPath:(NSIndexPath *)p{
 NSString *k=[self rows:p.section][(NSUInteger)p.row];TIOFlashDump *d=Dump();UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:k];c.accessibilityIdentifier=[@"flash-dump-" stringByAppendingString:[k isEqual:@"stop"]||[k isEqual:@"switchOn"]?@"run":[k isEqual:@"installer-stop"]?@"installer-read":k];   /* one place in the table, three actions, and for the mark two */
 if([k isEqual:@"installer"]){TIOKitValueRow(c,TIOText(@"flashDump.installer"),MarkWord(Mark().inUse));TIOKitRowSetDetail(c,MarkDetail(Mark()));c.accessoryType=UITableViewCellAccessoryNone;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if([k isEqual:@"installer-read"]){NSString *no=[Mark().reader refusal];if(no)Refused(c,TIOText(@"flashDump.installer.read"),no);else TIOKitActionRow(c,TIOText(@"flashDump.installer.read"));return c;}
 if([k isEqual:@"status"]||[k isEqual:@"backup"]){
  BOOL status=[k isEqual:@"status"];TIOKitValueRow(c,TIOText(status?@"flashDump.status":@"flashDump.backup"),status?StateWord(d):TIOText(d.backupDone?@"flashDump.backup.read":@"flashDump.backup.notRead"));
  TIOKitRowSetDetail(c,status?StateDetail(d):d.backupDone&&!d.otherFirmware?TIOText(@"flashDump.backup.check"):nil);c.accessoryType=UITableViewCellAccessoryNone;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;
 }
 if([k isEqual:@"again"]){NSString *no=[d refusalForNewCopy];if(no)Refused(c,TIOText(@"flashDump.again"),no);else TIOKitDestructiveRow(c,TIOText(@"flashDump.again"));return c;}
 if([k isEqual:@"delete"]){TIOKitDestructiveRow(c,TIOText(@"flashDump.delete"));return c;}
 if([k isEqual:@"share"]){TIOKitActionRow(c,TIOText(@"flashDump.share"));return c;}
 if([k isEqual:@"stop"]||[k isEqual:@"installer-stop"]){TIOKitActionRow(c,TIOText(@"flashDump.stop"));return c;}
 if([k isEqual:@"switchOn"]){TIOKitActionRow(c,TIOText(@"flashDump.switchOn"));return c;}
 NSString *title=TIOText([k isEqual:@"personal"]?@"flashDump.personal":d.started&&!d.finished?@"flashDump.resume":@"flashDump.start"),*no=[k isEqual:@"run"]&&d.finished&&d.otherFirmware?@"flashDump.problem.changed":[k isEqual:@"run"]&&d.finished&&!d.unstable?@"flashDump.state.finished":[d refusalWithPersonal:[k isEqual:@"personal"]];
 if(no)Refused(c,title,no);else TIOKitActionRow(c,title);
 return c;
}
- (void)tableView:(UITableView *)v didSelectRowAtIndexPath:(NSIndexPath *)p{
 [v deselectRowAtIndexPath:p animated:YES];NSString *k=[self rows:p.section][(NSUInteger)p.row];TIOFlashDump *d=Dump();
 if(![self applies:k]){[self refresh];return;}   /* drawn before the last answer */
 __weak TIOFlashDumpPage *weak=self;
 if([k isEqual:@"share"]){
  UIActivityViewController *s=[[UIActivityViewController alloc]initWithActivityItems:d.files applicationActivities:nil];UITableViewCell *c=[v cellForRowAtIndexPath:p];
  s.popoverPresentationController.sourceView=c?:self.view;s.popoverPresentationController.sourceRect=c?c.bounds:CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);[self presentViewController:s animated:YES completion:nil];return;
 }
 if([k isEqual:@"delete"]){TIOConfirm(self,TIOText(@"flashDump.delete.title"),TIOText(@"flashDump.delete.message"),TIOText(@"flashDump.delete"),YES,^{(void)[Dump() deleteDump];});return;}
 if([k isEqual:@"again"]&&[d refusalForNewCopy]){[self refresh];return;}
 if([k isEqual:@"again"]){TIOConfirm(self,TIOText(@"flashDump.again.title"),[NSString stringWithFormat:@"%@\n\n%@",TIOText(@"flashDump.delete.message"),TIOText(@"flashDump.confirm.messageFirst")],TIOText(@"flashDump.again"),YES,^{
  /* Only while a new copy can follow, and only as long as this one is still of no use. */
  [Dump() noteGlasses];if(!Changed(Dump())||[Dump() refusalForNewCopy]){[weak refresh];return;}
  if([Dump() deleteDump])(void)[Dump() startWithPersonal:NO];});return;}
 if([k isEqual:@"stop"]){[d cancel];return;}
 if([k isEqual:@"installer-read"]){if(![Mark() read])[self refresh];return;}
 if([k isEqual:@"installer-stop"]){[Mark().reader cancel];return;}
 if([k isEqual:@"switchOn"]){TIOConfirm(self,TIOText(@"flashDump.switchOn.title"),TIOText(@"flashDump.switchOn.message"),TIOText(@"flashDump.switchOn"),NO,^{[Dump() switchOn];});return;}
 BOOL personal=[k isEqual:@"personal"];
 if((!personal&&!([k isEqual:@"run"]))||(!personal&&d.finished&&!d.unstable))return;
 if([d refusalWithPersonal:personal]){[self refresh];return;}
 if(!personal){TIOConfirm(self,TIOText(@"flashDump.confirm.title"),WithMeasured(TIOText(d.personal?@"flashDump.confirm.messagePersonal":d.measuredSeconds?@"flashDump.confirm.message":@"flashDump.confirm.messageFirst")),TIOText(d.started?@"flashDump.resume":@"flashDump.start"),NO,^{(void)[Dump() startWithPersonal:NO];});return;}
 /* Two confirmations, for what these regions hold. */
 TIOConfirm(self,TIOText(@"flashDump.personal.title"),WithMeasured(TIOText(@"flashDump.personal.message")),TIOText(@"flashDump.personal.next"),NO,^{
  TIOConfirm(weak,TIOText(@"flashDump.personal.title2"),TIOText(@"flashDump.personal.message2"),TIOText(@"flashDump.personal.action"),YES,^{(void)[Dump() startWithPersonal:YES];});});
}
@end
UIViewController *TIOFlashDumpController(void){return [[TIOFlashDumpPage alloc]initWithStyle:UITableViewStyleInsetGrouped];}
#if TIO_UI_PREVIEW
extern TIOFlashDump *TIOFlashCopyFixture(NSString *name);   /* preview/FlashCopyFixtures.m */
extern TIOInstallerMark *TIOInstallerMarkFixture(NSString *name);
UIViewController *TIOFlashDumpPreviewController(NSString *fixture){
 Canned=TIOFlashCopyFixture(fixture);CannedMark=TIOInstallerMarkFixture(fixture);Pair(Canned,CannedMark);Canned.changed=CannedMark.reader.changed=^{[NSNotificationCenter.defaultCenter postNotificationName:DumpChanged object:nil];};
 return TIOFlashDumpController();
}
#endif
