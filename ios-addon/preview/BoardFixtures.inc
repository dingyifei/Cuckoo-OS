/* Glasses made up on the phone, for the preview and the page's test: they answer the layout messages of board/tb_cfg.h from memory. */
#include "board/tb_cfg.h"
@interface TIOBoardToy:NSObject
@property(nonatomic,copy) NSString *peer;                         /* nil: none connected */
@property(nonatomic,copy) NSData *stored;                         /* empty: the built-in layout */
@property(nonatomic) uint32_t generation,said,guard;              /* said, guard: bits 16 up of b and 24 up of c in the answer to a QUERY */
@property(nonatomic,copy) BOOL(^otherwise)(const TBCfgPacket *q,TBCfgPacket *a);   /* another answer to this question; NO: none at all. nil: the usual one */
@property(nonatomic,copy) void(^sent)(void);
@property(nonatomic,readonly) NSMutableArray<NSNumber *> *ops;    /* what came in */
@property(nonatomic,readonly) NSMutableArray<NSDictionary *> *answers;   /* not delivered yet */
- (BOOL)take:(NSData *)wire;
- (void)store:(const TIOBoardLayout *)layout;
@end
@implementation TIOBoardToy{NSMutableData *_coming;}
- (instancetype)init{if((self=[super init])){_peer=@"toy";_stored=NSData.data;_ops=[NSMutableArray new];_answers=[NSMutableArray new];}return self;}
- (void)store:(const TIOBoardLayout *)layout{uint8_t record[TB_REC_MAX];_generation++;_stored=layout?[NSData dataWithBytes:record length:tio_board_encode(layout,_generation,record,NULL,NULL)]:NSData.data;}
- (BOOL)take:(NSData *)wire{
 uint8_t raw[TB_CFG_RAW_MAX],out[TB_CFG_WIRE_MAX];TBCfgPacket q;size_t n=tb_cfg_unwrap(wire.bytes,wire.length,raw,sizeof raw,false);if(!n||!tb_cfg_decode(raw,n,&q,false))return NO;
 [_ops addObject:@(q.op)];TBCfgPacket a={.op=q.op,.sid=q.op==TB_OP_QUERY?0x70f:q.sid,.seq=q.seq};
 switch(q.op){
  case TB_OP_QUERY:a.a=_generation;a.b=(uint32_t)_stored.length|_said;a.c=TB_CFG_CAP|TB_REC_VERSION<<16|_guard;break;
  case TB_OP_GET:a.a=q.a;a.b=(uint32_t)_stored.length;a.data=(const uint8_t *)_stored.bytes+q.a;a.length=MIN(_stored.length-q.a,(size_t)TB_CFG_DATA_MAX);break;
  case TB_OP_BEGIN:_coming=[NSMutableData new];a.a=q.a;break;
  case TB_OP_CHUNK:[_coming appendBytes:q.data length:q.length];a.a=(uint32_t)_coming.length;break;
  case TB_OP_COMMIT:case TB_OP_RESET:break;
 }
 if(!_otherwise||_otherwise(&q,&a)){
  if(!a.result&&(q.op==TB_OP_COMMIT||q.op==TB_OP_RESET)){_stored=q.op==TB_OP_RESET?NSData.data:_coming;_generation=tb_cfg_gen_next(_generation);a.a=_generation;}
  if(a.result)a.data=NULL,a.length=0;
  n=tb_cfg_packet(raw,sizeof raw,&a,true);n=tb_cfg_wrap(out,sizeof out,raw,n,true);
  [_answers addObject:@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":_peer?:@"",@"payload":[NSData dataWithBytes:out length:n]}}];
 }
 if(_sent)_sent();
 return YES;
}
@end
