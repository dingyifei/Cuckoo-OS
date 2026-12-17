/* The backup status word on a fake file system: the probe (backup_probe.c), the wire (diagnostics.c) and the verdict
 * (backup_word.c). Host only; no device, no file I/O: every file below is a table row. */
#include "diagnostics-v1/backup_probe.h"
#include "diagnostics-v1/backup_word.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {const char *path;uint64_t size;const uint8_t *data;size_t len;int err;} File;   /* err: 0, or -5 (EIO) */
#define FILES_MAX 48
typedef struct {File f[FILES_MAX];unsigned n;uint32_t now,step,stats,reads,volumes;bool volume_ok,data_ok;uint64_t total,available;const char *last_read;} FS;
static FS fs;
static const uint8_t erased[4]={0xff,0xff,0xff,0xff},stamped[4]={0x1c,0xec,0x57,0xbe},manifest_text[]="";
static File *find(const char *p){for(unsigned i=0;i<fs.n;i++)if(!strcmp(fs.f[i].path,p))return &fs.f[i];return NULL;}
static int f_stat(void *ctx,const char *p,uint64_t *bytes){(void)ctx;fs.stats++;fs.now+=fs.step;File *f=find(p);if(!f)return TD_BK_ABSENT;if(f->err)return f->err;*bytes=f->size;return 0;}
static int f_read(void *ctx,const char *p,uint8_t *buf,size_t cap,size_t *got){
 (void)ctx;fs.reads++;fs.now+=fs.step;fs.last_read=p;File *f=find(p);if(!f)return TD_BK_ABSENT;if(f->err)return f->err;
 size_t n=f->len<cap?f->len:cap;memcpy(buf,f->data,n);*got=n;return 0;
}
static bool f_volume(void *ctx,const char *p,uint64_t *t,uint64_t *a){(void)ctx;fs.volumes++;bool data=!strcmp(p,"/mnt/nand_data");assert(data||!strcmp(p,"/mnt/nand_ota"));if(!(data?fs.data_ok:fs.volume_ok))return false;*t=fs.total;*a=fs.available;return true;}
static uint32_t f_clock(void *ctx){(void)ctx;return fs.now;}
static const TDBackupIO io={f_stat,f_read,f_volume,f_clock,NULL,NULL};
static void add(const char *path,uint64_t size,const uint8_t *data,size_t len){assert(fs.n<FILES_MAX);fs.f[fs.n++]=(File){path,size,data,len,0};}
static void drop(const char *path){for(unsigned i=0;i<fs.n;i++)if(!strcmp(fs.f[i].path,path)){fs.f[i]=fs.f[--fs.n];return;}assert(0);}
static char manifest[16384];
#define ADD(...) (n+=(size_t)snprintf(manifest+n,sizeof manifest-n,__VA_ARGS__))
/* The stock 1.0.6.11 manifest's shape: 16 items, 7 of them BurnMode 1 or 2 (sizes from the stock OtaFileInfo.json). */
static const struct {const char *name;int mode;uint32_t size;} stock[]={
 {"nuttx_audio.bin",1,1461920},{"cb_fw_venus.bin",3,114592},{"bt_controller.bin",3,632384},{"nuttx_ap.bin",1,7967244},
 {"ota_installer_progress.bin",3,5616},{"images.bin",3,390937},{"lotties.bin",3,661305},{"nuttx_bth.bin",1,1250856},
 {"fac_test_img.bin",3,1821552},{"nuttx_apc1.bin",1,1442112},{"nuttx_ota.bin",1,536384},{"smf.json",2,23556},
 {"pil_algo_vad_demo.dll",2,433900},{"pil_algo_wakeup_dll_nand.dll",3,287560},{"pil_algo_up_demo_nand.dll",3,504388},{"amap_rtos_sdk",3,775548}};
#define STOCK_N (sizeof stock/sizeof *stock)
static char paths[STOCK_N][64];
static void write_manifest(const char *ota_mode){
 size_t n=0;ADD("[\n");
 for(unsigned i=0;i<STOCK_N;i++){
  const char *mode=!strcmp(stock[i].name,"nuttx_ota.bin")&&ota_mode?ota_mode:NULL;char m[8];if(!mode){snprintf(m,sizeof m,"%d",stock[i].mode);mode=m;}
  ADD("  {\n    \"Name\": \"%s\",\n    \"Size\": %u,\n    \"Md5\": \"48875f980a99b02cc4604e7713f43a52\",\n    \"BurnMode\": %s,\n    \"BurnAddr\": \"0\",\n    \"BurnPath\": \"\"\n  }\n%s",
   stock[i].name,(unsigned)stock[i].size,mode,i+1<STOCK_N?",\n":"");
 }
 ADD("]\n");
}
static void set_manifest(const char *text){File *f=find("/mnt/nand_ota/OtaFileInfo.json");size_t n=strlen(text);if(f){f->data=(const uint8_t *)text;f->len=n;f->size=n;}else add("/mnt/nand_ota/OtaFileInfo.json",n,(const uint8_t *)text,n);}
/* A seeded backup: the manifest and every BurnMode 1/2 member, images with the erased start word. */
static void seed(void){
 memset(&fs,0,sizeof fs);fs.step=1;fs.volume_ok=fs.data_ok=true;fs.total=144u*131072u;fs.available=fs.total-13200000u;
 write_manifest(NULL);set_manifest(manifest);
 for(unsigned i=0;i<STOCK_N;i++)if(stock[i].mode!=3){snprintf(paths[i],sizeof paths[i],"/mnt/nand_ota/%s",stock[i].name);add(paths[i],stock[i].size,erased,4);}
}
static uint8_t scratch[TD_BK_SCRATCH] __attribute__((aligned(8)));
static TDBackupWord probe(void){TDBackupWord w;memset(scratch,0xa5,sizeof scratch);td_backup_probe(&io,scratch,sizeof scratch,&w);return w;}
/* A status sample from glasses with caps bit 17 that carries w, through the wire and back. */
static TDSample through_wire(TDBackupWord w){
 TDSample s;memset(&s,0,sizeof s);s.build=TD_BUILD_TMG6;s.kind=TD_STATUS;s.session=7;s.sequence=1;s.caps=TD_CAPS_SENT;s.detent=TK_DETENT_DEFAULT;
 s.extension_valid=TD_EXT_BACKUP;s.backup=w;uint8_t wire[TD_WIRE_BYTES];assert(td_encode(&s,wire,sizeof wire));
 TDSample d;assert(td_decode(wire,sizeof wire,&d));assert(!memcmp(&d.backup,&w,sizeof w));return d;
}
static enum TDBackupVerdict verdict(TDBackupWord w,enum TDBackupReason *r){TDSample d=through_wire(w);return td_backup_verdict(&d,r);}
static void expect(enum TDBackupVerdict v,enum TDBackupReason r,const char *what){
 TDBackupWord w=probe();enum TDBackupReason got;enum TDBackupVerdict gv=verdict(w,&got);
 if(gv!=v||got!=r){fprintf(stderr,"FAIL %s: verdict %d reason %d, want %d %d (flags 0x%x items %u members %u present %u missing %u failed %u)\n",what,gv,got,v,r,w.flags,w.items,w.members,w.present,w.missing,w.failed);exit(1);}
}
/* ---- the resumable pass: queries, each with its own time ---- */
static TDBackupPass pass;static unsigned knowns,allocs;static bool known_set=true;static uint64_t known_wrong;
static bool known(void *ctx,const char *name,size_t n,const uint8_t *data,uint64_t bytes){
 (void)ctx;(void)n;if(!name){knowns++;assert(data);return known_set;}assert(!data);return bytes!=known_wrong;
}
static uint32_t manifest_ms,file_ms;
static int t_stat(void *ctx,const char *p,uint64_t *b){int r=f_stat(ctx,p,b);if(strstr(p,"/mnt/nand_ota/")==p&&strcmp(p,"/mnt/nand_ota/OtaFileInfo.json")&&!strstr(p,"adopting"))fs.now+=file_ms;return r;}
static int t_read(void *ctx,const char *p,uint8_t *b,size_t c,size_t *g){int r=f_read(ctx,p,b,c,g);if(!strcmp(p,"/mnt/nand_ota/OtaFileInfo.json"))fs.now+=manifest_ms;return r;}
static const TDBackupIO tio={t_stat,t_read,f_volume,f_clock,known,NULL};
static void forget(void){free(pass.scratch);memset(&pass,0,sizeof pass);}   /* what hooks.c light_drop does */
/* As diagnostics_service.c backup_word. */
static TDBackupWord query(void){
 TDBackupWord w;
 if(!td_backup_kept(&tio,&pass,&w)){
  if(!pass.scratch){assert(!posix_memalign(&pass.scratch,8,TD_BK_SCRATCH));memset(pass.scratch,0xa5,TD_BK_SCRATCH);allocs++;}
  td_backup_step(&tio,&pass,&w);if(pass.stage!=TD_BK_OPEN){free(pass.scratch);pass.scratch=NULL;}
 }
 (void)through_wire(w);return w;
}
static void start(uint32_t manifest_cost,uint32_t file_cost){forget();seed();fs.step=0;manifest_ms=manifest_cost;file_ms=file_cost;knowns=allocs=0;known_set=true;known_wrong=0;}
/* Queries until the pass is done; each must finish at least one more file. */
static unsigned finish(TDBackupWord *w){
 unsigned n=0,done=0;
 for(;;){
  uint32_t from=fs.now;*w=query();n++;unsigned now=w->present+w->missing;assert(now>done&&w->failed<=w->present);
  assert(fs.now-from<TD_BK_BUDGET_MS+file_ms||now==done+1);   /* at most one file past the cap */
  done=now;if(!(w->flags&TD_BK_TIME))return n;
  assert(w->members==7&&done<7&&pass.stage==TD_BK_OPEN&&pass.scratch);
 }
}
static void pass_tests(void){
 TDBackupWord w,all;
 start(0,170);unsigned n=finish(&w);assert(n==3&&w.present==7&&w.bytes==13115972u&&w.ms==7*170&&pass.match&&knowns==1&&allocs==1&&!pass.scratch);all=w;
 assert(fs.reads==4&&fs.volumes==2);   /* the manifest once, three heads, over the whole pass */
 /* Kept: one stat a query, the same word. */
 uint32_t stats=fs.stats,reads=fs.reads;for(unsigned i=0;i<5;i++){w=query();assert(!memcmp(&w,&all,sizeof w));}assert(fs.stats==stats+5&&fs.reads==reads&&fs.volumes==2&&allocs==1);
 start(170,170);n=finish(&w);assert(n>=3&&n<=4);
 start(499,170);w=query();assert(knowns==1&&w.present==1);
 start(900,170);w=query();assert(w.present==1&&(w.flags&TD_BK_TIME)&&!knowns&&!pass.asked&&pass.prep==900);   /* the receipt waits */
 (void)query();assert(knowns==1&&pass.asked&&!pass.prep);{unsigned before=pass.word.present;do{w=query();assert(w.present>before);before=w.present;}while(w.flags&TD_BK_TIME);}assert(w.present==7&&pass.match&&knowns==1);
 start(900,0);known_wrong=23556;w=query();assert(w.present==1);while(w.flags&TD_BK_TIME)w=query();assert(w.present==7&&!pass.match);   /* also a size seen before the receipt */
 start(900,0);known_wrong=1461920;w=query();assert(w.present==1);while(w.flags&TD_BK_TIME)w=query();assert(w.present==7&&!pass.match);
 start(900,600);n=finish(&w);assert(n==7&&n<=1+8&&w.ms==900+7*600);   /* the first query and the phone's eight re-asks */
 /* A missing, a failed and an unreadable member in an unfinished pass: the three counts stay exact. */
 start(0,170);drop("/mnt/nand_ota/nuttx_audio.bin");find("/mnt/nand_ota/nuttx_ap.bin")->data=stamped;w=query();assert(w.missing==1&&w.present==2&&w.failed==1&&(w.flags&TD_BK_TIME));
 finish(&w);assert(w.missing==1&&w.present==6&&w.failed==1&&!pass.match);
 start(0,600);find("/mnt/nand_ota/nuttx_audio.bin")->err=-5;w=query();assert(w.present==1&&!w.missing&&(w.flags&TD_BK_UNSURE));   /* it goes on to one that counts */
 finish(&w);assert(w.present==6&&(w.flags&TD_BK_UNSURE)&&pass.stage==TD_BK_NONE&&!pass.match);stats=fs.stats;(void)query();assert(fs.stats>stats+1);   /* not kept: asked again */
 /* Dropped, done or not: the next query starts over and mixes nothing. */
 for(unsigned half=0;half<2;half++)for(unsigned why=0;why<4;why++){
  start(0,170);if(half)(void)query();else finish(&w);
  if(why==0)forget();                                                               /* the worker, a transfer, the confirm */
  if(why==1){write_manifest(" 1");set_manifest(manifest);}                          /* another size */
  if(why==2)drop("/mnt/nand_ota/OtaFileInfo.json");
  if(why==3)find("/mnt/nand_ota/OtaFileInfo.json")->err=-5;
  drop("/mnt/nand_ota/nuttx_audio.bin");                                            /* the first one: already counted as present */
  w=query();if(why<2){if(w.flags&TD_BK_TIME)finish(&w);assert(w.missing==1&&w.present==6&&knowns==2);}
  else assert(!w.members&&!w.present&&!w.bytes&&!(w.flags&TD_BK_TIME)&&!pass.match&&!(w.flags&TD_BK_READ));
 }
 start(0,0);drop("/mnt/nand_ota/OtaFileInfo.json");w=query();assert(!w.flags||w.flags==TD_BK_VOLUME);seed();fs.step=0;w=query();assert(w.present==7);   /* a manifest that appears */
 /* Not the running build's set: the manifest isn't the receipt's, or one size. */
 start(0,0);known_set=false;finish(&w);assert(w.present==7&&!pass.match);
 start(0,0);known_wrong=23556;finish(&w);assert(!pass.match);
 /* Not kept before an adopt. */
 start(0,0);add("/mnt/nand_data/ota/OtaFileInfo.json",10,NULL,0);add("/mnt/nand_data/ota/OtaValidationConfirmed",1,NULL,0);finish(&w);assert((w.flags&TD_BK_ADOPT_OWED)&&pass.stage==TD_BK_NONE);
 /* No scratch: nothing read. */
 forget();seed();td_backup_step(&tio,&pass,&w);assert(w.flags==TD_BK_UNSURE&&!fs.stats&&!fs.reads);
 puts("PASS resumable pass: every query finishes a file, 3 queries at 170 ms a file, kept results cost one stat, nothing mixed");
}
int main(void){
 pass_tests();
 /* 1. A complete stock-shaped backup. */
 seed();TDBackupWord w=probe();
 assert(w.flags==(TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME));
 assert(w.items==16&&w.members==7&&w.present==7&&!w.missing&&!w.failed&&w.bytes==13115972u);
 assert(w.total_kib==18432&&w.free_kib==(uint16_t)((144u*131072u-13200000u)/1024u));
 assert(fs.volumes==2&&fs.reads==4);   /* the manifest and the three image heads: nothing else is opened */
 expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"complete");
 /* 2. An emptied partition: missing. */
 seed();for(unsigned i=fs.n;i-->0;)drop(fs.f[i].path);
 w=probe();assert(w.flags==TD_BK_VOLUME&&!w.items&&!w.bytes);expect(TD_BACKUP_MISSING,TD_BKR_NO_MANIFEST,"emptied");
 /* A partition that is not mounted answers "no such file" for every path: never missing, never complete. */
 fs.volume_ok=false;w=probe();assert(w.flags==TD_BK_UNSURE&&!w.total_kib);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"backup partition not mounted");
 {TDSample d=through_wire((TDBackupWord){0});enum TDBackupReason r;assert(td_backup_verdict(&d,&r)==TD_BACKUP_CANNOT_TELL&&r==TD_BKR_UNSURE);}   /* the word of glasses from before this check: the phone's verdict alone decides */
 seed();fs.data_ok=false;w=probe();assert(w.flags==(TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME|TD_BK_UNSURE));expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"data partition not mounted");
 drop("/mnt/nand_ota/nuttx_bth.bin");expect(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_MISSING,"data partition not mounted, a member missing");
 seed();for(unsigned i=fs.n;i-->0;)drop(fs.f[i].path);fs.data_ok=false;expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"empty, data partition not mounted");
 /* A whole, readable backup is complete even when the volume call fails: the files themselves show the mount. */
 seed();fs.volume_ok=false;w=probe();assert(!(w.flags&TD_BK_UNSURE));expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"complete, no volume answer");
 seed();fs.data_ok=false;add("/mnt/nand_data/ota/OtaFileInfo.json",10,NULL,0);expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"a staged package shows the data partition");
 /* 3. Members. */
 seed();drop("/mnt/nand_ota/nuttx_bth.bin");w=probe();assert(w.present==6&&w.missing==1);expect(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_MISSING,"bth missing");
 seed();find("/mnt/nand_ota/nuttx_ap.bin")->data=stamped;w=probe();assert(w.failed==1);expect(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_FAILS,"ap stamped");
 seed();find("/mnt/nand_ota/nuttx_apc1.bin")->len=3;expect(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_FAILS,"apc1 head short");
 /* Every size limit of the installer, written out here and not taken from backup_probe.c: usable at the limit, not one byte over. */
 static const struct {const char *path;uint32_t limit;} limits[]={
  {"/mnt/nand_ota/nuttx_ap.bin",0x9f0000},{"/mnt/nand_ota/nuttx_apc1.bin",0x200000},{"/mnt/nand_ota/nuttx_audio.bin",0x1d0000},{"/mnt/nand_ota/nuttx_bth.bin",0x180000},
  {"/mnt/nand_ota/nuttx_ota.bin",0xa0000},{"/mnt/nand_ota/smf.json",0x8000},{"/mnt/nand_ota/pil_algo_vad_demo.dll",0xf3000}};
 seed();assert(sizeof limits/sizeof *limits==probe().members);   /* none of the members is left out */
 for(unsigned i=0;i<sizeof limits/sizeof *limits;i++){
  char what[96];snprintf(what,sizeof what,"%s at its limit",limits[i].path);seed();find(limits[i].path)->size=limits[i].limit;expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,what);
  snprintf(what,sizeof what,"%s one byte over its limit",limits[i].path);seed();find(limits[i].path)->size=limits[i].limit+1;expect(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_FAILS,what);
 }
 seed();find("/mnt/nand_ota/nuttx_audio.bin")->data=stamped;expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"audio has no start-word check");
 seed();find("/mnt/nand_ota/nuttx_audio.bin")->size=0;expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"empty member");
 seed();find("/mnt/nand_ota/nuttx_ota.bin")->err=-5;expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"member stat error");
 seed();find("/mnt/nand_ota/nuttx_ap.bin")->err=-5;find("/mnt/nand_ota/nuttx_bth.bin")->size=0x200000;expect(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_FAILS,"a definite failure beats an unsure one");
 /* 4. The installer image entry. */
 seed();write_manifest("2");set_manifest(manifest);expect(TD_BACKUP_INCOMPLETE,TD_BKR_NO_INSTALLER,"nuttx_ota.bin BurnMode 2");
 seed();write_manifest("3");set_manifest(manifest);w=probe();assert(w.members==6);expect(TD_BACKUP_INCOMPLETE,TD_BKR_NO_INSTALLER,"nuttx_ota.bin BurnMode 3");
 seed();write_manifest("1.9");set_manifest(manifest);expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"BurnMode 1.9 truncates to 1");
 seed();write_manifest("1e0");set_manifest(manifest);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"BurnMode with an exponent");
 seed();write_manifest("\"1\"");set_manifest(manifest);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"BurnMode as a string");
 seed();set_manifest("[{\"Name\":\"nuttx_o\\u0074a.bin\",\"BurnMode\":1}]");expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"escaped name");
 seed();set_manifest("[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1},{\"Name\":\"nuttx_ap.bin\",\"BurnMode\":1}]");w=probe();assert(w.items==2&&w.members==2&&w.present==2);expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"two members");
 seed();set_manifest("[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1,\"Name\":\"x\",\"BurnMode\":3}]");expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"first key wins");
 seed();set_manifest("[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1},{\"Name\":\"unknown.bin\",\"BurnMode\":1}]");add("/mnt/nand_ota/unknown.bin",10,erased,4);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"no known window");
 seed();set_manifest("[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1},7]");expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"an item that is not an object");
 /* 5. The manifest itself. */
 seed();set_manifest("[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1}");expect(TD_BACKUP_INCOMPLETE,TD_BKR_NOT_ARRAY,"unclosed array");
 seed();set_manifest("{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1}");expect(TD_BACKUP_INCOMPLETE,TD_BKR_NOT_ARRAY,"root object");
 seed();set_manifest("");expect(TD_BACKUP_INCOMPLETE,TD_BKR_NOT_ARRAY,"empty file");
 seed();set_manifest("[1,]");expect(TD_BACKUP_INCOMPLETE,TD_BKR_NOT_ARRAY,"trailing comma");
 seed();set_manifest("[]");expect(TD_BACKUP_INCOMPLETE,TD_BKR_NO_INSTALLER,"empty array");
 seed();write_manifest(NULL);strcat(manifest,"x");set_manifest(manifest);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"text after the array");
 seed();static const char nul[]="[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1}]\0";File *m=find("/mnt/nand_ota/OtaFileInfo.json");m->data=(const uint8_t *)nul;m->len=m->size=sizeof nul;expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"NUL byte");
 seed();set_manifest("[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1,\"x\":[[[[[[[[[1]]]]]]]]]}]");expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"nesting deeper than the reader");
 seed();set_manifest("[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1,\"x\":[[[[[1]]]]]}]");expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"nesting within the reader");
 seed();set_manifest("[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":01}]");expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"leading zero");
 seed();static char big[TD_BK_BUFFER+2];memset(big,' ',sizeof big-1);big[0]='[';big[sizeof big-2]=']';set_manifest(big);w=probe();assert(w.flags&TD_BK_TOO_BIG&&!(w.flags&TD_BK_READ)&&fs.reads==0);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_TOO_BIG,"too big");
 seed();find("/mnt/nand_ota/OtaFileInfo.json")->size+=1;expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNREADABLE,"changed between stat and read");
 seed();find("/mnt/nand_ota/OtaFileInfo.json")->err=-5;w=probe();assert(!(w.flags&TD_BK_MANIFEST)&&(w.flags&TD_BK_UNSURE));expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"manifest stat error");
 /* 6. Adopt state. */
 seed();add("/mnt/nand_data/ota/OtaFileInfo.json",10,NULL,0);expect(TD_BACKUP_COMPLETE,TD_BKR_NONE,"a staged package alone owes no adopt");
 add("/mnt/nand_data/ota/OtaValidationConfirmed",10,NULL,0);w=probe();assert(w.flags&TD_BK_ADOPT_OWED);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_ADOPT,"adopt owed");
 seed();add("/mnt/nand_ota/.OtaFileInfo.json.adopting",10,NULL,0);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_ADOPT,"adopting");
 /* 7. Bounds: the time budget, the member cap, the scratch. */
 seed();fs.step=100;w=probe();assert((w.flags&TD_BK_TIME)&&w.present<7&&w.ms>=TD_BK_BUDGET_MS);expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"time budget");
 {seed();static char many[4096];size_t n=(size_t)snprintf(many,sizeof many,"[{\"Name\":\"nuttx_ota.bin\",\"BurnMode\":1}");
  for(unsigned i=0;i<40;i++)n+=(size_t)snprintf(many+n,sizeof many-n,",{\"Name\":\"smf.json\",\"BurnMode\":2}");snprintf(many+n,sizeof many-n,"]");
  set_manifest(many);w=probe();assert(w.items==41&&w.members==TD_BK_MEMBERS_MAX&&(w.flags&TD_BK_UNSURE));expect(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,"member cap");}
 seed();{TDBackupWord x;td_backup_probe(&io,scratch,TD_BK_SCRATCH-1,&x);assert(x.flags==TD_BK_UNSURE&&!fs.stats&&!fs.reads);td_backup_probe(&io,scratch+1,TD_BK_SCRATCH-1,&x);assert(x.flags==TD_BK_UNSURE&&!fs.stats);}
 /* 8. The wire: refusals and the caps. */
 {seed();TDBackupWord good=probe();TDSample s;memset(&s,0,sizeof s);s.build=TD_BUILD_TMG6;s.kind=TD_STATUS;s.session=7;s.sequence=1;s.caps=TD_CAPS_SENT;s.detent=TK_DETENT_DEFAULT;s.extension_valid=TD_EXT_BACKUP;s.backup=good;
  uint8_t wire[TD_WIRE_BYTES];TDSample d;assert(td_encode(&s,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d));
  s.caps=TD_CAPS_TMG24;assert(!td_encode(&s,wire,sizeof wire));s.caps=TD_CAPS_SENT;                     /* the word needs bit 17 */
  s.kind=TD_SAMPLE;assert(!td_encode(&s,wire,sizeof wire));s.kind=TD_STATUS;                                /* and a status reply */
  s.backup.flags|=1u<<13;assert(!td_encode(&s,wire,sizeof wire));s.backup=good;                             /* the first flag past the refresh state */
  s.backup.missing=1;assert(!td_encode(&s,wire,sizeof wire));s.backup=good;                                 /* present+missing>members */
  s.backup.failed=8;assert(!td_encode(&s,wire,sizeof wire));s.backup=good;
  s.backup.free_kib=s.backup.total_kib+1;assert(!td_encode(&s,wire,sizeof wire));s.backup=good;
  s.backup.flags&=~TD_BK_READ;assert(!td_encode(&s,wire,sizeof wire));s.backup=good;                         /* ARRAY without READ */
  s.extension_valid=0;assert(!td_encode(&s,wire,sizeof wire));s.backup=(TDBackupWord){0};assert(td_encode(&s,wire,sizeof wire));   /* no word: all zero */
  assert(td_decode(wire,sizeof wire,&d)&&td_backup_verdict(&d,NULL)==TD_BACKUP_CANNOT_TELL);
  s.caps=TD_CAPS_TMG24;assert(td_encode(&s,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d));                   /* TMG24 glasses still decode */
  {enum TDBackupReason r;assert(td_backup_verdict(&d,&r)==TD_BACKUP_CANNOT_TELL&&r==TD_BKR_NOT_REPORTED);}
  s.caps=TD_CAPS_SENT;s.extension_valid=TD_EXT_BACKUP;s.backup=good;assert(td_encode(&s,wire,sizeof wire));wire[251]=1;
  {uint32_t c=td_crc(wire,252);for(unsigned i=0;i<4;i++)wire[252+i]=(uint8_t)(c>>(8*i));}assert(!td_decode(wire,sizeof wire,&d));  /* the last reserved byte */
  s.caps=TD_CAPS_SENT|(TD_BITS_KNOWN+1u);assert(!td_encode(&s,wire,sizeof wire));                                     /* the first bit past the list (firmware/status-bits.json) stays unknown */
  static TDDiagnostics dg;td_init(&dg,TD_BUILD_TMG6);assert(td_start(&dg,9,0,1000));TDSample live;assert(td_sample(&dg,10,true,NULL,NULL,NULL,&live)&&live.caps==TD_CAPS_SENT&&!live.extension_valid);
 }
 printf("backup probe PASS: complete, missing, incomplete (6 kinds), cannot tell (17 kinds), wire refusals; fake file system only\n");
 (void)manifest_text;return 0;
}
