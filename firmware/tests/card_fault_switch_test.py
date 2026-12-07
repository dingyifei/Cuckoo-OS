#!/usr/bin/env python3
"""TMG23 knob paging (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, section 7.2): the card features' test
switch TIO_HOLD_FAULT_TEST (src/notif-v1/notif_card_up.h) compiles only in an emuOnly tree.

notif_scroll.c and notif_card_up.c (each includes notif_card_up.h) are compiled with the module's own target and include
flags from build.py, once as an emuOnly tree (-DTIO_EMU_ONLY=1, as build.py passes it) and once as a tree that is not
emuOnly. The release form must compile clean with -Werror and hold no fault; value 2 (the paging callback's fault) compiles
only in an emuOnly tree and then holds the fault's log line; in a tree that is not emuOnly every nonzero value fails with
the header's #error; an unknown value fails in both. A proof-run image sets the switch by editing its #define default in a
scratch copy of the tree, which reaches the same preprocessor test as -D does here. Value 1 belongs to the wheel hold
(lock-v1), which is not in this tree yet: it compiles and adds nothing to these two files."""
import pathlib
import subprocess
import sys
import tempfile

FW = pathlib.Path(__file__).resolve().parents[1]
SRC = FW / 'src'
FLAGS = ['--target=arm-none-eabi', '-mcpu=cortex-m33', '-mthumb', '-mfloat-abi=hard', '-mfpu=fpv5-sp-d16',
         '-ffreestanding', '-fno-builtin', '-Os', '-Wall', '-Wextra', '-Werror',
         '-I', str(SRC), '-I', str(SRC / 'app-runtime-v1/arm-include'), '-I', str(FW / 'include'),
         '-include', str(SRC / 'firmware_profile.h'),
         '-DTD_STOCK_10412=0', '-DTD_STOCK_1055=0', '-DTD_STOCK_10512=0', '-DTD_STOCK_10611=1']
FILES = ('notif-v1/notif_scroll.c', 'notif-v1/notif_card_up.c')
REFUSED = 'TIO_HOLD_FAULT_TEST is an emulator test switch: refused unless the tree is emuOnly'
FAULT = b'[TurboHold] test fault'


def compile_one(rel, defines, obj):
    cmd = ['xcrun', 'clang', '-c', *FLAGS, *defines, str(SRC / rel), '-o', str(obj)]
    p = subprocess.run(cmd, capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def main():
    failures = []
    with tempfile.TemporaryDirectory(prefix='card-fault-') as tmp:
        def expect(defines, ok, text=None, fault=None):
            for rel in FILES:
                obj = pathlib.Path(tmp) / (rel.replace('/', '_') + '.o')
                obj.unlink(missing_ok=True)
                code, out = compile_one(rel, defines, obj)
                good = (code == 0) if ok else (code != 0 and (text is None or text in out))
                if good and ok and fault is not None and rel.endswith('notif_scroll.c'):
                    good = (FAULT in obj.read_bytes()) == fault
                print(('ok   ' if good else 'FAIL ') + rel + ' ' + (' '.join(defines) or '(release form)') + ('' if ok else ' -> refused') +
                      ('' if fault is None or not rel.endswith('notif_scroll.c') else ' (fault line %s)' % ('present' if fault else 'absent')))
                if not good:
                    failures.append((rel, defines, out))
        expect([], True, fault=False)
        expect(['-DTIO_EMU_ONLY=1'], True, fault=False)
        expect(['-DTIO_EMU_ONLY=1', '-DTIO_HOLD_FAULT_TEST=2'], True, fault=True)
        expect(['-DTIO_EMU_ONLY=1', '-DTIO_HOLD_FAULT_TEST=1'], True, fault=False)
        for value in ('1', '2'):
            expect(['-DTIO_HOLD_FAULT_TEST=' + value], False, REFUSED)
            expect(['-DTIO_EMU_ONLY=0', '-DTIO_HOLD_FAULT_TEST=' + value], False, REFUSED)
        expect(['-DTIO_EMU_ONLY=1', '-DTIO_HOLD_FAULT_TEST=3'], False, 'TIO_HOLD_FAULT_TEST is 0, 1 or 2')
    for rel, defines, out in failures:
        print('---', rel, ' '.join(defines), '\n' + out)
    if failures:
        print('%d failures' % len(failures))
        return 1
    print('PASS card_fault_switch_test')
    return 0


if __name__ == '__main__':
    sys.exit(main())
