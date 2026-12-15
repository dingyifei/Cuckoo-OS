# Do Not Disturb overlay art (TMG25)

The lottie that stock's Do Not Disturb (focus mode) overlay plays, in our style: the menu's moon, a progress ring for
the knob hold, and the off form. Stock loads its own animation from the OTA's `lotties.bin`; on a boot whose board guard
is on, and while the glasses' language is en-US, zh-CN, es-ES, fr-FR or it-IT, `dnd_lottie_load`
(`src/dnd-v1/dnd_overlay.c`) hands it this one instead; in any other language stock's own animation stays. Nothing here is vendor art: the moon is
our menu icon 07, the ring and the timing are drawn here, and the colours are the lens ramp.

| Path | Role |
| --- | --- |
| `svg/dnd-moon.svg` | Source. The moon on the 60 px canvas: the path of `../menu-icons/svg/07-do-not-disturb.svg` at 1:1, translated by (6, 6), 2.6 px round stroke, lens-full. |
| `svg/dnd-off.svg` | Source. The same moon at lens-mid, the off form. |
| `svg/dnd-ring.svg` | Source. The progress ring: the track (centre 30,30, radius 25, 2.6 px, lens-track) and one fill arc as an example (lens-full). |
| `dnd-overlay.json` | Generated. The lottie (no trailing newline). |
| `../../src/dnd-v1/dnd_lottie.inc` | Generated. The same bytes as a C string, `dnd_lottie_json`, with `DND_LOTTIE_BYTES`. |
| `preview/frame-00.svg`, `frame-40.svg`, `frame-89.svg` | Generated. Three frames drawn from the JSON's own beziers, for the design board (`docs/design-system/screens/LensDnd.dc.html`). |

`../../tools/dnd_lottie.py` reads the three sources, icon 07 and the lens ramp in `src/common-v1/tio_ui.h`. It refuses a
moon whose path is not icon 07's and a source colour that is not the token it stands for. `../../tests/dnd_lottie_test.py`
checks the result.

## Regenerate and check

From the firmware tree root:

    python3 -I tools/dnd_lottie.py            # writes the JSON, the include and the previews
    python3 -I tools/dnd_lottie.py --check    # exit 1 unless every output equals the regeneration
    python3 -I tests/dnd_lottie_test.py       # add --stock "$(python3 -I build.py --show stock-zip)" to compare shape types with stock's

## Format

60×60 px, 30 fps, frames 0 to 89 (`ip` 0, `op` 90), so a full play takes stock's 3 s hold. 33 shape layers with an
identity transform, each one group of one shape (`sh` or `el`), one stroke (`st`) and the group transform (`tr`). These
types are a subset of the ones stock's own overlay animation uses. No property is animated: each layer is visible from
its `ip` to its `op`, which also plays back cleanly when a released hold runs the animation in reverse.

## Timeline

| Frames | Shown |
| --- | --- |
| 0 | The moon alone (lens-full). Stock shows frame 0 on its on, wake-hint and exit-on-phone pages. |
| 1 to 83 | The ring track (lens-track). |
| 3 to 83 | The fill: 30 arcs of 12° clockwise from 12 o'clock (lens-full). Arc k (0 to 29) appears at frame ⌈2.7 (k + 1)⌉, so the ring is full at frame 81. |
| 84 to 89 | The ring is gone and the moon is lens-mid: the off form. Stock shows frame 89 on its off page. |

On the page the lottie object sits at y 54 (TOP_MID), so its ink, rows 57.7 to 110.3, lies inside band M (56 to 112).
