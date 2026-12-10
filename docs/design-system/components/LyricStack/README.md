Synced lyrics on the glasses: the current line in band B, the next line in M, the track in T, and no previous line.

**Consumer provides:** the current and next lyric lines, plus the track and artist. Artwork is optional.

**Rules**
- **Current line:** `lens-title` in `lens-full`, up to two wrapped lines, which fill band B.
- **Longer current lines** grow up into band M (up to four `lens-title` lines, the next line hidden), then drop to five `lens-min` (16px) lines in turbo-px16 like the other 16px rows; only text that still does not fit ends in an ellipsis. The 16px fit counts every ASCII glyph at no less than 8px (turbo-px16's width). There is no 20px step: the firmware's 20px font draws 12px glyphs (TMG24).
- **Next line:** one line of `lens-min` (16px) in `lens-high`. It is the preview of what to sing next.
- **The previous line is dropped.** It has already been heard, so it isn't worth a band.
- **Track in T:** `lens-min`/`lens-mid`, centred on the optional 36×36 artwork in `lens-mid`. Album art at 144px is too large for an ambient role.
- **The 16px rows** (track, next line and the current line's last step) draw in turbo-px16, the notification card's pixel font (TMG24). The firmware's 20px font starts with 12px pixel tables, so the next line drew 12px glyphs before TMG24.
- **Per row, per text:** a 16px row whose text holds a character turbo-px16 lacks (a traditional hanzi, an emoji) draws that whole row in the stock 16px font instead, and goes back to turbo-px16 when its text is fully covered again. The notification card does not do this (TMG24).
- **Controls** use the transient hint, not a permanent line.
