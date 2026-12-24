// TFDecodeReply and TFFocusBridge (FocusBridge.m): the focus timer's answers from the glasses, and the one command the
// phone has out. The answers are the firmware's own bytes: test.py copies emit() from focus_service.c and the business
// number from stock_layout.h into focus_emit.inc, and focus.c, which the firmware and the phone share, is the timer. The
// glasses here are that timer behind a fake plugin. Time is virtual: the bridge reads NSProcessInfo.systemUptime, which
// this binary replaces; Advance() moves it and pumps at once.
#import "FocusBridge.h"
#import "ProtocolContext.h"
#import "TIOLanguage.h"
#import <objc/runtime.h>
#include "focus.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
static unsigned Checks;
#define CHECK(...) do { Checks++; if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#__VA_ARGS__);abort();} } while(0)

// ---- The glasses' sender -------------------------------------------------------------------------------------------------
typedef struct {TFocus state;} TFControl;   // the only field emit() reads
static NSData *Wire;static unsigned WireBusiness;
static int tdp_rnlink_send(unsigned business,const uint8_t *p,unsigned n,void *context){(void)context;WireBusiness=business;Wire=[NSData dataWithBytes:p length:n];return 0;}
#include "focus_emit.inc"
static NSDictionary *Message(NSData *payload,id business,NSString *device){return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":device,@"businessId":business,@"payload":payload}};}
static NSDictionary *Event(NSData *payload){return Message(payload,@15,@"peer");}
static TFControl G;
static NSDictionary *Emit(unsigned result,const TFCommand *command){emit(&G,result,command);return Message(Wire,@(WireBusiness),@"peer");}

// ---- The reader ----------------------------------------------------------------------------------------------------------
static TFocus Sample(unsigned status,bool pending,bool peek){return (TFocus){.sid=0x81020304,.revision=0x12345678,.remaining_ms=1234567,.duration_s=2700,
 .phase=1,.completed=77,.completion_id=0xfedcba98,.notified_id=0xabcdef01,.status=(uint8_t)status,.pending=pending,.peek=peek};}
static const TFCommand Asked={.op=TF_PEEK,.sid=0x90a0b0c0,.seq=0xc0ffee01};
static const NSUInteger Head=7;   // 8,1,16,6,26 and the two length bytes
static NSData *Good(void){G.state=Sample(TF_PAUSED,true,false);(void)Emit(TF_STALE,&Asked);return Wire;}
static NSData *With(NSData *d,NSUInteger at,uint8_t value){NSMutableData *m=[d mutableCopy];((uint8_t *)m.mutableBytes)[at]=value;return m;}
static NSString *JSONText(void){NSData *d=Good();return [[NSString alloc]initWithData:[d subdataWithRange:NSMakeRange(Head,d.length-Head)] encoding:NSUTF8StringEncoding];}
static NSUInteger HexAt(NSData *d){NSRange r=[d rangeOfData:[@"\"data\":\"" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0,d.length)];CHECK(r.location!=NSNotFound);return NSMaxRange(r);}
static NSData *Framed(NSString *json){   // any JSON under a header whose length is right
 NSData *body=[json dataUsingEncoding:NSUTF8StringEncoding];const uint8_t head[]={8,1,16,6,26,(uint8_t)((body.length&127)|128),(uint8_t)(body.length>>7)};
 NSMutableData *d=[NSMutableData dataWithBytes:head length:sizeof head];[d appendData:body];return d;}
static NSData *Record(unsigned at,uint32_t value,unsigned bytes){   // the good record with some bytes changed and its CRC right again
 uint8_t raw[64];TFocus s=Sample(TF_PAUSED,true,false);CHECK(tf_reply(raw,sizeof raw,&s,TF_STALE,&Asked)==64);
 for(unsigned i=0;i<bytes;i++)raw[at+i]=(uint8_t)(value>>(8*i));tf_put(raw+60,tf_crc(raw,60));
 NSMutableData *d=[Good() mutableCopy];uint8_t *hex=(uint8_t *)d.mutableBytes+HexAt(d);static const char digits[]="0123456789abcdef";
 for(unsigned i=0;i<64;i++){hex[2*i]=(uint8_t)digits[raw[i]>>4];hex[2*i+1]=(uint8_t)digits[raw[i]&15];}return d;}
static void Reader(void){
 // Every result, status and flag, and all 14 values; the numbers differ, so a moved offset shows.
 for(unsigned result=TF_OK;result<=TF_NO_SESSION;result++)for(unsigned status=TF_IDLE;status<=TF_STOPPED;status++)for(unsigned flags=0;flags<4;flags++){
  G.state=Sample(status,flags&1,flags&2);
  NSDictionary *want=@{@"result":@(result),@"status":@(status),@"pending":@((flags&1)!=0),@"peek":@((flags&2)!=0),@"sid":@0x81020304u,@"seq":@0xc0ffee01u,
   @"revision":@0x12345678u,@"remainingMS":@1234567u,@"duration":@2700u,@"phase":@1u,@"completed":@77u,@"completion":@0xfedcba98u,@"requestSID":@0x90a0b0c0u,@"notified":@0xabcdef01u};
  CHECK([TFDecodeReply(Emit(result,&Asked)) isEqual:want]);
 }
 // A message the timer sends by itself answers no command.
 G.state=Sample(TF_RUNNING,false,true);NSDictionary *own=TFDecodeReply(Emit(TF_OK,NULL));CHECK([own[@"seq"] isEqual:@0]&&[own[@"requestSID"] isEqual:@0]&&[own[@"sid"] isEqual:@0x81020304u]);
 // The helpers below make the same bytes as the glasses, and the largest allowed values pass.
 NSData *good=Good();CHECK(TFDecodeReply(Event(good))&&[Framed(JSONText()) isEqual:good]&&[Record(0,'T',1) isEqual:good]);
 CHECK([TFDecodeReply(Event(Record(20,7200000,4)))[@"remainingMS"] isEqual:@7200000]&&[TFDecodeReply(Event(Record(24,7200,4)))[@"duration"] isEqual:@7200]&&[TFDecodeReply(Event(Record(28,2,4)))[@"phase"] isEqual:@2]);

 // Not this message.
 CHECK(!TFDecodeReply(nil)&&!TFDecodeReply((NSDictionary *)@[]));
 NSMutableDictionary *other=[Event(good) mutableCopy];other[@"eventType"]=@"messageSent";CHECK(!TFDecodeReply(other));
 other=[Event(good) mutableCopy];other[@"message"]=@"text";CHECK(!TFDecodeReply(other));
 CHECK(!TFDecodeReply(Message(good,@9,@"peer"))&&!TFDecodeReply(Message((NSData *)@"text",@15,@"peer")));
 // The header and the length: each byte changed, one byte less, one more.
 const uint8_t *g=good.bytes;for(NSUInteger i=0;i<Head;i++)CHECK(!TFDecodeReply(Event(With(good,i,g[i]^1))));
 CHECK(!TFDecodeReply(Event(With(good,5,g[5]&127)))&&!TFDecodeReply(Event([good subdataWithRange:NSMakeRange(0,good.length-1)])));
 NSMutableData *longer=[good mutableCopy];[longer appendBytes:" " length:1];CHECK(!TFDecodeReply(Event(longer)));
 CHECK(!TFDecodeReply(Event([good subdataWithRange:NSMakeRange(0,6)])));
 // The JSON: another feature's name, no payload, no text, text one byte too long, no JSON.
 NSString *json=JSONText();CHECK([json containsString:@"turbo_focus_v1"]);
 CHECK(!TFDecodeReply(Event(Framed([json stringByReplacingOccurrencesOfString:@"turbo_focus_v1" withString:@"turbo_music_v1"]))));
 NSString *filler=[@"" stringByPaddingToLength:100 withString:@"x" startingAtIndex:0];
 CHECK(!TFDecodeReply(Event(Framed([NSString stringWithFormat:@"{\"cmd\":\"turbo_focus_v1\",\"payload\":\"%@\"}",filler]))));
 CHECK(!TFDecodeReply(Event(Framed([NSString stringWithFormat:@"{\"cmd\":\"turbo_focus_v1\",\"other\":\"%@\",\"payload\":{\"data\":7}}",filler]))));
 CHECK(!TFDecodeReply(Event(Framed([json stringByReplacingOccurrencesOfString:@"\"}}" withString:@"00\"}}"]))));
 CHECK(!TFDecodeReply(Event(Framed([json stringByAppendingString:@"x"]))));
 // The digits: only 0-9 and a-f. Byte 13 of the record is ee (the command number c0ffee01, little endian).
 NSUInteger hex=HexAt(good),letter=hex+2*13;CHECK(g[letter]=='e');
 CHECK(!TFDecodeReply(Event(With(good,letter,(uint8_t)(g[letter]-32))))&&!TFDecodeReply(Event(With(good,letter,'g'))));
 // The check sum, then with a right check sum each rule of the record.
 CHECK(!TFDecodeReply(Event(With(good,hex+2*60,g[hex+2*60]=='0'?'1':'0'))));
 CHECK(!TFDecodeReply(Event(Record(2,'P',1)))&&!TFDecodeReply(Event(Record(4,2,1))));                                   // TFP1, version 2
 CHECK(!TFDecodeReply(Event(Record(5,TF_NO_SESSION+1,1)))&&!TFDecodeReply(Event(Record(6,TF_STOPPED+1,1)))&&!TFDecodeReply(Event(Record(7,4,1))));
 CHECK(!TFDecodeReply(Event(Record(20,7200001,4)))&&!TFDecodeReply(Event(Record(24,7201,4)))&&!TFDecodeReply(Event(Record(28,3,4))));
 for(unsigned i=48;i<60;i++)CHECK(!TFDecodeReply(Event(Record(i,1,1))));
 // Fields 5 and 6 of the stock message (TodoProtocol.m takes them) are refused here. emit() writes the
 // message itself and adds none. If that changes, this line and the reader change together.
 NSMutableData *fields=[good mutableCopy];[fields appendBytes:(const uint8_t[]){40,5,48,2} length:4];CHECK(!TFDecodeReply(Event(fields)));
}

// ---- The app around the bridge -------------------------------------------------------------------------------------------
static NSString *Root;
NSString *NSHomeDirectory(void){return Root;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
static NSString *Peer=@"peer";
NSString *TIOProtocolDevice(void){return Peer;}
static id Plugin;
id TIOProtocolPlugin(TIOFeature feature){return Plugin;}
static unsigned Stage;
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@(Stage)};}
static NSTimeInterval VNow=1000;
static NSTimeInterval Uptime(id self,SEL _cmd){(void)self;(void)_cmd;return VNow;}
static NSTimeInterval Asleep;   // time the phone slept: the clock on the wall ran on, the uptime did not
static NSDate *Wall(id self,SEL _cmd){(void)self;(void)_cmd;return [NSDate dateWithTimeIntervalSince1970:1700000000+VNow+Asleep];}
@interface FlutterMethodCall:NSObject
@property(nonatomic,copy) NSString *method;@property(nonatomic,copy) NSDictionary *args;
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments;
@end
@implementation FlutterMethodCall
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments{FlutterMethodCall *c=[self new];c.method=method;c.args=arguments;return c;}
@end
static NSData *Sent;static NSString *Native;static unsigned Sends;   // the last file, and how many went out
@interface FakePlugin:NSObject
@end
@implementation FakePlugin
- (void)handleMethodCall:(FlutterMethodCall *)call result:(void(^)(id))result{
 CHECK([call.method isEqual:@"rayneonet_sendFile"]&&[call.args[@"deviceId"] isEqual:Peer]&&[[call.args[@"filePath"] lastPathComponent] isEqual:@"turbo-focus.tfp"]);
 Sent=[NSData dataWithContentsOfFile:call.args[@"filePath"]];CHECK(Sent.length==TF_BYTES);Native=[NSString stringWithFormat:@"native-%u",++Sends];result(@{@"success":@YES,@"taskId":Native});
}
@end
static void Drain(void){for(int i=0;i<8;i++)CFRunLoopRunInMode(kCFRunLoopDefaultMode,0,true);}   // the transport answers through dispatch_async
static void Advance(TFFocusBridge *b,double seconds){VNow+=seconds;[b pump];}
static NSDictionary *FileEvent(NSString *type){return @{@"eventType":type,@"device":@{@"id":@"peer"},@"taskId":Native,@"fileName":@"turbo-focus.tfp",@"role":@"sender"};}
static TFCommand Command(void){TFCommand c;CHECK(Sent&&tf_decode(Sent.bytes,Sent.length,&c));return c;}
static NSDictionary *Answer(void){TFCommand c=Command();return Emit(tf_apply(&G.state,&c,(uint32_t)(VNow*1000)),&c);}   // as tf_message_dispatch()
static void Settle(TFFocusBridge *b){Drain();CHECK([b consume:FileEvent(@"fileShareSuccess")]);CHECK([b consume:Answer()]);}
static unsigned Number(TFFocusBridge *b,NSString *key){CHECK(b.snapshot[key]);return [b.snapshot[key] unsignedIntValue];}
static void Forget(void){for(NSString *key in @[@"TurboFocusCommandSequence",@"TurboFocusLastSID"])[NSUserDefaults.standardUserDefaults removeObjectForKey:key];}
static TFFocusBridge *Fresh(void){memset(&G,0,sizeof G);tf_init(&G.state,(uint32_t)(VNow*1000));return [TFFocusBridge new];}

static void Bridge(void){
 // A question: its file result comes before the native task id, then the answer.
 TFFocusBridge *b=Fresh();CHECK(!b.ready&&!b.busy&&!b.snapshot);unsigned sends=Sends;[b query];CHECK(b.busy&&Sends==sends+1&&Command().op==TF_QUERY&&Command().sid==0);
 CHECK(![b consume:FileEvent(@"fileShareSuccess")]);Drain();CHECK(b.busy&&!b.ready);
 CHECK([b consume:Answer()]&&!b.busy&&b.ready&&Number(b,@"status")==TF_IDLE&&b.remaining==1500);
 // 20 s after the answer the page no longer counts as read.
 Advance(b,19.9);CHECK(b.ready);Advance(b,.2);CHECK(!b.ready&&!b.busy&&b.snapshot);

 // START: the answer from other glasses and the timer's own message change nothing about the wait.
 [b query];Settle(b);sends=Sends;[b perform:TF_START seconds:600 phase:0];Drain();CHECK(b.busy&&Sends==sends+1&&Command().op==TF_START&&Command().seconds==600);
 CHECK([b consume:FileEvent(@"fileShareSuccess")]);NSDictionary *idle=b.snapshot,*answer=Answer();CHECK(G.state.status==TF_RUNNING);
 CHECK([b consume:Message(answer[@"message"][@"payload"],@15,@"other")]&&b.snapshot==idle&&b.busy);
 CHECK([b consume:Emit(TF_OK,NULL)]&&b.busy&&Number(b,@"status")==TF_RUNNING&&Number(b,@"seq")==0);   // newer state, still no answer
 CHECK([b consume:answer]&&!b.busy&&Number(b,@"sid")==Command().sid&&b.remaining==600);
 Advance(b,5);CHECK(fabs(b.remaining-595)<.001);   // it runs on between messages

 // The timer's own message: a newer state is taken, an older one is not.
 uint32_t now=(uint32_t)(VNow*1000);NSDictionary *old=Emit(TF_OK,NULL);CHECK(tf_local(&G.state,TF_PAUSE,now,0,0));
 CHECK([b consume:Emit(TF_OK,NULL)]&&!b.busy&&Number(b,@"status")==TF_PAUSED);unsigned revision=Number(b,@"revision");
 CHECK([b consume:old]&&Number(b,@"status")==TF_PAUSED&&Number(b,@"revision")==revision);
 // After a restart of the glasses their count starts again: the answer to a question is taken although it is older.
 tf_init(&G.state,now);[b query];Settle(b);CHECK(!b.busy&&Number(b,@"revision")==0&&Number(b,@"status")==TF_IDLE);

 // A refusal: the lens started a timer meanwhile. The note names the number, and the page shows the running timer.
 CHECK(tf_local(&G.state,TF_START,now,900,0));[b perform:TF_START seconds:600 phase:0];Settle(b);
 CHECK(!b.busy&&Number(b,@"result")==TF_BUSY&&Number(b,@"status")==TF_RUNNING&&Number(b,@"duration")==900&&G.state.duration_s==900);
 CHECK([b.note isEqual:[NSString stringWithFormat:TIOText(@"眼镜拒绝（%u），没有执行本次操作"),TF_BUSY]]);

 // No answer, as from stock glasses: after 12 s the wait ends with no state, also when the file arrived.
 b=Fresh();[b query];Drain();CHECK([b consume:FileEvent(@"fileShareSuccess")]);Advance(b,11.9);CHECK(b.busy);Advance(b,.2);
 CHECK(!b.busy&&!b.ready&&!b.snapshot&&[b.note isEqual:TIOText(@"等待眼镜回执超时；请确认已刷入 TFP1，勿重复开始")]);
 [b query];Settle(b);CHECK(b.ready&&!b.busy);                                    // the next question works
 [b query];Drain();CHECK([b consume:FileEvent(@"fileShareFailed")]&&!b.busy&&!b.snapshot);   // the file itself failed

 // The app moves to other glasses while a START is out: the old pair's answer counts no more, and the wait ends without a state.
 b=Fresh();[b query];Settle(b);[b perform:TF_START seconds:600 phase:0];Drain();CHECK([b consume:FileEvent(@"fileShareSuccess")]);idle=b.snapshot;answer=Answer();
 Peer=@"other";CHECK(!b.ready&&[b consume:answer]&&b.busy&&b.snapshot==idle);
 [b pump];CHECK(!b.busy&&!b.ready&&!b.snapshot&&[b.note isEqual:TIOText(@"连接变化；重连后刷新，以眼镜状态为准")]);Peer=@"peer";
 // Back on the first pair, whose timer runs: a STOP without a state asks first, then goes out by itself.
 sends=Sends;[b perform:TF_STOP seconds:0 phase:0];CHECK(b.busy&&Sends==sends+1&&Command().op==TF_QUERY);Settle(b);
 CHECK(b.busy&&Sends==sends+2&&Command().op==TF_STOP&&Command().sid==G.state.sid);Settle(b);CHECK(!b.busy&&Number(b,@"status")==TF_STOPPED);

 // Once an update is under way nothing goes out.
 b=Fresh();Stage=1;sends=Sends;[b query];[b perform:TF_STOP seconds:0 phase:0];Drain();CHECK(Sends==sends&&!b.busy);Stage=0;
}
// A start without a fresh status: one tap asks the glasses, and their answer starts the round or does not.
static TFFocusBridge *Stale(void){TFFocusBridge *b=Fresh();[b query];Settle(b);Advance(b,21);CHECK(!b.ready&&!b.busy&&Number(b,@"status")==TF_IDLE);return b;}
static void Tap(TFFocusBridge *b){[b perform:TF_START seconds:600 phase:0];}
static void Start(void){
 // The status is 21 s old: the question goes out, and with its answer the start, once.
 TFFocusBridge *b=Stale();unsigned sends=Sends;Tap(b);CHECK(b.starting&&b.asking&&Sends==sends+1&&Command().op==TF_QUERY&&[b.note isEqual:TIOText(@"focus.start.asking")]);
 Tap(b);CHECK(b.starting&&Sends==sends+1);Tap(b);CHECK(b.starting&&Sends==sends+1);   // a double tap is one start, and so are three
 Settle(b);CHECK(!b.starting&&!b.asking&&b.busy&&Sends==sends+2&&Command().op==TF_START&&Command().seconds==600&&Command().phase==0);
 Tap(b);CHECK(!b.starting&&Sends==sends+2);Settle(b);CHECK(!b.busy&&Sends==sends+2&&Number(b,@"status")==TF_RUNNING&&b.remaining==600&&!b.startNote);
 unsigned sid=G.state.sid;Advance(b,1);Drain();CHECK(Sends==sends+2&&G.state.sid==sid);
 // Never asked before, and a question of the page's own already out: the start joins it.
 b=Fresh();sends=Sends;Tap(b);Settle(b);Settle(b);CHECK(Sends==sends+2&&G.state.status==TF_RUNNING);
 b=Fresh();sends=Sends;[b query];CHECK(b.asking&&!b.starting);[b perform:TF_START seconds:300 phase:1];CHECK(b.starting&&Sends==sends+1);Settle(b);Settle(b);CHECK(Sends==sends+2&&G.state.status==TF_RUNNING&&G.state.duration_s==300&&G.state.phase==1);

 // A round that runs or is paused on the glasses stays as it is, whatever the phone knew.
 for(unsigned paused=0;paused<2;paused++){
  b=Stale();uint32_t now=(uint32_t)(VNow*1000);CHECK(tf_local(&G.state,TF_START,now,900,0)&&(!paused||tf_local(&G.state,TF_PAUSE,now,0,0)));sid=G.state.sid;sends=Sends;Tap(b);Settle(b);Drain();
  CHECK(!b.busy&&!b.starting&&Sends==sends+1&&G.state.sid==sid&&G.state.duration_s==900&&Number(b,@"status")==(paused?TF_PAUSED:TF_RUNNING)&&[b.note isEqual:TIOText(@"focus.start.running")]&&!b.startNote);
  // That round ends on the glasses: nothing speaks of it any more.
  now=(uint32_t)(VNow*1000);if(paused)CHECK(tf_local(&G.state,TF_STOP,now,0,0));else tf_tick(&G.state,now+900000);
  CHECK([b consume:Emit(TF_OK,NULL)]&&Number(b,@"status")==(paused?TF_STOPPED:TF_DONE)&&!b.startNote&&![b.note isEqual:TIOText(@"focus.start.running")]);
 }
 // The round began on the glasses between their answer and the start: they refuse it.
 b=Stale();Tap(b);Settle(b);CHECK(Command().op==TF_START&&tf_local(&G.state,TF_START,(uint32_t)(VNow*1000),900,0));sid=G.state.sid;Settle(b);CHECK(!b.busy&&G.state.sid==sid&&G.state.duration_s==900&&!b.startNote&&[b.note isEqual:[NSString stringWithFormat:TIOText(@"眼镜拒绝（%u），没有执行本次操作"),TF_BUSY]]);
 // A refusal with no round there is said, until the glasses' timer changes.
 b=Fresh();[b query];Settle(b);uint32_t now=(uint32_t)(VNow*1000);CHECK(tf_local(&G.state,TF_START,now,900,0)&&tf_local(&G.state,TF_STOP,now,0,0));Tap(b);Settle(b);CHECK(Number(b,@"result")==TF_STALE&&b.startNote);
 CHECK([b consume:Emit(TF_OK,NULL)]&&b.startNote);CHECK(tf_local(&G.state,TF_START,now,900,0)&&[b consume:Emit(TF_OK,NULL)]&&!b.startNote);

 // Anything else tapped or changed drops the start: the answer only refreshes.
 b=Stale();sends=Sends;Tap(b);[b cancelStart];CHECK(!b.starting&&b.busy);Settle(b);Drain();CHECK(!b.busy&&Sends==sends+1&&G.state.status==TF_IDLE&&!b.startNote);
 b=Stale();sends=Sends;Tap(b);[b perform:TF_START seconds:300 phase:1];CHECK(!b.starting);Settle(b);Drain();CHECK(Sends==sends+1&&G.state.status==TF_IDLE);
 b=Stale();sends=Sends;Tap(b);[b perform:TF_STOP seconds:0 phase:0];Settle(b);Drain();CHECK(Sends==sends+1&&G.state.status==TF_IDLE);
 b=Stale();sends=Sends;Tap(b);[b perform:TF_PEEK seconds:0 phase:0];Settle(b);Drain();CHECK(Sends==sends+1&&G.state.status==TF_IDLE);

 // No answer: it says so after 12 s, and an answer that comes later starts nothing.
 b=Stale();sends=Sends;Tap(b);Drain();CHECK([b consume:FileEvent(@"fileShareSuccess")]);Advance(b,11.9);CHECK(b.starting&&!b.startNote);Advance(b,.2);
 CHECK(!b.starting&&!b.busy&&[b.startNote isEqual:TIOText(@"focus.start.noAnswer")]&&[b.note isEqual:b.startNote]);
 CHECK([b consume:Answer()]);Drain();CHECK(!b.busy&&Sends==sends+1&&G.state.status==TF_IDLE);
 Tap(b);CHECK(!b.startNote&&(b.starting||b.busy));   // the next tap clears it
 // The phone slept in between, so the uptime hardly moved: still no late start.
 b=Stale();sends=Sends;Tap(b);Drain();CHECK([b consume:FileEvent(@"fileShareSuccess")]);Asleep+=600;CHECK([b consume:Answer()]);Drain();
 CHECK(!b.busy&&!b.starting&&Sends==sends+1&&G.state.status==TF_IDLE&&[b.startNote isEqual:TIOText(@"focus.start.noAnswer")]);
 // The file failed, the glasses changed, no glasses, an update under way.
 b=Stale();sends=Sends;Tap(b);Drain();CHECK([b consume:FileEvent(@"fileShareFailed")]&&!b.starting&&Sends==sends+1&&[b.startNote isEqual:TIOText(@"focus.start.noAnswer")]);
 b=Stale();sends=Sends;Tap(b);Drain();Peer=@"other";[b pump];CHECK(!b.starting&&!b.busy&&Sends==sends+1&&b.startNote);Peer=@"peer";
 b=Fresh();sends=Sends;Peer=nil;Tap(b);CHECK(!b.starting&&!b.busy&&Sends==sends&&[b.startNote isEqual:TIOText(@"眼镜未连接；已开始的眼镜计时不受影响")]);Peer=@"peer";
 b=Stale();sends=Sends;Stage=1;Tap(b);CHECK(!b.starting&&Sends==sends&&b.startNote);Stage=0;
 // The start itself went out and is not confirmed: that is another message, and the next tap asks again before it starts anything.
 b=Stale();Tap(b);Settle(b);CHECK(Command().op==TF_START);(void)Answer();Advance(b,12.1);CHECK(!b.busy&&!b.snapshot&&[b.startNote isEqual:TIOText(@"focus.start.unconfirmed")]);
 sid=G.state.sid;sends=Sends;Tap(b);Settle(b);Drain();CHECK(Sends==sends+1&&G.state.sid==sid&&!b.startNote&&[b.note isEqual:TIOText(@"focus.start.running")]);
 // Not confirmed, and the glasses' answer comes late: it runs, so the note goes, and doesn't come back when the round ends or the next question fails.
 for(unsigned lost=0;lost<2;lost++){
  b=Stale();Tap(b);Settle(b);NSDictionary *late=Answer();Advance(b,12.1);CHECK([b.startNote isEqual:TIOText(@"focus.start.unconfirmed")]);
  CHECK([b consume:late]&&Number(b,@"status")==TF_RUNNING&&!b.startNote);
  if(lost){[b query];Advance(b,12.1);CHECK(!b.snapshot&&!b.startNote);}
  tf_tick(&G.state,(uint32_t)(VNow*1000)+600000);CHECK([b consume:Emit(TF_OK,NULL)]&&Number(b,@"status")==TF_DONE&&!b.startNote);
 }
 // No answer in time, then a late one without a round: the reason stays until the glasses' timer changes, also when the round's own message is lost.
 b=Stale();Tap(b);Settle(b);(void)Answer();Advance(b,12.1);tf_tick(&G.state,(uint32_t)(VNow*1000)+600000);CHECK([b consume:Emit(TF_OK,NULL)]&&Number(b,@"status")==TF_DONE&&!b.startNote);
 b=Stale();Tap(b);Drain();Advance(b,12.1);CHECK([b consume:Emit(TF_OK,NULL)]&&[b.startNote isEqual:TIOText(@"focus.start.noAnswer")]);
 now=(uint32_t)(VNow*1000);CHECK(tf_local(&G.state,TF_START,now,900,0)&&tf_local(&G.state,TF_STOP,now,0,0)&&[b consume:Emit(TF_OK,NULL)]&&!b.startNote&&![b.note isEqual:TIOText(@"focus.start.noAnswer")]);
 // An idle page asks for nothing by itself.
 b=Stale();sends=Sends;for(int i=0;i<100;i++)Advance(b,1);Drain();CHECK(Sends==sends);
}
static void IdleForOTA(void){
 TFFocusBridge *b=TFFocusBridge.shared;memset(&G,0,sizeof G);tf_init(&G.state,(uint32_t)(VNow*1000));
 CHECK(TFFocusIdleForOTA());[b query];CHECK(!TFFocusIdleForOTA());Drain();CHECK(TFFocusConsume(FileEvent(@"fileShareSuccess")));CHECK(!TFFocusIdleForOTA());
 CHECK(TFFocusConsume(Answer())&&TFFocusIdleForOTA());
 [b perform:TF_START seconds:600 phase:0];CHECK(!TFFocusIdleForOTA());Settle(b);CHECK(!b.busy&&Number(b,@"status")==TF_RUNNING&&!TFFocusIdleForOTA());
 [b perform:TF_PAUSE seconds:0 phase:0];Settle(b);CHECK(!b.busy&&Number(b,@"status")==TF_PAUSED&&!TFFocusIdleForOTA());
 [b perform:TF_STOP seconds:0 phase:0];Settle(b);CHECK(!b.busy&&Number(b,@"status")==TF_STOPPED&&TFFocusIdleForOTA());
}
int main(void){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"focus-reply-%d",getpid()]];
 CHECK([NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil]);Forget();
 Method uptime=class_getInstanceMethod(object_getClass(NSProcessInfo.processInfo),@selector(systemUptime));CHECK(uptime);method_setImplementation(uptime,(IMP)Uptime);
 CHECK(NSProcessInfo.processInfo.systemUptime==VNow);
 Method date=class_getClassMethod(NSDate.class,@selector(date));CHECK(date);method_setImplementation(date,(IMP)Wall);CHECK(NSDate.date.timeIntervalSince1970==1700000000+VNow);Plugin=[FakePlugin new];
 Reader();Bridge();Start();IdleForOTA();
 Forget();[NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 printf("focus-reply: PASS (%u checks)\n",Checks);
}return 0;}
