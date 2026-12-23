#include "heading_codec.h"
#include <math.h>
#include <string.h>
static uint32_t get32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static void put32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static uint16_t get16(const uint8_t *p){return (uint16_t)(p[0]|p[1]<<8);}
static float getf(const uint8_t *p){uint32_t v=get32(p);float f;memcpy(&f,&v,4);return f;}
/* The header, with the length it gives being the one that came. */
static bool header(const uint8_t *p,size_t n){
 return p&&n>=THD_HEADER&&p[0]=='N'&&p[1]=='V'&&p[2]==1&&(size_t)(p[12]|p[13]<<8)==n-THD_HEADER&&!p[14]&&!p[15];
}
static float turned(float degrees){return degrees>=-180.5f&&degrees<=180.5f?degrees:NAN;}   /* rounding may pass 180 */
size_t thd_command(uint8_t out[THD_COMMAND],const THDCommand *c){
 if(!out||!c||(c->type!=THD_START&&c->type!=THD_STOP)||!c->session)return 0;
 memset(out,0,THD_COMMAND);out[0]='N';out[1]='V';out[2]=1;out[3]=c->type;put32(out+4,c->session);put32(out+8,c->counter);
 out[12]=THD_COMMAND_BODY;put32(out+THD_HEADER,c->request);return THD_COMMAND;
}
bool thd_command_decode(const uint8_t *p,size_t n,THDCommand *out){
 if(n!=THD_COMMAND||!header(p,n))return false;
 THDCommand c={.type=p[3],.session=get32(p+4),.counter=get32(p+8),.request=get32(p+THD_HEADER)};uint8_t again[THD_COMMAND];
 if(!thd_command(again,&c)||memcmp(again,p,THD_COMMAND))return false;
 if(out)*out=c;
 return true;
}
bool thd_frame(const uint8_t *p,size_t n,uint32_t *session){
 if(!header(p,n)||!(p[3]&THD_ANSWER))return false;
 if(session)*session=get32(p+4);
 return true;
}
bool thd_value_decode(const uint8_t *p,size_t n,uint32_t session,THDValue *out){
 uint32_t named=0;if(!session||n!=THD_VALUE||!thd_frame(p,n,&named)||p[3]!=THD_VALUES||named!=session)return false;
 const uint8_t *b=p+THD_HEADER;float heading=getf(b+0x08),confidence=getf(b+0x22),quality=getf(b+0x18);uint8_t valid=b[0x1e],mode=b[0x26];
 /* Written so that a NaN fails each of them. */
 bool angle=heading>=0&&heading<360,sure=confidence>=0&&confidence<=1,known=mode<=THD_MODE_LAST;
 if(out)*out=(THDValue){.session=named,.counter=get32(p+8),.heading=angle?heading:0,.confidence=sure?confidence:-1,.mode=known?mode:THD_MODE_UNKNOWN,.valid=valid==1&&angle&&sure&&known,
  .yaw=turned(getf(b+0x0c)),.pitch=turned(getf(b+0x10)),.quality=quality>=0&&quality<=1?quality:-1,.cells=get16(b+0x1c),.calibrated=b[0x1f],.sensor=b[0x20],.reason=b[0x21]};
 return true;
}
bool thd_result_decode(const uint8_t *p,size_t n,uint32_t session,uint32_t request,THDResult *out){
 uint32_t named=0;if(!session||n!=THD_RESULT||!thd_frame(p,n,&named)||p[3]!=THD_RESULTS||named!=session)return false;
 const uint8_t *b=p+THD_HEADER;if(get32(b)!=request||(b[6]!=THD_START&&b[6]!=THD_STOP)||b[8]>1||b[9]||b[10]||b[11])return false;
 if(out)*out=(THDResult){.result=(int16_t)(uint16_t)(b[4]|b[5]<<8),.type=b[6],.state=b[7],.active=b[8]==1};
 return true;
}
bool thd_refused_idle(const THDResult *r){
 if(!r||r->type!=THD_START)return false;
 /* Busy: what may still be active is the session before, and the glasses have its STOP already. */
 return r->result==THD_BUSY||(!r->active&&(r->result==-1||r->result==-3||r->result==-4||r->result==-5));
}
double thd_difference(double a,double b){double d=fmod(a-b,360);return d>180?d-360:d<=-180?d+360:d;}
