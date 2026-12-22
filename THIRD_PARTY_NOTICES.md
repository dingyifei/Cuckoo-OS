# Third-party components

## Pixel fonts in the patched firmware

### Fusion Pixel Font, as turbo-px12 (from TMG21; first released in TMG22)

The patched glasses firmware contains glyph tables made from **Fusion Pixel Font 12px Mono**, release 2026.11.10 (https://github.com/TakWolf/fusion-pixel-font), Copyright (c) 2022, TakWolf (https://takwolf.com). Fusion Pixel Font includes glyphs from Ark Pixel Font (Copyright (c) 2021, TakWolf), Galmuri (Copyright (c) 2019–2025 Lee Minseo) and Cubic 11. Cubic 11's license file carries the notices of the fonts it builds on: JF Dot M+H 12 (Copyright (c) 2005 M+ FONTS PROJECT) and M+ BITMAP FONTS (Copyright (C) 2002-2004 COZ).

- **License.** The font is under the SIL Open Font License, Version 1.1. The license texts and copyright notices of all four fonts are in [`firmware/src/font-v1/LICENSES/`](firmware/src/font-v1/LICENSES/).
- **What we changed.** The tables in `firmware/src/font-v1/font_tables.inc` are a Modified Version: a subset of the font, converted to 1-bit tables, and doubled for 24 px (as tables up to TMG26, in the 1.0.7.22 tree when the text is drawn). They are named `turbo-px12` in the source and are not the original font.
- **What license the tables are under.** The tables, in source form and inside a built firmware image, stay under the SIL Open Font License 1.1. The root PolyForm Noncommercial license does not apply to them. The generator script `firmware/tools/font_tables.py` is original project code.
- **In built firmware.** The AP image carries a short notice string: the font's name and release, the copyright lines of Fusion Pixel Font, Ark Pixel Font and Galmuri, the license's name and where the license texts are. It does not hold the license texts or Cubic 11's notices. Anyone who passes on a built firmware file, or a phone build that carries one, must pass on the license texts from `firmware/src/font-v1/LICENSES/` with it.

### GNU Unifont, as turbo-px16 (TMG23)

The notification card of the patched glasses firmware uses glyph tables named **turbo-px16**, derived from **GNU Unifont** 18.0.02 (https://unifoundry.com/unifont/, https://ftp.gnu.org/gnu/unifont/unifont-18.0.02/), Copyright (C) 1998-2026 Roman Czyborra, Paul Hardy, Qianqian Fang, Andrew Miller, Johnnie Weaver, David Corbett, Ælla Chiana Moskopp, Rebecca Bettencourt, Minseo Lee, Ho-Seok Ee, et al.

- **License.** GNU Unifont is offered under two licenses; we use it under the SIL Open Font License, Version 1.1. The license text, with the copyright notice above in front of it (the release's own `OFL-1.1.txt` has none), is [`firmware/src/font-v1/LICENSES/unifont-OFL.txt`](firmware/src/font-v1/LICENSES/unifont-OFL.txt). No Reserved Font Name is declared.
- **What we changed.** The table in `firmware/src/font-v1/font16_tables.inc` is a Modified Version: a subset of the font (4,980 code points: Latin, Latin Extended-A, Greek, Cyrillic, the IPA letters and modifier letters, common punctuation and symbols, the 3,500 common simplified hanzi, every GB2312 level 1 hanzi and 24 more chat interjections), converted to 1-bit tables. It is named `turbo-px16` in the source and is not the original font.
- **What license the table is under.** The table, in source form and inside a built firmware image, stays under the SIL Open Font License 1.1 only. The root PolyForm Noncommercial license does not apply to it. The generator script `firmware/tools/font16_tables.py` is original project code.
- **In built firmware.** The AP image carries a notice string with the font's name, the copyright notice above, the license's name and the whole license text (the bytes of `unifont-OFL.txt`). Anyone who passes on a built firmware file, or a phone build that carries one, must pass on the license texts from `firmware/src/font-v1/LICENSES/` with it.

> **Decided by the owner on 2026-12-08: source only.** A release names the font and its license, here and in the release record. The font data is built from source inputs: the table, its generator and the license texts in `firmware/src/font-v1/LICENSES/` are in the tree at the release tag. No separate font file is published. The OTA ZIP stays unchanged, because it must reproduce byte for byte; the AP image inside it carries the notice string and the whole license text.

## TVP2 / TAR2 AirPlay receiver (2026-10-23)

`official-addon/tar2-airplay/` (a GPL-3.0-or-later subtree pinning UxPlay, libplist and OpenSSL) and `official-addon/tar2-display/` were removed from the tree in cleanup(3). Their notices and licenses stay with them in git history and are unchanged there.

## APP107 / iOS 1.0.7 compatibility (2026-10-19)

`ios-addon` reuses reviewed NAVS3 components with their existing attribution and licenses. Its OSM test extracts remain © OpenStreetMap contributors under ODbL 1.0. No original 1.0.7 app binary, merged IPA, private web reading adapter, personal configuration or signing material is included in this source release. Vendor app and SDK rights are unchanged.

## NAVS3 / TMG2 navigation research (2026-10-19)

The small-area map extracts under `ios-addon/tests/maps` are © OpenStreetMap contributors, licensed under ODbL 1.0; provenance and attribution are retained in each fixture and its README. They are not personal navigation logs and are not relicensed under PolyForm. AMap SDK/services retain their separate terms and require the user's own configuration. TMG2 original vendor firmware components retain the same copyright boundaries as the prior Strix releases; only the listed original extension sources are licensed by this project. No signed/merged iOS app, developer credentials, account session or private reading adapter is included.

V2 (`official-addon/`, removed from the tree and kept in git history) added original extension sources and local preparation/signing tools only. No official application executable, decrypted image, IPA, vendor framework or signing material was shipped in that directory. The official app is a user-supplied interoperability target, not a component licensed by this repository. The V1 client and its vendored dependencies (vendor frameworks, Opus, WebRTC VAD, ZIPFoundation) were removed from the tree in cleanup(2); their notices are in git history with them.

The root PolyForm Noncommercial 1.0.0 license covers original Cuckoo OS material the project has authority to license, not third-party components, vendor binaries, extracted interfaces or their trademarks. Previously granted MIT permissions remain unaffected; see docs/LICENSING.md. Do not replace any upstream license with the root license.

- RayNeo and other product names identify interoperability targets; this project is not an official manufacturer release.

Before publication, check the actual dependency inventory and retain each supplied component's original notices. The presence of a component in a local development environment is not recorded here as a license grant. IPA/App distribution, signing certificates, private service credentials and user data are outside this source release.

## Experimental Strix OS 1.0.4.12 firmware artifacts

The `firmware-strix-1.0.4.12-turbophoto-r3` prerelease contains an experimental modified OTA archive, its AP image, and a locally repacked original-content baseline. Original firmware code, libraries, and resources remain copyrighted by RayNeo, Bestechnic, and their respective rights holders. These binaries are not original firmware source code and are not relicensed under the repository's PolyForm license. No official endorsement or guaranteed recovery is implied. Original research code follows the repository license. The embedded Turbo portrait was explicitly authorized for publication by its owner.

These are high-risk research specimens, not production firmware. Their source folder, `firmware-research/strix-1.0.4.12/` (including `docs/SAFETY.md`, which must be read before handling them), was removed from the tree in cleanup(5) and is in git history. The baseline is not a full flash backup or a validated unbrick image.

The `firmware-strix-1.0.4.12-tnv1` prerelease additionally provides the exact tested TNV1 navigation OTA archive and AP image, retaining the TDP1 display test tool. Only AP content differs from the 1.0.4.12 original payload baseline; the other 13 payloads are unchanged. These original-code/resource copyright and non-endorsement boundaries also apply. Its README (`firmware-research/strix-1.0.4.12/native-navigation/README.md`) is in git history; rollback is not guaranteed. No personal merged/signed iOS package is included.

## TMU1 music API reference

The NetEase client adapted from Beans Music (MIT) was removed in 2026-10; the historical source and its license are preserved in commit `27ad86e` (for example, `git show 27ad86e:official-addon/music/Beans-MIT-LICENSE.txt`).

The `firmware-strix-1.0.4.12-tmu1` prerelease distributes the exact hardware-tested music OTA archive, retaining navigation, display and animation experiments. The firmware copyright and risk boundaries above apply equally; only AP payload content and its manifest Size/MD5 change. No account data or personal signing material is included, and original vendor firmware is not licensed as original project source.
