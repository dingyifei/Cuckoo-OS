#ifndef TFT_FONT_TEST_H
#define TFT_FONT_TEST_H
#include "font_abi.h"
/* Font test 1: the target of 'Call site font_preload' (build-inputs.json), in place of the preloader's state reset.
   Runs the reset, then, per size, makes the punctuation wrapper and puts the pixel tables ahead of Roboto on the 20 px
   and 24 px default-chain nodes. */
void tft_preload_shim(void);
/* TMG22: the target of 'Call site font_board_bold', in place of the board label's app_font_get: the same request, and a
   stock font that falls back into the pixel tables gets the fallback stock gives it. */
const TFTFont *tft_board_font(int size, int pixel, int kind, int style);
#endif
