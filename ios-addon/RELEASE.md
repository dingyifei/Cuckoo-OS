# Cuckoo OS releases

These are unofficial, high-risk builds. Flash only if you are a developer and accept that recovery is not guaranteed. No merged or personally signed IPA is published.

This file is the single release record: the pair, the hashes, the known limits and the way back.

The current pair is described in full. An older release is one line under [Earlier releases](#earlier-releases), with its hashes; its full record is in git.

**A release changes only these docs:** this file, [releases.json](releases.json), and the one line in each README (`README.md` and `README-zh.md` together) that names the current pair and links here. The flash guide changes when its steps do. No other doc repeats the hashes.

## C43 + 1.0.7.22.1: a dashboard you arrange on the phone

**Not released yet.** The values in angle brackets come from the build that is released.

The tags `app/c43` and `fw/1.0.7.22.1` are on the build commit `<commit>`.

C43 is RayNeo AI 1.0.37 (557) with the features of C42, a page that arranges the home page of the glasses, and fixes. 1.0.7.22.1 is TMG28 with a dashboard that takes a layout from the phone, and fixes, on stock Strix OS 1.0.7.22. It is the first firmware named after its stock base; the glasses still report RayNeo's version, 1.0.7.22, and the app calls it "Cuckoo OS 1.0.7.22.1". C43 carries two packages: 1.0.7.22.1, for glasses on 1.0.7.22, selected at every launch; and RayNeo's unchanged stock 1.0.7.22, for glasses on 1.0.6.11 with TMG26 or on 1.0.7.22 (the way back to stock).

**Install C43 before its firmware.** The status of 1.0.7.22.1 has two new bits, and C42 and older refuse a whole status that has a bit they don't know. C43 also works with TMG28: the Dashboard page then says "Needs newer firmware" and can't send.

This section names what is new against C42 + TMG28.

### New features (C43 + 1.0.7.22.1)

| Feature | What it does |
|---|---|
| Dashboard | Cuckoo › Glasses › Dashboard arranges the home page: Main, up to three pages on each side, the ends and the long press. The glasses store the layout ([guide](../docs/dashboard.md)) |
| Lifelog tile | The dashboard's tile Memory is called Lifelog (全天智记), because a click on it switches Lifelog on or off. On the dashboard Assist and Lifelog open with a click only, like Recorder and Captions |
| Notice of wrong PINs | It comes back at every unlock until you dismiss it, and says "while locked" (锁定期间) ([below](#glasses-lock-c43)) |
| Never on the Music page | With "Screen timeout" on Never the page goes dark after 1 min with nothing playing and lights up when a song plays |
| Fewer lookups | A song's lyrics and cover are looked up only while a page can show them |
| Private copies stay out of backups | [Below](#backups-c43) |
| Font licenses | Cuckoo › Settings › Font licenses |

The editor for the old dashboard cards is still switched off. Its row is now called Dashboard cards and stands under Developer.

### Fixes (C43 + 1.0.7.22.1)

- **Our pages and Do Not Disturb.** Our pages no longer open or stay under Do Not Disturb's overlay, and the Music page no longer opens or stays behind the PIN lock.
- **Texts.** Notifications page to their last letters, and lyric rows keep theirs. The 16 and 18 px text of our own pages is in the pixel letters.
- **Navigation.** On arrival the glasses show the arrival time. The map is no longer redrawn while you stand still. A U-turn on the same street stays the next turn until it is made. Streets load again when the signal is back. With Precise Location off, a trip doesn't start, and the page says what to turn on.
- **Focus timer.** A finished round that nobody answers is told to the phone for five minutes, no longer without end.
- **Music.** The first song after a start of the app opens the Music page. A page closed with the back key stays closed when iOS has ended the app and started it again.
- **Camera remote.** The shutter works again after a photo that could not be saved.
- **Charge limit.** A setting that did not reach the glasses is sent again when the link comes back, also when it is off.
- **Glasses lock.** Turning the lock on also switches head motion on when "Stay unlocked while worn" is on. The page no longer ends the app when the glasses disconnect while it is open.
- **Lifelog texts.** Saving goes on when a file is full.
- **Firmware page.** A copy of the firmware that was cut off is replaced and no longer blocks the page. A failed self-test of the local download source is repeated once by itself.
- **Wire log.** It stops and says why when the phone's storage is full.

### Glasses lock (C43)

After wrong PINs the glasses show at the next unlock how many there were. From 1.0.7.22.1 on:

- The notice comes back at every unlock until somebody dismisses it: with a press on the glasses, or with **Dismiss** ("知道了") in Cuckoo › Glasses › Glasses lock. Locking again, folding and an unlock from the phone don't end it, and later wrong tries are added to the count.
- A restart of the glasses drops a notice from an earlier unlock. Turning the lock off ends it too.
- The phone has its own count, "3 wrong tries while locked" ("锁定期间输错 3 次"). It goes on until Dismiss there; a press on the glasses leaves it.
- The waits after wrong PINs have not changed.

### Backups (C43)

These copies no longer go into the phone's backups. A new or restored phone won't have them:

- the copies of Lifelog audio that are made when you share it;
- exported Lifelog texts, and transcripts saved as Markdown;
- a full Lifelog text file that was set aside.

This holds for copies from earlier versions too: for audio once C43 has started, for texts once the next one is exported or saved.

Saved Lifelog audio itself lies in RayNeo's own folder and is left as it is. The dashboard layouts on the phone are not in backups either; the glasses keep the one that you sent.

### Files (C43 + 1.0.7.22.1)

| | |
|---|---|
| Phone build | C43: RayNeo AI 1.0.37 (557), full host (`--host 1037-full`), with the wire log |
| Source app | RayNeo AI 1.0.37 (557), IPA SHA-256 `20cc18914be5948bc6e617872589bcc420359fda4119b4807250c99f7486faa5` |
| C43 IPA | `TurboIO-local-only.ipa`, `<bytes>` bytes, SHA-256 `<sha256>` |
| Addon in the IPA | `TurboIOPrivateAddon.dylib`, SHA-256 `<sha256>` |
| 1.0.7.22.1 ZIP | `StrixOS-1.0.7.22-CuckooOS-1.0.7.22.1-CANDIDATE-NOT-APPROVED.zip`, `<bytes>` bytes, SHA-256 `<sha256>`, MD5 `<md5>` |
| 1.0.7.22.1 AP (`nuttx_ap.bin`) | `<bytes>` bytes, SHA-256 `<sha256>` |
| 1.0.7.22.1 Bluetooth core (`nuttx_bth.bin`) | `<bytes>` bytes, SHA-256 `<sha256>` |
| 1.0.7.22.1 build identity | `<sha256>` (Glasses runtime shows "Cuckoo OS 1.0.7.22.1" for it) |
| Stock package | `TurboStockFirmware.zip` = Strix OS 1.0.7.22, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| Glasses it accepts | 1.0.7.22.1: 1.0.7.22 only. Stock 1.0.7.22: 1.0.6.11 (with TMG26 only) and 1.0.7.22 |
| Build commit | `<commit>` |

### Known limits (C43 + 1.0.7.22.1)

The limits of the dashboard page and of the layouts are in the [guide](../docs/dashboard.md#limits).

- **Letters after a start.** The home page can first appear in RayNeo's smooth letters. About a second after the pixel fonts are ready it is drawn again in pixel letters; nothing else changes.
- **The countdown on Main** doesn't start while an earlier event still runs, a whole-day one included.
- **Music from any app.** If the Bluetooth link drops in the few seconds in which it starts, it can stay off until the glasses restart.
- **Camera remote.** If the phone doesn't get or answer a press, the glasses' page stays on "Taking photo". Hold the knob to close it and open it again.
- **A damaged layout file.** If a layout file on the glasses can never be read again, they take no layout and no reset any more; the built-in layout, or the last one that can be read, stays.
- The floating Cuckoo button lies over RayNeo's photo picker and share sheet and takes a tap there.

### Way back (C43 + 1.0.7.22.1)

- **To TMG28:** C42 + TMG28 (`app/c42` and `fw/tmg28`). C43 can't flash TMG28, so C42 goes on the phone first. **Glasses runtime must say "Backup complete" in C43 before that,** because C42 can't read the status of these glasses. The steps are in [OTA.md](OTA.md#from-107221-back-to-tmg28).
- **To stock:** stock 1.0.7.22 from C43, while Glasses runtime shows "Backup complete" ([OTA.md](OTA.md#going-back)).

A layout that you sent stays on the glasses. TMG28 and stock don't read it, and 1.0.7.22.1 uses it again if it goes back on.

### The boot guard with a layout from the phone

What the guard does, and how to bring it about by hand, is [below](#turning-our-pages-off-by-hand). With a layout from the phone in use there is one step more: the start after three early restarts only sets the layout aside and draws the built-in one, and all else stays on. If that start ends within 15 minutes too, the next one turns our pages off. By hand it therefore takes five restarts instead of four. The way out for the dashboard alone is **Reset layout** on the phone's Dashboard page ([guide](../docs/dashboard.md#after-repeated-restarts)).

### Build (C43 + 1.0.7.22.1)

As [below](#build-c41--tmg27), with `--release c43`.

## C41 + TMG27: Cuckoo OS on Strix OS 1.0.7.22

Released on 2026-12-19. The tags `app/c41` and `fw/tmg27` are on the build commit `2ef45175`.

C41 is RayNeo AI 1.0.37 (557) with the Cuckoo OS features, the flash wizard and the wire log. TMG27 is the Cuckoo OS firmware on stock Strix OS 1.0.7.22: patched main firmware and a head-motion module in the Bluetooth core. It renews the recovery backup after an update. C41 carries two packages: TMG27, for glasses on 1.0.7.22, selected at every launch; and RayNeo's unchanged stock 1.0.7.22, for glasses on 1.0.6.11 with TMG26 (the step to 1.0.7.22) or on 1.0.7.22 (the way back from TMG27). The flash guide for TMG27 and for the way back to stock is [OTA.md](OTA.md). It doesn't cover the step from 1.0.6.11 ([Known limits](#known-limits-c41--tmg27)).

### New features (C41 + TMG27)

| Feature | What it does |
|---|---|
| Tuner | A tile that listens and shows the note, too low or too high ([design](../docs/tuner-design.md)) |
| Text size | Cuckoo › Glasses › "On the glasses": Small or Medium text on RayNeo's pages ([details](#text-size-and-pixel-text)) |
| Apple Reminders | Cuckoo › Glasses › Reminders: your reminders as the glasses' to-do list, off until you switch it on ([details](../docs/reminders.md)) |
| Notification counts | Cuckoo › Settings › Developer › Notification counts: how many notifications the glasses passed on, without their text |
| Map without a route | **Doesn't work in this release.** The Navigation tile is meant to show the streets around you when no route runs ([details](#the-street-map-without-a-route)) |
| Fast knob turns | Cuckoo › Glasses › Menu and wheel › Fast turns, Off, Normal or Strong: a fast turn goes further in the app list, a long board selection and the schedule list |
| More scripts in pixel text | Latin Extended, Greek and Cyrillic at 12 px, and in the notification card's 16 px font |
| Skipped notification cards | A card that still waits its turn is skipped when its notification is already gone from the phone |
| Navigation says what is wrong | "No GPS" instead of a stale turn, "Off route" when you leave the route, and a newer trip takes over the open page |
| Navigation page comes back | It returns by itself after a call, an assistant answer, another app or a fold, unless you closed it |

### Files (C41 + TMG27)

| | |
|---|---|
| Phone build | C41: RayNeo AI 1.0.37 (557), full host (`--host 1037-full`), with the wire log |
| Source app | RayNeo AI 1.0.37 (557), IPA SHA-256 `20cc18914be5948bc6e617872589bcc420359fda4119b4807250c99f7486faa5`; the hashes of its two checked files are in the [addon README](README.md#which-rayneo-apps-it-runs-in) |
| `App` with the two update addresses changed | SHA-256 `ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a`, before signing |
| C41 IPA | `TurboIO-local-only.ipa`, 478,322,700 bytes, SHA-256 `6755c1090fb803ed893daad2044c69048f32b9fa7450e84a7cf5ff46acad6146` |
| Addon in the IPA | `TurboIOPrivateAddon.dylib`, SHA-256 `dee6a89f1ac6e0fb0fa620b1b20a44f8d73ddc50b881e040e80dabdecc6de63a` |
| TMG27 ZIP | `StrixOS-1.0.7.22-CuckooOS-TMG27-CANDIDATE-NOT-APPROVED.zip`, 11,104,081 bytes, SHA-256 `2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602`, MD5 `00fc37f9d510d29a8db99f3760afec57`; in the app as `TurboWeReadCandidate.zip` |
| TMG27 AP (`nuttx_ap.bin`) | 9,943,016 bytes, SHA-256 `33ab448a501561a1da68721cce5c412e727231c20f8a2d3658892acddfd51700` |
| TMG27 Bluetooth core (`nuttx_bth.bin`) | 1,279,696 bytes, SHA-256 `48760c0ade1abda162d5461622eb1f603a9f0dd8687e996eab21064ea7624df1` |
| TMG27 build identity | `d05c7eca8d0ec9ad23acfc16f96dec332f8b96fd5d9f05793ca6ccf2cd04c638` (Glasses runtime shows the code that starts with `d05c7eca`) |
| Stock package | `TurboStockFirmware.zip` = Strix OS 1.0.7.22, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| Glasses it accepts | TMG27: 1.0.7.22 only. Stock 1.0.7.22: 1.0.6.11 (with TMG26 only) and 1.0.7.22 |
| Pins | the `c41` entry of `releases.json` and `firmware-pins-c41.json` at `2ef45175`: 396 slices, 19,691,004 bytes |
| Build commit | `2ef451756d81195113b1268b95544f14d94279fc` |

### Known issues (C41 + TMG27)

- The menu's endless scroll doesn't work.
- The menu's app icons are stock.
- The map without a route does not appear: the Navigation tile shows "Start nav on phone", then "No position".
- Some texts show in the wrong language.

### Known limits (C41 + TMG27)

The other known limits of the current pair stand here. Those that change a flash step are also in [OTA.md](OTA.md#known-limits). A limit marked "(older)" was found on an earlier firmware on 1.0.6.11, in the emulator or in the code; whether TMG27 still has it is not known.

**Flashing**

- C41 can't tell TMG27 from stock 1.0.7.22: both report 1.0.7.22. Pick the package by the name, and never send the same package again onto the same firmware.
- The stock 1.0.7.22 package has no note in the wizard's picker. It is the way back from TMG27.
- Stock glasses don't answer Glasses runtime, so C41 can't show their build code or their recovery backup. "No answer, although these glasses answered before" can show on them too: C41 remembers TMG26's answers from before the move to 1.0.7.22, until a C41 authorization clears them.
- RayNeo's own old downloads (`thirdapk_<md5>.zip`) in its download folder stop the install ([OTA.md](OTA.md#folder-already-in-use-文件夹已被占用)).
- Nothing of ours can stop RayNeo's App Store app from updating the glasses to 1.0.8.
- **The step from 1.0.6.11 to stock 1.0.7.22 is one-way.** Going back from 1.0.7.22 to 1.0.6.11 is untested.
- **A power loss during that step.** If the glasses lose power at one of a few short moments of it, they can restart again and again without coming back to Bluetooth (seen in the emulator), and no way out is known. Start with at least 80 %. From the start of the transfer until the phone has reconnected after the restart, leave the glasses unfolded, off the clip and out of the case, and don't touch the knob. The steps for this move were written for C40: `git show app/c41:ios-addon/OTA.md`.
- On glasses that report 1.0.6.11, C41 sends stock 1.0.7.22 only when they say that installer copy A is in use ([addon README](README.md#flash-copy-and-the-installer-mark)). Of the firmware on 1.0.6.11 only TMG26 can answer this, so C41 installs stock 1.0.7.22 only over TMG26. It refuses stock 1.0.6.11 and older TMG firmware, and also copy B or an unclear answer.
- **Stock 1.0.7.22 can't start if its list of recordings is damaged.** TMG27 has a guard for this ([Also in TMG27](#also-in-tmg27)); stock has none. While the glasses run stock 1.0.7.22, before TMG27 or after going back, make no recording of any kind on them, and don't transfer or delete recordings.
- The files in the stock 1.0.7.22 ZIP match its own file list. Whether the ZIP is identical to the one RayNeo serves is not known.
- After the start of a transfer, a message from RayNeo AI in a form that C41 doesn't expect ends the transfer. It can't be resumed in that session ([rule 3](OTA.md#rule-3-a-transfer-that-stops)).
- In Chinese, the rows "已读取眼镜版本" (Glasses version read) and "已下载的固件包" (Downloaded package) can end in "…" when the stock package is picked. The check marks are right.

**The phone app**

- On 1.0.37 the floating Cuckoo button lies over RayNeo's photo picker and share sheet and takes a tap there.
- Switching Voice Wake-up in Clench lab can end a running assistant session.
- Push messages, Sign in with Apple and Health are not expected to work in a re-signed app.
- At each start RayNeo AI hands its app certificate to its connection library. What RayNeo's servers make of the certificate of a re-signed app is not known.
- The wire log can hold message contents and device IDs, and it doesn't mask names with three or more words after a dot (`token.a.b.c=`). What it hides and what it keeps is in the [addon README](README.md#wire-log-tio_wire_log1). Share a log only privately. If the app is stopped, about the last 2 seconds of the log are lost.
- After live captions or a recording, the next answer can still use the RayNeo app's own handling, so the car may switch to call quality. The wire log then gives the reason `sessionInUse`.
- If RayNeo's player never reports the end of an answer, the music comes back late: about 20 s after the player's last event, or up to 3 minutes when the answer had already been sent in full.

**Boot guard and dashboard board**

- **The first 30 seconds are not covered.** The glasses' own rollback covers only a fault before the update confirms, on the first start after a flash. The boot guard counts only from its decision, about 30 s after a start. A fault of our code in between, on every start, would restart the glasses in a loop that the guard never counts. (older)
- A crash later than 15 minutes after a start is not counted by the guard and comes back with every trigger. What helps: notification forwarding off on the phone, or going back to stock.
- The guard's try-again can bring a late crash back, at most twice per firmware build. (older)
- If a guard file can't be read and the repair write is then damaged unnoticed, one crash is not counted. A guard file that stays unreadable keeps the board off, while stock runs normally. (older)
- One stock key registration for the notification card is not switched off by the guard. No fault path was found in it. (older)
- Stock can drop a knob step while a large phone sync arrives. If every step of a short turn is dropped, the screen can time out under your hand. (older)

**Notification card and pixel text**

- Characters that our fonts lack (kana, Hangul, traditional-only and rarer hanzi) draw in RayNeo's fonts, so they are larger than the text around them. Most emoji, and 體, 們, 裡 and others that neither font has, draw as boxes.
- About 17,000 different new characters drawn from RayNeo's fonts in one start use up the memory and restart the glasses. A repeated character costs nothing. (older)
- Over the first 23 cards after a start the memory in use rises by about 5.3 MB, then stays flat. (older)
- If RayNeo's light or bold font can't be made, stock falls back into our pixel fonts for that text. (older)
- The music page's two 24 px steps for the current lyric end above the bottom line, by about 8 px for two rows and 16 px for four; the 16 px step ends on it ([LyricStack](../docs/design-system/components/LyricStack/README.md)).

**Music from any app**

- There is no off switch in any build. Only the boot guard turns it off. It starts about 30 s after each start.
- A Bluetooth "services changed" message from the iPhone during the first search on a connection keeps music from any app off until the next connection. Later on a connection it pauses and resumes by itself, but not after three failed tries on that connection, or 32 since the glasses started.
- The controls need a moment after a connect: about 8 s. Until then the phone shows no buttons, and a key on the glasses shows its symbol but does nothing. (older)
- A command can arrive late when the iPhone's link is busy, by several seconds. The glasses then report no answer, and the command may still take effect. Until the late answer comes, or for 10 s, the phone sends no other command. (older)
- A key on the glasses shows its symbol before the iPhone answers, and the phone says Paused once the iPhone has accepted the command, even if the app then does nothing. The page follows the app's real state.
- When the iPhone accepts a phone button's Next or Previous later than a second, the glasses show no symbol for it.
- After a pause and a quick skip, a real pause made elsewhere within 3 s of the first one is taken for its echo and gets no symbol.
- With the Music page open and the display dark, a knob turn may change the song without showing anything. (older)
- The phone's line "Not done (status 0x85)." can mean that the iPhone refused the command or that the connection dropped.
- The keys on the glasses go through the phone app. They may not work with the phone locked and the app in the background.
- Podcasts have no cover, nor has a song whose second artist Apple names nowhere.

**Do Not Disturb**

- If you switch the glasses to a language that our look doesn't cover while Do Not Disturb is on, our moon, ring and layout stay, with RayNeo's font, until it ends. The other way round, RayNeo's look stays until it ends.

**Glasses lock**

The lock is for honest people. It stops someone nearby from picking the glasses up and using them as you. It does not resist deliberate effort.

- Any phone that pairs with the glasses and runs the addon can unlock them.
- A feature started from the paired phone still starts on locked glasses. The glasses microphone does not open and nothing shows through the lock screen.
- With "Stay unlocked while worn" on, unfolded glasses that keep moving (in a bag, in a moving car) do not idle-lock.
- The clock is trusted only after the phone has set it since the last power-off. Until then every unfold and every screen-on locks again, and after three wrong tries the glasses ask for the phone instead of starting a wait.
- With "Stay unlocked while worn" on, the glasses may still lock while worn. TMG27 has a fix for this, but it is not known whether the fix covers every case.
- A phone that has never seen the glasses unlocked asks them once whether they have the lock.

**Battery**

- A side whose own gauge fails and stalls for more than about 1 s can restart the other side's charge limit: that side tops up to the level again, and a hold or a started "Charge to full this time" on it ends ([battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31)).
- The charge hold in Battery lab ("Measurement: hold charging") is untested on TMG27.
- Untested with the limit set: a hold of an hour or more, the charging case, plugging in at a low level, and charging again from below the level minus 5.

**Recovery backup**

- Three restarts inside the last part of a backup refresh leave no recovery backup until the next confirmed update. If three tries have already failed when an update is confirmed, one restart is enough. The same if the glasses write slower than about 50 KB/s.
- After a good refresh, a backup file with a wrong size reads "Backup not complete" until the next confirmed update; a restart doesn't repair it, and the phone can't tell it from a failed refresh.
- The status checks names, sizes and first bytes, not the contents. [tools/flash-dump](../tools/flash-dump/README.md) compares the contents of a flash copy on the computer. "Cannot tell" covers several cases, and the page doesn't say which.

**Flash copy**

- **Make no voice recording, no Lifelog recording and no call while a copy runs.** What happens then is untested, and neither the phone nor the glasses check for it.
- The copy needs the app in front, the glasses connected and the wire log off. When it stops, the page shows the reason only until the app closes or a new copy starts, so take a screenshot. `manifest.json` in the copy keeps it too, until the next run.
- With two pairs of glasses on one phone, don't switch pairs while a flash copy or an installer reading runs.
- Two parts of a copy can come from different moments, because the glasses go on writing their own files.
- The phone measures how long a copy takes: it reads the first 2 MB, then shows the time for the rest. The estimate is 9 to 10 minutes without personal data and 23 to 26 minutes with it, plus the time for reading and pauses. On a slow link it can take hours. (older)
- When the glasses refuse, and the rest of the rules, are in [flash-dump-design.md](../docs/flash-dump-design.md#guard-rails).

**Menu and pages** (all older)

- If the menu's arming check fails (trace event 141), the menu stays unarmed. The carousel does not animate, but the build still advertises and is confirmed, so the fix is a reflash. Event 142 means the menu's canary word was overwritten; the menu then reads as unarmed.
- With event 141 result 4, stock logs a warning at each step and show while the selection is past index 7, and a press there launches nothing.
- The Light line keeps showing the last bucket after the sensor stops.
- The phone status shows the LVGL heap total as not available.
- The first "UI heap" interval after the Sensors page opens can be shorter than a second.
- The Turbo Display page has no top-app check. Behind an app that opens without hiding the menu, the page stays until its deadline (60, 120 or 300 s).

The tuner's limits are in [tuner-design.md](../docs/tuner-design.md#accuracy), those of Apple Reminders in [reminders.md](../docs/reminders.md).

### Way back (C41 + TMG27)

Stock 1.0.7.22 from C41, while Glasses runtime shows "Backup complete" for TMG27 ([OTA.md](OTA.md#going-back)). This flash from TMG27 to stock is untested outside the emulator. No older phone build has a way back from TMG27: C40 refuses glasses on 1.0.7.22, and C39 and older don't carry stock 1.0.7.22.

### Turning our pages off by hand

The boot guard counts starts that end in a restart within 15 minutes. After three in a row it turns these off, about 30 s after the next start: the dashboard board with its knob control, the notification card's 16 px look and its paging, music from any app with the music page's 16 px rows, and our Do Not Disturb look. RayNeo's own pages take their place. The text size stays Medium.

If one of these misbehaves, you can bring the guard to that point yourself:

1. Unfold the glasses. If you pressed the knob, for example to wake the display, don't touch it for at least one full minute.
2. Hold the knob down once until the glasses restart, about 10 seconds. If nothing has happened after 20 seconds, let go and ask the developer.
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

- **Recorder list guard.** Stock 1.0.7.22 can't start when its list of recordings is damaged. TMG27 sets a list that stock refuses aside as `recordings_info.bad` and loads again; the recordings themselves are left alone.
- **Live Rewind and the lock.** Live Rewind doesn't start while the glasses are locked, and locking ends one that is running.
- **Muse and the lock.** Locking ends a running Muse voice turn, and none starts while the glasses are locked. Both rules are in [docs/lock-design.md](../docs/lock-design.md) §6a. Muse isn't offered on a mainland account; the menu then has 15 tiles instead of 16.
- **Glasses shell** (`src/shell-v1`, caps bit 22). The glasses answer a fixed set of read-only commands from Cuckoo › Settings › Developer › Glasses shell ([addon README](README.md)).
- **Head-motion readout.** Glasses runtime shows whether head motion is on, how the last switch-on was answered, when motion was last seen, and the gap before the last automatic lock. It only reads.

#### Notification cards that are gone from the phone

`src/notif-v1/notif_gone.c`, for stock 1.0.7.22. When several notifications come in a burst, stock shows their cards one after the other. A card that still waits its turn is now skipped when you have already opened or cleared its notification on the phone, or on another device that clears it there. Stock logs it as "item skipped by current conditions" and goes to the next one. The card on the lens always finishes its seconds.

Everything else shows as in stock:
- every text while message reply is on;
- a card that came before the phone's link dropped, because the phone numbers its notifications anew on the next link. The same when stock subscribes to the phone's notifications again on a live link, as it does by itself after a failed fetch;
- every card while the glasses don't see such a change. They see it through music from any app: from about 30 s after each start (a card that came before that shows), not with the board guard off, and not for the rest of a boot in which music from any app was stopped by a failure;
- a card whose removal is older than the newest 32, after a long "Clear all";
- a notification opened before its card arrived in the queue, a matter of milliseconds.

Cards that stock drops while the glasses are folded, in Do Not Disturb, or busy with the assistant, captions or a similar page are not brought back.

#### The street map without a route

**This doesn't work in C41 + TMG27.** The tile shows "Start nav on phone", then "No position": the page and its five-second timeout work, but the phone's map does not arrive. What follows is how it is meant to work.

The Navigation tile opens the waiting page, which asks the phone for the map once, and again on each press. A phone that knows the question answers with a scene marked "no route" (byte 3 of the scene, `src/navigation-runtime-v1/nav_runtime.c`). The page then shows the street map at the right with a ring in place of the arrow, the next intersection with its metres and the street met, and a small sign of the ways on. It has no trip line and no arrival time. After 30 s without the phone it says the data is old, and a press on an old map asks the phone again. The page closes two minutes after it opened or was last pressed. Only the tile brings it back, never the come-back of a route's page. A route that starts takes the page over. Without the phone's map, after five seconds the waiting page says "No position" and "Open RayNeo AI on the phone". Old phones never send the mark, so they see what they always did. Old glasses refuse it with BAD_PACKET before they change anything, which tells the phone.

#### Text size and pixel text

**24 px text uses the 12 px tables.** The image holds no doubled 24 px tables, which would take about 260 KB. The 24 px pair has two callbacks of its own: one doubles the measures of the 12 px glyph, so LVGL makes a draw buffer of the doubled size, and one draws each pixel of the 12 px glyph as a 2 x 2 block into that buffer. With no draw buffer it draws nothing, like the 20 px pair. `tests/font_double_test.py` compares every glyph with stored doubled tables, which `tools/font_tables.py --stored24 FILE` writes.

**Text size.** The phone chooses Small or Medium for RayNeo's pages; the default is Medium (`TML_TEXT_DEFAULT` in `src/menu-grid-v2/menu_config.h`, one line). The size decides which font stands at each size's node (`src/font-v1/font_test.c`):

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

**More scripts at 12 px.** A third 12 px table stands behind the Latin and the CJK one wherever those two are used, and is doubled at 24 px like them. It holds the 491 letters that Fusion Pixel has of Latin Extended-A and -B, Greek and Cyrillic. Polish, Czech, Turkish, Greek or Russian text then matches the text around it; it is smaller than RayNeo's smooth letters. Two gaps stay: Fusion Pixel has no IPA letters, and where the table above says "16 px font", turbo-px16 draws these scripts without Latin Extended-B (Romanian ș and ț are in that block).

#### Carried over from earlier firmware

What these do for you is in the [project README](../README.md). This is how they work in the tree.

- **Music from any app** (`src/media-v1`). The glasses read the playing song from the iPhone's media service (AMS), on the link that stock's notification client (ANCS) already holds. The module swaps five words of that client's callback table, and only when the guard says on and every stock word it checks matches. A setup step has a 30 s deadline that only marks it overdue; a late answer continues the setup. When the iPhone says that its services changed, the feature pauses and resumes on the handle it has, at least 5 s apart, at most three times on a link without success and 32 times in a start. A search that ends without AMS stops the feature on that link only. A stored switch is ignored. The track and the state go to the phone as TMN1 records; read-only counters answer a TMQ1 request.
- **Commands for the playing app** (`src/media-v1`, TMQ1 op 3). The phone sends play, pause, next or previous, and the glasses write it to the iPhone, one at a time, and report the iPhone's answer. A key on the Music page goes to the phone first, which sends the command back.
- **The Music page** (`src/music-runtime-v1`). The current lyric fits in 24 px on two lines, then on four, then in 16 px on five. The track line is one line, cut with an ellipsis. A row with a character that turbo-px16 lacks draws whole in stock's 16 px font. A command shows its symbol and word for one second.
- **The dashboard board and the boot guard** (`src/board-emu-v2`). The board is drawn over stock's dashboard, which keeps running underneath, and reads stock's dashboard data when stock applies an update. Its layout is built in; the phone can't change it. With the phone's simple mode on, the board stays on top of stock's minimal clock. The guard (`tb_guard.c`) keeps its count in two files on the glasses and starts afresh with every new firmware build.
- **The notification card** (`src/notif-v1`). It draws in turbo-px16, 4,980 characters made by `tools/font16_tables.py` from two explicit lists. The card is 532 px wide with square corners, the text starts under the bell, five body lines have an 18 px pitch, and the app name and the bell are at lens-mid. Suggestion items, flight cards, centred cards and the empty card keep stock's layout. The font is made at the first card after the guard's decision, never at the start. 32 symbols that are full width in the 12 px font, such as “ ” … → ℃, are 8 px wide here.
- **12 px pixel text** (`src/font-v1`). Tables made by `tools/font_tables.py` from Fusion Pixel Font stand in front of stock's 20 px and 24 px default fonts. They have their own bitmap callback, which draws nothing when it gets no buffer: stock asks for glyphs without one to warm a cache when the phone sends teleprompter documents, and drawing then would restart the glasses. The teleprompter's document text stays in stock's fonts.
- **Do Not Disturb in our art style** (`src/dnd-v1`). Stock's pages, timers and words stay. The moon, the ring and the 24 px pixel font apply in the languages whose every label our tables hold: en-US, zh-CN, es-ES, fr-FR and it-IT (`tests/dnd_coverage_test.py`). The look is decided once per overlay, when it opens. The design board is [LensDnd](../docs/design-system/screens/LensDnd.dc.html).
- **The lock, the battery pages, the charge limit and the flash copy** have their own pages: [lock-design.md](../docs/lock-design.md), [battery-design.md](../docs/battery-design.md) and [flash-dump-design.md](../docs/flash-dump-design.md).
- **The backup refresh** (`src/recovery-v1`). After a confirmed update the glasses renew the recovery backup from that update's own files, in a background task; new updates are refused while it runs. It runs again at an ordinary start if the last try did not finish, three times at most. Then it stops until the next confirmed update, and the kept copies of the update's files are deleted at the next start. Before it touches the old backup it stops if the new files would not fit or would probably take longer than 180 s; afterwards the limit is 360 s. "Verified" means that the files were checked by hash when they were written and are still there with the right sizes.
- **The spare Bluetooth file is not in TMG27.** `src/btc-fallback-v1` belongs to firmware on 1.0.6.11 and is not in `build-inputs.json` for 1.0.7.22. Its status bit 18 stays in [status-bits.json](../firmware/status-bits.json): TMG26 sends it, and the number is never used again.

#### Fonts and their licenses

The firmware's glyph tables are source in the tree at the release tag. No separate font file is published.

- **turbo-px12**, made from Fusion Pixel Font 12px Mono, and **turbo-px16**, made from GNU Unifont 18.0.02. Both are under the SIL Open Font License 1.1. The license texts are in `firmware/src/font-v1/LICENSES/`, and what was changed is in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).

## Earlier releases

Each release has annotated tags: `app/cN` for the phone build, `fw/<label>` for the firmware. The tag message gives the build commit, the hashes and the known issues of that release. The current pair is on top.

The full records are in git. C40 down to C29 are in `git show app/c41:ios-addon/RELEASE.md`. The same file at other tags has the older ones: C28 and C27 at `app/c31`, C26 at `app/c28`, C24 at `app/c26`, C21 at `app/c24`. For C20 and older there is the tag message. C40's flash steps are in `git show app/c41:ios-addon/OTA.md`, those of older releases in the git history of [OTA.md](OTA.md).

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
| C11 | 1.0.7 (230) | TMG7 (untested on glasses) | 1.0.5.5 | 2026-10-30 | `app/c11`, `fw/tmg7` | `6b06d0dd3124ac1f86c91e0879908f9bfe129a2051cf0b619d5b0b664bc3c0aa` | `f145afb6fee4a6d4acd00895199007dc5439465f69a5942140745ce292563a33` |
| C10 | — | TMG6 | 1.0.5.5 | 2026-10-30 | `fw/tmg6` | `a134c0f9d8550cdd5b53559e4857e27ca92ec8b168543d2c357cbc1e3fbe4d6e` | `9982091ba342c47afdfb415f4c24586b6058de394e7ec19acba47bb415aa5d22` |
| C9 | — | TMG5 | 1.0.5.5 | 2026-10-30 | `fw/tmg5` | `6705bf4d164178943018d55ac882cf796bbc255f186d0be509ecb2f798ede0ef` | `bfd87c4326e78fd2205dad5fa3979e1e8d860af7e2d4172c725a1f985693f473` |
| C8 | — | TMG4 | 1.0.5.5 | 2026-10-30 | `fw/tmg4` | `aa387b37ece2092d50721bcc3409984f7bd0d650aad4b7b249aceba515161126` | `cd4d255fa034fbb4feec7cea2eb262f595580be1cc50864992cddca732b00c54` |
| C6, C7 | — | TMG3 (untested on its own) | 1.0.5.5 | 2026-10-30 | `fw/tmg3` | `45595fe26086aaeb64e4eaa1243d09f2a7ec8388d52661d34a0c439bbd6de274` | `9f47e6bc627a945e834267c492e7dacc740b9b85f8a23b4fd77550e564b398e0` (C6)<br>`a9ded291231c32d349ee53bf0850b439af72c9b3a7f2faa93c8680cd8c768e3a` (the final build; the tag gives no hash for C7) |
| C1 to C5 | — | TMG2 | 1.0.5.5 | 2026-10-30 | `fw/tmg2` | `6ae710233feec65e23816f4c89e75584de5f1abdde1f0aa8d74c4a3535ca8473` | `85b567d32bb2c1290384318b440f5c3bfe751f266b2de9418802270a2d2e292e` (C5) |

- The date is the tag's. TMG2 to TMG8 were tagged later than they were built. C14, C15 and C17 have no tag.
- C40 has no firmware of ours, so it has no `fw/` tag: its ZIP is RayNeo's stock 1.0.7.22, and it flashes that only onto glasses on 1.0.6.11. Apart from the wizard, the wire log and Glasses runtime its Cuckoo OS features are off, so it can't unlock the glasses.
- The IPA is the build with the wire log, unless the line says otherwise; for C18 and older the tag doesn't say. No IPA is published.
- C21 to C39 also carry stock Strix OS 1.0.6.11: 9,447,267 bytes, SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e`.
- **A phone build flashes only the packages it carries.** To put an older firmware back, install its phone build over the app first, then flash from it. A phone build older than the firmware can refuse its status: C29 and older with TMG20, C36 and older with TMG24, C38 and older with TMG26, C40 and older with TMG27.
- All of this is for glasses on the stock base in the table. Going back from 1.0.7.22 to 1.0.6.11 is untested.

### Never flash these

Flash only a ZIP whose SHA-256 is in the table above and in its tag. `firmware/tools/phone_pins.py` takes a ZIP under a release label only when the tag `fw/<label>` records that ZIP, so no phone build of this tree can carry one of these:

- **TMG21** (`bdcdd08a74a514eeb85546e9ea60a2b1ed5e6fe2a5806ddbb4eca2b665d3fb30`): it restarts the glasses about every 24 s while the phone is connected and has teleprompter documents. C33 and C32 carried it; never install them (IPA SHA-256: C33 `db78ca7b…` with the wire log and `9ce6f3e7…` without, C32 `4dc192c0…` and `f2082f9c…`). On TMG21, Glasses runtime shows the build code that starts with `513d497d`. Deleting all teleprompter documents on the phone stops the restarts.
- **The first TMG22 ZIP** (`60df61ffceab2e8d5a3cd95290515623b50de38f45b0120d3deca9d554eb638c`): wrong text in the teleprompter.
- **Never flash the first TMG18 ZIP** (`ba0c69eb5267338f32cd28cd863bbb3cf748e9f537e88acff8a9fe4ffa446894`), built before later fixes.
- **Never flash the first TMG17 ZIP** (`dbe8cfbb7e8733ffea62f144211bd3a0ac0716f61d6f94c7c31414760d1b7b87`), built before a later fix.
- **Four earlier TMG24 ZIPs** (`a732bd35…`, `3dbd916a…`, `0e179dc7…`, `8c49ecc7…`). The first overflows a stack buffer; in the others music from any app stops.
- **One earlier TMG25 ZIP** (`f9219f53…`), **five earlier TMG23 ZIPs** (`9a9b8423…`, `fc7f0cc0…`, `e44840f2…`, `b0071bf0…`, `ce9e7129…`) and three TMG12 test ZIPs for the emulator (`eacb5dca…`, `a8b9de49…`, `007f1dd7…`).
- **The first TMG20 ZIP** (`e39148d4…`), two **TMG13** ZIPs (`81eb560d…`, `758ffb78…`), and an earlier **TMG9** ZIP (`2ae00724…`).

A ZIP that was replaced before its release can have the same file name as the released one, so the name proves nothing.

These phone builds and firmware versions were candidates and have no tag: C22 and C23 (TMG13, TMG14), C25 (TMG16), C29, C30, C32 and C33. Don't install them, nor the six earlier C37 IPAs that the tag `app/c37` names. Every IPA has the same file name, so check the SHA-256: C30 is `c5717c99…` with the wire log and `15eea1ac…` without, C29 `6ebf726c…` and `a6465944…`. The full hashes of C29 to C33 are in `git show app/c41:ios-addon/RELEASE.md`.

### Make a release

Before the release its firmware is a candidate: the entry in `releases.json` lists the TMG package without a `zip`, and the packager builds the firmware from the commit ([Package a candidate](README.md#package-a-candidate)). To release it:

1. Commit everything the release contains. Then run `python3 -I firmware/tools/release_pins.py record` ([what it does](../firmware/README.md#open-a-label-then-record-the-release)) and keep the lines it prints for the firmware tag.
2. Commit the files it changed.
3. Run `bash scripts/turbo-gate.sh --release` on that commit. It builds the firmware a second time, and the ZIP must be the recorded one, byte for byte.
4. Package it with `bash scripts/turbo-package.sh --host 1037-full --release cN --wire-log <label>`. Without a tag the script still builds the firmware itself, and the ZIP must again be the recorded one.
5. Make the annotated tags `fw/<label>`, in lower case like `fw/tmg28` or `fw/1.0.7.22.1`, and `app/cN` on that commit, with the lines from step 1 and the hash of the IPA. From then on the packager takes the recorded ZIP from `$TURBO_INPUTS`, and only that one.
6. Write the release's record in this file, and the line in both READMEs.

### Build an old release

Check out its tag and use that tag's own scripts and README: `git worktree add <folder> app/cN`. This tree's `build.py` and packager build only this tree and the releases in its `releases.json`. The tag's `releases.json` or README names the inputs by their paths under `$TURBO_INPUTS`. Put a copy where the tag looks for it, and don't change the tag's paths or hashes. A rebuilt firmware ZIP must have the SHA-256 in the table. For the firmware alone there is one command, run from this tree. It builds the tag's own files with the tag's `build.py`, pins and stock ZIP, also for the tags up to `fw/tmg19`, which have no toolchain container of their own:

```sh
bash firmware/toolchain/build.sh OUT --ref fw/<label>
```

This way every tag from `fw/tmg10` to `fw/tmg27` rebuilds byte for byte. `fw/tmg10` to `fw/tmg19` pin LLVM/LLD 23.1.5, and `fw/tmg20` and later 23.1.6. `fw/tmg9` pins 23.1.4, whose source hash must first be added to `firmware/toolchain/llvm-sources.json`, and its stock base is 1.0.5.5. TMG8 and older were built from `firmware-research/strix-1.0.5.5-tmgN` at their tags, and TMG2 does not rebuild to the same bytes; its tag says why. Two firmware tests compare today's font tables with the ones at `fw/tmg22`, and `phone_pins.py` reads the tags of the releases it lists, so keep the tags in your clone.

## Not included

No personal cookies, keys, signing material, private logs or phone backups. Original source follows the repository license. Third-party rights are unchanged.
