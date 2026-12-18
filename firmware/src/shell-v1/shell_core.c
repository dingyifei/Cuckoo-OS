#include "shell_core.h"
#include "../diagnostics-v1/diagnostics.h"
#include "../recovery-v1/backup_refresh.h"
#include "../recovery-v1/storage.h"
#include <string.h>
enum {POSTED=0x100u};   /* shell_request: the job replies */
enum {S_TYPE=0xf000u,S_DIR=0x4000u,S_FILE=0x8000u,S_LINK=0xa000u,S_CHAR=0x2000u};   /* NuttX st_mode (recovery-v1/target_io.c) */
/* The backup refresh's files (recovery-v1/storage.c paths[]; tests/shell_core_test.c compares these with rs_path). */
static const char br_attempts[]="/mnt/nand_data/turbo_br.attempts",br_published[]="/mnt/nand_ota/.br-published";
static const char *const br_records[2]={"/mnt/nand_data/turbo_br.record","/mnt/nand_ota/.br-record"};
static const char *const df_mounts[]={"/mnt/nand_data","/mnt/nand_ota","/data"};
static const char ring[]="/dev/rnsyslog";   /* log: its own fixed path, opened read-only, read with plain reads, no ioctl */
static const char hexdigit[]="0123456789abcdef";

/* ---------------------------------------------------------------- UI thread */
static void put32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static void end(TSHState *s){s->session=0;s->sequence=0;tsh_path_reset(&s->path);}
/* A reply the UI thread sends itself: a refusal, or OPEN's, CLOSE's and PATH's answer. At most 8 payload bytes. */
static void reply_ui(const TSHReply *r,uint32_t began){
 uint8_t record[TSH_RAW+8],wire[TSH_ENVELOPE_SIZE(TSH_RAW+8)];
 if(r->result==TSH_R_OK&&r->length>8)return;
 size_t w=tsr_envelope(wire,record,tsr_encode(record,r));if(w)shell_io_send(wire,w);
 shell_io_note(r->op,r->cmd,r->result,(shell_io_ms()-began)*1000u,r->result==TSH_R_OK?r->length:0);
}
static bool busy(const TSHState *s){
 return __atomic_load_n(&s->busy,__ATOMIC_ACQUIRE)&&(uint32_t)(shell_io_ms()-s->busy_ms)<TSH_BUSY_MS;
}
/* The gate for a new OPEN or RUN: shell_io_gate, then, only when all of it passed, the install check (INSTALL, 9). The
 * install check comes last because its final step reads stock's boot record (two stock log lines per read): it is asked
 * once per admitted request and never by the tick. */
static unsigned admit(void){
 unsigned g=shell_io_gate();if(g!=TSH_R_OK)return g;
 return shell_io_install_busy()?TSH_R_INSTALL:TSH_R_OK;
}
static unsigned open_session(TSHState **sp,TSHReply *r,uint32_t sequence){
 unsigned g=admit();if(g!=TSH_R_OK)return g;
 TSHState *s=*sp;
 if(s&&busy(s))return TSH_R_BUSY;   /* the last session's job is still out */
 if(!s){s=shell_io_alloc(sizeof *s);if(!s)return TSH_R_IO;memset(s,0,sizeof *s);__atomic_store_n(sp,s,__ATOMIC_RELEASE);}
 uint32_t id=shell_io_random();if(!id)id=shell_io_random();if(!id)id=1;   /* never 0: that is "none" */
 end(s);s->session=id;s->sequence=sequence;s->last_ms=s->check_ms=shell_io_ms();
 r->session=id;r->length=8;r->total=8;r->flags=TSH_F_LAST;put32(r->payload,TSH_LEASE_S);put32(r->payload+4,TSH_CAPS);
 return TSH_R_OK;
}
/* cat under /proc (SPEC-A Amendment 2): only /proc/meminfo and /proc/<pid>/status, the two reads shown not to wait (stock
 * AP 1.0.7.22: meminfo's read FUN_10917738 walks the heap under its lock, mm_mallinfo FUN_10504d58; the task status read
 * FUN_1091807c formats fields; HANDOFF section 6). Every other /proc file is refused PATH here, not in the shared codec: its
 * read was not checked and could hold the control thread. ls and stat of /proc stay allowed (ps needs the listing). */
/* path starts with root, case-folded (root is lower case); at: what follows it. */
static bool folded_prefix(const char *path,const char *root,size_t n){
 for(size_t i=0;i<n;i++){char c=path[i];if(c>='A'&&c<='Z')c=(char)(c-'A'+'a');if(c!=root[i])return false;}
 return true;
}
static bool proc_cat_ok(const char *path){
 static const char pre[]="/proc/";
 if(!folded_prefix(path,pre,sizeof pre-1))return true;   /* not under /proc */
 const char *e=path+sizeof pre-1;
 size_t len=strlen(e),n=0;   /* memcmp and strlen only: the module's freestanding string.h and the read-only list */
 if(len==sizeof "meminfo"-1&&!memcmp(e,"meminfo",len))return true;
 while(e[n]>='0'&&e[n]<='9')n++;
 return n&&n<=10&&len==n+sizeof "/status"-1&&!memcmp(e+n,"/status",sizeof "/status"-1);
}
/* /tmp/db and everything below it, for ls, stat and cat (SPEC-A Amendment 3): stock makes it on tmpfs (FUN_10a595c8 mkdir;
 * FUN_10a59600 and FUN_10a59650 open under it, the latter beside "ro." property names; 1.0.7.22, idx.py): a key-value
 * store of settings (INFERRED). Refused here, glasses side, like the /proc rule; the shared codec is unchanged. */
static bool tmp_db(const char *path){
 static const char db[]="/tmp/db";
 return folded_prefix(path,db,sizeof db-1)&&(path[sizeof db-1]==0||path[sizeof db-1]=='/');
}
static unsigned run_request(TSHState *s,const TSHRequest *q,uint32_t began){
 /* The offset is bounded by the command's cap (SPEC-A Amendment 3 item 2), here before any read: the phone never asks past
  * it, and a number at or above it would make cat read on through a file it cannot seek in. log's arg is the bytes wanted,
  * peek32's the address. */
 if(q->cmd!=TSH_CMD_LOG&&q->cmd!=TSH_CMD_PEEK32&&q->arg>=tsh_cap(q->cmd))return TSH_R_INVALID;
 unsigned g=admit();if(g!=TSH_R_OK)return g;
 TSHJob j;memset(&j,0,sizeof j);j.state=s;j.session=q->session;j.sequence=q->sequence;j.arg=q->arg;j.cmd=q->cmd;
 if(tsh_takes_path(q->cmd)){
  const char *p=tsh_path_get(&s->path);if(!p)return s->path.count?TSH_R_LONG:TSH_R_PATH;   /* half a path, or none */
  unsigned rule=tsh_path_rule(p,q->cmd,j.path);if(rule!=TSH_R_OK)return rule;
  if((q->cmd==TSH_CMD_CAT&&!proc_cat_ok(j.path))||tmp_db(j.path))return TSH_R_PATH;
 }
 if(q->cmd==TSH_CMD_PEEK32&&q->arg!=TSH_PEEK_CHIP_ID)return TSH_R_ADDR;
 if(q->cmd==TSH_CMD_BRSTATE){j.refresh=shell_io_refresh();if(j.refresh==TD_RF_RUNNING||j.refresh==TD_RF_STALLED)return TSH_R_REFRESH;}   /* the files are the worker's */
 if(q->cmd==TSH_CMD_FREE)j.lv_valid=shell_io_lvgl(&j.lv_used,&j.lv_peak);
 j.ui_ms=shell_io_ms()-began;s->busy_ms=shell_io_ms();
 __atomic_store_n(&s->busy,1u,__ATOMIC_RELEASE);
 if(shell_io_post(&j))return POSTED;
 __atomic_store_n(&s->busy,0u,__ATOMIC_RELEASE);return TSH_R_BUSY;
}
bool shell_request(TSHState **sp,const uint8_t *raw){
 uint32_t began=shell_io_ms();TSHRequest q;if(!sp||!tsq_decode(raw,TSH_RAW,&q))return false;
 TSHReply r;memset(&r,0,sizeof r);r.session=q.session;r.sequence=q.sequence;r.op=q.op;r.cmd=q.cmd;
 unsigned result=tsq_rule(&q);TSHState *s=*sp;
 if(result==TSH_R_OK&&q.op==TSH_OP_OPEN)result=open_session(sp,&r,q.sequence);
 else if(result!=TSH_R_OK){/* refused as it stands */}
 else if(!s||!s->session||q.session!=s->session)result=TSH_R_SESSION;
 else if(q.sequence<=s->sequence)result=TSH_R_SEQUENCE;
 else if(busy(s))result=TSH_R_BUSY;   /* one request at a time; its number is not used up */
 else{
  s->sequence=q.sequence;s->last_ms=began;
  if(q.op==TSH_OP_CLOSE){end(s);r.flags=TSH_F_LAST;}
  else if(q.op==TSH_OP_PATH){result=tsh_path_piece(&s->path,&q);if(result==TSH_R_OK)r.flags=TSH_F_LAST;}
  else result=run_request(s,&q,began);
 }
 if(result==POSTED)return true;
 r.result=(uint8_t)result;reply_ui(&r,began);return true;
}
void shell_tick(TSHState *s){
 if(!s||!s->session)return;
 uint32_t now=shell_io_ms();if((uint32_t)(now-s->check_ms)<TSH_CHECK_MS)return;
 s->check_ms=now;if((uint32_t)(now-s->last_ms)>=TSH_LEASE_MS||shell_io_gate()!=TSH_R_OK)end(s);
}

/* ---------------------------------------------------------------- control thread: the output */
/* The output of one command, built from its start every time: the page at `want` is kept, the rest only counted. Building
 * stops at the cap (truncated) or once a byte past the page is seen (more: not the last page, total not known). */
typedef struct {uint8_t *page;uint32_t want,pos,cap;uint16_t got;bool truncated;} Sink;
static bool beyond(const Sink *k){return k->pos>k->want&&k->pos-k->want>TSH_PAGE;}   /* past this page; never wraps */
static bool done(const Sink *k){return k->truncated||beyond(k);}
static void put(Sink *k,const void *p,size_t n){
 const uint8_t *b=p;
 for(size_t i=0;i<n&&!done(k);i++){
  if(k->pos>=k->cap){k->truncated=true;return;}
  if(k->pos>=k->want&&k->got<TSH_PAGE)k->page[k->got++]=b[i];
  k->pos++;
 }
}
static void puts_(Sink *k,const char *s){put(k,s,strlen(s));}
static void putu(Sink *k,uint32_t v){char d[10];unsigned n=0;do{d[n++]=(char)('0'+v%10u);v/=10u;}while(v);while(n)put(k,&d[--n],1);}
static void puto(Sink *k,uint32_t v){char d[11];unsigned n=0;do{d[n++]=(char)('0'+(v&7u));v>>=3;}while(v);while(n)put(k,&d[--n],1);}
static void putx(Sink *k,uint32_t v){char d[8];for(unsigned i=0;i<8;i++)d[i]=hexdigit[v>>(28-4*i)&15u];put(k,d,8);}
static void finish(const Sink *k,TSHReply *r){
 r->offset=k->want;r->length=k->got;
 if(beyond(k)){r->total=TSH_TOTAL_UNKNOWN;return;}   /* more after this page */
 r->total=k->pos;r->flags=(uint16_t)(TSH_F_LAST|(k->truncated?TSH_F_TRUNCATED:0u));
}
/* Read up to n bytes, as many reads as it takes: the count, or -1. */
static int fill(int fd,uint8_t *p,unsigned n){
 unsigned got=0;
 while(got<n){int k=shell_io_read(fd,p+got,n-got);if(k<0)return -1;if(!k||(unsigned)k>n-got)break;got+=(unsigned)k;}
 return (int)got;
}
/* A whole file into the sink: -1 when it can't be opened or read. */
static int file_into(TSHState *s,Sink *k,const char *path){
 int fd=shell_io_open(path);if(fd<0)return -1;int bad=0;
 while(!done(k)){int n=shell_io_read(fd,s->work,TSH_WORK);if(n<0){bad=-1;break;}if(!n||n>(int)TSH_WORK)break;put(k,s->work,(size_t)n);}
 shell_io_close(fd);return bad;
}
/* Every element above the last must be a folder, not a link (so no link leads out of the rules), and the last one must be
 * there: OK, NOTFOUND, NOTFILE or IO, and its mode and size. */
static unsigned walk(TSHState *s,const char *path,uint32_t *mode,uint32_t *bytes){
 size_t n=strlen(path);
 for(size_t i=1;i<=n;i++){
  if(i<n&&path[i]!='/')continue;
  memcpy(s->name,path,i);s->name[i]=0;
  int r=shell_io_lstat(s->name,mode,bytes);
  if(r==-2)return TSH_R_NOTFOUND;
  if(r)return TSH_R_IO;
  if(i<n&&(*mode&S_TYPE)!=S_DIR)return TSH_R_NOTFILE;
 }
 return TSH_R_OK;
}
static unsigned list(TSHState *s,Sink *k,const char *path){
 void *d=shell_io_dir(path);if(!d)return TSH_R_IO;
 size_t at=strlen(path);memcpy(s->name,path,at);s->name[at++]='/';
 const char *e;
 while(!done(k)&&(e=shell_io_dir_next(d))){
  size_t m=strlen(e);uint32_t mode=0,bytes=0;bool known=false;
  if(at+m<TSH_WORK){memcpy(s->name+at,e,m+1);known=!shell_io_lstat(s->name,&mode,&bytes);}
  puts_(k,known&&(mode&S_TYPE)==S_DIR?"d ":"f ");if(known)putu(k,(mode&S_TYPE)==S_DIR?0:bytes);else puts_(k,"?");
  puts_(k," ");put(k,e,m);puts_(k,"\n");
 }
 shell_io_dir_end(d);return TSH_R_OK;
}
static char type_of(uint32_t mode){
 switch(mode&S_TYPE){case S_DIR:return 'd';case S_FILE:return 'f';case S_LINK:return 'l';case S_CHAR:return 'c';default:return 'o';}
}
/* cat: no sink, the page is read where it lies. A file that can be sought to is never read from the start. */
static unsigned cat(TSHState *s,const TSHJob *j,uint32_t size,TSHReply *r){
 const uint32_t cap=tsh_cap(TSH_CMD_CAT),at=j->arg;
 int fd=shell_io_open(j->path);if(fd<0)return TSH_R_IO;
 uint32_t there=at;
 if(at&&!shell_io_seek(fd,at)){   /* /proc and the like: read on to the offset */
  there=0;
  while(there<at){
   unsigned step=at-there<TSH_WORK?at-there:TSH_WORK;int n=fill(fd,(uint8_t *)s->work,step);
   if(n<0){shell_io_close(fd);return TSH_R_IO;}
   there+=(uint32_t)n;if((unsigned)n<step)break;
  }
 }
 uint32_t page=there==at&&at<cap?(cap-at<TSH_PAGE?cap-at:TSH_PAGE):0;
 int n=there==at?fill(fd,r->payload,page):0;bool more=false;
 if(n>=0&&there==at&&(uint32_t)n==page){uint8_t extra;int m=fill(fd,&extra,1);if(m<0)n=-1;else more=m>0;}
 shell_io_close(fd);if(n<0)return TSH_R_IO;
 r->offset=at;r->length=(uint16_t)n;
 if(!more){r->flags=TSH_F_LAST;r->total=there+(uint32_t)n;return TSH_R_OK;}   /* the end, or an empty page past it */
 if(at+page>=cap){r->flags=TSH_F_LAST|TSH_F_TRUNCATED;r->total=cap;return TSH_R_OK;}
 r->flags=0;r->total=size>at+page?(size<cap?size:cap):TSH_TOTAL_UNKNOWN;return TSH_R_OK;
}
static bool digits(const char *e){if(!*e)return false;for(;*e;e++)if(*e<'0'||*e>'9')return false;return true;}
/* The value of one "Key:   value" line of a status file, or "?". */
static void field(Sink *k,const char *text,const char *key){
 size_t n=strlen(key);
 for(const char *line=text;*line;){
  const char *stop=line;while(*stop&&*stop!='\n')stop++;
  if((size_t)(stop-line)>n&&!memcmp(line,key,n)){const char *v=line+n;while(v<stop&&*v==' ')v++;put(k,v,(size_t)(stop-v));return;}
  line=*stop?stop+1:stop;
 }
 puts_(k,"?");
}
static unsigned ps(TSHState *s,Sink *k){
 void *d=shell_io_dir("/proc");if(!d)return TSH_R_IO;
 const char *e;
 while(!done(k)&&(e=shell_io_dir_next(d))){
  if(!digits(e)||strlen(e)>10)continue;
  char path[32];size_t m=strlen(e);memcpy(path,"/proc/",6);memcpy(path+6,e,m);memcpy(path+6+m,"/status",8);
  int fd=shell_io_open(path);if(fd<0)continue;   /* the task ended meanwhile */
  int n=fill(fd,(uint8_t *)s->work,TSH_WORK-1);shell_io_close(fd);if(n<0)continue;s->work[n]=0;
  puts_(k,"pid=");put(k,e,m);puts_(k," name=");field(k,s->work,"Name:");puts_(k," state=");field(k,s->work,"State:");
  puts_(k," priority=");field(k,s->work,"Priority:");puts_(k,"\n");
 }
 shell_io_dir_end(d);return TSH_R_OK;
}
/* log: the ring is read twice, each time from its oldest byte (stock gives every reader its own place in it and never waits
 * in its read: what is there, or 0): once to count it, once to the window. -1: it could not be read, or no end was found.
 * Stock AP 1.0.7.22, static reading with P/si/index/idx.py (--release 1.0.7.22; the data addresses: the bt-shell fw HANDOFF,
 * section 6): FUN_104f67d4 registers "/dev/rnsyslog" with its file operations: open FUN_104f6494, read FUN_104f66f0, overrun
 * skip FUN_104f63a0. open allocates a 0x20-byte reader of its own (FUN_1050251c(0x20)), starts it at the oldest byte and
 * links it into the device's reader list under BASEPRI 0x80; read takes its place from that open's private pointer (filep
 * +0x14), moves it past lapped bytes (FUN_104f63a0), copies what is there under BASEPRI 0x80 and returns the count, 0 when
 * nothing is new: no semaphore or wait on that path (it asserts if called from an interrupt). The ring is 0xffff8 bytes (the
 * size in the device's private data); TSH_LOG_READ_MAX bounds a pass that never meets the end. */
static int ring_pass(TSHState *s,uint32_t skip,uint8_t *out,uint32_t want){
 int fd=shell_io_open(ring);if(fd<0)return -1;
 uint32_t seen=0,got=0;bool end=false;
 while(seen<TSH_LOG_READ_MAX&&(!out||got<want)){
  bool keep=out&&seen>=skip;uint32_t step=TSH_WORK;
  if(keep&&want-got<step)step=want-got;
  else if(out&&!keep&&skip-seen<step)step=skip-seen;
  int n=shell_io_read(fd,keep?out+got:(uint8_t *)s->work,step);
  if(n<0){shell_io_close(fd);return -1;}
  if(!n||(uint32_t)n>step){end=true;break;}
  if(keep)got+=(uint32_t)n;
  seen+=(uint32_t)n;
 }
 shell_io_close(fd);
 if(!out)return end?(int)seen:-1;
 return (int)got;
}
static unsigned logtail(TSHState *s,const TSHJob *j,TSHReply *r){
 int ringbytes=ring_pass(s,0,NULL,0);if(ringbytes<0)return TSH_R_IO;
 uint32_t n=tsh_log_window(j->arg,(uint32_t)ringbytes),page=n<TSH_PAGE?n:TSH_PAGE;
 int got=ring_pass(s,(uint32_t)ringbytes-n,r->payload,page);if(got<0)return TSH_R_IO;
 r->offset=j->arg;r->total=n;r->length=(uint16_t)got;
 r->flags=n<=TSH_PAGE?TSH_F_LAST:0u;   /* never TRUNCATED: a page holds no memory of the first ask; total (at most the cap) tells
                                          the phone that it got less than it asked for */
 return TSH_R_OK;
}
static void brstate(TSHState *s,Sink *k,uint32_t refresh){
 uint32_t mode,bytes;uint8_t *b=(uint8_t *)s->work;
 int r=shell_io_lstat(br_attempts,&mode,&bytes);puts_(k,"attempts=");
 if(r==-2)puts_(k,"absent");
 else{int fd=r?-1:shell_io_open(br_attempts);int n=fd<0?-1:fill(fd,b,3);if(fd>=0)shell_io_close(fd);
  if(n==2&&b[0]<=3&&(b[0]^b[1])==0xffu)putu(k,b[0]);else puts_(k,n<0?"unreadable":"bad");}
 puts_(k,"\nreceipt=");r=shell_io_lstat(br_published,&mode,&bytes);
 if(r==-2)puts_(k,"absent");
 else{int fd=r?-1:shell_io_open(br_published);int n=fd<0?-1:fill(fd,b,BR_RECEIPT_BYTES+1);if(fd>=0)shell_io_close(fd);
  puts_(k,n<0?"unreadable":n==BR_RECEIPT_BYTES&&shell_io_receipt(b,BR_RECEIPT_BYTES,&s->package)?"fits":"other");if(n>=0){puts_(k," bytes=");putu(k,(uint32_t)n);}}
 for(unsigned i=0;i<2;i++){
  puts_(k,"\nrecord");putu(k,i);puts_(k,"=");r=shell_io_lstat(br_records[i],&mode,&bytes);
  if(r==-2){puts_(k,"absent");continue;}
  int fd=r?-1:shell_io_open(br_records[i]);int n=fd<0?-1:fill(fd,b,BR_RECEIPT_BYTES);if(fd>=0)shell_io_close(fd);
  if(n<0){puts_(k,"unreadable");continue;}
  /* The record's head: its tag (0x42520200 + its file id, little-endian) and the CRC after it, as the worker writes them. */
  const uint8_t *c=b+BR_RECEIPT_BYTES-4;
  bool valid=n==BR_RECEIPT_BYTES&&b[0]==BR_RECORD+i&&b[1]==2&&b[2]=='R'&&b[3]=='B'&&
             ((uint32_t)c[0]|(uint32_t)c[1]<<8|(uint32_t)c[2]<<16|(uint32_t)c[3]<<24)==tsh_crc(b,BR_RECEIPT_BYTES-4);
  puts_(k,"present bytes=");putu(k,bytes);puts_(k," valid=");putu(k,valid);
 }
 puts_(k,"\nretained:");
 void *d=shell_io_dir(RS_RETAINED_DIR);
 if(!d)puts_(k," none");
 else{
  const char *e;size_t at=sizeof RS_RETAINED_DIR;memcpy(s->name,RS_RETAINED_DIR "/",at);
  while(!done(k)&&(e=shell_io_dir_next(d))){
   size_t m=strlen(e);puts_(k," ");put(k,e,m);puts_(k,"=");
   if(at+m<TSH_WORK){memcpy(s->name+at,e,m+1);if(!shell_io_lstat(s->name,&mode,&bytes)){putu(k,bytes);continue;}}
   puts_(k,"?");
  }
  shell_io_dir_end(d);
 }
 puts_(k,"\nrefresh=");putu(k,refresh);puts_(k,"\n");
}
static unsigned command(TSHState *s,const TSHJob *j,TSHReply *r){
 Sink k={.page=r->payload,.want=j->cmd==TSH_CMD_PEEK32?0:j->arg,.cap=tsh_cap(j->cmd)};   /* peek32's arg is the address */
 uint32_t mode=0,bytes=0;unsigned result=TSH_R_OK;
 if(tsh_takes_path(j->cmd)){
  result=walk(s,j->path,&mode,&bytes);if(result!=TSH_R_OK)return result;
  if(j->cmd==TSH_CMD_LS&&(mode&S_TYPE)!=S_DIR)return TSH_R_NOTFILE;
  if(j->cmd==TSH_CMD_CAT&&(mode&S_TYPE)!=S_FILE)return TSH_R_NOTFILE;   /* a link, a folder or a device: refused */
 }
 switch(j->cmd){
 case TSH_CMD_VERSION:{
  const uint8_t *b=shell_io_build();puts_(&k,"build=");for(unsigned i=0;i<32;i++){char h[2]={hexdigit[b[i]>>4],hexdigit[b[i]&15]};put(&k,h,2);}
  puts_(&k," stock=");puts_(&k,shell_io_stock());puts_(&k," label=");puts_(&k,shell_io_label());puts_(&k,"\n");break;}
 case TSH_CMD_UPTIME:puts_(&k,"ms=");putu(&k,shell_io_ms());puts_(&k," epoch=");putu(&k,shell_io_epoch());puts_(&k,"\n");break;
 case TSH_CMD_FREE:
  if(file_into(s,&k,"/proc/meminfo"))puts_(&k,"meminfo=unreadable\n");
  if(j->lv_valid){puts_(&k,"lvgl_used=");putu(&k,j->lv_used);puts_(&k," lvgl_peak=");putu(&k,j->lv_peak);puts_(&k,"\n");}
  else puts_(&k,"lvgl=unreadable\n");
  break;
 case TSH_CMD_DF:
  for(unsigned i=0;i<sizeof df_mounts/sizeof *df_mounts;i++){
   uint32_t v[3];puts_(&k,df_mounts[i]);
   if(!shell_io_volume(df_mounts[i],v)){puts_(&k," unreadable\n");continue;}
   puts_(&k," bsize=");putu(&k,v[0]);puts_(&k," blocks=");putu(&k,v[1]);puts_(&k," bfree=");putu(&k,v[2]);puts_(&k,"\n");
  }
  break;
 case TSH_CMD_LS:result=list(s,&k,j->path);break;
 case TSH_CMD_STAT:{char t[2]={type_of(mode),0};puts_(&k,"type=");puts_(&k,t);puts_(&k," bytes=");putu(&k,bytes);puts_(&k," mode=");puto(&k,mode);puts_(&k,"\n");break;}
 case TSH_CMD_CAT:return cat(s,j,bytes,r);
 case TSH_CMD_PS:result=ps(s,&k);break;
 case TSH_CMD_LOG:return logtail(s,j,r);
 case TSH_CMD_PEEK32:puts_(&k,"0x");putx(&k,TSH_PEEK_CHIP_ID);puts_(&k,"=0x");putx(&k,shell_io_chip_id());puts_(&k,"\n");break;
 case TSH_CMD_BRSTATE:brstate(s,&k,j->refresh);break;
 default:return TSH_R_CMD;
 }
 if(result!=TSH_R_OK)return result;
 finish(&k,r);return TSH_R_OK;
}
void shell_job(TSHState *s,const TSHJob *j){
 if(!s||!j)return;   /* never: the UI thread posts only with its block */
 TSHReply *r=&s->reply;memset(r,0,sizeof *r);r->session=j->session;r->sequence=j->sequence;r->op=TSH_OP_RUN;r->cmd=j->cmd;
 r->result=(uint8_t)command(s,j,r);
 if(r->result!=TSH_R_OK){r->length=0;r->flags=0;r->offset=r->total=0;}
 size_t n=tsr_encode(s->record,r),w=tsr_envelope(s->wire,s->record,n);
 if(w)shell_io_send(s->wire,w);
 shell_io_note(TSH_OP_RUN,j->cmd,r->result,j->ui_ms*1000u,r->length);
 __atomic_store_n(&s->busy,0u,__ATOMIC_RELEASE);   /* the last step: the buffers are the UI thread's again */
}
