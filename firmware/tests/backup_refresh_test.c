/* Host model: the durable bytes survive a cut but no worker state does.
 * Any published manifest with even one wrong byte in a member is a failure. */
#include "backup_manifest.h"
#include <CommonCrypto/CommonDigest.h>
#include <assert.h>
#include <setjmp.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint32_t n; unsigned char data[3100]; } File;
typedef struct { File f[BR_FILES]; } Disk;
static Disk disk, initial;
static BRPackage package;
static BRWorker worker;
static jmp_buf power;
static unsigned cut,steps,failures;
enum Fault { OK, SHORT_WRITE, BAD_READBACK, NO_SPACE, RENAME, LOST_SYNC, COUNTER_SYNC, RESET_DURING_CHECK, RECORD_FULL, READ_ERROR, RECORD_LOST };
static enum Fault fault;

static void boundary(void){
 if(++steps==cut)longjmp(power,1);
}
static int size_of(void *ctx,unsigned i){assert(ctx==&disk);
 assert(i<BR_FILES);
 if(fault==RESET_DURING_CHECK&&i==BR_RECORD)longjmp(power,1);
 boundary();
 return disk.f[i].n?(int)disk.f[i].n:BR_ABSENT;
}
static int get(void *ctx,unsigned i,uint32_t off,void *out,unsigned n){assert(ctx==&disk);
 if(fault==READ_ERROR&&i==BR_RECORD+1){fault=OK;return -1;}
 File *f=&disk.f[i];if(off>f->n||n>f->n-off)return -1;
 memcpy(out,f->data+off,n);boundary();return (int)n;
}
static int put(void *ctx,unsigned i,uint32_t off,const void *in,unsigned n){assert(ctx==&disk);
 File *f=&disk.f[i];assert(i>=BR_DEST&&off<=sizeof f->data&&n<=sizeof f->data-off);
 if(i==BR_RECORD_TMP+1&&fault==RECORD_FULL&&disk.f[BR_DEST+BR_MANIFEST].n==1){failures++;return -1;}
 if(i==BR_RECORD_TMP+1&&fault==RECORD_LOST){failures++;return -1;}
 if(i==BR_DEST+1&&fault==NO_SPACE){failures++;return -1;}
 if(i==BR_DEST+1&&fault==SHORT_WRITE){failures++;n--;}
 if(off)assert(off==f->n);
 memcpy(f->data+off,in,n);f->n=off+n;boundary();return (int)n;
}
static bool sync_file(void *ctx,unsigned i){assert(ctx==&disk);
 if(i==BR_ATTEMPTS_TMP&&fault==COUNTER_SYNC)return false;
 if(i==BR_DEST+1&&fault==LOST_SYNC){failures++;return false;}
 boundary();return true;
}
static bool erase(void *ctx,unsigned i){assert(ctx==&disk);
 assert(i>=BR_DEST);disk.f[i].n=0;boundary();return true;
}
static bool rename_file(void *ctx,unsigned a,unsigned b){assert(ctx==&disk);
 if(b==BR_DEST+BR_MANIFEST&&fault==RENAME){failures++;return false;}
 disk.f[b]=disk.f[a];disk.f[a].n=0;boundary();return true;
}
static bool digest(void *ctx,unsigned i,unsigned char h[32]){assert(ctx==&disk);
 File *f=&disk.f[i];CC_SHA256(f->data,f->n,h);
 if(i==BR_DEST+1&&fault==BAD_READBACK&&f->n==package.member[1].bytes){failures++;h[0]^=1;}
 boundary();return true;
}
static bool manifest_matches(void *ctx){assert(ctx==&disk);return disk.f[BR_MANIFEST].data[4]==30+BR_MANIFEST;}
static bool idle_now=true,advertising_now=true,fresh_confirm;
static bool idle(void *ctx){assert(ctx==&disk);return idle_now;}
static bool advertising(void *ctx){assert(ctx==&disk);return advertising_now;}
static bool take_confirm(void *ctx){assert(ctx==&disk);bool was=fresh_confirm;fresh_confirm=false;return was;}
static bool sha256(void *ctx,const void *p,unsigned n,uint8_t h[32]){assert(ctx==&disk);return CC_SHA256(p,n,h)!=NULL;}
static bool live_hashes(void *ctx,unsigned n,uint8_t sha[32],uint8_t md5[16]){assert(ctx==&disk);
 File live=disk.f[BR_LIVE];if(n!=live.n||n<4)return false;
 memset(live.data,255,4);
 /* Only for the package-format compatibility field. */
 #pragma clang diagnostic push
 #pragma clang diagnostic ignored "-Wdeprecated-declarations"
 CC_MD5(live.data,n,md5);
 #pragma clang diagnostic pop
 return sha256(&disk,live.data,n,sha);
}
static BRIO io={size_of,get,put,sync_file,erase,rename_file,digest,manifest_matches,idle,advertising,take_confirm,sha256,NULL,live_hashes,NULL,&disk};
static void invariant(void){
 File *m=&disk.f[BR_DEST+BR_MANIFEST];
 if(!m->n)return;
 for(unsigned i=0;i<BR_COUNT;i++){
  File *f=&disk.f[BR_DEST+i];
  if(m->n==1){assert(f->n==1&&f->data[0]==99);}
  else assert(f->n==initial.f[i].n&&!memcmp(f->data,initial.f[i].data,f->n));
 }
}
static void boot(void){fresh_confirm=false;br_init(&worker,&io,package.build);assert(!br_admit(&worker));}
static void setup(void){
 memset(&package,0,sizeof package);package.build[0]=42;
 for(unsigned i=0;i<BR_COUNT;i++){
  File *f=&disk.f[i];f->n=2049+i;
  memset(f->data,30+i,f->n);memset(f->data,255,4);
  package.member[i].bytes=f->n;digest(&disk,i,package.member[i].sha);
  disk.f[BR_DEST+i]=(File){1,{99}};
 }
 disk.f[BR_LIVE]=disk.f[BR_AP];
 uint32_t stamp=0xbe57ec1c;memcpy(disk.f[BR_LIVE].data,&stamp,4);
 disk.f[BR_ATTEMPTS]=(File){2,{0,255}};
 initial=disk;steps=0;
}
static void reset(void){disk=initial;fault=OK;failures=cut=steps=0;boot();}
static void expect_current(void){
 invariant();assert(disk.f[BR_DEST+BR_MANIFEST].n>1);
 assert(br_state(&worker)==BR_VERIFIED&&br_admit(&worker));
 assert(!br_admit(&worker)); /* a second transfer cannot claim this generation */
}
static void cuts(void){
 reset();assert(br_refresh(&worker,true,&package));unsigned total=steps;expect_current();
 for(unsigned k=1;k<=total;k++){
  reset();cut=k;
  if(!setjmp(power)){br_refresh(&worker,true,&package);assert(!"missed cut");}
  cut=0;invariant();boot();
  assert(br_refresh(&worker,true,&package));expect_current();
 }
 printf("PASS %u power cuts: no published mix, restart verifies\n",total);
}
static void faults(void){
 for(enum Fault f=SHORT_WRITE;f<=LOST_SYNC;f++){
  reset();fault=f;printf("fault %d\n",f);
  assert(!br_refresh(&worker,true,&package));assert(failures>=1);
  assert(br_state(&worker)==BR_REQUIRED&&!br_admit(&worker));invariant();
  fault=OK;boot();assert(br_refresh(&worker,true,NULL));expect_current();
 }
 reset();assert(!br_refresh(&worker,false,&package));assert(steps==0);invariant();
 reset();disk.f[2].data[125]^=1;assert(!br_refresh(&worker,true,&package));invariant();
 assert(disk.f[BR_DEST+BR_MANIFEST].n==1);
 puts("PASS short write, mismatch, no space, rename, sync, unconfirmed and corrupt source");
}
static void stored_manifests(void){
 reset();assert(br_refresh(&worker,true,&package));
 File *original=&initial.f[BR_MANIFEST];
 for(unsigned i=0;i<2;i++){
  File *copy=&disk.f[BR_RECORD+i];
  assert(copy->n>=original->n);
  assert(!memcmp(copy->data+copy->n-original->n,original->data,original->n));
 }
 /* Neither the stage nor the destination supplies the manifest. A torn
  * second copy must not overwrite the first one's bytes in worker memory. */
 disk.f[BR_MANIFEST].n=disk.f[BR_DEST+BR_MANIFEST].n=0;
 File *second=&disk.f[BR_RECORD+1];
 second->data[second->n-1]^=1;
 boot();assert(br_refresh(&worker,true,NULL));expect_current();
 assert(!memcmp(second->data+second->n-original->n,original->data,original->n));
 /* Space for copy two may be freed only when the previous package is retired. */
 reset();fault=RECORD_FULL;assert(br_refresh(&worker,true,&package));expect_current();
 assert(failures&&disk.f[BR_RECORD].n&&disk.f[BR_RECORD+1].n);
 /* One record that can't be written at all: the new set is whole, but the run isn't, and the attempt stays spent. */
 reset();fault=RECORD_LOST;assert(!br_refresh(&worker,true,&package)&&failures==2);
 assert(br_state(&worker)==BR_REQUIRED&&!br_admit(&worker)&&disk.f[BR_ATTEMPTS].data[0]==1);invariant();
 fault=OK;boot();assert(br_refresh(&worker,true,NULL));expect_current();
 /* A valid publication receipt plus the complete matching destination
  * can restore both records on rollback, without any staged member. */
 reset();assert(br_refresh(&worker,true,&package));
 disk.f[BR_RECORD].n=disk.f[BR_RECORD+1].n=0;
 for(unsigned i=0;i<BR_COUNT;i++)disk.f[i].n=0;
 File prior[BR_COUNT];memcpy(prior,disk.f+BR_DEST,sizeof prior);
 boot();assert(br_refresh(&worker,true,NULL));expect_current();
 assert(!memcmp(prior,disk.f+BR_DEST,sizeof prior));
 assert(disk.f[BR_RECORD].n&&disk.f[BR_RECORD+1].n);
 puts("PASS manifest bytes in both records, one torn, delayed second copy, receipt-only rollback");
}
static void uncertain_records(void){
 reset();assert(br_refresh(&worker,true,&package));
 BRPackage conflicting=package;conflicting.member[BR_AUDIO].sha[0]^=1;
 boot();assert(!br_refresh(&worker,true,&conflicting));
 BRSession auth={1,1,1};
 assert(!br_begin(&worker,&auth,package.build)&&!br_admit(&worker));
 reset();assert(br_refresh(&worker,true,&package));
 boot();fault=READ_ERROR;
 File saved=disk.f[BR_RECORD+1];
 assert(!br_refresh(&worker,true,&package));
 assert(!memcmp(&saved,&disk.f[BR_RECORD+1],sizeof saved));
 fault=OK;boot();assert(br_refresh(&worker,true,&package));expect_current();
 disk.f[BR_RECORD].n=disk.f[BR_RECORD+1].n=0;
 for(unsigned i=0;i<BR_COUNT;i++)disk.f[i].n=0;
 boot();assert(br_refresh(&worker,true,&package));expect_current();
 puts("PASS trusted conflict retained, read failure closed, trusted rollback without staging");
}
static void conflicting_records(void){
 reset();assert(br_refresh(&worker,true,&package));
 File original=disk.f[BR_RECORD];
 /* Same build identity, two individually valid copies with different members. */
 reset();BRPackage other=package;
 disk.f[BR_AUDIO].data[10]^=1;
 assert(digest(&disk,BR_AUDIO,other.member[BR_AUDIO].sha));
 assert(br_refresh(&worker,true,&other));
 disk.f[BR_RECORD]=original;boot();
 assert(!br_refresh(&worker,true,NULL)&&!br_admit(&worker));
 /* A different build's valid record is stale, not a conflict. */
 reset();other=package;other.build[0]^=1;
 br_init(&worker,&io,other.build);assert(br_refresh(&worker,true,&other));
 File stale=disk.f[BR_RECORD];
 reset();assert(br_refresh(&worker,true,&package));
 disk.f[BR_RECORD]=stale;boot();assert(br_refresh(&worker,true,NULL));expect_current();
 assert(!memcmp(disk.f[BR_RECORD].data,original.data,original.n));
 puts("PASS disagreeing current records refused, stale record replaced");
}
static void records(void){
 for(unsigned mask=1;mask<=3;mask++){
  reset();assert(br_refresh(&worker,true,&package));
  for(unsigned i=0;i<2;i++)if(mask&(1u<<i))disk.f[BR_RECORD+i].data[13]^=1;
  disk.f[BR_PUBLISHED].n=disk.f[0].n=0;boot();assert(br_refresh(&worker,true,NULL)==(mask!=3));
  if(mask==3){assert(!br_admit(&worker));assert(br_state(&worker)==BR_REQUIRED);}
  else expect_current();
 }
 reset();assert(br_refresh(&worker,true,&package));unsigned char other[32]={17};
 br_init(&worker,&io,other);assert(!br_refresh(&worker,true,&package)&&!br_admit(&worker));
 puts("PASS either receipt damaged, both lost without stage, wrong running identity");
}
static void binding(void){
 BRPackage pins=package,bound;
 memset(pins.member[BR_AP].sha,0,32);memset(&pins.member[BR_MANIFEST],0,sizeof(BRMember));
 reset();assert(br_bind(&worker,&pins,&bound));assert(!memcmp(&bound,&package,sizeof bound));
 assert(br_refresh(&worker,true,&bound));expect_current();
 for(unsigned i=0;i<BR_COUNT;i++){
  reset();disk.f[i].data[4]^=1;
  assert(!br_bind(&worker,&pins,&bound));assert(!br_refresh(&worker,true,NULL));
  assert(!br_admit(&worker)&&disk.f[BR_DEST+BR_MANIFEST].n==1);invariant();
 }
 reset();disk.f[BR_LIVE].data[0]^=1;assert(!br_bind(&worker,&pins,&bound));
 reset();disk.f[BR_AP].data[0]^=1;assert(!br_bind(&worker,&pins,&bound));
 reset();disk.f[BR_AP].n--;assert(!br_bind(&worker,&pins,&bound));
 puts("PASS confirmed stage binds; wrong AP, companion, manifest, head or length refused");
}
/* A partial or foreign repair must not open OTA admission or change the backup. */
static void repair(void){
 reset();assert(br_refresh(&worker,true,&package));
 disk.f[BR_AP].n=0;disk.f[BR_DEST+BR_AP].data[8]^=1;
 disk.f[BR_MANIFEST].n=disk.f[BR_DEST+BR_MANIFEST].n=0;
 boot();assert(!br_refresh(&worker,true,NULL));
 Disk before=disk;
 BRSession auth={.peer=1,.connection=2,.request=3},foreign=auth;
 foreign.connection++;
 assert(!br_begin(&worker,NULL,package.build));
 assert(!br_begin(&worker,&auth,(uint8_t[32]){0}));
 assert(br_begin(&worker,&auth,package.build)&&!br_admit(&worker));
 assert(!br_begin(&worker,&auth,package.build));
 File *src=&initial.f[BR_AP];
 assert(!br_data(&worker,&foreign,BR_AP,0,src->data,8));
 assert(!br_data(&worker,&auth,BR_AP,1,src->data,8));
 assert(worker.needed==(1u<<BR_AP));
 assert(!br_data(&worker,&auth,BR_MANIFEST,0,src->data,8));
 assert(!br_data(&worker,&auth,BR_COUNT,0,src->data,8));
 assert(!br_data(&worker,&auth,BR_AP,0,src->data,BR_CHUNK+1));
 assert(br_data(&worker,&auth,BR_AP,0,src->data,8));
 assert(!br_data(&worker,&auth,BR_AP,0,src->data,8));
 assert(!br_finish(&worker,&auth));br_cancel(&worker);
 assert(!br_admit(&worker));
 assert(!br_begin(&worker,&auth,package.build));
 auth.request++;
 assert(br_begin(&worker,&auth,package.build));
 uint8_t bad[8]={0};
 assert(br_data(&worker,&auth,BR_AP,0,bad,8));
 assert(br_data(&worker,&auth,BR_AP,8,src->data+8,1024));
 assert(!br_data(&worker,&auth,BR_AP,1032,src->data+1032,src->n-1032));
 assert(!br_finish(&worker,&auth)&&!br_admit(&worker));
 assert(!memcmp(&disk.f[BR_DEST],&before.f[BR_DEST],BR_COUNT*sizeof(File)));
 auth.request++;assert(br_begin(&worker,&auth,package.build));
 for(unsigned off=0;off<src->n;){
  unsigned n=src->n-off<BR_CHUNK?src->n-off:BR_CHUNK;
  assert(br_data(&worker,&auth,BR_AP,off,src->data+off,n));off+=n;
 }
 assert(!br_finish(&worker,&foreign));
 assert(br_finish(&worker,&auth));expect_current();
 reset();assert(!br_refresh(&worker,true,NULL));assert(!br_begin(&worker,&auth,package.build));
 puts("PASS repair ownership, ordering, interrupted/corrupt data, recovery and lost records");
}
static void recordless(void){
 reset();
 BRTable table={.ap_bytes=package.member[BR_AP].bytes,.length=64,.md5_at=16};
 for(unsigned i=0,k=0;i<BR_MANIFEST;i++)if(i!=BR_AP)table.companion[k++]=package.member[i];
 memset(table.text,' ',table.length);memset(table.text+16,'@',32);
 uint8_t sha[32],md5[16],rendered[BR_MANIFEST_MAX];
 assert(live_hashes(&disk,table.ap_bytes,sha,md5));
 assert(br_render_manifest(&table,sizeof table,md5,rendered)==table.length);
 /* A stored manifest is this one or none: every byte counts, before, in and after the MD5, and the length. */
 assert(br_check_manifest(&table,md5,rendered,table.length));
 for(unsigned i=0;i<table.length;i++){rendered[i]^=1;assert(!br_check_manifest(&table,md5,rendered,table.length));rendered[i]^=1;}
 assert(!br_check_manifest(&table,md5,rendered,table.length-1)&&!br_check_manifest(&table,md5,rendered,table.length+1));
 File old=initial.f[BR_MANIFEST];initial.f[BR_MANIFEST].n=table.length;
 memcpy(initial.f[BR_MANIFEST].data,rendered,table.length);
 io.table=&table;
 for(unsigned i=0;i<BR_COUNT;i++)disk.f[i].n=0;
 BRSession request={7,1,1};
 assert(!br_refresh(&worker,true,NULL)&&!br_admit(&worker));
 assert(br_begin(&worker,&request,package.build));
 assert(worker.needed==(1u<<BR_MANIFEST)-1u);
 assert(!br_data(&worker,&request,BR_MANIFEST,0,initial.f[BR_MANIFEST].data,4));
 /* A different package is rejected before any old backup member is changed. */
 assert(br_data(&worker,&request,BR_BTH,0,initial.f[BR_AUDIO].data,1024));
 assert(br_data(&worker,&request,BR_BTH,1024,initial.f[BR_BTH].data+1024,1024));
 assert(!br_data(&worker,&request,BR_BTH,2048,initial.f[BR_BTH].data+2048,initial.f[BR_BTH].n-2048));
 assert(!br_admit(&worker));invariant();
 request.request++;
 assert(br_begin(&worker,&request,package.build));
 for(unsigned i=0;i<BR_MANIFEST;i++){
  File *f=&initial.f[i];
  for(unsigned at=0;at<f->n;){
   unsigned n=f->n-at<BR_CHUNK?f->n-at:BR_CHUNK;
   assert(br_data(&worker,&request,i,at,f->data+at,n));at+=n;
  }
 }
 assert(br_finish(&worker,&request));expect_current();
 assert(disk.f[BR_RECORD].n&&disk.f[BR_RECORD+1].n);
 boot();assert(br_refresh(&worker,true,NULL));expect_current();
 table.companion[0].sha[0]^=1;
 boot();assert(!br_refresh(&worker,true,NULL)&&!br_admit(&worker));
 table.companion[0].sha[0]^=1;
 disk.f[BR_LIVE].data[4]^=1;
 boot();assert(!br_refresh(&worker,true,NULL)&&!br_admit(&worker));
 io.table=NULL;initial.f[BR_MANIFEST]=old;
 puts("PASS both records and stage lost: wrong companion refused, seven payloads restore, no phone manifest");
}
static void same_build_pending(void){
 reset();assert(br_refresh(&worker,true,&package));
 boot();steps=0;
 BRPackage bound;
 idle_now=false;
 assert(!br_bind(&worker,&package,&bound));
 assert(!br_refresh(&worker,true,&package));
 idle_now=true;advertising_now=false;
 assert(!br_refresh(&worker,true,&package));
 advertising_now=true;
 assert(!br_refresh(&worker,false,&package));
 assert(!br_admit(&worker)&&steps==0);
 assert(br_refresh(&worker,true,&package));expect_current();
 puts("PASS same-build reinstall pending: no storage access or admission");
}
static void provision(void){
 reset();disk.f[BR_ATTEMPTS].n=0;fresh_confirm=true;
 fault=RESET_DURING_CHECK;
 if(!setjmp(power)){br_refresh(&worker,true,&package);assert(!"expected first check");}
 assert(disk.f[BR_ATTEMPTS].data[0]==1);
 fault=OK;
 for(unsigned i=0;i<3;i++){
  disk.f[BR_ATTEMPTS].n=0;boot();
  assert(!br_refresh(&worker,true,&package)&&br_state(&worker)==BR_REQUIRED);
  assert(!disk.f[BR_ATTEMPTS].n&&!disk.f[BR_RECORD].n);
 }
 reset();disk.f[BR_ATTEMPTS].n=0;fresh_confirm=true;fault=COUNTER_SYNC;
 assert(!br_refresh(&worker,true,&package)&&!disk.f[BR_RECORD].n);
 boot();fault=OK;assert(!br_refresh(&worker,true,&package));
 assert(br_state(&worker)==BR_REQUIRED&&!disk.f[BR_RECORD].n);
 reset();fresh_confirm=true;disk.f[BR_ATTEMPTS].data[1]^=1;
 assert(!br_refresh(&worker,true,&package)&&br_state(&worker)==BR_REQUIRED);
 reset();disk.f[BR_ATTEMPTS].n=0;fresh_confirm=true;
 assert(br_refresh(&worker,true,&package));expect_current();
 puts("PASS fresh confirm provisions once, failed creation and repeated counter loss cap retries");
}
static void retry_budget(void){
 reset();fault=COUNTER_SYNC;
 assert(!br_refresh(&worker,true,&package)&&br_state(&worker)==BR_REQUIRED);
 assert(!disk.f[BR_RECORD].n);invariant();
 reset();fault=RESET_DURING_CHECK;
 for(volatile unsigned i=1;i<=3;i++){
  boot();
  if(!setjmp(power)){br_refresh(&worker,true,&package);assert(!"expected reset");}
  assert(disk.f[BR_ATTEMPTS].data[0]==i);
 }
 fault=OK;boot();assert(!br_refresh(&worker,true,&package));
 assert(br_state(&worker)==BR_REQUIRED&&!disk.f[BR_RECORD].n);
 reset();disk.f[BR_ATTEMPTS].n=0;
 assert(!br_refresh(&worker,true,&package)&&br_state(&worker)==BR_REQUIRED);
 reset();fault=NO_SPACE;
 for(unsigned i=1;i<=3;i++){
  boot();assert(!br_refresh(&worker,true,&package));
  assert(failures==i);
 }
 fault=OK;boot();assert(!br_refresh(&worker,true,&package));
 assert(br_state(&worker)==BR_REQUIRED&&!br_admit(&worker));
 BRSession request={1,1,1};
 assert(br_begin(&worker,&request,package.build));
 assert(br_finish(&worker,&request));expect_current();
 boot();assert(br_refresh(&worker,true,NULL));expect_current();
 puts("PASS three attempts across boots, explicit retry and reset on success");
}
int main(void){setup();recordless();uncertain_records();conflicting_records();stored_manifests();same_build_pending();provision();retry_budget();binding();cuts();faults();records();repair();return 0;}
