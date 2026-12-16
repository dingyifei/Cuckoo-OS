#import "MenuLayout.h"
#import "TIOLanguage.h"
#include "menu_config.h"
#include "diagnostics.h"
static uint32_t U32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static NSData *Reply(NSDictionary *e){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return nil;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"payload"]isKindOfClass:NSData.class])return nil;
 NSData *wire=m[@"payload"];uint8_t p[32];
 if(!tml_uncarrier(wire.bytes,wire.length,p,true)||memcmp(p,"TMA2",4)||p[4]!=1||p[5]>1||p[6]<TML_CAROUSEL||p[6]>3||p[7]>TML_UNAVAILABLE||!U32(p+8)||!U32(p+20)||p[24]!=28||p[25]!=2||p[26]!=220||p[27]>TML_FAST_LEVELS||U32(p+28)!=tml_crc(p,28))return nil;
 return [NSData dataWithBytes:p length:32];
}
BOOL TIOMenuLayoutIsReply(NSDictionary *e){return Reply(e)!=nil||TIOTileLayoutIsReply(e);}
static TIOGlassesCapsSource CapsSource;
void TIOMenuLayoutSetCapsSource(TIOGlassesCapsSource source){CapsSource=[source copy];}
@implementation TIOMenuLayoutLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);double(^_clock)(void);BOOL(^_send)(NSData *);TIOGlassesCapsSource _caps;
 NSString *_peer,*_note;uint32_t _token,_generation,_client,_request;NSUInteger _rows,_op,_target,_epoch;
 double _confirmedAt;void(^_done)(void);
 uint8_t _fast;BOOL _askedFast; /* 1 + the confirmed fast-turn level, 0 unknown; the request under way carries TML_PEER_FAST, so its reply must carry the level */
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send{
 return [self initWithPeer:peer allowed:allowed clock:clock caps:^uint32_t{TIOGlassesCapsSource source=CapsSource;return source?source():0;} send:send];
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock caps:(TIOGlassesCapsSource)caps send:(BOOL(^)(NSData *))send{
 if((self=[super init])){_peerNow=[peer copy];_allowed=[allowed copy];_clock=[clock copy];_caps=[caps copy];_send=[send copy];_note=TIOText(@"读取眼镜布局后可切换；需 TMG4 固件");}return self;
}
- (BOOL)glassesReportTMG8Caps{return _caps&&[_peerNow()length]&&(_caps()&TD_CAP_MENU_CAROUSEL)!=0;}
- (BOOL)glassesReportTMG9DetentCaps{return _caps&&[_peerNow()length]&&(_caps()&TD_CAP_KNOB_DETENT)!=0;}
- (BOOL)glassesReportFastTurnCaps{return _caps&&[_peerNow()length]&&(_caps()&TD_CAP_KNOB_FAST)!=0;}
- (NSInteger)fastTurns{return [_peer isEqual:_peerNow()]?(NSInteger)_fast-1:-1;}
- (BOOL)fastTurnsUnread{return !self.busy&&self.fastTurns<0&&self.glassesReportFastTurnCaps;}
- (BOOL)busy{return _done!=nil;}
- (BOOL)ready{return _token&&[_peer isEqual:_peerNow()]&&_allowed()&&_clock()-_confirmedAt<110&&_clock()>=_confirmedAt;}
- (NSUInteger)rows{return [_peer isEqual:_peerNow()]?_rows:0;}
- (NSString *)note{return _note;}
- (void)finish:(NSString *)note{_note=note;void(^d)(void)=_done;_done=nil;_request=0;_epoch++;if(d)d();}
- (void)cancel{_token=0;_rows=0;[self finish:TIOText(@"操作已取消；重新读取眼镜布局，不补发旧设置")];}
- (void)send:(TMLCommand)q done:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");
 if(self.busy){if(done)done();return;}
 if(!_allowed()||!_peer.length||![_peer isEqual:_peerNow()]){_token=0;_rows=0;_note=TIOText(@"请连接眼镜、保持 App 前台并结束升级保护");if(done)done();return;}
 /* The one place a layout record is encoded: value 1 and its caps byte leave the phone only for a TMG8 peer, and a D-carrying SET (peer byte
  * TML_PEER_TMG9) only for a peer that reported TD_CAP_KNOB_DETENT. Queries and every other SET keep the TMG7/TMG8 form with D = 0. */
 /* A command that is refused here, or never leaves the phone, clears the confirmed layout (_rows) with the token, so a caller never takes the value of the
  * query that preceded it for the answer to this command (TIOKnobStep reads rows!=0 as "the glasses confirmed"). */
 q.caps=0;
 if(q.op!=TML_SET)q.detent=0;
 if(q.op==TML_SET&&q.rows==TML_CAROUSEL){if(!self.glassesReportTMG8Caps){_token=0;_rows=0;_note=TIOText(@"tmg8.layout.carouselNeedsTMG8");if(done)done();return;}q.caps=TML_PEER_TMG8;}
 if(q.op==TML_SET&&q.detent){if(!self.glassesReportTMG9DetentCaps||!tml_detent_valid(q.detent)){_token=0;_rows=0;_note=TIOText(@"tmg9.layout.detentNeedsTMG9");if(done)done();return;}q.caps=TML_PEER_TMG9;}
 /* The fast-turn setting has its own peer byte, on a query (which asks for the level) and on a SET that writes it; every other SET keeps its older form. */
 if(q.op!=TML_SET){q.fast=0;if(self.glassesReportFastTurnCaps)q.caps=TML_PEER_FAST;}
 else if(q.fast){if(!self.glassesReportFastTurnCaps||q.fast>TML_FAST_LEVELS){_token=0;_rows=0;_note=TIOText(@"kit.unavailable.firmware");if(done)done();return;}q.caps=TML_PEER_FAST;}
 _askedFast=q.caps==TML_PEER_FAST;
 uint8_t raw[32],wire[74];tml_encode(raw,&q);TMLCommand verify;
 if(!tml_decode(raw,32,&verify)){_token=0;_rows=0;_note=TIOText(@"布局请求校验失败");if(done)done();return;}
 tml_carrier(wire,raw,false);_request=q.request;_op=q.op;_target=q.rows;_done=done?[done copy]:[^(void){} copy];NSUInteger epoch=++_epoch;
 _note=q.op==TML_QUERY?TIOText(@"正在读取眼镜布局…"):TIOText(@"等待眼镜保存布局…");
 if(!_send([NSData dataWithBytes:wire length:74])){_token=0;_rows=0;[self finish:TIOText(@"发送未确认，请重新读取；没有自动重试")];return;}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(self->_epoch==epoch&&self.busy){self->_token=0;self->_rows=0;[self finish:TIOText(@"眼镜未回执；需 TMG4 固件。结果未知，请重新读取，不自动重试")];}});
}
- (void)query:(void(^)(void))done{
 if(self.busy){if(done)done();return;}if(![_peer isEqual:_peerNow()])_fast=0;_peer=[_peerNow() copy];_token=0;_rows=0;_client=arc4random_uniform(UINT32_MAX-1)+1;
 TMLCommand q={.op=TML_QUERY,.request=arc4random_uniform(UINT32_MAX-1)+1,.client=_client};[self send:q done:done];
}
- (void)choose:(NSUInteger)rows done:(void(^)(void))done{
 if(rows!=TML_CAROUSEL&&rows!=2&&rows!=3){if(done)done();return;}
 if(rows==TML_CAROUSEL&&!self.glassesReportTMG8Caps){_note=TIOText(@"tmg8.layout.carouselNeedsTMG8");if(done)done();return;}
 if(self.busy){if(done)done();return;}
 if(!self.ready){__weak typeof(self) w=self;[self query:^{typeof(self) s=w;if(s.ready)[s choose:rows done:done];else if(done)done();}];return;}
 TMLCommand q={.op=TML_SET,.rows=(uint8_t)rows,.request=arc4random_uniform(UINT32_MAX-1)+1,.token=_token,.generation=_generation,.client=_client};
 _token=0;[self send:q done:done];
}
- (void)chooseDetent:(NSUInteger)detent done:(void(^)(void))done{
 if(!tml_detent_valid((unsigned)detent)||detent>UINT32_MAX||!self.glassesReportTMG9DetentCaps){_note=TIOText(@"tmg9.layout.detentNeedsTMG9");if(done)done();return;}
 if(self.busy){if(done)done();return;}
 if(!self.ready||!self.rows){__weak typeof(self) w=self;[self query:^{typeof(self) s=w;if(s.ready&&s.rows)[s chooseDetent:detent done:done];else if(done)done();}];return;}
 TMLCommand q={.op=TML_SET,.rows=(uint8_t)self.rows,.request=arc4random_uniform(UINT32_MAX-1)+1,.token=_token,.generation=_generation,.client=_client,.detent=(uint32_t)detent};
 _token=0;[self send:q done:done];
}
- (void)chooseFastTurns:(NSUInteger)level done:(void(^)(void))done{
 if(level>=TML_FAST_LEVELS||!self.glassesReportFastTurnCaps){_note=TIOText(@"kit.unavailable.firmware");if(done)done();return;}
 if(self.busy){if(done)done();return;}
 if(!self.ready||!self.rows){__weak typeof(self) w=self;[self query:^{typeof(self) s=w;if(s.ready&&s.rows)[s chooseFastTurns:level done:done];else if(done)done();}];return;}
 TMLCommand q={.op=TML_SET,.rows=(uint8_t)self.rows,.request=arc4random_uniform(UINT32_MAX-1)+1,.token=_token,.generation=_generation,.client=_client,.fast=(uint8_t)(level+1)};
 _token=0;[self send:q done:done];
}
- (BOOL)consume:(NSDictionary *)e{
 NSData *d=Reply(e);if(!d)return NO;const uint8_t *p=d.bytes;
 if(!self.busy||![_peer isEqual:_peerNow()]||![e[@"message"][@"deviceId"]isEqual:_peer]||U32(p+8)!=_request||U32(p+20)!=_client||p[5]!=_op)return YES;
 if(!_allowed()){[self cancel];return YES;}
 _token=0;_rows=0;
 if(p[7]!=TML_OK){[self finish:p[7]==TML_STORAGE?TIOText(@"眼镜保存/读取失败，未确认修改；请重新读取"):p[7]==TML_SESSION?TIOText(@"设置凭证已过期，请重新读取"):TIOText(@"眼镜当前不允许修改布局（升级、折叠或非支持页面）")];return YES;}
 if((_op==TML_QUERY&&!U32(p+12))||(_op==TML_SET&&(U32(p+12)||p[6]!=_target))||(p[27]!=0)!=_askedFast){[self finish:TIOText(@"布局回执不一致，请重新读取")];return YES;}
 _rows=p[6];if(p[27])_fast=p[27];_generation=U32(p+16);_confirmedAt=_clock();if(_op==TML_QUERY)_token=U32(p+12);
 NSString *saved=_op==TML_SET?TIOText(@" · 已保存"):@"",*carousel=TIOText(@"tmg8.layout.confirmedCarousel");
 [self finish:_rows==TML_CAROUSEL?[NSString stringWithFormat:carousel,saved]:[NSString stringWithFormat:TIOText(@"眼镜已确认：%@排 · 每页%@项%@"),@(_rows),@(_rows*3),saved]];return YES;
}
@end

const double TIOKnobStepReadbackSeconds=8,TIOKnobStepDeadlineSeconds=20;
@implementation TIOKnobStep {
 TIOMenuLayoutLink *_link;uint32_t(^_reported)(void);BOOL(^_refresh)(void);double(^_clock)(void);
 TIOKnobStepState _state;NSUInteger _target,_epoch;BOOL _layoutConfirmed;double _startedAt,_confirmedAt;
}
- (instancetype)initWithLink:(TIOMenuLayoutLink *)link reported:(uint32_t(^)(void))reported refresh:(BOOL(^)(void))refresh clock:(double(^)(void))clock{
 if((self=[super init])){_link=link;_reported=[reported copy];_refresh=[refresh copy];_clock=[clock copy];}return self;
}
- (TIOKnobStepState)state{return _state;}
- (NSUInteger)target{return _target;}
- (BOOL)enabled{return _link.glassesReportTMG9DetentCaps;}
- (void)reset{if(_state!=TIOKnobStepPending)_state=TIOKnobStepIdle;}
- (BOOL)apply:(NSUInteger)detent{
 NSAssert(NSThread.isMainThread,@"main only");
 if(_state==TIOKnobStepPending||_link.busy||!self.enabled||detent>UINT32_MAX||!tml_detent_valid((unsigned)detent)||_reported()==detent)return NO;
 _target=detent;_state=TIOKnobStepPending;_layoutConfirmed=NO;_startedAt=_clock();NSUInteger epoch=++_epoch;
 __weak typeof(self) weak=self;
 [_link chooseDetent:detent done:^{
  typeof(self) s=weak;if(!s||s->_epoch!=epoch||s->_state!=TIOKnobStepPending)return;
  /* The link ends a transaction with its rows cleared when the reply was an error, never came, the peer changed, or the command was refused before it was sent. */
  if(!s->_link.rows||!s.enabled){s->_state=TIOKnobStepFailed;return;}
  s->_layoutConfirmed=YES;s->_confirmedAt=s->_clock();[s poll];
 }];
 return YES;
}
- (void)poll{
 if(_state!=TIOKnobStepPending)return;
 double now=_clock();
 if(now<_startedAt||now-_startedAt>TIOKnobStepDeadlineSeconds){_state=TIOKnobStepFailed;_epoch++;return;}
 if(!_layoutConfirmed)return;
 if(_reported()==_target){_state=TIOKnobStepConfirmed;_epoch++;return;}
 if(now<_confirmedAt||now-_confirmedAt>TIOKnobStepReadbackSeconds){_state=TIOKnobStepFailed;_epoch++;return;}
 if(_refresh)(void)_refresh();
}
@end

#include "tile_config.h"
static BOOL TileReply(NSDictionary *e,TTReply *reply){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"deviceId"]length]||![m[@"payload"]isKindOfClass:NSData.class])return NO;
 NSData *wire=m[@"payload"];uint8_t raw[32];TTReply r;if(!tt_uncarrier(wire.bytes,wire.length,raw,true)||!tt_reply_decode(raw,32,&r))return NO;if(reply)*reply=r;return YES;
}
BOOL TIOTileLayoutIsReply(NSDictionary *e){return TileReply(e,NULL);}
@implementation TIOTileLayoutLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);double(^_clock)(void);BOOL(^_send)(NSData *);
 NSString *_peer,*_note;NSArray<NSNumber *> *_order;NSUInteger _hide,_epoch;uint32_t _request,_client,_token,_generation,_expectedGeneration;uint16_t _rank,_targetRank,_targetHide;uint8_t _op;
 double _confirmedAt,_sentAt;void(^_done)(void);
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send{
 if((self=[super init])){_peerNow=[peer copy];_allowed=[allowed copy];_clock=[clock copy];_send=[send copy];_note=TIOText(@"tmg4.tiles.readFirst");}return self;
}
- (BOOL)busy{return _done!=nil;}
- (BOOL)ready{double now=_clock();return _token&&[_peer isEqual:_peerNow()]&&_allowed()&&now>=_confirmedAt&&now-_confirmedAt<110;}
- (NSArray<NSNumber *> *)order{return [_peer isEqual:_peerNow()]?_order:nil;}
- (NSUInteger)hide{return [_peer isEqual:_peerNow()]?_hide:0;}
- (NSString *)note{return _note;}
- (void)finishTile:(NSString *)note{_note=note;_request=0;_epoch++;void(^done)(void)=_done;_done=nil;if(done)done();}
- (void)cancel{_token=0;_order=nil;[self finishTile:TIOText(@"tmg4.tiles.canceled")];}
- (void)sendTile:(TTCommand)q done:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");if(self.busy){if(done)done();return;}
 if(!_allowed()||!_peer.length||![_peer isEqual:_peerNow()]){_token=0;_note=TIOText(@"tmg4.tiles.connect");if(done)done();return;}
 uint8_t raw[32],wire[74];TTCommand verify;tt_encode(raw,&q);if(!tt_decode(raw,32,&verify)){_note=TIOText(@"tmg4.tiles.invalid");if(done)done();return;}tt_carrier(wire,raw,false);
 _request=q.request;_client=q.client;_op=q.op;_targetRank=q.rank;_targetHide=q.hide;_sentAt=_clock();_done=done?[done copy]:[^(void){} copy];NSUInteger epoch=++_epoch;
 _note=TIOText(q.op==TT_QUERY?@"tmg4.tiles.reading":@"tmg4.tiles.saving");
 BOOL sent=_send([NSData dataWithBytes:wire length:74]);if(_epoch!=epoch||!self.busy)return;
 if(!sent){_token=0;[self finishTile:TIOText(@"tmg4.tiles.uncertain")];return;}
 __weak typeof(self) weak=self;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{typeof(self) s=weak;if(s&&s->_epoch==epoch&&s.busy){s->_token=0;[s finishTile:TIOText(@"tmg4.tiles.uncertain")];}});
}
- (void)query:(void(^)(void))done{
 if(self.busy){if(done)done();return;}_peer=[_peerNow() copy];_token=0;_client=arc4random_uniform(UINT32_MAX-1)+1;
 TTCommand q={.op=TT_QUERY,.request=arc4random_uniform(UINT32_MAX-1)+1,.client=_client};[self sendTile:q done:done];
}
- (void)saveOrder:(NSArray<NSNumber *> *)order hide:(NSUInteger)hide done:(void(^)(void))done{
 if(self.busy){if(done)done();return;}
 if(!self.ready){_token=0;_note=TIOText(@"tmg4.tiles.expired");if(done)done();return;}
 TTConfig c;tt_default(&c);if(![order isKindOfClass:NSArray.class]||order.count!=13||hide>UINT16_MAX){_note=TIOText(@"tmg4.tiles.invalid");if(done)done();return;}
 for(NSUInteger i=0;i<13;i++){id value=order[i];if(![value isKindOfClass:NSNumber.class]||[value doubleValue]!=[value unsignedIntegerValue]||[value unsignedIntegerValue]>=13){_note=TIOText(@"tmg4.tiles.invalid");if(done)done();return;}c.order[i]=[value unsignedCharValue];}c.hide=(uint16_t)hide;uint16_t rank;
 if(!tt_rank(&c,&rank)){_note=TIOText(@"tmg4.tiles.invalid");if(done)done();return;}
 _expectedGeneration=(_generation&&rank==_rank&&hide==_hide)?_generation:_generation+1;if(!_expectedGeneration)_expectedGeneration=1;
 TTCommand q={.op=TT_SET,.request=arc4random_uniform(UINT32_MAX-1)+1,.client=_client,.token=_token,.generation=_generation,.rank=rank,.hide=(uint16_t)hide};_token=0;[self sendTile:q done:done];
}
- (BOOL)consume:(NSDictionary *)event{
 TTReply r;if(!TileReply(event,&r))return NO;
 if(!self.busy||![_peer isEqual:_peerNow()]||![event[@"message"][@"deviceId"]isEqual:_peer]||r.request!=_request||r.client!=_client||r.op!=_op)return YES;
 double now=_clock();if(!_allowed()||now<_sentAt||now-_sentAt>=3){[self cancel];return YES;}_token=0;
 if(r.result!=TT_OK){[self finishTile:TIOText(r.result==TT_STORAGE?@"tmg4.tiles.storage":r.result==TT_SESSION?@"tmg4.tiles.expired":r.result==TT_UNAVAILABLE?@"tmg4.tiles.unavailable":@"tmg4.tiles.blocked")];return YES;}
 if(_op==TT_SET&&(r.rank!=_targetRank||r.hide!=_targetHide||r.generation!=_expectedGeneration)){[self finishTile:TIOText(@"tmg4.tiles.uncertain")];return YES;}
 TTConfig c;if(!tt_unrank(r.rank,r.hide,&c)){[self finishTile:TIOText(@"tmg4.tiles.invalid")];return YES;}
 NSMutableArray *order=[NSMutableArray arrayWithCapacity:13];for(unsigned i=0;i<13;i++)[order addObject:@(c.order[i])];_order=[order copy];_rank=r.rank;_hide=r.hide;_generation=r.generation;_confirmedAt=now;if(_op==TT_QUERY)_token=r.token;
 [self finishTile:TIOText(_op==TT_SET?@"tmg4.tiles.saved":@"tmg4.tiles.loaded")];return YES;
}
@end
