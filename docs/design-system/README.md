Cuckoo OS has two surfaces that work as a pair. The **phone** is where people set things up, read and decide, and it follows Apple's Human Interface Guidelines. The **glasses** are where people glance while doing something else, and they follow the rules of a waveguide, not a screen. A rule that is right on one surface is often wrong on the other. Use this book to tell which is which.

## The two surfaces

| | Phone (iOS addon, UIKit) | Glasses (RayNeo iO, LVGL firmware) |
|---|---|---|
| Job | Configure, read, decide | Glance, then look away |
| Canvas | Safe-area layout, Dynamic Type | 540×180 app page, 540×220 menu, about 21.8° × 7.3° |
| Color | System appearance: `bg`, `label`, lime `accent` | Green mono on black: `lens-full` → `lens-track`; black is transparent |
| Units | Points; text styles | Visual angle; `lens-ppd` converts to pixels |
| Most important item | Top of the screen, near the title | Bottom band **B**, near the natural line of sight |
| Input | Touch, VoiceOver, keyboard | Wheel (1-D), short press, long press, voice |
| Actions | Buttons | No buttons: focus caret plus press |

## Content fundamentals

- **Plain, short, verb-first.** Say what will happen: "Start navigation", "Check for update", "Show on glasses". Avoid system words such as "payload", "lease" or "opcode" in UI. They belong on Developer pages.
- **Sentence case** everywhere ("Glasses firmware", not "Glasses Firmware"). No ALL CAPS, no exclamation marks, no emoji.
- **Address the user as "you" only when needed.** Most rows are nouns ("Screen timeout"), and their value states the current state ("Always", "25 min", "Ready to check"), never a description.
- **Keep to the text budget** in [SPEC.md](SPEC.md#text-budget): a row title of up to three words, one footer sentence for a consequence, the rest behind the page's (i), warnings in the confirm.
- **Every string goes through `TIOText()`** with an EN and a ZH-Hans value in `i18n/strings.jsonl`. Design for ZH being about 40% shorter and EN about 30% longer than the mockup. Rows wrap; they never truncate meaningful text.
- **Glasses copy is a glance.** Use at most 4 words in band B ("Turn right", "100 m"), numbers before nouns, and units abbreviated ("km", "min"). Never put instructions in band B. Instructions are hints, and hints are transient (see Glasses foundations).
- Real examples to keep: "Ready to check", "Looks up lyrics on lrclib.net using only the song title, artist, and duration."
- Keep row titles short enough not to truncate: the Music page's row is "Album covers", not "Album covers for songs from other apps"; the footer says the rest.

## Phone foundations (iOS)

**Appearance.** Follow the system light and dark setting. Do not set `overrideUserInterfaceStyle`. The only exception is a lens preview, which always renders `lens-black` because it depicts the glasses. Dark keeps Cuckoo OS's plum surfaces, and light uses the iOS grouped greys.

**Color.**
- Screens sit on `bg`. Grouped cells, sheets and cards sit on `bg-raised`.
- Text is `label`, and subtitles and section text are `label-secondary`.
- `label-tertiary` is only for disabled and placeholder text.
- In dark, a `bg-sunken` fill hardly shows on `bg-raised`. Where it marks something to tap, such as a cell of a Dashboard page, a 1pt `separator` line goes around it.
- Tint the whole hierarchy with `accent`: switches, selected segments, links, the text cursor.
- The one filled primary button per screen is `accent-fill` with `on-accent` text.
- Secondary buttons are `accent-soft` with `accent` text.
- Destructive actions use `status-danger`.
- Never use pure system blue or indigo for actions; `accent` replaces them.

**Status.** Status always pairs a symbol with a word: `status-ok` checkmark.circle.fill "Connected", `status-warn` exclamationmark.triangle.fill "Update ready", `status-danger` xmark.octagon.fill "Transfer failed". Never rely on color alone.

**Type.**
- Use only the text styles `large-title`, `title2`, `title3`, `headline`, `body`, `subheadline`, `footnote` and `caption`, through `UIFont preferredFontForTextStyle:`. Set `adjustsFontForContentSizeCategory = YES`.
- Never use `systemFontOfSize:` in phone chrome. The `tio-design-literals` test group (`ios-addon/tests/design_literals.py`) fails on any fixed font size or color literal outside `TIODesign` and the glasses-preview surfaces it lists.
- Use monospaced digits (`TIODesignMonospacedDigitFont`) for sizes, hashes and timers.
- Layouts must work at AX5. Rows grow, and horizontal button pairs stack vertically above `accessibilityLarge`.

**Layout.**
- Most screens are `UITableViewStyleInsetGrouped` with system section radius `radius-lg`. Keep that structure.
- Inside custom cells, use `space-4` horizontal and `space-3` vertical padding, and `space-2` between stacked labels.
- Separate unrelated blocks by `space-8`.
- Every tappable thing is at least `hit-min` (44pt). Full-width buttons are `button-height` (50pt) capsules (`radius-pill`).

**Navigation.**
- Cuckoo OS is a navigation stack. Home has a large title; Glasses, Settings, Developer and every feature page push with standard titles. Where each thing lives is in [SPEC.md](SPEC.md#phone-structure).
- A page title is never cut. A large title takes the largest size that fits on its line (`TIODesignFitLargeTitle`). On a page with several bar buttons the standard title shrinks a little (`TIODesignFitTitle`).
- A choice opens a pushed list page (`TIOKitChoiceController`); a page that must stay on screen under it, such as a running camera, shows the list in a sheet. Use sheets for confirms, and full-screen covers only for the OTA wizard.
- Close is the system xmark in the top-trailing bar slot. On Home the gear beside it opens Settings; on other pages Info is the info.circle button beside it.

**Motion.** Use system transitions only. When `UIAccessibilityIsReduceMotionEnabled()` is on, replace slides with cross-fades and stop any looping animation.

**Accessibility.**
- Every control has an `accessibilityLabel` in the user's language. Toggle rows read as one element ("Show on glasses, switch, off").
- Decorative icon tiles are hidden from VoiceOver.
- Lens previews carry a summary label ("Glasses preview: Turn right in 100 metres").

## Glasses foundations (waveguide)

The glasses are not a small phone. The field of view is about 23.5°, so the centre of it has to stay clear for the real world. There is no eye tracking. Edges lose brightness and color. Input is one-dimensional. Design for a two-second glance.

**1. Size everything by angle.** One degree is `lens-ppd` pixels (24.8, an unverified estimate). Write sizes as angles and convert. In firmware the shared tokens (`tio_ui.h`) follow that one number. The page layouts are fitted in pixels at 24.8 and refuse to build at any other value, so a measured ppd that differs means laying the pages out again. Human-factors practice (for example MIL-STD-1472) puts minimum legible character height around 16–24 arcminutes. Our floor is `lens-min` (16px, about 39′ em and about 27′ cap height). Use only the ramp `lens-hero` 48, `lens-primary` 32, `lens-title` 24, `lens-body` 20, `lens-label` 18, `lens-min` 16. On our own pages the glasses draw `lens-min`, `lens-label` and `lens-body` with the 16px glyphs of turbo-px16, our pixel font, each in its own role's box and on its base line; a letter is 8px wide and a Chinese character 16px. `lens-title` is the 12px pixel font doubled: 12px a letter, 24px a Chinese character. A row that holds a character the pixel tables lack, or that would not fit its box in pixel letters, is drawn whole in the stock font of its size, so one row never mixes two fonts. There are no pixel letters for 26, 28, 32 and 48px, which stay in the stock font. 14px is retired. The lock screen's PIN digit is a drawn glyph like the navigation turn arrow, not type: 34×50 px with 5 px round strokes, so it is not bound by the ramp.

**2. Priority runs bottom-up.** The display sits high in the field of view, so the lower an item sits, the closer it is to where the eye naturally rests.
- **Band B** (`lens-band-b`, y 112–172) holds the single thing the page is for: the turn and distance, the current lyric, the timer, the answer.
- **Band M** (`lens-band-m`, y 56–112) holds supporting detail: the remaining distance, the next lyric, the question that was asked.
- **Band T** (`lens-band-t`, y 12–56) holds ambient information: time and battery, the road being passed, the page title, and the transient hint.
- **The top `lens-reserve-top`** (12px) and the bottom `lens-reserve-bottom` (8px) stay empty, which leaves room for the display-height and depth shift. The app's display-height setting only moves this window inside a fixed optical field.
- **Within a band, primary text stays inside `lens-core-x`** (x 40–500), where both eyes overlap. Glyphs such as the turn arrow and album art may use the side insets.
- **A spatial element may span bands.** The map (148×144) sits in the right column and is anchored to the bottom of band B.

**3. Black is the container.** The waveguide adds light, so `lens-black` is see-through.
- Never draw filled boxes, cards, backgrounds or button shapes. Group items by position and intensity.
- Intensity steps down with priority: band B uses `lens-full`, band M uses `lens-high`, band T uses `lens-mid` (the `lens-label` role or larger only). The exceptions are all of the 16px or 20px roles: the notification card's app name and bell; the music track row (LyricStack, TMG24); the PIN screen's time and battery in band T (turbo-px16, TMG27); and dim `lens-body` text, which is the tuner's octave and its reading after the sound stops, the unfocused names and empty slots of My apps, and a mini-app's unfocused actions written at 20px.
- `lens-track` is for tracks and dividers, never text.

**4. No buttons. One-dimensional focus.**
- The wheel moves focus, a short press acts, and a long press goes back or exits, on every page.
- Focus is shown by brightness (`lens-full` versus `lens-mid`) plus the caret (`lens-caret`, a 24×3 bar under the focused item), never by an outline box.
- An "Exit" action is never listed, because long press already does it.
- A page has at most 5 focusable items. If there are more, it pages.

**5. Hints are transient.**
- Control hints ("Wheel: previous / next · Tap: pause") appear in band T at `lens-high` for `lens-hint-ms` (3 s) after a page opens or after the last input, then disappear.
- They never occupy band B. A permanent footer would spend the most valuable row on text that is read once.
- A command's confirmation is transient too: on the Music page a glyph and a word in band T at `lens-high` for `lens-feedback-ms` (1 s), then the hint or the track returns (LyricStack, TMG25).

**6. Motion.** In the menu, focus and caret moves use `lens-move-ms` (160ms ease-out, or 120ms on a page change); on other pages they are immediate. Between two positions from the phone the map moves on at the last speed, for at most 8 s, and a correction is spread over at least 1 s (`nav_map.h`). There is no ambient or looping animation, and nothing moves while the wearer isn't giving input, except live data.

**7. Update rate.** Navigation data arrives at no more than 1 Hz, so layout must not reflow on each update. Fix the slots and change only the text inside them.

**8. Brightness is measured, not judged.** Glare comes from local hot spots, such as a dense filled glyph, not from total light. The rule:
- No 1° square may average more than `lens-peak-max` (0.45) in linear light (the mean of level^2.2 over a 25×25 px window).
- The one band-B primary readout (the turn arrow, the hero timer) may reach `lens-peak-max-primary` (0.65).
- Unfocused art stays at or below `lens-peak-max-unfocused` (0.20).
- Mini-app art outside band B is capped at `lens-mid`.
- Every host render passes the brightness gate, which uses this metric.

**9. Knob.** Every list moves one item per `lens-wheel-detent` raw counts. The token is a range: `min` 300, `max` 600, `step` 50, `default` 400 (about 5.0 items per ~2000-count turn at the default, 6.7 at 300, 3.3 at 600). The phone sets it inside that range, and the firmware, the wire format and the phone code all read the same four numbers (`TIO_WHEEL_DETENT_*`, `TML_DETENT_*`, `TIOLensWheelDetent*`). The menu wraps from the last item to the first; focus on a page clamps at its ends (see FocusCaret). Input lockouts are 200 ms on pages and 500 ms in music.

On stock 1.0.7.22 the app list is stock's: it moves at stock's own rate, and `lens-wheel-detent` applies inside our pages. Stock's own list stops at both ends; the knob hook (`m8_hook_knob`) takes it on from there, in the grid and in stock's one-app layout. When the turn goes as far past the last or the first app as stock takes for any next app (295 raw counts from rest, 589 for the second app of a turn), the list goes on at the other end. In the one-app layout the old app goes at once and the new one slides in from half a tile away, in the direction of the turn.

**Fast turns.** In a list of eight stops or more, a turn that is kept up fast moves two items for one, three with the Strong setting (`firmware/src/common-v1/knob_fast.h`). The start of a turn (the first four items in the app list, so a quick flick moves as far as it always did; the first two steps on the board), a turn back, a pause and every slow turn are exact: it takes about 1,700 counts in one motion, most of a turn of the wheel, before anything speeds up. A fast turn stops at the end of the list, its slower last steps too. A new turn after a pause goes on: in the app list to the other end, on the board out of the selection. The app list holds a fast turn at every setting, Off too. Fast turns apply to the app list, a board page's selection and the schedule list. They never apply to PIN entry, music, confirmations, cards, page steps or the brightness stops, where each step is a decision of its own; `firmware/tests/knob_fast_scope_test.py` holds the list. The phone sets it: Off, Normal (the default) or Strong.

## Iconography

- **Phone:** SF Symbols only, in `label` or `accent`.
  - Home's function tiles use a 30pt `icon-tile` (`radius-sm`) with a semibold glyph that fills a 20pt square. Setting rows on Glasses, Settings and Developer carry no icon.
  - Tile colors by section: Glasses `accent-fill`/`on-accent`, Assistant `tile-assistant`, Media `tile-media`, Developer `tile-developer`, each with a white glyph.
  - No custom image icons.
- **Glasses:**
  - Menu icons are 16 outline glyphs on a 48×48 grid with a 2.6-unit round stroke and no fills: nine for RayNeo's own apps and seven for ours. The SVG sources are the single source of truth, encoded to 4 bpp in `focus_menu_icons.h` (48px) and `tile_art.h` (68px). On Strix OS 1.0.7.22 RayNeo's apps get theirs by full package name; Muse, plug-ins and apps the firmware doesn't know keep their own pictures. The Carousel layout is stock's one-app list there and shows every icon at 68px, drawn from the SVG at that size. The grid draws ours at 32px (2 rows) or 28px (3 rows), and shrinks RayNeo's from the 68px picture to 30px or 26px, focused or not. On older bases our own carousel draws them at 80px (centre), 48 and 36px (neighbours), 64, 40 and 32px while a route runs. No focused icon passes `lens-peak-max`: the brightest is Translation at 68px, with 0.448, so a heavier line in that drawing or a larger size needs a new measurement (`firmware/tests/tmg8_icons_test.py`).
  - App and card icons are 1-bit (`mono1-msb`).
  - Turn arrows are drawn in a 64×56 box, which fits band B, with strokes 7px wide.
  - All of them are single-ink `lens-full`, or `lens-mid` when unfocused.
  - No emoji, and no pictograms smaller than 24px (about 1°).

## Don't

- **Phone:** don't force dark. Don't use `systemFontOfSize:`, raw `colorWithRed:`, or numeric constraint constants outside `TIODesign`. Don't leave a control without a label. Don't truncate meaningful text.
- **Glasses:** don't put the title at the top and the hints at the bottom (phone habit). Don't draw boxes or filled buttons, use text below 16px, light the whole field, use the top 12px, or show a hint for more than 3 seconds.
