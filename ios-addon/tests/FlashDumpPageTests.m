// The Flash copy page (FlashDumpUI.m) and the Sensor log page (SyslogPullUI.m) with the real UIKit (Mac Catalyst) and the real
// FlashDump.m, driven through the table's data source and delegate. The glasses are the variables below. What it pins:
// - the table's rows, taps and footers come from what was drawn: the glasses' answer between drawing and the tap never makes the
//   page index rows that are gone, and a tap whose row no longer applies does nothing but draw the page again;
// - "Out of date" stays while the glasses are away, the wire log records, their answer is old or the app was started again, until
//   the same glasses report the copy's firmware or the copy is deleted;
// - "Delete copy and start again" deletes nothing while no new copy could start, and a refused start leaves no line in Status;
// - the Sensor log page refuses while a copy runs, and the channel hook takes the copy's file events before the Sensor log sees them.
#import <UIKit/UIKit.h>
#import "FlashDump.h"
#import "FlashDumpUI.h"
#import "SyslogPullUI.h"
#import "ProtocolContext.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#import <CommonCrypto/CommonDigest.h>
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- What the pages link to
NSNotificationName const TIOProtocolLinkDidChangeNotification=@"link";
NSString *const TDGlassesStatusDidChangeNotification=@"status";
static NSString *Asked;static void (^Yes)(void);   // the last question
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){(void)from;(void)message;(void)action;(void)destructive;Asked=title;Yes=[confirmed copy];}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}
NSString *TIOProtocolDevice(void){return @"glasses-1";}
TIOProtocolLink TIOProtocolLinkState(void){return (TIOProtocolLink)0;}
BOOL TIOProtocolSendBusiness(NSInteger business,NSData *payload){(void)business;(void)payload;return NO;}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
uint32_t TDGlassesCaps(void){return TD_CAPS_SENT;}
NSString *TDGlassesBuild(void){return nil;}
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
TIOFlashDump *TIOFlashCopyFixture(NSString *name){   // FlashDumpUI.m's preview seam: an app start with what is on disk
 (void)name;Dump=[[TIOFlashDump alloc]initWithDirectory:[Box URLByAppendingPathComponent:@"FlashDump"] sandbox:Box];
 Dump.peer=^{return Peer;};Dump.allowed=^BOOL{return YES;};Dump.recording=^BOOL{return Recording;};Dump.installing=^BOOL{return Installing;};Dump.caps=^uint32_t{return Caps;};
 Dump.firmware=^NSDictionary *{return Build?@{@"build":Build}:nil;};Dump.room=^NSNumber *{return @(64ull<<30);};Dump.send=^BOOL(NSData *d){(void)d;return YES;};return Dump;
}
static void Known(NSString *build){Build=build;Caps=build?TD_CAPS_SENT:0;}

// ---- The page as the table sees it
static UITableViewController *Page;
static UITableViewController *Open(void){Page=(UITableViewController *)TIOFlashDumpPreviewController(@"");[Page loadViewIfNeeded];[Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];return Page;}
static void Draw(void){((void(*)(id,SEL))[Page methodForSelector:NSSelectorFromString(@"refresh")])(Page,NSSelectorFromString(@"refresh"));}
static NSIndexPath *Find(NSString *row){   // where the drawn table shows it
 for(NSInteger s=0;s<3;s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++){NSIndexPath *p=[NSIndexPath indexPathForRow:r inSection:s];if([[Page tableView:Page.tableView cellForRowAtIndexPath:p].accessibilityIdentifier isEqual:[@"flash-dump-" stringByAppendingString:row]])return p;}
 return nil;
}
static void Words(UIView *v,NSMutableArray *to){if([v isKindOfClass:UILabel.class]&&((UILabel *)v).text.length)[to addObject:((UILabel *)v).text];for(UIView *w in v.subviews)Words(w,to);}
static NSString *Shown(NSString *row){NSMutableArray *all=[NSMutableArray new];Words([Page tableView:Page.tableView cellForRowAtIndexPath:Find(row)],all);return [all componentsJoinedByString:@"|"];}
static BOOL Tap(NSIndexPath *p){Asked=nil;Yes=nil;@try{[Page tableView:Page.tableView didSelectRowAtIndexPath:p];return YES;}@catch(NSException *e){fprintf(stderr,"the tap raised %s: %s\n",e.name.UTF8String,e.reason.UTF8String);return NO;}}
static BOOL OutOfDate(void){return Find(@"again")&&!Find(@"share")&&!Find(@"delete")&&!Find(@"backup")&&!Find(@"personal");}

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2);Box=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];[NSFileManager.defaultManager createDirectoryAtURL:Box withIntermediateDirectories:YES attributes:nil error:nil];
 NSString *only=NSProcessInfo.processInfo.environment[@"ONLY"];   // one part alone, for a run on older code
 // 1. The glasses answer between drawing and the tap: every row of the old table can be tapped, and none does anything.
 if(!only||[only isEqual:@"tap"]){
 for(NSString *row in @[@"delete",@"share",@"personal",@"run",@"backup",@"status"]){
  Copy(NO);Known(nil);Open();NSIndexPath *p=Find(row);CHECK(p);Known(Newer);
  for(NSInteger s=0;s<3;s++){NSInteger n=[Page tableView:Page.tableView numberOfRowsInSection:s];BOOL whole=YES;@try{(void)[Page tableView:Page.tableView titleForFooterInSection:s];for(NSInteger r=0;r<n;r++)(void)[Page tableView:Page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:s]];}@catch(NSException *e){whole=NO;}CHECK(whole);}
  CHECK(Tap(p));if([row isEqual:@"status"])Draw();   // this row is in both tables and does nothing
  CHECK(!Asked&&!Page.presentedViewController&&OutOfDate()&&Dump.started);
 }
 // The other way: a table that says Out of date, and the copy's own firmware is back. Nothing is asked, nothing deleted.
 Copy(NO);Known(Newer);Open();NSIndexPath *again=Find(@"again");CHECK(again&&OutOfDate());Known(Copied);CHECK(Tap(again)&&!Asked&&Dump.started&&Find(@"delete")&&!Find(@"again"));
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
 NSString *hook=[NSString stringWithContentsOfFile:[@(argv[1]) stringByAppendingPathComponent:@"GlassesChannelHook.m"] encoding:NSUTF8StringEncoding error:nil];NSRange own=[hook rangeOfString:@"if(TIOFlashDumpConsumeFile(copy))"],log=[hook rangeOfString:@"if(TIOSyslogCapturing())"];
 CHECK(own.length&&log.length&&own.location<log.location);
 Copy(NO);Known(Copied);Open();UITableViewController *page=(UITableViewController *)TIOSyslogPullController();[page loadViewIfNeeded];NSIndexPath *ask=[NSIndexPath indexPathForRow:1 inSection:0];Asked=nil;
 CHECK([Dump startWithPersonal:NO]);[page tableView:page.tableView didSelectRowAtIndexPath:ask];CHECK(!Asked);CHECK([[page tableView:page.tableView cellForRowAtIndexPath:ask].detailTextLabel.text isEqual:TIOText(@"common.ui.sensorLog.copying")]);
 [Dump cancel];[page tableView:page.tableView didSelectRowAtIndexPath:ask];CHECK(Asked);
 CHECK([Dump startWithPersonal:NO]);Yes();CHECK([[page tableView:page.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].detailTextLabel.text isEqual:TIOText(@"common.ui.sensorLog.copying")]);[Dump cancel];   // a copy that started while the question was open
 }
 [NSFileManager.defaultManager removeItemAtURL:Box error:nil];printf("flash-dump-page: PASS (%u checks)\n",Checks);
}return 0;}
