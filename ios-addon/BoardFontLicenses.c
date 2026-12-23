#include "BoardFontLicenses.h"
#include <string.h>

/* The files themselves, so that the app's texts cannot differ from the ones beside the tables. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wc23-extensions"
static const unsigned char Fusion[] = {
#embed "../firmware/src/font-v1/LICENSES/fusion-pixel-OFL.txt"
};
static const unsigned char Ark[] = {
#embed "../firmware/src/font-v1/LICENSES/ark-pixel-OFL.txt"
};
static const unsigned char Galmuri[] = {
#embed "../firmware/src/font-v1/LICENSES/galmuri-LICENSE.txt"
};
static const unsigned char Cubic[] = {
#embed "../firmware/src/font-v1/LICENSES/cubic-11-OFL.txt"
};
static const unsigned char Unifont[] = {
#embed "../firmware/src/font-v1/LICENSES/unifont-OFL.txt"
};
#pragma clang diagnostic pop

static const TIOBoardFontLicense Licenses[] = {
    {"Fusion Pixel Font", Fusion, sizeof Fusion}, {"Ark Pixel Font", Ark, sizeof Ark}, {"Galmuri", Galmuri, sizeof Galmuri},
    {"Cubic 11", Cubic, sizeof Cubic}, {"GNU Unifont", Unifont, sizeof Unifont}};
enum { Count = sizeof Licenses / sizeof Licenses[0], NameMax = 32 };

const TIOBoardFontLicense *tio_board_font_licenses(size_t *count) { *count = Count; return Licenses; }

const char *tio_board_font_licenses_page(void) {
    static char page[sizeof Fusion + sizeof Ark + sizeof Galmuri + sizeof Cubic + sizeof Unifont + Count * (NameMax + 3) + 1];
    if (page[0]) return page;
    size_t n = 0;
    for (size_t i = 0; i < Count; i++) {
        const TIOBoardFontLicense *l = &Licenses[i];
        size_t name = strlen(l->name);
        if (i) { page[n++] = '\n'; page[n++] = '\n'; }
        /* A file that begins with its font's name on a line of its own has its heading already. */
        if (l->length <= name || memcmp(l->text, l->name, name) || (l->text[name] != '\n' && l->text[name] != '\r')) {
            memcpy(page + n, l->name, name);
            n += name;
            page[n++] = '\n';
        }
        for (size_t k = 0; k < l->length; k++)
            if (l->text[k] != '\r' || k + 1 == l->length || l->text[k + 1] != '\n') page[n++] = (char)l->text[k];
    }
    page[n] = 0;
    return page;
}
