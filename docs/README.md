# Documentation

New here? Start with the [project README](../README.md). Agents should read [AGENTS.md](../AGENTS.md) first.

The docs are in English. Four reader-facing READMEs also have a Chinese copy, `README-zh.md`, kept in step with the English one: the [project README](../README-zh.md), the [app gallery](../app-gallery/README-zh.md), the [self-hosted backend](../dashboard-service/README-zh.md) and [local translation](../ios-addon/local-translation/README-zh.md).

Status column:
- **Current**: describes the build as it is today.
- **V1**: covers the standalone V1 client, whose code was removed in cleanup(2).
- **Historical**: kept as a record of an older release or a removed feature.

## Guides

| Document | Status | What it covers |
|---|---|---|
| [AI setup](AI_SETUP.md) | Current | Pick a platform and have an assistant walk you through setup |
| [Developer ecosystem](DEVELOPER_ECOSYSTEM.md) | Current | Dashboard and mini-app SDKs: your server, your glasses apps |
| [Porting flow](porting-flow.md) | Current | How Cuckoo OS moves to a new RayNeo firmware or app release |
| [Glasses PIN lock](lock-design.md) | Current | The lock's design: what it protects against, the PIN screen, the firmware hooks and the phone side |
| [Apple Reminders on the glasses](reminders.md) | Current | What goes to the glasses, the limits and a release note ready to copy |
| [Battery readout](battery-design.md) | Current | The Battery page and Battery lab: the rules, the chip reads, the wire format, the scaling, the hold, the log and the charge limit |
| [Flash copy](flash-dump-design.md) | Current | Copying the glasses' flash to the phone, read-only: what it covers, how it works, the guard rails, and checking the recovery backup |
| [Hermes for the glasses](hermes-setup.md) | Current | The server side of Settings › Hermes: a profile that can only read, its key, and what goes where |
| [Tuner](tuner-design.md) | Proposed | A tuner that runs on the glasses alone: the page, the microphone and how it is given back, accuracy |
| [iOS addon](../ios-addon/README.md) | Current | The phone addon: source, build, packaging and tests |
| [Flashing firmware](../ios-addon/OTA.md) | Current | How the phone flashes Cuckoo OS firmware, and how to go back |
| [When an update goes wrong](recovery.md) | Current | What the glasses do when a firmware update fails, what survives, and the way back, with how sure we are of each |
| [Firmware tree](../firmware/README.md) | Current | The patched firmware source, the current release, and how to build and audit it |
| [Releases](../ios-addon/RELEASE.md) | Current | The phone-and-firmware release record: the pair, the pins and the hashes a flasher compares |
| [Clench tooling](../tools/clench/README.md) | Current | Offline tooth-tap recording and analysis |
| [Music wire-log decoder](../tools/media-wirelog/README.md) | Current | Offline decoder for the music records in a phone wire log |
| [Firmware baseline](../firmware/baseline/README.md) | Current | Where the inputs carried over from older firmware trees come from, and which rebase table is active |
| [TMG27 recovery address ledger](../firmware-research/recovery-10722/LEDGER.md) | Historical | The stock 1.0.7.22 addresses behind TMG27's backup refresh, with a script that checks them |
| [Original app inputs](../official-apps/README.md) | Current | Where the stock app inputs come from, and their versions |
| [Licensing](LICENSING.md) | Current | Non-commercial terms and third-party boundaries |
| [Source release](SOURCE_RELEASE.md) | Historical | The older source-release notes. It names `scripts/export-source.mjs`, which no longer exists, and other platforms' releases; `scripts/check-source.mjs` is the audit that exists today |
| [Changelog](CHANGELOG.md) | Historical | Dated updates and acceptance records up to 2026-10-23, moved out of the README and frozen in cleanup(6), links to removed files unlinked, plus a few later entries up to C41 + TMG27 (2026-12-19). New releases are recorded in the release record only |

## Design system

[Design system](design-system/README.md) is the UI spec for the phone and the lens. [SPEC.md](design-system/SPEC.md) gives the phone app's structure (Home, Glasses, Settings and Developer, and where a new thing goes), the one way to show and change a setting, and the text budget, and lists the files: the tokens (`tokens.json`, checked against the phone and the firmware code by host tests), one README per component under [`design-system/components/`](design-system/components/), and the screen boards.

## V1 standalone client (archived)

The V1 client (apps, core-probe, codex-bridge, display-observer and its Swift packages except the four kept as clean-room reference) was removed from the tree in cleanup(2) and is in git history. Its docs are kept under [archive/v1/](archive/v1/) as a record; their commands no longer work. Start with [the V1 overview](archive/v1/v1-sdk.md).

| Document | What it covers |
|---|---|
| [Architecture](archive/v1/ARCHITECTURE.md) | Protocol, audio and agent architecture |
| [Configuration](archive/v1/CONFIGURATION.md) | Build, credentials and pairing |
| [Validation](archive/v1/VALIDATION.md) | Build and test evidence, dated |

## Proposals (archived)

These were written up but neither approved nor built; they moved to [archive/proposals/](archive/proposals/) in cleanup(6).

- [Addon refactor](archive/proposals/addon-refactor.md): splitting up the iOS addon.
- [Module loader](archive/proposals/module-loader.md): loadable firmware modules (TMB1).
- [License scan](archive/proposals/LICENSE-SCAN.md): an inventory of licenses, with recommendations.

## Historical

The history notes moved to [archive/history/](archive/history/) in cleanup(6).

- [TVP2 / TAR2](archive/TVP2_TAR2.md): clear screen casting. Its receiver SDK (`official-addon/tar2-airplay`, `tar2-display`) was removed in cleanup(3).
- [WeRead research](archive/history/WEREAD_RESEARCH.md): the reading integration, since removed.
- [AMap navigation](archive/history/NAVIGATION.md) and [its background behaviour](archive/history/NAVIGATION_BACKGROUND.md): replaced by MapKit navigation.
- [Turbo Display navigation](archive/history/TURBO_DISPLAY_NAVIGATION.md): early display and navigation experiments.
- The older V2 release docs (`official-addon/docs/`) were removed in cleanup(3) and are in git history.
- Screenshots: the old screenshots, the design brief and the `turbo-io` setup skill (with its AGENT_SKILL guide) were removed in cleanup(6) and are in git history. The pictures in the project README today are in [images/readme/](images/readme/).
