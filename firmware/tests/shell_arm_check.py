#!/usr/bin/env python3
"""The glasses shell's light ARM check: compiles the three shell sources (src/shell-v1) with build.py's own compile flags
(compile_flags, -Werror included) for the module's target, without a stock image, an image build or a link. Checks:
  - each source compiles (exit 0), so a host-only pass can't hide a call the freestanding headers don't declare;
  - the names the objects leave open pass shell_readonly_test.py's check_names (the read-only list, exactly);
  - no object has a .data or .bss section of its own (the module has none);
  - the stack frames of the shell's functions (-fstack-usage), printed, and none over FRAME_MAX bytes.

  python3 -I firmware/tests/shell_arm_check.py --out <new scratch folder> [--llvm-bin DIR]   (default: Homebrew LLVM)

shell_readonly_test.py's full object check (build.py --compile-only against the stock AP) stays the one the gate runs;
this one is for the builder's quick loop."""
import argparse, importlib.util, subprocess, sys
from pathlib import Path

FW = Path(__file__).resolve().parents[1]
SOURCES = ['shell_codec.c', 'shell_core.c', 'shell_native.c']
FRAME_MAX = 512   # bytes: the dump's dump_job is 512 (REVIEW.md FIX 3); a shell frame above it fails here


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path); module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module); return module


def main():
    p = argparse.ArgumentParser(); p.add_argument('--out', type=Path, required=True)
    p.add_argument('--llvm-bin', type=Path, default=Path('/opt/homebrew/opt/llvm/bin')); a = p.parse_args()
    a.out.mkdir(parents=True, exist_ok=False)
    build = load('shell_arm_build', FW / 'build.py'); ro = load('shell_arm_ro', FW / 'tests/shell_readonly_test.py')
    flags = build.compile_flags(build.load_spec())
    objects = []
    for s in SOURCES:
        o = a.out / (Path(s).stem + '.o')
        r = subprocess.run([str(a.llvm_bin / 'clang'), *flags, '-fstack-usage', '-c', str(FW / 'src/shell-v1' / s), '-o', str(o)],
                           capture_output=True, text=True)
        if r.returncode:
            sys.stderr.write(r.stderr); print('FAIL shell ARM compile: %s (exit %d)' % (s, r.returncode)); return 1
        objects.append(o)
    nm = lambda flag: {x for o in objects for x in subprocess.run([str(a.llvm_bin / 'llvm-nm'), flag, '-j', str(o)],
                                                                   check=True, capture_output=True, text=True).stdout.split()}
    open_names = nm('-u') - nm('--defined-only')
    ro.check_names(open_names)
    for o in objects:
        sections = subprocess.run([str(a.llvm_bin / 'llvm-objdump'), '-h', str(o)], check=True, capture_output=True, text=True).stdout
        for line in sections.splitlines():
            f = line.split()
            if len(f) > 2 and (f[1].startswith('.data') or f[1].startswith('.bss')) and int(f[2], 16):
                print('FAIL shell ARM compile: %s has %s (%d bytes)' % (o.name, f[1], int(f[2], 16))); return 1
    frames = {}
    for o in objects:
        for line in o.with_suffix('.su').read_text().splitlines():
            where, size, kind = line.split('\t'); frames[where.rsplit(':', 1)[-1]] = (int(size), kind)
    big = sorted((n, s) for n, (s, k) in frames.items() if s > FRAME_MAX)
    for n in sorted(frames, key=lambda n: -frames[n][0])[:8]: print('  frame %-22s %4d %s' % (n, *frames[n]))
    if big: print('FAIL shell ARM compile: frames over %d bytes: %s' % (FRAME_MAX, big)); return 1
    print('PASS shell ARM compile: %d sources with build.py flags (-Werror), %d open names all on the read-only list, '
          'no .data/.bss, largest frame %d bytes' % (len(objects), len(open_names), max(s for s, _ in frames.values())))
    return 0


if __name__ == '__main__':
    sys.exit(main())
