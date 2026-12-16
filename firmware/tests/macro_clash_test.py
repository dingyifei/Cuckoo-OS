#!/usr/bin/env python3
"""Check object macros against earlier constants and live defines, one Clang TU at a time.
Run with python3 -I -B firmware/tests/macro_clash_test.py. No stock image or link.
"""
import os
import re
import runpy
import subprocess
import sys
import tempfile
from pathlib import Path

MARK = re.compile(r'# (\d+) "([^"]+)"(.*)')
DIRECTIVE = re.compile(r'#(define|undef) (\w+)(.*)')
DECL = re.compile(r"\b(EnumConstantDecl|VarDecl) .*? (\w+) '([^']+)'(.*)")


def clashes(root, unit, flags, clang='clang'):
    def run(*mode):
        cmd = [clang, *flags, '-Wno-error=macro-redefined', *mode, unit]
        return subprocess.check_output(cmd, cwd=root, text=True)

    # -dD keeps actual order and evaluates conditionals. Only project definitions
    # and build defines are in scope, not private definitions in system headers.
    active, prior, candidates, errors = {}, set(), {}, set()
    local = False
    for line in run('-E', '-dD').splitlines():
        if line.startswith('# '):
            mark = MARK.fullmatch(line)
            if mark:
                n, path, flags_text = mark.groups()
                number = int(n)
                local = '3' not in flags_text.split() and (path == '<command line>' or not path.startswith('<'))
            continue
        if not local:
            continue
        label = Path(path)
        if label.is_absolute() and label.is_relative_to(root):
            path = str(label.relative_to(root))
        loc = f'{path}:{number}'
        number += 1
        directive = DIRECTIVE.fullmatch(line)
        if not directive:
            if not line.startswith('#'):
                prior.update(re.findall(r'\b[A-Za-z_]\w*', line))
            continue
        action, name, value = directive.groups()
        if action == 'undef':
            active.pop(name, None)
            continue
        obj = not value.startswith('(')
        if name in active:
            prev, old, was_obj = active[name]
            if (obj or was_obj) and (value != old or obj != was_obj):
                errors.add(f'{name}: {prev} defines {old!r}, {loc} defines {value!r}')
        active[name] = (loc, value, obj)
        if obj and name in prior:
            candidates[name] = loc
    # Equal enum/const values are still a clash: the declarations can diverge.
    # Tokens alone cannot distinguish a declaration from e.g. an array bound.
    if candidates and not unit.endswith('.S'):
        for line in run('-fsyntax-only', '-Xclang', '-ast-dump').splitlines():
            if 'EnumConstantDecl ' not in line and 'VarDecl ' not in line:
                continue
            match = DECL.search(line)
            if match:
                kind, name, typ, tail = match.groups()
                if name in candidates and (kind == 'EnumConstantDecl' or
                        ('static' in tail.split() and re.search(r'\bconst\b', typ + tail))):
                    errors.add(f'{name}: {candidates[name]} masks {kind}')
    return sorted(errors)


def firmware(root, tmp):
    build = runpy.run_path(str(root / 'build.py'))
    spec = build['load_spec']()
    flags = build['compile_flags'](spec)
    asset = build['sha'](build['animation_asset']().read_bytes())
    _, digest = build['build_input_identity'](spec, spec['toolchain'], flags, asset)
    stamp = tmp / 'tmg4-identity.h'
    stamp.write_text(build['stamp_text'](digest))
    flags += ['-include', str(stamp)]
    for unit in build['unit_paths'](spec):
        if unit.startswith('src/'):
            yield unit, flags


def main():
    if len(sys.argv) > 2:
        raise SystemExit('usage: macro_clash_test.py [firmware-directory]')
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory() as tmp:
        units = list(firmware(root, Path(tmp)))
        if not units:
            raise SystemExit('no manifest units')
        count = 0
        for unit, flags in units:
            for issue in clashes(root, unit, flags, os.environ.get('CLANG', 'clang')):
                print(f'{unit}: {issue}')
                count += 1
        print(f'{len(units)} units; macro clashes: {count}')
        return int(count != 0)


if __name__ == '__main__':
    sys.exit(main())
