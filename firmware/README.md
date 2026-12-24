# Cuckoo OS firmware

The current firmware is TMG27, on Strix OS 1.0.7.22 (tag `fw/tmg27`, paired with the phone build `app/c41`). **C41 goes on the phone first:** older phone builds refuse the status bits TMG27 sends ([status-bits.json](status-bits.json)). What it does and its hashes are in the [release record](../ios-addon/RELEASE.md#c41--tmg27-cuckoo-os-on-strix-os-10722). This page covers the tree: its build, the pins and the gate. The tree can be ahead of that release: [`RELEASE`](RELEASE) names the firmware it builds.

The source for the patched Strix OS firmware of the RayNeo iO glasses. The build compiles a module and links it into stock `nuttx_ap.bin`, the main firmware, at the patch sites pinned in `build-inputs.json` (`editCount`). It does the same with a small head-motion module and stock `nuttx_bth.bin`, the Bluetooth core's image (the `bth` block). It packs both with the other stock payloads, unchanged, into an OTA ZIP.

There is one tree. The release label is the single line in [`RELEASE`](RELEASE), and `build.py` names the ZIP from it. A phone package under a released label is checked against that label's own tag `fw/<label>` (its ZIP, and its Bluetooth image when the tag pins one), so a new label in `RELEASE` never breaks the pins of a release already on the phone. A phone package under the tree's own label, while that has no tag, is a build of this tree ([Open a label, then record the release](#open-a-label-then-record-the-release)). Each released firmware is an annotated git tag `fw/<label>`, the label in lower case. Run `git show fw/<label>` to see its ZIP hash and paired phone build. Release history lives in those tags and in the [release record](../ios-addon/RELEASE.md#earlier-releases).

Nothing in this folder flashes the glasses. To flash a release, follow [OTA.md](../ios-addon/OTA.md).

## Release notes

What the current firmware does and its known limits are in the [release record](../ios-addon/RELEASE.md#firmware-notes-c41--tmg27). [Earlier releases](../ios-addon/RELEASE.md#earlier-releases) says where the records of the older ones are.

## The lock

What the lock does is in [docs/lock-design.md](../docs/lock-design.md#13-the-lock-in-the-releases), its record and its Bluetooth patch sites in [section 12](../docs/lock-design.md#12-lock-record-and-patch-sites). Its limits are under [Known limits](../ios-addon/RELEASE.md#known-limits-c41--tmg27) in the release record, with all others.

## The stored home page layout

The dashboard board draws a layout that is built into the firmware, or one that the phone has sent. The formats are described where the code reads them: the layout in [`src/board-emu-v2/tb_strip.h`](src/board-emu-v2/tb_strip.h), the messages (`TBS:` to the glasses, `TBR:` back) and the files in [`tb_cfg.h`](src/board-emu-v2/tb_cfg.h), the rules that a layout must pass in [`tb_check.h`](src/board-emu-v2/tb_check.h).

**Files.** All four are in `/mnt/nand_data`.

| Files | Contents |
| --- | --- |
| `turbo_board_v1_0.cfg`, `turbo_board_v1_1.cfg` | The layout, at most 1,040 bytes each: 16 bytes around a layout of 46 to 1,024 bytes. The sound file with the higher save number counts. A reset is saved as a file without a layout. |
| `turbo_board_guard_v1_0.cfg`, `turbo_board_guard_v1_1.cfg` | The boot guard's record, 28 bytes: its counts, and whether the stored layout is in use, set aside or not there |

A save goes to the layout file that is not in use and is read back. If the power goes during a save, the layout before it stays. Older firmware of ours and RayNeo's own don't read the layout files and leave them in place.

**Status bits.** `TD_CAP_BOARD_STORE` (24) says that the glasses take a layout. `TD_CAP_BOARD` (23) says that the board is there; it is clear on a start whose guard has switched the board off, and set until the guard has decided.

**What stops a send.** The glasses refuse every message about the layout, reading included, while:

- the glasses are locked with the PIN;
- the glasses are folded;
- an update runs. After a cancelled update this lasts until RayNeo's firmware ends its update state;
- an app is open that the settings don't work in either, such as RayNeo's Navigation.

A send is also refused when:

- the guard has switched the board off, or has not decided yet, in about the first 30 seconds of a start. The phone can still read the state and the layout. A reset works with the board off too, but not before the decision or when the guard's own files can't be used;
- the stored layout has changed since the phone asked for it, or the phone asked more than 120 seconds ago;
- the layout breaks a rule of `tb_check.h`;
- the storage is not mounted yet, or a layout file can't be read. A file that never becomes readable stops every later send and reset.

**What the boot guard does with a layout.** The guard counts starts that end within 15 minutes. When three in a row have ended so and a stored layout is in use, the start after them sets the layout aside and draws the built-in one. If that start also ends within 15 minutes, the next one has the board switched off. Without a stored layout in use, the board is off right after the three.

- A layout that is set aside stays in its file, and the phone can still read it. A send, of the same layout or another one, ends the state. So does a reset, after which the built-in layout stays.
- On a start with the board off, a reset gives the board one try at the next start, with the built-in layout.
- Without a reset, the board gets such a try by itself after three starts with the board off that each last 15 minutes and have the phone connected for 3 minutes in all, at most twice for each build. The limit of two doesn't apply when a storage error, not short starts, switched the board off.
- The guard's record belongs to one build. Another build starts with a new one, so it uses a stored layout again if its own rules accept it, also one that was set aside.
- The guard doesn't know why a start ended. Three short starts for another reason set a good layout aside too.

## Stock offsets, roles and the build identity

Every stock offset the tree uses is named in [`src/stock_layout.h`](src/stock_layout.h) and proven by `tests/stock_layout_test.py`: each value has at least one witness in the stock image, and two take their second witness from an emulator read of unmodified stock (run-time records).

An edit's `role` in `build-inputs.json` is a key as well as a label: the baseline rebase tables, `baseline/tmg3-build-inputs.json`, `tools/rebase_derive.py` and several tests look edits up by it. So a role keeps its words, also when they turn out wrong.

The build identity is 32 bytes in the AP. It hashes `build.py`, `link.ld`, `trampolines.S`, `ImageWireFormat.h`, every `.c`, `.h`, `.inc` and `.S` file under `src/` and `include/` (test files excepted) and every unit listed under `sources` and `extras` (so `src/font-v1/font_test.c`, which is compiled into the module, is in it). It also hashes the stock base with its ZIP and AP hashes, the module address, the patch sites, the compiler's version lines, the built-in animation and the compile flags, and with the flags the label in [`RELEASE`](RELEASE), which the module holds for the glasses shell's `version` command (`stock=1.0.7.22 label=1.0.7.22.1`). So the same sources under another label are another build. The Bluetooth module is in it as well: the `.c`, `.h`, `.inc` and `.S` files under `bth-v1/`, the link script of the tree's stock base, and the module address, units and edits of the `bth` block. So two builds that differ only in the Bluetooth module have different build codes. The output pins in `build-inputs.json` are not in it, so recording a release does not change its ZIP.

## Build

You need:

- `TURBO_INPUTS` exported in every shell. It is the folder with the release ZIPs, the stock files and `package.env`. `scripts/turbo-gate.sh` exports it for its own stages; a direct run of `test.py` or of a test in `firmware/tests/` does not.
- Docker with Compose (for example OrbStack). The firmware is compiled and linked only in the pinned toolchain container, LLVM/LLD 23.1.6; see [Toolchain](#toolchain). The image has no `llvm-objdump`, so no tool here may need one. The host needs Python 3 for `build.py --show`, `--audit` and the checks, and no package manager.
- The stock ZIP of the tree's base. Get its path from `build.py --show stock-zip`; never type it by hand.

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
```

- `rebase_apply.py --check --stock` confirms that the tree is wholly on its stock base: every patch site, `before` byte, prologue and address against the stock ZIP, each address table against its reviewed SHA-256 (`TABLE_SHA256`), and the `newOnly` rows of `build-inputs.json` against theirs (`NEW_ONLY_SHA256`). A reviewed new or changed `newOnly` row needs its new hash there; the failure prints it. It takes under a second.
- `toolchain/build.sh OUT` runs `build.py --stock "$STOCK" --llvm-bin /opt/llvm/bin --out OUT` in the toolchain container. `OUT` must not exist yet. It builds the working tree, changes and all. `--ref REF` builds a commit instead, `HEAD` or a release tag, from an export of the commit's own files, so nothing uncommitted gets in. The export is compared with the commit first: git attributes or settings of this computer that would change a file stop the build ([Reproduce an earlier release](#reproduce-an-earlier-release)).
- A build asserts every pin in `build-inputs.json` and stops at the first mismatch. The input pins are always there: the stock files, the toolchain, the patch sites and their `before` bytes. The output pins (the module, the AP, the Bluetooth image, each edit's `after` and the ZIP) are there only when the tree records a release, and `build.py` refuses a file with some of them. The build writes to `--out` the ZIP, `audit.json`, `identity.sha256` and `build-inputs.pinned.json`, which is `build-inputs.json` with this build's own output pins: the record of what this build made.
- `sources`, `extras` and `bth.sources` list the compiled units by path only. `build.py` refuses a per-file `sha256` row. The build identity is compiled into the module, so a change to any source gives another ZIP.
- `--audit` checks a ZIP against the output pins of the tree, or when it has none, against the `build-inputs.pinned.json` beside the ZIP. That record counts only for the sources as they are now: `identity.sha256`, also beside the ZIP, must be the tree's own build identity, so a build made before a change is refused. It then checks the patch sites in both images, the unchanged stock payloads, the startup descriptors, the stock cores, an AP below its base's cap and a Bluetooth image no larger than its partition (0x180000 bytes). On 1.0.7.22, this tree's base, the cap is `AP_CAP_10722`, 10,240,000 bytes (`build.py`). It stays 180,224 bytes below the 10,420,224-byte `ap` partition, whose end (`PARTITION_END`) the build asserts. An AP of that size is untested on the glasses, so run a full update of one in the emulator before you make a build to flash. For an emulator-only tree the ZIP must carry exactly the name `--show archive-name` gives.

Other `--show` values: `base` (the stock base) and `emu-only` (`false` for this tree; `true` for a tree with an `EMU-ONLY-<NAME>` label).

## Toolchain

The firmware is compiled and linked only in a container. `toolchain/Dockerfile` builds LLVM/LLD from the release source, and `toolchain/run.sh` runs commands in that image through Docker Compose (`toolchain/compose.yaml`). There is no fallback to a toolchain on the host.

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

To change the recipe, edit `toolchain/Dockerfile`, paste its new `shasum -a 256` into `"recipeSha256"`, run `run.sh --ensure`, then rebuild: the ZIP must not change. A new LLVM version needs its source SHA-256 in `llvm-sources.json`, and `"llvmVersion"` and `"llvmSha256"` updated. It gives another ZIP, because the version string is in the build identity, so it belongs to a label that is still open.

## Open a label, then record the release

A label is in one of three states:

| State | `build-inputs.json` | What a build must give |
| --- | --- | --- |
| Open | input pins only | Anything the sources say. Each build writes its own record beside its ZIP |
| Recorded | all output pins too | The recorded ZIP, byte for byte |
| Released | the same, in the tag `fw/<label>` | The tag's ZIP, byte for byte. The label is frozen |

**Open.** Start a label in the series' first commit. The next label must be newer than every release tag:

```sh
python3 -I firmware/tools/release_pins.py open 1.0.7.22.1
```

A label has one of two forms, and `build.py` (`parse_label`) is the only place that knows them:

| Label | Tag | Meaning |
| --- | --- | --- |
| `TMG28` | `fw/tmg28` | A release number. It names no stock base |
| `1.0.7.22.1` | `fw/1.0.7.22.1` | The first release on stock 1.0.7.22, and on no other base. This form is newer than every `TMGn` |

The label is only the name of the firmware. The version that the glasses report, and that the phone compares before an update, stays RayNeo's own four parts, 1.0.7.22, under both forms.

It writes `RELEASE` and takes the output pins out of `build-inputs.json`. From then on a change to the sources needs no other step: no size, hash or address of the output is typed or committed. Compare two builds by their ZIP's SHA-256, which the gate prints.

**Try it on a phone.** Give the label an entry in `ios-addon/releases.json`: `builds`, `hosts`, `stockBase` and two `packages`, the TMG build first and the `STOCK-<base>` package second. The TMG package has a `label` and `acceptCurrent` and no `zip`. `scripts/turbo-package.sh` then builds this firmware from the checked-out commit itself ([Package a candidate](../ios-addon/README.md#package-a-candidate)). It never takes a stored ZIP for it.

**Record.** From a clean commit, once `releases.json` has that entry:

```sh
python3 -I firmware/tools/release_pins.py record
```

It builds the commit (`toolchain/build.sh --ref`), runs the phone's checks on the ZIP, copies the ZIP to `$TURBO_INPUTS/<label>/`, writes the output pins into `build-inputs.json`, the ZIP and the build code into `releases.json`, and generates `FirmwarePins.h` and `firmware-pins-cN.json`. It prints the lines for the tag message. Review the diff and commit it. That commit builds the same ZIP, because the output pins are no build input; `turbo-gate.sh --release` proves it with a build of its own.

For a fix after that and before the tag, run `open` with the same label: it takes the record out again. Both commands refuse a label that has a tag, and neither commits, tags, packages or touches a device.

The checks around it:

- `tools/phone_pins.py` accepts a ZIP under a release label only when the label's record names it by size, SHA-256 and stock base. The record is the `firmware/build-inputs.json` of the tag `fw/<label>`; for the tree's own label it is the tree's file until that tag exists. So a ZIP that no tag records is not a release, and a ZIP that was replaced before its release is refused under every label. `--resolve`, which names a stored ZIP for a package, needs the tag itself.
- `phone_pins.py --source cN` says where the TMG ZIP of a release comes from: `released`, or `tree` for the tree's own label without a tag. `--tree BUILD` checks a build of the tree against its record, and with `--release cN --out DIR` makes the phone pins from that build. `--write` and `--check` refuse a release without a `zip` while `build-inputs.json` records a build: those output pins belong to another release, and `release_pins.py open` takes them out. `--check ios-addon --inputs "$TURBO_INPUTS"` checks the committed phone pins and prints `PHONEPINS_OK` with the release names.
- `buildCodes` in `releases.json` gives each released firmware's build code (`identity.sha256`), which the glasses send in their status reply. The phone names the running firmware by it, so `phone_pins.py` refuses a listed TMG package without one, and one that its AP doesn't hold. An entry stays when its release leaves the list; from then on the label needs its release tag, and the code must be the one in `releases.json` of the newest `app/cN` tag that has it. `--write` and `--check` also refuse a list that lacks a code of the newest `app/cN` tag; tags newer than the list's own newest release don't count. `--tree --out` adds the build's own code to the pins it makes.
- An emulator-only build is refused in every mode.
- `tests/phone_pins_test.py` and `ios-addon/package.test.mjs` have the values of a listed release written by hand (name, labels, sizes, hashes). When that release leaves `releases.json`, they move to the one that stays.

## Gate

Run `bash scripts/turbo-gate.sh --firmware-only` for the firmware checks alone. It needs no phone build, no `package.env` and no `releases.json` entry, and writes its report to `ios-addon/build/gate-firmware/`. It cannot be combined with `--preview`, `--only-build` or `--skip-tests`. Its stages run in lanes, at the same time: stages 1, 4, 5 and 6 in one lane, stages 2 and 3 in another, and stage 8 in a third. Once the first two lanes pass, stage 7 runs. `--serial` runs one stage at a time, in this order:

1. `toolchain`: `toolchain/run.sh --ensure`. It builds the image if it is missing and checks it against the pin. The report records the image's tag and ID (`toolchainImage`). Without Docker, or with no image and no network, the gate fails here.
2. `fw-rebase`: `rebase_apply.py --check --stock`.
3. `fw-layout`: `tests/layout_steps.py`, one table of steps, run 8 at a time (`--jobs`, from `TIO_JOBS`): the stock-layout proof, `tools/check_layout.py` (no raw stock offset in built code) and its self-test, the host drivers, `stock_abi_test`, `stock_runtime_test` (no patch site in stock's app-package loader, its phone-driven UI service or RNLink, no RAM address the tree names in their data, and no stock branch, ADR, table case or pointer word anywhere in the image that lands past the start of an edit's patched bytes), `stock_base_test`, `tools/check_kept.py`, `tools/check_cjk.py`, the stock name and grid label tests, stock's tile pictures shrunk for the menu, the dashboard's rule tests and the names of the apps it opens, the behaviour tests of the recovery-backup refresh and the stock addresses it depends on, the tile model, the parts of the display page, the records and data frames that `tools/board_record.py` writes, and the developer SDK's native tests of the mini-app runtime (`dashboard-service/tests/native`, which need `pytest` and `jsonschema` in `python3`, and `node`). It writes `fw-layout/report.json`.
4. `fw-build`: a build of the tree into `fw-build/`, in the container. It asserts every pin that `build-inputs.json` holds.
5. `fw-objects`: `tests/sensors_light_off_link_test.py`, `tests/battery_readonly_test.py`, `tests/dump_readonly_test.py`, `tests/shell_readonly_test.py`, and `target_check.py` and `hooks_check.py` of `tests/recovery-emu/`, which compile parts of the tree on their own in the container.
6. `fw-audit`: `build.py --audit` of the build.
7. `fw-tests`: `test.py --firmware-only`. It skips the `layout_steps.py` steps that `fw-layout` passed (`--layout-steps-done`) and reads the `fw-build/` build (`--tree-build`).
8. `source-audit`.

A pass ends with `GATE PASS (firmware-only, plain build)`.

The full gate (`bash scripts/turbo-gate.sh`, see [AGENTS.md](../AGENTS.md)) runs `toolchain`, `fw-build`, `fw-rebase` and `fw-layout` before `test`. At `--release` it also runs `fw-objects` and `fw-audit`. It builds the tree once per run, and every stage that reads the tree's build reads that one. After the build, `phone_pins.py --tree` compares the ZIP's size, SHA-256 and stock base with the build record of the tree's label. Under a released label the record is the tag's, so a tree that no longer builds the released ZIP fails there: open the next label. When the newest release in `releases.json` is the tree's own label without a tag, the gate makes that release's phone pins from this build (`build/gate/pins/`) and tests the phone build with them.

At the commit level the gate skips the firmware stages when a recorded pass had the same firmware inputs (`scripts/gate_cache.py`). It still builds the tree when the phone half runs, because that half reads the build too. The gate also builds the phone addon, checks the pins and runs the phone `test.py`. The gate needs no `releases.json` entry for the tree's label. A direct `test.py` run, without `--layout-steps-done` and `--tree-build`, runs every step and builds the tree itself.

## Emulator replay (required for font firmware)

A firmware that changes fonts, the font chain or how text is drawn must pass an emulator replay of a real phone session before it is flashed. The host tests and the screenshots never send the glasses what the RayNeo app sends, so a firmware can pass both and still restart the glasses when the phone sends, for example, its teleprompter list.

The harness is not in this repo, because it runs the stock images. It turns a scrubbed wire log into messages, boots the AP under test and injects them at the glasses' business receive entry, above the per-business adapters, on the UI task.

**What it sends.** Every phone-to-glasses message of the session, in order, with the session's spacing (at least 20 ms apart, one per message-processor tick): the connect burst, weather and clock, to-do and schedule, `sync_time`, `dashboard_config`, the teleprompter list, and one notification card (synthetic: the session had none). The text the wire log scrubbed is refilled in seven classes, one run each: ASCII, Latin-1 (é, ü, ß, curly quotes), °, CJK, emoji (4-byte, joiner sequences, flags), empty strings, and very long strings (4 KB each). A separate run opens the teleprompter on the glasses: the list, a document, scrolling, and back.

**What passes.** The firmware under test and the current release run the same replay. The candidate passes when:
- no run has a fault, panic, assert or board reset;
- its LVGL heap stays flat over the last minutes and within a few tens of KB of the control's, with no growth the control lacks;
- the screen settles as the control's does (no redraw loop);
- every screen the control reaches, it reaches: the cards, the teleprompter list and the document.

**What it cannot reach:**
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
- the notification card must be type 1, 2 or 3 (the glasses reject type 0).

## Reproduce an earlier release

```sh
bash firmware/toolchain/build.sh OUT --ref fw/tmg27
```

This builds the tag's own files with the tag's `build.py`, pins and stock ZIP, in the container with the LLVM version that the tag pins. `build.py` stops when the result is not the ZIP the tag records. It works for `fw/tmg10` and later; [Build an old release](../ios-addon/RELEASE.md#build-an-old-release) has the older ones. Every `fw/<label>` tag with its ZIP SHA-256 is in [Earlier releases](../ios-addon/RELEASE.md#earlier-releases); flash only a ZIP whose SHA-256 matches, and none of [these](../ios-addon/RELEASE.md#never-flash-these).

## Files

| Path | Contents |
| --- | --- |
| `RELEASE` | The release label |
| `build.py` | Build, audit and `--show` |
| `build-inputs.json` | The input pins: stock base and hashes, the patch sites, the compiled units (paths), toolchain and toolchain image. In a tree that records a release also the output pins: both modules, AP, BTH and ZIP |
| `toolchain/` | The toolchain container: `Dockerfile`, `compose.yaml`, `run.sh`, `build.sh` and `llvm-sources.json` ([Toolchain](#toolchain)) |
| `src/` | Module source; `src/stock_layout.h` names every stock offset |
| `bth-v1/` | The head-motion module for the Bluetooth core's image |
| `link.ld`, `trampolines.S` | The link script with the stock symbol addresses, and the patch-site trampolines |
| `ImageWireFormat.h` | The image wire format shared with the phone |
| `status-bits.json` | Every bit of the status word that tells the phone what the firmware can do, one list for both sides |
| `include/` | Build includes |
| `assets/` | The sources of the menu icons ([README](assets/menu-icons/README.md)), the Do Not Disturb art ([README](assets/dnd/README.md)) and the drawn pixel glyphs (`fonts/`) |
| `baseline/` | Fixed inputs from the first releases, and the rebase tables ([README](baseline/README.md)) |
| `tools/` | Releases: `release_pins.py` and `phone_pins.py` ([Open a label, then record the release](#open-a-label-then-record-the-release)). Stock base: `rebase_apply.py`, `rebase_derive.py`, `new_only_block.py`, `stock_zip.py`. Checks: `check_layout.py`, `check_kept.py`, `check_cjk.py`, `toolchain_check.py`. Generated sources: `font_tables.py`, `font16_tables.py`, `lock_glyphs.py`, `encode_icons.py`, `dnd_lottie.py`; each has `--check`, which compares the committed files with a new run. Test records of a dashboard layout for the emulator: `board_record.py` |
| `tests/` | Host tests and stock proofs |
