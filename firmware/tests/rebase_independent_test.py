#!/usr/bin/env python3
"""Independent re-derivation of one stock rebase pair. Offline: reads two stock ZIPs and two trees.

  python3 -I firmware/tests/rebase_independent_test.py                 # default pair; exports its old tag itself
  python3 -I firmware/tests/rebase_independent_test.py --pair FROM:TO  # another pair of PAIRS
  python3 -I firmware/tests/rebase_independent_test.py --old-tree DIR  # DIR = a `git archive <oldTag> firmware
                                                                       #   <oldStock>` export
  python3 -I firmware/tests/rebase_independent_test.py --derive-only [--json PATH]   # developer/acceptance only
  python3 -I firmware/tests/rebase_independent_test.py --derive-only --disable-method NAME   # acceptance only:
                                                                       #   NAME (repeatable) is one of TEST_METHODS

The pairs, their old tags, stock ZIPs, AP hashes and known-bad rows are in PAIRS. The default pair is the last pair
whose table exists in the new tree and whose `to` base is the new tree's stockBase: a tree still on the `from` side of
a newer committed table (1.0.6.11 once the 1.0.6.11 to 1.0.7.22 table is committed, until the tree moves) is checked
by the pair that brought it to its base. The new stock ZIP is a repository file or a file under $TURBO_INPUTS (which
must be exported for such a pair); both AP images must have the pinned SHA-256.

It does not read the rebase table to find an address, and it does not use the decomp study, rebase_apply.py,
rebase_derive.py, stock_zip.py or any readiness TSV. Every address is derived again here, at run time, from the two
stock AP images, and only then compared with the new tree and with the pair's table. --derive-only stops after the
derivation: it prints a summary marked "derive-only", compares with no tree or table, and exits 0 when every row
resolves, 3 when some rows are unresolved (each listed with its reason), and 1 when a known-bad row fails or on any
other error.

Universe. Every stock address in the OLD tree (the pair's old tag): the link.ld symbols and module start, the edits
of build-inputs.json (plus the pair's reviewed addedCode, addedRam, addedEdits, addedCallSites and addedRawEdits), the stock ABI ranges, and every hex token under src/, include/, tests/, trampolines.S and
ImageWireFormat.h that falls inside the old AP image or the RAM window 0x18000000-0x1a000000. A token in that window
that is not a stock address must be listed in NOT_STOCK with a reason, else the run fails. The old tree's
tests/stock_abi_test.py lists the ranges on the first base only; for a later pair their old addresses come from the
frozen earlier tables in the old tree (each one's old column must equal the previous result), and the old image must
have the listed hash at every range. A link.ld symbol in the RAM window is derived like a RAM value.

Image layout. The AP image is mapped at FLASH 0x10190000. Its start-up copy table (word triples src, src_end, dst
in the first 4 KiB) is parsed from each image, which gives the copy region (dst 0x100000) and the .data copy
(dst 0x18000000) without hard-coding their file offsets.

Thumb bit. All code searches work on even byte addresses (bit 0 stripped). A code value keeps the bit it had in
the old tree (new = derived | (old & 1)); patch sites and ABI ranges are even; RAM and .data values are plain byte
addresses and are taken whole from literal votes. The run asserts old & 1 == new & 1 for every code value.

Methods.
  sig    Masked signature. A window of old bytes around the address (several shapes: 0..32, 0..48, 0..64, -16..16,
         -32..32, -32..0, -64..0, 0..24, 0..16) is decoded as Thumb-2. The immediate bits of BL and B.W (T4), the
         offset of pc-relative loads, and every literal-pool word those loads reach (pools referenced from up to
         4 KiB before the window included) are masked. Each window is searched over the whole new image (even
         positions). The answer is the hit of the windows that have exactly one hit. Windows holding 16 bytes or
         more at or after the address decide; windows that end before that (the code before the address) only
         decide when no forward window is unique, and their disagreement is printed as "follows a different body"
         (that is how the matcher's tgr_intercept partner went wrong). All deciding windows must agree, and a
         forward window with several hits must contain the answer. A weak answer (no deciding window of 32 bytes,
         or backward windows only) with no caller vote must be corroborated by an edge (below).
  edge   Every BL/B.W inside a matched window gives an (old target, new target) pair. Any pair whose old target is
         a universe code address must equal that address's derived value; pairs are pooled over the whole run.
  call   Caller votes. Up to 12 old BL/B.W sites that target the address are paired by their own masked windows,
         and the new branch target at the paired site is a vote. The top vote must match sig (when both exist).
  lit    Literal votes, for RAM/.data/code-pointer values: every aligned old literal word equal to the value, every
         pc-relative load that reaches it, that load paired by its masked window, and the literal it reads in the
         new image is a vote. At least 75 % of the votes must agree.
  field  For a RAM value with no literal of its own: a resolved RAM base R with 0 < value - R < 0x400, the old
         ldr.w/str.w [Rn,#value-R] sites that use the base literal R, and at their paired new sites the same
         instruction with the same offset and the new base literal. Then new = R' + (value - R).
  str    For .data values: the NUL-terminated string at the old address equals the one at the new address, or differs
         from it by exactly the reviewed substring change of the pair's stringChanges for that old address.
  struct The module VA: the old tree's module start is FLASH + AP bytes - k with the same k-byte trailer in both
         images; the new one is FLASH + new AP bytes - k.
  copy   Copy-region callees (below FLASH): the function bytes in the copy region are identical in both images,
         at the same runtime address in the same copy-table region (by destination), so the value does not move. The
         region's source may sit at another file offset (1.0.7.22 moved it by 0x5c): link.ld holds the runtime address.

  The methods below were added for stock 1.0.6.11. Each one only applies where the methods above leave a row
  unresolved or weak, or adds votes that can only make a row disagree. Two terms:
  - Function end: the first unconditional return after the address (pop {..,pc} or bx lr outside an IT block,
    pop.w/ldm sp! with pc, ldr pc,[sp],#4), capped at 0x200 bytes. The bounded body is [address, function end).
  - T2 mask: the masked window above, plus the U bit of LDR.W (literal), plus the immediate field of the 16-bit
    ALU, load/store, ADR and SP forms, of modified-immediate, MOVW/MOVT, ADDW/SUBW, imm8/imm12 load/store,
    LDRD/STRD, VLDR and VMOV.F32, and the offsets of local branches (B, B<cond>, CBZ/CBNZ, B<cond>.W). VSTR keeps
    its offset (narrower than the spec's VLDR/VSTR, so stricter), and B<cond>.W keeps every bit but its offset.
  bounded  Only for a row whose one problem is "sig X and call Y disagree". When every signature window that alone
         names X ends past the function end, the windows are clipped at the function end (clips under 8 bytes are
         dropped) and sig is computed again. If that names Y or nothing, and the bounded body is T2-equal at Y with
         the same bounded length in the new image, the row resolves to Y; the proof prints at how many new places
         the body is T2-equal with that length, since a short body says little and the answer then rests on the
         caller votes. A window inside the function that names X leaves the row unresolved. When every window that
         alone names X is a backward one (it holds only the code before the address, which stock can move apart from
         the function by inserting code between them), nothing is clipped: the row resolves to Y when the bounded body
         is T2-equal at Y with the same bounded length and is not so at X (added for 1.0.7.22).
  tsig   When sig has no unique window: the T2-masked bounded body hits once in the old image (at the address) and
         once in the new. The answer is weak (it needs a caller vote or a corroborating edge, as above), and its
         BL/B.W pairs join the edge pool.
  t2site A caller site that no site window pairs is tried with the same windows under the T2 mask; a deciding
         window has exactly one old hit (the site) and one new hit, and all deciding windows must agree. Its votes
         join the call tally. The `call` text (n/m votes for X) counts the T1-paired votes only, so it does not
         change when t2site is disabled, and a row with no T1-paired vote has no `call` text: its votes are
         reported under t2site only, and route names say t2site.
  prefix For a link.ld, edit or ABI row that is unresolved or weak: s is the greatest old BL/B.W target with
         x - 0x400 < s < x, every row at s is resolved by sig, call, t2site or edge (not by prefix or strpool),
         x lies before the end of the bounded body from s and s' + (x - s) before the end of the one from s', and the
         T2-masked old bytes [s, x), decoded from s and landing on x, equal the new bytes at s'. The answer is
         s' + (x - s). It resolves an unresolved or weak row, and a row resolved to another address gets the
         problem "prefix disagrees".
  strpool For an unresolved code-literal value row whose lit votes all name one address c: the printable strings
         of at least 8 bytes that word loads in the old bounded body and in c's bounded body read. A string
         qualifies when it is NUL-delimited, unique in its image once digit runs are normalised, and held by one
         literal word, in both images. Two or more qualifying strings loaded in both bodies resolve the row to c,
         when the one the old body loads first is also loaded at the same instruction index from c (this pins c
         to the function start, not an instruction before or after it); a qualifying old string whose new
         counterpart is loaded outside c's body, or a first load at another index, is a problem.
  reviewed-split  The pair's reviewedSplits block (below). It runs after the known-bad check, and the known-bad
         check runs again after it.
  reviewed-entry  The pair's reviewedEntries block (below), after the reviewed splits, on the main derivation and on
         the newOnly counterpart probe alike.

  The methods below were added for stock 1.0.7.22, each with the same limits (see the functions of the same name).
  record, t2edit and callee only apply to a link.ld, edit or ABI row the methods above leave with no answer, no caller
  vote and only 'unresolved' problems, and all that apply must agree; owner only corroborates a weak signature that no
  edge corroborates; retarget only applies to a row whose one problem is "edge pool disagrees". A refusal's reason is
  printed only for a row that ends unresolved.
  record  Code reached through stored pointers (a vtable or callback record): the other code pointers of the old
         record whose functions a forward signature of 32 bytes or more places name exactly one new record at the same
         distances (at least three of them), and its word is the answer. An Entry trampoline edit decided by record,
         t2edit or callee gives its unresolved resume row the edit + 5, as the pointer vote does.
  t2edit An edit whose before ends in its only BL/B.W: that site pairs by the site windows under the T2 mask (one old
         and one new hit per deciding window, all agreeing), the new BL/B.W goes to the derived callee, and the bytes
         before it are T2-equal.
  callee A row whose bounded body holds the only old call to a resolved row, whose derived value has exactly one new
         BL/B.W site s': the answer is s' minus the same offset, when the bytes before the call are T2-equal, or, for an
         offset of at most 16 bytes, both are called function entries that push lr.
  owner  A weak signature is corroborated when the old value | 1 is a literal loaded inside the bounded body of a
         resolved row and the answer | 1 a literal loaded inside that row's derived body.
  retarget  Every other pooled edge Y comes from a matched window over an old BL to the row, and BL immediates are
         masked, so a window matches when stock calls another function there. The row resolves when its value is
         decided by a forward signature window of 32 bytes or more, no forward window of the old function matches at
         any Y, and the caller votes for it, counting each site behind a Y not otherwise counted against it, are at
         least three quarters.
  reviewed-site  The pair's reviewedSites block (below), after the reviewed entries: a call site no method places, at
         a reviewed address that the test checks is the same ordinal call to the derived callee from a resolved anchor
         row in both images.

Checks, all fatal: every universe address resolved (no conflicts, every method that applies agrees); every value in
the new tree equals the derived one at the same files and counts as the old tree (and no old value is left); every
table value equals it; universe count == count of rows checked (printed); the edits' `before` bytes match the new
image at the derived address; ABI range hashes match the new image; every known-bad row of the pair has no caller
vote for the bad value (and, where windowsDiffer is True, every forward window mismatches at the bad value) and
either is derived to its good value with at least one caller vote for it ("resolved"), or, only for an entry marked
split=True, stays unresolved with "sig X and call Y disagree" as its one problem, where Y (the callers' winning
address) is the good value without its Thumb bit, the good value has the old value's Thumb bit, and at least three
quarters of all caller votes go to Y ("split, unresolved"). The split case is a function stock split in two: the
signature finds the old first bytes in one place and every caller calls the other. It does not resolve the row: the
row stays unresolved in the rows, the JSON and the exit code (3 in --derive-only) and needs a reviewed decision. The
derivation rule (any disagreement between methods leaves a row unresolved) is the same for every row. The four
copy-region callees are unchanged and the strcmp veneer still reaches strcmp.
A newer committed table that leaves the new tree's base retires rows (the newer pair's retired block, which that
table's retireLinkld and retireEdits must equal; names only, never an address): the new tree must not hold any name on
those lists, whether or not it is a row of this pair (the old base's newOnly rows are not), nor a value the pair turned
into a retired link.ld symbol; the pair's rows among them are still derived and compared with the pair's own table.
The pair's own retired block (rows its table retires: names, and ABI ranges by old address) takes those rows out of the
universe before the derivation, so their pairings add no edge or vote to the rows that are compared; the table's
retire lists must equal the block, the table must have no row for them, and the new tree must hold none of them unless
a newOnly row carries the name. tests/stock_abi_test.py of the new tree may name the old base's ABI range starts (keys of
the older tables' reviewed changes). resume_X equals trampoline edit X + 5. A mutation check (in a temp copy, never the
repo) sets one link.ld address and one source RAM value of the new tree, and one link.ld row and one edit row of the
table, to a neighbour's value, puts retired rows back into the tree (a link.ld row and an edit of the pair, one name of
each kind that is no row of the pair, and the symbol of a value turned into a retired one; a link.ld row and an edit the
pair itself retires that no newOnly row carries), drops the newOnly row of a carried link.ld row and of a carried edit
(the name stays in the tree), and requires each to be reported (a pair that sets retiredCases fails when one of these
last four finds no row; any other pair prints that it skipped it); mutation_s3 does the same for the checks added for
1.0.7.22 (each in memory, on the table, the rows or a patched copy of the new image).

newOnly (the new tree's base-only rows, build.py check_new_only), checked again with this file's own decoder
(new_only_pins): link.ld code rows, call sites (kind bl) and entry trampolines (kind bw: the before is the new image's
4 bytes and position independent by displaced_problem, the pin from the entry is whole and unique, the entry is a BL/B.W
target ("call") or an aligned stored pointer ("pointer"), and its resume_<n> row is in the block at the entry + 5).
Each found counterpart is then put through a derivation of its own (new_only_probe): a row it resolves must resolve to
the newOnly address; an unresolved one is reported, not failed.
"""
import argparse
import bisect
from collections import Counter, defaultdict
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import zipfile

FW = Path(__file__).resolve().parents[1]
ROOT = FW.parent
FLASH = 0x10190000
RAM_LO, RAM_HI = 0x18000000, 0x1a000000
SCANNED = ('src', 'include', 'tests', 'trampolines.S', 'ImageWireFormat.h')
SELF = 'tests/rebase_independent_test.py'

# Tokens inside the scanned address windows that are not stock addresses. Each is also checked at run time to have
# no literal in either stock image, except the region bases, which are checked against the parsed copy table.
NOT_STOCK = {
    '0x10190000': 'FLASH base of the AP image (region bound, not an address in it)',
    '0x18000000': 'RAM base / .data copy destination (region bound)',
    '0x18001000': 'fake display unit in native_display_test.c',
    '0x18002000': 'fake display in native_display_test.c',
    '0x18617cb0': 'fake key in render_idle_test.c (no literal in either stock image; not a 1.0.5.5 address)',
    '0x19000000': 'fake unit in render_idle_test.c', '0x1900000c': 'fake unit field', '0x19000018': 'fake unit field',
    '0x19000100': 'fake unit in render_idle_test.c', '0x1900010c': 'fake unit field', '0x19000118': 'fake unit field',
    '0x19100000': 'fake display in render_idle_test.c', '0x191002a0': 'fake display field',
    '0x19200000': 'fake layer in render_idle_test.c', '0x19200038': 'fake layer field',
    '0x19200040': 'fake layer field',
}
# The rebase pairs, in rebase order. Stock paths, AP hashes and known-bad rows are written here in this file's own form,
# independently of build.py's STOCK_SHAPES and of the tables' `bases`. oldStock is a path inside the oldTag export;
# newStock is ('repo', path) or ('inputs', path under $TURBO_INPUTS). addedAfterOldTree: link symbols added after the
# old tree (RAM data, not code), verified by pool_context_check instead of by the old-tree universe. stringChanges:
# old .data address -> the one reviewed substring change its string may have. addedCode: link.ld code symbols added
# after the old tree -> their old-base value (Thumb bit included), reviewed on the old image; each one joins the old
# universe as a link row before the derivation, so every method re-derives it like any other code symbol. addedRam: the
# same for a RAM link.ld symbol (derived by literal votes like any RAM row; at least two votes required). addedEdits: entry
# trampolines added after the old tree -> (old address, old before), reviewed on the old image; each joins the old
# universe as an edit (kind bw) and adds resume_<name> = old + 5 as a link row, so the edit is derived like any code
# address, must be a called function entry (as addedCode) or, marked 'pointer', a stored function pointer (literal votes
# for old | 1 name the derived value | 1, and every voting load is an LDR into r1 directly followed in both images by a
# BL to one slot setter, the new BL target being the setter's signature answer), and its resume row must be the derived
# edit + 5. addedCallSites (TMG20): call-site BL retargets added after the old tree -> (old site, old before, callee),
# callee an addedCode symbol or (TMG23) an old-tree link.ld code symbol; each joins the old universe as an edit (kind bl,
# no resume row), is derived like any edit,
# and must hold call_site_check: the old before is a BL to the callee's old value, the new bytes at the derived site are
# a BL to the callee's derived value, and the masked CALL_SITE_WINDOW occurs exactly once in each image, at the old site
# and at the derived one. callSiteProbe: (old site, old before, callee old value, wrong callee old value) for
# rebase_call_site_test.py's mutation cases. addedRawEdits (TMG23): bl site edits whose own bytes changed between the
# images -> (old site, old before, callee), callee an old-tree link.ld code symbol; the old before must be whole
# instructions ending in their only BL/B.W, a BL to the callee. Each joins the old universe as an edit (kind bl, pad
# (len - 4) / 2, no resume row) and must hold raw_edit_site: the masked RAW_EDIT_CONTEXT bytes ending at the old site
# and those after the old before each occur once in each image; the first names the new site, the second the end of the
# new before, which is derived from the new image (never typed) and must end in its only BL/B.W, a BL to the callee's
# derived value. The context windows resolve the row when the derivation leaves it unresolved, or corroborate a weak
# signature from the code before the site at the same address; any other answer is a problem. The table's newBefore
# must equal the derived one (rebase_raw_edit_test.py has the mutation cases). knownBad: values known to be wrong
# upstream; `good` only cross-checks the derivation and is never used to derive anything. windowsDiffer=None asserts
# nothing about the masked windows at the bad value (native_label_create has an identical-code twin). A known-bad entry
# passes when the bad value has no caller vote and the row resolves to `good`. split=True allows one more case, for a
# function stock split in two (1.0.6.11 split the one at old 0x1057_cfc4): the row is unresolved with the signature and
# caller methods disagreeing as its only problem, the callers' winning address is `good` without its Thumb bit, `good`
# keeps the old value's Thumb bit, and at least 3/4 of all caller votes go to the winning address. The row then stays unresolved (exit 3 in --derive-only) and needs a reviewed
# decision; split never changes the derivation. An entry without split must resolve to `good`. rebase_apply counts
# value tokens in every scanned file, this one included, so a value address here is written with a digit separator.
# reviewedSplits (one entry per line): old link.ld value -> the reviewed decision for a split function. It applies to
# every link.ld row with that old value, after the known-bad check and only when all of these hold: the row's one
# problem is exactly "sig <decoy> and call <new without its Thumb bit> disagree"; its `call` text (T1 votes only)
# equals `votes`; the old bounded body has `old` = (length, sha256); the new bounded body at `new` has `newBytes` =
# (length, sha256); `new` keeps the old Thumb bit; and the edge pool holds no other new address for the old function.
# The row then resolves to `new`, and the known-bad check runs again and must find the good value. Otherwise the row
# stays unresolved and the entry is printed with the reason it did not apply.
# reviewedEntries (one entry per old edit address): old Entry trampoline address -> the reviewed new entry `new`, for a
# row the derivation resolves to `wrong` with nothing but a backward-only signature window and the one corroborating
# edge `edge` (old target, new target), and no caller vote. It applies, after the reviewed splits, to every edit row
# with that old address (the main derivation's and the newOnly probe's) only when all of these hold: the row resolved
# to `wrong` with no problem; its signature is backward windows only; it has no call or t2site record (a disabled
# t2site's "none (disabled)" is no vote; any other record is); its edge record
# is exactly that one corroboration; every old BL/B.W to the old address is a BL at one of `oldCallers`, and every new
# one to `new` a BL at one of `newCallers` (both lists complete). The row then resolves to `new`. A row that resolved to
# `wrong` but meets the entry otherwise gets a problem (so it fails), and the entry is printed with the reason.
PAIRS = {  # insertion order = rebase_apply.TABLES order
 ('1.0.5.5', '1.0.5.12'): dict(oldTag='fw/tmg9', table='baseline/rebase-1.0.5.5-to-1.0.5.12.json',
    oldStock='firmware-research/strix-1.0.5.5/stock/Strix-OS-1.0.5.5-original.zip',   # from the export
    newStock=('repo', 'firmware-research/strix-1.0.5.12/stock/Strix-OS-1.0.5.12-original.zip'),
    oldAP='b3d6d9d7a4ece97e1dbaa64fc080eb5db8a5f7c9fecf340888ebb97a9112cc6c',
    newAP='af701a6525fbf703854b3d63e757734546c20bdb5d50e246867dc6a0565713ae',
    addedAfterOldTree={'tio_imu_family'}, stringChanges={},
    knownBad={'tgr_intercept': dict(bad=0x10625941, good=0x1062c439, windowsDiffer=True)}),
 ('1.0.5.12', '1.0.6.11'): dict(oldTag='fw/tmg11', table='baseline/rebase-1.0.5.12-to-1.0.6.11.json',
    oldStock='firmware-research/strix-1.0.5.12/stock/Strix-OS-1.0.5.12-original.zip',
    newStock=('inputs', 'tmg12-emu/stock/Strix-OS-1.0.6.11-members-canonical.zip'),
    oldAP='af701a6525fbf703854b3d63e757734546c20bdb5d50e246867dc6a0565713ae', newAP='9bbf7be31ebb7f8600e6ea4bf51831a151e2af6d4eb8e6ccfcf55d67f2e71260',
    addedAfterOldTree=set(), stringChanges={0x1804_338b: (':58]', ':62]')},
    addedCode={'tio_light_latest': 0x1062_c3d5,   # F5: stock's latest-light getter
               # TMG13 PIN lock: stock calls (SYMBOLS.md / HOOKS.md of the lock RE)
               'pmu_rtc_epoch': 0x1058_6a49, 'kws_enable': 0x1055_9b75,
               'kws_disable': 0x1055_9be9, 'key_queue_flush': 0x1062_c5f1, 'ots_topic_read': 0x1062_0fcd,
               'neck_send': 0x104e_892d,   # TMG14 head motion: neck_monitor_rpmsg_ap_send_to_bth
               'tio_lv_obj_move_to_index': 0x1054_9db5,   # TMG17: LVGL lv_obj_move_to_index
               # TMG18 battery readout: MAX17335 read primitive, ship-mode test, left and right device-record getters
               'gauge_read_raw': 0x1062_83d1, 'gauge_awake': 0x1062_676d, 'gauge_dev_left': 0x1062_674d, 'gauge_dev_right': 0x1062_675d,
               'gauge_ticks': 0x1048_5c5d,   # TMG19 charge hold: NuttX clock_systime_ticks (clock() wraps it)
               'gauge_charger_type': 0x1071_b469,   # TMG20 charge limit: SetChargerType's word through its getter
               'batt_shown_level': 0x1072_1169,   # TMG20: the battery-level getter of the Batt Report
               # TMG21 font test: the font node finder (route, size, style, out) and LVGL lv_malloc
               'font_find_node': 0x1063_efb5, 'tio_lv_malloc': 0x104b_b365,
               'font_preload_reset': 0x1071_ec4d,   # TMG21: the glyph preloader's state reset
               'app_font_get': 0x106d_96ed,   # TMG22: the app font getter (size, pixel, kind, style)
               # TMG23 board: stock calls of the dashboard board (1.0.5.12 values from the board's static notes, by
               # string, call and body matches; each is derived again here like any other code symbol)
               'gmtime_r': 0x1049_91dd, 'i18n_manager': 0x106d_49b9, 'i18n_current_code': 0x106d_4a6d,
               'i18n_is_chinese': 0x1058_8251, 'stock_units_get': 0x1058_8201, 'stock_units_temp': 0x1058_8a45,
               'dashboard_manager': 0x1058_a8ed, 'fm_battery_charging': 0x1057_ea45, 'tio_lv_free': 0x104b_b3a9,
               'stock_brightness_get': 0x1063_90f9,
               # R6: the service registry getter and its find by name (a template body with twins)
               'stock_service_registry': 0x1057_bdb5, 'stock_service_find': 0x1055_ffe1,
               'tio_lv_label_set_long_mode': 0x104c_4615,   # TMG23: lv_label_set_long_mode (the old tree's dc_text_mode)
               'tio_lv_obj_update_layout': 0x1054_68dd,   # TMG23: the layout pass (inferred lv_obj_update_layout)
               # TMG23 card geometry: lv_obj_set_x, lv_obj_set_y (the two calls of lv_obj_set_pos) and lv_obj_align
               'tio_lv_obj_set_x': 0x1054_5869, 'tio_lv_obj_set_y': 0x1054_589d, 'tio_lv_obj_align_card': 0x1054_59f1,
               'tio_lv_obj_set_style_text_line_space': 0x1054_967f,   # TMG23 card pitch 18: the body's line space
               'tio_lv_obj_get_style_prop': 0x1054_82b1,   # TMG23 card guard: lv_obj_get_style_prop (the labels' font)
               # TMG23 knob paging: lv_group_get_focused, lv_group_get_editing, the display timer start, lv_label_get_text
               'tio_lv_group_get_focused': 0x1054_38b9, 'tio_lv_group_get_editing': 0x1054_3a47,
               'notif_start_display_timer': 0x1059_f225, 'tio_lv_label_get_text': 0x104c_39cd},
    addedRam={'tio_key_interceptors': 0x1975_46e4,   # TMG13: the key interceptor list head
              'tio_focus_manager': 0x196c_69f4,   # TMG17: the focus-mode manager singleton pointer
              'tio_lv_font_builtin': 0x181a_683c,   # TMG21: LVGL's built-in font (its fmt_txt callbacks)
              'stock_pref_force_sync': 0x196c_0ed0,   # TMG23 board: the preference force-sync byte
              'tio_notif_page': 0x19b3_3bf8},   # TMG23 knob paging: the Notification singleton pointer
    # TMG13 entry trampolines: role -> (old address, old before[, 'pointer']); each adds resume_<name> = old + 5 to the
    # old universe. ('pointer', arg): reached only through a stored function pointer (no BL caller), loaded into r<arg>
    # right before the BL that consumes it (the indev slot setter, or the LVGL timer constructor)
    addedEdits={'Entry trampoline can_wakeup': (0x1055_a488, '2de9f041'),
                'Entry trampoline open_remote_audio': (0x1055_dbcc, '2de9f047'),
                'Entry trampoline open_recorder': (0x1055_ccfc, 'f0b583b0'),
                'Entry trampoline screen_state': (0x1064_5d48, '2de9f041'),
                'Entry trampoline factory_reset': (0x1058_6098, 'b0b582b0', 'pointer', 0),   # reset worker timer callback
                'Entry trampoline key_read': (0x1080_a918, '002390b5', 'pointer', 1),
                'Entry trampoline wheel_read': (0x1071_caf0, '2de9f04f', 'pointer', 1),
                # TMG14: the neck rx endpoint callback, passed to rpmsg_create_ept (through an ITCM veneer) on the stack
                'Entry trampoline neck_rx': (0x104e_923c, 'b0b590b0', 'pointer', 'stack'),
                # TMG19 charge hold: the MAX17335 keep-alive (Status := 0xffdf), one BL caller (the gauge worker)
                'Entry trampoline keepalive': (0x1062_5ef0, 'f0b583b0'),
                # TMG23 board: the BoardView key handler and applyDashboardUpdate (one BL caller each in both images)
                'Entry trampoline board_event': (0x1068_a67c, 'f8b50446'),
                'Entry trampoline board_apply': (0x1068_4550, '2de9f04f')},
    addedCallSites={'Call site batt_report': (0x1072_2ec8, 'fef74ef9', 'batt_shown_level'),   # TMG20 report
                    'Call site font_preload': (0x1071_ed98, 'fff758ff', 'font_preload_reset'),   # TMG21 font test
                    'Call site font_board_bold': (0x1069_72be, '42f015fa', 'app_font_get'),   # TMG22 font fallbacks
                    # TMG23 board: the view manager key handler's setState call (callee an old-tree link symbol)
                    'Call site vm_set_state': (0x1068_53b4, 'fff7d6fe', 'nav_set_state'),
                    'Call site notif_label_font': (0x1082_958c, '9bf442f8', 'tio_lv_label_set_long_mode'),   # TMG23 card at 24 px
                    'Call site notif_geometry': (0x1082_a834, '1cf552f8', 'tio_lv_obj_update_layout'),   # TMG23 card geometry
                    'Call site notif_lift': (0x1082_a848, '1bf5d2f8', 'tio_lv_obj_align_card'),   # TMG23 card 6 px lift
                    'Call site notif_scroll_event': (0x1082_a8de, '1af5f7fc', 'stream_add_event')},   # TMG23 knob paging
    # TMG23 board: ensureBoardView's BoardView allocation (movs r0,#0xf8 + BL operator new in 1.0.5.12)
    addedRawEdits={'816-byte board allocation': (0x1068_4b6c, 'f8204df0c9f9', 'port_stock_new')},
    # the opcode-1 Batt Report call (decomp batt CHARGE-LIMIT-RE-ANSWERS.md R5.1; 1.0.5.12 site and getter by masked match)
    callSiteProbe=(0x1072_2ec8, 'fef74ef9', 0x1072_1169, 0x1071_b469),
    newTreeChanges=dict(pruneLink={'dots_getrandom', 'dots_stock_notify', 'ce_utc_time', 'ce_focus_manager',
                                   'ce_focus_enabled', 'ce_head_mode', 'ce_stock_head_notify_resume',
                                   'ce_stock_head_start_resume', 'ce_stock_head_stop_resume',
                                   'ce_stock_sys_destroy_resume'},
                        valueToLink={0x1998_9694: 'tio_launcher_global'},   # '_': not a value token for rebase_apply
                        # F7 candidate 3: code-comment values whose old address was never the function the comment
                        # names. comment_corrections() checks each against this file's own derivation and the new image.
                        commentFix={0x1060_2514: dict(derived=0x1063_1b44, new=0x104d_b610, link='stream_timer_create'),
                                    0x1073_b9c8: dict(derived=0x107c_6cc0, new=0x105f_9460,
                                                      body=(86, '4503e72442837d4f93999c6345fff93a54dd87dc70438e6b337fb31bb865caa4'))}),
    knownBad={'nav_top_app': dict(bad=0x106f4b25, good=0x106f4b59, windowsDiffer=None, split=True),
              'ce_ext_106d3310': dict(bad=0x106f4b25, good=0x106f4b59, windowsDiffer=None, split=True),
              'native_label_create': dict(bad=0x104e7234, good=0x104e587d, windowsDiffer=None)},
    reviewedSplits={
     0x1057cfc5: {'new': 0x106f4b59, 'decoy': 0x1076e518, 'votes': '9/9 votes for 0x106f4b58', 'old': (56, '9be0af4e8be1f9fd3ae2f81dd4ac21ef78d346bc2df0f1afbc62bc58e4283f32'), 'newBytes': (22, 'baf4fbe59c5c921aae141bfaf4afdb32228345a3b798b00d049eb29414c53726'), 'reason': 'nav_top_app and ce_ext_106d3310 return the top app name (const char *); stock split the old function into A (top page, 0x106f4b24) and B (calls A, then the old name lookup, 0x106f4b58); every caller calls B; the decoy (strcmp with the launcher name, returns a bool) only repeats the old head'},
    }),
 # Port to 1.0.7.22: the pair is the default once the tree is on 1.0.7.22 (pick_pair); on a 1.0.6.11 tree it runs with
 # --derive-only --pair 1.0.6.11:1.0.7.22. Both stock ZIPs are outside the repository, so oldStock is ('inputs', path)
 # too. oldTag: the 1.0.6.11 tree the port starts from (fw/tmg23, the released one, until the owner names another);
 # knownBad and reviewedSplits are empty. addedPointers / addedLoads: link.ld code symbols added after the old tree, like
 # addedCode, that are not called functions: a callback reached only through a stored pointer (pointer_proof) and a
 # pc-relative load whose literal the module reads (load_proof). retired: see derive() and retire_problems().
 # reviewedSites (one entry per old call-site edit): see reviewed_sites().
 ('1.0.6.11', '1.0.7.22'): dict(oldTag='fw/tmg23', table='baseline/rebase-1.0.6.11-to-1.0.7.22.json',
    oldStock=('inputs', 'tmg12-emu/stock/Strix-OS-1.0.6.11-members-canonical.zip'),
    newStock=('inputs', 'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip'),
    oldAP='9bbf7be31ebb7f8600e6ea4bf51831a151e2af6d4eb8e6ccfcf55d67f2e71260',
    newAP='65a125b69a6cc8dd72a9e63fb5ca2933db82ec0e29a735fe2bfdead382f836ed',
    addedAfterOldTree=set(), stringChanges={}, knownBad={},
    # S3: rows the port added to the 1.0.6.11 tree after fw/tmg23 (stock calls of the lane code and the table's two
    # addLinkld rows), each with its value in the 1.0.6.11 tree, reviewed on the 1.0.6.11 image
    addedCode={'port_stock_delete': 0x106f_1ca7,   # the stock delete that frees the old record vector (RC11)
               # ANCS / GATT client calls of the notification lane (media-v1)
               'stock_gattc_discover': 0x1080_b211, 'stock_gattc_find_by_uuid': 0x1080_b2bf,
               'stock_gattc_write': 0x1080_b36b, 'stock_gattc_subscribe': 0x1080_b40b,
               'stock_dnd_refresh': 0x106b_0053, 'stock_pack_load': 0x106f_aef1},
    addedCallSites={'Call site dnd_lottie': (0x106a_faf4, '4bf0fcf9', 'stock_pack_load'),
                    'Call site dnd_refresh_ensure': (0x106b_030e, 'fff7a0fe', 'stock_dnd_refresh')},
    # callbacks reached only through a table of function pointers (no BL caller): proof by their stored words
    addedPointers={'stock_ancs_on_disconnect': 0x1051_dc7d, 'stock_ancs_on_discover': 0x1051_ef49,
                   'stock_ancs_on_write': 0x1051_df09, 'stock_ancs_on_notify': 0x1051_ec99},
    # pc-relative loads whose literal the module reads (media_stock.c literal()): proof by the load itself
    addedLoads={'stock_ancs_cbtab_ldr': 0x1051_e81f, 'stock_ancs_slots_ldr': 0x1051_d7bd,
                'stock_ancs_dev_ldr': 0x1051_dbed},
    addedRam={'tio_view_manager_global': 0x1995_95d8},   # D16: the ViewManager singleton pointer
    # The rows this pair's table retires (names; ABI ranges by their 1.0.6.11 address), reviewed here and required to
    # equal the table's provenance.reviewed.universe lists: the carousel rows, which 1.0.7.22 has no counterpart for
    # (R6); 20 rows with a counterpart that no rule vouches for, carried as 1.0.7.22 newOnly rows (DESIGN-TABLE-R2
    # section 6); the Launcher global (D21). They are not derived (derive() says why), and the new tree and the table
    # must not hold them. stock_ancs_on_subscribe was added after fw/tmg23 and retired, so the old tree lacks it.
    retired=dict(link={'tio_launcher_global', 'native_snap', 'native_unregister_wheel', 'resume_wheel', 'resume_names',
                       'resume_dots', 'resume_delete_dots', 'resume_lottie', 'resume_app_id', 'resume_refresh_label',
                       'resume_show', 'resume_hide', 'resume_destroy', 'resume_event', 'resume_wheel_read', 'stock_ctor',
                       'native_wake_overlay', 'stock_ancs_on_subscribe', 'stock_app_open', 'tgr_indev_driver',
                       'tio_lv_image_get_src', 'dashboard_snapshot'},
                 edits={'Entry trampoline wheel', 'Entry trampoline names', 'Entry trampoline dots',
                        'Entry trampoline delete_dots', 'Entry trampoline lottie', 'Entry trampoline refresh_label',
                        'Entry trampoline app_id', 'Menu replacement frame_start', 'Menu replacement frame_index',
                        'Menu replacement label_frame', 'Menu replacement label_index', 'Menu replacement indicator',
                        'Menu replacement frame', 'Menu replacement render_slide', 'Carousel item count 7 to 13',
                        'Entry trampoline show', 'Entry trampoline hide', 'Entry trampoline destroy',
                        'Entry trampoline event', 'Entry trampoline wheel_read',
                        'Initialize tail after new stock constructor', 'Call site board_show',
                        'Initialize board tail after stock constructor'},
                 abi={0x106a_44aa, 0x106a_50e0, 0x106a_4450, 0x106a_4fd6},
                 notInOldTree={'stock_ancs_on_subscribe'}),
    # O14 of the 1.0.7.22 table design: the menu hide entry, in a class 1.0.7.22 rewrote. Its two callers' windows pair
    # in neither image, and the only answer is a backward-only window "corroborated" by one edge to a callee with 6580
    # BL callers. The real entry is the target of both new callers (MANAGER-STEP4 2.1: the second follows the
    # open-state test); it is carried as a 1.0.7.22 newOnly row (DESIGN-TABLE-R2 section 6).
    reviewedEntries={0x106a_5234: dict(new=0x1071_0c12, wrong=0x10a2_5294, edge=(0x106f_16c8, 0x1077_0860),
                                       oldCallers=(0x106a_188e, 0x106a_1ec8), newCallers=(0x1070_cd8e, 0x1070_d71c),
                                       reason='the menu hide entry: both 1.0.7.22 BL callers target it')},
    # one row of this pair is decided by bounded_back (tio_lv_group_get_editing at S3), so mutation_s3's bounded cases
    # must run: a pair with boundedBack fails when no row is decided that way
    boundedBack=True,
    # the pair retires link.ld rows and edits, and the new tree's newOnly block (S4) carries some of each kind and not
    # others, so mutation's four retired-row cases (a carried row's newOnly row dropped, an uncarried row put back, for
    # a link.ld row and an edit) must run: a pair with retiredCases fails when one of them finds no row
    retiredCases=True,
    # S3: two call sites in functions 1.0.7.22 changed, which no method here places (no window pairs them, a call site has
    # no caller); see reviewed_sites. The ordinal is counted from the anchor row towards the site.
    reviewedSites={0x106a_36dc: dict(new=0x1070_eeb0, anchor='Entry trampoline vm_event', ordinal=1,
                                     reason="the view manager key handler's set-state call: the first call to "
                                            'nav_set_state after the handler entry in both images (DESIGN-TABLE-R2 1.4 '
                                            'class 2; board-emu-v2-check, music-runtime-v1-check)'),
                   0x108c_3494: dict(new=0x109d_b330, anchor='Call site notif_lift', ordinal=1,
                                     reason="the card align step's layout-pass call: the last call to "
                                            'tio_lv_obj_update_layout before the lift call in both images (class 4; '
                                            'notif-v1-check)')}),
}
TEST_METHODS = ('bounded', 'tsig', 't2site', 'prefix', 'strpool', 'reviewed-split', 'reviewed-entry', 'record', 't2edit',
                'callee', 'owner', 'retarget', 'reviewed-site')
COPY_CALLEES = ('memcpy', 'memset', 'strcmp', 'strlen')
STRCMP_VENEER = 'ce_ext_10941968'

SIG_WINDOWS = ((0, 32), (0, 48), (0, 64), (-16, 16), (-32, 32), (-32, 0), (-64, 0), (0, 24), (0, 16))
SITE_WINDOWS = ((-16, 20), (-24, 28), (-32, 36), (-12, 16), (-8, 12), (0, 24), (-24, 4))


# ---------------------------------------------------------------- image and Thumb-2 decoding

class Image:
    def __init__(self, raw, name):
        self.raw, self.name, self.end = raw, name, FLASH + len(raw)
        self.tables = copy_tables(raw)
        self._branches = None
        self._words = None
        self._literal_blocks = {}   # literal_loads: 4 KB block -> its pc-relative loads (raw is bytes and never changes)
        self._occurrences = {}      # occurrences: anchor bytes -> every position in raw

    def has(self, va, n=1):
        return FLASH <= va and va + n <= self.end

    def h(self, va):
        return struct.unpack_from('<H', self.raw, va - FLASH)[0]

    def w(self, va):
        return struct.unpack_from('<I', self.raw, va - FLASH)[0]

    def file_of(self, runtime):
        """File offset of a runtime address in a copied region (copy region, .data), or of a flash address."""
        for s, e, d in self.tables:
            if d <= runtime < d + (e - s):
                return s - FLASH + runtime - d
        if self.has(runtime):
            return runtime - FLASH
        return None

    def region(self, dst):
        return next((s, e, d) for s, e, d in self.tables if d == dst)

    def code_end(self):
        """Literal votes skip the .data source (initialised data, not code)."""
        s, e, d = self.region(RAM_LO)
        return s, e

    def branch_sites(self):
        """target -> [site] for every even position that decodes as BL or B.W (T4)."""
        if self._branches is None:
            idx = defaultdict(list)
            raw = self.raw
            for m in re.finditer(rb'(?=[\x00-\xff][\xf0-\xf7][\x00-\xff][\x90-\xbf\xd0-\xff])', raw, re.S):
                i = m.start()
                if i & 1:
                    continue
                b = branch(self, FLASH + i)
                if b:
                    idx[b[1]].append(FLASH + i)
            self._branches = idx
        return self._branches

    def word_sites(self, value):
        if self._words is None:
            self._words = defaultdict(list)
            ds, de = self.code_end()
            for i in range(0, len(self.raw) - 3, 4):
                if ds - FLASH <= i < de - FLASH:
                    continue
                v = struct.unpack_from('<I', self.raw, i)[0]
                if RAM_LO <= v < RAM_HI or FLASH <= v < self.end:
                    self._words[v].append(FLASH + i)
        return self._words.get(value, [])


def copy_tables(raw):
    """(src, src_end, dst) word triples of the start-up copy table, from the first 4 KiB."""
    out = []
    end = FLASH + len(raw)
    for i in range(0, 0x1000 - 8, 4):
        s, e, d = struct.unpack_from('<3I', raw, i)
        if FLASH <= s < e <= end and e - s >= 0x1000 and not (FLASH <= d < end) and d % 4 == 0 and \
                (d < FLASH or RAM_LO <= d < 0x40000000):
            out.append((s, e, d))
    return out


def is32(hw):
    return (hw >> 11) in (0x1d, 0x1e, 0x1f)


def branch(img, pc):
    """('bl'|'b.w', even target) for a 32-bit BL or B.W (T4) at pc, else None."""
    if not img.has(pc, 4):
        return None
    h1, h2 = img.h(pc), img.h(pc + 2)
    if (h1 >> 11) != 0x1e:
        return None
    if (h2 & 0xd000) == 0xd000:
        kind = 'bl'
    elif (h2 & 0xd000) == 0x9000:
        kind = 'b.w'
    else:
        return None
    s = (h1 >> 10) & 1
    i1 = 1 - (((h2 >> 13) & 1) ^ s)
    i2 = 1 - (((h2 >> 11) & 1) ^ s)
    imm = (s << 24) | (i1 << 23) | (i2 << 22) | ((h1 & 0x3ff) << 12) | ((h2 & 0x7ff) << 1)
    if s:
        imm -= 1 << 25
    return kind, pc + 4 + imm


def literal_ref(img, pc):
    """(target, size, instruction length) for a pc-relative load at pc, else None."""
    if not img.has(pc, 2):
        return None
    h1 = img.h(pc)
    base = (pc + 4) & ~3
    if (h1 & 0xf800) == 0x4800:
        return base + (h1 & 0xff) * 4, 4, 2
    if not is32(h1) or not img.has(pc, 4):
        return None
    h2 = img.h(pc + 2)
    up = (h1 >> 7) & 1
    if (h1 & 0xff7f) == 0xf85f:                           # LDR.W (literal)
        imm = h2 & 0xfff
        return base + (imm if up else -imm), 4, 4
    if (h1 & 0xfe7f) == 0xe85f and (h1 & 0x0100):          # LDRD (literal), P=1
        imm = (h2 & 0xff) * 4
        return base + (imm if up else -imm), 8, 4
    if (h1 & 0xff3f) == 0xed1f and (h2 & 0x0e00) == 0x0a00:  # VLDR (literal)
        imm = (h2 & 0xff) * 4
        return base + (imm if up else -imm), (8 if h2 & 0x100 else 4), 4
    return None


def is_return(img, pc):
    """An unconditional return when not in an IT block: pop {..,pc}, bx lr, pop.w/ldm sp! with pc, ldr pc,[sp],#4."""
    h1 = img.h(pc)
    if (h1 & 0xff00) == 0xbd00 or h1 == 0x4770:
        return True
    if is32(h1) and img.has(pc, 4):
        h2 = img.h(pc + 2)
        return (h1 == 0xe8bd and h2 & 0x8000 != 0) or (h1 == 0xf85d and h2 == 0xfb04)
    return False


def fn_end(img, x, cap=0x200):
    """End of the bounded body from x: just after the first unconditional return outside an IT block, at most
    x + cap (and never past the image)."""
    pc, in_it = x, 0
    while pc < x + cap and img.has(pc, 2):
        h1 = img.h(pc)
        size = 4 if is32(h1) else 2
        if not img.has(pc, size):
            break
        if in_it:
            in_it -= 1
        elif (h1 & 0xff00) == 0xbf00 and h1 & 0xf:                 # IT: the next 4 - (trailing zeros of mask)
            mask = h1 & 0xf
            in_it = 4 - (mask & -mask).bit_length() + 1
        elif is_return(img, pc):
            return pc + size
        pc += size
    return min(pc, x + cap)


def t2_keep(h1, h2=None):
    """The T2 keep mask (little-endian bytes) of one instruction that is neither a BL/B.W nor a literal load: its
    immediate field or local branch offset cleared. None when the instruction has neither. h2 is None for a
    16-bit instruction."""
    if h2 is None:
        if (h1 & 0xe000) == 0x6000 or (h1 & 0xf000) == 0x8000:        # LDR/STR(B) imm5, LDRH/STRH imm5
            k = 0xf83f
        elif (h1 & 0xf000) == 0x9000:                                   # LDR/STR sp-relative imm8
            k = 0xff00
        elif (h1 & 0xe000) == 0x2000:                                   # MOVS/CMP/ADDS/SUBS imm8
            k = 0xff00
        elif (h1 & 0xfc00) == 0x1c00:                                   # ADDS/SUBS imm3
            k = 0xfe3f
        elif (h1 & 0xf000) == 0xa000:                                   # ADR, ADD rd,sp,#imm8
            k = 0xff00
        elif (h1 & 0xff00) == 0xb000:                                   # ADD/SUB sp,#imm7
            k = 0xff80
        elif h1 < 0x1800 and h1 & 0x07c0:                               # LSL/LSR/ASR #imm5
            k = 0xf83f
        elif (h1 & 0xf800) == 0xe000:                                   # B (local)
            k = 0xf800
        elif (h1 & 0xf000) == 0xd000 and (h1 & 0x0e00) != 0x0e00:       # B<cond> (local)
            k = 0xff00
        elif (h1 & 0xf500) == 0xb100:                                   # CBZ/CBNZ (local)
            k = 0xfd07
        else:
            return None
        return k.to_bytes(2, 'little')
    k1, k2 = 0xffff, 0xffff
    if (h1 & 0xfff0) in (0xf880, 0xf890, 0xf8a0, 0xf8b0, 0xf8c0, 0xf8d0) and (h1 & 0xf) != 0xf:
        k2 = 0xf000                                                     # LDR/STR(B/H).W imm12
    elif (h1 & 0xff00) == 0xf800 and (h1 & 0xf0) <= 0x50 and (h1 & 0xf) != 0xf and h2 & 0x0800:
        k2 = 0xff00                                                     # LDR/STR(B/H) imm8 (T4 forms)
    elif (h1 & 0xfe40) == 0xe840 and (h1 & 0xf) != 0xf:
        k2 = 0xff00                                                     # LDRD/STRD imm8
    elif (h1 & 0xfa00) == 0xf000 and not h2 & 0x8000:
        k1, k2 = 0xfbff, 0x8f00                                         # modified immediate
    elif (h1 & 0xfb50) == 0xf240 and not h2 & 0x8000:
        k1, k2 = 0xfbf0, 0x8f00                                         # MOVW/MOVT
    elif (h1 & 0xfb00) == 0xf200 and not h2 & 0x8000:
        k1, k2 = 0xfbff, 0x8f00                                         # ADDW/SUBW (and ADR.W)
    elif (h1 & 0xff30) == 0xed10 and (h2 & 0x0e00) == 0x0a00:
        k2 = 0xff00                                                     # VLDR
    elif (h1 & 0xffb0) == 0xeeb0 and (h2 & 0x0ef0) == 0x0a00:
        k1, k2 = 0xfff0, 0xfff0                                         # VMOV.F32 #imm
    elif (h1 & 0xf800) == 0xf000 and (h2 & 0xd000) == 0x8000 and ((h1 >> 6) & 0xe) != 0xe:
        k1, k2 = 0xfbc0, 0xd000                                         # B<cond>.W (local): S, imm6, J1, J2, imm11
    else:
        return None
    return k1.to_bytes(2, 'little') + k2.to_bytes(2, 'little')


def masked_window(img, start, end, t2=False):
    """(bytes, keep masks, edges[(offset, kind, target)], loads[offset]) for [start, end) decoded from start.
    t2=True also applies the T2 mask (see the methods above)."""
    return walk_window(img, start, end, t2)[:4]


def literal_loads(img, lo, hi):
    """(q, literal_ref(img, q)) for every even q in [lo, hi) where literal_ref is not None, in ascending q. Each 4 KB
    block is decoded once per image (FLASH is block-aligned, so a block's even positions are the even q)."""
    out = []
    for block in range(lo >> 12, ((hi - 1) >> 12) + 1 if hi > lo else lo >> 12):
        entries = img._literal_blocks.get(block)
        if entries is None:
            entries = img._literal_blocks[block] = [(q, r) for q in range(block << 12, (block + 1) << 12, 2)
                                                    for r in (literal_ref(img, q),) if r]
        out.extend(e for e in entries if lo <= e[0] < hi)
    return out


def walk_window(img, start, end, t2=False):
    """masked_window, plus the address where the instruction walk stopped (end itself when it lands there)."""
    lits = set()
    for q, r in literal_loads(img, max(FLASH, start - 4096) & ~1, start):   # pools after the window start, loaded from before it
        if start - 8 < r[0] < end:
            lits.update(range(r[0], r[0] + r[1]))
    data = img.raw[start - FLASH:end - FLASH]
    keep = bytearray(b'\xff' * len(data))
    edges, loads = [], []
    pc = start
    while pc < end:
        if pc in lits:
            for k in range(pc, min(pc + 4, end)):
                keep[k - start] = 0
            pc += 4
            continue
        h1 = img.h(pc)
        r = literal_ref(img, pc)
        if r:
            lits.update(range(r[0], r[0] + r[1]))
            loads.append(pc - start)
            if r[2] == 2:
                keep[pc - start] = 0                               # imm8
            elif pc + 3 < end:
                keep[pc + 2 - start] = 0                           # imm12 / imm8 low byte
                keep[pc + 3 - start] &= 0xf0 if (h1 & 0xff7f) == 0xf85f else 0xff
            if t2 and (h1 & 0xff7f) == 0xf85f:
                keep[pc - start] &= 0x7f                           # T2: the U bit of LDR.W (literal)
        if is32(h1):
            b = branch(img, pc)
            if b:
                edges.append((pc - start, b[0], b[1]))
                keep[pc - start] = 0
                if pc + 1 < end:
                    keep[pc + 1 - start] &= 0xf8
                if pc + 2 < end:
                    keep[pc + 2 - start] = 0
                if pc + 3 < end:
                    keep[pc + 3 - start] &= 0xd0
            elif t2 and not r and img.has(pc, 4):
                m = t2_keep(h1, img.h(pc + 2))
                for k in range(4 if m else 0):
                    if pc + k < end:
                        keep[pc + k - start] &= m[k]
            pc += 4
        else:
            m = t2_keep(h1) if t2 and not r else None
            for k in range(2 if m else 0):
                if pc + k < end:
                    keep[pc + k - start] &= m[k]
            pc += 2
    for a in lits:
        if start <= a < end:
            keep[a - start] = 0
    return data, bytes(keep), edges, loads, pc


def occurrences(img, anchor):
    """Every position of anchor in img.raw (overlapping ones too), ascending; found once per image and anchor."""
    found = img._occurrences.get(anchor)
    if found is None:
        found, at = [], -1
        while True:
            at = img.raw.find(anchor, at + 1)
            if at < 0:
                break
            found.append(at)
        found = img._occurrences[anchor] = tuple(found)
    return found


def search(img, data, keep):
    """Even positions in img where data matches under keep."""
    runs, i = [], 0
    while i < len(data):
        if keep[i] == 0xff:
            j = i
            while j < len(data) and keep[j] == 0xff:
                j += 1
            runs.append((j - i, i))
            i = j
        else:
            i += 1
    if not runs:
        return None
    length, off = max(runs)
    if length < 4 or sum(bin(k).count('1') for k in keep) < 8 * min(16, len(data) // 2):
        return None
    raw, hits = img.raw, []
    for at in occurrences(img, data[off:off + length]):
        p = at - off
        if p < 0 or p & 1 or p + len(data) > len(raw):
            continue
        if all(((raw[p + k] ^ data[k]) & keep[k]) == 0 for k in range(len(data)) if keep[k]):
            hits.append(FLASH + p)
    return hits


CALL_SITE_WINDOW = (-8, 12)   # addedCallSites: the masked window around the site that must occur once in each image


def call_site_check(old, new, at, nat, before, callee_old, callee_new):
    """addedCallSites: problems of a call-site BL retarget (empty when it holds). at / nat: the old site and the derived
    new site; before: the old 4 bytes (hex); callee_old / callee_new: the callee's old and derived values."""
    out = []
    if not old.has(at, 4) or old.raw[at - FLASH:at - FLASH + 4].hex() != before:
        out.append('the old image does not hold %s at %s' % (before, hex(at)))
    for img, pc, callee, side in ((old, at, callee_old, 'old'), (new, nat, callee_new, 'new')):
        b = branch(img, pc) if pc is not None else None
        if not b or b[0] != 'bl':
            out.append('the %s site %s is not a BL' % (side, hex(pc) if pc is not None else 'None'))
        elif callee is None or b[1] != callee & ~1:
            out.append('the %s BL at %s goes to %s, not to the callee %s' % (side, hex(pc), hex(b[1]),
                                                                            hex(callee & ~1) if callee is not None else 'None'))
    s, e = at + CALL_SITE_WINDOW[0], at + CALL_SITE_WINDOW[1]
    data, keep, _, _ = masked_window(old, s, e) if old.has(s, e - s) else (b'', b'', [], {})
    for img, want, side in ((old, at, 'old'), (new, nat, 'new')):
        hits = [h - CALL_SITE_WINDOW[0] for h in (search(img, data, keep) or [])] if data else []
        if hits != [want]:
            out.append('the masked window at %s occurs %d times in the %s image (%s), not once at %s' % (
                hex(at), len(hits), side, ', '.join(hex(h) for h in hits[:4]) or 'none', hex(want) if want is not None else 'None'))
    return out


RAW_EDIT_CONTEXT = 16   # addedRawEdits: masked context bytes on each side of the site that must pair once per image


def raw_edit_before(img, pc, limit, callee):
    """addedRawEdits: the length of the before at pc, decoded from pc: whole instructions up to and including the first
    BL/B.W, which must be a BL to callee (Thumb bit ignored) and come after at least one other instruction, within limit
    bytes. None when that does not hold."""
    q, count = pc, 0
    while q < pc + limit and img.has(q, 2):
        b = branch(img, q) if is32(img.h(q)) else None
        if b:
            return q + 4 - pc if b[0] == 'bl' and b[1] == callee & ~1 and count and q + 4 <= pc + limit else None
        q, count = q + (4 if is32(img.h(q)) else 2), count + 1
    return None


def raw_edit_site(old, new, at, before, callee_old, callee_new):
    """addedRawEdits: (new site, new before hex, problems) of a raw site edit, from the two images alone. before: the old
    bytes (hex), which the old image must hold at the old site. The masked
    RAW_EDIT_CONTEXT bytes that end at the old site, decoded from at - RAW_EDIT_CONTEXT and landing exactly on it, must
    occur once in each image (ending at the old site and at the new one); the masked bytes from at + before_len (at
    least 12) once in each image (the new before ends where they start); the new before, [new site, that start), must be
    whole instructions ending in their only BL/B.W, a BL to the callee's derived new value, as the old one is to the
    callee's old value."""
    out, nat, nb = [], None, None
    before_len = len(before) // 2
    if not old.has(at, before_len) or old.raw[at - FLASH:at - FLASH + before_len].hex() != before:
        out.append('the old image does not hold %s at %s' % (before, hex(at)))
    if raw_edit_before(old, at, before_len, callee_old) != before_len:
        out.append('the old before at %s is not whole instructions ending in a BL to %s' % (hex(at), hex(callee_old & ~1)))
    s = at - RAW_EDIT_CONTEXT
    data, keep, _, _, stop = walk_window(old, s, at)
    if stop != at:
        out.append('the context before %s does not decode to whole instructions ending there' % hex(at))
    else:
        oh, nh = search(old, data, keep) or [], search(new, data, keep) or []
        if oh != [s] or len(nh) != 1:
            out.append('the masked context before %s occurs %d times in the old image and %d in the new, not once each' % (hex(at), len(oh), len(nh)))
        else:
            nat = nh[0] + RAW_EDIT_CONTEXT
    a = at + before_len
    data, keep, _, _, stop = walk_window(old, a, a + RAW_EDIT_CONTEXT)
    k = stop - a if stop <= a + RAW_EDIT_CONTEXT else RAW_EDIT_CONTEXT - (stop - a - RAW_EDIT_CONTEXT)
    data, keep = data[:k], keep[:k]
    if k < 12:
        out.append('the context after %s keeps %d bytes of whole instructions, not at least 12' % (hex(a), k))
    elif nat is not None:
        oh, nh = search(old, data, keep) or [], search(new, data, keep) or []
        if oh != [a] or len(nh) != 1:
            out.append('the masked context after %s occurs %d times in the old image and %d in the new, not once each' % (hex(a), len(oh), len(nh)))
        elif not 0 < nh[0] - nat <= 16 or raw_edit_before(new, nat, nh[0] - nat, callee_new or 0) != nh[0] - nat or callee_new is None:
            out.append('the new bytes %s..%s are not whole instructions ending in their only BL/B.W, a BL to the callee %s' % (
                hex(nat), hex(nh[0]), hex(callee_new & ~1) if callee_new is not None else 'None'))
        else:
            nb = new.raw[nat - FLASH:nh[0] - FLASH].hex()
    return (nat if not out else None), nb, out


NEW_ONLY_PIN = 16   # newOnly: pinned bytes per code row and per call-site context window, at least (as build.py)
NEW_ONLY_SYNC = range(16, 258, 2)   # newOnly: decode distances before a window that must all land on its start


def lands(img, pc, end):
    """Where a linear Thumb decode from pc first reaches or passes end (this file's is32)."""
    while pc < end:
        pc += 4 if is32(img.h(pc)) else 2
    return pc


def displaced_problem(img, pc, end):
    """newOnly entry trampolines, with this file's own decoder: why the bytes [pc, end) would not run the same once a
    trampoline runs them in the module (None when they would). The walk must land on end, and no instruction may
    branch (BL/B.W by branch(); BLX and B<cond>.W; B, B<cond>, CBZ/CBNZ, BX/BLX, IT), read the PC (a pc-relative load by
    literal_ref(); any other load or store based on the PC; ADR, ADR.W; a 16-bit ADD, CMP or MOV with the PC; TBB/TBH)
    or load it (LDR pc, POP or LDM with pc)."""
    q = pc
    while q < end:
        h1 = img.h(q)
        if is32(h1):
            if q + 4 > end:
                return 'end inside the 32-bit instruction at %s' % hex(q)
            h2 = img.h(q + 2)
            if branch(img, q) or ((h1 & 0xf800) == 0xf000 and (h2 & 0xd000) == 0xc000) or \
                    ((h1 & 0xf800) == 0xf000 and (h2 & 0xd000) == 0x8000 and ((h1 >> 6) & 0xe) != 0xe):
                return 'branch at %s' % hex(q)
            if literal_ref(img, q) or ((h1 & 0xf) == 0xf and ((h1 & 0xfe00) == 0xf800 or (h1 & 0xfe40) in (0xe800, 0xe840)
                                                            or ((h1 & 0xee00) == 0xec00 and (h1 & 0xefe0) != 0xec40))) or \
                    ((h1 & 0xfbff) in (0xf20f, 0xf2af) and not h2 & 0x8000) or ((h1 & 0xfff0) == 0xe8d0 and (h2 & 0xffe0) == 0xf000):
                return 'read the PC at %s' % hex(q)
            if ((h1 & 0xfff0) in (0xf8d0, 0xf850) and h2 >> 12 == 15) or ((h1 & 0xffd0) in (0xe890, 0xe910) and h2 & 0x8000):
                return 'load the PC at %s' % hex(q)
            q += 4
            continue
        if (h1 & 0xf800) == 0xe000 or ((h1 & 0xf000) == 0xd000 and ((h1 >> 8) & 0xf) < 0xe) or (h1 & 0xf500) == 0xb100 or \
                (h1 & 0xff00) == 0x4700 or ((h1 & 0xff00) == 0xbf00 and h1 & 0xf):
            return 'branch at %s' % hex(q)
        if literal_ref(img, q) or (h1 & 0xf800) == 0xa000 or \
                ((h1 & 0xfc00) == 0x4400 and (((h1 >> 3) & 0xf) == 15 or (((h1 >> 4) & 8) | (h1 & 7)) == 15)):
            return 'read the PC at %s' % hex(q)
        if (h1 & 0xff00) == 0xbd00:
            return 'load the PC at %s' % hex(q)
        q += 2
    return None if q == end else 'end inside the instruction before %s' % hex(end)


def stored_words(img, value):
    """Every 4-byte aligned VA of img that holds the word value, the .data source included (word_sites skips it)."""
    out, word = [], struct.pack('<I', value)
    at = img.raw.find(word)
    while at >= 0:
        if at % 4 == 0:
            out.append(FLASH + at)
        at = img.raw.find(word, at + 1)
    return out


def new_only_pins(old, new, rows, link, edits, new_ap):
    """newOnly (build.py check_new_only), checked here with this file's own decoder and masks: problems (empty when the
    block holds). rows: the block; link: the new tree's link.ld {symbol: address}; edits: its edits by role; new_ap: the
    pair's pinned new AP hash. Each code row is in link.ld at its address, its pinned bytes (at least NEW_ONLY_PIN) are
    the new image's and occur exactly once in it under the masked window (BL/B.W displacements, pc-relative load
    offsets and the pool words they read), and are whole instructions from an instruction start (the walk ends exactly
    at the window's end, and a linear decode from every distance in NEW_ONLY_SYNC before it lands on its start); each
    call site (kind bl) is its entry in edits, a BL there to its callee's link.ld address, with both context windows
    pinned, whole and unique the same way, at the site; each entry trampoline (kind bw) is its entry in edits with pad
    0, its before the new image's 4 bytes and position independent (displaced_problem), its pin from the entry whole and
    unique the same way, its entry a BL/B.W target ("call") or an aligned stored word entry | 1 ("pointer"), and its
    resume_<n> row in the block at the entry + 5; each row has a counterpart, an `old` one has its oldBytes in the old
    image (even for an entry), and routes, where given, are at least two distinct strings (build.py decides where they
    are required)."""
    out = []
    if rows.get('stockAP') != new_ap or hashlib.sha256(new.raw).hexdigest() != new_ap:
        out.append('newOnly stockAP %s is not the pinned new AP' % rows.get('stockAP'))

    def unique(start, data, what):
        if not new.has(start, len(data)) or new.raw[start - FLASH:start - FLASH + len(data)] != data or len(data) < NEW_ONLY_PIN:
            out.append('newOnly %s: the pinned %d bytes are not the new image\'s at %s (at least %d)' % (what, len(data), hex(start), NEW_ONLY_PIN))
            return
        mdata, keep, _, _, stop = walk_window(new, start, start + len(data))
        if stop != start + len(data) or lands(new, start, start + len(data)) != start + len(data):
            out.append('newOnly %s: the pinned %d bytes at %s end inside an instruction' % (what, len(data), hex(start)))
            return
        missed = [k for k in NEW_ONLY_SYNC if lands(new, start - k, start) != start]
        if missed:
            out.append('newOnly %s: the pin at %s starts inside an instruction (%d of %d decodes step over it)' % (
                what, hex(start), len(missed), len(NEW_ONLY_SYNC)))
            return
        hits = search(new, mdata, keep)
        if hits != [start]:
            out.append('newOnly %s: the masked pin occurs %s in the new image, not once at %s' % (
                what, 'too weakly to search' if hits is None else '%d times' % len(hits), hex(start)))

    def counterpart(name, c, entry=False):
        if isinstance(c, dict) and set(c) == {'none'} and isinstance(c['none'], str) and c['none'].strip():
            return
        if not (isinstance(c, dict) and {'old', 'oldBytes', 'refusedBy'} <= set(c) <= {'old', 'oldBytes', 'refusedBy', 'routes'}
                and str(c['refusedBy']).strip()):
            out.append('newOnly %s: no valid counterpart field' % name)
            return
        routes = c.get('routes')
        if 'routes' in c and not (isinstance(routes, list) and all(isinstance(x, str) and x.strip() for x in routes) and
                                  len({' '.join(x.split()).lower() for x in routes}) >= 2):
            out.append('newOnly %s: its routes are not two or more distinct strings' % name)
        at, (n, digest) = int(c['old'], 16) & ~1, c['oldBytes']
        if entry and int(c['old'], 16) & 1:
            out.append('newOnly %s: an entry\'s counterpart %s is odd' % (name, c['old']))
        if n < NEW_ONLY_PIN or not old.has(at, n) or hashlib.sha256(old.raw[at - FLASH:at - FLASH + n]).hexdigest() != digest:
            out.append('newOnly %s: oldBytes do not hold at %s in the old image' % (name, c['old']))

    for r in rows.get('linkld', []):
        a = int(r['address'], 16)
        if link.get(r['symbol']) != a or not a & 1:
            out.append('newOnly %s: link.ld has %s, the block %s' % (r['symbol'], hex(link.get(r['symbol']) or 0), r['address']))
        unique(a & ~1, bytes.fromhex(r['bytes']), r['symbol'])
        counterpart(r['symbol'], r.get('counterpart'))
    block_link = {r['symbol']: int(r['address'], 16) for r in rows.get('linkld', [])}
    for r in rows.get('edits', []):
        a, e = int(r['address'], 16), edits.get(r['role'])
        if 'entry' in r:
            role = r['role']
            if not role.startswith('Entry trampoline ') or e is None or e.get('kind') != 'bw' or r['pad'] != 0 or \
                    any(e.get(k) != r[k] for k in ('offset', 'address', 'before', 'pad')):
                out.append('newOnly edit %r is not its edit (an Entry trampoline, kind bw, pad 0)' % role)
            if a & 1 or not new.has(a, 4) or new.raw[a - FLASH:a - FLASH + 4].hex() != r['before']:
                out.append('newOnly edit %r: the before is not the new image\'s 4 bytes at %s' % (role, r['address']))
            else:
                why = displaced_problem(new, a, a + 4)
                if why:
                    out.append('newOnly edit %r: the displaced bytes would %s' % (role, why))
            unique(a & ~1, bytes.fromhex(r['bytes']), 'edit %r' % role)
            resume = 'resume_' + role.removeprefix('Entry trampoline ')
            if block_link.get(resume) != a + 5:
                out.append('newOnly edit %r: the block has no %s at %s' % (role, resume, hex(a + 5)))
            proof = {'call': lambda: new.branch_sites().get(a & ~1), 'pointer': lambda: stored_words(new, a | 1)}.get(r['entry'])
            if proof is None or not proof():
                out.append('newOnly edit %r: no %r entry proof at %s (call: a BL/B.W to it; pointer: an aligned word = it | 1)' % (
                    role, r['entry'], r['address']))
            counterpart(role, r.get('counterpart'), entry=True)
            continue
        if e is None or any(e.get(k) != r[k] for k in ('offset', 'address', 'before', 'pad')) or e.get('kind') != 'bl':
            out.append('newOnly edit %r is not its edit (kind bl)' % r['role'])
        b, callee = branch(new, a), link.get(r['callee'])
        if new.raw[a - FLASH:a - FLASH + 4].hex() != r['before'] or not b or b[0] != 'bl' or callee is None or b[1] != callee & ~1:
            out.append('newOnly edit %r: not a BL to %s at %s' % (r['role'], r['callee'], r['address']))
        ahead, after = (bytes.fromhex(x) for x in r['context'])
        unique(a - len(ahead), ahead, 'edit %r context before' % r['role'])
        unique(a + 4, after, 'edit %r context after' % r['role'])
        counterpart(r['role'], r.get('counterpart'))
    return out


def new_only_check(old_fw, new_fw, old, new, cfg, abi, disabled):
    """newOnly of the new tree: (problems, report lines). new_only_pins, then new_only_probe."""
    spec = json.loads((new_fw/'build-inputs.json').read_text())
    rows = spec.get('newOnly')
    if rows is None:
        return [], []
    link = {m.group(1): int(m.group(2), 16) for m in LINK_SYMBOL.finditer((new_fw/'link.ld').read_text())}
    out = new_only_pins(old, new, rows, link, {e['role']: e for e in spec['edits']}, cfg['newAP'])
    more, lines = new_only_probe(old_fw, old, new, cfg, abi, disabled, rows)
    return out + more, lines


def new_only_probe(old_fw, old, new, cfg, abi, disabled, rows):
    """Each recorded counterpart of the newOnly block `rows` is put through a derivation of its own (a second run of
    derive with those rows added as addedCode, addedEdits and addedCallSites, so no row of the main derivation changes;
    the pair's reviewedEntries apply to it as to the main one): a row it resolves must resolve to the newOnly address;
    an unresolved one is reported as such (the reason the row is newOnly). A link.ld row keeps its symbol as its probe
    name unless the old tree's link.ld has that symbol (a row carried from the old table), then 'newOnly <symbol>'; a
    call site is probed as 'Call site newOnly <role>', an entry trampoline as 'Entry trampoline newOnly <n>' (derive
    takes them by those prefixes). Returns (problems, report lines)."""
    old_link = {m.group(1) for m in LINK_SYMBOL.finditer((old_fw/'link.ld').read_text())}
    found = [r for r in rows['linkld'] + rows['edits'] if 'old' in r.get('counterpart', {})]
    code, entries, sites, probes, renamed = {}, {}, {}, {}, {}
    for r in found:
        at = int(r['counterpart']['old'], 16)
        if 'symbol' in r:
            name = renamed[r['symbol']] = 'newOnly ' + r['symbol'] if r['symbol'] in old_link else r['symbol']
            code[name] = at
        elif 'entry' in r:
            if at & 1:
                continue                                   # new_only_pins reports an odd entry counterpart
            name = 'Entry trampoline newOnly ' + r['role'].removeprefix('Entry trampoline ')
            entries[name] = (at, old.raw[at - FLASH:at - FLASH + 4].hex())
        else:
            name = 'Call site newOnly ' + r['role']
        probes[name] = (r.get('symbol', r.get('role')), int(r['address'], 16))
    for r in found:
        if 'callee' in r:
            at = int(r['counterpart']['old'], 16)
            sites['Call site newOnly ' + r['role']] = (at, old.raw[at - FLASH:][:4].hex(), renamed.get(r['callee'], r['callee']))
    # the pair's retired rows leave this derivation too (a probe row under a retired name is an added row and stays)
    _, probe, d, _ = derive(old_fw, old, new, abi, cfg['stringChanges'], disabled, {**cfg.get('addedCode', {}), **code},
                            cfg.get('addedRam'), {**cfg.get('addedEdits', {}), **entries}, {**cfg.get('addedCallSites', {}), **sites},
                            cfg.get('addedRawEdits'), cfg.get('retired'), cfg.get('addedPointers'), cfg.get('addedLoads'))
    reviewed_entries(cfg, probe, d, old, new, disabled)
    out, lines = [], []
    for r in probe:
        if r['name'] in probes:
            label, want = probes[r['name']]
            if r['new'] is not None and not r['problems']:
                ok = r['new'] == want
                lines.append('newOnly %s: its %s counterpart %s derives to %s%s' % (label, old.name, hex(r['old']), hex(r['new']),
                                                                                  '' if ok else ', NOT the newOnly address'))
                if not ok:
                    out.append('newOnly %s: the counterpart %s derives to %s, not %s' % (label, hex(r['old']), hex(r['new']), hex(want)))
            else:
                lines.append('newOnly %s: its %s counterpart %s stays unresolved here (%s)' % (
                    label, old.name, hex(r['old']), '; '.join(r['problems']) or 'unresolved'))
    lines.append('newOnly: %d link.ld rows and %d edits pinned on the new image (%d with a %s counterpart, %d without)' % (
        len(rows['linkld']), len(rows['edits']), len(found), old.name, len(rows['linkld']) + len(rows['edits']) - len(found)))
    return out, lines


def pair(old, new, at, windows):
    """Resolve the even old address `at` in the new image by masked windows. Returns (new or None, report)."""
    tried, unique, multi = [], {}, []
    for before, after in windows:
        s, e = at + before, at + after
        if not old.has(s, e - s) or e - s < 8:
            continue
        data, keep, edges, loads = masked_window(old, s, e)
        hits = search(new, data, keep)
        if hits is None:
            tried.append((before, after, None))
            continue
        tried.append((before, after, len(hits)))
        if len(hits) == 1:
            unique[(before, after)] = (hits[0] - before, edges)
        elif hits:
            multi.append((set(h - before for h in hits), (before, after)))
    # Windows holding at least 16 bytes at or after the address describe the address itself; backward-only windows
    # describe the code before it, which may be a different body that moved separately (the tgr_intercept trap).
    fwd = {k: v for k, v in unique.items() if k[1] >= 16}
    back = {k: v for k, v in unique.items() if k[1] < 16}
    rep = {'windows': tried, 'unique': len(unique)}
    use = fwd or back
    answers = {v[0] for v in use.values()}
    if len(answers) != 1:
        rep['why'] = 'no unique window' if not answers else 'windows disagree: ' + ', '.join(hex(a) for a in sorted(answers))
        return None, rep
    answer = answers.pop()
    other = {v[0] for v in back.values()} - {answer} if fwd else set()
    if other:
        rep['note'] = 'the bytes before it match elsewhere (%s): it follows a different body' % ','.join(map(hex, other))
    rep['unique'] = len(use)
    rep['short'] = not any(a - b >= 32 for (b, a) in use)
    if not fwd:
        rep['note'] = 'backward windows only'
        rep['short'] = True
    if any(answer not in m for m, w in multi if w[1] >= 16):
        rep['why'] = 'a multi-hit window excludes ' + hex(answer)
        return None, rep
    rep['edges'] = []
    for (before, after), (_, edges) in use.items():
        for off, kind, tgt in edges:
            nb = branch(new, answer + before + off)
            if nb:
                rep['edges'].append((tgt, nb[1], at + before + off))
    return answer, rep



# ---------------------------------------------------------------- methods

class Deriver:
    def __init__(self, old, new):
        self.old, self.new = old, new
        self.edge_pool = defaultdict(set)      # old even target -> {new even target}
        self.edge_sites = defaultdict(set)     # (old even target, new even target) -> {old BL/B.W site}
        self.load_pairs = {}                   # old load site -> new load site
        self.cache = {}
        self.site_cache = {}
        self.tsig_cache = {}

    def sig(self, at):
        if at not in self.cache:
            ans, rep = pair(self.old, self.new, at, SIG_WINDOWS)
            for o, n, s in rep.get('edges', []):
                self.edge_pool[o].add(n)
                self.edge_sites[(o, n)].add(s)
            self.cache[at] = (ans, rep)
        return self.cache[at]

    def site(self, at):
        if at not in self.site_cache:                      # the pairing and its pooled edges do not change
            ans, rep = pair(self.old, self.new, at, SITE_WINDOWS)
            for o, n, s in rep.get('edges', []):
                self.edge_pool[o].add(n)
                self.edge_sites[(o, n)].add(s)
            self.site_cache[at] = ans
        return self.site_cache[at]

    def callers(self, target, limit=12):
        votes = Counter()
        for s in self.old.branch_sites().get(target, [])[:limit]:
            ns = self.site(s)
            if ns is None:
                continue
            b = branch(self.new, ns)
            if b:
                votes[b[1]] += 1
        return votes

    def t2_callers(self, target, limit=12):
        """t2site: votes from the caller sites (of the same first `limit`) that no site window pairs, each paired by
        the same windows under the T2 mask. Returns (votes, number of such sites)."""
        votes, tried = Counter(), 0
        for s in self.old.branch_sites().get(target, [])[:limit]:
            if self.site(s) is not None:
                continue
            tried += 1
            answers = set()
            for before, after in SITE_WINDOWS:
                a, e = s + before, s + after
                if not self.old.has(a, e - a) or e - a < 8:
                    continue
                data, keep, _, _ = masked_window(self.old, a, e, t2=True)
                if search(self.old, data, keep) != [a]:
                    continue
                hits = search(self.new, data, keep)
                if hits and len(hits) == 1:
                    answers.add(hits[0] - before)
            if len(answers) == 1:
                b = branch(self.new, answers.pop())
                if b:
                    votes[b[1]] += 1
        return votes, tried

    def tsig(self, at):
        """tsig: the T2-masked bounded body, one old hit (at) and one new hit. Returns (answer or None, report)."""
        if at not in self.tsig_cache:
            end = fn_end(self.old, at)
            data, keep, edges, _ = masked_window(self.old, at, end, t2=True)
            ho, hn = search(self.old, data, keep), search(self.new, data, keep)
            rep = {'unique': 1, 'short': True, 'edges': [], 'note': 'tsig'}
            if ho is None:
                ans, rep['text'] = None, 'none (the %d-byte T2 body keeps too few bits)' % (end - at)
            elif ho != [at] or len(hn) != 1:
                ans, rep['text'] = None, 'none (%d-byte T2 body: %d old hit(s)%s, %d new hit(s))' % (
                    end - at, len(ho), '' if at in ho else ', not at the address', len(hn))
            else:
                ans = hn[0]
                for off, kind, tgt in edges:
                    nb = branch(self.new, ans + off)
                    if nb:
                        rep['edges'].append((tgt, nb[1], at + off))
                        self.edge_pool[tgt].add(nb[1])
                        self.edge_sites[(tgt, nb[1])].add(at + off)
                rep['text'] = '%d-byte T2 body, old 1 hit (here), new 1 hit: %s (weak)' % (end - at, hex(ans))
            self.tsig_cache[at] = (ans, rep)
        return self.tsig_cache[at]

    def bounded(self, at, x_sig, y_call):
        """bounded: (answer or None, report) for a row whose sig names x_sig and whose callers name y_call."""
        old, new = self.old, self.new
        end = fn_end(old, at)
        lim = end - at
        deciding = [w for w in SIG_WINDOWS if pair(old, new, at, (w,))[0] == x_sig]
        if not deciding:
            return None, 'none (no signature window alone names %s)' % hex(x_sig)
        if all(w[1] <= 0 for w in deciding):
            return self.bounded_back(at, x_sig, y_call, end, deciding)
        inside = [w for w in deciding if w[1] <= lim]
        if inside:
            return None, 'none (window(s) %s inside the %d-byte function name %s)' % (inside, lim, hex(x_sig))
        clipped = []
        for before, after in SIG_WINDOWS:
            w = (before, min(after, lim))
            if w[1] - w[0] >= 8 and w not in clipped:
                clipped.append(w)
        ans, rep = pair(old, new, at, tuple(clipped))
        text = 'window(s) %s naming %s end past the function end at +%d; clipped sig: %s' % (
            deciding, hex(x_sig), lim, hex(ans) if ans is not None else 'none (%s)' % rep.get('why'))
        if ans is not None and ans != y_call:
            return None, 'none (%s, not the callers\' %s)' % (text, hex(y_call))
        data, keep, _, _ = masked_window(old, at, end, t2=True)
        same = new.has(y_call, len(data)) and all(
            ((new.raw[y_call - FLASH + k] ^ data[k]) & keep[k]) == 0 for k in range(len(data)))
        n_end = fn_end(new, y_call) - y_call if new.has(y_call, 2) else None
        if not same or n_end != lim:
            return None, 'none (%s; the %d-byte body is %s at %s, bounded length there %s)' % (
                text, lim, 'T2-equal' if same else 'not T2-equal', hex(y_call), n_end)
        # how much the T2-equal check alone says: the number of new places it matches with that bounded length
        # (a short body matches in many places; the answer then rests on the caller votes)
        # counted directly, since search() declines short or sparse bodies, which are exactly the weak case
        run, off, i = 0, 0, 0
        while i < len(data):
            j = i
            while j < len(data) and keep[j] == 0xff:
                j += 1
            if j - i > run:
                run, off = j - i, i
            i = j + 1
        places, at = 0, -1
        while run:
            at = new.raw.find(data[off:off + run], at + 1)
            if at < 0:
                break
            p = at - off
            if p >= 0 and not p & 1 and p + len(data) <= len(new.raw) and all(
                    ((new.raw[p + k] ^ data[k]) & keep[k]) == 0 for k in range(len(data))) and \
                    fn_end(new, FLASH + p) - (FLASH + p) == lim:
                places += 1
        return y_call, '%s; the %d-byte body is T2-equal at %s with the same bounded length (%s): %s' % (
            text, lim, hex(y_call), '%d place(s) in the new image match it so' % places if run else
            'no unmasked byte to count the places by', hex(y_call))

    def bounded_back(self, at, x_sig, y_call, end, deciding):
        """bounded, when every window that alone names x_sig is a backward one: those windows hold only the code before
        the address, which stock can move apart from the function by inserting code between them (1.0.7.22 put new
        functions between lv_group_get_editing and the body before it). The row resolves to the callers' y_call when the
        bounded body is T2-equal at y_call with the same bounded length and is not so at x_sig."""
        old, new = self.old, self.new
        lim = end - at
        data, keep, _, _ = masked_window(old, at, end, t2=True)

        def body_at(y):
            return new.has(y, len(data)) and fn_end(new, y) - y == lim and \
                all(((new.raw[y - FLASH + k] ^ data[k]) & keep[k]) == 0 for k in range(len(data)))
        text = 'backward window(s) %s alone name %s (the code before the address)' % (deciding, hex(x_sig))
        at_y, at_x = body_at(y_call), body_at(x_sig)
        if not at_y or at_x:
            return None, 'none (%s; the %d-byte T2 body with that bounded length: at the callers\' %s %s, at %s %s)' % (
                text, lim, hex(y_call), 'yes' if at_y else 'no', hex(x_sig), 'yes' if at_x else 'no')
        return y_call, '%s; the %d-byte body is T2-equal at the callers\' %s with the same bounded length, and not at ' \
            '%s: %s' % (text, lim, hex(y_call), hex(x_sig), hex(y_call))

    def load_sites(self, lit):
        """Old pc-relative loads that read the literal at `lit`."""
        out = []
        for q in range(max(FLASH, lit - 4100) & ~1, lit, 2):
            r = literal_ref(self.old, q)
            if r and r[0] <= lit < r[0] + r[1] and (r[0] == lit or r[1] == 8):
                out.append((q, lit - r[0]))
        return out

    def lit_votes(self, value):
        votes = Counter()
        for lit in self.old.word_sites(value):
            for q, sub in self.load_sites(lit):
                nq = self.load_pairs.get(q) or self.site(q)
                if nq is None:
                    continue
                self.load_pairs[q] = nq
                r = literal_ref(self.new, nq)
                if r and self.new.has(r[0] + sub, 4):
                    votes[self.new.w(r[0] + sub)] += 1
        return votes

    def field(self, value, base_old, base_new):
        """ldr.w/str.w [Rn,#off] after a load of the base literal, paired; returns (old sites, agreeing new sites)."""
        off = value - base_old
        n_old = n_agree = 0
        for lit in self.old.word_sites(base_old):
            for q, sub in self.load_sites(lit):
                if sub:
                    continue
                rd = (self.old.h(q) >> 8) & 7 if (self.old.h(q) & 0xf800) == 0x4800 else self.old.h(q + 2) >> 12
                hit = self._field_use(self.old, q, rd, off)
                if hit is None:
                    continue
                n_old += 1
                nq = self.load_pairs.get(q) or self.site(q)
                if nq is None:
                    continue
                r = literal_ref(self.new, nq)
                if not r or self.new.w(r[0]) != base_new:
                    continue
                rd2 = (self.new.h(nq) >> 8) & 7 if (self.new.h(nq) & 0xf800) == 0x4800 else self.new.h(nq + 2) >> 12
                if self._field_use(self.new, nq, rd2, off) == hit:
                    n_agree += 1
        return n_old, n_agree

    @staticmethod
    def _field_use(img, q, rd, off):
        """Distance (in bytes) from q to the first ldr.w/str.w Rt,[rd,#off] within 40 bytes, else None."""
        pc = q + (2 if (img.h(q) & 0xf800) == 0x4800 else 4)
        while pc < q + 40 and img.has(pc, 4):
            h1 = img.h(pc)
            if is32(h1):
                h2 = img.h(pc + 2)
                if (h1 & 0xffe0) in (0xf8d0, 0xf8c0) and (h1 & 0xf) == rd and (h2 & 0xfff) == off:
                    return pc - q
                pc += 4
            else:
                pc += 2
        return None


def cstring(img, runtime):
    at = img.file_of(runtime)
    if at is None:
        return None
    end = img.raw.find(b'\0', at)
    return img.raw[at:end] if 0 <= end - at < 512 else None


def runtime_of(img, off):
    """Runtime address of a file offset: through the copy tables when it lies in a copied region, else flash."""
    for s, e, d in img.tables:
        if s - FLASH <= off < e - FLASH:
            return d + off - (s - FLASH)
    return FLASH + off


def digit_parts(s):
    """A string with its digit runs normalised: the parts between them."""
    return tuple(re.split(rb'[0-9]+', s))


def nul_matches(img, parts):
    """File offsets of the NUL-delimited strings of img that equal `parts` with any digit runs between them."""
    pat = b'(?<=\x00)' + b'[0-9]+'.join(re.escape(p) for p in parts) + b'(?=\x00)'
    return [m.start() for m in re.finditer(pat, img.raw)]


def loaded_strings(img, start):
    """(parts -> {string address}, parts -> instruction index of its first load) for the printable strings of at
    least 8 bytes that word loads in the bounded body from start read. The index counts whole instructions decoded
    from start (0 is the instruction at start)."""
    out, first = defaultdict(set), {}
    pc, end, i = start, fn_end(img, start), 0
    while pc < end:
        r = literal_ref(img, pc)
        if r and r[1] == 4 and img.has(r[0], 4):
            v = img.w(r[0])
            c = cstring(img, v) if img.file_of(v) is not None else None
            if c and len(c) >= 8 and all(32 <= ch < 127 for ch in c):
                out[digit_parts(c)].add(v)
                first.setdefault(digit_parts(c), i)
        pc += 4 if is32(img.h(pc)) else 2
        i += 1
    return out, first


# ---------------------------------------------------------------- trees

def hex_tokens(text):
    return re.findall(r'(?<![0-9A-Za-z_])0[xX][0-9a-fA-F]{6,8}(?![0-9A-Za-z_])', text)


def scanned(fw):
    for part in SCANNED:
        p = fw/part
        if not p.exists():
            continue
        for q in ([p] if p.is_file() else sorted(x for x in p.rglob('*') if x.is_file())):
            rel = q.relative_to(fw).as_posix()
            if rel == SELF or '__pycache__' in rel:
                continue
            try:
                yield rel, q.read_text()
            except UnicodeDecodeError:
                continue


LINK_SYMBOL = re.compile(r'^\s*(\w+)\s*=\s*(0x[0-9a-fA-F]+)\s*;', re.M)
MODULE_START = re.compile(r'^\s*\.\s*=\s*(0x[0-9a-fA-F]+)\s*;', re.M)
ABI_RANGE = re.compile(r'^\s*\((0x[0-9a-fA-F]+),(\d+),\'([0-9a-f]{64})\'\)', re.M)


def abi_listed(fw):
    """The ABI ranges as tests/stock_abi_test.py lists them (on the first base)."""
    return [(int(a, 16), int(n), h) for a, n, h in ABI_RANGE.findall((fw/'tests/stock_abi_test.py').read_text())]


def read_tree(fw, img, abi=None, skip_abi=()):
    """The stock-address universe of one tree, from its files alone (abi: the ranges on this tree's base, when the
    tree's stock_abi_test lists them on an earlier base; skip_abi: more range starts that tests/stock_abi_test.py may
    name, the old base's for a new tree)."""
    link = (fw/'link.ld').read_text()
    spec = json.loads((fw/'build-inputs.json').read_text())
    listed = abi_listed(fw)
    u = {'link': {m.group(1): int(m.group(2), 16) for m in LINK_SYMBOL.finditer(link)},
         'module': [int(x, 16) for x in MODULE_START.findall(link)],
         'moduleVA': int(spec['moduleVA'], 16),
         'edits': {e['role']: e for e in spec['edits']},
         'abi': listed if abi is None else abi,
         'tramp_bytes': {m.group(1): bytes(int(x, 0) for x in m.group(2).split(',')) for m in re.finditer(
             r'^stock_(\w+):\n\.byte ([^\n]+)\n', (fw/'trampolines.S').read_text(), re.M)},
         'sites': defaultdict(Counter)}          # value -> {file: count}
    abi_text = set(hex(a) for a, _, _ in listed + u['abi']) | set(hex(a) for a in skip_abi)
    for rel, text in scanned(fw):
        for t in hex_tokens(text):
            v = int(t, 16)
            if t.lower() in NOT_STOCK:
                continue
            if rel == 'tests/stock_abi_test.py' and hex(v) in abi_text:
                continue
            if img.has(v) or RAM_LO <= v < RAM_HI:
                u['sites'][v][rel] += 1
    return u


def not_stock_seen(fw, img):
    seen = Counter()
    for rel, text in scanned(fw):
        for t in hex_tokens(text):
            v = int(t, 16)
            if (img.has(v) or RAM_LO <= v < RAM_HI) and t.lower() in NOT_STOCK:
                seen[t.lower()] += 1
    return seen


# ---------------------------------------------------------------- derivation

def copy_check(old, new, at):
    """copy: (text, ok) for a runtime address below FLASH; text None when no copied region of both images holds it.
    It holds when the same copy-table region (by destination) holds `at` in both images, at the same offset into the
    region, and the 32 bytes there are identical. The file offsets may differ: the region's source moves in flash
    when the code before it grows (1.0.7.22 moved the copy region's source by 0x5c), and the runtime address the
    module calls does not depend on it."""
    def where(img):
        return next(((s, e, dst) for s, e, dst in img.tables if dst <= at < dst + (e - s)), None)
    wo, wn = where(old), where(new)
    if wo is None or wn is None:
        return None, False
    fo, fn = wo[0] - FLASH + at - wo[2], wn[0] - FLASH + at - wn[2]
    same = old.raw[fo:fo + 32] == new.raw[fn:fn + 32]
    text = 'file 0x%x / 0x%x, 32 bytes %s' % (fo, fn, 'identical' if same else 'DIFFER')
    if fo != fn:
        text += ' (region %s in both; its source moved by %s)' % (hex(wo[2]), hex(fn - fo)) if wo[2] == wn[2] else \
            ' (region %s / %s)' % (hex(wo[2]), hex(wn[2]))
    return text, same and wo[2] == wn[2]


def derive(old_fw, old, new, abi=None, string_changes=None, disabled=frozenset(), added_code=None, added_ram=None,
           added_edits=None, added_call_sites=None, added_raw_edits=None, retired=None, added_pointers=None,
           added_loads=None):
    """Rows: one per universe address, each with the derived new value and the evidence. `disabled`: names from
    TEST_METHODS that are not applied (acceptance only). `retired`: the pair's retired block; its rows leave the
    universe before anything is derived (u['retired'] lists them, u['retiredProblems'] a stale entry)."""
    d = Deriver(old, new)
    u = read_tree(old_fw, old, abi)
    for name, value in {**(added_code or {}), **(added_pointers or {}), **(added_loads or {})}.items():
        assert name not in u['link'] and value & 1 and old.has(value & ~1), 'addedCode %s' % name
        u['link'][name] = value
    for name, value in (added_ram or {}).items():
        assert name not in u['link'] and RAM_LO <= value < RAM_HI and not value % 4, 'addedRam %s' % name
        u['link'][name] = value
    for role, (value, before, *_) in (added_edits or {}).items():
        name = role.removeprefix('Entry trampoline ')
        assert role.startswith('Entry trampoline ') and role not in u['edits'] and 'resume_' + name not in u['link'] and \
            not value & 1 and old.has(value, 4) and old.raw[value - FLASH:value - FLASH + 4].hex() == before, 'addedEdits %s' % role
        u['edits'][role] = {'role': role, 'offset': hex(value - FLASH), 'address': hex(value), 'before': before,
                            'kind': 'bw', 'pad': 0, 'added': True}
        u['link']['resume_' + name] = value + 5
    for role, (value, before, callee) in (added_call_sites or {}).items():
        assert role.startswith('Call site ') and role not in u['edits'] and \
            (callee in (added_code or {}) or (callee in u['link'] and u['link'][callee] & 1)) and not value & 1 and old.has(value, 4) and old.raw[value - FLASH:value - FLASH + 4].hex() == before, 'addedCallSites %s' % role
        u['edits'][role] = {'role': role, 'offset': hex(value - FLASH), 'address': hex(value), 'before': before,
                            'kind': 'bl', 'pad': 0, 'added': True, 'callee': callee}
    for role, (value, before, callee) in (added_raw_edits or {}).items():
        assert not role.startswith(('Entry trampoline ', 'Call site ')) and role not in u['edits'] and \
            callee in u['link'] and u['link'][callee] & 1 and not value & 1 and \
            old.has(value, len(before) // 2) and old.raw[value - FLASH:value - FLASH + len(before) // 2].hex() == before and \
            raw_edit_before(old, value, len(before) // 2, u['link'][callee]) == len(before) // 2, 'addedRawEdits %s' % role
        u['edits'][role] = {'role': role, 'offset': hex(value - FLASH), 'address': hex(value), 'before': before,
                            'kind': 'bl', 'pad': (len(before) // 2 - 4) // 2, 'added': True, 'callee': callee}
    # The pair's retired rows are in neither the new tree nor the table, so no address of theirs is compared; they leave
    # the universe here, before any pairing, so that their pairings (often of code stock rewrote) add no edge and no
    # caller vote to the rows that are compared. Each listed name must be an old-tree row (notInOldTree: retired rows
    # the old tree never had), and no added row may be retired.
    u['retired'], u['retiredProblems'] = [], []
    ret = retired or {}
    added = set(added_code or {}) | set(added_pointers or {}) | set(added_loads or {}) | set(added_ram or {}) | \
        set(added_edits or {}) | set(added_call_sites or {}) | set(added_raw_edits or {})
    for kind, names, have in (('link', ret.get('link', ()), u['link']), ('edit', ret.get('edits', ()), u['edits'])):
        for name in sorted(names):
            if name in added:
                u['retiredProblems'].append('retired %s %s is an added row of the pair' % (kind, name))
            elif name in have:
                v = have.pop(name)
                u['retired'].append((kind, name, v if kind == 'link' else int(v['address'], 16)))
            elif name not in ret.get('notInOldTree', ()):
                u['retiredProblems'].append('retired %s %s is not a row of the old tree' % (kind, name))
    gone = {n for _, n, _ in u['retired']}
    for kind, name, _ in u['retired']:            # a trampoline and its resume row go together
        other = 'resume_' + name.removeprefix('Entry trampoline ') if name.startswith('Entry trampoline ') else \
            'Entry trampoline ' + name.removeprefix('resume_') if kind == 'link' and name.startswith('resume_') else None
        if other and other not in gone and (other in u['link'] or other in u['edits']):
            u['retiredProblems'].append('retired %s %s, but not %s' % (kind, name, other))
    for name in sorted(set(ret.get('notInOldTree', ())) - set(ret.get('link', ())) - set(ret.get('edits', ()))):
        u['retiredProblems'].append('notInOldTree %s is not a retired row' % name)
    for name in sorted(set(ret.get('notInOldTree', ())) & {n for _, n, _ in u['retired']}):
        u['retiredProblems'].append('notInOldTree %s is a row of the old tree' % name)
    kept = [x for x in u['abi'] if x[0] not in ret.get('abi', ())]
    u['retired'] += [('abi', 'range %d bytes' % n, a) for a, n, _ in u['abi'] if a in ret.get('abi', ())]
    for a in sorted(set(ret.get('abi', ())) - {a for a, _, _ in u['abi']}):
        u['retiredProblems'].append('retired ABI range %s is not a range of the old tree' % hex(a))
    u['abi'] = kept
    string_changes = string_changes or {}
    rows = []

    def code_row(kind, name, value):
        at = value & ~1
        row = {'kind': kind, 'name': name, 'old': value, 'new': None, 'methods': {}, 'problems': []}
        rows.append(row)
        if not old.has(at):
            text, ok = copy_check(old, new, at)
            if text is None:
                row['problems'].append('outside the image and every copied region')
                return row
            row['methods']['copy'] = text
            if ok:
                row['new'] = value
            else:
                row['problems'].append('copy-region bytes or offset differ')
            return row
        ans, rep = d.sig(at)
        row['sigrep'] = rep
        if ans is not None:
            row['methods']['sig'] = 'unique in %d window(s)%s: %s' % (
                rep['unique'], ' (weak: shorter than 32 bytes or backward only)' if rep['short'] else '', hex(ans))
            if rep.get('note'):
                row['methods']['sig'] += ' [%s]' % rep['note']
        else:
            row['methods']['sig'] = 'none (%s)' % rep.get('why')
            if rep.get('why') == 'no unique window':
                if 'tsig' in disabled:
                    row['methods']['tsig'] = 'none (disabled)'
                else:
                    t_ans, t_rep = d.tsig(at)
                    row['methods']['tsig'] = t_rep['text']
                    if t_ans is not None:
                        ans, rep = t_ans, t_rep
                        row['sigrep'] = rep
        votes = d.callers(at)
        if votes:
            top, n = votes.most_common(1)[0]
            row['methods']['call'] = '%d/%d votes for %s' % (n, sum(votes.values()), hex(top))
            if n * 4 < sum(votes.values()) * 3:
                top = None
                row['methods']['call'] += ' (split)'
        else:
            top = None
        # t2site: the `call` text above stays the T1 count and exists only when there is a T1-paired vote; the
        # T2-paired votes are reported under `t2site` only and join the tally that decides
        extra, tried = (Counter(), 0) if 't2site' in disabled else d.t2_callers(at)
        if 't2site' in disabled and old.branch_sites().get(at):
            row['methods']['t2site'] = 'none (disabled)'
        if extra:
            tally = votes + extra
            t, n = tally.most_common(1)[0]
            row['methods']['t2site'] = '%d vote(s) from %d caller site(s) that only T2 windows pair (%s); call ' \
                'tally %d/%d votes for %s' % (sum(extra.values()), tried, ', '.join(
                    '%s: %d' % (hex(k), v) for k, v in sorted(extra.items())), n, sum(tally.values()), hex(t))
            top = t
            if n * 4 < sum(tally.values()) * 3:
                top = None
                row['methods']['t2site'] += ' (split)'
        cand = {x for x in (ans, top) if x is not None}
        if len(cand) > 1:
            row['problems'].append('sig %s and call %s disagree' % (hex(ans), hex(top)))
            if 'bounded' in disabled:
                row['methods']['bounded'] = 'none (disabled)'
            elif row['problems'] == ['sig %s and call %s disagree' % (hex(ans), hex(top))]:
                b_ans, row['methods']['bounded'] = d.bounded(at, ans, top)
                if b_ans is not None:
                    row['new'] = b_ans | (value & 1)
                    row['problems'] = []
                    row['short'] = False
        elif cand:
            row['new'] = cand.pop() | (value & 1)
            row['short'] = ans is not None and rep['short'] and top is None
        else:
            row['problems'].append('unresolved: ' + row['methods']['sig'])
        return row

    def ram_row(kind, name, v, sites):
        row = {'kind': kind, 'name': name, 'old': v, 'new': None, 'methods': {}, 'problems': []}
        if sites is not None:
            row['sites'] = dict(sites)
        rows.append(row)
        votes = d.lit_votes(v)
        if votes:
            top, n = votes.most_common(1)[0]
            total = sum(votes.values())
            row['methods']['lit'] = '%d/%d votes for %s' % (n, total, hex(top))
            if n * 4 >= total * 3:
                row['new'] = top
            else:
                row['problems'].append('literal votes split: ' + str({hex(a): b for a, b in votes.most_common(4)}))
        s_old = cstring(old, v) if old.file_of(v) is not None and v < old.region(RAM_LO)[2] + 0x400000 else None
        if s_old and len(s_old) >= 4 and all(32 <= c < 127 for c in s_old):
            row['string'] = s_old.decode()
            if row['new'] is not None:
                s_new = cstring(new, row['new'])
                ok = s_new == s_old
                change = string_changes.get(v)
                if not ok and change and s_new is not None:
                    a, b = change[0].encode(), change[1].encode()
                    if s_old.count(a) == 1 and s_new == s_old.replace(a, b):
                        row['methods']['str'] = '%r -> %r: the reviewed change %r -> %r' % (
                            s_old.decode()[:32], s_new.decode()[:32], change[0], change[1])
                        return row
                row['methods']['str'] = '%r %s' % (s_old.decode()[:32], 'same at new address' if ok else 'DIFFERS')
                if not ok:
                    row['problems'].append('string differs at new address')
        return row

    def strpool(row, c):
        """strpool for an unresolved code-literal value row whose lit votes all name c."""
        if 'strpool' in disabled:
            row['methods']['strpool'] = 'none (disabled)'
            return
        if not new.has(c & ~1):
            row['methods']['strpool'] = 'none (%s is not in the new image)' % hex(c)
            return
        (mine, i_old), (theirs, i_new) = loaded_strings(old, row['old'] & ~1), loaded_strings(new, c & ~1)
        good, outside, good_parts = [], [], []
        for parts, addrs in sorted(mine.items()):
            if len(addrs) != 1:
                continue
            a = next(iter(addrs))
            fo = old.file_of(a)
            o_hits, n_hits = nul_matches(old, parts), nul_matches(new, parts)
            if o_hits != [fo] or len(old.word_sites(a)) != 1 or len(n_hits) != 1:
                continue                           # not NUL-delimited and unique, or not held by one word
            b = runtime_of(new, n_hits[0])
            if len(new.word_sites(b)) != 1:
                continue
            text = cstring(old, a).decode()[:40]
            if theirs.get(parts) == {b}:
                good.append('%r %s -> %s' % (text, hex(a), hex(b)))
                good_parts.append(parts)
            else:
                outside.append('%r %s -> %s' % (text, hex(a), hex(b)))
        # c must be where the old start is, not an instruction before or after it: the qualifying string the old
        # body loads first is loaded first at the same instruction index from the start in both bodies
        lead = min(good_parts, key=lambda p: i_old[p]) if good_parts else None
        at_start = lead is not None and i_old[lead] == i_new.get(lead)
        row['methods']['strpool'] = '%d qualifying string(s) loaded in both bodies (%s -> %s)%s%s%s' % (
            len(good), hex(row['old']), hex(c), (': ' + '; '.join(good)) if good else '',
            ('; loaded outside the new body: ' + '; '.join(outside)) if outside else '',
            '; the first one is loaded at instruction %d of the old body and %s of the new one' % (
                i_old[lead], i_new.get(lead)) if lead is not None else '')
        if outside:
            row['problems'].append('strpool: %d qualifying string(s) whose new counterpart is loaded outside %s'
                                   % (len(outside), hex(c)))
        elif len(good) >= 2 and not at_start:
            row['problems'].append('strpool: the first qualifying string is loaded at instruction %d of the old '
                                   'body and %s of the body at %s' % (i_old[lead], i_new.get(lead), hex(c)))
        elif len(good) >= 2:
            row['new'] = c
            row['problems'] = []
        else:
            row['methods']['strpool'] = 'none (%s)' % row['methods']['strpool']

    for name, v in u['link'].items():
        if RAM_LO <= v < RAM_HI:
            ram_row('link', name, v, None)
        else:
            code_row('link', name, v)
    for role, e in u['edits'].items():
        r = code_row('edit', role, int(e['address'], 16))
        r['edit'] = e
    for a, n, h in u['abi']:
        r = code_row('abi', 'range %d bytes' % n, a)
        r['abi'] = (n, h)
        if not old.has(a, n) or hashlib.sha256(old.raw[a - FLASH:a - FLASH + n]).hexdigest() != h:
            r['problems'].append('the old image does not have the listed hash at this range')
    # module VA (struct)
    k = FLASH + len(old.raw) - u['moduleVA']
    row = {'kind': 'module', 'name': 'moduleVA', 'old': u['moduleVA'], 'new': None, 'methods': {}, 'problems': []}
    if u['module'] != [u['moduleVA']]:
        row['problems'].append('old link.ld module start != build-inputs moduleVA')
    if 0 < k <= 64 and old.raw[-k:] == new.raw[-k:]:
        row['new'] = FLASH + len(new.raw) - k
        row['methods']['struct'] = 'FLASH + AP bytes - %d (same %d-byte trailer in both images)' % (k, k)
    else:
        row['problems'].append('trailer differs or k=%d' % k)
    rows.append(row)
    # literal values found in the source files
    link_values = set(u['link'].values())
    pending = []
    for v, sites in sorted(u['sites'].items()):
        if old.has(v):
            r = code_row('value', 'code literal', v)
            votes = d.lit_votes(v)
            if votes:
                top, n = votes.most_common(1)[0]
                r['methods']['lit'] = '%d/%d votes for %s' % (n, sum(votes.values()), hex(top))
                if r['new'] is not None and top != r['new']:
                    r['problems'].append('lit %s disagrees with %s' % (hex(top), hex(r['new'])))
                if r['new'] is None and len(votes) == 1 and r['problems'] and \
                        all(p.startswith('unresolved') for p in r['problems']):
                    strpool(r, top)
            r['sites'] = dict(sites)
        else:
            pending.append((v, sites))
    for v, sites in pending:
        ram_row('value', 'ram/.data', v, sites)
    # field method for RAM values without literals, from resolved RAM bases nearby
    resolved = {r['old']: r['new'] for r in rows if r['kind'] in ('value', 'link') and r['new'] is not None and
                RAM_LO <= r['old'] < RAM_HI}
    for row in rows:
        if row['kind'] not in ('value', 'link') or row['new'] is not None or not (RAM_LO <= row['old'] < RAM_HI):
            continue
        bases = sorted((b for b in resolved if 0 < row['old'] - b < 0x400), key=lambda b: row['old'] - b)
        for b in bases:
            n_old, n_agree = d.field(row['old'], b, resolved[b])
            row['methods']['field'] = 'base %s+0x%x: %d old ldr/str sites, %d paired with the same offset on %s' % (
                hex(b), row['old'] - b, n_old, n_agree, hex(resolved[b]))
            if n_old and n_agree * 4 >= n_old * 3:
                row['new'] = resolved[b] + row['old'] - b
                row['problems'] = []
                break
        if row['new'] is None and not row['problems']:
            row['problems'].append('unresolved: no literal and no field evidence')
        elif row['new'] is None:
            row['problems'].append('unresolved')
    # record, t2edit and callee: only for a code row the methods above leave with no answer and no caller vote
    late_methods(rows, d, old, new, disabled)
    # pooled edge check over every universe code address
    derived = {r['old'] & ~1: r['new'] & ~1 for r in rows if r['new'] is not None and old.has(r['old'] & ~1)}
    for r in rows:
        if r['new'] is None or not old.has(r['old'] & ~1):
            continue
        seen = d.edge_pool.get(r['old'] & ~1, set())
        if seen:
            r['methods']['edge'] = '%d pooled edge(s) -> %s' % (len(seen), ','.join(hex(x) for x in sorted(seen)))
            if seen != {r['new'] & ~1}:
                r['problems'].append('edge pool disagrees')
                if r['problems'] == ['edge pool disagrees']:
                    if 'retarget' in disabled:
                        r['methods']['retarget'] = 'none (disabled)'
                    else:
                        ok, r['methods']['retarget'] = retarget_check(r, d, old, new)
                        if ok:
                            r['problems'] = []
    # a weak signature (only windows shorter than 32 bytes, or only backward windows) with no caller vote needs a
    # corroborating edge: a BL/B.W in the matched window whose old target is another universe code address and whose
    # new target is that address's derived value
    for r in rows:
        if not r.get('short'):
            continue
        good = [(o, n) for o, n, _ in r['sigrep'].get('edges', []) if o != r['old'] & ~1 and o in derived]
        if good and all(derived[o] == n for o, n in good):
            r['methods']['edge'] = (r['methods'].get('edge', '') + ' corroborates the short window: ' + ', '.join(
                '%s->%s' % (hex(o), hex(n)) for o, n in sorted(set(good)))).strip()
            continue
        if r['new'] is not None and not good and old.has(r['old'] & ~1):
            if 'owner' in disabled:
                r.setdefault('late', {})['owner'] = 'none (disabled)'
            else:
                ok, text = owner_check(r, rows, old, new)
                if ok:
                    r['methods']['owner'] = text
                    continue
                if text is not None:
                    r.setdefault('late', {})['owner'] = text
        r['problems'].append('weak signature without a corroborating edge or caller vote')
    prefix(rows, d, old, new, disabled)
    for r in rows:
        if r['new'] is not None and r['kind'] in ('link', 'value') and old.has(r['old']) and \
                (r['old'] & 1) != (r['new'] & 1):
            r['problems'].append('Thumb bit changed')
    return u, rows, d, derived


PREFIX_KINDS = ('link', 'edit', 'abi')


def prefix(rows, d, old, new, disabled):
    """prefix, for the link.ld, edit and ABI rows that are unresolved or weak (see the methods above)."""
    def base_ok(b):
        named = {k for k, v in b['methods'].items() if not v.startswith('none')}
        return resolved(b) and not named & {'prefix', 'strpool', 'reviewed-split'} and \
            named & {'sig', 'call', 't2site', 'edge'}
    at = defaultdict(list)
    for b in rows:
        if b['kind'] in PREFIX_KINDS:
            at[b['old'] & ~1].append(b)
    # rows prefix resolves are not bases: the eligible bases are fixed before the pass
    bases = {s: {b['new'] & ~1 for b in bs} for s, bs in at.items() if all(base_ok(b) for b in bs)}
    targets = sorted(old.branch_sites())
    for r in rows:
        if r['kind'] not in PREFIX_KINDS or resolved(r) or not old.has(r['old'] & ~1):
            continue
        x = r['old'] & ~1
        i = bisect.bisect_left(targets, x) - 1
        if i < 0 or x - targets[i] >= 0x400:
            continue
        s = targets[i]
        if 'prefix' in disabled:
            r['methods']['prefix'] = 'none (disabled)'
            continue
        if s not in bases or len(bases[s]) != 1:
            r['methods']['prefix'] = 'none (start %s is not a row resolved by sig, call, t2site or edge)' % hex(s)
            continue
        sn = next(iter(bases[s]))
        # x must lie inside s's bounded body in the old image, and s' + (x - s) inside s''s in the new one: a prefix
        # that runs past a return compares code of the next function, which stock may have moved or inserted
        o_end, n_end = fn_end(old, s), (fn_end(new, sn) if new.has(sn, 2) else sn)
        if not x < o_end or not sn + (x - s) < n_end:
            r['methods']['prefix'] = 'none (the address is not inside the bounded body from start %s (ends at %s) ' \
                'and from %s (ends at %s))' % (hex(s), hex(o_end), hex(sn), hex(n_end))
            continue
        data, keep, _, _, landed = walk_window(old, s, x, t2=True)
        if landed != x:
            r['methods']['prefix'] = 'none (decoding from start %s does not land on the address)' % hex(s)
            continue
        if not new.has(sn, len(data)) or any((new.raw[sn - FLASH + k] ^ data[k]) & keep[k] for k in range(len(data))):
            r['methods']['prefix'] = 'none (the %d-byte T2 prefix from start %s differs at %s)' % (
                x - s, hex(s), hex(sn))
            continue
        ans = sn + (x - s)
        r['methods']['prefix'] = 'start %s -> %s (%s), %d-byte T2 prefix equal: %s' % (
            hex(s), hex(sn), ', '.join(b['name'] for b in at[s]), x - s, hex(ans))
        if r['new'] is None:
            if r['problems'] and all(p.startswith('unresolved') or p.startswith('weak') for p in r['problems']):
                r['new'] = ans | (r['old'] & 1)
                r['problems'] = []
                seen = d.edge_pool.get(x, set())       # the pooled edge check, as for every other resolved row
                if seen:
                    r['methods']['edge'] = '%d pooled edge(s) -> %s' % (
                        len(seen), ','.join(hex(e) for e in sorted(seen)))
                    if seen != {ans}:
                        r['problems'].append('edge pool disagrees')
        elif (r['new'] & ~1) != ans:
            r['problems'].append('prefix %s disagrees' % hex(ans))
        else:
            r['problems'] = [p for p in r['problems'] if not p.startswith('weak')]


# The methods added for stock 1.0.7.22 (see the module text). record, t2edit and callee only apply to a code row the
# methods above leave with no answer, no caller vote and nothing but 'unresolved' problems; owner only corroborates a weak
# signature that has no edge to corroborate it; retarget only applies to a row whose one problem is 'edge pool
# disagrees'. Each names its evidence in the row's methods.

def strong_sig(old, new, p):
    """The signature answer for the even code address p when a forward window of at least 32 bytes decides it (no
    pooling: the neighbours a method looks at are not rows), else None."""
    ans, rep = pair(old, new, p, SIG_WINDOWS)
    return ans if ans is not None and not rep['short'] else None


def record_answer(old, new, x):
    """record: (answer or None, text or None) for code reached through stored pointers (a vtable or a callback record).
    Every aligned word W of the old image that holds x | 1 and has at least three other code pointers within
    POINTER_RECORD bytes whose functions strong_sig places decides: those answers | 1 must sit at the same distances from
    exactly one aligned word W' of the new image, and W' must hold a code pointer of the new image, the answer (Thumb bit
    stripped). All deciding words must name one answer. Text None: no stored word to try."""
    words = stored_words(old, x | 1)
    if not words:
        return None, None
    answers, parts = set(), []
    for w in words:
        cands, used = None, []
        for k in range(-POINTER_RECORD, POINTER_RECORD + 1, 4):
            if not k or not old.has(w + k, 4):
                continue
            p = old.w(w + k)
            if not p & 1 or not old.has(p & ~1, 2) or p & ~1 == x:
                continue
            a = strong_sig(old, new, p & ~1)
            if a is None:
                continue
            c = {s - k for s in stored_words(new, a | 1)}
            cands = c if cands is None else cands & c
            used.append(k)
        if len(used) < 3:
            parts.append('%s: %d code pointer(s) of its record placed, not at least 3' % (hex(w), len(used)))
            continue
        y = new.w(next(iter(cands))) if cands and len(cands) == 1 else None
        if y is None or not y & 1 or not new.has(y & ~1, 2):
            answers.add(None)
            parts.append('%s: its %d placed pointers (%s) do not name one new record holding a code pointer (%d candidate(s))' % (
                hex(w), len(used), ','.join('%+d' % k for k in used), len(cands or ())))
            continue
        answers.add(y & ~1)
        parts.append('%s -> %s: %d placed code pointer(s) of the record (%s) sit at the same distances; it holds %s' % (
            hex(w), hex(next(iter(cands))), len(used), ','.join('%+d' % k for k in used), hex(y)))
    text = '; '.join(parts)
    if len(answers) == 1 and None not in answers:
        a = answers.pop()
        return a, '%s: %s' % (text, hex(a))
    return None, 'none (%s)' % text


def t2_edit_answer(old, new, r, known):
    """t2edit: (answer or None, text) for an edit whose before ends in its only BL/B.W (a call site), at x + k: that
    instruction's site is paired by the SITE_WINDOWS under the T2 mask (a deciding window has exactly one old hit, the
    site, and one new hit; all deciding windows agree), the new instruction there is a BL/B.W of the same kind to the
    derived value of the old target (a resolved row), and the T2-masked old bytes [x, x + k), decoded from x, land on the
    site and equal the new bytes before the new site. The answer is the new site - k."""
    x, n = r['old'], len(r['edit']['before']) // 2
    q, k = x, None
    while q < x + n and old.has(q, 2):
        if is32(old.h(q)) and branch(old, q):
            k = q - x
            break
        q += 4 if is32(old.h(q)) else 2
    if k is None or k + 4 != n:
        return None, 'none (the before does not end in its only BL/B.W)'
    b = branch(old, q)
    if b[1] not in known:
        return None, 'none (the old target %s is not a resolved row)' % hex(b[1])
    answers = set()
    for before, after in SITE_WINDOWS:
        a, e = q + before, q + after
        if not old.has(a, e - a) or e - a < 8:
            continue
        data, keep, _, _ = masked_window(old, a, e, t2=True)
        if search(old, data, keep) != [a]:
            continue
        hits = search(new, data, keep)
        if hits and len(hits) == 1:
            answers.add(hits[0] - before)
    if len(answers) != 1:
        return None, 'none (the T2 site windows of %s name %s)' % (hex(q), ', '.join(map(hex, sorted(answers))) or 'nothing')
    s = answers.pop()
    nb = branch(new, s)
    if not nb or nb[0] != b[0] or nb[1] != known[b[1]]:
        return None, 'none (the new instruction at %s is %s, not a %s to %s)' % (
            hex(s), '%s to %s' % (nb[0], hex(nb[1])) if nb else 'no BL/B.W', b[0], hex(known[b[1]]))
    data, keep, _, _, landed = walk_window(old, x, q, t2=True)
    if landed != q or not new.has(s - k, k) or any((new.raw[s - k - FLASH + i] ^ data[i]) & keep[i] for i in range(k)):
        return None, 'none (the %d bytes before the site are not T2-equal before %s)' % (k, hex(s))
    return s - k, 'the %s at +%d pairs by T2 site windows to %s, a %s to the derived %s; the %d bytes before it T2-equal: %s' % (
        b[0], k, hex(s), b[0], hex(known[b[1]]), k, hex(s - k))


CALLEE_ENTRY = 16   # callee: the largest call offset for which two called function entries stand in for equal bytes


def called_entry(img, a):
    """a is a BL/B.W target of img whose first instruction pushes lr (push {..., lr} or push.w with lr)."""
    if not img.has(a, 4) or not img.branch_sites().get(a):
        return False
    h1, h2 = img.h(a), img.h(a + 2)
    return (h1 & 0xff00) == 0xb500 or (h1 == 0xe92d and h2 & 0x4000 != 0)


def callee_answer(old, new, x, known):
    """callee: (answer or None, text or None) for a code row x whose bounded body holds a BL/B.W at x + k to the old
    value of a resolved row that no other old BL/B.W reaches: when that row's derived value has exactly one BL/B.W site s'
    in the new image, of the same kind, the answer is s' - k, if either the T2-masked old bytes [x, x + k), decoded from
    x and landing on x + k, equal the new bytes [s' - k, s'), or (k at most CALLEE_ENTRY, for an entry whose prologue
    stock changed) x and s' - k are both called function entries (called_entry) and a decode from s' - k lands on s'.
    The row's function is then the derived callee's only caller in both images, calling it at the same offset from its
    entry. Every such call must name one answer. Text None: no such call."""
    end, pc, answers, parts = fn_end(old, x), x, set(), []
    while pc < end and old.has(pc, 2):
        b = branch(old, pc) if is32(old.h(pc)) else None
        if b and b[1] in known and old.branch_sites().get(b[1]) == [pc]:
            k, ns = pc - x, new.branch_sites().get(known[b[1]], [])
            data, keep, _, _, landed = walk_window(old, x, pc, t2=True)
            if len(ns) != 1 or branch(new, ns[0])[0] != b[0]:
                answers.add(None)
                parts.append('its %s at +%d to %s: the derived %s has %d new BL/B.W site(s)' % (
                    b[0], k, hex(b[1]), hex(known[b[1]]), len(ns)))
            elif landed == pc and new.has(ns[0] - k, k) and \
                    not any((new.raw[ns[0] - k - FLASH + i] ^ data[i]) & keep[i] for i in range(k)):
                answers.add(ns[0] - k)
                parts.append('its %s at +%d is the only one to %s; the derived %s has one, at %s, the %d bytes before it '
                             'T2-equal' % (b[0], k, hex(b[1]), hex(known[b[1]]), hex(ns[0]), k))
            elif landed == pc and k <= CALLEE_ENTRY and called_entry(old, x) and called_entry(new, ns[0] - k) and \
                    lands(new, ns[0] - k, ns[0]) == ns[0]:
                answers.add(ns[0] - k)
                parts.append('its %s at +%d is the only one to %s; the derived %s has one, at %s; the %d bytes before it '
                             'differ, and %s and %s are both called function entries' % (
                                 b[0], k, hex(b[1]), hex(known[b[1]]), hex(ns[0]), k, hex(x), hex(ns[0] - k)))
            else:
                answers.add(None)
                parts.append('its %s at +%d: the %d bytes before it are not T2-equal before %s%s' % (
                    b[0], k, k, hex(ns[0]), '' if k > CALLEE_ENTRY else ', and the two are not both called function entries'))
        pc += 4 if is32(old.h(pc)) else 2
    if not parts:
        return None, None
    if len(answers) == 1 and None not in answers:
        a = answers.pop()
        return a, '%s: %s' % ('; '.join(parts), hex(a))
    return None, 'none (%s)' % '; '.join(parts)


def late_methods(rows, d, old, new, disabled):
    """record, t2edit and callee (see above), for the code rows with no answer, no caller vote and only 'unresolved'
    problems. The answers of every method that applies must agree. An Entry trampoline edit decided here gives its
    unresolved resume row the edit + 5, as the pointer vote does (it has no evidence of its own)."""
    known = {r['old'] & ~1: r['new'] & ~1 for r in rows if r['new'] is not None and not r['problems'] and
             not r.get('short') and old.has(r['old'] & ~1)}
    decided = []
    for r in rows:
        x = r['old'] & ~1
        if r['kind'] not in PREFIX_KINDS or r['new'] is not None or not r['problems'] or not old.has(x) or \
                not all(p.startswith('unresolved') for p in r['problems']) or \
                any(not r['methods'].get(k, 'none').startswith('none') for k in ('call', 't2site')):
            continue
        got = {}
        for name, fn in (('t2edit', lambda: t2_edit_answer(old, new, r, known) if r['kind'] == 'edit' and
                          r['edit']['kind'] == 'bl' else (None, None)),
                         ('record', lambda: record_answer(old, new, x)),
                         ('callee', lambda: callee_answer(old, new, x, known))):
            if name in disabled:
                r.setdefault('late', {})[name] = 'none (disabled)'
                continue
            ans, text = fn()
            if ans is not None:
                r['methods'][name] = text
                got[name] = ans
            elif text is not None:
                r.setdefault('late', {})[name] = text    # shown only if the row ends unresolved (run())
        if len(set(got.values())) > 1:
            r['problems'].append('%s disagree' % ' and '.join('%s %s' % (k, hex(v)) for k, v in sorted(got.items())))
        elif got:
            r['new'], r['problems'] = next(iter(got.values())) | (r['old'] & 1 if r['kind'] == 'link' else 0), []
            decided.append(r)
    for r in decided:
        if r['kind'] == 'edit' and r['name'].startswith('Entry trampoline '):
            resume = [x for x in rows if x['kind'] == 'link' and x['name'] == 'resume_' + r['name'].removeprefix('Entry trampoline ')]
            if len(resume) == 1 and resume[0]['new'] is None and all(p.startswith('unresolved') for p in resume[0]['problems']):
                resume[0]['new'], resume[0]['problems'] = r['new'] + 5, []
                resume[0]['methods']['resume'] = 'its edit + 5 (the edit decided by %s)' % ', '.join(
                    k for k in ('t2edit', 'record', 'callee') if not r['methods'].get(k, 'none').startswith('none'))


def owner_check(r, rows, old, new):
    """owner: (ok, text or None) for a weak signature with no edge to corroborate it. The old value | 1 (a code pointer)
    is a literal that a pc-relative load inside the bounded body of a resolved code row f reads, and the answer | 1 a
    literal that a load inside the bounded body of f's derived value reads: the function that passes the pointer was
    derived, and in the new image it passes the answer. Text None: no load of the old pointer lies in a resolved row."""
    x, y = r['old'] & ~1, r['new'] & ~1
    owners = sorted((q['old'] & ~1, q['new'] & ~1, q['name']) for q in rows if q is not r and q['new'] is not None and
                    not q['problems'] and not q.get('short') and q['kind'] in PREFIX_KINDS and old.has(q['old'] & ~1))
    starts = [o[0] for o in owners]
    loads = [q for lit in old.word_sites(x | 1) for q, sub in Deriver(old, new).load_sites(lit) if not sub]
    found = []
    for q in loads:
        i = bisect.bisect_right(starts, q) - 1
        if i < 0 or not q < fn_end(old, starts[i]):
            continue
        f_old, f_new, name = owners[i]
        hits = [p for p, ref in literal_loads(new, f_new, fn_end(new, f_new)) if ref[1] == 4 and new.has(ref[0], 4) and
                new.w(ref[0]) == y | 1]
        found.append((q, name, f_old, f_new, hits))
    if not found:
        return False, None
    good = [f for f in found if f[4]]
    text = '; '.join('the old load at %s in %s (%s) %s' % (
        hex(q), name, hex(f_old), 'and the load(s) at %s in its derived %s read %s' % (','.join(map(hex, hits)), hex(f_new), hex(y | 1))
        if hits else 'has no load of %s in its derived %s' % (hex(y | 1), hex(f_new))) for q, name, f_old, f_new, hits in found)
    return bool(good) and len(good) == len(found), text if good and len(good) == len(found) else 'none (%s)' % text


def retarget_check(r, d, old, new):
    """retarget: (ok, text) for a row whose one problem is 'edge pool disagrees'. Every pooled new address Y other than
    the derived X' comes from an old BL/B.W to the row that a matched window pairs with a BL/B.W to Y, and BL immediates
    are masked, so the window matches when stock calls another function there. It holds when the derived value is
    decided by a forward signature window of at least 32 bytes; no Y holds the old function (every forward signature
    window of the old address has a masked mismatch at Y); and the caller votes for X', counting each site behind a Y
    that is not a counted vote as a vote for its Y, are at least three quarters."""
    x, xn = r['old'] & ~1, r['new'] & ~1
    rep = r.get('sigrep', {})
    if rep.get('short', True) or rep.get('note') == 'tsig' or not r['methods'].get('sig', '').startswith('unique'):
        return False, 'none (the derived value is not decided by a forward signature window of at least 32 bytes)'
    ys = sorted(d.edge_pool.get(x, set()) - {xn})
    held = []
    for y in ys:
        for before, after in SIG_WINDOWS:
            if after < 16:
                continue
            data, keep, _, _ = masked_window(old, x + before, x + after)
            if not new.has(y + before, len(data)) or \
                    not any((new.raw[y + before - FLASH + k] ^ data[k]) & keep[k] for k in range(len(data))):
                held.append('%s (window %d..%d)' % (hex(y), before, after))
                break
    if held:
        return False, 'none (the old function is at %s too)' % ', '.join(held)
    voted = {}
    for s in old.branch_sites().get(x, [])[:12]:
        ns = d.site(s)
        b = branch(new, ns) if ns is not None else None
        if b:
            voted[s] = b[1]
    t2 = d.t2_callers(x)[0]
    extra = sorted({s for y in ys for s in d.edge_sites.get((x, y), ())} - set(voted))
    total = len(voted) + sum(t2.values()) + len(extra)
    good = sum(1 for v in voted.values() if v == xn) + t2.get(xn, 0)
    if good * 4 < total * 3:
        return False, 'none (%d of %d caller votes name %s, counting the sites behind the other edges)' % (good, total, hex(xn))
    return True, '%s: stock calls another function there (no forward window of the old function matches there); %d ' \
        'of %d caller votes name %s, with the %d site(s) behind those edges not counted otherwise' % (
            '; '.join('%s from old site(s) %s' % (hex(y), ','.join(hex(s) for s in sorted(d.edge_sites.get((x, y), ()))))
                      for y in ys), good, total, hex(xn), len(extra))


# ---------------------------------------------------------------- comparisons

# set from the pair's newTreeChanges and from a newer table that leaves the new tree's base (leaving_retired) in check();
# pairRetired (the pair's own retired rows, never derived) and oldAbi (the old base's ABI range starts) in run()
NEW_TREE = {'pruneLink': set(), 'valueToLink': {}, 'retiredLink': set(), 'retiredEdits': set(), 'pairRetired': [],
            'oldAbi': set()}


def leaving_retired(new_fw, key):
    """(link.ld names, edit roles, problems) of the rows that a newer committed table leaving the new tree's base retires,
    when the new tree is on the pair's `to` base and such a table exists in it: the newer pair's own retired block (names
    only, never an address), which the newer table's retire lists must equal (retire_problems); else two empty sets."""
    base = json.loads((new_fw/'build-inputs.json').read_text()).get('stockBase')
    later = [k for k in PAIRS if k[0] == key[1] and (new_fw/PAIRS[k]['table']).exists()]
    if base != key[1] or not later:
        return set(), set(), []
    ret = PAIRS[later[0]].get('retired', {})
    table = json.loads((new_fw/PAIRS[later[0]]['table']).read_text())
    return set(ret.get('link', ())), set(ret.get('edits', ())), retire_problems(ret, table)


def retire_problems(retired, table):
    """A pair's retired block against a table of that pair: the table's provenance.reviewed.universe retire lists
    (retireLinkld, retireEdits, retireAbiRanges) name exactly the block's rows, and the table has no row for any of them.
    Problems (empty when they agree; a pair without the block and a table without the lists agree)."""
    ret, out = retired or {}, []
    pu = table.get('provenance', {}).get('reviewed', {}).get('universe', {})
    for what, mine, theirs in (('retireLinkld', set(ret.get('link', ())), set(pu.get('retireLinkld', {}))),
                               ('retireEdits', set(ret.get('edits', ())), set(pu.get('retireEdits', {}))),
                               ('retireAbiRanges', {hex(a) for a in ret.get('abi', ())},
                                {hex(int(a, 16)) for a in pu.get('retireAbiRanges', {})})):
        if mine != theirs:
            out.append("the table's %s is not the pair's retired block: only in the table %s, only in the block %s" % (
                what, sorted(theirs - mine), sorted(mine - theirs)))
    out += ['table has a link.ld row for retired %s' % r['symbol'] for r in table['linkld'] if r['symbol'] in ret.get('link', ())]
    out += ['table has an edit row for retired %r' % r['role'] for r in table['edits'] if r['role'] in ret.get('edits', ())]
    out += ['table has an ABI range for retired %s' % r['old'] for r in table['stockAbiRanges']
            if int(r['old'], 16) in ret.get('abi', ())]
    return out


def compare_tree(old_u, rows, new_fw, new_img):
    """Problems: the new tree against the derived values."""
    out = []
    # tests/stock_abi_test.py keeps the old base's range starts (keys of the older tables' reviewed changes)
    nu = read_tree(new_fw, new_img, skip_abi=NEW_TREE['oldAbi'])
    prune, to_link = NEW_TREE['pruneLink'], NEW_TREE['valueToLink']
    gone_link, gone_edits = NEW_TREE['retiredLink'], NEW_TREE['retiredEdits']
    # Every name the table leaving the tree's base retires, checked by name against the new tree itself, whether or not
    # it is a row of this pair (the old base's newOnly rows are not: the pair's old tree never had them).
    for what, names, held in (('link.ld', gone_link, nu['link']), ('edit', gone_edits, nu['edits'])):
        for name in sorted(names):
            if name in held:
                out.append("%s %s is retired by the table leaving the tree's base but still in the tree" % (what, name))
    # the pair's retired rows: gone from link.ld and the edits, unless a newOnly row of the new tree carries the name
    # (new_only_pins and new_only_probe check that row; the derivation never saw the retired one)
    only = json.loads((new_fw/'build-inputs.json').read_text()).get('newOnly') or {}
    carried = {r['symbol'] for r in only.get('linkld', [])} | {r['role'] for r in only.get('edits', [])}
    for kind, name, _ in NEW_TREE['pairRetired']:
        if name in (nu['link'] if kind == 'link' else nu['edits'] if kind == 'edit' else ()) and name not in carried:
            out.append("%s %s is retired by the pair but still in the tree, and no newOnly row carries it" % (
                'link.ld' if kind == 'link' else 'edit', name))
    by = {(r['kind'], r['name'], r['old']): r for r in rows}
    for r in rows:
        if r['new'] is None:
            continue
        if r['kind'] == 'link' and r['name'] in prune:
            if r['name'] in nu['link']:
                out.append('link.ld %s is pruned (newTreeChanges) but still defined' % r['name'])
            continue
        if r['kind'] == 'link' and r['name'] in gone_link or r['kind'] == 'edit' and r['name'] in gone_edits:
            continue   # checked by name above; a retired row is not compared with its derived new address
        if r['kind'] == 'value' and r['old'] in to_link and to_link[r['old']] in gone_link:
            if to_link[r['old']] in nu['link'] or any(v in nu['sites'] for v in (r['new'], r['old'])):
                out.append("value %s: its link.ld symbol %s is retired by the table leaving the tree's base, but the tree "
                           "still has it" % (hex(r['old']), to_link[r['old']]))
            continue
        if r['kind'] == 'value' and r['old'] in to_link:
            sym = to_link[r['old']]
            if nu['link'].get(sym) != r['new']:
                out.append('link.ld %s = %s, derived %s (value %s turned into a link.ld symbol)' % (
                    sym, hex(nu['link'].get(sym) or 0), hex(r['new']), hex(r['old'])))
            for v in (r['new'], r['old']):
                if v in nu['sites']:
                    out.append('value %s is a link.ld symbol now, but the tree still writes it: %s' % (hex(v), dict(nu['sites'][v])))
            continue
        if r['kind'] == 'link':
            got = nu['link'].get(r['name'])
            if got != r['new']:
                out.append('link.ld %s = %s, derived %s' % (r['name'], hex(got or 0), hex(r['new'])))
        elif r['kind'] == 'edit':
            e = nu['edits'].get(r['name'])
            if e is None:
                out.append('edit %r missing' % r['name'])
                continue
            want_off = hex(r['new'] - FLASH)
            if int(e['address'], 16) != r['new'] or int(e['offset'], 16) != r['new'] - FLASH:
                out.append('edit %r address %s offset %s, derived %s / %s' % (
                    r['name'], e['address'], e['offset'], hex(r['new']), want_off))
            before = bytes.fromhex(e['before'])
            actual = new_img.raw[r['new'] - FLASH:r['new'] - FLASH + len(before)]
            if actual != before:
                out.append('edit %r before %s, new image has %s' % (r['name'], e['before'], actual.hex()))
            if e['role'].startswith('Entry trampoline '):
                tb = nu['tramp_bytes'].get(e['role'].removeprefix('Entry trampoline '))
                if tb != before:
                    out.append('trampoline prologue %r != before' % e['role'])
            old_e = r['edit']
            if old_e['kind'] != e['kind'] or not old_e.get('added') and old_e.get('after') is None and e.get('after') is not None:
                out.append('edit %r kind changed' % r['name'])
        elif r['kind'] == 'module':
            if nu['moduleVA'] != r['new'] or nu['module'] != [r['new']]:
                out.append('moduleVA %s / link.ld %s, derived %s' % (hex(nu['moduleVA']), nu['module'], hex(r['new'])))
        elif r['kind'] == 'value':
            new_sites = nu['sites'].get(r['new'], Counter())
            for f, c in r['sites'].items():
                if new_sites.get(f, 0) != c:
                    out.append('%s: %d x %s, old tree had %d x %s' % (f, new_sites.get(f, 0), hex(r['new']), c,
                                                                      hex(r['old'])))
            if r['new'] != r['old'] and r['old'] in nu['sites']:
                out.append('old value %s still in %s' % (hex(r['old']), dict(nu['sites'][r['old']])))
    for f in sorted(set(nu['sites']) - {r['new'] for r in rows if r['new'] is not None}):
        out.append('new tree has a stock-range token %s no old address maps to (%s)' % (hex(f), dict(nu['sites'][f])))
    return out


def pool_context_check(row, old, new):
    """A RAM address with no old-tree row: every literal word of the new address in the new image sits in a pool whose RAM
    neighbours (within 12 words) are, shifted by the row's delta, the neighbours of one literal of the old address in the
    old image; and the old address has no other pool context. Returns problems."""
    o, n = int(row['old'], 16), int(row['new'], 16)
    delta = n - o
    def pools(img, value):
        out = []
        for i in range(0, len(img.raw) - 3, 4):
            if struct.unpack_from('<I', img.raw, i)[0] == value:
                lo, hi = max(0, i - 48), min(len(img.raw) - 3, i + 52)
                out.append(frozenset(w for w in struct.unpack_from('<%dI' % ((hi - lo) // 4), img.raw, lo)
                                     if 0x19000000 <= w < RAM_HI and w != value))
        return out
    new_pools, old_pools = pools(new, n), pools(old, o)
    if not new_pools or not old_pools:
        return ['%s: no literal of %s in the new image or of %s in the old one' % (row['symbol'], hex(n), hex(o))]
    bad = [] if len(new_pools) == len(old_pools) else ['%s: %d literals in the new image, %d in the old' % (
        row['symbol'], len(new_pools), len(old_pools))]
    for np_ in new_pools:
        shifted = {w - delta for w in np_ if (w - delta) >= RAM_LO}
        if not any(len(shifted & op) >= min(3, len(np_)) for op in old_pools):
            bad.append('%s: new pool at literal has no old counterpart shifted by %s' % (row['symbol'], hex(delta)))
    return bad


def compare_table(rows, table, new_img=None, added=frozenset()):
    out = []
    checked = 0
    mine = {(r['kind'], r['name'] if r['kind'] in ('link', 'edit') else r['old']) for r in rows}
    prune, to_link = NEW_TREE['pruneLink'], NEW_TREE['valueToLink']
    mine |= {('link', s) for v, s in to_link.items() if ('value', v) in mine}
    for key in ([('link', r['symbol']) for r in table['linkld']] + [('edit', r['role']) for r in table['edits']] +
                [('abi', int(r['old'], 16)) for r in table['stockAbiRanges']] +
                [('value', int(v['old'], 16)) for v in table['values']]):
        if key[0] == 'link' and key[1] in added:
            continue
        if key not in mine and not (key[0] == 'abi' and any(r['kind'] == 'abi' and r['old'] == key[1] for r in rows)):
            out.append('table row %s %s is not an address of the old tree' % key)
    tl = {r['symbol']: r for r in table['linkld']}
    te = {r['role']: r for r in table['edits']}
    tv = {int(v['old'], 16): v for v in table['values']}
    ta = {(int(r['old'], 16), r['bytes']): r for r in table['stockAbiRanges']}
    for r in rows:
        if r['new'] is None:
            continue
        if r['kind'] == 'link' and r['name'] in prune:
            checked += 1
            if r['name'] in tl:
                out.append('table has a link.ld row for pruned %s' % r['name'])
            continue
        if r['kind'] == 'value' and r['old'] in to_link:
            checked += 1
            t = tl.get(to_link[r['old']])
            if r['old'] in tv:
                out.append('table still has a value row for %s, now link.ld %s' % (hex(r['old']), to_link[r['old']]))
            if not t or int(t['old'], 16) != r['old'] or int(t['new'], 16) != r['new']:
                out.append('table link %s is not %s -> %s' % (to_link[r['old']], hex(r['old']), hex(r['new'])))
            continue
        if r['kind'] == 'link':
            t = tl.get(r['name'])
            if not t:
                out.append('table has no link.ld row for ' + r['name'])
                continue
            checked += 1
            if int(t['old'], 16) != r['old'] or int(t['new'], 16) != r['new']:
                out.append('table link %s %s -> %s, derived %s -> %s' % (r['name'], t['old'], t['new'], hex(r['old']),
                                                                         hex(r['new'])))
        elif r['kind'] == 'edit':
            t = te.get(r['name'])
            if not t:
                out.append('table has no edit row ' + r['name'])
                continue
            checked += 1
            if (int(t['oldAddress'], 16), int(t['newAddress'], 16), int(t['newOffset'], 16)) != \
                    (r['old'], r['new'], r['new'] - FLASH):
                out.append('table edit %r %s -> %s, derived %s' % (r['name'], t['oldAddress'], t['newAddress'],
                                                                  hex(r['new'])))
            if t['oldBefore'] != r['edit']['before']:
                out.append('table edit %r oldBefore %s, old tree %s' % (r['name'], t['oldBefore'], r['edit']['before']))
            if new_img is not None:
                n = len(t['newBefore']) // 2
                got = new_img.raw[r['new'] - FLASH:r['new'] - FLASH + n].hex()
                if got != t['newBefore']:
                    out.append('table edit %r newBefore %s, new image %s' % (r['name'], t['newBefore'], got))
            if 'newBefore' in r and r['newBefore'] != t['newBefore']:
                out.append('table edit %r newBefore %s, derived %s' % (r['name'], t['newBefore'], r['newBefore']))
        elif r['kind'] == 'abi':
            t = ta.get((r['old'], r['abi'][0]))
            if not t:
                out.append('table has no ABI range %s' % hex(r['old']))
                continue
            checked += 1
            if int(t['new'], 16) != r['new']:
                out.append('table ABI range %s -> %s, derived %s' % (t['old'], t['new'], hex(r['new'])))
            if t['oldSHA256'] != r['abi'][1]:
                out.append('table ABI range %s old hash' % t['old'])
            r['abi_new_sha'] = t['newSHA256']
        elif r['kind'] == 'module':
            checked += 1
            if int(table['moduleVA']['new'], 16) != r['new'] or int(table['moduleVA']['old'], 16) != r['old']:
                out.append('table moduleVA %s, derived %s' % (table['moduleVA']['new'], hex(r['new'])))
        elif r['kind'] == 'value':
            t = tv.get(r['old'])
            if not t:
                out.append('table has no value row for %s (old tree sites %s; derived %s)' % (
                    hex(r['old']), r['sites'], hex(r['new'])))
                continue
            checked += 1
            if int(t['new'], 16) != r['new']:
                out.append('table value %s %s -> %s, derived %s' % (t['name'], t['old'], t['new'], hex(r['new'])))
            if dict(t['sites']) != r['sites']:
                out.append('table value %s sites %s, old tree %s' % (t['name'], t['sites'], r['sites']))
    return out, checked


# ---------------------------------------------------------------- main

def load_ap(path, pinned):
    """nuttx_ap.bin of a stock ZIP; its SHA-256 must be the pair's pinned AP hash."""
    if not Path(path).is_file():
        raise SystemExit('stock ZIP not found: %s' % path)
    with zipfile.ZipFile(path) as z:
        raw = z.read('nuttx_ap.bin')
    got = hashlib.sha256(raw).hexdigest()
    if got != pinned:
        raise SystemExit('%s: nuttx_ap.bin sha256 %s, the pair pins %s' % (path, got, pinned))
    return raw


def export_old(dest, cfg):
    # an oldStock outside the repository (('inputs', path)) is not part of the export
    stock = [cfg['oldStock']] if isinstance(cfg['oldStock'], str) else []
    blob = subprocess.run(['git', '-C', str(ROOT), 'archive', cfg['oldTag'], 'firmware', *stock],
                          check=True, capture_output=True).stdout
    with tarfile.open(fileobj=io.BytesIO(blob)) as t:
        t.extractall(dest, filter='data')
    return Path(dest)


def fw_dir(p):
    p = Path(p)
    return p/'firmware' if (p/'firmware'/'link.ld').exists() else p


def pick_pair(text, new_fw):
    """--pair FROM:TO, else the last pair whose table exists in the new tree and whose `to` is its stockBase."""
    if text:
        key = tuple(text.split(':'))
        if key not in PAIRS:
            raise SystemExit('--pair %s is not one of %s' % (text, ', '.join('%s:%s' % k for k in PAIRS)))
        return key
    base = json.loads((new_fw/'build-inputs.json').read_text()).get('stockBase')
    have = [k for k, cfg in PAIRS.items() if (new_fw/cfg['table']).exists() and k[1] == base]
    if not have:
        raise SystemExit('no pair table to stock base %s in %s/baseline: pass --pair' % (base, new_fw))
    return have[-1]


def new_stock_path(cfg, key='newStock'):
    kind, rel = cfg[key]
    if kind == 'repo':
        return ROOT/rel
    assert kind == 'inputs', cfg[key]
    inputs = os.environ.get('TURBO_INPUTS')
    if not inputs:
        raise SystemExit('TURBO_INPUTS is not set: export TURBO_INPUTS or pass --stock-new (needed for %s)' % rel)
    return Path(inputs)/rel


def old_abi(old_fw, key):
    """The ABI ranges on the pair's old base. The old tree's stock_abi_test lists them on the first base; for a later
    pair they are walked through the frozen earlier tables in the old tree (never the table of the pair under test),
    each one's old column equal to the previous result. None for the first pair (the listed ranges as they are)."""
    keys = list(PAIRS)
    if key == keys[0]:
        return None
    ranges, at = abi_listed(old_fw), keys[0][0]
    for k in keys[:keys.index(key)]:
        t = json.loads((old_fw/PAIRS[k]['table']).read_text())
        assert (t['from'], t['to']) == k and k[0] == at, 'old tree table %s is not the pair %s:%s' % (
            PAIRS[k]['table'], *k)
        rs = {(int(r['old'], 16), r['bytes'], r['oldSHA256']): r for r in t['stockAbiRanges']}
        assert sorted(rs) == sorted(ranges), 'old tree table %s: ABI old column is not the previous ranges' % (
            PAIRS[k]['table'])
        ranges, at = [(int(rs[x]['new'], 16), rs[x]['bytes'], rs[x]['newSHA256']) for x in ranges], k[1]
    assert at == key[0], 'no table chain to %s in the old tree' % key[0]
    return ranges


def stack_call(img, q):
    """('bl', target) of the first BL within 8 instructions after the 16-bit ldr rt,[pc,#] at q, when rt is stored to the
    stack (str rt,[sp,#i]; str.w rt,[sp,#i]; strd with rt) before it; else None."""
    rt, pc, stored = (img.h(q) >> 8) & 7, q + 2, False
    for _ in range(8):
        if not img.has(pc, 4):
            return None
        hw = img.h(pc)
        if is32(hw):
            b, h2 = branch(img, pc), img.h(pc + 2)
            if b:
                return b if stored and b[0] == 'bl' else None
            stored |= (hw == 0xe9cd and rt in (h2 >> 12, (h2 >> 8) & 0xf)) or (hw == 0xf8cd and h2 >> 12 == rt)
            pc += 4
        else:
            stored |= hw >> 11 == 0b10010 and (hw >> 8) & 7 == rt
            pc += 2
    return None


def near_pair(d, old, q):
    """The new address of old site q from the nearest neighbour within 8 bytes that site() pairs, when the bytes from the
    neighbour to q (inclusive of q's halfword) are equal in both images and every pairing neighbour agrees; else None."""
    answers = set()
    for k in (-2, 2, -4, 4, -6, 6, -8, 8):
        n = d.site(q + k)
        if n is None:
            continue
        lo, hi = min(0, k), max(0, k) + 2
        if not old.has(q + lo, hi - lo) or not d.new.has(n - k + lo, hi - lo) or \
                old.raw[q + lo - FLASH:q + hi - FLASH] != d.new.raw[n - k + lo - FLASH:n - k + hi - FLASH]:
            return None
        answers.add(n - k)
    return answers.pop() if len(answers) == 1 else None


def itcm_veneer(img, at):
    """The Thumb ITCM address of a flash veneer `ldr.w pc,[pc,#-0]; .word target` at at, else None."""
    if not img.has(at, 8) or (img.h(at), img.h(at + 2)) != (0xf85f, 0xf000):
        return None
    word = img.w(at + 4)
    return word if word & 1 and word < FLASH else None


POINTER_RECORD = 24   # addedPointers: the bytes on each side of the stored pointer whose code pointers must pair too


def pointer_proof(d, old, new, value, derived):
    """addedPointers: (problems, text) for a callback reached only through a stored pointer. The old value | 1 is stored
    at exactly one aligned word W of the old image and the derived value | 1 at exactly one W' of the new image, and the
    record around them pairs: every other word within POINTER_RECORD bytes of W that is a code pointer of the old image
    (odd, inside it) whose function a forward signature of at least 32 bytes places (sig, not weak) holds that answer | 1
    at the same distance from W'; at least three do."""
    so, sn = stored_words(old, value | 1), stored_words(new, (derived or 0) | 1) if derived is not None else []
    if len(so) != 1 or len(sn) != 1:
        return ['the old value is stored at %d aligned word(s) of the old image and the derived one at %d of the new, '
                'not one each' % (len(so), len(sn))], None
    w, wn, agree, why = so[0], sn[0], 0, []
    for k in range(-POINTER_RECORD, POINTER_RECORD + 1, 4):
        if not k or not old.has(w + k, 4) or not new.has(wn + k, 4):
            continue
        p = old.w(w + k)
        if not p & 1 or not old.has(p & ~1, 2):
            continue
        ans, rep = d.sig(p & ~1)
        if ans is None or rep['short']:
            continue
        if new.w(wn + k) == ans | 1:
            agree += 1
        else:
            why.append('the record word at %+d holds %s, its pointer %s pairs to %s' % (k, hex(new.w(wn + k)), hex(p), hex(ans)))
    if agree < 3:
        why.append('%d record word(s) pair, not at least 3' % agree)
    return why, 'stored pointer %s / %s; %d code pointer(s) of its record pair at the same distance' % (hex(w), hex(wn), agree)


def load_proof(d, old, new, value, derived):
    """addedLoads: (problems, text) for a pc-relative load whose literal the module reads. The old value (its Thumb bit
    set: the module reads it as code) is such a load in the old image, and the derived value a load of the same
    instruction (opcode, register and size; only the offset differs) in the new image; each literal is a RAM address,
    and the literal votes for the old one (every load of that word, paired) name the new one by at least three quarters."""
    at, nat = value & ~1, (derived & ~1) if derived is not None else None
    ro, rn = literal_ref(old, at), literal_ref(new, nat) if nat is not None else None
    if not ro or not rn or ro[1:] != rn[1:] or ro[1] != 4:
        return ['the old value and the derived one are not both a 4-byte pc-relative load of one form'], None
    same = (old.h(at) & 0xff00) == (new.h(nat) & 0xff00) if ro[2] == 2 else \
        old.h(at) == new.h(nat) and (old.h(at + 2) & 0xf000) == (new.h(nat + 2) & 0xf000)
    lo, ln = old.w(ro[0]), new.w(rn[0])
    votes = d.lit_votes(lo)
    top, n = votes.most_common(1)[0] if votes else (None, 0)
    why = [] if same else ['the loads differ in opcode or register (%04x / %04x)' % (old.h(at), new.h(nat))]
    if not (RAM_LO <= lo < RAM_HI and RAM_LO <= ln < RAM_HI):
        why.append('the literals %s / %s are not both RAM addresses' % (hex(lo), hex(ln)))
    if top != ln or n * 4 < sum(votes.values()) * 3:
        why.append('the literal votes for %s are %s, not three quarters for %s' % (
            hex(lo), {hex(k): v for k, v in votes.items()} or 'none', hex(ln)))
    return why, 'ldr literal %s / %s; %d/%d literal votes name it' % (hex(lo), hex(ln), n, sum(votes.values()))


def added_entry(added_code, rows, d, old, added_ram=None, added_edits=None, added_call_sites=None, added_raw_edits=None,
                added_pointers=None, added_loads=None):
    """addedCode symbols and addedEdits sites have no old-tree row behind them, so each one's old value must be shown to be
    a function start: an old BL/B.W target with at least one paired caller (T1 or T2) naming the derived value. An
    addedRam symbol must be derived by at least two literal votes. An addedPointers symbol must hold pointer_proof, an
    addedLoads symbol load_proof. Runs after every pass that can resolve a row, so nothing clears the problem it adds."""
    for proof, block in ((pointer_proof, added_pointers), (load_proof, added_loads)):
        for name, value in (block or {}).items():
            found = [r for r in rows if r['kind'] == 'link' and r['name'] == name]
            assert len(found) == 1, 'added %s: %d link rows' % (name, len(found))
            r = found[0]
            why, text = proof(d, old, d.new, value, r['new'])
            if why:
                r['problems'].append('added %s: %s' % ('pointer' if proof is pointer_proof else 'load', '; '.join(why)))
            else:
                r['methods']['entry'] = text
    for name, value in (added_ram or {}).items():
        found = [r for r in rows if r['kind'] == 'link' and r['name'] == name]
        assert len(found) == 1, 'addedRam %s: %d link rows' % (name, len(found))
        r = found[0]
        votes = d.lit_votes(value)
        if r['new'] is None or sum(votes.values()) < 2 or votes.most_common(1)[0][0] != r['new']:
            r['problems'].append('addedRam: fewer than two literal votes name the derived value (%s)' % (
                ', '.join('%s: %d' % (hex(k), n) for k, n in votes.items()) or 'no literal vote'))
    for role, (value, _, *proof) in (added_edits or {}).items():
        if not proof or proof[0] != 'pointer':
            continue
        arg = proof[1]
        found = [r for r in rows if r['kind'] == 'edit' and r['name'] == role]
        assert len(found) == 1, 'added edit %s: %d rows' % (role, len(found))
        r, why, ok = found[0], [], 0
        if arg == 'stack':
            # the pointer's load sits in a short ns-bind body that stock has twice, so its own windows hit both copies;
            # a neighbour within 8 bytes that pairs uniquely, with the bytes between equal in both images, pairs it
            for lit in old.word_sites(value | 1):
                for q, sub in d.load_sites(lit):
                    if not sub and q not in d.load_pairs and d.site(q) is None:
                        nq = near_pair(d, old, q)
                        if nq is not None:
                            d.load_pairs[q] = nq
        votes = d.lit_votes(value | 1)
        if r['new'] is None and r['problems'] and all(x.startswith('unresolved') for x in r['problems']) and len(votes) == 1:
            # a stock rewrite left no signature: the one stored pointer (checked below to reach the slot setter) decides,
            # and the row's resume symbol is then this edit + 5 (it has no other evidence either)
            r['new'], r['problems'] = next(iter(votes)) & ~1, []
            r['methods']['lit'] = 'pointer vote %s decides (no signature: stock rewrote the function)' % hex(r['new'] | 1)
            resume = [x for x in rows if x['kind'] == 'link' and x['name'] == 'resume_' + role.removeprefix('Entry trampoline ')]
            if len(resume) == 1 and resume[0]['new'] is None and all(x.startswith('unresolved') for x in resume[0]['problems']):
                resume[0]['new'], resume[0]['problems'] = r['new'] + 5, []
                resume[0]['methods']['resume'] = 'its pointer-decided edit + 5'
        if r['new'] is None or not votes or votes.most_common(1)[0][0] != r['new'] | 1 or len(votes) != 1:
            why.append('literal votes for %s are %s' % (hex(value | 1), {hex(k): n for k, n in votes.items()} or 'none'))
        for lit in old.word_sites(value | 1):
            for q, sub in d.load_sites(lit):
                nq = d.load_pairs.get(q) or d.site(q)
                if nq is None or sub:
                    continue
                new = d.new
                if arg == 'stack':
                    # the pointer is a stack argument: some ldr rt,[pc] whose rt goes to [sp] before the next bl, in both
                    # images; that bl reaches the same consumer (by its signature, or both through an ITCM veneer)
                    bo, bn = stack_call(old, q), stack_call(new, nq)
                    vo, vn = (itcm_veneer(old, bo[1]), itcm_veneer(new, bn[1])) if bo and bn else (None, None)
                    good = old.h(q) & 0xf800 == 0x4800 and new.h(nq) & 0xf800 == 0x4800 and bo and bn and \
                        ((vo is not None and vn is not None) or d.sig(bo[1])[0] == bn[1])
                    if not good:
                        why.append('load %s/%s is not an ldr whose register is stored to the stack before a bl to one consumer' % (
                            hex(q), hex(nq)))
                    else:
                        ok += 1
                    continue
                bo, bn = branch(old, q + 2), branch(new, nq + 2)
                so = d.sig(bo[1])[0] if bo else None
                if old.h(q) & 0xf800 != 0x4800 or (old.h(q) >> 8) & 7 != arg or new.h(nq) & 0xf800 != 0x4800 or \
                        (new.h(nq) >> 8) & 7 != arg or not bo or not bn or bo[0] != 'bl' or bn[0] != 'bl' or so != bn[1]:
                    why.append('load %s/%s is not ldr r%d followed by a bl to one consumer' % (hex(q), hex(nq), arg))
                else:
                    ok += 1
        if not ok:
            why.append('no paired load passes the pointer to the slot setter')
        if why:
            r['problems'].append('added edit (pointer): ' + '; '.join(why))
        else:
            r['methods']['entry'] = 'stored pointer: %d paired ldr %s + bl to one consumer name %s' % (
                ok, 'and stack store' if arg == 'stack' else 'r%d' % arg, hex(r['new'] | 1))
    for role, (value, before, callee) in (added_call_sites or {}).items():
        found = [r for r in rows if r['kind'] == 'edit' and r['name'] == role]
        target = [r for r in rows if r['kind'] == 'link' and r['name'] == callee]
        assert len(found) == 1 and len(target) == 1, 'added call site %s: %d rows, callee %d rows' % (role, len(found), len(target))
        r = found[0]
        why = call_site_check(old, d.new, value, r['new'], before, target[0]['old'], target[0]['new'])
        if why:
            r['problems'].append('added call site: ' + '; '.join(why))
        else:
            r['methods']['entry'] = 'call site: a BL to %s in both images; the masked window occurs once in each' % callee
    for role, (value, before, callee) in (added_raw_edits or {}).items():
        found = [r for r in rows if r['kind'] == 'edit' and r['name'] == role]
        target = [r for r in rows if r['kind'] == 'link' and r['name'] == callee]
        assert len(found) == 1 and len(target) == 1, 'added raw edit %s: %d rows, callee %d rows' % (role, len(found), len(target))
        r = found[0]
        nat, nb, why = raw_edit_site(old, d.new, value, before, target[0]['old'], target[0]['new'])
        weak = 'weak signature without a corroborating edge or caller vote'
        if not why and r['new'] is None and all(x.startswith('unresolved') for x in r['problems']):
            # the site's own bytes changed (no signature holds them): the two context windows decide
            r['new'], r['problems'] = nat, []
        elif not why and r['new'] == nat and r['problems'] == [weak]:
            # only the code before the site pairs by signature (its own bytes changed); the context after the changed
            # bytes, a forward window of its own, pairs once in each image at the same site and corroborates it
            r['problems'] = []
        if why:
            r['problems'].append('added raw edit: ' + '; '.join(why))
        elif r['new'] != nat:
            r['problems'].append('added raw edit: the context windows name %s, the derivation %s' % (hex(nat), hex(r['new'])))
        else:
            r['newBefore'] = nb
            r['methods']['entry'] = 'raw edit: the masked context on each side occurs once in each image; new before %s ends in a BL to %s' % (nb, callee)
    for kind, name, value in [('link', n, v) for n, v in added_code.items()] + \
            [('edit', role, v) for role, (v, _, *proof) in (added_edits or {}).items() if not proof]:
        found = [r for r in rows if r['kind'] == kind and r['name'] == name]
        assert len(found) == 1, 'added %s %s: %d rows' % (kind, name, len(found))
        r, at = found[0], value & ~1
        calls = d.callers(at) + d.t2_callers(at)[0]
        if not old.branch_sites().get(at):
            r['problems'].append('added %s: the old value is not the target of any old BL/B.W' % kind)
        elif r['new'] is None or not calls.get(r['new'] & ~1):
            r['problems'].append('added %s: no paired caller names the derived value (%s)' % (kind, 
                ', '.join('%s: %d' % (hex(k), n) for k, n in calls.items()) or 'no paired caller'))
        else:
            r['methods']['entry'] = 'old BL/B.W target; %d paired caller vote(s) name %s' % (calls[r['new'] & ~1], hex(r['new'] & ~1))


def run(old_fw, new_fw, table_path, old, new, cfg, abi=None, derive_only=False, disabled=frozenset()):
    u, rows, d, derived = derive(old_fw, old, new, abi, cfg['stringChanges'], disabled, cfg.get('addedCode'),
                                 cfg.get('addedRam'), cfg.get('addedEdits'), cfg.get('addedCallSites'), cfg.get('addedRawEdits'),
                                 cfg.get('retired'), cfg.get('addedPointers'), cfg.get('addedLoads'))
    # the known-bad check runs before the reviewed splits, so that its split case stays load-bearing, and again after
    # them, when it must find the good value on every row a reviewed split resolved
    kb_lines, kb_fails = known_bad(cfg, rows, d, old, new)
    rs_lines, rs_fails, applied = reviewed_splits(cfg, rows, d, old, new, disabled)
    kb_lines += rs_lines
    kb_fails += rs_fails
    if applied:
        lines, fails = known_bad(cfg, rows, d, old, new, applied)
        kb_lines += lines
        kb_fails += fails
    re_lines, re_fails, _ = reviewed_entries(cfg, rows, d, old, new, disabled, {a for k, _, a in u['retired'] if k == 'edit'})
    kb_lines += re_lines
    kb_fails += re_fails
    rs_lines, rs_fails = reviewed_sites(cfg, rows, old, new, disabled)
    kb_lines += rs_lines
    kb_fails += rs_fails
    added_entry(cfg.get('addedCode') or {}, rows, d, old, cfg.get('addedRam'), cfg.get('addedEdits'), cfg.get('addedCallSites'),
                cfg.get('addedRawEdits'), cfg.get('addedPointers'), cfg.get('addedLoads'))
    for r in rows:      # why record, t2edit, callee or owner did not decide, for a row that no later pass resolved
        if not resolved(r):
            r['methods'].update(r.get('late', {}))
    row_problems, problems = [], list(u['retiredProblems'])
    for r in rows:
        row_problems += ['%s %s %s: %s' % (r['kind'], r['name'], hex(r['old']), p) for p in r['problems']]
        if r['new'] is None and not r['problems']:
            row_problems.append('%s %s %s: unresolved' % (r['kind'], r['name'], hex(r['old'])))
        if r['kind'] == 'edit':
            e = r['edit']
            if old.raw[r['old'] - FLASH:r['old'] - FLASH + len(e['before']) // 2].hex() != e['before']:
                problems.append('old edit %r before bytes do not match the old image' % r['name'])
    if derive_only:
        return u, rows, d, derived, row_problems, problems, [], [], 0, None, (kb_lines, kb_fails)
    # the table of the pair under test is read only now, after the derivation
    cf_lines, cf_fails = comment_corrections(cfg, rows, new)
    kb_lines += cf_lines
    kb_fails += cf_fails
    table = json.loads(table_path.read_text())
    # the pair's retired rows (not derived) and the old base's ABI range starts, for compare_tree and mutation()
    NEW_TREE['pairRetired'] = list(u['retired'])
    NEW_TREE['oldAbi'] = {a for a, _, _ in u['abi']} | {a for k, _, a in u['retired'] if k == 'abi'}
    tree_problems = compare_tree(u, rows, new_fw, new)
    added = [r for r in table['linkld'] if r['symbol'] in cfg['addedAfterOldTree']]
    table_extra = [x for r in added for x in pool_context_check(r, old, new)]
    link_text = (new_fw/'link.ld').read_text()
    for r in added:
        if '%s = %s;' % (r['symbol'], r['new']) not in link_text:
            table_extra.append('link.ld does not define %s = %s' % (r['symbol'], r['new']))
    table_problems, table_checked = compare_table(rows, table, new, cfg['addedAfterOldTree'])
    table_problems += table_extra + retire_problems(cfg.get('retired'), table)
    for r in rows:
        if r['kind'] == 'abi' and r['new'] is not None and 'abi_new_sha' in r:
            n = r['abi'][0]
            got = hashlib.sha256(new.raw[r['new'] - FLASH:r['new'] - FLASH + n]).hexdigest()
            if got != r['abi_new_sha']:
                table_problems.append('ABI range %s: new image hash %s != table %s' % (hex(r['new']), got,
                                                                                       r['abi_new_sha']))
    return u, rows, d, derived, row_problems, problems, tree_problems, table_problems, table_checked, table, (
        kb_lines, kb_fails)


def known_bad(cfg, rows, d, old, new, must_find=frozenset()):
    """The known-bad check of every knownBad entry: (printed lines, failures). must_find: names a reviewed split
    resolved; for them only case 1 (resolved to the good value) passes."""
    lines, fails = [], []
    byname = {r['name']: r for r in rows if r['kind'] == 'link'}
    for name, kb in cfg['knownBad'].items():
        bad, good = kb['bad'], kb['good']
        r = byname.get(name)
        if r is None:
            lines.append('known bad: %s is not a link.ld symbol of the old tree -> FAIL' % name)
            fails.append('known bad %s not in the old tree' % name)
            continue
        at = r['old'] & ~1
        fwd, back = [], []
        for before, after in SIG_WINDOWS:
            data, keep, _, _ = masked_window(old, at + before, at + after)
            p = (bad & ~1) + before - FLASH
            n = sum(1 for k in range(len(data)) if (new.raw[p + k] ^ data[k]) & keep[k])
            (fwd if after >= 16 else back).append('%d..%d:%d' % (before, after, n))
        fwd_ok = all(not x.endswith(':0') for x in fwd) if kb['windowsDiffer'] else True
        votes = d.callers(at)
        no_bad = fwd_ok and votes.get(bad & ~1, 0) == 0
        # Case 1, any entry: the row resolved to the good value, with a caller vote for it.
        found = no_bad and resolved(r) and r['new'] == good and votes.get(good & ~1, 0) > 0
        # Case 2, split=True entries only: the row is unresolved and its one problem is the sig/call disagreement,
        # the callers' winner is the good value (Thumb bit stripped) with at least 3/4 of all caller votes.
        split, why_not = False, ''
        if not found and name in must_find:
            why_not = 'a reviewed split resolved this row, so it must resolve to the good value'
        elif not found and kb.get('split') is True:
            sig_ans = d.sig(at)[0]
            top, n = votes.most_common(1)[0] if votes else (None, 0)
            total = sum(votes.values())
            if not no_bad:
                why_not = 'the bad value has caller votes' if fwd_ok else 'a forward window matches the bad value'
            elif r['new'] is not None:
                why_not = 'the row resolved to %s, not the good value' % hex(r['new'])
            elif sig_ans is None or top is None or \
                    r['problems'] != ['sig %s and call %s disagree' % (hex(sig_ans), hex(top))]:
                why_not = 'its one problem is not "sig and call disagree": %s' % '; '.join(r['problems'])
            elif top != good & ~1 or n * 4 < total * 3:
                # 3/4 of the votes for the good value also makes it the callers' winning address
                why_not = 'vote count: the good value %s has %d of %d caller votes, under three quarters (the ' \
                          "callers' winning address is %s)" % (hex(good & ~1), votes.get(good & ~1, 0), total, hex(top))
            elif (good & 1) != (r['old'] & 1):
                why_not = 'the good value does not keep the old Thumb bit'
            else:
                split = True
        ok = found or split
        case = ('REJECTED/FOUND (resolved to the good value)' if found else
                'REJECTED, SPLIT AND UNRESOLVED (bad value has no caller vote; callers pick the good value, the '
                'signature another address; the row stays unresolved for a reviewed decision)' if split else
                'FAIL' + (' (split case not met: %s)' % why_not if why_not else ''))
        lines.append('known bad%s: %s old %s; bad value %s: masked mismatches in the windows over the address %s%s, '
                     'over the code before it %s; caller votes %s; derived %s (expected %s)%s -> %s' % (
                         ' (after the reviewed splits)' if must_find else '',
                         name, hex(r['old']), hex(bad), ' '.join(fwd),
                         '' if kb['windowsDiffer'] else ' (not asserted)', ' '.join(back),
                         {hex(k): v for k, v in votes.items()},
                         hex(r['new']) if r['new'] is not None else 'none (%s)' % '; '.join(r['problems']), hex(good),
                         ' [split=True]' if kb.get('split') is True else '', case))
        if not ok:
            fails.append('known bad %s not rejected%s' % (name, ' after the reviewed splits' if must_find else ''))
    return lines, fails


def reviewed_splits(cfg, rows, d, old, new, disabled):
    """Apply the pair's reviewedSplits block (see PAIRS): (printed lines, failures, names it resolved)."""
    lines, fails, applied = [], [], set()
    for key, e in cfg.get('reviewedSplits', {}).items():
        named = [r for r in rows if r['kind'] == 'link' and r['old'] == key]
        if not named:
            fails.append('reviewedSplits %s is not a link.ld value of the old tree' % hex(key))
            continue
        x, y = key & ~1, e['new'] & ~1
        for r in named:
            if 'reviewed-split' in disabled:
                r['methods']['reviewed-split'] = 'none (disabled)'
                continue
            why = []
            want = ['sig %s and call %s disagree' % (hex(e['decoy']), hex(y))]
            if r['problems'] != want:
                why.append('its problems are %s, not %s' % (r['problems'], want))
            if r['methods'].get('call') != e['votes']:
                why.append('call is %r, not %r' % (r['methods'].get('call'), e['votes']))
            for img, at, (n, h), side in ((old, x, e['old'], 'old'), (new, y, e['newBytes'], 'new')):
                got_n = fn_end(img, at) - at if img.has(at, 2) else None
                got_h = hashlib.sha256(img.raw[at - FLASH:at - FLASH + n]).hexdigest() if img.has(at, n) else None
                if got_n != n or got_h != h:
                    why.append('the %s bounded body at %s is %s bytes, sha256 %s, not %d bytes %s' % (
                        side, hex(at), got_n, got_h, n, h))
            if (e['new'] & 1) != (key & 1):
                why.append('new does not keep the old Thumb bit')
            pooled = d.edge_pool.get(x, set()) - {y}
            if pooled:
                why.append('the edge pool also maps the old function to %s' % ','.join(hex(p) for p in sorted(pooled)))
            if why:
                r['methods']['reviewed-split'] = 'none (entry %s does not apply: %s)' % (hex(key), '; '.join(why))
                lines.append('reviewed split: %s %s: entry %s does not apply (%s); the row stays unresolved' % (
                    r['name'], hex(r['old']), hex(key), '; '.join(why)))
                continue
            r['new'] = e['new']
            r['problems'] = []
            r['methods']['reviewed-split'] = 'entry %s: %s, decoy %s, %s, old %d bytes %s, new %d bytes %s: %s' % (
                hex(key), hex(e['new']), hex(e['decoy']), e['votes'], e['old'][0], e['old'][1][:12],
                e['newBytes'][0], e['newBytes'][1][:12], e['reason'])
            seen = d.edge_pool.get(x)
            if seen:
                r['methods']['edge'] = '%d pooled edge(s) -> %s' % (len(seen), ','.join(hex(p) for p in sorted(seen)))
            applied.add(r['name'])
            lines.append('reviewed split: %s %s -> %s (entry %s: the row\'s one problem is the sig/call disagreement '
                         'with decoy %s; call %s; old and new bounded bodies match their pinned hashes)' % (
                             r['name'], hex(r['old']), hex(e['new']), hex(key), hex(e['decoy']), e['votes']))
    return lines, fails, applied


def reviewed_entries(cfg, rows, d, old, new, disabled, retired_at=frozenset()):
    """Apply the pair's reviewedEntries block (see PAIRS) to every edit row at a listed old address: (printed lines,
    failures, names it resolved). retired_at: the old addresses of the pair's retired edits, which have no row here (an
    entry for one applies to the newOnly probe's row)."""
    lines, fails, applied = [], [], set()
    for key, e in cfg.get('reviewedEntries', {}).items():
        named = [r for r in rows if r['kind'] == 'edit' and r['old'] == key]
        if not named and key in retired_at:
            lines.append('reviewed entry: %s is a retired edit of the pair, not derived here (the entry applies to a '
                         'newOnly counterpart there)' % hex(key))
            continue
        if not named:
            fails.append('reviewedEntries %s is not an edit address of the old tree' % hex(key))
            continue
        edge = 'corroborates the short window: %s->%s' % (hex(e['edge'][0]), hex(e['edge'][1]))
        for r in named:
            if 'reviewed-entry' in disabled:
                r['methods']['reviewed-entry'] = 'none (disabled)'
                continue
            if r['new'] == e['new'] and not r['problems']:
                lines.append('reviewed entry: %s %s already derives to %s; entry %s not needed' % (r['name'], hex(key), hex(e['new']), hex(key)))
                continue
            why = []
            if r['new'] != e['wrong'] or r['problems']:
                why.append('it derives to %s%s, not %s' % (hex(r['new']) if r['new'] is not None else 'nothing',
                                                          ' with problems' if r['problems'] else '', hex(e['wrong'])))
            if r.get('sigrep', {}).get('note') != 'backward windows only':
                why.append('its signature is not backward windows only')
            # a caller vote: any call or t2site record but the placeholder a disabled t2site leaves (fail closed: every
            # other value counts as a vote)
            if any(r['methods'].get(k, 'none (disabled)') != 'none (disabled)' for k in ('call', 't2site')):
                why.append('it has caller votes')
            if r['methods'].get('edge') != edge:
                why.append('its edge record is %r, not %r' % (r['methods'].get('edge'), edge))
            for img, at, want, side in ((old, key, e['oldCallers'], 'old'), (new, e['new'], e['newCallers'], 'new')):
                got = sorted(img.branch_sites().get(at & ~1, []))
                if got != sorted(want) or any(branch(img, s)[0] != 'bl' for s in got):
                    why.append('the %s BL/B.W sites of %s are %s, not BLs at %s' % (
                        side, hex(at), [hex(s) for s in got], [hex(s) for s in sorted(want)]))
            if why:
                if r['new'] == e['wrong'] and not r['problems']:
                    r['problems'].append('reviewedEntries %s: resolved to the reviewed wrong value %s, and the entry does not apply (%s)' % (
                        hex(key), hex(e['wrong']), '; '.join(why)))
                r['methods']['reviewed-entry'] = 'none (entry %s does not apply: %s)' % (hex(key), '; '.join(why))
                lines.append('reviewed entry: %s %s: entry %s does not apply (%s)' % (r['name'], hex(key), hex(key), '; '.join(why)))
                continue
            r['new'] = e['new']
            r['methods']['reviewed-entry'] = 'entry %s: %s, not %s (%s); old BL callers %s, new BL callers %s: %s' % (
                hex(key), hex(e['new']), hex(e['wrong']), edge, ', '.join(map(hex, e['oldCallers'])),
                ', '.join(map(hex, e['newCallers'])), e['reason'])
            applied.add(r['name'])
            lines.append('reviewed entry: %s %s -> %s (entry %s: a backward-only window and one corroborating edge named %s; '
                         'the %d old and %d new BL callers are the listed ones)' % (
                             r['name'], hex(key), hex(e['new']), hex(key), hex(e['wrong']), len(e['oldCallers']), len(e['newCallers'])))
    return lines, fails, applied


def nth_call(img, target, anchor, site_side, ordinal):
    """The ordinal-th BL/B.W site to `target` counted from `anchor` towards `site_side` (+1: after it, -1: before it)."""
    sites = sorted((s for s in img.branch_sites().get(target, []) if (s - anchor) * site_side > 0),
                   key=lambda s: (s - anchor) * site_side)
    return sites[ordinal - 1] if 0 < ordinal <= len(sites) else None


def reviewed_sites(cfg, rows, old, new, disabled):
    """Apply the pair's reviewedSites block (see PAIRS): (printed lines, failures). An entry (old site -> new, anchor,
    ordinal) applies to every edit row at the old site only when all of these hold: the derivation left the row with no
    answer and only 'unresolved' problems; its before is one BL (kind bl) to the old value of a resolved link.ld row, the
    callee; the anchor is a resolved row; the old site is the ordinal-th BL/B.W to the callee counted from the anchor's old
    address towards the site; and `new` is a BL to the callee's derived value, the ordinal-th such site counted from the
    anchor's derived address in the same direction. The row then resolves to `new`; otherwise it keeps its problems and
    the entry is printed with the reason it did not apply."""
    lines, fails = [], []
    for key, e in cfg.get('reviewedSites', {}).items():
        named = [r for r in rows if r['kind'] == 'edit' and r['old'] == key]
        if not named:
            fails.append('reviewedSites %s is not an edit address of the old tree' % hex(key))
            continue
        for r in named:
            if 'reviewed-site' in disabled:
                r['methods']['reviewed-site'] = 'none (disabled)'
                continue
            why, b = [], branch(old, key)
            if r['new'] is not None or not r['problems'] or not all(p.startswith('unresolved') for p in r['problems']):
                why.append('it derives to %s (%s)' % (hex(r['new']) if r['new'] is not None else 'nothing', '; '.join(r['problems'])))
            callee = [q for q in rows if q['kind'] == 'link' and b and q['old'] & ~1 == b[1] and resolved(q)]
            anchor = [q for q in rows if q['name'] == e['anchor'] and q['kind'] in ('link', 'edit') and resolved(q)]
            if r['edit']['kind'] != 'bl' or len(r['edit']['before']) != 8 or not b or b[0] != 'bl' or not callee or \
                    len({q['new'] for q in callee}) != 1:
                why.append('its before is not one BL to a resolved link.ld row')
            if len(anchor) != 1:
                why.append('the anchor %r is not one resolved row' % e['anchor'])
            if not why:
                c_old, c_new = b[1], callee[0]['new'] & ~1
                a_old, a_new = anchor[0]['old'] & ~1, anchor[0]['new'] & ~1
                side = 1 if key > a_old else -1
                got_old, got_new = nth_call(old, c_old, a_old, side, e['ordinal']), nth_call(new, c_new, a_new, side, e['ordinal'])
                nb = branch(new, e['new'])
                if got_old != key:
                    why.append('the old call %d %s %s is %s, not the site' % (e['ordinal'], 'after' if side > 0 else 'before',
                                                                             e['anchor'], hex(got_old) if got_old else None))
                if got_new != e['new'] or not nb or nb[0] != 'bl':
                    why.append('the new call %d %s it is %s, not a BL at %s' % (e['ordinal'], 'after' if side > 0 else 'before',
                                                                               hex(got_new) if got_new else None, hex(e['new'])))
            if why:
                r['methods']['reviewed-site'] = 'none (entry %s does not apply: %s)' % (hex(key), '; '.join(why))
                lines.append('reviewed site: %s %s: entry %s does not apply (%s)' % (r['name'], hex(key), hex(key), '; '.join(why)))
                continue
            r['new'], r['problems'] = e['new'], []
            r['methods']['reviewed-site'] = 'entry %s: %s, call %d %s %s (%s -> %s) to %s in both images: %s' % (
                hex(key), hex(e['new']), e['ordinal'], 'after' if side > 0 else 'before', e['anchor'], hex(a_old), hex(a_new),
                callee[0]['name'], e['reason'])
            lines.append('reviewed site: %s %s -> %s (entry %s: the call %d %s %s to %s in both images)' % (
                r['name'], hex(key), hex(e['new']), hex(key), e['ordinal'], 'after' if side > 0 else 'before', e['anchor'],
                callee[0]['name']))
    return lines, fails


def report(rows):
    for r in rows:
        status = 'AGREE' if r['new'] is not None and not r['problems'] else 'FAIL'
        print('%-5s %-6s %-44s %-11s -> %-11s %s' % (
            status, r['kind'], r['name'][:44], hex(r['old']), hex(r['new']) if r['new'] is not None else '?',
            '; '.join('%s: %s' % kv for kv in r['methods'].items())))
        for p in r['problems']:
            print('      problem: ' + p)
    combos = Counter('+'.join(k for k in r['methods'] if not r['methods'][k].startswith('none')) for r in rows)
    print('methods per row: ' + ', '.join('%s %d' % kv for kv in sorted(combos.items(), key=lambda kv: -kv[1])))


JSON_KIND = {'link': 'linkld', 'edit': 'edit', 'value': 'value', 'abi': 'abi-range'}


def resolved(r):
    return r['new'] is not None and not r['problems']


def derive_only_json(key, rows):
    module = next(r for r in rows if r['kind'] == 'module')
    out = []
    for r in rows:
        if r['kind'] == 'module':
            continue
        row = {'kind': JSON_KIND[r['kind']], 'name': r['name'], 'old': hex(r['old']),
               'new': hex(r['new']) if resolved(r) else None,
               'methods': [k for k, v in r['methods'].items() if not v.startswith('none')]}
        if not resolved(r):
            row['reason'] = '; '.join(r['problems']) or 'unresolved'
        out.append(row)
    return {'pair': '%s:%s' % key, 'moduleVA': hex(module['new']) if resolved(module) else None, 'rows': out}


def main(argv=None):
    """Returns 0 on PASS; any other outcome raises SystemExit (1, or 3 for --derive-only with unresolved rows)."""
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--pair', metavar='FROM:TO', help='default: the last pair whose table exists in the new tree')
    ap.add_argument('--old-tree', type=Path, help="the pair's oldTag export (repo root or its firmware/); "
                                                  'default: git archive')
    ap.add_argument('--new-tree', type=Path, default=FW)
    ap.add_argument('--stock-old', type=Path, help="default: the pair's oldStock in the old-tree export")
    ap.add_argument('--stock-new', type=Path, help="default: the pair's newStock (repository or $TURBO_INPUTS)")
    ap.add_argument('--table', type=Path)
    ap.add_argument('--no-mutation', action='store_true', help='skip the mutation check')
    ap.add_argument('--derive-only', action='store_true',
                    help='developer/acceptance flag, never used in gates: derive only, compare with no tree or table')
    ap.add_argument('--json', type=Path, help='with --derive-only: write the derived rows to this JSON file')
    ap.add_argument('--disable-method', action='append', default=[], choices=TEST_METHODS, metavar='NAME',
                    help='acceptance only, needs --derive-only: do not apply this method (repeatable; one of %s)'
                    % ', '.join(TEST_METHODS))
    args = ap.parse_args(argv)
    if args.json and not args.derive_only:
        raise SystemExit('--json needs --derive-only')
    if args.disable_method and not args.derive_only:
        raise SystemExit('--disable-method needs --derive-only')
    tmp = Path(tempfile.mkdtemp(prefix='rebase-independent-'))
    try:
        code = check(args, tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    if code:
        raise SystemExit(code)
    return 0


def check(args, tmp):
    derive_only = args.derive_only
    new_fw = fw_dir(args.new_tree)
    key = pick_pair(args.pair, new_fw)
    cfg = PAIRS[key]
    old_root = args.old_tree or export_old(tmp/'old', cfg)
    old_fw = fw_dir(old_root)
    stock_old = args.stock_old or (old_fw.parent/cfg['oldStock'] if isinstance(cfg['oldStock'], str) else new_stock_path(cfg, 'oldStock'))
    stock_new = args.stock_new or new_stock_path(cfg)
    table_path = args.table or new_fw/cfg['table']
    if not derive_only and not table_path.is_file():
        # an existence check only: the table itself is still read only after the derivation
        raise SystemExit('table not found: %s (use --derive-only for a pair whose table is not written yet)'
                         % table_path)
    old, new =Image(load_ap(stock_old, cfg['oldAP']), key[0]), Image(load_ap(stock_new, cfg['newAP']), key[1])
    fails, soft = [], []

    def need(ok, msg, *involved):
        """A failed check; in --derive-only, one whose rows exist and are unresolved is already listed with them.
        A row that is missing from the old tree (None) is never softened: that is an error."""
        if ok:
            return
        if derive_only and involved and all(r is not None for r in involved) and \
                any(not resolved(r) for r in involved):
            soft.append(msg)
        else:
            fails.append(msg)

    disabled = frozenset(args.disable_method)
    print('pair %s:%s (old tree %s)%s%s' % (key[0], key[1], 'given' if args.old_tree else cfg['oldTag'],
                                            ' -- derive-only' if derive_only else '',
                                            ' -- disabled methods: ' + ', '.join(sorted(disabled)) if disabled else ''))
    print('images: old %d bytes, new %d bytes; copy tables old %s new %s' % (
        len(old.raw), len(new.raw), [tuple(map(hex, t)) for t in old.tables], [tuple(map(hex, t)) for t in new.tables]))
    for dst in (0x100000, RAM_LO):
        try:
            so, sn = old.region(dst), new.region(dst)
        except StopIteration:
            fails.append('no copy table entry for dst %s' % hex(dst))
    abi = old_abi(old_fw, key)
    retired_link, retired_edits, leaving_problems = leaving_retired(new_fw, key)
    fails += leaving_problems
    NEW_TREE.update(pruneLink=set(cfg.get('newTreeChanges', {}).get('pruneLink', ())),
                    valueToLink=dict(cfg.get('newTreeChanges', {}).get('valueToLink', {})),
                    retiredLink=retired_link, retiredEdits=retired_edits, pairRetired=[], oldAbi=set())
    if retired_link or retired_edits:
        print('retired by the table leaving %s (not in the new tree): %d link.ld rows, %d edits' % (
            key[1], len(retired_link), len(retired_edits)))
    u, rows, d, derived, row_problems, problems, tree_problems, table_problems, table_checked, table, (
        kb_lines, kb_fails) = run(old_fw, new_fw, table_path, old, new, cfg, abi, derive_only, disabled)
    report(rows)
    fails += problems + tree_problems + table_problems
    if not derive_only:
        fails += row_problems
    for v in cfg['stringChanges']:
        if not any(r['kind'] == 'value' and r['old'] == v for r in rows):
            fails.append('stringChanges %s is not a value of the old tree' % hex(v))
    # NOT_STOCK tokens: none may have a literal in either stock image (region bounds are checked by the table)
    for t, n in sorted(not_stock_seen(old_fw, old).items()):
        v = int(t, 16)
        if v in (FLASH, RAM_LO):
            ok = v == FLASH or old.region(RAM_LO)[2] == v
        else:
            ok = not old.word_sites(v) and not new.word_sites(v)
        print('not stock: %s x%d  %s%s' % (t, n, NOT_STOCK[t], '' if ok else '  <- HAS A STOCK LITERAL'))
        if not ok:
            fails.append('NOT_STOCK token %s has a stock literal' % t)
    # coverage
    universe = (len(u['link']) + len(u['edits']) + len(u['abi']) + 1 + len(u['sites']))
    code_refs = len(u['link']) + len(u['edits']) + 1
    print('coverage: old tree universe %d addresses (%d link.ld + %d edits + module = %d code references; '
          '%d ABI ranges; %d literal values at %d sites), rows checked %d, table rows compared %s' % (
              universe, len(u['link']), len(u['edits']), code_refs, len(u['abi']), len(u['sites']),
              sum(sum(c.values()) for c in u['sites'].values()), len(rows),
              'none (derive-only)' if derive_only else table_checked))
    if u['retired']:
        n = Counter(k for k, _, _ in u['retired'])
        print('coverage: %d more rows of the old tree retired by the pair, not derived (%d link.ld, %d edits, %d ABI '
              'ranges; in neither the new tree nor the table)' % (len(u['retired']), n['link'], n['edit'], n['abi']))
    if len(rows) != universe:
        fails.append('coverage: %d rows for %d universe addresses' % (len(rows), universe))
    if not derive_only and table_checked != universe:
        fails.append('coverage: table compared on %d of %d addresses' % (table_checked, universe))
    # known bad (run before and, when a reviewed split applied, after the reviewedSplits block): always fatal
    for line in kb_lines:
        print(line)
    fails += kb_fails
    byname = {r['name']: r for r in rows if r['kind'] == 'link'}
    # copy region and the strcmp veneer
    for name in COPY_CALLEES:
        r = byname.get(name)
        if r is None:
            fails.append('copy-region callee %s is not in the old tree' % name)
            continue
        ok = r['new'] == r['old'] and 'copy' in r['methods'] and not old.has(r['old'])
        print('copy region: %s %s -> %s (%s)' % (name, hex(r['old']), hex(r['new'] or 0), r['methods'].get('copy')))
        need(ok, 'copy-region callee %s moved or unchecked' % name, r)
    vr = byname.get(STRCMP_VENEER)
    for img, va in ((old, vr and vr['old']), (new, vr and vr['new'])):
        if va is None:
            need(False, 'strcmp veneer on %s not derived' % img.name, vr)
            continue
        r_ = literal_ref(img, va & ~1)
        h1 = img.h(va & ~1)
        tgt = img.w(r_[0]) if r_ else None
        ok = (h1 & 0xff7f) == 0xf85f and (img.h((va & ~1) + 2) >> 12) == 15 and tgt == byname['strcmp']['old']
        print('strcmp veneer on %s at %s: ldr.w pc,[pc] -> %s %s' % (img.name, hex(va), hex(tgt or 0),
                                                                   'OK' if ok else 'FAIL'))
        need(ok, 'strcmp veneer on %s does not reach strcmp' % img.name, vr)
    # resume_X (link.ld) is the trampoline edit X + 4 (+ Thumb bit): two independently derived rows must agree
    edits = {r['name'].removeprefix('Entry trampoline '): r for r in rows if r['kind'] == 'edit'}
    n_resume = 0
    for name, r in byname.items():
        if name.startswith('resume_') and name[7:] in edits:
            e = edits[name[7:]]
            n_resume += 1
            need(r['old'] == e['old'] + 5 and r['new'] == (e['new'] or 0) + 5,
                 '%s %s is not trampoline edit %s + 5' % (name, hex(r['new'] or 0), hex(e['new'] or 0)), r, e)
    print('resume symbols: %d, each the derived trampoline edit + 5' % n_resume)
    if derive_only:
        return derive_only_result(key, rows, fails, soft, args.json)
    # newOnly rows of the new tree (1.0.6.11-only; no table row): pins and the recorded counterparts
    only_problems, only_lines = new_only_check(old_fw, new_fw, old, new, cfg, abi, disabled)
    for line in only_lines:
        print(line)
    fails += only_problems
    # mutation check
    if not args.no_mutation:
        fails += mutation(old_fw, new_fw, table, old, new, rows, cfg['addedAfterOldTree'], d, cfg)
    print()
    agree = sum(1 for r in rows if resolved(r))
    print('result: %d rows, %d agree, %d fail; %d tree problems, %d table problems' % (
        len(rows), agree, len(rows) - agree, len(tree_problems), len(table_problems)))
    for f in fails:
        print('FAIL ' + f)
    if fails:
        return 1
    print('PASS rebase independent: %d addresses re-derived, tree and table agree' % len(rows))
    return 0


def derive_only_result(key, rows, fails, soft, json_path):
    print()
    open_ = [r for r in rows if not resolved(r)]
    print('derive-only: pair %s:%s, %d rows (moduleVA included), %d resolved, %d unresolved; no tree or table compared'
          % (key[0], key[1], len(rows), len(rows) - len(open_), len(open_)))
    for r in open_:
        print('unresolved: %s %s %s: %s' % (r['kind'], r['name'], hex(r['old']), '; '.join(r['problems']) or
                                             'unresolved'))
    for s in soft:
        print('follows from an unresolved row: ' + s)
    if json_path:
        json_path.write_text(json.dumps(derive_only_json(key, rows), indent=1) + '\n')
        print('derive-only: rows written to %s' % json_path)
    if soft and not open_:
        fails.append('%d softened check(s) but no unresolved row to explain them' % len(soft))
    for f in fails:
        print('FAIL ' + f)
    if fails:
        return 1
    if open_:
        print('derive-only UNRESOLVED: known-bad rows pass; %d rows unresolved (exit 3)' % len(open_))
        return 3
    print('derive-only PASS: %d rows resolved, known-bad rows pass' % len(rows))
    return 0


def comment_corrections(cfg, rows, new):
    """newTreeChanges commentFix: a code-comment value row must first derive to `derived` here; it then takes `new`, which
    must be a function entry in the new image by its bytes (a word that a pc-relative load reads right before it, and a
    push {..., lr} at it) and either the derived new address of link.ld `link` or the pinned `body` bytes. Returns
    (printed lines, failures); the compare stage then sees the corrected rows."""
    lines, fails = [], []
    links = {r['name']: r['new'] for r in rows if r['kind'] == 'link'}
    for old_value, fix in cfg.get('newTreeChanges', {}).get('commentFix', {}).items():
        found = [r for r in rows if r['kind'] == 'value' and r['old'] == old_value]
        x, why = fix['new'], []
        if len(found) != 1:
            fails.append('commentFix %s: %d value rows of the old tree' % (hex(old_value), len(found)))
            continue
        r = found[0]
        if r['new'] != fix['derived']:
            why.append('derived %s, the entry says %s' % (hex(r['new'] or 0), hex(fix['derived'])))
        if x & 1 != old_value & 1 or not new.has(x, 8):
            why.append('Thumb bit or address')
        else:
            h1, h2 = new.h(x), new.h(x + 2)
            if not (h1 & 0xff00 == 0xb500 or (h1 == 0xe92d and h2 & 0x4000)):
                why.append('no push {..., lr} at %s' % hex(x))
            if not any(literal_ref(new, pc) and literal_ref(new, pc)[0] == x - 4 for pc in range(x - 4096, x - 4, 2)):
                why.append('no pc-relative load reads the word before %s' % hex(x))
        if 'link' in fix and (links.get(fix['link']) or 0) & ~1 != x:
            why.append('not the derived link.ld %s' % fix['link'])
        if 'body' in fix and hashlib.sha256(new.raw[x - FLASH:x - FLASH + fix['body'][0]]).hexdigest() != fix['body'][1]:
            why.append('the %d bytes at %s are not the pinned ones' % (fix['body'][0], hex(x)))
        if why:
            fails.append('commentFix %s: %s' % (hex(old_value), '; '.join(why)))
            continue
        lines.append('comment fix: value %s derived %s, written %s (%s)' % (
            hex(old_value), hex(r['new']), hex(x), 'link.ld ' + fix['link'] if 'link' in fix else 'pinned body'))
        r['new'] = x
    return lines, fails


def mutation(old_fw, new_fw, table, old, new, rows, added=frozenset(), d=None, cfg=None):
    """Swap one link.ld address and one table address for a neighbour's, in temp copies; both must fail. With a table
    leaving the tree's base, also put back one retired link.ld row and one retired edit of the pair, one retired name of
    each kind that is no row of the pair, and the retired link.ld symbol of each value turned into one (which its value
    row must report); with the pair's own retired block, one link.ld row and one edit of it that no newOnly row carries,
    and the newOnly row of one carried link.ld row and one carried edit dropped (a pair with retiredCases fails when one
    of these four finds no row); and an old-base ABI range start written outside tests/stock_abi_test.py. Each must be
    reported. Then mutation_s3."""
    out = []
    link = [r for r in rows if r['kind'] == 'link' and r['new'] is not None and r['new'] != r['old'] and r['name'] not in NEW_TREE['pruneLink']
            and r['name'] not in NEW_TREE['retiredLink']]
    a, b = link[0], link[1]
    base_tree = set(compare_tree(None, rows, new_fw, new))
    base_table = set(compare_table(rows, table, added=added)[0])
    with tempfile.TemporaryDirectory(prefix='rebase-mutation-') as t:
        tree = Path(t)/'firmware'
        shutil.copytree(new_fw, tree, ignore=shutil.ignore_patterns('__pycache__'))
        p = tree/'link.ld'
        text = p.read_text()
        text2 = re.sub(r'^(%s\s*=\s*)0x[0-9a-fA-F]+;' % re.escape(a['name']), r'\g<1>%s;' % hex(b['new']), text,
                       flags=re.M)
        assert text2 != text
        p.write_text(text2)
        tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and a['name'] in x]
        print('mutation: link.ld %s set to its neighbour %s\'s %s -> %d new tree problem(s) %s%s' % (
            a['name'], b['name'], hex(b['new']), len(tp), 'DETECTED' if tp else 'MISSED', (': ' + tp[0]) if tp else ''))
        if not tp:
            out.append('mutation of link.ld not detected')
        p.write_text(text)
        # a row the table leaving the tree's base retires, put back into the tree (link.ld, then build-inputs.json)
        gone = [r for r in rows if r['new'] is not None and (r['kind'] == 'link' and r['name'] in NEW_TREE['retiredLink'] or
                                                             r['kind'] == 'edit' and r['name'] in NEW_TREE['retiredEdits'])]
        for kind in ('link', 'edit'):
            r = next((x for x in gone if x['kind'] == kind), None)
            if r is None:
                continue
            q = p if kind == 'link' else tree/'build-inputs.json'
            saved = q.read_text()
            if kind == 'link':
                q.write_text(saved + '%s = %s;\n' % (r['name'], hex(r['old'])))
            else:
                spec = json.loads(saved)
                spec['edits'].append({'role': r['name'], 'offset': hex(r['old'] - FLASH), 'address': hex(r['old']),
                                      'before': r['edit']['before'], 'kind': r['edit']['kind'], 'pad': 0})
                q.write_text(json.dumps(spec, indent=2) + '\n')
            tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and r['name'] in x]
            print("mutation: %s %s, retired by the table leaving the tree's base, put back -> %d new tree problem(s) %s%s" % (
                'link.ld row' if kind == 'link' else 'edit', r['name'], len(tp), 'DETECTED' if tp else 'MISSED',
                (': ' + tp[0]) if tp else ''))
            if not tp:
                out.append('mutation: a retired %s put back was not detected' % kind)
            q.write_text(saved)
        # a retired name that is no row of this pair (an old base's newOnly row), put back: reported all the same. The
        # check reads only the name, so the link.ld line takes the derived address of the link row mutated above and the
        # edit the fields of the tree's first edit.
        pair = {(r['kind'], r['name']) for r in rows}
        symbols = set(NEW_TREE['valueToLink'].values())
        for kind in ('link', 'edit'):
            names = NEW_TREE['retiredLink'] - symbols if kind == 'link' else NEW_TREE['retiredEdits']
            name = next((n for n in sorted(names) if (kind, n) not in pair), None)
            if name is None:
                continue
            q = p if kind == 'link' else tree/'build-inputs.json'
            saved = q.read_text()
            if kind == 'link':
                q.write_text(saved + '%s = %s;\n' % (name, hex(a['new'])))
            else:
                spec = json.loads(saved)
                spec['edits'].append(dict(spec['edits'][0], role=name))
                q.write_text(json.dumps(spec, indent=2) + '\n')
            tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and name in x]
            print("mutation: %s %s, retired by the table leaving the tree's base and no row of this pair, put back -> %d new "
                  "tree problem(s) %s%s" % ('link.ld row' if kind == 'link' else 'edit', name, len(tp),
                                            'DETECTED' if tp else 'MISSED', (': ' + tp[0]) if tp else ''))
            if not tp:
                out.append('mutation: a retired %s that is no row of this pair, put back, was not detected' % kind)
            q.write_text(saved)
        # the link.ld symbol of a value this pair turns into a symbol (valueToLink) that the leaving table retires, put
        # back at the value's derived address: the value's own row must report it (the check by name reports it too)
        for value, sym in sorted((o, s) for o, s in NEW_TREE['valueToLink'].items() if s in NEW_TREE['retiredLink']):
            val = next((r for r in rows if r['kind'] == 'value' and r['old'] == value and r['new'] is not None), None)
            if val is None:
                out.append('mutation: value %s (its retired link.ld symbol %s) has no derived row' % (hex(value), sym))
                continue
            saved = p.read_text()
            p.write_text(saved + '%s = %s;\n' % (sym, hex(val['new'])))
            tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and sym in x]
            own = [x for x in tp if x.startswith('value %s: ' % hex(value))]
            print("mutation: link.ld %s, the symbol value %s turned into, retired by the table leaving the tree's base, put "
                  "back -> %d new tree problem(s), %d from the value row %s%s" % (
                      sym, hex(value), len(tp), len(own), 'DETECTED' if own else 'MISSED', (': ' + own[0]) if own else ''))
            if not own:
                out.append('mutation: the retired link.ld symbol of value %s put back was not reported by its value row' % hex(value))
            p.write_text(saved)
        # a row the pair itself retires (never derived) and no newOnly row of the new tree carries, put back into the tree;
        # then a carried one (a newOnly row carries the name: S4 carries 20) with its newOnly row dropped
        only = json.loads((tree/'build-inputs.json').read_text()).get('newOnly') or {}
        carried = {r['symbol'] for r in only.get('linkld', [])} | {r['role'] for r in only.get('edits', [])}
        for kind, part, key_ in (('link', 'linkld', 'symbol'), ('edit', 'edits', 'role')):
            r0 = next((r for r in only.get(part, []) if any(k == kind and n == r[key_] for k, n, _ in NEW_TREE['pairRetired'])), None)
            if r0 is None:
                if cfg is not None and cfg.get('retiredCases'):
                    print('mutation: no newOnly %s row carries a name retired by the pair, and this pair needs one -> FAIL' % kind)
                    out.append('mutation: no newOnly %s row carries a name the pair retires (retiredCases pair)' % kind)
                else:
                    print('mutation: no newOnly %s row carries a name retired by the pair: skipped' % kind)
                continue
            q = tree/'build-inputs.json'
            saved = q.read_text()
            spec = json.loads(saved)
            spec['newOnly'][part] = [r for r in spec['newOnly'][part] if r[key_] != r0[key_]]
            q.write_text(json.dumps(spec, indent=2) + '\n')
            tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and r0[key_] in x]
            print('mutation: %s %s, retired by the pair and carried, its newOnly row dropped -> %d new tree problem(s) %s%s' % (
                'link.ld row' if kind == 'link' else 'edit', r0[key_], len(tp), 'DETECTED' if tp else 'MISSED',
                (': ' + tp[0]) if tp else ''))
            if not tp:
                out.append("mutation: a pair's retired %s whose newOnly row was dropped was not detected" % kind)
            q.write_text(saved)
        for kind in ('link', 'edit'):
            name, value = next(((n, v) for k, n, v in NEW_TREE['pairRetired'] if k == kind and n not in carried), (None, None))
            if name is None:
                if cfg is not None and cfg.get('retiredCases'):
                    print('mutation: no %s retired by the pair that no newOnly row carries, and this pair needs one -> FAIL' % kind)
                    out.append('mutation: no %s the pair retires is left uncarried to put back (retiredCases pair)' % kind)
                else:
                    print('mutation: no %s retired by the pair that no newOnly row carries: skipped' % kind)
                continue
            q = p if kind == 'link' else tree/'build-inputs.json'
            saved = q.read_text()
            if kind == 'link':
                q.write_text(saved + '%s = %s;\n' % (name, hex(value)))
            else:
                spec = json.loads(saved)
                spec['edits'].append({'role': name, 'offset': hex(value - FLASH), 'address': hex(value), 'before': '00bf00bf',
                                      'kind': 'bl', 'pad': 0})
                q.write_text(json.dumps(spec, indent=2) + '\n')
            tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and name in x]
            print('mutation: %s %s, retired by the pair, put back -> %d new tree problem(s) %s%s' % (
                'link.ld row' if kind == 'link' else 'edit', name, len(tp), 'DETECTED' if tp else 'MISSED',
                (': ' + tp[0]) if tp else ''))
            if not tp:
                out.append("mutation: a pair's retired %s put back was not detected" % kind)
            q.write_text(saved)
        # an old-base ABI range start, which tests/stock_abi_test.py may name, written in another scanned file
        if NEW_TREE['oldAbi']:
            a_ = min(NEW_TREE['oldAbi'])
            q = tree/'src'/'mutation_abi_probe.c'
            q.write_text('// %s\n' % hex(a_))
            tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and 'mutation_abi_probe.c' in x]
            print('mutation: old-base ABI range start %s written in src/ -> %d new tree problem(s) %s%s' % (
                hex(a_), len(tp), 'DETECTED' if tp else 'MISSED', (': ' + tp[0]) if tp else ''))
            if not tp:
                out.append('mutation: an old-base ABI range start outside stock_abi_test.py was not detected')
            q.unlink()
        v = max((r for r in rows if r['kind'] == 'value' and r['new'] is not None and RAM_LO <= r['old'] < RAM_HI and r['old'] not in NEW_TREE['valueToLink']),
                key=lambda r: sum(r['sites'].values()))
        f = sorted(v['sites'])[0]
        q = tree/f
        q.write_text(q.read_text().replace(hex(v['new']), hex(v['new'] + 4), 1))
        tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and f in x]
        print('mutation: %s %s set to its neighbour word %s -> %d new tree problem(s) %s%s' % (
            f, hex(v['new']), hex(v['new'] + 4), len(tp), 'DETECTED' if tp else 'MISSED', (': ' + tp[0]) if tp else ''))
        if not tp:
            out.append('mutation of a RAM value not detected')
        mt = json.loads(json.dumps(table))
        row = next(x for x in mt['linkld'] if x['symbol'] == a['name'])
        row['new'] = hex(b['new'])
        tb = [x for x in compare_table(rows, mt, added=added)[0] if x not in base_table and a['name'] in x]
        print('mutation: table %s new set to %s -> %d new table problem(s) %s%s' % (
            a['name'], hex(b['new']), len(tb), 'DETECTED' if tb else 'MISSED', (': ' + tb[0]) if tb else ''))
        if not tb:
            out.append('mutation of the table not detected')
        # the first derived edit row the table has (a row retired by a newer table is derived here but has no row in it)
        e = next(r for r in rows if r['kind'] == 'edit' and r['new'] is not None and
                 any(x['role'] == r['name'] for x in table['edits']))
        mt = json.loads(json.dumps(table))
        row = next(x for x in mt['edits'] if x['role'] == e['name'])
        row['newAddress'] = hex(e['new'] + 2)
        tb = [x for x in compare_table(rows, mt, added=added)[0] if x not in base_table and e['name'] in x]
        print('mutation: table edit %r newAddress +2 -> %d new table problem(s) %s%s' % (
            e['name'], len(tb), 'DETECTED' if tb else 'MISSED', (': ' + tb[0]) if tb else ''))
        if not tb:
            out.append('mutation of a table edit not detected')
        added_edit = next((r for r in rows if r['kind'] == 'edit' and r['edit'].get('added') and r['new'] is not None
                           and r['name'] not in NEW_TREE['retiredEdits']), None)
        if added_edit is not None:
            mt = json.loads(json.dumps(table))
            row = next(x for x in mt['edits'] if x['role'] == added_edit['name'])
            row['newAddress'] = hex(added_edit['new'] + 2)
            tb = [x for x in compare_table(rows, mt, added=added)[0] if x not in base_table and added_edit['name'] in x]
            print('mutation: table added edit %r newAddress +2 -> %d new table problem(s) %s%s' % (
                added_edit['name'], len(tb), 'DETECTED' if tb else 'MISSED', (': ' + tb[0]) if tb else ''))
            if not tb:
                out.append('mutation of an added table edit not detected')
            q = tree/'build-inputs.json'
            text = q.read_text()
            spec = json.loads(text)
            e = next(x for x in spec['edits'] if x['role'] == added_edit['name'])
            e['address'], e['offset'] = hex(added_edit['new'] + 2), hex(added_edit['new'] + 2 - FLASH)
            q.write_text(json.dumps(spec, indent=2) + '\n')
            tp = [x for x in compare_tree(None, rows, tree, new) if x not in base_tree and added_edit['name'] in x]
            print('mutation: build-inputs added edit %r address +2 -> %d new tree problem(s) %s%s' % (
                added_edit['name'], len(tp), 'DETECTED' if tp else 'MISSED', (': ' + tp[0]) if tp else ''))
            if not tp:
                out.append('mutation of an added tree edit not detected')
            q.write_text(text)
    out += mutation_s3(table, old, new, rows, d, cfg or {})
    return out


def mutation_s3(table, old, new, rows, d, cfg):
    """The mutation cases of the checks added for the 1.0.6.11 -> 1.0.7.22 pair (each in memory; each must be reported)."""
    out = []

    def case(label, problems):
        print('mutation: %s -> %d problem(s) %s%s' % (label, len(problems), 'DETECTED' if problems else 'MISSED',
                                                     (': ' + problems[0]) if problems else ''))
        if not problems:
            out.append('mutation not detected: ' + label)

    ret = cfg.get('retired')
    if ret:
        # the table's retire lists and rows against the pair's retired block
        mt = json.loads(json.dumps(table))
        name = sorted(ret['link'])[0]
        mt['provenance']['reviewed']['universe']['retireLinkld'].pop(name)
        case("the table's retireLinkld without %s" % name, retire_problems(ret, mt))
        mt = json.loads(json.dumps(table))
        mt['linkld'].append(dict(mt['linkld'][0], symbol=name))
        case('the table with a link.ld row for retired %s' % name, retire_problems(ret, mt))
        mt = json.loads(json.dumps(table))
        role = sorted(ret['edits'])[0]
        mt['edits'].append(dict(mt['edits'][0], role=role))
        case('the table with an edit row for retired %r' % role, retire_problems(ret, mt))
    # copy region: one byte of the new image changed at the first copy callee
    r = next((x for x in rows if 'copy' in x['methods']), None)
    if r is not None:
        raw = bytearray(new.raw)
        fn = new.file_of(r['old'] & ~1)
        raw[fn + 2] ^= 0xff
        text, ok = copy_check(old, Image(bytes(raw), new.name), r['old'] & ~1)
        case('copy region: one byte of %s changed in the new image' % r['name'], [] if ok else [text])
    # addedPointers / addedLoads: each proof given the derived value of a sibling of its block
    for proof, block in ((pointer_proof, cfg.get('addedPointers')), (load_proof, cfg.get('addedLoads'))):
        names = sorted(block or {})
        if len(names) < 2:
            continue
        got = {x['name']: x for x in rows if x['kind'] == 'link' and x['name'] in names}
        a, b = names[0], names[1]
        case('added %s %s given the derived value of %s' % ('pointer' if proof is pointer_proof else 'load', a, b),
             proof(d, old, new, block[a], got[b]['new'])[0])

    def used(name):
        """The first row a method decided (its text is not 'none ...')."""
        return next((x for x in rows if not x['methods'].get(name, 'none').startswith('none')), None)

    def patched(writes):
        raw = bytearray(new.raw)
        for va, data in writes:
            raw[va - FLASH:va - FLASH + len(data)] = data
        return Image(bytes(raw), new.name)

    # retarget: the old function's first 32 bytes copied to the first other new target of the row's edges
    r = used('retarget')
    if r is not None:
        x = r['old'] & ~1
        y = min(d.edge_pool[x] - {r['new'] & ~1})
        ok, text = retarget_check(r, d, old, patched([(y, old.raw[x - FLASH:x - FLASH + 32])]))
        case('retarget %s: the old function copied to %s' % (r['name'], hex(y)), [] if ok else [text])
    # bounded, backward windows only: the row is the first whose signature note is 'backward windows only' and whose
    # bounded method decided it (bounded_back). A pair that needs such a row (boundedBack) fails when none is decided that
    # way; any other pair prints that it skipped these cases. Each case must leave the row unresolved: the old body copied
    # to the address the backward windows name (bounded), then, on bounded_back itself with the deciding windows of the
    # unpatched images, one unmasked byte of the body at the callers' address changed, and a body T2-equal there whose
    # bounded length is longer.
    r = next((x for x in rows if x.get('sigrep', {}).get('note') == 'backward windows only'
              and not x['methods'].get('bounded', 'none').startswith('none')), None)
    if r is None:
        if cfg.get('boundedBack'):
            print('mutation: bounded: no row is decided by bounded_back, and this pair needs one -> FAIL')
            out.append('mutation: no row decided by bounded_back (boundedBack pair)')
        else:
            print('mutation: bounded: skipped (no row is decided by bounded_back on this pair)')
    else:
        x, y = r['old'] & ~1, r['new'] & ~1
        n = fn_end(old, x) - x
        sig_x = d.sig(x)[0]
        ans, text = Deriver(old, patched([(sig_x, old.raw[x - FLASH:x - FLASH + n])])).bounded(x, sig_x, y)
        case('bounded %s: its body copied to %s' % (r['name'], hex(sig_x)), [] if ans is not None else [text])
        deciding = [w for w in SIG_WINDOWS if pair(old, new, x, (w,))[0] == sig_x]
        if not deciding or any(w[1] > 0 for w in deciding):
            print('mutation: bounded %s: the deciding windows %s are not backward ones -> FAIL' % (r['name'], deciding))
            out.append('mutation: bounded %s: no backward deciding window' % r['name'])
        # the body at the callers' address: one unmasked byte of it changed (the at-y_call body check)
        _, keep, _, _ = masked_window(old, x, x + n, t2=True)
        k = next(i for i in range(n) if keep[i] == 0xff)
        ans, text = Deriver(old, patched([(y + k, bytes([new.raw[y + k - FLASH] ^ 1]))])).bounded_back(x, sig_x, y, x + n, deciding)
        case('bounded %s: one unmasked body byte at %s changed' % (r['name'], hex(y + k)), [] if ans is not None else [text])
        # the bounded length: only a masked field can move a bounded body's end (ldr pc,[sp],#imm returns only with #4,
        # and its imm8 is masked), so the old image gets push {r4,lr}; movs r0,#1; ldr pc,[sp],#4 at the row (8 bytes) and
        # the new one the same with #8, then bx lr, at the callers' address: T2-equal over 8 bytes, bounded length 10
        body = bytes.fromhex('10b501205df804fb')
        old_b = Image(old.raw[:x - FLASH] + body + old.raw[x - FLASH + len(body):], old.name)
        ans, text = Deriver(old_b, patched([(y, bytes.fromhex('10b501205df808fb7047'))])).bounded_back(
            x, sig_x, y, fn_end(old_b, x), deciding)
        case('bounded %s: a body T2-equal at %s with a longer bounded length' % (r['name'], hex(y)), [] if ans is not None else [text])
    # record: the words around the new record cleared
    r = used('record')
    if r is not None:
        wn = stored_words(new, r['new'] | 1)
        writes = [(w + k, bytes(4)) for w in wn for k in range(-POINTER_RECORD, POINTER_RECORD + 1, 4) if k]
        ans, text = record_answer(old, patched(writes), r['old'] & ~1)
        case('record %s: the new record around %s cleared' % (r['name'], ','.join(map(hex, wn))),
             [] if ans is not None else [text])
    # t2edit: the callee's derived value moved by 2
    r = used('t2edit')
    if r is not None:
        known = {x['old'] & ~1: x['new'] & ~1 for x in rows if resolved(x) and old.has(x['old'] & ~1)}
        q = r['old'] + len(r['edit']['before']) // 2 - 4
        known[branch(old, q)[1]] += 2
        ans, text = t2_edit_answer(old, new, r, known)
        case("t2edit %s: the callee's derived value moved by 2" % r['name'], [] if ans is not None else [text])
    # callee: the new entry's prologue replaced by two NOPs
    r = used('callee')
    if r is not None:
        known = {x['old'] & ~1: x['new'] & ~1 for x in rows if resolved(x) and old.has(x['old'] & ~1)}
        ans, text = callee_answer(old, patched([(r['new'] & ~1, bytes.fromhex('00bf00bf'))]), r['old'] & ~1, known)
        case('callee %s: the prologue at %s replaced' % (r['name'], hex(r['new'] & ~1)), [] if ans is not None else [text])
    # owner: the new literals of the answer cleared
    r = used('owner')
    if r is not None:
        ok, text = owner_check(r, rows, old, patched([(w, bytes(4)) for w in stored_words(new, (r['new'] & ~1) | 1)]))
        case("owner %s: the new image's literals of %s cleared" % (r['name'], hex(r['new'] | 1)), [] if ok else [text or 'no owner'])
    # reviewedSites: each entry as it is (control), with new + 2, and with the next ordinal
    for key, e in cfg.get('reviewedSites', {}).items():
        r = next((x for x in rows if x['kind'] == 'edit' and x['old'] == key), None)
        if r is None:
            continue
        for label, change, want in (('as it is', {}, True), ('new + 2', {'new': e['new'] + 2}, False),
                                    ('the next ordinal', {'ordinal': e['ordinal'] + 1}, False)):
            fake = dict(r, new=None, problems=['unresolved: none (no unique window)'], methods=dict(r['methods']))
            fake['methods'].pop('reviewed-site', None)
            reviewed_sites({'reviewedSites': {key: dict(e, **change)}}, [fake if x is r else x for x in rows], old, new, frozenset())
            applied = fake['new'] is not None
            if want:
                print('mutation control: reviewed site %s as it is -> %s' % (r['name'], 'applies' if applied else 'DOES NOT APPLY'))
                if not applied:
                    out.append('reviewed site %s does not apply as it is' % r['name'])
            else:
                case('reviewed site %s with %s' % (r['name'], label), [] if applied else [fake['methods']['reviewed-site']])
    return out


if __name__ == '__main__':
    sys.exit(main())
