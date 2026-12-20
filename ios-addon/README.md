# iOS addon

The Cuckoo OS addon runs inside the RayNeo AI app on the iPhone. This folder holds its source, the build script, the packager and the tests. The flash steps are in [OTA.md](OTA.md).

You build, sign and install the app yourself. No signed IPA is published. Agents never install the app or flash the glasses.

## C39

| | |
|---|---|
| Phone build | C39, with firmware TMG26 |
| Host app | RayNeo AI 1.0.21 (1), full host (`--host 1021-full`; Info.plist `TIOHostProfile` `ios1021`) |
| Packages | TMG26 (TMG25 plus the spare Bluetooth file, the flash copy, the recovery backup status and the next song by the knob, on stock Strix OS 1.0.6.11), selected at every launch; stock Strix OS 1.0.6.11 |
| Release entry | `c39` in `releases.json` and pins in [firmware-pins-c39.json](firmware-pins-c39.json) |
| TMG26 ZIP SHA-256 | `ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650` |

C39 + TMG26 is the last release with firmware of ours (released on 2026-12-16, tags `app/c39` and `fw/tmg26`); C40 can't flash TMG26. Install C39 before you flash TMG26: C38 and older refuse its status, because it carries bits they do not know (16 and 17, and 18 while the spare Bluetooth file is in use; `diagnostics.h`). C38 + TMG25 (released on 2026-12-15, tags `app/c38` and `fw/tmg25`) is the way back: C39 cannot flash TMG25, so install C38 and flash TMG25 from it.

C39 is C38 with:
- **Flash copy** (`FlashDump.m`, `FlashDumpUI.m`, `dump_codec.*`; Cuckoo › Settings › Developer › Flash copy). It asks the glasses for their flash region by region and keeps the files in the app's private folder. Nothing is sent without a tap, and nothing goes on by itself. It refuses while the wire log records, and goes on with an unfinished copy only when the firmware build and the first part of the backup are unchanged. Design and guard rails: [docs/flash-dump-design.md](../docs/flash-dump-design.md) (group `flash-dump`; the computer tool's group is `flash-dump-tool`).
- **Glasses shell** (`GlassesShell.m`, `GlassesShellUI.m`, `GlassesShellSend.m`, `shell_codec.*`; Cuckoo › Settings › Developer › Glasses shell; feature `glassesShell`). Eleven fixed read-only commands (version, uptime, free, df, ls, stat, cat, ps, log, peek32 of the chip ID word, brstate), behind the switch "Read-only commands" (off until turned on, with a confirmation). The row is greyed until the glasses report caps bit 22 (shell-v1, TMG27). Requests are 74-byte `TSQ:` records, replies `turbo_shell_v1`; neither is on a wire-log list, and a canary test shows neither is recorded. The phone refuses first (link, app in front, update gate, flash copy, backup refresh, caps, the codec's path rules), the glasses again with their own gate. Output stays in RAM until the page closes; Save writes one 0600 file in a 0700 folder excluded from backup; there is no share row (groups `glasses-shell`, `glasses-shell-page`, `shell-codec-phone`).
- **Recovery backup** on Developer › Glasses runtime (`backup_word.*`, `TDPhoneUI.m`). The verdict is shown only for the current connection and the firmware that runs now; after a link drop the page says "Not checked" and when the last answer was read (group `backup-caps`). Only the computer tool's COMPLETE opens a flash step.
- **The Bluetooth line** on the same page while the glasses run on the spare Bluetooth file.
- **Lyrics lead** (`MusicLead.h`, the Music page's stepper, `TurboMusicLyricsLeadMsV1`): the lens shows each lyric line up to 3 s earlier, 0.5 s while nothing is stored. The position in the music packets is the song's position plus the lead; the lens uses it only to pick the line, and its answers carry it back, so positions in a wire log include the lead. The phone's own page, the demo song and songs without synced lyrics are not moved (groups `music-lead`, `music-lead-player`, `music-lead-packets` and `music-lead-row`).
- **Lyrics lookup** (`MusicLyrics.m`): the published names first, then, when the song's length is known, once more with plainer ones (no "feat." or remaster note, the first artist, the other Chinese script). A result must be within 2 s of the length; one found under the plainer names must also have the same title and an artist in common, and one for a song without an artist the same title. A miss is kept for an hour in memory, and nothing of 30 minutes or longer is asked, nor a title with neither an artist nor a length (a radio stream). Two lines of one time become one row, `[offset:+500]` makes lines earlier, and a pause of 5 s or more shows "…" (group `music-lyrics`).
- **Music clock** (`MusicClock.h`): the lens gets a new position at once when it is more than 0.3 s off what it was last told, and a new song opens only once its own position is known, after 0.4 s at the latest (groups `music-clock`, `music-lead-player` and `music-glasses-source`).
- **A stricter wire log**, see [Wire log](#wire-log-tio_wire_log1).

C38 is C37 without a switch for music from any app, and with album covers and controls for it.
- **No switch.** No build shows the Music page's "Music from any app (experimental)" section or sends the glasses a SET. The old setting `TurboMediaAnyAppV1` is deleted at start. The phone asks for the glasses' state until they answer, and the Now Playing section always shows its status row, which names the reason when there is no song to show: the feature is not running, or the glasses cannot feed the page (`TIOMediaUnsupportedReason`: not connected, a firmware without the feature, or still checking, until the first status ask is answered or 3 s old).
- **Album covers** (`CoverLookup.m`). A song from the glasses' feed is looked up on Apple's iTunes Search by title, artist and region, behind the switch "Album covers" (`TurboMusicCoversV1`, on by default). The match rule is strict, and the caches last only while the app runs (groups `music-cover-lookup` and `music-glasses-cover`).
- **Remote commands** (`MediaRemote.m`, TMQ1 op 3). The phone learns on each link whether the glasses take commands, by asking them once. TMG24 and older do not answer, and the page then shows no controls; a key on the glasses then only asks again, at most every 10 s. One command is out at a time, each with a new request id, never sent twice and never a toggle. After "no answer" the phone holds the next command until the late answer or 10 s. A PLAY, PAUSE, NEXT or PREV from the lens goes back as the same command with origin lens, and the Music page's controls row (`MusicControlsRow.m`) sends the same commands with origin phone (groups `media-remote`, `music-glasses-controls`, `music-controls-row` and `music-panel`).
- **No Spotify Web API.** `SpotifyAuth`, `SpotifySignIn` and `SpotifyAPI` are gone, and the glasses' feed is the only song source (`chooseOwner`; group `music-glasses-source`). The shared code is now `MusicHTTP`, `MusicLyrics` and `MusicCover`. The stored Client ID, redirect URI and keychain sign-in are deleted once; the clean-up counts as done only when the keychain item is gone. Nothing is revoked online. The lyrics switch keeps its old key, `TurboSpotifyLyricsV1`.

C37 is C36 with music from any app. On glasses that report caps bit 15 (TMG24) music from any app is on by default: a missing `TurboMediaAnyAppV1` setting reads as on, as the glasses' missing switch record does. In C37 the Music page's "Music from any app (experimental)" switch section exists only in wire-log builds (`TIO_WIRE_LOG`); a plain build has no off switch, and its Now Playing status shows the same waiting, restart and not-running lines instead. The phone takes the glasses' track and state records (`MediaFeed.m`), sends the switch and reads its reply (`MediaSwitch.m`), and fills the music page and the push to the glasses from them, with lyrics from lrclib (`MediaRuntime.m`). With Spotify signed in, `chooseOwner` (`MusicPlayer.m`) gives the page to the app that is playing: the same song stays Spotify's, another app's playing song takes the page, and an empty page takes the glasses' song while Spotify cannot answer. The bit is latched for the current glasses and link, and a record from them sets it again after a reconnect. While the glasses answer "on, waiting" (before the boot guard's decision, or when the feature did not start), the page shows `music.anyApp.waiting` and the open page asks again every 5 s. A stopped any-app source shows `music.anyApp.reconnecting` ("Music from any app is reconnecting"), with an any-app idle card on the glasses. A song's length is part of its track key, so a length sent after the title asks lrclib again (group `music-glasses-source`). The music bridge (`MusicBridge.m`) sends an OPEN again, at most 3 times, when the glasses refuse it as busy right after the phone's own CLOSE; it leaves its failed state on a lens RESUME, the "Show on glasses" toggle or link-up, sends nothing while the link is down, and answers every lens PLAY, PAUSE, NEXT and PREV with a CLOCK. The battery pages show each side from the newer of the readout and the charge-limit reply, the Home card both sides or none, and the chosen limit is sent again at every link-up (`BatteryInfo.m`, group `battery-info`; [docs/battery-design.md](../docs/battery-design.md)). Wire-log builds show the feed's counters and the glasses' per-boot music counters on the Music page. `media_codec.c` is the firmware's copy byte for byte. The tab and the hub read Cuckoo; settings keys, stored files and wire names keep the old name. Tests: the `media`, `media-caps`, `media-caps-gate`, `media-latch`, `media-feed-log` and `music-bridge-busy` groups.

C36 is C35's phone code with TMG23 in place of TMG22. C35 is C34 with Developer › Crash record, which fetches the glasses' crash record on a tap and keeps only that record (`GlassesLogProbe.m`, `GlassesLogGate.m`, `CrashRecord.m`). Against C31, C34 brought the new layout (Home, Glasses and Settings, with Developer as the last row of Settings), CarPlay audio (Settings › Voice › Pause music) and the teleprompter list hold (`ListHold.h`): until the glasses report a build identity that is not TMG21's, the phone keeps every teleprompter list message that would give them documents, because TMG21 restarts when it gets one. C32 and C33 were never released. The release record, with every hash, both IPAs and the device status, is in [RELEASE.md](RELEASE.md). The wizard picks the package. One confirmation, Authorize, allows one transfer; there is no arming step.

On glasses with the text size (caps bit 20) Cuckoo › Glasses › Text size chooses Small or Medium for RayNeo's pages. The glasses store it and name it back in their reply; only then does the row say Saved on the glasses. On older glasses the row is greyed with "Needs newer firmware". The size rides on the menu layout messages, so the row and the Menu and wheel page share one link (`MenuLayout.m`, group `menu-layout`).

On glasses with the wear-chip probe (caps bit 21, TMG27) the first part of Developer › Glasses runtime ends with Wear sensor check: what a read-only look at eight I2C addresses found, once after each start. It only shows the answer; the phone can't ask for another look. "Doesn't count" means that a chip known to be there did not answer either, or that the look was not complete (`wear_word.*`, `TDWearText`, group `runtime-status`).

The last part of Developer › Glasses runtime is Head motion: whether it is on, how the glasses answered the last switch-on, how long ago they last saw motion, and how long before their last automatic lock that was. Where they apply, two lines say that motion reports were waiting at that lock, and that the glasses had not checked for 2 s or more. It is read with the status question (`TLK_OP_DIAG`, [docs/lock-design.md](../docs/lock-design.md) §5 in the TMG27 tree) and changes nothing. Glasses before TMG27 don't answer, and the row then says that the firmware doesn't have the check (`TIOLockCheckRows`, group `glasses-lock`).

On TMG20 and TMG22 to TMG26 glasses (caps bit 14) the Battery page (Cuckoo › Glasses › Battery details) reads 7 pages per side and adds "Charge limit":
- "Stop charging at", 60 to 95 % or 100 % (off, the default), with where the level is (Saved on the glasses, or Not saved with Retry); the Glasses page's "Charge limit" row opens the same list, and while no level can be set it is greyed with the reason ("Not connected", "Not read yet" or "Needs newer firmware");
- "Charge to full this time", shown once a level is chosen;
- in Cuckoo › Settings › Developer › Battery lab: "Tell the charger it is full while held" (off by default), the glasses' answer and each side, and the charger: its type, and when it last asked for the level.

The phone keeps the setting and sends it on each connect once a level is chosen, and again when the glasses answer with another setting; the glasses keep it in RAM only. The battery log keeps the start line's page count (C29's samples fell to 4 pages after a few minutes) and writes the limit's status into each TMG20 sample. The design is in [docs/battery-design.md §9](../docs/battery-design.md#9-charge-limit-tmg20--c31), the device check in [RELEASE.md](RELEASE.md#device-check-c31--tmg20).

The measurement hold came with C28 and TMG19 and is in Battery lab: "Measurement: hold charging" (10 s, 60 s, 10 min, Resume charging now), each hold confirmed once; it writes nothing to the battery chips ([docs/battery-design.md §7](../docs/battery-design.md#7-charge-hold-tmg19-measurement-only)). From TMG19 glasses the phone reads 6 pages and offers no limit; from TMG18 glasses, 4 pages and no hold. The Battery page itself came with C27; its All readings page lists cycles, capacity, level, voltage, current and temperature for each temple.

The page Cuckoo › Glasses › Glasses lock came with C24. Its state card locks and unlocks the glasses ("Lock now", "Unlock glasses"), and one group holds "Lock with PIN", the two lock times ("After folding", "When idle"), "Stay unlocked while worn" (on glasses that report head motion) and "Change PIN". The page talks to the lock in the firmware (TMG15 and later); on glasses without it, the page says so and sends nothing more. What the lock does is described in [firmware/README.md](../firmware/README.md) and [docs/lock-design.md](../docs/lock-design.md).

The addon runs its features on RayNeo AI 1.0.21 (1), and on 1.0.37 (557) in C41 (`--host 1037-full --release c41`, profile `ios1037`), which flashes TMG27 or RayNeo's own 1.0.7.22. Without the packager's marker 1.0.37 is download-only and cannot flash. C40 (`--release c40`) has the features off; it records the traffic and flashes RayNeo's own 1.0.7.22 and nothing else.

C41 + TMG27 was released on 2026-12-19 (tags `app/c41` and `fw/tmg27`); its record is in [RELEASE.md](RELEASE.md#c41--tmg27-cuckoo-os-on-strix-os-10722). C40 was released on 2026-12-18 (tag `app/c40`, no `fw/` tag); the owner flashed stock 1.0.7.22 from it the same day. Its record is in [RELEASE.md](RELEASE.md#c40-the-recorder-and-stock-flasher). Its package holds no TMG firmware, so it can't bring the glasses back to TMG.

An older RayNeo app (1.0.2 to 1.0.11) gets no profile, no features and no flashing, and the packager refuses to build for it. The download-only build (`--host 1021`, profile `ios1021-download`) carries no firmware and cannot flash.

The packager accepts only this stock 1.0.21 (1) input:

| Input | SHA-256 |
| --- | --- |
| `Runner` | `9a226b80d3e32b1ec496f45cd51d46bdf5251650225cec99824d9a897f1dd1f2` |
| `App.framework/App` | `0a78cf75acdaf7b9d999cf27edd4ba7424640811e77cd309fc4c27fcb8c49273` |

Get the stock app legally yourself. Do not edit a hash check to make another input pass.

## Earlier builds

Each tagged build is an annotated `app/cN` tag. The tag message gives the build commit, the IPA hash and the paired firmware. The bundled ZIP hashes are in the [release record](RELEASE.md#earlier-releases).

| Tag | Host app | Firmware |
| --- | --- | --- |
| `app/c38` | RayNeo AI 1.0.21 (1), full host | TMG25 (`fw/tmg25`) and stock 1.0.6.11 |
| `app/c37` | RayNeo AI 1.0.21 (1), full host | TMG24 (`fw/tmg24`) and stock 1.0.6.11 |
| `app/c36` | RayNeo AI 1.0.21 (1), full host | TMG23 (`fw/tmg23`) and stock 1.0.6.11 |
| `app/c35` | RayNeo AI 1.0.21 (1), full host | TMG22 (`fw/tmg22`, unchanged from C34) and stock 1.0.6.11 |
| `app/c34` | RayNeo AI 1.0.21 (1), full host | TMG22 (`fw/tmg22`) and stock 1.0.6.11 |
| `app/c31` | RayNeo AI 1.0.21 (1), full host | TMG20 (`fw/tmg20`) and stock 1.0.6.11 |
| `app/c28` | RayNeo AI 1.0.21 (1), full host | TMG19 (`fw/tmg19`) and stock 1.0.6.11 |
| `app/c27` | RayNeo AI 1.0.21 (1), full host | TMG18 (`fw/tmg18`) and stock 1.0.6.11 |
| `app/c26` | RayNeo AI 1.0.21 (1), full host | TMG17 (`fw/tmg17`) and stock 1.0.6.11 |
| `app/c24` | RayNeo AI 1.0.21 (1), full host | TMG15 (`fw/tmg15`) and stock 1.0.6.11 |
| `app/c21` | RayNeo AI 1.0.21 (1), full host | TMG12 (`fw/tmg12`) and stock 1.0.6.11 |
| `app/c20` | RayNeo AI 1.0.21 (1), full host | TMG12 (`fw/tmg12`) |
| `app/c18` | RayNeo AI 1.0.11 (259), full host | TMG11 (`fw/tmg11`) |
| `app/c16` | RayNeo AI 1.0.11 (259), full host | TMG10 (`fw/tmg10`) |
| `app/c13` | RayNeo AI 1.0.7 (230) | TMG9 (`fw/tmg9`) |
| `app/c12` | RayNeo AI 1.0.7 (230) | TMG8 (`fw/tmg8`) |
| `app/c11` | RayNeo AI 1.0.7 (230) | TMG7 (`fw/tmg7`) |

The code for the 1.0.7 and 1.0.11 hosts and the untagged releases (C14, C15, C17) left with C21; it stays in git history. C22 and C23 were device candidates for the lock and are not tagged. C25 (TMG16) was built and packaged on 2026-11-23 but never installed or tagged. Older notes are in git history and in [docs/CHANGELOG.md](../docs/CHANGELOG.md). To go back from TMG24, follow [Going back](OTA.md#going-back) in OTA.md.

## Inputs

The stock app, the signing setup and the release ZIPs stay outside the repo. The scripts read them from `$TURBO_INPUTS/package.env`.

| Variable | Used for |
| --- | --- |
| `TURBO_PROFILE`, `TURBO_SIGN_ID`, `TURBO_DEVICE` | Signing a package |
| `TURBO_APP1021` | Stock 1.0.21 `Runner.app`: every package, `test.py`'s real-app checks and the gate's `host1021` stage |
| `TURBO_APP1037` | Stock 1.0.37 `Runner.app`. Optional until a release lists the host `1037-full`; from then on the gate fails without it. C40 lists it, so the gate needs this now. It may come from `package.env` or from the environment. `turbo-package.sh --host 1037-full` and the gate's `host1037` stage use it too |

No other variable is read. `TURBO_APP107`, `TURBO_PATCHED_APP`, `TURBO_APP1011`, `TURBO_PRODUCT` and `TURBO_FIRMWARE` are ignored.

The packager finds both ZIPs under `$TURBO_INPUTS` at the paths `releases.json` names (`tmg17/…` and `tmg12-emu/stock/…`), and refuses each unless its size and SHA-256 match. The firmware stages compile in the pinned toolchain container (`firmware/toolchain/run.sh`; see the [firmware README](../firmware/README.md#toolchain)).

You need macOS with Xcode (the iPhoneOS SDK), Node, Python 3, and Docker with Compose (OrbStack) for the firmware stages.

## Build

Run the quick check from the repo root:

```bash
bash scripts/turbo-gate.sh --only-build
```

It builds the addon, checks its symbols and the phone pins, and runs the firmware layout checks. The report goes to `build/gate/report.json` in this folder.

To build only the addon, run this in this folder:

```bash
TIO_MAPKIT_ENABLED=1 TIO_IMAGE_RX_LAB=1 TIO_IMAGE_RX_WIDE=1 TIO_DISPLAY_PHONE=1 TIO_DISPLAY_FLASH=1 \
  TIO_OTA_FLASH_ENABLED=1 TIO_CLASSIC_BINDINGS=1 bash build.sh embedded com.rayneo.venus.pub
```

The dylib lands in `build/mapkit/TurboIOPrivateAddon.dylib`. This is the gate's flag set. While `releases.json` has one release, a build that names none is that release, C39.

| Flag | Effect |
| --- | --- |
| `TIO_MAPKIT_ENABLED` | Apple Maps navigation. Turns on `TIO_DISPLAY_PHONE`; needs the `embedded` mode. |
| `TIO_DISPLAY_PHONE` | The phone-side display and navigation runtime |
| `TIO_DISPLAY_FLASH` | Marks the addon as a flash build, which the packager requires. Needs `TIO_DISPLAY_PHONE=1` and `TIO_OTA_FLASH_ENABLED=1`. |
| `TIO_OTA_FLASH_ENABLED` | Compiles the firmware wizard and its gate. It does not authorize a flash. |
| `TIO_IMAGE_RX_LAB`, `TIO_IMAGE_RX_WIDE` | Developer and research tools |
| `TIO_CLASSIC_BINDINGS` | Links without chained fixups |
| `TIO_RELEASE=cN` | Selects release `cN` in `FirmwarePins.h`. Needs `TIO_OTA_FLASH_ENABLED=1`. With several releases in `releases.json`, a build without it fails. `preview/build.sh` takes the first release when it is not set |
| `TIO_APPLE_AI` | Apple on-device answers (see below) |
| `TIO_WIRE_LOG` | The wire log recorder (see below) |
| `TIO_DEV` | Turns on `TIO_IMAGE_RX_LAB` |

## Package C39

Run from the repo root:

```bash
bash scripts/turbo-package.sh --host 1021-full --wire-log <label>
```

The script:

1. Builds the addon fresh with the gate's flags. It checks that the dylib names the release in `releases.json` (today `c39`) and carries the full-host gate symbols and the marker `FULL-HOST-GATE-01`.
2. Checks both ZIPs against `releases.json`.
3. Patches and signs the stock 1.0.21 app with the addon and both ZIPs (bundle resources `TurboWeReadCandidate.zip` for TMG26 and `TurboStockFirmware.zip` for stock).
4. Writes `TurboIO-local-only.ipa` and `report.json` to a new folder, `$TURBO_INPUTS/signed-<YYYYMMDD-HHMM>-<label>`. The report must read `SIGNED_NOT_DEVICE_ACCEPTED`.

Logs go to `$TURBO_INPUTS/package-logs/`. The script never installs anything.

`--host` is required: `1021-full` for the flashing build, `1021` for the download-only build, `1037-full` for C40. Any other host exits with code 2. `--release cN` is needed only when `releases.json` lists more than one release for the host.

`--host 1037-full` also needs `--wire-log`, because recording is what C40 is for. Its release is stock-only: the package holds RayNeo's ZIP and no TMG ZIP, and `report.json` says so. The release's entry in `releases.json` decides this. When the TMG ZIP of a normal release is missing, the script stops.

Options:

- `--build-only`: build and check the addon, then stop before signing.
- `--wire-log`: add the wire log recorder.
- `--apple-ai <new-directory>`: build with Apple on-device answers and bundle `TurboAppleAI.dylib`.

Install the IPA over the existing RayNeo app (`com.rayneo.venus.pub`). Never delete that app: deleting it wipes the pairing and the flash gate's state. Then flash with [OTA.md](OTA.md).

## Test

Run the full gate from the repo root:

```bash
bash scripts/turbo-gate.sh
```

That is the commit level. `--candidate` runs every check with no cache, and `--release` adds the release-only firmware stages and the previews (see [AGENTS.md](../AGENTS.md#build-and-check)).

It first runs the private-input check, the build and symbol checks, the pins check, the toolchain check and the cache decision. At the commit level, the cache skips a half (firmware or phone) when a recorded pass had exactly the same inputs, and never with a dirty tree (`scripts/gate_cache.py` lists what each key covers). Then these lanes run at the same time:

- the firmware layout checks (`fw-layout`);
- one build of the firmware tree that must equal its pinned ZIP (`fw-tree-pin`; at `--release`, `fw-build` makes the build with its object checks and `fw-audit` follows);
- the node package tests, then the `host1021` stage: two `--build-only` package runs, one per 1.0.21 host, and the `host1037` stage: one for each release made for 1.0.37. Both rebuild `build/mapkit`, which the node tests read, so they wait for them;
- the source audit;
- at `--release`, `fw-rebase` and `fw-reproduce`;
- at `--release` (or with `--preview`), the preview screenshots, which take about 17 minutes and are the longest lane.

One full `test.py` run for the first release in `releases.json` starts once `fw-layout` and `fw-tree-pin` have passed. Every other release then gets the release groups alone. When the cache skips a half, `test.py` leaves out that half's groups (`--half`) and records each with the cache's reason. The first failure stops the other lanes, and the report records each stopped stage. `--skip-tests` skips everything from `test.py` to the host stages. `--serial` runs one stage at a time in the old order, and `test.py` one step at a time. `TIO_JOBS` sets how many steps `test.py` and the layout checks run at once (default 8).

To run `test.py` yourself, from this folder:

```bash
python3 test.py --firmware <the release's TMG ZIP> --stock-package <stock 1.0.6.11 ZIP> \
  --tree-firmware <ZIP built from firmware/> --app1021 <stock 1.0.21 Runner.app> --only <groups>
```

- `--firmware` must be the release's first ZIP: the TMG ZIP, or RayNeo's 1.0.7.22 for C40. `--release` is required while `releases.json` lists more than one release.
- A stock-only release has its own form of the release groups. What needs a TMG build, two packages or the 1.0.21 host is skipped, and the report gives that reason.
- `--stock-package` is the stock ZIP; `python3 -I ../firmware/tools/phone_pins.py --inputs "$TURBO_INPUTS" --resolve c39 --package STOCK-1.0.6.11` prints its path.
- `--tree-firmware` is the ZIP built from the current `firmware/` tree, for the tree audit. It defaults to `--firmware`.
- `--only` takes a comma-separated list of groups. Leave it out to run every group. [tests/manifest.json](tests/manifest.json) lists every test file and its group.
- The run stops when a release's host has no stock app and one of the groups it runs reads that app. Without `--only` this counts for every release in `releases.json`. The message names the option, the `package.env` name and the groups ([tests/release_inputs.py](tests/release_inputs.py)).
- Steps run 8 at a time (`TIO_JOBS`), and `--serial` runs them one at a time, in order. The first failure stops new steps from starting, and the run ends naming each failed step.
- Each step has a time limit: six times its time in [tests/step-seconds.json](tests/step-seconds.json), at least 120 s, or 600 s for a step not listed there. `TIO_TIMEOUT_SCALE` multiplies every limit. Each run writes its own times to `step-seconds.json` in its output folder. To re-measure, copy that file from a full gate run over `tests/step-seconds.json`.
- `--half firmware` runs only the firmware groups (`tmg4-host`, `tmg9-wheel-hook`, `tmg9-detent`), and `--half phone` only the others; `--half-reason` is the reason recorded for the groups left out.
- The gate passes `--layout-steps-done` (the `fw-layout` report: those steps are skipped here, with the reason) and `--tree-build` (the `fw-tree-pin` build). Without them, `test.py` runs those steps and builds the tree itself.
- Logs and test binaries go to `build/tests`, or to `--out`, with `report.json` and `step-seconds.json`.

The release groups are `pins`, `archive`, `directory`, `flash`, `flash-sequence-1021`, `flash-sequence-1037`, `flash-packages`, `release-host`, `feed`, `feed-wirelog`, `folder-note-wirelog`, `feed-restart`, `wizard`, `tmg4-wizard`, `tmg4-wizard-1037`, `ios1021-full-guard`, `ios1021-full-edge`, `ios1037-full-guard`, `ios1037-full-edge`, `phone-ota-gate` and `firmware-export`. `flash-sequence-1021` replays the request order recorded during the TMG12 flash of 2026-11-15, with TMG17's sizes. The lock page and its commands are in the `glasses-lock` group. The guard sweeps are compared with digests pinned in `test.py`.

Run the packager tests with `node --test package.test.mjs`.

Host tests and previews do not show that a build works on the glasses. Only a check on the device does.

### Reproducible build check

Run from the repo root:

```bash
bash scripts/repro-check.sh --apple-ai --wire-log   # the flags of a packaged build
bash scripts/repro-check.sh                         # defaults: --host 1021-full; also --host 1021 or 1037-full, --release cN, --rev <commit>
```

The script builds one commit twice: once from a `git archive` export (no git) and once from a temporary `git worktree` at a path of another length. Both go through `turbo-package.sh --build-only`. It then compares the unsigned `TurboIOPrivateAddon.dylib`, and with `--apple-ai` also `TurboAppleAI.dylib`, byte for byte, and fails on any difference. It builds only committed content, copies the private bootstrap sources from `$TURBO_INPUTS/private-backup/ios107` after their SHA-256 check, signs nothing and touches no device. It is not a gate stage: run it once before a release.

- The claim covers the unsigned dylibs with the pinned inputs. A signed IPA carries a signature and timestamps and is never byte-identical.
- Both builds need the same Xcode and iPhoneOS SDK. Another Xcode changes the SDK version in the load commands, so the dylib differs (this happened to C13). Each package run writes the versions to `toolchain.txt` in its log folder.
- The build commit that Clench Lab records comes from git in a checkout and from `BUILD_COMMIT` (filled by `export-subst`) in a `git archive` export. Both give the same 12 characters.

## Wire log (`TIO_WIRE_LOG=1`)

The wire log records the traffic between the RayNeo app's Dart layer and its native layer, one JSON object per line. Without `TIO_WIRE_LOG=1` the addon has no recorder symbols or strings; the gate and the packager check this.

- It records calls into the RayneoNet bridge with their results, native-to-Dart messages on the `rayneonet` and `rayneo_venus_sdk_plugin` channels, and Dart-to-native calls on the other `rayneo` and `venus` channels.
- Each recorded call and its result say whose call it is in `origin`: `rayneo`, `cuckoo` or `unknown`. It is read from where the code of the call's reply block lives; a call without a reply block can't be told apart and is `unknown`. Messages from the native layer are no one's call and have no `origin`.
- It changes no arguments, results, ordering or threading, and it bypasses no gate.
- **Texts are written as their length.** This holds for what is said, answers, captions, translations, to-dos, calendar entries, calls, notifications, places, routes, the app's own log lines, and the report on each web request that the glasses make through the phone (`onRNAnalyticsEvent`: host, path and error text; a report of another kind keeps a number only under a known name). Field names, IDs, states, error codes, order and times stay, and so do numbers with a name. A text under a name the recorder does not know is hidden, and so is everything in the parameters of a spoken command. One exception: a hidden text keeps RayNeo's own fixed words for why an update stopped beside its length (`<redacted len=45 stop=start_ack_timeout>`), from a closed list in `WireLog.m` (`UpdateStopWordsIn`), so the log of a flash day shows why the app stopped.
- **Hidden on every channel:** positions (latitude, longitude, altitude, coordinates), the lens prescription, the user's name, and the names of the glasses and other devices. Speed and direction are hidden on text channels and beside a position. A file name is its length and its ending; its folder stays, and so do a name that is only an ID and the fixed names of Cuckoo's own files (`turbo-music.tmu`, …).
- **A glasses frame is kept in full only when it is known to hold nothing private:** update, log, pairing and capability messages (business 6: the functions each side has and their versions, such as `app.aisubtitle.segment`), and the launcher commands listed in `LauncherFrame` (`WireLog.m`): requests, settings, states and our firmware's number records. A listed command is opened, too, when its payload holds anything but `value`, `mode`, `version` and `data`, when a key stands in it twice, when one of our own records isn't hex, or when the `data` of a stock command holds more than one short word or numbers and yes/no values with a name. The glasses' answer to a card keeps its result, and a camera record with a piece of a picture keeps its first 28 bytes. A piece of a firmware file keeps the piece's name, start, size and SHA-256 (no SHA-256 when the piece holds the text "TLK:", which starts a lock record); bytes that only look like one, in a message without the update number, keep their type and length. A lock message that sets the PIN is written as its kind, request number and length only.
- Every other frame is written as version, type, its JSON with each text as its length, and the number of its bytes; it cannot be replayed. This covers speech and text, navigation, files, every dashboard card, health values, the glasses' general status, and any command or business number the recorder does not know. A number in the JSON stays when its name is a code, an ID or a count, but nothing below `data`, the content of a launcher command, stays; in speech and text frames every number with a name stays, in navigation frames none. To keep a new command in full, read what it carries, then add it to the list and to `TestLauncherFrames`.
- A frame or message that cannot be read is only its length. When a call, the message inside it and its reply name different business numbers, the frames are opened, whatever the numbers are.
- Other byte fields keep only their length, SHA-256 and first 32 bytes, the pieces of a file transfer only their length. Credential-like values and device, account and user IDs are replaced before writing. Cloud, login, account, analytics and health channels are logged by size only, and so is `rayneo_platform_integrity/evidence`, the proof of the phone and the app (1.0.37).
- **Still in a file:** numbers with a name on text channels, such as the start and end of an appointment, distances and durations; the link's own error texts (a name in quotation marks in the report of a failed file transfer is its length); folders and file endings; and the texts of channels that are not text channels, but one of more than 262,144 characters is only its length. Treat a file as private.
- **Known limit: a single word can still show on a text channel** (up to 64 characters, also with `.`, `:`, `#`, `+`, `-` or one `/` in it, such as the name of a web server) when it stands under a known code name (`type`, `reason`, `status`, …) or is itself used as a field name. To show or hide a name, change the lists in `TIOWireLogIsText` and `IsShown` (`WireLog.m`); `TestTextNames` lists every channel with its decision.
- The call that hands over RayNeo AI 1.0.37's app certificate, `rayneonet_registerAppIdentity`, is recorded by name; its result says `answered` or `error` and nothing more.
- **Known limit: device IDs can still be in a file.** An ID is recognised by its name (`deviceId`, `device-id=`, `id`, `identifier = …`). One that stands alone in a text ("connected to <ID> now") or inside a glasses frame has no name to go by and stays. Remove such IDs by hand before you share a file.
- Open Cuckoo › Settings › Developer › Wire log and switch on "Record channel traffic" to start it; it asks each time you switch it on, with what the file holds, and starts on "Record". "Start recording at launch" is off by default and asks the same way. The firmware page shows that switch in its first step, with **Fix** while it is off; it does not hold the install.
- Files go to `Documents/turbo-wirelog/wirelog-<UTC time>.jsonl`, 20 MB per file and 200 MB in all; the oldest are dropped first. Use **Export logs** to share them. They can hold device identifiers and message contents: share them only privately with the developer, never in a public issue.

Tests: the `wire-log` group.

## Flash copy and the installer mark

Cuckoo › Settings › Developer › Flash copy copies the glasses' flash to the phone, read-only ([design](../docs/flash-dump-design.md)). Its last section, **Installer**, says which of the glasses' two installer copies is in use.

- Read it before you install a newer Strix OS version, and install that only when it says **A**. If it says **B** or **Unclear**, stop and ask.
- The glasses refuse in the first five minutes after they start.
- It reads 512 bytes, uses the first 8 and keeps no file. It works while the wire log records, but not while a flash copy runs.
- The answer is of this connection. It goes back to "Not read" when the glasses disconnect or run other firmware, and when an install starts.
- Other code asks `TIOInstallerCopyNow()` (`InstallerMark.h`). Only `TIOInstallerCopyA` is a yes. Ask before the install is authorized.

Tests: the `flash-dump` and `flash-dump-page` groups.

## No-network answers (`TIO_APPLE_AI=1`)

With this flag, the Apple on-device mode (3), or the endpoint mode (2) with Apple fallback, answers after the host's final speech result when no official reply arrives. Keep the RayNeo app in the foreground. After each launch, finish one official Q&A, then choose the mode again in Cuckoo › Settings › Answer with; launch resets Answer with to "RayNeo assistant" (0). Status, the wait time and a copyable event timeline are in Cuckoo › Settings › Developer › Apple Intelligence. The timeline never stores questions, answers or error text.

Tests: the `no-network-turn` group.

## Local translation

The optional translation module and its models are described in [local-translation/README.md](local-translation/README.md).

## License

The source is under the [PolyForm Noncommercial License 1.0.0](../LICENSE). Third-party licenses are unchanged.
