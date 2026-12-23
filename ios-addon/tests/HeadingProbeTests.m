// Developer > Heading test's model (HeadingProbe.m) against made-up glasses on the codec (heading_codec.c). What it pins: only a tap
// starts, and not without glasses, in the background or beside what it must not run beside, each with its reason and nothing sent;
// one START, one STOP with the same session, however the session ends (a tap, the page closing, the background, other glasses, a
// lost link, a trip or an update that comes up); a STOP never goes to other glasses, but to the first ones once they are back,
// whatever kept them away, and each pair gets its own; no
// answer in 5 s is said and the session goes on, as are a START that was taken without a value after it and values that stop; why there is no
// direction, in words, the calibration's progress and the turn; that a minute of invalid values is said to be the calibration's, refused only when the head moved far enough for the glasses to try one; a
// refused START ends the session, with a STOP only when something may still run; answers of other glasses, other sessions or wrong bytes change nothing; the time
// to the first valid value, the age, the rate, the pair and the marks; and that the copied text holds no more than its numbers.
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
// Looks from straight ahead to so far aside and up, and stays there: more degrees than cells need no more than that.
static void Look(TIOHeadingProbe *t,Why w,float aside,float up,double seconds){Why ahead=w;ahead.yaw=ahead.pitch=0;Values(t,ahead,0.1);w.yaw=-aside;w.pitch=up;Values(t,w,seconds-0.1);}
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
 // Nothing gathered: hold still. Something gathered: look around. A calibration in use that the field doesn't fit, and the other reasons.
 Values(t,(Why){.reason=4},1);CHECK(Advises(t,@"headingProbe.wait.still"));Values(t,(Why){.reason=4,.cells=3},1);CHECK(Advises(t,@"headingProbe.wait.look"));
 const struct {Why why;__unsafe_unretained NSString *key;} each[]={{{.reason=2},@"headingProbe.wait.compass"},{{.reason=3},@"headingProbe.wait.motion"},{{.reason=4,.calibrated=1},@"headingProbe.wait.field"},{{.reason=5},@"headingProbe.wait.weak"},{{.reason=6},@"headingProbe.wait.disturbed"}};
 for(unsigned i=0;i<sizeof each/sizeof each[0];i++){t=Started();Values(t,each[i].why,1);CHECK(Advises(t,each[i].key));}
 for(unsigned n=0;n<256;n++)if(n<2||n>6){t=Started();Values(t,(Why){.reason=(uint8_t)n},1);CHECK(([[t adviceText] isEqual:Number(@"headingProbe.wait.other",n)]));}
 // One hard move among the others changes nothing in the words; a run of them does. The last value's own reason stays readable.
 t=Started();Values(t,(Why){.reason=4,.cells=3},2);Values(t,(Why){.reason=3,.cells=3},0.3);CHECK(t.value.reason==3&&t.reason==4&&Advises(t,@"headingProbe.wait.look"));Values(t,(Why){.reason=3,.cells=3},2);CHECK(t.reason==3&&Advises(t,@"headingProbe.wait.motion"));
 // Values that stop, a valid value and the end of the test have no such words.
 Now+=3.1;CHECK(t.stalled&&![t adviceText]);Values(t,(Why){.valid=1,.calibrated=1,.mode=1},0.1);CHECK(![t adviceText]);Values(t,(Why){.reason=4},0.1);CHECK([t adviceText]);[t stop];CHECK(![t adviceText]);
 // A minute of values, not of waiting: a gap counts for a second at most, and a valid value starts the count anew.
 t=Started();Look(t,(Why){.reason=4,.cells=9},40,20,30);Now+=40;Values(t,(Why){.reason=4,.cells=9},28);CHECK(Advises(t,@"headingProbe.wait.look"));Values(t,(Why){.reason=4,.cells=9},2);CHECK(([[t adviceText] isEqual:Number(@"headingProbe.late",4)]&&[[t adviceText] containsString:@"4"]));
 Values(t,(Why){.valid=1,.calibrated=1,.mode=1},0.1);Values(t,(Why){.reason=4,.cells=9},5);CHECK(Advises(t,@"headingProbe.wait.look"));
 t=Started();Values(t,(Why){.reason=4},62);CHECK(([[t adviceText] isEqual:Number(@"headingProbe.late.empty",4)]));   // nothing was gathered, so nothing was refused
 // The glasses try a calibration only above 30 and 15 degrees with five cells, all from the same gathering. Until then nothing was refused either.
 const struct {float aside,up;uint16_t cells;BOOL tried;} looks[]={{40,0,5,NO},{0,20,5,NO},{40,8,9,NO},{30,20,9,NO},{40,15,9,NO},{40,20,4,NO},{0,0,2,NO},{31,16,5,YES}};
 for(unsigned i=0;i<sizeof looks/sizeof looks[0];i++)for(uint8_t why=4;why<=6;why+=2){t=Started();Look(t,(Why){.reason=why,.cells=looks[i].cells},looks[i].aside,looks[i].up,62);CHECK(([[t adviceText] isEqual:Number(looks[i].tried?@"headingProbe.late":@"headingProbe.late.look",why)]));}
 t=Started();Look(t,(Why){.reason=4,.cells=9},40,5,30);Look(t,(Why){.reason=4,.cells=6},5,20,32);CHECK((t.restarts==1&&[[t adviceText] isEqual:Number(@"headingProbe.late.look",4)]));
 t=Started();Look(t,(Why){.reason=4,.cells=9},40,20,30);Values(t,(Why){.reason=4,.cells=2},32);CHECK((t.restarts==1&&[[t adviceText] isEqual:Number(@"headingProbe.late",4)]));   // tried, refused and thrown away
 [t stop];CHECK([t start]);Values(t,(Why){.reason=4,.cells=9},62);CHECK(([[t adviceText] isEqual:Number(@"headingProbe.late.look",4)]));   // a new session has tried nothing
 // What is not the calibration's doing keeps its own words, whatever was gathered.
 const struct {uint8_t reason;__unsafe_unretained NSString *key;} own[]={{2,@"headingProbe.wait.compass"},{3,@"headingProbe.wait.motion"},{5,@"headingProbe.wait.weak"}};
 for(unsigned i=0;i<3;i++)for(int far=0;far<2;far++){t=Started();Look(t,(Why){.reason=own[i].reason,.cells=9},far?40:0,far?20:0,62);CHECK(Advises(t,own[i].key));}
 t=Started();Values(t,(Why){.reason=6,.calibrated=1},62);CHECK(([[t adviceText] isEqual:Number(@"headingProbe.late",6)]));
 t=Started();Values(t,(Why){.reason=3,.calibrated=1},62);CHECK(Advises(t,@"headingProbe.wait.motion"));   // the calibration is not what is wrong
}
static void Progress(void){
 TIOHeadingProbe *t=Started();CHECK(!t.sideways&&!t.upDown&&!t.restarts);
 // The turn: the glasses count to the left, the page to the right. Without a whole number nothing is made up.
 Values(t,(Why){.reason=4,.yaw=-35},0.1);CHECK([TIOHeadingTurn(t.value) isEqual:Number(@"headingProbe.turn.right",35)]);
 Values(t,(Why){.reason=4,.yaw=90.4f},0.1);CHECK([TIOHeadingTurn(t.value) isEqual:Number(@"headingProbe.turn.left",90)]);
 Values(t,(Why){.reason=4,.yaw=0.3f},0.1);CHECK([TIOHeadingTurn(t.value) isEqual:@"0°"]);Values(t,(Why){.reason=4,.yaw=NAN},0.1);CHECK([TIOHeadingTurn(t.value) isEqual:@"–"]);
 // What was looked at counts from the first filled cell, across the back too, and up to a whole turn.
 CHECK(!t.sideways&&!t.upDown);for(int yaw=170;yaw<=200;yaw+=10)Values(t,(Why){.reason=4,.cells=2,.yaw=yaw>180?yaw-360:yaw,.pitch=(yaw-170)/3.0f},0.1);CHECK(fabs(t.sideways-30)<1e-3&&fabs(t.upDown-10)<1e-3);
 Values(t,(Why){.reason=4,.cells=5,.yaw=NAN,.pitch=NAN},0.1);CHECK(fabs(t.sideways-30)<1e-3&&fabs(t.upDown-10)<1e-3);
 for(int yaw=-160;yaw<700;yaw+=20)Values(t,(Why){.reason=4,.cells=20,.yaw=(float)thd_difference(yaw,0)},0.1);CHECK(t.sideways==360&&!t.restarts);
 // Fewer cells than before: the glasses threw them away and start over, and so does this.
 Values(t,(Why){.reason=4,.cells=2,.yaw=10},0.1);CHECK(t.restarts==1&&!t.sideways&&!t.upDown);Values(t,(Why){.reason=4,.yaw=10},0.1);CHECK(t.restarts==2);Values(t,(Why){.reason=4,.cells=2,.yaw=14},0.1);CHECK(t.restarts==2&&!t.sideways);
 // The words of the codes. An unknown one is its number.
 NSString *(^why)(uint8_t,uint8_t,BOOL)=^(uint8_t reason,uint8_t calibrated,BOOL valid){return TIOHeadingReason((THDValue){.reason=reason,.calibrated=calibrated,.valid=valid});};
 NSMutableSet *all=[NSMutableSet new];for(uint8_t n=0;n<=6;n++)if(n!=1){NSString *w=why(n,0,NO);CHECK(([w containsString:[NSString stringWithFormat:@"%u",n]]&&w.length>3&&![w hasPrefix:@"headingProbe."]));[all addObject:w];}[all addObject:why(4,1,NO)];CHECK(all.count==7);
 CHECK([why(1,0,NO) isEqual:@"1"]&&[why(77,1,NO) isEqual:@"77"]&&[why(0,1,YES) isEqual:@"–"]&&[why(3,1,YES) isEqual:why(3,1,NO)]);
 CHECK([TIOHeadingSensor(1) isEqual:@"ST"]&&[TIOHeadingSensor(2) isEqual:@"TDK"]&&[TIOHeadingSensor(0) isEqual:@"0"]&&[TIOHeadingSensor(9) isEqual:@"9"]);
 CHECK([TIOHeadingYesNo(1) isEqual:TIOText(@"headingProbe.yes")]&&[TIOHeadingYesNo(0) isEqual:TIOText(@"headingProbe.no")]&&[TIOHeadingYesNo(7) isEqual:@"7"]);
 [t stop];CHECK([t start]&&!t.restarts&&!t.sideways&&!t.upDown&&!t.reason);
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
  [NSString stringWithFormat:s(@"headingProbe.text.turn"),[NSString stringWithFormat:s(@"headingProbe.turn.right"),35l],60l,12l],
  [NSString stringWithFormat:s(@"headingProbe.text.calibration"),s(@"headingProbe.no"),s(@"headingProbe.no"),@"0.00",cells,12u,1ul],
  [NSString stringWithFormat:s(@"headingProbe.text.sensor"),@"ST"],
  [NSString stringWithFormat:s(@"headingProbe.text.marks.invalid"),1ul],[@"1. " stringByAppendingString:line]];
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
 NSArray<NSString *> *lines=[[t text] componentsSeparatedByString:@"\n"];CHECK(lines.count==11&&[lines[3] isEqual:s(@"headingProbe.text.noInvalid")]);
 lines=[[lines subarrayWithRange:NSMakeRange(0,3)] arrayByAddingObjectsFromArray:[lines subarrayWithRange:NSMakeRange(8,3)]];
 CHECK(([lines[1] isEqual:[NSString stringWithFormat:s(@"headingProbe.text.first"),2.0]])&&([lines[2] isEqual:[NSString stringWithFormat:s(@"headingProbe.text.count"),2ul,1.0]]));
 CHECK([lines[3] containsString:@"180°"]&&[lines[3] containsString:@"+179°"]);   // the average goes around the circle
 CHECK([lines[4] hasPrefix:@"1. 2.0"]&&[lines[5] hasPrefix:@"2. 3.0"]&&[lines[5] containsString:@"181°"]&&[lines[5] containsString:@"-179°"]&&[lines[5] containsString:s(@"headingProbe.mode.compass")]&&[lines[5] containsString:@"0.90"]);
 CHECK((![[t text] containsString:Peer]&&![[t text] containsString:[NSString stringWithFormat:@"%u",Command(0).session]]));
 CHECK([TIOHeadingDegrees(359.7) isEqual:@"0°"]&&[TIOHeadingDegrees(89.5) isEqual:@"90°"]&&[TIOHeadingDifference(4.4) isEqual:@"+4°"]&&[TIOHeadingDifference(-0.2) isEqual:@"0°"]&&[TIOHeadingMode(THD_MODE_UNKNOWN) isEqual:@"–"]);
}
int main(void){@autoreleasepool{Refusals();Ends();Answers();Results();Reasons();Progress();Text();InvalidText();printf("HeadingProbeTests: PASS (%u checks)\n",Checks);}return 0;}
