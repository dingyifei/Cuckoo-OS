/* Phone only: the version-3 tile model (1.0.7.22 glasses). */
#undef TD_STOCK_10611
#undef TD_STOCK_10722
#undef TIO_TUNER
#define TD_STOCK_10611 0
#define TD_STOCK_10722 1
#define TIO_TUNER 0
#define TIO_TT_PREFIX tio_tt3_
#define TIO_TILE_MODEL_NAME TIOTileModelV3
#define TIO_TILE_SIM_NAME TIOTileGlassesV3
#include "tile_model_rename.h"
#include "tile_config.c"
_Static_assert(TT_VERSION==3&&TT_STOCK==0&&TT_ITEMS==6,"tile_config.h has no version-3 model: core-layout's tile_config pair is missing");
#include "tile_model_body.inc"
