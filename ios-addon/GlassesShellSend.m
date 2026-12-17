#import "GlassesShellUI.h"
#import "GlassesShell.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDumpUI.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#include "diagnostics.h"
/* The glasses shell's sender, the one place every shell request passes, CLOSE included. Its carriers are business 15, which the
 * update gate does not look at, so the gate's stage is tested here as well as in the model (GlassesShell.m hold), and so are the
 * flash copy (or installer mark reading) and the backup refresh: while any of them runs, nothing of the shell goes out. A CLOSE
 * held back here is harmless: the glasses end the session after its lease. Nothing else of the shell hands bytes to RayNeo's
 * connection. */
BOOL TIOGlassesShellSend(NSData *carrier){
 if(!NSThread.isMainThread||!TIOGlassesShellIsRequest(carrier))return NO;
 id stage=TIOOTAFlashStatus()[@"stage"];if(![stage isKindOfClass:NSNumber.class]||[stage doubleValue]!=0)return NO;
 if(TIOFlashDumpRunning())return NO;
 int refresh=TDGlassesBackupRefresh();if(refresh==TD_RF_RUNNING||refresh==TD_RF_STALLED)return NO;
 return TIOProtocolSendBusiness(TIOFeature_glassesShell,15,carrier);
}
