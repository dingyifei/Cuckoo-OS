#include "battery_codec.h"
#include <string.h>
const uint16_t tba_regs[TBA_PAGES][TBA_WORDS]={
 /* 0: RepSOC, VCell, Current, Temp, RepCap, FullCapRep, FullCapNom, Cycles */
 {0x006,0x01a,0x01c,0x01b,0x005,0x010,0x023,0x017},
 /* 1: FullCap, Age, TTE, TTF, RCell, TimerH, MaxMinVolt, MaxMinTemp */
 {0x035,0x007,0x011,0x020,0x014,0x0be,0x008,0x009},
 /* 2: MaxMinCurr, nCycles, nFullCapNom, nBattStatus, nFullCapRep, nMaxMinCurr, nMaxMinVolt, nMaxMinTemp */
 {0x00a,0x1a4,0x1a5,0x1a8,0x1a9,0x1ab,0x1ac,0x1ad},
 /* 3: nTimerH, nDesignCap, nPackCfg, nProtCfg, Config2 (TMG19: BlockDis) */
 {0x1af,0x1b3,0x1c7,0x1d7,0x0ab,TBA_NONE,TBA_NONE,TBA_NONE},
 /* 4 (TMG19): Status, Config, ChargingCurrent, ChargingVoltage, CommStat, ChgStat, ProtAlrt, ProtStatus */
 {0x000,0x00b,0x028,0x02a,0x061,0x0a3,0x0af,0x0d9},
 /* 5 (TMG19): HProtCfg2, VFOCV, PCKP, AvgCurrent, nVChgCfg1, nChgCfg2, nFullCfg, nIChgTerm */
 {0x0f1,0x0fb,0x0db,0x01d,0x1cc,0x1e4,0x1b5,0x1c1},
 /* 6 (TMG20, the charge steps' NV source): nChgCfg0, nStepCurr, nStepVolt, nIChgCfg1, nVChgCfg2, nIChgCfg2, nChgCfg1,
    nRSense */
 {0x1c2,0x1c4,0x1c5,0x1ce,0x1cd,0x1cf,0x1cb,0x19c},
};
static uint32_t u32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static uint16_t u16(const uint8_t *p){return (uint16_t)(p[0]|p[1]<<8);}
static void w32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static void w16(uint8_t *p,uint16_t v){p[0]=(uint8_t)v;p[1]=(uint8_t)(v>>8);}
uint32_t tba_crc(const uint8_t *p,size_t n){uint32_t c=~0u;for(size_t i=0;i<n;i++){c^=p[i];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}return ~c;}
uint8_t tba_slots(unsigned page){uint8_t m=0;if(page<TBA_PAGES)for(unsigned i=0;i<TBA_WORDS;i++)if(tba_regs[page][i]!=TBA_NONE)m|=(uint8_t)(1u<<i);return m;}
bool tbl_target_valid(unsigned t){return !t||(t>=TBL_TARGET_MIN&&t<=TBL_TARGET_MAX&&(t-TBL_TARGET_MIN)%TBL_TARGET_STEP==0);}
void tbq_encode(uint8_t *p,const TBQCommand *q){
 memset(p,0,32);memcpy(p,"TBQ1",4);p[4]=1;p[5]=q->op;p[6]=q->chip;p[7]=q->page;w32(p+8,q->request);
 if(q->op==TBQ_OP_LIMIT){p[12]=q->target;p[13]=q->flags;}else w16(p+12,q->periods);
 w32(p+28,tba_crc(p,28));
}
bool tbq_decode(const uint8_t *p,size_t n,TBQCommand *q){
 if(!p||!q||n!=32||memcmp(p,"TBQ1",4)||p[4]!=1||!u16(p+8)||u32(p+28)!=tba_crc(p,28))return false;   // the reply echoes the low 16 bits, so they are nonzero
 uint8_t op=p[5];uint16_t periods=u16(p+12);
 if(op==TBQ_OP_READ_PAGE){if(p[6]>=TBA_CHIPS||p[7]>=TBA_PAGES||periods)return false;}
 else if(op==TBQ_OP_HOLD){if(p[6]||p[7]||!periods||periods>TBH_CAP_PERIODS)return false;}
 else if(op==TBQ_OP_RELEASE){if(p[6]||p[7]||periods)return false;}
 else if(op==TBQ_OP_LIMIT){if(p[6]||p[7]||!tbl_target_valid(p[12])||p[13]&~TBL_F_ALL||(p[13]&TBL_F_FULL_SET&&p[13]&TBL_F_FULL_CLEAR)||
                             (p[13]&TBL_F_QUERY&&(p[13]!=TBL_F_QUERY||p[12])))return false;}
 else return false;
 for(unsigned i=14;i<28;i++)if(p[i])return false;
 if(op==TBQ_OP_LIMIT){*q=(TBQCommand){.request=u32(p+8),.op=op,.target=p[12],.flags=p[13]};return true;}
 *q=(TBQCommand){.request=u32(p+8),.periods=periods,.op=op,.chip=p[6],.page=p[7]};return true;
}
void tba_encode(uint8_t *p,const TBAReply *q){
 memset(p,0,32);memcpy(p,"TBA1",4);p[4]=1;p[5]=q->result;p[6]=q->chip;p[7]=q->page;w16(p+8,q->request);p[10]=q->valid;p[11]=q->op;
 for(unsigned i=0;i<TBA_WORDS;i++)w16(p+12+2*i,q->words[i]);
 w32(p+28,tba_crc(p,28));
}
bool tba_decode(const uint8_t *p,size_t n,TBAReply *q){
 if(!p||!q||n!=32||memcmp(p,"TBA1",4)||p[4]!=1||p[5]>TBA_R_LAST||p[6]>=TBA_CHIPS||p[7]>=TBA_PAGES||!u16(p+8)||u32(p+28)!=tba_crc(p,28))return false;
 uint8_t valid=p[10],op=p[11];
 if(op==0){if(valid&~tba_slots(p[7]))return false;}   // a page: a valid bit only on a slot that names a register
 else if(op==TBQ_OP_HOLD||op==TBQ_OP_RELEASE){       // a hold reply: chip 0, page 0, all six status words or none
  if(p[6]||p[7]||(p[5]==TBA_R_OK?valid!=TBH_VALID:valid!=0))return false;
 }else if(op==TBQ_OP_LIMIT){                          // a limit reply: chip 0, page 0, all eight status words or none
  if(p[6]||p[7]||(p[5]==TBA_R_OK?valid!=TBL_VALID:valid!=0))return false;
 }else return false;
 if(p[5]!=TBA_R_OK&&valid)return false;             // a refused reply carries no value
 if(p[5]==TBA_R_UNSAFE&&op!=TBQ_OP_HOLD&&op!=TBQ_OP_LIMIT)return false;   // UNSAFE answers only a HOLD or a LIMIT
 TBAReply r={.request=u16(p+8),.result=p[5],.chip=p[6],.page=p[7],.valid=valid,.op=op};
 for(unsigned i=0;i<TBA_WORDS;i++){r.words[i]=u16(p+12+2*i);if(!(valid>>i&1)&&r.words[i])return false;}   // an unread word is 0
 if(op==TBQ_OP_LIMIT&&valid){const uint16_t *w=r.words;
  unsigned answer=w[TBL_W_SOURCE]>>8;
  if(!tbl_target_valid(w[TBL_W_TARGET])||w[TBL_W_FLAGS]>3||(w[TBL_W_HELD]&0xff)>7||w[TBL_W_WHY_LEFT]>TBL_WHY_LAST||w[TBL_W_WHY_RIGHT]>TBL_WHY_LAST||
     (w[TBL_W_SOURCE]&0xff)>TBL_SOURCE_BOX||(answer>100&&answer!=TBL_ANSWER_NONE)||((w[TBL_W_HELD]>>8==TBL_ASKED_NEVER)!=(answer==TBL_ANSWER_NONE)))return false;
  for(unsigned i=TBL_W_LEVEL_LEFT;i<=TBL_W_LEVEL_RIGHT;i++)if(w[i]>TBL_LEVEL_MAX&&w[i]!=TBL_LEVEL_NONE)return false;
 }
 if((op==TBQ_OP_HOLD||op==TBQ_OP_RELEASE)&&valid&&(r.words[TBH_W_ACTIVE]>1||r.words[TBH_W_LEFT_PERIODS]>TBH_CAP_PERIODS||r.words[TBH_W_REASON]>TBH_END_LAST||
               r.words[TBH_W_CAP]!=TBH_CAP_PERIODS||(!r.words[TBH_W_ACTIVE]&&r.words[TBH_W_LEFT_PERIODS])))return false;
 *q=r;return true;
}
size_t tba_carrier(uint8_t *p,const uint8_t *raw,bool reply){static const char h[]="0123456789abcdef";const uint8_t head[]={8,1,16,127,26,68};memcpy(p,head,6);memcpy(p+6,reply?"TBA:":"TBQ:",4);for(unsigned i=0;i<32;i++){p[10+2*i]=h[raw[i]>>4];p[11+2*i]=h[raw[i]&15];}return 74;}
static int hex(uint8_t c){return c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:-1;}
bool tba_uncarrier(const uint8_t *p,size_t n,uint8_t *raw,bool reply){
 const uint8_t head[]={8,1,16,127,26,68};if(!p||!raw||n!=74||memcmp(p,head,6)||memcmp(p+6,reply?"TBA:":"TBQ:",4))return false;
 uint8_t d[32];for(unsigned i=0;i<32;i++){int a=hex(p[10+2*i]),b=hex(p[11+2*i]);if(a<0||b<0)return false;d[i]=(uint8_t)(a*16+b);}memcpy(raw,d,32);return true;
}
