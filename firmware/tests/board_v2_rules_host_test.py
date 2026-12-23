"""The board's rule tests: seven host tests of the pure headers in src/board-emu-v2 (tb_check.h, tb_clock.h, tb_layout.h,
tb_mainlay.h with tb_live.h, tb_select.h, tb_text.h, tb_cfg.h), each with its own main. board_v2_host_test.py runs the
module as a whole; these check the sizes, tables and edge cases one by one.

Each is compiled with the tree's base flags (host_layout.py), so in the form of the device tree: the built-in strip, no
test strip or clock strip. AddressSanitizer and UndefinedBehaviorSanitizer are on. A test must exit with 0 and report that
all of its checks passed. Every board_v2_*_test.c with a main is either in the table below or board_v2_test.c itself: one
that nobody runs fails here. Host only: no device, no stock bytes.

Usage: python3 -I firmware/tests/board_v2_rules_host_test.py [--out DIR]
"""
from pathlib import Path
import argparse, importlib.util, re, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
T = FW / 'tests'
TESTS = {   # name of tests/board_v2_<name>_test.c: the sources it links
    'check': [], 'clock': [], 'layout': [], 'mainlay': [], 'select': [], 'text': [FW / 'src/common-v1/tio_text.c'], 'cfg': [],
}


def base_flags():
    spec = importlib.util.spec_from_file_location('board_rules_host_layout', T / 'host_layout.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.flags()


def run(name, sources, flags, out):
    """Builds and runs one test; returns its number of checks."""
    exe = out / ('board_v2_%s_test' % name)
    log = out / ('board_v2_%s_test.log' % name)
    built = subprocess.run(['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined',
                            '-fno-sanitize-recover=undefined', *flags, '-I', str(FW / 'src'), str(T / (exe.name + '.c')),
                            *map(str, sources), '-o', str(exe)], capture_output=True, text=True)
    log.write_text(built.stdout + built.stderr)
    if built.returncode:
        sys.exit('FAIL %s does not compile\n%s' % (exe.name, built.stderr[-4000:]))
    r = subprocess.run([str(exe)], capture_output=True, text=True)
    log.write_text(r.stdout + r.stderr)
    m = re.search(r'^%s: all (\d+) checks passed$' % exe.name, r.stdout, re.M)
    if r.returncode or not m or not int(m.group(1)):
        lines = [line for line in (r.stdout + r.stderr).splitlines() if 'FAIL' in line or 'CHECK' in line or 'ERROR' in line or 'runtime error' in line]
        sys.exit('FAIL %s: exit code %d\n%s' % (exe.name, r.returncode, '\n'.join(lines)[:4000]))
    return int(m.group(1))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--out', type=Path)
    args = parser.parse_args()
    have = {p.name[len('board_v2_'):-len('_test.c')] for p in T.glob('board_v2_*_test.c')}
    if have != set(TESTS):
        sys.exit('FAIL board rule tests: tests/ and the table differ in %s' % ', '.join(sorted(have ^ set(TESTS))))
    flags = base_flags()
    with tempfile.TemporaryDirectory(prefix='board-rules-') as tmp:
        out = args.out or Path(tmp)
        out.mkdir(parents=True, exist_ok=True)
        counts = ['%s %d' % (name, run(name, sources, flags, out)) for name, sources in TESTS.items()]
    print('PASS board_v2_rules_host_test: every check of the %d rule tests (%s)' % (len(counts), ', '.join(counts)))


if __name__ == '__main__':
    main()
