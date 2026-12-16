# Flashing Cuckoo OS firmware

## What this covers

This guide flashes firmware onto the RayNeo iO glasses from the Cuckoo OS phone build, through RayNeo's own updater. You do every step yourself, on your own iPhone. Agents never install the app or flash the glasses. Flashing is high risk: a bad flash can leave the glasses unusable, and recovery is not guaranteed.

## Current release: C38 + TMG25

C38 carries two firmware packages. You pick one in the wizard: TMG25, or stock Strix OS 1.0.6.11.

| Package | ZIP | SHA-256 |
|---|---|---|
| TMG25 (selected at every launch) | `StrixOS-1.0.6.11-CuckooOS-TMG25-CANDIDATE-NOT-APPROVED.zip` | `aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7` |
| Stock 1.0.6.11 | `Strix-OS-1.0.6.11-members-canonical.zip` | in [RELEASE.md](RELEASE.md#previous-release-c37--tmg24) |

C38 + TMG25 was released on 2026-12-15, with the tags `app/c38` and `fw/tmg25`.

The glasses must report Strix OS 1.0.5.12 or 1.0.6.11. Both packages install Strix OS 1.0.6.11. Flash only these two ZIPs. Each SHA-256 must match the [release record](RELEASE.md#current-release-c38--tmg25) and the `c38` entry in `releases.json` at the tag `app/c38`. C38 carries both, so there is nothing to fetch from anywhere else. C38 cannot flash TMG24 or older ([Going back](#going-back)).

The hashes, the known limits and the device status are in [RELEASE.md](RELEASE.md). Locked glasses can be flashed; the update runs while they are locked. The steps for an older release are in this file at that release's `app/cN` tag.

## Before you start

- RayNeo Auto Update is off. AI updates are off.
- The RayNeo app (`com.rayneo.venus.pub`) stays installed. Install every new build over it. Never delete it: deleting it wipes the pairing and the flash gate's state.

## Flash

The steps are the same for both packages. The first attempt is also the dry run. Before the transfer starts, the phone's gate refuses anything it does not expect, and nothing is flashed. If it refuses, go to [If the gate refuses](#if-the-gate-refuses).

The steps name C38's screens. Glasses opens from the status card at the top of Cuckoo, and Developer is the last row of Settings, behind the gear.

1. Install C38 over the existing app. It must be packaged with `--wire-log`, or the Wire log row in step 2 is missing.
2. Open Cuckoo › Settings › Developer › Wire log. Switch on **Record channel traffic** and tap **Record** in the sheet that asks. Then switch on **Start recording at launch** and tap **Record at launch**. Keep a wire log of every flash; if the gate refuses, this log is what you send.
3. In RayNeo › Glasses › Software version, switch Auto Update on, then off. This saves the setting the gate reads.
4. Open Cuckoo › Glasses › Glasses firmware. Charge the glasses above 50% and keep them connected.
5. **Check** step: under **Firmware to install**, pick the package. TMG25 is selected each time the app starts; pick **Stock 1.0.6.11** only to go back to stock.
6. The card at the top must read **Ready to continue**. The checks that passed fold into one row ("4 checks passed"); tap it to see them: the package reads "Verified on this phone", "Local download source" reads "Running", "Transfer protection" reads "On", and "Auto Update off" reads "Off". "Glasses version read" can wait under **Before install** until step 10. Tap **Continue**.
   - If "Auto Update off" is listed under **Needs you**, tap its **Fix** and follow the prompt.
   - If any other check is listed under **Needs you**, stop. Do not continue.
7. **Download** step: tap **Open download for 15 min**. Then tap **Go to RayNeo**.
8. In RayNeo › Glasses › Software version, tap Download. RayNeo offers "Cuckoo OS TMG25 PRIVATE EXPERIMENT", or "Stock 1.0.6.11" if you picked stock. Wait for "Ready to install". Do not tap Start install yet. Go back to Cuckoo.
9. "Downloaded package" shows a check mark and reads "Every file matches TMG25", or "Every file matches Stock 1.0.6.11" with the stock package picked.
   - If it shows a red cross and a line that starts with a file name and "is missing from the…" (cut short on screen), see [Folder already in use](#folder-already-in-use-文件夹已被占用).
   - If the 15 minutes run out first, open the download window again and repeat step 8.
10. Tap **Install** in the step bar at the top. "Glasses version read" must read "Read · <package> accepts it". If it reads "Read it on the RayNeo firmware page", tap **Fix**, then **Go to RayNeo** in the sheet that opens. Open RayNeo › Glasses › Software version so it reads the glasses, then come back. The read has no time limit. It is cleared when the glasses disconnect or the app restarts. Each new report replaces it, and a report counts only if it names Strix OS 1.0.5.12 or 1.0.6.11 with the last update confirmed.
11. Tap **Authorize install**. Read the sheet that opens, then tap **Authorize**. The row reads "Authorized · tap Start install in RayNeo". This allows one transfer. Tap Start install within 15 minutes and keep the glasses connected; otherwise the authorization lapses and you authorize again.
12. Tap **Go to RayNeo**. In Software version, tap Start install.
13. Wait. Keep both devices on and connected. The Install row reads "Installing · N parts verified". RayNeo finishes, then the glasses restart and reconnect.
    - **Until the glasses have reconnected to the phone, do not restart them, power them off or put them in the case.** The new firmware gets one start to confirm itself. Any restart before it confirms rolls it back.
    - If they have not reconnected 5 minutes after they restarted, restart them once: unfolded, with no presses first, hold the knob until they restart. The 5 minutes are a margin we chose, not a measured time. If the new firmware had not confirmed, this start rolls back to the last update that confirmed. Then leave them alone: a rollback can restart them once or twice more.
    - The rollback needs a backup from an earlier confirmed update. Without one, the glasses stay in the installer and neither firmware starts. See [When an update goes wrong](../docs/recovery.md#what-happens-if).
14. **Relaunch the app after the flash.** When the glasses have restarted, close the RayNeo app completely (swipe it away in the app switcher) and open it again. Do this after every flash: until you do, music on the glasses stays dead.

To cancel before the transfer starts, tap **Revoke authorization**, or change the package under Firmware to install: a change while authorized cancels the authorization and returns to the Check step. Once the transfer has started, the package cannot change until RayNeo restarts.

Every transfer needs a fresh authorization.

If the Install row reads "Stopped: …" after the transfer started, do not try again. Restart the app and export the wire log (see below).

## If the gate refuses

A refusal shows either as a message in the wizard, or as RayNeo's install failing while the wizard still reads "Authorized" or "Not authorized". Take a screenshot of both apps. Then:

1. Do not change any setting to get past the refusal. Never relax a version, hash or authorization check.
2. If the Install row reads "Stopped: …", write that line down. Otherwise note what the Install row reads.
3. Open Cuckoo › Settings › Developer › Wire log and tap **Export logs**.
4. Hand the screenshots, the failure line and the exported log to the developer. Wait for a corrected build.

## Folder already in use (文件夹已被占用)

RayNeo keeps downloaded firmware in `ota/Strix_OS_1.0.6.11` inside its container. Both packages use that folder. After a TMG25 flash it holds TMG25; after a stock flash, or after RayNeo's own stock download, it holds stock. If it holds the other package, RayNeo may reuse those files instead of downloading the one you picked. The folder check then fails, usually on `OtaFileInfo.json`, the first file it checks, and flashing stays locked. The screen shows the start of the message; the full line ("… is missing from the folder or does not match <package>; not sent.") is in the wire log.

This cannot flash the wrong package. Authorization needs all 17 pinned files, `OtaFileInfo.json` included, to match the package you picked, byte for byte. Extra files in the folder are ignored.

1. Keep the download window open and tap Download again in RayNeo › Glasses › Software version. RayNeo has downloaded the Cuckoo OS package over its own stock files before.
2. If the check still fails, stop.
3. Do not delete the app. Do not move or edit RayNeo's files by hand. Do not relax any check.
4. Export the wire log (Cuckoo › Settings › Developer › Wire log › **Export logs**) and hand it to the developer.

## After the flash

1. Relaunch the RayNeo app if you have not done it yet (step 14 above).
2. RayNeo › Glasses › Software version shows Strix OS 1.0.6.11. If it shows another version, stop and tell the developer.
3. After TMG25: Cuckoo › Settings › Developer › Glasses runtime, row "Firmware and build", shows the TMG25 build identity given in [RELEASE.md](RELEASE.md#current-release-c38--tmg25). After stock, the Cuckoo OS glasses features are gone.
4. If the lock was on before the flash, the glasses start locked. Unlock with the PIN or from Cuckoo › Glasses › Glasses lock.
5. Wait about 30 s after the glasses start. The dashboard then shows the board. Play a song in any app on the iPhone and open Music on the glasses: the song shows, and a press on the knob pauses it. Right after the glasses connect it can take longer.
6. If you use a charge limit, check that Cuckoo › Glasses › Charge limit still shows your level. The phone sends it to the glasses again after the restart.
7. Then run the device check in [firmware/README.md](../firmware/README.md#tmg25-device-check).

## Going back

The glasses roll back on their own only before the new firmware confirms: if they restart before that, or if Bluetooth advertising has not started within about 10 s of the firmware's update service starting. A firmware that hangs before that service starts is not restarted by this limit; if the glasses do not reconnect, restart them once, as in step 13 of [Flash](#flash). They roll back to the last update that confirmed, and only if one exists; with none they stay in the installer. Neither case has been seen on a device. See [When an update goes wrong](../docs/recovery.md). Otherwise the flashed firmware stays until you flash something else.

If only C38's phone side misbehaves, install C37 over the app (tag `app/c37`; its wire-log IPA is in [the C37 section](RELEASE.md#previous-release-c37--tmg24)). No flash is needed: C37 can read TMG25's status (read from the code, not tried). With C37 the keys on the glasses do not control other apps' songs, and those songs have no cover. C38 deletes the stored Spotify Client ID and sign-in, so C37's Spotify controls need both again; [RELEASE.md](RELEASE.md#way-back-c38--tmg25) has the list. Do not install C36 or older and stay on TMG25: they refuse its status.

If the board, the card, Do Not Disturb or music from any app misbehaves, first turn them off with the boot guard: hold the knob about 10 seconds until the glasses restart, unfolded, with no presses first, four times, each within 15 minutes of a start that reached the home screen. All of them are then off, and the glasses behave like TMG22. Never press several times before holding (five presses and a hold is a factory reset), and never do it folded. The details, and how they come back, are in [RELEASE.md](RELEASE.md#way-back-c38--tmg25). If restarts keep coming with each notification, turn notification forwarding off on the phone. If only the charge limit misbehaves, choose 100 % (off) on the Charge limit page.

If TMG25 itself has to go, pick one:

- **C37 + TMG24, the previous release.** Install C37 over the existing app, then flash TMG24 from it with the same steps. C38 cannot flash TMG24. TMG24's ZIP SHA-256 and build identity are in [the C37 section](RELEASE.md#previous-release-c37--tmg24). Cost: the controls for other apps' songs, their covers and the new Do Not Disturb look are gone. If music from any app was switched off before TMG25, it is off again. To use C37's Spotify controls, enter the Client ID and sign in to Spotify again.
- **Stock Strix OS 1.0.6.11, from C38.** Pick Stock 1.0.6.11 in the wizard and flash with the same steps. It restores the stock launcher and the stock Bluetooth image. Cost: the Cuckoo OS glasses features, the lock and music from the phone are gone until you flash TMG25 again, which C38 also does. Stock glasses give no build identity, so C38 keeps the teleprompter documents from them.
- **A corrected TMG25.** Wait for the fix. It comes as a new phone build and flashes with the same steps. Cost: the wait.

All three are same-version flashes. The 1.0.6.11 installer compares no version, so it does not refuse one. Same-version flashes of TMG packages have worked since 2026-11-22. A stock flash has not been tried.

All three need the phone link. If the glasses stop answering the phone, hold the knob down until they restart, then try again. After a restart the head-motion hook in the Bluetooth image is off until the phone reconnects.

The lock record stays on the glasses through a flash, stock included. If you want the lock gone, turn it off in Cuckoo › Glasses › Glasses lock before you flash stock. If you forget the PIN, unlock from the phone and set a new one; with no phone, the stock factory reset removes the lock with everything else on the glasses.

**Last resort: RayNeo's next version through the plain App Store app.** It replaces the Cuckoo OS app, so the Cuckoo OS phone features are gone, and you must pair the glasses again.

## Confirmed on a device

- **2026-12-15, C38 + TMG25.** The owner flashed TMG25 (`aadba870…`) from the released C38 IPA, installed the same day. On 2026-12-15 the owner reported "the installed tmg25 works", and later "device result past [passed]". That is an overall result; no item-by-item results were reported.
- The flash steps worked for every firmware release from TMG15 to TMG24. The dated list is in this file at the tag `app/c37`.
- The update also completes with the glasses locked (2026-11-23).

## Not yet confirmed on a device

- A flash of the stock package.
- That RayNeo 1.0.21 downloads again when the folder holds stock and you picked TMG25, or the other way round.
- A flash of TMG25 from 1.0.5.12.
- Running C37 with TMG25 on the glasses, and flashing TMG24 from C37 while the glasses run TMG25.
- The boot guard's off switch (four knob-hold restarts) and probation on the glasses; both ran only in the emulator.

## Why official updates are redirected

The Cuckoo OS build points RayNeo's update check at a small server inside the app, on the phone itself. That server offers no app update, and it offers firmware only while the download window is open, and then only the package picked in the wizard. Without this, RayNeo would offer its own stock Strix OS, which would overwrite TMG and remove the Cuckoo OS glasses features. The App Store does not update the re-signed build, so each new RayNeo version needs a new port.
