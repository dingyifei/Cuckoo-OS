/* Phone only: the version-1 tile model (1.0.5.x glasses). */
#undef TD_STOCK_10611
#undef TD_STOCK_10722
#define TD_STOCK_10611 0
#define TD_STOCK_10722 0
#define TIO_TT_PREFIX tio_tt1_
#define TIO_TILE_MODEL_NAME TIOTileModelV1
#define TIO_TILE_SIM_NAME TIOTileGlassesV1
#include "tile_model_rename.h"
#include "tile_config.c"
_Static_assert(TT_VERSION==1&&TT_STOCK==7&&TT_ITEMS==13,"tile_config.h does not match the version-1 model");
#include "tile_model_body.inc"
