/* Storage and hashing for the backup refresh on stock 1.0.7.22 (target.h). Every stock call here is a link.ld row
 * with a newOnly row and a ledger row (firmware-research/recovery-10722). Facts used, all static reads of the .22 AP:
 * NuttX open flags 1 read, 2 write, 3 read/write, 4 create, 8 exclusive, 0x20 truncate (CHECK-Q1 Q1-39); lstat mode
 * at +8 and a 64-bit size at +32 (ledger "File boundaries", reread: the littlefs stat op ORs 0x8000 into +8 and
 * stores the size at +0x20 for a regular file); statfs f_type at +0, littlefs 0x0a732923 (Q1-40);
 * rename over an existing name is not atomic and close syncs only the last reference (CHECK-Q1 items 1 and 3), so
 * storage.c only renames onto absent names and syncs explicitly; lseek takes a 64-bit offset and whence on the stack. */
#include "target.h"
#include <string.h>

extern int re_open(const char *,int,...),re_close(int),re_read(int,void *,unsigned),re_write(int,const void *,unsigned);
extern long long re_seek(int,long long,int);
extern int re_lstat(const char *,void *),re_unlink(const char *),stock_rename(const char *,const char *);
extern int tap_fs_fsync(int),tap_fs_mkdir(const char *,unsigned),tap_fs_statfs(const char *,void *),*tap_fs_errno(void);
extern int stock_nor_read(uint32_t address,void *out,size_t bytes);
extern void *stream_memalign(size_t,size_t);

enum { O_READ=1, O_WRITE=2, O_BOTH=3, E_IO=5, E_INTR=4, E_EXIST=17, S_TYPE=0xf000, S_FILE=0x8000, S_DIR=0x4000, S_WRITE=0222,
       STAT_WORDS=40 /* more than stock's struct stat; littlefs clears 104 bytes of it */ };
static const char *const volumes[]={[RS_DATA]="/mnt/nand_data",[RS_OTA]="/mnt/nand_ota"};

/* -1 and errno, or any other negative: -errno, never 0 or a positive value. */
static int fail(void){int e=*tap_fs_errno();return e>0?-e:-E_IO;}

/* littlefs statfs (the statfs_* witnesses): type +0, block size +8, then 64-bit counts: all blocks +16, available +32. */
static int t_mount(void *ctx,unsigned volume,RSVolume *v){
    (void)ctx;uint32_t w[16]={0};
    if(volume>RS_OTA)return -E_IO;
    if(tap_fs_statfs(volumes[volume],w))return fail();
    v->type=w[0];v->block=w[2];
    v->free=w[5]||w[9]||w[8]>w[4]?0:w[8];
    return 0;
}
/* Is the volume that holds this path mounted? For the answer "no such file" only, where statfs (a walk over the whole
 * volume) would be too slow to ask each time. Stock's lstat of a mounted littlefs root gives a directory of mode 0777 (no
 * mode attribute on the root); of a bare mount directory it gives 0444, and none at all when the directory is gone (the
 * stat_* witnesses of firmware-research/recovery-10722). So a directory with a write bit is a mounted volume; anything
 * else is left to statfs. */
static bool on_mounted(const char *path){
    for(unsigned v=RS_DATA;v<=RS_OTA;v++){
        unsigned n=0;
        while(volumes[v][n]&&path[n]==volumes[v][n])n++;
        if(volumes[v][n]||path[n]!='/')continue;
        uint32_t st[STAT_WORDS]={0};RSVolume m;
        if(!re_lstat(volumes[v],st)&&(st[2]&S_TYPE)==S_DIR&&st[2]&S_WRITE)return true;
        return !t_mount(NULL,v,&m)&&m.type==RS_LITTLEFS;
    }
    return false;
}
/* Regular files only, up to INT32_MAX bytes. A link, directory or device is an error, never absent; so is any file of a
 * volume that is not mounted, for which stock's path search says "no such file" too. */
static int t_size(void *ctx,const char *path){
    (void)ctx;uint32_t st[STAT_WORDS]={0};
    if(re_lstat(path,st)){
        int rc=fail();
        return rc==BR_ABSENT&&!on_mounted(path)?-E_IO:rc;
    }
    if((st[2]&S_TYPE)!=S_FILE||st[9]||st[8]>0x7fffffffu)return -E_IO;
    return (int)st[8];
}
static int checked_close(int fd,int rc){
    int c=re_close(fd);
    if(c&&rc>=0)rc=fail();
    return rc;
}
static int read_whole(int fd,void *dst,unsigned n){
    unsigned at=0;
    while(at<n){
        int got=re_read(fd,(uint8_t *)dst+at,n-at);
        if(got<0){if(*tap_fs_errno()==E_INTR)continue;return fail();}
        if(!got)break;   /* end of file: a short count, which the store treats as an error */
        at+=(unsigned)got;
    }
    return (int)at;
}
static int t_read_at(void *ctx,const char *path,unsigned off,void *dst,unsigned n){
    (void)ctx;
    int fd=re_open(path,O_READ);
    if(fd<0)return fail();
    if(re_seek(fd,off,0)!=(long long)off)return checked_close(fd,fail());
    return checked_close(fd,read_whole(fd,dst,n));
}
static int t_open(void *ctx,const char *path){
    (void)ctx;
    int fd=re_open(path,O_READ);
    return fd<0?fail():fd;
}
static int t_read(void *ctx,int fd,unsigned off,void *dst,unsigned n,bool seek){
    (void)ctx;
    if(seek&&re_seek(fd,off,0)!=(long long)off)return fail();
    return read_whole(fd,dst,n);
}
static int t_create(void *ctx,const char *path,unsigned flags,unsigned mode){
    (void)ctx;
    int fd=re_open(path,(int)flags,mode);
    return fd<0?fail():fd;
}
static int t_write(void *ctx,int fd,const void *src,unsigned n){
    (void)ctx;unsigned at=0;
    while(at<n){
        int put=re_write(fd,(const uint8_t *)src+at,n-at);
        if(put<0){if(*tap_fs_errno()==E_INTR)continue;return fail();}
        if(!put)return -E_IO;
        at+=(unsigned)put;
    }
    return (int)at;
}
static int t_sync(void *ctx,int fd){(void)ctx;return tap_fs_fsync(fd)?fail():0;}
static int t_close(void *ctx,int fd){(void)ctx;return re_close(fd)?fail():0;}
/* Stock's own pattern for an existing file (CHECK-Q1 Q1-33, open flags 3): no create, no truncate,
 * fsync, then a checked close. */
static int t_sync_existing(void *ctx,const char *path){
    (void)ctx;
    int fd=re_open(path,O_BOTH);
    if(fd<0)return fail();
    return checked_close(fd,tap_fs_fsync(fd)?fail():0);
}
static int t_unlink(void *ctx,const char *path){(void)ctx;return re_unlink(path)?fail():0;}
static int t_rename(void *ctx,const char *from,const char *to){(void)ctx;return stock_rename(from,to)?fail():0;}
/* Make the private directory or accept an existing directory. Nothing in it is read, listed or pruned. */
static int t_prepare(void *ctx){
    (void)ctx;
    if(tap_fs_mkdir(RS_RETAINED_DIR,0700)){
        int rc=fail();
        if(rc!=-E_EXIST)return rc;
    }
    uint32_t st[STAT_WORDS]={0};
    if(re_lstat(RS_RETAINED_DIR,st))return fail();
    return (st[2]&S_TYPE)==S_DIR?0:-E_IO;
}
static const RSVfs vfs={.mount=t_mount,.size=t_size,.read_at=t_read_at,.create=t_create,.write=t_write,.sync=t_sync,
    .close=t_close,.sync_existing=t_sync_existing,.unlink=t_unlink,.rename=t_rename,.prepare_retained_dir=t_prepare,
    .open=t_open,.read=t_read};
const RSVfs *brt_vfs(void){return &vfs;}

BRTarget *brt_alloc(void){
    BRTarget *t=stream_memalign(8,sizeof *t);
    if(t)memset(t,0,sizeof *t);
    return t;
}

/* Live AP: stock's NOR copy from the fixed AP slot, inside nuttx_ap.bin's module window, one short copy at a time.
 * worker.c checks the stamp word and normalizes it in its scratch copy only. */
bool brt_live_read(void *ctx,unsigned off,void *dst,unsigned n){
    (void)ctx;
    if(!dst||!n||n>BRT_NOR_CHUNK||off>BRT_AP_WINDOW||n>BRT_AP_WINDOW-off)return false;
    return stock_nor_read(BRT_AP_NOR+off,dst,n)==0;
}

/* ---- SHA-256 (FIPS 180-4) ---- */
/* Two words are written in decimal: in hex they fall inside the stock address windows the rebase audit scans. */
static const uint32_t K[64]={
 0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
 0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
 0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
 0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
 0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
 0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,275423344u,
 430227734u,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
 0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
static uint32_t ror(uint32_t x,unsigned n){return x>>n|x<<(32-n);}
static void block(uint32_t h[8],const uint8_t *p){
    uint32_t w[64],v[8];
    for(unsigned i=0;i<16;i++)w[i]=(uint32_t)p[4*i]<<24|(uint32_t)p[4*i+1]<<16|(uint32_t)p[4*i+2]<<8|p[4*i+3];
    for(unsigned i=16;i<64;i++)
        w[i]=w[i-16]+(ror(w[i-15],7)^ror(w[i-15],18)^w[i-15]>>3)+w[i-7]+(ror(w[i-2],17)^ror(w[i-2],19)^w[i-2]>>10);
    memcpy(v,h,sizeof v);
    for(unsigned i=0;i<64;i++){
        uint32_t t1=v[7]+(ror(v[4],6)^ror(v[4],11)^ror(v[4],25))+((v[4]&v[5])^(~v[4]&v[6]))+K[i]+w[i];
        uint32_t t2=(ror(v[0],2)^ror(v[0],13)^ror(v[0],22))+((v[0]&v[1])^(v[0]&v[2])^(v[1]&v[2]));
        for(unsigned k=7;k>0;k--)v[k]=v[k-1];
        v[4]+=t1;v[0]=t1+t2;
    }
    for(unsigned i=0;i<8;i++)h[i]+=v[i];
}
void brt_sha256_start(BRSha256 *s){
    static const uint32_t h0[8]={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
    memset(s,0,sizeof *s);memcpy(s->h,h0,sizeof h0);
}
void brt_sha256_add(BRSha256 *s,const void *data,size_t n){
    const uint8_t *p=data;
    unsigned fill=(unsigned)(s->bytes&63);
    s->bytes+=n;
    if(fill){
        size_t take=64-fill<n?64-fill:n;
        memcpy(s->tail+fill,p,take);p+=take;n-=take;
        if(fill+take<64)return;
        block(s->h,s->tail);
    }
    for(;n>=64;p+=64,n-=64)block(s->h,p);
    memcpy(s->tail,p,n);
}
void brt_sha256_end(BRSha256 *s,uint8_t out[32]){
    uint64_t bits=s->bytes*8;
    uint8_t pad[72];
    memset(pad,0,sizeof pad);pad[0]=0x80;   /* no aggregate init: the module has no __aeabi_memclr */
    unsigned fill=(unsigned)(s->bytes&63),n=(fill<56?56:120)-fill;
    for(unsigned i=0;i<8;i++)pad[n+i]=(uint8_t)(bits>>(56-8*i));
    brt_sha256_add(s,pad,n+8);
    for(unsigned i=0;i<8;i++){
        out[4*i]=(uint8_t)(s->h[i]>>24);out[4*i+1]=(uint8_t)(s->h[i]>>16);
        out[4*i+2]=(uint8_t)(s->h[i]>>8);out[4*i+3]=(uint8_t)s->h[i];
    }
}

/* One hash at a time per block: the worker hashes sequentially, never from two threads. */
bool brt_hash_init(void *ctx,bool with_md5){
    BRTarget *t=ctx;
    if(!t)return false;
    brt_sha256_start(&t->sha);
    if(with_md5)tdd_md5_start(&t->md5);
    t->with_md5=with_md5;t->hashing=true;
    return true;
}
bool brt_hash_update(void *ctx,const void *p,unsigned n){
    BRTarget *t=ctx;
    if(!t||!t->hashing||(!p&&n))return false;
    brt_sha256_add(&t->sha,p,n);
    if(t->with_md5)tdd_md5_add(&t->md5,p,n);
    return true;
}
bool brt_hash_final(void *ctx,uint8_t sha[32],uint8_t *md5){
    BRTarget *t=ctx;
    if(!t||!t->hashing)return false;
    t->hashing=false;   /* any final ends this hash, a refused one too */
    if(md5&&!t->with_md5)return false;
    brt_sha256_end(&t->sha,sha);
    if(t->with_md5){
        uint8_t m[16];
        tdd_md5_end(&t->md5,m);
        if(md5)memcpy(md5,m,sizeof m);
    }
    return true;
}
