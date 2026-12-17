#import "GlassesShellUI.h"
#import "GlassesShell.h"
#import "ExperimentalOTAFlash.h"
#import "ProtocolContext.h"
/* The glasses shell's sender. Its carriers are business 15, which the update gate does not look at, so the stage test is here
 * as well as in the model (GlassesShell.h installing). Nothing else of the shell hands bytes to RayNeo's connection. */
BOOL TIOGlassesShellSend(NSData *carrier){
 if(!NSThread.isMainThread||!TIOGlassesShellIsRequest(carrier))return NO;
 id stage=TIOOTAFlashStatus()[@"stage"];if(![stage isKindOfClass:NSNumber.class]||[stage doubleValue]!=0)return NO;
 return TIOProtocolSendBusiness(TIOFeature_glassesShell,15,carrier);
}
