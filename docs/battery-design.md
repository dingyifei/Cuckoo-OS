# Battery readout — design

Written by the TMG18 builder, 2026-11-25, from manager's build plan for the owner's request: "create the read only feature that shows the cycle information, capacity etc". The investigation notes behind it (the charge-limit survey and its check, the thread note `READOUT-THREAD.md`) are private working notes outside the repo; their names are kept so the findings can be traced.

Releases: firmware TMG18 on stock 1.0.6.11 (modified `nuttx_ap.bin`; `nuttx_bth.bin` unchanged from TMG17), phone build C27. TMG19 with C28 (released 2026-12-01 as a measurement build) adds the charge-control registers and a measurement-only charge hold (§7). TMG20 with C31 (accepted on the device 2026-12-03; C30 was never released) adds the charge limit (§9). TMG22 with C34 (released 2026-12-04) carries TMG20's battery code unchanged.

## 1. What it does

The phone app has a **Battery** page behind the Glasses page's "Battery details" row. It opens with a gauge per temple (the level as the glasses show it) and, from glasses that have answered about the charge limit (TMG20), one status line (whether they hold, charge, or charge to full with the limit off); then the charge limit (§9) and a Health table of both sides: capacity against the 120 mAh label, cycles, temperature and voltage. "All readings" lists everything a readout gives for each temple: cycle count, full-charge capacity against the label, level, voltage, current, temperature, time in use, and the lowest and highest voltage and temperature since the chip's last save of them (a range the chip has just reset shows no value). Battery lab (Cuckoo › Settings › Developer › Battery lab) holds the measurement tools: the chip flags (§7), the limit's details and its report switch (§9), the hold, the battery log (§8) and a collapsed "Raw values" section that lists every word the glasses sent, in hex.

Nothing on the glasses' own display changes.

## 2. Rules

1. **Reads only.** The module calls the gauge driver's read primitive and nothing else on the chips. TMG19's charge hold keeps this rule: it skips one of stock's own writes and adds none (§7). No write primitive, write-protect toggle or setter of the driver is bound in `link.ld`, and the command register 0x60 is never read or written, so the chip's history snapshots are out of scope.
2. **A host test enforces rule 1** (`firmware/tests/battery_readonly_test.py`, run by the gate's firmware stage). It fails if `link.ld` binds any address of the driver's write path, if any symbol inside the driver's code span other than the four read symbols and TMG19's `resume_keepalive` is bound, if a battery object references any symbol outside its allow-list, if the register table differs from the 45 registers below, or if any edit other than the keep-alive's entry trampoline lands on the driver. For TMG19, `firmware/tests/battery_hook_image_test.py` (run by `ios-addon/test.py`) decodes that trampoline's five branches from the built AP image and checks that nothing else branches into them.
3. **On request only.** The glasses read the chips only when the phone asks: one page per read request, and for a TMG19 HOLD the two Config2 words (§7). The readout has no timer and keeps no state. TMG19's hold is the one part that runs without a request: its hook decides at every stock keep-alive, keeps a small state (`TBHold`, §7) and never touches the bus.
4. **Not during an update.** A request is refused (`BLOCKED`, no bus access) while an OTA runs, when the glasses are not bonded, or when the phone is not connected. This is the PIN lock's `tlk_allowed()` test.
5. **No new patch site in TMG18.** The readout adds four `link.ld` symbols through the rebase table and one routing line in `tgr_native_message`. TMG19 adds one patch site, the keep-alive's entry trampoline, and the system tick (§7).

## 3. The chips

Two MAX17335 charger + fuel gauge chips: left at I2C address 0x36 (second address 0x0b), right at 0x76 (0x4b), on AP I2C port 0. Registers above 0xff live at the second address; the stock read primitive picks it itself.

Stock symbols used (1.0.6.11; 1.0.5.12 in the rebase table):

| symbol | stock | what it is |
|---|---|---|
| `gauge_dev_left` / `gauge_dev_right` | FUN_1061d548 / FUN_1061d558 | the registrar's device records, NULL when a chip was not registered |
| `gauge_awake` | FUN_1061d568 | false in ship mode (record byte 0x58) |
| `gauge_read_raw` | FUN_1061f12c | `max17335_read_reg`: one write-then-read, 2 bytes little-endian |

Stock's own checked read wrapper (FUN_1061c740) is exactly: NULL record or output → -22, ship mode → -108, otherwise the read primitive. The module repeats those three tests instead of binding it, because the rebase generator's positional method misplaces the wrapper on 1.0.6.11 (stock inserted code ahead of it) and rejects the row.

**Thread.** The phone's request arrives on the UI thread; the driver's own readers run on its work queue. The read primitive takes no driver lock, but its transfer goes through NuttX `i2c_writeread` to the `bes_i2c` transfer function, which holds the bus semaphore for the whole transfer. So a read from the UI thread is serialised against every other user of the bus and cannot split stock's CommStat double write, which is itself one transfer. Stock's console `max17335 read` also reads from a thread other than the work queue. The per-chip record mutex (FUN_1061f0f4 / FUN_1061f108) is not taken. Stock holds it around its sequences that write (among them FUN_1061cc50, FUN_1061ce14 and FUN_1061e6a8; 10 driver functions call the lock directly), and its pure readers, the checked read wrapper among them, do not. Our reads are safe without it because every bus transfer is exclusive, the CommStat unlock's double write is one such locked transfer, and a read does not depend on write-protect state, so landing between two steps of a write sequence changes nothing.

## 4. Wire format

`TBQ:` (phone to glasses) and `TBA:` (reply) in the 74-byte business-15 carrier, like the lock's `TLK:`/`TKA:`. The carrier holds exactly 32 raw bytes, so one reply carries 8 words; a full readout is 2 chips × 4 pages. The codec (`battery_codec.{c,h}`) is shared byte for byte with the phone (`ios-addon/test.py` shared-sources).

Command record "TBQ1": version 1, op 1 (READ_PAGE), chip (0 left, 1 right), page (0..3), request (low 16 bits nonzero), zero padding, CRC-32.

Reply record "TBA1": version 1, result (OK, BLOCKED, INVALID), chip, page, the request's low 16 bits, a valid bitmap (bit i: word i was read), eight 16-bit words, CRC-32. A word that was not read is 0 with its valid bit clear: a failed read never shows an older value. The glasses read a page's registers in table order and end the page at the first read that fails (any nonzero return: no record, ship mode, a bus error or timeout). The result stays OK, the words before the failure are valid, and the failed word and every later one are 0 with the valid bit clear and are not attempted. So a stuck bus costs one transfer timeout per page, not eight.

Registers (MAX17335 datasheet numbers):

| page | words |
|---|---|
| 0 | RepSOC 0x06, VCell 0x1a, Current 0x1c, Temp 0x1b, RepCap 0x05, FullCapRep 0x10, FullCapNom 0x23, Cycles 0x17 |
| 1 | FullCap 0x35, Age 0x07, TTE 0x11, TTF 0x20, RCell 0x14, TimerH 0xbe, MaxMinVolt 0x08, MaxMinTemp 0x09 |
| 2 | MaxMinCurr 0x0a, nCycles 0x1a4, nFullCapNom 0x1a5, nBattStatus 0x1a8, nFullCapRep 0x1a9, nMaxMinCurr 0x1ab, nMaxMinVolt 0x1ac, nMaxMinTemp 0x1ad |
| 3 | nTimerH 0x1af, nDesignCap 0x1b3, nPackCfg 0x1c7, nProtCfg 0x1d7, Config2 0xab (TMG19; slots 5..7 empty) |
| 4 (TMG19) | Status 0x00, Config 0x0b, ChargingCurrent 0x28, ChargingVoltage 0x2a, CommStat 0x61, ChgStat 0xa3, ProtAlrt 0xaf, ProtStatus 0xd9 |
| 5 (TMG19) | HProtCfg2 0xf1, VFOCV 0xfb, PCKP 0xdb, AvgCurrent 0x1d, nVChgCfg1 0x1cc, nChgCfg2 0x1e4, nFullCfg 0x1b5, nIChgTerm 0x1c1 |

The glasses send raw words; the phone scales them, so a scaling mistake is fixable without new firmware.

The family is answered while the PIN lock is up, like `TLK:`; stock already sends the battery level to the phone while locked.

Capability: `TD_CAP_BATTERY_INFO` (bit 12) in the status sample's caps word (`TD_CAPS_TMG18`). Phones older than C27 reject a status sample with that bit set, as phones older than C22 rejected bit 11; the phone and firmware releases go together. TMG19 adds `TD_CAP_BATTERY_HOLD` (bit 13, `TD_CAPS_TMG19`): pages 4 and 5 and the hold. Phones older than C28 reject it; C28 reads 4 pages from TMG18 glasses and offers no hold there. TMG20 adds `TD_CAP_BATTERY_LIMIT` (bit 14, `TD_CAPS_TMG20`): page 6 and the charge limit. Phones older than C30 reject every TMG20 status sample (their mask is `TD_CAPS_TMG19`), so with C29 or older on TMG20 glasses the caps read 0: the Battery page falls back to 4 pages, and the lock, carousel and knob detent see unknown glasses. C29 and older must not be used with TMG20. C30 reads TMG19 and TMG18 glasses with their own bits (6 or 4 pages, no limit).

## 5. Phone side

`BatteryInfo.{h,m}` (link and scaling) and `BatteryInfoUI.{h,m}` (page). The page asks for the eight pages in turn on open and on pull to refresh, with a 3 s reply timeout per page. When a side's page 0 comes back with no valid word, that side shows as unreadable and its other three pages are not asked for, so a dead bus costs one transfer timeout per side; the other side still shows.

Page 0 of both sides comes first (C37): the left's and the right's page 0, then the left's other pages, then the right's. A readout cut short (the page left, a refusal, a missing reply) still has both levels. Once per connection, as soon as the glasses' capability bits show the readout, the phone also reads page 0 of each side for the Home card. It sends the same two READ_PAGE frames a readout starts with and nothing else. It sends again only on a return to the app while no readout of these glasses is known.

Each gauge takes the last readout's RepSOC first. Without one it takes the charge limit reply's LEVEL word, but only while that side's WHY says the glasses just read it (charging, held, low VCell). The glasses keep the LEVEL words after the charger goes, and one side can be NONE. Words from the last charge show only as a pair, with "Levels from the last charge" after the status line. The Home card shows both sides or none.

Scaling (20 milliohm sense resistor, as the vendor table and the AP driver use):

| quantity | scale |
|---|---|
| capacities (RepCap, FullCap*, nFullCap*) | 0.25 mAh |
| RepSOC, Age | 1/256 % |
| VCell | 78.125 µV |
| Current | 78.125 µA, signed |
| Temp | 1/256 °C, signed |
| TTE, TTF | 5.625 s; 0xffff means no estimate |
| TimerH, nTimerH | 3.2 h |
| Cycles | 0.25 cycle |
| nCycles | bits 15:3 (one count per cycle with the vendor's FibScl 2) |
| MaxMinVolt | high byte max, low byte min, 20 mV each; the reset pattern 0x00FF or a minimum above the maximum shows no value |
| MaxMinTemp | two signed bytes, 1 °C each; 0x807F (reset) or a minimum above the maximum shows no value |
| MaxMinCurr | two signed bytes, 20 mA each; 0x807F (reset) or a minimum above the maximum shows no value |
| nDesignCap | bits 15:6 times the QScale step (QScale 5 at 20 milliohm: 10 mAh), 130 mAh in the vendor table |

What the figures mean: cycle count is the most reliable figure. Capacity is the chip's own estimate; the chip measures it against its 130 mAh design figure (so Age reads about 92 % for a cell that holds exactly its label), and the page shows it against the 120 mAh label instead. The sign of Current while charging is not yet confirmed on the glasses, so the page shows the raw sign.

## 6. What only the owner's glasses can show

Whether capacity (about 120 to 130 mAh) and the cycle count look sane, the sign of Current on and off the charger, whether both sides answer, and the two configuration words nPackCfg and nProtCfg for the charge-limit study. The raw values section and the wire log exist so these can be read off a screenshot.

## 7. Charge hold (TMG19, measurement only)

Written for TMG19 and C28 from the charge-limit proposal and its independent check (private working notes `HOLD-BUILD-PROPOSAL.md` and `HOLD-BUILD-CHECK.md`). The owner approved the plan on 2026-11-28: one flash with the readout and the hold together, a 10 minute cap, and the test order in the firmware README's [TMG19 device check](../firmware/README.md#tmg19-device-check). Nothing here has run on the glasses.

**What it does.** While a charge source is present, stock writes Status := 0xffdf to each MAX17335 every 500 ms (the keep-alive). The vendor configuration sets parallel mode (nPackCfg.ParEn), and in that mode the chip blocks its charge switch 1.4 s after the keep-alive stops. A hold skips the keep-alive. It writes nothing to the chips, and stock's voltage and current settings, its 45 to 60 °C rule and its low-battery shutdown are untouched. The hold can only remove charge.

**The patch.** One B.W entry trampoline on the keep-alive (`Entry trampoline keepalive` in `build-inputs.json`). The keep-alive has one caller in both stock images, the gauge work-queue worker. `hold_hook_keepalive` (`trampolines.S`) asks `battery_hold_skip`:

- If the answer is "feed", it runs stock: `stock_keepalive` replays the two relocated instructions, then jumps back to `resume_keepalive`.
- If the answer is "hold", it returns 0. The worker treats that as a successful feed (a negative result only logs).

Nothing branches into the relocated instructions. The rebase table derives the site from 1.0.5.12 like every other.

**When a hold ends.** Each condition is enough alone. Every one hands the next keep-alive back to stock:

| | |
|---|---|
| Time | The deadline. A hold runs only while 0 < deadline − now ≤ 10 min, so a stale or garbage deadline ends it instead of keeping it. A start sets the deadline at most 1199 periods ahead (the budget stays as asked), because the work queue reads its tick a moment before it reads the deadline; with the full 1200 a fresh 10 minute hold could end at once as a clock fault. |
| Budget | Each chip is skipped at most the requested number of periods. The cap does not rest on the tick length alone. |
| Total | Each chip is skipped at most 1200 times (10 min) over all holds in one uninterrupted run of keep-alives. The run, and the total with it, starts again whenever the hook sees no keep-alive for that chip for more than 1.5 s. Usually that is a plug-out, but a stalled work queue, a moment with the lock's anchor displaced, or a tick that reads 0 also count. Each of those also ends a running hold, and stock feeds in between, so no single hold gets longer. A HOLD while one runs is refused. A phone that resends cannot stretch a hold. |
| Unplug | A pause in feeding of more than 3 periods (1.5 s). The hook only sees it when the keep-alives start again, so the hold ends at the first keep-alive after the glasses are back on the charger, as "Off the charger" (the app's wording). That is so even when its time ran out while they were off the charger: the gap test comes before the deadline test. The phone's two hold rows show only its last HOLD or RELEASE reply and do not change on refresh, so the device check reads the reason by tapping Resume after the replug: "Off the charger" means the pull ended the hold, "Resumed from the phone" that it was still running. On a cable stock acts on a plug-out at once, so a cable pulled for less than about 1 s may not end a hold. The device check therefore says to leave it out at least 2 s. A HOLD sent with no charger attached is accepted and shows "Holding", but nothing is held, and it ends like any other. |
| Phone | RELEASE, or any request from a phone that fails the gate (an update running, not bonded, not connected). A dropped link or an OTA start alone sends no request, so a hold then runs to one of the other limits (at most 10 min). |
| Faults | A dead clock, or a chip record that is neither registered chip's. |
| Restart | The state is zeroed at every boot (below). |

**Refused before it starts.** A HOLD also needs both chips' Config2 (0xab) read, with BlockDis (bit 0) clear. The glasses read the two words on the UI thread, through the same read path as the readout, right before the start. If either side shows BlockDis on, or a read fails (a bus error, ship mode, no record), the reply is `UNSAFE` (result 3, HOLD only) and nothing starts. With BlockDis on, the keep-alive would also govern the discharge block, so skipping it could touch a protection. ParEn off needs no guard: the hold then just does nothing. A known nit, left as is: the Config2 word starts at 0 before each read, so a read that returned 0 without writing the word would count as BlockDis clear. It is the same read primitive and return convention the readout uses.

**State and threads.** The module has no .data or .bss (`link.ld` asserts both empty). The `TBHold` is a field of the PIN lock's heap state (`LockCtl.charge_hold`). That state is allocated and zeroed once per boot. It is reached from any thread through the lock's anchor at the head of stock's input-interceptor list (`lock_hold_any`). Without the anchor there is no hold: stock feeds. Only the UI thread stores a nonzero deadline. The work-queue thread writes its call times and counters, and to end a hold it stores 0. A race can only end a hold early, or let one more 500 ms skip happen after a RELEASE. It can never start or lengthen one. A stale state left over from an earlier run ends at the first keep-alive: through the gap rule when its call times are old, through the time test when its deadline is past or more than 10 min away. A stale deadline inside the next 10 min, with recent call times, would hold until that deadline, which the caps still bound. The host tests cover all three cases.

**Time.** `gauge_ticks` is NuttX `clock_systime_ticks`: 100 µs ticks, the same function stock's `clock()` wraps, called by the worker itself. Limits are counted in the worker's own 500 ms period (0x1388 ticks).

**Wire.** `TBQ:` op 2 HOLD with a duration of 1 to 1200 periods, and op 3 RELEASE. Both are answered with the reply's op in byte 11 and six words: active, periods left, skips per chip, why the last hold ended, and the cap. HOLD and RELEASE use the same gate as the readout. A HOLD can also get `UNSAFE`, with no words (above).

**Side effects, from the check.**

- While a hold runs, stock's 500 ms write-protect re-lock and about seven bus transfers per chip per period do not happen. Write protection is a register guard, not a battery protection.
- The keep-alive also governs the discharge block when Config2.BlockDis is 1. Stock never sets that bit, the readout shows it, and the glasses refuse a HOLD while it is on (above). Step 17 also stops if it is on.
- With nProtCfg.ChgWDTEn on, a hold longer than about 11 s can raise the charge watchdog (ChgWDT), and whether that clears by itself is as unproven as BlockChg. Step 17 stops if it is on, on either side.
- A hold at a full battery may make the chip drop its full-charge state, so charging restarts below 100 %, as after a replug. The tests stay at 40 to 70 %.

**Not proven: that charging comes back.** No datasheet sentence says a charge block clears when the keep-alive returns. Stock never clears ProtStatus.BlockChg.

The check found indirect evidence: stock itself goes from unfed to fed, with no BlockChg clear, on every plug-in and every boot on a charger. If the block latched, stock glasses would not charge after a plug-in. That lowers the risk but does not remove it, because a hold interrupts charging partway, which may not behave like a plug-in.

So the first device step is a 10 s hold with the owner watching, and nothing longer runs before charging is seen to return.

**Phone.** From TMG19 glasses the battery pages read 6 pages per side. Developer › Battery lab shows average current, ParEn, BlockDis, ChgWDTEn, the charge switch (CHGs) and BlockChg per side. A "Measurement: hold charging" section has the rows "Hold" and "Last hold ended", Hold for 10 s / 60 s / 10 min (each confirmed once with the test conditions) and Resume charging now. The two hold rows show the last HOLD or RELEASE reply only; refreshing the page reads the registers, not the hold state. The section footer says so, says when a hold ends and how to see that it has (the register rows come back; Resume then shows the reason), and says the glasses refuse a hold when a discharge block is on; an `UNSAFE` reply has its own message. The left side's footer gives the time of the last readout.


## 8. Battery log (C29, phone only)

Asked for by the owner on 2026-12-01 (through manager), so charging can be watched over time without screenshots, including the 238.7 mA reading of the TMG19 device check. C29 adds it on the phone alone. It runs on TMG19 and TMG18 glasses and changes no firmware: no new request type, no new patch site, no write.

**What it does.** Developer › Battery lab has a "Battery log" section: Record, Samples, Share the log. While Record is on, the phone takes a sample: a full readout of both gauges (6 pages per side from TMG19, 4 from TMG18). Each sample is appended as one line to a JSON Lines file. A hold or Resume reply is appended when it comes. The file is shared through the share sheet. The format is in `ios-addon/BatteryLog.h`.

**Timing.** A sample asks for the pages interleaved, left then right for each page (L0 R0 L1 R1 …), so the same page of the two sides is read about one reply apart (about 0.3 s per reply in the emulator). Every page records the phone's clock when its request left and when its reply came. A difference between the sides can therefore be told from a difference between moments. The next sample starts 5 s after the previous one started, or 1 s after it ended if it took longer. The sample's own duration is written with it. A refresh or a hold button never collides with a sample: a hold waits until the sample under way ends.

**What it costs the glasses.** Each page is one `TBQ:` read request, answered on the UI thread with stock's read primitive, as on a page refresh since TMG18 (§3, Thread). Every transfer holds the `bes_i2c` bus semaphore, so a read is serialised against the gauge worker's own transfers, the keep-alive included. A read can delay one worker transfer by at most one transfer, well under a millisecond, against the keep-alive's 500 ms period and the 1.4 s the chips wait before blocking. A sample is at most 2 × 6 pages × 8 registers, 96 short transfers every 5 s or more. A sample sends only reads, so it cannot start, extend or end a hold. A hold request from the page goes through the existing HOLD/RELEASE path unchanged. The glasses refuse reads while an update runs (`BLOCKED`), and the sample is logged as such.

**Limits.** Recording stops when the app leaves the foreground (the phone stops sending battery requests then anyway). It also stops on the switch, and the stop line says which. It does not run in the background. The screen is kept awake while recording. A sample that sends nothing (not connected, update running, other firmware) is written with its result and no sides, so an older readout is never logged as new. The file holds no device ID, serial number, peer name or pairing data. The phone keeps the 20 newest files, in its Application Support folder.

**Phone.** `TIOBatteryLink sample:` (BatteryInfo.m) fills a stage and shows it when the sample ends, so the page keeps the last values instead of blanking between samples. `TIOBatteryRecorder` (BatteryLog.m) owns the schedule and the file. Host tests (`tests/BatteryInfoTests.m`) cover the interleaved order, the read times, the staging, the hold report, and a recorded file line by line, with no peer name in it.

**C30 fix: stale capability bits.** In the owner's second C29 log, every sample from 3.6 min on had only pages 0 to 3 per side and was written as "ok". The phone's capability bits come from a status sample that counts for only 300 s (`TDGlassesCapsFreshSeconds`); after that `TDGlassesCaps()` is 0, and the link asked for TMG18's 4 pages. From C30 the link keeps the last nonzero bits of the connected glasses until they disconnect, and the recorder asks for at least the start line's page count while the same glasses stay connected. A sample whose readable side has fewer pages than the start line promised is written as `"partial"` with a note.

## 9. Charge limit (TMG20 + C31)

Asked for by the owner on 2026-11-24 (stop at about 80 %), designed in decomp `batt/CHARGE-LIMIT-PROPOSAL.md` with the owner's decisions of 2026-12-02, and built on the TMG19 hold after the first C29 log showed the hold starting and ending cleanly. The static answers it rests on are decomp `batt/CHARGE-LIMIT-RE-ANSWERS.md` (R1 to R8, with the independent checks' corrections).

**What it does.** The phone chooses a level, shown as the glasses show it: 60 to 95 % in steps of 5, or 100 %, which is off. Until the owner chooses, it is 100 % (off) and the phone sends nothing that sets it (owner, 2026-12-02: off until switched on). The glasses stop charging each side when that side shows the level and charge it again once it shows less than the level minus 5 (at 80: from 74). Each side is judged on its own, because each chip charges its own cell (C29 log: each side follows its own ChargingCurrent request). The way to stop is the TMG19 hold: the side's keep-alive is skipped, so its chip blocks its charge FET 1.4 s later. Nothing is written to a chip.

**On every charger.** The glasses charge only from the TypeC charging clip or the charging case; there is no plain USB cable (owner, 2026-12-03; earlier notes that say "cable" mean the clip). The limit holds the same way on both. Stock's charger type cannot tell them apart: every insertion starts as "usb" (type 1, stock's 72 mA / 4530 mV start-up profile), and the first frame on the charger link sets "box" (type 2), whether it comes from the case or from the clip (R8). On the owner's clip the type reads "usb" for the first sample or two after plug-in, then "box" (C29 log: Config 0xF207 only at the first sample on the source, 0x7207 from the next; the C31 device check's log the same). So the type decides nothing; the glasses only report it.

**Levels.** Stock shows `1 + 99 × avg / 0x5f00` (100 from 95 % chip). The firmware takes the target T and computes the lowest raw RepSOC the glasses show as T (stop) and as T − 5 (resume): 80 is raw 19407 (75.8 % chip), resume below 18179 (71.0 %). It accepts only 0 and 60..95 in steps of 5, so a limit always ends below stock's full charge. A side is held from the stop threshold until it falls below resume. A new insertion clears the held state and judges against the stop threshold again, so a replug at 78 tops up to 80.

**Where it runs.** `battery_hold_skip` (the TMG19 hook, every keep-alive call per chip on the gauge work queue) calls `tbl_keepalive`: the manual hold first, then the limit. While the limit is armed the hook reads Config2, RepSOC and VCell together every 10 calls (5 s) per chip, and at once at a new insertion. The reads go through `tba_read`, the readout's own path: it repeats stock's checked wrapper (FUN_1061c740) and calls the bound read primitive `gauge_read_raw` (FUN_1061f12c, one write-then-read transfer; §3 says why the wrapper itself is not bound). At the hook the worker holds no lock, bus semaphore or raised BASEPRI (R1), and a read normally takes 1 to 3 ms. A failed read takes about 1 s (R1, not measured on the device). After one, no read is made for 30 s of ticks (`retry_at`), and that back-off is kept across a new insertion. `tbl_keepalive` also moves the chip's last-call tick to when its reads ended, so the limit's own slow read is not taken for a gap in feeding. From TMG24 it moves the other chip's tick too when that chip was fed within the 1.5 s gap, because the other chip's work waits behind the read on the same work queue. It does not cover the time stock's own keep-alive spends on a dead chip after the hook (known limits, below). Host test: a work-queue simulation with 1.0 s and 1.2 s failed reads, with stock's own keep-alive stalling on the dead chip too, gives 4 to 5 failed reads in 121 s on the failing chip. With 1.0 s stalls the healthy chip sees no new run in the 121 s (TMG20: 2 to 4). With 1.2 s stalls it still sees new runs on most calls (63 in the run the test prints); it stays held only because the test's healthy level is above the stop threshold, where a new run holds again at once. While the limit is off the hook makes no read and no extra call, as in TMG19.

**A new insertion.** No keep-alive for a chip for more than 1.5 s starts a new run for it: an unplug, the case cutting its output, or the work queue stalling that long for any other reason. A new run clears the held state (the side is judged against the stop threshold again), reads at once, and ends a "Charge to full this time" that the run before had started. A failed read no longer causes one on the chip that made it (above), nor, from TMG24, on the other chip through the read's own time. A dead chip whose stock keep-alive itself stalls the work queue for more than about 1 s still can cause one on the other chip (known limits, below).

**When stock feeds again.** Any of these, on its own: off (target 0); a full charge asked for (until the run ends); Config2 BlockDis set (until the next run; it is read with every level read, so it is seen within 5 s); a failed or out-of-range read; a level older than 10 s; a clock reading 0; a record that is neither chip's; a phone that fails the gate; and every AP restart. Below the stop threshold the side charges anyway. The VCell floor (3.85 V) is judged at each read and does only two things: it releases a held side whose cell reads under 3.85 V (a gauge reporting a high level for a low cell), and it keeps a side at the stop threshold from starting a hold while its cell reads under 3.85 V. From TMG24, after it has released a side, that side starts no new hold in the same insertion until a read shows 3.95 V (the floor + 100 mV) or more; a new insertion clears this. It never turns the limit off for the rest of a run: plugged in low (host test: 30 % and 3.70 V, armed at 80), a side charges, and the hold starts at the first read that shows the stop threshold with VCell at 3.85 V or more. There is no time cap; the level is re-read from the chip instead.

**Stack.** On the path to the read primitive the hook adds the trampoline (24 bytes), `battery_hold_skip` (40), `tbl_keepalive` (56) and `tbl_step` (48), from the built image's prologues: 168 bytes, against 128 on stock's deepest keep-alive path by the firmware review's count. That is about 40 bytes deeper on the work queue's 0x1000-byte stack. The absolute margin is unknown: no device reading of that stack exists.

**Known limits of TMG20, and what TMG24 does about them** (firmware re-check of 299232e, decomp `batt/LIMIT-BUILD-REVIEW-FW.md`; both charge less, neither charges past stock full; the owner accepted both on 2026-12-02 for the next firmware revision. TMG24 fixes the first and narrows the second, host-tested in `firmware/tests/battery_limit_test.c`; TMG20 and TMG22 have both in full):
- *The VCell floor has no hysteresis.* Take a side at or above the stop threshold whose cell reads 3.85 V or more while it charges and less once it is held. It alternates at each 5 s read: the re-check's simulation gives 119 changes in 600 s. It goes on charging at about half rate past the target, up to stock full at most. With the report on, "would answer 100" flips with it. In the log: the sample lines' `limit.held_left` (or `held_right`) alternates, with `left_why` (or `right_why`) `low_vcell` ("voltage too low to hold") in between. It can happen only with a cell resting under 3.85 V at 56.6 % chip level or more (the lowest stop threshold). The owner's C29 log shows 4.09 to 4.13 V at about 67 %. TMG24: after a floor release, no new hold on that side until VCell reads at least the floor + 100 mV, or until the next insertion (the host test's version of the re-check's case gives 2 changes in 600 s instead of alternating). This can only keep a side charging, as stock would; it never adds a hold.
- *A failed read on one chip can start a new run on the other.* When the failing chip's work is queued just ahead of the healthy chip's, the healthy chip waits behind the failed read and its own gap can pass 1.5 s (the re-check's simulation: gaps of 1.51, 1.71 and 6.51 s). That is a new run for the healthy side. If it was within the hysteresis band it tops up to the target, and a manual hold or a started "Charge to full this time" on it ends. Only with a chip whose reads fail. TMG24, narrowed, not fixed: after any read, the last-call tick of both chips moves to when the read ended, for a chip fed within the gap (a chip that was not keeps its own pause, so its replug is still a new insertion). That removes the new runs the limit's own failed read causes: with 1.0 s failed reads the simulation's healthy chip sees none in 121 s. **Still a known limit:** when the dead chip's stock keep-alive itself stalls the work queue for more than about 1 s (after the hook, so no tick is moved), the healthy chip's gap can still pass 1.5 s. With 1.2 s stalls it gets a new run on most calls (the P7 review counted 63 in 121 s): in the hysteresis band it tops up to the target, a manual hold or a started "Charge to full this time" on it ends, the floor's hysteresis is cleared, and it is read at every new run. Not fixed on purpose: telling that stall from a real unplug would need a change to the hold's run test (`tbh_step`) with its own review. The fix changes only when a run counts as ended, not any decision within a run, so the limit still only ever skips stock's keep-alive and never charges past stock full.

**Kept in RAM only.** The standing rule (only ever charge less, no chip write, no chip NV write, nothing that survives a restart) rules out a setting stored in the glasses. The limit lives in the lock's heap block with the hold, zeroed at every boot. The phone keeps the setting (`org.turboio.addon.battery`). Once the owner has chosen a level, the phone sends it 5 s after each new connection (once the capability bits are known), when the app comes to the front with glasses that have not had it, on every change, after each page readout, and whenever a reply (a log sample's QUERY included) shows a target or report switch other than the chosen ones, at most once per 30 s and 3 times in a row. The last covers a restart the phone does not see as a disconnect: the device-change notification fires only when the host names another device. A re-arm that cannot finish is shown as Not saved, with Retry, on the Charge limit row (and as pending on Battery lab's Now row) and tried again every 30 s, up to 10 times per connection. Before a level is chosen, a page readout asks only for the status (a QUERY, which changes nothing). It sends only while the app is in front. After a glasses restart with the phone away, the glasses charge to full until the phone sends it again. In the closed case the AP keeps running between the case's re-powers (R3), so an armed limit lasts as long as the glasses stay up.

**Telling the charger "full".** An optional second step, off by default: "Tell the charger it is full while held". Stock's case keeps feeding until the glasses report exactly 100 in their reply to its status request, with the lid closed and the case on its own battery (R5.4). While the switch is on and both sides are held, the glasses answer that request with 100; otherwise with the real level. The case then switches its output off completely and the glasses run from their own cells. When it powers them again is not established: stock's case re-powers on its hourly alarm, the lid, case USB, the button or a reinsertion, but its presence check in idle can also register a removal, and then only a reinsertion restarts it (R5 check). The case steps of the device check were not run (owner, 2026-12-03), so this is still open. With the lid open or the case on USB the case never stops, and the chip hold alone holds. The case light shows green while the glasses report 100.

- *The patch.* One BL at the opcode-1 Batt Report (0x106527a0, stock's call of the battery-level getter 0x10650a40) now calls `battery_report_batt`, which calls the getter and passes its value through `tbl_report` (R5.1 option A). The update gate and the getter's six other callers keep the real level (R5.2, R5.3). The syslog line "Batt: %d%%" and the 0x502 trace record on this one path show the byte returned, so they read 100 while the charger is told 100.
- *Who asks.* The status request is the case's poll. Whether the TypeC clip sends it is not in the inputs (the clip's firmware is not there). `tbl_report` records the time of every request and the byte answered, and the phone shows them ("Charger: …; asked N s ago, answered X %", or "has not asked since the glasses started"). In the device check the clip never asked in 63 minutes with the switch on, so on the clip the switch changes nothing.
- *Re-power.* Each re-power is a new insertion for the limit: Config2 and the level are read at the first keep-alive. Expected, not guaranteed by anything in the code: stock's worker runs that keep-alive about 0.5 s after the output comes on, before the case's first poll at about 2.5 s (R5). Then a side at or above the stop threshold is held at once and the poll gets 100; a side below it charges to the target first and a later poll gets 100. If the poll comes first, it gets the real level, and a later one gets 100.
- *What gives the real level back.* Taking the glasses out, a restart, the phone turning the limit or the switch off, a full charge asked for, or one side no longer held.

**Wire.** `TBQ` op LIMIT (4): target, flags (report, full charge set or cancel, QUERY). The reply carries eight words: target, flags, held per side and "would answer 100 now" with the seconds since the charger last asked, each side's raw level and reason, and the charger type with the byte last answered. Arming needs both Config2 words with BlockDis clear (`UNSAFE` otherwise); turning it off and a QUERY do not. Capability bit 14 (`TD_CAP_BATTERY_LIMIT`).

**The seventh page.** TMG20's readout adds page 6: nChgCfg0, nStepCurr, nStepVolt, nIChgCfg1, nVChgCfg2, nIChgCfg2, nChgCfg1 and nRSense, the chip's stored configuration of the charge steps (R8: the 240 / 120 mA and 4350 / 4425 mV steps the C29 log shows are the chip's own, after stock releases its 72 mA start-up profile). Read-only secondary-address reads through the same primitive; a sample grows from 12 to 14 replies (the C29 log's 6-page samples took about 1.8 s).

**On the device** (the owner's check of 2026-12-02 and 03, on the clip; the results are in [RELEASE.md](../ios-addon/RELEASE.md#device-check-c31--tmg20)):
- Each side stopped at 80 % shown (75.9 % chip) and held for about 19 minutes in all, the longest stretch about 14 minutes. Current stayed within a few mA, the level was flat, and the temperature fell. ProtStatus read 0x0080 (BlockChg) while held.
- After a glasses restart, the phone sent the limit again 0.2 s after the first sample that showed it off, and the next sample showed both sides held.
- Off the clip and back on at the limit: held at once.
- "Charge to full this time" charged both sides to 100 %, where the chip set its own Full flag (ProtStatus bit 13). The level then sagged to 98.5 % with no top-up, and the limit came back at the next insertion.
- The clip never asked for the level.

**Not known yet:** a hold of an hour or more (current, temperature, any leak or fault), resuming from below the limit minus 5, a plug-in at a low level (the voltage floor), and the case: its behaviour with a held level, with the report switch, and overnight.
