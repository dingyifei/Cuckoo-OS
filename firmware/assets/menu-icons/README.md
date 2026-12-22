# TMG8 menu icons

The 16 icon sources and the masters the device art is generated from.

| Path | Role |
| --- | --- |
| `svg/NN-name.svg` | Source of truth. 48x48 viewBox, white stroke. |
| `png/NN-name.png` | 48x48 RGB masters, rasterised from the SVG on black. Committed so the build never needs a renderer. |
| `provenance.json` | The rasterise command and the renderer versions behind each master. |
| `../../tools/encode_icons.py` | PNG masters to `src/focus-v1/focus_menu_icons.h` (4 bpp). |
| `../../tests/tmg8_icons_test.py` | Proves the committed header equals the regeneration from the masters. |

`NN` is the row of `fm_icon4`: 00 recorder, 01 live-captions, 02 live-assist, 03 todo, 04 map, 05 teleprompter,
06 lifelog, 07 do-not-disturb, 08 display-test, 09 navigation, 10 music, 11 pomodoro, 12 my-apps, 13 camera,
14 tuner, 15 translation.
`fm_icon_row()` in `focus_menu.c` maps a tile id to its row. The 14-item model (stock 1.0.6.11, 8 stock tiles) draws
rows 0..13 in order: row 4 is stock Navigation. The 13-item model (no stock base: host tests and the 1.0.5.12 phone
pair) has no tile for stock Navigation, so it draws rows 0..3 and 5..13. On stock 1.0.7.22 the module names only its own
seven tiles, rows 8..14.

`04-map` is a map pin drawn for stock Navigation in the style of the set (48x48 viewBox, white stroke 2.6, round caps
and joins, no fill). It is not vendor art. The arrow, `09-navigation`, stays on the module's Turbo Nav tile.
`15-translation` is a globe, our own drawing too: the outline the phone app shows for Translation.

## Regenerate

SVG to PNG (the test does not run it; run from this directory):

    for f in svg/*.svg; do rsvg-convert -w 48 -h 48 -b black "$f" -o "png/$(basename "$f" .svg).png"; done

PNG to header (from the firmware tree root):

    python3 -I tools/encode_icons.py            # writes src/focus-v1/focus_menu_icons.h
    python3 -I tools/encode_icons.py --check    # exit 1 unless the header is byte-identical to the regeneration
    python3 -I tests/tmg8_icons_test.py

[provenance.json](provenance.json) records the command above and the tool versions each master was made with.
`tests/tmg8_icons_test.py` reads that file, not this page.

A different renderer version may anti-alias a pixel differently. If the masters are ever re-rasterised, commit the new
PNGs and the regenerated header together.

## Format

Header: `fm_icon4[16][1152]`, 18432 B (`_Static_assert(sizeof fm_icon4==18432)` in `focus_menu.c`).
Per icon: 48 rows of 24 B. Pixel `pos = row*48 + col`; an even pixel is the high nibble, an odd pixel the low nibble.
Nibble = green level / 17 (integer division); the lens is green-only. The grid draws the icon at 28 px (3 rows) or
32 px (2 rows) with the existing nearest-neighbour `icon()` scaler and its unchanged gains (unfocused 0x77, focused 0xFF); the carousel
draws it at any size from 32 to 80 px with its own bilinear scaler (`car_icon` in `focus_menu.c`) and gains 0xFF/0x77/0x38.
80 px is the measured maximum that stays under the `lens-peak-max` 0.45.
