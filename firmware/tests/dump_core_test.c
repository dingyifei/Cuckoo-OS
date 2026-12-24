/* Host tests of the flash dump and the screenshot (src/dump-v1: codec, proto, md5, core, list, shot) with fakes for every dump_io_* function.
 * The fakes hold the rules the stock side needs: each flash read is inside its chip and, while a segment is open, inside
 * that segment; every buffer is given back; stock's sender byte is back at 0 whenever nothing is open. */
#include "dump_core.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
/* ---- the flash: every byte is worked out from its place, so no array of 128 MiB */
static uint8_t nand_byte(uint32_t at){uint32_t v=at*2654435761u;return (uint8_t)(v>>24^at>>9);}
static uint8_t nor_byte(uint32_t at){uint32_t v=(at+77)*2246822519u;return (uint8_t)(v>>23);}
static uint32_t Now=400000,Blocks,Big,Hold,Reads,OpenDirs;static unsigned Gate,Lost=~0u,Corrected=~0u;static bool HoldBusy,NoNand,NoBig,NoPage,NorFails,SendFails,PostFails,Fast,Flipped;
static int FileCount;   /* files per folder in the listing */
static TDDState *State;static TDDSegment *Seg(void){return &State->x;}
/* A read must lie in the open segment's own range of the region it names. */
static void in_segment(uint8_t kind,uint32_t chip,uint32_t n){
 const TDDSegment *x=Seg();const TDDRegion *r=&tdd_regions[x->s.region];CHECK(x->phase!=TDD_IDLE&&r->kind==kind);
 uint32_t base=(uint32_t)r->first*TDD_PAGE*TDD_BLOCK_PAGES,from=base+x->s.offset/TDD_PAGE*TDD_PAGE,to=base+x->s.offset+x->s.length;
 if(kind==TDD_K_NOR)from=x->s.offset;
 CHECK(chip>=from&&chip+n<=(kind==TDD_K_NOR?to:(to+TDD_PAGE-1)/TDD_PAGE*TDD_PAGE));Reads++;
}
uint32_t dump_io_ms(void){return Now;}
uint32_t dump_io_random(void){static uint32_t s=0x1234;return s=s*1664525u+1013904223u;}
void *dump_io_alloc(size_t align,size_t n){if(NoPage)return NULL;void *p;CHECK(!posix_memalign(&p,align<8?8:align,n));Blocks++;memset(p,0xa5,n);return p;}
void dump_io_free(void *p){Blocks--;free(p);}
void *dump_io_big(size_t n){if(NoBig)return NULL;Big++;void *p=malloc(n);memset(p,0xa5,n);return p;}
void dump_io_big_free(void *p){Big--;free(p);}
unsigned dump_io_gate(void){return Gate;}
/* ---- the control thread: a queue */
static struct {uint8_t code;bool arg;TDDJob j;} Queue[64];static unsigned Head,Tail;
bool dump_io_post(uint8_t code,const TDDJob *j){if(PostFails)return false;CHECK(Tail-Head<64);Queue[Tail%64].code=code;Queue[Tail%64].arg=j;if(j)Queue[Tail%64].j=*j;Tail++;return true;}
static bool one(void){if(Head==Tail)return false;TDDJob j=Queue[Head%64].j;uint8_t c=Queue[Head%64].code;bool a=Queue[Head%64].arg;Head++;dump_job(State,c,a?&j:NULL);return true;}
static void run(void){while(one());}
bool dump_io_hold(bool take){if(take){if(HoldBusy||Hold)return false;Hold=1;}else{CHECK(Hold);Hold=0;}return true;}
void dump_io_fast(bool on){Fast=on;}
static uint8_t Sent[70000];static size_t SentBytes;static unsigned Sends;
bool dump_io_send(const uint8_t *p,size_t n){CHECK(n<=60000);if(SendFails)return false;memcpy(Sent,p,n);SentBytes=n;Sends++;return true;}
static TDDReply Reply;static unsigned Replies;
void dump_io_reply(const TDDReply *r){Reply=*r;Replies++;}
void *dump_io_nand(void){return NoNand?NULL:(void *)&Now;}
unsigned dump_io_nand_page(void *nand,unsigned block,unsigned page,bool logical,uint8_t *out){
 CHECK(nand==&Now&&block<TDD_NAND_BLOCKS&&page<TDD_BLOCK_PAGES&&!((uintptr_t)out&31));
 uint32_t at=(block*TDD_BLOCK_PAGES+page)*TDD_PAGE;in_segment(logical?TDD_K_NAND_LOGICAL:TDD_K_NAND_PHYSICAL,at,TDD_PAGE);
 for(unsigned i=0;i<TDD_PAGE;i++)out[i]=nand_byte(at+i);
 if(Flipped)out[5]^=1;
 return block*64+page==Lost?DUMP_PAGE_LOST:block*64+page==Corrected?DUMP_PAGE_CORRECTED:DUMP_PAGE_OK;
}
bool dump_io_nand_bad(void *n,unsigned b){(void)n;CHECK(b<TDD_NAND_BLOCKS);return b==1010;}
unsigned dump_io_nand_map(void *n,unsigned b){(void)n;CHECK(b&&b<1004);return b==500?1005:b;}
bool dump_io_nor(uint32_t at,void *out,size_t n){
 CHECK(n&&n<=4096&&at<TDD_NOR_BYTES&&n<=TDD_NOR_BYTES-at);in_segment(TDD_K_NOR,at,(uint32_t)n);if(NorFails)return false;
 for(size_t i=0;i<n;i++)((uint8_t *)out)[i]=nor_byte(at+(uint32_t)i);
 return true;
}
bool dump_io_volume(const char *p,uint32_t v[4]){if(!strcmp(p,"/data"))return false;v[0]=4096;v[1]=10;v[2]=5;v[3]=4;return true;}
typedef struct {char path[300];int at;} Dir;
void *dump_io_dir(const char *p){if(!strcmp(p,"/mnt/nand_ota"))return NULL;Dir *d=calloc(1,sizeof *d);snprintf(d->path,sizeof d->path,"%s",p);OpenDirs++;CHECK(OpenDirs==1);return d;}
const char *dump_io_dir_next(void *v,bool *folder){
 static char name[300];Dir *d=v;int i=d->at++;*folder=false;
 if(i==0){*folder=true;return ".";}
 if(i==1){*folder=true;return "..";}
 if(i==2)return "a\nb";
 if(i==3&&!strcmp(d->path,"/mnt/nand_data")){memset(name,'L',255);name[255]=0;return name;}
 if(i==4&&strlen(d->path)<24){*folder=true;return "sub";}
 if(i<5+FileCount){snprintf(name,sizeof name,"file%d",i);return name;}
 return NULL;
}
void dump_io_dir_end(void *d){OpenDirs--;free(d);}
bool dump_io_file_bytes(const char *p,uint32_t *n){if(strstr(p,"file6"))return false;*n=(uint32_t)strlen(p);return true;}
void dump_io_note(const char *w,const TDDSegment *x,unsigned v){(void)w;(void)x;(void)v;}
#include "dump_shot_fakes.inc"
/* ---- helpers */
static void settled(void){CHECK(!State->open&&!Hold&&!Fast&&!Big&&Blocks==1&&State->x.phase==TDD_IDLE&&Head==Tail&&!OpenDirs);}
static TDDReply ask(TDDCommand q){   /* through the wire form, as on the glasses */
 uint8_t raw[32],wire[74];TDDCommand c;TDDReply r,back;tdq_encode(raw,&q);tdd_carrier(wire,raw,false);memset(raw,0,32);
 CHECK(tdd_uncarrier(wire,74,raw,false)&&!tdd_uncarrier(wire,74,raw,true)&&tdq_decode(raw,32,&c));dump_command(&State,&c,&r);
 tdr_encode(raw,&r);CHECK(tdr_decode(raw,32,&back)&&!memcmp(&back,&r,sizeof r));return r;
}
static uint32_t Sequence;
static uint32_t hello(void){TDDReply r=ask((TDDCommand){.op=TDD_OP_HELLO,.sequence=++Sequence});CHECK(r.result==TDD_R_OK&&r.session&&r.a==TDD_REGIONS&&r.b==TDD_SEGMENT_MAX);return r.session;}
static TDDReply segment(uint32_t s,unsigned region,uint32_t at,uint32_t n,unsigned flags){return ask((TDDCommand){.op=TDD_OP_SEGMENT,.session=s,.sequence=++Sequence,.region=(uint8_t)region,.offset=at,.length=n,.flags=(uint8_t)flags});}
static uint32_t varint(const uint8_t **p){uint32_t v=0;unsigned s=0;while(**p&128){v|=(uint32_t)(*(*p)++&127)<<s;s+=7;}return v|(uint32_t)*(*p)++<<s;}
typedef struct {char uuid[64],name[200],md5[40];uint32_t size,id,start,bytes,bus;const uint8_t *data;} Msg;
static Msg parse(unsigned kind){   /* a small protobuf reader of the test's own */
 Msg m={0};const uint8_t *p=Sent,*e;CHECK(*p++==(uint8_t)(kind<<3|2));uint32_t n=varint(&p);e=p+n;CHECK(e==Sent+SentBytes);
 while(p<e){
  unsigned k=*p>>3,w=*p&7;p++;uint32_t v=varint(&p);
  if(w==0){if(kind==1){if(k==3)m.size=v;else{CHECK(k==5);m.bus=v;}}else{if(k==2)m.id=v;else if(k==3)m.start=v;else{CHECK(k==4);m.bytes=v;}CHECK(v);}continue;}
  CHECK(w==2);char *to=k==1?m.uuid:kind==1&&k==2?m.name:kind==1&&k==4?m.md5:NULL;
  if(to){CHECK(v<(k==1?64u:k==2?200u:40u));memcpy(to,p,v);to[v]=0;}else{CHECK(kind==4&&k==5&&v==m.bytes);m.data=p;}
  p+=v;
 }
 CHECK(p==e);return m;
}
static void request(const char *uuid,uint32_t id,uint32_t at,uint32_t n){TDDJob j={.offset=at,.length=n,.id=id};snprintf(j.uuid,sizeof j.uuid,"%s",uuid);CHECK(dump_io_post(DUMP_JOB_CHUNK,&j));run();}
static void state(const char *uuid){TDDJob j={0};snprintf(j.uuid,sizeof j.uuid,"%s",uuid);CHECK(dump_io_post(DUMP_JOB_STATE,&j));run();}
/* Takes the offered file as the stock iOS receiver does; gives its bytes, checked against the offer's MD5. */
static uint8_t *take(Msg *info){
 *info=parse(1);CHECK(info->bus==17);uint8_t *all=malloc(info->size+1);uint32_t at=0,id=0;
 while(at<info->size){
  unsigned before=Sends;request(info->uuid,id,at,40960);CHECK(Sends==before+1);Msg c=parse(4);
  CHECK(!strcmp(c.uuid,info->uuid)&&c.start==at&&c.bytes<=40960&&c.id==id+(at+c.bytes==info->size));
  memcpy(all+at,c.data,c.bytes);at+=c.bytes;id++;
 }
 TDDHash h;uint8_t sum[16];char text[33];tdd_md5_start(&h);tdd_md5_add(&h,all,info->size);tdd_md5_end(&h,sum);
 for(unsigned i=0;i<16;i++)snprintf(text+2*i,3,"%02X",sum[i]);
 CHECK(!strcmp(text,info->md5));all[info->size]=0;return all;
}
/* ---- tests */
static void md5_text(const char *s,const char *want){
 for(unsigned cut=1;cut<70;cut+=7){TDDHash h;uint8_t o[16];char t[33];tdd_md5_start(&h);for(size_t i=0,n=strlen(s);i<n;i+=cut)tdd_md5_add(&h,(const uint8_t *)s+i,n-i<cut?n-i:cut);tdd_md5_end(&h,o);for(unsigned i=0;i<16;i++)snprintf(t+2*i,3,"%02x",o[i]);CHECK(!strcmp(t,want));}
}
static void md5(void){   /* RFC 1321 A.5 */
 md5_text("","d41d8cd98f00b204e9800998ecf8427e");md5_text("message digest","f96b697d7cb7938d525a2f31aaf161d0");
 md5_text("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789","d174ab98d277d9f5a5611c2c9f419d9f");
 md5_text("12345678901234567890123456789012345678901234567890123456789012345678901234567890","57edf4a22be3c955ac49da2e2107b67a");
}
static void table(void){
 /* Regions 1 to 6 and 8 cover each NAND block once. */
 uint8_t seen[TDD_NAND_BLOCKS]={0};
 for(unsigned r=0;r<TDD_REGIONS;r++){
  const TDDRegion *t=&tdd_regions[r];if(t->kind==TDD_K_NAND_LOGICAL||t->kind==TDD_K_NAND_PHYSICAL){
   CHECK(t->bytes%(TDD_PAGE*TDD_BLOCK_PAGES)==0&&t->first+t->bytes/(TDD_PAGE*TDD_BLOCK_PAGES)<=TDD_NAND_BLOCKS&&t->align==TDD_PAGE);
   if(r!=TDD_REGION_NAND)for(uint32_t b=0;b<t->bytes/(TDD_PAGE*TDD_BLOCK_PAGES);b++)CHECK(!seen[t->first+b]++);
  }
 }
 for(unsigned b=0;b<TDD_NAND_BLOCKS;b++)CHECK(seen[b]==1);
 /* The range rule against a plain 64-bit statement of it, at and around every edge. */
 for(unsigned r=0;r<TDD_REGIONS+3;r++){
  uint32_t size=r<TDD_REGIONS?tdd_regions[r].bytes:0x8000000u,align=r<TDD_REGIONS?tdd_regions[r].align:1;
  const uint32_t v[]={0,1,align-1,align,align+1,2*align,size/2,TDD_SEGMENT_MAX-align,TDD_SEGMENT_MAX,TDD_SEGMENT_MAX+align,size-TDD_SEGMENT_MAX,size-align,size-1,size,size+align,0x7fffffffu,0x80000000u,0u-align,0xffffffffu};
  for(size_t i=0;i<sizeof v/4;i++)for(size_t j=0;j<sizeof v/4;j++)for(unsigned f=0;f<2;f++){
   uint64_t o=v[i],n=v[j];bool ok=r<TDD_REGIONS&&n&&o+n<=size;
   if(r==TDD_REGION_INVENTORY)ok=ok&&!o&&n==size;else ok=ok&&n<=TDD_SEGMENT_MAX&&o%align==0&&n%align==0;
   bool personal=r==TDD_REGION_DATA||r==TDD_REGION_NOR||r==TDD_REGION_SPARE||r==TDD_REGION_NAND;
   CHECK(tdd_range(r,v[i],v[j],f)==(!ok?TDD_R_RANGE:personal&&!f?TDD_R_CONFIRM:TDD_R_OK));
  }
 }
}
static void whole(unsigned region,uint32_t at,uint32_t n){
 uint32_t s=hello();TDDReply r=segment(s,region,at,n,TDD_F_CONFIRM);CHECK(r.result==TDD_R_OK&&r.a==at&&r.b==n);
 CHECK(segment(s,region,at,n,TDD_F_CONFIRM).result==TDD_R_BUSY);run();CHECK(Hold&&Fast);
 Msg m;uint8_t *got=take(&m);CHECK(m.size==n);uint32_t base=(uint32_t)tdd_regions[region].first*0x20000u+at;
 for(uint32_t i=0;i<n;i++)CHECK(got[i]==(tdd_regions[region].kind==TDD_K_NOR?nor_byte(at+i):nand_byte(base+i)));
 free(got);char want[160];snprintf(want,sizeof want,"tio-dump1.%08x.%08x.%u.%x.%x.c0.u0.bin",s,Sequence-1,region,at,n);CHECK(!strcmp(want,m.name));
 unsigned was=Replies;state("74696f64756d70310000000000000000");CHECK(State->open);state(m.uuid);CHECK(Replies==was);settled();
 was=Sends;request(m.uuid,0,0,4096);CHECK(Sends==was);   /* closed: no longer served */
}
static void serving(void){
 whole(TDD_REGION_NAND_MAP,0,0x20000);whole(TDD_REGION_FONT,0,TDD_SEGMENT_MAX);whole(TDD_REGION_DATA,tdd_regions[TDD_REGION_DATA].bytes-TDD_PAGE,TDD_PAGE);
 whole(TDD_REGION_NOR,512,512*81);whole(TDD_REGION_NOR,TDD_NOR_BYTES-TDD_SEGMENT_MAX,TDD_SEGMENT_MAX);whole(TDD_REGION_NAND,TDD_NAND_BYTES-4096,4096);
 /* Odd requests: over the end is cut, over the chunk limit is cut, outside and empty get nothing, another uuid nothing. */
 uint32_t s=hello();CHECK(segment(s,TDD_REGION_FONT,0,TDD_PAGE*40,0).result==TDD_R_OK);run();Msg m=parse(1);
 request(m.uuid,3,TDD_PAGE*40-100,40960);Msg c=parse(4);CHECK(c.bytes==100&&c.id==4);
 request(m.uuid,1,7,0xffffffffu);c=parse(4);CHECK(c.bytes==4096&&c.start==7);   /* the first full piece of a session */
 request(m.uuid,1,7,0xffffffffu);c=parse(4);CHECK(c.bytes==40960&&c.start==7&&c.data[0]==nand_byte(0x20000u+7));
 unsigned was=Sends,reads=Reads;request(m.uuid,0,TDD_PAGE*40,1);request(m.uuid,0,0xfffffff0u,0x100);request(m.uuid,0,5,0);request("74696f64756d7031ffffffff00000001",0,0,100);
 CHECK(Sends==was&&Reads==reads);state(m.uuid);settled();
 /* A lost page is zeros and named; a corrected one is counted. Counted once, though the page is read twice. */
 Lost=64+3;Corrected=64+5;s=hello();CHECK(segment(s,TDD_REGION_FONT,TDD_PAGE*2,TDD_PAGE*4,0).result==TDD_R_OK);run();uint8_t *got=take(&m);
 CHECK(strstr(m.name,".c1.u1.p3.bin"));for(unsigned i=0;i<TDD_PAGE;i++)CHECK(!got[TDD_PAGE+i]);free(got);state(m.uuid);settled();Lost=Corrected=~0u;
}
/* One piece: asked for `want` at `at`, then `ms` pass before the phone's next word. */
static uint32_t piece(const char *uuid,uint32_t at,uint32_t want,uint32_t ms){request(uuid,0,at,want);Msg c=parse(4);CHECK(c.start==at&&c.data[0]==nand_byte(0x20000u*161+at));Now+=ms;return c.bytes;}
/* Stock drops a message that takes 3 s. A piece is small until the link is measured, then sized to take about 1 s. */
static void pacing(void){
 Msg m;uint32_t s=hello();
 struct {uint32_t ms,next;} t[]={{1560,4096},{1000,4096},{500,8192},{120,32768},{100,40960},{0,40960}};
 for(size_t i=0;i<sizeof t/sizeof *t;i++){
  if(i)s=hello();   /* a new session measures again, whatever the old one found */
  CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x20000,0).result==TDD_R_OK);run();m=parse(1);CHECK(piece(m.uuid,0,40960,t[i].ms)==4096&&piece(m.uuid,4096,40960,0)==t[i].next);state(m.uuid);settled();
 }
 /* The size goes over to the session's next file, and goes down inside a file as soon as a piece was slow. */
 s=hello();CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x20000,0).result==TDD_R_OK);run();m=parse(1);CHECK(piece(m.uuid,0,40960,200)==4096);state(m.uuid);settled();
 CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x20000,0).result==TDD_R_OK);run();m=parse(1);CHECK(piece(m.uuid,0,40960,2900)==20480&&piece(m.uuid,20480,20480,3000)==6144&&piece(m.uuid,26624,6144,0)==4096);
 /* A short last piece, however slow, says nothing. */
 CHECK(piece(m.uuid,0x20000-100,40960,9000)==100);request(m.uuid,0,0,40960);CHECK(parse(4).bytes==40960);
 /* A piece that stock dropped: the phone never asks again, the segment times out, and the next one starts small. */
 for(unsigned i=0;i<31;i++){Now+=1000;dump_tick(State);run();}
 CHECK(Reply.op==TDD_OP_END&&Reply.result==TDD_R_TIMEOUT);settled();CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x20000,0).result==TDD_R_OK);run();m=parse(1);CHECK(piece(m.uuid,0,40960,0)==4096);state(m.uuid);settled();
 /* Every other end that is not OK does the same: a cancel, a closed gate, a piece that could not be sent. An OK end keeps the size. */
 for(unsigned how=0;how<4;how++){
  s=hello();CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x20000,0).result==TDD_R_OK);run();m=parse(1);CHECK(piece(m.uuid,0,40960,0)==4096&&piece(m.uuid,4096,40960,0)==40960);
  if(how==0)CHECK(dump_io_post(DUMP_JOB_CANCEL,NULL));else if(how==1){TDDJob j={.region=TDD_R_HOT};CHECK(dump_io_post(DUMP_JOB_STOP,&j));}else if(how==2){SendFails=true;request(m.uuid,0,45056,40960);SendFails=false;}else state(m.uuid);
  run();settled();CHECK(how==3||(Reply.op==TDD_OP_END&&Reply.result==(how==0?TDD_R_CANCELLED:how==1?TDD_R_HOT:TDD_R_SEND)));
  CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x20000,0).result==TDD_R_OK);run();m=parse(1);CHECK(piece(m.uuid,0,40960,0)==(how==3?40960:4096));state(m.uuid);settled();
 }
 /* A link that slows down inside a file, between two pieces: to 0.35 of its speed no piece reaches 3 s and the next is smaller; to a fifth, one does. */
 for(unsigned fifth=0;fifth<2;fifth++){
  s=hello();uint32_t rate=40000,at=0,ask=40960,worst=0,first=0,after=0;CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x40000,0).result==TDD_R_OK);run();m=parse(1);(void)piece(m.uuid,0,40960,103);state(m.uuid);settled();
  CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x40000,0).result==TDD_R_OK);run();m=parse(1);
  while(at<0x40000){request(m.uuid,0,at,ask>0x40000-at?0x40000-at:ask);Msg c=parse(4);if(at>=0x18000){rate=fifth?8000:14000;if(!first)first=c.bytes;else if(!after)after=c.bytes;}uint32_t ms=(uint32_t)((uint64_t)SentBytes*1000/rate);if(ms>worst)worst=ms;Now+=ms+30;at+=c.bytes;ask=c.bytes;}
  state(m.uuid);settled();CHECK(first>30000&&after&&after<first&&(fifth?worst>=3000:worst<3000));
 }
 /* Whole files with the receiver's own rule (it asks next for the size it got), on links of 1.5 to 200 KB/s: no piece takes 3 s. */
 const uint32_t rate[]={1500,2667,5000,12100,13700,33900,100000,200000};
 for(size_t i=0;i<sizeof rate/sizeof *rate;i++){
  s=hello();for(unsigned f=0;f<3;f++){
   CHECK(segment(s,TDD_REGION_RESOURCE_A,0,0x40000,0).result==TDD_R_OK);run();m=parse(1);uint32_t at=0,ask=40960,most=0;
   while(at<0x40000){request(m.uuid,0,at,ask>0x40000-at?0x40000-at:ask);Msg c=parse(4);uint32_t ms=(uint32_t)((uint64_t)SentBytes*1000/rate[i]);CHECK(c.start==at&&c.bytes&&ms<2900);Now+=ms+30;at+=c.bytes;ask=c.bytes;if(c.bytes>most)most=c.bytes;}
   state(m.uuid);settled();if(f==2)CHECK(rate[i]>=100000?most==40960:rate[i]<5000?most==4096:most>4096||rate[i]<12100);
  }
 }
}
static void altered(void){   /* the check the phone makes fails when the flash gives other bytes than the hash pass saw */
 uint32_t s=hello();CHECK(segment(s,TDD_REGION_FONT,0,TDD_PAGE,0).result==TDD_R_OK);run();Msg m=parse(1);Flipped=true;request(m.uuid,0,0,40960);Flipped=false;
 Msg c=parse(4);TDDHash h;uint8_t sum[16];char t[33];tdd_md5_start(&h);tdd_md5_add(&h,c.data,c.bytes);tdd_md5_end(&h,sum);for(unsigned i=0;i<16;i++)snprintf(t+2*i,3,"%02X",sum[i]);
 CHECK(strcmp(t,m.md5));state(m.uuid);settled();
}
static void inventory(void){
 FileCount=4;uint32_t s=hello();CHECK(segment(s,0,0,TDD_INVENTORY_MAX,0).result==TDD_R_OK);run();Msg m;char *t=(char *)take(&m);
 CHECK(m.size==strlen(t)&&!strncmp(t,"TIO-DUMP-INVENTORY 1\nregion 0 65536 0\n",38)&&!strcmp(t+m.size-5,"\nend\n"));
 const char *has[]={"\nregion 7 16777216 1\n","\nv 4096 10 5 4 /mnt/nand_font\n","\nx /data\n","\nbad 1010\n","\nmap 500 1005\n","\nnand end\n","\nd /mnt/nand_font\n","\nx /mnt/nand_ota\n","\nd /mnt/nand_font/sub\n","\nd /mnt/nand_font/sub/sub\n","\nf 28 /mnt/nand_font/sub/sub/file5\n","\nf ? /mnt/nand_font/file6\n","\nf ? /mnt/nand_data/LLLL"};
 for(size_t i=0;i<sizeof has/sizeof *has;i++){if(!strstr(t,has[i])){fprintf(stderr,"no line %s\n%s",has[i],t);exit(1);}}
 CHECK(!strstr(t,"/.")&&!strstr(t,"a\nb")&&!strstr(t,"map 499"));free(t);state(m.uuid);settled();
 FileCount=3000;s=hello();CHECK(segment(s,0,0,TDD_INVENTORY_MAX,0).result==TDD_R_OK);run();t=(char *)take(&m);
 CHECK(m.size<=TDD_INVENTORY_MAX&&m.size>TDD_INVENTORY_MAX-400&&!strcmp(t+m.size-11,"\ntruncated\n"));free(t);state(m.uuid);settled();
}
static void refusals(void){
 uint32_t s=hello();
 for(unsigned k=TDD_R_BLOCKED;k<=TDD_R_HOT+1;k++){unsigned g=Gate=k>TDD_R_HOT?TDD_R_NO_TEMP:k;unsigned reads=Reads;CHECK(ask((TDDCommand){.op=TDD_OP_HELLO,.sequence=++Sequence}).result==g&&segment(s,TDD_REGION_FONT,0,2048,0).result==g);run();CHECK(Reads==reads);settled();}
 Gate=0;s=hello();const unsigned personal[]={TDD_REGION_DATA,TDD_REGION_NOR,TDD_REGION_SPARE,TDD_REGION_NAND};
 for(unsigned i=0;i<4;i++)CHECK(segment(s,personal[i],0,2048,0).result==TDD_R_CONFIRM);
 CHECK(segment(s,TDD_REGIONS,0,2048,1).result==TDD_R_RANGE&&segment(s,TDD_REGION_FONT,1,2048,0).result==TDD_R_RANGE&&segment(s,TDD_REGION_FONT,0,TDD_SEGMENT_MAX+2048,0).result==TDD_R_RANGE);
 CHECK(segment(s+1,TDD_REGION_FONT,0,2048,0).result==TDD_R_SESSION);
 CHECK(ask((TDDCommand){.op=TDD_OP_SEGMENT,.session=s,.sequence=1,.region=2,.length=2048}).result==TDD_R_SEQUENCE);
 CHECK(ask((TDDCommand){.op=TDD_OP_REGION,.session=s,.sequence=++Sequence,.region=TDD_REGIONS}).result==TDD_R_RANGE);
 for(unsigned r=0;r<TDD_REGIONS;r++){TDDReply a=ask((TDDCommand){.op=TDD_OP_REGION,.session=s,.sequence=++Sequence,.region=(uint8_t)r});CHECK(a.result==0&&a.a==tdd_regions[r].bytes&&a.b==tdd_regions[r].align&&a.c==tdd_regions[r].flags);}
 run();settled();
 /* Each failure after the acceptance ends with one END and nothing held. */
 struct {bool *what;unsigned region,result;} f[]={{&HoldBusy,2,TDD_R_STOCK_BUSY},{&NoNand,2,TDD_R_STORAGE},{&NoBig,2,TDD_R_MEMORY},{&NoPage,2,TDD_R_MEMORY},{&NoBig,0,TDD_R_MEMORY},{&NorFails,7,TDD_R_STORAGE},{&SendFails,2,TDD_R_SEND}};
 for(size_t i=0;i<sizeof f/sizeof *f;i++){s=hello();CHECK(segment(s,f[i].region,0,f[i].region?2048:TDD_INVENTORY_MAX,1).result==TDD_R_OK);*f[i].what=true;unsigned was=Replies;run();*f[i].what=false;CHECK(Replies==was+1&&Reply.op==TDD_OP_END&&Reply.result==f[i].result&&Reply.session==s&&Reply.sequence==Sequence);settled();}
 PostFails=true;CHECK(segment(s,2,0,2048,0).result==TDD_R_MEMORY);PostFails=false;settled();
 s=hello();CHECK(segment(s,2,0,0x40000,0).result==0);CHECK(one()&&one());PostFails=true;CHECK(one());PostFails=false;CHECK(Reply.result==TDD_R_SEND);settled();
}
static void clock_and_cancel(void){
 uint32_t s=hello();CHECK(segment(s,2,0,0x10000,0).result==0);run();CHECK(State->open);
 for(unsigned i=0;i<29;i++){Now+=1000;dump_tick(State);run();CHECK(State->open);}
 unsigned was=Replies;Now+=1000;dump_tick(State);run();CHECK(Replies==was+1&&Reply.result==TDD_R_TIMEOUT);settled();
 /* The gate closes under an open segment: ended with its reason, and the session is over. */
 s=hello();CHECK(segment(s,2,0,0x10000,0).result==0);run();Gate=TDD_R_HOT;Now+=1000;dump_tick(State);run();CHECK(Reply.result==TDD_R_HOT);settled();Gate=0;CHECK(segment(s,2,0,2048,0).result==TDD_R_SESSION);
 /* Unreadable temperatures: the open segment lives on for TDD_TEMP_GRACE_MS after the last good pair, then ends as NO_TEMP; too warm inside that time ends it at once. */
 for(unsigned hot=0;hot<2;hot++){s=hello();CHECK(segment(s,2,0,0x10000,0).result==0);run();Gate=TDD_R_NO_TEMP;was=Replies;for(unsigned i=0;i<4;i++){Now+=1000;dump_tick(State);run();CHECK(State->open&&Replies==was);}
  if(!hot){Gate=0;Now+=1000;dump_tick(State);run();Gate=TDD_R_NO_TEMP;for(unsigned i=0;i<4;i++){Now+=1000;dump_tick(State);run();CHECK(State->open&&Replies==was);}}
  if(hot)Gate=TDD_R_HOT;Now+=1000;dump_tick(State);run();CHECK(Replies==was+1&&Reply.result==Gate);settled();Gate=0;CHECK(segment(s,2,0,2048,0).result==TDD_R_SESSION);}
 s=hello();Now+=TDD_SESSION_MS;dump_tick(State);CHECK(segment(s,2,0,2048,0).result==TDD_R_SESSION);
 /* Cancel during the first pass and while serving; a cancel queued before the next segment leaves that one alone. */
 s=hello();CHECK(segment(s,2,0,TDD_SEGMENT_MAX,0).result==0);one();one();one();CHECK(ask((TDDCommand){.op=TDD_OP_CANCEL,.session=s,.sequence=++Sequence}).result==0);run();CHECK(Reply.result==TDD_R_CANCELLED);settled();
 CHECK(ask((TDDCommand){.op=TDD_OP_CANCEL,.session=s,.sequence=++Sequence}).result==TDD_R_SESSION);
 s=hello();CHECK(dump_io_post(DUMP_JOB_CANCEL,NULL)&&dump_io_post(DUMP_JOB_STOP,NULL));CHECK(segment(s,2,0,2048,0).result==0);run();CHECK(State->open&&State->x.phase==TDD_SERVE);
 CHECK(ask((TDDCommand){.op=TDD_OP_HELLO,.sequence=++Sequence}).result==TDD_R_BUSY);run();CHECK(Reply.result==TDD_R_CANCELLED);settled();
 /* A BEGIN that never ran (the glasses' state was away): the clock frees the slot, with no reply. */
 s=hello();CHECK(segment(s,2,0,2048,0).result==0);Head=Tail;was=Replies;Now+=TDD_IDLE_MS;dump_tick(State);run();CHECK(Replies==was);settled();
 dump_job(NULL,DUMP_JOB_BEGIN,NULL);dump_tick(NULL);
}
#include "dump_shot_test.inc"
static uint32_t rnd(void){static uint32_t s=2463534242u;s^=s<<13;s^=s>>17;return s^=s<<5;}
/* Random commands, requests, clock and faults. The fakes refuse every read outside the open segment. */
static void fuzz(void){
 uint32_t s=1;unsigned opened=0,refused=0,pictures=0,shots=0;show_reset();
 for(unsigned i=0;i<200000;i++){
  unsigned k=rnd()%16;Gate=rnd()%50?0:1+rnd()%6;HoldBusy=rnd()%40==0;NoBig=rnd()%40==0;SendFails=rnd()%60==0;PostFails=rnd()%80==0;
  if(k==0){TDDReply r=ask((TDDCommand){.op=TDD_OP_HELLO,.sequence=++Sequence});if(!r.result)s=r.session;}
  else if(k<6){
   unsigned region=rnd()%12;uint32_t size=region<TDD_REGIONS?tdd_regions[region].bytes:rnd(),at=rnd(),n=rnd();
   if(rnd()%4){at=rnd()%size/2048*2048;n=(1+rnd()%30)*2048;}
   if(region==0&&rnd()%2){at=0;n=TDD_INVENTORY_MAX;FileCount=(int)(rnd()%20);}
   TDDReply r=segment(rnd()%30?s:rnd()|1,region,at,n,rnd()%8?1:0);if(r.result)refused++;else opened++;
  }else if(k<12){TDDJob j={.offset=rnd()%3?rnd()%65536:rnd(),.length=rnd()%3?rnd()%60000:rnd(),.id=rnd()};if(State&&rnd()%8)memcpy(j.uuid,State->x.uuid,sizeof j.uuid);(void)dump_io_post(rnd()%9?DUMP_JOB_CHUNK:DUMP_JOB_STATE,&j);}
  else if(k==12&&s)ask((TDDCommand){.op=TDD_OP_CANCEL,.session=s,.sequence=++Sequence});
  else if(k==13&&rnd()%2){   /* a screenshot between everything else, with a display that moves, goes dark and is covered */
   ShotGate=rnd()%30?0:TDD_R_LOCKED;Screen.panel=rnd()%20!=0;Uncovered=rnd()%9!=0;Screen.waiting=rnd()%5==0;Screen.compose+=rnd()%3==0;
   if(shoot(rnd()%2).result==TDD_R_OK)shots++;
   if(rnd()%2){uint32_t t=Now;for(unsigned n=rnd()%12;n;n--){Now+=250;dump_tick(State);run();}Now=t+250;}
   if(State&&State->x.answered)pictures++;
   if(State&&State->shot&&rnd()%3==0)ask((TDDCommand){.op=TDD_OP_CANCEL,.session=State->shot_session,.sequence=++Sequence});
  }
  else{Now+=rnd()%9?rnd()%3000:40000;dump_tick(State);}
  for(unsigned n=rnd()%6;n&&one();n--);
  if(Tail-Head>40)run();
 }
 Gate=0;show_reset();HoldBusy=NoBig=SendFails=PostFails=false;
 for(unsigned i=0;i<200;i++){run();Now+=1000;dump_tick(State);}
 run();settled();CHECK(opened>3000&&refused>3000&&shots>500&&pictures>100);printf("dump-core fuzz: %u segments, %u refusals, %u flash reads, none outside its segment; %u screenshots, %u seen being served\n",opened,refused,Reads,shots,pictures);
}
static void codec(void){   /* every one-bit change and wrong length is refused */
 uint8_t raw[32],bad[32],wire[74],out[32];TDDCommand q={.op=TDD_OP_SEGMENT,.session=9,.sequence=4,.region=5,.flags=1,.offset=0x1000,.length=0x800},c;
 tdq_encode(raw,&q);CHECK(tdq_decode(raw,32,&c)&&!memcmp(&c,&q,sizeof c)&&!tdq_decode(raw,31,&c));
 for(unsigned i=0;i<256;i++){memcpy(bad,raw,32);bad[i/8]^=1u<<(i&7);CHECK(!tdq_decode(bad,32,&c));}
 tdd_carrier(wire,raw,false);for(unsigned n=0;n<74;n++)CHECK(!tdd_uncarrier(wire,n,out,false));
 for(unsigned i=0;i<74;i++){wire[i]^=0x80;CHECK(!tdd_uncarrier(wire,74,out,false));wire[i]^=0x80;}
 TDDCommand no[]={{.op=0,.session=1,.sequence=1},{.op=TDD_OP_END,.session=1,.sequence=1},{.op=1,.session=1,.sequence=1},{.op=2,.sequence=1},{.op=3,.session=1,.sequence=0},{.op=2,.session=1,.sequence=1,.offset=1},{.op=4,.session=1,.sequence=1,.region=1},{.op=3,.session=1,.sequence=1,.flags=2}};
 for(size_t i=0;i<sizeof no/sizeof *no;i++){tdq_encode(raw,&no[i]);CHECK(!tdq_decode(raw,32,&c));}
}
int main(void){
 codec();md5();table();serving();pacing();altered();inventory();refusals();clock_and_cancel();shots();fuzz();
 puts("dump-core: PASS (codec, MD5, region table, serving, pacing, inventory, refusals, clock, screenshot, fuzz)");return 0;
}
