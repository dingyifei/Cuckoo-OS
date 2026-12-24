// The Recordings page (RecordingExportsUI.m) with the real UIKit (Mac Catalyst): what becomes of the copy that a share makes. It goes once it was
// shared or the sheet was closed; one cancelled way of sharing and Copy keep it, and opening the page clears what is older than a day. The
// Lifelog copies, which go through the same sheet, stay.
#import <UIKit/UIKit.h>
#import "AlwaysOnAudio.h"
#import "RecordingExports.h"
#import "RecordingsUI.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#include <stdio.h>
#include <stdlib.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#__VA_ARGS__);abort();} } while(0)
void TIONotice(UIViewController *from,NSString *title,NSString *message){CHECK(!"no notice");}
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){}
void TIOChoose(UIViewController *from,NSString *title,NSString *message,NSArray<NSString *> *options,NSInteger selected,NSIndexSet *destructive,void(^chosen)(NSInteger)){}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){}
void TIOStyleResearchTable(UITableViewController *c){}
UIViewController *TIORecordingCleanupController(NSString *text){return [UIViewController new];} void TIOLifelogTextRun(UIViewController *from,BOOL cleanup){} NSArray<NSString *> *TIORecordingTextChunks(NSString *text){return nil;}
NSDictionary *TIOAOStatus(void){return nil;} BOOL TIOAOSetAudioSaving(BOOL on){return NO;} NSArray<NSDictionary *> *TIOAOAudioFiles(NSURL *home){return @[];} NSURL *TIOAOAudioCopy(NSURL *home,NSURL *source,NSError **error){return nil;}
@interface UITableViewController(Share)
- (void)share:(NSURL *)file;
@end
static UIActivityViewController *Sheet;   // instead of being presented
@interface UIViewController(Caught)
@end
@implementation UIViewController(Caught)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"
- (void)presentViewController:(UIViewController *)c animated:(BOOL)a completion:(void(^)(void))done{CHECK([c isKindOfClass:UIActivityViewController.class]);Sheet=(id)c;}
#pragma clang diagnostic pop
@end
static BOOL There(NSURL *u){return [NSFileManager.defaultManager fileExistsAtPath:u.path];}
static NSURL *Copy(NSURL *home){NSURL *u=TIOMarkdownShareFile(home,@"t",@"text",nil);CHECK(u&&There(u));return u;}
static NSURL *Folder(NSURL *u){return u.URLByDeletingLastPathComponent;}
int main(void){@autoreleasepool{
 NSFileManager *fm=NSFileManager.defaultManager;NSURL *home=[NSURL fileURLWithPath:NSHomeDirectory()];
 NSURL *old=Copy(home),*fresh=Copy(home),*lifelog=[home URLByAppendingPathComponent:@"Documents/TurboIOAlwaysOnExports/0F0F0F0F-0F0F-4F0F-8F0F-0F0F0F0F0F0F/a.opus"];
 CHECK([fm createDirectoryAtURL:Folder(lifelog) withIntermediateDirectories:YES attributes:nil error:nil]&&[@"x" writeToURL:lifelog atomically:NO encoding:NSUTF8StringEncoding error:nil]);
 for(NSURL *u in @[old,lifelog])CHECK([fm setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSinceNow:-90000]} ofItemAtPath:Folder(u).path error:nil]);
 // Opening the page.
 UITableViewController *page=(id)TIORecordingsController();[page loadViewIfNeeded];
 for(NSDate *start=NSDate.date;There(Folder(old));){CHECK(-start.timeIntervalSinceNow<20);[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];}
 CHECK(There(fresh)&&There(lifelog));
 // The sheet's end: {way, completed} and whether the copy stays.
 for(NSArray *end in @[@[NSNull.null,@NO,@NO],@[UIActivityTypeAirDrop,@YES,@NO],@[UIActivityTypeMail,@NO,@YES],@[UIActivityTypeCopyToPasteboard,@YES,@YES]]){
  NSURL *u=Copy(home);Sheet=nil;[page share:u];CHECK(Sheet&&Sheet.completionWithItemsHandler&&There(u));
  Sheet.completionWithItemsHandler(end[0]==NSNull.null?nil:end[0],[end[1] boolValue],nil,nil);CHECK(There(Folder(u))==[end[2] boolValue]&&There(fresh));
 }
 [page share:lifelog];if(Sheet.completionWithItemsHandler)Sheet.completionWithItemsHandler(UIActivityTypeAirDrop,YES,nil,nil);CHECK(There(lifelog));
 puts("PASS recordings share: a shared copy goes, a cancelled way and Copy keep it, day-old ones go when the page opens, Lifelog copies stay");
}return 0;}
