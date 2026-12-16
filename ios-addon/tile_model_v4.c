/* Phone only: the version-4 tile model (1.0.7.22 glasses with the tuner). */
#undef TD_STOCK_10611
#undef TD_STOCK_10722
#undef TIO_TUNER
#define TD_STOCK_10611 0
#define TD_STOCK_10722 1
#define TIO_TUNER 1
#define TIO_TT_PREFIX tio_tt4_
#define TIO_TILE_MODEL_NAME TIOTileModelV4
#define TIO_TILE_SIM_NAME TIOTileGlassesV4
#include "tile_model_rename.h"
#include "tile_config.c"
_Static_assert(TT_VERSION==4&&TT_STOCK==0&&TT_ITEMS==7,"tile_config.h does not match the version-4 model");
#include "tile_model_body.inc"
