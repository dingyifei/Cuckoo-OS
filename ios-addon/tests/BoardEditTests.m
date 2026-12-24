/* The rules of the Dashboard pages (BoardEdit.h): where a block goes and how large it is, what a page's blocks do when its grid changes, a page
 * taken across Main, and the clocks of Main. First tables, then twenty thousand random edits on random layouts: every result is one that the
 * glasses take, nothing beside the edited part changes, and no block goes without being counted. Another grid on random pages: no block is lost
 * that has room, and none moves or shrinks without need. */
#import <Foundation/Foundation.h>
#include "BoardEdit.h"
#include <stdlib.h>
#include <string.h>

static unsigned Checks;
#define CHECK(c,...) do{Checks++;if(!(c)){fprintf(stderr,"%s:%d: CHECK(%s) ",__FILE__,__LINE__,#c);fprintf(stderr,"" __VA_ARGS__);fprintf(stderr,"\n");exit(1);}}while(0)
static bool Good(const TIOBoardLayout *l){uint8_t out[TB_REC_MAX];return tio_board_encode(l,0,out,NULL,NULL)>0;}
static TIOBoardPage Page(unsigned grid){TIOBoardPage p={0};p.grid=(uint8_t)grid;p.status=TB_STATUS_TIME;return p;}
static bool Is(TBBlock b,unsigned row,unsigned col,unsigned rows,unsigned cols){return b.row==row&&b.col==col&&b.rows==rows&&b.cols==cols;}

/* ---- blocks ---- */
static void Needs(void){
 /* A list: the least rows and columns in which its title and three rows stay inside. */
 static const uint8_t list[TB_GRID_COUNT][2]={[TB_GRID_1X2]={1,1},[TB_GRID_2X1]={2,1},[TB_GRID_2X2]={2,1},[TB_GRID_2X4]={2,2},[TB_GRID_4X2]={4,1},[TB_GRID_3X3]={3,2},[TB_GRID_4X4]={4,2}};
 for(unsigned g=0;g<TB_GRID_COUNT;g++)for(unsigned t=0;t<TB_BLK_KINDS;t++){
  unsigned rows=0,cols=0;tio_board_need(g,t,&rows,&cols);
  bool l=t==TB_BLK_TODO_LIST||t==TB_BLK_SCHED_LIST;
  CHECK(rows==(l?list[g][0]:1)&&cols==(l?list[g][1]:1),"grid %u kind %u: %u x %u",g,t,rows,cols);
  TBRect r;CHECK(tb_span(g,0,0,rows,cols,&r)&&(!l||(r.w>=224&&r.h>=144)),"grid %u: %d x %d",g,r.w,r.h);
 }
 CHECK(TIO_BOARD_LIST_H==144);
}
/* The least height of a list in the editor is the height that the glasses draw with all three rows, in a block of that height and in a higher
 * one. In the lowest block they accept, which the editor doesn't offer, they draw two rows. */
int board_list_drawn(bool todo,int height);
static void ListAsDrawn(void){
 static const int blocks[][2]={{TB_LIST_MIN_H,TIO_BOARD_LIST_H-TB_LIST_PITCH},{TIO_BOARD_LIST_H,TIO_BOARD_LIST_H},{156,TIO_BOARD_LIST_H}};
 for(unsigned todo=0;todo<2;todo++)for(unsigned i=0;i<3;i++){int drawn=board_list_drawn(todo,blocks[i][0]);CHECK(drawn==blocks[i][1],"a list is drawn %d px high in a block of %d, not %d",drawn,blocks[i][0],blocks[i][1]);}
}
static void Fits(void){
 TBBlock b;TIOBoardPage p=Page(TB_GRID_2X4);
 CHECK(tio_board_fit(&p,1,3,-1,TB_BLK_SHORTCUT,TB_APP_MAPS,&b)&&Is(b,1,3,1,1)&&b.arg==TB_APP_MAPS);
 CHECK(tio_board_fit(&p,1,2,-1,TB_BLK_DATE,0,&b)&&Is(b,1,2,1,1));
 /* A list over the tapped cell: up as far as it must, left only when the right end or another block is in the way. */
 CHECK(tio_board_fit(&p,1,1,-1,TB_BLK_TODO_LIST,0,&b)&&Is(b,0,1,2,2));
 CHECK(tio_board_fit(&p,0,3,-1,TB_BLK_TODO_LIST,0,&b)&&Is(b,0,2,2,2));
 CHECK(tio_board_choose(&p,0,2,TB_BLK_BATTERY,0)&&p.n==1);
 CHECK(tio_board_fit(&p,0,1,-1,TB_BLK_SCHED_LIST,0,&b)&&Is(b,0,0,2,2));
 CHECK(!tio_board_fit(&p,0,3,-1,TB_BLK_SCHED_LIST,0,&b)&&!tio_board_choose(&p,0,3,TB_BLK_SCHED_LIST,0)&&p.n==1);
 /* The block being replaced counts as empty. */
 CHECK(!tio_board_fit(&p,0,2,-1,TB_BLK_SCHED_LIST,0,&b)&&tio_board_fit(&p,0,2,0,TB_BLK_SCHED_LIST,0,&b)&&Is(b,0,2,2,2));
 CHECK(tio_board_choose(&p,0,2,TB_BLK_SCHED_LIST,0)&&p.n==1&&Is(p.block[0],0,2,2,2));
 CHECK(tio_board_block_at(&p,1,3)==0&&tio_board_block_at(&p,1,1)==-1);
 /* From a cell in the middle of a block the choice still goes to its top left cell; the same choice again changes nothing. */
 CHECK(tio_board_choose(&p,1,3,TB_BLK_SCHED_LIST,0)&&Is(p.block[0],0,2,2,2));
 CHECK(tio_board_choose(&p,1,3,TB_BLK_SHORTCUT,TB_APP_MUSIC)&&p.n==1&&Is(p.block[0],0,2,1,1));
 /* What the glasses have no such block for. */
 CHECK(!tio_board_choose(&p,0,0,TB_BLK_SHORTCUT,TB_APPS)&&!tio_board_choose(&p,0,0,TB_BLK_ACTION,3)&&!tio_board_choose(&p,0,0,TB_BLK_KINDS,0)&&!tio_board_choose(&p,2,0,TB_BLK_DATE,0)&&p.n==1);
 CHECK(!tio_board_is_info(TB_BLK_SHORTCUT)&&!tio_board_is_info(TB_BLK_ACTION)&&!tio_board_is_info(TB_BLK_KINDS)&&tio_board_is_info(TB_BLK_CLOCK)&&tio_board_is_info(TB_BLK_COUNT));
}
static void Sizes(void){
 TBBlock s[TB_REC_BLOCKS_MAX];TIOBoardPage p=Page(TB_GRID_2X4);
 CHECK(tio_board_choose(&p,0,0,TB_BLK_CLOCK,TB_STYLE_PIXEL)&&tio_board_choose(&p,0,2,TB_BLK_SHORTCUT,TB_APP_MUSIC));
 CHECK(tio_board_sizes(&p,0,s)==4&&Is(s[0],0,0,1,1)&&Is(s[1],0,0,1,2)&&Is(s[2],0,0,2,1)&&Is(s[3],0,0,2,2));
 CHECK(tio_board_sizes(&p,1,s)==1&&tio_board_sizes(&p,2,s)==0);
 CHECK(!tio_board_resize(&p,0,1,3)&&tio_board_resize(&p,0,2,2)&&Is(p.block[0],0,0,2,2)&&p.block[0].arg==TB_STYLE_PIXEL);
 CHECK(tio_board_choose(&p,1,1,TB_BLK_CLOCK,TB_STYLE_MAIN)&&p.block[0].arg==TB_STYLE_PIXEL&&Is(p.block[0],0,0,2,2));
 CHECK(!tio_board_resize(&p,1,2,1));
 /* A list that another app made smaller than this one offers keeps its size among the choices. */
 p=Page(TB_GRID_4X4);p.block[p.n++]=(TBBlock){TB_BLK_TODO_LIST,0,0,3,2,0};
 CHECK(tb_check_size(p.grid,&p.block[0]));
 unsigned n=tio_board_sizes(&p,0,s);CHECK(n==4&&Is(s[0],0,0,3,2)&&Is(s[1],0,0,4,2)&&Is(s[2],0,0,4,3)&&Is(s[3],0,0,4,4),"%u",n);
 /* A clock's style needs its room. In one cell of 2 x 4 these are the ones that do not fit. */
 p=Page(TB_GRID_2X4);CHECK(tio_board_choose(&p,0,0,TB_BLK_CLOCK,TB_STYLE_MAIN));
 for(unsigned style=0;style<=TB_STYLE_ANALOGUE;style++){
  bool no=style==TB_STYLE_SOLID||style==TB_STYLE_HOLLOW||style==TB_STYLE_SEGMENT||style==TB_STYLE_ANALOGUE;
  TIOBoardPage q=p;CHECK(tio_board_block_clock_ok(&p,0,style)==!no&&tio_board_block_clock_set(&q,0,style)==!no&&q.block[0].arg==(no?0:style),"style %u",style);
 }
 CHECK(!tio_board_block_clock_ok(&p,0,TB_STYLE_ANALOGUE+1)&&tio_board_resize(&p,0,2,2)&&tio_board_block_clock_set(&p,0,TB_STYLE_ANALOGUE));
}

/* ---- another grid ---- */
static void Regrid(void){
 TIOBoardLayout l;TIOBoardPage to;tio_board_default(&l);
 TIOBoardPage tools=l.left[1];CHECK(tools.grid==TB_GRID_2X4&&tools.n==8);
 CHECK(tio_board_regrid(&tools,TB_GRID_4X2,&to)==0&&to.n==8&&to.grid==TB_GRID_4X2&&to.title==tools.title&&to.status==tools.status);
 for(int i=0;i<8;i++){   /* in their order; what had a cell in the new grid still has it */
  const TBBlock *a=&tools.block[i],*b=&to.block[i];CHECK(a->type==b->type&&a->arg==b->arg);
  if(a->col<2)CHECK(a->row==b->row&&a->col==b->col);else CHECK(b->row>=2);
 }
 CHECK(tio_board_regrid(&tools,TB_GRID_2X2,&to)==4&&to.n==4&&to.block[0].arg==TB_APP_RECORDER&&to.block[1].arg==TB_APP_CAPTIONS&&to.block[2].arg==TB_APP_FOCUS&&to.block[3].arg==TB_APP_NAVIGATE);
 CHECK(tio_board_regrid(&tools,TB_GRID_2X4,&to)==0&&!memcmp(&to,&tools,sizeof to)&&tio_board_regrid(&tools,TB_GRID_COUNT,&to)==0&&!memcmp(&to,&tools,sizeof to));
 /* Two lists side by side grow with the cells, each in its half. */
 TIOBoardPage today=l.right[0];
 CHECK(tio_board_regrid(&today,TB_GRID_2X2,&to)==0&&Is(to.block[0],0,0,2,1)&&Is(to.block[1],0,1,2,1));
 /* In 2 x 4 the first list takes the columns that the second one began in; that one goes to the free half. */
 CHECK(tio_board_regrid(&today,TB_GRID_2X4,&to)==0&&Is(to.block[0],0,0,2,2)&&Is(to.block[1],0,2,2,2));
 /* Three columns have no room for two. */
 CHECK(tio_board_regrid(&today,TB_GRID_3X3,&to)==1&&to.n==1&&to.block[0].type==TB_BLK_TODO_LIST&&Is(to.block[0],0,0,3,2));
 /* A block that is larger than the new grid takes the least it needs. */
 TIOBoardPage p=Page(TB_GRID_4X4);p.block[p.n++]=(TBBlock){TB_BLK_DATE,0,0,1,4,0};p.block[p.n++]=(TBBlock){TB_BLK_CLOCK,2,0,2,2,TB_STYLE_ANALOGUE};
 CHECK(tio_board_regrid(&p,TB_GRID_2X2,&to)==0&&Is(to.block[0],0,0,1,1)&&to.block[1].arg==TB_STYLE_ANALOGUE&&Is(to.block[1],0,1,1,1));
 /* What has no room is found from the top left on, not in the order in which the blocks were placed. */
 p=Page(TB_GRID_2X4);for(int i=0;i<4;i++)p.block[p.n++]=(TBBlock){TB_BLK_SHORTCUT,1,(uint8_t)(3-i),1,1,(uint8_t)(TB_APP_NONE+4-i)};
 CHECK(tio_board_regrid(&p,TB_GRID_1X2,&to)==2&&to.n==2&&to.block[0].arg==TB_APP_NONE+2&&Is(to.block[0],0,1,1,1)&&to.block[1].arg==TB_APP_NONE+1&&Is(to.block[1],0,0,1,1));
 /* The built-in 4 x 2 page has no row for the time and names none. In a grid that has the row it shows the time, like a page added here; its other
  * bits stay, and so does every label where the old grid had the row or the new one has none. */
 p=l.right[1];CHECK(p.grid==TB_GRID_4X2&&TB_STATUS_LABEL(p.status)==TB_STATUS_NONE);
 for(unsigned grid=0;grid<TB_GRID_COUNT;grid++)for(unsigned mode=0;mode<4;mode++){
  p.status=(uint8_t)(mode<<2);tio_board_regrid(&p,grid,&to);bool row=grid!=TB_GRID_4X2&&grid!=TB_GRID_3X3;
  CHECK(to.status==(mode<<2|(row?TB_STATUS_TIME:TB_STATUS_NONE)),"grid %u: status %u",grid,to.status);
 }
 p.status=TB_STATUS_BATTERY;tio_board_regrid(&p,TB_GRID_2X4,&to);CHECK(to.status==TB_STATUS_BATTERY);
 p=tools;p.status=TB_STATUS_NONE;tio_board_regrid(&p,TB_GRID_2X2,&to);CHECK(to.status==TB_STATUS_NONE);
 p=l.right[2];CHECK(p.n==15);unsigned gone=tio_board_regrid(&p,TB_GRID_1X2,&to);CHECK(gone==13&&to.n==2);
 /* A list makes room for the tiles beside it: it needs one column of 2 x 2 and of 4 x 2, and does not grow over them. */
 p=Page(TB_GRID_2X4);p.block[p.n++]=(TBBlock){TB_BLK_TODO_LIST,0,0,2,2,0};p.block[p.n++]=(TBBlock){TB_BLK_SHORTCUT,0,2,1,1,TB_APP_RECORDER};p.block[p.n++]=(TBBlock){TB_BLK_SHORTCUT,0,3,1,1,TB_APP_CAPTIONS};
 gone=tio_board_regrid(&p,TB_GRID_2X2,&to);CHECK(gone==0&&to.n==3&&Is(to.block[0],0,0,2,1)&&Is(to.block[1],0,1,1,1)&&Is(to.block[2],1,1,1,1)&&to.block[1].arg==TB_APP_RECORDER,"%u gone",gone);
 for(int i=0;i<2;i++)p.block[p.n++]=(TBBlock){TB_BLK_SHORTCUT,1,(uint8_t)(2+i),1,1,(uint8_t)(TB_APP_FOCUS+i)};
 gone=tio_board_regrid(&p,TB_GRID_2X2,&to);CHECK(gone==2&&to.n==3&&Is(to.block[0],0,0,2,1),"%u gone",gone);
 p=Page(TB_GRID_4X4);p.block[p.n++]=(TBBlock){TB_BLK_SCHED_LIST,0,0,4,2,0};for(int i=0;i<8;i++)p.block[p.n++]=(TBBlock){TB_BLK_SHORTCUT,(uint8_t)(i/2),(uint8_t)(2+i%2),1,1,(uint8_t)(1+i)};
 gone=tio_board_regrid(&p,TB_GRID_4X2,&to);CHECK(gone==4&&to.n==5&&Is(to.block[0],0,0,4,1),"%u gone",gone);
 /* Without the tiles it has its old size; and so has a block that need not make room. */
 p.n=1;CHECK(tio_board_regrid(&p,TB_GRID_4X2,&to)==0&&Is(to.block[0],0,0,4,2));
 p=Page(TB_GRID_4X4);p.block[p.n++]=(TBBlock){TB_BLK_TODO_LIST,0,0,4,2,0};p.block[p.n++]=(TBBlock){TB_BLK_SHORTCUT,0,2,1,1,TB_APP_MAPS};p.block[p.n++]=(TBBlock){TB_BLK_DATE,1,2,2,1,0};
 CHECK(tio_board_regrid(&p,TB_GRID_4X2,&to)==0&&Is(to.block[0],0,0,4,1)&&Is(to.block[1],0,1,1,1)&&Is(to.block[2],1,1,2,1));
 /* Three tiles over a list: in 4 x 4 the list needs two whole columns, so a tile leaves its cell. */
 p=Page(TB_GRID_3X3);p.block[p.n++]=(TBBlock){TB_BLK_TODO_LIST,1,0,2,3,0};for(int i=0;i<3;i++)p.block[p.n++]=(TBBlock){TB_BLK_SHORTCUT,0,(uint8_t)i,1,1,(uint8_t)(1+i)};
 gone=tio_board_regrid(&p,TB_GRID_4X4,&to);CHECK(gone==0&&to.n==4&&Is(to.block[0],0,0,4,2)&&Is(to.block[3],0,2,1,1),"%u gone",gone);
}

/* ---- pages ---- */
static void Pages(void){
 TIOBoardLayout l,was;tio_board_default(&l);was=l;   /* Quick, Tools | Main | Today, 4 x 2, Apps */
 CHECK(!tio_board_page_place(&l,TIO_SIDE_LEFT,0,TIO_SIDE_RIGHT,0)&&!memcmp(&l,&was,sizeof l));   /* the right side is full */
 int side=TIO_SIDE_LEFT,i=1;CHECK(!tio_board_page_step(&l,&side,&i,1)&&side==TIO_SIDE_LEFT&&i==1);
 side=TIO_SIDE_RIGHT;i=2;CHECK(!tio_board_page_step(&l,&side,&i,1));
 CHECK(tio_board_page_step(&l,&side,&i,-1)&&i==1&&l.right[1].title==TB_TITLE_APPS);
 CHECK(tio_board_page_step(&l,&side,&i,-1)&&i==0&&side==TIO_SIDE_RIGHT);
 CHECK(tio_board_page_step(&l,&side,&i,-1)&&side==TIO_SIDE_LEFT&&i==2&&l.nl==3&&l.nr==2&&l.left[2].title==TB_TITLE_APPS&&l.left[0].title==TB_TITLE_QUICK&&l.right[0].title==TB_TITLE_TODAY);
 CHECK(Good(&l)&&!tio_board_page_step(&l,&side,&i,2)&&!tio_board_page_step(&l,&side,&i,0));
 CHECK(tio_board_page_step(&l,&side,&i,1)&&side==TIO_SIDE_RIGHT&&i==0&&l.nl==2&&l.right[0].title==TB_TITLE_APPS&&l.right[1].title==TB_TITLE_TODAY);
 side=TIO_SIDE_LEFT;i=0;CHECK(!tio_board_page_step(&l,&side,&i,-1));
 CHECK(!tio_board_page_place(&l,TIO_SIDE_RIGHT,0,TIO_SIDE_LEFT,3)&&!tio_board_page_place(&l,TIO_SIDE_RIGHT,3,TIO_SIDE_LEFT,0)&&!tio_board_page_place(&l,2,0,TIO_SIDE_LEFT,0));
 CHECK(tio_board_page_place(&l,TIO_SIDE_RIGHT,0,TIO_SIDE_LEFT,1)&&l.left[1].title==TB_TITLE_APPS&&l.left[2].title==TB_TITLE_TOOLS&&l.nr==2&&Good(&l));
}

/* ---- Main ---- */
static void Clocks(void){
 for(unsigned pos=0;pos<=TB_POS_TOP;pos++)for(unsigned style=TB_STYLE_SOLID;style<=TB_STYLE_ANALOGUE;style++)for(unsigned size=TB_SIZE_M;size<=TB_SIZE_XL;size++){
  bool column=pos>=TB_POS_LEFT&&pos<=TB_POS_BOTTOM_RIGHT,wide=column&&size==TB_SIZE_XL&&style==TB_STYLE_PIXEL;   /* hollow is 212 px wide on the glasses */
  bool none=size==TB_SIZE_M&&(style==TB_STYLE_HOLLOW||style==TB_STYLE_ANALOGUE);
  if(pos==TB_POS_TOP)continue;
  CHECK(tio_board_clock_fit(style,size,pos)==(none?TIO_BOARD_CLOCK_NO_SIZE:wide?TIO_BOARD_CLOCK_TOO_WIDE:TIO_BOARD_CLOCK_OK),"style %u size %u position %u",style,size,pos);
 }
 TIOBoardLayout l,was;bool resized=true;tio_board_default(&l);
 CHECK(tio_board_clock_size(&l)==TB_SIZE_L&&tio_board_set_clock_size(&l,TB_SIZE_XL)&&tio_board_set_clock_position(&l,TB_POS_LEFT,&resized)&&resized&&l.clock[1]==TB_SIZE_L);
 CHECK(!tio_board_set_clock_size(&l,TB_SIZE_XL)&&!tio_board_set_clock_size(&l,TB_SIZE_S)&&l.clock[1]==TB_SIZE_L);
 CHECK(tio_board_set_clock_size(&l,TB_SIZE_M)&&tio_board_set_clock_style(&l,TB_STYLE_HOLLOW,&resized)&&resized&&l.clock[1]==TB_SIZE_L);
 CHECK(tio_board_set_clock_style(&l,TB_STYLE_THIN,&resized)&&!resized&&l.clock[0]==TB_STYLE_THIN&&l.clock[1]==TB_SIZE_L);
 CHECK(!tio_board_set_clock_style(&l,0,&resized)&&!tio_board_set_clock_style(&l,8,&resized)&&!tio_board_set_clock_position(&l,8,&resized));
 /* To the top and back: only the position moves. */
 CHECK(tio_board_set_clock_style(&l,TB_STYLE_HOLLOW,&resized)&&!resized);was=l;
 CHECK(tio_board_set_clock_position(&l,TB_POS_TOP,&resized)&&!resized&&l.clock[0]==TB_STYLE_HOLLOW&&l.clock[1]==TB_SIZE_L&&tio_board_clock_size(&l)==TB_SIZE_S);
 CHECK(!tio_board_set_clock_style(&l,TB_STYLE_THIN,&resized)&&!tio_board_set_clock_size(&l,TB_SIZE_M));
 CHECK(tio_board_set_clock_position(&l,TB_POS_LEFT,&resized)&&!resized&&!memcmp(&l,&was,sizeof l));
 /* A small clock from elsewhere is drawn as a medium one. */
 l.clock[1]=TB_SIZE_S;l.clock[0]=TB_STYLE_SOLID;CHECK(tio_board_clock_size(&l)==TB_SIZE_M&&tio_board_set_clock_position(&l,TB_POS_CENTRE,&resized)&&!resized);
 CHECK(tio_board_set_clock_style(&l,TB_STYLE_ANALOGUE,&resized)&&resized&&l.clock[1]==TB_SIZE_L);
}
static void Switches(void){
 TIOBoardLayout l,was;tio_board_default(&l);was=l;
 tio_board_set_clock_shown(&l,false);CHECK(!tio_board_clock_shown(&l)&&l.items==(was.items|0x4000));tio_board_set_clock_shown(&l,true);CHECK(tio_board_clock_shown(&l)&&!memcmp(&l,&was,sizeof l));
 l.clock[3]=TB_FMT_SECONDS|TB_FMT_DATE_UNDER;tio_board_set_clock_24h(&l,false);CHECK(!tio_board_clock_24h(&l)&&l.clock[3]==(TB_FMT_12H|TB_FMT_SECONDS|TB_FMT_DATE_UNDER));
 tio_board_set_clock_24h(&l,true);CHECK(tio_board_clock_24h(&l)&&l.clock[3]==(TB_FMT_SECONDS|TB_FMT_DATE_UNDER));
 /* The date has a second switch in the format. */
 l.clock[3]|=TB_FMT_NO_DATE;CHECK(!tio_board_item(&l,TB_ITEM_DATE)&&(l.items&TB_ITEM_DATE));
 tio_board_set_item(&l,TB_ITEM_DATE,true);CHECK(tio_board_item(&l,TB_ITEM_DATE)&&l.clock[3]==(TB_FMT_SECONDS|TB_FMT_DATE_UNDER));
 tio_board_set_item(&l,TB_ITEM_DATE,false);CHECK(!tio_board_item(&l,TB_ITEM_DATE)&&!(l.items&TB_ITEM_DATE)&&l.clock[3]==(TB_FMT_SECONDS|TB_FMT_DATE_UNDER));
 tio_board_set_item(&l,TB_ITEM_PLAY,true);CHECK(tio_board_item(&l,TB_ITEM_PLAY)&&(l.items&TB_ITEM_LINK));
 CHECK(tio_board_countdown(&l)==15&&tio_board_set_countdown(&l,0)&&!tio_board_countdown(&l)&&l.soon==15&&tio_board_set_countdown(&l,30)&&tio_board_countdown(&l)==30&&!tio_board_set_countdown(&l,121)&&l.soon==30);
 for(unsigned k=0;k<TIO_BOARD_ENDS;k++)CHECK(tio_board_set_end(&l,TIO_SIDE_RIGHT,tio_board_ends[k][0],tio_board_ends[k][1])&&Good(&l));
 for(unsigned kind=0;kind<=TB_BEYOND_UP;kind++)for(unsigned arg=0;arg<TB_APPS;arg++){   /* every end the glasses take, but the dial, is in the list */
  bool listed=false;for(unsigned k=0;k<TIO_BOARD_ENDS;k++)listed|=tio_board_ends[k][0]==kind&&tio_board_ends[k][1]==arg;
  CHECK(listed==tb_beyond_ok(kind,arg),"%u %u",kind,arg);
 }
 CHECK(l.beyond_r[0]==TB_BEYOND_APP&&l.beyond_r[1]==TB_APP_MAPS&&l.beyond_l[0]==TB_BEYOND_DOWN&&!tio_board_set_end(&l,TIO_SIDE_LEFT,TB_BEYOND_APP,TB_APP_MUSIC)&&!tio_board_set_end(&l,2,0,0));
 uint8_t flags=l.flags;CHECK(!tio_board_hold_last_app(&l));tio_board_set_hold_last_app(&l,true);CHECK(tio_board_hold_last_app(&l)&&l.flags==(flags|0x20));tio_board_set_hold_last_app(&l,false);CHECK(l.flags==flags);
 was=l;l.flags|=0x10;CHECK(!tio_board_click_more(&l)&&!tio_board_set_click_more(&l,false)&&l.flags==(was.flags|0x10));l.n2=1;l.layer2[0]=Page(TB_GRID_2X2);   /* the flag alone does nothing */
 CHECK(tio_board_click_more(&l)&&Good(&l)&&tio_board_set_click_more(&l,false)&&!tio_board_click_more(&l)&&l.flags==was.flags&&tio_board_set_click_more(&l,true)&&l.flags==(was.flags|0x10)&&Good(&l));l=was;
 CHECK(!tio_board_has_kept_parts(&l));l.slot[1][0]=TB_SLOT_UPPER;CHECK(tio_board_has_kept_parts(&l));l.slot[1][0]=0;l.n2=1;CHECK(tio_board_has_kept_parts(&l));l.n2=0;l.main_mode=1;CHECK(tio_board_has_kept_parts(&l));
}

/* ---- random edits ---- */
static uint32_t Seed=0x54425332;
static unsigned R(unsigned n){Seed^=Seed<<13;Seed^=Seed>>17;Seed^=Seed<<5;return Seed%n;}
static TIOBoardPage RandomPage(void){
 TIOBoardPage p=Page(R(TB_GRID_COUNT));TBGridDef g;tb_grid_def(p.grid,&g);
 p.title=(uint8_t)R(TB_TITLES);p.status=(uint8_t)(R(3)|R(4)<<2);
 for(unsigned tries=0;tries<30;tries++){
  TBBlock b={(uint8_t)R(TB_BLK_KINDS),(uint8_t)R(g.rows),(uint8_t)R(g.cols),1,1,0};
  if(!R(3))b.rows=(uint8_t)(1+R(g.rows-b.row));
  if(!R(3))b.cols=(uint8_t)(1+R(g.cols-b.col));
  b.arg=(uint8_t)(b.type==TB_BLK_SHORTCUT?1+R(TB_APPS-1):b.type==TB_BLK_ACTION?1+R(2):b.type==TB_BLK_CLOCK?R(8):0);
  (void)tio_board_block_put(&p,&b,-1);
 }
 return p;
}
static TIOBoardLayout RandomLayout(void){
 TIOBoardLayout l;tio_board_default(&l);
 l.flags=(uint8_t)R(64);l.items=(uint16_t)R(0x8000);l.soon=(uint8_t)R(121);l.edge[0]=(uint8_t)R(10);l.edge[1]=(uint8_t)(1+R(100));
 l.clock[0]=(uint8_t)(1+R(7));l.clock[1]=(uint8_t)R(4);l.clock[2]=(uint8_t)R(8);l.clock[3]=(uint8_t)R(16);
 if(R(2)){l.slot[0][0]=(uint8_t)(1+R(9));l.slot[0][1]=(uint8_t)(R(2)?TB_BLK_DATE:TB_BLK_SCHED_LIST);}
 if(!R(3)){l.main_mode=1;l.main_page=RandomPage();}
 memset(l.left,0,sizeof l.left);memset(l.right,0,sizeof l.right);
 l.nl=(uint8_t)R(4);l.nr=(uint8_t)R(4);l.n2=(uint8_t)R(5);
 for(unsigned i=0;i<l.nl;i++)l.left[i]=RandomPage();
 for(unsigned i=0;i<l.nr;i++)l.right[i]=RandomPage();
 for(unsigned i=0;i<l.n2;i++)l.layer2[i]=RandomPage();
 CHECK(Good(&l));return l;
}
/* How often a page has a block of this kind and arg, whatever its place. */
static unsigned Count(const TIOBoardPage *p,TBBlock b){unsigned n=0;for(int i=0;i<p->n;i++)n+=p->block[i].type==b.type&&p->block[i].arg==b.arg;return n;}
static bool SamePlace(TBBlock a,TBBlock b){return a.type==b.type&&a.arg==b.arg&&Is(a,b.row,b.col,b.rows,b.cols);}

/* The app could put this block here: inside the grid, free but for the block `except`, a list with its three rows. */
static bool Takes(const TIOBoardPage *p,TBBlock b,int except){
 TBRect r;return tio_board_block_ok(p,&b,except)&&tb_span(p->grid,b.row,b.col,b.rows,b.cols,&r)&&((b.type!=TB_BLK_TODO_LIST&&b.type!=TB_BLK_SCHED_LIST)||r.h>=TIO_BOARD_LIST_H);
}
/* Another grid on random pages, full and nearly empty ones. No block is lost when all have room; and none moves or gets smaller unless another
 * block, or the end of the grid, is in the way. */
static void Room(void){
 unsigned all=0,kept=0,moved=0,small=0;
 for(unsigned n=0;n<60000;n++){
  TIOBoardPage was=RandomPage(),to,same;TBGridDef g;unsigned grid=R(TB_GRID_COUNT),left=R(TB_REC_BLOCKS_MAX+1),rows,cols,lists=0;
  while(was.n>left)CHECK(tio_board_block_remove(&was,(int)R(was.n)));
  if(grid==was.grid)continue;
  tb_grid_def(grid,&g);unsigned gone=tio_board_regrid(&was,grid,&to);
  /* A list needs the whole height, so lists stand side by side, and the other blocks need a cell each. */
  tio_board_need(grid,TB_BLK_TODO_LIST,&rows,&cols);CHECK(rows==g.rows);
  for(int i=0;i<was.n;i++)lists+=was.block[i].type==TB_BLK_TODO_LIST||was.block[i].type==TB_BLK_SCHED_LIST;
  if(lists*cols<=g.cols&&lists*cols*rows+was.n-lists<=(unsigned)g.rows*g.cols){all++;CHECK(!gone,"grid %u to %u: %u of %u lost, and all have room",was.grid,grid,gone,was.n);}
  /* All fit as they are: as they are. */
  same=was;same.grid=(uint8_t)grid;same.n=0;memset(same.block,0,sizeof same.block);same.status=to.status;   /* the time has a rule of its own, see Regrid */
  for(int i=0;i<was.n;i++)if(Takes(&same,was.block[i],-1))CHECK(tio_board_block_put(&same,&was.block[i],-1));
  if(same.n==was.n){kept++;CHECK(!memcmp(&same,&to,sizeof to),"grid %u to %u: a block changed that fits as it is",was.grid,grid);}
  for(int i=0;i<to.n;i++){
   TBBlock b=to.block[i],old;int from=-1;
   for(int k=0;k<was.n;k++)if(was.block[k].type==b.type&&was.block[k].arg==b.arg)from=from==-1?k:-2;
   if(from<0)continue;   /* two of the same: which one it is can't be told */
   old=was.block[from];tio_board_need(grid,b.type,&rows,&cols);
   if(b.row!=old.row||b.col!=old.col){TBBlock back=b;back.row=old.row;back.col=old.col;back.rows=(uint8_t)rows;back.cols=(uint8_t)cols;moved++;CHECK(!Takes(&to,back,i),"grid %u to %u: a block moved from a free place",was.grid,grid);}
   if(b.rows!=old.rows||b.cols!=old.cols){TBBlock back=b;back.rows=old.rows;back.cols=old.cols;small++;CHECK(!Takes(&to,back,i),"grid %u to %u: a block changed its size, and its own fits",was.grid,grid);}
  }
 }
 CHECK(all>10000&&kept>5000&&moved>5000&&small>1000,"%u %u %u %u",all,kept,moved,small);
}

static void PageEdit(TIOBoardLayout *l,TIOBoardPage *p){
 TIOBoardPage was=*p;TBGridDef g;tb_grid_def(p->grid,&g);
 unsigned row=R(g.rows),col=R(g.cols);int at=tio_board_block_at(p,row,col);
 if(R(3)==0){
  unsigned grid=R(TB_GRID_COUNT),gone=tio_board_regrid(&was,grid,p);
  if(grid!=was.grid)for(int i=0;i<p->n;i++)if(p->block[i].type==TB_BLK_TODO_LIST||p->block[i].type==TB_BLK_SCHED_LIST){   /* all of a list stays inside, or it is counted as gone */
   TBRect r;CHECK(tb_span(grid,p->block[i].row,p->block[i].col,p->block[i].rows,p->block[i].cols,&r)&&r.h>=TIO_BOARD_LIST_H,"grid %u: a list of %d px",grid,r.h);
  }
  bool time=(was.grid==TB_GRID_4X2||was.grid==TB_GRID_3X3)&&grid!=TB_GRID_4X2&&grid!=TB_GRID_3X3&&TB_STATUS_LABEL(was.status)==TB_STATUS_NONE;   /* the first row for it */
  CHECK(p->grid==grid&&p->title==was.title&&p->status==(time?was.status|TB_STATUS_TIME:was.status)&&p->n+gone==was.n,"%u of %u, %u gone",p->n,was.n,gone);
  int from=0;for(int i=0;i<p->n;i++,from++){while(from<was.n&&(was.block[from].type!=p->block[i].type||was.block[from].arg!=p->block[i].arg))from++;CHECK(from<was.n);}
  if(gone){TBGridDef to;tb_grid_def(grid,&to);unsigned used=0;for(int i=0;i<p->n;i++)used+=(unsigned)p->block[i].rows*p->block[i].cols;
   bool small=false;for(int i=0;i<was.n;i++)small|=Count(p,was.block[i])<Count(&was,was.block[i])&&!(was.block[i].type==TB_BLK_TODO_LIST||was.block[i].type==TB_BLK_SCHED_LIST);
   CHECK(!small||used==(unsigned)to.rows*to.cols,"a block of one cell went although a cell is free");}
 }else if(R(3)==0&&at>=0){
  TBBlock s[TB_REC_BLOCKS_MAX],own=p->block[at];unsigned n=tio_board_sizes(p,at,s),k=R(n);bool self=false;
  for(unsigned i=0;i<n;i++){TIOBoardPage q=was;self|=SamePlace(s[i],own);CHECK(own.row>=s[i].row&&own.row<s[i].row+s[i].rows&&own.col>=s[i].col&&own.col<s[i].col+s[i].cols&&tio_board_block_put(&q,&s[i],at));
   for(unsigned j=0;j<i;j++)CHECK(s[j].rows!=s[i].rows||s[j].cols!=s[i].cols);}
  CHECK(self&&tio_board_resize(p,at,s[k].rows,s[k].cols)&&SamePlace(p->block[at],s[k])&&p->n==was.n);
  for(int i=0;i<p->n;i++)CHECK(i==at||SamePlace(p->block[i],was.block[i]));
 }else{
  unsigned type=R(TB_BLK_KINDS+1),arg=type==TB_BLK_SHORTCUT?R(TB_APPS+1):type==TB_BLK_ACTION?R(4):type==TB_BLK_CLOCK?R(9):0;TBBlock b;
  unsigned r=at<0?row:was.block[at].row,c=at<0?col:was.block[at].col;
  bool fits=tio_board_fit(p,r,c,at,type,arg,&b),same=at>=0&&was.block[at].type==type&&(was.block[at].arg==arg||type==TB_BLK_CLOCK),done=tio_board_choose(p,row,col,type,arg);
  CHECK(done==(fits||same),"kind %u arg %u",type,arg);
  if(!done||same)CHECK(!memcmp(p,&was,sizeof was));
  else{int now=tio_board_block_at(p,r,c);CHECK(now>=0&&SamePlace(p->block[now],b)&&p->n==was.n+(at<0));
   for(int i=0;i<was.n;i++)CHECK(i==at||SamePlace(p->block[i],was.block[i]));}
 }
 CHECK(Good(l),"grid %u, %u blocks",p->grid,p->n);
}
static void LayoutEdit(TIOBoardLayout *l){
 TIOBoardLayout was=*l,rest;bool resized;
 switch(R(5)){
  case 0:{
   int side=(int)R(2),n=side==TIO_SIDE_LEFT?l->nl:l->nr,i=(int)R(4),by=R(2)?1:-1,s=side,k=i;
   if(tio_board_page_step(l,&s,&k,by)){
    CHECK(i<n&&l->nl+l->nr==was.nl+was.nr&&l->nl<=3&&l->nr<=3&&!memcmp(&(s==TIO_SIDE_LEFT?l->left:l->right)[k],&(side==TIO_SIDE_LEFT?was.left:was.right)[i],sizeof(TIOBoardPage)));
    CHECK(tio_board_page_step(l,&s,&k,-by)&&s==side&&k==i&&!memcmp(l,&was,sizeof was));(void)tio_board_page_step(l,&s,&k,by);
   }else CHECK(!memcmp(l,&was,sizeof was)&&s==side&&k==i);
   rest=*l;rest.nl=was.nl;rest.nr=was.nr;memcpy(rest.left,was.left,sizeof was.left);memcpy(rest.right,was.right,sizeof was.right);break;}
  case 1:{
   unsigned style=R(9),pos=R(9);bool ok=R(2)?tio_board_set_clock_style(l,style,&resized):tio_board_set_clock_position(l,pos,&resized);
   TBClockPick p=tio_board_clock_drawn(l);
   if(ok&&l->clock[2]!=TB_POS_TOP)CHECK(p.style==l->clock[0]&&p.size==tio_board_clock_size(l),"drawn %u %u, chosen %u %u",p.style,p.size,l->clock[0],l->clock[1]);
   CHECK(ok?resized==(l->clock[1]!=was.clock[1]):!memcmp(l,&was,sizeof was));
   CHECK(l->clock[3]==was.clock[3]);rest=*l;memcpy(rest.clock,was.clock,4);break;}
  case 2:tio_board_set_item(l,1u<<R(11),R(2));if(R(2))tio_board_set_clock_shown(l,R(2));if(R(2))tio_board_set_clock_24h(l,R(2));rest=*l;rest.items=was.items;rest.clock[3]=was.clock[3];break;
  case 3:(void)tio_board_set_countdown(l,R(130));rest=*l;rest.soon=was.soon;rest.items=was.items;break;
  default:{int side=(int)R(2);(void)tio_board_set_end(l,side,R(6),R(3)?0:R(TB_APPS));tio_board_set_hold_last_app(l,R(2));
   rest=*l;memcpy(side==TIO_SIDE_LEFT?rest.beyond_l:rest.beyond_r,side==TIO_SIDE_LEFT?was.beyond_l:was.beyond_r,2);CHECK(!((l->flags^was.flags)&~0x20));rest.flags=was.flags;}
 }
 CHECK(!memcmp(&rest,&was,sizeof was));CHECK(Good(l));
}
static void Random(void){
 TIOBoardLayout l=RandomLayout();
 for(unsigned i=0;i<20000;i++){
  if(i%20==0)l=RandomLayout();
  int side=(int)R(2),n=side==TIO_SIDE_LEFT?l.nl:l.nr;
  if(!n||R(3)==0){LayoutEdit(&l);continue;}
  TIOBoardLayout was=l;TIOBoardPage *p=&(side==TIO_SIDE_LEFT?l.left:l.right)[R((unsigned)n)];
  size_t at=(size_t)((uint8_t *)p-(uint8_t *)&l);
  PageEdit(&l,p);
  memcpy((uint8_t *)&was+at,p,sizeof *p);CHECK(!memcmp(&was,&l,sizeof l));   /* only this page */
 }
}

int main(void){
 @autoreleasepool{Needs();ListAsDrawn();Fits();Sizes();Regrid();Pages();Clocks();Switches();Room();Random();}
 printf("BoardEditTests: PASS (%u checks)\n",Checks);
 return 0;
}
