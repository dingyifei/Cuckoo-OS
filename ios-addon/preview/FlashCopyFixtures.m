// Canned flash copies for the preview's flashcopy- screens (preview/Main.m). FlashDump.m itself runs; only the glasses, their
// files and the manifest of an earlier run are made up. Every part holds zeros, but the installer record. Foundation only.
#import "../FlashDump.h"
#import "../InstallerMark.h"
#include "../diagnostics.h"
#import <CommonCrypto/CommonDigest.h>

static NSString *Hex(const unsigned char *p,unsigned n){NSMutableString *s=[NSMutableString new];for(unsigned i=0;i<n;i++)[s appendFormat:@"%02x",p[i]];return s;}
static NSString *SHA256(NSData *d){unsigned char h[CC_SHA256_DIGEST_LENGTH];CC_SHA256(d.bytes,(CC_LONG)d.length,h);return Hex(h,sizeof h);}
static NSString *MD5(NSData *d){unsigned char h[CC_MD5_DIGEST_LENGTH];CC_MD5(d.bytes,(CC_LONG)d.length,h);return Hex(h,sizeof h);}
static NSString *const Peer=@"preview-glasses",*const Salt=@"preview";
static const double Seconds=21.4;   // for one 2 MiB part
static NSURL *Box(void){return [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"FlashCopyPreview"].URLByStandardizingPath;}
static NSString *Build(NSString *digits){return [@"" stringByPaddingToLength:64 withString:digits startingAtIndex:0];}

static void Glasses(TIOFlashDump *dump,NSString *name);

/* new: nothing copied yet. older: the same on TMG25's capabilities. first: stopped after the first 2 MiB, with the time for the
 * rest. refused: a copy that cannot go on while the wire log records. outdated: the glasses run other firmware than the copy.
 * running: a run that goes on, with the backup read and the next part open. finished: everything but personal data.
 * installing: the flash was started and the app not closed since, so the capabilities are unknown. other: a finished copy, the
 * glasses run other firmware now. temperature: the glasses answered the start with result 18. installer-a, installer-b: nothing
 * copied, and the installer mark read, with that answer. noanswer: the glasses do not answer the start. transfer: they answer, but
 * the part read for the comparison never arrives. Both go on from the copy of first. */
TIOFlashDump *TIOFlashCopyFixture(NSString *name){
 NSFileManager *fm=NSFileManager.defaultManager;NSURL *box=Box();
 [fm removeItemAtURL:box error:nil];NSURL *home=[box URLByAppendingPathComponent:@"FlashDump"],*inbox=[box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];
 [fm createDirectoryAtURL:home withIntermediateDirectories:YES attributes:nil error:nil];[fm createDirectoryAtURL:inbox withIntermediateDirectories:YES attributes:nil error:nil];
 NSString *build=Build(@"26");
 NSDictionary<NSString *,NSNumber *> *kept=@{@"first":@2,@"noanswer":@2,@"transfer":@2,@"running":@9,@"refused":@14,@"outdated":@14,@"finished":@(NSUIntegerMax),@"other":@(NSUIntegerMax)};
 if(kept[name]){
  NSArray<TIOFlashDumpPart *> *plan=TIOFlashDumpPlan(NO);NSString *zeros=SHA256([NSMutableData dataWithLength:TDD_SEGMENT_MAX]);NSMutableDictionary *rows=[NSMutableDictionary new];
  for(TIOFlashDumpPart *p in [plan subarrayWithRange:NSMakeRange(0,MIN(plan.count,kept[name].unsignedIntegerValue))])
   rows[[NSString stringWithFormat:@"%u.%x",p.region,p.offset]]=@{@"state":@"ok",@"region":@(p.region),@"offset":@(p.offset),@"length":@(p.length),@"corrected":@0,@"lost":@0,@"lostPages":@[],@"tries":@1,@"build":build,@"seconds":@(Seconds),@"at":@0,@"md5":@"",@"sha256":zeros};
  NSDictionary *m=@{@"format":@"tio-flash-dump-1",@"salt":Salt,@"peer":[SHA256([[Salt stringByAppendingString:Peer] dataUsingEncoding:NSUTF8StringEncoding]) substringToIndex:16],@"personal":@NO,@"drops":@0,@"runs":@1,@"startedAt":@0,
   @"build":build,@"segments":rows,@"measured":@{@"bytes":@(TDD_SEGMENT_MAX),@"seconds":@(Seconds)}};
  [[NSJSONSerialization dataWithJSONObject:m options:0 error:nil] writeToURL:[home URLByAppendingPathComponent:@"manifest.json"] atomically:YES];
 }
 TIOFlashDump *dump=[[TIOFlashDump alloc]initWithDirectory:home sandbox:box];
 Glasses(dump,name);dump.recording=^BOOL{return [name isEqual:@"refused"];};
 if([@[@"running",@"temperature",@"noanswer",@"transfer"] containsObject:name])[dump startWithPersonal:NO];
 return dump;
}
static void Glasses(TIOFlashDump *dump,NSString *name){
 __weak TIOFlashDump *weak=dump;NSURL *inbox=[Box() URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];
 __block NSTimeInterval now=1000;dump.clock=^{return now;};dump.room=^NSNumber *{return @(64ull<<30);};
 dump.peer=^{return Peer;};dump.allowed=^BOOL{return YES;};dump.installing=^BOOL{return [name isEqual:@"installing"];};
 dump.caps=^uint32_t{return [name isEqual:@"installing"]?0:[name isEqual:@"older"]?TD_CAPS_TMG24:TD_CAPS_SENT;};
 dump.firmware=^NSDictionary *{return @{@"build":Build([name isEqual:@"outdated"]||[name isEqual:@"other"]?@"25":@"26")};};
 // The glasses: each answer and file comes in a later turn of the main queue, as from a link. They send two parts whole (the
 // comparison's and one more) and leave the next one open.
 __block unsigned files=0;
 dump.send=^BOOL(NSData *carrier){
  if([name isEqual:@"noanswer"])return YES;
  uint8_t raw[32];TDDCommand q;if(!tdd_uncarrier(carrier.bytes,carrier.length,raw,false)||!tdq_decode(raw,sizeof raw,&q))return NO;
  TDDReply r={.session=q.session,.sequence=q.sequence,.op=q.op,.region=q.region};
  if(q.op==TDD_OP_HELLO){if([name isEqual:@"temperature"])r.result=TDD_R_NO_TEMP;else{r.session=1;r.a=TDD_REGIONS;r.b=TDD_SEGMENT_MAX;}}
  else if(q.op==TDD_OP_REGION){r.a=tdd_regions[q.region].bytes;r.b=tdd_regions[q.region].align;r.c=tdd_regions[q.region].flags;}
  else if(q.op==TDD_OP_SEGMENT){r.a=q.offset;r.b=q.length;}
  else return YES;
  uint8_t out[74];tdr_encode(raw,&r);size_t n=tdd_carrier(out,raw,true);NSData *answer=[NSData dataWithBytes:out length:n];
  dispatch_async(dispatch_get_main_queue(),^{[weak consume:@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":answer}}];});
  if(q.op!=TDD_OP_SEGMENT||files==2||[name isEqual:@"transfer"])return YES;
  files++;NSMutableData *part=[NSMutableData dataWithLength:q.length];if(q.region==TDD_REGION_NOR){memset(part.mutableBytes,0xff,part.length);if([name isEqual:@"installer-b"])memset((char *)part.mutableBytes+4,0x5a,4);}   // the record: ffffffff, then the copy in use
  NSURL *file=[inbox URLByAppendingPathComponent:MD5(part)];[part writeToURL:file atomically:NO];
  NSDictionary *event=@{@"eventType":@"fileShareSuccess",@"role":@"receiver",@"taskId":[NSString stringWithFormat:@"74696f64756d7031%08x%08x",q.session,q.sequence],@"device":@{@"id":Peer},@"filePath":file.path,
   @"fileName":[NSString stringWithFormat:@"tio-dump1.%08x.%08x.%u.%x.%x.c0.u0.bin",q.session,q.sequence,q.region,q.offset,q.length]};
  dispatch_async(dispatch_get_main_queue(),^{now+=Seconds;[weak fileEvent:event];});
  return YES;
 };
 // The waits of these two, in steps longer than any limit of the engine, until it stops with its message.
 if([name isEqual:@"noanswer"]||[name isEqual:@"transfer"])[NSTimer scheduledTimerWithTimeInterval:.05 repeats:YES block:^(NSTimer *t){
  if(!weak.running){[t invalidate];return;}
  if([name isEqual:@"noanswer"]||weak.state==TIOFlashDumpReceiving){now+=100;[weak tick];}
 }];
}
// The mark of the same glasses. It comes after TIOFlashCopyFixture, which makes the folder.
TIOInstallerMark *TIOInstallerMarkFixture(NSString *name){
 TIOInstallerMark *mark=[[TIOInstallerMark alloc]initWithSandbox:Box()];Glasses(mark.reader,name);
 if([name hasPrefix:@"installer-"])[mark read];
 return mark;
}
