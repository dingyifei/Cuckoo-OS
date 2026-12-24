# Flashing 1.0.7.22.2 from C44

This guide moves RayNeo iO glasses that run 1.0.7.22.1 to 1.0.7.22.2, the next Cuckoo OS firmware on Strix OS 1.0.7.22, with the Cuckoo OS phone build C44. It also covers the ways back. The order is: install C44, check the glasses, download the package to the phone, flash, then let the backup refresh. You do every step yourself, on your own iPhone.

Flashing is high risk: a bad flash can leave the glasses unusable, and recovery is not guaranteed. The guide is only for glasses that run 1.0.7.22.1 and say **"Backup complete"**. If 1.0.7.22.2 then fails its first start, the glasses go back to 1.0.7.22.1. It doesn't cover glasses on TMG28 or older, on stock 1.0.7.22 or on 1.0.6.11.

Where a step says **stop** or **ask the developer**: no new flash and no more restarts until you know what happened. Export the wire log (**Export logs** on its page) and share it only privately with the developer, never in a public issue: it can hold message contents and device IDs.

| Page | Where |
|---|---|
| Glasses firmware, "the wizard" here: its three steps are Check, Download and Install | Cuckoo › Glasses › **Glasses firmware** |
| Glasses runtime | Cuckoo › Settings › Developer › **Glasses runtime** |
| Wire log | Cuckoo › Settings › Developer › **Wire log** |

## Current build: C44

C44 is RayNeo AI 1.0.37 (557) with the Cuckoo OS features, the flash wizard and the wire log. It carries two firmware packages: **1.0.7.22.2**, for glasses on 1.0.7.22, and **RayNeo's stock 1.0.7.22**, for the way back to stock.

**Install C44 before you flash,** over the existing RayNeo app: C43 can't read the status of 1.0.7.22.2. C44 also works with 1.0.7.22.1; only screenshots and "Now playing" on Main need 1.0.7.22.2.

The app is `TurboIO-local-only.ipa`. The size and SHA-256 of the app and of both ZIPs are in the [release record](RELEASE.md#files).

All three firmwares report 1.0.7.22 to RayNeo's app, also 1.0.7.22.2, so the version doesn't say which one runs. The build code does, under **Firmware and build** in Glasses runtime:

| Firmware | Glasses runtime says | The code starts with |
|---|---|---|
| 1.0.7.22.2 | Cuckoo OS 1.0.7.22.2 | `5cf84cd6` |
| 1.0.7.22.1 | Cuckoo OS 1.0.7.22.1 | `4d20ada7` |
| Stock 1.0.7.22 | Not known (stock doesn't answer) | none |

The name is only shown. C44 offers either package to all three, so pick the package by what you mean to do. Don't send 1.0.7.22.2 to glasses that already run 1.0.7.22.2, or stock to glasses that already run stock.

## Before you start

1. **The glasses run 1.0.7.22.1 with a complete backup.** In Glasses runtime, tap **Refresh status**. Firmware and build says "Cuckoo OS 1.0.7.22.1", and Recovery backup says **"Backup complete"**. With any other answer, don't flash ([what the answers mean](#let-the-backup-refresh)).
2. **Both packages are good.** In the wizard, step Check, the "Cuckoo OS 1.0.7.22.2 package" must read "Verified on this phone" (tap **Show** next to "… checks passed" to see it). Pick **Stock 1.0.7.22** under **Firmware to install** and look at its line too: it is your way back. Then pick **Cuckoo OS 1.0.7.22.2** again. **With "Verification failed", don't go on:** nothing has been sent, and [the table below](#if-the-wizard-stops-you) says what to do.
3. **Auto Update is off.** The line "Auto Update off" must read "Off". If it reads "Not set yet · switch on, then off", go to RayNeo › Glasses › Software version while the wizard's download is closed, switch Auto Update on, then off. If it reads "On · tap Fix", tap **Fix**.
4. **REC is on:** the red mark **REC** (**记录中** when the app is in Chinese) at the top left, without "incomplete". If not, open the Wire log page, switch on **Record channel traffic** and **Start recording at launch**, and close and reopen RayNeo. The log shows how the flash went.
5. **Copy the recordings you want to keep to the phone.** 1.0.7.22 deletes the recordings on the glasses when it needs room for an update. Then make no recordings (Lifelog, Recorder) until 1.0.7.22.2 runs.
6. **The glasses at 50 % or more.** By its code, RayNeo's app doesn't start an install below that. Take them off the clip or out of the case, unfold them, keep them near the phone. No charging until they have reconnected after the install.
7. End a focus timer, a trip, music and mini-apps on the glasses.
8. Never delete the RayNeo app, and never tap Unpair, Unbind, Remove or Forget This Device: that wipes the pairing.

## Three rules

### Rule 1: restarting the glasses with the knob

Unfold the glasses. Don't touch the knob for a minute, then hold it down **once** until they restart: about 10 seconds. If nothing has happened after 20 seconds, let go and ask the developer. They may restart once or twice more by themselves.

**Never press the knob several times and then hold it, folded or not.** Five presses and a hold is RayNeo's gesture for the factory reset. By its code the firmware ignores the gesture, but that is untested, so don't count on it. Never hold the knob while the glasses are folded, either.

### Rule 2: after every flash

Leave RayNeo open and the glasses alone until the phone has reconnected after the restart: no restart, no case, no clip. They may connect for a moment before the restart; that doesn't count. Then close RayNeo completely, open it again, and look at the build code.

Authorizing an install makes the phone forget which glasses it knows, because other firmware may run on them afterwards. So after a flash Home says "Ask these glasses once to use Cuckoo OS functions" ("检测这副眼镜一次，即可使用咕咕OS 功能"), and a page for the glasses asks "Ask these glasses?" ("检测这副眼镜？"). Tap **Refresh status** in Glasses runtime, or **Ask these glasses**, once. Until the glasses answer, Cuckoo OS sends them nothing else, so the charge limit and "Stay unlocked while worn" are off too.

### Rule 3: a transfer that stops

Before the transfer started, nothing was flashed. After it started, for any reason (a call, the app closed, the link lost, "Stopped: …"), the glasses may have all files and install by themselves: rule 2 applies. Don't start a second transfer before you know what runs.

## Flash

### Check and download

Nothing in this part sends firmware to the glasses.

1. Open the wizard. **Firmware to install** must say **Cuckoo OS 1.0.7.22.2**; pick it if it says Stock 1.0.7.22 (that sends the wizard back to its first step). The card reads:

   | | |
   |---|---|
   | On the glasses | "Read · Cuckoo OS 1.0.7.22.2 accepts it". It reads the same on 1.0.7.22.1, 1.0.7.22.2 and stock |
   | Firmware now | "Cuckoo OS 1.0.7.22.1", or "Not known" until the glasses have answered on this connection |
   | In this app | "Cuckoo OS 1.0.7.22.2" |
   | Below | **Ready to continue** |

   If "On the glasses" says "Not confirmed", open RayNeo › Glasses › Software version once and come back.
2. Tap **Continue**, **Open download for 15 min**, **Go to RayNeo**. RayNeo shows the update only while this download is open. If the 15 minutes run out before you tap Start install, open it again; an authorization has to be revoked first.
3. RayNeo › Glasses › Software version: the page shows the description of the offer, never its name. It must read **"PRIVATE EXPERIMENT: AP and BTH modified, other 17 payloads unchanged. Runtime unverified."** If it reads "Stock 1.0.7.22." or anything else, don't tap Download. The description is the same for 1.0.7.22.1, so it doesn't say which Cuckoo OS firmware is offered: that is the one under **Firmware to install** in Cuckoo, and point 5 checks the files. (The wire log holds the name, "Cuckoo OS 1.0.7.22.2 PRIVATE EXPERIMENT".)
4. Tap Download and wait for "Ready to install". **Don't tap Start install yet;** go back to Cuckoo.
5. "Downloaded package" must read "Every file matches Cuckoo OS 1.0.7.22.2". Before the download it can name `OtaFileInfo.json` as missing or not matching, because the folder still holds 1.0.7.22.1: that is expected. If it still says so afterwards, tap Download once more with the download open. If it names files that don't belong to this build, see [Folder already in use](#folder-already-in-use-文件夹已被占用).

### Install

6. Tap **Install** in the step bar. "Glasses version read" must read "Read · Cuckoo OS 1.0.7.22.2 accepts it". If it says "Read it on the RayNeo firmware page", tap **Fix**, open the Software version page once and come back. If it says "Last read: …", see [the table below](#if-the-wizard-stops-you). There is no "Read installer mark" row for 1.0.7.22.2; if there is one, the stock package is picked.
7. **Recovery backup.** Tap **Check glasses** (or **Check again**, if the phone has asked by itself). It must say **"The recovery backup is complete."** The **Go on without checking** button, which stands at the bottom before the check, then disappears.

   **Never tap a "Go on" button here.** 1.0.7.22.1 answers this question, so without the good answer something is wrong. Check again as the table says; if a "Go on" button is still there then, stop.

   | It says | Next |
   |---|---|
   | "Reading status…" | Wait |
   | "The last answer no longer counts. Check again." or "The recovery backup has to be checked again." | The link changed or you left the app. Tap **Check again** |
   | "The glasses can't answer now. …" | Unfold and unlock the glasses, close any app on the lens, then **Check again**. If it stays, ask the developer; don't use the "Go on without checking" that the page names |
   | "No answer. …", with either ending, or "The question didn't reach the glasses. Try again." | Unfold and unlock the glasses, then **Check again** once. Still the same: stop |
   | "The question is still on its way. …" or "A focus timer, navigation, music or an app command was still running …" | Do what the text says, then check again |
   | "Wait for the recovery backup to finish. …" | Wait up to 8 minutes, then **Check again** |
   | "The recovery backup is not complete.", "… is for an older version. …", "Cuckoo OS can't tell …" | Stop. Don't tap **Go on anyway** |
8. Wait one minute after RayNeo shows the glasses as connected. If the page says "Bluetooth is still connecting. …", wait until the text is gone. If it is still there after five minutes, stop.
9. Tap **Authorize install**, check that the sheet names 1.0.7.22.2 ("Install Cuckoo OS 1.0.7.22.2 on these glasses?"), and tap **Authorize**. (The sheet's "80 percent" is fixed text.) The row reads "Authorized · tap Start install in RayNeo". It allows one transfer, for 15 minutes, on this connection only. To cancel before Start install, tap **Revoke authorization**.
10. Tap **Go to RayNeo**, then **Start install**, once.
11. Leave RayNeo open and in front, the phone awake, and the glasses alone. Cuckoo's Install row reads "Installing · N parts verified". N ends at 300 when the glasses already hold the resource files (pictures, the Bluetooth controller file and others), which 1.0.7.22.1 and 1.0.7.22.2 share.
12. RayNeo finishes and the glasses restart. The Install row goes on saying "Installing" until you close RayNeo; that is normal. Then [rule 2](#rule-2-after-every-flash).

**Don't install the same offer again.** Within the 15 minutes of the download, RayNeo can make the offer once more after a finished install. Don't tap it. If you did, nothing is sent, and the row says "Stopped: …" although the install went well: close RayNeo completely, open it again and look at the build code.

### If the wizard stops you

| It says | Next |
|---|---|
| "Verification failed" at the package | Nothing has been sent. Make room on the phone, close RayNeo completely and open it again: the wizard then replaces a cut-off copy by itself. Still the same: stop |
| "Last read: … The glasses haven't confirmed their last update yet. …" | Wait a few minutes, then read the version again with **Fix** |
| "Last read: …" with "This package doesn't take that version" or "No package here is for that version" | The glasses don't run 1.0.7.22, and this guide doesn't cover them. Stop |
| "Local download source: Starting…", and **Continue** stays off | Wait: a check that failed is repeated by itself after 3 seconds. Still the same: close RayNeo completely and open it again |
| "Not running · reopen RayNeo" | Close RayNeo completely and open it again |
| "Firmware install is off" | Read the reason below it, export the log and ask the developer |
| "The 15 minutes are over. …" | Nothing was sent. Authorize again |
| "The connection to the glasses changed, so the authorization ended. …" | Nothing was installed. Do what the text says, once |
| "The connection changed a second time, …" | Don't authorize again. Export the log and ask the developer |
| "The glasses refused the update. Nothing was installed. …" | Close RayNeo completely, open it again and check the recovery backup |
| "Stopped: …" after Start install | [Rule 3](#rule-3-a-transfer-that-stops) |

A row can cut a long reason short; tap **Check** in the step bar to read it in full. If you tapped Start install by mistake and the row says "Installing", let it run.

## The first start

What the glasses show during the install:

| | |
|---|---|
| 1 | "Receiving update..." with a bar |
| 2 | "Your glasses will restart to finish the update" |
| 3 | A small pair of glasses with three moving marks, then dark: the installer is working |
| 4 | RayNeo's logo |
| 5 | "Update Completed, Strix OS 1.0.7.22", for about 3 seconds ("Update Failed" instead if 1.0.7.22.2 failed and 1.0.7.22.1 came back) |
| 6 | The home screen, then dark |

A dark display is normal. "Update Completed, Strix OS 1.0.7.22" doesn't say which firmware runs; the build code does.

[Rule 2](#rule-2-after-every-flash): leave RayNeo open and the glasses alone until the phone has reconnected. Then close RayNeo completely, open it again, wait until the glasses show as connected, unfold and unlock them, and tap **Refresh status** in Glasses runtime.

| Glasses runtime shows | What it means | Next |
|---|---|---|
| **Cuckoo OS 1.0.7.22.2**, code `5cf84cd6…` | 1.0.7.22.2 runs | [Let the backup refresh](#let-the-backup-refresh) |
| **Cuckoo OS 1.0.7.22.1**, code `4d20ada7…` | 1.0.7.22.2 failed its first start and 1.0.7.22.1 came back, or nothing was installed | [If the glasses fell back to 1.0.7.22.1](#if-the-glasses-fell-back-to-107221) |
| "The glasses can't answer now. …" | They are folded or locked, or an app is on the lens | Unfold and unlock them, close the app, tap again |
| "Cuckoo OS, unknown build", or "No answer. …" twice | Not known | Take a screenshot and ask the developer |
| RayNeo shows another version than 1.0.7.22, a request to pair, or an error about the app, a certificate or an identity | Not known | Don't pair, don't log out; ask the developer |

### If the glasses fell back to 1.0.7.22.1

1.0.7.22.1 runs as before, and nothing is urgent. The glasses showed "Update Failed", the version still reads 1.0.7.22, and the build code starts with `4d20ada7`. By the code, the fallback leaves the backup as it was, so Recovery backup should still say "Backup complete" for 1.0.7.22.1.

If you didn't see the display, "Update Failed" and "nothing was installed" look the same on the phone. In both cases: export the log, ask the developer, and don't send 1.0.7.22.2 again before the reason is known.

### Not reconnected

Check the phone first: unlocked, next to the glasses, Bluetooth on. Then press the knob once, briefly, and wait 5 seconds; if still dark, once more a minute later.

| The glasses show | What it means | Next |
|---|---|---|
| Home screen, board or PIN screen | A firmware runs, 1.0.7.22.1 or 1.0.7.22.2 | Ask the developer |
| "Update Failed" | 1.0.7.22.1 came back | [If the glasses fell back to 1.0.7.22.1](#if-the-glasses-fell-back-to-107221) |
| A logo or a small pair of glasses that stays, or restarts again and again | Not known | Ask the developer at once; an empty battery acts like a restart |
| Nothing after both presses | The firmware, or only the display | Restart once by [rule 1](#rule-1-restarting-the-glasses-with-the-knob). If 1.0.7.22.2 never finished its start, that brings 1.0.7.22.1 back |

There is no version page in the glasses; the version shows only on the phone and in row 5 above. If the glasses lost power during the transfer, the install or the first start, charge them until they start by themselves, then leave them alone until the phone reconnects. What the glasses do in each case is in [When a firmware update goes wrong](../docs/recovery.md).

## Let the backup refresh

1.0.7.22.2 copies itself into the recovery backup at its first start. Until that is done the backup can be 1.0.7.22.1, an unfinished one or none. Don't restart the glasses or start an update until it says "Backup complete". Keep them connected and unlocked, and tap **Refresh status** in Glasses runtime.

| It says | Next |
|---|---|
| **"Backup complete"** | The update is finished |
| "Checking again: …" | Wait: the page asks again by itself |
| "Backup in progress" or "Backup stalled" (the page: "Wait for the recovery backup to finish. This can take up to 8 minutes.") | Wait, then tap **Refresh status** again. If it stays that way past 8 minutes, restart the glasses once by rule 1 and wait 8 minutes more |
| "Backup not complete" | Restart the glasses once by rule 1 and wait 8 minutes. Still not complete: ask the developer |
| "Older version's backup" (neither 1.0.7.22.1 nor 1.0.7.22.2 sends it) | Don't flash anything. Ask the developer |
| Anything else, or no answer | Close and reopen RayNeo and look again. Still the same: ask the developer |

A refresh that hangs inside a stock file call keeps updates refused until it returns or the glasses restart.

## After the flash

1. To keep the log of the flash, tap **Export logs** on the Wire log page once the glasses have reconnected and the backup refresh has started; old files are dropped when the log grows. Share it only privately: it can hold message contents and device IDs.
2. Starting an update switches Do Not Disturb off; switch it on again if you want it. Check that your last settings changes are still there.
3. Keep Auto Update off. Don't tap Download on the Software version page.
4. The home page of the glasses is the built-in one. To arrange your own, open Cuckoo › Glasses › **Dashboard** ([guide](../docs/dashboard.md)).

## Folder already in use (文件夹已被占用)

C44 checks RayNeo's download folder and names every file that doesn't belong to this build: "Files that don't belong to this build: … Don't install: it would be refused. …". The install stays closed. Nothing is flashed.

The package of 1.0.7.22.1 from the last flash is not such a file: the download of 1.0.7.22.2 replaces it. The known case is RayNeo's own old downloads, `thirdapk_<md5>.zip`. The folder is `Library/Application Support/ota` in the RayNeo app's data container; the iPhone's Files app doesn't show it. Back these files up, then remove them from the folder, and go on from point 5 of [Flash](#flash). If you can't reach the folder, ask the developer. Any other name: don't remove anything; ask the developer.

**Never delete the RayNeo app to clear the folder:** that wipes the pairing.

## Going back

There are two ways back from 1.0.7.22.2: to 1.0.7.22.1 with the phone build C43, and to stock 1.0.7.22 with C44. Both flashes are untested. Take either only while Glasses runtime in C44 says **"Backup complete"** for 1.0.7.22.2: then a failed start returns to 1.0.7.22.2. With any other backup state, a failure could fall back to an older build or to nothing.

Copy your recordings to the phone first. A layout that you sent from the Dashboard page stays on the glasses. 1.0.7.22.1 uses it too; stock doesn't read it, and it is used again when 1.0.7.22.2 is back.

### From 1.0.7.22.2 back to 1.0.7.22.1

C44 can't flash 1.0.7.22.1, so C43 goes on the phone first. C43 can't read the status of glasses that run 1.0.7.22.2, so it can't tell whether their recovery backup is whole. **Check that in C44, before you install C43.**

1. **In C44,** with the glasses connected and unlocked: Glasses runtime › **Refresh status**. It must name "Cuckoo OS 1.0.7.22.2" and say **"Backup complete"** ("备份完整"). **If it says anything else, don't go back:** if 1.0.7.22.1 then fails to start, the glasses may have nothing whole to fall back to. Go by [Let the backup refresh](#let-the-backup-refresh) first.
2. If you took a screenshot, tap **Delete picture** on the Glasses screenshot page. C43 doesn't know the picture and wouldn't delete it after 24 hours.
3. **From here until 1.0.7.22.1 has been sent, don't restart or update the glasses.**
4. Install C43 over C44. Never delete the app.
5. In C43 open Cuckoo › Glasses › **Glasses firmware**. **Firmware to install** must say **Cuckoo OS 1.0.7.22.1**. Go through [Flash](#flash) with it. C43's texts say "Cuckoo OS 1.0.7.22.1" where C44's say "Cuckoo OS 1.0.7.22.2", and "Firmware now" says "Not known". The description of the offer in RayNeo is the same as for 1.0.7.22.2, and N ends at 300 too. With C43 in Chinese, the REC mark is **录制**.
6. At the row **Recovery backup**, **Check glasses** says "No answer, although these glasses answered before. Check again.", also when you check again. That is expected here. Tap **Go on without checking**, then **Go on without checking** again in the sheet. This is the one case in which you go on without the answer, and only because step 1 said "Backup complete". If it gives any other answer, stop.
7. After the restart, [rule 2](#rule-2-after-every-flash) and [Let the backup refresh](#let-the-backup-refresh) hold for 1.0.7.22.1 as well. Glasses runtime must name "Cuckoo OS 1.0.7.22.1" with the code that starts with `4d20ada7`.

If 1.0.7.22.1 fails to start, the glasses return to 1.0.7.22.2 from the backup and show "Update Failed". C43 then gets no answer from them again: install C44 over C43 to see what runs.

### To stock 1.0.7.22

Stock 1.0.7.22 is the second package in C44. **It can't start if its list of recordings is damaged, and it has no guard against that.** After going back, make no recording of any kind on the glasses, and don't transfer or delete recordings.

Before you send stock, switch Reminders off (Cuckoo › Glasses › Reminders) and wait until "Removing reminders" is gone. If you forgot, [reminders.md](../docs/reminders.md) says how to get RayNeo's to-dos back on stock.

Right before you send stock, on the same connection:

1. **Glasses runtime, Refresh status:** Firmware and build says "Cuckoo OS 1.0.7.22.2" with the code that starts with `5cf84cd6`, and Recovery backup says **"Backup complete"**.
2. **The wizard,** pick **Stock 1.0.7.22**, and flash as in [Flash](#flash). Every text then names "Stock 1.0.7.22" in place of "Cuckoo OS 1.0.7.22.2": "Every file matches Stock 1.0.7.22", and the sheet. The offer in RayNeo must read "Stock 1.0.7.22." N ends at 285. A "Read installer mark" row goes away once the glasses' version is read; if it stays, stop.
3. **Recovery backup, Check glasses:** it says **"The recovery backup is complete."** If a **Go on** button is still there after the check, the backup isn't confirmed: don't go back then; ask the developer.

After the restart, by rule 2, look at Glasses runtime:

| Glasses runtime shows | What it means |
|---|---|
| "Not known", and "No answer. That is expected with RayNeo's original firmware." | Stock runs. The Cuckoo OS tiles after RayNeo's in the menu are gone too |
| Cuckoo OS 1.0.7.22.2, code `5cf84cd6…` | Stock failed its first start and 1.0.7.22.2 came back ("Update Failed" on the glasses), or nothing was installed. Ask the developer |

Flashing stock doesn't refresh the backup: it stays 1.0.7.22.2.

## Known limits

- C44 can't tell 1.0.7.22.2, 1.0.7.22.1 and stock 1.0.7.22 apart when it offers a package. It only shows the name of the firmware that runs. Pick by the name, and never the same package again onto the same firmware.
- RayNeo's update page shows only the description of an offer, and it is the same for 1.0.7.22.2 and 1.0.7.22.1.

All other known limits are in the [release record](RELEASE.md#known-limits).
