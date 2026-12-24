#import "GlassesShotUI.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDumpUI.h"
#import "ProtocolContext.h"
#include "dump_codec.h"
/* The one way of a screenshot's request to the glasses. Its messages are the flash copy's, so this lets through only the two that are the
 * screenshot's own: the request and the end of one. The update gate does not look at business 15, so its stage is tested here as well as in
 * the model, for the end too: the glasses end a screenshot themselves when an update begins. */
BOOL TIOGlassesShotSend(NSData *carrier,NSString *peer){
 uint8_t raw[32];TDDCommand q;
 if(!NSThread.isMainThread||![carrier isKindOfClass:NSData.class]||!tdd_uncarrier(carrier.bytes,carrier.length,raw,false)||!tdq_decode(raw,sizeof raw,&q)||(q.op!=TDD_OP_SHOT&&q.op!=TDD_OP_CANCEL))return NO;
 id stage=TIOOTAFlashStatus()[@"stage"];if(![stage isKindOfClass:NSNumber.class]||[stage doubleValue]!=0)return NO;
 if(TIOFlashDumpRunning()||!peer.length||![TIOProtocolDevice() isEqual:peer])return NO;
 return TIOProtocolSendBusiness(TIOFeature_screenshot,15,carrier);
}
