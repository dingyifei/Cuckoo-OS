# Firmware research

This folder holds stock firmware and research material. The Cuckoo OS firmware itself is in [`firmware/`](../firmware/README.md).

Every custom package is an **unofficial, high-risk experiment**. If you are new to this, do not flash it; for daily use, use the official app and the stock firmware. Power loss, an interrupted transfer, the wrong package or a bug can damage the device. Rollback, recovery and unbricking are not guaranteed.

| Folder | Contents |
| --- | --- |
| [strix-1.0.5.5](strix-1.0.5.5/stock/README.md) | The original ZIP of stock Strix OS 1.0.5.5, bytes unchanged, with its SHA-256 |
| [strix-1.0.5.12](strix-1.0.5.12/stock/README.md) | The original ZIP of stock Strix OS 1.0.5.12, bytes unchanged, with its SHA-256 |
| [recovery-10722](recovery-10722/LEDGER.md) | The stock 1.0.7.22 addresses that TMG27's backup refresh uses, with their evidence and `verify_abi.py`, which checks them against a stock AP. No firmware |

The two stock ZIPs are inputs of the firmware tools and tests: the rebase tables start at these versions, and the tests read the ZIPs. They are not packages to flash. The stock package to flash is the one in the phone build, 1.0.7.22 in C41 ([OTA.md](../ios-addon/OTA.md)).

The stock ZIPs of 1.0.6.11 and 1.0.7.22, the base of the current firmware, are not in the repo. They live under `$TURBO_INPUTS`; `firmware/build.py --show stock-zip` prints the path of the tree's base.

The version number is only one of the conditions for a flash. The ZIP hash, the RayNeo app build and the checks of the phone app must fit too. Changing a file name or a hash doesn't make a package fit another version, and patch addresses can't be carried over to a new AP without checking each one.
