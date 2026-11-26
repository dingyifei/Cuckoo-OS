#include "battery_service.h"
#include <string.h>
void tba_service(const TBQCommand *q,bool allowed,TBARead read,void *ctx,TBAReply *r){
 memset(r,0,sizeof *r);r->request=(uint16_t)q->request;r->chip=q->chip;r->page=q->page;
 if(q->op!=TBQ_OP_READ_PAGE||q->chip>=TBA_CHIPS||q->page>=TBA_PAGES||!read){r->result=TBA_R_INVALID;return;}
 if(!allowed){r->result=TBA_R_BLOCKED;return;}   // no bus access while refused (OTA, not bonded, not connected)
 r->result=TBA_R_OK;
 for(unsigned i=0;i<TBA_WORDS;i++){
  uint16_t reg=tba_regs[q->page][i];if(reg==TBA_NONE)continue;
  uint16_t v=0;if(read(ctx,q->chip,reg,&v)!=0)break;   // the page ends at the first failed read: a stuck bus costs one timeout
  r->words[i]=v;r->valid|=(uint8_t)(1u<<i);
 }
}
