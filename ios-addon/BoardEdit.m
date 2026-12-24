#import "BoardEdit.h"
#include <string.h>

#pragma mark Blocks of a page

const uint8_t tio_board_info_kinds[TIO_BOARD_INFO_KINDS]={TB_BLK_CLOCK,TB_BLK_DATE,TB_BLK_BATTERY,TB_BLK_EVENT,TB_BLK_TODO1,TB_BLK_TODO_LIST,TB_BLK_SCHED_LIST,TB_BLK_WEATHER};
bool tio_board_is_info(unsigned type){return type<TB_BLK_KINDS&&type!=TB_BLK_SHORTCUT&&type!=TB_BLK_ACTION;}

/* A size this app gives a block of this kind: within the grid, taken by the glasses, and high enough for a list's three rows. */
static bool SizeGood(unsigned grid,unsigned type,unsigned row,unsigned col,unsigned rows,unsigned cols){
 TBRect r;TBBlock b={(uint8_t)type,(uint8_t)row,(uint8_t)col,(uint8_t)rows,(uint8_t)cols,0};
 if(!tb_span(grid,row,col,rows,cols,&r)||!tb_check_size(grid,&b))return false;
 return (type!=TB_BLK_TODO_LIST&&type!=TB_BLK_SCHED_LIST)||r.h>=TIO_BOARD_LIST_H;
}
void tio_board_need(unsigned grid,unsigned type,unsigned *rows,unsigned *cols){
 TBGridDef g={0};unsigned best=0;
 *rows=*cols=1;
 if(!tio_board_is_info(type)||!tb_grid_def(grid,&g))return;
 for(unsigned r=1;r<=g.rows;r++)for(unsigned c=1;c<=g.cols;c++)
  if(SizeGood(grid,type,0,0,r,c)&&(!best||r*c<best)){best=r*c;*rows=r;*cols=c;}
}
int tio_board_block_at(const TIOBoardPage *page,unsigned row,unsigned col){
 for(int i=0;i<page->n;i++){
  const TBBlock *b=&page->block[i];
  if(row>=b->row&&row<(unsigned)b->row+b->rows&&col>=b->col&&col<(unsigned)b->col+b->cols)return i;
 }
 return -1;
}
/* The place of this size that covers the cell and is free but for the block `replace`; up as little as possible, then left. */
static bool PlaceOf(const TIOBoardPage *page,unsigned row,unsigned col,unsigned rows,unsigned cols,int replace,unsigned type,unsigned arg,TBBlock *out){
 for(unsigned up=0;up<rows&&up<=row;up++)for(unsigned left=0;left<cols&&left<=col;left++){
  TBBlock b={(uint8_t)type,(uint8_t)(row-up),(uint8_t)(col-left),(uint8_t)rows,(uint8_t)cols,(uint8_t)arg};
  if(!SizeGood(page->grid,type,b.row,b.col,rows,cols)||!tio_board_block_ok(page,&b,replace))continue;
  *out=b;return true;
 }
 return false;
}
bool tio_board_fit(const TIOBoardPage *page,unsigned row,unsigned col,int replace,unsigned type,unsigned arg,TBBlock *out){
 TBGridDef g;
 if(!tb_grid_def(page->grid,&g)||row>=g.rows||col>=g.cols||type>=TB_BLK_KINDS||arg>UINT8_MAX)return false;
 if(!tio_board_is_info(type))return PlaceOf(page,row,col,1,1,replace,type,arg,out);
 for(unsigned cells=1;cells<=(unsigned)g.rows*g.cols;cells++)for(unsigned r=1;r<=g.rows;r++)
  if(cells%r==0&&cells/r<=g.cols&&PlaceOf(page,row,col,r,cells/r,replace,type,arg,out))return true;
 return false;
}
bool tio_board_choose(TIOBoardPage *page,unsigned row,unsigned col,unsigned type,unsigned arg){
 int i=tio_board_block_at(page,row,col);TBBlock b;
 if(i>=0){
  const TBBlock *old=&page->block[i];
  if(old->type==type&&(old->arg==arg||type==TB_BLK_CLOCK))return true;
  row=old->row;col=old->col;
 }
 return tio_board_fit(page,row,col,i,type,arg,&b)&&tio_board_block_put(page,&b,i);
}
unsigned tio_board_sizes(const TIOBoardPage *page,int i,TBBlock out[TB_REC_BLOCKS_MAX]){
 TBGridDef g;unsigned n=0;
 if(i<0||i>=page->n||!tb_grid_def(page->grid,&g))return 0;
 TBBlock own=page->block[i];
 if(!tio_board_is_info(own.type)){out[0]=own;return 1;}
 for(unsigned cells=1;cells<=(unsigned)g.rows*g.cols;cells++)for(unsigned r=1;r<=g.rows;r++){
  if(cells%r||cells/r>g.cols)continue;
  TBBlock b=own;
  if((r==own.rows&&cells/r==own.cols)||PlaceOf(page,own.row,own.col,r,cells/r,i,own.type,own.arg,&b))out[n++]=b;
 }
 return n;
}
bool tio_board_resize(TIOBoardPage *page,int i,unsigned rows,unsigned cols){
 TBBlock size[TB_REC_BLOCKS_MAX];unsigned n=tio_board_sizes(page,i,size);
 for(unsigned k=0;k<n;k++)if(size[k].rows==rows&&size[k].cols==cols)return tio_board_block_put(page,&size[k],i);
 return false;
}
bool tio_board_block_clock_ok(const TIOBoardPage *page,int i,unsigned style){
 TBRect r;
 if(i<0||i>=page->n||page->block[i].type!=TB_BLK_CLOCK||style>TB_STYLE_ANALOGUE)return false;
 const TBBlock *b=&page->block[i];
 return style==TB_STYLE_MAIN||(tb_span(page->grid,b->row,b->col,b->rows,b->cols,&r)&&tb_clock_fit(style,r.w,r.h).style==style);
}
bool tio_board_block_clock_set(TIOBoardPage *page,int i,unsigned style){
 if(!tio_board_block_clock_ok(page,i,style))return false;
 TBBlock b=page->block[i];b.arg=(uint8_t)style;
 return tio_board_block_put(page,&b,i);
}

#pragma mark Pages

/* The blocks in the new grid. Roomy: each with its own size where that fits. Close: with the least it needs, and its own size again once all
 * have a place and the cells beside it are free. Large first: close, and what needs several cells chooses before the others. Returns how many
 * found no place. */
enum { ROOMY, CLOSE, LARGE_FIRST, WAYS };
static unsigned Arrange(const TIOBoardPage *page,unsigned grid,int way,TIOBoardPage *to){
 TIOBoardPage work={0};int order[TB_REC_BLOCKS_MAX],at[TB_REC_BLOCKS_MAX];unsigned gone=0;
 TBGridDef g,was;(void)tb_grid_def(grid,&g);
 work.grid=(uint8_t)grid;work.title=page->title;work.status=page->status;
 /* The page had no row for the time and names none: it gets the time with the row, as a page added here has it. No page of the app sets it. */
 if(tb_grid_def(page->grid,&was)&&was.frame==TB_FRAME_FULL&&g.frame!=TB_FRAME_FULL&&TB_STATUS_LABEL(work.status)==TB_STATUS_NONE)work.status|=TB_STATUS_TIME;
 for(int i=0;i<page->n;i++){   /* in reading order; at: the block's index in work, -1 while it has no place */
  int k=i;at[i]=-1;
  for(;k>0;k--){
   const TBBlock *a=&page->block[order[k-1]],*b=&page->block[i];
   if(a->row<b->row||(a->row==b->row&&a->col<b->col))break;
   order[k]=order[k-1];
  }
  order[k]=i;
 }
 for(int large=way==LARGE_FIRST;large>=0;large--)for(int pass=0;pass<2;pass++)for(int k=0;k<page->n;k++){
  int i=order[k];const TBBlock *old=&page->block[i];unsigned rows,cols;TBBlock b=*old;
  tio_board_need(grid,old->type,&rows,&cols);
  if(at[i]>=0||(large&&rows*cols==1))continue;
  for(int size=way!=ROOMY;size<2&&at[i]<0;size++){   /* its own size, then the least it needs */
   if(size){b.rows=(uint8_t)rows;b.cols=(uint8_t)cols;}
   for(unsigned cell=0;cell<(pass?(unsigned)g.rows*g.cols:1u)&&at[i]<0;cell++){
    if(pass){b.row=(uint8_t)(cell/g.cols);b.col=(uint8_t)(cell%g.cols);}
    if(SizeGood(grid,b.type,b.row,b.col,b.rows,b.cols)&&tio_board_block_put(&work,&b,-1))at[i]=work.n-1;
   }
  }
 }
 for(int k=0;way!=ROOMY&&k<page->n;k++){
  int i=order[k];if(at[i]<0)continue;
  TBBlock b=work.block[at[i]];b.rows=page->block[i].rows;b.cols=page->block[i].cols;
  if(SizeGood(grid,b.type,b.row,b.col,b.rows,b.cols))(void)tio_board_block_put(&work,&b,at[i]);   /* refused where another block is in the way */
 }
 *to=work;to->n=0;memset(to->block,0,sizeof to->block);
 for(int i=0;i<page->n;i++)if(at[i]>=0)to->block[to->n++]=work.block[at[i]];else gone++;   /* in the order they had */
 return gone;
}
unsigned tio_board_regrid(const TIOBoardPage *page,unsigned grid,TIOBoardPage *to){
 TIOBoardPage other;TBGridDef g;
 if(grid==page->grid||!tb_grid_def(grid,&g)||page->n>TB_REC_BLOCKS_MAX){*to=*page;return 0;}
 unsigned gone=Arrange(page,grid,ROOMY,to);
 for(int way=CLOSE;way<WAYS&&gone;way++){unsigned n=Arrange(page,grid,way,&other);if(n<gone){*to=other;gone=n;}}
 return gone;
}
bool tio_board_page_place(TIOBoardLayout *l,int side,int from,int toSide,int to){
 if(side==toSide)return tio_board_page_move(l,side,from,to);
 if((side!=TIO_SIDE_LEFT&&side!=TIO_SIDE_RIGHT)||(toSide!=TIO_SIDE_LEFT&&toSide!=TIO_SIDE_RIGHT))return false;
 int have=side==TIO_SIDE_LEFT?l->nl:l->nr,there=toSide==TIO_SIDE_LEFT?l->nl:l->nr;
 if(from<0||from>=have||there>=(int)TB_REC_SIDE_MAX||to<0||to>there)return false;
 TIOBoardPage moved=(side==TIO_SIDE_LEFT?l->left:l->right)[from];
 int i=tio_board_page_add(l,toSide,moved.grid);
 if(i<0)return false;
 (toSide==TIO_SIDE_LEFT?l->left:l->right)[i]=moved;
 return tio_board_page_move(l,toSide,i,to)&&tio_board_page_remove(l,side,from);
}
bool tio_board_page_step(TIOBoardLayout *l,int *side,int *i,int by){
 int toSide=*side,to=*i+by;
 if(by!=1&&by!=-1)return false;
 if(*side==TIO_SIDE_LEFT&&to>=l->nl){toSide=TIO_SIDE_RIGHT;to=0;}
 else if(*side==TIO_SIDE_RIGHT&&to<0){toSide=TIO_SIDE_LEFT;to=l->nl;}
 if(!tio_board_page_place(l,*side,*i,toSide,to))return false;
 *side=toSide;*i=to;
 return true;
}

#pragma mark Main

unsigned tio_board_clock_size(const TIOBoardLayout *l){
 if(l->clock[2]==TB_POS_TOP)return TB_SIZE_S;
 return l->clock[1]==TB_SIZE_S?TB_SIZE_M:l->clock[1];
}
TIOBoardClockFit tio_board_clock_fit(unsigned style,unsigned size,unsigned pos){
 TIOBoardLayout l={.clock={(uint8_t)style,(uint8_t)size,(uint8_t)pos,0}};
 TBClockPick p=tio_board_clock_drawn(&l);
 if(p.style==style&&p.size==size)return TIO_BOARD_CLOCK_OK;
 p=tb_clock_resolve(style,size);
 return p.style!=style||p.size!=size||size==TB_SIZE_S?TIO_BOARD_CLOCK_NO_SIZE:TIO_BOARD_CLOCK_TOO_WIDE;
}
/* The clock with another style or position: its size stays, else it takes the next smaller one that is drawn there, else the next larger. */
static bool SetClock(TIOBoardLayout *l,unsigned style,unsigned pos,bool *resized){
 TIOBoardLayout next=*l;
 *resized=false;
 if(style<TB_STYLE_SOLID||style>TB_STYLE_ANALOGUE||pos>TB_POS_TOP)return false;
 next.clock[0]=(uint8_t)style;next.clock[2]=(uint8_t)pos;
 if(pos!=TB_POS_TOP){
  unsigned want=tio_board_clock_size(&next);int size=-1;
  for(int s=(int)want;s>=TB_SIZE_M&&size<0;s--)if(tio_board_clock_fit(style,(unsigned)s,pos)==TIO_BOARD_CLOCK_OK)size=s;
  for(unsigned s=want+1;s<=TB_SIZE_XL&&size<0;s++)if(tio_board_clock_fit(style,s,pos)==TIO_BOARD_CLOCK_OK)size=(int)s;
  if(size<0)return false;
  if((unsigned)size!=want){next.clock[1]=(uint8_t)size;*resized=true;}
 }
 *l=next;
 return true;
}
bool tio_board_set_clock_style(TIOBoardLayout *l,unsigned style,bool *resized){
 *resized=false;
 return l->clock[2]!=TB_POS_TOP&&SetClock(l,style,l->clock[2],resized);
}
bool tio_board_set_clock_size(TIOBoardLayout *l,unsigned size){
 if(l->clock[2]==TB_POS_TOP||size<TB_SIZE_M||size>TB_SIZE_XL||tio_board_clock_fit(l->clock[0],size,l->clock[2])!=TIO_BOARD_CLOCK_OK)return false;
 l->clock[1]=(uint8_t)size;
 return true;
}
bool tio_board_set_clock_position(TIOBoardLayout *l,unsigned pos,bool *resized){return SetClock(l,l->clock[0],pos,resized);}
bool tio_board_clock_shown(const TIOBoardLayout *l){return !(l->items&TB_ITEM_CLOCK_HIDDEN);}
void tio_board_set_clock_shown(TIOBoardLayout *l,bool on){l->items=(uint16_t)(on?l->items&~TB_ITEM_CLOCK_HIDDEN:l->items|TB_ITEM_CLOCK_HIDDEN);}
bool tio_board_clock_24h(const TIOBoardLayout *l){return !(l->clock[3]&TB_FMT_12H);}
void tio_board_set_clock_24h(TIOBoardLayout *l,bool on){l->clock[3]=(uint8_t)(on?l->clock[3]&~TB_FMT_12H:l->clock[3]|TB_FMT_12H);}
bool tio_board_item(const TIOBoardLayout *l,unsigned item){
 return (l->items&item)&&!(item==TB_ITEM_DATE&&(l->clock[3]&TB_FMT_NO_DATE));
}
void tio_board_set_item(TIOBoardLayout *l,unsigned item,bool on){
 l->items=(uint16_t)(on?l->items|item:l->items&~item);
 if(item==TB_ITEM_DATE&&on)l->clock[3]&=(uint8_t)~TB_FMT_NO_DATE;
}
unsigned tio_board_countdown(const TIOBoardLayout *l){return l->items&TB_ITEM_SOON?l->soon:0;}
bool tio_board_set_countdown(TIOBoardLayout *l,unsigned minutes){
 if(minutes>TB_SOON_MAX)return false;
 tio_board_set_item(l,TB_ITEM_SOON,minutes>0);
 if(minutes)l->soon=(uint8_t)minutes;
 return true;
}

#pragma mark Controls

const uint8_t tio_board_ends[TIO_BOARD_ENDS][2]={{TB_BEYOND_NONE,0},{TB_BEYOND_LIST,0},{TB_BEYOND_DOWN,0},{TB_BEYOND_UP,0},
 {TB_BEYOND_APP,TB_APP_RECORDER},{TB_BEYOND_APP,TB_APP_CAPTIONS},{TB_BEYOND_APP,TB_APP_ASSIST},{TB_BEYOND_APP,TB_APP_PROMPTER},
 {TB_BEYOND_APP,TB_APP_TODO},{TB_BEYOND_APP,TB_APP_MEMORY},{TB_BEYOND_APP,TB_APP_MAPS}};
bool tio_board_set_end(TIOBoardLayout *l,int side,unsigned kind,unsigned arg){
 if((side!=TIO_SIDE_LEFT&&side!=TIO_SIDE_RIGHT)||!tb_beyond_ok(kind,arg))return false;
 uint8_t *end=side==TIO_SIDE_LEFT?l->beyond_l:l->beyond_r;
 end[0]=(uint8_t)kind;end[1]=(uint8_t)arg;
 return true;
}
bool tio_board_hold_last_app(const TIOBoardLayout *l){return l->flags&TB_FLAG_HOLD_APP;}
void tio_board_set_hold_last_app(TIOBoardLayout *l,bool on){l->flags=(uint8_t)(on?l->flags|TB_FLAG_HOLD_APP:l->flags&~TB_FLAG_HOLD_APP);}
bool tio_board_click_more(const TIOBoardLayout *l){return l->n2&&(l->flags&TB_FLAG_LAYER2);}
bool tio_board_set_click_more(TIOBoardLayout *l,bool on){
 if(!l->n2)return false;
 l->flags=(uint8_t)(on?l->flags|TB_FLAG_LAYER2:l->flags&~TB_FLAG_LAYER2);
 return true;
}
bool tio_board_has_kept_parts(const TIOBoardLayout *l){return l->n2||l->main_mode||l->slot[0][0]||l->slot[1][0];}
