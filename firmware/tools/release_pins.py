#!/usr/bin/env python3
"""Opens a release label for development, and records the build that is to be released under it.

  python3 -I firmware/tools/release_pins.py open <label>
  python3 -I firmware/tools/release_pins.py record

open: RELEASE names the label, and build-inputs.json keeps its inputs only. While the label is open, no size, hash or address of the
output is typed or committed; every build writes its own record beside its ZIP (build-inputs.pinned.json). The label is TMGn, or
1.0.7.22.1 for the first release named after the tree's stock base (build.py parse_label); it must be newer than every release tag,
and the second form is newer than every TMGn. The same command reopens a label that is recorded and not yet tagged, for a late
fix: a release in ios-addon/releases.json that lists a ZIP under it loses it, the label's build code goes too, and the phone pins
follow.

record: the clean commit becomes the release. It builds the firmware from an export of HEAD (toolchain/build.sh --ref), copies
the ZIP to $TURBO_INPUTS/<label>/, writes the output pins into build-inputs.json, the ZIP into the entry of the one release
whose firmware is this label and the build code into buildCodes, and regenerates the phone pins. It prints the lines for the tag. The
pins are no build input, so the commit that holds them builds the same ZIP, and every later build of it must (build.py).

A label with an fw/<label> tag is released and frozen; both commands refuse it. Neither commits, tags, packages or touches a
device. When one fails after its first write, it says so; `git checkout` puts the files back."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
FW = HERE.parent
ROOT = FW.parent
ED = ROOT/'ios-addon'
RELEASES = ED/'releases.json'
INPUTS_JSON = FW/'build-inputs.json'


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


pp = load(HERE/'phone_pins.py', 'release_pins_phone')
build = pp.load_build()


def git(*args):
    """git's answer. A git that warns gives none: a tag it cannot read is a warning and is left out of the list."""
    r = pp.git(ROOT, *args)
    if r.returncode or r.stderr.strip():
        raise ValueError('git %s failed: %s' % (args[0], r.stderr.decode(errors='replace').strip()))
    return r.stdout.decode()


def put(path, data):
    """The whole file by a rename: a container that reads it never sees half of it."""
    temporary = path.with_name(path.name + '.tmp')
    temporary.write_bytes(data)
    os.replace(temporary, path)


def as_json(data):
    return (json.dumps(data, indent=2, ensure_ascii=False) + '\n').encode('utf-8')


def turbo_inputs():
    path = os.environ.get('TURBO_INPUTS')
    if not path or not Path(path).is_dir():
        raise ValueError('set TURBO_INPUTS to the inputs folder')
    return Path(path)


def write_phone_pins(inputs):
    """FirmwarePins.h and the firmware-pins JSON files, with every check that phone_pins.py makes."""
    if pp.main(['--write', str(ED), '--inputs', str(inputs)]):
        raise ValueError('the phone pins were not written (see above), but releases.json, build-inputs.json and RELEASE have changed: '
                         'git checkout puts them back')


def unreleased(label):
    if pp.tag_record(label) is not None:
        raise ValueError('%s is released (tag %s): a released label is frozen; open the next one' % (label, pp.tag_name(label)))


def open_label(label):
    unreleased(label)
    released = [tag for tag in (name[len('fw/'):].upper() for name in git('tag', '--list', 'fw/*').split()) if pp.parse_label(tag)]
    if not released:
        raise ValueError('no fw/<label> release tag in this repository: fetch the tags, or a released label cannot be told from a new one')
    newest = max(released, key=pp.label_order)
    if pp.label_order(label) <= pp.label_order(newest):
        raise ValueError('%s is not newer than the newest release (%s)' % (label, pp.tag_name(newest)))
    spec = json.loads(INPUTS_JSON.read_text(encoding='utf-8'))
    if build.emu_only(spec):
        raise ValueError('this tree is emulator-only (build-inputs.json emuOnly): it is never opened as a release')
    build.check_label(label, False, build.stock_base(spec))   # a label that names a stock base opens only a tree on that base
    data = json.loads(RELEASES.read_text(encoding='utf-8'))
    pp.load_releases(RELEASES)
    listed = [p for release in data['releases'].values() for p in release['packages'] if p['label'] == label and 'zip' in p]
    coded = label in pp.load_build_codes(RELEASES)
    inputs = turbo_inputs() if listed or coded else None
    put(FW/'RELEASE', (label + '\n').encode())
    put(INPUTS_JSON, as_json(build.without_outputs(spec)))
    if listed or coded:
        for package in listed:
            del package['zip']
        data.get('buildCodes', {}).pop(label, None)
        put(RELEASES, as_json(data))
        write_phone_pins(inputs)
    print('%s is open: build-inputs.json holds the inputs of a build and nothing about its output' % label)


def clean_head(why):
    if git('status', '--porcelain', '--untracked-files=all'):
        raise ValueError('the tree has changes or untracked files' + why)
    # git status says nothing about a file marked assume-unchanged (a lower-case letter in this list) or skip-worktree (S).
    hidden = [row for row in git('ls-files', '-v').splitlines() if row[0].islower() or row[0] == 'S']
    if hidden:
        raise ValueError('git is told to ignore changes to %s (git update-index --no-assume-unchanged --no-skip-worktree)%s' % (', '.join(row[2:] for row in hidden), why))
    return git('rev-parse', 'HEAD').strip()


def record():
    inputs, label = turbo_inputs(), pp.release_label()
    unreleased(label)
    spec = json.loads(INPUTS_JSON.read_text(encoding='utf-8'))
    if build.emu_only(spec):
        raise ValueError('this tree is emulator-only (build-inputs.json emuOnly): it is never a release')
    if build.recorded(spec):
        raise ValueError('build-inputs.json already records a build of %s: for another one, open %s again, commit, then record' % (label, label))
    data = json.loads(RELEASES.read_text(encoding='utf-8'))
    names = [name for name, release in pp.load_releases(RELEASES).items() if pp.package_spec(release)['firmware'] == label]
    if len(names) != 1:
        raise ValueError('releases.json must have exactly one release whose first package is %s; it has %s' % (label, ', '.join(names) or 'none'))
    name = names[0]
    if pp.package_spec(data['releases'][name])['zip'] is not None:
        raise ValueError('%s already lists a ZIP for %s, which this tree does not record: take it out' % (name, label))
    commit = clean_head(': commit the code of the release first')
    with tempfile.TemporaryDirectory(prefix='release-pins-') as tmp:
        out = Path(tmp).resolve()/'build'
        if subprocess.run(['bash', str(FW/'toolchain/build.sh'), str(out), '--ref', commit], stdout=subprocess.DEVNULL).returncode:
            raise ValueError('the build of commit %s failed; nothing was written' % commit)
        if clean_head(' since the build began; nothing was written') != commit:
            raise ValueError('HEAD moved during the build of %s; nothing was written' % commit)
        # Every check of the phone's packages, on this very ZIP, before anything is written.
        pins, _members, _policy = pp.candidate_pins(name, data['releases'][name], out, inputs)[0]
        _label, path, made, _where = pp.tree_build(out)
        raw, codes = path.read_bytes(), pp.codes_with_build(name, out, pp.load_build_codes(RELEASES))
        archive = made['archive']
        if (len(raw), hashlib.sha256(raw).hexdigest(), hashlib.md5(raw).hexdigest()) != (archive['bytes'], archive['sha256'], archive['md5']):
            raise ValueError('%s is not the ZIP that its build wrote down; nothing was written' % path.name)
        rel = label.lower() + '/' + path.name
        (inputs/rel).parent.mkdir(exist_ok=True)
        put(inputs/rel, raw)
        put(INPUTS_JSON, as_json(made))
        first = data['releases'][name]['packages'][0]
        accept = first.pop('acceptCurrent')
        first.update(zip={'input': rel, 'bytes': len(raw), 'sha256': archive['sha256']}, acceptCurrent=accept)
        data['buildCodes'] = codes
        put(RELEASES, as_json(data))
    write_phone_pins(inputs)
    print('%s is recorded for %s. Commit build-inputs.json, releases.json, FirmwarePins.h and firmware-pins-%s.json. For the tag:' % (label, name, name))
    print('Built from commit: ' + commit)
    print('ZIP: ' + path.name)
    print('ZIP sha256: %s (%s B; MD5 %s)' % (archive['sha256'], format(len(raw), ','), archive['md5']))
    print('AP (nuttx_ap.bin) sha256: %s (%s B)' % (made['APSHA256'], format(made['APBytes'], ',')))
    if 'bth' in made:
        print('BTH (nuttx_bth.bin) sha256: %s (%s B)' % (made['bth']['BTHSHA256'], format(made['bth']['BTHBytes'], ',')))
    print('Stock base: Strix OS %s (RayNeo\'s ZIP %s)' % (made['stockBase'], made['stockZIP']))
    print('Payload: %d slices, %s B; manifest sha256 %s' % (pins['payloadSlices'], format(pins['payloadBytes'], ','), pins['manifestSHA256']))
    print('Build identity: ' + codes[label])


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('open', help='start or reopen development of a label').add_argument('label', help='TMGn, or <stock base>.n such as 1.0.7.22.1')
    commands.add_parser('record', help='build the clean commit and record it as the release')
    args = parser.parse_args(argv)
    try:
        open_label(args.label) if args.command == 'open' else record()
        return 0
    except (OSError, ValueError, KeyError, AssertionError) as error:
        print('RELEASE PINS STOP: %s' % error, file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
