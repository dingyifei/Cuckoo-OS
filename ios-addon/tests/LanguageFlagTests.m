#import <Foundation/Foundation.h>
#import "LanguageFlag.h"
#import "TIOLanguage.h"
#import "AppPresence.h"
#include "lang_flag.h"
#include <assert.h>
#include <string.h>
#include <unistd.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)
static NSString *Hex(const uint8_t *p,size_t n){NSMutableString *s=[NSMutableString new];for(size_t i=0;i<n;i++)[s appendFormat:@"%02x",p[i]];return s;}
static void CRC(uint8_t p[32]){uint32_t c=tlg_crc(p,28);for(int i=0;i<4;i++)p[28+i]=(uint8_t)(c>>(8*i));}
static void Codec(void){
 const char *vectors[]={"544c4731010100000403020100000000000000000000000000000000ada4d3d5","544c47310101010004030201000000000000000000000000000000006dc0fbc2","544c4731010000000d0c0b0a00000000000000000000000000000000b4390ab8"};
 TLGCommand qs[]={{0x01020304,TLG_SET,TLG_EN},{0x01020304,TLG_SET,TLG_ZH},{0x0a0b0c0d,TLG_QUERY,TLG_EN}};
 CHECK(tlg_crc((const uint8_t *)"123456789",9)==0xcbf43926u);
 for(int i=0;i<3;i++){
  uint8_t raw[32],wire[75],back[32];TLGCommand q={0};tlg_encode(raw,&qs[i]);
  CHECK([Hex(raw,32) isEqual:@(vectors[i])]);CHECK(tlg_decode(raw,32,&q));CHECK(q.request==qs[i].request&&q.op==qs[i].op&&q.lang==qs[i].lang);
  memset(wire,0xcc,sizeof wire);CHECK(tlg_carrier(wire,raw,false)==74);CHECK(wire[74]==0xcc);CHECK([Hex(wire,10) isEqual:@"0801107f1a44544c473a"]);CHECK(tlg_uncarrier(wire,74,back,false));CHECK(!memcmp(raw,back,32));
  CHECK(!tlg_uncarrier(wire,73,back,false));CHECK(!tlg_uncarrier(wire,75,back,false));CHECK(!tlg_uncarrier(wire,74,back,true));
  wire[0]^=1;CHECK(!tlg_uncarrier(wire,74,back,false));wire[0]^=1;
  wire[7]='X';CHECK(!tlg_uncarrier(wire,74,back,false));wire[7]='L';
  wire[10]='A';CHECK(!tlg_uncarrier(wire,74,back,false));wire[10]='g';CHECK(!tlg_uncarrier(wire,74,back,false));
  CHECK(!tlg_decode(raw,31,&q));CHECK(!tlg_decode(raw,33,&q));CHECK(!tlg_decode(NULL,32,&q));CHECK(!tlg_decode(raw,32,NULL));
  uint8_t bad[32];memcpy(bad,raw,32);bad[31]^=1;CHECK(!tlg_decode(bad,32,&q));
  const int indexes[]={0,4,5,6,7,8,12,27};const uint8_t values[]={0,2,2,2,1,0,1,1};
  for(int j=0;j<8;j++){memcpy(bad,raw,32);bad[indexes[j]]=values[j];if(indexes[j]==8)memset(bad+8,0,4);CRC(bad);CHECK(!tlg_decode(bad,32,&q));}
  memcpy(bad,raw,32);bad[5]=TLG_QUERY;bad[6]=TLG_ZH;CRC(bad);CHECK(!tlg_decode(bad,32,&q));
 }
 TLGReply r={0x01020304,TLG_SET,TLG_ZH,TLG_OK,TLG_SOURCE_PHONE},got={0};uint8_t raw[32],wire[74],back[32];tlg_reply_encode(raw,&r);
 CHECK([Hex(raw,32) isEqual:@"544c41310101010004030201010000000000000000000000000000004d8c4d53"]);CHECK(tlg_reply_decode(raw,32,&got));CHECK(got.request==r.request&&got.op==r.op&&got.lang==r.lang&&got.result==r.result&&got.source==r.source);
 CHECK(tlg_carrier(wire,raw,true)==74);CHECK([Hex(wire,10) isEqual:@"0801107f1a44544c413a"]);CHECK(tlg_uncarrier(wire,74,back,true));CHECK(!memcmp(raw,back,32));CHECK(!tlg_uncarrier(wire,74,back,false));
 const int indexes[]={0,4,5,6,7,8,12,13,27};const uint8_t values[]={0,2,2,2,5,0,3,1,1};
 for(int j=0;j<9;j++){uint8_t bad[32];memcpy(bad,raw,32);bad[indexes[j]]=values[j];if(indexes[j]==8)memset(bad+8,0,4);CRC(bad);CHECK(!tlg_reply_decode(bad,32,&got));}
 raw[31]^=1;CHECK(!tlg_reply_decode(raw,32,&got));raw[31]^=1;
 CHECK(!tlg_reply_decode(raw,31,&got));CHECK(!tlg_reply_decode(raw,33,&got));CHECK(!tlg_reply_decode(NULL,32,&got));CHECK(!tlg_reply_decode(raw,32,NULL));
 // A QUERY reply reports the actual current language, including zh.
 r.op=TLG_QUERY;tlg_reply_encode(raw,&r);CHECK(tlg_reply_decode(raw,32,&got));CHECK(got.lang==TLG_ZH);
 CHECK(!tlg_uncarrier(NULL,74,back,false));CHECK(!tlg_uncarrier(wire,74,NULL,true));
}
@interface Fixture:NSObject
@property NSString *peer;
@property BOOL allowed,submit;
@property double now;
@property NSMutableArray<NSData *> *sent;
@property TIOLanguageFlagLink *link;
@end
@implementation Fixture
- (instancetype)init{if((self=[super init])){_peer=@"peer-a";_allowed=YES;_submit=YES;_now=100;_sent=[NSMutableArray new];__weak Fixture *w=self;_link=[[TIOLanguageFlagLink alloc]initWithPeer:^{return w.peer;} allowed:^BOOL{return w.allowed;} clock:^{return w.now;} send:^BOOL(NSData *p){[w.sent addObject:p];return w.submit;}];}return self;}
@end
static TLGCommand Sent(Fixture *f){uint8_t raw[32];TLGCommand q={0};CHECK(tlg_uncarrier(f.sent.lastObject.bytes,f.sent.lastObject.length,raw,false));CHECK(tlg_decode(raw,32,&q));return q;}
static NSDictionary *Event(NSString *peer,TLGCommand q,uint8_t lang,uint8_t result){TLGReply r={q.request,q.op,lang,result,TLG_SOURCE_PERSISTED};uint8_t raw[32],wire[74];tlg_reply_encode(raw,&r);tlg_carrier(wire,raw,true);return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}};}
static void Ack(Fixture *f,uint8_t lang){CHECK([f.link consume:Event(f.peer,Sent(f),lang,TLG_OK)]);}
static BOOL State(Fixture *f,NSString *s){return [f.link.status[@"state"]isEqual:s];}
static void Link(void){
 Fixture *f=[Fixture new];CHECK(State(f,@"idle"));[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==1&&f.link.busy&&State(f,@"sending"));TLGCommand first=Sent(f);CHECK(first.op==TLG_SET&&first.lang==TLG_ZH&&first.request);Ack(f,TLG_ZH);CHECK(State(f,@"acked")&&!f.link.busy);CHECK([f.link.status[@"lang"]isEqual:@1]);CHECK([f.link.status[@"source"]isEqual:@2]);CHECK([f.link.status[@"lastAckAge"]doubleValue]==0);
 CHECK([NSSet setWithArray:f.link.status.allKeys].count==4);CHECK(f.link.status[@"deviceId"]==nil);CHECK([[f.link.status description]rangeOfString:f.peer].location==NSNotFound);
 [f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==1);f.now+=29.999;[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==1);f.now+=.001;[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==2);Ack(f,TLG_ZH);
 // Latest wins, including changing back to the in-flight value.
 f=[Fixture new];[f.link pushLanguage:TLG_EN];[f.link pushLanguage:TLG_ZH];[f.link pushLanguage:TLG_EN];CHECK(f.sent.count==1);Ack(f,TLG_EN);CHECK(f.sent.count==1);
 f=[Fixture new];[f.link pushLanguage:TLG_EN];TLGCommand old=Sent(f);[f.link pushLanguage:TLG_ZH];[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==1);Ack(f,TLG_EN);CHECK(f.sent.count==2&&f.link.busy);TLGCommand next=Sent(f);CHECK(next.lang==TLG_ZH&&next.request!=old.request);Ack(f,TLG_ZH);CHECK(f.sent.count==2&&State(f,@"acked"));
 // Wrong-device/request/op frames are recognized but cannot complete a send.
 f=[Fixture new];[f.link pushLanguage:TLG_ZH];first=Sent(f);CHECK(TIOLanguageFlagIsReply(Event(f.peer,first,TLG_ZH,TLG_OK)));CHECK([f.link consume:Event(@"other",first,TLG_ZH,TLG_OK)]);CHECK(f.link.busy);TLGCommand wrong=first;wrong.request++;CHECK([f.link consume:Event(f.peer,wrong,TLG_ZH,TLG_OK)]);CHECK(f.link.busy);wrong=first;wrong.op=TLG_QUERY;CHECK([f.link consume:Event(f.peer,wrong,TLG_ZH,TLG_OK)]);CHECK(f.link.busy);Ack(f,TLG_ZH);
 CHECK(!TIOLanguageFlagIsReply(@{}));CHECK(![f.link consume:@{}]);NSMutableDictionary *event=[Event(f.peer,first,TLG_ZH,TLG_OK) mutableCopy];event[@"eventType"]=@"other";CHECK(!TIOLanguageFlagIsReply(event));NSMutableDictionary *msg=[event[@"message"] mutableCopy];msg[@"businessId"]=@14;event[@"message"]=msg;event[@"eventType"]=@"messageReceived";CHECK(!TIOLanguageFlagIsReply(event));msg[@"businessId"]=@15;msg[@"deviceId"]=@1;CHECK(!TIOLanguageFlagIsReply(event));msg[@"deviceId"]=@"peer-a";msg[@"payload"]=@"text";CHECK(!TIOLanguageFlagIsReply(event));
 // Clock-driven expiry and wall timer use the same deadline. No retries.
 f=[Fixture new];[f.link pushLanguage:TLG_EN];first=Sent(f);[f.link pushLanguage:TLG_ZH];f.now+=3;CHECK(State(f,@"unsupported")&&!f.link.busy);[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==1);CHECK([f.link consume:Event(f.peer,first,TLG_EN,TLG_OK)]);CHECK(State(f,@"unsupported"));f.peer=@"peer-b";[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==2&&f.link.busy);Ack(f,TLG_ZH);
 f=[Fixture new];f.allowed=NO;[f.link pushLanguage:TLG_EN];CHECK(f.sent.count==0);f.allowed=YES;f.peer=nil;[f.link pushLanguage:TLG_EN];CHECK(f.sent.count==0);f.peer=@"peer-a";[f.link pushLanguage:2];CHECK(f.sent.count==0);[f.link pushLanguage:TLG_EN];CHECK(f.sent.count==1);
 // Losing the gate while waiting cancels, and discards queued language.
 [f.link pushLanguage:TLG_ZH];f.allowed=NO;CHECK(!f.link.busy);f.allowed=YES;CHECK(f.sent.count==1);[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==2);[f.link cancel];f.now+=10;CHECK(State(f,@"idle")&&!f.link.busy);CHECK(f.sent.count==2);[f.link pushLanguage:TLG_EN];CHECK(f.sent.count==3);
 f=[Fixture new];[f.link pushLanguage:TLG_EN];first=Sent(f);[f.link pushLanguage:TLG_ZH];[f.link cancel];CHECK([f.link consume:Event(f.peer,first,TLG_EN,TLG_OK)]);CHECK(State(f,@"idle")&&f.sent.count==1);
 f=[Fixture new];[f.link pushLanguage:TLG_EN];first=Sent(f);f.peer=@"peer-b";CHECK([f.link consume:Event(@"peer-a",first,TLG_EN,TLG_OK)]);CHECK(State(f,@"idle"));[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==2);Ack(f,TLG_ZH);
 // Negative completion never drains a queued value.
 for(int result=TLG_BLOCKED;result<=TLG_INVALID;result++){f=[Fixture new];[f.link pushLanguage:TLG_EN];[f.link pushLanguage:TLG_ZH];CHECK([f.link consume:Event(f.peer,Sent(f),TLG_EN,result)]);CHECK(State(f,result==TLG_BLOCKED?@"blocked":@"failed"));CHECK(!f.link.busy&&f.sent.count==1);}
 f=[Fixture new];f.submit=NO;[f.link pushLanguage:TLG_EN];CHECK(State(f,@"failed")&&!f.link.busy);CHECK(f.sent.count==1);f.now+=5;CHECK(State(f,@"failed"));
 f=[Fixture new];[f.link pushLanguage:TLG_ZH];CHECK([f.link consume:Event(f.peer,Sent(f),TLG_EN,TLG_OK)]);CHECK(State(f,@"failed")&&!f.link.busy);
 // A RAM-only success must not claim durable synchronization.
 f=[Fixture new];[f.link pushLanguage:TLG_EN];first=Sent(f);TLGReply legacy={first.request,TLG_SET,TLG_EN,TLG_OK,TLG_SOURCE_PHONE};uint8_t lr[32],lw[74];tlg_reply_encode(lr,&legacy);tlg_carrier(lw,lr,true);CHECK(([f.link consume:@{@"eventType":@"messageReceived",@"message":@{@"deviceId":f.peer,@"businessId":@15,@"payload":[NSData dataWithBytes:lw length:74]}}]));CHECK(State(f,@"failed"));
 for(unsigned result=TLG_STORAGE;result<=TLG_UNAVAILABLE;result++){f=[Fixture new];[f.link pushLanguage:TLG_EN];[f.link consume:Event(f.peer,Sent(f),TLG_EN,result)];CHECK(State(f,result==TLG_STORAGE?@"storage":@"unavailable")&&!f.link.busy);}
 f=[Fixture new];[f.link pushLanguage:TLG_EN];f.now+=3;CHECK(State(f,@"unsupported"));[f.link syncLanguage:TLG_ZH];CHECK(f.sent.count==2&&f.link.busy);Ack(f,TLG_ZH);CHECK(State(f,@"acked")&&[f.link.status[@"source"]isEqual:@2]);
 // An uncertain intervening SET invalidates suppression based on an older ACK.
 f=[Fixture new];[f.link pushLanguage:TLG_EN];Ack(f,TLG_EN);[f.link pushLanguage:TLG_ZH];[f.link cancel];[f.link pushLanguage:TLG_EN];CHECK(f.sent.count==3&&f.link.busy);
 // Reconnecting through nil clears unsupported; unchanged peer does not.
 f=[Fixture new];[f.link pushLanguage:TLG_EN];f.now+=3;CHECK(State(f,@"unsupported"));f.peer=nil;CHECK(State(f,@"idle"));f.peer=@"peer-a";[f.link pushLanguage:TLG_EN];CHECK(f.sent.count==2);
}
// The Glasses page shows the confirmed language and reloads it on `changed` (LanguageFlagRuntime.m posts a notification).
static void Changes(void){
 Fixture *f=[Fixture new];NSMutableArray<NSString *> *seen=[NSMutableArray new];__weak Fixture *w=f;
 f.link.changed=^{[seen addObject:[w.link valueForKey:@"_state"]];};
 // After a choice: the old confirmation, then the push two seconds later, then the new confirmation; each is reported.
 [f.link pushLanguage:TLG_EN];Ack(f,TLG_EN);CHECK([seen isEqual:(@[@"sending",@"acked"])]);
 f.now+=2;[f.link pushLanguage:TLG_ZH];CHECK([seen.lastObject isEqual:@"sending"]&&seen.count==3);Ack(f,TLG_ZH);CHECK([seen.lastObject isEqual:@"acked"]&&seen.count==4&&[f.link.status[@"lang"]isEqual:@1]);
 // Reading the state, a suppressed push and an unchanged state report nothing.
 (void)f.link.status;(void)f.link.busy;[f.link pushLanguage:TLG_ZH];CHECK(seen.count==4&&f.sent.count==2);
 // A real background with nothing in flight keeps the confirmation: the push after the return is suppressed while it is fresh.
 [f.link cancel];CHECK(State(f,@"acked")&&seen.count==4&&[f.link.status[@"lang"]isEqual:@1]);f.now+=10;[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==2&&State(f,@"acked"));
 // A background with a push in flight drops it (idle) and says so; the later push and its confirmation are reported.
 f.now+=31;[f.link pushLanguage:TLG_EN];[f.link cancel];CHECK(State(f,@"idle")&&[seen.lastObject isEqual:@"idle"]&&seen.count==6);
 [f.link pushLanguage:TLG_EN];Ack(f,TLG_EN);CHECK([seen.lastObject isEqual:@"acked"]&&seen.count==8);
 // A change found while reading the state (the 3 s deadline, another device) is reported too.
 [f.link syncLanguage:TLG_ZH];f.now+=3;CHECK(State(f,@"unsupported")&&[seen.lastObject isEqual:@"unsupported"]&&seen.count==10);
 f.peer=@"peer-b";CHECK(State(f,@"idle")&&[seen.lastObject isEqual:@"idle"]&&seen.count==11);
}
// The app's lifecycle as UIKit posts it (UIApplicationState 0 active, 1 inactive, 2 background); the link's gate follows the
// state the way LanguageFlagRuntime.m sets it (TIOAppPresenceAllows).
static void Life(Fixture *f,NSNotificationCenter *c,NSInteger state,NSString *name){f.allowed=TIOAppPresenceAllows(state);[c postNotificationName:name object:nil];}
// An interruption is not a stop (AppPresence.h), wired as LanguageFlagRuntime.m wires it: only a real background drops the push.
static void Presence(void){
 CHECK(TIOAppPresenceAllows(0)&&TIOAppPresenceAllows(1)&&!TIOAppPresenceAllows(2));
 NSNotificationCenter *c=[NSNotificationCenter new];Fixture *f=[Fixture new];__block unsigned left=0,back=0;
 TIOAppPresence *p=[[TIOAppPresence alloc]initWithCenter:c left:^{left++;[f.link cancel];} back:^{back++;}];
 // Control Center, a banner, a call or a permission alert: the push under way completes, and coming back is not a return.
 [f.link pushLanguage:TLG_ZH];CHECK(f.link.busy);
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");CHECK(f.link.busy&&State(f,@"sending")&&!left&&!p.away);
 Ack(f,TLG_ZH);CHECK(State(f,@"acked")&&!f.link.busy);
 f.now+=31;[f.link pushLanguage:TLG_ZH];CHECK(f.sent.count==2);Ack(f,TLG_ZH);   // while inactive a new push still goes out
 Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");CHECK(!left&&!back);
 // A real background: the push is dropped, its late ACK completes nothing, and nothing is sent from the background.
 f.now+=31;[f.link pushLanguage:TLG_EN];TLGCommand inflight=Sent(f);CHECK(f.sent.count==3&&f.link.busy);
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");CHECK(f.link.busy);
 Life(f,c,2,@"UIApplicationDidEnterBackgroundNotification");CHECK(left==1&&p.away&&!f.link.busy&&State(f,@"idle"));
 CHECK([f.link consume:Event(f.peer,inflight,TLG_EN,TLG_OK)]);CHECK(State(f,@"idle"));
 [f.link pushLanguage:TLG_EN];CHECK(f.sent.count==3);
 // Active again after the background: back once; the runtime's didBecomeActive push goes out.
 Life(f,c,1,@"UIApplicationWillEnterForegroundNotification");CHECK(!back&&p.away);
 Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");CHECK(back==1&&!p.away);
 [f.link pushLanguage:TLG_EN];CHECK(f.sent.count==4&&f.link.busy);Ack(f,TLG_EN);CHECK(State(f,@"acked"));
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");CHECK(back==1&&left==1);
 // The observers go with the object.
 __block unsigned gone=0;@autoreleasepool{TIOAppPresence *q=[[TIOAppPresence alloc]initWithCenter:c left:^{gone++;} back:^{gone++;}];(void)q;}
 [c postNotificationName:@"UIApplicationDidEnterBackgroundNotification" object:nil];[c postNotificationName:@"UIApplicationDidBecomeActiveNotification" object:nil];CHECK(!gone&&left==2&&back==2);
}
// The language each pair of glasses says its pages use.
@interface CountedDefaults:NSUserDefaults
@property unsigned writes;
@end
@implementation CountedDefaults
- (void)setObject:(id)value forKey:(NSString *)key{self.writes++;[super setObject:value forKey:key];}
@end
static void Store(void){
 NSString *suite=[NSString stringWithFormat:@"org.turboio.tests.language.%d",getpid()],*a=@"pair-a",*b=@"pair-b";
 CountedDefaults *d=[[CountedDefaults alloc]initWithSuiteName:suite];[d removePersistentDomainForName:suite];
 TIOGlassesLanguageStore *s=[[TIOGlassesLanguageStore alloc]initWithDefaults:d];CHECK(![s languageOf:a]);
 // Source 1 names the language, each pair has its own, and what is kept already is not written again.
 [s answered:a language:@1 source:@1];CHECK([[s languageOf:a]isEqual:TIOLangChinese]&&![s languageOf:b]&&d.writes==1);
 [s answered:a language:@1 source:@1];CHECK(d.writes==1);
 [s answered:b language:@0 source:@1];CHECK([[s languageOf:b]isEqual:TIOLangEnglish]&&[[s languageOf:a]isEqual:TIOLangChinese]&&d.writes==2);
 CHECK([[[[TIOGlassesLanguageStore alloc]initWithDefaults:d]languageOf:a]isEqual:TIOLangChinese]);   // after a restart
 // Firmware that follows this app answers with source 2 or 0, or names none: what was kept goes, for that pair alone.
 NSNumber *none=nil;NSArray *others[]={@[@1,@2],@[@0,@2],@[@1,@0],@[@0,@0],@[@2,@1]};
 for(int i=0;i<5;i++){[s answered:a language:@1 source:@1];CHECK([s languageOf:a]!=nil);[s answered:a language:others[i][0] source:others[i][1]];CHECK(![s languageOf:a]&&[s languageOf:b]);}
 [s answered:a language:@1 source:@1];[s answered:a language:none source:none];CHECK(![s languageOf:a]);
 unsigned writes=d.writes;NSString *nobody=nil;[s answered:a language:none source:none];[s answered:nobody language:@1 source:@1];[s answered:@"" language:@1 source:@1];CHECK(d.writes==writes&&![s languageOf:nobody]&&![s languageOf:@""]);
 // RayNeo's own message changes what the glasses have said, and never makes them one that says it.
 [s rayNeoSent:TIOLangChinese pair:a];CHECK(![s languageOf:a]&&d.writes==writes);
 [s rayNeoSent:TIOLangChinese pair:b];CHECK([[s languageOf:b]isEqual:TIOLangChinese]);[s rayNeoSent:@"fr" pair:b];[s rayNeoSent:nobody pair:b];CHECK([[s languageOf:b]isEqual:TIOLangChinese]);
 // Something else under the name is nothing known.
 [d setObject:@"zh" forKey:@"language.v1"];CHECK(![s languageOf:a]&&![s knowsAny]);[d setObject:@{a:@"fr",b:@1} forKey:@"language.v1"];CHECK(![s knowsAny]);[d setObject:@{a:@"fr",b:@1,@"pair-c":@"zh"} forKey:@"language.v1"];CHECK(![s languageOf:a]&&![s languageOf:b]&&[[s languageOf:@"pair-c"]isEqual:TIOLangChinese]&&[s knowsAny]);
 [s answered:a language:@0 source:@1];CHECK([[s languageOf:a]isEqual:TIOLangEnglish]);
 [d removePersistentDomainForName:suite];
}
@interface FlutterStandardTypedData:NSObject
@property id data;
@end
@implementation FlutterStandardTypedData
@end
static NSData *Envelope(uint8_t type,NSString *text){
 NSData *json=[text dataUsingEncoding:NSUTF8StringEncoding];NSMutableData *d=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,type,0x1a,(uint8_t)(json.length&127)|128,(uint8_t)(json.length>>7)} length:7];
 [d appendData:json];[d appendBytes:(uint8_t[]){0x28,9,0x30,1} length:4];return d;
}
static NSString *Message(NSString *code){return [NSString stringWithFormat:@"{\"cmd\":\"language_change\",\"payload\":{\"data\":\"{\\\"currentLang\\\":\\\"%@\\\"}\",\"id\":\"1\"}}",code];}
static NSString *Read(id payload){NSString *pair=nil,*lang=TIORayNeoLanguageChange(@"rayneonet_sendMessage",@{@"deviceId":@"pair-a",@"businessId":@15,@"payload":payload},&pair);CHECK(lang?[pair isEqual:@"pair-a"]:!pair);return lang;}
static void RayNeosMessage(void){
 CHECK([Read(Envelope(5,Message(@"en-US")))isEqual:TIOLangEnglish]&&[Read(Envelope(5,Message(@"fr-FR")))isEqual:TIOLangEnglish]);
 for(NSString *code in @[@"zh-CN",@"zh-TW",@"zh-HK",@"ZH"])CHECK([Read(Envelope(5,Message(code)))isEqual:TIOLangChinese]);
 FlutterStandardTypedData *typed=[FlutterStandardTypedData new];typed.data=Envelope(5,Message(@"zh-CN"));CHECK([Read(typed)isEqual:TIOLangChinese]);typed.data=@"text";CHECK(!Read(typed)&&!Read(@"text")&&!Read([NSData data]));
 // Another envelope, another command, no JSON, no language, one that isn't a text.
 CHECK(!Read(Envelope(4,Message(@"zh-CN")))&&!Read(Envelope(5,[Message(@"zh-CN") stringByReplacingOccurrencesOfString:@"language_change" withString:@"language_changed"])));
 CHECK(!Read(Envelope(5,[Message(@"zh-CN") substringFromIndex:1]))&&!Read(Envelope(5,Message(@"z")))&&!Read(Envelope(5,Message(@"zh-CN-and-much-more"))));
 for(NSString *text in @[@"[]",@"{\"cmd\":\"language_change\"}",@"{\"cmd\":\"language_change\",\"payload\":\"zh-CN\"}",@"{\"cmd\":\"language_change\",\"payload\":{\"data\":{\"currentLang\":\"zh-CN\"}}}",
  @"{\"cmd\":\"language_change\",\"payload\":{\"data\":\"zh-CN\"}}",@"{\"cmd\":\"language_change\",\"payload\":{\"data\":\"{}\"}}",@"{\"cmd\":\"language_change\",\"payload\":{\"data\":\"{\\\"currentLang\\\":1}\"}}"])CHECK(!Read(Envelope(5,text)));
 // Another method, another business, no pair; and our own message, which goes the same way.
 NSDictionary *good=@{@"deviceId":@"pair-a",@"businessId":@15,@"payload":Envelope(5,Message(@"zh-CN"))};CHECK(TIORayNeoLanguageChange(@"rayneonet_sendMessage",good,NULL)!=nil);
 CHECK(!TIORayNeoLanguageChange(@"rayneonet_sendFile",good,NULL)&&!TIORayNeoLanguageChange((id)@[],good,NULL)&&!TIORayNeoLanguageChange(@"rayneonet_sendMessage",(id)@[],NULL));
 for(NSDictionary *change in @[@{@"businessId":@14},@{@"businessId":@"15"},@{@"deviceId":@""},@{@"deviceId":@1},@{@"payload":NSNull.null}]){NSMutableDictionary *bad=[good mutableCopy];[bad addEntriesFromDictionary:change];CHECK(!TIORayNeoLanguageChange(@"rayneonet_sendMessage",bad,NULL));}
 uint8_t raw[32],wire[74];TLGCommand own={7,TLG_SET,TLG_ZH};tlg_encode(raw,&own);tlg_carrier(wire,raw,false);CHECK(!Read([NSData dataWithBytes:wire length:74]));
}
int main(void){@autoreleasepool{Codec();Link();Changes();Presence();Store();RayNeosMessage();printf("language-flag: PASS (%u checks)\n",Checks);}return 0;}
