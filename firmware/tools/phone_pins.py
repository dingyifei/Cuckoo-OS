#!/usr/bin/env python3
"""Generate the phone's firmware pins for every release configuration from the exact release ZIPs.

Input: ios-addon/releases.json (one entry per phone release, named cN: the stock base its
packages are built on, its hosts, and its packages: a list of {label, zip {input, bytes, sha256}, acceptCurrent},
the ZIP's path under $TURBO_INPUTS with its size and SHA-256 and the glasses versions that package may be flashed
over). The base picks the release line (RELEASE_LINES), which fixes the rest. On 1.0.7.22 the hosts must be exactly
["1037-full"], the 1.0.37 full host, and there are two packages. The first is a TMG build, a build of our firmware tree
under a release label (TMGn, or a later name such as 1.0.7.22.1: build.py parse_label), the default the phone selects at
every launch, only for glasses on 1.0.7.22, never on 1.0.6.11. The second is STOCK-1.0.7.22, RayNeo's own ZIP with the size
and hash pinned here, for glasses on 1.0.6.11 or 1.0.7.22. Any other label, base, host, shape or accepted version is refused.
For every package this reads the ZIP, checks its manifest, its pinned identity, and that AP, APC1 and BTH all report
the base (build.py's core_identity).

buildCodes in the same file gives each released TMG build's build code: the SHA-256 that the build writes to identity.sha256 and
the glasses send in their status reply. The phone names the running firmware by it. A listed TMG package needs one, and those 32
bytes must be in the AP of its ZIP. A label that no release lists any more keeps its code: it must have a release tag, and the code is
the one in the releases.json of the newest phone release tag (app/cN) that has one for it. No code may get lost either: --write and
--check refuse a list that lacks one of the newest tag app/cN, leaving out tags newer than the list's own newest release. A candidate
has none here: --tree --out takes it from the build.

The tag rule: a TMG package is the ZIP of a release. Its label's build record is the firmware/build-inputs.json of the
release tag fw/<label> (TMG24: fw/tmg24), read with git; only while there is no such tag, and only for the tree's own label
(../RELEASE), it is the tree's ../build-inputs.json. The package's size, SHA-256 and stock base must be the record's
archive.bytes, archive.sha256 and stockBase. A label with no record, a record with no ZIP and any other ZIP are refused, in
every mode (--resolve included) before the ZIP is read, so a ZIP that was replaced before its release is refused under every
label. --resolve, which names a stored ZIP to package, needs the tag itself. A git that gives no clear answer is an error,
never "no tag".

Candidates: a release whose firmware is this tree's own, not yet released, lists its TMG package without a zip. No stored ZIP
is ever taken for it: --source says "tree", the packager builds the ZIP from the clean commit, and --tree --release --out makes
that run's pins from the build (below). --write and --check leave the release out of the committed pins, and refuse it while
build-inputs.json records a build: those pins are of another release (release_pins.py open takes them out). A package without a zip is refused under any label but the tree's own, under a label that has a release tag, and in an emuOnly tree.

A TMG package's non-AP members must be byte-for-byte the members of the stock ZIP of its base, except nuttx_bth.bin when the
label's record pins a BTH image (a bth block): then it must be exactly that image. The AP must differ from the stock AP. A
STOCK-<base> package must be the ZIP pinned here and equal the base's stock ZIP in every member, the AP and the manifest
included: it is the stock package and nothing else.

An emulator-only build is never a phone release: a base whose phoneRelease is false, an emuOnly tree's label and an
-EMU-ONLY- ZIP name are all refused, in every mode before the ZIP is read and before anything is written. Every mode also
refuses a ZIP whose own package shape or cores (AP, APC1, BTH) are not on its stock base, and a ZIP whose image says that it
is for the emulator only (build.py EMU_NOTICE), on any base.

Output (--write DIR / --check DIR):
  FirmwarePins.h          TIO_KNOWN_BUILDS first, for every release alike: build code to label, for each entry of buildCodes
                          and, from --tree --out, the build. Then one block per release, chosen at compile time by
                          TIO_RELEASE_<NAME>. With no define, the only release is chosen when releases.json has exactly
                          one; with several, no define is a compile error. A block holds the release-wide values (TIO_FW_RELEASE, the marker, the base,
                          the type-5 OtaVersion, the folder and the feed's versionName/versionCode), TIO_FW_HOSTS (the
                          release's hosts: flash authorization refuses on any other host) and TIO_FW_PACKAGES,
                          one entry per package in order: its ZIP size and SHA-256, AP and manifest pins, payload
                          totals, member pins, accepted versions and query codes, OtaVersion and bundle resource name.
  firmware-pins-<n>.json  the default package's pins with the release's policy at the top level, as before, and
                          "packages", every package's entry (there is no firmware-pins.json)
--write also deletes the firmware-pins*.json files in DIR that it did not write; --check refuses them.

--tree BUILD checks a build of this tree (the folder toolchain/build.sh wrote, plain or with --ref) by the same rule: a released
label must still build the ZIP its tag records; a tree that records a release, the ZIP it records; and an open tree's ZIP must be
the one its build wrote down beside it (build-inputs.pinned.json), from this tree's inputs and its sources as they are now. With
--release cN --out DIR it then makes the pins of release cN from that build: every check of a release's packages, on the built ZIP
and on the stock ZIP, and the two output files for that release alone in the new folder DIR. This is the only way to pins for a ZIP
that has no release tag.

Every version literal of the phone's OTA path comes from these macros: the accepted current OsVersion, the feed's
query classifier, the type-5 OtaVersion, the official folder name, the feed's versionName/versionCode/download name,
baseFirmware, and the member pins.

This does not audit executable edits, authorize flashing, or change OTA routing. The firmware build's audit
remains required.
"""
import argparse
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile

FW = Path(__file__).resolve().parents[1]
ROOT = FW.parent
ED = ROOT/'ios-addon'
RELEASE_NAME = re.compile(r'c[0-9]+')
VERSION = re.compile(r'([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)')
# The phone release lines, one per stock base a phone release may be built on (the firmware tree's own stock-base
# knowledge stays in build.py). Each line names:
#   hosts   the hosts (turbo-package.sh --host) a release on it must list, exactly;
#   shape   the package kinds it must list, in order (the first is the default the phone selects at launch);
#   accept  per kind of package, the glasses versions it may be flashed over;
#   stockPin  its STOCK package must be this ZIP, size and SHA-256;
#   rule    the refusal text for another shape.
RELEASE_LINES = {
    # RayNeo AI 1.0.37 and stock 1.0.7.22. A TMG build first, for glasses that run 1.0.7.22 only: it never goes onto 1.0.6.11,
    # where only the installer reading would stand between it and copy A. RayNeo's ZIP second, for 1.0.6.11 (the step to
    # 1.0.7.22) and for 1.0.7.22 (the way back from the TMG build, which also says 1.0.7.22).
    '1.0.7.22': {'hosts': ('1037-full',), 'shape': ('TMG', 'STOCK'),
                 'accept': {'TMG': ('1.0.7.22',), 'STOCK': ('1.0.6.11', '1.0.7.22')},
                 'stockPin': {'bytes': 10720077, 'sha256': '2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'},
                 'rule': 'the packages must be a TMG build first and STOCK-1.0.7.22 second'},
}
RELEASE_BASES = tuple(RELEASE_LINES)
# The fixed name each kind of package has inside the app bundle (package.mjs bundles it there, the addon reads it
# back); the TMG name is the one the bundled release ZIP has always had.
PACKAGE_RESOURCES = {'TMG': 'TurboWeReadCandidate.zip', 'STOCK': 'TurboStockFirmware.zip'}

def release_label(root=None):
    """The one place the tree's release label comes from: RELEASE at the tree root. Never the folder name."""
    label = ((root or Path(__file__).resolve().parents[1]) / 'RELEASE').read_text().strip()
    if not parse_label(label):
        raise ValueError('RELEASE must hold one release label such as TMG28 or 1.0.7.22.1')
    return label


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def tag_name(label):
    """The release tag of a release label: TMG24 -> fw/tmg24, 1.0.7.22.1 -> fw/1.0.7.22.1 (no other spelling is looked up)."""
    if not parse_label(label):
        raise ValueError('not a release label: ' + repr(label))
    return 'fw/' + label.lower()


def label_order(label):
    """A release label's place in the order of the releases (build.py parse_label)."""
    tag_name(label)   # a release label, or an error
    return parse_label(label)[0]


_TAG_RECORDS = {}


def git(root, *args):
    """git in the repository at root and no other: a GIT_DIR or another GIT_* variable of the caller is not passed on. It reads
    the objects themselves: a local replacement (git replace) would change a tag's record or what HEAD holds without a trace."""
    env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')} | {'GIT_NO_REPLACE_OBJECTS': '1'}
    return subprocess.run(['git', '-C', str(root), *args], capture_output=True, env=env)


def tag_record(label, root=None):
    """The build record (firmware/build-inputs.json) of the label's release tag, read from git in the repository at
    root (default: this tree's). None: there is no such tag. {}: the tag has no such file (the tags before the single
    tree), so it records no ZIP. Everything but a clear answer fails the caller: a git that cannot run, a folder that is no
    repository, a tag that is there but cannot be read (an empty or broken ref file), a record that cannot be read."""
    root = Path(root or ROOT)
    tag = tag_name(label)
    key = (str(root), tag)
    if key not in _TAG_RECORDS:
        ref, path = 'refs/tags/' + tag, 'firmware/build-inputs.json'

        def ask(*args, answers=(0,)):
            r = git(root, *args)
            if r.returncode not in answers:
                raise ValueError('%s: git %s failed (exit %d), so the release tag cannot be read: %s' % (
                    tag, args[0], r.returncode, r.stderr.decode(errors='replace').strip()))
            return r
        record = None
        # --exists: 2 is "no such tag", and 1 a ref that could not be looked up. --verify gives 1 for both.
        if ask('show-ref', '--exists', ref, answers=(0, 2)).returncode == 0:
            record = {}
            if ask('ls-tree', '--full-tree', '--name-only', ref, path).stdout.strip():
                record = json.loads(ask('show', ref + ':' + path).stdout)
                if not isinstance(record, dict):
                    raise ValueError(tag + ': firmware/build-inputs.json is not an object')
        _TAG_RECORDS[key] = record
    return copy_record(_TAG_RECORDS[key])


def copy_record(record):
    return None if record is None else json.loads(json.dumps(record))


def label_record(label, tree_spec, tree_label, records=None):
    """The build record of a release label: (record, where), or (None, why there is none). A released label's is its tag's
    (records(label), default tag_record), whatever RELEASE says; the tree's own build-inputs.json counts only for the
    tree's own label (../RELEASE) while that has no tag."""
    record = (records or tag_record)(label)
    if record is not None:
        return record, tag_name(label) + "'s build-inputs.json"
    if label == tree_label:
        return tree_spec, 'build-inputs.json'
    return None, 'no release tag ' + tag_name(label)


def recorded_zip(name, spec, tree_spec, tree_label, records=None):
    """The tag rule for a TMG package (see the top of this file): (record, where) of its label, when the package's ZIP is
    the one that record names. Every mode checks the ZIP's bytes against the package's own pin, so refusing the pin is
    enough; it runs before the ZIP is read."""
    label = spec['firmware']
    record, where = label_record(label, tree_spec, tree_label, records)
    if record is None:
        raise ValueError(name + ': ' + label + ': ' + where + ': only a released ZIP is listed with a zip')
    archive = record.get('archive')
    if not isinstance(archive, dict) or not archive.get('sha256'):
        raise ValueError(name + ': ' + label + ': ' + where + ' records no ZIP' + (
            '; a release whose firmware is not released yet lists no zip' if record is tree_spec else ''))
    if (spec['zip']['bytes'], spec['zip']['sha256'], spec['stockBase']) != (archive.get('bytes'), archive['sha256'], record.get('stockBase')):
        raise ValueError(name + ': ' + label + ': this is not the ZIP that ' + where + ' records')
    return record, where


def read_archive(raw, base):
    """The manifest and the payloads of a release ZIP, every row checked against its bytes. The base is required: the
    package shape (payload names and row count) is the one build.package_shape(base) names."""
    shape = load_build().package_shape(base)
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        names = z.namelist()
        if len(names) != len(set(names)):
            raise ValueError('duplicate ZIP member')
        manifest_data = z.read('OtaFileInfo.json')
        manifest = json.loads(manifest_data)
        if not isinstance(manifest, list) or len(manifest) != shape['manifestRows']:
            raise ValueError('expected %d payload manifest rows for stock %s' % (shape['manifestRows'], base))
        payloads = {}
        for row in manifest:
            if not isinstance(row, dict):
                raise ValueError('manifest row is not an object')
            name = row.get('Name')
            if (not isinstance(name, str) or not name or '/' in name or '\\' in name
                    or name in {'.', '..', 'OtaFileInfo.json'} or name in payloads):
                raise ValueError('invalid or duplicate manifest member')
            data = z.read(name)
            if type(row.get('Size')) is not int or row['Size'] != len(data):
                raise ValueError(f'manifest size mismatch: {name}')
            if row.get('Md5') != hashlib.md5(data).hexdigest():
                raise ValueError(f'manifest MD5 mismatch: {name}')
            payloads[name] = data
        if set(names) != set(payloads) | {'OtaFileInfo.json'}:
            raise ValueError('ZIP member set differs from manifest')
        if set(payloads) != set(shape['payloads']):
            raise ValueError('ZIP payload names are not the stock %s payloads' % base)
    return manifest_data, payloads


def pins_for(archive, name, base):
    """The identity pins of one ZIP (the first ten fields of firmware-pins-<n>.json); the base is the stock base it is built on."""
    raw = Path(archive).read_bytes()
    manifest_data, payloads = read_archive(raw, base)
    ap = payloads['nuttx_ap.bin']
    return {
        'name': name,
        'zipBytes': len(raw),
        'zipSHA256': sha256(raw),
        'apBytes': len(ap),
        'apSHA256': sha256(ap),
        'apMD5': hashlib.md5(ap).hexdigest(),
        'manifestBytes': len(manifest_data),
        'manifestSHA256': sha256(manifest_data),
        # Independent of the runtime gate's counters and the test's slice loop.
        # The manifest itself is sent as type 6, never as a type 7 payload.
        'payloadBytes': sum(len(data) for data in payloads.values()),
        'payloadSlices': sum((len(data) + 51199) // 51200 for data in payloads.values()),
    }


def version_parts(version):
    match = VERSION.fullmatch(version) if isinstance(version, str) else None
    if not match:
        raise ValueError('not a four-part Strix version: ' + repr(version))
    return [int(x) for x in match.groups()]


def os_version(version):
    """What the glasses answer in a type-1 reply (OsVersion) and what the type-5 reply names (OtaVersion)."""
    version_parts(version)
    return 'Strix OS ' + version


def query_code(version):
    """The current version as the stock app puts it into the feed query (versionCode=01.00.05.0005)."""
    a, b, c, d = version_parts(version)
    return '%02d.%02d.%02d.%04d' % (a, b, c, d)


def feed_version_name(version):
    """versionName in the feed reply: the query code without dots (0100050005); versionCode is its integer."""
    return query_code(version).replace('.', '')


def stock_zip(base, inputs=None):
    """The stock ZIP of a base: build.stock_zip_path is the one resolver (a repository file, or one under $TURBO_INPUTS)."""
    return load_build().stock_zip_path(base, inputs)


def load_build(root=FW):
    spec = importlib.util.spec_from_file_location('phone_pins_build', root/'build.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


# What a release may be called, build.py's alone (see there): (order, base) of a release label, None for any other text.
parse_label = load_build().parse_label


def package_kind(label, base):
    """TMG for a build of our firmware tree (a release label that names no other stock base), STOCK for the base's stock
    package (label STOCK-<base>); any other label is refused."""
    parsed = parse_label(label)
    if parsed and parsed[1] in (None, base):
        return 'TMG'
    if label == 'STOCK-' + base:
        return 'STOCK'
    raise ValueError('unknown package label ' + repr(label) + ': a package on stock ' + base + ' is TMGn, ' + base + '.n or STOCK-' + base)


def load_releases(path):
    data = json.loads(Path(path).read_text())
    if data.get('schema') != 1 or not isinstance(data.get('releases'), dict) or not data['releases']:
        raise ValueError('releases.json: schema 1 with at least one release required')
    for name, spec in data['releases'].items():
        if not RELEASE_NAME.fullmatch(name):
            raise ValueError('release name must be cN: ' + name)
        if not isinstance(spec, dict):
            raise ValueError(name + ': a release is an object')
        version_parts(spec.get('stockBase'))
        if spec['stockBase'] not in RELEASE_LINES:
            raise ValueError(name + ': a phone release is built only on stock ' + ' or '.join(RELEASE_BASES))
        line = RELEASE_LINES[spec['stockBase']]
        # The release's ZIP and versions live in its packages; the single-package keys of the old schema are refused.
        for old in ('firmware', 'zip', 'acceptCurrent'):
            if old in spec:
                raise ValueError(name + ': ' + old + ' belongs to a package now (packages)')
        packages = spec.get('packages')
        if not isinstance(packages, list) or not packages:
            raise ValueError(name + ': packages must be a list: ' + line['rule'])
        kinds = []
        for package in packages:
            if not isinstance(package, dict):
                raise ValueError(name + ': a package is an object')
            kinds.append(package_kind(package.get('label'), spec['stockBase']))
            zip_spec = package.get('zip')
            if 'zip' not in package and kinds[-1] == 'TMG':
                pass   # a candidate: its firmware is built from the tree (firmware_source)
            elif (not isinstance(zip_spec, dict) or not isinstance(zip_spec.get('input'), str) or zip_spec['input'].startswith(('/', '~'))
                    or '..' in zip_spec['input'] or type(zip_spec.get('bytes')) is not int
                    or not re.fullmatch(r'[0-9a-f]{64}', zip_spec.get('sha256', ''))):
                raise ValueError(name + ': ' + package['label'] + ': zip needs a relative input path, bytes and sha256')
            accept = package.get('acceptCurrent')
            if not isinstance(accept, list) or not accept or len(set(accept)) != len(accept):
                raise ValueError(name + ': ' + package['label'] + ': acceptCurrent must list distinct versions')
            for version in accept:
                version_parts(version)
        # The first package is the default the phone selects at launch.
        if tuple(kinds) != line['shape']:
            raise ValueError(name + ': ' + line['rule'])
        for package, kind in zip(packages, kinds):
            for version in package['acceptCurrent']:
                if version not in line['accept'][kind]:
                    raise ValueError(name + ': ' + package['label'] + ': a ' + kind + ' package on stock ' + spec['stockBase']
                                     + ' accepts glasses only on ' + ' or '.join(line['accept'][kind]))
        zips = [p['zip']['sha256'] for p in packages if 'zip' in p]
        if len(set(zips)) != len(zips):
            raise ValueError(name + ': two packages share one ZIP')
        if spec.get('hosts') != list(line['hosts']):
            raise ValueError(name + ': hosts must be exactly ' + json.dumps(list(line['hosts'])))
    return data['releases']


def check_build_codes(codes):
    """The build codes (label: 64 hex digits) as they are, or an error: each a release label of ours with a code of its own."""
    if not isinstance(codes, dict):
        raise ValueError('releases.json buildCodes: an object of label and build code required')
    for label, code in codes.items():
        if not parse_label(label):
            raise ValueError('releases.json buildCodes: not a release label: ' + repr(label))
        if not isinstance(code, str) or not re.fullmatch(r'[0-9a-f]{64}', code) or not code.strip('0'):
            raise ValueError('releases.json buildCodes: ' + label + ': a build code is 64 lower-case hex digits, not all zeros')
    if len(set(codes.values())) != len(codes):
        raise ValueError('releases.json buildCodes: two labels share one build code')
    return codes


def load_build_codes(path):
    """buildCodes of releases.json; a file without the key has none."""
    return check_build_codes(json.loads(Path(path).read_text()).get('buildCodes', {}))


def refuse_wrong_build_code(name, label, code, archive):
    """A TMG build's code is the one its own AP carries: the glasses send it from there."""
    if code is None:
        raise ValueError(name + ': ' + label + ' has no build code in releases.json buildCodes')
    with zipfile.ZipFile(archive) as z:
        if bytes.fromhex(code) not in z.read('nuttx_ap.bin'):
            raise ValueError(name + ': the build code of ' + label + ' is not in its nuttx_ap.bin')


def ask_tags(root, *args):
    """git's answer about the phone release tags. A git that fails or warns is an error: a tag that it cannot read is a warning and
    would be left out."""
    r = git(Path(root or ROOT), *args)
    if r.returncode or r.stderr.strip():
        raise ValueError('git %s failed, so the phone release tags cannot be read: %s' % (args[0], r.stderr.decode(errors='replace').strip()))
    return r.stdout.decode('utf-8')


def phone_tags(root=None):
    """The phone release tags app/cN, the newest first, by their numbers. A tag of another name is none."""
    tags = [tag for tag in ask_tags(root, 'tag', '--list', 'app/c*').split() if re.fullmatch(r'app/c[0-9]+', tag)]
    return sorted(tags, key=lambda tag: int(tag[len('app/c'):]), reverse=True)


def tag_codes(tag, root=None):
    """buildCodes in the releases.json of a phone release tag; a tag without the file or the key has none."""
    ref, path = 'refs/tags/' + tag, 'ios-addon/releases.json'
    if not ask_tags(root, 'ls-tree', '--full-tree', '--name-only', ref, path).strip():
        return {}
    return json.loads(ask_tags(root, 'show', ref + ':' + path)).get('buildCodes', {})


def shipped_code(label, root=None):
    """The build code of label that the phone releases carry: (code, tag) from the releases.json of the newest tag app/cN that has one, or
    None when no tag has."""
    for tag in phone_tags(root):
        code = tag_codes(tag, root).get(label)
        if code is not None:
            return code, tag
    return None


def newest_codes(limit, root=None):
    """(tag, its build codes) of the newest phone release tag app/cN with N up to limit; None without such a tag."""
    for tag in phone_tags(root):
        if int(tag[len('app/c'):]) <= limit:
            return tag, tag_codes(tag, root)
    return None


def refuse_lost_codes(releases, codes):
    """Every build code of the newest phone release must still be here: without it the phone no longer names that firmware. Tags newer
    than every release of the list don't count, so an older release still passes in a checkout of its own tag."""
    newest = newest_codes(max(int(name[1:]) for name in releases))
    if newest is None:
        return
    for label, code in newest[1].items():
        if codes.get(label) != code:
            raise ValueError('releases.json buildCodes: ' + newest[0] + ' names ' + label + ' by its build code and this list does not: merge that release first')


def refuse_unproven_code(label, code):
    """The build code of a label that no release lists with a ZIP. There is no AP to look in, so it must be the code that a released phone
    build already names that label by."""
    where = 'releases.json buildCodes: ' + label + ': '
    if tag_record(label) is None:
        raise ValueError(where + 'no release lists its ZIP, and it has no release tag ' + tag_name(label))
    shipped = shipped_code(label)
    if shipped is None:
        raise ValueError(where + 'no release lists its ZIP, and no tag app/cN has its build code')
    if shipped[0] != code:
        raise ValueError(where + 'this is not the build code that ' + shipped[1] + ' has')


def refuse_unpinned_stock(name, spec):
    """A STOCK package's ZIP must be the one its release line pins, by size and SHA-256, whatever base the tree is on.
    Every mode checks the ZIP's bytes against the package's own pin, so refusing the pin is enough; it runs before the
    ZIP is read."""
    if package_kind(spec['firmware'], spec['stockBase']) != 'STOCK':
        return
    pin = RELEASE_LINES[spec['stockBase']]['stockPin']
    if (spec['zip']['bytes'], spec['zip']['sha256']) != (pin['bytes'], pin['sha256']):
        raise ValueError(name + ': ' + spec['firmware'] + ' is not the official stock ' + spec['stockBase'] + ' ZIP that phone_pins.py pins')


def packages(spec):
    """Each package of a release as the checks below read it: its label (as firmware), the release's stock base and
    hosts, its ZIP (None: a candidate) and accepted versions, and its kind (TMG or STOCK)."""
    return [{'firmware': p['label'], 'stockBase': spec['stockBase'], 'hosts': spec['hosts'], 'zip': p.get('zip'), 'acceptCurrent': p['acceptCurrent'],
             'kind': package_kind(p['label'], spec['stockBase'])} for p in spec['packages']]


def package_spec(spec, label=None):
    """The package of a release with that label; with no label, the first (the default)."""
    found = [p for p in packages(spec) if label is None or p['firmware'] == label]
    if not found:
        raise ValueError('no package ' + repr(label) + ' in this release')
    return found[0]


def need_zip(name, spec):
    """A candidate has no ZIP to look up or compare with: it is built from the tree, and --tree checks that build."""
    if spec['zip'] is None:
        raise ValueError(name + ': ' + spec['firmware'] + ' has no zip in releases.json: its firmware is built from the tree (--tree)')


def firmware_source(name, spec, build=None, tree_spec=None, tree_label=None, records=None):
    """Where the TMG ZIP of a release (spec: its releases.json entry) comes from, decided by its label alone:
      'released'  the label has a release tag: the stored ZIP that the tag records (--resolve);
      'tree'      it has none and is this tree's own label: only a build of the tree, never a stored ZIP.
    Anything else is refused: another label without a tag, a released label without its zip, an emuOnly tree."""
    build = build or load_build()
    tree_spec, tree_label = own_tree(tree_spec, tree_label)
    label, zipped = package_spec(spec)['firmware'], package_spec(spec)['zip'] is not None
    if (records or tag_record)(label) is not None:
        if not zipped:
            raise ValueError(name + ': ' + label + ' is released (' + tag_name(label) + '), so its entry needs the zip that the tag records')
        return 'released'
    if label != tree_label:
        raise ValueError(name + ': ' + label + ' has no release tag ' + tag_name(label) + ' and is not the label of this tree (' + tree_label + ')')
    if build.emu_only(tree_spec):
        raise ValueError(name + ': ' + label + ' is the label of an emuOnly tree')
    return 'tree'


def phone_release(build, base):
    """build.py's phoneRelease for the base: a build on it may become a phone release. Only true or false is read."""
    value = build.package_shape(base)['phoneRelease']
    if not isinstance(value, bool):
        raise ValueError('stock ' + base + ': build.py phoneRelease must be true or false')
    return value


def own_tree(tree_spec=None, tree_label=None):
    """This tree's build-inputs.json and label, where the caller gives none."""
    return (tree_spec if tree_spec is not None else json.loads((FW/'build-inputs.json').read_text()), tree_label or release_label())


def refuse_emulator_only(name, spec, build=None, tree_spec=None, tree_label=None):
    """An emulator-only build never becomes a phone release: not on a base that has none, not under an EMU name, and
    not under an emuOnly tree's label (its ZIP under any other label is refused by the tag rule or the stock pin). Every
    mode runs this itself, before it reads the release ZIP."""
    build = build or load_build()
    tree_spec, tree_label = own_tree(tree_spec, tree_label)
    package_kind(spec['firmware'], spec['stockBase'])   # an unknown label is refused first
    if not phone_release(build, spec['stockBase']):
        raise ValueError(name + ': stock ' + spec['stockBase'] + ' has no phone release (emulator only)')
    if '-EMU-ONLY-' in spec['zip']['input']:
        raise ValueError(name + ': an -EMU-ONLY- ZIP cannot be a phone release')
    if build.emu_only(tree_spec) and spec['firmware'] == tree_label:
        raise ValueError(name + ': ' + tree_label + ' is the label of an emuOnly tree')


# build.core_identity scans each core image with a regex (about 40 ms a call), and phone_pins_test calls it hundreds of
# times on the same few images. It is a pure function of the build module, the base and the three core images, so a
# result is kept by exactly those: the module object itself (a planted build.py is another key) and the image bytes,
# which the dict compares byte for byte, not by a digest. A failure is never kept; a hit returns a copy.
_CORE_IDENTITY = {}


def core_identity(build, payloads, base):
    cores = getattr(build, 'CORES', None)
    images = tuple(payloads.get(name) for name in cores) if isinstance(cores, dict) else None
    if images is None or not all(type(image) is bytes for image in images):
        return build.core_identity(payloads, base)
    key = (build, base, images)
    if key not in _CORE_IDENTITY:
        if len(_CORE_IDENTITY) >= 32:
            _CORE_IDENTITY.clear()
        _CORE_IDENTITY[key] = build.core_identity(payloads, base)
    return dict(_CORE_IDENTITY[key])


def refuse_other_base(name, raw, base, build):
    """The ZIP's own bytes must be a build on its stock base: the base's package shape, and AP, APC1 and BTH each
    reporting that base (build.core_identity). This catches an emulator-only ZIP that no longer matches any name,
    label or tree record, such as an older candidate. It needs no stock ZIP."""
    try:
        manifest_data, payloads = read_archive(raw, base)
        core_identity(build, payloads, base)
    except (ValueError, AssertionError, KeyError, zipfile.BadZipFile) as error:
        raise ValueError(name + ': the ZIP is not a build on stock ' + base + ': ' + str(error)) from error
    # Every emuOnly module of the board system holds the notice (board.c, tb_notice), so such an image is refused by its own bytes,
    # whatever its file name, label or checksum: needed once its base may be a phone release base.
    if any(build.EMU_NOTICE.encode() in data for data in payloads.values()):
        raise ValueError(name + ': the ZIP holds an emulator-only image (' + build.EMU_NOTICE + ')')
    return manifest_data, payloads


def resolve(spec, inputs, name='release', build=None, tree_spec=None, tree_label=None, records=None):
    """The release ZIP under $TURBO_INPUTS, refused if it is an emulator-only build, unless its pin is the one its
    label's build record (a TMG package) or this file (a STOCK package) names, unless its size and SHA-256 are the pinned
    ones, or unless its own shape and cores are on its stock base."""
    need_zip(name, spec)
    build = build or load_build()
    tree_spec, tree_label = own_tree(tree_spec, tree_label)
    refuse_emulator_only(name, spec, build, tree_spec, tree_label)
    refuse_unpinned_stock(name, spec)
    if package_kind(spec['firmware'], spec['stockBase']) == 'TMG':
        recorded_zip(name, spec, tree_spec, tree_label, records)
    path = Path(inputs)/spec['zip']['input']
    raw = path.read_bytes()
    if len(raw) != spec['zip']['bytes'] or sha256(raw) != spec['zip']['sha256']:
        raise ValueError('release ZIP does not match its pin: ' + spec['zip']['input'])
    refuse_other_base(name, raw, spec['stockBase'], build)
    return path


def release_pins(name, spec, archive, build=None, tree_spec=None, tree_label=None, records=None):
    """Everything the phone compiles in for one package of a release (spec: one entry of packages()), derived from
    its ZIP and checked against its stock base. records(label) gives a label's release-tag record (default tag_record,
    from git; tests pass their own)."""
    base = spec['stockBase']
    kind = package_kind(spec['firmware'], base)
    need_zip(name, spec)
    build = build or load_build()
    tree_spec, tree_label = own_tree(tree_spec, tree_label)
    refuse_emulator_only(name, spec, build, tree_spec, tree_label)
    refuse_unpinned_stock(name, spec)
    record, where = recorded_zip(name, spec, tree_spec, tree_label, records) if kind == 'TMG' else ({}, '')
    raw = Path(archive).read_bytes()
    if len(raw) != spec['zip']['bytes'] or sha256(raw) != spec['zip']['sha256']:
        raise ValueError(name + ': ZIP does not match releases.json')
    manifest_data, payloads = refuse_other_base(name, raw, base, build)
    stock_raw = stock_zip(base).read_bytes()
    # For a STOCK package the stock ZIP must be the one build-inputs.json records for the tree's base, so the package is not only compared with itself.
    if kind == 'STOCK' and tree_spec.get('stockBase') == base and sha256(stock_raw) != tree_spec.get('stockZIP'):
        raise ValueError(name + ': the stock ' + base + ' ZIP is not the one recorded in build-inputs.json')
    stock_manifest, stock_payloads = read_archive(stock_raw, base)
    if set(stock_payloads) != set(payloads):
        raise ValueError(name + ': member names differ from stock ' + base)
    # A TMG package changes the AP. It may also change the Bluetooth core, and then only to the BTH image its label's own
    # build record pins (bth.BTHSHA256). With no bth block in the record, the Bluetooth core must be the stock member.
    changed = set() if kind == 'STOCK' else {'nuttx_ap.bin'}
    if 'bth' in record:
        changed.add('nuttx_bth.bin')
        if sha256(payloads['nuttx_bth.bin']) != record['bth']['BTHSHA256']:
            raise ValueError(name + ': nuttx_bth.bin is not the BTH image ' + where + ' pins')
    for member, data in payloads.items():
        if member not in changed and data != stock_payloads[member]:
            why = ''
            if member == 'nuttx_bth.bin' and kind == 'TMG':
                why = ' (no BTH image is pinned for %s: %s has no bth block)' % (spec['firmware'], where)
            raise ValueError(name + ': ' + member + ' is not the stock ' + base + ' member' + why)
    if kind == 'STOCK' and manifest_data != stock_manifest:
        raise ValueError(name + ': OtaFileInfo.json is not the stock ' + base + ' manifest')
    # A TMG package carries its own AP: the stock package under a TMG label is refused.
    if kind == 'TMG' and payloads['nuttx_ap.bin'] == stock_payloads['nuttx_ap.bin']:
        raise ValueError(name + ': ' + spec['firmware'] + ' carries the stock ' + base + ' AP; a TMG package must be a TMG build')
    # Never mix cores, and the base in releases.json is the one the ZIP's own cores report.
    if core_identity(build, payloads, base) != core_identity(build, stock_payloads, base):
        raise ValueError(name + ': cores differ from stock ' + base)
    pins = pins_for(archive, spec['firmware'], base)
    members = {member: [len(data), sha256(data)] for member, data in payloads.items()}
    members['OtaFileInfo.json'] = [len(manifest_data), sha256(manifest_data)]
    members = dict(sorted(members.items()))
    accept = spec['acceptCurrent']
    policy = {
        'release': name,
        'stockBase': base,
        'hosts': list(spec['hosts']),
        'otaVersion': os_version(base),
        'folder': 'Strix_OS_' + base,
        'feedVersionName': feed_version_name(base),
        'feedVersionCode': int(feed_version_name(base)),
        'acceptOsVersions': [os_version(v) for v in accept],
        'acceptQueryCodes': [query_code(v) for v in accept],
    }
    return pins, members, policy


def tree_build(folder, build=None):
    """The ZIP of a build of this tree in folder, checked against the build record of the tree's label: (label, path, the
    record it was checked with, where that is), or None for an emuOnly tree, which has nothing for the phone. Only the file
    with the tree's own release name is read, so an inject twin or an emulator ZIP beside it is never taken for the build."""
    build = build or load_build()
    spec = json.loads((FW/'build-inputs.json').read_text())
    if build.emu_only(spec):
        return None
    label = release_label()
    path = Path(folder)/build.archive_name()
    raw = path.read_bytes()
    # An open tree records no ZIP; then it is the record that its build wrote beside the ZIP, from this tree's inputs and sources (build_record).
    made = build.build_record(path, spec)
    record, where = label_record(label, made, label)
    if record is made and not build.recorded(spec):
        where = 'build-inputs.pinned.json beside it'
    archive = record.get('archive') or {}
    if (len(raw), sha256(raw), spec['stockBase']) != (archive.get('bytes'), archive.get('sha256'), record.get('stockBase')):
        raise ValueError('the build of this tree is not the ZIP that ' + where + ' records' + (
            '' if record is made else ': ' + label + ' is released, so a changed tree needs the next label in firmware/RELEASE'))
    return label, path, record, where


def candidate_pins(name, spec, folder, inputs):
    """[(pins, members, policy)] of release name with its TMG package taken from the build of this tree in folder: the tag rule
    with that build's own record, then every check of release_pins, for both packages. An entry that lists a zip must list the
    one this tree records, and tree_build then holds the build to the same record."""
    build = load_build()
    tree_spec, tree_label = own_tree()
    if firmware_source(name, spec, build, tree_spec, tree_label) != 'tree':
        raise ValueError(name + ': ' + package_spec(spec)['firmware'] + ' is released: its pins are made from the ZIP its tag records (--write)')
    first, *others = packages(spec)
    if first['zip'] is not None:
        recorded_zip(name, first, tree_spec, tree_label)
    label, path, record, _where = tree_build(folder, build)
    raw = path.read_bytes()
    built = {'input': path.name, 'bytes': len(raw), 'sha256': sha256(raw)}
    return ([release_pins(name, {**first, 'zip': built}, path, build, record, label)]
            + [release_pins(name, p, resolve(p, inputs, name, build), build) for p in others])


def codes_with_build(name, folder, codes):
    """The build codes together with the one of the build of this tree in folder (its identity.sha256), which must be in the AP
    of its ZIP, and the listed one when its label is listed already."""
    label, path, _record, _where = tree_build(folder)
    code = (Path(folder)/'identity.sha256').read_text().strip()
    if codes.get(label, code) != code:
        raise ValueError(name + ': the build code of ' + label + ' in releases.json is not the one of this build')
    codes = check_build_codes({**codes, label: code})
    refuse_wrong_build_code(name, label, code, path)
    return codes


def package_entry(pins, policy):
    """One package as firmware-pins-<n>.json "packages" records it: its pins, kind, bundle resource, type-5 OtaVersion
    and accepted versions (the release-wide values stay at the top level)."""
    kind = package_kind(pins['name'], policy['stockBase'])
    return {**pins, 'kind': kind, 'resource': PACKAGE_RESOURCES[kind], 'otaVersion': policy['otaVersion'],
            'acceptOsVersions': policy['acceptOsVersions'], 'acceptQueryCodes': policy['acceptQueryCodes']}


def release_json(computed):
    """firmware-pins-<n>.json: the default package's pins and the release policy at the top level, and every package."""
    pins, _members, policy = computed[0]
    return {**pins, **policy, 'packages': [package_entry(p, q) for p, _m, q in computed]}


def objc(value):
    if isinstance(value, bool):
        raise TypeError('no booleans')
    if isinstance(value, int):
        return '@%d' % value
    if isinstance(value, str):
        return '@' + json.dumps(value)
    if isinstance(value, list):
        return '@[' + ','.join(objc(v) for v in value) + ']'
    if isinstance(value, dict):
        return '@{' + ','.join(objc(k) + ':' + objc(v) for k, v in value.items()) + '}'
    raise TypeError(type(value))


def block(name, computed):
    """One release's lines of FirmwarePins.h; computed is [(pins, members, policy)] per package, the default first."""
    pins, _members, policy = computed[0]
    # The first package's part keeps the marker's old shape; each other package follows as "; package=<label>; ...".
    marker = 'ota release=%s; firmware=%s; zip=%s; accepts %s; target %s' % (
        name, pins['name'], pins['zipSHA256'], ', '.join(policy['acceptOsVersions']), policy['otaVersion'])
    for other, _m, other_policy in computed[1:]:
        marker += '; package=%s; zip=%s; accepts %s; target %s' % (
            other['name'], other['zipSHA256'], ', '.join(other_policy['acceptOsVersions']), other_policy['otaVersion'])
    entries = []
    for p, members, q in computed:
        entry = package_entry(p, q)
        entry['acceptVersionsText'] = ' / '.join(v[len('Strix OS '):] for v in q['acceptOsVersions'])
        entry['memberPins'] = members
        entries.append(entry)
    return [
        '#define TIO_FW_RELEASE @' + json.dumps(name),
        '#define TIO_FW_RELEASE_MARKER ' + json.dumps(marker),
        '#define TIO_FW_BASE @' + json.dumps(policy['stockBase']),
        '#define TIO_FW_HOSTS ' + objc(policy['hosts']),
        '#define TIO_FW_OTA_VERSION @' + json.dumps(policy['otaVersion']),
        '#define TIO_FW_OTA_FOLDER @' + json.dumps(policy['folder']),
        '#define TIO_FW_FEED_VERSION_NAME @' + json.dumps(policy['feedVersionName']),
        '#define TIO_FW_FEED_VERSION_CODE %d' % policy['feedVersionCode'],
        # The default package (the first), for the uses outside the flash path: the firmware export and the hub.
        '#define TIO_FW_DEFAULT_NAME @' + json.dumps(pins['name']),
        '#define TIO_FW_DEFAULT_ZIP_SHA256 @' + json.dumps(pins['zipSHA256']),
        '#define TIO_FW_PACKAGE_COUNT %du' % len(entries),
        '#define TIO_FW_PACKAGES ' + objc(entries),
    ]


def render(releases, computed, codes=None):
    names = list(releases)
    if not names:
        raise ValueError('no release to render')
    defined = ['defined(TIO_RELEASE_%s)' % n.upper() for n in names]
    lines = ['// Generated by phone_pins.py from releases.json and the exact release ZIPs; do not edit.',
             '// TIO_RELEASE_<NAME> selects a release (build.sh TIO_RELEASE=cN, turbo-package.sh --release cN). With no',
             '// define, the only release is selected when there is one; with several, no define is a compile error.',
             '#ifndef TIO_FIRMWARE_PINS_H', '#define TIO_FIRMWARE_PINS_H',
             # The name of the firmware that runs, by the build code in the status reply. No release's own value: outside the blocks.
             '#define TIO_KNOWN_BUILDS ' + objc({code: label for label, code in (codes or {}).items()})]
    if len(names) > 1:
        lines.append('#if ' + ' + '.join(defined) + ' > 1')
        lines += ['#error "more than one TIO_RELEASE_<NAME> defined"', '#endif']
    lines.append('#if ' + ' && '.join('!' + d for d in defined))
    if len(names) == 1:
        lines.append('#define TIO_RELEASE_%s 1' % names[0].upper())
    else:
        lines.append('#error "several releases: define one TIO_RELEASE_<NAME>"')
    lines.append('#endif')
    for i, name in enumerate(names):
        lines.append(('#if' if i == 0 else '#elif') + ' ' + defined[i])
        lines += block(name, computed[name])
    lines.append('#endif')
    lines.extend(['#endif', ''])
    outputs = {'FirmwarePins.h': '\n'.join(lines).encode('utf-8')}
    for name in names:
        outputs['firmware-pins-%s.json' % name] = (json.dumps(release_json(computed[name]), indent=2) + '\n').encode('utf-8')
    return outputs


def compute_all(releases, inputs, codes):
    """Per release, [(pins, members, policy)] for every package in order, each ZIP resolved and checked, and every build code: a listed TMG
    package's in its AP, another label's by the tags, and none of the newest phone release's missing. A candidate has no ZIP yet: its
    label, its tree and its stock package are checked, and it is left out."""
    build = load_build()
    candidates = [name for name, spec in releases.items() if package_spec(spec)['zip'] is None]
    for name in candidates:
        firmware_source(name, releases[name], build)
        label = package_spec(releases[name])['firmware']
        if label in codes:
            raise ValueError(name + ': ' + label + ' is not released: leave out its build code')
        # record writes the output pins and the zip together, so pins without a zip are another release's, left by a merge.
        if build.recorded(own_tree()[0]):
            raise ValueError(name + ': build-inputs.json records a build, but this release lists no zip: run release_pins.py open ' + label)

    def checked(name, package):
        path = resolve(package, inputs, name, build)
        made = release_pins(name, package, path, build)
        if package['kind'] == 'TMG':
            refuse_wrong_build_code(name, package['firmware'], codes.get(package['firmware']), path)
        return made
    computed = {name: [checked(name, p) for p in packages(spec) if p['zip'] is not None] for name, spec in releases.items()}
    listed = {p['firmware'] for spec in releases.values() for p in packages(spec) if p['zip'] is not None}
    for label, code in codes.items():
        if label not in listed:
            refuse_unproven_code(label, code)
    refuse_lost_codes(releases, codes)
    return {name: made for name, made in computed.items() if name not in candidates}


def write_files(folder, outputs):
    """Each file by a rename, so a reader never sees half a file."""
    for name, data in outputs.items():
        (folder/(name + '.tmp')).write_bytes(data)
        os.replace(folder/(name + '.tmp'), folder/name)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--releases', type=Path, default=ED/'releases.json')
    parser.add_argument('--inputs', type=Path, help='$TURBO_INPUTS: the release ZIP paths in releases.json are relative to it')
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--write', type=Path, metavar='DIR')
    mode.add_argument('--check', type=Path, metavar='DIR')
    mode.add_argument('--resolve', metavar='RELEASE', help="print the checked path of that release's ZIP (the first package, or --package)")
    mode.add_argument('--source', metavar='RELEASE', help="print where that release's TMG ZIP comes from: released (--resolve) or tree (a build of this tree)")
    mode.add_argument('--tree', type=Path, metavar='BUILD', help="check that the build of this tree in BUILD is the ZIP that its label's build record names")
    parser.add_argument('--release', metavar='RELEASE', help="with --tree and --out: the candidate release whose pins are made from that build")
    parser.add_argument('--out', type=Path, metavar='DIR', help='with --tree and --release: the new folder for those pins')
    mode.add_argument('--verify', metavar='RELEASE', help='check --zip is that release (the first package, or --package) and matches its firmware-pins JSON in --dir')
    parser.add_argument('--package', metavar='LABEL', help='with --resolve or --verify: the package of the release with this label (for example STOCK-1.0.7.22)')
    parser.add_argument('--zip', type=Path)
    parser.add_argument('--dir', type=Path, default=ED)
    args = parser.parse_args(argv)
    try:
        if args.package is not None and args.resolve is None and args.verify is None:
            raise ValueError('--package goes with --resolve or --verify')
        if (args.release is None) != (args.out is None) or (args.out is not None and args.tree is None):
            raise ValueError('--release and --out go together, with --tree')
        if args.tree is not None and args.out is None:
            built = tree_build(args.tree)
            print('PHONEPINS_TREE_OK %s: the build has SHA-256 %s, as %s records' % (built[0], sha256(built[1].read_bytes()), built[3])
                  if built else 'PHONEPINS_TREE_OK emulator-only tree: nothing for the phone')
            return 0
        releases = load_releases(args.releases)
        if args.tree is not None:
            if args.inputs is None or args.release not in releases:
                raise ValueError('--tree --out needs --inputs and a known release')
            if args.out.exists():
                raise ValueError('%s exists: choose a new folder' % args.out)
            spec = releases[args.release]
            computed = candidate_pins(args.release, spec, args.tree, args.inputs)
            codes = codes_with_build(args.release, args.tree, load_build_codes(args.releases))
            unfinished = args.out.with_name(args.out.name + '.tmp')
            unfinished.mkdir(parents=True)
            for name, data in render({args.release: spec}, {args.release: computed}, codes).items():
                (unfinished/name).write_bytes(data)
            os.rename(unfinished, args.out)
            print('PHONEPINS_TREE_OK %s: %s from the build of this tree, SHA-256 %s' % (args.release, computed[0][0]['name'], computed[0][0]['zipSHA256']))
            return 0
        if args.source is not None:
            if args.source not in releases:
                raise ValueError('--source needs a known release')
            print(firmware_source(args.source, releases[args.source]))
            return 0
        if args.resolve is not None:
            if args.inputs is None or args.resolve not in releases:
                raise ValueError('--resolve needs --inputs and a known release')
            spec = package_spec(releases[args.resolve], args.package)
            path = resolve(spec, args.inputs, args.resolve)
            # A stored ZIP is handed out only for a release: the tree's own label has none before its tag, whatever is typed
            # into releases.json and build-inputs.json.
            if spec['kind'] == 'TMG' and tag_record(spec['firmware']) is None:
                raise ValueError(args.resolve + ': no release tag ' + tag_name(spec['firmware']) + ': --resolve names only a released ZIP')
            print(path)
            return 0
        if args.verify is not None:
            if args.zip is None or args.verify not in releases:
                raise ValueError('--verify needs --zip and a known release')
            spec = releases[args.verify]
            index = [p['firmware'] for p in packages(spec)].index(package_spec(spec, args.package)['firmware'])
            pins, _members, policy = release_pins(args.verify, packages(spec)[index], args.zip)
            name = 'firmware-pins-%s.json' % args.verify
            recorded = json.loads((args.dir/name).read_text())
            entries = recorded.get('packages') if isinstance(recorded, dict) else None
            top = {k: v for k, v in recorded.items() if k != 'packages'} if isinstance(recorded, dict) else None
            # The package's own entry, and for the default package also the top level, must be what the ZIP gives.
            if (not isinstance(entries, list) or len(entries) != len(spec['packages']) or entries[index] != package_entry(pins, policy)
                    or (index == 0 and top != {**pins, **policy})):
                print('PHONEPINS_MISMATCH: ' + name, file=sys.stderr)
                return 1
            print('PHONEPINS_RELEASE_OK ' + args.verify)
            return 0
        if args.inputs is None:
            raise ValueError('--write/--check need --inputs')
        codes = load_build_codes(args.releases)
        computed = compute_all(releases, args.inputs, codes)
        candidates = [name for name in releases if name not in computed]
        note = ''.join('; %s takes its firmware from a build of this tree' % name for name in candidates)
        outputs = render({name: spec for name, spec in releases.items() if name in computed}, computed, codes)
        if args.write is not None:
            args.write.mkdir(parents=True, exist_ok=True)
            write_files(args.write, outputs)
            for path in args.write.glob('firmware-pins*.json'):
                if path.name not in outputs:
                    path.unlink()
            print('PHONEPINS_WRITTEN ' + ', '.join(computed) + note)
            return 0
        failures = []
        for name, data in outputs.items():
            path = args.check / name
            if not path.is_file() or path.read_bytes() != data:
                failures.append(name)
        # Any other firmware-pins*.json (a removed release, or the old firmware-pins.json) is stale.
        stale = sorted(p.name for p in args.check.glob('firmware-pins*.json') if p.name not in outputs)
        if failures or stale:
            print('PHONEPINS_MISMATCH: ' + ', '.join(failures + ['stale ' + s for s in stale]), file=sys.stderr)
            return 1
        print('PHONEPINS_OK ' + ', '.join(computed) + note)
        return 0
    except (OSError, ValueError, KeyError, AssertionError, zipfile.BadZipFile, RuntimeError) as error:
        print(f'PHONEPINS_ERROR: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
