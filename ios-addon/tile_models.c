#include "tile_models.h"

const TIOTileModel *const TIOTileModelProbe[3]={&TIOTileModelV3,&TIOTileModelV2,&TIOTileModelV1};

const TIOTileModel *TIOTileModelFor(unsigned version)
{
 switch(version){
 case 1: return &TIOTileModelV1;
 case 2: return &TIOTileModelV2;
 case 3: return &TIOTileModelV3;
 default: return NULL;
 }
}

const TIOTileModel *TIOTileModelOfReply(const uint8_t *wire,size_t n,TIOTileReply *out)
{
 for(size_t i=0;i<sizeof TIOTileModelProbe/sizeof TIOTileModelProbe[0];i++){
  const TIOTileModel *model=TIOTileModelProbe[i];
  if(model->decode(wire,n,out))return model;
 }
 return NULL;
}

unsigned TIOTilePicture(unsigned version,unsigned id)
{
 switch(version){
 case 1: return id<13?id:TIO_TILE_NO_PICTURE;
 case 2: return id<4?id:id>4&&id<14?id-1:TIO_TILE_NO_PICTURE;
 case 3: return id<6?id+7:TIO_TILE_NO_PICTURE;
 default: return TIO_TILE_NO_PICTURE;
 }
}
