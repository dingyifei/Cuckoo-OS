/* The tile model for whichever base the define selects: ids, ranks, masks, padding, and refusal of the other versions.
 * Four shapes (tile_config.h): no base define is version 1 (7 stock + 6 module ids), TD_STOCK_10611 version 2 (8 + 6),
 * TD_STOCK_10722 version 3 (the six module tiles only: stock keeps its own list, port decision D23), and the same with
 * TIO_TUNER version 4 (seven module tiles, the tuner after the Focus timer). */
#include "../src/menu-grid-v2/tile_config.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
static void put32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static uint8_t other_bank[32];   /* both banks of a store that holds only another version's file */
static int read_other(void *ctx,unsigned bank,uint8_t *p,size_t cap){(void)ctx;(void)bank;if(cap<32)return -1;memcpy(p,other_bank,32);return 32;}
#if defined(TD_STOCK_10611) && TD_STOCK_10611
_Static_assert(TT_VERSION==2&&TT_STOCK==8&&TT_ITEMS==14&&TT_HIDEABLE==0x1f00u&&TT_CAMERA==13&&TT_MIN_VISIBLE==9,"version 2: 8 stock + 6 module ids");
#elif defined(TD_STOCK_10722) && TD_STOCK_10722 && defined(TIO_TUNER) && TIO_TUNER
_Static_assert(TT_VERSION==4&&TT_STOCK==0&&TT_ITEMS==7&&TT_HIDEABLE==0x3fu&&TT_CAMERA==6&&TT_MIN_VISIBLE==1&&TT_ORDERS==5040,"version 4: the seven module ids only");
#elif defined(TD_STOCK_10722) && TD_STOCK_10722
_Static_assert(TT_VERSION==3&&TT_STOCK==0&&TT_ITEMS==6&&TT_HIDEABLE==0x1fu&&TT_CAMERA==5&&TT_MIN_VISIBLE==1,"version 3: the six module ids only");
#else
_Static_assert(TT_VERSION==1&&TT_STOCK==7&&TT_ITEMS==13&&TT_HIDEABLE==0xf80u&&TT_CAMERA==12&&TT_MIN_VISIBLE==8,"version 1: 7 stock + 6 module ids");
#endif
int main(void){
 TTConfig c;tt_default(&c);TTVisible map;assert(tt_valid(&c)&&tt_compact(&c,&map)&&map.count==TT_ITEMS);
 unsigned seen_counts=0;
 for(unsigned r=0;r<TT_ORDERS;r++)for(unsigned mask=0;mask<1u<<(TT_MODULE-1);mask++){
  TTConfig q;assert(tt_unrank(r,mask<<TT_STOCK,&q));uint16_t rank=9999;assert(tt_rank(&q,&rank)&&rank==r&&tt_compact(&q,&map));
  unsigned hidden=0;for(unsigned k=0;k<TT_MODULE-1;k++)hidden+=(mask>>k)&1u;assert(map.count==TT_ITEMS-hidden&&map.count>=TT_MIN_VISIBLE);seen_counts|=1u<<map.count;
  for(unsigned i=0;i<map.count;i++){unsigned id=map.ids[i];assert(id<TT_ITEMS&&map.rank[id]==i);if(i<TT_STOCK)assert(id==i);}
  assert(map.rank[TT_CAMERA]!=255);
 }
 assert(seen_counts==(((1u<<(TT_ITEMS+1))-1u)&~((1u<<TT_MIN_VISIBLE)-1u)));
 assert(!tt_unrank(0,1u<<TT_CAMERA,&c)&&!tt_unrank(TT_ORDERS,0,&c));
 if(TT_STOCK)assert(!tt_unrank(0,1u<<(TT_STOCK?TT_STOCK-1:0),&c));   /* a stock tile is never hideable (version 3 has none) */
 assert(!tt_unrank(0,TT_HIDEABLE+1u,&c)&&!tt_unrank(0,1u<<TT_ITEMS,&c));
 /* a version-1 file (the 13-item layout, as the 1.0.5.12 tree writes it) and a version-2 one */
 uint8_t f[32]={0};memcpy(f,"TTC1",4);f[4]=1;f[5]=13;put32(f+8,5);for(unsigned i=0;i<13;i++)f[12+i]=(uint8_t)i;put32(f+28,tt_crc(f,28));TTStored s;
 assert(tt_file_decode(f,32,&s)==(TT_VERSION==1));
 tt_default(&c);tt_file_encode(f,&c,5);assert(tt_file_decode(f,32,&s)&&f[4]==TT_VERSION&&f[5]==TT_ITEMS);
 for(unsigned o=0;o<=5;o++)if(o!=TT_VERSION){f[4]=(uint8_t)o;put32(f+28,tt_crc(f,28));assert(!tt_file_decode(f,32,&s));}
 f[4]=TT_VERSION;f[5]=TT_ITEMS+1;put32(f+28,tt_crc(f,28));assert(!tt_file_decode(f,32,&s));   /* the item count byte is the model's */
 /* a store left by another base (rollback or upgrade): both banks hold another version's file, so this model loads its defaults */
 for(unsigned o=1;o<=4;o++)if(o!=TT_VERSION){tt_default(&c);tt_file_encode(other_bank,&c,5);other_bank[4]=(uint8_t)o;put32(other_bank+28,tt_crc(other_bank,28));
  const TTIO io={NULL,read_other,NULL};TTStored l=tt_load(&io);TTConfig d;tt_default(&d);
  assert(l.readable&&l.generation==0&&l.config.hide==0&&!memcmp(l.config.order,d.order,TT_ITEMS));}
 /* every padding byte after the order must be zero */
 for(unsigned i=12+TT_ITEMS;i<28;i++){uint8_t g[32];tt_default(&c);tt_file_encode(g,&c,7);g[i]=1;put32(g+28,tt_crc(g,28));assert(!tt_file_decode(g,32,&s));}
 /* a version-1 wire command */
 TTCommand q={.request=1,.client=2,.op=TT_QUERY},o;uint8_t raw[32];tt_encode(raw,&q);assert(raw[4]==TT_VERSION&&tt_decode(raw,32,&o));
 for(unsigned v=0;v<=5;v++)if(v!=TT_VERSION){raw[4]=(uint8_t)v;put32(raw+28,tt_crc(raw,28));assert(!tt_decode(raw,32,&o));}
 /* a SET frame that this model accepts (rank 0, hide 0, nonzero token) is refused once only its version byte names the other model */
 TTCommand st={.request=1,.client=2,.token=9,.op=TT_SET},so;tt_encode(raw,&st);assert(tt_decode(raw,32,&so));
 for(unsigned v=0;v<=5;v++)if(v!=TT_VERSION){tt_encode(raw,&st);raw[4]=(uint8_t)v;put32(raw+28,tt_crc(raw,28));assert(!tt_decode(raw,32,&so));}
 TTReply a={.request=1,.client=2,.token=3,.op=TT_QUERY,.count=TT_ITEMS},b;tt_reply_encode(raw,&a);assert(tt_reply_decode(raw,32,&b));
 a.count=TT_ITEMS+1;tt_reply_encode(raw,&a);assert(!tt_reply_decode(raw,32,&b));
 printf("PASS tile model %u stock + %u module = %u items, hideable 0x%04x, all 0x%04x, camera %u, visible %u..%u, version %u refuses versions 0..5 but %u\n",
  (unsigned)TT_STOCK,(unsigned)TT_MODULE,(unsigned)TT_ITEMS,TT_HIDEABLE,TT_ALL,(unsigned)TT_CAMERA,(unsigned)TT_MIN_VISIBLE,(unsigned)TT_ITEMS,(unsigned)TT_VERSION,(unsigned)TT_VERSION);
}
