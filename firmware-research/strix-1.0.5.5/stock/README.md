# Strix OS 1.0.5.5 · Official original firmware archive

**This is RayNeo's stock version, byte for byte as downloaded. It is an input for analysis, tools and tests; do not flash it.** The stock package to flash is the one in the phone build ([OTA.md](../../../ios-addon/OTA.md)).

**[Download the original ZIP](Strix-OS-1.0.5.5-original.zip) · [SHA256SUMS](SHA256SUMS)**

- Source: a real firmware update response to RayNeo AI iOS **1.0.6 (218)**.
- Official download address: [original firmware file](https://file-tdp-ffalcon-o.api.leiniao.com/res/e655a4a0/thirdapk_824eb1d21bb2be146ec2b9043cca438e.zip). The server link may change; check the archive against the hash pinned in this repository.
- Size: **8,740,749 bytes**.
- Server / original package MD5: `824eb1d21bb2be146ec2b9043cca438e`.
- SHA-256: `2927917f976ef3c9b183253e2342a7a0c85a3e454e973876100f3158da5ec367`.
- The ZIP has 16 entries: 15 stock payloads and `OtaFileInfo.json`. The ZIP CRCs and each payload's Size/MD5 were all checked.

```sh
cd firmware-research/strix-1.0.5.5/stock
shasum -a 256 -c SHA256SUMS
```

## Use

Versions 1.0.5.5 to 1.0.5.12 are the first step of the address tables in `firmware/baseline/`. The firmware tools and tests read this ZIP.

This is an OTA file. It is not a full flash backup, a bootloader backup or an unbricking tool. If the device no longer boots, has lost Bluetooth/OTA, or its flash state is unknown, having the stock ZIP does not guarantee recovery. **Non-developers must not flash it. A power loss, an interruption or a mistake can all damage the device.**

Copyright stays with RayNeo and the original rights holders; archiving does not relicense the stock firmware as this repository's original open-source code. It contains no personal accounts, cookies, keys, device records or Apple signing material.
