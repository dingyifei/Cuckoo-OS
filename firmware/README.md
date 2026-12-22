# Cuckoo OS firmware

> **TMG27 is released** (2026-12-19, tag `fw/tmg27`, paired with `app/c41`). It is the first Cuckoo OS firmware on 1.0.7.22: the 1.0.7.22 port of TMG26 (the flash copy, the recovery backup's status word, the TMG25 music controls and Do Not Disturb overlay) with the backup refresh (`src/recovery-v1`), the Bluetooth-core head-motion module (`bth` in `build-inputs.json`) and its read-only readout, the worn-lock fix, the read-only wear-chip probe, the glasses shell's read-only Tier A commands (`src/shell-v1`, caps bit 22), the Live Rewind lock rule, the rule that locking ends a Muse voice turn, the recorder list guard, the skipped notification cards, the tuner, the text size, fast knob turns, the street map without a route and the navigation resume rule. C41 goes on the phone first: older phone builds refuse the status bits TMG27 adds ([status-bits.json](status-bits.json)). Its ZIP and hashes are in [RELEASE.md](../ios-addon/RELEASE.md#c41--tmg27-cuckoo-os-on-strix-os-10722). The release notes below still describe TMG26 and the 1.0.6.11 base, not TMG27.

The source for the patched Strix OS firmware of the RayNeo iO glasses. The build compiles a module, links it into stock `nuttx_ap.bin` at the patch sites pinned in `build-inputs.json` (`editCount`) and packs the result with the other stock payloads, unchanged, into an OTA ZIP.

There is one tree. The release label is the single line in [`RELEASE`](RELEASE). `build.py` names the ZIP from it, and `tools/phone_pins.py` requires a phone package under that label to be the tree's pinned ZIP. A phone package under any other label is checked against its own release tag `fw/<label>` (its ZIP, and its Bluetooth image when the tag pins one), so a new label in `RELEASE` never breaks the pins of a release already on the phone. Each released firmware is an annotated git tag `fw/tmgN`. Run `git show fw/tmgN` to see its ZIP hash and paired phone build. Release history lives in those tags, in git history and in [docs/CHANGELOG.md](../docs/CHANGELOG.md).

Agents never flash. The owner flashes, with the steps in [OTA.md](../ios-addon/OTA.md).

**C40 carries no firmware of ours.** It was released on 2026-12-18 (tag `app/c40`, no `fw/` tag) and flashes RayNeo's unchanged Strix OS 1.0.7.22, for RayNeo AI 1.0.37. The owner's glasses ran stock 1.0.7.22 from 2026-12-18 and run TMG27 since 2026-12-19. TMG27 is the last released firmware of ours; C40 can't flash it. Its record is in [RELEASE.md](../ios-addon/RELEASE.md#c40-the-recorder-and-stock-flasher).

## Release notes and device checks

<a id="tmg26-device-check"></a>
<a id="tmg25-device-check"></a>
<a id="tmg24-device-check"></a>
<a id="tmg23-device-check"></a>
<a id="tmg19-device-check"></a>
<a id="do-not-disturb-in-our-art-style-tmg25"></a>

What each firmware adds, its known limits and its device check are in its section of the [release record](../ios-addon/RELEASE.md), under "Firmware notes". TMG12 to TMG19 are [together](../ios-addon/RELEASE.md#firmware-notes-tmg12-to-tmg19).

## The lock

What the lock does, its record, its Bluetooth patch sites and what was checked are in [docs/lock-design.md](../docs/lock-design.md#13-the-lock-in-the-releases). Its limits are under [Known limits](#known-limits).

## Known limits

The lock is for honest people. It stops someone nearby from picking the glasses up and using them as you. It does not resist deliberate effort.

- Any phone that pairs with the glasses and runs the addon can unlock them.
- A feature started from the paired phone still starts on locked glasses. The glasses microphone does not open and nothing shows through the lock screen.
- With "Stay unlocked while worn" on, unfolded glasses that keep moving (in a bag, in a moving car) do not idle-lock.
- The clock is trusted only after the phone has set it since the last power-off. Until then every unfold and every screen-on locks again, and after three wrong tries the glasses ask for the phone instead of starting a wait.
- With "Stay unlocked while worn" on, the owner reported once (2026-11-25, TMG17 with C26) that the glasses locked while worn. No firmware cause was found. The phone switches head motion on once per connection and does not retry, so worn detection can stay off after the glasses restart until the phone reconnects.
- A phone that has never seen the glasses unlocked asks them once whether they have the lock. That path is covered by a host test only.

These TMG12 limits still apply:

- If the menu's arming check fails (trace event 141), the menu stays unarmed. The carousel does not animate, but the build still advertises and is confirmed, so the fix is a reflash. Event 142 means the menu's canary word was overwritten; the menu then reads as unarmed.
- With event 141 result 4, stock logs a warning at each step and show while the selection is past index 7, and a press there launches nothing.
- The Light line keeps showing the last bucket after the sensor stops.
- The phone status shows the LVGL heap total as not available.
- The first "UI heap" interval after the Sensors page opens can be shorter than a second.
- The Turbo Display page has no top-app check. Behind an app that opens without hiding the menu, the page stays until its deadline (60, 120 or 300 s).

## Stock offsets, roles and the build identity

Every stock offset the tree uses is named in [`src/stock_layout.h`](src/stock_layout.h) and proven by `tests/stock_layout_test.py`: each value has at least one witness in the stock image, and two take their second witness from an emulator read of unmodified stock (run-time records).

An edit's `role` in `build-inputs.json` is a key as well as a label: the baseline rebase tables, `baseline/tmg3-build-inputs.json`, `tools/rebase_derive.py` and several tests look edits up by it. So a role keeps its words even when they turn out wrong. One does: the raw edit at 0x106a44b0, role "Carousel item count 7 to 13", changes `movs r1,#8` (`0821`) to `movs r1,#14` (`0e21`), so the carousel's item count goes from 8 to 14.

The build identity is 32 bytes in the AP. It hashes `build.py`, `link.ld`, `trampolines.S`, `ImageWireFormat.h`, every `.c`, `.h`, `.inc` and `.S` file under `src/` and `include/` (test files excepted) and every unit listed under `sources` and `extras` (so `src/font-v1/font_test.c`, which is compiled into the module, is in it). The Bluetooth module (`bth-v1/`) is not in it: its own output pins cover it. A plain build and a `--repin` build of the release tree give the same ZIP. There is no identity carry-over: `build.py` is always hashed as it is, and `build.py` refuses a `build-inputs.json` that still has `identityCarryOver`.

## Build

You need:

- `TURBO_INPUTS` exported in every shell. It is the folder with the release ZIPs, the stock files and `package.env`. `scripts/turbo-gate.sh` exports it for its own stages; a direct run of `test.py` or of a test in `firmware/tests/` does not.
- Docker with Compose (OrbStack on the owner's Mac). The firmware is compiled and linked only in the pinned toolchain container, LLVM/LLD 23.1.6; see [Toolchain](#toolchain). The image has no `llvm-objdump`, so no tool here may need one. The host needs Python 3 for `build.py --show`, `--audit` and the checks, and no package manager.
- The stock ZIP of the tree's base. Get its path from `build.py --show stock-zip`; never type it by hand. For 1.0.6.11 it is a canonical ZIP of the stock members under `$TURBO_INPUTS`, made by `tools/stock_zip.py`.

Build and audit:

```sh
export TURBO_INPUTS=<the inputs folder>
R=$(git rev-parse --show-toplevel)
FW=$R/firmware
STOCK=$(python3 -I "$FW/build.py" --show stock-zip)
ZIP=$(python3 -I "$FW/build.py" --show archive-name)
D=$(mktemp -d)
python3 -I "$FW/tools/rebase_apply.py" --check --stock "$STOCK"
bash "$FW/toolchain/build.sh" "$D/build"
python3 -I "$FW/build.py" --stock "$STOCK" --audit "$D/build/$ZIP"
L=$(tr '[:upper:]' '[:lower:]' <"$FW/RELEASE")    # the folder of the tree's label, for example tmg25
cmp "$D/build/$ZIP" "$TURBO_INPUTS/$L/$ZIP"         # only once the repin's ZIP has been copied there
```

- `rebase_apply.py --check` confirms the tree is wholly on its stock base.
- `toolchain/build.sh OUT` runs `build.py --stock "$STOCK" --llvm-bin /opt/llvm/bin --out OUT` in the toolchain container. `OUT` must not exist yet.
- A plain build asserts every pin in `build-inputs.json` and stops at the first mismatch. It writes the ZIP and `audit.json` to `--out`.
- `sources`, `extras` and `bth.sources` list the compiled units by path only. Their bytes are pinned through the outputs: the build identity is compiled into the module, so a change to any source moves `moduleSHA256`, `APSHA256` and the ZIP pin, and a change to the Bluetooth module's code moves `bth.moduleSHA256` and `BTHSHA256`. `build.py` refuses a per-file `sha256` row.
- `--audit` checks a ZIP: the patch sites in both images, the unchanged stock payloads, the startup descriptors, the stock cores, an AP below its base's cap and a Bluetooth image no larger than its partition (0x180000 bytes). The cap is 9,600,000 bytes on the 1.0.5.x and 1.0.6.11 bases. On 1.0.7.22, this tree's base, it is `AP_CAP_10722`, 10,240,000 bytes (`build.py`), confirmed by the owner on 2026-12-14. It stays 180,224 bytes below the 10,420,224-byte `ap` partition, whose end (`PARTITION_END`) the build asserts. No AP that large has run on the glasses: a full update run of one in the emulator comes before any device build, and a device flash is the owner's decision. For an emulator-only tree the ZIP must carry exactly the name `--show archive-name` gives.
- `tests/rebase_independent_test.py` re-derives every rebased address. It takes about 20 s.

Other `--show` values: `base` (the stock base) and `emu-only` (`true` for this tree).

## Toolchain

The firmware is compiled and linked only in a container. `toolchain/Dockerfile` builds LLVM/LLD from the release source, and `toolchain/run.sh` runs commands in that image through Docker Compose (`toolchain/compose.yaml`). Homebrew's LLVM plays no part, and there is no fallback to a toolchain on the host. `$TURBO_INPUTS/toolchain/`, which held the earlier Homebrew copies, is no longer read.

- **Pins.** `build-inputs.json` `"toolchainImage"` pins:
  - the recipe and its SHA-256;
  - the base image by digest;
  - the Debian snapshot (snapshot.debian.org) for every package;
  - the LLVM version and the SHA-256 of its source.

  `toolchain/llvm-sources.json` gives the source SHA-256 of each LLVM version an image may use. The hashes were taken from the downloaded files; the upstream signature (`.sig`) was not checked. `build.py` does not read `"toolchainImage"`, so the pin is not part of the build identity.
- **Version strings.** LLVM is built with the vendor string `Homebrew` for the ARM target only. So `clang --version` and `ld.lld --version` print exactly the first lines pinned in `"toolchain"` (`Homebrew clang version 23.1.6`, `Homebrew LLD 23.1.6 (compatible with GNU linkers)`), which `build.py` hashes into the build identity. The image also carries Python 3.13.5 with zlib 1.3.1 from the snapshot, which deflates the ZIP.
- **Network.** Building the image is the only step that needs the network: it fetches the base image, the snapshot packages and the LLVM source from GitHub. It takes about 11 minutes per LLVM version and is then cached. Offline with no image, `run.sh` says so and stops.
- **Checks.** The image tag is `turboio-firmware-toolchain:llvm-<version>-<hash>`, where the hash covers every build argument, so a changed pin never reuses an older image. The image records its build arguments in `/opt/llvm/toolchain.json`. Before every command, `tools/toolchain_check.py verify` compares that file with the pin and both version lines with `"toolchain"`. A missing file, a recipe whose SHA-256 is not the pinned one, an LLVM version not in `llvm-sources.json`, or any difference fails, and the command does not run.

```sh
bash "$FW/toolchain/run.sh" --ensure      # build the image if missing, check it, print its tag and image ID
bash "$FW/toolchain/run.sh" [--pins BUILD_INPUTS_JSON] [--ro PATH]... [--rw DIR]... -- CMD [ARG...]
```

`run.sh` mounts the repository and `$TURBO_INPUTS` read-only at their own paths, each `--ro` path read-only and each `--rw` folder read-write, so host paths work unchanged inside. The tools are in `/opt/llvm/bin`; pass `--llvm-bin /opt/llvm/bin`. The container has no network and runs as your user. `--pins` takes the LLVM version from another `build-inputs.json`, as a rebuild of a released tag does.

The image ID changes whenever the image is rebuilt, even from the same recipe: the layers carry timestamps. The gate records it so that two runs can be compared. What must stay the same is the ZIP.

To change the recipe, edit `toolchain/Dockerfile`, paste its new `shasum -a 256` into `"recipeSha256"`, run `run.sh --ensure`, then rebuild: the ZIP must not change. A new LLVM version needs its source SHA-256 in `llvm-sources.json`, `"llvmVersion"` and `"llvmSha256"` updated, and a repin, because the version string is in the build identity.

## Update the pins

Repin after every reviewed change to a build input. A build input is `build.py`, `link.ld`, `trampolines.S`, `ImageWireFormat.h`, any `.c`, `.h`, `.inc` or `.S` file under `src/` or `include/` (comments included), a unit listed in `build-inputs.json`, or the Bluetooth module (`bth-v1/`). Such a change moves the build identity or the Bluetooth module, so the plain build stops at the first output pin (`pin mismatch: moduleSHA256: ...`) until the repin.

Never repin a label that has an `fw/<label>` tag. A released label is frozen: its ZIP is recorded in the tag, and `fw-reproduce` rebuilds the tag with the tag's own `build.py` and pins. Set `RELEASE` to the next label first, in the series' first commit; an untagged label may be repinned as often as its reviewed changes need.

A repin rewrites only the output pins: `moduleBytes`, `moduleSHA256`, `APBytes`, `APSHA256`, `archive`, each edit's `after` (a `raw` edit's `after` is an input and is not rewritten), and the `bth` module, `after` and image pins. It never makes an input pin agree with a changed tree: the stock pins, the patch sites' `offset`, `address` and `before` bytes, `editCount`, `moduleVA` and `newOnly` are checked in `--repin` mode too, `toolchain` is checked against the container before `build.py` runs, and `toolchainImage` is not written by it. A repin changes no release record and makes no ZIP flashable. Steps 1 to 5 are the repin; steps 6 and 7 are a separate phase.

One command does steps 2 to 5, from a clean tree (step 1 committed):

```sh
bash firmware/tools/repin.sh [--label TMGn] [--out DIR]
```

- **Preflight, before any build.** It stops on any uncommitted change, on an untracked file under `firmware/`, and on any file git does not track under `src/`, `include/` or `bth-v1/` (ignored files included: the identity hashes them). It stops on a label that has an `fw/<label>` tag or is not after the newest `fw/tmgN` merged into HEAD, on a checkout without those tags, and when `rebase_apply.py --check` fails. `--label TMGn` writes the next label to `RELEASE` first. An `EMU-ONLY-<NAME>` label is repinned only with `--out`.
- **Steps 2 to 4.** One `--repin` build in the container, then `tools/repin_check.py diff`. It prints every changed pin (path, old value, new value) and stops when anything but an output pin changed, when the new ZIP is in `SUPERSEDED_ZIPS`, or when a per-file `sha256` row is back. Then it copies the pins over `build-inputs.json` and runs a plain build, which must pass and give the `--repin` ZIP byte for byte (`cmp`). Last comes `build.py --audit`.
- **After the builds.** It stops when HEAD is not the commit the preflight saw, when anything under `firmware/` but `build-inputs.json` (and `RELEASE` with `--label`) changed or appeared, or when `src/`, `include/` or `bth-v1/` gained a file git does not track.
- **Step 5.** It copies the ZIP to `$TURBO_INPUTS/<label>/` and writes and checks its `SHA256SUMS` line, also when the ZIP is already there. A ZIP of other bytes is moved aside first, but never one a release records: it stops when that ZIP's SHA-256 is in HEAD's `releases.json` (other than as the first package of the release `--phone` names) or is the `archive.sha256` of any `fw/tmgN` tag. It says when the moved ZIP was ever in a committed `releases.json`.
- **`--out DIR`** keeps both builds and the ZIP copy (`DIR/inputs/<label>/`) in a new folder outside the repository and writes nothing to `$TURBO_INPUTS`: a scratch run, as a queue job does it.
- **On failure** it puts `build-inputs.json` and `RELEASE` back (with `--phone`, also `releases.json`, `FirmwarePins.h` and the `firmware-pins-*.json` files) and undoes step 5: the new ZIP out, a ZIP it moved aside back, the previous `SHA256SUMS`. It never commits, pushes, packages, installs or touches a device. It ends with the changed files, the ZIP's name, size, SHA-256 and build identity; review the diff and commit it.
- **`--phone cN`** does steps 6 and 7 for an existing release entry `cN` whose first package has the tree's label, on the owner's word only (below): it needs `TURBO_OWNER_PHONE=cN` in the environment, set only after the owner has said so, and it refuses a release with an `app/cN` tag. It cannot go with `--out`.

The steps by hand, which the script follows:

1. Commit the reviewed change. If the label changes, edit `RELEASE`.
2. Run the build with `--repin` in place of a plain build:
   ```sh
   bash "$FW/toolchain/build.sh" "$D/repin" --repin
   ```
   It writes `$D/repin/build-inputs.pinned.json`.
3. Review the diff against `firmware/build-inputs.json` (`python3 -I "$FW/tools/repin_check.py" diff "$FW/build-inputs.json" "$D/repin/build-inputs.pinned.json"`). It may change only the output pins named above; any other change in it is a stop. Then copy the file over `firmware/build-inputs.json`.
4. Run a plain build again. It must pass with the new pins, and its ZIP must be the `--repin` ZIP byte for byte (`cmp`). Audit it with `build.py --audit`. In `--repin` mode the audit reads the pins that build just made, so only this second build proves the pins.
5. Copy the ZIP to `$TURBO_INPUTS/<label>/` (the label in lower case, for example `tmg25`) and write its `SHA256SUMS` line from `shasum -a 256`. Never copy over a ZIP of other bytes: move that one into `superseded-<its first 8 hex digits>-DO-NOT-FLASH/` first. If its SHA-256 was ever in a committed `ios-addon/releases.json` or on a device, it also needs a `SUPERSEDED_ZIPS` entry (step 7).

Steps 6 and 7 pin a candidate for the phone, which makes it flashable from a phone build. Do them only when the owner says this candidate goes to the phone ([porting-flow](../docs/porting-flow.md)):

6. Add or update the release's entry in `ios-addon/releases.json`: `builds`, `hosts`, `stockBase` and `packages[]`. Each package has a `label`, a `zip` (`input` relative to `$TURBO_INPUTS`, `bytes`, `sha256`) and `acceptCurrent`; the first package is the TMG build and the second is the `STOCK-<base>` package. Take the size and hash from command output.
7. Regenerate and check the phone pins (`FirmwarePins.h` and `firmware-pins*.json`). A ZIP this replaces in `releases.json` goes into `SUPERSEDED_ZIPS` in `tools/phone_pins.py` and into the list in `tests/phone_pins_test.py`, with the reason.
   ```sh
   python3 -I "$FW/tools/phone_pins.py" --write "$R/ios-addon" --inputs "$TURBO_INPUTS"
   python3 -I "$FW/tools/phone_pins.py" --check "$R/ios-addon" --inputs "$TURBO_INPUTS"
   ```
   `--check` prints `PHONEPINS_OK` and the release names. `--tree-release` prints the release whose ZIP is the tree's build, and fails when no release carries it.
   `tests/phone_pins_test.py` follows the new release: it reads the build record of the first release's TMG label, which is the live `build-inputs.json` while that label is `RELEASE`'s (before its `fw/<label>` tag exists) and the tag's record after. The release's hand-written values in the test (name, labels, sizes, hashes) move to the new release in the same commit.

`phone_pins.py` refuses emulator-only builds in every mode. It also refuses, by SHA-256 (`SUPERSEDED_ZIPS`), the superseded TMG12 candidates 1 to 3, the first TMG17 ZIP, built before the fix in tmg17(2), the first TMG18 ZIP, built before the review fixes in tmg18(3), and TMG21, which restarts the glasses when the phone sends a teleprompter list with entries.

## Gate

Run `bash scripts/turbo-gate.sh --firmware-only` for the firmware checks alone. It needs no phone build, no `package.env` and no `releases.json` entry, and writes its report to `ios-addon/build/gate-firmware/`. It cannot be combined with `--preview`, `--only-build` or `--skip-tests`. Its stages run in lanes, at the same time: stages 1, 4 and 5 in one lane, stages 2 and 3 in another, and stage 8 in a third. Once the first two lanes pass, stages 6 and 7 run side by side. `--serial` runs one stage at a time, in this order:

1. `toolchain`: `toolchain/run.sh --ensure`. It builds the image if it is missing and checks it against the pin. The report records the image's tag and ID (`toolchainImage`). Without Docker, or with no image and no network, the gate fails here.
2. `fw-rebase`: `rebase_apply.py --check`.
3. `fw-layout`: `tests/layout_steps.py`, one table of steps, run 8 at a time (`--jobs`, from `TIO_JOBS`): the stock-layout proof, `tools/check_layout.py` (no raw stock offset in built code) and its self-test, the host drivers, the independent rebase check, `stock_abi_test`, `stock_runtime_test` (no patch site in stock's app-package loader, its phone-driven UI service or RNLink, no RAM address the tree names in their data, and no stock branch, ADR, table case or pointer word anywhere in the image that lands past the start of an edit's patched bytes), `stock_base_test`, `tools/check_kept.py`, `tools/check_cjk.py`, the stock name and grid label tests, stock's tile pictures shrunk for the menu, and the tile model. It writes `fw-layout/report.json`.
4. `fw-build`: a plain build of the tree into `fw-build/`, then `tests/sensors_light_off_link_test.py` and `tests/battery_readonly_test.py`, all in the container. With `--tree-zip ZIP` it compiles only and uses the given ZIP.
5. `fw-audit`: `build.py --audit` of the tree ZIP.
6. `fw-tests`: `test.py --firmware-only`. It skips the `layout_steps.py` steps that `fw-layout` passed (`--layout-steps-done`), and `battery_hook_image_test.py` reads the `fw-build/` build (`--tree-build`) instead of building the tree again. With `--tree-zip` it still builds the tree itself.
7. `fw-reproduce`: rebuilds the newest `fw/tmgN` tag merged into HEAD with that tag's own `build.py` and pins, in the image with the LLVM version the tag pins. The report records that image too (`fwReproduceImage`).
8. `source-audit`.

A pass ends with `GATE PASS (firmware-only, plain build)`. Run it without `--tree-zip`.

The full gate (`bash scripts/turbo-gate.sh`, see [AGENTS.md](../AGENTS.md)) runs `fw-layout`, then `toolchain` and `fw-tree-pin` before `test`. At `--release` it also runs every other firmware-only stage: `fw-rebase`, `fw-build`, `fw-audit` and `fw-reproduce`. At the commit level it skips the firmware stages when a recorded pass had the same firmware inputs (`scripts/gate_cache.py`). `fw-tree-pin` builds the tree once in the container, into `fw-build/`. The plain build asserts the archive pin, and the stage checks the ZIP's size and SHA-256 against it again. When a release in `releases.json` carries the tree's label, the build must also be that release's ZIP byte for byte; when none does (a candidate the owner has not pinned for the phone), the build is the tree's ZIP, and the `pins` stage requires any phone package under the tree's label to be this same ZIP from the moment a release lists it. With the firmware half skipped by the cache and no release carrying the label, the tree's ZIP is the repin's copy under `$TURBO_INPUTS/<label>/`, used only when it matches the archive pin. The gate also builds the phone addon, checks the pins and runs the phone `test.py`, which skips the steps `fw-layout` passed and reads the `fw-tree-pin` build. A firmware repin needs no `releases.json` entry for the gate to pass. A direct `test.py` run, without those two flags, runs every step and builds the tree itself.

## Emulator replay (required for font firmware)

A firmware that changes fonts, the font chain or how text is drawn must pass an emulator replay of a real phone session before it is offered to the glasses. The host tests and the screenshot matrix never send the glasses what the RayNeo app sends: TMG21 passed both, and then restarted the owner's glasses every time the phone sent its teleprompter list ([RELEASE.md](../ios-addon/RELEASE.md)).

The harness is private and not in this repo, because it runs the stock images: decomp `emu/replay/` turns a scrubbed wire log into messages (`mkreplay.py`, with `COVERAGE.md`), and decomp `emu/font-test-1/` boots the AP under test and injects them (`wx/wxui.py`) at the glasses' business receive entry, above the per-business adapters, on the UI task. Only the emulator owner runs it.

**What it sends.** Every phone-to-glasses message of the session, in order, with the session's spacing (at least 20 ms apart, one per message-processor tick): the connect burst, weather and clock, to-do and schedule, `sync_time`, `dashboard_config`, the teleprompter list, and one notification card (synthetic: the session had none). The text the wire log scrubbed is refilled in seven classes, one run each: ASCII, Latin-1 (é, ü, ß, curly quotes), °, CJK, emoji (4-byte, joiner sequences, flags), empty strings, and very long strings (4 KB each). A separate run opens the teleprompter on the glasses: the list, a document, scrolling, and back.

**What passes.** The firmware under test and the current release run the same replay. The candidate passes when:
- no run has a fault, panic, assert or board reset;
- its LVGL heap stays flat over the last minutes and within a few tens of KB of the control's, with no growth the control lacks;
- the screen settles as the control's does (no redraw loop);
- every screen the control reaches, it reaches: the cards, the teleprompter list and the document.

**What it cannot reach**, so the owner's device check still covers it:
- file transfers (business 0x11): teleprompter document bodies and OTA. The emulator hands a document body to the glasses' receive callback directly;
- the Bluetooth and MFi / iAP2 transports: the replay enters above them, so the business code runs but the framing, reassembly and receive thread do not;
- iOS notifications (ANCS), which are not RNLink messages; the replay's card uses the RNLink notification path;
- audio and the voice assistant;
- business 16 (the app-state message of the connect burst), which the glasses take only as a whole frame, and the Bluetooth handshake before it: the emulator's virtual phone does the handshake live, but it does not replay sessions yet;
- replies the phone sends only when the glasses ask (the teleprompter list, `sync_time`, capabilities): they go at their recorded times, asked or not;
- connection, bond and disconnect events, and the reboot, watchdog and power-off paths;
- the glasses' real clock, display and timing.

**What a run looks like**, so a difference from the control is not mistaken for a fault:
- the emulator's virtual phone sends the dashboard widget list [2, 1, 3, 6] at about 33 s;
- the glasses drop the link at about 56 s (`ANCC discovery retries exhausted, disconnect BLE`: the emulator has no ANCS server), so the session's later teleprompter state messages (business 20 type 10) arrive stale on every image;
- the to-do card stays on "Loading" on every image, the control included, although the glasses parse the replay's to-do lines (the cause was not traced);
- the notification card must be type 1, 2 or 3 (the glasses reject type 0).

## Reproduce an earlier release

The tree's `build.py` cannot rebuild an earlier release, because the build identity hashes `build.py` and every source. Rebuild from the tag, with its own `build.py`, pins and stock ZIP:

```sh
TAG=fw/tmg19
BASE=$(git -C "$R" show "$TAG":firmware/build-inputs.json | python3 -I -c 'import json,sys;print(json.load(sys.stdin)["stockBase"])')
mkdir "$D/old"
if git -C "$R" cat-file -e "$TAG:firmware-research/strix-$BASE/stock" 2>/dev/null; then
  git -C "$R" archive "$TAG" firmware "firmware-research/strix-$BASE/stock" | tar -x -C "$D/old"
  OLD_STOCK=$D/old/firmware-research/strix-$BASE/stock/Strix-OS-$BASE-original.zip
else   # 1.0.6.11 keeps its stock files under $TURBO_INPUTS; the tag's build.py names the ZIP
  git -C "$R" archive "$TAG" firmware | tar -x -C "$D/old"
  OLD_STOCK=$(python3 -I "$D/old/firmware/build.py" --show stock-zip --inputs "$TURBO_INPUTS")
fi
bash "$FW/toolchain/run.sh" --pins "$D/old/firmware/build-inputs.json" --ro "$OLD_STOCK" --rw "$D/old" -- \
  python3 -I "$D/old/firmware/build.py" --stock "$OLD_STOCK" --llvm-bin /opt/llvm/bin --out "$D/old/out"
```

The recipe needs the LLVM/LLD that the tag pins, and `--pins` picks the image with that version: `fw/tmg10` to `fw/tmg19` pin 23.1.5, `fw/tmg20` and `fw/tmg22` pin 23.1.6. Both versions come from this tree's recipe. The gate's `fw-reproduce` does this for the newest tag on every `--firmware-only` run. It rebuilds `fw/tmg19` to the released `10da1fda85e73218092d8f4c6372e319ee2c7551f9d321cfb45f52d9a4fa3ddc` byte for byte. That ZIP was built with Homebrew's own 23.1.5, so the match is not the container agreeing with itself. On 2026-12-02 the same recipe also rebuilt `fw/tmg10`, `fw/tmg11`, `fw/tmg12`, `fw/tmg15`, `fw/tmg17` and `fw/tmg18` to the ZIP SHA-256 in each tag message. The released ZIPs and their hashes in `ios-addon/releases.json` stay as they are. For `fw/tmg9`, whose pins have no `stockBase`, set `BASE=1.0.5.5` by hand; it pins LLVM/LLD 23.1.4, whose source SHA-256 must first be added to `toolchain/llvm-sources.json`. TMG8 and older were built from `firmware-research/strix-1.0.5.5-tmgN` at their tags, not from `firmware/`; the tag message names the folder. TMG2 does not reproduce with either toolchain; its tag note says why.

## Earlier releases

The [release record](../ios-addon/RELEASE.md#earlier-releases) lists every `fw/tmgN` tag with its stock base, its phone build and its ZIP SHA-256; the hash is also in the tag message. Flash only a ZIP whose SHA-256 matches its tag. Never use a superseded ZIP; the tag notes name them.

## Files

| Path | Contents |
| --- | --- |
| `RELEASE` | The release label |
| `build.py` | Build, audit, repin and `--show` |
| `build-inputs.json` | Every pin: stock base and hashes, the patch sites, the compiled units (paths), both modules, AP, BTH, ZIP, toolchain and toolchain image |
| `toolchain/` | The toolchain container: `Dockerfile`, `compose.yaml`, `run.sh`, `build.sh` and `llvm-sources.json` ([Toolchain](#toolchain)) |
| `src/` | Module source; `src/stock_layout.h` names every stock offset |
| `bth-v1/` | The head-motion module for the Bluetooth core's image |
| `link.ld`, `trampolines.S` | The link script with the stock symbol addresses, and the patch-site trampolines |
| `ImageWireFormat.h` | The image wire format shared with the phone |
| `include/`, `assets/` | Build includes and the menu icon art |
| `baseline/` | Immutable inputs carried over from older releases, and the rebase tables ([README](baseline/README.md)) |
| `tools/` | `repin.sh` and `repin_check.py` ([Update the pins](#update-the-pins)), `rebase_apply.py`, `rebase_derive.py`, `phone_pins.py`, `lock_glyphs.py`, `stock_zip.py`, `check_layout.py`, `check_kept.py`, `check_cjk.py`, `encode_icons.py`, `toolchain_check.py` |
| `tests/` | Host tests and stock proofs |
