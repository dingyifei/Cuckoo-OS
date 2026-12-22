# Flash copy tools

Offline, Python 3 standard library only. They read a folder with the files that the phone's Developer > Flash copy page shares ([design](../../docs/flash-dump-design.md)) and never talk to the glasses. The page sends single files: put all files of one share into a new, empty folder and rename none of them, because the tools open `manifest.json` and the `region-…` files by name.

    python3 -I tools/flash-dump/check_backup.py <folder> --zip <firmware ZIP>

`check_backup.py` opens the copy of region 6 (the OTA partition, littlefs), reads `OtaFileInfo.json` there and compares it and each member that the glasses keep (BurnMode 1 and 2) with the ZIP, byte for byte.

After a transfer the glasses don't keep the ZIP's `OtaFileInfo.json` as it is. They write a shorter list: only the rows of the members they keep, same fields, same order, no spaces. TMG27's backup refresh writes the same kept rows in a third form: indented by two spaces, with one newline at the end, as the firmware build renders them (`firmware/build.py` `recovery_table`; `firmware/src/recovery-v1/backup_manifest.c` and `backup_refresh.c`). The check builds all three from the ZIP's own rows and accepts exactly one of them, byte for byte, and its output says which one it found. Any other list is INCOMPLETE.

Files in the backup that no kept row names are shown but not compared. They do no harm: the installer's restore goes through the rows of the backup's `OtaFileInfo.json` and opens only the files named there (read from the code of the 1.0.6.11 installer; a restore with an extra file is untested).

| Result | Exit | Meaning |
|---|---|---|
| COMPLETE | 0 | `OtaFileInfo.json` (the backup's manifest) and every member that it keeps are there, each with the ZIP's bytes; for the list, the two other forms above count too. A manifest that differs in one byte from all three is INCOMPLETE, also when all members are right: the installer follows it |
| INCOMPLETE | 1 | part of a backup, a damaged one, or a whole backup of another package (it says which) |
| ABSENT | 2 | the partition is readable and holds no backup |
| READ ERROR | 3 | the copy does not show it: a missing or changed part, a file system that does not check out, parts of different firmware, a manifest that does not name the firmware of the copy and of every part, or does not count the unreadable pages of each part of region 6, a copy the phone marked as outdated or after which it saw other firmware on the glasses, or an unreadable page where it matters. That includes every page of a folder's metadata blocks, used or not: an unreadable one can hide a newer state |

**The answer is the last line, `RESULT: …`. No line that starts with `RESULT` means no answer, whatever the exit code:** Python itself ends with 1 or 2 when it cannot run the tool, for example with a wrong path, and those are not INCOMPLETE or ABSENT. An unexpected error inside the tool ends as READ ERROR, with the error's details above it.

Two more exit codes mean that the backup was not judged: 4 for wrong arguments or `--help`, 5 for a ZIP that is missing, damaged, or not what its own `OtaFileInfo.json` says. With more than one `--zip`, one such ZIP is enough for 5. The intact ZIP of another firmware is not an error: the result is INCOMPLETE, and the output says that the backup is another package.

Give the ZIP that was flashed last: the glasses keep the package of the last finished update. The output starts with the firmware the glasses reported and the times of the oldest and the newest part; hours between them are normal. If the phone's last run stopped on a problem, a line `last stop` gives the time, the app's name for the problem, the glasses' result number and the part; it changes no result. The backup is not judged, and the result is READ ERROR, when the file list and the parts of region 6 are of different firmware, when the manifest does not name the firmware of the copy or of a part (older phone builds did not write it), or when the phone found that the backup on the glasses changed after the copy began. Such a copy cannot be repaired: make a new one. The tool also checks every listed file against the backup's own manifest (size and MD5). To learn which firmware a backup holds, give more ZIPs with further `--zip` arguments; the result is for the first one. COMPLETE says that the files are right. It does not show that the glasses can restore from them.

"Saw other firmware" is a mark that only the phone app from C39 on writes, and only after the glasses have told it another build than the copy's. A copy without the mark can still be older than the firmware on the glasses: compare the build and the times that the tool prints.

**Which ZIP on Strix OS 1.0.7.22.** "Flashed last" is right for firmware on 1.0.6.11: it copies every update it has confirmed into the backup. Stock 1.0.7.22 makes no such copy. Glasses that moved to 1.0.7.22 normally still hold the package of the last 1.0.6.11 firmware that ran on them, for example the Cuckoo OS release they had before the move. Give that ZIP first, and the ZIP flashed last with a second `--zip`. With only the 1.0.7.22 ZIP the result is INCOMPLETE, and the output says "this is a whole backup of another package". That is expected there; it doesn't mean that the backup is damaged. Firmware for 1.0.7.22 that renews the backup itself says so in its release notes; once it has finished that, the ZIP flashed last is right again.

Two rules for reading a result:

- A COMPLETE or ABSENT from a version of this tool without the commit "dump(14)" counts only if the dump's manifest lists no lost page in region 6 (the backup area). Older versions could report an older state of the file system when an unreadable page hid the newer one. The glasses' own count decides: it is in each received file's name (`.u<lost>`, hexadecimal), and the phone copies it into the manifest, so the manifest of a copy made by the phone is good; a manifest written by any other tool is not.
- READ ERROR is not a reason to dump again and take the better result. Stop, and keep the copied files and this tool's output.

## Which resource area is in use, and its Bluetooth file

    python3 -I tools/flash-dump/check_resource.py <folder> --zip <stock ZIP of the firmware on the glasses> [--zip <another>]

The glasses have two resource areas, regions 3 and 4 of the copy, and each firmware accepts only its own `bt_controller.bin`. `check_resource.py` says which area is in use, prints the file's SHA-256 in both, and compares the one in use with the first ZIP's. Further ZIPs only name what an area holds. The last line is the result; as above, no line that starts with `RESULT` means no answer, whatever the exit code.

| Last line | Exit | Meaning |
|---|---|---|
| `RESULT: RIGHT, …` | 0 | the area in use holds the first ZIP's file, byte for byte |
| `RESULT: WRONG, …` | 1 | it holds another one, a damaged one or none |
| `RESULT: CAN'T TELL, …` | 3 | the copy does not show it, or the tool met an unexpected error. This is not a pass |

Exit code 4 means wrong arguments or `--help`, 5 a ZIP that cannot be used; nothing was judged then.

The area in use is read from the list of files, which shows what the running firmware has mounted at `/mnt/nand_resource` and at `/mnt/nand_resource_backup`. When the copy has the main NOR (region 7, personal), the firmware's own selector word there must agree; a disagreement is never decided. When both areas list the same files and the word is not in the copy, the tool says that it can't tell which area is in use, and gives RIGHT or WRONG only if the result is the same for both. RIGHT is about this one file, not about the rest of the area.

## The reader and the tests

`littlefs_read.py` is a read-only littlefs reader written from littlefs's public specification. It checks every back pointer of a file's blocks, not only the ones it needs: littlefs jumps along the others, and no checksum covers them. A wrong one makes the file damaged (INCOMPLETE, or READ ERROR if its page could not be read). `tests.py` makes its own images and needs no firmware; it also runs `tests_resource.py`.
