#ifndef TFT_FONT_TEST_H
#define TFT_FONT_TEST_H
/* Font test 1: the target of 'Call site font_preload' (build-inputs.json), in place of the preloader's state reset.
   Runs the reset, then puts the pixel tables ahead of Roboto on the 20 px and 24 px default-chain nodes. */
void tft_preload_shim(void);
#endif
