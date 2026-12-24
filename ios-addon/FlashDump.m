#import "FlashDump.h"
#import "GlassesLogContract.h"
#include "diagnostics.h"
#include <fcntl.h>
#include <unistd.h>
#import <CommonCrypto/CommonDigest.h>

static const NSTimeInterval ReplySeconds=10,BusyAgain=5,BusySeconds=60,QuietSeconds=90;   /* Quiet: no file event; the glasses end a segment themselves after 30 s */
static const unsigned TriesMax=3,DropsMax=2;
static const uint64_t SpareBytes=64ull<<20,ReserveBytes=16ull<<20;   /* free besides the copy: to start a run, and before each part */
/* Regions in the order they are read (see the header). The whole chip once more without the remap lookup (region 9) is in
   the glasses' table but not in this plan. */
static const uint8_t Order[]={TDD_REGION_INVENTORY,TDD_REGION_OTA,TDD_REGION_NAND_MAP,TDD_REGION_FONT,TDD_REGION_RESOURCE_A,TDD_REGION_RESOURCE_B,
                              TDD_REGION_NOR,TDD_REGION_DATA,TDD_REGION_SPARE};

@implementation TIOFlashDumpPart
- (instancetype)initWithRegion:(unsigned)region offset:(uint32_t)offset length:(uint32_t)length{if((self=[super init])){_region=region;_offset=offset;_length=length;}return self;}
- (NSString *)key{return [NSString stringWithFormat:@"%u.%x",self.region,self.offset];}
@end
NSArray<TIOFlashDumpPart *> *TIOFlashDumpPlan(BOOL personal){
 NSMutableArray *plan=[NSMutableArray new];
 for(unsigned i=0;i<sizeof Order;i++){
  const TDDRegion *r=&tdd_regions[Order[i]];if(r->flags&TDD_RF_PRIVATE&&!personal)continue;
  for(uint32_t at=0;at<r->bytes;at+=TDD_SEGMENT_MAX)[plan addObject:[[TIOFlashDumpPart alloc]initWithRegion:Order[i] offset:at length:MIN(TDD_SEGMENT_MAX,r->bytes-at)]];
 }
 return plan;
}
BOOL TIOFlashDumpOwnsFile(NSDictionary *event){
 if(![event isKindOfClass:NSDictionary.class])return NO;NSString *type=event[@"eventType"],*task=event[@"taskId"];
 if(![type isKindOfClass:NSString.class]||![type hasPrefix:@"fileShare"]||![task isKindOfClass:NSString.class]||![event[@"role"] isEqual:@"receiver"])return NO;
 return [[task stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString hasPrefix:@"74696f64756d7031"];   /* dump_proto.h TDP_UUID_PREFIX */
}
NSDictionary *TIOFlashDumpName(NSString *name){
 if(![name isKindOfClass:NSString.class]||name.length>200)return nil;static NSRegularExpression *rx;static dispatch_once_t once;
 dispatch_once(&once,^{rx=[NSRegularExpression regularExpressionWithPattern:@"\\Atio-dump1\\.([0-9a-f]{8})\\.([0-9a-f]{8})\\.([0-9]{1,2})\\.([0-9a-f]{1,8})\\.([0-9a-f]{1,8})\\.c([0-9a-f]{1,8})\\.u([0-9a-f]{1,8})(?:\\.p([0-9a-f,]{1,80}))?\\.bin\\z" options:0 error:nil];});
 NSTextCheckingResult *m=[rx firstMatchInString:name options:0 range:NSMakeRange(0,name.length)];if(!m)return nil;
 NSMutableDictionary *d=[NSMutableDictionary new];NSArray *keys=@[@"session",@"sequence",@"region",@"offset",@"length",@"corrected",@"lost"];
 for(NSUInteger i=0;i<keys.count;i++)d[keys[i]]=@(strtoul([name substringWithRange:[m rangeAtIndex:i+1]].UTF8String,NULL,i==2?10:16));
 NSMutableArray *pages=[NSMutableArray new];
 if([m rangeAtIndex:8].location!=NSNotFound)for(NSString *p in [[name substringWithRange:[m rangeAtIndex:8]] componentsSeparatedByString:@","])[pages addObject:@(strtoul(p.UTF8String,NULL,16))];
 d[@"pages"]=pages;return d;
}
static BOOL Reply(NSDictionary *event,TDDReply *r){
 if(![event isKindOfClass:NSDictionary.class]||![event[@"eventType"] isEqual:@"messageReceived"])return NO;NSDictionary *m=event[@"message"];
 if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@15]||![m[@"payload"] isKindOfClass:NSData.class])return NO;
 NSData *p=m[@"payload"];uint8_t raw[32];return tdd_uncarrier(p.bytes,p.length,raw,true)&&tdr_decode(raw,32,r);
}
BOOL TIOFlashDumpIsReply(NSDictionary *event){TDDReply r;return Reply(event,&r);}
NSString *const TIOFlashDumpChunkBytesKey=@"tioChunkBytes";
NSDictionary *TIOFlashDumpEventForMain(NSDictionary *event){
 NSMutableDictionary *e=[event mutableCopy];id c=e[@"chunkData"];NSUInteger n=0;[e removeObjectForKey:@"chunkData"];[e removeObjectForKey:TIOFlashDumpChunkBytesKey];
 if([c isKindOfClass:NSData.class])n=[(NSData *)c length];
 else if([c respondsToSelector:NSSelectorFromString(@"data")]){@try{id d=[c valueForKey:@"data"];if([d isKindOfClass:NSData.class])n=[(NSData *)d length];}@catch(__unused NSException *x){}}
 if(n)e[TIOFlashDumpChunkBytesKey]=@(n);
 return e;
}
static NSString *Hex(const unsigned char *p,unsigned n){NSMutableString *s=[NSMutableString new];for(unsigned i=0;i<n;i++)[s appendFormat:@"%02x",p[i]];return s;}
static NSString *FileSHA256(int fd){
 CC_SHA256_CTX c;CC_SHA256_Init(&c);unsigned char h[CC_SHA256_DIGEST_LENGTH];NSMutableData *b=[NSMutableData dataWithLength:1<<20];off_t at=0;
 for(;;){ssize_t n=pread(fd,b.mutableBytes,b.length,at);if(n<0)return nil;if(!n)break;CC_SHA256_Update(&c,b.bytes,(CC_LONG)n);at+=n;}
 CC_SHA256_Final(h,&c);return Hex(h,sizeof h);
}
/* Copies the received file into the region's file at offset, in pieces; gives the manifest row's digests. nil: refused, and
   whatever was written there belongs to no manifest row; *local is the errno when this phone could not write it, else 0.
   to nil: the digests only, nothing is written. */
static NSDictionary *Keep(NSURL *from,NSString *md5,NSString *_Nullable to,uint32_t offset,uint32_t length,BOOL whole,int *local){
 *local=0;
 int in=open(from.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW);if(in<0)return nil;
 int out=to?open(to.fileSystemRepresentation,O_RDWR|O_CREAT|O_NOFOLLOW|(whole?O_TRUNC:0),0600):-1;BOOL ok=!to||out>=0;uint32_t at=0;if(!ok)*local=errno;
 CC_MD5_CTX m;CC_MD5_Init(&m);CC_SHA256_CTX s;CC_SHA256_Init(&s);NSMutableData *b=[NSMutableData dataWithLength:1<<20];
 while(ok){
  ssize_t n=read(in,b.mutableBytes,b.length);if(n<0){ok=NO;break;}if(!n)break;
  if((uint64_t)at+(uint64_t)n>length){ok=NO;break;}
  CC_MD5_Update(&m,b.bytes,(CC_LONG)n);CC_SHA256_Update(&s,b.bytes,(CC_LONG)n);
  for(ssize_t w=0;to&&ok&&w<n;){ssize_t k=pwrite(out,(const char *)b.bytes+w,(size_t)(n-w),(off_t)offset+at+w);if(k<=0){ok=NO;*local=k?errno:ENOSPC;}else w+=k;}
  at+=(uint32_t)n;
 }
 unsigned char md[CC_MD5_DIGEST_LENGTH],sh[CC_SHA256_DIGEST_LENGTH];CC_MD5_Final(md,&m);CC_SHA256_Final(sh,&s);
 ok=ok&&at==length&&[Hex(md,sizeof md) isEqual:md5];if(ok&&to&&fsync(out)){ok=NO;*local=errno;}close(in);if(out>=0)close(out);
 return ok?@{@"md5":Hex(md,sizeof md),@"sha256":Hex(sh,sizeof sh)}:nil;
}
/* The bytes of a small file, nil unless it is exactly length long and has that MD5. */
static NSData *Small(NSURL *from,NSString *md5,uint32_t length){
 int in=open(from.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW);if(in<0)return nil;
 NSMutableData *b=[NSMutableData dataWithLength:(NSUInteger)length+1];ssize_t n=read(in,b.mutableBytes,b.length);close(in);if(n!=(ssize_t)length)return nil;
 b.length=length;unsigned char h[CC_MD5_DIGEST_LENGTH];CC_MD5(b.bytes,length,h);return [Hex(h,sizeof h) isEqual:md5]?b:nil;
}

/* The stock receiver keeps a finished file as tmp/ShareFileRecevier/<its MD5>, beside files that are not ours: only a path
   that an event with our transfer id named is ever removed there. */
static NSString *const ReceiverFolder=@"tmp/ShareFileRecevier";
static BOOL IsMD5(NSString *s){return [s isKindOfClass:NSString.class]&&s.length==32&&[s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet].location==NSNotFound;}
void TIOFlashDumpDropFile(NSDictionary *event,NSURL *sandbox){
 NSURL *u=TIOGlassesLogLocalURL(@{@"filePath":event[@"filePath"]?:@"",@"fileName":event[@"fileName"]?:@""},sandbox,NSUIntegerMax);
 if(u&&IsMD5(u.lastPathComponent)&&[u.URLByDeletingLastPathComponent.path hasSuffix:[@"/" stringByAppendingString:ReceiverFolder]])[NSFileManager.defaultManager removeItemAtURL:u error:nil];
}
NSData *TIOFlashDumpTakeFile(NSDictionary *event,NSURL *sandbox,uint32_t length){
 NSURL *u=TIOGlassesLogLocalURL(@{@"filePath":event[@"filePath"]?:@"",@"fileName":event[@"fileName"]?:@""},sandbox,length);NSString *md5=u.lastPathComponent.lowercaseString;
 NSData *bytes=u&&IsMD5(md5)?Small(u,md5,length):nil;TIOFlashDumpDropFile(event,sandbox);return bytes;
}

@implementation TIOFlashDump{
 NSURL *_directory,*_sandbox;NSMutableDictionary *_manifest;NSArray<TIOFlashDumpPart *> *_plan;TIOFlashDumpPart *_part;
 TIOFlashDumpPart *_only;void (^_taken)(NSData *);   /* a reader of one part: no directory, and _manifest stays nil */
 uint32_t _session,_sequence,_asked;unsigned _checked,_tries,_code;NSTimeInterval _since,_again,_busyFrom,_partFrom;NSUInteger _run;NSString *_peerNow,*_build;double _rate;
 uint64_t _arriving,_told;   /* bytesShown: what came of the part that arrives now; the amount `changed` was last told with */
}
- (instancetype)initWithDirectory:(NSURL *)directory sandbox:(NSURL *)sandbox{return [self initAt:directory sandbox:sandbox];}
- (instancetype)initWithSandbox:(NSURL *)sandbox region:(unsigned)region offset:(uint32_t)offset length:(uint32_t)length taken:(void (^)(NSData *))taken{
 if((self=[self initAt:nil sandbox:sandbox])){_only=[[TIOFlashDumpPart alloc]initWithRegion:region offset:offset length:length];_taken=[taken copy];_plan=@[_only];}
 return self;
}
- (instancetype)initAt:(NSURL *_Nullable)directory sandbox:(NSURL *)sandbox{
 if((self=[super init])){
  _directory=directory;_sandbox=sandbox;_sequence=0;_other=^NSString *{return nil;};_peer=^NSString *{return nil;};_allowed=^BOOL{return NO;};_installing=^BOOL{return NO;};_recording=^BOOL{return NO;};_backupRefresh=^int{return -1;};_caps=^uint32_t{return 0;};_firmware=^NSDictionary *{return nil;};_room=^NSNumber *{NSNumber *n=nil;[sandbox getResourceValue:&n forKey:NSURLVolumeAvailableCapacityKey error:nil];return n;};_send=^BOOL(NSData *d){return NO;};
  _clock=^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;};
  NSData *b=directory?[NSData dataWithContentsOfURL:[self file:@"manifest.json"]]:nil;id m=b?[NSJSONSerialization JSONObjectWithData:b options:NSJSONReadingMutableContainers error:nil]:nil;
  if([m isKindOfClass:NSMutableDictionary.class]&&[m[@"format"] isEqual:@"tio-flash-dump-1"]&&[m[@"segments"] isKindOfClass:NSMutableDictionary.class]&&[m[@"peer"] isKindOfClass:NSString.class]&&[m[@"salt"] isKindOfClass:NSString.class])_manifest=m;
  _plan=TIOFlashDumpPlan(self.personal);
 }
 return self;
}
- (NSURL *)file:(NSString *)name{return [_directory URLByAppendingPathComponent:name];}
- (NSString *)image:(unsigned)region{return region==TDD_REGION_INVENTORY?@"region-00-inventory.txt":[NSString stringWithFormat:@"region-%02u.img",region];}
- (BOOL)save{
 if(_only)return YES;   /* nothing of it is kept */
 NSFileManager *fm=NSFileManager.defaultManager;
 [fm createDirectoryAtURL:_directory withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];[_directory setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
 NSData *b=[NSJSONSerialization dataWithJSONObject:_manifest options:NSJSONWritingSortedKeys|NSJSONWritingPrettyPrinted error:nil];NSURL *u=[self file:@"manifest.json"];
 if(!b||![b writeToURL:u options:NSDataWritingAtomic error:nil])return NO;
 [fm setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:u.path error:nil];return YES;
}
- (NSString *)markOf:(NSString *)device{   /* tells other glasses apart without keeping the device's id */
 NSData *b=[[_manifest[@"salt"] stringByAppendingString:device] dataUsingEncoding:NSUTF8StringEncoding];unsigned char h[CC_SHA256_DIGEST_LENGTH];CC_SHA256(b.bytes,(CC_LONG)b.length,h);return Hex(h,8);
}
- (NSMutableDictionary *)rows{return _manifest[@"segments"];}
- (BOOL)done:(TIOFlashDumpPart *)p{return [[self rows][p.key][@"state"] isEqual:@"ok"];}
- (BOOL)personal{return [_manifest[@"personal"] isEqual:@YES];}
- (BOOL)running{return _state!=TIOFlashDumpIdle;}
- (BOOL)switchedOff{return [_manifest[@"drops"] unsignedIntValue]>=DropsMax;}
- (BOOL)started{return _manifest!=nil;}
- (unsigned)currentRegion{return _part?_part.region:0;}
- (unsigned)partNumber{unsigned n=0;for(TIOFlashDumpPart *p in _plan)if(_part&&p.region==_part.region){n++;if(p.offset==_part.offset)return n;}return 0;}
- (unsigned)partCount{unsigned n=0;for(TIOFlashDumpPart *p in _plan)if(_part&&p.region==_part.region)n++;return n;}
/* The list of files is a few kB of text, not flash, and its part has the length limit: it is not counted. */
- (uint64_t)bytesTotal{uint64_t n=0;for(TIOFlashDumpPart *p in _plan)if(p.region!=TDD_REGION_INVENTORY)n+=p.length;return n;}
- (uint64_t)bytesDone{uint64_t n=0;for(TIOFlashDumpPart *p in _plan)if(p.region!=TDD_REGION_INVENTORY&&[self rows][p.key])n+=p.length;return n;}
/* Only a part that bytesDone does not hold yet: not the list of files, not the part read again to compare it, not one kept. */
- (BOOL)arrivingCounts{return _part&&!_comparing&&_part.region!=TDD_REGION_INVENTORY&&![self rows][_part.key];}
- (uint64_t)bytesShown{uint64_t n=self.bytesDone;return [self arrivingCounts]?n+_arriving:n;}
- (double)bytesPerSecond{return _rate;}
- (double)measured:(NSString *)key{id m=_manifest[@"measured"],v=[m isKindOfClass:NSDictionary.class]?m[key]:nil;return [v isKindOfClass:NSNumber.class]&&[v doubleValue]>0?[v doubleValue]:0;}
- (double)measuredBytes{return [self measured:@"bytes"];}
- (double)measuredSeconds{return [self measured:@"seconds"];}
- (double)secondsLeftWithPersonal:(BOOL)personal{
 double left=0;for(TIOFlashDumpPart *p in TIOFlashDumpPlan(personal))if(![self rows][p.key])left+=p.length;
 return self.measuredBytes>0?left*self.measuredSeconds/self.measuredBytes:0;
}
- (NSString *)buildNow{id b=self.firmware()[@"build"];return [b isKindOfClass:NSString.class]&&[b length]?b:nil;}
- (BOOL)outdated{
 if(!_manifest)return NO;NSString *build=_manifest[@"build"];if(![build isKindOfClass:NSString.class]||[_manifest[@"outdated"] isEqual:@YES])return YES;
 for(NSDictionary *r in [self rows].allValues)if([r[@"state"] isEqual:@"ok"]&&![r[@"build"] isEqual:build])return YES;
 return NO;
}
- (BOOL)otherFirmware{return [_manifest[@"otherFirmware"] isEqual:@YES];}
- (void)noteGlasses{
 if(!_manifest||self.running)return;NSString *peer=self.peer(),*now=[self buildNow];
 if(!peer.length||!now||![_manifest[@"peer"] isEqual:[self markOf:peer]])return;
 BOOL other=![_manifest[@"build"] isEqual:now];if(other==self.otherFirmware)return;
 if(other)_manifest[@"otherFirmware"]=@YES;else [_manifest removeObjectForKey:@"otherFirmware"];
 [self save];
}
- (BOOL)finished{if(!_manifest||self.outdated)return NO;for(TIOFlashDumpPart *p in _plan)if(![self rows][p.key])return NO;return YES;}
- (BOOL)backupDone{if(!_manifest||self.outdated)return NO;for(TIOFlashDumpPart *p in _plan)if((p.region==TDD_REGION_INVENTORY||p.region==TDD_REGION_OTA)&&![self done:p])return NO;return YES;}
- (unsigned)lostPages{unsigned n=0;for(NSDictionary *r in [self rows].allValues)n+=[r[@"lost"] unsignedIntValue];return n;}
- (unsigned)unstable{unsigned n=0;for(NSDictionary *r in [self rows].allValues)if([r[@"state"] isEqual:@"unstable"])n++;return n;}
- (NSArray<NSURL *> *)files{
 NSMutableArray *a=[NSMutableArray new];if(!_manifest||self.running)return a;
 for(NSURL *u in [[NSFileManager.defaultManager contentsOfDirectoryAtURL:_directory includingPropertiesForKeys:nil options:0 error:nil] sortedArrayUsingComparator:^(NSURL *x,NSURL *y){return [x.lastPathComponent compare:y.lastPathComponent];}])
  if([u.lastPathComponent hasPrefix:@"region-"]||[u.lastPathComponent isEqual:@"manifest.json"])[a addObject:u];
 return a;
}
- (void)tell{_told=self.bytesShown;if(self.changed)self.changed();}
- (void)enter:(TIOFlashDumpState)state{_state=state;_since=self.clock();[self tell];}
/* The one way out of a run. Nothing restarts it. The manifest keeps why the last run stopped, until the next one starts:
   our own name of the problem, the glasses' result number if they gave one, the part and the time. Nothing reads it back. */
- (void)stop:(NSString *)problem{
 if(!self.running)return;
 if(problem){
  NSMutableDictionary *last=[@{@"problem":problem,@"at":@(floor(NSDate.date.timeIntervalSince1970))} mutableCopy];
  if(_code)last[@"result"]=@(_code);
  if(_part)last[@"part"]=_part.key;
  _manifest[@"lastStop"]=last;
 }
 _run++;_state=TIOFlashDumpIdle;_comparing=NO;_session=0;_part=nil;_arriving=0;_problem=problem;[self save];[self tell];
}
- (BOOL)command:(TDDCommand)q{
 if(![self.peer() isEqual:_peerNow])return NO;   /* the stock app went on to other glasses: they get nothing of this run, not even its end */
 q.sequence=++_sequence;if(q.op!=TDD_OP_HELLO)q.session=_session;_asked=q.sequence;uint8_t raw[32],out[74];tdq_encode(raw,&q);size_t n=tdd_carrier(out,raw,false);
 _again=0;_since=self.clock();return self.send([NSData dataWithBytes:out length:n]);
}
- (NSString *)refusal{return [self refusalWithPersonal:NO];}
/* What stands against any run now, whatever copy is on this phone. */
- (NSString *)refusalNow{
 if(self.running)return @"flashDump.problem.running";
 NSString *other=self.other();if(other)return other;
 if(!self.peer().length)return @"flashDump.problem.away";
 if(self.installing())return @"flashDump.problem.installing";   /* before the caps: during an install they are unknown or of the old firmware */
 if(!self.allowed())return @"flashDump.problem.notNow";
 if(!self.caps())return @"flashDump.problem.asking";
 if(!(self.caps()&TD_CAP_FLASH_DUMP))return @"flashDump.problem.caps";
 /* The glasses refuse a copy while their backup refresh worker runs, stalled too; this says why first. */
 int refresh=self.backupRefresh();if(refresh==TD_RF_RUNNING||refresh==TD_RF_STALLED)return @"flashDump.problem.backupRefresh";
 if(self.recording())return @"flashDump.problem.recording";
 return nil;
}
- (BOOL)roomFor:(uint64_t)bytes{if(_only)return YES;NSNumber *room=self.room();return !room||room.unsignedLongLongValue>=bytes;}
- (NSString *)refusalForNewCopy{
 NSString *no=[self refusalNow]?:[self buildNow]?nil:@"flashDump.problem.asking";if(no)return no;
 uint64_t need=SpareBytes,old=0;for(TIOFlashDumpPart *p in TIOFlashDumpPlan(NO))need+=p.length;for(TIOFlashDumpPart *p in _plan)if([self done:p])old+=p.length;   /* the old copy goes first */
 return [self roomFor:need>old?need-old:0]?nil:@"flashDump.problem.space";
}
- (NSString *)refusalWithPersonal:(BOOL)personal{
 if(!self.running&&self.switchedOff)return @"flashDump.problem.off";
 NSString *no=[self refusalNow];if(no)return no;
 if(_manifest&&![_manifest[@"peer"] isEqual:[self markOf:self.peer()]])return @"flashDump.problem.other";
 if(![self buildNow])return @"flashDump.problem.asking";
 if(_manifest&&(self.outdated||![_manifest[@"build"] isEqual:[self buildNow]]))return @"flashDump.problem.changed";
 uint64_t need=SpareBytes;for(TIOFlashDumpPart *p in TIOFlashDumpPlan(personal||self.personal))if(![self rows][p.key])need+=p.length;
 return [self roomFor:need]?nil:@"flashDump.problem.space";
}
- (BOOL)startWithPersonal:(BOOL)personal{
 [self noteGlasses];if([self refusalWithPersonal:personal]){if(!self.running)[self tell];return NO;}
 _peerNow=self.peer();_build=[self buildNow];
 if(!_manifest&&!_only){_manifest=[@{@"format":@"tio-flash-dump-1",@"salt":NSUUID.UUID.UUIDString,@"personal":@NO,@"drops":@0,@"runs":@0,@"segments":[NSMutableDictionary new],@"startedAt":@(floor(NSDate.date.timeIntervalSince1970))} mutableCopy];_manifest[@"peer"]=[self markOf:_peerNow];_manifest[@"build"]=_build;}
 if(personal)_manifest[@"personal"]=@YES;
 for(NSString *k in [self rows].allKeys)if([[self rows][k][@"state"] isEqual:@"unstable"]){[self unhash:[k intValue]];[[self rows] removeObjectForKey:k];}   /* tried again */
 _manifest[@"runs"]=@([_manifest[@"runs"] unsignedIntValue]+1);if(!_only)_plan=TIOFlashDumpPlan(self.personal);_problem=nil;_tries=0;_checked=0;_rate=0;_code=0;_run++;[_manifest removeObjectForKey:@"lastStop"];
 if(![self save]){_problem=@"flashDump.problem.save";[self tell];return NO;}
 _sequence=arc4random_uniform(0x10000);_busyFrom=self.clock();[self enter:TIOFlashDumpGreeting];
 if(![self command:(TDDCommand){.op=TDD_OP_HELLO}]){[self stop:@"flashDump.problem.send"];return NO;}
 return YES;
}
- (void)cancelOnGlasses{if(_session)[self command:(TDDCommand){.op=TDD_OP_CANCEL}];}
- (void)cancel{if(!self.running)return;[self cancelOnGlasses];[self stop:@"flashDump.problem.stopped"];}
- (void)switchOn{if(self.running||!_manifest)return;_manifest[@"drops"]=@0;_problem=nil;[self save];[self tell];}
- (BOOL)deleteDump{
 if(self.running)return NO;for(NSString *name in [self received])[self forget:name];NSMutableDictionary *had=_manifest;_manifest=nil;_problem=nil;_rate=0;_plan=TIOFlashDumpPlan(NO);NSFileManager *fm=NSFileManager.defaultManager;BOOL ok=NO;
 /* A save that the stop left under way can make its one file while the folder is being removed, which then fails. It makes no folder, so a second try gets it all. */
 for(int i=0;i<3&&!ok;i++)ok=![fm fileExistsAtPath:_directory.path]||[fm removeItemAtURL:_directory error:nil];
 if(!ok&&had){   /* something is left: nothing of it counts as copied, but the page goes on offering Delete, and a copy with the personal regions stays one: Share still hands out its files */
  had[@"segments"]=[NSMutableDictionary new];[had removeObjectForKey:@"regions"];_manifest=had;_plan=TIOFlashDumpPlan(self.personal);[self save];}
 [self tell];return ok;
}
/* What arrived and is not known to be gone from the receiver's folder, by name; kept in the manifest, so a later launch knows it too. */
- (NSArray<NSString *> *)received{id a=_manifest[@"received"];return [a isKindOfClass:NSArray.class]?[a copy]:@[];}
- (void)forget:(NSString *)name{
 if(!IsMD5(name))return;NSFileManager *fm=NSFileManager.defaultManager;NSURL *u=[[_sandbox URLByAppendingPathComponent:ReceiverFolder] URLByAppendingPathComponent:name];
 [fm removeItemAtURL:u error:nil];if(![fm fileExistsAtPath:u.path])_manifest[@"received"]=[[self received] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != %@",name]];
}
/* A finished file of ours that no run takes: it came after the run ended, or its checks failed. */
- (void)drop:(NSDictionary *)event{TIOFlashDumpDropFile(event,_sandbox);}
- (void)linkDown{   /* counts only when the glasses left during a run */
 if(!self.running)return;_manifest[@"drops"]=@([_manifest[@"drops"] unsignedIntValue]+1);[self stop:self.switchedOff?@"flashDump.problem.dropped2":@"flashDump.problem.dropped"];
}
/* The version alone does not show an update that was started and dropped: that changes the backup under the same version.
 * So a copy that goes on first reads part 6.0 again, which holds the folder records, and compares its SHA-256 with the kept
 * one. Nothing is written for it, and it clears no drop: only a part that is kept does. */
- (void)compare{
 for(TIOFlashDumpPart *p in _plan)if(p.region==TDD_REGION_OTA&&!p.offset&&[self done:p]){_comparing=YES;_part=p;_tries=0;[self ask];return;}
 [self next];
}
- (void)next{
 _part=nil;for(TIOFlashDumpPart *p in _plan)if(![self rows][p.key]){_part=p;break;}
 if(!_part){[self cancelOnGlasses];[self stop:nil];return;}
 _tries=0;[self ask];
}
/* The SHA-256 of a region's file is of the whole region: it stands in the manifest only while no part of it is missing. */
- (void)unhash:(unsigned)region{if(_manifest[@"regions"])[_manifest[@"regions"] removeObjectForKey:[NSString stringWithFormat:@"%u",region]];}
- (BOOL)wholeWith:(TIOFlashDumpPart *)part{for(TIOFlashDumpPart *p in _plan)if(p.region==part.region&&p.offset!=part.offset&&![self done:p])return NO;return YES;}
- (void)ask{
 if(![self roomFor:2ull*_part.length+ReserveBytes]){[self cancelOnGlasses];[self stop:@"flashDump.problem.space"];return;}   /* the receiver's file and the region's */
 _code=0;_arriving=0;_busyFrom=self.clock();[self enter:TIOFlashDumpAsking];_partFrom=self.clock();
 if(![self command:(TDDCommand){.op=TDD_OP_SEGMENT,.region=(uint8_t)_part.region,.offset=_part.offset,.length=_part.length,.flags=tdd_regions[_part.region].flags&TDD_RF_PRIVATE?TDD_F_CONFIRM:0}])[self stop:@"flashDump.problem.send"];
}
/* The segment did not arrive whole: asked for again, at most TriesMax times, then marked unstable and passed over. */
- (void)again{
 if(++_tries<TriesMax){[self ask];return;}
 if(_comparing||_only){[self cancelOnGlasses];[self stop:@"flashDump.problem.transfer"];return;}   /* the kept part stays; a reader has no next part */
 [self rows][_part.key]=[@{@"state":@"unstable",@"region":@(_part.region),@"offset":@(_part.offset),@"length":@(_part.length),@"tries":@(_tries)} mutableCopy];[self unhash:_part.region];
 if(_part.region==TDD_REGION_INVENTORY||_part.region==TDD_REGION_OTA){[[self rows] removeObjectForKey:_part.key];[self cancelOnGlasses];[self stop:@"flashDump.problem.transfer"];return;}   /* the backup is the reason to look: never passed over */
 if(![self save]){[[self rows] removeObjectForKey:_part.key];[self cancelOnGlasses];[self stop:@"flashDump.problem.save"];return;}
 [self next];
}
static NSString *Reason(unsigned r){
 switch(r){
  case TDD_R_BLOCKED:return @"flashDump.problem.blocked";case TDD_R_LOCKED:return @"flashDump.problem.locked";case TDD_R_EARLY:return @"flashDump.problem.early";
  case TDD_R_BATTERY:return @"flashDump.problem.battery";case TDD_R_HOT:return @"flashDump.problem.hot";case TDD_R_NO_TEMP:return @"flashDump.problem.noTemperature";case TDD_R_STOCK_BUSY:return @"flashDump.problem.stockBusy";
  case TDD_R_MEMORY:return @"flashDump.problem.memory";case TDD_R_STORAGE:return @"flashDump.problem.storage";default:return @"flashDump.problem.refused";
 }
}
- (void)refused:(unsigned)result{_code=result;[self stop:Reason(result)];}
- (BOOL)expects:(NSDictionary *)event{
 if(!self.running)return NO;TDDReply r;
 if(Reply(event,&r)){
  if(![event[@"message"][@"deviceId"] isEqual:_peerNow]||r.sequence!=_asked)return NO;
  return _state==TIOFlashDumpGreeting?r.op==TDD_OP_HELLO:r.session==_session||(!r.session&&r.result!=TDD_R_OK);   /* a refusal need not name the session */
 }
 NSDictionary *d=event[@"device"];NSString *task=event[@"taskId"];
 return _session&&TIOFlashDumpOwnsFile(event)&&[d isKindOfClass:NSDictionary.class]&&[d[@"id"] isEqual:_peerNow]&&[[task stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString hasPrefix:[NSString stringWithFormat:@"74696f64756d7031%08x",_session]];
}
- (BOOL)consume:(NSDictionary *)event{
 TDDReply r;if(!Reply(event,&r))return NO;
 if(!self.running||![event[@"message"][@"deviceId"] isEqual:_peerNow])return YES;
 if(r.op==TDD_OP_END){   /* the open segment ended on the glasses */
  if((_state!=TIOFlashDumpReceiving&&_state!=TIOFlashDumpAsking)||r.session!=_session||r.sequence!=_asked)return YES;
  if(r.result==TDD_R_TIMEOUT||r.result==TDD_R_SEND){_code=r.result;[self again];}else [self refused:r.result];return YES;
 }
 if(r.sequence!=_asked||_again)return YES;
 if(_state==TIOFlashDumpGreeting&&r.op==TDD_OP_HELLO){
  if(r.result==TDD_R_BUSY)_again=self.clock()+BusyAgain;
  else if(r.result!=TDD_R_OK)[self refused:r.result];
  else if(r.a!=TDD_REGIONS||r.b!=TDD_SEGMENT_MAX)[self stop:@"flashDump.problem.table"];
  else{_session=r.session;_checked=0;[self enter:TIOFlashDumpChecking];if(![self command:(TDDCommand){.op=TDD_OP_REGION}])[self stop:@"flashDump.problem.send"];}
 }else if(_state==TIOFlashDumpChecking&&r.op==TDD_OP_REGION){   /* the glasses' table must be this phone's */
  const TDDRegion *t=&tdd_regions[_checked];
  if(r.result!=TDD_R_OK)[self refused:r.result];
  else if(r.region!=_checked||r.a!=t->bytes||r.b!=t->align||r.c!=t->flags){[self cancelOnGlasses];[self stop:@"flashDump.problem.table"];}
  else if(++_checked==TDD_REGIONS)[self compare];
  else if(![self command:(TDDCommand){.op=TDD_OP_REGION,.region=(uint8_t)_checked}])[self stop:@"flashDump.problem.send"];
 }else if(_state==TIOFlashDumpAsking&&r.op==TDD_OP_SEGMENT){
  if(r.result==TDD_R_BUSY)_again=self.clock()+BusyAgain;
  else if(r.result!=TDD_R_OK)[self refused:r.result];
  else [self enter:TIOFlashDumpReceiving];
 }
 return YES;
}
- (void)fileEvent:(NSDictionary *)event{
 NSDictionary *d=event[@"device"];NSString *task=[[event[@"taskId"] stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString];
 BOOL own=self.running&&[d isKindOfClass:NSDictionary.class]&&[d[@"id"] isEqual:_peerNow]&&[task isEqual:[NSString stringWithFormat:@"74696f64756d7031%08x%08x",_session,_asked]];NSString *type=event[@"eventType"];
 if(own&&_state==TIOFlashDumpSaving)return;   /* told twice: the copy that runs removes the file */
 if(!own||(_state!=TIOFlashDumpReceiving&&_state!=TIOFlashDumpAsking)){if([type isEqual:@"fileShareSuccess"])[self drop:event];return;}   /* the accept and the offer may cross */
 if(_state==TIOFlashDumpAsking)[self enter:TIOFlashDumpReceiving];
 if([type isEqual:@"fileShareFailed"]){[self again];return;}
 if(![type isEqual:@"fileShareSuccess"]){_since=self.clock();if([type isEqual:@"fileShareProgress"])[self arrived:event];return;}
 NSDictionary *n=TIOFlashDumpName(event[@"fileName"]);TIOFlashDumpPart *p=_part;uint32_t length=[n[@"length"] unsignedIntValue];
 BOOL list=p.region==TDD_REGION_INVENTORY,good=n&&[n[@"session"] unsignedIntValue]==_session&&[n[@"sequence"] unsignedIntValue]==_asked&&[n[@"region"] unsignedIntValue]==p.region&&[n[@"offset"] unsignedIntValue]==p.offset&&(list?length&&length<=p.length:length==p.length);
 NSURL *source=good?TIOGlassesLogLocalURL(@{@"filePath":event[@"filePath"]?:@"",@"fileName":event[@"fileName"]},_sandbox,TDD_SEGMENT_MAX):nil;
 NSString *md5=source.lastPathComponent.lowercaseString;   /* the stock receiver names the file by its MD5 */
 if(!source||md5.length!=32){[self drop:event];[self again];return;}
 if(_only){
  NSData *bytes=[n[@"lost"] unsignedIntValue]?nil:Small(source,md5,length);[self drop:event];if(!bytes){[self again];return;}
  _taken(bytes);[self cancelOnGlasses];[self stop:nil];return;
 }
 _manifest[@"received"]=[[self received] arrayByAddingObject:source.lastPathComponent];[self save];[self enter:TIOFlashDumpSaving];NSUInteger run=_run;double took=self.clock()-_partFrom;BOOL comparing=_comparing;NSString *to=comparing?nil:[self file:[self image:p.region]].path;
 BOOL last=list||[self wholeWith:p];unsigned tries=_tries+1;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  int local=0;NSMutableDictionary *row=[Keep(source,md5,to,p.offset,length,list,&local) mutableCopy];NSString *region=nil;
  [NSFileManager.defaultManager removeItemAtURL:source error:nil];   /* ours, and possibly personal: not left in the receiver's folder */
  if(row&&last&&to){int fd=open(to.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW);if(fd>=0){region=FileSHA256(fd);close(fd);}}
  dispatch_async(dispatch_get_main_queue(),^{
   [self forget:source.lastPathComponent];if(run!=self->_run){if(self->_manifest&&!self.running)[self save];return;}   /* stopped meanwhile: no row, so the segment is asked for again in the next run */
   if(local){[self cancelOnGlasses];[self stop:local==ENOSPC||local==EDQUOT?@"flashDump.problem.space":@"flashDump.problem.save"];return;}   /* asking again would not help */
   if(!row){[self again];return;}
   if(comparing){
    if([row[@"sha256"] isEqual:[self rows][p.key][@"sha256"]]){self->_comparing=NO;[self next];return;}
    self->_manifest[@"outdated"]=@YES;[self cancelOnGlasses];[self stop:@"flashDump.problem.changed"];return;
   }
   [row addEntriesFromDictionary:@{@"state":@"ok",@"region":@(p.region),@"offset":@(p.offset),@"length":@(length),@"corrected":n[@"corrected"],@"lost":n[@"lost"],@"lostPages":n[@"pages"],@"tries":@(tries),@"build":self->_build,@"seconds":@(round(took*10)/10),@"at":@(floor(NSDate.date.timeIntervalSince1970))}];
   [self rows][p.key]=row;self->_manifest[@"drops"]=@0;if(took>0&&!list)self->_rate=length/took;
   BOOL first=NO;if(took>0&&length==TDD_SEGMENT_MAX){first=!self.measuredSeconds;self->_manifest[@"measured"]=@{@"bytes":@(length),@"seconds":@(took)};}
   if(region){if(!self->_manifest[@"regions"])self->_manifest[@"regions"]=[NSMutableDictionary new];self->_manifest[@"regions"][[NSString stringWithFormat:@"%u",p.region]]=@{@"file":to.lastPathComponent,@"sha256":region};}else [self unhash:p.region];
   if(![self save]){[[self rows] removeObjectForKey:p.key];[self cancelOnGlasses];[self stop:@"flashDump.problem.save"];return;}
   if(first&&!self.finished){[self cancelOnGlasses];[self stop:nil];return;}   /* the user sees the time, and a tap goes on */
   [self next];
  });
 });
}
/* A progress event of the part that arrives now: its chunk's bytes, for bytesShown alone. The receiver counts what comes in, a
   piece sent twice too, so the count stops at the part's length. No `changed` here: tick tells it.
   An event without chunkData (RayNeo AI 1.0.37 may send one) falls back to its integer `progress`, the receiver's own
   received bytes times 100 over the file's size: the amount moves to that share of the
   part, never back, and never past its end (a piece sent twice counts there too). */
- (void)arrived:(NSDictionary *)event{
 if(![event[@"role"] isEqual:@"receiver"]||![self arrivingCounts])return;
 id n=event[TIOFlashDumpChunkBytesKey];
 if([n isKindOfClass:NSNumber.class]){if([n longLongValue]>0)_arriving=MIN(_arriving+[n unsignedLongLongValue],(uint64_t)_part.length);return;}
 id percent=event[@"progress"];if(![percent isKindOfClass:NSNumber.class]||!isfinite([percent doubleValue])||[percent doubleValue]<=0)return;
 uint64_t share=(uint64_t)((double)_part.length*MIN([percent doubleValue],100.0)/100.0);
 _arriving=MAX(_arriving,MIN(share,(uint64_t)_part.length));
}
- (void)tick{
 if(!self.running)return;NSTimeInterval now=self.clock();
 if(![self.peer() isEqual:_peerNow]){[self linkDown];return;}
 NSString *no=self.recording()?@"flashDump.problem.recording":self.installing()?@"flashDump.problem.installing":self.allowed()?nil:@"flashDump.problem.notNow";
 if(no){[self cancelOnGlasses];[self stop:no];return;}
 if(_again){
  if(now-_busyFrom>=BusySeconds){[self cancelOnGlasses];_code=TDD_R_BUSY;[self stop:@"flashDump.problem.busy"];return;}
  if(now>=_again){BOOL sent=_state==TIOFlashDumpGreeting?[self command:(TDDCommand){.op=TDD_OP_HELLO}]:[self command:(TDDCommand){.op=TDD_OP_SEGMENT,.region=(uint8_t)_part.region,.offset=_part.offset,.length=_part.length,.flags=tdd_regions[_part.region].flags&TDD_RF_PRIVATE?TDD_F_CONFIRM:0}];if(!sent)[self stop:@"flashDump.problem.send"];}
  return;
 }
 if(_state==TIOFlashDumpReceiving){if(now-_since>=QuietSeconds){[self again];return;}}
 else if(_state!=TIOFlashDumpSaving&&now-_since>=ReplySeconds){[self cancelOnGlasses];[self stop:@"flashDump.problem.noAnswer"];return;}
 if(self.bytesShown!=_told)[self tell];   /* the part that arrives moved on: one redraw a second at most */
}
@end
