#import "FocusBridge.h"
#import "TIOLanguage.h"
#import "TIOGlassesFileTransport.h"
#import "ProtocolContext.h"
#import "focus.h"
#import <objc/message.h>
extern NSDictionary *TIOOTAFlashStatus(void) __attribute__((weak_import));
NSDictionary *TFDecodeReply(NSDictionary *e){if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return nil;NSDictionary *m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15])return nil;NSData *d=m[@"payload"];if(![d isKindOfClass:NSData.class]||d.length<7||d.length>512)return nil;const uint8_t *p=d.bytes;const uint8_t prefix[]={8,1,16,6,26};if(memcmp(p,prefix,5)||!(p[5]&128)||(p[6]&128)||d.length!=7+(p[5]&127)+(p[6]<<7))return nil;
 id j=[NSJSONSerialization JSONObjectWithData:[d subdataWithRange:NSMakeRange(7,d.length-7)] options:0 error:nil];if(![j isKindOfClass:NSDictionary.class]||![j[@"cmd"]isEqual:@"turbo_focus_v1"]||![j[@"payload"]isKindOfClass:NSDictionary.class])return nil;NSString *hex=j[@"payload"][@"data"];if(![hex isKindOfClass:NSString.class]||hex.length!=128)return nil;uint8_t raw[64];for(unsigned i=0;i<64;i++){unsigned v=0;for(unsigned k=0;k<2;k++){unichar c=[hex characterAtIndex:i*2+k];unsigned n=c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:16;if(n>15)return nil;v=v*16+n;}raw[i]=v;}
 if(memcmp(raw,"TFA1",4)||raw[4]!=1||raw[5]>TF_NO_SESSION||raw[6]>TF_STOPPED||(raw[7]&~3)||tf_u32(raw+60)!=tf_crc(raw,60))return nil;for(unsigned i=48;i<60;i++)if(raw[i])return nil;if(tf_u32(raw+20)>7200000||tf_u32(raw+24)>7200||tf_u32(raw+28)>2)return nil;
 return @{@"result":@(raw[5]),@"status":@(raw[6]),@"pending":@((raw[7]&1)!=0),@"peek":@((raw[7]&2)!=0),@"sid":@(tf_u32(raw+8)),@"seq":@(tf_u32(raw+12)),@"revision":@(tf_u32(raw+16)),@"remainingMS":@(tf_u32(raw+20)),@"duration":@(tf_u32(raw+24)),@"phase":@(tf_u32(raw+28)),@"completed":@(tf_u32(raw+32)),@"completion":@(tf_u32(raw+36)),@"requestSID":@(tf_u32(raw+40)),@"notified":@(tf_u32(raw+44))};
}
@implementation TFFocusBridge{
 TIOGlassesFileTransport *_transport;NSString *_peer,*_task,*_native,*_note;NSData *_packet;NSDictionary *_snapshot;NSMutableArray *_early;
 uint32_t _sequence,_requestSID,_op,_result,_pendingOp,_pendingSID;BOOL _submitted,_ack,_fileDone;NSTimeInterval _deadline,_received,_queried;NSTimer *_timer;
 unsigned _startSeconds,_startPhase;NSDate *_startTapped;NSString *_startNote;NSNumber *_startRevision;   // the start that waits for a fresh status (_pendingOp is TF_START); why the last one failed, and the revision the phone knew then
}
static TFFocusBridge *Made;   // set once the bridge exists
+ (instancetype)shared{static dispatch_once_t once;dispatch_once(&once,^{Made=[self new];});return Made;}
- (NSDictionary *)snapshot{return _snapshot;}
- (NSString *)note{return _note?:TIOText(@"眼镜独立计时 · 需要 TFP1 新固件");}
- (BOOL)busy{return _packet!=nil;}
- (BOOL)starting{return _pendingOp==TF_START;}
- (BOOL)asking{return _packet&&_op==TF_QUERY;}
- (NSString *)startNote{return _startNote;}
- (void)cancelStart{_startNote=nil;if(self.starting){_pendingOp=0;_note=TIOText(@"正在等待眼镜确认…");}}
/* The start goes out when the question's answer allows it (finish). The question's own 12 s limit runs in awake time only, and the app may sleep
 * in the background: the tap's age by the clock on the wall keeps a start from going out long after it. */
static const NSTimeInterval StartWait=12;
- (void)holdStart:(unsigned)seconds phase:(unsigned)phase{_pendingOp=TF_START;_pendingSID=0;_startSeconds=seconds;_startPhase=phase;_startTapped=NSDate.date;_note=TIOText(@"focus.start.asking");}
- (void)noteStart:(NSString *)why{_startNote=why;_startRevision=_snapshot[@"revision"];}
- (void)noStart:(NSString *)why{_note=why;[self noteStart:why];}
- (BOOL)round{unsigned s=[_snapshot[@"status"]unsignedIntValue];return s==TF_RUNNING||s==TF_PAUSED;}
/* After each status: why a start did not happen is old news once the glasses have a round or their timer has changed since. */
- (void)dropOldStartNote{BOOL round=self.round;NSString *running=TIOText(@"focus.start.running");
 if(!round&&[_note isEqual:running])_note=nil;
 if(!_startNote)return;NSNumber *revision=_snapshot[@"revision"];
 if(!round&&(!_startRevision||[_startRevision isEqual:revision])){_startRevision=revision;return;}
 if([_note isEqual:_startNote])_note=nil;
 _startNote=nil;
}
- (BOOL)ready{return _snapshot&&[_peer isEqual:TIOProtocolDevice()]&&NSProcessInfo.processInfo.systemUptime-_received<20;}
- (double)remaining{double left=[_snapshot[@"remainingMS"]doubleValue]/1000;if([_snapshot[@"status"]unsignedIntValue]==TF_RUNNING)left-=MAX(0,NSProcessInfo.processInfo.systemUptime-_received);return MAX(0,left);}
- (void)fail:(NSString *)reason{BOOL waited=self.starting,sent=_packet&&_op==TF_START;if(waited||sent)[self noteStart:TIOText(waited?@"focus.start.noAnswer":@"focus.start.unconfirmed")];_pendingOp=_pendingSID=0;_packet=nil;_task=_native=nil;_early=nil;_transport=nil;_snapshot=nil;_note=waited?_startNote:reason;/* Uncertain native spool ownership: do not unlink. */}
- (BOOL)setup{NSString *peer=TIOProtocolDevice();if(!peer.length){_note=TIOText(@"眼镜未连接；已开始的眼镜计时不受影响");return NO;}if(_transport&&[_peer isEqual:peer])return YES;
 _peer=[peer copy];_snapshot=nil;NSString *pinned=_peer;NSURL *root=[NSURL fileURLWithPath:[NSHomeDirectory()stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/FocusTFP1"]];
 _transport=[[TIOGlassesFileTransport alloc]initWithRoot:root device:_peer currentDevice:^{return TIOProtocolDevice();} call:^BOOL(NSString *method,NSDictionary *args,void(^done)(id)){if(![pinned isEqual:TIOProtocolDevice()])return NO;id plugin=TIOProtocolPlugin(TIOFeature_focus);Class cls=NSClassFromString(@"FlutterMethodCall");SEL make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");if(!plugin||![cls respondsToSelector:make]||![plugin respondsToSelector:handle])return NO;@try{id call=((id(*)(id,SEL,id,id))objc_msgSend)(cls,make,method,args);((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[done copy]);return YES;}@catch(NSException *e){return NO;}} fileName:@"turbo-focus.tfp" validator:^BOOL(NSData *d){TFCommand p;return tf_decode(d.bytes,d.length,&p);}];
 if(!_timer){__weak typeof(self) w=self;_timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){[w pump];}];[NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];}return YES;
}
- (void)query{[self perform:TF_QUERY seconds:0 phase:0];}
- (void)perform:(unsigned)op seconds:(unsigned)seconds phase:(unsigned)phase{NSAssert(NSThread.isMainThread,@"main only");
 if(op!=TF_QUERY&&!(op==TF_START&&self.starting))[self cancelStart];
 if(TIOOTAFlashStatus&&[TIOOTAFlashStatus()[@"stage"]unsignedIntegerValue]!=0){_pendingOp=_pendingSID=0;_note=TIOText(@"升级保护中，暂不发送番茄命令。请先等眼镜升级完成并回首页，再重新打开 App；也可在眼镜长按停止。");if(op==TF_START)[self noteStart:_note];return;}
 if(self.busy){
  if(op==TF_START&&self.starting){if(seconds!=_startSeconds||phase!=_startPhase)[self cancelStart];return;}   // a double tap is one start; two different ones are none
  if(op==TF_START&&_op==TF_QUERY&&!_pendingOp)[self holdStart:seconds phase:phase];
  else if(op==TF_STOP&&_op==TF_QUERY){_pendingOp=TF_STOP;_pendingSID=[_snapshot[@"sid"]unsignedIntValue];_note=TIOText(@"刷新后停止眼镜计时…");}
  else if(op!=TF_QUERY)_note=TIOText(@"上一条命令仍在确认，请稍后再操作");
  return;
 }
 if(![self setup]){if(op==TF_START)[self noteStart:_note];return;}
 if(op!=TF_QUERY&&!self.ready){
  /* STOP and START go on after a fresh query. A STOP's known session must match; a START needs glasses with no round running or
   * paused. A peer change or a failed query drops either. */
  if(op==TF_STOP){_pendingOp=TF_STOP;_pendingSID=[_snapshot[@"sid"]unsignedIntValue];}
  if(op==TF_START)[self holdStart:seconds phase:phase];
  [self query];if(self.busy&&op==TF_STOP)_note=TIOText(@"刷新后停止眼镜计时…");
  if(self.starting){if(self.busy)_note=TIOText(@"focus.start.asking");else{_pendingOp=0;[self noteStart:_note];}}   // the question could not go out: neither does the start
  return;
 }
 uint32_t sid=[_snapshot[@"sid"]unsignedIntValue];if(op==TF_START){uint64_t last=[NSUserDefaults.standardUserDefaults doubleForKey:@"TurboFocusLastSID"],fresh=MAX(MAX(last+1,(uint64_t)NSDate.date.timeIntervalSince1970),(uint64_t)sid+1);if(fresh>UINT32_MAX){_note=TIOText(@"会话编号已耗尽");return;}sid=(uint32_t)fresh;[NSUserDefaults.standardUserDefaults setDouble:sid forKey:@"TurboFocusLastSID"];}
 _sequence=MAX(_sequence,[NSUserDefaults.standardUserDefaults integerForKey:@"TurboFocusCommandSequence"]);
 if(_sequence==UINT32_MAX){_note=TIOText(@"控制序号已耗尽");return;}
 TFCommand c={.op=op,.sid=op==TF_QUERY?0:sid,.seq=++_sequence,.revision=op==TF_QUERY?0:[_snapshot[@"revision"]unsignedIntValue],.seconds=seconds,.phase=phase};uint8_t b[64];if(!tf_encode(b,sizeof b,&c)){_note=TIOText(@"无效的番茄时钟参数");return;}
 [NSUserDefaults.standardUserDefaults setInteger:_sequence forKey:@"TurboFocusCommandSequence"];
 _packet=[NSData dataWithBytes:b length:64];_task=NSUUID.UUID.UUIDString;_native=nil;_early=[NSMutableArray new];_submitted=_ack=_fileDone=NO;_result=TF_OK;_requestSID=c.sid;_op=op;_deadline=NSProcessInfo.processInfo.systemUptime+12;_queried=NSProcessInfo.processInfo.systemUptime;_note=TIOText(@"正在等待眼镜确认…");NSString *task=_task;__weak typeof(self) w=self;
 [_transport send:_packet task:task submitted:^(BOOL ok,NSString *native){TFFocusBridge *s=w;if(!s||![task isEqual:s->_task])return;if(!ok){[s fail:TIOText(@"番茄命令提交失败；未确认眼镜状态")];return;}s->_submitted=YES;s->_native=native;NSArray *early=s->_early;s->_early=nil;for(NSDictionary *e in early)[s consume:e];[s finish];}];
}
- (void)finish{if(!_packet||!_submitted||!_ack||!_fileDone)return;unsigned op=_op,result=_result,pending=_pendingOp,sid=_pendingSID;_pendingOp=_pendingSID=0;[_transport cleanup:_task];_packet=nil;_task=_native=nil;_early=nil;_note=result==TF_OK?(op==TF_STOP?TIOText(@"眼镜已确认停止计时"):TIOText(@"眼镜已确认 · 息屏和断连不结束计时")):[NSString stringWithFormat:TIOText(@"眼镜拒绝（%u），没有执行本次操作"),result];
 if(op==TF_START&&result!=TF_OK&&!self.round)[self noteStart:_note];   // the page shows a round itself
 if(pending==TF_START){
  NSTimeInterval waited=[NSDate.date timeIntervalSinceDate:_startTapped];
  if(op!=TF_QUERY||result!=TF_OK||!self.ready||waited<0||waited>StartWait)[self noStart:TIOText(@"focus.start.noAnswer")];
  else if(self.round)_note=TIOText(@"focus.start.running");
  else [self perform:TF_START seconds:_startSeconds phase:_startPhase];
  return;
 }
 if(pending==TF_STOP&&op==TF_QUERY&&result==TF_OK){
  if(sid&&sid!=[_snapshot[@"sid"]unsignedIntValue]){_note=TIOText(@"眼镜已切换到另一轮计时，请确认后再结束");return;}
  unsigned status=[_snapshot[@"status"]unsignedIntValue];if(status==TF_IDLE||status==TF_STOPPED){_note=TIOText(@"眼镜当前没有进行中的计时");return;}
  [self perform:TF_STOP seconds:0 phase:0];
 }
}
- (void)pump{if(_peer&&![_peer isEqual:TIOProtocolDevice()]){[self fail:TIOText(@"连接变化；重连后刷新，以眼镜状态为准")];return;}NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(_packet&&now>=_deadline){[self fail:TIOText(@"等待眼镜回执超时；请确认已刷入 TFP1，勿重复开始")];return;}unsigned status=[_snapshot[@"status"]unsignedIntValue];if(!_packet&&_snapshot&&(status==TF_RUNNING||status==TF_PAUSED)&&now-_received>=12&&now-_queried>=12)[self query];}
- (BOOL)consume:(NSDictionary *)e{if(![e isKindOfClass:NSDictionary.class])return NO;NSString *type=e[@"eventType"];if([@[@"fileShareSuccess",@"fileShareFailed"]containsObject:type]){if(!_packet||![e[@"device"]isKindOfClass:NSDictionary.class]||![e[@"device"][@"id"]isEqual:_peer]||![e[@"role"]isEqual:@"sender"])return NO;if(!_native){if(_early.count<8)[_early addObject:e];return NO;}if(![e[@"taskId"]isEqual:_native])return NO;if([type isEqual:@"fileShareFailed"]){[self fail:TIOText(@"番茄命令传输失败")];return YES;}if(![e[@"fileName"]isEqual:@"turbo-focus.tfp"])return NO;_fileDone=YES;[self finish];return YES;}
 NSDictionary *q=TFDecodeReply(e);if(!q)return NO;if(![e[@"message"][@"deviceId"]isEqual:_peer]||![_peer isEqual:TIOProtocolDevice()])return YES;
 BOOL matching=_packet&&[q[@"seq"]unsignedIntValue]==_sequence&&[q[@"requestSID"]unsignedIntValue]==_requestSID;
 BOOL update=!_snapshot||[q[@"revision"]unsignedIntValue]>=[_snapshot[@"revision"]unsignedIntValue]||(matching&&_op==TF_QUERY);
 if(update){_snapshot=q;_received=NSProcessInfo.processInfo.systemUptime;[self dropOldStartNote];}
 if(!matching)return YES;
 _result=[q[@"result"]unsignedIntValue];
 if(_result!=TF_OK){_note=[NSString stringWithFormat:TIOText(@"眼镜拒绝（%@）；状态已刷新，请检查是否已有计时"),q[@"result"]];_ack=YES;[self finish];return YES;}
 _ack=YES;[self finish];return YES;
}
@end
BOOL TFFocusConsume(NSDictionary *e){return [TFFocusBridge.shared consume:e];}
BOOL TFFocusIdleForOTAIfMade(void){return !Made||TFFocusIdleForOTA();}
BOOL TFFocusIdleForOTA(void){TFFocusBridge *b=TFFocusBridge.shared;unsigned s=[b.snapshot[@"status"]unsignedIntValue];return !b.busy&&s!=TF_RUNNING&&s!=TF_PAUSED;}
