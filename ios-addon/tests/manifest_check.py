#!/usr/bin/env python3
"""test.py's manifest check on its own, in seconds: every test file under ios-addon/ (Tests.m, *Tests.m, *Test.m, *_test.c, outside
build/) has an entry in tests/manifest.json and every entry a file, and each entry is 'run' with a group or 'excluded' with a reason.

usage: manifest_check.py [<ios-addon>]   (default: the folder above this file)

The comparison is test.py's (its lines right after unselected()), copied and kept the same; test.py stops before any group runs
when it fails, so run this before every commit and every handoff. It prints test.py's own message and exits non-zero on a mismatch."""
import fnmatch
import json
import sys
from pathlib import Path

P = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent
manifest=json.loads((P/'tests/manifest.json').read_text())['tests']
test_files={str(f.relative_to(P)) for f in P.rglob('*') if f.is_file()
    and 'build' not in f.relative_to(P).parts
    and any(fnmatch.fnmatchcase(f.name,g) for g in ('Tests.m','*Tests.m','*Test.m','*_test.c'))}
if test_files!=set(manifest):
    raise SystemExit('manifest mismatch: missing='+str(sorted(test_files-set(manifest)))+
        ' stale='+str(sorted(set(manifest)-test_files)))
for file,entry in manifest.items():
    if entry.get('status')=='run' and entry.get('group'):
        continue
    if entry.get('status')=='excluded' and entry.get('reason'):
        continue
    raise SystemExit('invalid manifest entry: '+file)
print('manifest: PASS (%d test files, each with an entry)'%len(test_files))
