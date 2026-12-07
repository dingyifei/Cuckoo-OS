"""TMG23 (Phase C round 1, S1): the committed tree builds the board with no fault injection. Host only, no device.

TB_INJECT (board-emu-v2/tb_switches.h) is the one board test switch a device tree does not refuse, so the fault-injection
twins differ from the release only by that switch. A repin in the tree itself would accept a nonzero value, so this test
reads what the build compiles: tb_switches.h preprocessed with the tree's own flags (host_layout.py, which force-includes
firmware_profile.h as build.py does) must give TB_INJECT 0, and nothing the build reads may set TB_INJECT (build.py's
flags, build-inputs.json, firmware_profile.h, stock_layout.h, and since round 2 no #define or #undef of TB_INJECT or
TB_INJ in any source or header outside tb_switches.h, checked against the three bypasses round 2 found). The twins are built from scratch copies with -DTB_INJECT=N.

Usage: python3 -I firmware/tests/board_release_switches_test.py
"""
from pathlib import Path
import re, shlex, shutil, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
ROOT = FW.parent
fails = []

flags = subprocess.run([sys.executable, '-I', str(FW / 'tests/host_layout.py'), '--flags'], capture_output=True, text=True,
                       check=True, cwd=ROOT).stdout.split()
with tempfile.TemporaryDirectory(prefix='tb-switches-') as tmp:
    src = Path(tmp) / 'probe.c'
    src.write_text('#include "board-emu-v2/tb_switches.h"\n')
    out = subprocess.run(['cc', '-E', '-dM', *flags, '-I', str(FW / 'src'), str(src)], capture_output=True, text=True, cwd=ROOT)
    if out.returncode:
        fails.append('tb_switches.h does not preprocess with the tree flags: ' + out.stderr.strip()[:400])
    else:
        m = re.search(r'^#define TB_INJECT (\S+)$', out.stdout, re.M)
        if not m or m.group(1) != '0':
            fails.append('TB_INJECT is %s in the tree build, not 0' % (m.group(1) if m else 'undefined'))
        else:
            print('  tb_switches.h with the tree flags: TB_INJECT 0')
# Round 2 R2-C1: a define reached before tb_switches.h (in a .c file before its board.h include, or in any header included
# first) would skip the #ifndef default, and a TB_INJ redefinition after it would change every site. So no source or
# header under firmware/src or firmware/include may #define or #undef TB_INJECT or TB_INJ, except tb_switches.h itself.
INJ_DEF = re.compile(r'^[ \t]*#[ \t]*(define|undef)[ \t]+TB_INJ(ECT)?\b', re.M)
def inj_defs(root):
    found = []
    for base in ('src', 'include'):
        d = root / base
        if not d.is_dir():
            continue
        for path in sorted(d.rglob('*')):
            if not path.is_file() or path.suffix not in ('.c', '.h', '.inc', '.S'):
                continue
            rel = path.relative_to(root).as_posix()
            if rel == 'src/board-emu-v2/tb_switches.h':
                continue
            text = re.sub(r'/\*.*?\*/', lambda m: re.sub(r'[^\n]', ' ', m.group(0)), path.read_text(errors='replace'), flags=re.S)
            found += ['%s:%d' % (rel, text[:m.start()].count('\n') + 1) for m in INJ_DEF.finditer(text)]
    return found
bad = inj_defs(FW)
if bad:
    fails.append('TB_INJECT or TB_INJ defined or undefined outside tb_switches.h: %s' % bad)
else:
    print('  firmware/src and firmware/include: no #define/#undef of TB_INJECT or TB_INJ outside tb_switches.h')
# The scan must catch round 2's three bypasses (each passed the S1 test alone), planted in a scratch copy of firmware/src.
with tempfile.TemporaryDirectory(prefix='tb-inj-mut-') as tmp:
    tmp = Path(tmp)
    plants = (('src/board-emu-v2/tb_live.h', lambda s: '#define TB_INJECT 12\n' + s),
              ('src/board-emu-v2/board.c', lambda s: s.replace('#include "board.h"', '#define TB_INJECT 1\n#include "board.h"', 1)),
              ('src/board-emu-v2/tb_check.h', lambda s: s + '\n#undef TB_INJ\n#define TB_INJ(k) ((k)==13)\n'))
    for rel, plant in plants:
        shutil.copytree(FW / 'src', tmp / rel.split('/')[0], dirs_exist_ok=True)
        target = tmp / rel
        before = target.read_text()
        after = plant(before)
        if after == before:
            fails.append('mutation %s: the plant did not apply' % rel)
            continue
        target.write_text(after)
        if not inj_defs(tmp):
            fails.append('mutation %s: the scan missed it' % rel)
        target.write_text(before)
    print('  the scan catches the three round 2 bypasses (tb_live.h first line, board.c before board.h, a TB_INJ redefinition)')
for rel in ('build.py', 'build-inputs.json', 'src/firmware_profile.h', 'src/stock_layout.h'):
    text = (FW / rel).read_text()
    if 'TB_INJECT' in text:
        fails.append('%s names TB_INJECT: the build must never set it' % rel)
print('  build.py, build-inputs.json, firmware_profile.h, stock_layout.h: no TB_INJECT')
# The default itself: one #ifndef default of 0 in tb_switches.h, and a refusal of anything but 0..13.
sw = (FW / 'src/board-emu-v2/tb_switches.h').read_text()
if not re.search(r'#ifndef TB_INJECT\s*\n#define TB_INJECT 0\s*\n#endif', sw):
    fails.append('tb_switches.h: the default is not "#ifndef TB_INJECT / #define TB_INJECT 0 / #endif"')
if len(re.findall(r'#define TB_INJECT\b', sw)) != 1:
    fails.append('tb_switches.h defines TB_INJECT more than once')
for f in fails:
    print('FAIL ' + f)
if fails:
    sys.exit(1)
print('board_release_switches_test: PASS (the tree builds with TB_INJECT 0; nothing the build reads sets it, and no source or header defines TB_INJECT or TB_INJ outside tb_switches.h)')
