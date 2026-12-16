#import "MenuLayout.h"
#import "TIOLanguage.h"
#include "menu_config.h"
#include "diagnostics.h"
static uint32_t U32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
/* Byte 27 of a reply: 1 + the fast-turn level in its low half, 1 + the text size above it (menu_config.h). */
static uint8_t FastOf(const uint8_t *p){return p[27]&((1u<<TML_TEXT_SHIFT)-1u);}
static uint8_t TextOf(const uint8_t *p){return p[27]>>TML_TEXT_SHIFT;}
static NSData *Reply(NSDictionary *e){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return nil;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"payload"]isKindOfClass:NSData.class])return nil;
 NSData *wire=m[@"payload"];uint8_t p[32];
 if(!tml_uncarrier(wire.bytes,wire.length,p,true)||memcmp(p,"TMA2",4)||p[4]!=1||p[5]>1||p[6]<TML_CAROUSEL||p[6]>3||p[7]>TML_UNAVAILABLE||!U32(p+8)||!U32(p+20)||p[24]!=28||p[25]!=2||p[26]!=220||FastOf(p)>TML_FAST_LEVELS||TextOf(p)>TML_TEXT_SIZES||U32(p+28)!=tml_crc(p,28))return nil;
 return [NSData dataWithBytes:p length:32];
}
BOOL TIOMenuLayoutIsReply(NSDictionary *e){return Reply(e)!=nil||TIOTileLayoutIsReply(e);}
static TIOGlassesCapsSource CapsSource;
void TIOMenuLayoutSetCapsSource(TIOGlassesCapsSource source){CapsSource=[source copy];}
@implementation TIOMenuLayoutLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);double(^_clock)(void);BOOL(^_send)(NSData *);TIOGlassesCapsSource _caps;
 NSString *_peer,*_note;uint32_t _token,_generation,_client,_request;NSUInteger _rows,_op,_target,_epoch;
 double _confirmedAt;void(^_done)(void);
 uint8_t _fast,_text; /* 1 + the confirmed fast-turn level and text size, 0 unknown */
 uint8_t _asked; /* the peer byte of the request under way: its reply must name the level for TML_PEER_FAST, the level and the size for TML_PEER_TEXT, else neither */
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
- (NSString *)peer{return _peerNow();}
- (NSInteger)textSize{return [_peer isEqual:_peerNow()]?(NSInteger)_text-1:-1;}
- (BOOL)glassesReportTextSizeCaps{if(!_caps||![_peerNow()length])return NO;uint32_t caps=_caps();return caps?(caps&TD_CAP_TEXT_SIZE)!=0:self.textSize>=0;}
- (BOOL)textSizeUnread{return !self.busy&&self.textSize<0&&self.glassesReportTextSizeCaps;}
- (BOOL)busy{return _done!=nil;}
- (BOOL)ready{return _token&&[_peer isEqual:_peerNow()]&&_allowed()&&_clock()-_confirmedAt<110&&_clock()>=_confirmedAt;}
- (NSUInteger)rows{return [_peer isEqual:_peerNow()]?_rows:0;}
- (NSString *)note{return _note;}
- (void)finish:(NSString *)note{_note=note;void(^d)(void)=_done;_done=nil;_request=0;_epoch++;if(d)d();}
- (void)cancel{if(_done&&_op==TML_SET&&_asked==TML_PEER_TEXT)_text=0; /* a size under way: whether it was stored is not known */_token=0;_rows=0;[self finish:TIOText(@"操作已取消；重新读取眼镜布局，不补发旧设置")];}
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
 /* A text size goes on with an old status sample, as glassesReportTextSizeCaps does: glasses that have the size have the carousel. */
 if(q.op==TML_SET&&q.rows==TML_CAROUSEL){if(!self.glassesReportTMG8Caps&&!(q.text&&self.glassesReportTextSizeCaps)){_token=0;_rows=0;_note=TIOText(@"tmg8.layout.carouselNeedsTMG8");if(done)done();return;}q.caps=TML_PEER_TMG8;}
 if(q.op==TML_SET&&q.detent){if(!self.glassesReportTMG9DetentCaps||!tml_detent_valid(q.detent)){_token=0;_rows=0;_note=TIOText(@"tmg9.layout.detentNeedsTMG9");if(done)done();return;}q.caps=TML_PEER_TMG9;}
 /* The fast-turn setting and the text size have peer bytes of their own, on a query (which asks for them) and on a SET that writes one of them;
  * every other SET keeps its older form. TML_PEER_TEXT asks for both. A SET names only the setting it writes: the glasses keep the other. */
 if(q.op!=TML_SET){q.fast=q.text=0;if(self.glassesReportTextSizeCaps)q.caps=TML_PEER_TEXT;else if(self.glassesReportFastTurnCaps)q.caps=TML_PEER_FAST;}
 else if(q.fast){if(!self.glassesReportFastTurnCaps||q.fast>TML_FAST_LEVELS){_token=0;_rows=0;_note=TIOText(@"kit.unavailable.firmware");if(done)done();return;}q.caps=TML_PEER_FAST;}
 else if(q.text){if(!self.glassesReportTextSizeCaps){_token=0;_rows=0;_note=TIOText(@"kit.unavailable.firmware");if(done)done();return;}q.caps=TML_PEER_TEXT;}
 _asked=q.caps;
 uint8_t raw[32],wire[74];tml_encode(raw,&q);TMLCommand verify;
 if(!tml_decode(raw,32,&verify)){_token=0;_rows=0;_note=TIOText(@"布局请求校验失败");if(done)done();return;}
 tml_carrier(wire,raw,false);_request=q.request;_op=q.op;_target=q.rows;_done=done?[done copy]:[^(void){} copy];NSUInteger epoch=++_epoch;
 _note=q.op==TML_QUERY?TIOText(@"正在读取眼镜布局…"):TIOText(@"等待眼镜保存布局…");
 if(!_send([NSData dataWithBytes:wire length:74])){_token=0;_rows=0;[self finish:TIOText(@"发送未确认，请重新读取；没有自动重试")];return;}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(self->_epoch==epoch&&self.busy){self->_token=0;self->_rows=0;if(self->_asked==TML_PEER_TEXT)self->_text=0;[self finish:TIOText(@"眼镜未回执；需 TMG4 固件。结果未知，请重新读取，不自动重试")];}});
}
- (void)query:(void(^)(void))done{
 if(self.busy){if(done)done();return;}if(![_peer isEqual:_peerNow()])_fast=_text=0;_peer=[_peerNow() copy];_token=0;_rows=0;_client=arc4random_uniform(UINT32_MAX-1)+1;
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
- (void)chooseTextSize:(NSUInteger)size done:(void(^)(void))done{
 if(size>=TML_TEXT_SIZES||!self.glassesReportTextSizeCaps){_note=TIOText(@"kit.unavailable.firmware");if(done)done();return;}
 if(self.busy){if(done)done();return;}
 if(!self.ready||!self.rows){__weak typeof(self) w=self;[self query:^{typeof(self) s=w;if(s.ready&&s.rows)[s chooseTextSize:size done:done];else if(done)done();}];return;}
 TMLCommand q={.op=TML_SET,.rows=(uint8_t)self.rows,.request=arc4random_uniform(UINT32_MAX-1)+1,.token=_token,.generation=_generation,.client=_client,.text=(uint8_t)(size+1)};
 _token=0;[self send:q done:done];
}
- (BOOL)consume:(NSDictionary *)e{
 NSData *d=Reply(e);if(!d)return NO;const uint8_t *p=d.bytes;
 if(!self.busy||![_peer isEqual:_peerNow()]||![e[@"message"][@"deviceId"]isEqual:_peer]||U32(p+8)!=_request||U32(p+20)!=_client||p[5]!=_op)return YES;
 if(!_allowed()){[self cancel];return YES;}
 _token=0;_rows=0;
 if(p[7]!=TML_OK){[self finish:p[7]==TML_STORAGE?TIOText(@"眼镜保存/读取失败，未确认修改；请重新读取"):p[7]==TML_SESSION?TIOText(@"设置凭证已过期，请重新读取"):TIOText(@"眼镜当前不允许修改布局（升级、折叠或非支持页面）")];return YES;}
 if((_op==TML_QUERY&&!U32(p+12))||(_op==TML_SET&&(U32(p+12)||p[6]!=_target))||(FastOf(p)!=0)!=(_asked>=TML_PEER_FAST)||(TextOf(p)!=0)!=(_asked==TML_PEER_TEXT)){[self finish:TIOText(@"布局回执不一致，请重新读取")];return YES;}
 _rows=p[6];if(FastOf(p))_fast=FastOf(p);if(TextOf(p))_text=TextOf(p);_generation=U32(p+16);_confirmedAt=_clock();if(_op==TML_QUERY)_token=U32(p+12);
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

@implementation TIOTextSizeSetting {
 TIOMenuLayoutLink *_link;void(^_changed)(void);TIOTextSizeState _state;NSUInteger _target;NSString *_peer;
}
- (instancetype)initWithLink:(TIOMenuLayoutLink *)link changed:(void(^)(void))changed{if((self=[super init])){_link=link;_changed=[changed copy];}return self;}
- (TIOTextSizeState)state{return [_peer isEqual:_link.peer]?_state:TIOTextSizeIdle;}
- (NSInteger)size{TIOTextSizeState s=self.state;return s==TIOTextSizeSending||s==TIOTextSizeFailed?(NSInteger)_target:_link.textSize;}
- (void)read{if(_link.textSizeUnread)[_link query:_changed];}
- (void)choose:(NSUInteger)size{
 if(_state==TIOTextSizeSending)return;
 _peer=[_link.peer copy];
 if((NSInteger)size==_link.textSize){_state=TIOTextSizeIdle;_changed();return;}
 _target=size;_state=TIOTextSizeSending;_changed();
 [_link chooseTextSize:size done:^{self->_state=self->_link.rows&&self->_link.textSize==(NSInteger)size?TIOTextSizeSaved:TIOTextSizeFailed;self->_changed();}];
}
- (void)retry{if(self.state==TIOTextSizeFailed)[self choose:_target];}
@end

#include "tile_models.h"
static const TIOTileModel *TileReply(NSDictionary *e,TIOTileReply *reply){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NULL;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"deviceId"]length]||![m[@"payload"]isKindOfClass:NSData.class])return NULL;
 NSData *wire=m[@"payload"];return TIOTileModelOfReply(wire.bytes,wire.length,reply);
}
BOOL TIOTileLayoutIsReply(NSDictionary *e){return TileReply(e,NULL)!=NULL;}
/* A question or its answer can get lost. After TileSilence seconds without an answer a read asks once more, one version at a time, TileSpacing
 * seconds apart, then gives up TileWait seconds after the last question. A SET is never repeated. */
static const double TileSilence=1.5,TileSpacing=0.75,TileWait=3;
@implementation TIOTileLayoutLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);double(^_clock)(void);BOOL(^_send)(NSData *);
 NSString *_peer,*_note;NSArray<NSNumber *> *_tiles;NSUInteger _hidden,_model,_epoch;uint32_t _request,_client,_token,_generation,_expectedGeneration;uint16_t _rank,_hideWire,_targetRank,_targetHide;uint8_t _op;
 double _confirmedAt,_sentAt;BOOL _displayOnly,_answered;void(^_done)(void);
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send{
 if((self=[super init])){_peerNow=[peer copy];_allowed=[allowed copy];_clock=[clock copy];_send=[send copy];_note=TIOText(@"tmg4.tiles.readFirst");}return self;
}
- (BOOL)busy{return _done!=nil;}
- (BOOL)ready{double now=_clock();return _token&&[_peer isEqual:_peerNow()]&&_allowed()&&now>=_confirmedAt&&now-_confirmedAt<110;}
- (NSUInteger)model{return [_peer isEqual:_peerNow()]?_model:0;}
- (BOOL)answered{return _answered&&[_peer isEqual:_peerNow()];}
- (NSUInteger)stockCount{const TIOTileModel *m=TIOTileModelFor((unsigned)self.model);return m?m->stock:0;}
- (NSArray<NSNumber *> *)tiles{return [_peer isEqual:_peerNow()]?_tiles:nil;}
- (NSUInteger)hidden{return [_peer isEqual:_peerNow()]?_hidden:0;}
- (NSString *)note{return _note;}
- (void)finishTile:(NSString *)note{_note=note;_request=0;_epoch++;void(^done)(void)=_done;_done=nil;if(done)done();}
- (void)cancel{_answered=NO;_token=0;_model=0;_tiles=nil;_hidden=0;[self finishTile:TIOText(@"tmg4.tiles.canceled")];}
- (void)sendTile:(TIOTileCommand)q models:(const TIOTileModel *const *)models count:(NSUInteger)n done:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");if(self.busy){if(done)done();return;}
 _answered=NO;
 if(!_allowed()||!_peer.length||![_peer isEqual:_peerNow()]){_token=0;_note=TIOText(@"tmg4.tiles.connect");if(done)done();return;}
 uint8_t wire[3][TIO_TILE_WIRE];
 for(NSUInteger i=0;i<n;i++){
  if(!models[i]->encode(&q,wire[i])){_note=TIOText(@"tmg4.tiles.invalid");if(done)done();return;}
 }
 _request=q.request;_client=q.client;_op=q.op;_targetRank=q.rank;_targetHide=q.hide;_sentAt=_clock();_done=done?[done copy]:[^(void){} copy];NSUInteger epoch=++_epoch;
 _note=TIOText(q.op==TIO_TILE_QUERY?@"tmg4.tiles.reading":@"tmg4.tiles.saving");
 for(NSUInteger i=0;i<n;i++){
  if(!_allowed()||![_peer isEqual:_peerNow()]){[self cancel];return;}
  BOOL sent=_send([NSData dataWithBytes:wire[i] length:TIO_TILE_WIRE]);
  if(_epoch!=epoch||!self.busy)return; /* a synchronous answer (or cancel) already finished this transaction */
  if(!sent){_token=0;[self finishTile:TIOText(@"tmg4.tiles.uncertain")];return;}
 }
 _sentAt=_clock();
 if(q.op==TIO_TILE_QUERY)[self after:TileSilence epoch:epoch run:^(TIOTileLayoutLink *s){[s askAgain:0 epoch:epoch];}];
 else [self after:TileWait epoch:epoch run:^(TIOTileLayoutLink *s){s->_token=0;[s finishTile:TIOText(@"tmg4.tiles.uncertain")];}];
}
/* Runs only while the transaction of `epoch` is still waiting. */
- (void)after:(double)seconds epoch:(NSUInteger)epoch run:(void(^)(TIOTileLayoutLink *))run{
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),^{typeof(self) s=weak;if(s&&s->_epoch==epoch&&s.busy)run(s);});
}
/* The second round has its own request number: the glasses' newest answer replaces their grant, so a late answer to the first round must not be
 * taken for it. Silence to the end leaves no grant and no version: nothing is assumed about the glasses and nothing can be saved. */
- (void)askAgain:(NSUInteger)i epoch:(NSUInteger)epoch{
 if(!_allowed()||![_peer isEqual:_peerNow()]){[self cancel];return;}
 if(i==0){uint32_t last=_request;do _request=arc4random_uniform(UINT32_MAX-1)+1;while(_request==last);}
 TIOTileCommand q={.op=TIO_TILE_QUERY,.request=_request,.client=_client};uint8_t wire[TIO_TILE_WIRE];
 _sentAt=_clock();
 BOOL sent=TIOTileModelProbe[i]->encode(&q,wire)&&_send([NSData dataWithBytes:wire length:sizeof wire]);
 if(_epoch!=epoch||!self.busy)return; /* answered while sending */
 if(!sent){_token=0;[self finishTile:TIOText(@"tmg4.tiles.uncertain")];return;}
 if(i+1<sizeof TIOTileModelProbe/sizeof TIOTileModelProbe[0])[self after:TileSpacing epoch:epoch run:^(TIOTileLayoutLink *s){[s askAgain:i+1 epoch:epoch];}];
 else [self after:TileWait epoch:epoch run:^(TIOTileLayoutLink *s){s->_token=0;s->_model=0;s->_tiles=nil;s->_hidden=0;[s finishTile:TIOText(@"tmg4.tiles.noAnswer")];}];
}
- (void)query:(void(^)(void))done{[self queryDisplayOnly:NO done:done];}
- (void)queryForDisplay:(void(^)(void))done{[self queryDisplayOnly:YES done:done];}
- (void)queryDisplayOnly:(BOOL)displayOnly done:(void(^)(void))done{
 if(self.busy){if(done)done();return;}
 _displayOnly=displayOnly;
 NSString *peer=[_peerNow() copy];
 if(![_peer isEqual:peer]){_model=0;_tiles=nil;_hidden=0;}
 _peer=peer;_token=0;_client=arc4random_uniform(UINT32_MAX-1)+1;
 TIOTileCommand q={.op=TIO_TILE_QUERY,.request=arc4random_uniform(UINT32_MAX-1)+1,.client=_client};
 [self sendTile:q models:TIOTileModelProbe count:3 done:done];
}
- (void)saveTiles:(NSArray<NSNumber *> *)tiles hidden:(NSUInteger)hidden done:(void(^)(void))done{
 if(self.busy){if(done)done();return;}
 if(!self.ready){_token=0;_note=TIOText(@"tmg4.tiles.expired");if(done)done();return;}
 const TIOTileModel *m=TIOTileModelFor((unsigned)_model);
 uint8_t ids[TIO_TILE_OURS];uint16_t rank,hide;
 if(!m||![tiles isKindOfClass:NSArray.class]||tiles.count!=TIO_TILE_OURS||hidden>TIO_TILE_HIDEABLE)goto invalid;
 for(unsigned i=0;i<TIO_TILE_OURS;i++){
  NSNumber *v=tiles[i];
  if(![v isKindOfClass:NSNumber.class]||v.unsignedIntegerValue>=TIO_TILE_OURS||v.doubleValue!=v.unsignedIntegerValue)goto invalid;
  ids[i]=v.unsignedCharValue;
 }
 if(!m->to_wire(ids,(unsigned)hidden,&rank,&hide))goto invalid;
 _expectedGeneration=(_generation&&rank==_rank&&hide==_hideWire)?_generation:_generation+1;if(!_expectedGeneration)_expectedGeneration=1;
 TIOTileCommand q={.op=TIO_TILE_SET,.request=arc4random_uniform(UINT32_MAX-1)+1,.client=_client,.token=_token,.generation=_generation,.rank=rank,.hide=hide};
 _token=0;[self sendTile:q models:&m count:1 done:done];return;
invalid:
 _note=TIOText(@"tmg4.tiles.invalid");if(done)done();
}
- (BOOL)consume:(NSDictionary *)event{
 TIOTileReply r;const TIOTileModel *m=TileReply(event,&r);if(!m)return NO;
 if(!self.busy||![_peer isEqual:_peerNow()]||![event[@"message"][@"deviceId"]isEqual:_peer]||r.request!=_request||r.client!=_client||r.op!=_op)return YES;
 double now=_clock();if(!_allowed()||now<_sentAt||now-_sentAt>=3){[self cancel];return YES;}_token=0;
 if(_op==TIO_TILE_SET&&m->version!=_model){[self finishTile:TIOText(@"tmg4.tiles.uncertain")];return YES;}
 /* Other glasses software than at the last read, as after an update: its order is not this one's. */
 if(_model!=m->version){_tiles=nil;_hidden=0;}
 _model=m->version;_answered=YES;
 if(r.result!=TIO_TILE_OK){[self finishTile:TIOText(r.result==TIO_TILE_STORAGE?@"tmg4.tiles.storage":r.result==TIO_TILE_SESSION?@"tmg4.tiles.expired":r.result==TIO_TILE_UNAVAILABLE?@"tmg4.tiles.unavailable":@"tmg4.tiles.blocked")];return YES;}
 if(_op==TIO_TILE_SET&&(r.rank!=_targetRank||r.hide!=_targetHide||r.generation!=_expectedGeneration)){[self finishTile:TIOText(@"tmg4.tiles.uncertain")];return YES;}
 uint8_t ids[TIO_TILE_OURS];unsigned hidden;
 if(!m->from_wire(r.rank,r.hide,ids,&hidden)){[self finishTile:TIOText(@"tmg4.tiles.invalid")];return YES;}
 NSMutableArray *tiles=[NSMutableArray arrayWithCapacity:TIO_TILE_OURS];
 for(unsigned i=0;i<TIO_TILE_OURS;i++)[tiles addObject:@(ids[i])];
 _tiles=[tiles copy];_hidden=hidden;_rank=r.rank;_hideWire=r.hide;_generation=r.generation;_confirmedAt=now;if(_op==TIO_TILE_QUERY&&!_displayOnly)_token=r.token;
 [self finishTile:TIOText(_op==TIO_TILE_SET?@"tmg4.tiles.saved":@"tmg4.tiles.loaded")];return YES;
}
@end
BOOL TIOTileReadShowsGlasses(BOOL asked,BOOL edited,NSUInteger draftModel,NSUInteger model){return asked||!edited||draftModel!=model;}
NSString *TIOTileReadNote(NSString *note,BOOL kept){return kept&&[note isEqual:TIOText(@"tmg4.tiles.loaded")]?TIOText(@"tmg4.tiles.kept"):note;}
