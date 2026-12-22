# TMG8 menu icons

The 16 icon sources and the masters the device art is generated from.

| Path | Role |
| --- | --- |
| `svg/NN-name.svg` | Source of truth. 48x48 viewBox, white stroke. |
| `png/NN-name.png` | 48x48 RGB masters, rasterised from the SVG on black. Committed so the build never needs a renderer. |
| `png68/NN-name.png` | 68x68 masters, rasterised from the same SVG, not enlarged from the 48x48 ones. |
| `provenance.json` | The rasterise command and the renderer versions behind each master. |
| `../../tools/encode_icons.py` | PNG masters to `src/focus-v1/focus_menu_icons.h` (48x48, 4 bpp) and `src/focus-v1/tile_art.h` (68x68 pictures). |
| `../../tests/tmg8_icons_test.py` | Proves the committed headers equal the regeneration from the masters, and measures the brightness. |

`NN` is the row of `fm_icon4`: 00 recorder, 01 live-captions, 02 live-assist, 03 todo, 04 map, 05 teleprompter,
06 lifelog, 07 do-not-disturb, 08 display-test, 09 navigation, 10 music, 11 pomodoro, 12 my-apps, 13 camera,
14 tuner, 15 translation.
`fm_icon_row()` in `focus_menu.c` maps a tile id to its row. The 14-item model (stock 1.0.6.11, 8 stock tiles) draws
rows 0..13 in order: row 4 is stock Navigation. The 13-item model (no stock base: host tests and the 1.0.5.12 phone
pair) has no tile for stock Navigation, so it draws rows 0..3 and 5..13. On stock 1.0.7.22 the module's seven tiles
draw rows 8..14, and RayNeo's nine apps, matched by full name (`fm_app_art` in `focus_list.h`), rows 0..7 and 15.

`04-map` is a map pin drawn for stock Navigation in the style of the set (48x48 viewBox, white stroke 2.6, round caps
and joins, no fill). It is not vendor art. The arrow, `09-navigation`, stays on the module's Turbo Nav tile.
`15-translation` is a globe, our own drawing too: the outline the phone app shows for Translation.

## Regenerate

SVG to PNG (the test does not run it; run from this directory):

    for f in svg/*.svg; do rsvg-convert -w 48 -h 48 -b black "$f" -o "png/$(basename "$f" .svg).png"; done
    for f in svg/*.svg; do rsvg-convert -w 68 -h 68 -b black "$f" -o "png68/$(basename "$f" .svg).png"; done

PNG to headers (from the firmware tree root):

    python3 -I tools/encode_icons.py            # writes focus_menu_icons.h and tile_art.h in src/focus-v1
    python3 -I tools/encode_icons.py --check    # exit 1 unless both headers are byte-identical to the regeneration
    python3 -I tests/tmg8_icons_test.py

[provenance.json](provenance.json) records the commands above and the tool versions each master was made with.
`tests/tmg8_icons_test.py` reads that file, not this page.

A different renderer version may anti-alias a pixel differently. If the masters are ever re-rasterised, commit the new
PNGs and the regenerated headers together. `scripts/reviewed-assets.json` holds the SHA-256 of every PNG.

## Format

Header: `fm_icon4[16][1152]`, 18432 B (`_Static_assert(sizeof fm_icon4==18432)` in `focus_menu.c`).
Per icon: 48 rows of 24 B. Pixel `pos = row*48 + col`; an even pixel is the high nibble, an odd pixel the low nibble.
Nibble = green level / 17 (integer division); the lens is green-only. The grid draws the icon at 28 px (3 rows) or
32 px (2 rows) with the existing nearest-neighbour `icon()` scaler and its unchanged gains (unfocused 0x77, focused 0xFF); the carousel
draws it at any size from 32 to 80 px with its own bilinear scaler (`car_icon` in `focus_menu.c`) and gains 0xFF/0x77/0x38.
80 px is the measured maximum that stays under the `lens-peak-max` 0.45. On stock 1.0.7.22 only the grid uses this header, for
the module's own tiles.

`tile_art.h` holds `fm_tile_art[16]`, pictures of 68x68 in stock's own image format, 2376 B each (38016 B): 16 colours of four
bytes (blue 0, green 255, red 0, alpha = the shade), then 68 rows of 34 B with the same nibbles. `m8_hook_tile` in `menu10.c`
gives them to stock's app list on 1.0.7.22: the module's tiles and RayNeo's nine apps show them at full size in the one-app
layout, and the grid shrinks those of RayNeo's apps (`tile_picture.h`). They stay in flash.
