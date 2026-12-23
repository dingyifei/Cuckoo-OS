"""The board module's host test in the gate: board_v2_test.c, device form. Host only.

Builds tests/board_v2_test.c (which includes src/board-emu-v2/board.c and its parts) with the tree's own stock flags
(host_layout.py, which force-includes firmware_profile.h as build.py does), so it compiles exactly the device tree's
switches: TIO_BOARD 1, TIO_BOARD_STORE 1, TB_TRACE 0, TB_INJECT 0. It runs it once. That covers every board check,
including the failure events (board_v2_test_tmg23.inc: the latch, and each of the 13 event sites 161/1 to 166/1 reached
by its real failure path in the host model, each removal of a site failing a check), the guard's place in
the constructor, and the icon-text font moves and kept fonts. About 6 s on the build Mac. The emuOnly forms, the switch variants and the TB_INJECT twins are not run
here.

AddressSanitizer is on. UndefinedBehaviorSanitizer runs without its alignment check, because the host model reads stock
pointers at the 32-bit target's offsets (board.c reads a timer's user word at offset 12), which an 8-byte pointer on a
64-bit host does not meet. That is a property of the host model, not of the target.

--pictures DIR also keeps the test's pictures of the pages there, as 540 x 220 PGM files. The phone's test of its own picture
(ios-addon/tests/board_lens_test.c) compares with six of them.

Usage: python3 -I firmware/tests/board_v2_host_test.py [--out DIR] [--pictures DIR]
"""
from pathlib import Path
import argparse, re, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
ROOT = FW.parent
ap = argparse.ArgumentParser()
ap.add_argument('--out', type=Path)
ap.add_argument('--pictures', type=Path)
args = ap.parse_args()
flags = subprocess.run([sys.executable, '-I', str(FW / 'tests/host_layout.py'), '--flags'], capture_output=True, text=True,
                       check=True, cwd=ROOT).stdout.split()
with tempfile.TemporaryDirectory(prefix='board-v2-') as tmp:
    out = args.out or Path(tmp)
    out.mkdir(parents=True, exist_ok=True)
    exe = out / 'board_v2_test'
    cc = ['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-g', '-fsanitize=address,undefined', '-fno-sanitize=alignment',
          '-fno-sanitize-recover=undefined', *flags, '-I', str(FW / 'src'), str(FW / 'tests/board_v2_test.c'),
          str(FW / 'src/common-v1/tio_text.c'), '-o', str(exe)]
    subprocess.run(cc, check=True, cwd=ROOT)
    if args.pictures:
        args.pictures.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([str(exe), *([str(args.pictures.resolve())] if args.pictures else [])], capture_output=True, text=True, cwd=ROOT)
    (out / 'board_v2_test.log').write_text(r.stdout + r.stderr)
    m = re.search(r'^board_v2_test: all (\d+) checks passed$', r.stdout, re.M)
    if r.returncode or not m or 'FAIL' in r.stdout:
        sys.stdout.write('\n'.join(l for l in r.stdout.splitlines() if 'FAIL' in l)[:4000] + '\n' + r.stderr[-2000:])
        sys.exit('FAIL board_v2_host_test: rc %d' % r.returncode)
    print('PASS board_v2_host_test: board_v2_test (device form, the tree flags) %s checks; the 13 failure-event sites by their real '
          'paths, the latch, the guard place, icon-text font moves and kept fonts' % m.group(1))
