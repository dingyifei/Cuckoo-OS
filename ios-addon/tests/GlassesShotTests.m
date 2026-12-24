// The screenshot's phone side (GlassesShot.m) against the firmware's own core (firmware/src/dump-v1/dump_core.c, dump_shot.c), with a made-up
// display, a fake stock file receiver and a clock of this test's own. No device. What it holds:
// - the picture: every pixel of the PNG, for both eyes and all 16 greys; the three files, their rights, no backup, the received file gone;
// - a try that failed, for every reason there is: nothing kept, last.json says so, and an earlier picture stays what it was;
// - nothing is sent without a tap, before the 5 seconds are over, or to firmware without the bit;
// - a file that is short, long, damaged, of another eye, name, session or pair is never shown;
// - the end of an answer that came too late, the 24 hours, and a folder in which something is missing or changed.
#undef NDEBUG
#import "../GlassesShot.h"
#import "../FlashDump.h"
#import "../TIOLanguage.h"
#include "../diagnostics.h"
#include "dump_core.h"
#include <sys/stat.h>
#import <CommonCrypto/CommonDigest.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)
#include "../../firmware/tests/dump_shot_fakes.inc"
static NSString *const Peer=@"glasses-1";
static NSTimeInterval Now;static double Wall;static NSString *Here;static uint32_t Caps;static BOOL Front,Installing,Copying,NoSend;static int Big;
static NSURL *Box;static TIOGlassesShot *Shot;static TDDState *State;static NSMutableArray<NSData *> *Jobs,*Sent;static NSMutableArray<dispatch_block_t> *Later;static NSMutableArray<NSDictionary *> *Ended;
// ---- the glasses
uint32_t dump_io_ms(void){return (uint32_t)(Now*1000);}uint32_t dump_io_random(void){return arc4random();}
void *dump_io_alloc(size_t a,size_t n){void *p;CHECK(!posix_memalign(&p,a<8?8:a,n));return p;}void dump_io_free(void *p){free(p);}
void *dump_io_big(size_t n){Big++;return malloc(n);}void dump_io_big_free(void *p){Big--;free(p);}
unsigned dump_io_gate(void){return 0;}void dump_io_fast(bool on){(void)on;}bool dump_io_hold(bool t){(void)t;return true;}
bool dump_io_post(uint8_t code,const TDDJob *j){NSMutableData *d=[NSMutableData dataWithBytes:&code length:1];if(j)[d appendBytes:j length:sizeof *j];[Jobs addObject:d];return true;}
void *dump_io_nand(void){return NULL;}unsigned dump_io_nand_page(void *n,unsigned b,unsigned p,bool l,uint8_t *o){(void)n;(void)b;(void)p;(void)l;(void)o;return DUMP_PAGE_LOST;}
bool dump_io_nand_bad(void *n,unsigned b){(void)n;(void)b;return true;}unsigned dump_io_nand_map(void *n,unsigned b){(void)n;return b;}bool dump_io_nor(uint32_t at,void *o,size_t n){(void)at;(void)o;(void)n;return false;}
bool dump_io_volume(const char *p,uint32_t v[4]){(void)p;(void)v;return false;}void *dump_io_dir(const char *p){(void)p;return NULL;}
const char *dump_io_dir_next(void *d,bool *f){(void)d;(void)f;return NULL;}void dump_io_dir_end(void *d){(void)d;}bool dump_io_file_bytes(const char *p,uint32_t *n){(void)p;(void)n;return false;}
void dump_io_note(const char *w,const TDDSegment *x,unsigned v){(void)w;(void)x;(void)v;}
static NSDictionary *Message(const TDDReply *r,NSString *from){uint8_t raw[32],out[74];tdr_encode(raw,r);NSData *d=[NSData dataWithBytes:out length:tdd_carrier(out,raw,true)];return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":from,@"payload":d}};}
void dump_io_reply(const TDDReply *r){NSDictionary *m=Message(r,Peer);BOOL ours=r->op==TDD_OP_SHOT||r->op==TDD_OP_END;[Later addObject:^{CHECK(TIOGlassesShotIsReply(m)==ours&&[Shot consume:m]==ours);}];}
// ---- the stock receiver: asks for the pieces and puts the file under its MD5. Change alters the file, or the event that tells of it.
static NSString *Name,*Md5,*Uuid;static NSMutableData *File;static uint32_t Full;static void (^Change)(NSMutableData *file,NSMutableDictionary *event);static BOOL Cut,Early;static NSDictionary *Last;
static NSURL *Inbox(void){return [Box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];}
static NSArray *Received(void){return [NSFileManager.defaultManager contentsOfDirectoryAtPath:Inbox().path error:nil]?:@[];}
static uint32_t varint(const uint8_t **p){uint32_t v=0;unsigned s=0;while(**p&128){v|=(uint32_t)(*(*p)++&127)<<s;s+=7;}return v|(uint32_t)*(*p)++<<s;}
static NSString *MD5(NSData *d){unsigned char h[16];CC_MD5(d.bytes,(CC_LONG)d.length,h);NSMutableString *s=[NSMutableString new];for(int i=0;i<16;i++)[s appendFormat:@"%02x",h[i]];return s;}
static NSMutableDictionary *FileEvent(NSString *type){return [@{@"eventType":type,@"role":@"receiver",@"taskId":Uuid,@"fileName":Name,@"device":@{@"id":Peer}} mutableCopy];}
static void Tell(NSDictionary *e){[Later addObject:^{CHECK(TIOGlassesShotOwnsFile(e)&&TIOFlashDumpOwnsFile(e));[Shot fileEvent:e];}];}
static void Want(uint32_t at){TDDJob j={.offset=at,.length=MIN(40960u,Full-at)};strlcpy(j.uuid,Uuid.UTF8String,sizeof j.uuid);dump_io_post(DUMP_JOB_CHUNK,&j);}
static NSDictionary *Put(NSData *bytes,NSString *name,NSMutableDictionary *e){   // a finished file in the receiver's folder, and its event
 CHECK([NSFileManager.defaultManager createDirectoryAtURL:Inbox() withIntermediateDirectories:YES attributes:nil error:nil]);NSURL *u=[Inbox() URLByAppendingPathComponent:name];CHECK([bytes writeToURL:u atomically:NO]);e[@"filePath"]=u.path;return e;
}
bool dump_io_send(const uint8_t *p,size_t n){
 (void)n;unsigned kind=*p++>>3;uint32_t len=varint(&p);const uint8_t *e=p+len;uint32_t start=0,bytes=0;
 while(p<e){unsigned k=*p>>3,w=*p&7;p++;uint32_t v=varint(&p);
  if(w==2){NSString *(^s)(void)=^{return [[NSString alloc]initWithBytes:p length:v encoding:NSUTF8StringEncoding];};if(k==1)Uuid=s();else if(kind==1&&k==2)Name=s();else if(kind==1)Md5=s();else [File replaceBytesInRange:NSMakeRange(start,v) withBytes:p];p+=v;}
  else if(kind==1&&k==3)Full=v;else if(kind==4&&k==3)start=v;else if(kind==4&&k==4)bytes=v;}
 if(kind==1){File=[NSMutableData dataWithLength:Full];Tell(FileEvent(@"fileShareStart"));if(!Cut)Want(0);return true;}
 Tell(FileEvent(@"fileShareProgress"));if(start+bytes<Full){Want(start+bytes);return true;}
 CHECK([MD5(File) isEqual:Md5.lowercaseString]);NSMutableDictionary *done=FileEvent(@"fileShareSuccess");NSMutableData *file=[File mutableCopy];if(Change)Change(file,done);
 Last=Put(file,done[@"md5"]?:Md5,done);Tell(Last);TDDJob j={0};strlcpy(j.uuid,Uuid.UTF8String,sizeof j.uuid);dump_io_post(DUMP_JOB_STATE,&j);return true;
}
// ---- driving it
static NSURL *Home(void){return [Box URLByAppendingPathComponent:@"Library/Screenshot"];}
static NSURL *In(NSString *name){return [Home() URLByAppendingPathComponent:name];}
static NSMutableDictionary *Record(void){NSData *d=[NSData dataWithContentsOfURL:In(@"last.json")];return d?[NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil]:nil;}
static void Write(NSDictionary *m){CHECK([[NSJSONSerialization dataWithJSONObject:m options:0 error:nil] writeToURL:In(@"last.json") atomically:YES]);}
static NSArray *Files(void){return [[NSFileManager.defaultManager contentsOfDirectoryAtPath:Home().path error:nil] sortedArrayUsingSelector:@selector(compare:)]?:@[];}
static NSArray *All(void){return @[@"last.bin",@"last.json",@"last.png"];}
static TIOGlassesShot *Make(void){
 TIOGlassesShot *s=[[TIOGlassesShot alloc]initWithDirectory:Home() sandbox:Box];s.peer=^{return Here;};s.allowed=^BOOL{return Front;};s.installing=^BOOL{return Installing;};s.copying=^BOOL{return Copying;};s.caps=^uint32_t{return Caps;};
 s.clock=^{return Now;};s.wall=^{return [NSDate dateWithTimeIntervalSince1970:Wall];};s.ended=^(NSDictionary *f){[Ended addObject:f];};
 s.send=^BOOL(NSData *b,NSString *to){
  uint8_t raw[32];TDDCommand q;TDDReply r;CHECK([to isEqual:Peer]&&b.length==74&&tdd_uncarrier(b.bytes,74,raw,false)&&tdq_decode(raw,32,&q));if(NoSend)return NO;[Sent addObject:b];if(dump_command(&State,&q,&r))dump_io_reply(&r);return YES;};
 return s;
}
static TDDCommand Asked(void){uint8_t raw[32];TDDCommand q;CHECK(Sent.count&&tdd_uncarrier(Sent.lastObject.bytes,74,raw,false)&&tdq_decode(raw,32,&q));return q;}
static void Settle(void){
 while(Jobs.count||Later.count){
  if(Jobs.count){NSData *d=Jobs[0];[Jobs removeObjectAtIndex:0];TDDJob j={0};if(d.length>1)memcpy(&j,(const char *)d.bytes+1,sizeof j);dump_job(State,*(const uint8_t *)d.bytes,d.length>1?&j:NULL);if(Early)continue;}   // Early: the file overtakes the answer
  if(Later.count){dispatch_block_t b=Early&&Later.count>1?Later.lastObject:Later[0];if(Early&&Later.count>1)[Later removeLastObject];else [Later removeObjectAtIndex:0];b();}
 }
}
static void Pass(double seconds){for(int i=0;i<seconds*4;i++){Now+=0.25;Wall+=0.25;dump_tick(State);[Shot tick];Settle();}}
static void Finish(void){Settle();for(int i=0;i<400&&Shot.running;i++)Pass(0.25);CHECK(!Shot.running);}
static void Reset(void){
 show_reset();Now+=1000;Wall+=1000;if(State)for(int i=0;i<200;i++){Now+=1;dump_tick(State);Jobs.count?Settle():(void)0;}CHECK(!State||!State->open);CHECK(!Big);
 Here=Peer;Caps=TD_CAPS_SENT;Front=YES;Installing=Copying=NoSend=Cut=Early=NO;Change=nil;Jobs=[NSMutableArray new];Later=[NSMutableArray new];Sent=[NSMutableArray new];Ended=[NSMutableArray new];
 [NSFileManager.defaultManager removeItemAtURL:Inbox() error:nil];
}
static NSData *Grey(NSData *png){   // the PNG as another program reads it: one byte per pixel
 CGImageSourceRef s=CGImageSourceCreateWithData((__bridge CFDataRef)png,NULL);CHECK(s);CGImageRef i=CGImageSourceCreateImageAtIndex(s,0,NULL);
 CHECK(i&&CGImageGetWidth(i)==540&&CGImageGetHeight(i)==220&&CGImageGetBitsPerPixel(i)==8&&CGImageGetBitsPerComponent(i)==8);
 CFDataRef d=CGDataProviderCopyData(CGImageGetDataProvider(i));size_t row=CGImageGetBytesPerRow(i);NSMutableData *out=[NSMutableData new];for(size_t y=0;y<220;y++)[out appendBytes:CFDataGetBytePtr(d)+y*row length:540];
 CFRelease(d);CGImageRelease(i);CFRelease(s);return out;
}
static void Same(NSData *png,unsigned buffer,int shift){
 const uint8_t *g=Grey(png).bytes;for(unsigned y=0;y<220;y++)for(unsigned x=0;x<540;x++){uint8_t b=scan_byte(buffer,y,(unsigned)(16+(int)(x/2)-shift));if(g[y*540+x]!=(x&1?b&15:b>>4)*17){fprintf(stderr,"pixel %u,%u\n",x,y);abort();}}
}
static BOOL Failed(NSString *why,int code){
 NSDictionary *m=Record();return !Shot.running&&[Shot.problem isEqual:why]&&[m[@"result"] isEqual:why]&&Wall-[m[@"at"] doubleValue]<4.01&&Wall-[m[@"at"] doubleValue]>-0.01&&(code?[m[@"glassesResult"] isEqual:@(code)]:!m[@"glassesResult"])&&Ended.count==1&&[Ended[0][@"result"] isEqual:why];
}
static NSDictionary *Good(void){CHECK([Shot take]);Finish();CHECK(!Shot.problem&&Shot.picture&&[Record()[@"result"] isEqual:@"ok"]);[Ended removeAllObjects];[Sent removeAllObjects];return Record();}
static BOOL Text(NSString *result){   // every result has its words in both languages
 NSString *key=[@"shot.problem." stringByAppendingString:result],*en=TIOTextForLanguage(key,@"en"),*zh=TIOTextForLanguage(key,@"zh");return ![en isEqual:key]&&![zh isEqual:key]&&en.length&&TIOHanCount(zh)&&!TIOHanCount(en);
}

static void Whole(void){
 Reset();NSFileManager *fm=NSFileManager.defaultManager;CHECK(!Shot.picture&&!Files().count&&![Shot refusal]);
 CHECK([Shot take]&&Shot.running&&Shot.state==TIOGlassesShotAsking&&Sent.count==1&&![Shot take]&&!Ended.count&&[[Shot refusal] isEqual:@"running"]);TDDCommand q=Asked();
 CHECK(q.op==TDD_OP_SHOT&&!q.session&&q.sequence&&q.region==TDD_EYE_LEFT&&!q.flags&&!q.offset&&!q.length);
 Finish();CHECK(Sent.count==1&&!Shot.problem&&Shot.picture&&!Shot.picture.black&&!Received().count);Same(Shot.picture.png,0,0);
 // The three files: the PNG that is shown, the file as it came, and the record; for this app's user alone and not in the phone's backup.
 CHECK([Files() isEqual:All()]&&[[NSData dataWithContentsOfURL:Shot.file] isEqual:Shot.picture.png]&&[[NSData dataWithContentsOfURL:In(@"last.bin")] isEqual:File]&&[Shot.file.lastPathComponent isEqual:@"last.png"]);
 struct stat st;for(NSString *n in All())CHECK(!stat(In(n).fileSystemRepresentation,&st)&&(st.st_mode&0777)==0600);CHECK(!stat(Home().fileSystemRepresentation,&st)&&(st.st_mode&0777)==0700);
 NSNumber *out=nil;CHECK([[NSURL fileURLWithPath:Home().path] getResourceValue:&out forKey:NSURLIsExcludedFromBackupKey error:nil]&&out.boolValue);
 NSDictionary *m=Record(),*p=m[@"picture"];CHECK([m[@"format"] isEqual:@"tio-screenshot-1"]&&[m[@"result"] isEqual:@"ok"]&&[m[@"eye"] isEqual:@"left"]&&fabs([m[@"at"] doubleValue]-Wall)<2&&[m[@"at"] isEqual:p[@"at"]]&&[m[@"seconds"] doubleValue]>0&&!m[@"glassesResult"]);
 NSDictionary *want=@{@"eye":@"left",@"selector":@0,@"eyeBuffers":@0,@"shiftLeft":@0,@"shiftRight":@0,@"panelRow":@0,@"tries":@1,@"composeClock":@77,@"build":@"0a1b2c3d",@"width":@540,@"height":@220,@"md5":MD5(File)};for(NSString *k in want)CHECK([p[k] isEqual:want[k]]);CHECK([p[@"uptimeMs"] unsignedIntValue]==Shot.picture.head.uptime);
 // What the wire log gets: one line of plain values.
 CHECK(Ended.count==1&&[[NSSet setWithArray:[Ended[0] allKeys]] isEqual:([NSSet setWithArray:@[@"result",@"eye",@"seconds",@"tries"]])]&&[Ended[0][@"result"] isEqual:@"ok"]&&[NSJSONSerialization isValidJSONObject:Ended[0]]);
 // The right eye from its own buffer, shifted; it replaces the first one, also for the next start of the app.
 double first=[m[@"at"] doubleValue];Reset();Screen.selector=3;Screen.eyes=1;Screen.shift_left=2;Screen.shift_right=-3;Screen.panel_row=60;Shot.eye=TDD_EYE_RIGHT;CHECK([Shot take]&&Asked().region==TDD_EYE_RIGHT);Finish();
 CHECK(!Shot.problem&&Shot.picture.head.eye==1&&[Record()[@"at"] doubleValue]>first&&[Record()[@"picture"][@"shiftRight"] isEqual:@-3]&&[Record()[@"picture"][@"panelRow"] isEqual:@60]);Same(Shot.picture.png,2,-3);
 NSDate *at=Shot.picture.at;Shot=Make();CHECK(Shot.eye==TDD_EYE_LEFT&&Shot.picture&&!Shot.problem&&fabs([Shot.picture.at timeIntervalSinceDate:at])<0.01);Same(Shot.picture.png,2,-3);
 // Delete takes everything, but not while a try runs.
 CHECK([Shot take]&&![Shot remove]);[Shot cancel];CHECK([Shot remove]&&!Shot.picture&&!Shot.problem&&!Shot.file&&![fm fileExistsAtPath:Home().path]);
}
static void Greys(void){
 NSMutableData *f=[NSMutableData dataWithLength:TDD_SHOT_FILE_BYTES];uint8_t *b=f.mutableBytes;TDDShotHead h={.tries=1};tsc_encode(b,&h);b[64]=0x1f;b[f.length-1]=0xe2;for(unsigned i=0;i<8;i++)b[64+270*100+i]=(uint8_t)((2*i)<<4|(2*i+1));
 const uint8_t *g=Grey(TIOGlassesShotPNG(f)).bytes;CHECK(g[0]==17&&g[1]==255&&g[540*220-2]==238&&g[540*220-1]==34);for(unsigned i=0;i<16;i++)CHECK(g[540*100+i]==i*17);
 CHECK(!TIOGlassesShotPNG([f subdataWithRange:NSMakeRange(0,f.length-1)])&&!TIOGlassesShotPNG(NSData.data));b[0]='X';CHECK(!TIOGlassesShotPNG(f));
 Reset();show_reset();scan_write(true);memset(Scan[0],0,SCAN);scan_write(false);CHECK([Shot take]);Finish();CHECK(Shot.picture.black);CHECK([Shot remove]);
}
// Why there is no picture. Each one is a failed try with a record of its own, nothing new on the phone, and an earlier picture untouched.
static void Refusals(void){
 Reset();NSDictionary *was=Good()[@"picture"];NSData *png=Shot.picture.png;
 struct {const char *why;void (^with)(void);} t[]={{"away",^{Here=nil;}},{"installing",^{Installing=YES;Caps=0;}},{"notNow",^{Front=NO;}},{"copying",^{Copying=YES;}},{"asking",^{Caps=0;}},{"firmware",^{Caps=TD_CAPS_SENT&~TD_CAP_SCREENSHOT;}},{"firmware",^{Caps=TD_CAPS_TMG24;}},{"off",^{Caps=TD_CAPS_SENT&~(TD_CAP_SCREENSHOT|TD_CAP_BOARD);}},{"send",^{NoSend=YES;}}};
 for(unsigned i=0;i<sizeof t/sizeof *t;i++)for(int later=0;later<2;later++){
  Reset();t[i].with();NSString *why=@(t[i].why);if(![why isEqual:@"send"])CHECK([[Shot refusal] isEqual:why]);
  if(later&&NoSend){CHECK([Shot takeLater]);Pass(5);}else CHECK(!(later?[Shot takeLater]:[Shot take]));
  CHECK(Failed(why,0)&&!Sent.count&&Text(why)&&[Record()[@"picture"] isEqual:was]&&[Shot.picture.png isEqual:png]&&[Files() isEqual:All()]);
 }
 // The glasses' own refusals, before and while they take the picture, and after the answer (END).
 struct {unsigned code;const char *why;} r[]={{TDD_R_INVALID,"refused"},{TDD_R_BLOCKED,"blocked"},{TDD_R_LOCKED,"locked"},{TDD_R_BUSY,"busy"},{TDD_R_STOCK_BUSY,"stockBusy"},{TDD_R_MEMORY,"memory"},{TDD_R_TIMEOUT,"transfer"},{TDD_R_CANCELLED,"transfer"},{TDD_R_SEND,"transfer"},{TDD_R_SCREEN_OFF,"screenOff"},{TDD_R_SCREEN_BUSY,"screenBusy"},{TDD_R_OFF,"off"}};
 for(unsigned i=0;i<sizeof r/sizeof *r;i++)for(unsigned when=0;when<3;when++){
  Reset();if(!when)ShotGate=r[i].code;CHECK([Shot take]);if(when==2){Cut=YES;Pass(0.5);CHECK(Shot.state==TIOGlassesShotReceiving);}ShotGate=r[i].code;Finish();
  CHECK(Failed(@(r[i].why),(int)r[i].code)&&Sent.count==1&&Text(@(r[i].why))&&[Record()[@"picture"] isEqual:was]&&[Shot.picture.png isEqual:png]&&!Received().count);
 }
 Reset();Screen.panel=0;CHECK([Shot take]);Finish();CHECK(Failed(@"screenOff",TDD_R_SCREEN_OFF));
 Reset();Screen.busy=1;CHECK([Shot take]);Finish();CHECK(Failed(@"screenBusy",TDD_R_SCREEN_BUSY)&&Now);
 for(NSString *k in @[@"running",@"noAnswer",@"broken",@"dropped",@"stopped",@"save"])CHECK(Text(k));
 // A picture after all of them is a good one, and the record says so.
 Reset();CHECK([Good()[@"result"] isEqual:@"ok"]);
}
static void InFive(void){
 Reset();CHECK([Shot takeLater]&&Shot.running&&Shot.secondsLeft==5&&!Sent.count);unsigned seen[6]={0};
 for(int i=0;i<19;i++){Now+=0.25;[Shot tick];CHECK(!Sent.count&&Shot.state==TIOGlassesShotCounting);seen[Shot.secondsLeft]++;}CHECK(seen[5]==3&&seen[4]==4&&seen[3]==4&&seen[2]==4&&seen[1]==4&&!seen[0]);
 Caps=0;Now+=0.25;[Shot tick];CHECK(Sent.count==1&&Shot.state==TIOGlassesShotAsking);Finish();CHECK(!Shot.problem);   // the abilities were known at the tap
 struct {const char *why;void (^with)(void);} t[]={{"dropped",^{Here=nil;}},{"dropped",^{Here=@"glasses-2";}},{"dropped",^{[Shot linkDown];}},{"installing",^{Installing=YES;}},{"notNow",^{Front=NO;}},{"stopped",^{[Shot cancel];}},{"copying",^{Copying=YES;}},{"firmware",^{Caps=TD_CAPS_TMG24;}}};
 for(unsigned i=0;i<sizeof t/sizeof *t;i++){Reset();CHECK([Shot takeLater]);Pass(2);t[i].with();Pass(4);CHECK(Failed(@(t[i].why),0)&&!Sent.count);Pass(60);CHECK(!Sent.count);}
}
static void Waiting(void){
 // No answer in 10 s. The answer that comes after all is ended on the glasses at once, so that the next try finds them free.
 Reset();CHECK([Shot take]);uint32_t asked=Asked().sequence;Settle();for(int i=0;i<39;i++){Now+=0.25;Wall+=0.25;[Shot tick];}CHECK(Shot.running);Now+=0.25;Wall+=0.25;[Shot tick];CHECK(Failed(@"noAnswer",0)&&Sent.count==1);
 dump_tick(State);Settle();for(int i=0;i<4&&Sent.count<2;i++){Now+=0.25;dump_tick(State);Settle();}CHECK(Sent.count==2&&Asked().op==TDD_OP_CANCEL&&Asked().session==State->shot_session);Settle();CHECK(!State->open&&!Shot.running&&!Received().count);
 CHECK([Shot take]&&Asked().sequence!=asked);Finish();CHECK(!Shot.problem);
 // The same answer from other glasses, or with nothing given up, sends nothing.
 Reset();TDDReply r={.op=TDD_OP_SHOT,.session=7,.sequence=9,.a=TDD_SHOT_FILE_BYTES,.b=1};CHECK([Shot consume:Message(&r,Peer)]&&!Sent.count);
 CHECK([Shot take]);r.sequence=Asked().sequence;[Shot cancel];Here=@"glasses-2";CHECK([Shot consume:Message(&r,@"glasses-2")]&&[Shot consume:Message(&r,Peer)]&&Sent.count==1&&Failed(@"stopped",0));
 // Stopped while the file comes: the glasses hear it.
 for(int i=0;i<3;i++){Reset();Cut=YES;CHECK([Shot take]);Pass(0.5);CHECK(Shot.state==TIOGlassesShotReceiving);
  if(!i)[Shot cancel];else if(i==1){Front=NO;Pass(0.25);}else{for(int k=0;k<139;k++){Now+=0.25;Wall+=0.25;[Shot tick];}CHECK(Shot.running);Now+=0.25;Wall+=0.25;[Shot tick];}
  CHECK(Failed(!i?@"stopped":i==1?@"notNow":@"transfer",0)&&Sent.count==2&&Asked().op==TDD_OP_CANCEL);Settle();CHECK(!State->open);}
 // A connection that goes away, and a transfer that the receiver reports as failed.
 Reset();Cut=YES;CHECK([Shot take]);Pass(0.5);Here=nil;[Shot tick];CHECK(Failed(@"dropped",0)&&Sent.count==1);
 Reset();Cut=YES;CHECK([Shot take]);Pass(0.5);[Shot fileEvent:FileEvent(@"fileShareFailed")];CHECK(Failed(@"transfer",0)&&Asked().op==TDD_OP_CANCEL);Settle();
 // The file may overtake the answer.
 Reset();Early=YES;CHECK([Shot take]);Finish();CHECK(!Shot.problem&&Shot.picture);Settle();CHECK(!Shot.running&&Sent.count==1);
}
// Whatever is wrong with the file: it is thrown away, never shown, and the picture from before stays.
static void Broken(void){
 Reset();NSDictionary *was=Good()[@"picture"];NSData *png=Shot.picture.png;
 void (^renamed)(NSMutableDictionary *,NSString *,NSString *)=^(NSMutableDictionary *e,NSString *from,NSString *to){CHECK([e[@"fileName"] containsString:from]);e[@"fileName"]=[e[@"fileName"] stringByReplacingOccurrencesOfString:from withString:to];};
 NSArray<void (^)(NSMutableData *,NSMutableDictionary *)> *t=@[
  ^(NSMutableData *f,NSMutableDictionary *e){(void)e;((uint8_t *)f.mutableBytes)[5000]^=1;},                                            // a changed byte under the old MD5
  ^(NSMutableData *f,NSMutableDictionary *e){f.length-=1;e[@"md5"]=MD5(f);},                                                             // cut
  ^(NSMutableData *f,NSMutableDictionary *e){f.length+=1;e[@"md5"]=MD5(f);},
  ^(NSMutableData *f,NSMutableDictionary *e){((uint8_t *)f.mutableBytes)[8]^=1;e[@"md5"]=MD5(f);},                                       // whole, but no screenshot of this form
  ^(NSMutableData *f,NSMutableDictionary *e){((uint8_t *)f.mutableBytes)[14]=TDD_EYE_RIGHT;e[@"md5"]=MD5(f);},                            // the other eye's
  ^(NSMutableData *f,NSMutableDictionary *e){(void)f;renamed(e,@".99.0.e848.",@".99.0.e847.");},                                          // a name that says something else
  ^(NSMutableData *f,NSMutableDictionary *e){(void)f;renamed(e,@".99.0.",@".99.800.");},
  ^(NSMutableData *f,NSMutableDictionary *e){(void)f;renamed(e,[Uuid substringFromIndex:Uuid.length-8],@"0badc0de");},
  ^(NSMutableData *f,NSMutableDictionary *e){(void)f;e[@"md5"]=@"no-md5.bin";}];
 for(NSUInteger i=0;i<t.count;i++){
  Reset();Change=t[i];CHECK([Shot take]);Finish();CHECK(Failed(@"broken",0)&&[Record()[@"picture"] isEqual:was]&&[Shot.picture.png isEqual:png]&&[[NSData dataWithContentsOfURL:In(@"last.png")] isEqual:png]);
  CHECK([Received() isEqual:(i==t.count-1?@[@"no-md5.bin"]:@[])]);   // a name that is no MD5 is nobody's file to remove
 }
 // A file that is not of this try: of other glasses, of another session, a second time, after the end. It goes, and nothing is taken from it.
 Reset();Cut=YES;CHECK([Shot take]);Pass(0.5);NSData *other=[NSMutableData dataWithLength:100];
 NSMutableDictionary *e=FileEvent(@"fileShareSuccess");e[@"device"]=@{@"id":@"glasses-2"};[Shot fileEvent:Put(other,MD5(other),e)];CHECK(Shot.running&&!Received().count);
 e=FileEvent(@"fileShareSuccess");e[@"taskId"]=[NSString stringWithFormat:@"74696f64756d703100000001%@",[Uuid substringFromIndex:Uuid.length-8]];[Shot fileEvent:Put(other,MD5(other),e)];CHECK(Shot.running&&!Received().count);
 [Shot cancel];Settle();[Shot fileEvent:Put(other,MD5(other),FileEvent(@"fileShareSuccess"))];CHECK(!Received().count&&Failed(@"stopped",0));
 Reset();(void)Good();NSData *file=[NSData dataWithContentsOfURL:In(@"last.bin")];[Shot fileEvent:Put(file,MD5(file),[Last mutableCopy])];CHECK(!Received().count&&!Shot.problem&&!Ended.count);
}
// Which file events are the screenshot's: the flash copy's go on to the flash copy.
static void Owner(void){
 NSMutableDictionary *(^e)(NSString *,NSString *)=^(NSString *task,NSString *name){NSMutableDictionary *d=[@{@"eventType":@"fileShareProgress",@"role":@"receiver",@"taskId":task} mutableCopy];d[@"fileName"]=name;return d;};
 Reset();CHECK([Shot take]);NSString *asked=[NSString stringWithFormat:@"%08x",Asked().sequence];[Shot cancel];Settle();
 NSString *mine=[@"74696f64756d703100000005" stringByAppendingString:asked],*foreign=@"74696f64756d70310000000500000001";
 CHECK(TIOGlassesShotOwnsFile(e(foreign,@"tio-dump1.00000005.00000001.99.0.e848.c0.u0.bin"))&&!TIOGlassesShotOwnsFile(e(foreign,@"tio-dump1.00000005.00000001.6.0.200000.c0.u0.bin"))&&!TIOGlassesShotOwnsFile(e(mine,@"tio-dump1.00000005.00000001.6.0.200000.c0.u0.bin")));
 CHECK(TIOGlassesShotOwnsFile(e(mine,nil))&&TIOGlassesShotOwnsFile(e([[NSString stringWithFormat:@"74696f64-756d-7031-0000-0005%@",asked] uppercaseString],nil))&&!TIOGlassesShotOwnsFile(e(foreign,nil))&&!TIOGlassesShotOwnsFile(e(@"74696f64756d7031",nil)));
 CHECK(!TIOGlassesShotOwnsFile(e([@"0123456789abcdef00000005" stringByAppendingString:asked],nil))&&!TIOGlassesShotOwnsFile((NSDictionary *)@"x"));
 TDDReply r={.op=TDD_OP_END,.session=1,.sequence=1,.result=TDD_R_SEND,.region=6};CHECK(!TIOGlassesShotIsReply(Message(&r,Peer))&&TIOFlashDumpIsReply(Message(&r,Peer))&&![Shot consume:Message(&r,Peer)]);r.region=TDD_SHOT_REGION;CHECK(TIOGlassesShotIsReply(Message(&r,Peer)));
}
static void Keeping(void){
 NSFileManager *fm=NSFileManager.defaultManager;Wall=NSDate.date.timeIntervalSince1970-1500;
 // 24 hours: a start and an opened page look at the time; what is younger stays.
 Reset();(void)Good();Wall+=24*3600-60;[Shot expire];CHECK(Shot.picture&&[Files() isEqual:All()]);Wall+=61;CHECK([Shot takeLater]);[Shot expire];CHECK(Shot.picture);[Shot cancel];Here=nil;
 CHECK(Shot.picture);[Shot expire];CHECK(!Shot.picture&&[Files() isEqual:@[@"last.json"]]&&!Record()[@"picture"]&&[Record()[@"result"] isEqual:@"stopped"]);   // the later try's record is younger than the picture
 Wall+=24*3600+1;[Shot expire];CHECK(![fm fileExistsAtPath:Home().path]);
 // At a start, by the phone's own time.
 for(int i=0;i<4;i++){Wall=NSDate.date.timeIntervalSince1970-1500;Reset();NSMutableDictionary *m=[Good() mutableCopy];double at=NSDate.date.timeIntervalSince1970+(double[]){-24*3600+60,-24*3600-1,3600,60}[i];m[@"at"]=@(at);m[@"picture"][@"at"]=@(at);Write(m);Shot=Make();CHECK(i==0||i==3?Shot.picture&&[Files() isEqual:All()]:!Shot.picture&&![fm fileExistsAtPath:Home().path]);}
 // Something is missing or was changed: no picture, and nothing of it stays.
 NSArray<void (^)(void)> *t=@[^{[fm removeItemAtURL:In(@"last.png") error:nil];},^{[fm removeItemAtURL:In(@"last.bin") error:nil];},^{NSMutableData *d=[NSMutableData dataWithContentsOfURL:In(@"last.bin")];((uint8_t *)d.mutableBytes)[999]^=1;[d writeToURL:In(@"last.bin") atomically:YES];},
  ^{NSMutableDictionary *m=Record();m[@"picture"][@"at"]=@"now";Write(m);},^{NSMutableDictionary *m=Record();[m removeObjectForKey:@"picture"];Write(m);}];
 for(void (^change)(void) in t){Wall=NSDate.date.timeIntervalSince1970-1500;Reset();(void)Good();change();Shot=Make();CHECK(!Shot.picture&&!Shot.file&&[Files() isEqual:@[@"last.json"]]&&!Record()[@"picture"]);}
 for(int i=0;i<3;i++){Wall=NSDate.date.timeIntervalSince1970-1500;Reset();(void)Good();if(!i)[fm removeItemAtURL:In(@"last.json") error:nil];else [(i==1?[NSData dataWithBytes:"{" length:1]:[@"{\"format\":\"other\"}" dataUsingEncoding:NSUTF8StringEncoding]) writeToURL:In(@"last.json") atomically:YES];Shot=Make();CHECK(!Shot.picture&&![fm fileExistsAtPath:Home().path]);}
 // A phone that can't write: no half picture. First nothing at all, then all but the record.
 Reset();CHECK([[NSData data] writeToURL:Home() atomically:YES]);CHECK([Shot take]);Finish();CHECK([Shot.problem isEqual:@"save"]&&!Shot.picture&&[Ended[0][@"result"] isEqual:@"save"]&&!Received().count);CHECK([fm removeItemAtURL:Home() error:nil]);
 for(NSString *n in All()){Reset();CHECK([fm createDirectoryAtURL:In([n stringByAppendingString:@"/x"]) withIntermediateDirectories:YES attributes:nil error:nil]);CHECK([Shot take]);Finish();CHECK([Shot.problem isEqual:@"save"]&&!Shot.picture&&![Files() containsObject:[n isEqual:@"last.bin"]?@"last.png":@"last.bin"]&&[Ended[0][@"result"] isEqual:@"save"]);CHECK([Shot remove]);}
}
int main(void){@autoreleasepool{
 Box=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[@"tio-shot-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES].URLByResolvingSymlinksInPath;CHECK([NSFileManager.defaultManager createDirectoryAtURL:Box withIntermediateDirectories:YES attributes:nil error:nil]);
 Now=100000;Wall=NSDate.date.timeIntervalSince1970-3000;Shot=Make();CHECK(![NSFileManager.defaultManager fileExistsAtPath:Home().path]);
 Whole();Greys();Refusals();InFive();Waiting();Broken();Owner();Keeping();
 [NSFileManager.defaultManager removeItemAtURL:Box error:nil];printf("PASS glasses screenshot, phone side: %u checks\n",Checks);
}return 0;}
