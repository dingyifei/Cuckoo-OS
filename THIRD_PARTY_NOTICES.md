# Third-party components

## Pixel fonts in the patched firmware

### Fusion Pixel Font, as turbo-px12

The patched glasses firmware contains glyph tables made from **Fusion Pixel Font 12px Mono**, release 2026.11.10 (https://github.com/TakWolf/fusion-pixel-font), Copyright (c) 2022, TakWolf (https://takwolf.com). Fusion Pixel Font includes glyphs from Ark Pixel Font (Copyright (c) 2021, TakWolf), Galmuri (Copyright (c) 2019–2025 Lee Minseo) and Cubic 11. Cubic 11's license file carries the notices of the fonts it builds on: JF Dot M+H 12 (Copyright (c) 2005 M+ FONTS PROJECT) and M+ BITMAP FONTS (Copyright (C) 2002-2004 COZ).

- **License.** The font is under the SIL Open Font License, Version 1.1. The license texts and copyright notices of all four fonts are in [`firmware/src/font-v1/LICENSES/`](firmware/src/font-v1/LICENSES/).
- **What we changed.** The tables in `firmware/src/font-v1/font_tables.inc` are a Modified Version: a subset of the font, converted to 1-bit tables, and doubled for 24 px when the text is drawn. Fifteen signs that the font lacks (`‹ › ₩ € ₹ ℡ √ ∞ ≈ ≠ ≤ ≥ ⚠ ✓ ✗`) are added: they are original drawings of this project (`firmware/assets/fonts/pixel-signs.txt`), not copied from another font. The tables are named `turbo-px12` in the source and are not the original font.
- **What license the tables are under.** The tables, in source form and inside a built firmware image, stay under the SIL Open Font License 1.1. The root PolyForm Noncommercial license does not apply to them. The generator script `firmware/tools/font_tables.py` is original project code.
- **In built firmware.** The AP image carries a short notice string: the font's name and release, the copyright lines of Fusion Pixel Font, Ark Pixel Font and Galmuri, the license's name and where the license texts are. It does not hold the license texts or Cubic 11's notices. Anyone who passes on a built firmware file, or a phone build that carries one, must pass on the license texts from `firmware/src/font-v1/LICENSES/` with it.

### GNU Unifont, as turbo-px16

The notification card and our own pages in the patched glasses firmware use glyph tables named **turbo-px16**, derived from **GNU Unifont** 18.0.02 (https://unifoundry.com/unifont/, https://ftp.gnu.org/gnu/unifont/unifont-18.0.02/), Copyright (C) 1998-2026 Roman Czyborra, Paul Hardy, Qianqian Fang, Andrew Miller, Johnnie Weaver, David Corbett, Ælla Chiana Moskopp, Rebecca Bettencourt, Minseo Lee, Ho-Seok Ee, et al.

- **License.** GNU Unifont is offered under two licenses; we use it under the SIL Open Font License, Version 1.1. The license text, with the copyright notice above in front of it (the release's own `OFL-1.1.txt` has none), is [`firmware/src/font-v1/LICENSES/unifont-OFL.txt`](firmware/src/font-v1/LICENSES/unifont-OFL.txt). No Reserved Font Name is declared.
- **What we changed.** The table in `firmware/src/font-v1/font16_tables.inc` is a Modified Version: a subset of the font (5,022 code points: Latin, Latin Extended-A, the Romanian comma letters, Greek, Cyrillic, the IPA letters and modifier letters, common punctuation and symbols, the 3,500 common simplified hanzi, every GB2312 level 1 hanzi, 24 chat interjections and five more hanzi), converted to 1-bit tables. It is named `turbo-px16` in the source and is not the original font.
- **What license the table is under.** The table, in source form and inside a built firmware image, stays under the SIL Open Font License 1.1 only. The root PolyForm Noncommercial license does not apply to it. The generator script `firmware/tools/font16_tables.py` is original project code.
- **In built firmware.** The AP image carries a notice string with the font's name, the copyright notice above, the license's name and the whole license text (the bytes of `unifont-OFL.txt`). Anyone who passes on a built firmware file, or a phone build that carries one, must pass on the license texts from `firmware/src/font-v1/LICENSES/` with it.

> **Source only.** A release names the font and its license, here and in the release record. The font data is built from source inputs: the table, its generator and the license texts in `firmware/src/font-v1/LICENSES/` are in the tree at the release tag. No separate font file is published. The OTA ZIP stays unchanged, because it must reproduce byte for byte; the AP image inside it carries the notice string and the whole license text.

### In the phone app

The phone addon carries the `turbo-px12` tables too: its picture of a dashboard page (`ios-addon/BoardLens.c`) is drawn from `firmware/src/font-v1/font_tables.inc`, unchanged. What is said above about the changes and the license of those tables holds for them here as well. The app also carries all five license texts of `firmware/src/font-v1/LICENSES/`, byte for byte, GNU Unifont's included because a phone build carries the firmware. It shows them in full under Settings › Font licenses (`ios-addon/BoardFontLicenses.c`). The download-only app has the texts in its binary but no page for them: whoever passes that app on must pass on the files with it.

## OpenStreetMap map extracts

The small-area map extracts under `ios-addon/tests/maps` are © OpenStreetMap contributors, licensed under ODbL 1.0. Provenance and attribution are in each file and in the folder's README. They are not personal navigation logs and are not relicensed under PolyForm.

## Stock firmware

The two stock firmware ZIPs under `firmware-research/` and the stock parts of every patched firmware remain copyrighted by RayNeo, Bestechnic and the other rights holders. They are not relicensed under the repository's PolyForm license, and no official endorsement is implied. Only the project's own sources are licensed by this project.

## RayNeo app and its SDKs

The RayNeo app is a user-supplied interoperability target, not a component licensed by this repository. This source release contains no official app executable, decrypted image, IPA, vendor framework, signing material, credentials or account session. Vendor app and SDK rights are unchanged. The AMap SDK that the official app contains keeps its own terms; Cuckoo OS has no AMap navigation of its own.

## On-device translation module

The models and libraries of the optional module in `ios-addon/local-translation/`, with their licenses, are listed in [its THIRD_PARTY.md](ios-addon/local-translation/THIRD_PARTY.md).

## Research prereleases for Strix OS 1.0.4.12

The GitHub prereleases `firmware-strix-1.0.4.12-turbophoto-r3`, `firmware-strix-1.0.4.12-tnv1` and `firmware-strix-1.0.4.12-tmu1` of the upstream project ([Turbo1123/Turbo-IO](https://github.com/Turbo1123/Turbo-IO/releases)) contain experimental modified OTA archives. The first two also contain the AP image, and the first a locally repacked original-content baseline. Original firmware code, libraries and resources in them remain copyrighted by RayNeo, Bestechnic and their respective rights holders and are not relicensed under the repository's PolyForm license. Original research code follows the repository license. No official endorsement or guaranteed recovery is implied. The embedded Turbo portrait is published with permission.

These are high-risk research specimens, not production firmware. The baseline is not a full flash backup or a validated unbrick image. Their source folder, `firmware-research/strix-1.0.4.12/`, is in git history, including `docs/SAFETY.md`, which must be read before handling them: `git show 915928a0^:firmware-research/strix-1.0.4.12/docs/SAFETY.md` (in Chinese).

## General

The root PolyForm Noncommercial 1.0.0 license covers original Cuckoo OS material the project has authority to license, not third-party components, vendor binaries, extracted interfaces or their trademarks. Previously granted MIT permissions remain unaffected; see [docs/LICENSING.md](docs/LICENSING.md). Do not replace any upstream license with the root license.

RayNeo and other product names identify interoperability targets; this project is not an official manufacturer release.

Components that are no longer in the tree keep the notices and licenses stored with them in git history.

Before publication, check the actual dependency inventory and retain each supplied component's original notices. The presence of a component in a local development environment is not recorded here as a license grant. IPA/App distribution, signing certificates, private service credentials and user data are outside this source release.
