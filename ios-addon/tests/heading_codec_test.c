/* Stock's heading channel (heading_codec.h): the exact bytes of START and STOP, what counts as an answer, and the result of a
 * command; DIAGNOSTICS, SENSOR_SNAPSHOT and LOG, each field at its own place; and what counts as a known message for the wire log. Good, short and long messages, wrong type, version, length field and session, and every number that is not finite or out of range. */
#undef NDEBUG
#include "heading_codec.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;assert(x);}while(0)
enum {Session=0x11223344};
static void putf(uint8_t *p,float f){uint32_t v;memcpy(&v,&f,4);for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
/* An answer with every other field set to 0xa5, so that the direction depends on none of them. */
static void answer(uint8_t p[THD_VALUE],float heading,uint8_t valid,float confidence,uint8_t mode){
 memset(p,0xa5,THD_VALUE);static const uint8_t head[THD_HEADER]={'N','V',1,THD_VALUES,0x44,0x33,0x22,0x11,9,0,0,0,THD_VALUE_BODY,0,0,0};
 memcpy(p,head,THD_HEADER);uint8_t *b=p+THD_HEADER;putf(b+8,heading);b[0x1e]=valid;putf(b+0x22,confidence);b[0x26]=mode;
}
static THDValue value(float heading,uint8_t valid,float confidence,uint8_t mode){
 uint8_t p[THD_VALUE];THDValue v={0};answer(p,heading,valid,confidence,mode);CHECK(thd_value_decode(p,sizeof p,Session,&v));return v;
}
static void commands(void){
 static const uint8_t start[THD_COMMAND]={0x4e,0x56,1,1,0x44,0x33,0x22,0x11,7,0,0,0,0x0c,0,0,0,8,1,0,0,0,0,0,0,0,0,0,0};
 uint8_t p[THD_COMMAND+1]={0};THDCommand c={.type=THD_START,.session=Session,.counter=7,.request=0x108},d;
 CHECK(THD_BUSINESS==0x58&&THD_COMMAND==28&&THD_VALUE==55);
 CHECK(thd_command(p,&c)==THD_COMMAND&&!memcmp(p,start,THD_COMMAND));CHECK(thd_command_decode(p,THD_COMMAND,&d)&&d.type==THD_START&&d.session==Session&&d.counter==7&&d.request==0x108);
 c.type=THD_STOP;CHECK(thd_command(p,&c)==THD_COMMAND&&p[3]==2&&!memcmp(p+4,start+4,THD_COMMAND-4)&&thd_command_decode(p,THD_COMMAND,NULL));
 /* Only these two commands, exactly as written. The channel has others (3 to 6), and none of them can be made or passed. */
 CHECK(!thd_command_decode(p,THD_COMMAND-1,&d)&&!thd_command_decode(p,THD_COMMAND+1,&d)&&!thd_command_decode(NULL,0,&d));
 for(unsigned type=0;type<256;type++){bool two=type==THD_START||type==THD_STOP;THDCommand t={.type=(uint8_t)type,.session=1};uint8_t q[THD_COMMAND];p[3]=(uint8_t)type;
  CHECK((thd_command(q,&t)==THD_COMMAND)==two);CHECK(thd_command_decode(p,THD_COMMAND,&d)==two);}
 p[3]=THD_START;
 for(unsigned i=0;i<THD_COMMAND;i++)if(i<3||(i>=12&&i<16)||i>=20){p[i]^=1;CHECK(!thd_command_decode(p,THD_COMMAND,&d));p[i]^=1;}
 memset(p+4,0,4);CHECK(!thd_command_decode(p,THD_COMMAND,&d));c.session=0;CHECK(!thd_command(p,&c)&&!thd_command(NULL,&c)&&!thd_command(p,NULL));
}
static void shapes(void){
 uint8_t p[THD_VALUE+1];THDValue v;uint32_t named=0;answer(p,123.5f,1,0.75f,THD_MODE_COMPASS);p[THD_VALUE]=0;
 CHECK(thd_value_decode(p,THD_VALUE,Session,&v)&&v.session==Session&&v.counter==9&&v.valid&&v.heading==123.5f&&v.confidence==0.75f&&v.mode==THD_MODE_COMPASS);
 CHECK(thd_value_decode(p,THD_VALUE,Session,NULL)&&thd_frame(p,THD_VALUE,&named)&&named==Session);
 CHECK(!thd_value_decode(p,THD_VALUE,Session+1,&v)&&!thd_value_decode(p,THD_VALUE,0,&v));
 /* Short and long, the length field left as it is and made to fit what came. */
 for(unsigned fit=0;fit<2;fit++){for(size_t n=0;n<=THD_VALUE+1;n++){if(n==THD_VALUE)continue;p[12]=fit&&n>=THD_HEADER?(uint8_t)(n-THD_HEADER):THD_VALUE_BODY;CHECK(!thd_value_decode(p,n,Session,&v));}p[12]=THD_VALUE_BODY;}
 CHECK(!thd_value_decode(NULL,THD_VALUE,Session,&v)&&!thd_frame(NULL,0,NULL));
 /* Another type is no value; one of the glasses' is still a message of this channel, a command is not. */
 for(unsigned type=0;type<256;type++){p[3]=(uint8_t)type;CHECK(thd_value_decode(p,THD_VALUE,Session,&v)==(type==THD_VALUES));CHECK(thd_frame(p,THD_VALUE,&named)==(type>=0x80));}
 p[3]=THD_VALUES;
 for(unsigned i=0;i<THD_HEADER;i++)if(i!=3&&(i<8||i>=12)){p[i]^=1;CHECK(!thd_value_decode(p,THD_VALUE,Session,&v));p[i]^=1;}
 memset(p+4,0,4);CHECK(!thd_value_decode(p,THD_VALUE,0,&v));   /* session 0 is none */
}
static void numbers(void){
 THDValue v=value(0,1,0,THD_MODE_NONE);CHECK(v.valid&&v.heading==0);v=value(nextafterf(360,0),1,1,THD_MODE_GYRO);CHECK(v.valid&&v.confidence==1&&v.mode==THD_MODE_GYRO);
 v=value(90,0,0.5f,THD_MODE_NONE);CHECK(!v.valid&&v.confidence==0.5f&&v.mode==THD_MODE_NONE);v=value(90,2,0.5f,THD_MODE_COMPASS);CHECK(!v.valid);
 const float bad[]={NAN,-NAN,INFINITY,-INFINITY,-0.01f,360,361,1e30f};
 for(unsigned i=0;i<sizeof bad/sizeof bad[0];i++){v=value(bad[i],1,0.9f,THD_MODE_COMPASS);CHECK(!v.valid&&v.heading==0&&v.confidence==0.9f);v=value(90,1,bad[i],THD_MODE_COMPASS);CHECK(!v.valid&&v.confidence==-1);}
 v=value(90,1,1.01f,THD_MODE_COMPASS);CHECK(!v.valid&&v.confidence==-1);
 for(unsigned mode=THD_MODE_LAST+1;mode<256;mode++){v=value(90,1,0.9f,(uint8_t)mode);CHECK(!v.valid&&v.mode==THD_MODE_UNKNOWN);}
 CHECK(thd_difference(10,350)==20&&thd_difference(350,10)==-20&&thd_difference(180,0)==180&&thd_difference(0,180)==180&&thd_difference(5,5)==0);
}
/* The fields that say why there is no direction yet: the turn, the calibration, the sensor and the reason. Each at its own place, and
 * none of them decides whether the value is valid. */
static void reasons(void){
 uint8_t p[THD_VALUE],*b=p+THD_HEADER;THDValue v;answer(p,0,0,0,THD_MODE_NONE);
 putf(b+0x0c,-35.5f);putf(b+0x10,12.25f);putf(b+0x14,-3.5f);putf(b+0x18,0.625f);b[0x1c]=0x2b;b[0x1d]=0;b[0x1f]=1;b[0x20]=THD_SENSOR_ST;b[0x21]=THD_REASON_CALIBRATION;
 CHECK(thd_value_decode(p,THD_VALUE,Session,&v)&&!v.valid&&v.yaw==-35.5f&&v.pitch==12.25f&&v.roll==-3.5f&&v.time==0xa5a5a5a5a5a5a5a5&&v.quality==0.625f&&v.cells==THD_CELLS&&v.calibrated==1&&v.sensor==1&&v.reason==4&&v.confidence==0&&v.mode==THD_MODE_NONE);
 b[0x1d]=1;CHECK(thd_value_decode(p,THD_VALUE,Session,&v)&&v.cells==0x12b);b[0x1d]=0;
 /* A code nobody has seen yet comes out as it is. */
 for(unsigned n=0;n<256;n++){b[0x1f]=b[0x20]=b[0x21]=(uint8_t)n;CHECK(thd_value_decode(p,THD_VALUE,Session,&v)&&v.calibrated==n&&v.sensor==n&&v.reason==n&&!v.valid);}
 static const float bad[]={NAN,INFINITY,-INFINITY,-181,181,1e30f};b[0x1e]=1;putf(b+8,90);
 for(unsigned i=0;i<sizeof bad/sizeof bad[0];i++){putf(b+0x0c,bad[i]);putf(b+0x10,bad[i]);putf(b+0x18,bad[i]);CHECK(thd_value_decode(p,THD_VALUE,Session,&v)&&isnan(v.yaw)&&isnan(v.pitch)&&v.quality==-1&&v.valid&&v.heading==90);}
 putf(b+0x0c,180);putf(b+0x10,-90);putf(b+0x18,1.01f);CHECK(thd_value_decode(p,THD_VALUE,Session,&v)&&v.yaw==180&&v.pitch==-90&&v.quality==-1);
}
/* A message of the glasses: this type and length, the body all zero but what the caller sets. */
static uint8_t *message(uint8_t *p,uint8_t type,size_t length){
 memset(p,0,THD_HEADER+length);static const uint8_t head[THD_HEADER]={'N','V',1,0,0x44,0x33,0x22,0x11,9};memcpy(p,head,THD_HEADER);
 p[3]=type;p[12]=(uint8_t)length;p[13]=(uint8_t)(length>>8);return p+THD_HEADER;
}
static void put(uint8_t *p,uint64_t v,unsigned bytes){for(unsigned i=0;i<bytes;i++)p[i]=(uint8_t)(v>>(8*i));}
static void diagnostics(void){
 uint8_t p[THD_DIAGNOSTICS+1]={0},*b=message(p,0x84,255);THDDiagnostics d;CHECK(THD_DIAGNOSTICS==271&&thd_diagnostics_decode(p,THD_DIAGNOSTICS,Session,&d)&&!d.time&&!d.stage&&!d.still&&!d.jumped&&!d.turn&&!thd_try_refused(&d));
 put(b,0x0102030405060708,8);putf(b+0x30,-12.5f);putf(b+0x34,30);putf(b+0x38,7.25f);putf(b+0x3c,0.75f);putf(b+0x40,31.5f);putf(b+0x44,4.25f);put(b+0x4a,5,2);put(b+0x4c,0x102,2);b[0x51]=1;
 b[0x53]=1;b[0x55]=3;b[0x58]=1;b[0x59]=2;b[0x5a]=2;b[0x5b]=4;b[0x7c]=9;put(b+0x7d,0x203,2);for(unsigned i=0;i<10;i++)put(b+0x7f+4*i,1000000+i,4);
 putf(b+0xa7,51);b[0xb9]=4;b[0xbd]=1;putf(b+0xdb,3.75f);putf(b+0xdf,0.5f);putf(b+0xf3,44);putf(b+0xf7,49);
 CHECK(thd_diagnostics_decode(p,THD_DIAGNOSTICS,Session,&d)&&d.time==0x0102030405060708&&d.offset[0]==-12.5f&&d.offset[1]==30&&d.offset[2]==7.25f&&d.quality==0.75f&&d.turn==31.5f&&d.tilt==4.25f&&d.turn_cells==5&&d.tilt_cells==0x102);
 CHECK(d.still&&d.ready==1&&d.refusals==3&&d.stage==1&&d.next==2&&d.tried==2&&d.result==THD_TRY_REFUSED&&d.reading==THD_READING_UNEVEN&&d.row==0x203&&d.strength==51&&d.cause==THD_CAUSE_MISFIT&&d.jumped&&d.residual==3.75f&&d.determined==0.5f&&d.weakest==44&&d.strongest==49);
 for(unsigned i=0;i<THD_READINGS;i++)CHECK(d.count[i]==1000000+i);
 b[0x51]=0;b[0x50]=1;CHECK(thd_diagnostics_decode(p,THD_DIAGNOSTICS,Session,&d)&&d.still);
 static const float bad[]={NAN,-1,361,INFINITY};for(unsigned i=0;i<4;i++){putf(b+0x40,bad[i]);putf(b+0x44,bad[i]);CHECK(thd_diagnostics_decode(p,THD_DIAGNOSTICS,Session,&d)&&isnan(d.turn)&&isnan(d.tilt));}
 for(unsigned r=0;r<256;r++){b[0x5b]=(uint8_t)r;CHECK(thd_diagnostics_decode(p,THD_DIAGNOSTICS,Session,&d)&&d.result==r&&thd_try_refused(&d)==(r==3||r==4||r==6));}
 CHECK(!thd_try_refused(NULL)&&thd_diagnostics_decode(p,THD_DIAGNOSTICS,Session,NULL)&&!thd_diagnostics_decode(p,THD_DIAGNOSTICS,Session+1,&d)&&!thd_diagnostics_decode(p,THD_DIAGNOSTICS,0,&d));
 unsigned turn=0,tilt=0;static const unsigned need[3][2]={{30,15},{40,25},{60,40}};for(unsigned n=0;n<256;n++){bool is=n>=1&&n<=3;CHECK(thd_stage_range((uint8_t)n,&turn,&tilt)==is&&(!is||(turn==need[n-1][0]&&tilt==need[n-1][1])));}
}
static void snapshot(void){
 uint8_t p[THD_SNAPSHOT+1]={0},*b=message(p,0x87,102);THDSnapshot s;CHECK(THD_SNAPSHOT==118&&thd_snapshot_decode(p,THD_SNAPSHOT,Session,&s)&&!s.counted&&!s.fresh&&isnan(s.compass)&&isnan(s.heading));
 put(b,5000000000,8);put(b+8,4999980000,8);for(unsigned i=0;i<15;i++)putf(b+0x10+4*i,(float)i+0.5f);
 putf(b+0x4c,123.5f);putf(b+0x50,120);putf(b+0x54,3.5f);putf(b+0x58,8);putf(b+0x5c,0.9f);put(b+0x60,20,2);b[0x62]=b[0x63]=b[0x64]=1;b[0x65]=THD_SENSOR_TDK;
 CHECK(thd_snapshot_decode(p,THD_SNAPSHOT,Session,&s)&&s.time==5000000000&&s.compass_time==4999980000&&s.age==20&&s.fresh&&s.counted&&s.mode==1&&s.sensor==2);
 for(unsigned i=0;i<3;i++)CHECK(s.acceleration[i]==(float)i+0.5f&&s.rate[i]==(float)i+3.5f&&s.rate_corrected[i]==(float)i+6.5f&&s.field[i]==(float)i+9.5f&&s.corrected[i]==(float)i+12.5f);
 CHECK(s.compass==123.5f&&s.heading==120&&s.step==3.5f&&s.swing==8&&s.confidence==0.9f);
 b[0x63]=0;CHECK(thd_snapshot_decode(p,THD_SNAPSHOT,Session,&s)&&!s.counted&&isnan(s.compass)&&s.fresh);b[0x63]=1;
 putf(b+0x4c,0);CHECK(thd_snapshot_decode(p,THD_SNAPSHOT,Session,&s)&&s.counted&&isnan(s.compass));putf(b+0x4c,5);memset(b+0x40,0,12);CHECK(thd_snapshot_decode(p,THD_SNAPSHOT,Session,&s)&&!s.counted&&isnan(s.compass));
 /* Mode 0: the glasses give no direction, and the number there is none. 0 with a mode is north. */
 b[0x64]=0;CHECK(thd_snapshot_decode(p,THD_SNAPSHOT,Session,&s)&&s.mode==THD_MODE_NONE&&isnan(s.heading));putf(b+0x50,0);CHECK(thd_snapshot_decode(p,THD_SNAPSHOT,Session,&s)&&isnan(s.heading));
 for(uint8_t mode=1;mode<=2;mode++){b[0x64]=mode;CHECK(thd_snapshot_decode(p,THD_SNAPSHOT,Session,&s)&&s.mode==mode&&s.heading==0);}
 CHECK(thd_snapshot_decode(p,THD_SNAPSHOT,Session,NULL)&&!thd_snapshot_decode(p,THD_SNAPSHOT,Session+1,&s)&&!thd_snapshot_decode(p,THD_SNAPSHOT,0,&s));
}
static size_t line(uint8_t *p,const char *text,size_t length){uint8_t *b=message(p,0x85,12+length);put(b,7000001,8);b[8]=6;put(b+10,length,2);memcpy(b+12,text,length);return THD_HEADER+12+length;}
static void logs(void){
 uint8_t p[THD_HEADER+THD_LOG_HEAD+THD_LOG_TEXT+1];THDLog l;size_t n=line(p,"[Navigation] a=1\n",17);
 CHECK(thd_log_decode(p,n,Session,&l)&&l.time==7000001&&l.level==6&&!l.cut&&!strcmp(l.text,"[Navigation] a=1"));p[THD_HEADER+9]=1;CHECK(thd_log_decode(p,n,Session,&l)&&l.cut);
 CHECK(thd_log_decode(p,n,Session,NULL)&&!thd_log_decode(p,n,Session+1,&l)&&!thd_log_decode(p,n,0,&l));
 n=line(p,"a\x01\t\xe4\xb8\x7f~ \r\n\n",11);CHECK(thd_log_decode(p,n,Session,&l)&&!strcmp(l.text,"a?????~ "));
 n=line(p,"ab\0cd",5);CHECK(thd_log_decode(p,n,Session,&l)&&!strcmp(l.text,"ab"));n=line(p,"",0);CHECK(thd_log_decode(p,n,Session,&l)&&!l.text[0]);
 char full[THD_LOG_TEXT+1];memset(full,'x',sizeof full);n=line(p,full,THD_LOG_TEXT);CHECK(thd_log_decode(p,n,Session,&l)&&strlen(l.text)==THD_LOG_TEXT);
 /* A length that doesn't fit what came, and one over the most. */
 put(p+THD_HEADER+10,THD_LOG_TEXT-1,2);CHECK(!thd_log_decode(p,n,Session,&l));n=line(p,full,THD_LOG_TEXT+1);CHECK(!thd_log_decode(p,n,Session,&l)&&!thd_known(p,n));
}
/* Each type with its own length only, a session, and nothing else. The three decoders refuse every other type and length, too. */
static void known(void){
 static const size_t length[]={[1]=12,[2]=12,[3]=60,[4]=39,[5]=255,[6]=0,[7]=20,[8]=102};uint8_t p[THD_HEADER+300];THDDiagnostics d;THDSnapshot s;THDLog l;
 for(unsigned type=0;type<256;type++)for(size_t n=0;n<=280;n++){
  message(p,(uint8_t)type,n);bool want=type==0x85?n==12:type>=0x81&&type<=0x87?n==length[type-0x7f]:(type==1||type==2)&&n==12;CHECK(thd_known(p,THD_HEADER+n)==want);
  CHECK(thd_diagnostics_decode(p,THD_HEADER+n,Session,&d)==(type==0x84&&n==255)&&thd_snapshot_decode(p,THD_HEADER+n,Session,&s)==(type==0x87&&n==102)&&thd_log_decode(p,THD_HEADER+n,Session,&l)==(type==0x85&&n==12));
 }
 size_t n=line(p,"abc",3);CHECK(thd_known(p,n)&&!thd_known(p,n-1)&&!thd_known(p,n+1)&&!thd_known(NULL,0)&&!thd_known(p,0));
 for(unsigned i=0;i<THD_HEADER;i++)if(i!=3&&(i<4||i>=12)){p[i]^=1;CHECK(!thd_known(p,n));p[i]^=1;}
 memset(p+4,0,4);CHECK(!thd_known(p,n));message(p,THD_START,12);p[THD_HEADER+4]=1;CHECK(!thd_known(p,THD_COMMAND));   /* a START holds nothing but its number */
}
static void results(void){
 enum {Request=0x01020304};
 /* A START refused with -2 while the session before is still running, as stock writes it. */
 static const uint8_t busy[THD_RESULT]={'N','V',1,0x81,0x44,0x33,0x22,0x11,5,0,0,0,0x0c,0,0,0,4,3,2,1,0xfe,0xff,1,2,1,0,0,0};
 uint8_t p[THD_RESULT+1]={0};THDResult r={0};memcpy(p,busy,THD_RESULT);
 CHECK(THD_RESULT==28&&thd_result_decode(p,THD_RESULT,Session,Request,&r)&&r.result==-2&&r.type==THD_START&&r.state==2&&r.active);
 CHECK(thd_result_decode(p,THD_RESULT,Session,Request,NULL)&&!thd_result_decode(p,THD_RESULT,Session+1,Request,&r)&&!thd_result_decode(p,THD_RESULT,0,Request,&r)&&!thd_result_decode(p,THD_RESULT,Session,Request+1,&r)&&!thd_result_decode(NULL,THD_RESULT,Session,Request,&r));
 for(unsigned fit=0;fit<2;fit++){for(size_t n=0;n<=THD_RESULT+1;n++){if(n==THD_RESULT)continue;p[12]=fit&&n>=THD_HEADER?(uint8_t)(n-THD_HEADER):THD_RESULT_BODY;CHECK(!thd_result_decode(p,n,Session,Request,&r));}p[12]=THD_RESULT_BODY;}
 for(unsigned type=0;type<256;type++){p[3]=(uint8_t)type;CHECK(thd_result_decode(p,THD_RESULT,Session,Request,&r)==(type==THD_RESULTS));}p[3]=THD_RESULTS;
 for(unsigned type=0;type<256;type++){p[22]=(uint8_t)type;CHECK(thd_result_decode(p,THD_RESULT,Session,Request,&r)==(type==THD_START||type==THD_STOP));}p[22]=THD_START;
 for(unsigned i=0;i<THD_RESULT;i++)if(i<8||(i>=12&&i<20)||i>=25){p[i]^=0x40;CHECK(!thd_result_decode(p,THD_RESULT,Session,Request,&r));p[i]^=0x40;}
 p[24]=2;CHECK(!thd_result_decode(p,THD_RESULT,Session,Request,&r));p[24]=0;
 /* What a refusal says about whether something runs. */
 for(int code=-32768;code<=32767;code++){
  p[20]=(uint8_t)code;p[21]=(uint8_t)((unsigned)code>>8);p[24]=0;CHECK(thd_result_decode(p,THD_RESULT,Session,Request,&r)&&r.result==code&&!r.active&&thd_refused_idle(&r)==(code<=-1&&code>=-5));
  p[24]=1;CHECK(thd_result_decode(p,THD_RESULT,Session,Request,&r)&&r.active&&thd_refused_idle(&r)==(code==THD_BUSY));
 }
 r=(THDResult){.result=-5,.type=THD_STOP};CHECK(!thd_refused_idle(&r)&&!thd_refused_idle(NULL));
}
int main(void){commands();shapes();numbers();reasons();diagnostics();snapshot();logs();known();results();printf("heading_codec_test: PASS (%u checks)\n",Checks);return 0;}
