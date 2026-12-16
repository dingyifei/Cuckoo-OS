#import "InstallerCheck.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDump.h"
#import "ProtocolContext.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
uint32_t TDGlassesCaps(void);BOOL TDGlassesAskStatus(void);   /* TDPhoneBridge.h, which needs UIKit */

static const NSTimeInterval StatusWait=6;   /* the status question gives up after 3 s (TDPhoneRun.m) */
static BOOL Asking;static NSTimeInterval AskedAt;   /* a tap waits for the glasses' status */
static NSString *Why;                               /* why that tap did not start a reading: a Localization key */
static NSTimeInterval Now(void){return NSProcessInfo.processInfo.systemUptime;}
static TIOFlashDump *Reader(void){return TIOInstallerMarkShared().reader;}

TIOInstallerStand TIOInstallerCheckStand(void){
 uint32_t caps=TDGlassesCaps();return TIOInstallerStandFor(TIOInstallerCopyNow(),caps!=0,(caps&TD_CAP_FLASH_DUMP)!=0,Asking||Reader().running);
}
NSString *TIOInstallerCheckText(void){
 TIOInstallerStand stand=TIOInstallerCheckStand();NSString *why=Why?:Reader().problem;
 if((stand==TIOInstallerStandNotRead||stand==TIOInstallerStandNotKnown)&&why)return TIOText([why isEqual:@"flashDump.problem.noTemperature"]?@"flashDump.installer.noTemperature":why);
 return TIOText(TIOInstallerStandText(stand));
}
static void Read(void){Why=nil;if(![TIOInstallerMarkShared() read])Why=[Reader() refusal]?:Reader().problem;}
void TIOInstallerCheckTap(void){
 if(Asking){Asking=NO;Why=@"flashDump.problem.stopped";return;}
 if(Reader().running){[Reader() cancel];return;}
 if(TDGlassesCaps()){Read();return;}
 Why=nil;if(!TDGlassesAskStatus()){Why=TIOProtocolDevice().length?@"flashDump.problem.noAnswer":@"flashDump.problem.away";return;}
 Asking=YES;AskedAt=Now();
}
/* The wait is looked at before the answer: a tap from long ago, with the page or the app away since, starts nothing. */
void TIOInstallerCheckLook(void){
 if(!Asking)return;NSTimeInterval waited=Now()-AskedAt;
 if(waited<0||waited>=StatusWait){Asking=NO;Why=@"flashDump.problem.noAnswer";}
 else if(TDGlassesCaps()){Asking=NO;Read();}
}
BOOL TIOInstallerMarkSend(NSData *carrier){
 if(!NSThread.isMainThread||!Reader().running||!TIOInstallerMarkRequest(carrier))return NO;
 return TIOProtocolDeliver(TIOProtocolStatusPlugin(),15,carrier);
}
BOOL TIOInstallerCheckConsume(NSDictionary *event){return TIOFlashDumpIsReply(event)&&[Reader() expects:event]&&[Reader() consume:event];}
BOOL TIOInstallerCheckConsumeFile(NSDictionary *event){
 if(!TIOFlashDumpOwnsFile(event))return NO;
 NSMutableDictionary *e=[event mutableCopy];[e removeObjectForKey:@"chunkData"];   /* the bytes come from the finished file */
 dispatch_async(dispatch_get_main_queue(),^{if([Reader() expects:e])[Reader() fileEvent:e];});return YES;
}
/* The gate refuses as long as nobody answers it, so a build without this file cannot authorize that install. */
@interface TIOInstallerCheckSource:NSObject @end
@implementation TIOInstallerCheckSource
+ (void)load{TIOOTAFlashSetInstallerCheck(^NSString *{return TIOInstallerCopyNow()==TIOInstallerCopyA?nil:TIOInstallerCheckText();});}
@end
