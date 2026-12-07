"""TMG23 knob paging (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, section 10): builds and runs the paging
host tests. Host only, no device.

The shared predicate and the paging callback read pointer fields of the stock Notification singleton at their 32-bit
offsets (stock_layout.h), which overlap on a 64-bit host (the root pointer at +0x8 covers the shown byte at +0xc). So, as
board_guard_glue_test.py does for the guard, the sources are copied unchanged beside a host stock_layout.h: the tree's own
file with the timer and notification offsets doubled by this script (every other line kept), and the tree's
firmware_profile.h. The C tests use the same macro names.

  notif_card_up_test        the predicate: each of the 14 inputs false alone, no call before the first card, V
  notif_card_up_test -DTIO_BOARD=0   R3 (i): builds, guard() false, no guard walk
  notif_card_up_guard_test  section 7.1 cases 1-5, over the real tb_guard.c
  notif_scroll_test         the paging callback, its registration and memory, the seven section 5.5 cases, M5
Then R3 (ii): notif_card_up.c compiled against a profile without TIO_BOARD stops at the one TIO_BOARD #error (notif_card.h,
which holds G, notif_card_on, since the tweaks integration); and R3 (iii): the
firmware compile of notif_card_up.c (the tree's module flags) lists U tb_guard_on.
And the static font check of the page prefix (decomp paging DESIGN-R2-CORRECTIONS.md item 4): the card font's code point
list, tools/font16_codepoints.txt (which tools/font16_tables.py pins and builds the table from), keeps U+0020, U+0030-0039
and U+00BB (the prefix "N» ") and U+2026, U+25A0 (the cut mark), so the card font draws them itself.

Usage: python3 -I firmware/tests/notif_paging_host_test.py
"""
from pathlib import Path
import re, shutil, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
SRC = FW / 'src'
DOUBLED = ('TIO_STOCK_TIMER_CB', 'TIO_STOCK_TIMER_USER', 'TIO_STOCK_NOTIF_CARD_ROOT', 'TIO_STOCK_NOTIF_CARD_SHOWN',
           'TIO_STOCK_NOTIF_CARD_SERVICE', 'TIO_STOCK_NOTIF_CARD_OBJ', 'TIO_STOCK_NOTIF_CARD_VALID', 'TIO_STOCK_NOTIF_CARD_KIND',
           'TIO_STOCK_NOTIF_CARD_REPLY', 'TIO_STOCK_NOTIF_CARD_CONTENT', 'TIO_STOCK_NOTIF_CARD_BODY',
           'TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER', 'TIO_STOCK_NOTIF_SVC_FOCUS_SECONDS')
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
with tempfile.TemporaryDirectory(prefix='notif-paging-') as tmp:
    tmp = Path(tmp)
    (tmp / 'notif-v1').mkdir()
    (tmp / 'board-emu-v2').mkdir()
    (tmp / 'font-v1').mkdir()
    (tmp / 'stock_layout.h').write_text(host_layout((SRC / 'stock_layout.h').read_text()))
    shutil.copyfile(SRC / 'firmware_profile.h', tmp / 'firmware_profile.h')
    for name in ('notif_card_up.c', 'notif_card_up.h', 'notif_scroll.c', 'notif_scroll.h', 'notif_card.h'):
        shutil.copyfile(SRC / 'notif-v1' / name, tmp / 'notif-v1' / name)
    for name in ('font_abi.h', 'font_stock.h'):   # notif_card.h (G, notif_card_on) includes the font ABI
        shutil.copyfile(SRC / 'font-v1' / name, tmp / 'font-v1' / name)
    for name in ('tb_guard.c', 'tb_guard.h'):
        shutil.copyfile(SRC / 'board-emu-v2' / name, tmp / 'board-emu-v2' / name)
    (tmp / 'board-emu-v2' / 'board.h').write_text('#include <stdint.h>\n#include <stdbool.h>\n#define TB_TRACE 0\n'
                                                 '#define TMG4_INPUT_SHA_BYTES {1,2,3,4,5,6,7,8}\n')
    cc = ['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined',
          '-fno-sanitize-recover=undefined', *defines, '-include', tmp / 'firmware_profile.h', '-I', tmp, '-I', FW / 'tests']
    up = tmp / 'notif-v1/notif_card_up.c'
    for exe, files, extra in (('card_up', ['notif_card_up_test.c'], []),
                              ('card_up_board0', ['notif_card_up_test.c'], ['-DTIO_BOARD=0']),
                              ('card_up_guard', ['notif_card_up_guard_test.c'], []),
                              ('scroll', ['notif_scroll_test.c'], [])):
        out = run(cc + extra + [FW / 'tests' / f for f in files] + [up, '-o', tmp / exe], 'build %s %s' % (exe, ' '.join(extra)))
        if (tmp / exe).exists():
            out = run([tmp / exe], 'run %s' % exe)
            print('     ' + out.strip().split('\n')[-1])
            if 'PASS' not in out.strip().split('\n')[-1]:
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
    run(['xcrun', 'clang', '-fsyntax-only', *defines, '-I', scratch, '-I', SRC, SRC / 'notif-v1/notif_card_up.c'],
        'R3 (ii) notif_card_up.c against a profile without TIO_BOARD is refused', False, 'TIO_BOARD must be defined here')
    # R3 (iii): the firmware compile of notif_card_up.c (build.py's module flags, as board_guard_switch_test.py) calls tb_guard_on.
    arm = ['xcrun', 'clang', '--target=arm-none-eabi', '-mcpu=cortex-m33', '-mthumb', '-mfloat-abi=hard', '-mfpu=fpv5-sp-d16',
           '-ffreestanding', '-fno-builtin', '-Os', '-Wall', '-Wextra', '-Werror', '-I', SRC, '-I', SRC / 'app-runtime-v1/arm-include',
           '-I', FW / 'include', '-include', SRC / 'firmware_profile.h', *defines]
    obj = tmp / 'notif_card_up.o'
    run(arm + ['-c', SRC / 'notif-v1/notif_card_up.c', '-o', obj], 'R3 (iii) firmware compile of notif_card_up.c')
    if obj.exists():
        nm = subprocess.run(['xcrun', 'llvm-nm', str(obj)], capture_output=True, text=True).stdout
        if not re.search(r'^\s+U tb_guard_on$', nm, re.M):
            fails.append('R3 (iii): notif_card_up.o does not list U tb_guard_on:\n' + nm)
        else:
            print('ok   R3 (iii) notif_card_up.o lists U tb_guard_on')
# The page prefix's and the cut mark's code points stay in the card font's list.
listed = {ln.strip() for ln in (FW / 'tools/font16_codepoints.txt').read_text().split('\n') if ln.startswith('U+')}
need = ['U+0020'] + ['U+%04X' % c for c in range(0x30, 0x3a)] + ['U+00BB', 'U+2026', 'U+25A0']
lost = [c for c in need if c not in listed]
if lost:
    fails.append('font16_codepoints.txt lacks %s (the page prefix and the cut mark)' % lost)
else:
    print('ok   font16_codepoints.txt keeps the prefix code points (U+0020, U+0030-0039, U+00BB) and the mark (U+2026, U+25A0)')
for f in fails:
    print('FAIL ' + f)
if fails:
    sys.exit(1)
print('notif_paging_host_test: PASS (the predicate, G over the real guard, the paging callback and its seven cut-mark cases, '
      'the page prefix cases, R3 i-iii, the prefix code points)')
