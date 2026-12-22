# Cuckoo OS releases

These are unofficial, high-risk builds. Flash only if you are a developer and accept that recovery is not guaranteed. No merged or personally signed IPA is published.

This file is the single release record. The full hashes of the released firmware ZIPs and phone IPAs are kept here. The other READMEs and the flash guide name the pair, give at most the firmware ZIP's SHA-256 and link here.

## C41 + TMG27: Cuckoo OS on Strix OS 1.0.7.22

Released on 2026-12-19. The tags `app/c41` and `fw/tmg27` are on the build commit `2ef45175`.

C41 is RayNeo AI 1.0.37 (557) with the Cuckoo OS features on again, C40's recorder and flash wizard, and the wire log. TMG27 is the first Cuckoo OS firmware on stock Strix OS 1.0.7.22: the 1.0.7.22 port of TMG26 with the recovery backup refresh, the head-motion module in the Bluetooth core, the worn-lock fix and the read-only wear-chip check. C41 carries two packages: TMG27, for glasses on 1.0.7.22, selected at every launch; and RayNeo's unchanged stock 1.0.7.22, for glasses on 1.0.6.11 (the step to 1.0.7.22) or on 1.0.7.22 (the way back from TMG27). The flash guide is [OTA.md](OTA.md).

### New features (C41 + TMG27)

Being in the build doesn't mean that a feature has been seen to work on the glasses. The last column says what the owner has seen.

| Feature | What it does | Seen on the glasses |
|---|---|---|
| Tuner | A tile that listens and shows the note, too low or too high ([design](../docs/tuner-design.md)) | Works (2026-12-21) |
| Text size | Cuckoo › Glasses › "On the glasses": Small or Medium text on RayNeo's pages ([details](../firmware/README.md)) | The setting shows; its effect is not confirmed |
| Apple Reminders | Cuckoo › Glasses › Reminders: your reminders as the glasses' to-do list, off until you switch it on ([details](../docs/reminders.md)) | Works (2026-12-21) |
| Notification counts | Cuckoo › Settings › Developer › Notification counts: how many notifications the glasses passed on, without their text | The page is there |
| Map without a route | The Navigation tile shows the streets around you when no route runs | **Doesn't work:** the map does not appear |
| Fast knob turns | Cuckoo › Glasses › Menu and wheel › Fast turns, Off, Normal or Strong: a fast turn goes further in the app list, a long board selection and the schedule list | Not confirmed |
| More scripts in pixel text | Latin Extended, Greek and Cyrillic at 12 px, and in the notification card's 16 px font | Not confirmed |
| Skipped notification cards | A card that still waits its turn is skipped when its notification is already gone from the phone | Not confirmed |
| Navigation says what is wrong | "No GPS" instead of a stale turn, "Off route" when you leave the route, and a newer trip takes over the open page | Not confirmed |
| Navigation page comes back | It returns by itself after a call, an assistant answer, another app or a fold, unless you closed it | Not confirmed |

### Files (C41 + TMG27)

| | |
|---|---|
| Phone build | C41: RayNeo AI 1.0.37 (557), full host (`--host 1037-full`), with the wire log, label `c41-tmg27-wirelog`, folder `signed-20261218-2344-c41-tmg27-wirelog` |
| C41 IPA | `TurboIO-local-only.ipa`, 478,322,700 bytes, SHA-256 `6755c1090fb803ed893daad2044c69048f32b9fa7450e84a7cf5ff46acad6146` |
| Addon in the IPA | `TurboIOPrivateAddon.dylib`, SHA-256 `dee6a89f1ac6e0fb0fa620b1b20a44f8d73ddc50b881e040e80dabdecc6de63a` |
| TMG27 ZIP | `StrixOS-1.0.7.22-CuckooOS-TMG27-CANDIDATE-NOT-APPROVED.zip`, 11,104,081 bytes, SHA-256 `2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602`, MD5 `00fc37f9d510d29a8db99f3760afec57`; in the app as `TurboWeReadCandidate.zip` |
| TMG27 AP (`nuttx_ap.bin`) | 9,943,016 bytes, SHA-256 `33ab448a501561a1da68721cce5c412e727231c20f8a2d3658892acddfd51700` |
| TMG27 Bluetooth core (`nuttx_bth.bin`) | 1,279,696 bytes, SHA-256 `48760c0ade1abda162d5461622eb1f603a9f0dd8687e996eab21064ea7624df1` |
| TMG27 build identity | `d05c7eca8d0ec9ad23acfc16f96dec332f8b96fd5d9f05793ca6ccf2cd04c638` (Glasses runtime shows the code that starts with `d05c7eca`) |
| Stock package | `TurboStockFirmware.zip` = Strix OS 1.0.7.22, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| Pins | the `c41` entry of `releases.json` and `firmware-pins-c41.json` at `2ef45175`: 396 slices, 19,691,004 bytes |
| Build commit | `2ef451756d81195113b1268b95544f14d94279fc` |

### What was checked (C41 + TMG27)

- Release gate on `2ef45175`: `50-c41-package-gate`, "GATE PASS (release level) 3818.393 s", 2026-12-18, all 18 stages, no cache, nothing skipped. Package job `51-c41-package`, PASS, on the same commit.
- TMG27 built twice in two clones, byte for byte the same (`22-g6-build-3`).
- The wizard's TMG27 flow on glasses that report 1.0.7.22: group `tmg4-wizard-1037`, run `tmg4-wizard-1037-tmg27`, PASS on `ea5aee44` (a test-only commit after the build commit).
- Emulator, with the real TMG27 ZIP: install over running 1.0.7.22, a cut first start and the fallback to TMG26, a broken-off transfer, the backup refresh, the way back to stock from both installer copies, and the flash copy of TMG27 read byte for byte (`52-c41-ck8-tmg27-whole`).

### Device check (C41 + TMG27)

Times are PST, 2026-12-19.

| Step | Result |
|---|---|
| Install | C41 installed over RayNeo AI at 15:37 |
| Trial (step 8 A) | 18:52 to 18:57: the local source offered TMG27, 11,104,081 bytes, MD5 equal to the ZIP's; nothing installed |
| Flash | TMG27 flashed from C41 at about 20:00: "flash successful", "it is working" |
| Backup refresh | Glasses runtime › Refresh status: "Backup complete". TMG27's own backup refresh finished on the glasses |
| Device check D | The features work, except battery hold, which wasn't tried. The menu has 15 tiles (Muse isn't offered on a mainland account) |
| Wire log, 20:14 to 21:16 (cleaned) | C41 `01.00.37.0557`, glasses `01.00.07.0022`, connected for the whole hour; the update source offered nothing; Auto Update off. The flash transfer itself isn't in the exported log |

### Known issues (C41 + TMG27)

For TMG28:

- The menu's endless scroll doesn't work.
- The menu's app icons are stock.
- The map without a route does not appear: the Navigation tile shows "Start nav on phone", then "No position". The cause is open.
- Some texts show in the wrong language (a font sweep is needed).

### Known limits (C41 + TMG27)

- C41 can't tell TMG27 from stock 1.0.7.22: both report 1.0.7.22. Pick the package by the name, and never send the same package again onto the same firmware.
- Switching Voice Wake-up in Clench lab can end a running assistant session.
- The stock 1.0.7.22 package has no note in the wizard's picker. It is the way back from TMG27.
- RayNeo's own old downloads (`thirdapk_<md5>.zip`) in its download folder stop the install ([OTA.md](OTA.md#folder-already-in-use-文件夹已被占用)).

### Way back (C41 + TMG27)

Stock 1.0.7.22 from C41, while Glasses runtime shows "Backup complete" for TMG27 ([OTA.md](OTA.md#going-back)). The way back was run in the emulator, not on the glasses.

### Build (C41 + TMG27)

1. Set `TURBO_APP1037` in `$TURBO_INPUTS/package.env` to the pinned RayNeo AI 1.0.37.
2. Run the gate with no cache: `bash scripts/turbo-gate.sh --release`.
3. Package: `bash scripts/turbo-package.sh --host 1037-full --wire-log --release c41 <label>`. It writes `TurboIO-local-only.ipa` to a new directory and installs nothing.

### Firmware notes (C41 + TMG27)

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### Notification cards that are gone from the phone

In C41 + TMG27, not confirmed on the glasses.

`src/notif-v1/notif_gone.c`, for stock 1.0.7.22. When several notifications come in a burst, stock shows their cards one after the other. A card that still waits its turn is now skipped when you have already opened or cleared its notification on the phone, or on another device that clears it there. Stock logs it as "item skipped by current conditions" and goes to the next one. The card on the lens always finishes its seconds.

Everything else shows as in stock:
- every text while message reply is on;
- a card that came before the phone's link dropped, because the phone numbers its notifications anew on the next link. The same when stock subscribes to the phone's notifications again on a live link, as it does by itself after a failed fetch;
- every card while the glasses don't see such a change. They see it through music from any app: from about 30 s after each start (a card that came before that shows), not with the board guard off, and not for the rest of a boot in which music from any app was stopped by a failure;
- a card whose removal is older than the newest 32, after a long "Clear all";
- a notification opened before its card arrived in the queue, a matter of milliseconds.

Cards that stock drops while the glasses are folded, in Do Not Disturb, or busy with the assistant, captions or a similar page are not brought back.

**Device check.** Wait about 30 s after a start, with the board guard on. With an app other than Messages (texts are skipped only while message reply is off): send yourself two messages in quick succession and open the second on the phone while the first is on the lens. The second doesn't show. Then three in a row with nothing opened: all three show. Then switch the phone's Bluetooth off and on, and get two new messages: both show.

#### The street map without a route

In C41 + TMG27, but the map does not appear on the glasses (2026-12-21): the Navigation tile shows "Start nav on phone", then "No position". So the page and its five-second timeout work, and the phone's map does not arrive. The cause is open; it is a known issue for TMG28.

The Navigation tile opens the waiting page, which asks the phone for the map once, and again on each press. A phone that knows the question answers with a scene marked "no route" (byte 3 of the scene, `src/navigation-runtime-v1/nav_runtime.c`). The page then shows the street map at the right with a ring in place of the arrow, the next intersection with its metres and the street met, and a small sign of the ways on. It has no trip line and no arrival time. After 30 s without the phone it says the data is old, and a press on an old map asks the phone again. The page closes two minutes after it opened or was last pressed. Only the tile brings it back, never the come-back of a route's page. A route that starts takes the page over. Without the phone's map, after five seconds the waiting page says "No position" and "Open RayNeo AI on the phone". Old phones never send the mark, so they see what they always did. Old glasses refuse it with BAD_PACKET before they change anything, which tells the phone.

**Device check.** With a phone that has the map: open the Navigation tile with no route running. The street map comes with the next intersection. Leave it for two minutes: it closes and doesn't come back by itself. Open the tile again: it is back. Start a route on the phone: the route takes the page over.

#### Text size and pixel text

**24 px text uses the 12 px tables (TMG27).** The image no longer holds the doubled 24 px tables, about 260 KB. The 24 px pair has two callbacks of its own: one doubles the measures of the 12 px glyph, so LVGL makes the same draw buffer as before, and one draws each pixel of the 12 px glyph as a 2 x 2 block into that buffer. With no draw buffer it draws nothing, like the 20 px pair. `tests/font_double_test.py` compares every glyph with the tables the image held before; `tools/font_tables.py --stored24 FILE` still writes those. The 20 px text, the card's 16 px font and the board's fonts are drawn as before.

**Text size (TMG27).** In C41 + TMG27; the setting shows on the phone, its effect on the glasses is not confirmed. The phone chooses Small or Medium for RayNeo's pages; the default is Medium (`TML_TEXT_DEFAULT` in `src/menu-grid-v2/menu_config.h`, one line). The size decides which font stands at each size's node (`src/font-v1/font_test.c`):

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

**More scripts at 12 px (TMG27).** In C41 + TMG27, not confirmed on the glasses. A third 12 px table stands behind the Latin and the CJK one wherever those two are used, and is doubled at 24 px like them. It holds the 491 letters that Fusion Pixel has of Latin Extended-A and -B, Greek and Cyrillic. Polish, Czech, Turkish, Greek or Russian text then matches the text around it; it is smaller than RayNeo's smooth letters, which drew it before. Two gaps stay: Fusion Pixel has no IPA letters, and where the table above says "16 px font", turbo-px16 draws these scripts without Latin Extended-B (Romanian ș and ț are in that block).

<a id="c40-the-recorder-and-stock-flasher"></a>

## Earlier release: C40, the recorder and stock flasher

Released on the owner's instruction of 2026-12-18: "go ahead and release C40". The tag `app/c40` is on the build commit `afabdb82`.

On 2026-12-18 the owner installed C40 (`-wirelog-3`) over RayNeo AI and flashed stock Strix OS 1.0.7.22 from it. The glasses now run stock 1.0.7.22. What the logs show is under the [device check](#device-check-c40).

There is no firmware of ours with this release, so there is no new `fw/tmgN` tag. The glasses ran TMG26 before it and run stock 1.0.7.22 after it. (TMG26 was flashed by the owner on 2026-12-16 and released the same day; its tag is `fw/tmg26`.)

C40 is RayNeo AI 1.0.37 with the Cuckoo OS transfer protection, the flash wizard and the wire log. It does two things: it flashes stock Strix OS 1.0.7.22, and it records how the stock app and stock glasses talk. All other Cuckoo OS functions are off, and C40 sends nothing to the glasses by itself.

**Compared with C39:**

- RayNeo AI 1.0.37 (557) instead of 1.0.21 (1).
- One package, stock 1.0.7.22, instead of TMG26 and stock 1.0.6.11. **C40 can't flash TMG26 or any other 1.0.6.11 build.**
- Four pages: Glasses firmware, Language, Wire log, Glasses runtime (status only; it asks only on a tap). Groups `research-catalog` and `research-catalog-wire`, PASS in the release gate on the final commit.
- Voice, AI, to-do, captions, navigation, music, board, lock, charge limit and battery are off. **C40 can't unlock the glasses.**
- The wizard stops on an app version it doesn't know, on an update request it doesn't recognise, and on foreign firmware in RayNeo's folder. Groups `ios1037-host`, `ios1037-download-guard`, `ios1037-full-guard`, `ios1037-full-edge`, `ota-host-1037`, `feed`, `feed-restart`, `wizard` and `phone-ota-gate`, PASS in the release gate on the final commit; the guard groups give the same refusal in five flag sets, equal to the pin. Stops taken out: `81-c40-fix-breaks` (15 of 15 breaks of the installer check caught, commit `b7f664aa`) and `83-c40-fix-target-break` (4 of 4 breaks of the target version caught, commit `16c4007f`), both PASS on commits on the way to the final one. A removal test for each of the three named stops: none found that names them one by one.
- The wire log hides the app certificate and says only whether it was answered. Groups `wire-log`, `feed-wirelog` and `folder-note-wirelog`, PASS in the release gate on the final commit.
- Firmware pieces are logged as a checksum, not as bytes. Group `wire-log`, PASS in the release gate on the final commit.
- Each recorded call is marked "rayneo", "cuckoo" or "unknown". A call without a reply block is "unknown". The wire log page shows how many calls C40 made itself. Group `features-off-origin`, PASS in the release gate on the final commit.
- **On RayNeo AI 1.0.37, Authorize no longer starts the music player or a diagnostics file** (`c40(8a)`, commit `b5b42f8dc63f561469d5cedfaf7f9c57057f6e81`). It still refuses while a Glasses runtime read is running. Group `features-off-authorize`, PASS in the release gate on the final commit.
- **The wire log also masks names written with a space,** such as "serial number" and "API key" (`c40(8b)`, commit `263d7e92eb0d3f2d7661f133f9571b6a89d9b99e`). The limit stands under Known limits. Group `wire-log`, PASS in the release gate on the final commit.
- **The floating Cuckoo button has its own window** above RayNeo's content, never key, and hides only over a RayNeo alert, with Cuckoo open or without a host window (`c40(9)`, commit `083d9999284e2d582d8b139adef11e13a49bc766`, and `c40(10)`, commit `afabdb8240cffaaff2375229420fa1088ab60e07`). With the earlier build the button was missing on the owner's phone (2026-12-18 09:06). Groups `hometab` and `features-off-origin`, PASS in the release gate on the final commit.

### Files (C40)

| | |
|---|---|
| Phone build | C40: RayNeo AI 1.0.37 (557), full host (`--host 1037-full`), profile `ios1037`, `com.rayneo.venus.pub` |
| Source IPA | SHA-256 `20cc18914be5948bc6e617872589bcc420359fda4119b4807250c99f7486faa5` |
| Runner | image ID `539482CD-EB3C-3A17-B4F2-620F527DF8A0`, SHA-256 `c14b1c5e830009b65f8242da40b39eb99f8aaf067cd4abb1534d8dac562677b5` |
| `App`, before the two update addresses are changed | SHA-256 `cd750c209a96628bbc4cadf5cc8914dfc06c2c2568a450bb27eee68aadb2c0b7` |
| `App`, after | expected SHA-256 `ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a`; the package's `report.json` gives `routePatchedSHA256` `ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a` and `postSigningRouteVerified` true |
| Package | stock 1.0.7.22, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |
| ZIPs in the finished app | exactly one, `Payload/Runner.app/TurboStockFirmware.zip`, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b`, no TMG. Read out of the signed IPA by `09-c40-package-3` |
| C40 IPA with wire log (`--wire-log`) | `TurboIO-local-only.ipa`, 466,915,602 bytes, SHA-256 `45de29a398760a2d10f80ed50ea14c37eb3121b9e3565fcc9e86cedad0d60a59`, label `c40-stock10722-wirelog-3`, folder `signed-20261218-1019-c40-stock10722-wirelog-3`. Package status `SIGNED_NOT_DEVICE_ACCEPTED`, signature verified, private bootstrap not included |
| Addon in the IPA | `TurboIOPrivateAddon.dylib`, SHA-256 `c2d6bfe7dc27f4eee42b5a903f8145a8abb6aaff0e0e688c23a0bcbaadbf4c7f`, read back out of the IPA by `09-c40-package-3`. It carries the commit `afabdb8240cf`, the line "ota release=c40; firmware=STOCK-1.0.7.22", and the wire log symbols (`TIOWireLogStart`, `TIOWireLogMaybeAutoStart`, `TIOWireLogUIInstall`, `TIOInstallWireLogHook`) |
| Flash build, switches | `TIO_MAPKIT_ENABLED=1`, `TIO_IMAGE_RX_LAB=1`, `TIO_IMAGE_RX_WIDE=1`, `TIO_DISPLAY_PHONE=1`, `TIO_DISPLAY_FLASH=1`, `TIO_OTA_FLASH_ENABLED=1`, `TIO_CLASSIC_BINDINGS=1`, `TIO_WIRE_LOG=1`, `TIO_RELEASE=c40`, from this package's own `addon-flags.txt` (`package-logs/20261218-1018-c40-stock10722-wirelog-3.kRM7OR/`, SHA-256 `2825be8e4a3c3177eb321e4a80933d44a707ac7a7db83211ae7b770303590be9`). Addon check (`addon-check.log` there, SHA-256 `07efbf48fb1491a58485e4434c5d0cff7ec6a37e8e34c5d47bf29c071de8c56d`): release c40, firmware STOCK-1.0.7.22 `2f040d67…`, accepts Strix OS 1.0.6.11, target Strix OS 1.0.7.22. Toolchain (`toolchain.txt`, SHA-256 `b095cb279274508cc906e2a919a2c2445cc8da35e80a0c6b84cddb549acc06ac`): Xcode 27.2, build 27B52, iphoneos SDK 24B8118. The gate's firmware toolchain image: `turboio-firmware-toolchain:llvm-23.1.6-aa5db5858bf7` |
| Build commit | `afabdb8240cffaaff2375229420fa1088ab60e07`, tree `1f411d6e043e05af5a082d0bb6f2a13e4640d45a`, the tag `app/c40` is on it. Packaging job `09-c40-package-3` (PASS, 2026-12-18 10:19:55) on this commit; release gate `09-c40-release-gate-3` (PASS, 10:18:02) on this commit and tree |
| Glasses it accepts | **1.0.6.11 only.** Glasses on 1.0.7.22 are refused (`c40` entry of `releases.json` at commit `afabdb8240cffaaff2375229420fa1088ab60e07`) |

Its pins are the `c40` entry of `releases.json` and `firmware-pins-c40.json`, both at commit `afabdb8240cffaaff2375229420fa1088ab60e07` (unchanged since `263d7e92`). The release rule allows one new shape, "stock 1.0.7.22 alone, on app 1.0.37". Groups `release-host` (every pairing of host and release, and a release with no list or a wrong one) and `pins`, PASS in the release gate on the final commit. The places agree (releases.json, FirmwarePins.h, firmware-pins-c40.json, ReleasePolicy.h, the stock-only tests, stock1722_pins.py, phone_pins): independent review, `c40-work/features-gate-review/REPORT-2.md`, question 1, read at `5e4ebb1d`. The before-and-after table: not found among the finished jobs.

**Where the stock ZIP comes from:** the owner supplied it on 2026-12-07. Its file list and all its files fit together. Whether it is identical to what RayNeo served can't be shown.

### What was checked (C40)

| Check | Result |
|---|---|
| Release gate: date, commit, stages, anything skipped | On `afabdb8240cffaaff2375229420fa1088ab60e07`, tree `1f411d6e043e05af5a082d0bb6f2a13e4640d45a`: `09-c40-release-gate-3`, PASS, 2026-12-18 10:18:02, 3,240 s. All 18 stages passed: private, build, symbols, pins, toolchain, cache, fw-rebase, source-audit, package-test, host1021, fw-reproduce, host1037, fw-layout, fw-build, fw-tree-pin, fw-audit, test, preview. None skipped, no cache. Run with `TURBO_APP1037` set to the pinned 1.0.37. host1037 built C40's addon with the wire log and stopped before signing. The gate notes 10 open marks in the texts, not a reason to stop |
| Transfer protection on both apps, 1.0.21 and 1.0.37; the fixed 1.0.21 results unchanged | Groups `ios1021-host`, `ios1021-full-guard`, `ios1021-full-edge`, `ios1021-download-guard` and the same four for 1.0.37: PASS in the release gate on the final commit. Each gives the same refusal in five flag sets, equal to the pin |
| Recorded flash sequence replayed with the 1.0.7.22 files, and with one wrong byte, version, list, device, mode, and no authorization | `flash-sequence-1037`: PASS in the release gate on the final commit (the group covers "replay, 11 mutations, and the hook protection in a flash and a non-flash build"); the same for `flash` and `archive`. A wrong target version: `83-c40-fix-target-break`, 4 of 4 caught, on `16c4007f`. Whether the 11 mutations are exactly the six cases named here was not checked |
| Local server: 1.0.37 requests inside and outside the window, and malformed ones | `ota-host-1037`, `feed`, `feed-wirelog` and `feed-restart`: PASS in the release gate on the final commit |
| RayNeo's folder: a 1.0.8 folder, a 1.0.8 ZIP under our name, a link, an extra file, a changed byte | `archive` and `wizard` (with C40's release, the archive group checks the folder too), `folder-note-wirelog`, `download-only-safety`: PASS in the release gate on the final commit. Which case each group covers was not checked one by one |
| No call of our own: without starters, with TMG26's music messages, and the list of all senders | `features-off-senders`, `features-off-reactions`, `features-off-hook`, `features-off-runtime`, `features-off-installer`, `features-off-origin`, `features-off-authorize`, `media-feed-log`: PASS in the release gate on the final commit |
| Marked, unmarked and unknown 1.0.37 builds: only the marked one can flash | `ios1037-host`, `ios1037-full-guard`, `release-host`: PASS in the release gate on the final commit |
| Package built twice, with the same contents | No second build of C40's final package was made. The firmware side: gate stage fw-reproduce passed (TMG25 from its tag, `aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7`); and `78-c40-final-rebuild` built TMG26 `ba125d71…` byte for byte from C40's tree at `9a036bb8` |
| Emulator: stock 1.0.7.22 connects to an emulated phone without a certificate | `12-step8-link` (in `failed/` with FAIL for one fault line; re-judged PASS in its `result-rejudged.txt`: login, questions, time, setting and notification) and `12-step8-t2a` (PASS, one whole update, with a test image in place of TMG27). The manager closed this check (plan check 16) on 2026-12-15. Not shown: the real app and radio link |
| Emulator: whole update, fallback, broken-off transfer and second try, with **TMG26** as the old firmware | With TMG26 `ba125d71…` and stock `2f040d67…`, all PASS: `12-step8-r1x2` (whole update, 80 %, not charging, 2026-12-16 02:24), `12-step8-f1` (fallback after a cut first start, 03:00), `12-step8-f1a` (the same update again after the fallback, 04:07), `12-step8-t3bb` (the way on from installer copy B, 04:39), `12-step8-f3r5` (with user files and a right list of recordings, 04:52; its first try `12-step8-f3r4` FAILED on our made-up list), `12-step8-f5` (the lost resource word: 28 starts in 177 s, the expected result). A broken-off transfer with TMG26 as the old firmware, then a second whole one, both at 80 % and not charging: `12-step8-f6a` (PASS, 2026-12-16 18:18; the link was lost after 6,683,916 of 18,598,632 bytes, nothing was installed, TMG26 kept running and started with Bluetooth after a restart) and `12-step8-f6b` (PASS, 18:47; from there all of stock 1.0.7.22 was sent again, installed and confirmed; the backup still holds TMG26, 7 of 7 files). The earlier broken-off runs `12-step8-t4a2`, `t4b`, `t4c` went to running 1.0.7.22 with a test image. Step 6 from resource area B (run 2) isn't needed: the owner's area tool found area A in use, NOR word at `0x188044` `0xffffffff`, RESULT: RIGHT, both areas holding TMG26's `bt_controller.bin` `dd935af2…` (`flash-copies/20261216-check_resource.txt`, SHA-256 `7e99a49749256ed5696b694b2edcf3fb89901e2621e5ae4ca96d1ceb5057b8fa`) |
| Emulator: how stock 1.0.7.22 takes the status question's file (before step 7) | Plan check 14, done: `31-lane-g-c41-e1` (re-judged) and `32-lane-g-c41-e1b` (LOOK). Stock took the file and ended it within 0.1 s, three times out of three, without an answer, and kept working |
| Independent review of the flash gate | c40-gate-reader: `REPORT.md` on c40(4f), commit `16c9e0f7` (four conditions, below); `REPORT-2.md` on `5e09cdce`/`cf820dc0`, then `5e4ebb1d`, then `9a036bb8` (no blocking finding). Open: N1, N2, N3 (low, under Known limits). The reviewer compiled and ran nothing. **The commits after it:** `c40-review-9a036bb8-6dc401c2/REVIEW.md` covers `9a036bb8..6dc401c2` and what runs on 1.0.37 with our features off: nothing blocking, 2 findings to fix, 8 notes. The two were fixed by `c40(8a)` and `c40(8b)`; `FIXCHECK-8a8b.md` there covers `6dc401c2..263d7e92eb0d3f2d7661f133f9571b6a89d9b99e`: PASS on all six questions. Both by reading, with a small probe of the wire log's patterns; neither ran a project test. **The floating button's window** (`c40(9)` + `c40(10)`, `263d7e92..afabdb82`): an independent review by reading found nothing blocking for C40 on 1.0.37; one should-fix for 1.0.21 and the nits go to C41 (`c40-fix-entry-20261218/C41-CARRYOVER.md`) |
| Preview pictures of the changed pages | Job `92-c40-previews` on commit `6dc401c2`: 96 pictures, and 16 made by hand with the wire log built in. c40-features looked at all 96 and at 11 of the 16. The red REC mark is in none of them. The commits after `6dc401c2` change no page text; the gate's own preview stage passed on the final commit. The floating button can't be shown in the preview: the addon starts only inside RayNeo's app |

Everything in this table ran on a computer. What the phone and the glasses showed is under the [device check](#device-check-c40).

### Known limits (C40)

- **RayNeo's app certificate.** On each C40 start in the cleaned logs (2026-12-18 at 09:07, 10:11, 18:25 and 18:42 PST), RayNeo AI handed its certificate to its connection library and got an answer within 10 ms. The cleaned logs don't keep the one-word answer, and what RayNeo's servers made of the certificate is not shown. With the re-signed app the glasses connected without a new pairing. RayNeo AI's update checks were answered by C40's local source, on 1.0.6.11 and on 1.0.7.22, with an offer only inside the download window.
- **The flash to 1.0.7.22 is one-way.** A way back to 1.0.6.11 has never been tried. The owner's glasses run 1.0.7.22 since 2026-12-18.
- **Step 6 is done:** the owner flashed stock 1.0.7.22 from C40 on 2026-12-18. The new firmware can't start if its list of recordings is damaged, so the rule stays: from step 6 until TMG27 runs with its guard, no recording of any kind on the glasses and no transfer or delete of recordings.
- Nothing of ours can stop RayNeo's App Store app from updating the glasses to 1.0.8.
- The wire log keeps the content of messages, notifications, captions and questions. Share it only after cleaning.
- **The wire log doesn't mask every name.** A name with three or more words after a dot, such as `token.a.b.c=`, isn't masked. Logs are read only after cleaning.
- If the app is stopped, about the last 2 seconds of the log are lost. (Read from code.)
- Glasses runtime sends a small file to ask the glasses. Stock glasses aren't expected to answer. In the emulator stock 1.0.7.22 took the file and ended it within 0.1 s, three times out of three, without an answer, and kept working (`31-lane-g-c41-e1`, `32-lane-g-c41-e1b`). Step 7 keeps Glasses runtime closed all the same.
- Push messages, Sign in with Apple and Health don't work in our build. Not checked on the device: step 5 wasn't run as written.
- **A false stop on RayNeo's own old downloads.** RayNeo keeps firmware it downloaded itself in its download folder as `thirdapk_<md5>.zip`. C40 knows older versions only by their `Strix_OS_<version>` names, so on 2026-12-18 it stopped on two such files, stock 1.0.6.11 (9,472,935 bytes) and stock 1.0.5.12 (8,769,953 bytes), as files that don't belong to the release. Nothing was flashed. The owner backed both up and removed them; after that the folder had 0 unexpected files. C41 is to recognise these files by their hash.
- **Glasses that already run 1.0.7.22:** the page says "There is nothing to install.", but the card still shows "Ready to continue" and **Continue** stays active. It only opens the download step. **Authorize install** stays off, so nothing can be installed. Planned for C41.
- **In Chinese,** the rows "Glasses version read" and "Downloaded package" on the Install step end in "…", because the name of the package is long. The check marks are right. Planned for C41.
- **On a screen 320 points wide (Display Zoom) with the largest text size,** the top of the row "Read installer mark" and the end of its text can be cut. Choose a smaller text size before the flash if you use both settings. Planned for C41.
- **The update messages are recorded from 1.0.21 only** (review, finding 2). After the start, a message from 1.0.37 in a form we don't expect ends the transfer, and it can't be undone in that session. No sign that 1.0.37 does this.
- **Health values can reach the log** inside RayNeo's `health_update` message to the glasses (review, N1). The guide asks for RayNeo's Health widgets off while the log records.
- **A start can slip in just after the connection changed** (review, N2, low): the link counter is compared after stage 1 is set. Fix planned for C41.
- `docs/flash-dump-design.md:94` still says that glasses on 1.0.7.22 "are not asked" (review, N3). That rule is gone.
- **The REC mark has no test.** It was seen only in 8 simulator pictures made by hand. The recorder can report success when only one of its two hooks connects, so REC, and even a rising count, could hide a missing part. The owner's count check before the flash stays.

### Device check (C40)

The owner went on to step 6 before we had read the step-5 log, so step 5 wasn't run as written. The rows below come from the cleaned wire logs, from C40's gate file read from the phone (written 2026-12-18 18:54:19) and from the floating button's diagnostics file. Times are PST.

| Step | Result |
|---|---|
| Install | C40 `-wirelog-3` (IPA `45de29a3…`) installed by the owner over RayNeo AI on 2026-12-18 at 18:18. `-wirelog-2` had been on the phone since 09:06; its floating button was missing |
| The floating button | Shown: its diagnostics file (2026-12-18 18:35) says host found, `state=shown` |
| 5: login, connection without pairing | Not done as a step. Login: not shown. On every C40 start in the logs the glasses connected as bonded glasses, without a new pairing |
| 5: no offer with the window closed; "Stock 1.0.7.22" inside it | With the window closed, every update check had no offer (`-wirelog-2` at 09:07, `-wirelog-3` at 18:25, and the flash launch until 18:43:10). Inside the window, at 18:43:13, the local source offered "Stock 1.0.7.22" (MD5 `2669f939…`, 10,720,077 bytes) and served it at 18:43:21 |
| 5: the downloaded files match | Not done in step 5. In step 6 RayNeo's folder had 0 unexpected files before the download (18:43:06) and after it (18:43:25), and the gate validated all 372 of RayNeo's transfer frames (18,598,632 bytes) and refused none |
| 5: the app's certificate | Not done as a step. What the logs show is under [Known limits](#known-limits-c40) |
| 5: log 1 has 0 "cuckoo" records, and every "unknown" one is explained | Not done as written. The logs of `-wirelog-2` (09:07 and 10:11) and of `-wirelog-3` before the flash (18:25) have 0 "cuckoo" and 0 "unknown" calls. The flash log has 14 "cuckoo" calls, one file (the status question it starts with) and 13 messages, all from 18:43:26 to 18:43:31: the installer-mark read. Every other call is "rayneo" |
| 5: the counter reads 0, then 1 after one status question | Not done: the owner went on to step 6 |
| 5: RayNeo's download folder | At 18:26 C40 stopped on two of RayNeo's own old downloads (see [Known limits](#known-limits-c40)). The owner removed them at 18:42:48; after that, 0 unexpected files |
| 6: the flash; time from restart to reconnect | Flashed by the owner, from a launch at 18:42:58. The gate read the glasses' version and installer mark (`versionMatched`, `installerCheck`), was authorized, and refused nothing: no stops, no failure, Auto Update off. RayNeo's transfer frames ran from 18:43:37 to 18:47:58. The link was lost at about 18:48:19 and was back at about 18:49:11, about 52 s later. From 18:49:52 RayNeo reports the glasses' version as `01.00.07.0022` and offers no update |
| 6: the installer's signs in the log (changed file list, resource note) | Not read: the cleaned flash log was read for the times, the versions, the folder and the calls of our own |
| 7: the recording is complete | Not run |

### Way back (C40)

None of these has been tried on a device.

- **Before the flash, C40 misbehaves:** a corrected C40 over it. Only if we say so: C39 over it, never C38. Whether that needs a new login and pairing was not decided; after the flash it no longer applies.
- **The flash fails at its first start:** the glasses should return to TMG26. Don't flash again until we have read the log. (On 2026-12-18 the first start worked.)
- **After the flash:** no way back to 1.0.6.11, and none to C39. A corrected C40 is the way out.
- **C41 + TMG27** is the next release, not a way back.


### Build (C40)

1. Set `TURBO_APP1037` in `$TURBO_INPUTS/package.env` to the pinned RayNeo AI 1.0.37.
2. Run the gate with no cache: `bash scripts/turbo-gate.sh --release`.
3. Package: `bash scripts/turbo-package.sh --host 1037-full --wire-log --release c40 <label>`. It writes `TurboIO-local-only.ipa` to a new directory and installs nothing.

This tree builds C40 with `--release c40` (and C39 + TMG26 with `--release c39`).

### Flash (C40)

Follow [OTA.md](OTA.md): "Flash", then "After the flash". If the phone refuses, read "If the gate refuses, or the transfer stops".

### Conditions before packaging and release (C40)

From the independent review of c40(4f) (c40-work/features-gate-review/REPORT.md), all four accepted by the manager on 2026-12-15. All four are closed.

| # | Condition | Who checks it | State |
|---|---|---|---|
| 1 | The release with stock 1.0.7.22 alone, the packager row for 1.0.37 and the pins are in place and reviewed before any package is built | the second reader, orchestrator-2 | Done. `REPORT-2.md` (c40-gate-reader, 2026-12-15, up to `9a036bb8`) finds that the places agree and that no check got weaker; the commits from there to the final one change neither the pins nor the release list (`git diff --stat`). `release-host` and `pins` in the PASS in the release gate on the final commit |
| 2 | The finished addon and IPA hold exactly one package, STOCK-1.0.7.22, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b`, read out of the finished IPA | the packaging job, orchestrator-2 | Done: `09-c40-package-2`, PASS 2026-12-16 21:07:44, read one ZIP, `TurboStockFirmware.zip`, 10,720,077 bytes, SHA-256 `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b`, out of the signed IPA; again by `09-c40-package-3` (PASS 2026-12-18 10:19:55) for the released package |
| 3 | The release gate ran with `TURBO_APP1037` set, so against the real 1.0.37 app; for a release with host 1037-full the gate fails without it (c40(4j)) | the gate, orchestrator-2 | Done: `09-c40-release-gate-2`, "TURBO_APP1037 is the pinned 1.0.37 with its frameworks"; again in `09-c40-release-gate-3` on the build commit |
| 4 | Step 5 showed the 1.0.37 messages that can be seen without flashing: an ordinary version read with its outer form, device ID and reply | the owner's step 5, read by the manager | Closed by the step-6 evidence, not by step 5 (the owner went to step 6 before our step-5 read): the gate read the glasses' version and installer mark through 1.0.37's own update messages (versionMatched, installerCheck), validated all 372 of RayNeo's transfer frames and refused none (C40's preparation-status.json from the phone, 2026-12-18 18:54:19). |

## Earlier release: C39 + TMG26

Released on the owner's instruction of 2026-12-16: "release". The tags `app/c39` and `fw/tmg26` are on the build commit `e0c47460`.

On 2026-12-16 the owner reported: TMG26 flashed from C39, with installer copy A in use; the status read from the glasses shows TMG26, build identity `c6f61124…`, and no Bluetooth line; the next song by the knob works, and the Lyrics lead works. The owner's first full flash copy was checked on the computer: COMPLETE (`check_backup.py`) and RIGHT (`check_resource.py`, area A in use). The owner skipped the wire-log check.

**This is a preparation build.** Apart from the lyrics setting and the next-song fix, it adds nothing you use every day. It prepares the glasses for a later move to a newer Strix OS version: they carry a spare Bluetooth file for the case that such an update fails, and you can check their recovery backup before you start one.

**Install C39 first, then flash TMG26.** TMG26 reports new status bits. C38 and older do not know them and refuse its whole status.

C39 carries two packages, TMG26 and stock 1.0.6.11. **C39 cannot flash TMG25:** going back to TMG25 means installing C38 first, then flashing TMG25 from it. C38 + TMG25 is the way back.

TMG26 is TMG25 with:
- **A spare Bluetooth file.** Strix OS starts Bluetooth only with its own version's `bt_controller.bin`. If a failed update leaves another version's file behind, the older firmware cannot start Bluetooth and restarts over and over. TMG26 carries the stock 1.0.6.11 file inside its main firmware and uses it only when the normal one is missing or refused. The spare has to pass the same checks. Nothing is written to storage. While the glasses run on it, they say so in their status (bit 18).
- **Flash copy.** After a tap on the phone the glasses send a copy of their own flash memory: the 128 MiB NAND and the 16 MiB main NOR. They only read, and only from a fixed list of regions (bit 16). It is not a backup you can restore: there is no way to write it back. Coverage and guard rails are in [docs/flash-dump-design.md](../docs/flash-dump-design.md).
- **Recovery backup status.** When the phone asks for the status, the glasses check the names, sizes and first bytes of the files in their recovery backup, as the update installer does (bit 17). They do not compare the contents.
- **Next song by scrolling.** A forward turn of the knob on the glasses' Music page now plays the next song. Until now the page reacted, but the song stayed. With the Music page open and the display dark, a turn may change the song without showing anything; this has not been tried on glasses.

C39 is C38 with:
- **Flash copy** (Cuckoo › Settings › Developer › Flash copy). The order is fixed: list of files, recovery backup, block map, fonts, the two resource areas. After the first 2 MB the copy stops by itself and shows how long the rest takes. Personal data (settings, notes, recordings, logs, the glasses' identity, pairing keys and PIN record) is copied only if you add it, after two questions. An unfinished copy goes on only while the firmware and the backup on the glasses are the same as when it began; otherwise the page says "Out of date" and offers "Delete copy and start again".
- **Installer in use.** The Flash copy page reads which of the two installer copies the glasses use, A or B. Install a newer Strix OS version only when it says A; otherwise don't install it and ask. It reads only after a tap on **Read installer mark**; before that it says "Not read".
- **Recovery backup** on Developer › Glasses runtime: "Backup looks complete", "Backup looks incomplete", "Backup missing", "Cannot tell" or "Not checked", with the reason. **This is a first look, not the check. Only COMPLETE from the computer tool, [tools/flash-dump](../tools/flash-dump/README.md), opens a flash step.**
- **A Bluetooth line** on the same page, only while the glasses run on the spare file.
- **A wire log that masks more.** It also hides values under a bare `id`, under `identifier` and after `device-id=`. It hides the PIN that you set for the glasses lock, and it keeps nothing of a flash copy's file events.
- **Lyrics lead.** Synced lyrics can appear on the glasses up to 3 s earlier, in steps of a quarter second. The default is 0.5 s; Off gives the old timing. The setting is on the phone, at Cuckoo › Music, below Synced lyrics. It works with TMG25 on the glasses too (read in the code).
- **Display fixes.** States are named in words in both languages, a control that is off looks off, a song's position and length stay on one line, and several pages are no longer cut at the largest text size.

**Known limits (C39 + TMG26).** Seen in the emulator, in host tests or in the code. TMG25's known limits, in [the C38 section](#earlier-release-c38--tmg25), still apply, except the forward turn of the knob, which TMG26 fixes.
- **Not yet tried on glasses:** a start on the spare Bluetooth file. What the owner saw of the rest is under the device check.
- **The main firmware is 646,912 bytes larger than TMG25's.** It started on the owner's glasses (2026-12-16).
- **Make no voice recording while a copy runs,** and no Lifelog recording or call either. Nobody has tried it, and neither the phone nor the glasses check for it.
- **The copy does not run while the wire log records,** and it stops when recording starts. So no wire log shows a copy. If a copy stops, take a screenshot of the Flash copy page. It shows the reason only until the app closes or a new copy starts. The copied files keep the reason too, in `manifest.json`, until the next run starts, and the computer tool prints it as "last stop".
- **The copy needs the app in front and the glasses connected.** If either goes, it stops and waits for your tap. After two disconnects in a row it stays off until you switch it on again.
- **The glasses refuse a copy** in the first 5 minutes after a start, while they are locked, not paired or updating, below 20 % without a charger, above 40 °C, and when a battery temperature cannot be read.
- **With two pairs of glasses on one phone,** don't switch pairs while a flash copy or an installer reading runs.
- **How long a copy takes on glasses is not known.** Two short log transfers suggest 9 to 10 minutes without personal data and 23 to 26 minutes with it, plus the time for reading and pauses. On a slow link it can take hours.
- **Two parts of a copy can come from different moments,** because the glasses go on writing their own files. A copy also makes them write their own event log some minutes earlier than without one.
- **"Cannot tell" covers several cases,** among them a storage partition that is not mounted and a check that failed. The page does not say which check it was.
- **The wire log can still hold device IDs.** It recognises an ID by its name. One that stands alone in a text or inside a glasses frame stays in the file. Remove such IDs by hand before you share a capture.

| | |
|---|---|
| Phone build | C39: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`) |
| Packages | TMG26 ZIP `StrixOS-1.0.6.11-CuckooOS-TMG26-CANDIDATE-NOT-APPROVED.zip` (the pinned name keeps `CANDIDATE-NOT-APPROVED` even once the release is approved; the SHA-256 and the lines at the top of this section decide), 10,333,562 bytes, SHA-256 `ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650` (selected at every launch), and stock 1.0.6.11, the same file as in the C38 section |
| TMG26 `nuttx_ap.bin` | 9,467,464 bytes, SHA-256 `676a1eacb80c54e32bd0616c173262c56b3d09ab5f3a4299a379bc20e7b86be3`; 646,912 bytes more than TMG25's, 632,384 of them the spare Bluetooth file; 132,536 below the 9,600,000-byte limit; module 1,500,220 bytes |
| TMG26 `nuttx_bth.bin` | SHA-256 `8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd`, unchanged from TMG25 |
| TMG26 build identity (status `build`) | `c6f61124b80285e849aaeeccc5d165d9790193a4c1fdc76b036d053bef6af7bb` |
| Toolchain | LLVM/LLD 23.1.6 |
| C39 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 449,029,164 bytes, SHA-256 `3ea3a5002f09e7b1221ce96302f11a975b465269dd73d48eadbb0157e1d64d96`, label `c39-tmg26-wirelog` |
| Build commit | `e0c474603a2386ae4d44aac76a022de2dbe33a0a`, the commit of the IPA and of the release gate; the tags `app/c39` and `fw/tmg26` are on it |

Its pins are the `c39` entry of [releases.json](releases.json) and [firmware-pins-c39.json](firmware-pins-c39.json).

### What was checked (C39 + TMG26)

- **Release gate.** Passed on the build commit `e0c47460` on 2026-12-16 (3,010.7 s): all 17 stages, no cache, nothing skipped. Its own build of the firmware was the pinned ZIP.
- **The ZIP.** Two builds of the release source gave the same bytes, and the audit of the ZIP passed (2026-12-15). From the build commit `e0c47460` it was built again with the same bytes and the same build identity, and the checks on its own bytes passed: the start audit, the firmware groups and all 7 image steps (jobs `14-lane-g-t26-final-rebuild-e0c47460` and `15-lane-g-t26-final-check4-e0c47460`).
- **Spare Bluetooth file, in the emulator.** On an emulator-only image of this code, Bluetooth started from the spare file when the normal one was the wrong version, damaged or missing, and when the storage partition could not be mounted. In one run the firmware, restored after a failed update, started with the newer version's files in both places and kept running. With a damaged spare the firmware failed as stock does. On the TMG26 candidate before its last two fixes (the next song on the Music page and the flash copy's battery check), nine runs passed on 2026-12-15, with the files put in place by the test. They were not repeated: compared byte by byte, the final ZIP differs only in these two fixes, the build identity, the addresses that moved by 4 bytes and the main firmware's MD5 in the file list. With a good file the spare was not used, and the file loaded at the same moment as on TMG25. With the file missing, damaged or of another version, and with the file system of both resource partitions destroyed (they then came up empty), Bluetooth started from the spare and an emulated phone connected. With all of the newer version's resource files in both places the firmware stayed up for 600 emulated seconds. When the storage did not start at all, or the file was missing and the spare damaged, Bluetooth did not start, as on stock. The Bluetooth start task never used 2,188 of its 4,000 bytes of stack.
- **An update and its fallback, in the emulator.** These ran on the TMG26 candidate before its last two fixes (ZIP `572ed6d3…`) and were not repeated on the final ZIP. With real transfers over the emulated link: first, a running stock 1.0.7.22 took a 1.0.7.22 port test image and confirmed it (`30-lane-g-trial-transfer-on-10722`). Then the phone sent TMG26 to TMG25: it confirmed and wrote the backup itself (`12-step8-r0`). From there stock 1.0.7.22 installed and confirmed, and the backup still held TMG26 (`12-step8-r1`). With the port test image standing in for TMG27, an update confirmed (`-t2a`), and a first start that was cut off went back to TMG26, which started Bluetooth from its spare file (`-t2b`). After that fallback, stock 1.0.7.22 (`-t3`) and TMG26 again (`-t3b`) installed and confirmed. A first start that gave up by itself (`-t2c`) went back to TMG26 too, but its record says FAIL: the judge found TMG26's `nuttx_ota.bin` not restored and saw no advertising. The lane's notes say that the judge was corrected and passed it on a second reading; the record was not rewritten. With the update put in place by the test, in one emulator process: the update from 1.0.6.11 to 1.0.7.22 started and confirmed (`41-lane-g-t26-08-update`), and after a failed first start the glasses went back to TMG26, which advertised and held (`-09-recovery-a`, `-10-recovery-c`). Started again with 1.0.7.22's resource files in both places, TMG26 used its spare Bluetooth file and ran 76 s or more without a fault (`-10-recovery-c-state`). Beside a control on 1.0.6.11's files, it advertised and ran 30 s or more on 1.0.7.22's, with 12 resource error lines and 11 of 13 screen checkpoints that differ from the control; that run has no single verdict (`42-lane-g-t26-12-recovery-e`).
- **Flash copy, in the emulator.** On an earlier emulator-only image, the whole recovery backup came over the emulated link in nine parts. All 9,216 pages equalled the emulator's storage, and the computer tool said COMPLETE. It said INCOMPLETE with a file taken out and ABSENT with an empty backup. The copy made no NAND write of its own; writes to the main NOR were not counted. The phone side has been corrected since. On the TMG26 candidate before its last two fixes (ZIP `572ed6d3…`), the whole backup came over in nine parts, every page equalled the emulator's storage, and the computer tool said COMPLETE; with a file taken out it said INCOMPLETE, and with no backup ABSENT. No run changed the main NOR while a part was open, and its 16 MiB were the same before the first part and after the last. Four copies saw NAND writes to the data partition while a part was open, where stock writes its own files, and one run needs its order of events read by hand; those five runs are marked for a look, not passed. The glasses refused a copy with a battery too warm or a temperature that could not be read, and refused a part asked for while stock sent its own file (jobs `30-lane-e-dump18-tmg26-*` and `30-lane-e-dump15-tmg26-*`).
- **The final ZIP, in the emulator.** It was installed over TMG25 over the emulated link, without a charger, at 80 % battery. Still without a charger, the glasses then gave their installer mark and sent the first part of a flash copy (256 KiB). Without a charger at 15 %, they refused a copy. In a separate check of the ZIP's main firmware, outside this installation, one step of the knob forward on the Music page asked the phone for the next song. Both last fixes, the next song and the flash copy's battery check, also have host tests. The Lyrics lead has host tests only.
- **Recovery backup status, in the emulator.** On emulator-only images, the glasses reported a complete backup, one with a file missing and an empty one correctly. On the TMG26 candidate before its last two fixes (ZIP `572ed6d3…`) they did the same: complete, one file missing, and none, with bit 18 clear in every run.
- **The phone side.** In the release gate all 126 test groups of `test.py` passed. The gate's preview stage made 705 pictures (141 screens × 5) and passed. Job `45-lane-c39-phone-shots` made 115 of 115 pictures at `c1c15b59`, every screen's check passed; its record does not say who looked at them.
- **Evidence:** everything above is emulator and host evidence. The emulator had no real phone app, Bluetooth link or boot loader. What the owner saw on the glasses is under the device check.

### Device check (C39 + TMG26)

On 2026-12-16 the owner reported: TMG26 flashed from C39, with installer copy A in use; the status read from the glasses shows TMG26, build identity `c6f61124…`, and no Bluetooth line; the next song by the knob works, and the Lyrics lead works. The owner's first full flash copy was checked on the computer: COMPLETE (`check_backup.py`) and RIGHT (`check_resource.py`, area A in use). The owner skipped the wire-log check. The checklist is in [firmware/README.md](#tmg26-device-check).

**Known issues seen on the glasses:**
- Once, at the install restart (12:38:59 PST), the phone app crashed inside RayNeo's own networking code (RayneoNet, `RNTransferSender.disconnect`), with no addon frame on any thread. The flash completed and the install succeeded.
- The phone's Recovery backup line reads "Cannot tell", because the backup probe stops after 500 ms on real flash. The backup itself is complete; the fix goes into TMG27.
- "Stay unlocked while worn" still locked while the owner wore the glasses. The TMG27 worn lock (folded + head motion) replaces it.

### Way back (C39 + TMG26)

None of these steps has been tried on a device.

- **Only C39's phone side misbehaves:** leave TMG26 on the glasses, export the wire log and wait for a corrected C39. It installs over the app; no flash is needed. C38 is no stopgap: it refuses TMG26's status.
- **The board, the card, music from any app or Do Not Disturb misbehaves:** turn them off with the guard, as for TMG23 ([Way back (C36 + TMG23)](#way-back-c36--tmg23)). All of them go off together, and come back for a try later. The guard does not cover the spare Bluetooth file, the flash copy or the backup status.
- **Back to TMG25:** install the C38 wire-log IPA (C38's table, `4a7bfb15…`) over the app, then flash TMG25 from it ([OTA.md](OTA.md#going-back)). C39 cannot flash TMG25. Until the flash, C38 cannot read the glasses' status; its flash wizard does not read that status (read from the code, not tried).
- **Back to stock:** pick Stock 1.0.6.11 in C39's wizard and flash.

Each flash that confirms replaces the recovery backup with its own files. If you go back, the checked backup of TMG26 is gone.

### Build (C39 + TMG26)

1. Set `TURBO_APP1021` in `$TURBO_INPUTS/package.env`.
2. Run the gate with no cache: `bash scripts/turbo-gate.sh --release` (`--candidate` skips the previews and the release-only firmware stages).
3. Package: `bash scripts/turbo-package.sh --host 1021-full --wire-log <label>`. It writes `TurboIO-local-only.ipa` to a new directory and installs nothing. It refuses either ZIP unless its size and SHA-256 match `releases.json`.

This tree also builds C39 + TMG26; name it with `--release c39`. Build C38 + TMG25 from the tags `app/c38` and `fw/tmg25`, C37 + TMG24 from `app/c37` and `fw/tmg24`, C36 + TMG23 from `app/c36` and `fw/tmg23`, C35 + TMG22 from `app/c35` and `fw/tmg22`, C34 + TMG22 from `app/c34` and `fw/tmg22`, and C31 + TMG20 from `app/c31` and `fw/tmg20`.

### Flash (C39 + TMG26)

Follow C39's guide, in the git history of [OTA.md](OTA.md), in the commits just before C40's guide: "Flash", then "After the flash". If the phone refuses, read "If the gate refuses".

### Firmware notes (C39 + TMG26)

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### TMG26

TMG26 was released with C39 on 2026-12-16 (tags `fw/tmg26` and `app/c39`). The owner flashed TMG26 from C39 on 2026-12-16.

TMG26 is TMG25 plus a spare Bluetooth file, a read-only copy of the glasses' flash for the phone, the status of the recovery backup, and the next song by a forward turn of the knob. It is a preparation build for a newer Strix OS version. The release record, with every hash, the known limits and what was checked, is in [RELEASE.md](#earlier-release-c39--tmg26), and the checklist is the [TMG26 device check](#tmg26-device-check). **C39 goes on the phone first:** C38 and older refuse TMG26's status. C38 + TMG25 is the way back. C39 cannot flash TMG25, so going back starts with installing C38.

| | |
| --- | --- |
| Phone build | C39 (release `c39` in `ios-addon/releases.json`) |
| ZIP SHA-256 | `ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650` (10,333,562 bytes) |
| `nuttx_ap.bin` | 9,467,464 bytes, 646,912 more than TMG25; 132,536 below the 9,600,000-byte limit; module 1,500,220 bytes |
| Pinned copy | `$TURBO_INPUTS/tmg26/` |

The ZIP keeps its pinned file name, `StrixOS-1.0.6.11-CuckooOS-TMG26-CANDIDATE-NOT-APPROVED.zip`. `nuttx_bth.bin` is TMG25's. The status adds bit 16 (flash copy), bit 17 (recovery backup) and, only while the spare Bluetooth file is in use, bit 18; all are listed in [status-bits.json](../firmware/status-bits.json).

#### What TMG26 adds

**The next song by the knob** (`src/music-runtime-v1`). A forward turn on the Music page now asks the phone for the next song. On TMG25 it sent "resume" instead: the glasses showed Next, and the song stayed. A press and a backward turn were right.

**The recovery backup status** (`src/diagnostics-v1`). On a status query the glasses read the file list in the recovery backup and check each file's name, size and first bytes, as the update installer does, and send the result with the status. They only read. The check compares no contents, so only COMPLETE from [tools/flash-dump](../tools/flash-dump/README.md) opens a flash step. A query stops at 500 ms, but it always finishes at least one more file; the next query goes on from there. A finished result is kept until the files may have changed.

**The backup refresh** (`src/recovery-v1`). After a confirmed update the glasses renew the recovery backup from that update's own files, in a background task. New updates are refused while it runs.

- **What "verified" means.** The files were checked by hash when they were written, and they are still there with the right sizes. It is not a fresh check of their contents. After a user-data reset, an earlier failed check is forgotten. Only COMPLETE from tools/flash-dump opens a flash step.
- **When it runs.** After a confirmed update, and at an ordinary start if the last attempt did not finish. After three failed attempts it stops until the next confirmed update.
- **When it gives up.** Before the old backup is touched, the run stops if the new files would not fit or if it would probably take longer than 180 s; the old backup then stays whole. Once the old file list is removed, the limit is 360 s.
- **Known limit: restarts.** Three restarts inside that last part leave no recovery backup until the next confirmed update.
- **Known limit: one attempt left.** If three attempts have already failed when an update is confirmed, that update gets one more attempt. Then a single restart inside that last part leaves no recovery backup until the next confirmed update.
- **Known limit: very slow writing.** The time check before the old backup is touched sees only how fast files are read. If the glasses write slower than about 50 KB/s, even the first attempt can lose the backup in that last part.
- **After three failed attempts**, at the next start the glasses delete the copies they kept of that update's files, to free the space. No repair sent from the phone is wired in this build. If one is added, after that point it can't take files from those copies, and must send every file the backup doesn't already hold right.
- **Known limit: a wrong file size.** If a backup file has the wrong size after a good refresh, the status says "not complete" and stays so until the next confirmed update. Neither an ordinary start nor a restart repairs it. The phone can't tell this from a failed refresh.

#### Flash copy (TMG26)

`src/dump-v1` lets the phone read the glasses' NAND and main NOR, region by region and read-only. It adds caps bit 16 (`TD_CAP_FLASH_DUMP`), one call-site edit (the file sender's entry) and bound stock routines that only read. C39, the first phone build that knows bit 16, must be installed first. Nothing of it runs before the first command from the phone's Flash copy page. Design, coverage and guard rails: [docs/flash-dump-design.md](../docs/flash-dump-design.md).

#### The spare Bluetooth file (TMG26)

**Not in this tree's 1.0.7.22 build.** `src/btc-fallback-v1` belongs to stock 1.0.6.11. On stock 1.0.7.22 `build-inputs.json` does not list it, so nothing is embedded and no site is hooked: the file does not fit beside that AP, and a 1.0.7.22 image that fails its first start goes back to 1.0.6.11 glasses firmware, which is where the file is needed. Bit 18 stays in `status-bits.json`: 1.0.6.11 glasses send it, and the number is never used again.

Stock's AP starts Bluetooth only with its own version's `bt_controller.bin`. After a failed update the glasses can run 1.0.6.11 again with another version's file in the resource partition; stock then restarts for ever, without Bluetooth. `src/btc-fallback-v1` is meant to end that loop. It has run in the emulator, in EMU-ONLY images and in the TMG26 candidate before its last two fixes, which do not touch this code (nine runs, all passed on 2026-12-15; what they showed is in [RELEASE.md](#what-was-checked-c39--tmg26)), never on glasses. C39 is the first phone build that reads its status bit; it shows "Running on the spare Bluetooth file" on Developer › Glasses runtime.

- `build.py` takes the file (632,384 bytes) from the pinned stock ZIP and links it at the end of the module's `.rodata`. It stops on any other size or SHA-256. The file is never in the tree. The audit checks that the AP holds it exactly once. Both happen only when the sources list in `build-inputs.json` names `btc-fallback-v1/btc_fallback.c`.
- The one edit (`Call site btc_load_failed`) replaces the failure log call in stock's loader. Stock's own checks run first, unchanged. A start with a good file runs none of our code (`tests/btc_image_test.py`).
- When the NAND itself did not start, stock's error goes back unchanged, and stock asserts and restarts as before.
- After any other failure the module logs stock's line, copies the embedded file to stock's buffer and runs the same checks on it. If they fail too, stock fails as before. Nothing is written to storage.
- While a start runs on the embedded file, the status carries bit 18 (`TD_STATE_OWN_BTC`). A phone that does not know the bit refuses the whole status during such a start, so the phone build that knows it goes on first. Every status bit is listed once in `status-bits.json`; take the next free bit there.

#### TMG26 device check

On 2026-12-16 the owner reported: TMG26 flashed from C39, with installer copy A in use; the status read from the glasses shows TMG26, build identity `c6f61124…`, and no Bluetooth line; the next song by the knob works, and the Lyrics lead works. The owner's first full flash copy was checked on the computer: COMPLETE (`check_backup.py`) and RIGHT (`check_resource.py`, area A in use). The owner skipped the wire-log check.

**Known issues seen on the glasses:**
- Once, at the install restart (12:38:59 PST), the phone app crashed inside RayNeo's own networking code (RayneoNet, `RNTransferSender.disconnect`), with no addon frame on any thread. The flash completed and the install succeeded.
- The phone's Recovery backup line reads "Cannot tell", because the backup probe stops after 500 ms on real flash. The backup itself is complete; the fix goes into TMG27.
- "Stay unlocked while worn" still locked while the owner wore the glasses. The TMG27 worn lock (folded + head motion) replaces it.

For the owner, with C39. Items 1 to 6 with the C39 wire log recording (Cuckoo › Settings › Developer › Wire log), item 7 with it off. If a step restarts or freezes the glasses, stop and see [Going back](OTA.md#going-back).

1. **C39 first, with TMG25 still on the glasses.** With the glasses unfolded and unlocked, Glasses runtime and Flash copy open without an error, and Music works. Flash copy says "Needs newer firmware" and, after **Refresh status** on Glasses runtime, Recovery backup says "Cannot tell". With TMG25 a forward turn of the knob shows Next but the song stays: that is known, and TMG26 fixes it. Close the Music page on the glasses before you authorize the flash.
2. **Flash TMG26 from C39.** After the flash, follow [rule 2](OTA.md#rule-2-after-every-flash) of the flash guide. To restart the glasses, only [rule 1](OTA.md#rule-1-restarting-the-glasses-with-the-knob).
3. **The right build.** Unfold and unlock the glasses first: locked or folded ones do not answer. Tap **Refresh status**; it must say "Status received". Glasses runtime then shows "TMG6 or newer", the build identity that starts with `c6f61124`, and no Bluetooth line. If it says "Running on the spare Bluetooth file", stop and tell the developer. A code that starts with `137840ef` is TMG25: stop, do not flash again, and tell the developer.
4. **The backup, first look.** Leave the glasses connected for more than 5 minutes, unlock them again if they have locked, then refresh. Recovery backup says "Backup looks complete". If not, write down the verdict and the reason, and go on as in step 8 of [After the flash](OTA.md#after-the-flash): flash nothing.
5. **What TMG25 did still works:** the board, music with the keys and the phone's buttons, a notification card, the lock, the charge limit and Do Not Disturb.
   - **Next song, new in TMG26.** With the Music page open and lit, one step of the knob forward plays the next song, one step back plays the previous one, and a press pauses or plays. It passes only if the song itself changes: the word Next on the glasses is not enough. Turn one step and wait a second. If the song stays, read the status line at Cuckoo › Music on the phone within a few seconds and write it down.
   - **Only to write down, neither pass nor fail:** with the display dark, turn the knob one step forward. Does the song change?
   - **Lyrics lead, new in C39** (by the code it works with TMG25 too). Play a song with synced lyrics, with the Music page lit on the glasses. On the phone, at Cuckoo › Music, below Synced lyrics, set **Lyrics lead** to 3 s: the lines come clearly earlier. Then compare Off, 0.25 s and 0.5 s, and keep what fits. If the row is grey and says "Lyrics off", switch **Synced lyrics** on. If the glasses say "No synced lyrics", take another song.
6. **A day of use:** no restart, no pairing prompt, no lost notification.
7. **The copy.** First read the installer mark (C39's guide, "Read the installer mark", in the git history of [OTA.md](OTA.md)), at least 6 minutes after the glasses started, and take a screenshot. Only with A go on; with any other answer stop, make no copy, and tell the developer. Then switch **Record channel traffic** off, and **Start recording at launch** too. With the PIN lock on, set **When idle** to 240 min first, and set it back afterwards. Make no voice recording until the copy has ended, and no Lifelog recording or call either. Open **Flash copy**, tap **Copy flash**, then **Copy flash** again in the sheet, and keep the app in front. After the first 2 MB it stops by itself: write down the time it shows. Tap **Continue copying**, and again in the sheet. Wait until "Copy" says "Complete", and write down how long it really took.
8. **The check.** Tap **Share files** and send the files to your own computer, into a new, empty folder. The computer tool, given TMG26's ZIP, says COMPLETE. On READ ERROR: stop, keep the copied files, send the tool's output and wait. Do not copy again and take the better result.
9. **After the copy,** notifications and music still reach the glasses. If not, turn Bluetooth off in the iPhone's Settings, wait 10 seconds and turn it on again, and say so. Never tap Unpair, Unbind, Remove or Forget This Device: that would lose the pairing.
10. **The personal data, only if a complete copy is wanted:** **Add personal data**, then **Continue**, then **Copy personal data**.

Do not flash another 1.0.6.11 build after item 8: each flash replaces the backup. If the copy stops with a battery temperature that could not be read, restart the glasses once, wait 5 minutes and try again. If it comes back, stop and send a screenshot of the page, taken before you close the app or tap anything there.

## Earlier release: C38 + TMG25

C38 + TMG25 is the way back from C39 + TMG26: install C38 over the app, then flash TMG25 from it (C39 cannot flash TMG25).

Released on the owner's instruction of 2026-12-15: "it is okay to push".

The C38 IPA (wire log, `4a7bfb15…`) was installed over the existing app on the owner's phone on 2026-12-15 at 11:24 PST by the manager session, on the owner's word. The owner flashed TMG25 from it the same day. On 2026-12-15 the owner reported "the installed tmg25 works", and later "device result past [passed]". That is an overall result; no item-by-item results were reported. The tags `app/c38` and `fw/tmg25` are on the build commit `f21f9249`.

C38 carries two packages, TMG25 and stock 1.0.6.11. **C38 cannot flash TMG24:** going back to TMG24 means installing C37 first, then flashing TMG24 from it. C36 and older refuse TMG25's status, as they refuse TMG24's (caps bit 15). C37 + TMG24 is the way back.

TMG25 is TMG24 with:
- **Remote commands.** Play, pause, next and previous go from the phone app to the glasses, and from the glasses to the iPhone, for whichever app is playing. The glasses send one command at a time and answer with the iPhone's result. A command the iPhone has not answered within a second is reported as unanswered, and once more when its answer comes. A command that is not on the playing app's list is refused and not sent. A key on the glasses takes the same way: it goes to the phone app first, which sends the command back.
- **One second of feedback on the Music page.** The cover tile shows a pause, play, next or previous symbol and the track row says Paused, Playing, Next or Previous (已暂停, 播放中, 下一首, 上一首). A key on the glasses shows it at once. A button on the phone shows it when the iPhone accepts the command within a second. A pause or resume made elsewhere shows it only while the Music page is lit, and never wakes the display. A song change nobody asked for shows nothing.
- **Music from any app is always on.** The glasses no longer follow a stored switch: an Off that TMG24 kept is ignored, and a switch request from a phone changes nothing. It still starts only after the boot guard decides 'on', about 30 s after each start.
- **Do Not Disturb in our style.** The full-screen pages get the menu's moon, a ring that fills during the 3 s hold, and the 24 px pixel font. RayNeo's words, pages and timers are unchanged. It applies in English, Simplified Chinese, Spanish, French and Italian, the languages whose every label our pixel font holds. In any other language the pages are stock's. The boot guard decides about it too: while the guard is off, the pages are stock's.

C38 is C37 with:
- **No switch for music from any app,** in plain and wire-log builds alike, and no switch request to the glasses. The page always shows its status line, in every build. When the glasses cannot show the song, the line says why: they are not connected, their firmware cannot read music from other apps (stock, TMG23 or older), or the feature is not running. "Checking" ends at the latest 3 s after the phone first asks the glasses.
- **Album covers** for songs from other apps, from Apple's iTunes Search, behind the switch Album covers, on by default. The request holds the title, the artist and the region, with a fixed app name and language, and no account or device data. A cover is used only when the title and artist match, and the album matches or the durations are within 2 s; otherwise the song has no cover. The results are kept only while the app runs.
- **Controls on the phone's Music page.** With TMG25 on the glasses, a song from any app gets a row with previous, play or pause, and next. A button is off while a command is out, and when the playing app does not offer its command. The play or pause symbol changes at the tap and changes back unless the iPhone accepts the command. The status line says Playing, Paused, Next or Previous once the iPhone has accepted it; otherwise it says what happened, for example "The playing app doesn't take this command." or "Not done (status 0x85)." With TMG24 on the glasses there is no such row; a key on the glasses does nothing, and the status line then says the controls aren't ready.
- **Keys on the glasses for any app.** C38 sends a press or a turn on the Music page back to the glasses as a command for the playing app. A key it cannot send leaves a short note in the phone's status line.
- **No Spotify sign-in.** The Spotify section of the Music page, the Client ID and Developer › Logs › Spotify sign-in are gone. A song in the Spotify app shows like any other app's, with the same controls and the cover lookup. Gone with the sign-in: playback on another Spotify device, starting playback from the page when nothing plays on this iPhone, and Spotify's own covers. C38 deletes the stored Client ID and sign-in from the phone, once; if the phone's keychain refuses, it tries again at the next start. It revokes nothing at Spotify. The lyrics switch keeps its setting. The glasses are now the only source of songs, so with stock, TMG23 or older on them C38 shows no music.

**Known limits (C38 + TMG25).** Seen in the emulator, in host tests or in the code. TMG24's known limits, in the [C37 section](#earlier-release-c37--tmg24), still apply unless a line here replaces them.
- **A forward turn of the knob does not change the song.** The glasses show Next, and the song stays. A press and a backward turn work, and so do the phone's buttons. TMG26 fixes it.
- **No off switch in any build.** Only a boot-guard trip turns music from any app off while TMG25 is on the glasses.
- **A command can arrive late.** Right after a connect or a burst of notifications the iPhone's link can be busy. In the emulator one Play waited 7.4 s. The glasses then report no answer; the command may still take effect. Until the late answer comes, or for 10 s, the phone sends no other command: its buttons are off, and a key on the glasses shows its symbol but does nothing.
- **A key on the glasses shows its symbol before the iPhone answers.** If the app ignores the command, the symbol was shown and nothing changed. The page follows the app's real state. The phone's status line can do the same: it says Paused once the iPhone has accepted the command, even if the app then does nothing.
- **A button on the phone can miss its symbol on the glasses.** If the iPhone accepts Next or Previous later than a second, the song changes and the glasses show no symbol or word for it.
- **A pause soon after a pause and a skip is not shown.** After a pause and a quick skip to a new song, a real pause made elsewhere (on the iPhone or a headset) within 3 s of the first pause gets no symbol or word on the glasses. The glasses take it for the echo of the first pause.
- **"Refused" and "connection dropped" look the same.** The phone's status line gives only a number, for example "Not done (status 0x85)." That number can mean either.
- **The controls need a moment after a connect.** The phone first asks the glasses whether they take commands. In the emulator the answer took about 8 s. Until it comes, the phone shows no buttons, and a key on the glasses shows its symbol but does nothing. The phone's status line then says "Controls aren't ready on the glasses yet."
- **The phone's Music page reloads when the song or the glasses' state changes.** Whether a touch or VoiceOver's focus on a button survives that has not been shown.
- **Keys need the phone app.** Whether a key on the glasses works while the phone is locked and the app is in the background has not been shown.
- **Covers can be missing.** Podcasts have none. A song whose second artist Apple names nowhere gets none.
- **Do Not Disturb, language switch.** If you switch the glasses to a language we do not cover (German, for example) while Do Not Disturb is on, our moon, ring and layout stay, with the text in RayNeo's font, until Do Not Disturb ends. The next time it is RayNeo's own look. The other way round, RayNeo's look also stays until Do Not Disturb ends.
- **Memory.** In the emulator the Do Not Disturb hold uses about 40 KB more heap than stock's while it runs and gives it back. Twenty cycles showed no growth.

| | |
|---|---|
| Phone build | C38: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`) |
| Packages | TMG25 ZIP `StrixOS-1.0.6.11-CuckooOS-TMG25-CANDIDATE-NOT-APPROVED.zip` (the pinned name keeps `CANDIDATE-NOT-APPROVED` although the release is approved; the SHA-256 decides), 9,878,997 bytes, SHA-256 `aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7` (selected at every launch), and stock 1.0.6.11, the same file as in the C37 section |
| TMG25 `nuttx_ap.bin` | 8,820,552 bytes, SHA-256 `dd6b29151a47b81eedfa81297ddb33e2828dbbffeccedd13ee4ecce760674c1e`; 24,384 bytes more than TMG24's, 779,448 below the 9,600,000-byte limit; module 853,308 bytes |
| TMG25 `nuttx_bth.bin` | SHA-256 `8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd`, unchanged from TMG24 |
| TMG25 build identity (status `build`) | `137840eff6b668058e7a308a9c958ee67ba917478a5f5167f79cd198e174c890` |
| Toolchain | LLVM/LLD 23.1.6 |
| C38 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 448,508,943 bytes, SHA-256 `4a7bfb1591467fb087efca51ec38bae9f09813b46c9e7ed56873c08826b7c1e2`, label `c38-tmg25-wirelog`; it bundles TMG25 `aadba870…` and stock `5821506f…` |
| Build commit | `f21f9249ccce083d62eacb3a624698235178d19f` (c38(29)), for the IPA and for the release gate |

Its pins are the `c38` entry of `releases.json` and `firmware-pins-c38.json`, at the tag `app/c38` (the tree's files now hold C39).

One earlier TMG25 ZIP is superseded: `f9219f538d6e0754dffa5ea17fae72b0f5ad66fc1585b0494afdc1b0e74a0aaa`, from before the firmware review's fixes. It has the same file name and was never pinned for a phone build. Never flash it.

The wire log has a known gap: it does not mask a value whose key is just `id`, or one written as `device-id=` inside a text. A capture can therefore hold device identifiers, so read or share it only after they are removed. C39 closes this gap.

### What was checked (C38 + TMG25)

- **Release gate.** `turbo-gate.sh --release` passed on c38(29) on 2026-12-15: all 17 stages, none skipped, without the cache. It rebuilt the TMG25 ZIP byte for byte and audited it: only `nuttx_ap.bin`, `nuttx_bth.bin` and the manifest differ from stock 1.0.6.11. It also rebuilt TMG24 from its tag. The package report of the C38 IPA names release c38 with both packages, and the two ZIPs read back out of the signed IPA have the pinned SHA-256s.
- **Emulator runs with the review's fixes.** The firmware review's fixes (tmg25(17)) came after the first round of emulator runs. The music commands, the phone and the glasses together, and Do Not Disturb then ran again on an emulator-only build with the fixes, and all of them passed. Three of the Do Not Disturb checks were corrected after their first result, each time because the check depended on a moment of the test and not on what the glasses drew; the first results are kept.
- **Remote commands, in the emulator, on emulator-only builds of the same source:** play, pause, next and previous reached a model of the iPhone's music service and changed its player; the answers came back; a refused, an unsupported and a late command were reported as such; the feedback showed for one second. TMG24 ignores the new commands.
- **The phone and the glasses together, in the emulator:** C38's phone code, in a test host with a stand-in for Bluetooth, drove the emulated glasses. Pause, Play, Next and Previous from the phone and Pause from the glasses changed the model player. A late answer, a refusal and a command the app does not offer came back as such. They ran again with the review fixes on both sides: all four commands sent were answered and reached the model player, and an old Pause sent again was refused as out of date and not run. A real iPhone's media service was not part of it.
- **The phone side, host tests and previews:** all 121 phone test groups that were run on the phone series' last commit (c38(28)) passed. The two groups that check the release pins were left out there, because the C38 pins came later; the release gate ran every group with them, and all passed. The Music, Developer and Home pages were drawn in the simulator in English and Chinese, light and dark, before that last commit. The release gate drew the full set of previews on the final commit.
- **Do Not Disturb, in the emulator, on emulator-only builds:** every page in English and Chinese, the hold and its release, a switch between the two, the PIN lock and leaving from the phone behaved as stock's did. The switch, the lock, the phone and twenty on and off cycles ran again with the review fixes. French was drawn too: its texts are whole and fit on two lines, but the page that asks you to leave on the phone was not shown. German and Japanese kept the stock pages. After a switch to German while Do Not Disturb was on, our art stayed with RayNeo's font until it ended. Spanish and Italian were never drawn in the emulator; a host test checks that each of their texts fits on two lines.
- **Leaving Do Not Disturb from the phone, twelve times in one start, in the emulator:** all twelve closes completed. In 3 of the 12 the 3 s timeout came before the end of the closing animation; none of them left a late animation line. Memory over cycles 6 to 12 moved by 64 bytes, against 92 with the stock look. When the timeout wins, the log has no line for the end of the closing animation. That is not a fault: the two come within about 13 ms of each other with the stock look as well, although the animation came first in all twelve of its closes.
- **Covers, host tests only:** the matching rules and the network rules run against made-up answers.
- **Evidence:** everything above is emulator and host evidence. What the owner saw on the glasses is under the device check.

### Device check (C38 + TMG25)

On 2026-12-15 the owner reported "the installed tmg25 works", and later "device result past [passed]". That is an overall result; no item-by-item results were reported. The checklist is in [firmware/README.md](#tmg25-device-check).

### Way back (C38 + TMG25)

None of these steps has been tried on a device.

- **Only C38's phone side misbehaves:** install the C37 wire-log IPA (C37's table, `88ff90d2…`) over the app; no flash is needed. C37 reads TMG25's status, which has TMG24's form and capability bits (read from the code). The song, the lyrics, the battery pages, the lock and the board work as with TMG24. C38 has deleted the Spotify Client ID and sign-in, so enter the Client ID and sign in again if you want C37's Spotify controls. Missing: the covers for other apps' songs, the phone's buttons for them, and the keys. A press or turn on the glasses still shows its symbol, but C37 does not pass it on, so another app's music does not react. C37's wire-log build shows its music switch; TMG25 ignores it. Use this as a stopgap. C37 cannot flash TMG25 again: install C38 for that.
- **The board, the card, music from any app or Do Not Disturb misbehaves:** turn them off with the guard, as for TMG23 ([Way back (C36 + TMG23)](#way-back-c36--tmg23)). All of them go off together, and come back for a try later.
- **Back to TMG24:** install C37 over the app, then flash TMG24 from it ([OTA.md](OTA.md#going-back)). C38 cannot flash TMG24. TMG24 follows its stored switch again: if music from any app was off before TMG25, it is off again. C37's Spotify sign-in has to be set up again.
- **Back to TMG23:** install C36 over the app, then flash TMG23 from it. C36 refuses TMG25's status; its flash wizard does not read that status (read from the code, not tried).
- **Back to stock:** pick Stock 1.0.6.11 in C38's wizard and flash. C38 then shows no music.

### Firmware notes (C38 + TMG25)

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### TMG25

TMG25 was released with C38 on 2026-12-15 (tags `fw/tmg25` and `app/c38`). The owner flashed TMG25 from C38 on 2026-12-15.

TMG25 is TMG24 plus remote commands for the playing iPhone app, their feedback on the Music page, music from any app that is always on, and the Do Not Disturb overlay in our art style. The release record, with every hash, the known limits and what was checked, is in [RELEASE.md](#earlier-release-c38--tmg25), and the checklist is the [TMG25 device check](#tmg25-device-check). C37 + TMG24 is the way back from it. C38 cannot flash TMG24, so going back starts with installing C37.

| | |
| --- | --- |
| Phone build | C38 (release `c38` in `ios-addon/releases.json` at the tag `app/c38`) |
| ZIP SHA-256 | `aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7` (9,878,997 bytes) |
| `nuttx_ap.bin` | 8,820,552 bytes, 24,384 more than TMG24; 779,448 below the 9,600,000-byte limit; module 853,308 bytes |
| Pinned copy | `$TURBO_INPUTS/tmg25/` |

The ZIP keeps its pinned file name, `StrixOS-1.0.6.11-CuckooOS-TMG25-CANDIDATE-NOT-APPROVED.zip`. The status carries TMG24's capability bits (`TD_CAPS_TMG24`); support for remote commands is the answer to a probe, not a new bit.

#### What TMG25 adds

**Remote commands** (`src/media-v1`). Play, pause, next and previous work for any iPhone app. The phone sends the command (TMQ1 op 3), and the glasses write it to the iPhone's AMS Remote Command characteristic from rnlink's control thread, one command at a time, and answer with the iPhone's result. A command the iPhone has not answered within a second is reported as such, and again when its answer comes. TMG24 drops op 3 without a reply. A key on the Music page goes to the phone first, which sends the command back, so the controls need C38 running and connected.

**Music from any app is always on.** The hook installs once the board guard decides on. A stored switch record (an Off that TMG24 kept) is read for the counters only, and a switch command from the phone is answered "on" and changes nothing. The read-only counters grow to 56 words in 14 pages. From TMG27 a search that ends without AMS, or is refused, stops the feature on that link only, and the next link searches again (p723(16)). Our own failed search no longer reaches ANCS (p723(17)).

**Feedback on the Music page** (`src/music-runtime-v1`). A command shows for one second with a glyph in the cover tile and a word in the track row: a lens key's at the press, whatever becomes of the command; a phone button's when the iPhone accepts it within a second. With C37 on the phone, a lens key on a song from another app shows its word while nothing is done. Known limit: after a pause and a quick skip to a new song, a real pause made elsewhere within 3 s of the first pause (`TM_FB_ECHO_MS`) is taken for its echo and is not shown.

**Do Not Disturb in our art style** (`src/dnd-v1`), [below](#do-not-disturb-in-our-art-style-tmg25). Before the guard decides, and on a boot it decides off, the overlay is stock's. Known limit: if the language switches to an uncovered one while Do Not Disturb is on, our art stays, with stock's font, until Do Not Disturb ends.

#### Do Not Disturb in our art style (TMG25)

Stock focus mode's full-screen overlay ("Do Not Disturb" on the glasses: the on, wake-hint, exit-on-the-phone, hold-to-exit and off pages) keeps stock's pages, timers and words in every language, and gets our art, font and bands (`src/dnd-v1`, owner decisions of 2026-12-14) only in a language whose every overlay label the pixel tables hold: en-US, zh-CN, es-ES, fr-FR and it-IT (owner ruling of 2026-12-14; `tests/dnd_coverage_test.py` checks the list against stock's text). In any other language the overlay is stock's untouched. Three BL call sites: 'Call site dnd_lottie' hands stock our 60x60 lottie in place of its pack entry while the language is a covered one (the menu's moon, a lens-track ring that fills in lens-full while the knob is held, the moon at lens-mid on the off page; 30 fps and 90 frames, so the hold still takes 3 s; `assets/dnd`, made by `tools/dnd_lottie.py`); 'Call site dnd_refresh_ensure' and 'Call site dnd_refresh_lang' follow stock's text refresh and, on an overlay whose lottie is ours, put each label in the 24 px default-chain font while the language is a covered one (a label with any character the tables lack would keep stock's font, font-v1 `tft_text_covered`, which no covered language has), centre every label on band B and put the moon in band M. The look is decided once per overlay, at its first successful lottie load, from the board guard (`tb_guard_on()`) and the language: before the guard's decision, on a tripped or off boot and in an uncovered language the overlay is stock's until stock deletes it. A language switch while an overlay of ours is up keeps our art and places until it closes; its labels take stock's font while the new language is uncovered. The design board is [LensDnd](../docs/design-system/screens/LensDnd.dc.html).

#### TMG25 device check

On 2026-12-15 the owner reported "the installed tmg25 works", and later "device result past [passed]". That is an overall result; no item-by-item results were reported.

With C38 installed and TMG25 flashed from it, and the C38 wire-log build recording throughout (Cuckoo › Settings › Developer › Wire log). Wait about 30 s after each start, until the boot guard has decided. If a step restarts or freezes the glasses, stop and see [Going back](OTA.md#going-back).

1. **Keys on the glasses.** With a song playing and the Music page lit, press the knob, then turn it one step each way. The song pauses or plays, then skips and goes back. The symbol and the word show for about a second, and the lyrics stay. Then press and turn one step about a second later: the row ends on Next, with no second Paused. Repeat with the phone locked, right after unfolding, and in a second music app.
2. **Buttons on the phone.** Cuckoo › Music shows previous, play or pause, and next for the song. Each one works. The status line says Playing, Paused, Next or Previous once the iPhone has accepted the command, and the glasses show the symbol then.
3. **An app with few commands,** such as a podcast app. The phone's button for a command it does not offer is off. A key for it shows its symbol on the glasses, the podcast does not react, and the phone's status line says the app doesn't take the command.
4. **Made elsewhere.** Pause from the iPhone's lock screen: the feedback shows only if the Music page is lit, and a dark display stays dark.
5. **No switch and no Spotify sign-in.** The phone's Music page has no switch for music from any app, also in the wire-log build, and no Spotify section. A song in the Spotify app works like any other.
6. **Album covers.** A song from another app has the right cover or none, never a wrong one. Switch Album covers off and on.
7. **Do Not Disturb.** Switch it on, wake the glasses, hold the knob for a second and let go, then hold until it ends. The moon, the ring and the text draw whole and centred. Repeat in the other language you use, and once with the PIN lock on.
8. **Do Not Disturb in an uncovered language,** such as German, set before you turn it on: RayNeo's own look. Then switch to German while it is on: our art with RayNeo's font until it ends. The next time it is RayNeo's own look.
9. **A day of use** with music, commands and notifications: no restart, no pairing prompt, no lost notification.

## Earlier release: C37 + TMG24

C38 + TMG25 replaces it, and C37 + TMG24 is the way back from C38: install C37 over the app, then flash TMG24 from it (C38 cannot flash TMG24). Released on the owner's instruction of 2026-12-14: "TMG24 and C37 can be tagged and pushed now, everything pass".

The released C37 IPA (wire log, `88ff90d2…`) was installed over the existing app on the owner's phone on 2026-12-14 at 07:17 PST by the manager session, on the owner's word, and the same file again at 13:12 PST on the owner's word. The owner flashed TMG24 from the C37 build before it on 2026-12-13; the transfer is in the phone's wire log, 22:18 to 22:21 PST. On 2026-12-14 the owner reported "everything pass". That is an overall result; no item-by-item results were reported. The tags are `app/c37` and `fw/tmg24`, on the build commit `f8aaa049`. C37 is C36's phone code with music from any app, the battery pages' fixes and TMG24 in place of TMG23. It carries two packages, TMG24 and stock 1.0.6.11. **C37 cannot flash TMG23:** going back to TMG23 means installing C36 first, then flashing TMG23 from it. **C36 and older phones refuse TMG24's status** (it carries caps bit 15), so install C37 before you flash TMG24. The previous release, C36 + TMG23, is the way back.

TMG24 is TMG23 with:
- **Music from any app (experimental, on by default).** The glasses read what any music app on the iPhone is playing (title, artist, album, length, position and whether it plays) through Apple's media service (AMS), on the Bluetooth link they already keep with the iPhone for notifications. The phone shows it on the glasses' music page, with lyrics from lrclib, signed in to Spotify or not: the page follows the app that is playing. A song from another app has no cover, and neither the glasses nor the phone's Music page can play, pause or skip it: use the iPhone's own controls. The text under the switch in this IPA says play, pause and skip "use the glasses' own controls"; that is wrong. A Spotify song shows as before.
  - **On by default.** The glasses read the feature as on when no switch record was ever stored. A switch record that is unreadable, damaged or of an unknown form reads as off, and an Off sent from the phone is stored and persists. A switch turned on after the feature was turned off in the same boot applies after the next restart ("On applies after the glasses restart.").
  - **It starts only after the boot guard decides 'on'**, about 30 s after each start, and only when every stock word it changes still matches. While that lasts, the phone's Music page says it is waiting for the boot guard. If the line stays, the glasses kept music from any app off on this start: the boot guard turned the dashboard off, or the feature could not start.
  - **Slow steps wait.** Each setup step (search, subscribe, the two attribute writes) has a 30 s deadline that only marks it overdue; a late completion continues the setup, and a step that never completes waits until the link drops. The search goes on at the AMS result itself, in the order stock answers.
  - **After an iPhone Service Changed** (the iPhone telling the glasses its services changed, which can come at any time on a long link), music from any app pauses, then resumes on the same link: the glasses ask iOS again for the track and player values on the handle they already have, with no new search. Resumes are at least 5 s apart. After 3 resumes on a link without success the glasses stop resuming on that link, and after 32 failed resumes in a boot they stop resuming for the rest of the boot; where they stop, the feature stays off until the link drops. Resumes that succeed are not limited.
  - **Tolerant parsing.** Playback values that come only in part are accepted, and a track length too large to hold reads as unknown. Rejected records are counted by reason, without their text.
  - TMG24 reports caps bit 15 for the feature.
- **The music page at 16 px.** The next lyric, the track line and the current lyric's last fit step draw at 16 px in turbo-px16, the notification card's font, on a boot whose board guard is on. Before, the next lyric drew the 12 px pixel glyphs of the 20 px font, and the track line stock's 18 px font. The current lyric fits in 24 px on two lines, then 24 px on four lines, then 16 px on five lines; the 20 px step is gone. A row whose text holds a character turbo-px16 lacks (a traditional hanzi, an emoji) draws that whole row in stock's 16 px font. With the guard off, the rows use stock's 16 px font. The track line (title · artist) is one line, cut with an ellipsis.
- **The tomorrow marker on the board.** A schedule entry for tomorrow shows "tmrw " (Chinese: "明日 ") before its title, at the four places the board draws one, so it no longer reads as today. This was the known issue of TMG23.
- **The charge limit's two known limits from TMG20.** The VCell floor gets 100 mV of hysteresis after it releases a hold, so a side no longer alternates between held and charging at each read. A failed gauge read on one chip no longer starts a new run on the other chip. The second is narrowed, not fixed (see the limits below). Both changes can only keep a side charging as stock would; the limit still only ever skips stock's keep-alive.
- **Knob and card fixes** from the TMG23 card review (F2 to F6) and its follow-up review:
  - **Knob reads right after boot.** Until the launcher menu is first opened, the knob's detent setting is read from the menu files once and kept, instead of on every knob read (TMG23 spent 3 to 5 ms per read there). Any write to the menu files drops the kept value, so a change from the phone is read again.
  - **Leftover steps and a new card.** A knob step made only from the remainder of an earlier fast turn (on a poll that read no sample, or only noise) may continue the pages of the card it was turned on, but no longer starts paging a card that replaced it. On TMG23, up to three such steps within 250 ms could page the new card.
  - **A step that locks the glasses.** When a knob step finds the idle time passed and locks the glasses, its page record is now cleared with it. On TMG23 the next key on a card could page once without a step of its own.
  - **A malformed knob read.** When a later read in the same poll is malformed, the samples already read in that poll are used instead of lost; a malformed first read still hands the poll to stock, as before.
  - **The guard turning off mid-boot.** If the boot guard turns off later in a boot (only possible when its timer walk reaches its cap of 512), a card that already took the TMG23 look gets all of stock's look back (corners, line spacing, app name and bell brightness), not only stock's font.
  - **The phone remote's knob step** reads the card state only on the UI thread. Elsewhere it sends the plain knob sample, as TMG22 does.
- **The new name on the glasses and the phone.** The lens tiles read Cuckoo Display and Cuckoo Nav (咕咕 显示, 咕咕 导航), and the camera hint points at Cuckoo › Camera. RayNeo's update page offers "Cuckoo OS TMG24 PRIVATE EXPERIMENT". Firmware ZIPs from TMG24 on are named `StrixOS-<base>-CuckooOS-<label>-…`; TMG23 and older keep their TurboIO names.

C37 is C36 with:
- **Music from any app** on the Music page, on glasses that report caps bit 15 (TMG23 glasses get no switch request). A missing phone setting reads as on, as on the glasses. When a music app sends a song's length after its title, the lyrics are looked up again with the length. When the artist or the length is missing, they are searched by title, and a failed lookup is tried once more. The phone keeps the bit for the current glasses and link, and after a reconnect with the phone locked the song comes back with the glasses' first music record. While the glasses wait for the boot guard, the page says so and asks again every 5 s. A stopped any-app source shows "Music from any app is reconnecting", and the glasses' music page shows an any-app idle card ("Music", "Play something on your iPhone").
- **The app that is playing owns the music page**, also with Spotify signed in. The phone compares the song the glasses report with Spotify's own player: the same song stays Spotify's, with its cover and controls, and another app's playing song takes the page. When Spotify cannot answer (offline, rate-limited), an empty page still takes the other app's song. With nothing playing, the glasses show the any-app idle card, signed in or not, instead of "Open Spotify on your phone". The phone's Music page labels such a song "From another app" and shows its play, pause and skip row only for a Spotify song.
- **No off switch in a plain build.** The "Music from any app (experimental)" switch is in wire-log builds only (`TIO_WIRE_LOG`). The C37 IPA of this release is a wire-log build, so it shows the switch. A plain build (`--host 1021-full` without `--wire-log`) has no off switch for music from any app. There the glasses keep the last stored value: an Off set once from a wire-log build stays off. Otherwise the only ways to turn it off are a boot-guard trip, which also turns the dashboard board off, or flashing TMG23 or stock.
- **The music bridge recovers.** It leaves its failed state when the lens asks to resume, when "Show on glasses" is turned off and on, or when the link comes up, and it sends nothing while the link is down. Every play, pause, next or previous from the lens gets an answer. When the glasses refuse an OPEN as busy right after the phone's own CLOSE, the phone sends it again, at most 3 times.
- **The battery pages show each side.** Each side's level comes from the newer of the fresh readout and the glasses' charge-limit reply; a reply's level counts as just read for 10 s. The Home card shows both sides or none, and the phone reads both sides' first page once per connection for it. Older levels show only as a pair, marked "Last levels the glasses read". A side the glasses could not read says "No value". The chosen charge limit is sent again whenever the link comes up, and again after a refused or lost reply: at most 52 messages per link-up while every reply is refused or missing, at least 2 s apart. A level you choose while a message is still waiting is kept, not dropped. Re-sending never loosens anything: a running full charge, a manual hold and a release stay as they are ([docs/battery-design.md](../docs/battery-design.md)).
- **The new name.** The tab and the hub read Cuckoo (咕咕), and About, Close, the help, the firmware export, the flash wizard and the card texts read Cuckoo OS (咕咕OS). Settings keys, stored files, wire names and the IPA's file name keep the old name.
- **Wire-log builds** show the music feed's counters under the switch and the glasses' own per-boot music counters (52 words in 13 pages, the Service Changed resumes on the 13th), read page by page, with a plain-words line on what they show. Only TMG24 answers the counter read; the read changes nothing on the glasses.

TMG24 changes no Bluetooth-core code: `nuttx_bth.bin` is TMG23's. The pixel font tables (12 px and turbo-px16) are TMG23's.

**Known limits (TMG24).** TMG23's known limits, in the [C36 section](#earlier-release-c36--tmg23), still apply, except the tomorrow marker and the knob cost right after boot, which TMG24 fixes. New with TMG24, read from the code, the host tests and the emulator unless a device result is named:
- **Music from any app on the glasses.** On the fourth TMG24 candidate (`8c49ecc7…`, flashed by the owner on 2026-12-10) music from any app and the battery fix worked; about 70 minutes after boot, a Service Changed from the iPhone stopped music from any app for the rest of that link. TMG24 pauses and resumes instead. Host tests cover the resume; no result for it on the glasses was reported on its own.
- **A Service Changed during the AMS search** (right after connect) has no handle to resume on, so music from any app stays off on that link, as before.
- **It needs the board guard on.** Music from any app starts only after the guard decides 'on', about 30 s after each start. After three starts that end in a restart within 15 minutes, the board, the board's knob hold, the card's paging and music from any app are off, and stay off until probation brings the board back.
- **No off switch in a plain build** (above).
- **Going back to C36 alone does not work with TMG24.** C36 refuses a status with caps bit 15, so with TMG24 glasses it is only the step before flashing TMG23. Its flash wizard does not read that status (read from the code, not tried).
- **The charge limit's second limit is narrowed, not fixed.** When a dead chip's own stock keep-alive stalls the work queue for more than about 1 s, the healthy chip can still start a new run: it tops up to the target, and a manual hold or a started "Charge to full this time" on it ends ([docs/battery-design.md](../docs/battery-design.md)).
- **After a flash, close and reopen the RayNeo app.** In the app process that did the flash, the music page on the glasses stays dead until the app restarts ([OTA.md](OTA.md#after-the-flash)).
- **The music page's 24 px steps** end above the bottom line (about 8 px for two rows, 16 px for four), while the 16 px step ends on it. Whether to tighten them is an open question ([LyricStack](../docs/design-system/components/LyricStack/README.md)).
- **Publication of the card font** is as for TMG23: source only ([THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)).

| | |
|---|---|
| Phone build | C37: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`) |
| Packages | TMG24 ZIP `StrixOS-1.0.6.11-CuckooOS-TMG24-CANDIDATE-NOT-APPROVED.zip`, 9,875,502 bytes, SHA-256 `60e9205f03e95b2bcd2c0cb2d21a85a5b9c3560577e5a79823d0d8c0bff16e9e` (selected at every launch), and stock 1.0.6.11, 9,447,267 bytes, SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| TMG24 `nuttx_ap.bin` | 8,796,168 bytes, SHA-256 `bf5fd9fcc38fb0ed3a518abdd618648554e89ce19076c012cc398522cc908cbd`; 13,824 bytes more than TMG23's, 803,832 below the 9,600,000-byte limit; module 828,924 bytes |
| TMG24 `nuttx_bth.bin` | SHA-256 `8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd`, the same file as in TMG17 to TMG23 |
| Each package | 17 files: 16 payloads and `OtaFileInfo.json`. Against TMG23 only `nuttx_ap.bin` and `OtaFileInfo.json` differ. |
| TMG24 flash sequence | 326 slices, 16,405,522 bytes; manifest SHA-256 `01419f78096773625d22faa7b4bdb03df51deaf15607b70313a469380ef9f858` |
| TMG24 build identity (status `build`) | `99dffe0568939b34e2e7b0477469ad00302bfc8c61dc680275790bb73029ff8a` |
| Toolchain | LLVM/LLD 23.1.6 |
| C37 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 448,531,363 bytes, SHA-256 `88ff90d26903fa095b6884dcace9a0ce6c82b5e33359899b05872c0de85a302c`, label `c37-tmg24-wirelog`; it bundles TMG24 `60e9205f…` and stock `5821506f…` |
| Build commit | `f8aaa049`; the tree's firmware build at it equals the pinned ZIP byte for byte |

Its pins are the `c37` entry of `releases.json` and `firmware-pins-c37.json` at the tag `app/c37`. `phone_pins.py` refuses four earlier TMG24 ZIPs as superseded. Never flash them, and never install the C37 IPAs that carried them:
- **The first** (`a732bd35…`, 9,871,894 bytes; its C37 IPA `6ff86191…`): flashed for the owner's test; its media lookup overflows a stack buffer.
- **The second** (`3dbd916a…`, 9,874,131 bytes; its C37 IPA `bf1f8cde…`): the owner flashed it on 2026-12-10, 17:19 to 17:20 PST; the flash completed, and music from any app then stalled at the AMS search.
- **The third** (`0e179dc7…`, 9,874,298 bytes; its C37 IPA `d1073da6…`, installed over the existing app on the owner's phone on 2026-12-10, 20:00 to 20:02 PST, by the manager session on the owner's approval): the owner flashed it, and its AMS setup stopped at SUBSCRIBE when the subscribe completion came after the 5 s deadline.
- **The fourth** (`8c49ecc70ccce0263abb3b5af6a29cf45e7adb3a55269d48e2d31e829f4d4084`, 9,874,491 bytes; its music-only C37 IPA `14e012b1eb225952654d13a5405e324399d718aebbe22a1d2a36db473fa04be9`, installed on 2026-12-10 at 23:44 PST and again early on 2026-12-11, and its battery C37 IPA `1252ac04be7b7beb49b135452327d2795343f0e6e6aed64ee14c54593525f5d2`, installed on the owner's word on 2026-12-11 at 02:47 PST, both by the manager session): the owner flashed it on 2026-12-10, and with the battery IPA the owner confirmed that music from any app and the battery fix worked; about 70 minutes after boot, a Service Changed from the iPhone stopped music from any app for the rest of that link.

One more C37 IPA is superseded although its TMG24 ZIP is the released one. `242d95194a8a7ab3be1340120475bcb8c997407fb06501256781a3e7def05464` (448,527,769 bytes, built from `954938d0`) was installed on the owner's phone on 2026-12-11 at 21:08 PST by the manager session, on the owner's word, and TMG24 was flashed from it. On 2026-12-13 the owner reported that the battery level, the menu tiles and notifications work, and two faults: with Spotify signed in, a song from Apple's Music app did not show, and the glasses said "Open Spotify on your phone". Both were on the phone's side, and the released IPA fixes them. No new flash was needed.

### What was checked (C37 + TMG24)

- **The release-level gate passed on the build commit:** "GATE PASS (release level) 2409.909 s" on `f8aaa049`, one run with all 17 stages PASS, no cache, previews included. In it fw-tree-pin passed (the run's no-cache plain build is identical, by cmp, to the pinned ZIP `60e9205f…`) and fw-reproduce passed (`fw/tmg23` rebuilt byte for byte). The IPA's package report names release c37 with TMG24 and carries TMG24 `60e9205f…` and stock `5821506f…`.
- **The release-level gate also passed on these release texts:** "GATE PASS (release level) 2473.19 s" on `97297e62`, all 17 stages, no cache, previews included, on 2026-12-14. The commit with this line comes one commit later and changes only this file; it had the doc checks (source audit, font wording, links), not a gate. A run on `7cb6c1fd` earlier that evening failed at the preview stage, after 16 stages had passed: the preview simulator drew light screens while set to dark. Restarting the simulator fixed it; no check was changed.
- **Host tests for the music feature**, on the glasses' side: the AMS client's states and the five callback words it swaps and restores, the search in stock's order, overdue steps and their late completions, the Service Changed pause and resume in each phase with its spacing, link and boot bounds, a stop while a write or subscribe is due, a vanished player, a new link, a displaced lock anchor, the tolerant parser, the default-on switch record and its damaged forms, the uplink's records, the counters and their read-only request, and the lookup's full 28-byte record (a test that fails under AddressSanitizer on a shorter buffer). On the phone's side: the record and switch codecs (one source, byte for byte the firmware's), the caps bit 15 gate (this tree accepts a TMG24 status; `app/c36` refuses it), the bit-15 latch across drops, device changes and a locked-phone reconnect, the default-on setting, the bridge's recovery and lens answers, the battery sides and the limit's re-send bound, which app owns the music page in each state of Spotify and the glasses' feed, and the wire-log rows. The review fixes came with checks that fail on the code before them, as their commits record.
- **Reviews:** the music prototype had a review and a fix check, the carried fixes a review (P7), the first candidate a review batch, the second a review (F1 to F9) and a review of the fixes made after the owner's flash of 2026-12-10, and the overdue design, the battery sides, the AMS resume and the music page's ownership each a review and a fix check.
- **The owner approved the twelve new link rows** the music module adds to the image on 2026-12-09.
- **First boot in the emulator:** 27 of 27 runs passed on `60e9205f…`, from empty storage and over the records that TMG23 and the four earlier TMG24 builds leave. The boot guard decided once in each, music from any app came on by default only where nothing was stored, a stored On or Off was kept, and no run had a fault. The emulator has no iPhone music service, so the Service Changed resume has host tests only.
- **Evidence:** everything above is emulator and host evidence. What the owner saw on the glasses is under the device check.

### Device check (C37 + TMG24)

On 2026-12-14 the owner reported "everything pass", with TMG24 on the glasses and the released C37 IPA on the phone. That is an overall result; no item-by-item results were reported.

The owner's checklist is in [firmware/README.md](#tmg24-device-check). Install the C37 wire-log IPA over the app (never delete the app) and keep Record on (Cuckoo › Settings › Developer › Wire log) throughout.

### Way back (C37 + TMG24)

- **Music from any app misbehaves:** in the C37 wire-log build, turn "Music from any app (experimental)" off on the Music page. The glasses stop it at once and keep it off across restarts. A plain build has no switch (above).
- **The board, the card or the music page misbehaves:** turn the board off with the guard, as for TMG23 ([Way back (C36 + TMG23)](#way-back-c36--tmg23)). That also turns music from any app and the music page's 16 px rows off.
- **Only C37's phone side misbehaves:** before TMG24 is flashed, install the C36 wire-log IPA (C36's table, `c08279b1…`) over the app; no flash is needed while the glasses run TMG23. After TMG24 is flashed, C36 refuses the glasses' status, so going back to C36 also means flashing TMG23 from it.
- **Back to TMG23:** install C36 over the app, then flash TMG23 from it ([OTA.md](OTA.md#going-back)). C37 cannot flash TMG23.
- **Back to stock:** pick Stock 1.0.6.11 in C37's wizard and flash.

### Firmware notes (C37 + TMG24)

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### TMG24

TMG24 was released with C37 on 2026-12-14 (tags `fw/tmg24` and `app/c37`). The owner flashed TMG24 from C37 on 2026-12-13. TMG24 is TMG23 plus music from any app (experimental, on by default, resuming after an iPhone Service Changed), the music page's rows at 16 px, the tomorrow marker on the board, the two charge-limit fixes and the knob fixes from the TMG23 card review. The release record, with every hash, the known limits and what was checked, is in [RELEASE.md](#earlier-release-c37--tmg24), and the owner's checklist is the [TMG24 device check](#tmg24-device-check). C36 + TMG23 is the way back from it. C37 cannot flash TMG23, and C36 refuses a TMG24 status, so going back starts with installing C36 and ends with flashing TMG23 from it.

| | |
| --- | --- |
| Phone build | C37 (release `c37` in `ios-addon/releases.json` at the tag `app/c37`) |
| ZIP SHA-256 | `60e9205f03e95b2bcd2c0cb2d21a85a5b9c3560577e5a79823d0d8c0bff16e9e` (9,875,502 bytes) |
| `nuttx_ap.bin` | 8,796,168 bytes, 13,824 more than TMG23; 803,832 below the 9,600,000-byte limit; module 828,924 bytes |
| Pinned copy | `$TURBO_INPUTS/tmg24/` |

The ZIP is the first named after the new name, `StrixOS-1.0.6.11-CuckooOS-TMG24-CANDIDATE-NOT-APPROVED.zip` (`build.py` names the product CuckooOS from TMG24 on; TMG23 and older keep their TurboIO names). Against TMG23 only `nuttx_ap.bin` and `OtaFileInfo.json` differ; `nuttx_bth.bin` is unchanged. `phone_pins.py` refuses four earlier TMG24 ZIPs as superseded: `a732bd35…`, flashed for the owner's test on 2026-12-09, whose characteristic lookup overflows a stack buffer; `3dbd916a…`, flashed on 2026-12-10, whose AMS search stalls when stock posts the search's completion before its results; `0e179dc7…`, flashed by the owner, whose AMS setup stops at SUBSCRIBE when the completion comes after the 5 s deadline; and `8c49ecc7…`, flashed on 2026-12-10, whose music from any app stops for the rest of the link after an iPhone Service Changed (seen about 70 minutes after boot).

#### What TMG24 adds

**Music from any app** (`src/media-v1`). The glasses read now playing from any iPhone app through Apple's media service (AMS), on the link ANCS, stock's notification client, already holds. The module swaps five words of ANCS's client callback table, and only when the board guard's decision is on, the stored switch is on and every stock literal and table word it checks matches; otherwise stock stays untouched. Music from any app starts only after the guard decides 'on', about 30 s after each start (the first board construction). After three starts that end in a restart within 15 minutes, the board, the board's knob hold, the card's paging and music from any app are off. While that lasts, the phone's Music page says it is waiting for the boot guard. The track (title, artist, album, length) and the play state go to the phone as TMN1 records, and a new link sends the whole track set again. The switch travels as TMS: requests and TMR: replies and is stored on the glasses. It is on by default: `tms_load` reads on, generation 0, only when both banks read 0 bytes (no record was ever stored); a read error, ambiguous banks and a short, damaged or unknown record read off, nothing is written until the phone sets the switch, and an Off from the default is stored as generation 1 and persists (tmg24(22)). "On" after a disable in the same boot answers RESTART. A read-only request (TMQ1 op 2) returns one page of per-boot counters (TMC1, 52 words in 13 pages) for wire-log builds. The search goes on to SUBSCRIBE on the AMS result itself and claims only the one completion stock posts before it, never a later one (ANCS's), because stock posts a search's completion before its results: the second TMG24 ZIP waited for a completion after the result and its 5 s deadline turned the feature off every boot (tmg24(93)). Each step's deadline is now 30 s and only marks the step overdue (`cnt.overdue`, the phase and the tick); a late completion continues the sequence as on time, and a step that never completes waits until the disconnect settles it (tmg24(101)). After stock ANCS rediscovers on a live link (an iPhone Service Changed), the feature pauses, and the next status-0 ANCS write or subscribe completion with ANCS's discovery byte back at 0 writes the track and player attribute lists again on the kept Entity Update handle; a pause during our subscribe subscribes again first, with no lookup and no new search. READY clears the stopped flag. A pause during our search has no handle and stays stopped for that link. Bounds: 5 s between resumes on a link, at most 3 resumes on a link without a READY, and at most 32 resumes per boot that did not reach READY; a chain that reaches READY credits all its resumes, so successful resumes are not limited. Each refusal is recorded as a `TMC_RB_*` bit, and counter words 48 to 51 (the 13th page) report resumes started and reaching READY, the last resume and pause ticks, and the refusals (tmg24(20), tmg24(21), tmg24(23)). The parser accepts partial playback values and treats an overflowing track duration as unknown, and counts rejection reasons without text in words 44 to 46 (tmg25(1), tmg25(2), merged in tmg24(19)). The switch reads as off when one of its banks cannot be read (tmg24(88)); a lock boot that gets neither a timer nor an anchor frees the media block it allocated (tmg24(87)); a record send counts as failed only on a negative return (tmg24(95)). The status reports caps bit 15 (`TD_CAPS_TMG24` = `TD_CAPS_TMG20` | `TD_CAP_PHONE_MEDIA`); phones before C37 refuse it. The characteristic lookup gives stock's call room for its whole 28-byte record: the first TMG24 ZIP's 24-byte buffer overwrote the caller's saved register (tmg24(79), tmg24(80)). The owner approved the module's twelve new link rows on 2026-12-09.

**The music page at 16 px** (`src/music-runtime-v1`). The next lyric, the track line and the current lyric's last fit step are made at stock's 16 px font and, on a boot whose board guard is on, take turbo-px16, the card's font, through `notif_card_font_guarded()`. The current lyric fits at 24 px on two lines, 24 px on four, then 16 px on five; the 20 px step is gone, since the 20 px default chain starts with the 12 px pixel tables. A row whose text holds a code point turbo-px16 lacks, or a unit `tn_text_unit` refuses, draws in stock's 16 px font; the row breaks of a wrapped lyric do not count (tmg24(85)). The track row is put together in a scratch row and cut to one line of its 412 px label with an ellipsis, with runs of spaces folded (tmg24(86), tmg24(91)).

**The tomorrow marker** (`src/board-emu-v2`). A tomorrow schedule entry shows `TT_NAV_TOMORROW` ("tmrw " or "明日 ") before its title at the four board draw sites, through `tb_day_title`; the title buffers hold the stored title plus the marker, so the marker never cuts the stored title short.

**The charge limit's two known limits** (`src/battery-v1`, [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31)). After a release by the VCell floor, a side starts no new hold in the same insertion until a read shows the floor + 100 mV. After any read, the last-call tick of each chip fed within the gap moves to when the reads ended, so the limit's own failed read no longer starts a new run on the other chip; a stall in a dead chip's own stock keep-alive still can (narrowed, not fixed).

**Knob and card fixes** from the TMG23 card review (F2 to F6) and the P7 review (`src/lock-v1`, `src/global-remote-v1`, `src/menu-grid-v2`, `src/notif-v1`). Before the settings are loaded, `detent_of` keeps the detent of the first load in which both bank files read without an error in `LockCtl.knob_d`, found as the lock finds itself (`lock_knob_detent_slot`, through `ui()`), and every write through `tml_io` drops it, so a held knob read no longer runs `tml_load` on every read (3.0 to 4.9 ms on TMG23). A held read's step made from the kept remainder alone, on a poll whose samples did not feed `card_acc` (none, or a sum within the noise floor), is recorded as `card_step` 2, and `page_key` refuses to start pages on such a step, so it can continue the turned card's pages but never page a card that replaced it (F4, and P7 finding 1). When an unlocked held poll's step takes the PIN lock, the step record is cleared with the zeroed step (F3). A malformed later topic read ends the reads and the samples already read are held; a malformed first read still gives the poll to stock (F5). When G turns false later in a boot (the guard walk's 512-timer cap), `notif_card_geometry` runs the restore on a card object that took the geometry (`took_geometry`: a card font exists and the icon holds opa 0x77), so the four styles the layout never rewrites go back to stock's (F2). The remote's `inject` asks `lock_on_ui_thread()` (the held read's recorded task id) before the card predicate, so off the LVGL thread the card counts as not up and G is not read (F6).

#### TMG24 device check

> On 2026-12-14 the owner reported "everything pass" for TMG24 with C37. That is an overall result; no item-by-item results were reported.

For the owner, with C37 installed and TMG24 flashed from it, and the C37 wire-log build recording throughout (Cuckoo › Settings › Developer › Wire log). The board, the card, the music page's 16 px rows and music from any app start about 30 s after each start, when the boot guard decides.

**Questions** (answer on the glasses)

1. **The music page at 16 px.** Play a song with lyrics. The next lyric and the track line are now 16 px pixel text, and the track line is dimmer (lens-mid). Are both readable?
2. **Long current lyrics.** A long current line goes from 24 px on two lines to 24 px on four lines, then 16 px on five lines. The 24 px steps end a few pixels above the bottom line (about 8 px for two rows, 16 px for four); the 16 px step ends on it. Tighten the 24 px steps, or leave them as they have been since TMG8?
3. **The tomorrow marker.** Add a schedule entry for tomorrow and look at the board's Main and Right 1 pages. Its title starts with "tmrw " (or "明日 " with the glasses in Chinese). Does that read naturally?

**Device checks**

4. **The new name.** The lens tiles read Cuckoo Display and Cuckoo Nav (咕咕 显示, 咕咕 导航), the camera hint points at Cuckoo › Camera, RayNeo's update page offered "Cuckoo OS TMG24 PRIVATE EXPERIMENT", and the phone's tab reads Cuckoo.
5. **Music from any app, on by default.** Signed in to Spotify or not, do not touch the switch: music from any app is on by default, and the C37 wire-log build shows "Music from any app (experimental)" already on. For about 30 s after a start the page says it is waiting for the glasses' boot guard; if that line stays, send the wire log (item 6). Play something in Apple Music or a podcast app. The glasses' music page shows the title and the artist, with lyrics when lrclib has them and no cover. Pause, play and skip with the iPhone's own controls: the page follows. The glasses cannot control another app's song. With nothing playing, the glasses show the idle card ("Music", "Play something on your iPhone"), signed in to Spotify or not.
6. **If it shows nothing.** Open the Music page on the phone and send the wire log. It can hold device identifiers and message contents: share it only privately with the developer, never in a public issue. Wire-log builds list the music feed's counters under the switch and the glasses' own counters below them, with a line on where the feature stopped.
7. **It stays.** Keep a song playing for more than 5 minutes with the glasses connected: the song stays on the glasses. Lock the phone, let the glasses lose the link (walk away or fold them), then come back: the song comes back without unlocking the phone.
8. **After a Service Changed.** Keep the glasses connected and music playing for a long session; on the fourth candidate music from any app stopped about 70 minutes after boot, when the iPhone sent a Service Changed. Now the phone may show "Music from any app is reconnecting" for a moment, and the song comes back on its own on the same link, with no reconnect. Send the wire log afterwards: the counters' 13th page shows the resumes started and the ones that reached READY.
9. **Music from any app, off.** In the C37 wire-log build, turn the switch off: the glasses stop showing the other app's song, and it stays off after a restart. Turn it on again afterwards (it may say "On applies after the glasses restart."). Notifications still arrive on the card as before, with the switch on and off.
10. **Spotify and another app.** Signed in to Spotify, play a Spotify song: the music page shows its track, cover and lyrics as on TMG23. Pause it and play a song in another app: the page changes to that song, without a cover. Turn "Show on glasses" off and on, and sign out and in: the music page comes back each time without waiting for the next track. Each play, pause, next and previous from the lens takes effect.
11. **The battery pages.** Open Cuckoo › Glasses › Battery details: each side shows its own level. The Home card shows both sides or none. With a charge limit set, drop the link and reconnect: the limit reads Saved again within a few seconds.
12. **TMG23's board and card**, briefly: the board's pages and the knob, a long notification card paging with the knob, and no restart over a day of use.
13. **Knob right after boot.** With a card up, before opening the launcher menu, turn the knob. TMG23 cost 3 to 5 ms per knob read there; TMG24 should feel the same as later in the boot.
14. **The charge limit**, if you use it: with a level set, a side on the clip stops at the level and stays there, as on TMG23. Note any side that switches between charging and held every few seconds.

**Known limits to accept**

15. Music from any app has no cover and no play, pause or skip from the phone, and it is off while the board guard is off.
16. A plain C37 build (without the wire log) has no off switch for music from any app. The glasses keep the last stored value, so an Off set from the wire-log build stays off; otherwise only a boot-guard trip (which also turns the board off) or flashing TMG23 or stock turns it off.
17. The charge limit's second known limit is narrowed, not fixed: a dead chip whose own keep-alive stalls for more than about 1 s can still restart the healthy chip's run ([docs/battery-design.md](../docs/battery-design.md)).
18. The known limits in [RELEASE.md](#earlier-release-c37--tmg24), and TMG23's, which still apply apart from the two TMG24 fixes.

**If something goes wrong**

- **Music from any app:** in the C37 wire-log build, turn its switch off. The glasses stop it at once and keep it off.
- **The board, the card or the music page:** turn the board off with the guard, as in the [TMG23 device check](#tmg23-device-check). That also turns off music from any app and the music page's 16 px rows.
- **Or go back to C36 + TMG23.** C37 can flash only TMG24 or stock, and C36 refuses a TMG24 status, so going back means installing C36 and flashing TMG23 from it ([Going back](OTA.md#going-back)).

## Earlier release: C36 + TMG23

C37 + TMG24 replaces it, and C36 + TMG23 is the way back from it: install C36 over the app, then flash TMG23 from it (C37 cannot flash TMG23). Released on the owner's instruction of 2026-12-08 ("Yes, release after gate").

C36 was installed on the owner's phone on 2026-12-07 at 21:52 by the manager session, on the owner's word, over the existing app (wire-log IPA `c08279b1…`). The owner reported that it installed and works, with no oddities so far. The owner flashed TMG23 from C36 on 2026-12-07 and checked it. On 2026-12-08 the owner reported the device check as good: "tmg23 looks good already". That is an overall result; no item-by-item results were reported. The tags are `app/c36` and `fw/tmg23`, on the build commit `f1b3438`. C36 is C35's phone code with TMG23 in place of TMG22. It carries two packages, TMG23 and stock 1.0.6.11. **C36 cannot flash TMG22:** going back to TMG22 means installing C35 first, then flashing TMG22 from it. The previous release, C35 + TMG22, is the way back.

TMG23 is TMG22 with:
- **The dashboard board.** A strip of six pages drawn over stock's dashboard, which keeps running underneath. Main, the middle page, shows a large pixel clock and, as each applies, the date, the glasses battery, the next event, the top to-do, the next turn, a running timer, an event countdown, and chips for a lost phone link and for recording. Its data is stock's dashboard data from the phone, read when stock applies an update. The knob steps one page per detent, without wrapping: Left 2 has four quick tiles, Left 1 eight tools, Right 1 the to-do and schedule lists, Right 2 eight row tiles, and Right 3 twelve app tiles, My apps, Dimmer and Brighter. One step past the last page turns the brightness down at the left end and up at the right end, never during a flash. On a side page a click selects a tile and opens it: a stock app by its list entry, a Turbo page, or the app list. A 1 s hold closes a Turbo page opened from the board and goes back to the board. Waking the glasses lands on Main. The layout is built in: a device build has no stored layout, no phone message that changes it and no test pages, and its trace lines are off.
- **The notification card at 16 px.** The card draws and measures its text with a card-only 16 px pixel font, turbo-px16, made from GNU Unifont 18.0.02 and licensed under the SIL Open Font License 1.1 only. Its 4,294 characters are TMG22's 3,872, the rest of the GB2312 level 1 hanzi, 18 symbols (– • € ™ ①–⑩ ♥ ⚠ ✓ ￥) and 24 chat interjections such as 嗯 呃 噢. The card is 532 px wide with square corners, and the title and body start under the bell instead of 32 px in, so they are 522 px wide instead of 472. It sits 6 px higher, its body shows 5 lines instead of 4, and the "press the crown" pill sits below it instead of over the last body line. The app name and the bell are dimmer (lens-mid), so the title and body stand out. A long card pages with the knob, one page per detent, while the menu stays still, and each later page starts with its number, as in "2» ". The phone remote's NEXT and PREVIOUS page it too. A short card leaves the knob doing nothing, and on a reply-bar card the knob moves the reply selection as before. Characters the 16 px table lacks (kana, Hangul, traditional-only and rarer hanzi, emoji) draw from stock's 20 px fonts, as on TMG22.
- **A boot guard.** It counts starts that end in a restart within 15 minutes, and after three it turns the board, the board's knob hold and the card's paging off, so the glasses behave like TMG22. It decides at about 30 s after each start. Until then, and while it is off, the card is TMG22's. The off state is not permanent: after three starts with the board off, each up 15 minutes with at least 3 minutes of phone link, the board comes back for one try (probation), at most twice per build. A probation start that stays up 15 minutes brings the board fully back. How to use the guard on purpose is under [Way back](#way-back-c36--tmg23).

TMG23 changes no charge, lock, teleprompter or Bluetooth code: `nuttx_bth.bin` is TMG22's, and the 20 px and 24 px default-chain pixel tables are TMG22's.

**Known limits (TMG23).** Everything below was seen in the emulator or read from the code, not on the glasses.
- **The early boot window is covered by neither protection.** The glasses' own rollback covers only a fault before the update confirms on the first boot after a flash. The guard counts only from its decision, about 30 s after start. Board code starts about 1.5 s after the confirm. So in between, and on every later boot from power-on to the decision, TMG23 code runs that neither protection covers. A fault there on every boot would restart the glasses in a loop that the guard never counts. The emulator saw no fault in that window on any boot.
- **A crash later than 15 minutes after start is not counted** by the guard. It comes back with every trigger. The fixes are notification forwarding off on the phone, or going back to C35 + TMG22.
- **Probation can bring a late crash back**, at most twice per build. Probation end to end ran in the emulator only on the card lane's emulator-only image; otherwise it rests on a host test.
- **The guard's storage.** If a guard file fails to read and the repair write is then corrupted in a way the file system does not notice, one crash is not counted. A guard file that stays unreadable keeps the board off for every build, while stock runs normally. A storage error can use up a probation.
- **The knob during a phone sync.** Stock can drop a knob step while a large phone sync arrives, on TMG22 as on TMG23 (emulator). If every step of a short turn is dropped, the screen can time out under your hand.
- **Knob cost right after boot.** Until the launcher menu has been opened once, each held knob read costs 3 to 5 ms.
- **Fallback characters.** About 17,000 distinct new characters drawn from the fallback fonts in one boot use up the heap and restart the glasses (TMG22: about 20,000). A repeated character costs nothing.
- **Card memory.** Over the first 23 cards after boot the heap in use rises by about 5.3 MB, as on TMG22 (within 85 bytes per card), then stays flat.
- **Board memory** with the glasses' real fonts on the heaviest page was not measured; the emulator uses stand-in fonts. A shortfall would be an out-of-memory restart, which the guard turns off only if it comes within 15 minutes of start three times.
- **A schedule entry for tomorrow shows only its time** (for example "11:00"), with no day marker, so it reads as today; only its title is one step dimmer (seen by the owner on the board; fixed in TMG24).
- **體 們 裡 and other characters in neither table** draw as boxes on the card, as on TMG22.
- **One card hook is not switched off by the guard:** one stock key registration for the card. No fault path was found in it.
- **Not reached in the emulator:** sending from a reply-bar card, deleting a card, an allocation failure inside the card's drawing calls, the glasses' real timer count and NAND timing, a 24-hour run, and the lens's own drawing of 16 px text.
- **Publication of the card font:** source only, as the owner decided on 2026-12-08: a release names the font, turbo-px16 made from GNU Unifont 18.0.02, and its license, the SIL Open Font License 1.1; the font data is built from source inputs in the tree, and no separate font file is published. The license texts are in `firmware/src/font-v1/LICENSES/` ([THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)), and the OFL text is inside the AP image.

Smaller findings left for TMG24 are listed in the decomp report (`emu/tmg23-board/REPORT.md` §6).

| | |
|---|---|
| Phone build | C36: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`) |
| Packages | TMG23 ZIP `StrixOS-1.0.6.11-TurboIO-TMG23-CANDIDATE-NOT-APPROVED.zip`, 9,863,802 bytes, SHA-256 `d9f53170a2122780e94c66e5674bc28eb043a4c207c44f2c977ce89207040c12` (selected at every launch), and stock 1.0.6.11 SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| TMG23 `nuttx_ap.bin` | 8,782,344 bytes, SHA-256 `5ecad138c48a8b25aa1f710e617f8da029b18ffe75b8b874c78eca226433048a` (TMG22 + 261,056), 817,656 below the 9,600,000-byte limit |
| TMG23 `nuttx_bth.bin` | SHA-256 `8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd`, the same file as in TMG17 to TMG22 |
| Each package | 17 files: 16 payloads and `OtaFileInfo.json`. Against TMG22 only `nuttx_ap.bin` and `OtaFileInfo.json` differ. |
| TMG23 build identity (status `build`) | `fe7eaaea2f6977bbde1439ab4dc5411ef1dafc89879723ee042e03cc34a7321d` (32 bytes, at AP offsets 0x7c8a66 and 0x857db4) |
| Toolchain | LLVM/LLD 23.1.6 |
| C36 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 448,462,115 bytes, SHA-256 `c08279b14a58c7c8ea2f082992d4622843f51c1241e53074fc549e1a2bfe4773` |
| Build commit | `f1b3438` (the wire-log IPA); the tree's firmware build at it equals the pinned ZIP byte for byte |

Its pins are the `c36` entry of `releases.json` and `firmware-pins-c36.json`, at the tag `app/c36` (the tree's files now hold C39). `phone_pins.py` refuses the five earlier TMG23 builds as superseded (`9a9b8423…`, `fc7f0cc0…`, `e44840f2…`, `b0071bf0…`, `ce9e7129…`); none was ever installed, and none may be flashed.

### What was checked (C36 + TMG23)

- The release-level gate passed on `f1b3438`, the commit the wire-log IPA is built from (2,424.1 s, every stage, no cache, previews included, the firmware ZIP reproduced byte for byte on the pinned toolchain image). Two earlier runs on the way to that commit failed on the flash-sequence test's slice totals, which the final commit updates to 326 slices and 16,391,698 bytes; neither was a firmware finding. The IPA's package report names release c36 with TMG23 and carries the TMG23 ZIP `d9f53170…` and stock `5821506f…`.
- **Merge checks on the tree:** the device-build switches (no test injection in any unit, 13 guarded sites), the card's image tests on the built ZIP, the 1.0.6.11-only stock rows and the rebase table reproduced byte for byte. The phone pins check and the package tests passed.
- **The emulator, on the final image:** the board and card runs ended with 0 faults, 0 hangs and no restart beyond the ones injected. Two card runs first missed a knob step; a diagnostic showed TMG22 misses the same step as often during a phone sync, so it is a timing-sensitive test, not an image difference, and the replacement runs pass. Guard trips from injected faults ran only on emulator-only fault-injection builds; the device build has no injection.
- **Reviews:** four board review rounds, and three review slices of the card merge. No blocker and no crash-class finding was left open; the remaining findings are the limits above and the TMG24 list.
- **Emulator and host evidence.** Everything above is emulator and host evidence; the owner's report from the glasses is under the device check below.

### Device check (C36 + TMG23)

On 2026-12-08 the owner reported the device check as good: "tmg23 looks good already". That is an overall result; no item-by-item results were reported.

The owner's checklist is in [firmware/README.md](#tmg23-device-check): six questions to answer on the glasses, device checks after the flash, and the known limits to accept. Install the C36 wire-log IPA over the app (never delete the app) and keep Record on (Turbo › Settings › Developer › Wire log) throughout.

### Way back (C36 + TMG23)

- **Only C36's phone side misbehaves:** install the C35 wire-log IPA (C35's table, `8f81a066…`) over the app. C35's phone code is C36's, so this changes only which packages the wizard offers. No flash is needed for that.
- **The board or the card misbehaves:** turn the board off with the guard. Hold the knob about 10 seconds until the glasses restart, unfolded, with no presses first. If you pressed the knob, for example to wake the display, don't touch it for at least one full minute before you hold it. Do it four times, each within 15 minutes of a start that reached the home screen (a dark PIN-locked start: wait about a minute, no unlock needed). After the fourth restart the board, the knob hold and paging are off: TMG22 behaviour. Never press several times before holding (five presses and a hold is a factory reset), and never do it folded. Probation brings the board back for one try later (above).
- **Restarts keep coming with each notification:** turn notification forwarding off on the phone.
- **Back to TMG22:** install C35 over the app, then flash TMG22 from it ([OTA.md](OTA.md#going-back)). C36 cannot flash TMG22.
- **Back to stock:** pick Stock 1.0.6.11 in C36's wizard and flash.

### Firmware notes (C36 + TMG23)

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### TMG23

TMG23 was released with C36 on 2026-12-08 (tags `fw/tmg23` and `app/c36`). The owner flashed TMG23 from C36 on 2026-12-07 and checked it. TMG23 is TMG22 plus the dashboard board, the notification card at 16 px and a boot guard that turns both off after repeated failed starts. The release record, with every hash, the known limits and what was checked, is in [RELEASE.md](#earlier-release-c36--tmg23), and the owner's checklist is the [TMG23 device check](#tmg23-device-check). The release before it, C35 + TMG22, is the way back from it. C36 cannot flash TMG22, so going back starts with installing C35.

| | |
| --- | --- |
| Phone build | C36 (release `c36` in `ios-addon/releases.json`) |
| ZIP SHA-256 | `d9f53170a2122780e94c66e5674bc28eb043a4c207c44f2c977ce89207040c12` (9,863,802 bytes) |
| `nuttx_ap.bin` | 8,782,344 bytes, 261,056 more than TMG22; 817,656 below the 9,600,000-byte limit |
| Pinned copy | `$TURBO_INPUTS/tmg23/` |

The ZIP keeps its pinned file name, `StrixOS-1.0.6.11-TurboIO-TMG23-CANDIDATE-NOT-APPROVED.zip`. Against TMG22 only `nuttx_ap.bin` and `OtaFileInfo.json` differ; `nuttx_bth.bin` is unchanged. `phone_pins.py` refuses the five earlier TMG23 builds as superseded; none was installed.

#### What TMG23 adds

**The dashboard board** (`src/board-emu-v2`). A strip of six pages drawn over stock's BoardView, which keeps running underneath: Left 2 (four quick tiles), Left 1 (eight tools), Main (the automatic page: a pixel clock, the date, the glasses battery, the next event, the top to-do, the next turn, a timer, an event countdown, and the link-lost and recording chips), Right 1 (the to-do and schedule lists), Right 2 (eight row tiles) and Right 3 (twelve app tiles, My apps, Dimmer and Brighter). The knob steps one page per detent with no wrap, and one step past either end turns the brightness down or up. A click on a side page selects and opens a tile; a 1 s hold closes a Turbo page opened from the board. Its data is read from stock's dashboard snapshot when stock applies an update. A device tree has the built-in record only: the stored record, its message family and the test strips are compiled out (`TIO_BOARD_STORE` 0), and its trace lines are off (`TB_TRACE` 0).

**The boot guard** (`tb_guard.c`). It decides about 30 s after each start. A start that ends in a restart within 15 minutes counts as a strike; after three, the board, the board's knob hold and the card's paging are off and the glasses behave like TMG22. After three starts with the board off, each up 15 minutes with at least 3 minutes of phone link, the board gets one try back (probation), at most twice per build. Its limits, the early boot window first, are in [RELEASE.md](#earlier-release-c36--tmg23).

**The notification card at 16 px**, below.

#### The notification card at 16 px (TMG23)

The card draws and measures its four text labels with a card-only 16 px font, turbo-px16, derived from GNU Unifont 18.0.02, through the card layout's site ('Call site notif_layout_font', which sets the labels' font and the layout's measuring font from one read of the guard; the label style site 'Call site notif_label_font' makes stock's call alone; `src/notif-v1`). Everything TMG23 adds to the card (this font, the geometry, pitch 18 and the lift below) applies only on a boot whose board guard is on (`tb_guard_on()`): before the guard's decision, and on a tripped or off boot, the card is TMG22's, and the look changes in the one layout pass that sets the font. The font is made at the first card after the guard's decision, never at boot, in no font chain and with no stock font falling back into it; the 20 px and 24 px default-chain tables stay TMG22's. Its pointer lives in the lock's heap state, and it is kept for the rest of the boot.

Its table is generated by `tools/font16_tables.py` from the pinned GNU Unifont 18.0.02 BDF and release tarball under `$TURBO_INPUTS/fonts/unifont-18.0.02/`, for the code points of two explicit lists: `tools/font16_codepoints.txt` (the 3,872 code points of TMG22's tables) and `tools/font16_additions.txt` (422 more in three named blocks, plus four script blocks: the 380 GB2312 level 1 hanzi that TMG22's tables lack, so the table holds all 3,755; 18 symbols, – • € ™ ①-⑩ ♥ ⚠ ✓ ￥; and 24 chat interjections outside level 1, such as 嗯 呃 噢 嘞 哒 喵, each named by code point as an exception the owner approved), and 686 more in four script blocks (fonts(2)): Latin Extended-A (128), Greek (135), Cyrillic (249) and the IPA letters with the spacing modifier letters (174), each every assigned code point of its Unicode block that is not a mark, all drawn 8 px wide. That is 4,980 code points in 20 cmaps. Nothing is selected by a range alone (each script block is an explicit list that the tool checks against its rule), so none of Unifont's placeholder boxes can get in, and the tool refuses combining and format marks and a table past stock's fmt_txt limits (511 cmaps, a glyph_id_start of 65,535). `--check` compares byte for byte; `tests/font16_tables_test.py` decodes every glyph back to the BDF, checks the license file and the notice, and checks the default-chain tables against `fw/tmg22`. The table is a Modified Version of the font (a subset converted to 1 bpp tables) and is licensed under the SIL Open Font License, Version 1.1 only; the license of the rest of this repository does not apply to it. The license text, with the copyright notice in front of it, is `src/font-v1/LICENSES/unifont-OFL.txt`, and the AP image carries the same text (`tft_uni16_notice`; `tests/notif_card_image_test.py` finds it in the linked image).

What the 16 px table does not hold, and so draws from the stock 20 px chain as before (Roboto and the stock CJK font at 20 px, emoji as stock's box): kana, Hangul, traditional-only hanzi, the GB2312 level 2 and rarer hanzi other than the 24 named interjections (for example 嘤 嗝 囧 怼), emoji, and the symbols outside both lists (for example ✔ ⑪ ♪). 32 symbols that TMG22 draws full width are 8 px wide here (for example “ ” … ※ ℃ → ■ ○ © ½), and six of the added symbols, – • € ™ ♥ ✓, are 8 px wide too (Unifont's own cells); the layout measures with the same widths.

The card also has a new geometry, through two calls in its align step ('Call site notif_geometry', 'Call site notif_lift'; `src/notif-v1/notif_geom.c`): square corners, the 1 px border kept, padding 4, a 532 px card, the title and body without the 32 px indent (they start under the icon; the app name stays beside it), and the card 6 px higher. At 16 px the title and body are 522 px wide instead of 472, a full card is 168 px tall instead of 178, and the "press the crown" pill now sits below the card instead of over its last body line. Stock's body box, label heights and positions down the card are unchanged, but the body draws at an 18 px pitch (text line space 0 instead of 6), so a full card's body shows 5 lines instead of 4 in the same 90 px box, with 2 blank rows between 16 px hanzi rows. The same calls step the intensity: the app name draws at lens-mid (#007700) and the 24 px bell (the card's icon) at opacity 0x77, so the title and body, at lens-full as before, stand out; the subtitle also stays lens-full. Smartflight, suggestion items, centred cards and the empty card keep the stock geometry and stock's colours (lens-full, full opacity), also when they follow a card that took the new ones. `tests/notif_geom_test.c` runs the geometry against a model of the stock layout; `tests/notif_geom_image_test.py` pins the stock code it was read on.

#### TMG23 device check

> On 2026-12-08 the owner reported the device check as good: "tmg23 looks good already". That is an overall result; no item-by-item results were reported.

For the owner, with C36 installed and TMG23 flashed from it, and the C36 wire-log build recording throughout (Turbo › Settings › Developer › Wire log). Both TMG23 features, the board and the card, are in one list. The board and the 16 px card start about 30 s after each start, when the boot guard decides; before that the card is TMG22's.

**Questions** (answer on the glasses)

1. **Simple mode.** With the phone's simple mode on, the board stays on top of stock's minimal clock, and knob steps keep switching its pages. Acceptable?
2. **Chinese at a 2 px row gap.** Get a long Chinese notification on the card and read all five body lines. Look for rows that run together or strokes you cannot tell apart. If it is unreadable, the pitch change can be dropped (4 lines at pitch 24), or pitch 20 asked for.
3. **Lines with fallback characters.** Get a card whose body mixes kana, Hangul or traditional characters with plain Chinese. Look at whether you can still tell where one line ends and the next starts (fallback glyphs are taller and fill the gap).
4. **App name and bell at lens-mid.** Get any card. Look at whether the app name (the top line) and the bell are readable, not too dim, at 16 px.
5. **Added characters.** Get a card whose text contains 嗯 哦 嘛 哇 ① ✓ €. Look at whether they draw at the same small size as the text around them, not larger (larger means they came from the fallback font).
6. **Page prefix.** Get a long card and turn the knob to page 2. The page should begin with "2» ". Does that read naturally?

**Device checks**

7. **Real iOS notifications.** A long one pages one page per detent while the menu stays still; a short one leaves the knob doing nothing. Note the longest body seen.
8. **A card after a restart.** After a long-press restart and the reconnect, does the phone send the card again? Do this once, or wait 15 minutes before repeating it: each long-press restart counts toward the guard.
9. **A reply-bar card** (a real SMS or iMessage). The knob moves the reply selection, nothing pages, and the click sends.
10. **Knob calibration** with a card up shows "canceled", and calibration works again afterwards.
11. **Dark screen, phone remote, a day of use.** On a dark screen one detent only wakes the glasses. The phone remote's NEXT and PREVIOUS page a long card. A day of normal notifications brings no restart.
12. **Knob lag right after boot.** With a card up, before opening the launcher menu, turn the knob and note any lag.
13. **The knob during a phone sync.** Right after the phone connects, while it syncs, turn the knob one step at a time. Look for a step that does nothing, and compare with TMG22 if you can.
14. **A card on a dark lens** (stock behaviour, the same on TMG22). Let the lens go off, then get a notification. The card lights the lens; when it closes the lens goes off again, and the next knob turn only wakes the lens and does not move the dashboard. Note it only if it behaves differently.

**Known limits to accept**

15. 體 們 裡 draw as boxes on the card, as on TMG22.
16. The card font is published source only, as the owner decided on 2026-12-08: a release names the font, turbo-px16 made from GNU Unifont 18.0.02, and its license, the SIL Open Font License 1.1; the font data is built from source inputs in the tree, and no separate font file is published. The license texts are in `firmware/src/font-v1/LICENSES/` ([THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)), and the OFL text is inside the AP image.
17. The known limits in [RELEASE.md](#earlier-release-c36--tmg23).

**If the glasses restart when a notification appears, or the board freezes**

- Hold the knob about 10 seconds until the glasses restart, unfolded, with no presses first. Do it four times, each within 15 minutes of a start that reached the home screen (a dark PIN-locked start: wait about one minute, no unlock needed). If you pressed the knob, for example to wake the display, don't touch it for at least one full minute before you hold it. After the fourth restart the board, the knob hold and paging are off: TMG22 behaviour. Never press several times before holding (five presses and a hold is a factory reset), and never do it folded.
- This is not permanent. After three starts with the board off, each up 15 minutes with at least 3 minutes of phone link, the board, the knob hold and paging come back for one try (probation), at most twice per build. A fault early in that start trips it off again after one restart; a probation start that stays up 15 minutes brings the board fully back, so a late crash can return. Probation end to end ran only in the emulator.
- If restarts keep coming with each notification, turn off notification forwarding on the phone.
- Or go back to C35 + TMG22. C36 can flash only TMG23 or stock, so going back to TMG22 means installing C35 first ([Going back](OTA.md#going-back)).
- The lasting fixes are notification forwarding off, or that rollback.

## Earlier release: C35 + TMG22

C36 + TMG23 and the releases after it replace it. C35 + TMG22 is the way back from C36: install C35 over the app, then flash TMG22 from it (C36 cannot flash TMG22). Released on the owner's instruction of 2026-12-04. C35 was installed on the owner's phone on 2026-12-04 by the manager session, over the existing app (wire-log IPA `8f81a066…`); the owner has not checked it on the device yet, and no crash-record fetch has run on the glasses yet. The tags are `app/c35`, on the build commit `0ba475c`, and `fw/tmg22`, unchanged on `3774e98`. C35 is C34 with one new Developer page, Crash record, which fetches the glasses' crash record when you tap it. It carries C34's two packages unchanged, TMG22 and stock 1.0.6.11, and needs no flash: the glasses stay on TMG22. The previous release, C34 + TMG22, is the way back.

C35 is C34 with:
- **Developer › Crash record.** The row was Glasses log, a research page; it keeps its place. When the glasses crash, they save the end of their system log at that moment, the panic text, in a crash slot in their NOR flash. Fetch record, after a confirm, sends the request the RayNeo app uses for glasses logs, once (business 11, PbMsg type 16). The glasses answer with a task id, pack their logs into an archive (`venus_<n>_log.tar.lz4`) that includes the crash record when the slot holds one, and send it over the RayNeo file transfer. Turbo keeps that task's answer and file events from the RayNeo app, copies the archive with its MD5 checked, reads it, keeps only the crash record and deletes its copy.
- **What the page shows.** Whether the glasses hold a record, the crash time by the glasses' clock, Share record, then the fault lines (the fault and its registers, the assert, the reset mode, the faulting task's backtrace) and a Full record row that opens the whole text on its own page. Share sends the whole text as `glasses-crash-record.txt`. A record that does not decode is kept as its raw LZ4 bytes and shared as `glasses-crash-record.lz4`. After a fetch that fails, the status reads Fetch failed with the reason, and the last record stays shown.
- **What a fetch does on the glasses** (read from the 1.0.6.11 firmware, not yet seen on the glasses). They save their whole system log ring to NAND as `syslog.0.lz4`, which stays there until the next export, and delete the older system log files, as every stock log export does: up to about 1 MiB rewritten. A temporary copy of the crash record is written and deleted at the end. The archive itself is never stored; it is built while it is sent. The glasses hold the high CPU clock while they work, pause their usage events, stats and link trace until the transfer ends (at most 10 minutes), and shorten their Bluetooth connection interval while they send. The crash slot is only read. No export clears it, so every fetch brings back the same record until the glasses crash again, and the page then says so.
- **Nothing goes to RayNeo's servers.** The request and the archive go over Bluetooth between the glasses and the RayNeo app's file receiver on the phone. Turbo uploads nothing. The answer and the file events of the fetch's task are taken out before the RayNeo app's Flutter code sees them, so its log and feedback code is never told about the archive (read from the 1.0.21 app; a wire log cannot show this, because it records each event before the gate takes it). The receiver's own copy of the whole archive stays in the app's temporary folder until RayNeo's SDK clears that folder on a later run (exactly when is not established); the page's (i) sheet says so.
- **Guards.** Fetch record is offered only while the RayNeo app is in front and has talked to the glasses in the last two minutes. It is refused for two minutes after the RayNeo app sends its own log request, and while a fetch is open the RayNeo app's log requests are held back. One fetch at a time, never retried by itself. The page waits 90 s for the glasses' answer and 10 minutes for the archive. A fetch that got no answer at all takes the glasses' next answer within 5 minutes as its late one and keeps it from the RayNeo app, unless the RayNeo app sends its own log request first; a busy or failed answer ends the fetch, and the next answer goes to the RayNeo app.
- **Developer › Sensor log** also lists the crash lines the glasses print at boot ("crash marker already reported", "invalid log magic", "Previous crash captured" and three more), at most 20, with their own cap so they never push out the sensor lines.
- **Wire-log builds** record each fetch as `crashRecord.*` native notes: the request, the answer's status, the archive's size, the read's result and counts, and why a fetch ended. The notes never carry the text, the device, the task id or a path. The wire log's own records of the glasses' answer and the file events do carry the task id and the receiver's file path, as they do for every message.

C35 carries C34's two packages, the same TMG22 and stock 1.0.6.11 ZIPs. Its pins differ from C34's only in the release name: they are the `c35` entry of `releases.json` and `firmware-pins-c35.json`, at the tag `app/c35` (the tree's files now hold C39).

| | |
|---|---|
| Phone build | C35: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`) |
| Packages | C34's: TMG22 ZIP SHA-256 `f83c642b12bbd2a24e5fb26c24a253e65b72cd47e2c0d6a8a08225a5b8f6fe4d` (selected at every launch) and stock 1.0.6.11 SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| C35 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 448,306,057 bytes, SHA-256 `8f81a0667dd58977373051d7c2d60392a39b7038e97d3b1f840aa78cc6cce04d` |
| C35 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 448,254,088 bytes, SHA-256 `5a107fbfb688bd368ef138c47bcbe4cf63c5aacfe1738fe47616a0a510d2e946` |
| Build commit | `0ba475c` (both IPAs and the tag `app/c35`) |

### What was checked (C35)

- The release-level gate passed on `0ba475c`, the commit both IPAs are built from (2,387.0 s, every stage, no cache, previews included: 575 shots, 115 screens × 5, the firmware ZIP reproduced byte for byte). The Crash record page is not in the preview matrix, so only the owner's device check shows its layout. Both IPAs carry the TMG22 ZIP `f83c642b…` and stock `5821506f…`, and their addon names release c35 with TMG22 (read from each IPA after packaging). The candidate gate passed on each of the four C35 commits (160 to 165 s each).
- **The reader**, host tests in the `crash-record` group, with no device and no file I/O:
  - XXH32 against published values, and the header checksum bytes of the glasses' two frame headers (`C0` for the crash record, `FB` for the archive).
  - Two frames made by the lz4 tool (v1.9.4) decode to their known text: one with 64 KB linked blocks whose matches reach into the previous block, the crash record's own frame format, and one with block and content checksums and the content size.
  - Refused, not decoded into wrong text: a flipped header, block or content checksum, a cut frame, a missing end mark, bytes after the frame, output past the cap, a dictionary frame, a wrong version and wrong block sizes.
  - The ustar reader checks the magic, the header checksum and each size against the data, refuses absolute names, `..` and links, and skips directories.
  - Synthetic archives in the glasses' layout: a record is found with its time and its fault lines in order, and the lines around them are left out; no record gives No record; of two records the later one wins; a corrupt record is kept raw as unreadable; a broken archive is refused with its reason.
- **The gate** (`glasses-log-gate`): a round opens only after its state is saved and takes only its own task's ACK and file events, for its own device and as the receiver. The RayNeo app's own tasks pass through, also right after a busy or failed answer. A busy or failed answer and a failed transfer reach the page, which ends the round. After a round that got no ACK at all, the device's next ACK within 5 minutes is retired with its files, and that wait lapses after 5 minutes (also across a restart and with the clock set back) or when the RayNeo app sends its own log request. An archive that comes before its ACK is held until the ACK names its task, and the 32 newest tasks stay known across restarts.
- **The sensor log** (`syslog-pull`): the six crash lines are listed in order among the sensor lines, and 500 crash lines do not push out 200 sensor lines.
- **An independent review** (five lenses: the flow and the gate, the reader, the page and its strings, the release record, safety and privacy; each finding checked by two more reviewers). It found that a busy or failed answer let the gate swallow the RayNeo app's next log task, that the (i) sheet said the whole archive was deleted, and that the 64 KB text cell and a Share row below it were unwieldy; these and the smaller findings were fixed before the release gate. Left as they are: the status row still reads as a button to VoiceOver (TIOKit has no read-only row kind yet), and an archive that fails its own check for this fetch's task waits for the 10-minute timeout instead of ending the fetch at once.
- **A real archive, from the emulator** (decomp `emu/c35-logtask`). TMG22 ran the stock log task in the emulator twice: once with the TMG21 crash record copied into the NOR slot, once with the slot empty. The phone's side of the file transfer was played by hand, with the app's 40,960-byte chunk requests. Both times the glasses answered with a 32-hex task id and sent the archive, and its MD5 matched the one they announced. With the record (179,595 bytes), the reader finds `rn_crash_2026.12.04_03.51.26.679.lz4`: 127,242 bytes of text, equal byte for byte to the lz4 tool's decode, with the TMG21 MemManage fault (MMFAR 0x10) first among the fault lines. Its fault lines keep only the faulting task's backtrace; the stacks of the other tasks stay in the full record. With the slot empty (140,852 bytes) it reads No record, and the glasses' boot log has `invalid log magic`. `syslog.0.lz4` stays on the glasses after the export, and the crash record's temporary copy is deleted within about 15 s.
- **Read, not seen on the glasses.** What the request makes the glasses do, and that no export clears the crash slot, was read from the 1.0.6.11 firmware and matches the emulator runs. What the phone does with the archive was read from the 1.0.21 app and its RayneoNet SDK. None of it has run on the glasses or the phone yet.

### Device check (C35)

C35 was installed on the owner's phone on 2026-12-04 by the manager session, over the existing app (wire-log IPA `8f81a066…`); the owner has not checked it on the device yet, and no crash-record fetch has run on the glasses yet. The checklist for the owner follows.

Install the C35 wire-log IPA over the app (never delete the app) and keep Record on (Turbo › Settings › Developer › Wire log) throughout. No flash: the glasses stay on TMG22.

1. **Sensor log first.** Restart the glasses, and within a minute or two open Turbo › Settings › Developer › Sensor log, tap Request sensor log, then Request once. Crash lines from the boot are listed with the sensor lines: `log_data_read` or `crash marker already reported` suggests the slot holds a record, and `invalid log magic` means it holds none. No crash line at all says nothing either way (the log ring is small).
2. **Open the page.** With the glasses connected, open the RayNeo app's home page, then Turbo › Settings › Developer › Crash record. Status reads Not fetched, and Fetch record is available. If it reads "No recent glasses traffic", go back to the RayNeo home page for a moment.
3. **Fetch.** Tap Fetch record and confirm, then keep the RayNeo app in front. The status goes through Asking the glasses, Glasses preparing, Receiving and Reading to Found or No record, within a few minutes. Found is expected if the glasses still hold the record of TMG21's restarts: a MemManage fault with MMFAR 0x10 in the UI task (above). Whether the flash to TMG22 kept that record is not known.
4. **Read and share.** Share record comes first: send it to yourself; it opens as text. The fault lines follow, and Full record opens the whole text.
5. **Fetch again.** The same result, and the status adds "Same record as the last fetch".
6. **Afterwards.** The glasses stay connected and do not restart, the RayNeo app shows no log or feedback prompt, and the teleprompter and the other features work as before.
7. **Send** the wire log and the shared record.

### Way back (C35)

Install the C34 wire-log IPA (C34's table, `3850efa8…`) over the app. No flash: C35 carries C34's TMG22. The record C35 saved stays in the app's folder, and C34 does not read it.

## Earlier release: C34 + TMG22

C35 + TMG22 and the releases after it replace it. C34 is the way back from C35 (no flash: both carry TMG22). The owner installed C34 and flashed TMG22 from it on 2026-12-04, reported that C34 works and that the teleprompter works after the flash, and released the pair the same day. The tags are `app/c34` and `fw/tmg22`, both on the build commit `3774e98`. The released phone build is the wire-log IPA in the table. C34 is the next phone release after C31: C32 and C33 were never released, and TMG21 and the first TMG22 ZIP are superseded (below); none of them is tagged. The previous release, C31 + TMG20, is the way back.

Against C31 + TMG20, the release brings:
- **The phone's new layout:** Home, Glasses and Settings in place of the single Turbo list, with Developer as the last row of Settings; confirms are sheets whose button names the action. Also **CarPlay audio** (Settings › Voice › Pause music) and C32's two phone fixes. All three are described in [C33's section](#superseded-test-build-c33--tmg21-restarts-the-glasses-when-the-teleprompter-has-documents).
- **12 px pixel text on the glasses** (font test 1, Fusion Pixel Font, OFL 1.1): labels, menus, list cards, the dashboard and toasts draw from 12 px pixel tables, and 24 px titles from the same tables at 2×. The teleprompter's document body, 18 px text, and the Chinese error-page and focus-mode texts stay in stock fonts. What uses the tables is in [TMG21 (font test 1)](#tmg21-font-test-1) and in TMG22's limits below.
- **The teleprompter list hold** (below), the phone's safety net for glasses still on TMG21.

TMG22 changes no charge code: the charge limit and its two known limits, the battery readout, the measurement hold and the PIN lock are TMG20's.

**Why C33 is replaced.** On 2026-12-03 the owner flashed TMG21 from C33. While the phone was connected, the glasses restarted about every 24 s. With both teleprompter documents deleted on the phone, TMG21 stayed up (owner, on the device). The cause:
- When the glasses connect, they ask the phone for the teleprompter document list (business 20), and the stock app answers with the list. The phone also pushes changes while connected: a new, imported, edited, opened or pinned document, or a deletion. After every list message the glasses rebuild their list, and when it has at least one entry they warm a glyph cache for it: a 16 ms timer walks each document's title in the 24 px font and its date and preview in the 20 px font, asking for every glyph's bitmap **with no draw buffer**. An empty list starts no timer, which is why deleting every document kept TMG21 up.
- Stock's 20 px and 24 px fonts are FreeType fonts, and FreeType's bitmap callback never touches the buffer. TMG21 put its pixel tables ahead of them with LVGL's stock fmt_txt bitmap callback. That callback's first use of the buffer is a read of its pixel pointer at address 0x10.
- The glasses' MPU covers 0x0–0x1FFFF with two identical regions, and an access that matches two regions is a fault. So the read stops at once with a MemManage fault (MMFAR 0x10) in the UI task: a panic dump, then a restart about 5 s later. Nothing is written.
- The answer to the phone went out before the fault, so the phone saw a normal reply, and the cycle repeated on every reconnect.

**The first TMG22 ZIP was replaced before any install.** It had the fix for the restart, but in the emulator its teleprompter document body drew accented Latin letters, ° and CJK as 12 px pixel glyphs inside full-size text. The body's main font is stock's Chinese punctuation wrapper. It draws six marks (· ‘ ’ “ ” …) itself and sends every other character to the default font it saw when stock made it, and stock makes it on first use, after the pixel tables are in. That ZIP (`60df61ff…`) never left the build machine; `phone_pins.py` refuses it.

C34 is C33 with:
- **TMG22 in place of TMG21** as the wizard's default package. TMG22 gives the pixel tables their own bitmap callback: with no buffer it returns no bitmap, which every caller takes as "nothing drawn"; with a buffer it calls LVGL's fmt_txt callback, as TMG21 did. It also keeps every other stock font from falling back into the tables. At boot, before it installs them, it asks stock for the 20 px and 24 px punctuation wrappers, so they keep stock Roboto, as on TMG20. And when a dashboard board label asks for its bold font, a bold font that took the tables as its fallback gets the stock fallback back. The tables now serve only the 20 px and 24 px default font itself, which the labels use.
- **The teleprompter list hold**, a safety net for glasses still on TMG21 (`ListHold.h`, `ListHoldRules.h`). On each connection the phone reads the glasses' build identity (the same diagnostics read the lock and the charge limit use). Until it has read an identity that is not TMG21's, every teleprompter list message that could give the glasses a list with entries (the full sync that answers their request, and the add, pin and content pushes) is answered "sent" to the stock app but kept on the phone, in order. Once the identity reads as anything else, the kept messages go to the glasses in the order they came, and later ones pass. A new full sync replaces what is kept. An empty full sync, and a deletion while nothing is kept, are sent at once: they leave the glasses' list empty. With TMG21 on the glasses the messages stay kept for the whole connection, and the status line on Home's card says that teleprompter documents are not sent and the glasses firmware needs an update. Nothing else is held: weather, clock, notifications and every other message pass as before.
- Everything else is C33's, unchanged: the new layout, CarPlay audio and C32's two phone fixes ([C33's section](#superseded-test-build-c33--tmg21-restarts-the-glasses-when-the-teleprompter-has-documents)).

**The hold's limits.**
- Glasses that never give a build identity (stock firmware, or a Turbo build without the diagnostics read) never get a teleprompter list with entries from C34: on those glasses the teleprompter shows no documents. C34 is for glasses on TMG22; with stock glasses, use C31.
- The identity is read only while the app is in the foreground and no flash is running. List messages sent while the verdict is unknown wait, at most 64 of them since the newest full sync. When the link drops or other glasses connect, kept messages are dropped, and the stock app sends a full list again when the glasses next ask (every connect).
- The stock app is told every held reply was sent. If the Dart side treats a held list as delivered and waits for something the glasses never answer, the teleprompter page on the phone may look stuck while the verdict is unknown. Not reported; the owner's report does not describe the phone's teleprompter page.
- No timeout releases a held list: a list reaches the glasses only after a Safe verdict.

**TMG22's limits.** The owner decided (2026-12-04) that the reading text below stays on the tables in TMG22, and that the Chinese error-page and focus-mode texts go back to stock fonts, as on TMG20.
- Reading text that asks for the default font directly, as labels do, still uses the tables, as on TMG21: captions and translation, assistant text, notification card bodies, the conversation-assist question and to-do items. A long notification's 12 px text can run past the card's bottom edge and under the close pill (emulator replay), where TMG20 cuts it off with "…". A character the tables lack (Cyrillic, kana, Hangul, rare hanzi, ł ő č) draws at full size inside a 12 px line there.
- On failure paths only (a light or bold font that cannot be made, or Iosevka missing), stock still falls back into the tables.
- A bold font first made for a dashboard numeral, before any board label asks for it, falls back into the tables until a board label asks.

| | |
|---|---|
| Phone build | C34: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`) |
| Packages | TMG22 ZIP `StrixOS-1.0.6.11-TurboIO-TMG22-CANDIDATE-NOT-APPROVED.zip`, 9,707,584 bytes, SHA-256 `f83c642b12bbd2a24e5fb26c24a253e65b72cd47e2c0d6a8a08225a5b8f6fe4d` (selected at every launch), and stock 1.0.6.11 SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| TMG22 `nuttx_ap.bin` | 8,521,288 bytes, SHA-256 `3bb6e68dab4a86a45dd9f585c6f89ab4c8a600bdeff38da897b9561ecdb8f1fd` (TMG21 + 128), 1,078,712 below the 9,600,000-byte limit |
| TMG22 `nuttx_bth.bin` | SHA-256 `8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd`, the same file as in TMG17 to TMG20 |
| Each package | 17 files: 16 payloads and `OtaFileInfo.json`. Against TMG20 only `nuttx_ap.bin` and `OtaFileInfo.json` differ. |
| TMG22 build identity (status `build`) | `97776628c1579f0c3e45051caa2b1fdd04bd901a2d0a70fd93421d3e5e8362a8`, 32 bytes at AP offset 0x7b9946 |
| Toolchain | LLVM/LLD 23.1.6 |
| TMG21 build identity (held by C34) | `513d497d0f9f17279d869197ca9047943193af7afa2a3681b4e6c253b2dc0038` |
| C34 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 448,297,597 bytes, SHA-256 `3850efa812063a4b07c641af367f2b9c04b47f7c201bb7b12b464c536ca799e1` |
| C34 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 448,243,889 bytes, SHA-256 `f718613bd427cc81fa63f1dca608e8f5827d9cf2524871d1f0ccc35318430df3` |
| Build commit | `3774e98` (both IPAs, and the tags `app/c34` and `fw/tmg22`); the tree's firmware build at it equals the pinned ZIP byte for byte |

Its pins are the `c34` entry of `releases.json` and `firmware-pins-c34.json`, at the tag `app/c34` (the tree's files now hold C39). The firmware release label is in [firmware/RELEASE](../firmware/RELEASE). `phone_pins.py` refuses the TMG21 ZIP (`bdcdd08a…`) and the first TMG22 ZIP (`60df61ff…`).

### What was checked (C34 + TMG22)

- The release-level gate passed on `3774e98`, the commit both IPAs are built from (2,510.6 s, every stage, no cache, previews included, the firmware ZIP reproduced byte for byte). Both IPAs carry the TMG22 ZIP `f83c642b…` and stock `5821506f…`, and their addon names release c34 with TMG22 (read from each IPA after packaging). The commit that records the IPAs changes only this file.
- **The cause, in the emulator** (decomp `emu/font-test-1/`, the same harness as C33's emulator step). A two-item teleprompter list shaped like the one in the owner's wire log (the same fields, totals and timestamps; the log's titles and previews are scrubbed, so they were refilled with text of about the same length, CJK in some runs and ASCII in others), injected after `sync_time`. TMG21 faults on the prewarm's first tick, with ASCII titles and with CJK titles, from the menu, from Recorder and from home: `PANIC!!! Memory Management Fault`, CFSR 0x82, MMFAR 0x10, in the UI task at the fmt_txt callback (PC 0x105745ee, r2 = 0), then the board reset sequence. TMG21 with the same session but no list does not fault, and TMG20 with the list does not fault. The four weather and clock frames of the same session, injected alone, fault on neither.
- **The MPU rule** was read twice, independently: the boot MPU table at 0x101968a8 has two byte-identical regions over 0x0–0x1FFFF (RW, execute-never), nothing at run time changes either, and under the Armv8-M MPU an access that two regions match is a MemManage fault. So the read at 0x10 faults before anything is written.
- **TMG22's fix.** The font module's host test runs the new callback against stubbed stock: with no buffer it returns NULL and calls nothing, for Latin and CJK and for both sizes; with a buffer it calls the built-in fmt_txt callback with the same three arguments and returns its result. The bytes in the built AP (0x10948392) are `cbz r2` → return 0, else the built-in font's callback read at call time.
- **TMG22's fallback fix** (static census of every fallback edge into the 20 px and 24 px default fonts on stock 1.0.6.11: three lanes, two verifiers each, two designs and a critic that ran the tree's own call-site checks; decomp `si/recovery-tmg21/fallback-census/`). Outside allocation and font-load failures, only two stock fonts took the tables: the punctuation wrapper of each size (the teleprompter body, and the Chinese error-page and focus-mode texts) and the bold clone of each size (bold board labels). The two calls inside the font manager where the wrapper and the bold clone take their fallback fail the rebase tool's call-site window, so the wrapper is made before the tables go in, and the bold clone is repaired at the board label's font request, the one new call site (0x106b95aa), which passes every check. The host test covers the wrapper request (once per size, while the node holds the stock font; no wrapper keeps that size stock) and the board request (its arguments passed through, a fallback into the tables changed to the stock value, anything else left alone); four code mutations each fail it. In the built AP the board site branches to the new function, the shim asks for kind 2 at 20 and 24, and the stock wrapper code is unchanged. Not changed: the teleprompter's Latin getter falls back to the default font when Iosevka is missing (a failure path only); the rebase tool cannot carry that callee.
- **TMG22's build.** A plain build and a `--repin` build of the tree give the same ZIP, byte for byte (`f83c642b…`). The rebase table was regenerated with the new symbol and call site (176 link.ld rows, 37 edits, nothing rejected). `phone_pins.py` refuses TMG21 and the first TMG22 (`SUPERSEDED_ZIPS`), and the phone pins, the flash fixture (manifest `cbb4fee0…`, `nuttx_ap.bin` 8,521,288 bytes in 167 slices, 16,130,642 slice bytes) and the flash tests follow the TMG22 ZIP.
- **Why NULL is the right answer** (static, each claim read twice; decomp `si/recovery-tmg21/`): the prewarm uses the bitmap call only to warm FreeType's glyph cache, and it never reads the result except to decide whether to release it. What the list shows comes from a preview-text cache the same timer fills, and that does not depend on the bitmap. Our tables keep no glyph cache, so there is nothing to warm; decoding into a scratch buffer would be wasted, and a dummy pointer would be unsafe for a caller that reads it. The only other caller that passes no buffer, the Chinese font preloader, also handles NULL. No other code on the teleprompter path passes no buffer or reads FreeType-only fields of these fonts (scans and their gaps in the notes).
- **The hold.** Host tests (`tests/ListHoldTests.m`, test group `list-hold`) build the list messages the way the stock app does in the owner's wire log and check: every list type with entries is held when nothing is kept, except a deletion; untitled documents are held; empty lists, other business-20 sends (the state sync on connect), weather and clock, other businesses and malformed payloads pass; a ten-message session keeps the right messages in the right order (a full sync replaces, an empty one clears and passes, a deletion with nothing kept passes); every truncation of a real packet is refused or still read whole; malformed build identities count as unknown. Five planted mistakes in the rules each fail the tests. The intercept sits after the flash guard on the stock bridge call, so it sees every list message whatever sends it.
- **Gates.** Candidate level, no cache, on each commit: c34(2) `87bd366` passed (173.0 s); tmg22(1) `9387c2c` failed one flash test that still expected TMG21's name and slice bytes, fixed in tmg22(2) `e1be763` (passed, 170.8 s); c34(3) `96bf5aa` passed (169.7 s); tmg22(3) `d9c1b5c` failed the phone pins test, whose hand-written list of superseded ZIPs lacked the first TMG22, fixed in tmg22(4) `d8d766c` (passed, 166.0 s). A release-level dry run on `96bf5aa` (the first TMG22) passed in 2,344 s, previews and fw-reproduce included.
- **The pixel text on the glasses** (the owner's observation on TMG21, 2026-12-03, before the restarts were traced): it looks clean, with no junk rows, no garbage in titles and no pauses. So the risks the emulator could not rule out for drawing 1 bpp tables through the glasses' GPU path (stray last rows, stale pixels in large glyphs) are not seen on the hardware.
- **Not verified:**
  - on the phone and the glasses, anything beyond the owner's report (device check, below): the hold's timing against a real connect, whether answering "sent" for a kept list upsets the RayNeo app's teleprompter page, and the rest of the checklist;
  - a real file transfer: in the emulator the document body is handed to the glasses' receive callback directly (emulator step);
  - the first-draw cost on the glasses' real clock; the emulator times are relative only.

### Emulator step (TMG22)

Two TMG22 APs ran against TMG20's in the same harness (decomp `emu/font-test-1/`): the first build (`ebe9fe7b…`, runs `tmg22-*`), whose document body showed the fallback fault, and the final one (`3bb6e68d…`, runs `tmg22b-*`). Read-only hooks count calls to our bitmap callback (0x1094834e on the first, 0x10948392 on the final), to the stock fmt_txt callback (0x105745dc), with and without a buffer, and the prewarm timer's ticks (0x106c84c0). The emulator's low-memory model is unchanged.

- **The input that faults TMG21**, with the CJK list and with the ASCII list: no fault, panic or reset on either TMG22 (0 MemManage, 0 HardFault and 0 forced panics in the ring; no CPU sample in a fault handler). On the final TMG22 the prewarm ran to the end, 47 ticks, in each run. Its 364 bitmap requests with no buffer reached our callback and returned NULL; the stock fmt_txt callback saw 0 calls with no buffer, and 119 and 111 with one (the normal draws, through our callback). A memory dump in the same runs shows the pair in place: on each size, pair[0] falls back to pair[1], and pair[1] to the stock Roboto font, which is also the fallback of that size's punctuation wrapper.
- **Low memory.** The emulator's MPU faults on any access to 0x0–0x1FFFF, as the TMG21 runs show, so a run with no fault made no access there. There is no per-access watch: a watchpoint stops this emulator.
- **Soak, 260 s**, the same session (`sync_time`, the CJK list, the four weather and clock frames), menu open: no fault on the final TMG22, the first one or TMG20. The LVGL heap climbs the same way on all three from 40 s to 120 s (the board and its cards filling in), then stays flat to 255 s apart from two identical steps of about 2.5 KB. At 255 s the final TMG22 uses 9,988,652 bytes, 25,052 below TMG20 and 280 below the first TMG22. On the first TMG22 and TMG20 the screen is static after about 60 s (only the minute updates flush: 123 and 125 flushes in the first 20 s window, 46 and 47 in the next), so neither has a redraw loop; the prewarm took 48 ticks (0.9 s) against 70 (1.3 s).
- **The teleprompter.** The same script on TMG22 and TMG20, in English and in Chinese (runs `*-en-cap-tele3`, `*-zh-cap-tele3`). A two-document list from the phone (an ASCII and a CJK title) opens from the menu and shows both cards; the knob moves between them; a crown press on a document asks the phone for it. The emulator cannot run the file transfer, so the phone's reply and the body (3,260 bytes of Latin, Latin-1, ° and CJK) are handed to the glasses' file-receive callback directly. The document shows, the knob pages it forward and back, a crown long press returns home, and the list opens again from the glasses' cache. Every step is reached on every image, with no fault; the stock fmt_txt callback never sees a call with no buffer.
  - **The look, final TMG22:** the document pages are pixel-identical to TMG20's, in English and in Chinese (whole 540×280 frames, header included): é, ü, ã, ñ, ç, ° and CJK at full size. The list cards, the second card, home and the list on reopening are pixel-identical to the first TMG22's: the list's title, date and preview are our 12 px pixel text, as designed. In RAM after boot, the 20 px and 24 px punctuation wrappers already exist, with the stock Roboto font as their fallback and Roboto's line metrics (23/5 and 28/6), read at 30 s and 70 s.
  - **The look, first TMG22:** Iosevka has no é, ü, ã, ñ, ç or °, so those fell back through the wrapper to our 12 px table and showed as small raised pixel glyphs inside 20 px words, and the body's CJK was 12 px pixel text (sheets in the decomp notes).
  - **A Chinese document** (tele4: 2,480 bytes, mostly CJK, with the six marks, digits and a few Latin words). On the final TMG22 the document is pixel-identical to TMG20's on page 1 and after three knob steps, in Chinese and in English. On the first TMG22 the hanzi and marks were tiny 12 px glyphs between full-size Iosevka digits, and the quotes and · sat at the wrong height.
  - First draw, first TMG22 against TMG20 (English; Chinese in brackets): the list snapshot took 13–14 ms against 21–22 (12–18 against 18–25), the document's prepare 34 ms against 40 (29 against 30), and receive-to-shown 144 ms against 152 (139 against 146). The prewarm ran 43 ticks (0.76 s) against 62 and 63 (1.1–1.2 s). Our callback answered all 333 of its no-buffer calls with NULL. On the final TMG22 the prewarm ran 42 and 43 ticks, and the stock fmt_txt callback saw 3,128 and 2,407 calls with a buffer (English, Chinese).
  - Not reached: the phone's own file transfer, starting playback (it needs the phone's start handshake, and in smart mode the microphone), and the reading-position sync back to the phone.
- **Labels.** The label scenario (home and board, the menu with all 14 entries, the Navigation hint, My Apps, the Live Captions toast in its phases, the error page, idle and wake), final TMG22 against the first, frame by frame: in English 49 of 50 frames are identical, in Chinese 47 of 50. The other differences: one toast frame per language differs only in a 28×28 box, the spinner's animation phase at the capture moment. The Chinese error page's body line ("出现未知错误，请稍后重试。") was small pixel text on the first TMG22 and is now pixel-identical to TMG20's: it uses the same punctuation wrapper as the teleprompter body, so it is stock again. The English error page, the toasts' text, the menu and the rest stay pixel text.
- **A replay of the owner's phone session** ([firmware/README.md](../firmware/README.md#emulator-replay-required-for-font-firmware); decomp `emu/replay/`). All seven variants (ASCII, Latin-1, °, CJK, emoji, empty and 4 KB strings) on the final TMG22, on the first one and on TMG20 as the control: 138 messages injected per run (the 3 business-16 messages are skipped; see the replay's limits). No run has a fault, panic, assert or reset. Every handled-message count equals the control's: 67 launcher messages, 6 weather and 6 clock frames, 167 to-do and schedule lines (302 with 4 KB strings), 3 teleprompter full syncs, the notification card added. Every image drops the virtual phone's link at about 56 s (no ANCS server in the emulator), after which 4 teleprompter state messages arrive stale on all of them. The LVGL heap is flat at the end of every run and 16.6–24.6 KB below the control's. The notification card draws on every image, and the final TMG22's card frames are identical to the first one's: its text is 12 px pixel text, and with 4 KB strings it runs past the card's bottom edge (the limit above). Emoji draw as boxes on every image, TMG20 included.

### Device check (C34 + TMG22)

**Run by the owner on 2026-12-04.** The owner installed the C34 wire-log IPA (`3850efa8…`) over the app, flashed TMG22 from C34, and reported: "C34 worked, after fw flash teleprompter work". That is the whole report: C34 worked, and after the firmware flash the teleprompter worked. It does not say which steps below were run or with which documents, and it does not mention playback, the phone's sync, the bold board labels, notifications, Live Captions, navigation, the car, the Battery page or the lock; none of those is checked on TMG22. The owner released the pair the same day.

The checklist the owner was given follows. The steps the report does not cover stay open.

Install the C34 wire-log IPA (table above, `3850efa8…`) over the app (never delete the app) and keep Record on (Turbo › Settings › Developer › Wire log) throughout. If the glasses restart, hang or show a blank teleprompter page at any step, stop, take the way back and send the wire log.

**A. The teleprompter with documents (first, before anything else).** Keep at least two documents in the RayNeo app's teleprompter, one of them in Chinese if you have one.

1. **Before the flash, glasses still on TMG21.** Connect. The glasses must stay up for at least two minutes: the hold is what keeps them up. The status line on Home's card says that teleprompter documents are not sent. The wire log shows `list.hold` lines with verdict `tmg21` and `hold`, and no `release`. Then, still connected, edit one document on the phone and add a short new one: the glasses stay up (the hold keeps these pushes too). If the glasses restart at any point here, stop: the hold failed; flash nothing and send the wire log.
2. **Flash TMG22 from C34** as in [OTA.md](OTA.md) at the tag `app/c34`, with TMG22 in place of TMG20 and C34 in place of C31. Same wizard, same checks; record the flash. (If the glasses are on TMG20, the hold releases at once; flash TMG22 the same way.)
3. **After the flash.** Turbo › Settings › Developer › Glasses runtime, row "Firmware and build", shows the TMG22 identity (`97776628…`) under `TMG6`. The wire log shows verdict `safe`, then `release` for each kept chunk. The notice is gone.
4. **Stay connected for five minutes** with the documents in place: no restart, no slowdown. Disconnect and reconnect twice (Bluetooth off and on, on the iPhone): no restart.
5. **Open the teleprompter on the glasses.** The list shows both documents, each with its title, date and preview, all in 12 px pixel text (titles at 2×).
6. **Open a document.** Its text appears, the first time and again after going back. Scroll to the end with the knob or the phone, then go back to the list, then out to the menu. Expected from the emulator: the body looks exactly as on TMG20, accented letters, ° and Chinese included, all at full size; only the page header and the list are pixel text.
7. **Change documents on the phone with the glasses connected:** add one, edit it, open it in the phone's preview, pin and unpin it, then delete one. After each, the list on the glasses follows, with no restart.
8. **Delete every document:** the list is empty, no restart. Add one back.

**B. The rest of TMG22, as C33's part C** (TMG22 is TMG21 plus the fix, so the same checks apply): legibility of the 12 px pixel text and the 24 px titles at 2×, the Latin details (`Don’t`, é and ü, the clock colon), a notification card (known limit from the emulator: a long notification's 12 px text can run past the card's bottom edge and under the close pill, where TMG20 cuts it off with "…"), a dashboard bold label with Chinese text (full-size hanzi, as on TMG20), Live Captions and the menu, and TMG20's features: status, Battery (charge limit, readout pages) and the PIN lock.

**C. The new layout and CarPlay audio**, if C33's parts A and B were not run yet: C33's checklist applies to C34 unchanged.

### Way back (C34 + TMG22)

- **C31 + TMG20, the previous release** (tags `app/c31` and `fw/tmg20`). Install the C31 wire-log IPA (C31's table, `423a9aea…`) over the app, then flash TMG20 from C31 as in [OTA.md](OTA.md) at the tag `app/c34` (at `app/c31` the file still describes C28 + TMG19). C34 cannot flash TMG20: it carries only TMG22 and stock. C31 should read TMG22 glasses as it reads TMG20, because TMG22 keeps TMG20's status format and capability bits (read from the code, not tested). Not tested: flashing from C31 while the glasses run TMG22, as for the earlier way-back pairs. Cost: the new layout, CarPlay audio and the pixel text are gone.
- **Stock Strix OS 1.0.6.11, from C34.** Pick it in the wizard. Stock gives no build identity, so C34 then keeps the teleprompter list from the glasses (the hold's limits, above); with stock glasses, install C31 as well. Cost: the Turbo glasses features and the lock are gone until you flash TMG22 again.
- Never TMG21 or the first TMG22 ZIP: `phone_pins.py` refuses both.

### Firmware notes (C34 + TMG22)

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### TMG22

TMG22 is released with C34 (tags `fw/tmg22` and `app/c34`), and C35 (tag `app/c35`) carries it unchanged. It is TMG20 with 12 px pixel text on the glasses (font test 1) and the two fixes made after TMG21 restarted the owner's glasses. The owner installed C34, flashed TMG22 from it on 2026-12-04 and reported that C34 works and that the teleprompter works after the flash; nothing more was reported ([RELEASE.md](#device-check-c34--tmg22)). The release record, with every hash and what was checked, is there too. The previous release, C31 + TMG20 (`fw/tmg20`), is the way back. TMG22 and TMG23 change no charge code, so TMG20's two known limits are still in them; TMG24 fixes the first and narrows the second.

| | |
| --- | --- |
| Phone build | C35 (release `c35` in `ios-addon/releases.json` at the tag `app/c35`); first released with C34 (tag `app/c34`) |
| ZIP SHA-256 | `f83c642b12bbd2a24e5fb26c24a253e65b72cd47e2c0d6a8a08225a5b8f6fe4d` (9,707,584 bytes) |
| `nuttx_ap.bin` | 8,521,288 bytes, 358,784 more than TMG20; 1,078,712 below the 9,600,000-byte limit |
| Pinned copy | `$TURBO_INPUTS/tmg22/` |

The ZIP keeps its pinned file name, `StrixOS-1.0.6.11-TurboIO-TMG22-CANDIDATE-NOT-APPROVED.zip`, `CANDIDATE-NOT-APPROVED` included. The stock base is Strix OS 1.0.6.11 (`stockBase` in [`build-inputs.json`](../firmware/build-inputs.json)). Two payloads differ from stock: the launcher image `nuttx_ap.bin` and the Bluetooth core's image `nuttx_bth.bin`; against TMG20 only `nuttx_ap.bin` changed. The lock design is in [docs/lock-design.md](../docs/lock-design.md), the battery readout, the charge hold and the charge limit in [docs/battery-design.md](../docs/battery-design.md). A font firmware also needs the [emulator replay](../firmware/README.md#emulator-replay-required-for-font-firmware). TMG20 is rebuilt from its tag ([Reproduce an earlier release](../firmware/README.md#reproduce-an-earlier-release)).

TMG22 is TMG20 (the PIN lock, its PIN screen, the Do Not Disturb fix, the read-only battery readout, the charge-control registers, the measurement-only charge hold and the charge limit) plus the pixel text. TMG21 and the first TMG22 ZIP were superseded and are not tagged. TMG13 (the lock alone) and TMG14 (the lock with head motion) were device candidates on the way to TMG15, and TMG16 was built but never flashed. None of the three is tagged.

#### What TMG22 adds

TMG21 put 12 px pixel tables (Fusion Pixel Font, OFL 1.1) ahead of Roboto on the 20 px default-chain font, and the same tables doubled on the 24 px one. TMG22 is TMG21 with two fixes.

**Never flash TMG21** (`bdcdd08a…`; `phone_pins.py` refuses it). On the owner's glasses it restarted every 24 s while the phone was connected and had teleprompter documents. When the phone answers the glasses' teleprompter list request with a list that has entries, stock warms a glyph cache for the list's titles: it asks the 20 px and 24 px fonts for each glyph's bitmap with no draw buffer. FreeType's callback ignores the missing buffer. TMG21's tables used the stock fmt_txt callback, which writes the glyph into the buffer, so it read the word at address 16 and the MPU stopped it with a MemManage fault, then a panic and a restart. The emulator shows the fault on TMG21 with the same list and none on TMG20. TMG22 gives the tables their own bitmap callback, which returns no bitmap when it gets no buffer and otherwise calls the stock one.

**Never flash the first TMG22 ZIP** (`60df61ff…`; `phone_pins.py` refuses it). It was built and superseded before any install. In the emulator its teleprompter document body drew accented letters, the degree sign and CJK at 12 px from the tables, inside full-size text. The body's main font is stock's Chinese punctuation wrapper: it draws six marks (· ‘ ’ “ ” …) and sends everything else to the default font it saw when it was made, and stock makes it on first use, after the tables are in. TMG22 asks for the 20 px and 24 px wrappers at boot, before it installs the tables, so they keep stock Roboto as on TMG20. It also gives a bold clone that took the tables as its fallback (a dashboard board label's bold font) the stock fallback back ('Call site font_board_bold'). So the tables serve only a direct request for the 20 px or 24 px default font: labels, list cards, menus, the dashboard, toasts and English error pages. The Chinese error-page text shares the wrapper, so it is stock again, as on TMG20. Reading text that asks for the default font directly (captions and translation, assistant text, notification bodies) still uses the tables.

The module is `src/font-v1`. Its tables are generated by `tools/font_tables.py` from the Fusion Pixel release ZIP under `$TURBO_INPUTS/fonts/` (`--check` compares, `tests/font_tables_test.py` decodes every glyph back to the font file). It has two hooks: the glyph preloader start's one call of its state reset ('Call site font_preload'), which runs once per boot at the end of the font manager's init, and the dashboard board label's font request ('Call site font_board_bold').

## Earlier release: C31 + TMG20

Released with the tags `app/c31` and `fw/tmg20`. C34 + TMG22 replaced it, and it was the way back from C34 + TMG22. Its record stays here because TMG22 carries TMG20's charge code unchanged. The owner tested the pair on the glasses on the night of 2026-12-02 and accepted it on 2026-12-03 ("we can call it working at this state"). C31 was the next phone release after C28: C29 and C30 were never released (below). Its own way back was C28 + TMG19 (tags `app/c28` and `fw/tmg19`; [Earlier releases](#earlier-releases)).

TMG20 adds an automatic charge limit to the glasses, and C31 sets it from the Battery page. It is off until the owner chooses a level. The design is in [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31).

C31 is C30 with one fix. On iOS 26, an iPhone action sheet opens as a popover at its anchor. C30 anchored the "Stop charging at" list near the top of the page, so with the page scrolled down to that row the list opened above the screen and no level could be chosen. C31 anchors it to the row. Everything else in this section came with C30.

The glasses charge only from the TypeC charging clip or the charging case; there is no plain USB cable (owner, 2026-12-03). Older notes that say "cable" mean the clip.

TMG20 sets a new capability bit (14). Phones older than C30 reject every TMG20 status sample, so **C29 and older must not be used with TMG20**: install C31 first, then flash TMG20 from it. C31 reads TMG19 and TMG18 glasses correctly (6 or 4 pages, no limit).

- **Charge limit.** "Stop charging at" 60 to 95 % in steps of 5, or 100 % (off, the default). Each side stops charging when it shows that level, and charges again once it shows less than the level minus 5 (at 80: from 74 %), on the clip or in the case. It works like the TMG19 hold: the glasses skip their own charge keep-alive, so the battery chip blocks charging. Nothing is written to the chips, and the setting lives in the glasses' RAM only: a restart turns it off until the phone sends it again. Once a level is chosen, the phone sends it on every connect while the app is open, and again whenever the glasses answer with another setting. "Charge to full this time" lifts it until the charger stops powering the glasses for more than 1.5 s (taking them off the clip or out of the case, or the case switching off).
- **Tell the charger it is full while held.** Off by default. When on and both sides are held, the glasses answer 100 % when the charger asks for their level. A charging case running on its own battery with the lid closed then stops powering them, and they run from their own batteries; with the lid open or the case on USB it keeps powering them. The clip never asked during the device check, so on the clip the switch changes nothing. What the case does with it was not tested. While the charger is told 100, the glasses' own syslog line "Batt: %d%%" and the 0x502 trace record on that reply show 100, not the real level.
- **Charger row.** When the charger last asked the glasses for their level and what they answered, and, while a level is set, the charger type (none, USB, or case or clip; stock cannot tell the case from the clip). On the clip it reads USB for the first sample or two after plug-in, then case or clip.
- **Readout page 7.** The chip's stored charge-step configuration: nChgCfg0, nStepCurr, nStepVolt, nIChgCfg1, nVChgCfg2, nIChgCfg2, nChgCfg1, nRSense. Read only; TMG19 glasses keep 6 pages.
- **Battery log.** Fixes C29's samples falling to 4 pages after a few minutes (the phone's capability bits went stale after 300 s): the phone keeps the bits of the connected glasses, a sample asks for the start line's page count, and a short sample is written as "partial" with a note. On TMG20 each sample also carries the limit's status.
- **Build.** The firmware is built with LLVM/LLD 23.1.6 (see the firmware README); TMG19 and older were built with 23.1.5.

| | |
|---|---|
| Phone build | C31: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`; Info.plist `TIOHostProfile` `ios1021`) |
| Packages | TMG20 ZIP `StrixOS-1.0.6.11-TurboIO-TMG20-CANDIDATE-NOT-APPROVED.zip` (the pinned name keeps `CANDIDATE-NOT-APPROVED`), 9,566,948 bytes, SHA-256 `b014bcc37968a371f1837564d2ec21408258f0ed5f6e2327921b0d0d9500db2b` (selected at every launch), and stock 1.0.6.11 SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| TMG20 build identity (status `build`) | `43da81aa54696471c47c193c73371daf9fcb74b5ce5ead8d3107fd90dbf20771`, 32 bytes at AP offset 0x7b9846 |
| C31 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 447,928,784 bytes, SHA-256 `423a9aead4595c4afbf6c045cd1f16fc0c8980e6e08b33706962e6e796bb2fb6` |
| C31 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 447,881,216 bytes, SHA-256 `c28adfe5ab98de667333976858205d5b10569ff60e093d1c21a505c15f45c7f6` |
| Build commit | `7a40d45` (both IPAs) |

The released phone build is the wire-log IPA in the table; the owner installed it on 2026-12-03, and the glasses kept the TMG20 that C30 had flashed. The device check ran on an earlier C31 build: IPA SHA-256 `bb4f36e5231123755edfdddde24f1cf318e58c7960039dd18578b9c5b0b66f9a` (wire log, 447,928,831 bytes), built from `0da750b`, the picker fix. Its release configuration was still named `c30`. `7a40d45` renames the configuration to `c31`. That changes the addon's release marker ("ota release=c31") and nothing else that goes into an IPA.

The pins are in the `c31` entry of `releases.json` and in `firmware-pins-c31.json` at the tag `app/c31` (the tree's files now hold C39). The firmware release label is in [firmware/RELEASE](../firmware/RELEASE). The first TMG20 candidate (ZIP `e39148d4…`, built from `2b213c2`) was superseded after the independent firmware and phone reviews of 2026-12-02 (decomp `batt/LIMIT-BUILD-REVIEW-FW.md`, `batt/LIMIT-BUILD-REVIEW-PHONE-TOOLING.md`); it was never installed.

### What was checked (C31 + TMG20)

- Two builds of the tree give the same TMG20 ZIP, byte for byte (`firmware/build-inputs.json`, toolchain 23.1.6).
- The full gate with previews passed on `d2279c4`, C30's build commit (2,346 s, every stage, no step skipped). The previews show the limit section in English and Chinese.
- The candidate-level gate (every check, no cache, no previews or release-only firmware stages) passed on `0da750b`, the picker fix (157 s), and on `7a40d45`, the rename (163 s).
- The picker fix in the iOS 26.5 simulator, with the real Battery page and canned TMG20 glasses:
  - Before the fix, with the page scrolled to the row, the list was presented with its frame at y = −1404 on an 874 pt screen.
  - After it, the list opens just above the row, with every choice reachable.
- Host tests run the shipped decision code against stubbed stock: thresholds of every target against the display formula, hysteresis, each side on its own, insertion, full charge once, the charger type deciding nothing, Config2 at every read, failed and out-of-range reads, the VCell floor judged at each read (plugged in at 30 % / 3.70 V and charged through the target to a hold), a work-queue simulation with 1.0 s and 1.2 s failed reads (4 to 5 reads in 121 s on the failing chip, the healthy side held in at least 95 % of its calls, a manual hold that survived one failed read in that run; see the known limits for the cases it does not cover), clock and wrap, the manual hold together with the limit, the report byte and its record, QUERY, the gate and UNSAFE. Each half of the read back-off fix and the old floor are mutation-checked.
- On the phone: the setting chosen or not and what is sent (a QUERY until a level is chosen), when a reply calls for sending it again, the request queue (in order, none dropped), the limit's own failure texts, the report switch, 7 pages, the charger row's values, the log's limit status, and the C29 4-page samples. The shared status-sample decoder reads TMG19 and TMG18 samples with their own bits.
- The rebase table gains the battery-level getter and the Batt Report call site. Both rebase tools check the call site from the two stock images and refuse eight mutations of it, each by the check named for it (a retargeted new BL and a doubled old window by that check alone). The site is an instruction start in both images. `rebase_derive --propose` reproduces the committed table byte for byte, and without the call site writes the same table less its row.
- The read-only audit: no gauge write path bound, 53 registers, every limit read through the one counting wrapper with the three registers only, the one driver edit is the TMG19 keep-alive trampoline, and the one report edit is the BL at the Batt Report. The hook image test decodes both sites in the built image.
- The independent firmware review of 2b213c2 found F1 (the floor) and F2 (the back-off); its re-check of 299232e closed both, reproduced the ZIP `b014bcc3…`, and found the two known limits below (decomp `batt/LIMIT-BUILD-REVIEW-FW.md`). The phone and tooling review's findings are fixed in c30(5) and tmg20(9) (`batt/LIMIT-BUILD-REVIEW-PHONE-TOOLING.md`).

### Device check (C31 + TMG20)

**Run by the owner from 2026-12-02 23:46 to 2026-12-03 01:09 (phone time), on the charging clip.** The C31 picker-fix build (`bb4f36e5…`) was installed, TMG20 was on the glasses, and Record was on throughout. The values below are from the owner's battery log of that run (978 samples about 5 s apart), read by the developer sessions, not transcribed from screenshots.

- **Choosing a level.** C31's list opened at the row, and the owner chose 80 %.
- **Stop at 80, report off.**
  - Armed at 23:46:34, with the glasses off the clip at 66 % (left) and 67 % (right).
  - On the clip, the charger type read USB for one sample (the start-up request of 72 mA), then case or clip. Both sides charged at 240 mA, then at 120 mA from 23:47:37.
  - The right side was held at 23:52:23 and the left at 23:52:59, both at chip level 75.9 %. The glasses show that as 80 %: the stop threshold for 80 is 75.8 %.
- **Holding.**
  - Both sides held for about 19 minutes in all. The longest unbroken stretch was about 14 minutes, until the restart below.
  - While held:
    - ChargingCurrent request 0;
    - Current within −3.6 to +3.1 mA, except one reading of −9.0 mA on the left at 23:57:49 (AvgCurrent −0.5 mA);
    - the level flat;
    - temperature falling from about 33 °C to about 25.5 °C.
  - ProtStatus read 0x0080 while held, as it did before plug-in, and 0x0000 while charging. Bit 7 is BlockChg ("Blocks charging from either communication timeout or absence of recurring Status.AllowChgB = 0 command", MAX17335 datasheet, Table 57).
- **The report switch on the clip.** Switched on at 00:05:34 and left on to the end, 63 minutes. The clip never asked for the level (the log's `charger_asked_s` stayed empty), so on the clip the switch changes nothing.
- **Restart with the clip on.**
  - The glasses did not answer from 00:06:31 to 00:06:46.
  - The first sample after that (00:06:50.07) showed the limit off, with charging still blocked (ProtStatus 0x0080) and Current about 0.
  - The phone sent the limit again 0.2 s after that sample, and the next sample (00:06:55) showed both sides held.
  - Two held samples (00:06:55 and 00:07:00), taken while the charger type still read USB, showed a ChargingCurrent request of 72 mA; from 00:07:05 it was 0. Current stayed about 0 throughout.
- **Off the clip and back at 80 %.** Off at 00:11:40, back on at 00:12:06: both sides held again at once, and nothing charged.
- **Charge to full this time**, tapped at 00:13:08.
  - Both sides were charging at 120 mA within 10 s.
  - The right side reached 100 % at 00:43:38 and the left at 00:44:44. From then ProtStatus read 0x2000: bit 13 is the chip's Full flag ("Full Detection (Not a fault, but CHG FET is opened when Full is detected)", MAX17335 datasheet, Table 57).
  - By 01:08 the level had sagged to 98.5 % with no top-up. The datasheet's nFullCfg text keeps Full set until VCell drops below the charge restart threshold while discharging, so this is the chip's own behaviour (read from the datasheet, not tested further).
  - Off the clip at 01:08:59 and back on: the limit was back within 15 s, and both sides were held at 98.5 %.
- **Not run, by the owner's decision:**
  - the hold of an hour or more;
  - resuming from 74 % or less;
  - plugging in at 30 % or less (so the voltage floor was not exercised);
  - both case steps, so what the case does with the report switch on is unknown;
  - switching the limit off again.
- No side alternated between held and "voltage too low to hold" (the first known limit below). The glasses did not crash or restart on their own.

### Known limits (C31 + TMG20)

Both charge less than the limit asks, never more than stock. The owner agreed on 2026-12-02 to ship TMG20 with both as known limits; both are fixed in the next firmware revision. The details are in [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31).

- **The voltage floor has no hysteresis.** A side at the limit whose cell reads 3.85 V or more while charging and less once held switches between held and charging at each 5 s read. It then charges past the limit at about half rate, up to full at most. In the log, that side's `limit.held_left` (or `held_right`) alternates between samples, with `left_why` (or `right_why`) `low_vcell` ("voltage too low to hold") in between. This needs a cell resting under 3.85 V at 56.6 % chip level or more; the owner's C29 log shows 4.09 to 4.13 V at about 67 %. Planned fix: no new hold after a floor release until VCell reads 3.95 V or more, or the next insertion.
- **A failing gauge can upset the other side.** When one side's gauge reads fail (about 1 s each), the other side can see a gap of more than 1.5 s and start a new run. If it was within 5 points of the limit it tops up to the limit, and a manual hold or a started "Charge to full this time" ends. This happens only with a gauge whose reads fail. Planned fix: move both sides' last-call ticks after any read.
- **The work-queue stack margin is unknown.** The hook's path is about 40 bytes deeper than stock's (168 against 128 bytes, confirmed by the re-check). No device reading of the 4 KiB stack exists. No crash was seen during the device check.
- **Untested:** holds longer than about 14 minutes at a stretch, the case (with or without the report switch), plug-in at a low level, and resuming from below the limit minus 5.

### Way back (C31 + TMG20)

- The limit alone: choose 100 % (off). A glasses restart also turns it off, but only until C31 sends it again: with a level chosen, that happens on the next connect while the app is open.
- Phone and firmware: C31 cannot flash TMG19 (it carries only TMG20 and stock 1.0.6.11). Install C28 (tag `app/c28`) over the app, then flash TMG19 from it straight away, as in [OTA.md](OTA.md) at the tag `app/c31` (at `app/c28` the file still describes C27 + TMG18). Until TMG19 is on the glasses, C28 rejects TMG20's status samples: its Battery page reads 4 pages, and the lock, carousel and knob detent see unknown glasses. Not tested: flashing from C28 while the glasses run TMG20 (as for the earlier way-back pairs).
- **Stock Strix OS 1.0.6.11, from C31.** Pick it in the wizard.

### Firmware notes (C31 + TMG20)

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

#### What TMG20 adds

TMG20 adds an automatic charge limit, off until the owner chooses a level on the phone. Each side stops charging at the chosen level (60 to 95 %) by the same skipped keep-alive as the hold, on the clip or in the case, and charges again once it shows less than the level minus 5. It writes nothing to the chips and keeps the setting in RAM only. One more patch site: the BL at the charger link's Batt Report. If the phone asks for it, the glasses answer 100 % while both sides are held, so a charging case on its own battery with the lid closed stops powering them; the clip never asked in the device check. TMG20 sets capability bit 14, which phones older than C30 reject: install C31 before flashing TMG20. The readout gains a seventh page with the chip's charge-step configuration. The design is in [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31).

## Superseded test build: C33 + TMG21 (restarts the glasses when the teleprompter has documents)

**Superseded by C34 (above); neither C33 nor TMG21 is tagged. Never flash TMG21** (`bdcdd08a…`; `phone_pins.py` refuses it). The owner installed C33 and flashed TMG21 on 2026-12-03. While the phone was connected and the RayNeo app's teleprompter had documents, TMG21 restarted the glasses about every 24 s; C34's section has the cause. C33's phone code is in C34 unchanged. Below is C33's record as it was written, apart from part C of the device check.

**Not a release.** C33 is the phone build the owner installs to try the new layout and the CarPlay audio change. It carries TMG21 (font test 1, a private experiment) and stock 1.0.6.11. There are no `app/c33` or `fw/tmg21` tags. The current release stays C31 + TMG20, and it is the way back. Nothing here was tested on the glasses or in a car yet.

C33 is C31 with:
- **The new layout.** Home, Glasses and Settings replace the single Turbo list, and Developer is the last row of Settings. Confirms are sheets whose button names the action, and a page that cannot work shows one unavailable page. The full list is in the [changelog](../docs/CHANGELOG.md#phone-layout-2026-12).
- **CarPlay audio.** With Settings › Voice › Pause music on (the default), the RayNeo app's answer player plays a glasses wake's answer under the Playback audio category, so music and other audio pause instead of the car switching to its call-quality voice path. When the turn ends, the phone releases the audio session and tells other apps they may resume (NotifyOthersOnDeactivation). Turbo's own spoken answers (Read answers aloud) do the same, and no longer refuse the CarPlay output. Off keeps the RayNeo app's own handling. The rules are in `AssistantAudioCore.h`.
- **C32's two phone fixes:**
  - every action-sheet choice list (TIOChoose) opens on screen when its page is scrolled down; on iOS 26 such a list is a popover at its anchor, and the anchor was fixed to the top of the page's content (C31 had fixed only the "Stop charging at" list);
  - five battery strings, in English and Chinese, say the charging clip (充电夹) or the charger where they said a USB cable; the hold end reason reads "Off the charger".
- **TMG21 in place of TMG20** as the wizard's default package (below). C33 cannot flash TMG20.

**C33 on TMG20 glasses.** The phone decides what it shows from the capability bits in the glasses' status, and TMG21 reports exactly TMG20's: the same status format (TMG6) and the same bits. So C33 should work fully with the glasses still on TMG20: status, Battery, the charge limit, the lock and the menu. This was read from the code and the TMG20 to TMG21 diff, not tested; C32 never ran on the glasses. The owner can install C33, try the layout and the car on TMG20, and flash TMG21 later or never.

C33 carries TMG21 and stock 1.0.6.11 only, the same two ZIPs as C32. Its pins were the `c33` entry of `releases.json` and `firmware-pins-c33.json`; they are in git history (the tree's files now hold C39).

| | |
|---|---|
| Phone build | C33: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`) |
| Packages | TMG21 ZIP `StrixOS-1.0.6.11-TurboIO-TMG21-CANDIDATE-NOT-APPROVED.zip`, 9,707,439 bytes, SHA-256 `bdcdd08a74a514eeb85546e9ea60a2b1ed5e6fe2a5806ddbb4eca2b665d3fb30` (selected at every launch), and stock 1.0.6.11 SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| TMG21 `nuttx_ap.bin` | 8,521,160 bytes (TMG20 + 358,656), 1,078,840 below the 9,600,000-byte limit |
| TMG21 build identity (status `build`) | `513d497d0f9f17279d869197ca9047943193af7afa2a3681b4e6c253b2dc0038`, 32 bytes at AP offset 0x7b98c6 |
| TMG20 build identity, for comparison | `43da81aa54696471c47c193c73371daf9fcb74b5ce5ead8d3107fd90dbf20771` (C31's table) |
| C33 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 448,291,692 bytes, SHA-256 `db78ca7bffd4e2cf8a9b958717f993d46d39406e7dffa70f0d9126fa50d3106d` |
| C33 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 448,237,305 bytes, SHA-256 `9ce6f3e78e32520ecd224e2191305a5960e11cbeb98793f9b0fd3b272efe50b0` |
| Build commit | `362483f` (both IPAs) |

### TMG21 (font test 1)

TMG21 is the first font test (decomp `si/future-surveys/10-font-test-proposal.md`): it shows the owner 12 px pixel text on the lens. It is TMG20 plus four 1 bpp tables made from Fusion Pixel Font 12px Mono (OFL 1.1; the notice is in the image and the licence texts in `firmware/src/font-v1/LICENSES/`). It changes no charge code: TMG20's two known limits are still in it, and the charge limit, the hold and the readout work as in C31 + TMG20.

- **20 px default-chain text** (most labels, menus, widgets, notification titles, the numeric display at 20 px, and zh-language text through the punctuation filter): a Latin table (ASCII, Latin-1, curly quotes; 198 glyphs) and a CJK table (3,750 hanzi and marks of the 3,781-code-point target set) at 12 px, ahead of Roboto 20. Anything the tables lack falls through to stock (Roboto 20, then the CN font), so nothing goes blank; that text stays 20 px.
- **24 px default-chain text** (titles): the same tables doubled, each pixel a 2 × 2 block.
- **Stock:** 18 px text (card bodies, 18 px rows), light, bold, the teleprompter's Latin (Iosevka), the pixel route, and the on-demand sizes (stopwatch, big digits). One screen will often show pixel text next to anti-aliased stock text; that is part of what the owner judges.
- **How:** once per boot, at the end of the font manager's init, the glyph preloader start's call of its state reset goes to the module's shim instead. The shim runs the reset, then puts Latin → CJK → stock Roboto on the 20 px and 24 px English nodes, from one 0x48-byte LVGL heap block per size. If a node, its font or the heap block is missing, that size stays stock. The tables are in flash; nothing is written to flash.

### What was checked (C33 + TMG21)

- The release-level gate passed on `362483f`, the commit both IPAs are built from (2,368.5 s, every stage, no cache, previews included). The commit that records the IPAs changes only this file.
- The release-level gate passed on `4ea92ee`, the new layout's head before the rename (2,367 s, previews included: 575 shots, 115 screens × 5), and so did the firmware wizard's own screenshot matrix, which no gate runs (38 screenshots and 38 reports).
- **The flash path.** The flash gate and its checks (`ExperimentalOTA.m`, `ExperimentalOTAFlash.m`, `ExperimentalOTAGuard.m`, `ExperimentalOTAFeed.m`, `OTAWizardModel.m`), their tests and the firmware tree are byte for byte C32's, apart from the release name in comments; `FirmwarePins.h` and the pins file differ only in the release name. The new layout changes two files on the flash path, both read line by line:
  - `TIOConfirm.m`: every confirm, the flash authorization's included, is now a sheet. Its action runs at most once, only from the action button, and only after the sheet has gone, as it did after an alert. Cancel, swiping the sheet down and the VoiceOver escape gesture run nothing.
  - `ExperimentalOTAUI.m`: presentation only. Step 1 lists the checks that need the user and folds the passed ones into one row, under a card with both versions. Continue and Install are enabled by the same model calls as before, and the new Fix on step 1's version row opens the same instructions as the one on the Install step.
- **CarPlay audio.** Host tests of the rules as pure functions: eligibility, a session in use by another feature, the wake window, the still-ours check, the turn model, the release timer and the stall guard; ten planted mistakes in the rules each fail them. The host check finds the six hooked player methods with their pinned encodings in the 1.0.21 Runner. The wire log's new session notes carry port types only, never device names, and are redacted like the rest of the log. Not checked anywhere but in a car: see the device check.
- **TMG21**, as checked for C32:
  - Two builds of the tree give the same TMG21 ZIP, byte for byte, and `build.py --audit` passes.
  - The tables: `tools/font_tables.py --check` regenerates them byte for byte from the pinned Fusion Pixel release, and `tests/font_tables_test.py` decodes every glyph of the four tables, by the stock fmt_txt rules, back to the font file's pixels (24 px against the doubled 12 px ones), and checks that every code point 0 to 0xFFFF finds a glyph exactly when its table should hold it.
  - The stock ABI the tables rely on (lv_font_t, the fmt_txt descriptor, glyph records, 1 bpp bit order, cmap types, the font node) was read on the 1.0.6.11 bytes (decomp `si/future-surveys/font-test-1/ABI.md`). 22 of its offsets and values have two witnesses in `stock_layout.h`; the fields only one stock function reads are the module's own constants, and the emulator render is their second check.
  - The shim's stock calls (the reset, the node finder, `lv_malloc`, the built-in font) were read on the bytes, with their 1.0.5.12 counterparts (`font-test-1/SITES.md`). Both rebase tools accept the new symbols and the call site, and the independent rebase check re-derives all 247 addresses. The proposal's site, the init's call of the preloader start, could not be carried from 1.0.5.12 and is not used.
  - A host test runs the shim against stubbed stock: the reset first, the pair on both nodes with the built-in font's callbacks, and every miss leaving that size stock.
  - The battery hook image test now reads the build's mapping symbols, because TMG21's longer code made three non-instructions decode as branches into the charge hook path; planted branches and pointers in every region are still caught.
- **Not verified:**
  - anything on the phone, the glasses or in a car; host tests and previews do not show that the build works there;
  - the wire log page's two confirms and its (i): compiled, never seen, because the preview build has no wire log (part A of the device check starts with them);
  - the camera's link-lost words for `newState`, which rest on the stock app's strings and a repo test fixture; no capture was opened;
  - that a real Close keeps the Battery page alive long enough for its leave rule to matter (preview fixture only);
  - the thirteen notes reworded in ui3(11) (Focus, Music, Dashboard, My apps, the charge limit), which appear only in states no preview fixture reaches; their wording was checked in the diff only.

### Emulator step (TMG21)

The TMG21 AP against TMG20's in the emulator, in Chinese and in English, with the same scripted knob and crown inputs at fixed virtual times; a repeated run is identical frame for frame, so every difference comes from the image (decomp `emu/font-test-1/CONTROL.md` and `TMG21.md`; before/after sheets in `frames/compare/`). The emulator runs the stock Bluetooth core, which TMG21 does not change against TMG20.

- **Stability.** Every screen TMG20 reaches, TMG21 reaches: home, the menu with all 14 labels, the Navigation voice-hint page, My Apps, the Live Captions toast and its error page, the screen going off and the crown wake. No assert, no hang, the same 4 guest-error classes as the control and no new log line.
- **The install.** The shim ran once, 21.1 s into boot, for 20 px and then 24 px. At that moment the LVGL heap is exactly 144 bytes (2 × 0x48) above the control's; later it ends 20 to 28 KB below it (FreeType caches far fewer glyphs; inferred).
- **No table font reaches FreeType.** The four watched FreeType entries are never reached, and FreeType's glyph entry only ever sees FreeType fonts. The English 20 px and 24 px FreeType fonts drop from 8,192 and 7,694 glyph requests (Chinese run) and 17,746 and 19,611 (English run) to 0, except 59 requests in the English run for three traditional hanzi the tables lack, which Roboto's chain draws at 20 px as designed.
- **What changes on screen.** 20 px text is now 12 px pixel text (ink about 10 to 11 px high instead of 15 to 19), and in layouts made for 20 px the lines below it move up 5 to 15 px. 24 px titles (menu labels, the error title) are pixel text at 2×. 18 px text is unchanged, and the Navigation voice page is identical pixel for pixel.
- **Not reached in the emulator:** the teleprompter, a notification card, Recorder and the PIN lock.

### Device check (C33): for the owner

Not run yet. Three parts, in this order. Install the C33 wire-log IPA (table above, `db78ca7b…`) over the app (never delete the app) and keep Record on (Turbo › Settings › Developer › Wire log) throughout. Parts A and B need no flash: the glasses stay on TMG20.

**A. The new layout, with TMG20 on the glasses.**

First turn Record on: Turbo › Settings › Developer › Wire log › Record channel traffic, then **Record** in the sheet that asks. The wire log's two confirm sheets and its (i) were never seen in the previews (the preview build has no wire log), so if the sheet does not come or Record does not stay on, stop and tell the developer.

Phone only:
1. Open the RayNeo app: the Turbo tab is there from the first frame, and after going to the background and back.
2. Home: the status card and six tiles; the card opens Glasses, the gear opens Settings.
3. Settings: every row shows its value. Answer with, Language and Voice speed open list pages; Custom model, Web search and About me open form pages (a failed save keeps what was typed; Test connection and Test search are on the pages).
4. Settings › App › "Turbo in the tab bar" off and on.
5. Settings › Privacy and data › Save Lifelog text on: a sheet with "Save text" and Cancel; swiping it down cancels.
6. Glasses › Battery details and Glasses lock with no glasses connected: "Glasses not connected", with Try again.
7. Recordings: the Audio, Text and Lifelog segments. Developer: Logs, Status, Tests, Battery lab.

With the glasses (TMG20, no flash):

8. The Home card's pill turns Connected, and back when the glasses go out of range.
9. Battery: two gauges, the charge limit (pick a level: Sending, then Saved on the glasses), the health table, All readings.
10. Glasses lock: the state card; change After folding and When idle and watch the saved state.
11. Menu and wheel: the wheel step stepper saves itself; Tile order asks before dropping changes.
12. Camera remote: a photo with the countdown; Control Center and back keeps it running; the background stops it; out of range stops it with the link message.
13. Live captions: Control Center does not stop them; the background does; with glasses sync, Resume asks.
14. Navigation, Walk, Live source: start, leave the page, lock the phone for two minutes, switch apps: the route stays on the glasses; Home shows the strip with End and the tab shows the minutes. Stand still for over a minute: the route stays (the display stays lit in smart mode). Out of range and back: it reconnects by itself. Arrival: the tab says Arrived. End from the strip. Drive: the warning sheet at Start.

The firmware page, without installing:

15. Glasses › Glasses firmware: the step 1 card ("On the glasses", "In this app"); "Needs you" lists only what is open; Continue is enabled only when nothing is. Do not go on to install here; flashing TMG21 is part C.

**B. In the car, over CarPlay** (wired or wireless; note which). Settings › Voice › Pause music is on unless a step says otherwise.

1. Play music. Wake from the glasses and ask something short. Expected:
   - the music pauses when the RayNeo app's answer player starts, either at the wake or when the answer starts (which of the two is not known yet; the wire log shows it);
   - the answer plays through the car speakers;
   - about 2 s after the answer ends, the music comes back at full quality.
2. Ask a follow-up straight after an answer. The music should stay paused between rounds and come back after the last answer, or about 12 s after the listener closes.
3. Wake and say nothing. The music should not stay paused.
4. **A/B.** Turn Pause music off and repeat step 1: this should be the old drop to call quality. Then force-quit the RayNeo app: if the quality returns, the session the app held was the cause. Turn Pause music back on.
5. Repeat step 1 with each music app you use (Apple Music, Spotify, a podcast app). Does each one resume by itself?
6. **Nothing else changed:**
   - a phone call during or just after a wake: no audio glitches, and the music does not resume during the call;
   - live captions, the RayNeo app's and Turbo's;
   - a RayNeo recording;
   - Read answers aloud off, then on.
7. Stop Record and share the wire log (turn Record on again before part C). Its `native.note` lines show the audio session at each step.

Still unproven until this part runs: whether Playback keeps the car off its voice path (the change rests on this), whether each music app resumes, whether answers play through the car (the RayNeo app's and Turbo's own), the RayNeo player's real order of events (if its end is never reported, the stall guard resumes the music about 20 s late), and whether the listener's automatic reopen after an answer counts as a new wake (if not, the music may resume between rounds and pause again at the next answer). One known limit: a category left behind by captions or the recorder after they stopped looks like a feature still using the microphone, so the next answer keeps the RayNeo app's own handling; the wire log shows it as reason `sessionInUse`.

**C. Only if the owner chooses: flash TMG21 and look at the font.** Replaced by C34's device check, which flashes TMG22: do not flash TMG21.

1. **Before the flash.** Turbo › Settings › Developer › Glasses runtime, row "Firmware and build", shows the TMG20 build identity (`43da81aa…`, table above) under `TMG6`.
2. **Flash TMG21 from C33** as in [OTA.md](OTA.md) at the tag `app/c34`, with TMG21 in place of TMG20 and C33 in place of C31 (OTA.md's steps already name C33's screens). Same wizard, same checks; record the flash.
3. **After the flash.** The same row shows the TMG21 build identity (`513d497d…`) under `TMG6`, the status format's name, which TMG20 shows too. If it still shows `43da81aa…`, TMG21 is not on the glasses. If it shows `513d497d…` but no 20 px text is pixel text, the shim did not run (or stock's own pixel font failed at init, which skips it): take the way back and do not test further.
4. **Boot and stability.** The glasses boot. The menu, a notification, subtitles (Live Captions) and the teleprompter open without a restart or hang. The teleprompter and notification cards were not reached in the emulator, so this is their first run.
5. **Legibility.** 12 px pixel text where 20 px text was, next to stock 18 px text, and 24 px titles at 2×. Is an 11 × 11 hanzi readable on the lens? How do the 1 bpp edges sit next to anti-aliased text? Is the line height right in layouts made for 20 px?
6. **Latin details.** `Don’t` with no gap; é and ü in pixel style; the clock colon in `14:05`.
7. **TMG20's features still work** on TMG21: status, Battery (charge limit, readout pages), the PIN lock.

### Way back (C33 + TMG21)

- **C31 + TMG20.** Install the C31 wire-log IPA (C31's table, `423a9aea…`) over the app. If the glasses are still on TMG20, that is all. If TMG21 was flashed, flash TMG20 from C31 as in [OTA.md](OTA.md) at the tag `app/c34`. C33 cannot flash TMG20 (it carries only TMG21 and stock).
- **Stock Strix OS 1.0.6.11, from C33.** Pick it in the wizard.

## Superseded candidate: C32 (never installed)

Never installed: on 2026-12-03 the owner chose to install the new layout instead, and C33 replaces C32. C33 carries C32's TMG21 and both of its phone fixes, unchanged. No `app/c32` tag will exist. C32 was C31 with the TMG21 ZIP in place of TMG20, plus the two phone fixes.

| C32 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 448,065,233 bytes, SHA-256 `4dc192c0839d6e83c83baa1cd45afbf58757d7c61e67255f7781f1a7129a5a02` |
|---|---|
| C32 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 448,017,349 bytes, SHA-256 `f2082f9c654990646c28b2f80831c59e1139733a2b8a458fcd2648e76530b906` |
| Build commit | `3d0b585` (both IPAs) |

The pins were the `c32` entry of `releases.json` and `firmware-pins-c32.json` at `539c985`, with the same two ZIPs as C33.

## Superseded candidate: C30 (never released)

Never released: no `app/c30` tag will exist. On the owner's iPhone (iOS 26) its "Stop charging at" list opened above the screen once the page was scrolled down to it, so no level could be chosen. C31 fixes that and is otherwise C30. The owner installed C30's wire-log IPA on 2026-12-02 for the device check and replaced it the same night with the C31 picker fix.

| C30 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 447,928,742 bytes, SHA-256 `c5717c991ebc1288a5f75915c890bc771d27d74b9c6f2f7f390ee64253c7299b` |
|---|---|
| C30 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 447,880,913 bytes, SHA-256 `15eea1ac465961aa3cc38be6ebec07c8a0446d979784e7cae0475388c933f0e7` |
| Build commit | `d2279c4` (both IPAs) |

The pins were the `c30` entry of `releases.json` and `firmware-pins-c30.json` at `0da750b`, with the same two ZIPs as C31.

## Superseded candidate: C29 (phone only, skipped)

Never released: the owner skipped C29 on 2026-12-02, and no `app/c29` tag will exist. It was superseded by C30 because of its battery log bug (below). The owner installed C29 on 2026-12-01 and recorded two battery logs with it. Its samples fell to 4 pages after the first few minutes and were still written as "ok"; C30 fixes that ([docs/battery-design.md §8](../docs/battery-design.md#8-battery-log-c29-phone-only)).

C29 is C28 plus a battery log on the Battery page. The firmware is unchanged: C29 carries the TMG19 ZIP and the stock 1.0.6.11 ZIP of C28, byte for byte, and sends the glasses no new request.

- **Record.** While Record is on, the phone takes a sample: both gauges' full readout (6 pages per side from TMG19), read left and right page by page (L0 R0 L1 R1 …). The next sample starts 5 s after the last one started, or 1 s after it ended if it ran longer. Each sample becomes one JSON line with the time, both sides' decoded values (level, voltage, current, average current, temperature, CHGs, BlockChg, ParEn, BlockDis, ChgWDTEn, the charge targets, the voltage range) and every raw register in hex. Each page carries the phone's clock when its request left and when its reply came. Hold and Resume replies are written as their own lines.
- **Share the log** exports the file through the share sheet. The phone keeps the 20 newest files.
- **Foreground only.** Recording stops when the app leaves the foreground, and the page says so. The screen stays awake while recording.
- **No identifiers.** The file holds no device ID, serial number, peer name or pairing data.
- **What it costs the glasses.** Each page is the read that a page refresh already sends, serialised against the keep-alive on the bus semaphore. A sample sends only reads and cannot start, extend or end a hold. The reasoning is in [docs/battery-design.md §8](../docs/battery-design.md#8-battery-log-c29-phone-only).

| | |
|---|---|
| Phone build | C29: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`; Info.plist `TIOHostProfile` `ios1021`) |
| Packages | The C28 pair: TMG19 ZIP SHA-256 `10da1fda85e73218092d8f4c6372e319ee2c7551f9d321cfb45f52d9a4fa3ddc` (selected at every launch) and stock 1.0.6.11 SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |

| C29 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 447,910,562 bytes, SHA-256 `6ebf726cc4a43deb48b886933ba5ff18a6561f06e9f0cc1b210f27600b12a29c` |
| C29 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 447,861,886 bytes, SHA-256 `a6465944601693495c6d5871f520db2c12bc257c43969773dc58d9688b9494ae` |
| Build commit | `37f53a6` (both IPAs) |

The pins were the `c29` entry of `releases.json` and `firmware-pins-c29.json` at `812fe88`.

### What was checked (C29)

- The full gate with previews passed on `37f53a6`, the commit both IPAs are built from. The commit that records the IPAs changes only this file.
- `phone_pins.py --check` names `c29`, with the same two ZIPs as C28.
- Host tests: a sample's interleaved order (TMG19 and TMG18), each page's send and reply time, the sides on show kept until a sample ends, a dead side asked only page 0, the refusals, the hold report, and a recorded file read back line by line (start, samples, a hold, a sample with no reply, one with nothing sent, a stop during a sample, pruning, no peer name).
- The preview `battery-recording` shows the log on with one sample, in English and Chinese.
- Not checked anywhere but on the phone and glasses: the real time a sample takes, the screen staying awake, the stop on leaving the app, and the share sheet.

### Device check (C29)

Not run. All on the charging clip, with TMG19 on the glasses:

1. Install C29 over the existing app. No flash is needed.
2. Turbo › Glasses › Battery: the page reads as on C28. Switch Record on. Samples counts up about every 5 s, the values on the page change with it, and the screen stays on.
3. While recording, hold charging for 10 s, then tap Resume charging now. Both work as on C28.
4. Switch to another app and back: Record is off.
5. Share the log and send it to the developer. It must open as text, one JSON object per line.

### Way back (C29)

Install C28 (tag `app/c28`) over the app. No flash: C28 carries the same TMG19.

## Firmware notes: TMG12 to TMG19

Paths such as `src/…` and `tests/…` in this part are under `firmware/`.

### What TMG19 adds

- **More registers.** Six readout pages per gauge instead of four, 45 registers in all, among them average current, Config2 (ParEn, BlockDis, ChgWDTEn) and the charge switch and BlockChg.
- **A charge hold.** While a hold runs (10 s, 60 s or 10 min, or until Resume), the glasses skip stock's own 500 ms charge keep-alive to the gauges, so the gauges block charging. It adds no write. Every way a hold ends and every cap is in [docs/battery-design.md §7](../docs/battery-design.md#7-charge-hold-tmg19-measurement-only).
- **One new patch site.** A B.W entry trampoline on stock's keep-alive (0x1061_ccf0); `tests/battery_hook_image_test.py` decodes it from the built image.

### TMG19 device check

TMG19 with C28 is a measurement build for the charge-limit study. It adds the charge-control registers to the Battery page and a charge hold: the glasses skip their own 500 ms charge keep-alive for a bounded time, so the battery chips should stop charging. It writes nothing to the chips. The design and its limits are in [docs/battery-design.md §7](../docs/battery-design.md#7-charge-hold-tmg19-measurement-only).

The owner ran these steps with C28 on 2026-11-30 and released the pair on 2026-12-01; the full results are in the C28 section of `ios-addon/RELEASE.md` at the tag `app/c31` (`git show app/c31:ios-addon/RELEASE.md`). The readout passed the stop rule, and the 10 s, 10 min, Resume and off-the-clip checks passed: charging came back after each hold with no chip write. The 10 s hold ran at about 90 %, not 40 to 70 %. The raw protection rows were not captured. Two readings are open, to be answered before any charge-limit feature build: 238.7 mA on one side before the 10 min hold (about 2C), and a recorded maximum of 4.58 V on both sides.

The owner's test order (decided 2026-11-28). Every step is the owner's own action, on the charging clip (written then as "a USB cable"; the glasses charge only from the clip or the case), never in the charging case:

17. **Readout only, hold untouched.** Read the Battery page at rest and on the clip. Note on both sides: parallel mode (ParEn), discharge block (BlockDis), charge watchdog (ChgWDTEn), the charge switch (CHGs), average current and its sign, and the raw nVChgCfg1, nChgCfg2, nDesignCap and CommStat. **Stop here if ParEn is off, BlockDis is on, or ChgWDTEn is on, on either side**: the hold cannot work, it could lift a discharge block, or it could raise the charge watchdog. Do not use the hold then; report the values. (The glasses themselves refuse a hold while BlockDis is on or Config2 cannot be read: the phone then says the glasses refused because of the discharge block.)
18. **A 10 s hold** on the clip with the battery at 40 to 70 %. Pull the page down to refresh it before, during and after the hold. Expected while held: the charge switch goes off, BlockChg turns on, Current drops to about 0, and ProtAlrt and Status.PA stay 0. The two hold rows ("Hold" and "Last hold ended") show only the glasses' answer to the last hold button or "Resume charging now"; a refresh does not change them, so "Hold" keeps saying "Holding" after the hold has ended. Judge the end by the clock and the register rows. To read why it ended, tap "Resume charging now" after the hold time: "Last hold ended" then says "Time up".
19. **Charging comes back** within about 30 s of the hold ending (refresh to see it): the charge switch on, BlockChg off, Current back to its earlier value. Do not try a longer hold before this passes.
20. **Then 60 s, then 10 min.** Note the level drift while held. Take the glasses off the clip mid-hold, **leave them off at least 2 s**, then put them back and tap "Resume charging now". "Last hold ended" must say "Cable removed" (the app's wording): taking them off ended the hold. "Resumed from the phone" means the hold was still running, so taking them off did not end it; report that. The glasses notice it only when the keep-alives start again after the replug, so the reason is "Cable removed" even if the hold's time ran out while the cable was out. On a cable stock acts on a plug-out at once, and the hold ends only after feeding has paused for more than 1.5 s, so a shorter pull may not end it. A hold started with no cable attached holds nothing.
21. **If charging does not come back** after the glasses are taken off the clip and put back, and after a restart of the glasses: stop and report. Clearing a stuck block would need a chip write, which needs its own proposal and the owner's word.

Keep the battery at 40 to 70 % for these steps. A hold at a full battery may make the chip drop its full-charge state, so charging restarts as it does after a replug.

### What TMG18 adds

- **A battery readout for the phone.** The phone asks for one page of one MAX17335 gauge (`TBQ:`); the glasses read up to eight of its registers with stock's own read routine and reply with the raw words, a valid mask and a result (`TBA:`). Two gauges, four pages each: 28 registers. Nothing is read until the phone's Battery page asks.
- **Read only.** The module binds four stock gauge symbols (the raw register read, the ship-mode check and the two chip records) and no write routine, write-protect switch or setter. `tests/battery_readonly_test.py` checks this; the gate runs its link and register checks in every mode.
- **A failing gauge is cheap.** A page ends at the first read that fails; the words read before it are kept. A gauge in ship mode is not read at all.
- **Under the lock.** The battery request is handled right after the lock's own requests, so it is answered while the PIN lock is up.
- Status capability bit 12 says the glasses answer battery requests.

### Device check (TMG14 to TMG18)

The owner ran items 1 to 10 on 2026-11-22 and 2026-11-23, on TMG14 with C23 and then on TMG15 with C24. All passed. Items 11 to 13 are new in TMG16 and TMG17; the owner confirmed them when accepting TMG17 on 2026-11-26. Items 14 to 16 are new in TMG18. The owner flashed TMG18 on 2026-11-28 with the C27 wire-log build installed and reported that the Battery page looks about right.

1. The update completes, also with the glasses locked. They boot, and the phone reconnects without pairing again.
2. Notifications, head-up wake and the Turbo features work as on TMG12.
3. Turbo › Glasses › Glasses lock: set a PIN. "Lock now" locks the glasses, and "Unlock glasses" unlocks them and shows "Unlocked" on the glasses.
4. Locked glasses stay dark until the knob is pressed. The PIN screen shows large digits, each centred over its line, and the right PIN unlocks.
5. Repeated wrong PINs start the wait. After the next unlock the glasses and the phone show the number of wrong tries.
6. While locked, a double press and "hey RayNeo" start nothing. No notification was seen on locked glasses.
7. A very long knob press restarts locked glasses, and they come back locked.
8. Folded for longer than the fold delay, then unfolded: locked.
9. "Stay unlocked while worn" on, idle time 1 min: worn glasses stay unlocked. Left unfolded on a desk they lock, and they stay locked when picked up.
10. After a restart, head motion counts again once the phone has reconnected, with no action on the phone.
11. The PIN screen shows the digit being entered as a large numeral over a short bar, entered digits as dots and empty places as short bars. After the hint fades, the time and battery show at the top.
12. With Do Not Disturb on, the PIN screen stays up while you enter the PIN, and the right PIN unlocks.
13. After an unlock that follows wrong tries, the notice left untouched goes dark after about 30 s and stays dark. The next press shows it again, and a second press dismisses it.
14. Turbo › Glasses › Battery shows both temples, with cycles, capacity, level, voltage, current and temperature, and the level is close to what the glasses show.
15. Capacity and cycle counts look plausible on both sides, and Current is positive on the charger and negative off it. **Not reported** (as of 2026-11-28).
16. The Battery page also reads with the PIN lock up.

Not part of that run: the build identity row (Turbo › Developer › Glasses runtime, "Firmware and build", must show the identity in [RELEASE.md](#cuckoo-os-releases)), and battery over a full day.

To go back, see [Going back](OTA.md#going-back) in OTA.md.

## Earlier releases

Each release has annotated tags: `app/cN` for the phone build, `fw/tmgN` for the firmware. The tag message gives the build commit, the IPA or ZIP hash and the device status. Flash steps for older releases are in the git history of [OTA.md](OTA.md). Notes up to late October are in [docs/CHANGELOG.md](../docs/CHANGELOG.md), which is frozen.

This table is the one list of which phone build goes with which firmware; the current pair is on top. For C40 the hash is the stock ZIP's.

| Phone | Host | Firmware | Stock base | ZIP SHA-256 | Tags |
|---|---|---|---|---|---|
| C41 | 1.0.37 (557) full | TMG27, or stock 1.0.7.22 | 1.0.7.22 | `2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602` | `app/c41`, `fw/tmg27` |
| C40 | 1.0.37 (557) full | stock 1.0.7.22 only | 1.0.7.22 | `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` | `app/c40` |
| C39 | 1.0.21 (1) full | TMG26, or stock 1.0.6.11 | 1.0.6.11 | `ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650` | `app/c39`, `fw/tmg26` |
| C38 | 1.0.21 (1) full | TMG25, or stock 1.0.6.11 | 1.0.6.11 | `aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7` | `app/c38`, `fw/tmg25` |
| C37 | 1.0.21 (1) full | TMG24, or stock 1.0.6.11 | 1.0.6.11 | `60e9205f03e95b2bcd2c0cb2d21a85a5b9c3560577e5a79823d0d8c0bff16e9e` | `app/c37`, `fw/tmg24` |
| C36 | 1.0.21 (1) full | TMG23, or stock 1.0.6.11 | 1.0.6.11 | `d9f53170a2122780e94c66e5674bc28eb043a4c207c44f2c977ce89207040c12` | `app/c36`, `fw/tmg23` |
| C35 | 1.0.21 (1) full | TMG22, or stock 1.0.6.11 | 1.0.6.11 | `f83c642b12bbd2a24e5fb26c24a253e65b72cd47e2c0d6a8a08225a5b8f6fe4d` | `app/c35`, `fw/tmg22` |
| C34 | 1.0.21 (1) full | TMG22, or stock 1.0.6.11 | 1.0.6.11 | `f83c642b12bbd2a24e5fb26c24a253e65b72cd47e2c0d6a8a08225a5b8f6fe4d` | `app/c34`, `fw/tmg22` |
| C31 | 1.0.21 (1) full | TMG20, or stock 1.0.6.11 | 1.0.6.11 | `b014bcc37968a371f1837564d2ec21408258f0ed5f6e2327921b0d0d9500db2b` | `app/c31`, `fw/tmg20` |
| C28 | 1.0.21 (1) full | TMG19, or stock 1.0.6.11 | 1.0.6.11 | `10da1fda85e73218092d8f4c6372e319ee2c7551f9d321cfb45f52d9a4fa3ddc` | `app/c28`, `fw/tmg19` |
| C27 | 1.0.21 (1) full | TMG18, or stock 1.0.6.11 | 1.0.6.11 | `8a2e681b18a0a491758c14ca023a1e9583b6796b06fcc1f9698c8d04c8a037d5` | `app/c27`, `fw/tmg18` |
| C26 | 1.0.21 (1) full | TMG17, or stock 1.0.6.11 | 1.0.6.11 | `dab9cdbde8b5a29eb0f481b062ed3f82af4b56941eac8438d212dee3ffabae01` | `app/c26`, `fw/tmg17` |
| C24 | 1.0.21 (1) full | TMG15, or stock 1.0.6.11 | 1.0.6.11 | `206d19f1bfb4b97f37826ed18c288c975e17ca83a066ad7d00a275c1be697d49` | `app/c24`, `fw/tmg15` |
| C21 | 1.0.21 (1) full | TMG12, or stock 1.0.6.11 | 1.0.6.11 | `3abc73ffff78d890a49a0c148c64eef6a8577458bb0d759fca1b032bc031e373` | `app/c21`, `fw/tmg12` |
| C20 | 1.0.21 (1) full | TMG12 | 1.0.6.11 | `3abc73ffff78d890a49a0c148c64eef6a8577458bb0d759fca1b032bc031e373` | `app/c20`, `fw/tmg12` |
| C18 | 1.0.11 (259) full | TMG11 | 1.0.5.12 | `edb73a6458b80e57e9bdcb0c1cd068c040b945702c1f096be4b187013cf334e1` | `app/c18`, `fw/tmg11` |
| C17 | 1.0.11 (259) full | TMG9 (rollback from TMG10) | 1.0.5.5 | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | none |
| C16 | 1.0.11 (259) full | TMG10 | 1.0.5.12 | `4a5973636329e8863a8ab7aaea4050a35d964916c3b125f63242b384e018cb6c` | `app/c16`, `fw/tmg10` |
| C14, C15 | 1.0.7 (230); 1.0.11 (259) full | TMG9 | 1.0.5.5 | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | none |
| C13 | 1.0.7 (230) | TMG9 | 1.0.5.5 | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | `app/c13`, `fw/tmg9` |
| C12 | 1.0.7 (230) | TMG8 | 1.0.5.5 | `effb10b86ef7064c02512b3f3671284ea40de6349c556383eacf70f09791fbd6` | `app/c12`, `fw/tmg8` |

C14 to C38 have left `releases.json`; their entries are in git history. C22 and C23, with firmware TMG13 and TMG14, were device candidates for the lock and are not tagged. C25, with firmware TMG16, was built and packaged on 2026-11-23 but never installed or tagged. C11 is tagged `app/c11` (paired with `fw/tmg7`). Firmware TMG2 to TMG7 are tagged `fw/tmg2` to `fw/tmg7`:

| Firmware tag | Phone | Stock base | ZIP SHA-256 |
|---|---|---|---|
| `fw/tmg7` | C11 | 1.0.5.5 | `6b06d0dd3124ac1f86c91e0879908f9bfe129a2051cf0b619d5b0b664bc3c0aa` |
| `fw/tmg6` | C10 | 1.0.5.5 | `a134c0f9d8550cdd5b53559e4857e27ca92ec8b168543d2c357cbc1e3fbe4d6e` |
| `fw/tmg5` | C9 | 1.0.5.5 | `6705bf4d164178943018d55ac882cf796bbc255f186d0be509ecb2f798ede0ef` |
| `fw/tmg4` | C8 | 1.0.5.5 | `aa387b37ece2092d50721bcc3409984f7bd0d650aad4b7b249aceba515161126` |
| `fw/tmg3` | C6 | 1.0.5.5 | `45595fe26086aaeb64e4eaa1243d09f2a7ec8388d52661d34a0c439bbd6de274` |
| `fw/tmg2` | C1 to C5 | 1.0.5.5 | `6ae710233feec65e23816f4c89e75584de5f1abdde1f0aa8d74c4a3535ca8473` |

Flash only a ZIP whose SHA-256 matches its tag. Never use a superseded ZIP; the tag notes name them.

Never flash the first TMG18 ZIP, built before the review fixes (SHA-256 `ba0c69eb5267338f32cd28cd863bbb3cf748e9f537e88acff8a9fe4ffa446894`, 9,564,004 bytes); only the ZIP in the table is TMG18.

Never flash the first TMG17 ZIP, built before the fix in tmg17(2) (SHA-256 `dbe8cfbb7e8733ffea62f144211bd3a0ac0716f61d6f94c7c31414760d1b7b87`, 9,563,065 bytes); only the ZIP in the table is TMG17.

Never flash the superseded TMG9 ZIP built before review round 1 (the `fw/tmg9` tag message names it). For TMG9, use only the ZIP in the table.

## Not included

No personal cookies, keys, signing material, private logs or phone backups. Original source follows the repository license. Third-party rights are unchanged.
