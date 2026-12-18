/* The read-only wear-chip probe (wear_probe.h): the pass, and its glue to stock 1.0.7.22's AP I2C bus driver. */
#include "wear_probe.h"
#include <stddef.h>
#ifdef TD_FREESTANDING
void *memset(void *,int,size_t);
#else
#include <string.h>
#endif

/* ---------------------------------------------------------------- the pass */
static bool control(const TWIO *io,void *const bus[TW_PORTS],uint8_t addr,uint8_t reg,uint8_t want,uint8_t want2,uint8_t want3){
 for(unsigned port=0;port<2;port++){
  uint8_t v=0;
  if(bus[port]&&!io->read(io->ctx,bus[port],addr,reg,&v)&&(v==want||v==want2||v==want3))return true;
 }
 return false;
}
static uint8_t controls(const TWIO *io,void *const bus[TW_PORTS]){
 return (uint8_t)((control(io,bus,TW_AW_ADDR,TW_AW_REG,0x40,0x40,0x40)?TW_S_AW:0)|
                  (control(io,bus,TW_LIGHT_ADDR,TW_LIGHT_REG,0xe6,0xe6,0xe6)?TW_S_LIGHT:0)|
                  (control(io,bus,TW_OTS_ADDR,TW_OTS_REG,0xa1,0xb1,0xc1)?TW_S_OTS:0));
}
void tw_probe(const TWIO *io,TDWearWord *out){
 memset(out,0,sizeof *out);
 void *bus[TW_PORTS];uint32_t status=0,word=0,hits=0;
 for(unsigned port=0;port<TW_PORTS;port++){bus[port]=io->open(io->ctx,port);if(bus[port])status|=TW_S_BUS0<<port;}
 status|=controls(io,bus);
 uint32_t began=io->clock(io->ctx);
 for(unsigned port=0;port<TW_PORTS&&!(status&TW_S_TIME);port++){
  if(!bus[port])continue;
  for(unsigned addr=TW_FIRST;addr<=TW_LAST;addr++){
   if((uint32_t)(io->clock(io->ctx)-began)>=TW_BUDGET_MS){status|=TW_S_TIME;break;}
   uint8_t who=0,rev=0;
   bool w=!io->read(io->ctx,bus[port],(uint8_t)addr,TW_REG_WHO,&who),r=!io->read(io->ctx,bus[port],(uint8_t)addr,TW_REG_REV,&rev);
   if(!w&&!r)continue;
   if(!hits++)word=(uint32_t)port<<5|(addr-TW_FIRST)<<7|(w?TW_W_WHO_OK|(uint32_t)who<<16:0)|(r?TW_W_REV_OK|(uint32_t)rev<<24:0);
  }
 }
 /* The bus recovered after the pass's NACKs: every control answers again. */
 if((status&TW_S_CONTROLS)==TW_S_CONTROLS&&controls(io,bus)==TW_S_CONTROLS)status|=TW_S_AFTER;
 for(unsigned port=0;port<TW_PORTS;port++)if(bus[port])io->close(io->ctx,bus[port]);
 out->word=hits?word|hits:0;out->status=(uint8_t)status;
}

/* ---------------------------------------------------------------- the glue (stock 1.0.7.22) */
/* NuttX's I2C master ABI as the stock bus driver (chip/bes_i2c.c) and its clients use it: a bus is a struct whose first
 * word points at its operations, the first of which is transfer(bus, messages, count). The transfer holds the bus's
 * semaphore for all its messages, so a register read never interleaves with a stock driver's transfer on that bus. */
typedef struct {uint32_t frequency;uint16_t addr,flags;uint8_t *buffer;int32_t length;} TWMsg;   /* struct i2c_msg_s */
typedef struct TWBus TWBus;
typedef struct {int (*transfer)(TWBus *,TWMsg *,int);} TWOps;                                      /* struct i2c_ops_s, first entry */
struct TWBus {const TWOps *ops;};                                                                    /* struct i2c_master_s */
#if UINTPTR_MAX==0xffffffffu
_Static_assert(sizeof(TWMsg)==16&&offsetof(TWMsg,addr)==4&&offsetof(TWMsg,flags)==6&&offsetof(TWMsg,buffer)==8&&offsetof(TWMsg,length)==12,
               "struct i2c_msg_s as the stock AW21104, W1160 and OTS drivers fill it for their chip-id reads");
#endif
#define TW_HZ 400000u        /* the frequency every stock client of these buses puts in its messages (0x61a80) */
#define TW_NOSTOP 0x40u      /* I2C_M_NOSTOP: the register-pointer write ends in a repeated start, not a stop */
#define TW_READ 0x01u        /* I2C_M_READ */
/* bes_i2cbus_initialize / bes_i2cbus_uninitialize (link.ld). The board opens ports 0..2 at start (its /dev/i2cN nodes), so
 * open only counts one more user of a running bus and close one less; neither starts or stops a bus here. */
extern void *stock_i2c_bus_open(int port);
extern int stock_i2c_bus_close(void *bus);
extern void *stream_memalign(size_t,size_t);
extern uint32_t stream_tick(void);
extern void native_log(unsigned,unsigned,unsigned,unsigned,const char *,...);
extern void **lock_wear_slot(void);   /* lock-v1/lock_native.c: the block's place in the lock state, UI thread; NULL before the lock exists */
static void *g_open(void *ctx,unsigned port){(void)ctx;return stock_i2c_bus_open((int)port);}
static void g_close(void *ctx,void *bus){(void)ctx;(void)stock_i2c_bus_close(bus);}
static int g_read(void *ctx,void *bus,uint8_t addr,uint8_t reg,uint8_t *out){
 (void)ctx;TWBus *b=bus;
 if(!b||!b->ops||!b->ops->transfer||!TW_ALLOWED(addr,reg))return -22;
 uint8_t pointer=reg,value=0;
 TWMsg m[2];   /* field by field: an aggregate initializer may become a library call the module does not have */
 m[0].frequency=m[1].frequency=TW_HZ;m[0].addr=m[1].addr=addr;m[0].flags=TW_NOSTOP;m[1].flags=TW_READ;
 m[0].buffer=&pointer;m[1].buffer=&value;m[0].length=m[1].length=1;
 int r=b->ops->transfer(b,m,2);if(r)return r<0?r:-5;
 *out=value;return 0;
}
static uint32_t g_clock(void *ctx){(void)ctx;return stream_tick();}
bool tw_status(TDWearWord *out){
 void **slot=lock_wear_slot();if(!slot)return false;
 TDWearWord *w=*slot;
 if(!w){
  uint32_t t0=stream_tick();if(t0<TW_SETTLE_MS)return false;
  w=stream_memalign(8,sizeof *w);if(!w)return false;
  const TWIO io={g_open,g_close,g_read,g_clock,NULL};tw_probe(&io,w);*slot=w;   /* never freed: the boot's one answer */
  native_log(1,0,0,0,"[TurboWear] probe status=%02x word=%08x ms=%u",(unsigned)w->status,(unsigned)w->word,(unsigned)(stream_tick()-t0));
 }
 *out=*w;return true;
}
