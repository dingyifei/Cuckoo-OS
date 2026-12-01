# Turbo IO releases

These are unofficial, high-risk builds. Flash only if you are a developer and accept that recovery is not guaranteed. No merged or personally signed IPA is published.

This file is the single release record. The full hashes of the released firmware ZIPs and phone IPAs are kept here. The other READMEs and the flash guide name the pair, give at most the firmware ZIP's SHA-256 and link here.

## Candidate: C28 + TMG19 (measurement build, not yet accepted)

Not released and not tagged. The owner flashed TMG19 on 2026-11-30 for the device check; the results are under [Device check (TMG19)](#device-check-tmg19), and the owner has not accepted the pair. The tags `app/c28` and `fw/tmg19` come only after the owner has flashed the pair and accepts it. Until then C27 + TMG18 (below) is the current release and the way back.

TMG19 is TMG18 plus a measurement tool for the charge-limit study. It writes nothing to the battery chips:

- **More registers.** The Battery page reads 6 pages per side instead of 4: 45 registers in all. New on the page: average current, parallel mode (ParEn), discharge block (BlockDis), charge watchdog (ChgWDTEn), the charge switch (CHGs) and BlockChg, per side.
- **Charge hold.** A new section, "Measurement: hold charging", holds charging for 10 s, 60 s or 10 min, and has Resume charging now. While a hold runs, the glasses skip their own 500 ms charge keep-alive to the chips, so the chips should block their charge switch. A hold only takes away one of stock's writes; it adds none.
- **Limits.** Each hold ends by itself: at its time, on Resume, when the keep-alives pause for more than 1.5 s (a cable pull, for example), on any request the gate refuses (an update running, not bonded, not connected), and after 10 minutes in total per run of keep-alives (a pause over 1.5 s starts a new run). A HOLD while one runs is refused. The glasses also refuse a hold (`UNSAFE`) when either chip's Config2 shows BlockDis on or cannot be read. The design and every limit are in [docs/battery-design.md §7](../docs/battery-design.md#7-charge-hold-tmg19-measurement-only).
- **One new patch site.** A B.W entry trampoline on stock's keep-alive (0x1061_ccf0 on 1.0.6.11), derived from 1.0.5.12 by the rebase table like every other site. The owner accepted this site on 2026-11-28 in place of the keep-alive's call site.

Status capability bit 13 is new in TMG19. Phones older than C28 reject status samples that set it, so **C27 and older must not be used with TMG19**. C28 reads 4 pages from TMG18 glasses and offers no hold there.

C28 carries two packages: TMG19, selected at every launch, and stock Strix OS 1.0.6.11. C28 cannot flash TMG18 or older; the way back to TMG18 is C27 (below).

| | |
|---|---|
| Phone build | C28: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`; Info.plist `TIOHostProfile` `ios1021`) |
| TMG19 ZIP | `StrixOS-1.0.6.11-TurboIO-TMG19-CANDIDATE-NOT-APPROVED.zip`, 9,565,064 bytes |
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
| Toolchain | LLVM/LLD 23.1.5 |
| Glasses must report | Strix OS 1.0.5.12 or Strix OS 1.0.6.11 |
| C28 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 447,895,753 bytes, SHA-256 `f7c1cdafc791817f6487cc4b3982a200ca4ea6f1f391c7b6ef2aa98acd6d77b7` |
| C28 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 447,846,921 bytes, SHA-256 `2507c0c54fed495997a45d95d98e30922ef88a023cba10a77c1267452d19fc8d` |
| Build commit | `8e850a5` (both IPAs); the ZIP rebuilds byte for byte from it |

The pins are in the `c28` entry of [releases.json](releases.json) and in [firmware-pins-c28.json](firmware-pins-c28.json). The firmware release label is in [firmware/RELEASE](../firmware/RELEASE).

Earlier TMG19 builds were never flashed and are not TMG19: only the ZIP in the table is.

### What was checked (TMG19)

- A plain build gives the pinned ZIP byte for byte, twice, and `build.py --audit` passes on it.
- The full gate with previews passed on `8e850a5`, the commit both IPAs are built from. The commit that records the IPAs changes only this file.
- A second read-only review of the changes after the first review (2026-11-29) rebuilt the ZIP byte for byte and found no firmware issue; its text findings are fixed in `8e850a5`. Earlier C28 IPAs, built from `a3655e1` before those text fixes, were never installed and are not C28.
- Host tests run the shipped decision code (`battery_hold.c`, `battery_native.c`) against a model of the stock calls: every way a hold ends, the caps (deadline, per-chip budget, total), the start race, stale state after a restart, the Config2 refusal, and no bus access on the keep-alive path. `battery_readonly_test.py` checks that no write routine is bound and that the only edit on the gauge driver is the keep-alive trampoline. `battery_hook_image_test.py` decodes the trampoline's five branches from the built AP image and finds no other branch into them.
- An independent code review (2026-11-28) rebuilt the candidate before this pass byte for byte, disassembled its AP image and found no blocking issue. This build carries its fixes: the Config2 refusal, the start-race margin, the image check and the doc corrections.
- Not checked anywhere but on the glasses: whether charging comes back after a hold (BlockChg may latch), and the real ParEn, BlockDis, ChgWDTEn and sign of Current. Those are device steps 17 to 21.

### Device check (TMG19)

[Items 17 to 21](../firmware/README.md#tmg19-device-check-candidate-not-released) in the firmware README, in order: readout only first (stop if ParEn is off, or BlockDis or ChgWDTEn is on, on either side), then a 10 s hold on a USB cable at 40 to 70 %, then charging must come back within about 30 s, and only then 60 s and 10 min. USB only, never the case.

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

**Open:** the 238.7 mA before the 10 min hold on one side (about twice the other side and the later readings) and the 4.58 V maximum on both sides.

### Way back (TMG19)

- **C27 + TMG18, the current release** (tags `app/c27` and `fw/tmg18`). Install C27 over the existing app, then flash TMG18 from it straight away: C27 rejects TMG19's status samples. TMG18 ZIP SHA-256 `8a2e681b18a0a491758c14ca023a1e9583b6796b06fcc1f9698c8d04c8a037d5`; after the flash the build identity reads `df792909938178c4d410aacbfc472311a6e1a84757627655759ea58c6b2d8b24`.
- **Stock Strix OS 1.0.6.11, from C28.** Pick it in the wizard.

## Current release: C27 + TMG18

Released with the tags `app/c27` and `fw/tmg18`. The owner flashed TMG18 on 2026-11-28 with a C27 wire-log build installed and reported that the Battery page looks about right (see [Device check](#device-check)). The previous release, C26 + TMG17, is the way back (see [Way back](#way-back)).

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

### Way back

- **C26 + TMG17, the previous release** (tags `app/c26` and `fw/tmg17`). Install C26 over the existing app, then flash TMG17 from it straight away. Do not keep C26 on the phone with TMG18 on the glasses. TMG17 ZIP SHA-256 `dab9cdbde8b5a29eb0f481b062ed3f82af4b56941eac8438d212dee3ffabae01`; after the flash the build identity reads `3906e459b7835660d61f61713af446b80cd4502552fc555d35337600e58f618c`.
- **Stock Strix OS 1.0.6.11, from C27.** Pick it in the wizard.

The steps and their costs are in [Going back](OTA.md#going-back) in OTA.md.

### Build

1. Set `TURBO_APP1021` in `$TURBO_INPUTS/package.env`.
2. Run the gate: `bash scripts/turbo-gate.sh`.
3. Package: `bash scripts/turbo-package.sh --host 1021-full --wire-log <label>`. It writes `TurboIO-local-only.ipa` to a new directory and installs nothing. It refuses either ZIP unless its size and SHA-256 match `releases.json`.

### Flash

Follow [OTA.md](OTA.md): "Flash", then "After the flash". If the phone refuses, read "If the gate refuses".

## Previous release: C26 + TMG17

Released on 2026-11-26; C27 + TMG18 replaces it. C26 was installed on the owner's phone on 2026-11-24 and TMG17 was flashed from it; the owner accepted the pair on 2026-11-26. The release tags are `app/c26` and `fw/tmg17`. Its own way back was C24 + TMG15 (tags `app/c24` and `fw/tmg15`; TMG15 ZIP SHA-256 `206d19f1bfb4b97f37826ed18c288c975e17ca83a066ad7d00a275c1be697d49`, build identity after the flash `429943006439d62a611dc7b1af758c2912e7d5190bc1ed5ba2e0372c748f6d26`).

TMG16 and C25 were never tagged: they were built and packaged on 2026-11-23 but never installed. TMG17 contains everything in TMG16.

TMG17 is TMG15 with two rounds of lock changes:

- **TMG16: a new PIN screen.** It follows the design system. The digit being entered is drawn large over a short bar. Entered digits show as dots and empty places as short bars. The time and battery are at the top, and a hint replaces them for 3 s after every turn or press. The other lock screens (wrong PIN, waiting, use the phone, the wrong-tries notice, "Unlocked") show one line in the middle and one at the bottom. It also fixes a misdrawn bar: TMG15 handed the stock drawing code a buffer it read from the wrong address.
- **TMG17: Do Not Disturb.** On TMG15 and TMG16, with Do Not Disturb on, every PIN screen went dark about 3 s after it lit. Now the lock holds the screen on while a PIN screen is lit, and puts its screen back on top of Do Not Disturb's overlay instead of closing. The lock's own timers still end it: PIN entry goes dark 30 s after the last turn or press. Without Do Not Disturb the screens and timings are as in TMG16, except that a long PIN entry no longer blinks off when stock's 15 s screen timeout comes.
- **TMG17: the wrong-tries notice goes dark.** "N wrong tries since last unlock" goes dark 30 s after it was shown or last touched, and stays dark. The next press or turn shows it again, and a press then dismisses it. Before, the lock lit the panel again each time stock turned it off.

The Bluetooth image, the PIN rules, the phone protocol and the lock record are unchanged from TMG15. The phone code of C26 is C24's apart from the pins, the release name and one developer row in Music, now labelled "Copy callback log". The page Turbo › Glasses › Glasses lock is the one C24 added.

C26 carries two packages and the wizard picks one: TMG17, selected at every launch, and stock Strix OS 1.0.6.11. C26 cannot flash TMG15 or TMG16.

| | |
|---|---|
| Phone build | C26: RayNeo AI 1.0.21 (1), full host (`--host 1021-full`; Info.plist `TIOHostProfile` `ios1021`) |
| TMG17 ZIP | `StrixOS-1.0.6.11-TurboIO-TMG17-CANDIDATE-NOT-APPROVED.zip`, 9,563,076 bytes (the pinned name keeps `CANDIDATE-NOT-APPROVED`) |
| TMG17 ZIP SHA-256 | `dab9cdbde8b5a29eb0f481b062ed3f82af4b56941eac8438d212dee3ffabae01` |
| TMG17 ZIP MD5 | `dc804a1ca2a9bc36fccc9bca6483ff9a` |
| TMG17 AP (`nuttx_ap.bin`) | 8,157,000 bytes, SHA-256 `cca3cb6b6301f9aa08499d872c1ceaf4a774a78651bc275b9e4881141ddbdfaa`, MD5 `b652fe12cc50ab2d8081c8b0b442eb7f` |
| TMG17 BTH (`nuttx_bth.bin`) | 1,251,308 bytes, SHA-256 `8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd`, MD5 `3544eb350d4ba5b5665c34e0afa56435` (the same file as in TMG15) |
| AP module | 189,756 bytes at 0x10929204 |
| BTH module | 452 bytes at 0x0c131620 |
| TMG17 build identity (status `build`) | `3906e459b7835660d61f61713af446b80cd4502552fc555d35337600e58f618c`, 32 bytes at AP offset 0x7b8332 |
| Stock ZIP | `Strix-OS-1.0.6.11-members-canonical.zip`, 9,447,267 bytes |
| Stock ZIP SHA-256 | `5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e` |
| Each package | 17 files: 16 payloads and `OtaFileInfo.json`. The two differ only in `nuttx_ap.bin`, `nuttx_bth.bin` and `OtaFileInfo.json`. The other 14 payloads are stock 1.0.6.11, byte for byte. |
| Audit | 33 AP patch sites, 3 BTH patch sites, 7 startup descriptors, stock cores `Strix OS 1.0.6` build 11 |
| Toolchain | LLVM/LLD 23.1.5 |
| Glasses must report | Strix OS 1.0.5.12 or Strix OS 1.0.6.11 |
| C26 IPA, wire log (`--host 1021-full --wire-log`) | `TurboIO-local-only.ipa`, 447,869,301 bytes, SHA-256 `3242ef6848790dd8e084e27f4a0fc2d510f3b48bb7ca3d373a1744cb9bdccff7` |
| C26 IPA, plain (`--host 1021-full`) | `TurboIO-local-only.ipa`, 447,823,641 bytes, SHA-256 `a6c43dcd5a1a57e7bcef0fb27d70fb56ced5a2e6f0aa84806b7389a1582caff9` |
| Build commit | `fdf1b8b` (both IPAs and the ZIP) |

The pins are in the `c26` entry of [releases.json](releases.json) and in [firmware-pins-c26.json](firmware-pins-c26.json). The firmware release label is in [firmware/RELEASE](../firmware/RELEASE). What the lock does is in [firmware/README.md](../firmware/README.md) and [docs/lock-design.md](../docs/lock-design.md).

Never flash the first TMG17 ZIP, built before the fix in tmg17(2) (SHA-256 `dbe8cfbb7e8733ffea62f144211bd3a0ac0716f61d6f94c7c31414760d1b7b87`, 9,563,065 bytes). No commit referenced it. Only the ZIP in the table is TMG17.

The packager writes `TIOHostProfile = ios1021` into Info.plist. That key is the only thing that separates the full build from the download-only 1.0.21 build (`ios1021-download`); a 1.0.21 app without it is treated as download-only. There is no arming: one confirmation in the wizard allows one transfer. An arm record left on the phone by C20 is never read.

### What was checked

- The full gate with previews passed on the release commit, `fdf1b8b`.
- A plain build and a `--repin` build give the same ZIP, byte for byte. `build.py --audit` passes on it: both images differ from stock only at the pinned sites and in the appended modules.
- The host lock tests cover the screen-on hold over every way out of a lock screen, the move back on top of the Do Not Disturb overlay, and the notice timeout. Five deliberate source breaks each fail them.
- In the emulator, TMG16 with Do Not Disturb on closed the PIN screen about 3 s after it lit, as the owner saw on TMG15. TMG17 kept the PIN screen up and unlocked with the right PIN. Without Do Not Disturb, TMG17's screens matched TMG16's. The notice went dark after 30 s and came back on the next press. The emulator is not the glasses.
- `tools/phone_pins.py` builds the phone pins from this ZIP for the 1.0.21 full host (release `c26`).

### Device check

The checks in [firmware/README.md](../firmware/README.md#device-check) up to item 10 passed on TMG15 with C24 on 2026-11-23. The owner has run TMG17 with C26 since the flash and accepted it on 2026-11-26, confirming the items added for TMG16 and TMG17 (the new PIN screen, PIN entry with Do Not Disturb on, the wrong-tries notice going dark) and the "Stay unlocked while worn" switch. One report from 2026-11-25 is open: the glasses locked while worn (see Known limits in the firmware README).

## Earlier releases

Each release has annotated tags: `app/cN` for the phone build, `fw/tmgN` for the firmware. The tag message gives the build commit, the IPA or ZIP hash and the device status. Flash steps for older releases are in the git history of [OTA.md](OTA.md). Notes up to late October are in [docs/CHANGELOG.md](../docs/CHANGELOG.md), which is frozen.

| Phone | Host | Firmware | Stock base | ZIP SHA-256 | Tags |
|---|---|---|---|---|---|
| C24 | 1.0.21 (1) full | TMG15, or stock 1.0.6.11 | 1.0.6.11 | `206d19f1bfb4b97f37826ed18c288c975e17ca83a066ad7d00a275c1be697d49` | `app/c24`, `fw/tmg15` |
| C21 | 1.0.21 (1) full | TMG12, or stock 1.0.6.11 | 1.0.6.11 | `3abc73ffff78d890a49a0c148c64eef6a8577458bb0d759fca1b032bc031e373` | `app/c21`, `fw/tmg12` |
| C20 | 1.0.21 (1) full | TMG12 | 1.0.6.11 | `3abc73ffff78d890a49a0c148c64eef6a8577458bb0d759fca1b032bc031e373` | `app/c20`, `fw/tmg12` |
| C18 | 1.0.11 (259) full | TMG11 | 1.0.5.12 | `edb73a6458b80e57e9bdcb0c1cd068c040b945702c1f096be4b187013cf334e1` | `app/c18`, `fw/tmg11` |
| C17 | 1.0.11 (259) full | TMG9 (rollback from TMG10) | 1.0.5.5 | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | none |
| C16 | 1.0.11 (259) full | TMG10 | 1.0.5.12 | `4a5973636329e8863a8ab7aaea4050a35d964916c3b125f63242b384e018cb6c` | `app/c16`, `fw/tmg10` |
| C14, C15 | 1.0.7 (230); 1.0.11 (259) full | TMG9 | 1.0.5.5 | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | none |
| C13 | 1.0.7 (230) | TMG9 | 1.0.5.5 | `def1afe2d5fdc7473147d34bd158fef3965685d1e1f57343c3753a556a7045cd` | `app/c13`, `fw/tmg9` |
| C12 | 1.0.7 (230) | TMG8 | 1.0.5.5 | `effb10b86ef7064c02512b3f3671284ea40de6349c556383eacf70f09791fbd6` | `app/c12`, `fw/tmg8` |

C14 to C26 have left `releases.json`; their entries are in git history. C22 and C23, with firmware TMG13 and TMG14, were device candidates for the lock and are not tagged. C25, with firmware TMG16, was built and packaged on 2026-11-23 but never installed or tagged. C11 is tagged `app/c11` (paired with `fw/tmg7`). Firmware TMG2 to TMG7 are tagged `fw/tmg2` to `fw/tmg7`:

| Firmware tag | Phone | Stock base | ZIP SHA-256 |
|---|---|---|---|
| `fw/tmg7` | C11 | 1.0.5.5 | `6b06d0dd3124ac1f86c91e0879908f9bfe129a2051cf0b619d5b0b664bc3c0aa` |
| `fw/tmg6` | C10 | 1.0.5.5 | `a134c0f9d8550cdd5b53559e4857e27ca92ec8b168543d2c357cbc1e3fbe4d6e` |
| `fw/tmg5` | C9 | 1.0.5.5 | `6705bf4d164178943018d55ac882cf796bbc255f186d0be509ecb2f798ede0ef` |
| `fw/tmg4` | C8 | 1.0.5.5 | `aa387b37ece2092d50721bcc3409984f7bd0d650aad4b7b249aceba515161126` |
| `fw/tmg3` | C6 | 1.0.5.5 | `45595fe26086aaeb64e4eaa1243d09f2a7ec8388d52661d34a0c439bbd6de274` |
| `fw/tmg2` | C1 to C5 | 1.0.5.5 | `6ae710233feec65e23816f4c89e75584de5f1abdde1f0aa8d74c4a3535ca8473` |

Flash only a ZIP whose SHA-256 matches its tag. Never use a superseded ZIP; the tag notes name them.

Never flash the superseded TMG9 ZIP built before review round 1 (the `fw/tmg9` tag message names it). For TMG9, use only the ZIP in the table.

## Not included

No personal cookies, keys, signing material, private logs or phone backups. Original source follows the repository license. Third-party rights are unchanged.
