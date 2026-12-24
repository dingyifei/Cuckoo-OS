# Glasses screenshot

A picture of what the glasses draw, sent to the phone as a file. Glasses: `firmware/src/dump-v1/dump_shot.c`. Phone: Cuckoo › Settings › Developer › Glasses screenshot (`ios-addon/GlassesShot.m`, `GlassesShotUI.m`). The glasses report the feature with caps bit 25 (`TD_CAP_SCREENSHOT`). A phone build that does not know the bit refuses the glasses' whole status, so the phone build goes on first.

## What it shows

The display controller of the glasses sends a buffer of 4 bits per pixel to the two panels. The screenshot is a copy of that buffer, 540 x 220 pixels, for one eye. Everything drawn is in it: our pages, the lock's notices, RayNeo's pages, notifications and other overlays, after scaling and the conversion to grey.

It can't show brightness, the optics, a fault of a panel, or a frame that got lost between the memory and the panel. If the picture is right and the eye sees something else, the fault lies after this buffer.

| Memory | Contents |
|---|---|
| Main buffer | Both eyes. A row is 302 bytes: 16 margin, 270 picture, 16 margin |
| Left and right buffer | One eye each. They are in use when an overlay has depth, and only then hold the last frame |

Stock's selector says how the last frame was sent: 0 whole, 1 in part, 2 per eye from the main buffer, 3 per eye. The eye's own buffer counts only with selector 3 and the eye-buffer flag. With 2 and 3 each eye can be shifted sideways, up to 32 pixels.

Our code only reads this memory. The screenshot calls no display routine of stock, and stock's display thread is never held.

## A whole picture

The display thread can start the next frame in the middle of the copy. So each try looks before and after the copy:

1. The panels are on.
2. No frame waits or is being sent, and no redraw is owed.
3. The start time of the last compose is the same in both looks. It is read before the words of step 2; read after them, a frame could start and end unseen.

If anything changed, the copy is thrown away. There is one try each 250 ms and at most 8. A page that draws without a pause can fail all of them; the answer is then "screen busy". The number of tries is in the file.

After a lock screen has gone, no copy is made until a frame that was handed over later is the one in the display. One such frame is not enough for good: LVGL draws in two memories by turns, and when the panel wakes while a frame still waits, stock drops that frame and composes the whole picture from the first memory, which can still hold the lock screen. So until a frame without the lock screen was drawn into the first memory, a dark panel or a dropped frame makes the lock's clock ask for the whole page again, and only a frame after that counts. That clock may stand still while the display is dark. So the lock's gate at stock's screen state update marks every "on" too, and the mark is used once the panel is on. The rule is `cover_settle` in `lock_native.c`.

## Messages

The commands are the 32-byte records of the [flash copy](flash-dump-design.md) (`dump_codec.h`, one file for both sides). The screenshot is operation 6. It is no region of the table: the phone compares the glasses' table with its own and stops the flash copy and the installer check when they differ. The records that were there before, the table and the range rule stay byte for byte as they were (`dump_frozen_test.c`).

| Record | Content |
|---|---|
| Command | session 0, a sequence that is not 0, region = eye (0 left, 1 right), flags, offset and length 0. No `HELLO` before it |
| Answer | after the copy, usually within 2 seconds and within 4 at most: result 0, a session of its own, a = 59464, b = tries, c = 0. Then the file follows. Or a reason, with zeros |
| `END` | when the transfer ends for a reason of the glasses' own: region 99, offset 0, length 59464 |
| `CANCEL` | with the answer's session: ends the transfer |

If the glasses lose the request inside, no answer comes, and after 30 seconds the next one is taken. So the phone needs a time limit of its own.

| Result | Meaning for a screenshot |
|---|---|
| 2 | Not paired or not connected, an update runs, or the glasses renew their recovery backup |
| 3 | Locked with the PIN, or a lock screen is still drawn (the "Unlocked" notice too) |
| 11 | Another screenshot, a flash copy, the installer check or a glasses shell session is open |
| 12 | Stock's own file sender is busy |
| 13 | No memory |
| 15, 16, 17 | The phone stopped asking, cancelled, could not be sent |
| 19 | The display is dark |
| 20 | The page kept drawing in all tries |
| 21 | The boot guard has switched our features off for this start. The caps bit is clear then too |

Results 19 to 21 come only with a screenshot.

**The file** is 59,464 bytes: a head of 64 bytes, then 220 rows of 270 bytes. A byte holds two pixels, the left one in its high half, from 0 (black) to 15. Its transfer id starts with `tiodump1` in hex like a flash copy's, and its name is `tio-dump1.<session>.<sequence>.99.0.e848.c0.u0.bin`.

| Byte | Head, little-endian |
|---|---|
| 0 | `TSC1` |
| 4, 5 | version 1; bits per pixel 4 |
| 6, 8, 10, 12 | 16 bits each: head length 64, width 540, height 220, row bytes 270 |
| 14, 15, 16 | eye; stock's selector; its eye-buffer flag |
| 17, 18 | shift of the left and of the right eye, signed, 1 = 2 pixels to the right |
| 19 | the panel's row on which the first row lies. A panel has 280 rows |
| 20 | tries, 1 to 8 |
| 24, 28 | 32 bits each: start time of the compose (a fast counter), the glasses' uptime in ms |
| 32 | the first 8 characters of the build code |
| 21 to 23, 40 to 63 | zero |

## On the phone

A try starts with a tap, at once or after a countdown of 5 seconds. The phone waits 10 seconds for the answer, and ends the transfer when no part of the file has come for 35 seconds. It never repeats a try by itself. If the answer comes after the phone gave up, the phone sends `CANCEL`, so the glasses are free for the next try.

The received file is deleted before its bytes are used. It becomes a picture only when its name, length, MD5, head and eye are the ones asked for. The PNG has 8 bits per pixel: the value of the glasses times 17.

The folder `Library/Application Support/TurboIOPrivateAddon/Screenshot/` in the app's container holds the last picture. It is readable for the app alone and not in the phone's backup.

| File | Contents |
|---|---|
| `last.png` | The picture |
| `last.bin` | The file as it came |
| `last.json` | The last try, written after the other two and after a failed try too: `at` (seconds since 1970), `result` ("ok" or why not), `eye`, `seconds`, and `glassesResult` when the glasses gave a result number. `picture` describes the two files: its own `at`, `md5` of `last.bin`, and the head's fields |

A failed try leaves an earlier picture as it is, so `picture.at` is then older than `at`. A program that waits for a picture looks for a new `at` with the result "ok". A tap on a greyed row starts no try and writes nothing, so such a program first reads the row: its text says why no picture can be taken now. A picture is replaced by the next one, removed by Delete, and removed once it is older than 24 hours. The app looks at the age when it starts, when it comes back to the front, every 3 seconds while the page is open, and at each change of the connection or of the glasses' status, in the background too. If iOS has stopped or suspended the app, the picture goes as soon as the app runs again.

The wire log leaves out every file event whose transfer id starts with `tiodump1`. It gets one line for each try with its result.

## Guard rails

| Rule | Where | Test |
|---|---|---|
| No write to the display's memory | `dump_io_screen`, `dump_shot.c` | `dump_core_test.c`, `dump_native_test.c`: the display's memory of the tests can't be written |
| The eight stock addresses are the right ones | the `stock_lcd_*_ldr` rows, `stock_layout.h` | the build refuses a row whose stock bytes differ; `shot_stock_test.py`, `stock_layout_test.py` |
| The same buffer, shift and row that stock would take | `picture`, `panel_row` | `shot_stock_test.py` runs stock's own display capture from the image and compares |
| No lock screen in the picture | `cover_settle` in `lock_native.c` | `lock_native_test.c` |
| Its own gate, asked at the command, at each try and each second of the transfer | `dump_io_shot_gate` | `dump_native_test.c`, `dump_core_test.c` |
| The flash copy keeps its rules (5 minutes after a start, battery, temperature). A screenshot has none of these three: it reads no flash | `dump_io_gate` | the same |
| Nothing before the first command: no memory, no timer, no file | `dump_shot_command` | `dump_core_test.c` |
| Nothing is sent without a tap, or to firmware without the bit | `GlassesShot.m`, `GlassesShotSend.m` | `GlassesShotTests.m`, `GlassesShotPageTests.m` |
| A failed try never looks like a picture, and a damaged file is never shown | `GlassesShot.m` | the same |
| The picture never gets into the wire log | `WireLog.m` | `WireLogTests.m` |
| One thing at a time, and everything given back on every way out | `open`, `end` in `dump_core.c` | `dump_core_test.c` |

Before the boot guard has decided, about 30 seconds after a start, a screenshot is allowed. The glasses don't refuse one during a call or a voice recording; what the transfer does to the sound then is untested.
