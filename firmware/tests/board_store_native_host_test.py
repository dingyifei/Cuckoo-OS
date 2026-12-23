"""The board's stored layout in remote_native.c, in every form firmware_profile.h gives.
global-remote-v1/remote_native.c is compiled for the host with only the 32-bit timer ABI adapted (the replacements of
tests/native_host_test.py, which must still match the production text), in three forms (checked here with the preprocessor):
  device tree    no TIO_EMU_ONLY: TIO_BOARD 1, TIO_BOARD_STORE 1, no trace lines;
  emuOnly tree   TIO_EMU_ONLY 1: the same with the trace lines;
  no board       TIO_BOARD 0, so TIO_BOARD_STORE 0.
tests/board_store_native_test.c (the store, the message family, the files, the last-app memory) runs against the first two,
linked with the real boot guard (tb_guard.c, copied by tests/board_guard_glue_test.py's host_tree).
Each object's defined symbols and strings are checked: the device's has the store and none of its trace text, the one
without the board has nothing of either. The switches for emulator runs (test token, open gate, trace, test strips) must
stop a device tree with their own #error and compile in an emuOnly tree. menu10.c and remote_native.c are also read as a
compiler without the store sees them (#if TIO_BOARD_STORE blocks dropped): no store name is left. Host only: no device, no
emulator.
Usage: python3 -I firmware/tests/board_store_native_host_test.py [--out DIR] [-D NAME[=VALUE]]...
"""
from pathlib import Path
import argparse, importlib.util, re, subprocess, tempfile
FW = Path(__file__).resolve().parents[1]
def load(name):
    spec = importlib.util.spec_from_file_location('m_' + name, FW / 'tests' / (name + '.py'))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m
BOARD_SYMBOLS = ('tio_board_record', 'tio_board_record_prepare', 'tio_board_last_app', 'tio_board_last_app_set')
STORE_SYMBOLS = ('tb_cfg_message',)
STORE_STRINGS = (b'turbo_board_v1_', b'TBS1', b'TBR1', b'TBS:', b'TBR:')
TRACE_STRING = b'[TurboBoard]'
STORE_NAMES = ('tb_cfg', 'TBCfg', 'board_make', 'board_block', 'board_guard', 'board_load', 'board_emit', 'board_file_', 'control_by', 'stock_pref_force_sync',
               'tb_board_paths', 'TB_CFG_', 'board_tick')
# (name, extra defines, TIO_BOARD, TIO_BOARD_STORE): the values firmware_profile.h must give, passed on to remote_native.c
CONFIGS = (('emuOnly', ['-DTIO_EMU_ONLY=1'], 1, 1), ('device', [], 1, 1), ('no board', ['-DTIO_BOARD=0'], 0, 0))
# The switches of an emuOnly tree, each with the start of the #error that must stop it in any other tree.
STRIPS = 'TB_TEST_STRIP and TB_TEST_CLOCKS are for an EMU-ONLY tree only'
EMU_SWITCHES = (('TB_CFG_TEST_TOKEN=1', 'TB_CFG_TEST_TOKEN 1 is for an EMU-ONLY tree only'),
                ('TB_CFG_GATE=0', 'TB_CFG_GATE 0 is for an EMU-ONLY tree only'),
                ('TB_TRACE=1', 'TB_TRACE 1 is for an EMU-ONLY tree only'), ('TB_TEST_STRIP=1', STRIPS), ('TB_TEST_CLOCKS=1', STRIPS))
def strip_blocks(text, macro):
    """The text a compiler with `macro` 0 sees: '#if <macro>' blocks dropped (their '#elif'/'#else' parts kept). Nested
    conditionals inside such a block are counted so the matching '#endif' is found."""
    out, stack = [], []
    for line in text.split('\n'):
        s = line.strip()
        if re.match(r'#\s*if', s):
            stack.append('drop' if re.match(r'#\s*if\s+' + macro + r'\s*$', s) else 'other')
            if stack[-1] == 'drop': continue
        elif re.match(r'#\s*(else|elif)', s) and stack and stack[-1] == 'drop':
            stack[-1] = 'kept'; continue
        elif re.match(r'#\s*endif', s) and stack:
            k = stack.pop()
            if k in ('drop', 'kept'): continue
        if 'drop' in stack: continue
        out.append(line)
    return '\n'.join(out)
def strip_emu_blocks(text):
    """The text without the '#if TIO_EMU_ONLY' blocks."""
    return strip_blocks(text, 'TIO_EMU_ONLY')
def profile_values(cc, extra):
    """TIO_BOARD and TIO_BOARD_STORE as firmware_profile.h defines them under the given defines (preprocessor only)."""
    r = subprocess.run(cc + extra + ['-E', '-dM', '-include', str(FW / 'src/firmware_profile.h'), '-x', 'c', '/dev/null'],
                       capture_output=True, text=True, check=True).stdout
    vals = dict(re.findall(r'^#define (TIO_BOARD(?:_STORE)?) (\S+)$', r, re.M))
    return int(vals['TIO_BOARD']), int(vals['TIO_BOARD_STORE'])
def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--out', type=Path)
    ap.add_argument('-D', dest='defines', action='append', default=[], help='an extra define for the emuOnly build of the store test (a switch variant)')
    args = ap.parse_args()
    native = load('native_host_test'); layout = load('host_layout')
    with tempfile.TemporaryDirectory(prefix='board-store-native-') as tmp:
        out = args.out or Path(tmp); out.mkdir(parents=True, exist_ok=True)
        source = (FW / 'src/global-remote-v1/remote_native.c').read_text()
        for old, new in native.REPLACEMENTS.items():
            assert old in source, 'host ABI shim no longer matches production: ' + old
            source = source.replace(old, new)
        (out / 'remote_native_host.inc').write_text(source)
        cc = ['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', *layout.flags(),
              '-I', str(out), '-I', str(FW / 'src/global-remote-v1'), '-I', str(FW / 'src')]
        deps = [str(FW / 'src/global-remote-v1/remote.c'), str(FW / 'src/global-remote-v1/lang_flag.c'),
                str(FW / 'src/global-remote-v1/lang_store.c'), str(FW / 'src/menu-grid-v2/tile_config.c'),
                str(FW / 'src/diagnostics-v1/knob_calibration.c'), str(FW / 'src/diagnostics-v1/diagnostics.c')]
        san = ['-fsanitize=address,undefined', '-fno-sanitize-recover=undefined']
        for name, extra, board, store in CONFIGS:
            got = profile_values(cc, extra)
            assert got == (board, store), ('firmware_profile.h', name, got)
            print('firmware_profile.h %s: TIO_BOARD %d, TIO_BOARD_STORE %d' % (name, board, store))
        glue = Path(tmp) / 'guard'
        glue.mkdir()   # the guard beside its host timer layout: an object of its own, without the tree's base flags
        subprocess.run(['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', *san, '-I', str(glue), '-c',
                        str(load('board_guard_glue_test').host_tree(glue)), '-o', str(out / 'tb_guard_host.o')], check=True)
        flags = {name: extra + ['-DTIO_BOARD=%d' % board, '-DTIO_BOARD_STORE=%d' % store] for name, extra, board, store in CONFIGS}
        # The store in both trees that have it; the switch variant's defines go to the emuOnly one.
        for name, more in (('emuOnly', ['-DTIO_RELEASE_LABEL="EMU-ONLY-TEST"'] + ['-D' + d for d in args.defines]), ('device', [])):
            exe = out / ('board-store-native-test-' + name)
            subprocess.run(cc + san + flags[name] + more + [str(FW / 'tests/board_store_native_test.c'), *deps, str(out / 'tb_guard_host.o'), '-o', str(exe)], check=True)
            print(name + ' tree:', end=' ', flush=True)
            subprocess.run([str(exe)], check=True)
        (out / 'tu.c').write_text('static void (*host_timer_callback(void *))(void *);static void *host_timer_user(void *);\n'
                                  '#include "remote_native_host.inc"\n'
                                  'static void (*host_timer_callback(void *p))(void *){return (void (*)(void *))p;}\n'
                                  'static void *host_timer_user(void *p){return p;}\n')
        # An emulator switch stops a device tree with its own #error and compiles in an emuOnly tree.
        for switch, error in EMU_SWITCHES:
            for name in ('device', 'emuOnly'):
                r = subprocess.run(cc + flags[name] + ['-D' + switch, '-fsyntax-only', str(out / 'tu.c')], capture_output=True, text=True)
                errors = re.findall(r'error: "?(.*)', r.stderr)
                if name == 'emuOnly': assert r.returncode == 0, (switch, 'does not compile in an emuOnly tree', r.stderr[-2000:])
                else: assert r.returncode and errors and all(e.startswith(error) for e in errors), (switch, 'in a device tree', errors)
        print('emulator switches: %s: refused in a device tree, compiled in an emuOnly tree' % ', '.join(s for s, _ in EMU_SWITCHES))
        # Each configuration's object: its defined symbols and its strings.
        seen = {}
        for name, extra, board, store in CONFIGS:
            obj = out / ('remote_native_%s.o' % name.replace(' ', '_'))
            subprocess.run(cc + flags[name] + ['-c', str(out / 'tu.c'), '-o', str(obj)], check=True)
            syms = subprocess.run(['nm', str(obj)], capture_output=True, text=True, check=True).stdout
            defined = {l.split()[-1].lstrip('_') for l in syms.splitlines() if len(l.split()) == 3 and l.split()[1] in 'TtDdSsBb'}
            want_board = list(BOARD_SYMBOLS) if board else []
            want_store = list(STORE_SYMBOLS) if store else []
            has_board = [s for s in BOARD_SYMBOLS if s in defined]
            has_store = [s for s in STORE_SYMBOLS if s in defined]
            assert has_board == want_board and has_store == want_store, (name, has_board, has_store)
            store_local = sorted(s for s in defined if any(s.startswith(k) for k in ('board_', 'tb_cfg', 'tb_board')))
            assert bool(store_local) == bool(store), (name, store_local)
            blob = obj.read_bytes()
            strings = [s.decode() for s in STORE_STRINGS if s in blob]
            seen[name] = strings
            assert bool(strings) == bool(store), (name, strings)
            assert (TRACE_STRING in blob) == (name == 'emuOnly'), (name, 'the trace text is in an emuOnly tree only')
            print('remote_native.c %s: board symbols %s; store symbols %s; store statics %s; store strings %s' % (
                name, ', '.join(has_board) or 'none', ', '.join(has_store) or 'none', ', '.join(store_local) or 'none',
                ', '.join(strings) or 'none'))
        # The compiler turns some of the short tags into numbers; the paths and the request's tag stay text, and the reply's tag is
        # what the store test decodes. Both trees must hold the same set.
        assert seen['device'] == seen['emuOnly'] and {'turbo_board_v1_', 'TBS1', 'TBS:'} <= set(seen['device']), seen
        # menu10.c and remote_native.c as a compiler without the store sees them: no store name left.
        for rel in ('src/music-runtime-v1/menu10.c', 'src/global-remote-v1/remote_native.c'):
            text = strip_blocks((FW / rel).read_text(), 'TIO_BOARD_STORE')
            left = [w for w in STORE_NAMES if w in text]
            assert not left, (rel, left)
            assert 'TIO_EMU_ONLY' not in (FW / rel).read_text(), (rel, 'the store is guarded by TIO_BOARD_STORE, not TIO_EMU_ONLY')
            print('%s without TIO_BOARD_STORE: no store name' % rel)
    print('board_store_native_host_test: PASS')
if __name__ == '__main__':
    main()
