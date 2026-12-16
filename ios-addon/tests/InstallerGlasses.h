// Glasses that answer the installer reading, for the tests of InstallerCheck.m: the real reader (InstallerMark.m, FlashDump.m) on the
// app's own entry points, with stand-ins for RayNeo's connection, the status question and the app's one reader (FlashDumpUI.m).
// Everything the phone sends is kept in Sent, as the glasses would get it.
#import "InstallerCheck.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDump.h"
#import "ProtocolContext.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#import <CommonCrypto/CommonDigest.h>
static NSString *GPeer=@"fixture-peer";   // the glasses connected now
static BOOL GAway;   // out of range: TIOProtocolDevice() still names them, the link does not
static NSURL *GBox;static uint32_t GCaps;static BOOL GAnswersStatus=YES,(^GInstalling)(void);
static NSUInteger GStatusAsked;static NSMutableArray<NSData *> *GSent,*GQuestions;static unsigned GResult;static uint32_t GSecond=0xffffffff;static NSDictionary *GFile;static TIOInstallerMark *GMark;
static const uint32_t GCanRead=TD_CAP_FLASH_DUMP|1,GCannot=1;
uint32_t TDGlassesCaps(void){return GCaps;}
NSInteger TDGlassesAsk(void){GStatusAsked++;return !GAnswersStatus;}
BOOL TDGlassesAsking(void){return GAnswersStatus;}   // the question is out until a test says otherwise
NSString *TIOProtocolDevice(void){return GPeer;}
id TIOProtocolStatusPlugin(void){return @"connection";}
BOOL TIOProtocolDeliver(id plugin,NSInteger business,NSData *payload){assert([plugin isEqual:@"connection"]&&business==15);[GSent addObject:payload];[GQuestions addObject:payload];return YES;}
TIOInstallerMark *TIOInstallerMarkShared(void){
 if(!GMark){
  GSent=[NSMutableArray new];GQuestions=[NSMutableArray new];GBox=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]].URLByResolvingSymlinksInPath;
  assert([NSFileManager.defaultManager createDirectoryAtURL:[GBox URLByAppendingPathComponent:@"tmp/ShareFileRecevier"] withIntermediateDirectories:YES attributes:nil error:nil]);
  GMark=[[TIOInstallerMark alloc]initWithSandbox:GBox];GMark.changes=^NSUInteger{return TIOOTAFlashLinkChanges();};TIOFlashDump *r=GMark.reader;r.peer=^NSString *{return GAway?nil:GPeer;};r.allowed=^BOOL{return YES;};r.clock=^NSTimeInterval{return TMG4Now();};r.installing=^BOOL{return GInstalling&&GInstalling();};
  r.caps=^uint32_t{return GCaps;};r.firmware=^NSDictionary *{return GCaps?@{@"build":@"tmg26"}:nil;};r.send=^BOOL(NSData *d){return TIOInstallerMarkSend(d);};
 }
 return GMark;
}
TIOInstallerCopy TIOInstallerCopyNow(void){return TIOInstallerMarkShared().inUse;}
static TDDCommand GCommand(NSData *d){uint8_t raw[32];TDDCommand q={0};assert(tdd_uncarrier(d.bytes,d.length,raw,false)&&tdq_decode(raw,32,&q));return q;}
static NSData *GRequest(TDDCommand q){uint8_t raw[32],out[74];tdq_encode(raw,&q);return [NSData dataWithBytes:out length:tdd_carrier(out,raw,false)];}
static NSDictionary *GReply(TDDReply r,NSString *peer){uint8_t raw[32],out[74];tdr_encode(raw,&r);tdd_carrier(out,raw,true);return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":peer,@"payload":[NSData dataWithBytes:out length:74]}};}
static NSArray *GInbox(void){return [NSFileManager.defaultManager contentsOfDirectoryAtPath:[GBox URLByAppendingPathComponent:@"tmp/ShareFileRecevier"].path error:nil]?:@[];}
static NSDictionary *GFileEvent(uint32_t session,uint32_t sequence){
 NSMutableData *b=[NSMutableData dataWithLength:512];memset(b.mutableBytes,0xff,512);memcpy((char *)b.mutableBytes+4,&GSecond,4);
 unsigned char h[16];CC_MD5(b.bytes,512,h);NSMutableString *md5=[NSMutableString new];for(int i=0;i<16;i++)[md5 appendFormat:@"%02X",h[i]];
 NSURL *u=[GBox URLByAppendingPathComponent:[@"tmp/ShareFileRecevier/" stringByAppendingString:md5]];assert([b writeToURL:u atomically:NO]);
 return @{@"eventType":@"fileShareSuccess",@"role":@"receiver",@"taskId":[NSString stringWithFormat:@"74696f64756d7031%08x%08x",session,sequence],@"device":@{@"id":GPeer},@"filePath":u.path,@"fileName":[NSString stringWithFormat:@"tio-dump1.%08x.%08x.7.180000.200.c0.u0.bin",session,sequence],@"chunkData":b};
}
static void GSpin(void){[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];}
// The glasses answer up to `most` requests; the record's file is kept in GFile, not delivered.
static void GAnswer(unsigned most){
 for(;GQuestions.count&&most;most--){
  TDDCommand q=GCommand(GQuestions[0]);[GQuestions removeObjectAtIndex:0];if(q.op==TDD_OP_CANCEL)continue;
  TDDReply r={.session=GResult?0:q.op==TDD_OP_HELLO?9:q.session,.sequence=q.sequence,.op=q.op,.region=q.region,.result=(uint8_t)GResult};
  if(!GResult&&q.op==TDD_OP_HELLO){r.a=TDD_REGIONS;r.b=TDD_SEGMENT_MAX;}else if(!GResult&&q.op==TDD_OP_REGION){r.a=tdd_regions[q.region].bytes;r.b=tdd_regions[q.region].align;r.c=tdd_regions[q.region].flags;}else if(!GResult){r.a=q.offset;r.b=q.length;}
  assert(TIOInstallerCheckConsume(GReply(r,GPeer)));if(!GResult&&q.op==TDD_OP_SEGMENT)GFile=GFileEvent(q.session,q.sequence);
 }
}
static void GDeliver(void){assert(GFile&&TIOInstallerCheckConsumeFile(GFile));GFile=nil;GSpin();}
static void GRead(uint32_t second){   // one whole reading, from a tap on
 GCaps=GCanRead;GResult=0;GSecond=second;TIOInstallerCheckRead();assert(TIOInstallerCheckStand()==TIOInstallerStandReading);GAnswer(99);GDeliver();GAnswer(99);assert(!GMark.reader.running&&!GInbox().count);
}
