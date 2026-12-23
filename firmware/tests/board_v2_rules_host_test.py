"""The board's rule tests: seven host tests of the pure headers in src/board-emu-v2 (tb_check.h, tb_clock.h, tb_layout.h,
tb_mainlay.h with tb_live.h, tb_select.h, tb_text.h, tb_cfg.h), each with its own main. board_v2_host_test.py runs the
module as a whole; these check the sizes, tables and edge cases one by one.

Each is compiled with the tree's base flags (host_layout.py), so in the form of the device tree: the built-in strip, no
test strip or clock strip. AddressSanitizer and UndefinedBehaviorSanitizer are on. A test must exit with 0 and report that
all of its checks passed. Every board_v2_*_test.c with a main is either in the table below or board_v2_test.c itself: one
that nobody runs fails here. Then board_v2_cfg_test --load, which loads two given bank files, is tried on files that
tools/board_record.py writes: whole, torn, too long, refused by the checker, a reset, and generations around the wrap; and
--replay on the messages that the same tool writes. Host only: no device, no stock bytes.

Usage: python3 -I firmware/tests/board_v2_rules_host_test.py [--out DIR]
"""
from pathlib import Path
import argparse, importlib.util, json, re, subprocess, sys, tempfile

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


def check_load(exe, out):
    """board_v2_cfg_test --load: which of two bank files the glasses' loader takes. Returns the number of pairs tried, and of
    the messages that --replay takes: those of a transfer as tools/board_record.py writes them, with its own numbers."""
    tool, folder = [sys.executable, '-I', str(FW / 'tools/board_record.py')], out / 'load'
    folder.mkdir()
    page = {'grid': '2x2', 'title': 1, 'status': 1, 'blocks': [['shortcut', 0, 0, 1, 1, 'music'], ['shortcut', 0, 1, 1, 1, 'todo']]}
    specs = {'one': {'right': [page]}, 'two': {'left': [page], 'right': [page]}, 'bad': {'main': {'soon': 200}, 'right': [page]}}
    size = {}
    for name, spec in specs.items():
        (folder / (name + '.json')).write_text(json.dumps(spec))
        subprocess.run(tool + ['record', str(folder / (name + '.json')), '-o', str(folder / (name + '.bin'))], check=True, capture_output=True)
        size[name] = (folder / (name + '.bin')).stat().st_size

    def bank(*words):
        d = Path(tempfile.mkdtemp(dir=folder))
        words = [str(folder / (w + '.json')) if w in specs else w for w in words]
        subprocess.run(tool + ['files', *words, '--bank', '0', '-o', str(d)], check=True, capture_output=True)
        return str(d / 'turbo_board_v1_0.cfg')

    empty = folder / 'empty'
    empty.write_bytes(b'')
    good, none = bank('one', '--gen', '4'), '-'
    cases = [   # the two banks, their states, which is in use, which is the newest, generation, length
        ('no file', none, none, (0, 0, 255, 255, 0, 0)),
        ('one layout', good, none, (3, 0, 0, 0, 4, size['one'])),
        ('a torn newer file', bank('two', '--gen', '5', '--torn', '40'), good, (2, 3, 1, 1, 4, size['one'])),
        ('an empty file', str(empty), good, (2, 3, 1, 1, 4, size['one'])),
        ('a file that is too long', bank('two', '--gen', '9', '--pad-to', '1041'), good, (2, 3, 1, 1, 4, size['one'])),
        ('a newer layout that the checker refuses', bank('bad', '--gen', '7'), good, (3, 3, 1, 0, 7, size['one'])),
        ('a reset over a layout', good, bank('--reset', '--gen', '5'), (3, 3, 255, 1, 5, 0)),
        ('generation 1 after the last one', bank('one', '--gen', '0xffffffff'), bank('two', '--gen', '1'), (3, 3, 1, 1, 1, size['two'])),
        ('both files damaged', bank('one', '--gen', '5', '--bad-crc32'), bank('two', '--gen', '6', '--torn', '40'), (2, 2, 255, 255, 0, 0)),
    ]
    for what, a, b, want in cases:
        r = subprocess.run([str(exe), '--load', a, b], capture_output=True, text=True)
        m = re.fullmatch(r'load: bank0=(\d) bank1=(\d) ready=1 active=(\d+) newest=(\d+) fgen=(\d+) len=(\d+) crc32=[0-9a-f]{8}\n', r.stdout)
        got = m and tuple(map(int, m.groups()))
        if r.returncode or got != want:
            sys.exit('FAIL board_v2_cfg_test --load, %s: %s, not %s\n%s' % (what, got, want, (r.stdout + r.stderr)[-1000:]))
    if not subprocess.run([str(exe), '--load', str(folder / 'no-such-file'), '-'], capture_output=True).returncode:
        sys.exit('FAIL board_v2_cfg_test --load takes a file that is not there')
    sent = folder / 'sent'
    subprocess.run(tool + ['frames', str(folder / 'two.json'), '-o', str(sent), '--steps', 'query;begin;chunks;commit;get;query;reset;query;abort'],
                   check=True, capture_output=True)
    r = subprocess.run([str(exe), '--replay', str(sent)], capture_output=True, text=True)
    count = len((sent / 'expect.tsv').read_text().splitlines()) - 1
    if r.returncode or count < 9 or 'replay: %d frames, 0 mismatches; ' % count not in r.stdout:
        sys.exit('FAIL the messages of tools/board_record.py are not what the glasses read:\n%s' % (r.stdout + r.stderr)[-1500:])
    return len(cases), count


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
        loads, messages = check_load(out / 'board_v2_cfg_test', out)
    print('PASS board_v2_rules_host_test: every check of the %d rule tests (%s); --load on %d pairs of files; --replay of %d messages'
          % (len(counts), ', '.join(counts), loads, messages))


if __name__ == '__main__':
    main()
