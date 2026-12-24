# Cuckoo OS releases

These are unofficial, high-risk builds. Flash only if you are a developer and accept that recovery is not guaranteed. No merged or personally signed IPA is published.

This file is the single release record: the pair, the hashes, the known limits and the way back.

The current pair is described in full. An older release is one line under [Earlier releases](#earlier-releases), with its hashes; its full record is in git.

**A release changes only these docs:** this file, [releases.json](releases.json), and the one line in each README (`README.md` and `README-zh.md` together) that names the current pair and links here. The flash guide changes when its steps do. No other doc repeats the hashes.

## C44 + 1.0.7.22.2: screenshots, and your song on the dashboard

Released on 2026-12-24. The tags `app/c44` and `fw/1.0.7.22.2` are on the record commit; both files were built from commit `ffc22ec1`.

C44 is RayNeo AI 1.0.37 (557) with the features of C43, screenshots of the glasses, and fixes. 1.0.7.22.2 is 1.0.7.22.1 with the song that plays on the iPhone, a line under the app in the menu, more pixel letters, and fixes, on stock Strix OS 1.0.7.22: patched main firmware and a head-motion module in the Bluetooth core. It renews the recovery backup after an update. The glasses report RayNeo's version, 1.0.7.22, and the app calls the firmware "Cuckoo OS 1.0.7.22.2".

C44 carries two packages: 1.0.7.22.2, for glasses on 1.0.7.22, selected at every launch; and RayNeo's unchanged stock 1.0.7.22, for glasses on 1.0.7.22 (the way back to stock) or on 1.0.6.11 with TMG26 (the step to 1.0.7.22). The flash guide from 1.0.7.22.1 to 1.0.7.22.2 and for the ways back is [OTA.md](OTA.md). It doesn't cover the step from 1.0.6.11 ([Known limits](#known-limits)).

**Install C44 before its firmware.** The status of 1.0.7.22.2 has a new bit, and C43 and older refuse a whole status that has a bit they don't know. C44 also works with 1.0.7.22.1: screenshots and "Now playing" on Main then say "Needs newer firmware".

### New in this pair

Against C43 + 1.0.7.22.1.

| Feature | What it does |
|---|---|
| Glasses screenshot | Cuckoo › Settings › Developer › Glasses screenshot ("眼镜截图") takes a picture of what the glasses draw for one eye, at once or after 5 seconds. The last picture is deleted from the phone after 24 hours, or when the app next runs after that; until then you can save or share it ([how it works](../docs/screenshot-design.md)) |
| Your song on Main | Main can show the title of the song that plays on the iPhone, in any app. Turn on "Now playing" ("正在播放") for Main under Cuckoo › Glasses › Dashboard, then tap Send to glasses ([guide](../docs/dashboard.md#main)) |
| A line in the menu | With one app at a time, a line under Music, Pomodoro and Cuckoo Nav says what runs: the song, the time left or the way left, or that the phone is not connected |
| Large text in pixel letters | All seven large labels: the distance to the next turn, the messages of the PIN page, the percentages of the Mac card, Pomodoro's time, the tuner's note, the camera's zoom and a mini-app's 28 px text. At the text size Medium, the 16 px text of RayNeo's pages too ([details](#text-size-and-pixel-text)) |
| More pixel characters | Signs such as € ≈ ≤ ✓ ①, and at every size all 3,755 hanzi of GB2312 level 1 |
| Focus timer with one tap | One tap on Start focus starts the timer on the glasses, also when their last status is old. If it doesn't start, the page says why |
| Pages stay open | A Cuckoo page is still open when you come back from another app |
| Newer battery levels | When you come back to the app, the levels on the phone's cards are read again if they are more than 5 minutes old |
| No wear check | The glasses no longer look for a wear chip. The check held their display for about two seconds after a start and then ran out of time |

### Fixes

- **Music.** A connection that drops while music from any app starts turns it off for that connection only, no longer until the glasses restart. A Music page that you close with the back key stays closed when the next song was already on its way.
- **Notification cards.** While a card is up, the knob no longer also skips the song, zooms the camera or moves the mini-app behind it, and the Music and Navigation pages don't turn the display off under it.
- **Main.** The countdown to an event also starts while another event runs. The to-do number says "18+" when the glasses' list is full. In a narrow block an empty list says "No to-do" or "No event" in full.
- **Camera remote.** The glasses' page leaves "Taking photo" after 5 seconds without an answer from the phone.
- **Navigation.** At a motorway exit the arrow shows the side on which the exit leaves, or points straight ahead when that is not clear. Apple's directions are read in Chinese too. A long turn takes two rows, and a long road name ends in "…". A new destination no longer keeps the old route, nor gives way to the answer of an older search.
- **Focus timer.** On the glasses, the press after a turn of the knob always starts or pauses the timer, and a break is called a break. A length chosen for the glasses' timer is the phone timer's too.
- **Battery.** A "Charge to full this time" that has been used is no longer shown as in force.
- **My apps.** Commands without an answer from an earlier run of the app no longer block new ones, and a query that failed no longer holds a firmware install back. A mini-app that was removed can be installed again at the same version.
- **Dashboard page.** Its line says why nothing can be sent, for example that the glasses are folded or locked, or that an install was started or stopped. Another grid keeps every block that has room. Changes that a full phone could not save are saved once there is room.
- **Firmware page.** It names a version that the chosen package doesn't take, and says when the glasses have not confirmed their last update yet.
- **Answers.** When iOS refuses the audio setup for an answer, the earlier setup comes back at once and the answer is spoken to its end. An answer of your own model that reaches its length limit is kept and says that it is cut off. A new address for that model deletes the key of the old one. The notification of a long Hermes task shows the answer, not what Hermes said on the way.
- **Live captions.** A ringing call no longer stops them. When a call takes the microphone, the page says so and offers Resume captions. The phone doesn't lock by itself while they run.
- **Recordings.** Transcribe on device goes on after a stretch without speech. The copy made for sharing a recording or a transcript is deleted after the share; copies of Lifelog audio stay.
- **Reminders.** Lists that you allowed through RayNeo's own question show up. On glasses that are back on RayNeo's firmware, "Give the list back to RayNeo now" brings RayNeo's to-dos back.
- **Glasses lock.** Dismiss clears only the wrong tries that the card shows. "Stay unlocked while worn" is tried again when the glasses gave no answer.
- **Language.** The floating button and the speech follow a change of the app's language at once.

### Files

| | |
|---|---|
| Phone build | C44: RayNeo AI 1.0.37 (557), full host (`--host 1037-full`), with the wire log |
| Source app | RayNeo AI 1.0.37 (557), IPA SHA-256 `20cc18914be5948bc6e617872589bcc420359fda4119b4807250c99f7486faa5`; the hashes of its two checked files are in the [addon README](README.md#which-rayneo-apps-it-runs-in) |
| `App` with the two update addresses changed | SHA-256 `ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a`, before signing |
| C44 IPA | `TurboIO-local-only.ipa`, 478,700,266 bytes, SHA-256 `be884cb422daa5abde1a27c5ca19d3e8881dae029e880f67bcec2f07aeb7d7f8` |
| Addon in the IPA | `TurboIOPrivateAddon.dylib`, SHA-256 `d85b9b8979f274e72c7622d5b02285787fb16ee984a5cf0ca58d54c95967a46d` |
| 1.0.7.22.2 ZIP | `StrixOS-1.0.7.22-CuckooOS-1.0.7.22.2-CANDIDATE-NOT-APPROVED.zip`, 11,132,367 bytes, SHA-256 `a226e85fb9df24361a3a0e1c85d0863b3435a7506ed2c1ca0da7778004f97257`, MD5 `beb6ba7afc1c60c761383f861dd64033`; in the app as `TurboWeReadCandidate.zip` |
| 1.0.7.22.2 AP (`nuttx_ap.bin`) | 10,012,008 bytes, SHA-256 `4dbab946bc9d3bf7c25f657bd5296431f194c179ffff44ee765e0910a24b7d25` |
| 1.0.7.22.2 Bluetooth core (`nuttx_bth.bin`) | 1,279,696 bytes, SHA-256 `48760c0ade1abda162d5461622eb1f603a9f0dd8687e996eab21064ea7624df1`, the same file as in 1.0.7.22.1 |
| 1.0.7.22.2 build identity | `5cf84cd6dd4e9186383e3a06b2f78e2dcc0ed0234f1c892239b61e311b8c28c5` (Glasses runtime shows "Cuckoo OS 1.0.7.22.2" and this code) |
| Stock package | `TurboStockFirmware.zip` = Strix OS 1.0.7.22, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| Glasses it accepts | 1.0.7.22.2: 1.0.7.22 only. Stock 1.0.7.22: 1.0.6.11 (with TMG26 only) and 1.0.7.22 |
| Pins | the `c44` entry of `releases.json`; made from the ZIP when the app is packaged: 397 slices, 19,759,996 bytes |
| Build commit | `ffc22ec19ead4345626423e9fb7b2d016da25964` |

Against stock 1.0.7.22, 1.0.7.22.2 changes only the main firmware, the Bluetooth core and the package list. Against 1.0.7.22.1 it changes only the main firmware and the package list.

### Known issues

- Whether the map without a route appears on the glasses is untested.
- The heading that the glasses report in the Heading test can be far off the phone's compass. Navigation doesn't use it.

### Known limits

The other known limits of the current pair stand here. Those that change a flash step are also in [OTA.md](OTA.md#known-limits). A limit marked "(older)" was found on an earlier firmware on 1.0.6.11, in the emulator or in the code; whether 1.0.7.22.2 still has it is not known.

**Flashing**

- C44 can't tell 1.0.7.22.2, 1.0.7.22.1, TMG28 and stock 1.0.7.22 apart when it offers a package: all report 1.0.7.22. Glasses runtime and the wizard's "Firmware now" name the firmware that runs, but nothing is allowed or refused by that name. Pick the package by the name, and never send the same package again onto the same firmware.
- RayNeo's update page shows the description of the offer, never its name, and the description is the same for every Cuckoo OS firmware that changes the main firmware and the Bluetooth core. The name of the package is in the wizard, and the name of the offer in the wire log.
- The stock 1.0.7.22 package has no note in the wizard's picker. It is the way back to stock.
- After an install, start, stop or removal on My apps that failed, or any request there without an answer, the wizard refuses to authorize an install ("应用文件仍在传输或结果未知…": app files still in transfer, or their result unknown). A query on My apps that succeeds ends that. Or close RayNeo completely, open it again and don't open My apps before the install.
- Stock glasses don't answer Glasses runtime, so C44 can't show their firmware or their recovery backup. "No answer, although these glasses answered before" can show on them too, as long as C44 remembers answers from before the flash.
- "Verification failed" at a package is not a cut-off copy: the page replaces such a copy by itself with the one in the app. What is left is a full phone or an app whose own copy is damaged ([OTA.md](OTA.md#if-the-wizard-stops-you)). Nothing is sent.
- The self-test of the local download source is repeated once by itself. If it fails again, the wizard says "Not running · reopen RayNeo".
- Within the 15 minutes of an open download RayNeo can offer the same package again after a finished install. Starting it sends nothing, but the wizard then says "Stopped: …".
- By its code, RayNeo's app doesn't start an install below 50 % battery. The wizard's sheet always says 80 percent.
- RayNeo's own old downloads (`thirdapk_<md5>.zip`) in its download folder stop the install ([OTA.md](OTA.md#folder-already-in-use-文件夹已被占用)).
- Nothing of ours can stop RayNeo's App Store app from updating the glasses to 1.0.8.
- **1.0.7.22 deletes recordings for room.** When the glasses have too little room for an update, they delete their recordings without asking. Copy those you want to keep to the phone first.
- **The step from 1.0.6.11 to stock 1.0.7.22 is one-way.** Going back from 1.0.7.22 to 1.0.6.11 is untested.
- **A power loss during that step.** If the glasses lose power at one of a few short moments of it, they can restart again and again without coming back to Bluetooth (seen in the emulator), and no way out is known. Start with at least 80 %. From the start of the transfer until the phone has reconnected after the restart, leave the glasses unfolded, off the clip and out of the case, and don't touch the knob. The steps for this move were written for C40: `git show app/c41:ios-addon/OTA.md`.
- On glasses that report 1.0.6.11, C44 sends stock 1.0.7.22 only when they say that installer copy A is in use ([addon README](README.md#flash-copy-and-the-installer-mark)). Of the firmware on 1.0.6.11 only TMG26 can answer this, so C44 installs stock 1.0.7.22 only over TMG26. It refuses stock 1.0.6.11 and older TMG firmware, and also copy B or an unclear answer.
- **Stock 1.0.7.22 can't start if its list of recordings is damaged.** 1.0.7.22.2 has a guard for this ([Guards and tools](#guards-and-tools)); stock has none. While the glasses run stock 1.0.7.22, make no recording of any kind on them, and don't transfer or delete recordings.
- The files in the stock 1.0.7.22 ZIP match its own file list. Whether the ZIP is identical to the one RayNeo serves is not known.
- After the start of a transfer, a message from RayNeo AI in a form that C44 doesn't expect ends the transfer. It can't be resumed in that session ([rule 3](OTA.md#rule-3-a-transfer-that-stops)).
- In Chinese, the rows "已读取眼镜版本" (Glasses version read) and "已下载的固件包" (Downloaded package) can end in "…" when the stock package is picked. The check marks are right.

**The phone app**

- When a status question to the glasses fails on its way, the phone takes it as still being sent until RayNeo AI is closed completely and opened again. Until then Glasses screenshot says only "Checking the glasses' firmware…", Glasses runtime says "The question is still on its way. …", and no firmware install can start. The glasses are not affected.
- The row "Firmware now" in the wizard says "Not known" after RayNeo AI was in the background, until the glasses answer a status question again.
- **Battery levels on the cards.** The status card on Home and on the Glasses page doesn't read the levels again while the app stays in front, so they can be old. After a connection to locked glasses they are missing, also once you have unlocked the glasses. In both cases go to another app and come back, or open Battery details.
- My apps sends nothing more after 32 commands without an answer, until you close RayNeo completely and open it again.
- **Screenshots.** The glasses refuse one while they are locked or their display is dark, and a page that never stops moving can make it fail. What a screenshot does to the sound of a call or a voice recording is untested. The rest is in [screenshot-design.md](../docs/screenshot-design.md).
- **Not in the phone's backups,** so not on a new or restored phone: copies of Lifelog audio made for sharing, exported Lifelog texts, transcripts saved as Markdown, dashboard layouts (the glasses keep the one that you sent) and the last screenshot. Saved Lifelog audio itself lies in RayNeo's own folder and is left as it is.
- On 1.0.37 the floating Cuckoo button lies over RayNeo's photo picker and share sheet and takes a tap there.
- Switching Voice Wake-up in Clench lab can end a running assistant session.
- Push messages, Sign in with Apple and Health are not expected to work in a re-signed app.
- At each start RayNeo AI hands its app certificate to its connection library. What RayNeo's servers make of the certificate of a re-signed app is not known.
- The wire log can hold message contents and device IDs, and it doesn't mask names with three or more words after a dot (`token.a.b.c=`). What it hides and what it keeps is in the [addon README](README.md#wire-log-tio_wire_log1). Share a log only privately. If the app is stopped, about the last 2 seconds of the log are lost.
- After live captions or a recording, the next answer can still use the RayNeo app's own handling, so the car may switch to call quality. The wire log then gives the reason `sessionInUse`.
- If RayNeo's player never reports the end of an answer, the music comes back late: about 20 s after the player's last event, or up to 3 minutes when the answer had already been sent in full.

**Boot guard and dashboard board**

The limits of the Dashboard page and of the layouts are in the [guide](../docs/dashboard.md#limits).

- **Letters after a start.** The home page can first appear in RayNeo's smooth letters. About a second after the pixel fonts are ready it is drawn again in pixel letters; nothing else changes.
- **A damaged layout file.** If a layout file on the glasses can never be read again, they take no layout and no reset any more; the built-in layout, or the last one that can be read, stays.
- **The first 30 seconds are not covered.** The glasses' own rollback covers only a fault before the update confirms, on the first start after a flash. The boot guard counts only from its decision, about 30 s after a start. A fault of our code in between, on every start, would restart the glasses in a loop that the guard never counts. (older)
- A crash later than 15 minutes after a start is not counted by the guard and comes back with every trigger. What helps: notification forwarding off on the phone, or going back to stock.
- The guard's try-again can bring a late crash back, at most twice per firmware build. (older)
- If a guard file can't be read and the repair write is then damaged unnoticed, one crash is not counted. A guard file that stays unreadable keeps the board off, while stock runs normally. (older)
- One stock key registration for the notification card is not switched off by the guard. No fault path was found in it. (older)
- Stock can drop a knob step while a large phone sync arrives. If every step of a short turn is dropped, the screen can time out under your hand. (older)

**Notification card and pixel text**

- Characters that our fonts lack (kana, Hangul, traditional-only and rarer hanzi) draw in RayNeo's fonts, so they are larger than the text around them. Most emoji, and 體, 們, 裡 and others that neither font has, draw as boxes.
- At the text size Medium, a long Latin line of a RayNeo page's 16 px text wraps or is cut earlier than in RayNeo's own letters, because ours are wider. A page that opened in the first 30 seconds or so after a start keeps RayNeo's letters at 16 px until it opens again.
- About 17,000 different new characters drawn from RayNeo's fonts in one start use up the memory and restart the glasses. A repeated character costs nothing. (older)
- Over the first 23 cards after a start the memory in use rises by about 5.3 MB, then stays flat. (older)
- If RayNeo's light or bold font can't be made, stock falls back into our pixel fonts for that text. (older)
- The music page's two 24 px steps for the current lyric end above the bottom line, by about 8 px for two rows and 16 px for four; the 16 px step ends on it ([LyricStack](../docs/design-system/components/LyricStack/README.md)).

**Music from any app**

- The glasses' Music page shows a pause for one second only, and an empty frame when no album cover was found.
- If the iPhone or the connection refuses a step while music from any app starts, it stays off until the next connection. In a rare case, an answer from the iPhone that no step of ours waits for, it stays off until the glasses restart.
- There is no off switch in any build. The boot guard can turn it off too. Music from any app starts about 30 s after each start.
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
- Playback info that the iPhone sends more than 0.4 s late looks like a step back in the song; the lyrics then run late until the next info.

**Navigation**

- After each start of the glasses, the first map without a route that is started from the phone closes at once, and the display goes dark about 15 seconds later, also with "Keep glasses display on". Open Navigation on the glasses to bring the map back, or end it on the phone and start it again.
- After the glasses were locked, or their page was closed, a map without a route stays closed until Navigation is opened on the glasses. The phone still says "Connected" and counts updates.
- **Navigation is experimental and not for driving.** At a motorway exit whose side is clear neither from Apple's words nor from the route line, the arrow points straight ahead; the exit's number still shows.
- With RayNeo AI in a language other than English or Chinese, exit numbers, roundabouts and road names don't show, and the page says "Follow the route" where the route line alone doesn't show a clear turn.
- The map without a route needs its switch on and RayNeo AI in front on the phone when the glasses ask. It ends 30 minutes after its page closed.

**Language**

- A lock screen that is already up when the glasses' language changes keeps the old one; the next screen has the new one. A music line that was already sent stays until the next song or opening.

**Hermes**

- If you ask the same question again after a try that hung, Hermes may work on both until the app has stopped the earlier run ([hermes-setup.md](../docs/hermes-setup.md)).

**Do Not Disturb**

- If you switch the glasses to a language that our look doesn't cover while Do Not Disturb is on, our moon, ring and layout stay, with RayNeo's font, until it ends. The other way round, RayNeo's look stays until it ends.

**Glasses lock**

The lock is for honest people. It stops someone nearby from picking the glasses up and using them as you. It does not resist deliberate effort.

- Any phone that pairs with the glasses and runs the addon can unlock them.
- A feature started from the paired phone still starts on locked glasses. The glasses microphone does not open and nothing shows through the lock screen.
- With "Stay unlocked while worn" on, unfolded glasses that keep moving (in a bag, in a moving car) do not idle-lock.
- The clock is trusted only after the phone has set it since the last power-off. Until then every unfold and every screen-on locks again, and after three wrong tries the glasses ask for the phone instead of starting a wait.
- With "Stay unlocked while worn" on, the glasses may still lock while worn. The firmware has a fix for this since TMG28, and C44 switches head motion on with the lock and at each connection, with up to three more tries, but it is not known whether that covers every case.
- A phone that has never seen the glasses unlocked asks them once whether they have the lock.

**Battery**

- A side whose own gauge fails and stalls for more than about 1 s can restart the other side's charge limit: that side tops up to the level again, and a hold or a started "Charge to full this time" on it ends ([battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31)).
- The charge hold in Battery lab ("Measurement: hold charging") is untested on 1.0.7.22.2.
- Untested with the limit set: a hold of an hour or more, the charging case, plugging in at a low level, and charging again from below the level minus 5.

**Recovery backup**

- Three restarts inside the last part of a backup refresh leave no recovery backup until the next confirmed update. If three tries have already failed when an update is confirmed, one restart is enough. The same if the glasses write slower than about 50 KB/s.
- After a refresh that did not finish, about 16 MB stay taken on the glasses until a refresh succeeds or the three tries are used up, also under stock, which never frees them. The next update is then more likely to delete the recordings for room.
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
- The Display Test page has no top-app check. Behind an app that opens without hiding the menu, the page stays until its deadline (60, 120 or 300 s).

The tuner's limits are in [tuner-design.md](../docs/tuner-design.md#accuracy), those of Apple Reminders in [reminders.md](../docs/reminders.md).

### Way back

- **To 1.0.7.22.1:** C43 + 1.0.7.22.1 (`app/c43` and `fw/1.0.7.22.1`). C44 can't flash 1.0.7.22.1, so C43 goes on the phone first. This flash is untested. **Glasses runtime must say "Backup complete" in C44 before that,** because C43 can't read the status of these glasses. The steps are in [OTA.md](OTA.md#from-107222-back-to-107221).
- **To stock:** stock 1.0.7.22 from C44, while Glasses runtime shows "Backup complete" for 1.0.7.22.2 ([OTA.md](OTA.md#to-stock-10722)). This flash is untested too.

A layout that you sent stays on the glasses. 1.0.7.22.1 uses it too, but shows "Now playing" only for a song that its Music page has had from the phone in the last 30 seconds. TMG28 and stock don't read it, and 1.0.7.22.2 uses it again if it goes back on. C43 knows nothing of the last screenshot, so it doesn't delete it after 24 hours: tap Delete picture in C44 first. C40 refuses glasses on 1.0.7.22, and C39 and older don't carry stock 1.0.7.22.

What happens when a flash fails:

| The flash | The backup holds | A failed first start brings back |
|---|---|---|
| 1.0.7.22.2 onto 1.0.7.22.1 with "Backup complete" | 1.0.7.22.1 | 1.0.7.22.1 |
| 1.0.7.22.1 or stock 1.0.7.22 onto 1.0.7.22.2 with "Backup complete" | 1.0.7.22.2 | 1.0.7.22.2 |
| Any flash with another answer about the backup | An older build, an unfinished set or nothing | That older build, or nothing |

The glasses then show "Update Failed", and Glasses runtime names the firmware that came back. The details are in [recovery.md](../docs/recovery.md).

### Turning our pages off by hand

The boot guard counts starts that end in a restart within 15 minutes. After three in a row it turns these off, about 30 s after the next start: the dashboard board with its knob control, the notification card's 16 px look and its paging, music from any app with the music page's 16 px rows, our Do Not Disturb look, and screenshots. RayNeo's own pages take the place of ours. The text size stays Medium.

With a layout from the phone in use there is one step more: the start after three early restarts only sets the layout aside and draws the built-in one, and all else stays on. If that start ends within 15 minutes too, the next one turns our pages off. If only the dashboard misbehaves, use **Reset layout** on the phone's Dashboard page ([guide](../docs/dashboard.md#after-repeated-restarts)).

If one of these misbehaves, you can bring the guard to that point yourself:

1. Unfold the glasses. If you pressed the knob, for example to wake the display, don't touch it for at least one full minute.
2. Hold the knob down once until the glasses restart, about 10 seconds. If nothing has happened after 20 seconds, let go and ask the developer.
3. Do this four times, or five times with a layout from the phone in use, each within 15 minutes of a start that reached the home screen. With a dark PIN-locked start, wait about a minute; you don't need to unlock.

**Never press the knob several times and then hold it, folded or not.** Five presses and a hold is RayNeo's gesture for the factory reset. By its code the firmware ignores the gesture, but that is untested, so don't count on it.

It is not permanent. After three starts with the board off, each up for 15 minutes with at least 3 minutes of phone link, everything comes back for one try, at most twice per firmware build. If that start stays up for 15 minutes, it stays on. A restart before that turns it off again.

If the restarts keep coming with each notification, turn notification forwarding off on the phone, or [go back to stock](OTA.md#going-back).

### Build

1. Set `TURBO_APP1037` in `$TURBO_INPUTS/package.env` to the pinned RayNeo AI 1.0.37.
2. Run the gate with no cache on a clean commit: `bash scripts/turbo-gate.sh --candidate`, or `--release` for a release.
3. Package: `bash scripts/turbo-package.sh --host 1037-full --wire-log --release c44 <label>`. Without a tag `fw/1.0.7.22.2` it builds the firmware of the commit itself ([Package a candidate](README.md#package-a-candidate)). It writes `TurboIO-local-only.ipa` to `$TURBO_INPUTS/package`, or to the new folder given with `--out`, and installs nothing.

### Firmware notes

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### New in 1.0.7.22.2

- **The screenshot** (`src/dump-v1/dump_shot.c`). The glasses copy the buffer that their display controller sends to the panels, between two frames, and send it as a file. They only read that memory. Status bit 25 says that they can ([screenshot-design.md](../docs/screenshot-design.md)).
- **The song that plays** (`src/media-v1/media_song.h`). Main and the menu ask for the title that the glasses read from the iPhone, also when the Music page was never opened. It shows for as long as the song plays, goes 3 s after a pause and at once when the iPhone's link drops. A line break in a title becomes a space. A bit in the answer to the phone's question for the layout (`TB_CFG_SONG`) says that Main can show it.
- **The line in the menu** (`src/focus-v1/menu_line.h`). It is one label of ours on RayNeo's own list, between the app's name and the position bar. It shows only while the list rests on an app with something to say, and goes with the first count of the knob.
- **Large labels, RayNeo's 16 px text and more characters** (`src/font-v1`) are [below](#text-size-and-pixel-text).
- **The start of music from any app** (`src/media-v1`). A refused or failed step ends it on that connection only, and the next one starts afresh. A counter names the last such step. Only an answer that no step of ours waits for still turns it off until a restart.
- **Under a notification card** (`src/notif-v1/notif_card_up.h`) our pages get no counts of the knob, and Music and Navigation wait with turning the display off until the card is gone.
- **The wear check is gone.** Status bit 21 belonged to it and is not used again.

#### The menu, the language and the lock screens

- **The menu's ends** (`src/menu-grid-v2`). Past either end the knob hook lets stock jump to the tile next to the other end and take one of its own steps onto it, so the new app slides in the way the wheel turns. A turn that came to the end fast stops there until a new turn; a step of the phone remote goes on after a rest.
- **The menu's icons.** After stock has built a tile, its picture is replaced by our drawing at 68 px. RayNeo's nine apps are matched by their full names. In the one-app layout the icons show at full size; the grid shrinks those of RayNeo's apps, as it did RayNeo's own pictures. Apps that stock doesn't know keep their pictures. The pictures stay in flash.
- **The language.** Our pages ask RayNeo's own language setting on the glasses. A value stored by an older phone build is used only while RayNeo has set none, then English. The status answer names the language in use.
- **The lock screens' place** (`src/lock-v1`). Stock's theme gave the black cover 16 px of padding on each side; the cover now sets it to 0, which also takes away a dim scroll bar at the bottom.
- **Street names.** The trip page measures the real width of its fixed-width pixel letters before it picks the size.
- **Position corrections** (`src/media-v1`). A running song sends a state record when the iPhone's new playback info differs by more than 0.4 s; a steady song still sends none.

#### Guards and tools

- **Recorder list guard.** Stock 1.0.7.22 can't start when its list of recordings is damaged. 1.0.7.22.2 sets a list that stock refuses aside as `recordings_info.bad` and loads again; the recordings themselves are left alone.
- **Live Rewind and the lock.** Live Rewind doesn't start while the glasses are locked, and locking ends one that is running.
- **Muse and the lock.** Locking ends a running Muse voice turn, and none starts while the glasses are locked. Both rules are in [docs/lock-design.md](../docs/lock-design.md) §6a. Muse isn't offered on a mainland account; the menu then has 15 tiles instead of 16.
- **Glasses shell** (`src/shell-v1`, caps bit 22). The glasses answer a fixed set of read-only commands from Cuckoo › Settings › Developer › Glasses shell ([addon README](README.md)). `version` gives `stock=1.0.7.22 label=1.0.7.22.2`.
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

The Navigation tile opens the waiting page, which asks the phone for the map once, and again on each press. **Whether the map then appears on the glasses is untested.** It needs three things on the phone: the switch **Map without a route** under Navigation › Options, RayNeo AI in front, and a position. With the switch off, the glasses get two lines that say so, and the phone uses no location. **Map requests from glasses** in the page's ⋯ menu lists the newest requests with the time, whether RayNeo AI was in front and how far each got, never a position.

The phone answers with a scene marked "no route" (byte 3 of the scene, `src/navigation-runtime-v1/nav_runtime.c`). The page then shows the street map at the right with a ring in place of the arrow, the next intersection with its metres and the street met, and a small sign of the ways on. It has no trip line and no arrival time. After 30 s without the phone it says the data is old, and a press on an old map asks the phone again. The page closes two minutes after it opened or was last pressed. Only the tile brings it back, never the come-back of a route's page. A route that starts takes the page over. Without the phone's map, after five seconds the waiting page says "No position" and "Open RayNeo AI on the phone". Old phones never send the mark, so they see what they always did. Old glasses refuse it with BAD_PACKET before they change anything, which tells the phone.

#### Text size and pixel text

**24 px text uses the 12 px tables.** The image holds no doubled 24 px tables, which would take about 260 KB. The 24 px pair has two callbacks of its own: one doubles the measures of the 12 px glyph, so LVGL makes a draw buffer of the doubled size, and one draws each pixel of the 12 px glyph as a 2 x 2 block into that buffer. With no draw buffer it draws nothing, like the 20 px pair. `tests/font_double_test.py` compares every glyph with stored doubled tables, which `tools/font_tables.py --stored24 FILE` writes.

**Text size.** The phone chooses Small or Medium for RayNeo's pages; the default is Medium (`TML_TEXT_DEFAULT` in `src/menu-grid-v2/menu_config.h`, one line). The size decides which font stands at each size's node (`src/font-v1/font_test.c`):

| A page asks for | Small | Medium |
|---|---|---|
| 16 px | 12 px font | 16 px font |
| 18 px | 12 px font | 16 px font |
| 20 px | 12 px font | 16 px font |
| 24 px | 16 px font | 12 px font doubled |

- **The start.** Medium goes in at the one place where the pixel fonts already went in, once per boot on the LVGL thread after the first frame. Nothing runs earlier. A stored Small goes in from the 1 s timer of `src/global-remote-v1/remote_native.c` after the boot guard has decided, about 30 s after a start. When repeated failed starts have turned the guard off, the size stays Medium.
- **16 px at Medium** goes in at that same later moment, because RayNeo's font manager makes its 16 px font only when asked and stops for good when the memory has no room for it. So the module first checks for room. Without room, with the guard off, and on a page opened before that moment, 16 px text is in RayNeo's font. The 16 px font keeps the line height of RayNeo's, but its Latin letters are 8 px wide, about a quarter wider on average, so a long Latin line at 16 px wraps or is cut earlier. Chinese is as wide as before. `TIO_STOCK16_PIXEL 0` in `src/firmware_profile.h` leaves RayNeo's font at 16 px.
- **A change.** One pointer per size is swapped; a page takes the new size when it is next opened. The fonts are made once per boot and never freed, so an open page keeps a valid font.
- **Our own pages** (the dashboard, navigation, music, Focus, the tuner, the lock, My apps, our Do Not Disturb look) ask `tft_page_font` and look the same at both sizes: 16, 18 and 20 px text in turbo-px16, the 16 px font, and 24 px text in the doubled 12 px font. A row with a character that these lack, or that is too wide in them, is drawn whole in RayNeo's font. The home page of a start is drawn before the fonts are in, so it is built once more about a second after. The teleprompter's document and the notification card keep their own fonts.
- **Large text on our own pages** is in the same letters enlarged, label by label (`tft_big_font`): the 16 px font doubled for the distance to the next turn, the messages of the PIN page and the percentages of the Mac card (32 px), the 12 px font four times for Pomodoro's time and the tuner's note (48 px), and the letters of 24 px text for the camera's zoom (26 px) and a mini-app's 28 px text. So 24 and 28 px text looks the same in a mini-app. A text with a character that the letters lack, or one too wide for its place, stays wholly in RayNeo's font.
- **Simplified Chinese error pages**, and Do Not Disturb where it keeps RayNeo's look, follow the size through one call in stock's language font getter ('Call site font_zh'). In Traditional Chinese these pages keep RayNeo's font at both sizes, because our tables lack some of the characters.
- **Storage.** The size is in byte 7 of the menu layout record, next to the fast-turn level of the knob, so it survives a restart. Firmware without the text size ignores a record that carries one and takes the other bank, or the defaults. The status says bit 20 (`TD_CAP_TEXT_SIZE`); the phone that knows it goes on first.

**More scripts at 12 px.** A third 12 px table stands behind the Latin and the CJK one wherever those two are used, and is doubled at 24 px like them. It holds the 491 letters that Fusion Pixel has of Latin Extended-A and -B, Greek and Cyrillic, the hanzi of GB2312 level 1 that the CJK table lacks, and signs such as € ≈ ≤ ✓ ①; 15 of the signs are drawn for it (`assets/fonts/pixel-signs.txt`). Polish, Czech, Turkish, Greek or Russian text then matches the text around it; it is smaller than RayNeo's smooth letters. Two gaps stay: Fusion Pixel has no IPA letters, and where the table above says "16 px font", and in our own pages' 16, 18 and 20 px text, turbo-px16 draws these scripts without Latin Extended-B, apart from the Romanian ș and ț.

#### Carried over from earlier firmware

What these do for you is in the [project README](../README.md). This is how they work in the tree.

- **Music from any app** (`src/media-v1`). The glasses read the playing song from the iPhone's media service (AMS), on the link that stock's notification client (ANCS) already holds. The module swaps five words of that client's callback table, and only when the guard says on and every stock word it checks matches. A setup step has a 30 s deadline that only marks it overdue; a late answer continues the setup. When the iPhone says that its services changed, the feature pauses and resumes on the handle it has, at least 5 s apart, at most three times on a link without success and 32 times in a start. A search that ends without AMS stops the feature on that link only. A stored switch is ignored. The track and the state go to the phone as TMN1 records; read-only counters answer a TMQ1 request.
- **Commands for the playing app** (`src/media-v1`, TMQ1 op 3). The phone sends play, pause, next or previous, and the glasses write it to the iPhone, one at a time, and report the iPhone's answer. A key on the Music page goes to the phone first, which sends the command back.
- **The Music page** (`src/music-runtime-v1`). The current lyric fits in 24 px on two lines, then on four, then in 16 px on five. The track line is one line, cut with an ellipsis. A row with a character that turbo-px16 lacks draws whole in stock's 16 px font. A command shows its symbol and word for one second.
- **The dashboard board and the boot guard** (`src/board-emu-v2`). The board is drawn over stock's dashboard, which keeps running underneath, and reads stock's dashboard data when stock applies an update. It draws the layout that the phone sent, or the built-in one. With the phone's simple mode on, the board stays on top of stock's minimal clock. The guard (`tb_guard.c`) keeps its count in two files on the glasses and starts afresh with every new firmware build.
- **The stored layout** (`src/board-emu-v2`). The glasses take a layout from the phone, check it, keep it in two files and draw it, also without the phone. The files, what stops a send and what the boot guard does with a layout are in the [firmware README](../firmware/README.md#the-stored-home-page-layout).
- **The notice of wrong PINs** (`src/lock-v1`) comes back at every unlock until somebody dismisses it, with a press on the glasses or with **Dismiss** ("知道了") in Cuckoo › Glasses › Glasses lock. Later wrong tries are added to the count. A restart of the glasses drops a notice from an earlier unlock, and turning the lock off ends it. The phone's own count goes on until Dismiss there. The wait after wrong PINs has a count of its own.
- **The notification card** (`src/notif-v1`). It draws in turbo-px16, 5,022 characters made by `tools/font16_tables.py` from two explicit lists. The card is 532 px wide with square corners, the text starts under the bell, five body lines have an 18 px pitch, and the app name and the bell are at lens-mid. Suggestion items, flight cards, centred cards and the empty card keep stock's layout. The font is made at the first card after the guard's decision, never at the start. 32 symbols that are full width in the 12 px font, such as “ ” … → ℃, are 8 px wide here.
- **12 px pixel text** (`src/font-v1`). Tables made by `tools/font_tables.py` from Fusion Pixel Font stand in front of stock's 20 px and 24 px default fonts. They have their own bitmap callback, which draws nothing when it gets no buffer: stock asks for glyphs without one to warm a cache when the phone sends teleprompter documents, and drawing then would restart the glasses. The teleprompter's document text stays in stock's fonts.
- **Do Not Disturb in our art style** (`src/dnd-v1`). Stock's pages, timers and words stay. The moon, the ring and the 24 px pixel font apply in the languages whose every label our tables hold: en-US, zh-CN, es-ES, fr-FR and it-IT (`tests/dnd_coverage_test.py`). The look is decided once per overlay, when it opens. The design board is [LensDnd](../docs/design-system/screens/LensDnd.dc.html).
- **The lock, the battery pages, the charge limit and the flash copy** have their own pages: [lock-design.md](../docs/lock-design.md), [battery-design.md](../docs/battery-design.md) and [flash-dump-design.md](../docs/flash-dump-design.md).
- **Notification counts** (Cuckoo › Settings › Developer): how many notifications the glasses passed on, without their text. The phone only counts them.
- **The backup refresh** (`src/recovery-v1`). After a confirmed update the glasses renew the recovery backup from that update's own files, in a background task; new updates are refused while it runs. It runs again at an ordinary start if the last try did not finish, three times at most. Then it stops until the next confirmed update, and the kept copies of the update's files are deleted at the next start. Before it touches the old backup it stops if the new files would not fit or would probably take longer than 180 s; afterwards the limit is 360 s. "Verified" means that the files were checked by hash when they were written and are still there with the right sizes.
- **The spare Bluetooth file is not in 1.0.7.22.2.** `src/btc-fallback-v1` belongs to firmware on 1.0.6.11 and is not in `build-inputs.json` for 1.0.7.22. Its status bit 18 stays in [status-bits.json](../firmware/status-bits.json): TMG26 sends it, and the number is never used again.

#### Fonts and their licenses

The firmware's glyph tables are source in the tree at the release tag. No separate font file is published.

- **turbo-px12**, made from Fusion Pixel Font 12px Mono, and **turbo-px16**, made from GNU Unifont 18.0.02. Both are under the SIL Open Font License 1.1. The license texts are in `firmware/src/font-v1/LICENSES/`, and what was changed is in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).

## Earlier releases

Each release has annotated tags: `app/cN` for the phone build, `fw/<label>` for the firmware. The tag message gives the build commit, the hashes and the known issues of that release. The newest release is on top.

The full records are in git. C43 is in `git show app/c43:ios-addon/RELEASE.md`, C42 in `git show app/c42:ios-addon/RELEASE.md`, C41 in `git show d5bc7106:ios-addon/RELEASE.md`, C40 down to C29 are in `git show app/c41:ios-addon/RELEASE.md`. The same file at other tags has the older ones: C28 and C27 at `app/c31`, C26 at `app/c28`, C24 at `app/c26`, C21 at `app/c24`. For C20 and older there is the tag message. C43's flash steps are in `git show app/c43:ios-addon/OTA.md`, C42's in `git show app/c42:ios-addon/OTA.md`, C41's in `git show d5bc7106:ios-addon/OTA.md`, C40's in `git show app/c41:ios-addon/OTA.md`, those of older releases in the git history of [OTA.md](OTA.md).

| Phone | RayNeo AI | Firmware | Stock base | Date | Tags | ZIP SHA-256 | IPA SHA-256 |
|---|---|---|---|---|---|---|---|
| C44 | 1.0.37 (557) | 1.0.7.22.2, stock 1.0.7.22 | 1.0.7.22 | 2026-12-24 | `app/c44`, `fw/1.0.7.22.2` | `a226e85fb9df24361a3a0e1c85d0863b3435a7506ed2c1ca0da7778004f97257` | `be884cb422daa5abde1a27c5ca19d3e8881dae029e880f67bcec2f07aeb7d7f8` |
| C43 | 1.0.37 (557) | 1.0.7.22.1, stock 1.0.7.22 | 1.0.7.22 | 2026-12-24 | `app/c43`, `fw/1.0.7.22.1` | `555aa03c82c75977539c51b099603572b5b11578d32cb65924b4526cd734bb8c` | `6c129d3ed169954d1c81bf93d3ea4946acb7b24a5af73445a21d1af5991f97f3` |
| C42 | 1.0.37 (557) | TMG28, stock 1.0.7.22 | 1.0.7.22 | 2026-12-23 | `app/c42`, `fw/tmg28` | `eec2a2a7b127514b9b178fac6b30f1756c9e0e6cb52ba312df315382e46dd8f0` | `10abc814499bb465f7a0e8b210cfa96ac27147c6068437f8af18cb7ceb8da183` |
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
- C41 to C44 also carry stock Strix OS 1.0.7.22, the same ZIP as C40's.
- C21 to C39 also carry stock Strix OS 1.0.6.11: 9,447,267 bytes, SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e`.
- **A phone build flashes only the packages it carries.** To put an older firmware back, install its phone build over the app first, then flash from it. A phone build older than the firmware can refuse its status: C29 and older with TMG20, C36 and older with TMG24, C38 and older with TMG26, C40 and older with TMG27 and TMG28, C42 and older with 1.0.7.22.1, C43 and older with 1.0.7.22.2.
- All of this is for glasses on the stock base in the table. Going back from 1.0.7.22 to 1.0.6.11 is untested.

### Never flash these

Flash only a ZIP whose SHA-256 is in the table above and in its tag. `firmware/tools/phone_pins.py` takes a ZIP under a release label only when the tag `fw/<label>` records that ZIP, so no phone build of this tree can carry one of these:

- **TMG21** (`bdcdd08a74a514eeb85546e9ea60a2b1ed5e6fe2a5806ddbb4eca2b665d3fb30`): it restarts the glasses about every 24 s while the phone is connected and has teleprompter documents. C33 and C32 carried it; never install them (IPA SHA-256: C33 `db78ca7b…` with the wire log and `9ce6f3e7…` without, C32 `4dc192c0…` and `f2082f9c…`). On TMG21, Glasses runtime shows the build code that starts with `513d497d`. Deleting all teleprompter documents on the phone stops the restarts.
- **The first TMG22 ZIP** (`60df61ffceab2e8d5a3cd95290515623b50de38f45b0120d3deca9d554eb638c`): wrong text in the teleprompter.
- **Never flash the first TMG18 ZIP** (`ba0c69eb5267338f32cd28cd863bbb3cf748e9f537e88acff8a9fe4ffa446894`), built before later fixes.
- **Never flash the first TMG17 ZIP** (`dbe8cfbb7e8733ffea62f144211bd3a0ac0716f61d6f94c7c31414760d1b7b87`), built before a later fix.
- **One earlier TMG28 ZIP** (`5b0bb505…`), built before later changes.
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
5. Make the annotated tags `fw/<label>`, in lower case like `fw/tmg28` or `fw/1.0.7.22.2`, and `app/cN` on that commit, with the lines from step 1 and the hash of the IPA. From then on the packager takes the recorded ZIP from `$TURBO_INPUTS`, and only that one, and on the commit of `app/cN` it doesn't ask for a gate run.
6. Write the release's record in this file, and the line in both READMEs.

### Build an old release

Check out its tag and use that tag's own scripts and README: `git worktree add <folder> app/cN`. This tree's `build.py` and packager build only this tree and the releases in its `releases.json`. The tag's `releases.json` or README names the inputs by their paths under `$TURBO_INPUTS`. Put a copy where the tag looks for it, and don't change the tag's paths or hashes. A rebuilt firmware ZIP must have the SHA-256 in the table. For the firmware alone there is one command, run from this tree. It builds the tag's own files with the tag's `build.py`, pins and stock ZIP, also for the tags up to `fw/tmg19`, which have no toolchain container of their own:

```sh
bash firmware/toolchain/build.sh OUT --ref fw/<label>
```

This way every tag from `fw/tmg10` to `fw/tmg27` rebuilds byte for byte. `fw/tmg10` to `fw/tmg19` pin LLVM/LLD 23.1.5, and `fw/tmg20` and later 23.1.6. `fw/tmg9` pins 23.1.4, whose source hash must first be added to `firmware/toolchain/llvm-sources.json`, and its stock base is 1.0.5.5. TMG8 and older were built from `firmware-research/strix-1.0.5.5-tmgN` at their tags, and TMG2 does not rebuild to the same bytes; its tag says why. Two firmware tests compare today's font tables with the ones at `fw/tmg22`, and `phone_pins.py` reads the tags of the releases it lists, so keep the tags in your clone.

## Not included

No personal cookies, keys, signing material, private logs or phone backups. Original source follows the repository license. Third-party rights are unchanged.
