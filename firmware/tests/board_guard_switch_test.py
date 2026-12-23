#!/usr/bin/env python3
"""The boot guard's test switches compile only in an emuOnly tree.

src/board-emu-v2/tb_guard.c is compiled (syntax only, with the module's own target and include flags from build.py) with
each test switch set, once as an emuOnly tree (-DTIO_EMU_ONLY=1, as build.py passes it) and once as a tree that is not
emuOnly (no TIO_EMU_ONLY, as build.py passes nothing). The release form must compile clean with -Werror; every test
switch in a tree that is not emuOnly must fail with the guard's own #error; an unknown TB_GUARD_TEST value fails in
both. A proof-run image sets a switch by editing its #define default in a scratch copy of the tree, which reaches the
same preprocessor test as -D does here."""
import importlib.util
import pathlib
import subprocess
import sys

FW = pathlib.Path(__file__).resolve().parents[1]
SRC = FW / 'src'


def base_defines():
    """The tree's stock base defines (tests/host_layout.py: build.py's TD_STOCK_* for build-inputs.json stockBase)."""
    spec = importlib.util.spec_from_file_location('board_guard_switch_host_layout', FW / 'tests' / 'host_layout.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.defines()


FLAGS = ['--target=arm-none-eabi', '-mcpu=cortex-m33', '-mthumb', '-mfloat-abi=hard', '-mfpu=fpv5-sp-d16',
         '-ffreestanding', '-fno-builtin', '-Os', '-Wall', '-Wextra', '-Werror',
         '-I', str(SRC), '-I', str(SRC / 'app-runtime-v1/arm-include'), '-I', str(FW / 'include'),
         '-include', str(SRC / 'firmware_profile.h'),
         *base_defines(), '-DTMG4_INPUT_SHA_BYTES={0}']
REFUSED = 'emulator test switches: refused unless the tree is emuOnly'


def compile_guard(defines):
    cmd = ['xcrun', 'clang', '-fsyntax-only', *FLAGS, *defines, str(SRC / 'board-emu-v2/tb_guard.c')]
    p = subprocess.run(cmd, capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def main():
    failures = []
    def expect(defines, ok, text=None):
        code, out = compile_guard(defines)
        good = (code == 0) if ok else (code != 0 and (text is None or text in out))
        print(('ok   ' if good else 'FAIL ') + ' '.join(defines or ['(release form)']) + ('' if ok else ' -> refused'))
        if not good:
            failures.append((defines, out))
    expect([], True)
    expect(['-DTB_TRACE=0'], True)
    expect(['-DTIO_EMU_ONLY=1'], True)
    for test in ('1', '2', '3', '4'):
        expect(['-DTIO_EMU_ONLY=1', '-DTB_GUARD_TEST=' + test], True)
        expect(['-DTB_GUARD_TEST=' + test], False, REFUSED)
        expect(['-DTIO_EMU_ONLY=0', '-DTB_GUARD_TEST=' + test], False, REFUSED)
    expect(['-DTIO_EMU_ONLY=1', '-DTB_GUARD_TEST_N_MS=60000'], True)
    expect(['-DTB_GUARD_TEST_N_MS=60000'], False, REFUSED)
    expect(['-DTIO_EMU_ONLY=1', '-DTB_GUARD_TEST=5'], False, 'TB_GUARD_TEST is 0, 1, 2, 3 or 4')
    for defines, out in failures:
        print('---', ' '.join(defines), '\n' + out)
    if failures:
        print('%d failures' % len(failures))
        return 1
    print('PASS board_guard_switch_test')
    return 0


if __name__ == '__main__':
    sys.exit(main())
