/* The recovery backup status word (see backup_probe.h). It repeats the OTA installer's own usability checks on the
 * backup, as the 1.0.6.11 installer makes them when it restores (and 1.0.7.22's, which parses the backup manifest with
 * the same code):
 *   1. /mnt/nand_ota/OtaFileInfo.json exists;
 *   2. it reads and parses as a JSON array;
 *   3. an item has Name "nuttx_ota.bin" and BurnMode 1 (needed when the rollback must switch the installer route);
 *   4. every BurnMode 1 or 2 item's file /mnt/nand_ota/<Name> exists;
 *   5. its size fits the installer's window for that member;
 *   6. nuttx_ap.bin, nuttx_apc1.bin and nuttx_bth.bin start with ff ff ff ff.
 * The manifest's Size and Md5 are never read (the installer does not read them either), so a pass says nothing about
 * the bytes. What this reader cannot judge the installer's way it reports as TD_BK_UNSURE, never as a pass:
 *   a manifest with a NUL byte, a control character inside a string, text after the array, a number in a form strict
 *   JSON does not have, nesting deeper than 8; an item that is not an object, or has no string Name or no numeric
 *   BurnMode, or whose Name has an escape; a BurnMode with an exponent; more than TD_BK_MEMBERS_MAX members; a member
 *   name the installer tables do not hold (no known window); a joined path over 255 bytes; an empty member file; any
 *   file error other than "no such file"; "no such file" on a partition whose volume does not answer (not mounted): for the
 *   manifest, and for both adopt files. */
#include "backup_probe.h"
#ifdef TD_FREESTANDING
void *memcpy(void *,const void *,size_t);
void *memset(void *,int,size_t);
int memcmp(const void *,const void *,size_t);
#else
#include <string.h>
#endif
#define DEPTH_MAX 8u
#define PATH_MAX_BYTES 256u
static const char ota_dir[]="/mnt/nand_ota";
static const char manifest_path[]="/mnt/nand_ota/OtaFileInfo.json";
static const char adopting_path[]="/mnt/nand_ota/.OtaFileInfo.json.adopting";
static const char staged_manifest[]="/mnt/nand_data/ota/OtaFileInfo.json";
static const char confirmed_marker[]="/mnt/nand_data/ota/OtaValidationConfirmed";
static const char data_dir[]="/mnt/nand_data";

/* Installer windows (stock nuttx_ota.bin 1.0.6.11, the same values in 1.0.7.22): the direct-bin table's part_len for
 * the four images, the nuttx_ota.bin slot, and the BurnMode 2 whitelist's length for smf.json and the VAD dll. */
static const struct {const char *name;uint32_t window;} windows[]={
 {"nuttx_ap.bin",0x9f0000u},{"nuttx_apc1.bin",0x200000u},{"nuttx_audio.bin",0x1d0000u},{"nuttx_bth.bin",0x180000u},
 {"nuttx_ota.bin",0xa0000u},{"smf.json",0x8000u},{"pil_algo_vad_demo.dll",0xf3000u}};
static bool same(const char *a,const uint8_t *b,size_t n){size_t i=0;for(;i<n;i++)if(!a[i]||a[i]!=(char)b[i])return false;return !a[i];}
uint32_t td_backup_window(const char *name,size_t n){
 for(unsigned i=0;i<sizeof windows/sizeof *windows;i++)if(same(windows[i].name,(const uint8_t *)name,n))return windows[i].window;return 0;
}
static bool head_checked(const uint8_t *name,size_t n){return same("nuttx_ap.bin",name,n)||same("nuttx_apc1.bin",name,n)||same("nuttx_bth.bin",name,n);}

/* ---- a bounded JSON reader: the grammar, plus Name and BurnMode of each root array item ---- */
enum {J_OK,J_BAD,J_UNSURE};
enum {MODE_NONE,MODE_INT,MODE_ODD};
typedef struct {uint16_t name_off,name_len;uint8_t name_state,mode_state;int32_t mode;uint32_t bytes;} Item;  /* name_state: 0 none, 1 plain, 2 escaped/odd */
typedef struct {
 const uint8_t *p;size_t n,i;int state;
 Item items[TD_BK_MEMBERS_MAX];unsigned count,members,overflow;bool odd_item,ota_listed,deep;
} J;
static void unsure(J *j){if(j->state==J_OK)j->state=J_UNSURE;}
static void bad(J *j){j->state=J_BAD;}
static void ws(J *j){while(j->i<j->n&&(j->p[j->i]==' '||j->p[j->i]=='\t'||j->p[j->i]=='\n'||j->p[j->i]=='\r'))j->i++;}
static bool hex(uint8_t c){return (c>='0'&&c<='9')||(c>='a'&&c<='f')||(c>='A'&&c<='F');}
/* At '"'. Sets *off,*len to the raw text between the quotes, *escaped when it holds a backslash. */
static bool string(J *j,size_t *off,size_t *len,bool *escaped){
 j->i++;size_t start=j->i;*escaped=false;
 while(j->i<j->n){
  uint8_t c=j->p[j->i];
  if(c=='"'){*off=start;*len=j->i-start;j->i++;return true;}
  if(c<0x20)unsure(j);   /* strict JSON refuses it; a lenient parser may not */
  if(c=='\\'){
   *escaped=true;if(j->i+1>=j->n){bad(j);return false;}uint8_t e=j->p[j->i+1];
   if(e=='u'){if(j->i+5>=j->n||!hex(j->p[j->i+2])||!hex(j->p[j->i+3])||!hex(j->p[j->i+4])||!hex(j->p[j->i+5])){bad(j);return false;}j->i+=6;continue;}
   if(e!='"'&&e!='\\'&&e!='/'&&e!='b'&&e!='f'&&e!='n'&&e!='r'&&e!='t'){bad(j);return false;}
   j->i+=2;continue;
  }
  j->i++;
 }
 bad(j);return false;
}
/* At '-' or a digit. Consumes what a strtod-based parser would ([0-9+-.eE]); strict JSON numbers give MODE_INT and the value
 * truncated toward zero, as the installer's (int) cast; anything else, an exponent or more than 9 integer digits gives MODE_ODD. */
static void number(J *j,uint8_t *state,int32_t *value){
 size_t s=j->i;while(j->i<j->n){uint8_t c=j->p[j->i];if((c>='0'&&c<='9')||c=='+'||c=='-'||c=='.'||c=='e'||c=='E')j->i++;else break;}
 const uint8_t *p=j->p+s;size_t n=j->i-s,k=0;bool neg=false;int32_t v=0;unsigned digits=0;*state=MODE_ODD;
 if(k<n&&p[k]=='-'){neg=true;k++;}
 if(k>=n||p[k]<'0'||p[k]>'9'){unsure(j);return;}
 if(p[k]=='0'&&k+1<n&&p[k+1]>='0'&&p[k+1]<='9'){unsure(j);return;}   /* a leading zero */
 while(k<n&&p[k]>='0'&&p[k]<='9'){if(++digits<=9)v=v*10+(p[k]-'0');k++;}
 if(k<n&&p[k]=='.'){k++;if(k>=n||p[k]<'0'||p[k]>'9'){unsure(j);return;}while(k<n&&p[k]>='0'&&p[k]<='9')k++;}
 if(k<n&&(p[k]=='e'||p[k]=='E')){k++;if(k<n&&(p[k]=='+'||p[k]=='-'))k++;if(k>=n||p[k]<'0'||p[k]>'9'){unsure(j);return;}while(k<n&&p[k]>='0'&&p[k]<='9')k++;if(k==n)return;unsure(j);return;}
 if(k!=n){unsure(j);return;}
 if(digits>9)return;
 *state=MODE_INT;*value=neg?-v:v;
}
static bool literal(J *j,const char *w){size_t n=0;while(w[n])n++;if(j->n-j->i<n||memcmp(j->p+j->i,w,n)){bad(j);return false;}j->i+=n;return true;}
static void value(J *j,unsigned depth,Item *item);
/* At '{'. With item, the first "Name" and the first "BurnMode" are recorded (a later duplicate is ignored, as a
 * first-match lookup does). */
static void object(J *j,unsigned depth,Item *item){
 j->i++;ws(j);if(j->i<j->n&&j->p[j->i]=='}'){j->i++;return;}
 for(;;){
  ws(j);if(j->i>=j->n||j->p[j->i]!='"'){bad(j);return;}
  size_t ko,kl;bool ke;if(!string(j,&ko,&kl,&ke))return;
  ws(j);if(j->i>=j->n||j->p[j->i]!=':'){bad(j);return;}j->i++;ws(j);
  bool is_name=item&&!ke&&same("Name",j->p+ko,kl),is_mode=item&&!ke&&same("BurnMode",j->p+ko,kl);
  if(is_name&&!item->name_state){
   if(j->i<j->n&&j->p[j->i]=='"'){size_t vo,vl;bool ve;if(!string(j,&vo,&vl,&ve))return;item->name_state=ve||vl>0xffffu?2:1;item->name_off=(uint16_t)vo;item->name_len=(uint16_t)vl;}
   else{item->name_state=2;value(j,depth+1,NULL);}
  }else if(is_mode&&!item->mode_state){
   if(j->i<j->n&&(j->p[j->i]=='-'||(j->p[j->i]>='0'&&j->p[j->i]<='9')))number(j,&item->mode_state,&item->mode);
   else{item->mode_state=MODE_ODD;value(j,depth+1,NULL);}
  }else value(j,depth+1,NULL);
  if(j->state==J_BAD)return;
  ws(j);if(j->i>=j->n){bad(j);return;}
  if(j->p[j->i]==','){j->i++;continue;}
  if(j->p[j->i]=='}'){j->i++;return;}
  bad(j);return;
 }
}
static void array(J *j,unsigned depth,bool root){
 j->i++;ws(j);if(j->i<j->n&&j->p[j->i]==']'){j->i++;return;}
 for(;;){
  ws(j);
  if(root){
   Item it={0};bool obj=j->i<j->n&&j->p[j->i]=='{';
   if(obj)object(j,depth+1,&it);else value(j,depth+1,NULL);
   if(j->state==J_BAD)return;
   if(j->count<255)j->count++;
   if(!obj||it.name_state!=1||it.mode_state!=MODE_INT)j->odd_item=true;
   if(obj&&it.mode_state==MODE_INT&&(it.mode==1||it.mode==2)){
    if(it.mode==1&&it.name_state==1&&same("nuttx_ota.bin",j->p+it.name_off,it.name_len))j->ota_listed=true;
    if(j->members<TD_BK_MEMBERS_MAX)j->items[j->members++]=it;else j->overflow=1;
   }
  }else value(j,depth+1,NULL);
  if(j->state==J_BAD)return;
  ws(j);if(j->i>=j->n){bad(j);return;}
  if(j->p[j->i]==','){j->i++;continue;}
  if(j->p[j->i]==']'){j->i++;return;}
  bad(j);return;
 }
}
static void value(J *j,unsigned depth,Item *item){
 (void)item;if(depth>DEPTH_MAX){j->deep=true;bad(j);return;}   /* too deep to follow: reported as unsure, not as bad JSON */
 ws(j);if(j->i>=j->n){bad(j);return;}
 uint8_t c=j->p[j->i];
 if(c=='{')object(j,depth,NULL);
 else if(c=='[')array(j,depth,false);
 else if(c=='"'){size_t o,l;bool e;(void)string(j,&o,&l,&e);}
 else if(c=='-'||(c>='0'&&c<='9')){uint8_t s;int32_t v;number(j,&s,&v);}
 else if(c=='t')(void)literal(j,"true");else if(c=='f')(void)literal(j,"false");else if(c=='n')(void)literal(j,"null");
 else bad(j);
}

/* ---- the probe ---- */
static uint32_t elapsed(const TDBackupIO *io,uint32_t start){return io->clock(io->ctx)-start;}
static uint16_t kib(uint64_t bytes){uint64_t k=bytes/1024u;return k>0xffffu?0xffffu:(uint16_t)k;}
_Static_assert(sizeof(J)+PATH_MAX_BYTES<=TD_BK_SCRATCH-TD_BK_BUFFER,"parse state and path fit the scratch");
/* 2. The manifest's grammar, and 3. */
static uint32_t parse(J *j,const uint8_t *buf,size_t got,TDBackupWord *out){
 uint32_t f=0;memset(j,0,sizeof *j);j->p=buf;j->n=got;j->state=J_OK;
 for(size_t i=0;i<got;i++)if(!buf[i]){unsure(j);break;}
 ws(j);bool root_array=j->i<j->n&&buf[j->i]=='[';
 if(root_array)array(j,1,true);else value(j,1,NULL);   /* valid JSON whose root is not an array fails the installer as bad JSON does */
 if(j->state!=J_BAD){ws(j);if(j->i<j->n)unsure(j);}   /* text after the root: a lenient parser ignores it, a strict one does not */
 if(j->deep)f|=TD_BK_UNSURE;
 if(!root_array||j->state==J_BAD){j->members=0;return f;}
 f|=TD_BK_ARRAY;if(j->state==J_UNSURE||j->odd_item||j->overflow)f|=TD_BK_UNSURE;
 if(j->ota_listed)f|=TD_BK_OTA_LISTED;
 out->items=(uint8_t)j->count;out->members=(uint8_t)j->members;
 return f;
}
/* 4..6 for one member. False: it is in none of the counts (it could not be checked). */
static bool member(const TDBackupIO *io,TDBackupPass *p,Item *it,char *path,const uint8_t *buf){
 TDBackupWord *out=&p->word;const size_t base=sizeof ota_dir-1;
 if(it->name_state!=1||!it->name_len||base+1+it->name_len>=PATH_MAX_BYTES){out->flags|=TD_BK_UNSURE;return false;}
 memcpy(path,ota_dir,base);path[base]='/';memcpy(path+base+1,buf+it->name_off,it->name_len);path[base+1+it->name_len]=0;
 uint64_t bytes=0;int r=io->stat(io->ctx,path,&bytes);
 if(r==TD_BK_ABSENT){out->missing++;return true;}
 if(r!=0){out->flags|=TD_BK_UNSURE;return false;}
 out->present++;out->bytes=bytes>0xffffffffu-out->bytes?0xffffffffu:out->bytes+(uint32_t)bytes;
 uint32_t window=td_backup_window(path+base+1,it->name_len);bool fail=false;
 if(!window)out->flags|=TD_BK_UNSURE;else if(bytes>window)fail=true;
 if(!bytes)out->flags|=TD_BK_UNSURE;   /* the installer takes an empty image as written; this reader does not call that usable */
 else if(!fail&&head_checked(buf+it->name_off,it->name_len)){
  uint8_t head[4]={0};size_t got4=0;r=io->read(io->ctx,path,head,sizeof head,&got4);
  if(r!=0||got4>sizeof head)out->flags|=TD_BK_UNSURE;else if(got4<4||head[0]!=0xff||head[1]!=0xff||head[2]!=0xff||head[3]!=0xff)fail=true;
 }
 if(fail)out->failed++;
 it->bytes=bytes>0xffffffffu?0xffffffffu:(uint32_t)bytes;
 return true;
}
/* Everything before the members. */
static void begin(const TDBackupIO *io,TDBackupPass *p,J *j,uint8_t *buf){
 TDBackupWord *out=&p->word;uint32_t f=0;uint64_t size=0;int r;
 /* An adopt still owed or under way: the backup is about to change. */
 int staged=io->stat(io->ctx,staged_manifest,&size),marker=io->stat(io->ctx,confirmed_marker,&size);
 if(staged==0&&marker==0)f|=TD_BK_ADOPT_OWED;else if(staged<0||marker<0)f|=TD_BK_UNSURE;
 r=io->stat(io->ctx,adopting_path,&size);if(r==0)f|=TD_BK_ADOPTING;else if(r<0)f|=TD_BK_UNSURE;
 uint64_t total=0,available=0;
 /* On a partition that is not mounted every file is "absent". Either adopt file found shows that the data partition is there. */
 if(staged!=0&&marker!=0&&!(io->volume(io->ctx,data_dir,&total,&available)&&total))f|=TD_BK_UNSURE;
 total=available=0;
 if(io->volume(io->ctx,ota_dir,&total,&available)&&kib(total)&&available<=total){f|=TD_BK_VOLUME;out->total_kib=kib(total);out->free_kib=kib(available);}
 /* 1. The manifest. */
 size=0;r=io->stat(io->ctx,manifest_path,&size);j->members=0;p->size=0;
 if(r<0||(r!=0&&!(f&TD_BK_VOLUME)))f|=TD_BK_UNSURE;
 else if(r==0){
  f|=TD_BK_MANIFEST;size_t got=0;p->size=size>0xffffffffu?0xffffffffu:(uint32_t)size;
  if(size>TD_BK_BUFFER)f|=TD_BK_TOO_BIG;
  else if(io->read(io->ctx,manifest_path,buf,TD_BK_BUFFER,&got)!=0||got!=size)f|=TD_BK_UNSURE;   /* unreadable now, or changed since the stat */
  else{f|=TD_BK_READ;f|=parse(j,buf,got,out);}
 }
 out->flags=f;
}
static void timed(TDBackupPass *p,uint32_t ms){p->ms=ms>0xffffffffu-p->ms?0xffffffffu:p->ms+ms;p->word.ms=p->ms>0xffffu?0xffffu:(uint16_t)p->ms;}
bool td_backup_kept(const TDBackupIO *io,TDBackupPass *p,TDBackupWord *out){
 if(p->stage==TD_BK_NONE)return false;
 uint32_t start=io->clock(io->ctx);uint64_t size=0;int r=io->stat(io->ctx,manifest_path,&size);
 bool had=(p->word.flags&TD_BK_MANIFEST)!=0;
 if(had?r!=0||size!=p->size:r!=TD_BK_ABSENT)p->stage=TD_BK_NONE;
 if(p->stage==TD_BK_DONE){p->prep=0;*out=p->word;return true;}
 timed(p,elapsed(io,start));return false;
}
void td_backup_step(const TDBackupIO *io,TDBackupPass *p,TDBackupWord *out){
 memset(out,0,sizeof *out);
 if(!p->scratch||((uintptr_t)p->scratch&3u)){p->stage=TD_BK_NONE;out->flags=TD_BK_UNSURE;return;}
 J *j=p->scratch;char *path=(char *)p->scratch+sizeof(J);uint8_t *buf=(uint8_t *)p->scratch+(TD_BK_SCRATCH-TD_BK_BUFFER);
 uint32_t start=io->clock(io->ctx);
 if(p->stage!=TD_BK_OPEN){void *scratch=p->scratch;memset(p,0,sizeof *p);p->scratch=scratch;begin(io,p,j,buf);p->stage=TD_BK_OPEN;p->prep=elapsed(io,start);}else p->prep=0;
 /* The receipt is one more file: when the preparation has used the whole budget, it waits for the next query. With seven
  * members there is one, as this query then checks a single member. */
 if(!p->asked&&(!io->known||elapsed(io,start)<TD_BK_BUDGET_MS)){
  p->asked=true;p->match=io->known&&(p->word.flags&TD_BK_ARRAY)&&io->known(io->ctx,NULL,0,buf,p->size);
 }
 bool counted=false;   /* the phone asks again only while the counts grow */
 while(p->next<j->members&&!(counted&&elapsed(io,start)>=TD_BK_BUDGET_MS))if(member(io,p,&j->items[p->next++],path,buf))counted=true;
 timed(p,elapsed(io,start));*out=p->word;
 if(p->next<j->members){out->flags|=TD_BK_TIME;return;}
 p->match=p->match&&p->word.members==7&&p->word.present==7&&!p->word.failed;
 for(unsigned m=0;p->match&&m<j->members;m++)p->match=io->known(io->ctx,(const char *)buf+j->items[m].name_off,j->items[m].name_len,NULL,j->items[m].bytes);
 p->stage=p->word.flags&(TD_BK_UNSURE|TD_BK_ADOPT_OWED|TD_BK_ADOPTING)?TD_BK_NONE:TD_BK_DONE;
}
void td_backup_probe(const TDBackupIO *io,void *scratch,size_t scratch_bytes,TDBackupWord *out){
 memset(out,0,sizeof *out);
 if(!io||!scratch||scratch_bytes<TD_BK_SCRATCH){out->flags=TD_BK_UNSURE;return;}
 TDBackupPass once;memset(&once,0,sizeof once);once.scratch=scratch;td_backup_step(io,&once,out);
}
