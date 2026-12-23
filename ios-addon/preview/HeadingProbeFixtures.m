// Canned glasses for the preview's heading- screens (preview/Main.m). HeadingProbe.m and heading_codec.c run; only the glasses, their
// answers and the phone's compass are made up. Foundation only.
#import "../HeadingProbe.h"

static NSString *const Peer=@"preview-glasses";
/* idle: nothing started. running and marks: started 9.4 s ago on the model's clock, the first valid value after 3.6 s, 12 values a second, two
 * marks. uncalibrated: started 9.4 s ago, values without a direction while the wearer looks around, one mark; the glasses say how far their
 * calibration is. rejected and details: the same, but they refused one. neutral: the same, but they say nothing about it. silent: started, and no answer in 5 s. refused: the glasses refused the start, because they still end the last test. trip: a trip runs, so Start is greyed. The clock stands still, so every picture is
 * the same. */
TIOHeadingProbe *TIOHeadingProbeFixture(NSString *name){
 if(![@[@"idle",@"running",@"marks",@"uncalibrated",@"rejected",@"details",@"neutral",@"silent",@"refused",@"trip"] containsObject:name])return nil;
 __block NSTimeInterval now=100;__block uint32_t session=0,request=0;TIOHeadingProbe *t=[TIOHeadingProbe new];
 t.peer=^NSString *{return Peer;};t.allowed=^BOOL{return YES;};t.hold=^NSString *{return [name isEqual:@"trip"]?@"headingProbe.problem.trip":nil;};t.clock=^NSTimeInterval{return now;};
 t.send=^BOOL(NSData *command,NSString *peer){(void)peer;THDCommand c;if(!thd_command_decode(command.bytes,command.length,&c))return NO;session=c.session;request=c.request;return YES;};
 if([name isEqual:@"idle"]||[name isEqual:@"trip"])return t;
 (void)[t start];if([name isEqual:@"silent"]){now+=6;[t tick];return t;}
 void(^message)(NSData *)=^(NSData *payload){(void)[t consume:@{@"eventType":@"messageReceived",@"message":@{@"businessId":@(THD_BUSINESS),@"deviceId":Peer,@"payload":payload}}];};
 if([name isEqual:@"refused"]){
  uint8_t p[THD_RESULT]={'N','V',1,THD_RESULTS};int16_t busy=THD_BUSY;memcpy(p+4,&session,4);p[12]=THD_RESULT_BODY;memcpy(p+THD_HEADER,&request,4);memcpy(p+THD_HEADER+4,&busy,2);p[THD_HEADER+6]=THD_START;
  message([NSData dataWithBytes:p length:sizeof p]);return t;
 }
 void(^answer)(float)=^(float heading){
  uint8_t p[THD_VALUE]={'N','V',1,THD_VALUES};float sure=0.93f;memcpy(p+4,&session,4);p[12]=THD_VALUE_BODY;memcpy(p+THD_HEADER+8,&heading,4);p[THD_HEADER+0x1e]=now>=103.6;memcpy(p+THD_HEADER+0x22,&sure,4);p[THD_HEADER+0x20]=THD_SENSOR_ST;if(now>=103.6){float quality=0.41f,yaw=heading>300?18:-88;p[THD_HEADER+0x1f]=1;p[THD_HEADER+0x1c]=9;memcpy(p+THD_HEADER+0x18,&quality,4);memcpy(p+THD_HEADER+0x0c,&yaw,4);}else p[THD_HEADER+0x21]=THD_REASON_CALIBRATION;p[THD_HEADER+0x26]=THD_MODE_COMPASS;
  message([NSData dataWithBytes:p length:sizeof p]);
 };
 /* What the glasses say about their calibration (DIAGNOSTICS), and one line of their log. */
 void(^details)(float,float,uint16_t,uint16_t,uint8_t,uint8_t)=^(float turn,float tilt,uint16_t turned,uint16_t tilted,uint8_t stage,uint8_t result){
  uint8_t p[THD_DIAGNOSTICS]={'N','V',1,THD_DETAILS},*b=p+THD_HEADER;uint32_t used=86,row=11,uneven=6;memcpy(p+4,&session,4);p[12]=THD_DIAGNOSTICS_BODY;memcpy(b+0x40,&turn,4);memcpy(b+0x44,&tilt,4);memcpy(b+0x4a,&turned,2);memcpy(b+0x4c,&tilted,2);
  b[0x51]=1;b[0x58]=stage;b[0x59]=(uint8_t)(stage+1);b[0x5a]=result?1:0;b[0x5b]=result;b[0xb9]=result==THD_TRY_REFUSED?THD_CAUSE_MISFIT:0;memcpy(b+0x7f,&used,4);memcpy(b+0x9b,&row,4);memcpy(b+0x9f,&uneven,4);message([NSData dataWithBytes:p length:sizeof p]);
 };
 BOOL rejected=[name isEqual:@"rejected"]||[name isEqual:@"details"],neutral=[name isEqual:@"neutral"];
 if([name isEqual:@"uncalibrated"]||rejected||neutral){
  for(int i=1;i<=112;i++){
   now=100+i/12.0;float yaw=(float)(-28*sin(i/16.0)),pitch=(float)(5*sin(i/9.0));uint16_t cells=i<30?0:(uint16_t)MIN(7,(i-20)/10);
   uint8_t p[THD_VALUE]={'N','V',1,THD_VALUES},*b=p+THD_HEADER;memcpy(p+4,&session,4);p[12]=THD_VALUE_BODY;memcpy(b+0x0c,&yaw,4);memcpy(b+0x10,&pitch,4);memcpy(b+0x1c,&cells,2);b[0x20]=THD_SENSOR_ST;b[0x21]=THD_REASON_CALIBRATION;
   message([NSData dataWithBytes:p length:sizeof p]);[t phoneHeading:58 error:8];if(i==100)(void)[t mark];
  }
  if(rejected)details(41,18,5,2,0,THD_TRY_REFUSED);else if(!neutral)details(28,9,5,2,0,THD_TRY_NONE);
  now+=0.1;return t;
 }
 for(int i=1;i<=112;i++){now=100+i/12.0;if(i>=44)now=103.6+(i-44)/12.0;BOOL turned=i>80;answer(turned?64:318);[t phoneHeading:turned?58:321 error:8];if(i==70||i==100)(void)[t mark];}
 details(36,17,6,3,1,THD_TRY_ACCEPTED);now+=0.1;return t;
}
