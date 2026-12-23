#!/usr/bin/env python3
"""Finds test files that nothing runs. The gate's source-audit stage runs it; it reads tracked files only, in about a second.

  python3 -I scripts/orphan_tests.py [<repository>]

A test file is one whose name says so (NAME below). It counts as run when a file that is run itself names it in its code: the walk
starts at the gate (scripts/turbo-gate.sh) and at the pytest files of the workflow (.github/workflows/developer-sdk.yml), and
comments don't count. The workflow runs on Linux, so a pytest file with a skipif mark for macOS is not taken as run there: the gate has
to name it. A name that several files share counts only with its folder, or from the same folder. What the check cannot see is a
name that stands in code that is never reached.

BY_HAND lists the files that need something the gate does not have, each with the reason. An entry that is not needed any more fails too."""
from collections import defaultdict
from pathlib import Path
import re
import subprocess
import sys

NAME = re.compile(r'(^|[._-])(tests?|checks?)$|^test[_-]|Tests?$')
SUFFIXES = {'.py', '.sh', '.mjs', '.c', '.cpp', '.h', '.inc', '.m', '.swift'}
SOURCES = {'.py', '.sh', '.mjs', '.c', '.cpp', '.m', '.swift'}   # a test header is run by what includes it
GATE = 'scripts/turbo-gate.sh'
THIS = 'scripts/orphan_tests.py'   # names tests below without running one
PYTEST = 'dashboard-service/tests/'
BY_HAND = {
    'ios-addon/local-translation/src/HyMTBridgeTests.cpp': 'needs the translation model',
    'ios-addon/local-translation/src/HyMTTranslationTests.swift': 'needs the translation model',
    'ios-addon/preview/wp5-check.py': 'reads the pictures that preview/wp5-screens.sh takes in the simulator',
    'ios-addon/tests/manifest_check.py': "test.py's own manifest check, alone, for use before a commit",
}


def code(path, text):
    """The part of a file that can name another one: a C, Objective-C or C++ file's includes, else the text without its comments (a
    string that looks like a comment is cut too, which can only make a file look unused)."""
    if path.endswith(('.c', '.h', '.inc', '.m', '.cpp')):
        return '\n'.join(re.findall(r'(?m)^\s*#\s*(?:include|import)\s*"([^"\n]+)"', text))
    if path.endswith('.py'):
        text = re.sub(r'(?m)^[ \t]*(?:[rbf]?)("""|\'\'\')[\s\S]*?\1', '', text)
        return re.sub(r'(?m)(^|\s)#.*$', '', text)
    if path.endswith('.sh'):
        return re.sub(r'(?m)(^|\s)#.*$', '', text)
    return re.sub(r'(?m)(^|[\s;{})])//.*$', r'\1', text)


def orphans(files, read, by_hand):
    """(files nothing runs, entries of by_hand that are not needed). files: tracked paths; read(path): the text."""
    files = [f for f in files if Path(f).suffix in SUFFIXES]
    named, stems = defaultdict(list), defaultdict(list)
    for f in files:
        named[Path(f).name].append(f)
        stems[Path(f).stem].append(f)
    tests = {f for f in files if Path(f).suffix in SOURCES and NAME.search(Path(f).stem)}
    todo = [GATE] + [f for f in files if f.startswith(PYTEST + 'test_') and f.endswith('.py') and 'skipif' not in read(f)]
    run = {THIS}

    def match(token, at):
        """The files a token of the file `at` names: by base name, and by the folder too when several files share it."""
        parts = [p for p in token.split('/') if p not in ('', '.', '..')]
        if not parts:
            return []
        found = named.get(parts[-1], []) or (stems.get(parts[-1], []) if at.endswith('.py') else [])
        if len(found) > 1:
            here = str(Path(at).parent)
            folder = parts[-2] if len(parts) > 1 else None
            found = [f for f in found if Path(f).parent.name == folder or str(Path(f).parent) == here]
        return found

    while todo:
        f = todo.pop()
        if f in run:
            continue
        run.add(f)
        text = code(f, read(f))
        for token in set(re.findall(r'[\w.+/-]+', text)):
            todo += match(token, f)
        # A name put together from a pattern: 'board_v2_%s_test', with or without the suffix.
        for pattern in set(re.findall(r'[\w-]*(?:%s|\{\w*\})[\w-]*(?:\.(?:c|m|py)\b)?', text)):
            stem = re.sub(r'\.\w+$', '', pattern)
            if len(re.sub(r'%s|\{\w*\}', '', stem)) >= 6 and NAME.search(re.sub(r'%s|\{\w*\}', 'x', stem)):
                rule = re.compile('[\\w-]+'.join(map(re.escape, re.split(r'%s|\{\w*\}', stem))))
                todo += [g for name, found in stems.items() if rule.fullmatch(name) for g in found]
    lost = tests - run
    return sorted(lost - set(by_hand)), sorted(set(by_hand) - lost)


def self_test():
    """The walk on a made-up repository: which of its tests it finds unused."""
    tree = {THIS: '"a/lost_test.c"', GATE: 'python3 "$REPO/a/run_test.py" scripts/orphan_tests.py\nbash b/test.sh # c/lost_test.py\n', 'a/run_test.py': 'x = ["used_test.c", "part_%s_test" % n]  # "lost_test.c"\n',
            'a/used_test.c': '#include "more_test.c"\n// #include "lost_test.c"\n', 'a/more_test.c': '', 'a/part_1_test.c': '', 'a/lost_test.c': '',
            'c/lost_test.py': '', 'b/test.sh': '', 'c/test.sh': '', 'a/hand_test.c': '', PYTEST + 'test_x.py': 'DRIVER = "XTests.m"', PYTEST + 'native/XTests.m': '',
            PYTEST + 'test_mac.py': '@pytest.mark.skipif(linux)\n"MacTests.m"', PYTEST + 'native/MacTests.m': '', 'a/product.c': ''}
    want = (['a/lost_test.c', 'c/lost_test.py', 'c/test.sh', PYTEST + 'native/MacTests.m', PYTEST + 'test_mac.py'], ['a/used_test.c', 'gone_test.c'])
    got = orphans(list(tree), tree.get, {'a/hand_test.c': '', 'a/used_test.c': '', 'gone_test.c': ''})
    if got != want:
        raise SystemExit('orphan_tests.py: its own check gives %r, not %r' % (got, want))


def main():
    self_test()
    repo = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parents[1])
    files = subprocess.run(['git', '-C', str(repo), 'ls-files', '-z'], capture_output=True, text=True, check=True).stdout.split('\0')[:-1]
    files = [f for f in files if (repo / f).is_file()]
    lost, stale = orphans(files, lambda f: (repo / f).read_text(errors='replace'), BY_HAND)
    for f in lost:
        print('nothing runs this test: %s (name it in a step of the gate, or in BY_HAND with the reason)' % f)
    for f in stale:
        print('BY_HAND entry not needed (the file is gone, or something runs it): %s' % f)
    if lost or stale:
        raise SystemExit(1)
    print('orphan tests: none; %d files run by hand only' % len(BY_HAND))


if __name__ == '__main__':
    main()
