#include "heading_codec.h"
#include <math.h>
#include <string.h>
static uint32_t get32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static void put32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static uint16_t get16(const uint8_t *p){return (uint16_t)(p[0]|p[1]<<8);}
static uint64_t get64(const uint8_t *p){return get32(p)|(uint64_t)get32(p+4)<<32;}
static float getf(const uint8_t *p){uint32_t v=get32(p);float f;memcpy(&f,&v,4);return f;}
static void get3f(float out[3],const uint8_t *p){for(unsigned i=0;i<3;i++)out[i]=getf(p+4*i);}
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
 if(out)*out=(THDValue){.session=named,.counter=get32(p+8),.time=get64(b),.heading=angle?heading:0,.confidence=sure?confidence:-1,.mode=known?mode:THD_MODE_UNKNOWN,.valid=valid==1&&angle&&sure&&known,
  .yaw=turned(getf(b+0x0c)),.pitch=turned(getf(b+0x10)),.roll=turned(getf(b+0x14)),.quality=quality>=0&&quality<=1?quality:-1,.cells=get16(b+0x1c),.calibrated=b[0x1f],.sensor=b[0x20],.reason=b[0x21]};
 return true;
}
bool thd_result_decode(const uint8_t *p,size_t n,uint32_t session,uint32_t request,THDResult *out){
 uint32_t named=0;if(!session||n!=THD_RESULT||!thd_frame(p,n,&named)||p[3]!=THD_RESULTS||named!=session)return false;
 const uint8_t *b=p+THD_HEADER;if(get32(b)!=request||(b[6]!=THD_START&&b[6]!=THD_STOP)||b[8]>1||b[9]||b[10]||b[11])return false;
 if(out)*out=(THDResult){.result=(int16_t)(uint16_t)(b[4]|b[5]<<8),.type=b[6],.state=b[7],.active=b[8]==1};
 return true;
}
/* The body of a whole message of this type and session. */
static const uint8_t *body(const uint8_t *p,size_t n,uint32_t session,uint8_t type){
 uint32_t named=0;return session&&thd_frame(p,n,&named)&&p[3]==type&&named==session?p+THD_HEADER:NULL;
}
static float range(float degrees){return degrees>=0&&degrees<=360.5f?degrees:NAN;}
bool thd_diagnostics_decode(const uint8_t *p,size_t n,uint32_t session,THDDiagnostics *out){
 const uint8_t *b=n==THD_DIAGNOSTICS?body(p,n,session,THD_DETAILS):NULL;if(!b)return false;
 if(!out)return true;
 *out=(THDDiagnostics){.time=get64(b),.quality=getf(b+0x3c),.turn=range(getf(b+0x40)),.tilt=range(getf(b+0x44)),.turn_cells=get16(b+0x4a),.tilt_cells=get16(b+0x4c),
  .still=b[0x50]||b[0x51],.ready=b[0x53],.refusals=b[0x55],.stage=b[0x58],.next=b[0x59],.tried=b[0x5a],.result=b[0x5b],.reading=b[0x7c],.row=get16(b+0x7d),
  .strength=getf(b+0xa7),.cause=b[0xb9],.jumped=b[0xbd]!=0,.residual=getf(b+0xdb),.determined=getf(b+0xdf),.weakest=getf(b+0xf3),.strongest=getf(b+0xf7)};
 get3f(out->offset,b+0x30);for(unsigned i=0;i<THD_READINGS;i++)out->count[i]=get32(b+0x7f+4*i);
 return true;
}
bool thd_snapshot_decode(const uint8_t *p,size_t n,uint32_t session,THDSnapshot *out){
 const uint8_t *b=n==THD_SNAPSHOT?body(p,n,session,THD_SENSORS):NULL;if(!b)return false;
 if(!out)return true;
 *out=(THDSnapshot){.time=get64(b),.compass_time=get64(b+0x08),.compass=getf(b+0x4c),.heading=getf(b+0x50),.step=getf(b+0x54),.swing=getf(b+0x58),.confidence=getf(b+0x5c),
  .age=get16(b+0x60),.fresh=b[0x62]!=0,.mode=b[0x64],.sensor=b[0x65]};
 get3f(out->acceleration,b+0x10);get3f(out->rate,b+0x1c);get3f(out->rate_corrected,b+0x28);get3f(out->field,b+0x34);get3f(out->corrected,b+0x40);
 out->counted=b[0x63]&&(out->corrected[0]!=0||out->corrected[1]!=0||out->corrected[2]!=0);if(!out->counted||out->compass==0)out->compass=NAN;
 if(out->mode==THD_MODE_NONE)out->heading=NAN;
 return true;
}
/* The length of the text, or -1. */
static int log_text(const uint8_t *p,size_t n){
 if(n<THD_HEADER+THD_LOG_HEAD)return -1;
 unsigned length=get16(p+THD_HEADER+0x0a);return length<=THD_LOG_TEXT&&n==THD_HEADER+THD_LOG_HEAD+(size_t)length?(int)length:-1;
}
bool thd_log_decode(const uint8_t *p,size_t n,uint32_t session,THDLog *out){
 const uint8_t *b=body(p,n,session,THD_LOGS);int length=b?log_text(p,n):-1;if(length<0)return false;
 if(!out)return true;
 *out=(THDLog){.time=get64(b),.level=b[8],.cut=b[9]!=0};const uint8_t *t=b+THD_LOG_HEAD;int end=0;
 while(end<length&&t[end])end++;
 while(end&&(t[end-1]=='\n'||t[end-1]=='\r'))end--;
 for(int i=0;i<end;i++)out->text[i]=t[i]>=0x20&&t[i]<0x7f?(char)t[i]:'?';
 return true;
}
bool thd_stage_range(uint8_t stage,unsigned *turn,unsigned *tilt){
 static const uint8_t need[THD_STAGES][2]={{30,15},{40,25},{60,40}};
 if(!stage||stage>THD_STAGES)return false;
 *turn=need[stage-1][0];*tilt=need[stage-1][1];return true;
}
bool thd_try_refused(const THDDiagnostics *d){return d&&(d->result==THD_TRY_UNSOLVED||d->result==THD_TRY_REFUSED||d->result==THD_TRY_UNCONFIRMED);}
bool thd_known(const uint8_t *p,size_t n){
 if(thd_command_decode(p,n,NULL))return true;
 uint32_t session=0;if(!thd_frame(p,n,&session)||!session)return false;
 size_t left=n-THD_HEADER;
 switch(p[3]){
  case THD_RESULTS:return left==THD_RESULT_BODY;
  case THD_STATUS:return left==THD_STATUS_BODY;
  case THD_VALUES:return left==THD_VALUE_BODY;
  case THD_DETAILS:return left==THD_DIAGNOSTICS_BODY;
  case THD_LOGS:return log_text(p,n)>=0;
  case THD_TIMES:return left==THD_TIME_BODY;
  case THD_SENSORS:return left==THD_SNAPSHOT_BODY;
 }
 return false;
}
bool thd_refused_idle(const THDResult *r){
 if(!r||r->type!=THD_START)return false;
 /* Busy: what may still be active is the session before, and the glasses have its STOP already. */
 return r->result==THD_BUSY||(!r->active&&(r->result==-1||r->result==-3||r->result==-4||r->result==-5));
}
double thd_difference(double a,double b){double d=fmod(a-b,360);return d>180?d-360:d<=-180?d+360:d;}
