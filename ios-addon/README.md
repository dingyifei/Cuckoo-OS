# iOS addon

The Cuckoo OS addon runs inside the RayNeo AI app on the iPhone. This folder holds its source, the build script, the packager and the tests. The flash steps are in [OTA.md](OTA.md).

You build, sign and install the app yourself. No signed IPA is published.

## The current build: C44

C44 + 1.0.7.22.2 is the current pair ([release record](RELEASE.md#c44--107222-screenshots-and-your-song-on-the-dashboard)). C44 runs in RayNeo AI 1.0.37 (557), full host (`--host 1037-full`, Info.plist `TIOHostProfile` `ios1037`).

The files, hashes and packages of every release are in the [release record](RELEASE.md). A release's entry is in `releases.json`, and its generated pins are in `firmware-pins-cN.json`. An entry whose TMG package has no `zip` is a [candidate](#package-a-candidate): it has no pins in the repository.

C44 carries the features below on RayNeo AI 1.0.37. What changed with this pair is under [New in this pair](RELEASE.md#new-in-this-pair). `FeatureList.h` says which features are on. Off: the editor for the old dashboard cards (`cards`), `todoCreate` and `imageUpload`.

## What the addon does, and where

What the features look like is in the [project README](../README.md#what-it-looks-like), and how the pages are built is in the [design spec](../docs/design-system/SPEC.md). This part names the code, the rules and the test groups. Settings keys, stored files, wire names and the IPA's file name keep the old name, Turbo.

### Music

- **The song** comes only from the glasses, which read it from the iPhone (`MediaFeed.m`, `MediaRuntime.m`, `chooseOwner` in `MusicPlayer.m`). There is no switch and no Spotify sign-in. The Now Playing section always shows its status row, which names the reason when there is no song: not connected, a firmware without the feature, the boot guard still deciding, not running, or still checking (until the first status ask is answered or 3 s old). The capability bit (15) is kept for the current glasses and link, so after a reconnect with the phone locked the song comes back with the first record. The glasses send a song's records once per link. When iOS starts the app in the background, some of them can come before RayNeo's first message names the glasses; then the phone asks for the set again. It is the only question about the song that also goes out in the background (the commands below go out there too): to glasses that have sent a record on this link or whose status has the bit, at most three times per song, and never during a firmware update (group `media-background`). An app that starts while the glasses keep their link gets no records; the song is then known at the glasses' next state report (a pause, a jump, the next song), or once the app is in front. `media_codec.c` is the firmware's copy byte for byte (groups `media`, `media-caps`, `media-caps-gate`, `media-latch`, `media-feed-log`, `music-glasses-source`).
- **Commands** (`MediaRemote.m`, `MusicControlsRow.m`). The phone learns on each link whether the glasses take commands, by asking them once; without an answer the page shows no controls. One command is out at a time, each with a new request id, never sent twice and never a toggle. After "no answer" the phone holds the next command until the late answer or 10 s. A key on the glasses goes back as the same command (groups `media-remote`, `music-glasses-controls`, `music-controls-row`, `music-panel`).
- **Album covers** (`CoverLookup.m`). A song is looked up on Apple's iTunes Search by title, artist and region, behind the switch "Album covers" (`TurboMusicCoversV1`, on by default). A cover is used only when title and artist match, and the album matches or the lengths are within 2 s. The caches last only while the app runs. From C43 on, covers and lyrics are looked up only while somebody can see them: "Show on glasses" is on, the page is up on the glasses, or the Music page is open with the app in front (groups `music-cover-lookup`, `music-glasses-cover`, `music-glasses-source`).
- **Lyrics lookup** (`MusicLyrics.m`): the published names first, then, when the song's length is known, once more with plainer ones (no "feat." or remaster note, the first artist, the other Chinese script). A result must be within 2 s of the length; one found under the plainer names must also have the same title and an artist in common, and one for a song without an artist the same title. A miss is kept for an hour in memory, and nothing of 30 minutes or longer is asked, nor a title with neither an artist nor a length (a radio stream). A length that comes after the title asks lrclib again. Two lines of one time become one row, `[offset:+500]` makes lines earlier, and a pause of 5 s or more shows "…" (group `music-lyrics`).
- **Lyrics lead** (`MusicLead.h`, the Music page's stepper, `TurboMusicLyricsLeadMsV1`): the lens shows each lyric line up to 3 s earlier, 0.5 s while nothing is stored. The position in the music packets is the song's position plus the lead; the lens uses it only to pick the line, and its answers carry it back, so positions in a wire log include the lead. The phone's own page, the demo song and songs without synced lyrics are not moved (groups `music-lead`, `music-lead-player`, `music-lead-packets`, `music-lead-row`).
- **Music clock** (`MusicClock.h`): the lens gets a new position at once when it is more than 0.3 s off what it was last told (the glasses report a correction over 0.4 s), and a new song opens only once its own position is known, after 0.4 s at the latest (groups `music-clock`, `music-lead-player`, `music-glasses-source`).
- **When the page opens** (`MusicPlayer.m`, made with the first song from the glasses, `TIOMediaSetPlayer`): by itself only for a song that plays, a new one or one that starts to play and hasn't been shown yet, with "Show on glasses" on and the page not closed with the back key. A close with the back key is stored (`TurboMusicClosedByWearerV1`), so it also holds after iOS has ended the app and started it again, until Music is opened on the glasses or "Show on glasses" is turned on. A new song that is paused, and the empty card, go only to a page that the glasses say is up and lit (a TMU1 QUERY, `whenAwake:`); they never light a dark page, and a lost link or a paused feed sends nothing. Until the next song or the card goes to the page, clock packets carry the song that it has. While the feed only pauses, a key on the glasses leaves that song on the page (the phone says for 3 s that the controls aren't ready), and a press on the dark page lights it with that song. Music opened on the glasses, "Show on glasses" turned on and the test bench show whatever is there (groups `music-glasses-source`, `music-navigation`, `music-lead-player`, `features-off-reactions`).
- **When the page goes dark.** The glasses count "Screen timeout" (30 s, 1 min, or Never, the default) from the last opening; the phone names it in every clock packet. From C43 on, with Never, a page that has played nothing for 60 s (a paused song, the empty card, a feed that stopped) gets 30 s in its packets, so it goes dark at the next one. A song that plays opens it again. An opening and a key on the lit page begin the 60 s anew; a knob turn on the dark page doesn't light it and changes nothing about that (`restQuietPage` in `MusicPlayer.m`; groups `music-glasses-source`, `music-panel`).
- **The music bridge** (`MusicBridge.m`) sends an OPEN again when the glasses refuse it as busy right after the phone's own CLOSE. It leaves its failed state when the lens asks to resume, when "Show on glasses" is turned off and on, or at link-up, sends nothing while the link is down, drops an OPEN still waiting when the link is lost, rests when the glasses have no menu to show the page in (BUSY on any packet), and answers every key from the lens (group `music-bridge-busy`).
- **Counters.** Wire-log builds show the feed's counters and the glasses' own music counters since their last start on the Music page (`MusicUI.m`, `MediaRuntime.m`).
- **Old settings.** The stored Spotify Client ID, redirect address and keychain sign-in are deleted once (`MusicPlayer.m`), and `TurboMediaAnyAppV1` at every start (`MediaRuntime.m`). The lyrics switch keeps its old key, `TurboSpotifyLyricsV1`.

### The glasses' settings

- **Text size** (caps bit 20): Small or Medium for RayNeo's pages. The glasses store it and name it back in their reply; only then does the row say Saved on the glasses. On older glasses the row is greyed with "Needs newer firmware". The size rides on the menu layout messages, so the row and the Menu and wheel page share one link (`MenuLayout.m`, group `menu-layout`).
- **Dashboard** (feature `board`; needs firmware that takes a layout, `TD_CAP_BOARD_STORE`; from C43 on). Glasses › Dashboard arranges the home page of the glasses: Main, up to three pages on each side, what each block shows or opens, the two ends of the wheel and the long press ([user guide](../docs/dashboard.md)).
  - **The draft** stays on the phone, one for each pair of glasses, as the same record that the glasses store (`BoardDraft.m`, `BoardRecord.c`; rules of what fits where in `BoardEdit.m`). The files are excluded from backup, and no file or file name holds the pair's id. A layout arranged before any glasses are connected goes to the first pair that has no draft yet, from C44 on also on a phone restored from a backup. A draft that could not be written for lack of storage is written once there is room, from C44 on also when another pair is connected by then. Parts of a layout that the app can't change are kept as they are.
  - **Sending** (`BoardLink.m`, `BoardSend.m`): only a tap on Send to glasses or Reset layout changes the glasses. The page says Saved on the glasses only after they confirmed it or a read-back is equal. When the glasses hold another layout than the phone knows, the page asks which one to keep. Without the capability the page can be used, and the button is Update firmware.
  - **The picture** (`BoardLens.c`, `BoardLensView.m`) is drawn by the firmware's own code and font tables over example data, so a tile or a line is where the glasses put it. The three clock styles in RayNeo's font are drawn in the phone's font and called approximate; Main is laid out around the size that the glasses measured for them (`BoardClockBox.h`). The font licenses are under Settings › Font licenses.
  - **Events and to-dos** reach the dashboard only while the schedule widget and the to-do widget are on in RayNeo's dashboard settings. The app reads that list, never changes it, and says so on the page when a widget is off (`BoardWidgets.m`).
  - **Now playing** on Main (from C44 on; off in the built-in layout) needs firmware 1.0.7.22.2, which reports it in its answer to the layout question (`TB_CFG_SONG` in `board/tb_cfg.h`, `song` in `BoardLink.h`). On connected glasses without it the row is greyed with "Needs newer firmware"; a layout that has the line keeps it, and its switch can still turn it off.
  - Groups `board-record`, `board-draft`, `board-link`, `board-ability`, `board-widgets`, `board-lens`, `board-edit`, `board-words` and `board-page`. The preview screens are the `board` list in `preview/shoot.sh`.
- **Glasses lock.** The state card locks and unlocks the glasses ("Lock now", "Unlock glasses"), and one group holds "Lock with PIN", the two lock times ("After folding", "When idle"), "Stay unlocked while worn" (on glasses that report head motion) and "Change PIN". On glasses without the lock the page says so and sends nothing more. What the lock does is in [docs/lock-design.md](../docs/lock-design.md#13-the-lock-in-the-releases) (group `glasses-lock`).
- **Battery details and charge limit** (`BatteryInfo.m`, group `battery-info`). The page reads each temple's gauge and shows each side from the newer of the readout and the charge-limit reply; the Home card shows both sides or none. On glasses with caps bit 14 it reads 7 pages per side and adds "Charge limit":
  - "Stop charging at", 60 to 95 % or 100 % (off, the default), with where the level is (Saved on the glasses, or Not saved with Retry); the Glasses page's "Charge limit" row opens the same list, and while no level can be set it is greyed with the reason ("Not connected", "Not read yet" or "Needs newer firmware");
  - "Charge to full this time", shown once a level is chosen;
  - in Developer › Battery lab: "Tell the charger it is full while held" (off by default), the glasses' answer and each side, and the charger: its type, and when it last asked for the level.

  The phone keeps the setting and sends it again on each connect and when the glasses answer with another setting; the glasses keep it in RAM only. Older firmware has no limit and gives fewer pages. The battery log writes the limit's status into each sample. Battery lab also has "Measurement: hold charging" (10 s, 60 s, 10 min, Resume charging now), each hold confirmed once; it writes nothing to the battery chips. The design is in [docs/battery-design.md](../docs/battery-design.md).

### Developer pages

- **Flash copy** (`FlashDump.m`, `FlashDumpUI.m`, `dump_codec.*`): [below](#flash-copy-and-the-installer-mark).
- **Glasses shell** (`GlassesShell.m`, `GlassesShellUI.m`, `GlassesShellSend.m`, `shell_codec.*`; feature `glassesShell`). Eleven fixed read-only commands (version, uptime, free, df, ls, stat, cat, ps, log, peek32 of the chip ID word, brstate), behind the switch "Read-only commands" (off until turned on, with a confirmation). The row is greyed until the glasses report caps bit 22 (shell-v1, TMG27). Requests are 74-byte `TSQ:` records, replies `turbo_shell_v1`; neither is on a wire-log list, and a canary test shows neither is recorded. The phone refuses first (link, app in front, update gate, flash copy, backup refresh, caps, the codec's path rules), the glasses again with their own gate. Output stays in RAM until the page closes; Save writes one 0600 file in a 0700 folder excluded from backup; there is no share row (groups `glasses-shell`, `glasses-shell-page`, `shell-codec-phone`).
- **Heading test** (`HeadingProbe.m`, `HeadingProbeUI.m`, `HeadingProbeSend.m`, `heading_codec.*`; feature `headingProbe`). Starts and stops stock's own heading channel on the glasses (business 0x58) and shows each value next to the phone's magnetic heading, which comes from the compass that Navigation uses. Only a tap on Start sends a START; it is refused without glasses, during a firmware update, a flash copy, a trip or the map without a route. The glasses answer a START with a result (type 0x81): when they refuse it, the page says so with their number and the test ends, and when they took it but send no value, the page says that. More than 3 seconds without a new value is shown too. Values come without a direction until the glasses accept a calibration of their compass, so the page says why, with the glasses' reason number, and what to do. About once a second the glasses also send how far that calibration is (DIAGNOSTICS, type 0x84), and the page shows it in their own words: the stage of three, how far the head moved across left and right and up and down as they count it and what the stage needs, whether they took or refused the last try and why, and how many compass readings they used. It says that a calibration was refused only when the glasses say so; when these messages don't come, it only says that there is no direction yet and what to do. The glasses clear a refusal when they throw everything away and start over, so one that ends that way shows only as Started over and as a line of their log, and Last try then says "None since the last (re)start". While a test runs, the phone's screen stays on. A STOP goes out on Stop, when the page closes, when the app goes to the background, when one of those begins, and after a refusal that doesn't show that nothing runs. The glasses may ignore that last one, so the page then says that they may still be measuring, and that Start and then Stop ends it. The STOP is never sent to other glasses: when the ones that got the START can't get it (RayNeo turned to another pair, Cuckoo OS doesn't know them at the moment, the link dropped), it waits until they are back. While the app is not active, as under Control Center, the phone's compass is off and no pair can be marked. Mark notes a pair of directions, or the phone's direction and the turn while the glasses have none, at most 40 times. Each mark also keeps the phone's accuracy and how the phone was held (pitch and roll from Core Motion, which needs no permission), the glasses' turn and tilt, and the sensors' last readings (SENSOR_SNAPSHOT, type 0x87: acceleration, rate of turn, and the compass as read and corrected). Copy marks copies the marks with all of that, a summary and the last 40 lines of the glasses' own log about the calibration (LOG, type 0x85; of the "grid norm" line, which comes about every second, only the last of a run stays), without a location or a device ID. From a mark's readings the direction can be worked out again with the formula in `heading_codec.h`, except for the rotation between the motion sensor and the head, which no message holds. A session makes stock save its compass calibration on the glasses when it has reached the last stage (groups `heading-codec`, `heading-probe`, `heading-probe-page`).
- **Glasses screenshot** (`GlassesShot.m`, `GlassesShotUI.m`, `GlassesShotSend.m`, `dump_codec.*`; feature `screenshot`; from C44 on). A picture of what the glasses draw, 540 x 220 pixels, for the left or the right eye ([design](../docs/screenshot-design.md)). It needs caps bit 25 (firmware 1.0.7.22.2); without it nothing is sent and the page says "Needs newer firmware", or that the glasses switched Cuckoo OS off for this start.
  - Take screenshot sends one request, In 5 seconds the same after a countdown on the phone. Both are refused without glasses, during a firmware install, a flash copy or the installer check. Leaving the page, the background and Stop end a try. The phone waits 10 seconds for the answer and doesn't repeat a try by itself.
  - Only a file of the right length, MD5, form and eye becomes a picture. After a failed try the page says why; an earlier picture then stands under "Earlier picture", with its own time.
  - The last picture is in `Library/Application Support/TurboIOPrivateAddon/Screenshot/` (0700, files 0600, not in the phone's backup) as `last.png`, `last.bin` and `last.json`. The next picture replaces it; Delete removes it, and so does the app after 24 hours: at a start, back at the front, while the page is open, and at each change of the connection or of the glasses' status. Save to Photos and Share picture run only from a tap.
  - It works while a wire log records. The log gets one line for each try, "screenshot taken" or "screenshot failed" with the result, and never the picture.
  - Groups `glasses-shot` and `glasses-shot-page`; the preview screens are the `shot` list in `preview/shoot.sh`.
- **Crash record** (`GlassesLogProbe.m`, `GlassesLogGate.m`, `CrashRecord.m`; groups `crash-record`, `glasses-log-gate`). When the glasses crash, they save the end of their system log in a crash slot. Fetch record, after a confirm, sends the request the RayNeo app uses for glasses logs, once. The glasses pack their logs into an archive and send it; Cuckoo OS checks its MD5, keeps only the crash record, deletes its copy and uploads nothing. The answer and the file events of that task are taken out before RayNeo's app sees them. The file receiver's own copy of the whole archive stays in the app's temporary folder until RayNeo's SDK clears it. A fetch is refused for two minutes after the RayNeo app sends its own log request, and that app's log requests are held back while a fetch is open. The page waits 90 s for the answer and 10 minutes for the archive.
  - What a fetch does on the glasses (read in the 1.0.6.11 firmware): they save their system log ring as `syslog.0.lz4` and delete the older system log files, as every stock log export does; they hold the high CPU clock and pause their usage events, stats and link trace until the transfer ends (at most 10 minutes). The crash slot is only read, so every fetch brings back the same record until the glasses crash again.
- **Sensor log** also lists the crash lines the glasses print at a start, at most 20.
- **Glasses runtime** (`TDPhoneUI.m`) only reads and changes nothing on the glasses:
  - Firmware and build (`FirmwareNames.*`, group `firmware-names`): the running firmware's name, by the build code of the glasses' last status reply, and the code. A released build, or the one this app carries, reads "Cuckoo OS" with its label; any other build of ours, also one with the same label, reads "Cuckoo OS, unknown build". It reads "Not known" without a reply on the current connection, which is also the case on RayNeo's own firmware, since that doesn't answer. Step 1 of the firmware wizard shows the same name as "Firmware now", until an install is confirmed. Nothing is allowed or refused by it.
  - Recovery backup (`backup_word.*`, group `backup-caps`). The verdict is shown only for the current connection and the firmware that runs now; after a link drop the page says "Not checked" and when the last answer was read. It doesn't compare the contents; [tools/flash-dump](../tools/flash-dump/README.md) does that on the computer, from a flash copy.
  - Wear sensor check, only from glasses with TMG27 up to 1.0.7.22.1 (caps bit 21): what a read-only look at eight I2C addresses found, once after each start. "Doesn't count" means that a chip known to be there did not answer either, or that the look was not complete. On the glasses it runs out of time, because the bus driver waits about 1 s at a time, so newer firmware leaves the check out and the row is not there (`wear_word.*`, `TDWearText`, groups `runtime-status` and `wear-word`).
  - Head motion: whether it is on, how the glasses answered the last switch-on, how long ago they last saw motion, and how long before their last automatic lock that was. Where they apply, two lines say that motion reports were waiting at that lock, and that the glasses had not checked for 2 s or more. It is read with the status question (`TLK_OP_DIAG`, [docs/lock-design.md](../docs/lock-design.md) §5). Glasses before TMG27 don't answer, and the row then says that the firmware doesn't have the check (`TIOLockCheckRows`, group `glasses-lock`).
  - A Bluetooth line, only while the glasses run on TMG26's spare Bluetooth file.

### Voice and audio

With Settings › Voice › Pause music on (the default), a glasses wake's answer plays under the Playback audio category, so music pauses instead of the car switching to its call-quality voice path. When the turn ends, the phone releases the audio session and tells other apps that they may resume. Read answers aloud does the same. From C44 on, if iOS refuses that category, as it can with the app in the background, the session gets back the setup it had, and the answer plays under that. Off keeps the RayNeo app's own handling. The rules are in `AssistantAudioCore.h`.

Answer with shows what really answers. A Custom model that cannot send (no valid address, no model name or no saved key) answers through Apple on-device when the build has it, it is available and its fallback is on. When nothing can answer, the row reads "No answer" and questions get an error reply.

### What keeps running

- A trip keeps running when you leave Navigation or close Cuckoo. Home shows it as a strip with End, and the glasses reconnect by themselves when you come back to the app. When the focus timer runs on the phone, a running or paused session keeps its time left when you save a new length.
- The map without a route starts only when **Map without a route** is on under Navigation › Options and RayNeo AI is in front on the phone. Once it runs, it also comes back on the glasses with the phone in a pocket, until 30 minutes after its page closed. Navigation › ⋯ › **Map requests from glasses** lists when the glasses asked for it and how far each request got. The phone keeps the newest 30 in `Library/Application Support/TurboIOPrivateAddon/map-requests.json`: the time, whether RayNeo AI was in front and the result, never a position.
- Control Center, a banner, a call or a permission alert does not stop the camera remote or live captions, with one exception (from C44 on, the page then says so and offers to resume): a call that fills the screen, or that you answer, takes the microphone and stops captions. Going to the background does, and coming back offers one tap to start again. From C44 on, the phone doesn't lock by itself while captions run; locking it stops them.
- Closing Battery details stops its readout. A Knowledge & agents connection file in the app's Documents folder is deleted once read, also when its connection is refused.

## Which RayNeo apps it runs in

C44 runs in RayNeo AI 1.0.37 (557) (`--host 1037-full --release c44`, profile `ios1037`) and flashes 1.0.7.22.2 or RayNeo's own 1.0.7.22. The wizard picks the package. One confirmation, Authorize, allows one transfer. Without the packager's marker 1.0.37 is download-only and cannot flash.

Any other RayNeo version gets no profile, no features and no flashing, and the packager refuses to build for it.

The packager accepts only this stock input (`HOST_PROFILES` in `package.mjs`):

| App | `Runner` SHA-256 | `App.framework/App` SHA-256 |
| --- | --- | --- |
| 1.0.37 (557) | `c14b1c5e830009b65f8242da40b39eb99f8aaf067cd4abb1534d8dac562677b5` | `cd750c209a96628bbc4cadf5cc8914dfc06c2c2568a450bb27eee68aadb2c0b7` |

Get the stock app legally yourself. Do not edit a hash check to make another input pass.

## Earlier builds

Each tagged build is an annotated `app/cN` tag. The [release record](RELEASE.md#earlier-releases) lists every build with its RayNeo app, its firmware and the hashes, and says [how to build an old one](RELEASE.md#build-an-old-release). To go back to stock, see [Going back](OTA.md#going-back) in OTA.md.

## Inputs

The stock app, the signing setup and the release ZIPs stay outside the repo. The scripts read them from `$TURBO_INPUTS/package.env`.

| Variable | Used for |
| --- | --- |
| `TURBO_PROFILE`, `TURBO_SIGN_ID`, `TURBO_DEVICE` | Signing a package |
| `TURBO_APP1037` | Stock 1.0.37 `Runner.app`. The packager and the gate fail without it (only `--firmware-only` needs no app). It may come from `package.env` or from the environment |

No other variable is read. `TURBO_APP107`, `TURBO_PATCHED_APP`, `TURBO_APP1011`, `TURBO_APP1021`, `TURBO_PRODUCT` and `TURBO_FIRMWARE` are ignored.

The packager finds both ZIPs under `$TURBO_INPUTS` at the paths `releases.json` names (`1.0.7.22.2/…` and `stock-fw-1.0.7.22/…` for C44), and refuses each unless its size and SHA-256 match. The TMG ZIP must also be the one that its `fw/<label>` tag records. The firmware stages compile in the pinned toolchain container (`firmware/toolchain/run.sh`; see the [firmware README](../firmware/README.md#toolchain)).

You need macOS with Xcode (the iPhoneOS SDK), Node, Python 3, and Docker with Compose (OrbStack) for the firmware stages.

## Build

Run the quick check from the repo root:

```bash
bash scripts/turbo-gate.sh --only-build
```

It builds the addon, checks its symbols and the phone pins, checks the firmware tree's stock addresses against the stock ZIP, and runs the firmware layout checks. The report goes to `build/gate/report.json` in this folder.

To build only the addon, run this in this folder:

```bash
TIO_MAPKIT_ENABLED=1 TIO_IMAGE_RX_LAB=1 TIO_IMAGE_RX_WIDE=1 TIO_DISPLAY_PHONE=1 TIO_DISPLAY_FLASH=1 \
  TIO_OTA_FLASH_ENABLED=1 TIO_CLASSIC_BINDINGS=1 TIO_RELEASE=c44 bash build.sh embedded com.rayneo.venus.pub
```

The dylib lands in `build/mapkit/TurboIOPrivateAddon.dylib`. This is the gate's flag set. `FirmwarePins.h` here has several releases, so `TIO_RELEASE` names one; the pins of a [candidate](#package-a-candidate) are not in this folder.

| Flag | Effect |
| --- | --- |
| `TIO_MAPKIT_ENABLED` | Apple Maps navigation. Turns on `TIO_DISPLAY_PHONE`; needs the `embedded` mode. |
| `TIO_DISPLAY_PHONE` | The phone-side display and navigation runtime |
| `TIO_DISPLAY_FLASH` | Marks the addon as a flash build, which the packager requires. Needs `TIO_DISPLAY_PHONE=1` and `TIO_OTA_FLASH_ENABLED=1`. |
| `TIO_OTA_FLASH_ENABLED` | Compiles the firmware wizard and its gate. It does not authorize a flash. |
| `TIO_IMAGE_RX_LAB`, `TIO_IMAGE_RX_WIDE` | Developer and research tools |
| `TIO_CLASSIC_BINDINGS` | Links without chained fixups |
| `TIO_RELEASE=cN` | Selects release `cN` in `FirmwarePins.h`. Needs `TIO_OTA_FLASH_ENABLED=1`. With several releases in `FirmwarePins.h`, a build without it fails. `preview/build.sh` takes the newest release that lists its ZIP when it is not set |
| `TIO_PINS_DIR=/folder` | Takes `FirmwarePins.h` from that folder and not from this one: the pins of a candidate, made by `firmware/tools/phone_pins.py --tree BUILD --release cN --out /folder` from a build of the tree. Needs `TIO_RELEASE` |
| `TIO_APPLE_AI` | Apple on-device answers (see below) |
| `TIO_WIRE_LOG` | The wire log recorder (see below) |
| `TIO_DEV` | Turns on `TIO_IMAGE_RX_LAB` |

## Package a release

Run from the repo root, with the newest release in `releases.json` as `cN`:

```bash
bash scripts/turbo-package.sh --host 1037-full --release cN --wire-log <label>
```

A package is signed only from a clean commit, with no file that git is told to ignore changes to. That commit must be one of two:

- the one that the tag `app/cN` names, or
- one that the last full gate run passed on, at the `--candidate` or `--release` level.

At its end the script prints which of the two it was, as `phone code: commit <hash>: …`. The commit is in the package's `report.json` too (`phoneCommit`), and the whole line in `logs/phone-commit.txt`. `--build-only` signs nothing and does not ask for this when the firmware is released.

The script:

1. Builds the addon fresh with the gate's flags. It checks that the dylib names the release given with `--release` and carries the full-host gate symbols and the marker `FULL-HOST-GATE-01`.
2. Checks both ZIPs against `releases.json`, and the TMG ZIP against its release tag. A candidate's firmware is built instead ([below](#package-a-candidate)).
3. Patches and signs the stock 1.0.37 app with the addon and both ZIPs (bundle resources `TurboWeReadCandidate.zip` for the TMG build and `TurboStockFirmware.zip` for stock 1.0.7.22).
4. Checks the signed app and the IPA, then puts the package in `$TURBO_INPUTS/package`: `TurboIO-local-only.ipa`, `report.json`, `signing-entitlements.plist` and the run's logs in `logs/`. The report must read `SIGNED_NOT_DEVICE_ACCEPTED`.

Every package run without `--out` uses that one folder. The new package replaces the old one only after it passed every check; a failed run leaves the old one as it was, keeps its logs in the temporary folder and prints their path. The old package is deleted, so the script first asks for a copy of it: it refuses, before it builds anything, while no `signed-*` folder in `$TURBO_INPUTS` holds the same IPA. Keep the old one with `cp -Rc "$TURBO_INPUTS/package" "$TURBO_INPUTS/signed-<date-time>-<name>"`, or delete it. The script also refuses to replace a link or a folder that holds no package. A run that is killed outright can leave a `package.unfinished.*` folder next to it. The label only names the run in `logs/harness-report.json` and the timings. The script never installs anything.

To get an older package back, check out its `app/cN` tag (`git worktree add <folder> app/cN`) and package again there, with that release's inputs. The script takes each ZIP from the path that the tag's `releases.json` names under `$TURBO_INPUTS`. Put the ZIP there first. The tags before `app/c21` have no `releases.json`; their script takes its inputs from `package.env`. Add `--out <new-directory>` to keep the old package apart from the current one. The tags up to `app/c41` have an older script without `--out`: it writes to a new folder, `$TURBO_INPUTS/signed-<YYYYMMDD-HHMM>-<label>`. The rebuilt IPA is signed anew, so its SHA-256 differs from the recorded one. The ZIPs in it are the pinned ones, and the unsigned addon is the same only with the same Xcode and iPhoneOS SDK (`toolchain.txt` in the package's logs names them).

`--host 1037-full` and `--wire-log` are required, and any other host exits with code 2. `--release cN` is needed only when `releases.json` lists more than one release, and only the newest is accepted: the addon is built from this tree's code, which is the newest release's.

The release's entry in `releases.json` decides which ZIPs the package holds. When one is missing, the script stops.

### Package a candidate

A candidate is a release whose firmware is the tree's own label (`firmware/RELEASE`) while that label has no `fw/<label>` tag. Its TMG package in `releases.json` has no `zip` until the release is recorded; a recorded one goes the same way, and its build must be the recorded ZIP. Run the gate, then the same command as for a release:

```bash
bash scripts/turbo-gate.sh --candidate
bash scripts/turbo-package.sh --host 1037-full --release cN --wire-log <label>
```

The label alone decides that the script goes this way; no option does. It then:

1. stops unless the checkout is a clean commit, with no file that git is told to ignore changes to;
2. builds the firmware of that commit from an export of its files. It never looks for a TMG ZIP under `$TURBO_INPUTS`;
3. stops unless the last full gate run passed at the `--candidate` or `--release` level, tested this commit and built the same ZIP, byte for byte. The gate's `report.json` names the commit only when the checkout was clean from its start to its end;
4. makes the phone pins from the ZIP, and stops unless that gate run made the same ones: the gate tests only the newest release in `releases.json`;
5. builds the addon with these pins and bundles that ZIP;
6. checks right before signing that the checkout is still the same clean commit.

The run ends with `CANDIDATE <label> built from commit <hash>, not released`. The package's `report.json` has `candidate: true` and the commit (`firmwareCommit`, the same as `phoneCommit`); its `logs/` keep the commit too (`firmware-commit.txt`), the build identity, the firmware audit and the pins. The app shows Cuckoo OS and the label, without the word candidate, because the same package becomes the release. How a candidate becomes a release is in [Make a release](RELEASE.md#make-a-release).

Options:

- `--out <new-directory>`: put the package there instead. The script refuses a path that already exists or lies inside `$TURBO_INPUTS/package`.
- `--build-only`: build and check the addon, then stop before signing. It writes no package, and its logs stay only when it fails. The gate adds `--pins-dir <folder>` for a candidate, so that its own build of the firmware is used and no second one is made.
- `--wire-log`: build in the wire log recorder. Required.
- `--apple-ai <new-directory>`: build with Apple on-device answers and bundle `TurboAppleAI.dylib`.

Install the IPA over the existing RayNeo app (`com.rayneo.venus.pub`). Never delete that app: deleting it wipes the pairing and the flash gate's state. Then flash with [OTA.md](OTA.md).

## Test

Run the full gate from the repo root:

```bash
bash scripts/turbo-gate.sh
```

That is the commit level. `--candidate` runs every check with no cache, and `--release` adds the release-only firmware stages and the pass over the preview screens (see [AGENTS.md](../AGENTS.md#build-and-check)).

It first runs the build and symbol checks, the pins check, the toolchain check and the cache decision. At the commit level, the cache skips a half (firmware or phone) when a recorded pass had exactly the same inputs, and never with a dirty tree (`scripts/gate_cache.py` lists what each key covers). Then these lanes run at the same time:

- the tree's stock addresses against the stock ZIP (`fw-rebase`), then the firmware layout checks (`fw-layout`);
- one build of the firmware tree, which must be the ZIP that its label's build record names, when there is one (`fw-build`). For a candidate it also makes the phone pins from the build. The stages that need the build start after it;
- the node package tests, then the `host1037` stage: a `--build-only` package run of the newest release. It rebuilds `build/mapkit`, which the node tests read, so it waits for them;
- at `--release`, the firmware's object checks and the audit of the build (`fw-objects`, `fw-audit`), and beside them the tests of the tooth-tap recording tool and the optional translation module (`tool-tests`);
- the source audit, with a check that something runs every test file (`scripts/orphan_tests.py`);
- at `--release`, one pass that opens each preview screen once and checks its texts, rows and actions. `--preview` makes the whole set of pictures instead (English and Chinese, light and dark, and large text; about an hour): run it by hand when someone will look at them.

One `test.py` run, for the newest release in `releases.json`, starts once `fw-layout` and `fw-build` have passed. The tree tests only itself: an older release is tested from its `app/cN` tag, with that tag's own tests. When the cache skips a half, `test.py` leaves out that half's groups (`--half`) and records each with the cache's reason. The first failure stops the other lanes, and the report records each stopped stage. `--skip-tests` skips `test.py`, the node package tests and the `host1037` stage. `--serial` runs one stage at a time, in order, and `test.py` one step at a time. `TIO_JOBS` sets how many steps `test.py` and the layout checks run at once (default 8).

To run `test.py` yourself, from this folder:

```bash
python3 test.py --release c44 --firmware build/gate/fw-build/<1.0.7.22.2 ZIP> --pins-dir build/gate/pins \
  --stock-package <stock 1.0.7.22 ZIP> --app1037 <stock 1.0.37 Runner.app> --only <groups>
```

- `--firmware` must be the release's first ZIP, the TMG build. `--release` can be left out: only the newest release in `releases.json` is tested, and any other is refused.
- `--pins-dir` is the folder with a candidate's pins. It is required when the release's TMG package lists no `zip`, and `--firmware` must be the ZIP they were made from; after a gate run they are in `build/gate/pins/` and `build/gate/fw-build/`.
- `--stock-package` is the stock ZIP; `python3 -I ../firmware/tools/phone_pins.py --inputs "$TURBO_INPUTS" --resolve c44 --package STOCK-1.0.7.22` prints its path.
- `--tree-firmware` is the ZIP built from the current `firmware/` tree, for the tree audit. Give it in the folder that its build wrote, such as `build/gate/fw-build/` after a gate run: a copy elsewhere lacks the build's record, and a build made before the last change to the sources is refused. It may be left out only when `--firmware` is itself a build of this tree; a released ZIP is not, once the tree has a newer label.
- `--only` takes a comma-separated list of groups. Leave it out to run every group. [tests/manifest.json](tests/manifest.json) lists every test file and its group.
- The run stops when `--app1037` is missing and one of its groups reads that app. The message names the groups.
- Steps run 8 at a time (`TIO_JOBS`), and `--serial` runs them one at a time, in order. The first failure stops new steps from starting, and the run ends naming each failed step.
- Each step has a time limit: six times its time in [tests/step-seconds.json](tests/step-seconds.json), at least 120 s, or 600 s for a step not listed there. `TIO_TIMEOUT_SCALE` multiplies every limit. Each run writes its own times to `step-seconds.json` in its output folder. To re-measure, copy that file from a full gate run over `tests/step-seconds.json`.
- `--half firmware` runs only the firmware groups (`tmg4-host`, `tmg9-wheel-hook`, `tmg9-detent`), and `--half phone` only the others; `--half-reason` is the reason recorded for the groups left out.
- The gate passes `--layout-steps-done` (the `fw-layout` report: those steps are skipped here, with the reason) and `--tree-build` (the `fw-build` build). Without them, `test.py` runs those steps and builds the tree itself.
- Logs and test binaries go to `build/tests`, or to `--out`, with `report.json` and `step-seconds.json`.

Run the packager tests with `node --test package.test.mjs`.

Host tests and previews do not show that a build works on the glasses.

## Wire log (`TIO_WIRE_LOG=1`)

The wire log records the traffic between the RayNeo app's Dart layer and its native layer, one JSON object per line. Without `TIO_WIRE_LOG=1` the addon has no recorder symbols or strings; the gate and the packager check this.

- It records calls into the RayneoNet bridge with their results, native-to-Dart messages on the `rayneonet` and `rayneo_venus_sdk_plugin` channels, and Dart-to-native calls on the other `rayneo` and `venus` channels.
- Each recorded call and its result say whose call it is in `origin`: `rayneo`, `cuckoo` or `unknown`. It is read from where the code of the call's reply block lives; a call without a reply block can't be told apart and is `unknown`. Messages from the native layer are no one's call and have no `origin`.
- It changes no arguments, results, ordering or threading, and it bypasses no gate.
- **Texts are written as their length.** This holds for what is said, answers, captions, translations, to-dos, calendar entries, calls, notifications, places, routes, the app's own log lines, and the report on each web request that the glasses make through the phone (`onRNAnalyticsEvent`: host, path and error text; a report of another kind keeps a number only under a known name). Field names, IDs, states, error codes, order and times stay, and so do numbers with a name. A text under a name the recorder does not know is hidden, and so is everything in the parameters of a spoken command. One exception: a hidden text keeps RayNeo's own fixed words for why an update stopped beside its length (`<redacted len=45 stop=start_ack_timeout>`), from a closed list in `WireLog.m` (`UpdateStopWordsIn`), so the log of a flash shows why the app stopped.
- **Hidden on every channel:** positions (latitude, longitude, altitude, coordinates), the lens prescription, the user's name, and the names of the glasses and other devices. Speed and direction are hidden on text channels and beside a position. A file name is its length and its ending; its folder stays, and so do a name that is only an ID and the fixed names of Cuckoo's own files (`turbo-music.tmu`, …).
- **A glasses frame is kept in full only when it is known to hold nothing private:** update, log, pairing and capability messages (business 6: the functions each side has and their versions, such as `app.aisubtitle.segment`), the messages of the heading channel (business 88, both ways: motion and compass values, and the glasses' own lines about their compass calibration; only whole messages that `thd_known` in `heading_codec.c` knows), the messages about the dashboard's layout (`TBS:` from the phone, `TBR:` from the glasses: places on a page and the numbers of apps and titles, no text; only whole messages that `tb_cfg_decode` in `board/tb_cfg.h` takes in that direction), and the launcher commands listed in `LauncherFrame` (`WireLog.m`): requests, settings, states and our firmware's number records. A listed command is opened, too, when its payload holds anything but `value`, `mode`, `version` and `data`, when a key stands in it twice, when one of our own records isn't hex, or when the `data` of a stock command holds more than one short word or numbers and yes/no values with a name. The glasses' answer to a card keeps its result, and a camera record with a piece of a picture keeps its first 28 bytes. A piece of a firmware file keeps the piece's name, start, size and SHA-256 (no SHA-256 when the piece holds the text "TLK:", which starts a lock record); bytes that only look like one, in a message without the update number, keep their type and length. A lock message that sets the PIN is written as its kind, request number and length only.
- Every other frame is written as version, type, its JSON with each text as its length, and the number of its bytes; it cannot be replayed. This covers speech and text, navigation, files, every dashboard card, health values, the glasses' general status, and any command or business number the recorder does not know. A number in the JSON stays when its name is a code, an ID or a count, but nothing below `data`, the content of a launcher command, stays; in speech and text frames every number with a name stays, in navigation frames none. To keep a new command in full, read what it carries, then add it to the list and to `TestLauncherFrames`.
- A frame or message that cannot be read is only its length. When a call, the message inside it and its reply name different business numbers, the frames are opened, whatever the numbers are.
- Other byte fields keep only their length, SHA-256 and first 32 bytes, the pieces of a file transfer only their length. Credential-like values and device, account and user IDs are replaced before writing. Cloud, login, account, analytics and health channels are logged by size only, and so is `rayneo_platform_integrity/evidence`, the proof of the phone and the app (1.0.37).
- **Still in a file:** numbers with a name on text channels, such as the start and end of an appointment, distances and durations; the link's own error texts (a name in quotation marks in the report of a failed file transfer is its length); folders and file endings; and the texts of channels that are not text channels, but one of more than 262,144 characters is only its length. Treat a file as private.
- **Known limit: a single word can still show on a text channel** (up to 64 characters, also with `.`, `:`, `#`, `+`, `-` or one `/` in it, such as the name of a web server) when it stands under a known code name (`type`, `reason`, `status`, …) or is itself used as a field name. To show or hide a name, change the lists in `TIOWireLogIsText` and `IsShown` (`WireLog.m`); `TestTextNames` lists every channel with its decision.
- The call that hands over RayNeo AI 1.0.37's app certificate, `rayneonet_registerAppIdentity`, is recorded by name; its result says `answered` or `error` and nothing more.
- **Known limit: device IDs can still be in a file.** An ID is recognised by its name (`deviceId`, `device-id=`, `id`, `identifier = …`). One that stands alone in a text ("connected to <ID> now") or inside a glasses frame has no name to go by and stays. Remove such IDs by hand before you share a file.
- Open Cuckoo › Settings › Developer › Wire log and switch on "Record channel traffic" to start it; it asks each time you switch it on, with what the file holds, and starts on "Record". "Start recording at launch" is off by default and asks the same way. The firmware page shows that switch in its first step, with **Fix** while it is off; it does not hold the install.
- Files go to `Documents/turbo-wirelog/wirelog-<UTC time>.jsonl`, 20 MB per file and 200 MB in all; the oldest are dropped first. When a file cannot be written (the phone's storage is full), the recording stops, the REC mark goes away and the page says why. A heading test of two minutes adds about 1.1 MB. Use **Export logs** to share them. They can hold device identifiers and message contents: share them only privately with the developer, never in a public issue.

Tests: the `wire-log` groups (`wire-log`, `wire-log-hook`, `wire-log-pill`, `wire-log-flash-copy`).

## Flash copy and the installer mark

Cuckoo › Settings › Developer › Flash copy copies the glasses' flash to the phone, read-only ([design](../docs/flash-dump-design.md)). Its last section, **Installer**, says which of the glasses' two installer copies is in use.

- Read it before you install a newer Strix OS version, and install that only when it says **A**. If it says **B** or **Unclear**, don't install it.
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
