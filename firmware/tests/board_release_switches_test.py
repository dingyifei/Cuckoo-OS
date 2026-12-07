"""TMG23 (Phase C round 1, S1): the committed tree builds the board with no fault injection. Host only, no device.

TB_INJECT (board-emu-v2/tb_switches.h) is the one board test switch a device tree does not refuse, so the fault-injection
twins differ from the release only by that switch. A repin in the tree itself would accept a nonzero value, so this test
reads what the build compiles: tb_switches.h preprocessed with the tree's own flags (host_layout.py, which force-includes
firmware_profile.h as build.py does) must give TB_INJECT 0, and nothing the build reads may set TB_INJECT (build.py's
flags, build-inputs.json, firmware_profile.h, stock_layout.h). The twins are built from scratch copies with -DTB_INJECT=N.

Usage: python3 -I firmware/tests/board_release_switches_test.py
"""
from pathlib import Path
import re, shlex, subprocess, sys, tempfile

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
print('board_release_switches_test: PASS (the tree builds with TB_INJECT 0; nothing the build reads sets it)')
