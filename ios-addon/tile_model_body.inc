/* Included after the wrapper's copy of tile_config.c. */
#include "tile_models.h"

_Static_assert((int)TT_QUERY==TIO_TILE_QUERY && (int)TT_SET==TIO_TILE_SET &&
               (int)TT_OK==TIO_TILE_OK && (int)TT_BLOCKED==TIO_TILE_BLOCKED &&
               (int)TT_SESSION==TIO_TILE_SESSION && (int)TT_STORAGE==TIO_TILE_STORAGE &&
               (int)TT_UNAVAILABLE==TIO_TILE_UNAVAILABLE,"tile wire constants differ");
_Static_assert((int)TT_MODULE==TIO_TILE_OURS && TT_CAMERA==TT_STOCK+TIO_TILE_CAMERA &&
               (TT_HIDEABLE>>TT_STOCK)==TIO_TILE_HIDEABLE &&
               TT_MIN_VISIBLE==TT_STOCK+1,"tile module layout differs");

static bool encode(const TIOTileCommand *q,uint8_t wire[TIO_TILE_WIRE])
{
 if(!q||!wire)return false;
 TTCommand cmd={.request=q->request,.token=q->token,.generation=q->generation,.client=q->client,
                .rank=q->rank,.hide=q->hide,.op=q->op};
 uint8_t raw[32];
 tt_encode(raw,&cmd);
 return tt_decode(raw,sizeof raw,&cmd)&&tt_carrier(wire,raw,false)==TIO_TILE_WIRE;
}

static bool decode(const uint8_t *wire,size_t n,TIOTileReply *out)
{
 uint8_t raw[32];
 TTReply r;
 if(!tt_uncarrier(wire,n,raw,true)||!tt_reply_decode(raw,sizeof raw,&r))return false;
 if(out)*out=(TIOTileReply){.request=r.request,.token=r.token,.generation=r.generation,.client=r.client,
                            .rank=r.rank,.hide=r.hide,.op=r.op,.count=r.count,.result=r.result};
 return true;
}

static bool to_wire(const uint8_t tiles[TIO_TILE_OURS],unsigned hidden,uint16_t *rank,uint16_t *hide)
{
 if(!tiles||!rank||!hide||(hidden&~(unsigned)TIO_TILE_HIDEABLE))return false;
 unsigned seen=0;
 for(unsigned i=0;i<TIO_TILE_OURS;i++){
  unsigned k=tiles[i];
  if(k>=TIO_TILE_OURS||(seen&(1u<<k)))return false;
  seen|=1u<<k;
 }
 TTConfig c;
 tt_default(&c);
 for(unsigned i=0;i<TIO_TILE_OURS;i++)c.order[TT_STOCK+i]=(uint8_t)(TT_STOCK+tiles[i]);
 c.hide=(uint16_t)(hidden<<TT_STOCK);
 if(!tt_rank(&c,rank))return false;
 *hide=c.hide;
 return true;
}

static bool from_wire(unsigned rank,unsigned hide,uint8_t tiles[TIO_TILE_OURS],unsigned *hidden)
{
 TTConfig c;
 if(!tiles||!hidden||!tt_unrank(rank,hide,&c))return false;
 for(unsigned i=0;i<TIO_TILE_OURS;i++)tiles[i]=(uint8_t)(c.order[TT_STOCK+i]-TT_STOCK);
 *hidden=hide>>TT_STOCK;
 return true;
}

const TIOTileModel TIO_TILE_MODEL_NAME={TT_VERSION,TT_ITEMS,TT_STOCK,encode,decode,to_wire,from_wire};

#if TIO_UI_PREVIEW || TIO_TILE_GLASSES
#include <stdlib.h>

typedef struct {
 uint8_t banks[2][32];
 size_t sizes[2];
 TTState st;
 TTIO io;
} TileGlasses;

static int read_bank(void *ctx,unsigned bank,uint8_t *out,size_t capacity)
{
 TileGlasses *g=ctx;
 if(bank>=2||g->sizes[bank]>capacity)return -1;
 memcpy(out,g->banks[bank],g->sizes[bank]);
 return (int)g->sizes[bank];
}

static bool write_bank(void *ctx,unsigned bank,const uint8_t *data,size_t n)
{
 TileGlasses *g=ctx;
 if(bank>=2||n!=sizeof g->banks[bank])return false;
 memcpy(g->banks[bank],data,n);
 g->sizes[bank]=n;
 return true;
}

static bool decode_command(const uint8_t *wire,size_t n,TTCommand *out)
{
 uint8_t raw[32];
 return tt_uncarrier(wire,n,raw,false)&&tt_decode(raw,sizeof raw,out);
}

static bool read_command(const uint8_t *wire,size_t n,TIOTileCommand *out)
{
 TTCommand q;
 if(!out||!decode_command(wire,n,&q))return false;
 *out=(TIOTileCommand){.request=q.request,.token=q.token,.generation=q.generation,.client=q.client,
                       .rank=q.rank,.hide=q.hide,.op=q.op};
 return true;
}

static bool write_reply(const TIOTileReply *r,uint8_t wire[TIO_TILE_WIRE])
{
 if(!r||!wire)return false;
 TTReply reply={.request=r->request,.token=r->token,.generation=r->generation,.client=r->client,
                .rank=r->rank,.hide=r->hide,.op=r->op,.count=r->count,.result=r->result};
 uint8_t raw[32];
 tt_reply_encode(raw,&reply);
 return tt_carrier(wire,raw,true)==TIO_TILE_WIRE;
}

static void reboot(void *ctx)
{
 TileGlasses *g=ctx;
 if(!g)return;
 g->st=(TTState){.stored={.bank=1,.readable=true}};
 tt_default(&g->st.stored.config);
 g->st.stored=tt_load(&g->io);
 g->st.loaded=true;
}

static void *make(void)
{
 TileGlasses *g=calloc(1,sizeof *g);
 if(!g)return NULL;
 g->io=(TTIO){.ctx=g,.read=read_bank,.write=write_bank};
 reboot(g);
 return g;
}

static bool preset(void *ctx,const uint8_t tiles[TIO_TILE_OURS],unsigned hidden)
{
 TileGlasses *g=ctx;
 uint16_t rank,hide;
 TTConfig c;
 return g&&to_wire(tiles,hidden,&rank,&hide)&&tt_unrank(rank,hide,&c)&&tt_store(&g->io,&g->st.stored,&c);
}

static bool answer(void *ctx,const uint8_t *in,size_t n,uint8_t out[TIO_TILE_WIRE],uint32_t now_ms,uint32_t nonce)
{
 TileGlasses *g=ctx;
 TTCommand q;
 if(!g||!out||!decode_command(in,n,&q))return false;
 unsigned result=tt_accept(&g->st,&q,now_ms,q.op==TT_QUERY?nonce:0,true,&g->io);
 uint8_t raw[32];
 tt_reply(raw,&g->st,&q,result);
 return tt_carrier(out,raw,true)==TIO_TILE_WIRE;
}

static uint32_t generation(void *ctx)
{
 TileGlasses *g=ctx;
 return g?g->st.stored.generation:0;
}

static size_t visible(void *ctx,uint8_t *ids,size_t capacity)
{
 TileGlasses *g=ctx;TTVisible v;
 if(!g||!ids||!tt_compact(&g->st.stored.config,&v)||v.count>capacity)return 0;
 memcpy(ids,v.ids,v.count);
 return v.count;
}

const TIOTileGlasses TIO_TILE_SIM_NAME={
 .read=read_command,.write=write_reply,.make=make,.preset=preset,
 .answer=answer,.reboot=reboot,.generation=generation,.visible=visible,.destroy=free
};
#endif
