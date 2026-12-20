# Flashing TMG27 from C41

> **Step 8 opens only on your two words: TMG27's release (B12) and your yes to the flash.** TMG27 and C41 are not released yet. This guide opens nothing. It is for the day when every box under [Do not start unless](#do-not-start-unless) is ticked and you have given both words. Until then, don't start any part of the flash.

C41 is a candidate, not a release: it has no tag. Its package was built on 2026-12-18 and **installed on your iPhone on 2026-12-19 at 15:37 PST.** Your glasses run stock Strix OS 1.0.7.22 (step 6, 2026-12-18).

**The recordings rule stays:** the new firmware can't start if its list of recordings is damaged. TMG27 has a guard for that, but it counts only once TMG27 runs. You made recordings on 2026-12-19 (Life Log and Recorder). Before this flash we decide with you what happens to them. Until then don't copy, transfer or delete any, and make no new ones. The reason: 1.0.7.22 deletes all of them without asking if there is too little room for the update.

**Marks:** **[tested on the computer, not on a phone]** stands at functions of C41 that a test on the computer covers. **[built, not tested]** stands at functions that are built, but that no test covers. **[seen in pictures made by hand, not on a phone]** stands at what our own pages showed in the iPhone simulator; RayNeo's app doesn't run there. **[seen in the emulator]** names the emulator job; nothing there used the real phone app, the real Bluetooth link or the real boot loader. All of this is in C41's code at commit `2ef451756d81195113b1268b95544f14d94279fc`. Its release gate (`50-c41-package-gate`) passed on that commit, all 18 stages.

**All page texts are quoted from C41's code at that commit.** RayNeo's own texts are quoted from earlier guides and from the emulator.

## What this covers

This guide moves the RayNeo iO glasses from stock Strix OS 1.0.7.22 to TMG27, our full-feature firmware on 1.0.7.22, from the Cuckoo OS phone build C41. It is step 8 B of the plan, with step 8 A (the trial) before it and C and D (the backup refresh and the device check) after it. You do every step yourself, on your own iPhone. Agents never flash the glasses.

**Flashing is high risk:** a bad flash can leave the glasses unusable, and recovery is not guaranteed.

**Your yes to this flash includes the following risk.**

> **Stock can't show us the backup.** We rely on step 1a and on the look on the day of step 6. If the backup was lost since then, a failed first start of TMG27 has no known way out.
>
> **If TMG27 fails its first start,** the glasses go back to TMG26, with 1.0.7.22's resource files. Bluetooth then comes from TMG26's spare copy. **Without it they restart over and over, and we know no way out.** This was seen only in the emulator.
>
> **What you can do:** start with at least 80 %. From the start of the transfer until the phone has reconnected, leave the glasses unfolded, off the clip and out of the case, and don't touch the knob. A dark display is normal.

**If it doesn't go as expected, [rule 2](#rule-2-after-every-flash) applies, with its exceptions:** not reconnected 30 minutes after the restart, then the looks with the knob as written there; nobody answers for an hour, then the clip. If the glasses lost power, charge them, see [Not reconnected after 30 minutes](#not-reconnected-after-30-minutes-look-into-the-glasses). The progress may also stop before 100 %, see [Added to the rules](#added-to-the-rules).

After it, the Cuckoo OS features are back on the glasses: the board, music, navigation, the focus timer, the charge limit and the PIN lock.

## Current build: C41

C41 is RayNeo AI 1.0.37 (557) with the Cuckoo OS features and C40's recorder and flash wizard, with the wire log built in. It carries two firmware packages: **TMG27**, for glasses that run 1.0.7.22, and **RayNeo's stock 1.0.7.22**.

| | |
|---|---|
| Folder | `signed-20261218-2344-c41-tmg27-wirelog` |
| App | `TurboIO-local-only.ipa`, 478,322,700 bytes, SHA-256 `6755c1090fb803ed893daad2044c69048f32b9fa7450e84a7cf5ff46acad6146` |
| Firmware in the app | `TurboWeReadCandidate.zip` = **TMG27**, 11,104,081 bytes, SHA-256 `2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602`; `TurboStockFirmware.zip` = **stock 1.0.7.22**, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| Our addon in the app | `TurboIOPrivateAddon.dylib`, SHA-256 `dee6a89f1ac6e0fb0fa620b1b20a44f8d73ddc50b881e040e80dabdecc6de63a` |
| TMG27's build code | `d05c7eca8d0ec9ad23acfc16f96dec332f8b96fd5d9f05793ca6ccf2cd04c638`: Glasses runtime shows it as the code that starts with `d05c7eca` |
| Built from | commit `2ef451756d81195113b1268b95544f14d94279fc`, release `c41`, host `1037-full`, with the wire log |

These values come from the release gate `50-c41-package-gate` (PASS on `2ef45175`, all 18 stages) and the package job `51-c41-package`. The app, the addon and both firmware files were hashed again in the folder with `shasum -a 256`. TMG27 was built twice in two clones, byte for byte the same (`22-g6-build-3`); the build code is that job's, and TMG27 sent the same code to the emulated phone in `12-step8-r2a`. The SHA-256 must match the `c41` entry in `releases.json`.

**TMG27 is selected under Firmware to install at every launch** **[tested on the computer, not on a phone]**. Keep it. Stock 1.0.7.22 in this app is meant for the way back from TMG27, which is tested in the emulator, not on glasses: see [Going back](#going-back).

**C41 can't tell TMG27 from stock 1.0.7.22.** Both report 1.0.7.22, and the status card reads the same on both. C41 offers either package to glasses on either. So:

- **pick the package under Firmware to install by what you mean to do,** and go by the name **TMG27**. Both packages are called 1.0.7.22;
- **never send TMG27 to glasses that already run TMG27, and never send stock 1.0.7.22 to glasses that already run stock 1.0.7.22.** Neither path has been tested.

## Do not start unless

- [ ] **Step 8 A is done** ([below](#step-8-a-the-trial)): C41 installed (done, 2026-12-19, 15:37 PST), the glasses reconnected without pairing and show 1.0.7.22, login works, and one trial download said "Every file matches TMG27", without Start install. **We told you that the trial passed.**
- [ ] **The recording of step 7 has been read, and the differences it found are settled** (GAPS-1722). **C41 has had its own independent review.**
- [ ] **Checks 6 and 8 have passed** on the final TMG27: the way back from TMG27 to stock 1.0.7.22 (`r5a`, `r5b` after `r2a1`, and run 6, all with the real TMG27 and C41's real rule), and the flash copy byte for byte on TMG27.
- [x] **The test of C41's TMG27 wizard flow on the computer has passed:** commit `ea5aee44` (c41(s8-1)), job `54-c41-step8-wizard-2`, group `tmg4-wizard-1037`, run `tmg4-wizard-1037-tmg27`. It doesn't cover the Recovery backup row.
- [ ] **You allow TMG27 as a package for the phone,** after all emulator checks for step 8 have passed.
- [ ] *Already passed in the emulator, with the real TMG27 ZIP:* `12-step8-r2a` (TMG27 installs over a running 1.0.7.22), `12-step8-r2b` and `12-step8-r2c` (its first start fails, TMG26 comes back), `12-step8-r3` (the way on after that), `12-step8-r4a` and `12-step8-r4b` (a transfer that breaks off, then a whole one), TMG27's backup refresh (`21-brfjr-02-normal`, `-03-interrupt`, `-04c-failed`, `-05-newpkg`), and TMG27's start with a damaged list of recordings (`14-rep-09-rec-badlist`). All at 80 % and not charging.
- [ ] **The list of recordings:** You made recordings on 2026-12-19 (Life Log and Recorder). Before this flash we decide with you what happens to them. Until then don't copy, transfer or delete any, and make no new ones. We have decided it with you.
- [ ] **RayNeo's Health widgets are off,** and stay off while the log records. Messages with Health values to the glasses are logged in full.
- [ ] **Life Log is off,** and stays off until TMG27 runs with its guard: that is the recordings rule above.
- [ ] **Voice Wake-up is off.** It wasn't tested, and it stays off while REC is on.
- [ ] We have said that we are there.
- [ ] **You say yes to this flash, today, with the risk named above.** The yes to step 8 A doesn't cover it.

Choose a time when you can leave the glasses alone for two hours (our margin; nobody has timed this flash) and don't need them afterwards, and without calls, focus timer, navigation or camera.

## Step 8 A: the trial

C41 is installed. The rest of A is still to do, with stock still on the glasses. Nothing in it sends firmware to the glasses.

1. The glasses must reconnect **without pairing** and show **1.0.7.22** on RayNeo › Glasses › Software version, and login must work.
2. **With the download window closed,** switch Auto Update on, then off.
3. C41 is meant to send nothing to stock glasses by itself. If you tap **Refresh status** in Glasses runtime, no answer is the expected result: "No answer. That is expected with RayNeo's original firmware." If it says instead "No answer, although these glasses answered before. Check again.", that is known on your stock glasses and no fault: C41 still remembers TMG26's answers from before step 6 (see [Known limits](#known-limits)). Point 7 of [Flash](#flash) says what to tap on the day of the flash.
4. Open the window (Cuckoo › **Glasses firmware**, **Continue**, **Open download for 15 min**, **Go to RayNeo**) and do **one trial download of TMG27**. "Downloaded package" must then say "Every file matches TMG27". If the check fails because the folder still holds stock, tap Download once more with the window open. If it fails again, stop and tell us. **Don't tap Start install in this trial.**

*If anything else fails:* don't flash. The glasses haven't changed. Export the log and tell us. C40 over C41 is the way back we would try; it is untested.

## Before you start

1. Charge the glasses to **at least 80 %** and the phone well. Then take the glasses off the clip or out of the case, unfold them and keep them near the phone. **No charging during the install,** neither case nor clip. Don't plug in or unplug until they have reconnected.
2. The lock was switched off before step 5, and stock has no PIN lock. So the glasses should start without a PIN, with TMG27 and also with TMG26 after a fallback (read in the code, not run). If they ask for one all the same, press the knob once and enter the PIN, or use Cuckoo › Glasses › Glasses lock in C41.
3. Keep RayNeo's App Store app away, on this and every other phone or tablet. Never delete the RayNeo app. Never tap Unpair, Unbind, Remove or Forget This Device.
4. **REC must be on.** The red mark at the top left reads **录制** in Chinese. If it isn't there, open Cuckoo › **Wire log**, switch on **Record channel traffic** and **Start recording at launch**, close RayNeo completely and open it again. The mark must come back by itself.
5. **Don't use the assistant, live captions or proactive AI** until we have the log of this flash. While the wire log records, the file can contain what is said to them, and Health values.
6. **Check that the log really records.** REC only says that recording is switched on. With the glasses connected and the download window closed: open Cuckoo › **Wire log** and note the number of records. Open RayNeo › Glasses › **Software version** once, wait until it shows 1.0.7.22, tap nothing there, and go back to Cuckoo › **Wire log**. **The number must have risen.** If not: no flash, tell us.
7. **You made recordings on 2026-12-19 (Life Log and Recorder). Before this flash we decide with you what happens to them. Until then don't copy, transfer or delete any, and make no new ones.** The reason: 1.0.7.22 deletes all of them without asking if there is too little room for the update.

## Three rules

### Rule 1: restarting the glasses with the knob

> Unfold the glasses. **No press shortly before the hold:** if you pressed the knob, for example to wake the display, don't touch it for at least one full minute. Then hold it down **once**, without a press first, until they restart.
>
> **Never press five times and then hold: that is the factory reset, folded or not.** Never hold the knob while the glasses are folded. PIN forgotten or refused? Stop and tell us. Don't reset the glasses.
>
> Afterwards they may restart once or twice more by themselves; leave them alone.

On our builds for Strix OS 1.0.6.11 the hold takes about 10 seconds. Nobody has measured it on newer versions. Count to 20 once (our choice), let go, and don't hold again. **If the display was dark, that was the one restart,** whether you saw anything or not: wait the 30 minutes of rule 2. If the display was on and nothing changed, stop and tell us.

### Rule 2: after every flash

> 1. **Leave RayNeo open and don't touch the glasses until the phone has reconnected.** No restart, no power-off, no case, no clip. The only exception for the clip is below: nobody answers. **Reconnected counts only after the glasses have restarted:** they may connect for a moment before that. Didn't see a restart? Wait 30 minutes from the end of the transfer. If they are connected then, go on with 2; if not, with 4.
> 2. **Then close RayNeo completely (swipe it away) and open it again.** Not earlier.
> 3. Look at the version, and keep the glasses connected for 5 more minutes.
> 4. **Not reconnected 30 minutes after they restarted? Look at the phone first:** unlocked, next to the glasses, Bluetooth on. Then look into the glasses, as below. 30 minutes is our choice, not a measured time.

**Start a flash only after we have said that we are there, and with at least 80 %.**

**You told us and nobody answers?** After one hour, put the glasses on the charging clip, unfolded, not in the case, and leave them there. Earlier only if you can see that the battery is down to 20 %. Don't press the knob. **Never during an install:** not while the small pair of glasses shows moving marks.

A dark display is normal. To look, press the knob once, briefly, and wait 5 seconds. Still dark: wait a minute and press once more. No further presses.

| The glasses show | What you do |
|---|---|
| Home screen, PIN screen, "Update Failed", or any other page | **No restart, no new flash.** Photograph it, export the log, tell us |
| **A logo or a small pair of glasses that stays** | No restart, no new flash. **Tell us at once. Don't wait it out:** an empty battery acts like a restart |
| They restart again and again: more than three times after the first restart (our choice) | Film it, tell us |
| **Nothing, after both presses** | **First leave the knob alone for at least one full minute. Then** restart them **once** by rule 1. Wait another 30 minutes. Still not reconnected: stop, no second restart, tell us |

"Update Failed" shows for about 3 seconds only. If you didn't see it, the glasses may still have fallen back. A logo that stays can also be glasses that restart without end.

### Rule 3: a transfer that stops

> **Before the transfer started,** nothing was flashed. Export the log and tell us.
>
> **After it started, for any reason** (a call, the app closed, the link lost, "Stopped: …"), the glasses may have all files and install by themselves. So rule 2 applies. If the app was closed, open it again. Then look at the version, export the log and tell us. **No second try before our answer.**
>
> If you didn't see them restart, count the 30 minutes from the moment the transfer stopped. Not sure whether it had started? Act as if it had.
>
> **Tapped Start install by mistake, also in a trial?** If Cuckoo's Install row says "Installing", let it run: don't cancel, close, fold or switch off. Then rule 2, and tell us. **Tap Start install only once per authorization.**

### Added to the rules

- After each flash or restart, check that your last changes to the settings are still there.
- **RayNeo's progress hasn't moved for 30 minutes?** Act as if the transfer had stopped: rule 3. 30 minutes is our choice, not a measured time.
- **The connection is lost right at the end, or the progress stops at 90 %?** The glasses may still install by themselves. **Follow rule 3: don't start again, and keep your hands off the glasses.** They may connect for a moment and then restart: that short connection isn't the end. *(Seen once in the emulator, with a test image in place of TMG27, sent to glasses on 1.0.7.22.)*
- **The glasses turn out to be folded or on the clip in the middle of an install?** Leave them as they are. Rule 2 applies.
- **RayNeo may close by itself just as the glasses restart for the install:** a crash in RayNeo's own code while the link drops (seen on 2026-12-16 with C39 and TMG26). The install is not affected. Open RayNeo again; the install check finishes after the glasses reconnect. Rule 2 goes on.
- **RayNeo reports a problem?** Look at the Install row in Cuckoo too, because only Cuckoo shows "Stopped: …". The row cuts a long reason short; tap **Check** in the step bar to see all of it. Photograph both, and tap nothing else. If RayNeo says "try again" or asks you to connect the glasses in the Bluetooth settings: don't.
- **"Stopped: …", but the glasses stay connected and never restart:** wait out the 30 minutes of rule 2 all the same. Then look at the version, export the log and tell us. No restart, no second try. After those 30 minutes they may go on the charging clip.
- **Nothing on the display, and you wonder whether the battery is empty?** you can't tell the two apart from outside, and a dark display alone is no sign of lost power. So rule 2 comes first: the two looks, the one restart, another 30 minutes. Then stop and tell us. Charge them earlier only if you saw the battery run low, or if the glasses went dark while the small pair of glasses or the logo was showing.
- **A factory reset doesn't remove the glasses lock,** as far as we read the firmware. Nobody has tried it on glasses.

### Stop and tell us when

- the app asks you to **pair**, or shows an error about the app, a certificate or an identity. Don't pair, don't log out;
- the update page offers **anything but the package you picked**. Don't tap it;
- the version or the build code isn't the one that this guide names;
- Glasses runtime says **"Running on the spare Bluetooth file"**;
- the glasses restart on their own, or lose the phone and don't come back;
- the glasses **lost power** during a transfer, an install or the first start. This is the one time to charge them before they have reconnected: charge them until they start by themselves, then leave them alone. Tell us whatever version they show. Don't flash again before our answer.

**Never** delete the RayNeo app, open RayNeo's App Store app, or change a setting to get past a refusal.

## Flash

The wizard's TMG27 flow is **[tested on the computer, not on a phone]** (commit `ea5aee44`, job `54-c41-step8-wizard-2`): no installer reading, never "already runs", the version read on this connection, and the authorization bound to the connection, with the texts for a first and a second dropped connection. **The Recovery backup row (point 7) is [built, not tested]:** that test doesn't cover it.

1. Open Cuckoo › **Glasses firmware**. Under **Firmware to install** it must say **TMG27**. If it says Stock 1.0.7.22, pick TMG27. A change of the choice closes the download window and sends the wizard back to its first step, Check. The card must read **Ready to continue**, with "TMG27 package: Verified on this phone", "Local download source: Running", "Transfer protection: On", "Auto Update off: Off" (that is the right state), and "Start recording at launch: On". Checks that have passed are folded: tap "… checks passed" to see them. **REC must be on before you open this page, and stay on.**
   - The card's line for the glasses reads "Read · TMG27 accepts it" on stock and on TMG27 alike. It doesn't tell you what the glasses run.
   - **Don't switch Auto Update on and off again.** You did it in step 8 A.
   - If anything is under **Needs you**, or the card says "Firmware install is off", stop and tell us.
2. Tap **Continue**, then **Open download for 15 min**, then **Go to RayNeo**. RayNeo offers an update only while the window is open.
3. In RayNeo › Glasses › Software version, read the offer first. It must name **TMG27**: "Cuckoo OS TMG27 PRIVATE EXPERIMENT". Stock and TMG27 are both called 1.0.7.22, so go by the name. If it says "Stock 1.0.7.22" or names anything else, don't tap. Take a screenshot and stop.
4. Tap Download. RayNeo may use the files from the trial and be ready at once. Wait for "Ready to install". **Don't tap Start install yet.** Go back to Cuckoo.
5. "Downloaded package" must read "Every file matches TMG27". If the check fails because the folder still holds stock, tap Download once more with the window open. If it fails again, stop and tell us. If this row or the row "RayNeo's download folder" names files that don't belong to this build, see [Folder already in use](#folder-already-in-use-文件夹已被占用). If it says "The folder can't be read. …": **don't install.** Take a screenshot, tap **Export logs** on the Wire log page, send us both and wait.
6. Tap **Install** in the step bar. "Glasses version read" must read "Read · TMG27 accepts it". If it reads "Read it on the RayNeo firmware page", tap **Fix**, open the Software version page once and come back. The version must have been read **on this connection** **[tested on the computer, not on a phone]**. If the page says "These glasses already run …", stop and tell us.
   - **There is no "Read installer mark" row for TMG27.** C41 asks for no installer reading here **[tested on the computer, not on a phone]**. If that row stands there, the stock package is selected: stop, don't authorize, tell us.
7. **Recovery backup.** The wizard asks for one extra tap here, because stock glasses can't show their backup. That is expected.
   - Tap **Check glasses** once and wait a few seconds. Expected: "No answer. That is expected with RayNeo's original firmware."
   - Then tap **Go on without checking**. A sheet asks "Go on without a complete backup?" and says "Cuckoo OS doesn't know whether these glasses have a complete recovery backup. If this install fails, they may fall back to an older version, or to nothing." Tap **Go on without checking** in the sheet.
   - **Any real answer about a backup** ("The recovery backup is complete.", "… is for an older version …", "… is not complete.", "Wait for the recovery backup to finish. …" or "Cuckoo OS can't tell whether the recovery backup is complete."): **stop, don't authorize.** Stock doesn't answer, so the glasses may not run stock. Screenshot, tell us.
   - "No answer, although these glasses answered before. Check again.": that is known on your glasses: C41 still remembers TMG26's answers from before step 6. Tap **Check again** once. If it says the same, tap **Go on without checking** only if **Refresh status** in Glasses runtime showed no TMG code (the expected "No answer. That is expected with RayNeo's original firmware."). Any real answer about a backup, or any TMG code: stop, screenshot, tell us.
   - "Reading status…", or "The question is still on its way. …": do what it says. "The glasses can't answer now. …": unfold the glasses, unlock them if they ask, close any app on the lens, then **Check again**.
8. **Wait for the connection.** Keep the glasses near the phone and wait **one minute** after RayNeo shows them as connected. If the page shows "Bluetooth is still connecting. Keep the glasses near the phone and wait until this text is gone, then tap Authorize install. If it is still here after five minutes, stop and send the log.", wait until it is gone. **Authorize install stays tappable while that text shows; don't tap it then.** If they reconnect in between, wait the minute again. **If the text is still there after five minutes: don't authorize, stop, send us the log.**
9. **Last chance to stop without any effect.** Are the glasses at **80 % or more,** connected, unfolded and **not** charging? Then tap **Authorize install**. The sheet asks "Install TMG27 on these glasses?" and says "Allows one firmware transfer. Keep the glasses at 80 percent or more and connected until RayNeo finishes. Recovery is not guaranteed." If it names anything but TMG27, cancel and stop. Otherwise tap **Authorize**. The row reads "Authorized · tap Start install in RayNeo". It allows one transfer, for 15 minutes, and only on this connection: if the link drops before you start, the authorization ends. Tap Start install right after it.
10. Tap **Go to RayNeo**, then **Start install** on the Software version page. **Tap it only once per authorization.** If it fails at once, see [If the gate refuses](#if-the-gate-refuses-or-the-transfer-stops).
11. Leave RayNeo open and in front, and the phone awake. Don't take calls, don't switch apps, don't touch the glasses. The Install row reads "Installing · N parts verified" if you look into Cuckoo, but you don't need to.
12. RayNeo finishes, and the glasses restart. **Note the time.** Then [rule 2](#rule-2-after-every-flash). If the transfer stops, [rule 3](#rule-3-a-transfer-that-stops).

To cancel before point 10, tap **Revoke authorization**. After Start install, don't cancel.

## The first start

[Rule 2](#rule-2-after-every-flash) applies. The wizard says "When the glasses restart, leave RayNeo open until they have reconnected. Then close RayNeo completely, open it again and tap Refresh status once in Glasses runtime." Close RayNeo only after they have reconnected, so that the log has the first reconnect.

**What you may see:** we expect the same order as in step 6. **None of it has been seen with TMG27,** and an update sent to a running 1.0.7.22 has been seen only in the emulator. "Update Completed, Strix OS 1.0.7.22" wouldn't tell TMG27 from stock.

| | What the glasses may show |
|---|---|
| 1 | "Receiving update..." with a bar |
| 2 | "Your glasses will restart to finish the update" |
| 3 | A small pair of glasses with three moving marks, then dark. The installer is working |
| 4 | RayNeo's logo |
| 5 | "Update Completed, Strix OS 1.0.7.22", for about 3 seconds |
| 6 | The home screen, then dark |

If TMG27 fails, the glasses should bring TMG26 back by themselves and show "Update Failed" for about 3 seconds instead of row 5. If you didn't see it, they may still have fallen back.

**First, before anything else on the phone:** after the flash the glasses must advertise and the phone must reconnect, with no Bluetooth-core panic in the log. If not: stop, don't flash, send us the log.

### After rule 2

Close RayNeo completely and open it again, wait until RayNeo shows the glasses as connected, and one minute more. Unfold them. Then open Cuckoo › Glasses runtime and tap **Refresh status** once.

| After rule 2 | What it means | What you do |
|---|---|---|
| Connected, 1.0.7.22, and Glasses runtime shows the code that starts with **`d05c7eca`** (TMG27's) | It worked | [C: let the backup refresh](#c-let-the-backup-refresh-first) |
| Connected, 1.0.7.22, and after a tap on **Refresh status** Glasses runtime says "No answer. That is expected with RayNeo's original firmware." | Probably nothing was installed, and stock still runs. An empty page before the tap says nothing | Stop, tell us. **Don't send TMG27 again before our answer** |
| Connected, **1.0.6.11** | The glasses fell back to TMG26. The knob doesn't move the menu selection, and only Recorder would open: known, no new fault. **Don't open Recorder, captions or the assistant:** nobody has tried a recording in this state. Some pictures, sounds or maps may be wrong. The clock page did appear in the emulator. Cards weren't tried | **Stop. No new flash until we tell you.** See [If the glasses fell back to TMG26](#if-the-glasses-fell-back-to-tmg26) |
| Not connected; home screen, board or PIN screen | A firmware runs. The PIN screen can be TMG26 or TMG27 | No restart, no new flash. Photograph it, tell us |
| Not connected; "Update Failed" | TMG26 came back | The same |
| Not connected; a logo or a small pair of glasses that stays | Not known. It can also be glasses that restart without end | No restart, no new flash. **Tell us at once, don't wait it out:** an empty battery acts like a restart |
| They restart again and again (more than three times after the first) | We know no way out | Film it, tell us |
| **Not connected; nothing after both presses** | The firmware's side, or only the display | **First leave the knob alone for at least one full minute. Then** restart them **once** by rule 1. Wait another 30 minutes. Still not reconnected: stop, no second restart, tell us |
| A request to pair, or an error about the app, a certificate or an identity | Not known | Don't pair, don't log out. Take a screenshot and tell us |
| Any code that the table doesn't name, or "Running on the spare Bluetooth file" | Not known | Stop, screenshot, tell us |

### Not reconnected after 30 minutes: look into the glasses

Look at the phone first, as rule 2 says. Then look into the glasses: one short press, and at most one more a minute later. Then go by the rows "Not connected" in the table above.

If the new firmware never finished its start, the one restart of rule 1 brings TMG26 back. If it did, it only starts again.

**There is no version page in the glasses** that we know of. The version shows only in row 5 above and on the phone.

**If the glasses lost power** during the transfer, the install or the first start, charge them until they start by themselves, then leave them alone until the phone has reconnected. This is the one time to charge them before that. Tell us whatever version they show.

**Don't reach for the App Store app.** It replaces C41, you have to pair again, and it may move the glasses to 1.0.8. It is the very last resort, and only after you have talked to us.

## C: let the backup refresh first

**No device check and no restart before it has finished.** TMG27 copies itself into the recovery backup. Keep the glasses connected. In this order: open Glasses runtime in C41 and tap **Refresh status**; the code shows that it is TMG27. Unlock the glasses if they are locked. Tap **Refresh status** once more; now the state of the backup shows.

**"Backup complete"** is the word for a verified backup. It means: it is the backup of the build that runs, it was checked by hash when it was written, and its files are still there with the right sizes. **It opens no flash step: only COMPLETE from the computer tool does, as before.** TMG26's "Backup looks complete" is another text, for another check. The refresh counts as unproven until we have read its run time from your glasses. *[Seen in the emulator: `21-brfjr-02-normal` (normal), `-03-interrupt` (cut by a restart), `-04c-failed` (failed), `-05-newpkg` (a new package after it), with the real TMG27 ZIP.]*

| It says | What you do |
|---|---|
| **"Backup complete"** | Go on with D |
| "Backup in progress" or "Backup stalled", less than 8 minutes after the phone first showed it in this connection. The page says: "Wait for the recovery backup to finish. This can take up to 8 minutes." | Wait |
| "Backup in progress" or "Backup stalled", 8 minutes or more after the phone first showed it in this connection | **Don't start a firmware update. Restart the glasses once and wait 8 minutes. If it still doesn't say "Backup complete", don't restart again; tell us.** Restart by rule 1 |
| "Backup not complete", at any time | **Don't start a firmware update. Restart the glasses once and wait 8 minutes. If it still doesn't say "Backup complete", don't restart again; tell us.** Restart by rule 1 |
| "Older version's backup", which TMG27 never sends | **Don't flash anything,** even though the glasses would take it. Until this is fixed, a failed update falls back to an older build, or to nothing. Tell us |
| Anything else, or no answer | **No restart, no flash.** Wait 15 minutes, close RayNeo completely, open it again and look once more. Still the same: tell us |

*Known limit:* if a refresh hangs inside a stock file call, updates stay refused until it returns or the glasses restart; a restart lets updates in again.

## D: the device check

Only after "Backup complete".

- **Menu and all pages** (15 tiles, or 16 if RayNeo enabled Muse on your glasses; both are right), board, notifications, **fonts,** in English and Chinese: menu titles, page labels and a notification card draw whole, with no boxes and no missing or cut characters. If one doesn't, send us a picture. Fonts were last checked in the emulator on an older test image, not on TMG27.
- Then the lock (switch it on again first), battery hold and charge limit, music, Do Not Disturb, and Live Rewind: with the glasses unlocked, start it and end it yourself; then lock them, and it must not start.
- **New in C41 and TMG27:** the lock page shows **"Head motion: on"** or **"Head motion: off since restart"**; Glasses runtime shows the result of a read-only check for a wear chip, which only reads and changes nothing; TMG27 is to fix its Recovery backup line, so that "Cannot tell" from running out of time goes; and C41 no longer holds the teleprompter list. The exact words on the pages may still change.
- **Head motion, what is known:** it has run in host tests and is in the emulator image; nobody has seen it work on glasses with 1.0.7.22. The glasses may not count motion while the screen is dark (not proven). **If the glasses lock while you wear them, open the lock page and send us a picture before you unlock from the phone.**
- **End Live Rewind and Muse yourself before you lock the glasses.** Don't rely on the lock to switch the microphone off: TMG27 is written to end both when it locks, but nobody has shown it yet.

*If something is wrong:* the plan, part 4, "If the full-feature build misbehaves". Then step 9: copy the flash again.

## After the flash

1. Cuckoo › Wire log: REC is still on. Tap **Export logs** once the glasses have reconnected and C has started. Old files are deleted when the log gets too large, and this one holds the flash.
2. Send us the log, a screenshot of the version page and of Glasses runtime, and the time when the glasses restarted. If you saw them reconnect, add when that was.
3. **No recording of any kind on the glasses, and no transfer or delete of recordings, until we have read that TMG27 runs with its guard.** Life Log stays off.
4. After each flash or restart, check that your last changes to the settings are still there. Starting an update switches Do Not Disturb off. Switch it on again afterwards if you want it.
5. Keep Auto Update off. Don't tap Download on the Software version page, whatever it offers.

## If the gate refuses, or the transfer stops

**Go by what Cuckoo's Install row says, not by RayNeo's message.** RayNeo only says that it failed. Whether anything went to the glasses shows on our page: Cuckoo › Glasses firmware, step **Install**. If the page opens on another step, tap **Install** in the step bar.

**One repeat in all, then stop.** Only the first two rows and the row for "The 15 minutes are over" allow one more try, together, not one each.

| What you see | What it means | What you do |
|---|---|---|
| **You haven't tapped Start install,** and the Install row says: "The connection to the glasses changed, so the authorization ended. Nothing was installed this time. Keep the glasses near the phone and wait one minute. Then read the version again with Fix in the row above, and authorize again." | Nothing was flashed. The link dropped, or the glasses' second connection came up | **Once more and only once:** wait one minute, read the version again with **Fix**, check that "Glasses version read" says "Read · TMG27 accepts it" and that the Recovery backup row is settled as in point 7, then wait for the connection as in point 8. The row then says "Not authorized yet. Tap Authorize install." Authorize, and tap Start install as before. Tell us afterwards |
| **You tapped Start install,** RayNeo's install failed, and the Install row says the same text | The start itself was refused. No start command and no firmware went to the glasses *(read in the code, not run)* | The same as in the first row, **once more and only once** |
| "The connection changed a second time, so this authorization ended too. Nothing was installed. Do not authorize again. Export the log, send it and wait for an answer." | The page counts this itself | Do what it says. **No further try** |
| "The glasses now report something else about their firmware, so the authorization ended. Nothing was installed. Check the rows above, and authorize again only when each one is done." | Nothing was installed. The glasses' version answer changed | **No repeat.** C41 can't tell TMG27 from stock, so we read the log first. Screenshot, export the log, wait for our answer |
| "The glasses refused the update. Nothing was installed. Close RayNeo completely and open it again, then check the recovery backup." | The glasses said no before any part was sent | **No repeat.** Screenshot, export the log, wait for our answer |
| "The 15 minutes are over. No install was started and nothing was sent to the glasses. To install, authorize again." | Nothing was sent | **One repeat, inside the one-repeat budget above:** settle the rows as in the first row, authorize again, and tap Start install right after it. Tell us afterwards |
| **You tapped Start install,** and the Install row says only **"Not authorized"**, without a reason | Not known. The time may have run out, or RayNeo was ended in the middle of a transfer, which iOS can do without you noticing. Then parts may be on the glasses | **No repeat.** [Rule 3](#rule-3-a-transfer-that-stops), as if the transfer had started. Screenshot, export the log, send us both and wait |
| **The Install row says "Stopped: …" or "Installing",** and RayNeo reports a failure | The start had passed. Parts may already have been sent, and the glasses may install by themselves | **No repeat.** [Rule 3](#rule-3-a-transfer-that-stops). Screenshot, export the log, wait for our answer |
| **The transfer stops after it started, for any other reason:** a call, the app closed, the link lost | The same | The same |
| Any other message in the wizard before Start install, or any other text in the Install row | Before Start install nothing was flashed | Don't change any setting to get past it. Screenshot, export the log, wait for our answer |

**Note for the agents.** Read in the code at `2ef451756d81195113b1268b95544f14d94279fc`, not tried on a phone. `ios-addon/ExperimentalOTAFlash.m`, unless another file is named.

- Lines 601-607, `TIOOTAVersionFits`: TMG27 (target 1.0.7.22) fits glasses on 1.0.7.22 only when the version was read on this connection (`here`). Lines 608-611, `TIOOTAInstallerCheckNeeded`: only a STOCK package asks for the installer reading, so TMG27 never does. Lines 612-614, `TIOOTAAlreadyRuns`: only a STOCK package whose accepted versions don't name the reported one, so TMG27 never says "already runs". Covered by `tests/Tmg1722FlashTests.m` (group `flash`, release gate `50-c41-package-gate`).
- Line 655: every package of a newer version than 1.0.6.11 binds the grant to the connection. Lines 577-596, `TIOOTAFlashObserveLink`: any link change but a plain "still connected" ends an unused grant (`EndGrant`).
- Lines 522-529, `EndGrant`: a contradicting version answer gives `ota.version.changed`; a dropped link gives `ota.version.dropped` when no installer reading was asked (TMG27), and `ota.installer.droppedAgain` from the second drop since launch. A drop before Bluetooth LE was up doesn't count.
- Line 479: a disconnect, unbind or unpair call by the app clears the version read and ends an unused grant.
- Lines 562-576, `TIOOTAFlashObserveEvent`: a type-1 reply counts only if some package accepts its OsVersion, OtaValidationConfirmed is YES and a deviceId is present. Only the version string is compared: nothing tells TMG27 from stock (INBOX, ruling 4).
- `OTAWizardModel.m` lines 144-145: "Bluetooth is still connecting. …" is only said; `canAuthorize` stays as it is.
- `OTAWizardModel.m` lines 129-130 and `OTAWizardLook.m` line 41: on the 1.0.37 host, authorizing needs a settled Recovery backup row.
- `ExperimentalOTAFeed.m` line 278: the offer's name is "Cuckoo OS TMG27 PRIVATE EXPERIMENT".

Never relax a version, hash or authorization check.

## Folder already in use (文件夹已被占用)

C41 checks RayNeo's download folder itself: it names every file there that doesn't belong to this build, before and after the download, and then the install stays closed. The row says "Files that don't belong to this build: … Don't install: it would be refused. Nothing was deleted. Tap Export logs on the Wire log page, send us the log, and wait for our answer."

**The known stop: RayNeo's own old downloads,** files named `thirdapk_<md5>.zip`. C41 doesn't recognise them and stops on them, as C40 did on 2026-12-18. Nothing is flashed then.

1. Don't install. Take a screenshot of the row.
2. Don't delete the app. Export the wire log (Cuckoo › Wire log › **Export logs**) and send it to us with the screenshot. It can hold device identifiers and message contents: share it only privately, never in a public issue.
3. If the row names only `thirdapk_<md5>.zip` files: we send you the removal script, as on 2026-12-18; it backs them up first. Don't remove them without it. Then go on from point 4 of [Flash](#flash), with a new download. Any other name: don't remove anything; wait for our answer.

## Going back

**The way back from TMG27 to stock 1.0.7.22 is tested in the emulator, with the real TMG27, not on glasses** **[seen in the emulator]**. Stock 1.0.7.22 went over C41's real path from both installer copies (`12-step8-r5a-bk27`, `12-step8-r5b-bk27`), and when stock's first start was cut, TMG27 came back from its own backup (`12-step8-run6`).

**Take it only while Glasses runtime shows "Backup complete" for TMG27, and tell us before you take it.** With "Backup in progress", "Backup stalled" or "Backup not complete", don't go back; tell us. Any other state: stop and tell us too. Why: after a failed refresh the backup is still TMG26's, and a refresh tries again at the next start. Nobody has tried the way back in that state.

Look in two places, right before you send stock, on the same connection:

1. **Cuckoo › Glasses runtime › Refresh status.** The **Recovery backup** row must say **"Backup complete"**, with the reason "This is the backup of the version the glasses run. Its contents were checked when it was written, and all files are still there with the right sizes." It must also show TMG27's code, the one that starts with `d05c7eca`.
2. **Cuckoo › Glasses firmware, step Install, row Recovery backup,** with Stock 1.0.7.22 picked. Tap **Check glasses**. It must say **"The recovery backup is complete."** Only then is no "Go on" button offered, and none is needed.

| C41 shows | What you do |
|---|---|
| Glasses runtime: "Backup complete". Wizard: "The recovery backup is complete." | The way back may go on, **on our word** |
| "Backup in progress" or "Backup stalled". The wizard says "Wait for the recovery backup to finish. This can take up to 8 minutes." | Don't send anything. Follow the table in [C](#c-let-the-backup-refresh-first) |
| "Backup not complete", "Backup looks incomplete" or "Backup missing". The wizard says "The recovery backup is not complete." | **Stop, tell us.** This is the state of a refresh that failed |
| "Older version's backup". The wizard says "The recovery backup is for an older version. …" | **Stop, tell us** |
| "Backup looks complete", "Cannot tell", "Not checked" or no answer. The wizard says "Cuckoo OS can't tell whether the recovery backup is complete." or "No answer. …" | **Stop, tell us.** None of these says that TMG27's backup is complete |
| The wizard offers **Go on anyway** or **Go on without checking** | **Don't tap it.** Stop, tell us |

**"1.0.7.22" doesn't tell you which firmware runs.** RayNeo's own and ours both say it, on the glasses and in the app. Only three looks together do: the version, Glasses runtime after **Refresh status**, and the menu on the glasses. Our tiles come after RayNeo's.

**Never send stock 1.0.7.22 to glasses that already run stock 1.0.7.22,** and never TMG27 to glasses that already run TMG27.

**If TMG27 works and its refresh is verified,** a failed later update returns to TMG27. Flashing stock 1.0.7.22 doesn't refresh the backup.

### If the glasses fell back to TMG26

TMG26 runs, and nothing is urgent. **Don't flash anything before our answer,** also if the app would let you. We read the log first. **After any fallback the installer mark is read first, before anything is flashed.**

**After a fallback in step 8 the menu looks stuck. That is known, and it is no new fault:** you turn the knob, but the selection stays on Recorder, so only Recorder can be opened. The glasses run TMG26 with the other version's picture files. Turning more or restarting doesn't help. The next flash that we agree on brings the right files; don't flash on your own.

**Don't open Recorder, captions or the assistant.** If you press in the menu by mistake, Recorder opens. Small dots may show for about 3 seconds, then the menu comes back. Don't press again. If Recorder stays open, leave the glasses alone and tell us.

TMG26 may have to go on once more first, and C41 can't send it. That takes a **recovery version of the app,** which carries only TMG26. **You decided on 2026-12-16: it is built only if a flash actually falls back,** when you say so. If TMG27 itself gave up in its first start, the installer mark B means: stop and tell us.

## Known limits

- **"No answer, although these glasses answered before"** can show on your stock glasses, because C41 still remembers TMG26's answers from before step 6. Only a C41 authorization clears that memory. Go by point 7 of [Flash](#flash). Later: C41 is to clear it itself.
- **C41 can't tell TMG27 from stock 1.0.7.22.** The status card reads the same, and it offers either package to glasses on either. Pick by intent and by the name; never the same package again onto the same firmware. Later: C41 is to tell them apart and refuse the same package again.
- **RayNeo's own old downloads** (`thirdapk_<md5>.zip`) stop the install, see [Folder already in use](#folder-already-in-use-文件夹已被占用).
- **The stock 1.0.7.22 package has no note in the wizard's picker.** It is the way back from TMG27, which is tested in the emulator, not on glasses.
- **On 1.0.37 the floating Cuckoo button** lies over RayNeo's photo picker and share sheet and takes a tap there; don't tap it there.
- **The wire log doesn't mask every name:** one with three or more words after a dot, such as `token.a.b.c=`, stays readable. Send the log only to the private folder; we read it only after it has been cleaned.
- **A backup refresh that hangs** inside a stock file call keeps updates refused until it returns or the glasses restart.

## Not yet confirmed on a device

- Anything of C41 on glasses: the wizard's TMG27 flow, the Recovery backup row on stock glasses, the gate during a TMG27 transfer.
- TMG27 itself on glasses: its first start, its build code on Glasses runtime, its backup refresh and how long it takes, head motion on 1.0.7.22.
- The way back from TMG27 to stock 1.0.7.22.
- Whether real glasses install by themselves when the phone is gone after the last file.

## Seen in the emulator

**With the real TMG27 ZIP `2ab6d60e…`, stock 1.0.7.22 running and TMG26 `ba125d71…` in the backup, at 80 % and not charging:** TMG27 sent by the emulated phone, installed and confirmed (`12-step8-r2a`); its first start cut off, and TMG26 came back (`12-step8-r2b`); TMG27 giving up by itself, and TMG26 came back (`12-step8-r2c`); the way on after that fallback: the installer word read, TMG26 sent once more, stock 1.0.7.22 installed (`12-step8-r3`); a transfer to running 1.0.7.22 that broke off half way, then a whole one (`12-step8-r4a`, `12-step8-r4b`); TMG27's backup refresh, normal, cut by a restart, failed, and a new package after it (`21-brfjr-02-normal`, `-03-interrupt`, `-04c-failed`, `-05-newpkg`, on an emulator binary that isn't promoted yet); TMG27's start, restart, menu, music, Do Not Disturb, head motion and a damaged list of recordings (`14-rep-01-start` to `14-rep-09-rec-badlist`).

**The way back with the real TMG27 ZIP, over C41's real path:** stock 1.0.7.22 sent and confirmed from installer copy A (`12-step8-r5a-bk27`) and from copy B (`12-step8-r5b-bk27`); stock's first start cut off, and TMG27 came back from the backup its own refresh wrote (`12-step8-run6`). Their start states, with TMG27's refreshed backup, were made on the emulator binary that isn't promoted yet.

**With a test image in place of TMG27:** the same from installer copy B (`12-step8-t2ab`, `t2bb`, `t3bb`), the way back to stock (`t5a`, `t5b`), and the connection lost right after the last file (`t4c`).

Not covered in the emulator: the real phone app, the real Bluetooth link, the real boot loader, a power loss, and lists of recordings from real glasses.
