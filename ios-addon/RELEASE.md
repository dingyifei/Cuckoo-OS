# Turbo IO releases

These are unofficial, high-risk builds. Flash only if you are a developer and accept that recovery is not guaranteed. No merged or personally signed IPA is published.

This file is the single release record. The full hashes of the released firmware ZIPs and phone IPAs are kept here. The other READMEs and the flash guide name the pair, give at most the firmware ZIP's SHA-256 and link here.

## Candidate: C30 + TMG20 (not yet accepted)

Not released and not tagged. Nothing in this section has run on the phone or the glasses. The tags `app/c30` and `fw/tmg20` come only after the owner's device check and acceptance. Until then C28 + TMG19 (below) is the current release. C30 is the next phone release after C28: C29 is skipped (owner, 2026-12-02).

TMG20 adds an automatic charge limit to the glasses, and C30 sets it from the Battery page. It is off until the owner chooses a level. The design is in [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c30).

TMG20 sets a new capability bit (14). Phones older than C30 reject every TMG20 status sample, so **C29 and older must not be used with TMG20**: install C30 first, then flash TMG20 from it. C30 reads TMG19 and TMG18 glasses correctly (6 or 4 pages, no limit).

- **Charge limit.** "Stop charging at" 60 to 95 % in steps of 5, or 100 % (off, the default). Each side stops charging when it shows that level, and charges again once it shows less than the level minus 5 (at 80: from 74 %), on any charger. It works like the TMG19 hold: the glasses skip their own charge keep-alive, so the battery chip blocks charging. Nothing is written to the chips, and the setting lives in the glasses' RAM only: a restart turns it off until the phone sends it again. Once a level is chosen, the phone sends it on every connect while the app is open, and again whenever the glasses answer with another setting. "Charge to full this time" lifts it until the charger stops powering the glasses for more than 1.5 s (an unplug, taking them out of the case, the case switching off).
- **Tell the charger it is full while held.** Off by default. When on and both sides are held, the glasses answer 100 % when the charger asks for their level. A charging case running on its own battery with the lid closed then stops powering them, and they run from their own batteries; with the lid open or the case on USB it keeps powering them. When the case powers them again is not established (see the device check). While the charger is told 100, the glasses' own syslog line "Batt: %d%%" and the 0x502 trace record on that reply show 100, not the real level.
- **Charger row.** When the charger last asked the glasses for their level and what they answered, and, while a level is set, the charger type (none, USB, or case or clip; stock cannot tell the case from the TypeC clip).
- **Readout page 7.** The chip's stored charge-step configuration: nChgCfg0, nStepCurr, nStepVolt, nIChgCfg1, nVChgCfg2, nIChgCfg2, nChgCfg1, nRSense. Read only; TMG19 glasses keep 6 pages.
- **Battery log.** Fixes C29's samples falling to 4 pages after a few minutes (the phone's capability bits went stale after 300 s): the phone keeps the bits of the connected glasses, a sample asks for the start line's page count, and a short sample is written as "partial" with a note. On TMG20 each sample also carries the limit's status.
- **Build.** The firmware is built with LLVM/LLD 23.1.6 (see the firmware README); TMG19 and older were built with 23.1.5.

| | |
|---|---|
| Phone build | C30: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`; Info.plist `TIOHostProfile` `ios1021`) |
| Packages | TMG20 ZIP, 9,566,948 bytes, SHA-256 `b014bcc37968a371f1837564d2ec21408258f0ed5f6e2327921b0d0d9500db2b` (selected at every launch), and stock 1.0.6.11 SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| TMG20 build identity (status `build`) | `43da81aa54696471c47c193c73371daf9fcb74b5ce5ead8d3107fd90dbf20771`, 32 bytes at AP offset 0x7b9846 |
| C30 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 447,928,742 bytes, SHA-256 `c5717c991ebc1288a5f75915c890bc771d27d74b9c6f2f7f390ee64253c7299b` |
| C30 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 447,880,913 bytes, SHA-256 `15eea1ac465961aa3cc38be6ebec07c8a0446d979784e7cae0475388c933f0e7` |
| Build commit | `d2279c4` (both IPAs) |

The pins are in the `c30` entry of [releases.json](releases.json) and in [firmware-pins-c30.json](firmware-pins-c30.json). The first TMG20 candidate (ZIP `e39148d4…`, built from `2b213c2`) was superseded after the independent firmware and phone reviews of 2026-12-02 (decomp `batt/LIMIT-BUILD-REVIEW-FW.md`, `batt/LIMIT-BUILD-REVIEW-PHONE-TOOLING.md`); it was never installed.

### What was checked (C30 + TMG20)

- Two builds of the tree give the same TMG20 ZIP, byte for byte (`firmware/build-inputs.json`, toolchain 23.1.6).
- The full gate with previews passed on `d2279c4`, the commit both IPAs are built from (2,346 s, every stage, no step skipped). The commit that records the IPAs changes only this file and the flash guide's way-back line. The previews show the limit section in English and Chinese. The gate run before it, on `299232e`, failed only in the preview check, which still expected the footer's old wording; `d2279c4` corrects the check and changes nothing that goes into an IPA.
- Host tests run the shipped decision code against stubbed stock: thresholds of every target against the display formula, hysteresis, each side on its own, insertion, full charge once, the charger type deciding nothing, Config2 at every read, failed and out-of-range reads, the VCell floor judged at each read (plugged in at 30 % / 3.70 V and charged through the target to a hold), a work-queue simulation with 1.0 s and 1.2 s failed reads (4 to 5 reads in 121 s on the failing chip, the healthy side held in at least 95 % of its calls, a manual hold that survived one failed read in that run; see the known limits for the cases it does not cover), clock and wrap, the manual hold together with the limit, the report byte and its record, QUERY, the gate and UNSAFE. Each half of the read back-off fix and the old floor are mutation-checked.
- On the phone: the setting chosen or not and what is sent (a QUERY until a level is chosen), when a reply calls for sending it again, the request queue (in order, none dropped), the limit's own failure texts, the report switch, 7 pages, the charger row's values, the log's limit status, and the C29 4-page samples. The shared status-sample decoder reads TMG19 and TMG18 samples with their own bits.
- The rebase table gains the battery-level getter and the Batt Report call site. Both rebase tools check the call site from the two stock images and refuse eight mutations of it, each by the check named for it (a retargeted new BL and a doubled old window by that check alone). The site is an instruction start in both images. `rebase_derive --propose` reproduces the committed table byte for byte, and without the call site writes the same table less its row.
- The read-only audit: no gauge write path bound, 53 registers, every limit read through the one counting wrapper with the three registers only, the one driver edit is the TMG19 keep-alive trampoline, and the one report edit is the BL at the Batt Report. The hook image test decodes both sites in the built image.
- Not checked anywhere but on the phone and glasses: everything in the device check below.
- The independent firmware review of 2b213c2 found F1 (the floor) and F2 (the back-off); its re-check of 299232e closed both, reproduced the ZIP `b014bcc3…`, and found the two known limits below (decomp `batt/LIMIT-BUILD-REVIEW-FW.md`). The phone and tooling review's findings are fixed in c30(5) and tmg20(9) (`batt/LIMIT-BUILD-REVIEW-PHONE-TOOLING.md`).

### Known limits (C30 + TMG20)

Both charge less than the limit asks, never more than stock. The owner agreed on 2026-12-02 to ship TMG20 with both as known limits; both are fixed in the next firmware revision. The details are in [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c30).

- **The voltage floor has no hysteresis.** A side at the limit whose cell reads 3.85 V or more while charging and less once held switches between held and charging at each 5 s read. It then charges past the limit at about half rate, up to full at most. In the log, that side's `limit.held_left` (or `held_right`) alternates between samples, with `left_why` (or `right_why`) `low_vcell` ("voltage too low to hold") in between. This needs a cell resting under 3.85 V at 56.6 % chip level or more; the owner's log shows 4.09 to 4.13 V at about 67 %. Planned fix: no new hold after a floor release until VCell reads 3.95 V or more, or the next insertion.
- **A failing gauge can upset the other side.** When one side's gauge reads fail (about 1 s each), the other side can see a gap of more than 1.5 s and start a new run. If it was within 5 points of the limit it tops up to the limit, and a manual hold or a started "Charge to full this time" ends. This happens only with a gauge whose reads fail. Planned fix: move both sides' last-call ticks after any read.
- **The work-queue stack margin is unknown.** The hook's path is about 40 bytes deeper than stock's (168 against 128 bytes, confirmed by the re-check). No device reading of the 4 KiB stack exists.

### Device check (C30 + TMG20)

Not run. Cable and case are tested separately, and the long logged hold comes first. Keep the app in front with Battery › Record on for every step, and share each log afterwards. Known margin: the hook's path to the gauge read is about 40 bytes deeper than stock's deepest keep-alive path, on the gauge work queue's 4 KiB stack (from the built image's prologues). The absolute margin is unknown: no device reading exists. A glasses crash or restart during a limit step is a stop-and-report. In any step, a side whose `held_left` or `held_right` alternates between samples with `low_vcell` as its reason is the first known limit above: note its VCell and level and send the log.

1. **Install and flash.** Install C30 over the existing app; never delete it. Then flash TMG20 from C30 as in [OTA.md](OTA.md). Turbo › Glasses › Battery: the raw values list 7 pages per side, and "Charge limit" shows "Stop charging at 100% (off)", "Off: charges to full" (or "Not sent to the glasses yet" before the first readout), and a Charger row that reads "type shown while a level is set; …".
2. **Off, on the cable.** With the limit off, plug the cable in. Both sides charge as on TMG19 (the log shows the 240 mA step). Nothing is held. Note whether the Charger row says the charger asked for the level.
3. **Plugged in low, armed.** With the glasses at 30 % or less, choose 80 % and plug the cable in. Each side reads "charging", not "voltage too low to hold", and charges past 30 % toward 80 %. Note the cell voltage at plug-in in the log.
4. **The long logged hold, on the cable, report off.** Carry on from step 3 (or plug in higher if step 3 was not possible). Leave "Tell the charger it is full while held" off. Each side stops on reaching 80 % (Each side: held; ChargingCurrent request 0, Current near 0) while the other may still charge. Keep it plugged and logging for at least an hour, longer if possible. Stop at once (choose 100 % (off) or unplug) if a held side's current stays well above 0, its temperature climbs, or ProtStatus shows anything new.
5. **Resume.** Unplug at 80 % and plug back in: nothing charges. Let a side fall below 75 % (it shows 74 % or less), or plug in at 78 %: it charges back to 80 %.
6. **Charge to full this time**, then unplug and plug in again: the limit is back.
7. **The cable with the report on.** Still on the cable and held, switch "Tell the charger it is full while held" on. Watch the Charger row for a few minutes. "has not asked" means the cable never asks for the level, and nothing changes; the Now row says the charger "is told it is full when it asks". If it asks and is answered 100 %, note whether Current turns negative (the glasses run from their batteries), then switch the report off and send the log.
8. **Restart.** Restart the glasses with the cable in, Record on. The limit is off until the phone sends it again: about 5 s after they reconnect with the app open, or, if the phone does not notice the restart, within 30 s of the next log sample that shows it off. The status shows it held again. Note which of the two it was (the log shows when the limit came back).
9. **The case, short.** Report on, limit 80 %, glasses at 80 % or more. Put them in the case, close the lid for 2 minutes, open it and read the page: the Charger row says "case or clip; asked … s ago, answered 100%", and the case light was green. A side below 80 % charges first and is answered with its real level.
10. **The case, overnight.** Report on, limit 80 %, the glasses in the closed case overnight. If you can, leave the phone on its charger with the app in front and Record on all night. Otherwise, in the morning open the app before taking the glasses out and note the Now and Charger rows from the first readout: if the glasses restarted overnight, the phone sends the limit again within seconds of the app opening, so a "held" status after that says nothing about the night. Then switch Record on for a few samples and send the log: each side's level, held or not, and the charger's last request. The case may not have powered them again during the night.
11. **Off again.** Choose 100 % (off): the status says "Off: charges to full" and both sides charge.

### Way back (C30 + TMG20)

- The limit alone: choose 100 % (off). A glasses restart also turns it off, but only until C30 sends it again: with a level chosen, that happens on the next connect while the app is open.
- Phone and firmware: C30 cannot flash TMG19 (it carries only TMG20 and stock 1.0.6.11). Install C28 (tag `app/c28`) over the app, then flash TMG19 from it straight away, as in [OTA.md](OTA.md) at the tag `app/c28`. Until TMG19 is on the glasses, C28 rejects TMG20's status samples: its Battery page reads 4 pages, and the lock, carousel and knob detent see unknown glasses. Not tested: flashing from C28 while the glasses run TMG20 (as for the earlier way-back pairs).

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

Not run. All on a USB cable, with TMG19 on the glasses:

1. Install C29 over the existing app. No flash is needed.
2. Turbo › Glasses › Battery: the page reads as on C28. Switch Record on. Samples counts up about every 5 s, the values on the page change with it, and the screen stays on.
3. While recording, hold charging for 10 s, then tap Resume charging now. Both work as on C28.
4. Switch to another app and back: Record is off.
5. Share the log and send it to the developer. It must open as text, one JSON object per line.

### Way back (C29)

Install C28 (tag `app/c28`) over the app. No flash: C28 carries the same TMG19.

## Current release: C28 + TMG19 (measurement build)

Released with the tags `app/c28` and `fw/tmg19`. The owner flashed TMG19 on 2026-11-30 with the C28 wire-log IPA installed and released the pair on 2026-12-01. On the glasses the hold, Resume and the cable pull passed and charging came back after each hold with no chip write. The raw protection rows were not captured, and two readings are open until they are answered, before any charge-limit feature build (see [Device check](#device-check)). The previous release, C27 + TMG18, is the way back (see [Way back](#way-back)).

The released phone build is the wire-log IPA in the table, the one installed for the device check.

TMG19 is a measurement build: TMG18 plus a measurement tool for the charge-limit study, not a charge limit. It writes nothing to the battery chips:

- **More registers.** The Battery page reads 6 pages per side instead of 4: 45 registers in all. New on the page: average current, parallel mode (ParEn), discharge block (BlockDis), charge watchdog (ChgWDTEn), the charge switch (CHGs) and BlockChg, per side.
- **Charge hold.** A new section, "Measurement: hold charging", holds charging for 10 s, 60 s or 10 min, and has Resume charging now. While a hold runs, the glasses skip their own 500 ms charge keep-alive to the chips, so the chips should block their charge switch. A hold only takes away one of stock's writes; it adds none.
- **Limits.** Each hold ends by itself: at its time, on Resume, when the keep-alives pause for more than 1.5 s (a cable pull, for example), on any request the gate refuses (an update running, not bonded, not connected), and after 10 minutes in total per run of keep-alives (a pause over 1.5 s starts a new run). A HOLD while one runs is refused. The glasses also refuse a hold (`UNSAFE`) when either chip's Config2 shows BlockDis on or cannot be read. The design and every limit are in [docs/battery-design.md §7](../docs/battery-design.md#7-charge-hold-tmg19-measurement-only).
- **One new patch site.** A B.W entry trampoline on stock's keep-alive (0x1061_ccf0 on 1.0.6.11), derived from 1.0.5.12 by the rebase table like every other site. The owner accepted this site on 2026-11-28 in place of the keep-alive's call site.

Status capability bit 13 is new in TMG19. Phones older than C28 reject status samples that set it, so **C27 and older must not be used with TMG19**. C28 reads 4 pages from TMG18 glasses and offers no hold there.

C28 carries two packages: TMG19, selected at every launch, and stock Strix OS 1.0.6.11. C28 cannot flash TMG18 or older; the way back to TMG18 is C27 (below).

| | |
|---|---|
| Phone build | C28: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`; Info.plist `TIOHostProfile` `ios1021`) |
| TMG19 ZIP | `StrixOS-1.0.6.11-TurboIO-TMG19-CANDIDATE-NOT-APPROVED.zip`, 9,565,064 bytes (the pinned name keeps `CANDIDATE-NOT-APPROVED`) |
| TMG19 ZIP SHA-256 | `10da1fda85e73218092d8f4c6372e319ee2c7551f9d321cfb45f52d9a4fa3ddc` |
| TMG19 ZIP MD5 | `d1d2b6d51e6ace61bf7dd53597beb10b` |
| TMG19 AP (`nuttx_ap.bin`) | 8,160,072 bytes, SHA-256 `3dd31da0172843e1fdf0197975030adace3eab6f7efcb37427917466864de3ef`, MD5 `a265050e3bbee93b4306b7342c1c6c47` |
| TMG19 BTH (`nuttx_bth.bin`) | 1,251,308 bytes, SHA-256 `8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd`, MD5 `3544eb350d4ba5b5665c34e0afa56435` (the same file as in TMG17 and TMG18) |
| AP module | 192,828 bytes |
| BTH module | 452 bytes |
| TMG19 build identity (status `build`) | `b04397b3244bbf13d3c47f413a39b615962d8d5542d633ea83ba0a0eb91262ac`, 32 bytes at AP offset 0x7b8ec6 |
| Stock ZIP | `Strix-OS-1.0.6.11-members-canonical.zip`, 9,447,267 bytes, SHA-256 `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| Each package | 17 files: 16 payloads and `OtaFileInfo.json`. Against TMG18 only `nuttx_ap.bin` and `OtaFileInfo.json` differ. The other 14 payloads are stock 1.0.6.11, byte for byte. |
| Audit | 34 AP patch sites, 3 BTH patch sites, 7 startup descriptors, stock cores `Strix OS 1.0.6` build 11 |
| Toolchain | LLVM/LLD 23.1.5 (the tree has pinned 23.1.6 since 2026-12-02; see Build) |
| Glasses must report | Strix OS 1.0.5.12 or Strix OS 1.0.6.11 |
| C28 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 447,895,753 bytes, SHA-256 `f7c1cdafc791817f6487cc4b3982a200ca4ea6f1f391c7b6ef2aa98acd6d77b7` |
| C28 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 447,846,921 bytes, SHA-256 `2507c0c54fed495997a45d95d98e30922ef88a023cba10a77c1267452d19fc8d` |
| Build commit | `8e850a5` (both IPAs); the ZIP rebuilds byte for byte from it with LLVM/LLD 23.1.5 |

The pins are in the `c28` entry of [releases.json](releases.json) and in [firmware-pins-c28.json](firmware-pins-c28.json). The firmware release label is in [firmware/RELEASE](../firmware/RELEASE).

Earlier TMG19 builds were never flashed and are not TMG19: only the ZIP in the table is.

### What was checked

- A plain build gives the pinned ZIP byte for byte, twice, and `build.py --audit` passes on it.
- The full gate with previews passed on `8e850a5`, the commit both IPAs are built from. The commit that records the IPAs changes only this file.
- A second read-only review of the changes after the first review (2026-11-29) rebuilt the ZIP byte for byte and found no firmware issue; its text findings are fixed in `8e850a5`. Earlier C28 IPAs, built from `a3655e1` before those text fixes, were never installed and are not C28.
- Host tests run the shipped decision code (`battery_hold.c`, `battery_native.c`) against a model of the stock calls: every way a hold ends, the caps (deadline, per-chip budget, total), the start race, stale state after a restart, the Config2 refusal, and no bus access on the keep-alive path. `battery_readonly_test.py` checks that no write routine is bound and that the only edit on the gauge driver is the keep-alive trampoline. `battery_hook_image_test.py` decodes the trampoline's five branches from the built AP image and finds no other branch into them.
- An independent code review (2026-11-28) rebuilt the candidate before this pass byte for byte, disassembled its AP image and found no blocking issue. This build carries its fixes: the Config2 refusal, the start-race margin, the image check and the doc corrections.
- Only the glasses could show whether charging comes back after a hold (BlockChg might have latched) and the real ParEn, BlockDis, ChgWDTEn and sign of Current. Device steps 17 to 21 covered them (below).

### Device check

[Items 17 to 21](../firmware/README.md#tmg19-device-check) in the firmware README, in order: readout only first (stop if ParEn is off, or BlockDis or ChgWDTEn is on, on either side), then a 10 s hold on a USB cable at 40 to 70 %, then charging must come back within about 30 s, and only then 60 s and 10 min. USB only, never the case.

**Run by the owner on 2026-11-30, 14:26 to 14:40, on a USB cable, with the C28 wire-log IPA (`f7c1cdaf…`) installed.** The values below are transcribed from the owner's screenshots (one per side) by another model, not read from a log.

- **Step 17, readout.** Both sides: ParEn on, BlockDis off, ChgWDTEn off. Off the cable: CHGs on, BlockChg yes. On the cable: CHGs on, BlockChg no. So the stop rule did not trigger.
- **Step 18, 10 s hold.** The owner reports the expected behaviour, with Current within ±2 mA while held. Normal charging was about 140 mA at the time, at about 90 % (above the 40 to 70 % the step asks for).
- **Steps 19 and 20, 10 min hold**, started at about 14:26 to 14:27 at 76.7 / 76.8 %:

  | Time | Current (avg) | CHGs | BlockChg | Voltage | Level |
  |---|---|---|---|---|---|
  | before | 238.7 (238.8) / 118.5 (119.2) mA | on | no | 4.301 / 4.221 V | 76.7 / 76.8 % |
  | 14:27, held | −1.9 / −1.0 mA | off | yes | 4.217 / 4.177 V | 78.1 / 77.6 % |
  | 14:30, held | +1.4 (−0.4) / +0.9 (−0.3) mA | off | yes | 4.146 / 4.139 V | 78.1 / 77.6 % |
  | 14:37, after | 118.6 / 119.3 mA | on | no | 4.229 / 4.229 V | |
  | 14:39 | 120.9 / 119.3 mA | on | no | 4.313 / 4.313 V | 81.1 / 80.7 % |

  At 14:37 "Last hold ended" said "Time up", so the hold ended by itself and charging came back with no chip write. The exact end time and how long charging took to return were not captured. Temperature rose from 30 to 31.5 °C during the hold and was 35 to 37.6 °C after charging resumed.
- **Resume.** At 14:38, "Resumed from the phone" (a hold was running when it was tapped).
- **Cable pull**, on a 60 s hold at 14:40: "Holding, 60 s left"; after the pull, the replug and Resume, "Cable removed". Pass.
- **Other page values.** Cycles 1.50 / 1.75; capacity 119.2 / 117.5 of 120 mAh; 38 days in use; voltage since last save 3.90 to 4.58 V and 3.84 to 4.58 V; temperature since last save 9 to 37 °C.

**Not captured:** the raw rows (Status, ProtAlrt, ProtStatus, ChgStat, nVChgCfg1), so this record does not show that no protection alert was raised. The owner skipped the "Time up, then an extra hold is refused" check as covered by the host tests.

The owner released the pair on 2026-12-01 after this check.

**Open, to be answered before any charge-limit feature build:**

- **238.7 mA on one side before the 10 min hold**, with AvgCurrent 238.8 mA and 4.301 V, against 118.5 mA and 4.221 V on the other side. That is about 2C for a 120 mAh cell, and about twice the other side and every later reading. The owner confirmed from the photo that it reads 238.7 mA. Why one side drew it is not known.
- **4.58 V recorded maximum on both sides** (MaxMinVolt, since the chip's last save). That is above a normal charge voltage. A hold only removes a keep-alive, so it cannot raise the voltage, but this check cannot tell whether the maximum was recorded before TMG19. The raw ProtStatus, ProtAlrt, Status and nVChgCfg1 rows would show whether a protection event was logged.

### Way back

- **C27 + TMG18, the previous release** (tags `app/c27` and `fw/tmg18`). Install C27 over the existing app, then flash TMG18 from it straight away: C27 rejects TMG19's status samples. TMG18 ZIP SHA-256 `8a2e681b18a0a491758c14ca023a1e9583b6796b06fcc1f9698c8d04c8a037d5`; after the flash the build identity reads `df792909938178c4d410aacbfc472311a6e1a84757627655759ea58c6b2d8b24`.
- **Stock Strix OS 1.0.6.11, from C28.** Pick it in the wizard.

The steps and their costs are in [Going back](OTA.md#going-back) in OTA.md.

### Build

1. Set `TURBO_APP1021` in `$TURBO_INPUTS/package.env`.
2. Run the gate with no cache: `bash scripts/turbo-gate.sh --release` (`--candidate` skips the previews and the release-only firmware stages).
3. Package: `bash scripts/turbo-package.sh --host 1021-full --wire-log <label>`. It writes `TurboIO-local-only.ipa` to a new directory and installs nothing. It refuses either ZIP unless its size and SHA-256 match `releases.json`.

**Toolchain.** TMG19 was built with LLVM/LLD 23.1.5. Homebrew replaced it with 23.1.6 on 2026-12-01, and on the owner's decision of 2026-12-02 the tree is pinned to 23.1.6 from TMG20 on; earlier tags are not rebuilt here. Rebuilt with 23.1.6, the TMG19 sources give a ZIP that differs from the released one (SHA-256 `fd1c35d73989a68190791a5ba52a33051c5a02c726ea2f26cb6c641a2c1e3f3f` instead of `10da1fda…`) only in the 32-byte build identity at AP offset 0x7b8ec6 (it hashes the toolchain version) and in `OtaFileInfo.json`, which records the AP's hashes. The released TMG19 ZIP, its hash in `releases.json` and the phone's checks of it are unchanged.

### Flash

Follow [OTA.md](OTA.md): "Flash", then "After the flash". If the phone refuses, read "If the gate refuses".

## Previous release: C27 + TMG18

Released on 2026-11-28 with the tags `app/c27` and `fw/tmg18`; C28 + TMG19 replaces it. The owner flashed TMG18 on 2026-11-28 with a C27 wire-log build installed and reported that the Battery page looks about right. Its own way back was C26 + TMG17 (tags `app/c26` and `fw/tmg17`; TMG17 ZIP SHA-256 `dab9cdbde8b5a29eb0f481b062ed3f82af4b56941eac8438d212dee3ffabae01`, build identity after the flash `3906e459b7835660d61f61713af446b80cd4502552fc555d35337600e58f618c`).

The released phone build is the wire-log IPA in the table, SHA-256 `b28d99c25e46aafb3684076ba411b58331696347c697b12ef2accab722f77878`, built from `6bc1504`. The C27 wire-log build on the owner's phone during the device check was packaged before the branch was rebased onto main `4ac4097`, so it is not the released IPA (SHA-256 `18fb1de15f5c8bce6f1779b3e429a4880ec874efb2fdf65241a1fb7ff2d42d8a`); its battery code and pins are the same. The firmware ZIP is the same file in both: the rebased tree rebuilds it byte for byte.

TMG18 is TMG17 with a read-only battery readout:

- **The Battery page.** C27 adds Turbo › Glasses › Battery. For each temple it shows cycles, capacity, level, voltage, current, temperature and time in use, the voltage and temperature ranges since the chip's last save, and the raw register words. Nothing is read until the page asks.
- **How it reads.** The phone asks for one page of one gauge at a time; the glasses read up to eight registers of that MAX17335 with stock's own read routine and send back the raw words. A full readout is 2 chips × 4 pages, 28 registers. A page ends at the first read that fails, and the phone asks nothing more of a side whose first page read nothing, so a dead gauge costs one bus timeout per side per readout.
- **Read only.** The firmware binds four stock gauge symbols (a raw register read, the ship-mode check and the two chip records) and no write routine, write-protect switch or setter. `firmware/tests/battery_readonly_test.py` checks this, and the gate runs it in every mode. The design is in [docs/battery-design.md](../docs/battery-design.md).
- **Works under the lock.** The battery request is handled right after the lock's own requests, so the page also works while the PIN lock is up.

The lock screens, the PIN rules, the menus, the Bluetooth image and the OTA flow are unchanged from TMG17. Status capability bit 12 is new in TMG18; phones older than C27 reject status samples that set it, so **C26 and older must not be used with TMG18**. C27 also says what the TMG package replaces in its firmware picker: the AP and Bluetooth cores.

C27 carries two packages and the wizard picks one: TMG18, selected at every launch, and stock Strix OS 1.0.6.11. C27 cannot flash TMG17 or older.

| | |
|---|---|
| Phone build | C27: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`; Info.plist `TIOHostProfile` `ios1021`) |
| TMG18 ZIP | `StrixOS-1.0.6.11-TurboIO-TMG18-CANDIDATE-NOT-APPROVED.zip`, 9,564,003 bytes (the pinned name keeps `CANDIDATE-NOT-APPROVED`) |
| TMG18 ZIP SHA-256 | `8a2e681b18a0a491758c14ca023a1e9583b6796b06fcc1f9698c8d04c8a037d5` |
| TMG18 ZIP MD5 | `6e8538d7a1de49c16f0e58b3ee8422c8` |
| TMG18 AP (`nuttx_ap.bin`) | 8,158,664 bytes, SHA-256 `c49dfef20330843f0af35b6b259b8a3c32ebb8785bf884ea3ae84c18fd08ca11`, MD5 `45a0579c34630819720c6d26d80202e5` |
| TMG18 BTH (`nuttx_bth.bin`) | 1,251,308 bytes, SHA-256 `8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd`, MD5 `3544eb350d4ba5b5665c34e0afa56435` (the same file as in TMG17) |
| AP module | 191,420 bytes |
| BTH module | 452 bytes |
| TMG18 build identity (status `build`) | `df792909938178c4d410aacbfc472311a6e1a84757627655759ea58c6b2d8b24`, 32 bytes at AP offset 0x7b8986 |
| Stock ZIP | `Strix-OS-1.0.6.11-members-canonical.zip`, 9,447,267 bytes |
| Stock ZIP SHA-256 | `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| Each package | 17 files: 16 payloads and `OtaFileInfo.json`. The two differ only in `nuttx_ap.bin`, `nuttx_bth.bin` and `OtaFileInfo.json`. The other 14 payloads are stock 1.0.6.11, byte for byte. Against TMG17 only `nuttx_ap.bin` and `OtaFileInfo.json` differ. |
| Audit | 33 AP patch sites, 3 BTH patch sites, 7 startup descriptors, stock cores `Strix OS 1.0.6` build 11 |
| Toolchain | LLVM/LLD 23.1.5 |
| Glasses must report | Strix OS 1.0.5.12 or Strix OS 1.0.6.11 |
| C27 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 447,886,760 bytes, SHA-256 `b28d99c25e46aafb3684076ba411b58331696347c697b12ef2accab722f77878` |
| C27 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 447,836,808 bytes, SHA-256 `6b7e3d0570b0b88e796d752decd97338479e24fb5eaeb736a38f7036b01276fc` |
| Build commit | `6bc1504` (both IPAs); the ZIP rebuilds byte for byte from it |

The pins are in the `c27` entry of `releases.json` and in `firmware-pins-c27.json` at the tag `app/c27`. The firmware release label is in `firmware/RELEASE` at the tag `fw/tmg18`.

Never flash the first TMG18 ZIP, built before the review fixes (SHA-256 `ba0c69eb5267338f32cd28cd863bbb3cf748e9f537e88acff8a9fe4ffa446894`, 9,564,004 bytes). No phone build was installed with it. Only the ZIP in the table is TMG18.

### What was checked

- After the rebase onto main `4ac4097`, a plain build gives the pinned ZIP byte for byte, and `build.py --audit` passes on it.
- The full gate with previews passed on `c27(9)` (`4762fc7`; only this file differs from `6bc1504`). The full gate passed again on the commit that records this release text; the commits after `6bc1504` change docs and `tools/phone_pins.py` only, and no string, pin or UI.
- The host tests drive the firmware's read loop with a fake bus (a failing read ends the page; a dead chip costs one read per page; ship mode) and the phone's decoder and page logic (a dead side is skipped after its first page; reset and inverted ranges show no value). Each new test fails against the code before the review fixes.
- In the emulator, TMG18 answered all 16 battery requests with a correct reply in about 0.3 s each; the emulated gauge's words decoded to the values the model holds. The emulator is not the glasses.
- `tools/phone_pins.py` builds the phone pins from this ZIP for the 1.0.21 full host (release `c27`), and refuses the first TMG18 ZIP by its SHA-256.

### Device check

The owner flashed TMG18 on 2026-11-28 with the C27 wire-log build installed and reported that the Battery page looks about right. The other TMG18 items are [items 14 to 16](../firmware/README.md#device-check) in the firmware README.

**Not reported:** the capacity and cycle values of both sides, and the sign of Current on and off the charger.

## Earlier releases

Each release has annotated tags: `app/cN` for the phone build, `fw/tmgN` for the firmware. The tag message gives the build commit, the IPA or ZIP hash and the device status. Flash steps for older releases are in the git history of [OTA.md](OTA.md). Notes up to late October are in [docs/CHANGELOG.md](../docs/CHANGELOG.md), which is frozen.

| Phone | Host | Firmware | Stock base | ZIP SHA-256 | Tags |
|---|---|---|---|---|---|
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

C14 to C27 have left `releases.json`; their entries are in git history. C22 and C23, with firmware TMG13 and TMG14, were device candidates for the lock and are not tagged. C25, with firmware TMG16, was built and packaged on 2026-11-23 but never installed or tagged. C11 is tagged `app/c11` (paired with `fw/tmg7`). Firmware TMG2 to TMG7 are tagged `fw/tmg2` to `fw/tmg7`:

| Firmware tag | Phone | Stock base | ZIP SHA-256 |
|---|---|---|---|
| `fw/tmg7` | C11 | 1.0.5.5 | `6b06d0dd3124ac1f86c91e0879908f9bfe129a2051cf0b619d5b0b664bc3c0aa` |
| `fw/tmg6` | C10 | 1.0.5.5 | `a134c0f9d8550cdd5b53559e4857e27ca92ec8b168543d2c357cbc1e3fbe4d6e` |
| `fw/tmg5` | C9 | 1.0.5.5 | `6705bf4d164178943018d55ac882cf796bbc255f186d0be509ecb2f798ede0ef` |
| `fw/tmg4` | C8 | 1.0.5.5 | `aa387b37ece2092d50721bcc3409984f7bd0d650aad4b7b249aceba515161126` |
| `fw/tmg3` | C6 | 1.0.5.5 | `45595fe26086aaeb64e4eaa1243d09f2a7ec8388d52661d34a0c439bbd6de274` |
| `fw/tmg2` | C1 to C5 | 1.0.5.5 | `6ae710233feec65e23816f4c89e75584de5f1abdde1f0aa8d74c4a3535ca8473` |

Flash only a ZIP whose SHA-256 matches its tag. Never use a superseded ZIP; the tag notes name them.

Never flash the first TMG17 ZIP, built before the fix in tmg17(2) (SHA-256 `dbe8cfbb7e8733ffea62f144211bd3a0ac0716f61d6f94c7c31414760d1b7b87`, 9,563,065 bytes); only the ZIP in the table is TMG17.

Never flash the superseded TMG9 ZIP built before review round 1 (the `fw/tmg9` tag message names it). For TMG9, use only the ZIP in the table.

## Not included

No personal cookies, keys, signing material, private logs or phone backups. Original source follows the repository license. Third-party rights are unchanged.
