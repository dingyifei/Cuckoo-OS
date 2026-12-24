# Documentation

New here? Start with the [project README](../README.md). Agents should read [AGENTS.md](../AGENTS.md) first.

The docs are in English. Four reader-facing READMEs also have a Chinese copy, `README-zh.md`, kept in step with the English one: the [project README](../README-zh.md), the [app gallery](../app-gallery/README-zh.md), the [self-hosted backend](../dashboard-service/README-zh.md) and [local translation](../ios-addon/local-translation/README-zh.md).

Status column:
- **Current**: describes the build as it is today.
- **Historical**: kept as a record of an older release or a removed feature.

## Guides

| Document | Status | What it covers |
|---|---|---|
| [AI setup](AI_SETUP.md) | Current | Have a coding assistant build the phone app with you, and what you do yourself |
| [Developer ecosystem](DEVELOPER_ECOSYSTEM.md) | Current | Dashboard and mini-app SDKs: your server, your glasses apps |
| [Porting flow](porting-flow.md) | Current | How Cuckoo OS moves to a new RayNeo firmware or app release |
| [Dashboard](dashboard.md) | Current | Arranging the glasses' home page on the phone: pages, blocks, sending, reset, and what happens after repeated restarts |
| [Glasses PIN lock](lock-design.md) | Current | The lock's design: what it protects against, the PIN screen, the firmware hooks and the phone side |
| [Apple Reminders on the glasses](reminders.md) | Current | How to use it, what goes to the glasses and the limits |
| [Battery readout](battery-design.md) | Current | The Battery page and Battery lab: the rules, the chip reads, the wire format, the scaling, the hold, the log and the charge limit |
| [Glasses screenshot](screenshot-design.md) | Current | A picture of what the glasses draw, sent to the phone: where it comes from, the messages, the file, the guard rails |
| [Flash copy](flash-dump-design.md) | Current | Copying the glasses' flash to the phone, read-only: what it covers, how it works, the guard rails, and checking the recovery backup |
| [Hermes for the glasses](hermes-setup.md) | Current | The server side of Settings › Hermes: a profile that can only read, its key, and what goes where |
| [Tuner](tuner-design.md) | Current | A tuner that runs on the glasses alone: the page, the microphone and how it is given back, accuracy |
| [iOS addon](../ios-addon/README.md) | Current | The phone addon: source, build, packaging and tests |
| [Flashing firmware](../ios-addon/OTA.md) | Current | How the phone flashes Cuckoo OS firmware, and how to go back |
| [When an update goes wrong](recovery.md) | Current | What the glasses do when a firmware update fails, what survives, and the way back |
| [Firmware tree](../firmware/README.md) | Current | The patched firmware source, the current release, and how to build and audit it |
| [Releases](../ios-addon/RELEASE.md) | Current | The phone-and-firmware release record: the pair, the pins and the hashes a flasher compares |
| [Clench tooling](../tools/clench/README.md) | Current | Offline tooth-tap recording and analysis |
| [Music wire-log decoder](../tools/media-wirelog/README.md) | Current | Offline decoder for the music records in a phone wire log |
| [Firmware baseline](../firmware/baseline/README.md) | Current | Where the inputs carried over from older firmware trees come from, and which rebase table is active |
| [Flash copy tools](../tools/flash-dump/README.md) | Current | Offline checks of a flash copy against a firmware ZIP: the recovery backup and the Bluetooth controller file |
| [Firmware research](../firmware-research/README.md) | Current | The two stock ZIPs in the repo and what reads them |
| [Recovery address ledger](../firmware-research/recovery-10722/LEDGER.md) | Current | The stock 1.0.7.22 addresses behind the recovery backup's refresh, with a script that checks them |
| [Licensing](LICENSING.md) | Current | Non-commercial terms and third-party boundaries |
| [Changelog](CHANGELOG.md) | Historical | Where the old changelog and the archived docs are in git history |

## Design system

[Design system](design-system/README.md) is the UI spec for the phone and the lens. [SPEC.md](design-system/SPEC.md) gives the phone app's structure (Home, Glasses, Settings and Developer, and where a new thing goes), the one way to show and change a setting, and the text budget, and lists the files: the tokens (`tokens.json`, checked against the phone and the firmware code by host tests), one README per component under [`design-system/components/`](design-system/components/), and the screen boards.

## Removed

The V1 client (apps, core-probe, codex-bridge, display-observer and its Swift packages), its docs, the proposals that were never built and the notes on removed features (AMap navigation, WeRead, TVP2 / TAR2 screen casting) are in git history. [CHANGELOG.md](CHANGELOG.md) says how to read the old docs; the V1 client is in the tree before commit `be9fe521` (`git ls-tree --name-only be9fe521^`). The pictures in the project README are in [images/readme/](images/readme/).
