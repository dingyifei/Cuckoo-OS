#include "tuner_stock.h"
static bool allowed(void){return stock_mic_on()!=0;}
const TUStock tu_stock={stock_algo_open,stock_algo_close,allowed};
/* The word a 16-bit LDR (literal) instruction names. The row's byte pin proves the instruction; this is the second check. */
static void *const volatile *literal(const uint8_t *ins_thumb){
 const uintptr_t pc=(uintptr_t)ins_thumb&~(uintptr_t)1;const uint16_t ins=*(const volatile uint16_t *)pc;
 if((ins&0xf800u)!=0x4800u)return NULL;
 const uintptr_t at=((pc+sizeof(uint32_t))&~(uintptr_t)(sizeof(uint32_t)-1u))+(uintptr_t)(ins&0xffu)*sizeof(uint32_t);
 const uint32_t v=*(const volatile uint32_t *)at;
 return v>>24>=0x18u&&v>>24<=0x1fu&&!(v&(sizeof(uint32_t)-1u))?(void *const volatile *)(uintptr_t)v:NULL;
}
static bool ours(const void *event){return event==(const void *)tu_session_event;}
/* Plain samples of one microphone, in blocks of TU_BLOCK bytes. Stock's own texts have this form. */
_Static_assert(TU_RATE==16000&&TU_BLOCK==480,"the format text names both");
const char *tuner_options(uint8_t *mode){
 void *const volatile *event=literal(stock_algo_event_ldr);
 if(!event||!ours(*event))return NULL;
 *mode=TU_MIC_MODE;return "fmt=[rate=#16000,ch=#1,bits=#16,width=#2],enc=[keys=pcm,imin=#480]";
}
int tuner_reader(void *recorder){
 static const TUPipe pipe={stock_algo_stopped,stock_capture_read};
 void *const volatile *event=literal(stock_algo_event_ldr),*const volatile *ctx=literal(stock_algo_ctx_ldr);
 if(!event||!ours(*event)||!ctx)return TU_NOT_OURS;
 return tu_session_read(*ctx,&pipe,recorder);
}
