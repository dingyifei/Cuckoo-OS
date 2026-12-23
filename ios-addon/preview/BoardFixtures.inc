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

/* The pages for preview/Main.m: the real ones with the real link over the glasses above, and the clock at 13:47. "board": the built-in layout
 * on both sides. -changed: Left 1 has another block, not sent, and the glasses pass no events on. -sending, -failed (folded glasses), -firmware
 * (glasses that take no layout), -conflict (the question which layout to keep), -aside and -off (after restarts), -kept (parts that the app does
 * not edit), -edit, -reset (its question). -main, -main-busy, -page (Left 1), -page-list (Right 1), -block and -ends open what is under it.
 * -changed, -kept, -main, -page-list and -block are scrolled to their end. */
UIViewController *TIOBoardPreviewController(NSString *name){
 NSString *is=[name hasPrefix:@"board-"]?[name substringFromIndex:6]:@"";BOOL(^any)(NSArray *)=^(NSArray *names){return [names containsObject:is];};
 NSURL *folder=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[@"board-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 TIOBoardDraft *drafts=[[TIOBoardDraft alloc]initWithFolder:folder defaults:[[NSUserDefaults alloc]initWithSuiteName:@"io.turboio.preview.board"]];
 TIOBoardToy *toy=[TIOBoardToy new];toy.said=TB_CFG_SONG;[drafts usePair:toy.peer];
 TIOBoardLayout own;tio_board_default(&own);
 if(any(@[@"changed",@"sending",@"failed",@"conflict",@"firmware"]))(void)tio_board_choose(&own.left[own.nl-1],0,3,TB_BLK_SHORTCUT,TB_APP_TODO);
 if(any(@[@"kept"])){own.n2=1;own.layer2[0].grid=TB_GRID_2X2;own.flags|=TB_FLAG_LAYER2;own.main_mode=1;own.main_page=own.right[0];}
 if(any(@[@"changed",@"sending",@"failed",@"conflict",@"firmware"]))[drafts setDraft:&own];
 if(any(@[@"conflict",@"aside",@"off",@"kept",@"reset"])){TIOBoardLayout theirs=own;if(any(@[@"conflict"])){tio_board_default(&theirs);(void)tio_board_page_remove(&theirs,TIO_SIDE_RIGHT,2);}[toy store:&theirs];if(any(@[@"aside",@"off",@"reset"])){theirs.soon=30;[toy store:&theirs];}}
 if(any(@[@"aside"]))toy.said|=1u<<16;
 if(any(@[@"off"])){toy.said|=1u<<17;toy.guard=1u<<24;}
 toy.otherwise=^BOOL(const TBCfgPacket *q,TBCfgPacket *a){if(any(@[@"sending"]))return q->op!=TB_OP_CHUNK;if(any(@[@"failed"])&&q->op==TB_OP_BEGIN)a->result=TB_R_BLOCKED;return YES;};
 TIOBoardLink *link=[[TIOBoardLink alloc]initWithPeer:^{return toy.peer;} allowed:^BOOL{return YES;} can:^BOOL{return YES;} clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(NSData *wire){return [toy take:wire];} drafts:drafts];
 link.changed=^{[NSNotificationCenter.defaultCenter postNotificationName:TIOBoardDidChangeNotification object:nil];};
 __weak TIOBoardToy *glasses=toy;__weak TIOBoardLink *answers=link;
 toy.sent=^{dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/50),dispatch_get_main_queue(),^{NSDictionary *a=glasses.answers.firstObject;if(!a)return;[glasses.answers removeObjectAtIndex:0];[answers consume:a];});};
 TIOBoardHome *home=[[TIOBoardHome alloc]initWithDrafts:drafts link:link];TIOBoardAbility can=any(@[@"firmware"])?TIOBoardAbilityNeedsFirmware:TIOBoardAbilityReady;
 home.ability=^{return can;};home.askGlasses=^{};home.unasked=^{return NO;};home.refused=^{return NO;};home.updating=^{return TDInstallNone;};home.table.widgets=^{return any(@[@"changed"])?TIOBoardWidgetsAbsent:TIOBoardWidgetsPresent;};
 NSDateComponents *time=[NSDateComponents new];time.year=2026;time.month=12;time.day=4;time.hour=13;time.minute=47;NSDate *now=[[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian] dateFromComponents:time];home.desk.now=^{return now;};
 /* As a tap would, once the page is in and the glasses have been read: a press during the reading does nothing. */
 __weak TIOBoardHome *weak=home;CFTimeInterval made=CACurrentMediaTime();
 [NSTimer scheduledTimerWithTimeInterval:.05 repeats:YES block:^(NSTimer *wait){
  TIOBoardHome *page=weak;TIOBoardTable *table=page.table;if(!page){[wait invalidate];return;}
  if(CACurrentMediaTime()-made<.7||!page.view.window||(can==TIOBoardAbilityReady&&(answers.busy||!page.desk.drafts.base)))return;
  [wait invalidate];const TIOBoardLayout *l=page.desk.layout;
  if(any(@[@"sending",@"failed"]))[page pressed:TIOBoardDoSend];
  else if(any(@[@"edit"]))[page setEditing:YES animated:NO];
  else if(any(@[@"reset"]))[page reset];
  else if(any(@[@"ends"]))[table chooseEnd:TIO_SIDE_LEFT];
  else if(any(@[@"main",@"main-busy"]))[table openMain];
  else if(any(@[@"page",@"block"]))[table openSide:TIO_SIDE_LEFT index:l->nl-1];
  else if(any(@[@"page-list"]))[table openSide:TIO_SIDE_RIGHT index:0];
  if(any(@[@"block"]))[(TIOBoardSideEditor *)page.navigationController.topViewController openRow:0 col:3];
  if(any(@[@"main-busy"])){UIViewController *editor=page.navigationController.topViewController;[editor loadViewIfNeeded];UISegmentedControl *example=[editor valueForKey:@"scene"];example.selectedSegmentIndex=TIO_BOARD_LENS_BUSY;[example sendActionsForControlEvents:UIControlEventValueChanged];}
  /* What stands below the first screenful; later where two pages have to come in first. */
  if(any(@[@"changed",@"kept",@"main",@"page-list",@"block"]))dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((any(@[@"block"])?1:.4)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
   UIViewController *top=weak.navigationController.topViewController;UITableView *list=top==weak?weak.table.tableView:[top isKindOfClass:UITableViewController.class]?((UITableViewController *)top).tableView:nil;
   NSInteger last=list.numberOfSections-1;if(last>=0)[list scrollToRowAtIndexPath:At([list numberOfRowsInSection:last]-1,last) atScrollPosition:UITableViewScrollPositionBottom animated:NO];
  });
 }];
 return home;
}
