// The flash dump's phone side against the firmware's own core (firmware/src/dump-v1/dump_core.c, dump_list.c), with a fake
// flash and a fake stock file receiver: offers, chunks, the file named by its MD5, the events. No device.
#undef NDEBUG
#import "../FlashDump.h"
#import "../InstallerMark.h"
#include "../diagnostics.h"
#include "dump_core.h"
#include <assert.h>
#include <sys/stat.h>
#import <CommonCrypto/CommonDigest.h>
static NSTimeInterval Now=1000;static unsigned Gate,Reads,Sends;static BOOL Held,BadFile,BadName,Deaf,Mute,OtherTable;static uint32_t Caps=TD_CAPS_SENT;
static NSString *Peer=@"glasses-1",*Build=@"build-a";static unsigned Backup;   // Backup: changed when the glasses' backup is
static BOOL Chunks;   // the stock receiver tells each chunk (fileShareProgress with its chunkData), as the channel hook hands it on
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
static uint32_t Record[2];static BOOL NorFails;   // the installer record, as two words
bool dump_io_nor(uint32_t at,void *o,size_t n){Reads++;if(NorFails)return false;page(at,o,n);if(at==0x180000)memcpy(o,Record,sizeof Record);return true;}
bool dump_io_volume(const char *p,uint32_t v[4]){(void)p;v[0]=4096;v[1]=v[2]=v[3]=1;return true;}void *dump_io_dir(const char *p){(void)p;return NULL;}
const char *dump_io_dir_next(void *d,bool *f){(void)d;(void)f;return NULL;}void dump_io_dir_end(void *d){(void)d;}bool dump_io_file_bytes(const char *p,uint32_t *n){(void)p;(void)n;return false;}
void dump_io_note(const char *w,const TDDSegment *x,unsigned v){(void)w;(void)x;(void)v;}
unsigned dump_io_shot_gate(void){return TDD_R_BLOCKED;}bool dump_io_screen(TDDScreen *s){(void)s;return false;}bool dump_io_uncovered(void){return false;}void dump_io_build(char o[8]){memset(o,'0',8);}   // no screenshot in this test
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
 (void)n;Sends++;Now+=Lag;if(Deaf)return true;unsigned kind=*p++>>3;uint32_t len=varint(&p);const uint8_t *e=p+len;uint32_t start=0,bytes=0,got=0;
 while(p<e){unsigned k=*p>>3,w=*p&7;p++;uint32_t v=varint(&p);
  if(w==2){NSString *(^s)(void)=^{return [[NSString alloc]initWithBytes:p length:v encoding:NSUTF8StringEncoding];};if(k==1)Uuid=s();else if(kind==1&&k==2)Name=s();else if(kind==1)Md5=s();else{[File replaceBytesInRange:NSMakeRange(start,v) withBytes:p];got=v;}p+=v;}
  else if(kind==1&&k==3)Full=v;else if(kind==4&&k==3)start=v;else if(kind==4&&k==4)bytes=v;}
 if(Chunks&&kind==4){NSMutableDictionary *c=[FileEvent(@"fileShareProgress") mutableCopy];c[@"chunkData"]=[NSMutableData dataWithLength:got];NSDictionary *m=TIOFlashDumpEventForMain(c);
  [Later addObject:^{assert(TIOFlashDumpOwnsFile(m));[Dump fileEvent:m];}];}   // before the end, as the receiver tells them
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
// ---- The installer mark (InstallerMark.m): one part of 512 bytes over the same protocol, beside a copy and without touching it.
static TIOInstallerMark *NewMark(void){
 TIOInstallerMark *m=[[TIOInstallerMark alloc]initWithSandbox:Box];TIOFlashDump *from=Make(),*r=m.reader;r.peer=from.peer;r.allowed=from.allowed;r.caps=from.caps;r.firmware=from.firmware;r.clock=from.clock;r.send=from.send;return m;
}
static NSArray *Inbox(void){return [NSFileManager.defaultManager contentsOfDirectoryAtPath:[Box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"].path error:nil]?:@[];}
static TIOInstallerCopy ReadMark(TIOInstallerMark *m,uint32_t first,uint32_t second){   // one whole reading
 Record[0]=first;Record[1]=second;TIOFlashDump *was=Dump;Dump=m.reader;assert([m read]&&Dump.running&&m.inUse==TIOInstallerCopyNotRead);Idle();assert(!Dump.running&&!State->open&&!State->session&&!Held&&!Inbox().count);Dump=was;return m.inUse;
}
static void Work(void){while(Jobs.count){NSData *d=Jobs[0];[Jobs removeObjectAtIndex:0];TDDJob j={0};if(d.length>1)memcpy(&j,(const char *)d.bytes+1,sizeof j);dump_job(State,*(const uint8_t *)d.bytes,d.length>1?&j:NULL);}}   // the glasses are through with it, the phone has not heard yet
static NSDictionary *Arrived(TIOInstallerMark *m){assert([m read]);Pump(^BOOL{return Inbox().count==1;});Work();[Later removeAllObjects];return FileEvent(@"fileShareSuccess");}   // a reading whose file is there, and the event that tells of it
static uint32_t Le(const uint8_t *p){return p[0]|p[1]<<8|p[2]<<16|(uint32_t)p[3]<<24;}
static void Installer(void){
 const uint32_t A=0xffffffff,B=0x5a5a5a5a;NSString *peer=Peer,*build=Build;NSFileManager *fm=NSFileManager.defaultManager;NSURL *home=[Box URLByAppendingPathComponent:@"Library/FlashDump"];
 // The rule: the second word names the copy, only beside ffffffff; a piece of another length says nothing.
 TIOInstallerCopy (^rule)(uint32_t,uint32_t,NSUInteger)=^(uint32_t x,uint32_t y,NSUInteger n){NSMutableData *d=[NSMutableData dataWithLength:MAX(n,(NSUInteger)8)];memset(d.mutableBytes,0xff,d.length);memcpy(d.mutableBytes,&x,4);memcpy((char *)d.mutableBytes+4,&y,4);d.length=n;return TIOInstallerCopyFromRecord(d);};
 assert(rule(A,A,512)==TIOInstallerCopyA&&rule(A,B,512)==TIOInstallerCopyB&&rule(A,0,512)==TIOInstallerCopyUnclear&&rule(A,0xfffffffe,512)==TIOInstallerCopyUnclear&&rule(A,0x5a5a5aff,512)==TIOInstallerCopyUnclear);
 assert(rule(0,A,512)==TIOInstallerCopyUnclear&&rule(B,B,512)==TIOInstallerCopyUnclear&&rule(0xbe57ec1c,A,512)==TIOInstallerCopyUnclear);
 for(NSNumber *n in @[@0,@8,@511,@513,@1024])assert(rule(A,A,n.unsignedIntegerValue)==TIOInstallerCopyNotRead);assert(TIOInstallerCopyFromRecord(nil)==TIOInstallerCopyNotRead);
 // The three answers, and nothing of it on this phone afterwards: no folder, no manifest, no file of the receiver.
 TIOInstallerMark *m=NewMark();assert(m.inUse==TIOInstallerCopyNotRead&&![m.reader refusal]);
 assert(ReadMark(m,A,A)==TIOInstallerCopyA&&!m.reader.problem&&ReadMark(m,A,B)==TIOInstallerCopyB&&ReadMark(m,A,7)==TIOInstallerCopyUnclear&&ReadMark(m,0,A)==TIOInstallerCopyUnclear&&ReadMark(m,A,A)==TIOInstallerCopyA);
 assert(![fm fileExistsAtPath:home.path]&&!m.reader.started&&!m.reader.files.count&&[Asked isEqual:(@[@"7.180000!",@"7.180000!",@"7.180000!",@"7.180000!",@"7.180000!"])]);
 // The exact requests: hello, the ten table rows, one segment with the flag, the end of the session.
 NSMutableArray<NSData *> *sent=[NSMutableArray new];BOOL (^send)(NSData *)=m.reader.send;m.reader.send=^BOOL(NSData *d){[sent addObject:d];return send(d);};ReadMark(m,A,A);assert(sent.count==13);
 for(unsigned i=0;i<13;i++){
  uint8_t raw[32],want[32]={'T','D','Q','1',1};assert(sent[i].length==74&&!memcmp(sent[i].bytes,"\x08\x01\x10\x7f\x1a\x44TDQ:",10)&&tdd_uncarrier(sent[i].bytes,74,raw,false));
  want[5]=i==0?1:i<11?2:i==11?3:4;if(i&&i<11)want[6]=(uint8_t)(i-1);if(i)memcpy(want+8,raw+8,4);memcpy(want+12,raw+12,4);assert((i==0)==!Le(raw+8)&&(!i||Le(raw+12)>0));
  if(i==11){want[6]=7;want[7]=1;want[18]=0x18;want[21]=2;}uint32_t c=~0u;for(unsigned k=0;k<28;k++){c^=want[k];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}c=~c;memcpy(want+28,&c,4);assert(!memcmp(raw,want,32));
 }
 m.reader.send=send;m.reader.room=^NSNumber *{return @0;};assert(ReadMark(m,A,A)==TIOInstallerCopyA);   // a full phone can read it too
 // What is known goes with the connection: a drop, other glasses, other firmware, an install, a new reading. A build unknown for a while does not count.
 [m linkDown];assert(m.inUse==TIOInstallerCopyNotRead&&!m.reader.problem);
 assert(ReadMark(m,A,A)==TIOInstallerCopyA);[m lost:@"glasses-2"];assert(m.inUse==TIOInstallerCopyA);[m lost:peer];assert(m.inUse==TIOInstallerCopyNotRead&&!m.reader.problem);   // told of one pair; the app may still have others
 assert(ReadMark(m,A,A)==TIOInstallerCopyA);Build=nil;assert(m.inUse==TIOInstallerCopyA);Build=@"build-b";assert(m.inUse==TIOInstallerCopyNotRead);Build=build;assert(m.inUse==TIOInstallerCopyNotRead);
 assert(ReadMark(m,A,A)==TIOInstallerCopyA);Peer=@"glasses-2";assert(m.inUse==TIOInstallerCopyNotRead);Peer=peer;assert(m.inUse==TIOInstallerCopyNotRead);
 assert(ReadMark(m,A,A)==TIOInstallerCopyA);Peer=nil;[m noteGlasses];Peer=peer;assert(m.inUse==TIOInstallerCopyNotRead);
 __block BOOL installing=NO,front=YES;m.reader.installing=^BOOL{return installing;};m.reader.allowed=^BOOL{return front;};
 assert(ReadMark(m,A,A)==TIOInstallerCopyA);installing=YES;assert(m.inUse==TIOInstallerCopyNotRead&&[[m.reader refusal] isEqual:@"flashDump.problem.installing"]&&![m read]);installing=NO;assert(m.inUse==TIOInstallerCopyNotRead);
 assert(ReadMark(m,A,A)==TIOInstallerCopyA);front=NO;assert(![m read]&&m.inUse==TIOInstallerCopyA);front=YES;   // a tap that starts nothing changes nothing
 // Refused by the glasses: the reason, and no answer, also when the last one was A.
 Dump=m.reader;struct{unsigned gate;__unsafe_unretained NSString *why;} no[]={{TDD_R_LOCKED,@"locked"},{TDD_R_EARLY,@"early"},{TDD_R_BATTERY,@"battery"},{TDD_R_HOT,@"hot"},{TDD_R_NO_TEMP,@"noTemperature"},{TDD_R_BLOCKED,@"blocked"}};
 for(unsigned i=0;i<sizeof no/sizeof *no;i++){assert(ReadMark(m,A,A)==TIOInstallerCopyA);Gate=no[i].gate;assert([m read]);Idle();assert(!Dump.running&&m.inUse==TIOInstallerCopyNotRead&&[Dump.problem isEqual:[@"flashDump.problem." stringByAppendingString:no[i].why]]);Gate=0;}
 OtherTable=YES;assert([m read]);Idle();OtherTable=NO;assert([Dump.problem isEqual:@"flashDump.problem.table"]&&m.inUse==TIOInstallerCopyNotRead);
 NorFails=YES;assert([m read]);Idle();NorFails=NO;assert([Dump.problem isEqual:@"flashDump.problem.storage"]&&m.inUse==TIOInstallerCopyNotRead&&!Held);
 // Busy for a minute, no answer, a receiver that never asks.
 assert([m read]);Pump(^BOOL{return State->open!=0;});[m.reader cancel];[Jobs removeAllObjects];[Later removeAllObjects];unsigned sends=Sends;assert([m read]);for(int i=0;i<70&&Dump.running;i++){Now++;[Dump tick];[Jobs removeAllObjects];while(Later.count){dispatch_block_t b=Later[0];[Later removeObjectAtIndex:0];b();}}
 assert([Dump.problem isEqual:@"flashDump.problem.busy"]&&m.inUse==TIOInstallerCopyNotRead&&Sends==sends);dump_job(State,DUMP_JOB_CANCEL,NULL);[Later removeAllObjects];
 Mute=YES;assert([m read]);Seconds(11);Mute=NO;Idle();assert([Dump.problem isEqual:@"flashDump.problem.noAnswer"]&&m.inUse==TIOInstallerCopyNotRead);
 Asked=[NSMutableArray new];Deaf=YES;assert([m read]);Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});Seconds(400);Deaf=NO;Idle();assert([Dump.problem isEqual:@"flashDump.problem.transfer"]&&Asked.count==3&&m.inUse==TIOInstallerCopyNotRead&&!State->open&&!Held);
 // A file that is short, long or of other bytes than its MD5, a name with a lost page or another place, a failed transfer: three tries, no answer, no file left.
 void (^bad)(void (^)(NSMutableDictionary *,NSURL *))=^(void (^spoil)(NSMutableDictionary *,NSURL *)){
  Record[0]=Record[1]=A;Asked=[NSMutableArray new];assert([m read]);
  for(unsigned i=0;i<3;i++){Pump(^BOOL{return Inbox().count==1;});Work();
   assert(Dump.running&&Inbox().count==1);[Later removeAllObjects];NSMutableDictionary *e=[FileEvent(@"fileShareSuccess") mutableCopy];spoil(e,[NSURL fileURLWithPath:e[@"filePath"]]);[Dump fileEvent:e];assert(!Inbox().count&&m.inUse==TIOInstallerCopyNotRead);}
  Idle();assert([Dump.problem isEqual:@"flashDump.problem.transfer"]&&Asked.count==3&&m.inUse==TIOInstallerCopyNotRead&&!State->open&&!Held);
 };
 for(NSNumber *n in @[@8,@511,@513,@2048])bad(^(NSMutableDictionary *e,NSURL *u){NSMutableData *d=[NSMutableData dataWithLength:n.unsignedIntegerValue];memset(d.mutableBytes,0xff,d.length);unsigned char h[16];CC_MD5(d.bytes,(CC_LONG)d.length,h);NSMutableString *s=[NSMutableString new];for(int i=0;i<16;i++)[s appendFormat:@"%02X",h[i]];
  NSURL *to=[u.URLByDeletingLastPathComponent URLByAppendingPathComponent:s];[fm removeItemAtURL:u error:nil];assert([d writeToURL:to atomically:NO]);e[@"filePath"]=to.path;});   // of another length, with its own right MD5
 bad(^(NSMutableDictionary *e,NSURL *u){NSMutableData *d=[NSMutableData dataWithContentsOfURL:u];((uint8_t *)d.mutableBytes)[300]^=1;assert([d writeToURL:u atomically:NO]);});
 bad(^(NSMutableDictionary *e,NSURL *u){e[@"fileName"]=[e[@"fileName"] stringByReplacingOccurrencesOfString:@".u0." withString:@".u1.p0."];assert(TIOFlashDumpName(e[@"fileName"])&&[TIOFlashDumpName(e[@"fileName"])[@"lost"] isEqual:@1]);});
 bad(^(NSMutableDictionary *e,NSURL *u){e[@"fileName"]=[e[@"fileName"] stringByReplacingOccurrencesOfString:@".180000." withString:@".188000."];assert(TIOFlashDumpName(e[@"fileName"]));});
 BadFile=YES;assert([m read]);Seconds(60);BadFile=NO;Idle();assert([Dump.problem isEqual:@"flashDump.problem.transfer"]&&m.inUse==TIOInstallerCopyNotRead);
 // What ends it half-way: a drop, an install, the app leaving the screen, Stop. The file that still comes is removed and gives no answer.
 for(int i=0;i<4;i++){
  Record[0]=Record[1]=A;assert([m read]);Pump(^BOOL{return Inbox().count==1;});assert(Dump.running);installing=i==1;front=i!=2;if(i==0)[m linkDown];else if(i==3)[Dump cancel];else [Dump tick];installing=NO;front=YES;
  assert(!Dump.running&&[Dump.problem isEqual:(@[@"flashDump.problem.dropped",@"flashDump.problem.installing",@"flashDump.problem.notNow",@"flashDump.problem.stopped"][i])]&&!Dump.switchedOff);Idle();assert(!Inbox().count&&m.inUse==TIOInstallerCopyNotRead);
 }
 for(int i=0;i<3;i++){assert([m read]);[m linkDown];assert(![Dump refusal]);[Jobs removeAllObjects];[Later removeAllObjects];}   // drops are not counted here
 // A running reading takes only what is its own. An old file says A, the record now says B: the old one is removed in every state, and the answer is B.
 NSDictionary *old,*mine;NSData *bytes;NSMutableDictionary *other;
 for(TIOFlashDumpState s=TIOFlashDumpGreeting;s<=TIOFlashDumpReceiving;s++){
  Record[1]=A;old=Arrived(m);bytes=[NSData dataWithContentsOfFile:old[@"filePath"]];[Dump cancel];Work();[Later removeAllObjects];
  Record[1]=B;Asked=[NSMutableArray new];assert([m read]);Pump(^BOOL{return Dump.state>=s;});assert(Dump.state==s&&[bytes writeToFile:old[@"filePath"] atomically:YES]);
  [Dump fileEvent:old];assert(Dump.running&&m.inUse==TIOInstallerCopyNotRead&&![fm fileExistsAtPath:old[@"filePath"]]);other=[old mutableCopy];other[@"eventType"]=@"fileShareFailed";[Dump fileEvent:other];assert(Dump.running);
  Idle();assert(m.inUse==TIOInstallerCopyB&&Asked.count==1&&!Inbox().count);
 }
 // The first try's file during the second try; and an event that is told twice.
 Record[1]=A;old=Arrived(m);bytes=[NSData dataWithContentsOfFile:old[@"filePath"]];other=[old mutableCopy];other[@"eventType"]=@"fileShareFailed";Record[1]=B;[Dump fileEvent:other];assert(Dump.state==TIOFlashDumpAsking&&[bytes writeToFile:old[@"filePath"] atomically:YES]);
 [Dump fileEvent:old];assert(Dump.running&&m.inUse==TIOInstallerCopyNotRead&&!Inbox().count);Idle();assert(m.inUse==TIOInstallerCopyB);
 Record[1]=A;old=Arrived(m);for(int i=0;i<2;i++){[Dump fileEvent:old];assert(!Dump.running&&m.inUse==TIOInstallerCopyA);}Idle();
 // The end of a part, told by other glasses or of another session; a file of other glasses.
 __block TDDCommand q;m.reader.send=^BOOL(NSData *d){uint8_t raw[32];assert(tdd_uncarrier(d.bytes,d.length,raw,false)&&tdq_decode(raw,32,&q));return send(d);};
 assert([m read]);Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});
 for(int i=0;i<2;i++){TDDReply r={.op=TDD_OP_END,.result=TDD_R_STORAGE,.region=7,.session=i?q.session^1:q.session,.sequence=q.sequence};uint8_t raw[32],out[74];tdr_encode(raw,&r);tdd_carrier(out,raw,true);
  [Dump consume:@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":i?peer:@"glasses-2",@"payload":[NSData dataWithBytes:out length:74]}}];assert(Dump.running);}
 Idle();assert(m.inUse==TIOInstallerCopyA);m.reader.send=send;Asked=[NSMutableArray new];mine=Arrived(m);bytes=[NSData dataWithContentsOfFile:mine[@"filePath"]];other=[mine mutableCopy];other[@"device"]=@{@"id":@"glasses-2"};
 [Dump fileEvent:other];assert(Dump.running&&m.inUse==TIOInstallerCopyNotRead&&!Inbox().count&&[bytes writeToFile:mine[@"filePath"] atomically:YES]);[Dump fileEvent:mine];assert(m.inUse==TIOInstallerCopyA&&Asked.count==1);Idle();
 // A reading ends when its own glasses are lost, not when others are.
 mine=Arrived(m);[m lost:@"glasses-2"];assert(Dump.running);[m lost:peer];assert(!Dump.running&&[Dump.problem isEqual:@"flashDump.problem.dropped"]);[Dump fileEvent:mine];Idle();assert(m.inUse==TIOInstallerCopyNotRead&&!Inbox().count);
 // Beside a copy: one at a time, and the copy keeps its state, its manifest and its drops.
 Asked=[NSMutableArray new];TIOFlashDump *copy=Make();copy.other=^NSString *{return m.reader.running?@"mark":nil;};m.reader.other=^NSString *{return copy.running?@"copy":nil;};
 Dump=copy;assert([copy startWithPersonal:NO]);Pump(^BOOL{return copy.backupDone;});assert([[m.reader refusal] isEqual:@"copy"]&&![m read]&&copy.running);[copy cancel];Idle();
 NSDictionary *kept=Manifest();NSURL *list=[home URLByAppendingPathComponent:@"manifest.json"];NSData *file=[NSData dataWithContentsOfURL:list];NSUInteger before=Asked.count;assert(kept&&file&&!copy.finished);
 Dump=m.reader;Record[0]=A;Record[1]=B;assert([m read]&&[[copy refusal] isEqual:@"mark"]&&[[copy refusalForNewCopy] isEqual:@"mark"]&&![copy startWithPersonal:NO]);Idle();assert(m.inUse==TIOInstallerCopyB&&![copy refusal]&&[[NSData dataWithContentsOfURL:list] isEqual:file]&&copy.backupDone&&!copy.running);
 assert([m read]);Pump(^BOOL{return Dump.state==TIOFlashDumpReceiving;});[m linkDown];Idle();assert([[NSData dataWithContentsOfURL:list] isEqual:file]&&!copy.switchedOff&&[copy.problem isEqual:@"flashDump.problem.stopped"]);
 NSString *late=@"0123456789ABCDEF0123456789ABCDEF";NSURL *inbox=[Box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];for(TIOFlashDump *to in @[copy,m.reader]){assert([[NSData dataWithBytes:"late" length:4] writeToURL:[inbox URLByAppendingPathComponent:late] atomically:YES]);
  [to fileEvent:@{@"eventType":@"fileShareSuccess",@"role":@"receiver",@"taskId":@"74696f64756d70310000000100000002",@"device":@{@"id":Peer},@"fileName":@"tio-dump1.00000001.00000002.7.180000.200.c0.u0.bin",@"filePath":[inbox URLByAppendingPathComponent:late].path}];assert(!Inbox().count);}
 Dump=copy;assert([copy startWithPersonal:NO]);Pump(^BOOL{return !copy.running||Asked.count>before+4;});assert(copy.running&&[[Asked subarrayWithRange:NSMakeRange(before,4)] isEqual:(@[@"7.180000!",@"7.180000!",@"6.0",@"1.0"])]);[copy cancel];Idle();assert([Manifest()[@"segments"] count]>[kept[@"segments"] count]);
 // A copy that is out of date or switched off after two drops does not stand in the way, and stays what it is.
 for(int i=0;i<2;i++){NSMutableDictionary *d=Manifest();d[i?@"drops":@"outdated"]=i?@2:@YES;if(i)[d removeObjectForKey:@"outdated"];assert([[NSJSONSerialization dataWithJSONObject:d options:0 error:nil] writeToURL:list atomically:YES]);file=[NSData dataWithContentsOfURL:list];
  copy=Make();copy.other=^NSString *{return m.reader.running?@"mark":nil;};m.reader.other=^NSString *{return copy.running?@"copy":nil;};assert(i?copy.switchedOff:copy.outdated);assert(ReadMark(m,A,A)==TIOInstallerCopyA&&[[NSData dataWithContentsOfURL:list] isEqual:file]&&(i?copy.switchedOff:copy.outdated));}
 assert([copy deleteDump]);
}
// ---- The amount the page shows (bytesShown) moves with the part that arrives, from that part's own progress events, and is
// nothing but a number for the page.
@interface TypedData:NSObject   // Flutter's typed data: the stock plugin's chunkData
@property(nonatomic,copy) NSData *data;
@end
@implementation TypedData
@end
static NSDictionary *Progress(NSString *task,NSString *role,NSString *device,id chunk){   // as TIOFlashDumpConsumeFile hands it to the main queue
 NSMutableDictionary *e=[@{@"eventType":@"fileShareProgress",@"role":role,@"taskId":task,@"device":@{@"id":device},@"progress":@50} mutableCopy];if(chunk)e[@"chunkData"]=chunk;
 return TIOFlashDumpEventForMain(e);
}
static NSData *Bytes(NSUInteger n){return [NSMutableData dataWithLength:n];}
static NSDictionary *Percent(NSString *task,NSString *role,NSString *device,id progress){   // An event without chunkData, as RayNeo AI 1.0.37 may send it
 NSMutableDictionary *e=[@{@"eventType":@"fileShareProgress",@"role":role,@"taskId":task,@"device":@{@"id":device}} mutableCopy];if(progress)e[@"progress"]=progress;
 return TIOFlashDumpEventForMain(e);
}
static void Open(void){Seed(@[@3]);Go();Uuid=nil;Pump(^BOOL{return Uuid&&Dump.state==TIOFlashDumpReceiving;});[Jobs removeAllObjects];[Later removeAllObjects];assert(Uuid&&Dump.state==TIOFlashDumpReceiving);}   // part 3.0 is open; the glasses wait
static void Close(void){if(Dump.running)[Dump cancel];dump_job(State,DUMP_JOB_CANCEL,NULL);Idle();assert(!Dump.running&&!State->open&&!Jobs.count&&!Later.count);}   // the glasses' part ends too
static void Shown(void){
 NSURL *list=[Box URLByAppendingPathComponent:@"Library/FlashDump/manifest.json"];unsigned parts=0;uint32_t length=0;
 for(TIOFlashDumpPart *p in TIOFlashDumpPlan(NO))if(p.region==3){parts++;if(!p.offset)length=p.length;}assert(parts==5&&length==TDD_SEGMENT_MAX);
 // The event the main queue gets: no bytes, their count from NSData or typed data, none from anything else; a count sent along is dropped.
 TypedData *typed=[TypedData new];typed.data=Bytes(1000);NSDictionary *m=Progress(@"t",@"receiver",Peer,typed);assert(!m[@"chunkData"]&&[m[TIOFlashDumpChunkBytesKey] isEqual:@1000]);
 for(id chunk in @[Bytes(0),@[@1,@2],@"abc",[NSNull null]])assert(!Progress(@"t",@"receiver",Peer,chunk)[TIOFlashDumpChunkBytesKey]);
 NSMutableDictionary *sent=[@{@"eventType":@"fileShareProgress",@"taskId":@"t",TIOFlashDumpChunkBytesKey:@99999} mutableCopy];assert(!TIOFlashDumpEventForMain(sent)[TIOFlashDumpChunkBytesKey]);
 // An open part: its own events move the amount by their bytes, and the part is named. Nothing tells the page per chunk; the tick does, once.
 Open();__block unsigned tells=0;Dump.changed=^{tells++;};uint64_t done=Dump.bytesDone;NSData *manifest=[NSData dataWithContentsOfURL:list];double left=[Dump secondsLeftWithPersonal:NO];
 assert(Dump.bytesShown==done&&Dump.currentRegion==3&&Dump.partNumber==1&&Dump.partCount==parts);
 for(int i=0;i<10;i++)[Dump fileEvent:Progress(Uuid,@"receiver",Peer,Bytes(40960))];[Dump fileEvent:Progress(Uuid,@"receiver",Peer,typed)];
 printf("shown after 10 chunks and 1000 bytes: done %llu shown %llu tells %u\n",(unsigned long long)Dump.bytesDone,(unsigned long long)Dump.bytesShown,tells);
 assert(Dump.bytesShown==done+409600+1000&&Dump.bytesDone==done&&!tells);
 Now++;[Dump tick];assert(tells==1);Now++;[Dump tick];assert(tells==1);   // one redraw, and none while nothing moved
 // Not of this part: another transfer, the sender's side, other glasses, a stock file; an event without a chunk, or with a count sent along.
 NSString *own=[[Uuid stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString],*other=[[own substringToIndex:31] stringByAppendingString:[own hasSuffix:@"0"]?@"1":@"0"];
 for(NSDictionary *e in @[Progress(other,@"receiver",Peer,Bytes(40960)),Progress(Uuid,@"sender",Peer,Bytes(40960)),Progress(Uuid,@"receiver",@"glasses-2",Bytes(40960)),
   Progress(@"0123456789abcdef0123456789abcdef",@"receiver",Peer,Bytes(40960)),Percent(Uuid,@"receiver",Peer,nil),TIOFlashDumpEventForMain(sent),
   Percent(other,@"receiver",Peer,@90),Percent(Uuid,@"sender",Peer,@90),Percent(Uuid,@"receiver",@"glasses-2",@90)])[Dump fileEvent:e];
 assert(Dump.bytesShown==done+410600&&Dump.running);
 // Without chunkData the integer progress (received bytes times 100 over the file's size) moves the amount to that share of the
 // part, never back; a lower one, zero, a negative one or no number leaves it.
 [Dump fileEvent:Percent(Uuid,@"receiver",Peer,@50)];assert(Dump.bytesShown==done+length/2);
 for(id low in @[@10,@0,@-5,@"75",[NSNull null],@(NAN)])[Dump fileEvent:Percent(Uuid,@"receiver",Peer,low)];assert(Dump.bytesShown==done+length/2);
 [Dump fileEvent:Percent(Uuid,@"receiver",Peer,@75)];assert(Dump.bytesShown==done+length*3/4);
 [Dump fileEvent:Percent(Uuid,@"receiver",Peer,@250)];assert(Dump.bytesShown==done+length);   // counted twice: at most the part
 Close();Open();Dump.changed=^{tells++;};assert(Dump.bytesShown==done);manifest=[NSData dataWithContentsOfURL:list];left=[Dump secondsLeftWithPersonal:NO];   // a new run of the same part
 // At most the part's length: the receiver counts a piece sent twice again.
 [Dump fileEvent:Progress(Uuid,@"receiver",Peer,Bytes(3*TDD_SEGMENT_MAX))];assert(Dump.bytesShown==done+length);
 // None of it is kept: the manifest, what is done, the time left, the part's row.
 assert([[NSData dataWithContentsOfURL:list] isEqual:manifest]&&Dump.bytesDone==done&&[Dump secondsLeftWithPersonal:NO]==left&&!Manifest()[@"segments"][@"3.0"]&&!Dump.finished);
 // Asked for again (a failed transfer): back to what is done, and the failed try's events count no more.
 NSDictionary *failed=@{@"eventType":@"fileShareFailed",@"role":@"receiver",@"taskId":Uuid,@"device":@{@"id":Peer}};
 [Dump fileEvent:failed];assert(Dump.running&&Dump.state==TIOFlashDumpAsking&&Dump.bytesShown==done&&Dump.partNumber==1);
 [Dump fileEvent:Progress(Uuid,@"receiver",Peer,Bytes(40960))];assert(Dump.bytesShown==done);Close();Dump.changed=nil;
 // Stopped, or the glasses gone: what is done, and the part is asked for again in the next run.
 for(int i=0;i<2;i++){Open();[Dump fileEvent:Progress(Uuid,@"receiver",Peer,Bytes(81920))];assert(Dump.bytesShown==done+81920);if(i)[Dump linkDown];else [Dump cancel];
  assert(!Dump.running&&Dump.bytesShown==Dump.bytesDone&&Dump.bytesDone==done&&!Manifest()[@"segments"][@"3.0"]&&!Dump.partCount);Close();}
 // A whole region with every chunk told: the amount climbs within each part, stands at its end while it is saved, and the next part
 // starts from what is done. What is saved is what a run without progress events saves.
 NSMutableDictionary *(^rows)(void)=^{NSMutableDictionary *r=[NSMutableDictionary new];for(NSString *k in Manifest()[@"segments"]){NSMutableDictionary *v=[Manifest()[@"segments"][k] mutableCopy];[v removeObjectForKey:@"at"];r[k]=v;}return r;};
 Seed(@[@3]);assert([Dump startWithPersonal:NO]);Idle();NSDictionary *plain=rows(),*hash=Manifest()[@"regions"][@"3"];NSData *image=[NSData dataWithContentsOfURL:[Box URLByAppendingPathComponent:@"Library/FlashDump/region-03.img"]];assert(Dump.finished&&plain[@"3.800000"]&&hash);
 Seed(@[@3]);Chunks=YES;Go();uint64_t seen=0,top=0;BOOL moved=NO;
 for(unsigned k=0;k<parts;k++){
  NSString *key=[NSString stringWithFormat:@"3.%x",k*TDD_SEGMENT_MAX];uint64_t base=Dump.bytesDone;
  Pump(^BOOL{return Dump.bytesShown>Dump.bytesDone||Dump.state==TIOFlashDumpSaving;});assert(Dump.partNumber==k+1&&[Asked.lastObject isEqual:key]);
  seen=Dump.bytesShown;moved=moved||(seen>base&&seen<base+length);
  Pump(^BOOL{return Dump.state==TIOFlashDumpSaving;});top=Dump.bytesShown;assert(top==base+length&&Dump.bytesDone==base);   // saving: at the part's end, not yet kept
  if(k+1<parts){Pump(^BOOL{return Dump.state==TIOFlashDumpAsking||!Dump.running;});assert(Dump.running&&Dump.bytesDone==base+length&&Dump.bytesShown==Dump.bytesDone&&Dump.partNumber==k+2);}
 }
 Idle();Chunks=NO;assert(moved&&Dump.finished&&!Dump.running&&Dump.bytesShown==Dump.bytesDone&&[rows() isEqual:plain]&&[Manifest()[@"regions"][@"3"] isEqual:hash]&&[[NSData dataWithContentsOfURL:[Box URLByAppendingPathComponent:@"Library/FlashDump/region-03.img"]] isEqual:image]);
 printf("shown: a part moves within itself (%llu), saves at its end (%llu); rows and region file as without progress events\n",(unsigned long long)seen,(unsigned long long)top);
}
int main(void){@autoreleasepool{
 Box=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];[NSFileManager.defaultManager createDirectoryAtURL:Box withIntermediateDirectories:YES attributes:nil error:nil];Box=Box.URLByResolvingSymlinksInPath;
 Jobs=[NSMutableArray new];Later=[NSMutableArray new];Asked=[NSMutableArray new];Dump=Make();
 Installer();free(State);State=NULL;[Jobs removeAllObjects];[Later removeAllObjects];[Asked removeAllObjects];Dump=Make();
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
 // A backup refresh running or stalled refuses with its own reason, before any send; every other state (and none) is no reason.
 for(int state=-1;state<=TD_RF_REFUSED;state++){Dump.backupRefresh=^int{return state;};BOOL busy=state==TD_RF_RUNNING||state==TD_RF_STALLED;
  assert(busy?[[Dump refusal] isEqual:@"flashDump.problem.backupRefresh"]&&![Dump startWithPersonal:NO]&&!Asked.count&&!Dump.started:![Dump refusal]);}
 Dump.backupRefresh=^int{return -1;};assert(!State&&!Dump.started&&![Dump refusal]);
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
 // Personal regions: only after the user confirmed, with the flag.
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
 // A folder that can't be removed: the copy stays listed, unfinished, so it can be deleted again; one with the personal regions stays one.
 NSString *folder=[Box URLByAppendingPathComponent:@"Library/FlashDump"].path;uint64_t sizes[2];NSNumber *(^tight)(void)=Dump.room;Dump.room=^NSNumber *{return @(64ull<<30);};
 for(int with=0;with<2;with++){
  assert([Dump startWithPersonal:with]);Pump(^BOOL{return Dump.backupDone;});[Dump cancel];Idle();assert(Dump.backupDone&&Dump.personal==with&&!chmod(folder.fileSystemRepresentation,0500));
  assert(![Dump deleteDump]&&Dump.started&&!Dump.backupDone&&!Dump.finished&&Dump.personal==with&&Dump.files.count);sizes[with]=Dump.bytesTotal;
  assert(!chmod(folder.fileSystemRepresentation,0700)&&[Dump deleteDump]&&!Dump.started&&!Dump.personal&&![fm fileExistsAtPath:folder]);
 }
 Dump.room=tight;assert(sizes[1]>sizes[0]);   // the plan goes with it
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
 Shown();
 Fresh();[NSFileManager.defaultManager removeItemAtURL:Box error:nil];puts("flash-dump: PASS");
}return 0;}
