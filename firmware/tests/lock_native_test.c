/* Host test for the PIN lock's stock bindings (src/lock-v1/lock_native.c) against a scripted model of the stock calls:
 * boot (no file / enabled / damaged), the keypad and wheel read hooks (consume-and-drop, pass-through, the keys that always
 * reach stock), the cross-thread gates (screen, assistant, microphone, recorder), the idle and fold locks through the
 * screen gate and the tick, the TLK: phone path, the factory-reset clear, the anchor's self-repair and the head-motion
 * messages to and from the Bluetooth core.
 * The model is what the static RE says the stock calls do (build/re/ notes); it is not hardware evidence. */
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

/* ------------------------------------------------------------------ stock model */
static uint32_t ms;static int64_t pmu;static bool folded,screen,ota,connected=true,bonded=true;
static int screen_on_calls,force_off_calls,kws_on,kws_off,flushes,stock_key_calls,stock_wheel_calls,replies;
static uint8_t last_reply[74];static uint32_t rnd=0x1234;
static uint32_t next_key;static int16_t next_diff;
static int32_t topic[32];static unsigned topic_n;
static uint8_t wheel_ctx[16];
static uint8_t display[0x300];static char cover_obj[4],screen_obj[4],foreign_obj[4];static int covers,cover_deletes;
/* The sys layer with LVGL's children list (stock_layout.h): creation appends, deletion removes, the last is on top. */
static uint8_t sys_obj[16],sys_spec[0x30];static void *sys_kids[8];
static uint16_t kids_n(void){uint16_t n;memcpy(&n,sys_spec+TIO_STOCK_SPEC_CHILD_CNT,2);return n;}
static void kids_set(uint16_t n){memcpy(sys_spec+TIO_STOCK_SPEC_CHILD_CNT,&n,2);}
static void kid_add(void *o){uint16_t n=kids_n();assert(n<8);sys_kids[n]=o;kids_set((uint16_t)(n+1));}
static void kid_remove(void *o){uint16_t n=kids_n(),j=0;for(uint16_t i=0;i<n;i++)if(sys_kids[i]!=o)sys_kids[j++]=sys_kids[i];kids_set(j);}
static void sys_reset(void){memset(sys_obj,0,sizeof sys_obj);memset(sys_spec,0,sizeof sys_spec);void *p=sys_spec;memcpy(sys_obj+TIO_STOCK_OBJ_SPEC_ATTR,&p,sizeof p);p=sys_kids;memcpy(sys_spec+TIO_STOCK_SPEC_CHILDREN,&p,sizeof p);}
static int tick_calls;uint32_t stream_tick(void){tick_calls++;return ms;}
uint32_t tap_random(void){return rnd+=0x9e3779b9u;}
/* memalign_hook / free_hook, when set, answer instead (tests/wheel_hold_test.c puts the lock state on its own page). */
static void *(*memalign_hook)(size_t,size_t);static bool (*free_hook)(void *);
void *stream_memalign(size_t a,size_t n){if(memalign_hook)return memalign_hook(a,n);void *p=NULL;if(posix_memalign(&p,a<sizeof(void*)?sizeof(void*):a,n))return NULL;return p;}
void stream_free(void *p){if(free_hook&&free_hook(p))return;free(p);}
static uint8_t timer_obj[64];
static bool timer_fail;   /* stock's timer allocation fails */
void *stream_timer_create(void (*cb)(void *),uint32_t period,void *user){(void)cb;(void)period;if(timer_fail)return NULL;memcpy(timer_obj+TIO_STOCK_TIMER_USER,&user,sizeof user);return timer_obj;}
static void *(*timer_list)(void *);   /* an LVGL timer list, when a test serves one */
void *stream_timer_next(void *t){return timer_list?timer_list(t):NULL;}
static char monitors,input,link_;void *nav_monitors(void){return &monitors;}void *nav_input(void *m){(void)m;return &input;}void *nav_link(void *m){(void)m;return &link_;}
void *fm_system(void *m){(void)m;return &monitors;}
static int invalidates,time_reads;static char battery_mon;static int64_t local_time;static int battery_level=-1;static int aligned_right;static void *centred[16];static int n_centred;
void *fm_battery_monitor(void *m){(void)m;return &battery_mon;}
int64_t fm_local_time(void *s){assert(s==&monitors);time_reads++;return local_time;}
int fm_battery_level(void *b){assert(b==&battery_mon);return battery_level;}
void menu_text_align(void *o,int a,uint32_t f){(void)o;(void)f;if(a==3)aligned_right++;if(a==2)centred[n_centred++%16]=o;}
static int whole_draws;   /* of the sys layer, for the screenshot's cover question */
#ifndef LOCK_NATIVE_TEST_WIDGETS   /* lock_pin_font_test.c draws with the real widgets (nav_lvgl.c) and has these calls itself */
void stream_invalidate(void *o){if(o==(void *)sys_obj){whole_draws++;return;}assert(o==cover_obj);invalidates++;}
#endif
unsigned tgr_ota_status(void *s){(void)s;return ota?1:0;}
bool nav_bonded(void *l){(void)l;return bonded;}bool nav_folded(void *i){(void)i;return folded;}bool focus_screen_on(void){return screen;}
int nav_connection(unsigned f){(void)f;return connected;}
int tdp_rnlink_send(unsigned b,const uint8_t *p,unsigned n,void *cb){(void)cb;assert(b==TIO_STOCK_RNLINK_BUSINESS&&n==74);memcpy(last_reply,p,74);replies++;return 0;}
static void (*force_off_spy)(void);   /* looks at the lock at the moment of the call */
int nav_force_off(void){force_off_calls++;if(force_off_spy)force_off_spy();screen=false;return 0;}
void nav_screen_on(bool on){screen_on_calls++;screen=on;}
static bool ctx_null;void *tgr_indev_driver(void *indev){(void)indev;return ctx_null?NULL:wheel_ctx;}
void *stream_display_next(void *d){return d?NULL:display;}
static int32_t cover_pad[4];   /* top, bottom, left, right: stock's theme gives every new object 16 px on each side */
void *tio_lv_obj_create_ex(void *parent,uint32_t f){(void)f;assert(parent==sys_obj);covers++;for(int i=0;i<4;i++)cover_pad[i]=16;kid_add(cover_obj);return cover_obj;}
void tio_lv_obj_delete(void *o){assert(o==cover_obj);cover_deletes++;kid_remove(o);}
static int cover_w,cover_h,layout_lag;   /* LVGL applies a size at its next layout pass: layout_lag reads of 0 first */
#ifndef LOCK_NATIVE_TEST_WIDGETS
void tio_lv_obj_set_size(void *o,int w,int h){if(o==cover_obj){cover_w=w;cover_h=h;}}
#endif
int32_t tio_lv_obj_get_width(void *o){assert(o==cover_obj);if(layout_lag){layout_lag--;return 0;}return cover_w;}
int32_t tio_lv_obj_get_height(void *o){assert(o==cover_obj);return layout_lag?0:cover_h;}
int td_gettid(void){return 7;}
static int hidden_set,hidden_clear;
void tio_lv_obj_add_flag(void *o,uint32_t f){(void)o;(void)f;hidden_set++;}
void tio_lv_obj_remove_flag(void *o,uint32_t f){(void)o;(void)f;hidden_clear++;}
void tio_lv_obj_set_style_bg_color(void *o,uint32_t c,uint32_t s){(void)o;(void)c;(void)s;}
void tio_lv_obj_set_style_bg_opa(void *o,uint8_t a,uint32_t s){(void)o;(void)a;(void)s;}
void tio_lv_obj_set_style_border_width(void *o,int32_t v,uint32_t s){(void)o;(void)v;(void)s;}
void tio_lv_obj_set_style_radius(void *o,int32_t v,uint32_t s){(void)o;(void)v;(void)s;}
static void set_cover_pad(int side,void *o,int32_t v,uint32_t s){assert(o==cover_obj&&s==0);cover_pad[side]=v;}
void tio_lv_obj_set_style_pad_top(void *o,int32_t v,uint32_t s){set_cover_pad(0,o,v,s);}
void tio_lv_obj_set_style_pad_bottom(void *o,int32_t v,uint32_t s){set_cover_pad(1,o,v,s);}
void tio_lv_obj_set_style_pad_left(void *o,int32_t v,uint32_t s){set_cover_pad(2,o,v,s);}
void tio_lv_obj_set_style_pad_right(void *o,int32_t v,uint32_t s){set_cover_pad(3,o,v,s);}
#ifndef LOCK_NATIVE_TEST_WIDGETS
void native_align(void *o,int a,int x,int y){(void)o;(void)a;(void)x;(void)y;}
#endif
static unsigned lang_now;unsigned tio_lang_stored(void){return lang_now;}
unsigned tio_knob_detent(void){return 400;}
int64_t pmu_rtc_epoch(void){return pmu;}
void kws_enable(void){kws_on++;}void kws_disable(void){kws_off++;}
void key_queue_flush(void){flushes++;}
/* Stock's Live Rewind (1.0.7.22), as the static reading of its controller has it: a round has the audio sender, the open
 * protocol round and the page; the exit stops all three and sends one exit message, and with no round open does nothing.
 * recall_spy looks at the lock at the moment of the call. */
static char recall_this;static bool recall_sender,recall_round,recall_page;static int recall_exits,recall_messages;static void (*recall_spy)(void);
static void recall_start(void){recall_sender=recall_round=recall_page=true;}
void *stock_recall_controller(void){return &recall_this;}
void stock_recall_exit(void *self,int close_page,unsigned rc){
 assert(self==&recall_this&&close_page==1&&rc==0);recall_exits++;if(recall_spy)recall_spy();
 if(recall_round)recall_messages++;
 recall_sender=recall_round=recall_page=false;
}
/* Stock's Muse voice turn (1.0.7.22), as the static reading has it. The states are stock's numbers; 1 to 6, 10 and 11 count
 * as running. The cancel ends a running turn and drops its sound; the recorder stop sends the sound of a turn that is just
 * being finished (2), and does nothing while another thread holds the recorder.
 * muse_spy looks at the lock at the moment of the cancel. */
enum {MUSE_NONE=0,MUSE_LISTENING=1,MUSE_FINISHING=2,MUSE_ANSWERING=5,MUSE_CANCELLED=8,MUSE_FAILED=9,MUSE_ON_PHONE=11};
static int muse_state,muse_cancels,muse_sent,recorder_starts,recorder_result=1;static bool muse_mic,muse_engine_ready=true,muse_recorder_busy;
static char muse_adapter,muse_sink;static void (*muse_spy)(void);
static bool muse_active(void){return (muse_state>=1&&muse_state<=6)||muse_state==10||muse_state==11;}
int stock_muse_running(void){return muse_active()||muse_mic;}
void stock_muse_cancel(void){assert(stock_muse_running());muse_cancels++;if(muse_spy)muse_spy();if(muse_active())muse_state=MUSE_CANCELLED;}
void stock_muse_mic_stop(void){
 if(!muse_mic||muse_recorder_busy)return;
 muse_mic=false;if(muse_state==MUSE_FINISHING){muse_sent++;muse_state=MUSE_ON_PHONE;}
}
int stock_recorder_start(void *recorder,unsigned type,void *callback){assert(recorder==&muse_adapter&&type==6&&callback==&muse_sink);recorder_starts++;return recorder_result;}
/* The assistant's second recorder (openNormalRecorder). */
static int normal_opens;void stock_normal_recorder(void){normal_opens++;}
/* The wheel topic: queued x values served as 16-byte records; topic_script, when set, answers instead (a scripted result per
 * read: -1, 0, a short or malformed length). */
static int topic_reads;static int (*topic_script)(int,void *,size_t);
int ots_topic_read(int fd,void *buf,size_t len){
 topic_reads++;if(topic_script)return topic_script(fd,buf,len);
 assert(fd==7&&len>=16);unsigned max=(unsigned)(len/16),n=topic_n<max?topic_n:max;uint8_t *p=buf;
 for(unsigned i=0;i<n;i++){memset(p+16*i,0,16);memcpy(p+16*i+8,&topic[i],4);}
 memmove(topic,topic+n,(topic_n-n)*sizeof topic[0]);topic_n-=n;return (int)(n*16);
}
/* Like stock: an empty hub leaves data.key as LVGL pre-filled it (the last key); an event writes key and pressed. */
void stock_key_read(void *indev,void *data){(void)indev;stock_key_calls++;if(next_key){memcpy((uint8_t *)data+TIO_STOCK_INDEV_DATA_KEY,&next_key,4);((uint8_t *)data)[TIO_STOCK_INDEV_DATA_STATE]=1;next_key=0;}}
/* Like stock: the samples' step (next_diff) and the topic drained; with no sample and no step, stock's no-sample path
 * delivers a pending ctx+6 step (the remote's tgr_sim_wheel) and clears it. */
void stock_wheel_read(void *indev,void *data){(void)indev;stock_wheel_calls++;
 if(!topic_n&&!next_diff){int16_t s;memcpy(&s,wheel_ctx+TIO_STOCK_ENCODER_STEP,2);if(s){next_diff=s;memset(wheel_ctx+TIO_STOCK_ENCODER_STEP,0,2);}}
 memcpy((uint8_t *)data+TIO_STOCK_INDEV_DATA_ENC_DIFF,&next_diff,2);next_diff=0;topic_n=0;}
/* TMG23 wheel hold (lock_native.c wheel_read_open / wheel_read_held): the card predicate tio_card_up, the remote's
 * calibration cancel tgr_knob_held and stock's activity report, scripted; the hold's own cases are in
 * tests/wheel_hold_test.c, which includes this file (built with the real predicate there when HOLD_REAL_PREDICATE is set). */
#ifndef HOLD_REAL_PREDICATE
static bool card_up;static int card_up_calls;static void (*card_up_spy)(void);
bool tio_card_up(void *encoder){(void)encoder;card_up_calls++;if(card_up_spy)card_up_spy();return card_up;}
#endif
static unsigned held_detent=400;static int knob_held_calls;
unsigned tgr_knob_held(uint32_t now){(void)now;knob_held_calls++;return held_detent;}
static int activity_calls;
void native_report_activity(void){activity_calls++;}
void *volatile tio_key_interceptors;
/* The neck tx queue: a queued message belongs to the tx thread, which sends and frees it. */
static int neck_sends;static bool neck_fail;static uint8_t neck_last[16];
int neck_send(void *msg,int32_t timeout){assert(timeout==0);neck_sends++;if(neck_fail)return -1;memcpy(neck_last,msg,16);free(msg);return 0;}
/* Widgets for the PIN view. */
static int view_texts;
static bool w_idle(void *c){(void)c;return true;}
static char w_objs[32];static int w_n;
static void *w_obj(void *c,void *p){(void)c;(void)p;return &w_objs[w_n++%32];}
static void *w_label(void *c,void *p,unsigned f){(void)f;return w_obj(c,p);}
static void w_place(void *c,void *o,int x,int y,int w,int h){(void)c;(void)o;(void)x;(void)y;(void)w;(void)h;}
static char w_txt[32][48];
static void w_text(void *c,void *o,const char *s){(void)c;view_texts++;snprintf(w_txt[(char *)o-w_objs],48,"%s",s);}
static bool w_shown[32];
static const char *shown(void *label){return w_shown[(char *)label-w_objs]?w_txt[(char *)label-w_objs]:"";}
static void w_destroy(void *c,void *o){(void)c;(void)o;}
#include "../src/navigation-runtime-v1/nav_view.h"
#include "../src/common-v1/tio_text.h"
static int unaligned_buffers;
static void *w_canvas(void *c,void *p){return w_obj(c,p);}
static void w_buffer(void *c,void *o,const uint8_t *d,unsigned w,unsigned h){(void)c;(void)o;(void)w;(void)h;if((uintptr_t)d&63)unaligned_buffers++;}
static void w_visible(void *c,void *o,bool on){(void)c;w_shown[(char *)o-w_objs]=on;}
#ifndef LOCK_NATIVE_TEST_WIDGETS
TNWidgets tn_lvgl_widgets(void){return (TNWidgets){.idle=w_idle,.root=w_obj,.canvas=w_canvas,.label=w_label,.place=w_place,.buffer=w_buffer,.text_static=w_text,.visible=w_visible,.destroy=w_destroy};}
#endif
/* An in-memory /mnt/nand_data with fault switches. */
typedef struct {char path[64];uint8_t data[64];size_t n;bool exists;} File;
static File files[2];static int writes;static bool write_fail;static int fail_bank=-1;static bool read_fail;static int err;
typedef struct {File *f;size_t pos;bool w;size_t flushed,synced;} Handle;
/* Faults of one write (flush, sync, close, at most write_max bytes a call), and what a power cut would lose: unsynced counts
 * the writes that were closed without an error although their bytes were not flushed and then synced. */
static bool flush_err,sync_err,close_err;static size_t write_max;static int unsynced;static Handle *writing;
static File *lookup(const char *p){for(int i=0;i<2;i++)if(!strcmp(files[i].path,p))return &files[i];return NULL;}
static bool mounted=true,statfs_fail;
void *tap_fs_fopen(const char *p,const char *m){File *f=lookup(p);assert(f);if(!mounted){err=2;return NULL;}   /* an unmounted path does not resolve */
 if(m[0]=='r'&&read_fail){err=5;return NULL;}if(m[0]=='r'&&!f->exists){err=2;return NULL;}if(m[0]=='w'){if(write_fail||(fail_bank>=0&&f==&files[fail_bank]))return NULL;f->exists=true;f->n=0;writes++;}Handle *h=calloc(1,sizeof *h);h->f=f;h->w=m[0]=='w';if(h->w)writing=h;return h;}
size_t tap_fs_fread(void *b,size_t s,size_t n,void *hp){Handle *h=hp;size_t k=s*n,left=h->f->n-h->pos;if(k>left)k=left;memcpy(b,h->f->data+h->pos,k);h->pos+=k;return k/s;}
size_t tap_fs_fwrite(const void *b,size_t s,size_t n,void *hp){Handle *h=hp;size_t k=s*n;if(write_max&&k>write_max)k=write_max;assert(s==1&&h->f->n+k<=sizeof h->f->data);memcpy(h->f->data+h->f->n,b,k);h->f->n+=k;return k;}
int tap_fs_ferror(void *h){(void)h;return 0;}
int tap_fs_feof(void *hp){Handle *h=hp;return h->pos>=h->f->n;}
int tap_fs_fflush(void *hp){Handle *h=hp;if(flush_err)return -1;h->flushed=h->f->n;return 0;}int tap_fs_fileno(void *h){(void)h;return 3;}
int tap_fs_fsync(int fd){assert(fd==3&&writing);if(sync_err)return -1;writing->synced=writing->flushed;return 0;}
int tap_fs_fclose(void *hp){Handle *h=hp;const bool w=h->w;if(w){writing=NULL;if(!flush_err&&!sync_err&&h->synced!=h->f->n)unsynced++;}free(h);return w&&close_err?-1:0;}
int *tap_fs_errno(void){return &err;}
static int statfs_calls;
int tap_fs_statfs(const char *p,void *buf){statfs_calls++;assert(!strcmp(p,"/mnt/nand_data"));if(!mounted||statfs_fail){err=mounted?5:2;return -1;}uint32_t *w=buf;w[0]=0x0a732923u;w[2]=131072;w[4]=539;return 0;}
/* Stock wake locks: a token per acquire, released by (name, token); a release of a token not held is a stock miscount. */
static uint32_t holds_live[4];static int hold_takes,hold_releases,hold_next=0x50;
uint32_t nav_always_on(const char *n){assert(!strcmp(n,"turbo_lock_v1"));for(int i=0;i<4;i++)if(!holds_live[i]){holds_live[i]=(uint32_t)++hold_next;hold_takes++;return holds_live[i];}assert(!"wake lock list full");return 0;}
void nav_release_always_on(const char *n,uint32_t tok){assert(!strcmp(n,"turbo_lock_v1")&&tok);for(int i=0;i<4;i++)if(holds_live[i]==tok){holds_live[i]=0;hold_releases++;return;}assert(!"released a token not held");}
static int holds_held(void){int k=0;for(int i=0;i<4;i++)k+=holds_live[i]!=0;return k;}
/* LVGL lv_obj_move_to_index on a sys-layer child (only the cover is ever moved). */
static int moves;
void tio_lv_obj_move_to_index(void *o,int32_t idx){assert(o==cover_obj);uint16_t n=kids_n();assert(idx==(int32_t)n-1);kid_remove(o);kid_add(o);moves++;}
/* Focus mode: manager (+4 overlay view) -> overlay view (+4 LVGL root on the sys layer). */
static uint8_t focus_mgr[16],focus_view[16];static char focus_root_obj[4];
void *volatile tio_focus_manager;
static void focus_reset(bool on){memset(focus_mgr,0,sizeof focus_mgr);memset(focus_view,0,sizeof focus_view);tio_focus_manager=on?focus_mgr:NULL;
 void *p=focus_view;memcpy(focus_mgr+TIO_STOCK_FOCUS_MGR_OVERLAY,&p,sizeof p);p=focus_root_obj;memcpy(focus_view+TIO_STOCK_FOCUS_OVERLAY_ROOT,&p,sizeof p);}
static int logs;void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *f,...){(void)a;(void)b;(void)c;(void)d;(void)f;logs++;}

#include "../src/lock-v1/lock_anchor.c"
#include "../src/lock-v1/lock_native.c"
/* pin_font (TMG27): no pixel font here, so the PIN labels keep stock's font; lock_pin_font_test.c tests the font side. Weak, because
 * notif_lock_slot_test.c includes this file and links the real font-v1/font_test.c. */
__attribute__((weak)) void *tft_page_font16(void){return NULL;}
__attribute__((weak)) int tft_text_covered(const TFTFont *font,const char *utf8){(void)font;(void)utf8;return 0;}
#ifndef LOCK_NATIVE_TEST_LABEL_SETTERS   /* notif_lock_slot_test.c and lock_pin_font_test.c have their own, in the same file */
void menu_text_font(void *o,void *font,uint32_t part){(void)o;(void)font;(void)part;}
#endif
/* TMG24 music (media-v1, tested by media_ams_test.c and media_codec_test.c): the lock only allocates the block and ticks it.
   A NULL block leaves the feature off, as an allocation failure does on the glasses. With media_alloc set, the block is a real
   allocation (media_native.c media_boot: stream_memalign), so a leaked one shows up in media_blocks. */
static int media_boots,media_ticks;static bool media_anchor,media_alloc;
enum {MEDIA_STUB_BYTES=24};static void *media_blocks[8];static unsigned media_made,media_freed;
TMedia *media_boot(void){media_boots++;if(!media_alloc)return NULL;void *m=stream_memalign(8,MEDIA_STUB_BYTES);assert(m&&media_made<8);media_blocks[media_made++]=m;return m;}
static bool note_media_free(void *p){for(unsigned i=0;i<media_made;i++)if(media_blocks[i]==p){media_blocks[i]=NULL;media_freed++;}return false;}
static void *no_anchor_node(size_t a,size_t n){if(n==sizeof(AnchorNode))return NULL;void *p=NULL;if(posix_memalign(&p,a<sizeof(void*)?sizeof(void*):a,n))return NULL;return p;}
static int dump_ticks;void dump_native_tick(void *state){assert(!state);dump_ticks++;}   /* the flash dump (dump-v1): no state until a HELLO */
static uint32_t frame_shown,frame_last;static bool frame_first;void dump_native_frames(TDNFrames *f){*f=(TDNFrames){.shown=frame_shown,.last=frame_last,.first=frame_first,.panel=screen};}   /* the display's frames, for the screenshot's cover question */
static int shell_ticks;void shell_native_tick(void *state){assert(!state);shell_ticks++;}   /* the glasses shell (shell-v1): no state until an OPEN */
static int refresh_ticks;static void *refresh_seen;void br_hook_tick(void *state){refresh_seen=state;refresh_ticks++;}   /* the backup refresh (recovery-v1): the slot's value, every tick */
void media_tick(TMedia *m,bool anchor_present){assert(!m);media_anchor=anchor_present;media_ticks++;}

/* ------------------------------------------------------------------ helpers */
enum {T0=1800000000};
static void reset_world(bool keep_files){
 LockCtl *c=lock_anchor_any();(void)c;tio_key_interceptors=NULL;   /* a fresh boot: RAM is gone */
 memset(holds_live,0,sizeof holds_live);hold_takes=hold_releases=0;tio_focus_manager=NULL;   /* stock's wake lock list too */
 ms=1000;pmu=T0;folded=false;screen=true;ota=false;connected=true;bonded=true;
 screen_on_calls=force_off_calls=kws_on=kws_off=flushes=stock_key_calls=stock_wheel_calls=replies=0;
 covers=cover_deletes=hidden_set=hidden_clear=0;topic_n=0;next_key=0;next_diff=0;
 memset(wheel_ctx,0,sizeof wheel_ctx);int fd=7;memcpy(wheel_ctx+TIO_STOCK_WHEEL_FD,&fd,4);
 sys_reset();local_time=0;battery_level=-1;memset(display,0,sizeof display);void *p=screen_obj;memcpy(display+TIO_STOCK_DISPLAY_SCREEN,&p,sizeof p);p=sys_obj;memcpy(display+TIO_STOCK_DISPLAY_SYS,&p,sizeof p);
 if(!keep_files){memset(files,0,sizeof files);}
 strcpy(files[0].path,"/mnt/nand_data/turbo_lock_v1_0.cfg");strcpy(files[1].path,"/mnt/nand_data/turbo_lock_v1_1.cfg");
 writes=0;write_fail=false;fail_bank=-1;read_fail=false;mounted=true;statfs_fail=false;
}
static uint8_t lv_data[0x14];   /* LVGL's indev data: persists between polls, key = the last key */
/* Boot is the first keypad poll (an empty one here); a second poll finds the same state and boots nothing. */
static LockCtl *boot(void){
 memset(lv_data,0,sizeof lv_data);int k=stock_key_calls;lock_hook_key_read(NULL,lv_data);LockCtl *c=lock_anchor_any();assert(c&&c->magic==LOCK_MAGIC);
 lock_hook_key_read(NULL,lv_data);assert(lock_anchor_any()==c&&stock_key_calls==k+2);stock_key_calls=k;return c;
}
static void do_tick(void){tick(timer_obj);}
static uint32_t key(uint32_t k){next_key=k;lock_hook_key_read(NULL,lv_data);uint32_t out;memcpy(&out,lv_data+TIO_STOCK_INDEV_DATA_KEY,4);return out;}
static uint32_t poll_empty(void){return key(0);}
static int16_t wheel(int32_t x,unsigned samples){uint8_t data[0x14]={0};for(unsigned i=0;i<samples;i++)topic[topic_n++]=x;lock_hook_wheel_read(NULL,data);int16_t d;memcpy(&d,data+TIO_STOCK_INDEV_DATA_ENC_DIFF,2);return d;}
static uint32_t req=1;
static TLKReply phone(uint8_t op,uint32_t token,const TLKCommand *extra){
 TLKCommand q={0};if(extra)q=*extra;q.op=op;q.token=token;q.client=42;q.request=req++;
 uint8_t raw[32],wire[74];tlk_encode(raw,&q);tlk_carrier(wire,raw,false);int before=replies;assert(lock_native_message(wire,74));assert(replies==before+1);
 uint8_t back[32];assert(tlk_uncarrier(last_reply,74,back,true));TLKReply r;assert(tlk_reply_decode(back,32,&r)&&r.request==q.request);return r;
}
static TLKReply op(uint8_t o,const TLKCommand *extra){TLKReply r=phone(TLK_OP_QUERY,0,NULL);assert(r.result==TLK_R_OK&&r.token);return phone(o,r.token,extra);}
/* Phone unlock: while locked and unfolded the glasses show "Unlocked" for 2 s (panel on), then the state underneath. */
static TLKReply unlock(void){TLKReply r=op(TLK_OP_UNLOCK,NULL);LockCtl *c=lock_anchor_any();if(c&&c->svc.lock.state==TLK_UNLOCKED_MSG){ms+=TLK_UNLOCKED_SHOW_MS;tick(timer_obj);}return r;}
static TLKDiag diag_check(unsigned want){TLKReply r=phone(TLK_OP_DIAG,0,NULL);TLKDiag d={0};assert(r.result==want&&tlk_diag_get(&r,&d)==(want==TLK_R_OK));return d;}
static void diag_pass(unsigned s){pmu+=s;ms+=s*1000;}
static void enter_pin(const uint8_t pin[4]){
 ms+=TLK_ENTRY_GRACE_MS;   /* the PIN screen was lit by the last sync; input counts after the grace */
 for(unsigned i=0;i<4;i++){for(unsigned k=0;k<pin[i];k++)assert(wheel(-400,1)==0);assert(key(TIO_STOCK_KEY_CONFIRM)==0);}
}

/* DIAG: which locks count as the glasses' own, and the gap before them. */
static void run(unsigned s){for(unsigned i=0;i<4*s;i++){ms+=250;if(i%4==3)pmu++;do_tick();}}   /* the tick runs all the time */
/* Glasses in use, ready to lock: the screen off, the tick run just now, and no report waiting. */
static LockCtl *in_use(void){LockCtl *c=lock_anchor_any();(void)unlock();folded=false;screen=false;do_tick();assert(!c->locked&&c->motion_rx==c->motion_seen);return c;}
static void locked_as(unsigned want){LockCtl *c=lock_anchor_any();assert(c->locked);TLKDiag d=diag_check(TLK_R_OK);if(d.lock!=want){fprintf(stderr,"lock bits %u, not %u\n",d.lock,want);abort();}}
/* Byte 21 at every way the glasses lock by themselves, with the tick running and after it slept, with and without a report waiting. */
static void test_diag_bits(void){
 TLKCommand pin={.pin={2,0,0,5}};reset_world(false);LockCtl *c=boot();(void)op(TLK_OP_SET_PIN,&pin);c->svc.motion_on=true;
 for(unsigned k=0;k<4;k++){const bool report=k&1,slept=k&2;const unsigned want=1u|(report?2u:0)|(slept?4u:0);
  #define STILL(n) do{if(slept)diag_pass(n);else run(n);if(report)lock_motion_rx();}while(0)
  in_use();STILL(301);assert(lock_refuse_screen(1,2));do_tick();locked_as(want);          /* the screen gate, applied by the tick */
  in_use();STILL(301);assert(lock_refuse_can_wakeup());do_tick();locked_as(want);         /* the assistant's gate */
  if(report){in_use();STILL(301);do_tick();locked_as(want);}                              /* the report itself (tlk_motion) */
  in_use();STILL(301);(void)wheel(-400,1);locked_as(want);                                /* a knob turn, outside the tick */
  in_use();STILL(301);(void)key(TIO_STOCK_KEY_CONFIRM);locked_as(want);key(TIO_STOCK_KEY_BACK);   /* a press */
  in_use();folded=true;do_tick();STILL(301);folded=false;do_tick();locked_as(want);       /* the unfold, seen by the tick */
  in_use();folded=true;do_tick();STILL(301);folded=false;lock_boot_early();locked_as(want);   /* and by a launcher message */
  #undef STILL
 }
 /* Reports that a tick handled are not waiting; what is kept belongs to the last own lock, not to the phone's. */
 in_use();run(100);lock_motion_rx();run(301);assert(lock_refuse_screen(1,2));do_tick();locked_as(1);
 in_use();lock_motion_rx();diag_pass(9);(void)op(TLK_OP_LOCK_NOW,NULL);locked_as(1);
 reset_world(false);
}
static void test_diag(void){
 TLKCommand pin={.pin={2,0,0,5}};TLKDiag d;
 reset_world(false);LockCtl *c=boot();d=diag_check(TLK_R_OK);assert(!d.motion&&!d.lock&&d.age==TLK_DIAG_NONE&&d.lock_age==TLK_DIAG_NO_LOCK_AGE);
 (void)op(TLK_OP_SET_PIN,&pin);(void)op(TLK_OP_MOTION_ON,NULL);c->svc.motion_on=true;
 /* The phone's lock is not the glasses' own. */
 (void)op(TLK_OP_LOCK_NOW,NULL);assert(c->locked&&!diag_check(TLK_R_OK).lock);(void)unlock();
 /* The idle rule at a wake (the screen gate asks, the tick locks) with no report at all, then after one 400 s ago. */
 screen=false;do_tick();diag_pass(400);assert(lock_refuse_screen(1,2));do_tick();assert(c->locked);d=diag_check(TLK_R_OK);assert(d.lock&&d.lock_age==TLK_DIAG_NO_LOCK_AGE&&d.age==TLK_DIAG_NONE);
 (void)unlock();lock_motion_rx();do_tick();screen=false;do_tick();diag_pass(400);assert(lock_refuse_screen(1,2));do_tick();assert(c->locked);diag_pass(7);d=diag_check(TLK_R_OK);assert(d.lock_age==400&&d.age==407);
 /* A report that itself sets off the idle lock keeps the gap before it; the report is then the last one. */
 (void)unlock();lock_motion_rx();do_tick();screen=false;c->svc.motion_on=true;do_tick();diag_pass(350);lock_motion_rx();do_tick();assert(c->locked);d=diag_check(TLK_R_OK);assert(d.lock_age==350&&d.age==0);
 /* The fold rule; the phone's lock afterwards leaves the value. */
 (void)unlock();folded=true;do_tick();diag_pass(500);folded=false;do_tick();assert(c->locked);unsigned at=diag_check(TLK_R_OK).lock_age;assert(at>=500&&at<510);
 (void)unlock();(void)op(TLK_OP_LOCK_NOW,NULL);assert(diag_check(TLK_R_OK).lock_age==at);
 /* A DIAG changes nothing the lock keeps, writes nothing and touches neither the screen nor a due lock. */
 (void)unlock();lock_motion_rx();do_tick();screen=false;do_tick();diag_pass(400);{LockCtl was;memcpy(&was,c,sizeof was);int w=writes,on=screen_on_calls,off=force_off_calls;(void)diag_check(TLK_R_OK);
  assert(!memcmp(&was,c,sizeof was)&&w==writes&&on==screen_on_calls&&off==force_off_calls&&!c->locked);}
 /* Nor does it close a lock screen that something covers: that is for the next tick. */
 screen=true;(void)op(TLK_OP_LOCK_NOW,NULL);ms+=100;(void)key(TIO_STOCK_KEY_CONFIRM);assert(c->svc.lock.state==TLK_ENTRY);kid_add(foreign_obj);(void)diag_check(TLK_R_OK);
 assert(c->svc.lock.state==TLK_ENTRY&&!c->dark);do_tick();assert(c->svc.lock.state==TLK_DARK);kid_remove(foreign_obj);
 /* Reports keep their time when a Pending boot settles; a DIAG does not settle it and gets no answer. */
 reset_world(false);mounted=false;c=boot();assert(c->pending);ms+=250;pmu+=1;lock_motion_rx();do_tick();assert(c->svc.log.seen);
 mounted=true;{TLKCommand q={.op=TLK_OP_DIAG,.request=1,.client=1};uint8_t raw[32],wire[74];tlk_encode(raw,&q);tlk_carrier(wire,raw,false);int n=replies;assert(lock_native_message(wire,74)&&replies==n&&c->pending);}
 diag_pass(5);do_tick();assert(!c->pending&&diag_check(TLK_R_OK).age==5);
 /* A locked boot is no lock of its own. No tick, or a state made late in the boot: unavailable. */
 reset_world(false);(void)boot();(void)op(TLK_OP_SET_PIN,&pin);reset_world(true);c=boot();assert(c->locked&&!diag_check(TLK_R_OK).lock);
 reset_world(false);timer_fail=true;(void)boot();(void)diag_check(TLK_R_UNAVAILABLE);timer_fail=false;
 reset_world(false);ms=PENDING_UNTIL_MS;(void)boot();(void)diag_check(TLK_R_UNAVAILABLE);
 reset_world(false);
}

/* The head-up race (DIAG3-FINAL): a report the tick has not counted yet. Idle time 5 min; "frozen": stream_tick stood still. */
static void sleep_s(unsigned s,bool frozen){pmu+=s;if(!frozen)ms+=s*1000;}
static LockCtl *used_at(int line){LockCtl *c=in_use();c->svc.motion_on=true;screen=true;(void)key(TIO_STOCK_KEY_CONFIRM);screen=false;do_tick();if(c->svc.lock.last_use_s!=(uint32_t)pmu){fprintf(stderr,"use %u pmu %u state %u line %d\n",c->svc.lock.last_use_s,(unsigned)pmu,c->svc.lock.state,line);abort();}return c;}
#define used() used_at(__LINE__)   /* used now, dark, the tick just ran */
static bool head_up_at(int line){LockCtl *c=lock_anchor_any();bool no=lock_refuse_screen(1,2);if(!no)screen=true;do_tick();if(c->locked!=no){fprintf(stderr,"head-up line %d: refused %d locked %d state %u\n",line,no,c->locked,c->svc.lock.state);abort();}return !no;}
#define head_up() head_up_at(__LINE__)
static void test_head_up(void){
 TLKCommand pin={.pin={2,0,0,5}};reset_world(false);LockCtl *c=boot();(void)op(TLK_OP_SET_PIN,&pin);(void)lock_refuse_screen(1,2);TLKDiag d;
 /* 1. One report 1 s before the idle time runs out, the head-up 0.1 s after it ran out: open, and the report counts from then. */
 used();sleep_s(299,false);lock_motion_rx();ms+=1100;pmu+=1;assert(head_up());d=diag_check(TLK_R_OK);if(d.age||d.lock){fprintf(stderr,"age %u lock %u\n",d.age,d.lock);abort();}   /* DIAG stamps the report when the tick counts it */
 screen=false;do_tick();sleep_s(298,false);assert(head_up());screen=false;do_tick();sleep_s(2,false);assert(!head_up());locked_as(1|4);
 /* 2. One report after it ran out: locked; the report was waiting at the lock. */
 used();sleep_s(301,false);lock_motion_rx();sleep_s(1,false);assert(!head_up());locked_as(1|2|4);
 /* 3. Two reports waiting, an hour apart, ms frozen between them: no rescue. */
 used();sleep_s(100,false);lock_motion_rx();sleep_s(3600,true);lock_motion_rx();ms+=100;assert(!head_up());locked_as(1|2|4);
 used();sleep_s(280,false);lock_motion_rx();sleep_s(15,false);lock_motion_rx();sleep_s(10,false);assert(!head_up());   /* two, the last inside the time: the rule as before, too */
 /* 4. ms frozen across a long sleep, then one report: the PMU time since the last use decides. */
 used();sleep_s(1000,true);lock_motion_rx();ms+=100;assert(!head_up());locked_as(1|2|4);
 /* darktick's sequence: a wake, the tick runs, a report comes just after it; the head-up 20 s later. */
 used();sleep_s(290,false);do_tick();lock_motion_rx();sleep_s(20,false);assert(head_up());
 used();sleep_s(290,false);do_tick();lock_motion_rx();sleep_s(20,true);assert(!head_up());locked_as(1|2|4);
 /* The assistant's gate and the tick itself take the same rule. */
 used();sleep_s(299,false);lock_motion_rx();ms+=1100;pmu+=1;assert(!lock_refuse_can_wakeup());do_tick();assert(!c->locked&&c->svc.lock.last_use_s==(uint32_t)pmu-1);
 /* No MOTION_ON, no valid clock, a report counted already: no rescue. */
 used();c->svc.motion_on=false;sleep_s(299,false);lock_motion_rx();ms+=1100;pmu+=1;assert(!head_up());
 used();sleep_s(299,false);lock_motion_rx();ms+=1100;int64_t was=pmu+1;pmu=0;assert(lock_refuse_screen(1,2));do_tick();pmu=was;assert(c->locked);
 used();sleep_s(100,false);lock_motion_rx();do_tick();sleep_s(301,false);assert(!head_up());locked_as(1|4);   /* counted by a tick: not waiting, so nothing to rescue */
 used();sleep_s(290,false);lock_motion_rx();ms+=1000;pmu-=400;assert(!head_up());      /* the clock set back past the last use */
 used();folded=true;do_tick();sleep_s(301,false);lock_motion_rx();folded=false;lock_boot_early();assert(c->locked);   /* the fold rule: a report changes nothing */
 (void)op(TLK_OP_LOCK_NOW,NULL);TLK k=c->svc.lock;lock_motion_rx();assert(!memcmp(&k,&c->svc.lock,sizeof k));do_tick();assert(c->locked);   /* locked */
 (void)key(TIO_STOCK_KEY_CONFIRM);assert(c->svc.lock.state==TLK_ENTRY);lock_motion_rx();do_tick();assert(c->svc.lock.state==TLK_ENTRY);   /* the PIN screen */
 reset_world(false);
}

/* A running Live Rewind ends when the lock engages. At the call the lock is complete: gates closed, panel off. */
static void recall_at_lock(void){LockCtl *c=lock_anchor_any();assert(c&&tlk_locked(&c->svc.lock)&&c->locked&&c->dark&&!screen&&lock_refuse_recall());}
static void recall_ended(int exits,int messages){
 assert(recall_exits==exits+1&&recall_messages==messages+1&&!recall_sender&&!recall_round&&!recall_page&&lock_refuse_recall());
}
static void test_recall_end(void){
 TLKCommand pin={.pin={2,0,0,5}};int e,m;
 /* No PIN set: nothing here ever ends a round. */
 reset_world(false);recall_exits=recall_messages=0;recall_start();LockCtl *c=boot();
 screen=false;do_tick();pmu+=4000;do_tick();key(TIO_STOCK_KEY_CONFIRM);folded=true;do_tick();folded=false;do_tick();
 assert(c->svc.lock.state==TLK_OFF&&!recall_exits&&recall_sender);
 /* Unlocked with a PIN: setting it, use and ticks leave the round alone. */
 screen=true;(void)op(TLK_OP_SET_PIN,&pin);for(int i=0;i<8;i++){ms+=250;do_tick();}key(TIO_STOCK_KEY_CONFIRM);
 assert(c->svc.lock.state==TLK_UNLOCKED&&!recall_exits&&recall_sender&&recall_round&&recall_page);
 recall_spy=recall_at_lock;
 /* By hand (the phone's Lock now): ended once; ticks, keys, turns, the PIN screen and a second Lock now do not repeat it. */
 e=recall_exits;m=recall_messages;TLKReply r=op(TLK_OP_LOCK_NOW,NULL);assert(r.result==TLK_R_OK);recall_ended(e,m);
 for(int i=0;i<8;i++){ms+=250;do_tick();}
 key(TIO_STOCK_KEY_CONFIRM);assert(c->svc.lock.state==TLK_ENTRY);wheel(-400,1);key(TIO_STOCK_KEY_BACK);(void)op(TLK_OP_LOCK_NOW,NULL);
 assert(c->svc.lock.state==TLK_DARK&&recall_exits==e+1);
 /* With no round running the call is made and changes nothing: no exit message. */
 (void)unlock();assert(recall_exits==e+1);m=recall_messages;(void)op(TLK_OP_LOCK_NOW,NULL);
 assert(c->svc.lock.state==TLK_DARK&&recall_exits==e+2&&recall_messages==m);
 /* The idle rule: at a wake the screen gate refuses (the tick locks), at a key, and at a knob turn. The gate itself ends
  * nothing: it runs on other threads. */
 (void)unlock();screen=false;do_tick();recall_start();e=recall_exits;m=recall_messages;pmu+=300;
 assert(lock_refuse_screen(1,2)&&lock_refuse_recall()&&recall_exits==e);do_tick();recall_ended(e,m);
 (void)unlock();screen=false;do_tick();recall_start();e=recall_exits;m=recall_messages;pmu+=300;
 recall_spy=NULL;key(TIO_STOCK_KEY_CONFIRM);assert(tlk_locked(&c->svc.lock));recall_ended(e,m);recall_spy=recall_at_lock;key(TIO_STOCK_KEY_BACK);
 (void)unlock();screen=false;do_tick();recall_start();e=recall_exits;m=recall_messages;pmu+=300;
 (void)wheel(-400,1);assert(c->svc.lock.state==TLK_DARK);recall_ended(e,m);
 /* The fold rule: at the unfold after the delay, seen by the tick or by the launcher message before stock handles it. */
 (void)unlock();recall_start();e=recall_exits;m=recall_messages;folded=true;screen=false;do_tick();assert(recall_exits==e);
 pmu+=300;folded=false;do_tick();assert(c->svc.lock.state==TLK_DARK);recall_ended(e,m);
 (void)unlock();recall_start();e=recall_exits;m=recall_messages;folded=true;screen=false;do_tick();pmu+=300;folded=false;
 lock_boot_early();assert(c->svc.lock.state==TLK_DARK);recall_ended(e,m);
 /* Folded and unfolded within the delay: no lock, so this rule ends nothing (stock ends a round at the fold itself). */
 (void)unlock();recall_start();e=recall_exits;folded=true;screen=false;do_tick();pmu+=10;folded=false;screen=true;do_tick();
 assert(c->svc.lock.state==TLK_UNLOCKED&&recall_exits==e&&recall_sender);
 /* A lock whose state cannot be written: the glasses lock and the round ends all the same. */
 write_fail=true;e=recall_exits;m=recall_messages;(void)op(TLK_OP_LOCK_NOW,NULL);assert(c->svc.lock.state==TLK_DARK&&c->dark);recall_ended(e,m);write_fail=false;
 /* At start: a boot that locks, and a boot with the storage not mounted yet (Pending, then locked): once each. */
 reset_world(true);recall_start();e=recall_exits;m=recall_messages;c=boot();assert(c->svc.lock.state==TLK_DARK);recall_ended(e,m);do_tick();assert(recall_exits==e+1);
 reset_world(true);mounted=false;recall_start();e=recall_exits;m=recall_messages;c=boot();assert(c->pending);recall_ended(e,m);
 mounted=true;ms+=PENDING_EVERY_MS;do_tick();assert(!c->pending&&c->svc.lock.state==TLK_DARK&&recall_exits==e+1);
 recall_spy=NULL;
}

/* Stock's 50 ms capture timer: the recorder off when the turn no longer listens, else on through our hook at its one call. */
static void muse_timer(void){
 if(muse_mic&&muse_state!=MUSE_LISTENING)stock_muse_mic_stop();
 if(muse_mic||muse_state!=MUSE_LISTENING||!muse_engine_ready)return;
 if(lock_hook_muse_start(&muse_adapter,6,&muse_sink))muse_mic=true;else muse_state=MUSE_FAILED;
}
/* A Muse voice turn and the lock. At the cancel the lock is complete, as for Live Rewind, and Live Rewind has ended. */
static void muse_at_lock(void){LockCtl *c=lock_anchor_any();assert(c&&tlk_locked(&c->svc.lock)&&c->locked&&c->dark&&!screen&&!recall_round&&lock_refuse_can_wakeup());}
static void muse_turn(void){muse_state=MUSE_LISTENING;muse_timer();assert(muse_mic&&muse_state==MUSE_LISTENING);}
static void muse_ended(int cancels,int sent,int starts){
 assert(muse_cancels==cancels+1&&muse_state==MUSE_CANCELLED&&!muse_mic);
 for(int i=0;i<8;i++){ms+=250;do_tick();muse_timer();}   /* once per lock, and nothing starts again */
 assert(muse_cancels==cancels+1&&muse_state==MUSE_CANCELLED&&!muse_mic&&muse_sent==sent&&recorder_starts==starts);
}
static void test_muse(void){
 TLKCommand pin={.pin={2,0,0,5}};int n,s,r;
 /* No PIN set, and unlocked with a PIN: a turn starts, runs and is sent as in stock, and stock's own failure is passed on. */
 reset_world(false);muse_state=MUSE_NONE;muse_mic=false;LockCtl *c=boot();
 for(int k=0;k<2;k++){
  screen=true;muse_turn();for(int i=0;i<8;i++){ms+=250;do_tick();muse_timer();}assert(muse_mic&&muse_state==MUSE_LISTENING&&!muse_cancels);
  muse_state=MUSE_FINISHING;muse_timer();assert(muse_state==MUSE_ON_PHONE&&muse_sent==k+1&&!muse_mic&&!muse_cancels);
  recorder_result=0;muse_state=MUSE_LISTENING;muse_timer();assert(muse_state==MUSE_FAILED&&!muse_mic);recorder_result=1;
  if(!k){screen=false;do_tick();pmu+=4000;do_tick();screen=true;assert(c->svc.lock.state==TLK_OFF);(void)op(TLK_OP_SET_PIN,&pin);assert(c->svc.lock.state==TLK_UNLOCKED);}
 }
 muse_spy=muse_at_lock;
 /* Lock now from the phone while Muse listens: cancelled and the recorder off at once, nothing sent. A key, a turn of the
  * knob, the PIN screen and a second Lock now do not repeat it. */
 muse_turn();recall_start();n=muse_cancels;s=muse_sent;r=recorder_starts;(void)op(TLK_OP_LOCK_NOW,NULL);assert(c->svc.lock.state==TLK_DARK);muse_ended(n,s,r);
 key(TIO_STOCK_KEY_CONFIRM);wheel(-400,1);key(TIO_STOCK_KEY_BACK);(void)op(TLK_OP_LOCK_NOW,NULL);assert(c->svc.lock.state==TLK_DARK&&muse_cancels==n+1);
 /* A turn that appears while locked gets no recorder; after the unlock the next one does. */
 muse_state=MUSE_LISTENING;muse_timer();assert(muse_state==MUSE_FAILED&&!muse_mic&&recorder_starts==r);
 (void)unlock();assert(muse_cancels==n+1);muse_turn();assert(recorder_starts==r+1);
 /* The wearer has just ended the recording and stock's timer has not sent it yet: it is not sent. */
 muse_state=MUSE_FINISHING;n=muse_cancels;s=muse_sent;r=recorder_starts;(void)op(TLK_OP_LOCK_NOW,NULL);muse_ended(n,s,r);
 /* Waiting for the wake-word engine when the lock comes: cancelled, and it does not start when the engine is ready. */
 (void)unlock();muse_engine_ready=false;muse_state=MUSE_LISTENING;muse_timer();assert(!muse_mic);
 n=muse_cancels;r=recorder_starts;(void)op(TLK_OP_LOCK_NOW,NULL);muse_engine_ready=true;muse_ended(n,s,r);
 /* Recorded and sent, the answer still to come: this is a running turn too. */
 (void)unlock();muse_state=MUSE_ANSWERING;n=muse_cancels;(void)op(TLK_OP_LOCK_NOW,NULL);muse_ended(n,s,r);
 /* No turn: stock's cancel is not called. */
 (void)unlock();muse_state=MUSE_NONE;n=muse_cancels;(void)op(TLK_OP_LOCK_NOW,NULL);assert(c->svc.lock.state==TLK_DARK&&muse_cancels==n);
 /* Another thread holds the recorder at that moment: the turn is over at once, stock's timer turns the recorder off. */
 (void)unlock();muse_turn();n=muse_cancels;r=recorder_starts;muse_recorder_busy=true;(void)op(TLK_OP_LOCK_NOW,NULL);
 assert(muse_state==MUSE_CANCELLED&&muse_mic);muse_recorder_busy=false;muse_timer();muse_ended(n,s,r);
 /* The idle rule and the fold rule, and a start that locks. */
 (void)unlock();muse_turn();screen=false;do_tick();n=muse_cancels;r=recorder_starts;pmu+=300;(void)wheel(-400,1);assert(c->svc.lock.state==TLK_DARK);muse_ended(n,s,r);
 (void)unlock();muse_turn();n=muse_cancels;r=recorder_starts;folded=true;screen=false;do_tick();assert(muse_cancels==n);
 pmu+=300;folded=false;lock_boot_early();assert(c->svc.lock.state==TLK_DARK);muse_ended(n,s,r);
 reset_world(true);muse_state=MUSE_LISTENING;muse_mic=true;n=muse_cancels;r=recorder_starts;c=boot();assert(c->svc.lock.state==TLK_DARK);muse_ended(n,s,r);
 /* No lock state yet: refused in the first minute only, as the assistant is. */
 reset_world(true);ms=5000;assert(!lock_hook_muse_start(&muse_adapter,6,&muse_sink)&&recorder_starts==r);
 ms=PENDING_UNTIL_MS;assert(lock_hook_muse_start(&muse_adapter,6,&muse_sink)==1&&recorder_starts==r+1);
 muse_spy=NULL;muse_state=MUSE_NONE;muse_mic=false;
}

/* The assistant's second recorder opens exactly when the first one may: never while locked, on every way to lock. */
static bool normal_recorder(void){int n=normal_opens;lock_hook_normal_recorder();assert(normal_opens==n||normal_opens==n+1);return normal_opens!=n;}
static void test_normal_recorder(void){
 TLKCommand pin={.pin={2,0,0,5}};
 reset_world(false);LockCtl *c=boot();assert(c->svc.lock.state==TLK_OFF&&normal_recorder());
 (void)op(TLK_OP_SET_PIN,&pin);assert(normal_recorder());
 (void)op(TLK_OP_LOCK_NOW,NULL);assert(c->svc.lock.state==TLK_DARK&&!normal_recorder());
 key(TIO_STOCK_KEY_CONFIRM);assert(c->svc.lock.state==TLK_ENTRY&&!normal_recorder());
 (void)unlock();assert(normal_recorder());
 /* The idle time has passed with the screen off: refused before the lock, which the next tick takes. */
 screen=false;do_tick();assert(normal_recorder());pmu+=300;assert(!normal_recorder()&&c->svc.lock.state==TLK_UNLOCKED);do_tick();assert(c->svc.lock.state==TLK_DARK&&!normal_recorder());
 /* Locked by the fold rule and folded again: stock's own switch-off is not needed for the refusal. */
 (void)unlock();folded=true;screen=false;do_tick();pmu+=300;folded=false;do_tick();assert(c->svc.lock.state==TLK_DARK);folded=true;do_tick();assert(!normal_recorder());
 /* A start that locks, and no lock state yet: refused in the first minute only. */
 reset_world(true);c=boot();assert(c->svc.lock.state==TLK_DARK&&!normal_recorder());
 reset_world(true);ms=5000;assert(!normal_recorder());ms=PENDING_UNTIL_MS;assert(normal_recorder());
}

/* The lock's screens take the language when their cover is made and keep it: a change while it is up shows on the next one. */
static void test_language(void){
 TLKCommand pin={.pin={2,0,0,5}};const uint8_t bad[4]={1,1,1,1};
 reset_world(false);LockCtl *c=boot();(void)op(TLK_OP_SET_PIN,&pin);lang_now=1;(void)op(TLK_OP_LOCK_NOW,NULL);
 for(unsigned lang=1;lang<2;lang--){   /* Chinese, then English */
  const int made=covers;ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->svc.lock.state==TLK_ENTRY&&covers==made+1);
  assert(!strcmp(shown(c->view.labels[TLV_HINT]),tio_text(TT_LOCK_HINT,lang)));
  lang_now=!lang;enter_pin(bad);assert(c->svc.lock.state==TLK_WRONG&&covers==made+1&&!strcmp(shown(c->view.labels[TLV_B]),tio_text(TT_LOCK_WRONG,lang)));
  ms+=2000;do_tick();assert(c->svc.lock.state==TLK_ENTRY&&covers==made+1&&!strcmp(shown(c->view.labels[TLV_HINT]),tio_text(TT_LOCK_HINT,lang)));
  key(TIO_STOCK_KEY_BACK);assert(c->svc.lock.state==TLK_DARK&&!c->cover);}
 lang_now=0;
}
/* The record on the storage: what counts as written, and an empty file is a damaged one. */
static void test_record_files(void){
 TLKCommand pin={.pin={2,0,0,5}},tm={.fold_min=6,.idle_min=7};
 reset_world(false);LockCtl *c=boot();unsynced=0;assert(op(TLK_OP_SET_PIN,&pin).result==TLK_R_OK&&writes==1&&!unsynced);
 /* A write whose flush, sync or close fails is not reported as done; the next one is. */
 for(int k=0;k<3;k++){flush_err=k==0;sync_err=k==1;close_err=k==2;tm.fold_min++;assert(op(TLK_OP_SET_TIME,&tm).result==TLK_R_STORAGE);flush_err=sync_err=close_err=false;}
 tm.fold_min++;assert(op(TLK_OP_SET_TIME,&tm).result==TLK_R_OK&&!unsynced);
 /* A volume that takes 7 bytes at a time still gets the whole record. */
 write_max=7;tm.fold_min++;assert(op(TLK_OP_SET_TIME,&tm).result==TLK_R_OK&&!unsynced);write_max=0;
 reset_world(true);c=boot();assert(c->locked&&c->svc.lock.rec.fold_min==tm.fold_min);
 /* Cut after the open, before the first byte: the file is there and empty. One such file, or two, is no "no lock file". */
 for(int both=0;both<2;both++){reset_world(false);files[0].exists=true;files[1].exists=both;c=boot();assert(!c->pending&&c->svc.lock.damaged&&c->locked&&c->dark&&!screen);}
 reset_world(false);
}
/* The screen gate already refuses when stock is told to turn the panel off. */
static void gate_closed(void){assert(lock_refuse_screen(1,0));}
/* Unlocked by the PIN after one wrong try, the failure notice gone dark untouched. */
static LockCtl *notice_dark(void){
 LockCtl *c=lock_anchor_any();const uint8_t right[4]={2,0,0,5},bad[4]={1,1,1,1};
 (void)op(TLK_OP_LOCK_NOW,NULL);ms+=100;key(TIO_STOCK_KEY_CONFIRM);enter_pin(bad);
 TLKRecord r;TLRStored st;assert(c->svc.lock.state==TLK_WRONG&&tlr_load(&tlr_io,&r,&st)==TLK_LOAD_GOOD&&r.wrong==1&&r.unacked==1);   /* on the storage before the next tick */
 ms+=2000;do_tick();enter_pin(right);ms+=100;do_tick();ms+=TLK_ENTRY_TIMEOUT_MS;do_tick();do_tick();
 assert(c->svc.lock.state==TLK_NOTICE&&c->svc.lock.notice_dark&&!screen&&!c->locked);return c;
}
static void test_rules(void){
 TLKCommand pin={.pin={2,0,0,5}};
 reset_world(false);LockCtl *c=boot();(void)op(TLK_OP_SET_PIN,&pin);
 /* A phone that is not bonded gets no command through. */
 bonded=false;assert(phone(TLK_OP_QUERY,0,NULL).result==TLK_R_BLOCKED);bonded=true;
 /* The gates close before the panel goes off, for the phone's lock and the idle one. */
 force_off_spy=gate_closed;(void)op(TLK_OP_LOCK_NOW,NULL);(void)unlock();screen=false;do_tick();pmu+=300;assert(lock_refuse_screen(1,2));do_tick();assert(c->locked);force_off_spy=NULL;
 /* A key that the lock takes is no longer pressed either. */
 next_key=0x45;lock_hook_key_read(NULL,lv_data);assert(!lv_data[TIO_STOCK_INDEV_DATA_STATE]);
 /* Stock may switch the wake word on again: off once more every 60 s while locked, not while folded. */
 {(void)unlock();(void)op(TLK_OP_LOCK_NOW,NULL);int k=kws_off;ms+=59000;do_tick();assert(kws_off==k);ms+=1000;do_tick();assert(kws_off==k+1);
  folded=true;do_tick();ms+=61000;do_tick();assert(kws_off==k+1);folded=false;}
 /* The failure notice left alone is unlocked, and the idle and fold rules hold there too, at both gates. */
 (void)unlock();notice_dark();pmu+=299;assert(!lock_refuse_screen(1,2)&&!lock_refuse_can_wakeup());pmu+=1;assert(lock_refuse_can_wakeup());c->lock_request=0;
 assert(lock_refuse_screen(1,2));do_tick();assert(c->svc.lock.state==TLK_DARK&&c->locked);
 (void)op(TLK_OP_ACK_FAILURES,NULL);
 /* The fold time runs from the moment the screen gate saw the panel go off, also when the tick comes later. */
 (void)unlock();folded=true;screen=false;assert(!lock_refuse_screen(0,3));pmu+=200;do_tick();pmu+=100;folded=false;do_tick();assert(c->svc.lock.state==TLK_DARK);
 /* Unfolded after the fold time, long before the idle time, and the tick has not seen it: both gates refuse, whether the tick
  * saw the fold or only the screen gate did, and also with the clock set back to before the fold. */
 {TLKCommand tm={.fold_min=1,.idle_min=240};(void)op(TLK_OP_SET_TIME,&tm);}
 for(int k=0;k<4;k++){
  (void)unlock();pmu+=10;folded=true;screen=false;assert(!lock_refuse_screen(0,3));if(k&1)do_tick();
  pmu+=59;folded=false;assert(!lock_refuse_can_wakeup()&&!lock_refuse_screen(1,2)&&!c->lock_request);
  pmu+=k&2?-64:1;assert(lock_refuse_can_wakeup());c->lock_request=0;assert(lock_refuse_screen(1,2));do_tick();assert(c->locked);
 }
 /* The first key or knob step after such an unfold is the lock's already, not stock's. */
 for(int k=0;k<2;k++){
  (void)unlock();folded=true;do_tick();pmu+=60;folded=false;const int w=stock_wheel_calls;
  if(k)assert(wheel(-400,1)==0&&stock_wheel_calls==w);else assert(key(TIO_STOCK_KEY_CONFIRM)==0);
  assert(c->locked);key(TIO_STOCK_KEY_BACK);
 }
 {TLKCommand tm={.fold_min=5,.idle_min=5};(void)op(TLK_OP_SET_TIME,&tm);}
 /* A wrong try that could not be written at the press is written by the next tick. */
 {const uint8_t bad[4]={1,1,1,1};TLKRecord r;TLRStored st;(void)op(TLK_OP_LOCK_NOW,NULL);ms+=100;key(TIO_STOCK_KEY_CONFIRM);write_fail=true;enter_pin(bad);
  assert(c->svc.lock.state==TLK_WRONG&&tlr_load(&tlr_io,&r,&st)==TLK_LOAD_GOOD&&r.wrong==0);write_fail=false;do_tick();
  assert(tlr_load(&tlr_io,&r,&st)==TLK_LOAD_GOOD&&r.wrong==1);(void)op(TLK_OP_ACK_FAILURES,NULL);}
 /* Started while folded, storage ready or not yet, and unlocked by the phone: the unfold after the fold time locks. */
 for(int late=0;late<2;late++){
  reset_world(true);folded=true;mounted=!late;c=boot();assert(c->pending==late);
  if(late){next_key=0x45;lock_hook_key_read(NULL,lv_data);assert(!lv_data[TIO_STOCK_INDEV_DATA_STATE]);}   /* nor is a key pressed before the record is read */
  mounted=true;ms+=PENDING_EVERY_MS;do_tick();assert(!c->pending&&c->locked);
  (void)op(TLK_OP_UNLOCK,NULL);assert(!c->locked);pmu+=300;folded=false;do_tick();assert(c->locked&&c->dark);
 }
 /* Only 2024 to 2099 is a time: with any other reading the idle rule counts as passed. */
 const struct {int64_t t;bool valid;} clocks[]={{1704067199,false},{1704067200,true},{4102444700,true},{4102444800,false},{946684900,false}};
 for(unsigned i=0;i<sizeof clocks/sizeof *clocks;i++){pmu=clocks[i].t;(void)unlock();screen=false;do_tick();assert(!c->locked&&lock_refuse_screen(1,2)==!clocks[i].valid);(void)op(TLK_OP_LOCK_NOW,NULL);}
 pmu=T0;
 /* Factory reset with the old record unreadable and one bank not writable: Off is numbered above what this boot read, so it wins. */
 (void)op(TLK_OP_SET_PIN,&pin);TLKCommand tm={.fold_min=9,.idle_min=9};(void)op(TLK_OP_SET_TIME,&tm);assert(c->svc.stored.generation>1);
 read_fail=true;fail_bank=(int)c->svc.stored.bank;lock_on_factory_reset();reset_world(true);c=boot();assert(c->svc.lock.state==TLK_OFF&&!c->dark);
 /* Stock did not restart after the reset: a PIN set then is numbered above the reset's records, and the next start reads it. */
 (void)op(TLK_OP_SET_PIN,&pin);(void)op(TLK_OP_SET_TIME,&tm);lock_on_factory_reset();assert(op(TLK_OP_SET_PIN,&pin).result==TLK_R_OK);
 reset_world(true);c=boot();assert(c->locked&&!c->svc.lock.damaged);
 reset_world(false);
}
int main(void){
 reset_world(false);assert(lock_cover_up()&&!lock_cover_gone());(void)boot();assert(!lock_cover_up()&&lock_cover_gone());   /* no lock state counts as covered; a start without a cover is clean */
 test_diag();
 test_diag_bits();
 test_head_up();
 test_recall_end();
 test_muse();
 test_normal_recorder();
 test_language();
 test_record_files();
 test_rules();
 const uint8_t PIN[4]={2,0,0,5},BAD[4]={1,1,1,1};
 /* 1. No lock file (an upgrade from TMG12): Off, nothing is touched, every key and knob step reaches stock. */
 reset_world(false);LockCtl *c=boot();
 assert(c->svc.lock.state==TLK_OFF&&!c->dark&&!c->locked&&force_off_calls==0);
 AnchorNode *head=tio_key_interceptors;assert(head&&head->handler(NULL)==0);   /* the anchor never consumes a key */
 assert(key(0x45)==0x45&&key(TIO_STOCK_KEY_CONFIRM)==TIO_STOCK_KEY_CONFIRM&&stock_key_calls==2);
 next_diff=3;assert(wheel(500,2)==3&&stock_wheel_calls==1);
 assert(!lock_refuse_screen(1,1)&&!lock_refuse_can_wakeup()&&!lock_refuse_open_remote_audio()&&!lock_refuse_open_recorder()&&!lock_refuse_recall()&&!lock_native_locked());
 /* 2. The phone sets a PIN: enabled, unlocked, the record written. The TLK: gate ignores the fold state. */
 folded=true;TLKCommand pin={.pin={2,0,0,5}};TLKReply r=op(TLK_OP_SET_PIN,&pin);folded=false;
 assert(r.result==TLK_R_OK&&(r.flags&TLK_F_ENABLED)&&!(r.flags&TLK_F_LOCKED)&&writes==1&&files[0].exists);
 ota=true;r=phone(TLK_OP_QUERY,0,NULL);assert(r.result==TLK_R_BLOCKED);ota=false;
 connected=false;r=phone(TLK_OP_QUERY,0,NULL);assert(r.result==TLK_R_BLOCKED);connected=true;
 /* 3. Reboot: locked and dark before anything is drawn. */
 reset_world(true);c=boot();
 assert(c->svc.lock.state==TLK_DARK&&c->dark&&c->locked&&force_off_calls==1&&!screen);
 assert(lock_refuse_screen(1,1)&&!lock_refuse_screen(0,1));
 assert(lock_refuse_can_wakeup()&&lock_refuse_open_remote_audio()&&lock_refuse_open_recorder()&&lock_refuse_recall()&&lock_native_locked());
 assert(kws_off==1);
 /* Keys while dark: the double press, holds and five-press are blanked; the factory confirm and the 5 s hold reach
  * stock; back reaches stock while dark; the stock read ran every time (the button hub drains). */
 int calls=stock_key_calls;
 assert(key(0x45)==0&&key(0x46)==0&&key(0x42)==0&&key(0x43)==0&&key(0x3c)==0&&key(0x47)==0&&key(0x49)==0);
 assert(key(0x3d)==0x3d&&key(0x44)==0x44&&key(TIO_STOCK_KEY_BACK)==TIO_STOCK_KEY_BACK);
 assert(stock_key_calls==calls+10&&c->svc.lock.state==TLK_DARK&&!screen);
 /* Knob while dark: stock never runs, the topic is drained, the pending step cleared, nothing shown. */
 int16_t pending=5;memcpy(wheel_ctx+TIO_STOCK_ENCODER_STEP,&pending,2);calls=stock_wheel_calls;
 assert(wheel(-900,8)==0&&stock_wheel_calls==calls&&topic_n==0);memcpy(&pending,wheel_ctx+TIO_STOCK_ENCODER_STEP,2);assert(pending==0);
 assert(c->svc.lock.state==TLK_DARK&&!screen);
 /* 4. A press brings up the PIN screen: the gate opens, the cover goes up, the panel turns on. */
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY);
 assert(!c->dark&&screen&&covers==1&&c->view_open&&hidden_set>0&&!lock_refuse_screen(1,1)&&c->locked);
 assert(lock_cover_up()&&!lock_cover_gone()&&!lock_native_open());
 /* First press (device feedback 1): the wake press opened the PIN screen and the sync lit it (queue flushed); an impatient
  * second press and a turn inside the grace are dropped, so no digit is taken; after the grace a turn counts. */
 assert(c->svc.lock.lit&&c->svc.lock.lit_ms==ms);
 {int fl=flushes;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&wheel(-400,1)==0&&c->svc.lock.slot==0&&c->svc.lock.digit==0&&flushes==fl);}
 ms+=TLK_ENTRY_GRACE_MS;assert(wheel(-400,1)==0&&c->svc.lock.digit==1);assert(wheel(400,1)==0&&c->svc.lock.digit==0);
 /* 5. Digits by knob (one detent = one step; the topic samples are summed), wrong PIN, then the right one. */
 ms+=100;enter_pin(BAD);assert(c->svc.lock.state==TLK_WRONG&&c->svc.lock.rec.wrong==1&&files[0].exists);
 ms+=2000;do_tick();assert(c->svc.lock.state==TLK_ENTRY);
 /* The PIN screen came back after "Wrong PIN" and was lit again at that tick: the queue is flushed then, once. */
 assert(c->svc.lock.lit&&flushes==2);
 calls=stock_wheel_calls;ms+=100;enter_pin(PIN);assert(stock_wheel_calls==calls);
 assert(c->svc.lock.state==TLK_NOTICE&&c->svc.lock.notice==1&&!c->locked&&!lock_refuse_can_wakeup()&&flushes==3);   /* + the unlock flush */
 /* The screenshot's question: the lock is open here, but the notice still covers the page. When it goes, two frames with it may still
  * be on their way, and only a frame that was handed over after them counts. */
 assert(lock_native_open()&&lock_cover_up()&&!lock_cover_gone());frame_shown=11;frame_last=12;whole_draws=0;
 assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_UNLOCKED);   /* the press that dismisses the notice is consumed */
 do_tick();assert(cover_deletes==1&&hidden_clear>0&&kws_on==1);
 assert(!lock_cover_up()&&!lock_cover_gone());frame_shown=frame_last=12;do_tick();assert(!lock_cover_gone()&&!whole_draws);
 /* Frame 13 was drawn into the second memory: clean now, but the first memory still holds the notice. Stock clears its slots and
  * composes from there: not clean, and the page is drawn once more. */
 frame_shown=frame_last=13;assert(lock_cover_gone());do_tick();assert(lock_cover_gone()&&!whole_draws);
 frame_shown=frame_last=0;assert(!lock_cover_gone()&&whole_draws==1);frame_shown=frame_last=14;assert(lock_cover_gone());
 /* Dark and awake again with no tick between, as in deep sleep: the first look finds the panel on and a newer frame in the first memory.
  * That frame may have only its own change around the rest of the notice: not clean, one more whole page. */
 screen=false;assert(!lock_refuse_screen(0,2)&&!lock_refuse_screen(1,2));screen=frame_first=true;frame_shown=frame_last=15;do_tick();assert(whole_draws==2&&c->cover_drawn&&!lock_cover_gone());
 frame_first=false;frame_shown=frame_last=16;do_tick();assert(lock_cover_gone()&&whole_draws==2);
 /* A tick between stock's "on" and the panel's light keeps the mark until the panel is on. */
 screen=false;assert(!lock_refuse_screen(1,2));do_tick();assert(!lock_cover_gone()&&whole_draws==2);screen=frame_first=true;frame_shown=frame_last=17;do_tick();assert(whole_draws==3&&!lock_cover_gone());
 frame_first=false;frame_shown=frame_last=18;assert(lock_cover_gone()&&whole_draws==3);
 /* The same dark time while the gate can't find the lock (its anchor is displaced): the tick that puts the anchor back counts it as dark. */
 tio_key_interceptors=NULL;assert(!lock_refuse_screen(0,2)&&!lock_refuse_screen(1,2));frame_first=true;frame_shown=frame_last=19;do_tick();assert(lock_anchor_any()==c&&whole_draws==4&&!lock_cover_gone());
 frame_first=false;frame_shown=frame_last=20;assert(lock_cover_gone()&&whole_draws==4);
 /* The display goes dark and wakes with a frame that brings only its own change: the same, whatever memory that frame is in. */
 screen=false;do_tick();assert(!lock_cover_gone()&&whole_draws==4);screen=frame_first=true;frame_shown=frame_last=21;do_tick();assert(whole_draws==5&&!lock_cover_gone());
 /* A whole one in the first memory: clean for good, also when stock clears its slots or the display was dark. */
 frame_shown=frame_last=22;assert(lock_cover_gone());frame_shown=frame_last=0;do_tick();screen=false;do_tick();assert(!lock_refuse_screen(1,2));screen=true;do_tick();assert(lock_cover_gone()&&whole_draws==5);
 assert(key(0x45)==0x45);next_diff=1;assert(wheel(500,1)==1);   /* unlocked: stock again */
 /* 6. Idle lock through the screen gate: screen off, 5 min without use, a wake is refused and the tick locks. */
 screen=false;pmu+=299;assert(!lock_refuse_screen(1,2));pmu+=1;
 assert(lock_refuse_screen(1,2)&&c->lock_request);do_tick();assert(c->svc.lock.state==TLK_DARK&&c->dark&&lock_refuse_screen(1,2));
 /* Knob or key use keeps it unlocked. */
 /* Phone unlock while dark: the panel turns on with "Unlocked" in band B, the gates open at once; 2 s later the cover goes. */
 {int on=screen_on_calls,cov=covers;r=op(TLK_OP_UNLOCK,NULL);
  assert(r.result==TLK_R_OK&&c->svc.lock.state==TLK_UNLOCKED_MSG&&!c->dark&&!c->locked&&screen&&screen_on_calls>on&&covers==cov+1&&!lock_refuse_can_wakeup());
  ms+=100;do_tick();assert(!strcmp(shown(c->view.labels[TLV_B]),"Unlocked")&&c->svc.lock.lit);
  /* F2-3: shown TLK_UNLOCKED_SHOW_MS from the moment the panel was asked on, not from the phone's command. */
  ms+=TLK_UNLOCKED_SHOW_MS-200;do_tick();assert(c->svc.lock.state==TLK_UNLOCKED_MSG&&c->cover);
  ms+=200;do_tick();assert(c->svc.lock.state==TLK_UNLOCKED&&!c->cover&&screen);}
 assert(c->svc.lock.state==TLK_UNLOCKED&&!c->dark);
 /* The tick alone sees the clean frame, also over the end of the count; without a question in between. */
 assert(!lock_cover_up()&&c->cover_drawn);c->cover_frame=0xffffffffu;c->cover_dark=false;frame_shown=0xffffffffu;do_tick();assert(c->cover_drawn);frame_shown=1;do_tick();assert(!c->cover_drawn&&lock_cover_gone());
 /* A cover that goes between stock's "on" and the panel's light: that wake still counts as a dark time. */
 frame_shown=frame_last=4;assert(cover_make(c)==1);screen=false;assert(!lock_refuse_screen(1,2));cover_drop(c);screen=true;frame_shown=frame_last=5;assert(!lock_cover_gone()&&c->cover_drawn);
 frame_shown=frame_last=6;assert(lock_cover_gone()&&!c->cover_drawn);
 screen=false;pmu+=200;assert(key(TIO_STOCK_KEY_CONFIRM)==TIO_STOCK_KEY_CONFIRM);pmu+=200;assert(!lock_refuse_screen(1,2));
 /* An input after the idle time with the screen off locks first and is then handled as locked input. */
 screen=false;pmu+=300;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY&&screen);
 key(TIO_STOCK_KEY_BACK);assert(c->svc.lock.state==TLK_DARK);
 /* The same for a knob turn (1.0.7.22 Live Rewind): stock's read runs the screen-off crown wake inside it, so after the
  * idle time with the screen off the turn locks before stock's read and is drained, and the Live Rewind trigger gate
  * refuses as the assistant gate does. With the screen on (reading) past the idle time, stock reads and nothing refuses. */
 r=unlock();assert(c->svc.lock.state==TLK_UNLOCKED&&!lock_refuse_recall());
 {int sw=stock_wheel_calls;screen=false;do_tick();pmu+=300;
  assert(lock_refuse_recall()&&lock_refuse_can_wakeup()&&c->svc.lock.state==TLK_UNLOCKED);   /* refused before any input */
  next_diff=-1;assert(wheel(-400,2)==0&&stock_wheel_calls==sw&&topic_n==0&&c->svc.lock.state==TLK_DARK&&c->dark&&c->locked);
  next_diff=0;assert(lock_refuse_recall());}
 r=unlock();screen=true;do_tick();pmu+=400;
 {int sw=stock_wheel_calls;assert(!lock_refuse_recall());next_diff=1;assert(wheel(400,1)==1&&stock_wheel_calls==sw+1&&c->svc.lock.state==TLK_UNLOCKED);}
 pmu-=400;
 /* 7. Fold lock: fold seen by the gate as the panel goes off, unfold after the fold delay. */
 r=unlock();assert(c->svc.lock.state==TLK_UNLOCKED);
 folded=true;assert(!lock_refuse_screen(0,3)&&c->gate_fold_s==(uint32_t)pmu);
 pmu+=300;folded=false;assert(lock_refuse_screen(1,3)&&c->lock_request);do_tick();assert(c->svc.lock.state==TLK_DARK);
 /* A fold only the gate saw (no tick while folded): the first unfolded tick applies it before the screen-on request. */
 r=unlock();folded=true;screen=false;assert(!lock_refuse_screen(0,3));pmu+=300;folded=false;do_tick();assert(c->svc.lock.state==TLK_DARK);
 /* Folded and unfolded within the delay: stays unlocked. */
 r=unlock();folded=true;screen=false;do_tick();pmu+=10;folded=false;screen=true;assert(!lock_refuse_screen(1,3));do_tick();assert(c->svc.lock.state==TLK_UNLOCKED);
 /* The unfold window: after a fold past the delay the lock is taken at the first UI-thread step after stock's unfold (a
  * launcher message, which runs before stock's handler, or a key), not at the next tick; before that the wake gates refuse. */
 r=unlock();folded=true;screen=false;do_tick();pmu+=300;folded=false;
 assert(lock_refuse_can_wakeup()&&lock_refuse_open_recorder()&&lock_refuse_open_remote_audio()&&c->svc.lock.state==TLK_UNLOCKED);
 lock_boot_early();assert(c->svc.lock.state==TLK_DARK&&c->dark&&!c->lock_request);
 r=unlock();do_tick();assert(c->svc.lock.state==TLK_UNLOCKED);   /* no stale lock request after the unlock */
 folded=true;screen=false;do_tick();pmu+=300;folded=false;
 assert(key(TIO_STOCK_KEY_CONFIRM)==0&&tlk_locked(&c->svc.lock));
 r=unlock();do_tick();assert(c->svc.lock.state==TLK_UNLOCKED);
 /* Unlocked with the screen on past the idle time (reading): the wake gates do not refuse. */
 screen=true;do_tick();pmu+=400;assert(!lock_refuse_can_wakeup());pmu-=400;
 /* 8. A clock fault never keeps the glasses unlocked. */
 screen=false;pmu=0;assert(lock_refuse_screen(1,2));do_tick();assert(c->svc.lock.state==TLK_DARK);
 pmu=T0+5000;r=unlock();screen=false;pmu=(int64_t)1e12;assert(lock_refuse_screen(1,2));do_tick();assert(c->svc.lock.state==TLK_DARK);
 pmu=T0+6000;
 /* 9. Phone while locked: other families are refused (remote gate), TLK: answers; Lock now from the phone. */
 assert(lock_native_locked()&&!lock_native_open());r=unlock();assert(!lock_native_locked()&&lock_native_open()&&lock_dump_slot()==&c->dump&&!lock_dump_any()&&dump_ticks);
 assert(lock_shell_slot()==&c->shell&&!c->shell&&shell_ticks==dump_ticks);
 {static char block;void **slot=lock_refresh_slot();assert(slot==&c->refresh&&!*slot&&!lock_refresh_any());int n=refresh_ticks;do_tick();assert(refresh_ticks==n+1&&!refresh_seen);
  *slot=&block;do_tick();assert(refresh_ticks==n+2&&refresh_seen==&block&&lock_refresh_any()==&block);}
 r=op(TLK_OP_LOCK_NOW,NULL);assert(r.result==TLK_R_OK&&c->dark&&!screen&&!lock_native_open());
 /* 10. The anchor displaced (something inserted ahead of it): the tick goes dark while locked and puts it back. */
 static AnchorNode other;memset(&other,0,sizeof other);other.next=tio_key_interceptors;tio_key_interceptors=&other;
 assert(!lock_refresh_slot()&&!lock_refresh_any());   /* the refresh's slot through the anchor head only: never found by a search */
 assert(!lock_anchor_any()&&(lock_refuse_can_wakeup()==(ms<PENDING_UNTIL_MS)));{uint32_t m0=ms;ms=PENDING_UNTIL_MS;assert(!lock_refuse_can_wakeup());ms=m0;}int offs=force_off_calls,mt=media_ticks;
 screen=true;do_tick();assert(force_off_calls==offs+1&&!screen&&c->dark);   /* the screen gate could not see the lock: a panel stock lit meanwhile goes off */
 assert(lock_anchor_any()==c&&((AnchorNode *)tio_key_interceptors)->next==&other&&other.next==NULL);
 assert(media_ticks==mt+1&&!media_anchor);mt=media_ticks;do_tick();assert(media_ticks==mt+1&&media_anchor);   /* media sees the displacement of this tick, then the repaired anchor */
 /* 11. Wrong tries persist across a reboot and the delay continues. */
 r=unlock();r=op(TLK_OP_LOCK_NOW,NULL);
 for(int i=0;i<3;i++){key(TIO_STOCK_KEY_CONFIRM);enter_pin(BAD);ms+=2000;do_tick();if(c->svc.lock.state==TLK_ENTRY)key(TIO_STOCK_KEY_BACK);}
 assert(c->svc.lock.rec.wrong==3&&c->svc.lock.rec.delay_until==(uint32_t)pmu+30);
 reset_world(true);pmu=T0+6000+10;c=boot();assert(c->svc.lock.state==TLK_DARK&&c->svc.lock.rec.wrong==3);
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->svc.lock.state==TLK_WAITING&&screen);
 /* 12. Factory reset: the record becomes "off" in both banks, so the next boot is unlocked. */
 lock_on_factory_reset();reset_world(true);c=boot();assert(c->svc.lock.state==TLK_OFF&&!c->dark);
 /* 13. Both banks damaged: locked; a press shows "Use phone" and goes dark again; the phone unlocks and repairs. */
 r=op(TLK_OP_SET_PIN,&pin);files[0].data[9]^=1;files[1].data[9]^=1;files[1].exists=true;files[1].n=files[0].n;
 reset_world(true);c=boot();assert(c->svc.lock.state==TLK_DARK&&c->svc.lock.damaged);
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->svc.lock.state==TLK_USE_PHONE&&screen);ms+=2000;do_tick();assert(c->svc.lock.state==TLK_DARK&&!screen);
 r=unlock();assert(r.result==TLK_R_OK&&!c->locked);r=op(TLK_OP_SET_PIN,&pin);assert(!(r.flags&TLK_F_DAMAGED));
 reset_world(true);c=boot();assert(c->svc.lock.state==TLK_DARK&&!c->svc.lock.damaged);
 /* 14. The cover cannot be made (no sys layer): the backstop keeps the panel dark. */
 memset(display,0,sizeof display);ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->dark&&!screen&&c->svc.lock.state==TLK_DARK);
 /* 15. A stale key (LVGL re-presents the last key on every empty poll) is not an event: it neither keeps the glasses
  *     unlocked nor counts as a press while locked. */
 reset_world(true);c=boot();
 r=unlock();assert(c->svc.lock.state==TLK_UNLOCKED);ms+=100;
 assert(key(TIO_STOCK_KEY_CONFIRM)==TIO_STOCK_KEY_CONFIRM);
 screen=false;pmu+=300;for(int i=0;i<5;i++)assert(poll_empty()==TIO_STOCK_KEY_CONFIRM&&c->svc.lock.state==TLK_UNLOCKED);
 assert(lock_refuse_screen(1,2)&&c->lock_request);do_tick();assert(c->svc.lock.state==TLK_DARK);
 for(int i=0;i<5;i++){ms+=30;assert(poll_empty()==TIO_STOCK_KEY_CONFIRM);}
 assert(c->svc.lock.state==TLK_DARK&&!screen);
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY&&screen);   /* a real press still opens the PIN screen */
 /* 16. Boot from a wheel poll or a TLK: message works the same (whichever LVGL-thread call comes first). */
 reset_world(true);assert(!lock_anchor_any());{uint8_t wd[0x14]={0};lock_hook_wheel_read(NULL,wd);}c=lock_anchor_any();assert(c&&c->svc.lock.state==TLK_DARK);
 reset_world(true);r=phone(TLK_OP_QUERY,0,NULL);c=lock_anchor_any();assert(c&&(r.flags&TLK_F_LOCKED));
 /* 16a. The view opens after LVGL has laid out the cover (on 1.0.6.11 in the emulator a view opened in the same
  *      call as the cover read a 0x0 parent); a cover that is never laid out falls back to dark. Until the cover is laid
  *      out (drawn) the panel stays dark and gated, so it never lights on the frame stock drew under it. */
 reset_world(true);c=boot();layout_lag=1;int on16=screen_on_calls;
 assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY&&c->cover&&!c->view_open&&c->dark&&!screen&&screen_on_calls==on16&&lock_refuse_screen(1,1));
 do_tick();assert(c->view_open&&c->svc.lock.state==TLK_ENTRY&&!c->dark&&screen&&screen_on_calls==on16+1);
 reset_world(true);c=boot();layout_lag=1000;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&!c->view_open);
 for(int i=0;i<12;i++){ms+=250;do_tick();}assert(c->dark&&!c->cover&&!screen&&c->svc.lock.state==TLK_DARK);layout_lag=0;
 /* 16b. The early start (stream_register_shim, launcher messages) boots once and then only finds the state. */
 reset_world(true);lock_boot_early();c=lock_anchor_any();assert(c&&c->svc.lock.state==TLK_DARK&&c->dark);lock_boot_early();assert(lock_anchor_any()==c);
 /* 17. Storage not mounted at the first poll: Pending (dark, gated, every key and knob step dropped, no phone answer)
  *     until the first mounted read, which settles the boot by the normal table; never Pending again in that boot. */
 static File saved[2];memcpy(saved,files,sizeof files);
 reset_world(true);mounted=false;ms=1000;screen=true;c=boot();
 assert(c->pending&&c->svc.lock.state==TLK_DARK&&c->dark&&c->locked&&!screen&&lock_refuse_can_wakeup()&&lock_refuse_screen(1,0));
 {int k=stock_key_calls;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->pending&&c->svc.lock.state==TLK_DARK&&stock_key_calls==k+1);}   /* a press opens nothing */
 assert(key(0x3d)==0x3d);   /* the factory-reset confirm still reaches stock */
 assert(wheel(-400,1)==0&&c->svc.lock.state==TLK_DARK);
 {TLKCommand q={0};q.op=TLK_OP_QUERY;q.client=42;q.request=req++;uint8_t raw[32],wire[74];tlk_encode(raw,&q);tlk_carrier(wire,raw,false);int before=replies;assert(lock_native_message(wire,74)&&replies==before&&c->pending);}
 do_tick();assert(c->pending);ms+=250;mounted=true;do_tick();assert(c->pending);   /* checked once a second */
 ms+=1000;do_tick();assert(!c->pending&&c->svc.lock.state==TLK_DARK&&!c->svc.lock.damaged&&c->svc.lock.rec.enabled);   /* record: locked */
 mounted=false;read_fail=true;for(int i=0;i<5;i++){ms+=1000;do_tick();}assert(!c->pending&&!c->svc.lock.damaged);   /* never Pending again */
 /* Mounted late with no lock file: Off, and the panel the Pending dark turned off comes back. */
 reset_world(false);mounted=false;c=boot();assert(c->pending&&!screen);ms+=1000;do_tick();assert(c->pending);
 mounted=true;ms+=1000;int on=screen_on_calls;do_tick();assert(!c->pending&&c->svc.lock.state==TLK_OFF&&!c->dark&&!c->locked&&screen&&screen_on_calls==on+1);
 assert(!lock_refuse_can_wakeup()&&!lock_refuse_screen(1,0));
 /* Mounted at the first poll with no file: Off at once, no dark time, no statfs-driven retries. */
 reset_world(false);int fo=force_off_calls;c=boot();assert(!c->pending&&c->svc.lock.state==TLK_OFF&&force_off_calls==fo&&screen);
 int sc=statfs_calls;for(int i=0;i<5;i++){ms+=1000;do_tick();}assert(statfs_calls==sc);
 /* Mounted, but the read fails (I/O error): damaged, dark, the normal rule (no Pending). */
 reset_world(false);read_fail=true;c=boot();assert(!c->pending&&c->svc.lock.damaged&&c->svc.lock.state==TLK_DARK);read_fail=false;
 /* Never mounted within the first minute: Off (stated limit), panel back. */
 memcpy(files,saved,sizeof files);reset_world(true);mounted=false;c=boot();
 while(ms<PENDING_UNTIL_MS){ms+=1000;do_tick();}assert(!c->pending&&c->svc.lock.state==TLK_OFF&&screen);
 /* A phone message while Pending with storage now mounted settles first, then answers. */
 reset_world(true);mounted=false;c=boot();mounted=true;r=phone(TLK_OP_QUERY,0,NULL);assert(!c->pending&&(r.flags&TLK_F_LOCKED));
 /* statfs fails on a mounted volume (littlefs walks the volume for its size): a good record is still taken at boot. */
 memcpy(files,saved,sizeof files);reset_world(true);statfs_fail=true;c=boot();assert(!c->pending&&c->svc.lock.state==TLK_DARK&&c->svc.lock.rec.enabled);
 /* ... and no file with statfs failing: Pending, then Off at the cap (the volume cannot be shown mounted). */
 reset_world(false);statfs_fail=true;c=boot();assert(c->pending);while(ms<PENDING_UNTIL_MS){ms+=1000;do_tick();}assert(!c->pending&&c->svc.lock.state==TLK_OFF);
 /* Pending, then storage appears with a good record while statfs still fails: locked at the next check. */
 memcpy(files,saved,sizeof files);reset_world(true);mounted=false;c=boot();assert(c->pending);mounted=true;statfs_fail=true;ms+=1000;do_tick();assert(!c->pending&&c->svc.lock.state==TLK_DARK);
 /* Off after the cap, storage mounts later, the phone sets a PIN: the write goes above the old record's generation. */
 memcpy(files,saved,sizeof files);reset_world(true);mounted=false;c=boot();while(ms<PENDING_UNTIL_MS){ms+=1000;do_tick();}assert(c->svc.lock.state==TLK_OFF&&!c->svc.stored.generation);
 mounted=true;{TLKRecord old;TLRStored ost;assert(tlr_load(&tlr_io,&old,&ost)==TLK_LOAD_GOOD);
  TLKCommand q={0};q.pin[0]=9;q.pin[1]=9;q.pin[2]=9;q.pin[3]=9;r=op(TLK_OP_SET_PIN,&q);assert(r.result==TLK_R_OK&&c->svc.stored.generation==ost.generation+1);}
 reset_world(true);c=boot();{const uint8_t P9[4]={9,9,9,9};assert(c->svc.lock.state==TLK_DARK);assert(key(TIO_STOCK_KEY_CONFIRM)==0);enter_pin(P9);assert(c->svc.lock.state==TLK_UNLOCKED);}
 /* A Pending boot that settles Off does not switch the wake word on (stock does that at its next return to running). */
 reset_world(false);mounted=false;c=boot();do_tick();assert(c->kws_off);int on0=kws_on;mounted=true;ms+=1000;do_tick();assert(c->svc.lock.state==TLK_OFF&&kws_on==on0&&!c->kws_off);
 /* No lock object (not started, or the anchor displaced): the assistant gates refuse in the first minute only. */
 reset_world(true);assert(!lock_anchor_any());ms=5000;assert(lock_refuse_can_wakeup()&&lock_refuse_open_recorder()&&lock_refuse_recall()&&!lock_refuse_screen(1,0));
 ms=PENDING_UNTIL_MS;assert(!lock_refuse_can_wakeup()&&!lock_refuse_recall());
 /* 18. Factory reset with one bank write failing: the Off record still wins at the next boot, and the running lock is Off
  *     at once (no later write brings the old record back). */
 memcpy(files,saved,sizeof files);reset_world(true);c=boot();assert(c->svc.lock.state==TLK_DARK);
 fail_bank=1;lock_on_factory_reset();fail_bank=-1;assert(c->svc.lock.state==TLK_OFF&&!c->dark&&!c->locked);
 do_tick();reset_world(true);c=boot();assert(c->svc.lock.state==TLK_OFF);
 memcpy(files,saved,sizeof files);reset_world(true);c=boot();fail_bank=0;lock_on_factory_reset();fail_bank=-1;reset_world(true);c=boot();assert(c->svc.lock.state==TLK_OFF);
 /* 19. Band T of the PIN screen: time and battery from stock's getters, battery right-aligned; unknown shows --:-- and --%. */
 memcpy(files,saved,sizeof files);reset_world(true);c=boot();local_time=1800057600+3600*14+60*7;   /* 1800057600 is a midnight */battery_level=83;
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY&&c->view_open&&aligned_right>0);
 for(int i=0;i<4;i++)assert(cover_pad[i]==0);   /* no padding left on the cover, so the page sits on its corner */
 {int hit=0;for(unsigned i=TLV_M;i<=TLV_B;i++)for(int j=0;j<16;j++)if(centred[j]==c->view.labels[i]){hit++;break;}assert(hit==2);}   /* the message lines centred */
 assert(((uintptr_t)c&63)==0&&!unaligned_buffers);   /* the state block and every canvas buffer the view hands over are 64-byte aligned */
 ms+=3000;do_tick();   /* the hint covers band T for 3 s after the screen opens */
 assert(!strcmp(shown(c->view.labels[TLV_TIME]),"14:07")&&!strcmp(shown(c->view.labels[TLV_BATT]),"83%"));
 assert(invalidates>0);   /* the panel came on: the whole cover is redrawn */
 /* Read at most once a second: a tick 100 ms later still shows the old values, one a second later the new ones. */
 int tr=time_reads;battery_level=-1;local_time=0;ms+=100;do_tick();assert(time_reads==tr&&!strcmp(shown(c->view.labels[TLV_BATT]),"83%"));
 ms+=1000;do_tick();assert(time_reads==tr+1&&!strcmp(shown(c->view.labels[TLV_TIME]),"--:--")&&!strcmp(shown(c->view.labels[TLV_BATT]),"--%"));
 /* 20. Something stock adds to the sys layer over the PIN screen (a call view, a toast): the next sync closes the lock
  *     screen, drops the half-entered digits and goes dark; the next press opens it again on top. */
 ms+=100;assert(wheel(-400,1)==0&&key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.slot==1);
 int fo20=force_off_calls,del=cover_deletes;kid_add(foreign_obj);ms+=100;do_tick();
 assert(c->svc.lock.state==TLK_DARK&&c->dark&&!screen&&force_off_calls==fo20+1&&cover_deletes==del+1&&!c->cover&&c->locked&&lock_refuse_screen(1,1));
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY&&c->svc.lock.slot==0&&c->cover&&sys_kids[kids_n()-1]==cover_obj);
 ms+=100;do_tick();assert(c->svc.lock.state==TLK_ENTRY&&!c->dark);   /* on top again: stays up */
 /* Stock bringing an older child to the front counts the same. */
 kid_remove(foreign_obj);kid_add(foreign_obj);ms+=100;do_tick();assert(c->svc.lock.state==TLK_DARK&&c->dark);
 /* Unreadable children list: fail closed (dark). */
 kid_remove(foreign_obj);ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY);
 memset(sys_obj+TIO_STOCK_OBJ_SPEC_ATTR,0,sizeof(void *));ms+=100;do_tick();assert(c->svc.lock.state==TLK_DARK&&c->dark);
 sys_reset();kids_set(0);
 /* The failure notice is unlocked: something over it changes nothing. */
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY);enter_pin(BAD);ms+=2000;do_tick();enter_pin(PIN);
 assert(c->svc.lock.state==TLK_NOTICE);kid_add(foreign_obj);ms+=100;do_tick();assert(c->svc.lock.state==TLK_NOTICE&&!c->dark);kid_remove(foreign_obj);
 /* 14. Head motion: MOTION_ON sends "motion on" to the Bluetooth core (fire-and-forget, never waiting for queue room);
  * a send that is not queued refuses the op; "motion seen" counts as use only while motion is on; before MOTION_ON
  * (after every boot) it changes nothing. Built without the Bluetooth core module (-DTIO_BTH_MODULE=0: build.py, a tree
  * with no bth block) head motion is not offered: the status never claims it, MOTION_ON is refused with nothing sent,
  * and a stray "motion seen" changes nothing. */
#if !LOCK_MOTION
 reset_world(false);c=boot();r=op(TLK_OP_SET_PIN,&pin);assert(r.result==TLK_R_OK&&!(r.flags&TLK_F_MOTION_SUPPORTED)&&!(r.flags&TLK_F_MOTION));
 assert(!c->svc.motion_supported&&c->svc.motion_start==NULL);
 r=unlock();assert(c->svc.lock.state==TLK_UNLOCKED);
 neck_fail=false;neck_sends=0;r=op(TLK_OP_MOTION_ON,NULL);assert(r.result==TLK_R_REFUSED&&!(r.flags&(TLK_F_MOTION|TLK_F_MOTION_SUPPORTED))&&neck_sends==0&&!c->svc.motion_on);
 screen=false;pmu+=200;lock_motion_rx();do_tick();assert(c->svc.lock.state==TLK_UNLOCKED&&c->motion_seen==c->motion_rx);
 pmu+=100;assert(lock_refuse_screen(1,2));do_tick();assert(c->svc.lock.state==TLK_DARK);   /* the 300 s idle lock as without motion */
 tio_key_interceptors=NULL;lock_motion_rx();   /* no lock state found: dropped, no crash */
 reset_world(true);
#else
 reset_world(false);c=boot();r=op(TLK_OP_SET_PIN,&pin);assert(r.result==TLK_R_OK&&(r.flags&TLK_F_MOTION_SUPPORTED)&&!(r.flags&TLK_F_MOTION));
 lock_motion_rx();screen=false;do_tick();pmu+=299;assert(!lock_refuse_screen(1,2));pmu+=1;assert(lock_refuse_screen(1,2));do_tick();assert(c->svc.lock.state==TLK_DARK);
 r=unlock();assert(c->svc.lock.state==TLK_UNLOCKED);
 neck_fail=true;neck_sends=0;r=op(TLK_OP_MOTION_ON,NULL);assert(r.result==TLK_R_REFUSED&&!(r.flags&TLK_F_MOTION)&&neck_sends==1&&!c->svc.motion_on);
 neck_fail=false;r=op(TLK_OP_MOTION_ON,NULL);assert(r.result==TLK_R_OK&&(r.flags&TLK_F_MOTION)&&neck_sends==2&&c->svc.motion_on);
 {uint16_t ty;uint32_t w[3];memcpy(&ty,neck_last,2);memcpy(w,neck_last+4,12);assert(ty==8&&neck_last[2]==0&&neck_last[3]==0&&w[0]==8&&w[1]==0x314f4d54u&&w[2]==1);}
 screen=false;pmu+=200;lock_motion_rx();lock_motion_rx();do_tick();assert(c->svc.lock.state==TLK_UNLOCKED&&c->motion_seen==c->motion_rx);
 pmu+=200;assert(!lock_refuse_screen(1,2));do_tick();pmu+=100;assert(lock_refuse_screen(1,2));do_tick();assert(c->svc.lock.state==TLK_DARK);
 lock_motion_rx();pmu+=1;do_tick();assert(c->svc.lock.state==TLK_DARK);   /* motion never unlocks */
 r=op(TLK_OP_DISABLE,NULL);assert(r.result==TLK_R_OK&&c->svc.lock.state==TLK_OFF);neck_sends=0;r=op(TLK_OP_MOTION_ON,NULL);assert(r.result==TLK_R_REFUSED&&neck_sends==0);
 tio_key_interceptors=NULL;lock_motion_rx();   /* no lock state found: dropped, no crash */
 reset_world(true);
#endif
 /* 21. The wake lock (TMG17): taken once when a time-limited lock screen is lit, never on the failure notice, and released
  *     on every way out: PIN unlock, phone unlock ("Unlocked" holds it, then releases), entry timeout, covered close, fold,
  *     back to dark, phone lock now, disable. Never two at once, never a release of a token not held. */
 assert(!holds_held());
 memcpy(files,saved,sizeof files);reset_world(true);c=boot();assert(!c->hold&&!holds_held());
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY&&screen&&c->hold&&holds_held()==1);
 {int t0=hold_takes;for(int i=0;i<8;i++){ms+=250;do_tick();}assert(hold_takes==t0&&holds_held()==1);}   /* syncs do not take it again */
 ms+=TLK_ENTRY_TIMEOUT_MS;do_tick();assert(c->svc.lock.state==TLK_DARK&&!c->hold&&!holds_held()&&!screen);   /* 30 s untouched: dark, released */
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->hold);   /* turns and presses keep it up: the lock's 30 s runs from the last input */
 for(int i=0;i<5;i++){ms+=TLK_ENTRY_TIMEOUT_MS-1000;assert(wheel(-400,1)==0);do_tick();assert(c->svc.lock.state==TLK_ENTRY&&c->hold);}
 key(TIO_STOCK_KEY_BACK);assert(c->svc.lock.state==TLK_DARK&&!holds_held());   /* back from the first slot: dark */
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->hold);folded=true;do_tick();assert(c->svc.lock.state==TLK_DARK&&!holds_held());folded=false;do_tick();
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->hold);kid_add(foreign_obj);ms+=100;do_tick();assert(c->svc.lock.state==TLK_DARK&&!holds_held());kid_remove(foreign_obj);
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->hold);enter_pin(BAD);assert(c->svc.lock.state==TLK_WRONG&&holds_held()==1);   /* wrong PIN: same hold */
 ms+=2000;do_tick();assert(c->svc.lock.state==TLK_ENTRY&&holds_held()==1);enter_pin(PIN);
 assert(c->svc.lock.state==TLK_NOTICE&&!holds_held());   /* the notice holds nothing */
 key(TIO_STOCK_KEY_CONFIRM);do_tick();assert(c->svc.lock.state==TLK_UNLOCKED&&!holds_held());
 r=op(TLK_OP_LOCK_NOW,NULL);ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->hold);r=op(TLK_OP_LOCK_NOW,NULL);assert(c->dark&&!holds_held());
 r=op(TLK_OP_UNLOCK,NULL);assert(c->svc.lock.state==TLK_UNLOCKED_MSG&&holds_held()==1);   /* "Unlocked" (4-5 s) */
 ms+=TLK_UNLOCKED_SHOW_MS+100;do_tick();do_tick();assert(c->svc.lock.state==TLK_UNLOCKED&&!holds_held());
 r=op(TLK_OP_LOCK_NOW,NULL);ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->hold);r=op(TLK_OP_UNLOCK,NULL);do_tick();assert(holds_held()==1);
 r=op(TLK_OP_LOCK_NOW,NULL);ms+=100;key(TIO_STOCK_KEY_CONFIRM);assert(c->hold);r=op(TLK_OP_DISABLE,NULL);assert(c->svc.lock.state==TLK_OFF&&!holds_held());
 r=op(TLK_OP_SET_PIN,&pin);assert(hold_takes==hold_releases);
 /* 22. Focus mode ("Do Not Disturb") moves its overlay root to the top of the sys layer 3 s after the panel lights: the
  *     cover is moved back on top and redrawn, the PIN screen and its digits stay. Any other top child, a missing step in
  *     the manager -> overlay -> root chain, or a cover no longer in the list still closes to dark. */
 reset_world(true);c=boot();focus_reset(true);kid_add(focus_root_obj);
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY&&sys_kids[kids_n()-1]==cover_obj);
 ms+=TLK_ENTRY_GRACE_MS;assert(wheel(-400,1)==0&&wheel(-400,1)==0&&key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.slot==1);
 {int m0=moves,inv=invalidates,fo=force_off_calls;kid_remove(focus_root_obj);kid_add(focus_root_obj);ms+=250;do_tick();
  assert(moves==m0+1&&invalidates>inv&&sys_kids[kids_n()-1]==cover_obj&&c->svc.lock.state==TLK_ENTRY&&c->svc.lock.slot==1&&!c->dark&&force_off_calls==fo&&c->hold);}
 {const uint8_t rest[3]={0,0,5};for(unsigned i=0;i<3;i++){for(unsigned k=0;k<rest[i];k++)assert(wheel(-400,1)==0);assert(key(TIO_STOCK_KEY_CONFIRM)==0);}}
 assert(c->svc.lock.state==TLK_UNLOCKED&&!holds_held());   /* 2-0-0-5 after the raise: unlocked */
 r=op(TLK_OP_LOCK_NOW,NULL);
 #define FOCUS_CLOSES(setup) do{ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_ENTRY);int m0=moves;setup;kid_remove(focus_root_obj);kid_add(focus_root_obj);ms+=250;do_tick();\
  assert(moves==m0&&c->svc.lock.state==TLK_DARK&&c->dark&&!holds_held());focus_reset(true);}while(0)
 FOCUS_CLOSES(tio_focus_manager=NULL);
 FOCUS_CLOSES(memset(focus_mgr+TIO_STOCK_FOCUS_MGR_OVERLAY,0,sizeof(void *)));
 FOCUS_CLOSES(memset(focus_view+TIO_STOCK_FOCUS_OVERLAY_ROOT,0,sizeof(void *)));
 FOCUS_CLOSES(kid_remove(cover_obj));
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);{int m0=moves;kid_add(foreign_obj);ms+=250;do_tick();assert(moves==m0&&c->svc.lock.state==TLK_DARK&&!holds_held());kid_remove(foreign_obj);}
 /* The focus root under a foreign child: closes (only the overlay itself on top is raised over). */
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);kid_remove(focus_root_obj);kid_add(focus_root_obj);kid_add(foreign_obj);ms+=250;do_tick();assert(c->svc.lock.state==TLK_DARK);kid_remove(foreign_obj);
 /* 23. The failure notice goes dark TLK_ENTRY_TIMEOUT_MS after it was lit or last touched, once (no relight while stock
  *     keeps the panel off), stays the state, and the next press shows it again; a press then dismisses it. */
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);enter_pin(BAD);ms+=2000;do_tick();enter_pin(PIN);assert(c->svc.lock.state==TLK_NOTICE&&c->cover&&screen);
 ms+=100;do_tick();assert(c->svc.lock.lit&&!holds_held());
 screen=false;ms+=15000;do_tick();assert(screen&&c->cover);   /* inside its time: a stock turn-off is relit, as before */
 {int fo=force_off_calls,on=screen_on_calls;ms+=TLK_ENTRY_TIMEOUT_MS-15000;do_tick();
  assert(c->svc.lock.state==TLK_NOTICE&&c->svc.lock.notice_dark&&!c->cover&&!screen&&force_off_calls==fo+1&&!c->dark&&!c->locked);
  for(int i=0;i<40;i++){ms+=250;do_tick();}assert(screen_on_calls==on&&force_off_calls==fo+1&&!screen);   /* stays dark */
  assert(!lock_refuse_screen(1,1));}   /* unlocked: stock may light the panel */
 ms+=100;assert(key(0x47)==0&&key(0x48)==0&&c->svc.lock.state==TLK_NOTICE&&c->svc.lock.notice_dark&&!c->cover);   /* a crown press's first codes */
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_NOTICE&&!c->svc.lock.notice_dark&&c->cover&&screen);   /* shown again */
 assert(key(0x49)==0&&c->svc.lock.state==TLK_NOTICE);   /* its release */
 ms+=100;assert(key(TIO_STOCK_KEY_CONFIRM)==0&&c->svc.lock.state==TLK_UNLOCKED);do_tick();assert(!c->cover);
 /* 24. An undismissed notice comes back after the glasses lock again, with later wrong tries added; Dismiss on the phone ends
  *     it, up or dark, and leaves the panel as it is. */
 ms+=100;(void)op(TLK_OP_LOCK_NOW,NULL);key(TIO_STOCK_KEY_CONFIRM);enter_pin(BAD);ms+=2000;do_tick();folded=true;do_tick();
 r=op(TLK_OP_UNLOCK,NULL);assert(c->svc.lock.state==TLK_NOTICE&&c->svc.lock.notice==1);
 pmu+=c->svc.lock.rec.fold_min*60;folded=false;do_tick();assert(c->svc.lock.state==TLK_DARK&&c->dark&&c->locked&&!c->cover&&!screen);
 ms+=100;key(TIO_STOCK_KEY_CONFIRM);enter_pin(BAD);ms+=2000;do_tick();enter_pin(PIN);ms+=100;do_tick();
 assert(c->svc.lock.state==TLK_NOTICE&&c->svc.lock.notice==2&&!strcmp(shown(c->view.labels[TLV_B]),"2 wrong tries")&&!c->locked&&screen);
 r=op(TLK_OP_ACK_FAILURES,NULL);assert(r.result==TLK_R_OK&&r.unacked==0&&c->svc.lock.state==TLK_UNLOCKED&&!c->cover&&!c->locked&&!c->dark&&screen&&!holds_held());
 (void)op(TLK_OP_LOCK_NOW,NULL);ms+=100;key(TIO_STOCK_KEY_CONFIRM);enter_pin(BAD);ms+=2000;do_tick();enter_pin(PIN);ms+=100;do_tick();
 ms+=TLK_ENTRY_TIMEOUT_MS;do_tick();assert(c->svc.lock.state==TLK_NOTICE&&c->svc.lock.notice_dark&&!screen);
 {int on=screen_on_calls;r=op(TLK_OP_ACK_FAILURES,NULL);assert(c->svc.lock.state==TLK_UNLOCKED&&screen_on_calls==on&&!screen&&!c->locked);}
 assert(key(TIO_STOCK_KEY_CONFIRM)==TIO_STOCK_KEY_CONFIRM);   /* the next press is stock's */
 /* TMG24: a boot that gets neither a timer nor an anchor node gives back what it took, the media block included, and every
  * retry (each keypad read, here) does the same: no block is left behind. */
 {_Static_assert(sizeof(AnchorNode)!=MEDIA_STUB_BYTES,"the hook tells the anchor node from the media block by size");
  reset_world(true);assert(!lock_anchor_any());timer_fail=true;media_alloc=true;memalign_hook=no_anchor_node;free_hook=note_media_free;
  int b=media_boots;for(int i=0;i<3;i++){memset(lv_data,0,sizeof lv_data);lock_hook_key_read(NULL,lv_data);assert(!lock_anchor_any());}
  assert(media_boots==b+3&&media_made==3&&media_freed==3);for(unsigned i=0;i<media_made;i++)assert(!media_blocks[i]);
  timer_fail=false;media_alloc=false;memalign_hook=NULL;free_hook=NULL;media_made=media_freed=0;reset_world(true);}
 puts("PASS lock_native: boot off/locked/damaged, a running Live Rewind ended once per lock (phone, idle, fold, boot) after the gates and the dark panel, a running or waiting Muse voice turn cancelled the same way and none started while locked, the assistant's second recorder refused as its first, the Live Rewind trigger gate and the knob idle lock before stock's read, key consume-and-drop with 0x3d/0x44 to stock, knob drain, PIN entry and notice, idle and fold locks via the screen gate, clock faults, phone ops and gates, anchor repair, reboot during a delay, factory reset clear, cover backstop, view opened after the cover layout, early start, stale key not an event, boot from the first LVGL-thread call, Pending until the first mounted read (late mount locked/Off, never mounted, phone while Pending, no re-entry), gates refuse with no lock in the first minute, factory reset with a failed bank, first-press grace on the PIN screen, the phone's Unlocked lights the panel, head motion (MOTION_ON sent fire-and-forget or refused, motion seen as use only while on), wake lock taken once per lit lock screen and released on every way out, cover raised over the focus-mode overlay only, failure notice dark after its untouched time and shown again at the next press");
}
