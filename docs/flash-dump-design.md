# Flash copy ("dump")

This copies the flash memory of your own glasses to your own phone. The glasses only read. It is for research, and to check that the recovery backup inside the glasses is whole before a risky update.

Phone: Cuckoo › Settings › Developer › Flash copy (`ios-addon/FlashDump.m`, `FlashDumpUI.m`). Glasses: `firmware/src/dump-v1`. Computer: `tools/flash-dump`. The glasses report the feature with caps bit 16 (`TD_CAP_FLASH_DUMP`). A phone build that does not know the bit refuses the glasses' status record, so the phone build goes first.

## What it covers

| # | Region | Size | |
|---|---|---|---|
| 0 | List of files: volumes, bad blocks, block map, folders with names and sizes | up to 64 KiB of text | no file is opened |
| 1 | Block map of the NAND (block 0) | 128 KiB | |
| 2 | Fonts | 20 MiB | |
| 3, 4 | Resources, two copies | 10 MiB each | |
| 5 | Settings and data | 67.4 MiB | personal |
| 6 | Recovery backup (the OTA partition) | 18 MiB | |
| 7 | System flash (the main NOR) | 16 MiB | personal: holds identity and pairing keys |
| 8 | Spare blocks of the NAND | 2.5 MiB | personal |
| 9 | Whole NAND by physical block | 128 MiB | personal; the phone does not offer it |

Regions 1 to 6 and 8 together are the whole 128 MiB NAND, as data after error correction. With region 7 the copy holds the NAND and the main NOR. It does **not** hold the Bluetooth core's own 4 MiB NOR or the spare bytes of the NAND pages. The list in region 0 shows file names, also those in the settings partition.

**Who can get a copy.** Any paired and connected phone app that can send our commands, with the PIN lock open if a PIN is set; the question about personal data is asked only on the phone.

## How it works

The phone sends a command of 32 bytes (`TDQ:`, `dump_codec.h`) on the channel that the lock, battery and music switches use. A command names a region by number and a byte range inside it, at most 2 MiB. It never carries an address. The glasses check it, answer (`TDR:`) and send the range as one file through the phone app's own file receiver, the way stock sends its log archive.

All flash reads run on the thread that stock's file sender uses, in steps of at most 40,960 bytes: first a pass for the MD5 that the receiver needs, then the pieces the phone asks for. Stock's link drops any message that is not out within 3 seconds and tells nobody, so the pieces start at 4,096 bytes and are then sized from the measured speed to take about a second each, 40,960 at most. The stock receiver takes a shorter piece than it asked for. One NAND page is read at a time under stock's own NAND lock, with stock's bad-block map. Pages that cannot be read arrive as zeros and are named in the file's name, with the counts of corrected and unreadable pages.

The one hook sits where stock hands a file message to its sender. A message whose transfer id starts with the dump's own prefix goes to the dump. Every other message goes on to stock unchanged.

## The installer mark

The glasses keep their installer twice in the main NOR, copy A at 0x40000 and copy B at 0xe0000. The record at 0x180000 names the copy in use: the word at 4 is `ffffffff` for A and `5a5a5a5a` for B. The word at 0 is `ffffffff` whenever the glasses' own code has written the record. The firmware installs nothing while it is anything else.

The last section of the page reads this record: one command for region 7, offset 0x180000, 512 bytes, with the confirm flag (`InstallerMark.m`). It is the same run as a copy's, with the same checks, tries and refusals (`initWithSandbox:region:…` in `FlashDump.m`), but it has no folder and no manifest. Anything but the two values above is "Unclear". A file of another length or with a wrong MD5 gives no answer.

It needs no confirmation, because the record holds no personal data. For the same reason it may run while the wire log records. The phone deletes the file before it uses the bytes, and keeps only the answer, in memory, until the glasses disconnect.

## Guard rails

| Rule | Where | Test |
|---|---|---|
| No write, erase or format routine is bound or called | `dump_stock.h` is the complete list of stock calls (with those of the [screenshot](screenshot-design.md), which uses the same code to send) | `dump_readonly_test.py` (linker script, objects), `dump_image_test.py` (the linked image: every call, every address constant, no indirect call; altered listings must fail) |
| A fixed region table; a range outside it is refused, and checked again before each read | `tdd_range`, `dump_read`, `dump_io_nand_page`, `dump_io_nor` | `dump_core_test.c` (200,000 random steps, no read outside the open segment), `dump_native_test.c` |
| Nothing starts without a tap, and nothing goes on without a tap | the phone sends only from `startWithPersonal:` (the installer mark's `read` calls it); a drop, the app leaving the screen or an error ends the run | `FlashDumpTests.m` |
| Two drops in a row switch it off until you switch it on again. This stops a loop of restarts | `FlashDump.m` | `FlashDumpTests.m` |
| Not in the first 5 minutes after the glasses start, not while locked, unpaired or updating, not while the glasses renew their recovery backup, not below 20% without a charger, not above 40 °C, not with a temperature that cannot be read (its own result, 18) | `dump_io_gate`, again every second while a segment is open; both gauges must answer. A read that fails at once is tried up to three times. An open segment outlives unreadable temperatures for 5 seconds after the last good pair, and ends at once when a gauge reads too warm | `dump_native_test.c`, `dump_core_test.c` |
| Never beside stock's own file sender | `dump_io_hold` | `dump_native_test.c` (the real hold on two host bytes: refused, taken, given back), `dump_core_test.c` with a fake hold. The tests don't show that the two bytes are stock's |
| A silent phone ends the segment after 30 s, an idle session ends after 2 minutes, and all memory is given back | `dump_tick`, `dump_job` | `dump_core_test.c` |
| Personal regions need two confirmations on the phone and a flag in the command. The installer mark sends the flag without asking: its 512 bytes are not personal | `TDD_F_CONFIRM` | `dump_core_test.c`, `FlashDumpTests.m` |
| No state exists before the first command of a session | `dump_command` | `dump_native_test.c` |
| A copy goes on only with the firmware and the backup it was started with: the build the glasses report must be the copy's, and part 6.0, which holds the folder records, is read again and must have the same SHA-256 | `refusalWithPersonal:`, `compare` in `FlashDump.m` | `FlashDumpTests.m` |
| A phone that fills up stops the copy with its own message: before each part the phone must have room for that part twice and 16 MB more, and a part it cannot write is not asked for again | `ask`, `Keep` in `FlashDump.m` | `FlashDumpTests.m` |
| Files are private to the app, not in phone backups, never uploaded; "Delete copy" also clears the finished files that the RayNeo app's file receiver still holds of the copy. A part that Stop cut off can stay there, up to 2 MiB: the RayNeo app deletes it when it first uses its file transfer after a restart of the app | `FlashDump.m` | `FlashDumpTests.m` |
| The Sensor log page asks for nothing while a copy runs, and the phone takes the copy's file events before any other reader of them | `SyslogPullUI.m`, `GlassesChannelHook.m` | `FlashDumpPageTests.m` |
| One run at a time: a copy and the installer mark refuse while the other runs, and the mark changes nothing of a copy | `Pair` in `FlashDumpUI.m` | `FlashDumpTests.m`, `FlashDumpPageTests.m` |
| No copy while the wire log records, and the wire log keeps nothing of the file events, the mark's neither | `FlashDump.m`, `WireLog.m` | `FlashDumpTests.m`, `WireLogTests.m` |

The dump sets one byte of stock's RAM: the sender's own "a file is being sent" flag, so that stock does not start a log transfer in the middle. It also asks for the short connection interval that stock's sender asks for, and gives both back at the end.

Reading is not free of risk. A fault in a read can restart the glasses. Stock may still write its own files while the copy runs, so two parts of one partition can come from different moments. What a file still holds in RAM, because stock has not synced or closed it, is not in the copy.

Don't make a voice recording, a Life Log or a call during a copy: neither side has a rule for it, and it is untested.

## Checking the recovery backup

The phone reads region 0 and then region 6 before anything else. On the computer:

    python3 -I tools/flash-dump/check_backup.py <copied folder> --zip <firmware ZIP>

Which ZIP: once Glasses runtime says "Backup complete" for TMG27, TMG28, 1.0.7.22.1 or 1.0.7.22.2, that firmware's. Stock 1.0.7.22 doesn't renew the backup, so before that, and on glasses that run stock, the backup is normally still the package that was there before: for glasses that moved from 1.0.6.11, the last 1.0.6.11 firmware that ran on them. Give that ZIP first. The tool's README says why, and what the result is otherwise.

The result is COMPLETE, INCOMPLETE, ABSENT or READ ERROR. See [the tool's README](../tools/flash-dump/README.md).

**After a firmware update.** An unfinished copy does not go on: the page says that the glasses changed and offers only to delete it and start again. The copy remembers this: it stays so while the glasses are away or the app was started again, until the same glasses report the copy's firmware or the copy is deleted. "Delete copy and start again" works only when a new copy can start. A finished copy stays whole; it then reads "Complete, of other firmware", and can still be shared or deleted. The same when the backup on the glasses changed under the same version, for example through an update that was dropped. If a page of part 6.0 can be read one time and not the next, the comparison also differs; then a new copy is needed although nothing changed. Parts read hours apart are normal and are not refused. Every Continue reads 2 MiB more for the comparison.

**Right after a flash.** From "Start install" until the app starts again the phone asks the glasses for no status, so it cannot know what they run. The page says to close and open the app.

**How long it takes.** The phone measures it. The first run reads the file list and one 2 MiB segment, then stops and shows the bytes, the seconds, and the time for the rest, without and with the personal regions. The same lines stand in the question before every later run. Nothing more is read until a tap. The first figure is an upper estimate: the glasses start with small pieces until they know the speed. Each later segment measures again.

**When a piece was cut off.** The phone's receiver waits for the rest of it and takes later messages as that rest, until enough bytes came, or a message arrives that fits in one Bluetooth packet, or the link is reconnected. Notifications and other answers can be lost meanwhile. The glasses' own "ended" message after 30 seconds is short enough to clear it on a normal link. If the phone shows no answer, it asks you to reconnect.

## The installer check before stock 1.0.7.22

This check runs only for the move from 1.0.6.11 to stock 1.0.7.22. The glasses keep two copies of their installer, A and B. When stock 1.0.7.22 is picked and the glasses report 1.0.6.11, the Install step of the firmware page asks which copy is in use before it authorizes. The answer is a 512-byte record in region 7 at 0x180000, read the same way as a flash copy.

| Result | What the page does |
|---|---|
| A | The install can be authorized |
| B, or unclear | Nothing is installed. Stop |
| The glasses answered, but their firmware cannot read the record | Stop. 1.0.7.22 is installed only over TMG26 |
| Not read, or the glasses have not answered yet | Wait, then tap Read |

- An answer counts for one connection, one pair of glasses and one authorization. After a drop, a new connection or a cancelled authorization it is read again. An authorization that was not used yet ends with the connection too. A running transfer does not.
- A drop that RayNeo AI reports with no event at all is not noticed until the next connection event.
- Glasses that said on this connection that they run exactly 1.0.7.22 are not asked. 1.0.7.22 switches the flash window off at every start, so an install there never reaches the copy in use.
- In a build with the flash copy off, this reading has its own narrow way to the glasses: only the exact requests of the reading go out, only its own replies and its own file are taken, and only while it runs. The wire log does not keep the file.

The code is `ios-addon/InstallerCheck.m`; the question stands in `TIOOTAFlashAuthorize` (`ios-addon/ExperimentalOTAFlash.m`).

## If a temperature cannot be read

The phone shows "The glasses could not read a battery temperature, so the copy stopped. Restart the glasses once, wait 5 minutes and try again. If this comes back, stop and send a screenshot of this page." (result 18). Do what it says, and don't try again if it comes back. No log holds the reason; the page shows it until the app closes or a new copy starts.
