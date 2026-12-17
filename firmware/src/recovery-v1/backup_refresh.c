#include "backup_refresh.h"
#include <string.h>

/* Scratch model: all calls except br_state and br_admit belong to one worker.
 * Record format is little-endian on both supported targets. Its CRC detects storage
 * damage; authority comes from the confirmed package binding, never from a CRC. */
typedef struct { uint32_t tag; BRPackage package; uint32_t crc; } Record;
_Static_assert(sizeof(Record)==328,"receipt layout");
static const uint32_t limits[BR_COUNT]={0x1d0000,0x9f0000,0x180000,0x200000,0xa0000,0x8000,0xf3000,8192};
static uint32_t checksum(const Record *r){
 const uint8_t *p=(const uint8_t *)r;
 uint32_t c=~0u;
 for(unsigned i=0;i<sizeof(*r)-4;i++){
  c^=p[i];
  for(unsigned j=0;j<8;j++)c=(c>>1)^((0u-(c&1u))&0xedb88320u);
 }
 return ~c;
}
static void state(BRWorker *w,unsigned n){__atomic_store_n(&w->state,n,__ATOMIC_RELEASE);}
enum BRState br_state(const BRWorker *w){return __atomic_load_n(&w->state,__ATOMIC_ACQUIRE);}
void br_init(BRWorker *w,const BRIO *io,const uint8_t build[32]){
 memset(w,0,sizeof *w);w->io=io;memcpy(w->build,build,32);state(w,BR_CHECKING);
}
bool br_admit(BRWorker *w){
 unsigned expected=BR_VERIFIED;
 return __atomic_compare_exchange_n(&w->state,&expected,BR_TRANSFER,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE);
}
static bool valid(BRWorker *w,const BRPackage *p){
 if(memcmp(p->build,w->build,32))return false;
 for(unsigned i=0;i<BR_COUNT;i++)
  if(!p->member[i].bytes||p->member[i].bytes>limits[i])return false;
 return true;
}
static bool head(const BRIO *io,unsigned file,uint32_t expected){
 uint32_t word;
 return io->get(file,0,&word,4)==4&&word==expected;
}
static bool matches(const BRIO *io,const BRPackage *p,unsigned index,unsigned file){
 const BRMember *m=&p->member[index];uint8_t h[32];
 if(io->size(file)!=(int)m->bytes)return false;
 if((index==BR_AP||index==BR_APC1||index==BR_BTH)&&!head(io,file,UINT32_MAX))return false;
 return io->digest(file,h)&&!memcmp(h,m->sha,32);
}
/* Only a clean absence on the confirming boot can start a new budget. */
static int attempts(const BRIO *io){
 uint8_t pair[2];
 int size=io->size(BR_ATTEMPTS);
 if(size==BR_ABSENT)return BR_ABSENT;
 if(size!=2||io->get(BR_ATTEMPTS,0,pair,2)!=2||
    pair[0]>3||(pair[0]^pair[1])!=255)return -1;
 return pair[0];
}
static bool set_attempts(const BRIO *io,unsigned n){
 uint8_t pair[2]={(uint8_t)n,(uint8_t)~n};
 return io->put(BR_ATTEMPTS_TMP,0,pair,2)==2&&io->sync(BR_ATTEMPTS_TMP)&&
        io->replace(BR_ATTEMPTS_TMP,BR_ATTEMPTS)&&attempts(io)==(int)n;
}
static bool ready(const BRWorker *w){
 return w->io->advertising()&&w->io->idle();
}
static bool reserve(BRWorker *w,bool requested){
 if(!ready(w))return false;
 if(w->reserved)return !requested;
 bool fresh=w->io->take_confirm();
 int n=attempts(w->io);
 if(n==BR_ABSENT&&fresh&&!requested)n=0;
 if(n<0)n=3;
 if((n==3&&!requested)||!set_attempts(w->io,n==3?3:(unsigned)n+1)){
  state(w,BR_REQUIRED);return false;
 }
 w->reserved=true;
 return true;
}
bool br_bind(BRWorker *w,const BRPackage *pins,BRPackage *bound){
 const BRIO *io=w->io;
 if(br_state(w)!=BR_CHECKING||!reserve(w,false))return false;
 BRPackage p=*pins;
 int n=io->size(BR_MANIFEST);
 if(n<=0)return false;
 p.member[BR_MANIFEST].bytes=(uint32_t)n;
 if(!valid(w,&p)||!io->manifest_matches())return false;
 for(unsigned i=0;i<BR_MANIFEST;i++)if(i!=BR_AP&&!matches(io,&p,i,i))return false;
 n=(int)p.member[BR_AP].bytes;
 if(n<4||io->size(BR_AP)!=n||io->size(BR_LIVE)!=n||
    !head(io,BR_AP,UINT32_MAX)||!head(io,BR_LIVE,0xbe57ec1cu))return false;
 for(int at=4;at<n;){
  int chunk=n-at<BR_CHUNK/2?n-at:BR_CHUNK/2;
  uint8_t *other=w->buffer+BR_CHUNK/2;
  if(io->get(BR_AP,at,w->buffer,chunk)!=chunk||io->get(BR_LIVE,at,other,chunk)!=chunk||
     memcmp(w->buffer,other,chunk))return false;
  at+=chunk;
 }
 if(!io->digest(BR_AP,p.member[BR_AP].sha)||!io->digest(BR_MANIFEST,p.member[BR_MANIFEST].sha))return false;
 *bound=p;return true;
}
static bool load(BRWorker *w,unsigned file,Record *r){
 const BRIO *io=w->io;
 return io->size(file)==sizeof *r&&io->get(file,0,r,sizeof *r)==sizeof *r&&
        r->tag==0x42520100u+file&&r->crc==checksum(r)&&valid(w,&r->package);
}
static bool save(BRWorker *w,unsigned file,unsigned tmp){
 const BRIO *io=w->io;Record r;
 r.tag=0x42520100u+file;r.package=w->package;r.crc=checksum(&r);
 if(io->put(tmp,0,&r,sizeof r)!=sizeof r||!io->sync(tmp))return false;
 Record check;
 return io->size(tmp)==sizeof r&&io->get(tmp,0,&check,sizeof check)==sizeof check&&
        !memcmp(&r,&check,sizeof r)&&io->replace(tmp,file)&&load(w,file,&check)&&!memcmp(&r,&check,sizeof r);
}
static bool recover(BRWorker *w,const BRPackage *trusted){
 Record r;bool have=false,good[2];
 for(unsigned i=0;i<2;i++){
  good[i]=load(w,BR_RECORD+i,&r);
  if(!good[i])continue;
  if(have&&memcmp(&w->package,&r.package,sizeof r.package))return false;
  w->package=r.package;have=true;
 }
 if(trusted){
  if(!valid(w,trusted)||(have&&memcmp(trusted,&w->package,sizeof *trusted)))return false;
  w->package=*trusted;
 }else if(!have)return false;
 for(unsigned i=0;i<2;i++)if(!good[i]&&!save(w,BR_RECORD+i,BR_RECORD_TMP+i))return false;
 return true;
}
static bool copy_file(BRWorker *w,unsigned i,unsigned src,unsigned dst){
 const BRIO *io=w->io;uint32_t end=w->package.member[i].bytes;
 for(uint32_t at=0;at<end;){
  unsigned n=end-at<BR_CHUNK?end-at:BR_CHUNK;
  if(io->get(src,at,w->buffer,n)!=(int)n||io->put(dst,at,w->buffer,n)!=(int)n)return false;
  at+=n;
 }
 return io->sync(dst)&&matches(io,&w->package,i,dst);
}
static bool publish(BRWorker *w){
 const BRIO *io=w->io;unsigned source[BR_COUNT];bool changed=false;
 for(unsigned i=0;i<BR_COUNT;i++){
  if(matches(io,&w->package,i,BR_DEST+i)){source[i]=BR_DEST+i;continue;}
  changed=true;
  if(matches(io,&w->package,i,i))source[i]=i;
  else if(matches(io,&w->package,i,BR_REPAIR+i))source[i]=BR_REPAIR+i;
  else return false; /* preserve the old package when the source is unavailable */
 }
 const unsigned manifest=BR_DEST+BR_MANIFEST;
 if(changed){
  /* Even if the manifest already matched, invalidation will remove it. */
  if(source[BR_MANIFEST]==manifest){
   if(!copy_file(w,BR_MANIFEST,manifest,BR_REPAIR+BR_MANIFEST))return false;
   source[BR_MANIFEST]=BR_REPAIR+BR_MANIFEST;
  }
  state(w,BR_REFRESHING);
  if(!io->erase(manifest)||io->size(manifest)!=BR_ABSENT)return false;
  for(unsigned i=0;i<BR_MANIFEST;i++){
   /* A prior failed sync can leave apparently correct bytes in cache. */
   if(source[i]==BR_DEST+i){
    if(!io->sync(BR_DEST+i))return false;
    continue;
   }
   if(!io->erase(BR_DEST+i)||!copy_file(w,i,source[i],BR_DEST+i))return false;
  }
  if(!copy_file(w,BR_MANIFEST,source[BR_MANIFEST],BR_TEMP))return false;
  for(unsigned i=0;i<BR_MANIFEST;i++)if(!matches(io,&w->package,i,BR_DEST+i))return false;
  if(!io->replace(BR_TEMP,manifest)||!matches(io,&w->package,BR_MANIFEST,manifest))return false;
 }
 Record r;
 return (load(w,BR_PUBLISHED,&r)&&!memcmp(&r.package,&w->package,sizeof w->package))||
        save(w,BR_PUBLISHED,BR_PUBLISH_TMP);
}
bool br_refresh(BRWorker *w,bool confirmed,const BRPackage *trusted){
 if(!confirmed||br_state(w)!=BR_CHECKING)return false;
 if(!reserve(w,false))return false;
 w->reserved=false;
 if(recover(w,trusted)&&ready(w)&&publish(w)&&ready(w)&&set_attempts(w->io,0)){
  state(w,BR_VERIFIED);return true;
 }
 state(w,BR_REQUIRED);return false;
}

static bool owns(const BRWorker *w,const BRSession *s){
 return br_state(w)==BR_REPAIRING&&s&&s->peer==w->session.peer&&
        s->connection==w->session.connection&&s->request==w->session.request;
}
void br_cancel(BRWorker *w){
 if(br_state(w)!=BR_REPAIRING)return;
 w->reserved=false;
 if(ready(w))w->io->erase(BR_INCOMING); /* never considered a source */
 w->incoming=BR_COUNT;w->offset=0;state(w,BR_REQUIRED);
}
bool br_begin(BRWorker *w,const BRSession *s,const uint8_t build[32]){
 if(br_state(w)!=BR_REQUIRED||!s||!s->peer||!s->connection||!s->request||
    !build||memcmp(w->build,build,32))return false;
 if(w->session.peer==s->peer&&w->session.connection==s->connection&&
    s->request<=w->session.request)return false;
 if(!reserve(w,true))return false;
 w->session=*s;
 if(!recover(w,NULL)){w->reserved=false;return false;}
 w->needed=0;
 for(unsigned i=0;i<BR_COUNT;i++){
  if(!matches(w->io,&w->package,i,i)&&!matches(w->io,&w->package,i,BR_DEST+i)&&
     !matches(w->io,&w->package,i,BR_REPAIR+i))w->needed|=1u<<i;
 }
 w->incoming=BR_COUNT;w->offset=0;state(w,BR_REPAIRING);
 return true;
}
bool br_data(BRWorker *w,const BRSession *s,unsigned i,uint32_t at,const void *data,unsigned n){
 if(!owns(w,s)||!ready(w)||i>=BR_COUNT||!(w->needed&(1u<<i))||
    (w->incoming!=BR_COUNT&&i!=w->incoming)||at!=w->offset||
    !data||!n||n>BR_CHUNK||n>w->package.member[i].bytes-at)return false;
 const BRIO *io=w->io;
 if(io->put(BR_INCOMING,at,data,n)!=(int)n){br_cancel(w);return false;}
 w->incoming=i;w->offset+=n;
 if(w->offset==w->package.member[i].bytes){
  if(!io->sync(BR_INCOMING)||!matches(io,&w->package,i,BR_INCOMING)||
     !io->replace(BR_INCOMING,BR_REPAIR+i)){
   br_cancel(w);return false;
  }
  w->needed&=~(1u<<i);w->incoming=BR_COUNT;w->offset=0;
 }
 return true;
}
bool br_finish(BRWorker *w,const BRSession *s){
 if(!owns(w,s)||!ready(w)||w->needed||w->incoming!=BR_COUNT)return false;
 state(w,BR_CHECKING);
 return br_refresh(w,true,NULL);
}
