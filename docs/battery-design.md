# Battery readout — design

Written by the TMG18 builder, 2026-11-25, from manager's build plan for the owner's request: "create the read only feature that shows the cycle information, capacity etc". The investigation notes behind it (the charge-limit survey and its check, the thread note `READOUT-THREAD.md`) are private working notes outside the repo; their names are kept so the findings can be traced.

Releases: firmware TMG18 on stock 1.0.6.11 (modified `nuttx_ap.bin`; `nuttx_bth.bin` unchanged from TMG17), phone build C27.

## 1. What it does

The phone app has a **Battery** page in the hub's Glasses section. It shows each temple's battery: cycle count, capacity now against the 120 mAh label, level, voltage, current, temperature, time in use, and the lowest and highest voltage and temperature since the chip's last save of them (a range the chip has just reset shows no value). A collapsed "Raw values" section lists every word the glasses sent, in hex.

Nothing on the glasses' own display changes.

## 2. Rules

1. **Reads only.** The module calls the gauge driver's read primitive and nothing else on the chips. No write primitive, write-protect toggle or setter of the driver is bound in `link.ld`, and the command register 0x60 is never read or written, so the chip's history snapshots are out of scope.
2. **A host test enforces rule 1** (`firmware/tests/battery_readonly_test.py`, run by the gate's firmware stage). It fails if `link.ld` binds any address of the driver's write path, if any symbol inside the driver's code span other than the four read symbols is bound, if a battery object references any symbol outside its allow-list, or if the register table differs from the 28 registers below.
3. **On request only.** The glasses read the chips only when the phone asks, one page per request. There is no timer and no stored state.
4. **Not during an update.** A request is refused (`BLOCKED`, no bus access) while an OTA runs, when the glasses are not bonded, or when the phone is not connected. This is the PIN lock's `tlk_allowed()` test.
5. **No new patch site.** The feature adds four `link.ld` symbols through the rebase table and one routing line in `tgr_native_message`.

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
| 3 | nTimerH 0x1af, nDesignCap 0x1b3, nPackCfg 0x1c7, nProtCfg 0x1d7 (slots 4..7 empty) |

The glasses send raw words; the phone scales them, so a scaling mistake is fixable without new firmware.

The family is answered while the PIN lock is up, like `TLK:`; stock already sends the battery level to the phone while locked.

Capability: `TD_CAP_BATTERY_INFO` (bit 12) in the status sample's caps word (`TD_CAPS_TMG18`). Phones older than C27 reject a status sample with that bit set, as phones older than C22 rejected bit 11; the phone and firmware releases go together.

## 5. Phone side

`BatteryInfo.{h,m}` (link and scaling) and `BatteryInfoUI.{h,m}` (page). The page asks for the eight pages in turn on open and on pull to refresh, with a 3 s reply timeout per page. When a side's page 0 comes back with no valid word, that side shows as unreadable and its other three pages are not asked for, so a dead bus costs one transfer timeout per side; the other side still shows.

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
