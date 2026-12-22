# Strix OS 1.0.5.12 · Official original firmware archive

**This is RayNeo's stock version, byte for byte as downloaded. It is an input for analysis, tools and tests; do not flash it.** The stock package to flash is the one in the phone build ([OTA.md](../../../ios-addon/OTA.md)).

**[Download the original ZIP](Strix-OS-1.0.5.12-original.zip) · [SHA256SUMS](SHA256SUMS)**

- Source: downloaded from the RayNeo server on 2026-11-06 by RayNeo AI 1.0.11 (259).
- Server file name: `thirdapk_efd5bb5a679f5fda659401add30434ca.zip` (the last segment of the download URL). This repository renames it to `Strix-OS-1.0.5.12-original.zip`; the bytes are unchanged.
- Size: **8,769,953 bytes**.
- Server / original package MD5: `efd5bb5a679f5fda659401add30434ca`, matching the server file name.
- SHA-256: `b7bfd3cc73528e3e9995ad227dc877c8334d43dc8051436e2d2ccff2ca0b4133`.
- The ZIP has 16 entries: 15 stock payloads and `OtaFileInfo.json`. The ZIP CRCs and each payload's Size/MD5 were all checked.
- `nuttx_ap.bin`: 7,313,036 bytes, SHA-256 `af701a6525fbf703854b3d63e757734546c20bdb5d50e246867dc6a0565713ae`. The AP, APC1 and BTH cores all report `SW_VER="Strix OS 1.0.5"`, `BUILD_VER="12"`, `REV_INFO=55bc20b0-dirty`.
- Compared with 1.0.5.5: `nuttx_ap.bin`, `nuttx_apc1.bin`, `nuttx_bth.bin`, `pil_algo_vad_demo.dll` and `OtaFileInfo.json` changed; the other 11 files are unchanged. The A2DP RPC between the AP and APC1 also changed, so a 1.0.5.12 AP cannot be mixed with a 1.0.5.5 APC1/BTH (`firmware/build.py --audit` checks that the three cores come from the same base).

```sh
cd firmware-research/strix-1.0.5.12/stock
shasum -a 256 -c SHA256SUMS
```

## Use

The firmware tools and tests read this ZIP. The address map from 1.0.5.5 to 1.0.5.12 is `firmware/baseline/rebase-1.0.5.5-to-1.0.5.12.json`, and the next one goes from 1.0.5.12 to 1.0.6.11.

This is an OTA file. It is not a full flash backup, a bootloader backup or an unbricking tool. The phone app of Cuckoo OS does not accept it. **Non-developers must not flash it. A power loss, an interruption or a mistake can all damage the device.**

Copyright stays with RayNeo and the original rights holders; archiving does not relicense the stock firmware as this repository's original open-source code. It contains no personal accounts, cookies, keys, device records or Apple signing material.
