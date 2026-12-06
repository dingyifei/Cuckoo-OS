"""EMU-ONLY board stage 4a (BUILD-STAGE4.md A10 items 6 and 9): run tests/board_store_native_test.c against
global-remote-v1/remote_native.c compiled with TIO_EMU_ONLY=1, with only the 32-bit timer ABI adapted for the host (the
replacements of tests/native_host_test.py, which must still match the production text), and check that the same file
compiled without TIO_EMU_ONLY (a release tree) defines none of stage 4a's symbols, and that menu10.c calls tb_cfg_message
only inside #if TIO_EMU_ONLY. Host only: no device, no emulator.
Usage: python3 -I firmware/tests/board_store_native_host_test.py [--out DIR]
"""
from pathlib import Path
import argparse, importlib.util, re, subprocess, tempfile
FW = Path(__file__).resolve().parents[1]
def load(name):
    spec = importlib.util.spec_from_file_location('m_' + name, FW / 'tests' / (name + '.py'))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m
STAGE4A_SYMBOLS = ('tio_board_record', 'tio_board_record_prepare', 'tb_cfg_message')
def strip_emu_blocks(text):
    """The text a compiler without TIO_EMU_ONLY sees: '#if TIO_EMU_ONLY' blocks dropped (their '#else' parts kept). Nested
    conditionals inside such a block are counted so the matching '#endif' is found."""
    out, stack = [], []
    for line in text.split('\n'):
        s = line.strip()
        if re.match(r'#\s*if', s):
            stack.append('emu' if re.match(r'#\s*if\s+TIO_EMU_ONLY\s*$', s) else 'other')
            if stack[-1] == 'emu': continue
        elif re.match(r'#\s*else', s) and stack and stack[-1] == 'emu':
            stack[-1] = 'emu-else'; continue
        elif re.match(r'#\s*endif', s) and stack:
            k = stack.pop()
            if k in ('emu', 'emu-else'): continue
        if 'emu' in stack: continue
        out.append(line)
    return '\n'.join(out)
def main():
    ap = argparse.ArgumentParser(); ap.add_argument('--out', type=Path)
    ap.add_argument('-D', dest='defines', action='append', default=[], help='an extra define for the test build (a switch variant)')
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
        exe = out / 'board-store-native-test'
        subprocess.run(cc + ['-D' + d for d in args.defines] + ['-fsanitize=address,undefined', '-fno-sanitize-recover=undefined', '-DTIO_EMU_ONLY=1',
                             '-DTIO_RELEASE_LABEL="EMU-ONLY-TEST"', str(FW / 'tests/board_store_native_test.c'),
                             str(FW / 'src/global-remote-v1/remote.c'), str(FW / 'src/global-remote-v1/lang_flag.c'),
                             str(FW / 'src/global-remote-v1/lang_store.c'), str(FW / 'src/menu-grid-v2/tile_config.c'),
                             str(FW / 'src/diagnostics-v1/knob_calibration.c'), str(FW / 'src/diagnostics-v1/diagnostics.c'),
                             '-o', str(exe)], check=True)
        subprocess.run([str(exe)], check=True)
        # A release tree: the same file without TIO_EMU_ONLY defines none of 4a's symbols; with it, all three.
        for emu in (False, True):
            obj = out / ('remote_native_%s.o' % ('emu' if emu else 'release'))
            (out / 'tu.c').write_text('static void (*host_timer_callback(void *))(void *);static void *host_timer_user(void *);\n'
                                      '#include "remote_native_host.inc"\n'
                                      'static void (*host_timer_callback(void *p))(void *){return (void (*)(void *))p;}\n'
                                      'static void *host_timer_user(void *p){return p;}\n')
            subprocess.run(cc + (['-DTIO_EMU_ONLY=1'] if emu else []) + ['-c', str(out / 'tu.c'), '-o', str(obj)], check=True)
            syms = subprocess.run(['nm', '-g', str(obj)], capture_output=True, text=True, check=True).stdout
            defined = {l.split()[-1].lstrip('_') for l in syms.splitlines() if ' T ' in l}
            has = [s for s in STAGE4A_SYMBOLS if s in defined]
            assert has == (list(STAGE4A_SYMBOLS) if emu else []), ('emu' if emu else 'release', has)
            print('remote_native.c %s: stage 4a symbols defined: %s' % ('TIO_EMU_ONLY=1' if emu else 'no TIO_EMU_ONLY', ', '.join(has) or 'none'))
        # menu10.c and remote_native.c as a release compiler sees them: no 4a name left outside #if TIO_EMU_ONLY.
        for rel in ('src/music-runtime-v1/menu10.c', 'src/global-remote-v1/remote_native.c'):
            text = strip_emu_blocks((FW / rel).read_text())
            left = [w for w in ('tb_cfg', 'TBCfg', 'tio_board_record', 'board_block', 'control_by', 'stock_pref_force_sync', 'tb_board_paths') if w in text]
            assert not left, (rel, left)
            print('%s without TIO_EMU_ONLY: no stage 4a name' % rel)
    print('board_store_native_host_test: PASS')
if __name__ == '__main__':
    main()
