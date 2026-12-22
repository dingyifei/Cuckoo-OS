/* Host test of the glasses shell (src/shell-v1: shell_native.c with shell_core.c and shell_codec.c) against a model of the
 * stock calls: a small file system (files, folders, a link, /proc with a status file per task, the log ring), the gate's
 * inputs, the job queue and the business-15 send. TSQ: frames go in through shell_native_message and the replies are read
 * back with the shared codec. Covered: the routing, the gate one condition at a time and its order (the install check last, at OPEN and RUN only), OPEN/CLOSE/PATH/RUN,
 * the session and sequence rules, busy and a lost job, the lease and the tick, every command's bytes at offset 0, paging
 * (identical bytes, seekable and not), the caps and truncation, every path refusal, re_open only ever read-only, the [TSH]
 * line. The model is what the static reading says the stock calls do; it is not device evidence. */
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
/* The one fixed load can't run on a host: the glue's own function is compiled but the test answers in its place. */
#define shell_io_chip_id shell_io_chip_id_on_glasses
#include "../src/shell-v1/shell_native.c"
#ifdef TIO_RELEASE_LABEL   /* build.py's -D; the layout step shell_native_label */
#define LABEL TIO_RELEASE_LABEL
#else
#define LABEL "release"
#endif
#undef shell_io_chip_id
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
static uint32_t ChipId=0x06a40000u;uint32_t shell_io_chip_id(void){return ChipId;}
/* ------------------------------------------------------------------ gate inputs */
static int Mon=1,Bonded=1,Connected=1,Ota,Open=1,Refresh,DumpSession,DumpOpen,Lock=1;static uint32_t Ms=400000,RefreshStatus=6;
static int Monitors,Link,System;
void *nav_monitors(void){return Mon?&Monitors:NULL;}void *nav_link(void *m){CHECK(m==&Monitors);return &Link;}void *fm_system(void *m){CHECK(m==&Monitors);return &System;}
int nav_connection(unsigned f){CHECK(f==TIO_STOCK_LINK_CONNECTED);return Connected;}unsigned tgr_ota_status(void *s){CHECK(s==&System);return (unsigned)Ota;}bool nav_bonded(void *l){CHECK(l==&Link);return Bonded;}
bool lock_native_open(void){return Open;}
static TDDState Dump;void *lock_dump_any(void){Dump.session=(uint32_t)DumpSession;Dump.open=(uint32_t)DumpOpen;return &Dump;}
static void *Slot;void **lock_shell_slot(void){return Lock?&Slot:NULL;}
static int Install;static unsigned InstallAsks;bool br_update_busy(void){InstallAsks++;return Install;}
static unsigned Walks;bool br_copy_question(void){Walks++;return Refresh;}unsigned br_refresh_status(void){return RefreshStatus;}
static bool ReceiptFits=true;bool br_receipt_fits(const void *d,unsigned n,const uint8_t b[32],BRPackage *o){(void)d;(void)b;(void)o;return n==BR_RECEIPT_BYTES&&ReceiptFits;}
static bool LvValid=true;int td_gettid(void){return 3;}void td_init(TDDiagnostics *d,uint32_t b){memset(d,0,sizeof *d);d->build=b;}
void td_stock_light(void *o,TDDiagnostics *d){CHECK(((TDLightOwner *)o)->owner_tid==3);if(LvValid){d->values[TD_LV_USED]=10;d->values[TD_LV_PEAK]=20;d->valid|=1u<<TD_LV_USED|1u<<TD_LV_PEAK;}}
/* ------------------------------------------------------------------ heap, time, log, send, queue */
static unsigned Allocs,Frees,AllocFails;void *stream_memalign(size_t a,size_t n){if(AllocFails){AllocFails--;return NULL;}void *p;CHECK(!posix_memalign(&p,a<8?8:a,n));Allocs++;return p;}void stream_free(void *p){Frees++;free(p);}
uint32_t stream_tick(void){return Ms;}static uint32_t Random=0x5eed0001u;uint32_t tap_random(void){return Random;}int64_t pmu_rtc_epoch(void){return 1797000000;}
static unsigned Notes;static char Note[256];
void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *f,...){(void)a;(void)b;(void)c;(void)d;CHECK(!strcmp(f,"[TSH] op=%u cmd=%u res=%u us=%u bytes=%u"));
 va_list v;va_start(v,f);vsnprintf(Note,sizeof Note,f,v);va_end(v);Notes++;}
static uint8_t Sent[TSH_WIRE_MAX];static unsigned SentN,Sends;
int tdp_rnlink_send(unsigned b,const uint8_t *p,unsigned n,void *x){CHECK(b==15&&!x&&n<=TSH_WIRE_MAX);memcpy(Sent,p,n);SentN=n;Sends++;return 0;}
static void (*PostFn)(uint8_t,void *);static void *PostArg;static unsigned Posts,PostFails;
int stock_ctl_post(void (*f)(uint8_t,void *),uint8_t c,void *a,int n,uint8_t q){CHECK(!c&&!q&&n==(int)sizeof(TSHJob)&&a);if(PostFails){PostFails--;return -1;}CHECK(!PostArg);PostFn=f;PostArg=a;Posts++;return 0;}
static TSHReply Last;
static void run_job(void){CHECK(PostArg);void *a=PostArg;PostArg=NULL;unsigned s=Sends;PostFn(0,a);free(a);CHECK(Sends==s+1);   /* the control thread: the call, then its free */
 uint8_t rec[TSH_REPLY_MAX];size_t n;CHECK(tsr_unenvelope(Sent,SentN,rec,&n)&&tsr_decode(rec,n,&Last));}
/* ------------------------------------------------------------------ the file system */
enum {DIR_=0x41ed,FILE_=0x81a4,LINK_=0xa1ff,CHR_=0x21b6};
typedef struct {const char *path;uint32_t mode;const uint8_t *data;uint32_t bytes;bool noseek;} Node;
static char StatusBig[70*1024];static uint8_t Big[70*1024],Record0[BR_RECEIPT_BYTES],Receipt[BR_RECEIPT_BYTES],Ring[TSH_LOG_READ_MAX+4096];static uint32_t RingBytes=5000;
static const char Meminfo[]="                   total       used       free    maxused    maxfree  nused  nfree name\n       1000        600        400        700        300     10      5 Umem\n";
static const char Status1[]="Name:       Idle Task\nType:       Kernel thread\nGroup:      0\nState:      Running\nFlags:      N--\nPriority:   0 (0)\nScheduler:  SCHED_FIFO\n";
static const char Status7[]="Name:       rnlink\nType:       Task\nState:      Waiting,Semaphore\nPriority:   120 (120)\n";
static uint8_t Attempts[2]={1,0xfe};
static Node Fs[128];static unsigned FsN;
static void add(const char *p,uint32_t mode,const void *data,uint32_t bytes,bool noseek){CHECK(FsN<128);Fs[FsN++]=(Node){p,mode,data,bytes,noseek};}
static const Node *find(const char *p){for(unsigned i=0;i<FsN;i++)if(!strcmp(Fs[i].path,p))return &Fs[i];return NULL;}
static int Errno;int *tap_fs_errno(void){return &Errno;}
static struct {const Node *n;uint32_t at;bool used;} Fd[8];static unsigned Opens,OpenNow,Intr;
int re_open(const char *p,int flags,...){CHECK(flags==1);Opens++;   /* only ever read-only */
 const Node *n=find(p);if(!n||(n->mode&0xf000)==0x4000){Errno=2;return -1;}
 for(int i=0;i<8;i++)if(!Fd[i].used){Fd[i].n=n;Fd[i].at=0;Fd[i].used=true;OpenNow++;return i+3;}
 Errno=24;return -1;}
int re_close(int fd){CHECK(fd>=3&&fd<11&&Fd[fd-3].used);Fd[fd-3].used=false;OpenNow--;return 0;}
int re_read(int fd,void *p,unsigned n){CHECK(fd>=3&&fd<11&&Fd[fd-3].used);if(Intr){Intr--;Errno=4;return -1;}
 const Node *x=Fd[fd-3].n;uint32_t size=x->data==Ring?RingBytes:x->bytes,at=Fd[fd-3].at;unsigned k=at<size?(size-at<n?size-at:n):0;
 if(k>300&&x->data!=Ring)k=300;   /* short reads, as a file system may give */
 memcpy(p,x->data+at,k);Fd[fd-3].at+=k;return (int)k;}
long long re_seek(int fd,long long off,int whence){CHECK(fd>=3&&fd<11&&Fd[fd-3].used&&!whence&&off>=0);if(Fd[fd-3].n->noseek){Errno=29;return -1;}Fd[fd-3].at=(uint32_t)off;return off;}
int re_lstat(const char *p,void *out){const Node *n=find(p);if(!n){Errno=2;return -1;}uint32_t *w=out;w[2]=n->mode;w[8]=(n->mode&0xf000)==0x8000&&!n->noseek?n->bytes:0;w[9]=0;return 0;}   /* procfs: size 0 */
typedef struct {const char *dir;unsigned next;bool used;uint8_t entry[1+64];} Dir;static Dir Dirs[2];static unsigned DirsOpen;
void *stock_opendir(const char *p){const Node *n=find(p);if(!n||(n->mode&0xf000)!=0x4000)return NULL;for(int i=0;i<2;i++)if(!Dirs[i].used){Dirs[i].dir=n->path;Dirs[i].next=0;Dirs[i].used=true;DirsOpen++;return &Dirs[i];}return NULL;}
void *stock_readdir(void *d){
 Dir *x=d;size_t k=strlen(x->dir);
 while(x->next<FsN){const Node *n=&Fs[x->next++];if(strncmp(n->path,x->dir,k)||n->path[k]!='/'||strchr(n->path+k+1,'/'))continue;
  x->entry[0]=(n->mode&0xf000)==0x4000?TIO_STOCK_DIRENT_FOLDER:8;snprintf((char *)x->entry+TIO_STOCK_DIRENT_NAME,64,"%s",n->path+k+1);return x->entry;}
 return NULL;}
int stock_closedir(void *d){Dir *x=d;CHECK(x->used);x->used=false;DirsOpen--;return 0;}
int tap_fs_statfs(const char *p,void *o){uint32_t *w=o;if(!strcmp(p,"/data"))return -1;w[2]=4096;w[4]=p[5]=='n'&&p[10]=='d'?1000:500;w[6]=123;return 0;}
static void fs(void){
 FsN=0;for(unsigned i=0;i<sizeof Big;i++)Big[i]=(uint8_t)(i*31+i/251);
 for(unsigned i=0;i<sizeof Ring;i++)Ring[i]=(uint8_t)('a'+i%26);
 add("/tmp",DIR_,NULL,0,0);add("/tmp/a.txt",FILE_,"hello",5,0);add("/tmp/sub",DIR_,NULL,0,0);add("/tmp/sub/x",FILE_,"x",1,0);add("/tmp/big",FILE_,Big,sizeof Big,0);
 add("/tmp/link",LINK_,NULL,0,0);add("/tmp/link/x",FILE_,"no",2,0);add("/tmp/record.wav",FILE_,"RIFF",4,0);
 add("/proc",DIR_,NULL,0,0);add("/proc/1",DIR_,NULL,0,0);memset(StatusBig,'#',sizeof StatusBig);memcpy(StatusBig,Status1,sizeof Status1-1);for(size_t i=sizeof Status1;i<sizeof StatusBig;i+=64)StatusBig[i]='\n';
 add("/proc/1/status",FILE_,StatusBig,sizeof StatusBig,1);add("/proc/7",DIR_,NULL,0,0);add("/proc/7/status",FILE_,Status7,sizeof Status7-1,1);
 add("/proc/meminfo",FILE_,Meminfo,sizeof Meminfo-1,1);add("/proc/self",DIR_,NULL,0,0);add("/proc/big",FILE_,Big,sizeof Big,1);
 add("/mnt",DIR_,NULL,0,0);add("/mnt/nand_data",DIR_,NULL,0,0);add("/mnt/nand_ota",DIR_,NULL,0,0);
 add("/mnt/nand_data/turbo_br.attempts",FILE_,Attempts,2,0);add("/mnt/nand_data/turbo_br.record",FILE_,Record0,BR_RECEIPT_BYTES,0);
 add("/mnt/nand_ota/.br-published",FILE_,Receipt,BR_RECEIPT_BYTES,0);
 add("/mnt/nand_data/turbo_br_retained",DIR_,NULL,0,0);add("/mnt/nand_data/turbo_br_retained/smf.json",FILE_,"{}",2,0);add("/mnt/nand_data/turbo_br_retained/nuttx_ap.bin",FILE_,Big,9999,0);
 add("/dev",DIR_,NULL,0,0);add("/dev/rnsyslog",CHR_,Ring,0,0);
 memset(Record0,0x5a,sizeof Record0);Record0[0]=BR_RECORD;Record0[1]=2;Record0[2]='R';Record0[3]='B';uint32_t c=tsh_crc(Record0,BR_RECEIPT_BYTES-4);memcpy(Record0+BR_RECEIPT_BYTES-4,&c,4);
}
/* ------------------------------------------------------------------ the phone side */
static uint32_t Seq=1;
static bool send_req(TSHRequest q){
 uint8_t raw[32],wire[74];tsq_encode(raw,&q);tsq_carrier(wire,raw);unsigned before=Sends;CHECK(shell_native_message(wire,74));
 if(Sends==before)return false;
 uint8_t rec[TSH_REPLY_MAX];size_t n;CHECK(tsr_unenvelope(Sent,SentN,rec,&n)&&tsr_decode(rec,n,&Last));CHECK(Last.sequence==q.sequence&&Last.op==q.op&&Last.cmd==q.cmd);
 return true;
}
static unsigned open_(void){TSHRequest q={.op=TSH_OP_OPEN,.sequence=Seq++,.arg=TSH_TIER_A};CHECK(send_req(q));return Last.result;}
static uint32_t Session;
static void path(const char *p){unsigned c=tsh_path_count(p);CHECK(c);for(unsigned i=0;i<c;i++){TSHRequest q={.op=TSH_OP_PATH,.part=(uint8_t)(i<<4|c),.session=Session,.sequence=Seq++};tsh_path_split(p,i,q.data);CHECK(send_req(q)&&Last.result==TSH_R_OK);}}
/* A RUN: the UI thread's answer (a refusal), or the job's after it runs. */
static unsigned run_(unsigned cmd,uint32_t arg){
 TSHRequest q={.op=TSH_OP_RUN,.cmd=(uint8_t)cmd,.session=Session,.sequence=Seq++,.arg=arg};
 if(send_req(q)){CHECK(!PostArg&&Last.result);return Last.result;}
 CHECK(PostArg);unsigned notes=Notes;run_job();CHECK(Notes==notes+1&&Last.sequence==q.sequence&&Last.op==TSH_OP_RUN&&Last.cmd==cmd);
 CHECK(!__atomic_load_n(&((TSHState *)Slot)->busy,__ATOMIC_ACQUIRE));return Last.result;
}
/* The whole output, page by page; each page's offset, flags and total checked on the way. */
static size_t whole(unsigned cmd,uint8_t *out,size_t cap,uint16_t *flags,uint32_t *total){
 size_t at=0;
 for(unsigned guard=0;guard<1000;guard++){
  CHECK(run_(cmd,(uint32_t)at)==TSH_R_OK&&Last.offset==at&&at+Last.length<=cap);memcpy(out+at,Last.payload,Last.length);at+=Last.length;
  if(Last.flags&TSH_F_LAST){*flags=Last.flags;*total=Last.total;CHECK(Last.total==at);return at;}
  CHECK(Last.length==TSH_PAGE&&!(Last.flags&TSH_F_TRUNCATED));
 }
 CHECK(0);return 0;
}
static bool text(const char *want){if(Last.result||Last.length!=strlen(want)||memcmp(Last.payload,want,Last.length)){fprintf(stderr,"got [%.*s] want [%s]\n",Last.length,Last.payload,want);return false;}return true;}
int main(void){
 fs();
 /* Routing: only TSQ: frames are the shell's; one before the lock exists is dropped, and nothing is made. */
 {uint8_t raw[32],wire[74];TSHRequest q={.op=TSH_OP_OPEN,.sequence=1,.arg=1};tsq_encode(raw,&q);tsq_carrier(wire,raw);
  uint8_t other[74];memcpy(other,wire,74);other[8]='D';CHECK(!shell_native_message(other,74)&&!shell_native_message(wire,73));
  memcpy(other,wire,74);other[20]='G';CHECK(!shell_native_message(other,74));
  Lock=0;CHECK(shell_native_message(wire,74)&&!Sends&&!Slot);Lock=1;
  memcpy(other,wire,74);other[12]^=1;CHECK(shell_native_message(other,74)&&!Sends&&!Slot);}   /* a bad CRC: dropped, no reply */
 shell_native_tick(NULL);CHECK(!Walks);
 /* The gate, one condition at a time, and the order: with every condition failing, each fix uncovers the next. */
 struct {int *what,bad,good;unsigned result;} g[]={{&Mon,0,1,TSH_R_BLOCKED},{&Bonded,0,1,TSH_R_BLOCKED},{&Connected,0,1,TSH_R_BLOCKED},{&Ota,1,0,TSH_R_UPDATE},
  {&Open,0,1,TSH_R_LOCKED},{&Refresh,1,0,TSH_R_REFRESH},{&DumpSession,1,0,TSH_R_COPY},{&DumpOpen,1,0,TSH_R_COPY},{&Install,1,0,TSH_R_INSTALL}};
 for(size_t i=0;i<sizeof g/sizeof *g;i++){*g[i].what=g[i].bad;CHECK(open_()==g[i].result&&!Slot&&!Last.session&&!Last.length);*g[i].what=g[i].good;}
 Ms=299999;CHECK(open_()==TSH_R_EARLY);Ms=300000;
 Mon=Ota=0;Open=0;Refresh=DumpSession=Install=1;Ms=1000;InstallAsks=0;
 unsigned order[]={TSH_R_BLOCKED,TSH_R_UPDATE,TSH_R_LOCKED,TSH_R_EARLY,TSH_R_REFRESH,TSH_R_COPY,TSH_R_INSTALL,TSH_R_OK};
 CHECK(open_()==order[0]);Mon=1;Ota=1;CHECK(open_()==order[1]);Ota=0;CHECK(open_()==order[2]);Open=1;CHECK(open_()==order[3]);Ms=400000;CHECK(open_()==order[4]);Refresh=0;CHECK(open_()==order[5]);DumpSession=0;
 CHECK(InstallAsks==0);CHECK(open_()==order[6]&&InstallAsks==1);Install=0;   /* asked only once the rest passed, and last */
 CHECK(!Slot&&Notes==Sends&&Sends==17&&!Posts);
 /* OPEN: a session id from tap_random, the lease and the caps; the [TSH] line. */
 CHECK(open_()==TSH_R_OK&&Slot&&Last.session==Random&&Last.length==8&&Last.flags==TSH_F_LAST&&Last.total==8);
 {uint32_t v[2];memcpy(v,Last.payload,8);CHECK(v[0]==600&&v[1]==1);}Session=Last.session;CHECK(!strcmp(Note,"[TSH] op=1 cmd=0 res=0 us=0 bytes=8"));
 /* Tier: only bit A. */
 {TSHRequest q={.op=TSH_OP_OPEN,.sequence=Seq++,.arg=3};CHECK(send_req(q)&&Last.result==TSH_R_TIER);q.arg=0;q.sequence=Seq++;CHECK(send_req(q)&&Last.result==TSH_R_TIER);}
 /* Session and sequence. */
 {TSHRequest q={.op=TSH_OP_RUN,.cmd=1,.session=Session+1,.sequence=Seq++};CHECK(send_req(q)&&Last.result==TSH_R_SESSION);
  q.session=Session;q.sequence=1;CHECK(send_req(q)&&Last.result==TSH_R_SEQUENCE);   /* lower than the last accepted */
  CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_OK);q.sequence=Seq-1;CHECK(send_req(q)&&Last.result==TSH_R_SEQUENCE);}   /* a repeat */
 /* Every command at offset 0. */
 CHECK(run_(TSH_CMD_VERSION,0)==TSH_R_OK&&text("build=0000000000000000000000000000000000000000000000000000000000000000 stock=1.0.7.22 label=" LABEL "\n")&&Last.flags==TSH_F_LAST);
 Ms=400123;CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_OK&&text("ms=400123 epoch=1797000000\n"));
 {char want[512];snprintf(want,sizeof want,"%slvgl_used=10 lvgl_peak=20\n",Meminfo);uint8_t out[1024];uint16_t f;uint32_t t;size_t n=whole(TSH_CMD_FREE,out,sizeof out,&f,&t);CHECK(n==strlen(want)&&!memcmp(out,want,n)&&f==TSH_F_LAST);}
 LvValid=false;{uint8_t out[1024];uint16_t f;uint32_t t;size_t n=whole(TSH_CMD_FREE,out,sizeof out,&f,&t);CHECK(n>16&&!memcmp(out+n-16,"lvgl=unreadable\n",16));}LvValid=true;
 CHECK(run_(TSH_CMD_DF,0)==TSH_R_OK&&text("/mnt/nand_data bsize=4096 blocks=1000 bfree=123\n/mnt/nand_ota bsize=4096 blocks=500 bfree=123\n/data unreadable\n"));
 path("/tmp");CHECK(run_(TSH_CMD_LS,0)==TSH_R_OK&&text("f 5 a.txt\nd 0 sub\nf 71680 big\nf 0 link\nf 4 record.wav\n"));
 path("/tmp/a.txt");CHECK(run_(TSH_CMD_STAT,0)==TSH_R_OK&&text("type=f bytes=5 mode=100644\n"));
 path("/tmp/link");CHECK(run_(TSH_CMD_STAT,0)==TSH_R_OK&&text("type=l bytes=0 mode=120777\n"));   /* reported, not followed */
 path("/tmp/sub");CHECK(run_(TSH_CMD_STAT,0)==TSH_R_OK&&text("type=d bytes=0 mode=40755\n"));
 path("/tmp/a.txt");CHECK(run_(TSH_CMD_CAT,0)==TSH_R_OK&&text("hello")&&Last.flags==TSH_F_LAST&&Last.total==5);
 CHECK(run_(TSH_CMD_PS,0)==TSH_R_OK&&text("pid=1 name=Idle Task state=Running priority=0 (0)\npid=7 name=rnlink state=Waiting,Semaphore priority=120 (120)\n"));
 CHECK(run_(TSH_CMD_PEEK32,TSH_PEEK_CHIP_ID)==TSH_R_OK&&text("0x40080000=0x06a40000\n")&&Last.offset==0);
 CHECK(run_(TSH_CMD_PEEK32,0x40080004u)==TSH_R_ADDR&&!Last.length);CHECK(run_(TSH_CMD_PEEK32,0)==TSH_R_ADDR);
 CHECK(run_(TSH_CMD_BRSTATE,0)==TSH_R_OK&&text("attempts=1\nreceipt=fits bytes=328\nrecord0=present bytes=328 valid=1\nrecord1=absent\nretained: smf.json=2 nuttx_ap.bin=9999\nrefresh=6\n"));
 Attempts[1]=0;Record0[9]^=1;ReceiptFits=false;CHECK(run_(TSH_CMD_BRSTATE,0)==TSH_R_OK&&text("attempts=bad\nreceipt=other bytes=328\nrecord0=present bytes=328 valid=0\nrecord1=absent\nretained: smf.json=2 nuttx_ap.bin=9999\nrefresh=6\n"));
 Attempts[1]=0xfe;Record0[9]^=1;ReceiptFits=true;
 RefreshStatus=1;CHECK(run_(TSH_CMD_BRSTATE,0)==TSH_R_REFRESH);RefreshStatus=5;CHECK(run_(TSH_CMD_BRSTATE,0)==TSH_R_REFRESH);RefreshStatus=6;
 /* log: the last n bytes, from the ring's oldest byte on; pages asked for with total-256. */
 {CHECK(run_(TSH_CMD_LOG,0)==TSH_R_OK&&Last.total==4096&&Last.length==256&&!Last.flags&&!memcmp(Last.payload,Ring+RingBytes-4096,256));
  uint8_t out[16384];uint32_t got=0,ask=0;
  for(;;){CHECK(run_(TSH_CMD_LOG,ask)==TSH_R_OK);memcpy(out+got,Last.payload,Last.length);got+=Last.length;if(Last.flags&TSH_F_LAST)break;ask=Last.total-256;}
  CHECK(got==4096&&!memcmp(out,Ring+RingBytes-4096,4096));
  CHECK(run_(TSH_CMD_LOG,100)==TSH_R_OK&&Last.total==100&&Last.length==100&&Last.flags==TSH_F_LAST&&!memcmp(Last.payload,Ring+RingBytes-100,100));
  RingBytes=200;CHECK(run_(TSH_CMD_LOG,0)==TSH_R_OK&&Last.total==200&&Last.flags==TSH_F_LAST&&!memcmp(Last.payload,Ring,200));
  RingBytes=0;CHECK(run_(TSH_CMD_LOG,0)==TSH_R_OK&&!Last.total&&!Last.length&&Last.flags==TSH_F_LAST);
  RingBytes=300000;CHECK(run_(TSH_CMD_LOG,20000)==TSH_R_OK&&Last.total==16384&&!memcmp(Last.payload,Ring+RingBytes-16384,256));
  CHECK(run_(TSH_CMD_LOG,256)==TSH_R_OK&&Last.flags==TSH_F_LAST);CHECK(run_(TSH_CMD_LOG,300)==TSH_R_OK&&!Last.flags);
  /* The ring longer than a pass may read: IO, never a window from the middle of it. One byte shorter: read. */
  RingBytes=TSH_LOG_READ_MAX;CHECK(run_(TSH_CMD_LOG,0)==TSH_R_IO&&!Last.length);
  RingBytes=TSH_LOG_READ_MAX-1;CHECK(run_(TSH_CMD_LOG,0)==TSH_R_OK&&!memcmp(Last.payload,Ring+RingBytes-4096,256));
  RingBytes=5000;}
 /* Paging: cat of a 70 KiB file is cut at 64 KiB; sought or read on, the bytes are the same. */
 {static uint8_t out[70*1024];uint16_t f;uint32_t t;path("/tmp/big");size_t n=whole(TSH_CMD_CAT,out,sizeof out,&f,&t);
  CHECK(n==65536&&!memcmp(out,Big,n)&&f==(TSH_F_LAST|TSH_F_TRUNCATED)&&t==65536);
  CHECK(run_(TSH_CMD_CAT,256)==TSH_R_OK&&Last.total==65536&&!Last.flags&&!memcmp(Last.payload,Big+256,256));
  CHECK(run_(TSH_CMD_CAT,65536)==TSH_R_INVALID);   /* at the cap: refused (Amendment 3 item 2), the page before it is the last */
  CHECK(run_(TSH_CMD_CAT,65280)==TSH_R_OK&&Last.length==256&&Last.flags==(TSH_F_LAST|TSH_F_TRUNCATED)&&!memcmp(Last.payload,Big+65280,256));
  path("/proc/1/status");static uint8_t out2[70*1024];size_t m=whole(TSH_CMD_CAT,out2,sizeof out2,&f,&t);CHECK(m==65536&&!memcmp(out2,StatusBig,m)&&f==(TSH_F_LAST|TSH_F_TRUNCATED));
  CHECK(run_(TSH_CMD_CAT,512)==TSH_R_OK&&Last.total==TSH_TOTAL_UNKNOWN&&!memcmp(Last.payload,StatusBig+512,256));   /* /proc: size 0, so not known */
  /* cat under /proc: meminfo and <pid>/status only (SPEC-A Amendment 2); ls and stat of /proc stay allowed. */
  path("/proc/meminfo");CHECK(run_(TSH_CMD_CAT,0)==TSH_R_OK&&Last.length>0);
  {const char *no[]={"/proc/big","/proc/cpuinfo","/proc/fs/usage","/proc/12x/stat","/proc/7/stat","/proc/7/status/x","/proc//status","/proc/self/status","/PROC/big","/proc/meminfo2"};
   for(size_t i=0;i<sizeof no/sizeof *no;i++){path(no[i]);CHECK(run_(TSH_CMD_CAT,0)==TSH_R_PATH);}}
  /* /tmp/db and below: refused for ls, stat and cat (SPEC-A Amendment 3), before any read; its neighbours are not. */
  {unsigned opens=Opens;const char *db[]={"/tmp/db","/tmp/db/","/tmp/db/kv","/TMP/DB/x","/tmp//db/a/b"};
   for(size_t i=0;i<sizeof db/sizeof *db;i++)for(unsigned c=TSH_CMD_LS;c<=TSH_CMD_CAT;c++){path(db[i]);CHECK(run_(c,0)==TSH_R_PATH);}
   CHECK(Opens==opens);path("/tmp/dbx");CHECK(run_(TSH_CMD_STAT,0)==TSH_R_NOTFOUND);path("/tmp/d");CHECK(run_(TSH_CMD_STAT,0)==TSH_R_NOTFOUND);}
  path("/proc/big");CHECK(run_(TSH_CMD_STAT,0)==TSH_R_OK);path("/proc");CHECK(run_(TSH_CMD_LS,0)==TSH_R_OK);path("/proc/7");CHECK(run_(TSH_CMD_LS,0)==TSH_R_OK);
  path("/tmp/a.txt");CHECK(run_(TSH_CMD_CAT,100)==TSH_R_OK&&!Last.length&&Last.flags==TSH_F_LAST);}   /* past the end */
 /* Offsets from the phone are bounded by the cap (SPEC-A Amendment 3 item 2): at or past it, INVALID on the UI thread, before
  * any read (no job is posted, nothing is opened). log (bytes wanted) and peek32 (an address) take other arguments. */
 {unsigned opens=Opens;
  path("/tmp");CHECK(run_(TSH_CMD_LS,0xffffff00u)==TSH_R_INVALID);
  path("/tmp/big");CHECK(run_(TSH_CMD_CAT,0xfffffff0u)==TSH_R_INVALID);CHECK(run_(TSH_CMD_CAT,65536)==TSH_R_INVALID);
  path("/proc/1/status");CHECK(run_(TSH_CMD_CAT,0xffffff00u)==TSH_R_INVALID);
  CHECK(run_(TSH_CMD_PS,8192)==TSH_R_INVALID&&run_(TSH_CMD_BRSTATE,1024)==TSH_R_INVALID&&run_(TSH_CMD_VERSION,256)==TSH_R_INVALID);
  CHECK(Opens==opens);
  path("/tmp/big");CHECK(run_(TSH_CMD_CAT,65535)==TSH_R_OK&&Last.length==1&&Last.payload[0]==Big[65535]);
  CHECK(run_(TSH_CMD_VERSION,255)==TSH_R_OK);}
 /* Paging of a built text: ls of a folder with many entries; the pages join, and the cap cuts. */
 {static char names[300][24];unsigned before=FsN;for(unsigned i=0;i<40;i++){snprintf(names[i],24,"/tmp/sub/file%02u",i);add(names[i],FILE_,"abc",3,0);}
  path("/tmp/sub");uint8_t out[4096];uint16_t f;uint32_t t;size_t n=whole(TSH_CMD_LS,out,sizeof out,&f,&t);
  CHECK(n>256&&f==TSH_F_LAST&&t==n&&!memcmp(out,"f 1 x\nf 3 file00\n",17)&&!memcmp(out+n-11,"f 3 file39\n",11)&&n==6+40*11);
  CHECK(run_(TSH_CMD_LS,0)==TSH_R_OK&&Last.total==TSH_TOTAL_UNKNOWN&&!Last.flags);FsN=before;}
 /* Path refusals, before any job: none, half, the rules; then the glasses' own checks: missing, a link on the way, kinds. */
 {TSHState *s=Slot;tsh_path_reset(&s->path);CHECK(run_(TSH_CMD_LS,0)==TSH_R_PATH&&!PostArg);
  TSHRequest q={.op=TSH_OP_PATH,.part=0x02,.session=Session,.sequence=Seq++};memcpy(q.data,"/tmp/sub",8);CHECK(send_req(q)&&Last.result==TSH_R_OK);CHECK(run_(TSH_CMD_LS,0)==TSH_R_LONG);
  q.part=0x22;q.sequence=Seq++;CHECK(send_req(q)&&Last.result==TSH_R_LONG);}
 const struct {const char *p;unsigned cmd,r;} refused[]={{"/dev/rnsyslog",TSH_CMD_CAT,TSH_R_PATH},{"/tmp/../dev",TSH_CMD_LS,TSH_R_PATH},{"/mnt/nand_data/recordings",TSH_CMD_LS,TSH_R_PATH},
  {"/mnt/nand_data/turbo_lock_v1_0.cfg",TSH_CMD_STAT,TSH_R_PATH},{"/tmp/record.wav",TSH_CMD_CAT,TSH_R_PATH},{"/mnt",TSH_CMD_LS,TSH_R_PATH},
  {"/tmp/none",TSH_CMD_STAT,TSH_R_NOTFOUND},{"/tmp/none/x",TSH_CMD_CAT,TSH_R_NOTFOUND},{"/tmp/link/x",TSH_CMD_CAT,TSH_R_NOTFILE},{"/tmp/link/x",TSH_CMD_STAT,TSH_R_NOTFILE},
  {"/tmp/link",TSH_CMD_CAT,TSH_R_NOTFILE},{"/tmp/sub",TSH_CMD_CAT,TSH_R_NOTFILE},{"/tmp/a.txt",TSH_CMD_LS,TSH_R_NOTFILE},{"/tmp/link",TSH_CMD_LS,TSH_R_NOTFILE}};
 for(size_t i=0;i<sizeof refused/sizeof *refused;i++){path(refused[i].p);unsigned r=run_(refused[i].cmd,0);if(r!=refused[i].r){fprintf(stderr,"refusal %zu (%s): %u\n",i,refused[i].p,r);exit(1);}CHECK(!Last.length);}
 CHECK(run_(TSH_CMD_LOG+0,0)==TSH_R_OK);   /* a path command's refusal leaves the others alone */
 /* A read interrupted once is read again; three times is an error. */
 path("/tmp/a.txt");Intr=1;CHECK(run_(TSH_CMD_CAT,0)==TSH_R_OK&&text("hello"));Intr=3;CHECK(run_(TSH_CMD_CAT,0)==TSH_R_IO);Intr=0;
 /* Busy: a posted job that has not run makes every request BUSY without using up its number; after 30 s it is taken as
  * lost. The gate is asked again at the RUN. */
 {TSHRequest q={.op=TSH_OP_RUN,.cmd=TSH_CMD_UPTIME,.session=Session,.sequence=Seq++};CHECK(!send_req(q)&&PostArg);void *lost=PostArg;PostArg=NULL;
  TSHRequest r2={.op=TSH_OP_RUN,.cmd=TSH_CMD_UPTIME,.session=Session,.sequence=Seq++};CHECK(send_req(r2)&&Last.result==TSH_R_BUSY);
  CHECK(send_req(r2)&&Last.result==TSH_R_BUSY);   /* the same number again: still BUSY, not SEQUENCE */
  TSHRequest o={.op=TSH_OP_OPEN,.sequence=Seq++,.arg=1};CHECK(send_req(o)&&Last.result==TSH_R_BUSY);
  Ms+=TSH_BUSY_MS;r2.sequence=Seq++;CHECK(!send_req(r2)&&PostArg);run_job();CHECK(Last.result==TSH_R_OK);
  PostArg=lost;run_job();CHECK(Last.result==TSH_R_OK&&Last.sequence==q.sequence);}   /* the late job still answers its own request */
 /* A post that fails: BUSY, and the slot is free again. */
 PostFails=1;{TSHRequest q={.op=TSH_OP_RUN,.cmd=TSH_CMD_UPTIME,.session=Session,.sequence=Seq++};CHECK(send_req(q)&&Last.result==TSH_R_BUSY&&!((TSHState *)Slot)->busy);}
 /* The gate at RUN: a refusal, the session kept until the tick. */
 Open=0;CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_LOCKED);Open=1;CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_OK);
 /* The tick: once a second; the lease 600 s after the last request; a gate failure (a disconnect) ends the session. */
 {unsigned w=Walks;shell_native_tick(Slot);shell_native_tick(Slot);CHECK(Walks<=w+1);
  TSHState *s=Slot;uint32_t last=s->last_ms;Ms=last+TSH_LEASE_MS-1;shell_native_tick(Slot);CHECK(s->session);
  Ms=last+TSH_LEASE_MS;shell_native_tick(Slot);CHECK(s->session);   /* checked once a second only */
  Ms=last+TSH_LEASE_MS-1+1000;shell_native_tick(Slot);CHECK(!s->session);
  CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_SESSION);
  CHECK(open_()==TSH_R_OK);Session=Last.session;Ms+=1000;Connected=0;shell_native_tick(Slot);CHECK(!s->session);Connected=1;CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_SESSION);
  CHECK(open_()==TSH_R_OK);Session=Last.session;Ms+=1000;DumpOpen=1;shell_native_tick(Slot);CHECK(!s->session);DumpOpen=0;
  /* The install check: never asked by the tick (a busy install does not end a session there); a RUN asks it once and is refused. */
  CHECK(open_()==TSH_R_OK);Session=Last.session;{unsigned a=InstallAsks;Install=1;Ms+=1000;shell_native_tick(Slot);CHECK(s->session&&InstallAsks==a);
  CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_INSTALL&&InstallAsks==a+1&&s->session);Install=0;CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_OK&&InstallAsks==a+2);}}
 /* CLOSE ends it; PATH and CLOSE need no gate; CLOSE answers OK. */
 CHECK(open_()==TSH_R_OK);Session=Last.session;Open=0;path("/tmp");{TSHRequest q={.op=TSH_OP_CLOSE,.session=Session,.sequence=Seq++};CHECK(send_req(q)&&Last.result==TSH_R_OK&&Last.flags==TSH_F_LAST);}Open=1;
 CHECK(run_(TSH_CMD_UPTIME,0)==TSH_R_SESSION);
 /* A random 0 is never a session id. */
 Random=0;CHECK(open_()==TSH_R_OK&&Last.session==1);Random=0x5eed0001u;
 /* The state is made once: a failed allocation is an IO refusal and makes nothing. */
 {void *keep=Slot;Slot=NULL;AllocFails=1;CHECK(open_()==TSH_R_IO&&!Slot);free(keep);CHECK(open_()==TSH_R_OK&&Slot);}
 CHECK(!OpenNow&&!DirsOpen&&Notes==Sends);   /* every descriptor and folder given back; one [TSH] line per reply */
 printf("shell-native: PASS (routing, gate and its order, session, sequence, busy and a lost job, the tick, 11 commands, paging, caps, %u path refusals, %u reads opened read-only)\n",(unsigned)(sizeof refused/sizeof *refused),Opens);
 free(Slot);return 0;
}
