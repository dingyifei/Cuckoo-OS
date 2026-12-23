#import "BoardWords.h"
#import "TIOKitModel.h"
#import "TIOLanguage.h"
#include "BoardLens.h"

static NSString *T(NSString *key){return TIOText(key);}
static NSString *One(NSString *key,NSString *a){return [NSString stringWithFormat:T(key),a];}
static NSString *Two(NSString *key,NSString *a,NSString *b){return [NSString stringWithFormat:T(key),a,b];}
static NSString *Number(NSString *key,NSInteger n){return [NSString stringWithFormat:T(key),(long)n];}
static BOOL Chinese(void){return [TIOUILanguage() isEqual:TIOLangChinese];}

#pragma mark Pages and blocks

NSString *TIOBoardPageName(int pos){return pos<0?Number(@"board.left",-pos):pos?Number(@"board.right",pos):T(@"board.main");}
int TIOBoardPagePosition(int side,int i,int left){return side==TIO_SIDE_LEFT?i-left:i+1;}
BOOL TIOBoardGridNamed(unsigned grid){TBGridDef g;return tb_grid_def(grid,&g)&&g.frame!=TB_FRAME_FULL;}
NSString *TIOBoardPageTitle(const TIOBoardPage *page){return TIOBoardGridNamed(page->grid)?@(tio_board_lens_page_name(page->title,Chinese())):@"";}
NSString *TIOBoardTitleName(unsigned title){NSString *name=@(tio_board_lens_page_name(title,Chinese()));return name.length?name:T(@"board.name.none");}
NSString *TIOBoardSizeName(unsigned rows,unsigned cols){return [NSString stringWithFormat:@"%u × %u",rows,cols];}
NSString *TIOBoardSizeDetail(unsigned rows,unsigned cols){
 return Two(@"board.rowsColumns",rows==1?T(@"board.rows.one"):Number(@"board.rows",rows),cols==1?T(@"board.columns.one"):Number(@"board.columns",cols));
}
NSString *TIOBoardGridName(unsigned grid){TBGridDef g={0};(void)tb_grid_def(grid,&g);return TIOBoardSizeName(g.rows,g.cols);}
NSString *TIOBoardGridDetail(unsigned grid){
 TBGridDef g={0};(void)tb_grid_def(grid,&g);
 NSString *size=TIOBoardSizeDetail(g.rows,g.cols);
 return TIOBoardGridNamed(grid)?size:One(@"board.grid.unnamed",size);
}
NSString *TIOBoardPageDetail(const TIOBoardPage *page){
 NSString *grid=TIOBoardGridName(page->grid);
 if(!page->n)return One(@"board.blocks.none",grid);
 return page->n==1?One(@"board.blocks.one",grid):[NSString stringWithFormat:T(@"board.blocks"),grid,(long)page->n];
}
NSString *TIOBoardMainValue(const TIOBoardLayout *l){
 if(l->main_mode)return T(@"board.main.fixed");
 /* At the top the glasses draw a pixel clock whatever is chosen. */
 return tio_board_clock_shown(l)?One(@"board.main.clock",TIOBoardStyleName(tio_board_clock_drawn(l).style)):T(@"board.clock.none");
}
NSString *TIOBoardBlockName(unsigned type,unsigned arg){
 switch(type){
  case TB_BLK_CLOCK:return T(@"board.clock");
  case TB_BLK_DATE:return T(@"board.item.date");
  case TB_BLK_BATTERY:return T(@"board.item.battery");
  case TB_BLK_EVENT:return T(@"board.item.event");
  case TB_BLK_TODO1:return T(@"board.item.todo");
  case TB_BLK_TODO_LIST:return T(@"board.block.list");
  case TB_BLK_SCHED_LIST:return T(@"board.block.schedule");
  case TB_BLK_WEATHER:return T(@"board.item.weather");
  case TB_BLK_COUNT:return T(@"board.block.count");
  default:return @(tio_board_lens_tile_name(type,arg,Chinese()));
 }
}
NSString *TIOBoardBlockShort(unsigned type,unsigned arg){return type==TB_BLK_COUNT?T(@"board.block.count.short"):TIOBoardBlockName(type,arg);}
NSString *TIOBoardBlockDetail(unsigned type,unsigned arg){
 if(type!=TB_BLK_SHORTCUT)return nil;
 if(tb_click_only(arg))return T(@"board.block.starts");
 return arg==TB_APP_LIST?T(@"board.block.appList"):nil;
}
NSString *TIOBoardNoRoom(unsigned grid,unsigned type){
 unsigned rows,cols;tio_board_need(grid,type,&rows,&cols);
 return [NSString stringWithFormat:T(@"board.choose.room"),(long)rows,(long)cols];
}
NSString *TIOBoardCellName(unsigned row,unsigned col,unsigned rows,unsigned cols){
 NSString *r=rows>1?[NSString stringWithFormat:T(@"board.cell.rows"),(long)row+1,(long)(row+rows)]:Number(@"board.cell.row",row+1);
 NSString *c=cols>1?[NSString stringWithFormat:T(@"board.cell.columns"),(long)col+1,(long)(col+cols)]:Number(@"board.cell.column",col+1);
 return Two(@"board.cell",r,c);
}
NSString *TIOBoardCellSpoken(const TIOBoardPage *page,unsigned row,unsigned col){
 int i=tio_board_block_at(page,row,col);
 if(i<0)return TIOKitSpoken(@[TIOBoardCellName(row,col,1,1),T(@"board.empty")]);
 const TBBlock *b=&page->block[i];
 return TIOKitSpoken(@[TIOBoardCellName(b->row,b->col,b->rows,b->cols),TIOBoardBlockName(b->type,b->arg)]);
}

#pragma mark Main and the controls

NSString *TIOBoardStyleName(unsigned style){
 static NSString *const key[]={@"board.block.asMain",@"board.style.1",@"board.style.2",@"board.style.3",@"board.style.4",@"board.style.5",@"board.style.6",@"board.style.7"};
 return style<=TB_STYLE_ANALOGUE?T(key[style]):@"";
}
NSString *TIOBoardClockSizeName(unsigned size){
 static NSString *const key[]={@"board.size.0",@"board.size.1",@"board.size.2",@"board.size.3"};
 return size<=TB_SIZE_XL?T(key[size]):@"";
}
NSString *TIOBoardPositionName(unsigned pos){
 static NSString *const key[]={@"board.position.0",@"board.position.1",@"board.position.2",@"board.position.3",@"board.position.4",@"board.position.5",@"board.position.6",@"board.position.7"};
 return pos<=TB_POS_TOP?T(key[pos]):@"";
}
NSString *TIOBoardClockReason(TIOBoardClockFit fit){
 return fit==TIO_BOARD_CLOCK_NO_SIZE?T(@"board.clock.noSize"):fit==TIO_BOARD_CLOCK_TOO_WIDE?T(@"board.clock.tooWide"):nil;
}
NSString *TIOBoardItemName(unsigned item){
 switch(item){
  case TB_ITEM_DATE:return T(@"board.item.date");
  case TB_ITEM_BATTERY:return T(@"board.item.battery");
  case TB_ITEM_EVENT:return T(@"board.item.event");
  case TB_ITEM_TODO:return T(@"board.item.todo");
  case TB_ITEM_TURN:return T(@"board.item.turn");
  case TB_ITEM_TIMER:return T(@"board.item.timer");
  case TB_ITEM_SOON:return T(@"board.countdown");
  case TB_ITEM_LINK:return T(@"board.item.link");
  case TB_ITEM_REC:return T(@"board.item.recording");
  case TB_ITEM_PLAY:return T(@"board.item.playing");
  case TB_ITEM_WEATHER:return T(@"board.item.weather");
  default:return @"";
 }
}
NSString *TIOBoardCountdownName(unsigned minutes){return minutes?Number(@"board.countdown.minutes",minutes):T(@"kit.off");}
/* The item behind each line and chip of Main, in the order of their bits. */
static const uint16_t ItemOf[16]={TB_ITEM_TURN,TB_ITEM_TIMER,TB_ITEM_SOON,TB_ITEM_EVENT,TB_ITEM_TODO,TB_ITEM_PLAY,
 TB_ITEM_TIMER,TB_ITEM_SOON,TB_ITEM_TURN,TB_ITEM_BATTERY,TB_ITEM_REC,TB_ITEM_LINK,TB_ITEM_NOTIF,TB_ITEM_WEATHER,TB_ITEM_PHONE,TB_ITEM_DND};
_Static_assert(TB_LN_TURN==0&&TB_LN_TIMER==1&&TB_LN_SOON==2&&TB_LN_EVENT==3&&TB_LN_TODO==4&&TB_LN_PLAY==5&&TB_LINES==6,"the lines");
_Static_assert(TB_CH_TIMER==0&&TB_CH_SOON==1&&TB_CH_TURN==2&&TB_CH_BATT==3&&TB_CH_REC==4&&TB_CH_LINK==5&&TB_CH_NOTIF==6&&TB_CH_WEATHER==7&&TB_CH_PHONE==8&&TB_CH_DND==9,"the chips");
static unsigned Items(unsigned bits){unsigned items=0;for(unsigned i=0;i<16;i++)if(bits>>i&1)items|=ItemOf[i];return items;}
unsigned TIOBoardItemsWithoutRoom(uint16_t shown,uint16_t wanted){return Items(wanted)&~Items(shown);}
NSString *TIOBoardEndName(unsigned kind,unsigned arg){
 switch(kind){
  case TB_BEYOND_NONE:return T(@"board.end.none");
  case TB_BEYOND_LIST:return T(@"board.end.list");
  case TB_BEYOND_DOWN:return T(@"board.end.dimmer");
  case TB_BEYOND_UP:return T(@"board.end.brighter");
  case TB_BEYOND_DIAL:return T(@"board.end.dial");
  default:return @(tio_board_lens_tile_name(TB_BLK_SHORTCUT,arg,Chinese()));
 }
}
NSString *TIOBoardEndDetail(unsigned kind,unsigned arg){return tb_stop_type(kind,arg)==TB_STOP_CLICK?T(@"board.end.click"):nil;}

#pragma mark The picture

NSString *TIOBoardSpoken(const TIOBoardLayout *l,int pos,uint16_t shown){
 NSMutableArray<NSString *> *parts=[NSMutableArray arrayWithObject:TIOBoardPageName(pos)];
 const TIOBoardPage *page=pos<0&&-pos<=l->nl?&l->left[l->nl+pos]:pos>0&&pos<=l->nr?&l->right[pos-1]:!pos&&l->main_mode?&l->main_page:NULL;
 if(page){
  TBGridDef g={0};(void)tb_grid_def(page->grid,&g);
  [parts addObject:TIOBoardPageTitle(page)];
  if(!page->n)[parts addObject:T(@"board.empty")];
  else [parts addObject:TIOBoardSizeDetail(g.rows,g.cols)];
  for(unsigned r=0;r<g.rows;r++)for(unsigned c=0;c<g.cols;c++){   /* each block once, at its top left cell */
   int i=tio_board_block_at(page,r,c);
   if(i>=0&&page->block[i].row==r&&page->block[i].col==c)[parts addObject:TIOBoardBlockName(page->block[i].type,page->block[i].arg)];
  }
 }else if(!pos){
  [parts addObject:tio_board_clock_shown(l)?Two(@"board.spoken.clock",TIOBoardStyleName(tio_board_clock_drawn(l).style),TIOBoardPositionName(l->clock[2])):T(@"board.clock.none")];
  if(tio_board_item(l,TB_ITEM_DATE))[parts addObject:T(@"board.item.date")];
  unsigned said=0;
  for(unsigned i=0;i<16;i++)if(shown>>i&1&&!(said&ItemOf[i])){said|=ItemOf[i];[parts addObject:TIOBoardItemName(ItemOf[i])];}
 }
 return TIOKitSpoken(parts);
}
NSString *TIOBoardCaption(int pos,BOOL approximate){return One(approximate?@"board.caption.approx":@"board.caption",TIOBoardPageName(pos));}

#pragma mark The line and the button at the bottom

@implementation TIOBoardBarLook
@end
static NSString *const Quiet=@"circle.dotted",*const Good=@"checkmark.circle.fill",*const Warn=@"exclamationmark.triangle.fill",*const Bad=@"xmark.octagon.fill";
static TIOBoardBarLook *Look(NSString *symbol,TIOBoardTone tone,NSString *line,NSString *button,TIOBoardDo action,BOOL enabled){
 TIOBoardBarLook *look=[TIOBoardBarLook new];
 look.symbol=symbol;look.tone=tone;look.line=line;look.button=button;look.action=action;look.enabled=enabled;look.primary=action==TIOBoardDoSend;
 return look;
}
static TIOBoardBarLook *WithSend(NSString *symbol,TIOBoardTone tone,NSString *line,BOOL enabled){return Look(symbol,tone,line,T(@"board.send"),TIOBoardDoSend,enabled);}
static TIOBoardBarLook *WithFirmware(const TIOBoardBarState *s,NSString *line){
 if(!s->canUpdate)return WithSend(@"arrow.down.circle",TIOBoardToneQuiet,line,NO);
 return Look(@"arrow.down.circle",TIOBoardToneQuiet,line,T(@"kit.unavailable.update"),TIOBoardDoFirmware,YES);
}
static NSString *PlaceName(TIOBoardPlace at,int left){
 switch(at.at){
  case TIO_AT_LEFT:return One(@"board.at.page",TIOBoardPageName(TIOBoardPagePosition(TIO_SIDE_LEFT,at.page,left)));
  case TIO_AT_RIGHT:return One(@"board.at.page",TIOBoardPageName(TIOBoardPagePosition(TIO_SIDE_RIGHT,at.page,left)));
  case TIO_AT_CLOCK:return T(@"board.at.clock");
  case TIO_AT_CONTROLS:return T(@"board.at.ends");
  case TIO_AT_ITEMS:case TIO_AT_MAIN_BLOCKS:case TIO_AT_MAIN_PAGE:return One(@"board.at.page",TIOBoardPageName(0));
  default:return T(@"board.at.layout");
 }
}
/* What happened, then why or what to do. */
static NSString *OutcomeLine(const TIOBoardBarState *s){
 BOOL read=s->work==TIOBoardWorkRead,reset=s->work==TIOBoardWorkReset;
 NSString *first=T(read?@"board.out.notRead":reset?@"board.out.notReset":@"board.out.notSaved"),*notSent=read||reset?first:T(@"board.out.notSent"),*why;
 switch(s->outcome){
  case TIOBoardOutcomeNotSaved:if(read)return T(@"board.out.lastNotSaved");why=T(@"board.out.retry");break;   /* what a reading found out about an earlier send */
  case TIOBoardOutcomeNoAnswer:why=T(@"board.out.noAnswer");break;
  case TIOBoardOutcomeBlocked:why=T(@"board.out.blocked");break;
  case TIOBoardOutcomeBusy:why=T(@"board.out.busy");break;
  case TIOBoardOutcomeDamaged:why=T(@"board.out.damaged");break;
  case TIOBoardOutcomeRefused:why=One(@"board.out.refused",PlaceName(s->place,s->leftPages));break;
  case TIOBoardOutcomeStorage:why=T(read?@"board.out.storageRead":@"board.out.storage");break;
  case TIOBoardOutcomeUnknown:return T(read?@"board.out.unknownRead":reset?@"board.out.unknownReset":@"board.out.unknown");
  case TIOBoardOutcomeChangedOnGlasses:return T(@"board.out.changedOnGlasses");
  case TIOBoardOutcomeNotInUse:return T(@"board.out.notInUse");
  case TIOBoardOutcomeNotReady:return T(@"board.out.notReady");
  case TIOBoardOutcomeNeedsFirmware:first=notSent;why=T(@"board.out.needsFirmware");break;
  case TIOBoardOutcomeBoardOff:first=notSent;why=T(@"board.out.boardOff");break;
  case TIOBoardOutcomePhoneFault:first=notSent;why=T(@"board.out.phoneFault");break;
  case TIOBoardOutcomeCancelled:case TIOBoardOutcomeAppLeft:case TIOBoardOutcomeLinkLost:if(read)return first;first=notSent;why=T(@"board.out.kept");break;
  default:why=T(@"board.out.retry");break;
 }
 return Two(@"board.out.join",first,why);
}
static BOOL UserOrLinkEnded(TIOBoardOutcome o){return o==TIOBoardOutcomeCancelled||o==TIOBoardOutcomeAppLeft||o==TIOBoardOutcomeLinkLost;}
/* The last work stopped and has something to say. A layout that this app can't read has a state of its own, below. */
static BOOL Stopped(const TIOBoardBarState *s){
 return !s->edited&&s->work!=TIOBoardWorkNone&&s->outcome!=TIOBoardOutcomeNone&&s->outcome!=TIOBoardOutcomeSaved&&s->outcome!=TIOBoardOutcomeResetDone&&s->outcome!=TIOBoardOutcomeForeign;
}
static TIOBoardBarLook *StopLook(const TIOBoardBarState *s){
 NSString *line=OutcomeLine(s),*again=T(@"kit.unavailable.tryAgain");
 switch(s->outcome){
  case TIOBoardOutcomeUnknown:return Look(Warn,TIOBoardToneWarn,line,T(@"board.checkAgain"),TIOBoardDoRead,YES);
  case TIOBoardOutcomeNotReady:case TIOBoardOutcomeBoardOff:return Look(Warn,TIOBoardToneWarn,line,again,TIOBoardDoRead,YES);
  case TIOBoardOutcomeNeedsFirmware:return WithFirmware(s,line);
  case TIOBoardOutcomeChangedOnGlasses:return WithSend(Warn,TIOBoardToneWarn,line,YES);
  case TIOBoardOutcomeNotInUse:return Look(Warn,TIOBoardToneWarn,line,T(@"board.sendAgain"),TIOBoardDoSend,YES);
  case TIOBoardOutcomeRefused:return WithSend(Bad,TIOBoardToneBad,line,NO);
  default:break;
 }
 if(s->work==TIOBoardWorkRead){
  if(s->outcome==TIOBoardOutcomeNotSaved)return WithSend(Warn,TIOBoardToneWarn,line,s->differs);
  return Look(Warn,TIOBoardToneWarn,line,again,TIOBoardDoRead,YES);
 }
 BOOL quiet=UserOrLinkEnded(s->outcome);
 NSString *symbol=quiet?Quiet:Bad;TIOBoardTone tone=quiet?TIOBoardToneQuiet:TIOBoardToneBad;
 if(s->work==TIOBoardWorkReset)return Look(symbol,tone,line,T(@"board.reset"),TIOBoardDoReset,YES);
 return quiet?WithSend(symbol,tone,line,YES):Look(symbol,tone,line,T(@"board.sendAgain"),TIOBoardDoSend,YES);
}
/* The change on the phone is in memory only. */
static BOOL NotKept(const TIOBoardBarState *s){return s->writeFailed&&s->differs&&s->phase==TIOBoardPhaseIdle;}
static TIOBoardBarLook *KeepLook(BOOL send){return WithSend(Warn,TIOBoardToneWarn,T(@"board.bar.notKept"),send);}
/* These two last until the app is closed, and nothing can be asked or sent. The authorization has made the glasses count as never asked
 * (TIOOTALookAuthorize), and they go away for their restart, so what to do about the install comes before both. */
static BOOL InstallUnderWay(const TIOBoardBarState *s){return s->updating==TDInstallStarted||s->updating==TDInstallStopped;}
static TIOBoardBarLook *InstallLook(const TIOBoardBarState *s){
 if(s->updating==TDInstallStopped)return WithSend(Warn,TIOBoardToneWarn,T(@"board.bar.installStopped"),NO);
 if(s->updating==TDInstallConfirmed&&NotKept(s))return KeepLook(NO);
 return WithSend(@"arrow.down.circle",TIOBoardToneQuiet,T(s->updating==TDInstallStarted?@"board.bar.installStarted":@"board.bar.updating"),NO);
}
TIOBoardBarLook *TIOBoardBar(const TIOBoardBarState *s){
 if(InstallUnderWay(s))return InstallLook(s);
 /* Glasses that were never asked count as not connected everywhere else, so they come first. */
 if(s->unasked)return Look(@"questionmark.circle",TIOBoardToneQuiet,T(@"board.bar.unasked"),T(@"hub.ask.ask"),TIOBoardDoFirstAsk,YES);
 if(s->ability==TIOBoardAbilityNotConnected)return NotKept(s)?KeepLook(NO):WithSend(@"eyeglasses",TIOBoardToneQuiet,T(@"kit.unavailable.notConnected"),NO);
 if(s->updating)return InstallLook(s);
 BOOL busy=s->phase!=TIOBoardPhaseIdle;
 if(busy&&s->work==TIOBoardWorkReset)return WithSend(nil,TIOBoardToneQuiet,T(@"board.bar.resetting"),NO);
 if(busy&&s->phase==TIOBoardPhaseChecking)return Look(nil,TIOBoardToneQuiet,T(@"board.bar.checking"),T(@"common.cancel"),TIOBoardDoCancel,NO);
 if(busy&&s->work==TIOBoardWorkSend){
  NSString *line=s->steps?[NSString stringWithFormat:T(@"board.bar.sending"),(long)MIN(MAX(s->step,1u),s->steps),(long)s->steps]:T(@"kit.sending");
  return Look(nil,TIOBoardToneQuiet,line,T(@"common.cancel"),TIOBoardDoCancel,s->canCancel);
 }
 if(s->ability==TIOBoardAbilityAsking)return WithSend(nil,TIOBoardToneQuiet,T(@"board.bar.asking"),NO);
 if(s->ability==TIOBoardAbilityNotKnown)return Look(Warn,TIOBoardToneWarn,T(s->refused?@"board.out.blocked":@"kit.unavailable.noAnswer"),T(@"kit.unavailable.tryAgain"),TIOBoardDoAskStatus,YES);
 if(s->ability==TIOBoardAbilityNeedsFirmware)return WithFirmware(s,T(@"kit.unavailable.firmware"));
 if(busy)return WithSend(nil,TIOBoardToneQuiet,T(@"board.bar.reading"),NO);
 BOOL stopped=Stopped(s);
 /* A reading that failed: nothing below is known anew. What the glasses did answer, that the dashboard is off or not known yet, is said there. */
 if(stopped&&s->work==TIOBoardWorkRead&&s->outcome!=TIOBoardOutcomeBoardOff&&s->outcome!=TIOBoardOutcomeNotReady&&StopLook(s).action==TIOBoardDoRead)return StopLook(s);
 /* A reset is the way out of a dashboard that is off. One that failed says so first. */
 if(s->guard.state==TIOBoardGuardOff&&stopped&&s->work==TIOBoardWorkReset&&s->outcome!=TIOBoardOutcomeBoardOff&&StopLook(s).action!=TIOBoardDoSend)return StopLook(s);
 if(s->guard.state==TIOBoardGuardOff)return Look(Warn,TIOBoardToneWarn,T(s->guard.off==2?@"board.bar.offStorage":@"board.bar.off"),T(@"board.reset"),TIOBoardDoReset,YES);
 if(s->guard.state==TIOBoardGuardBackNextStart)return WithSend(Good,TIOBoardToneGood,T(@"board.bar.nextStart"),NO);
 if(s->guard.state==TIOBoardGuardNotKnown)return Look(Warn,TIOBoardToneWarn,T(@"board.bar.notKnown"),T(@"kit.unavailable.tryAgain"),TIOBoardDoRead,YES);
 if(stopped&&s->work==TIOBoardWorkSend&&s->outcome==TIOBoardOutcomePhoneFault&&NotKept(s))return KeepLook(YES);   /* the send failed for the same reason */
 if(stopped)return StopLook(s);
 if(s->foreign)return WithSend(Warn,TIOBoardToneWarn,T(@"board.out.foreign"),YES);
 if(s->guard.state==TIOBoardGuardSetAside)return WithSend(Warn,TIOBoardToneWarn,T(@"board.bar.aside"),YES);
 if(s->differs)return NotKept(s)?KeepLook(YES):WithSend(Quiet,TIOBoardToneQuiet,T(@"board.bar.changed"),YES);
 if(s->guard.state==TIOBoardGuardUnread)return Look(Quiet,TIOBoardToneQuiet,T(@"board.bar.unread"),T(@"board.readNow"),TIOBoardDoRead,YES);
 return WithSend(Good,TIOBoardToneGood,T(s->builtIn?@"board.bar.builtin":@"kit.saved"),NO);
}
NSString *TIOBoardResetReason(const TIOBoardBarState *s){
 if(InstallUnderWay(s))return T(s->updating==TDInstallStopped?@"board.reset.installStopped":@"board.reset.updating");
 if(s->unasked)return T(@"board.reset.unasked");
 switch(s->ability){
  case TIOBoardAbilityNotConnected:return TIOKitUnavailableReason(TIOKitUnavailableNotConnected);
  case TIOBoardAbilityAsking:return T(@"board.reset.asking");
  case TIOBoardAbilityNotKnown:return s->refused?T(@"board.reset.notYet"):TIOKitUnavailableReason(TIOKitUnavailableNoAnswer);
  case TIOBoardAbilityNeedsFirmware:return TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware);
  case TIOBoardAbilityReady:break;
 }
 if(s->updating)return T(@"board.reset.updating");
 if(s->guard.state==TIOBoardGuardUnread)return T(@"board.reset.unread");
 if(s->guard.state==TIOBoardGuardNotKnown)return T(@"board.reset.notYet");
 if(s->phase!=TIOBoardPhaseIdle&&s->work==TIOBoardWorkRead)return T(@"board.reset.asking");   /* the link takes no reset until the reading has ended */
 return s->guard.state!=TIOBoardGuardOff&&s->builtIn&&!s->foreign?T(@"board.reset.nothing"):nil;
}
NSString *TIOBoardHubWord(TIOBoardGuard guard,BOOL differs){return guard.state==TIOBoardGuardOff?T(@"board.hub.off"):differs?T(@"board.hub.changed"):nil;}

#pragma mark Questions

@implementation TIOBoardAsk
@end
static TIOBoardAsk *Ask(NSString *title,NSString *message,NSArray<NSString *> *options,BOOL destructive){
 TIOBoardAsk *a=[TIOBoardAsk new];a.title=title;a.message=message;a.options=options;a.destructive=destructive;return a;
}
TIOBoardAsk *TIOBoardAskDelete(int pos,unsigned blocks){
 if(!blocks)return nil;
 return Ask(One(@"board.delete.title",TIOBoardPageName(pos)),blocks==1?T(@"board.delete.message.one"):Number(@"board.delete.message",blocks),@[T(@"board.delete")],YES);
}
TIOBoardAsk *TIOBoardAskGrid(unsigned grid,unsigned gone){
 if(!gone)return nil;
 NSString *size=[TIOBoardGridName(grid) stringByReplacingOccurrencesOfString:@" " withString:@"\u00a0"];   /* a line must not break inside it */
 return Ask(One(@"board.grid.title",size),gone==1?T(@"board.grid.message.one"):Number(@"board.grid.message",gone),@[T(@"board.grid.change")],YES);
}
TIOBoardAsk *TIOBoardAskAdd(void){return Ask(T(@"board.add.title"),nil,@[T(@"board.add.left"),T(@"board.add.right")],NO);}
TIOBoardAsk *TIOBoardAskUndo(BOOL builtIn){return Ask(T(@"board.undo.title"),T(builtIn?@"board.undo.message.builtin":@"board.undo.message"),@[T(@"board.undo")],YES);}
TIOBoardAsk *TIOBoardAskReset(TIOBoardGuard guard){
 NSString *message=T(@"board.reset.message");
 if(guard.state==TIOBoardGuardOff)message=Two(@"board.out.join",message,T(@"board.nextStart.sentence"));
 return Ask(T(@"board.reset.title"),message,@[T(@"board.reset")],YES);
}
TIOBoardAsk *TIOBoardAskBeforeSend(TIOBoardQuestion question){
 switch(question){
  case TIOBoardQuestionTwoLayouts:return Ask(T(@"board.two.title"),T(@"board.two.message"),@[T(@"board.two.glasses"),T(@"board.two.phone")],NO);
  case TIOBoardQuestionForeign:return Ask(T(@"board.replace.title"),T(@"board.replace.message"),@[T(@"board.replace")],YES);
  case TIOBoardQuestionSameAgain:return Ask(T(@"board.again.title"),T(@"board.again.message"),@[T(@"board.sendAgain")],NO);
  default:return nil;
 }
}
