// Developer > Heading test's model (HeadingProbe.m) against made-up glasses on the codec (heading_codec.c). What it pins: only a tap
// starts, and not without glasses, in the background or beside what it must not run beside, each with its reason and nothing sent;
// one START, one STOP with the same session, however the session ends (a tap, the page closing, the background, other glasses, a
// lost link, a trip or an update that comes up); a STOP never goes to other glasses, but to the first ones once they are back,
// whatever kept them away, and each pair gets its own; no
// answer in 5 s is said and the session goes on, as are a START that was taken without a value after it and values that stop; why there is no
// direction, in words, and the turn; how far the calibration is and that one was refused only from what the glasses say about it (DIAGNOSTICS), and a neutral line while they say
// nothing; a refused START ends the session, with a STOP only when something may still run; answers of other glasses, other sessions or wrong bytes change nothing; the time
// to the first valid value, the age, the rate, the pair and the marks with the sensors' readings; and that the copied text holds no more than its numbers and the last lines of the
// glasses' log.
#undef NDEBUG
#import "../HeadingProbe.h"
#import "TIOLanguage.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)
static NSTimeInterval Now;static NSString *Peer,*Hold;static BOOL Front,Fails,Compass;
static NSMutableArray<NSData *> *Sent;static NSMutableArray<NSString *> *To;
static TIOHeadingProbe *New(void){
 Now=1000;Peer=@"glasses-1";Hold=nil;Front=YES;Fails=Compass=NO;Sent=[NSMutableArray new];To=[NSMutableArray new];TIOHeadingProbe *t=[TIOHeadingProbe new];
 t.peer=^NSString *{return Peer;};t.allowed=^BOOL{return Front;};t.hold=^NSString *{return Hold;};t.clock=^NSTimeInterval{return Now;};t.compass=^(BOOL on){Compass=on;};
 t.send=^BOOL(NSData *command,NSString *peer){if(Fails||![peer isEqual:Peer])return NO;[Sent addObject:command];[To addObject:peer];return YES;};   // as TIOHeadingProbeSend: only to the glasses connected now
 return t;
}
static THDCommand Command(NSUInteger i){THDCommand c;CHECK(i<Sent.count&&thd_command_decode(Sent[i].bytes,Sent[i].length,&c));return c;}
static NSData *Value(uint32_t session,float heading,uint8_t valid){
 uint8_t p[THD_VALUE]={'N','V',1,THD_VALUES};float sure=0.9f;memcpy(p+4,&session,4);p[12]=THD_VALUE_BODY;memcpy(p+THD_HEADER+8,&heading,4);p[THD_HEADER+0x1e]=valid;memcpy(p+THD_HEADER+0x22,&sure,4);p[THD_HEADER+0x26]=THD_MODE_COMPASS;
 return [NSData dataWithBytes:p length:sizeof p];
}
static NSDictionary *Event(NSString *device,int business,NSData *payload){return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":device,@"businessId":@(business),@"payload":payload}};}
// A value without a direction, with what the glasses say about it.
typedef struct {uint8_t reason;uint16_t cells;uint8_t calibrated;float yaw,pitch,quality;uint8_t valid,mode,sensor;} Why;
static BOOL Tell(TIOHeadingProbe *t,Why w){
 uint8_t p[THD_VALUE]={'N','V',1,THD_VALUES},*b=p+THD_HEADER;uint32_t session=Command(Sent.count-1).session;float heading=w.valid?90:0;memcpy(p+4,&session,4);p[12]=THD_VALUE_BODY;memcpy(b+8,&heading,4);
 memcpy(b+0x0c,&w.yaw,4);memcpy(b+0x10,&w.pitch,4);memcpy(b+0x18,&w.quality,4);memcpy(b+0x1c,&w.cells,2);b[0x1e]=w.valid;b[0x1f]=w.calibrated;b[0x20]=w.sensor?:THD_SENSOR_ST;b[0x21]=w.reason;b[0x26]=w.mode;
 return [t consume:Event(@"glasses-1",THD_BUSINESS,[NSData dataWithBytes:p length:sizeof p])];
}
static void Values(TIOHeadingProbe *t,Why w,double seconds){for(int i=0;i<lround(seconds*10);i++){Now+=0.1;CHECK(Tell(t,w));}}
// DIAGNOSTICS: what the glasses say about their calibration. SENSOR_SNAPSHOT and LOG below it.
typedef struct {float turn,tilt;uint8_t still,stage,next,tried,result,cause,refusals,jumped;} Say;
static uint8_t *Body(NSMutableData *d,uint8_t type,uint16_t length){d.length=(NSUInteger)THD_HEADER+length;uint8_t *p=d.mutableBytes;uint32_t session=Command(Sent.count-1).session;p[0]='N';p[1]='V';p[2]=1;p[3]=type;memcpy(p+4,&session,4);memcpy(p+12,&length,2);return p+THD_HEADER;}
static BOOL Give(TIOHeadingProbe *t,NSData *d){return [t consume:Event(@"glasses-1",THD_BUSINESS,d)];}
static NSMutableData *Diagnostics(Say w){
 NSMutableData *d=[NSMutableData new];uint8_t *b=Body(d,THD_DETAILS,THD_DIAGNOSTICS_BODY);uint32_t used=120,row=12,uneven=3;float offset[3]={1.5f,-20,33.25f},residual=1.25f,weak=44.5f,strong=47.25f;
 memcpy(b+0x30,offset,12);memcpy(b+0x40,&w.turn,4);memcpy(b+0x44,&w.tilt,4);b[0x4a]=4;b[0x4c]=2;b[0x51]=w.still;b[0x55]=w.refusals;b[0x58]=w.stage;b[0x59]=w.next;b[0x5a]=w.tried;b[0x5b]=w.result;b[0x7c]=1;
 memcpy(b+0x7f,&used,4);memcpy(b+0x9b,&row,4);memcpy(b+0x9f,&uneven,4);b[0xb9]=w.cause;b[0xbd]=w.jumped;memcpy(b+0xdb,&residual,4);memcpy(b+0xf3,&weak,4);memcpy(b+0xf7,&strong,4);return d;
}
static void Details(TIOHeadingProbe *t,Say w){CHECK(Give(t,Diagnostics(w)));}
static NSMutableData *Snapshot(double at){
 NSMutableData *d=[NSMutableData new];uint8_t *b=Body(d,THD_SENSORS,THD_SNAPSHOT_BODY);uint64_t time=(uint64_t)(at*1e6),compass=time-20000;memcpy(b,&time,8);memcpy(b+8,&compass,8);
 for(int i=0;i<15;i++){float f=(float)i+0.5f;memcpy(b+0x10+4*i,&f,4);}
 float alone=123.5f,heading=120;memcpy(b+0x4c,&alone,4);memcpy(b+0x50,&heading,4);b[0x62]=b[0x63]=b[0x64]=1;return d;
}
static BOOL Log(TIOHeadingProbe *t,double at,NSString *text){
 NSData *u=[text dataUsingEncoding:NSISOLatin1StringEncoding];NSMutableData *d=[NSMutableData new];uint8_t *b=Body(d,THD_LOGS,(uint16_t)(12+u.length));uint64_t time=(uint64_t)(at*1e6);uint16_t n=(uint16_t)u.length;memcpy(b,&time,8);b[8]=6;memcpy(b+10,&n,2);memcpy(b+12,u.bytes,u.length);return Give(t,d);
}
static NSString *Number(NSString *key,long n){NSString *format=TIOText(key);return [NSString stringWithFormat:format,n];}   // a text with one whole number
static BOOL Advises(TIOHeadingProbe *t,NSString *key){NSString *words=TIOText(key);return ![words isEqual:key]&&[[t adviceText] isEqual:words];}
static BOOL Answer(TIOHeadingProbe *t,float heading,uint8_t valid){return [t consume:Event(@"glasses-1",THD_BUSINESS,Value(Command(Sent.count-1).session,heading,valid))];}
static NSData *Result(uint32_t session,uint32_t request,int16_t result,uint8_t type,uint8_t active){
 uint8_t p[THD_RESULT]={'N','V',1,THD_RESULTS};memcpy(p+4,&session,4);p[12]=THD_RESULT_BODY;memcpy(p+THD_HEADER,&request,4);memcpy(p+THD_HEADER+4,&result,2);p[THD_HEADER+6]=type;p[THD_HEADER+8]=active;
 return [NSData dataWithBytes:p length:sizeof p];
}
// The glasses' result for the last command sent.
static BOOL Told(TIOHeadingProbe *t,int16_t result,uint8_t active){THDCommand c=Command(Sent.count-1);return [t consume:Event(@"glasses-1",THD_BUSINESS,Result(c.session,c.request,result,c.type,active))];}
static TIOHeadingProbe *Started(void){TIOHeadingProbe *t=New();CHECK([t start]&&t.running&&Sent.count==1&&Command(0).type==THD_START&&Compass);return t;}
// The session ended with one STOP for it, and why is said.
static void Stopped(TIOHeadingProbe *t,NSString *problem){
 CHECK(!t.running&&!t.silent&&!t.hasValue&&!t.hasPhone&&!Compass&&Sent.count==2&&Command(1).type==THD_STOP&&Command(1).session==Command(0).session&&Command(1).request!=Command(0).request);
 CHECK(t.problem==problem||[t.problem isEqual:problem]);[t tick];[t stop];CHECK(Sent.count==2);
}
static void Refusals(void){
 TIOHeadingProbe *t=New();[t tick];[t peerChanged];[t background];[t stop];[t close];CHECK(!Sent.count&&!t.running&&!t.refusal);   // nothing by itself
 Peer=nil;CHECK(![t start]&&[t.problem isEqual:@"headingProbe.problem.away"]);Peer=@"glasses-1";
 Front=NO;CHECK(![t start]&&[t.problem isEqual:@"headingProbe.problem.background"]);Front=YES;
 for(NSString *why in @[@"headingProbe.problem.trip",@"headingProbe.problem.installing",@"headingProbe.problem.copying"]){Hold=why;CHECK([t.refusal isEqual:why]&&![t start]&&[t.problem isEqual:why]&&!t.running);}
 CHECK(!Sent.count&&!Compass);Hold=nil;Fails=YES;CHECK(![t start]&&!t.running&&!Compass&&[t.problem isEqual:@"headingProbe.problem.send"]);Fails=NO;
 CHECK([t start]&&!t.problem&&Sent.count==1);CHECK(![t start]&&t.running&&!t.problem&&Sent.count==1);
}
static void Ends(void){
 TIOHeadingProbe *t=Started();[t stop];Stopped(t,nil);
 t=Started();Answer(t,10,1);[t phoneHeading:10 error:5];CHECK([t mark]);[t close];Stopped(t,nil);CHECK(!t.count&&!t.marks.count);
 t=Started();[t background];Stopped(t,@"headingProbe.problem.background");
 t=Started();Front=NO;[t tick];Stopped(t,@"headingProbe.problem.background");
 t=Started();Hold=@"headingProbe.problem.trip";[t tick];Stopped(t,Hold);
 t=Started();Hold=@"headingProbe.problem.installing";[t tick];Stopped(t,Hold);
 // The glasses are away: a lost link, a pair Cuckoo OS doesn't know, or the gate closed on this one. The last two leave the glasses
 // measuring, so the STOP waits for them each time, also when the page closes meanwhile, and goes once.
 for(int byTick=0;byTick<2;byTick++){
  t=Started();Peer=nil;if(byTick)[t tick];else [t peerChanged];CHECK(!t.running&&!Compass&&Sent.count==1&&[t.problem isEqual:@"headingProbe.problem.dropped"]);
  [t peerChanged];if(byTick)[t close];CHECK(Sent.count==1);Peer=@"glasses-1";[t peerChanged];Stopped(t,byTick?nil:@"headingProbe.problem.dropped");[t peerChanged];CHECK(Sent.count==2);
 }
 t=Started();Peer=nil;[t stop];CHECK(!t.running&&Sent.count==1);Peer=@"glasses-1";[t peerChanged];Stopped(t,nil);   // a tap before the change is told
 // Other glasses: they get nothing. The first ones get their STOP once they are back, once.
 for(int byTick=0;byTick<2;byTick++){
  t=Started();Peer=@"glasses-2";if(byTick)[t tick];else [t peerChanged];CHECK(!t.running&&!Compass&&Sent.count==1&&[t.problem isEqual:@"headingProbe.problem.peer"]);
  [t peerChanged];CHECK(Sent.count==1);Peer=@"glasses-1";[t peerChanged];Stopped(t,@"headingProbe.problem.peer");[t peerChanged];CHECK(Sent.count==2&&[To isEqual:(@[@"glasses-1",@"glasses-1"])]);
 }
 // A session started there meanwhile has its own numbers; a new START on the first glasses makes the waiting STOP needless.
 t=Started();Peer=@"glasses-2";[t peerChanged];CHECK([t start]&&[To.lastObject isEqual:@"glasses-2"]&&Command(1).session!=Command(0).session);[t stop];CHECK(Sent.count==3&&Command(2).session==Command(1).session);
 Peer=@"glasses-1";CHECK([t start]&&Sent.count==4&&Command(3).type==THD_START);[t peerChanged];CHECK(Sent.count==4&&t.running);
 // Two pairs, each with a session that could not be stopped: each gets its own STOP, also the one whose return ends the other's.
 t=Started();Peer=@"glasses-2";[t peerChanged];CHECK([t start]&&Sent.count==2);Peer=@"glasses-1";[t peerChanged];
 CHECK(!t.running&&Sent.count==3&&Command(2).type==THD_STOP&&Command(2).session==Command(0).session&&[To[2] isEqual:@"glasses-1"]);
 Peer=@"glasses-2";[t peerChanged];CHECK(Sent.count==4&&Command(3).type==THD_STOP&&Command(3).session==Command(1).session&&[To[3] isEqual:@"glasses-2"]);
 // A START that could not go out takes the place of no STOP.
 t=Started();Peer=nil;[t peerChanged];Peer=@"glasses-1";Fails=YES;CHECK(![t start]);Fails=NO;[t peerChanged];CHECK(Sent.count==2&&Command(1).type==THD_STOP&&Command(1).session==Command(0).session);
 // The STOP that could not go out goes at the next word of the connection.
 t=Started();Fails=YES;[t stop];CHECK(!t.running&&Sent.count==1);Fails=NO;[t peerChanged];Stopped(t,nil);
}
static void Answers(void){
 TIOHeadingProbe *t=Started();uint32_t session=Command(0).session;
 Now+=4.9;[t tick];CHECK(!t.silent);Now+=0.2;[t tick];CHECK(t.silent&&t.running&&Sent.count==1);   // said, and the session goes on
 // What is not for this session, or not whole, is not taken: RayNeo's app gets it.
 NSData *good=Value(session,90,1);NSMutableData *longer=[good mutableCopy];[longer appendBytes:"x" length:1];
 for(NSDictionary *e in @[Event(@"glasses-1",15,good),Event(@"glasses-1",THD_BUSINESS,Value(session+1,90,1)),Event(@"glasses-1",THD_BUSINESS,longer),Event(@"glasses-1",THD_BUSINESS,[good subdataWithRange:NSMakeRange(0,54)]),Event(@"glasses-1",THD_BUSINESS,[NSData data]),@{@"eventType":@"messageReceived"},@{}])CHECK(![t consume:e]&&!TIOHeadingProbeIsReply(e));
 // Ours, but no news: a message of another type, and one from other glasses.
 NSMutableData *ack=[good mutableCopy];((uint8_t *)ack.mutableBytes)[3]=0x81;CHECK([t consume:Event(@"glasses-1",THD_BUSINESS,ack)]&&[t consume:Event(@"glasses-2",THD_BUSINESS,good)]&&!t.count&&!t.hasValue);
 CHECK(t.firstValid<0&&Answer(t,90,0)&&t.hasValue&&!t.value.valid&&t.count==1&&!t.silent&&t.firstValid<0);CHECK(Answer(t,NAN,1)&&!t.value.valid&&t.firstValid<0);
 Now+=1.9;CHECK(Answer(t,90,1)&&t.value.valid&&fabs(t.firstValid-7)<1e-6);Now+=0.5;CHECK(Answer(t,91,1)&&fabs(t.firstValid-7)<1e-6&&fabs(t.age)<1e-6);Now+=0.25;CHECK(fabs(t.age-0.25)<1e-6);
 // The pair needs a valid, fresh value and the phone's own.
 CHECK(!t.hasPair&&![t mark]);[t phoneHeading:350 error:-1];CHECK(!t.hasPhone);[t phoneHeading:NAN error:5];CHECK(!t.hasPhone);[t phoneHeading:350 error:5];CHECK(t.hasPair&&fabs(t.difference-101)<1e-6&&[t mark]);
 [t phoneHeading:0 error:-1];CHECK(!t.hasPhone&&!t.hasPair&&![t mark]);[t phoneHeading:350 error:5];CHECK(t.hasPair);   // the compass pauses and comes back
 Now+=1.3;CHECK(!t.hasPair&&![t mark]&&t.marks.count==1);Answer(t,90,0);CHECK(!t.hasPair);
 // Ten values a second for three seconds.
 for(int i=0;i<30;i++){Now+=0.1;Answer(t,45,1);}CHECK(fabs(t.rate-10)<0.6);Now+=2.1;CHECK(t.rate==0);
 // An answer that comes after the STOP is ours, and changes nothing. A new session starts from nothing.
 NSUInteger count=t.count;[t stop];CHECK([t consume:Event(@"glasses-1",THD_BUSINESS,good)]&&!t.hasValue&&t.count==count&&t.marks.count==1&&fabs(t.firstValid-7)<1e-6);
 CHECK([t start]&&!t.count&&!t.marks.count&&t.firstValid<0);CHECK(![t consume:Event(@"glasses-1",THD_BUSINESS,good)]);
}
static void Results(void){
 // Refused, and nothing runs: the end without a STOP, told at once, with the number. The next tap starts anew.
 for(int code=-5;code<0;code++){
  TIOHeadingProbe *t=Started();__block unsigned told=0;t.changed=^{told++;};CHECK(Told(t,(int16_t)code,code==THD_BUSY)&&!t.running&&!t.silent&&!t.accepted&&!Compass&&told==1&&Sent.count==1);
  NSString *key=code==THD_BUSY?@"headingProbe.refused.busy":@"headingProbe.refused",*words=[t problemText];
  CHECK(([t.problem isEqual:key]&&[words containsString:[NSString stringWithFormat:@"%d",code]]&&![words containsString:@"%"]&&![words hasPrefix:@"headingProbe."]));
  Now+=6;[t tick];[t stop];[t peerChanged];CHECK(!t.silent&&Sent.count==1&&[[t problemText] isEqual:words]);
  CHECK([t start]&&t.running&&!t.problem&&![t problemText]&&Sent.count==2);
 }
 // Refused, and something may run: an unknown number, no answer inside the glasses, or sensors that are on.
 const struct {int16_t code;uint8_t active;} may[]={{-101,0},{-100,0},{-6,0},{1,0},{-4,1}};
 for(unsigned i=0;i<sizeof may/sizeof may[0];i++){TIOHeadingProbe *t=Started();CHECK((Told(t,may[i].code,may[i].active)&&[[t problemText] containsString:[NSString stringWithFormat:@"%d",may[i].code]]));Stopped(t,@"headingProbe.refused.unsure");CHECK([t start]&&Command(2).type==THD_START);[t stop];CHECK(Sent.count==4&&Command(3).type==THD_STOP);}
 // Not the result of this START: short, long, another session or request, a STOP's, other glasses. Nothing changes.
 TIOHeadingProbe *t=Started();THDCommand c=Command(0);NSData *no=Result(c.session,c.request,-2,THD_START,0);
 NSMutableData *longer=[no mutableCopy],*fit;[longer appendBytes:"" length:1];fit=[longer mutableCopy];((uint8_t *)fit.mutableBytes)[12]=THD_RESULT_BODY+1;NSMutableData *shorter=[[no subdataWithRange:NSMakeRange(0,THD_RESULT-1)] mutableCopy];((uint8_t *)shorter.mutableBytes)[12]=THD_RESULT_BODY-1;
 for(NSData *p in @[[no subdataWithRange:NSMakeRange(0,THD_RESULT-1)],longer,Result(c.session+1,c.request,-2,THD_START,0)])CHECK(![t consume:Event(@"glasses-1",THD_BUSINESS,p)]&&t.running&&!t.accepted);
 for(NSData *p in @[shorter,fit,Result(c.session,c.request+1,-2,THD_START,0),Result(c.session,c.request,-2,THD_STOP,0),Result(c.session,c.request+1,0,THD_START,1),Result(c.session,c.request,0,THD_STOP,1)])CHECK([t consume:Event(@"glasses-1",THD_BUSINESS,p)]&&t.running&&!t.accepted);
 CHECK([t consume:Event(@"glasses-2",THD_BUSINESS,no)]&&t.running&&Sent.count==1);
 // Taken, but no value: that is said, also when the result comes late; the first value ends it.
 Now+=5;[t tick];CHECK(t.silent&&!t.accepted);CHECK(Told(t,0,1)&&t.accepted&&t.running&&t.silent&&!t.count);CHECK(Answer(t,90,1)&&!t.silent);
 // Values that stop for more than 3 s, and come back.
 CHECK(!t.stalled);Now+=3;[t tick];CHECK(!t.stalled);Now+=0.1;[t tick];CHECK(t.stalled&&t.running&&!t.silent&&Sent.count==1);CHECK(Answer(t,91,0)&&!t.stalled);Now+=4;CHECK(t.stalled);
 [t stop];CHECK(!t.stalled&&!t.accepted&&Sent.count==2);CHECK(Told(t,-3,0)&&!t.problem&&Sent.count==2);   // the STOP's own result
 CHECK([t start]&&!t.accepted&&!t.stalled);
}
static void Reasons(void){
 TIOHeadingProbe *t=Started();CHECK(![t adviceText]);
 // Without a word from the glasses about their calibration the page doesn't guess: one line, whatever was gathered and however long it takes.
 for(uint16_t cells=0;cells<=9;cells+=3){t=Started();Values(t,(Why){.reason=4,.cells=cells,.yaw=-40,.pitch=20},1);CHECK([[t adviceText] isEqual:Number(@"headingProbe.wait.look",4)]&&!t.hasDiagnostics);Values(t,(Why){.reason=4,.cells=cells},120);CHECK([[t adviceText] isEqual:Number(@"headingProbe.wait.look",4)]);}
 const struct {Why why;__unsafe_unretained NSString *key;} each[]={{{.reason=2},@"headingProbe.wait.compass"},{{.reason=3},@"headingProbe.wait.motion"},{{.reason=4,.calibrated=1},@"headingProbe.wait.field"},{{.reason=5},@"headingProbe.wait.weak"}};
 for(unsigned i=0;i<sizeof each/sizeof each[0];i++){t=Started();Values(t,each[i].why,1);CHECK(Advises(t,each[i].key));Details(t,(Say){.still=1,.next=1,.result=4,.cause=4});CHECK(Advises(t,each[i].key));}   // not the calibration's doing: their own words
 t=Started();Values(t,(Why){.reason=6},1);CHECK([[t adviceText] isEqual:Number(@"headingProbe.wait.look",6)]);
 for(unsigned n=0;n<256;n++)if(n<2||n>6){t=Started();Values(t,(Why){.reason=(uint8_t)n},1);CHECK(([[t adviceText] isEqual:Number(@"headingProbe.wait.other",n)]));}
 // One hard move among the others changes nothing in the words; a run of them does. The last value's own reason stays readable.
 t=Started();Values(t,(Why){.reason=4,.cells=3},2);Values(t,(Why){.reason=3,.cells=3},0.3);CHECK(t.value.reason==3&&t.reason==4&&[[t adviceText] isEqual:Number(@"headingProbe.wait.look",4)]);Values(t,(Why){.reason=3,.cells=3},2);CHECK(t.reason==3&&Advises(t,@"headingProbe.wait.motion"));
 // Values that stop, a valid value and the end of the test have no such words.
 Now+=3.1;CHECK(t.stalled&&![t adviceText]);Values(t,(Why){.valid=1,.calibrated=1,.mode=1},0.1);CHECK(![t adviceText]);Values(t,(Why){.reason=4},0.1);CHECK([t adviceText]);[t stop];CHECK(![t adviceText]);
}
static NSString *Two(NSString *key,NSString *a,NSString *b){NSString *format=TIOText(key);return [NSString stringWithFormat:format,a,b];}
static NSString *One(NSString *key,NSString *a){NSString *format=TIOText(key);return [NSString stringWithFormat:format,a];}
static NSString *Of(long is,long need){NSString *format=TIOText(@"headingProbe.range");return [NSString stringWithFormat:format,is,need];}
// How far the calibration is, from the glasses' own words.
static void Calibration(void){
 TIOHeadingProbe *t=Started();Details(t,(Say){.next=1});CHECK(!t.hasDiagnostics&&![t adviceText]);   // no value yet
 Values(t,(Why){.reason=4},0.1);CHECK(t.hasDiagnostics&&Advises(t,@"headingProbe.wait.still"));
 Details(t,(Say){.still=1,.next=1,.turn=12.9f,.tilt=4.2f});CHECK(([[t adviceText] isEqual:Two(@"headingProbe.wait.range",Of(12,30),Of(4,15))]));
 Values(t,(Why){.reason=6},2.5);CHECK(([[t adviceText] isEqual:Two(@"headingProbe.wait.again",Of(12,30),Of(4,15))]));
 // Exactly the edge is not enough, one direction isn't either. Far enough is no refusal, however long it lasts.
 Values(t,(Why){.reason=4},2.5);const struct {float turn,tilt;BOOL far;} looks[]={{30,20,NO},{40,15,NO},{360,3,NO},{30.5f,15.5f,YES}};
 for(unsigned i=0;i<4;i++){Details(t,(Say){.still=1,.next=1,.turn=looks[i].turn,.tilt=looks[i].tilt});CHECK(looks[i].far?Advises(t,@"headingProbe.wait.far"):[[t adviceText] isEqual:Two(@"headingProbe.wait.range",Of((long)looks[i].turn,30),Of((long)looks[i].tilt,15))]);}
 for(int i=0;i<90;i++){Details(t,(Say){.still=1,.next=1,.turn=50,.tilt=30});Values(t,(Why){.reason=4,.cells=9},1);}CHECK(Advises(t,@"headingProbe.wait.far"));
 // Refused, only when they say so, with the cause. Accepted, tried and unknown results are none.
 for(unsigned n=0;n<256;n++){
  Details(t,(Say){.still=1,.next=1,.turn=50,.tilt=30,.tried=1,.result=(uint8_t)n,.cause=4});BOOL refused=n==3||n==4||n==6;NSString *cause=TIOText(@"headingProbe.cause.4");
  CHECK((refused?[[t adviceText] isEqual:One(@"headingProbe.wait.refused",cause)]:Advises(t,@"headingProbe.wait.far")));
  CHECK([TIOHeadingTry(t.diagnostics) isEqual:n==0?TIOText(@"headingProbe.try.none"):n==2?TIOText(@"headingProbe.try.accepted"):refused?One(@"headingProbe.try.refused",cause):@(n).stringValue]);
 }
 NSMutableSet *all=[NSMutableSet new];for(unsigned n=0;n<256;n++){Details(t,(Say){.still=1,.next=1,.result=4,.cause=(uint8_t)n});NSString *w=TIOHeadingTry(t.diagnostics);CHECK(([w containsString:@(n).stringValue]&&![w containsString:@"headingProbe."]&&[[t adviceText] containsString:@(n).stringValue]));[all addObject:w];}CHECK(all.count==256);
 // Their word counts for 3 s. After it, and in a new test, the page goes back to the neutral line.
 Values(t,(Why){.reason=4},2.9);CHECK(t.hasDiagnostics);Values(t,(Why){.reason=4},0.2);CHECK(!t.hasDiagnostics&&[[t adviceText] isEqual:Number(@"headingProbe.wait.look",4)]);
 Details(t,(Say){.still=1,.next=1});[t stop];CHECK(!t.hasDiagnostics);CHECK([t start]);Values(t,(Why){.reason=4},0.1);CHECK(!t.hasDiagnostics);
 // The stages, and numbers that are none.
 CHECK([TIOHeadingRange(44.9,3,YES) isEqual:Of(44,60)]&&[TIOHeadingRange(24,2,NO) isEqual:Of(24,25)]&&[TIOHeadingRange(24,2,YES) isEqual:Of(24,40)]&&[TIOHeadingRange(62.5,0,YES) isEqual:@"62°"]&&[TIOHeadingRange(NAN,1,NO) isEqual:@"–"]);
 Details(t,(Say){.still=1,.next=1,.turn=NAN});CHECK([[t adviceText] isEqual:Number(@"headingProbe.wait.look",4)]);Details(t,(Say){.still=1,.stage=3,.turn=70,.tilt=50});CHECK([[t adviceText] isEqual:Number(@"headingProbe.wait.look",4)]);
 // Bytes of the wrong length change nothing.
 Details(t,(Say){.still=1,.next=1,.turn=7});NSMutableData *shorter=Diagnostics((Say){.still=1,.next=1,.turn=9});shorter.length--;((uint8_t *)shorter.mutableBytes)[12]--;CHECK(Give(t,shorter)&&t.diagnostics.turn==7);
}
static void Progress(void){
 TIOHeadingProbe *t=Started();CHECK(!t.restarts);
 // The turn: the glasses count to the left, the page to the right. Without a whole number nothing is made up.
 Values(t,(Why){.reason=4,.yaw=-35},0.1);CHECK([TIOHeadingTurn(t.value) isEqual:Number(@"headingProbe.turn.right",35)]);
 Values(t,(Why){.reason=4,.yaw=90.4f},0.1);CHECK([TIOHeadingTurn(t.value) isEqual:Number(@"headingProbe.turn.left",90)]);
 Values(t,(Why){.reason=4,.yaw=0.3f},0.1);CHECK([TIOHeadingTurn(t.value) isEqual:@"0°"]);Values(t,(Why){.reason=4,.yaw=NAN},0.1);CHECK([TIOHeadingTurn(t.value) isEqual:@"–"]);
 // Fewer cells than before: the glasses threw them away and start over.
 Values(t,(Why){.reason=4,.cells=20},1);CHECK(!t.restarts);Values(t,(Why){.reason=4,.cells=2},0.1);CHECK(t.restarts==1);Values(t,(Why){.reason=4},0.1);CHECK(t.restarts==2);Values(t,(Why){.reason=4,.cells=2},0.1);CHECK(t.restarts==2);
 // The words of the codes. An unknown one is its number.
 NSString *(^why)(uint8_t,uint8_t,BOOL)=^(uint8_t reason,uint8_t calibrated,BOOL valid){return TIOHeadingReason((THDValue){.reason=reason,.calibrated=calibrated,.valid=valid});};
 NSMutableSet *all=[NSMutableSet new];for(uint8_t n=0;n<=6;n++)if(n!=1){NSString *w=why(n,0,NO);CHECK(([w containsString:[NSString stringWithFormat:@"%u",n]]&&w.length>3&&![w hasPrefix:@"headingProbe."]));[all addObject:w];}[all addObject:why(4,1,NO)];CHECK(all.count==7);
 CHECK([why(1,0,NO) isEqual:@"1"]&&[why(77,1,NO) isEqual:@"77"]&&[why(0,1,YES) isEqual:@"–"]&&[why(3,1,YES) isEqual:why(3,1,NO)]);
 CHECK([TIOHeadingSensor(1) isEqual:@"ST"]&&[TIOHeadingSensor(2) isEqual:@"TDK"]&&[TIOHeadingSensor(0) isEqual:@"0"]&&[TIOHeadingSensor(9) isEqual:@"9"]);
 CHECK([TIOHeadingYesNo(1) isEqual:TIOText(@"headingProbe.yes")]&&[TIOHeadingYesNo(0) isEqual:TIOText(@"headingProbe.no")]&&[TIOHeadingYesNo(7) isEqual:@"7"]);
 [t stop];CHECK([t start]&&!t.restarts&&!t.reason);
}
// The copied text of a test that never got a direction holds everything that tells why, also after its end.
static void InvalidText(void){
 TIOHeadingProbe *t=Started();NSString *(^s)(NSString *)=^(NSString *k){return TIOText(k);};
 Now+=1;Tell(t,(Why){.reason=4,.cells=9,.yaw=20,.pitch=-3});Now+=1;Tell(t,(Why){.reason=3,.cells=12,.yaw=-40,.pitch=9});Now+=1;Tell(t,(Why){.reason=4,.cells=4,.yaw=-35,.pitch=0,.quality=0});
 // A pair without the glasses' direction: the phone's own and the turn.
 CHECK(![t mark]);[t phoneHeading:120 error:5];CHECK(!t.hasPair&&t.canMark&&[t mark]&&!t.marks[0].valid);NSString *line=TIOHeadingMarkText(t.marks[0]);
 CHECK(([line containsString:@"120°"]&&[line containsString:[NSString stringWithFormat:s(@"headingProbe.turn.right"),35l]]&&[line containsString:s(@"headingProbe.reason.4")]));
 Values(t,(Why){.valid=0,.reason=4,.cells=4,.yaw=-35},0.1);
 NSString *cells=[NSString stringWithFormat:s(@"headingProbe.cells"),4u,(unsigned)THD_CELLS];
 NSArray *want=@[s(@"hub.row.headingProbe"),s(@"headingProbe.text.noValid"),[NSString stringWithFormat:s(@"headingProbe.text.count"),4ul,3/2.1],
  [NSString stringWithFormat:s(@"headingProbe.text.invalid"),4ul,[@[[NSString stringWithFormat:s(@"headingProbe.text.reason"),3u,1ul],[NSString stringWithFormat:s(@"headingProbe.text.reason"),4u,3ul]] componentsJoinedByString:@" · "]],
  [NSString stringWithFormat:s(@"headingProbe.text.last"),s(@"headingProbe.no"),s(@"headingProbe.reason.4"),s(@"headingProbe.mode.none"),@"0.00"],
  [NSString stringWithFormat:s(@"headingProbe.text.turn"),[NSString stringWithFormat:s(@"headingProbe.turn.right"),35l]],
  [NSString stringWithFormat:s(@"headingProbe.text.calibration"),s(@"headingProbe.no"),s(@"headingProbe.no"),@"0.00",cells,12u,1ul],
  [NSString stringWithFormat:s(@"headingProbe.text.sensor"),@"ST"],s(@"headingProbe.text.noDetails"),
  [NSString stringWithFormat:s(@"headingProbe.text.marks.invalid"),1ul],[@"1. " stringByAppendingString:line],[@"   " stringByAppendingString:TIOHeadingMarkDetail(t.marks[0])]];
 CHECK([[t text] isEqual:[want componentsJoinedByString:@"\n"]]);[t stop];CHECK([[t text] isEqual:[want componentsJoinedByString:@"\n"]]);
 CHECK((![[t text] containsString:@"headingProbe."]&&![[t text] containsString:@"glasses-1"]&&![[t text] containsString:[NSString stringWithFormat:@"%u",Command(0).session]]));
 // Marks with and without a direction: the average is that of the ones with one. A stored calibration shows as in use from the start.
 CHECK([t start]);[t phoneHeading:80 error:5];Now+=1;Tell(t,(Why){.reason=4,.calibrated=1,.quality=0.5f});CHECK([t mark]);Now+=1;Tell(t,(Why){.valid=1,.calibrated=1,.mode=1,.quality=0.5f});CHECK([t mark]);
 CHECK(([[t text] containsString:[NSString stringWithFormat:s(@"headingProbe.text.marks"),2ul,@"+10°",@"+10°"]]&&[[t text] containsString:[NSString stringWithFormat:s(@"headingProbe.text.calibration"),s(@"headingProbe.yes"),s(@"headingProbe.yes"),@"0.50",[NSString stringWithFormat:s(@"headingProbe.cells"),0u,(unsigned)THD_CELLS],0u,0ul]]));
}
static void Text(void){
 TIOHeadingProbe *t=Started();NSString *(^s)(NSString *)=^(NSString *k){return TIOText(k);};
 CHECK(([[t text] isEqual:[@[s(@"hub.row.headingProbe"),s(@"headingProbe.text.noValid"),[NSString stringWithFormat:s(@"headingProbe.text.count"),0ul,0.0],s(@"headingProbe.text.noMarks")] componentsJoinedByString:@"\n"]]));
 Now+=2;Answer(t,179,1);[t phoneHeading:0 error:5];CHECK([t mark]);Now+=1;Answer(t,181,1);CHECK([t mark]&&t.marks.count==2&&t.marks[1].difference==-179&&t.marks[1].at==3);
 NSArray<NSString *> *lines=[[t text] componentsSeparatedByString:@"\n"];CHECK(lines.count==14&&[lines[3] isEqual:s(@"headingProbe.text.noInvalid")]);
 lines=[[lines subarrayWithRange:NSMakeRange(0,3)] arrayByAddingObjectsFromArray:@[lines[9],lines[10],lines[12]]];
 CHECK(([lines[1] isEqual:[NSString stringWithFormat:s(@"headingProbe.text.first"),2.0]])&&([lines[2] isEqual:[NSString stringWithFormat:s(@"headingProbe.text.count"),2ul,1.0]]));
 CHECK([lines[3] containsString:@"180°"]&&[lines[3] containsString:@"+179°"]);   // the average goes around the circle
 CHECK([lines[4] hasPrefix:@"1. 2.0"]&&[lines[5] hasPrefix:@"2. 3.0"]&&[lines[5] containsString:@"181°"]&&[lines[5] containsString:@"-179°"]&&[lines[5] containsString:s(@"headingProbe.mode.compass")]&&[lines[5] containsString:@"0.90"]);
 CHECK((![[t text] containsString:Peer]&&![[t text] containsString:[NSString stringWithFormat:@"%u",Command(0).session]]));
 CHECK([TIOHeadingDegrees(359.7) isEqual:@"0°"]&&[TIOHeadingDegrees(89.5) isEqual:@"90°"]&&[TIOHeadingDifference(4.4) isEqual:@"+4°"]&&[TIOHeadingDifference(-0.2) isEqual:@"0°"]&&[TIOHeadingMode(THD_MODE_UNKNOWN) isEqual:@"–"]);
}
// A mark holds everything the direction can be worked out from again, and the text the glasses' log.
static void Readings(void){
 TIOHeadingProbe *t=Started();NSString *(^s)(NSString *)=^(NSString *k){return TIOText(k);};[t phoneHeading:80.25 error:7];Tell(t,(Why){.valid=1,.calibrated=1,.mode=1,.yaw=12.3f,.pitch=-4,.reason=0});CHECK([t mark]&&!t.marks[0].hasSnapshot&&!t.marks[0].hasTilt&&t.marks[0].phoneError==7);
 CHECK(([TIOHeadingMarkDetail(t.marks[0]) containsString:s(@"headingProbe.text.held.unknown")]&&[TIOHeadingMarkDetail(t.marks[0]) rangeOfString:@"\n"].location==NSNotFound));
 CHECK(Give(t,Snapshot(5)));t.tilt=^BOOL(double *pitch,double *roll){*pitch=71.6;*roll=-3;return YES;};CHECK([t mark]);TIOHeadingMark *m=t.marks[1];NSString *all=TIOHeadingMarkDetail(m);
 CHECK(m.hasSnapshot&&m.snapshot.time==5000000&&m.hasTilt&&m.phonePitch==71.6);
 for(NSString *part in @[@"90.0",@"12.3",@"-4.0",@"80.2",@"7.0",@"72",@"-3",@"5.000",@"0.500 1.500 2.500",@"9.50 10.50 11.50",@"12.50 13.50 14.50",@"3.5000 4.5000 5.5000",@"6.5000 7.5000 8.5000",@"120.0",@"123.5",@"4.980"])CHECK([all containsString:part]);
 // A later one doesn't change the mark. A reading that didn't count shows as none.
 NSMutableData *none=Snapshot(6);((uint8_t *)none.mutableBytes)[THD_HEADER+0x63]=0;CHECK(Give(t,none)&&t.marks[1].snapshot.time==5000000&&[t mark]);CHECK(![TIOHeadingMarkDetail(t.marks[2]) containsString:@"12.50 13.50"]&&[TIOHeadingMarkDetail(t.marks[2]) containsString:@"9.50 10.50 11.50"]);
 // Before the first direction the sensors' line has none either, not north.
 NSMutableData *before=Snapshot(7);memset((uint8_t *)before.mutableBytes+THD_HEADER+0x4c,0,8);((uint8_t *)before.mutableBytes)[THD_HEADER+0x64]=0;CHECK(Give(t,before)&&[t mark]);NSString *line=TIOHeadingSnapshotText(t.marks[3].snapshot);
 NSString *without=[NSString stringWithFormat:s(@"headingProbe.text.sensors"),7.0,@"0.500 1.500 2.500",@"9.50 10.50 11.50",@"12.50 13.50 14.50",@"3.5000 4.5000 5.5000",@"6.5000 7.5000 8.5000",@"–",@"–",6.98];CHECK([line isEqual:without]&&[TIOHeadingMarkDetail(t.marks[3]) hasSuffix:line]);
 // The glasses' details in the text.
 Details(t,(Say){.still=1,.turn=44,.tilt=22,.stage=1,.next=3,.tried=2,.result=4,.cause=5,.refusals=2,.jumped=1});NSString *text=[t text];
 for(NSString *part in @[[NSString stringWithFormat:s(@"headingProbe.text.stage"),TIOHeadingStage(1),Of(44,60),Of(22,40),4u,2u],[NSString stringWithFormat:s(@"headingProbe.text.try"),One(@"headingProbe.try.refused",s(@"headingProbe.cause.5")),2u,2u,1.25,s(@"headingProbe.yes")],
  [NSString stringWithFormat:s(@"headingProbe.text.offset"),@"1.50 -20.00 33.25",44.5,47.25],[NSString stringWithFormat:s(@"headingProbe.text.readings"),120ul,[@[[NSString stringWithFormat:s(@"headingProbe.text.reason"),8u,12ul],[NSString stringWithFormat:s(@"headingProbe.text.reason"),9u,3ul]] componentsJoinedByString:@" · "],1u]])CHECK([text containsString:part]);
 CHECK(![text containsString:s(@"headingProbe.text.noDetails")]&&![text containsString:s(@"headingProbe.text.log")]);
 // No result is none since the last start over at most: a refusal may have come before it. Its other fields are cleared, so they are not told.
 Tell(t,(Why){.reason=4,.cells=8});Log(t,0.5,@"[Navigation] hard-iron candidate residual rejected level=1 residual=9.000");Tell(t,(Why){.reason=4});Details(t,(Say){.still=1,.next=1});text=[t text];NSString *none0=s(@"headingProbe.try.none");
 CHECK(t.restarts==1&&[text containsString:Two(@"headingProbe.text.try.none",none0,s(@"headingProbe.no"))]&&![text containsString:@"1.25 µT"]&&[text containsString:@"residual=9.000"]);
 [t stop];CHECK([t start]);Tell(t,(Why){.valid=1,.mode=1});
 // The log: the line that comes every second stays once in a row, with its last numbers; 40 lines at most; printable text only; the end of the test keeps it, a new one doesn't.
 CHECK(Log(t,1,@"[Navigation] grid norm raw=1\n")&&Log(t,2,@"[Navigation] grid norm raw=2\n")&&Log(t,3.25,@"[Navigation] grid norm raw=3 x=4\n")&&Log(t,4,@"[Navigation] ready level=1\n")&&Log(t,5,@"[Navigation] grid norm raw=5\n")&&Log(t,6,@"\n")&&Log(t,7,@"a\u00e4\tb"));
 text=[t text];NSString *head=s(@"headingProbe.text.log");NSArray *log=[[text substringFromIndex:NSMaxRange([text rangeOfString:head])+1] componentsSeparatedByString:@"\n"];
 CHECK(([log isEqual:@[@"3.2 [Navigation] grid norm raw=3 x=4 (×3)",@"4.0 [Navigation] ready level=1",@"5.0 [Navigation] grid norm raw=5",@"7.0 a??b"]]));
 // Any other line stays, also one that differs from the one before only in a number.
 NSArray *states=@[@"[Navigation] heading state mode=invalid invalid_reason=4 confidence=0.00",@"[Navigation] heading state mode=invalid invalid_reason=6 confidence=0.00",@"[Navigation] calibration state ready=0 stable=0 stage=none hard=none",@"[Navigation] calibration state ready=1 stable=1 stage=coarse hard=ready",@"[Navigation] grid norm unavailable: no accepted samples grids=0/0 epoch=2",@"[Navigation] grid norm raw=1"];
 for(NSString *l in states)CHECK(Log(t,8,l));text=[t text];for(NSString *l in states)CHECK(([text containsString:[NSString stringWithFormat:@"\n8.0 %@",l]]));CHECK([text rangeOfString:@"×2"].location==NSNotFound);
 for(int i=0;i<100;i++)CHECK(Log(t,10+i,[NSString stringWithFormat:@"%c%c %@",'a'+i%26,'a'+i/26,[@"" stringByPaddingToLength:170 withString:@"x" startingAtIndex:0]]));
 [t stop];text=[t text];log=[[text substringFromIndex:NSMaxRange([text rangeOfString:head])+1] componentsSeparatedByString:@"\n"];CHECK(log.count==40&&[log.lastObject hasPrefix:@"109.0 vd"]);for(NSString *l in log)CHECK(l.length<=200);
 CHECK((![text containsString:@"glasses-1"]&&![text containsString:[NSString stringWithFormat:@"%u",Command(0).session]]&&![text containsString:@"headingProbe."]&&![text containsString:@"%"]));
 // No more than 40 marks, so the text has an end.
 CHECK([t start]&&![[t text] containsString:head]);CHECK(Give(t,Snapshot(5)));Values(t,(Why){.valid=1,.mode=1},0.1);[t phoneHeading:80 error:5];for(int i=0;i<40;i++)CHECK(!t.full&&[t mark]);CHECK(t.full&&!t.canMark&&t.hasPair&&![t mark]&&t.marks.count==40);
 for(int i=0;i<100;i++)Log(t,10+i,[NSString stringWithFormat:@"%c%c %@",'a'+i%26,'a'+i/26,[@"" stringByPaddingToLength:170 withString:@"x" startingAtIndex:0]]);
 NSUInteger longest=[t text].length;printf("the longest copied text: %lu characters\n",(unsigned long)longest);CHECK(longest<40000);
}
int main(void){@autoreleasepool{Refusals();Ends();Answers();Results();Reasons();Calibration();Progress();Text();InvalidText();Readings();printf("HeadingProbeTests: PASS (%u checks)\n",Checks);}return 0;}
