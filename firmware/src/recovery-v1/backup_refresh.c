#include "backup_manifest.h"
#include <string.h>

/* Scratch model: all calls except br_state and br_admit belong to one worker.
 * Record format is little-endian on both supported targets. Its CRC detects storage
 * damage; authority comes from the confirmed package binding, never from a CRC. */
typedef struct { uint32_t tag; BRPackage package; uint32_t crc; } Record;
_Static_assert(sizeof(Record)==BR_RECEIPT_BYTES,"receipt layout");
static const uint32_t limits[BR_COUNT]={0x1d0000,0x9f0000,0x180000,0x200000,0xa0000,0x8000,0xf3000,BR_MANIFEST_MAX};
static uint32_t checksum(const Record *r){
 const uint8_t *p=(const uint8_t *)r;
 uint32_t c=~0u;
 for(unsigned i=0;i<sizeof(*r)-4;i++){
  c^=p[i];
  for(unsigned j=0;j<8;j++)c=(c>>1)^((0u-(c&1u))&0xedb88320u);
 }
 return ~c;
}
bool br_receipt_fits(const void *data,unsigned bytes,const uint8_t build[32],BRPackage *out){
 Record r;
 if(bytes!=sizeof r)return false;
 memcpy(&r,data,sizeof r);
 if(r.tag!=0x42520200u+BR_PUBLISHED||r.crc!=checksum(&r)||memcmp(r.package.build,build,32))return false;
 *out=r.package;
 return true;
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
 return io->get(io->ctx,file,0,&word,4)==4&&word==expected;
}
static bool matches(const BRIO *io,const BRPackage *p,unsigned index,unsigned file){
 const BRMember *m=&p->member[index];uint8_t h[32];
 if(io->size(io->ctx,file)!=(int)m->bytes)return false;
 if((index==BR_AP||index==BR_APC1||index==BR_BTH)&&!head(io,file,UINT32_MAX))return false;
 return io->digest(io->ctx,file,h)&&!memcmp(h,m->sha,32);
}
/* Only a clean absence on the confirming boot can start a new budget. */
static int attempts(const BRIO *io){
 uint8_t pair[2];
 int size=io->size(io->ctx,BR_ATTEMPTS);
 if(size==BR_ABSENT)return BR_ABSENT;
 if(size!=2||io->get(io->ctx,BR_ATTEMPTS,0,pair,2)!=2||
    pair[0]>3||(pair[0]^pair[1])!=255)return -1;
 return pair[0];
}
static bool set_attempts(const BRIO *io,unsigned n){
 uint8_t pair[2]={(uint8_t)n,(uint8_t)~n};
 return io->put(io->ctx,BR_ATTEMPTS_TMP,0,pair,2)==2&&io->sync(io->ctx,BR_ATTEMPTS_TMP)&&
        io->replace(io->ctx,BR_ATTEMPTS_TMP,BR_ATTEMPTS)&&attempts(io)==(int)n;
}
static bool ready(const BRWorker *w){
 return w->io->advertising(w->io->ctx)&&w->io->idle(w->io->ctx);
}
static bool reserve(BRWorker *w,bool requested){
 if(!ready(w))return false;
 if(w->reserved)return !requested;
 bool fresh=w->io->take_confirm(w->io->ctx);
 int n=attempts(w->io);
 if(n==BR_ABSENT&&fresh&&!requested)n=0;
 if(n<0)n=3;
 if((n==3&&!requested)||!set_attempts(w->io,n==3?3:(unsigned)n+1)){
  state(w,BR_REQUIRED);return false;
 }
 w->reserved=true;
 return true;
}
static bool same_ap(BRWorker *w,unsigned file,unsigned bytes){
 const BRIO *io=w->io;
 int n=(int)bytes;
 if(n<4||io->size(io->ctx,file)!=n||io->size(io->ctx,BR_LIVE)!=n||
    !head(io,file,UINT32_MAX)||!head(io,BR_LIVE,0xbe57ec1cu))return false;
 for(int at=4;at<n;){
  int chunk=n-at<BR_CHUNK/2?n-at:BR_CHUNK/2;
  uint8_t *other=w->buffer+BR_CHUNK/2;
  if(io->get(io->ctx,file,at,w->buffer,chunk)!=chunk||io->get(io->ctx,BR_LIVE,at,other,chunk)!=chunk||
     memcmp(w->buffer,other,chunk))return false;
  at+=chunk;
 }
 return true;
}
bool br_bind(BRWorker *w,const BRPackage *pins,BRPackage *bound){
 const BRIO *io=w->io;
 if(br_state(w)!=BR_CHECKING||!reserve(w,false))return false;
 BRPackage p=*pins;
 int n=io->size(io->ctx,BR_MANIFEST);
 if(n<=0)return false;
 p.member[BR_MANIFEST].bytes=(uint32_t)n;
 if(!valid(w,&p)||!io->manifest_matches(io->ctx))return false;
 for(unsigned i=0;i<BR_MANIFEST;i++)if(i!=BR_AP&&!matches(io,&p,i,i))return false;
 if(!same_ap(w,BR_AP,p.member[BR_AP].bytes))return false;
 if(!io->digest(io->ctx,BR_AP,p.member[BR_AP].sha)||!io->digest(io->ctx,BR_MANIFEST,p.member[BR_MANIFEST].sha))return false;
 *bound=p;return true;
}
/* Each source record is a checked header followed by the exact manifest.
 * Its CRC covers the length and SHA-256 of that suffix. The publication
 * receipt is header-only and can never substitute for a full rehash. */
enum ReadResult { UNREADABLE, INVALID, VALID };
static enum ReadResult read_manifest(BRWorker *w,const BRPackage *p,unsigned file,unsigned offset){
 const BRMember *m=&p->member[BR_MANIFEST];
 uint8_t sha[32];int n=w->io->size(w->io->ctx,file);
 if(n==BR_ABSENT)return INVALID;
 if(n<0)return UNREADABLE;
 if(!m->bytes||m->bytes>sizeof w->manifest||n!=(int)(offset+m->bytes))return INVALID;
 if(w->io->get(w->io->ctx,file,offset,w->manifest,m->bytes)!=(int)m->bytes||
    !w->io->sha256(w->io->ctx,w->manifest,m->bytes,sha))return UNREADABLE;
 return memcmp(sha,m->sha,sizeof sha)?INVALID:VALID;
}
static enum ReadResult load(BRWorker *w,unsigned file,Record *r){
 const BRIO *io=w->io;int n=io->size(io->ctx,file);
 if(n==BR_ABSENT)return INVALID;
 if(n<0)return UNREADABLE;
 if(n<(int)sizeof *r)return INVALID;
 if(io->get(io->ctx,file,0,r,sizeof *r)!=sizeof *r)return UNREADABLE;
 if(r->tag!=0x42520200u+file||r->crc!=checksum(r)||!valid(w,&r->package))return INVALID;
 if(file==BR_PUBLISHED)return n==sizeof *r?VALID:INVALID;
 return read_manifest(w,&r->package,file,sizeof *r);
}
static bool exact_record(BRWorker *w,unsigned file,const Record *r,unsigned bytes){
 const BRIO *io=w->io;
 Record check;
 if(io->size(io->ctx,file)!=(int)(sizeof *r+bytes)||io->get(io->ctx,file,0,&check,sizeof check)!=sizeof check||
    memcmp(r,&check,sizeof check))return false;
 for(unsigned at=0;at<bytes;){
  unsigned n=bytes-at<BR_CHUNK?bytes-at:BR_CHUNK;
  if(io->get(io->ctx,file,sizeof *r+at,w->buffer,n)!=(int)n||memcmp(w->buffer,w->manifest+at,n))return false;
  at+=n;
 }
 return true;
}
static bool save(BRWorker *w,unsigned file,unsigned tmp){
 const BRIO *io=w->io;Record r;
 unsigned n=file==BR_PUBLISHED?0:w->package.member[BR_MANIFEST].bytes;
 r.tag=0x42520200u+file;r.package=w->package;r.crc=checksum(&r);
 return io->put(io->ctx,tmp,0,&r,sizeof r)==sizeof r&&
        (!n||io->put(io->ctx,tmp,sizeof r,w->manifest,n)==(int)n)&&io->sync(io->ctx,tmp)&&
        exact_record(w,tmp,&r,n)&&io->replace(io->ctx,tmp,file)&&exact_record(w,file,&r,n);
}
/* Select identity from this boot's live AP and the exact companion table.
 * Neither a missing record nor a phone-selected build can relax those pins.
 * When a record exists, use its saved bytes after checking the template. */
static bool from_image(BRWorker *w){
 const BRIO *io=w->io;
 const BRTable *t=io->table;
 BRPackage p={0};uint8_t md5[16];
 memcpy(p.build,w->build,sizeof p.build);
 p.member[BR_AP].bytes=t->ap_bytes;
 for(unsigned i=0,k=0;i<BR_MANIFEST;i++)if(i!=BR_AP)p.member[i]=t->companion[k++];
 p.member[BR_MANIFEST].bytes=t->length;
 if(!valid(w,&p)||t->ap_bytes<4||io->size(io->ctx,BR_LIVE)!=(int)t->ap_bytes||
    !head(io,BR_LIVE,0xbe57ec1cu)||!io->live_hashes||
    !io->live_hashes(io->ctx,t->ap_bytes,p.member[BR_AP].sha,md5))return false;
 if(w->copies){
  if(!br_check_manifest(t,md5,w->manifest,w->package.member[BR_MANIFEST].bytes))return false;
 }else if(!br_render_manifest(t,sizeof *t,md5,w->manifest))return false;
 if(!io->sha256(io->ctx,w->manifest,t->length,p.member[BR_MANIFEST].sha))return false;
 if((w->copies&&memcmp(&w->package,&p,sizeof p))||
    (w->have_reference&&memcmp(&w->reference,&p,sizeof p)))return false;
 w->package=p;
 return true;
}
static bool recover(BRWorker *w,const BRPackage *trusted){
 Record r;
 /* An explicit repair may not forget a descriptor rejected during
  * startup. The reference belongs to this boot, never to the phone. */
 if(trusted){
  if(!valid(w,trusted)||(w->have_reference&&memcmp(trusted,&w->reference,sizeof *trusted)))return false;
  w->reference=*trusted;w->have_reference=true;
 }
 trusted=w->have_reference?&w->reference:NULL;
 w->copies=0;
 for(unsigned i=0;i<2;i++){
  enum ReadResult result=load(w,BR_RECORD+i,&r);
  if(result==UNREADABLE)return false;
  if(result==INVALID)continue;
  if(w->copies&&memcmp(&w->package,&r.package,sizeof r.package))return false;
  w->package=r.package;w->copies|=1u<<i;
 }
 if(trusted&&w->copies&&memcmp(trusted,&w->package,sizeof *trusted))return false;
 /* A corrupt suffix in slot two could have overwritten slot one's bytes. */
 if(w->copies==1&&read_manifest(w,&w->package,BR_RECORD,sizeof r)!=VALID)return false;
 if(w->io->table)return from_image(w);
 if(w->copies)return true;
 if(trusted){
  w->package=*trusted;
  enum ReadResult result=read_manifest(w,trusted,BR_MANIFEST,0);
  if(result!=INVALID)return result==VALID;
 }
 if(load(w,BR_PUBLISHED,&r)!=VALID||
    (trusted&&memcmp(trusted,&r.package,sizeof *trusted)))return false;
 for(unsigned i=0;i<BR_MANIFEST;i++)
  if(!matches(w->io,&r.package,i,BR_DEST+i))return false;
 w->package=r.package;
 return read_manifest(w,&w->package,BR_DEST+BR_MANIFEST,0)==VALID;
}
static void save_missing(BRWorker *w){
 for(unsigned i=0;i<2;i++)
  if(!(w->copies&(1u<<i))&&save(w,BR_RECORD+i,BR_RECORD_TMP+i))w->copies|=1u<<i;
}
static bool copy_file(BRWorker *w,unsigned i,unsigned src,unsigned dst){
 const BRIO *io=w->io;uint32_t end=w->package.member[i].bytes;
 for(uint32_t at=0;at<end;){
  unsigned n=end-at<BR_CHUNK?end-at:BR_CHUNK;
  if(io->get(io->ctx,src,at,w->buffer,n)!=(int)n||io->put(io->ctx,dst,at,w->buffer,n)!=(int)n)return false;
  at+=n;
 }
 return io->sync(io->ctx,dst); /* read back and hashed with the whole set, before the manifest is published */
}
/* The receipt of whatever build was published last. Only a hint where to look first: every file is hashed all the same. */
static bool last_published(BRWorker *w,Record *r){
 const BRIO *io=w->io;
 return io->size(io->ctx,BR_PUBLISHED)==(int)sizeof *r&&io->get(io->ctx,BR_PUBLISHED,0,r,sizeof *r)==(int)sizeof *r&&
        r->tag==0x42520200u+BR_PUBLISHED&&r->crc==checksum(r);
}
/* The reads of a run, at most three over the package (a file that a fitting receipt names wrongly is read once more): one to choose and check each source here, one to copy, one to read
 * the finished set back. The file already in the backup is tried first only when it should be the right one: this manifest
 * is published, or the last receipt names the same content. Otherwise it is last, so an old file of the same size isn't
 * hashed for nothing. BR_FILES: no good source. */
static unsigned source_of(BRWorker *w,unsigned i,bool published,const Record *last){
 const unsigned kept=BR_DEST+i,from[]={kept,i,BR_REPAIR+i,kept};
 bool first=published||(last&&!memcmp(&last->package.member[i],&w->package.member[i],sizeof(BRMember)));
 for(unsigned k=first?0:1;k<(first?3u:4u);k++)if(matches(w->io,&w->package,i,from[k]))return from[k];
 return BR_FILES;
}
static bool publish(BRWorker *w){
 const BRIO *io=w->io;unsigned source[BR_MANIFEST];
 const unsigned manifest=BR_DEST+BR_MANIFEST;
 unsigned replaced=0;
 bool published=matches(io,&w->package,BR_MANIFEST,manifest),changed=!published;
 Record r;
 bool have=!published&&last_published(w,&r);
 for(unsigned i=0;i<BR_MANIFEST;i++){
  source[i]=source_of(w,i,published,have?&r:NULL);
  if(source[i]==BR_FILES)return false; /* preserve the old package when the source is unavailable */
  if(source[i]!=BR_DEST+i)replaced|=1u<<i;
 }
 /* With the build's table the AP's pin is the SHA-256 that from_image just took of the running AP, its stamp word set to
  * the package's: a source that matches the pin is the running AP, byte for byte. A pin from a record needs the compare. */
 if(!io->table&&!same_ap(w,source[BR_AP],w->package.member[BR_AP].bytes))return false;
 save_missing(w);
 if(!w->copies||!ready(w))return false;
 changed|=replaced!=0;
 if(changed){
  if(io->enter&&!io->enter(io->ctx,&w->package,replaced))return false;
  state(w,BR_REFRESHING);
  /* The receipt goes first. Left behind by a cut, a receipt of this very build (a repeated install) would tell every later
   * start that there is nothing to do. */
  if(!io->erase(io->ctx,BR_PUBLISHED)||!io->erase(io->ctx,manifest)||io->size(io->ctx,manifest)!=BR_ABSENT)return false;
  for(unsigned i=0;i<BR_MANIFEST;i++){
   /* A prior failed sync can leave apparently correct bytes in cache. */
   if(source[i]==BR_DEST+i){
    if(!io->sync(io->ctx,BR_DEST+i))return false;
    continue;
   }
   if(!io->erase(io->ctx,BR_DEST+i)||!copy_file(w,i,source[i],BR_DEST+i))return false;
  }
  unsigned n=w->package.member[BR_MANIFEST].bytes;
  if(io->put(io->ctx,BR_TEMP,0,w->manifest,n)!=(int)n||!io->sync(io->ctx,BR_TEMP)||
     !matches(io,&w->package,BR_MANIFEST,BR_TEMP))return false;
  for(unsigned i=0;i<BR_MANIFEST;i++)if(!matches(io,&w->package,i,BR_DEST+i))return false;
  if(!ready(w)||!io->replace(io->ctx,BR_TEMP,manifest)||!matches(io,&w->package,BR_MANIFEST,manifest))return false;
 }
 enum ReadResult receipt=load(w,BR_PUBLISHED,&r);
 if(receipt==UNREADABLE)return false;
 if((receipt!=VALID||memcmp(&r.package,&w->package,sizeof w->package))&&
    !save(w,BR_PUBLISHED,BR_PUBLISH_TMP))return false;
 save_missing(w);
 return w->copies==3;
}
bool br_refresh(BRWorker *w,bool confirmed,const BRPackage *trusted){
 if(!confirmed||br_state(w)!=BR_CHECKING)return false;
 if(!reserve(w,false))return false;
 w->reserved=false;
 /* The counter goes back to 0 last, when every file, the manifest and the receipt are in place and hashed. So 0 beside this
  * build's receipt means a whole run, also when something after this line fails: this start then says "not complete", and
  * the next one rightly "verified" without a worker. Any earlier end, a power cut too, leaves the counter above 0. */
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
 if(ready(w))w->io->erase(w->io->ctx,BR_INCOMING); /* never considered a source */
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
 for(unsigned i=0;i<BR_MANIFEST;i++){
  if(!matches(w->io,&w->package,i,i)&&!matches(w->io,&w->package,i,BR_DEST+i)&&
     !matches(w->io,&w->package,i,BR_REPAIR+i))w->needed|=1u<<i;
 }
 w->incoming=BR_COUNT;w->offset=0;state(w,BR_REPAIRING);
 return true;
}
bool br_data(BRWorker *w,const BRSession *s,unsigned i,uint32_t at,const void *data,unsigned n){
 if(!owns(w,s)||!ready(w)||i>=BR_MANIFEST||!(w->needed&(1u<<i))||
    (w->incoming!=BR_COUNT&&i!=w->incoming)||at!=w->offset||
    !data||!n||n>BR_CHUNK||n>w->package.member[i].bytes-at)return false;
 const BRIO *io=w->io;
 if(io->put(io->ctx,BR_INCOMING,at,data,n)!=(int)n){br_cancel(w);return false;}
 w->incoming=i;w->offset+=n;
 if(w->offset==w->package.member[i].bytes){
  if(!io->sync(io->ctx,BR_INCOMING)||!matches(io,&w->package,i,BR_INCOMING)||
     (i==BR_AP&&!same_ap(w,BR_INCOMING,w->offset))||
     !io->replace(io->ctx,BR_INCOMING,BR_REPAIR+i)){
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
