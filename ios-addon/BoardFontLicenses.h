/* The licenses of the pixel fonts in the app. The dashboard's picture (BoardLens.c) carries the glasses' font tables, made from Fusion Pixel
 * Font with characters of the three fonts after it, and a phone build carries the firmware, which also has a table made from GNU Unifont.
 * Their license, the SIL Open Font License 1.1, lets software carry them when every copy has the notices and the license with it. */
#ifndef TIO_BOARD_FONT_LICENSES_H
#define TIO_BOARD_FONT_LICENSES_H
#include <stddef.h>

typedef struct {
    const char *name;                   /* the font */
    const unsigned char *text;          /* its file in firmware/src/font-v1/LICENSES, byte for byte (UTF-8, not ended by a zero) */
    size_t length;
} TIOBoardFontLicense;

/* The texts, in the order of the page; *count is how many. */
const TIOBoardFontLicense *tio_board_font_licenses(size_t *count);
/* The page's text (TIOHelpView: paragraphs apart by an empty line, a short first line as the heading): every license in full, each under
 * its font's name, with line ends made alike. UTF-8, made once and kept. Main thread only. */
const char *tio_board_font_licenses_page(void);
#endif
