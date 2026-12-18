"""The recorder list guard: tests/rec_guard_test.c against the real src/rec-v1/rec_guard.c must PASS, and against a broken
copy for each rule must FAIL. Each broken copy changes one line of the guard and must apply exactly once. Host only.

  python3 -I firmware/tests/rec_guard_host_test.py --out <new or empty directory>
"""
from pathlib import Path
import argparse, importlib.util, subprocess

FW = Path(__file__).resolve().parents[1]
SRC = FW/'src/rec-v1/rec_guard.c'
CC = ['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined']
LOAD = '  if (stock_rec_load()) return 1;\n'
AGAIN = '  int ok = stock_rec_load() ? 1 : 0;\n'
STORE = '  if (!ok) stock_rec_store_new(service);\n'
# (rule, what the copy breaks, old text, new text)
BROKEN = [
    ('fine', 'a list that loads is renamed all the same', LOAD, '  (void)stock_rec_load();\n'),
    ('aside', 'the list is set aside outside its folder', '#define REC_BAD "/mnt/nand_data/recordings/recordings_info.bad"',
     '#define REC_BAD "/mnt/nand_data/recordings_info.bad"'),
    ('again', 'no second load after the rename', AGAIN, '  int ok = 0;\n'),
    ('store', 'the store is asked for without the service', STORE, '  (void)service;\n  if (!ok) stock_rec_store_new(0);\n'),
    ('errno', 'the rename\'s errno is not read', '  int err = moved ? *tap_fs_errno() : 0;\n', '  int err = 0;\n'),
    ('answer', 'init is told the list loaded when it did not', '  return ok;\n', '  return 1;\n'),
    ('twice', 'a third load (a retry)', AGAIN, '  int ok = stock_rec_load() || stock_rec_load() ? 1 : 0;\n'),
    ('once', 'the store is asked for twice', STORE, '  if (!ok) { stock_rec_store_new(service); stock_rec_store_new(service); }\n'),
    ('log', 'a log line for a list that loads', LOAD, '  if (stock_rec_load()) { native_log(1, 0, 0, 0, "[TurboRec] ok"); return 1; }\n'),
]


def base_flags():
    spec = importlib.util.spec_from_file_location('rec_guard_host_layout', FW/'tests/host_layout.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.flags()


def run(out, name, source):
    copy = out/name/'rec_guard.c'
    copy.parent.mkdir(parents=True, exist_ok=True)
    copy.write_text(source)
    (copy.parent/'rec_stock.h').write_text((FW/'src/rec-v1/rec_stock.h').read_text())
    exe = out/name/'rec_guard_test'
    subprocess.run([*CC, *base_flags(), '-I', str(FW/'src'), str(FW/'tests/rec_guard_test.c'), str(copy), '-o', str(exe)],
                   check=True)
    return subprocess.run([str(exe)], capture_output=True, text=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--out', type=Path, required=True)
    out = parser.parse_args().out
    out.mkdir(parents=True, exist_ok=True)
    assert not any(out.iterdir()), '--out must be new or empty'
    text = SRC.read_text()
    real = run(out, 'real', text)
    print(real.stdout + real.stderr, end='')
    assert real.returncode == 0 and 'PASS' in real.stdout and 'runtime error' not in real.stderr, 'the real guard failed'
    for rule, what, old, new in BROKEN:
        assert text.count(old) == 1, 'broken copy %r does not apply exactly once' % rule
        r = run(out, 'broken-' + rule, text.replace(old, new))
        assert r.returncode != 0 and 'FAIL rule %s:' % rule in r.stderr, \
            'the test did not notice the broken copy for rule %r (%s): %s' % (rule, what, (r.stdout + r.stderr).strip()[:300])
        print('broken copy %-6s noticed: %s' % (rule, what))
    print('rec_guard_host: PASS (the real guard, %d broken copies noticed)' % len(BROKEN))


if __name__ == '__main__':
    main()
