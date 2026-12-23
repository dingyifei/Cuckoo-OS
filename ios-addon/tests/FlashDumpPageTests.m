// The Flash copy page (FlashDumpUI.m) and the Sensor log page (SyslogPullUI.m) with the real UIKit (Mac Catalyst) and the real
// FlashDump.m, driven through the table's data source and delegate. The glasses are the variables below. What it pins:
// - the table's rows, taps and footers come from what was drawn: the glasses' answer between drawing and the tap never makes the
//   page index rows that are gone, and a tap whose row no longer applies does nothing but draw the page again;
// - "Out of date" stays while the glasses are away, the wire log records, their answer is old or the app was started again, until
//   the same glasses report the copy's firmware or the copy is deleted;
// - "Delete copy and start again" deletes nothing while no new copy could start, and a refused start leaves no line in Status;
// - the Sensor log page refuses while a copy runs, and the channel hook takes the copy's file events before the Sensor log sees them;
// - the installer's section is always there, apart from the copy: its answers, its refusals, one run at a time, and an answer that goes
//   with the connection;
// - while a part arrives, Status names it and its amount moves with the part's own progress events, with a whole percent, in English
//   and Chinese; the page is told on the run's tick, not per chunk.
#import <UIKit/UIKit.h>
#import "FlashDump.h"
#import "FlashDumpUI.h"
#import "InstallerMark.h"
#import "TIOScreenHold.h"
#import "SyslogPullUI.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#import <CommonCrypto/CommonDigest.h>
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// Where a source file calls a function: its one call outside comments and strings, else NSNotFound. The condition around it may change.
static NSUInteger OnlyCall(NSString *source,NSString *name){
 NSRegularExpression *quiet=[NSRegularExpression regularExpressionWithPattern:@"\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'|//[^\\n]*|/\\*[\\s\\S]*?\\*/" options:0 error:nil];
 NSString *code=[quiet stringByReplacingMatchesInString:source options:0 range:NSMakeRange(0,source.length) withTemplate:@" "];
 NSRegularExpression *call=[NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"\\b%@\\s*\\(",name] options:0 error:nil];
 NSArray<NSTextCheckingResult *> *all=[call matchesInString:code options:0 range:NSMakeRange(0,code.length)];return all.count==1?all[0].range.location:NSNotFound;
}

// ---- What the pages link to
NSNotificationName const TIOProtocolLinkDidChangeNotification=@"link",TIOProtocolGlassesLostNotification=@"lost";
NSString *const TDGlassesStatusDidChangeNotification=@"status";
static NSString *Asked;static void (^Yes)(void);   // the last question
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){(void)from;(void)message;(void)action;(void)destructive;Asked=title;Yes=[confirmed copy];}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}
NSString *TIOProtocolDevice(void){return @"glasses-1";} id TIOProtocolPlugin(TIOFeature feature){(void)feature;return nil;}
static TIOProtocolLink Link=(TIOProtocolLink)0;static NSString *Runs;static BOOL (^Sent)(NSData *);   // what the app's own pair of runs sees, without a fixture
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
BOOL TIOProtocolSendBusiness(TIOFeature feature,NSInteger business,NSData *payload){(void)feature;return business==15&&Sent&&Sent(payload);}
id TIOProtocolStatusPlugin(void){return @"connection";} BOOL TIOProtocolDeliver(id plugin,NSInteger business,NSData *payload){return plugin&&TIOProtocolSendBusiness(TIOFeature_status,business,payload);}
TDAsked TDGlassesAsk(void){return TDAskedNotNow;} BOOL TDGlassesAsking(void){return NO;} NSString *TIOProtocolConnectedDevice(void){return @"glasses-1";} static NSUInteger Changes;NSUInteger TIOOTAFlashLinkChanges(void){return Changes;} void TIOOTAFlashSetInstallerCheck(NSString *(^check)(NSString *)){(void)check;}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
uint32_t TDGlassesCaps(void){return TD_CAPS_SENT;}
int TDGlassesBackupRefresh(void){return -1;}   // no backup refresh known: no refusal from it (FlashDumpTests.m checks the rule)
NSString *TDGlassesBuild(void){return Runs;}
NSString *TDGlassesFirmware(void){return nil;}
BOOL TDGlassesCapsRefresh(void){return YES;}

// ---- The glasses and a copy of firmware a, its backup whole and the rest not
static NSString *const Copied=@"aaaa",*const Newer=@"bbbb";
static NSString *Peer=@"glasses-1",*Build;static uint32_t Caps;static BOOL Recording,Installing;static NSURL *Box;static TIOFlashDump *Dump;
static NSString *Mark(NSString *s){NSData *b=[s dataUsingEncoding:NSUTF8StringEncoding];unsigned char h[32];CC_SHA256(b.bytes,(CC_LONG)b.length,h);NSMutableString *o=[NSMutableString new];for(int i=0;i<8;i++)[o appendFormat:@"%02x",h[i]];return o;}
static void CopyOf(BOOL outdated,BOOL all){
 NSMutableDictionary *rows=[NSMutableDictionary new];for(TIOFlashDumpPart *p in TIOFlashDumpPlan(NO))if(all||p.region==0||p.region==6)rows[[NSString stringWithFormat:@"%u.%x",p.region,p.offset]]=@{@"state":@"ok",@"build":Copied,@"sha256":@"",@"lost":@0};
 NSMutableDictionary *m=[@{@"format":@"tio-flash-dump-1",@"salt":@"s",@"peer":Mark(@"sglasses-1"),@"personal":@NO,@"drops":@0,@"runs":@1,@"build":Copied,@"segments":rows} mutableCopy];if(outdated)m[@"outdated"]=@YES;
 NSURL *home=[Box URLByAppendingPathComponent:@"FlashDump"];[NSFileManager.defaultManager createDirectoryAtURL:home withIntermediateDirectories:YES attributes:nil error:nil];
 CHECK([[NSJSONSerialization dataWithJSONObject:m options:0 error:nil] writeToURL:[home URLByAppendingPathComponent:@"manifest.json"] atomically:YES]);
}
static void Copy(BOOL outdated){CopyOf(outdated,NO);}
static void ListKept(void){   // a copy of firmware a with only the list of files kept: the first part asked for is the backup's first
 NSMutableDictionary *rows=[NSMutableDictionary new];for(TIOFlashDumpPart *p in TIOFlashDumpPlan(NO))if(p.region==0)rows[[NSString stringWithFormat:@"%u.%x",p.region,p.offset]]=@{@"state":@"ok",@"build":Copied,@"sha256":@"",@"lost":@0};
 NSDictionary *m=@{@"format":@"tio-flash-dump-1",@"salt":@"s",@"peer":Mark(@"sglasses-1"),@"personal":@NO,@"drops":@0,@"runs":@1,@"build":Copied,@"segments":rows};
 NSURL *home=[Box URLByAppendingPathComponent:@"FlashDump"];[NSFileManager.defaultManager removeItemAtURL:home error:nil];[NSFileManager.defaultManager createDirectoryAtURL:home withIntermediateDirectories:YES attributes:nil error:nil];
 CHECK([[NSJSONSerialization dataWithJSONObject:m options:0 error:nil] writeToURL:[home URLByAppendingPathComponent:@"manifest.json"] atomically:YES]);
}
TIOFlashDump *TIOFlashCopyFixture(NSString *name){   // FlashDumpUI.m's preview seam: an app start with what is on disk
 (void)name;Dump=[[TIOFlashDump alloc]initWithDirectory:[Box URLByAppendingPathComponent:@"FlashDump"] sandbox:Box];
 Dump.peer=^{return Peer;};Dump.allowed=^BOOL{return YES;};Dump.recording=^BOOL{return Recording;};Dump.installing=^BOOL{return Installing;};Dump.caps=^uint32_t{return Caps;};
 Dump.firmware=^NSDictionary *{return Build?@{@"build":Build}:nil;};Dump.room=^NSNumber *{return @(64ull<<30);};Dump.send=^BOOL(NSData *d){(void)d;return YES;};return Dump;
}
// ---- The installer mark and glasses that answer it
static TIOInstallerMark *Installer;static NSURL *Inbox;static NSMutableArray<NSData *> *Questions;static unsigned Result;static uint32_t Record[2]={0xffffffff,0xffffffff};
static BOOL Question(NSData *d){[Questions addObject:d];return YES;}
TIOInstallerMark *TIOInstallerMarkFixture(NSString *name){
 (void)name;Questions=[NSMutableArray new];Inbox=[Box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];Installer=[[TIOInstallerMark alloc]initWithSandbox:Box];TIOFlashDump *r=Installer.reader;
 r.peer=^{return Peer;};r.allowed=^BOOL{return YES;};r.installing=^BOOL{return Installing;};r.caps=^uint32_t{return Caps;};r.firmware=^NSDictionary *{return Build?@{@"build":Build}:nil;};r.send=^BOOL(NSData *d){return Question(d);};return Installer;
}
static NSDictionary *File;   // the event of the file that came last
static void Answer(unsigned most){   // the glasses answer up to so many questions, through the app's own entry points
 for(;Questions.count&&most;most--){
  NSData *d=Questions[0];[Questions removeObjectAtIndex:0];uint8_t raw[32],out[74];TDDCommand q;CHECK(tdd_uncarrier(d.bytes,d.length,raw,false)&&tdq_decode(raw,32,&q));if(q.op==TDD_OP_CANCEL)continue;
  TDDReply r={.session=Result?0:q.op==TDD_OP_HELLO?9:q.session,.sequence=q.sequence,.op=q.op,.region=q.region,.result=(uint8_t)Result};
  if(!Result&&q.op==TDD_OP_HELLO){r.a=TDD_REGIONS;r.b=TDD_SEGMENT_MAX;}else if(!Result&&q.op==TDD_OP_REGION){r.a=tdd_regions[q.region].bytes;r.b=tdd_regions[q.region].align;r.c=tdd_regions[q.region].flags;}else if(!Result){r.a=q.offset;r.b=q.length;}
  tdr_encode(raw,&r);tdd_carrier(out,raw,true);CHECK(TIOFlashDumpConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":@"glasses-1",@"payload":[NSData dataWithBytes:out length:74]}}));
  if(Result||q.op!=TDD_OP_SEGMENT)continue;
  CHECK(q.region==TDD_REGION_NOR&&q.offset==0x180000&&q.length==512&&q.flags==TDD_F_CONFIRM);NSMutableData *b=[NSMutableData dataWithLength:512];memset(b.mutableBytes,0xff,512);memcpy(b.mutableBytes,Record,8);
  unsigned char h[16];CC_MD5(b.bytes,512,h);NSMutableString *md5=[NSMutableString new];for(int i=0;i<16;i++)[md5 appendFormat:@"%02X",h[i]];[NSFileManager.defaultManager createDirectoryAtURL:Inbox withIntermediateDirectories:YES attributes:nil error:nil];
  NSURL *u=[Inbox URLByAppendingPathComponent:md5];CHECK([b writeToURL:u atomically:NO]);File=@{@"eventType":@"fileShareSuccess",@"role":@"receiver",@"taskId":[NSString stringWithFormat:@"74696f64756d7031%08x%08x",q.session,q.sequence],@"device":@{@"id":@"glasses-1"},@"filePath":u.path,@"fileName":[NSString stringWithFormat:@"tio-dump1.%08x.%08x.7.180000.200.c0.u0.bin",q.session,q.sequence]};
 }
}
static BOOL NoFile(void){return ![NSFileManager.defaultManager contentsOfDirectoryAtPath:Inbox.path error:nil].count;}
static void Deliver(void){CHECK(File&&TIOFlashDumpConsumeFile(File));File=nil;[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];}
static void Known(NSString *build){Build=build;Caps=build?TD_CAPS_SENT:0;}

// ---- The page as the table sees it
static UITableViewController *Page;
static UITableViewController *Open(void){Page=(UITableViewController *)TIOFlashDumpPreviewController(@"");[Page loadViewIfNeeded];[Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];return Page;}
static void Draw(void){((void(*)(id,SEL))[Page methodForSelector:NSSelectorFromString(@"refresh")])(Page,NSSelectorFromString(@"refresh"));}
static NSInteger Groups(void){return [Page numberOfSectionsInTableView:Page.tableView];}
static NSIndexPath *Find(NSString *row){   // where the drawn table shows it
 for(NSInteger s=0;s<Groups()-1;s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++){NSIndexPath *p=[NSIndexPath indexPathForRow:r inSection:s];if([[Page tableView:Page.tableView cellForRowAtIndexPath:p].accessibilityIdentifier isEqual:[@"flash-dump-" stringByAppendingString:row]])return p;}
 return nil;
}
static void Words(UIView *v,NSMutableArray *to){if([v isKindOfClass:UILabel.class]&&((UILabel *)v).text.length)[to addObject:((UILabel *)v).text];for(UIView *w in v.subviews)Words(w,to);}
static NSString *Shown(NSString *row){NSMutableArray *all=[NSMutableArray new];Words([Page tableView:Page.tableView cellForRowAtIndexPath:Find(row)],all);return [all componentsJoinedByString:@"|"];}
// The installer's two rows: always the last group, whatever the copy's groups hold.
static NSIndexPath *Read(void){return [NSIndexPath indexPathForRow:1 inSection:Groups()-1];}
static NSString *MarkRow(NSInteger row){
 CHECK([Page tableView:Page.tableView numberOfRowsInSection:Groups()-1]==2);UITableViewCell *c=[Page tableView:Page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:Groups()-1]];
 CHECK([c.accessibilityIdentifier isEqual:row?@"flash-dump-installer-read":@"flash-dump-installer"]);NSMutableArray *all=[NSMutableArray new];Words(c,all);return [all componentsJoinedByString:@"|"];
}
static BOOL Says(NSInteger row,NSString *key){return [[MarkRow(row) componentsSeparatedByString:@"|"] containsObject:TIOText(key)];}
static BOOL Tap(NSIndexPath *p){Asked=nil;Yes=nil;@try{[Page tableView:Page.tableView didSelectRowAtIndexPath:p];return YES;}@catch(NSException *e){fprintf(stderr,"the tap raised %s: %s\n",e.name.UTF8String,e.reason.UTF8String);return NO;}}
static BOOL OutOfDate(void){return Find(@"again")&&!Find(@"share")&&!Find(@"delete")&&!Find(@"backup")&&!Find(@"personal");}

/* The groups on screen, by their first row, each with its own footer and only the installer's with a title. No group is empty:
 * iOS leaves a hole for one, whatever heights it is given. */
static BOOL Grouped(NSArray<NSString *> *first){
 NSDictionary *footer=@{@"status":@"flashDump.footer",@"personal":@"flashDump.personal.footer",@"share":@"flashDump.share.footer",@"installer":@"flashDump.installer.footer"};BOOL ok=Groups()==(NSInteger)first.count;
 for(NSInteger s=0;ok&&s<Groups();s++){NSString *k=first[(NSUInteger)s],*title=[Page tableView:Page.tableView titleForHeaderInSection:s];
  ok=[Page tableView:Page.tableView numberOfRowsInSection:s]>0&&[[Page tableView:Page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:s]].accessibilityIdentifier isEqual:[@"flash-dump-" stringByAppendingString:k]]&&[[Page tableView:Page.tableView titleForFooterInSection:s] isEqual:TIOText(footer[k])]&&([k isEqual:@"installer"]?[title isEqual:TIOText(@"flashDump.installer.title")]:!title);}
 return ok;
}
int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2);Box=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];[NSFileManager.defaultManager createDirectoryAtURL:Box withIntermediateDirectories:YES attributes:nil error:nil];
 NSString *only=NSProcessInfo.processInfo.environment[@"ONLY"];   // one part alone, for a run on older code
 // 0. The app's own copy and mark, before any fixture stands in for them.
 if(!only||[only isEqual:@"app"]){
 NSNotificationCenter *center=NSNotificationCenter.defaultCenter;Questions=[NSMutableArray new];Inbox=[[NSURL fileURLWithPath:NSHomeDirectory()] URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];Sent=^BOOL(NSData *d){return Question(d);};
 CHECK(TIOInstallerCopyNow()==TIOInstallerCopyNotRead&&!TIOFlashDumpRunning());Link=TIOProtocolLinkUp;Runs=Newer;Page=(UITableViewController *)TIOFlashDumpController();[Page loadViewIfNeeded];
 void (^whole)(void)=^{CHECK(Tap(Read())&&TIOFlashDumpRunning()&&TIOScreenHeld(@"flash-copy"));Answer(99);Deliver();CHECK(!TIOFlashDumpRunning()&&!TIOScreenHeld(@"flash-copy")&&NoFile()&&TIOInstallerCopyNow()==TIOInstallerCopyA&&Says(0,@"flashDump.installer.a"));};
 whole();Link=TIOProtocolLinkDown;[center postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];Link=TIOProtocolLinkUp;CHECK(TIOInstallerCopyNow()==TIOInstallerCopyNotRead&&Says(0,@"flashDump.installer.notRead"));   // a short drop that is over when anybody asks
 // Two pairs of glasses: the link stays up when one of them is lost. Only the pair that was read counts.
 whole();[center postNotificationName:TIOProtocolGlassesLostNotification object:@"glasses-2"];CHECK(TIOInstallerCopyNow()==TIOInstallerCopyA);[center postNotificationName:TIOProtocolGlassesLostNotification object:@"glasses-1"];CHECK(TIOInstallerCopyNow()==TIOInstallerCopyNotRead&&Says(0,@"flashDump.installer.notRead"));
 CHECK(Tap(Read()));Answer(99);[center postNotificationName:TIOProtocolGlassesLostNotification object:@"glasses-1"];CHECK(!TIOFlashDumpRunning()&&!TIOScreenHeld(@"flash-copy")&&Says(0,@"flashDump.problem.dropped"));Deliver();CHECK(NoFile()&&TIOInstallerCopyNow()==TIOInstallerCopyNotRead);
 whole();Runs=Copied;[center postNotificationName:TDGlassesStatusDidChangeNotification object:nil];Runs=Newer;CHECK(TIOInstallerCopyNow()==TIOInstallerCopyNotRead);
 whole();Changes++;CHECK(TIOInstallerCopyNow()==TIOInstallerCopyNotRead);   // a connection that came or went, with no other word of it
 CHECK(Tap(Read())&&TIOFlashDumpRunning());[center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];[center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];CHECK(!TIOFlashDumpRunning()&&TIOInstallerCopyNow()==TIOInstallerCopyNotRead);
 CHECK(Tap(Read()));Answer(4);Link=TIOProtocolLinkDown;[center postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];CHECK(!TIOFlashDumpRunning()&&Says(0,@"flashDump.problem.dropped")&&Says(1,@"flashDump.problem.away"));
 // The app's own clock ends a run when the glasses are gone without a word; and nobody has to look at the page for an answer to go.
 Link=TIOProtocolLinkUp;CHECK(Tap(Read()));Answer(4);Link=TIOProtocolLinkDown;[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.3]];CHECK(!TIOFlashDumpRunning()&&Says(0,@"flashDump.problem.dropped"));Link=TIOProtocolLinkUp;
 whole();[center removeObserver:Page];Page=nil;Runs=Copied;[center postNotificationName:TDGlassesStatusDidChangeNotification object:nil];Runs=Newer;CHECK(TIOInstallerCopyNow()==TIOInstallerCopyNotRead);
 NSString *source=[NSString stringWithContentsOfFile:[@(argv[1]) stringByAppendingPathComponent:@"FlashDumpUI.m"] encoding:NSUTF8StringEncoding error:nil];CHECK([source containsString:@"reader.peer="]&&![source containsString:@"reader.recording="]);   // the wire log may run
 Sent=nil;Runs=nil;[center postNotificationName:TDGlassesStatusDidChangeNotification object:nil];
 }
 // 1. The glasses answer between drawing and the tap: every row of the old table can be tapped, and none does anything.
 if(!only||[only isEqual:@"tap"]){
 for(NSString *row in @[@"delete",@"share",@"personal",@"run",@"backup",@"status"]){
  Copy(NO);Known(nil);Open();NSIndexPath *p=Find(row);CHECK(p);Known(Newer);
  for(NSInteger s=0;s<Groups();s++){NSInteger n=[Page tableView:Page.tableView numberOfRowsInSection:s];BOOL whole=YES;@try{(void)[Page tableView:Page.tableView titleForFooterInSection:s];for(NSInteger r=0;r<n;r++)(void)[Page tableView:Page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:s]];}@catch(NSException *e){whole=NO;}CHECK(whole);}
  CHECK(Tap(p));if([row isEqual:@"status"])Draw();   // this row is in both tables and does nothing
  CHECK(!Asked&&!Page.presentedViewController&&OutOfDate()&&Dump.started);
 }
 // The other way: a table that says Out of date, and the copy's own firmware is back. Nothing is asked, nothing deleted.
 Copy(NO);Known(Newer);Open();NSIndexPath *again=Find(@"again");CHECK(again&&OutOfDate());Known(Copied);CHECK(Tap(again)&&!Asked&&Dump.started&&Find(@"delete")&&!Find(@"again"));
 // The page is being opened, its table counted and not read, when the glasses say that they have other firmware: two groups are left of four.
 Copy(NO);Known(nil);Page=(UITableViewController *)TIOFlashDumpPreviewController(@"");[Page loadViewIfNeeded];Page.view.frame=CGRectMake(0,0,390,800);NSInteger groups=Page.tableView.numberOfSections;Known(Newer);Draw();CHECK(groups>2&&Page.tableView.numberOfSections==2&&OutOfDate());
 // A question that is still open when that happens deletes nothing either.
 Copy(NO);Known(Newer);Open();CHECK(Tap(Find(@"again"))&&Yes);Known(Copied);Yes();CHECK(Dump.started&&!Dump.running);
 }
 // 2. Other firmware is a fact of the copy.
 if(!only||[only isEqual:@"fact"]){
 Copy(NO);Known(Copied);Open();CHECK(!OutOfDate()&&Find(@"share"));Known(Newer);Draw();CHECK(OutOfDate());
 Peer=nil;Draw();CHECK(OutOfDate());Peer=@"glasses-1";Known(nil);Draw();CHECK(OutOfDate());Recording=YES;Known(Newer);Draw();CHECK(OutOfDate());Recording=NO;
 Known(nil);Peer=nil;Open();CHECK(OutOfDate());                               // the app was started again
 Peer=@"glasses-2";Known(Copied);Draw();CHECK(OutOfDate());                   // other glasses say nothing about this copy
 Peer=@"glasses-1";Draw();CHECK(!OutOfDate()&&Find(@"share")&&Find(@"delete"));   // the same glasses run the copy's firmware again
 Known(Newer);Draw();CHECK(OutOfDate()&&[Dump deleteDump]);Draw();CHECK(!OutOfDate()&&!Find(@"share"));Open();CHECK(!OutOfDate());
 }
 // 3. Delete and start again only when a new copy can start.
 if(!only||[only isEqual:@"again"]){
 Copy(YES);Known(Newer);Peer=nil;Open();CHECK(Tap(Find(@"again"))&&!Asked&&Dump.started);Peer=@"glasses-1";Recording=YES;Draw();CHECK(Tap(Find(@"again"))&&!Asked);Recording=NO;Draw();
 CHECK(Tap(Find(@"again"))&&Yes);Peer=nil;Yes();CHECK(Dump.started&&!Dump.problem);Peer=@"glasses-1";Draw();CHECK(Tap(Find(@"again"))&&Yes);Yes();CHECK(Dump.running&&!Dump.files.count);[Dump cancel];CHECK([Dump deleteDump]);
 Draw();CHECK(Tap(Find(@"run"))&&Yes);Peer=nil;Yes();CHECK(!Dump.running&&!Dump.started&&!Dump.problem);Peer=@"glasses-1";
 }
 // 3b. After "Start install" the status question is not sent until the app starts again: the page says what to do, whether the
 // capabilities are unknown or still the old firmware's, and neither "Checking" nor "Needs newer firmware".
 if(!only||[only isEqual:@"install"]){
 Installing=YES;Known(nil);Open();for(int i=0;i<2;i++){NSString *t=Shown(@"run");CHECK([t containsString:TIOText(@"flashDump.problem.installing")]&&Tap(Find(@"run"))&&!Asked);Caps=TD_CAPS_TMG24;Build=@"cccc";Draw();}
 Installing=NO;Draw();CHECK([Shown(@"run") containsString:TIOText(@"flashDump.problem.caps")]);
 }
 // 3c. A finished copy stays whole after a flash, but says that it is not of the firmware that runs now; Share and Delete stay.
 if(!only||[only isEqual:@"other"]){
 CopyOf(NO,YES);Known(Copied);Open();CHECK([Shown(@"status") containsString:TIOText(@"flashDump.state.finished")]&&![Shown(@"status") containsString:TIOText(@"flashDump.state.finishedOther")]&&[Shown(@"backup") containsString:TIOText(@"flashDump.backup.check")]);
 Known(Newer);Draw();CHECK(![Shown(@"backup") containsString:TIOText(@"flashDump.backup.check")]);CHECK([Shown(@"status") containsString:TIOText(@"flashDump.state.finishedOther")]&&Find(@"share")&&Find(@"delete")&&Find(@"backup")&&!Find(@"again"));CHECK([Shown(@"run") containsString:TIOText(@"flashDump.problem.changed")]&&Tap(Find(@"run"))&&!Asked);
 Peer=nil;Draw();CHECK([Shown(@"status") containsString:TIOText(@"flashDump.state.finishedOther")]);Peer=@"glasses-1";Known(Copied);Draw();CHECK(![Shown(@"status") containsString:TIOText(@"flashDump.state.finishedOther")]);CHECK([Dump deleteDump]);
 }
 // 4. The Sensor log beside a copy.
 if(!only||[only isEqual:@"log"]){
 NSString *hook=[NSString stringWithContentsOfFile:[@(argv[1]) stringByAppendingPathComponent:@"GlassesChannelHook.m"] encoding:NSUTF8StringEncoding error:nil];CHECK(hook.length);NSUInteger own=OnlyCall(hook,@"TIOFlashDumpConsumeFile"),log=OnlyCall(hook,@"TIOSyslogCapturing");
 CHECK(own!=NSNotFound);CHECK(log!=NSNotFound);CHECK(own<log);
 Copy(NO);Known(Copied);Open();UITableViewController *page=(UITableViewController *)TIOSyslogPullController();[page loadViewIfNeeded];NSIndexPath *ask=[NSIndexPath indexPathForRow:1 inSection:0];Asked=nil;
 CHECK([Dump startWithPersonal:NO]);[page tableView:page.tableView didSelectRowAtIndexPath:ask];CHECK(!Asked);CHECK([[page tableView:page.tableView cellForRowAtIndexPath:ask].detailTextLabel.text isEqual:TIOText(@"common.ui.sensorLog.copying")]);
 [Dump cancel];[page tableView:page.tableView didSelectRowAtIndexPath:ask];CHECK(Asked);
 CHECK([Dump startWithPersonal:NO]);Yes();CHECK([[page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].detailTextLabel.text isEqual:TIOText(@"common.ui.sensorLog.copying")]);[Dump cancel];   // a copy that started while the question was open
 // It waits for the installer mark too, and its reason is true for both.
 CHECK([Installer read]);NSString *why=[page tableView:page.tableView cellForRowAtIndexPath:ask].detailTextLabel.text;CHECK([why isEqual:@"Not while Flash copy is reading the glasses"]||[why isEqual:@"闪存副本页正在读取眼镜时不可用"]);[Installer.reader cancel];Questions=[NSMutableArray new];
 }
 // 5. The installer's section.
 if(!only||[only isEqual:@"mark"]){
 // There whatever the copy is, with its title and footer, and it can be read beside a copy that is out of date, switched off or held back by the wire log.
 for(int i=0;i<5;i++){
  if(i==0)[NSFileManager.defaultManager removeItemAtURL:[Box URLByAppendingPathComponent:@"FlashDump"] error:nil];else if(i<4)CopyOf(i==2,i==3);Recording=i==4;Known(i==2?Newer:Copied);Open();CHECK(i!=2||OutOfDate());
  if(i==1){for(int k=0;k<2;k++){CHECK([Dump startWithPersonal:NO]);[Dump linkDown];}Draw();CHECK(Dump.switchedOff);}
  CHECK(Grouped(i==0||i==2?@[@"status",@"installer"]:@[@"status",@"personal",@"share",@"installer"]));
  CHECK(Says(0,@"flashDump.installer")&&Says(0,@"flashDump.installer.notRead")&&Says(1,@"flashDump.installer.read")&&![Installer.reader refusal]);
  NSString *status=Shown(@"status");CHECK(Tap(Read())&&!Asked&&TIOFlashDumpRunning());Draw();CHECK(Says(1,@"flashDump.stop")&&Says(0,@"flashDump.state.checking")&&[Shown(@"status") isEqual:status]);
  if(!i){CHECK([Shown(@"run") containsString:TIOText(@"flashDump.problem.reading")]&&Tap(Find(@"run"))&&!Asked&&!Dump.running);}   // the copy waits for it
  Answer(99);Deliver();CHECK(!TIOFlashDumpRunning()&&NoFile()&&Says(0,@"flashDump.installer.a")&&Says(1,@"flashDump.installer.read")&&TIOInstallerCopyNow()==TIOInstallerCopyA&&[Shown(@"status") isEqual:status]);
 }
 Recording=NO;Copy(NO);Known(Copied);Open();
 Record[1]=0x5a5a5a5a;CHECK(Tap(Read()));Answer(99);Deliver();CHECK(Says(0,@"flashDump.installer.b")&&TIOInstallerCopyNow()==TIOInstallerCopyB);
 Record[1]=0x1234;CHECK(Tap(Read())&&TIOInstallerCopyNow()==TIOInstallerCopyNotRead);Answer(99);Deliver();CHECK(Says(0,@"flashDump.installer.unclear")&&Says(0,@"flashDump.installer.unclear.detail"));Record[1]=0xffffffff;
 // Refused by the glasses: the reason stands under the value, and the row can be tapped again. The copy's own line keeps its text.
 NSDictionary *why=@{@(TDD_R_EARLY):@"flashDump.problem.early",@(TDD_R_LOCKED):@"flashDump.problem.locked",@(TDD_R_NO_TEMP):@"flashDump.installer.noTemperature"};
 for(NSNumber *n in why){Result=n.unsignedIntValue;CHECK(Tap(Read()));Answer(99);Result=0;CHECK(Says(0,@"flashDump.installer.notRead")&&Says(0,why[n])&&Says(1,@"flashDump.installer.read")&&!Dump.problem);}
 // Not possible from here: away, an install, old firmware. A tap then asks and sends nothing.
 for(int i=0;i<3;i++){Peer=i==0?nil:@"glasses-1";Installing=i==1;if(i==2)Caps=TD_CAPS_TMG24;Draw();CHECK(Says(1,@[@"flashDump.problem.away",@"flashDump.problem.installing",@"flashDump.problem.caps"][(NSUInteger)i])&&Tap(Read())&&!TIOFlashDumpRunning()&&!Questions.count);}Known(Copied);
 // Stop; a row drawn before the last answer; the file that comes late.
 Draw();CHECK(Tap(Read()));Answer(99);CHECK(Tap(Read())&&!TIOFlashDumpRunning()&&Says(0,@"flashDump.problem.stopped"));Deliver();CHECK(NoFile()&&Says(0,@"flashDump.installer.notRead"));
 Draw();CHECK([Installer read]);CHECK(Tap(Read())&&!TIOFlashDumpRunning());Questions=[NSMutableArray new];
 // A copy that runs: the row waits, and neither a reply nor a file of the copy reaches the mark. An old answer stays.
 Draw();CHECK(Tap(Read()));Answer(99);Deliver();CHECK([Dump startWithPersonal:NO]);Draw();CHECK(Says(1,@"flashDump.installer.copying")&&Tap(Read())&&!Installer.reader.running&&Dump.running&&TIOFlashDumpRunning()&&TIOInstallerCopyNow()==TIOInstallerCopyA);[Dump cancel];
 // The answer goes with the connection.
 Peer=nil;Draw();Peer=@"glasses-1";Draw();CHECK(Says(0,@"flashDump.installer.notRead")&&TIOInstallerCopyNow()==TIOInstallerCopyNotRead);CHECK([Dump deleteDump]);
 }
 // 6. A part that arrives: Status names it, and its amount moves with the part's own progress events, through the channel hook's entry.
 if(!only||[only isEqual:@"progress"]){
 ListKept();Known(Copied);Open();NSMutableArray<NSData *> *out=[NSMutableArray new];Dump.send=^BOOL(NSData *d){[out addObject:d];return YES;};
 __block unsigned posts=0;id watch=[NSNotificationCenter.defaultCenter addObserverForName:@"TIOFlashDumpChanged" object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;posts++;}];
 CHECK([Dump startWithPersonal:NO]);TDDCommand segment={0};
 while(out.count){   // the glasses: hello, their table, and the part, which then stays open
  NSData *d=out[0];[out removeObjectAtIndex:0];uint8_t raw[32],wire[74];TDDCommand q;CHECK(tdd_uncarrier(d.bytes,d.length,raw,false)&&tdq_decode(raw,32,&q));
  TDDReply r={.session=q.op==TDD_OP_HELLO?9:q.session,.sequence=q.sequence,.op=q.op,.region=q.region};
  if(q.op==TDD_OP_HELLO){r.a=TDD_REGIONS;r.b=TDD_SEGMENT_MAX;}else if(q.op==TDD_OP_REGION){r.a=tdd_regions[q.region].bytes;r.b=tdd_regions[q.region].align;r.c=tdd_regions[q.region].flags;}else if(q.op==TDD_OP_SEGMENT){r.a=q.offset;r.b=q.length;segment=q;}
  tdr_encode(raw,&r);tdd_carrier(wire,raw,true);CHECK(TIOFlashDumpConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":@"glasses-1",@"payload":[NSData dataWithBytes:wire length:74]}}));
 }
 CHECK(Dump.state==TIOFlashDumpReceiving&&segment.region==TDD_REGION_OTA&&!segment.offset&&!Dump.bytesDone);
 // Twelve chunks of 128 KiB, as the stock receiver tells them: 1.5 MB of the first of the backup's nine parts.
 NSString *task=[NSString stringWithFormat:@"74696f64756d7031%08x%08x",segment.session,segment.sequence];posts=0;
 for(int i=0;i<12;i++)CHECK(TIOFlashDumpConsumeFile(@{@"eventType":@"fileShareProgress",@"role":@"receiver",@"taskId":task,@"device":@{@"id":@"glasses-1"},@"progress":@0,@"chunkData":[NSMutableData dataWithLength:131072]}));
 [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
 CHECK(Dump.bytesShown==1572864&&!Dump.bytesDone&&!posts);   // no redraw per chunk
 [Dump tick];CHECK(posts==1);[Dump tick];CHECK(posts==1);    // the clock's tick draws it, once
 NSString *was=TIOUILanguageOverride();
 for(NSString *lang in @[TIOLangEnglish,TIOLangChinese]){
  TIOSetUILanguageOverride(lang);Draw();NSString *status=Shown(@"status");BOOL zh=[lang isEqual:TIOLangChinese];
  printf("status while a part arrives (%s): %s\n",lang.UTF8String,[status stringByReplacingOccurrencesOfString:@"\n" withString:@" / "].UTF8String);
  CHECK([status containsString:zh?@"正在复制…":@"Copying…"]);
  CHECK([status containsString:zh?@"恢复备份，第 1 段，共 9 段":@"Recovery backup, part 1 of 9"]);
  CHECK([status containsString:zh?@"1.5 MB / 58.1 MB（2%）":@"1.5 MB of 58.1 MB (2 %)"]);
 }
 TIOSetUILanguageOverride(was);
 // The part asked for again: the amount goes back to what is kept.
 CHECK(TIOFlashDumpConsumeFile(@{@"eventType":@"fileShareFailed",@"role":@"receiver",@"taskId":task,@"device":@{@"id":@"glasses-1"}}));
 [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];Draw();
 CHECK(Dump.state==TIOFlashDumpAsking&&!Dump.bytesShown&&[Shown(@"status") containsString:TIOText(@"flashDump.region.backup")]&&[Shown(@"status") containsString:@"0.0 MB"]);
 [Dump cancel];[NSNotificationCenter.defaultCenter removeObserver:watch];CHECK([Dump deleteDump]);
 }
 [NSFileManager.defaultManager removeItemAtURL:Box error:nil];printf("flash-dump-page: PASS (%u checks)\n",Checks);
}return 0;}
