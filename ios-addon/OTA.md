# Flashing TMG27 from C41

**C41 + TMG27 is released** (2026-12-19, tags `app/c41` and `fw/tmg27`). Hashes and the device result are in [RELEASE.md](RELEASE.md#c41--tmg27-cuckoo-os-on-strix-os-10722).

This guide moves the RayNeo iO glasses from stock Strix OS 1.0.7.22 to TMG27, our full-feature firmware on 1.0.7.22, with the Cuckoo OS phone build C41. It is step 8 of the plan: A (the trial), then B (the flash), then C (the backup refresh) and D (the device check). You do every step yourself, on your own iPhone.

After it, the Cuckoo OS features are back on the glasses: the board, music, navigation, the focus timer, the charge limit and the PIN lock.

## Current build: C41

C41 is RayNeo AI 1.0.37 (557) with the Cuckoo OS features, C40's recorder and flash wizard, and the wire log. It carries two firmware packages: **TMG27**, for glasses on 1.0.7.22, and **RayNeo's stock 1.0.7.22**, for the way back.

| | |
|---|---|
| Folder | `signed-20261218-2344-c41-tmg27-wirelog` |
| App | `TurboIO-local-only.ipa`, SHA-256 `6755c1090fb803ed893daad2044c69048f32b9fa7450e84a7cf5ff46acad6146` |
| TMG27 | `TurboWeReadCandidate.zip`, 11,104,081 bytes, SHA-256 `2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602` |
| Stock 1.0.7.22 | `TurboStockFirmware.zip`, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| TMG27's build code | Glasses runtime shows the code that starts with `d05c7eca` |

**C41 can't tell TMG27 from stock 1.0.7.22.** Both report 1.0.7.22, and C41 offers either package to either. Pick the package under **Firmware to install** by what you mean to do, and go by the name **TMG27**. Don't send TMG27 to glasses that already run TMG27, or stock to glasses that already run stock.

## Step 8 A: the trial

Stock stays on the glasses. Nothing here sends firmware.

1. The glasses reconnect **without pairing**, RayNeo › Glasses › Software version shows **1.0.7.22**, and login works.
2. **With the download window closed,** switch Auto Update on, then off.
3. Glasses runtime › **Refresh status** says "No answer. That is expected with RayNeo's original firmware." It may say instead "No answer, although these glasses answered before. Check again.": C41 still remembers TMG26's answers from before step 6. That is expected on your glasses.
4. Open the window (Cuckoo › **Glasses firmware**, **Continue**, **Open download for 15 min**, **Go to RayNeo**) and download TMG27 once. "Downloaded package" must say "Every file matches TMG27". If it fails because the folder still holds stock, tap Download once more with the window open. **Don't tap Start install in the trial.**

## Before you start

1. The glasses at **40 % or more**. Take them off the clip or out of the case, unfold them, keep them near the phone. No charging until they have reconnected after the install.
2. **REC is on:** the red mark **录制** at the top left. If not, open Cuckoo › **Wire log**, switch on **Record channel traffic** and **Start recording at launch**, and close and reopen RayNeo. We read the result of the flash from this log.
3. Make no recordings (Life Log, Recorder) until TMG27 runs. You don't need those of 2026-12-19: 1.0.7.22 may delete them for room during the update.
4. Never delete the RayNeo app, and never tap Unpair, Unbind, Remove or Forget This Device: that wipes the pairing.

## Three rules

### Rule 1: restarting the glasses with the knob

Unfold the glasses. Don't touch the knob for a minute, then hold it down **once** until they restart: about 10 to 20 seconds. They may restart once or twice more by themselves.

**Never press five times and then hold: that is the factory reset.** Never hold the knob while the glasses are folded.

### Rule 2: after every flash

Leave RayNeo open and the glasses alone until the phone has reconnected after the restart: no restart, no case, no clip. They may connect for a moment before the restart; that doesn't count. Then close RayNeo completely, open it again, and read the version.

### Rule 3: a transfer that stops

Before the transfer started, nothing was flashed. After it started, for any reason (a call, the app closed, the link lost, "Stopped: …"), the glasses may have all files and install by themselves: rule 2 applies. Don't start a second transfer before you know what runs.

## Flash

1. Open Cuckoo › **Glasses firmware**. **Firmware to install** must say **TMG27**; pick it if it says Stock 1.0.7.22 (that sends the wizard back to its first step). The card reads **Ready to continue**, with "TMG27 package: Verified on this phone", "Local download source: Running", "Transfer protection: On", "Auto Update off: Off" and "Start recording at launch: On". The glasses line reads "Read · TMG27 accepts it" on stock and TMG27 alike.
2. Tap **Continue**, **Open download for 15 min**, **Go to RayNeo**.
3. RayNeo › Glasses › Software version: the offer must name **"Cuckoo OS TMG27 PRIVATE EXPERIMENT"**. If it says "Stock 1.0.7.22" or anything else, don't tap it.
4. Tap Download and wait for "Ready to install". RayNeo may reuse the trial's files. Don't tap Start install yet; go back to Cuckoo.
5. "Downloaded package" must read "Every file matches TMG27". If it fails because the folder still holds stock, tap Download once more with the window open. If it names files that don't belong to this build, see [Folder already in use](#folder-already-in-use-文件夹已被占用).
6. Tap **Install** in the step bar. "Glasses version read" must read "Read · TMG27 accepts it". If it says "Read it on the RayNeo firmware page", tap **Fix**, open the Software version page once and come back. There is no "Read installer mark" row for TMG27; if there is one, the stock package is picked.
7. **Recovery backup.** Stock glasses can't show their backup, so the wizard asks for one extra tap.
   - Tap **Check glasses**. Expected: "No answer. That is expected with RayNeo's original firmware."
   - Tap **Go on without checking**, then **Go on without checking** again in the sheet ("Go on without a complete backup?").
   - "No answer, although these glasses answered before. Check again.": tap **Check again** once, then **Go on without checking**.
   - A real answer about a backup ("The recovery backup is complete.", "… not complete.", and the like) means the glasses don't run stock: don't go on.
   - "Reading status…" or "The question is still on its way. …": wait. "The glasses can't answer now. …": unfold and unlock the glasses, close any app on the lens, then **Check again**.
8. Wait one minute after RayNeo shows the glasses as connected. If the page says "Bluetooth is still connecting. …", wait until the text is gone before you authorize.
9. Tap **Authorize install**, check that the sheet names TMG27 ("Install TMG27 on these glasses?"), and tap **Authorize**. (The sheet's "80 percent" is fixed text; 40 % is enough.) The row reads "Authorized · tap Start install in RayNeo". It allows one transfer, for 15 minutes, on this connection only. To cancel before Start install, tap **Revoke authorization**.
10. Tap **Go to RayNeo**, then **Start install**, once.
11. Leave RayNeo open and in front, the phone awake, and the glasses alone. Cuckoo's Install row reads "Installing · N parts verified".
12. RayNeo finishes and the glasses restart. Note the time. Then [rule 2](#rule-2-after-every-flash).

## The first start

[Rule 2](#rule-2-after-every-flash): leave RayNeo open and the glasses alone until the phone has reconnected. Then close RayNeo completely, open it again, wait until the glasses show as connected, unfold them, and tap **Refresh status** in Glasses runtime.

What the glasses show during the install:

| | |
|---|---|
| 1 | "Receiving update..." with a bar |
| 2 | "Your glasses will restart to finish the update" |
| 3 | A small pair of glasses with three moving marks, then dark: the installer is working |
| 4 | RayNeo's logo |
| 5 | "Update Completed, Strix OS 1.0.7.22", for about 3 seconds ("Update Failed" instead if TMG27 failed and TMG26 came back) |
| 6 | The home screen, then dark |

A dark display is normal. "Update Completed, Strix OS 1.0.7.22" doesn't tell TMG27 from stock; the build code does.

| After the reconnect | What it means | Next |
|---|---|---|
| 1.0.7.22, and Glasses runtime shows the code that starts with **`d05c7eca`** | TMG27 runs | [C](#c-let-the-backup-refresh-first) |
| 1.0.7.22, and **Refresh status** says "No answer. That is expected with RayNeo's original firmware." | Nothing was installed; stock still runs | Export the log, tell us |
| **1.0.6.11** | The glasses fell back to TMG26 | [If the glasses fell back to TMG26](#if-the-glasses-fell-back-to-tmg26) |
| "Running on the spare Bluetooth file", or a code the table doesn't name | Not known | Screenshot, export the log, tell us |
| A request to pair, or an error about the app, a certificate or an identity | Not known | Don't pair, don't log out; tell us |

### Not reconnected

Check the phone first: unlocked, next to the glasses, Bluetooth on. Then press the knob once, briefly, and wait 5 seconds; if still dark, once more a minute later.

| The glasses show | What it means | Next |
|---|---|---|
| Home screen, board or PIN screen | A firmware runs (the PIN screen can be TMG26 or TMG27) | Tell us |
| "Update Failed" | TMG26 came back | [If the glasses fell back to TMG26](#if-the-glasses-fell-back-to-tmg26) |
| A logo or a small pair of glasses that stays, or restarts again and again | Not known | Tell us at once; an empty battery acts like a restart |
| Nothing after both presses | The firmware, or only the display | Restart once by [rule 1](#rule-1-restarting-the-glasses-with-the-knob). If the new firmware never finished its start, that brings TMG26 back |

There is no version page in the glasses; the version shows only on the phone and in row 5 above. If the glasses lost power during the transfer, the install or the first start, charge them until they start by themselves, then leave them alone until the phone reconnects.

Don't install RayNeo from the App Store: it replaces C41, needs a new pairing, and may move the glasses to 1.0.8.

## If the gate refuses, or the transfer stops

Go by Cuckoo's Install row (Cuckoo › Glasses firmware, step **Install**), not by RayNeo's message.

| The Install row says | What it means | Next |
|---|---|---|
| "The connection to the glasses changed, so the authorization ended. Nothing was installed this time. …" (before or right after Start install) | Nothing was sent | Wait one minute, read the version again with **Fix**, settle the Recovery backup row as in point 7, authorize again, Start install |
| "The 15 minutes are over. No install was started and nothing was sent to the glasses. …" | Nothing was sent | Authorize again and tap Start install right after it |
| "The connection changed a second time, so this authorization ended too. …" | Nothing was installed; the page doesn't allow another try | Export the log, tell us |
| "The glasses now report something else about their firmware, so the authorization ended. …" | Nothing was installed; the version answer changed | Export the log, tell us |
| "The glasses refused the update. Nothing was installed. …" | The glasses said no before any part was sent | Export the log, tell us |
| "Not authorized" with no reason, after Start install | RayNeo may have been ended mid-transfer; parts may be on the glasses | [Rule 3](#rule-3-a-transfer-that-stops) |
| "Stopped: …" or "Installing", and RayNeo reports a failure | Parts may be on the glasses | [Rule 3](#rule-3-a-transfer-that-stops) |

Tap **Check** in the step bar to read a long reason in full.

If you tapped Start install by mistake and the row says "Installing", let it run.

## C: let the backup refresh first

TMG27 copies itself into the recovery backup at its first start. Don't restart the glasses or start an update until it says "Backup complete". Keep them connected and unlocked, and tap **Refresh status** in Glasses runtime: the first tap shows TMG27's code, the second the backup.

| It says | Next |
|---|---|
| **"Backup complete"** | Go on with D |
| "Backup in progress" or "Backup stalled" (the page: "Wait for the recovery backup to finish. This can take up to 8 minutes.") | Wait, then tap **Refresh status** again. If it stays that way past 8 minutes, restart the glasses once by rule 1 and wait 8 minutes more |
| "Backup not complete" | Restart the glasses once by rule 1 and wait 8 minutes. Still not complete: tell us |
| "Older version's backup" (TMG27 never sends it) | Don't flash anything: a failed update would fall back to an older build. Tell us |
| Anything else, or no answer | Close and reopen RayNeo and look again. Still the same: tell us |

A refresh that hangs inside a stock file call keeps updates refused until it returns or the glasses restart.

## D: the device check

After "Backup complete":

- Menu and all pages (15 tiles, or 16 with Muse), board, notifications, and fonts in English and Chinese: everything draws whole, with no boxes and no cut characters.
- The lock (switch it on again first), battery hold and charge limit, music, Do Not Disturb, and Live Rewind (start and end it unlocked; locked, it must not start).
- New in C41 and TMG27: the lock page shows "Head motion: on" or "Head motion: off since restart"; Glasses runtime shows the read-only wear-chip check; C41 no longer holds the teleprompter list.
- End Live Rewind and Muse yourself before you lock the glasses.

Then step 9: copy the flash again.

## After the flash

1. Cuckoo › Wire log › **Export logs** once the glasses have reconnected and C has started; old files are dropped when the log grows. Send it with screenshots of the version page and Glasses runtime, and the restart time.
2. Starting an update switches Do Not Disturb off; switch it on again if you want it. Check your last settings changes are still there.
3. Keep Auto Update off. Don't tap Download on the Software version page.

## Folder already in use (文件夹已被占用)

C41 checks RayNeo's download folder and names every file that doesn't belong to this build: "Files that don't belong to this build: … Don't install: it would be refused. …". The install stays closed. Nothing is flashed.

The known case is RayNeo's own old downloads, `thirdapk_<md5>.zip`. Export the wire log and send it with a screenshot of the row (share it privately: it can hold device identifiers). We send you the removal script, as on 2026-12-18; it backs the files up first. Then go on from point 4 of [Flash](#flash). Any other name: don't remove anything; tell us.

## Going back

Stock 1.0.7.22 in C41 is the way back from TMG27. Take it while TMG27's backup is "Backup complete": then a failed stock start returns to TMG27. With any other backup state, a failure could fall back to TMG26.

Right before you send stock, on the same connection:

1. **Cuckoo › Glasses runtime › Refresh status:** the Recovery backup row says **"Backup complete"** and shows the code that starts with `d05c7eca`.
2. **Cuckoo › Glasses firmware**, pick **Stock 1.0.7.22**, step Install, row Recovery backup, **Check glasses:** it says **"The recovery backup is complete."** No "Go on" button is offered then.

Then flash as in [Flash](#flash), points 2 to 12, with the offer naming stock 1.0.7.22. If the wizard offers **Go on anyway** or **Go on without checking**, the backup isn't confirmed: don't go back then; tell us.

"1.0.7.22" doesn't say which firmware runs: the build code in Glasses runtime and our tiles in the menu (after RayNeo's) do. Flashing stock doesn't refresh the backup.

### If the glasses fell back to TMG26

TMG26 runs, and nothing is urgent. The menu looks stuck: the selection stays on Recorder, because TMG26 runs with 1.0.7.22's picture files. That is known. Don't open Recorder; if it opens, leave it and it goes back to the menu.

Tell us. The installer mark is read before anything else is flashed. TMG26 may have to go on once more first, which C41 can't send: that takes the recovery version of the app, which carries only TMG26 and is built when a flash actually falls back.

## Known limits

- C41 can't tell TMG27 from stock 1.0.7.22: pick by the name, and never the same package again onto the same firmware.
- "No answer, although these glasses answered before" can show on stock glasses: C41 remembers TMG26's answers from before step 6, until a C41 authorization clears them.
- On 1.0.37 the floating Cuckoo button lies over RayNeo's photo picker and share sheet and takes a tap there.
- The wire log doesn't mask names with three or more words after a dot (`token.a.b.c=`). Send it only privately.
