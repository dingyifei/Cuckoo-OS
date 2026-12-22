# When a firmware update goes wrong

This page covers what the RayNeo iO glasses do when a firmware update fails, and what your way back is. The current pair is C41 + TMG27, on Strix OS 1.0.7.22; its way back is in [OTA.md](../ios-addon/OTA.md#going-back), and what was tried for it is in the [release record](../ios-addon/RELEASE.md#what-was-checked-c41--tmg27).

This page was written for Strix OS 1.0.6.11 and the TMG builds on it, up to TMG26. Those ship the stock installer unchanged, and their ZIPs differ from stock only in the AP image, the Bluetooth image and the package manifest. The runs named below used them, not TMG27.

Every statement carries one of three labels:

- **Device-tested**: seen on the owner's glasses.
- **Emulator only**: seen when the stock firmware ran in our emulator. The emulator is a model of the hardware, so a result there is evidence, not proof.
- **Not tested**: read from the firmware code, or not known. Nobody has seen it happen.

None of the failure cases below has been seen on real glasses. Nothing here makes flashing safe. A bad flash can leave the glasses unusable, and this page does not promise a way back from every case.

## How an update works

1. The phone app checks every file of the package against its pinned hash, then sends it. The glasses store it in a staging folder and check each file's checksum as it arrives.
2. The glasses restart into the installer, a small program kept in its own area of flash, apart from the main firmware.
3. The installer writes the new images, reads the main ones back, and marks them bootable last. Then it writes a pending-update record and restarts.
4. On every start, a boot check decides whether to run the installer or the main firmware. With a pending update, it lets the new firmware start once.
5. The new firmware must confirm within about 10 s of its update service starting. It confirms when Bluetooth advertising starts successfully. Confirming clears the pending record. The 10 s limit is armed only once that service has started: a firmware that hangs earlier is not restarted by it.
6. After confirming, the new firmware copies the package into a separate backup area. That copy is now the backup of the last confirmed firmware. A later failed update restores it.

**Device-tested:** the flow end to end. TMG12, TMG14, TMG15, TMG17, TMG18 and TMG19 were flashed this way and came back running. After TMG12 the glasses reported the update as confirmed. The phone's hash check runs before every flash.
**Emulator only:** steps 2 to 6 one by one, from stock to TMG15 and from TMG15 to stock.
**Not tested:** the glasses' own checksum check in step 1.

The backup is the last update that confirmed, not stock. If your last confirmed update was TMG19, a rollback brings back TMG19. (Emulator only: the emulator runs used TMG15, which has the same installer.)

## What happens if…

These results come from 15 emulator runs: one clean update as a control, and 14 runs with one fault each. One of the 14 stopped on an emulator limit and was run again with a fix. The row about a hang comes from two later emulator runs.

| If… | What the glasses do | How sure |
|---|---|---|
| The new firmware's update service starts, but the firmware does not confirm within about 10 s | They restart into the installer on their own, restore the backup and start it. The old firmware then reports a failed update. | Emulator only |
| The new firmware hangs before its update service starts | The 10 s limit never starts, so it does not restart them. In one emulator run the firmware stayed stuck for 260 s, until the run ended; the hang itself is probably an effect of the emulator. In another, one restart from the same state rolled back to the backup. What to do: rule 2 in [OTA.md](../ios-addon/OTA.md#rule-2-after-every-flash), which looks into the glasses first. | Emulator only |
| The new firmware crashes, or the glasses restart for any reason, before it confirms | One restart is enough. The next start goes to the installer, which restores the backup and starts it. The new firmware gets no second try. | Emulator only |
| The package is corrupt | The phone app refuses a package whose files do not match the pinned hashes, before it sends anything. The installer itself checks no hash, and does not compare file sizes with the package list. In the emulator it wrote a corrupted image and a cut-short image without complaint, and a wrong checksum in the package list was ignored. The corrupted one crashed at start and was rolled back, as in the row above. The cut-short one crashed and then hung in a crash loop. It never restarted. A corrupt image that does not crash before it confirms would be confirmed and become the backup. | Phone check: device-tested. The rest: emulator only. The last sentence: not tested |
| A restart interrupts the install | The installer starts the interrupted step again and finishes. The glasses end on the new firmware. | Emulator only |
| Power loss interrupts the install | This depends on whether a boot-mode flag survives a power loss, which only a device can show. If the flag is lost: a cut early in the install starts the old firmware, and the update is not applied. A cut during the main write lets the installer resume and finish. A cut in a very short window at the end, after the images are marked bootable and before the pending record is written, starts the new firmware with no check at all. Nothing can then roll it back on its own. | Emulator only, partial model |
| There is no backup from an earlier confirmed update | If the new firmware then fails to confirm, or crashes, the installer finds nothing to restore. It keeps the failure state and restarts to try again, every few seconds, with no end. Neither firmware starts again. | Emulator only |
| Something interrupts the glasses after the new firmware confirmed | They run the new firmware normally. If the cut landed while the backup was being copied, they are expected to redo the copy on the next start, as long as the staged files are still there (read from code, not run). | Not tested |

## What we do not know

- **The real boot loader.** The code that runs first at power-on is in no package we have. The emulator starts the installer directly on every restart. It cannot show which of the installer's two copies a real loader picks.
- **The phone transfer.** The emulator does not run it. It puts the package on the glasses' storage itself and triggers the restart into the installer. So the glasses' own checks during the transfer never ran in these tests.
- **Power loss.** Whether the boot-mode flag and memory survive a power loss, a flat battery or a watchdog reset is not known. The emulator keeps both across a restart; its power-loss variant clears only the flag. Every interruption result above depends on this. The emulator also finishes each flash write instantly, so no cut ever lands inside one write.
- **Hangs.** Whether a watchdog restarts glasses that hang in a crash loop is not known. If they do restart, we expect the same rollback as for a crash before the firmware confirms, but no run showed it.
- **The screen.** What the glasses show while the installer runs is not known. Our display model does not show the installer's pictures.

## Three rules

They are the same as in [OTA.md](../ios-addon/OTA.md#three-rules) and hold for every flash. "Tell us" means the developer. "The log" is the wire log (Cuckoo › Settings › Developer › Wire log › **Export logs**). It can hold device identifiers and message contents: share it only privately with the developer, never in a public issue.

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

## Practical advice

Before you flash:

- Charge the glasses to at least the level [OTA.md](../ios-addon/OTA.md#before-you-start) asks for (40 %), then take them off the clip or out of the case. Keep the glasses and the phone on and connected for the whole update.
- Read the three rules above.
- Keep the Turbo build of the RayNeo app installed, and install every new build over it. It is the only flashing route we support. Deleting it wipes the pairing and the flash gate's state.
- Flash only the pinned packages in [OTA.md](../ios-addon/OTA.md). The installer checks no hash, so the phone's check is the only tested one a corrupt package meets.
- Do not interrupt the update. Wait until the glasses have restarted and reconnected to the phone.
- After the flash, follow rule 2. A restart before the new firmware confirms rolls the update back, and with no backup it leaves them in the installer. (Emulator only.)
- To see whether the glasses hold a backup, open Cuckoo › Settings › Developer › Glasses runtime and look at **Recovery backup** (glasses that report caps bit 17 only). It says "Backup looks complete", "Backup looks incomplete", "Backup missing" or "Cannot tell", and why. It repeats the installer's own checks of the backup: the file list is there and parses, it lists the installer, every listed file is there and fits its place in flash, and the three system images start with the erased word the installer requires. It does not compare the bytes. The status word checks names, sizes and first bytes, so only the computer tool's COMPLETE opens a flash step. After an update the backup is written a few seconds after the new firmware confirms, so stay connected for 5 minutes before you read it. "Cannot tell" also covers a partition that is not mounted and any check that failed. A verdict is shown only for the current connection and the firmware that runs now: after a link drop, a restart, an update or a failed or refused refresh the page says "Not checked" and when the last answer was read. Refresh to ask again. The glasses only read files for this; nothing is written. (The page on the phone: host tests only. What the glasses report: also seen in the emulator. Neither has been tried on the glasses.)

If something seems wrong:

- **The glasses have not reconnected 30 minutes after the update restarted them.** Follow rule 2: look into the glasses first. The one restart there starts the rollback if the new firmware hung early. With no backup from an earlier confirmed update, it can leave them in the installer. (Emulator only.)
- The glasses **lost power** during a transfer, an install or the first start. This is the one time to charge them before they have reconnected: charge them until they start by themselves, then leave them alone. Tell us whatever version they show.
- **The glasses stop answering the phone** at any other time. Restart them by rule 1, then reconnect. (Device-tested on locked glasses.)
- **They restart once or twice more by themselves after an update.** Wait. A rollback runs in the installer and needs one or two restarts. (Emulator only.)
- **The flashed firmware misbehaves, but the glasses still talk to the phone.** Flash the stock package that your phone build carries, as in [Going back](../ios-addon/OTA.md#going-back): from C41 that is stock 1.0.7.22. Flashing TMG builds from the app is device-tested, and so is flashing while the glasses are locked. Stock 1.0.7.22 was flashed from C40 over TMG26 (device-tested, 2026-12-18). Going back from TMG27 to stock 1.0.7.22 ran in the emulator only. For the 1.0.6.11 builds, a flash back to stock has not been tried on the glasses; in the emulator, an install from TMG15 to stock completed; TMG17 has the same installer, but that install has not been run from TMG17.
- **They restart again and again** (more than three times after the first restart, our choice) **and never come back to either firmware.** We have no tested way out of this. Stop, and tell the developer what you saw.

## What survives a flash and a factory reset

All of this is **not tested**. It comes from reading the firmware.

**A flash** rewrites the firmware images (the main one, Bluetooth, the co-processor and audio) and a few small support files. It does not touch the user files in the glasses' data storage, the small settings file system, or the factory and calibration areas. On TMG builds the lock record survives a flash, stock included.

**The backup area** is written, as far as we read, only by the update itself. It is also reformatted, and the backup lost, if it fails to mount at start.

**A factory reset**: the stock firmware has three wipe routines. All three erase the user-data, report and log areas in flash. One then deletes everything in the data storage except the update folder. The other two reformat the whole data storage, update folder included. As far as we read, none of them touches the firmware images or the backup area. The five-press gesture does nothing on Strix OS 1.0.6.11, and the resets that the phone can start don't use the routines that delete or reformat the data storage. On TMG builds the lock record stays, as far as we read.
