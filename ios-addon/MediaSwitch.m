#import "MediaSwitch.h"
#include "media_codec.h"
static BOOL Reply(NSDictionary *e,TMRReply *out){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"deviceId"]length]||![m[@"payload"]isKindOfClass:NSData.class])return NO;
 NSData *wire=m[@"payload"];uint8_t raw[32];TMRReply reply;
 if(!tms_uncarrier(wire.bytes,wire.length,raw,true)||!tmr_decode(raw,32,&reply))return NO;
 if(out)*out=reply;return YES;
}
BOOL TIOMediaSwitchIsReply(NSDictionary *e){return Reply(e,NULL);}
BOOL TIOMediaSwitchDecodeReply(NSDictionary *e,TMRReply *reply){return Reply(e,reply);}
@implementation TIOMediaSwitchLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);double(^_clock)(void);BOOL(^_send)(NSData *);
 NSString *_peer,*_state;uint32_t _sequence,_request;NSUInteger _epoch;
 uint8_t _op,_target,_live;int _result;BOOL _known,_on,_pending,_pendingOn;double _sentAt;
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send{
 if((self=[super init])){_peerNow=[peer copy];_allowed=[allowed copy];_clock=[clock copy];_send=[send copy];_state=@"idle";_sequence=arc4random();_result=-1;}return self;
}
- (void)setState:(NSString *)state{if([_state isEqual:state])return;_state=state;if(_changed)_changed();}
- (void)finish:(NSString *)state{_request=0;_epoch++;[self setState:state];}
- (void)refresh{
 NSAssert(NSThread.isMainThread,@"main only");
 NSString *peer=_peerNow();if(!peer.length)peer=nil;
 if(!(_peer==peer||[_peer isEqual:peer])){_peer=[peer copy];_pending=NO;_known=NO;_on=NO;_live=TMR_LIVE_OFF;_result=-1;[self finish:@"idle"];if(_changed)_changed();}
 if(_request&&!_allowed()){_pending=NO;[self finish:@"idle"];return;}
 if(_request&&_clock()-_sentAt>=3){_pending=NO;[self finish:@"timeout"];}
}
- (BOOL)busy{[self refresh];return _request!=0;}
- (BOOL)known{[self refresh];return _known;}
- (BOOL)on{[self refresh];return _on;}
- (uint8_t)live{[self refresh];return _live;}
- (NSDictionary *)status{
 [self refresh];
 return @{@"state":_state,@"known":@(_known),@"on":@(_on),@"live":@(_live),@"result":@(_result),@"op":@(_op)};
}
- (void)cancel{[self refresh];_pending=NO;if(_request)[self finish:@"idle"];}
- (BOOL)transmit:(uint8_t)op on:(BOOL)on{
 if(++_sequence==0)++_sequence;
 TMQCommand q={_sequence,op,(uint8_t)(op==TMQ_SET&&on)};uint8_t raw[32],wire[74];tmq_encode(raw,&q);tms_carrier(wire,raw,false);
 _request=q.request;_op=op;_target=q.on;_sentAt=_clock();[self setState:@"sending"];NSUInteger epoch=++_epoch;
 // Arm the transaction before calling the transport: a test or host can reply synchronously.
 BOOL sent=_send([NSData dataWithBytes:wire length:sizeof wire]);
 if(_epoch!=epoch||!_request)return YES;
 if(!sent){_pending=NO;[self finish:@"failed"];return NO;}
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.05*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) strong=weak;if(strong&&strong->_epoch==epoch)[strong refresh];
 });
 return YES;
}
- (BOOL)query{[self refresh];if(_request||!_allowed()||!_peer.length)return NO;return [self transmit:TMQ_QUERY on:NO];}
- (void)setOn:(BOOL)on{
 [self refresh];if(!_allowed()||!_peer.length)return;
 if(_request){_pending=YES;_pendingOn=on;return;}
 [self transmit:TMQ_SET on:on];
}
- (BOOL)consume:(NSDictionary *)e{
 TMRReply r;if(!Reply(e,&r))return NO;
 [self refresh];if(!_request||![e[@"message"][@"deviceId"]isEqual:_peer]||r.request!=_request||r.op!=_op)return YES;
 _known=YES;_on=r.on!=0;_live=r.live;_result=r.result;
 NSString *state=r.result==TMR_OK?@"acked":r.result==TMR_BLOCKED?@"blocked":r.result==TMR_STORAGE?@"storage":r.result==TMR_INVALID?@"invalid":@"unavailable";
 if(r.result==TMR_OK&&_op==TMQ_SET&&r.on!=_target)state=@"failed";
 BOOL pending=_pending,want=_pendingOn;_pending=NO;
 [self finish:state];if(_changed)_changed();
 if(pending&&!(r.result==TMR_OK&&_on==want))[self setOn:want];
 return YES;
}
@end
