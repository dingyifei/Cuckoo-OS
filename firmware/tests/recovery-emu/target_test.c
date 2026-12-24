/* Host test of the target adapters (src/recovery-v1/target_io.c, target_launch.c, task_walk.c). Every stock call is a
 * stub here: the VFS calls run on the host file system under a scratch root and keep NuttX's flag values, stat layout
 * and -1 + errno convention; the thread, vote, NOR and walker calls record what they were given. This shows the
 * adapters' own logic, not stock's behaviour. Usage: target_test <empty scratch directory> */
#include "../../src/recovery-v1/target.h"
#include <CommonCrypto/CommonDigest.h>
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static char root[900];
static const char *host(const char *path,char out[1024]){snprintf(out,1024,"%s%s",root,path);return out;}
static int inject_eintr_write,inject_eintr_read,inject_short_write,inject_close_fail,inject_fsync_fail,unmounted_ota;

/* ---- stock VFS stubs: NuttX flags 1/2/3 access, 4 create, 8 exclusive, 0x20 truncate ---- */
int *tap_fs_errno(void){return &errno;}
int re_open(const char *path,int flags,...){
    char p[1024];int f=(flags&3)==1?O_RDONLY:(flags&3)==2?O_WRONLY:(flags&3)==3?O_RDWR:-1;
    if(f<0||flags&~0x2f){errno=EINVAL;return -1;}
    if(flags&4)f|=O_CREAT;
    if(flags&8)f|=O_EXCL;
    if(flags&0x20)f|=O_TRUNC;
    unsigned mode=0;
    if(flags&4){va_list a;va_start(a,flags);mode=va_arg(a,unsigned);va_end(a);}
    return open(host(path,p),f,mode);
}
int re_close(int fd){
    int rc=close(fd);
    if(inject_close_fail){inject_close_fail=0;errno=EIO;return -1;}
    return rc;
}
int re_read(int fd,void *b,unsigned n){
    if(inject_eintr_read){inject_eintr_read--;errno=EINTR;return -1;}
    return (int)read(fd,b,n);
}
int re_write(int fd,const void *b,unsigned n){
    if(inject_eintr_write){inject_eintr_write--;errno=EINTR;return -1;}
    if(inject_short_write&&n>3){inject_short_write--;n=3;}
    return (int)write(fd,b,n);
}
long long re_seek(int fd,long long off,int whence){return lseek(fd,off,whence);}
static int gone_ota;   /* 1: a bare mount directory, 2: no directory at all; every path below it is ENOENT */
int re_lstat(const char *path,void *out){
    char p[1024];struct stat st;
    if(gone_ota&&!strncmp(path,"/mnt/nand_ota",13)){
        if(path[13]||gone_ota==2){errno=ENOENT;return -1;}
        memset(out,0,40*4);((uint32_t *)out)[2]=0x4124;return 0;
    }
    if(lstat(host(path,p),&st))return -1;
    uint32_t *w=out;memset(w,0x5a,40*4);   /* stock's own words beyond the ones read are not ours to trust */
    w[2]=(uint32_t)st.st_mode;w[8]=(uint32_t)st.st_size;w[9]=(uint32_t)((uint64_t)st.st_size>>32);
    return 0;
}
int re_unlink(const char *path){char p[1024];return unlink(host(path,p));}
int stock_rename(const char *a,const char *b){char p[1024],q[1024];return rename(host(a,p),host(b,q));}
/* Only a descriptor open for writing has anything to flush. */
int tap_fs_fsync(int fd){
    assert((fcntl(fd,F_GETFL)&O_ACCMODE)!=O_RDONLY);
    if(inject_fsync_fail){inject_fsync_fail=0;errno=EIO;return -1;}
    return fsync(fd);
}
int tap_fs_mkdir(const char *path,unsigned mode){char p[1024];return mkdir(host(path,p),(mode_t)mode);}
static unsigned statfs_calls,statfs_avail=26,statfs_high;
int tap_fs_statfs(const char *path,void *out){
    uint32_t *w=out;statfs_calls++;
    if(!strcmp(path,"/mnt/nand_data")||(!strcmp(path,"/mnt/nand_ota")&&!unmounted_ota)){memset(w,0,64);w[0]=RS_LITTLEFS;w[2]=131072;w[4]=144;w[6]=26;w[8]=statfs_avail;w[9]=statfs_high;return 0;}
    if(!strcmp(path,"/mnt/nand_ota")){w[0]=0x9fa0;return 0;}   /* a bare mount directory */
    errno=ENOENT;return -1;
}
void *stream_memalign(size_t align,size_t n){
    static int refuse;void *p=NULL;
    if(refuse++==1)return NULL;   /* the second call refuses */
    if(posix_memalign(&p,align,n))return NULL;
    memset(p,0xa5,n);return p;
}

/* ---- NOR, clock, sleep, vote ---- */
static uint8_t nor[BRT_AP_WINDOW];
static uint32_t nor_last;static int nor_fail;
int stock_nor_read(uint32_t address,void *out,size_t n){
    nor_last=address;
    if(nor_fail)return -1;
    assert(address>=BRT_AP_NOR&&address-BRT_AP_NOR+n<=sizeof nor);
    memcpy(out,nor+(address-BRT_AP_NOR),n);return 0;
}
static uint32_t now_ms=1234;static unsigned slept_us;
uint32_t stream_tick(void){return now_ms;}
int re_sleep(unsigned us){slept_us=us;return 0;}
int td_gettid(void){return 42;}
static char logged[300],lines3[1000];   /* the last line; and every line since lines3 was emptied */
void native_log(unsigned level,unsigned a,unsigned b,unsigned c,const char *f,...){
    assert(level==1&&!a&&!b&&!c);
    va_list v;va_start(v,f);vsnprintf(logged,sizeof logged,f,v);va_end(v);
    size_t at=strlen(lines3);snprintf(lines3+at,sizeof lines3-at,"%s\n",logged);
}
static int vote_rc,release_rc,votes;static unsigned vote_args[3];
int re_vote(unsigned id,unsigned level,int ms){votes++;vote_args[0]=id;vote_args[1]=level;vote_args[2]=(unsigned)ms;return vote_rc;}
int re_release(unsigned id){vote_args[0]=id;return release_rc;}

/* ---- pthread attribute calls: a log of the calls and their arguments ---- */
static char trace[400];static int fail_at;   /* fail_at: 1 init .. 7 destroy */
static void *created_entry,*created_arg;
static int step(int n,const char *what){
    size_t at=strlen(trace);snprintf(trace+at,sizeof trace-at,"%s%s",at?" ":"",what);
    return fail_at==n?-22:0;
}
int re_attr_init(void *a){memset(a,0,12);return step(1,"init");}
int re_attr_stack(void *a,unsigned n){(void)a;char b[32];snprintf(b,sizeof b,"stack=%u",n);return step(2,b);}
int re_attr_detach(void *a,int v){(void)a;char b[32];snprintf(b,sizeof b,"detach=%d",v);return step(3,b);}
int re_attr_sched(void *a,int v){(void)a;char b[32];snprintf(b,sizeof b,"explicit=%d",v);return step(4,b);}
int re_attr_priority(void *a,const int *p){(void)a;char b[32];snprintf(b,sizeof b,"priority=%d",*p);return step(5,b);}
int re_create(int *tid,const void *a,void *(*entry)(void *),void *arg){
    (void)a;int rc=step(6,"create");
    if(!rc){*tid=7;created_entry=(void *)entry;created_arg=arg;}
    return rc;
}
int re_attr_destroy(void *a){(void)a;return step(7,"destroy");}

/* ---- task walker: slot array, entry word at +0x3c, a mask flag for the handler's duration ---- */
static uint8_t *slots[6];static int masked,handler_calls;
void re_task_walk(void (*handler)(void *,void *),void *arg){
    masked=1;
    for(unsigned i=0;i<6;i++)if(slots[i]){handler_calls++;handler(slots[i],arg);}
    masked=0;
}
static int visits;
static void *other_entry(void *arg){return arg;}
static void visit(RWEntry e,void *out){assert(!masked);assert(e==rw_worker_entry);visits++;*(bool *)out=true;}

static void put_file(const char *path,const char *text){
    char p[1024];FILE *f=fopen(host(path,p),"wb");assert(f);fputs(text,f);assert(!fclose(f));
}
static void hex(const uint8_t *d,unsigned n,char *out){for(unsigned i=0;i<n;i++)snprintf(out+2*i,3,"%02x",d[i]);}

static void test_hash(BRTarget *t){
    static const char *const in[]={"","abc","abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"};
    static const char *const want[]={"e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"};
    uint8_t d[32],m[16];char s[65];
    for(unsigned i=0;i<3;i++){
        assert(brt_hash_init(t,false)&&brt_hash_update(t,in[i],(unsigned)strlen(in[i]))&&brt_hash_final(t,d,NULL));
        hex(d,32,s);assert(!strcmp(s,want[i]));
    }
    /* one million 'a' in uneven pieces */
    static uint8_t a[1000];memset(a,'a',sizeof a);
    BRSha256 h;brt_sha256_start(&h);
    unsigned left=1000000,cuts[]={1,63,64,65,127,1000,0};
    for(unsigned k=0;left;k++){unsigned n=cuts[k%7];if(n>left)n=left;brt_sha256_add(&h,a,n);left-=n;}
    brt_sha256_end(&h,d);hex(d,32,s);
    assert(!strcmp(s,"cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"));
    /* against the host's SHA-256 for every length 0..300 in random pieces */
    uint8_t buf[300],ref[32];
    for(unsigned n=0;n<=300;n++){
        for(unsigned i=0;i<n;i++)buf[i]=(uint8_t)(i*131+n);
        brt_sha256_start(&h);
        for(unsigned at=0;at<n;){unsigned c=1+(unsigned)rand()%70;if(c>n-at)c=n-at;brt_sha256_add(&h,buf+at,c);at+=c;}
        brt_sha256_end(&h,d);CC_SHA256(buf,n,ref);assert(!memcmp(d,ref,32));
    }
    /* MD5 alongside, RFC 1321 vector */
    assert(brt_hash_init(t,true)&&brt_hash_update(t,"a",1)&&brt_hash_update(t,"bc",2)&&brt_hash_final(t,d,m));
    hex(m,16,s);assert(!strcmp(s,"900150983cd24fb0d6963f7d28e17f72"));
    hex(d,32,s);assert(!strcmp(s,want[1]));
    /* misuse */
    assert(!brt_hash_update(t,"x",1));                       /* not started */
    assert(brt_hash_init(t,false)&&!brt_hash_final(t,d,m));  /* MD5 asked for but not computed */
    assert(!brt_hash_update(t,"x",1));                       /* final ended it */
    assert(!brt_hash_init(NULL,false)&&!brt_hash_update(t,NULL,1));
    printf("PASS hash: SHA-256 FIPS vectors, one million a in uneven pieces, 0..300 bytes against the host, MD5 alongside, misuse\n");
}

static void test_vfs(BRTarget *t){
    const RSVfs *v=brt_vfs();RSVolume m={0};
    assert(!v->mount(t,RS_DATA,&m)&&m.type==RS_LITTLEFS&&m.block==131072&&m.free==26);
    unmounted_ota=1;assert(!v->mount(t,RS_OTA,&m)&&m.type==0x9fa0);unmounted_ota=0;   /* store refuses the type */
    assert(v->mount(t,7,&m)==-5);
    /* counts that make no sense (more used than there is: the high word is -1) mean no room */
    statfs_avail=~0u;statfs_high=~0u;assert(!v->mount(t,RS_OTA,&m)&&!m.free);statfs_high=0;assert(!v->mount(t,RS_OTA,&m)&&!m.free);statfs_avail=26;
    /* "No such file" is absent only on a mounted volume, at no cost of a statfs there; on a missing one it is an error. */
    put_file("/mnt/nand_ota/there","x");
    unsigned walks=statfs_calls;
    assert(v->size(t,"/mnt/nand_ota/none")==BR_ABSENT&&statfs_calls==walks);
    for(gone_ota=1;gone_ota<=2;gone_ota++){
        unmounted_ota=1;assert(v->size(t,"/mnt/nand_ota/none")==-5&&v->size(t,"/mnt/nand_ota/there")==-5);
        assert(v->size(t,"/mnt/nand_data/none")==BR_ABSENT);
    }
    gone_ota=1;unmounted_ota=0;                              /* a root of unknown shape: statfs decides */
    assert(v->size(t,"/mnt/nand_ota/none")==BR_ABSENT);
    gone_ota=0;assert(v->size(t,"/elsewhere/none")==-5&&!v->unlink(t,"/mnt/nand_ota/there"));
    const char *f="/mnt/nand_data/x.bin";
    assert(v->size(t,f)==BR_ABSENT&&v->read_at(t,f,0,(uint8_t[4]){0},4)==BR_ABSENT);
    assert(v->size(t,"/mnt/nand_data")==-5);                 /* a directory is an error, never absent */
    int fd=v->create(t,f,2|4|8,0644);assert(fd>=0);
    assert(v->create(t,f,2|4|8,0644)==-EEXIST);
    inject_eintr_write=2;inject_short_write=2;
    assert(v->write(t,fd,"0123456789",10)==10);
    assert(!v->sync(t,fd)&&!v->close(t,fd));
    assert(v->size(t,f)==10);
    uint8_t b[16]={0};
    inject_eintr_read=1;
    assert(v->read_at(t,f,3,b,5)==5&&!memcmp(b,"34567",5));
    assert(v->read_at(t,f,8,b,5)==2);                        /* short at end of file: the store calls it an error */
    inject_close_fail=1;assert(v->read_at(t,f,0,b,4)==-EIO); /* a failed close fails the read */
    /* the streaming pair: one descriptor, a seek only when asked for, the same end-of-file and EINTR rules */
    int rd=v->open(t,f);assert(rd>=0&&v->open(t,"/mnt/nand_data/none")==BR_ABSENT);
    inject_eintr_read=1;assert(v->read(t,rd,0,b,4,false)==4&&!memcmp(b,"0123",4));
    assert(v->read(t,rd,4,b,4,false)==4&&!memcmp(b,"4567",4)&&v->read(t,rd,1,b,2,true)==2&&!memcmp(b,"12",2));
    assert(v->read(t,rd,8,b,5,true)==2&&!v->close(t,rd));
    fd=v->create(t,"/mnt/nand_data/y.bin",2|4|8,0644);assert(fd>=0);
    inject_fsync_fail=1;assert(v->sync(t,fd)==-EIO);
    inject_close_fail=1;assert(v->close(t,fd)==-EIO);
    assert(!v->sync_existing(t,f)&&v->sync_existing(t,"/mnt/nand_data/none")==BR_ABSENT);
    inject_fsync_fail=1;assert(v->sync_existing(t,f)==-EIO);
    assert(!v->rename(t,f,"/mnt/nand_data/z.bin")&&v->size(t,f)==BR_ABSENT&&v->size(t,"/mnt/nand_data/z.bin")==10);
    assert(!v->unlink(t,"/mnt/nand_data/z.bin")&&v->unlink(t,"/mnt/nand_data/z.bin")==BR_ABSENT);
    assert(!v->prepare_retained_dir(t)&&!v->prepare_retained_dir(t));   /* make, then accept the directory */
    char p[1024];assert(!rmdir(host(RS_RETAINED_DIR,p)));
    put_file(RS_RETAINED_DIR,"not a directory");
    assert(v->prepare_retained_dir(t)==-5);
    assert(!unlink(host(RS_RETAINED_DIR,p)));
    printf("PASS vfs: mount type, absent vs error, a missing volume never absent, exclusive create, EINTR and short writes, read at offset, checked close and fsync, rename, unlink, private directory\n");
}

static void test_store(BRTarget *t){
    static const char *const stage[]={"nuttx_audio.bin","nuttx_ap.bin","nuttx_bth.bin","nuttx_apc1.bin","nuttx_ota.bin",
                                      "smf.json","pil_algo_vad_demo.dll"};
    char p[1024],name[200];
    /* boot 1: fresh confirm provisions attempt 1, then retention moves the seven staged files */
    rs_init(&t->store,brt_vfs(),t);
    assert(rs_mounted(&t->store)&&rs_reserve(&t->store,true));
    uint8_t c[2]={0};
    assert(brt_vfs()->read_at(t,rs_path(BR_ATTEMPTS),0,c,2)==2&&c[0]==1&&c[1]==254);
    assert(brt_vfs()->size(t,rs_path(BR_ATTEMPTS_TMP))==BR_ABSENT);
    for(unsigned i=0;i<7;i++){snprintf(name,sizeof name,"/mnt/nand_data/ota/%s",stage[i]);put_file(name,stage[i]);}
    assert(rs_retain(&t->store)&&!t->store.first_error);
    for(unsigned i=0;i<7;i++){
        snprintf(name,sizeof name,"/mnt/nand_data/ota/%s",stage[i]);
        assert(brt_vfs()->size(t,name)==BR_ABSENT);
        assert(brt_vfs()->size(t,rs_path(i))==(int)strlen(stage[i]));
    }
    /* boot 2: an ordinary idle boot counts attempt 2 on the same counter */
    rs_init(&t->store,brt_vfs(),t);
    assert(rs_reserve(&t->store,false));
    assert(brt_vfs()->read_at(t,rs_path(BR_ATTEMPTS),0,c,2)==2&&c[0]==2&&c[1]==253);
    /* boot 3: the OTA volume reads as a bare directory: no mount, no grant, the store stops */
    rs_init(&t->store,brt_vfs(),t);
    unmounted_ota=1;assert(!rs_mounted(&t->store));unmounted_ota=0;
    assert(!rs_reserve(&t->store,false)||t->store.first_error);
    /* boot 4: retire releases the private copies after a verified publication */
    rs_init(&t->store,brt_vfs(),t);
    assert(rs_retire(&t->store));
    for(unsigned i=0;i<7;i++)assert(brt_vfs()->size(t,rs_path(i))==BR_ABSENT);
    assert(!access(host(RS_RETAINED_DIR,p),F_OK));   /* the empty directory stays for reuse */
    printf("PASS store on the adapters: fresh reservation, seven-file retention, second boot count, bare mount refused, retire\n");
}

static void test_platform(BRTarget *t){
    assert(brt_ms(t)==1234);
    brt_sleep_ms(t,5);assert(slept_us==5000);
    votes=0;assert(!brt_vote(t,RW_WAKE_ID,RW_WAKE_LEVEL,0)&&!votes);          /* stock refuses ms 0; never sent */
    assert(brt_vote(t,RW_WAKE_ID,RW_WAKE_LEVEL,RW_WAKE_MS)&&votes==1);
    assert(vote_args[0]==RW_WAKE_ID&&vote_args[1]==RW_WAKE_LEVEL&&vote_args[2]==RW_WAKE_MS);
    vote_rc=-3;assert(!brt_vote(t,RW_WAKE_ID,RW_WAKE_LEVEL,RW_WAKE_MS));vote_rc=0;
    assert(brt_release(t,RW_WAKE_ID)&&vote_args[0]==RW_WAKE_ID);
    release_rc=-1;assert(!brt_release(t,RW_WAKE_ID));release_rc=0;
    /* live AP: one short NOR copy at a time, inside the module window */
    for(unsigned i=0;i<sizeof nor;i+=4093)nor[i]=(uint8_t)(i>>3);
    uint8_t b[BRT_NOR_CHUNK];
    assert(brt_live_read(t,0,b,1024)&&nor_last==BRT_AP_NOR);
    assert(brt_live_read(t,4093*7,b,4)&&b[0]==nor[4093*7]&&nor_last==BRT_AP_NOR+4093*7);
    assert(brt_live_read(t,BRT_AP_WINDOW-1024,b,1024)&&!brt_live_read(t,BRT_AP_WINDOW-1023,b,1024));
    assert(!brt_live_read(t,0,b,BRT_NOR_CHUNK+1)&&!brt_live_read(t,0,b,0)&&!brt_live_read(t,0,NULL,4));
    assert(!brt_live_read(t,0xfffffc00u,b,1024));
    nor_fail=1;assert(!brt_live_read(t,0,b,16));nor_fail=0;
    printf("PASS platform: clock, sleep, timed vote and release results, live AP reads inside the window only\n");
}

static void test_spawn(BRTarget *t){
    RWTask *w=&t->task;
    trace[0]=0;fail_at=0;
    assert(brt_spawn(t,RW_STACK,RW_PRIORITY,rw_worker_entry,w));
    assert(!strcmp(trace,"init stack=32768 detach=1 explicit=1 priority=80 create destroy"));
    assert(created_entry==(void *)rw_worker_entry&&created_arg==w&&t->tid==7&&!t->thread.cleanup_error&&!t->thread.name_error);
    assert(!strcmp(logged,"[BRF] launch ms=1234 tid=42 rc=0"));
    /* only the dedicated entry with its own block: nothing is called otherwise */
    trace[0]=0;
    assert(!brt_spawn(t,RW_STACK,RW_PRIORITY,other_entry,w)&&!trace[0]);
    assert(!brt_spawn(t,RW_STACK,RW_PRIORITY,rw_worker_entry,&t->store)&&!trace[0]);
    assert(!brt_spawn(NULL,RW_STACK,RW_PRIORITY,rw_worker_entry,w)&&!trace[0]);
    /* a failed step: no thread; destroy still runs after a successful init */
    for(int at=1;at<=6;at++){
        trace[0]=0;fail_at=at;created_entry=NULL;
        assert(!brt_spawn(t,RW_STACK,RW_PRIORITY,rw_worker_entry,w)&&!created_entry);
        if(at==6)assert(!strcmp(logged,"[BRF] launch ms=1234 tid=42 rc=-22"));
        assert(at==1?!strcmp(trace,"init"):strstr(trace,"destroy")!=NULL);
    }
    /* destroy failing after a successful create is not a failed creation */
    trace[0]=0;fail_at=7;
    assert(brt_spawn(t,RW_STACK,RW_PRIORITY,rw_worker_entry,w)&&t->thread.cleanup_error==-22);
    trace[0]=0;fail_at=0;
    assert(!brt_spawn(t,RW_STACK,256,rw_worker_entry,w)&&strstr(trace,"destroy")&&!strstr(trace,"priority"));
    printf("PASS spawn: stock attribute order, stack 32768, detached, explicit, priority 80 by pointer, dedicated entry only, failures\n");
}

static void test_walk(void){
    static uint8_t a[0x108],b[0x108],c[0x108];
    uintptr_t worker=(uintptr_t)rw_worker_entry,other=(uintptr_t)other_entry;
    memcpy(a+0x3c,&other,sizeof other);
    memcpy(b+0x3c,&worker,sizeof worker);
    /* a record in its slot before its entry is written reads as zero there */
    memset(c,0,sizeof c);
    memcpy(c+0x38,&worker,sizeof worker);   /* the startup thunk's word, one before: never matched */
    memset(slots,0,sizeof slots);
    slots[1]=a;slots[4]=c;
    bool found=false;visits=handler_calls=0;
    brt_walk(NULL,visit,&found);
    assert(!found&&!visits&&handler_calls==2&&!brt_worker_present()&&!masked);
    slots[5]=b;found=false;visits=handler_calls=0;
    brt_walk(NULL,visit,&found);
    assert(found&&visits==1&&handler_calls==3&&brt_worker_present());
    slots[0]=b;found=false;visits=0;   /* two records with the entry: still one visit */
    brt_walk(NULL,visit,&found);
    assert(found&&visits==1);
    slots[0]=slots[5]=NULL;assert(!brt_worker_present());
    printf("PASS walk: the entry word at +0x3c only, empty and unfilled slots, one visit after the walk, unmasked\n");
}

/* the worker's two lines, and the stack figure over a stand-in stack */
static void test_lines(BRTarget *t){
    static uint32_t stack[BRT_STACK_SCAN/4+8];
    enum { WORDS=BRT_STACK_SCAN/4 };
    for(unsigned i=0;i<WORDS+8;i++)stack[i]=i<4?0:BRT_STACK_FILL;   /* below the scan: not ours to read */
    uintptr_t mark=(uintptr_t)(stack+4+WORDS);
    assert(brt_stack_peak(mark)==BRT_STACK_ABOVE);
    stack[4+WORDS-100]=1;assert(brt_stack_peak(mark)==400+BRT_STACK_ABOVE);
    stack[4+WORDS-50]=1;assert(brt_stack_peak(mark)==400+BRT_STACK_ABOVE);   /* the deepest one counts */
    assert(brt_stack_peak(mark+3)==400+BRT_STACK_ABOVE);
    brt_started(t);
    assert(t->stack_mark&&!strcmp(logged,"[BRF] worker ms=1234 tid=42 phase=start"));
    t->stack_mark=mark;
    lines3[0]=0;brt_ended(t,&(RWEnd){RW_CURRENT,5678,7,RW_VERIFIED,0,11,60123,22,33,44,45678,8765,9,4321});
    assert(!strcmp(lines3,"[BRF] worker ms=1234 tid=42 phase=end part=1 result=2 run_ms=5678 stack_peak=656 copied=7 why=2\n"
                          "[BRF] worker ms=1234 tid=42 phase=end part=2 err=0 nor_ms=11 moved_kb=60123 enter_ms=22 copied_ms=33\n"
                          "[BRF] worker ms=1234 tid=42 phase=end part=3 published_ms=44 read_kb=45678 statfs=9 statfs_ms=8765 sleep_ms=4321\n"));
    brt_entering(t,&(RWEnter){false,true,true,90000,15000,45000,26,1200});
    assert(!strcmp(logged,"[BRF] enter ms=1234 tid=42 ok=0 room=1 old=1 at_ms=90000 moved_kb=15000 rest_kb=45000 free=26 nor_ms=1200"));
    stack[4]=0;assert(brt_stack_peak(mark)==BRT_STACK_SCAN+BRT_STACK_ABOVE);   /* no fill: over the limit */
    assert(brt_stack_peak(0)>0x6000);
    printf("PASS lines: launch, worker start and end as lane D's judge reads them, stack figure from the fill, no fill fails the limit\n");
}

int main(int argc,char **argv){
    assert(argc==2&&strlen(argv[1])<sizeof root-40);
    snprintf(root,sizeof root,"%s",argv[1]);
    char p[1024];
    assert(!mkdir(host("/mnt",p),0700)&&!mkdir(host("/mnt/nand_data",p),0700)&&!mkdir(host("/mnt/nand_ota",p),0700)&&
           !mkdir(host("/mnt/nand_data/ota",p),0700));
    BRTarget *t=brt_alloc();
    assert(t&&!t->with_md5&&!t->hashing&&!t->service&&!t->store.ops&&!t->task.phase);   /* zeroed over 0xa5 */
    assert(!brt_alloc());                                                               /* the heap refuses */
    test_hash(t);
    test_vfs(t);
    test_store(t);
    test_platform(t);
    test_spawn(t);
    test_walk();
    test_lines(t);
    free(t);
    return 0;
}
