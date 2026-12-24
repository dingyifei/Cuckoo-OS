# When a firmware update goes wrong

This page covers what the RayNeo iO glasses do when a firmware update fails, and what your way back is. It describes the Cuckoo OS firmware 1.0.7.22.2 and stock Strix OS 1.0.7.22, the two firmware packages in the phone build C44, and an update from 1.0.7.22.1. The steps of a flash and of the way back are in [OTA.md](../ios-addon/OTA.md).

1.0.7.22.2 ships RayNeo's installer unchanged, as 1.0.7.22.1 did. Its ZIP differs from stock 1.0.7.22 only in the main firmware, the Bluetooth firmware and the package list, and from 1.0.7.22.1 only in the main firmware and the list.

What the glasses do when an update fails comes from running the firmware in an emulator and from reading its code, not from failures on real glasses. The emulator is a model of the hardware, so a result there is evidence, not proof. The results for corrupt packages and for interrupted installs come from the installer of Strix OS 1.0.6.11. By its code, the installer of 1.0.7.22 works in the same way. Nothing here makes flashing safe. A bad flash can leave the glasses unusable, and this page does not promise a way back from every case.

## How an update works

1. The phone app checks every file of the package against its pinned hash, then sends it. The glasses store it in a staging folder and check each file's checksum as it arrives.
2. The glasses restart into the installer, a small program kept in its own area of flash, apart from the main firmware.
3. The installer writes the new images, reads the main ones back, and marks them bootable last. Then it writes a pending-update record and restarts.
4. On every start, a boot check decides whether to run the installer or the main firmware. With a pending update, it lets the new firmware start once.
5. The new firmware must confirm within about 10 s of its update service starting. It confirms when Bluetooth advertising starts successfully. Confirming clears the pending record. The 10 s limit is armed only once that service has started: a firmware that hangs earlier is not restarted by it.
6. After confirming, 1.0.7.22.2 renews the recovery backup from the update's own files, in the background. Until Glasses runtime says "Backup complete", the backup can be the old one, an unfinished one or none. Stock 1.0.7.22 does not renew the backup.

A failed update restores the recovery backup, whatever it holds:

| The glasses | What the backup holds |
|---|---|
| Run 1.0.7.22.1, and Glasses runtime says "Backup complete" | 1.0.7.22.1. A failed update to 1.0.7.22.2 brings 1.0.7.22.1 back |
| Run 1.0.7.22.2, and it has not finished renewing the backup | 1.0.7.22.1, an unfinished set or none |
| Run 1.0.7.22.2, and Glasses runtime says "Backup complete" | 1.0.7.22.2 |
| Went back from 1.0.7.22.2 to stock 1.0.7.22 | Still 1.0.7.22.2 |
| Moved from 1.0.6.11 to stock 1.0.7.22, and no Cuckoo OS firmware has renewed it since | The last 1.0.6.11 firmware that confirmed, for example TMG26 |

**What you see after a fallback.** The glasses show "Update Failed" at their next start. The version on the phone stays 1.0.7.22, so it doesn't tell; Glasses runtime does: it names "Cuckoo OS 1.0.7.22.1" with the build code that starts with `4d20ada7`, or "Cuckoo OS 1.0.7.22.2" with `5cf84cd6`. The installer only reads the backup, so by the code it should still say "Backup complete" for the firmware that came back. What to do is in [OTA.md](../ios-addon/OTA.md#if-the-glasses-fell-back-to-107221).

**The resource files.** Pictures, the Bluetooth controller file and others lie in two folders, of which one is in use. 1.0.7.22.1, 1.0.7.22.2 and stock 1.0.7.22 have the same ones, so an update between them doesn't switch the folder and sends none of them again. Before the glasses restart into the installer, they fill the other folder too and check it. In the emulator a power cut in the middle of the update's record left the glasses on the other folder, and TMG28 started from it.

## What happens if…

| If… | What the glasses do |
|---|---|
| The new firmware's update service starts, but the firmware does not confirm within about 10 s | They restart into the installer on their own, restore the backup and start it. The old firmware then reports a failed update. |
| The new firmware hangs before its update service starts | The 10 s limit never starts, so it does not restart them, and they can stay stuck. One restart then rolls back to the backup. What to do: rule 2 in [OTA.md](../ios-addon/OTA.md#rule-2-after-every-flash), which looks into the glasses first. |
| The new firmware crashes, or the glasses restart for any reason, before it confirms | One restart is enough. The next start goes to the installer, which restores the backup and starts it. The new firmware gets no second try. |
| The package is corrupt | The phone app refuses a package whose files do not match the pinned hashes, before it sends anything. The installer itself checks no hash, does not compare file sizes with the package list, and ignores a wrong checksum in that list. It writes a corrupted or cut-short image without complaint. One that crashes at start is rolled back, as in the row above, but it can also hang in a crash loop and never restart. A corrupt image that does not crash before it confirms would be confirmed. |
| A restart interrupts the install | The installer starts the interrupted step again and finishes. The glasses end on the new firmware. |
| Power loss interrupts the install | This depends on whether a boot-mode flag survives a power loss, which is not known. If the flag is lost: a cut early in the install starts the old firmware, and the update is not applied. A cut during the main write lets the installer resume and finish. A cut in a very short window at the end, after the images are marked bootable and before the pending record is written, starts the new firmware with no check at all. Nothing can then roll it back on its own, even if the backup is good. In the emulator, TMG28 over TMG27 started and stayed up after such a cut. |
| There is no recovery backup | If the new firmware then fails to confirm, or crashes, the installer finds nothing to restore. It keeps the failure state and restarts to try again, every few seconds, with no end. Neither firmware starts again. |
| Something interrupts the glasses after the new firmware confirmed | They run the new firmware normally. If 1.0.7.22.2 had not finished renewing the backup, it tries again at the next start, three times at most. Restarts in the last part of that work can leave no backup until the next confirmed update ([known limits](../ios-addon/RELEASE.md#known-limits)). |

## What is not known

- **The real boot loader.** The code that runs first at power-on is not in the update packages. The glasses keep two copies of the installer and a [record that names the one in use](flash-dump-design.md#the-installer-mark); how the boot loader uses that record is not known.
- **A bad file in the transfer.** By the code, the glasses refuse a file whose checksum is wrong. This is untested.
- **Power loss.** Whether the boot-mode flag and memory survive a power loss, a flat battery or a watchdog reset is not known. Every interruption result above depends on this. A cut inside a single flash write is untested.
- **Hangs.** Whether a watchdog restarts glasses that hang in a crash loop is not known. If they do restart, the same rollback is expected as for a crash before the firmware confirms.

## Three rules

They go with the ones in [OTA.md](../ios-addon/OTA.md#three-rules) and hold for every flash. "Ask for help" means: ask the developer, with a photo of what the glasses show and the wire log (Cuckoo › Settings › Developer › Wire log › **Export logs**). The log can hold device identifiers and message contents: share it only privately with the developer, never in a public issue.

### Rule 1: restarting the glasses with the knob

> Unfold the glasses. **No press shortly before the hold:** if you pressed the knob, for example to wake the display, don't touch it for at least one full minute. Then hold it down **once**, without a press first, until they restart.
>
> **Never press the knob several times and then hold it, folded or not.** Five presses and a hold is RayNeo's gesture for the factory reset. By its code the firmware ignores the gesture, but that is untested, so don't count on it. Never hold the knob while the glasses are folded, either.
>
> After the restart they may restart once or twice more by themselves; leave them alone. If holding does nothing, stop and ask for help.

The hold takes about 10 seconds. While an update is being sent or installed, the firmware sets it to 40 seconds, but don't restart the glasses then. If nothing has happened after 20 seconds, let go: that counts as "does nothing".

### Rule 2: after every flash

> 1. **Leave RayNeo open and don't touch the glasses until the phone has reconnected.** No restart, no power-off, no case, no clip.
> 2. **Then close RayNeo completely (swipe it away) and open it again.** Not earlier.
> 3. Look at the version. After a flash of 1.0.7.22.2, keep the glasses connected until Glasses runtime says "Backup complete" ([OTA.md](../ios-addon/OTA.md#let-the-backup-refresh)).
> 4. **Not reconnected 30 minutes after they restarted? Look into the glasses first,** as below. The 30 minutes are a rule of thumb, not a measured time.

A dark display is normal. To look, press the knob once, briefly, and wait 5 seconds. Still dark: wait a minute and press once more. No further presses.

| The glasses show | What you do |
|---|---|
| Home screen, PIN screen, "Update Failed", or any other page | **No restart, no new flash.** Photograph it, export the log, ask for help |
| **A logo or a small pair of glasses that stays** | No restart, no new flash. **Ask for help at once. Don't wait it out:** an empty battery acts like a restart |
| They restart again and again: more than three times after the first restart | Film it, ask for help |
| **Nothing, after both presses** | **First leave the knob alone for at least one full minute. Then** restart them **once** by rule 1. Wait another 30 minutes. Still not reconnected: stop, no second restart, ask for help |

### Rule 3: a transfer that stops

> **Before the transfer started,** nothing was flashed. Export the log before you try again.
>
> **After it started, for any reason** (a call, the app closed, the link lost, "Stopped: …"), the glasses may have all files and install by themselves. So rule 2 applies. If the app was closed, open it again. Then look at the version and export the log. **No second try before you know what the glasses run.**
>
> If you didn't see them restart, count the 30 minutes from the moment the transfer stopped. Not sure whether it had started? Act as if it had.

## Practical advice

Before you flash:

- Charge the glasses to at least the level [OTA.md](../ios-addon/OTA.md#before-you-start) asks for (50 %), then take them off the clip or out of the case. Keep the glasses and the phone on and connected for the whole update.
- Read the three rules above.
- Keep the Cuckoo OS build of the RayNeo app installed, and install every new build over it. It is the only supported flashing route. Deleting it wipes the pairing and the flash gate's state.
- Flash only the pinned packages in [OTA.md](../ios-addon/OTA.md). The installer checks no hash, so the phone's check is the one to rely on against a corrupt package.
- Do not interrupt the update. Wait until the glasses have restarted and reconnected to the phone.
- After the flash, follow rule 2. A restart before the new firmware confirms rolls the update back, and with no backup it leaves them in the installer.
- To see whether the glasses hold a backup, open Cuckoo › Settings › Developer › Glasses runtime, tap **Refresh status** and look at **Recovery backup**. TMG27 and newer Cuckoo OS firmware answers; stock doesn't. For 1.0.7.22.2 the phone needs C44. "Backup complete" means that the glasses checked the contents of every file when they wrote the backup, and that each file is still there with the right size. What the other answers mean and what to do is in [OTA.md](../ios-addon/OTA.md#let-the-backup-refresh). The answer counts only for the current connection and the firmware that runs now: after a link drop, a restart or an update, refresh again. The glasses only read files for this.
- To compare the backup's contents with a ZIP, make a flash copy and check it with the [computer tool](flash-dump-design.md#checking-the-recovery-backup).

If something seems wrong:

- **The glasses have not reconnected 30 minutes after the update restarted them.** Follow rule 2: look into the glasses first. The one restart there starts the rollback if the new firmware hung early. With no recovery backup, it can leave them in the installer.
- The glasses **lost power** during a transfer, an install or the first start. This is the one time to charge them before they have reconnected: charge them until they start by themselves, then leave them alone. When they have reconnected, look at the version.
- **The glasses stop answering the phone** at any other time. Restart them by rule 1, then reconnect.
- **They restart once or twice more by themselves after an update.** Wait. A rollback runs in the installer and needs one or two restarts.
- **The flashed firmware misbehaves, but the glasses still talk to the phone.** Flash stock 1.0.7.22 from C44, or 1.0.7.22.1 from C43, while Glasses runtime says "Backup complete", as in [Going back](../ios-addon/OTA.md#going-back). You can flash while the glasses are locked. Both ways back from 1.0.7.22.2 are untested.
- **They restart again and again** (more than three times after the first restart) **and never come back to either firmware.** There is no known way out of this. Stop, and ask for help.

## What survives a flash and a factory reset

This comes from reading the firmware code and is untested.

**A flash** rewrites the firmware images (the main one, Bluetooth, the co-processor and audio), the installer and a few support files. It does not touch the settings, or the factory and calibration areas. Files in the glasses' data storage stay, with one exception: when room is short, 1.0.7.22 deletes the recordings on the glasses before the transfer. A backup renewal that did not finish keeps about 16 MB taken, which makes that more likely. Copy recordings you want to keep to the phone first. The lock record survives a flash, stock included.

**The backup area** is written, as far as the code shows, only by the renewal after an update, in TMG27 and newer Cuckoo OS firmware. It is also reformatted, and the backup lost, if it fails to mount at start. If a file in it can no longer be read, every renewal can stop at that file: Glasses runtime then keeps saying "Backup not complete", and a fallback from it would not work.

**A factory reset**: the stock firmware has three wipe routines. All three erase the user-data, report and log areas in flash. One then deletes everything in the data storage except the update folder. The other two reformat the whole data storage, update folder included. As far as the code shows, none of them touches the firmware images or the backup area. Five presses and a hold of the knob is RayNeo's gesture for the reset. By the code 1.0.7.22 ignores it, so it starts none of these routines. Never try it: no test has confirmed that. The resets that the phone can start don't use the routines that delete or reformat the data storage. The lock record stays, as far as the code shows.
