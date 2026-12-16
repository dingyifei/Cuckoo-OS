/* Phone only: the version-2 tile model (1.0.6.11 glasses). */
#undef TD_STOCK_10611
#undef TD_STOCK_10722
#define TD_STOCK_10611 1
#define TD_STOCK_10722 0
#define TIO_TT_PREFIX tio_tt2_
#define TIO_TILE_MODEL_NAME TIOTileModelV2
#define TIO_TILE_SIM_NAME TIOTileGlassesV2
#include "tile_model_rename.h"
#include "tile_config.c"
_Static_assert(TT_VERSION==2&&TT_STOCK==8&&TT_ITEMS==14,"tile_config.h does not match the version-2 model");
#include "tile_model_body.inc"
