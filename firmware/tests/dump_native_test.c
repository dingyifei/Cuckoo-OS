/* Host test of the flash dump's stock side (src/dump-v1/dump_native.c) against stubs: the gate, the message and its one
 * reply, the hook's forwarding, jobs, the hold on stock's file sender, the page read's order and bounds, the NOR slice bounds, the literal decoder. Host
 * pointers are 64 bits, so a message's uuid pointer covers the id field after it: the id is compared with those bytes. */
#include <stdbool.h>
#include <stdint.h>
#include "dump_stock.h"
/* dump_io_hold finds stock's two bytes through dump_literal, which accepts AP RAM addresses only, so no host memory. While
 * HoldTest is set the two labels lead to Asked and State here; otherwise, and for every other label, the real decoder answers. */
static bool HoldTest;static uint8_t Asked,State[TIO_STOCK_FILE_SENDING+2];
static void *hold_literal(const uint8_t *ins){if(HoldTest&&ins==stock_ft_asked_ldr)return &Asked;if(HoldTest&&ins==stock_ft_state_ldr)return State;return dump_literal(ins);}
#define dump_literal hold_literal
#include "../src/dump-v1/dump_native.c"
#undef dump_literal
#include <stdio.h>
#include <stdlib.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
static int Any,Mon,Ota,Level=80,Charger,Bonded=1,Connected=1,Open=1,Raw[2]={25*256,25*256},Awake=1,ReadFails,NoLeft,NoRight,Reads;static uint32_t Ms=400000,ReadTakes;static void *Slot;static void *SlotPtr=&Slot;
/* Each getter has its own object and takes only its own: the battery monitor comes from the monitors, not from the system. */
static int Monitors,Link,System,Battery,NoBattery;void *nav_monitors(void){return Mon?NULL:&Monitors;}void *nav_link(void *m){CHECK(m==&Monitors);return &Link;}void *fm_system(void *m){CHECK(m==&Monitors);return &System;}void *fm_battery_monitor(void *m){CHECK(m==&Monitors);return NoBattery?NULL:&Battery;}
int fm_battery_level(void *b){CHECK(b==&Battery);return Level;}int nav_connection(unsigned b){return b==TIO_STOCK_LINK_CONNECTED&&Connected;}unsigned tgr_ota_status(void *s){CHECK(s==&System);return (unsigned)Ota;}bool nav_bonded(void *l){CHECK(l==&Link);return Bonded;}
void *gauge_dev_left(void){return NoLeft?NULL:&Raw[0];}void *gauge_dev_right(void){return NoRight?NULL:&Raw[1];}bool gauge_awake(void *d){(void)d;return Awake;}int gauge_read_raw(void *d,unsigned r,uint16_t *o){CHECK(r==0x1b);Reads++;Ms+=ReadTakes;if(ReadFails){if(ReadFails<9)ReadFails--;return -5;}*o=(uint16_t)*(int *)d;return 0;}int gauge_charger_type(void){return Charger;}
void *stream_memalign(size_t a,size_t n){void *p;CHECK(!posix_memalign(&p,a<8?8:a,n));return p;}void stream_free(void *p){free(p);}uint32_t stream_tick(void){return Ms;}uint32_t tap_random(void){return 7;}
void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *f,...){(void)a;(void)b;(void)c;(void)d;(void)f;}
static int Refresh;bool br_copy_question(void){return Refresh;}bool lock_native_open(void){return Open;}void **lock_dump_slot(void){return SlotPtr;}void *lock_dump_any(void){return Slot;}
static unsigned Forwarded,Posts,PostFails;static TDDJob Last;static uint8_t LastCode;static void (*LastFn)(uint8_t,void *);static int LastBytes;
void stock_ft_select(void *m){(void)m;Forwarded++;}static unsigned Interval;void stock_ft_interval(unsigned u){CHECK(u==0x0c||u==0x30);Interval=u;}
int stock_ctl_post(void (*f)(uint8_t,void *),uint8_t c,void *a,int n,uint8_t q){CHECK(!q);if(PostFails)return -1;Posts++;LastFn=f;LastCode=c;LastBytes=n;if(a){CHECK(n==sizeof Last);memcpy(&Last,a,sizeof Last);free(a);}else CHECK(!n);return 0;}
static uint8_t Sent[128];static unsigned SentBytes,SentOn,Sends;int tdp_rnlink_send(unsigned b,const uint8_t *p,unsigned n,void *x){(void)x;Sends++;SentOn=b;SentBytes=n;memcpy(Sent,p,n<128?n:128);return 0;}
void *stock_rnl_alloc(size_t n){return malloc(n);}void stock_rnl_free(void *p){free(p);}
static char Order[64];static void mark(char c){size_t n=strlen(Order);if(n<63)Order[n]=c;}
void stock_nand_lock(void *d){(void)d;mark('L');}void stock_nand_unlock(void *d){(void)d;mark('U');}static unsigned MapTo=0;unsigned stock_nand_map(unsigned l){mark('m');return MapTo?MapTo:l;}
static int PageResult;static unsigned PageBlock;int stock_nand_read(unsigned id,unsigned b,unsigned p,unsigned c,void *o,unsigned n){(void)o;CHECK(id==2&&b<1024&&p<64&&!c&&n==2048);PageBlock=b;mark('r');return PageResult;}
int stock_nand_bad(unsigned id,unsigned b){CHECK(id==2&&b<1024);mark('b');return 0;}
static struct {uint8_t pad[TIO_STOCK_INODE_DEVICE];void *dev;} Node;static int Refs,Block=0x20000;int stock_find_mtd(const char *p,void **n){CHECK(!strcmp(p,"/dev/bes_nand"));Refs++;*n=&Node;return 0;}void stock_inode_release(void *n){CHECK(n==&Node);Refs--;}
int stock_nand_geometry(unsigned id,uint32_t *t,uint32_t *b,uint32_t *p,uint32_t *s,uint32_t *d){CHECK(id==2&&!s&&!d);*t=0x8000000;*b=(uint32_t)Block;*p=2048;return 0;}
static unsigned NorReads;int stock_nor_read(uint32_t a,void *o,size_t n){(void)o;CHECK(a>=0x30000000u&&a+n<=0x31000000u&&n<=4096);NorReads++;return 0;}
int tap_fs_statfs(const char *p,void *o){(void)p;uint32_t *w=o;w[0]=1;w[2]=4096;w[4]=9;w[6]=8;w[8]=7;return 0;}void *stock_opendir(const char *p){(void)p;return &Any;}static uint8_t Entry[8]={4,'a','b',0};void *stock_readdir(void *d){(void)d;return Entry;}int stock_closedir(void *d){(void)d;return 0;}
int stock_stat(const char *p,void *o){(void)p;uint32_t n=1234;memcpy((uint8_t *)o+TIO_STOCK_STAT_BYTES,&n,sizeof n);return 0;}
/* 16-bit LDR r3,[pc,#4] at +0 of a 4-aligned block: the word at +8. */
const uint8_t __attribute__((aligned(4))) stock_ft_asked_ldr[16]={1,0x4b,0,0,0,0,0,0,0x34,0x54,0x5c,0x19},stock_ft_state_ldr[16]={1,0x4b,0,0,0,0,0,0,0x78,0x56,0x34,0x42};
static unsigned hello(uint8_t *reply_result){uint8_t raw[32],wire[74];TDDReply r;TDDCommand q={.op=TDD_OP_HELLO,.sequence=1};tdq_encode(raw,&q);tdd_carrier(wire,raw,false);unsigned was=Sends;CHECK(dump_native_message(wire,74));if(Sends==was)return 0;CHECK(SentOn==15&&SentBytes==74&&tdd_uncarrier(Sent,74,raw,true)&&tdr_decode(raw,32,&r));*reply_result=r.result;return 1;}
int main(void){
 uint8_t r=99;Node.dev=&Any;
 /* Nothing exists before the first HELLO: the clock and the hook return at once, and the hook still forwards. */
 dump_native_tick(NULL);uint8_t body[64]={0},msg[64]={0};char id[33],other[33]="0123456789abcdef0123456789abcdef";tdp_uuid(id,1,2);
 uint32_t kind=FILE_CHUNK_REQ,start=4096,size=40960;const char *u=id;const uint8_t *b=body;memcpy(msg+TIO_STOCK_FILE_MSG_KIND,&kind,4);memcpy(msg+TIO_STOCK_FILE_MSG_BODY,&b,sizeof b);memcpy(body+TIO_STOCK_FILE_BODY_UUID,&u,sizeof u);memcpy(body+TIO_STOCK_FILE_REQ_START,&start,4);memcpy(body+TIO_STOCK_FILE_REQ_SIZE,&size,4);
 dump_hook_select(msg);CHECK(!Forwarded&&!Posts);   /* ours, but no session was ever made: dropped */
 /* The gate, one condition at a time. */
 struct {int *what,bad,good;unsigned result;} g[]={{&Mon,1,0,TDD_R_BLOCKED},{&Ota,1,0,TDD_R_BLOCKED},{&Bonded,0,1,TDD_R_BLOCKED},{&Connected,0,1,TDD_R_BLOCKED},{&Open,0,1,TDD_R_LOCKED},{&Level,19,80,TDD_R_BATTERY},{&Refresh,1,0,TDD_R_BLOCKED},{&Raw[0],40*256+1,25*256,TDD_R_HOT},{&Raw[1],41*256,25*256,TDD_R_HOT},{&Awake,0,1,TDD_R_NO_TEMP},{&ReadFails,9,0,TDD_R_NO_TEMP},
  {&NoLeft,1,0,TDD_R_NO_TEMP},{&NoRight,1,0,TDD_R_NO_TEMP},{&Raw[0],0xffff,25*256,TDD_R_NO_TEMP},{&Raw[1],0x8000,25*256,TDD_R_NO_TEMP}};
 for(size_t i=0;i<sizeof g/sizeof *g;i++){*g[i].what=g[i].bad;CHECK(hello(&r)&&r==g[i].result&&!Slot);*g[i].what=g[i].good;}
 /* A gauge that reads hot refuses as hot also when the other one cannot be read; each is tried three times at most, once when the read blocked. */
 NoRight=1;Raw[0]=41*256;CHECK(hello(&r)&&r==TDD_R_HOT&&!Slot);NoRight=0;Raw[0]=25*256;NoLeft=1;Raw[1]=41*256;CHECK(hello(&r)&&r==TDD_R_HOT&&!Slot);NoLeft=0;Raw[1]=25*256;
 Reads=0;ReadFails=9;CHECK(hello(&r)&&r==TDD_R_NO_TEMP&&Reads==6);Reads=0;ReadTakes=21;CHECK(hello(&r)&&r==TDD_R_NO_TEMP&&Reads==2);ReadTakes=0;ReadFails=2;Reads=0;CHECK(dump_io_gate()==TDD_R_OK&&Reads==4&&!ReadFails);
 Raw[0]=40*256;Raw[1]=-10*256;CHECK(dump_io_gate()==TDD_R_OK);Raw[0]=Raw[1]=25*256;
 /* Power: 20 % is enough without a charger, 19 % is not, and a charger is enough at any level. No battery monitor: only the charger counts. */
 struct {int none,level,charger;unsigned result;} p[]={{0,80,0,TDD_R_OK},{0,20,0,TDD_R_OK},{0,19,0,TDD_R_BATTERY},{0,0,0,TDD_R_BATTERY},{0,-1,0,TDD_R_BATTERY},{0,5,1,TDD_R_OK},{0,5,2,TDD_R_OK},{1,80,0,TDD_R_BATTERY},{1,80,1,TDD_R_OK}};
 for(size_t i=0;i<sizeof p/sizeof *p;i++){NoBattery=p[i].none;Level=p[i].level;Charger=p[i].charger;CHECK(dump_io_gate()==p[i].result);}
 NoBattery=0;Level=80;Charger=0;
 Ms=299999;CHECK(hello(&r)&&r==TDD_R_EARLY&&!Slot);Ms=300000;Level=5;Charger=1;CHECK(hello(&r)&&r==TDD_R_OK&&Slot);Level=80;Charger=0;
 SlotPtr=NULL;CHECK(!hello(&r));SlotPtr=&Slot;uint8_t junk[74]={8,1,16,127,26,68,'T','B','Q',':'};CHECK(!dump_native_message(junk,74)&&!dump_native_message(junk,10));junk[7]='D';junk[8]='Q';unsigned was=Sends;CHECK(dump_native_message(junk,74)==false&&Sends==was);
 /* The hook: our uuid becomes a job and never reaches stock; everything else reaches stock once, unchanged. */
 dump_hook_select(msg);CHECK(!Forwarded&&Posts==1&&LastCode==DUMP_JOB_CHUNK&&!strcmp(Last.uuid,id)&&Last.offset==4096&&Last.length==40960&&!memcmp(&Last.id,body+TIO_STOCK_FILE_REQ_ID,4));
 uint32_t high=1;memcpy(body+TIO_STOCK_FILE_REQ_START+4,&high,4);dump_hook_select(msg);CHECK(Posts==1&&!Forwarded);high=0;memcpy(body+TIO_STOCK_FILE_REQ_START+4,&high,4);
 kind=FILE_INFO_ACK;memcpy(msg+TIO_STOCK_FILE_MSG_KIND,&kind,4);dump_hook_select(msg);CHECK(Posts==1&&!Forwarded);kind=FILE_RECV_STATE;memcpy(msg+TIO_STOCK_FILE_MSG_KIND,&kind,4);dump_hook_select(msg);CHECK(Posts==2&&LastCode==DUMP_JOB_STATE&&!Forwarded);
 char longer[40];snprintf(longer,sizeof longer,"%s0",id);u=longer;memcpy(body+TIO_STOCK_FILE_BODY_UUID,&u,sizeof u);dump_hook_select(msg);CHECK(Posts==2&&!Forwarded);
 for(kind=1;kind<=6;kind++){u=other;memcpy(body+TIO_STOCK_FILE_BODY_UUID,&u,sizeof u);memcpy(msg+TIO_STOCK_FILE_MSG_KIND,&kind,4);Forwarded=0;dump_hook_select(msg);CHECK(Forwarded==1);}
 u=NULL;kind=FILE_CHUNK_REQ;memcpy(msg+TIO_STOCK_FILE_MSG_KIND,&kind,4);memcpy(body+TIO_STOCK_FILE_BODY_UUID,&u,sizeof u);Forwarded=0;dump_hook_select(msg);CHECK(Forwarded==1);b=NULL;memcpy(msg+TIO_STOCK_FILE_MSG_BODY,&b,sizeof b);dump_hook_select(msg);CHECK(Forwarded==2&&Posts==2);
 PostFails=1;CHECK(!dump_io_post(DUMP_JOB_BEGIN,&Last)&&!dump_io_post(DUMP_JOB_STEP,NULL));PostFails=0;CHECK(dump_io_post(DUMP_JOB_STEP,NULL)&&!LastBytes);
 LastFn(DUMP_JOB_CHECK,NULL);
 /* The NAND: geometry checked, the node given back; each page under the lock, the map inside it, no read for a bad place. */
 CHECK(dump_io_nand()==&Any&&!Refs);Block=0x40000;CHECK(!dump_io_nand()&&!Refs);Block=0x20000;
 uint8_t page[2048];CHECK(dump_io_nand_page(&Any,5,6,true,page)==DUMP_PAGE_OK&&!strcmp(Order,"LmrU")&&PageBlock==5);memset(Order,0,64);MapTo=1010;CHECK(dump_io_nand_page(&Any,5,6,true,page)==DUMP_PAGE_OK&&PageBlock==1010);
 memset(Order,0,64);MapTo=0xffff;CHECK(dump_io_nand_page(&Any,5,6,true,page)==DUMP_PAGE_LOST&&!strcmp(Order,"LmU"));MapTo=0;memset(Order,0,64);CHECK(dump_io_nand_page(&Any,5,6,false,page)==DUMP_PAGE_OK&&!strcmp(Order,"LrU"));
 PageResult=0x11;CHECK(dump_io_nand_page(&Any,0,0,false,page)==DUMP_PAGE_CORRECTED);PageResult=3;CHECK(dump_io_nand_page(&Any,0,0,false,page)==DUMP_PAGE_LOST);PageResult=0;
 memset(Order,0,64);CHECK(dump_io_nand_page(&Any,1024,0,false,page)==DUMP_PAGE_LOST&&dump_io_nand_page(&Any,0,64,false,page)==DUMP_PAGE_LOST&&!dump_io_nand_bad(&Any,1024)&&dump_io_nand_map(&Any,0)==0xffff&&dump_io_nand_map(&Any,1004)==0xffff&&!Order[0]);
 CHECK(dump_io_nor(0xfff000,page,2048)&&NorReads==1&&!dump_io_nor(0x1000000,page,1)&&!dump_io_nor(0xffffff,page,2)&&!dump_io_nor(0,page,4097)&&!dump_io_nor(0xffffffffu,page,1)&&NorReads==1);
 uint32_t v[4],n=0;bool folder=false;CHECK(dump_io_volume("/x",v)&&v[0]==4096&&v[1]==9&&v[2]==8&&v[3]==7&&dump_io_file_bytes("/x",&n)&&n==1234&&!strcmp(dump_io_dir_next(&Any,&folder),"ab")&&folder);
 uint32_t want;memcpy(&want,stock_ft_asked_ldr+8,sizeof want);
 /* Only an AP RAM address out of a 16-bit LDR (literal) is used; so with a displaced literal nothing is held. */
 CHECK((uintptr_t)dump_literal(stock_ft_asked_ldr)==want&&!dump_literal(stock_ft_state_ldr)&&!dump_literal((const uint8_t *)"\0\0\0\0")&&!dump_io_hold(true)&&!dump_io_hold(false));
 /* The hold on stock's own file sender: refused while either of its bytes is set, and then nothing is written; taken, it sets
  * "start asked for" alone; given back, it clears that byte, or stock would refuse every file until the glasses restart. */
 HoldTest=true;memset(State,0x5a,sizeof State);State[TIO_STOCK_FILE_SENDING]=0;uint8_t before[sizeof State];
 for(unsigned i=1;i<4;i++){
  Asked=(uint8_t)(i&1u);State[TIO_STOCK_FILE_SENDING]=(uint8_t)(i>>1);memcpy(before,State,sizeof State);
  CHECK(!dump_io_hold(true)&&Asked==(i&1u)&&!memcmp(before,State,sizeof State));
 }
 Asked=0;State[TIO_STOCK_FILE_SENDING]=0;memcpy(before,State,sizeof State);
 for(unsigned i=0;i<2;i++){   /* twice: the second copy needs what the first gave back */
  CHECK(dump_io_hold(true)&&Asked==1&&!dump_io_hold(true)&&Asked==1);CHECK(dump_io_hold(false)&&!Asked&&!memcmp(before,State,sizeof State));
 }
 HoldTest=false;
 dump_io_fast(true);CHECK(Interval==0x0c);dump_io_fast(false);CHECK(Interval==0x30);   /* short during a part, stock's own value after it */
 free(Slot);puts("dump-native: PASS (gate, hook, jobs, hold, page order, bounds, literals)");return 0;
}
