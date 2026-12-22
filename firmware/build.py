"""Builds the firmware of this tree from the exact stock ZIP of its base, or audits such a build. A tree that records a release builds
that release again, byte for byte; an open tree's build writes its record beside its ZIP. Never connects to a device."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import struct
import subprocess
import zipfile

HERE = Path(__file__).resolve().parent
FLASH = 0x10190000
# AP_CAP is our own margin, not a limit of the glasses. It came with the upstream fork as a "conservative 9.6 MB
# budget" and no stock code holds it. The real limit, read from the 1.0.6.11 installer (nuttx_ota.bin) and the NOR
# partition table on 2026-12-05 (static reading, nothing run): the `ap` partition is 0x9f0000 = 10,420,224 bytes, and
# the installer refuses an AP only when it is larger than that. PARTITION_END below is that limit minus the 8-byte
# trailer, and the asserts on it must stay: the glasses' log area starts right after the partition.
# Raising AP_CAP toward the partition would give up to 820,224 more bytes. Before a build goes past about 9.56 MB (the
# largest AP reported to have run on this hardware, on an older base): the boot loader has not been read, no code has
# run from the end of the partition, and a larger AP leaves less spare room on the NAND during an update. So raise it
# only when a build needs the room, in steps, after a full update run of an AP that size in the emulator.
AP_CAP = 9_600_000          # the patched AP must stay below this (audit); per base: AP_CAPS
PARTITION_END = 0x10b7fff8  # link.ld: __module_end < AP partition limit
# The cap per stock base. 1.0.7.22: its stock AP alone is 9,258,876 bytes, so the 1.0.6.11 module (827,388 bytes at
# TMG24) does not fit under 9,600,000. AP_CAP_10722 leaves 981,124 bytes of module room above that stock AP and stays
# 180,224 bytes below the 10,420,224-byte partition. A build that comes near it needs a full update run in the emulator
# first (see above).
# Its installer (nuttx_ota.bin 1.0.7.22, module table at file 0x32474) has the same `ap` row as 1.0.6.11's
# (0x27, 0x30190000, 0x9f0000), so PARTITION_END holds for both bases (static reading of the table only).
AP_CAP_10722 = 10_240_000   # 1.0.7.22 only
AP_CAPS = {'1.0.5.5': AP_CAP, '1.0.5.12': AP_CAP, '1.0.6.11': AP_CAP, '1.0.7.22': AP_CAP_10722}
# The Bluetooth core (nuttx_bth.bin): its code view starts at 0x0c000000 (file offset 0), and the stock installer
# (nuttx_ota.bin) refuses a BTH file longer than its partition, 0x180000 bytes.
BTH_CODE = 0x0c000000
BTH_PART_CAP = 0x180000
BTH_FLAGS = ['--target=arm-none-eabi','-mcpu=cortex-m33+nodsp','-mthumb','-mfloat-abi=hard','-mfpu=fpv5-sp-d16',
             '-ffreestanding','-fno-builtin','-Os','-Wall','-Wextra','-Werror']
# The stock bases this tree can be built on: the endpoints of the rebase tables in baseline/ (tools/rebase_apply.py
# TABLES). Everything version-specific (archive name, audit baseline, -DTD_STOCK_* define, the SW_VER/BUILD_VER every
# core must report) is derived from the base string; the hashes are pinned in build-inputs.json.
STOCK_BASES = ('1.0.5.5', '1.0.5.12', '1.0.6.11', '1.0.7.22')
# The bases whose -DTD_STOCK_* define every build carries (stock_defines) and src/stock_layout.h names. A later base
# (1.0.7.22) joined them in the commit that put its layout in stock_layout.h, whose base checks name every define here.
DEFINE_BASES = ('1.0.5.5', '1.0.5.12', '1.0.6.11', '1.0.7.22')
# The startup copy descriptors (file offsets of their <3I src, end, dst>) the audit requires unchanged: ITCM, DTCM A,
# ITCM relocated code, DTCM B, further ITCM copy, SRAM data, copied rodata. 1.0.7.22 moved the SRAM data descriptor
# from +0x598 to +0x5a0 (words read in both images).
STARTUP_DESCRIPTORS = {'1.0.5.5': (0x408, 0x414, 0x574, 0x580, 0x58c, 0x598, 0x674),
                       '1.0.5.12': (0x408, 0x414, 0x574, 0x580, 0x58c, 0x598, 0x674),
                       '1.0.6.11': (0x408, 0x414, 0x574, 0x580, 0x58c, 0x598, 0x674),
                       '1.0.7.22': (0x408, 0x414, 0x574, 0x580, 0x58c, 0x5a0, 0x674)}
CORES = {'nuttx_ap.bin': 'ap', 'nuttx_apc1.bin': 'apc1', 'nuttx_bth.bin': 'bth'}
# The package shape of each base: its exact payload names (OtaFileInfo.json rows; the archive adds OtaFileInfo.json),
# whether the stock ZIP is the official download or a canonical ZIP of pinned members (tools/stock_zip.py), where
# that stock ZIP lives, and whether a build on it may ever become a phone release (False: emulator only; a tree on such
# a base must set emuOnly). No base has False today; it is for a base that is not ready for the glasses.
_PAYLOADS_105 = tuple(sorted(('bt_controller.bin', 'cb_fw_venus.bin', 'fac_test_img.bin', 'images.bin', 'lotties.bin',
    'nuttx_ap.bin', 'nuttx_apc1.bin', 'nuttx_audio.bin', 'nuttx_bth.bin', 'ota_installer_progress.bin',
    'pil_algo_up_demo_nand.dll', 'pil_algo_vad_demo.dll', 'pil_algo_wakeup_dll_nand.dll', 'rives.bin', 'smf.json')))
_PAYLOADS_10611 = tuple(sorted(set(_PAYLOADS_105) - {'rives.bin'} | {'amap_rtos_sdk', 'nuttx_ota.bin'}))
# 1.0.7.22 adds three stock plug-in packages (manifest BurnMode 3, loadable/plugin_apps/). A build carries them, the
# new bt_controller.bin and every other member it does not change byte for byte (audit); it never opens them.
_PAYLOADS_10722 = tuple(sorted(set(_PAYLOADS_10611) | {'com.rayneo.gold_miner.rnp', 'com.rayneo.mini_block.rnp',
    'com.rayneo.virtual_pet.rnp'}))
STOCK_SHAPES = {
    '1.0.5.5': {'payloads': _PAYLOADS_105, 'container': 'official', 'phoneRelease': True,
                'stockZIPPath': ('repo', 'firmware-research/strix-1.0.5.5/stock/Strix-OS-1.0.5.5-original.zip')},
    '1.0.5.12': {'payloads': _PAYLOADS_105, 'container': 'official', 'phoneRelease': True,
                 'stockZIPPath': ('repo', 'firmware-research/strix-1.0.5.12/stock/Strix-OS-1.0.5.12-original.zip')},
    '1.0.6.11': {'payloads': _PAYLOADS_10611,
                 'container': 'canonical-members', 'phoneRelease': True,
                 'stockZIPPath': ('inputs', 'tmg12-emu/stock/Strix-OS-1.0.6.11-members-canonical.zip')},
    # 1.0.7.22: the official ZIP, kept outside the repository (pinned in tools/stock_zip.py OFFICIAL).
    '1.0.7.22': {'payloads': _PAYLOADS_10722, 'container': 'official', 'phoneRelease': True,
                 'stockZIPPath': ('inputs', 'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip')}}
EMU_NOTICE = 'EMULATOR ONLY - NOT FOR DEVICE'


def sha(data, algorithm='sha256'):
    return hashlib.new(algorithm, data).hexdigest()


def run(arguments):
    r = subprocess.run([str(a) for a in arguments], capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(r.stderr)
    return r.stdout


def branch(site,target,link=False):
    delta=(target&~1)-(site+4)
    assert delta%2==0 and -(1<<24)<=delta<(1<<24),'Branch out of range'
    bits=delta&0x1ffffff;s=(bits>>24)&1;i1=(bits>>23)&1;i2=(bits>>22)&1
    j1=1^(i1^s);j2=1^(i2^s)
    return struct.pack('<HH',0xf000|(s<<10)|((bits>>12)&0x3ff),
      (0xd000 if link else 0x9000)|(j1<<13)|(j2<<11)|((bits>>1)&0x7ff))


def decode(site, encoded):
    if len(encoded) != 4:
        raise ValueError('A Thumb branch is four bytes')
    a, b = struct.unpack('<HH', encoded)
    if a & 0xf800 != 0xf000 or b & 0xd000 not in (0x9000, 0xd000):
        raise ValueError('Expected Thumb T4 B.W or BL')
    s = (a >> 10) & 1
    i1 = 1 ^ (((b >> 13) & 1) ^ s)
    i2 = 1 ^ (((b >> 11) & 1) ^ s)
    delta = (s << 24) | (i1 << 23) | (i2 << 22) | ((a & 0x3ff) << 12) | ((b & 0x7ff) << 1)
    if s:
        delta -= 1 << 25
    return ('bl' if b & 0x4000 else 'bw', site + 4 + delta)


# build-inputs.json holds the inputs of a build and, in a tree that records a release, its output pins: what that build made.
# The output pins are the keys below and the after of every edit that is not raw (a raw edit's after is the patch itself, an
# input). An open tree holds none of them: during development nothing about the output is typed or committed.
OUTPUT_PINS = ('moduleBytes', 'moduleSHA256', 'APBytes', 'APSHA256', 'archive')
BTH_OUTPUT_PINS = ('moduleBytes', 'moduleSHA256', 'BTHBytes', 'BTHSHA256')


def without_outputs(spec):
    """The inputs of a build-inputs.json alone: a copy without its output pins, the other keys in their order."""
    inputs = json.loads(json.dumps(spec))
    for part, keys in ((inputs, OUTPUT_PINS), (inputs.get('bth') or {}, BTH_OUTPUT_PINS)):
        for key in keys:
            part.pop(key, None)
        for edit in part.get('edits', []):
            if edit['kind'] != 'raw':
                edit.pop('after', None)
    return inputs


def recorded(spec):
    """Whether the tree records a release's build: it holds the output pins, and then a build must make every one of them
    again. Some pins without the others are no record of anything and are refused. An emuOnly tree is always open: its image
    is never a release."""
    if emu_only(spec) or without_outputs(spec) == spec:
        return False
    missing = []
    for where, part, keys in (('', spec, OUTPUT_PINS), ('bth.', spec.get('bth') or {}, BTH_OUTPUT_PINS if 'bth' in spec else ())):
        missing += [where + key for key in keys if key not in part]
        missing += [where + 'edit %s after' % e.get('role') for e in part.get('edits', []) if e['kind'] != 'raw' and 'after' not in e]
    if missing:
        raise AssertionError('build-inputs.json holds some output pins but not %s: neither an open tree nor the record of a release. '
                             'firmware/tools/release_pins.py open <label> takes the output pins out' % ', '.join(missing))
    return True


def build_record(candidate_path, spec):
    """The pins that an audit holds a ZIP to: the tree's own when it records a release, else the ones its build wrote beside
    the ZIP (build-inputs.pinned.json), and those only when that build had this tree's inputs and its sources as they are
    now (identity.sha256, also beside the ZIP)."""
    if recorded(spec):
        return spec
    path = candidate_path.parent/'build-inputs.pinned.json'
    if not path.is_file():
        raise AssertionError('this tree records no build, and there is no build-inputs.pinned.json beside %s: '
                             'only a build of this tree can be audited here' % candidate_path)
    made = json.loads(path.read_text(encoding='utf-8'))
    if without_outputs(made) != without_outputs(spec):
        raise AssertionError('%s was built from other inputs than this tree\'s build-inputs.json' % candidate_path)
    identity = candidate_path.parent/'identity.sha256'
    if not identity.is_file() or identity.read_text().strip() != tree_identity(spec):
        raise AssertionError('%s was built from other sources than this tree holds now: build the tree again' % candidate_path)
    return made


PIN_FIX = ('These pins are the record of a release\'s build. After a change to a build input, open the next label '
           '(firmware/tools/release_pins.py open <label>); never type a pin to get past this.')


def pin(spec, field, value, record, name=None, fix=PIN_FIX):
    """One output pin. record: write down what this build made (in memory; build() puts it into build-inputs.pinned.json).
    Else the tree's pin must be exactly that. The message names the pin (name, else field) and both values."""
    if not record and spec.get(field) != value:   # a missing pin (a tree with only some of them) fails here too
        raise AssertionError('pin mismatch: %s: build-inputs.json pins %s, this build made %s. %s' % (
            name or field, json.dumps(spec.get(field)), json.dumps(value), fix))
    spec[field] = value

def edit_count(spec):
    """The pinned number of patch sites (build-inputs.json editCount). The build and the audit both require exactly
    that many edits, so a site cannot be added or dropped without changing the pin in the same commit."""
    count = spec.get('editCount')
    assert isinstance(count, int) and not isinstance(count, bool) and count > 0, 'build-inputs.json editCount must be a positive integer'
    assert count == len(spec['edits']), 'pin mismatch: editCount %d, %d edits' % (count, len(spec['edits']))
    return count


EMU_LABEL = re.compile(r'EMU-ONLY-[A-Z0-9]+')
# The names a firmware release may have. This is the only place that knows them: every check here, tools/phone_pins.py and
# tools/release_pins.py ask parse_label.
#   TMGn      TMG28: names no stock base.
#   <base>.r  1.0.7.22.1: the r-th release on stock 1.0.7.22, and on no other base. These come after every TMGn.
# n and r start at 1 and no number has a leading zero, so a release has one spelling and one tag. A label is our name only:
# the version that the cores, the manifest and the phone's update path carry is always the four-part stock base.
_NUMBER = r'(?:0|[1-9][0-9]*)'
_RELEASE_LABEL = re.compile(r'TMG(?P<n>[1-9][0-9]*)|(?P<base>%s(?:\.%s){3})\.(?P<r>[1-9][0-9]*)' % (_NUMBER, _NUMBER))


def parse_label(label):
    """(order, base) of a release label: order sorts the releases, base is the stock base in the name, None for TMGn. None
    for everything else: another spelling, a stock version, a twin's or an EMU-ONLY label."""
    m = _RELEASE_LABEL.fullmatch(label) if isinstance(label, str) else None
    if m is None:
        return None
    if m['n']:
        return (0, int(m['n'])), None
    return (1, *(int(part) for part in label.split('.'))), m['base']


def release_label(root=None):
    """The one place the release label comes from: RELEASE, beside this file. Never the folder name. A release tree holds
    one release label (parse_label); an emuOnly tree holds EMU-ONLY-<NAME>, with no TMG in it (check_label pairs label and
    emuOnly)."""
    label = ((root or HERE)/'RELEASE').read_text().strip()
    if not (parse_label(label) or (EMU_LABEL.fullmatch(label) and 'TMG' not in label)):
        raise AssertionError('RELEASE must hold one label such as TMG28 or 1.0.7.22.1, or EMU-ONLY-<NAME> (no TMG in it) for an emuOnly tree')
    return label


def check_label(label, emu, base):
    """The label of a build (release_label) against the tree. An emuOnly tree is built only under an EMU-ONLY-<NAME> label,
    so an emulator image never carries a release name, and a tree that is not emuOnly is never built under an EMU-ONLY
    label. A release label that names a stock base is built on that base only. The checks here, in emu_only(),
    archive_name() and audit() raise explicitly, so they hold under python3 -O too."""
    if emu:
        if not EMU_LABEL.fullmatch(label):
            raise AssertionError('emuOnly: an emuOnly tree must be labelled EMU-ONLY-<NAME> in RELEASE, not %s' % label)
    elif label.startswith('EMU-'):
        raise AssertionError('emuOnly: the EMU label %s on a tree that is not emuOnly' % label)
    else:
        parsed = parse_label(label)
        if parsed is None:
            raise AssertionError('not a release label: %r' % (label,))
        if parsed[1] not in (None, base):
            raise AssertionError('the label %s is a release on stock %s, not on %s' % (label, parsed[1], base))
    return label


def link_symbols(root=None):
    """The stock addresses link.ld names: {symbol: address}, one 'name = 0x...;' line each."""
    text = ((root or HERE)/'link.ld').read_text()
    rows = re.findall(r'^([A-Za-z_][A-Za-z0-9_]*) = (0x[0-9a-fA-F]+);', text, re.M)
    out = {name: int(value, 16) for name, value in rows}
    assert len(out) == len(rows), 'link.ld names a symbol twice'
    return out


def check_emu_overlay(spec, stock_ap, emu):
    """build-inputs.json emuOverlay: stock addresses an EMU-only build adds that the rebase table does not carry
    (tools/rebase_apply.py accepts them only in an emuOnly tree on the overlay's base, and never rebases them). Each link
    symbol must be in link.ld at its pinned address, with its pinned stock bytes there; each overlay edit must be one of
    the edits, with the same site, before bytes and pad. A tree that is not emuOnly may not carry an overlay."""
    overlay = spec.get('emuOverlay')
    if overlay is None:
        return 0
    if not emu:
        raise AssertionError('emuOnly: emuOverlay (EMU-only stock addresses) in a tree that is not emuOnly')
    assert overlay.get('base') == stock_base(spec), 'emuOverlay: base %r is not stockBase' % (overlay.get('base'),)
    linked = link_symbols()
    for row in overlay['linkld']:
        address = int(row['address'], 16)
        assert linked.get(row['symbol']) == address, 'pin mismatch: emuOverlay %s is not %s in link.ld' % (row['symbol'], row['address'])
        if row.get('kind') == 'data':
            # A RAM data symbol: no stock bytes at the address; each listed literal pool word in the AP
            # must hold it (the precedent is the rebase table's lit check of tio_focus_manager).
            assert 0x18000000 <= address < 0x1b600000, 'emuOverlay %s: not a RAM address' % row['symbol']
            lits = [int(v, 16) for v in row['literals']]
            assert lits and all(0 <= v - FLASH and v % 4 == 0 and stock_ap[v-FLASH:v-FLASH+4] == address.to_bytes(4, 'little') for v in lits), \
                'pin mismatch: emuOverlay %s literal pool words' % row['symbol']
            continue
        want, at = bytes.fromhex(row['bytes']), (address & ~1) - FLASH
        assert len(want) >= 4 and 0 <= at and stock_ap[at:at+len(want)] == want, 'pin mismatch: emuOverlay %s stock bytes' % row['symbol']
    edits = {e['role']: e for e in spec['edits']}
    for row in overlay['edits']:
        e = edits.get(row['role'])
        assert e is not None and all(e.get(k) == row[k] for k in ('offset', 'address', 'before', 'pad')), \
            'pin mismatch: emuOverlay edit %s' % row['role']
    return len(overlay['linkld']) + len(overlay['edits'])


NEW_ONLY_PIN = 16   # newOnly: at least this many pinned stock bytes per code row, and per context window of a call site


def is_bl_or_bw(h1, h2):
    """A Thumb-2 T4 BL or B.W (h1, h2 the two halfwords)."""
    return (h1 & 0xf800) == 0xf000 and (h2 & 0xd000) in (0x9000, 0xd000)


def bl_target(at, raw):
    """The target of the 4-byte BL `raw` at VA `at`, or None when it is not a BL."""
    h1, h2 = struct.unpack('<HH', raw)
    if not (is_bl_or_bw(h1, h2) and h2 & 0x4000):
        return None
    s = (h1 >> 10) & 1
    j1, j2 = (h2 >> 13) & 1, (h2 >> 11) & 1
    off = (s << 24) | ((1 ^ j1 ^ s) << 23) | ((1 ^ j2 ^ s) << 22) | ((h1 & 0x3ff) << 12) | ((h2 & 0x7ff) << 1)
    return at + 4 + off - ((1 << 25) if s else 0)


def masked_hits(ap, data):
    """Every even file offset of the AP where `data` matches with each BL/B.W displacement masked (decoded from the
    start of `data`, the opcode and link bits kept). The pin uniqueness rule of newOnly."""
    keep, i = bytearray(b'\xff' * len(data)), 0
    while i + 2 <= len(data):
        h1 = struct.unpack_from('<H', data, i)[0]
        if (h1 >> 11) in (0x1d, 0x1e, 0x1f) and i + 4 <= len(data):
            if is_bl_or_bw(h1, struct.unpack_from('<H', data, i + 2)[0]):
                keep[i:i + 4] = b'\x00\xf8\x00\xd0'
            i += 4
        else:
            i += 2
    runs = [m.span() for m in re.finditer(rb'\xff+', bytes(keep))]
    lo, hi = max(runs, key=lambda r: r[1] - r[0])
    hits, at = [], ap.find(data[lo:hi])
    while at >= 0:
        p = at - lo
        if p >= 0 and p % 2 == 0 and p + len(data) <= len(ap) and all((ap[p + k] ^ data[k]) & keep[k] == 0 for k in range(len(data))):
            hits.append(p)
        at = ap.find(data[lo:hi], at + 1)
    return hits


NEW_ONLY_SYNC = range(16, 258, 2)   # newOnly: a window's start is an instruction start when a linear decode from each of
                                    # these distances before it lands on it


def thumb_end(ap, start, end):
    """The file offset where a linear Thumb decode from `start` first reaches or passes `end` (end itself when the
    bytes are whole instructions). 32-bit when the first halfword's top five bits are 0b11101, 0b11110 or 0b11111."""
    at = start
    while at < end:
        at += 4 if (struct.unpack_from('<H', ap, at)[0] >> 11) in (0x1d, 0x1e, 0x1f) else 2
    return at


def whole_window(ap, start, length):
    """newOnly: why the pinned window [start, start + length) is not whole instructions from an instruction start (None
    when it is): at least NEW_ONLY_PIN bytes, a linear decode from `start` ends exactly at its end, and `start` is an
    instruction start (a decode from every distance in NEW_ONLY_SYNC before it lands on it). A window starting at a
    function entry or a call site passes the last test as well; a window that starts or ends inside an instruction
    does not."""
    if length < NEW_ONLY_PIN:
        return '%d bytes, not at least %d' % (length, NEW_ONLY_PIN)
    if thumb_end(ap, start, start + length) != start + length:
        return 'it ends inside an instruction'
    off = [k for k in NEW_ONLY_SYNC if k <= start and thumb_end(ap, start - k, start) != start]
    if off:
        return 'it starts inside an instruction (a decode from %d of %d points before it steps over its start)' % (len(off), len(NEW_ONLY_SYNC))
    return None


NEW_ONLY_ROUTES_EXEMPT = {   # newOnly blocks whose found counterparts need no routes (routes given there are still checked)
    '1.0.6.11': 'the block is older than the two-route rule'}
NEW_ONLY_ROUTE = re.compile(r'\S.*\([mcd], [^()]*[^()\s][^()]*\)')   # a route ends in its citation: (m|c|d, source)


def check_routes(name, routes):
    """newOnly: a found counterpart's `routes`, the static evidence that names its new address: at least two distinct
    routes, each a string that ends in its citation, "(m, source)" measured, "(c, source)" cited from a note or
    "(d, source)" derived."""
    assert isinstance(routes, list) and all(isinstance(r, str) and NEW_ONLY_ROUTE.fullmatch(r.strip()) for r in routes), \
        'newOnly %s: each route is a string that ends in its citation, (m|c|d, source)' % name
    assert len({' '.join(r.split()).casefold() for r in routes}) >= 2, 'newOnly %s: the counterpart needs at least two distinct routes' % name


def check_counterpart(name, c, need_routes=False, edit=None):
    """newOnly: the required counterpart field, exactly one of {"none": reason} (no counterpart on the earlier base) or
    {"old", "oldBytes", "refusedBy"[, "routes"]} (a counterpart found, which the rebase rules cannot vouch for; evidence
    only, never rebased). A found counterpart needs `routes` (check_routes)
    when need_routes (every block on a base outside NEW_ONLY_ROUTES_EXEMPT); routes given anyway are checked too. `edit`:
    for the resume row of an entry trampoline row, that row's counterpart. Such a row is carried with its
    edit: its counterpart is none when the edit's is, else the edit's old address + 5, with no routes of
    its own."""
    if isinstance(c, dict) and set(c) == {'none'}:
        assert isinstance(c['none'], str) and c['none'].strip(), 'newOnly %s: counterpart none needs a reason' % name
        assert edit is None or (isinstance(edit, dict) and set(edit) == {'none'}), \
            'newOnly %s: a resume row is carried with its edit, so its counterpart is none only when the edit\'s is' % name
        return
    assert isinstance(c, dict) and {'old', 'oldBytes', 'refusedBy'} <= set(c) <= {'old', 'oldBytes', 'refusedBy', 'routes'}, \
        'newOnly %s: counterpart must be {"none": reason} or {"old", "oldBytes", "refusedBy"[, "routes"]}' % name
    assert re.fullmatch(r'0x[0-9a-f]{8}', c['old']) and isinstance(c['refusedBy'], str) and c['refusedBy'].strip(), \
        'newOnly %s: counterpart old address and refusedBy' % name
    n, digest = c['oldBytes']
    assert n >= NEW_ONLY_PIN and re.fullmatch(r'[0-9a-f]{64}', digest), 'newOnly %s: counterpart oldBytes [n >= %d, sha256]' % (name, NEW_ONLY_PIN)
    if edit is not None:
        assert 'routes' not in c and isinstance(edit, dict) and isinstance(edit.get('old'), str) and \
            re.fullmatch(r'0x[0-9a-f]{8}', edit['old']) and int(c['old'], 16) == int(edit['old'], 16) + 5, \
            'newOnly %s: a resume row is carried with its edit: counterpart old = the edit\'s old + 5, and no routes of its own' % name
    elif need_routes or 'routes' in c:
        assert 'routes' in c, 'newOnly %s: a counterpart found needs its routes' % name
        check_routes(name, c['routes'])


def displaced_pi(raw):
    """Entry trampolines: why the displaced bytes `raw` (an edit's before, which its trampoline in trampolines.S runs in
    the module ahead of the B.W back to the stock code) are not position independent, or None when they are. They must
    be whole Thumb instructions, and none may read the PC or branch: no load or store with the PC as its base (LDR,
    LDRB, LDRH, LDRD, VLDR and the other literal forms), ADR or ADR.W, 16-bit ADD, CMP or MOV with the PC, B, B<c>,
    CBZ/CBNZ, IT, BL, B.W, BLX, B<c>.W, BX/BLX (register), TBB/TBH, a word load into the PC, or POP/LDM with the PC.
    MSR, MRS, hints and barriers read no PC and pass."""
    at = 0
    while at < len(raw):
        if at + 2 > len(raw):
            return 'an odd byte at +%d' % at
        h1 = struct.unpack_from('<H', raw, at)[0]
        if (h1 >> 11) in (0x1d, 0x1e, 0x1f):
            if at + 4 > len(raw):
                return 'a 32-bit instruction split by the end of the displaced bytes at +%d' % at
            h2, size = struct.unpack_from('<H', raw, at + 2)[0], 4
            rn, why = h1 & 0xf, None
            if (h1 & 0xf800) == 0xf000 and h2 & 0x8000:
                if h2 & 0x5000 or ((h1 >> 6) & 0xe) != 0xe:
                    why = 'a B.W, BL, BLX or B<c>.W'
            elif (h1 & 0xfe00) == 0xf800:                                       # load or store, single
                if rn == 15:
                    why = 'a load or store with the PC as its base'
                elif h1 & 0x10 and ((h1 >> 5) & 3) == 2 and h2 >> 12 == 15:
                    why = 'a load into the PC'
            elif (h1 & 0xfe40) == 0xe800:                                       # load or store multiple
                if rn == 15:
                    why = 'a load or store with the PC as its base'
                elif h1 & 0x10 and h2 & 0x8000:
                    why = 'a POP or LDM with the PC'
            elif (h1 & 0xfe40) == 0xe840:                                       # dual, exclusive, table branch
                if (h1 & 0xfff0) == 0xe8d0 and (h2 & 0xffe0) == 0xf000:
                    why = 'a TBB or TBH'
                elif rn == 15:
                    why = 'a load or store with the PC as its base'
            elif (h1 & 0xee00) == 0xec00 and (h1 & 0xefe0) != 0xec40 and rn == 15:   # VLDR and other coprocessor loads
                why = 'a load or store with the PC as its base'
            elif (h1 & 0xfbff) in (0xf20f, 0xf2af) and not h2 & 0x8000:
                why = 'an ADR.W'
        else:
            size, why = 2, None
            if (h1 & 0xf800) == 0x4800:
                why = 'an LDR (literal)'
            elif (h1 & 0xf800) == 0xa000:
                why = 'an ADR'
            elif (h1 & 0xff00) == 0x4700:
                why = 'a BX or BLX'
            elif (h1 & 0xfc00) == 0x4400 and (((h1 >> 3) & 0xf) == 15 or (((h1 >> 4) & 8) | (h1 & 7)) == 15):
                why = 'an ADD, CMP or MOV with the PC'
            elif (h1 & 0xf800) == 0xe000 or ((h1 & 0xf000) == 0xd000 and ((h1 >> 8) & 0xf) < 0xe):
                why = 'a B or B<c>'
            elif (h1 & 0xf500) == 0xb100:
                why = 'a CBZ or CBNZ'
            elif (h1 & 0xff00) == 0xbf00 and h1 & 0xf:
                why = 'an IT'
            elif (h1 & 0xff00) == 0xbd00:
                why = 'a POP with the PC'
        if why:
            return '%s at +%d' % (why, at)
        at += size
    return None


def check_trampolines(spec):
    """Every Entry trampoline edit of the tree, rebase table rows and newOnly rows alike: its
    displaced bytes, which the trampoline runs in the module, are position independent (displaced_pi). build() checks
    this before it compiles anything, and audit() again. Returns the number of trampolines checked."""
    n = 0
    for e in spec['edits']:
        if e['role'].startswith('Entry trampoline '):
            why = displaced_pi(bytes.fromhex(e['before']))
            assert why is None, 'edit %s: the displaced bytes are not position independent: %s' % (e['role'], why)
            n += 1
    return n


_BRANCH_TARGETS = {}   # sha256 of an AP -> the targets of its BL/B.W (branch_targets)


def branch_targets(ap):
    """Every target (even VA) of a BL or B.W (T4) at an even offset of the AP, found once per image."""
    key = sha(ap)
    if key not in _BRANCH_TARGETS:
        out = set()
        for m in re.finditer(rb'(?=[\x00-\xff][\xf0-\xf7][\x00-\xff][\x90-\xbf\xd0-\xff])', ap, re.S):
            i = m.start()
            if not i & 1 and is_bl_or_bw(*struct.unpack_from('<HH', ap, i)):
                out.add(decode(FLASH + i, ap[i:i + 4])[1])
        _BRANCH_TARGETS[key] = out
    return _BRANCH_TARGETS[key]


def entry_proof(ap, address, kind):
    """newOnly entry trampolines: whether the stock AP reaches the even `address` as a function entry by `kind`: 'call',
    a BL or B.W (T4) at an even offset targets it; 'pointer', a 4-byte aligned word holds address | 1 (a stored function
    pointer, in code or in the .data image)."""
    if kind == 'call':
        return address in branch_targets(ap)
    if kind == 'pointer':
        word = struct.pack('<I', address | 1)
        at = ap.find(word)
        while at >= 0 and at % 4:
            at = ap.find(word, at + 1)
        return at >= 0
    return False


def check_new_only(spec, stock_ap, linked=None):
    """build-inputs.json newOnly: stock rows of the tree's base that have no row in the
    rebase table (no counterpart on the earlier base, or one the rebase rules cannot vouch for). Allowed in a release
    tree, only with: the stock AP hash pinned (tools/stock_zip.py PINS or OFFICIAL, so any other image fails); each
    link.ld code row at its address in link.ld with at least NEW_ONLY_PIN pinned stock bytes there, whole instructions
    from an instruction start (whole_window), which occur exactly once in the AP with BL/B.W displacements masked; each
    edit one of two kinds, equal to its entry in edits:
      - a call site (kind bl; keys callee and context): a 4-byte BL whose target is its callee's link.ld address, with at
        least NEW_ONLY_PIN pinned bytes of whole instructions on each side (the one before ends at the site), each
        occurring exactly once in the AP, at the site, also with BL/B.W displacements masked. "Whole instructions" is
        whole_window's linear length decode, which reads data as code: a context may cover a literal pool and run past
        the end of the function that holds the site (1.0.7.22's Call site tile: its 36-byte context after is 4 bytes of
        code, that function's 16-byte literal pool and the first 16 bytes of the next function). Such a window is still
        pinned as exact stock bytes, and it is unique also when masked;
      - an entry trampoline (kind bw, an "Entry trampoline <n>" role; keys entry and
        bytes): pad 0; a before of the AP's 4 bytes there that is position independent (displaced_pi: whole
        instructions, no BL/B.W, nothing that reads the PC); a pin `bytes` from the address, at least NEW_ONLY_PIN,
        whole and unique as a link.ld row's; an entry proof, call or pointer (entry_proof); and the newOnly link.ld row
        resume_<n> at the address + 5 (checked before any pin);
    and the counterpart field on every row (check_counterpart: routes on every found counterpart unless the base is in
    NEW_ONLY_ROUTES_EXEMPT, and a resume row carried with its edit). A tree without newOnly takes no new path. The
    rebase table side (no table role or symbol reused, --write refused) is tools/rebase_apply.py new_only. Returns the
    row count."""
    rows = spec.get('newOnly')
    if rows is None:
        return 0
    assert 'emuOverlay' not in spec, 'newOnly and emuOverlay in one tree'
    linked = link_symbols() if linked is None else linked
    pin = load_tool('stock_zip').pinned(rows.get('base'))['members']['nuttx_ap.bin']
    assert rows['base'] == stock_base(spec) and rows['stockAP'] == pin == spec['stockAP'] == sha(stock_ap), \
        'newOnly: base and stockAP must be the tree\'s, and the stock AP the pinned %s one' % rows.get('base')
    assert set(rows) == {'base', 'stockAP', 'note', 'linkld', 'edits'}, 'newOnly keys'
    need_routes = rows['base'] not in NEW_ONLY_ROUTES_EXEMPT
    by_symbol = {row['symbol']: row for row in rows['linkld']}
    resume_of = {}   # resume row symbol -> its entry trampoline row
    for row in rows['edits']:
        if 'entry' in row:
            role = row['role']
            assert role.startswith('Entry trampoline '), 'newOnly edit %s: a row with an entry proof must be an Entry trampoline' % role
            name = 'resume_' + role.removeprefix('Entry trampoline ')
            r = by_symbol.get(name)
            assert r is not None and name not in resume_of and int(r['address'], 16) == int(row['address'], 16) + 5, \
                'newOnly edit %s: needs its resume row %s at its address + 5' % (role, name)
            resume_of[name] = row
    names = set()
    for row in rows['linkld']:
        name, address, want = row['symbol'], int(row['address'], 16), bytes.fromhex(row['bytes'])
        assert set(row) == {'symbol', 'address', 'bytes', 'what', 'counterpart'} and name not in names, 'newOnly %s: keys, or listed twice' % name
        names.add(name)
        assert address & 1 and linked.get(name) == address, 'pin mismatch: newOnly %s is not %s in link.ld' % (name, row['address'])
        at = (address & ~1) - FLASH
        assert len(want) >= NEW_ONLY_PIN and stock_ap[at:at + len(want)] == want, 'pin mismatch: newOnly %s stock bytes' % name
        why = whole_window(stock_ap, at, len(want))
        assert why is None, 'newOnly %s: the pin is not whole instructions: %s' % (name, why)
        assert masked_hits(stock_ap, want) == [at], 'newOnly %s: the pinned bytes are not unique in the stock AP' % name
        check_counterpart(name, row['counterpart'], need_routes, resume_of[name].get('counterpart') if name in resume_of else None)
    edits = {e['role']: e for e in spec['edits']}
    for row in rows['edits']:
        role, address = row['role'], int(row['address'], 16)
        if 'entry' in row:
            assert set(row) == {'role', 'offset', 'address', 'before', 'pad', 'entry', 'bytes', 'counterpart'} and role not in names, \
                'newOnly edit %s: keys, or listed twice' % role
            names.add(role)
            e = edits.get(role)
            assert e is not None and e.get('kind') == 'bw' and all(e.get(k) == row[k] for k in ('offset', 'address', 'before', 'pad')), \
                'pin mismatch: newOnly edit %s is not its edit (kind bw)' % role
            at, before, want = address - FLASH, bytes.fromhex(row['before']), bytes.fromhex(row['bytes'])
            assert not address & 1 and int(row['offset'], 16) == at and row['pad'] == 0 and len(before) == 4 and stock_ap[at:at + 4] == before, \
                'pin mismatch: newOnly edit %s before' % role
            why = displaced_pi(before)
            assert why is None, 'newOnly edit %s: the displaced bytes are not position independent: %s' % (role, why)
            assert len(want) >= NEW_ONLY_PIN and stock_ap[at:at + len(want)] == want, 'pin mismatch: newOnly edit %s stock bytes' % role
            why = whole_window(stock_ap, at, len(want))
            assert why is None, 'newOnly edit %s: the pin is not whole instructions: %s' % (role, why)
            assert masked_hits(stock_ap, want) == [at], 'newOnly edit %s: the pinned bytes are not unique in the stock AP' % role
            assert entry_proof(stock_ap, address, row['entry']), \
                'newOnly edit %s: no entry proof (%r: call needs a BL or B.W to it, pointer an aligned word holding it | 1)' % (role, row['entry'])
            check_counterpart(role, row['counterpart'], need_routes)
            continue
        assert set(row) == {'role', 'offset', 'address', 'before', 'pad', 'callee', 'context', 'counterpart'} and role not in names, \
            'newOnly edit %s: keys, or listed twice' % role
        names.add(role)
        e = edits.get(role)
        assert e is not None and e.get('kind') == 'bl' and all(e.get(k) == row[k] for k in ('offset', 'address', 'before', 'pad')), \
            'pin mismatch: newOnly edit %s is not its edit (kind bl)' % role
        at, before = address - FLASH, bytes.fromhex(row['before'])
        assert not address & 1 and int(row['offset'], 16) == at and row['pad'] == 0 and len(before) == 4 and stock_ap[at:at + 4] == before, \
            'pin mismatch: newOnly edit %s before' % role
        callee = linked.get(row['callee'])
        assert callee is not None and bl_target(address, before) == callee & ~1, 'newOnly edit %s: the BL does not reach %s' % (role, row['callee'])
        ahead, after = (bytes.fromhex(x) for x in row['context'])
        for data, start, side in ((ahead, at - len(ahead), 'before'), (after, at + 4, 'after')):
            assert len(data) >= NEW_ONLY_PIN and stock_ap[start:start + len(data)] == data, 'pin mismatch: newOnly edit %s context %s' % (role, side)
            why = whole_window(stock_ap, start, len(data))
            assert why is None, 'newOnly edit %s: the context %s is not whole instructions: %s' % (role, side, why)
            assert masked_hits(stock_ap, data) == [start], 'newOnly edit %s: the context %s is not unique in the stock AP' % (role, side)
        check_counterpart(role, row['counterpart'], need_routes)
    return len(rows['linkld']) + len(rows['edits'])


def load_tool(name):
    """A module of tools/ (by path; build.py runs with -I)."""
    spec = importlib.util.spec_from_file_location('build_tool_' + name, HERE/'tools'/(name + '.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def stock_base(spec):
    base = spec.get('stockBase')
    assert base in STOCK_BASES, 'build-inputs.json stockBase must be one of ' + ', '.join(STOCK_BASES)
    return base


def stock_versions(base):
    """What every core of that stock reports: SW_VER (first three fields) and BUILD_VER (the fourth)."""
    major, build = base.rsplit('.', 1)
    return {'SW_VER': 'Strix OS ' + major, 'BUILD_VER': build}


def stock_defines(base):
    """-DTD_STOCK_1055 / -DTD_STOCK_10512 / -DTD_STOCK_10611 (DEFINE_BASES): exactly one is 1, named from the base
    string. A base outside DEFINE_BASES adds its own define, 1, after them (all of them 0)."""
    assert base in STOCK_BASES, 'unknown stock base %r' % (base,)
    flags = ['-DTD_STOCK_10412=0'] + ['-DTD_STOCK_%s=%d' % (b.replace('.', ''), b == base) for b in DEFINE_BASES]
    return flags + ([] if base in DEFINE_BASES else ['-DTD_STOCK_%s=1' % base.replace('.', '')])


def ap_cap(base):
    """The audit's AP size cap on a base (AP_CAPS)."""
    assert base in STOCK_BASES, 'unknown stock base %r' % (base,)
    return AP_CAPS[base]


def package_shape(base):
    assert base in STOCK_BASES, 'package shape: unknown stock base %r' % (base,)
    shape = STOCK_SHAPES[base]; payloads = list(shape['payloads'])
    return {'base': base, 'payloads': payloads, 'manifestRows': len(payloads), 'archiveEntries': len(payloads)+1,
            'unchangedPayloads': len(payloads)-1, 'container': shape['container'], 'phoneRelease': shape['phoneRelease']}


def stock_zip_path(base, inputs=None):
    """The stock ZIP of a base: a repository file, or a file under $TURBO_INPUTS (or --inputs). Existence is the
    caller's to check (it fails on the read). There is no home-directory fallback here."""
    import os
    assert base in STOCK_BASES, 'unknown stock base %r' % (base,)
    kind, rel = STOCK_SHAPES[base]['stockZIPPath']
    if kind == 'repo':
        return HERE.parent/rel
    root = inputs or os.environ.get('TURBO_INPUTS')
    assert root, 'TURBO_INPUTS is not set: pass --inputs or export TURBO_INPUTS'
    return Path(root)/rel


def emu_only(spec):
    """build-inputs.json emuOnly (default false). A base that can never be a phone release must be emuOnly."""
    value = spec.get('emuOnly', False)
    if not isinstance(value, bool):
        raise AssertionError('emuOnly: must be true or false, not %r' % (value,))
    base = stock_base(spec)
    if not (value or STOCK_SHAPES[base]['phoneRelease']):
        raise AssertionError('emuOnly: stock %s has no phone release; the tree must set emuOnly true' % base)
    return value


_spec_emu_only = emu_only


def product_name(label):
    """The product in a ZIP name: CuckooOS from TMG24 on, TurboIO for every earlier release and for any other label
    (EMU-ONLY-<NAME>), so a recorded name never changes. A twin (TMG24-INJECT-3) follows its release."""
    parsed = parse_label(label.partition('-INJECT-')[0])
    return 'CuckooOS' if parsed and parsed[0] >= parse_label('TMG24')[0] else 'TurboIO'


def archive_name(root=None, base=None, emu_only=None):
    """The candidate name, or the EMU name for an emulator-only build. With no base, base and emuOnly come from
    build-inputs.json; with a base and no emu_only, emu-only follows the base (a base with no phone release). An EMU
    label (EMU-ONLY-<NAME>) or a tree whose build-inputs.json sets emuOnly never takes the candidate name, with or
    without a base, and with a base the label must still fit the tree's emuOnly and that base (check_label, as build()
    requires). Every refusal here raises explicitly, so it holds under python3 -O too."""
    spec = json.loads(((root or HERE)/'build-inputs.json').read_text())
    label = release_label(root)
    if base is None:
        base, emu = stock_base(spec), _spec_emu_only(spec)
        if not (emu_only is None or emu_only is emu):
            raise AssertionError('emuOnly: build-inputs.json says %s' % str(emu).lower())
        check_label(label, emu, base)
    else:
        if base not in STOCK_BASES:
            raise AssertionError('unknown stock base %r' % (base,))
        phone = STOCK_SHAPES[base]['phoneRelease']
        emu = (not phone) if emu_only is None else emu_only
        if not isinstance(emu, bool):
            raise AssertionError('emuOnly: must be true or false, not %r' % (emu,))
        if not (emu or phone):
            raise AssertionError('emuOnly: stock %s has no phone release; only the EMU name is allowed' % base)
        if not emu and label.startswith('EMU-'):
            raise AssertionError('emuOnly: the EMU label %s takes no candidate name, on any base' % label)
        # The tree's own emuOnly, read as the file has it (a base query does not apply emu_only()'s base rule).
        tree_emu = spec.get('emuOnly', False)
        if not isinstance(tree_emu, bool):
            raise AssertionError('emuOnly: must be true or false, not %r' % (tree_emu,))
        if not emu and tree_emu:
            raise AssertionError('emuOnly: build-inputs.json marks this tree emuOnly, so it takes no candidate name, on '
                                 'any base (RELEASE says %s)' % label)
        check_label(label, tree_emu, base)
    tail = '-EMU-ONLY-NOT-FOR-DEVICE.zip' if emu else '-CANDIDATE-NOT-APPROVED.zip'
    return 'StrixOS-' + base + '-' + product_name(label) + '-' + label + tail


def twin_archive_name(base, label):
    """A twin's ZIP name: its INJECT label, and NOT-FOR-DEVICE, never the candidate name."""
    assert twin_number(label), 'inject twin: bad label %s' % label
    return 'StrixOS-' + base + '-' + product_name(label) + '-' + label + '-NOT-FOR-DEVICE.zip'


def core_identity(files, base):
    """Never mix cores: AP, APC1 and BTH must each carry one version block with the base's SW_VER and BUILD_VER
    and the same REV_INFO commit (REV_INFO=<commit>:nx_bestbsp_<core>)."""
    want = stock_versions(base)
    revs = set()
    for name, core in CORES.items():
        block = {}
        for key in ('SW_VER', 'BUILD_VER', 'REV_INFO'):
            found = re.findall(rb'(?<![A-Za-z0-9_])' + key.encode() + rb'=([^\n\x00]*)', files[name])
            assert len(found) == 1, name + ': expected one ' + key
            block[key] = found[0].decode('ascii').strip('"')
        assert block['SW_VER'] == want['SW_VER'] and block['BUILD_VER'] == want['BUILD_VER'], \
            '%s reports %s build %s, not stock %s' % (name, block['SW_VER'], block['BUILD_VER'], base)
        commit, _, board = block['REV_INFO'].partition(':')
        assert board == 'nx_bestbsp_' + core, name + ': REV_INFO board ' + board
        revs.add(commit)
    assert len(revs) == 1, 'AP, APC1 and BTH come from different stock builds: ' + ', '.join(sorted(revs))
    return {'swVer': want['SW_VER'], 'buildVer': want['BUILD_VER'], 'revInfo': revs.pop()}


def check_stock_members(files, spec, base=None):
    """The stock payloads of the base, each pinned by SHA-256 (stockMembers). For a canonical-members container the
    manifest (OtaFileInfo.json) is pinned too (stockManifestSHA256). With no base at all, only an official base's
    payload list is accepted, so the manifest rule can never be skipped by leaving the base out."""
    base = spec.get('stockBase') if base is None else base
    members = {n: sha(b) for n, b in files.items() if n != 'OtaFileInfo.json'}
    if base is None:
        assert any(s['container'] == 'official' and sorted(members) == list(s['payloads']) for s in STOCK_SHAPES.values()), \
            'package shape: no stock base given and the members are not an official base\'s payload list'
    else:
        assert sorted(members) == list(package_shape(base)['payloads']), 'package shape: members are not the %s payloads' % base
    assert members == spec['stockMembers'], 'pin mismatch: stockMembers'
    if base is not None and STOCK_SHAPES[base]['container'] == 'canonical-members':
        assert spec.get('stockManifestSHA256'), 'pin mismatch: stockManifestSHA256 is required for a canonical-members stock'
        assert sha(files['OtaFileInfo.json']) == spec['stockManifestSHA256'], 'pin mismatch: stockManifestSHA256'


def module_room(stock_ap_bytes, ap_bytes, module_va, module_bytes, cap):
    room = cap - stock_ap_bytes   # the AP is the stock image (minus its trailer) + module + padding + trailer
    return {'moduleBytes': module_bytes, 'moduleRoom': room, 'moduleHeadroom': cap - ap_bytes,
            'partitionHeadroom': PARTITION_END - (module_va + module_bytes)}


LINK_MODULE_START = re.compile(r'^(\s*\.\s*=\s*)(0x[0-9a-fA-F]+)(;.*)$')   # link.ld's `. = 0x...;` (as tools/rebase_apply.py MODULE_START)


def module_start(link_text, stock_ap_bytes, base):
    """The module address rule: link.ld's one `. = 0x...;` line must be FLASH + the stock AP bytes - 8, the stock AP end
    minus its 8-byte trailer, where build() appends the module. Returns that address."""
    found = [m.group(2) for m in map(LINK_MODULE_START.match, link_text.splitlines()) if m]
    assert len(found) == 1, 'link.ld: %d module start lines (". = 0x...;"), expected one' % len(found)
    want = FLASH + stock_ap_bytes - 8
    assert int(found[0], 16) == want, 'link.ld module start %s is not stock %s\'s 0x%08x (0x%08x + %d stock AP bytes - 8): ' \
        'link.ld and the tree\'s stock base disagree' % (found[0], base, want, FLASH, stock_ap_bytes)
    return want


def tree_module_start(root=None):
    """module_start() of this tree: its link.ld against the stock AP bytes that the active rebase table records for the
    tree's stockBase (rebase_derive measured them in that base's stock ZIP), so the address is never typed a second time."""
    root = root or HERE
    base = stock_base(json.loads((root/'build-inputs.json').read_text()))
    bases = load_tool('rebase_apply').load_table(fw=root)['bases']
    assert base in bases, 'the active rebase table has no record of stock %s' % base
    return module_start((root/'link.ld').read_text(), bases[base]['stockAPBytes'], base)


def rebase_state(root=None):
    """The one stock base the tree's addresses are on (tools/rebase_apply.py); fails on a mixed tree."""
    path = (root or HERE)/'tools'/'rebase_apply.py'
    spec = importlib.util.spec_from_file_location('tmg_rebase_apply', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.tree_state(root or HERE)


def animation_asset():
    # Shared immutable build input, kept once under baseline/ (provenance in baseline/README.md).
    asset = HERE/'baseline'/'animation-frames.l8'
    assert sha(asset.read_bytes()) == 'f758dd6e3cdf5fc6550238df26e46111e9d45d098b9d95f649626ea58210ee1d', 'pin mismatch: animation asset'
    return asset


# The stock Bluetooth controller file a build embeds in the module (src/btc-fallback-v1), by stock base: (member, bytes,
# SHA-256). It comes from the pinned stock ZIP at build time and is never in the tree. The AP's loader accepts only this file.
# Only a tree whose sources list names EMBEDDED_CONTROLLER_SOURCE embeds it.
EMBEDDED_CONTROLLER_SOURCE = 'btc-fallback-v1/btc_fallback.c'
EMBEDDED_CONTROLLER = {'1.0.6.11': ('bt_controller.bin', 632384, 'dd935af210755d94c43995c62d9ec03e469157cd14965b1642c83d2f1daa440b')}


def embeds_controller(spec):
    return any(row['source'] == EMBEDDED_CONTROLLER_SOURCE for row in spec['sources'])


def embedded_controller(files, base):
    """The controller file to embed, from the stock ZIP's members; stops on any other size or hash."""
    assert base in EMBEDDED_CONTROLLER, 'embedded controller: no file is recorded for stock %s' % base
    name, size, digest = EMBEDDED_CONTROLLER[base]
    data = files[name]
    assert len(data) == size and sha(data) == digest, 'embedded controller: %s is not the recorded %s file' % (name, base)
    return data


def audit_embedded_controller(files, ap, module_at, module_bytes, base):
    """The AP holds the stock controller file exactly once, whole and inside the module."""
    data = embedded_controller(files, base)
    at = ap.find(data)
    assert at >= 0 and ap.find(data, at + 1) < 0, 'embedded controller: the AP must hold the file exactly once'
    assert module_at <= at and at + len(data) <= module_at + module_bytes and at % 64 == 0, 'embedded controller: not inside the module, 64-byte aligned'
    return {'embeddedControllerVA': hex(FLASH + at), 'embeddedControllerBytes': len(data)}


def safe_zip(path, expected, base):
    assert sha(path.read_bytes()) == expected, 'Wrong input archive'
    shape = package_shape(base)
    want = set(shape['payloads']) | {'OtaFileInfo.json'}
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        assert len(names) == len(set(names)) == shape['archiveEntries'], \
            'package shape: %d entries (%d distinct), %s has %d' % (len(names), len(set(names)), base, shape['archiveEntries'])
        assert all(n == Path(n).name and '/' not in n and not n.startswith('.') for n in names), \
            'package shape: entry names must be flat: ' + ', '.join(sorted(n for n in names if '/' in n or n.startswith('.') or n != Path(n).name))
        assert set(names) == want, 'package shape: entries differ from %s: extra %s, missing %s' % (
            base, sorted(set(names) - want), sorted(want - set(names)))
        assert sum(i.file_size for i in z.infolist()) < 24_000_000
        assert all((i.external_attr >> 16) & 0o170000 != 0o120000 for i in z.infolist())
        assert z.testzip() is None
        files = {n: z.read(n) for n in names}
    rows = json.loads(files['OtaFileInfo.json'])
    assert isinstance(rows, list) and len(rows) == shape['manifestRows'], 'package shape: manifest rows, %s has %d' % (base, shape['manifestRows'])
    assert len({r['Name'] for r in rows}) == shape['manifestRows'], 'package shape: duplicate manifest rows'
    assert {r['Name'] for r in rows} == set(shape['payloads']), 'package shape: manifest rows differ from the %s payloads' % base
    assert set(files) == {r['Name'] for r in rows} | {'OtaFileInfo.json'}
    for r in rows:
        b = files[r['Name']]
        assert len(b) == r['Size'] and sha(b, 'md5') == r['Md5']
    return files, rows


# The BTH module's link script per stock base: the stock addresses differ, the module does not. Bases not listed use
# bth_link.ld (1.0.6.11; the 1.0.5.x bases never carried a bth block).
BTH_LINK_SCRIPTS = {'1.0.7.22': 'bth_link-1.0.7.22.ld'}


def bth_link_script(base=None, root=None):
    return (root or HERE)/'bth-v1'/BTH_LINK_SCRIPTS.get(base, 'bth_link.ld')


def bth_link_symbols(root=None, base=None):
    """The stock addresses the base's BTH link script names: {symbol: address}, one 'name = 0x...;' line each."""
    text = bth_link_script(base, root).read_text()
    rows = re.findall(r'^([A-Za-z_][A-Za-z0-9_]*) = (0x[0-9a-fA-F]+);', text, re.M)
    out = {name: int(value, 16) for name, value in rows}
    assert len(out) == len(rows), 'bth_link.ld names a symbol twice'
    return out


def bth_check_stock_symbols(stock_bth, bth, base=None):
    """Every stock address of the base's BTH link script is pinned in build-inputs.json bth.stockSymbols with the stock
    image's bytes there, and nothing else is pinned: a mistyped address, or one on another stock BTH, fails here."""
    pins, linked = bth['stockSymbols'], bth_link_symbols(base=base)
    assert set(pins) == set(linked), 'pin mismatch: bth.stockSymbols names %s, bth_link.ld names %s' % (sorted(pins), sorted(linked))
    for name, address in linked.items():
        row = pins[name]
        assert int(row['address'], 16) == address, 'pin mismatch: bth.stockSymbols %s address' % name
        at = (address & ~1) - BTH_CODE
        want = bytes.fromhex(row['bytes'])
        assert len(want) >= 4 and 0 <= at and stock_bth[at:at+len(want)] == want, 'pin mismatch: bth.stockSymbols %s bytes' % name


def bth_edit_bytes(e, symbols):
    """The bytes one BTH edit writes: raw 'after', or a B.W/BL from the site to a module symbol."""
    if e['kind'] == 'raw':
        return bytes.fromhex(e['after'])
    address = int(e['address'], 16)
    target = symbols[e['target']]
    new = branch(address, target, e['kind'] == 'bl')
    assert decode(address, new) == (e['kind'], target & ~1)
    return new


def bth_module_flags(spec):
    """The AP compile's head-motion switch: a tree with no bth block in build-inputs.json gets -DTIO_BTH_MODULE=0, so
    the lock (src/lock-v1/lock_native.c LOCK_MOTION) does not offer head motion that no Bluetooth core module serves.
    A tree with the block adds nothing (the source's default is 1)."""
    return [] if 'bth' in spec else ['-DTIO_BTH_MODULE=0']


def build_bth(stock_bth, bth, llvm, out, record, base=None):
    """The modified nuttx_bth.bin: stock minus its 8-byte trailer, the bth-v1 module, zero padding to 4 bytes, the
    stock trailer, and the pinned edits. Every stock byte below the trailer is stock's except the edits. The module's
    stock facts follow the base: its link script (BTH_LINK_SCRIPTS) and the TD_STOCK_* defines (bth-v1/bth_profile.h)."""
    bth_check_stock_symbols(stock_bth, bth, base)
    module_va = int(bth['moduleVA'], 16)
    assert module_va == BTH_CODE + len(stock_bth) - 8, 'bth.moduleVA must be the stock BTH end minus its 8-byte trailer'
    flags = [*BTH_FLAGS, *(stock_defines(base) if base else []), '-I', str(HERE/'bth-v1'), '-I', str(HERE/'src'/'lock-v1')]
    objects = []
    for i, row in enumerate(bth['sources']):
        p = HERE/row['path']
        obj = out/('bth-'+str(i)+'-'+p.stem+p.suffix.replace('.', '-')+'.o')
        run([llvm/'clang', *flags, '-c', p, '-o', obj]); objects.append(obj)
    script = bth_link_script(base)
    elf = out/'bth-module.elf'
    run([llvm/'ld.lld', '-T', script, '--defsym', 'BTH_MODULE_VA=0x%08x' % module_va, '--entry=bth_rx_hook', *objects, '-o', elf])
    assert not run([llvm/'llvm-nm', '-u', elf]).strip(), 'Undefined BTH module symbols'
    symbols = {}
    for line in run([llvm/'llvm-nm', '--defined-only', '--format=posix', elf]).splitlines():
        fields = line.split()
        if len(fields) >= 3:
            symbols[fields[0]] = int(fields[2], 16)
    (out/'bth-symbols.json').write_text(json.dumps(symbols, indent=2)+'\n')
    run([llvm/'llvm-objcopy', '-O', 'binary', '--only-section=.text', elf, out/'bth-module.bin'])
    module = (out/'bth-module.bin').read_bytes()
    assert symbols['__bth_module_start'] == module_va, 'pin mismatch: bth.moduleVA'
    assert symbols['__bth_module_end'] - module_va == len(module) and len(module) % 4 == 0
    pin(bth, 'moduleBytes', len(module), record, 'bth.moduleBytes')
    pin(bth, 'moduleSHA256', sha(module), record, 'bth.moduleSHA256')
    image = bytearray(stock_bth[:-8]) + module
    image += bytearray((-len(image)) % 4) + stock_bth[-8:]
    assert isinstance(bth.get('editCount'), int) and bth['editCount'] == len(bth['edits']), 'pin mismatch: bth.editCount'
    for e in bth['edits']:
        offset, address = int(e['offset'], 16), int(e['address'], 16)
        assert offset == address - BTH_CODE
        old = bytes.fromhex(e['before'])
        assert stock_bth[offset:offset+len(old)] == old, 'pin mismatch: bth edit %s before' % e['role']
        new = bth_edit_bytes(e, symbols)
        assert len(new) == len(old)
        pin(e, 'after', new.hex(), record, 'bth edit %s after' % e['role'])
        image[offset:offset+len(new)] = new
    assert len(image) <= BTH_PART_CAP, 'the BTH image is %d bytes, over the installer\'s %d byte partition' % (len(image), BTH_PART_CAP)
    pin(bth, 'BTHBytes', len(image), record, 'bth.BTHBytes')
    pin(bth, 'BTHSHA256', sha(image), record, 'bth.BTHSHA256')
    return bytes(image)


def audit_bth(base, bth_image, bth):
    """The modified BTH against its stock member: pinned size and hash, the installer's partition cap, the stock
    header and trailer, only the pinned edits differ below the stock end, the pinned module, zero padding."""
    assert len(bth_image) == bth['BTHBytes'] and sha(bth_image) == bth['BTHSHA256'], 'pin mismatch: BTHBytes/BTHSHA256'
    assert len(bth_image) <= BTH_PART_CAP, 'the BTH image reaches the installer\'s %d byte partition cap' % BTH_PART_CAP
    assert bth_image[:0x18] == base[:0x18] and bth_image[-8:] == base[-8:]
    assert bth_image[:4] == b'\xff\xff\xff\xff', 'the installer requires ff ff ff ff at +0 (it stamps the boot magic)'
    allowed = set()
    for e in bth['edits']:
        at = int(e['offset'], 16)
        a, b = bytes.fromhex(e['before']), bytes.fromhex(e['after'])
        assert len(a) == len(b) and base[at:at+len(a)] == a and bth_image[at:at+len(b)] == b
        assert not allowed.intersection(range(at, at+len(b)))
        allowed.update(range(at, at+len(b)))
    assert bth['editCount'] == len(bth['edits'])
    assert all(x == y or i in allowed for i, (x, y) in enumerate(zip(base[:-8], bth_image)))
    at = int(bth['moduleVA'], 16) - BTH_CODE
    assert at == len(base) - 8
    assert sha(bth_image[at:at+bth['moduleBytes']]) == bth['moduleSHA256']
    assert not any(bth_image[at+bth['moduleBytes']:-8])
    return {'BTHBytes': len(bth_image), 'BTHSHA256': sha(bth_image), 'BTHMD5': sha(bth_image, 'md5'),
            'bthModuleBytes': bth['moduleBytes'], 'bthPartitionHeadroom': BTH_PART_CAP - len(bth_image),
            'bthWhitelistedPatches': len(bth['edits'])}


# Recovery format shared with src/recovery-v1/backup_manifest.h. These are
# package-form digests, not hashes of installed cores with boot stamps.
RECOVERY_MEMBERS = ('nuttx_audio.bin', 'nuttx_ap.bin', 'nuttx_bth.bin', 'nuttx_apc1.bin',
                    'nuttx_ota.bin', 'smf.json', 'pil_algo_vad_demo.dll')
RECOVERY_TABLE_BYTES = 224 + 8192


def recovery_table(files, rows, ap_bytes):
    """Generate from this build's companions. The AP contributes only its final length."""
    selected = [r.copy() for r in rows if r['BurnMode'] in (1, 2)]
    if (tuple(r['Name'] for r in selected) != RECOVERY_MEMBERS or
            [r['BurnMode'] for r in selected] != [1]*5 + [2]*2 or not 4 <= ap_bytes < AP_CAP_10722):
        raise ValueError('recovery: unexpected member order, burn mode or AP size')
    pins = bytearray(struct.pack('<I', ap_bytes))
    for row in selected:
        if row['Name'] == 'nuttx_ap.bin':
            row.update(Size=ap_bytes, Md5='@'*32)
        else:
            payload = files[row['Name']]
            pins += struct.pack('<I32s', len(payload), hashlib.sha256(payload).digest())
            row.update(Size=len(payload), Md5=sha(payload, 'md5'))
    template = (json.dumps(selected, indent=2)+'\n').encode()
    if len(template) > 8192 or template.count(b'@'*32) != 1:
        raise ValueError('recovery: ambiguous digest field or oversized manifest')
    pins += struct.pack('<HH', len(template), template.index(b'@'*32))
    return bytes(pins) + template.ljust(8192, b'\0')


def check_recovery_table(files, rows, table):
    """Reconstruct from the linked table and compare with the actual archive's filtered JSON."""
    ap = files['nuttx_ap.bin']
    if table != recovery_table(files, rows, len(ap)):
        raise ValueError('recovery: linked table does not describe the packaged companions or AP length')
    length, slot = struct.unpack_from('<HH', table, 220)
    rendered = bytearray(table[224:224+length])
    rendered[slot:slot+32] = sha(ap, 'md5').encode()
    full = files['OtaFileInfo.json']
    if full != (json.dumps(rows, indent=2)+'\n').encode():
        raise ValueError('recovery: noncanonical ZIP manifest')
    expected = [r for r in rows if r['BurnMode'] in (1, 2)]
    if rendered != (json.dumps(expected, indent=2)+'\n').encode():
        raise ValueError('recovery: regenerated manifest differs from the packaged firmware rows')


def recovery_object(files, rows, objects, llvm, flags, out):
    """Size once with the fixed allocation. The normal link must give exactly this AP length."""
    data, asm, obj = out/'recovery.bin', out/'recovery.S', out/'recovery.o'
    data.write_bytes(bytes(RECOVERY_TABLE_BYTES))
    asm.write_text('.section .rodata.br_image,"a",%progbits\n.balign 4\n.global br_image_table\n'
                   '.type br_image_table,%object\nbr_image_table:\n.incbin "'+str(data)+'"\n'
                   '.size br_image_table, .-br_image_table\n')
    compile_table = [llvm/'clang', *flags, '-c', asm, '-o', obj]
    run(compile_table)
    layout = out/'recovery-layout.elf'
    run([llvm/'ld.lld', '-T', HERE/'link.ld', '--entry=m8_hook_ctor', *objects, obj, '-o', layout])
    binary = out/'recovery-layout.bin'
    run([llvm/'llvm-objcopy', '-O', 'binary', layout, binary])
    ap_bytes = (len(files['nuttx_ap.bin']) + binary.stat().st_size + 3) & ~3
    data.write_bytes(recovery_table(files, rows, ap_bytes))
    run(compile_table)
    return obj


def changed_payloads(spec):
    """The members a build changes: always the AP; the Bluetooth core too when build-inputs.json has a bth block."""
    return ['nuttx_ap.bin'] + (['nuttx_bth.bin'] if 'bth' in spec else [])


def audit(stock_path, candidate_path, spec, twin=0):
    stock_base_name = stock_base(spec)
    emu = emu_only(spec)
    shape = package_shape(stock_base_name)
    # An emulator-only build carries its notice in the file name, which must be exactly the tree's archive name (its
    # base and its EMU-ONLY label, never a release label); a normal build never carries the EMU name. These checks raise
    # explicitly, so they hold under python3 -O too.
    label = check_label(release_label(), emu, stock_base_name)
    if emu:
        if not candidate_path.name.endswith('-EMU-ONLY-NOT-FOR-DEVICE.zip'):
            raise AssertionError('emuOnly: the candidate must be named *-EMU-ONLY-NOT-FOR-DEVICE.zip')
        want = archive_name(base=stock_base_name, emu_only=True)
        if candidate_path.name != want:
            raise AssertionError('emuOnly: the candidate must be named %s, the tree\'s archive name, not %s' % (want, candidate_path.name))
    elif '-EMU-ONLY-' in candidate_path.name:
        raise AssertionError('emuOnly: an EMU-named ZIP for a tree that is not emuOnly')
    assert ('-INJECT-' in candidate_path.name) == bool(twin), 'inject twin: an INJECT name only for a twin, and a twin only under one'
    stock, before = safe_zip(stock_path, spec['stockZIP'], stock_base_name)
    check_stock_members(stock, spec, stock_base_name)
    files, after = safe_zip(candidate_path, spec['archive']['sha256'], stock_base_name)
    ap = files['nuttx_ap.bin']
    if stock_base_name == '1.0.7.22':
        table = recovery_table(files, after, len(ap))
        if ap.count(table) != 1:
            raise ValueError('recovery: expected one exact companion table in the packaged AP')
        check_recovery_table(files, after, table)
    base = stock['nuttx_ap.bin']
    assert sha(base) == spec['stockAP'], 'pin mismatch: stockAP'
    check_emu_overlay(spec, base, emu)
    check_new_only(spec, base)
    check_trampolines(spec)
    assert len(ap) == spec['APBytes'] and sha(ap) == spec['APSHA256']
    cap = ap_cap(stock_base_name)
    assert len(ap) < cap, 'patched AP reaches the %d byte cap' % cap
    assert [r['Name'] for r in before] == [r['Name'] for r in after]
    changed = changed_payloads(spec)
    unchanged = 0
    for old, new in zip(before, after):
        if old['Name'] in changed:
            assert {k:v for k,v in old.items() if k not in ('Size','Md5')} == {k:v for k,v in new.items() if k not in ('Size','Md5')}
            assert files[new['Name']] != stock[old['Name']], old['Name'] + ' is listed as changed but is the stock member'
        else:
            # Every other member is the stock member of the same base, byte for byte (bt_controller.bin included:
            # the AP pins its size and CRC in code).
            assert old == new and stock[old['Name']] == files[new['Name']]
            assert sha(files[new['Name']]) == spec['stockMembers'][new['Name']]
            unchanged += 1
    assert unchanged == shape['unchangedPayloads'] - (len(changed) - 1)
    bth_result = audit_bth(stock['nuttx_bth.bin'], files['nuttx_bth.bin'], spec['bth']) if 'bth' in spec else {}
    # Never mix cores: the stock and the candidate both carry one stock build in AP, APC1 and BTH.
    cores = core_identity(stock, stock_base_name)
    assert core_identity(files, stock_base_name) == cores
    assert ap[:16] == base[:16] and ap[-8:] == base[-8:]
    for at in STARTUP_DESCRIPTORS[stock_base_name]:
        assert ap[at:at+12] == base[at:at+12]
    allowed = set()
    for e in spec['edits']:
        at = int(e['offset'], 16)
        a, b = bytes.fromhex(e['before']), bytes.fromhex(e['after'])
        assert len(a) == len(b) and base[at:at+len(a)] == a and ap[at:at+len(b)] == b
        assert not allowed.intersection(range(at, at+len(b)))
        allowed.update(range(at, at+len(b)))
    assert edit_count(spec) == len(spec['edits'])
    assert all(x == y or i in allowed for i, (x,y) in enumerate(zip(base[:-8],ap)))
    at = int(spec['moduleVA'], 16) - FLASH
    assert not any(ap[len(base)-8:at])
    assert sha(ap[at:at+spec['moduleBytes']]) == spec['moduleSHA256']
    assert not any(ap[at+spec['moduleBytes']:-8])
    embedded = audit_embedded_controller(stock, ap, at, spec['moduleBytes'], stock_base_name) if embeds_controller(spec) else {}
    room = module_room(len(base), len(ap), int(spec['moduleVA'], 16), spec['moduleBytes'], cap)
    assert room['moduleHeadroom'] > 0 and room['partitionHeadroom'] > 0, 'module does not fit'
    return {'passed':True, 'baseline':stock_base_name,'stockCores':cores,'customChangedPayloads':changed,**bth_result,
        'unchangedNewStockPayloads':unchanged,'manifestPayloads':shape['manifestRows'],'archiveEntries':shape['archiveEntries'],**room,**embedded,
        'APBytes':len(ap),'APSHA256':sha(ap),'APMD5':sha(ap,'md5'),
        'archiveSHA256':sha(candidate_path.read_bytes()),'archiveMD5':sha(candidate_path.read_bytes(),'md5'),
        'whitelistedPatches':len(spec['edits']),'startupDescriptorsPreserved':len(STARTUP_DESCRIPTORS[stock_base_name]),'deviceIO':False,
        'emuOnly':emu,'packagePayloads':shape['payloads'],**({'notForDevice':EMU_NOTICE,'release':label} if emu else {})}


def unit_paths(spec):
    """The compiled units build-inputs.json lists, by path only: sources {"source"} (under src/), extras {"path"} and
    bth.sources {"path"}. Their contents are not pinned row by row. Every file under src/ and include/, every listed unit,
    the Bluetooth module's files and build.py, link.ld, trampolines.S and ImageWireFormat.h are hashed into the build
    identity that is compiled into the module (build_input_identity), so any byte change in them moves moduleSHA256,
    APSHA256 and the archive pin; one that changes the BTH module moves bth.moduleSHA256 and BTHSHA256 too. A per-file
    sha256 row (or bth.linkScriptSHA256) would only restate git, so one is refused: a stale row cannot linger unchecked."""
    rows = [('sources', r, 'source') for r in spec['sources']] + [('extras', r, 'path') for r in spec['extras']]
    rows += [('bth.sources', r, 'path') for r in spec.get('bth', {}).get('sources', [])]
    for where, row, key in rows:
        assert isinstance(row, dict) and isinstance(row.get(key), str), 'build-inputs.json %s: a row without its "%s" path: %r' % (where, key, row)
        assert set(row) == {key}, 'build-inputs.json %s row %s carries %s: a unit row holds its "%s" path only (no per-file sha256: ' \
            'the output pins cover the contents); remove the extra key' % (where, row[key], ', '.join(sorted(set(row) - {key})), key)
    assert 'linkScriptSHA256' not in spec.get('bth', {}), \
        'build-inputs.json bth.linkScriptSHA256 (bth-v1/bth_link.ld) is gone: bth.moduleSHA256 and BTHSHA256 pin the linked module; remove it'
    return ['src/' + r['source'] for r in spec['sources']] + [r['path'] for r in spec['extras']]


def edit_inputs(edits):
    """What the identity holds of each edit: every key that shapes its bytes. The after of an edit that is not raw is an
    output pin and stays out."""
    rows = []
    for edit in edits:
        row = {key:edit.get(key) for key in ('offset','address','before','kind','target','pad')}
        if edit['kind'] == 'raw': row['after'] = edit['after']
        rows.append(row)
    return rows


def build_input_identity(spec, versions, flags, asset_sha):
    """The build code: a SHA-256 over the inputs of the build, those of the Bluetooth module included. The glasses send it
    in their status reply, and the phone tells builds apart by it, also two that differ only in the Bluetooth module."""
    bth = spec.get('bth')
    entries = []
    for directory in ('src', 'include') + (('bth-v1',) if bth else ()):
        for path in sorted((HERE/directory).rglob('*')):
            if (path.is_file() and path.suffix in ('.c','.h','.inc','.S')
                    and not path.name.endswith(('_test.c','.test.c'))):
                entries.append([path.relative_to(HERE).as_posix(), sha(path.read_bytes())])
    # A listed unit is always in the identity, also one named like a test (src/font-v1/font_test.c is compiled into the
    # module); the root files are added below.
    have = {name for name, _ in entries} | {'build.py', 'link.ld', 'trampolines.S', 'ImageWireFormat.h'}
    listed = set(unit_paths(spec))
    if bth:   # its units, and the link script of this base only (bth-v1/ has one per base)
        listed |= {row['path'] for row in bth['sources']} | {bth_link_script(stock_base(spec)).relative_to(HERE).as_posix()}
    for name in sorted(listed - have):
        entries.append([name, sha((HERE/name).read_bytes())])
    # build.py is a build input like any other: it is always hashed live. (The identityCarryOver key, which once kept an
    # AP across a build.py edit, is gone; a tree that still carries it is refused, see no_carry_over.)
    no_carry_over(spec)
    for name in ('build.py','link.ld','trampolines.S','ImageWireFormat.h'):
        entries.append([name, sha((HERE/name).read_bytes())])
    manifest = {'format':'TMG4-build-inputs-1','files':sorted(entries),
        'sources':[row['source'] for row in spec['sources']],
        'extras':[row['path'] for row in spec['extras']],
        'toolchain':versions,'flags':[str(flag).replace(str(HERE),'$FW4') for flag in flags]+['-include','$BUILD/tmg4-identity.h'],
        'stockBase':spec['stockBase'],'stockZIP':spec['stockZIP'],'stockAP':spec['stockAP'],
        'assetSHA256':asset_sha,'moduleVA':spec['moduleVA'],'edits':edit_inputs(spec['edits'])}
    if bth:
        manifest['bth'] = {'moduleVA':bth['moduleVA'],'sources':[row['path'] for row in bth['sources']],'edits':edit_inputs(bth['edits'])}
    if spec.get('emuOnly'):
        # An emulator-only identity names itself as such. The label of any tree enters through the flags (compile_flags:
        # -DTIO_RELEASE_LABEL), so the identity reads nothing but its arguments and the tree's files (tests/identity_test.py
        # computes it in a copy without RELEASE).
        manifest.update(emuOnly=True)
    canonical = (json.dumps(manifest,sort_keys=True,separators=(',',':'))+'\n').encode('utf-8')
    return manifest, sha(canonical)


def tree_identity(spec):
    """The identity that a plain build of this tree has: its inputs, the label in RELEASE and its source files as they are now. A
    build stops unless its compiler is the pinned one, so the pin stands for the compiler here."""
    return build_input_identity(spec, spec['toolchain'], compile_flags(spec), sha(animation_asset().read_bytes()))[1]


def no_carry_over(spec):
    """identityCarryOver once froze build.py's contribution to the identity so that a build.py edit kept an AP (the
    single-tree restructure and the TMG12 release build, both released with the build.py of their own tags). It is
    gone: a build.py edit is an ordinary change to a build input. The key is refused, never ignored."""
    if 'identityCarryOver' in spec:
        raise AssertionError('build-inputs.json identityCarryOver is gone: build.py is hashed live; remove the key')


def load_spec():
    spec = json.loads((HERE / 'build-inputs.json').read_text())
    no_carry_over(spec)
    return spec


def write_archive(path, files):
    """The one archive writer (also used by tools/stock_zip.py): sorted names, fixed date, deflate 9, mode 0600."""
    with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
        for name,data in sorted(files.items()):
            info = zipfile.ZipInfo(name,(2026,10,27,0,0,0));info.compress_type=zipfile.ZIP_DEFLATED
            info.external_attr=0o100600<<16;z.writestr(info,data,compresslevel=9)


INJECT_TWIN_MAX = 13   # board-emu-v2/tb_switches.h: TB_INJECT is 0 (release) or 1..13


def twin_label(label, twin):
    """The label of a fault-injection twin of a release tree (build --inject-twin N): never a release label."""
    assert parse_label(label), 'inject twin: only a tree with a release label has twins, not %s' % label
    assert isinstance(twin, int) and 1 <= twin <= INJECT_TWIN_MAX, 'inject twin: N is 1..%d, not %r' % (INJECT_TWIN_MAX, twin)
    return '%s-INJECT-%d' % (label, twin)


def twin_number(label):
    """N of a twin's label (twin_label), None for any other label."""
    m = re.fullmatch(r'(.+)-INJECT-([1-9][0-9]*)', label)
    return int(m[2]) if m and parse_label(m[1]) else None


def check_inject(flags, label):
    """TB_INJECT and its allow-define TB_INJECT_TWIN reach a compile only as the pair --inject-twin N adds, under that
    twin's label; under a release label, or in any other spelling, they are refused (the sites refuse a nonzero TB_INJECT
    again at compile time). Returns the twin's N, or 0."""
    inject = [str(f) for f in flags if 'TB_INJ' in str(f)]
    n = twin_number(label)
    if n is None:
        assert not inject, 'inject twin: %s under the label %s (only build --inject-twin N sets TB_INJECT)' % (inject, label)
        return 0
    assert inject == ['-DTB_INJECT=%d' % n, '-DTB_INJECT_TWIN=%d' % n], 'inject twin %d: flags %s' % (n, inject)
    return n


def stamp_text(identity_sha):
    """tmg4-identity.h, the identity stamp build() force-includes after the identity is taken."""
    return '#define TMG4_INPUT_SHA_BYTES {'+','.join('0x'+identity_sha[i:i+2] for i in range(0,64,2))+'}\n'


def compile_flags(spec, twin=0):
    """build()'s compile flags for this tree, before the identity stamp (-include tmg4-identity.h, stamp_text) is added;
    twin N (build --inject-twin N) adds -DTB_INJECT=N -DTB_INJECT_TWIN=N. Read only: build() and
    tests/board_release_switches_test.py take the flags from here; the test adds a stamp the way build() does."""
    src = HERE / 'src'
    emu = emu_only(spec)
    flags = ['--target=arm-none-eabi','-mcpu=cortex-m33','-mthumb','-mfloat-abi=hard',
        '-mfpu=fpv5-sp-d16','-ffreestanding','-fno-builtin',
        '-Os','-Wall','-Wextra','-Werror',
        '-I',str(src),'-I',str(src/'app-runtime-v1/arm-include'),'-I',str(HERE/'include'),
        '-include',str(src/'firmware_profile.h'),'-DTIO_IMAGE_RX_WIDE=1',
        '-DTIO_DISPLAY_RUNTIME=1','-DTDP_FREESTANDING','-DTIO_ANIMATION_EXPERIMENT=1',
        '-DTIO_MUSIC_RUNTIME=1','-DTD_DIAGNOSTICS_RUNTIME=1','-DTD_FREESTANDING=1',
        *stock_defines(stock_base(spec)), *bth_module_flags(spec)]
    label = check_label(release_label(), emu, stock_base(spec))
    if emu:
        # Only an emuOnly tree compiles its EMU-only code (the board's stored record, its message family, the test strips and
        # trace lines: TIO_BOARD_STORE and TB_TRACE follow TIO_EMU_ONLY).
        flags += ['-DTIO_EMU_ONLY=1']
    if twin:
        assert not emu, 'inject twin: an emuOnly tree compiles its injections without a twin'
        label = twin_label(label, twin)
        flags += ['-DTB_INJECT=%d' % twin, '-DTB_INJECT_TWIN=%d' % twin]
    # The image names its build: the version command of the glasses shell answers the label, and an emuOnly image has it in its
    # notice. The flags are part of the build identity, so RELEASE is a build input.
    return flags + ['-DTIO_RELEASE_LABEL="%s"' % label]


SHN_UNDEF, STB_GLOBAL, STT_FUNC = 0, 1, 2


def elf_symbols(data):
    """The symbol table of a 32-bit little-endian ELF (the linked module): ({section name: (address, size)}, rows), one
    row (name, value, bind, type, section) per .symtab entry after the null one. section is the section's name, or its
    index when that is not a section (SHN_UNDEF 0, SHN_ABS 0xfff1: a link.ld row)."""
    if data[:6] != b'\x7fELF\x01\x01':
        raise AssertionError('module ELF: not a 32-bit little-endian ELF')
    shoff = struct.unpack_from('<I', data, 0x20)[0]
    shentsize, shnum, shstrndx = struct.unpack_from('<HHH', data, 0x2e)
    headers = [struct.unpack_from('<10I', data, shoff + i * shentsize) for i in range(shnum)]
    def text(at):
        return data[at:data.index(b'\0', at)].decode()
    names = [text(headers[shstrndx][4] + h[0]) for h in headers]
    sections, rows = {name: (h[3], h[5]) for name, h in zip(names, headers)}, []
    for h in headers:
        if h[1] == 2:   # SHT_SYMTAB; its sh_link is the string table
            strings = headers[h[6]][4]
            for at in range(h[4] + h[9], h[4] + h[5], h[9]):
                name, value, _size, info, _other, index = struct.unpack_from('<IIIBBH', data, at)
                rows.append((text(strings + name), value, info >> 4, info & 0xf, names[index] if 0 < index < shnum else index))
    return sections, rows


def module_functions(sections, rows, names):
    """{name: address} of the module functions the edits branch to (each edit's target, and the module copy stock_<name>
    of each Entry trampoline), from the module ELF's symbol table (elf_symbols; a Thumb function's value carries bit 0,
    which branch() and decode() drop). Each name must have exactly one definition there, and that one global
    (STB_GLOBAL), a function (STT_FUNC) and in the module's .text. So a static function of the same name in some
    object, a second or weak definition, an object, or a link.ld row (absolute) is refused, and an after pin is never
    computed from another function of that name. tests/stock_abi_test.py plants each of these."""
    start, size = sections['.text']
    out = {}
    for name in names:
        found = [r for r in rows if r[0] == name and r[4] != SHN_UNDEF]
        if len(found) != 1:
            raise AssertionError('module symbol %s: %d definitions, not exactly one' % (name, len(found)))
        _name, value, bind, kind, section = found[0]
        if not (bind == STB_GLOBAL and kind == STT_FUNC and section == '.text' and start <= value & ~1 < start + size):
            raise AssertionError('module symbol %s: not a global function in the module .text (bind %d, type %d, section %s, '
                                 'value %#x)' % (name, bind, kind, section, value))
        out[name] = value
    return out


def recovery_entry(sections, rows):
    """rw_worker_entry's address in the linked module. The task table names the backup refresh's worker by this one
    pointer, so it must be a single global function (module_functions) and no other function may share its address
    (an alias, or equal functions folded by the linker)."""
    entry = module_functions(sections, rows, ['rw_worker_entry'])['rw_worker_entry']
    shared = sorted(r[0] for r in rows if r[0] != 'rw_worker_entry' and r[3] == STT_FUNC and r[4] == '.text' and
                    r[1] & ~1 == entry & ~1)
    if shared:
        raise AssertionError('module symbol rw_worker_entry: %s at the same address %#x' % (', '.join(shared), entry))
    return entry


# Test code of the backup refresh that only an emulator image may hold: its observer (src/recovery-v1/observe.c, with its
# link.ld row re_idle_read) and its fault knob (src/recovery-v1/fault.c).
EMU_ONLY_SYMBOL = re.compile(r're_observe\w*|re_(init|confirm|dispatch)_log|re_idle_read|lock_recovery_head|br_fault\w*')
EMU_ONLY_TEXT = (b'[BRobs]', b'turbo_br.fault', b'[BRF] fault')


def refuse_emu_code(symbols, module, emu):
    """Raises when a module that is not emuOnly holds a symbol or a string of that test code (symbols: every name of the
    linked module, link.ld rows included)."""
    left = sorted(n for n in symbols if EMU_ONLY_SYMBOL.fullmatch(n)) + [t.decode() for t in EMU_ONLY_TEXT if t in module]
    if left and not emu:
        raise AssertionError('emulator-only code in a module that is not emuOnly: ' + ', '.join(left))


def build(stock_path, llvm, out, compile_only=False, twin=0):
    spec = load_spec()
    emu = emu_only(spec)
    label = check_label(release_label(), emu, stock_base(spec))
    if twin:
        label = twin_label(label, twin)   # a fault-injection twin never has a release name
    # A tree that records a release must build it again, byte for byte. An open tree and a twin have nothing to compare with:
    # they record what they make, in memory; an open tree's record is then written as build-inputs.pinned.json, a twin's never.
    # The Bluetooth module holds no injection, so a twin of a recorded tree still builds the recorded Bluetooth image.
    is_recorded = recorded(spec)
    record, bth_record = bool(twin) or not is_recorded, not is_recorded
    if not is_recorded:
        spec = without_outputs(spec)
        spec['archive'] = {}
    base_name = stock_base(spec)
    # The immutable stock baseline is required in every mode.
    stock, rows = safe_zip(stock_path, spec['stockZIP'], base_name)
    assert sha(stock['nuttx_ap.bin']) == spec['stockAP'], 'pin mismatch: stockAP'
    check_stock_members(stock, spec, base_name)
    core_identity(stock, base_name)
    # Every stock address in the tree (link.ld, edits, value sites) must be on this base; a mixed tree fails here.
    assert rebase_state() == base_name, 'tree addresses are not on stock ' + base_name
    # The module starts at this base's stock AP end minus its 8-byte trailer (link.ld against the active table's record).
    tree_module_start()
    # EMU-only stock addresses outside the rebase table: pinned bytes at each link symbol (none in a release tree).
    check_emu_overlay(spec, stock['nuttx_ap.bin'], emu)
    # Base-only stock rows (no rebase table row): pinned bytes, unique in the pinned AP, a reason each.
    check_new_only(spec, stock['nuttx_ap.bin'])
    # Every entry trampoline's displaced bytes run in the module: position independent, checked before any compile.
    check_trampolines(spec)
    assert not out.exists(), 'Choose a fresh output directory'
    out.mkdir(parents=True)
    src = HERE / 'src'
    flags = compile_flags(spec, twin)
    assert check_inject(flags, label) == twin
    versions = {'clang':run([llvm/'clang','--version']).splitlines()[0],
                'lld':run([llvm/'ld.lld','--version']).splitlines()[0]}
    if not compile_only:
        # An input, compared in every tree: tools/toolchain_check.py verify has already compared the container's version lines with
        # it before build.py runs. A new LLVM version is a change of its own (README, Toolchain).
        pin(spec, 'toolchain', versions, False, fix='The container is not the pinned toolchain (tools/toolchain_check.py).')
    animation = animation_asset()
    identity, identity_sha = build_input_identity(spec, versions, flags, sha(animation.read_bytes()))
    (out/'identity-inputs.json').write_text(json.dumps(identity,indent=2)+'\n')
    (out/'identity.sha256').write_text(identity_sha+'\n')
    stamp = out/'tmg4-identity.h'
    stamp.write_text(stamp_text(identity_sha))
    flags += ['-include',str(stamp)]
    objects = []
    for i, row in enumerate(spec['sources']):
        p = src / row['source']
        obj = out / (str(i)+'-'+p.parent.name+'-'+p.stem+'.o')
        run([llvm/'clang',*flags,'-c',p,'-o',obj]); objects.append(obj)
    for i, row in enumerate(spec['extras']):
        p = HERE / row['path']
        obj = out / ('extra-'+str(i)+'-'+p.stem+'.o')
        run([llvm/'clang',*flags,'-c',p,'-o',obj]); objects.append(obj)
    animation = animation_asset()
    asm = out/'animation-asset.S'
    asm.write_text('.section .rodata.ta_asset,"a",%progbits\n.balign 64\n.global ta_asset\n.type ta_asset,%object\nta_asset:\n.incbin "'+str(animation)+'", 0, 33792\n.size ta_asset, .-ta_asset\n')
    obj = out/'animation-asset.o'
    run([llvm/'clang',*flags,'-c',asm,'-o',obj]); objects.append(obj)
    if embeds_controller(spec):
        # The controller file goes last, so no other constant moves with it.
        (out/'btc-file.bin').write_bytes(embedded_controller(stock, base_name))
        asm = out/'btc-file.S'
        asm.write_text('.section .rodata.btcfb_file,"a",%progbits\n.balign 64\n.global btcfb_file\n.type btcfb_file,%object\nbtcfb_file:\n.incbin "'+str(out/'btc-file.bin')+'"\n.size btcfb_file, .-btcfb_file\n')
        obj = out/'btc-file.o'
        run([llvm/'clang',*flags,'-c',asm,'-o',obj]); objects.append(obj)
    if compile_only:
        return {'compiled':len(objects), 'deviceIO':False}
    # Finish the six companion images before linking the AP, including a
    # patched BTH if present. A fresh object is made for every build.
    if 'bth' in spec:
        stock['nuttx_bth.bin'] = build_bth(stock['nuttx_bth.bin'], spec['bth'], llvm, out, bth_record, stock_base(spec))
    if base_name == '1.0.7.22':
        objects.append(recovery_object(stock, rows, objects, llvm, flags, out))
    elf = out/'module.elf'
    run([llvm/'ld.lld','-T',HERE/'link.ld','--entry=m8_hook_ctor',*objects,'-o',elf])
    assert not run([llvm/'llvm-nm','-u',elf]).strip(), 'Undefined module symbols'
    symbols = {}
    for line in run([llvm/'llvm-nm','--defined-only','--format=posix',elf]).splitlines():
        fields = line.split()
        if len(fields) >= 3:
            symbols[fields[0]] = int(fields[2],16)
    (out/'symbols.json').write_text(json.dumps(symbols,indent=2)+'\n')
    # The edits branch to global functions only (module_functions); llvm-nm's table above keeps one value per name
    # (locals and link.ld rows included), so it serves the module bounds and symbols.json, never an edit's target.
    branched = [e for e in spec['edits'] if e['kind'] != 'raw']
    names = [e['target'] for e in branched] + ['stock_'+e['role'].removeprefix('Entry trampoline ')
                                               for e in branched if e['role'].startswith('Entry trampoline ')]
    functions = module_functions(*elf_symbols(elf.read_bytes()), names)
    for name, value in functions.items():   # llvm-nm prints a Thumb function without its bit 0
        if name not in symbols or symbols[name] != value & ~1:
            raise AssertionError('module symbol %s: the ELF symbol table says %#x, llvm-nm %r' % (name, value, symbols.get(name)))
    if any(row['source'] == 'recovery-v1/worker.c' for row in spec['sources']):
        recovery_entry(*elf_symbols(elf.read_bytes()))
    run([llvm/'llvm-objcopy','-O','binary',elf,out/'module.bin'])
    module = (out/'module.bin').read_bytes()
    refuse_emu_code(symbols, module, emu)
    module_va = int(spec['moduleVA'],16)
    assert symbols['__module_start'] == module_va, 'pin mismatch: moduleVA'
    assert symbols['__module_end'] - module_va == len(module)
    pin(spec,'moduleBytes',len(module),record)
    pin(spec,'moduleSHA256',sha(module),record)
    base = stock['nuttx_ap.bin']; at = module_va-FLASH
    assert at == len(base)-8, 'moduleVA must be the stock AP end minus its 8-byte trailer'
    cap = ap_cap(base_name)
    room = module_room(len(base), len(base)+len(module)+(-(len(base)+len(module))%4), module_va, len(module), cap)
    assert room['moduleHeadroom'] > 0, 'module %d bytes does not fit: %d bytes of room below the %d byte AP cap' % (
        len(module), room['moduleRoom'], cap)
    assert room['partitionHeadroom'] > 0, 'module overruns the AP partition'
    ap = bytearray(base[:-8]) + bytearray(at-(len(base)-8)) + module
    ap += bytearray((-len(ap))%4) + base[-8:]
    assert edit_count(spec) == len(spec['edits'])
    for e in spec['edits']:
        offset = int(e['offset'],16); address = int(e['address'],16)
        assert offset == address-FLASH
        old = bytes.fromhex(e['before'])
        assert base[offset:offset+len(old)] == old
        if e['kind'] == 'raw':
            new = bytes.fromhex(e['after'])
        else:
            target = functions[e['target']]
            new = branch(address,target,e['kind']=='bl') + bytes.fromhex('00bf')*e['pad']
            assert decode(address,new[:4]) == (e['kind'],target&~1)
            if e['role'].startswith('Entry trampoline '):
                name = e['role'].removeprefix('Entry trampoline ')
                trampoline = functions['stock_'+name]&~1
                off = trampoline-module_va
                assert 0 <= off <= len(module)-len(old)-4
                assert module[off:off+len(old)] == old
                assert decode(trampoline+len(old),module[off+len(old):off+len(old)+4]) == ('bw',address+len(old))
        assert len(new) == len(old)
        pin(e,'after',new.hex(),record,'edit %s after' % e['role'])
        ap[offset:offset+len(new)] = new
    assert len(ap) < cap
    if base_name == '1.0.7.22':
        pos = symbols['br_image_table'] - FLASH
        if pos < at or ap[pos:pos+RECOVERY_TABLE_BYTES] != recovery_table(stock, rows, len(ap)):
            raise ValueError('recovery: final layout drift or stale table at the linked symbol')
    assert cap - len(ap) == room['moduleHeadroom']
    pin(spec,'APBytes',len(ap),record)
    pin(spec,'APSHA256',sha(ap),record)
    stock['nuttx_ap.bin'] = bytes(ap)
    for row in rows:
        if row['Name'] in changed_payloads(spec):
            data = stock[row['Name']]; row.update(Size=len(data),Md5=sha(data,'md5'))
    stock['OtaFileInfo.json'] = (json.dumps(rows,indent=2)+'\n').encode()
    archive = out/(archive_name(base=base_name, emu_only=emu) if not twin else twin_archive_name(base_name, label))
    write_archive(archive, stock)
    content = archive.read_bytes()
    for key,value in [('bytes',len(content)),('sha256',sha(content)),('md5',sha(content,'md5'))]:
        pin(spec['archive'],key,value,record,'archive.'+key)
    result = audit(stock_path,archive,spec,twin)
    (out/'audit.json').write_text(json.dumps(result,indent=2)+'\n')
    if not twin:
        # The record of this build: the inputs and what they made. In a recorded tree it is that tree's own build-inputs.json.
        # ensure_ascii=False: the file keeps its own characters.
        (out/'build-inputs.pinned.json').write_text(json.dumps(spec,indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
    return result


def show(what, base=None, inputs=None):
    """One line for scripts (--show): the tree's base, a base's stock ZIP path, the archive name, or emuOnly."""
    spec = json.loads((HERE/'build-inputs.json').read_text())
    if what == 'base': return stock_base(spec)
    if what == 'emu-only': return 'true' if emu_only(spec) else 'false'
    if what == 'stock-zip': return str(stock_zip_path(base or stock_base(spec), inputs))
    if what == 'archive-name': return archive_name(base=base) if base else archive_name()
    raise AssertionError('unknown --show ' + what)


def main():
    parser = argparse.ArgumentParser(); parser.add_argument('--stock',type=Path)
    parser.add_argument('--audit',type=Path);parser.add_argument('--llvm-bin',type=Path);parser.add_argument('--out',type=Path)
    parser.add_argument('--show',choices=('base','stock-zip','archive-name','emu-only'))
    parser.add_argument('--base',choices=STOCK_BASES);parser.add_argument('--inputs',type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--compile-only',action='store_true')
    mode.add_argument('--inject-twin',type=int,metavar='N',default=0,help='a fault-injection twin (TB_INJECT N): INJECT name, never pinned')
    args = parser.parse_args()
    if args.show:
        if any((args.stock,args.audit,args.llvm_bin,args.out,args.compile_only,args.inject_twin)):
            parser.error('--show takes only --base and --inputs')
        if args.base and args.show not in ('stock-zip','archive-name'):
            parser.error('--base applies only to --show stock-zip and --show archive-name')
        print(show(args.show,args.base,args.inputs)); return
    if args.base or args.inputs: parser.error('--base and --inputs apply only to --show')
    if not args.stock: parser.error('--stock is required')
    spec = json.loads((HERE/'build-inputs.json').read_text())
    if args.audit: result = audit(args.stock,args.audit,build_record(args.audit,spec))
    else:
        assert args.llvm_bin and args.out
        result = build(args.stock.resolve(),args.llvm_bin.resolve(),args.out.resolve(),args.compile_only,args.inject_twin)
    print(json.dumps(result,indent=2))


if __name__ == '__main__':
    main()
