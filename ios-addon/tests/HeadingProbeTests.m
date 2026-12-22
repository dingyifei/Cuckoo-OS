// Developer > Heading test's model (HeadingProbe.m) against made-up glasses on the codec (heading_codec.c). What it pins: only a tap
// starts, and not without glasses, in the background or beside what it must not run beside, each with its reason and nothing sent;
// one START, one STOP with the same session, however the session ends (a tap, the page closing, the background, other glasses, a
// lost link, a trip or an update that comes up); a STOP never goes to other glasses, but to the first ones once they are back,
// whatever kept them away, and each pair gets its own; no
// answer in 5 s is said and the session goes on; answers of other glasses, other sessions or wrong bytes change nothing; the time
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
static BOOL Answer(TIOHeadingProbe *t,float heading,uint8_t valid){return [t consume:Event(@"glasses-1",THD_BUSINESS,Value(Command(Sent.count-1).session,heading,valid))];}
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
static void Text(void){
 TIOHeadingProbe *t=Started();NSString *(^s)(NSString *)=^(NSString *k){return TIOText(k);};
 CHECK(([[t text] isEqual:[@[s(@"hub.row.headingProbe"),s(@"headingProbe.text.noValid"),[NSString stringWithFormat:s(@"headingProbe.text.count"),0ul,0.0],s(@"headingProbe.text.noMarks")] componentsJoinedByString:@"\n"]]));
 Now+=2;Answer(t,179,1);[t phoneHeading:0 error:5];CHECK([t mark]);Now+=1;Answer(t,181,1);CHECK([t mark]&&t.marks.count==2&&t.marks[1].difference==-179&&t.marks[1].at==3);
 NSArray<NSString *> *lines=[[t text] componentsSeparatedByString:@"\n"];CHECK(lines.count==6);
 CHECK(([lines[1] isEqual:[NSString stringWithFormat:s(@"headingProbe.text.first"),2.0]])&&([lines[2] isEqual:[NSString stringWithFormat:s(@"headingProbe.text.count"),2ul,1.0]]));
 CHECK([lines[3] containsString:@"180°"]&&[lines[3] containsString:@"+179°"]);   // the average goes around the circle
 CHECK([lines[4] hasPrefix:@"1. 2.0"]&&[lines[5] hasPrefix:@"2. 3.0"]&&[lines[5] containsString:@"181°"]&&[lines[5] containsString:@"-179°"]&&[lines[5] containsString:s(@"headingProbe.mode.compass")]&&[lines[5] containsString:@"0.90"]);
 CHECK((![[t text] containsString:Peer]&&![[t text] containsString:[NSString stringWithFormat:@"%u",Command(0).session]]));
 CHECK([TIOHeadingDegrees(359.7) isEqual:@"0°"]&&[TIOHeadingDegrees(89.5) isEqual:@"90°"]&&[TIOHeadingDifference(4.4) isEqual:@"+4°"]&&[TIOHeadingDifference(-0.2) isEqual:@"0°"]&&[TIOHeadingMode(THD_MODE_UNKNOWN) isEqual:@"–"]);
}
int main(void){@autoreleasepool{Refusals();Ends();Answers();Text();printf("HeadingProbeTests: PASS (%u checks)\n",Checks);}return 0;}
