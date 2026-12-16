#ifndef TIO_TILE_MODELS_H
#define TIO_TILE_MODELS_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* Phone only. Each wrapper compiles the mirrored tile_config.c under its own base
 * define, with renamed symbols. Our tiles are module indexes 0..ours-1 of their model: Display,
 * Navigation, Music, Focus, My Apps, Camera in versions 1 to 3; Display, Navigation, Music, Focus,
 * Tuner, My Apps, Camera in version 4. So an index means a tile only together with its model
 * (TIOTilePicture names it). Camera is the last one and always shown. */
enum {TIO_TILE_VERSIONS=4,TIO_TILE_OURS_MAX=7,TIO_TILE_WIRE=74,TIO_TILE_NO_PICTURE=255,
      TIO_TILE_QUERY=0,TIO_TILE_SET=1,TIO_TILE_OK=0,TIO_TILE_BLOCKED=1,TIO_TILE_SESSION=2,TIO_TILE_STORAGE=3,TIO_TILE_UNAVAILABLE=4};
typedef struct {uint32_t request,token,generation,client;uint16_t rank,hide;uint8_t op;} TIOTileCommand;
typedef struct {uint32_t request,token,generation,client;uint16_t rank,hide;uint8_t op,count,result;} TIOTileReply;
typedef struct {
 unsigned version,items,stock,ours;
 bool (*encode)(const TIOTileCommand *,uint8_t wire[TIO_TILE_WIRE]);
 bool (*decode)(const uint8_t *wire,size_t n,TIOTileReply *); /* out may be NULL */
 bool (*to_wire)(const uint8_t *tiles,unsigned hidden,uint16_t *rank,uint16_t *hide);
 bool (*from_wire)(unsigned rank,unsigned hide,uint8_t *tiles,unsigned *hidden); /* `ours` indexes, here and in to_wire */
} TIOTileModel;
extern const TIOTileModel TIOTileModelV1,TIOTileModelV2,TIOTileModelV3,TIOTileModelV4;
extern const TIOTileModel *const TIOTileModelProbe[TIO_TILE_VERSIONS]; /* QUERY order: V4, V3, V2, V1 */
const TIOTileModel *TIOTileModelFor(unsigned version); /* 1..4, else NULL */
const TIOTileModel *TIOTileModelOfReply(const uint8_t *wire,size_t n,TIOTileReply *out);
unsigned TIOTilePicture(unsigned version,unsigned id); /* the icon (MenuLens.h), or TIO_TILE_NO_PICTURE */

#if TIO_UI_PREVIEW || TIO_TILE_GLASSES
/* Canned glasses for host tests and previews. Uses the model's real command
 * handling with two RAM banks, settings loaded, and the gate open. */
typedef struct {
 bool (*read)(const uint8_t *wire,size_t n,TIOTileCommand *);
 bool (*write)(const TIOTileReply *,uint8_t wire[TIO_TILE_WIRE]); /* any field values */
 void *(*make)(void);
 bool (*preset)(void *,const uint8_t *tiles,unsigned hidden);
 bool (*answer)(void *,const uint8_t *in,size_t n,uint8_t out[TIO_TILE_WIRE],uint32_t now_ms,uint32_t nonce);
 void (*reboot)(void *); /* keep the banks but reset runtime state and reload */
 uint32_t (*generation)(void *);
 size_t (*visible)(void *,uint8_t *ids,size_t capacity); /* compact the stored glasses config into wire ids */
 void (*destroy)(void *);
} TIOTileGlasses;
extern const TIOTileGlasses TIOTileGlassesV1,TIOTileGlassesV2,TIOTileGlassesV3,TIOTileGlassesV4;
#endif
#endif
