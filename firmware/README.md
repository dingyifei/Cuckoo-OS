# Cuckoo OS firmware

> **TMG27 is released** (2026-12-19, tag `fw/tmg27`, paired with `app/c41`). It is the first Cuckoo OS firmware on 1.0.7.22: the 1.0.7.22 port of TMG26 (the flash copy, the recovery backup's status word, the TMG25 music controls and Do Not Disturb overlay) with the backup refresh (`src/recovery-v1`), the Bluetooth-core head-motion module (`bth` in `build-inputs.json`) and its read-only readout, the worn-lock fix, the read-only wear-chip probe, the glasses shell's read-only Tier A commands (`src/shell-v1`, caps bit 22), the Live Rewind lock rule, the rule that locking ends a Muse voice turn, the recorder list guard, the skipped notification cards, the tuner, the text size, fast knob turns, the street map without a route and the navigation resume rule. C41 goes on the phone first: older phone builds refuse the status bits TMG27 adds ([status-bits.json](status-bits.json)). Its ZIP and hashes are in [RELEASE.md](../ios-addon/RELEASE.md#c41--tmg27-cuckoo-os-on-strix-os-10722). The release notes below still describe TMG26 and the 1.0.6.11 base, not TMG27.

The source for the patched Strix OS firmware of the RayNeo iO glasses. The build compiles a module, links it into stock `nuttx_ap.bin` at the patch sites pinned in `build-inputs.json` (`editCount`) and packs the result with the other stock payloads, unchanged, into an OTA ZIP.

There is one tree. The release label is the single line in [`RELEASE`](RELEASE). `build.py` names the ZIP from it, and `tools/phone_pins.py` requires a phone package under that label to be the tree's pinned ZIP. A phone package under any other label is checked against its own release tag `fw/<label>` (its ZIP, and its Bluetooth image when the tag pins one), so a new label in `RELEASE` never breaks the pins of a release already on the phone. Each released firmware is an annotated git tag `fw/tmgN`. Run `git show fw/tmgN` to see its ZIP hash and paired phone build. Release history lives in those tags, in git history and in [docs/CHANGELOG.md](../docs/CHANGELOG.md).

Agents never flash. The owner flashes, with the steps in [OTA.md](../ios-addon/OTA.md).

**C40 carries no firmware of ours.** It was released on 2026-12-18 (tag `app/c40`, no `fw/` tag) and flashes RayNeo's unchanged Strix OS 1.0.7.22, for RayNeo AI 1.0.37. The owner's glasses ran stock 1.0.7.22 from 2026-12-18 and run TMG27 since 2026-12-19. TMG27 is the last released firmware of ours; C40 can't flash it. Its record is in [RELEASE.md](../ios-addon/RELEASE.md#c40-the-recorder-and-stock-flasher).

## Notification cards that are gone from the phone (TMG27)

In C41 + TMG27, not confirmed on the glasses.

`src/notif-v1/notif_gone.c`, for stock 1.0.7.22. When several notifications come in a burst, stock shows their cards one after the other. A card that still waits its turn is now skipped when you have already opened or cleared its notification on the phone, or on another device that clears it there. Stock logs it as "item skipped by current conditions" and goes to the next one. The card on the lens always finishes its seconds.

Everything else shows as in stock:
- every text while message reply is on;
- a card that came before the phone's link dropped, because the phone numbers its notifications anew on the next link. The same when stock subscribes to the phone's notifications again on a live link, as it does by itself after a failed fetch;
- every card while the glasses don't see such a change. They see it through music from any app: from about 30 s after each start (a card that came before that shows), not with the board guard off, and not for the rest of a boot in which music from any app was stopped by a failure;
- a card whose removal is older than the newest 32, after a long "Clear all";
- a notification opened before its card arrived in the queue, a matter of milliseconds.

Cards that stock drops while the glasses are folded, in Do Not Disturb, or busy with the assistant, captions or a similar page are not brought back.

**Device check.** Wait about 30 s after a start, with the board guard on. With an app other than Messages (texts are skipped only while message reply is off): send yourself two messages in quick succession and open the second on the phone while the first is on the lens. The second doesn't show. Then three in a row with nothing opened: all three show. Then switch the phone's Bluetooth off and on, and get two new messages: both show.

## The street map without a route (TMG27)

In C41 + TMG27, but the map does not appear on the glasses (2026-12-21): the Navigation tile shows "Start nav on phone", then "No position". So the page and its five-second timeout work, and the phone's map does not arrive. The cause is open; it is a known issue for TMG28.

The Navigation tile opens the waiting page, which asks the phone for the map once, and again on each press. A phone that knows the question answers with a scene marked "no route" (byte 3 of the scene, `src/navigation-runtime-v1/nav_runtime.c`). The page then shows the street map at the right with a ring in place of the arrow, the next intersection with its metres and the street met, and a small sign of the ways on. It has no trip line and no arrival time. After 30 s without the phone it says the data is old, and a press on an old map asks the phone again. The page closes two minutes after it opened or was last pressed. Only the tile brings it back, never the come-back of a route's page. A route that starts takes the page over. Without the phone's map, after five seconds the waiting page says "No position" and "Open RayNeo AI on the phone". Old phones never send the mark, so they see what they always did. Old glasses refuse it with BAD_PACKET before they change anything, which tells the phone.

**Device check.** With a phone that has the map: open the Navigation tile with no route running. The street map comes with the next intersection. Leave it for two minutes: it closes and doesn't come back by itself. Open the tile again: it is back. Start a route on the phone: the route takes the page over.

## TMG26

TMG26 was released with C39 on 2026-12-16 (tags `fw/tmg26` and `app/c39`). The owner flashed TMG26 from C39 on 2026-12-16.

TMG26 is TMG25 plus a spare Bluetooth file, a read-only copy of the glasses' flash for the phone, the status of the recovery backup, and the next song by a forward turn of the knob. It is a preparation build for a newer Strix OS version. The release record, with every hash, the known limits and what was checked, is in [RELEASE.md](../ios-addon/RELEASE.md#earlier-release-c39--tmg26), and the checklist is the [TMG26 device check](#tmg26-device-check). **C39 goes on the phone first:** C38 and older refuse TMG26's status. C38 + TMG25 is the way back. C39 cannot flash TMG25, so going back starts with installing C38.

| | |
| --- | --- |
| Phone build | C39 (release `c39` in `ios-addon/releases.json`) |
| ZIP SHA-256 | `ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650` (10,333,562 bytes) |
| `nuttx_ap.bin` | 9,467,464 bytes, 646,912 more than TMG25; 132,536 below the 9,600,000-byte limit; module 1,500,220 bytes |
| Pinned copy | `$TURBO_INPUTS/tmg26/` |

The ZIP keeps its pinned file name, `StrixOS-1.0.6.11-CuckooOS-TMG26-CANDIDATE-NOT-APPROVED.zip`. `nuttx_bth.bin` is TMG25's. The status adds bit 16 (flash copy), bit 17 (recovery backup) and, only while the spare Bluetooth file is in use, bit 18; all are listed in [status-bits.json](status-bits.json).

### What TMG26 adds

**The next song by the knob** (`src/music-runtime-v1`). A forward turn on the Music page now asks the phone for the next song. On TMG25 it sent "resume" instead: the glasses showed Next, and the song stayed. A press and a backward turn were right.

**The recovery backup status** (`src/diagnostics-v1`). On a status query the glasses read the file list in the recovery backup and check each file's name, size and first bytes, as the update installer does, and send the result with the status. They only read. The check compares no contents, so only COMPLETE from [tools/flash-dump](../tools/flash-dump/README.md) opens a flash step. A query stops at 500 ms, but it always finishes at least one more file; the next query goes on from there. A finished result is kept until the files may have changed.

**The backup refresh** (`src/recovery-v1`). After a confirmed update the glasses renew the recovery backup from that update's own files, in a background task. New updates are refused while it runs.

- **What "verified" means.** The files were checked by hash when they were written, and they are still there with the right sizes. It is not a fresh check of their contents. After a user-data reset, an earlier failed check is forgotten. Only COMPLETE from tools/flash-dump opens a flash step.
- **When it runs.** After a confirmed update, and at an ordinary start if the last attempt did not finish. After three failed attempts it stops until the next confirmed update.
- **When it gives up.** Before the old backup is touched, the run stops if the new files would not fit or if it would probably take longer than 180 s; the old backup then stays whole. Once the old file list is removed, the limit is 360 s.
- **Known limit: restarts.** Three restarts inside that last part leave no recovery backup until the next confirmed update.
- **Known limit: one attempt left.** If three attempts have already failed when an update is confirmed, that update gets one more attempt. Then a single restart inside that last part leaves no recovery backup until the next confirmed update.
- **Known limit: very slow writing.** The time check before the old backup is touched sees only how fast files are read. If the glasses write slower than about 50 KB/s, even the first attempt can lose the backup in that last part.
- **After three failed attempts**, at the next start the glasses delete the copies they kept of that update's files, to free the space. No repair sent from the phone is wired in this build. If one is added, after that point it can't take files from those copies, and must send every file the backup doesn't already hold right.
- **Known limit: a wrong file size.** If a backup file has the wrong size after a good refresh, the status says "not complete" and stays so until the next confirmed update. Neither an ordinary start nor a restart repairs it. The phone can't tell this from a failed refresh.

### Flash copy (TMG26)

`src/dump-v1` lets the phone read the glasses' NAND and main NOR, region by region and read-only. It adds caps bit 16 (`TD_CAP_FLASH_DUMP`), one call-site edit (the file sender's entry) and bound stock routines that only read. C39, the first phone build that knows bit 16, must be installed first. Nothing of it runs before the first command from the phone's Flash copy page. Design, coverage and guard rails: [docs/flash-dump-design.md](../docs/flash-dump-design.md).

### The spare Bluetooth file (TMG26)

**Not in this tree's 1.0.7.22 build.** `src/btc-fallback-v1` belongs to stock 1.0.6.11. On stock 1.0.7.22 `build-inputs.json` does not list it, so nothing is embedded and no site is hooked: the file does not fit beside that AP, and a 1.0.7.22 image that fails its first start goes back to 1.0.6.11 glasses firmware, which is where the file is needed. Bit 18 stays in `status-bits.json`: 1.0.6.11 glasses send it, and the number is never used again.

Stock's AP starts Bluetooth only with its own version's `bt_controller.bin`. After a failed update the glasses can run 1.0.6.11 again with another version's file in the resource partition; stock then restarts for ever, without Bluetooth. `src/btc-fallback-v1` is meant to end that loop. It has run in the emulator, in EMU-ONLY images and in the TMG26 candidate before its last two fixes, which do not touch this code (nine runs, all passed on 2026-12-15; what they showed is in [RELEASE.md](../ios-addon/RELEASE.md#what-was-checked-c39--tmg26)), never on glasses. C39 is the first phone build that reads its status bit; it shows "Running on the spare Bluetooth file" on Developer › Glasses runtime.

- `build.py` takes the file (632,384 bytes) from the pinned stock ZIP and links it at the end of the module's `.rodata`. It stops on any other size or SHA-256. The file is never in the tree. The audit checks that the AP holds it exactly once. Both happen only when the sources list in `build-inputs.json` names `btc-fallback-v1/btc_fallback.c`.
- The one edit (`Call site btc_load_failed`) replaces the failure log call in stock's loader. Stock's own checks run first, unchanged. A start with a good file runs none of our code (`tests/btc_image_test.py`).
- When the NAND itself did not start, stock's error goes back unchanged, and stock asserts and restarts as before.
- After any other failure the module logs stock's line, copies the embedded file to stock's buffer and runs the same checks on it. If they fail too, stock fails as before. Nothing is written to storage.
- While a start runs on the embedded file, the status carries bit 18 (`TD_STATE_OWN_BTC`). A phone that does not know the bit refuses the whole status during such a start, so the phone build that knows it goes on first. Every status bit is listed once in `status-bits.json`; take the next free bit there.

### TMG25

TMG25 was released with C38 on 2026-12-15 (tags `fw/tmg25` and `app/c38`). The owner flashed TMG25 from C38 on 2026-12-15.

TMG25 is TMG24 plus remote commands for the playing iPhone app, their feedback on the Music page, music from any app that is always on, and the Do Not Disturb overlay in our art style. The release record, with every hash, the known limits and what was checked, is in [RELEASE.md](../ios-addon/RELEASE.md#earlier-release-c38--tmg25), and the checklist is the [TMG25 device check](#tmg25-device-check). C37 + TMG24 is the way back from it. C38 cannot flash TMG24, so going back starts with installing C37.

| | |
| --- | --- |
| Phone build | C38 (release `c38` in `ios-addon/releases.json` at the tag `app/c38`) |
| ZIP SHA-256 | `aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7` (9,878,997 bytes) |
| `nuttx_ap.bin` | 8,820,552 bytes, 24,384 more than TMG24; 779,448 below the 9,600,000-byte limit; module 853,308 bytes |
| Pinned copy | `$TURBO_INPUTS/tmg25/` |

The ZIP keeps its pinned file name, `StrixOS-1.0.6.11-CuckooOS-TMG25-CANDIDATE-NOT-APPROVED.zip`. The status carries TMG24's capability bits (`TD_CAPS_TMG24`); support for remote commands is the answer to a probe, not a new bit.

### What TMG25 adds

**Remote commands** (`src/media-v1`). Play, pause, next and previous work for any iPhone app. The phone sends the command (TMQ1 op 3), and the glasses write it to the iPhone's AMS Remote Command characteristic from rnlink's control thread, one command at a time, and answer with the iPhone's result. A command the iPhone has not answered within a second is reported as such, and again when its answer comes. TMG24 drops op 3 without a reply. A key on the Music page goes to the phone first, which sends the command back, so the controls need C38 running and connected.

**Music from any app is always on.** The hook installs once the board guard decides on. A stored switch record (an Off that TMG24 kept) is read for the counters only, and a switch command from the phone is answered "on" and changes nothing. The read-only counters grow to 56 words in 14 pages. From TMG27 a search that ends without AMS, or is refused, stops the feature on that link only, and the next link searches again (p723(16)). Our own failed search no longer reaches ANCS (p723(17)).

**Feedback on the Music page** (`src/music-runtime-v1`). A command shows for one second with a glyph in the cover tile and a word in the track row: a lens key's at the press, whatever becomes of the command; a phone button's when the iPhone accepts it within a second. With C37 on the phone, a lens key on a song from another app shows its word while nothing is done. Known limit: after a pause and a quick skip to a new song, a real pause made elsewhere within 3 s of the first pause (`TM_FB_ECHO_MS`) is taken for its echo and is not shown.

**Do Not Disturb in our art style** (`src/dnd-v1`), [below](#do-not-disturb-in-our-art-style-tmg25). Before the guard decides, and on a boot it decides off, the overlay is stock's. Known limit: if the language switches to an uncovered one while Do Not Disturb is on, our art stays, with stock's font, until Do Not Disturb ends.

### TMG24, an earlier release

TMG24 was released with C37 on 2026-12-14 (tags `fw/tmg24` and `app/c37`). The owner flashed TMG24 from C37 on 2026-12-13. TMG24 is TMG23 plus music from any app (experimental, on by default, resuming after an iPhone Service Changed), the music page's rows at 16 px, the tomorrow marker on the board, the two charge-limit fixes and the knob fixes from the TMG23 card review. The release record, with every hash, the known limits and what was checked, is in [RELEASE.md](../ios-addon/RELEASE.md#earlier-release-c37--tmg24), and the owner's checklist is the [TMG24 device check](#tmg24-device-check). C36 + TMG23 is the way back from it. C37 cannot flash TMG23, and C36 refuses a TMG24 status, so going back starts with installing C36 and ends with flashing TMG23 from it.

| | |
| --- | --- |
| Phone build | C37 (release `c37` in `ios-addon/releases.json` at the tag `app/c37`) |
| ZIP SHA-256 | `60e9205f03e95b2bcd2c0cb2d21a85a5b9c3560577e5a79823d0d8c0bff16e9e` (9,875,502 bytes) |
| `nuttx_ap.bin` | 8,796,168 bytes, 13,824 more than TMG23; 803,832 below the 9,600,000-byte limit; module 828,924 bytes |
| Pinned copy | `$TURBO_INPUTS/tmg24/` |

The ZIP is the first named after the new name, `StrixOS-1.0.6.11-CuckooOS-TMG24-CANDIDATE-NOT-APPROVED.zip` (`build.py` names the product CuckooOS from TMG24 on; TMG23 and older keep their TurboIO names). Against TMG23 only `nuttx_ap.bin` and `OtaFileInfo.json` differ; `nuttx_bth.bin` is unchanged. `phone_pins.py` refuses four earlier TMG24 ZIPs as superseded: `a732bd35…`, flashed for the owner's test on 2026-12-09, whose characteristic lookup overflows a stack buffer; `3dbd916a…`, flashed on 2026-12-10, whose AMS search stalls when stock posts the search's completion before its results; `0e179dc7…`, flashed by the owner, whose AMS setup stops at SUBSCRIBE when the completion comes after the 5 s deadline; and `8c49ecc7…`, flashed on 2026-12-10, whose music from any app stops for the rest of the link after an iPhone Service Changed (seen about 70 minutes after boot).

### What TMG24 adds

**Music from any app** (`src/media-v1`). The glasses read now playing from any iPhone app through Apple's media service (AMS), on the link ANCS, stock's notification client, already holds. The module swaps five words of ANCS's client callback table, and only when the board guard's decision is on, the stored switch is on and every stock literal and table word it checks matches; otherwise stock stays untouched. Music from any app starts only after the guard decides 'on', about 30 s after each start (the first board construction). After three starts that end in a restart within 15 minutes, the board, the board's knob hold, the card's paging and music from any app are off. While that lasts, the phone's Music page says it is waiting for the boot guard. The track (title, artist, album, length) and the play state go to the phone as TMN1 records, and a new link sends the whole track set again. The switch travels as TMS: requests and TMR: replies and is stored on the glasses. It is on by default: `tms_load` reads on, generation 0, only when both banks read 0 bytes (no record was ever stored); a read error, ambiguous banks and a short, damaged or unknown record read off, nothing is written until the phone sets the switch, and an Off from the default is stored as generation 1 and persists (tmg24(22)). "On" after a disable in the same boot answers RESTART. A read-only request (TMQ1 op 2) returns one page of per-boot counters (TMC1, 52 words in 13 pages) for wire-log builds. The search goes on to SUBSCRIBE on the AMS result itself and claims only the one completion stock posts before it, never a later one (ANCS's), because stock posts a search's completion before its results: the second TMG24 ZIP waited for a completion after the result and its 5 s deadline turned the feature off every boot (tmg24(93)). Each step's deadline is now 30 s and only marks the step overdue (`cnt.overdue`, the phase and the tick); a late completion continues the sequence as on time, and a step that never completes waits until the disconnect settles it (tmg24(101)). After stock ANCS rediscovers on a live link (an iPhone Service Changed), the feature pauses, and the next status-0 ANCS write or subscribe completion with ANCS's discovery byte back at 0 writes the track and player attribute lists again on the kept Entity Update handle; a pause during our subscribe subscribes again first, with no lookup and no new search. READY clears the stopped flag. A pause during our search has no handle and stays stopped for that link. Bounds: 5 s between resumes on a link, at most 3 resumes on a link without a READY, and at most 32 resumes per boot that did not reach READY; a chain that reaches READY credits all its resumes, so successful resumes are not limited. Each refusal is recorded as a `TMC_RB_*` bit, and counter words 48 to 51 (the 13th page) report resumes started and reaching READY, the last resume and pause ticks, and the refusals (tmg24(20), tmg24(21), tmg24(23)). The parser accepts partial playback values and treats an overflowing track duration as unknown, and counts rejection reasons without text in words 44 to 46 (tmg25(1), tmg25(2), merged in tmg24(19)). The switch reads as off when one of its banks cannot be read (tmg24(88)); a lock boot that gets neither a timer nor an anchor frees the media block it allocated (tmg24(87)); a record send counts as failed only on a negative return (tmg24(95)). The status reports caps bit 15 (`TD_CAPS_TMG24` = `TD_CAPS_TMG20` | `TD_CAP_PHONE_MEDIA`); phones before C37 refuse it. The characteristic lookup gives stock's call room for its whole 28-byte record: the first TMG24 ZIP's 24-byte buffer overwrote the caller's saved register (tmg24(79), tmg24(80)). The owner approved the module's twelve new link rows on 2026-12-09.

**The music page at 16 px** (`src/music-runtime-v1`). The next lyric, the track line and the current lyric's last fit step are made at stock's 16 px font and, on a boot whose board guard is on, take turbo-px16, the card's font, through `notif_card_font_guarded()`. The current lyric fits at 24 px on two lines, 24 px on four, then 16 px on five; the 20 px step is gone, since the 20 px default chain starts with the 12 px pixel tables. A row whose text holds a code point turbo-px16 lacks, or a unit `tn_text_unit` refuses, draws in stock's 16 px font; the row breaks of a wrapped lyric do not count (tmg24(85)). The track row is put together in a scratch row and cut to one line of its 412 px label with an ellipsis, with runs of spaces folded (tmg24(86), tmg24(91)).

**The tomorrow marker** (`src/board-emu-v2`). A tomorrow schedule entry shows `TT_NAV_TOMORROW` ("tmrw " or "明日 ") before its title at the four board draw sites, through `tb_day_title`; the title buffers hold the stored title plus the marker, so the marker never cuts the stored title short.

**The charge limit's two known limits** (`src/battery-v1`, [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31)). After a release by the VCell floor, a side starts no new hold in the same insertion until a read shows the floor + 100 mV. After any read, the last-call tick of each chip fed within the gap moves to when the reads ended, so the limit's own failed read no longer starts a new run on the other chip; a stall in a dead chip's own stock keep-alive still can (narrowed, not fixed).

**Knob and card fixes** from the TMG23 card review (F2 to F6) and the P7 review (`src/lock-v1`, `src/global-remote-v1`, `src/menu-grid-v2`, `src/notif-v1`). Before the settings are loaded, `detent_of` keeps the detent of the first load in which both bank files read without an error in `LockCtl.knob_d`, found as the lock finds itself (`lock_knob_detent_slot`, through `ui()`), and every write through `tml_io` drops it, so a held knob read no longer runs `tml_load` on every read (3.0 to 4.9 ms on TMG23). A held read's step made from the kept remainder alone, on a poll whose samples did not feed `card_acc` (none, or a sum within the noise floor), is recorded as `card_step` 2, and `page_key` refuses to start pages on such a step, so it can continue the turned card's pages but never page a card that replaced it (F4, and P7 finding 1). When an unlocked held poll's step takes the PIN lock, the step record is cleared with the zeroed step (F3). A malformed later topic read ends the reads and the samples already read are held; a malformed first read still gives the poll to stock (F5). When G turns false later in a boot (the guard walk's 512-timer cap), `notif_card_geometry` runs the restore on a card object that took the geometry (`took_geometry`: a card font exists and the icon holds opa 0x77), so the four styles the layout never rewrites go back to stock's (F2). The remote's `inject` asks `lock_on_ui_thread()` (the held read's recorded task id) before the card predicate, so off the LVGL thread the card counts as not up and G is not read (F6).

### TMG23, an earlier release

TMG23 was released with C36 on 2026-12-08 (tags `fw/tmg23` and `app/c36`). The owner flashed TMG23 from C36 on 2026-12-07 and checked it. TMG23 is TMG22 plus the dashboard board, the notification card at 16 px and a boot guard that turns both off after repeated failed starts. The release record, with every hash, the known limits and what was checked, is in [RELEASE.md](../ios-addon/RELEASE.md#earlier-release-c36--tmg23), and the owner's checklist is the [TMG23 device check](#tmg23-device-check). The release before it, C35 + TMG22, is the way back from it. C36 cannot flash TMG22, so going back starts with installing C35.

| | |
| --- | --- |
| Phone build | C36 (release `c36` in `ios-addon/releases.json`) |
| ZIP SHA-256 | `d9f53170a2122780e94c66e5674bc28eb043a4c207c44f2c977ce89207040c12` (9,863,802 bytes) |
| `nuttx_ap.bin` | 8,782,344 bytes, 261,056 more than TMG22; 817,656 below the 9,600,000-byte limit |
| Pinned copy | `$TURBO_INPUTS/tmg23/` |

The ZIP keeps its pinned file name, `StrixOS-1.0.6.11-TurboIO-TMG23-CANDIDATE-NOT-APPROVED.zip`. Against TMG22 only `nuttx_ap.bin` and `OtaFileInfo.json` differ; `nuttx_bth.bin` is unchanged. `phone_pins.py` refuses the five earlier TMG23 builds as superseded; none was installed.

### What TMG23 adds

**The dashboard board** (`src/board-emu-v2`). A strip of six pages drawn over stock's BoardView, which keeps running underneath: Left 2 (four quick tiles), Left 1 (eight tools), Main (the automatic page: a pixel clock, the date, the glasses battery, the next event, the top to-do, the next turn, a timer, an event countdown, and the link-lost and recording chips), Right 1 (the to-do and schedule lists), Right 2 (eight row tiles) and Right 3 (twelve app tiles, My apps, Dimmer and Brighter). The knob steps one page per detent with no wrap, and one step past either end turns the brightness down or up. A click on a side page selects and opens a tile; a 1 s hold closes a Turbo page opened from the board. Its data is read from stock's dashboard snapshot when stock applies an update. A device tree has the built-in record only: the stored record, its message family and the test strips are compiled out (`TIO_BOARD_STORE` 0), and its trace lines are off (`TB_TRACE` 0).

**The boot guard** (`tb_guard.c`). It decides about 30 s after each start. A start that ends in a restart within 15 minutes counts as a strike; after three, the board, the board's knob hold and the card's paging are off and the glasses behave like TMG22. After three starts with the board off, each up 15 minutes with at least 3 minutes of phone link, the board gets one try back (probation), at most twice per build. Its limits, the early boot window first, are in [RELEASE.md](../ios-addon/RELEASE.md#earlier-release-c36--tmg23).

**The notification card at 16 px**, below.

### The notification card at 16 px (TMG23)

The card draws and measures its four text labels with a card-only 16 px font, turbo-px16, derived from GNU Unifont 18.0.02, through the card layout's site ('Call site notif_layout_font', which sets the labels' font and the layout's measuring font from one read of the guard; the label style site 'Call site notif_label_font' makes stock's call alone; `src/notif-v1`). Everything TMG23 adds to the card (this font, the geometry, pitch 18 and the lift below) applies only on a boot whose board guard is on (`tb_guard_on()`): before the guard's decision, and on a tripped or off boot, the card is TMG22's, and the look changes in the one layout pass that sets the font. The font is made at the first card after the guard's decision, never at boot, in no font chain and with no stock font falling back into it; the 20 px and 24 px default-chain tables stay TMG22's. Its pointer lives in the lock's heap state, and it is kept for the rest of the boot.

Its table is generated by `tools/font16_tables.py` from the pinned GNU Unifont 18.0.02 BDF and release tarball under `$TURBO_INPUTS/fonts/unifont-18.0.02/`, for the code points of two explicit lists: `tools/font16_codepoints.txt` (the 3,872 code points of TMG22's tables) and `tools/font16_additions.txt` (422 more in three named blocks, plus four script blocks: the 380 GB2312 level 1 hanzi that TMG22's tables lack, so the table holds all 3,755; 18 symbols, – • € ™ ①-⑩ ♥ ⚠ ✓ ￥; and 24 chat interjections outside level 1, such as 嗯 呃 噢 嘞 哒 喵, each named by code point as an exception the owner approved), and 686 more in four script blocks (fonts(2)): Latin Extended-A (128), Greek (135), Cyrillic (249) and the IPA letters with the spacing modifier letters (174), each every assigned code point of its Unicode block that is not a mark, all drawn 8 px wide. That is 4,980 code points in 20 cmaps. Nothing is selected by a range alone (each script block is an explicit list that the tool checks against its rule), so none of Unifont's placeholder boxes can get in, and the tool refuses combining and format marks and a table past stock's fmt_txt limits (511 cmaps, a glyph_id_start of 65,535). `--check` compares byte for byte; `tests/font16_tables_test.py` decodes every glyph back to the BDF, checks the license file and the notice, and checks the default-chain tables against `fw/tmg22`. The table is a Modified Version of the font (a subset converted to 1 bpp tables) and is licensed under the SIL Open Font License, Version 1.1 only; the license of the rest of this repository does not apply to it. The license text, with the copyright notice in front of it, is `src/font-v1/LICENSES/unifont-OFL.txt`, and the AP image carries the same text (`tft_uni16_notice`; `tests/notif_card_image_test.py` finds it in the linked image).

What the 16 px table does not hold, and so draws from the stock 20 px chain as before (Roboto and the stock CJK font at 20 px, emoji as stock's box): kana, Hangul, traditional-only hanzi, the GB2312 level 2 and rarer hanzi other than the 24 named interjections (for example 嘤 嗝 囧 怼), emoji, and the symbols outside both lists (for example ✔ ⑪ ♪). 32 symbols that TMG22 draws full width are 8 px wide here (for example “ ” … ※ ℃ → ■ ○ © ½), and six of the added symbols, – • € ™ ♥ ✓, are 8 px wide too (Unifont's own cells); the layout measures with the same widths.

The card also has a new geometry, through two calls in its align step ('Call site notif_geometry', 'Call site notif_lift'; `src/notif-v1/notif_geom.c`): square corners, the 1 px border kept, padding 4, a 532 px card, the title and body without the 32 px indent (they start under the icon; the app name stays beside it), and the card 6 px higher. At 16 px the title and body are 522 px wide instead of 472, a full card is 168 px tall instead of 178, and the "press the crown" pill now sits below the card instead of over its last body line. Stock's body box, label heights and positions down the card are unchanged, but the body draws at an 18 px pitch (text line space 0 instead of 6), so a full card's body shows 5 lines instead of 4 in the same 90 px box, with 2 blank rows between 16 px hanzi rows. The same calls step the intensity: the app name draws at lens-mid (#007700) and the 24 px bell (the card's icon) at opacity 0x77, so the title and body, at lens-full as before, stand out; the subtitle also stays lens-full. Smartflight, suggestion items, centred cards and the empty card keep the stock geometry and stock's colours (lens-full, full opacity), also when they follow a card that took the new ones. `tests/notif_geom_test.c` runs the geometry against a model of the stock layout; `tests/notif_geom_image_test.py` pins the stock code it was read on.

### Do Not Disturb in our art style (TMG25)

Stock focus mode's full-screen overlay ("Do Not Disturb" on the glasses: the on, wake-hint, exit-on-the-phone, hold-to-exit and off pages) keeps stock's pages, timers and words in every language, and gets our art, font and bands (`src/dnd-v1`, owner decisions of 2026-12-14) only in a language whose every overlay label the pixel tables hold: en-US, zh-CN, es-ES, fr-FR and it-IT (owner ruling of 2026-12-14; `tests/dnd_coverage_test.py` checks the list against stock's text). In any other language the overlay is stock's untouched. Three BL call sites: 'Call site dnd_lottie' hands stock our 60x60 lottie in place of its pack entry while the language is a covered one (the menu's moon, a lens-track ring that fills in lens-full while the knob is held, the moon at lens-mid on the off page; 30 fps and 90 frames, so the hold still takes 3 s; `assets/dnd`, made by `tools/dnd_lottie.py`); 'Call site dnd_refresh_ensure' and 'Call site dnd_refresh_lang' follow stock's text refresh and, on an overlay whose lottie is ours, put each label in the 24 px default-chain font while the language is a covered one (a label with any character the tables lack would keep stock's font, font-v1 `tft_text_covered`, which no covered language has), centre every label on band B and put the moon in band M. The look is decided once per overlay, at its first successful lottie load, from the board guard (`tb_guard_on()`) and the language: before the guard's decision, on a tripped or off boot and in an uncovered language the overlay is stock's until stock deletes it. A language switch while an overlay of ours is up keeps our art and places until it closes; its labels take stock's font while the new language is uncovered. The design board is [LensDnd](../docs/design-system/screens/LensDnd.dc.html).

### TMG22, an earlier release

TMG22 is released with C34 (tags `fw/tmg22` and `app/c34`), and C35 (tag `app/c35`) carries it unchanged. It is TMG20 with 12 px pixel text on the glasses (font test 1) and the two fixes made after TMG21 restarted the owner's glasses. The owner installed C34, flashed TMG22 from it on 2026-12-04 and reported that C34 works and that the teleprompter works after the flash; nothing more was reported ([RELEASE.md](../ios-addon/RELEASE.md#device-check-c34--tmg22)). The release record, with every hash and what was checked, is there too. The previous release, C31 + TMG20 (`fw/tmg20`), is the way back. TMG22 and TMG23 change no charge code, so TMG20's two known limits are still in them; TMG24 fixes the first and narrows the second.

| | |
| --- | --- |
| Phone build | C35 (release `c35` in `ios-addon/releases.json` at the tag `app/c35`); first released with C34 (tag `app/c34`) |
| ZIP SHA-256 | `f83c642b12bbd2a24e5fb26c24a253e65b72cd47e2c0d6a8a08225a5b8f6fe4d` (9,707,584 bytes) |
| `nuttx_ap.bin` | 8,521,288 bytes, 358,784 more than TMG20; 1,078,712 below the 9,600,000-byte limit |
| Pinned copy | `$TURBO_INPUTS/tmg22/` |

The ZIP keeps its pinned file name, `StrixOS-1.0.6.11-TurboIO-TMG22-CANDIDATE-NOT-APPROVED.zip`, `CANDIDATE-NOT-APPROVED` included. The stock base is Strix OS 1.0.6.11 (`stockBase` in [`build-inputs.json`](build-inputs.json)). Two payloads differ from stock: the launcher image `nuttx_ap.bin` and the Bluetooth core's image `nuttx_bth.bin`; against TMG20 only `nuttx_ap.bin` changed. The lock design is in [docs/lock-design.md](../docs/lock-design.md), the battery readout, the charge hold and the charge limit in [docs/battery-design.md](../docs/battery-design.md). A font firmware also needs the [emulator replay](#emulator-replay-required-for-font-firmware). TMG20 is rebuilt from its tag ([Reproduce an earlier release](#reproduce-an-earlier-release)).

TMG22 is TMG20 (the PIN lock, its PIN screen, the Do Not Disturb fix, the read-only battery readout, the charge-control registers, the measurement-only charge hold and the charge limit) plus the pixel text. TMG21 and the first TMG22 ZIP were superseded and are not tagged. TMG13 (the lock alone) and TMG14 (the lock with head motion) were device candidates on the way to TMG15, and TMG16 was built but never flashed. None of the three is tagged.

### What TMG22 adds

TMG21 put 12 px pixel tables (Fusion Pixel Font, OFL 1.1) ahead of Roboto on the 20 px default-chain font, and the same tables doubled on the 24 px one. TMG22 is TMG21 with two fixes.

**Never flash TMG21** (`bdcdd08a…`; `phone_pins.py` refuses it). On the owner's glasses it restarted every 24 s while the phone was connected and had teleprompter documents. When the phone answers the glasses' teleprompter list request with a list that has entries, stock warms a glyph cache for the list's titles: it asks the 20 px and 24 px fonts for each glyph's bitmap with no draw buffer. FreeType's callback ignores the missing buffer. TMG21's tables used the stock fmt_txt callback, which writes the glyph into the buffer, so it read the word at address 16 and the MPU stopped it with a MemManage fault, then a panic and a restart. The emulator shows the fault on TMG21 with the same list and none on TMG20. TMG22 gives the tables their own bitmap callback, which returns no bitmap when it gets no buffer and otherwise calls the stock one.

**Never flash the first TMG22 ZIP** (`60df61ff…`; `phone_pins.py` refuses it). It was built and superseded before any install. In the emulator its teleprompter document body drew accented letters, the degree sign and CJK at 12 px from the tables, inside full-size text. The body's main font is stock's Chinese punctuation wrapper: it draws six marks (· ‘ ’ “ ” …) and sends everything else to the default font it saw when it was made, and stock makes it on first use, after the tables are in. TMG22 asks for the 20 px and 24 px wrappers at boot, before it installs the tables, so they keep stock Roboto as on TMG20. It also gives a bold clone that took the tables as its fallback (a dashboard board label's bold font) the stock fallback back ('Call site font_board_bold'). So the tables serve only a direct request for the 20 px or 24 px default font: labels, list cards, menus, the dashboard, toasts and English error pages. The Chinese error-page text shares the wrapper, so it is stock again, as on TMG20. Reading text that asks for the default font directly (captions and translation, assistant text, notification bodies) still uses the tables.

The module is `src/font-v1`. Its tables are generated by `tools/font_tables.py` from the Fusion Pixel release ZIP under `$TURBO_INPUTS/fonts/` (`--check` compares, `tests/font_tables_test.py` decodes every glyph back to the font file). It has two hooks: the glyph preloader start's one call of its state reset ('Call site font_preload'), which runs once per boot at the end of the font manager's init, and the dashboard board label's font request ('Call site font_board_bold').

**24 px text uses the 12 px tables (TMG27).** The image no longer holds the doubled 24 px tables, about 260 KB. The 24 px pair has two callbacks of its own: one doubles the measures of the 12 px glyph, so LVGL makes the same draw buffer as before, and one draws each pixel of the 12 px glyph as a 2 x 2 block into that buffer. With no draw buffer it draws nothing, like the 20 px pair. `tests/font_double_test.py` compares every glyph with the tables the image held before; `tools/font_tables.py --stored24 FILE` still writes those. The 20 px text, the card's 16 px font and the board's fonts are drawn as before.

**Text size (TMG27).** In C41 + TMG27; the setting shows on the phone, its effect on the glasses is not confirmed. The phone chooses Small or Medium for RayNeo's pages; the default is Medium (`TML_TEXT_DEFAULT` in `src/menu-grid-v2/menu_config.h`, one line). The size decides which font stands at each size's node (`src/font-v1/font_test.c`):

| A page asks for | Small | Medium |
|---|---|---|
| 16 px | 12 px font | RayNeo's font |
| 18 px | 12 px font | 16 px font |
| 20 px | 12 px font | 16 px font |
| 24 px | 16 px font | 12 px font doubled |

- **The start.** Medium goes in at the one place where the pixel fonts already went in, once per boot on the LVGL thread after the first frame. Nothing runs earlier. A stored Small goes in from the 1 s timer of `src/global-remote-v1/remote_native.c` after the boot guard has decided, about 30 s after a start. When repeated failed starts have turned the guard off, the size stays Medium.
- **A change.** One pointer per size is swapped; a page takes the new size when it is next opened. The fonts are made once per boot and never freed, so an open page keeps a valid font.
- **Our own pages** (the dashboard, navigation, music, Focus, the tuner, the lock, My apps, our Do Not Disturb look) ask `tft_page_font` and look the same at both sizes. The teleprompter's document and the notification card keep their own fonts.
- **Simplified Chinese error pages**, and Do Not Disturb where it keeps RayNeo's look, follow the size through one call in stock's language font getter ('Call site font_zh'). In Traditional Chinese these pages keep RayNeo's font at both sizes, because our tables lack some of the characters.
- **Storage.** The size is in byte 7 of the menu layout record, next to the fast-turn level of the knob, so it survives a restart. Firmware without the text size ignores a record that carries one and takes the other bank, or the defaults. The status says bit 20 (`TD_CAP_TEXT_SIZE`); the phone that knows it goes on first.

**More scripts at 12 px (TMG27).** In C41 + TMG27, not confirmed on the glasses. A third 12 px table stands behind the Latin and the CJK one wherever those two are used, and is doubled at 24 px like them. It holds the 491 letters that Fusion Pixel has of Latin Extended-A and -B, Greek and Cyrillic. Polish, Czech, Turkish, Greek or Russian text then matches the text around it; it is smaller than RayNeo's smooth letters, which drew it before. Two gaps stay: Fusion Pixel has no IPA letters, and where the table above says "16 px font", turbo-px16 draws these scripts without Latin Extended-B (Romanian ș and ț are in that block).

### What TMG20 adds

TMG20 adds an automatic charge limit, off until the owner chooses a level on the phone. Each side stops charging at the chosen level (60 to 95 %) by the same skipped keep-alive as the hold, on the clip or in the case, and charges again once it shows less than the level minus 5. It writes nothing to the chips and keeps the setting in RAM only. One more patch site: the BL at the charger link's Batt Report. If the phone asks for it, the glasses answer 100 % while both sides are held, so a charging case on its own battery with the lid closed stops powering them; the clip never asked in the device check. TMG20 sets capability bit 14, which phones older than C30 reject: install C31 before flashing TMG20. The readout gains a seventh page with the chip's charge-step configuration. The design is in [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31).

### What TMG19 adds

- **More registers.** Six readout pages per gauge instead of four, 45 registers in all, among them average current, Config2 (ParEn, BlockDis, ChgWDTEn) and the charge switch and BlockChg.
- **A charge hold.** While a hold runs (10 s, 60 s or 10 min, or until Resume), the glasses skip stock's own 500 ms charge keep-alive to the gauges, so the gauges block charging. It adds no write. Every way a hold ends and every cap is in [docs/battery-design.md §7](../docs/battery-design.md#7-charge-hold-tmg19-measurement-only).
- **One new patch site.** A B.W entry trampoline on stock's keep-alive (0x1061_ccf0); `tests/battery_hook_image_test.py` decodes it from the built image.

### What TMG18 adds

- **A battery readout for the phone.** The phone asks for one page of one MAX17335 gauge (`TBQ:`); the glasses read up to eight of its registers with stock's own read routine and reply with the raw words, a valid mask and a result (`TBA:`). Two gauges, four pages each: 28 registers. Nothing is read until the phone's Battery page asks.
- **Read only.** The module binds four stock gauge symbols (the raw register read, the ship-mode check and the two chip records) and no write routine, write-protect switch or setter. `tests/battery_readonly_test.py` checks this; the gate runs its link and register checks in every mode.
- **A failing gauge is cheap.** A page ends at the first read that fails; the words read before it are kept. A gauge in ship mode is not read at all.
- **Under the lock.** The battery request is handled right after the lock's own requests, so it is answered while the PIN lock is up.
- Status capability bit 12 says the glasses answer battery requests.

The build identity is 32 bytes in the AP. It hashes `build.py`, `link.ld`, `trampolines.S`, `ImageWireFormat.h`, every `.c`, `.h`, `.inc` and `.S` file under `src/` and `include/` (test files excepted) and every unit listed under `sources` and `extras` (so `src/font-v1/font_test.c`, which is compiled into the module, is in it). The Bluetooth module (`bth-v1/`) is not in it: its own output pins cover it. A plain build and a `--repin` build of the release tree give the same ZIP. There is no identity carry-over: `build.py` is always hashed as it is, and `build.py` refuses a `build-inputs.json` that still has `identityCarryOver`.

### What the lock does

Everything in TMG12 is still there. TMG15 added the lock:

- **When it locks.** After the glasses have stayed folded for the fold delay, or have sat unfolded and unused for the idle time. Both default to 5 minutes and are set on the phone, from 1 to 240 minutes. With the lock on, every boot starts locked.
- **While locked.** The display stays dark until the knob is pressed. A press shows the PIN screen, with the time and battery at the top. Notifications are not shown, then or later. The phone link keeps running.
- **PIN entry.** Four digits, one at a time: turn the knob to change the digit, press to move on, and the fourth press submits. A long press steps back, then leaves. Entered digits show as dots.
- **Wrong PINs.** Three free tries, then a wait of 30 s, 1 min, 5 min, and 15 min for every later try. The count survives a restart. Nothing is ever wiped. After the next unlock the glasses show "N wrong tries since last unlock", and so does the phone.
- **Nothing can be started on the glasses.** While locked, the keys, the double press and the wake word are refused, so the voice assistant can't be started there. The microphone itself isn't off: Life Log goes on recording, and the paired phone can start a recording in the Recorder app. The rebond hold and the factory-reset confirm pass through to stock.
- **From the phone.** The phone that is paired and runs the addon can unlock, lock now, set or change the PIN, change the two times, and turn the lock off. There is no shared secret. After a phone unlock the glasses show "Unlocked" for 4 s once the panel is lit.
- **Head motion.** With "Stay unlocked while worn" on, head motion counts as use, so worn glasses do not idle-lock. The signal comes from a hook in the Bluetooth core's head-up detector. The hook is off after every boot; the phone switches it on after it connects.
- **Factory reset.** No reset removes the lock. In stock 1.0.6.11 and 1.0.7.22 the five-press reset ends with "not implemented" and never reaches our code that clears the lock record, and the phone's resets leave the record alone. After a reset the old PIN still counts. To remove the lock, turn it off from the phone. This is read in the code, not tried on the glasses.

### What TMG16 and TMG17 change

- **The PIN screen (TMG16).** It follows the design system ([LensLock](../docs/design-system/screens/LensLock.dc.html)). Four places across the bottom band. The digit being entered is drawn as a 34×50 px numeral over a short bar; entered digits show as dots and empty places as short bars. The time and battery are at the top; the hint replaces them for 3 s after the screen opens and after every turn or press. The other lock screens (wrong PIN, waiting, use the phone, the wrong-tries notice, "Unlocked") show one line in the middle band and one in the bottom band. Every buffer the screen hands to the stock drawing code is 64-byte aligned; TMG15's bar under the focused digit was not, and was drawn from the wrong address.
- **Do Not Disturb (TMG17).** On TMG15 and TMG16, with Do Not Disturb on, every PIN screen went dark about 3 s after it lit: Do Not Disturb's overlay moved to the top, and the lock closed any screen it found covered. Now, while a time-limited lock screen is lit (PIN entry, wrong PIN, waiting, use the phone, "Unlocked"), the lock holds the stock wake lock `turbo_lock_v1`, so stock's screen-off requests are refused. It lets go on every way out. When the one thing on top of the lock screen is Do Not Disturb's own overlay, the lock moves its screen back on top; anything else on top still closes it to dark.
- **The wrong-tries notice (TMG17).** It goes dark 30 s after it was shown or last touched, and stays dark. The next press or turn shows it again, and a press then dismisses it. Before, it had no timeout, and the lock relit the panel each time stock turned it off.

Without Do Not Disturb the timings are as in TMG15, except that a long PIN entry no longer blinks off when stock's 15 s screen timeout comes. The PIN rules, the phone protocol, the lock record and the Bluetooth image are unchanged.

### Lock record and patch sites

The lock record is two files, `/mnt/nand_data/turbo_lock_v1_0.cfg` and `turbo_lock_v1_1.cfg`. A firmware update keeps them. A damaged record starts locked.

The Bluetooth image gets a 452-byte module and three patch sites: the message switch (0x0c0aa958), the motion hook in the head-up detector (0x0c0bfe30), and the end of the boot-time memory clear (0x0c02a1fc), which makes the hook start switched off.

Every stock offset the tree uses is named in [`src/stock_layout.h`](src/stock_layout.h) and proven by `tests/stock_layout_test.py`: each value has at least one witness in the stock image, and two take their second witness from an emulator read of unmodified stock (run-time records).

An edit's `role` in `build-inputs.json` is a key as well as a label: the baseline rebase tables, `baseline/tmg3-build-inputs.json`, `tools/rebase_derive.py` and several tests look edits up by it. So a role keeps its words even when they turn out wrong. One does: the raw edit at 0x106a44b0, role "Carousel item count 7 to 13", changes `movs r1,#8` (`0821`) to `movs r1,#14` (`0e21`), so the carousel's item count goes from 8 to 14.

### What was checked

What was checked for TMG22 is in [RELEASE.md](../ios-addon/RELEASE.md#what-was-checked-c34--tmg22), for TMG20 in its previous-release section there, and for TMG19 in the C28 section of `ios-addon/RELEASE.md` at the tag `app/c31`. For the lock itself, the emulator ran it from boot on TMG15: fold and idle locking, PIN entry, wrong-PIN waits, phone commands over the emulated link, and every branch of the Bluetooth hook.

Not checked on the glasses: that the lock stays through a factory reset, a damaged lock record, and a restart with no phone in reach.

### Known limits

The lock is for honest people. It stops someone nearby from picking the glasses up and using them as you. It does not resist deliberate effort.

- Any phone that pairs with the glasses and runs the addon can unlock them.
- A feature started from the paired phone still starts on locked glasses. The glasses microphone does not open and nothing shows through the lock screen.
- With "Stay unlocked while worn" on, unfolded glasses that keep moving (in a bag, in a moving car) do not idle-lock.
- The clock is trusted only after the phone has set it since the last power-off. Until then every unfold and every screen-on locks again, and after three wrong tries the glasses ask for the phone instead of starting a wait.
- With "Stay unlocked while worn" on, the owner reported once (2026-11-25, TMG17 with C26) that the glasses locked while worn. No firmware cause was found. The phone switches head motion on once per connection and does not retry, so worn detection can stay off after the glasses restart until the phone reconnects.
- A phone that has never seen the glasses unlocked asks them once whether they have the lock. That path is covered by a host test only.

These TMG12 limits still apply:

- If the menu's arming check fails (trace event 141), the menu stays unarmed. The carousel does not animate, but the build still advertises and is confirmed, so the fix is a reflash. Event 142 means the menu's canary word was overwritten; the menu then reads as unarmed.
- With event 141 result 4, stock logs a warning at each step and show while the selection is past index 7, and a press there launches nothing.
- The Light line keeps showing the last bucket after the sensor stops.
- The phone status shows the LVGL heap total as not available.
- The first "UI heap" interval after the Sensors page opens can be shorter than a second.
- The Turbo Display page has no top-app check. Behind an app that opens without hiding the menu, the page stays until its deadline (60, 120 or 300 s).

### TMG26 device check

On 2026-12-16 the owner reported: TMG26 flashed from C39, with installer copy A in use; the status read from the glasses shows TMG26, build identity `c6f61124…`, and no Bluetooth line; the next song by the knob works, and the Lyrics lead works. The owner's first full flash copy was checked on the computer: COMPLETE (`check_backup.py`) and RIGHT (`check_resource.py`, area A in use). The owner skipped the wire-log check.

**Known issues seen on the glasses:**
- Once, at the install restart (12:38:59 PST), the phone app crashed inside RayNeo's own networking code (RayneoNet, `RNTransferSender.disconnect`), with no addon frame on any thread. The flash completed and the install succeeded.
- The phone's Recovery backup line reads "Cannot tell", because the backup probe stops after 500 ms on real flash. The backup itself is complete; the fix goes into TMG27.
- "Stay unlocked while worn" still locked while the owner wore the glasses. The TMG27 worn lock (folded + head motion) replaces it.

For the owner, with C39. Items 1 to 6 with the C39 wire log recording (Cuckoo › Settings › Developer › Wire log), item 7 with it off. If a step restarts or freezes the glasses, stop and see [Going back](../ios-addon/OTA.md#going-back).

1. **C39 first, with TMG25 still on the glasses.** With the glasses unfolded and unlocked, Glasses runtime and Flash copy open without an error, and Music works. Flash copy says "Needs newer firmware" and, after **Refresh status** on Glasses runtime, Recovery backup says "Cannot tell". With TMG25 a forward turn of the knob shows Next but the song stays: that is known, and TMG26 fixes it. Close the Music page on the glasses before you authorize the flash.
2. **Flash TMG26 from C39.** After the flash, follow [rule 2](../ios-addon/OTA.md#rule-2-after-every-flash) of the flash guide. To restart the glasses, only [rule 1](../ios-addon/OTA.md#rule-1-restarting-the-glasses-with-the-knob).
3. **The right build.** Unfold and unlock the glasses first: locked or folded ones do not answer. Tap **Refresh status**; it must say "Status received". Glasses runtime then shows "TMG6 or newer", the build identity that starts with `c6f61124`, and no Bluetooth line. If it says "Running on the spare Bluetooth file", stop and tell the developer. A code that starts with `137840ef` is TMG25: stop, do not flash again, and tell the developer.
4. **The backup, first look.** Leave the glasses connected for more than 5 minutes, unlock them again if they have locked, then refresh. Recovery backup says "Backup looks complete". If not, write down the verdict and the reason, and go on as in step 8 of [After the flash](../ios-addon/OTA.md#after-the-flash): flash nothing.
5. **What TMG25 did still works:** the board, music with the keys and the phone's buttons, a notification card, the lock, the charge limit and Do Not Disturb.
   - **Next song, new in TMG26.** With the Music page open and lit, one step of the knob forward plays the next song, one step back plays the previous one, and a press pauses or plays. It passes only if the song itself changes: the word Next on the glasses is not enough. Turn one step and wait a second. If the song stays, read the status line at Cuckoo › Music on the phone within a few seconds and write it down.
   - **Only to write down, neither pass nor fail:** with the display dark, turn the knob one step forward. Does the song change?
   - **Lyrics lead, new in C39** (by the code it works with TMG25 too). Play a song with synced lyrics, with the Music page lit on the glasses. On the phone, at Cuckoo › Music, below Synced lyrics, set **Lyrics lead** to 3 s: the lines come clearly earlier. Then compare Off, 0.25 s and 0.5 s, and keep what fits. If the row is grey and says "Lyrics off", switch **Synced lyrics** on. If the glasses say "No synced lyrics", take another song.
6. **A day of use:** no restart, no pairing prompt, no lost notification.
7. **The copy.** First read the installer mark (C39's guide, "Read the installer mark", in the git history of [OTA.md](../ios-addon/OTA.md)), at least 6 minutes after the glasses started, and take a screenshot. Only with A go on; with any other answer stop, make no copy, and tell the developer. Then switch **Record channel traffic** off, and **Start recording at launch** too. With the PIN lock on, set **When idle** to 240 min first, and set it back afterwards. Make no voice recording until the copy has ended, and no Lifelog recording or call either. Open **Flash copy**, tap **Copy flash**, then **Copy flash** again in the sheet, and keep the app in front. After the first 2 MB it stops by itself: write down the time it shows. Tap **Continue copying**, and again in the sheet. Wait until "Copy" says "Complete", and write down how long it really took.
8. **The check.** Tap **Share files** and send the files to your own computer, into a new, empty folder. The computer tool, given TMG26's ZIP, says COMPLETE. On READ ERROR: stop, keep the copied files, send the tool's output and wait. Do not copy again and take the better result.
9. **After the copy,** notifications and music still reach the glasses. If not, turn Bluetooth off in the iPhone's Settings, wait 10 seconds and turn it on again, and say so. Never tap Unpair, Unbind, Remove or Forget This Device: that would lose the pairing.
10. **The personal data, only if a complete copy is wanted:** **Add personal data**, then **Continue**, then **Copy personal data**.

Do not flash another 1.0.6.11 build after item 8: each flash replaces the backup. If the copy stops with a battery temperature that could not be read, restart the glasses once, wait 5 minutes and try again. If it comes back, stop and send a screenshot of the page, taken before you close the app or tap anything there.

### TMG25 device check

On 2026-12-15 the owner reported "the installed tmg25 works", and later "device result past [passed]". That is an overall result; no item-by-item results were reported.

With C38 installed and TMG25 flashed from it, and the C38 wire-log build recording throughout (Cuckoo › Settings › Developer › Wire log). Wait about 30 s after each start, until the boot guard has decided. If a step restarts or freezes the glasses, stop and see [Going back](../ios-addon/OTA.md#going-back).

1. **Keys on the glasses.** With a song playing and the Music page lit, press the knob, then turn it one step each way. The song pauses or plays, then skips and goes back. The symbol and the word show for about a second, and the lyrics stay. Then press and turn one step about a second later: the row ends on Next, with no second Paused. Repeat with the phone locked, right after unfolding, and in a second music app.
2. **Buttons on the phone.** Cuckoo › Music shows previous, play or pause, and next for the song. Each one works. The status line says Playing, Paused, Next or Previous once the iPhone has accepted the command, and the glasses show the symbol then.
3. **An app with few commands,** such as a podcast app. The phone's button for a command it does not offer is off. A key for it shows its symbol on the glasses, the podcast does not react, and the phone's status line says the app doesn't take the command.
4. **Made elsewhere.** Pause from the iPhone's lock screen: the feedback shows only if the Music page is lit, and a dark display stays dark.
5. **No switch and no Spotify sign-in.** The phone's Music page has no switch for music from any app, also in the wire-log build, and no Spotify section. A song in the Spotify app works like any other.
6. **Album covers.** A song from another app has the right cover or none, never a wrong one. Switch Album covers off and on.
7. **Do Not Disturb.** Switch it on, wake the glasses, hold the knob for a second and let go, then hold until it ends. The moon, the ring and the text draw whole and centred. Repeat in the other language you use, and once with the PIN lock on.
8. **Do Not Disturb in an uncovered language,** such as German, set before you turn it on: RayNeo's own look. Then switch to German while it is on: our art with RayNeo's font until it ends. The next time it is RayNeo's own look.
9. **A day of use** with music, commands and notifications: no restart, no pairing prompt, no lost notification.

### TMG24 device check

> On 2026-12-14 the owner reported "everything pass" for TMG24 with C37. That is an overall result; no item-by-item results were reported.

For the owner, with C37 installed and TMG24 flashed from it, and the C37 wire-log build recording throughout (Cuckoo › Settings › Developer › Wire log). The board, the card, the music page's 16 px rows and music from any app start about 30 s after each start, when the boot guard decides.

**Questions** (answer on the glasses)

1. **The music page at 16 px.** Play a song with lyrics. The next lyric and the track line are now 16 px pixel text, and the track line is dimmer (lens-mid). Are both readable?
2. **Long current lyrics.** A long current line goes from 24 px on two lines to 24 px on four lines, then 16 px on five lines. The 24 px steps end a few pixels above the bottom line (about 8 px for two rows, 16 px for four); the 16 px step ends on it. Tighten the 24 px steps, or leave them as they have been since TMG8?
3. **The tomorrow marker.** Add a schedule entry for tomorrow and look at the board's Main and Right 1 pages. Its title starts with "tmrw " (or "明日 " with the glasses in Chinese). Does that read naturally?

**Device checks**

4. **The new name.** The lens tiles read Cuckoo Display and Cuckoo Nav (咕咕 显示, 咕咕 导航), the camera hint points at Cuckoo › Camera, RayNeo's update page offered "Cuckoo OS TMG24 PRIVATE EXPERIMENT", and the phone's tab reads Cuckoo.
5. **Music from any app, on by default.** Signed in to Spotify or not, do not touch the switch: music from any app is on by default, and the C37 wire-log build shows "Music from any app (experimental)" already on. For about 30 s after a start the page says it is waiting for the glasses' boot guard; if that line stays, send the wire log (item 6). Play something in Apple Music or a podcast app. The glasses' music page shows the title and the artist, with lyrics when lrclib has them and no cover. Pause, play and skip with the iPhone's own controls: the page follows. The glasses cannot control another app's song. With nothing playing, the glasses show the idle card ("Music", "Play something on your iPhone"), signed in to Spotify or not.
6. **If it shows nothing.** Open the Music page on the phone and send the wire log. It can hold device identifiers and message contents: share it only privately with the developer, never in a public issue. Wire-log builds list the music feed's counters under the switch and the glasses' own counters below them, with a line on where the feature stopped.
7. **It stays.** Keep a song playing for more than 5 minutes with the glasses connected: the song stays on the glasses. Lock the phone, let the glasses lose the link (walk away or fold them), then come back: the song comes back without unlocking the phone.
8. **After a Service Changed.** Keep the glasses connected and music playing for a long session; on the fourth candidate music from any app stopped about 70 minutes after boot, when the iPhone sent a Service Changed. Now the phone may show "Music from any app is reconnecting" for a moment, and the song comes back on its own on the same link, with no reconnect. Send the wire log afterwards: the counters' 13th page shows the resumes started and the ones that reached READY.
9. **Music from any app, off.** In the C37 wire-log build, turn the switch off: the glasses stop showing the other app's song, and it stays off after a restart. Turn it on again afterwards (it may say "On applies after the glasses restart."). Notifications still arrive on the card as before, with the switch on and off.
10. **Spotify and another app.** Signed in to Spotify, play a Spotify song: the music page shows its track, cover and lyrics as on TMG23. Pause it and play a song in another app: the page changes to that song, without a cover. Turn "Show on glasses" off and on, and sign out and in: the music page comes back each time without waiting for the next track. Each play, pause, next and previous from the lens takes effect.
11. **The battery pages.** Open Cuckoo › Glasses › Battery details: each side shows its own level. The Home card shows both sides or none. With a charge limit set, drop the link and reconnect: the limit reads Saved again within a few seconds.
12. **TMG23's board and card**, briefly: the board's pages and the knob, a long notification card paging with the knob, and no restart over a day of use.
13. **Knob right after boot.** With a card up, before opening the launcher menu, turn the knob. TMG23 cost 3 to 5 ms per knob read there; TMG24 should feel the same as later in the boot.
14. **The charge limit**, if you use it: with a level set, a side on the clip stops at the level and stays there, as on TMG23. Note any side that switches between charging and held every few seconds.

**Known limits to accept**

15. Music from any app has no cover and no play, pause or skip from the phone, and it is off while the board guard is off.
16. A plain C37 build (without the wire log) has no off switch for music from any app. The glasses keep the last stored value, so an Off set from the wire-log build stays off; otherwise only a boot-guard trip (which also turns the board off) or flashing TMG23 or stock turns it off.
17. The charge limit's second known limit is narrowed, not fixed: a dead chip whose own keep-alive stalls for more than about 1 s can still restart the healthy chip's run ([docs/battery-design.md](../docs/battery-design.md)).
18. The known limits in [RELEASE.md](../ios-addon/RELEASE.md#earlier-release-c37--tmg24), and TMG23's, which still apply apart from the two TMG24 fixes.

**If something goes wrong**

- **Music from any app:** in the C37 wire-log build, turn its switch off. The glasses stop it at once and keep it off.
- **The board, the card or the music page:** turn the board off with the guard, as in the [TMG23 device check](#tmg23-device-check). That also turns off music from any app and the music page's 16 px rows.
- **Or go back to C36 + TMG23.** C37 can flash only TMG24 or stock, and C36 refuses a TMG24 status, so going back means installing C36 and flashing TMG23 from it ([Going back](../ios-addon/OTA.md#going-back)).

### TMG23 device check

> On 2026-12-08 the owner reported the device check as good: "tmg23 looks good already". That is an overall result; no item-by-item results were reported.

For the owner, with C36 installed and TMG23 flashed from it, and the C36 wire-log build recording throughout (Turbo › Settings › Developer › Wire log). Both TMG23 features, the board and the card, are in one list. The board and the 16 px card start about 30 s after each start, when the boot guard decides; before that the card is TMG22's.

**Questions** (answer on the glasses)

1. **Simple mode.** With the phone's simple mode on, the board stays on top of stock's minimal clock, and knob steps keep switching its pages. Acceptable?
2. **Chinese at a 2 px row gap.** Get a long Chinese notification on the card and read all five body lines. Look for rows that run together or strokes you cannot tell apart. If it is unreadable, the pitch change can be dropped (4 lines at pitch 24), or pitch 20 asked for.
3. **Lines with fallback characters.** Get a card whose body mixes kana, Hangul or traditional characters with plain Chinese. Look at whether you can still tell where one line ends and the next starts (fallback glyphs are taller and fill the gap).
4. **App name and bell at lens-mid.** Get any card. Look at whether the app name (the top line) and the bell are readable, not too dim, at 16 px.
5. **Added characters.** Get a card whose text contains 嗯 哦 嘛 哇 ① ✓ €. Look at whether they draw at the same small size as the text around them, not larger (larger means they came from the fallback font).
6. **Page prefix.** Get a long card and turn the knob to page 2. The page should begin with "2» ". Does that read naturally?

**Device checks**

7. **Real iOS notifications.** A long one pages one page per detent while the menu stays still; a short one leaves the knob doing nothing. Note the longest body seen.
8. **A card after a restart.** After a long-press restart and the reconnect, does the phone send the card again? Do this once, or wait 15 minutes before repeating it: each long-press restart counts toward the guard.
9. **A reply-bar card** (a real SMS or iMessage). The knob moves the reply selection, nothing pages, and the click sends.
10. **Knob calibration** with a card up shows "canceled", and calibration works again afterwards.
11. **Dark screen, phone remote, a day of use.** On a dark screen one detent only wakes the glasses. The phone remote's NEXT and PREVIOUS page a long card. A day of normal notifications brings no restart.
12. **Knob lag right after boot.** With a card up, before opening the launcher menu, turn the knob and note any lag.
13. **The knob during a phone sync.** Right after the phone connects, while it syncs, turn the knob one step at a time. Look for a step that does nothing, and compare with TMG22 if you can.
14. **A card on a dark lens** (stock behaviour, the same on TMG22). Let the lens go off, then get a notification. The card lights the lens; when it closes the lens goes off again, and the next knob turn only wakes the lens and does not move the dashboard. Note it only if it behaves differently.

**Known limits to accept**

15. 體 們 裡 draw as boxes on the card, as on TMG22.
16. The card font is published source only, as the owner decided on 2026-12-08: a release names the font, turbo-px16 made from GNU Unifont 18.0.02, and its license, the SIL Open Font License 1.1; the font data is built from source inputs in the tree, and no separate font file is published. The license texts are in `firmware/src/font-v1/LICENSES/` ([THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)), and the OFL text is inside the AP image.
17. The known limits in [RELEASE.md](../ios-addon/RELEASE.md#earlier-release-c36--tmg23).

**If the glasses restart when a notification appears, or the board freezes**

- Hold the knob about 10 seconds until the glasses restart, unfolded, with no presses first. Do it four times, each within 15 minutes of a start that reached the home screen (a dark PIN-locked start: wait about one minute, no unlock needed). If you pressed the knob, for example to wake the display, don't touch it for at least one full minute before you hold it. After the fourth restart the board, the knob hold and paging are off: TMG22 behaviour. Never press several times before holding (five presses and a hold is a factory reset), and never do it folded.
- This is not permanent. After three starts with the board off, each up 15 minutes with at least 3 minutes of phone link, the board, the knob hold and paging come back for one try (probation), at most twice per build. A fault early in that start trips it off again after one restart; a probation start that stays up 15 minutes brings the board fully back, so a late crash can return. Probation end to end ran only in the emulator.
- If restarts keep coming with each notification, turn off notification forwarding on the phone.
- Or go back to C35 + TMG22. C36 can flash only TMG23 or stock, so going back to TMG22 means installing C35 first ([Going back](../ios-addon/OTA.md#going-back)).
- The lasting fixes are notification forwarding off, or that rollback.

### Device check

The owner ran items 1 to 10 on 2026-11-22 and 2026-11-23, on TMG14 with C23 and then on TMG15 with C24. All passed. Items 11 to 13 are new in TMG16 and TMG17; the owner confirmed them when accepting TMG17 on 2026-11-26. Items 14 to 16 are new in TMG18. The owner flashed TMG18 on 2026-11-28 with the C27 wire-log build installed and reported that the Battery page looks about right.

1. The update completes, also with the glasses locked. They boot, and the phone reconnects without pairing again.
2. Notifications, head-up wake and the Turbo features work as on TMG12.
3. Turbo › Glasses › Glasses lock: set a PIN. "Lock now" locks the glasses, and "Unlock glasses" unlocks them and shows "Unlocked" on the glasses.
4. Locked glasses stay dark until the knob is pressed. The PIN screen shows large digits, each centred over its line, and the right PIN unlocks.
5. Repeated wrong PINs start the wait. After the next unlock the glasses and the phone show the number of wrong tries.
6. While locked, a double press and "hey RayNeo" start nothing. No notification was seen on locked glasses.
7. A very long knob press restarts locked glasses, and they come back locked.
8. Folded for longer than the fold delay, then unfolded: locked.
9. "Stay unlocked while worn" on, idle time 1 min: worn glasses stay unlocked. Left unfolded on a desk they lock, and they stay locked when picked up.
10. After a restart, head motion counts again once the phone has reconnected, with no action on the phone.
11. The PIN screen shows the digit being entered as a large numeral over a short bar, entered digits as dots and empty places as short bars. After the hint fades, the time and battery show at the top.
12. With Do Not Disturb on, the PIN screen stays up while you enter the PIN, and the right PIN unlocks.
13. After an unlock that follows wrong tries, the notice left untouched goes dark after about 30 s and stays dark. The next press shows it again, and a second press dismisses it.
14. Turbo › Glasses › Battery shows both temples, with cycles, capacity, level, voltage, current and temperature, and the level is close to what the glasses show.
15. Capacity and cycle counts look plausible on both sides, and Current is positive on the charger and negative off it. **Not reported** (as of 2026-11-28).
16. The Battery page also reads with the PIN lock up.

Not part of that run: the build identity row (Turbo › Developer › Glasses runtime, "Firmware and build", must show the identity in [RELEASE.md](../ios-addon/RELEASE.md)), and battery over a full day.

To go back, see [Going back](../ios-addon/OTA.md#going-back) in OTA.md.

### TMG19 device check

TMG19 with C28 is a measurement build for the charge-limit study. It adds the charge-control registers to the Battery page and a charge hold: the glasses skip their own 500 ms charge keep-alive for a bounded time, so the battery chips should stop charging. It writes nothing to the chips. The design and its limits are in [docs/battery-design.md §7](../docs/battery-design.md#7-charge-hold-tmg19-measurement-only).

The owner ran these steps with C28 on 2026-11-30 and released the pair on 2026-12-01; the full results are in the C28 section of `ios-addon/RELEASE.md` at the tag `app/c31` (`git show app/c31:ios-addon/RELEASE.md`). The readout passed the stop rule, and the 10 s, 10 min, Resume and off-the-clip checks passed: charging came back after each hold with no chip write. The 10 s hold ran at about 90 %, not 40 to 70 %. The raw protection rows were not captured. Two readings are open, to be answered before any charge-limit feature build: 238.7 mA on one side before the 10 min hold (about 2C), and a recorded maximum of 4.58 V on both sides.

The owner's test order (decided 2026-11-28). Every step is the owner's own action, on the charging clip (written then as "a USB cable"; the glasses charge only from the clip or the case), never in the charging case:

17. **Readout only, hold untouched.** Read the Battery page at rest and on the clip. Note on both sides: parallel mode (ParEn), discharge block (BlockDis), charge watchdog (ChgWDTEn), the charge switch (CHGs), average current and its sign, and the raw nVChgCfg1, nChgCfg2, nDesignCap and CommStat. **Stop here if ParEn is off, BlockDis is on, or ChgWDTEn is on, on either side**: the hold cannot work, it could lift a discharge block, or it could raise the charge watchdog. Do not use the hold then; report the values. (The glasses themselves refuse a hold while BlockDis is on or Config2 cannot be read: the phone then says the glasses refused because of the discharge block.)
18. **A 10 s hold** on the clip with the battery at 40 to 70 %. Pull the page down to refresh it before, during and after the hold. Expected while held: the charge switch goes off, BlockChg turns on, Current drops to about 0, and ProtAlrt and Status.PA stay 0. The two hold rows ("Hold" and "Last hold ended") show only the glasses' answer to the last hold button or "Resume charging now"; a refresh does not change them, so "Hold" keeps saying "Holding" after the hold has ended. Judge the end by the clock and the register rows. To read why it ended, tap "Resume charging now" after the hold time: "Last hold ended" then says "Time up".
19. **Charging comes back** within about 30 s of the hold ending (refresh to see it): the charge switch on, BlockChg off, Current back to its earlier value. Do not try a longer hold before this passes.
20. **Then 60 s, then 10 min.** Note the level drift while held. Take the glasses off the clip mid-hold, **leave them off at least 2 s**, then put them back and tap "Resume charging now". "Last hold ended" must say "Cable removed" (the app's wording): taking them off ended the hold. "Resumed from the phone" means the hold was still running, so taking them off did not end it; report that. The glasses notice it only when the keep-alives start again after the replug, so the reason is "Cable removed" even if the hold's time ran out while the cable was out. On a cable stock acts on a plug-out at once, and the hold ends only after feeding has paused for more than 1.5 s, so a shorter pull may not end it. A hold started with no cable attached holds nothing.
21. **If charging does not come back** after the glasses are taken off the clip and put back, and after a restart of the glasses: stop and report. Clearing a stuck block would need a chip write, which needs its own proposal and the owner's word.

Keep the battery at 40 to 70 % for these steps. A hold at a full battery may make the chip drop its full-charge state, so charging restarts as it does after a replug.

## Build

You need:

- `TURBO_INPUTS` exported in every shell. It is the folder with the release ZIPs, the stock files and `package.env`. `scripts/turbo-gate.sh` exports it for its own stages; a direct run of `test.py` or of a test in `firmware/tests/` does not.
- Docker with Compose (OrbStack on the owner's Mac). The firmware is compiled and linked only in the pinned toolchain container, LLVM/LLD 23.1.6; see [Toolchain](#toolchain). The image has no `llvm-objdump`, so no tool here may need one. The host needs Python 3 for `build.py --show`, `--audit` and the checks, and no package manager.
- The stock ZIP of the tree's base. Get its path from `build.py --show stock-zip`; never type it by hand. For 1.0.6.11 it is a canonical ZIP of the stock members under `$TURBO_INPUTS`, made by `tools/stock_zip.py`.

Build and audit:

```sh
export TURBO_INPUTS=<the inputs folder>
R=$(git rev-parse --show-toplevel)
FW=$R/firmware
STOCK=$(python3 -I "$FW/build.py" --show stock-zip)
ZIP=$(python3 -I "$FW/build.py" --show archive-name)
D=$(mktemp -d)
python3 -I "$FW/tools/rebase_apply.py" --check --stock "$STOCK"
bash "$FW/toolchain/build.sh" "$D/build"
python3 -I "$FW/build.py" --stock "$STOCK" --audit "$D/build/$ZIP"
L=$(tr '[:upper:]' '[:lower:]' <"$FW/RELEASE")    # the folder of the tree's label, for example tmg25
cmp "$D/build/$ZIP" "$TURBO_INPUTS/$L/$ZIP"         # only once the repin's ZIP has been copied there
```

- `rebase_apply.py --check` confirms the tree is wholly on its stock base.
- `toolchain/build.sh OUT` runs `build.py --stock "$STOCK" --llvm-bin /opt/llvm/bin --out OUT` in the toolchain container. `OUT` must not exist yet.
- A plain build asserts every pin in `build-inputs.json` and stops at the first mismatch. It writes the ZIP and `audit.json` to `--out`.
- `sources`, `extras` and `bth.sources` list the compiled units by path only. Their bytes are pinned through the outputs: the build identity is compiled into the module, so a change to any source moves `moduleSHA256`, `APSHA256` and the ZIP pin, and a change to the Bluetooth module's code moves `bth.moduleSHA256` and `BTHSHA256`. `build.py` refuses a per-file `sha256` row.
- `--audit` checks a ZIP: the patch sites in both images, the unchanged stock payloads, the startup descriptors, the stock cores, an AP below its base's cap and a Bluetooth image no larger than its partition (0x180000 bytes). The cap is 9,600,000 bytes on the 1.0.5.x and 1.0.6.11 bases. On 1.0.7.22, this tree's base, it is `AP_CAP_10722`, 10,240,000 bytes (`build.py`), confirmed by the owner on 2026-12-14. It stays 180,224 bytes below the 10,420,224-byte `ap` partition, whose end (`PARTITION_END`) the build asserts. No AP that large has run on the glasses: a full update run of one in the emulator comes before any device build, and a device flash is the owner's decision. For an emulator-only tree the ZIP must carry exactly the name `--show archive-name` gives.
- `tests/rebase_independent_test.py` re-derives every rebased address. It takes about 20 s.

Other `--show` values: `base` (the stock base) and `emu-only` (`true` for this tree).

## Toolchain

The firmware is compiled and linked only in a container. `toolchain/Dockerfile` builds LLVM/LLD from the release source, and `toolchain/run.sh` runs commands in that image through Docker Compose (`toolchain/compose.yaml`). Homebrew's LLVM plays no part, and there is no fallback to a toolchain on the host. `$TURBO_INPUTS/toolchain/`, which held the earlier Homebrew copies, is no longer read.

- **Pins.** `build-inputs.json` `"toolchainImage"` pins:
  - the recipe and its SHA-256;
  - the base image by digest;
  - the Debian snapshot (snapshot.debian.org) for every package;
  - the LLVM version and the SHA-256 of its source.

  `toolchain/llvm-sources.json` gives the source SHA-256 of each LLVM version an image may use. The hashes were taken from the downloaded files; the upstream signature (`.sig`) was not checked. `build.py` does not read `"toolchainImage"`, so the pin is not part of the build identity.
- **Version strings.** LLVM is built with the vendor string `Homebrew` for the ARM target only. So `clang --version` and `ld.lld --version` print exactly the first lines pinned in `"toolchain"` (`Homebrew clang version 23.1.6`, `Homebrew LLD 23.1.6 (compatible with GNU linkers)`), which `build.py` hashes into the build identity. The image also carries Python 3.13.5 with zlib 1.3.1 from the snapshot, which deflates the ZIP.
- **Network.** Building the image is the only step that needs the network: it fetches the base image, the snapshot packages and the LLVM source from GitHub. It takes about 11 minutes per LLVM version and is then cached. Offline with no image, `run.sh` says so and stops.
- **Checks.** The image tag is `turboio-firmware-toolchain:llvm-<version>-<hash>`, where the hash covers every build argument, so a changed pin never reuses an older image. The image records its build arguments in `/opt/llvm/toolchain.json`. Before every command, `tools/toolchain_check.py verify` compares that file with the pin and both version lines with `"toolchain"`. A missing file, a recipe whose SHA-256 is not the pinned one, an LLVM version not in `llvm-sources.json`, or any difference fails, and the command does not run.

```sh
bash "$FW/toolchain/run.sh" --ensure      # build the image if missing, check it, print its tag and image ID
bash "$FW/toolchain/run.sh" [--pins BUILD_INPUTS_JSON] [--ro PATH]... [--rw DIR]... -- CMD [ARG...]
```

`run.sh` mounts the repository and `$TURBO_INPUTS` read-only at their own paths, each `--ro` path read-only and each `--rw` folder read-write, so host paths work unchanged inside. The tools are in `/opt/llvm/bin`; pass `--llvm-bin /opt/llvm/bin`. The container has no network and runs as your user. `--pins` takes the LLVM version from another `build-inputs.json`, as a rebuild of a released tag does.

The image ID changes whenever the image is rebuilt, even from the same recipe: the layers carry timestamps. The gate records it so that two runs can be compared. What must stay the same is the ZIP.

To change the recipe, edit `toolchain/Dockerfile`, paste its new `shasum -a 256` into `"recipeSha256"`, run `run.sh --ensure`, then rebuild: the ZIP must not change. A new LLVM version needs its source SHA-256 in `llvm-sources.json`, `"llvmVersion"` and `"llvmSha256"` updated, and a repin, because the version string is in the build identity.

## Update the pins

Repin after every reviewed change to a build input. A build input is `build.py`, `link.ld`, `trampolines.S`, `ImageWireFormat.h`, any `.c`, `.h`, `.inc` or `.S` file under `src/` or `include/` (comments included), a unit listed in `build-inputs.json`, or the Bluetooth module (`bth-v1/`). Such a change moves the build identity or the Bluetooth module, so the plain build stops at the first output pin (`pin mismatch: moduleSHA256: ...`) until the repin.

Never repin a label that has an `fw/<label>` tag. A released label is frozen: its ZIP is recorded in the tag, and `fw-reproduce` rebuilds the tag with the tag's own `build.py` and pins. Set `RELEASE` to the next label first, in the series' first commit; an untagged label may be repinned as often as its reviewed changes need.

A repin rewrites only the output pins: `moduleBytes`, `moduleSHA256`, `APBytes`, `APSHA256`, `archive`, each edit's `after` (a `raw` edit's `after` is an input and is not rewritten), and the `bth` module, `after` and image pins. It never makes an input pin agree with a changed tree: the stock pins, the patch sites' `offset`, `address` and `before` bytes, `editCount`, `moduleVA` and `newOnly` are checked in `--repin` mode too, `toolchain` is checked against the container before `build.py` runs, and `toolchainImage` is not written by it. A repin changes no release record and makes no ZIP flashable. Steps 1 to 5 are the repin; steps 6 and 7 are a separate phase.

One command does steps 2 to 5, from a clean tree (step 1 committed):

```sh
bash firmware/tools/repin.sh [--label TMGn] [--out DIR]
```

- **Preflight, before any build.** It stops on any uncommitted change, on an untracked file under `firmware/`, and on any file git does not track under `src/`, `include/` or `bth-v1/` (ignored files included: the identity hashes them). It stops on a label that has an `fw/<label>` tag or is not after the newest `fw/tmgN` merged into HEAD, on a checkout without those tags, and when `rebase_apply.py --check` fails. `--label TMGn` writes the next label to `RELEASE` first. An `EMU-ONLY-<NAME>` label is repinned only with `--out`.
- **Steps 2 to 4.** One `--repin` build in the container, then `tools/repin_check.py diff`. It prints every changed pin (path, old value, new value) and stops when anything but an output pin changed, when the new ZIP is in `SUPERSEDED_ZIPS`, or when a per-file `sha256` row is back. Then it copies the pins over `build-inputs.json` and runs a plain build, which must pass and give the `--repin` ZIP byte for byte (`cmp`). Last comes `build.py --audit`.
- **After the builds.** It stops when HEAD is not the commit the preflight saw, when anything under `firmware/` but `build-inputs.json` (and `RELEASE` with `--label`) changed or appeared, or when `src/`, `include/` or `bth-v1/` gained a file git does not track.
- **Step 5.** It copies the ZIP to `$TURBO_INPUTS/<label>/` and writes and checks its `SHA256SUMS` line, also when the ZIP is already there. A ZIP of other bytes is moved aside first, but never one a release records: it stops when that ZIP's SHA-256 is in HEAD's `releases.json` (other than as the first package of the release `--phone` names) or is the `archive.sha256` of any `fw/tmgN` tag. It says when the moved ZIP was ever in a committed `releases.json`.
- **`--out DIR`** keeps both builds and the ZIP copy (`DIR/inputs/<label>/`) in a new folder outside the repository and writes nothing to `$TURBO_INPUTS`: a scratch run, as a queue job does it.
- **On failure** it puts `build-inputs.json` and `RELEASE` back (with `--phone`, also `releases.json`, `FirmwarePins.h` and the `firmware-pins-*.json` files) and undoes step 5: the new ZIP out, a ZIP it moved aside back, the previous `SHA256SUMS`. It never commits, pushes, packages, installs or touches a device. It ends with the changed files, the ZIP's name, size, SHA-256 and build identity; review the diff and commit it.
- **`--phone cN`** does steps 6 and 7 for an existing release entry `cN` whose first package has the tree's label, on the owner's word only (below): it needs `TURBO_OWNER_PHONE=cN` in the environment, set only after the owner has said so, and it refuses a release with an `app/cN` tag. It cannot go with `--out`.

The steps by hand, which the script follows:

1. Commit the reviewed change. If the label changes, edit `RELEASE`.
2. Run the build with `--repin` in place of a plain build:
   ```sh
   bash "$FW/toolchain/build.sh" "$D/repin" --repin
   ```
   It writes `$D/repin/build-inputs.pinned.json`.
3. Review the diff against `firmware/build-inputs.json` (`python3 -I "$FW/tools/repin_check.py" diff "$FW/build-inputs.json" "$D/repin/build-inputs.pinned.json"`). It may change only the output pins named above; any other change in it is a stop. Then copy the file over `firmware/build-inputs.json`.
4. Run a plain build again. It must pass with the new pins, and its ZIP must be the `--repin` ZIP byte for byte (`cmp`). Audit it with `build.py --audit`. In `--repin` mode the audit reads the pins that build just made, so only this second build proves the pins.
5. Copy the ZIP to `$TURBO_INPUTS/<label>/` (the label in lower case, for example `tmg25`) and write its `SHA256SUMS` line from `shasum -a 256`. Never copy over a ZIP of other bytes: move that one into `superseded-<its first 8 hex digits>-DO-NOT-FLASH/` first. If its SHA-256 was ever in a committed `ios-addon/releases.json` or on a device, it also needs a `SUPERSEDED_ZIPS` entry (step 7).

Steps 6 and 7 pin a candidate for the phone, which makes it flashable from a phone build. Do them only when the owner says this candidate goes to the phone ([porting-flow](../docs/porting-flow.md)):

6. Add or update the release's entry in `ios-addon/releases.json`: `builds`, `hosts`, `stockBase` and `packages[]`. Each package has a `label`, a `zip` (`input` relative to `$TURBO_INPUTS`, `bytes`, `sha256`) and `acceptCurrent`; the first package is the TMG build and the second is the `STOCK-<base>` package. Take the size and hash from command output.
7. Regenerate and check the phone pins (`FirmwarePins.h` and `firmware-pins*.json`). A ZIP this replaces in `releases.json` goes into `SUPERSEDED_ZIPS` in `tools/phone_pins.py` and into the list in `tests/phone_pins_test.py`, with the reason.
   ```sh
   python3 -I "$FW/tools/phone_pins.py" --write "$R/ios-addon" --inputs "$TURBO_INPUTS"
   python3 -I "$FW/tools/phone_pins.py" --check "$R/ios-addon" --inputs "$TURBO_INPUTS"
   ```
   `--check` prints `PHONEPINS_OK` and the release names. `--tree-release` prints the release whose ZIP is the tree's build, and fails when no release carries it.
   `tests/phone_pins_test.py` follows the new release: it reads the build record of the first release's TMG label, which is the live `build-inputs.json` while that label is `RELEASE`'s (before its `fw/<label>` tag exists) and the tag's record after. The release's hand-written values in the test (name, labels, sizes, hashes) move to the new release in the same commit.

`phone_pins.py` refuses emulator-only builds in every mode. It also refuses, by SHA-256 (`SUPERSEDED_ZIPS`), the superseded TMG12 candidates 1 to 3, the first TMG17 ZIP, built before the fix in tmg17(2), the first TMG18 ZIP, built before the review fixes in tmg18(3), and TMG21, which restarts the glasses when the phone sends a teleprompter list with entries.

## Gate

Run `bash scripts/turbo-gate.sh --firmware-only` for the firmware checks alone. It needs no phone build, no `package.env` and no `releases.json` entry, and writes its report to `ios-addon/build/gate-firmware/`. It cannot be combined with `--preview`, `--only-build` or `--skip-tests`. Its stages run in lanes, at the same time: stages 1, 4 and 5 in one lane, stages 2 and 3 in another, and stage 8 in a third. Once the first two lanes pass, stages 6 and 7 run side by side. `--serial` runs one stage at a time, in this order:

1. `toolchain`: `toolchain/run.sh --ensure`. It builds the image if it is missing and checks it against the pin. The report records the image's tag and ID (`toolchainImage`). Without Docker, or with no image and no network, the gate fails here.
2. `fw-rebase`: `rebase_apply.py --check`.
3. `fw-layout`: `tests/layout_steps.py`, one table of steps, run 8 at a time (`--jobs`, from `TIO_JOBS`): the stock-layout proof, `tools/check_layout.py` (no raw stock offset in built code) and its self-test, the host drivers, the independent rebase check, `stock_abi_test`, `stock_runtime_test` (no patch site in stock's app-package loader, its phone-driven UI service or RNLink, no RAM address the tree names in their data, and no stock branch, ADR, table case or pointer word anywhere in the image that lands past the start of an edit's patched bytes), `stock_base_test`, `tools/check_kept.py`, `tools/check_cjk.py`, the stock name and grid label tests, stock's tile pictures shrunk for the menu, and the tile model. It writes `fw-layout/report.json`.
4. `fw-build`: a plain build of the tree into `fw-build/`, then `tests/sensors_light_off_link_test.py` and `tests/battery_readonly_test.py`, all in the container. With `--tree-zip ZIP` it compiles only and uses the given ZIP.
5. `fw-audit`: `build.py --audit` of the tree ZIP.
6. `fw-tests`: `test.py --firmware-only`. It skips the `layout_steps.py` steps that `fw-layout` passed (`--layout-steps-done`), and `battery_hook_image_test.py` reads the `fw-build/` build (`--tree-build`) instead of building the tree again. With `--tree-zip` it still builds the tree itself.
7. `fw-reproduce`: rebuilds the newest `fw/tmgN` tag merged into HEAD with that tag's own `build.py` and pins, in the image with the LLVM version the tag pins. The report records that image too (`fwReproduceImage`).
8. `source-audit`.

A pass ends with `GATE PASS (firmware-only, plain build)`. Run it without `--tree-zip`.

The full gate (`bash scripts/turbo-gate.sh`, see [AGENTS.md](../AGENTS.md)) runs `fw-layout`, then `toolchain` and `fw-tree-pin` before `test`. At `--release` it also runs every other firmware-only stage: `fw-rebase`, `fw-build`, `fw-audit` and `fw-reproduce`. At the commit level it skips the firmware stages when a recorded pass had the same firmware inputs (`scripts/gate_cache.py`). `fw-tree-pin` builds the tree once in the container, into `fw-build/`. The plain build asserts the archive pin, and the stage checks the ZIP's size and SHA-256 against it again. When a release in `releases.json` carries the tree's label, the build must also be that release's ZIP byte for byte; when none does (a candidate the owner has not pinned for the phone), the build is the tree's ZIP, and the `pins` stage requires any phone package under the tree's label to be this same ZIP from the moment a release lists it. With the firmware half skipped by the cache and no release carrying the label, the tree's ZIP is the repin's copy under `$TURBO_INPUTS/<label>/`, used only when it matches the archive pin. The gate also builds the phone addon, checks the pins and runs the phone `test.py`, which skips the steps `fw-layout` passed and reads the `fw-tree-pin` build. A firmware repin needs no `releases.json` entry for the gate to pass. A direct `test.py` run, without those two flags, runs every step and builds the tree itself.

## Emulator replay (required for font firmware)

A firmware that changes fonts, the font chain or how text is drawn must pass an emulator replay of a real phone session before it is offered to the glasses. The host tests and the screenshot matrix never send the glasses what the RayNeo app sends: TMG21 passed both, and then restarted the owner's glasses every time the phone sent its teleprompter list ([RELEASE.md](../ios-addon/RELEASE.md)).

The harness is private and not in this repo, because it runs the stock images: decomp `emu/replay/` turns a scrubbed wire log into messages (`mkreplay.py`, with `COVERAGE.md`), and decomp `emu/font-test-1/` boots the AP under test and injects them (`wx/wxui.py`) at the glasses' business receive entry, above the per-business adapters, on the UI task. Only the emulator owner runs it.

**What it sends.** Every phone-to-glasses message of the session, in order, with the session's spacing (at least 20 ms apart, one per message-processor tick): the connect burst, weather and clock, to-do and schedule, `sync_time`, `dashboard_config`, the teleprompter list, and one notification card (synthetic: the session had none). The text the wire log scrubbed is refilled in seven classes, one run each: ASCII, Latin-1 (é, ü, ß, curly quotes), °, CJK, emoji (4-byte, joiner sequences, flags), empty strings, and very long strings (4 KB each). A separate run opens the teleprompter on the glasses: the list, a document, scrolling, and back.

**What passes.** The firmware under test and the current release run the same replay. The candidate passes when:
- no run has a fault, panic, assert or board reset;
- its LVGL heap stays flat over the last minutes and within a few tens of KB of the control's, with no growth the control lacks;
- the screen settles as the control's does (no redraw loop);
- every screen the control reaches, it reaches: the cards, the teleprompter list and the document.

**What it cannot reach**, so the owner's device check still covers it:
- file transfers (business 0x11): teleprompter document bodies and OTA. The emulator hands a document body to the glasses' receive callback directly;
- the Bluetooth and MFi / iAP2 transports: the replay enters above them, so the business code runs but the framing, reassembly and receive thread do not;
- iOS notifications (ANCS), which are not RNLink messages; the replay's card uses the RNLink notification path;
- audio and the voice assistant;
- business 16 (the app-state message of the connect burst), which the glasses take only as a whole frame, and the Bluetooth handshake before it: the emulator's virtual phone does the handshake live, but it does not replay sessions yet;
- replies the phone sends only when the glasses ask (the teleprompter list, `sync_time`, capabilities): they go at their recorded times, asked or not;
- connection, bond and disconnect events, and the reboot, watchdog and power-off paths;
- the glasses' real clock, display and timing.

**What a run looks like**, so a difference from the control is not mistaken for a fault:
- the emulator's virtual phone sends the dashboard widget list [2, 1, 3, 6] at about 33 s;
- the glasses drop the link at about 56 s (`ANCC discovery retries exhausted, disconnect BLE`: the emulator has no ANCS server), so the session's later teleprompter state messages (business 20 type 10) arrive stale on every image;
- the to-do card stays on "Loading" on every image, the control included, although the glasses parse the replay's to-do lines (the cause was not traced);
- the notification card must be type 1, 2 or 3 (the glasses reject type 0).

## Reproduce an earlier release

The tree's `build.py` cannot rebuild an earlier release, because the build identity hashes `build.py` and every source. Rebuild from the tag, with its own `build.py`, pins and stock ZIP:

```sh
TAG=fw/tmg19
BASE=$(git -C "$R" show "$TAG":firmware/build-inputs.json | python3 -I -c 'import json,sys;print(json.load(sys.stdin)["stockBase"])')
mkdir "$D/old"
if git -C "$R" cat-file -e "$TAG:firmware-research/strix-$BASE/stock" 2>/dev/null; then
  git -C "$R" archive "$TAG" firmware "firmware-research/strix-$BASE/stock" | tar -x -C "$D/old"
  OLD_STOCK=$D/old/firmware-research/strix-$BASE/stock/Strix-OS-$BASE-original.zip
else   # 1.0.6.11 keeps its stock files under $TURBO_INPUTS; the tag's build.py names the ZIP
  git -C "$R" archive "$TAG" firmware | tar -x -C "$D/old"
  OLD_STOCK=$(python3 -I "$D/old/firmware/build.py" --show stock-zip --inputs "$TURBO_INPUTS")
fi
bash "$FW/toolchain/run.sh" --pins "$D/old/firmware/build-inputs.json" --ro "$OLD_STOCK" --rw "$D/old" -- \
  python3 -I "$D/old/firmware/build.py" --stock "$OLD_STOCK" --llvm-bin /opt/llvm/bin --out "$D/old/out"
```

The recipe needs the LLVM/LLD that the tag pins, and `--pins` picks the image with that version: `fw/tmg10` to `fw/tmg19` pin 23.1.5, `fw/tmg20` and `fw/tmg22` pin 23.1.6. Both versions come from this tree's recipe. The gate's `fw-reproduce` does this for the newest tag on every `--firmware-only` run. It rebuilds `fw/tmg19` to the released `10da1fda85e73218092d8f4c6372e319ee2c7551f9d321cfb45f52d9a4fa3ddc` byte for byte. That ZIP was built with Homebrew's own 23.1.5, so the match is not the container agreeing with itself. On 2026-12-02 the same recipe also rebuilt `fw/tmg10`, `fw/tmg11`, `fw/tmg12`, `fw/tmg15`, `fw/tmg17` and `fw/tmg18` to the ZIP SHA-256 in each tag message. The released ZIPs and their hashes in `ios-addon/releases.json` stay as they are. For `fw/tmg9`, whose pins have no `stockBase`, set `BASE=1.0.5.5` by hand; it pins LLVM/LLD 23.1.4, whose source SHA-256 must first be added to `toolchain/llvm-sources.json`. TMG8 and older were built from `firmware-research/strix-1.0.5.5-tmgN` at their tags, not from `firmware/`; the tag message names the folder. TMG2 does not reproduce with either toolchain; its tag note says why.

## Earlier releases

| Tag | Stock base | Phone build |
| --- | --- | --- |
| `fw/tmg24` | 1.0.6.11 | C37 |
| `fw/tmg23` | 1.0.6.11 | C36 |
| `fw/tmg22` | 1.0.6.11 | C34, C35 |
| `fw/tmg20` | 1.0.6.11 | C31 |
| `fw/tmg19` | 1.0.6.11 | C28 |
| `fw/tmg18` | 1.0.6.11 | C27 |
| `fw/tmg17` | 1.0.6.11 | C26 |
| `fw/tmg15` | 1.0.6.11 | C24 |
| `fw/tmg12` | 1.0.6.11 | C20, C21 |
| `fw/tmg11` | 1.0.5.12 | C18 |
| `fw/tmg10` | 1.0.5.12 | C16 |
| `fw/tmg9` | 1.0.5.5 | C13 |
| `fw/tmg8` | 1.0.5.5 | C12 |
| `fw/tmg7` | 1.0.5.5 | C11 |
| `fw/tmg6` | 1.0.5.5 | C10 |
| `fw/tmg5` | 1.0.5.5 | C9 |
| `fw/tmg4` | 1.0.5.5 | C8 |
| `fw/tmg3` | 1.0.5.5 | C6 |
| `fw/tmg2` | 1.0.5.5 | C1 to C5 |

The ZIP SHA-256 of each release is in its tag message and in the [release record](../ios-addon/RELEASE.md#earlier-releases). Flash only a ZIP whose SHA-256 matches its tag. Never use a superseded ZIP; the tag notes name them.

## Files

| Path | Contents |
| --- | --- |
| `RELEASE` | The release label |
| `build.py` | Build, audit, repin and `--show` |
| `build-inputs.json` | Every pin: stock base and hashes, the patch sites, the compiled units (paths), both modules, AP, BTH, ZIP, toolchain and toolchain image |
| `toolchain/` | The toolchain container: `Dockerfile`, `compose.yaml`, `run.sh`, `build.sh` and `llvm-sources.json` ([Toolchain](#toolchain)) |
| `src/` | Module source; `src/stock_layout.h` names every stock offset |
| `bth-v1/` | The head-motion module for the Bluetooth core's image |
| `link.ld`, `trampolines.S` | The link script with the stock symbol addresses, and the patch-site trampolines |
| `ImageWireFormat.h` | The image wire format shared with the phone |
| `include/`, `assets/` | Build includes and the menu icon art |
| `baseline/` | Immutable inputs carried over from older releases, and the rebase tables ([README](baseline/README.md)) |
| `tools/` | `repin.sh` and `repin_check.py` ([Update the pins](#update-the-pins)), `rebase_apply.py`, `rebase_derive.py`, `phone_pins.py`, `lock_glyphs.py`, `stock_zip.py`, `check_layout.py`, `check_kept.py`, `check_cjk.py`, `encode_icons.py`, `test_branch.py`, `toolchain_check.py` |
| `tests/` | Host tests and stock proofs |
