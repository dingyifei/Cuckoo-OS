"""Proves every value in src/stock_layout.h from the stock 1.0.7.22 AP image; the values RUNTIME_CONSTANTS names take
their second witness from an emulator read of that image instead.

  python3 -I firmware/tests/stock_layout_test.py --stock <stock ZIP> [--llvm-bin DIR]

Each header value has two witnesses in tests/stock_layout_witnesses.json: two static witnesses, or for a value
RUNTIME_CONSTANTS names, one static witness and one run-time record. A static witness names one instruction in the AP
image through a locator (never a raw address), the
encoding it must have, its registers, and a transform from the instruction's immediate field to the header value.
The test resolves each locator from link.ld, the build-inputs.json edits and the active rebase table, decodes the
instruction with its own small Thumb-2 decoder, and compares. It also checks that the two static witnesses of a value
sit in two different stock functions (one named exception), that no instruction witnesses two constants
(SHARED_INSTRUCTIONS, empty), the pinned literal-load totals, the table addresses of the
LVGL memory counters, the header's refusal of every other stock base, the edits that the header's values must agree
with (and that no edit has an empty target), the module message ids, that every code-comment row of the active table names a function entry by the
image bytes, and render_idle.c's five named stock addresses (table rows, the dispatch stores, the .data copy
destination and the heap region's end). A +1 witness must be followed by bls or bhi, so the bound is shown to be inclusive.
A record-field witness (transform {"record": PREFIX}, shape ldr.w-reg) is a load ldr.w rt,[rn,rm] with an unscaled
index, stock's form for the field at offset 0 of a vector's records: it gives the field 0 only when the dataflow on its
function's walk graph shows that every write of rn that can reach the load is a load of the PREFIX_BEGIN word from the
function's first argument, and every write of rm a mul with a factor that only moves of PREFIX_BYTES write. The first
argument is r0 as the load's address register with no write of r0 on any path from the entry, or a register whose every
reaching write is a mov from such an r0. That this argument is the object that owns the vector is not shown. A path from
the function entry with no such write, or an instruction whose register writes the test does not know, refuses it
(calls are taken to keep r4-r11 and sp, as AAPCS says).
A run-time witness (the JSON's runtime list) is an emulator read of unmodified stock on the tree's base: the run's name,
the stock AP it booted, the sha256 of its result file and of its raw read files, and the rows of the result that read
the value. It is never a value's only witness: it counts only as the second witness (n, the integer 2) of a direct
header value with one static witness in the image, its value and stock AP must be the header's and build-inputs.json's,
and a value takes at most one. Only the values RUNTIME_CONSTANTS names may carry one (as the one named same-function
pair, each name must be used); every other value needs two static witnesses. The test cannot read the evidence files;
their hashes are for a reader who has them.
The header may define no macro that escapes the witness rule and no derived macro, and no free text in the JSON or the
header may hold a vendor string. Finally it mutates the header values and the image bytes (every
bit of the first use of each encoding included), and each run-time record (its value plus one, another stock AP, the
record moved to a value RUNTIME_CONSTANTS does not name, n the float 2.0), and requires every mutation to be refused.
Nothing here writes a file or touches a device.

Locator forms (offsets are signed and counted from the located address):
  link:SYM       the link.ld address of SYM, Thumb bit cleared
  edit:TARGET    the address of the one build-inputs.json edit whose target is exactly TARGET
  value:ROW      the active table's value row ROW, column new, Thumb bit cleared
  lit:ROW#K      the K-th literal load (scan below) whose literal word equals the table row ROW's new value
  str:ID#K       the K-th literal load of the runtime address of one NUL-terminated string; ID is "text" for the
                 three LVGL names only, and sha256=<hex>,len=<n> for every other string
  call:LOC@OFF   the target of the BL at LOC+OFF
  ptr:LOC@OFF    the Thumb code pointer (bit 0 cleared) that the 16-bit literal load at LOC+OFF reads (OFF may be
                 negative); the word must be odd and point into the AP image

The literal-load scan looks at every halfword of the image (no instruction-boundary check): a 16-bit ldr rt,[pc,#n]
or a 32-bit ldr.w rt,[pc,#+-n] counts when its literal word is 4-byte aligned and equals the value.
"""
from pathlib import Path
import argparse
import hashlib
import importlib.util
import json
import re
import struct
import subprocess
import sys
import tempfile
import zipfile

FW = Path(__file__).resolve().parents[1]
HEADER = FW/'src'/'stock_layout.h'
WITNESSES = FW/'tests'/'stock_layout_witnesses.json'
TREE_BASE = '1.0.7.22'
FLASH = 0x10190000          # where the AP image is mapped
PREFIX = 'stock_layout: '
LVGL_NAMES = ('lv_timer_handler', 'lv_timer_set_user_data', 'lv_draw_layer_create')
# Header macro names outside the TIO_STOCK_ prefix that still need witnesses. 1.0.7.22 has none: the two TIO_MENU_* names
# were 1.0.6.11 carousel fields, and the header refuses every base but 1.0.7.22.
LEGACY_NAMES = ()
GUARD_MACRO = 'TIO_STOCK_LAYOUT_H'
# 1.0.7.22's launcher dispatcher bounds the message id and branches through a tbh table (1.0.6.11: a tbb table).
SAME_FUNCTION_EXCEPTION = ('TIO_STOCK_MESSAGE_ID_MAX', 'same-function: bound and tbh table length')
# The values that may take a run-time record as their second witness, each with one static witness only: the menu
# constructor's item count and the tile record's image word (the emulator read E4 of unmodified stock 1.0.7.22). Like
# the same-function pair, a name here must be used: each must have its run-time record.
RUNTIME_CONSTANTS = ('TIO_STOCK_MENU_CTOR_COUNT', 'TIO_STOCK_MENU_TILE_IMAGE')
# On 1.0.6.11 the header had one derived constant, the renderer's scroll position (MENU_MOTION + MOTION_POSITION).
# Stock 1.0.7.22's tile renderer still reads that position (the renderer at 0x1071_0b08 loads it with
# vldr s16,[r0,#0x240] at +0xc, r0 the menu). On 1.0.7.22 only the knob hook uses it (menu10.c m8_hook_knob), through the
# motion state it is handed (MOTION_POSITION alone), so the header defines no derived constant and any derived header macro
# is refused. A port that needs it restores DERIVED_CONSTANT.
DERIVED_CONSTANT = None
# The number of context entries over all records, so that a dropped context is noticed.
CONTEXT_ENTRIES = 156
# One stock instruction witnesses one constant: records of two different constants may not name the same instruction
# (a header value set to a neighbouring field's offset, with its witnesses moved onto that field's instructions, would
# otherwise pass). A listed exception is a tuple of the record labels 'NAME#n' that share one instruction; a listed one
# must be used. 1.0.7.22 has none.
SHARED_INSTRUCTIONS = ()
# A +1 witness is an unsigned compare whose bound is inclusive: the next flag reader is bls (in range) or bhi (out
# of range), with only flag-preserving register moves between. bcc/bcs would make the bound exclusive.
PLUS_ONE_SHAPES = ('cmp-imm8', 'cmp.w-imm')
PLUS_ONE_CONDS = {8: 'hi', 9: 'ls'}
# Vendor text: no free text in the JSON (`why`, `note`) and no line of stock_layout.h may contain a
# whole NUL-delimited AP image string of VENDOR_MIN bytes or more, except the three LVGL names and a plain word
# (letters only) shorter than PLAIN_WORD_MAX, which is ordinary English that the image also happens to hold (on
# 1.0.6.11 the longest such word in the current texts has 10 letters). Every other JSON string has a fixed grammar
# (locators, header names, shape and key names) that check_json and the locators enforce.
VENDOR_MIN = 8
PLAIN_WORD_MAX = 12
TOP_KEYS = {'format', 'stockBase', 'note', 'loads', 'moduleMessageIds', 'witnesses', 'runtime'}
# A run-time witness record (see the module docstring) and the sha256 form of its evidence.
RUNTIME_KEYS = {'constant', 'n', 'value', 'base', 'stockAP', 'run', 'evidence', 'rows', 'why'}
SHA256_HEX = re.compile(r'[0-9a-f]{64}')
TRANSFORMS = ('id', '+1', '+8', 'tbh')
RECORD_KEYS = {'constant', 'n', 'where', 'at', 'function', 'shape', 'regs', 'transform', 'context', 'checks', 'why',
               'exception'}
CONTEXT_KEYS = {'where', 'at', 'shape', 'regs', 'field', 'target'}
WALK_WINDOW = 0x2000


class Fail(Exception):
    """One failure line (without the prefix)."""


def hexs(v):
    return '-0x%x' % -v if v < 0 else '0x%x' % v


def signed(v):
    return ('-0x%x' if v < 0 else '+0x%x') % abs(v)


# ---------------------------------------------------------------------------------------------------------------
# Decoder. Each encoding: size, fixed bits per halfword (mask, value), optional excluded bit patterns, the register
# fields, the immediate field, and where the lowest bit of the immediate sits (halfword index, bit) for mutation.
# ---------------------------------------------------------------------------------------------------------------

def expand_imm(i12):
    """ThumbExpandImm of the 12-bit i:imm3:imm8 field."""
    if i12 >> 10 == 0:
        x = i12 & 0xff
        return (x, x | x << 16, x << 8 | x << 24, x * 0x01010101)[(i12 >> 8) & 3]
    u, r = 0x80 | (i12 & 0x7f), i12 >> 7
    return ((u >> r) | (u << (32 - r))) & 0xffffffff


def bl_target(a, h1, h2):
    s = (h1 >> 10) & 1
    i1, i2 = 1 - (((h2 >> 13) & 1) ^ s), 1 - (((h2 >> 11) & 1) ^ s)
    off = s << 24 | i1 << 23 | i2 << 22 | (h1 & 0x3ff) << 12 | (h2 & 0x7ff) << 1
    return a + 4 + (off - (1 << 25) if s else off)


def _i12(h1, h2):
    return (h1 >> 10 & 1) << 11 | (h2 >> 12 & 7) << 8 | (h2 & 0xff)


def _lo3(h, shift):
    return (h >> shift) & 7


def _modimm_ok(h1, h2):
    """False for the UNPREDICTABLE modified-immediate forms: a replicated pattern (i:imm3 = 0001..0011) of a zero
    byte."""
    i12 = _i12(h1, h2)
    return not (i12 >> 10 == 0 and (i12 >> 8) & 3 and i12 & 0xff == 0)


# A field-less bit that no record compares must be named in `dontcare` (one mask per halfword); the opcode self-check
# requires every other bit of an encoding to be fixed or to change the decoded registers or field.
ENC = {
    # 16-bit data processing
    'movs-imm8': dict(n=2, fixed=[(0xf800, 0x2000)], regs=lambda h, g: {'rd': _lo3(h, 8)}, field=lambda h, g, a: h & 0xff, low=(0, 0)),
    'cmp-imm8': dict(n=2, fixed=[(0xf800, 0x2800)], regs=lambda h, g: {'rn': _lo3(h, 8)}, field=lambda h, g, a: h & 0xff, low=(0, 0)),
    'adds-imm8': dict(n=2, fixed=[(0xf800, 0x3000)], regs=lambda h, g: {'rdn': _lo3(h, 8)}, field=lambda h, g, a: h & 0xff, low=(0, 0)),
    'subs-imm8': dict(n=2, fixed=[(0xf800, 0x3800)], regs=lambda h, g: {'rdn': _lo3(h, 8)}, field=lambda h, g, a: h & 0xff, low=(0, 0)),
    'adds-imm3': dict(n=2, fixed=[(0xfe00, 0x1c00)], regs=lambda h, g: {'rd': h & 7, 'rn': _lo3(h, 3)}, field=lambda h, g, a: _lo3(h, 6), low=(0, 6)),
    'subs-imm3': dict(n=2, fixed=[(0xfe00, 0x1e00)], regs=lambda h, g: {'rd': h & 7, 'rn': _lo3(h, 3)}, field=lambda h, g, a: _lo3(h, 6), low=(0, 6)),
    'mov-reg': dict(n=2, fixed=[(0xff00, 0x4600)], regs=lambda h, g: {'rd': (h >> 7 & 1) << 3 | (h & 7), 'rm': (h >> 3) & 0xf}, field=None, low=None),
    # 32-bit data processing (modified immediate, S = 0 for mov.w and add.w)
    'mov.w-imm': dict(n=4, fixed=[(0xfbff, 0xf04f), (0x8000, 0x0000)], valid=_modimm_ok, regs=lambda h, g: {'rd': (g >> 8) & 0xf}, field=lambda h, g, a: expand_imm(_i12(h, g)), low=(1, 0)),
    'add.w-imm': dict(n=4, fixed=[(0xfbf0, 0xf100), (0x8000, 0x0000)], valid=_modimm_ok, regs=lambda h, g: {'rd': (g >> 8) & 0xf, 'rn': h & 0xf}, field=lambda h, g, a: expand_imm(_i12(h, g)), low=(1, 0)),
    # 32-bit add (register) with an LSL shift and S = 0: its field is the scale 1 << shift, the element size of an array
    # indexed by a register (only a shift can carry it; every other bit is a register or the shift amount).
    'add.w-lsl': dict(n=4, fixed=[(0xfff0, 0xeb00), (0x8030, 0x0000)], regs=lambda h, g: {'rd': (g >> 8) & 0xf, 'rn': h & 0xf, 'rm': g & 0xf}, field=lambda h, g, a: 1 << ((g >> 10 & 0x1c) | (g >> 6 & 3)), low=(1, 6)),
    'cmp.w-imm': dict(n=4, fixed=[(0xfbf0, 0xf1b0), (0x8f00, 0x0f00)], valid=_modimm_ok, regs=lambda h, g: {'rn': h & 0xf}, field=lambda h, g, a: expand_imm(_i12(h, g)), low=(1, 0)),
    # 16-bit loads and stores, immediate offset
    'ldr-imm5': dict(n=2, fixed=[(0xf800, 0x6800)], regs=lambda h, g: {'rt': h & 7, 'rn': _lo3(h, 3)}, field=lambda h, g, a: ((h >> 6) & 31) * 4, low=(0, 6)),
    'str-imm5': dict(n=2, fixed=[(0xf800, 0x6000)], regs=lambda h, g: {'rt': h & 7, 'rn': _lo3(h, 3)}, field=lambda h, g, a: ((h >> 6) & 31) * 4, low=(0, 6)),
    'ldrb-imm5': dict(n=2, fixed=[(0xf800, 0x7800)], regs=lambda h, g: {'rt': h & 7, 'rn': _lo3(h, 3)}, field=lambda h, g, a: (h >> 6) & 31, low=(0, 6)),
    'ldrh-imm5': dict(n=2, fixed=[(0xf800, 0x8800)], regs=lambda h, g: {'rt': h & 7, 'rn': _lo3(h, 3)}, field=lambda h, g, a: ((h >> 6) & 31) * 2, low=(0, 6)),
    'strb-imm5': dict(n=2, fixed=[(0xf800, 0x7000)], regs=lambda h, g: {'rt': h & 7, 'rn': _lo3(h, 3)}, field=lambda h, g, a: (h >> 6) & 31, low=(0, 6)),
    'strh-imm5': dict(n=2, fixed=[(0xf800, 0x8000)], regs=lambda h, g: {'rt': h & 7, 'rn': _lo3(h, 3)}, field=lambda h, g, a: ((h >> 6) & 31) * 2, low=(0, 6)),
    # 32-bit loads and stores, positive 12-bit immediate (Rn = pc is the literal form, excluded)
    'ldr.w-imm12': dict(n=4, fixed=[(0xfff0, 0xf8d0), (0, 0)], exclude=(0x000f, 0x000f), regs=lambda h, g: {'rt': g >> 12, 'rn': h & 0xf}, field=lambda h, g, a: g & 0xfff, low=(1, 0)),
    'str.w-imm12': dict(n=4, fixed=[(0xfff0, 0xf8c0), (0, 0)], exclude=(0x000f, 0x000f), regs=lambda h, g: {'rt': g >> 12, 'rn': h & 0xf}, field=lambda h, g, a: g & 0xfff, low=(1, 0)),
    'ldrb.w-imm12': dict(n=4, fixed=[(0xfff0, 0xf890), (0, 0)], exclude=(0x000f, 0x000f), regs=lambda h, g: {'rt': g >> 12, 'rn': h & 0xf}, field=lambda h, g, a: g & 0xfff, low=(1, 0)),
    'ldrsb.w-imm12': dict(n=4, fixed=[(0xfff0, 0xf990), (0, 0)], exclude=(0x000f, 0x000f), regs=lambda h, g: {'rt': g >> 12, 'rn': h & 0xf}, field=lambda h, g, a: g & 0xfff, low=(1, 0)),
    'strb.w-imm12': dict(n=4, fixed=[(0xfff0, 0xf880), (0, 0)], exclude=(0x000f, 0x000f), regs=lambda h, g: {'rt': g >> 12, 'rn': h & 0xf}, field=lambda h, g, a: g & 0xfff, low=(1, 0)),
    'ldrsh.w-imm12': dict(n=4, fixed=[(0xfff0, 0xf9b0), (0, 0)], exclude=(0x000f, 0x000f), regs=lambda h, g: {'rt': g >> 12, 'rn': h & 0xf}, field=lambda h, g, a: g & 0xfff, low=(1, 0)),
    # 32-bit load (register) with an LSL of 0 to 3 (Rn = pc excluded): its field is the scale 1 << shift, as in
    # add.w-lsl. Only the record transform uses it, and that transform needs scale 1 (the index is index * record bytes).
    'ldr.w-reg': dict(n=4, fixed=[(0xfff0, 0xf850), (0x0fc0, 0x0000)], exclude=(0x000f, 0x000f), regs=lambda h, g: {'rt': g >> 12, 'rn': h & 0xf, 'rm': g & 0xf}, field=lambda h, g, a: 1 << ((g >> 4) & 3), low=(1, 4)),
    # strd and ldrd with P=1 U=1 W=0 (ldrd Rn = pc is the literal form, excluded)
    'strd-imm8': dict(n=4, fixed=[(0xfff0, 0xe9c0), (0, 0)], regs=lambda h, g: {'rt': g >> 12, 'rt2': (g >> 8) & 0xf, 'rn': h & 0xf}, field=lambda h, g, a: (g & 0xff) * 4, low=(1, 0)),
    'ldrd-imm8': dict(n=4, fixed=[(0xfff0, 0xe9d0), (0, 0)], exclude=(0x000f, 0x000f), regs=lambda h, g: {'rt': g >> 12, 'rt2': (g >> 8) & 0xf, 'rn': h & 0xf}, field=lambda h, g, a: (g & 0xff) * 4, low=(1, 0)),
    # 32-bit mul (mla with Ra = 1111)
    'mul': dict(n=4, fixed=[(0xfff0, 0xfb00), (0xf0f0, 0xf000)], regs=lambda h, g: {'rd': (g >> 8) & 0xf, 'rn': h & 0xf, 'rm': g & 0xf}, field=None, low=None),
    # VFP single-precision load, store (U = 1) and immediate move
    'vldr-s': dict(n=4, fixed=[(0xffb0, 0xed90), (0x0f00, 0x0a00)], regs=lambda h, g: {'sd': (g >> 12) << 1 | (h >> 6) & 1, 'rn': h & 0xf}, field=lambda h, g, a: (g & 0xff) * 4, low=(1, 0)),
    'vstr-s': dict(n=4, fixed=[(0xffb0, 0xed80), (0x0f00, 0x0a00)], regs=lambda h, g: {'sd': (g >> 12) << 1 | (h >> 6) & 1, 'rn': h & 0xf}, field=lambda h, g, a: (g & 0xff) * 4, low=(1, 0)),
    # branches, prologues and literal loads
    'bl': dict(n=4, fixed=[(0xf800, 0xf000), (0xd000, 0xd000)], regs=lambda h, g: {}, field=lambda h, g, a: bl_target(a, h, g), low=None),
    'tbh': dict(n=4, fixed=[(0xffff, 0xe8df), (0xfff0, 0xf010)], regs=lambda h, g: {'rm': g & 0xf}, field=None, low=None),
    # The 16-bit conditional branch after a +1 compare: its field is the condition (8 hi, 9 ls). The branch offset
    # is not compared (where the out-of-range path goes does not change the bound). Conditions 14 and 15 are udf/svc.
    'bcc': dict(n=2, fixed=[(0xf000, 0xd000)], exclude=(0x0e00, 0x0e00), dontcare=(0x00ff,), regs=lambda h, g: {}, field=lambda h, g, a: (h >> 8) & 0xf, low=None),
    'blx-reg': dict(n=2, fixed=[(0xff87, 0x4780)], regs=lambda h, g: {'rm': (h >> 3) & 0xf}, field=None, low=None),
    # A prologue push is recognised by its lr bit; the other registers in its list do not matter.
    'push': dict(n=2, fixed=[(0xff00, 0xb500)], dontcare=(0x00ff,), regs=lambda h, g: {}, field=None, low=None),
    'push.w': dict(n=4, fixed=[(0xffff, 0xe92d), (0xe000, 0x4000)], dontcare=(0, 0x1fff), regs=lambda h, g: {}, field=None, low=None),
    # Only the 16-bit literal load: no witness locator lands on a 32-bit ldr.w literal load, so that decoder entry is
    # left out (an entry no witness uses is deleted). The load scan still counts both forms, by its own definition.
    'ldr-lit': dict(n=2, fixed=[(0xf800, 0x4800)], regs=lambda h, g: {'rt': _lo3(h, 8)}, field=lambda h, g, a: ((a + 4) & ~3) + (h & 0xff) * 4, low=(0, 0)),
}
PUSH_SHAPES = ('push', 'push.w')
LOAD_SHAPES = ('ldr-lit',)


def size_of(h1):
    return 4 if (h1 >> 11) in (0x1d, 0x1e, 0x1f) else 2


def shape_matches(shape, h1, h2):
    e = ENC[shape]
    if e['n'] == 4 and h2 is None:
        return False
    if size_of(h1) != e['n']:
        return False
    words = (h1, h2)
    for k, (m, v) in enumerate(e['fixed']):
        if words[k] & m != v:
            return False
    ex = e.get('exclude')
    if ex and h1 & ex[0] == ex[1]:
        return False
    if 'valid' in e and not e['valid'](h1, h2):
        return False
    return True


class Image:
    def __init__(self, raw):
        self.b = raw if isinstance(raw, bytearray) else bytearray(raw)
        self.end = FLASH + len(self.b)

    def inside(self, a, n=2):
        return FLASH <= a and a + n <= self.end

    def hw(self, a):
        if not self.inside(a):
            raise Fail('address outside the AP image')
        o = a - FLASH
        return self.b[o] | self.b[o + 1] << 8

    def word(self, a):
        o = a - FLASH
        return struct.unpack_from('<I', self.b, o)[0]

    def raw(self, a, n):
        o = a - FLASH
        return bytes(self.b[o:o + n])

    def halves(self, a):
        h1 = self.hw(a)
        return h1, (self.hw(a + 2) if size_of(h1) == 4 and self.inside(a + 2) else None)


class Decoded:
    def __init__(self, shape, a, h1, h2):
        e = ENC[shape]
        self.shape, self.a, self.n = shape, a, e['n']
        self.regs = e['regs'](h1, h2)
        self.field = e['field'](h1, h2, a) if e['field'] else None


def decode(img, a, shape, used=None):
    """Decode the instruction at a as `shape`; None when its fixed bits do not match. Records the match in `used`."""
    h1, h2 = img.halves(a)
    if not shape_matches(shape, h1, h2):
        return None
    if used is not None:
        used.add(shape)
    return Decoded(shape, a, h1, h2)


def insn_bytes(img, a):
    h1 = img.hw(a)
    return img.raw(a, size_of(h1)).hex()


# Fixed-bit recognisers used only by the function walker; their fields are never compared with header values.

def classify(h1, h2, a):
    """('call'|'branch'|'cbranch'|'return'|'it'|'tbb'|'tbh'|'bad'|'other', target or IT count)."""
    if h2 is not None and size_of(h1) == 4:
        if h1 & 0xf800 == 0xf000 and h2 & 0xd000 == 0xd000:
            return 'call', bl_target(a, h1, h2)
        if h1 & 0xf800 == 0xf000 and h2 & 0xd001 == 0xc000:
            return 'call', None                                   # blx immediate
        if h1 & 0xf800 == 0xf000 and h2 & 0xd000 == 0x9000:
            return 'branch', bl_target(a, h1, h2)                 # b.w (same offset layout as bl)
        if h1 & 0xf800 == 0xf000 and h2 & 0xd000 == 0x8000 and (h1 >> 6) & 0xe != 0xe:
            s = (h1 >> 10) & 1
            off = s << 20 | ((h2 >> 11) & 1) << 19 | ((h2 >> 13) & 1) << 18 | (h1 & 0x3f) << 12 | (h2 & 0x7ff) << 1
            return 'cbranch', a + 4 + (off - (1 << 21) if s else off)
        if h1 == 0xe8df and h2 & 0xfff0 == 0xf000:
            return 'tbb', None
        if h1 == 0xe8df and h2 & 0xfff0 == 0xf010:
            return 'tbh', None
        if h1 & 0xfff0 == 0xe8d0 and h2 & 0xffe0 == 0xf000:
            return 'bad', 'a table branch the walker cannot follow'
        if h1 == 0xe8bd and h2 & 0x8000:
            return 'return', None                                 # pop.w {..., pc}
        if h1 >> 9 == 0x7c and h1 & 0x0010 and h2 >> 12 == 15 and h1 & 0x0060 == 0x0040:
            return 'return', None                                 # ldr.w pc, [...]
        if h1 & 0xffd0 in (0xe890, 0xe910) and h2 & 0x8000:
            return 'bad', 'a load of pc from a register list the walker cannot follow'   # ldm.w / ldmdb with pc
        return 'other', None
    if h1 & 0xff87 == 0x4700 and (h1 >> 3) & 0xf != 14:
        return 'bad', 'an indirect branch (bx through a register other than lr) the walker cannot follow'
    if h1 & 0xfd87 == 0x4487:
        return 'bad', 'a write to pc (mov or add) the walker cannot follow'
    if h1 & 0xf800 == 0xe000:
        off = (h1 & 0x7ff) << 1
        return 'branch', a + 4 + (off - 0x1000 if off & 0x800 else off)
    if h1 & 0xf000 == 0xd000 and (h1 >> 8) & 0xf < 0xe:
        off = (h1 & 0xff) << 1
        return 'cbranch', a + 4 + (off - 0x200 if off & 0x100 else off)
    if h1 & 0xf500 == 0xb100:
        return 'cbranch', a + 4 + (((h1 >> 9) & 1) << 6 | ((h1 >> 3) & 0x1f) << 1)
    if h1 & 0xff00 == 0xbd00:
        return 'return', None                                     # pop {..., pc}
    if h1 == 0x4770:
        return 'return', None                                     # bx lr
    if h1 & 0xff00 == 0xbf00 and h1 & 0xf:
        m = h1 & 0xf
        return 'it', 4 - ((m & -m).bit_length() - 1)
    return 'other', None


def is_flow(h1, h2, a):
    """A branch, call or return of any kind (rule 1: none may come before the prologue push)."""
    kind, _ = classify(h1, h2, a)
    if kind in ('call', 'branch', 'cbranch', 'return', 'tbb', 'tbh', 'bad'):
        return True
    if size_of(h1) == 2 and h1 & 0xff00 == 0x4700:
        return True                                               # bx / blx register
    if size_of(h1) == 2 and h1 & 0xff00 == 0x4600 and ((h1 >> 7 & 1) << 3 | (h1 & 7)) == 15:
        return True                                               # mov pc, rm
    return False


def touches_sp(h1, h2):
    """Any instruction that reads or writes through sp, or changes sp (rule 1)."""
    if size_of(h1) == 2:
        if h1 & 0xf000 == 0x9000 or h1 & 0xf800 == 0xa800 or h1 & 0xff00 == 0xb000:
            return True
        if h1 & 0xfe00 in (0xb400, 0xbc00):
            return True
        if h1 & 0xfc00 == 0x4400:
            return 13 in ((h1 >> 7 & 1) << 3 | (h1 & 7), (h1 >> 3) & 0xf)
        return False
    if h2 is None:
        return False
    rn, rd, rm = h1 & 0xf, (h2 >> 8) & 0xf, h2 & 0xf
    if h1 & 0xfe00 == 0xe800 or h1 >> 9 == 0x7c or h1 & 0xee00 == 0xec00:
        return rn == 13
    if h1 & 0xf800 == 0xf000 and not h2 & 0x8000:
        return rn == 13 or rd == 13
    if h1 & 0xfe00 == 0xea00 or h1 & 0xfe00 == 0xfa00:
        return 13 in (rn, rd, rm)
    return False


def tbb_table(img, a):
    """The tbb table after the tbb at a: (entries, e). e is the smallest non-zero entry; the table is 2e bytes."""
    tab, ent = a + 4, []
    while True:
        if not img.inside(tab + len(ent), 1):
            raise Fail('tbb table runs off the image')
        ent.append(img.b[tab + len(ent) - FLASH])
        nz = [x for x in ent if x]
        if nz and len(ent) >= 2 * min(nz):
            e = min(nz)
            return ent[:2 * e], e


def tbh_table(img, a):
    """The tbh table after the tbh at a: (entries, e). e is the smallest non-zero entry; the table is e halfwords."""
    tab, ent = a + 4, []
    while True:
        if not img.inside(tab + 2 * len(ent), 2):
            raise Fail('tbh table runs off the image')
        ent.append(img.hw(tab + 2 * len(ent)))
        nz = [x for x in ent if x]
        if nz and len(ent) >= min(nz):
            e = min(nz)
            return ent[:e], e


def walk(img, entry):
    """Instruction starts reached from entry by fall-through and every branch target (not calls). A path ends at an
    unconditional branch or a return; inside an IT block every instruction is conditional. Stays in entry+0x2000."""
    seen, work = set(), [entry]
    while work:
        a, itn = work.pop(), 0
        while entry <= a < entry + WALK_WINDOW and a not in seen:
            seen.add(a)
            h1, h2 = img.halves(a)
            n = size_of(h1)
            cond = itn > 0
            if itn:
                itn -= 1
            kind, x = classify(h1, h2, a)
            if kind == 'it':
                itn = x
            elif kind == 'bad':
                raise Fail('reaches %s at entry%s' % (x, signed(a - entry)))
            elif kind == 'tbb':
                if cond:
                    raise Fail('reaches a conditional tbb at entry%s' % signed(a - entry))
                ent, e = tbb_table(img, a)
                cases = ent[:-1] if ent[-1] == 0 else ent
                if 0 in cases:
                    raise Fail('the tbb at entry%s has a zero case' % signed(a - entry))
                work.extend(a + 4 + 2 * c for c in cases)
                break
            elif kind == 'tbh':
                if cond:
                    raise Fail('reaches a conditional tbh at entry%s' % signed(a - entry))
                ent, e = tbh_table(img, a)
                if 0 in ent:
                    raise Fail('the tbh at entry%s has a zero case' % signed(a - entry))
                work.extend(a + 4 + 2 * c for c in ent)
                break
            elif kind in ('branch', 'cbranch'):
                work.append(x)
                if kind == 'branch' and not cond:
                    break
            elif kind == 'return' and not cond:
                break
            a += n
    return seen


def identity(img, entry, used=None):
    """The address of the prologue push: one of the first five instructions, with no branch, call, return or sp
    access before it. Raises Fail when there is none."""
    a = entry
    for _ in range(5):
        h1, h2 = img.halves(a)
        for shape in PUSH_SHAPES:
            if shape_matches(shape, h1, h2):
                if used is not None:
                    used.add(shape)
                return a
        if is_flow(h1, h2, a) or touches_sp(h1, h2):
            break
        a += size_of(h1)
    raise Fail('has no push {..., lr} within its first five instructions')


# ---------------------------------------------------------------------------------------------------------------
# Dataflow for record-field witnesses: the walk graph's predecessors, the registers each instruction may write, and
# the writes of one register that can reach one instruction.
# ---------------------------------------------------------------------------------------------------------------

def flow(img, entry):
    """(reached, predecessors, IT-conditional instructions) of walk(img, entry), with walk's edges: fall-through,
    branch targets and table cases, none out of a return or an unconditional branch."""
    reached, preds, conds = walk(img, entry), {}, set()
    for a in reached:
        kind, x = classify(*img.halves(a), a)
        if kind == 'it':
            y = a + 2
            for _ in range(x):
                conds.add(y)
                y += size_of(img.hw(y))
    for a in sorted(reached):
        h1, h2 = img.halves(a)
        kind, x = classify(h1, h2, a)
        if kind == 'tbb':
            ent = tbb_table(img, a)[0]
            succ = [a + 4 + 2 * c for c in (ent[:-1] if ent[-1] == 0 else ent)]
        elif kind == 'tbh':
            succ = [a + 4 + 2 * c for c in tbh_table(img, a)[0]]
        elif kind in ('branch', 'cbranch'):
            succ = [x] if kind == 'branch' and a not in conds else [x, a + size_of(h1)]
        elif kind == 'return' and a not in conds:
            succ = []
        else:
            succ = [a + size_of(h1)]
        for b in succ:
            if b in reached:
                preds.setdefault(b, []).append(a)
    return reached, preds, conds


CALL_WRITES = frozenset({0, 1, 2, 3, 12, 14})


def reg_writes(h1, h2):
    """The core registers (0 to 15) one instruction may write, or None for a form this recogniser does not know. A call
    writes r0-r3, r12 and lr (AAPCS: the callee keeps r4-r11 and sp)."""
    if size_of(h1) == 2:
        if h1 < 0x2000:                                            # shift by immediate, adds/subs (register, imm3)
            return {h1 & 7}
        if h1 & 0xf800 == 0x2800:                                  # cmp imm8
            return set()
        if h1 < 0x4000:                                            # movs/adds/subs imm8
            return {(h1 >> 8) & 7}
        if h1 & 0xfc00 == 0x4000:                                  # data processing (tst, cmp, cmn write none)
            return set() if (h1 >> 6) & 0xf in (8, 10, 11) else {h1 & 7}
        if h1 & 0xff00 in (0x4400, 0x4600):                        # add, mov (high registers)
            return {(h1 >> 7 & 1) << 3 | (h1 & 7)}
        if h1 & 0xff00 == 0x4500 or h1 & 0xff80 == 0x4700:         # cmp (high registers), bx
            return set()
        if h1 & 0xff80 == 0x4780:                                  # blx register
            return set(CALL_WRITES)
        if h1 & 0xf800 == 0x4800:                                  # ldr literal
            return {(h1 >> 8) & 7}
        if h1 & 0xf000 == 0x5000:                                  # load/store (register offset)
            return set() if (h1 >> 9) & 7 < 3 else {h1 & 7}
        if 0x6000 <= h1 < 0x9000:                                  # load/store (immediate offset)
            return {h1 & 7} if h1 & 0x0800 else set()
        if h1 & 0xf000 == 0x9000:                                  # load/store (sp-relative)
            return {(h1 >> 8) & 7} if h1 & 0x0800 else set()
        if h1 & 0xf000 == 0xa000:                                  # adr, add rd,sp,#imm
            return {(h1 >> 8) & 7}
        if h1 & 0xff00 == 0xb000 or h1 & 0xfe00 == 0xb400:         # add/sub sp,#imm, push
            return {13}
        if h1 & 0xf500 == 0xb100 or h1 & 0xff00 == 0xbf00:         # cbz/cbnz, it and hints
            return set()
        if h1 & 0xff00 == 0xb200 or h1 & 0xff00 == 0xba00 and h1 & 0x00c0 != 0x0080:   # extend, rev
            return {h1 & 7}
        if h1 & 0xfe00 == 0xbc00:                                  # pop
            return {13} | {k for k in range(8) if h1 >> k & 1} | ({15} if h1 & 0x100 else set())
        if h1 & 0xf800 == 0xc000:                                  # stmia rn!
            return {(h1 >> 8) & 7}
        if h1 & 0xf800 == 0xc800:                                  # ldmia rn(!)
            return {(h1 >> 8) & 7} | {k for k in range(8) if h1 >> k & 1}
        if h1 & 0xf000 == 0xd000 and (h1 >> 8) & 0xf < 0xe or h1 & 0xf800 == 0xe000:   # b<cond>, b
            return set()
        return None
    g = h2
    rn, rd = h1 & 0xf, (g >> 8) & 0xf
    if h1 & 0xf800 == 0xf000 and g & 0x8000:                       # branches and miscellaneous control
        if g & 0xd000 == 0xd000 or g & 0xd001 == 0xc000:           # bl, blx
            return set(CALL_WRITES)
        if g & 0xd000 == 0x9000 or g & 0xd000 == 0x8000 and (h1 >> 6) & 0xe != 0xe or h1 == 0xf3af and g & 0xff00 == 0x8000:
            return set()                                           # b.w, b<cond>.w, nop.w and hints
        return None
    if h1 & 0xfe00 == 0xf800:                                      # load/store single
        load, rt = h1 & 0x0010, g >> 12
        wb = not h1 & 0x0080 and g & 0x0800 and g & 0x0100 and rn != 15
        if h1 & 0x0060 == 0x0060 or load and rt == 15:
            return None                                            # unallocated, a load of pc, a preload hint
        return ({rt} if load else set()) | ({rn} if wb else set())
    if h1 & 0xfe40 == 0xe840:                                      # load/store dual, exclusive, table branch
        if h1 & 0x0120:
            return ({g >> 12, rd} if h1 & 0x0010 else set()) | ({rn} if h1 & 0x0020 else set())
        if h1 & 0xfff0 == 0xe8d0 and g & 0xffe0 == 0xf000:         # tbb, tbh
            return set()
        if h1 & 0xfff0 in (0xe850, 0xe840):                        # ldrex, strex
            return {g >> 12} if h1 & 0x0010 else {rd}
        return None
    if h1 & 0xfe40 == 0xe800:                                      # load/store multiple
        return ({k for k in range(16) if g >> k & 1} if h1 & 0x0010 else set()) | ({rn} if h1 & 0x0020 else set())
    if h1 & 0xfe00 == 0xea00 or h1 & 0xfa00 == 0xf000:             # data processing (shifted register, modified imm)
        return set() if rd == 15 and h1 & 0x0010 and (h1 >> 5) & 0xf in (0, 4, 8, 13) else {rd}
    if h1 & 0xfa00 == 0xf200 or h1 & 0xff00 == 0xfa00 and g & 0xf000 == 0xf000 or h1 & 0xff80 == 0xfb00:
        return {rd}                                                # plain immediate, register, multiply
    if h1 & 0xff80 == 0xfb80:                                      # long multiply, divide
        return {rd} if h1 & 0xffd0 == 0xfb90 else {g >> 12, rd}
    if h1 & 0xffe0 == 0xec40:                                      # vmov of two core registers
        return {g >> 12, rn} if h1 & 0x0010 else set()
    if h1 & 0xfe00 == 0xec00 and g & 0x0e00 == 0x0a00:             # vldr/vstr/vldm/vstm/vpush/vpop
        return {rn} if h1 & 0x0020 else set()
    if h1 & 0xff00 == 0xee00 and g & 0x0e00 == 0x0a00:             # fp data processing, fp register transfer
        return {g >> 12} if g & 0x0010 and h1 & 0x0010 and g >> 12 != 15 else set()
    return None


# Planted encodings, one or more per reg_writes branch (decoder branch must fire): (h1, h2, registers written; None
# for an unknown form, CALL for a call).
CALL = 'call'
WRITE_SAMPLES = (
    (0x00d1, None, {1}), (0x18d1, None, {1}), (0x1e51, None, {1}), (0x2905, None, set()), (0x2328, None, {3}),
    (0x4211, None, set()), (0x4359, None, {1}), (0x4688, None, {8}), (0x4488, None, {8}), (0x4588, None, set()),
    (0x4770, None, set()), (0x4798, None, CALL), (0x4b04, None, {3}), (0x50d1, None, set()), (0x58d1, None, {1}),
    (0x6051, None, set()), (0x6851, None, {1}), (0x9101, None, set()), (0x9901, None, {1}), (0xaf00, None, {7}),
    (0xa001, None, {0}), (0xb085, None, {13}), (0xb130, None, set()), (0xb2f1, None, {1}), (0xb510, None, {13}),
    (0xba11, None, {1}), (0xbd10, None, {4, 13, 15}), (0xbf08, None, set()), (0xc403, None, {4}),
    (0xcc03, None, {0, 1, 4}), (0xd1fe, None, set()), (0xe7fe, None, set()), (0xdf00, None, None),
    (0xf000, 0xf800, CALL), (0xf000, 0xb800, set()), (0xf000, 0x8000, set()), (0xf3af, 0x8000, set()),
    (0xf3ef, 0x8008, None), (0xf8d4, 0x0008, {0}), (0xf85c, 0x2d28, {2, 12}), (0xf841, 0x0b04, {1}),
    (0xf8c1, 0x0004, set()), (0xf854, 0x000a, {0}), (0xf85d, 0xfb04, None), (0xf870, 0x0000, None),
    (0xe9d5, 0x4107, {1, 4}), (0xe9c7, 0x2201, set()), (0xe9e7, 0x2201, {7}), (0xe8df, 0xf000, set()),
    (0xe851, 0x0f00, {0}), (0xe841, 0x0200, {2}), (0xe8d1, 0x0faf, None), (0xe8bd, 0x8030, {4, 5, 13, 15}),
    (0xe92d, 0x4010, {13}), (0xe89e, 0x0007, {0, 1, 2}), (0xeb09, 0x0408, {4}), (0xebb1, 0x0f02, set()),
    (0xf04f, 0x0828, {8}), (0xf1bb, 0x0f00, set()), (0xf025, 0x4560, {5}), (0xf204, 0x2625, {6}),
    (0xfa01, 0xf002, {0}), (0xfb08, 0xfa09, {10}), (0xfbb3, 0xf6f6, {6}), (0xfba2, 0x0103, {0, 1}),
    (0xec51, 0x0a10, {0, 1}), (0xec41, 0x0a10, set()), (0xed90, 0x8a90, set()), (0xed2d, 0x8b02, {13}),
    (0xeeb0, 0x0a48, set()), (0xee10, 0x0a10, {0}), (0xeef1, 0xfa10, set()), (0xee00, 0x0a10, set()),
    (0xee00, 0x0000, None), (0xfe00, 0x0a00, None),
)


def reaching_writes(img, entry, preds, conds, use, reg):
    """The instructions whose write of register reg can reach the instruction at use on the walk graph ('entry' when a
    path from the function entry writes it nowhere). An IT-conditional write lets the older value through too. Raises
    Fail at an instruction reg_writes does not know."""
    out, seen, work = ({'entry'} if use == entry else set()), set(), list(preds.get(use, ()))
    while work:
        p = work.pop()
        if p in seen:
            continue
        seen.add(p)
        w = reg_writes(*img.halves(p))
        if w is None:
            raise Fail('cannot tell which registers the instruction at entry%s (bytes %s) writes' % (signed(p - entry), insn_bytes(img, p)))
        if reg in w:
            out.add(p)
            if p not in conds:
                continue
        if p == entry:
            out.add('entry')
        work.extend(preds.get(p, ()))
    return out


# Immediate-offset store forms the highest-store check recognises: (form name, bytes stored; 0 for a list store).
STORE_FORMS = (
    ('str-imm5', 4), ('strh-imm5', 2), ('strb-imm5', 1),
    ('str.w-imm12', 4), ('strh.w-imm12', 2), ('strb.w-imm12', 1),
    ('str-imm8', 4), ('strh-imm8', 2), ('strb-imm8', 1),
    ('strd', 8), ('vstr-s', 4), ('vstr-d', 8), ('stm', 0),
)


def store_extent(h1, h2):
    """(form, rn, end offset or None, writeback) for an immediate-offset store, or None for anything else."""
    if size_of(h1) == 2:
        if h1 & 0xf800 == 0x6000:
            return 'str-imm5', (h1 >> 3) & 7, ((h1 >> 6) & 31) * 4 + 4, False
        if h1 & 0xf800 == 0x8000:
            return 'strh-imm5', (h1 >> 3) & 7, ((h1 >> 6) & 31) * 2 + 2, False
        if h1 & 0xf800 == 0x7000:
            return 'strb-imm5', (h1 >> 3) & 7, ((h1 >> 6) & 31) + 1, False
        if h1 & 0xf800 == 0xc000:
            return 'stm', (h1 >> 8) & 7, 4 * bin(h1 & 0xff).count('1'), True
        return None
    if h2 is None:
        return None
    rn = h1 & 0xf
    for form, val, n in (('str.w-imm12', 0xf8c0, 4), ('strh.w-imm12', 0xf8a0, 2), ('strb.w-imm12', 0xf880, 1)):
        if h1 & 0xfff0 == val:
            return form, rn, (h2 & 0xfff) + n, False
    for form, val, n in (('str-imm8', 0xf840, 4), ('strh-imm8', 0xf820, 2), ('strb-imm8', 0xf800, 1)):
        if h1 & 0xfff0 == val and h2 & 0x0800:
            p, u, w = (h2 >> 10) & 1, (h2 >> 9) & 1, (h2 >> 8) & 1
            off = (h2 & 0xff) if u else -(h2 & 0xff)
            return form, rn, (off if p else 0) + n, bool(w)
    if h1 & 0xfe50 == 0xe840:                                     # strd (any P/U/W)
        p, u, w = (h1 >> 8) & 1, (h1 >> 7) & 1, (h1 >> 5) & 1
        if p or w:
            off = (h2 & 0xff) * 4 * (1 if u else -1)
            return 'strd', rn, (off if p else 0) + 8, bool(w)
    if h1 & 0xffb0 == 0xed00 and h2 & 0x0e00 == 0x0a00:           # vstr with U = 0 (ends at or below +0)
        return ('vstr-s' if h2 & 0x0f00 == 0x0a00 else 'vstr-d'), rn, 0, False
    if h1 & 0xffb0 == 0xed80 and h2 & 0x0e00 == 0x0a00:           # vstr with U = 1
        n = 4 if h2 & 0x0f00 == 0x0a00 else 8
        return ('vstr-s' if n == 4 else 'vstr-d'), rn, (h2 & 0xff) * 4 + n, False
    if h1 & 0xffd0 == 0xe880 or h1 & 0xffd0 == 0xe900:            # stmia.w / stmdb
        return 'stm', rn, (4 * bin(h2 & 0xffff).count('1') if h1 & 0x0100 == 0 else 0), bool(h1 & 0x20)
    return None


# Planted encodings that prove each store recogniser can match (decoder branch must fire): (h1, h2, form, rn, end).
STORE_SAMPLES = (
    (0x6122, None, 'str-imm5', 4, 0x14), (0x80a2, None, 'strh-imm5', 4, 6), (0x7122, None, 'strb-imm5', 4, 5),
    (0xc40c, None, 'stm', 4, 8),
    (0xf8c4, 0x3104, 'str.w-imm12', 4, 0x108), (0xf8a4, 0x3010, 'strh.w-imm12', 4, 0x12),
    (0xf884, 0x3100, 'strb.w-imm12', 4, 0x101),
    (0xf844, 0x3c04, 'str-imm8', 4, 0), (0xf824, 0x3e02, 'strh-imm8', 4, 4), (0xf804, 0x3e01, 'strb-imm8', 4, 2),
    (0xe9c4, 0x5541, 'strd', 4, 0x10c), (0xed84, 0x7a04, 'vstr-s', 4, 0x14), (0xed84, 0x7b02, 'vstr-d', 4, 0x10),
    (0xe884, 0x000c, 'stm', 4, 8),
)


# ---------------------------------------------------------------------------------------------------------------
# Inputs: stock image, tree data, header.
# ---------------------------------------------------------------------------------------------------------------

def load_module(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


RAM_WINDOW = load_module(FW/'tools'/'check_layout.py', 'stock_layout_lint').RAM_WINDOW
rebase_apply = load_module(FW/'tools'/'rebase_apply.py', 'stock_layout_rebase_apply')


def active_table(spec):
    """The one rebase table in baseline/ whose `to` is the tree's stock base."""
    found = []
    for p in sorted((FW/'baseline').glob('rebase-*-to-*.json')):
        t = json.loads(p.read_text())
        if t.get('to') == spec['stockBase']:
            found.append(t)
    if len(found) != 1:
        raise Fail('%d rebase tables lead to %s, need exactly 1' % (len(found), spec['stockBase']))
    return found[0]


def read_link():
    out = {}
    for m in re.finditer(r'^\s*(\w+)\s*=\s*(0x[0-9a-fA-F]+)\s*;', (FW/'link.ld').read_text(), re.M):
        if m.group(1) in out:
            raise Fail('link.ld defines %s twice' % m.group(1))
        out[m.group(1)] = int(m.group(2), 16) & ~1
    return out


def clang(args, text):
    r = subprocess.run(['xcrun', 'clang'] + args + ['-x', 'c', '-'], input=text, capture_output=True, text=True)
    return r.returncode, r.stdout, r.stderr


class Evaluator:
    """Integers (optionally with a u suffix) combined with + - * and parentheses, nothing else."""
    TOKEN = re.compile(r'\s*(?:(0[xX][0-9a-fA-F]+|\d+)[uU]?(?![0-9A-Za-z_])|([-+*()]))')

    def __init__(self, text):
        self.toks, pos = [], 0
        text = text.strip()
        while pos < len(text):
            m = self.TOKEN.match(text, pos)
            if not m or m.end() == pos:
                raise ValueError(text)
            self.toks.append(int(m.group(1), 0) if m.group(1) else m.group(2))
            pos = m.end()
        self.k = 0

    def value(self):
        v = self.sum()
        if self.k != len(self.toks):
            raise ValueError('trailing tokens')
        return v

    def peek(self):
        return self.toks[self.k] if self.k < len(self.toks) else None

    def sum(self):
        v = self.product()
        while self.peek() in ('+', '-'):
            op = self.toks[self.k]; self.k += 1
            v = v + self.product() if op == '+' else v - self.product()
        return v

    def product(self):
        v = self.atom()
        while self.peek() == '*':
            self.k += 1
            v *= self.atom()
        return v

    def atom(self):
        t = self.peek()
        self.k += 1
        if isinstance(t, int):
            return t
        if t == '(':
            v = self.sum()
            if self.peek() != ')':
                raise ValueError('missing )')
            self.k += 1
            return v
        if t == '-':
            return -self.atom()
        raise ValueError('unexpected %r' % (t,))


def header_values(flags):
    """{name: (value, derived parts or None)} for every TIO_STOCK_* macro and every LEGACY_NAMES name."""
    rc, out, err = clang(['-dM', '-E', '--target=arm-none-eabi'] + flags, '')
    if rc:
        raise Fail('clang -dM on the tree flags failed: %s' % err.strip().splitlines()[0])
    defs = {}
    for line in out.splitlines():
        m = re.match(r'#define (\w+) (.*)$', line)
        if m and (m.group(1).startswith('TIO_STOCK_') or m.group(1) in LEGACY_NAMES) and m.group(1) != GUARD_MACRO:
            defs[m.group(1)] = m.group(2).strip()
    if not defs:
        raise Fail('no header macros found')
    names = sorted(defs)
    # One probe line per name, keyed by its index (a name between the markers would expand too).
    rc, out, err = clang(['-E', '-P', '--target=arm-none-eabi'] + flags, ''.join('@%d@ %s\n' % (k, n) for k, n in enumerate(names)))
    if rc:
        raise Fail('clang -E on the header probe failed: %s' % err.strip().splitlines()[0])
    expanded = {}
    for line in out.splitlines():
        m = re.match(r'@(\d+)@ (.*)$', line)
        if m:
            if names[int(m.group(1))] in expanded:
                raise Fail('header probe line %s appears twice' % m.group(1))
            expanded[names[int(m.group(1))]] = m.group(2)
    result = {}
    for n in names:
        if n not in expanded:
            raise Fail('header macro %s did not expand in the probe' % n)
        try:
            v = Evaluator(expanded[n]).value()
        except ValueError:
            raise Fail('header macro %s expands to %r, which is not a plain integer expression' % (n, expanded[n]))
        idents = set(re.findall(r'[A-Za-z_]\w*', re.sub(r'(0[xX][0-9a-fA-F]+|\d+)[uU]', '', defs[n])))
        parts = None
        if idents & set(defs):
            parts = re.fullmatch(r'\(?\s*(\w+(?:\s*\+\s*\w+)+)\s*\)?', defs[n])
            if not parts or any(p not in defs for p in re.split(r'\s*\+\s*', parts.group(1))):
                raise Fail('derived header macro %s is not a sum of header names: %s' % (n, defs[n]))
            parts = re.split(r'\s*\+\s*', parts.group(1))
        result[n] = (v, parts)
    return result


def check_header(build, flags):
    """Base refusal, the define lines' names, and no long hex token in the header. Returns the refused labels."""
    fails = []
    text = HEADER.read_text()
    expected = ['TD_STOCK_10412'] + ['TD_STOCK_%s' % b.replace('.', '') for b in build.DEFINE_BASES]
    sums = [l for l in text.splitlines() if re.match(r'#if\s+TD_STOCK_\w+\s*\+', l)]
    if len(sums) != 1:
        fails.append('stock_layout.h has %d sum lines, need 1' % len(sums))
    elif re.findall(r'TD_STOCK_\w+', sums[0]) != expected or not re.search(r'!=\s*1\s*$', sums[0]):
        fails.append('stock_layout.h sum line names %s, need %s' % (' + '.join(re.findall(r'TD_STOCK_\w+', sums[0])), ' + '.join(expected)))
    defd = [l for l in text.splitlines() if l.startswith('#if !defined(TD_STOCK_')]
    if len(defd) != 1 or re.findall(r'TD_STOCK_\w+', defd[0]) != expected:
        fails.append('stock_layout.h defined-check line does not name exactly %s' % ', '.join(expected))
    for i, line in enumerate(text.splitlines(), 1):
        for m in re.finditer(r'0[xX][0-9a-fA-F]{6,}\w*', line):
            fails.append('stock_layout.h line %d has a 6-or-more-digit hex token %s' % (i, m.group(0)))
    probe = '#include "stock_layout.h"\n'
    inc = ['--target=arm-none-eabi', '-E', '-P', '-I', str(FW/'src')]
    refused = []
    for b in build.STOCK_BASES:
        rc, _, err = clang(inc + build.stock_defines(b), probe)
        if b == TREE_BASE:
            if rc:
                fails.append('base %s was refused by stock_layout.h: %s' % (b, err.strip().splitlines()[0]))
        elif rc == 0:
            fails.append('base %s was not refused by stock_layout.h' % b)
        elif b not in build.DEFINE_BASES:
            # a base stock_layout.h does not name yet (1.0.7.22): every named define is 0, so its sum check refuses it
            if 'exactly one TD_STOCK_* base define must be 1' not in err:
                fails.append('base %s was refused by stock_layout.h, but not by its sum check' % b)
            else:
                refused.append(b)
        elif 'no proven layout for this stock base' not in err:
            fails.append('base %s was refused by stock_layout.h, but not by its no-proven-layout check' % b)
        else:
            refused.append(b)
    rc, _, err = clang(inc, probe)
    if rc == 0:
        fails.append('no define was not refused by stock_layout.h')
    elif 'every TD_STOCK_* base define must be set' not in err:
        fails.append('no define was refused by stock_layout.h, but not by its defined check')
    else:
        refused.append('no define')
    return fails, refused


# ---------------------------------------------------------------------------------------------------------------
# Locators.
# ---------------------------------------------------------------------------------------------------------------

STR_HASH = re.compile(r'sha256=([0-9a-f]{64}),len=(\d+)$')


def str_text_of(sid):
    """The text of a quoted str: ID, or None for a hash ID."""
    m = re.fullmatch(r'"(.*)"', sid)
    return m.group(1) if m else None


class World:
    """Everything the locators read, and the caches built from the original image."""

    def __init__(self, img, link, edits, table, pins):
        self.img, self.link, self.edits = img, link, edits
        self.values = {v['name']: int(v['new'], 16) for v in table['values']}
        self.pins = pins
        self.header = {}        # the header values, set by main (the record transform reads PREFIX_BEGIN and PREFIX_BYTES)
        self.cache = {}
        self.loads_cache = {}
        self.used = set()
        self.copies = []
        for i in range(0, 4096 - 11, 4):
            s, e, d = struct.unpack_from('<3I', img.b, i)
            if FLASH <= s < e <= img.end and not FLASH <= d < img.end:
                self.copies.append((s, e, d))

    def edit(self, target):
        if not target:
            raise Fail('edit: locator with an empty target')
        m = [e for e in self.edits if e.get('target') == target]
        if len(m) != 1:
            raise Fail('edit:%s matches %d edits, need exactly 1' % (target, len(m)))
        return int(m[0]['address'], 16)

    def string_runtime(self, sid):
        text = str_text_of(sid)
        if text is not None:
            if text not in LVGL_NAMES:
                raise Fail('str:"%s" carries vendor text; write it as sha256 and length' % text)
            raw = text.encode()
            hits = [m.start() for m in re.finditer(b'(?<=\\x00)' + re.escape(raw) + b'(?=\\x00)', self.img.b)]
        else:
            m = STR_HASH.match(sid)
            if not m:
                raise Fail('str:%s is neither a quoted LVGL name nor sha256=<64 hex>,len=<n>' % sid)
            n = int(m.group(2))
            hits = [x.start() for x in re.finditer(b'(?<=\\x00)[^\\x00]{%d}(?=\\x00)' % n, self.img.b)
                    if hashlib.sha256(x.group(0)).hexdigest() == m.group(1)]
        if len(hits) != 1:
            raise Fail('str:%s: %d copies in the AP image, need exactly 1' % (sid, len(hits)))
        fa = FLASH + hits[0]
        recs = [(s, e, d) for s, e, d in self.copies if s <= fa < e]
        if len(recs) != 1:
            raise Fail('str:%s lies in %d start-up copy records, need exactly 1' % (sid, len(recs)))
        s, e, d = recs[0]
        return d + fa - s

    def scan_loads(self, wanted):
        """For each value in `wanted`, the addresses of every literal load of it (C.4 scan), in address order."""
        need = [v for v in wanted if v not in self.loads_cache]
        if not need:
            return
        b, found = self.img.b, {v: [] for v in need}
        targets = set(need)
        hw = memoryview(bytes(b[:len(b) & ~1])).cast('H')
        count = len(hw)
        for k in range(count):
            h = hw[k]
            i = 2 * k
            if 0x4800 <= h <= 0x4fff:
                t = ((i + 4) & ~3) + (h & 0xff) * 4
            elif h == 0xf8df or h == 0xf85f:
                if k + 1 >= count:
                    continue
                imm = hw[k + 1] & 0xfff
                t = ((i + 4) & ~3) + (imm if h == 0xf8df else -imm)
            else:
                continue
            if t & 3 or t < 0 or t + 4 > len(b):
                continue
            w = struct.unpack_from('<I', b, t)[0]
            if w in targets:
                found[w].append(FLASH + i)
        self.loads_cache.update(found)

    def loads(self, value):
        self.scan_loads([value])
        return self.loads_cache[value]

    def lit_value(self, row):
        # A link.ld symbol in the lint's RAM window (the launcher global) is a literal locator too. The window
        # is check_layout.RAM_WINDOW, so this test, the lint and rebase_apply share one RAM window.
        if row not in self.values and row in self.link and RAM_WINDOW[0] <= self.link[row] < RAM_WINDOW[1]:
            return self.link[row]
        if row not in self.values:
            raise Fail('lit:%s: no such value row in the active table' % row)
        return self.values[row]

    def resolve(self, loc):
        if loc not in self.cache:
            self.cache[loc] = self._resolve(loc)
        return self.cache[loc]

    def _resolve(self, loc):
        if loc.startswith('ptr:'):
            inner, _, off = loc[4:].rpartition('@')
            if not inner or not re.fullmatch(r'-?0x[0-9a-f]+', off):
                raise Fail('%s: malformed ptr: locator' % loc)
            a = self.resolve(inner) + int(off, 16)
            d = decode(self.img, a, 'ldr-lit')
            if d is None:
                raise Fail('%s: no literal load at %s%s (bytes %s)' % (loc, inner, signed(int(off, 16)), insn_bytes(self.img, a)))
            w = self.img.word(d.field)
            if not w & 1 or not self.img.inside(w & ~1):
                raise Fail('%s: the loaded word is not a Thumb code pointer into the AP image' % loc)
            return w & ~1
        if loc.startswith('call:'):
            inner, _, off = loc[5:].rpartition('@')
            if not inner or not re.fullmatch(r'0x[0-9a-f]+', off):
                raise Fail('%s: malformed call: locator' % loc)
            a = self.resolve(inner) + int(off, 16)
            d = decode(self.img, a, 'bl')
            if d is None:
                raise Fail('%s: no BL at %s%s (bytes %s)' % (loc, inner, signed(int(off, 16)), insn_bytes(self.img, a)))
            return d.field & ~1
        kind, _, rest = loc.partition(':')
        if kind == 'link':
            if rest not in self.link:
                raise Fail('%s: no such link.ld symbol' % loc)
            return self.link[rest]
        if kind == 'edit':
            return self.edit(rest)
        if kind == 'value':
            if rest not in self.values:
                raise Fail('%s: no such value row in the active table' % loc)
            return self.values[rest] & ~1
        if kind in ('lit', 'str'):
            key, _, k = rest.rpartition('#')
            if not key or not k.isdigit():
                raise Fail('%s: malformed locator' % loc)
            value = self.lit_value(key) if kind == 'lit' else self.string_runtime(key)
            pin = self.pins.get(kind, {}).get(key)
            if pin is None:
                raise Fail('%s: no pinned load total for %s' % (loc, key))
            got = self.loads(value)
            if len(got) != pin:
                raise Fail('%s:%s: %d loads, pinned %d' % (kind, key, len(got), pin))
            if int(k) >= len(got):
                raise Fail('%s: load %s does not exist' % (loc, k))
            return got[int(k)]
        raise Fail('%s: unknown locator form' % loc)

    def is_entry_form(self, loc):
        return loc.split(':', 1)[0] in ('link', 'edit', 'value', 'call', 'ptr')

    def check_load(self, loc, used):
        """For a lit: or str: locator, the instruction at the located address must decode as a literal load."""
        if loc.split(':', 1)[0] not in ('lit', 'str'):
            return
        a = self.resolve(loc)
        if not any(decode(self.img, a, s, used) for s in LOAD_SHAPES):
            raise Fail('%s: the located instruction (bytes %s) is not a literal load' % (loc, insn_bytes(self.img, a)))


def locators_in(loc):
    """Every locator nested in loc, outermost first."""
    out = [loc]
    while loc.startswith(('call:', 'ptr:')):
        loc = loc.split(':', 1)[1].rpartition('@')[0]
        out.append(loc)
    return out


# ---------------------------------------------------------------------------------------------------------------
# Witness checks.
# ---------------------------------------------------------------------------------------------------------------

def transform(rec, img, d):
    t = rec['transform']
    if t == 'tbh':
        ent, e = tbh_table(img, d.a)
        return e, ('table of %d halfwords' % e), ent
    f = d.field
    if t == 'id':
        return f, None, None
    if t == '+1':
        return f + 1, None, None
    if t == '+8':
        return f + 8, None, None
    return f + t['add'], None, None


def label(rec, off=None):
    return '%s witness %d (%s%s)' % (rec['constant'], rec['n'], rec['where'], signed(rec['at'] if off is None else off))


# Record fields: the shapes a record-field witness may have, the loads that may give its base the PREFIX_BEGIN word,
# and the moves that may give a mul factor PREFIX_BYTES.
RECORD_SHAPES = ('ldr.w-reg',)
BEGIN_SHAPES = ('ldr-imm5', 'ldr.w-imm12', 'ldrd-imm8')
SIZE_SHAPES = ('mov.w-imm', 'movs-imm8')


def is_record(rec):
    return isinstance(rec['transform'], dict) and 'record' in rec['transform']


def loaded_offset(cd, reg):
    """The offset a BEGIN_SHAPES load cd reads into reg, a register it writes (reaching_writes found it there: rt, or
    rt2 of an ldrd); None when cd is None (the write is no such load)."""
    if cd is None:
        return None
    return cd.field + 4 if cd.shape == 'ldrd-imm8' and cd.regs['rt'] != reg else cd.field


def record_field(rec, world, img, d, used=None, uses=None):
    """The field a record-field witness loads: 0, when every write of its base register that can reach it loads the
    PREFIX_BEGIN word from the function's first argument, and every write of its index register is a mul with a factor
    that only moves of PREFIX_BYTES write. The first argument is r0 at the load's address register with no write of r0
    on any path from the entry, or a register whose every reaching write is a mov from r0 with no write of r0 on any
    path from the entry to that mov. That the argument is the vector's owner object is not shown. Raises Fail otherwise.
    `uses` receives (shape, address) of every instruction the proof decoded."""
    what, prefix = label(rec), rec['transform']['record']
    names = (prefix + '_BEGIN', prefix + '_BYTES')
    missing = [n for n in names if n not in world.header]
    if missing:
        raise Fail('%s: transform record %s needs header macro %s' % (what, prefix, ', '.join(missing)))
    begin, size = (world.header[n][0] for n in names)
    if d.field != 1:
        raise Fail('%s: the index register is scaled by %d; a record field load adds index times %s unscaled' % (what, d.field, names[1]))
    _, entry = function_entry(rec, world)
    _, preds, conds = flow(img, entry)
    base = world.resolve(rec['where'])
    at = lambda x: '%s%s' % (rec['where'], signed(x - base))

    def writes(use, reg, role):
        got = reaching_writes(img, entry, preds, conds, use, reg)
        if 'entry' in got:
            raise Fail('%s: %s r%d at %s may still hold its value from the function entry' % (what, role, reg, at(use)))
        return sorted(got)

    def first(x, shapes):
        for s in shapes:
            cd = decode(img, x, s, used)
            if cd is not None:
                return cd
        return None

    def entry_r0(x, role):
        """Fail unless r0 at x holds its value from the function entry (no write of r0 on any path to x)."""
        got = reaching_writes(img, entry, preds, conds, x, 0)
        if got != {'entry'}:
            raise Fail('%s: %s reads r0 at %s, which may be written at %s; it must be the function\'s first argument, '
                       'unwritten since the entry' % (what, role, at(x), ', '.join(at(y) for y in sorted(got - {'entry'}))))

    found = []
    rn, rm = d.regs['rn'], d.regs['rm']
    for x in writes(d.a, rn, 'the base'):
        cd = first(x, BEGIN_SHAPES)
        off = loaded_offset(cd, rn)
        if off != begin:
            raise Fail('%s: the base r%d may be written at %s (bytes %s), %s %s (%s)' % (
                what, rn, at(x), insn_bytes(img, x), 'which is not a load of' if off is None else 'a load from %s, not from' % hexs(off),
                names[0], hexs(begin)))
        found.append((cd.shape, x))
        # The base load's address register: the function's first argument, r0 itself or a mov from it.
        src = cd.regs['rn']
        if src == 0:
            entry_r0(x, 'the base load')
            continue
        for y in writes(x, src, 'the base load\'s address register'):
            mv = first(y, ('mov-reg',))
            if mv is None or mv.regs['rm'] != 0:
                raise Fail('%s: the base load at %s reads r%d, which may be written at %s (bytes %s), not by a mov from r0, '
                           'the function\'s first argument' % (what, at(x), src, at(y), insn_bytes(img, y)))
            entry_r0(y, 'the mov')
            found.append(('mov-reg', y))
    for x in writes(d.a, rm, 'the index'):
        cd = first(x, ('mul',))
        if cd is None:
            raise Fail('%s: the index r%d may be written at %s (bytes %s), not a mul' % (what, rm, at(x), insn_bytes(img, x)))
        found.append(('mul', x))
        moves = None
        for op in ('rn', 'rm'):
            try:
                sds = [(y, first(y, SIZE_SHAPES)) for y in writes(x, cd.regs[op], 'the factor')]
            except Fail:
                continue
            if all(sd is not None and sd.field == size for _, sd in sds):
                moves = [(sd.shape, y) for y, sd in sds]
                break
        if moves is None:
            raise Fail('%s: no factor of the mul at %s (bytes %s) is written only by moves of %s (%s)' % (
                what, at(x), insn_bytes(img, x), names[1], hexs(size)))
        found += moves
    if uses is not None:
        uses.extend(found)
    return 0


def check_regs(what, d, want):
    for k, v in sorted(want.items()):
        if k not in d.regs:
            raise Fail('%s: shape %s has no register %s' % (what, d.shape, k))
        if d.regs[k] != v:
            raise Fail('%s: register %s is %s%d, record says %s%d' % (what, k, 's' if k == 'sd' else 'r', d.regs[k], 's' if k == 'sd' else 'r', v))
    missing = sorted(set(d.regs) - set(want))
    if missing:
        raise Fail('%s: record does not give register(s) %s' % (what, ', '.join(missing)))


def check_witness(rec, world, img, header_value, used=None):
    """Check 4 for one record: locate, decode, registers, context, extra checks, transform, compare. Raises Fail."""
    base = world.resolve(rec['where'])
    a = base + rec['at']
    for loc in locators_in(rec['where']):
        world.check_load(loc, used)
    d = decode(img, a, rec['shape'], used)
    if d is None:
        raise Fail('%s: expected shape %s, found bytes %s that match no %s form' % (label(rec), rec['shape'], insn_bytes(img, a), rec['shape']))
    check_regs(label(rec), d, rec.get('regs', {}))
    for c in rec.get('context', []):
        cw = c.get('where', rec['where'])
        ca = world.resolve(cw) + c['at']
        what = '%s context %s%s' % (label(rec), cw, signed(c['at']))
        for loc in locators_in(cw):
            world.check_load(loc, used)
        cd = decode(img, ca, c['shape'], used)
        if cd is None:
            raise Fail('%s: expected shape %s, found bytes %s that match no %s form' % (what, c['shape'], insn_bytes(img, ca), c['shape']))
        check_regs(what, cd, c.get('regs', {}))
        if 'field' in c and cd.field != c['field']:
            raise Fail('%s: field %s, record says %s' % (what, hexs(cd.field), hexs(c['field'])))
        if 'target' in c:
            want = world.resolve(c['target'])
            if cd.field & ~1 != want:
                raise Fail('%s: bl does not go to %s' % (what, c['target']))
    if rec['transform'] == '+1':
        # The compare's flags must reach the bls/bhi unchanged: only mov-reg (which sets no flags) may come between.
        bcc = [c for c in rec['context'] if c['shape'] == 'bcc'][0]
        x, end = a + d.n, base + bcc['at']
        while x < end:
            if decode(img, x, 'mov-reg') is None:
                raise Fail('%s: the instruction at %s%s (bytes %s) between the compare and its bcc may change the flags' % (
                    label(rec), rec['where'], signed(x - base), insn_bytes(img, x)))
            x += 2
        cond = decode(img, end, 'bcc').field
        if x != end or cond not in PLUS_ONE_CONDS:
            raise Fail('%s: the compare is not followed by bls or bhi' % label(rec))
    if is_record(rec):
        value = record_field(rec, world, img, d, used)
        if value != header_value:
            raise Fail('%s: transform record %s gives field %s, header says %s' % (label(rec), rec['transform']['record'], hexs(value), hexs(header_value)))
        return d
    value, note, ent = transform(rec, img, d)
    if rec['transform'] == 'tbh':
        # One halfword entry per message id: the first case starts right after the table, so the table length is the
        # smallest entry.
        if value != header_value:
            raise Fail('%s: tbh %s; header says %s entries' % (label(rec), note, hexs(header_value)))
        return d
    if value != header_value:
        raise Fail('%s: field %s, transform %s gives %s, header says %s' % (
            label(rec), hexs(d.field), rec['transform'] if isinstance(rec['transform'], str) else 'add %d' % rec['transform']['add'],
            hexs(value), hexs(header_value)))
    return d


def function_entry(rec, world):
    f = rec.get('function')
    if f is None:
        return rec['where'], world.resolve(rec['where'])
    return '%s%s' % (f['where'], signed(f['at'])), world.resolve(f['where']) + f['at']


def check_function(rec, world, img, used=None):
    """Check 5 (rules 1 to 3) for one record. Returns the identity (prologue address)."""
    name, entry = function_entry(rec, world)
    try:
        ident = identity(img, entry, used)
        reached = walk(img, entry)
    except Fail as e:
        raise Fail('%s witness %d: function entry %s %s' % (rec['constant'], rec['n'], name, e))
    a = world.resolve(rec['where']) + rec['at']
    if a not in reached:
        raise Fail('%s witness %d: %s%s is not reached from its function entry' % (rec['constant'], rec['n'], rec['where'], signed(rec['at'])))
    foreign = sorted(x for x in reached if x != ident and any(shape_matches(s, *img.halves(x)) for s in PUSH_SHAPES))
    if foreign:
        raise Fail('%s witness %d: function entry %s reaches a second push {..., lr} at entry%s' % (rec['constant'], rec['n'], name, signed(foreign[0] - entry)))
    for c in rec.get('context', []):
        if 'where' in c and c['where'] != rec['where']:
            other = world.resolve(c['where'])
            try:
                oid = identity(img, other, used)
                oreached = walk(img, other)
            except Fail as e:
                raise Fail('%s witness %d: context function entry %s %s' % (rec['constant'], rec['n'], c['where'], e))
            if other + c['at'] not in oreached:
                raise Fail('%s witness %d: context %s%s is not reached from its function entry' % (rec['constant'], rec['n'], c['where'], signed(c['at'])))
            if any(x != oid and any(shape_matches(s, *img.halves(x)) for s in PUSH_SHAPES) for x in oreached):
                raise Fail('%s witness %d: context function entry %s reaches a second push {..., lr}' % (rec['constant'], rec['n'], c['where']))
        elif world.resolve(rec['where']) + c['at'] not in reached:
            raise Fail('%s witness %d: context %s%s is not reached from its function entry' % (rec['constant'], rec['n'], rec['where'], signed(c['at'])))
    for chk in rec.get('checks', []):
        reg = int(chk['highest-store'][1:])
        limit = None
        for x in sorted(reached):
            st = store_extent(*img.halves(x))
            if st and st[1] == reg:
                if st[3]:
                    raise Fail('%s witness %d: a store at entry%s writes back to r%d' % (rec['constant'], rec['n'], signed(x - entry), reg))
                limit = st[2] if limit is None else max(limit, st[2])
        if limit is None:
            raise Fail('%s witness %d: no store through r%d is reached' % (rec['constant'], rec['n'], reg))
        rec['_highest'] = limit
    return ident


def check_highest(rec, header_value):
    if 'checks' in rec and rec['_highest'] > header_value:
        raise Fail('%s: a store through %s ends at %s, beyond the header value %s' % (
            label(rec), rec['checks'][0]['highest-store'], hexs(rec['_highest']), hexs(header_value)))


# ---------------------------------------------------------------------------------------------------------------
# Code-comment rows of the active table (a source comment quotes a stock function by address). Each row's new address
# must be a function entry in the image, decided from the bytes alone (never from an index's function table, which
# misses leaves reached only through a pointer): it equals a link.ld symbol, or the code before it ends (a return, or
# a literal-pool word that a pc-relative load reads, after at most one padding halfword) and the code at it starts a
# function (a push {..., lr}, or a short leaf that reaches bx lr with no branch, call or push on the way).
# ---------------------------------------------------------------------------------------------------------------

COMMENT_ROW_SUFFIX = '_comment'
LEAF_MAX = 12            # instructions a leaf may run before its bx lr
PAD_HALFWORDS = (0x0000, 0xbf00)


def pool_loaded(img, w):
    """True when a 16-bit ldr rt,[pc,#n] or a 32-bit ldr.w rt,[pc,#+-n] reads the aligned word at w."""
    if w & 3 or not img.inside(w, 4):
        return False
    for a in range(max(FLASH, w - 4096), w, 2):
        h = img.hw(a)
        if 0x4800 <= h <= 0x4fff and ((a + 4) & ~3) + (h & 0xff) * 4 == w:
            return True
        if h == 0xf8df and img.inside(a + 2) and ((a + 4) & ~3) + (img.hw(a + 2) & 0xfff) == w:
            return True
    for a in range(w + 4, min(img.end - 4, w + 4096), 2):
        if img.hw(a) == 0xf85f and ((a + 4) & ~3) - (img.hw(a + 2) & 0xfff) == w:
            return True
    return False


def ends_before(img, x):
    """How the code before x ends: 'return', 'pool' or None."""
    for pad in (0, 2):
        y = x - pad
        if pad and img.hw(y) not in PAD_HALFWORDS:
            break
        h = img.hw(y - 2)
        if size_of(img.hw(y - 4)) != 4 and (h == 0x4770 or h & 0xff00 == 0xbd00):
            return 'return'
        if img.hw(y - 4) == 0xe8bd and h & 0x8000 or (img.hw(y - 4), h) == (0xf85d, 0xfb04):
            return 'return'
        if y % 4 == 0 and pool_loaded(img, y - 4):
            return 'pool'
    return None


def starts_function(img, x):
    """How the code at x starts a function: 'push', 'leaf' or None."""
    h1, h2 = img.halves(x)
    if any(shape_matches(s, h1, h2) for s in PUSH_SHAPES):
        return 'push'
    a, itn = x, 0
    for _ in range(LEAF_MAX):
        h1, h2 = img.halves(a)
        kind, n = classify(h1, h2, a)
        cond = itn > 0
        if itn:
            itn -= 1
        if kind == 'it':
            itn = n
        elif kind == 'return':
            return 'leaf' if h1 == 0x4770 and not cond else None
        elif kind != 'other' or is_flow(h1, h2, a) or any(shape_matches(s, h1, h2) for s in PUSH_SHAPES):
            return None
        a += size_of(h1)
    return None


def code_entry(img, x, link_addresses):
    """Why x is a function entry ('link.ld symbol', 'pool, push' and so on), or None."""
    if x in link_addresses:
        return 'link.ld symbol'
    before, start = ends_before(img, x), starts_function(img, x)
    return '%s, %s' % (before, start) if before and start else None


def check_comment_rows(img, link, table):
    """(fails, number of code-comment rows) for the active table's code-comment rows, plus a self-check: the same rule
    must refuse the next halfword after every row."""
    fails, rows = [], [v for v in table['values'] if v['name'].endswith(COMMENT_ROW_SUFFIX)]
    if not rows:
        fails.append('the active table has no code-comment rows; the comment-row check would prove nothing')
    addresses = set(link.values())
    for v in rows:
        x = int(v['new'], 16) & ~1
        if v.get('kind') != 'code':
            fails.append('table row %s is a comment row but not a code row' % v['name'])
            continue
        if not img.inside(x, 8) or code_entry(img, x, addresses) is None:
            fails.append('table row %s: new %s is not a function entry by its bytes (the code before it ends with %s, the '
                         'code at it starts %s)' % (v['name'], v['new'], ends_before(img, x) if img.inside(x, 8) else 'nothing',
                                                    starts_function(img, x) if img.inside(x, 8) else 'nothing'))
        elif code_entry(img, x + 2, addresses) is not None:
            fails.append('table row %s: the entry rule also accepts %s+2, so it decides nothing there' % (v['name'], v['new']))
    return fails, len(rows)


# ---------------------------------------------------------------------------------------------------------------
# JSON structure (check 3).
# ---------------------------------------------------------------------------------------------------------------

def check_json(data):
    fails = []
    if data.get('format') != 'turboio-stock-layout-1' or data.get('stockBase') != TREE_BASE:
        fails.append('stock_layout_witnesses.json: format must be turboio-stock-layout-1 and stockBase %s' % TREE_BASE)
    if set(data) != TOP_KEYS:
        fails.append('stock_layout_witnesses.json: top-level keys must be exactly %s' % ', '.join(sorted(TOP_KEYS)))
    for row in data.get('moduleMessageIds', []):
        if set(row) != {'name', 'source'} or not re.fullmatch(r'[A-Z][A-Z0-9_]*', str(row.get('name'))) or \
                not re.fullmatch(r'[\w./-]+\.[ch]', str(row.get('source'))) or '..' in str(row.get('source')):
            fails.append('stock_layout_witnesses.json: module message id row %r needs exactly a macro name and a source path' % (row,))
    locs = []
    for i, r in enumerate(data.get('witnesses', [])):
        tag = 'record %d (%s)' % (i, r.get('constant'))
        extra = set(r) - RECORD_KEYS
        miss = {'constant', 'n', 'where', 'at', 'shape', 'regs', 'transform', 'why'} - set(r)
        if extra or miss:
            fails.append('%s: fields %s missing, %s unknown' % (tag, sorted(miss), sorted(extra)))
            continue
        if r['shape'] not in ENC:
            fails.append('%s: unknown shape %s' % (tag, r['shape']))
        record = isinstance(r['transform'], dict) and set(r['transform']) == {'record'}
        if not (r['transform'] in TRANSFORMS or (isinstance(r['transform'], dict) and set(r['transform']) == {'add'} and isinstance(r['transform']['add'], int))
                or record and re.fullmatch(r'TIO_STOCK_[A-Z0-9_]+', str(r['transform']['record']))):
            fails.append('%s: unknown transform %r' % (tag, r['transform']))
        if (r['transform'] == 'tbh') != (r['shape'] == 'tbh'):
            fails.append('%s: the tbh transform goes with the tbh shape only' % tag)
        if record != (r['shape'] in RECORD_SHAPES):
            fails.append('%s: the record transform goes with the %s shape only' % (tag, ' or '.join(RECORD_SHAPES)))
        if record and not str(r['constant']).startswith('%s_' % r['transform']['record']):
            fails.append('%s: transform record %s does not name the vector of %s' % (tag, r['transform']['record'], r['constant']))
        if type(r['n']) is not int or r['n'] not in (1, 2) or not isinstance(r['at'], int):
            fails.append('%s: n must be 1 or 2 and at an integer' % tag)
        if not isinstance(r['why'], str) or len(r['why']) < 10:
            fails.append('%s: why must be a sentence' % tag)
        if 'function' in r:
            if set(r['function']) != {'where', 'at'}:
                fails.append('%s: function needs exactly where and at' % tag)
            else:
                locs.append(r['function']['where'])
        elif not r['where'].split(':', 1)[0] in ('link', 'edit', 'value', 'call', 'ptr'):
            fails.append('%s: a %s locator is never a function entry; the record needs a function' % (tag, r['where'].split(':', 1)[0]))
        if 'exception' in r and (r['constant'], r['exception']) != SAME_FUNCTION_EXCEPTION:
            fails.append('%s: the only allowed exception is %s on %s' % (tag, SAME_FUNCTION_EXCEPTION[1], SAME_FUNCTION_EXCEPTION[0]))
        if 'checks' in r and (r['checks'] != [{'highest-store': r['checks'][0].get('highest-store')}] or not re.fullmatch(r'r\d+', str(r['checks'][0].get('highest-store'))) or r['transform'] != '+8'):
            fails.append('%s: checks may only be one highest-store on a register, with the +8 transform' % tag)
        if r['transform'] == '+8' and 'checks' not in r:
            fails.append('%s: the +8 transform needs the highest-store check' % tag)
        if r['transform'] == '+1':
            bccs = [c for c in r.get('context', []) if isinstance(c, dict) and c.get('shape') == 'bcc']
            if r['shape'] not in PLUS_ONE_SHAPES:
                fails.append('%s: the +1 transform goes with %s only' % (tag, ' or '.join(PLUS_ONE_SHAPES)))
            if len(bccs) != 1 or 'where' in bccs[0] or bccs[0].get('field') not in PLUS_ONE_CONDS or not isinstance(bccs[0].get('at'), int) or bccs[0]['at'] <= r['at']:
                fails.append('%s: the +1 transform needs one bcc context after the compare, in the same place, with field %s' % (
                    tag, ' or '.join('%d (%s)' % kv for kv in sorted(PLUS_ONE_CONDS.items()))))
        elif any(isinstance(c, dict) and c.get('shape') == 'bcc' for c in r.get('context', [])):
            fails.append('%s: a bcc context goes with the +1 transform only' % tag)
        locs.append(r['where'])
        for c in r.get('context', []):
            if set(c) - CONTEXT_KEYS or not {'at', 'shape'} <= set(c) or c['shape'] not in ENC:
                fails.append('%s: malformed context entry %r' % (tag, c))
                continue
            if 'target' in c and c['shape'] != 'bl':
                fails.append('%s: a context target goes with the bl shape only' % tag)
            locs.extend(x for x in (c.get('where'), c.get('target')) if x)
    for loc in locs:
        for inner in locators_in(loc):
            if inner.startswith('str:'):
                sid = inner[4:].rpartition('#')[0]
                text = str_text_of(sid)
                if text is not None and text not in LVGL_NAMES:
                    fails.append('str:"%s" carries vendor text; write it as sha256 and length' % text)
                elif text is None and not STR_HASH.match(sid):
                    fails.append('str:%s is neither a quoted LVGL name nor sha256=<64 hex>,len=<n>' % sid)
    for key in data.get('loads', {}).get('str', {}):
        text = str_text_of(key)
        if text is not None and text not in LVGL_NAMES:
            fails.append('str:"%s" carries vendor text; write it as sha256 and length' % text)
    if set(data.get('loads', {})) != {'lit', 'str'}:
        fails.append('stock_layout_witnesses.json: loads must hold lit and str pins')
    return fails, locs


def check_runtime(rows, H, stock_ap, static):
    """Failure lines for the JSON's run-time witness records: each must be the second witness (n, the integer 2) of a
    direct header value that RUNTIME_CONSTANTS names and that has a static witness in `static`, on the tree's base and
    stock AP, with the header's value, an emulator run's name, the sha256 of its result file and of its distinct raw
    read files, the rows that read the value and a why; a value takes at most one. That each RUNTIME_CONSTANTS name has
    its record is checked by main, with the witness count."""
    if not isinstance(rows, list):
        return ['stock_layout_witnesses.json: runtime must be a list']
    fails, seen = [], set()
    for i, r in enumerate(rows):
        name = r.get('constant') if isinstance(r, dict) else None
        tag = 'run-time record %d (%s)' % (i, name)
        if not isinstance(r, dict) or set(r) != RUNTIME_KEYS:
            fails.append('%s: fields must be exactly %s' % (tag, ', '.join(sorted(RUNTIME_KEYS))))
            continue
        if name not in H or H[name][1]:
            fails.append('%s: names no direct header macro' % tag)
            continue
        if name not in RUNTIME_CONSTANTS:
            fails.append('%s: %s may not take a run-time witness: only %s may (RUNTIME_CONSTANTS); every other value '
                         'needs two static witnesses' % (tag, name, ' and '.join(RUNTIME_CONSTANTS)))
        if name in seen:
            fails.append('%s: a second run-time record for %s; a value takes at most one' % (tag, name))
        seen.add(name)
        if not static.get(name):
            fails.append('%s: %s has no static witness; a run-time record only counts as the second witness of a value '
                         'with one in the image' % (tag, name))
        if type(r['n']) is not int or r['n'] != 2:
            fails.append('%s: n must be the integer 2, a run-time record is only ever the second witness' % tag)
        if not isinstance(r['value'], int) or isinstance(r['value'], bool) or r['value'] != H[name][0]:
            fails.append('%s: value %r, header says %s' % (tag, r['value'], hexs(H[name][0])))
        if r['base'] != TREE_BASE:
            fails.append('%s: base %r is not the tree\'s %s' % (tag, r['base'], TREE_BASE))
        if r['stockAP'] != stock_ap:
            fails.append('%s: the run booted stock AP %s, not build-inputs.json stockAP %s' % (tag, r['stockAP'], stock_ap))
        if not isinstance(r['run'], str) or not re.fullmatch(r'E\d+', r['run']):
            fails.append('%s: run must name an emulator read such as E4' % tag)
        ev = r['evidence']
        reads = ev.get('reads') if isinstance(ev, dict) else None
        hashes = [ev.get('result')] + list(reads) if isinstance(reads, list) else []
        if not isinstance(ev, dict) or set(ev) != {'result', 'reads'} or not ev['reads'] or \
                not all(isinstance(h, str) and SHA256_HEX.fullmatch(h) for h in hashes) or len(set(hashes)) != len(hashes):
            fails.append('%s: evidence needs result, the sha256 of the run\'s result file, and reads, the sha256 of its raw '
                         'read files (64 hex digits each, all distinct)' % tag)
        if not isinstance(r['rows'], list) or not r['rows'] or len(set(map(repr, r['rows']))) != len(r['rows']) or \
                not all(isinstance(x, int) and not isinstance(x, bool) and x > 0 for x in r['rows']):
            fails.append('%s: rows must list the result\'s rows that read the value (distinct, at least one)' % tag)
        if not isinstance(r['why'], str) or len(r['why']) < 10:
            fails.append('%s: why must be a sentence' % tag)
    return fails


def free_texts(data):
    """(where, text) for the JSON's free text: the note and every why, the run-time records' included."""
    out = [('stock_layout_witnesses.json note', data.get('note', ''))]
    for i, r in enumerate(data.get('witnesses', [])):
        out.append(('stock_layout_witnesses.json record %d (%s) why' % (i, r.get('constant')), r.get('why', '')))
    for i, r in enumerate(data.get('runtime', []) if isinstance(data.get('runtime'), list) else []):
        if isinstance(r, dict):
            out.append(('stock_layout_witnesses.json run-time record %d (%s) why' % (i, r.get('constant')), r.get('why', '')))
    return [(w, t) for w, t in out if isinstance(t, str)]


def check_vendor_text(raw, texts):
    """Refuse any text that contains a whole NUL-delimited AP image string of VENDOR_MIN bytes or more,
    other than the three LVGL names and a plain short word. Prints only the hash and length of what it finds."""
    allowed = {n.encode() for n in LVGL_NAMES}
    by_prefix = {}
    for m in re.finditer(b'(?<=\\x00)[^\\x00]{%d,}(?=\\x00)' % VENDOR_MIN, raw):
        s = m.group(0)
        if s in allowed or (len(s) < PLAIN_WORD_MAX and re.fullmatch(b'[A-Za-z]+', s)):
            continue
        by_prefix.setdefault(s[:VENDOR_MIN], set()).add(s)
    fails = []
    for where, text in texts:
        t = text.encode()
        for i in range(len(t) - VENDOR_MIN + 1):
            for s in by_prefix.get(t[i:i + VENDOR_MIN], ()):
                if t.startswith(s, i):
                    fails.append('%s holds an AP image string (sha256=%s,len=%d); vendor text may appear only as sha256 and length' % (
                        where, hashlib.sha256(s).hexdigest(), len(s)))
    return fails


# ---------------------------------------------------------------------------------------------------------------
# Item 5 (C.8).
# ---------------------------------------------------------------------------------------------------------------

def before_image(before, address):
    raw = bytes.fromhex(before)
    img = Image(bytes(address - FLASH) + raw + bytes(4))
    return img, len(raw)


SHIM_POOL_ROWS = {0: 'file_callback_struct', 3: 'stream_register_target'}   # register -> active table value row


def shim_pool_words(img, a, used=None):
    """{0: word, 3: word}: the literal words that the edit's stock ldr r0 (at +2) and ldr r3 (at +4) read."""
    out = {}
    for off, rt in ((2, 0), (4, 3)):
        d = decode(img, a + off, 'ldr-lit', used)
        if d is None or d.regs != {'rt': rt}:
            raise Fail('edit stream_register_shim: the stock instruction at +%d is not ldr r%d,[pc,#n]' % (off, rt))
        out[rt] = img.word(d.field)
    return out


def shim_body(text):
    m = re.search(r'^stream_register_shim:\n(.*?)^\.ltorg', text, re.M | re.S)
    if not m:
        raise Fail('trampolines.S has no stream_register_shim body ending at .ltorg')
    return [l.strip() for l in m.group(1).splitlines() if l.strip()]


def check_shim_literals(text, pool, values, end):
    """Failures: the shim's hex literal loads against stock's pool words and the table rows of the same roles."""
    fails = []
    try:
        body = shim_body(text)
    except Fail as e:
        return [str(e)]
    for rt, row in sorted(SHIM_POOL_ROWS.items()):
        lits = [int(m.group(1), 16) for l in body for m in [re.fullmatch(r'ldr r%d,=(0x[0-9a-fA-F]+)' % rt, l)] if m]
        if len(lits) != 1:
            fails.append('stream_register_shim has %d hex literal loads into r%d, need 1' % (len(lits), rt))
        elif lits[0] != pool[rt]:
            fails.append('stream_register_shim loads %s into r%d; stock\'s instruction in that role reads %s' % (
                hexs(lits[0]), rt, hexs(pool[rt])))
        if values.get(row) != pool[rt]:
            fails.append('table value %s is %s; stock\'s ldr r%d reads %s' % (row, hexs(values.get(row, 0)), rt, hexs(pool[rt])))
    if not RAM_WINDOW[0] <= pool[0] < RAM_WINDOW[1]:
        fails.append('stock\'s ldr r0 word %s is not in the RAM window' % hexs(pool[0]))
    if not pool[3] & 1 or not FLASH <= pool[3] & ~1 < end:
        fails.append('stock\'s ldr r3 word %s is not a Thumb code pointer into the AP image' % hexs(pool[3]))
    if 'str r3,[r0]' not in body or 'str r3,[r0,#TIO_STOCK_FILE_CB_RECEIVE]' not in body:
        fails.append('stream_register_shim does not store r3 at [r0] and at [r0,#TIO_STOCK_FILE_CB_RECEIVE]')
    return fails


def mutated_shims(text, pool):
    """(what, text) variants the pool-word witness must refuse: each literal plus one, and the two literals swapped."""
    a, b = 'ldr r0,=0x%x' % pool[0], 'ldr r3,=0x%x' % pool[3]
    out = [('the r0 literal plus one', text.replace(a, 'ldr r0,=0x%x' % (pool[0] + 1), 1)),
           ('the r3 literal plus one', text.replace(b, 'ldr r3,=0x%x' % (pool[3] + 1), 1)),
           ('the two literals swapped', text.replace(a, '@A@', 1).replace(b, 'ldr r3,=0x%x' % pool[0], 1)
            .replace('@A@', 'ldr r0,=0x%x' % pool[3], 1))]
    if any(t == text for _, t in out):
        raise Fail('stream_register_shim: a self-check mutation did not change the shim text')
    return out


def check_item5(spec, world, H, data, used):
    fails = []
    edits = spec['edits']

    def one(pred, what):
        m = [e for e in edits if pred(e)]
        if len(m) != 1:
            raise Fail('%s: %d edits, need exactly 1' % (what, len(m)))
        e = m[0]
        a = int(e['address'], 16)
        if world.img.raw(a, len(bytes.fromhex(e['before']))) != bytes.fromhex(e['before']):
            raise Fail('%s: before bytes differ from the stock image' % what)
        return e, a

    try:
        e, a = one(lambda e: e.get('target') == 'port_allocate_menu', 'edit port_allocate_menu')
        img, n = before_image(e['before'], a)
        d = decode(img, a, 'mov.w-imm', used)
        b = decode(img, a + 4, 'bl', used)
        if n != 8 or d is None or d.regs['rd'] != 0 or b is None or b.field & ~1 != world.resolve('link:port_stock_new'):
            raise Fail('edit port_allocate_menu: before is not mov.w r0,#imm then bl port_stock_new')
        if d.field != H['TIO_STOCK_MENU_BYTES'][0]:
            raise Fail('edit port_allocate_menu: before allocates %s bytes, TIO_STOCK_MENU_BYTES is %s' % (hexs(d.field), hexs(H['TIO_STOCK_MENU_BYTES'][0])))
        if a != world.resolve('link:nav_ensure_menu') + 0x38:
            raise Fail('edit port_allocate_menu: address is not link:nav_ensure_menu+0x38')
    except Fail as x:
        fails.append(str(x))
    # 1.0.6.11's one target-less edit, the carousel item count, has no 1.0.7.22 counterpart in build-inputs.json, so no
    # edit may be target-less. The count the 1.0.7.22 menu constructor gives its motion state is a header value with
    # its own witnesses (TIO_STOCK_MENU_CTOR_COUNT).
    empty = [e for e in edits if not e.get('target')]
    if empty:
        fails.append('edits with an empty target: %d, need none' % len(empty))
    try:
        e, a = one(lambda e: e.get('target') == 'stream_register_shim', 'edit stream_register_shim')
        img, n = before_image(e['before'], a)
        want = [('movs-imm8', {'rd': 4}, 0), ('ldr-lit', {'rt': 0}, None), ('ldr-lit', {'rt': 3}, None),
                ('str-imm5', {'rt': 4, 'rn': 0}, H['TIO_STOCK_FILE_CB_RECEIVE'][0]), ('str-imm5', {'rt': 3, 'rn': 0}, 0)]
        x = a
        for shape, regs, field in want:
            d = decode(img, x, shape, used)
            if d is None or d.regs != regs or (field is not None and d.field != field):
                raise Fail('edit stream_register_shim: before%s is not the expected %s' % (signed(x - a), shape))
            x += d.n
        if x - a != n:
            raise Fail('edit stream_register_shim: before has %d bytes, not the five instructions' % n)
        # The two literal-pool words stock's own ldr r0 and ldr r3 read (in the real image) must be the two hex literals
        # the shim loads into r0 and r3 for the same stores, and the table's values for those roles. A plain build does
        # not compare these words (only rebase_apply --check --stock does), so this witness stands on its own.
        pool = shim_pool_words(world.img, a, used)
        shim = (FW/'trampolines.S').read_text()
        fails += check_shim_literals(shim, pool, world.values, world.img.end)
        for what, text in mutated_shims(shim, pool):
            if not check_shim_literals(text, pool, world.values, world.img.end):
                fails.append('edit stream_register_shim: the pool-word witness still passes with %s' % what)
    except Fail as x:
        fails.append(str(x))
    ids = data.get('moduleMessageIds', [])
    if not ids:
        fails.append('stock_layout_witnesses.json lists no module message ids')
    for row in ids:
        path = FW/'src'/row['source']
        text = path.read_text() if path.is_file() else ''
        name = re.escape(row['name'])
        hits = re.findall(r'^#define %s (0x[0-9a-fA-F]+)[uU]?\s*$' % name, text, re.M) + \
            re.findall(r'(?<![\w])%s\s*=\s*(0x[0-9a-fA-F]+)[uU]?(?![\w])' % name, text)
        if len(hits) != 1:
            fails.append('module message id %s: %d definitions in src/%s, need exactly 1' % (row['name'], len(hits), row['source']))
        elif int(hits[0], 16) <= H['TIO_STOCK_MESSAGE_ID_MAX'][0]:
            fails.append('module message id %s is %s, not above TIO_STOCK_MESSAGE_ID_MAX %d' % (row['name'], hits[0], H['TIO_STOCK_MESSAGE_ID_MAX'][0]))
    return fails, len(ids)


# ---------------------------------------------------------------------------------------------------------------
# The file-receive callback object of src/image-upload-test/native_file_bridge.h (TIONativeFile), witnessed in the
# stock function that builds it: it zeroes a stack object at sp+FILE_OBJECT_BASE, fills each field from the file
# receiver's state (the complete byte from its own argument) and passes the object to every registered slot's
# callback. The builder is the target of the BL a fixed distance after the one load of one receiver log string.
# Each field's store (or address computation) is decoded, its immediate minus FILE_OBJECT_BASE must equal the
# header's offsetof, and each comparison must fail with the header value plus one and with the image bit changed.
# ---------------------------------------------------------------------------------------------------------------

FILE_BUILDER_STRING = 'sha256=4e0b5c3f7e1ab6135d74e8473ed97f3549959609d38488aa88e07e88ebc64a2d,len=71'
FILE_BUILDER_CALL = 0x10c        # the BL to the builder, from the string's one load
FILE_OBJECT_BASE = 4             # the object starts at sp+4 in the builder's frame
# (field, offset from the builder entry, shape, registers, immediate minus this = the header value)
FILE_OBJECT_FIELDS = (
    ('object start (memset)', 0x10, 'adds-imm3', {'rd': 0, 'rn': 7}, 'base', 0),
    ('object start (passed to the slots)', 0x5e, 'adds-imm3', {'rd': 0, 'rn': 7}, 'base', 0),
    ('object bytes (memset size)', 0x0a, 'mov.w-imm', {'rd': 2}, 'object', 0),
    ('data', 0x1e, 'str-imm5', {'rt': 3, 'rn': 7}, 'data', FILE_OBJECT_BASE),
    ('declared', 0x28, 'str-imm5', {'rt': 3, 'rn': 7}, 'declared', FILE_OBJECT_BASE),
    ('filename', 0x3a, 'add.w-imm', {'rd': 0, 'rn': 7}, 'filename', FILE_OBJECT_BASE),
    ('filename bytes (memcpy size)', 0x24, 'mov.w-imm', {'rd': 2}, 'filename_bytes', 0),
    ('uuid', 0x3e, 'add.w-imm', {'rd': 5, 'rn': 7}, 'uuid', FILE_OBJECT_BASE),
    ('route', 0x32, 'strb.w-imm12', {'rt': 3, 'rn': 7}, 'route', FILE_OBJECT_BASE),
    ('complete', 0x1a, 'strb.w-imm12', {'rt': 5, 'rn': 7}, 'complete', FILE_OBJECT_BASE),
    ('received', 0x42, 'str.w-imm12', {'rt': 3, 'rn': 7}, 'received', FILE_OBJECT_BASE),
)
# The uuid copy: three ldm r4!,{r0-r3} / stm r5!,{r0-r3} pairs, then ldm.w r4 / stm.w r5 of the same four registers.
FILE_UUID_COPY = (0x4a, (0xcc0f, 0xc50f) * 3 + (0xe894, 0x000f, 0xe885, 0x000f), 64)
FILE_PROBE = (('data', 'offsetof(TIONativeFile,data)'), ('declared', 'offsetof(TIONativeFile,declared)'),
              ('filename', 'offsetof(TIONativeFile,filename)'), ('filename_bytes', 'sizeof(((TIONativeFile*)0)->filename)'),
              ('uuid', 'offsetof(TIONativeFile,uuid)'), ('uuid_bytes', 'sizeof(((TIONativeFile*)0)->uuid)'),
              ('route', 'offsetof(TIONativeFile,route)'), ('complete', 'offsetof(TIONativeFile,complete)'),
              ('received', 'offsetof(TIONativeFile,received)'), ('size', 'sizeof(TIONativeFile)'))


def file_header_values(flags):
    """{key: value} of TIONativeFile's layout on the 32-bit target, read from clang's own assembly output."""
    text = '#include "native_file_bridge.h"\nconst unsigned tio_probe[] = {%s};\n' % ', '.join(e for _, e in FILE_PROBE)
    rc, out, err = clang(['--target=arm-none-eabi', '-mthumb', '-S', '-o', '-', '-I', str(FW/'src'/'image-upload-test')] + flags, text)
    if rc:
        raise Fail('clang on the native_file_bridge.h probe failed: %s' % err.strip().splitlines()[0])
    m = re.search(r'^tio_probe:\n((?:\s*\.long\s+\d+.*\n)+)', out, re.M)
    got = [int(x) for x in re.findall(r'\.long\s+(\d+)', m.group(1))] if m else []
    if len(got) != len(FILE_PROBE):
        raise Fail('the native_file_bridge.h probe gave %d values, need %d' % (len(got), len(FILE_PROBE)))
    return dict(zip((k for k, _ in FILE_PROBE), got))


def file_object_compare(img, entry, hv, field, used=None):
    """Failures of one FILE_OBJECT_FIELDS entry against the header values hv."""
    name, at, shape, regs, key, adjust = field
    d = decode(img, entry + at, shape, used)
    if d is None or d.regs != regs:
        return ['file object %s: builder+0x%x is not %s %s' % (name, at, shape, regs)]
    want = {'base': FILE_OBJECT_BASE}.get(key, hv.get(key))
    got = d.field - adjust
    if key == 'object':
        return [] if hv['size'] <= got else ['file object: TIONativeFile is %s bytes, stock\'s object %s' % (hexs(hv['size']), hexs(got))]
    return [] if got == want else ['file object %s: stock gives %s, native_file_bridge.h says %s' % (name, hexs(got), hexs(want))]


def check_file_object(world, flags, used):
    """(failures, mutations refused) for native_file_bridge.h's TIONativeFile against the stock builder."""
    img, fails, refused = world.img, [], 0
    try:
        hv = file_header_values(flags)
        loads = world.loads(world.string_runtime(FILE_BUILDER_STRING))
        if len(loads) != 1:
            raise Fail('file object: the builder\'s locator string has %d loads, need 1' % len(loads))
        if not any(decode(img, loads[0], sh, used) for sh in LOAD_SHAPES):
            raise Fail('file object: the locator string\'s one load is not a 16-bit literal load')
        bl = decode(img, loads[0] + FILE_BUILDER_CALL, 'bl', used)
        if bl is None:
            raise Fail('file object: no BL at the locator string\'s load +0x%x' % FILE_BUILDER_CALL)
        entry = bl.field & ~1
        identity(img, entry, used)
        reached = walk(img, entry)
    except Fail as e:
        return [str(e)], 0
    for field in FILE_OBJECT_FIELDS:
        if entry + field[1] not in reached:
            fails.append('file object %s: builder+0x%x is not reached from the builder entry' % (field[0], field[1]))
            continue
        fails += file_object_compare(img, entry, hv, field, used)
    at, words, n = FILE_UUID_COPY
    if [img.hw(entry + at + 2 * k) for k in range(len(words))] != list(words) or hv['uuid_bytes'] != n:
        fails.append('file object uuid: stock copies %d bytes with four ldm/stm pairs, native_file_bridge.h has %d' % (n, hv['uuid_bytes']))
    if fails:
        return fails, 0
    # Self-check: each comparison must fail with the header value plus one and with the immediate's low bit flipped.
    for field in FILE_OBJECT_FIELDS:
        key = field[4]
        if key not in ('base', 'object'):
            if not file_object_compare(img, entry, dict(hv, **{key: hv[key] + 1}), field):
                fails.append('file object %s: still passes with the header value plus one' % field[0])
            else:
                refused += 1
        if key == 'object':
            continue                  # an upper bound, not an equality: checked below with a header that is too large
        k, bit = ENC[field[2]]['low']
        o = entry + field[1] + 2 * k - FLASH + (bit >> 3)
        old = img.b[o]
        img.b[o] = old ^ (1 << (bit & 7))
        try:
            if not file_object_compare(img, entry, hv, field):
                fails.append('file object %s: still passes with its immediate changed in the image' % field[0])
            else:
                refused += 1
        finally:
            img.b[o] = old
    big = decode(img, entry + FILE_OBJECT_FIELDS[2][1], 'mov.w-imm').field + 1
    if not file_object_compare(img, entry, dict(hv, size=big), FILE_OBJECT_FIELDS[2]):
        fails.append('file object: the size check still passes with a header larger than stock\'s object')
    else:
        refused += 1
    return fails, refused


# ---------------------------------------------------------------------------------------------------------------
# render_idle.c's named stock addresses.
# ---------------------------------------------------------------------------------------------------------------

RENDER_IDLE = FW/'src'/'image-upload-test'/'render_idle.c'
IDLE_TABLE_ROWS = {'IDLE_LVGL_GLOBAL': 'display_unit', 'IDLE_DISPATCH_GPU': 'render_dispatch_gpu',
                   'IDLE_DISPATCH_SW': 'render_dispatch_sw'}
IDLE_DISPATCH = ('IDLE_DISPATCH_GPU', 'IDLE_DISPATCH_SW')
IDLE_RAM = ('IDLE_RAM_START', 'IDLE_RAM_END')
IDLE_STORE_WINDOW = 3     # instructions after the literal load that may hold the dispatch store
IDLE_SUB_WINDOW = 4       # instructions after the two literal loads that may hold the end-minus-start subtraction


def idle_values():
    """render_idle.c's IDLE_* defines; each must be one integer literal on its own #define line."""
    vals = {}
    for m in re.finditer(r'^#define\s+(IDLE_\w+)\s+(\S+)\s*$', RENDER_IDLE.read_text(), re.M):
        if m.group(1) in vals:
            raise Fail('render_idle.c defines %s twice' % m.group(1))
        vals[m.group(1)] = int(m.group(2), 0)
    want = set(IDLE_TABLE_ROWS) | set(IDLE_RAM)
    if set(vals) != want:
        raise Fail('render_idle.c IDLE_* defines are %s, need %s' % (sorted(vals), sorted(want)))
    return vals


def literal_loads(img, w):
    """(address, rt) of every 16-bit ldr rt,[pc,#n] that reads the aligned word at w."""
    out = []
    for a in range(max(FLASH, w - 1020), w, 2):
        h = img.hw(a)
        if 0x4800 <= h <= 0x4fff and ((a + 4) & ~3) + (h & 0xff) * 4 == w:
            out.append((a, h >> 8 & 7))
    return out


def pool_words(img, v):
    return [FLASH + o for o in range(0, len(img.b) - 3, 4) if struct.unpack_from('<I', img.b, o)[0] == v]


def idle_compare(img, vals, values, data_dst, H):
    """Failures for render_idle.c's values `vals` against the table, the image and the .data copy descriptor."""
    fails = []
    for name, row in sorted(IDLE_TABLE_ROWS.items()):
        if values.get(row) != vals[name]:
            fails.append('render_idle.c %s is %s, the active table\'s %s is %s' % (name, hexs(vals[name]), row,
                                                                                 hexs(values[row]) if row in values else 'missing'))
    # Each dispatch value is one pool word in the image, loaded and stored at the draw unit's dispatch offset.
    for name in IDLE_DISPATCH:
        words = pool_words(img, vals[name])
        ok = len(words) == 1 and any(
            any((h & 0xf800) == 0x6000 and (h & 7) == rt and (h >> 6 & 31) * 4 == H['TIO_STOCK_DRAW_UNIT_DISPATCH'][0]
                for h in (img.hw(a + 2 * k) for k in range(1, IDLE_STORE_WINDOW + 1)))
            for a, rt in literal_loads(img, words[0]))
        if not ok:
            fails.append('render_idle.c %s: not one pool word that stock loads and stores at the draw unit\'s dispatch '
                         'offset (%d copies)' % (name, len(words)))
    # The RAM start is the .data copy destination; the RAM end is the one pool word that stock's heap-region function
    # loads next to the heap start and subtracts it from (size = end - start).
    if vals['IDLE_RAM_START'] != data_dst:
        fails.append('render_idle.c IDLE_RAM_START is %s, the .data copy destination is %s' % (hexs(vals['IDLE_RAM_START']), hexs(data_dst)))
    words = pool_words(img, vals['IDLE_RAM_END'])
    loads = literal_loads(img, words[0]) if len(words) == 1 else []
    found = False
    for a, re_ in loads:
        for b in (a - 2, a + 2):
            h = img.hw(b)
            if not 0x4800 <= h <= 0x4fff:
                continue
            rs, start = h >> 8 & 7, img.word(((b + 4) & ~3) + (h & 0xff) * 4)
            sub = 0x1800 | 1 << 9 | rs << 6 | re_ << 3 | re_       # subs rE,rE,rS
            last = max(a, b)
            if data_dst <= start < vals['IDLE_RAM_END'] and any(img.hw(last + 2 * k) == sub for k in range(1, IDLE_SUB_WINDOW + 1)):
                found = True
    if not found:
        fails.append('render_idle.c IDLE_RAM_END: not the one pool word that stock loads beside a RAM start and subtracts '
                     'that start from (%d copies, %d loads)' % (len(words), len(loads)))
    return fails


def check_render_idle(world, raw, H):
    """(failures, mutations refused) for render_idle.c's named stock addresses."""
    try:
        vals = idle_values()
    except Fail as e:
        return [str(e)], 0
    data_dst = rebase_apply.data_copy(raw)[2]
    fails = idle_compare(world.img, vals, world.values, data_dst, H)
    if fails:
        return fails, 0
    refused = 0
    for name in sorted(vals):
        if idle_compare(world.img, dict(vals, **{name: vals[name] + 1}), world.values, data_dst, H):
            refused += 1
        else:
            fails.append('render_idle.c %s: still passes plus one' % name)
    return fails, refused


# ---------------------------------------------------------------------------------------------------------------
# Optional: assemble each witness's instruction with the pinned clang and compare bytes.
# ---------------------------------------------------------------------------------------------------------------

def asm_text(d, img):
    r, f, s = d.regs, d.field, d.shape
    R = lambda k: 'r%d' % r[k]
    mem = lambda: '[%s, #%d]' % (R('rn'), f)
    if s in ('movs-imm8', 'adds-imm8', 'subs-imm8', 'cmp-imm8'):
        return '%s %s, #%d' % (s.split('-')[0], R('rd' if 'rd' in r else 'rn' if 'rn' in r else 'rdn'), f)
    if s in ('adds-imm3', 'subs-imm3'):
        return '%s %s, %s, #%d' % (s.split('-')[0], R('rd'), R('rn'), f)
    if s == 'mov-reg':
        return 'mov %s, %s' % (R('rd'), R('rm'))
    if s in ('mov.w-imm', 'cmp.w-imm'):
        return '%s %s, #%d' % (s.split('-')[0], R('rd' if 'rd' in r else 'rn'), f)
    if s == 'add.w-imm':
        return 'add.w %s, %s, #%d' % (R('rd'), R('rn'), f)
    if s == 'add.w-lsl':
        return 'add.w %s, %s, %s, lsl #%d' % (R('rd'), R('rn'), R('rm'), f.bit_length() - 1)
    if s.endswith('-imm5'):
        return '%s.n %s, %s' % (s.split('-')[0], R('rt'), mem())
    if s.endswith('-imm12'):
        return '%s %s, %s' % (s.split('-')[0], R('rt'), mem())
    if s == 'strd-imm8':
        return 'strd %s, %s, %s' % (R('rt'), R('rt2'), mem())
    if s == 'ldr.w-reg':
        return 'ldr.w %s, [%s, %s, lsl #%d]' % (R('rt'), R('rn'), R('rm'), f.bit_length() - 1)
    if s in ('vldr-s', 'vstr-s'):
        return '%s s%d, %s' % (s[:4], r['sd'], mem())
    if s == 'tbh':
        return 'tbh [pc, %s, lsl #1]' % R('rm')
    return None


def llvm_check(records, world, llvm):
    lines, expect = [], []
    for rec, d in records:
        t = asm_text(d, world.img)
        if t is None:
            continue
        lines.append(t)
        expect.append((rec, world.img.raw(d.a, d.n)))
    src = '.syntax unified\n.thumb\n.text\n' + ''.join(l + '\n' for l in lines)
    with tempfile.TemporaryDirectory() as tmp:
        s, o, b = Path(tmp)/'w.S', Path(tmp)/'w.o', Path(tmp)/'w.bin'
        s.write_text(src)
        r = subprocess.run([str(llvm/'clang'), '--target=arm-none-eabi', '-mcpu=cortex-m33', '-mthumb', '-mfloat-abi=hard', '-mfpu=fpv5-sp-d16', '-c', str(s), '-o', str(o)], capture_output=True, text=True)
        if r.returncode:
            raise Fail('--llvm-bin: assembling the witness texts failed: %s' % r.stderr.strip().splitlines()[0])
        r = subprocess.run([str(llvm/'llvm-objcopy'), '-O', 'binary', '-j', '.text', str(o), str(b)], capture_output=True, text=True)
        if r.returncode:
            raise Fail('--llvm-bin: llvm-objcopy failed: %s' % r.stderr.strip())
        out = b.read_bytes()
    pos, fails = 0, []
    for (rec, raw), text in zip(expect, lines):
        got = out[pos:pos + len(raw)]
        if got != raw:
            fails.append('%s: clang assembles %r to %s, the image has %s' % (label(rec), text, got.hex(), raw.hex()))
        pos += len(raw)
    if pos != len(out):
        fails.append('--llvm-bin: assembled %d bytes, expected %d' % (len(out), pos))
    return fails, len(lines)


# ---------------------------------------------------------------------------------------------------------------
# Main.
# ---------------------------------------------------------------------------------------------------------------

def shared_instructions(placed):
    """Failures for an instruction that records of two different constants name. placed: (record label, constant,
    witness number, instruction address) of each decoded static record."""
    at = {}
    for text, name, n, a in placed:
        at.setdefault(a, []).append((text, name, n))
    fails, used = [], set()
    allowed = {frozenset(x) for x in SHARED_INSTRUCTIONS}
    for a, recs in sorted(at.items()):
        if len({name for _t, name, _n in recs}) < 2:
            continue
        key = frozenset('%s#%d' % (name, n) for _t, name, n in recs)
        if key in allowed:
            used.add(key)
            continue
        fails.append('the instruction at %#x witnesses %s: one instruction may witness one constant' % (
            a, ' and '.join(t for t, _name, _n in recs)))
    for key in sorted(allowed - used, key=sorted):
        fails.append('SHARED_INSTRUCTIONS lists %s, which share no instruction; drop it' % ' and '.join(sorted(key)))
    return fails


def fail_out(lines):
    for l in dict.fromkeys(lines):
        print(PREFIX + l)
    raise SystemExit(1)


def main(argv):
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('--stock', type=Path, required=True)
    p.add_argument('--llvm-bin', type=Path)
    args = p.parse_args(argv)

    # 1. The image pin.
    spec = json.loads((FW/'build-inputs.json').read_text())
    with zipfile.ZipFile(args.stock) as z:
        raw = z.read('nuttx_ap.bin')
    sha = hashlib.sha256(raw).hexdigest()
    if sha != spec['stockAP']:
        fail_out(['stock AP sha256 %s is not build-inputs.json stockAP %s' % (sha, spec['stockAP'])])
    if spec.get('stockBase') != TREE_BASE:
        fail_out(['build-inputs.json stockBase is %r; this test proves the %s layout only' % (spec.get('stockBase'), TREE_BASE)])

    # 2. The header: base refusal, define lines, no long hex token; then its values.
    build = load_module(FW/'build.py', 'stock_layout_build')
    host_layout = load_module(FW/'tests'/'host_layout.py', 'stock_layout_host_layout')
    fails, refused = check_header(build, host_layout.flags())
    try:
        H = header_values(host_layout.flags())
    except Fail as e:
        fails.append(str(e))
    if fails:
        fail_out(fails)
    # Every macro the header defines (other than its guard) must be one that needs witnesses, so a name outside the
    # TIO_STOCK_ prefix, or a function-like macro, cannot carry a stock value unproven.
    for i, line in enumerate(HEADER.read_text().splitlines(), 1):
        m = re.match(r'\s*#\s*define\s+(\w+)', line)
        if m and m.group(1) != GUARD_MACRO and m.group(1) not in H:
            fails.append('stock_layout.h line %d defines %s, which is not a witnessed header macro (%s)' % (
                i, m.group(1), ' or '.join(('TIO_STOCK_*',) + LEGACY_NAMES)))
    derived = sorted(n for n in H if H[n][1])
    for n in derived:
        if DERIVED_CONSTANT is None or (n, tuple(H[n][1])) != DERIVED_CONSTANT:
            fails.append('derived header macro %s = %s is not allowed: the %s layout has no derived constant' % (
                n, ' + '.join(H[n][1]), TREE_BASE))
    if DERIVED_CONSTANT is not None and DERIVED_CONSTANT[0] not in derived:
        fails.append('header macro %s is not the sum %s' % (DERIVED_CONSTANT[0], ' + '.join(DERIVED_CONSTANT[1])))
    if fails:
        fail_out(fails)

    # 3. The JSON, and no vendor text in it or in the header.
    data = json.loads(WITNESSES.read_text())
    fails, _ = check_json(data)
    fails += check_vendor_text(raw, free_texts(data) +
                               [('stock_layout.h line %d' % i, l) for i, l in enumerate(HEADER.read_text().splitlines(), 1)])
    if fails:
        fail_out(fails)
    recs = data['witnesses']
    by_const = {}
    for r in recs:
        by_const.setdefault(r['constant'], []).append(r)
    # The run-time records: each the second witness of a value RUNTIME_CONSTANTS names that has a static one
    # (check_runtime), counted with them. A record for any other value is not counted, so that value still needs two
    # static witnesses; and each name in RUNTIME_CONSTANTS must have its record.
    static = {k: list(v) for k, v in by_const.items()}
    runtime = data['runtime']
    fails += check_runtime(runtime, H, spec['stockAP'], static)
    for r in runtime if isinstance(runtime, list) else []:
        if isinstance(r, dict) and r.get('constant') in H and r.get('constant') in RUNTIME_CONSTANTS and 'n' in r:
            by_const.setdefault(r['constant'], []).append(r)
    for name in RUNTIME_CONSTANTS:
        if not any(isinstance(r, dict) and r.get('constant') == name for r in (runtime if isinstance(runtime, list) else [])):
            fails.append('RUNTIME_CONSTANTS names %s, which has no run-time record; drop the name' % name)
    for name in sorted(set(H) | set(by_const)):
        have = len(by_const.get(name, []))
        if name not in H:
            fails.append('witness records name %s, which is not a header macro' % name)
            continue
        need = 1 if H[name][1] else 2
        if have != need:
            fails.append('header macro %s has %d witnesses, need %d' % (name, have, need))
        elif sorted(r['n'] for r in by_const[name]) != list(range(1, need + 1)):
            fails.append('header macro %s: witness numbers are %s' % (name, sorted(r['n'] for r in by_const[name])))
        for part in H[name][1] or []:
            if H[part][1]:
                fails.append('derived header macro %s names %s, which is itself derived' % (name, part))
    nctx = sum(len(r.get('context', [])) for r in recs)
    if nctx != CONTEXT_ENTRIES:
        fails.append('stock_layout_witnesses.json has %d context entries, pinned %d' % (nctx, CONTEXT_ENTRIES))
    if fails:
        fail_out(fails)

    img = Image(raw)
    table = active_table(spec)
    world = World(img, read_link(), spec['edits'], table, data['loads'])
    world.header = H
    used = set()

    # Resolve every pinned total in one scan, so the scan runs once.
    try:
        wanted = [world.lit_value(k) for k in data['loads']['lit']] + [world.string_runtime(k) for k in data['loads']['str']]
    except Fail as e:
        fail_out([str(e)])
    world.scan_loads(wanted)

    # 4 and 5. Each witness, then the function rule.
    decoded, idents = [], {}
    for r in recs:
        try:
            d = check_witness(r, world, img, H[r['constant']][0], used)
            ident = check_function(r, world, img, used)
            check_highest(r, H[r['constant']][0])
            decoded.append((r, d))
            idents.setdefault(r['constant'], []).append((r, ident))
        except Fail as e:
            fails.append(str(e))
    same_pairs = 0
    for name, items in sorted(idents.items()):
        if H[name][1] or len(items) != 2:
            continue
        (r1, i1), (r2, i2) = items
        named = all(r.get('exception') == SAME_FUNCTION_EXCEPTION[1] for r in (r1, r2)) and name == SAME_FUNCTION_EXCEPTION[0]
        if i1 == i2 and not named:
            fe = r1.get('function', {'where': r1['where'], 'at': 0})
            ident_off = i1 - world.resolve(fe['where'])
            fails.append('%s: both witnesses are in the function whose prologue is at %s%s; need two functions' % (name, fe['where'], signed(ident_off)))
        elif i1 != i2 and named:
            fails.append('%s: named same-function exception, but the witnesses are in two functions; drop the exception' % name)
        elif named:
            same_pairs += 1
        elif any('exception' in r for r in (r1, r2)):
            fails.append('%s: an exception must be on both witnesses' % name)
    # One instruction witnesses one constant (SHARED_INSTRUCTIONS).
    placed = [(label(r), r['constant'], r['n'], d.a) for r, d in decoded]
    fails += shared_instructions(placed)

    # 6. The pinned load totals.
    for kind in ('lit', 'str'):
        for key, pin in sorted(data['loads'][kind].items()):
            try:
                value = world.lit_value(key) if kind == 'lit' else world.string_runtime(key)
                got = len(world.loads(value))
                if got != pin:
                    fails.append('%s:%s: %d loads, pinned %d' % (kind, key, got, pin))
            except Fail as e:
                fails.append(str(e))
            if not any(inner.startswith('%s:%s#' % (kind, key)) for r in recs
                       for loc in [r['where'], r.get('function', {}).get('where', '')] + [c.get('where', '') for c in r.get('context', [])] + [c.get('target', '') for c in r.get('context', [])]
                       for inner in locators_in(loc) if loc):
                fails.append('%s:%s: pinned but used by no locator' % (kind, key))

    # 7. The table cross-checks.
    v = world.values
    for row, name in (('native_light_current', 'TIO_STOCK_LVGL_MEM_USED'), ('native_light_peak', 'TIO_STOCK_LVGL_MEM_PEAK')):
        if row not in v or 'display_unit' not in v or v[row] != v['display_unit'] + H[name][0]:
            fails.append('table row %s is not display_unit + %s' % (row, name))
    cf, ncomment = check_comment_rows(img, world.link, table)
    fails += cf

    # 8. Item 5.
    f5, nids = check_item5(spec, world, H, data, used)
    fails += f5
    ff, nfile = check_file_object(world, host_layout.flags(), used)
    fails += ff
    fi, nidle = check_render_idle(world, raw, H)
    fails += fi

    # Every decoder entry must have matched at least once, and every store recogniser must match its sample.
    unused = sorted(set(ENC) - used)
    if unused:
        fails.append('decoder entries that no witness uses (delete them): %s' % ', '.join(unused))
    for h1, h2, form, rn, end in STORE_SAMPLES:
        st = store_extent(h1, h2)
        if not st or st[:3] != (form, rn, end):
            fails.append('store recogniser %s does not match its sample' % form)
    if {s[2] for s in STORE_SAMPLES} != {f for f, _ in STORE_FORMS}:
        fails.append('store samples do not cover every store recogniser')
    for h1, h2, want in WRITE_SAMPLES:
        got = reg_writes(h1, h2)
        if got != (set(CALL_WRITES) if want == CALL else want):
            fails.append('register-write recogniser: %04x%s gives %s, its sample says %s' % (
                h1, '' if h2 is None else ' %04x' % h2, sorted(got) if got is not None else 'unknown', want if want in (None, CALL) else sorted(want)))

    if args.llvm_bin and not fails:
        lf, _ = llvm_check(decoded, world, args.llvm_bin)
        fails += lf
    if fails:
        fail_out(fails)

    # 9. The mutation self-check. Each run-time record must be refused with the header value plus one and with
    # another stock AP; moved to a value RUNTIME_CONSTANTS does not name (with that value's header value), it must be
    # refused by the allow-list, and with n the float 2.0 by the integer rule.
    rt_refused = 0
    other = next(n for n in sorted(H) if not H[n][1] and n not in RUNTIME_CONSTANTS and static.get(n))
    for r in runtime:
        other_ap = ('1' if r['stockAP'][0] == '0' else '0') + r['stockAP'][1:]
        for what, mutated, want in (('the header value plus one', dict(r, value=r['value'] + 1), ''),
                                    ('another stock AP', dict(r, stockAP=other_ap), ''),
                                    ('its record moved to %s' % other, dict(r, constant=other, value=H[other][0]),
                                     'may not take a run-time witness'),
                                    ('n the float 2.0', dict(r, n=2.0), 'n must be the integer 2')):
            if any(want in line for line in check_runtime([mutated], H, spec['stockAP'], static)):
                rt_refused += 1
            else:
                fails.append('run-time record %s: still passes with %s' % (r['constant'], what))
    # A record moved onto the instruction of another constant's record must be refused by the shared-instruction rule.
    first_rec = placed[0]
    moved_rec = next(p for p in placed if p[1] != first_rec[1])
    moved = [p[:3] + (first_rec[3],) if p is moved_rec else p for p in placed]
    if not any('one instruction may witness one constant' in line for line in shared_instructions(moved)):
        fails.append('%s: still passes when moved onto the instruction of %s' % (moved_rec[0], first_rec[0]))
    refused_count = 0
    for r, d in decoded:
        hv = H[r['constant']][0]
        try:
            check_witness(r, world, img, hv + 1)
            fails.append('%s: still passes with the header value plus one' % label(r))
        except Fail:
            refused_count += 1
        if r['shape'] == 'tbh':
            ent, e = tbh_table(img, d.a)
            o = d.a + 4 + 2 * ent.index(e) - FLASH
            old = img.b[o]
            img.b[o] = (old + 1) & 0xff
        elif ENC[r['shape']]['low'] is None:
            fails.append('%s: shape %s has no immediate field to mutate' % (label(r), r['shape']))
            continue
        else:
            k, bit = ENC[r['shape']]['low']
            o = d.a + 2 * k - FLASH + (bit >> 3)
            old = img.b[o]
            img.b[o] = old ^ (1 << (bit & 7))
        try:
            check_witness(r, world, img, hv)
            fails.append('%s: still passes with its immediate field changed in the image' % label(r))
        except Fail:
            refused_count += 1
        finally:
            img.b[o] = old
    # Every bit of the first live use of each encoding, flipped one at a time. A fixed bit must make the shape fail
    # and the record fail. Any other bit must change the decoded registers or field, or be a declared don't-care bit
    # that changes neither; so a mask that is too loose, or a don't-care mask that hides a field, is refused.
    first = {}
    for r, d in decoded:
        for shape, a in uses_of(r, world, img):
            first.setdefault(shape, (r, a))
    for shape in sorted(ENC):
        if shape not in first:
            fails.append('encoding %s: no witness use to mutate' % shape)
            continue
        r, a = first[shape]
        e = ENC[shape]
        ref = decode(img, a, shape)
        dontcare = e.get('dontcare', (0,) * len(e['fixed']))
        for k in range(e['n'] // 2):
            fixed = e['fixed'][k][0]
            for bit in range(16):
                o = a - FLASH + 2 * k + (bit >> 3)
                old = img.b[o]
                img.b[o] = old ^ (1 << (bit & 7))
                try:
                    got = decode(img, a, shape)
                    same = got is not None and got.regs == ref.regs and got.field == ref.field
                    if fixed >> bit & 1:
                        if got is not None:
                            fails.append('encoding %s: still matches with fixed bit %d of halfword %d flipped' % (shape, bit, k))
                            continue
                        try:
                            check_witness(r, world, img, H[r['constant']][0])
                            check_function(r, world, img)
                            fails.append('encoding %s: %s still passes with fixed bit %d of halfword %d flipped' % (shape, label(r), bit, k))
                        except Fail:
                            pass
                    elif dontcare[k] >> bit & 1:
                        if not same:
                            fails.append('encoding %s: declared don\'t-care bit %d of halfword %d changes the decode' % (shape, bit, k))
                    elif same:
                        fails.append('encoding %s: bit %d of halfword %d is not fixed, not in a field and not declared don\'t-care' % (shape, bit, k))
                finally:
                    img.b[o] = old
    if fails:
        fail_out(fails)

    leaves = [n for n in H if not H[n][1]]
    derived = [n for n in H if H[n][1]]
    bases = [b for b in refused if b != 'no define']
    backed = {r['constant'] for r in runtime}
    two_static = sum(1 for n in leaves if n not in backed and len(static.get(n, [])) == 2)
    one_static = sum(1 for n in leaves if n in backed and len(static.get(n, [])) == 1)
    print('PASS stock layout (%s): %d constants, %d static witnesses (%d constants with two static witnesses, in distinct '
          'functions except %d named same-function pair%s; %d constant%s with one static witness and a run-time second '
          'witness; %d derived constant%s with one direct witness), each on an instruction no other constant\'s witness '
          'names (%d instructions; a record moved onto another constant\'s instruction is refused), bases %s and no define refused, %d mutations '
          'refused, every encoding refuses a changed opcode, the menu allocation and file callback edits agree and no edit '
          'is target-less, the shim\'s two literals are stock\'s pool words (3 mutations refused), native_file_bridge.h\'s file object '
          'matches its stock builder (%d mutations refused), render_idle.c\'s five stock addresses match the table, the image '
          'and the .data copy (%d mutations refused), %d module message ids above %d, %d code-comment table rows are '
          'function entries by their bytes, %d record-field witnesses with the base (loaded from the function\'s first '
          'argument) and the index proven by their dataflow (%d register-write samples); %d run-time second witness%s%s '
          '(%d run-time mutations refused)' % (
              TREE_BASE, len(H), len(recs), two_static, same_pairs, '' if same_pairs == 1 else 's', one_static,
              '' if one_static == 1 else 's', len(derived),
              '' if len(derived) == 1 else 's', len({p[3] for p in placed}), ', '.join(bases), refused_count, nfile, nidle, nids, H['TIO_STOCK_MESSAGE_ID_MAX'][0],
              ncomment, sum(1 for r in recs if is_record(r)), len(WRITE_SAMPLES), len(runtime), '' if len(runtime) == 1 else 'es',
              ''.join(' (%s, emulator read %s)' % (' and '.join(sorted(r['constant'] for r in runtime if r['run'] == run)), run)
                      for run in sorted({r['run'] for r in runtime})), rt_refused))


def uses_of(rec, world, img):
    """(shape, address) of every live decode in one record: the literal loads of its locators, its instruction, its
    context instructions and its function's prologue push."""
    out = []
    locs = [rec['where']] + [c['where'] for c in rec.get('context', []) if 'where' in c]
    for loc in locs:
        for inner in locators_in(loc):
            if inner.split(':', 1)[0] in ('lit', 'str'):
                a = world.resolve(inner)
                for s in LOAD_SHAPES:
                    if decode(img, a, s):
                        out.append((s, a))
    out.append((rec['shape'], world.resolve(rec['where']) + rec['at']))
    for c in rec.get('context', []):
        out.append((c['shape'], world.resolve(c.get('where', rec['where'])) + c['at']))
    if is_record(rec):
        a = world.resolve(rec['where']) + rec['at']
        record_field(rec, world, img, decode(img, a, rec['shape']), uses=out)
    _, entry = function_entry(rec, world)
    ident = identity(img, entry)
    for s in PUSH_SHAPES:
        if decode(img, ident, s):
            out.append((s, ident))
    return out


if __name__ == '__main__':
    main(sys.argv[1:])
