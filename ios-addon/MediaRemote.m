#import "MediaRemote.h"
#include "media_codec.h"
const double TIOMediaRemoteProbeSeconds=6,TIOMediaRemoteReplySeconds=6,TIOMediaRemoteLateSeconds=10;
BOOL TIOMediaRemoteDecodeReply(NSDictionary *e,TMRReply *out){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"payload"]isKindOfClass:NSData.class])return NO;
 NSData *wire=m[@"payload"];uint8_t raw[32];TMRReply r;
 if(!tms_uncarrier(wire.bytes,wire.length,raw,true)||!tmr_decode(raw,32,&r)||r.op!=TMQ_REMOTE)return NO;
 if(out)*out=r;return YES;
}
static BOOL Command(uint8_t c){return c==TMQ_RC_PLAY||c==TMQ_RC_PAUSE||c==TMQ_RC_NEXT||c==TMQ_RC_PREVIOUS||c==TIOMediaRemoteSkipForward||c==TIOMediaRemoteSkipBackward;}   // never Toggle
@implementation TIOMediaRemoteLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);double(^_clock)(void);void(^_after)(double,dispatch_block_t);BOOL(^_send)(NSData *);
 NSString *_peer;uint32_t _sequence;NSUInteger _epoch,_answers;
 TIOMediaRemoteSupport _support;uint8_t _flags,_live;uint16_t _supported;double _knownAt;
 uint32_t _probe;BOOL _probing;                                   // the link's newest probe; _probing: no answer and not timed out
 uint32_t _request,_lastRequest;uint8_t _command,_origin;         // _request: the command out (0 none); _lastRequest: the newest command
 BOOL _waitingLate;double _lateUntil;                             // after TMR_NO_ANSWER: out until TMR_LATE or _lateUntil
 NSDictionary *_last;
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock
                       after:(void(^)(double,dispatch_block_t))after send:(BOOL(^)(NSData *))send{
 if((self=[super init])){_peerNow=[peer copy];_allowed=[allowed copy];_clock=[clock copy];_after=[after copy];_send=[send copy];_sequence=arc4random();}
 return self;
}
- (void)notify{if(_changed)_changed();}
- (void)forget{
 // A command still out on a link that ends (a drop, another peer, an unlatch) is settled first: NoAnswer, since the glasses may
 // still have written it. Whoever shows it (the row's symbol, VoiceOver) rolls back instead of waiting for an answer that will
 // never count. A command waiting for TMR_LATE has had its NoAnswer already (the glasses' TMR_NO_ANSWER or the phone's own
 // time): it is only forgotten, so VoiceOver hears the one answer once.
 if(_lastRequest&&_request){_request=0;_waitingLate=NO;[self settle:TIOMediaRemoteNoAnswer result:-1 status:0xff late:NO];}
 _epoch++;_support=TIOMediaRemoteUnknown;_flags=_live=0;_supported=0;_knownAt=0;_probe=0;_probing=NO;
 _request=_lastRequest=0;_waitingLate=NO;_last=nil;
}
- (void)refresh{
 NSAssert(NSThread.isMainThread,@"main only");
 NSString *peer=_peerNow();if(!peer.length)peer=nil;
 if(!(_peer==peer||[_peer isEqual:peer])){_peer=[peer copy];[self forget];[self notify];}
 if(_waitingLate&&_clock()>=_lateUntil){_waitingLate=NO;[self notify];}   // TMR_LATE may never come (a disconnect, a newer post)
}
- (void)reset{[self refresh];[self forget];[self notify];}
- (TIOMediaRemoteSupport)support{[self refresh];return _support;}
- (uint8_t)flags{[self refresh];return _flags;}
- (uint8_t)live{[self refresh];return _live;}
- (uint16_t)supported{[self refresh];return _supported;}
- (BOOL)busy{[self refresh];return _request||_waitingLate;}
- (NSDictionary *)last{[self refresh];return _last;}
- (NSUInteger)answers{return _answers;}
- (BOOL)allows:(uint8_t)command{
 [self refresh];
 return command<=TMQ_RC_LAST&&!((_flags&TMR_RC_LIST)&&_supported&&!(_supported&(1u<<command)));
}
- (uint32_t)nextRequest{if(++_sequence==0)++_sequence;return _sequence;}
- (BOOL)transmit:(const TMQCommand *)q{
 uint8_t raw[32],wire[74];tmq_encode(raw,q);tms_carrier(wire,raw,false);
 return _send([NSData dataWithBytes:wire length:sizeof wire]);
}
- (BOOL)probe{
 [self refresh];
 if(_support!=TIOMediaRemoteUnknown||!_peer.length||_request||_waitingLate||!_allowed())return NO;
 return [self sendProbe];
}
- (BOOL)reprobe:(double)age{
 [self refresh];
 if((_support!=TIOMediaRemoteYes&&_support!=TIOMediaRemoteNo)||_probing||_request||_waitingLate||!_peer.length||_clock()-_knownAt<age||!_allowed())return NO;
 return [self sendProbe];
}
- (BOOL)sendProbe{
 TMQCommand q={.request=[self nextRequest],.op=TMQ_REMOTE,.command=TMQ_RC_PROBE,.origin=0};
 // Armed before the transport is called: a test or host can answer synchronously.
 _probe=q.request;_probing=YES;if(_support==TIOMediaRemoteUnknown)_support=TIOMediaRemoteAsking;NSUInteger epoch=_epoch;
 BOOL sent=[self transmit:&q];
 if(_epoch!=epoch)return sent;
 if(!sent){if(_probe==q.request){_probing=NO;if(_support==TIOMediaRemoteAsking)_support=TIOMediaRemoteUnknown;}[self notify];return NO;}
 [self notify];
 __weak typeof(self) weak=self;uint32_t probe=q.request;
 _after(TIOMediaRemoteProbeSeconds,^{
  typeof(self) s=weak;if(!s||s->_epoch!=epoch||s->_probe!=probe||!s->_probing)return;
  s->_probing=NO;s->_knownAt=s->_clock();
  if(s->_support==TIOMediaRemoteAsking){s->_support=TIOMediaRemoteNo;[s notify];}   // silent glasses: no controls, never an error
 });
 return YES;
}
- (void)settle:(TIOMediaRemoteOutcome)outcome result:(int)result status:(uint8_t)status late:(BOOL)late{
 _last=@{@"command":@(_command),@"origin":@(_origin),@"request":@(_lastRequest),@"outcome":@(outcome),@"result":@(result),@"status":@(status),
         @"late":@(late),@"at":@(_clock())};
 [self notify];if(_answered)_answered(_last);
}
- (BOOL)send:(uint8_t)command origin:(uint8_t)origin{
 [self refresh];
 if(!Command(command)||(origin!=TMQ_FROM_PHONE&&origin!=TMQ_FROM_LENS))return NO;
 if(_support!=TIOMediaRemoteYes||!_peer.length||_request||_waitingLate||!_allowed())return NO;
 TMQCommand q={.request=[self nextRequest],.op=TMQ_REMOTE,.command=command,.origin=origin};
 // A newer command ends what the glasses still owe the last one: its late reply no longer counts, and a probe still out no longer
 // times out (its answer, if it comes, still says the glasses take op 3).
 _probing=NO;_request=_lastRequest=q.request;_command=command;_origin=origin;NSUInteger epoch=++_epoch;
 _last=@{@"command":@(command),@"origin":@(origin),@"request":@(q.request),@"outcome":@(TIOMediaRemotePending),@"result":@-1,@"status":@0xff,@"late":@NO,@"at":@(_clock())};
 BOOL sent=[self transmit:&q];
 if(_epoch!=epoch||_request!=q.request)return sent;   // answered synchronously, or reset by the transport
 if(!sent){_request=0;[self settle:TIOMediaRemoteNotSent result:-1 status:0xff late:NO];return NO;}
 [self notify];
 __weak typeof(self) weak=self;uint32_t request=q.request;
 _after(TIOMediaRemoteReplySeconds,^{
  typeof(self) s=weak;if(!s||s->_epoch!=epoch||s->_request!=request)return;
  s->_request=0;[s settle:TIOMediaRemoteNoAnswer result:-1 status:0xff late:NO];   // no word from the glasses: it may still act
 });
 return YES;
}
// After TMR_NO_ANSWER: the command is out until its TMR_LATE or TIOMediaRemoteLateSeconds (TMR_LATE may never come).
- (void)awaitLate{
 _waitingLate=YES;_lateUntil=_clock()+TIOMediaRemoteLateSeconds;
 __weak typeof(self) weak=self;NSUInteger epoch=_epoch;_after(TIOMediaRemoteLateSeconds,^{typeof(self) s=weak;if(s&&s->_epoch==epoch)[s refresh];});
}
static TIOMediaRemoteOutcome OutcomeOf(uint8_t result,uint8_t status){
 switch(result){
  case TMR_OK:return TIOMediaRemoteOK;
  case TMR_LATE:return status?TIOMediaRemoteFailed:TIOMediaRemoteOK;
  case TMR_WRITE_FAILED:return TIOMediaRemoteFailed;
  case TMR_UNSUPPORTED:return TIOMediaRemoteUnsupported;
  case TMR_BUSY:return TIOMediaRemoteBusy;
  case TMR_STALE:return TIOMediaRemoteStale;   // any status but TMR_STALE_OLDER, which consume: takes before this
  case TMR_NO_ANSWER:return TIOMediaRemoteNoAnswer;
  default:return TIOMediaRemoteNotReady;   // TMR_NOT_READY; ops 0-2's codes never answer op 3, and none of them claims a write
 }
}
- (BOOL)consume:(NSDictionary *)e{
 TMRReply r;if(!TIOMediaRemoteDecodeReply(e,&r))return NO;
 [self refresh];
 if(!_peer.length||![e[@"message"][@"deviceId"]isEqual:_peer])return YES;
 BOOL probe=_probe&&r.request==_probe&&r.command==TMQ_RC_PROBE&&!r.origin;
 BOOL command=_lastRequest&&r.request==_lastRequest&&r.command==_command&&r.origin==_origin;
 if(!probe&&!command)return YES;   // ours, not this link's newest
 // Any answer of ours says the glasses take op 3, with their current state.
 _answers++;_support=TIOMediaRemoteYes;_flags=r.flags;_live=r.live;_supported=r.supported;_knownAt=_clock();
 if(probe){_probing=NO;[self notify];return YES;}
 // "Not written again" (TMR_STALE, 0xfe) is about a repeat of this id, not about its first write: the command keeps its state, and
 // its TMR_LATE (or the phone's own time) still decides.
 if(r.result==TMR_STALE&&r.status==TMR_STALE_OLDER){[self notify];return YES;}
 TIOMediaRemoteOutcome outcome=OutcomeOf(r.result,r.status);
 if(_request==r.request){   // the first answer while the command is out
  _request=0;
  if(r.result==TMR_NO_ANSWER)[self awaitLate];
  [self settle:outcome result:r.result status:r.status late:r.result==TMR_LATE];
  return YES;
 }
 // After the phone's own time or after TMR_NO_ANSWER: the outcome the glasses learnt later. A copy of an answer already taken
 // (the glasses repeat their newest reply for a retry) changes nothing.
 if(_last&&[_last[@"result"] intValue]==r.result&&[_last[@"status"] intValue]==r.status)return YES;
 if(r.result==TMR_LATE)_waitingLate=NO;
 // The glasses' first answer came after the phone's own time and is TMR_NO_ANSWER: the write is still out on the glasses (they
 // answer BUSY until its outcome), so the command stays out here too, until TMR_LATE or TIOMediaRemoteLateSeconds.
 else if(r.result==TMR_NO_ANSWER&&!_waitingLate)[self awaitLate];
 [self settle:outcome result:r.result status:r.status late:YES];
 return YES;
}
@end
