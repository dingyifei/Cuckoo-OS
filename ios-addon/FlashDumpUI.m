#import "FlashDumpUI.h"
#import "FlashDump.h"
#import "AppPresence.h"
#import "ExperimentalOTAFlash.h"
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
#endif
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
  dump.caps=^uint32_t{return TDGlassesCaps();};dump.firmware=^NSDictionary *{NSString *b=TDGlassesBuild();return b?@{@"build":b}:nil;};dump.send=^BOOL(NSData *d){return TIOProtocolSendBusiness(15,d);};
#if TIO_WIRE_LOG
  dump.recording=^BOOL{return TIOWireLogActive();};
#endif
  __weak TIOFlashDump *weak=dump;
  dump.changed=^{
   BOOL on=weak.running;if(on!=(Clock!=nil)){
    [Clock invalidate];Clock=on?[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){(void)t;[weak tick];if(weak.running)TIOScreenHold(@"flash-copy",YES);}]:nil;TIOScreenHold(@"flash-copy",on);}
   [NSNotificationCenter.defaultCenter postNotificationName:DumpChanged object:nil];
  };
  NSNotificationCenter *c=NSNotificationCenter.defaultCenter;
  /* These only ever end a run. */
  [c addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;if(TIOProtocolLinkState()==TIOProtocolLinkDown)[weak linkDown];}];
  [c addObserverForName:TDGlassesStatusDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak noteGlasses];[NSNotificationCenter.defaultCenter postNotificationName:DumpChanged object:nil];}];
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:c left:^{[weak cancel];} back:nil];
 });
 return dump;
}
BOOL TIOFlashDumpRunning(void){return Dump().running;}
BOOL TIOFlashDumpConsume(NSDictionary *event){return TIOFlashDumpIsReply(event)&&[Dump() consume:event];}
BOOL TIOFlashDumpConsumeFile(NSDictionary *event){
 if(!TIOFlashDumpOwnsFile(event))return NO;
 NSMutableDictionary *e=[event mutableCopy];[e removeObjectForKey:@"chunkData"];   /* the bytes come from the finished file */
 dispatch_async(dispatch_get_main_queue(),^{[Dump() fileEvent:e];});return YES;
}
static NSString *Region(unsigned r){
 static NSString *const key[TDD_REGIONS]={@"flashDump.region.list",@"flashDump.region.map",@"flashDump.region.font",@"flashDump.region.resourceA",@"flashDump.region.resourceB",@"flashDump.region.data",@"flashDump.region.backup",@"flashDump.region.nor",@"flashDump.region.spare",@"flashDump.region.chip"};
 return r<TDD_REGIONS?TIOText(key[r]):@"";
}
static NSString *Megabytes(uint64_t n){return [NSString stringWithFormat:@"%.1f MB",n/1048576.0];}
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
 if(d.running)[l addObject:Region(d.currentRegion)];
 if(d.started)[l addObject:[NSString stringWithFormat:TIOText(@"flashDump.detail.amount"),Megabytes(d.bytesDone),Megabytes(d.bytesTotal)]];
 if(d.running&&d.bytesPerSecond>0)[l addObject:[NSString stringWithFormat:TIOText(@"flashDump.detail.rate"),d.bytesPerSecond/1024,ceil((d.bytesTotal-d.bytesDone)/d.bytesPerSecond/60)]];
 if(!d.running&&!d.finished&&Measured(d))[l addObject:Measured(d)];
 if(d.lostPages)[l addObject:d.lostPages==1?TIOText(@"flashDump.detail.lost.one"):[NSString stringWithFormat:TIOText(@"flashDump.detail.lost"),d.lostPages]];
 if(d.unstable)[l addObject:d.unstable==1?TIOText(@"flashDump.detail.unstable.one"):[NSString stringWithFormat:TIOText(@"flashDump.detail.unstable"),d.unstable]];
 return l.count?[l componentsJoinedByString:@"\n"]:nil;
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
 static NSTimeInterval asked;NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(Dump().running)return;
 if(!TDGlassesCaps()&&TIOProtocolDevice().length&&(asked<=0||now-asked>=20)){asked=now;(void)TDGlassesCapsRefresh();}
 [self refresh];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self look];__weak typeof(self) weak=self;[_look invalidate];_look=[NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t){(void)t;[weak look];}];}
- (void)viewDidDisappear:(BOOL)animated{[super viewDidDisappear:animated];[_look invalidate];_look=nil;}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
/* The rows that fit the copy and the glasses now. The glasses' answers change this at any moment, so the table is never asked
 * about it directly: it draws, answers taps and writes its footers from _rows, taken when it reloads. */
- (NSArray<NSArray<NSString *> *> *)rowsNow{
 TIOFlashDump *d=Dump();if(Changed(d))return @[@[@"status",@"again"],@[],@[]];
 return @[@[@"status",@"backup",d.running?@"stop":d.switchedOff?@"switchOn":@"run"],d.running||d.personal||!d.backupDone?@[]:@[@"personal"],d.started&&!d.running?@[@"share",@"delete"]:@[]];
}
- (void)refresh{[Dump() noteGlasses];_rows=[self rowsNow];[self.tableView reloadData];}
- (NSArray<NSString *> *)rows:(NSInteger)section{if(!_rows){[Dump() noteGlasses];_rows=[self rowsNow];}return _rows[(NSUInteger)section];}
- (BOOL)applies:(NSString *)row{[Dump() noteGlasses];for(NSArray *s in [self rowsNow])if([s containsObject:row])return YES;return NO;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)v{return 3;}
- (NSInteger)tableView:(UITableView *)v numberOfRowsInSection:(NSInteger)s{return (NSInteger)[self rows:s].count;}
- (NSString *)tableView:(UITableView *)v titleForFooterInSection:(NSInteger)s{return s==0?TIOText(@"flashDump.footer"):s==1&&[self rows:1].count?TIOText(@"flashDump.personal.footer"):s==2&&[self rows:2].count?TIOText(@"flashDump.share.footer"):nil;}
- (UITableViewCell *)tableView:(UITableView *)v cellForRowAtIndexPath:(NSIndexPath *)p{
 NSString *k=[self rows:p.section][(NSUInteger)p.row];TIOFlashDump *d=Dump();UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:k];c.accessibilityIdentifier=[@"flash-dump-" stringByAppendingString:[k isEqual:@"stop"]||[k isEqual:@"switchOn"]?@"run":k];   /* one place in the table, three actions */
 if([k isEqual:@"status"]||[k isEqual:@"backup"]){
  BOOL status=[k isEqual:@"status"];TIOKitValueRow(c,TIOText(status?@"flashDump.status":@"flashDump.backup"),status?StateWord(d):TIOText(d.backupDone?@"flashDump.backup.read":@"flashDump.backup.notRead"));
  TIOKitRowSetDetail(c,status?StateDetail(d):d.backupDone&&!d.otherFirmware?TIOText(@"flashDump.backup.check"):nil);c.accessoryType=UITableViewCellAccessoryNone;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;
 }
 if([k isEqual:@"again"]){NSString *no=[d refusalForNewCopy];if(no)Refused(c,TIOText(@"flashDump.again"),no);else TIOKitDestructiveRow(c,TIOText(@"flashDump.again"));return c;}
 if([k isEqual:@"delete"]){TIOKitDestructiveRow(c,TIOText(@"flashDump.delete"));return c;}
 if([k isEqual:@"share"]){TIOKitActionRow(c,TIOText(@"flashDump.share"));return c;}
 if([k isEqual:@"stop"]){TIOKitActionRow(c,TIOText(@"flashDump.stop"));return c;}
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
UIViewController *TIOFlashDumpPreviewController(NSString *fixture){
 Canned=TIOFlashCopyFixture(fixture);Canned.changed=^{[NSNotificationCenter.defaultCenter postNotificationName:DumpChanged object:nil];};
 return TIOFlashDumpController();
}
#endif
