/* focus_list.h (stock 1.0.7.22: the Focus grid overlay's list rule, port-1 step 4d, RD3), host only. A synthetic menu object
 * with the three vectors (records built by menu_records.h's append, plug-ins, tiles) at offsets the test passes, as the
 * firmware passes stock_layout.h's. Checks: 9 stock + 7 module records, 9 + 3 + 2 plug-ins, and a stand-down (false) on a
 * module count or order other than the model's, no module records (the records hook did not run), a module record before
 * a stock one, tiles != records + plug-ins, a partial tile vector, a tile without its label or object, an empty list and
 * 65 tiles; 64 tiles and a module-only list read. Synthetic ids only.
 * The icon rows of RayNeo's apps (fm_app_row): each of the nine full names gives its row, anything else none. The names' texts lie in
 * an arena of this test, exactly as long as the record says and with no NUL, so AddressSanitizer refuses a read past one. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stddef.h>
#include <stdint.h>
static char *arena;static uint32_t arena_at;   /* a record's text word is an offset here; the word 0 is no text */
#define M8_ID_PTR(word) ((const char *)(arena+(word)))
#include "focus-v1/focus_list.h"
static int fails;
#define CHECK(c,m) do{if(!(c)){fails++;printf("FAIL %s\n",m);}}while(0)
typedef struct {void *obj,*image,*label;uint8_t rest[16];} Tile;
typedef struct {uint8_t bytes[M8_RECORD_BYTES];} Record;   /* one stock-shaped record (menu_records.h) */
typedef struct {uint8_t bytes[40];} Plugin;                /* one plug-in record: the list rule only counts them */
typedef struct {uint8_t pad[4];M8Records rec;uint8_t *pb,*pe,*pc;Tile *tb,*te;} Menu;
static const FMListLayout L={offsetof(Menu,rec),offsetof(Menu,pb),offsetof(Menu,pe),sizeof(Plugin),offsetof(Menu,tb),offsetof(Menu,te),sizeof(Tile),offsetof(Tile,obj),offsetof(Tile,label)};
static void *al(size_t n){return malloc(n);}
static void rl(void *p){free(p);}
static void put(uint8_t *r,const char *s){memset(r,0,20);size_t n=strlen(s);r[0]=(uint8_t)(n<<1);memcpy(r+1,s,n+1);}
/* A long-form record of type `type`: its text is copied to the very end of a new arena, whose first bytes hold the recorder's name. */
static _Alignas(4) uint8_t rec[M8_RECORD_BYTES];
static const uint8_t *named(const char *s,uint32_t type){
 static const char first[]="com.rayneo.liteos.recorder";const uint32_t n=(uint32_t)strlen(s);
 free(arena);arena=malloc(sizeof first+n);arena_at=sizeof first;memcpy(arena,first,sizeof first);memcpy(arena+arena_at,s,n);
 const uint32_t word[5]={n<<1|1u,n,arena_at,type,0};memcpy(rec,word,sizeof word);return rec;
}
static unsigned row(const char *s){return fm_app_row(named(s,0));}
static void set(unsigned at,uint32_t v){memcpy(rec+at,&v,sizeof v);}
static int dummy;
/* stock records s (synthetic ids), module ids[0..m) appended by the 4c helper, p plug-ins, one tile each */
static void build(Menu *a,unsigned s,const uint8_t *ids,unsigned m,unsigned p){
 memset(a,0,sizeof *a);Record *b=s?malloc(s*sizeof *b):NULL;for(unsigned i=0;i<s;i++){char id[8];snprintf(id,sizeof id,"fix%u",i);put(b[i].bytes,id);}
 a->rec=(M8Records){b?b[0].bytes:NULL,b?(uint8_t *)(b+s):NULL,b?(uint8_t *)(b+s):NULL};if(m)(void)m8_records_append(&a->rec,ids,m,al,rl);
 if(p){Plugin *q=calloc(p,sizeof *q);a->pb=q[0].bytes;a->pe=a->pc=(uint8_t *)(q+p);}
 unsigned n=s+m+p;if(n){a->tb=calloc(n,sizeof(Tile));a->te=a->tb+n;for(unsigned i=0;i<n;i++)a->tb[i].obj=a->tb[i].label=&dummy;}
}
static void apps(void){
 /* the expected table, written a second time, in stock's default order */
 static const struct {const char *name;unsigned row;} want[]={{"recorder",0},{"translation",15},{"aiSubtitle",1},{"conversationAssist",2},{"todo",3},
  {"navigation",4},{"prompter",5},{"ai_memory",6},{"focusmode",7}};
 char s[64];unsigned seen=0;CHECK(sizeof want/sizeof *want==FM_APPS,"nine apps");
 for(unsigned i=0;i<FM_APPS;i++){snprintf(s,sizeof s,"com.rayneo.liteos.%s",want[i].name);CHECK(row(s)==want[i].row,want[i].name);seen|=1u<<want[i].row;}
 CHECK(seen==0x80ff,"nine different rows, none of our own tiles'");
 for(unsigned i=0;i<FM_APPS;i++)CHECK(fm_app_art[i].length==strlen(fm_app_art[i].id)&&fm_app_art[i].length>M8_SHORT_MAX,"the length is the name's, and too long for the short form");
 /* other apps, two of them as long as one of the nine */
 CHECK(row("com.rayneo.liteos.musechat")==FM_ART_NONE,"Muse keeps its picture");
 CHECK(row("com.rayneo.liteos.workpal")==FM_ART_NONE,"a name of another length");
 CHECK(row("com.rayneo.liteos.unknownX")==FM_ART_NONE&&row("com.rayneo.liteos.unknownXY")==FM_ART_NONE,"an unknown name as long as the recorder's or the lifelog's");
 CHECK(row("com.rayneo.liteos.recorde")==FM_ART_NONE&&row("com.rayneo.liteos.recorders")==FM_ART_NONE&&row("com.rayneo.liteos.recordex")==FM_ART_NONE&&
  row("dom.rayneo.liteos.recorder")==FM_ART_NONE&&row("com.rayneo.liteos.aisubtitle")==FM_ART_NONE,"one letter off");
 put(rec,"recorder");CHECK(fm_app_row(rec)==FM_ART_NONE,"a short-form id");
 (void)named("com.rayneo.liteos.recorder",0);rec[0]&=0xfe;CHECK(fm_app_row(rec)==FM_ART_NONE,"the words of a long form without its bit");
 for(unsigned k=0;k<M8_RECORD_TILES;k++){put(rec,m8_record_ids[k]);CHECK(fm_app_row(rec)==FM_ART_NONE,"one of our own records");}
 /* a record that must not be read: no text address (offset 0 holds the recorder's name), or a length that is none of the nine */
 (void)named("com.rayneo.liteos.recorder",0);set(M8_LONG_TEXT,0);CHECK(fm_app_row(rec)==FM_ART_NONE,"no text address");
 (void)named("com",0);set(M8_LONG_LENGTH,UINT32_MAX);CHECK(fm_app_row(rec)==FM_ART_NONE,"a wild length");
 (void)named("com.rayneo.liteos.recorder",1);CHECK(fm_app_row(rec)==FM_ART_NONE,"an app that stock doesn't know");
 (void)named("com.rayneo.liteos.recorder",2);CHECK(fm_app_row(rec)==0,"another type");
 free(arena);arena=NULL;
}
int main(void){
 apps();
 const uint8_t seven[]={0,1,2,3,4,5,6},three[]={6,0,3};Menu a;FMList o;
 build(&a,9,seven,7,0);CHECK(fm_list_read((uint8_t *)&a,&L,seven,7,&o)&&o.count==16&&o.records==16,"nine stock + seven module records: 16 items");
 CHECK(o.id[0]==FM_LIST_STOCK&&o.id[8]==FM_LIST_STOCK&&o.id[9]==0&&o.id[15]==6,"stock items then module ids in order");
 build(&a,9,three,3,2);CHECK(fm_list_read((uint8_t *)&a,&L,three,3,&o)&&o.count==14&&o.records==12&&o.id[9]==6&&o.id[11]==3&&o.id[12]==FM_LIST_STOCK&&o.id[13]==FM_LIST_STOCK,"three module records, two plug-ins after them");
 CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"module count differs from the model: stand down");
 const uint8_t other[]={0,6,3};CHECK(!fm_list_read((uint8_t *)&a,&L,other,3,&o),"module order differs from the model: stand down");
 build(&a,9,NULL,0,0);CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"no module records (records hook failed): stand down");
 build(&a,9,seven,7,0);uint8_t tmp[20];memcpy(tmp,a.rec.begin,20);memcpy(a.rec.begin,a.rec.begin+9*20,20);memcpy(a.rec.begin+9*20,tmp,20);
 CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"a module record before a stock record: stand down");
 build(&a,9,seven,7,0);put(a.rec.begin+3*20,m8_record_ids[1]);CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"a module id among the stock records, the module block whole: stand down");
 build(&a,9,seven,7,1);a.te--;CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"fewer tiles than records + plug-ins: stand down");
 build(&a,9,seven,7,0);{Tile *more=calloc(17,sizeof *more);for(unsigned i=0;i<17;i++)more[i].obj=more[i].label=&dummy;free(a.tb);a.tb=more;a.te=more+17;}
 CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"more tiles than records + plug-ins: stand down");
 build(&a,9,seven,7,0);a.te=(Tile *)((uint8_t *)a.te-4);CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"partial tile vector: stand down");
 build(&a,9,seven,7,0);a.tb[3].label=NULL;CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"a tile without its label: stand down");
 build(&a,9,seven,7,0);a.tb[14].obj=NULL;CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"a tile without its object: stand down");
 build(&a,0,NULL,0,0);CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"empty list: stand down");
 build(&a,58,seven,7,0);CHECK(!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"58 stock + 7 module records (over 64: the append refuses, no module records): stand down");
 build(&a,57,seven,7,1);CHECK(a.te-a.tb==65&&!fm_list_read((uint8_t *)&a,&L,seven,7,&o),"64 records + 1 plug-in = 65 tiles (over 64): stand down");
 build(&a,57,seven,7,0);CHECK(fm_list_read((uint8_t *)&a,&L,seven,7,&o)&&o.count==64,"64 tiles: read");
 build(&a,0,seven,7,0);CHECK(fm_list_read((uint8_t *)&a,&L,seven,7,&o)&&o.count==7&&o.id[0]==0,"module records only (empty stock list): read");
 CHECK(!fm_list_read((uint8_t *)&a,&L,seven,0,&o)&&!fm_list_read(NULL,&L,seven,7,&o),"no model or no menu: false");
 printf("%s: %d failure(s)\n",fails?"FAIL":"PASS",fails);return fails!=0;
}
