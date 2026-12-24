#import "GlassesLock.h"
#import "TIOLanguage.h"
#include "diagnostics.h"

const double TIOLockReplySeconds=3,TIOLockTokenUseSeconds=110,TIOLockEarlyDropSeconds=60,TIOLockArmRetrySeconds=15;
const NSUInteger TIOLockArmRetries=3;

TIOLockModel TIOLockModelFromReply(const TLKReply *r){
 TIOLockModel m={0};if(!r)return m;
 BOOL enabled=(r->flags&TLK_F_ENABLED)!=0,locked=(r->flags&TLK_F_LOCKED)!=0;
 m.phase=locked?TIOLockPhaseLocked:enabled?TIOLockPhaseUnlocked:TIOLockPhaseOff;
 m.lockOn=enabled;m.damaged=(r->flags&TLK_F_DAMAGED)!=0;
 m.showUnlock=m.phase==TIOLockPhaseLocked;m.showLockNow=m.phase==TIOLockPhaseUnlocked;
 m.wrong=r->unacked;
 m.foldMin=r->fold_min>=1&&r->fold_min<=240?r->fold_min:5;m.idleMin=r->idle_min>=1&&r->idle_min<=240?r->idle_min:5;
 m.motionSupported=(r->flags&TLK_F_MOTION_SUPPORTED)!=0;m.motionOn=(r->flags&TLK_F_MOTION)!=0;
 return m;
}
NSString *TIOLockPhaseTextId(TIOLockPhase phase){
 switch(phase){case TIOLockPhaseOff:return @"lock.state.off";case TIOLockPhaseUnlocked:return @"lock.state.unlocked";case TIOLockPhaseLocked:return @"lock.state.locked";default:return nil;}
}
NSString *TIOLockIdleDetailId(TIOLockModel m,BOOL wornWanted){return m.motionSupported?nil:wornWanted?@"lock.idle.noMotion":@"lock.idle.worn";}
NSString *TIOLockMotionLineId(TIOLockModel m){return !m.motionSupported?@"lock.motion.unsupported":m.motionOn?@"lock.motion.on":@"lock.motion.offSinceRestart";}
NSString *TIOLockIdleDetailText(TIOLockModel m,BOOL wornWanted){
 NSString *idle=TIOLockIdleDetailId(m,wornWanted);if(!idle)return nil;
 NSString *format=TIOText(@"lock.idle.withMotionLine");return [NSString stringWithFormat:format,TIOText(TIOLockMotionLineId(m)),TIOText(idle)];
}
static NSString *Counted(NSString *key,unsigned seconds){return [NSString stringWithFormat:TIOText(key),seconds];}
/* The answer to the last MOTION_ON. STORAGE comes after the glasses had switched it on. */
static NSString *SwitchOnText(unsigned motion){
 if(!motion)return TIOText(@"lock.check.none");
 switch(motion-1){
  case TLK_R_OK:case TLK_R_STORAGE:return TIOText(@"lock.check.accepted");
  case TLK_R_BLOCKED:return TIOText(@"lock.check.refused.blocked");
  case TLK_R_SESSION:return TIOText(@"lock.check.refused.session");
  case TLK_R_REFUSED:return TIOText(@"lock.check.refused.glasses");
  default:return Counted(/*i18n:id*/@"lock.check.refused.code",motion-1);
 }
}
NSArray<NSArray<NSString *> *> *TIOLockCheckRows(TIOLockCheck check,const TLKReply *r){
 TLKDiag d;NSString *one=nil;
 if(check==TIOLockCheckAsking)one=TIOText(@"lock.note.reading");
 else if(check==TIOLockCheckNoAnswer)one=TIOText(@"lock.check.unsupported");
 else if(check!=TIOLockCheckAnswered||!r)one=TIOText(@"lock.check.notRead");
 else if(!tlk_diag_get(r,&d))one=TIOText(r->result==TLK_R_BLOCKED?@"lock.note.blocked":@"lock.check.unknown");
 if(one)return @[@[TIOText(@"lock.check.row"),one,@"runtime-motion"]];
 TIOLockModel m=TIOLockModelFromReply(r);
 NSString *lock=!d.lock?TIOText(@"lock.check.noLock"):d.lock_age==TLK_DIAG_NO_LOCK_AGE?TIOText(@"lock.check.noneBefore"):Counted(d.lock_age==0xfffe?/*i18n:id*/@"lock.check.beforeMore":/*i18n:id*/@"lock.check.before",d.lock_age);
 if(d.lock&TLK_DIAG_WAITING)lock=[NSString stringWithFormat:@"%@\n%@",lock,TIOText(@"lock.check.waiting")];
 if(d.lock&TLK_DIAG_LATE)lock=[NSString stringWithFormat:@"%@\n%@",lock,Counted(/*i18n:id*/@"lock.check.late",TLK_DIAG_LATE_S)];
 return @[@[TIOText(@"lock.check.row"),TIOText(!m.motionSupported?@"lock.check.noHook":m.motionOn?@"hub.status.on":@"hub.status.off"),@"runtime-motion"],
  @[TIOText(@"lock.check.switchOn"),SwitchOnText(d.motion),@"runtime-motion-switch-on"],
  @[TIOText(@"lock.check.last"),d.age==TLK_DIAG_NONE?TIOText(@"lock.check.none"):Counted(/*i18n:id*/@"lock.check.ago",d.age),@"runtime-motion-last"],
  @[TIOText(@"lock.check.lock"),lock,@"runtime-motion-lock"]];
}
BOOL TIOLockCapsSupported(uint32_t caps){return (caps&TD_CAP_PIN_LOCK)!=0;}
BOOL TIOLockParsePin(NSString *text,uint8_t pin[4]){
 if(![text isKindOfClass:NSString.class]||text.length!=4)return NO;
 uint8_t d[4];for(NSUInteger i=0;i<4;i++){unichar c=[text characterAtIndex:i];if(c<'0'||c>'9')return NO;d[i]=(uint8_t)(c-'0');}
 if(pin)memcpy(pin,d,4);return YES;
}
static BOOL Reply(NSDictionary *e,TLKReply *out){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"deviceId"]length]||![m[@"payload"]isKindOfClass:NSData.class])return NO;
 NSData *wire=m[@"payload"];uint8_t raw[32];TLKReply r;if(!tlk_uncarrier(wire.bytes,wire.length,raw,true)||!tlk_reply_decode(raw,32,&r))return NO;
 if(out)*out=r;return YES;
}
BOOL TIOGlassesLockIsReply(NSDictionary *e){return Reply(e,NULL);}
/* The one place a TLK: record is encoded, and only a record the glasses' own decoder accepts leaves the phone: nil for any other. */
static NSData *Wire(TLKCommand q){
 uint8_t raw[32],wire[74];TLKCommand verify;tlk_encode(raw,&q);if(!tlk_decode(raw,32,&verify))return nil;
 tlk_carrier(wire,raw,false);return [NSData dataWithBytes:wire length:74];
}
static uint32_t Nonzero(void){return arc4random_uniform(UINT32_MAX-1)+1;}
static NSString *ResultNote(unsigned op,unsigned result){
 switch(result){
  case TLK_R_BLOCKED:return TIOText(@"lock.note.blocked");
  case TLK_R_INVALID:return TIOText(@"lock.note.invalid");
  case TLK_R_STORAGE:return TIOText(@"lock.note.storage");
  case TLK_R_UNAVAILABLE:return TIOText(@"lock.note.unavailable");
  case TLK_R_SESSION:return TIOText(@"lock.note.session");
  case TLK_R_REFUSED:return TIOText(op==TLK_OP_MOTION_ON?@"lock.note.motionRefused":@"lock.note.refused");
  default:return nil;
 }
}

@implementation TIOGlassesLockLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);double(^_clock)(void);uint32_t(^_caps)(void);BOOL(^_send)(NSData *);
 NSString *_peer,*_note,*_silent,*_lacks;BOOL _known;TLKReply _state;uint32_t _token,_client,_request;uint8_t _op;unsigned _lastOp,_lastResult;
 double _tokenAt,_sentAt;NSUInteger _epoch;void(^_done)(void);
 NSString *_checkPeer;uint32_t _checkRequest,_checkClient;double _checkAt;TLKReply _checkReply;BOOL _checkAnswered;   /* the head-motion check; _checkRequest: asked, not answered */
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock caps:(uint32_t(^)(void))caps send:(BOOL(^)(NSData *))send{
 if((self=[super init])){_peerNow=[peer copy];_allowed=[allowed copy];_clock=[clock copy];_caps=[caps copy];_send=[send copy];_lastResult=TIOLockResultNotSent;}return self;
}
- (BOOL)busy{return _done!=nil;}
- (void)remember:(NSString *)peer on:(BOOL)on{
 if(!_seen||!peer.length)return;NSArray *now=[_seen arrayForKey:@"lockPeers"]?:@[];if([now containsObject:peer]==on)return;
 NSMutableArray *next=[now mutableCopy];if(on)[next addObject:peer];else [next removeObject:peer];[_seen setObject:next forKey:@"lockPeers"];
}
- (BOOL)connected{return [_peerNow() length]>0;}
- (BOOL)supported{
 NSString *peer=_peerNow();if(!peer.length||!_caps)return NO;uint32_t caps=_caps();
 if(TIOLockCapsSupported(caps)){_lacks=nil;[self remember:peer on:YES];return YES;}
 if(caps){[self remember:peer on:NO];_silent=_lacks=[peer copy];return NO;}   /* a fresh sample without the bit: other firmware (not undecided either) */
 return [[_seen arrayForKey:@"lockPeers"]containsObject:peer];   /* no sample (stale, refused while locked) */
}
/* No caps sample and not remembered (first contact while the glasses are locked refuse the status
 * read): only a QUERY may go out, and a valid reply proves the lock (consume: remembers the peer). */
- (BOOL)probing{NSString *peer=_peerNow();return peer.length&&_caps&&_caps()==0&&!self.supported;}
- (BOOL)undecided{return self.probing&&![_silent isEqual:_peerNow()];}
- (BOOL)updating{return _updateStarted&&_updateStarted();}
- (TIOLockPage)page{
 if(!self.connected)return TIOLockPageNotConnected;
 if(self.known||self.updating||self.supported||self.undecided)return TIOLockPageCard;
 if([_lacks isEqual:_peerNow()])return TIOLockPageNeedsFirmware;
 return self.busy?TIOLockPageCard:TIOLockPageNoAnswer;   /* Try again shows on the card that it is reading */
}
- (BOOL)known{return _known&&!self.updating&&[_peer isEqual:_peerNow()];}
- (TLKReply)state{return self.known?_state:(TLKReply){0};}
- (TIOLockModel)model{TLKReply r=_state;return TIOLockModelFromReply(self.known?&r:NULL);}
- (NSString *)note{return _note;}
- (unsigned)lastOp{return _lastOp;}
- (unsigned)lastResult{return _lastResult;}
/* QUERY and MOTION_ON may also go out while only the foreground is missing (quiet); every other op keeps allowed. */
- (BOOL)allows:(unsigned)op{return _allowed()||((op==TLK_OP_QUERY||op==TLK_OP_MOTION_ON)&&_quiet&&_quiet());}
- (BOOL)readyFor:(unsigned)op{double now=_clock();return _token&&[_peer isEqual:_peerNow()]&&[self allows:op]&&now>=_tokenAt&&now-_tokenAt<TIOLockTokenUseSeconds;}
- (void)finish:(NSString *)note result:(unsigned)result{
 _note=note;_lastOp=_op;_lastResult=result;_request=0;_epoch++;void(^done)(void)=_done;_done=nil;if(done)done();
}
- (void)refuse:(NSString *)note op:(unsigned)op done:(void(^)(void))done{_note=note;_lastOp=op;_lastResult=TIOLockResultNotSent;if(done)done();}
/* No change goes to glasses that have not shown the lock. Only glasses that answered without the lock bit are said to lack it, and only
   glasses that could have been asked to have been silent. */
- (NSString *)closed{return TIOText(self.updating&&self.connected?@"lock.note.updateStarted":@"lock.note.connect");}
- (NSString *)absent{return self.connected&&[_lacks isEqual:_peerNow()]?TIOText(@"lock.note.unsupported"):!self.connected||!_allowed()?self.closed:TIOText(@"lock.note.noReply");}
- (void)readCheck{
 NSAssert(NSThread.isMainThread,@"main only");
 if(self.check==TIOLockCheckAsking)return;
 _checkRequest=0;_checkAnswered=NO;_checkPeer=[_peerNow() copy];if(!self.supported||!_allowed())return;
 _checkRequest=Nonzero();_checkClient=Nonzero();_checkAt=_clock();uint32_t request=_checkRequest;
 NSData *wire=Wire((TLKCommand){.op=TLK_OP_DIAG,.request=_checkRequest,.client=_checkClient});
 if((!wire||!_send(wire))&&_checkRequest==request)_checkRequest=0;
}
- (TIOLockCheck)check{
 if(self.updating||![_checkPeer isEqual:_peerNow()])return TIOLockCheckNotRead;
 if(_checkAnswered)return TIOLockCheckAnswered;
 if(!_checkRequest)return TIOLockCheckNotRead;
 double now=_clock();return now>=_checkAt&&now-_checkAt<TIOLockReplySeconds?TIOLockCheckAsking:TIOLockCheckNoAnswer;   /* no timer: the page reads this as it draws */
}
- (TLKReply)checkReply{return self.check==TIOLockCheckAnswered?_checkReply:(TLKReply){0};}
/* A late answer still counts: it is better than "no answer", and nothing follows from it. */
- (void)checked:(TLKReply)r from:(NSString *)device{
 TLKDiag d;if(!_checkRequest||r.request!=_checkRequest||r.client!=_checkClient||r.token||![device isEqual:_checkPeer]||![_checkPeer isEqual:_peerNow()]||(r.result==TLK_R_OK&&!tlk_diag_get(&r,&d)))return;
 _checkRequest=0;_checkReply=r;_checkAnswered=YES;
}
- (void)cancel{_checkRequest=0;_token=0;if(self.busy)[self finish:TIOText(@"lock.note.canceled") result:TIOLockResultNoReply];}
- (void)leave{_checkRequest=0;if(self.busy&&(_op==TLK_OP_QUERY||_op==TLK_OP_MOTION_ON)&&_quiet&&_quiet())return;[self cancel];}
- (void)send:(TLKCommand)q done:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");
 if(self.busy){if(done)done();return;}
 if(![self allows:q.op]||!_peer.length||![_peer isEqual:_peerNow()]){_token=0;[self refuse:self.closed op:q.op done:done];return;}
 if(!self.supported&&!(q.op==TLK_OP_QUERY&&self.probing)){_token=0;[self refuse:self.absent op:q.op done:done];return;}
 NSData *wire=Wire(q);
 if(!wire){[self refuse:TIOText(@"lock.note.invalid") op:q.op done:done];return;}
 _request=q.request;_client=q.client;_op=q.op;_sentAt=_clock();_done=done?[done copy]:[^{} copy];NSUInteger epoch=++_epoch;
 _note=TIOText(q.op==TLK_OP_QUERY?@"lock.note.reading":@"lock.note.sending");
 BOOL sent=_send(wire);if(_epoch!=epoch||!self.busy)return;
 if(!sent){_token=0;[self finish:TIOText(@"lock.note.noReply") result:TIOLockResultNotSent];return;}
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(TIOLockReplySeconds*NSEC_PER_SEC)),dispatch_get_main_queue(),^{typeof(self) s=weak;if(s&&s->_epoch==epoch&&s.busy){s->_token=0;if(s->_op==TLK_OP_QUERY&&s.probing)s->_silent=[s->_peer copy];[s finish:TIOText(@"lock.note.noReply") result:TIOLockResultNoReply];}});
}
- (void)query:(void(^)(void))done{
 if(self.busy){if(done)done();return;}
 NSString *peer=[_peerNow() copy];if(![peer isEqual:_peer])_known=NO;_peer=peer;_token=0;_client=Nonzero();
 [self send:(TLKCommand){.op=TLK_OP_QUERY,.request=Nonzero(),.client=_client} done:done];
}
- (void)perform:(TLKCommand)q done:(void(^)(void))done{
 if(self.busy){if(done)done();return;}
 if(!self.supported&&!self.undecided){[self refuse:self.absent op:q.op done:done];return;}
 if(![self readyFor:q.op]){__weak typeof(self) weak=self;[self query:^{typeof(self) s=weak;if([s readyFor:q.op])[s perform:q done:done];else if(done)done();}];return;}
 q.request=Nonzero();q.client=_client;q.token=_token;_token=0;[self send:q done:done];
}
- (void)unlock:(void(^)(void))done{[self perform:(TLKCommand){.op=TLK_OP_UNLOCK} done:done];}
- (void)lockNow:(void(^)(void))done{[self perform:(TLKCommand){.op=TLK_OP_LOCK_NOW} done:done];}
- (void)disable:(void(^)(void))done{[self perform:(TLKCommand){.op=TLK_OP_DISABLE} done:done];}
- (void)acknowledgeFailuresShown:(unsigned)shown done:(void(^)(void))done{
 if(self.busy){if(done)done();return;}
 if(!self.supported&&!self.undecided){[self refuse:self.absent op:TLK_OP_ACK_FAILURES done:done];return;}
 if(!self.known)shown=0;   /* a count of other glasses */
 __weak typeof(self) weak=self;
 [self query:^{typeof(self) s=weak;if([s readyFor:TLK_OP_ACK_FAILURES]&&s->_state.unacked==shown)[s perform:(TLKCommand){.op=TLK_OP_ACK_FAILURES} done:done];else if(done)done();}];
}
- (void)setPin:(NSString *)digits done:(void(^)(void))done{
 TLKCommand q={.op=TLK_OP_SET_PIN};if(!TIOLockParsePin(digits,q.pin)){[self refuse:TIOText(@"lock.pin.mismatch") op:TLK_OP_SET_PIN done:done];return;}
 [self perform:q done:done];
}
- (void)setFold:(NSUInteger)fold idle:(NSUInteger)idle done:(void(^)(void))done{
 if(fold<1||fold>240||idle<1||idle>240){[self refuse:TIOText(@"lock.note.invalid") op:TLK_OP_SET_TIME done:done];return;}
 [self perform:(TLKCommand){.op=TLK_OP_SET_TIME,.fold_min=(uint8_t)fold,.idle_min=(uint8_t)idle} done:done];
}
- (void)motionOn:(void(^)(void))done{
 if(self.busy){if(done)done();return;}
 if(!self.supported&&!self.undecided){[self refuse:self.absent op:TLK_OP_MOTION_ON done:done];return;}
 if(![self readyFor:TLK_OP_MOTION_ON]){__weak typeof(self) weak=self;[self query:^{typeof(self) s=weak;if([s readyFor:TLK_OP_MOTION_ON])[s motionOn:done];else if(done)done();}];return;}
 /* The firmware answers "refused" until it carries the motion hook (milestone 3); a fresh QUERY that does not report
  * "motion supported" ends here, as refused, with nothing more sent. */
 if(!(_state.flags&TLK_F_MOTION_SUPPORTED)){_token=0;_note=TIOText(@"lock.note.motionRefused");_lastOp=TLK_OP_MOTION_ON;_lastResult=TLK_R_REFUSED;if(done)done();return;}
 [self perform:(TLKCommand){.op=TLK_OP_MOTION_ON} done:done];
}
- (BOOL)consume:(NSDictionary *)event{
 TLKReply r;if(!Reply(event,&r))return NO;
 if(r.op==TLK_OP_DIAG){[self checked:r from:event[@"message"][@"deviceId"]];return YES;}   /* its bytes 20 to 27 are no lock state */
 if(!self.busy||![_peer isEqual:_peerNow()]||![event[@"message"][@"deviceId"]isEqual:_peer]||r.request!=_request||r.client!=_client||r.op!=_op)return YES;
 double now=_clock();if(![self allows:_op]||now<_sentAt||now-_sentAt>=TIOLockReplySeconds){[self cancel];return YES;}
 _token=0;
 /* A QUERY that succeeded carries the token; nothing else ever does. */
 if((r.op==TLK_OP_QUERY&&r.result==TLK_R_OK&&!r.token)||(r.op!=TLK_OP_QUERY&&r.token)){[self finish:TIOText(@"lock.note.noReply") result:TIOLockResultNoReply];return YES;}
 /* Every reply carries the whole state, whatever the result. */
 _state=r;_known=YES;_silent=_lacks=nil;[self remember:_peer on:YES];
 if(r.op==TLK_OP_QUERY&&r.result==TLK_R_OK){_token=r.token;_tokenAt=now;}
 [self finish:ResultNote(r.op,r.result) result:r.result];
 if(r.op==TLK_OP_UNLOCK&&r.result==TLK_R_OK&&!(r.flags&TLK_F_LOCKED)&&_unlocked)_unlocked();
 return YES;
}
@end

@implementation TIOLockMotion {NSUserDefaults *_defaults;double(^_clock)(void);double _acceptedAt;}
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults clock:(double(^)(void))clock{if((self=[super init])){_defaults=defaults;_clock=[clock copy];}return self;}
- (BOOL)wanted{return [_defaults boolForKey:@"stayUnlockedWorn"];}
- (void)setWanted:(BOOL)wanted{[_defaults setBool:wanted forKey:@"stayUnlockedWorn"];[_defaults setInteger:0 forKey:@"earlyDrops"];[_defaults setBool:NO forKey:@"offAfterDrops"];_acceptedAt=0;}
- (NSUInteger)earlyDrops{return (NSUInteger)MAX(0,[_defaults integerForKey:@"earlyDrops"]);}
- (BOOL)offAfterDrops{return [_defaults boolForKey:@"offAfterDrops"];}
- (void)motionAccepted{[self linkSurvived];_acceptedAt=_clock();}
- (void)linkSurvived{if(_acceptedAt>0&&_clock()-_acceptedAt>=TIOLockEarlyDropSeconds){[_defaults setInteger:0 forKey:@"earlyDrops"];_acceptedAt=0;}}
- (void)linkDropped{
 if(_acceptedAt<=0)return;
 double now=_clock();NSUInteger drops=now>=_acceptedAt&&now-_acceptedAt<TIOLockEarlyDropSeconds?self.earlyDrops+1:0;_acceptedAt=0;
 [_defaults setInteger:(NSInteger)drops forKey:@"earlyDrops"];
 if(drops>=2&&self.wanted){[_defaults setBool:NO forKey:@"stayUnlockedWorn"];[_defaults setBool:YES forKey:@"offAfterDrops"];[_defaults setInteger:0 forKey:@"earlyDrops"];}
}
@end

@implementation TIOLockFlashWatch {NSMutableDictionary<NSString *,NSNumber *> *_lost;}
- (void)linkLost:(NSString *)pair started:(BOOL)started pieces:(NSUInteger)pieces{
 if(![pair isKindOfClass:NSString.class]||!pair.length||!started)return;
 if(!_lost)_lost=[NSMutableDictionary new];_lost[[pair copy]]=@(pieces);
}
- (BOOL)blocks:(NSString *)pair started:(BOOL)started pieces:(NSUInteger)pieces version:(NSString *)version{
 if(!started)return NO;
 NSNumber *at=[pair isKindOfClass:NSString.class]?_lost[pair]:nil;if(!at)return YES;
 if(at.unsignedIntegerValue!=pieces){[_lost removeObjectForKey:pair];return YES;}
 return ![version isKindOfClass:NSString.class]||!version.length;
}
@end

static BOOL Retryable(unsigned result){return result==TIOLockResultNotSent||result==TIOLockResultNoReply||result==TLK_R_BLOCKED||result==TLK_R_UNAVAILABLE||result==TLK_R_SESSION;}
@implementation TIOLockArming {TIOGlassesLockLink *_link;TIOLockMotion *_motion;NSString *(^_peer)(void);BOOL(^_open)(void);void(^_later)(double,dispatch_block_t);NSUInteger _epoch,_retries;}
- (instancetype)initWithLink:(TIOGlassesLockLink *)link motion:(TIOLockMotion *)motion peer:(NSString *(^)(void))peer open:(BOOL(^)(void))open later:(void(^)(double,dispatch_block_t))later{
 if((self=[super init])){_link=link;_motion=motion;_peer=[peer copy];_open=[open copy];_later=[later copy];}return self;
}
- (NSUInteger)retries{return _retries;}
- (void)arm{_retries=0;_epoch++;[self attempt];}
- (void)retry{
 if(_retries>=TIOLockArmRetries)return;_retries++;NSUInteger mine=++_epoch;__weak typeof(self) weak=self;
 _later(TIOLockArmRetrySeconds,^{typeof(self) s=weak;if(s&&s->_epoch==mine)[s attempt];});
}
- (void)attempt{
 if(!_motion.wanted||!_open())return;
 if(_link.busy){[self retry];return;}
 __weak typeof(self) weak=self;TIOGlassesLockLink *link=_link;
 [link query:^{typeof(self) s=weak;if(!s)return;
  if(link.lastOp!=TLK_OP_QUERY||link.lastResult!=TLK_R_OK){if(Retryable(link.lastResult))[s retry];return;}
  TIOLockModel m=link.model;if(!s->_motion.wanted||!m.lockOn||!m.motionSupported||m.motionOn)return;
  [s motionOn];
 }];
}
- (void)motionOn{
 if(!_open())return;
 __weak typeof(self) weak=self;TIOGlassesLockLink *link=_link;TIOLockMotion *motion=_motion;
 [link motionOn:^{typeof(self) s=weak;if(!s)return;
  if(link.lastOp==TLK_OP_MOTION_ON&&link.lastResult==TLK_R_OK){
   /* The early-drop rule, as the page's own MOTION_ON counts it. */
   [motion motionAccepted];NSString *peer=s->_peer();
   s->_later(TIOLockEarlyDropSeconds+1,^{typeof(self) t=weak;if(t&&[t->_peer() isEqual:peer])[motion linkSurvived];});
   return;
  }
  if(Retryable(link.lastResult))[s retry];
 }];
}
@end
