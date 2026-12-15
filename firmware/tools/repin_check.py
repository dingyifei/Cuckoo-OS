#!/usr/bin/env python3
"""The checks behind tools/repin.sh that need Python. Never builds, commits, pushes or touches a device.

  repin_check.py diff OLD NEW         OLD: the committed build-inputs.json; NEW: a --repin build's build-inputs.pinned.json.
                                      Prints one line per changed pin (path, old, new) and exits 0 only when every change
                                      is a derived output pin (OUTPUT below), the new archive is not a superseded ZIP
                                      (tools/phone_pins.py SUPERSEDED_ZIPS), and NEW has no per-file sha256 row. Any
                                      other difference is a stop (exit 1): a repin may never change an input pin.
  repin_check.py phone RELEASES CN LABEL INPUT ZIP
                                      Points release CN's first (TMG) package in RELEASES (ios-addon/releases.json) at ZIP:
                                      zip.input = INPUT (relative to $TURBO_INPUTS), zip.bytes and zip.sha256 from the
                                      file's bytes. The release must exist and its first package must be labelled LABEL;
                                      nothing else in the file changes. Prints the replaced ZIP's SHA-256 (or "none").
                                      Used only by repin.sh --phone, on the owner's word that the candidate goes to the
                                      phone (docs/porting-flow.md).
"""
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import sys

FW = Path(__file__).resolve().parents[1]
# The output pins a --repin writes (build.py pin(..., repin) and out_pins). Each edit's after is one only when the edit
# is not raw: a raw edit's after is the patch itself, an input. Everything else in build-inputs.json is an input.
OUTPUT = (re.compile(r'(moduleBytes|moduleSHA256|APBytes|APSHA256|archive\.(bytes|sha256|md5))'),
          re.compile(r'bth\.(moduleBytes|moduleSHA256|BTHBytes|BTHSHA256)'))
EDIT_AFTER = re.compile(r'(bth\.)?edits\[([0-9]+)\]\.after')


def flatten(value, path='', out=None):
    """{path: leaf} for a JSON value: a.b for keys, a[3] for list items; an empty dict or list is a leaf."""
    out = {} if out is None else out
    if isinstance(value, dict) and value:
        for key, item in value.items():
            flatten(item, (path + '.' if path else '') + key, out)
    elif isinstance(value, list) and value:
        for i, item in enumerate(value):
            flatten(item, '%s[%d]' % (path, i), out)
    else:
        out[path] = value
    return out


def edit_kind(spec, bth, index):
    edits = (spec.get('bth') or {}).get('edits', []) if bth else spec.get('edits', [])
    return edits[index].get('kind') if index < len(edits) and isinstance(edits[index], dict) else None


def is_output(path, old, new):
    """Whether a repin may change this path: an output pin, or a non-raw edit's after (same edit, same kind, in both)."""
    if any(p.fullmatch(path) for p in OUTPUT):
        return True
    m = EDIT_AFTER.fullmatch(path)
    if m:
        bth, index = bool(m.group(1)), int(m.group(2))
        kind = edit_kind(old, bth, index)
        return kind is not None and kind != 'raw' and kind == edit_kind(new, bth, index)
    return False


def superseded():
    spec = importlib.util.spec_from_file_location('repin_check_phone_pins', FW/'tools'/'phone_pins.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.SUPERSEDED_ZIPS


def pin_rows(spec):
    """Paths of per-file sha256 rows (gone since tmg25(20)): build.py refuses them, and so does a repin."""
    rows = [('sources', r) for r in spec.get('sources', [])] + [('extras', r) for r in spec.get('extras', [])]
    rows += [('bth.sources', r) for r in (spec.get('bth') or {}).get('sources', [])]
    found = ['%s %s' % (where, r.get('source') or r.get('path')) for where, r in rows if isinstance(r, dict) and 'sha256' in r]
    return found + (['bth.linkScriptSHA256'] if 'linkScriptSHA256' in (spec.get('bth') or {}) else [])


def diff(old, new, known=None):
    """(changed, stops): changed lists (path, old, new) for every differing leaf; stops lists why the repin is refused."""
    a, b = flatten(old), flatten(new)
    missing = object()
    changed, stops = [], []
    for path in sorted(set(a) | set(b)):
        x, y = a.get(path, missing), b.get(path, missing)
        if x == y:
            continue
        changed.append((path, None if x is missing else x, None if y is missing else y))
        if not is_output(path, old, new):
            stops.append('a repin changed an input pin: %s' % path)
    sha = (new.get('archive') or {}).get('sha256')
    known = superseded() if known is None else known
    if sha in known:
        stops.append('the new ZIP %s is superseded (%s)' % (sha, known[sha]))
    for row in pin_rows(new):
        stops.append('a per-file sha256 row is back: %s' % row)
    return changed, stops


def update_release(data, name, label, input_path, raw):
    """releases.json data with release name's first package pointed at raw (bytes): (new data, replaced sha256 or None)."""
    releases = data.get('releases')
    if not isinstance(releases, dict) or name not in releases:
        raise ValueError('releases.json has no release %s: a new release entry is written by hand, then --phone fills its ZIP' % name)
    packages = releases[name].get('packages')
    if not isinstance(packages, list) or not packages or packages[0].get('label') != label:
        raise ValueError('release %s: its first package is not %s' % (name, label))
    if not re.fullmatch(r'[a-z0-9-]+/[A-Za-z0-9.-]+\.zip', input_path) or '-EMU-ONLY-' in input_path:
        raise ValueError('not a candidate ZIP path under the inputs folder: %s' % input_path)
    old = (packages[0].get('zip') or {}).get('sha256')
    packages[0]['zip'] = {'input': input_path, 'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest()}
    return data, (old if old != packages[0]['zip']['sha256'] else None)


def main(argv):
    if len(argv) == 3 and argv[0] == 'diff':
        old, new = (json.loads(Path(p).read_text(encoding='utf-8')) for p in argv[1:])
        changed, stops = diff(old, new)
        for path, x, y in changed:
            print('%s: %s -> %s' % (path, json.dumps(x, ensure_ascii=False), json.dumps(y, ensure_ascii=False)))
        if not changed:
            print('no pin changed: the tree already holds these pins')
        for stop in stops:
            print('REPIN STOP: ' + stop, file=sys.stderr)
        return 1 if stops else 0
    if len(argv) == 6 and argv[0] == 'phone':
        path, name, label, input_path, zip_path = argv[1:]
        text = Path(path).read_text(encoding='utf-8')
        data, replaced = update_release(json.loads(text), name, label, input_path, Path(zip_path).read_bytes())
        Path(path).write_text(json.dumps(data, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
        print(replaced or 'none')
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except (OSError, ValueError, KeyError) as error:
        print('REPIN STOP: %s' % error, file=sys.stderr)
        sys.exit(1)
