# Flash copy tools

Offline, Python 3 standard library only. They read the folder that the phone's Developer > Flash copy page shares ([design](../../docs/flash-dump-design.md)) and never talk to the glasses.

    python3 -I tools/flash-dump/check_backup.py <folder> --zip <firmware ZIP>

`check_backup.py` opens the copy of region 6 (the OTA partition, littlefs), reads `OtaFileInfo.json` there and compares each member that the glasses keep (BurnMode 1 and 2) with the ZIP by SHA-256.

| Result | Exit | Meaning |
|---|---|---|
| COMPLETE | 0 | the manifest lists `nuttx_ota.bin` and the ZIP's members, and every member has the ZIP's bytes |
| INCOMPLETE | 1 | part of a backup, a damaged one, or a whole backup of another package (it says which) |
| ABSENT | 2 | the partition is readable and holds no backup |
| READ ERROR | 3 | the copy does not show it: a missing or changed part, a file system that does not check out, or an unreadable page where it matters |

Give the ZIP that was flashed last: the glasses keep the package of the last finished update. The tool also checks every listed file against the backup's own manifest (size and MD5). To learn which firmware a backup holds, give more ZIPs with further `--zip` arguments; the result is for the first one. COMPLETE says that the files are right. It does not show that the glasses can restore from them.

`littlefs_read.py` is a read-only littlefs reader written from littlefs's public specification. `tests.py` makes its own images and needs no firmware.
