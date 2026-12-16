#include "tile_models.h"

const TIOTileModel *const TIOTileModelProbe[TIO_TILE_VERSIONS]={&TIOTileModelV4,&TIOTileModelV3,&TIOTileModelV2,&TIOTileModelV1};

const TIOTileModel *TIOTileModelFor(unsigned version)
{
 switch(version){
 case 1: return &TIOTileModelV1;
 case 2: return &TIOTileModelV2;
 case 3: return &TIOTileModelV3;
 case 4: return &TIOTileModelV4;
 default: return NULL;
 }
}

const TIOTileModel *TIOTileModelOfReply(const uint8_t *wire,size_t n,TIOTileReply *out)
{
 for(size_t i=0;i<TIO_TILE_VERSIONS;i++){
  const TIOTileModel *model=TIOTileModelProbe[i];
  if(model->decode(wire,n,out))return model;
 }
 return NULL;
}

unsigned TIOTilePicture(unsigned version,unsigned id)
{
 static const uint8_t v4[]={7,8,9,10,16,11,12}; /* 16 is the tuner */
 switch(version){
 case 1: return id<13?id:TIO_TILE_NO_PICTURE;
 case 2: return id<4?id:id>4&&id<14?id-1:TIO_TILE_NO_PICTURE;
 case 3: return id<6?id+7:TIO_TILE_NO_PICTURE;
 case 4: return id<sizeof v4?v4[id]:TIO_TILE_NO_PICTURE;
 default: return TIO_TILE_NO_PICTURE;
 }
}
