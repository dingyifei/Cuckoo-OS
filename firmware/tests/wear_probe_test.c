/* The wear-chip probe on fake I2C buses: the pass and its glue (wear_probe.c), the wire (diagnostics.c) and the verdict
 * (wear_word.c). Host only; no device, no bus: every chip below is a table row. Every transfer the glue makes is checked
 * here against the read-only rule: exactly the stock drivers' register read (a 1-byte pointer write with NOSTOP, then a
 * 1-byte read), only the allowed (address, register) pairs, never register 0x00 of a probe address, never 0x9f. */
#include "diagnostics-v1/wear_probe.h"
#include "diagnostics-v1/wear_word.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The glue's view of a bus (wear_probe.c TWMsg / TWOps / TWBus, NuttX's i2c ABI), declared again here on purpose. */
typedef struct {uint32_t frequency;uint16_t addr,flags;uint8_t *buffer;int32_t length;} Msg;
typedef struct Bus Bus;
typedef struct {int (*transfer)(Bus *,Msg *,int);} Ops;
struct Bus {const Ops *ops;unsigned port;};

#define NACK (-1)
typedef struct {uint8_t addr,reg;int value;} Reg;   /* value: 0..255, or NACK */
#define REGS_MAX 16
static struct {
 Reg regs[TW_PORTS][REGS_MAX];unsigned nregs[TW_PORTS];
 bool open_fails[TW_PORTS];int opened[TW_PORTS];unsigned opens,closes,transfers,nacks;
 uint32_t now,step;bool broken_after_nack,broken;
 unsigned seen[TW_PORTS][128][256];
 bool have_slot,heap_fails;void *slot;unsigned allocs,logs;
} w;
static int transfer(Bus *b,Msg *m,int n);
static const Ops ops={transfer};
static Bus buses[TW_PORTS]={{&ops,0},{&ops,1},{&ops,2}};

static void reset(void){memset(&w,0,sizeof w);w.have_slot=true;w.now=TW_SETTLE_MS;}
static void chip(unsigned port,uint8_t addr,uint8_t reg,int value){assert(w.nregs[port]<REGS_MAX);w.regs[port][w.nregs[port]++]=(Reg){addr,reg,value};}
static void stock_board(void){   /* the three controls where the stock drivers find them first: port 0 */
 chip(0,TW_AW_ADDR,TW_AW_REG,0x40);chip(0,TW_LIGHT_ADDR,TW_LIGHT_REG,0xe6);chip(0,TW_OTS_ADDR,TW_OTS_REG,0xb1);
}
static int transfer(Bus *b,Msg *m,int n){
 assert(b>=buses&&b<buses+TW_PORTS&&w.opened[b->port]>0);   /* only a bus the glue holds open */
 assert(n==2&&m[0].frequency==400000u&&m[1].frequency==400000u&&m[0].addr==m[1].addr&&m[0].addr<128);
 assert(m[0].flags==0x40&&m[0].length==1&&m[0].buffer&&m[1].flags==0x01&&m[1].length==1&&m[1].buffer);   /* pointer write, then a read: no data byte */
 uint8_t addr=(uint8_t)m[0].addr,reg=m[0].buffer[0];
 assert(TW_ALLOWED(addr,reg)&&reg!=0x9f&&!(reg==0x00&&addr>=TW_FIRST&&addr<=TW_LAST));
 w.transfers++;w.seen[b->port][addr][reg]++;w.now+=w.step;
 if(w.broken){w.nacks++;return NACK;}
 int v=NACK;bool listed=false,present=false;
 for(unsigned i=0;i<w.nregs[b->port];i++){
  Reg *r=&w.regs[b->port][i];if(r->addr!=addr)continue;
  if(r->value!=NACK)present=true;
  if(r->reg==reg){listed=true;v=r->value;}
 }
 /* A listed register gives its value or its NACK; another register of a present chip reads 0; an absent address NACKs. */
 if(!listed&&present)v=0;
 if(v!=NACK){m[1].buffer[0]=(uint8_t)v;return 0;}
 w.nacks++;if(w.broken_after_nack)w.broken=true;return NACK;
}
/* The stock calls the glue makes (link.ld names). */
void *stock_i2c_bus_open(int port){assert(port>=0&&port<(int)TW_PORTS);w.opens++;if(w.open_fails[port])return NULL;w.opened[port]++;return &buses[port];}
int stock_i2c_bus_close(void *bus){Bus *b=bus;assert(b>=buses&&b<buses+TW_PORTS&&w.opened[b->port]>0);w.opened[b->port]--;w.closes++;return 0;}
void *stream_memalign(size_t a,size_t n){assert(a==8&&n==sizeof(TDWearWord));w.allocs++;return w.heap_fails?NULL:malloc(n);}
uint32_t stream_tick(void){return w.now;}
void native_log(unsigned a,unsigned b,unsigned c,unsigned d,const char *f,...){(void)a;(void)b;(void)c;(void)d;assert(!strncmp(f,"[TurboWear] ",12));w.logs++;}
void **lock_wear_slot(void){return w.have_slot?&w.slot:NULL;}

static TDWearWord run(void){
 TDWearWord out;memset(&out,0x5a,sizeof out);bool ok=tw_status(&out);assert(ok);
 for(unsigned p=0;p<TW_PORTS;p++)assert(!w.opened[p]);assert(w.opens==w.closes+(w.open_fails[0]+w.open_fails[1]+w.open_fails[2]));
 return out;
}
static TDSample sample(TDWearWord word){
 TDSample s;memset(&s,0,sizeof s);s.build=TD_BUILD_TMG6;s.kind=TD_STATUS;s.session=7;s.sequence=1;s.caps=TD_CAPS_SENT;s.detent=TK_DETENT_DEFAULT;
 s.extension_valid=TD_EXT_WEAR;s.wear=word;return s;
}
static TDSample roundtrip(TDWearWord word){
 TDSample s=sample(word),d;uint8_t wire[TD_WIRE_BYTES];assert(td_encode(&s,wire,sizeof wire));
 uint32_t at108=wire[108]|wire[109]<<8|wire[110]<<16|(uint32_t)wire[111]<<24;assert(at108==word.word&&wire[251]==word.status);
 assert(td_decode(wire,sizeof wire,&d)&&d.wear.word==word.word&&d.wear.status==word.status&&!d.values[TD_RESERVED]&&!(d.valid>>TD_RESERVED));
 return d;
}
static enum TDWearVerdict verdict(TDWearWord word,enum TDWearReason *r){TDSample d=roundtrip(word);return td_wear_verdict(&d,r);}
static bool encodes(TDSample s){uint8_t wire[TD_WIRE_BYTES];return td_encode(&s,wire,sizeof wire);}
static void reseal(uint8_t *wire){uint32_t c=td_crc(wire,252);for(unsigned i=0;i<4;i++)wire[252+i]=(uint8_t)(c>>(8*i));}
#define ALL_BUSES (TW_S_BUS0|TW_S_BUS0<<1|TW_S_BUS0<<2)

int main(void){
 enum TDWearReason r;
 /* 1. The board as the stock drivers find it, nothing at 0x28..0x2f: every control before and after, 48 probe reads. */
 reset();stock_board();TDWearWord a=run();
 assert(a.status==(TW_S_AFTER|TW_S_CONTROLS|ALL_BUSES)&&a.word==0);
 assert(w.transfers==3+48+3&&w.nacks==48&&w.opens==3&&w.closes==3&&w.allocs==1&&w.logs==1);
 for(unsigned p=0;p<TW_PORTS;p++)for(unsigned ad=TW_FIRST;ad<=TW_LAST;ad++){
  assert(w.seen[p][ad][TW_REG_WHO]==1&&w.seen[p][ad][TW_REG_REV]==1);
  for(unsigned g=0;g<256;g++)if(g!=TW_REG_WHO&&g!=TW_REG_REV)assert(!w.seen[p][ad][g]);   /* never 0x00, never 0x9f, nothing else */
 }
 assert(w.seen[0][TW_AW_ADDR][TW_AW_REG]==2&&!w.seen[1][TW_AW_ADDR][TW_AW_REG]);   /* port 1 only when port 0 did not answer */
 assert(verdict(a,&r)==TD_WEAR_NONE&&r==TD_WR_NONE);
 /* 2. Once per boot: a later query reads the kept word and makes no transfer. */
 unsigned before=w.transfers;TDWearWord again=run();assert(again.word==a.word&&again.status==a.status&&w.transfers==before&&w.allocs==1&&w.logs==1);
 /* 3. Too early after the start, no lock state, or no heap: no pass, no transfer, nothing kept; a later query runs it. */
 reset();stock_board();w.now=TW_SETTLE_MS-1;TDWearWord out;assert(!tw_status(&out)&&!w.opens&&!w.slot);
 w.now=TW_SETTLE_MS;a=run();assert(a.status&TW_S_AFTER);
 reset();stock_board();w.have_slot=false;assert(!tw_status(&out)&&!w.opens&&!w.allocs);
 reset();stock_board();w.heap_fails=true;assert(!tw_status(&out)&&!w.opens&&!w.slot);w.heap_fails=false;a=run();assert(a.status&TW_S_AFTER);
 /* 4. A Semtech-like chip (SX9210: WhoAmI 0x20, revision 0x22) on port 1 at 0x2c, and a second one on port 2 that answers 0xfa only. */
 reset();stock_board();chip(1,0x2c,TW_REG_WHO,0x20);chip(1,0x2c,TW_REG_REV,0x22);chip(2,0x28,TW_REG_WHO,0x31);chip(2,0x28,TW_REG_REV,NACK);
 a=run();
 assert(TW_W_HITS(a.word)==2&&TW_W_PORT(a.word)==1&&TW_W_ADDR(a.word)==0x2c&&(a.word&TW_W_WHO_OK)&&(a.word&TW_W_REV_OK)&&TW_W_WHO(a.word)==0x20&&TW_W_REV(a.word)==0x22);
 assert(a.status==(TW_S_AFTER|TW_S_CONTROLS|ALL_BUSES)&&verdict(a,&r)==TD_WEAR_FOUND&&r==TD_WR_NONE);
 /* 5. The controls where a stock driver would find them second: port 1 after a NACK on port 0. */
 reset();chip(1,TW_AW_ADDR,TW_AW_REG,0x40);chip(1,TW_LIGHT_ADDR,TW_LIGHT_REG,0xe6);chip(1,TW_OTS_ADDR,TW_OTS_REG,0xc1);
 a=run();assert(a.status==(TW_S_AFTER|TW_S_CONTROLS|ALL_BUSES)&&w.seen[0][TW_AW_ADDR][TW_AW_REG]==2&&w.seen[1][TW_AW_ADDR][TW_AW_REG]==2);
 /* 6. A control that answers the wrong value, or not at all: the result does not count. */
 reset();stock_board();w.regs[0][2].value=0x55;a=run();assert(a.status==(TW_S_AW|TW_S_LIGHT|ALL_BUSES)&&verdict(a,&r)==TD_WEAR_NOT_COUNTED&&r==TD_WR_CONTROLS);
 reset();chip(0,TW_AW_ADDR,TW_AW_REG,0x40);chip(0,TW_LIGHT_ADDR,TW_LIGHT_REG,0xe6);a=run();assert(!(a.status&TW_S_OTS)&&!(a.status&TW_S_AFTER));
 /* 7. A port whose bus cannot be opened: its 16 reads are not made, and silence elsewhere does not count. */
 reset();stock_board();w.open_fails[2]=true;a=run();
 assert(a.status==(TW_S_AFTER|TW_S_CONTROLS|TW_S_BUS0|TW_S_BUS0<<1)&&w.transfers==3+32+3&&verdict(a,&r)==TD_WEAR_NOT_COUNTED&&r==TD_WR_BUS);
 /* ...but a chip found on an opened port still counts. */
 reset();stock_board();w.open_fails[2]=true;chip(0,0x2b,TW_REG_WHO,NACK);chip(0,0x2b,TW_REG_REV,0x22);a=run();
 assert(TW_W_HITS(a.word)==1&&!(a.word&TW_W_WHO_OK)&&!TW_W_WHO(a.word)&&verdict(a,&r)==TD_WEAR_FOUND);
 /* 8. A slow bus: the budget ends the pass; the controls after it are still read. */
 reset();stock_board();w.step=15;a=run();
 assert((a.status&TW_S_TIME)&&(a.status&TW_S_AFTER)&&w.transfers<3+48+3&&verdict(a,&r)==TD_WEAR_NOT_COUNTED&&r==TD_WR_TIME);
 /* 9. A bus that stops answering after its first NACK: the controls after the pass fail, so TW_S_AFTER stays clear. */
 reset();stock_board();w.broken_after_nack=true;a=run();assert((a.status&TW_S_CONTROLS)==TW_S_CONTROLS&&!(a.status&TW_S_AFTER)&&!a.word);
 /* 10. No bus at all: no transfer, and nothing counts. */
 reset();w.open_fails[0]=w.open_fails[1]=w.open_fails[2]=true;a=run();assert(!a.status&&!a.word&&!w.transfers&&verdict(a,&r)==TD_WEAR_NOT_COUNTED&&r==TD_WR_CONTROLS);
 /* 11. The allowed pairs. */
 assert(TW_ALLOWED(0x28,0xfa)&&TW_ALLOWED(0x2f,0xfe)&&TW_ALLOWED(0x30,0x00)&&TW_ALLOWED(0x48,0x3e)&&TW_ALLOWED(0x74,0x1b));
 assert(!TW_ALLOWED(0x28,0x00)&&!TW_ALLOWED(0x2c,0x9f)&&!TW_ALLOWED(0x27,0xfa)&&!TW_ALLOWED(0x30,0xfa)&&!TW_ALLOWED(0x48,0x00)&&!TW_ALLOWED(0x74,0x00));
 /* 12. The wire: what the codec refuses, and what a status without the word says. */
 {
  TDWearWord good={(uint32_t)1|1u<<5|4u<<7|TW_W_WHO_OK|TW_W_REV_OK|0x20u<<16|0x22u<<24,TW_S_AFTER|TW_S_CONTROLS|ALL_BUSES};
  TDSample s=sample(good);assert(encodes(s));
  TDSample b=s;b.caps&=~TD_CAP_WEAR_PROBE;assert(!encodes(b));                                  /* the word needs bit 21 */
  b=s;b.kind=TD_SAMPLE;assert(!encodes(b));                                                    /* only in a status reply */
  b=s;b.extension_valid=0;assert(!encodes(b));b.wear=(TDWearWord){0,0};assert(encodes(b));     /* no word: both places zero */
  b=s;b.wear.word|=1u<<12;assert(!encodes(b));                                                 /* reserved bits */
  b=s;b.wear.word=(b.wear.word&~31u)|25u;assert(!encodes(b));                                  /* more hits than slots */
  b=s;b.wear.status&=~(TW_S_BUS0<<1);assert(!encodes(b));                                      /* a hit on a port not opened */
  b=s;b.wear.status=TW_S_AFTER|TW_S_AW|ALL_BUSES;assert(!encodes(b));                          /* AFTER without every control */
  b=s;b.wear.status=TW_S_CONTROLS|TW_S_BUS0<<2;b.wear.word=0;assert(!encodes(b));             /* a control answered with neither port 0 nor 1 open */
  b=s;b.wear.word&=~TW_W_WHO_OK;assert(!encodes(b));                                           /* a byte without its bit */
  b=s;b.wear.word&=~(TW_W_WHO_OK|TW_W_REV_OK|0xffff0000u);assert(!encodes(b));                /* a hit with no read acknowledged */
  b=s;b.wear.word=1u<<5;assert(!encodes(b));                                                   /* no hit: the whole word zero */
  b=s;b.extension_valid|=64u;assert(!encodes(b));                                              /* the next extension bit stays unknown */
  b=s;b.values[TD_RESERVED]=1;assert(!encodes(b));                                             /* the reserved metric stays zero */
  uint8_t wire[TD_WIRE_BYTES];TDSample d;
  b=s;b.extension_valid=0;b.wear=(TDWearWord){0,0};assert(td_encode(&b,wire,sizeof wire));wire[251]=TW_S_BUS0;reseal(wire);assert(!td_decode(wire,sizeof wire,&d));   /* byte 251 without the word */
  assert(td_encode(&b,wire,sizeof wire));wire[108]=1;reseal(wire);assert(!td_decode(wire,sizeof wire,&d));                                                             /* bytes 108..111 without the word */
  assert(td_encode(&b,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d)&&td_wear_verdict(&d,&r)==TD_WEAR_NOT_REPORTED&&r==TD_WR_PENDING);   /* bit 21, no word yet */
  b.caps=TD_CAPS_TMG24|TD_CAP_FLASH_DUMP|TD_CAP_BACKUP_STATUS;assert(td_encode(&b,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d)&&td_wear_verdict(&d,&r)==TD_WEAR_NOT_REPORTED&&r==TD_WR_OLD_GLASSES);   /* TMG26 glasses */
  b=s;b.caps=TD_CAPS_SENT|(TD_BITS_KNOWN+1u);assert(!encodes(b));                              /* the first bit past the list stays unknown */
  assert(TD_BITS_KNOWN+1u==1u<<23);   /* bits 0..22: 19 and 20 are build 2's, 21 the probe's, 22 the shell's caps bit (TD_CAP_SHELL_A) */
 }
 printf("wear probe PASS: none found, found (SX9210-like and a second chip), controls on port 1, control missing, bus not opened, time out, bus broken, once per boot, early/no lock/no heap, the wire's refusals; fake buses only\n");
 return 0;
}
