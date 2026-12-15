#!/usr/bin/env python3
"""TMG23 knob paging (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, section 7.2): the card features' test
switch TIO_HOLD_FAULT_TEST (src/notif-v1/notif_card_up.h) compiles only in an emuOnly tree.

notif_scroll.c, notif_card_up.c, lock_native.c and notif_card.c (each includes notif_card_up.h) are compiled with the module's own target
and include flags from build.py, once as an emuOnly tree (-DTIO_EMU_ONLY=1, as build.py passes it) and once as a tree that
is not emuOnly. The release form must compile clean with -Werror and hold no fault; value 1 (the wheel hold's fault,
lock_native.c wheel_read_held), value 2 (the paging callback's fault, notif_scroll.c) and value 3 (the notification card's
fault right after G at its layout font site, notif_card.c, tmg23n(9)'s Gfault-card point, added with the tweaks
integration) compile only in an emuOnly tree, and each then holds its fault's log line in its own file and in no other; in a tree that is not emuOnly every nonzero
value fails with the header's #error; an unknown value fails in both. A proof-run image sets the switch by editing its
#define default in a scratch copy of the tree, which reaches the same preprocessor test as -D does here."""
import importlib.util
import pathlib
import subprocess
import sys
import tempfile

FW = pathlib.Path(__file__).resolve().parents[1]
SRC = FW / 'src'


def base_defines():
    """The tree's stock base defines (tests/host_layout.py: build.py's TD_STOCK_* for build-inputs.json stockBase)."""
    spec = importlib.util.spec_from_file_location('card_fault_switch_host_layout', FW / 'tests' / 'host_layout.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.defines()


FLAGS = ['--target=arm-none-eabi', '-mcpu=cortex-m33', '-mthumb', '-mfloat-abi=hard', '-mfpu=fpv5-sp-d16',
         '-ffreestanding', '-fno-builtin', '-Os', '-Wall', '-Wextra', '-Werror',
         '-I', str(SRC), '-I', str(SRC / 'app-runtime-v1/arm-include'), '-I', str(FW / 'include'),
         '-include', str(SRC / 'firmware_profile.h'), *base_defines()]
FILES = ('notif-v1/notif_scroll.c', 'notif-v1/notif_card_up.c', 'lock-v1/lock_native.c', 'notif-v1/notif_card.c')
POINT = {'1': 'lock-v1/lock_native.c', '2': 'notif-v1/notif_scroll.c', '3': 'notif-v1/notif_card.c'}   # each value's fault
REFUSED = 'TIO_HOLD_FAULT_TEST is an emulator test switch: refused unless the tree is emuOnly'
FAULTS = (b'[TurboHold] test fault', b'[TurboCard] test fault')   # 1 and 2 (the knob features), 3 (the card)


def compile_one(rel, defines, obj):
    cmd = ['xcrun', 'clang', '-c', *FLAGS, *defines, str(SRC / rel), '-o', str(obj)]
    p = subprocess.run(cmd, capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def main():
    failures = []
    with tempfile.TemporaryDirectory(prefix='card-fault-') as tmp:
        def expect(defines, ok, text=None, value=None):
            # value: None (no fault check), '0' (no fault line in any file), '1' or '2' (the line only in POINT[value])
            for rel in FILES:
                obj = pathlib.Path(tmp) / (rel.replace('/', '_') + '.o')
                obj.unlink(missing_ok=True)
                code, out = compile_one(rel, defines, obj)
                good = (code == 0) if ok else (code != 0 and (text is None or text in out))
                want = None if value is None else POINT.get(value) == rel
                if good and ok and want is not None:
                    got = obj.read_bytes()
                    good = any(f in got for f in FAULTS) == want and (not want or FAULTS[value == '3'] in got)
                print(('ok   ' if good else 'FAIL ') + rel + ' ' + (' '.join(defines) or '(release form)') + ('' if ok else ' -> refused') +
                      ('' if want is None else ' (fault line %s)' % ('present' if want else 'absent')))
                if not good:
                    failures.append((rel, defines, out))
        expect([], True, value='0')
        expect(['-DTIO_EMU_ONLY=1'], True, value='0')
        expect(['-DTIO_EMU_ONLY=1', '-DTIO_HOLD_FAULT_TEST=2'], True, value='2')
        expect(['-DTIO_EMU_ONLY=1', '-DTIO_HOLD_FAULT_TEST=1'], True, value='1')
        expect(['-DTIO_EMU_ONLY=1', '-DTIO_HOLD_FAULT_TEST=3'], True, value='3')
        for value in ('1', '2', '3'):
            expect(['-DTIO_HOLD_FAULT_TEST=' + value], False, REFUSED)
            expect(['-DTIO_EMU_ONLY=0', '-DTIO_HOLD_FAULT_TEST=' + value], False, REFUSED)
        expect(['-DTIO_EMU_ONLY=1', '-DTIO_HOLD_FAULT_TEST=4'], False, 'TIO_HOLD_FAULT_TEST is 0, 1, 2 or 3')
    for rel, defines, out in failures:
        print('---', rel, ' '.join(defines), '\n' + out)
    if failures:
        print('%d failures' % len(failures))
        return 1
    print('PASS card_fault_switch_test')
    return 0


if __name__ == '__main__':
    sys.exit(main())
