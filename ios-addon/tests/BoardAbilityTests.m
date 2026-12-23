/* What the connected glasses can do with a layout, and the one place that sends to them (BoardSend.m): the rule by itself, then the real
 * file with the real link, draft store, widget question and connection (ProtocolContext.m) on a virtual clock. No byte may leave for
 * glasses that did not say on this link that they take a layout, nor during an update, and a lost link ends what was under way. */
#import "FeaturesOffHarness.h"
#import "../BoardSend.m"
#import "../A2UIProbe.h"
#import <objc/runtime.h>

/* ---- the app around it ---- */
static NSString *Home;NSString *TIOTestHome(void){return Home;}
/* BoardSend.m's settings are in a file of this run alone: two runs at once must not meet, and the app's own on this Mac stay as they are. */
static NSString *Settings;
static void OwnSettings(void){
 [NSFileManager.defaultManager removeItemAtPath:Home error:nil];CHECK([NSFileManager.defaultManager createDirectoryAtPath:Home withIntermediateDirectories:YES attributes:nil error:nil]);
 Settings=[Home stringByAppendingPathComponent:@"settings"];Method m=class_getInstanceMethod(NSUserDefaults.class,@selector(initWithSuiteName:));
 id(*real)(id,SEL,NSString *)=(id(*)(id,SEL,NSString *))method_getImplementation(m);
 method_setImplementation(m,imp_implementationWithBlock(^id(id self,NSString *name){return real(self,@selector(initWithSuiteName:),[name isEqual:@"org.turboio.addon.board"]?Settings:name);}));
 NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.board"];[d setObject:@1 forKey:@"mine"];CHECK([d persistentDomainForName:Settings].count==1);[d removeObjectForKey:@"mine"];
}
static double T=1000;static NSTimeInterval FakeUptime(id self,SEL cmd){(void)self;(void)cmd;return T;}
static UIApplicationState State;
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return State;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return UIBackgroundTaskInvalid;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
static id Stage;NSDictionary *TIOOTAFlashStatus(void){return Stage?@{@"stage":Stage}:@{};}
/* Glasses runtime: the last status and when it came, and whether a question is out. */
NSString *const TDGlassesStatusDidChangeNotification=@"TDGlassesStatusDidChange";
static uint32_t Caps;static double SampleAt;static BOOL Out,Takeable;static NSUInteger Asks;
uint32_t TDGlassesCapsAfter(double uptime){return SampleAt>=uptime&&T-SampleAt<=300?Caps:0;}
BOOL TDGlassesAsking(void){return Out;}
BOOL TDGlassesCapsRefresh(void){Asks++;if(!Takeable||Out)return NO;Out=YES;return YES;}
static void Status(uint32_t caps){Out=NO;Caps=caps;SampleAt=T;[NSNotificationCenter.defaultCenter postNotificationName:TDGlassesStatusDidChangeNotification object:nil];}

static const uint32_t New=TD_CAPS_SENT,Old=TD_CAPS_SENT&~(TD_CAP_BOARD|TD_CAP_BOARD_STORE);
static NSUInteger Notes;
static void Wait(double seconds){T+=seconds;Spin(.3);}   /* the clock goes on by this much, and the timer of a quarter of a second has run */
/* One call of ours, decoded; op -1: the question for the widget list. */
static int Op(NSData *p,TBCfgPacket *q){static uint8_t raw[TB_CFG_RAW_MAX];size_t n=tb_cfg_unwrap(p.bytes,p.length,raw,sizeof raw,false);if(n&&tb_cfg_decode(raw,n,q,false))return q->op;CHECK([TIOA2UIDecode(p)[@"json"][@"cmd"] isEqual:@"dashboard_config"]);return -1;}
static int LastOp(void){TBCfgPacket q;return Op(Payloads.lastObject,&q);}
static NSDictionary *Message(NSData *p){return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":p}};}
/* The glasses' answer to the last packet, with the built-in layout in use. */
static NSDictionary *Reply(NSData *question){
 TBCfgPacket q,a={0};int op=Op(question,&q);CHECK(op>=0);a.op=q.op;a.seq=q.seq;a.sid=op==TB_OP_QUERY?77:q.sid;
 if(op==TB_OP_QUERY)a.c=TB_CFG_CAP|TB_REC_VERSION<<16;else if(op==TB_OP_BEGIN)a.a=q.a;else if(op==TB_OP_CHUNK)a.a=q.a+(uint32_t)q.length;else if(op==TB_OP_COMMIT||op==TB_OP_RESET)a.a=1;
 uint8_t raw[TB_CFG_RAW_MAX],wire[TB_CFG_WIRE_MAX];size_t n=tb_cfg_wrap(wire,sizeof wire,raw,tb_cfg_packet(raw,sizeof raw,&a,true),true);CHECK(n);return Message([NSData dataWithBytes:wire length:n]);
}
static NSDictionary *List(NSData *question,NSString *data){NSMutableData *d=[TIOA2UIPacket(19,[TIOA2UIDecode(question)[@"sequence"] unsignedIntValue],@{@"cmd":@"dashboard_config",@"payload":@{@"data":data}}) mutableCopy];[d appendBytes:"\x30\x02" length:2];return Message(d);}
static void Answer(void){CHECK(TIOBoardConsume(Reply(Payloads.lastObject)));}
static void Finish(void){int n=0;while(Link.busy){Answer();CHECK(++n<20);}}
/* Nothing at all can be sent now. */
static void Shut(void){NSUInteger calls=Calls.count;TIOBoardLink *l=TIOBoardLinkShared();CHECK(![l read]&&![l sendDraft:NO]&&![l sendDraft:YES]&&![l reset]&&!l.busy);[l cancel];Wait(1);CHECK(Calls.count==calls&&TIOBoardIdleForOTA());}

static void Rule(void){
 BOOL takes=NO;
#define SAYS(connected,caps,asking,is) CHECK(TIOBoardAbilityOf(connected,caps,asking,&takes)==(is))
 SAYS(NO,0,NO,TIOBoardAbilityNotConnected);SAYS(NO,New,YES,TIOBoardAbilityNotConnected);CHECK(!takes);
 SAYS(YES,0,YES,TIOBoardAbilityAsking);SAYS(YES,0,NO,TIOBoardAbilityNotKnown);
 SAYS(YES,Old,NO,TIOBoardAbilityNeedsFirmware);SAYS(YES,Old,YES,TIOBoardAbilityNeedsFirmware);SAYS(YES,TD_CAP_BOARD,NO,TIOBoardAbilityNeedsFirmware);CHECK(!takes);
 SAYS(YES,New&~TD_CAP_BOARD,NO,TIOBoardAbilityReady);CHECK(takes);   /* the board is off on this start: a layout can still be read and reset */
 SAYS(YES,0,NO,TIOBoardAbilityReady);SAYS(YES,0,YES,TIOBoardAbilityReady);SAYS(NO,0,NO,TIOBoardAbilityNotConnected);CHECK(takes);
 SAYS(YES,Old,NO,TIOBoardAbilityNeedsFirmware);CHECK(!takes);SAYS(YES,0,NO,TIOBoardAbilityNotKnown);
}
static void Asking_(void){
 CHECK(TIOBoardIdleForOTA()&&!Link&&TIOBoardAbilityNow()==TIOBoardAbilityNotConnected);
 CHECK(!TIOBoardConsume(Message([@"stock" dataUsingEncoding:NSUTF8StringEncoding]))&&!Link);
 CHECK(!TIOBoardAskGlasses()&&!Asks);Shut();
 StockConnects();Spin(.02);CHECK(TIOBoardAbilityNow()==TIOBoardAbilityNotKnown);Shut();
 CHECK(!TIOBoardAskGlasses()&&Asks==1&&TIOBoardAbilityNow()==TIOBoardAbilityNotKnown&&!Clock);   /* another file is under way */
 Takeable=YES;NSUInteger notes=Notes;CHECK(TIOBoardAskGlasses()&&Notes>notes&&TIOBoardAbilityNow()==TIOBoardAbilityAsking);
 Shut();Wait(16);CHECK(TIOBoardAbilityNow()==TIOBoardAbilityAsking);notes=Notes;   /* 17 s: a question waits that long for its file */
 Out=NO;Wait(.3);CHECK(Notes==notes+1&&TIOBoardAbilityNow()==TIOBoardAbilityNotKnown&&!Clock);Shut();
 /* glasses that take none get nothing, not even the question for the widget list */
 CHECK(TIOBoardAskGlasses());Status(Old);CHECK(TIOBoardAbilityNow()==TIOBoardAbilityNeedsFirmware);Shut();CHECK(!Calls.count&&!Clock);
}
static void Ready(void){
 CHECK(TIOBoardAskGlasses()&&!Calls.count);NSUInteger notes=Notes;Status(New);
 CHECK(TIOBoardAbilityNow()==TIOBoardAbilityReady&&Notes>notes&&Calls.count==1&&LastOp()==-1&&!TIOBoardIdleForOTA());   /* the widget list, once */
 NSData *question=Payloads.lastObject;CHECK(TIOBoardWidgetsIsOurs(List(question,@"{\"widgets\":[1]}"))&&TIOBoardConsume(List(question,@"{\"widgets\":[1]}")));
 CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent&&TIOBoardIdleForOTA()&&!Clock);Status(New);CHECK(Calls.count==1);
 CHECK([TIOBoardLinkShared() read]&&Calls.count==2&&LastOp()==TB_OP_QUERY&&[Calls.lastObject isEqual:@"business 15"]&&Clock&&!TIOBoardIdleForOTA());
 Finish();CHECK(TIOBoardIdleForOTA()&&!Clock&&Link.outcome==TIOBoardOutcomeNone&&TIOBoardDraftShared().builtIn);
 T+=301;CHECK(!TDGlassesCapsAfter(0)&&TIOBoardAbilityNow()==TIOBoardAbilityReady);   /* the status is too old, the glasses are the same */
 TIOBoardLayout l=TIOBoardDraftShared().draft;l.soon=l.soon==5?15:5;[Drafts setDraft:&l];
 CHECK([Link sendDraft:NO]);NSTimer *clock=Clock;CHECK(clock.valid);Answer();Answer();CHECK(Link.busy&&Clock==clock);   /* one timer for the whole send */
 Finish();CHECK(!clock.valid&&!Clock&&Link.outcome==TIOBoardOutcomeSaved&&LastOp()==TB_OP_COMMIT);
 /* silence: the timer brings the second QUERY and the end */
 NSUInteger calls=Calls.count;CHECK([Link read]);Wait(3);CHECK(Calls.count==calls+2&&Link.busy);Wait(3);CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomeNoAnswer&&!Clock&&TIOBoardIdleForOTA());
 /* the widget list without an answer */
 Takeable=NO;calls=Calls.count;CHECK(!TIOBoardAskGlasses()&&Calls.count==calls+1&&LastOp()==-1&&TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent&&!TIOBoardIdleForOTA());
 notes=Notes;Wait(5);CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsNotKnown&&Notes>notes&&TIOBoardIdleForOTA()&&!Clock&&Calls.count==calls+1);Takeable=YES;
}
static NSData *Packet(BOOL reply){TBCfgPacket q={.op=TB_OP_QUERY,.sid=reply,.seq=3,.c=9};uint8_t raw[TB_CFG_RAW_MAX],wire[TB_CFG_WIRE_MAX];size_t n=tb_cfg_wrap(wire,sizeof wire,raw,tb_cfg_packet(raw,sizeof raw,&q,reply),reply);CHECK(n);return [NSData dataWithBytes:wire length:n];}
static NSData *Query(void){return Packet(NO);}
/* What may be handed over, by its bytes, and when. */
static void Bytes(void){
 NSData *good=Query();NSUInteger calls=Calls.count;CHECK(Deliver(good)&&Calls.count==++calls);
 NSMutableData *changed=[good mutableCopy];((uint8_t *)changed.mutableBytes)[20]^=1;
 for(NSData *bad in @[changed,Packet(YES),[good subdataWithRange:NSMakeRange(0,good.length-2)],NSData.data,TIOA2UIPacket(18,5,@{@"cmd":@"dashboard_config"}),TIOA2UIPacket(18,5,@{@"cmd":@"weather_update"}),[@"TBS:" dataUsingEncoding:NSUTF8StringEncoding]])CHECK(!Deliver(bad));
 __block BOOL other=YES;dispatch_semaphore_t done=dispatch_semaphore_create(0);[NSThread detachNewThreadWithBlock:^{other=Deliver(good);dispatch_semaphore_signal(done);}];dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);CHECK(!other);
 for(id stage in @[@1,@2,@3,@"0",NSNull.null]){Stage=stage;CHECK(!Deliver(good));Shut();}Stage=nil;CHECK(!Deliver(good));Shut();Stage=@0;
 State=UIApplicationStateBackground;CHECK(!Deliver(good));Shut();State=UIApplicationStateInactive;CHECK(Deliver(good)&&Calls.count==++calls);State=UIApplicationStateActive;
 Only=TIOFeature_menu;CHECK(!Deliver(good));Only=-1;CHECK(Calls.count==calls);
 /* an update that starts under a transfer: nothing more goes out */
 CHECK([Link read]);calls=Calls.count;Stage=@1;Wait(3);CHECK(!Link.busy&&Calls.count==calls);Stage=@0;
}
static void Losses(void){
 /* the link goes in the middle of a transfer */
 CHECK([Link read]);TIOProtocolObserveLink(LinkEvent(NO));CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomeLinkLost&&TIOBoardAbilityNow()==TIOBoardAbilityNotConnected&&!Clock);Shut();
 /* back within five minutes, maybe with other firmware: the status from before says nothing */
 T+=10;TIOProtocolObserveLink(LinkEvent(YES));CHECK(T-SampleAt>300);SampleAt=T-20;CHECK(TDGlassesCapsAfter(0)==New&&TIOBoardAbilityNow()==TIOBoardAbilityNotKnown);Shut();
 CHECK(!Deliver(Query())&&!Deliver(nil));Status(Old);CHECK(TIOBoardAbilityNow()==TIOBoardAbilityNeedsFirmware&&!Deliver(Query()));Shut();Status(New);CHECK(TIOBoardAbilityNow()==TIOBoardAbilityReady);
 /* a loss while other glasses are up: the link state stays */
 TIOProtocolObserveLink(@{@"eventType":@"bleStateChanged",@"device":@{@"id":@"glasses-2",@"isConnected":@YES}});CHECK([Link read]);
 TIOProtocolObserveLink(@{@"eventType":@"bleStateChanged",@"device":@{@"id":@"glasses-3",@"isConnected":@NO}});CHECK(Link.busy&&TIOBoardAbilityNow()==TIOBoardAbilityReady);
 T+=1;TIOProtocolObserveLink(LinkEvent(NO));CHECK(TIOProtocolLinkState()==TIOProtocolLinkUp&&!Link.busy&&Link.outcome==TIOBoardOutcomeLinkLost&&TIOBoardAbilityNow()==TIOBoardAbilityNotKnown);Shut();
 TIOProtocolObserveLink(LinkEvent(YES));Status(New);CHECK(TIOBoardAbilityNow()==TIOBoardAbilityReady);
 /* other glasses: another draft, and nothing is known of what they can do; back again, the first ones have to say it again */
 TIOBoardLayout mine=TIOBoardDraftShared().draft,built;tio_board_default(&built);CHECK(memcmp(&mine,&built,sizeof mine));CHECK([Link read]);Caps=0;
 TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":@"glasses-2",@"businessId":@20});CHECK(TIOBoardAbilityNow()==TIOBoardAbilityNotKnown);Spin(.02);CHECK(!Link.busy);
 TIOBoardLayout theirs=TIOBoardDraftShared().draft;CHECK(!memcmp(&theirs,&built,sizeof built));Shut();
 TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":Peer,@"businessId":@20});Spin(.02);theirs=TIOBoardDraftShared().draft;CHECK(!memcmp(&theirs,&mine,sizeof mine)&&TIOBoardAbilityNow()==TIOBoardAbilityNotKnown);Shut();
 Status(New);CHECK(TIOBoardAbilityNow()==TIOBoardAbilityReady);
 /* both pairs are lost, one after the other: the first one's status from before says nothing either when it comes back */
 T+=1;TIOProtocolObserveLink(LinkEvent(NO));T+=1;TIOProtocolObserveLink(@{@"eventType":@"bleStateChanged",@"device":@{@"id":@"glasses-2",@"isConnected":@NO}});CHECK(Lost[@"glasses-2"].doubleValue==T);
 T+=1;TIOProtocolObserveLink(LinkEvent(YES));CHECK(TDGlassesCapsAfter(0)==New&&TIOBoardAbilityNow()==TIOBoardAbilityNotKnown);Shut();
 Status(New);CHECK(TIOBoardAbilityNow()==TIOBoardAbilityReady);
}
static void Background(void){
 NSNotificationCenter *c=NSNotificationCenter.defaultCenter;TIOBoardLayout l=TIOBoardDraftShared().draft;l.soon=30;[Drafts setDraft:&l];
 CHECK([Link read]);State=UIApplicationStateBackground;[c postNotificationName:@"UIApplicationDidEnterBackgroundNotification" object:nil];
 CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomeAppLeft&&!Clock);
 TIOBoardDraft *stored=[[TIOBoardDraft alloc]initWithFolder:[NSURL fileURLWithPath:[Home stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/BoardLayouts-v1"]] defaults:[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.board"]];
 CHECK(stored.draft.soon==30);   /* written before the app is put to sleep, not half a second later */
 NSUInteger notes=Notes,calls=Calls.count;State=UIApplicationStateActive;[c postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];CHECK(Notes>notes&&Calls.count==calls&&TIOBoardAbilityNow()==TIOBoardAbilityReady);
}
NSString *const UIApplicationWillEnterForegroundNotification=@"UIApplicationWillEnterForegroundNotification",*const UIApplicationDidBecomeActiveNotification=@"UIApplicationDidBecomeActiveNotification";
/* Glasses that were there before the first page: nothing is made for a stray answer, RayNeo's own question about its widgets counts, a
 * loss before the first page does too, and the first page opens on the draft of these glasses. */
static void Late(void){
 TIOBoardLayout l;tio_board_default(&l);l.soon=l.soon==5?15:5;TIOBoardLayout other=l;other.soon=30;
 TIOBoardDraft *before=[[TIOBoardDraft alloc]initWithFolder:[NSURL fileURLWithPath:[Home stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/BoardLayouts-v1"]] defaults:[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.board"]];
 [before usePair:Peer];[before setDraft:&l];CHECK([before flush]);[before usePair:@"glasses-2"];[before setDraft:&other];CHECK([before flush]);
 StockConnects();Spin(.02);Status(New);CHECK(!Link&&TIOBoardConsume(Message(Packet(YES)))&&!Link&&TIOBoardIdleForOTA());
 NSMutableData *list=[TIOA2UIPacket(19,7,@{@"cmd":@"dashboard_config",@"payload":@{@"data":@"{\"widgets\":[1]}"}}) mutableCopy];TIOBoardObserveEvent(Message(list));CHECK(TIOBoardWidgetsNow()==TIOBoardWidgetsAbsent&&!Link);
 T+=10;TIOProtocolObserveLink(LinkEvent(NO));T+=10;TIOProtocolObserveLink(LinkEvent(YES));CHECK(!Link&&TDGlassesCapsAfter(0)==New&&TIOBoardAbilityNow()==TIOBoardAbilityNotKnown);
 TIOBoardLayout d=TIOBoardDraftShared().draft;CHECK(!memcmp(&d,&l,sizeof l)&&!Calls.count);
}
int main(int argc,char **argv){(void)argv;@autoreleasepool{
 Features=YES;Stage=@0;Calls=[NSMutableArray new];Payloads=[NSMutableArray new];
 Home=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"tio-board-ability-%d",getpid()]];OwnSettings();
 method_setImplementation(class_getInstanceMethod(object_getClass(NSProcessInfo.processInfo),@selector(systemUptime)),(IMP)FakeUptime);
 [NSNotificationCenter.defaultCenter addObserverForName:TIOBoardDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;CHECK(NSThread.isMainThread);Notes++;}];
 if(argc>1)Late();else{Rule();Asking_();Ready();Bytes();Losses();Background();}
 [[NSUserDefaults new] removePersistentDomainForName:Settings];[NSFileManager.defaultManager removeItemAtPath:Home error:nil];
 printf("board-ability: %u checks, %lu calls\n",Checks,(unsigned long)Calls.count);
}return 0;}
