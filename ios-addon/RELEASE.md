# Cuckoo OS releases

These are unofficial, high-risk builds. Flash only if you are a developer and accept that recovery is not guaranteed. No merged or personally signed IPA is published.

This file is the single release record: the pair, the hashes, what was checked, the device result, the known limits and the way back.

The current pair and the release before it (C40) are kept in full. An older release is one line under [Earlier releases](#earlier-releases).

**A release changes only these docs:** this file, [releases.json](releases.json), and the one line in each README (`README.md` and `README-zh.md` together) that names the current pair and links here. The flash guide changes when its steps do. No other doc repeats the hashes or the device result.

## C41 + TMG27: Cuckoo OS on Strix OS 1.0.7.22

Released on 2026-12-19. The tags `app/c41` and `fw/tmg27` are on the build commit `2ef45175`.

C41 is RayNeo AI 1.0.37 (557) with the Cuckoo OS features on again, C40's recorder and flash wizard, and the wire log. TMG27 is the first Cuckoo OS firmware on stock Strix OS 1.0.7.22: the 1.0.7.22 port of TMG26 with the recovery backup refresh, the head-motion module in the Bluetooth core, the worn-lock fix and the read-only wear-chip check. C41 carries two packages: TMG27, for glasses on 1.0.7.22, selected at every launch; and RayNeo's unchanged stock 1.0.7.22, for glasses on 1.0.6.11 (the step to 1.0.7.22) or on 1.0.7.22 (the way back from TMG27). The flash guide is [OTA.md](OTA.md).

### New features (C41 + TMG27)

Being in the build doesn't mean that a feature has been seen to work on the glasses. The last column says what the owner has seen.

| Feature | What it does | Seen on the glasses |
|---|---|---|
| Tuner | A tile that listens and shows the note, too low or too high ([design](../docs/tuner-design.md)) | Works (2026-12-21) |
| Text size | Cuckoo › Glasses › "On the glasses": Small or Medium text on RayNeo's pages ([details](#text-size-and-pixel-text)) | The setting shows; its effect is not confirmed |
| Apple Reminders | Cuckoo › Glasses › Reminders: your reminders as the glasses' to-do list, off until you switch it on ([details](../docs/reminders.md)) | Works (2026-12-21) |
| Notification counts | Cuckoo › Settings › Developer › Notification counts: how many notifications the glasses passed on, without their text | The page is there |
| Map without a route | The Navigation tile shows the streets around you when no route runs ([details](#the-street-map-without-a-route)) | **Doesn't work:** the map does not appear |
| Fast knob turns | Cuckoo › Glasses › Menu and wheel › Fast turns, Off, Normal or Strong: a fast turn goes further in the app list, a long board selection and the schedule list | Not confirmed |
| More scripts in pixel text | Latin Extended, Greek and Cyrillic at 12 px, and in the notification card's 16 px font | Not confirmed |
| Skipped notification cards | A card that still waits its turn is skipped when its notification is already gone from the phone | Not confirmed |
| Navigation says what is wrong | "No GPS" instead of a stale turn, "Off route" when you leave the route, and a newer trip takes over the open page | Not confirmed |
| Navigation page comes back | It returns by itself after a call, an assistant answer, another app or a fold, unless you closed it | Not confirmed |

### Files (C41 + TMG27)

| | |
|---|---|
| Phone build | C41: RayNeo AI 1.0.37 (557), full host (`--host 1037-full`), with the wire log, label `c41-tmg27-wirelog`, folder `signed-20261218-2344-c41-tmg27-wirelog` |
| C41 IPA | `TurboIO-local-only.ipa`, 478,322,700 bytes, SHA-256 `6755c1090fb803ed893daad2044c69048f32b9fa7450e84a7cf5ff46acad6146` |
| Addon in the IPA | `TurboIOPrivateAddon.dylib`, SHA-256 `dee6a89f1ac6e0fb0fa620b1b20a44f8d73ddc50b881e040e80dabdecc6de63a` |
| TMG27 ZIP | `StrixOS-1.0.7.22-CuckooOS-TMG27-CANDIDATE-NOT-APPROVED.zip`, 11,104,081 bytes, SHA-256 `2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602`, MD5 `00fc37f9d510d29a8db99f3760afec57`; in the app as `TurboWeReadCandidate.zip` |
| TMG27 AP (`nuttx_ap.bin`) | 9,943,016 bytes, SHA-256 `33ab448a501561a1da68721cce5c412e727231c20f8a2d3658892acddfd51700` |
| TMG27 Bluetooth core (`nuttx_bth.bin`) | 1,279,696 bytes, SHA-256 `48760c0ade1abda162d5461622eb1f603a9f0dd8687e996eab21064ea7624df1` |
| TMG27 build identity | `d05c7eca8d0ec9ad23acfc16f96dec332f8b96fd5d9f05793ca6ccf2cd04c638` (Glasses runtime shows the code that starts with `d05c7eca`) |
| Stock package | `TurboStockFirmware.zip` = Strix OS 1.0.7.22, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| Pins | the `c41` entry of `releases.json` and `firmware-pins-c41.json` at `2ef45175`: 396 slices, 19,691,004 bytes |
| Build commit | `2ef451756d81195113b1268b95544f14d94279fc` |

### What was checked (C41 + TMG27)

- Release gate on `2ef45175`: `50-c41-package-gate`, "GATE PASS (release level) 3818.393 s", 2026-12-18, all 18 stages, no cache, nothing skipped. Package job `51-c41-package`, PASS, on the same commit.
- TMG27 built twice in two clones, byte for byte the same (`22-g6-build-3`).
- The wizard's TMG27 flow on glasses that report 1.0.7.22: group `tmg4-wizard-1037`, run `tmg4-wizard-1037-tmg27`, PASS on `ea5aee44` (a test-only commit after the build commit).
- Emulator, with the real TMG27 ZIP: install over running 1.0.7.22, a cut first start and the fallback to TMG26, a broken-off transfer, the backup refresh, the way back to stock from both installer copies, and the flash copy of TMG27 read byte for byte (`52-c41-ck8-tmg27-whole`).

### Device check (C41 + TMG27)

Times are PST, 2026-12-19.

| Step | Result |
|---|---|
| Install | C41 installed over RayNeo AI at 15:37 |
| Trial (step 8 A) | 18:52 to 18:57: the local source offered TMG27, 11,104,081 bytes, MD5 equal to the ZIP's; nothing installed |
| Flash | TMG27 flashed from C41 at about 20:00: "flash successful", "it is working" |
| Backup refresh | Glasses runtime › Refresh status: "Backup complete". TMG27's own backup refresh finished on the glasses |
| Device check D | The features work, except battery hold, which wasn't tried. The menu has 15 tiles (Muse isn't offered on a mainland account) |
| Wire log, 20:14 to 21:16 (cleaned) | C41 `01.00.37.0557`, glasses `01.00.07.0022`, connected for the whole hour; the update source offered nothing; Auto Update off. The flash transfer itself isn't in the exported log |

### Known issues (C41 + TMG27)

For TMG28:

- The menu's endless scroll doesn't work.
- The menu's app icons are stock.
- The map without a route does not appear: the Navigation tile shows "Start nav on phone", then "No position". The cause is open.
- Some texts show in the wrong language (a font sweep is needed).

### Known limits (C41 + TMG27)

All known limits of the current pair stand here. Those that change a flash step are also in [OTA.md](OTA.md#known-limits). A limit marked "(older)" was found on an earlier firmware on 1.0.6.11, in the emulator or in the code, and nobody has looked for it again on TMG27.

**Flashing**

- C41 can't tell TMG27 from stock 1.0.7.22: both report 1.0.7.22. Pick the package by the name, and never send the same package again onto the same firmware.
- The stock 1.0.7.22 package has no note in the wizard's picker. It is the way back from TMG27.
- "No answer, although these glasses answered before" can show on stock glasses: C41 remembers TMG26's answers from before the move to 1.0.7.22, until a C41 authorization clears them.
- RayNeo's own old downloads (`thirdapk_<md5>.zip`) in its download folder stop the install ([OTA.md](OTA.md#folder-already-in-use-文件夹已被占用)).
- Nothing of ours can stop RayNeo's App Store app from updating the glasses to 1.0.8.
- No way back from 1.0.7.22 to 1.0.6.11 has been tried.

**The phone app**

- On 1.0.37 the floating Cuckoo button lies over RayNeo's photo picker and share sheet and takes a tap there.
- Switching Voice Wake-up in Clench lab can end a running assistant session.
- Push messages, Sign in with Apple and Health don't work in a re-signed app. This was not checked on the device.
- The wire log can hold message contents and device IDs, and it doesn't mask names with three or more words after a dot (`token.a.b.c=`). What it hides and what it keeps is in the [addon README](README.md#wire-log-tio_wire_log1). Share a log only privately. If the app is stopped, about the last 2 seconds of the log are lost.
- Whether the car leaves its voice path with "Pause music" on, whether each music app resumes, and whether answers play through the car has not been tested in a car.
- After live captions or a recording, the next answer can still use the RayNeo app's own handling, so the car may switch to call quality. The wire log then gives the reason `sessionInUse`.
- If RayNeo's player never reports the end of an answer, the music comes back late: about 20 s after the player's last event, or up to 3 minutes when the answer had already been sent in full.

**Map without a route**

- Opened from the glasses, the map does not appear and the page says "No position". To be fixed in a later release.

**Boot guard and dashboard board**

- **The first 30 seconds are not covered.** The glasses' own rollback covers only a fault before the update confirms, on the first start after a flash. The boot guard counts only from its decision, about 30 s after a start. A fault of our code in between, on every start, would restart the glasses in a loop that the guard never counts. (older)
- A crash later than 15 minutes after a start is not counted by the guard and comes back with every trigger. What helps: notification forwarding off on the phone, or going back to stock.
- The guard's try-again can bring a late crash back, at most twice per firmware build. The whole cycle ran in the emulator only. (older)
- If a guard file can't be read and the repair write is then damaged unnoticed, one crash is not counted. A guard file that stays unreadable keeps the board off, while stock runs normally. (older)
- One stock key registration for the notification card is not switched off by the guard. No fault path was found in it. (older)
- The board's memory with the glasses' real fonts on its heaviest page was not measured. (older)
- Stock can drop a knob step while a large phone sync arrives. If every step of a short turn is dropped, the screen can time out under your hand. (older)

**Notification card and pixel text**

- Characters that our fonts lack (kana, Hangul, traditional-only and rarer hanzi, emoji) draw in RayNeo's fonts, so they are larger than the text around them. 體, 們, 裡 and others that neither font has draw as boxes.
- About 17,000 different new characters drawn from RayNeo's fonts in one start use up the memory and restart the glasses. A repeated character costs nothing. (older)
- Over the first 23 cards after a start the memory in use rises by about 5.3 MB, then stays flat. (older)
- If RayNeo's light or bold font can't be made, stock falls back into our pixel fonts for that text. (older)
- The music page's two 24 px steps for the current lyric end above the bottom line, by about 8 px for two rows and 16 px for four; the 16 px step ends on it ([LyricStack](../docs/design-system/components/LyricStack/README.md)).

**Music from any app**

- There is no off switch in any build. Only the boot guard turns it off. It starts about 30 s after each start.
- A Bluetooth "services changed" message from the iPhone during the first search on a connection keeps music from any app off until the next connection. Later on a connection it pauses and resumes by itself, but not after three failed tries on that connection, or 32 since the glasses started.
- The controls need a moment after a connect: about 8 s in the emulator. Until then the phone shows no buttons, and a key on the glasses shows its symbol but does nothing. (older)
- A command can arrive late when the iPhone's link is busy: 7.4 s once in the emulator. The glasses then report no answer, and the command may still take effect. Until the late answer comes, or for 10 s, the phone sends no other command. (older)
- A key on the glasses shows its symbol before the iPhone answers, and the phone says Paused once the iPhone has accepted the command, even if the app then does nothing. The page follows the app's real state.
- When the iPhone accepts a phone button's Next or Previous later than a second, the glasses show no symbol for it.
- After a pause and a quick skip, a real pause made elsewhere within 3 s of the first one is taken for its echo and gets no symbol.
- The phone's line "Not done (status 0x85)." can mean that the iPhone refused the command or that the connection dropped.
- The keys on the glasses go through the phone app. Whether they work with the phone locked and the app in the background has not been shown. Nor has it been shown whether a touch or VoiceOver's focus on a button survives the reload when the song changes.
- Podcasts have no cover, nor has a song whose second artist Apple names nowhere.
- With the Music page open and the display dark, a knob turn may change the song without showing anything. This has not been tried on glasses. (older)

**Do Not Disturb**

- If you switch the glasses to a language that our look doesn't cover while Do Not Disturb is on, our moon, ring and layout stay, with RayNeo's font, until it ends. The other way round, RayNeo's look stays until it ends.

**Glasses lock**

The lock is for honest people. It stops someone nearby from picking the glasses up and using them as you. It does not resist deliberate effort.

- Any phone that pairs with the glasses and runs the addon can unlock them.
- A feature started from the paired phone still starts on locked glasses. The glasses microphone does not open and nothing shows through the lock screen.
- With "Stay unlocked while worn" on, unfolded glasses that keep moving (in a bag, in a moving car) do not idle-lock.
- The clock is trusted only after the phone has set it since the last power-off. Until then every unfold and every screen-on locks again, and after three wrong tries the glasses ask for the phone instead of starting a wait.
- With "Stay unlocked while worn" on, the owner's glasses locked while worn, once on TMG17 (2026-11-25) and again on TMG26 (2026-12-16). TMG27 has a fix; no device result for it is recorded.
- A phone that has never seen the glasses unlocked asks them once whether they have the lock. That path is covered by a host test only.

**Battery**

- A side whose own gauge fails and stalls for more than about 1 s can restart the other side's charge limit: that side tops up to the level again, and a hold or a started "Charge to full this time" on it ends ([battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31)).
- Not tested: a hold of an hour or more, the charging case with the limit set, plugging in at a low level, and charging again from below the level minus 5.
- The room left on the work queue's stack is not known. No crash was seen.

**Recovery backup**

- Three restarts inside the last part of a backup refresh leave no recovery backup until the next confirmed update. If three tries have already failed when an update is confirmed, one restart is enough. The same if the glasses write slower than about 50 KB/s.
- After a good refresh, a backup file with a wrong size reads "Backup not complete" until the next confirmed update; a restart doesn't repair it, and the phone can't tell it from a failed refresh.
- The status checks names, sizes and first bytes, not the contents. Only COMPLETE from [tools/flash-dump](../tools/flash-dump/README.md) opens a flash step. "Cannot tell" covers several cases, and the page doesn't say which.

**Flash copy**

- **Make no voice recording, no Lifelog recording and no call while a copy runs.** Nobody has tried it, and neither the phone nor the glasses check for it.
- The copy needs the app in front, the glasses connected and the wire log off. When it stops, the page shows the reason only until the app closes or a new copy starts, so take a screenshot. `manifest.json` in the copy keeps it too, until the next run.
- With two pairs of glasses on one phone, don't switch pairs while a flash copy or an installer reading runs.
- Two parts of a copy can come from different moments, because the glasses go on writing their own files.
- The phone measures how long a copy takes: it reads the first 2 MB, then shows the time for the rest. Two short log transfers suggest 9 to 10 minutes without personal data and 23 to 26 minutes with it, plus the time for reading and pauses. On a slow link it can take hours. (older)
- When the glasses refuse, and the rest of the rules, are in [flash-dump-design.md](../docs/flash-dump-design.md#guard-rails).

**Crash record**

- No device result of a fetch is recorded. What a fetch does there was read in the 1.0.6.11 firmware and seen in the emulator.

**Menu and pages** (all older, from TMG12)

- If the menu's arming check fails (trace event 141), the menu stays unarmed. The carousel does not animate, but the build still advertises and is confirmed, so the fix is a reflash. Event 142 means the menu's canary word was overwritten; the menu then reads as unarmed.
- With event 141 result 4, stock logs a warning at each step and show while the selection is past index 7, and a press there launches nothing.
- The Light line keeps showing the last bucket after the sensor stops.
- The phone status shows the LVGL heap total as not available.
- The first "UI heap" interval after the Sensors page opens can be shorter than a second.
- The Turbo Display page has no top-app check. Behind an app that opens without hiding the menu, the page stays until its deadline (60, 120 or 300 s).

The tuner's limits are in [tuner-design.md](../docs/tuner-design.md#accuracy), those of Apple Reminders in [reminders.md](../docs/reminders.md).

### Way back (C41 + TMG27)

Stock 1.0.7.22 from C41, while Glasses runtime shows "Backup complete" for TMG27 ([OTA.md](OTA.md#going-back)). The way back was run in the emulator, not on the glasses.

### Turning our pages off by hand

The boot guard counts starts that end in a restart within 15 minutes. After three in a row it turns these off, about 30 s after the next start: the dashboard board with its knob control, the notification card's 16 px look and its paging, music from any app with the music page's 16 px rows, and our Do Not Disturb look. RayNeo's own pages take their place. The text size stays Medium.

If one of these misbehaves, you can bring the guard to that point yourself:

1. Unfold the glasses. If you pressed the knob, for example to wake the display, don't touch it for at least one full minute.
2. Hold the knob down once until the glasses restart, about 10 to 20 seconds.
3. Do this four times, each within 15 minutes of a start that reached the home screen. With a dark PIN-locked start, wait about a minute; you don't need to unlock.

**Never press several times before holding: five presses and a hold is the factory reset. Never do it folded.**

It is not permanent. After three starts with the board off, each up for 15 minutes with at least 3 minutes of phone link, everything comes back for one try, at most twice per firmware build. If that start stays up for 15 minutes, it stays on. A restart before that turns it off again.

If the restarts keep coming with each notification, turn notification forwarding off on the phone, or [go back to stock](OTA.md#going-back).

### Build (C41 + TMG27)

1. Set `TURBO_APP1037` in `$TURBO_INPUTS/package.env` to the pinned RayNeo AI 1.0.37.
2. Run the gate with no cache: `bash scripts/turbo-gate.sh --release`.
3. Package: `bash scripts/turbo-package.sh --host 1037-full --wire-log --release c41 <label>`. It writes `TurboIO-local-only.ipa` to `$TURBO_INPUTS/package`, or to the new folder given with `--out`, and installs nothing.

### Firmware notes (C41 + TMG27)

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### Also in TMG27

Live Rewind was part of device check D. The others have no device result of their own.

- **Recorder list guard** (`rec(1)`). Stock 1.0.7.22 can't start when its list of recordings is damaged. TMG27 sets a list that stock refuses aside as `recordings_info.bad` and loads again; the recordings themselves are left alone. This is the guard that the C40 section means by "until TMG27 runs with its guard".
- **Live Rewind and the lock.** Live Rewind doesn't start while the glasses are locked, and locking ends one that is running.
- **Muse and the lock.** Locking ends a running Muse voice turn, and none starts while the glasses are locked. Both rules are in [docs/lock-design.md](../docs/lock-design.md) §6a.
- **Glasses shell** (`src/shell-v1`, caps bit 22). The glasses answer a fixed set of read-only commands from Cuckoo › Settings › Developer › Glasses shell ([addon README](README.md)).
- **Head-motion readout.** Glasses runtime shows whether head motion is on, how the last switch-on was answered, when motion was last seen, and the gap before the last automatic lock. It only reads.

#### Notification cards that are gone from the phone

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

#### The street map without a route

In C41 + TMG27. Known fault (2026-12-21): opened from the glasses, the map does not appear; the tile shows "Start nav on phone", then "No position". So the page and its five-second timeout work, and the phone's map does not arrive. The cause is open. What follows is how it is meant to work.

The Navigation tile opens the waiting page, which asks the phone for the map once, and again on each press. A phone that knows the question answers with a scene marked "no route" (byte 3 of the scene, `src/navigation-runtime-v1/nav_runtime.c`). The page then shows the street map at the right with a ring in place of the arrow, the next intersection with its metres and the street met, and a small sign of the ways on. It has no trip line and no arrival time. After 30 s without the phone it says the data is old, and a press on an old map asks the phone again. The page closes two minutes after it opened or was last pressed. Only the tile brings it back, never the come-back of a route's page. A route that starts takes the page over. Without the phone's map, after five seconds the waiting page says "No position" and "Open RayNeo AI on the phone". Old phones never send the mark, so they see what they always did. Old glasses refuse it with BAD_PACKET before they change anything, which tells the phone.

**Device check** (fails today at its first step). With a phone that has the map: open the Navigation tile with no route running. The street map comes with the next intersection. Leave it for two minutes: it closes and doesn't come back by itself. Open the tile again: it is back. Start a route on the phone: the route takes the page over.

#### Text size and pixel text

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

#### Carried over from earlier firmware

What these do for you is in the [project README](../README.md#what-earlier-releases-added). This is how they work in the tree.

- **Music from any app** (`src/media-v1`). The glasses read the playing song from the iPhone's media service (AMS), on the link that stock's notification client (ANCS) already holds. The module swaps five words of that client's callback table, and only when the guard says on and every stock word it checks matches. A setup step has a 30 s deadline that only marks it overdue; a late answer continues the setup. When the iPhone says that its services changed, the feature pauses and resumes on the handle it has, at least 5 s apart, at most three times on a link without success and 32 times in a start. A search that ends without AMS stops the feature on that link only. A stored switch is ignored. The track and the state go to the phone as TMN1 records; read-only counters answer a TMQ1 request.
- **Commands for the playing app** (`src/media-v1`, TMQ1 op 3). The phone sends play, pause, next or previous, and the glasses write it to the iPhone, one at a time, and report the iPhone's answer. A key on the Music page goes to the phone first, which sends the command back.
- **The Music page** (`src/music-runtime-v1`). The current lyric fits in 24 px on two lines, then on four, then in 16 px on five. The track line is one line, cut with an ellipsis. A row with a character that turbo-px16 lacks draws whole in stock's 16 px font. A command shows its symbol and word for one second.
- **The dashboard board and the boot guard** (`src/board-emu-v2`). The board is drawn over stock's dashboard, which keeps running underneath, and reads stock's dashboard data when stock applies an update. Its layout is built in; the phone can't change it. With the phone's simple mode on, the board stays on top of stock's minimal clock. The guard (`tb_guard.c`) keeps its count in two files on the glasses and starts afresh with every new firmware build.
- **The notification card** (`src/notif-v1`). It draws in turbo-px16, 4,980 characters made by `tools/font16_tables.py` from two explicit lists. The card is 532 px wide with square corners, the text starts under the bell, five body lines have an 18 px pitch, and the app name and the bell are at lens-mid. Suggestion items, flight cards, centred cards and the empty card keep stock's layout. The font is made at the first card after the guard's decision, never at the start. 32 symbols that are full width in the 12 px font, such as “ ” … → ℃, are 8 px wide here.
- **12 px pixel text** (`src/font-v1`). Tables made by `tools/font_tables.py` from Fusion Pixel Font stand in front of stock's 20 px and 24 px default fonts. They have their own bitmap callback, which draws nothing when it gets no buffer: stock asks for glyphs without one to warm a cache when the phone sends teleprompter documents, and that restarted the glasses on TMG21. The teleprompter's document text stays in stock's fonts.
- **Do Not Disturb in our art style** (`src/dnd-v1`). Stock's pages, timers and words stay. The moon, the ring and the 24 px pixel font apply in the languages whose every label our tables hold: en-US, zh-CN, es-ES, fr-FR and it-IT (`tests/dnd_coverage_test.py`). The look is decided once per overlay, when it opens. The design board is [LensDnd](../docs/design-system/screens/LensDnd.dc.html).
- **The lock, the battery pages, the charge limit and the flash copy** have their own pages: [lock-design.md](../docs/lock-design.md), [battery-design.md](../docs/battery-design.md) and [flash-dump-design.md](../docs/flash-dump-design.md).
- **The backup refresh** (`src/recovery-v1`). After a confirmed update the glasses renew the recovery backup from that update's own files, in a background task; new updates are refused while it runs. It runs again at an ordinary start if the last try did not finish, three times at most. Then it stops until the next confirmed update, and the kept copies of the update's files are deleted at the next start. Before it touches the old backup it stops if the new files would not fit or would probably take longer than 180 s; afterwards the limit is 360 s. "Verified" means that the files were checked by hash when they were written and are still there with the right sizes.
- **The spare Bluetooth file is not in TMG27.** `src/btc-fallback-v1` belongs to firmware on 1.0.6.11 and is not in `build-inputs.json` for 1.0.7.22. Its status bit 18 stays in [status-bits.json](../firmware/status-bits.json): TMG26 sends it, and the number is never used again.

#### Fonts and their licenses

The firmware's glyph tables are source in the tree at the release tag. No separate font file is published.

- **turbo-px12**, made from Fusion Pixel Font 12px Mono, and **turbo-px16**, made from GNU Unifont 18.0.02. Both are under the SIL Open Font License 1.1. The license texts are in `firmware/src/font-v1/LICENSES/`, and what was changed is in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).

<a id="c40-the-recorder-and-stock-flasher"></a>

## Earlier release: C40, the recorder and stock flasher

Released on the owner's instruction of 2026-12-18: "go ahead and release C40". The tag `app/c40` is on the build commit `afabdb82`.

On 2026-12-18 the owner installed C40 (`-wirelog-3`) over RayNeo AI and flashed stock Strix OS 1.0.7.22 from it. The glasses now run stock 1.0.7.22. What the logs show is under the [device check](#device-check-c40).

There is no firmware of ours with this release, so there is no new `fw/tmgN` tag. The glasses ran TMG26 before it and run stock 1.0.7.22 after it. (TMG26 was flashed by the owner on 2026-12-16 and released the same day; its tag is `fw/tmg26`.)

C40 is RayNeo AI 1.0.37 with the Cuckoo OS transfer protection, the flash wizard and the wire log. It does two things: it flashes stock Strix OS 1.0.7.22, and it records how the stock app and stock glasses talk. All other Cuckoo OS functions are off, and C40 sends nothing to the glasses by itself.

**Compared with C39:**

- RayNeo AI 1.0.37 (557) instead of 1.0.21 (1).
- One package, stock 1.0.7.22, instead of TMG26 and stock 1.0.6.11. **C40 can't flash TMG26 or any other 1.0.6.11 build.**
- Four pages: Glasses firmware, Language, Wire log, Glasses runtime (status only; it asks only on a tap). Groups `research-catalog` and `research-catalog-wire`, PASS in the release gate on the final commit.
- Voice, AI, to-do, captions, navigation, music, board, lock, charge limit and battery are off. **C40 can't unlock the glasses.**
- The wizard stops on an app version it doesn't know, on an update request it doesn't recognise, and on foreign firmware in RayNeo's folder. Groups `ios1037-host`, `ios1037-download-guard`, `ios1037-full-guard`, `ios1037-full-edge`, `ota-host-1037`, `feed`, `feed-restart`, `wizard` and `phone-ota-gate`, PASS in the release gate on the final commit; the guard groups give the same refusal in five flag sets, equal to the pin. Stops taken out: `81-c40-fix-breaks` (15 of 15 breaks of the installer check caught, commit `b7f664aa`) and `83-c40-fix-target-break` (4 of 4 breaks of the target version caught, commit `16c4007f`), both PASS on commits on the way to the final one. A removal test for each of the three named stops: none found that names them one by one.
- The wire log hides the app certificate and says only whether it was answered. Groups `wire-log`, `feed-wirelog` and `folder-note-wirelog`, PASS in the release gate on the final commit.
- Firmware pieces are logged as a checksum, not as bytes. Group `wire-log`, PASS in the release gate on the final commit.
- Each recorded call is marked "rayneo", "cuckoo" or "unknown". A call without a reply block is "unknown". The wire log page shows how many calls C40 made itself. Group `features-off-origin`, PASS in the release gate on the final commit.
- **On RayNeo AI 1.0.37, Authorize no longer starts the music player or a diagnostics file** (`c40(8a)`, commit `b5b42f8dc63f561469d5cedfaf7f9c57057f6e81`). It still refuses while a Glasses runtime read is running. Group `features-off-authorize`, PASS in the release gate on the final commit.
- **The wire log also masks names written with a space,** such as "serial number" and "API key" (`c40(8b)`, commit `263d7e92eb0d3f2d7661f133f9571b6a89d9b99e`). The limit stands under Known limits. Group `wire-log`, PASS in the release gate on the final commit.
- **The floating Cuckoo button has its own window** above RayNeo's content, never key, and hides only over a RayNeo alert, with Cuckoo open or without a host window (`c40(9)`, commit `083d9999284e2d582d8b139adef11e13a49bc766`, and `c40(10)`, commit `afabdb8240cffaaff2375229420fa1088ab60e07`). With the earlier build the button was missing on the owner's phone (2026-12-18 09:06). Groups `hometab` and `features-off-origin`, PASS in the release gate on the final commit.

### Files (C40)

| | |
|---|---|
| Phone build | C40: RayNeo AI 1.0.37 (557), full host (`--host 1037-full`), profile `ios1037`, `com.rayneo.venus.pub` |
| Source IPA | SHA-256 `20cc18914be5948bc6e617872589bcc420359fda4119b4807250c99f7486faa5` |
| Runner | image ID `539482CD-EB3C-3A17-B4F2-620F527DF8A0`, SHA-256 `c14b1c5e830009b65f8242da40b39eb99f8aaf067cd4abb1534d8dac562677b5` |
| `App`, before the two update addresses are changed | SHA-256 `cd750c209a96628bbc4cadf5cc8914dfc06c2c2568a450bb27eee68aadb2c0b7` |
| `App`, after | expected SHA-256 `ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a`; the package's `report.json` gives `routePatchedSHA256` `ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a` and `postSigningRouteVerified` true |
| Package | stock 1.0.7.22, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| ZIPs in the finished app | exactly one, `Payload/Runner.app/TurboStockFirmware.zip`, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b`, no TMG. Read out of the signed IPA by `09-c40-package-3` |
| C40 IPA with wire log (`--wire-log`) | `TurboIO-local-only.ipa`, 466,915,602 bytes, SHA-256 `45de29a398760a2d10f80ed50ea14c37eb3121b9e3565fcc9e86cedad0d60a59`, label `c40-stock10722-wirelog-3`, folder `signed-20261218-1019-c40-stock10722-wirelog-3`. Package status `SIGNED_NOT_DEVICE_ACCEPTED`, signature verified, private bootstrap not included |
| Addon in the IPA | `TurboIOPrivateAddon.dylib`, SHA-256 `c2d6bfe7dc27f4eee42b5a903f8145a8abb6aaff0e0e688c23a0bcbaadbf4c7f`, read back out of the IPA by `09-c40-package-3`. It carries the commit `afabdb8240cf`, the line "ota release=c40; firmware=STOCK-1.0.7.22", and the wire log symbols (`TIOWireLogStart`, `TIOWireLogMaybeAutoStart`, `TIOWireLogUIInstall`, `TIOInstallWireLogHook`) |
| Flash build, switches | `TIO_MAPKIT_ENABLED=1`, `TIO_IMAGE_RX_LAB=1`, `TIO_IMAGE_RX_WIDE=1`, `TIO_DISPLAY_PHONE=1`, `TIO_DISPLAY_FLASH=1`, `TIO_OTA_FLASH_ENABLED=1`, `TIO_CLASSIC_BINDINGS=1`, `TIO_WIRE_LOG=1`, `TIO_RELEASE=c40`, from this package's own `addon-flags.txt` (`package-logs/20261218-1018-c40-stock10722-wirelog-3.kRM7OR/`, SHA-256 `2825be8e4a3c3177eb321e4a80933d44a707ac7a7db83211ae7b770303590be9`). Addon check (`addon-check.log` there, SHA-256 `07efbf48fb1491a58485e4434c5d0cff7ec6a37e8e34c5d47bf29c071de8c56d`): release c40, firmware STOCK-1.0.7.22 `2f040d67…`, accepts Strix OS 1.0.6.11, target Strix OS 1.0.7.22. Toolchain (`toolchain.txt`, SHA-256 `b095cb279274508cc906e2a919a2c2445cc8da35e80a0c6b84cddb549acc06ac`): Xcode 27.2, build 27B52, iphoneos SDK 24B8118. The gate's firmware toolchain image: `turboio-firmware-toolchain:llvm-23.1.6-aa5db5858bf7` |
| Build commit | `afabdb8240cffaaff2375229420fa1088ab60e07`, tree `1f411d6e043e05af5a082d0bb6f2a13e4640d45a`, the tag `app/c40` is on it. Packaging job `09-c40-package-3` (PASS, 2026-12-18 10:19:55) on this commit; release gate `09-c40-release-gate-3` (PASS, 10:18:02) on this commit and tree |
| Glasses it accepts | **1.0.6.11 only.** Glasses on 1.0.7.22 are refused (`c40` entry of `releases.json` at commit `afabdb8240cffaaff2375229420fa1088ab60e07`) |

Its pins are the `c40` entry of `releases.json` and `firmware-pins-c40.json`, both at commit `afabdb8240cffaaff2375229420fa1088ab60e07` (unchanged since `263d7e92`). The release rule allows one new shape, "stock 1.0.7.22 alone, on app 1.0.37". Groups `release-host` (every pairing of host and release, and a release with no list or a wrong one) and `pins`, PASS in the release gate on the final commit. The places agree (releases.json, FirmwarePins.h, firmware-pins-c40.json, ReleasePolicy.h, the stock-only tests, stock1722_pins.py, phone_pins): independent review, `c40-work/features-gate-review/REPORT-2.md`, question 1, read at `5e4ebb1d`. The before-and-after table: not found among the finished jobs.

**Where the stock ZIP comes from:** the owner supplied it on 2026-12-07. Its file list and all its files fit together. Whether it is identical to what RayNeo served can't be shown.

### What was checked (C40)

| Check | Result |
|---|---|
| Release gate: date, commit, stages, anything skipped | On `afabdb8240cffaaff2375229420fa1088ab60e07`, tree `1f411d6e043e05af5a082d0bb6f2a13e4640d45a`: `09-c40-release-gate-3`, PASS, 2026-12-18 10:18:02, 3,240 s. All 18 stages passed: private, build, symbols, pins, toolchain, cache, fw-rebase, source-audit, package-test, host1021, fw-reproduce, host1037, fw-layout, fw-build, fw-tree-pin, fw-audit, test, preview. None skipped, no cache. Run with `TURBO_APP1037` set to the pinned 1.0.37. host1037 built C40's addon with the wire log and stopped before signing. The gate notes 10 open marks in the texts, not a reason to stop |
| Transfer protection on both apps, 1.0.21 and 1.0.37; the fixed 1.0.21 results unchanged | Groups `ios1021-host`, `ios1021-full-guard`, `ios1021-full-edge`, `ios1021-download-guard` and the same four for 1.0.37: PASS in the release gate on the final commit. Each gives the same refusal in five flag sets, equal to the pin |
| Recorded flash sequence replayed with the 1.0.7.22 files, and with one wrong byte, version, list, device, mode, and no authorization | `flash-sequence-1037`: PASS in the release gate on the final commit (the group covers "replay, 11 mutations, and the hook protection in a flash and a non-flash build"); the same for `flash` and `archive`. A wrong target version: `83-c40-fix-target-break`, 4 of 4 caught, on `16c4007f`. Whether the 11 mutations are exactly the six cases named here was not checked |
| Local server: 1.0.37 requests inside and outside the window, and malformed ones | `ota-host-1037`, `feed`, `feed-wirelog` and `feed-restart`: PASS in the release gate on the final commit |
| RayNeo's folder: a 1.0.8 folder, a 1.0.8 ZIP under our name, a link, an extra file, a changed byte | `archive` and `wizard` (with C40's release, the archive group checks the folder too), `folder-note-wirelog`, `download-only-safety`: PASS in the release gate on the final commit. Which case each group covers was not checked one by one |
| No call of our own: without starters, with TMG26's music messages, and the list of all senders | `features-off-senders`, `features-off-reactions`, `features-off-hook`, `features-off-runtime`, `features-off-installer`, `features-off-origin`, `features-off-authorize`, `media-feed-log`: PASS in the release gate on the final commit |
| Marked, unmarked and unknown 1.0.37 builds: only the marked one can flash | `ios1037-host`, `ios1037-full-guard`, `release-host`: PASS in the release gate on the final commit |
| Package built twice, with the same contents | No second build of C40's final package was made. The firmware side: gate stage fw-reproduce passed (TMG25 from its tag, `aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7`); and `78-c40-final-rebuild` built TMG26 `ba125d71…` byte for byte from C40's tree at `9a036bb8` |
| Emulator: stock 1.0.7.22 connects to an emulated phone without a certificate | `12-step8-link` (in `failed/` with FAIL for one fault line; re-judged PASS in its `result-rejudged.txt`: login, questions, time, setting and notification) and `12-step8-t2a` (PASS, one whole update, with a test image in place of TMG27). The manager closed this check (plan check 16) on 2026-12-15. Not shown: the real app and radio link |
| Emulator: whole update, fallback, broken-off transfer and second try, with **TMG26** as the old firmware | With TMG26 `ba125d71…` and stock `2f040d67…`, all PASS: `12-step8-r1x2` (whole update, 80 %, not charging, 2026-12-16 02:24), `12-step8-f1` (fallback after a cut first start, 03:00), `12-step8-f1a` (the same update again after the fallback, 04:07), `12-step8-t3bb` (the way on from installer copy B, 04:39), `12-step8-f3r5` (with user files and a right list of recordings, 04:52; its first try `12-step8-f3r4` FAILED on our made-up list), `12-step8-f5` (the lost resource word: 28 starts in 177 s, the expected result). A broken-off transfer with TMG26 as the old firmware, then a second whole one, both at 80 % and not charging: `12-step8-f6a` (PASS, 2026-12-16 18:18; the link was lost after 6,683,916 of 18,598,632 bytes, nothing was installed, TMG26 kept running and started with Bluetooth after a restart) and `12-step8-f6b` (PASS, 18:47; from there all of stock 1.0.7.22 was sent again, installed and confirmed; the backup still holds TMG26, 7 of 7 files). The earlier broken-off runs `12-step8-t4a2`, `t4b`, `t4c` went to running 1.0.7.22 with a test image. Step 6 from resource area B (run 2) isn't needed: the owner's area tool found area A in use, NOR word at `0x188044` `0xffffffff`, RESULT: RIGHT, both areas holding TMG26's `bt_controller.bin` `dd935af2…` (`flash-copies/20261216-check_resource.txt`, SHA-256 `7e99a49749256ed5696b694b2edcf3fb89901e2621e5ae4ca96d1ceb5057b8fa`) |
| Emulator: how stock 1.0.7.22 takes the status question's file (before step 7) | Plan check 14, done: `31-lane-g-c41-e1` (re-judged) and `32-lane-g-c41-e1b` (LOOK). Stock took the file and ended it within 0.1 s, three times out of three, without an answer, and kept working |
| Independent review of the flash gate | c40-gate-reader: `REPORT.md` on c40(4f), commit `16c9e0f7` (four conditions, below); `REPORT-2.md` on `5e09cdce`/`cf820dc0`, then `5e4ebb1d`, then `9a036bb8` (no blocking finding). Open: N1, N2, N3 (low, under Known limits). The reviewer compiled and ran nothing. **The commits after it:** `c40-review-9a036bb8-6dc401c2/REVIEW.md` covers `9a036bb8..6dc401c2` and what runs on 1.0.37 with our features off: nothing blocking, 2 findings to fix, 8 notes. The two were fixed by `c40(8a)` and `c40(8b)`; `FIXCHECK-8a8b.md` there covers `6dc401c2..263d7e92eb0d3f2d7661f133f9571b6a89d9b99e`: PASS on all six questions. Both by reading, with a small probe of the wire log's patterns; neither ran a project test. **The floating button's window** (`c40(9)` + `c40(10)`, `263d7e92..afabdb82`): an independent review by reading found nothing blocking for C40 on 1.0.37; one should-fix for 1.0.21 and the nits go to C41 (`c40-fix-entry-20261218/C41-CARRYOVER.md`) |
| Preview pictures of the changed pages | Job `92-c40-previews` on commit `6dc401c2`: 96 pictures, and 16 made by hand with the wire log built in. c40-features looked at all 96 and at 11 of the 16. The red REC mark is in none of them. The commits after `6dc401c2` change no page text; the gate's own preview stage passed on the final commit. The floating button can't be shown in the preview: the addon starts only inside RayNeo's app |

Everything in this table ran on a computer. What the phone and the glasses showed is under the [device check](#device-check-c40).

### Known limits (C40)

- **RayNeo's app certificate.** On each C40 start in the cleaned logs (2026-12-18 at 09:07, 10:11, 18:25 and 18:42 PST), RayNeo AI handed its certificate to its connection library and got an answer within 10 ms. The cleaned logs don't keep the one-word answer, and what RayNeo's servers made of the certificate is not shown. With the re-signed app the glasses connected without a new pairing. RayNeo AI's update checks were answered by C40's local source, on 1.0.6.11 and on 1.0.7.22, with an offer only inside the download window.
- **The flash to 1.0.7.22 is one-way.** A way back to 1.0.6.11 has never been tried. The owner's glasses run 1.0.7.22 since 2026-12-18.
- **Step 6 is done:** the owner flashed stock 1.0.7.22 from C40 on 2026-12-18. The new firmware can't start if its list of recordings is damaged, so the rule stays: from step 6 until TMG27 runs with its guard, no recording of any kind on the glasses and no transfer or delete of recordings.
- Nothing of ours can stop RayNeo's App Store app from updating the glasses to 1.0.8.
- The wire log keeps the content of messages, notifications, captions and questions. Share it only after cleaning.
- **The wire log doesn't mask every name.** A name with three or more words after a dot, such as `token.a.b.c=`, isn't masked. Logs are read only after cleaning.
- If the app is stopped, about the last 2 seconds of the log are lost. (Read from code.)
- Glasses runtime sends a small file to ask the glasses. Stock glasses aren't expected to answer. In the emulator stock 1.0.7.22 took the file and ended it within 0.1 s, three times out of three, without an answer, and kept working (`31-lane-g-c41-e1`, `32-lane-g-c41-e1b`). Step 7 keeps Glasses runtime closed all the same.
- Push messages, Sign in with Apple and Health don't work in our build. Not checked on the device: step 5 wasn't run as written.
- **A false stop on RayNeo's own old downloads.** RayNeo keeps firmware it downloaded itself in its download folder as `thirdapk_<md5>.zip`. C40 knows older versions only by their `Strix_OS_<version>` names, so on 2026-12-18 it stopped on two such files, stock 1.0.6.11 (9,472,935 bytes) and stock 1.0.5.12 (8,769,953 bytes), as files that don't belong to the release. Nothing was flashed. The owner backed both up and removed them; after that the folder had 0 unexpected files. C41 is to recognise these files by their hash.
- **Glasses that already run 1.0.7.22:** the page says "There is nothing to install.", but the card still shows "Ready to continue" and **Continue** stays active. It only opens the download step. **Authorize install** stays off, so nothing can be installed. Planned for C41.
- **In Chinese,** the rows "Glasses version read" and "Downloaded package" on the Install step end in "…", because the name of the package is long. The check marks are right. Planned for C41.
- **On a screen 320 points wide (Display Zoom) with the largest text size,** the top of the row "Read installer mark" and the end of its text can be cut. Choose a smaller text size before the flash if you use both settings. Planned for C41.
- **The update messages are recorded from 1.0.21 only** (review, finding 2). After the start, a message from 1.0.37 in a form we don't expect ends the transfer, and it can't be undone in that session. No sign that 1.0.37 does this.
- **Health values can reach the log** inside RayNeo's `health_update` message to the glasses (review, N1). The guide asks for RayNeo's Health widgets off while the log records.
- **A start can slip in just after the connection changed** (review, N2, low): the link counter is compared after stage 1 is set. Fix planned for C41.
- `docs/flash-dump-design.md:94` still says that glasses on 1.0.7.22 "are not asked" (review, N3). That rule is gone.
- **The REC mark has no test.** It was seen only in 8 simulator pictures made by hand. The recorder can report success when only one of its two hooks connects, so REC, and even a rising count, could hide a missing part. The owner's count check before the flash stays.

### Device check (C40)

The owner went on to step 6 before we had read the step-5 log, so step 5 wasn't run as written. The rows below come from the cleaned wire logs, from C40's gate file read from the phone (written 2026-12-18 18:54:19) and from the floating button's diagnostics file. Times are PST.

| Step | Result |
|---|---|
| Install | C40 `-wirelog-3` (IPA `45de29a3…`) installed by the owner over RayNeo AI on 2026-12-18 at 18:18. `-wirelog-2` had been on the phone since 09:06; its floating button was missing |
| The floating button | Shown: its diagnostics file (2026-12-18 18:35) says host found, `state=shown` |
| 5: login, connection without pairing | Not done as a step. Login: not shown. On every C40 start in the logs the glasses connected as bonded glasses, without a new pairing |
| 5: no offer with the window closed; "Stock 1.0.7.22" inside it | With the window closed, every update check had no offer (`-wirelog-2` at 09:07, `-wirelog-3` at 18:25, and the flash launch until 18:43:10). Inside the window, at 18:43:13, the local source offered "Stock 1.0.7.22" (MD5 `2669f939…`, 10,720,077 bytes) and served it at 18:43:21 |
| 5: the downloaded files match | Not done in step 5. In step 6 RayNeo's folder had 0 unexpected files before the download (18:43:06) and after it (18:43:25), and the gate validated all 372 of RayNeo's transfer frames (18,598,632 bytes) and refused none |
| 5: the app's certificate | Not done as a step. What the logs show is under [Known limits](#known-limits-c40) |
| 5: log 1 has 0 "cuckoo" records, and every "unknown" one is explained | Not done as written. The logs of `-wirelog-2` (09:07 and 10:11) and of `-wirelog-3` before the flash (18:25) have 0 "cuckoo" and 0 "unknown" calls. The flash log has 14 "cuckoo" calls, one file (the status question it starts with) and 13 messages, all from 18:43:26 to 18:43:31: the installer-mark read. Every other call is "rayneo" |
| 5: the counter reads 0, then 1 after one status question | Not done: the owner went on to step 6 |
| 5: RayNeo's download folder | At 18:26 C40 stopped on two of RayNeo's own old downloads (see [Known limits](#known-limits-c40)). The owner removed them at 18:42:48; after that, 0 unexpected files |
| 6: the flash; time from restart to reconnect | Flashed by the owner, from a launch at 18:42:58. The gate read the glasses' version and installer mark (`versionMatched`, `installerCheck`), was authorized, and refused nothing: no stops, no failure, Auto Update off. RayNeo's transfer frames ran from 18:43:37 to 18:47:58. The link was lost at about 18:48:19 and was back at about 18:49:11, about 52 s later. From 18:49:52 RayNeo reports the glasses' version as `01.00.07.0022` and offers no update |
| 6: the installer's signs in the log (changed file list, resource note) | Not read: the cleaned flash log was read for the times, the versions, the folder and the calls of our own |
| 7: the recording is complete | Not run |

### Way back (C40)

None of these has been tried on a device.

- **Before the flash, C40 misbehaves:** a corrected C40 over it. Only if we say so: C39 over it, never C38. Whether that needs a new login and pairing was not decided; after the flash it no longer applies.
- **The flash fails at its first start:** the glasses should return to TMG26. Don't flash again until we have read the log. (On 2026-12-18 the first start worked.)
- **After the flash:** no way back to 1.0.6.11, and none to C39. A corrected C40 is the way out.
- **C41 + TMG27** is the next release, not a way back.


### Build (C40)

1. Set `TURBO_APP1037` in `$TURBO_INPUTS/package.env` to the pinned RayNeo AI 1.0.37.
2. Run the gate with no cache: `bash scripts/turbo-gate.sh --release`.
3. Package: `bash scripts/turbo-package.sh --host 1037-full --wire-log --release c40 <label>`. It writes `TurboIO-local-only.ipa` to a new directory and installs nothing.

This tree builds C40 with `--release c40` (and C39 + TMG26 with `--release c39`).

### Flash (C40)

Follow [OTA.md](OTA.md): "Flash", then "After the flash". If the phone refuses, read "If the gate refuses, or the transfer stops".

### Conditions before packaging and release (C40)

From the independent review of c40(4f) (c40-work/features-gate-review/REPORT.md), all four accepted by the manager on 2026-12-15. All four are closed.

| # | Condition | Who checks it | State |
|---|---|---|---|
| 1 | The release with stock 1.0.7.22 alone, the packager row for 1.0.37 and the pins are in place and reviewed before any package is built | the second reader, orchestrator-2 | Done. `REPORT-2.md` (c40-gate-reader, 2026-12-15, up to `9a036bb8`) finds that the places agree and that no check got weaker; the commits from there to the final one change neither the pins nor the release list (`git diff --stat`). `release-host` and `pins` in the PASS in the release gate on the final commit |
| 2 | The finished addon and IPA hold exactly one package, STOCK-1.0.7.22, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b`, read out of the finished IPA | the packaging job, orchestrator-2 | Done: `09-c40-package-2`, PASS 2026-12-16 21:07:44, read one ZIP, `TurboStockFirmware.zip`, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b`, out of the signed IPA; again by `09-c40-package-3` (PASS 2026-12-18 10:19:55) for the released package |
| 3 | The release gate ran with `TURBO_APP1037` set, so against the real 1.0.37 app; for a release with host 1037-full the gate fails without it (c40(4j)) | the gate, orchestrator-2 | Done: `09-c40-release-gate-2`, "TURBO_APP1037 is the pinned 1.0.37 with its frameworks"; again in `09-c40-release-gate-3` on the build commit |
| 4 | Step 5 showed the 1.0.37 messages that can be seen without flashing: an ordinary version read with its outer form, device ID and reply | the owner's step 5, read by the manager | Closed by the step-6 evidence, not by step 5 (the owner went to step 6 before our step-5 read): the gate read the glasses' version and installer mark through 1.0.37's own update messages (versionMatched, installerCheck), validated all 372 of RayNeo's transfer frames and refused none (C40's preparation-status.json from the phone, 2026-12-18 18:54:19). |

## Earlier releases

Each release has annotated tags: `app/cN` for the phone build, `fw/tmgN` for the firmware. The tag message gives the build commit, the hashes, the device status and the known issues of that release. The current pair is on top.

The full records (what was new, the checks, the device checks, the ways back) are in git. C39 + TMG26 down to C29 are in `git show 2cf3edb4:ios-addon/RELEASE.md`. The same file at a later tag has the older ones: C28 and C27 at `app/c31`, C26 at `app/c28`, C24 at `app/c26`, C21 at `app/c24`. For C20 and older there is the tag message. Their flash steps are in the git history of [OTA.md](OTA.md).

| Phone | RayNeo AI | Firmware | Stock base | Date | Tags | ZIP SHA-256 | IPA SHA-256 |
|---|---|---|---|---|---|---|---|
| C41 | 1.0.37 (557) | TMG27, stock 1.0.7.22 | 1.0.7.22 | 2026-12-19 | `app/c41`, `fw/tmg27` | `2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602` | `6755c1090fb803ed893daad2044c69048f32b9fa7450e84a7cf5ff46acad6146` |
| C40 | 1.0.37 (557) | stock 1.0.7.22 only | 1.0.7.22 | 2026-12-18 | `app/c40` | `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` | `45de29a398760a2d10f80ed50ea14c37eb3121b9e3565fcc9e86cedad0d60a59` |
| C39 | 1.0.21 (1) | TMG26, stock 1.0.6.11 | 1.0.6.11 | 2026-12-16 | `app/c39`, `fw/tmg26` | `ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650` | `3ea3a5002f09e7b1221ce96302f11a975b465269dd73d48eadbb0157e1d64d96` |
| C38 | 1.0.21 (1) | TMG25, stock 1.0.6.11 | 1.0.6.11 | 2026-12-15 | `app/c38`, `fw/tmg25` | `aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7` | `4a7bfb1591467fb087efca51ec38bae9f09813b46c9e7ed56873c08826b7c1e2` |
| C37 | 1.0.21 (1) | TMG24, stock 1.0.6.11 | 1.0.6.11 | 2026-12-14 | `app/c37`, `fw/tmg24` | `60e9205f03e95b2bcd2c0cb2d21a85a5b9c3560577e5a79823d0d8c0bff16e9e` | `88ff90d26903fa095b6884dcace9a0ce6c82b5e33359899b05872c0de85a302c` |
| C36 | 1.0.21 (1) | TMG23, stock 1.0.6.11 | 1.0.6.11 | 2026-12-08 | `app/c36`, `fw/tmg23` | `d9f53170a2122780e94c66e5674bc28eb043a4c207c44f2c977ce89207040c12` | `c08279b14a58c7c8ea2f082992d4622843f51c1241e53074fc549e1a2bfe4773` |
| C35 | 1.0.21 (1) | TMG22, stock 1.0.6.11 | 1.0.6.11 | 2026-12-04 | `app/c35`, `fw/tmg22` | `f83c642b12bbd2a24e5fb26c24a253e65b72cd47e2c0d6a8a08225a5b8f6fe4d` | `8f81a0667dd58977373051d7c2d60392a39b7038e97d3b1f840aa78cc6cce04d`<br>`5a107fbfb688bd368ef138c47bcbe4cf63c5aacfe1738fe47616a0a510d2e946` (no wire log) |
| C34 | 1.0.21 (1) | TMG22, stock 1.0.6.11 | 1.0.6.11 | 2026-12-04 | `app/c34`, `fw/tmg22` | `f83c642b12bbd2a24e5fb26c24a253e65b72cd47e2c0d6a8a08225a5b8f6fe4d` | `3850efa812063a4b07c641af367f2b9c04b47f7c201bb7b12b464c536ca799e1`<br>`f718613bd427cc81fa63f1dca608e8f5827d9cf2524871d1f0ccc35318430df3` (no wire log) |
| C31 | 1.0.21 (1) | TMG20, stock 1.0.6.11 | 1.0.6.11 | 2026-12-03 | `app/c31`, `fw/tmg20` | `b014bcc37968a371f1837564d2ec21408258f0ed5f6e2327921b0d0d9500db2b` | `423a9aead4595c4afbf6c045cd1f16fc0c8980e6e08b33706962e6e796bb2fb6`<br>`c28adfe5ab98de667333976858205d5b10569ff60e093d1c21a505c15f45c7f6` (no wire log) |
| C28 | 1.0.21 (1) | TMG19, stock 1.0.6.11 | 1.0.6.11 | 2026-12-01 | `app/c28`, `fw/tmg19` | `10da1fda85e73218092d8f4c6372e319ee2c7551f9d321cfb45f52d9a4fa3ddc` | `f7c1cdafc791817f6487cc4b3982a200ca4ea6f1f391c7b6ef2aa98acd6d77b7`<br>`2507c0c54fed495997a45d95d98e30922ef88a023cba10a77c1267452d19fc8d` (no wire log) |
| C27 | 1.0.21 (1) | TMG18, stock 1.0.6.11 | 1.0.6.11 | 2026-11-28 | `app/c27`, `fw/tmg18` | `8a2e681b18a0a491758c14ca023a1e9583b6796b06fcc1f9698c8d04c8a037d5` | `b28d99c25e46aafb3684076ba411b58331696347c697b12ef2accab722f77878`<br>`6b7e3d0570b0b88e796d752decd97338479e24fb5eaeb736a38f7036b01276fc` (no wire log) |
| C26 | 1.0.21 (1) | TMG17, stock 1.0.6.11 | 1.0.6.11 | 2026-11-26 | `app/c26`, `fw/tmg17` | `dab9cdbde8b5a29eb0f481b062ed3f82af4b56941eac8438d212dee3ffabae01` | `3242ef6848790dd8e084e27f4a0fc2d510f3b48bb7ca3d373a1744cb9bdccff7`<br>`a6c43dcd5a1a57e7bcef0fb27d70fb56ced5a2e6f0aa84806b7389a1582caff9` (no wire log) |
| C24 | 1.0.21 (1) | TMG15, stock 1.0.6.11 | 1.0.6.11 | 2026-11-23 | `app/c24`, `fw/tmg15` | `206d19f1bfb4b97f37826ed18c288c975e17ca83a066ad7d00a275c1be697d49` | `86276fa1035e41a65af527929d35be4181c18dd66f040466df7e75195a766700` |
| C21 | 1.0.21 (1) | TMG12, stock 1.0.6.11 | 1.0.6.11 | 2026-11-16 | `app/c21`, `fw/tmg12` | `3abc73ffff78d890a49a0c148c64eef6a8577458bb0d759fca1b032bc031e373` | `1de8dc24a62890def3ec03e3dd5cdb1c5f3401fec019d0dc31b7c31e9a1190b2` |
| C20 | 1.0.21 (1) | TMG12 | 1.0.6.11 | 2026-11-15 | `app/c20`, `fw/tmg12` | `3abc73ffff78d890a49a0c148c64eef6a8577458bb0d759fca1b032bc031e373` | `e3635b73a811c760efd98722188ce6f04f166a42826f564771bb31d027e8eb09` |
| C18 | 1.0.11 (259) | TMG11 | 1.0.5.12 | 2026-11-12 | `app/c18`, `fw/tmg11` | `edb73a6458b80e57e9bdcb0c1cd068c040b945702c1f096be4b187013cf334e1` | `056c3435334e747c8832e90c59ebe1e805724a2c94edd3c8ca846db351508796` |
| C17 | 1.0.11 (259) | TMG9 (way back from TMG10) | 1.0.5.5 | — | none | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | — |
| C16 | 1.0.11 (259) | TMG10 | 1.0.5.12 | 2026-11-10 | `app/c16`, `fw/tmg10` | `4a5973636329e8863a8ab7aaea4050a35d964916c3b125f63242b384e018cb6c` | `d2b9a2802d3b5ebed67fca8c2609d71224cad1e35f1e38ce1b7c9843af40b784` |
| C14, C15 | 1.0.7 (230), 1.0.11 (259) | TMG9 | 1.0.5.5 | — | none | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | — |
| C13 | 1.0.7 (230) | TMG9 | 1.0.5.5 | 2026-11-08 | `app/c13`, `fw/tmg9` | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | `bd906e19f0bf56b7d218906ecfff63afd48169519e1319d6ce0a24f72ccdcc42` |
| C12 | 1.0.7 (230) | TMG8 | 1.0.5.5 | 2026-10-30 | `app/c12`, `fw/tmg8` | `effb10b86ef7064c02512b3f3671284ea40de6349c556383eacf70f09791fbd6` | `34b4459b91dc84f6d7c40d9a7da83478b93a911058d2daa683cade08ce451e48` |
| C11 | 1.0.7 (230) | TMG7 (never flashed) | 1.0.5.5 | 2026-10-30 | `app/c11`, `fw/tmg7` | `6b06d0dd3124ac1f86c91e0879908f9bfe129a2051cf0b619d5b0b664bc3c0aa` | `f145afb6fee4a6d4acd00895199007dc5439465f69a5942140745ce292563a33` |
| C10 | — | TMG6 | 1.0.5.5 | 2026-10-30 | `fw/tmg6` | `a134c0f9d8550cdd5b53559e4857e27ca92ec8b168543d2c357cbc1e3fbe4d6e` | `9982091ba342c47afdfb415f4c24586b6058de394e7ec19acba47bb415aa5d22` |
| C9 | — | TMG5 | 1.0.5.5 | 2026-10-30 | `fw/tmg5` | `6705bf4d164178943018d55ac882cf796bbc255f186d0be509ecb2f798ede0ef` | `bfd87c4326e78fd2205dad5fa3979e1e8d860af7e2d4172c725a1f985693f473` |
| C8 | — | TMG4 | 1.0.5.5 | 2026-10-30 | `fw/tmg4` | `aa387b37ece2092d50721bcc3409984f7bd0d650aad4b7b249aceba515161126` | `cd4d255fa034fbb4feec7cea2eb262f595580be1cc50864992cddca732b00c54` |
| C6, C7 | — | TMG3 (not flashed on its own) | 1.0.5.5 | 2026-10-30 | `fw/tmg3` | `45595fe26086aaeb64e4eaa1243d09f2a7ec8388d52661d34a0c439bbd6de274` | `9f47e6bc627a945e834267c492e7dacc740b9b85f8a23b4fd77550e564b398e0` (C6)<br>`a9ded291231c32d349ee53bf0850b439af72c9b3a7f2faa93c8680cd8c768e3a` (the final "WP8" build; the tag gives no hash for C7) |
| C1 to C5 | — | TMG2 | 1.0.5.5 | 2026-10-30 | `fw/tmg2` | `6ae710233feec65e23816f4c89e75584de5f1abdde1f0aa8d74c4a3535ca8473` | `85b567d32bb2c1290384318b440f5c3bfe751f266b2de9418802270a2d2e292e` (C5) |

- The date is the tag's. TMG2 to TMG8 were tagged later than they were built. C14, C15 and C17 have no tag. For C40 the ZIP is RayNeo's stock 1.0.7.22.
- The IPA is the build with the wire log, unless the line says otherwise; for C18 and older the tag doesn't say. No IPA is published.
- C21 to C39 also carry stock Strix OS 1.0.6.11: 9,447,267 bytes, SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e`.
- **A phone build flashes only the packages it carries.** To put an older firmware back, install its phone build over the app first, then flash from it. A phone build older than the firmware can refuse its status: C29 and older with TMG20, C36 and older with TMG24, C38 and older with TMG26, C40 and older with TMG27.
- All of this is for glasses on the stock base in the table. No way back from 1.0.7.22 to 1.0.6.11 has been tried.

### Never flash these

Flash only a ZIP whose SHA-256 is in the table above and in its tag. `phone_pins.py` refuses the superseded ZIPs by SHA-256 (`SUPERSEDED_ZIPS` in `firmware/tools/phone_pins.py`, with the reason for each); the ones marked * are not on that list, so only the hash tells you.

- **TMG21** (`bdcdd08a74a514eeb85546e9ea60a2b1ed5e6fe2a5806ddbb4eca2b665d3fb30`): it restarts the glasses about every 24 s while the phone is connected and has teleprompter documents. C33 and C32 carried it; never install them (IPA SHA-256: C33 `db78ca7b…` with the wire log and `9ce6f3e7…` without, C32 `4dc192c0…` and `f2082f9c…`). On TMG21, Glasses runtime shows the build code that starts with `513d497d`. Deleting all teleprompter documents on the phone stopped the restarts.
- **The first TMG22 ZIP** (`60df61ffceab2e8d5a3cd95290515623b50de38f45b0120d3deca9d554eb638c`): wrong text in the teleprompter.
- **Never flash the first TMG18 ZIP** (`ba0c69eb5267338f32cd28cd863bbb3cf748e9f537e88acff8a9fe4ffa446894`), built before the review fixes.
- **Never flash the first TMG17 ZIP** (`dbe8cfbb7e8733ffea62f144211bd3a0ac0716f61d6f94c7c31414760d1b7b87`), built before the fix in tmg17(2).
- **Four earlier TMG24 ZIPs** (`a732bd35…`, `3dbd916a…`, `0e179dc7…`, `8c49ecc7…`). The first overflows a stack buffer; in the others music from any app stops.
- **One earlier TMG25 ZIP** (`f9219f53…`), **five earlier TMG23 ZIPs** (`9a9b8423…`, `fc7f0cc0…`, `e44840f2…`, `b0071bf0…`, `ce9e7129…`) and three TMG12 test ZIPs for the emulator (`eacb5dca…`, `a8b9de49…`, `007f1dd7…`).
- **The first TMG20 ZIP** (`e39148d4…`) *, two **TMG13** ZIPs (`81eb560d…`, `758ffb78…`) *, and the **TMG9** ZIP from before review round 1 (`2ae00724…`) *.

A superseded ZIP can have the same file name as the released one, so the name proves nothing.

These phone builds and firmware versions were candidates and have no tag: C22 and C23 (TMG13, TMG14), C25 (TMG16), C29, C30, C32 and C33. Don't install them, nor the six earlier C37 IPAs that the tag `app/c37` names. Every IPA has the same file name, so check the SHA-256: C30 is `c5717c99…` with the wire log and `15eea1ac…` without, C29 `6ebf726c…` and `a6465944…`. The full hashes of C29 to C33 are in `git show 2cf3edb4:ios-addon/RELEASE.md`.

### Build an old release

Check out its tag and use that tag's own scripts and README: `git worktree add <folder> app/cN`. This tree's `build.py` and packager can't build an old release, except C39 and C40, which are still in `releases.json`. The tag's `releases.json` or README names the inputs by their old paths under `$TURBO_INPUTS`; the ZIPs of TMG2 to TMG24 are now in `$TURBO_INPUTS/old/releases/tmgN/`, the build reports of the signed packages of C23 to C37 in `old/signed/` (the packages themselves are gone: build them again), and the stock 1.0.7 app in `old/stock/ipa/`. Put a copy where the tag looks for it, and don't change the tag's paths or hashes. A rebuilt firmware ZIP must have the SHA-256 in the table. The tags up to `fw/tmg19` have no toolchain container: run their `build.py` in this tree's container with the command below. This way `fw/tmg10`, `11`, `12`, `15`, `17`, `18` and `19` were rebuilt byte for byte (2026-12-02). `fw/tmg10` to `fw/tmg19` pin LLVM/LLD 23.1.5, and `fw/tmg20` and later 23.1.6. `fw/tmg9` pins 23.1.4, whose source hash must first be added to `firmware/toolchain/llvm-sources.json`, and its stock base is 1.0.5.5. TMG8 and older were built from `firmware-research/strix-1.0.5.5-tmgN` at their tags, and TMG2 does not rebuild to the same bytes; its tag says why. TMG22 is on commit `3774e98`; two firmware tests compare today's font tables with the ones there.

```sh
# From this tree; <folder> is the tag's worktree, <stock zip> its stock firmware
bash firmware/toolchain/run.sh --pins <folder>/firmware/build-inputs.json --ro <stock zip> --rw <folder> -- \
  python3 -I <folder>/firmware/build.py --stock <stock zip> --llvm-bin /opt/llvm/bin --out <folder>/out
```

## Not included

No personal cookies, keys, signing material, private logs or phone backups. Original source follows the repository license. Third-party rights are unchanged.
