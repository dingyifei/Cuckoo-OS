# Flash copy tools

Offline, Python 3 standard library only. They read the folder that the phone's Developer > Flash copy page shares ([design](../../docs/flash-dump-design.md)) and never talk to the glasses.

    python3 -I tools/flash-dump/check_backup.py <folder> --zip <firmware ZIP>

`check_backup.py` opens the copy of region 6 (the OTA partition, littlefs), reads `OtaFileInfo.json` there and compares it and each member that the glasses keep (BurnMode 1 and 2) with the ZIP, byte for byte.

| Result | Exit | Meaning |
|---|---|---|
| COMPLETE | 0 | `OtaFileInfo.json` (the backup's manifest) and every member that it keeps are there, each with the ZIP's bytes. A manifest that differs in one byte is INCOMPLETE, also when all members are right: the installer follows it |
| INCOMPLETE | 1 | part of a backup, a damaged one, or a whole backup of another package (it says which) |
| ABSENT | 2 | the partition is readable and holds no backup |
| READ ERROR | 3 | the copy does not show it: a missing or changed part, a file system that does not check out, parts of different firmware, a manifest that does not name the firmware of the copy and of every part, or does not count the unreadable pages of each part of region 6, a copy the phone marked as outdated, or an unreadable page where it matters. That includes every page of a folder's metadata blocks, used or not: an unreadable one can hide a newer state |

Two more exit codes mean that the backup was not judged: 4 for wrong arguments or `--help`, 5 for a ZIP that is missing, damaged, or not what its own `OtaFileInfo.json` says. With more than one `--zip`, one such ZIP is enough for 5. The intact ZIP of another firmware is not an error: the result is INCOMPLETE, and the output says that the backup is another package.

Give the ZIP that was flashed last: the glasses keep the package of the last finished update. The output starts with the firmware the glasses reported and the times of the oldest and the newest part; hours between them are normal. If the phone's last run stopped on a problem, a line `last stop` gives the time, the app's name for the problem, the glasses' result number and the part; it changes no result. The backup is not judged, and the result is READ ERROR, when the file list and the parts of region 6 are of different firmware, when the manifest does not name the firmware of the copy or of a part (older phone builds did not write it), or when the phone found that the backup on the glasses changed after the copy began. Such a copy cannot be repaired: make a new one. The tool also checks every listed file against the backup's own manifest (size and MD5). To learn which firmware a backup holds, give more ZIPs with further `--zip` arguments; the result is for the first one. COMPLETE says that the files are right. It does not show that the glasses can restore from them.

Two rules for reading a result:

- A COMPLETE or ABSENT from a version of this tool without the commit "dump(14)" counts only if the dump's manifest lists no lost page in region 6 (the backup area). Older versions could report an older state of the file system when an unreadable page hid the newer one. The glasses' own count decides: it is in each received file's name (`.u<lost>`, hexadecimal), and the phone copies it into the manifest, so the manifest of a copy made by the phone is good; a manifest that a test kit wrote itself is not.
- READ ERROR is not a reason to dump again and take the better result. Stop, keep the copied files and this tool's output, and ask.

`littlefs_read.py` is a read-only littlefs reader written from littlefs's public specification. It checks every back pointer of a file's blocks, not only the ones it needs: littlefs jumps along the others, and no checksum covers them. A wrong one makes the file damaged (INCOMPLETE, or READ ERROR if its page could not be read). `tests.py` makes its own images and needs no firmware.
