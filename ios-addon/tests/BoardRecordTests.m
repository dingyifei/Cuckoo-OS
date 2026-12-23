/* The dashboard layout's model (BoardRecord.h) against the glasses' own rules: records of the firmware's tool (tests/fixtures/board, made
 * at test time) and ten thousand random ones come back byte for byte, every edit leaves a record that the glasses take, and the
 * offset of a refusal names the right part. */
#import <Foundation/Foundation.h>
#include "BoardRecord.h"
#include "BoardClockBox.h"
#include <stdlib.h>
#include <string.h>

static unsigned Checks;
#define CHECK(c,...) do{Checks++;if(!(c)){fprintf(stderr,"%s:%d: CHECK(%s) ",__FILE__,__LINE__,#c);fprintf(stderr,"" __VA_ARGS__);fprintf(stderr,"\n");exit(1);}}while(0)

static NSString *Folder;
static NSData *Fixture(NSString *name){
 NSData *d=[NSData dataWithContentsOfFile:[Folder stringByAppendingPathComponent:[name stringByAppendingString:@".bin"]]];
 CHECK(d.length>=TB_REC_MIN,"%s",name.UTF8String);return d;
}
static uint32_t Generation(const uint8_t *r){return tb_rd16(r+TB_REC_GENERATION)|(uint32_t)tb_rd16(r+TB_REC_GENERATION+2)<<16;}
static BOOL Encodes(const TIOBoardLayout *l){uint8_t out[TB_REC_MAX];return tio_board_encode(l,0,out,NULL,NULL)>0;}
static TIOBoardLayout Layout(NSString *fixture){NSData *d=Fixture(fixture);TIOBoardLayout l;CHECK(tio_board_decode(d.bytes,d.length,&l,NULL,NULL));return l;}

/* ---- fixed random numbers ---- */
static uint32_t Seed=0x54425331;
static unsigned R(unsigned n){Seed^=Seed<<13;Seed^=Seed>>17;Seed^=Seed<<5;return Seed%n;}

/* A valid record written here byte by byte, not by the encoder under test. */
static size_t RandomPage(uint8_t *p){
 TBGridDef g;unsigned grid=R(TB_GRID_COUNT),n=0,used=0,want=R(TB_REC_BLOCKS_MAX+1);tb_grid_def(grid,&g);
 for(unsigned tries=0;tries<60&&n<want;tries++){
  TBBlock b={(uint8_t)R(TB_BLK_KINDS),(uint8_t)R(g.rows),(uint8_t)R(g.cols),1,1,0};
  if(!R(4))b.rows=(uint8_t)(1+R(g.rows-b.row));
  if(!R(4))b.cols=(uint8_t)(1+R(g.cols-b.col));
  if(b.type==TB_BLK_SHORTCUT)b.arg=(uint8_t)(1+R(TB_APPS-1));else if(b.type==TB_BLK_ACTION)b.arg=(uint8_t)(1+R(2));else if(b.type==TB_BLK_CLOCK)b.arg=(uint8_t)R(8);
  unsigned cells=0;for(unsigned r=0;r<b.rows;r++)for(unsigned c=0;c<b.cols;c++)cells|=1u<<((b.row+r)*4+b.col+c);
  if(cells&used||!tb_check_size(grid,&b))continue;
  used|=cells;uint8_t *q=p+4+4*n++;
  q[0]=b.type;q[1]=(uint8_t)(b.row*16+b.col);q[2]=(uint8_t)(b.rows*16+b.cols);q[3]=b.arg;
 }
 p[0]=(uint8_t)grid;p[1]=(uint8_t)n;p[2]=(uint8_t)R(TB_TITLES);p[3]=(uint8_t)(R(3)|R(4)<<2);
 return 4+4*n;
}
static void RandomBeyond(uint8_t *b,BOOL layer2){
 static const uint8_t apps[]={TB_APP_RECORDER,TB_APP_CAPTIONS,TB_APP_ASSIST,TB_APP_PROMPTER,TB_APP_TODO,TB_APP_MEMORY,TB_APP_MAPS};
 b[0]=(uint8_t)R(layer2?3:TB_BEYOND_KINDS);b[1]=b[0]==TB_BEYOND_APP?apps[R(sizeof apps)]:0;
}
static void RandomSlot(uint8_t *s,unsigned not){
 memset(s,0,6);if(!R(3))return;
 do s[0]=(uint8_t)(1+R(9));while(s[0]==not);
 if(R(2)){s[1]=0x80;for(unsigned i=0,n=1+R(4);i<n;i++)s[2+i]=(uint8_t)(1+R(TB_APPS-1));}
 else{s[1]=(uint8_t)R(TB_BLK_KINDS);s[2]=(uint8_t)(s[1]==TB_BLK_SHORTCUT?1+R(TB_APPS-1):s[1]==TB_BLK_ACTION?1+R(2):s[1]==TB_BLK_CLOCK?R(8):0);}
}
static size_t RandomRecord(uint8_t out[TB_REC_MAX]){
 unsigned nl=R(4),nr=R(4),n2=R(5),mode=R(2);size_t at=44;
 memset(out,0,44);memcpy(out,"TBC1\2",5);out[5]=(uint8_t)R(64);out[6]=(uint8_t)nl;out[7]=(uint8_t)nr;out[16]=(uint8_t)n2;
 RandomBeyond(out+8,NO);RandomBeyond(out+10,NO);RandomBeyond(out+17,YES);
 out[15]=(uint8_t)(1+R(25));out[14]=(uint8_t)R(10u*out[15]);
 for(unsigned i=20;i<24;i++)out[i]=(uint8_t)R(256);
 out[24]=(uint8_t)mode;out[25]=(uint8_t)R(256);out[26]=(uint8_t)R(128);out[27]=(uint8_t)R(121);
 out[28]=(uint8_t)(1+R(7));out[29]=(uint8_t)R(4);out[30]=(uint8_t)R(8);out[31]=(uint8_t)R(16);
 RandomSlot(out+32,0);RandomSlot(out+38,out[32]);
 for(unsigned i=0;i<mode+nl+nr+n2;i++)at+=RandomPage(out+at);
 uint16_t crc=tb_crc16(out,at);out[at]=(uint8_t)crc;out[at+1]=(uint8_t)(crc>>8);
 return at+2;
}

/* ---- both ways ---- */
static void BothWays(const uint8_t *r,size_t n,const char *what){
 TIOBoardLayout l,again;uint8_t out[TB_REC_MAX];unsigned code=99;size_t off=99;
 memset(&l,0xa5,sizeof l);memset(out,0xa5,sizeof out);
 CHECK(tio_board_decode(r,n,&l,&code,&off)&&!code&&!off,"%s: code %u at %zu",what,code,off);
 size_t m=tio_board_encode(&l,Generation(r),out,&code,&off);
 CHECK(m==n&&!code&&!off,"%s: %zu bytes, code %u at %zu",what,m,code,off);
 for(size_t i=0;i<n;i++)CHECK(out[i]==r[i],"%s: byte %zu is %02x, not %02x",what,i,out[i],r[i]);
 memset(&again,0x5a,sizeof again);CHECK(tio_board_decode(out,m,&again,NULL,NULL)&&!memcmp(&l,&again,sizeof l),"%s",what);
}
static void Fixtures(void){
 NSDictionary *length=@{@"builtin":@214,@"empty":@46,@"offered":@454,@"full":@794,@"handmade":@102};
 for(NSString *name in length){NSData *d=Fixture(name);CHECK(d.length==[length[name] unsignedLongValue]);BothWays(d.bytes,d.length,name.UTF8String);}
 /* The glasses' own built-in record, and what stands where in it. */
 size_t n;const uint8_t *rec=tb_strip_default(&n);NSData *d=Fixture(@"builtin");CHECK(n==d.length&&!memcmp(rec,d.bytes,n));
 TIOBoardLayout l,b;tio_board_default(&l);b=Layout(@"builtin");CHECK(!memcmp(&l,&b,sizeof l));
 CHECK(l.nl==2&&l.nr==3&&l.n2==0&&l.main_mode==0&&l.items==0x1ff&&l.soon==15&&l.clock[0]==TB_STYLE_PIXEL&&l.clock[1]==TB_SIZE_L);
 CHECK(l.left[0].title==TB_TITLE_QUICK&&l.left[1].title==TB_TITLE_TOOLS&&l.right[0].title==TB_TITLE_TODAY&&l.right[2].title==TB_TITLE_APPS);
 CHECK(l.beyond_l[0]==TB_BEYOND_DOWN&&l.beyond_r[0]==TB_BEYOND_UP&&l.edge[0]==50&&l.edge[1]==30);
 CHECK(l.right[2].n==15&&l.right[2].block[13].type==TB_BLK_ACTION&&l.right[2].block[13].row==3&&l.right[2].block[13].col==2&&l.right[2].block[13].arg==1);
 l=Layout(@"handmade");
 CHECK(l.main_mode==1&&l.main_page.grid==TB_GRID_2X2&&l.main_page.title==TB_TITLE_HOME&&l.main_page.n==3&&l.main_page.block[2].type==TB_BLK_COUNT);
 CHECK(l.left[0].grid==TB_GRID_3X3&&l.left[0].block[0].rows==2&&l.right[1].title==TB_TITLE_WORK&&l.right[1].status==13&&l.n2==1&&l.layer2[0].title==TB_TITLE_MORE);
 CHECK(l.beyond_r[0]==TB_BEYOND_DIAL&&l.slot[0][0]==2&&l.slot[1][1]==0x80&&l.clock[3]==6);
}
static void Random(void){
 uint8_t r[TB_REC_MAX];size_t longest=0;char what[32];
 for(unsigned i=0;i<10000;i++){
  size_t n=RandomRecord(r),off=0;unsigned code=tb_record_check(r,n,0,&off);CHECK(!code,"the test's record %u: %u at %zu",i,code,off);
  snprintf(what,sizeof what,"random %u",i);BothWays(r,n,what);if(n>longest)longest=n;
 }
 CHECK(longest>400,"%zu",longest);
}

/* ---- what is refused ---- */
static void Refused(const TIOBoardLayout *l,unsigned want,size_t at,BOOL written){
 uint8_t out[TB_REC_MAX];unsigned code=0;size_t off=0;memset(out,0xa5,sizeof out);
 CHECK(tio_board_encode(l,1,out,&code,&off)==0,"wanted code %u at %zu",want,at);CHECK(code==want&&off==at,"code %u at %zu, not %u at %zu",code,off,want,at);
 if(!written)for(size_t i=0;i<sizeof out;i++)CHECK(out[i]==0xa5,"byte %zu",i);
}
static void Refusals(void){
 TIOBoardLayout full=Layout(@"full"),l;
 l=full;l.nl=4;Refused(&l,TB_CHK_COUNTS,6,NO);
 l=full;l.nr=4;Refused(&l,TB_CHK_COUNTS,7,NO);
 l=full;l.n2=5;Refused(&l,TB_CHK_COUNTS,16,NO);
 l=full;l.main_page.n=17;Refused(&l,TB_CHK_PAGE,44,NO);
 l=full;l.right[1].n=17;Refused(&l,TB_CHK_PAGE,384,NO);
 l=full;l.layer2[3].n=255;Refused(&l,TB_CHK_PAGE,724,NO);
 /* Each of the four numbers of a cell alone: 16 in four bits is 0. */
 l=full;l.left[0].block[2].row=16;Refused(&l,TB_CHK_PAGE,112+4+8,NO);
 l=full;l.left[0].block[2].col=16;Refused(&l,TB_CHK_PAGE,112+4+8,NO);
 l=full;l.left[0].block[2].rows=16;Refused(&l,TB_CHK_PAGE,112+4+8,NO);
 l=full;l.left[0].block[2].cols=17;Refused(&l,TB_CHK_PAGE,112+4+8,NO);
 /* What only the glasses' check refuses. */
 l=full;l.items|=0x8000;Refused(&l,TB_CHK_ITEMS,25,YES);
 l=full;l.flags|=0x40;Refused(&l,TB_CHK_FLAGS,5,YES);
 l=full;l.main_mode=2;Refused(&l,TB_CHK_MAIN_MODE,24,YES);
 l=full;l.right[2].title=TB_TITLES;Refused(&l,TB_CHK_TITLE,452+2,YES);
 l=full;l.right[2].block[1]=l.right[2].block[0];Refused(&l,TB_CHK_PAGE,452+8,YES);
 /* A page past the count, or a Main page that is not in use, is not looked at. */
 l=Layout(@"empty");l.main_page.n=200;l.left[0].n=200;CHECK(Encodes(&l));
 /* A refused record leaves the layout as it was. */
 NSMutableData *d=[Fixture(@"offered") mutableCopy];unsigned code;size_t off;((uint8_t *)d.mutableBytes)[60]^=1;l=full;
 CHECK(!tio_board_decode(d.bytes,d.length,&l,&code,&off)&&code==TB_CHK_CRC&&off==452&&!memcmp(&l,&full,sizeof l));
 CHECK(!tio_board_decode(d.bytes,45,&l,&code,&off)&&code==TB_CHK_LENGTH);
 CHECK(!tio_board_decode(NULL,0,&l,NULL,NULL));
}
static void Same(void){
 NSData *a=Fixture(@"full");TIOBoardLayout l=Layout(@"full");uint8_t b[TB_REC_MAX];size_t n=tio_board_encode(&l,99,b,NULL,NULL);
 CHECK(n==a.length&&memcmp(a.bytes,b,n)&&tio_board_same(a.bytes,a.length,b,n));
 for(size_t i=0;i<n;i++){
  BOOL apart=(i>=20&&i<24)||i>=n-2;b[i]^=0x10;
  CHECK(tio_board_same(a.bytes,a.length,b,n)==apart,"byte %zu",i);b[i]^=0x10;
 }
 CHECK(!tio_board_same(a.bytes,a.length,b,n-4)&&!tio_board_same(NULL,0,b,n)&&tio_board_same(NULL,0,NULL,0)&&!tio_board_same(b,3,b+1,3));
}

/* ---- edits ---- */
/* A layout that encodes, with zeros past every count. */
static void Sound(const TIOBoardLayout *l){
 uint8_t out[TB_REC_MAX];TIOBoardLayout back;unsigned code;size_t off,n=tio_board_encode(l,0,out,&code,&off);
 CHECK(n,"code %u at %zu",code,off);CHECK(tio_board_decode(out,n,&back,NULL,NULL)&&!memcmp(l,&back,sizeof back));
}
static void RandomEdits(void){
 uint8_t r[TB_REC_MAX];unsigned took[6]={0};
 for(unsigned i=0;i<1500;i++){
  TIOBoardLayout l,was;size_t n=RandomRecord(r);CHECK(tio_board_decode(r,n,&l,NULL,NULL));
  for(unsigned k=0;k<20;k++){
   int side=(int)R(3),c;unsigned op=R(6);BOOL did=NO;was=l;   /* side 2: no such side */
   uint8_t *count=side?&l.nr:&l.nl;c=*count;
   TIOBoardPage *pages=side?l.right:l.left,*before=side?was.right:was.left,*page=side<2&&c?&pages[R((unsigned)c)]:NULL;
   if(op==0){
    unsigned grid=R(8);int at=tio_board_page_add(&l,side,grid);did=at>=0;
    CHECK(did==(side<2&&grid<TB_GRID_COUNT&&c<3));
    if(did){
     CHECK(at==(side?c:0)&&*count==c+1&&pages[at].grid==grid&&!pages[at].n&&!pages[at].title&&pages[at].status==TB_STATUS_TIME);
     CHECK(!memcmp(side?pages:pages+1,before,(size_t)c*sizeof *pages));
    }
   }else if(op==1){
    int at=(int)R(5)-1;did=tio_board_page_remove(&l,side,at);CHECK(did==(side<2&&at>=0&&at<c));
    if(did)CHECK(*count==c-1&&!memcmp(pages,before,(size_t)at*sizeof *pages)&&!memcmp(pages+at,before+at+1,(size_t)(c-1-at)*sizeof *pages));
   }else if(op==2){
    int from=(int)R(5)-1,to=(int)R(5)-1;did=tio_board_page_move(&l,side,from,to);
    CHECK(did==(side<2&&from>=0&&from<c&&to>=0&&to<c));
    if(did)for(int j=0,o=0;j<c;j++){if(j==to)CHECK(!memcmp(&pages[j],&before[from],sizeof *pages));else{if(o==from)o++;CHECK(!memcmp(&pages[j],&before[o++],sizeof *pages));}}
   }else if(op==3&&page){
    int at=(int)R(18)-1,blocks=page->n;TIOBoardPage old=*page;did=tio_board_block_remove(page,at);CHECK(did==(at>=0&&at<blocks)&&page->n==blocks-did);
    if(did)CHECK(!memcmp(page->block,old.block,(size_t)at*sizeof *old.block)&&!memcmp(page->block+at,old.block+at+1,(size_t)(blocks-1-at)*sizeof *old.block));
   }else if(op>=4&&page){
    int at=op==4?-1:(int)R(R(2)?4:17);TBBlock b={(uint8_t)R(TB_BLK_KINDS+1),(uint8_t)R(R(4)?3:5),(uint8_t)R(R(4)?3:5),(uint8_t)(R(4)?1:R(4)),(uint8_t)(R(4)?1:R(4)),(uint8_t)(R(2)?0:R(16))};
    TIOBoardPage old=*page;
    if(at>=0&&at<old.n&&R(2)){b.row=old.block[at].row;b.col=old.block[at].col;}
    /* The same block forced into the page: the glasses' check has the word. */
    BOOL want=NO;
    if(at<old.n&&(at>=0||old.n<16)){page->block[at<0?page->n++:at]=b;want=Encodes(&l);*page=old;}
    CHECK(at>=old.n||tio_board_block_ok(page,&b,at)==want,"kind %u at %u,%u over %ux%u arg %u, grid %u, for %d",b.type,b.row,b.col,b.rows,b.cols,b.arg,page->grid,at);
    did=tio_board_block_put(page,&b,at);CHECK(did==want);
    if(did)CHECK(page->n==old.n+(at<0)&&!memcmp(&page->block[at<0?old.n:at],&b,sizeof b));
   }
   if(!did)CHECK(!memcmp(&l,&was,sizeof l),"edit %u",op);
   took[op]+=did;Sound(&l);
  }
 }
 for(unsigned i=0;i<6;i++)CHECK(took[i]>100,"edit %u was taken %u times",i,took[i]);
}
static void Edits(void){
 TIOBoardLayout l;tio_board_default(&l);TIOBoardPage quick=l.left[0],tools=l.left[1];
 CHECK(tio_board_page_add(&l,TIO_SIDE_RIGHT,TB_GRID_2X4)==-1);                       /* a full side */
 CHECK(tio_board_page_add(&l,TIO_SIDE_LEFT,TB_GRID_2X4)==0&&l.nl==3&&!memcmp(&l.left[1],&quick,sizeof quick)&&!memcmp(&l.left[2],&tools,sizeof tools));
 CHECK(tio_board_page_move(&l,TIO_SIDE_LEFT,0,2)&&!memcmp(&l.left[0],&quick,sizeof quick)&&!memcmp(&l.left[1],&tools,sizeof tools)&&!l.left[2].n);
 TIOBoardPage *p=&l.left[2];
 TBBlock list={TB_BLK_TODO_LIST,0,0,1,1,0},wide={TB_BLK_TODO_LIST,0,0,2,2,0},app={TB_BLK_SHORTCUT,0,1,1,1,TB_APP_MUSIC};
 CHECK(!tio_board_block_put(p,&list,-1)&&tio_board_block_put(p,&wide,-1));           /* one cell of a 2 x 4 grid is too small for a list */
 CHECK(!tio_board_block_put(p,&app,-1)&&tio_board_block_put(p,&app,0)&&p->n==1);     /* on another block; in its place */
 app.arg=0;app.col=2;CHECK(!tio_board_block_put(p,&app,-1));
 app.arg=TB_APPS;CHECK(!tio_board_block_put(p,&app,-1));
 app.arg=1;app.col=255;app.cols=2;CHECK(!tio_board_block_put(p,&app,-1));
 l=Layout(@"full");p=&l.left[0];TBBlock b=p->block[5];
 CHECK(!tio_board_block_ok(p,&b,-1)&&tio_board_block_ok(p,&b,5)&&!tio_board_block_ok(p,&b,16));   /* a full page */
 CHECK(tio_board_block_remove(p,5)&&p->n==15&&tio_board_block_put(p,&b,-1)&&p->n==16);Sound(&l);
}

/* ---- where a byte belongs ---- */
static void At(NSData *d,size_t off,int at,int page,int block){
 TIOBoardPlace p=tio_board_place(d.bytes,d.length,off);
 CHECK(p.at==at&&p.page==page&&p.block==block,"byte %zu: part %u page %u block %d",off,p.at,p.page,p.block);
}
static void Places(void){
 NSData *full=Fixture(@"full"),*hand=Fixture(@"handmade");
 static const uint8_t head[44]={
  TIO_AT_LAYOUT,TIO_AT_LAYOUT,TIO_AT_LAYOUT,TIO_AT_LAYOUT,TIO_AT_LAYOUT,TIO_AT_CONTROLS,TIO_AT_LAYOUT,TIO_AT_LAYOUT,
  TIO_AT_CONTROLS,TIO_AT_CONTROLS,TIO_AT_CONTROLS,TIO_AT_CONTROLS,TIO_AT_LAYOUT,TIO_AT_LAYOUT,TIO_AT_CONTROLS,TIO_AT_CONTROLS,
  TIO_AT_LAYOUT,TIO_AT_CONTROLS,TIO_AT_CONTROLS,TIO_AT_LAYOUT,TIO_AT_LAYOUT,TIO_AT_LAYOUT,TIO_AT_LAYOUT,TIO_AT_LAYOUT,
  TIO_AT_LAYOUT,TIO_AT_ITEMS,TIO_AT_ITEMS,TIO_AT_ITEMS,TIO_AT_CLOCK,TIO_AT_CLOCK,TIO_AT_CLOCK,TIO_AT_CLOCK,
  TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,
  TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS,TIO_AT_MAIN_BLOCKS};
 for(size_t i=0;i<44;i++)At(full,i,head[i],0,i<32?-1:i<38?0:1);
 static const struct{uint8_t at,page;}part[11]={{TIO_AT_MAIN_PAGE,0},{TIO_AT_LEFT,0},{TIO_AT_LEFT,1},{TIO_AT_LEFT,2},{TIO_AT_RIGHT,0},{TIO_AT_RIGHT,1},
  {TIO_AT_RIGHT,2},{TIO_AT_LAYER2,0},{TIO_AT_LAYER2,1},{TIO_AT_LAYER2,2},{TIO_AT_LAYER2,3}};
 for(size_t i=44;i<792;i++){size_t in=(i-44)%68;At(full,i,part[(i-44)/68].at,part[(i-44)/68].page,in<4?-1:(int)(in-4)/4);}
 At(full,792,TIO_AT_LAYOUT,0,-1);At(full,793,TIO_AT_LAYOUT,0,-1);At(full,5000,TIO_AT_LAYOUT,0,-1);
 /* Pages of different lengths: Main at 44, left at 60, right at 76 and 80, the second layer at 92. */
 At(hand,44,TIO_AT_MAIN_PAGE,0,-1);At(hand,59,TIO_AT_MAIN_PAGE,0,2);At(hand,60,TIO_AT_LEFT,0,-1);At(hand,72,TIO_AT_LEFT,0,2);
 At(hand,76,TIO_AT_RIGHT,0,-1);At(hand,79,TIO_AT_RIGHT,0,-1);At(hand,80,TIO_AT_RIGHT,1,-1);At(hand,88,TIO_AT_RIGHT,1,1);
 At(hand,92,TIO_AT_LAYER2,0,-1);At(hand,99,TIO_AT_LAYER2,0,0);At(hand,100,TIO_AT_LAYOUT,0,-1);
 CHECK(tio_board_place(NULL,0,5).at==TIO_AT_LAYOUT&&tio_board_place(full.bytes,10,5).at==TIO_AT_LAYOUT);
 /* The offset of a real refusal: a fault in each block of the largest layout. */
 for(size_t i=0;i<11*16;i++){
  NSMutableData *d=[full mutableCopy];uint8_t *r=d.mutableBytes;size_t at=44+68*(i/16)+4+4*(i%16),off;r[at]=TB_BLK_KINDS;
  uint16_t crc=tb_crc16(r,792);r[792]=(uint8_t)crc;r[793]=(uint8_t)(crc>>8);
  CHECK(tb_record_check(r,794,0,&off)==TB_CHK_PAGE);At(d,off,part[i/16].at,part[i/16].page,(int)(i%16));
 }
 /* Counts that lie: any answer, but only from inside the record. */
 for(unsigned i=0;i<2000;i++){
  size_t n=TB_REC_MIN+R(120);uint8_t *r=malloc(n);for(size_t k=0;k<n;k++)r[k]=(uint8_t)R(256);
  if(R(2)){r[24]=(uint8_t)R(2);r[6]=(uint8_t)R(4);r[7]=(uint8_t)R(4);r[16]=(uint8_t)R(5);}
  for(size_t off=0;off<n+4;off++){TIOBoardPlace p=tio_board_place(r,n,off);CHECK(p.at<=TIO_AT_MAIN_PAGE&&p.block>=-1&&p.block<16);}
  free(r);
 }
}

/* ---- what a page asks ---- */
static void Schedule(void){
 TIOBoardLayout none=Layout(@"empty"),l;CHECK(!tio_board_uses_schedule(&none));
 l=none;l.items=0x7fff&~(TB_ITEM_EVENT|TB_ITEM_SOON);l.soon=15;CHECK(!tio_board_uses_schedule(&l));
 l=none;l.items=TB_ITEM_EVENT;CHECK(tio_board_uses_schedule(&l));
 l=none;l.items=TB_ITEM_SOON;l.soon=5;CHECK(tio_board_uses_schedule(&l));
 l.soon=0;CHECK(!tio_board_uses_schedule(&l));
 l=none;l.slot[1][0]=TB_SLOT_UPPER;l.slot[1][1]=TB_BLK_SCHED_LIST;CHECK(tio_board_uses_schedule(&l));
 l.slot[1][1]=TB_SLOT_TILE_ROW;l.slot[1][2]=TB_BLK_EVENT;CHECK(!tio_board_uses_schedule(&l));
 TBBlock event={TB_BLK_EVENT,0,0,1,1,0},list={TB_BLK_SCHED_LIST,0,1,1,1,0},todo={TB_BLK_TODO_LIST,0,0,1,1,0};
 l=none;tio_board_page_add(&l,TIO_SIDE_RIGHT,TB_GRID_1X2);CHECK(tio_board_block_put(&l.right[0],&todo,-1)&&!tio_board_uses_schedule(&l));
 CHECK(tio_board_block_put(&l.right[0],&list,-1)&&tio_board_uses_schedule(&l));
 l=none;l.n2=1;CHECK(tio_board_block_put(&l.layer2[0],&event,-1)&&tio_board_uses_schedule(&l));
 /* A hand-made Main shows its page and neither items nor slots. */
 l=none;l.main_mode=1;l.items=TB_ITEM_EVENT;l.slot[0][0]=TB_SLOT_UPPER;l.slot[0][1]=TB_BLK_EVENT;CHECK(!tio_board_uses_schedule(&l));
 CHECK(tio_board_block_put(&l.main_page,&event,-1)&&tio_board_uses_schedule(&l));
 l.main_mode=0;l.items=0;l.slot[0][0]=l.slot[0][1]=0;CHECK(!tio_board_uses_schedule(&l));
}
static void Todos(void){
 TIOBoardLayout none=Layout(@"empty"),l;CHECK(!tio_board_uses_todos(&none));
 l=none;l.items=0x7fff&~TB_ITEM_TODO;l.soon=15;CHECK(!tio_board_uses_todos(&l));l.items=TB_ITEM_TODO;CHECK(tio_board_uses_todos(&l));
 l=none;l.slot[0][0]=TB_SLOT_UPPER;l.slot[0][1]=TB_BLK_TODO1;CHECK(tio_board_uses_todos(&l));l.slot[0][1]=TB_BLK_EVENT;CHECK(!tio_board_uses_todos(&l));
 TBBlock event={TB_BLK_EVENT,0,0,1,1,0},tile={TB_BLK_SHORTCUT,0,1,1,1,TB_APP_TODO},first={TB_BLK_TODO1,0,0,1,1,0},list={TB_BLK_TODO_LIST,0,0,1,1,0};
 l=none;tio_board_page_add(&l,TIO_SIDE_LEFT,TB_GRID_1X2);CHECK(tio_board_block_put(&l.left[0],&event,-1)&&tio_board_block_put(&l.left[0],&tile,-1)&&!tio_board_uses_todos(&l));   /* the tile only opens To-do */
 CHECK(tio_board_block_put(&l.left[0],&first,0)&&tio_board_uses_todos(&l));CHECK(tio_board_block_put(&l.left[0],&list,0)&&tio_board_uses_todos(&l));
 l=none;l.main_mode=1;l.items=TB_ITEM_TODO;CHECK(!tio_board_uses_todos(&l));CHECK(tio_board_block_put(&l.main_page,&first,-1)&&tio_board_uses_todos(&l));
}
static BOOL Drawn(TIOBoardLayout *l,unsigned style,unsigned size,unsigned position,unsigned as,unsigned at){
 l->clock[0]=(uint8_t)style;l->clock[1]=(uint8_t)size;l->clock[2]=(uint8_t)position;TBClockPick p=tio_board_clock_drawn(l);return p.style==as&&p.size==at;
}
static void Clocks(void){
 TIOBoardLayout l=Layout(@"handmade");uint8_t r[TB_REC_MAX];
 for(unsigned style=1;style<=7;style++)for(unsigned size=0;size<4;size++)for(unsigned pos=0;pos<8;pos++){
  l.clock[0]=(uint8_t)style;l.clock[1]=(uint8_t)size;l.clock[2]=(uint8_t)pos;CHECK(tio_board_encode(&l,0,r,NULL,NULL));
  int w,h;uint16_t trace=0;TBClockPick want=tb_ml_clock(r,tio_board_clock_box,NULL,&w,&h,&trace);
  CHECK(Drawn(&l,style,size,pos,want.style,want.size),"style %u size %u position %u",style,size,pos);
 }
 CHECK(Drawn(&l,TB_STYLE_PIXEL,TB_SIZE_XL,TB_POS_BOTTOM,TB_STYLE_PIXEL,TB_SIZE_XL)&&Drawn(&l,TB_STYLE_PIXEL,TB_SIZE_XL,TB_POS_LEFT,TB_STYLE_PIXEL,TB_SIZE_L)&&Drawn(&l,TB_STYLE_HOLLOW,TB_SIZE_XL,TB_POS_LEFT,TB_STYLE_HOLLOW,TB_SIZE_XL));
 CHECK(Drawn(&l,TB_STYLE_HOLLOW,TB_SIZE_M,TB_POS_CENTRE,TB_STYLE_PIXEL,TB_SIZE_M)&&Drawn(&l,TB_STYLE_SOLID,TB_SIZE_S,TB_POS_BOTTOM,TB_STYLE_SOLID,TB_SIZE_M));
 CHECK(Drawn(&l,TB_STYLE_ANALOGUE,TB_SIZE_XL,TB_POS_TOP,TB_STYLE_PIXEL,TB_SIZE_S));
}
int main(int argc,char **argv){
 @autoreleasepool{
  CHECK(argc==2,"usage: board-record FOLDER");Folder=@(argv[1]);
  Fixtures();Random();Refusals();Same();Edits();RandomEdits();Places();Schedule();Todos();Clocks();
  printf("board-record: all %u checks passed\n",Checks);
 }
 return 0;
}
