/* .22 storage over an RSVfs (on the target: target_io.c). Q1 and CHECK-Q1: unlink/rename to an absent
 * target commit the namespace. VFS rename-over-existing and O_TRUNC do not
 * have the semantics needed here. Only the current writer may own these names. */
#include "storage.h"
#include <string.h>

#define DATA "/mnt/nand_data/"
#define OTA  "/mnt/nand_ota/"
#define MEMBER_NAMES(prefix) prefix "nuttx_audio.bin", prefix "nuttx_ap.bin", \
    prefix "nuttx_bth.bin", prefix "nuttx_apc1.bin", prefix "nuttx_ota.bin", \
    prefix "smf.json", prefix "pil_algo_vad_demo.dll"
static const char *const paths[RS_FILES]={
    [BR_AUDIO]=MEMBER_NAMES(RS_RETAINED_DIR "/"),
    [BR_DEST]=MEMBER_NAMES(OTA), OTA "OtaFileInfo.json",
    [BR_TEMP]=OTA ".br-manifest.tmp",
    [BR_RECORD]=DATA "turbo_br.record", OTA ".br-record",
    [BR_RECORD_TMP]=DATA "turbo_br.record.tmp", OTA ".br-record.tmp",
    [BR_PUBLISHED]=OTA ".br-published",
    [BR_PUBLISH_TMP]=OTA ".br-published.tmp",
    [BR_ATTEMPTS]=DATA "turbo_br.attempts",
    [BR_ATTEMPTS_TMP]=DATA "turbo_br.attempts.tmp",
    [RS_STAGE]=MEMBER_NAMES(DATA "ota/")
};
const char *rs_path(unsigned i){return i<RS_FILES?paths[i]:NULL;}
static unsigned volume(unsigned i){
    return (i>=BR_DEST&&i<=BR_TEMP)||i==BR_RECORD+1||i==BR_RECORD_TMP+1||
           i==BR_PUBLISHED||i==BR_PUBLISH_TMP?RS_OTA:RS_DATA;
}
void rs_init(RSStore *s,const RSVfs *ops,void *ctx){
    *s=(RSStore){.ops=ops,.ctx=ctx,.fd=-1,.rfd=-1};
}
static bool stop(RSStore *s,int error){
    if(!s->first_error)s->first_error=error<0?(unsigned)(-error):RS_IO;
    return false;
}
static bool check(RSStore *s,unsigned bytes){
    return !s->first_error&&(!s->checkpoint||s->checkpoint(s->checkpoint_ctx,bytes));
}
/* Stock's statfs walks the whole volume to count its blocks, so it is asked once before each group of operations: the
 * reservation, the worker's start, the manifest's removal, its publication, the retirement and the worker's end. In between
 * a volume that went away shows as an error, never as a missing file: size's contract (RSVfs). */
static bool mounted(RSStore *s,unsigned vol){
    RSVolume v;memset(&v,0,sizeof v);
    if(!check(s,0))return false;
    uint32_t from=s->clock?s->clock(s->checkpoint_ctx):0;
    int rc=s->ops->mount(s->ctx,vol,&v);
    if(s->clock){s->mount_ms+=s->clock(s->checkpoint_ctx)-from;s->mounts++;}
    if(rc||v.type!=RS_LITTLEFS)return stop(s,rc);
    if(vol==RS_OTA)s->backup=v;
    return check(s,0); /* cancellation can occur during a VFS call */
}
bool rs_mounted(RSStore *s){return mounted(s,RS_DATA)&&mounted(s,RS_OTA);}
static bool usable(RSStore *s,unsigned i){return rs_path(i)&&check(s,0);}
int rs_size(RSStore *s,unsigned i){
    if(!usable(s,i))return -1;
    int n=s->ops->size(s->ctx,paths[i]);
    if(n<0&&n!=BR_ABSENT){stop(s,n);return -1;}
    if(s->watching&&i==s->watch&&n!=(int)s->written){stop(s,-RS_IO);return -1;}
    return n;
}
static bool close_read(RSStore *s){
    if(s->rfd>=0){
        int fd=s->rfd;s->rfd=-1;
        int rc=s->ops->close(s->ctx,fd);
        if(rc)stop(s,rc);
    }
    return !s->first_error;
}
/* Before this file changes in any way. Another file's descriptor stays: a copy reads one file and writes the other. */
static bool no_reader(RSStore *s,unsigned i){return s->rfd<0||s->rfile!=i||close_read(s);}
static int read_some(RSStore *s,unsigned i,unsigned off,void *dst,unsigned n){
    if(s->rfd>=0&&s->rfile!=i&&!close_read(s))return -RS_IO;
    if(s->rfd<0){
        int fd=s->ops->open(s->ctx,paths[i]);
        if(fd<0)return fd;
        s->rfd=fd;s->rfile=i;s->rat=0;
    }
    int got=s->ops->read(s->ctx,s->rfd,off,dst,n,off!=s->rat);
    if(got>0){s->rat=off+(unsigned)got;s->moved+=(unsigned)got;s->got+=(unsigned)got;}
    return got;
}
int rs_get(RSStore *s,unsigned i,unsigned off,void *dst,unsigned n){
    if(!dst||!n||n>BR_MANIFEST_MAX||!usable(s,i))return -1;
    unsigned at=0;
    while(at<n){
        unsigned len=n-at>BR_CHUNK?BR_CHUNK:n-at;
        if(!check(s,len)||off>UINT32_MAX-at-len)return -1;
        int got=read_some(s,i,off+at,(uint8_t *)dst+at,len);
        if(got!=(int)len){stop(s,got);close_read(s);return -1;}
        at+=len;
    }
    /* The core may retry a missing record on the other volume. A short
     * or incorrect readback is not a missing record: no retry this boot. */
    if(s->watching&&s->watch==i){
        if(off>s->written||n>s->written-off){stop(s,-RS_IO);return -1;}
        for(unsigned k=0;k<n;k++){
            unsigned pos=off+k;
            uint8_t want=pos<s->header_bytes?s->header[pos]:s->suffix[pos-s->header_bytes];
            if(((uint8_t *)dst)[k]!=want){stop(s,-RS_IO);return -1;}
        }
        if(s->renamed&&off+n==s->written)s->watching=false;
    }
    return (int)n;
}
static bool close_fd(RSStore *s){
    if(s->fd>=0){
        int fd=s->fd;s->fd=-1;
        int rc=s->ops->close(s->ctx,fd);
        if(rc)stop(s,rc);
    }
    return !s->first_error;
}
bool rs_finish_io(RSStore *s){
    /* An unfinished writer is never success, even if close reports zero. */
    bool unfinished=s->fd>=0;
    bool closed=close_fd(s); /* retain a real close error before synthetic I/O */
    if(!close_read(s)||!closed)return false;
    return !unfinished||stop(s,-RS_IO);
}
static bool unlink_checked(RSStore *s,unsigned i,bool allow_absent){
    if(s->fd>=0||!usable(s,i)||!no_reader(s,i))return false;
    int rc=s->ops->unlink(s->ctx,paths[i]);
    if(rc&&!(allow_absent&&rc==BR_ABSENT))return stop(s,rc);
    if(rs_size(s,i)!=BR_ABSENT)return stop(s,-RS_IO);
    return true;
}
bool rs_erase(RSStore *s,unsigned i){
    if(i==BR_PUBLISHED)return unlink_checked(s,i,true);
    if(i<BR_DEST||i>BR_DEST+BR_MANIFEST)return false;
    if(i==BR_DEST+BR_MANIFEST){
        if(s->fd>=0||(!s->checked&&!rs_mounted(s)))return false; /* the sources are on the other volume */
        s->checked=false;
    }else if(rs_size(s,BR_DEST+BR_MANIFEST)!=BR_ABSENT)return false;
    return unlink_checked(s,i,true);
}
/* Blocks of a file this long: what littlefs takes for a new one, with the list pointers at the start of its blocks (under
 * 8 bytes a block); for an existing one the least it can hold, as small files may sit in the directory's own blocks. */
static uint32_t blocks_for(uint32_t bytes,uint32_t block){
    uint32_t n=bytes/block+(bytes%block!=0);
    return n*block-bytes<8*n?n+1:n;
}
static uint32_t blocks_of(uint32_t bytes,uint32_t block){return bytes<=block/8?0:bytes/block+(bytes%block!=0);}
bool rs_room(RSStore *s,const BRPackage *p,unsigned replaced){
    s->checked=false;
    if(!rs_mounted(s))return false;
    if(s->backup.block<512||s->backup.block>0x1000000)return stop(s,-RS_IO);
    uint32_t left=s->backup.free;
    for(unsigned i=0;i<BR_MANIFEST;i++)if(replaced&1u<<i){
        int old=rs_size(s,BR_DEST+i);
        if(old<0&&old!=BR_ABSENT)return false;
        if(old>0)left+=blocks_of((uint32_t)old,s->backup.block);
        uint32_t need=blocks_for(p->member[i].bytes,s->backup.block);
        if(left<need+RS_SPARE)return false;
        left-=need;
    }
    s->checked=true;
    return true;
}
static bool temporary(unsigned i){
    return i==BR_ATTEMPTS_TMP||i==BR_RECORD_TMP||i==BR_RECORD_TMP+1||
           i==BR_TEMP||i==BR_PUBLISH_TMP;
}
int rs_put(RSStore *s,unsigned i,unsigned off,const void *src,unsigned n){
    if(!src||!n||n>BR_MANIFEST_MAX||!usable(s,i))return -1;
    if(!off){
        if(s->fd>=0||s->watching)return -1;
        if(temporary(i)){
            int existing=rs_size(s,i);
            if(existing!=BR_ABSENT&&(existing<0||!unlink_checked(s,i,false)))return -1;
        }else if(i<BR_DEST||i>=BR_DEST+BR_MANIFEST||
                 rs_size(s,BR_DEST+BR_MANIFEST)!=BR_ABSENT||rs_size(s,i)!=BR_ABSENT)return -1;
        if(!check(s,0)||!no_reader(s,i))return -1;
        /* WRONLY|CREAT|EXCL on .22. Never truncate an existing temporary. */
        int fd=s->ops->create(s->ctx,paths[i],2u|4u|8u,0644);
        if(fd<0){stop(s,fd);return -1;}
        s->fd=fd;s->file=i;s->written=0;
        s->header_bytes=0;s->suffix=NULL;
        if(temporary(i)&&i!=BR_TEMP){
            if(n>sizeof s->header){stop(s,-RS_IO);close_fd(s);return -1;}
            s->header_bytes=n;
            memcpy(s->header,src,n);
        }
    }
    if(s->fd<0||s->file!=i||s->written!=off||off>UINT32_MAX-n)return -1;
    if(s->header_bytes&&off){
        if(s->suffix||off!=s->header_bytes){stop(s,-RS_IO);close_fd(s);return -1;}
        s->suffix=src;
    }
    for(unsigned at=0;at<n;){
        unsigned len=n-at>BR_CHUNK?BR_CHUNK:n-at;
        if(!check(s,len)){close_fd(s);return -1;}
        int wrote=s->ops->write(s->ctx,s->fd,(const uint8_t *)src+at,len);
        if(wrote!=(int)len){stop(s,wrote);close_fd(s);return -1;}
        s->written+=len;at+=len;s->moved+=len;
    }
    return (int)n;
}
bool rs_sync(RSStore *s,unsigned i){
    if(!usable(s,i)){close_fd(s);return false;}
    if(s->fd<0){
        if(i<BR_DEST||i>=BR_DEST+BR_MANIFEST||!no_reader(s,i))return false;
        int rc=s->ops->sync_existing(s->ctx,paths[i]);
        return rc==0||stop(s,rc);
    }
    if(i!=s->file)return false;
    int rc=s->ops->sync(s->ctx,s->fd);
    if(rc)stop(s,rc);
    if(!close_fd(s))return false;
    if(s->header_bytes){s->watch=i;s->watching=true;s->renamed=false;}
    return true;
}
static bool move_absent(RSStore *s,unsigned from,unsigned to,int n){
    if(n<=0||s->fd>=0||volume(from)!=volume(to)||rs_size(s,to)!=BR_ABSENT||!check(s,0)||!no_reader(s,from))return false;
    int rc=s->ops->rename(s->ctx,paths[from],paths[to]);
    if(rc)return stop(s,rc);
    if(s->watching&&s->watch==from){s->watch=to;s->renamed=true;}
    if(rs_size(s,to)!=n||rs_size(s,from)!=BR_ABSENT)return stop(s,-RS_IO);
    return true;
}
static bool counter_valid(const uint8_t a[2]){
    return a[0]<=3&&(a[0]^a[1])==255;
}
bool rs_replace(RSStore *s,unsigned from,unsigned to){
    /* Core has already verified record/manifest temporaries. Attempt files
     * need their own readback before removing the previous counter. */
    if(!((from==BR_TEMP&&to==BR_DEST+BR_MANIFEST)||
         (from==BR_RECORD_TMP&&to==BR_RECORD)||
         (from==BR_RECORD_TMP+1&&to==BR_RECORD+1)||
         (from==BR_PUBLISH_TMP&&to==BR_PUBLISHED)||
         (from==BR_ATTEMPTS_TMP&&to==BR_ATTEMPTS)))return false;
    if(s->fd>=0)return false;
    if(from==BR_TEMP?!mounted(s,RS_OTA):!s->watching||s->watch!=from)return false;
    int n=rs_size(s,from);
    if(n<=0)return false;
    if(from==BR_ATTEMPTS_TMP){
        uint8_t a[2];
        if(n!=2||rs_get(s,from,0,a,2)!=2||!counter_valid(a))return stop(s,-RS_IO);
    }
    int prior=rs_size(s,to);
    if(prior!=BR_ABSENT&&(prior<0||from==BR_TEMP||!unlink_checked(s,to,false)))return false;
    return move_absent(s,from,to,n);
}
/* Only after a clean canonical absence. A read failure is NOT a bad pair.
 * A completed move spends the stored count even if this boot then resets. */
static bool recover_counter(RSStore *s,bool fresh,uint8_t a[2]){
    int n=rs_size(s,BR_ATTEMPTS_TMP);
    if(n==BR_ABSENT)return fresh; /* caller starts with a zero count */
    if(n<0)return false;
    uint8_t tmp[2];
    if(n==2&&rs_get(s,BR_ATTEMPTS_TMP,0,tmp,2)!=2)return false;
    if(n!=2||!counter_valid(tmp)){
        if(!fresh){
            s->invalid_attempt_tmp=true;
            return false;
        }
        return unlink_checked(s,BR_ATTEMPTS_TMP,false);
    }
    /* Do not use rs_replace here: never remove a name that reappeared. */
    if(!move_absent(s,BR_ATTEMPTS_TMP,BR_ATTEMPTS,2)||
       rs_get(s,BR_ATTEMPTS,0,a,2)!=2)return false;
    return !memcmp(tmp,a,2)||stop(s,-RS_IO);
}
/* The seven retained files, by name. */
static bool drop_retained(RSStore *s){
    for(unsigned i=0;i<BR_MANIFEST;i++){
        int n=rs_size(s,i);
        if(n==BR_ABSENT)continue;
        if(n<0||!unlink_checked(s,i,false))return false;
    }
    return true;
}
static bool reserve(RSStore *s,bool fresh){
    if(s->attempted||s->transfer)return false;
    s->attempted=true;
    if(!mounted(s,RS_DATA))return false;
    int n=rs_size(s,BR_ATTEMPTS);
    uint8_t a[2]={0,255},verify[2];
    if(n==BR_ABSENT){
        if(!recover_counter(s,fresh,a))return false;
    }else{
        if(n<0)return false;
        /* Only a clean result can establish malformation. Never convert a
         * failed size/read into permission for a confirming attempt. */
        if(n==2&&rs_get(s,BR_ATTEMPTS,0,a,2)!=2)return false;
        if(n!=2||!counter_valid(a))a[0]=3;
    }
    s->fresh=fresh;
    if(a[0]==3){
        /* A single volatile grant on a durable fresh confirmation. No
         * reset of the budget; only successful publication clears it.
         * Capped otherwise: no worker runs before the next fresh confirm,
         * so the retained set (some 16 MB) has no use left and goes, in the
         * reservation's mount check. (No phone-sent repair is wired in this
         * build; one added later couldn't take files from retained copies
         * after the cap.) A counter that can't be read is no cap: the store's
         * error stops before this, and its sticky error would refuse the
         * unlinks anyway. */
        s->reserved=fresh;
        if(!fresh)(void)drop_retained(s);
        return s->reserved;
    }
    ++a[0];a[1]=(uint8_t)~a[0];
    s->reserved=rs_put(s,BR_ATTEMPTS_TMP,0,a,2)==2&&rs_sync(s,BR_ATTEMPTS_TMP)&&
           rs_get(s,BR_ATTEMPTS_TMP,0,verify,2)==2&&
           (!memcmp(a,verify,2)||stop(s,-RS_IO))&&
           rs_replace(s,BR_ATTEMPTS_TMP,BR_ATTEMPTS)&&
           rs_get(s,BR_ATTEMPTS,0,verify,2)==2&&(!memcmp(a,verify,2)||stop(s,-RS_IO));
    return s->reserved;
}
bool rs_reserve(RSStore *s,bool fresh){
    bool granted=reserve(s,fresh);
    if(!close_read(s))granted=s->reserved=false;
    return granted;
}
bool rs_retain(RSStore *s){
    if(!s->reserved||!s->fresh)return false;
    s->fresh=false; /* the same group as the reservation, in the same call of the app task: its mount check holds */
    /* Metadata only, no hash or copy on the dispatcher. Every input must
     * exist before the first old private name is removed. */
    int sizes[BR_MANIFEST];
    for(unsigned i=0;i<BR_MANIFEST;i++){
        sizes[i]=rs_size(s,RS_STAGE+i);
        if(sizes[i]<=0)return false;
    }
    int rc=s->ops->prepare_retained_dir(s->ctx);
    if(rc)return stop(s,rc);
    for(unsigned i=0;i<BR_MANIFEST;i++){
        int n=rs_size(s,i);
        if(n!=BR_ABSENT&&(n<0||!unlink_checked(s,i,false)))return false;
        if(!move_absent(s,RS_STAGE+i,i,sizes[i]))return false;
    }
    return true;
}

/* Only after verified publication, both records and the receipt. Leave
 * the empty private directory for reuse; never enumerate arbitrary files. */
bool rs_retire(RSStore *s){
    if(!rs_mounted(s))return false; /* the published set must still be there before its sources go */
    return drop_retained(s);
}
