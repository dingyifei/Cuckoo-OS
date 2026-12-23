/* Whether RayNeo's dashboard has the schedule widget (BoardWidgets.h): what each form of the glasses' answer says, our own question
 * with its number, and the answers to RayNeo's own questions, which are read in passing. */
#import <Foundation/Foundation.h>
#import "../BoardWidgets.h"
#import "../A2UIProbe.h"
static unsigned Checks;
#define CHECK(c) do{Checks++;if(!(c)){fprintf(stderr,"%s:%d: CHECK(%s)\n",__FILE__,__LINE__,#c);exit(1);}}while(0)
static NSString *const PairA=@"AA:BB:CC:00:11:22",*const PairB=@"RayNeo-iO-7788";
static NSString *Peer;static double T=100;static NSUInteger Changes;

static NSDictionary *Event(NSString *from,NSData *payload){return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":from,@"payload":payload}};}
static NSDictionary *Packet(unsigned type,uint32_t seq,int mode,id json){
 NSMutableData *d=[TIOA2UIPacket(type,seq,json) mutableCopy];CHECK(d);if(mode>=0){uint8_t m[2]={0x30,(uint8_t)mode};[d appendBytes:m length:2];}
 return Event(PairA,d);
}
static NSString *Text(id json){return [[NSString alloc]initWithData:[NSJSONSerialization dataWithJSONObject:json options:0 error:nil] encoding:NSUTF8StringEncoding];}
static NSDictionary *Config(id data){return @{@"cmd":@"dashboard_config",@"payload":@{@"version":@1,@"value":@0,@"mode":@0,@"data":data}};}
static NSDictionary *List(id widgets){return Config(Text(@{@"simple_mode":@0,@"widgets":widgets,@"widgets_data":@{@"weather":@{@"location_ids":@[@"1"]}}}));}
static NSDictionary *From(NSString *pair,NSDictionary *e){NSMutableDictionary *m=[e[@"message"] mutableCopy];m[@"deviceId"]=pair;return @{@"eventType":e[@"eventType"],@"message":m};}

static void Forms(void){
#define SAYS(json,is) CHECK([(TIOBoardWidgetsHaveSchedule(Packet(19,0,-1,json))?:NSNull.null) isEqual:(is)])
 id unknown=NSNull.null;
 SAYS(List((@[@2,@1,@3,@6])),@YES);SAYS(List(@[@2]),@NO);SAYS(List(@[]),@NO);SAYS(List((@[@1,@2,@3,@4,@5,@6])),@YES);SAYS(List((@[@1,@2,@4,@5,@6])),@NO);
 SAYS(Config((@{@"widgets":@[@3]})),@YES);SAYS(Config((@{@"widgets":@[@1]})),@NO);   /* an object instead of a text */
 SAYS(Config((@{@"widgets":@[@1],@"widgets_v2":@[@{@"id":@"3"}]})),@NO);
 /* newer kinds than the first six, also ones that nobody has seen yet */
 SAYS(List((@[@2,@7])),@NO);SAYS(List(@[@7]),@NO);SAYS(List((@[@2,@3,@9])),@YES);SAYS(List((@[@1,@2,@3,@4,@5,@6,@7])),@YES);SAYS(List((@[@3,@8,@1000])),@YES);SAYS(List(@[@1000]),@NO);
 /* the to-dos (2) by the same list */
#define TODOS(json,is) CHECK([(TIOBoardWidgetsHaveTodos(Packet(19,0,-1,json))?:NSNull.null) isEqual:(is)])
 TODOS(List(@[@3]),@NO);TODOS(List((@[@2,@3])),@YES);TODOS(List(@[@2]),@YES);TODOS(List((@[@1,@7])),@NO);TODOS(List(@[@0]),unknown);TODOS(List((@[@2,@2])),unknown);
 for(id bad in @[@[@7,@7],@[@7,@0],@[@3,@7.5],@[@1,@2,@3,@4,@5,@6,@6],@[@3,@3],@[@1,@1],@[@0],@[@-3],@[@2.5],@[@"3"],@[@YES],@[@3,NSNull.null],@[@[@3]],@{@"3":@1},@3,@"3",NSNull.null])SAYS(List(bad),unknown);
 SAYS(Config(Text((@{@"widgets_v2":@[@{@"id":@"3",@"type":@"native"}]}))),unknown);SAYS(Config(@"{}"),unknown);SAYS(Config(@""),unknown);SAYS(Config(@"[3]"),unknown);SAYS(Config(@"{\"widgets\":[3]"),unknown);SAYS(Config(@3),unknown);
 SAYS((@{@"cmd":@"dashboard_config"}),unknown);SAYS((@{@"cmd":@"dashboard_config",@"payload":@"3"}),unknown);SAYS((@{@"cmd":@3,@"payload":List(@[@3])[@"payload"]}),unknown);
 SAYS((@{@"cmd":@"weather_update",@"payload":List(@[@3])[@"payload"]}),unknown);
 CHECK(!TIOBoardWidgetsHaveSchedule(Packet(18,0,-1,List(@[@3]))));   /* RayNeo's own side of it */
 NSDictionary *good=Packet(19,0,-1,List(@[@3]));CHECK(TIOBoardWidgetsHaveSchedule(good));NSData *d=good[@"message"][@"payload"];
 for(id x in @[@{},@"x",@{@"eventType":@"messageReceived"},@{@"eventType":@"messageReceived",@"message":@"x"},@{@"eventType":@"fileShareSuccess",@"message":good[@"message"]},
  @{@"eventType":@"messageReceived",@"message":@{@"businessId":@20,@"deviceId":PairA,@"payload":d}},@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":PairA,@"payload":@"x"}},Event(PairA,[d subdataWithRange:NSMakeRange(0,d.length-1)]),Event(PairA,NSData.data)]){
  CHECK(!TIOBoardWidgetsHaveSchedule(x)&&!TIOBoardWidgetsIsOurs(x)&&!TIOBoardWidgetsConsume(x));TIOBoardObserveEvent(x);
 }
 CHECK(!Changes&&TIOBoardWidgetsNow()==TIOBoardWidgetsNotKnown);
}
static void Passing(void){
 Peer=PairA;TIOBoardObserveEvent(Packet(19,7,2,List(@[@2])));CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent&&Changes==1);
 TIOBoardObserveEvent(Packet(19,7,2,List(@[@2])));CHECK(Changes==1);
 TIOBoardObserveEvent(Packet(19,8,2,List((@[@2,@2]))));CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent);   /* a form that is not known says nothing */
 TIOBoardObserveEvent(Packet(19,0,-1,List(@[@3])));CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsPresent&&Changes==2);
 /* the to-dos have a state of their own: a change of theirs alone is told too */
 CHECK(TIOBoardWidgetsTodosNow()==TIOBoardWidgetsAbsent);TIOBoardObserveEvent(Packet(19,0,-1,List((@[@2,@3]))));CHECK(TIOBoardWidgetsTodosNow()==TIOBoardWidgetsPresent&&TIOBoardWidgetsNow()==TIOBoardWidgetsPresent&&Changes==3);
 TIOBoardObserveEvent(Packet(19,0,-1,List(@[@3])));CHECK(TIOBoardWidgetsTodosNow()==TIOBoardWidgetsAbsent&&Changes==4);
 /* one state for each pair; an answer from glasses that are not connected counts for nobody */
 TIOBoardObserveEvent(From(PairB,Packet(19,9,2,List(@[@2]))));CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsPresent);
 Peer=PairB;CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsNotKnown);TIOBoardObserveEvent(From(PairB,Packet(19,9,2,List(@[@2]))));CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent);
 Peer=PairA;CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsPresent);Peer=nil;CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsNotKnown);Peer=@"";CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsNotKnown);
}
static NSData *Sent;
static uint32_t Ask(void){
 Sent=nil;CHECK(TIOBoardWidgetsAsk(^BOOL(NSData *q){CHECK(TIOBoardWidgetsIsQuestion(q)&&TIOBoardWidgetsIsQuestion([q mutableCopy])&&!TIOBoardWidgetsIsQuestion([q subdataWithRange:NSMakeRange(0,q.length-1)])&&!TIOBoardWidgetsIsQuestion(nil));Sent=q;return YES;}));
 CHECK(Sent&&!TIOBoardWidgetsIsQuestion(Sent)&&TIOBoardWidgetsAsking());
 NSDictionary *p=TIOA2UIDecode(Sent);CHECK([p[@"type"] isEqual:@18]&&[p[@"mode"] isEqual:@1]&&[p[@"json"] isEqual:(@{@"cmd":@"dashboard_config",@"payload":@{@"version":@1,@"value":@0}})]);
 uint32_t n=[p[@"sequence"] unsignedIntValue];CHECK(n>=0x40000000&&n<0x7fffffff);return n;
}
static void Asking(void){
 BOOL(^never)(NSData *)=^BOOL(NSData *q){(void)q;CHECK(0);return NO;};
 Peer=nil;CHECK(!TIOBoardWidgetsAsk(never));Peer=PairA;CHECK(!TIOBoardWidgetsAsking()&&!TIOBoardWidgetsIsOurs(Packet(19,0,2,List(@[@3]))));   /* no question was asked: 0 is no number */
 CHECK(!TIOBoardWidgetsAsk(^BOOL(NSData *q){(void)q;return NO;})&&!TIOBoardWidgetsAsking());
 uint32_t n=Ask();CHECK(!TIOBoardWidgetsAsk(never));
 /* RayNeo's own answers pass, one with a number as high as ours too */
 for(NSNumber *other in @[@0,@7,@(n-1),@(n+1),@0x40000000,@0x7ffffffe])if(other.unsignedIntValue!=n){NSDictionary *e=Packet(19,other.unsignedIntValue,2,List(@[@3]));CHECK(!TIOBoardWidgetsIsOurs(e)&&!TIOBoardWidgetsConsume(e));}
 CHECK(!TIOBoardWidgetsIsOurs(Packet(19,n,1,List(@[@3])))&&!TIOBoardWidgetsIsOurs(Packet(18,n,2,List(@[@3])))&&TIOBoardWidgetsAsking());
 NSDictionary *mine=Packet(19,n,2,List(@[@2]));__block BOOL elsewhere=NO;dispatch_semaphore_t done=dispatch_semaphore_create(0);
 [NSThread detachNewThreadWithBlock:^{elsewhere=TIOBoardWidgetsIsOurs(mine);dispatch_semaphore_signal(done);}];dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);CHECK(elsewhere);
 NSUInteger changes=Changes;CHECK(TIOBoardWidgetsConsume(mine)&&TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent&&Changes==changes+1&&!TIOBoardWidgetsAsking());
 /* our number in an answer of a form that is not known: still ours, and nothing is known then */
 uint32_t m=Ask();CHECK(m!=n&&!TIOBoardWidgetsIsOurs(mine));CHECK(TIOBoardWidgetsConsume(Packet(19,m,2,@{@"code":@1}))&&TIOBoardWidgetsNow()==TIOBoardWidgetsNotKnown&&!TIOBoardWidgetsAsking());
 /* no answer for 5 s: not known; one after 6 s is taken all the same */
 TIOBoardObserveEvent(Packet(19,7,2,List(@[@2])));n=Ask();T+=4.9;CHECK(TIOBoardWidgetsAsking()&&TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent);
 changes=Changes;T+=.2;CHECK(!TIOBoardWidgetsAsking()&&Changes==changes+1&&TIOBoardWidgetsNow()==TIOBoardWidgetsNotKnown);
 T+=.9;CHECK(TIOBoardWidgetsConsume(Packet(19,n,2,List(@[@3])))&&TIOBoardWidgetsNow()==TIOBoardWidgetsPresent);
 /* RayNeo's question is answered while ours is out: that is known, and the time that passes takes nothing away */
 Ask();TIOBoardObserveEvent(Packet(19,7,2,List(@[@2])));T+=6;CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent&&!TIOBoardWidgetsAsking());
 /* other glasses meanwhile: their state stays, they can be asked, and an answer from the ones before says nothing about them */
 n=Ask();Peer=PairB;CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent);CHECK(TIOBoardWidgetsConsume(Packet(19,n,2,List(@[@3])))&&TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent);
 m=Ask();CHECK(TIOBoardWidgetsConsume(From(PairB,Packet(19,m,2,List(@[@3]))))&&TIOBoardWidgetsNow()==TIOBoardWidgetsPresent);
 /* an answer within the call that sends */
 CHECK(TIOBoardWidgetsAsk(^BOOL(NSData *q){return TIOBoardWidgetsConsume(From(PairB,Packet(19,[TIOA2UIDecode(q)[@"sequence"] unsignedIntValue],2,List(@[@2]))));})&&TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent&&!TIOBoardWidgetsAsking());
}
int main(void){@autoreleasepool{
 CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsNotKnown&&!TIOBoardWidgetsAsking());TIOBoardObserveEvent(Packet(19,0,-1,List(@[@3])));   /* before anyone set it up */
 TIOBoardWidgetsSetUp(^{return Peer;},^{return T;},^{Changes++;});
 Peer=PairA;Forms();Passing();Asking();
 printf("board-widgets: %u checks\n",Checks);
}return 0;}
