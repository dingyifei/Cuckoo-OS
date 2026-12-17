# Flashing Cuckoo OS firmware

## What this covers

This guide flashes firmware onto the RayNeo iO glasses from the Cuckoo OS phone build, through RayNeo's own updater. You do every step yourself, on your own iPhone. Agents never install the app or flash the glasses. Flashing is high risk: a bad flash can leave the glasses unusable, and recovery is not guaranteed.

## C39 + TMG26

C39 carries two firmware packages. You pick one in the wizard: TMG26, or stock Strix OS 1.0.6.11.

| Package | ZIP | SHA-256 |
|---|---|---|
| TMG26 (selected at every launch) | `StrixOS-1.0.6.11-CuckooOS-TMG26-CANDIDATE-NOT-APPROVED.zip` | `ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650` |
| Stock 1.0.6.11 | `Strix-OS-1.0.6.11-members-canonical.zip` | in [RELEASE.md](RELEASE.md#earlier-release-c37--tmg24) |

The name of TMG26's ZIP keeps `CANDIDATE-NOT-APPROVED` although the release is approved. The SHA-256 and the release line below decide, not the name.

C39 + TMG26 was released on 2026-12-16, with the tags `app/c39` and `fw/tmg26`.

**Install C39 first, then flash TMG26.** C38 and older refuse TMG26's status.

The glasses must report Strix OS 1.0.5.12 or 1.0.6.11. Both packages install Strix OS 1.0.6.11. Flash only these two ZIPs. Each SHA-256 must match the [release record](RELEASE.md#c39--tmg26) and the `c39` entry in `releases.json` at the tag `app/c39`. C39 carries both, so there is nothing to fetch from anywhere else. C39 cannot flash TMG25 or older ([Going back](#going-back)).

The hashes, the known limits and the device status are in [RELEASE.md](RELEASE.md). Locked glasses can be flashed; the update runs while they are locked. At a release's `app/cN` tag, this file still describes the release before it. The steps for C38 + TMG25 are in this file's git history, in the commits just before C39's guide. Those for C37 + TMG24 are in this file at the tag `app/c38`.

## Before you start

- RayNeo Auto Update is off. AI updates are off.
- The RayNeo app (`com.rayneo.venus.pub`) stays installed. Install every new build over it. Never delete it: deleting it wipes the pairing and the flash gate's state.
- The firmware now on the glasses has reconnected to the phone after its own flash. Without that the glasses have no backup to fall back to.
- If this phone knows two pairs of glasses, keep only the pair you flash switched on and connected, from step 4 until the flash copy has ended. The wizard does not name the pair whose version it read.
- **After installing C39 (step 1 below), and before the flash,** open Cuckoo › Settings › Developer › Glasses runtime and Flash copy, with the glasses unfolded, unlocked and connected. Both must open without an error. With TMG25 on the glasses, the row Copy flash on the Flash copy page says "Needs newer firmware". On Glasses runtime, after **Refresh status**, the part Recovery backup says "Cannot tell".
  - Locked or folded glasses do not answer. Flash copy then says "Checking the glasses' firmware…", and Glasses runtime says "Glasses are not ready for this query" and "Not checked". Unfold and unlock the glasses, then tap **Refresh status** again. By default they lock after 5 idle minutes.

## Three rules

They hold for every flash. "Tell us" means the developer. "The log" is the wire log (Cuckoo › Settings › Developer › Wire log › **Export logs**). It can hold device identifiers and message contents: share it only privately with the developer, never in a public issue.

### Rule 1: restarting the glasses with the knob

> Unfold the glasses. **No press shortly before the hold:** if you pressed the knob, for example to wake the display, don't touch it for at least one full minute. Then hold it down **once**, without a press first, until they restart.
>
> **Five presses and a hold is the factory reset.** Never do it folded. Afterwards they may restart once or twice more by themselves; leave them alone. If holding does nothing, stop and tell us.

On our builds for Strix OS 1.0.6.11 the hold takes about 10 seconds. Nobody has measured it on newer versions. If nothing has happened after 20 seconds (our choice), let go: that counts as "does nothing".

### Rule 2: after every flash

> 1. **Leave RayNeo open and don't touch the glasses until the phone has reconnected.** No restart, no power-off, no case, no clip.
> 2. **Then close RayNeo completely (swipe it away) and open it again.** Not earlier.
> 3. Look at the version, and keep the glasses connected for 5 more minutes.
> 4. **Not reconnected 30 minutes after they restarted? Look into the glasses first,** as below. 30 minutes is our choice, not a measured time.

A dark display is normal. To look, press the knob once, briefly, and wait 5 seconds. Still dark: wait a minute and press once more. No further presses.

| The glasses show | What you do |
|---|---|
| Home screen, PIN screen, "Update Failed", or any other page | **No restart, no new flash.** Photograph it, export the log, tell us |
| **A logo or a small pair of glasses that stays** | No restart, no new flash. **Tell us at once. Don't wait it out:** an empty battery acts like a restart |
| They restart again and again: more than three times after the first restart (our choice) | Film it, tell us |
| **Nothing, after both presses** | **First leave the knob alone for at least one full minute. Then** restart them **once** by rule 1. Wait another 30 minutes. Still not reconnected: stop, no second restart, tell us |

### Rule 3: a transfer that stops

> **Before the transfer started,** nothing was flashed. Export the log and tell us.
>
> **After it started, for any reason** (a call, the app closed, the link lost, "Stopped: …"), the glasses may have all files and install by themselves. So rule 2 applies. If the app was closed, open it again. Then look at the version, export the log and tell us. **No second try before our answer.**
>
> If you didn't see them restart, count the 30 minutes from the moment the transfer stopped. Not sure whether it had started? Act as if it had.

Why: the new firmware gets one start to confirm itself. Any restart before it confirms rolls it back, even if it is healthy. If it hung very early, it is not restarted by its own time limit, and the one restart in rule 2 starts the rollback (emulator only). If it had already confirmed, the restart simply starts it again. A rollback needs a backup from an earlier confirmed update. See [When an update goes wrong](../docs/recovery.md#what-happens-if).

## Flash

The steps are the same for both packages. The first attempt is also the dry run. Before the transfer starts, the phone's gate refuses anything it does not expect, and nothing is flashed. If it refuses, go to [If the gate refuses](#if-the-gate-refuses).

The steps name C39's screens. Glasses opens from the status card at the top of Cuckoo, and Developer is the last row of Settings, behind the gear.

1. Install C39 over the existing app. It must be packaged with `--wire-log`, or the Wire log row in step 2 is missing.
   - Before you install it, compare the folder's name and the IPA's SHA-256 with the [release record](RELEASE.md#c39--tmg26): every build has the same file name, `TurboIO-local-only.ipa`. If the record names no SHA-256 for C39 yet, ask the developer first.
   - C39 is on the phone if Cuckoo › Settings › Developer has the row Flash copy. C38 has no such row. The Wire log row does not show it, because C38 has one too.
   - Now look at Glasses runtime and Flash copy, as in [Before you start](#before-you-start).
2. Open Cuckoo › Settings › Developer › Wire log. Switch on **Record channel traffic** and tap **Record** in the sheet that asks. Then switch on **Start recording at launch** and tap **Record at launch**. Keep a wire log of every flash; if the gate refuses, this log is what you send. It can hold device identifiers and message contents: share it only privately with the developer, never in a public issue. On C38 and older, switch recording off before you set a PIN for the glasses lock: a log that was recording while you set it contains the PIN, so delete that log or change the PIN. From C39 on, the log hides the PIN you set.
3. In RayNeo › Glasses › Software version, switch Auto Update on, then off. This saves the setting the gate reads.
4. Open Cuckoo › Glasses › Glasses firmware. Charge the glasses above 50%. Then take them off the clip or out of the case, unfold them, and keep them near the phone and connected. Set Auto-Lock to Never (iPhone Settings › Display & Brightness), so that the phone doesn't lock by itself during the install. Set it back when the glasses have reconnected, or after the flash copy if you make one.
5. **Check** step: under **Firmware to install**, pick the package. TMG26 is selected each time the app starts; pick **Stock 1.0.6.11** only to go back to stock.
6. The card at the top must read **Ready to continue**. The checks that passed fold into one row ("4 checks passed", or "5 checks passed" if step 3 already read the glasses' version); tap it to see them: the package reads "Verified on this phone", "Local download source" reads "Running", "Transfer protection" reads "On", and "Auto Update off" reads "Off". "Glasses version read" can wait under **Before install** until step 10. Tap **Continue**.
   - If "Auto Update off" is listed under **Needs you**, tap its **Fix** and follow the prompt.
   - If any other check is listed under **Needs you**, stop. Do not continue. This holds for "Local download source" too, although the app says "Not running · reopen RayNeo" there: ask the developer first.
7. **Download** step: tap **Open download for 15 min**. Then tap **Go to RayNeo**.
   - "Downloaded package" can show a red cross already here, because the folder still holds the package you downloaded last. Only the check in step 9, after the download, counts.
8. In RayNeo › Glasses › Software version, tap Download. RayNeo offers "Cuckoo OS TMG26 PRIVATE EXPERIMENT", or "Stock 1.0.6.11" if you picked stock. Wait for "Ready to install". Do not tap Start install yet. Go back to Cuckoo.
   - "Ready to install" and "Start install" are Cuckoo's names. RayNeo's own texts have "New software version ready", a button "Start Installation", and the question "Once started, the update cannot be interrupted. Start the update?" with "Later" (read in the app file, not seen on the screen). If RayNeo asks now, choose Later.
   - "Go to RayNeo" closes Cuckoo. To come back, tap Cuckoo in the tab bar or the floating Cuckoo button, then open Glasses › Glasses firmware again. Once its checks have passed, the wizard shows the Download step.
9. "Downloaded package" shows a check mark and reads "Every file matches TMG26", or "Every file matches Stock 1.0.6.11" with the stock package picked.
   - If it shows a red cross and a line that starts with a file name and "is missing from the…" (cut short on screen), see [Folder already in use](#folder-already-in-use-文件夹已被占用).
   - If the 15 minutes run out first, open the download window again and repeat step 8.
10. Tap **Install** in the step bar at the top. "Glasses version read" must read "Read · <package> accepts it". If it reads "Read it on the RayNeo firmware page", tap **Fix**, then **Go to RayNeo** in the sheet that opens. Open RayNeo › Glasses › Software version so it reads the glasses, then come back. The read has no time limit. It is cleared when the glasses disconnect or the app restarts. Each new report replaces it, and a report counts only if it names Strix OS 1.0.5.12 or 1.0.6.11 with the last update confirmed.
    - After this detour the wizard shows the Download step again. Tap **Install** in the step bar once more.
11. Tap **Authorize install**. Read the sheet that opens, then tap **Authorize**. The row reads "Authorized · tap Start install in RayNeo". This allows one transfer. Tap Start install within 15 minutes and keep the glasses connected; otherwise the authorization lapses.
    - Before you tap Authorize install, end what uses the glasses: stop the focus timer (a paused one counts too), navigation and the camera, and close the Music page on the glasses. While one of them is active, the authorization is refused with a message about a display file (read in the code).
    - Note the time. The row keeps saying "Authorized · …" after the 15 minutes are over. If they are over and you have not tapped Start install, the download window has closed as well: go on as in the next point. If you tapped it too late and it was refused, go to [If the gate refuses](#if-the-gate-refuses).
    - The 15 minutes of the download window from step 7 run as well. RayNeo gets the update only while that window is open, and it cannot be opened again while an authorization stands (read in the code). So do steps 7 to 12 without a break. If the 15 minutes are over, or RayNeo no longer offers the update, and you have **not** tapped Start install, nothing was flashed: go back to Cuckoo, tap **Revoke authorization**, then **Download** in the step bar, and repeat steps 7 to 12, once. This is the one repeat you may do without asking us. If it happens a second time, stop and tell the developer. If you did tap Start install, or are not sure, don't repeat anything: [rule 3](#rule-3-a-transfer-that-stops) applies.
12. Tap **Go to RayNeo**. In Software version, tap Start install.
    - Look once more before you tap: the glasses are unfolded, off the clip, connected and next to the phone.
    - In RayNeo the button is probably called "Start Installation", see step 8. If it asks whether to start the update, confirm.
13. Wait. Keep both devices on and connected. The Install row reads "Installing · N parts verified". RayNeo finishes, then the glasses restart and reconnect.
    - Stay on RayNeo's page, with the phone unlocked and RayNeo in front, until the glasses have reconnected. You need not look at Cuckoo. Its Install row has no word for "finished": it goes on saying "Installing · N parts verified" after a good install too.
    - **From here [rule 2](#rule-2-after-every-flash) applies.** Note the time when the glasses restart.
    - If the transfer stops, [rule 3](#rule-3-a-transfer-that-stops) applies. If RayNeo reports a problem, look at the Install row in Cuckoo as well, because only Cuckoo shows "Stopped: …". The row cuts a long reason short; tap **Check** in the step bar to see all of it. Photograph both, and tap nothing else. If RayNeo's progress hasn't moved for 30 minutes (our choice, not a measured time), act as if the transfer had stopped.
    - Two earlier transfers took about 1 and 3 minutes (2026-12-10 and 2026-12-13, wire logs). TMG26's has not been timed.
    - The glasses may restart once or twice more by themselves after an update. Leave them alone.
    - RayNeo may say that the glasses failed to reconnect, or ask you to connect them in the Bluetooth settings or to try again (such texts are in the app file, not seen on the screen). Do not do it. Rules 2 and 3 apply. Take a screenshot.
    - As in [When an update goes wrong](../docs/recovery.md#practical-advice): if the glasses **lost power** during a transfer, an install or the first start, this is the one time to charge them before they have reconnected. Charge them until they start by themselves, then leave them alone. Tell us whatever version they show. A dark display alone does not mean that they lost power: it is normal, and then rule 2 applies, with no clip and no case.
    - The wizard says "When the glasses have reconnected, close RayNeo completely and open it again." That is step 14. Not earlier.
14. **Relaunch the app after the flash.** Once the glasses have reconnected, and not earlier, close RayNeo completely (swipe it away) and open it again. Do this after every flash: until you do, music on the glasses stays dead, and Flash copy and Glasses runtime can't read the glasses.

To cancel before the transfer starts, tap **Revoke authorization**, or change the package under Firmware to install: a change while authorized cancels the authorization and returns to the Check step. Once the transfer has started, the package cannot change until RayNeo restarts.

Every transfer needs a fresh authorization.

If the Install row reads "Stopped: …" after the transfer started, follow [rule 3](#rule-3-a-transfer-that-stops). No second try before our answer.

## If the gate refuses

A refusal shows either as a message in the wizard, or as RayNeo's install failing while the wizard still reads "Authorized" or "Not authorized". A Start install after the 15 minutes of step 11 looks the same, because the row changes only at that tap. Take a screenshot of both apps. Then:

1. Do not change any setting to get past the refusal. Never relax a version, hash or authorization check.
2. If the Install row reads "Stopped: …", write that line down. The row cuts it off after 40 characters (20 in Chinese): tap **Check** in the step bar, the card there shows all of it. Otherwise note what the Install row reads, and how long ago you tapped Authorize.
3. Open Cuckoo › Settings › Developer › Wire log and tap **Export logs**.
4. Hand the screenshots, the failure line and the exported log to the developer. The log can hold device identifiers and message contents: share it only privately, never in a public issue. Wait for a corrected build.

## Folder already in use (文件夹已被占用)

RayNeo keeps downloaded firmware in `ota/Strix_OS_1.0.6.11` inside its container. Both packages use that folder. It holds what you downloaded last: before the first TMG26 download that is usually TMG25, and after a stock flash, or after RayNeo's own stock download, it is stock. If it holds another package, RayNeo may reuse those files instead of downloading the one you picked. The folder check then fails, usually on `OtaFileInfo.json`, the first file it checks, and flashing stays locked. The screen shows the start of the message; the full line ("… is missing from the folder or does not match <package>; not sent.") is in the wire log.

This cannot flash the wrong package. Authorization needs all 17 pinned files, `OtaFileInfo.json` included, to match the package you picked, byte for byte. Extra files in the folder are ignored.

1. Keep the download window open and tap Download again in RayNeo › Glasses › Software version. RayNeo has downloaded the Cuckoo OS package over its own stock files before.
2. If the check still fails, stop.
3. Do not delete the app. Do not move or edit RayNeo's files by hand. Do not relax any check.
4. Export the wire log (Cuckoo › Settings › Developer › Wire log › **Export logs**) and hand it to the developer. It can hold device identifiers and message contents: share it only privately with the developer, never in a public issue.

## After the flash

1. Relaunch the RayNeo app if you have not done it yet (step 14 above).
2. RayNeo › Glasses › Software version shows Strix OS 1.0.6.11. If it shows another version, stop and tell the developer. TMG25 shows the same version, so this does not show which of the two is running.
3. If the lock was on before the flash, the glasses start locked. Unlock with the PIN or from Cuckoo › Glasses › Glasses lock, and keep them unfolded: locked or folded glasses do not answer steps 4, 5 and 8.
4. After TMG26: open Cuckoo › Settings › Developer › Glasses runtime and tap **Refresh status**. It must say "Status received". If it says "Glasses are not ready for this query", unlock and unfold the glasses and refresh again. The row "Firmware and build" then shows the TMG26 build identity given in [RELEASE.md](RELEASE.md#c39--tmg26) (it starts with `c6f61124`). After stock, the Cuckoo OS glasses features are gone.
   - Above the code it says "TMG6 or newer". That is right: this page never says TMG26 or TMG25. Only the code counts.
   - If the code starts with `137840ef`, the glasses went back to TMG25. With that or any other code: do not flash again, export the log and tell the developer.
5. After TMG26: the same page must have no Bluetooth line. If it says "Running on the spare Bluetooth file", do not flash again. Stop and tell the developer. A missing line counts only after "Status received"; without an answer it says nothing.
6. Wait about 30 s after the glasses start. The dashboard then shows the board. Play a song in any app on the iPhone and open Music on the glasses: the song shows, and a press on the knob pauses it. Right after the glasses connect it can take longer.
7. If you use a charge limit, check that Cuckoo › Glasses › Charge limit still shows your level. The phone sends it to the glasses again after the restart.
8. After TMG26: leave the glasses connected for more than 5 minutes, unlock them again if they have locked, then refresh Glasses runtime. Recovery backup should say "Backup looks complete". That is a first look, not the check.
   - "Not checked" or "Cannot tell": unlock the glasses, wait a few minutes and refresh again. The glasses may still be writing the backup.
   - If it then still does not say "Backup looks complete", or if it says "Backup looks incomplete" or "Backup missing": flash nothing, and send the developer a screenshot.
9. Then run the device check in [firmware/README.md](../firmware/README.md#tmg26-device-check), read the installer mark and copy the flash, both as below.

## Read the installer mark

Do this after TMG26 and before the flash copy. The glasses keep their installer twice, as copy A and copy B. A newer Strix OS version may be installed later only with copy A in use. Read it before the copy: if the answer is not A, the developer has to decide first, and any flash after that replaces the backup, so a copy made before it would not count.

1. Wait until at least 6 minutes have passed since the glasses started. They are unfolded, unlocked and connected.
2. Open Cuckoo › Settings › Developer › **Flash copy** and tap **Read installer mark** in the last section. The answer stands at **Installer in use**. It reads 512 bytes and changes nothing. The wire log may go on recording.

| Installer in use says | What to do |
|---|---|
| A | Take a screenshot, note the time and go on with the flash copy. The page forgets the answer when the glasses disconnect or the app closes, and says "Not read" again |
| B | This is an ordinary answer, not a fault. Stop and send the developer a screenshot. Make no flash copy and flash nothing before the answer |
| Unclear, or Not read although you waited | Stop. Make no flash copy and flash nothing. Send the developer a screenshot |

After an A, start no transfer to the glasses, not even one that you break off. If there was one, tell the developer: the reading and the copy then have to be done again.

## Copy the flash and check the backup

Do this once after TMG26, when the [installer mark](#read-the-installer-mark) says A. It shows whether the recovery backup on the glasses is right. The glasses only read for it. The copy is not a backup you can restore: there is no way to write it back.

**Make no voice recording while a copy runs,** and no Lifelog recording or call either. Nobody has tried it, and neither the phone nor the glasses check for it. If a call comes in, do not take it, or tap **Stop** first and go on later with **Continue copying**.

1. In Cuckoo › Settings › Developer › Wire log, switch **Record channel traffic** off. The copy does not run while the wire log records. Switch **Start recording at launch** off too, or the next start of the app switches recording on again.
2. The glasses have been on for more than 5 minutes, are unlocked and connected, and are not being updated. Charging is fine: use the charging clip, not the case, and take the glasses off the clip before any install.
   - With the PIN lock on, set **When idle** (Cuckoo › Glasses › Glasses lock) to 240 min first. Otherwise the glasses can lock during the copy and stop it. Note the old value, and set it back when the copy is complete.
3. Open Cuckoo › Settings › Developer › **Flash copy**. Tap **Copy flash**, then **Copy flash** again in the sheet. Keep the app in front.
4. After the first 2 MB the copy stops by itself and shows how long the rest takes. Tap **Continue copying**, and again in the sheet. The order is fixed: list of files, recovery backup, block map, fonts, the two resource areas. The page counts 58.1 MB.
   - If what is left takes more than 60 minutes (the number before "or … with personal data"), you can do it in two goes. Wait until Recovery backup says "Read", then tap **Stop**. Finished parts are kept. Go on another day with **Continue copying**, but before you flash anything else.
5. Wait until "Copy" says "Complete". "Recovery backup: Read" alone is not enough, because the resource areas come last. If it says "Complete, with gaps", tell the developer.
6. Tap **Share files** and send the files to your own computer. The page sends single files, not a folder. Put all files of one share into a new, empty folder and rename none of them.
7. The backup is checked there: `python3 -I tools/flash-dump/check_backup.py <folder> --zip <the TMG26 ZIP>`. If the developer does it, only say which folder the files are in. The ZIP is the one in `$TURBO_INPUTS/tmg26/` with the SHA-256 in the table at the top, not one from a `superseded-…` folder. The answer is the last line.
8. Only if you want a complete copy: tap **Add personal data**, then **Continue**, then **Copy personal data**. These files hold your notes, recordings, pairing keys and PIN record. Share them only with your own computer.

| The computer tool says | What it means |
|---|---|
| COMPLETE | Every firmware file in the backup equals the ZIP's, byte for byte. No later flash step without this. It is not enough on its own: the installer mark must say A, [check_resource.py](../tools/flash-dump/README.md#which-resource-area-is-in-use-and-its-bluetooth-file) must say RIGHT, and the developer must say so. Do not flash another 1.0.6.11 build after it: each flash replaces the backup |
| INCOMPLETE or ABSENT | No later flash step. Tell the developer. If it says that the backup is a whole one of another package, compare the ZIP's SHA-256 first |
| READ ERROR | Stop, keep the copied files, send the tool's output and wait. Do not copy again and take the better result |
| RESULT: none, or no line that starts with RESULT | Nothing was checked. This says nothing about the glasses. Correct the path or the ZIP and run it again on the same files |

Recovery backup on the Glasses runtime page checks names, sizes and first bytes only. It never opens a flash step.

| The Flash copy page says | What to do |
|---|---|
| "Checking the glasses' firmware…" and it stays | Unfold and unlock the glasses and wait half a minute. If it still stays, close RayNeo completely and open it again |
| "Unlock the glasses first." | Unlock them, then tap **Continue copying** |
| "Switch off Record channel traffic and Start recording at launch on the Wire log page." | Switch both off, as in step 1 |
| "Out of date" | The firmware or the backup on the glasses changed since the copy began. Tap **Delete copy and start again** |
| "The glasses could not read a battery temperature…" | Restart the glasses once by [rule 1](#rule-1-restarting-the-glasses-with-the-knob), wait 5 minutes and try again. If it comes back, stop and send a screenshot of the page. Take it before you close the app or tap anything there: no log holds the reason |
| "The glasses disconnected twice in a row…" | Check that the glasses work normally before you tap **Switch on again** |

## Going back

The glasses roll back on their own only before the new firmware confirms: if they restart before that, or if Bluetooth advertising has not started within about 10 s of the firmware's update service starting. A firmware that hangs before that service starts is not restarted by this limit; if the glasses do not reconnect, follow [rule 2](#rule-2-after-every-flash): look into them first. They roll back to the last update that confirmed, and only if one exists; with none they stay in the installer. Neither case has been seen on a device. See [When an update goes wrong](../docs/recovery.md). Otherwise the flashed firmware stays until you flash something else.

If only C39's phone side misbehaves, leave TMG26 on the glasses, export the wire log, share it only privately with the developer, and wait for a corrected C39. It installs over the app; no flash is needed. Do not go back to C38 as a stopgap: it refuses TMG26's status.

If the board, the card, Do Not Disturb or music from any app misbehaves, first turn them off with the boot guard: restart the glasses with the knob by [rule 1](#rule-1-restarting-the-glasses-with-the-knob), four times, each within 15 minutes of a start that reached the home screen. All of them are then off, and the glasses behave like TMG22. The details, and how they come back, are in [RELEASE.md](RELEASE.md#way-back-c39--tmg26). If restarts keep coming with each notification, turn notification forwarding off on the phone. If only the charge limit misbehaves, choose 100 % (off) on the Charge limit page.

If TMG26 itself has to go, pick one. Each of them replaces the recovery backup on the glasses, so a checked backup of TMG26 is gone afterwards.

- **C38 + TMG25.** Install C38 first, over the existing app (tag `app/c38`; its wire-log IPA is in [the C38 section](RELEASE.md#c38--tmg25)), then flash TMG25 from it with the same steps. C39 cannot flash TMG25. Until the flash, C38 cannot read the glasses' status; its flash wizard does not read that status (read from the code, not tried). Cost: the spare Bluetooth file, the flash copy, the installer reading and the backup status are gone, and so are the next song by the knob, the Lyrics lead and the hidden PIN in the wire log. With TMG25 a forward turn shows "Next" but the song stays.
- **Stock Strix OS 1.0.6.11, from C39.** Pick Stock 1.0.6.11 in the wizard and flash with the same steps. It restores the stock launcher and the stock Bluetooth image. Cost: the Cuckoo OS glasses features, the lock and music from the phone are gone until you flash TMG26 again, which C39 also does. Stock glasses give no build identity, so C39 keeps the teleprompter documents from them.
- **A corrected TMG26.** Wait for the fix. It comes as a new phone build and flashes with the same steps. Cost: the wait.

All three are same-version flashes. The 1.0.6.11 installer compares no version, so it does not refuse one. Same-version flashes of TMG packages have worked since 2026-11-22. A stock flash has not been tried.

All three need the phone link. If the glasses stop answering the phone and no flash is under way, restart them by [rule 1](#rule-1-restarting-the-glasses-with-the-knob), then try again. After a restart the head-motion hook in the Bluetooth image is off until the phone reconnects.

The lock record stays on the glasses through a flash, stock included. If you want the lock gone, turn it off in Cuckoo › Glasses › Glasses lock before you flash stock. If you forget the PIN, unlock from the phone and set a new one. Don't count on a factory reset: as far as we read the firmware, none removes the lock, and the five-press gesture does nothing on Strix OS 1.0.6.11. Without a phone that runs Cuckoo OS, the PIN is the only way in that we know.

**Last resort: RayNeo's next version through the plain App Store app.** It replaces the Cuckoo OS app, so the Cuckoo OS phone features are gone, and you must pair the glasses again.

## Confirmed on a device

- **2026-12-16, C39 + TMG26** (TMG26 `ba125d71…`). On 2026-12-16 the owner reported: TMG26 flashed from C39, with installer copy A in use; the status read from the glasses shows TMG26, build identity `c6f61124…`, and no Bluetooth line; the next song by the knob works, and the Lyrics lead works. The owner's first full flash copy was checked on the computer: COMPLETE (`check_backup.py`) and RIGHT (`check_resource.py`, area A in use). The owner skipped the wire-log check. Known issues: once, at the install restart (12:38:59 PST), the phone app crashed inside RayNeo's own networking code (RayneoNet, `RNTransferSender.disconnect`), with no addon frame on any thread. The flash completed and the install succeeded. The phone's Recovery backup line reads "Cannot tell", because the backup probe stops after 500 ms on real flash. The backup itself is complete; the fix goes into TMG27. "Stay unlocked while worn" still locked while the owner wore the glasses. The TMG27 worn lock (folded + head motion) replaces it.
- The flash steps worked for every firmware release from TMG15 to TMG25. The owner flashed TMG25 from C38 on 2026-12-15. The dated list of the older ones, up to TMG24, is in this file at the tag `app/c38`.
- The update also completes with the glasses locked (2026-11-23).

## Not yet confirmed on a device

- A rollback from TMG26, and a start on the spare Bluetooth file.
- Flashing TMG25 from C38 while the glasses run TMG26.
- A flash of the stock package.
- That RayNeo 1.0.21 downloads again when the folder holds another package than the one you picked.
- A flash of TMG26 from 1.0.5.12.
- The boot guard's off switch (four knob-hold restarts) and probation on the glasses; both ran only in the emulator.

## Why official updates are redirected

The Cuckoo OS build points RayNeo's update check at a small server inside the app, on the phone itself. That server offers no app update, and it offers firmware only while the download window is open, and then only the package picked in the wizard. Without this, RayNeo would offer its own stock Strix OS, which would overwrite TMG and remove the Cuckoo OS glasses features. The App Store does not update the re-signed build, so each new RayNeo version needs a new port.
