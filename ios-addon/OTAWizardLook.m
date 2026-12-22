#import "OTAWizardLook.h"
#import "OTAWizardModel.h"
#import "FirmwareNames.h"
#import "GlassesKnown.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#import "TDPhoneRun.h"
#import "TIOLanguage.h"

static NSDictionary *Look;
static NSMutableSet<NSString *> *Answered;   /* pairs that have answered in this run or were known: "although these glasses answered before" */
static void Event(NSString *pair,NSDictionary *event){NSMutableDictionary *e=[event mutableCopy];e[@"device"]=pair?:@"";Look=TIOOTAWizardLookNext(Look,e);}
/* The pair the flash gate would take: it told its version last. */
static NSString *Pair(void){return TIOGlassesKnown.shared.lastVersionPair;}
static void Ended(NSString *pair,TDStatusEnding ending,BOOL tapped){
 if(ending==TDStatusAnswered||[TIOGlassesKnown.shared known:pair])[Answered addObject:pair];
 NSNumber *tap=@(tapped);
 if(ending==TDStatusAnswered){
  if([TDGlassesSession(NULL).status[@"state"]isEqual:@"blocked"])Event(pair,@{@"kind":@"blocked",@"tapped":tap});
  else{NSMutableDictionary *e=[@{@"kind":@"answer",@"tapped":tap} mutableCopy];e[@"look"]=TDGlassesBackupLook();Event(pair,e);}
 }else if(ending==TDStatusSilent)Event(pair,@{@"kind":@"silent"});
 else if(ending==TDStatusNotDelivered)Event(pair,@{@"kind":@"notDelivered"});
 /* Stuck and interrupted: what holds the wizard then is the file (Hold), and an old answer ends in Current. */
}
/* An answer counts only while it is the glasses' last word on this connection, with the app in front. "Blocked" names no backup, so it
 * has nothing that could get old. */
static void Current(void){
 NSString *now=TIOProtocolConnectedDevice();   /* RayNeo went on to others: their look starts, and a choice made for the first ones is over */
 if(now&&Look[@"device"]&&![now isEqual:Look[@"device"]])Event(now,@{@"kind":@"stale"});
 BOOL answer=[@[@"verified",@"previous",@"incomplete",@"unknown",@"running",@"stalled"] containsObject:Look[@"row"]?:@""];
 if(answer&&!TDGlassesSession(NULL).pending&&!TDGlassesBackupLook())Event(Look[@"device"],@{@"kind":@"stale"});
}
static NSString *Hold(void){
 if(TIOGlassesBusyAtClosing())return @"busy";
 TDRuntimeSession *s=TDGlassesSession(NULL);if(s.fileOverdue)return @"stuck";
 if(s.pending||s.fileBusy)return s.tapped?@"asking":@"askingSelf";
 NSString *pair=Pair(),*now=TIOProtocolConnectedDevice();return pair&&now&&![pair isEqual:now]?@"otherGlasses":nil;   /* a question would go to one pair, the install to the other */
}
/* The pair and the row the page shows. */
static NSDictionary *Seen(void){NSString *pair=Pair()?:TIOProtocolConnectedDevice();return pair?@{@"device":pair,@"row":TIOOTAWizardLookRow(Look,pair)}:nil;}
NSDictionary *TIOOTALookInputs(void){
 if(!TIOHostAsksFirst())return @{@"lookNeeded":@NO};
 NSString *hold=Hold(),*pair=Pair()?:TIOProtocolConnectedDevice();Current();   /* Hold looks at the session first, which may end a question */
 NSMutableDictionary *in=[@{@"lookNeeded":@YES,@"startRefused":@(TIOGlassesKnown.shared.startRefused),@"look":Look?:@{},@"lookKnown":@(pair&&([Answered containsObject:pair]||[TIOGlassesKnown.shared known:pair]))} mutableCopy];
 in[@"lookDevice"]=pair;in[@"lookHold"]=hold;in[@"lookSeen"]=Seen();
 in[@"lookOverdue"]=@(TDGlassesBackupLook()&&[TDGlassesSession(NULL).status[@"backup"][@"overdue"] boolValue]);   /* only an answer that counts now */
 return in;
}
NSString *TIOOTALookCheck(void){return TDAskedText(TDGlassesAsk());}
void TIOOTALookGoOn(NSDictionary *seen){
 NSString *hold=Hold();Current();
 if(hold||!Pair()||!seen||![seen isEqual:Seen()])return;
 Event(Pair(),@{@"kind":@"goOn"});
}
void TIOOTALookStuckShown(void){TDRuntimeSession *s=TDGlassesSession(NULL);if(s.fileOverdue)[TIOGlassesKnown.shared forget:s.peer];}
static NSString *Refusal(void){
 NSString *hold=Hold(),*pair=Pair();Current();
 if(hold)return [TIOOTAWizardLookHold(hold)[@"text"] firstObject];
 if(!pair||![pair isEqual:TIOProtocolConnectedDevice()])return /*i18n:id*/@"ota.installer.otherGlasses";
 return TIOOTAWizardLookSettled(Look,pair)?nil:/*i18n:id*/@"ota.look.changed";
}
BOOL TIOOTALookAuthorize(BOOL(^authorize)(NSError **),NSError **error){
 NSCAssert(NSThread.isMainThread,@"main only");
 NSString *no=TIOHostAsksFirst()?Refusal():nil;
 if(no){if(error)*error=[NSError errorWithDomain:@"TIOOTAWizardLook" code:1 userInfo:@{NSLocalizedDescriptionKey:TIOText(no)}];return NO;}
 if(!authorize(error))return NO;
 [TIOGlassesKnown.shared forgetAll];return YES;
}
NSString *TIOOTALookFirmware(void){
 TDRuntimeSession *s=TDGlassesSession(NULL);NSString *build=s.currentBuild;
 return !build&&[s.status[@"backup"][@"asking"]boolValue]?TIOText(@"tmg4.runtime.state.querying"):TIOFirmwareShown(build);
}
@interface TIOOTALookSource:NSObject @end
@implementation TIOOTALookSource
+ (void)load{@autoreleasepool{Answered=[NSMutableSet new];TDGlassesSetEnded(^(NSString *pair,TDStatusEnding ending,BOOL tapped){Ended(pair,ending,tapped);});}}
@end
