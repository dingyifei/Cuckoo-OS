/* Host-only fixtures. Storage operations have errno-style negative results.
 * Tests exercise the draft through the same callback boundary as the target. */
#include "storage.h"
#include <assert.h>
#include <stdio.h>
#include <setjmp.h>
#include <string.h>

enum { CAPACITY=16000 };
typedef struct { int n; unsigned char data[CAPACITY]; } File;
static File files[RS_FILES];
static RSStore disk;
static void (*at_unlink)(void);
static void (*at_write)(void);
static struct {
    int fail_retire,fail_stage,fail_sync,fail_close,fail_write,fail_read_close,fail_unlink,fail_rename,short_write,corrupt;
    unsigned fs_type[2],last_read,changes,syncs,closes,moves,opens,flags;
    uint32_t free;
    unsigned released;   /* retained files removed at the cap */
    unsigned lose_size;  /* file id + 1 whose size reads -EIO */
    unsigned data_cap;   /* bytes the data volume holds (0: no limit); a write past it fails with ENOSPC */
    bool whole,tear_record,change_clear,lose_ota;
    bool fail_tmp_read,fail_counter_read,substitute_counter;
    unsigned existing,existing_then;   /* members synced without a write (a bit each): so far, and when the manifest was published */
    unsigned keep_unlink;   /* file id + 1 whose unlink reports success and leaves the file */
    bool tear_manifest;     /* the next manifest temporary goes bad on its way to the flash */
} x;
static int id(const char *path){
    for(int i=0;i<RS_FILES;i++){
        const char *p=rs_path(i);
        if(p&&!strcmp(p,path))return i;
    }
    assert(!"unknown storage path");return -1;
}
static int mount_info(void *ctx,unsigned volume,RSVolume *v){
    (void)ctx;assert(volume<2);
    if(at_unlink&&x.whole&&volume==RS_OTA&&x.last_read==BR_RECORD+1&&files[BR_RECORD+1].n>0&&
       files[BR_PUBLISHED].n<0)at_unlink();
    v->type=x.fs_type[volume];v->block=4096;v->free=x.free;return 0;
}
/* The volume that goes away before file call number lose_at (counted from 1) answers nothing from then on, not "absent". */
static unsigned calls,lose_at,lose_volume;
static bool lost(const char *p){
    if(++calls==lose_at)x.fs_type[lose_volume]=0;
    return x.fs_type[!strncmp(p,"/mnt/nand_ota/",14)?RS_OTA:RS_DATA]!=RS_LITTLEFS;
}
static int size_of(void *ctx,const char *p){
    if(lost(p))return -5;
    if(x.lose_size&&id(p)==(int)x.lose_size-1)return -5;   /* this file's size can't be read */
    (void)ctx;int n=files[id(p)].n;return n<0?-2:n;
}
static int read_at(void *ctx,const char *p,unsigned off,void *dst,unsigned n){
    if(lost(p))return -2;   /* stock's open on a missing volume: ENOENT, which is an error to the store */
    (void)ctx;x.last_read=(unsigned)id(p);File *f=files+x.last_read;
    if(f->n<0||off+n>(unsigned)f->n)return -5;
    if(x.fail_tmp_read&&x.last_read==BR_ATTEMPTS_TMP)return -5;
    if(x.fail_counter_read&&x.last_read==BR_ATTEMPTS)return -5;
    x.whole=off+n==(unsigned)f->n;
    memcpy(dst,f->data+off,n);
    if(x.lose_ota&&x.last_read==BR_PUBLISHED)x.fs_type[RS_OTA]=0;
    return (int)n;
}
/* One reader at a time, never on a file that changes, and never one opened before the file's last change. */
static struct { int file; unsigned at,born; } reader={-1,0,0};
static unsigned age,changed[RS_FILES],reads,seeks,opened;
/* A restart right before the cut_at-th file change (counted from x.changes=0). */
static jmp_buf reboot;static unsigned cut_at;
static void (*on_zero)(void);   /* once, right after the counter went back to 0 */
static void changes(int i){
    if(cut_at&&x.changes+1==cut_at)longjmp(reboot,1);
    assert(reader.file!=i);changed[i]=++age;
}
static int open_file(void *ctx,const char *p){
    if(lost(p))return -2;
    (void)ctx;int i=id(p);assert(reader.file<0);
    if(files[i].n<0)return -2;
    reader.file=i;reader.at=0;reader.born=++age;opened++;return 1000+i;
}
static int read_file(void *ctx,int fd,unsigned off,void *dst,unsigned n,bool seek){
    assert(fd==1000+reader.file&&reader.born>changed[reader.file]&&n<=BR_CHUNK&&(seek||off==reader.at));
    int got=read_at(ctx,rs_path((unsigned)reader.file),off,dst,n);
    reads++;seeks+=seek;reader.at=off+n;return got;
}
static int create(void *ctx,const char *p,unsigned flags,unsigned mode){
    if(lost(p))return -2;
    (void)ctx;int i=id(p);assert(mode==0644);assert(flags==14);
    x.opens++;x.flags=flags;
    if(files[i].n>=0)return -17;
    changes(i);files[i].n=0;x.changes++;return i;
}
static unsigned data_bytes(void){
    unsigned n=0;
    for(unsigned i=0;i<RS_FILES;i++)if(files[i].n>0&&rs_path(i)&&!strncmp(rs_path(i),"/mnt/nand_data/",15))n+=(unsigned)files[i].n;
    return n;
}
static bool data_room(unsigned i,unsigned n){
    return !x.data_cap||!rs_path(i)||strncmp(rs_path(i),"/mnt/nand_data/",15)||data_bytes()+n<=x.data_cap;
}
static int write_fd(void *ctx,int fd,const void *src,unsigned n){
    (void)ctx;assert(n<=BR_CHUNK);
    if(!data_room((unsigned)fd,n))return -28;
    if(at_write&&fd>=BR_DEST&&fd<BR_DEST+BR_MANIFEST)at_write();
    if(x.fail_write)return -x.fail_write;
    changes(fd);File *f=files+fd;if(x.short_write)n--;
    assert(f->n>=0&&(unsigned)f->n+n<=CAPACITY);
    memcpy(f->data+f->n,src,n);f->n+=(int)n;x.changes++;return (int)n;
}
static int sync_fd(void *ctx,int fd){
    (void)ctx;x.syncs++;
    if(x.tear_record&&fd==BR_RECORD_TMP){files[fd].data[0]^=1;x.tear_record=false;}
    if(x.tear_manifest&&fd==BR_TEMP){files[fd].data[5]^=1;x.tear_manifest=false;}
    if(x.change_clear&&fd==BR_ATTEMPTS_TMP&&files[fd].data[0]==0){
        files[fd].data[0]=3;files[fd].data[1]=252;
    }
    if(x.corrupt&&files[fd].n>0)files[fd].data[0]^=1;
    return -x.fail_sync;
}
static int close_fd(void *ctx,int fd){
    (void)ctx;if(fd>=1000){assert(fd==1000+reader.file);reader.file=-1;return -x.fail_read_close;}
    x.closes++;return -x.fail_close;
}
static int sync_existing(void *ctx,const char *p){
    if(lost(p))return -2;
    int i=id(p);if(i>=BR_DEST&&i<BR_DEST+BR_MANIFEST)x.existing|=1u<<(i-BR_DEST);
    return sync_fd(ctx,i);
}
static bool capped_now(void){File *c=files+BR_ATTEMPTS;return c->n!=2||c->data[0]>=3||(c->data[0]^c->data[1])!=255;}
static int remove_file(void *ctx,const char *p){
    if(lost(p))return -2;
    (void)ctx;int i=id(p);if(x.fail_unlink)return -x.fail_unlink;
    if(i<BR_MANIFEST&&files[RS_STAGE+i].n>0){
        /* Fresh replacement is private, not retirement after publication. */
        assert(files[BR_DEST+BR_MANIFEST].n==2&&disk.reserved);
    }else if(i<BR_MANIFEST&&!disk.checkpoint&&capped_now()){   /* not inside a worker's run, at the cap */
        /* Released at the cap: on the app task, no worker, nothing reserved, the counter at 3 or malformed. */
        assert(!disk.reserved&&disk.attempted);
        x.released++;
    }else if(i<BR_MANIFEST){
        assert(files[BR_PUBLISHED].n>0&&files[BR_RECORD].n>0&&files[BR_RECORD+1].n>0);
        assert(files[BR_DEST+BR_MANIFEST].n>2&&files[BR_ATTEMPTS].data[0]>0);
        if(x.fail_retire)return -x.fail_retire;
    }
    if(files[i].n<0)return -2;
    if(x.keep_unlink==(unsigned)i+1)return 0;
    changes(i);files[i].n=-1;x.changes++;return 0;
}
static int move(void *ctx,const char *from,const char *to){
    if(lost(from))return -2;
    (void)ctx;int a=id(from),b=id(to);
    assert(files[a].n>0&&files[b].n<0); /* VFS must never pre-unlink */
    if(x.fail_stage&&a==RS_STAGE+2)return -x.fail_stage;
    if(x.fail_rename)return -x.fail_rename;
    if(b==BR_DEST+BR_MANIFEST)x.existing_then=x.existing;
    changes(a);changes(b);files[b]=files[a];files[a].n=-1;x.moves++;x.changes++;
    if(b==BR_ATTEMPTS&&!files[b].data[0]&&on_zero){void (*f)(void)=on_zero;on_zero=NULL;f();}
    if(x.substitute_counter&&b==BR_ATTEMPTS){
        files[b].data[0]=0;files[b].data[1]=255;
    }
    return 0;
}
static int prepare(void *ctx){(void)ctx;return 0;}
static const RSVfs api={mount_info,size_of,read_at,create,write_fd,sync_fd,close_fd,
                        sync_existing,remove_file,move,prepare,open_file,read_file};
static void reset(void){
    memset(&x,0,sizeof x);at_write=NULL;reader.file=-1;calls=lose_at=0;
    for(int i=0;i<RS_FILES;i++)files[i].n=-1;
    x.fs_type[0]=x.fs_type[1]=RS_LITTLEFS;x.free=1000;
    rs_init(&disk,&api,NULL);
}
static void pair(unsigned i,unsigned n){
    files[i].n=2;files[i].data[0]=(uint8_t)n;files[i].data[1]=(uint8_t)~n;
}
static void storage_tests(void){
    reset();x.fs_type[RS_DATA]=0x9fa0;
    assert(!rs_reserve(&disk,true)&&!x.changes);
    reset();x.fs_type[RS_DATA]=0;
    assert(!rs_reserve(&disk,true)&&!x.changes);
    reset();assert(!rs_reserve(&disk,false)&&!x.changes);
    /* A synced temporary left between unlink and rename is a spent count,
     * not permission to provision. Finish its move even when already capped. */
    for(unsigned fresh=0;fresh<=1;fresh++){
        for(unsigned count=0;count<=3;count++){
            reset();pair(BR_ATTEMPTS_TMP,count);
            assert(rs_reserve(&disk,fresh)==(count<3||fresh));
            assert(files[BR_ATTEMPTS_TMP].n<0&&files[BR_ATTEMPTS].n==2);
            assert(files[BR_ATTEMPTS].data[0]==(count==3?3:count+1));
            assert((files[BR_ATTEMPTS].data[0]^files[BR_ATTEMPTS].data[1])==255);
            assert(x.moves==(count==3?1u:2u)&&!disk.first_error);
        }
        for(unsigned bad=0;bad<5;bad++){
            reset();pair(BR_ATTEMPTS_TMP,2);
            if(bad<3)files[BR_ATTEMPTS_TMP].n=(int[]){0,1,3}[bad];
            if(bad==3)files[BR_ATTEMPTS_TMP].data[1]^=1;
            if(bad==4)pair(BR_ATTEMPTS_TMP,4);
            assert(rs_reserve(&disk,fresh)==(bool)fresh);
            if(fresh)assert(files[BR_ATTEMPTS_TMP].n<0&&files[BR_ATTEMPTS].data[0]==1);
            else assert(!x.changes&&files[BR_ATTEMPTS_TMP].n>=0&&files[BR_ATTEMPTS].n<0);
        }
    }
    reset();pair(BR_ATTEMPTS_TMP,2);x.fail_tmp_read=true;
    assert(!rs_reserve(&disk,true)&&disk.first_error==5&&!x.changes);
    reset();pair(BR_ATTEMPTS_TMP,2);x.fail_rename=74;
    assert(!rs_reserve(&disk,true)&&disk.first_error==74&&!x.changes);
    reset();pair(BR_ATTEMPTS_TMP,4);x.fail_unlink=74;
    assert(!rs_reserve(&disk,true)&&disk.first_error==74&&!x.changes);
    reset();pair(BR_ATTEMPTS_TMP,2);x.substitute_counter=true;
    assert(!rs_reserve(&disk,true)&&disk.first_error&&x.moves==1&&!x.opens);
    reset();assert(rs_reserve(&disk,true));
    assert(files[BR_ATTEMPTS].data[0]==1&&x.syncs==1&&x.closes==1);
    for(unsigned n=2;n<=3;n++){
        rs_init(&disk,&api,NULL);
        assert(rs_reserve(&disk,false)&&files[BR_ATTEMPTS].data[0]==n);
    }
    rs_init(&disk,&api,NULL);assert(!rs_reserve(&disk,false));
    for(unsigned kind=0;kind<4;kind++){
        reset();pair(BR_ATTEMPTS,3);
        if(kind==1)files[BR_ATTEMPTS].data[1]^=1;
        if(kind==2)files[BR_ATTEMPTS].n=1;
        if(kind==3)pair(BR_ATTEMPTS,4);
        File before=files[BR_ATTEMPTS];
        assert(rs_reserve(&disk,true)&&disk.reserved&&!x.changes);
        assert(!rs_reserve(&disk,true));
        rs_init(&disk,&api,NULL);
        assert(!rs_reserve(&disk,false)&&!disk.reserved&&!x.changes);
        assert(!memcmp(&before,&files[BR_ATTEMPTS],sizeof before));
    }
    reset();pair(BR_ATTEMPTS,3);x.fail_counter_read=true;
    assert(!rs_reserve(&disk,true)&&disk.first_error&&!disk.reserved&&!x.changes);
    /* A read descriptor that won't close is an error of the store like any other, and no grant. */
    reset();pair(BR_ATTEMPTS,1);x.fail_read_close=74;
    assert(!rs_reserve(&disk,false)&&!disk.reserved&&disk.first_error==74&&reader.file<0);
    reset();pair(BR_ATTEMPTS,1);assert(rs_reserve(&disk,false)&&reader.file<0&&disk.rfd<0);
    reset();pair(BR_ATTEMPTS,1);pair(BR_ATTEMPTS_TMP,1);
    assert(rs_reserve(&disk,false)&&files[BR_ATTEMPTS].data[0]==2&&x.flags==14);
    reset();pair(BR_ATTEMPTS,2);x.fail_rename=74;
    assert(!rs_reserve(&disk,false)&&files[BR_ATTEMPTS].n<0&&files[BR_ATTEMPTS_TMP].n==2);
    x.fail_rename=0;rs_init(&disk,&api,NULL);assert(!rs_reserve(&disk,false));
    assert(files[BR_ATTEMPTS].data[0]==3&&files[BR_ATTEMPTS_TMP].n<0);
    for(unsigned fail=0;fail<6;fail++){
        reset();pair(BR_ATTEMPTS,1);
        if(fail==0){x.fail_write=74;x.fail_close=1;}
        if(fail==1)x.fail_sync=74;
        if(fail==2)x.fail_close=1;
        if(fail==3)x.short_write=1;
        if(fail==4)x.corrupt=1;
        if(fail==5)x.fail_unlink=74;
        assert(!rs_reserve(&disk,false)&&disk.first_error);
        if(fail==0)assert(disk.first_error==74);
        if(fail<5)assert(x.closes==1);
        unsigned mutations=x.changes;
        assert(!rs_erase(&disk,BR_ATTEMPTS)&&x.changes==mutations);
        assert(files[BR_ATTEMPTS].data[0]==1);
    }
    reset();pair(BR_DEST+BR_MANIFEST,1);pair(BR_TEMP,2);
    assert(!rs_replace(&disk,BR_TEMP,BR_DEST+BR_MANIFEST));
    assert(files[BR_DEST+BR_MANIFEST].data[0]==1&&!x.changes);
    reset();pair(BR_TEMP,2);
    assert(!rs_replace(&disk,BR_TEMP,BR_ATTEMPTS)&&!x.changes);
    reset();pair(BR_DEST+BR_MANIFEST,1);x.fail_unlink=74;
    assert(!rs_erase(&disk,BR_DEST+BR_MANIFEST));x.fail_unlink=0;
    assert(!rs_erase(&disk,BR_DEST)&&!x.changes);
    for(unsigned split=0;split<=BR_MANIFEST;split++){
        reset();pair(BR_DEST+BR_MANIFEST,1);
        for(unsigned i=0;i<BR_MANIFEST;i++){
            if(i<split)pair(i,99);
            pair(RS_STAGE+i,i);
        }
        assert(rs_reserve(&disk,true)&&rs_retain(&disk)&&x.moves==8);
        for(unsigned i=0;i<BR_MANIFEST;i++)
            assert(files[i].data[0]==i&&files[RS_STAGE+i].n<0);
    }
    reset();pair(BR_AUDIO,1);pair(RS_STAGE+BR_AUDIO,2);
    assert(rs_reserve(&disk,true));
    assert(!rs_retain(&disk)&&files[BR_AUDIO].data[0]==1&&files[RS_STAGE+BR_AUDIO].n==2);
    /* The same for an empty stage file, the last one looked at. */
    reset();for(unsigned i=0;i<BR_MANIFEST;i++){pair(i,99);pair(RS_STAGE+i,i);}
    files[RS_STAGE+BR_VAD].n=0;pair(BR_DEST+BR_MANIFEST,1);assert(rs_reserve(&disk,true));
    unsigned made=x.changes;assert(!rs_retain(&disk)&&x.changes==made);
    /* No member goes while the manifest is there, on a store without an error. */
    reset();pair(BR_DEST+BR_MANIFEST,1);pair(BR_DEST+BR_AP,1);
    assert(!rs_erase(&disk,BR_DEST+BR_AP)&&!x.changes&&!disk.first_error);
    /* A receipt that an unlink left behind is an error: the manifest may not go then. */
    reset();pair(BR_PUBLISHED,1);x.keep_unlink=BR_PUBLISHED+1;
    assert(!rs_erase(&disk,BR_PUBLISHED)&&disk.first_error==RS_IO);
    puts("PASS storage: mount type, interrupted counter (valid/invalid/fresh/capped/I/O), fresh writes, sticky faults, no overwrite and all eight stage splits");
}
#include "flow.h"
static RFState boot;
static RFView view;
static unsigned cleanups,starts;
static bool copying,change_at_cleanup;
static int startup_error;
static void stock_cleanup(void *ctx){
    (void)ctx;cleanups++;
    if(change_at_cleanup)view.pending_reply=5;
    for(int i=0;i<BR_MANIFEST;i++)files[RS_STAGE+i].n=-1;
}
static RFView sample(void *ctx){(void)ctx;return view;}
static bool launch(void *ctx){
    (void)ctx;assert(files[BR_ATTEMPTS].n==2);starts++;return !startup_error;
}
static bool can_reserve(void *ctx){(void)ctx;return true;}
static bool copy_active(void *ctx){
    (void)ctx;
    if(boot.confirm_seen)assert(cleanups==1); /* never consulted before retention */
    return copying;
}
static bool own_receipt;
static bool settled(void *ctx){(void)ctx;return own_receipt;}
static const RFOps hooks={sample,stock_cleanup,launch,can_reserve,copy_active,settled};
static void boot_fixture(bool initially_ready){
    reset();cleanups=starts=startup_error=0;at_unlink=NULL;copying=change_at_cleanup=false;
    view=(RFView){.record=RF_IDLE,.advertised=initially_ready};
    rf_new_boot(&boot,&hooks,NULL,&disk);
    pair(BR_ATTEMPTS,0);
}
static void stage(unsigned split){
    for(unsigned i=0;i<BR_MANIFEST;i++)pair(i<split?i:RS_STAGE+i,i);
}
/* Stock decides whether cleanup runs. The draft only sees the aftermath. */
static void idle_boot(bool cleanup){
    if(cleanup)rf_idle_site(&boot);
    else rf_after_idle_init(&boot);
}
static void confirm_boot(void){
    assert(rf_observe_confirm(&boot,RF_PEND,1)==1);
    rf_confirm_site(&boot,true);
}
static void flow_tests(void){
    /* Idle cleanup always belongs to stock. Neither waiting for readiness
     * nor rescuing a stage before cleanup is permitted, even if ready. */
    for(unsigned early=0;early<=1;early++){
        boot_fixture(early);stage(3);idle_boot(true);
        assert(cleanups==1&&starts==early);
        assert(files[RS_STAGE+3].n<0&&files[3].n<0&&x.moves==early);
        view.advertised=true;rf_poll(&boot);
        assert(cleanups==1&&starts==1&&x.moves==1);
    }
    /* On a no-cleanup boot, even leftover stage bytes belong to stock. */
    for(unsigned early=0;early<=1;early++){
        boot_fixture(early);stage(0);idle_boot(false);
        assert(!cleanups&&starts==early);
        view.advertised=true;rf_poll(&boot);rf_after_idle_init(&boot);rf_poll(&boot);
        assert(starts==1&&!cleanups&&x.moves==1&&files[RS_STAGE].n==2&&files[0].n<0);
    }
    boot_fixture(false);idle_boot(true);
    assert(cleanups==1&&!starts);view.advertised=true;rf_poll(&boot);
    assert(starts==1&&cleanups==1);
    /* A restart forgets pending verification; it cannot repeat stock cleanup. */
    boot_fixture(false);stage(2);idle_boot(true);
    rf_new_boot(&boot,&hooks,NULL,&disk);
    view.advertised=true;rf_poll(&boot);assert(cleanups==1&&!starts);
    idle_boot(false);assert(cleanups==1&&starts==1);
    /* PEND and ADOP alone must not arm automatic work. */
    boot_fixture(true);view.record=RF_PEND;files[BR_ATTEMPTS].n=-1;stage(0);
    idle_boot(false);rf_poll(&boot);
    assert(!starts&&!x.changes&&!cleanups);
    assert(rf_observe_confirm(&boot,RF_PEND,0)==0);
    assert(rf_observe_confirm(&boot,RF_PEND,7)==7);
    view.record=RF_IDLE;
    /* Cache marker fails: no confirm cleanup yet, then a failed and successful retry. */
    rf_poll(&boot);assert(!x.changes&&!starts&&!cleanups);
    assert(!rf_observe_confirm(&boot,RF_IDLE,0));
    assert(rf_observe_confirm(&boot,RF_IDLE,1)==1);
    /* Even repeated success observations (B) do not move files. Only
     * reaching the actual confirm cleanup (A) can consume the latch. */
    rf_poll(&boot);assert(!x.changes&&!starts&&!cleanups&&boot.fresh);
    for(unsigned i=0;i<BR_MANIFEST;i++)assert(files[RS_STAGE+i].n==2&&files[i].n<0);
    rf_confirm_site(&boot,true);rf_poll(&boot);
    assert(cleanups==1&&starts==1&&files[BR_ATTEMPTS].data[0]==1&&!boot.fresh);
    for(unsigned i=0;i<BR_MANIFEST;i++)assert(files[i].n==2&&files[i].data[0]==i);
    boot_fixture(true);files[BR_ATTEMPTS].n=-1;pair(BR_ATTEMPTS_TMP,4);
    idle_boot(false);
    assert(boot.blocked&&disk.invalid_attempt_tmp&&!starts&&!x.changes&&!disk.reserved);
    boot_fixture(true);files[BR_ATTEMPTS].n=-1;pair(BR_ATTEMPTS_TMP,4);
    stage(0);confirm_boot();assert(starts==1&&cleanups==1&&files[BR_ATTEMPTS].data[0]==1);
    boot_fixture(true);files[BR_ATTEMPTS].n=-1;
    assert(rf_observe_confirm(&boot,RF_ADOP,1)==1);rf_confirm_site(&boot,true);
    assert(!starts&&cleanups==1&&!x.changes);
    for(unsigned i=0;i<RF_BUSY_COUNT;i++){
        boot_fixture(true);view.busy[i]=1;idle_boot(true);
        assert(!starts&&!x.changes&&cleanups==1);
    }
    const uint32_t pending[]={1,4,5,6,7,8,256,UINT32_MAX};
    for(unsigned i=0;i<sizeof pending/sizeof *pending;i++){
        boot_fixture(true);view.pending_reply=pending[i];idle_boot(false);
        assert(!starts&&!x.changes&&!disk.reserved);
    }
    boot_fixture(true);stage(0);x.fail_stage=74;confirm_boot();
    assert(!starts&&cleanups==1&&boot.blocked&&x.moves==3&&disk.first_error==74);
    unsigned n=x.changes;rf_poll(&boot);assert(x.changes==n);
    boot_fixture(true);startup_error=1;idle_boot(false);
    rf_poll(&boot);assert(boot.blocked&&starts==1);
    /* This build's receipt: an ordinary start does nothing at all, now or later; a fresh confirm doesn't ask. */
    boot_fixture(false);own_receipt=true;idle_boot(true);view.advertised=true;rf_poll(&boot);rf_poll(&boot);
    assert(boot.settled&&!starts&&!x.changes&&!disk.attempted&&!boot.blocked&&cleanups==1);
    boot_fixture(true);stage(0);confirm_boot();assert(!boot.settled&&starts==1);own_receipt=false;
    puts("PASS lifecycle: stock idle cleanup, early/late readiness, rollback, restart, confirmation retries, one launch");
}

#include "worker.h"
#include <CommonCrypto/CommonDigest.h>
#include <pthread.h>

static RWTask task;
static BRTable table;
static File live;
static struct {
    unsigned voted,gap;   /* the time of the last wake vote, and the longest that work went on after one */
    unsigned now, sleeps, renews, releases, spawns, cancel_after, fail_renew;
    int spawn_error, release_error;
    bool cancel_in_release;
    unsigned live_reads,fail_live;   /* this read of the running AP fails */
    unsigned stop_after,slow;   /* the stock veto at this yield; ms that each file hash chunk takes */
    bool fail_audio_hash,audio_hash_failed;
    RWEntry entry;
    void *arg;
    pthread_t dispatcher;
    bool can_run,stop_at_yield,deny_ordinary;
    CC_SHA256_CTX sha;
    CC_MD5_CTX md5;
    bool with_md5;
} sim;
/* The kernel supplies a complete walk, not an array borrowed by the dispatcher.
 * Change the capacity and position between walks. Keep a live unrelated task. */
static struct {
    RWEntry slots[2048];
    unsigned count,worker,visits;
} tasks;
static void *other_entry(void *arg){return arg;}
static void walk(void *ctx,RWVisit visit,void *arg){
    (void)ctx;tasks.visits=0;
    for(unsigned i=0;i<tasks.count;i++)if(tasks.slots[i]){
        tasks.visits++;visit(tasks.slots[i],arg);
    }
}
static RWTask *slot,*replacement;
static void task_boot(void){
    memset(&tasks,0,sizeof tasks);
    tasks.count=128;tasks.worker=63;tasks.slots[7]=other_entry;
    slot=replacement=NULL;
}
static unsigned busy_replies;
static void busy(void *message){assert(message==&view);busy_replies++;}
#include "dispatch.h"
static bool transfer_busy(void){return re_transfer_busy(walk,NULL,busy,&view);}
static uint32_t now_ms(void *ctx){(void)ctx;return sim.now;}
static bool on_app(void *ctx){(void)ctx;return pthread_equal(pthread_self(),sim.dispatcher);}
static bool app_ready(void *ctx){
    return slot==(ctx?(RWTask *)ctx:&task)&&!copying&&rf_available(view);
}
static bool should_stop(void *ctx){(void)ctx;return !sim.can_run;}
static bool ordinary_ready(void *ctx){
    /* Represents unchanged stock and phone checks, independent of backup. */
    (void)ctx;
    return !sim.deny_ordinary&&
           view.record==RF_IDLE&&!view.busy[RF_ACTIVE];
}
static void yield_ms(void *ctx,unsigned ms){
    (void)ctx;assert(ms>=1);sim.sleeps++;sim.now+=ms;
    if(sim.cancel_after==sim.sleeps)rw_cancel(&task);
    if(sim.stop_at_yield||sim.stop_after==sim.sleeps)sim.can_run=false;
}
static bool renew(void *ctx,unsigned key,unsigned level,unsigned ms){
    (void)ctx;assert(key==0x1776&&level==3&&ms>0);
    sim.voted=sim.now;sim.renews++;return sim.renews!=sim.fail_renew;
}
static bool release(void *ctx,unsigned key){
    (void)ctx;assert(key==0x1776);sim.releases++;if(sim.cancel_in_release)rw_cancel(&task);return !sim.release_error;
}
static bool spawn(void *ctx,unsigned stack,unsigned priority,RWEntry entry,void *arg){
    (void)ctx;assert(stack==32768&&priority==80);
    sim.spawns++;
    if(sim.spawn_error)return false;
    assert(rw_result(arg)==RW_RUNNING);
    tasks.slots[tasks.worker]=entry;
    sim.entry=entry;sim.arg=arg;return true;
}
static bool live_read(void *ctx,unsigned off,void *p,unsigned n){
    (void)ctx;assert(n<=BR_CHUNK);
    if(++sim.live_reads==sim.fail_live||off+n>(unsigned)live.n)return false;
    memcpy(p,live.data+off,n);return true;
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
static bool hash_init(void *ctx,bool md5){
    (void)ctx;sim.with_md5=md5;
    return CC_SHA256_Init(&sim.sha)&&(!md5||CC_MD5_Init(&sim.md5));
}
static bool hash_update(void *ctx,const void *p,unsigned n){
    (void)ctx;assert(n<=BR_CHUNK);sim.now+=4+sim.slow;
    if(sim.now-sim.voted>sim.gap)sim.gap=sim.now-sim.voted;
    if(sim.fail_audio_hash&&x.last_read==BR_DEST+BR_AUDIO){
        sim.fail_audio_hash=false;sim.audio_hash_failed=true;return false;
    }
    return CC_SHA256_Update(&sim.sha,p,n)&&(!sim.with_md5||CC_MD5_Update(&sim.md5,p,n));
}
static bool hash_final(void *ctx,uint8_t sha[32],uint8_t *md5){
    (void)ctx;assert(sim.with_md5==(md5!=NULL));
    return CC_SHA256_Final(sha,&sim.sha)&&(!md5||CC_MD5_Final(md5,&sim.md5));
}
#pragma clang diagnostic pop
static struct { unsigned starts,ends;RWEnd last; } lines;
static void started(void *ctx){(void)ctx;lines.starts++;assert(!lines.ends||lines.starts>lines.ends);}
static void ended(void *ctx,const RWEnd *end){(void)ctx;assert(++lines.ends<=lines.starts);lines.last=*end;}
static RWEnter last_enter;
static void entering(void *ctx,const RWEnter *e){(void)ctx;last_enter=*e;}
static const RWOps ops={now_ms,app_ready,should_stop,yield_ms,renew,release,spawn,live_read,hash_init,hash_update,hash_final,on_app,ordinary_ready,walk,started,ended,entering};
static bool admit(void){return rw_admit(&disk,&ops,NULL);}
static bool end_update(void){return rw_end_update(&disk,&ops,NULL);}
static bool submit(void *ctx){return rw_launch(ctx);}
static bool reserve_ready(void *ctx){return ctx==slot&&!rw_present(walk,NULL);}
static const RFOps integration={sample,stock_cleanup,submit,reserve_ready,copy_active,settled};
static void ready_fixture(void){
    boot_fixture(true);memset(&sim,0,sizeof sim);sim.can_run=true;
    sim.dispatcher=pthread_self();sim.now=UINT32_MAX-60;
    table=(BRTable){.ap_bytes=12400,.length=64,.md5_at=12};
    memset(table.text,' ',table.length);memset(table.text+table.md5_at,'@',32);
    for(unsigned i=0,k=0;i<BR_MANIFEST;i++){
        File *f=files+RS_STAGE+i;
        f->n=i==BR_AP?12400:12600;
        memset(f->data,30+i,f->n);memset(f->data,255,4);
        if(i!=BR_AP){
            table.companion[k].bytes=f->n;
            CC_SHA256(f->data,f->n,table.companion[k++].sha);
        }else{
            live=*f;uint32_t stamp=0xbe57ec1c;memcpy(live.data,&stamp,4);
        }
        pair(BR_DEST+i,1);
    }
    pair(BR_DEST+BR_MANIFEST,1);
    task_boot();assert(rw_service_init(&slot,&task,&disk,&ops,NULL,&table,(uint8_t[32]){42}));
    rf_new_boot(&boot,&integration,&task,&disk);
}
static void launch_task(void){
    confirm_boot();
    assert(sim.spawns==1&&sim.entry&&cleanups==1);
    assert(rw_result(&task)==RW_RUNNING&&!admit());
    assert(!rw_launch(&task)&&sim.spawns==1);
}
static void run_task(void){
    assert(tasks.slots[tasks.worker]==sim.entry);
    assert(reader.file<0);sim.entry(sim.arg);assert(reader.file<0&&disk.rfd<0);   /* nothing stays open, whatever the end */
    tasks.slots[tasks.worker]=NULL; /* kernel release, not just result publication */
}
static void second_boot(void){
    /* Stock already cleaned; idle and already advertising, no manifest in ota/. */
    rs_init(&disk,&api,NULL);
    sim.spawns=sim.sleeps=sim.renews=sim.releases=0;
    task_boot();assert(rw_service_init(&slot,&task,&disk,&ops,NULL,&table,(uint8_t[32]){42}));
    rf_new_boot(&boot,&integration,&task,&disk);
    idle_boot(false);
    assert(sim.spawns==1);
}
static void ordinary_update(void){
    /* Failure must release the refresh interlock, not authorize an update.
     * No claim consumes backup state or returns a staged path. */
    assert(rw_result(&task)!=RW_RUNNING&&disk.fd<0);
    sim.deny_ordinary=true;assert(!admit());
    sim.deny_ordinary=false;assert(admit()&&!admit());
    assert(!rw_launch(&task));
    assert(end_update()&&!end_update());
}
static void interrupted_handoffs(void){
    /* At every confirm cut, the idle cleanup drops the unmoved suffix.
     * The old backup is distinct, so only a full retained set can publish. */
    File original[BR_COUNT];
    for(unsigned split=0;split<=BR_MANIFEST;split++){
        for(unsigned early=0;early<=1;early++){
            ready_fixture();view.advertised=early;
            memcpy(original,files+BR_DEST,sizeof original);
            for(unsigned i=0;i<split;i++){
                files[i]=files[RS_STAGE+i];files[RS_STAGE+i].n=-1;
            }
            idle_boot(true);
            assert(cleanups==1&&sim.spawns==early&&x.moves==early);
            for(unsigned i=0;i<BR_MANIFEST;i++){
                assert(files[RS_STAGE+i].n<0);
                assert((files[i].n>0)==(i<split));
            }
            if(!early)assert(!x.changes);
            view.advertised=true;rf_poll(&boot);
            assert(cleanups==1&&sim.spawns==1&&files[BR_ATTEMPTS].data[0]==1);
            for(unsigned pass=1;pass<=2;pass++){
                if(pass==2)second_boot();
                run_task();
                if(split<BR_MANIFEST){
                    assert(rw_result(&task)==RW_FAILED&&br_state(&task.core)==BR_REQUIRED);
                    assert(rw_report(&task)==RW_INCOMPLETE&&files[BR_ATTEMPTS].data[0]==pass);
                    ordinary_update();
                    assert(!memcmp(original,files+BR_DEST,sizeof original));
                    for(unsigned i=0;i<split;i++)assert(files[i].n>0);
                }else{
                    assert(rw_result(&task)==RW_VERIFIED&&admit());
                    for(unsigned i=0;i<BR_MANIFEST;i++){
                        assert(files[i].n<0&&files[RS_STAGE+i].n<0);
                        assert(files[BR_DEST+i].n==(i==BR_AP?12400:12600));
                    }
                }
            }
        }
    }
    ready_fixture();files[RS_STAGE+BR_BTH].data[22]^=1;
    launch_task();run_task();
    assert(rw_result(&task)==RW_FAILED);ordinary_update();
    assert(files[BR_DEST+BR_MANIFEST].n==2&&files[BR_BTH].n>0);
    puts("PASS integrated: 8 idle splits x early/late, second boots, lost suffix reports incomplete, foreign companion");
}
static void replacement_tests(void){
    /* Missing last file must be seen before even the first stale unlink. */
    ready_fixture();pair(BR_AUDIO,88);files[RS_STAGE+BR_VAD].n=-1;confirm_boot();
    assert(!sim.spawns&&cleanups==1&&files[BR_AUDIO].data[0]==88);ordinary_update();
    /* A failure between moves leaves an untrusted private mixture. */
    ready_fixture();
    for(unsigned i=0;i<BR_MANIFEST;i++)pair(i,88);
    x.fail_stage=74;confirm_boot();
    assert(!sim.spawns&&disk.first_error==74&&cleanups==1);ordinary_update();
    assert(files[0].n==12600&&files[2].n<0&&files[3].data[0]==88);
    x.fail_stage=0;second_boot();run_task();
    assert(rw_result(&task)==RW_FAILED&&files[BR_DEST+BR_MANIFEST].n==2);ordinary_update();
    /* A newly confirmed package replaces occupied names despite the cap. */
    ready_fixture();pair(BR_ATTEMPTS,3);
    for(unsigned i=0;i<BR_MANIFEST;i++)pair(i,88);
    launch_task();assert(files[BR_ATTEMPTS].data[0]==3&&x.moves==7);
    run_task();assert(rw_result(&task)==RW_VERIFIED&&files[BR_ATTEMPTS].data[0]==0);
    /* No fresh transition: no retention even when a marker event is repeated. */
    ready_fixture();pair(BR_AUDIO,88);rf_confirm_site(&boot,true);
    assert(files[BR_AUDIO].data[0]==88&&cleanups==1);
    puts("PASS replacement: full preflight, interrupted moves, fresh capped confirmation and no repeated grant");
}
static bool cut_write;
static void deadline_in_write(void){
    assert(rw_report(&task)==RW_WRITING&&disk.fd>=0);
    sim.now+=RW_LIMIT_MS;assert(rw_report(&task)==RW_WRITING);   /* the old manifest is gone: not a reason to stop */
    sim.now+=RW_CEILING_MS-RW_LIMIT_MS;
    assert(rw_report(&task)==RW_STALLED&&transfer_busy()&&!admit());
    if(cut_write)longjmp(reboot,1); /* write never returns before this reset */
    at_write=NULL;x.fail_close=74;
}
static void reboot_task(unsigned build){
    reader.file=-1;   /* a restart closes everything */
    rs_init(&disk,&api,NULL);
    sim.spawns=sim.sleeps=sim.renews=sim.releases=0;
    task_boot();assert(rw_service_init(&slot,&task,&disk,&ops,NULL,&table,(uint8_t[32]){(uint8_t)build}));
    rf_new_boot(&boot,&integration,&task,&disk);
}
static void way_out_tests(void){
    /* Transfer first: a late ready event cannot even reserve on its behalf. */
    ready_fixture();assert(admit());idle_boot(false);
    assert(!sim.spawns&&!x.changes&&files[BR_ATTEMPTS].data[0]==0);
    view.advertised=false;assert(end_update());
    assert(admit()&&end_update());
    ready_fixture();launch_task();at_write=deadline_in_write;cut_write=false;
    unsigned closes=x.closes;
    run_task();
    assert(!at_write&&x.closes>closes&&disk.first_error==74);
    assert(rw_report(&task)==RW_INCOMPLETE&&files[BR_DEST+BR_MANIFEST].n<0);
    ordinary_update();

    ready_fixture();launch_task();at_write=deadline_in_write;cut_write=true;
    for(volatile unsigned attempt=1;attempt<=3;attempt++){
        if(attempt>1){reboot_task(42);idle_boot(false);}
        assert(sim.spawns==1&&files[BR_ATTEMPTS].data[0]==attempt);
        if(!setjmp(reboot)){run_task();assert(!"write returned before reset");}
        assert(rw_result(&task)==RW_RUNNING&&disk.fd>=0);
    }
    at_write=NULL;reboot_task(42);
    assert(rw_report(&task)==RW_INCOMPLETE);
    ordinary_update(); /* no inherited claim, even before verification */
    idle_boot(false);
    assert(boot.blocked&&!sim.spawns&&files[BR_ATTEMPTS].data[0]==3);
    ordinary_update();

    /* A new confirmed package is entitled to one try despite the old cap.
     * Fail it, reboot and show that the volatile grant cannot recur. */
    ready_fixture();pair(BR_ATTEMPTS,3);launch_task();sim.can_run=false;run_task();
    assert(rw_result(&task)==RW_FAILED&&files[BR_ATTEMPTS].data[0]==3);
    sim.can_run=true;ordinary_update();reboot_task(42);idle_boot(false);
    assert(!sim.spawns&&boot.blocked);ordinary_update();

    /* The running build's own backup with a damaged member, and the same build installed again: the receipt goes before the
     * manifest, so a cut in the window can't leave a receipt that calls the next starts settled. */
    ready_fixture();File package[BR_MANIFEST];memcpy(package,files+RS_STAGE,sizeof package);launch_task();run_task();
    assert(rw_report(&task)==RW_CURRENT&&files[BR_PUBLISHED].n==BR_RECEIPT_BYTES);
    BRPackage named;assert(br_receipt_fits(files[BR_PUBLISHED].data,BR_RECEIPT_BYTES,(uint8_t[32]){42},&named)&&named.member[BR_AP].bytes==12400);
    assert(!br_receipt_fits(files[BR_PUBLISHED].data,BR_RECEIPT_BYTES,(uint8_t[32]){43},&named));
    files[BR_DEST+BR_AUDIO].data[77]^=1;reboot_task(42);memcpy(files+RS_STAGE,package,sizeof package);view.record=RF_IDLE;cleanups=0;
    launch_task();at_write=deadline_in_write;cut_write=true;
    if(!setjmp(reboot)){run_task();assert(!"write returned before reset");}
    assert(files[BR_DEST+BR_MANIFEST].n<0&&files[BR_PUBLISHED].n<0);
    at_write=NULL;reboot_task(42);idle_boot(false);assert(sim.spawns==1);run_task();
    assert(rw_result(&task)==RW_VERIFIED&&files[BR_PUBLISHED].n==BR_RECEIPT_BYTES);

    /* Another build over a whole older set: whatever goes wrong, the report is "not complete", never "older". */
    for(unsigned variant=0;variant<2;variant++){
        ready_fixture();launch_task();run_task();
        reboot_task(43);live.data[11]^=1;
        if(variant){
            /* Matching new AP reaches the unlink, then stalls in the first copy. */
            files[BR_AP]=files[BR_DEST+BR_AP];files[BR_AP].data[11]^=1;
            at_write=deadline_in_write;cut_write=false;
        }
        idle_boot(false);assert(sim.spawns==1);run_task();
        assert(rw_result(&task)!=RW_VERIFIED&&rw_report(&task)==RW_INCOMPLETE&&lines.last.report==RW_INCOMPLETE);
        if(variant)assert(!at_write&&files[BR_DEST+BR_MANIFEST].n<0);
        else assert(files[BR_DEST+BR_MANIFEST].n==64);
        ordinary_update();
    }
    puts("PASS way out: incomplete, stalled until close, three reset cuts, boot four, one fresh exception");
}
/* Either volume goes away before any one file call of a whole run: always an error that stays for the boot, never a
 * verified end, and never a manifest removed or written for a reason the missing volume gave. */
static void lost_volume_tests(void){
    ready_fixture();confirm_boot();unsigned app=calls;run_task();unsigned all=calls;
    assert(rw_result(&task)==RW_VERIFIED&&app>10&&all>app+50);
    for(unsigned v=RS_DATA;v<=RS_OTA;v++)for(unsigned k=1;k<=all;k++){
        ready_fixture();lose_at=k;lose_volume=v;confirm_boot();
        if(sim.spawns)run_task();
        bool data_only=v==RS_OTA&&k<=app;   /* the app task doesn't touch the other volume: the worker finds it gone */
        assert(disk.first_error&&rw_result(&task)!=RW_VERIFIED&&disk.fd<0);
        if(k<=app&&!data_only)assert(!sim.spawns);
        if(v==RS_OTA&&k<=app)assert(files[BR_DEST+BR_MANIFEST].n==2);
        assert(files[BR_DEST+BR_MANIFEST].n!=64||files[BR_DEST+BR_VAD].n==12600);
    }
    printf("PASS lost volume: either one before any of the %s file calls of a run is an error, never an absent file or a verified end\n",all>100?"more than 100":"few");
}
static uint32_t jump;
static void time_jumps(void){assert(files[BR_DEST+BR_MANIFEST].n<0&&task.exposed);sim.now+=jump;at_write=NULL;}
static void window_tests(void){
    /* What the limits do right after the manifest's removal, over three starts.
     * 180 s: the run goes on and is verified. 360 s: it stops, three times, and there is no backup until the next
     * confirmed update (the accepted limit); the capped start runs nothing and an ordinary update goes through. */
    ready_fixture();launch_task();jump=RW_LIMIT_MS;at_write=time_jumps;run_task();
    assert(rw_result(&task)==RW_VERIFIED&&files[BR_DEST+BR_MANIFEST].n==64&&files[BR_ATTEMPTS].data[0]==0);
    ready_fixture();launch_task();jump=RW_CEILING_MS;
    for(unsigned start=1;start<=3;start++){
        if(start>1){reboot_task(42);idle_boot(false);}
        assert(sim.spawns==1&&files[BR_ATTEMPTS].data[0]==start);at_write=time_jumps;run_task();
        assert(rw_result(&task)==RW_EXPIRED&&files[BR_DEST+BR_MANIFEST].n<0&&rw_report(&task)==RW_INCOMPLETE);
        for(unsigned i=0;i<BR_MANIFEST;i++)assert(files[i].n>0);   /* the sources survive every stop */
        ordinary_update();
    }
    reboot_task(42);idle_boot(false);assert(!sim.spawns&&files[BR_DEST+BR_MANIFEST].n<0);ordinary_update();
    /* An error, a cancel and the stock veto stop it in the window as before. */
    for(unsigned why=0;why<3;why++){
        ready_fixture();launch_task();jump=0;at_write=time_jumps;
        if(why==0)x.fail_sync=74;
        if(why==1)sim.cancel_after=9;
        if(why==2)sim.stop_after=9;
        run_task();assert(rw_result(&task)!=RW_VERIFIED&&(why==0||task.exposed));
        sim.can_run=true;ordinary_update();
    }
    /* Out of time before the removal, at any yield: the old backup is whole. */
    ready_fixture();launch_task();sim.now+=RW_LIMIT_MS-1;run_task();
    assert(rw_result(&task)==RW_EXPIRED&&!task.exposed&&files[BR_DEST+BR_MANIFEST].n==2);ordinary_update();
    /* The projection: enough time on the clock, but not for one and a half times the rest. */
    ready_fixture();launch_task();sim.slow=700;run_task();assert(rw_result(&task)==RW_VERIFIED);
    ready_fixture();launch_task();sim.slow=1300;run_task();
    assert(rw_result(&task)==RW_FAILED&&!task.exposed&&files[BR_DEST+BR_MANIFEST].n==2&&!disk.first_error);ordinary_update();
    assert(!last_enter.ok&&last_enter.room&&last_enter.whole&&!lines.last.enter_ms&&lines.last.moved_kb);
    puts("PASS window: 180 s stop nothing once the manifest is gone, 360 s do, over three starts; a slow run never removes it");
}
/* The running AP is the only source of this build's identity: any doubt about it stops the run before a file changes. */
static void live_tests(void){
    File before[BR_COUNT];
    ready_fixture();launch_task();run_task();unsigned reads=sim.live_reads;
    assert(rw_result(&task)==RW_VERIFIED&&reads==5);   /* the first word, then 12,400 bytes */
    for(unsigned why=0;why<reads+5;why++){
        ready_fixture();
        if(why<reads)sim.fail_live=why+1;
        else memcpy(live.data,&(uint32_t[]){0,~0u,0xbe57ec1d,0x1cec57be,0x3e57ec1c}[why-reads],4);   /* an unstamped or wrong first word */
        memcpy(before,files+BR_DEST,sizeof before);launch_task();run_task();
        assert(rw_result(&task)==RW_FAILED&&!disk.first_error&&!task.exposed&&!task.copied);
        assert(sim.live_reads==(why<reads?why+1:1));   /* no retry, and no hash of an image without the stamp */
        assert(!memcmp(before,files+BR_DEST,sizeof before)&&files[BR_PUBLISHED].n<0);ordinary_update();
        /* The retained files are still the sources of the next start. */
        sim.fail_live=0;live.data[0]=0x1c;live.data[1]=0xec;live.data[2]=0x57;live.data[3]=0xbe;
        second_boot();run_task();assert(rw_result(&task)==RW_VERIFIED);
    }
    /* Another length in the table: of the AP, or of the manifest (too short for its MD5 field, or over the buffer). */
    for(unsigned why=0;why<8;why++){
        ready_fixture();
        if(why<5)table.ap_bytes=(unsigned[]){0,3,12399,12401,0x9f0001}[why];
        else table.length=(unsigned[]){0,43,BR_MANIFEST_MAX+1}[why-5];
        memcpy(before,files+BR_DEST,sizeof before);launch_task();run_task();
        assert(rw_result(&task)==RW_FAILED&&!disk.first_error&&!task.exposed&&!task.copied);
        assert(!memcmp(before,files+BR_DEST,sizeof before)&&files[BR_PUBLISHED].n<0);ordinary_update();
    }
    puts("PASS running AP: a wrong first word, every failed NOR read and a wrong table length leave the old set whole");
}
/* Is the receipt on disk this build's? */
static bool receipt_fits(void){
    BRPackage p;File *f=files+BR_PUBLISHED;
    return f->n==BR_RECEIPT_BYTES&&br_receipt_fits(f->data,BR_RECEIPT_BYTES,(uint8_t[32]){42},&p);
}
/* hooks.c settled, for the model, through the same rf_counter_settled (hooks_test.c has its every case). */
static bool would_settle(void){
    File *c=files+BR_ATTEMPTS;
    int counter=c->n<0?RF_COUNTER_ABSENT:c->n==2&&c->data[0]<=3&&(c->data[0]^c->data[1])==255?c->data[0]:RF_COUNTER_BAD;
    return receipt_fits()&&rf_counter_settled(counter,files[BR_ATTEMPTS_TMP].n<0);
}
/* The same build installed again over a damaged backup with its receipt, cut at every file change: no receipt is ever on disk in
 * the window, and the next ordinary start always runs a worker: the counter says that the attempt didn't end. */
static void receipt_tests(void){
    unsigned cuts=0,in_window=0;
    for(unsigned at=1;;at++){
        ready_fixture();File package[BR_MANIFEST];memcpy(package,files+RS_STAGE,sizeof package);launch_task();run_task();
        assert(receipt_fits());for(unsigned i=0;i<BR_MANIFEST;i++)files[BR_DEST+i].data[77]^=1;
        reboot_task(42);memcpy(files+RS_STAGE,package,sizeof package);view.record=RF_IDLE;cleanups=0;
        launch_task();x.changes=0;cut_at=at;
        bool cut=setjmp(reboot)!=0;
        if(!cut)run_task();
        cut_at=0;
        if(!cut){assert(rw_result(&task)==RW_VERIFIED&&receipt_fits()&&x.changes==at-1);break;}
        cuts++;bool receipt=receipt_fits(),manifest=files[BR_DEST+BR_MANIFEST].n>0;
        assert(manifest||!receipt);in_window+=!manifest;
        reboot_task(42);own_receipt=would_settle();idle_boot(false);own_receipt=false;
        assert(sim.spawns==1);run_task();assert(rw_result(&task)==RW_VERIFIED&&would_settle());
    }
assert(cuts>20&&in_window>10);
    printf("PASS receipt: cut at each of %u file changes of a repeated install, %u of them without a manifest, none with a receipt then\n",cuts,in_window);
}
/* The same build installed again over its own receipt. Every end but a whole run leaves the counter above 0, and then the next
 * ordinary start isn't settled (hooks.c settled; hooks_test.c has the counter's every value). */
enum { D_ROOM, D_SOURCE, D_READ, D_TIME, D_CANCEL, D_VETO, D_CUT, D_WAYS };
static void reinstall(void){
    ready_fixture();File package[BR_MANIFEST];memcpy(package,files+RS_STAGE,sizeof package);launch_task();run_task();
    assert(would_settle());
    reboot_task(42);memcpy(files+RS_STAGE,package,sizeof package);view.record=RF_IDLE;cleanups=0;launch_task();
    assert(files[BR_ATTEMPTS].data[0]==1&&!would_settle());   /* spent before the worker runs */
}
static unsigned next_start(void){
    sim.slow=sim.cancel_after=sim.stop_after=0;sim.fail_audio_hash=false;sim.can_run=true;x.free=1000;
    reboot_task(42);own_receipt=would_settle();idle_boot(false);own_receipt=false;
    assert(boot.settled==would_settle()||sim.spawns);
    return sim.spawns;
}
static void attempt_tests(void){
    for(unsigned way=0;way<D_WAYS;way++){
        reinstall();files[BR_DEST+BR_AUDIO].data[40]^=1;File kept=files[BR_AUDIO];
        for(unsigned failure=1;failure<=3;failure++){
            if(way==D_ROOM)x.free=0;
            if(way==D_SOURCE)files[BR_AUDIO].data[50]^=failure==1;
            if(way==D_READ)sim.fail_audio_hash=true;
            if(way==D_TIME)sim.slow=3000;
            if(way==D_CANCEL)sim.cancel_after=2;
            if(way==D_VETO)sim.stop_after=2;
            if(way==D_CUT){
                x.changes=0;cut_at=1;if(!setjmp(reboot)){run_task();assert(0);}
                cut_at=0;tasks.slots[tasks.worker]=NULL;
            }else{
                run_task();assert(rw_result(&task)!=RW_VERIFIED&&rw_report(&task)==RW_INCOMPLETE&&!task.exposed);
            }
            assert(receipt_fits()&&files[BR_DEST+BR_MANIFEST].n>0&&files[BR_ATTEMPTS].data[0]==failure&&!would_settle());
            if(failure==2&&way!=D_SOURCE){   /* a success afterwards */
                File all[RS_FILES];memcpy(all,files,sizeof all);
                assert(next_start()==1);run_task();assert(rw_result(&task)==RW_VERIFIED&&would_settle()&&!next_start());
                memcpy(files,all,sizeof all);
            }
            assert(next_start()==(failure<3));
        }
        assert(!boot.settled);(void)kept;
    }
    puts("PASS attempts: a same-build install that fails or is cut before the window is tried again, never settled, and not at all after three");
}
/* After the counter's 0 everything is in place. What can still fail there: "not complete" in this start, settled in the next. */
static unsigned late;
static void late_failure(void){
    if(late==0)x.fail_read_close=74;                 /* rs_finish_io */
    if(late==1)x.fs_type[RS_OTA]=0x9fa0;             /* the last mount check */
    if(late==2)sim.release_error=1;                  /* the wake vote */
    if(late==3)sim.cancel_in_release=true;           /* the last permitted() */
    if(late==4)x.fail_counter_read=true;             /* set_attempts' own read-back */
}
static void late_tests(void){
    for(late=0;late<5;late++){
        reinstall();on_zero=late_failure;run_task();assert(!on_zero);
        assert(rw_result(&task)!=RW_VERIFIED&&rw_report(&task)==RW_INCOMPLETE);
        assert((br_state(&task.core)==BR_VERIFIED)==(late!=4)&&files[BR_DEST+BR_MANIFEST].n==64);
        x.fail_read_close=0;x.fs_type[RS_OTA]=RS_LITTLEFS;sim.release_error=0;sim.cancel_in_release=false;x.fail_counter_read=false;
        assert(would_settle()&&!next_start()&&boot.settled);
    }
    puts("PASS late failures: five after the counter's 0, each not complete in this start and settled in the next");
}
/* At the cap the retained set has no use left: the capped start removes it, so the next update's stage fits a data volume that
 * couldn't hold both. Its own repair would have to bring every file. */
/* Stock's transfer writing the next update's stage on the data volume, refused where it doesn't fit. */
static bool stage_written(const File *package){
    for(unsigned i=0;i<BR_MANIFEST;i++){
        if(!data_room(RS_STAGE+i,(unsigned)package[i].n))return false;
        files[RS_STAGE+i]=package[i];
    }
    return true;
}
static void cap_tests(void){
    for(unsigned fails=0;fails<2;fails++){
        ready_fixture();File package[BR_MANIFEST];memcpy(package,files+RS_STAGE,sizeof package);
        x.free=0;launch_task();run_task();                      /* attempt 1: no room on the backup volume */
        for(unsigned a=2;a<=3;a++){reboot_task(42);idle_boot(false);assert(sim.spawns==1);run_task();}
        assert(files[BR_ATTEMPTS].data[0]==3&&rw_result(&task)==RW_FAILED);
        unsigned held=0;for(unsigned i=0;i<BR_MANIFEST;i++){assert(files[i].n>0);held+=(unsigned)files[i].n;}
        /* Nearly full: room for a new stage and the run's few small writes, not for the retained set as well. */
        assert(held>2048);x.data_cap=data_bytes()+2048;   /* the retained bytes must go for a stage of the same size to fit */
        x.free=1000;if(fails)x.fail_unlink=74;
        reboot_task(42);x.released=0;idle_boot(false);
        assert(!sim.spawns&&files[BR_ATTEMPTS].data[0]==3&&files[BR_DEST+BR_MANIFEST].n==2);   /* capped: no worker, old backup as it was */
        if(fails){
            assert(!x.released&&files[BR_AUDIO].n>0);x.fail_unlink=0;   /* an unlink that fails: tried again at the next capped start */
            reboot_task(42);idle_boot(false);assert(!sim.spawns);
        }
        for(unsigned i=0;i<BR_MANIFEST;i++)assert(files[i].n<0);
        assert(x.released==BR_MANIFEST);
        reboot_task(42);idle_boot(false);assert(!sim.spawns&&x.released==BR_MANIFEST);   /* nothing left to release */
        /* The next confirmed update: staged in the room that was freed, retained, published. */
        reboot_task(42);assert(stage_written(package));
        view.record=RF_IDLE;cleanups=0;launch_task();assert(files[BR_ATTEMPTS].data[0]==3);   /* the capped fresh grant */
        run_task();assert(rw_result(&task)==RW_VERIFIED&&files[BR_ATTEMPTS].data[0]==0);
        x.data_cap=0;
    }
    /* Without the release that stage would not have fitted. */
    ready_fixture();{unsigned held=0;for(unsigned i=0;i<BR_MANIFEST;i++)held+=(unsigned)files[RS_STAGE+i].n;
    File package[BR_MANIFEST];memcpy(package,files+RS_STAGE,sizeof package);launch_task();run_task();assert(rw_result(&task)==RW_VERIFIED);
    for(unsigned i=0;i<BR_MANIFEST;i++)pair(i,i);   /* a retained set left in place */
    x.data_cap=data_bytes()+held/2;assert(!stage_written(package));x.data_cap=0;}
    /* A counter that can't be read is no cap: nothing is released. */
    for(unsigned kind=0;kind<2;kind++){
        ready_fixture();pair(BR_ATTEMPTS,3);for(unsigned i=0;i<BR_MANIFEST;i++)pair(i,i);
        if(kind)x.fail_counter_read=true;else x.lose_size=BR_ATTEMPTS+1;
        reboot_task(42);x.released=0;idle_boot(false);
        assert(!sim.spawns&&!x.released);for(unsigned i=0;i<BR_MANIFEST;i++)assert(files[i].n==2);
        x.fail_counter_read=false;x.lose_size=0;
    }
    puts("PASS cap: the capped start releases the retained set, so the next update's stage fits a nearly full data volume");
}
/* Room before the manifest goes. Blocks of 4096: every new member takes 4 (12,400 or 12,600 bytes), the old ones are in the
 * directory (2 bytes) or take 4 as well. One member is written after the file it replaces is erased, two blocks stay free. */
static void space_tests(void){
    for(unsigned big=0;big<=1;big++){
        unsigned enough=(big?0:7*4)+RS_SPARE;
        for(int d=-1;d<=0;d++){
            ready_fixture();if(big)for(unsigned i=0;i<BR_MANIFEST;i++)files[BR_DEST+i].n=12300;
            x.free=(uint32_t)((int)enough+d);File before=files[BR_DEST];
            launch_task();run_task();
            if(!d){assert(rw_result(&task)==RW_VERIFIED);continue;}
            assert(rw_result(&task)==RW_FAILED&&!disk.first_error&&files[BR_DEST+BR_MANIFEST].n==2);
            assert(!memcmp(&before,&files[BR_DEST],sizeof before));ordinary_update();
            /* The next start finds room: the retained files are still there. */
            x.free=enough;second_boot();run_task();assert(rw_result(&task)==RW_VERIFIED);
        }
    }
    /* A volume that reports no usable block size is an error, not a small one. */
    static const BRPackage none;
    ready_fixture();assert(rs_room(&disk,&none,0));
    /* Step by step, not as a sum: the first member must fit before the second one's old file is gone. */
    ready_fixture();x.free=3;files[BR_DEST].n=1;files[BR_DEST+1].n=12300;
    BRPackage p={0};p.member[0].bytes=p.member[1].bytes=12400;
    assert(!rs_room(&disk,&p,3)&&!disk.first_error);x.free=6;assert(rs_room(&disk,&p,3));
    /* 16,384 bytes need a fifth block for the list pointers. */
    ready_fixture();p.member[0].bytes=16384;x.free=6;assert(!rs_room(&disk,&p,1));x.free=7;assert(rs_room(&disk,&p,1));
    puts("PASS space: one block short stops with the old set whole, step by step, two to spare, list pointers counted");
}
static void worker_tests(void){
    ready_fixture();assert(!rw_launch(&task)&&!sim.spawns);
    ready_fixture();sim.spawn_error=1;confirm_boot();
    assert(rw_result(&task)==RW_FAILED&&boot.blocked);ordinary_update();
    ready_fixture();launch_task();run_task();
    assert(rw_result(&task)==RW_VERIFIED&&sim.renews>1&&sim.sleeps&&sim.releases==1);
    assert(files[BR_DEST+BR_MANIFEST].n==64&&files[BR_ATTEMPTS].data[0]==0);
    for(unsigned i=0;i<BR_MANIFEST;i++)assert(files[i].n<0);
    assert(lines.last.report==RW_CURRENT&&lines.last.copied==BR_MANIFEST&&lines.last.run_ms);
    assert(lines.last.result==RW_VERIFIED&&!lines.last.error&&lines.last.live_ms&&lines.last.live_ms<lines.last.enter_ms);
    assert(lines.last.enter_ms<lines.last.copied_ms&&lines.last.copied_ms<lines.last.published_ms&&lines.last.published_ms<=lines.last.run_ms);
    assert(last_enter.ok&&last_enter.room&&last_enter.whole&&last_enter.free_blocks==1000&&lines.last.statfs==9&&lines.last.statfs_ms==0&&lines.last.sleep_ms==sim.sleeps&&last_enter.live_ms==lines.last.live_ms&&lines.last.read_kb>lines.last.moved_kb/2&&lines.last.read_kb<lines.last.moved_kb&&lines.last.moved_kb>last_enter.moved_kb+last_enter.rest_kb-30);
    assert(admit()&&!admit());
    unsigned yields=sim.sleeps;
    File untouched[BR_COUNT];memcpy(untouched,files+BR_DEST,sizeof untouched);
    second_boot();run_task();
    assert(rw_result(&task)==RW_VERIFIED&&!memcmp(untouched,files+BR_DEST,sizeof untouched)&&!lines.last.copied);
    assert(admit());
    /* A digest failure on an existing published member must not be treated
     * as an absent member to overwrite with an identical retained one. */
    ready_fixture();launch_task();run_task();
    for(unsigned i=0;i<BR_MANIFEST;i++)files[i]=files[BR_DEST+i];
    second_boot();sim.fail_audio_hash=true;
    unsigned before=x.moves;
    run_task();
    assert(sim.audio_hash_failed);
    assert(rw_result(&task)==RW_FAILED&&x.moves==before);ordinary_update();
    for(unsigned i=1;i<=yields;i++){
        ready_fixture();launch_task();sim.cancel_after=i;run_task();
        assert(rw_result(&task)==RW_CANCELLED&&sim.releases==1&&disk.fd<0);ordinary_update();
        if(files[BR_DEST+BR_MANIFEST].n==2)
            for(unsigned m=0;m<BR_MANIFEST;m++)assert(files[BR_DEST+m].n==2);
        if(files[BR_DEST+BR_MANIFEST].n==64)
            for(unsigned m=0;m<BR_MANIFEST;m++)assert(files[BR_DEST+m].n==(m==BR_AP?12400:12600));
    }
    ready_fixture();launch_task();rw_cancel(&task);run_task();
    assert(rw_result(&task)==RW_CANCELLED&&!sim.renews);ordinary_update();
    ready_fixture();launch_task();sim.fail_renew=1;run_task();
    assert(rw_result(&task)==RW_FAILED&&!sim.releases);ordinary_update();
    ready_fixture();launch_task();sim.fail_renew=2;run_task();
    assert(rw_result(&task)==RW_FAILED&&sim.releases==1);ordinary_update();
    ready_fixture();launch_task();sim.release_error=1;run_task();
    assert(rw_result(&task)==RW_FAILED&&sim.releases==1);ordinary_update();
    ready_fixture();launch_task();sim.can_run=false;run_task();
    assert(rw_result(&task)==RW_FAILED);ordinary_update();
    ready_fixture();launch_task();sim.stop_at_yield=true;run_task();
    assert(sim.sleeps==1&&sim.releases==1&&rw_result(&task)==RW_FAILED);
    sim.can_run=true;assert(!rw_launch(&task));ordinary_update();
    ready_fixture();launch_task();sim.now+=RW_LIMIT_MS;run_task();
    assert(rw_result(&task)==RW_EXPIRED);ordinary_update();
    ready_fixture();launch_task();x.fail_retire=74;run_task();
    assert(rw_result(&task)==RW_FAILED&&files[BR_ATTEMPTS].data[0]==1);ordinary_update();
    ready_fixture();launch_task();x.fail_sync=74;run_task();
    assert(rw_result(&task)==RW_FAILED&&disk.first_error==74&&disk.fd<0&&lines.last.report==RW_INCOMPLETE);ordinary_update();
    ready_fixture();launch_task();live.data[9]^=1;run_task();
    assert(rw_result(&task)==RW_FAILED&&files[BR_DEST+BR_MANIFEST].n==2);ordinary_update();
    printf("PASS worker: real publication, %u yield cancellations, spawn/wake/expiry/fault failures, one admission\n",yields);
}
#include "launcher.h"
#include <sched.h>
#include <time.h>
static struct {
    unsigned step,fail,destroyed,created,named;
    bool use_thread;
    pthread_t thread;
} launcher;
static int step(unsigned expected){
    assert(++launcher.step==expected);
    return launcher.fail==expected?-1:0;
}
static int init_attr(void *ctx){(void)ctx;return step(1);}
static int set_stack(void *ctx,unsigned value){(void)ctx;assert(value==32768);return step(2);}
static int detach(void *ctx){(void)ctx;return step(3);}
static int explicit_sched(void *ctx){(void)ctx;return step(4);}
static int set_priority(void *ctx,unsigned value){(void)ctx;assert(value==80);return step(5);}
static int create_thread(void *ctx,void *(*entry)(void *),void *arg){
    (void)ctx;
    if(step(6))return -1;
    launcher.created++;
    assert(rw_result(&task)==RW_RUNNING);
    tasks.slots[tasks.worker]=entry;
    assert(transfer_busy());
    /* Normal host attributes and join in the harness only. Target scheduling
     * parameters are checked at the callback boundary, not used on the Mac. */
    if(launcher.use_thread)return pthread_create(&launcher.thread,NULL,entry,arg);
    entry(arg);
    assert(transfer_busy()); /* outer function returned, record not released */
    tasks.slots[tasks.worker]=NULL;return 0;
}
static int destroy_attr(void *ctx){
    (void)ctx;launcher.destroyed++;return launcher.fail==7?-1:0;
}
static int set_name(void *ctx){
    (void)ctx;launcher.named++;return launcher.fail==8?-1:0;
}
static const RLThreadOps thread_ops={init_attr,set_stack,detach,explicit_sched,set_priority,create_thread,destroy_attr,set_name};
static RLThread thread;
static bool thread_spawn(void *ctx,unsigned stack,unsigned priority,RWEntry entry,void *arg){
    (void)ctx;
    return rl_start(&thread,&thread_ops,NULL,stack,priority,entry,arg);
}
static void *try_control(void *out){
    bool *decisions=out;
    decisions[0]=rw_launch(&task);
    decisions[1]=admit();
    return NULL;
}
static void outside_dispatcher(void){
    bool decisions[2]={true,true};pthread_t other;
    assert(!pthread_create(&other,NULL,try_control,decisions));
    assert(!pthread_join(other,NULL));
    assert(!decisions[0]&&!decisions[1]);
}
static void launcher_tests(void){
    /* Stop at the handoff boundary with a real reservation and retained inputs. */
    ready_fixture();assert(rs_reserve(&disk,true)&&rs_retain(&disk));
    outside_dispatcher();
    assert(!sim.spawns&&disk.reserved);
    view.busy[RF_ACTIVE]=1;assert(!rw_launch(&task)&&disk.reserved);
    view.busy[RF_ACTIVE]=0;
    assert(rw_launch(&task));run_task();
    assert(rw_result(&task)==RW_VERIFIED);
    outside_dispatcher();
    view.busy[RF_ACTIVE]=1;assert(!admit());
    view.busy[RF_ACTIVE]=0;assert(admit()&&!admit());
    RWOps threaded=ops;threaded.spawn=thread_spawn;
    for(unsigned fail=0;fail<=8;fail++){
        ready_fixture();memset(&launcher,0,sizeof launcher);
        launcher.fail=fail;launcher.use_thread=fail==0;
        task.ops=&threaded;
        confirm_boot();
        if(fail==0){
            /* Polling neither blocks the dispatcher nor claims a second attempt. */
            assert(!rw_launch(&task));
            assert(!pthread_join(launcher.thread,NULL));
            tasks.slots[tasks.worker]=NULL;
        }
        assert(!transfer_busy());
        assert(launcher.destroyed==(fail!=1));
        if(fail>0&&fail<=6){
            assert(!launcher.created&&rw_result(&task)==RW_FAILED);ordinary_update();
        }else{
            assert(launcher.created==1&&launcher.named==1);
            assert(rw_result(&task)==RW_VERIFIED&&!rw_launch(&task));
            assert(thread.cleanup_error==(fail==7?-1:0)&&thread.name_error==(fail==8?-1:0));
        }
    }
    puts("PASS launcher: app-only start and admission, attribute and creation errors, post-create ownership, separate host thread");
}
static void stop_before_unlink(void){
    at_unlink=NULL;rw_cancel(&task);
}
/* What is on the flash when the new manifest appears, the wake vote, and the counter's own guard. */
static void publish_tests(void){
    /* A repair of three damaged members keeps the other four where they are. An earlier sync may have failed and left their
     * right bytes in a cache only, so each one is synced again before the new manifest names it. */
    reinstall();for(unsigned i=4;i<BR_MANIFEST;i++)files[BR_DEST+i].data[40]^=1;
    x.existing=0;run_task();
    assert(rw_result(&task)==RW_VERIFIED&&lines.last.copied==3&&x.existing_then==0xf);
    /* A manifest that went bad on its way to the flash is found in its temporary: it never gets the name the installer reads. */
    ready_fixture();launch_task();x.tear_manifest=true;run_task();
    assert(!x.tear_manifest&&rw_result(&task)==RW_FAILED&&files[BR_DEST+BR_MANIFEST].n<0);
    second_boot();run_task();assert(rw_result(&task)==RW_VERIFIED&&files[BR_DEST+BR_MANIFEST].n==64);
    /* The wake vote ends by itself: slow work renews it before that, also between two yields. */
    ready_fixture();launch_task();sim.slow=400;run_task();
    assert(rw_result(&task)==RW_VERIFIED&&sim.gap>400&&sim.gap<=RW_WAKE_MS);
    /* The worker writes the counter's 0 only with both records in place, whatever the core asks for. */
    const uint8_t zero[2]={0,255};unsigned changed_before=x.changes;
    task.core.copies=1;assert(task.io.put(&task,BR_ATTEMPTS_TMP,0,zero,2)==-1&&x.changes==changed_before);
    task.core.copies=3;assert(task.io.put(&task,BR_ATTEMPTS_TMP,0,zero,2)==2&&rs_sync(&disk,BR_ATTEMPTS_TMP));
    puts("PASS publication: kept members synced before the manifest, a torn manifest never published, the vote never lapses in slow work, the counter's guard");
}
static void review_cases(void){
    unsigned errors=0;
#define EXPECT(x) do{if(!(x)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);errors++;}}while(0)
    ready_fixture();launch_task();x.tear_record=true;run_task();
    EXPECT(!x.tear_record&&rw_result(&task)==RW_FAILED&&files[BR_DEST+BR_MANIFEST].n==2);
    ready_fixture();launch_task();x.change_clear=true;run_task();
    EXPECT(rw_result(&task)==RW_FAILED&&files[BR_ATTEMPTS].data[0]==1);
    ready_fixture();launch_task();x.lose_ota=true;run_task();
    EXPECT(!x.fs_type[RS_OTA]&&rw_result(&task)==RW_FAILED&&files[BR_AUDIO].n>0);
    boot_fixture(false);stage(0);idle_boot(true);rf_poll(&boot);
    EXPECT(cleanups==1&&!x.changes&&!starts&&files[RS_STAGE].n<0);
    ready_fixture();launch_task();at_unlink=stop_before_unlink;run_task();
    EXPECT(!at_unlink&&rw_result(&task)==RW_CANCELLED&&files[BR_DEST+BR_MANIFEST].n==2);
    ready_fixture();pair(BR_AUDIO,1);files[RS_STAGE+BR_VAD].n=-1;confirm_boot();
    EXPECT(boot.blocked&&!disk.reserved&&!rw_launch(&task)&&sim.spawns==0);
    assert(!errors);
    puts("PASS review: corrupt temporary, substituted count, lost mount, absent readiness, cancelled unlink, stale reservation");
#undef EXPECT
}
/* The lookup fixtures express the old observation failure, never the decision.
 * Replacing the lock does not itself reinitialize the service. */
static RWTask *observed_block(unsigned foreign,unsigned timers,bool replacement_owner){
    if(replacement_owner)return replacement;
    if(foreign<64||(timers&&timers<=512))return slot;
    return NULL;
}
static void slow_return(void){
    at_write=NULL;
    assert(disk.fd>=0&&rw_result(&task)==RW_RUNNING);
    assert(sim.now>=299000&&sim.now<=478000);
    sim.now=478000;assert(rw_report(&task)==RW_WRITING);
    sim.now=601000;assert(rw_report(&task)==RW_WRITING);   /* five minutes: still inside the window's ceiling */
    sim.now=661000;
    assert(rw_report(&task)==RW_STALLED&&transfer_busy()&&!admit());
    assert(rw_status(NULL,walk,NULL)==RW_WRITING);
    sim.now=662000; /* write_fd finishes and the checked close follows */
}
static void reinit_tests(void){
    static RWTask next;
    static RSStore next_disk;
    RFState next_flow;
    const uint8_t build[32]={42};
    ready_fixture();launch_task();
    assert(!rw_service_init(&slot,&next,&disk,&ops,NULL,&table,build));
    assert(slot==&task&&disk.attempted&&rw_result(slot)==RW_RUNNING);
    run_task();
    assert(!rw_service_init(&slot,&task,&disk,&ops,NULL,&table,build));
    assert(rw_result(slot)==RW_VERIFIED&&disk.attempted&&sim.spawns==1);
    for(unsigned during=0;during<=1;during++){
        ready_fixture();launch_task();rw_cancel(&task);
        if(!during)run_task();
        /* The new owner and store have no first owner's volatile flags. */
        slot=NULL;rs_init(&next_disk,&api,NULL);
        assert(rw_service_init(&slot,&next,&next_disk,&ops,&next,&table,build));
        rf_new_boot(&next_flow,&integration,slot,&next_disk);
        rf_after_idle_init(&next_flow);
        if(during){
            assert(transfer_busy()&&sim.spawns==1&&!next_disk.attempted);
            assert(files[BR_ATTEMPTS].data[0]==1);
            run_task();
        }else{
            assert(sim.spawns==2&&files[BR_ATTEMPTS].data[0]==2);
            assert(transfer_busy());run_task();
        }
        rf_poll(&next_flow);rf_after_idle_init(&next_flow);
        assert(sim.spawns==(during?1u:2u));
    }
    puts("PASS re-init: keep reachable result, exclude overlap, re-read durable budget for new owner");
}
static void table_tests(void){
    const unsigned missing[][3]={{64,0,0},{65,513,0},{0,0,1}};
    for(unsigned i=0;i<3;i++){
        ready_fixture();assert(!transfer_busy());
        launch_task();
        RWTask *original=slot;
        if(i==2){
            /* A new lock alone has no block. Only a new service init may bind one. */
            slot=replacement;
        }
        RWTask *seen=observed_block(missing[i][0],missing[i][1],missing[i][2]);
        assert(!seen&&rw_status(seen,walk,NULL)==RW_WRITING);
        unsigned before=busy_replies;
        assert(transfer_busy()&&busy_replies==before+1&&!admit());
        tasks.slots[tasks.worker]=NULL;tasks.count=2048;tasks.worker=2047;
        tasks.slots[128]=other_entry;tasks.slots[tasks.worker]=sim.entry;
        assert(transfer_busy()&&tasks.visits==3);
        sim.entry(sim.arg);
        assert(rw_result(original)==RW_VERIFIED&&transfer_busy()&&!admit());
        tasks.slots[tasks.worker]=NULL;
        assert(!transfer_busy()&&rw_status(seen,walk,NULL)==RW_UNKNOWN);
        ordinary_update();
        if(i==2){
            rf_after_idle_init(&boot);rf_poll(&boot);
            assert(!replacement&&sim.spawns==1);
        }
    }
    ready_fixture();sim.now=299000;launch_task();at_write=slow_return;
    unsigned closed=x.closes;run_task();
    assert(!at_write&&disk.fd<0&&x.closes>closed&&!transfer_busy());
    ordinary_update();
    ready_fixture();sim.spawn_error=1;confirm_boot();
    assert(!transfer_busy()&&rw_result(&task)==RW_FAILED);ordinary_update();

    /* No call to the worker, even across a wrap. The reader detects expiry.
     * Restart discards the task table and the unreachable report is unknown. */
    ready_fixture();sim.now=UINT32_MAX-100;launch_task();sim.now+=179999;
    assert(rw_status(slot,walk,NULL)==RW_WRITING);
    sim.now++;assert(rw_status(slot,walk,NULL)==RW_STALLED&&transfer_busy());
    sim.now+=600000;assert(transfer_busy()&&!admit());
    reboot_task(42);assert(!transfer_busy()&&rw_status(NULL,walk,NULL)==RW_UNKNOWN);
    ordinary_update();

    /* A separate matching task prevents launching despite a fresh, idle block. */
    ready_fixture();assert(rs_reserve(&disk,true));
    tasks.slots[12]=rw_worker_entry;
    assert(!rw_launch(&task)&&!sim.spawns&&disk.reserved);
    tasks.slots[12]=NULL;slot=NULL;
    assert(!rw_launch(&task)&&!sim.spawns);
    ready_fixture();copying=true;idle_boot(false);rf_poll(&boot);
    assert(!sim.spawns&&!disk.attempted&&!x.changes&&!files[BR_ATTEMPTS].data[0]);
    assert(boot.waiting&&!boot.consumed);
    copying=false;rf_poll(&boot);rf_poll(&boot);
    assert(sim.spawns==1&&files[BR_ATTEMPTS].data[0]==1);run_task();
    ready_fixture();change_at_cleanup=true;confirm_boot();
    assert(cleanups==1&&boot.blocked&&!disk.reserved&&!sim.spawns);
    ready_fixture();copying=true;confirm_boot();view.pending_reply=5;
    copying=false;rf_poll(&boot);view.pending_reply=0;rf_poll(&boot);
    assert(boot.blocked&&!disk.reserved&&!sim.spawns&&files[BR_ATTEMPTS].data[0]==1);
    /* Site A must not sacrifice the stage to a copy. A restart discards
     * the volatile reservation but not the spent count or retained bytes. */
    unsigned failures=0;
    for(unsigned restart=0;restart<=1;restart++){
        ready_fixture();copying=true;
        File stage_before[BR_MANIFEST],backup_before[BR_COUNT];
        memcpy(stage_before,files+RS_STAGE,sizeof stage_before);
        memcpy(backup_before,files+BR_DEST,sizeof backup_before);
        confirm_boot();unsigned changes=x.changes;
        rf_poll(&boot);rf_poll(&boot);
        assert(cleanups==1&&!sim.spawns&&boot.waiting&&x.changes==changes);
        assert(!memcmp(backup_before,files+BR_DEST,sizeof backup_before));
        if(!disk.reserved||files[BR_ATTEMPTS].data[0]!=1||
           memcmp(stage_before,files,sizeof stage_before)){
            fprintf(stderr,"FAIL confirm during copy (%s): stage or attempt missing\n",
                    restart?"restart":"same boot");
            failures++;
        }
        for(unsigned i=0;i<BR_MANIFEST;i++)assert(files[RS_STAGE+i].n<0);
        if(restart){reboot_task(42);idle_boot(false);}
        copying=false;rf_poll(&boot);rf_poll(&boot);
        if(sim.spawns!=1||files[BR_ATTEMPTS].data[0]!=(restart?2:1)){
            fprintf(stderr,"FAIL copy resumed on wrong attempt (restart=%u)\n",restart);
            failures++;
        }
        if(sim.spawns){
            run_task();
            if(rw_result(&task)!=RW_VERIFIED){
                fprintf(stderr,"FAIL no verified publication after copy (restart=%u)\n",restart);
                failures++;
            }
        }
    }
    assert(!failures);
    puts("PASS task table: unreachable owners, growth, slow return, teardown, spawn failure, restart, wrap, copy-first retry");
}
int main(void){table_tests();reinit_tests();storage_tests();flow_tests();replacement_tests();way_out_tests();worker_tests();publish_tests();window_tests();live_tests();receipt_tests();attempt_tests();late_tests();cap_tests();space_tests();lost_volume_tests();interrupted_handoffs();launcher_tests();review_cases();return 0;}
