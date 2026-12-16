"""TMG23 (Phase C rounds 1 to 4: S1, R2-C1, C3-S1, the round 4 rulings): the committed tree builds the board with no fault
injection, and an injection cannot slip into a release build by accident. Host only, no device.

The guarantee is in the compiler (board-emu-v2/tb_switches.h, round 4): a nonzero TB_INJECT compiles only in an emuOnly
tree or in a build.py --inject-twin N build (-DTB_INJECT=N -DTB_INJECT_TWIN=N, an INJECT-named ZIP, never a repin). The
header refuses anything else with #error, and every TB_INJ(k) site carries a negative-size array whenever the switch is not
allowed at that point, so a TB_INJECT defined or changed after the header is refused at the site.

This test runs in the pinned toolchain container (toolchain/run.sh, clang in /opt/llvm/bin, a clean environment); without
the container it fails, it never falls back to the host compiler. It checks:
1. Every compile unit of build-inputs.json sources and extras, preprocessed (-E -dD) with build()'s full flags: compile_flags
   plus the identity stamp (-include tmg4-identity.h, written with build.py's stamp_text from the identity build() takes):
   - the only TB_INJECT/TB_INJ directives are exactly "#define TB_INJECT 0" and the guarded TB_INJ definition, with no
     #undef (or none, in a unit that does not include tb_switches.h);
   - no file the unit reads but tb_switches.h names TB_INJECT;
   - every TB_INJ site the unit's files hold expands to the guarded release form ((0 == (k)) + 0 * sizeof(char[...1...]));
   and over the build: one guarded site per twin 1..13, and their number equals the TB_INJ use sites a plain text scan of
   firmware/src and firmware/include finds (a new site without the guard fails).
2. The refusals: build.py's check_inject refuses the twin pair under a release label and TB_INJECT without its
   allow-define; twin_label refuses a non-release label; build() refuses --inject-twin on a repin; the compiler refuses
   board.c with -DTB_INJECT=3 alone or with a mismatched TB_INJECT_TWIN, and compiles it as the twin pair.
3. Plants in scratch copies of the firmware tree (the unplanted copy must pass): rounds 1 to 3's fifteen and round 4's
   stamp-guarded include (A1) and __clang_major__ guard (A8). Each must be caught by a rule above or refused by the guard
   (the tb_switches.h #error under -E), never by an unrelated error; the test also reports how the pinned compiler treats
   each planted board.c (the #error, the site guard, or compiled).
Out of scope by the manager's round 4 ruling: deliberate concealment (push_macro/pop_macro, pasted names, headers outside
the tree, symlinks). Also not checked, and still for human review: the code around a site, e.g. (TB_INJ(4)||1).

TMG23 knob paging adds the card features' test switch TIO_HOLD_FAULT_TEST (src/notif-v1/notif_card_up.h) with the same
checks and its own mutations, run in the same container with the same full flags (rule 4 below). Since the wheel hold
(tmg23n(8)) a second file tests it (lock_native.c, fault point 1, beside notif_scroll.c's point 2), and since the tweaks
integration a third (notif_card.c, point 3, the card's Gfault-card point), so every file that names the switch must
include notif_card_up.h before it names it: a file that tested the switch without the header would take a -D value past
the header's emuOnly #error.
4. TIO_HOLD_FAULT_TEST: notif_card_up.h preprocessed with build()'s full flags gives 0; build.py, build-inputs.json,
   firmware_profile.h and stock_layout.h do not name it; the header holds its one #ifndef default of 0; no other source
   or header under src or include defines or undefines it; every .c file that names it includes notif_card_up.h first;
   lock_native.c, notif_scroll.c and notif_card.c still test it (fault points 1, 2, 3); and seven plants (a second define
   in lock_native.c, a default of 1, the name in build-inputs.json, lock_native.c or notif_card.c without the header, the
   hold's or the card's fault point gone) are each caught by the rule meant for it.

Usage: python3 -I firmware/tests/board_release_switches_test.py            (runs itself in the toolchain container)
       python3 -I firmware/tests/board_release_switches_test.py --llvm-bin /opt/llvm/bin   (inside the container)
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import argparse, hashlib, importlib.util, json, os, re, shutil, subprocess, sys, tempfile

FW = Path(__file__).resolve().parents[1]
SWITCHES = 'src/board-emu-v2/tb_switches.h'
GUARD_DEF = '#define TB_INJ(k) ((TB_INJECT == (k)) + 0 * (int)sizeof(char[TB_INJ_ALLOWED ? 1 : -1]))'
WANT = ['#define TB_INJECT 0', GUARD_DEF]
DIRECTIVE = re.compile(r'^\s*#\s*(define|undef)\s+(TB_INJ|TB_INJECT)\b.*$', re.M)
GUARDED = re.compile(r'\(\(0 == \((\d+)\)\) \+ 0 \* \(int\)sizeof\(char\[\(0 == 0 \|\| 0 \|\| 0 == 0\) \? 1 : -1\]\)\)')
MARKER = re.compile(r'^# \d+ "([^"]+)"', re.M)
GUARD_ERROR = 'TB_INJECT is nonzero in a tree that is not emuOnly and not a build.py --inject-twin build of that N'
CLEAN_ENV = {'PATH': '/usr/bin:/bin', 'HOME': '/tmp', 'LC_ALL': 'C'}   # no CPATH, CCC_OVERRIDE_OPTIONS or the like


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


def full_flags(root, llvm, stamp_dir):
    """build()'s flags for the tree at root: compile_flags plus the identity stamp, written the way build() writes it."""
    build = load_build(root)
    spec = json.loads((root / 'build-inputs.json').read_text())
    flags = build.compile_flags(spec)
    versions = {'clang': subprocess.run([str(llvm / 'clang'), '--version'], capture_output=True, text=True, env=CLEAN_ENV,
                                        check=True).stdout.splitlines()[0],
                'lld': subprocess.run([str(llvm / 'ld.lld'), '--version'], capture_output=True, text=True, env=CLEAN_ENV,
                                      check=True).stdout.splitlines()[0]}
    asset = hashlib.sha256(build.animation_asset().read_bytes()).hexdigest()
    _, identity_sha = build.build_input_identity(spec, versions, flags, asset)
    stamp = stamp_dir / 'tmg4-identity.h'
    stamp.write_text(build.stamp_text(identity_sha))
    return build, spec, flags + ['-include', str(stamp)]


def text_sites(root):
    """TB_INJ use sites by a plain text scan (comments and strings blanked) of firmware/src and firmware/include."""
    n = 0
    for base in ('src', 'include'):
        for p in sorted((root / base).rglob('*')):
            if p.is_file() and p.suffix in ('.c', '.h', '.inc', '.S') and p.relative_to(root).as_posix() != SWITCHES:
                n += len(re.findall(r'\bTB_INJ\s*\(', blank(p.read_text(errors='replace'))))
    return n


def check(root, llvm):
    """Rule 1 on the tree at root (a firmware directory). Returns (failures, the k of every guarded site, unit count)."""
    with tempfile.TemporaryDirectory(prefix='tb-stamp-') as sd:
        _, spec, flags = full_flags(root, llvm, Path(sd))
        units = [root / 'src' / r['source'] for r in spec['sources']] + [root / r['path'] for r in spec['extras']]
        rootr = root.resolve()
        cache = {}

        def raw(path):
            if path not in cache:
                t = blank(path.read_text(errors='replace'))
                cache[path] = (len(re.findall(r'\bTB_INJ\s*\(', t)), len(re.findall(r'\bTB_INJECT\b', t)))
            return cache[path]

        def one(unit):
            rel = unit.relative_to(root).as_posix()
            p = subprocess.run([str(llvm / 'clang'), '-E', '-dD', '-w', *flags, str(unit)], capture_output=True, text=True,
                               cwd=root, env=CLEAN_ENV)
            if p.returncode:
                if GUARD_ERROR in p.stderr:
                    return ['%s: refused by the tb_switches.h guard (#error) under the build flags' % rel], []
                return ['%s does not preprocess with the build flags: %s' % (rel, p.stderr.strip()[:300])], []
            fails = []
            directives = [m.group(0).strip() for m in DIRECTIVE.finditer(p.stdout)]
            if directives and directives != WANT:
                fails.append('%s: TB_INJ directives %s, want exactly %s' % (rel, directives, WANT))
            body = '\n'.join(l for l in p.stdout.splitlines() if not l.lstrip().startswith('#'))
            ks = [int(k) for k in GUARDED.findall(body)]
            files = set()
            for f in MARKER.findall(p.stdout):
                q = Path(f) if os.path.isabs(f) else (root / f)
                try:
                    q = q.resolve(); q.relative_to(rootr)
                except (ValueError, OSError):
                    continue
                if q.is_file():
                    files.add(q)
            sites = 0
            for q in sorted(files):
                if q.relative_to(rootr).as_posix() == SWITCHES:
                    continue
                s, nm = raw(q)
                sites += s
                if nm:
                    fails.append('%s names TB_INJECT (read by %s): only tb_switches.h may' % (q.relative_to(rootr).as_posix(), rel))
            if sites != len(ks):
                fails.append('%s: %d TB_INJ sites in the files it reads, %d expand to the guarded release form' % (rel, sites, len(ks)))
            return fails, ks

        fails, ks = [], []
        with ThreadPoolExecutor(max_workers=8) as pool:
            for f, k in pool.map(one, units):
                fails += f; ks += k
    sw = (root / SWITCHES).read_text()
    m = re.search(r'TB_INJECT > (\d+)', sw)
    top = int(m.group(1)) if m else 0
    if sorted(ks) != list(range(1, top + 1)):
        fails.append('the build expands guarded TB_INJ sites %s, want one for each twin 1..%d' % (sorted(ks), top))
    n = text_sites(root)
    if n != len(ks):
        fails.append('a plain text scan finds %d TB_INJ use sites, the build expands %d guarded ones' % (n, len(ks)))
    return fails, ks, len(units)


def compiles(root, llvm, extra, unit='src/board-emu-v2/board.c'):
    """(ok, stderr) of the pinned compiler on unit with build()'s full flags plus extra (syntax only)."""
    with tempfile.TemporaryDirectory(prefix='tb-stamp-') as sd:
        _, _, flags = full_flags(root, llvm, Path(sd))
        p = subprocess.run([str(llvm / 'clang'), '-fsyntax-only', *flags, *extra, str(root / unit)], capture_output=True,
                           text=True, cwd=root, env=CLEAN_ENV)
    return p.returncode == 0, p.stderr


def refusals(llvm):
    fails = []
    build = load_build(FW)
    spec = json.loads((FW / 'build-inputs.json').read_text())
    label = build.release_label()
    flags = build.compile_flags(spec)

    def refused(fn):
        try:
            fn()
        except AssertionError:
            return True
        return False
    if not refused(lambda: build.check_inject(flags + ['-DTB_INJECT=3', '-DTB_INJECT_TWIN=3'], label)):
        fails.append('check_inject accepted the twin pair under the release label %s' % label)
    if not refused(lambda: build.check_inject(flags + ['-DTB_INJECT=3'], build.twin_label(label, 3))):
        fails.append('check_inject accepted TB_INJECT without its allow-define')
    if not refused(lambda: build.check_inject(flags + ['-DTB_INJECT=3', '-DTB_INJECT_TWIN=4'], build.twin_label(label, 3))):
        fails.append('check_inject accepted a mismatched allow-define')
    if build.check_inject(build.compile_flags(spec, 3), build.twin_label(label, 3)) != 3:
        fails.append('check_inject does not accept the twin 3 flags under the twin label')
    if not refused(lambda: build.twin_label('EMU-ONLY-X', 3)) or not refused(lambda: build.twin_label(label, 14)):
        fails.append('twin_label accepted an EMU label or N 14')
    with tempfile.TemporaryDirectory(prefix='tb-twin-') as tmp:
        try:
            build.build(Path(tmp) / 'no-stock.zip', llvm, Path(tmp) / 'out', repin=True, twin=3)
            fails.append('build() ran --inject-twin on a repin')
        except AssertionError as e:
            if 'never on a repin' not in str(e):
                fails.append('build() refused a twin repin for another reason: %s' % e)
    ok, err = compiles(FW, llvm, ['-DTB_INJECT=3'])
    if ok or GUARD_ERROR not in err:
        fails.append('board.c with -DTB_INJECT=3 alone was not refused by the tb_switches.h #error: %s' % err[-300:])
    ok, err = compiles(FW, llvm, ['-DTB_INJECT=3', '-DTB_INJECT_TWIN=4'])
    if ok:
        fails.append('board.c with TB_INJECT 3 and TB_INJECT_TWIN 4 compiled')
    ok, err = compiles(FW, llvm, ['-DTB_INJECT=3', '-DTB_INJECT_TWIN=3'])
    if not ok:
        fails.append('board.c as twin 3 does not compile: %s' % err[-300:])
    return fails



# TMG23 knob paging (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, section 7.2, P12): the card features' test
# switch TIO_HOLD_FAULT_TEST gets the same checks as TB_INJECT, plus a scan of every source and header, because a define
# reached before notif-v1/notif_card_up.h would skip its default: with build()'s full flags the header gives 0; none of the
# files the build reads names it; the header holds its one default of 0; and no file under src or include other than that
# header defines or undefines it. (Final-tip replay: ported onto round 4's container form of this test; the preprocessing
# now uses the pinned clang and build()'s full flags instead of the host cc and host_layout.py's flags.)
FAULT_DEF = re.compile(r'^[ \t]*#[ \t]*(define|undef)[ \t]+TIO_HOLD_FAULT_TEST\b', re.M)
FAULT_HDR = 'src/notif-v1/notif_card_up.h'


def fault_switch_problems(root, llvm):
    out = []
    for rel in ('build.py', 'build-inputs.json', 'src/firmware_profile.h', 'src/stock_layout.h'):
        if 'TIO_HOLD_FAULT_TEST' in (root / rel).read_text():
            out.append('%s names TIO_HOLD_FAULT_TEST: the build must never set it' % rel)
    with tempfile.TemporaryDirectory(prefix='card-switch-') as t:
        try:
            _, _, flags = full_flags(root, llvm, Path(t))
        except Exception as e:   # e.g. a build-inputs.json build.py refuses: reported, never taken as a pass
            out.append('notif_card_up.h: no build flags for this tree: %s' % str(e)[:200])
            flags = None
        if flags is not None:
            probe = Path(t) / 'probe.c'
            probe.write_text('#include "notif-v1/notif_card_up.h"\n')
            pp = subprocess.run([str(llvm / 'clang'), '-E', '-dM', '-w', *flags, str(probe)], capture_output=True, text=True,
                                cwd=root, env=CLEAN_ENV)
            m = re.search(r'^#define TIO_HOLD_FAULT_TEST (\S+)$', pp.stdout, re.M) if not pp.returncode else None
            if pp.returncode:
                out.append('notif_card_up.h does not preprocess with the build flags: ' + pp.stderr.strip()[:300])
            elif not m or m.group(1) != '0':
                out.append('TIO_HOLD_FAULT_TEST is %s in the tree build, not 0' % (m.group(1) if m else 'undefined'))
    hdr = (root / FAULT_HDR).read_text()
    if not re.search(r'#ifndef TIO_HOLD_FAULT_TEST\s*\n#define TIO_HOLD_FAULT_TEST 0\s*\n#endif', hdr):
        out.append('notif_card_up.h: the default is not "#ifndef TIO_HOLD_FAULT_TEST / #define TIO_HOLD_FAULT_TEST 0 / #endif"')
    if len(re.findall(r'#\s*define\s+TIO_HOLD_FAULT_TEST\b', hdr)) != 1:
        out.append('notif_card_up.h defines TIO_HOLD_FAULT_TEST more than once')
    users = []
    for base in ('src', 'include'):
        d = root / base
        for path in sorted(d.rglob('*')) if d.is_dir() else ():
            if not path.is_file() or path.suffix not in ('.c', '.h', '.inc', '.S'):
                continue
            rel = path.relative_to(root).as_posix()
            if rel == FAULT_HDR:
                continue
            raw = path.read_text(errors='replace')
            text = blank(raw)
            out += ['%s:%d defines or undefines TIO_HOLD_FAULT_TEST' % (rel, text[:m.start()].count('\n') + 1) for m in FAULT_DEF.finditer(text)]
            # The include path is a string literal, which blank() empties: block comments only blanked here (tmg23n(8)).
            ctext = re.sub(r'/\*.*?\*/', lambda m: re.sub(r'[^\n]', ' ', m.group(0)), raw, flags=re.S)
            use = re.search(r'\bTIO_HOLD_FAULT_TEST\b', ctext)
            inc = re.search(r'^[ \t]*#[ \t]*include[ \t]+"(\.\./)?notif-v1/notif_card_up\.h"', ctext, re.M)
            if path.suffix == '.c' and use and (not inc or inc.start() > use.start()):
                out.append('%s names TIO_HOLD_FAULT_TEST without including notif-v1/notif_card_up.h first (its emuOnly fence)' % rel)
            if path.suffix == '.c' and re.search(r'#[ \t]*if[ \t]+TIO_HOLD_FAULT_TEST[ \t]*==[ \t]*[123]\b', ctext):
                users.append(rel)
    for rel in ('src/lock-v1/lock_native.c', 'src/notif-v1/notif_scroll.c', 'src/notif-v1/notif_card.c'):
        if rel not in users:
            out.append('%s no longer tests TIO_HOLD_FAULT_TEST (fault points 1, 2 and 3 live there)' % rel)
    return out


# The checks must catch the three mutations of section 7.2: a second define in lock_native.c, the default set to 1, the
# name added to build-inputs.json; and since tmg23n(8) a file testing the switch without the header and a fault point
# gone (each in a scratch copy of the firmware tree, as rule 3's plants), each by the rule meant for it (the message it
# must produce), never only by a copy that does not preprocess.
FAULT_PLANTS = (
    ('F1 a second define in lock_native.c', 'src/lock-v1/lock_native.c',
     lambda s: s.replace('#include "lock_service.h"', '#define TIO_HOLD_FAULT_TEST 1\n#include "lock_service.h"', 1),
     'defines or undefines TIO_HOLD_FAULT_TEST'),
    ('F2 a default of 1', FAULT_HDR,
     lambda s: s.replace('#define TIO_HOLD_FAULT_TEST 0', '#define TIO_HOLD_FAULT_TEST 1', 1),
     'the default is not'),
    ('F3 the name in build-inputs.json', 'build-inputs.json',
     lambda s: s.replace('"emuOnly"', '"TIO_HOLD_FAULT_TEST": 1,\n  "emuOnly"', 1),
     'build-inputs.json names TIO_HOLD_FAULT_TEST'),
    ('F4 lock_native.c without the header', 'src/lock-v1/lock_native.c',
     lambda s: s.replace('#include "notif-v1/notif_card_up.h"\n', '', 1),
     'lock_native.c names TIO_HOLD_FAULT_TEST without including'),
    ('F5 the hold\'s fault point gone', 'src/lock-v1/lock_native.c',
     lambda s: s.replace('#if TIO_HOLD_FAULT_TEST == 1', '#if 0', 1),
     'lock_native.c no longer tests TIO_HOLD_FAULT_TEST'),
    ('F6 notif_card.c without the header', 'src/notif-v1/notif_card.c',
     lambda s: s.replace('#include "notif-v1/notif_card_up.h"', '', 1),
     'notif_card.c names TIO_HOLD_FAULT_TEST without including'),
    ('F7 the card\'s fault point gone', 'src/notif-v1/notif_card.c',
     lambda s: s.replace('#if TIO_HOLD_FAULT_TEST == 3', '#if 0'),
     'notif_card.c no longer tests TIO_HOLD_FAULT_TEST'),
)


def fault_switch(llvm):
    bad = fault_switch_problems(FW, llvm)
    for b in bad:
        print('FAIL ' + b)
    if bad:
        sys.exit(1)
    print('  TIO_HOLD_FAULT_TEST: 0 with build()\'s full flags, one default in notif_card_up.h, named by nothing the build '
          'reads, defined nowhere else')
    caught = []
    with tempfile.TemporaryDirectory(prefix='card-switch-mut-') as tmp:
        for name, rel, plant, want in FAULT_PLANTS:
            root = Path(tmp) / re.sub(r'\W+', '_', name)
            shutil.copytree(FW, root, ignore=shutil.ignore_patterns('__pycache__', 'tests', 'toolchain'))
            (root / 'tests').mkdir()
            text = (root / rel).read_text()
            after = plant(text)
            if after == text:
                print('FAIL fault switch plant %s did not apply' % name); sys.exit(1)
            (root / rel).write_text(after)
            f = fault_switch_problems(root, llvm)
            if not any(want in x for x in f):
                print('FAIL fault switch plant %s: not caught by its rule (%s)' % (name, f[:2] or 'no finding')); sys.exit(1)
            caught.append(name.split()[0])
    print('  the TIO_HOLD_FAULT_TEST checks catch %s (a second define in lock_native.c, a default of 1, the name in '
          'build-inputs.json, lock_native.c or notif_card.c testing the switch without the header, the hold\'s or the card\'s '
          'fault point gone)' % ' '.join(caught))
    return caught


def inside(llvm):
    fails, ks, n = check(FW, llvm)
    for f in fails:
        print('FAIL ' + f)
    if fails:
        sys.exit(1)
    print('  %d compile units, build()\'s full flags (stamp included), pinned clang: TB_INJECT 0 and the guarded TB_INJ exactly, '
          'no #undef; %d guarded sites, one per twin 1..%d, equal to the text scan' % (n, len(ks), len(ks)))
    f = refusals(llvm)
    for x in f:
        print('FAIL ' + x)
    if f:
        sys.exit(1)
    print('  refusals: check_inject (twin pair under %s, no allow-define, mismatched N), twin_label, a twin repin; the compiler '
          'refuses TB_INJECT 3 alone and with TB_INJECT_TWIN 4, and compiles twin 3' % load_build(FW).release_label())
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
        ('B10 widened TB_INJ', SWITCHES, lambda s: s.replace(GUARD_DEF, '#define TB_INJ(k) (TB_INJECT == (k) || (k) == 4)', 1), None),
        ('R2a tb_live.h first line', 'src/board-emu-v2/tb_live.h', lambda s: '#define TB_INJECT 12\n' + s, None),
        ('R2b board.c before board.h', B, lambda s: s.replace(before, '#define TB_INJECT 1\n' + before, 1), None),
        ('R2c TB_INJ redefined in tb_check.h', 'src/board-emu-v2/tb_check.h', lambda s: s + '\n#undef TB_INJ\n#define TB_INJ(k) ((k)==13)\n', None),
        ('S1 a site dropped inside a macro', B, lambda s: s.replace('t->timer=TB_INJ(4)?', 't->timer=TB_DROP(TB_INJ(4))?', 1).replace(before, '#define TB_DROP(x) 0\n' + before, 1), None),
        ('B11 mid-file pair', B, lambda s: s.replace('static void tick(', '#undef TB_INJECT\n#define TB_INJECT 4\nstatic void tick(', 1)
         + '\n#undef TB_INJECT\n#define TB_INJECT 0\n', None),
        ('A1 stamp-guarded include', B, lambda s: s.replace(before, '#ifdef TMG4_INPUT_SHA_BYTES\n#include "tb_evil.h"\n#endif\n' + before, 1),
         ('src/board-emu-v2/tb_evil.h', '#define TB_INJECT 4\n')),
        ('A8 __clang_major__ guard', B, lambda s: s.replace(before, '#if __clang_major__ >= 23\n#include "tb_evil.h"\n#endif\n' + before, 1),
         ('src/board-emu-v2/tb_evil.h', '#define TB_INJECT 4\n')),
    ]
    caught = []
    with tempfile.TemporaryDirectory(prefix='tb-inj-mut-') as tmp:
        def copy(name):
            root = Path(tmp) / re.sub(r'\W+', '_', name)
            shutil.copytree(FW, root, ignore=shutil.ignore_patterns('__pycache__', 'tests', 'toolchain'))
            (root / 'tests').mkdir()
            return root
        control = copy('control')
        f, _, _ = check(control, llvm)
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
            if rel == 'build.py':   # a changed build.py reaches a build only through --repin, which drops identityCarryOver
                inputs = json.loads((root / 'build-inputs.json').read_text()); inputs.pop('identityCarryOver', None)
                (root / 'build-inputs.json').write_text(json.dumps(inputs, indent=2) + '\n')
            if extra:
                (root / extra[0]).write_text(extra[1])
            f, _, _ = check(root, llvm)
            if not f:
                print('FAIL plant %s: the check passed' % name); sys.exit(1)
            if any('does not preprocess' in x for x in f):
                print('FAIL plant %s: the copy does not preprocess: %s' % (name, f[0][:300])); sys.exit(1)
            ok, err = compiles(root, llvm, [])
            how = 'compiles it' if ok else ('refuses it (#error)' if GUARD_ERROR in err else
                                             'refuses it (site guard)' if 'negative size' in err or 'array size is negative' in err else
                                             'refuses it (other: ' + err.strip().splitlines()[-1][:60] + ')')
            caught.append(name.split()[0])
            print('  caught %-36s compiler %s; %s' % (name + ':', how, f[0][:110]))
    fcaught = fault_switch(llvm)
    print('board_release_switches_test: PASS (pinned clang, build()\'s full flags: TB_INJECT 0 and the guarded TB_INJ in every '
          'unit, %d guarded sites equal to the text scan; the refusals hold; %d plants caught: %s; TIO_HOLD_FAULT_TEST 0, '
          'named by nothing the build reads, defined only in notif_card_up.h, included first by its three '
          'fault-point files, %d plants caught: %s)'
          % (len(ks), len(caught), ' '.join(caught), len(fcaught), ' '.join(fcaught)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--llvm-bin', type=Path)
    args = ap.parse_args()
    if args.llvm_bin:
        return inside(args.llvm_bin)
    # On the host: the same script in the pinned toolchain container, or a failure (never the host compiler).
    with tempfile.TemporaryDirectory(prefix='tb-switches-') as tmp:
        env = dict(os.environ, TMPDIR=tmp)
        r = subprocess.run(['bash', str(FW / 'toolchain/run.sh'), '--rw', tmp, '--', 'env', 'TMPDIR=' + tmp,
                            'python3', '-I', str(Path(__file__).resolve()), '--llvm-bin', '/opt/llvm/bin'], env=env)
    if r.returncode:
        sys.exit('FAIL board_release_switches_test: the run in the toolchain container failed (rc %d); there is no host fallback' % r.returncode)


if __name__ == '__main__':
    main()
