/* What one whole refresh costs, with the real member sizes, over the real storage, worker and core code: the caps of the
 * manager's amendment 3 (RULING-2), and where the time limits cut on slow flash. Files are host memory; every stock call
 * is counted, and simulated time passes per file read call and per byte. The figures say nothing about real NAND.
 * Usage: cost_test [table]: "table" also prints the counts and the outcome per simulated speed. */
#include "worker.h"
#include <CommonCrypto/CommonDigest.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {int n;uint8_t *d;} File;
static File f[RS_FILES],live;
static const unsigned bytes[BR_MANIFEST]={1461920,10150000,1279232,1449368,537376,24021,433452};   /* an update's members */
static struct {unsigned statfs,lstat,opens,reads,writes,sleeps;uint64_t read,wrote,nor;} c;
static struct {double call_us,file_us_kb,nor_us_kb,write_us_kb,data_statfs_us;} cost;   /* per file read call; per KiB read or written; per KiB of NOR; per KiB written on top */
static double now_us;
static BRTable table;static RWTask task;static RSStore st;
static int id(const char *p){for(int i=0;i<RS_FILES;i++){const char *q=rs_path((unsigned)i);if(q&&!strcmp(q,p))return i;}abort();}
static void drop(int i){free(f[i].d);f[i].d=NULL;}
static void passes(unsigned n){now_us+=cost.file_us_kb*n/1024;}
/* Any open counts, for reading, for writing and for a sync of an existing file. */
/* The owner's backup partition: 144 blocks, 118 in use with the old set. */
static int mount(void *x,unsigned v,RSVolume *m){(void)x;c.statfs++;if(v==RS_DATA)now_us+=cost.data_statfs_us;m->type=RS_LITTLEFS;m->block=131072;m->free=26;return 0;}
static int size(void *x,const char *p){(void)x;c.lstat++;int i=id(p);return f[i].d?f[i].n:BR_ABSENT;}
static int read_at(void *x,const char *p,unsigned o,void *d,unsigned n){(void)x;(void)p;(void)o;(void)d;(void)n;abort();}
static int reading;
static int open_(void *x,const char *p){(void)x;c.opens++;reading=id(p);return f[reading].d?500:BR_ABSENT;}
static int read_(void *x,int fd,unsigned o,void *d,unsigned n,bool seek){
 (void)x;(void)seek;assert(fd==500);c.reads++;now_us+=cost.call_us;File *g=f+reading;
 if(o+n>(unsigned)g->n)return -5;
 memcpy(d,g->d+o,n);c.read+=n;passes(n);return (int)n;
}
static int create(void *x,const char *p,unsigned a,unsigned m){(void)x;(void)a;(void)m;c.opens++;int i=id(p);assert(!f[i].d);f[i].d=malloc(0x9f0000);f[i].n=0;return i;}
static int write_(void *x,int fd,const void *s,unsigned n){(void)x;c.writes++;c.wrote+=n;memcpy(f[fd].d+f[fd].n,s,n);f[fd].n+=(int)n;passes(n);now_us+=cost.write_us_kb*n/1024;return (int)n;}
static int sync_(void *x,int fd){(void)x;(void)fd;return 0;}
static int close_(void *x,int fd){(void)x;(void)fd;return 0;}
static int sync_old(void *x,const char *p){(void)x;(void)p;c.opens++;return 0;}
static int unlink_(void *x,const char *p){(void)x;int i=id(p);if(!f[i].d)return BR_ABSENT;drop(i);return 0;}
static int rename_(void *x,const char *a,const char *b){(void)x;int i=id(a),j=id(b);assert(f[i].d&&!f[j].d);f[j]=f[i];f[i].d=NULL;return 0;}
static int prepare(void *x){(void)x;return 0;}
static const RSVfs api={mount,size,read_at,create,write_,sync_,close_,sync_old,unlink_,rename_,prepare,open_,read_};

static uint32_t ms(void *x){(void)x;return (uint32_t)(now_us/1000);}
static bool yes(void *x){(void)x;return true;}
static bool no(void *x){(void)x;return false;}
static void sleep_(void *x,unsigned n){(void)x;c.sleeps++;now_us+=n*1000.0;}
static bool vote(void *x,unsigned k,unsigned l,unsigned n){(void)x;(void)k;(void)l;(void)n;return true;}
static bool release(void *x,unsigned k){(void)x;(void)k;return true;}
static bool spawn(void *x,unsigned a,unsigned b,RWEntry e,void *g){(void)x;(void)a;(void)b;(void)e;(void)g;return true;}
static bool nor(void *x,unsigned o,void *d,unsigned n){(void)x;c.nor+=n;now_us+=cost.nor_us_kb*n/1024;memcpy(d,live.d+o,n);return true;}
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
static CC_SHA256_CTX sha;static CC_MD5_CTX md5;static bool with;
static bool hash_init(void *x,bool m){(void)x;with=m;CC_SHA256_Init(&sha);CC_MD5_Init(&md5);return true;}
static bool hash_update(void *x,const void *p,unsigned n){(void)x;CC_SHA256_Update(&sha,p,n);if(with)CC_MD5_Update(&md5,p,n);return true;}
static bool hash_final(void *x,uint8_t *s,uint8_t *m){(void)x;CC_SHA256_Final(s,&sha);if(m)CC_MD5_Final(m,&md5);return true;}
static void walk(void *x,RWVisit v,void *a){(void)x;(void)v;(void)a;}
static RWEnd last;
static void ended(void *x,const RWEnd *e){(void)x;last=*e;}
static const RWOps ops={ms,yes,no,sleep_,vote,release,spawn,nor,hash_init,hash_update,hash_final,yes,yes,walk,NULL,ended,NULL};

static void fill(File *g,unsigned n,uint32_t seed){
 free(g->d);g->d=malloc(0x9f0000);g->n=(int)n;seed=seed*2654435761u+1;
 for(unsigned i=0;i<n;i++){seed=seed*1664525+1013904223;g->d[i]=(uint8_t)(seed>>24);}
 memset(g->d,255,4);
}
static uint32_t crc(const uint8_t *p,size_t n){uint32_t q=~0u;while(n--){q^=*p++;for(int j=0;j<8;j++)q=(q>>1)^((0u-(q&1u))&0xedb88320u);}return ~q;}
/* An old build's receipt over the backup as it stands. */
static void receipt(void){
 struct {uint32_t tag;BRPackage p;uint32_t crc;} r;memset(&r,0,sizeof r);
 r.tag=0x42520200u+BR_PUBLISHED;memset(r.p.build,9,32);
 for(unsigned i=0;i<BR_COUNT;i++){File *g=f+BR_DEST+i;r.p.member[i].bytes=(uint32_t)g->n;CC_SHA256(g->d,(CC_LONG)g->n,r.p.member[i].sha);}
 r.crc=crc((uint8_t *)&r,sizeof r-4);fill(f+BR_PUBLISHED,sizeof r,1);memcpy(f[BR_PUBLISHED].d,&r,sizeof r);
}
/* A staged update and a whole old backup whose AP differs, or all of it. */
static void world(bool all_differ){
 for(int i=0;i<RS_FILES;i++)drop(i);
 memset(&table,0,sizeof table);table.ap_bytes=bytes[BR_AP];table.length=1189;table.md5_at=400;
 memset(table.text,' ',table.length);memset(table.text+table.md5_at,'@',32);
 for(unsigned i=0,j=0;i<BR_MANIFEST;i++){
  fill(f+RS_STAGE+i,bytes[i],i+10);
  if(i!=BR_AP){table.companion[j].bytes=bytes[i];CC_SHA256(f[RS_STAGE+i].d,bytes[i],table.companion[j++].sha);}
  fill(f+BR_DEST+i,bytes[i]-(i==BR_AP?4096:0),all_differ||i==BR_AP?i+50:i+10);
 }
 fill(&live,bytes[BR_AP],BR_AP+10);memcpy(live.d,&(uint32_t){0xbe57ec1cu},4);
 fill(f+BR_DEST+BR_MANIFEST,1189,5);
}
/* One start: the app task's part. Without a fresh confirm (or after a refused attempt) stock deletes the stage. */
static bool boot(bool fresh){
 RWTask *slot=NULL;rs_init(&st,&api,NULL);
 assert(rw_service_init(&slot,&task,&st,&ops,NULL,&table,(uint8_t[32]){7}));
 bool granted=rs_reserve(&st,fresh)&&(!fresh||rs_retain(&st));
 for(int i=0;i<BR_MANIFEST;i++)drop(RS_STAGE+i);
 return granted&&rw_launch(&task);
}
static void show(const char *what){
 printf("%-34s statfs %3u  lstat %3u  opens %3u  read calls %6u  read %5.1f MB  written %5.1f MB  NOR %5.1f MB\n",what,c.statfs,c.lstat,c.opens,c.reads,c.read/1e6,c.wrote/1e6,c.nor/1e6);
}
/* Up to four starts of the worst case at one speed; returns the starts needed, 0 when it never verified. */
static unsigned starts(const char *speed,bool print,bool *old_whole){
 world(true);unsigned n=0;*old_whole=true;if(print)printf("%-24s",speed);
 for(unsigned b=1;b<=4;b++){
  now_us=0;if(!boot(b==1)){if(print)printf(" start %u: no attempt",b);break;}
  rw_worker_entry(&task);bool done=rw_result(&task)==RW_VERIFIED,manifest=f[BR_DEST+BR_MANIFEST].d!=NULL;
  assert(now_us<=RW_CEILING_MS*1000.0+2e6);
  if(print)printf(" start %u: %s at %.0f s%s",b,done?"verified":"stopped",now_us/1e6,done?"":manifest?", old backup whole;":", NO BACKUP;");
  if(done){n=b;break;}
  if(!manifest)*old_whole=false;
 }
 if(print)puts("");
 return n;
}
static void caps_at(uint64_t files){assert(c.statfs<=10&&c.opens<=60&&c.read<=files&&c.nor<=11000000);}
static void caps(void){caps_at(48000000);}

int main(int argc,char **argv){
 bool print=argc>1&&!strcmp(argv[1],"table");
 /* Worst case: nothing of the old backup can stay. Three passes over the package, one over the live AP. */
 unsigned package=0;for(unsigned i=0;i<BR_MANIFEST;i++)package+=bytes[i];
 world(true);memset(&c,0,sizeof c);assert(boot(true));
 assert(c.statfs==1);if(print)show("app task at the confirm");
 rw_worker_entry(&task);assert(rw_result(&task)==RW_VERIFIED);
 if(print)show("whole run, all seven differ");
 caps();assert(c.read/package==3&&c.read-3ull*package<60000&&c.nor-bytes[BR_AP]<BR_CHUNK&&c.wrote-package<20000);
 /* Only the AP differs, and the last receipt says so: the six others are kept, hashed before and after. */
 world(false);receipt();memset(&c,0,sizeof c);assert(boot(true));rw_worker_entry(&task);
 assert(rw_result(&task)==RW_VERIFIED&&task.copied==1);if(print)show("whole run, only the AP differs");
 caps();assert(c.wrote-bytes[BR_AP]<20000);
 /* A receipt that names the new content over files that don't have it is only a hint: they are hashed, refused, replaced. */
 for(unsigned sized=0;sized<2;sized++){   /* the AP has another size; or all seven have the right one. Each damaged file is read once more */
  world(false);if(sized)fill(f+BR_DEST+BR_AP,bytes[BR_AP],BR_AP+10);
  receipt();for(unsigned i=0;i<BR_MANIFEST;i++)f[BR_DEST+i].d[99]^=1;
  memset(&c,0,sizeof c);assert(boot(true));rw_worker_entry(&task);
  assert(rw_result(&task)==RW_VERIFIED&&task.copied==BR_MANIFEST);
  if(print)show(sized?"damaged, the receipt fits all":"damaged, the receipt fits six");
  caps_at(62000000);
 }
 /* A check of a backup that is already right. */
 memset(&c,0,sizeof c);assert(boot(false));rw_worker_entry(&task);
 assert(rw_result(&task)==RW_VERIFIED&&!task.copied);if(print)show("check only, nothing to write");
 caps();assert(c.read<package+20000u&&c.wrote<3000);
 /* Where the limits cut. KiB per us at 1 MB/s is 1024 us. NOR at 20 MB/s [assumed]. */
 bool whole;char name[40];
 for(double q=2;q<=14;q+=q<5?.5:3){
  memset(&cost,0,sizeof cost);cost.call_us=q*1000;snprintf(name,sizeof name,"%.1f ms a read call",q);unsigned n=starts(name,print,&whole);assert(n==1||(!n&&whole));
 }
 for(double r=4;r>.15;r=r>1?r-1:r>.5?r-.1:r-.05){
  memset(&cost,0,sizeof cost);cost.file_us_kb=1024/r;cost.nor_us_kb=51.2;snprintf(name,sizeof name,"%.2f MB/s read and write",r);
  unsigned n=starts(name,print,&whole);assert(n==1||(!n&&whole));   /* in time at the first start, or the old backup stays */
  if(r>=1)assert(n==1);
 }
 /* Writes slower than reads: the projection knows the read rate only, so the window takes longer than it says. Verified at the
  * first start, past 180 s or not, as long as the ceiling holds. */
 static const struct {double mb,slower;} uneven[]={{1,4},{.5,4},{.5,8}};
 for(unsigned i=0;i<sizeof uneven/sizeof *uneven;i++){
  memset(&cost,0,sizeof cost);cost.file_us_kb=1024/uneven[i].mb;cost.nor_us_kb=51.2;cost.write_us_kb=cost.file_us_kb*(uneven[i].slower-1);
  snprintf(name,sizeof name,"%.2f MB/s, writes 1/%.0f",uneven[i].mb,uneven[i].slower);unsigned n=starts(name,print,&whole);
  if(print)printf("%-24s the window: %u to %u ms of %u\n","",last.enter_ms,last.published_ms,last.run_ms);
  assert(n==1&&last.published_ms>last.enter_ms&&last.run_ms<RW_CEILING_MS);
  if(!i)assert(last.run_ms<RW_LIMIT_MS);
 }
 /* A statfs of the data volume walks the owner's recordings: seconds each, but no measure of the file speed. At 20 s each
  * the five still to come, with the files and the margin of 1.5, no longer fit: the old backup stays. */
 static const struct {double mb,statfs_s;unsigned want;} walks[]={{1,10,1},{1,15,1},{1,20,0},{.4,10,0},{.25,5,0}};
 for(unsigned i=0;i<sizeof walks/sizeof *walks;i++){
  memset(&cost,0,sizeof cost);cost.file_us_kb=1024/walks[i].mb;cost.nor_us_kb=1024/3.6;cost.data_statfs_us=walks[i].statfs_s*1e6;
  snprintf(name,sizeof name,"%.2f MB/s, statfs %.0f s",walks[i].mb,walks[i].statfs_s);unsigned n=starts(name,print,&whole);
  assert(n==walks[i].want&&whole);
  if(n)assert(last.statfs==9&&last.statfs_ms>=4*walks[i].statfs_s*1000);   /* the worker's nine, four of them on the data volume */
 }
 memset(&cost,0,sizeof cost);
 printf("PASS cost: at most 10 statfs, 60 opens, 48 MB of files and 11 MB of NOR in a whole run; three passes over the package, one over the live AP; at any steady speed it is done at the first start or the old backup stays\n");
 return 0;
}
