// TMG24 music from any app, the phone half: the TMN1 feed (join, generations, lost pages, split characters, state records,
// envelope) and the TMS:/TMR: switch link (request and reply matching, timeout; a query only, never a SET from C38). Track
// sets come from the glasses' own uplink scheduler (firmware media_uplink.c) through the shared codec, as the glasses send them.
#import <Foundation/Foundation.h>
#import "MediaFeed.h"
#import "MediaSwitch.h"
#import "MusicClock.h"
#include "media_codec.h"
#include "media_uplink.h"
#include <assert.h>
#include <string.h>
_Static_assert(TMU_DRIFT_MS>=(int)TM_CLOCK_DRIFT_MS+100,"a correction the glasses pass on is also over the phone's limit");
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- Wire -----------------------------------------------------------------------------------------------------------------
static NSDictionary *Event(NSString *peer,NSData *payload){return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":peer,@"businessId":@15,@"payload":payload}};}
static NSDictionary *Uplink(NSString *peer,const TMNRecord *r){uint8_t raw[32],pb[128];CHECK(tmn_encode(raw,r));size_t n=tmn_uplink(pb,sizeof pb,raw);CHECK(n);return Event(peer,[NSData dataWithBytes:pb length:n]);}
// The same record in the turbo_music_v1 style envelope with other JSON spacing and extra keys (MusicNavigationTests' Message).
static NSDictionary *Json(NSString *peer,NSString *cmd,NSString *hex){
 NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":cmd,@"payload":@{@"value":@0,@"mode":@0,@"data":hex}} options:0 error:nil];
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26} length:5];NSUInteger n=json.length;do{uint8_t v=n&127;n>>=7;if(n)v|=128;[pb appendBytes:&v length:1];}while(n);[pb appendData:json];
 return Event(peer,pb);
}
static NSString *Hex(const uint8_t *p,size_t n){NSMutableString *s=[NSMutableString new];for(size_t i=0;i<n;i++)[s appendFormat:@"%02x",p[i]];return s;}

// ---- The glasses' records for a snapshot (firmware tmu_next after a query: the whole set, then a state record) ------------
static TMPSnapshot Snap(uint32_t gen,const char *title,const char *artist,const char *album,uint32_t duration){
 TMPSnapshot s;memset(&s,0,sizeof s);s.track_generation=gen;s.duration_ms=duration;
 s.title_len=(uint8_t)strlen(title);memcpy(s.title,title,s.title_len);s.artist_len=(uint8_t)strlen(artist);memcpy(s.artist,artist,s.artist_len);
 s.album_len=(uint8_t)strlen(album);memcpy(s.album,album,s.album_len);return s;
}
static NSArray<NSValue *> *Records(const TMPSnapshot *s){
 TMUState u;memset(&u,0,sizeof u);tmu_query(&u);NSMutableArray *out=[NSMutableArray new];TMNRecord r;
 for(int i=0;i<64&&tmu_next(&u,s,1000,false,&r);i++){if(r.kind==TMN_STATE)break;[out addObject:[NSValue valueWithBytes:&r objCType:@encode(TMNRecord)]];}
 return out;
}
static TMNRecord At(NSArray<NSValue *> *list,NSUInteger i){TMNRecord r;[list[i] getValue:&r];return r;}

@interface FeedFixture:NSObject
@property double now;@property NSUInteger queries,changes;@property TIOMediaFeed *feed;
@end
@implementation FeedFixture
- (instancetype)init{if((self=[super init])){_now=100;__weak FeedFixture *w=self;_feed=[[TIOMediaFeed alloc]initWithClock:^{return w.now;} query:^{w.queries++;}];_feed.changed=^{w.changes++;};}return self;}
- (BOOL)take:(TMNRecord)r{return [_feed consume:Uplink(@"peer",&r) peer:@"peer"];}
@end

static void Join(void){
 // A complete set: TRACK, 2 title pages, 1 artist page, 1 album page. Nothing shows before the last record.
 TMPSnapshot a=Snap(7,"A title that is longer than 16","Artist","Album",215379);NSArray *ra=Records(&a);
 CHECK(ra.count==5&&At(ra,0).kind==TMN_TRACK&&At(ra,0).text_pages[0]==2&&At(ra,0).text_pages[1]==1&&At(ra,0).text_pages[2]==1);
 FeedFixture *f=[FeedFixture new];
 for(NSUInteger i=0;i+1<ra.count;i++){CHECK([f take:At(ra,i)]);CHECK(!f.feed.track&&f.changes==0);}
 CHECK([f take:At(ra,ra.count-1)]);CHECK(f.changes==1&&f.feed.pendingSets==0);
 CHECK([f.feed.track[@"title"]isEqual:@"A title that is longer than 16"]&&[f.feed.track[@"artist"]isEqual:@"Artist"]&&[f.feed.track[@"album"]isEqual:@"Album"]);
 CHECK([f.feed.track[@"duration_ms"]isEqual:@215379]&&[f.feed.track[@"generation"]isEqual:@7]);
 // The track waits for its own state record, one of another generation is not it, and the wait ends after 0.4 s without one.
 TMNRecord st;memset(&st,0,sizeof st);st.kind=TMN_STATE;st.pages=1;st.play=TMN_PLAY_PLAYING;st.rate100=100;st.elapsed_ms=476;
 CHECK(f.feed.stateDue);st.generation=6;[f take:st];CHECK(f.feed.stateDue);f.now+=.39;CHECK(f.feed.stateDue);f.now+=.02;CHECK(!f.feed.stateDue);f.now-=.41;
 CHECK(f.feed.stateDue);st.generation=7;[f take:st];CHECK(!f.feed.stateDue);
 // Order inside a set does not matter; a resend of the current generation changes nothing.
 f=[FeedFixture new];for(NSInteger i=(NSInteger)ra.count-1;i>=0;i--)[f take:At(ra,(NSUInteger)i)];CHECK([f.feed.track[@"title"]isEqual:@"A title that is longer than 16"]&&f.changes==1);
 for(NSValue *v in ra){TMNRecord r;[v getValue:&r];[f take:r];}CHECK(f.changes==1&&f.feed.pendingSets==0);
 // An empty field announces 0 pages and needs none.
 TMPSnapshot e=Snap(8,"Only title","","",0);NSArray *re=Records(&e);CHECK(re.count==2);
 for(NSValue *v in re){TMNRecord r;[v getValue:&r];[f take:r];}CHECK([f.feed.track[@"artist"]isEqual:@""]&&[f.feed.track[@"album"]isEqual:@""]&&[f.feed.track[@"title"]isEqual:@"Only title"]);
 // A page whose page count disagrees with TRACK does not complete the set.
 f=[FeedFixture new];TMNRecord t=At(ra,0),p0=At(ra,1),p1=At(ra,2);p1.pages=3;
 [f take:t];[f take:p0];[f take:p1];[f take:At(ra,3)];[f take:At(ra,4)];CHECK(!f.feed.track);
 p1=At(ra,2);[f take:p1];CHECK(f.feed.track!=nil);
}

static void Generations(void){
 TMPSnapshot a=Snap(2,"Old song title over sixteen","Old","Old album",1000),b=Snap(3,"New","New artist","New album",2000);
 NSArray *ra=Records(&a),*rb=Records(&b);CHECK(ra.count==5&&rb.count==4);
 // Interleaved, the newer set completes first; the older set's last records then change nothing.
 FeedFixture *f=[FeedFixture new];
 for(NSUInteger i=0;i<4;i++){[f take:At(ra,i)];[f take:At(rb,i)];}
 CHECK([f.feed.track[@"generation"]isEqual:@3]&&[f.feed.track[@"title"]isEqual:@"New"]&&f.changes==1);
 CHECK(f.feed.pendingSets==0);[f take:At(ra,4)];CHECK([f.feed.track[@"generation"]isEqual:@3]&&f.changes==1&&f.feed.pendingSets==0);
 // The older set completing first is shown until the newer one completes.
 f=[FeedFixture new];
 for(NSUInteger i=0;i<5;i++){[f take:At(ra,i)];if(i<3)[f take:At(rb,i)];}
 CHECK([f.feed.track[@"generation"]isEqual:@2]&&f.changes==1);
 [f take:At(rb,3)];CHECK(f.feed.pendingSets==1&&f.changes==1);   // its set was dropped when gen 2 completed: gen 3 starts over
 for(NSValue *v in rb){TMNRecord r;[v getValue:&r];[f take:r];}CHECK([f.feed.track[@"generation"]isEqual:@3]&&f.changes==2);
 // The previous complete track stays while a new set is incomplete.
 TMPSnapshot c=Snap(4,"Third","C","C",3000);NSArray *rc=Records(&c);[f take:At(rc,0)];[f take:At(rc,1)];CHECK([f.feed.track[@"generation"]isEqual:@3]&&f.feed.pendingSets==1);
 // Serial order across the u32 wrap.
 f=[FeedFixture new];TMPSnapshot w1=Snap(0xffffffffu,"W1","","",0),w2=Snap(1,"W2","","",0);
 for(NSValue *v in Records(&w1)){TMNRecord r;[v getValue:&r];[f take:r];}for(NSValue *v in Records(&w2)){TMNRecord r;[v getValue:&r];[f take:r];}
 CHECK([f.feed.track[@"title"]isEqual:@"W2"]);for(NSValue *v in Records(&w1)){TMNRecord r;[v getValue:&r];[f take:r];}CHECK([f.feed.track[@"title"]isEqual:@"W2"]);
 // clear() forgets the generation too: after a link drop the glasses may start counting again.
 [f.feed clear];CHECK(!f.feed.track&&!f.feed.state);for(NSValue *v in Records(&w1)){TMNRecord r;[v getValue:&r];[f take:r];}CHECK([f.feed.track[@"title"]isEqual:@"W1"]);
}

static void LostPage(void){
 TMPSnapshot a=Snap(9,"Two pages of title here","Artist","Album",1000);NSArray *ra=Records(&a);
 FeedFixture *f=[FeedFixture new];
 for(NSUInteger i=0;i<ra.count;i++)if(i!=2)[f take:At(ra,i)];   // title page 1 lost
 CHECK(!f.feed.track&&f.feed.pendingSets==1);
 f.now=101.999;[f.feed tick];CHECK(f.queries==0);
 f.now=102;[f.feed tick];CHECK(f.queries==1);
 f.now=103;[f.feed tick];CHECK(f.queries==1);f.now=104;[f.feed tick];CHECK(f.queries==2);
 // Never completes without the page; after three queries the set is dropped.
 f.now+=2;[f.feed tick];CHECK(f.queries==3);f.now+=2;[f.feed tick];CHECK(f.queries==3&&f.feed.pendingSets==0&&!f.feed.track);
 // The resend after a query completes it.
 f=[FeedFixture new];for(NSUInteger i=0;i<ra.count;i++)if(i!=2)[f take:At(ra,i)];f.now+=2;[f.feed tick];CHECK(f.queries==1);
 for(NSValue *v in ra){TMNRecord r;[v getValue:&r];[f take:r];}CHECK([f.feed.track[@"title"]isEqual:@"Two pages of title here"]);
 f.now+=10;[f.feed tick];CHECK(f.queries==1);
 // After a reconnect the glasses send a set once per generation, so a state naming a generation the phone has no set for
 // asks for a resend (at most every 2 s); a state of the shown generation does not.
 TMNRecord st;memset(&st,0,sizeof st);st.kind=TMN_STATE;st.pages=1;st.generation=9;st.play=TMN_PLAY_PLAYING;st.rate100=100;
 f.now=200;[f take:st];CHECK(f.queries==1);
 [f.feed clear];f.queries=0;[f take:st];CHECK(f.queries==1);f.now=201.5;[f take:st];CHECK(f.queries==1);f.now=202;[f take:st];CHECK(f.queries==2);
 for(NSValue *v in ra){TMNRecord r;[v getValue:&r];[f take:r];}f.now=210;[f take:st];CHECK(f.queries==2&&[f.feed.track[@"generation"]isEqual:@9]);
 // A pending set of that generation already covers it.
 FeedFixture *g=[FeedFixture new];[g take:At(ra,0)];[g take:st];CHECK(g.queries==0);
 // A generation behind ours: the glasses restarted without a link drop the phone saw. Ask, and let the lower number in.
 st.generation=2;f.now=220;[f take:st];CHECK(f.queries==3);
 TMPSnapshot b=Snap(2,"After restart","","",0);for(NSValue *v in Records(&b)){TMNRecord r;[v getValue:&r];[f take:r];}CHECK([f.feed.track[@"title"]isEqual:@"After restart"]);
}

static void SplitCharacter(void){
 // 15 ASCII bytes, then U+00E9 (2 bytes) straddles pages 0 and 1, then a 3-byte U+4E2D straddles nothing.
 const char *title="aaaaaaaaaaaaaaa\xc3\xa9" "b\xe4\xb8\xad";
 TMPSnapshot a=Snap(5,title,"\xe5\x91\xa8\xe6\x9d\xb0\xe4\xbc\xa6","",0);NSArray *ra=Records(&a);
 TMNRecord p0=At(ra,1);CHECK(p0.kind==TMN_TITLE&&p0.page==0&&p0.pages==2);
 CHECK([[NSString alloc]initWithBytes:p0.text length:16 encoding:NSUTF8StringEncoding]==nil);   // the page alone is not UTF-8
 FeedFixture *f=[FeedFixture new];for(NSValue *v in ra){TMNRecord r;[v getValue:&r];[f take:r];}
 CHECK([f.feed.track[@"title"]isEqual:@"aaaaaaaaaaaaaaaéb中"]);CHECK([f.feed.track[@"artist"]isEqual:@"周杰伦"]);
 // Text is the bytes before the first NUL of the joined field.
 f=[FeedFixture new];TMNRecord t;memset(&t,0,sizeof t);t.kind=TMN_TRACK;t.pages=1;t.generation=1;t.text_pages[0]=1;[f take:t];
 TMNRecord p;memset(&p,0,sizeof p);p.kind=TMN_TITLE;p.pages=1;p.generation=1;memcpy(p.text,"ab\0cd",5);[f take:p];CHECK([f.feed.track[@"title"]isEqual:@"ab"]);
}

static void State(void){
 FeedFixture *f=[FeedFixture new];CHECK([f.feed positionMsAt:f.now]==-1);
 TMNRecord s;memset(&s,0,sizeof s);s.kind=TMN_STATE;s.pages=1;s.generation=1;s.elapsed_ms=60000;s.rate100=-150;s.play=TMN_PLAY_REWIND;
 CHECK([f take:s]);CHECK(f.changes==1);
 CHECK([f.feed.state[@"rate"]doubleValue]==-1.5&&![f.feed.state[@"playing"]boolValue]&&[f.feed.state[@"play"]isEqual:@2]&&[f.feed.state[@"elapsed_ms"]isEqual:@60000]);
 CHECK(fabs([f.feed positionMsAt:f.now+2]-57000)<1e-6);CHECK([f.feed positionMsAt:f.now+100]==0);   // clamped at 0
 CHECK(fabs([f.feed positionMsAt:f.now-5]-60000)<1e-6);   // an earlier clock never moves it
 // Elapsed is as of arrival, extrapolated past 65 s at rate 1.
 s.rate100=100;s.play=TMN_PLAY_PLAYING;s.elapsed_ms=70000;f.now=500;[f take:s];CHECK([f.feed.state[@"playing"]boolValue]&&[f.feed.state[@"rate"]doubleValue]==1);
 CHECK(fabs([f.feed positionMsAt:565.5]-135500)<1e-6);
 // A known duration caps it.
 TMNRecord t;memset(&t,0,sizeof t);t.kind=TMN_TRACK;t.pages=1;t.generation=1;t.duration_ms=100000;[f take:t];CHECK([f.feed positionMsAt:565.5]==100000);
 // Paused: rate 0 from AMS. Stopped: playing NO and the position holds.
 s.play=TMN_PLAY_PAUSED;s.rate100=0;s.elapsed_ms=42000;[f take:s];CHECK(![f.feed.state[@"playing"]boolValue]&&[f.feed positionMsAt:f.now+30]==42000);
 s.play=TMN_PLAY_PLAYING;s.rate100=100;s.flags=TMN_F_STOPPED;[f take:s];CHECK(![f.feed.state[@"playing"]boolValue]&&[f.feed.state[@"stopped"]boolValue]&&[f.feed positionMsAt:f.now+30]==42000);
 // A state record stands alone: any generation, no track needed, the track stays.
 s.flags=0;s.generation=99;[f take:s];CHECK([f.feed.track[@"generation"]isEqual:@1]&&[f.feed.state[@"generation"]isEqual:@99]);
 // From the glasses' scheduler: the state record after a set carries the extrapolated elapsed and the signed rate.
 TMPSnapshot g=Snap(3,"T","","",0);g.have_state=true;g.play=TMN_PLAY_PLAYING;g.rate100=-200;g.elapsed_ms=10000;g.elapsed_tick=0;
 TMUState u;memset(&u,0,sizeof u);tmu_query(&u);TMNRecord r;BOOL seen=NO;
 for(int i=0;i<16&&tmu_next(&u,&g,1000,false,&r);i++)if(r.kind==TMN_STATE){seen=YES;break;}
 CHECK(seen&&r.rate100==-200&&r.elapsed_ms==8000);f=[FeedFixture new];[f take:r];CHECK([f.feed.state[@"rate"]doubleValue]==-2&&[f.feed.state[@"elapsed_ms"]isEqual:@8000]);
 [f.feed clear];CHECK(!f.feed.state&&f.changes==2);[f.feed clear];CHECK(f.changes==2);
}

static void Envelope(void){
 TMNRecord t;memset(&t,0,sizeof t);t.kind=TMN_TRACK;t.pages=1;t.generation=4;uint8_t raw[32];CHECK(tmn_encode(raw,&t));
 TMNRecord got;BOOL decoded;
 CHECK(TIOMediaFeedMessage(Uplink(@"peer",&t),&got,&decoded)&&decoded&&got.kind==TMN_TRACK&&got.generation==4);
 CHECK(TIOMediaFeedMessage(Json(@"peer",@"turbo_media_v1",Hex(raw,32)),&got,&decoded)&&decoded&&got.generation==4);
 // Ours but bad: claimed (YES), nothing taken.
 NSString *bad=[Hex(raw,31) stringByAppendingString:@"00"];CHECK(TIOMediaFeedMessage(Json(@"peer",@"turbo_media_v1",bad),&got,&decoded)&&!decoded);
 CHECK(TIOMediaFeedMessage(Json(@"peer",@"turbo_media_v1",@"zz"),NULL,&decoded)&&!decoded);
 // Not ours: another cmd, another business, another event, a TMR: carrier.
 CHECK(!TIOMediaFeedMessage(Json(@"peer",@"turbo_music_v1",Hex(raw,32)),NULL,NULL));
 NSMutableDictionary *e=[Uplink(@"peer",&t) mutableCopy];NSMutableDictionary *m=[e[@"message"]mutableCopy];m[@"businessId"]=@14;e[@"message"]=m;CHECK(!TIOMediaFeedMessage(e,NULL,NULL));
 e=[Uplink(@"peer",&t) mutableCopy];e[@"eventType"]=@"other";CHECK(!TIOMediaFeedMessage(e,NULL,NULL));
 TMRReply r={1,TMQ_QUERY,0,TMR_OK,TMR_LIVE_OFF};uint8_t rr[32],wire[74];tmr_encode(rr,&r);tms_carrier(wire,rr,true);
 CHECK(!TIOMediaFeedMessage(Event(@"peer",[NSData dataWithBytes:wire length:74]),NULL,NULL));CHECK(TIOMediaSwitchIsReply(Event(@"peer",[NSData dataWithBytes:wire length:74])));
 // Another device's record is claimed and dropped.
 FeedFixture *f=[FeedFixture new];CHECK([f.feed consume:Uplink(@"other",&t) peer:@"peer"]);CHECK(!f.feed.track);
 CHECK([f.feed consume:Uplink(@"peer",&t) peer:@"peer"]);CHECK(f.feed.track!=nil);
 CHECK(![f.feed consume:Json(@"peer",@"turbo_music_v1",Hex(raw,32)) peer:@"peer"]);
}

// ---- Switch link ----------------------------------------------------------------------------------------------------------
@interface LinkFixture:NSObject
@property NSString *peer;@property BOOL allowed,submit;@property double now;@property NSMutableArray<NSData *> *sent;@property TIOMediaSwitchLink *link;@property NSUInteger changes;
@end
@implementation LinkFixture
- (instancetype)init{if((self=[super init])){_peer=@"peer-a";_allowed=YES;_submit=YES;_now=100;_sent=[NSMutableArray new];__weak LinkFixture *w=self;
 _link=[[TIOMediaSwitchLink alloc]initWithPeer:^{return w.peer;} allowed:^BOOL{return w.allowed;} clock:^{return w.now;} send:^BOOL(NSData *p){[w.sent addObject:p];return w.submit;}];_link.changed=^{w.changes++;};}return self;}
@end
static TMQCommand Sent(LinkFixture *f){uint8_t raw[32];TMQCommand q={0};CHECK(f.sent.lastObject.length==74);CHECK(tms_uncarrier(f.sent.lastObject.bytes,74,raw,false));CHECK(tmq_decode(raw,32,&q));return q;}
static NSDictionary *ReplyEvent(NSString *peer,TMQCommand q,uint8_t on,uint8_t result,uint8_t live){
 TMRReply r={q.request,q.op,on,result,live};uint8_t raw[32],wire[74];tmr_encode(raw,&r);tms_carrier(wire,raw,true);return Event(peer,[NSData dataWithBytes:wire length:74]);
}
static BOOL Is(LinkFixture *f,NSString *s){return [f.link.status[@"state"]isEqual:s];}
// Every request a fixture's link sent is a QUERY with on 0: the link has no SET path (C38, owner decision 4).
static void OnlyQueries(LinkFixture *f){
 for(NSData *d in f.sent){uint8_t raw[32];TMQCommand q={0};CHECK(d.length==74&&tms_uncarrier(d.bytes,74,raw,false)&&tmq_decode(raw,32,&q));CHECK(q.op==TMQ_QUERY&&q.on==0);}
}
static void Link(void){
 LinkFixture *f=[LinkFixture new];CHECK(Is(f,@"idle")&&!f.link.known&&!f.link.on&&f.link.live==TMR_LIVE_OFF&&[f.link.status[@"result"]isEqual:@-1]);
 // A query: TMS: carrier, op query, on 0, a non-zero request.
 CHECK([f.link query]);CHECK(f.sent.count==1&&f.link.busy&&Is(f,@"sending"));TMQCommand q=Sent(f);CHECK(q.op==TMQ_QUERY&&q.on==0&&q.request);
 CHECK(![f.link query]&&f.sent.count==1);   // one at a time
 // Replies that do not match: another device, another request, another op. All are ours (YES); none ends the request.
 CHECK([f.link consume:ReplyEvent(@"other",q,1,TMR_OK,TMR_LIVE_RUNNING)]);CHECK(f.link.busy&&!f.link.known);
 TMQCommand wrong=q;wrong.request++;CHECK([f.link consume:ReplyEvent(f.peer,wrong,1,TMR_OK,TMR_LIVE_RUNNING)]);CHECK(f.link.busy);
 wrong=q;wrong.op=TMQ_SET;CHECK([f.link consume:ReplyEvent(f.peer,wrong,1,TMR_OK,TMR_LIVE_RUNNING)]);CHECK(f.link.busy);
 CHECK(f.link.answers==0);   // none of them answered the request
 CHECK(![f.link consume:@{}]);CHECK(![f.link consume:Uplink(f.peer,&(TMNRecord){.kind=TMN_TRACK,.pages=1,.generation=1})]);
 // A TMS: (query direction) carrier is not a reply.
 uint8_t raw[32],wire[74];tmq_encode(raw,&q);tms_carrier(wire,raw,false);CHECK(!TIOMediaSwitchIsReply(Event(f.peer,[NSData dataWithBytes:wire length:74])));
 CHECK([f.link consume:ReplyEvent(f.peer,q,1,TMR_OK,TMR_LIVE_RUNNING)]);
 CHECK(Is(f,@"acked")&&!f.link.busy&&f.link.known&&f.link.on&&f.link.live==TMR_LIVE_RUNNING&&[f.link.status[@"result"]isEqual:@(TMR_OK)]);
 CHECK(f.link.answers==1);   // the runtime's "answered on this link" counts these
 // A late duplicate changes nothing.
 NSUInteger changes=f.changes;CHECK([f.link consume:ReplyEvent(f.peer,q,0,TMR_OK,TMR_LIVE_OFF)]);CHECK(f.link.on&&f.changes==changes&&f.link.answers==1);
 // The glasses' answer is shown as it comes: off, and on with RESTART (an off and on made elsewhere in this boot).
 [f.link query];TMQCommand s=Sent(f);CHECK(s.op==TMQ_QUERY&&s.request!=q.request);[f.link consume:ReplyEvent(f.peer,s,0,TMR_OK,TMR_LIVE_OFF)];CHECK(Is(f,@"acked")&&!f.link.on);
 [f.link query];s=Sent(f);[f.link consume:ReplyEvent(f.peer,s,1,TMR_OK,TMR_LIVE_RESTART)];CHECK(f.link.on&&f.link.live==TMR_LIVE_RESTART&&[f.link.status[@"live"]isEqual:@4]);
 // Timeout: 3 s.
 f.now=200;[f.link query];s=Sent(f);f.now=202.999;CHECK(f.link.busy&&Is(f,@"sending"));f.now=203;CHECK(!f.link.busy&&Is(f,@"timeout"));
 CHECK([f.link.status[@"op"]isEqual:@(TMQ_QUERY)]);
 NSUInteger answers=f.link.answers;CHECK([f.link consume:ReplyEvent(f.peer,s,0,TMR_OK,TMR_LIVE_OFF)]);CHECK(Is(f,@"timeout")&&f.link.on&&f.link.answers==answers);   // too late: not matched
 // Refusal results map to their states.
 [f.link query];s=Sent(f);[f.link consume:ReplyEvent(f.peer,s,0,TMR_BLOCKED,TMR_LIVE_OFF)];CHECK(Is(f,@"blocked")&&!f.link.on);
 [f.link query];s=Sent(f);[f.link consume:ReplyEvent(f.peer,s,1,TMR_STORAGE,TMR_LIVE_OFF)];CHECK(Is(f,@"storage"));
 OnlyQueries(f);
 // No SET path at all: the link has no setter (a reply carrying op SET never ends a query: checked above).
 CHECK(![f.link respondsToSelector:NSSelectorFromString(@"setOn:")]);
 // Not allowed, no peer, a failed submit, a cancel, a peer change.
 f=[LinkFixture new];f.allowed=NO;CHECK(![f.link query]);CHECK(f.sent.count==0);
 f=[LinkFixture new];f.peer=nil;CHECK(![f.link query]);CHECK(f.sent.count==0);
 f=[LinkFixture new];f.submit=NO;CHECK(![f.link query]);CHECK(f.sent.count==1&&Is(f,@"failed")&&!f.link.busy);
 f=[LinkFixture new];[f.link query];q=Sent(f);f.allowed=NO;CHECK(!f.link.busy&&Is(f,@"idle"));
 f=[LinkFixture new];[f.link query];q=Sent(f);[f.link cancel];CHECK(!f.link.busy);CHECK([f.link consume:ReplyEvent(f.peer,q,1,TMR_OK,TMR_LIVE_RUNNING)]);CHECK(!f.link.known);
 f=[LinkFixture new];[f.link query];q=Sent(f);[f.link consume:ReplyEvent(f.peer,q,1,TMR_OK,TMR_LIVE_RUNNING)];CHECK(f.link.known&&f.link.on);
 f.peer=@"peer-b";CHECK(!f.link.known&&!f.link.on&&f.link.live==TMR_LIVE_OFF&&Is(f,@"idle"));
 [f.link query];q=Sent(f);CHECK([f.link consume:ReplyEvent(@"peer-a",q,1,TMR_OK,TMR_LIVE_RUNNING)]);CHECK(!f.link.known);   // the old peer cannot answer
 // A query that times out says so as a query.
 f=[LinkFixture new];CHECK([f.link.status[@"op"]isEqual:@0]);[f.link query];f.now+=3;CHECK(Is(f,@"timeout")&&[f.link.status[@"op"]isEqual:@(TMQ_QUERY)]);
 // A request id is never 0.
 f=[LinkFixture new];for(int i=0;i<4;i++){f.now+=4;[f.link query];CHECK(Sent(f).request);}
 OnlyQueries(f);
}

int main(void){
 @autoreleasepool{
  // The shared codec's carrier shapes (the glasses' remote_native.c dispatch keys on these 10 bytes).
  TMQCommand q={0x01020304,TMQ_SET,1};uint8_t raw[32],wire[74];tmq_encode(raw,&q);CHECK(tms_carrier(wire,raw,false)==74);CHECK([Hex(wire,10)isEqual:@"0801107f1a44544d533a"]);
  Join();Generations();LostPage();SplitCharacter();State();Envelope();Link();
  printf("media: PASS (%u checks)\n",Checks);
 }
 return 0;
}
