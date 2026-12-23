"""Builds and runs board_guard_glue_test.c against the real src/board-emu-v2/tb_guard.c. Host only.

tb_guard.c reads the stock LVGL timer through TIO_STOCK_TIMER_CB / TIO_STOCK_TIMER_USER, whose 32-bit offsets overlap on
a 64-bit host. So the glue is copied unchanged beside a host stock_layout.h (the harness's timer layout, plus
TIO_STOCK_LINK_CONNECTED taken from the real stock_layout.h) and a small board.h (TB_TRACE 0 as in a device tree, a test
build identity). Nothing in tb_guard.c or tb_guard.h is edited. board_store_native_host_test.py takes the same copy.

Usage: python3 -I firmware/tests/board_guard_glue_test.py
"""
from pathlib import Path
import re, shutil, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
SRC = FW / 'src'


def host_tree(tmp):
    """Writes the glue and its host headers under tmp, to be compiled with -I tmp; returns the path of tb_guard.c there."""
    link = re.search(r'^#define TIO_STOCK_LINK_CONNECTED (\S+)$', (SRC / 'stock_layout.h').read_text(), re.M)
    if not link:
        sys.exit('FAIL stock_layout.h has no TIO_STOCK_LINK_CONNECTED')
    (tmp / 'board-emu-v2').mkdir()
    for name in ('tb_guard.c', 'tb_guard.h'):
        shutil.copyfile(SRC / 'board-emu-v2' / name, tmp / 'board-emu-v2' / name)
    (tmp / 'stock_layout.h').write_text('#define TIO_STOCK_TIMER_CB 0x10u\n#define TIO_STOCK_TIMER_USER 0x18u\n'
                                       '#define TIO_STOCK_LINK_CONNECTED %s\n' % link.group(1))
    (tmp / 'board-emu-v2' / 'board.h').write_text('#include <stdint.h>\n#include <stdbool.h>\n#define TB_TRACE 0\n'
                                                 '#define TMG4_INPUT_SHA_BYTES {1,2,3,4,5,6,7,8}\n')
    return tmp / 'board-emu-v2/tb_guard.c'


def main():
    with tempfile.TemporaryDirectory(prefix='guard-glue-') as tmp:
        tmp = Path(tmp)
        glue = host_tree(tmp)
        files = tmp / 'banks'
        files.mkdir()
        exe = tmp / 'glue'
        cc = ['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-g', '-fsanitize=address,undefined', '-fno-sanitize-recover=undefined',
              '-I', str(tmp), str(FW / 'tests/board_guard_glue_test.c'), str(glue), '-o', str(exe)]
        subprocess.run(cc, check=True)
        r = subprocess.run([str(exe), str(files)], capture_output=True, text=True)
        sys.stdout.write(r.stdout)
        sys.stderr.write(r.stderr)
        sys.exit(r.returncode)


if __name__ == '__main__':
    main()
