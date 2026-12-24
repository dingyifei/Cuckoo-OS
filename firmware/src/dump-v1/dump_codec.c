#include "dump_codec.h"
#include <string.h>
#define BLOCK_BYTES (TDD_PAGE*TDD_BLOCK_PAGES)
/* Stock's NAND partition table and its NOR size, the same on 1.0.6.11 and 1.0.7.22. Regions 1 to 6 and
 * 8 cover every NAND block once; region 9 is the same chip without the remap lookup. The Bluetooth core's own NOR has
 * no region: nothing shows that the AP can read it safely while that core runs from it. */
const TDDRegion tdd_regions[TDD_REGIONS]={
 [TDD_REGION_INVENTORY]={TDD_INVENTORY_MAX,1,0,TDD_K_INVENTORY,0},
 [TDD_REGION_NAND_MAP]={BLOCK_BYTES,TDD_PAGE,0,TDD_K_NAND_PHYSICAL,0},
 [TDD_REGION_FONT]={160*BLOCK_BYTES,TDD_PAGE,1,TDD_K_NAND_LOGICAL,0},
 [TDD_REGION_RESOURCE_A]={80*BLOCK_BYTES,TDD_PAGE,161,TDD_K_NAND_LOGICAL,0},
 [TDD_REGION_RESOURCE_B]={80*BLOCK_BYTES,TDD_PAGE,385,TDD_K_NAND_LOGICAL,0},
 [TDD_REGION_DATA]={539*BLOCK_BYTES,TDD_PAGE,465,TDD_K_NAND_LOGICAL,TDD_RF_PRIVATE},
 [TDD_REGION_OTA]={144*BLOCK_BYTES,TDD_PAGE,241,TDD_K_NAND_LOGICAL,0},
 [TDD_REGION_NOR]={TDD_NOR_BYTES,512,0,TDD_K_NOR,TDD_RF_PRIVATE},
 [TDD_REGION_SPARE]={20*BLOCK_BYTES,TDD_PAGE,1004,TDD_K_NAND_PHYSICAL,TDD_RF_PRIVATE},
 [TDD_REGION_NAND]={TDD_NAND_BYTES,TDD_PAGE,0,TDD_K_NAND_PHYSICAL,TDD_RF_PRIVATE|TDD_RF_EXTRA},
};
static uint32_t u32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static void w32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static uint32_t crc(const uint8_t *p,size_t n){uint32_t c=~0u;for(size_t i=0;i<n;i++){c^=p[i];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}return ~c;}
unsigned tdd_range(unsigned region,uint32_t offset,uint32_t length,unsigned flags){
 if(region>=TDD_REGIONS||!length)return TDD_R_RANGE;
 const TDDRegion *r=&tdd_regions[region];
 if(r->kind==TDD_K_INVENTORY){if(offset||length!=r->bytes)return TDD_R_RANGE;}
 else if(length>TDD_SEGMENT_MAX||offset%r->align||length%r->align||offset>=r->bytes||length>r->bytes-offset)return TDD_R_RANGE;
 return r->flags&TDD_RF_PRIVATE&&!(flags&TDD_F_CONFIRM)?TDD_R_CONFIRM:TDD_R_OK;
}
void tdq_encode(uint8_t *p,const TDDCommand *q){
 memset(p,0,32);memcpy(p,"TDQ1",4);p[4]=1;p[5]=q->op;p[6]=q->region;p[7]=q->flags;w32(p+8,q->session);w32(p+12,q->sequence);
 w32(p+16,q->offset);w32(p+20,q->length);w32(p+28,crc(p,28));
}
bool tdq_decode(const uint8_t *p,size_t n,TDDCommand *q){
 if(!p||!q||n!=32||memcmp(p,"TDQ1",4)||p[4]!=1||u32(p+24)||u32(p+28)!=crc(p,28))return false;
 TDDCommand c={.session=u32(p+8),.sequence=u32(p+12),.offset=u32(p+16),.length=u32(p+20),.op=p[5],.region=p[6],.flags=p[7]};
 if(c.op==TDD_OP_SHOT){if(!c.sequence||c.session||c.region>TDD_EYE_RIGHT||c.flags||c.offset||c.length)return false;*q=c;return true;}
 if(!c.sequence||c.op<TDD_OP_HELLO||c.op>TDD_OP_CANCEL||(c.op==TDD_OP_HELLO)!=!c.session)return false;
 if(c.op!=TDD_OP_SEGMENT&&(c.flags||c.offset||c.length||(c.region&&c.op!=TDD_OP_REGION)))return false;
 if(c.flags&~TDD_F_CONFIRM)return false;
 *q=c;return true;
}
void tdr_encode(uint8_t *p,const TDDReply *r){
 memset(p,0,32);memcpy(p,"TDR1",4);p[4]=1;p[5]=r->result;p[6]=r->op;p[7]=r->region;w32(p+8,r->session);w32(p+12,r->sequence);
 w32(p+16,r->a);w32(p+20,r->b);w32(p+24,r->c);w32(p+28,crc(p,28));
}
bool tdr_decode(const uint8_t *p,size_t n,TDDReply *r){
 if(!p||!r||n!=32||memcmp(p,"TDR1",4)||p[4]!=1||p[5]>TDD_R_LAST||p[6]<TDD_OP_HELLO||p[6]>TDD_OP_SHOT||!u32(p+12)||u32(p+28)!=crc(p,28))return false;
 TDDReply v={.session=u32(p+8),.sequence=u32(p+12),.a=u32(p+16),.b=u32(p+20),.c=u32(p+24),.result=p[5],.op=p[6],.region=p[7]};
 if(v.op==TDD_OP_END){if(v.result==TDD_R_OK)return false;}   /* a segment that went well ends on the phone, with no reply */
 else if(v.result!=TDD_R_OK&&(v.a||v.b||v.c))return false;
 if(v.op==TDD_OP_SHOT){
  if(v.region>TDD_EYE_RIGHT||(v.result==TDD_R_OK&&(!v.session||v.a!=TDD_SHOT_FILE_BYTES||!v.b||v.b>TDD_SHOT_TRIES||v.c)))return false;
 }else if(v.result>TDD_R_NO_TEMP&&(v.op!=TDD_OP_END||v.region!=TDD_SHOT_REGION))return false;
 *r=v;return true;
}
static void w16(uint8_t *p,unsigned v){p[0]=(uint8_t)v;p[1]=(uint8_t)(v>>8);}
void tsc_encode(uint8_t *p,const TDDShotHead *h){
 memset(p,0,TDD_SHOT_HEAD);memcpy(p,"TSC1",4);p[4]=1;p[5]=4;w16(p+6,TDD_SHOT_HEAD);w16(p+8,TDD_SHOT_WIDTH);w16(p+10,TDD_SHOT_HEIGHT);w16(p+12,TDD_SHOT_ROW);
 p[14]=h->eye;p[15]=h->selector;p[16]=h->eyes;p[17]=(uint8_t)h->shift_left;p[18]=(uint8_t)h->shift_right;p[19]=h->panel_row;p[20]=h->tries;
 w32(p+24,h->compose);w32(p+28,h->uptime);memcpy(p+32,h->build,sizeof h->build);
}
bool tsc_decode(const uint8_t *p,size_t n,TDDShotHead *h){
 if(!p||!h||n!=TDD_SHOT_FILE_BYTES)return false;
 TDDShotHead v;memset(&v,0,sizeof v);v.eye=p[14];v.selector=p[15];v.eyes=p[16];v.shift_left=(int8_t)p[17];v.shift_right=(int8_t)p[18];v.panel_row=p[19];v.tries=p[20];
 v.compose=u32(p+24);v.uptime=u32(p+28);memcpy(v.build,p+32,sizeof v.build);
 uint8_t same[TDD_SHOT_HEAD];tsc_encode(same,&v);   /* every byte that is not a field is what the encoder writes */
 if(memcmp(p,same,sizeof same)||v.eye>TDD_EYE_RIGHT||!v.tries||v.tries>TDD_SHOT_TRIES)return false;
 *h=v;return true;
}
size_t tdd_carrier(uint8_t *p,const uint8_t *raw,bool reply){
 static const char h[]="0123456789abcdef";const uint8_t head[]={8,1,16,127,26,68};memcpy(p,head,6);memcpy(p+6,reply?"TDR:":"TDQ:",4);
 for(unsigned i=0;i<32;i++){p[10+2*i]=(uint8_t)h[raw[i]>>4];p[11+2*i]=(uint8_t)h[raw[i]&15];}return 74;
}
static int hex(uint8_t c){return c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:-1;}
bool tdd_uncarrier(const uint8_t *p,size_t n,uint8_t *raw,bool reply){
 const uint8_t head[]={8,1,16,127,26,68};if(!p||!raw||n!=74||memcmp(p,head,6)||memcmp(p+6,reply?"TDR:":"TDQ:",4))return false;
 uint8_t d[32];for(unsigned i=0;i<32;i++){int a=hex(p[10+2*i]),b=hex(p[11+2*i]);if(a<0||b<0)return false;d[i]=(uint8_t)(a*16+b);}memcpy(raw,d,32);return true;
}
