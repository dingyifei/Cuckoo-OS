"""TMG23 wheel hold (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, sections 4, 7.1 and 10): builds and runs
the hold's host tests. Host only, no device.

  wheel_hold_test (plain)        the real lock_native.c hook and held read against tests/lock_native_test.c's stock model,
                                 the card predicate scripted: section 10's lock_native_test cases (reads, malformed reads,
                                 INT32_MAX/INT32_MIN x 32, the kept remainder, the step record, a remote step during a
                                 drain, the calibration call, locked states, no store on a read-only lock state)
  wheel_hold_test (real)         the same hook over the real notif_card_up.c and the real tb_guard.c: section 7.1 case 6
                                 (the guard off with a card shown is stock, in TLK_OFF and TLK_UNLOCKED); the guard on holds
  wheel_hold_test (real, -DTIO_BOARD=0)   R3 (i) for the hold: stock, and no guard walk
Then, on the firmware compile (build.py's module flags): lock_native.o calls tio_card_up and tgr_knob_held and keeps
wheel_read_held and wheel_read_open as functions of their own; remote_native.o defines tgr_knob_held and calls tio_card_up.

The real form reads pointer fields of the Notification singleton and of LVGL timers at their 32-bit offsets, which overlap
on a 64-bit host, so (as notif_paging_host_test.py does) it is built from a scratch copy of firmware/src and firmware/tests
whose stock_layout.h has those offsets doubled (every other line kept) and whose board-emu-v2/board.h is the guard glue
test's small one (TB_TRACE 0).

Usage: python3 -I firmware/tests/wheel_hold_host_test.py
"""
from pathlib import Path
import importlib.util, re, shutil, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
SRC = FW / 'src'
DOUBLED = ('TIO_STOCK_TIMER_CB', 'TIO_STOCK_TIMER_USER', 'TIO_STOCK_NOTIF_CARD_ROOT', 'TIO_STOCK_NOTIF_CARD_SHOWN',
           'TIO_STOCK_NOTIF_CARD_SERVICE', 'TIO_STOCK_NOTIF_CARD_OBJ', 'TIO_STOCK_NOTIF_CARD_VALID', 'TIO_STOCK_NOTIF_CARD_KIND',
           'TIO_STOCK_NOTIF_CARD_REPLY', 'TIO_STOCK_NOTIF_CARD_CONTENT', 'TIO_STOCK_NOTIF_CARD_BODY',
           'TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER', 'TIO_STOCK_NOTIF_SVC_FOCUS_SECONDS')
LOCK = ['lock-v1/lock_view.c', 'lock-v1/lock_core.c', 'lock-v1/lock_service.c', 'lock-v1/lock_store.c', 'lock-v1/lock_codec.c',
        'common-v1/tio_text.c']
fails = []


def host_layout(text):
    out, seen = [], set()
    for line in text.split('\n'):
        m = re.match(r'^#define (\w+) (0x[0-9a-f]+|\d+)u$', line)
        if m and m.group(1) in DOUBLED:
            line = '#define %s 0x%xu' % (m.group(1), 2 * int(m.group(2), 0))
            seen.add(m.group(1))
        out.append(line)
    missing = set(DOUBLED) - seen
    if missing:
        raise SystemExit('FAIL stock_layout.h lacks %s' % sorted(missing))
    return '\n'.join(out)


def run(cmd, what):
    p = subprocess.run([str(c) for c in cmd], capture_output=True, text=True)
    out = p.stdout + p.stderr
    print(('ok   ' if p.returncode == 0 else 'FAIL ') + what)
    if p.returncode:
        fails.append(what)
        sys.stdout.write(out[-6000:])
    return p.returncode == 0, out


def base_defines():
    """The tree's stock base defines (tests/host_layout.py: build.py's TD_STOCK_* for build-inputs.json stockBase)."""
    spec = importlib.util.spec_from_file_location('wheel_hold_host_layout', FW / 'tests' / 'host_layout.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.defines()


STOCK = base_defines()   # the tree's base, never a list typed here
with tempfile.TemporaryDirectory(prefix='wheel-hold-') as tmp:
    tmp = Path(tmp)
    cc = ['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-fsanitize=address,undefined',
          '-fno-sanitize-recover=undefined', *STOCK]
    # plain form: the tree as it is
    exe = tmp / 'hold_plain'
    ok, _ = run(cc + ['-include', SRC / 'firmware_profile.h', '-I', SRC, FW / 'tests/wheel_hold_test.c',
                      *[SRC / f for f in LOCK], '-o', exe], 'build wheel_hold_test (plain)')
    if ok:
        ok, out = run([exe], 'run wheel_hold_test (plain)')
        print('     ' + out.strip().split('\n')[-1])
        if 'PASS' not in out.strip().split('\n')[-1]:
            fails.append('wheel_hold_test (plain) did not report PASS')
    # real form: a scratch copy with the host layout
    shutil.copytree(SRC, tmp / 'src')
    shutil.copytree(FW / 'tests', tmp / 'tests', ignore=shutil.ignore_patterns('__pycache__'))
    (tmp / 'src/stock_layout.h').write_text(host_layout((SRC / 'stock_layout.h').read_text()))
    (tmp / 'src/board-emu-v2/board.h').write_text('#include <stdint.h>\n#include <stdbool.h>\n#define TB_TRACE 0\n'
                                                  '#define TMG4_INPUT_SHA_BYTES {1,2,3,4,5,6,7,8}\n')
    for extra, tag in (([], 'real'), (['-DTIO_BOARD=0'], 'real, TIO_BOARD=0')):
        exe = tmp / ('hold_' + tag.replace(', ', '_').replace('=', ''))
        ok, _ = run(cc + extra + ['-DHOLD_REAL_PREDICATE=1', '-include', tmp / 'src/firmware_profile.h', '-I', tmp / 'src',
                                  tmp / 'tests/wheel_hold_test.c', tmp / 'src/notif-v1/notif_card_up.c',
                                  *[tmp / 'src' / f for f in LOCK], '-o', exe], 'build wheel_hold_test (%s)' % tag)
        if ok:
            ok, out = run([exe], 'run wheel_hold_test (%s)' % tag)
            print('     ' + out.strip().split('\n')[-1])
            if 'PASS' not in out.strip().split('\n')[-1]:
                fails.append('wheel_hold_test (%s) did not report PASS' % tag)
    # the firmware compile (build.py's module flags, as board_guard_switch_test.py)
    arm = ['xcrun', 'clang', '--target=arm-none-eabi', '-mcpu=cortex-m33', '-mthumb', '-mfloat-abi=hard', '-mfpu=fpv5-sp-d16',
           '-ffreestanding', '-fno-builtin', '-Os', '-Wall', '-Wextra', '-Werror', '-I', SRC, '-I', SRC / 'app-runtime-v1/arm-include',
           '-I', FW / 'include', '-include', SRC / 'firmware_profile.h', *STOCK]
    want = {'lock-v1/lock_native.c': [r'^\s+U tio_card_up$', r'^\s+U tgr_knob_held$', r'^\s+U native_report_activity$',
                                      r'^[0-9a-f]+ t wheel_read_held$', r'^[0-9a-f]+ t wheel_read_open$'],
            'global-remote-v1/remote_native.c': [r'^[0-9a-f]+ T tgr_knob_held$', r'^\s+U tio_card_up$', r'^\s+U tio_indev_of_type$']}
    for rel, pats in want.items():
        obj = tmp / (Path(rel).stem + '.o')
        ok, _ = run(arm + ['-c', SRC / rel, '-o', obj], 'firmware compile of %s' % rel)
        if ok:
            nm = subprocess.run(['xcrun', 'llvm-nm', str(obj)], capture_output=True, text=True).stdout
            miss = [p for p in pats if not re.search(p, nm, re.M)]
            if miss:
                fails.append('%s: the object lacks %s' % (rel, miss))
            else:
                print('ok   %s.o: %s' % (Path(rel).stem, ', '.join(p.strip('^$').replace('\\s+', '').replace('[0-9a-f]+ ', '') for p in pats)))
for f in fails:
    print('FAIL ' + f)
if fails:
    sys.exit(1)
print('wheel_hold_host_test: PASS (the held read and its section 10 cases; the guard off with a card shown is stock over the '
      'real predicate and guard; R3 (i) for the hold; the firmware objects call the predicate and keep the held read apart)')
