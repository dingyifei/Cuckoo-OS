# Flashing stock Strix OS 1.0.7.22 from C40

C40 was released on 2026-12-18, with the tag `app/c40`. There is no `fw/` tag: C40 carries no firmware of ours. On 2026-12-18 the owner flashed stock Strix OS 1.0.7.22 from C40 with this guide; what was seen is under [Confirmed on a device](#confirmed-on-a-device).

**The recordings rule stays:** the new firmware can't start if its list of recordings is damaged. So from this flash until TMG27 runs with its guard, make no recording of any kind on the glasses, and don't transfer or delete recordings.

**Marks:** **[tested on the computer, not on a phone]** stands at functions of C40 that a test on the computer covers. **[built, not tested]** stands at functions that are built, but that no test covers. **[seen in pictures made by hand, not on a phone]** stands at what our own pages showed in the iPhone simulator; RayNeo's app doesn't run there. All of this is in C40's final code, commit `afabdb8240cffaaff2375229420fa1088ab60e07`. C40's release gate (`09-c40-release-gate-3`) repeated the tests on that commit and passed on 2026-12-18 at 10:18:02, all 18 stages, none skipped.

**All page texts are quoted from C40's final code,** commit `afabdb8240cffaaff2375229420fa1088ab60e07`.

## What this covers

This guide moves the RayNeo iO glasses from TMG26 on Strix OS 1.0.6.11 to stock Strix OS 1.0.7.22, from the Cuckoo OS phone build C40. You do every step yourself, on your own iPhone. Agents never flash the glasses.

**Treat it as one-way.** Nobody has tried going back to 1.0.6.11. Flashing is high risk: a bad flash can leave the glasses unusable, and recovery is not guaranteed.

**Your yes to this flash includes the following risk.**

> **The risk in step 6:** if the glasses lose power at one of a few short moments of the switch to 1.0.7.22, they can lose a small note in their storage that says which files belong to the new version. In our emulator they then restarted over and over and never came back to Bluetooth, and we know of no way out. We think this is very unlikely, but nobody has measured it on real glasses.
>
> **When it matters most:** from the moment the transfer reaches 100 % and the glasses restart by themselves, until they have restarted and the phone shows them as connected again.
>
> **What you can do:** start with at least 80 %. From the start of the transfer until then, leave the glasses unfolded, off the clip (the steps were tested without a charger) and out of the case, and don't touch the knob. A dark display is normal.

**If it doesn't go as expected, [rule 2](#rule-2-after-every-flash) applies, with its exceptions:** not reconnected 30 minutes after the restart, then the looks with the knob as written there; nobody answers for an hour, then the clip. If the glasses lost power, charge them, see [Not reconnected after 30 minutes](#not-reconnected-after-30-minutes-look-into-the-glasses). The progress may also stop before 100 %, see [Added to the rules](#added-to-the-rules).

After it, the glasses run RayNeo's original firmware: no board, music page, navigation, focus timer, charge limit or PIN lock until TMG27.

## Current release: C40

C40 is RayNeo AI 1.0.37 (557), with the wire log built in. **It holds only RayNeo's own firmware and no TMG.** So it can't put TMG26 or any other Cuckoo OS firmware on the glasses, and there is no way back in it.

| | |
|---|---|
| Folder | `signed-20261218-1019-c40-stock10722-wirelog-3`, label `c40-stock10722-wirelog-3` |
| App | `TurboIO-local-only.ipa`, 466,915,602 bytes, SHA-256 `45de29a398760a2d10f80ed50ea14c37eb3121b9e3565fcc9e86cedad0d60a59` |
| Firmware in the app | exactly one: `TurboStockFirmware.zip`, stock 1.0.7.22, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b`. No TMG |
| Our addon in the app | `TurboIOPrivateAddon.dylib`, SHA-256 `c2d6bfe7dc27f4eee42b5a903f8145a8abb6aaff0e0e688c23a0bcbaadbf4c7f` |
| Built from | commit `afabdb8240cffaaff2375229420fa1088ab60e07` (tag `app/c40`), release `c40`, profile `ios1037` |

These values come from the packaging job `09-c40-package-3` (PASS, 2026-12-18 10:19:55); the app and the addon were hashed again with `shasum -a 256`. **The C40 packages made on 2026-12-16 at 17:54 and at 21:06 (`-wirelog-2`) are superseded: never install them again.** C40 `-wirelog-3` was installed on 2026-12-18. Before you install it, compare the folder's name and the app's SHA-256 with the release record.

**What changed in C40 since that package:**

- **The floating Cuckoo button has its own layer** above RayNeo's screens. With `-wirelog-2` it was missing on RayNeo AI 1.0.37. It hides only over a RayNeo alert and while Cuckoo is open.
- **Authorize no longer starts anything else of ours.** On RayNeo AI 1.0.37, a tap on **Authorize** started our music player and a diagnostics file in the background. Now it starts neither. It still refuses while a Glasses runtime read is running. Nothing was flashed then; see the last row in [If the gate refuses](#if-the-gate-refuses-or-the-transfer-stops).
- **The wire log masks more.** It also hides the value after a name such as "serial number" or "API key" written with a space. **Known limit:** a name with three or more words after a dot, such as `token.a.b.c=`, isn't masked. So we read a log only after it has been cleaned.

C40 was released on 2026-12-18, with the tag `app/c40`.

The glasses must report Strix OS 1.0.6.11 for this flash. **On glasses that already run 1.0.7.22, C40 installs nothing.** The page then says: "These glasses already run Strix OS 1.0.7.22. There is nothing to install." **[tested on the computer, not on a phone]** If you see that before this flash: stop, tell us. The SHA-256 must match the release record and the `c40` entry in `releases.json`. That entry is at the tag `app/c40`.

## Do not start unless

- [ ] Step 5 is done, we have read its log, **and we told you that it passed,** the app's certificate included. We also told you that nothing in the log about the connection keeps step 6 closed, and that the connection stayed quiet for long enough: 3 minutes, or what the manager decided from the log. (We assume 1 minute for your three taps, times three; it isn't measured.) Only this one pair of glasses is near the phone. *On 2026-12-18 the owner went on to step 6 before we had read the step-5 log.*
- [ ] TMG26 is still the last firmware flashed, the backup checker said COMPLETE, the area tool said RIGHT, and the glasses said installer copy A. No transfer was started since, broken-off ones included: otherwise stop. *You flashed TMG26 on 2026-12-16; the glasses then said copy A, the backup checker COMPLETE and the area tool RIGHT with area A in use (both areas hold TMG26's `bt_controller.bin`, `dd935af2…`; `flash-copies/20261216-check_resource.txt`, SHA-256 `7e99a49749256ed5696b694b2edcf3fb89901e2621e5ae4ca96d1ceb5057b8fa`), and Glasses runtime showed the code `c6f61124` with no Bluetooth line.*
- [ ] The emulator checks for step 6 have passed with TMG26 `ba125d71…`. *Passed:* check 2 (`12-step8-r1x2`, at 80 % and without a charger); recovery checks A, C and E, and B is done; check D, also from installer copy B (`12-step8-t3bb`, with a test image in place of TMG27); run 1 (`12-step8-f1`); run 3 (`12-step8-f3r5`, which repeated the failed `12-step8-f3r4` with a right list); run 5 (`12-step8-f5`); the connection check (`12-step8-link`, `12-step8-t2a`). *Passed later with the real TMG27 ZIP:* `r2a`, `r2b`, `r2c`, `r3`, `r4a` and `r4b`, and the backup refresh (check 13); `r3c` was replaced by a point after a fallback. *Passed on 2026-12-16:* `12-step8-f6a` and `12-step8-f6b`, a transfer broken off on the way and then a second whole one, with TMG26 as the old firmware, at 80 % and not charging. Run 2 (step 6 from area B) isn't needed: your area tool found area A in use.
- [ ] **The list of recordings:** our questions about it are answered, and the manager agrees, with a rule: **from step 6 until TMG27 runs with its guard, no recording of any kind on the glasses** (Voice Memo, Life Log, a meeting, a call) **and no transfer or delete of recordings.** The pass of run 3 alone doesn't open step 6.
- [ ] TMG27 and C41 are ready and their checks have passed. *Done before the flash on 2026-12-18; TMG27 and C41 are not released.*
- [ ] **The glasses lock is off.** You switched it off in C39, before C40 was installed (step 5, A2), and the page said "Off". Check it again today: the glasses must not ask for a PIN when you press the knob once after they have lain unused since yesterday. If they ask, the lock was forgotten: **stop, don't flash, tell us.** C40 can't switch it off.
- [ ] Recordings are copied off the glasses: they have arrived in the RayNeo app, and you can play the newest one there.
- [ ] **RayNeo's Health widgets are off,** and stay off while the log records. Messages with Health values to the glasses are logged in full.
- [ ] **Life Log is off,** if you use it. It wasn't tested in the emulator, because it opens the glasses' microphone chip and the emulator doesn't have that. The tile Life Log is in the menu on the glasses; Cuckoo writes "Lifelog". Where exactly it is switched off, there or in RayNeo's app, isn't checked. **Leave it off after the flash too, until TMG27 runs with its guard:** that is the recordings rule above.
- [ ] **Voice Wake-up is off,** because it couldn't be tested. The wake word ("Hey RayNeo") is called **Voice Wake-up** in RayNeo's app; the way to that switch isn't checked either. After the flash you can switch it on again, but not while REC is on.
- [ ] We have said that we are there.
- [ ] You say yes to this flash, today, with the risk named above.

Choose a time when you can leave the glasses alone for two hours (our margin; nobody has timed this flash) and don't need them afterwards.

## Before you start

1. Charge the glasses to **at least 80 %** and the phone well. 80 % is our choice, and it holds for every flash. Then take the glasses off the clip or out of the case, unfold them and keep them near the phone. **No charging during the install,** neither case nor clip. Don't plug in or unplug until they have reconnected.
2. **The glasses lock must be off,** see [Do not start unless](#do-not-start-unless). Why: the PIN file survives RayNeo's own firmware, so TMG27 would be locked with the old PIN at its very first start, and nobody has run that case. Stock itself has no PIN lock. **A factory reset doesn't remove the lock either,** as far as we read the firmware; nobody has tried it on glasses.
3. Keep RayNeo's App Store app away, on this and every other phone or tablet. Never delete the RayNeo app. Never tap Unpair, Unbind, Remove or Forget This Device.
4. **Look at the backup once more,** with TMG26 running for more than 5 minutes and the wizard still closed. Open Glasses runtime and tap **Refresh status**. It must say "Backup looks complete" and the code that starts with `c6f61124`, and have no Bluetooth line. That is TMG26's code (`ba125d71…`), the one your glasses showed after the TMG26 flash on 2026-12-16. If it says anything else, or nothing: no flash, tell us. **On your glasses TMG26 says "Cannot tell" here,** because its check stops after half a second; TMG27 is to fix it. **So the backup counts as good only if all four hold,** as in step 6 of the plan, "On the day", point 2:
   - (a) your step 1a copy: `check_backup.py` said COMPLETE against TMG26's ZIP `ba125d71…`, and `check_resource.py` said RIGHT, area A (done, 2026-12-16);
   - (b) no transfer to the glasses since that copy;
   - (c) today, after **Refresh status**: a code that starts with `c6f61124`, and no Bluetooth line;
   - (d) today, the Recovery backup row says "Backup looks complete", or **"Cannot tell" only with 0 missing, 0 failing a check and fewer present than listed,** (a check that ran out of time leaves files unchecked; "Cannot tell" with every listed file present means stop) as on 2026-12-16 at 13:55 ("7 listed · 3 present · 0 missing · 0 fail a check"), and the reason "Something could not be checked the way the installer checks it."

   **Any number missing or failing, any other reason, "Backup looks incomplete" or "Backup missing": stop, no flash, send us a screenshot.** The page advises against this tap just before a flash, because an unanswered question would block the wizard. Here it is wanted: you close RayNeo completely in the next point, and that clears it. Don't tap it again after that.
5. Close RayNeo completely and open it again. This matters: an unanswered question from point 4 keeps the wizard from authorizing. The red REC mark must come back by itself. If it doesn't, open Cuckoo › Wire log, switch on **Record channel traffic** and **Start recording at launch**, and repeat this step.
6. **Don't open Glasses runtime again** from now on. It sends a small file that would get into the recording of the flash.
7. **Don't use the assistant, live captions or proactive AI** until we have the log of this flash. While the wire log records, the file can contain what is said to them, and Health values.
8. **The glasses must have been on for at least 6 minutes** before you go on. The wizard then reads once more which installer copy is in use: see point 7 of [Flash](#flash). You start that reading yourself, with one tap. Don't tap it earlier.
9. **Check that the log really records.** REC only says that recording is switched on. The glasses are connected, and the download window is still closed.
   - Open Cuckoo › **Wire log** and note the number of records.
   - Open RayNeo › Glasses › **Software version**. If that page was still open, leave it and open it again. Wait until it shows 1.0.6.11. **It must offer no update.** Don't tap anything there, and leave Auto Update off. If it offers one: stop, tell us.
   - Go back to Cuckoo › **Wire log**. **The number must be at least 5 higher.** If not: no flash, tell us. Why 5: opening that page also makes our own update server write two records, so a small rise proves nothing.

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
- **RayNeo closes by itself when the glasses restart for the install?** Open it again; rule 2 goes on. That happened once, with C39 in step 1a, inside RayNeo's own code, and the glasses installed all the same.
- **RayNeo reports a problem?** Look at the Install row in Cuckoo too, because only Cuckoo shows "Stopped: …". The row cuts a long reason short; tap **Check** in the step bar to see all of it. Photograph both, and tap nothing else. If RayNeo says "try again" or asks you to connect the glasses in the Bluetooth settings: don't.
- **"Stopped: …", but the glasses stay connected and never restart:** wait out the 30 minutes of rule 2 all the same. Then look at the version, export the log and tell us. No restart, no second try. After those 30 minutes they may go on the charging clip.
- **Nothing on the display, and you wonder whether the battery is empty?** you can't tell the two apart from outside, and a dark display alone is no sign of lost power. So rule 2 comes first: the two looks, the one restart, another 30 minutes. Then stop and tell us. Charge them earlier only if you saw the battery run low, or if the glasses went dark while the small pair of glasses or the logo was showing.
- **A factory reset doesn't remove the glasses lock,** as far as we read the firmware. Nobody has tried it on glasses.

## Flash

1. Open Cuckoo › **Glasses firmware**. The card must read **Ready to continue**: "Stock 1.0.7.22 package: Verified on this phone", "Local download source: Running", "Transfer protection: On", "Auto Update off: Off", and "Start recording at launch" on. **REC must be on before you open this page, and stay on:** the list of files in RayNeo's download folder gets into the log only while it records. The mark is red, at the top left, and reads **录制** in Chinese **[seen in pictures made by hand, not on a phone]**. The recorder and the mark are in C40's addon (the packaging job read the wire log out of the new package); no test shows the mark on a phone. It covers the top of the back button; taps go through it (read in the code). You have done point 9 of [Before you start](#before-you-start) since you last opened RayNeo. Checks that have passed are folded: tap "… checks passed" to see them. Under the firmware choice the page says: "This build holds only RayNeo's firmware and no TMG, so there is no way back to Cuckoo OS in it. The recovery backup on the glasses stays TMG26's." **[tested on the computer, not on a phone]**
   - **Don't switch Auto Update on and off again** as in earlier guides. You did it in step 5, and a complete package is already on the phone.
   - If "Auto Update off" is under **Needs you**, or any other check is, stop and tell us.
2. Tap **Continue**, then **Open download for 15 min**, then **Go to RayNeo**. You need this even though step 5 downloaded the package: RayNeo offers an update only while the window is open.
3. In RayNeo › Glasses › Software version, read the offer first. It must say **"Stock 1.0.7.22"**. If it names anything else, don't tap. Take a screenshot and stop.
4. Tap Download. RayNeo may use the files from step 5 and be ready at once. Wait for "Ready to install". **Don't tap Start install yet.** Go back to Cuckoo.
5. "Downloaded package" must read "Every file matches Stock 1.0.7.22". If it shows a red cross, stop. If this row or the row "RayNeo's download folder" says "Files that don't belong to this build: …" or "The folder can't be read. …" **[tested on the computer, not on a phone]**: **don't install,** it would be refused. There is no delete button, and you don't remove anything yourself. Take a screenshot, tap **Export logs** on the Wire log page, send us both and wait for our answer.
6. Tap **Install** in the step bar. "Glasses version read" must read "Read · Stock 1.0.7.22 accepts it". If it reads "Read it on the RayNeo firmware page", open the Software version page once and come back. If it says "These glasses already run Strix OS 1.0.7.22. There is nothing to install.": stop, tell us.
7. **Read installer mark.** **Start this point only when you are ready to tap Start install right afterwards:** points 7 to 9 belong together, without a pause. **Before it, keep the glasses near the phone and wait one minute after RayNeo shows them as connected.** Their second connection may come up in that time, and that would end an authorization you haven't used yet. If they reconnect in between, wait the minute again. The row stands on the same step. The glasses are unlocked, connected, unfolded and off the charger. Tap **Read** once and wait a few seconds.

   | The row says | What you do |
   |---|---|
   | **"A is in use. The install can go on."** | Go on with 8, without a long pause |
   | **"B is in use. Do not install anything. …"** | **Don't install.** Send us a screenshot |
   | "The mark says neither A nor B. …" | **Don't install.** Send us a screenshot |
   | "The glasses started less than five minutes ago. …" | Wait until they have been on for 6 minutes, then tap **Read** again |
   | "Unlock the glasses first." | The glasses lock is still on, so this flash stays closed. **Stop, tell us** |
   | "The glasses did not answer. Wait one minute, then tap Read once more. If there is still no answer, stop and send a screenshot of this page." **[tested on the computer, not on a phone]** | Do what it says. It also stands there when the glasses answered but the part never arrived whole. Still no answer: **don't install** |
   | Anything else, also if it asks you to restart the glasses, or it still isn't read | **Nothing read means no install.** Send us a screenshot |

   **Authorize install** stays closed until the row says A. The A is good only for this connection: if the link drops or you close the app before you authorize, it is gone and you tap **Read** again.

   **It can also end although nothing dropped** **[tested on the computer, not on a phone]**. The glasses have two connections to the phone, and the second one may come up a little later. C40 can't tell that from a new connection and asks again, to be safe. **If an authorization ends on its own: keep the glasses near the phone, wait one minute, then read the mark again.** RayNeo may show "connected" already when only the first connection is up, so that alone isn't enough. See [If the gate refuses](#if-the-gate-refuses-or-the-transfer-stops).
8. **Last chance to stop without any effect.** Are the glasses at **80 % or more,** connected, unfolded and **not** charging? Then tap **Authorize install**, read the sheet, and tap **Authorize**. The sheet says: "Keep the glasses at 80 percent or more and connected until RayNeo finishes." **[built, not tested]** The row reads "Authorized · tap Start install in RayNeo". It allows one transfer, for 15 minutes. Tap Start install right after it: the row doesn't show when the time is over.
9. Tap **Go to RayNeo**, then **Start install** on the Software version page. **Tap it only once per authorization.** If it fails at once, see [If the gate refuses](#if-the-gate-refuses-or-the-transfer-stops): only there is a second tap allowed, after a new authorization, and only one.
10. Leave RayNeo open and in front, and the phone awake. Don't take calls, don't switch apps, don't touch the glasses. The Install row reads "Installing · N parts verified" if you look into Cuckoo, but you don't need to.
11. RayNeo finishes, and the glasses restart. **Note the time.**

To cancel before point 9, tap **Revoke authorization**. After Start install, don't cancel.

## The first start

[Rule 2](#rule-2-after-every-flash) applies. What follows is what this firmware shows.

The wizard says "When the glasses restart, leave RayNeo open until they have reconnected." Close RayNeo only after they have reconnected, so that the log has the first reconnect.

You don't have to watch the display. If you do look, this is the order. The texts may be in Chinese.

| | What the glasses show | Seen |
|---|---|---|
| 1 | "Receiving update..." with a bar | In the emulator |
| 2 | "Your glasses will restart to finish the update" | In the emulator |
| 3 | A small pair of glasses with three moving marks, then dark. The installer is working | **Not seen.** The picture is in the update file |
| 4 | RayNeo's logo | In the emulator |
| 5 | **"Update Completed, Strix OS 1.0.7.22"**, for about 3 seconds | In the emulator |
| 6 | The home screen with the clock, then dark | In the emulator |

If the new firmware fails, the glasses should bring the old one back by themselves and show "Update Failed" for about 3 seconds instead of row 5. If you didn't see it, they may still have fallen back.

### They have reconnected

| The phone shows | What it means | What you do |
|---|---|---|
| **1.0.7.22** | It worked | [After the flash](#after-the-flash) |
| **1.0.6.11** | The glasses fell back to TMG26, or nothing was installed | **Stop. Don't flash again.** Export the log and tell us. The glasses run TMG26 normally, nothing is urgent, and we prepare the next step before anything is flashed again |
| A request to pair, or an error about the app, a certificate or an identity | Not known | Don't pair, don't log out. Take a screenshot and tell us |

### Not reconnected after 30 minutes: look into the glasses

Look at the phone first, as rule 2 says. Then look into the glasses: one short press, and at most one more a minute later.

| The glasses show | What it means | What you do |
|---|---|---|
| RayNeo's home screen, or "Strix OS 1.0.7.22" | The new firmware started. The problem is on the app's side | **No restart, no new flash.** Photograph it, export the log, tell us |
| The PIN screen, the Cuckoo board or "Update Failed" | TMG26 came back | **No restart, no new flash.** Photograph it, export the log, tell us |
| **A logo or a small pair of glasses that stays** | Not known. It can also be glasses that restart without end | No restart, no new flash. **Tell us at once, don't wait it out:** an empty battery acts like a restart |
| Anything else, such as a pairing page | Not known | **No restart, no new flash.** Don't pair. Photograph it, export the log, tell us |
| They restart again and again: more than three times after the first restart (our choice) | We know no way out | Film it, tell us |
| **Nothing, after both presses** | The firmware's side, or only the display | **First leave the knob alone for at least one full minute. Then** restart them **once** by rule 1. Wait another 30 minutes. Still not reconnected: stop, no second restart, tell us |

If the new firmware never finished its start, this one restart brings TMG26 back. If it did, it only starts again.

**There is no version page in the glasses** that we know of. The version shows only in row 5 above and on the phone.

**If the glasses lost power** during the transfer, the install or the first start, charge them until they start by themselves, then leave them alone until the phone has reconnected. This is the one time to charge them before that. Tell us whatever version they show. If they only restart over and over, it may be the risk named at the top: film it, tell us.

**Don't reach for the App Store app.** It replaces C40, you have to pair again, and it may move the glasses to 1.0.8. It is the very last resort, and only after you have talked to us.

## If the gate refuses, or the transfer stops

**Go by what Cuckoo's Install row says, not by RayNeo's message.** RayNeo only says that it failed. Whether anything went to the glasses shows on our page: Cuckoo › Glasses firmware, step **Install**. If the page opens on another step, tap **Install** in the step bar.

**After a failed Start install there is one case for a repeat:** the Install row says "The connection to the glasses changed, so the authorization ended. Nothing was installed this time. …". **Anything else means no repeat,** also "Not authorized" without a reason.

**One repeat in all, then stop.** The first two rows allow one more try together, not one each. The page shows the same text the second time and doesn't count for you. The second time: take a screenshot, tap **Export logs** on the Wire log page, send us both and wait for our answer.

| What you see | What it means | What you do |
|---|---|---|
| **You haven't tapped Start install,** and the Install row says: "The connection to the glasses changed, so the authorization ended. Nothing was installed this time. Keep the glasses near the phone and wait one minute. Then tap Read in the row above, and authorize again." **[tested on the computer, not on a phone]** | Nothing was flashed. The link dropped, or the glasses' second connection came up | **Once more and only once:** wait one minute, tap **Read**, go on only with A. The row then says "Not authorized yet. Tap Authorize install." Authorize, and tap Start install as before. If "Glasses version read" has no check mark any more, open the Software version page first and come back. Tell us afterwards. **The same again: stop,** as above the table |
| **You tapped Start install,** RayNeo's install failed, and the Install row says the same: "… Nothing was installed this time. …" | The start itself was refused. No start command and no firmware went to the glasses *(read in the code by two readers, not run)* | The same steps as in the first row, **once more and only once.** Tell us afterwards. **The same again: stop,** as above the table |
| **You tapped Start install,** and the Install row says only **"Not authorized"**, without a reason | Not known. The time may have run out, or RayNeo was ended in the middle of a transfer, which iOS can do without you noticing. Then parts may be on the glasses | **No repeat.** [Rule 3](#rule-3-a-transfer-that-stops), as if the transfer had started. Screenshot, export the log, send us both and wait. We can see in the log whether a start went through, and tell you when to go on |
| **The Install row says "Stopped: …" or "Installing",** and RayNeo reports a failure | The start had passed. Parts may already have been sent, and the glasses may install by themselves | **No repeat.** [Rule 3](#rule-3-a-transfer-that-stops). Screenshot, export the log, wait for our answer |
| **The transfer stops after it started, for any other reason:** a call, the app closed, the link lost | The same | The same. **C40 can't copy the flash. Don't put C39 back** |
| Any other message in the wizard before Start install, or any other text in the Install row | Before Start install nothing was flashed | Don't change any setting to get past it. Screenshot, export the log, wait for our answer |

**Note for the agents.** Read in the code of `6dc401c2`, not tried on a phone; the lines named here are the same at `263d7e92eb0d3f2d7661f133f9571b6a89d9b99e` and at `afabdb8240cffaaff2375229420fa1088ab60e07`, which changes none of these files. `ios-addon/ExperimentalOTAFlash.m`, unless another file is named. The second row is confirmed by c40-gate-reader (`c40-work/features-gate-review/REPORT-2.md`, question 6 of the addition), with the limit that the start itself was refused.

- Line 294: the reason is set only when an authorization ends **unused,** at stage 1. Once a transfer has started, nothing is set. Line 245 clears it at each new authorization.
- Line 274: without an authorization the start command (type 4) is refused, and so are types 5 to 7: version, file list and firmware pieces. Lines 505 and 506 are where every update message from RayNeo passes.
- Lines 269 and 273: questions still go through then: version, battery, transfer state (types 1, 2, 11, empty) and the package's size (type 3). So the right sentence is "no start command and no firmware", not "nothing".
- The version in the first row: a changed connection (line 535) doesn't touch the version that was read. A disconnect, unbind or unpair call by the app clears it (line 450).
- Third row, why it has no repeat (c40-gate-reader): a start after the 15 minutes is refused with nothing sent (line 276), but the owner can't know that this is what happened. The clock is `systemUptime` and stands still while the iPhone sleeps, so after 20 minutes on the wall the authorization can still be valid and the start goes through.
- The same row also stands there after a restart in the middle of a transfer: `OTAWizardModel.m`, lines 128 and 129, "and then parts may have been sent". The page is new each time the owner comes back from RayNeo, so it keeps no trace of it.
- The page opens on the Install step by itself only when a reason was recorded and the downloaded package is whole (`OTAWizardModel.m`, lines 131 and 134). After the 15 minutes it opens on the Download step.

Never relax a version, hash or authorization check.

## Folder already in use (文件夹已被占用)

On RayNeo AI 1.0.21 this was RayNeo reusing another package's files in its download folder. C40 checks that folder itself: it names every file there that doesn't belong to this release, before and after the download, and then the install stays closed (point 5 of [Flash](#flash)). **[tested on the computer, not on a phone]**

On 2026-12-18 it stopped on two of RayNeo's own old downloads, files named `thirdapk_<md5>.zip` (stock 1.0.6.11 and 1.0.5.12). C40 knows older versions only by their `Strix_OS_<version>` names; C41 is to recognise these files by their hash. Nothing was flashed.

1. Don't install. Take a screenshot of the row.
2. Don't delete the app, and don't move, edit or remove RayNeo's files before our answer.
3. Export the wire log (Cuckoo › Wire log › **Export logs**) and send it to us with the screenshot. It can hold device identifiers and message contents: share it only privately, never in a public issue.

## After the flash

1. Once the glasses have reconnected, close RayNeo completely and open it again, if you haven't yet. REC must come back by itself. The Software version page shows **1.0.7.22**. Don't tap Download there, whatever it offers.
2. The glasses show RayNeo's own menu. Cuckoo OS features and the PIN lock are gone. That is right.
3. Cuckoo › Wire log: REC is still on. Tap **Export logs** now, **before you start step 7**. Old files are deleted when the log gets too large, and this one holds the flash.
4. Send us the log, a screenshot of the version page, and the time when the glasses restarted. If you saw them reconnect, add when that was.
5. Wait for our word, then go on with step 7 of the plan. Keep Glasses runtime closed: a tap there would get into the recording.
6. **No recording of any kind on the glasses, and no transfer or delete of recordings, until TMG27 runs with its guard.** Life Log stays off.

After each flash or restart, check that your last changes to the settings are still there. **Look at three that weren't tested:** Life Log, Voice Wake-up and the double press of the crown. You switched the first two off before the flash, so they should still be off. Only look; leave Life Log off. Starting an update switches Do Not Disturb off. Switch it on again afterwards if you want it.

Until TMG27: start no update, not even one that you mean to cancel. A transfer started on 1.0.7.22 can erase the last 1.0.6.11 resource files. Keep Auto Update off.

**You copied your recordings off before step 6 and have made none since. Don't copy any off now. If you did make one, stop and ask us.** That holds until TMG27 runs with its guard, also before the flash of TMG27 in step 8 and before a second try. The reason to have them on the phone already: if there is too little room for an incoming update, 1.0.7.22 deletes **all** recordings on the glasses without asking. This is read in the firmware, not seen. In a saved run the update needed 17 MB and 67 MB were free, so it shouldn't happen on fairly empty glasses; we don't know how full yours are.

## Known limits

- **Glasses that already run 1.0.7.22:** the page says "There is nothing to install.", but the card still shows "Ready to continue" and **Continue** stays active. It only opens the download step. **Authorize install** stays off, so nothing can be installed. Planned for C41.
- **The wire log doesn't mask every name:** one with three or more words after a dot, such as `token.a.b.c=`, stays readable. Send the log only to the private folder; we read it only after it has been cleaned.
- **A false stop on RayNeo's own old downloads** (`thirdapk_<md5>.zip`), see [Folder already in use](#folder-already-in-use-文件夹已被占用). Planned for C41.
- **In Chinese,** the rows "Glasses version read" and "Downloaded package" on the Install step end in "…", because the name of the package is long. The check marks are right. Planned for C41.
- **On a screen 320 points wide (Display Zoom) with the largest text size,** the top of the row "Read installer mark" and the end of its text can be cut. Choose a smaller text size before the flash if you use both settings. Planned for C41.

## Going back

**There is no tested way back to 1.0.6.11.** The glasses go back by themselves only if 1.0.7.22 fails its first start. After that start has worked, it stays until you flash something else, and C40 can't do that: on glasses with 1.0.7.22 it installs nothing.

**Before a flash that starts on stock 1.0.7.22, don't copy any recordings off,** see [After the flash](#after-the-flash).

If they fell back to TMG26, don't flash again before our answer. **After any fallback the installer mark is read first, before anything is flashed.** We tell you when and with which app.

C39 is no way back either: it doesn't accept glasses on 1.0.7.22, and whether its app connects to 1.0.7.22 is not known. If C40 doesn't work with the new firmware, wait for a corrected C40.

## Confirmed on a device

- **2026-12-18, C40 and stock 1.0.7.22** (C40 IPA `45de29a3…`, stock ZIP `2f040d67…`). The owner installed C40 over RayNeo AI 1.0.37 at 18:18 PST, and the floating Cuckoo button showed. The owner flashed stock 1.0.7.22 from it, from a launch at 18:42:58. RayNeo's download folder had 0 unexpected files before and after the download. Inside the download window the local source offered "Stock 1.0.7.22" and served it. The installer mark was read, the install was authorized, and C40's gate validated all 372 of RayNeo's transfer frames (18,598,632 bytes) and refused none, with no stops. The link was lost at about 18:48:19 and was back at about 18:49:11. From 18:49:52 RayNeo reports the glasses on `01.00.07.0022` and offers no update. Source: the cleaned wire logs and C40's gate file read from the phone (2026-12-18 18:54:19).
- **Known issue on that day:** at 18:26 C40 stopped on two of RayNeo's own old downloads, see [Folder already in use](#folder-already-in-use-文件夹已被占用). The owner backed them up and removed them, and the flash went on with 0 unexpected files.
- The flash steps of the earlier guides worked for every firmware release from TMG15 to TMG26. The dated list is in this file's git history.

## Not yet confirmed on a device

- Step 5 as written: the login, the counter check (0, then 1 after one status question), push messages, Sign in with Apple and Health. The owner went on to step 6.
- The answer to RayNeo AI's certificate call: the cleaned logs don't keep it.
- The installer's signs in the flash log (the changed file list, the resource note): not read.
- Step 7, the recording after the flash: not run.
- Any way back from 1.0.7.22 to 1.0.6.11.
- What C40's page says on glasses that already run 1.0.7.22.

## Seen in the emulator

**Seen in the emulator, with an emulated phone and stock 1.0.6.11 as the old firmware:** a whole update to 1.0.7.22; the fallback after a failed first start; a transfer that broke off half way; a new update after each of these two. In these runs the glasses counted as plugged in, and that the phone came back after a restart is no evidence by itself, because of a fault of the emulator.

**Seen in the emulator with TMG26 `ba125d71…` as the old firmware:** a whole update to 1.0.7.22, at 80 % and without a charger (`12-step8-r1x2`); the fallback after a first start that the test cut off (`12-step8-f1`), and the same update sent once more after it (`12-step8-f1a`); the update on glasses with user files and a right list of recordings (`12-step8-f3r5`; its first try, `12-step8-f3r4`, failed on the list that we had made up); the way on from installer copy B, with a test image in place of TMG27 (`12-step8-t3bb`); and the lost word for the resource area (`12-step8-f5`: restarts without end, as described at the top). Short starts of stock 1.0.7.22, 60 seconds each (`12-step8-wa` to `12-step8-wi`, `12-step8-w4a` to `12-step8-w7`), showed which lists of recordings it starts with and which make it crash. Older runs with TMG26 used the ZIP `572ed6d3…`, which differs from `ba125d71…` only in two known changes. A transfer that broke off on the way (`12-step8-f6a`: 6,683,916 of 18,598,632 bytes sent; nothing was installed, and TMG26 kept running and started with Bluetooth after a restart), and a second whole one after it (`12-step8-f6b`: 1.0.7.22 installed and confirmed, and the backup stayed TMG26's).

Not covered in the emulator: the real phone app, the real Bluetooth link, the real boot loader, a power loss, and lists of recordings from real glasses.
