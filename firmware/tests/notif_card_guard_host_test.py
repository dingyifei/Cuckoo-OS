"""TMG23 tmg23n(9), the notification card under the board guard (decomp dirty/emu/tmg23-notif/paging CARD-GUARD.md,
section 4): builds and runs the card guard's host tests. Host only, no device.

The guard's real test reads the stock LVGL timer through TIO_STOCK_TIMER_CB / TIO_STOCK_TIMER_USER, whose 32-bit offsets
overlap on a 64-bit host. So, as board_guard_glue_test.py and the paging branch's host test do, the sources are copied
unchanged beside a host stock_layout.h (the tree's own file with those two offsets doubled by this script, every other
line kept), the tree's firmware_profile.h and a small board.h (TB_TRACE 0, a test identity).

  notif_card_guard_test               the card's four sites against a model of the stock card, G stubbed: guard off at each
                                      site (no colour or opa write either), off then on on one card object (the stepped
                                      intensity with the rest), the align-only re-show after the decision, measure
                                      = draw in all four combinations, a font that cannot be made, the font check
                                      reading only the four NULL-checked label words and a rebuilt card object
  notif_card_guard_test -DTIO_BOARD=0 R3 (i): builds, G never read, every show stock
  notif_card_guard_real_test          over the real tb_guard.c: no on-to-off within a boot except at the walk cap (511 later
                                      timers keep G, 512 read off), a tripped and an off-notimer boot draw stock
Then R3 (ii): notif_card.c and notif_geom.c compiled against a profile without TIO_BOARD stop at notif_card.h's #error; and
R3 (iii): the firmware compiles of notif_card.c and notif_geom.c (the tree's module flags) each list U tb_guard_on.

Usage: python3 -I firmware/tests/notif_card_guard_host_test.py
"""
from pathlib import Path
import re, shutil, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
SRC = FW / 'src'
DOUBLED = ('TIO_STOCK_TIMER_CB', 'TIO_STOCK_TIMER_USER')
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


def run(cmd, what, expect_ok=True, want=None):
    p = subprocess.run([str(c) for c in cmd], capture_output=True, text=True)
    out = p.stdout + p.stderr
    good = (p.returncode == 0) if expect_ok else (p.returncode != 0 and (want is None or want in out))
    print(('ok   ' if good else 'FAIL ') + what)
    if not good:
        fails.append(what)
        sys.stdout.write(out[-6000:])
    return out


defines = [f for f in subprocess.run([sys.executable, '-I', str(FW / 'tests/host_layout.py'), '--flags'], capture_output=True,
                                     text=True, check=True, cwd=FW.parent).stdout.split() if f.startswith('-DTD_STOCK_')]
with tempfile.TemporaryDirectory(prefix='notif-card-guard-') as tmp:
    tmp = Path(tmp)
    for d in ('notif-v1', 'font-v1', 'board-emu-v2', 'common-v1', 'banks'):
        (tmp / d).mkdir()
    (tmp / 'stock_layout.h').write_text(host_layout((SRC / 'stock_layout.h').read_text()))
    shutil.copyfile(SRC / 'firmware_profile.h', tmp / 'firmware_profile.h')
    for name in ('notif_card.c', 'notif_card.h', 'notif_geom.c', 'notif_geom.h', 'notif_stock.h', 'notif_card_up.h', 'notif_page.h'):
        shutil.copyfile(SRC / 'notif-v1' / name, tmp / 'notif-v1' / name)
    for name in ('font_test.h', 'font_abi.h', 'font_stock.h'):
        shutil.copyfile(SRC / 'font-v1' / name, tmp / 'font-v1' / name)
    shutil.copyfile(SRC / 'common-v1' / 'tio_ui.h', tmp / 'common-v1' / 'tio_ui.h')   # notif_geom.c's lens colours (6b)
    for name in ('tb_guard.c', 'tb_guard.h'):
        shutil.copyfile(SRC / 'board-emu-v2' / name, tmp / 'board-emu-v2' / name)
    (tmp / 'board-emu-v2' / 'board.h').write_text('#include <stdint.h>\n#include <stdbool.h>\n#define TB_TRACE 0\n'
                                                 '#define TMG4_INPUT_SHA_BYTES {1,2,3,4,5,6,7,8}\n')
    cc = ['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined',
          '-fno-sanitize-recover=undefined', *defines, '-include', tmp / 'firmware_profile.h', '-I', tmp]
    card, geom = tmp / 'notif-v1/notif_card.c', tmp / 'notif-v1/notif_geom.c'
    for exe, files, extra, argv in (('guard', ['notif_card_guard_test.c', card, geom], [], []),
                                    ('guard_board0', ['notif_card_guard_test.c', card, geom], ['-DTIO_BOARD=0'], []),
                                    ('guard_real', ['notif_card_guard_real_test.c', card], [], [tmp / 'banks'])):
        srcs = [f if isinstance(f, Path) else FW / 'tests' / f for f in files]
        run(cc + extra + srcs + ['-o', tmp / exe], 'build %s %s' % (exe, ' '.join(extra)))
        if (tmp / exe).exists():
            out = run([tmp / exe] + argv, 'run %s' % exe)
            last = out.strip().split('\n')[-1]
            print('     ' + last)
            if 'PASS' not in last:
                fails.append('%s did not report PASS' % exe)
    # R3 (ii): a profile without TIO_BOARD (the tree's profile with its board switches removed, as main's profile is).
    scratch = tmp / 'noboard'
    scratch.mkdir()
    prof = (SRC / 'firmware_profile.h').read_text()
    noboard = re.sub(r'#ifndef TIO_BOARD\n#define TIO_BOARD 1\n#endif\n', '', prof)
    noboard = re.sub(r'#if defined\(TIO_EMU_ONLY\).*?#endif\n', '', noboard, flags=re.S)
    if noboard == prof or re.search(r'define\s+TIO_BOARD\b', noboard):
        fails.append('could not make a profile without TIO_BOARD from firmware_profile.h')
    (scratch / 'firmware_profile.h').write_text(noboard)
    for name in ('notif_card.c', 'notif_geom.c'):
        run(['xcrun', 'clang', '-fsyntax-only', *defines, '-I', scratch, '-I', SRC, SRC / 'notif-v1' / name],
            'R3 (ii) %s against a profile without TIO_BOARD is refused' % name, False, 'TIO_BOARD must be defined here')
    # R3 (iii): the firmware compiles (build.py's module flags, as board_guard_switch_test.py) each call tb_guard_on.
    arm = ['xcrun', 'clang', '--target=arm-none-eabi', '-mcpu=cortex-m33', '-mthumb', '-mfloat-abi=hard', '-mfpu=fpv5-sp-d16',
           '-ffreestanding', '-fno-builtin', '-Os', '-Wall', '-Wextra', '-Werror', '-I', SRC, '-I', SRC / 'app-runtime-v1/arm-include',
           '-I', FW / 'include', '-include', SRC / 'firmware_profile.h', *defines]
    for name in ('notif_card', 'notif_geom'):
        obj = tmp / (name + '.o')
        run(arm + ['-c', SRC / 'notif-v1' / (name + '.c'), '-o', obj], 'R3 (iii) firmware compile of %s.c' % name)
        if obj.exists():
            nm = subprocess.run(['xcrun', 'llvm-nm', str(obj)], capture_output=True, text=True).stdout
            if not re.search(r'^\s+U tb_guard_on$', nm, re.M):
                fails.append('R3 (iii): %s.o does not list U tb_guard_on:\n%s' % (name, nm))
            else:
                print('ok   R3 (iii) %s.o lists U tb_guard_on' % name)
for f in fails:
    print('FAIL ' + f)
if fails:
    sys.exit(1)
print('notif_card_guard_host_test: PASS (the four card sites under G: off at each site, off then on, the align-only '
      're-show, measure = draw in four combinations, the real guard with its cap, R3 i-iii)')
