#include "wear_word.h"
static enum TDWearVerdict say(enum TDWearVerdict v,enum TDWearReason r,enum TDWearReason *out){if(out)*out=r;return v;}
enum TDWearVerdict td_wear_verdict(const TDSample *s,enum TDWearReason *reason){
 if(!s||s->kind!=TD_STATUS||!(s->caps&TD_CAP_WEAR_PROBE))return say(TD_WEAR_NOT_REPORTED,TD_WR_OLD_GLASSES,reason);
 if(!(s->extension_valid&TD_EXT_WEAR))return say(TD_WEAR_NOT_REPORTED,TD_WR_PENDING,reason);
 uint32_t f=s->wear.status;
 if((f&TW_S_CONTROLS)!=TW_S_CONTROLS)return say(TD_WEAR_NOT_COUNTED,TD_WR_CONTROLS,reason);
 if(TW_W_HITS(s->wear.word))return say(TD_WEAR_FOUND,TD_WR_NONE,reason);
 if((f&TW_S_BUSES)!=TW_S_BUSES)return say(TD_WEAR_NOT_COUNTED,TD_WR_BUS,reason);
 if(f&TW_S_TIME)return say(TD_WEAR_NOT_COUNTED,TD_WR_TIME,reason);
 return say(TD_WEAR_NONE,TD_WR_NONE,reason);
}
