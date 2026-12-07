"""TMG23 (Phase C rounds 1 to 3, S1, R2-C1, C3-S1): the committed tree builds the board with no fault injection. Host only,
no device.

TB_INJECT (board-emu-v2/tb_switches.h) is the one board test switch a device tree does not refuse, so the fault-injection
twins differ from the release only by that switch. This test does not match spellings. It preprocesses every compile unit
the build compiles (build-inputs.json sources and extras) with the build's own compile flags (build.py compile_flags, the
list build() uses), keeping every #define and #undef in order (-E -dD), and requires for each unit:
- the only TB_INJECT/TB_INJ directives are exactly "#define TB_INJECT 0" and "#define TB_INJ(k) (TB_INJECT == (k))",
  once each, with no #undef (or none at all, in a unit that does not include tb_switches.h);
- the number of TB_INJ sites in the files the unit reads (comments and strings blanked) equals the number of
  "(0 == (k))" expansions in its output, and no file but tb_switches.h names TB_INJECT;
and over the whole build, exactly one site for each twin k = 1..max (max from tb_switches.h's range check).
It then plants 15 changes in scratch copies of the firmware tree and requires the check to catch each: round 3's ten
(a line splice, a digraph, a form feed, a // comment holding "/*", a .def include, an include from tests/, a build.py
flag, a string holding "/*", a splice after '#', a widened TB_INJ in tb_switches.h), round 2's three, and a mid-file
#undef/#define pair that sets TB_INJECT back to 0 after the sites, and a site swallowed by a macro (caught by the site
count alone). An unplanted copy must pass, and no plant may be caught by a preprocessing error. The twins are built from scratch copies with
-DTB_INJECT=N.

Usage: python3 -I firmware/tests/board_release_switches_test.py
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import importlib.util, json, os, re, shutil, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
WANT = ['#define TB_INJECT 0', '#define TB_INJ(k) (TB_INJECT == (k))']
DIRECTIVE = re.compile(r'^\s*#\s*(define|undef)\s+(TB_INJ|TB_INJECT)\b.*$', re.M)
EXPANSION = re.compile(r'\(0 == \((\d+)\)\)')
MARKER = re.compile(r'^# \d+ "([^"]+)"', re.M)
SWITCHES = 'src/board-emu-v2/tb_switches.h'


def load_build(root):
    spec = importlib.util.spec_from_file_location('switches_build_%d' % id(root), root / 'build.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def blank(text):
    """Line splices joined, then comments, string and character literals blanked (newlines kept)."""
    text = text.replace('\\\r\n', '').replace('\\\n', '')
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if text.startswith('//', i):
            j = text.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i)); i = j
        elif text.startswith('/*', i):
            j = text.find('*/', i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r'[^\n]', ' ', text[i:j])); i = j
        elif c in '"\'':
            j = i + 1
            while j < n and text[j] != c and text[j] != '\n':
                j += 2 if text[j] == '\\' else 1
            j = min(j + 1, n)
            out.append(c + ' ' * max(0, j - i - 2) + (c if j - i >= 2 else '')); i = j
        else:
            out.append(c); i += 1
    return ''.join(out)


def check(root):
    """The check above on the tree at root (root = a firmware directory). Returns (failures, sites by k)."""
    build = load_build(root)
    spec = json.loads((root / 'build-inputs.json').read_text())
    flags = build.compile_flags(spec)
    units = [root / 'src' / r['source'] for r in spec['sources']] + [root / r['path'] for r in spec['extras']]
    rootr = root.resolve()
    raw_cache = {}

    def raw(path):
        if path not in raw_cache:
            t = blank(path.read_text(errors='replace'))
            raw_cache[path] = (len(re.findall(r'\bTB_INJ\s*\(', t)), len(re.findall(r'\bTB_INJECT\b', t)))
        return raw_cache[path]

    def one(unit):
        fails = []
        p = subprocess.run(['cc', '-E', '-dD', '-w', *flags, str(unit)], capture_output=True, text=True, cwd=root)
        rel = unit.relative_to(root).as_posix()
        if p.returncode:
            return ['%s does not preprocess with the build flags: %s' % (rel, p.stderr.strip()[:300])], []
        directives = [m.group(0).strip() for m in DIRECTIVE.finditer(p.stdout)]
        if directives and directives != WANT:
            fails.append('%s: TB_INJ directives %s, want exactly %s' % (rel, directives, WANT))
        body = DIRECTIVE.sub('', p.stdout)
        ks = [int(k) for k in EXPANSION.findall(body)]
        files = set()
        for f in MARKER.findall(p.stdout):
            q = Path(f) if os.path.isabs(f) else (root / f)
            try:
                q = q.resolve()
                q.relative_to(rootr)
            except (ValueError, OSError):
                continue
            if q.is_file():
                files.add(q)
        sites = names = 0
        for q in sorted(files):
            if q.relative_to(rootr).as_posix() == SWITCHES:
                continue
            s, nm = raw(q)
            sites += s; names += nm
            if nm:
                fails.append('%s names TB_INJECT (read by %s): only tb_switches.h may' % (q.relative_to(rootr).as_posix(), rel))
        if sites != len(ks):
            fails.append('%s: %d TB_INJ sites in the files it reads, %d expand to (0 == (k))' % (rel, sites, len(ks)))
        return fails, ks

    fails, ks = [], []
    with ThreadPoolExecutor(max_workers=8) as pool:
        for f, k in pool.map(one, units):
            fails += f; ks += k
    sw = (root / SWITCHES).read_text()
    m = re.search(r'TB_INJECT > (\d+)', sw)
    top = int(m.group(1)) if m else 0
    if sorted(ks) != list(range(1, top + 1)):
        fails.append('the build expands TB_INJ sites %s, want one site for each twin 1..%d' % (sorted(ks), top))
    if not re.search(r'#ifndef TB_INJECT\s*\n#define TB_INJECT 0\s*\n#endif', sw):
        fails.append('tb_switches.h: the default is not "#ifndef TB_INJECT / #define TB_INJECT 0 / #endif"')
    return fails, ks, len(units)


def main():
    fails, ks, n = check(FW)
    for f in fails:
        print('FAIL ' + f)
    if fails:
        sys.exit(1)
    print('  %d compile units with build.py compile_flags: TB_INJECT 0 and TB_INJ exactly as defined, no #undef; %d sites, one for each '
          'twin 1..%d, each expanded to (0 == (k))' % (n, len(ks), len(ks)))
    before = '#include "board.h"'
    B = 'src/board-emu-v2/board.c'
    plants = [
        ('B1 line splice', B, lambda s: s.replace(before, '#define \\\nTB_INJECT 1\n' + before, 1), None),
        ('B2 digraph', B, lambda s: s.replace(before, '%:define TB_INJECT 2\n' + before, 1), None),
        ('B3 form feed', B, lambda s: s.replace(before, '#define\fTB_INJECT 3\n' + before, 1), None),
        ('B4 // comment holding /*', B, lambda s: s.replace(before, '// docs in src/*.h\n#define TB_INJECT 4\n/* end */\n' + before, 1), None),
        ('B5 .def include', B, lambda s: s.replace(before, '#include "tb_inj.def"\n' + before, 1),
         ('src/board-emu-v2/tb_inj.def', '#define TB_INJECT 5\n')),
        ('B6 include from tests/', B, lambda s: s.replace(before, '#include "../../tests/tb_inj.h"\n' + before, 1),
         ('tests/tb_inj.h', '#define TB_INJECT 6\n')),
        ('B7 build.py flag', 'build.py', lambda s: s.replace("'-DTD_FREESTANDING=1',", "'-DTD_FREESTANDING=1','-DTB_'+'INJECT=7',", 1), None),
        ('B8 string holding /*', B, lambda s: s.replace(before, 'static const char d[] __attribute__((unused)) = "src/*";\n#define TB_INJECT 8\n' + before, 1), None),
        ('B9 splice after #', B, lambda s: s.replace(before, '#\\\ndefine TB_INJECT 9\n' + before, 1), None),
        ('B10 widened TB_INJ', SWITCHES, lambda s: s.replace('#define TB_INJ(k) (TB_INJECT == (k))', '#define TB_INJ(k) (TB_INJECT == (k) || (k) == 4)', 1), None),
        ('R2a tb_live.h first line', 'src/board-emu-v2/tb_live.h', lambda s: '#define TB_INJECT 12\n' + s, None),
        ('R2b board.c before board.h', B, lambda s: s.replace(before, '#define TB_INJECT 1\n' + before, 1), None),
        ('R2c TB_INJ redefined in tb_check.h', 'src/board-emu-v2/tb_check.h', lambda s: s + '\n#undef TB_INJ\n#define TB_INJ(k) ((k)==13)\n', None),
        ('S1 a site dropped inside a macro', B, lambda s: s.replace('t->timer=TB_INJ(4)?', 't->timer=TB_DROP(TB_INJ(4))?', 1).replace(before, '#define TB_DROP(x) 0\n' + before, 1), None),
        ('B11 mid-file pair', B, lambda s: s.replace('static void tick(', '#undef TB_INJECT\n#define TB_INJECT 4\nstatic void tick(', 1)
         + '\n#undef TB_INJECT\n#define TB_INJECT 0\n', None),
    ]
    caught = []
    with tempfile.TemporaryDirectory(prefix='tb-inj-mut-') as tmp:
        def copy(name):
            root = Path(tmp) / re.sub(r'\W+', '_', name)
            shutil.copytree(FW, root, ignore=shutil.ignore_patterns('__pycache__', 'tests', 'toolchain'))
            (root / 'tests').mkdir()
            return root
        control = copy('control')
        f, _, _ = check(control)
        if f:
            print('FAIL the unplanted scratch copy does not pass: %s' % f[:3]); sys.exit(1)
        print('  the unplanted scratch copy passes')
        for name, rel, plant, extra in plants:
            root = copy(name)
            target = root / rel
            text = target.read_text()
            after = plant(text)
            if after == text:
                print('FAIL plant %s did not apply' % name); sys.exit(1)
            target.write_text(after)
            if extra:
                (root / extra[0]).write_text(extra[1])
            f, _, _ = check(root)
            if not f:
                print('FAIL plant %s: the check passed' % name); sys.exit(1)
            if any('does not preprocess' in x for x in f):   # each plant is valid C: caught by the rule, not by an error
                print('FAIL plant %s: the copy does not preprocess: %s' % (name, f[0][:300])); sys.exit(1)
            caught.append(name.split()[0])
            print('  caught %-36s %s' % (name + ':', f[0][:150]))
    print('board_release_switches_test: PASS (every compile unit, with the build\'s own flags, has TB_INJECT 0 and the exact TB_INJ, '
          'and each of the %d twin sites expands to (0 == (k)); %d planted bypasses caught: %s)' % (len(ks), len(caught), ' '.join(caught)))


if __name__ == '__main__':
    main()
