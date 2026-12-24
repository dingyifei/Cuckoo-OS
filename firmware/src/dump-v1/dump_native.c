/* The stock side of the flash dump (docs/flash-dump-design.md) and of the screenshot (docs/screenshot-design.md): the
 * messages, the two gates, the one hook, and the dump_io_*
 * functions of dump_core.h. Nothing runs at boot or when a phone connects: the first HELLO or SHOT makes the state (kept in the
 * lock's heap state, as the music block is), and without it the hook and the clock return at once.
 *
 * Read only. The flash is reached through stock's NAND page read, its bad-block test and map lookup, and its NOR copy.
 * No erase, program, format, map or device-node entry of stock is bound in link.ld, no file is opened (folders and sizes
 * only), and tests/dump_readonly_test.py checks the built module for it. */
#include "dump_core.h"
#include "dump_native.h"
#include "dump_stock.h"
#include "battery_stock.h"
#include "../recovery-v1/refresh.h"
#include "../shell-v1/shell_core.h"   /* TSHState: is a session of the glasses shell open */
#include <string.h>
#define NOT_FROM_HERE (-1)
#ifndef TMG4_INPUT_SHA_BYTES
#define TMG4_INPUT_SHA_BYTES {0}
#endif
static const uint8_t build_id[32]=TMG4_INPUT_SHA_BYTES;   /* the running build's identity (build.py stamp_text) */
/* ---------------------------------------------------------------- messages and the clock, UI thread */
static bool linked(void){
 void *m=nav_monitors(),*l=m?nav_link(m):NULL,*sys=m?fm_system(m):NULL;
 return l&&sys&&tgr_ota_status(sys)==0&&nav_bonded(l)&&nav_connection(TIO_STOCK_LINK_CONNECTED);   /* as the battery readout's gate */
}
/* Both gauges must give a temperature, and neither may be too warm. No record (the gauge did not answer when the glasses
 * started), ship mode, a failed read and a value no battery has are NO_TEMP, never a pass. A read that fails at once is
 * tried again; one that blocked is not, for this is the UI thread. */
static bool temperature(void *dev,int *out){
 if(!dev||!gauge_awake(dev))return false;
 for(unsigned i=0;i<3;i++){
  uint16_t v=0;uint32_t t=stream_tick();
  if(!gauge_read_raw(dev,GAUGE_TEMP,&v)){*out=(int16_t)v;return v!=0xffffu&&*out>=TDD_TEMP_MIN;}
  if((uint32_t)(stream_tick()-t)>20)return false;
 }
 return false;
}
static unsigned warmth(void){
 int l=0,r=0;bool left=temperature(gauge_dev_left(),&l),right=temperature(gauge_dev_right(),&r);
 if((left&&l>TDD_TEMP_MAX)||(right&&r>TDD_TEMP_MAX))return TDD_R_HOT;
 return left&&right?TDD_R_OK:TDD_R_NO_TEMP;
}
static bool powered(void){
 void *m=nav_monitors(),*b=m?fm_battery_monitor(m):NULL;if(b&&fm_battery_level(b)>=TDD_BATTERY_MIN)return true;
 return gauge_charger_type()!=0;   /* 0: no source */
}
unsigned dump_io_gate(void){
 if(!linked())return TDD_R_BLOCKED;
 if(!lock_native_open())return TDD_R_LOCKED;
 if(stream_tick()<TDD_UPTIME_MS)return TDD_R_EARLY;
 if(!powered())return TDD_R_BATTERY;
 if(br_copy_question())return TDD_R_BLOCKED;   /* the backup refresh is running: a copy now would mix two states. Asked at every command
                                                  and each second of an open segment, so a segment ends if a worker appears */
 return warmth();   /* last, so NO_TEMP means that everything else passed */
}
/* The screenshot's gate: the same link, update, lock and refresh rules, and none of the three that protect a long reading of the
 * flash (uptime, battery, temperature). Before the boot guard's decision, about 30 s after a start, it is open. */
#if TIO_BOARD
extern bool tb_guard_off(void);   /* board-emu-v2/tb_guard.c: this boot's guard decision exists and is off */
#endif
static bool shell_open(void){void **slot=lock_shell_slot();const TSHState *s=slot?*slot:NULL;return s&&(s->session||__atomic_load_n(&s->busy,__ATOMIC_ACQUIRE));}
unsigned dump_io_shot_gate(void){
 if(!linked())return TDD_R_BLOCKED;
 if(!lock_native_open()||lock_cover_up())return TDD_R_LOCKED;
#if TIO_BOARD
 if(tb_guard_off())return TDD_R_OFF;
#endif
 if(br_copy_question())return TDD_R_BLOCKED;
 return shell_open()?TDD_R_BUSY:TDD_R_OK;
}
bool dump_native_message(const uint8_t *data,unsigned bytes){
 uint8_t raw[32];if(!tdd_uncarrier(data,bytes,raw,false))return false;
 TDDCommand q;void **slot=lock_dump_slot();if(!slot||!tdq_decode(raw,sizeof raw,&q))return true;
 /* The slot itself, not a copy: a SHOT posts a job, and the job's thread, which looks there for the state, runs before the post returns. */
 TDDReply r;if(dump_command((TDDState **)slot,&q,&r))dump_io_reply(&r);
 return true;
}
void dump_native_tick(void *state){dump_tick(state);}
/* ---------------------------------------------------------------- the hook, frame-receive thread */
/* Stands for stock's sender entry at its one call (edit 'Call site dump_select'). A message whose uuid is not ours goes to
 * stock untouched. Ours is copied into a job and never reaches stock: stock would stop its own timer for it. */
void dump_hook_select(void *message){
 const uint8_t *m=message,*body;uint32_t kind;memcpy(&kind,m+TIO_STOCK_FILE_MSG_KIND,sizeof kind);memcpy(&body,m+TIO_STOCK_FILE_MSG_BODY,sizeof body);
 const char *uuid=NULL;
 if(body&&(kind==FILE_INFO_ACK||kind==FILE_CHUNK_REQ||kind==FILE_RECV_STATE))memcpy(&uuid,body+TIO_STOCK_FILE_BODY_UUID,sizeof uuid);
 for(unsigned i=0;i<sizeof TDP_UUID_PREFIX-1;i++)if(!uuid||uuid[i]!=TDP_UUID_PREFIX[i]){stock_ft_select(message);return;}
 TDDJob j;memset(&j,0,sizeof j);
 for(unsigned i=0;uuid[i];i++){if(i>=TDP_UUID_BYTES-1)return;j.uuid[i]=uuid[i];}   /* longer than any of ours */
 if(!lock_dump_any()||kind==FILE_INFO_ACK)return;
 if(kind==FILE_CHUNK_REQ){
  uint32_t high;memcpy(&high,body+TIO_STOCK_FILE_REQ_START+4,sizeof high);if(high)return;
  memcpy(&j.id,body+TIO_STOCK_FILE_REQ_ID,sizeof j.id);memcpy(&j.offset,body+TIO_STOCK_FILE_REQ_START,sizeof j.offset);
  memcpy(&j.length,body+TIO_STOCK_FILE_REQ_SIZE,sizeof j.length);
 }
 (void)dump_io_post(kind==FILE_CHUNK_REQ?DUMP_JOB_CHUNK:DUMP_JOB_STATE,&j);
}
/* ---------------------------------------------------------------- jobs, rnlink's control thread */
static void run(uint8_t code,void *arg){dump_job(lock_dump_any(),code,arg);}
bool dump_io_post(uint8_t code,const TDDJob *j){
 TDDJob *copy=NULL;if(j){copy=stream_memalign(8,sizeof *copy);if(!copy)return false;*copy=*j;}
 if(!stock_ctl_post(run,code,copy,copy?(int)sizeof *copy:0,0))return true;   /* that thread frees the copy after the call */
 if(copy)stream_free(copy);
 return false;
}
uint32_t dump_io_ms(void){return stream_tick();}
uint32_t dump_io_random(void){return tap_random();}
void *dump_io_alloc(size_t align,size_t bytes){return stream_memalign(align,bytes);}
void dump_io_free(void *p){stream_free(p);}
void *dump_io_big(size_t bytes){return stock_rnl_alloc(bytes);}
void dump_io_big_free(void *p){stock_rnl_free(p);}
/* Stock's sender refuses a new file while its "start asked for" byte is set, and runs no file while its "sending" byte is
 * clear. The dump sets the first, on the thread that starts stock's own files, only when both are clear. Both addresses
 * are read from the literal pools of stock's own code. */
bool dump_io_hold(bool take){
 volatile uint8_t *asked=dump_literal(stock_ft_asked_ldr),*state=dump_literal(stock_ft_state_ldr);if(!asked||!state)return false;
 if(!take){*asked=0;return true;}
 if(*asked||state[TIO_STOCK_FILE_SENDING])return false;
 *asked=1;return true;
}
void dump_io_fast(bool on){stock_ft_interval(on?0x0c:0x30);}   /* stock's own two values, at its file's start and end */
bool dump_io_send(const uint8_t *p,size_t n){return tdp_rnlink_send(FILE_BUSINESS,p,(unsigned)n,NULL)>=0;}
void dump_io_reply(const TDDReply *r){
 uint8_t raw[32],out[74];tdr_encode(raw,r);tdd_carrier(out,raw,true);(void)tdp_rnlink_send(TIO_STOCK_RNLINK_BUSINESS,out,sizeof out,NULL);
}
/* ---------------------------------------------------------------- the display, read only */
_Static_assert(TIO_STOCK_LCD_MARGIN+TDD_SHOT_ROW+TIO_STOCK_LCD_MARGIN==TIO_STOCK_LCD_ROW_BYTES,"a row is margin, picture, margin");
static uint32_t word(const volatile uint8_t *p,uint32_t at){return *(const volatile uint32_t *)(p+at);}
bool dump_io_screen(TDDScreen *s){
 memset(s,0,sizeof *s);s->stride=TIO_STOCK_LCD_ROW_BYTES;s->margin=TIO_STOCK_LCD_MARGIN;
 s->main=screen_literal(stock_lcd_main_ldr);s->left=screen_literal(stock_lcd_left_ldr);s->right=screen_literal(stock_lcd_right_ldr);
 const volatile uint8_t *state=screen_literal(stock_lcd_state_ldr),*frames=screen_literal(stock_lcd_frames_ldr),*busy=screen_literal(stock_lcd_busy_ldr),
  *compose=screen_literal(stock_lcd_compose_ldr),*panel=screen_literal(stock_lcd_panel_ldr);
 if(!s->main||!s->left||!s->right||!state||!frames||!busy||!compose||!panel)return false;
 /* The clock first: a compose that begins after this line gives the second look another reading, and one that began before it
  * shows in the words below until its frame is out. The other way round it could begin and end unseen. */
 s->compose=word(compose,0);
 s->panel=panel[TIO_STOCK_LCD_PANEL_ON];s->waiting=word(frames,TIO_STOCK_LCD_WAITING);s->refresh=word(frames,TIO_STOCK_LCD_REFRESH);
 s->busy=word(busy,0);
 s->frame=s->last=word(frames,TIO_STOCK_LCD_FRAME_NUMBER);
 if(s->waiting>1)s->last=word(frames,TIO_STOCK_LCD_FRAME_BYTES+TIO_STOCK_LCD_FRAME_NUMBER);   /* two slots, never more than two frames */
 /* Whose memory: only while the slot still holds the same frame, as stock can move or clear its slots at any moment. */
 uint32_t from=word(frames,TIO_STOCK_LCD_FRAME_FROM);s->first=from==word(frames,TIO_STOCK_LCD_FIRST_MEMORY)&&word(frames,TIO_STOCK_LCD_FRAME_NUMBER)==s->frame;
 s->selector=state[TIO_STOCK_LCD_SELECTOR];s->eyes=state[TIO_STOCK_LCD_EYES];s->panel_row=(int8_t)state[TIO_STOCK_LCD_PANEL_ROW];
 s->shift_left=(int8_t)state[TIO_STOCK_LCD_SHIFT_LEFT];s->shift_right=(int8_t)state[TIO_STOCK_LCD_SHIFT_RIGHT];
 return true;
}
void dump_native_frames(TDNFrames *f){TDDScreen s;(void)dump_io_screen(&s);*f=(TDNFrames){.shown=s.frame,.last=s.last,.first=s.first,.panel=s.panel!=0};}
bool dump_io_uncovered(void){return lock_cover_gone();}
void dump_io_build(char out[8]){for(unsigned i=0;i<4;i++)tdp_hex(out+2*i,build_id[i],2);}
/* ---------------------------------------------------------------- the flash */
void *dump_io_nand(void){
 void *node=NULL,*dev=NULL;if(stock_find_mtd("/dev/bes_nand",&node)||!node)return NULL;
 memcpy(&dev,(uint8_t *)node+TIO_STOCK_INODE_DEVICE,sizeof dev);stock_inode_release(node);
 uint32_t total=0,block=0,page=0;
 if(!dev||stock_nand_geometry(NAND_ID,&total,&block,&page,NULL,NULL))return NULL;
 return total==TDD_NAND_BYTES&&block==TDD_PAGE*TDD_BLOCK_PAGES&&page==TDD_PAGE?dev:NULL;
}
/* Stock's own order for one page (its block read): the device's lock, the map, the page read, the lock back. */
unsigned dump_io_nand_page(void *nand,unsigned block,unsigned page,bool logical,uint8_t *out){
 if(block>=TDD_NAND_BLOCKS||page>=TDD_BLOCK_PAGES)return DUMP_PAGE_LOST;
 stock_nand_lock(nand);
 unsigned at=logical?stock_nand_map(block):block;int r=NOT_FROM_HERE;
 if(at<TDD_NAND_BLOCKS)r=stock_nand_read(NAND_ID,at,page,0,out,TDD_PAGE);
 stock_nand_unlock(nand);
 return r==0?DUMP_PAGE_OK:r==NAND_CORRECTED?DUMP_PAGE_CORRECTED:DUMP_PAGE_LOST;
}
bool dump_io_nand_bad(void *nand,unsigned block){
 if(block>=TDD_NAND_BLOCKS)return false;
 stock_nand_lock(nand);int bad=stock_nand_bad(NAND_ID,block);stock_nand_unlock(nand);return bad!=0;
}
unsigned dump_io_nand_map(void *nand,unsigned block){
 if(!block||block>=tdd_regions[TDD_REGION_SPARE].first)return 0xffffu;
 stock_nand_lock(nand);unsigned at=stock_nand_map(block);stock_nand_unlock(nand);return at;
}
bool dump_io_nor(uint32_t offset,void *out,size_t n){
 if(offset>=TDD_NOR_BYTES||n>TDD_NOR_BYTES-offset||n>4096)return false;   /* stock holds interrupts below its level for the copy: keep it short */
 return stock_nor_read(NOR_WINDOW+offset,out,n)==0;
}
/* ---------------------------------------------------------------- folders and sizes */
bool dump_io_volume(const char *path,uint32_t out[4]){
 uint32_t w[16]={0};if(tap_fs_statfs(path,w)||!w[0]||!w[2])return false;out[0]=w[2];out[1]=w[4];out[2]=w[6];out[3]=w[8];return true;
}
void *dump_io_dir(const char *path){return stock_opendir(path);}
const char *dump_io_dir_next(void *dir,bool *directory){
 const uint8_t *e=stock_readdir(dir);if(!e)return NULL;*directory=*e==TIO_STOCK_DIRENT_FOLDER;return (const char *)e+TIO_STOCK_DIRENT_NAME;
}
void dump_io_dir_end(void *dir){(void)stock_closedir(dir);}
bool dump_io_file_bytes(const char *path,uint32_t *bytes){
 uint32_t s[STAT_WORDS]={0};if(stock_stat(path,s))return false;
 memcpy(bytes,(uint8_t *)s+TIO_STOCK_STAT_BYTES,sizeof *bytes);return true;
}
void dump_io_note(const char *what,const TDDSegment *x,unsigned value){
 native_log(1,0,0,0,"[TurboDump] %s region=%u offset=%x length=%x corrected=%u lost=%u value=%u",what,x->s.region,(unsigned)x->s.offset,(unsigned)x->s.length,(unsigned)x->s.corrected,(unsigned)x->s.lost,value);
}
