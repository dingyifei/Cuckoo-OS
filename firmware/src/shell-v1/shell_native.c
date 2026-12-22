/* The glasses shell's stock side, Tier A (SPEC-A section 6): the message, the gate, the job queue and the shell_io_*
 * functions of shell_core.h. Nothing runs at boot or when a phone connects: the first OPEN makes the state (kept in the
 * lock's heap state, as the flash dump's is), and without it the tick returns at once.
 *
 * Read only. Files are opened with re_open(path, SH_READ) and read with re_read; folders are listed with stock's opendir;
 * modes and sizes come from re_lstat, volumes from statfs. One fixed word is loaded (TSH_PEEK_CHIP_ID). No write, remove,
 * rename, mkdir, sync, mount or ioctl entry is called, and tests/shell_readonly_test.py and tests/shell_image_test.py check
 * the built module for it. */
#include "shell_core.h"
#include "shell_native.h"
#include "../dump-v1/dump_core.h"            /* TDDState: is a flash copy open (as recovery-v1/hooks.c copy_active reads it) */
#include "../recovery-v1/refresh.h"          /* br_copy_question, br_refresh_status, br_update_busy */
#include "../recovery-v1/backup_refresh.h"   /* br_receipt_fits */
#include "../diagnostics-v1/native_light.h"  /* td_stock_light: the LVGL heap words, the status's own reader */
#include <string.h>
#ifndef TMG4_INPUT_SHA_BYTES
#define TMG4_INPUT_SHA_BYTES {0}
#endif
static const uint8_t build_id[32]=TMG4_INPUT_SHA_BYTES;   /* the running build's identity (build.py stamp_text) */
enum {SH_READ=1,SH_NOENT=2,SH_INTR=4,STAT_WORDS=40};       /* NuttX O_RDONLY, ENOENT, EINTR; more than stock's struct stat */
/* ---- stock, all already bound in link.ld ---- */
extern void *nav_monitors(void),*nav_link(void *),*fm_system(void *);
extern int nav_connection(unsigned);
extern unsigned tgr_ota_status(void *);
extern bool nav_bonded(void *);
extern void *stream_memalign(size_t,size_t),stream_free(void *);
extern uint32_t stream_tick(void),tap_random(void);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
extern int stock_ctl_post(void (*)(uint8_t,void *),uint8_t,void *,int,uint8_t);
extern int tdp_rnlink_send(unsigned,const uint8_t *,unsigned,void *);
extern int re_open(const char *,int,...),re_close(int),re_read(int,void *,unsigned),re_lstat(const char *,void *),*tap_fs_errno(void);
extern long long re_seek(int,long long,int);
extern void *stock_opendir(const char *),*stock_readdir(void *);
extern int stock_closedir(void *),tap_fs_statfs(const char *,void *);
extern int64_t pmu_rtc_epoch(void);
extern int td_gettid(void);
/* lock-v1/lock_native.c */
extern bool lock_native_open(void);
extern void *lock_dump_any(void),**lock_shell_slot(void);
/* ---------------------------------------------------------------- messages and the clock, UI thread */
bool shell_native_message(const uint8_t *data,unsigned bytes){
 uint8_t raw[TSH_RAW];if(!tsq_uncarrier(data,bytes,raw))return false;
 void **slot=lock_shell_slot();if(!slot)return true;   /* no lock state yet: dropped, as the dump drops it */
 TSHState *s=*slot;(void)shell_request(&s,raw);
 if(s!=*slot)__atomic_store_n(slot,s,__ATOMIC_RELEASE);   /* made once, never freed */
 return true;
}
void shell_native_tick(void *state){shell_tick(state);}
static bool connected(void *l){return nav_bonded(l)&&nav_connection(TIO_STOCK_LINK_CONNECTED);}
/* SPEC-A section 6: linked (bonded and connected, then no update), the PIN lock, the uptime, the refresh worker, the flash
 * copy. The order fixes which result a refused request gets. Battery and temperature are not checked. */
unsigned shell_io_gate(void){
 void *m=nav_monitors(),*l=m?nav_link(m):NULL,*sys=m?fm_system(m):NULL;
 if(!l||!sys||!connected(l))return TSH_R_BLOCKED;
 if(tgr_ota_status(sys)!=0)return TSH_R_UPDATE;
 if(!lock_native_open())return TSH_R_LOCKED;
 if(stream_tick()<TSH_EARLY_MS)return TSH_R_EARLY;
 if(br_copy_question())return TSH_R_REFRESH;   /* the worker is in the task table: its files are its own */
 const TDDState *d=lock_dump_any();
 if(d&&(d->session||__atomic_load_n(&d->open,__ATOMIC_ACQUIRE)))return TSH_R_COPY;
 return TSH_R_OK;
}
/* The install check (SPEC-A 6, PLAN 4.3): asked by shell_core.c admit() after this gate passed, at OPEN and RUN only, never
 * by the tick: its last step reads stock's boot record, which writes two stock log lines per read (refresh.h). */
bool shell_io_install_busy(void){return br_update_busy();}
uint32_t shell_io_refresh(void){return br_refresh_status();}
bool shell_io_lvgl(uint32_t *used,uint32_t *peak){
 TDDiagnostics *d=stream_memalign(8,sizeof *d);if(!d)return false;
 td_init(d,TD_BUILD_TMG6);TDLightOwner owner={td_gettid()};td_stock_light(&owner,d);
 bool ok=(d->valid>>TD_LV_USED&1u)&&(d->valid>>TD_LV_PEAK&1u);*used=d->values[TD_LV_USED];*peak=d->values[TD_LV_PEAK];
 stream_free(d);return ok;
}
uint32_t shell_io_ms(void){return stream_tick();}
uint32_t shell_io_random(void){return tap_random();}
void *shell_io_alloc(size_t bytes){return stream_memalign(8,bytes);}
void shell_io_send(const uint8_t *p,size_t n){(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,p,(unsigned)n,NULL);}
void shell_io_note(unsigned op,unsigned cmd,unsigned result,uint32_t us,unsigned bytes){
 native_log(1,0,0,0,"[TSH] op=%u cmd=%u res=%u us=%u bytes=%u",op,cmd,result,(unsigned)us,bytes);
}
/* ---------------------------------------------------------------- the job, rnlink's control thread */
static void job_entry(uint8_t code,void *arg){(void)code;const TSHJob *j=arg;shell_job(j?j->state:NULL,j);}
bool shell_io_post(const TSHJob *j){
 TSHJob *copy=stream_memalign(8,sizeof *copy);if(!copy)return false;*copy=*j;
 if(!stock_ctl_post(job_entry,0,copy,(int)sizeof *copy,0))return true;   /* that thread frees the copy after the call */
 stream_free(copy);return false;
}
/* ---------------------------------------------------------------- reads */
int shell_io_open(const char *path){return re_open(path,SH_READ);}
int shell_io_read(int fd,void *p,unsigned n){
 for(unsigned i=0;i<3;i++){int k=re_read(fd,p,n);if(k>=0||*tap_fs_errno()!=SH_INTR)return k<0?-1:k;}
 return -1;
}
bool shell_io_seek(int fd,uint32_t offset){return re_seek(fd,(long long)offset,0)==(long long)offset;}
void shell_io_close(int fd){(void)re_close(fd);}
int shell_io_lstat(const char *path,uint32_t *mode,uint32_t *bytes){
 uint32_t st[STAT_WORDS];memset(st,0,sizeof st);   /* mode at +8, a 64-bit size at +32 (recovery-v1/target_io.c) */
 if(re_lstat(path,st))return *tap_fs_errno()==SH_NOENT?-2:-1;
 *mode=st[2];*bytes=st[9]?0xffffffffu:st[8];return 0;
}
void *shell_io_dir(const char *path){return stock_opendir(path);}
const char *shell_io_dir_next(void *d){const uint8_t *e=stock_readdir(d);return e?(const char *)e+TIO_STOCK_DIRENT_NAME:NULL;}
void shell_io_dir_end(void *d){(void)stock_closedir(d);}
bool shell_io_volume(const char *path,uint32_t out[3]){
 uint32_t w[16];memset(w,0,sizeof w);   /* block size +8, then 64-bit counts: blocks +16, free +24 (dump_io_volume) */
 if(tap_fs_statfs(path,w)||!w[2])return false;
 out[0]=w[2];out[1]=w[4];out[2]=w[6];return true;
}
/* peek32: the only address, a compile-time constant; the phone's number only selects it (shell_core.c run). */
uint32_t shell_io_chip_id(void){return *(const volatile uint32_t *)(uintptr_t)TSH_PEEK_CHIP_ID;}
uint32_t shell_io_epoch(void){int64_t t=pmu_rtc_epoch();return t>0&&t<=(int64_t)0xffffffffu?(uint32_t)t:0;}
const uint8_t *shell_io_build(void){return build_id;}
const char *shell_io_stock(void){
#if TD_STOCK_10722
 return "1.0.7.22";
#elif TD_STOCK_10611
 return "1.0.6.11";
#else
 return "other";
#endif
}
const char *shell_io_label(void){
#ifdef TIO_RELEASE_LABEL
 return TIO_RELEASE_LABEL;
#else
 return "release";   /* only without build.py, which always defines the label: a host test */
#endif
}
bool shell_io_receipt(const uint8_t *data,unsigned bytes,BRPackage *out){return br_receipt_fits(data,bytes,build_id,out);}
