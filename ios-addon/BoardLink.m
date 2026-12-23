#import "BoardLink.h"
#include "board/tb_cfg.h"
#include <string.h>

/* What the glasses put above the length and the capacity in the answer to a QUERY. */
enum{GUARD_SET_ASIDE=1u<<16,GUARD_NOT_ON=1u<<17,GUARD_NOT_KNOWN=1u<<18};   /* b */
enum{GUARD_OFF=24,GUARD_COUNT=26,GUARD_CLEAN_OFF=28,GUARD_RETRIES=30};      /* c: two bits from each */
_Static_assert(GUARD_SET_ASIDE==TBG_REP_SUSPENDED&&GUARD_NOT_ON==TBG_REP_NOT_ON&&GUARD_NOT_KNOWN==TBG_REP_UNKNOWN,"the bits of the glasses' tbg_report");
_Static_assert(TBG_K<4&&TBG_OFF_ERROR<4&&TBG_CLEAN_OFF<4&&TBG_RETRIES<4,"two bits hold each number of the guard's record");
TIOBoardGuard TIOBoardGuardOf(uint32_t b,uint32_t c){
 TIOBoardGuard g={TIOBoardGuardNormal,(uint8_t)(c>>GUARD_OFF&3),(uint8_t)(c>>GUARD_COUNT&3),(uint8_t)(c>>GUARD_CLEAN_OFF&3),(uint8_t)(c>>GUARD_RETRIES&3)};
 if(b&GUARD_NOT_KNOWN)g.state=TIOBoardGuardNotKnown;
 else if(b&GUARD_NOT_ON)g.state=g.off?TIOBoardGuardOff:TIOBoardGuardBackNextStart;
 else if((b&GUARD_SET_ASIDE)&&(b&0xffff))g.state=TIOBoardGuardSetAside;
 return g;
}
/* The packet of a reply, nil for every other message. */
static NSData *Reply(NSDictionary *e){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"] isEqual:@"messageReceived"])return nil;
 NSDictionary *m=e[@"message"];
 if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@15]||![m[@"deviceId"] isKindOfClass:NSString.class]||![m[@"payload"] isKindOfClass:NSData.class])return nil;
 NSData *d=m[@"payload"];uint8_t raw[TB_CFG_RAW_MAX];size_t n=tb_cfg_unwrap(d.bytes,d.length,raw,sizeof raw,true);TBCfgPacket q;
 return n&&tb_cfg_decode(raw,n,&q,true)?[NSData dataWithBytes:raw length:n]:nil;
}
BOOL TIOBoardIsReply(NSDictionary *event){return Reply(event)!=nil;}
static BOOL Same(NSData *a,NSData *b){return tio_board_same(a.bytes,a.length,b.bytes,b.length);}

enum{TokenLife=110};   /* seconds, like the next line */
static const double AnswerTime=3,SaveTime=5,StoreWait=10;
_Static_assert(TokenLife*1000u<TB_CFG_TOKEN_MS,"the phone gives a token up before the glasses do");

@implementation TIOBoardLink{
 NSString *(^_peer)(void);BOOL(^_allowed)(void),(^_can)(void),(^_send)(NSData *);double(^_clock)(void);TIOBoardDraft *_drafts;
 NSString *_pair;             /* the glasses whose draft is open and that the state below is about; nil: none seen yet */
 /* one press */
 BOOL _busy;TIOBoardWork _work;TIOBoardPhase _phase;TIOBoardOutcome _outcome;TIOBoardQuestion _question;
 BOOL _again;                 /* the same layout is wanted once more */
 BOOL _replace;               /* the user said yes to replacing the unreadable layout of _askedGeneration */
 BOOL _restarted,_waited;     /* each only once */
 BOOL _committed;             /* this press's COMMIT or RESET went out and its outcome is being asked for */
 BOOL _left;                  /* the app went to the background meanwhile */
 NSUInteger _step,_steps;unsigned _result,_code;size_t _offset;TIOBoardGuard _guard;TIOBoardSong _song;
 uint32_t _askedGeneration;NSData *_askedBase;   /* what a question was about */
 /* the packet that is out */
 NSData *_wire,*_early;TBCfgPacket _out;BOOL _sending,_repeated;double _deadline,_waitUntil;
 /* the last QUERY's answer */
 uint32_t _token,_generation;size_t _length,_cap;unsigned _version;double _tokenAt;
 NSMutableData *_read;NSData *_bytes;size_t _sent;BOOL _resumed;   /* a layout coming in; one going out */
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed can:(BOOL(^)(void))can clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send drafts:(TIOBoardDraft *)drafts{
 if((self=[super init])){
  _peer=[peer copy];_allowed=[allowed copy];_can=[can copy];_clock=[clock copy];_send=[send copy];_drafts=drafts;
  NSString *now=_peer();if(now.length){_pair=[now copy];[_drafts usePair:_pair];}
 }return self;
}
- (BOOL)busy{return _busy;}
- (BOOL)canCancel{return _busy&&_work==TIOBoardWorkSend&&_phase==TIOBoardPhaseSending;}
- (NSUInteger)step{return _step;}
- (NSUInteger)steps{return _steps;}
- (TIOBoardWork)work{return _work;}
- (TIOBoardPhase)phase{return _phase;}
- (unsigned)result{return _result;}
- (unsigned)code{return _code;}
- (size_t)offset{return _offset;}
- (TIOBoardGuard)guard{return _guard;}
- (TIOBoardSong)song{return _song;}
/* A question is open for as long as it still stands: the draft store answers it, a changed draft or a good reading ends it. */
- (TIOBoardQuestion)question{
 BOOL open=NO;
 if(!_busy)switch(_question){
  case TIOBoardQuestionNone:break;
  case TIOBoardQuestionTwoLayouts:open=_drafts.generation==_askedGeneration&&(_drafts.base==_askedBase||[_drafts.base isEqual:_askedBase]);break;
  case TIOBoardQuestionForeign:open=_drafts.foreign;break;
  case TIOBoardQuestionSameAgain:open=_guard.state==TIOBoardGuardSetAside&&!_drafts.differs&&_outcome!=TIOBoardOutcomeNotInUse;break;
 }
 return open?_question:TIOBoardQuestionNone;
}
- (TIOBoardOutcome)outcome{return _outcome==TIOBoardOutcomeChangedOnGlasses&&self.question==TIOBoardQuestionNone?TIOBoardOutcomeNone:_outcome;}
- (void)tell{if(_changed)_changed();}

/* ---- starting and ending ---- */
/* NO: other glasses than the ones the state and the open draft were about; both are the new pair's now. A pair that is out of range
 * is not another pair. */
- (BOOL)samePair{
 NSString *now=_peer();if(!now.length||[now isEqual:_pair])return YES;
 if(_busy)[self finish:TIOBoardOutcomeLinkLost];
 _pair=[now copy];[_drafts usePair:_pair];
 _work=TIOBoardWorkNone;_outcome=TIOBoardOutcomeNone;_question=TIOBoardQuestionNone;_guard=(TIOBoardGuard){0};_song=TIOBoardSongNotKnown;_result=_code=0;_offset=_step=_steps=0;return NO;
}
/* Why nothing can go out now; None: it can. */
- (TIOBoardOutcome)obstacle{
 NSString *now=_peer();if(!now.length||![now isEqual:_pair])return TIOBoardOutcomeLinkLost;
 return !_can()?TIOBoardOutcomeNeedsFirmware:!_allowed()?TIOBoardOutcomeAppLeft:TIOBoardOutcomeNone;
}
- (BOOL)start:(TIOBoardWork)work{
 TIOBoardWork was=_work;TIOBoardOutcome ended=_outcome;
 _busy=YES;_work=work;_phase=work==TIOBoardWorkRead?TIOBoardPhaseReading:work==TIOBoardWorkSend?TIOBoardPhaseSending:TIOBoardPhaseChecking;
 _outcome=TIOBoardOutcomeNone;_restarted=_waited=_committed=_left=NO;_result=_code=0;_offset=0;_step=1;
 [self query];if(_busy){[self tell];return YES;}
 _work=was;_outcome=ended;return NO;
}
/* Every end comes through here. A COMMIT or RESET that is still open makes it Unknown, whatever went wrong while asking about it. */
- (void)finish:(TIOBoardOutcome)outcome{
 _busy=NO;_phase=TIOBoardPhaseIdle;_wire=_early=nil;_read=nil;_bytes=nil;_token=0;_waitUntil=0;
 _outcome=_drafts.pending&&outcome!=TIOBoardOutcomeNotReady?TIOBoardOutcomeUnknown:outcome;
}
- (BOOL)read{
 if(_busy)return NO;[self samePair];if([self obstacle])return NO;
 _again=_replace=NO;return [self start:TIOBoardWorkRead];
}
- (BOOL)sendDraft:(BOOL)confirmed{
 if(_busy)return NO;if(![self samePair]){[self tell];return NO;}if([self obstacle])return NO;
 TIOBoardQuestion open=self.question;if(open==TIOBoardQuestionTwoLayouts||(open&&!confirmed))return NO;
 unsigned code=0;size_t off=0;NSData *d=[_drafts nextSend:&code offset:&off];
 if(!d){_work=TIOBoardWorkSend;_outcome=TIOBoardOutcomePhoneFault;_code=code;_offset=off;[self tell];return NO;}
 _again=_outcome==TIOBoardOutcomeNotInUse||open==TIOBoardQuestionSameAgain;_replace=open==TIOBoardQuestionForeign;
 if(!_again&&!_drafts.pending&&!_drafts.foreign&&_drafts.base&&!_drafts.differs){   /* nothing to send */
  if(_guard.state==TIOBoardGuardSetAside){_question=TIOBoardQuestionSameAgain;[self tell];}
  return NO;
 }
 _steps=(d.length+TB_CFG_DATA_MAX-1)/TB_CFG_DATA_MAX+2;return [self start:TIOBoardWorkSend];
}
- (BOOL)reset{
 if(_busy)return NO;if(![self samePair]){[self tell];return NO;}if([self obstacle])return NO;
 _again=_replace=NO;return [self start:TIOBoardWorkReset];
}
- (void)cancel{
 if(!self.canCancel)return;
 if([self samePair]){[self abort];[self finish:TIOBoardOutcomeCancelled];}
 [self tell];
}
- (void)leave{
 if(!_busy)return;
 if(_wire&&(_out.op==TB_OP_COMMIT||_out.op==TB_OP_RESET)){_left=YES;return;}   /* its answer may still come */
 [self finish:TIOBoardOutcomeAppLeft];[self tell];
}

/* ---- packets ---- */
- (NSData *)wire:(const TBCfgPacket *)q{
 uint8_t raw[TB_CFG_RAW_MAX],wire[TB_CFG_WIRE_MAX];size_t n=tb_cfg_packet(raw,sizeof raw,q,false),w=n?tb_cfg_wrap(wire,sizeof wire,raw,n,false):0;
 return w?[NSData dataWithBytes:wire length:w]:nil;
}
- (void)transmit{
 _early=nil;_deadline=_clock()+(_out.op==TB_OP_COMMIT||_out.op==TB_OP_RESET?SaveTime:AnswerTime);
 _sending=YES;BOOL ok=_send(_wire);_sending=NO;   /* an answer that comes within this call waits for the next tick */
 if(!ok)[self finish:TIOBoardOutcomePhoneFault];
}
/* seq is set by the caller for a QUERY, else the next number. */
- (void)put:(unsigned)op a:(uint32_t)a b:(uint32_t)b c:(uint32_t)c data:(NSData *)data{
 TIOBoardOutcome not=[self obstacle];if(not){[self finish:not];return;}
 _out=(TBCfgPacket){.op=(uint8_t)op,.sid=op==TB_OP_QUERY?0:_token,.seq=op==TB_OP_QUERY?_out.seq:tb_cfg_gen_next(_out.seq),.a=a,.b=b,.c=c,.data=data.bytes,.length=data.length};
 _wire=[self wire:&_out];_out.data=NULL;
 if(!_wire){[self finish:TIOBoardOutcomePhoneFault];return;}
 if(op!=TB_OP_QUERY)_repeated=NO;
 [self transmit];
}
- (void)abort{
 if(!_token||[self obstacle])return;
 TBCfgPacket q={.op=TB_OP_ABORT,.sid=_token,.seq=tb_cfg_gen_next(_out.seq)};_send([self wire:&q]);
}
/* A new token, from the start. */
- (void)query{_token=0;_read=nil;_bytes=nil;_repeated=NO;_resumed=NO;if(_drafts.pending)_phase=TIOBoardPhaseChecking;[self ask];}
/* Each QUERY makes a new token, so a late answer to the first of two must not count: a new number each time. */
- (void)ask{
 if(_left){[self finish:TIOBoardOutcomeAppLeft];return;}
 uint32_t old=_out.seq;do{_out.seq=arc4random();}while(!_out.seq||_out.seq==old);
 [self put:TB_OP_QUERY a:0 b:0 c:_drafts.client data:nil];
}
- (void)restartOr:(TIOBoardOutcome)outcome{if(_restarted)[self finish:outcome];else{_restarted=YES;_wire=nil;[self query];}}
- (BOOL)tokenOld{return _clock()-_tokenAt>=TokenLife;}
/* The outcome of this press's COMMIT or RESET is not known: the glasses' counter and layout tell. */
- (void)settle{
 _wire=nil;_phase=TIOBoardPhaseChecking;if(_left){[self finish:TIOBoardOutcomeUnknown];return;}
 _committed=YES;_restarted=_waited=NO;[self query];
}

/* ---- the course of a press, after a good QUERY ---- */
- (void)proceed{
 NSDictionary *open=_drafts.pending;
 if(open){[self settle:open];return;}
 if(_work==TIOBoardWorkRead||_committed){if(_work==TIOBoardWorkRead)_phase=TIOBoardPhaseReading;[self compare];return;}
 if(_work==TIOBoardWorkReset){if(_guard.state==TIOBoardGuardNotKnown)[self finish:TIOBoardOutcomeNotReady];else [self commit:TB_OP_RESET];return;}
 _phase=TIOBoardPhaseSending;
 if(_version<TB_REC_VERSION||_cap<[_drafts nextSend:NULL offset:NULL].length){[self finish:TIOBoardOutcomeNeedsFirmware];return;}
 if(_guard.state==TIOBoardGuardNotKnown){[self finish:TIOBoardOutcomeNotReady];return;}
 if(_guard.state==TIOBoardGuardOff||_guard.state==TIOBoardGuardBackNextStart){[self finish:TIOBoardOutcomeBoardOff];return;}
 BOOL known=_drafts.base&&!_drafts.foreign&&_drafts.generation==_generation&&_drafts.base.length==_length;
 if(known||(_replace&&_askedGeneration==_generation))[self begin];else [self compare];
}
/* A COMMIT or RESET whose outcome nobody told: `open`. */
- (void)settle:(NSDictionary *)open{
 BOOL reset=[open[@"kind"] isEqual:@"reset"];NSData *bytes=open[@"bytes"];
 if([open[@"before"] unsignedIntValue]==_generation){[_drafts endPending];[self settled:TIOBoardOutcomeNotSaved];return;}   /* and a late copy of it finds its token gone */
 if(_guard.state==TIOBoardGuardNotKnown){[self finish:TIOBoardOutcomeNotReady];return;}
 if(reset&&!_length){
  if(_guard.off){[_drafts endPending];[_drafts met:NSData.data generation:_generation];[self settled:TIOBoardOutcomeFailed];}   /* the guard's own record was not stored */
  else{[self wasReset:open];[self settled:TIOBoardOutcomeResetDone];}
  return;
 }
 if(!reset&&_length==bytes.length){
  if(_read.length<_length){[self get];return;}
  if([_read isEqual:bytes]){   /* its own number too: it is this send */
   [_drafts saved:bytes generation:_generation];
   [self settled:_guard.state==TIOBoardGuardSetAside?TIOBoardOutcomeNotInUse:TIOBoardOutcomeSaved];return;
  }
 }
 [_drafts endPending];[self settled:TIOBoardOutcomeNone];   /* somebody else has changed it since */
}
- (void)settled:(TIOBoardOutcome)outcome{
 if(outcome&&(_committed||_work==TIOBoardWorkRead||(_work==TIOBoardWorkReset&&outcome==TIOBoardOutcomeResetDone)||(_work==TIOBoardWorkSend&&outcome==TIOBoardOutcomeSaved&&!_drafts.differs))){[self finish:outcome];return;}
 if(outcome==TIOBoardOutcomeNotInUse)_again=YES;
 [self proceed];
}
/* A confirmed reset takes the draft along, but not one that is being sent, nor changes made since a reset that is found out about only now. */
- (void)wasReset:(NSDictionary *)open{
 NSData *then=open[@"bytes"],*now=[_drafts nextSend:NULL offset:NULL];
 if(_work==TIOBoardWorkReset||(_work==TIOBoardWorkRead&&now&&Same(then,now))){[_drafts resetTo:_generation];return;}
 [_drafts endPending];[_drafts met:NSData.data generation:_generation];
}
/* The glasses' layout against the draft. */
- (void)compare{
 if(_length&&_length<=TB_CFG_CAP&&_read.length<_length){[self get];return;}
 TIOBoardLayout before=_drafts.draft;TIOBoardMet met=[_drafts met:_length>TB_CFG_CAP?nil:_length?_read:NSData.data generation:_generation];TIOBoardLayout after=_drafts.draft;
 if(_drafts.foreign){_question=TIOBoardQuestionForeign;_askedGeneration=_generation;[self finish:TIOBoardOutcomeForeign];return;}
 if(met==TIOBoardMetAsk){
  _question=TIOBoardQuestionTwoLayouts;_askedGeneration=_drafts.generation;_askedBase=_drafts.base;
  [self finish:_work==TIOBoardWorkRead?TIOBoardOutcomeNone:TIOBoardOutcomeChangedOnGlasses];return;
 }
 if(_work==TIOBoardWorkRead)[self finish:TIOBoardOutcomeNone];
 else if(_committed&&_work==TIOBoardWorkSend&&!_drafts.differs)   /* somebody else stored the same layout since: the glasses hold what was sent */
  [self finish:!_length?TIOBoardOutcomeNone:_guard.state==TIOBoardGuardSetAside?TIOBoardOutcomeNotInUse:TIOBoardOutcomeSaved];
 else if(_committed)[self finish:TIOBoardOutcomeNotSaved];
 else if(memcmp(&before,&after,sizeof before))[self finish:TIOBoardOutcomeNone];   /* nothing here was unsent: the glasses' layout was taken */
 else [self begin];
}
- (void)get{if([self tokenOld]){[self restartOr:TIOBoardOutcomeFailed];return;}if(!_read)_read=[NSMutableData new];[self put:TB_OP_GET a:(uint32_t)_read.length b:0 c:0 data:nil];}
- (void)begin{
 if(!_again&&!_replace&&!_drafts.differs){   /* the glasses hold it already */
  if(_guard.state!=TIOBoardGuardSetAside){[self finish:_length?TIOBoardOutcomeSaved:TIOBoardOutcomeNone];return;}
  _question=TIOBoardQuestionSameAgain;[self finish:TIOBoardOutcomeNone];return;
 }
 _bytes=[_drafts nextSend:&_code offset:&_offset];if(!_bytes){[self finish:TIOBoardOutcomePhoneFault];return;}
 if([self tokenOld]){[self restartOr:TIOBoardOutcomeFailed];return;}
 _sent=0;[self put:TB_OP_BEGIN a:(uint32_t)_bytes.length b:tb_cfg_crc32(_bytes.bytes,_bytes.length) c:_generation data:nil];
}
- (void)chunk{
 if([self tokenOld]){[self restartOr:TIOBoardOutcomeFailed];return;}
 if(_sent==_bytes.length){[self commit:TB_OP_COMMIT];return;}
 _step=2+_sent/TB_CFG_DATA_MAX;
 [self put:TB_OP_CHUNK a:(uint32_t)_sent b:0 c:0 data:[_bytes subdataWithRange:NSMakeRange(_sent,MIN(_bytes.length-_sent,(NSUInteger)TB_CFG_DATA_MAX))]];
}
/* What is about to go out is written down first: without that, nobody could find out later what became of it. */
- (void)commit:(unsigned)op{
 TIOBoardOutcome not=[self obstacle];if(not){[self finish:not];return;}
 BOOL reset=op==TB_OP_RESET;NSData *bytes=reset?[_drafts nextSend:NULL offset:NULL]:_bytes;
 if(![_drafts beginPending:reset?@"reset":@"send" bytes:bytes before:_generation]){if(!reset)[self abort];[self finish:TIOBoardOutcomePhoneFault];return;}
 _phase=TIOBoardPhaseChecking;_step=_steps;
 if(reset)[self put:op a:0 b:0 c:_generation data:nil];else [self put:op a:(uint32_t)bytes.length b:tb_cfg_crc32(bytes.bytes,bytes.length) c:0 data:nil];
}
/* The glasses did not store what went out. */
- (void)refused:(TIOBoardOutcome)outcome{[_drafts endPending];[self finish:outcome];}

/* ---- answers ---- */
- (void)take:(const TBCfgPacket *)q{
 _wire=nil;_result=q->result;BOOL ok=q->result==TB_R_OK;
 switch(q->op){
  case TB_OP_QUERY:{
   if(ok){
    _token=q->sid;_tokenAt=_clock();_generation=q->a;_length=q->b&0xffff;_cap=q->c&0xffff;_version=q->c>>16&0xff;_guard=TIOBoardGuardOf(q->b,q->c);
    _song=q->b&TB_CFG_SONG?TIOBoardSongYes:TIOBoardSongNo;
    [self proceed];
   }else if(q->result==TB_R_STORAGE&&!_waited){_waited=YES;_waitUntil=_clock()+StoreWait;}
   else [self finish:q->result==TB_R_STORAGE?TIOBoardOutcomeStorage:q->result==TB_R_BUSY?TIOBoardOutcomeBusy:q->result==TB_R_BLOCKED?TIOBoardOutcomeBlocked:q->result==TB_R_INVALID?TIOBoardOutcomePhoneFault:TIOBoardOutcomeFailed];
   return;}
  case TB_OP_GET:{
   size_t rest=_length-_read.length;
   if(ok&&(q->b&0xffff)==_length&&q->length==MIN(rest,(size_t)TB_CFG_DATA_MAX)){[_read appendBytes:q->data length:q->length];if(_read.length<_length)[self get];else [self proceed];}
   else if(ok||q->result==TB_R_INVALID||q->result==TB_R_SESSION)[self restartOr:TIOBoardOutcomeFailed];   /* another layout than the QUERY was about */
   else [self finish:q->result==TB_R_BLOCKED?TIOBoardOutcomeBlocked:q->result==TB_R_STORAGE?TIOBoardOutcomeStorage:TIOBoardOutcomeFailed];
   return;}
  case TB_OP_BEGIN:
  case TB_OP_CHUNK:{
   size_t next=q->op==TB_OP_CHUNK?_sent+_out.length:0;
   if(ok&&q->a==(q->op==TB_OP_CHUNK?next:_bytes.length)){_sent=next;[self chunk];return;}
   if(q->op==TB_OP_CHUNK&&q->result==TB_R_ORDER&&q->a&&q->a<=_bytes.length&&!_resumed){_resumed=YES;_sent=q->a;[self chunk];return;}
   if(ok||q->result==TB_R_ORDER||q->result==TB_R_CRC)[self restartOr:TIOBoardOutcomeDamaged];
   else if(q->result==TB_R_SESSION)[self restartOr:TIOBoardOutcomeFailed];
   else [self finish:q->result==TB_R_BLOCKED?(q->a==1?TIOBoardOutcomeBoardOff:TIOBoardOutcomeBlocked):q->result==TB_R_STORAGE?TIOBoardOutcomeStorage:q->result==TB_R_INVALID?TIOBoardOutcomePhoneFault:TIOBoardOutcomeFailed];
   return;}
  case TB_OP_COMMIT:[self takeCommit:q];return;
  case TB_OP_RESET:[self takeReset:q];return;
 }
}
- (void)takeCommit:(const TBCfgPacket *)q{
 switch(q->result){
  case TB_R_OK:
   if(q->a!=tb_cfg_gen_next(_generation)){[self settle];return;}
   [_drafts saved:_bytes generation:q->a];if(_guard.state==TIOBoardGuardSetAside)_guard.state=TIOBoardGuardNormal;
   [self finish:TIOBoardOutcomeSaved];return;
  /* Only given when nothing was stored, also to a second copy. */
  case TB_R_RECORD:_code=q->a;_offset=q->b;[self refused:TIOBoardOutcomeRefused];return;
  case TB_R_CRC:[_drafts endPending];[self restartOr:TIOBoardOutcomeDamaged];return;
  case TB_R_BLOCKED:if(q->a==1&&!_repeated){[self refused:TIOBoardOutcomeBoardOff];return;}break;
 }
 /* The first copy may have been stored although the second one is refused: the gate, the board's state (the glasses may have started
  * again), the token and the storage are looked at before a copy is recognised. */
 if(_repeated||(q->result==TB_R_STORAGE&&q->b!=0&&q->b!=2)){[self settle];return;}
 switch(q->result){
  case TB_R_BLOCKED:[self refused:TIOBoardOutcomeBlocked];return;
  case TB_R_STORAGE:
   if(!q->b){[self refused:TIOBoardOutcomeStorage];return;}
   [_drafts saved:_bytes generation:q->a];[self finish:TIOBoardOutcomeNotInUse];return;   /* stored, but the guard's record was not */
  case TB_R_SESSION:[_drafts endPending];[self restartOr:TIOBoardOutcomeFailed];return;
  case TB_R_ORDER:[_drafts endPending];[self restartOr:TIOBoardOutcomeDamaged];return;
  default:[self refused:q->result==TB_R_INVALID?TIOBoardOutcomePhoneFault:TIOBoardOutcomeFailed];return;
 }
}
- (void)takeReset:(const TBCfgPacket *)q{
 if((q->result==TB_R_OK||(q->result==TB_R_STORAGE&&q->b==2))&&_guard.state==TIOBoardGuardSetAside)_guard.state=TIOBoardGuardNormal;   /* no layout is left to set aside */
 if(q->result==TB_R_OK){
  _generation=q->a;[self wasReset:_drafts.pending];
  if(_guard.state==TIOBoardGuardOff){_guard.state=TIOBoardGuardBackNextStart;_guard.off=_guard.cleanOff=0;_guard.count=TBG_K-1;}   /* one try at the next start */
  [self finish:TIOBoardOutcomeResetDone];
 }else if(q->result==TB_R_STORAGE&&q->b==2){   /* the layout is gone, but the guard's record was not stored */
  [_drafts endPending];[_drafts met:NSData.data generation:q->a];[self finish:TIOBoardOutcomeFailed];
 }else if(q->result==TB_R_STORAGE&&q->b)[self settle];
 else if(q->result==TB_R_SESSION){[_drafts endPending];[self restartOr:TIOBoardOutcomeFailed];}
 else [self refused:q->result==TB_R_STORAGE?TIOBoardOutcomeStorage:q->result==TB_R_BLOCKED?(q->a==1?TIOBoardOutcomeBoardOff:TIOBoardOutcomeBlocked):q->result==TB_R_INVALID?TIOBoardOutcomePhoneFault:TIOBoardOutcomeFailed];
}
- (void)silence{
 if(_left){[self finish:TIOBoardOutcomeUnknown];return;}
 if(_out.op==TB_OP_RESET||(_out.op==TB_OP_COMMIT&&(_repeated||[self tokenOld]))){[self settle];return;}   /* a second RESET would not be recognised */
 if(_repeated){[self finish:TIOBoardOutcomeNoAnswer];return;}
 _repeated=YES;if(_out.op==TB_OP_QUERY){[self ask];return;}
 TIOBoardOutcome not=[self obstacle];if(not)[self finish:not];else [self transmit];
}
- (void)tick{
 if(![self samePair]){[self tell];return;}
 if(!_busy)return;
 if(!_peer().length)[self finish:TIOBoardOutcomeLinkLost];
 else if(_early){TBCfgPacket q;NSData *raw=_early;_early=nil;if(tb_cfg_decode(raw.bytes,raw.length,&q,true))[self take:&q];}
 else if(_waitUntil){if(_clock()<_waitUntil)return;_waitUntil=0;_repeated=NO;[self ask];}
 else if(_clock()>=_deadline)[self silence];
 else return;
 [self tell];
}
- (BOOL)consume:(NSDictionary *)event{
 NSData *raw=Reply(event);if(!raw)return NO;
 TBCfgPacket q;if(!_busy||!_wire||_early||![event[@"message"][@"deviceId"] isEqual:_pair]||!tb_cfg_decode(raw.bytes,raw.length,&q,true))return YES;
 if(q.op!=_out.op||q.seq!=_out.seq||(q.op==TB_OP_QUERY?q.result==TB_R_OK&&!q.sid:q.sid!=_token))return YES;
 if(_sending){_early=raw;return YES;}
 [self take:&q];[self tell];return YES;
}
@end
