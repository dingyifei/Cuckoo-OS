#import "HeadingProbeUI.h"
#import "HeadingProbe.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDumpUI.h"
#import "ProtocolContext.h"
#if TIO_MAPKIT_ENABLED
#import "NavigationService.h"
#endif
NSString *TIOHeadingProbeHold(void){
 id stage=TIOOTAFlashStatus()[@"stage"];if(![stage isKindOfClass:NSNumber.class]||[stage doubleValue]!=0)return @"headingProbe.problem.installing";
 if(TIOFlashDumpRunning())return @"headingProbe.problem.copying";
#if TIO_MAPKIT_ENABLED
 TIONavigationService *trip=TIONavigationService.existing;if(trip.navigating||trip.nearby)return @"headingProbe.problem.trip";
#endif
 return nil;
}
/* The START is held back here as well as in the model. A STOP is not: it ends what the glasses still do for the test. */
BOOL TIOHeadingProbeSend(NSData *command,NSString *peer){
 THDCommand c;if(!NSThread.isMainThread||![command isKindOfClass:NSData.class]||!thd_command_decode(command.bytes,command.length,&c))return NO;
 if(!peer.length||![TIOProtocolDevice() isEqual:peer]||(c.type==THD_START&&TIOHeadingProbeHold()))return NO;
 return TIOProtocolSendBusiness(TIOFeature_headingProbe,THD_BUSINESS,command);
}
