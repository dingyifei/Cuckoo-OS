#import "InstallerCheck.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDump.h"
#import "ProtocolContext.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
uint32_t TDGlassesCaps(void);NSInteger TDGlassesAsk(void);BOOL TDGlassesAsking(void);   /* TDPhoneBridge.h, which needs UIKit */

static const NSTimeInterval StatusWait=20;   /* the status question ends by itself, after 18 s at the latest (TDPhoneRun.h) */
static BOOL Asking;static NSTimeInterval AskedAt;   /* a tap waits for the glasses' status */
static NSString *Why,*WhyPeer;static BOOL WhyKnown; /* why that tap did not start a reading, a Localization key; for these glasses, and whether their abilities were known */
static NSTimeInterval Now(void){return clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9;}   /* goes on while the phone sleeps */
static TIOFlashDump *Reader(void){return TIOInstallerMarkShared().reader;}
static NSString *Connected(void){return Reader().peer();}   /* nil while the link is down; TIOProtocolDevice() alone stays set */
static void Because(NSString *why){Why=why;WhyPeer=[Connected() copy];WhyKnown=TDGlassesCaps()!=0;}
static NSString *Reason(void){   /* a reason goes when the glasses come, go or say what they can do */
 NSString *peer=Connected();if(Why&&(WhyKnown!=(TDGlassesCaps()!=0)||!(peer==WhyPeer||[peer isEqual:WhyPeer])))Why=nil;
 return Why?:Reader().problem;
}

TIOInstallerStand TIOInstallerCheckStand(void){
 uint32_t caps=TDGlassesCaps();return TIOInstallerStandFor(TIOInstallerCopyNow(),caps!=0,(caps&TD_CAP_FLASH_DUMP)!=0,Asking||Reader().running);
}
NSString *TIOInstallerCheckText(void){
 TIOInstallerStand stand=TIOInstallerCheckStand();NSString *why=Reason();
 NSDictionary *own=@{@"flashDump.problem.noTemperature":@"flashDump.installer.noTemperature",@"flashDump.problem.noAnswer":@"ota.installer.noAnswer",@"flashDump.problem.transfer":@"ota.installer.noAnswer"};   /* the reader's texts that are about the flash copy */
 if((stand==TIOInstallerStandNotRead||stand==TIOInstallerStandNotKnown)&&why)return TIOText(own[why]?:why);
 if((stand==TIOInstallerStandNotRead||stand==TIOInstallerStandNotKnown)&&TIOInstallerMarkShared().lapsed)return TIOText(@"ota.installer.lapsed");
 return TIOText(TIOInstallerStandText(stand));
}
static void Read(void){Why=nil;if(![TIOInstallerMarkShared() read])Because([Reader() refusal]?:Reader().problem);}
void TIOInstallerCheckStop(void){
 if(Asking){Asking=NO;Because(@"flashDump.problem.stopped");}else [Reader() cancel];
}
void TIOInstallerCheckRead(void){
 if(Asking||Reader().running)return;
 if(TDGlassesCaps()){Read();return;}
 Why=nil;if(!Connected().length){Because(@"flashDump.problem.away");return;}
 (void)TDGlassesAsk();Asking=YES;AskedAt=Now();   /* an earlier question still out counts as this one; if none went out, the next look ends the wait */
}
/* The wait is looked at before the answer: a tap from long ago, with the page or the app away since, starts nothing. */
void TIOInstallerCheckLook(void){
 if(!Asking)return;NSTimeInterval waited=Now()-AskedAt;
 if(waited<0||waited>=StatusWait){Asking=NO;Because(@"ota.installer.noAnswer");}
 else if(TDGlassesCaps()){Asking=NO;Read();}
 else if(!TDGlassesAsking()){Asking=NO;Because(@"ota.installer.noAnswer");}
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
NSString *TIOInstallerCheckRefusal(NSString *device){
 if(TIOInstallerCopyNow()!=TIOInstallerCopyA)return TIOInstallerCheckText();
 return [device isEqual:Connected()]?nil:TIOText(@"ota.installer.otherGlasses");   /* the A is of the glasses that are connected now */
}
/* The gate refuses as long as nobody answers it, so a build without this file cannot authorize that install. */
@interface TIOInstallerCheckSource:NSObject @end
@implementation TIOInstallerCheckSource
+ (void)load{TIOOTAFlashSetInstallerCheck(^NSString *(NSString *device){return TIOInstallerCheckRefusal(device);});}
@end
