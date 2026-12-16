// The flash dump's phone side against the firmware's own core (firmware/src/dump-v1/dump_core.c, dump_list.c), with a fake
// flash and a fake stock file receiver: offers, chunks, the file named by its MD5, the events. No device.
#undef NDEBUG
#import "../FlashDump.h"
#include "../diagnostics.h"
#include "dump_core.h"
#include <assert.h>
#include <sys/stat.h>
#import <CommonCrypto/CommonDigest.h>
static NSTimeInterval Now=1000;static unsigned Gate,Reads,Sends;static BOOL Held,BadFile,BadName,Deaf,Mute,OtherTable;static uint32_t Caps=TD_CAPS_SENT;
static NSString *Peer=@"glasses-1",*Build=@"build-a";static unsigned Backup;   // Backup: changed when the glasses' backup is
static NSURL *Box;static TIOFlashDump *Dump;static TDDState *State;
static NSMutableArray<NSData *> *Jobs;static NSMutableArray<dispatch_block_t> *Later;static NSMutableArray<NSString *> *Asked;
// ---- the glasses
static void page(uint32_t at,uint8_t *out,size_t n){memset(out,(int)(at/2048*31+7)&255,n);memcpy(out,&at,n<4?n:4);if(at==(241*64+5)*2048)out[9]^=(uint8_t)Backup;}
uint32_t dump_io_ms(void){return (uint32_t)(Now*1000);}uint32_t dump_io_random(void){return arc4random();}
void *dump_io_alloc(size_t a,size_t n){void *p;assert(!posix_memalign(&p,a<8?8:a,n));return p;}void dump_io_free(void *p){free(p);}
void *dump_io_big(size_t n){return malloc(n);}void dump_io_big_free(void *p){free(p);}
unsigned dump_io_gate(void){return Gate;}void dump_io_fast(bool on){(void)on;}bool dump_io_hold(bool t){Held=t;return true;}
bool dump_io_post(uint8_t code,const TDDJob *j){NSMutableData *d=[NSMutableData dataWithBytes:&code length:1];if(j)[d appendBytes:j length:sizeof *j];[Jobs addObject:d];return true;}
void *dump_io_nand(void){return &Now;}
unsigned dump_io_nand_page(void *n,unsigned b,unsigned p,bool logical,uint8_t *out){(void)n;(void)logical;Reads++;page((b*64+p)*2048,out,2048);return b==241&&p==3?DUMP_PAGE_LOST:DUMP_PAGE_OK;}
bool dump_io_nand_bad(void *n,unsigned b){(void)n;(void)b;return false;}unsigned dump_io_nand_map(void *n,unsigned b){(void)n;return b;}
bool dump_io_nor(uint32_t at,void *o,size_t n){Reads++;page(at,o,n);return true;}
bool dump_io_volume(const char *p,uint32_t v[4]){(void)p;v[0]=4096;v[1]=v[2]=v[3]=1;return true;}void *dump_io_dir(const char *p){(void)p;return NULL;}
const char *dump_io_dir_next(void *d,bool *f){(void)d;(void)f;return NULL;}void dump_io_dir_end(void *d){(void)d;}bool dump_io_file_bytes(const char *p,uint32_t *n){(void)p;(void)n;return false;}
void dump_io_note(const char *w,const TDDSegment *x,unsigned v){(void)w;(void)x;(void)v;}
static NSDictionary *Message(NSData *d){return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer?:@"",@"payload":d}};}
void dump_io_reply(const TDDReply *r){
 if(Mute)return;TDDReply v=*r;if(OtherTable&&v.op==TDD_OP_REGION&&v.region==6)v.a/=2;uint8_t raw[32],out[74];tdr_encode(raw,&v);tdd_carrier(out,raw,true);NSData *d=[NSData dataWithBytes:out length:74];[Later addObject:^{assert(TIOFlashDumpIsReply(Message(d))&&[Dump consume:Message(d)]);}];}
// ---- the stock receiver
static double Lag;   // seconds each message from the glasses takes
static NSString *Name,*Md5,*Uuid;static NSMutableData *File;static uint32_t Full;
static uint32_t varint(const uint8_t **p){uint32_t v=0;unsigned s=0;while(**p&128){v|=(uint32_t)(*(*p)++&127)<<s;s+=7;}return v|(uint32_t)*(*p)++<<s;}
static NSDictionary *FileEvent(NSString *type){
 NSMutableDictionary *e=[@{@"eventType":type,@"role":@"receiver",@"taskId":Uuid,@"fileName":Name,@"device":@{@"id":Peer?:@""}} mutableCopy];
 if(BadName)e[@"fileName"]=@"tio-dump1.other.bin";if([type isEqual:@"fileShareSuccess"])e[@"filePath"]=[[Box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"] URLByAppendingPathComponent:Md5].path;return e;}
static void Event(NSString *type){NSDictionary *e=FileEvent(type);[Later addObject:^{assert(TIOFlashDumpOwnsFile(e));[Dump fileEvent:e];}];}
static uint32_t Ask;   // the receiver's first request is 40,960 bytes; after that it asks for the size of the piece it got
static void Want(uint32_t at){TDDJob j={.offset=at,.length=MIN(Ask,Full-at)};strlcpy(j.uuid,Uuid.UTF8String,sizeof j.uuid);dump_io_post(DUMP_JOB_CHUNK,&j);}
bool dump_io_send(const uint8_t *p,size_t n){
 (void)n;Sends++;Now+=Lag;if(Deaf)return true;unsigned kind=*p++>>3;uint32_t len=varint(&p);const uint8_t *e=p+len;uint32_t start=0,bytes=0;
 while(p<e){unsigned k=*p>>3,w=*p&7;p++;uint32_t v=varint(&p);
  if(w==2){NSString *(^s)(void)=^{return [[NSString alloc]initWithBytes:p length:v encoding:NSUTF8StringEncoding];};if(k==1)Uuid=s();else if(kind==1&&k==2)Name=s();else if(kind==1)Md5=s();else [File replaceBytesInRange:NSMakeRange(start,v) withBytes:p];p+=v;}
  else if(kind==1&&k==3)Full=v;else if(kind==4&&k==3)start=v;else if(kind==4&&k==4)bytes=v;}
 if(kind==1){File=[NSMutableData dataWithLength:Full];Event(@"fileShareStart");Ask=40960;Want(0);}
 else if(start+bytes<Full){Ask=bytes;Want(start+bytes);}
 else{
  if(BadFile)Event(@"fileShareFailed");
  else{NSURL *d=[Box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];[NSFileManager.defaultManager createDirectoryAtURL:d withIntermediateDirectories:YES attributes:nil error:nil];assert([File writeToURL:[d URLByAppendingPathComponent:Md5] atomically:NO]);Event(@"fileShareSuccess");}
  TDDJob j={0};strlcpy(j.uuid,Uuid.UTF8String,sizeof j.uuid);dump_io_post(DUMP_JOB_STATE,&j);
 }
 return true;
}
// ---- driving it
static TIOFlashDump *Make(void){
 TIOFlashDump *d=[[TIOFlashDump alloc]initWithDirectory:[Box URLByAppendingPathComponent:@"Library/FlashDump"] sandbox:Box];
 d.peer=^{return Peer;};d.allowed=^BOOL{return YES;};d.caps=^uint32_t{return Caps;};d.firmware=^NSDictionary *{return Build?@{@"build":Build}:nil;};d.clock=^{return Now;};
 d.send=^BOOL(NSData *b){uint8_t raw[32];TDDCommand q;TDDReply r;assert(b.length==74&&tdd_uncarrier(b.bytes,74,raw,false)&&tdq_decode(raw,32,&q));
  if(q.op==TDD_OP_SEGMENT)[Asked addObject:[NSString stringWithFormat:@"%u.%x%@",q.region,q.offset,q.flags?@"!":@""]];dump_command(&State,&q,&r);dump_io_reply(&r);return YES;};return d;}
// Runs the glasses, the events and the main queue until `until` holds or nothing moves.
static void Pump(BOOL(^until)(void)){
 for(unsigned still=0;still<50&&!until();){BOOL moved=NO;
  if(Jobs.count){NSData *d=Jobs[0];[Jobs removeObjectAtIndex:0];TDDJob j={0};if(d.length>1)memcpy(&j,(const char *)d.bytes+1,sizeof j);dump_job(State,*(const uint8_t *)d.bytes,d.length>1?&j:NULL);moved=YES;}
  if(until())break;
  if(Later.count){dispatch_block_t b=Later[0];[Later removeObjectAtIndex:0];b();moved=YES;}
  if(!moved){[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];still++;if(Dump.state==TIOFlashDumpSaving)still=0;}else still=0;
 }
}
static void Idle(void){Pump(^BOOL{return !Dump.running&&!Jobs.count&&!Later.count;});}
// A tap on Continue, up to the first part that is asked for after the comparison of part 6.0.
static void Go(void){assert([Dump startWithPersonal:NO]);Pump(^BOOL{return !Dump.running||(!Dump.comparing&&Dump.state>=TIOFlashDumpAsking);});assert(Dump.running);}
static void Seconds(unsigned n){for(unsigned i=0;i<n&&Dump.running;i++){Now++;dump_tick(State);[Dump tick];Pump(^BOOL{return !Jobs.count&&!Later.count;});}}
static NSMutableDictionary *Manifest(void){return [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:[Box URLByAppendingPathComponent:@"Library/FlashDump/manifest.json"]] options:NSJSONReadingMutableContainers error:nil];}
static void Fresh(void){assert([Dump deleteDump]);Asked=[NSMutableArray new];assert(!Dump.started&&!Dump.files.count);}
// Marks every part but the given regions as kept, so a run has little left.
static NSString *First(void){   // the SHA-256 of part 6.0 as the glasses send it now
 NSMutableData *d=[NSMutableData dataWithLength:TDD_SEGMENT_MAX];for(uint32_t p=0;p<1024;p++)if(p!=3)page((241*64+p)*2048,(uint8_t *)d.mutableBytes+p*2048,2048);
 unsigned char h[32];CC_SHA256(d.bytes,(CC_LONG)d.length,h);NSMutableString *s=[NSMutableString new];for(int i=0;i<32;i++)[s appendFormat:@"%02x",h[i]];return s;}
static void Seed(NSArray<NSNumber *> *left){NSMutableDictionary *m=Manifest();for(TIOFlashDumpPart *p in TIOFlashDumpPlan(YES))m[@"segments"][[NSString stringWithFormat:@"%u.%x",p.region,p.offset]]=[left containsObject:@(p.region)]?nil:@{@"state":@"ok",@"lost":@0,@"build":Build,@"sha256":p.region==6&&!p.offset?First():@""};
 [[NSJSONSerialization dataWithJSONObject:m options:0 error:nil] writeToURL:[Box URLByAppendingPathComponent:@"Library/FlashDump/manifest.json"] atomically:YES];Dump=Make();}
int main(void){@autoreleasepool{
 Box=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];[NSFileManager.defaultManager createDirectoryAtURL:Box withIntermediateDirectories:YES attributes:nil error:nil];Box=Box.URLByResolvingSymlinksInPath;
 Jobs=[NSMutableArray new];Later=[NSMutableArray new];Asked=[NSMutableArray new];Dump=Make();
 // The plan: the file list and the backup first; personal regions only when confirmed; no part outside its region.
 NSArray<TIOFlashDumpPart *> *plain=TIOFlashDumpPlan(NO),*all=TIOFlashDumpPlan(YES);assert(plain[0].region==0);for(unsigned i=1;i<=9;i++)assert(plain[i].region==6);assert(plain[10].region!=6&&plain.count==1+9+1+10+5+5&&all.count==plain.count+8+34+2);
 uint64_t sum=0;for(TIOFlashDumpPart *p in all){BOOL personal=tdd_regions[p.region].flags&TDD_RF_PRIVATE;assert(tdd_range(p.region,p.offset,p.length,TDD_F_CONFIRM)==TDD_R_OK&&p.region!=TDD_REGION_NAND);if(p.region&&p.region!=7)sum+=p.length;if(!personal)assert(tdd_range(p.region,p.offset,p.length,0)==TDD_R_OK);}assert(sum==TDD_NAND_BYTES);
 for(TIOFlashDumpPart *p in plain)assert(!(tdd_regions[p.region].flags&TDD_RF_PRIVATE));
 // Names and ownership.
 assert([TIOFlashDumpName(@"tio-dump1.0000abcd.00000002.6.200000.200000.c1.u2.p3,1f.bin")[@"pages"] isEqual:(@[@3,@31])]&&!TIOFlashDumpName(@"venus_1_log.tar.lz4")&&!TIOFlashDumpName(@"tio-dump1.0000abcd.00000002.6.200000.200000.c1.u2.bin\n"));
 NSDictionary *(^owned)(NSString *,NSString *)=^(NSString *t,NSString *role){return @{@"eventType":@"fileShareProgress",@"role":role,@"taskId":t};};
 assert(TIOFlashDumpOwnsFile(owned(@"74696F64-756D-7031-0000-000100000002",@"receiver"))&&!TIOFlashDumpOwnsFile(owned(@"74696f64756d70310000000100000002",@"sender"))&&!TIOFlashDumpOwnsFile(owned(@"0123456789abcdef0123456789abcdef",@"receiver"))&&!TIOFlashDumpOwnsFile((id)@"x"));
 // Nothing is sent without a tap, and every refusal comes before any send.
 unsigned sends=0;(void)sends;[Dump tick];[Dump linkDown];assert(!Asked.count&&!Jobs.count&&!Later.count&&!State&&!Dump.started);
 Caps=TD_CAPS_TMG24;assert(![Dump startWithPersonal:NO]&&[[Dump refusal] isEqual:@"flashDump.problem.caps"]&&!Dump.problem);assert(![NSFileManager.defaultManager fileExistsAtPath:[Box URLByAppendingPathComponent:@"Library/FlashDump"].path]);Caps=TD_CAPS_SENT;NSString *was=Peer;Peer=nil;assert([[Dump refusal] isEqual:@"flashDump.problem.away"]);Peer=was;
 for(int i=0;i<3;i++){Caps=i==0?0:i==1?TD_CAPS_TMG24:TD_CAPS_SENT;Dump.installing=^BOOL{return YES;};assert([[Dump refusal] isEqual:@"flashDump.problem.installing"]&&![Dump startWithPersonal:NO]);Dump.installing=^BOOL{return NO;};Dump.allowed=^BOOL{return NO;};assert([[Dump refusal] isEqual:@"flashDump.problem.notNow"]);Dump.allowed=^BOOL{return YES;};}   // before the caps, whatever they are
 Dump.recording=^BOOL{return YES;};assert([[Dump refusal] isEqual:@"flashDump.problem.recording"]);Dump.recording=^BOOL{return NO;};assert(!State&&!Dump.started&&![Dump refusal]);
 // A run, stopped by a tap after the backup; its files are right and private, the receiver's copies are gone.
 assert([Dump startWithPersonal:NO]&&![Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.backupDone;});assert(Dump.backupDone&&Dump.running&&!Dump.finished);[Dump cancel];Idle();assert([Dump.problem isEqual:@"flashDump.problem.stopped"]&&!State->open&&!Held&&!State->session);
 assert([[Asked subarrayWithRange:NSMakeRange(0,3)] isEqual:(@[@"0.0",@"6.0",@"6.200000"])]);
 NSData *ota=[NSData dataWithContentsOfURL:[Box URLByAppendingPathComponent:@"Library/FlashDump/region-06.img"]];assert(ota.length==144*0x20000);uint8_t want[2048];
 for(uint32_t p=0;p<144*64;p+=101){page((241*64+p)*2048,want,2048);assert(!memcmp((const char *)ota.bytes+p*2048,want,2048));}
 memset(want,0,2048);assert(!memcmp((const char *)ota.bytes+3*2048,want,2048)&&Dump.lostPages==1&&[Manifest()[@"segments"][@"6.0"][@"lostPages"] isEqual:@[@3]]);   // region page 3 was unreadable: zeros, and named
 assert([[NSFileManager.defaultManager attributesOfItemAtPath:[Box URLByAppendingPathComponent:@"Library/FlashDump/region-06.img"].path error:nil][NSFilePosixPermissions] isEqual:@0600]&&Manifest()[@"regions"][@"6"]&&![Manifest().description containsString:Peer]);
 assert(![NSFileManager.defaultManager contentsOfDirectoryAtPath:[Box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"].path error:nil].count&&Dump.files.count>=3);
 NSNumber *excluded=nil;assert([[Box URLByAppendingPathComponent:@"Library/FlashDump"] getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil]&&excluded.boolValue);   // not in phone backups
 // Why the last run stopped is in the manifest: our name for it, the part and the time; no glasses' result for a tap.
 NSDictionary *(^last)(void)=^{return Manifest()[@"lastStop"];};assert([last()[@"problem"] isEqual:@"flashDump.problem.stopped"]&&!last()[@"result"]&&[last()[@"part"] isEqual:Asked.lastObject]&&fabs([last()[@"at"] doubleValue]-NSDate.date.timeIntervalSince1970)<60);
 // A new launch keeps the manifest and starts nothing; a tap goes on with the first part not kept. Other glasses are refused.
 NSUInteger asked=Asked.count;Dump=Make();[Dump tick];Pump(^BOOL{return NO;});assert(Asked.count==asked&&Dump.started&&Dump.backupDone&&!Dump.running);
 Peer=@"glasses-2";assert([[Dump refusal] isEqual:@"flashDump.problem.other"]);Peer=was;Seed(@[@1,@5]);assert([Dump startWithPersonal:NO]);Idle();assert(!Dump.problem&&Dump.finished&&[Asked.lastObject isEqual:@"1.0"]&&!last());   // a run that ends well leaves none
 // A copy goes on only with the firmware it was started with. Another version, an unknown one and a manifest without one are
 // refused before anything is sent, and nothing is deleted.
 NSURL *img=[Box URLByAppendingPathComponent:@"Library/FlashDump/region-06.img"];NSData *kept=[NSData dataWithContentsOfURL:img];
 Seed(@[@1]);NSDictionary *rows=Manifest()[@"segments"];asked=Asked.count;assert(![Dump refusal]);
 Build=@"build-b";assert([[Dump refusal] isEqual:@"flashDump.problem.changed"]&&![Dump startWithPersonal:NO]&&!Dump.running);Build=nil;assert([[Dump refusal] isEqual:@"flashDump.problem.asking"]&&![Dump startWithPersonal:NO]);Build=@"build-a";
 assert(Asked.count==asked&&!Jobs.count&&[Manifest()[@"segments"] isEqual:rows]&&[[NSData dataWithContentsOfURL:img] isEqual:kept]);
 Seed(@[]);assert(Dump.finished&&!Dump.outdated);NSMutableDictionary *old=Manifest();[old removeObjectForKey:@"build"];NSURL *list=[Box URLByAppendingPathComponent:@"Library/FlashDump/manifest.json"];
 [[NSJSONSerialization dataWithJSONObject:old options:0 error:nil] writeToURL:list atomically:YES];Dump=Make();assert(Dump.outdated&&!Dump.finished&&!Dump.backupDone&&[[Dump refusal] isEqual:@"flashDump.problem.changed"]);
 // Parts of two versions never read as complete, however they came together.
 old[@"build"]=@"build-a";old[@"segments"][@"7.0"][@"build"]=@"build-b";[[NSJSONSerialization dataWithJSONObject:old options:0 error:nil] writeToURL:list atomically:YES];Dump=Make();assert(Dump.outdated&&!Dump.finished&&[[Dump refusal] isEqual:@"flashDump.problem.changed"]);
 old[@"segments"][@"7.0"][@"build"]=@"build-a";[[NSJSONSerialization dataWithJSONObject:old options:0 error:nil] writeToURL:list atomically:YES];Dump=Make();assert(Dump.finished);
 // The same version, but the backup changed since: part 6.0 is read again first, differs, and nothing else is asked for or written.
 Seed(@[@1]);Backup=1;asked=Asked.count;assert([Dump startWithPersonal:NO]);Idle();assert([Dump.problem isEqual:@"flashDump.problem.changed"]&&Dump.outdated&&!Dump.finished&&!Dump.backupDone&&Asked.count==asked+1&&[Asked.lastObject isEqual:@"6.0"]&&!State->open&&!Held);
 assert([Manifest()[@"segments"] isEqual:rows]&&[[NSData dataWithContentsOfURL:img] isEqual:kept]);Backup=0;Dump=Make();assert(Dump.outdated&&![Dump startWithPersonal:NO]&&Asked.count==asked+1);   // it stays refused
 [old removeObjectForKey:@"outdated"];[[NSJSONSerialization dataWithJSONObject:old options:0 error:nil] writeToURL:list atomically:YES];Dump=Make();
 // The first run stops after the first whole segment and tells the time for the rest; a tap goes on, and no later run stops there.
 Fresh();asked=0;Lag=0.5;assert(!Dump.measuredSeconds&&![Dump secondsLeftWithPersonal:YES]&&[Dump startWithPersonal:NO]);Idle();assert(!Dump.problem&&!Dump.finished&&[Asked isEqual:(@[@"0.0",@"6.0"])]&&!State->open&&!State->session&&!Held);
 double left=0,every=0;for(TIOFlashDumpPart *p in plain)if(p.region&&!(p.region==6&&!p.offset))left+=p.length;for(TIOFlashDumpPart *p in all)if(p.region&&!(p.region==6&&!p.offset))every+=p.length;
 assert(Dump.bytesDone==(uint64_t)Dump.measuredBytes&&Dump.bytesTotal==Dump.bytesDone+(uint64_t)left);   // the page shows both amounts: the list of files is in neither
 double per=Dump.measuredSeconds/Dump.measuredBytes;assert(Dump.measuredBytes==TDD_SEGMENT_MAX&&Dump.measuredSeconds>20&&fabs([Dump secondsLeftWithPersonal:NO]-left*per)<1&&fabs([Dump secondsLeftWithPersonal:YES]-every*per)<1);
 Dump=Make();assert(Dump.measuredSeconds>20&&[Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.backupDone;});assert(Dump.running);[Dump cancel];Idle();Lag=0;Fresh();assert(!Dump.measuredSeconds);
 assert([Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.backupDone;});[Dump cancel];Idle();
 // Personal regions: only after the owner confirmed, with the flag.
 assert([Dump startWithPersonal:YES]);Pump(^BOOL{return [Asked.lastObject hasPrefix:@"5."];});assert([Asked.lastObject isEqual:@"5.0!"]);[Dump cancel];Idle();
 // What ends a run while it is open: the app leaves the front, or the wire log starts. The glasses are told, and nothing goes on by itself.
 __block BOOL front=YES,wire=NO;Seed(@[@3]);Dump.allowed=^BOOL{return front;};Dump.recording=^BOOL{return wire;};
 for(int i=0;i<2;i++){Go();Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});assert(State->open);front=i!=0;wire=i==1;[Dump tick];assert(!Dump.running&&[Dump.problem isEqual:i?@"flashDump.problem.recording":@"flashDump.problem.notNow"]);front=YES;wire=NO;Idle();asked=Asked.count;assert(!State->open&&!Held);Now++;[Dump tick];Pump(^BOOL{return NO;});assert(Asked.count==asked);}
 // Two drops in a row switch it off; nothing restarts by itself when the glasses are back; a kept part clears the count.
 Seed(@[@3]);for(unsigned i=1;i<=2;i++){Go();Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});Peer=nil;[Dump tick];assert(!Dump.running);Peer=was;asked=Asked.count;dump_job(State,DUMP_JOB_CANCEL,NULL);[Jobs removeAllObjects];[Later removeAllObjects];for(int k=0;k<400;k++){Now++;[Dump tick];}Pump(^BOOL{return NO;});assert(Asked.count==asked&&Dump.switchedOff==(i==2));}
 assert([Dump.problem isEqual:@"flashDump.problem.dropped2"]&&![Dump startWithPersonal:NO]&&[[Make() refusal] isEqual:@"flashDump.problem.off"]);[Dump switchOn];assert(![Dump refusal]);
 assert([Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});[Dump linkDown];dump_job(State,DUMP_JOB_CANCEL,NULL);[Jobs removeAllObjects];[Later removeAllObjects];assert([Manifest()[@"drops"] isEqual:@1]);assert([Dump startWithPersonal:NO]);Idle();assert([Manifest()[@"drops"] isEqual:@0]&&Dump.finished);
 // A transfer that fails three times is marked and passed over; the backup never is.
 Seed(@[@1]);Go();BadFile=YES;asked=Asked.count-1;Seconds(60);assert(Asked.count>=asked+3&&Asked.count<=asked+6&&Dump.unstable==1&&Dump.finished&&!Dump.problem);BadFile=NO;assert([Dump startWithPersonal:NO]);Idle();assert(!Dump.unstable);
 Seed(@[@0]);Go();BadFile=YES;Seconds(60);BadFile=NO;assert([Dump.problem isEqual:@"flashDump.problem.transfer"]&&!Dump.finished&&!Dump.backupDone);
 // The SHA-256 of a region is of the whole region, whichever part came last: none while a part is missing, and the file's own once it arrived.
 NSString *(^hash)(void)=^NSString *{return Manifest()[@"regions"][@"3"][@"sha256"];};NSString *(^real)(void)=^{NSData *d=[NSData dataWithContentsOfURL:[Box URLByAppendingPathComponent:@"Library/FlashDump/region-03.img"]];unsigned char h[32];CC_SHA256(d.bytes,(CC_LONG)d.length,h);NSMutableString *s=[NSMutableString new];for(int i=0;i<32;i++)[s appendFormat:@"%02x",h[i]];return s;};
 Seed(@[@3]);Lag=0.01;Go();Idle();Lag=0;assert(Dump.measuredSeconds&&!Dump.problem&&!hash());   // the first measured part ends its run
 Go();assert([Asked.lastObject isEqual:@"3.200000"]);BadFile=YES;for(int i=0;i<60&&!Dump.unstable;i++){Now++;dump_tick(State);[Dump tick];Pump(^BOOL{return Dump.unstable==1||(!Jobs.count&&!Later.count);});}BadFile=NO;for(int i=0;i<60&&Dump.running;i++){Seconds(1);Idle();}assert(Dump.finished&&Dump.unstable==1&&!hash());
 assert([Dump startWithPersonal:NO]);Idle();assert(Dump.finished&&!Dump.unstable&&[Asked.lastObject isEqual:@"3.200000"]&&[hash() isEqual:real()]);
 // A phone that fills up during a run: the run stops before the next part is asked for, with its own reason. The same when the
 // region's file cannot grow although the receiver's could: nothing is asked for again.
 __block uint64_t room=64ull<<30;Seed(@[@3]);Dump.room=^NSNumber *{return @(room);};Go();Pump(^BOOL{return [Asked.lastObject isEqual:@"3.200000"];});room=2*TDD_SEGMENT_MAX;asked=Asked.count;Idle();assert([Dump.problem isEqual:@"flashDump.problem.space"]&&Asked.count==asked&&!Dump.finished&&!Dump.unstable&&!State->open&&!Held);
 Seed(@[@3]);Go();Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});asked=Asked.count;NSString *file=[Box URLByAppendingPathComponent:@"Library/FlashDump/region-03.img"].path;assert(!chmod(file.fileSystemRepresentation,0400));Idle();
 assert(!chmod(file.fileSystemRepresentation,0600)&&[Dump.problem isEqual:@"flashDump.problem.save"]&&Asked.count==asked&&!Dump.unstable&&!State->open&&!Held);
 // The free space counts the personal regions from the tap that adds them, not only from the run after it.
 assert([Dump deleteDump]&&[Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.backupDone;});[Dump cancel];Idle();Seed(@[@5,@7,@8]);assert(Dump.finished&&!Dump.personal);uint64_t personal=0;for(TIOFlashDumpPart *p in all)if(tdd_regions[p.region].flags&TDD_RF_PRIVATE)personal+=p.length;asked=Asked.count;
 Dump.room=^NSNumber *{return @((64ull<<20)+personal-1);};assert(![Dump refusal]&&[[Dump refusalWithPersonal:YES] isEqual:@"flashDump.problem.space"]&&![Dump startWithPersonal:YES]&&!Dump.personal&&Asked.count==asked);
 Dump.room=^NSNumber *{return @((64ull<<20)+personal);};assert(![Dump refusalWithPersonal:YES]);
 // A part that arrives as the run ends leaves nothing in the receiver's folder, and stock's own file beside it stays.
 NSFileManager *fm=NSFileManager.defaultManager;NSURL *inbox=[Box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];NSString *stock=@"ffffffffffffffffffffffffffffffff";assert([[NSData dataWithBytes:"stock" length:5] writeToURL:[inbox URLByAppendingPathComponent:stock] atomically:YES]);
 NSArray *(^held)(void)=^{return [fm contentsOfDirectoryAtPath:inbox.path error:nil];};assert([held() isEqual:@[stock]]);
 Seed(@[@1]);Go();Pump(^BOOL{return held().count==2;});assert(held().count==2&&Dump.state==TIOFlashDumpReceiving);[Dump cancel];Idle();assert([held() isEqual:@[stock]]);   // its event came after the stop
 Seed(@[@1]);Go();Pump(^BOOL{return Dump.state==TIOFlashDumpSaving;});assert(held().count==2);[Dump cancel];assert([Dump deleteDump]&&[held() isEqual:@[stock]]);Idle();   // deleted before its row was written
 assert([held() isEqual:@[stock]]&&!Dump.started&&![fm fileExistsAtPath:[Box URLByAppendingPathComponent:@"Library/FlashDump"].path]);
 assert([Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.backupDone;});[Dump cancel];Idle();
 Seed(@[@1]);Go();BadName=YES;Seconds(60);BadName=NO;assert(Dump.unstable==1&&[held() isEqual:@[stock]]);   // its checks failed
 NSMutableDictionary *killed=Manifest();NSString *ours=@"0123456789ABCDEF0123456789ABCDEF";killed[@"received"]=@[ours,@"../other"];assert([[NSData dataWithBytes:"ours" length:4] writeToURL:[inbox URLByAppendingPathComponent:ours] atomically:YES]);
 [[NSJSONSerialization dataWithJSONObject:killed options:0 error:nil] writeToURL:list atomically:YES];Dump=Make();assert([Dump deleteDump]&&[held() isEqual:@[stock]]);   // the app was killed before it was copied
 assert([Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.backupDone;});[Dump cancel];Idle();Seed(@[@0]);
 // Refusals of the glasses, a different table, no answer, a receiver that never asks.
 Gate=TDD_R_HOT;assert([Dump startWithPersonal:NO]);Idle();assert([Dump.problem isEqual:@"flashDump.problem.hot"]);Gate=TDD_R_NO_TEMP;assert([Dump startWithPersonal:NO]);Idle();assert([Dump.problem isEqual:@"flashDump.problem.noTemperature"]);
 // Result 18 stays readable after a new launch and a refusal before the start, changes no state of the copy, and goes when a run starts.
 assert([last()[@"problem"] isEqual:@"flashDump.problem.noTemperature"]&&[last()[@"result"] isEqual:@(TDD_R_NO_TEMP)]&&TDD_R_NO_TEMP==18&&!last()[@"part"]==!Dump.backupDone&&![Manifest().description containsString:Peer]);
 NSDictionary *stored=last();Dump=Make();assert([last() isEqual:stored]&&!Dump.problem&&![Dump refusal]);Peer=nil;assert(![Dump startWithPersonal:NO]);Peer=was;assert([last() isEqual:stored]);
 BOOL done=Dump.finished,backup=Dump.backupDone,stale=Dump.outdated;NSMutableDictionary *bare=Manifest();[bare removeObjectForKey:@"lastStop"];[[NSJSONSerialization dataWithJSONObject:bare options:0 error:nil] writeToURL:list atomically:YES];Dump=Make();assert(Dump.finished==done&&Dump.backupDone==backup&&Dump.outdated==stale&&![Dump refusal]);
 Gate=0;
 OtherTable=YES;assert([Dump startWithPersonal:NO]);Idle();assert([Dump.problem isEqual:@"flashDump.problem.table"]);OtherTable=NO;
 Mute=YES;assert([Dump startWithPersonal:NO]);Seconds(11);assert([Dump.problem isEqual:@"flashDump.problem.noAnswer"]);Mute=NO;
 Deaf=YES;asked=Asked.count;assert([Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});Seconds(400);assert(!Dump.running&&Asked.count==asked+3&&[Dump.problem isEqual:@"flashDump.problem.transfer"]&&!State->open&&!Held);Deaf=NO;
 // The glasses still hold an open segment and answer BUSY: the phone says hello again by itself after 5 s, with no tap and no problem shown.
 Seed(@[@1]);assert([Dump startWithPersonal:NO]);Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});assert(State->open);
 Seed(@[@1]);[Later removeAllObjects];asked=Asked.count;assert([Dump startWithPersonal:NO]);Pump(^BOOL{return NO;});assert(Dump.running&&Dump.state==TIOFlashDumpGreeting&&Asked.count==asked&&!Dump.problem);
 for(int k=0;k<4;k++){Now++;[Dump tick];Pump(^BOOL{return NO;});}assert(Dump.state==TIOFlashDumpGreeting&&Asked.count==asked);
 Now+=1.5;[Dump tick];Idle();assert(Dump.finished&&!Dump.problem&&Asked.count==asked+2);
 Fresh();[NSFileManager.defaultManager removeItemAtURL:Box error:nil];puts("flash-dump: PASS");
}return 0;}
