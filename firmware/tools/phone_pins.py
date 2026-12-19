#!/usr/bin/env python3
"""Generate the phone's firmware pins for every release configuration from the exact release ZIPs.

Input: ios-addon/releases.json (one entry per phone release, named cN: the stock base its
packages are built on, its hosts, and its packages: a list of {label, zip {input, bytes, sha256}, acceptCurrent},
the ZIP's path under $TURBO_INPUTS with its size and SHA-256 and the glasses versions that package may be flashed
over). The base picks the release line (RELEASE_LINES), which fixes the rest. On 1.0.6.11 the hosts must be exactly
["1021-full"], the 1.0.21 full host; the first package is the default the phone selects at every launch and must be a
TMG build, and a second one, if listed, must be labelled STOCK-<base>. On 1.0.7.22 the hosts must be exactly
["1037-full"], the 1.0.37 full host, and the packages are one of two shapes. STOCK-1.0.7.22 alone (C40): RayNeo's own
ZIP with the size and hash pinned here, for glasses on 1.0.6.11. Or a TMG build first and STOCK-1.0.7.22 second (C41):
the TMG build only for glasses on 1.0.7.22, never on 1.0.6.11, and the stock package for glasses on 1.0.6.11 or 1.0.7.22.
Any other label, base, host, shape or accepted version is refused.
For every package this reads the ZIP, checks its manifest, its pinned identity, and that AP, APC1 and BTH all report
the base (build.py's core_identity). A TMG package's non-AP members must be byte-for-byte the members of the stock ZIP
of its base, except nuttx_bth.bin when the label's own build record pins a BTH image (a bth block): then it must be
exactly that image. The label's record is ../build-inputs.json when the label is the tree's (../RELEASE), else the
build-inputs.json of the label's release tag fw/<label> (TMG24: fw/tmg24), read with git; with no such tag, or no bth
block in it, nuttx_bth.bin must be the stock member. The AP must differ from the stock AP. The TMG package whose label
is the tree's label must also be the ZIP in ../build-inputs.json, on the same stock base, and a TMG package whose label
has a release tag must be the ZIP that tag records (its archive.sha256), on the same stock base. A STOCK-<base> package must equal the base's
stock ZIP in every member, the AP and the manifest included: it is the stock package and nothing else. An emulator-only build is never a phone release: a base whose
phoneRelease is false, an emuOnly tree's label or ZIP, and an -EMU-ONLY- ZIP name are all refused, in every mode
(--resolve included) before the ZIP is read and before anything is written. Every mode, --resolve included, also
refuses a ZIP whose own package shape or cores (AP, APC1, BTH) are not on its stock base, so an older emulator-only
ZIP listed under a phone base is refused even when no name, label or tree record marks it. A ZIP whose image says
that it is for the emulator only (build.py EMU_NOTICE) is refused the same way, on any base. An older emulator-only
ZIP that is a valid build on a base that has since become a phone release base (the TMG12 candidates 1 to 3 on
1.0.6.11) is refused by its pinned SHA-256 (SUPERSEDED_ZIPS), in every mode, before the ZIP is read. So are the first
TMG17 ZIP, a valid 1.0.6.11 phone build made before the fix in tmg17(2), the first TMG18 ZIP, made before
the review fixes in tmg18(3), TMG21, which restarts the glasses whenever the phone sends a teleprompter list with
entries (fixed in TMG22), the first TMG22 ZIP, superseded before install (its teleprompter body fell back into the
pixel tables; fixed in tmg22(3)), and the two TMG23 candidate ZIPs pinned by c36 before Phase C rounds 1 and 2's fixes
(the board candidate from tmg23(14) and the round 1 rebuild from tmg23(27); neither was installed), and the first TMG24
candidate from tmg24(7), whose media lookup overflows a stack buffer (fixed in tmg24(79)/(80)), and the second TMG24
candidate from tmg24(13), flashed by the owner, whose AMS search stalls after its discover completion (fixed by the
review fixes merged in tmg24(14)), and the third TMG24 candidate from tmg24(15), flashed by the owner, whose AMS sequence
stops at SUBSCRIBE on its 5 s deadline when the completion comes late (fixed by the overdue design merged in tmg24(16)),
and the fourth TMG24 candidate from tmg24(17), whose music stops after a Service Changed (fixed by the AMS resume merged
in tmg24(24)), and the first TMG25 candidate from tmg25(16), superseded before release by the firmware review fixes
in tmg25(17).

Output (--write DIR / --check DIR):
  FirmwarePins.h          one block per release, chosen at compile time by TIO_RELEASE_<NAME>. With no define, the
                          only release is chosen when releases.json has exactly one; with several, no define is a
                          compile error. A block holds the release-wide values (TIO_FW_RELEASE, the marker, the base,
                          the type-5 OtaVersion, the folder and the feed's versionName/versionCode), TIO_FW_HOSTS (the
                          release's hosts: flash authorization refuses on any other host) and TIO_FW_PACKAGES,
                          one entry per package in order: its ZIP size and SHA-256, AP and manifest pins, payload
                          totals, member pins, accepted versions and query codes, OtaVersion and bundle resource name.
  firmware-pins-<n>.json  the default package's pins with the release's policy at the top level, as before, and
                          "packages", every package's entry (there is no firmware-pins.json)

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
#   shapes  the package kinds it may list, in order (the first is the default the phone selects at launch);
#   accept  the glasses versions its packages may be flashed over: None (any well-formed version), or per shape and kind
#           of package the versions it may list (a shape missing there has no accepted version);
#   stockPin  its STOCK package must be this ZIP, size and SHA-256 (None: it is compared with the stock ZIP file);
#   phoneStock  true: the base's unchanged stock package may be a phone release package although the base is emulator only
#           (phoneRelease false). It never lets a TMG build on the base through (phone_stock), and it needs stockPin. It
#           lives here and not in build.py: build.py is hashed into the build identity that is compiled into the AP
#           (build_input_identity), so a rule kept there would move the pinned module; this file is not a build input.
#   rule    the refusal text for a shape that is not listed.
RELEASE_LINES = {
    # RayNeo AI 1.0.21 and stock 1.0.6.11: a TMG build, alone or with the base's stock package second.
    '1.0.6.11': {'hosts': ('1021-full',), 'shapes': (('TMG',), ('TMG', 'STOCK')), 'accept': None, 'stockPin': None,
                 'phoneStock': False,
                 'rule': 'the first package must be a TMG build and a second one must be STOCK-1.0.6.11'},
    # RayNeo AI 1.0.37 and stock 1.0.7.22. C40, the recorder and stock flasher: RayNeo's own ZIP alone, for glasses on
    # 1.0.6.11: on 1.0.7.22 there is nothing to install. C41: a TMG build first, for glasses that run 1.0.7.22 only (W4: a
    # TMG build never goes onto 1.0.6.11, where only the installer reading would stand between it and copy A), and RayNeo's
    # ZIP second, for 1.0.6.11 (the step to 1.0.7.22) and for 1.0.7.22 (the way back from the TMG build, which also says
    # 1.0.7.22). A TMG build alone, the stock package first, or two of one kind stay refused.
    '1.0.7.22': {'hosts': ('1037-full',), 'shapes': (('STOCK',), ('TMG', 'STOCK')),
                 'accept': {('STOCK',): {'STOCK': ('1.0.6.11',)},
                            ('TMG', 'STOCK'): {'TMG': ('1.0.7.22',), 'STOCK': ('1.0.6.11', '1.0.7.22')}},
                 'stockPin': {'bytes': 10720077, 'sha256': '2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'},
                 'phoneStock': True,
                 'rule': 'the packages must be STOCK-1.0.7.22 alone, or a TMG build first and STOCK-1.0.7.22 second'},
}
RELEASE_BASES = tuple(RELEASE_LINES)
# The stock package of a release base that the tree's build.py doesn't know (load_build).
STOCK_PACKAGES = {'1.0.7.22': {
    'stockZIPPath': 'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip', 'payloads': (
        'amap_rtos_sdk', 'bt_controller.bin', 'cb_fw_venus.bin', 'com.rayneo.gold_miner.rnp', 'com.rayneo.mini_block.rnp',
        'com.rayneo.virtual_pet.rnp', 'fac_test_img.bin', 'images.bin', 'lotties.bin', 'nuttx_ap.bin', 'nuttx_apc1.bin',
        'nuttx_audio.bin', 'nuttx_bth.bin', 'nuttx_ota.bin', 'ota_installer_progress.bin', 'pil_algo_up_demo_nand.dll',
        'pil_algo_vad_demo.dll', 'pil_algo_wakeup_dll_nand.dll', 'smf.json')}}
# Every host name any line allows; a release lists only its own line's.
HOSTS = tuple(sorted({h for line in RELEASE_LINES.values() for h in line['hosts']}))
TMG_LABEL = re.compile(r'TMG[0-9]+')
# The fixed name each kind of package has inside the app bundle (package.mjs bundles it there, the addon reads it
# back); the TMG name is the one the bundled release ZIP has always had.
PACKAGE_RESOURCES = {'TMG': 'TurboWeReadCandidate.zip', 'STOCK': 'TurboStockFirmware.zip'}
# ZIPs that must never become a phone release, by SHA-256: the emulator-only TMG12 candidates 1 to 3 on stock
# 1.0.6.11, which the TMG12 release (candidate 4's bytes) replaced. Their own bytes are a valid 1.0.6.11 build, so
# once 1.0.6.11 became a phone release base only this list refuses them under a label other than the tree's. Also
# the first TMG17 ZIP, built before the fix in tmg17(2): a valid 1.0.6.11 phone build that only this list refuses
# (RELEASE.md: "Never flash the first TMG17 ZIP").
SUPERSEDED_ZIPS = {
    'eacb5dcabc513570978edc31a47d3304b2bc361036d5b171e15bd4c3c281e9b5': 'TMG12 emulator-only candidate 1',
    'a8b9de49f2d5dc45311c5b19d61f96d9cc1acb2ed81ab55fb14534c0b68ad849': 'TMG12 emulator-only candidate 2',
    '007f1dd77b5b93eba3451e4df2ca6ba18264cee1444d9b97b40355b60f103325': 'TMG12 emulator-only candidate 3',
    'dbe8cfbb7e8733ffea62f144211bd3a0ac0716f61d6f94c7c31414760d1b7b87': 'the first TMG17 ZIP, built before the fix in tmg17(2)',
    'ba0c69eb5267338f32cd28cd863bbb3cf748e9f537e88acff8a9fe4ffa446894': 'the first TMG18 ZIP, built before the review fixes in tmg18(3)',
    'bdcdd08a74a514eeb85546e9ea60a2b1ed5e6fe2a5806ddbb4eca2b665d3fb30': 'TMG21, which restarts the glasses whenever the phone sends a teleprompter list with entries (fixed in TMG22)',
    '60df61ffceab2e8d5a3cd95290515623b50de38f45b0120d3deca9d554eb638c': 'the first TMG22 ZIP, superseded before install: its teleprompter document body fell back into the 12 px tables (fixed in tmg22(3))',
    '9a9b84231ca7dff7aa96b50754ff60de2f9f5b02efe04056e9bb56726377c838': 'the TMG23 board candidate (tmg23(14)), superseded before install by Phase C round 1 and 2 fixes',
    'fc7f0cc055b2a3cda4b49e47b39c2aab766c4983ae5233ead4cdfa5e8ed6b34d': 'the TMG23 round 1 rebuild (tmg23(27)), superseded before install by Phase C round 2 fixes',
    'e44840f288cefc5382983b16cab13d81f176748fca288aee86bdef9a6155c9ee': 'the TMG23 round 2 rebuild (tmg23(36)), superseded before install by Phase C round 3 fixes',
    'b0071bf0248d6462f68362b2e80ca93ec22076060bbb3585b6af7c4f3b6f1a32': 'the TMG23 round 3 rebuild (tmg23(43)), superseded before install by Phase C round 4 fixes',
    'ce9e71298a3e06d106b8a084eb1708417304b0c0fcda7a961cc00e654954f86f': 'the TMG23 round 4 board-only rebuild (tmg23(49)), superseded before install by the notification card merge',
    'a732bd350901b47f0fb2234a682f26a3c47ac907daf9d81bacdd9a6c5506cead': 'the first TMG24 candidate (tmg24(7)), flashed for the owner\'s test and superseded by the media lookup overflow fix in tmg24(79)/(80)',
    '3dbd916ac07cf191b8d42ffa94e19f7f14f8c57b7809a1e710360e9b7a12bbc0': 'the second TMG24 candidate (tmg24(13)), flashed by the owner and superseded by the review fixes in tmg24(14): its AMS search stalls when stock delivers the discover completion before the result',
    '0e179dc70aaeda2ecc2e56a74a0323f242008983c2c30b551a1dfae55fb71e84': 'the third TMG24 candidate (tmg24(15)), flashed by the owner and superseded by the overdue design in tmg24(16): its AMS sequence stops at SUBSCRIBE when the completion comes after the 5 s deadline',
    '8c49ecc70ccce0263abb3b5af6a29cf45e7adb3a55269d48e2d31e829f4d4084': 'the fourth TMG24 candidate (tmg24(17)), superseded by the AMS resume in tmg24(24): its music stops after a Service Changed',
    'f9219f538d6e0754dffa5ea17fae72b0f5ad66fc1585b0494afdc1b0e74a0aaa': 'the first TMG25 candidate (tmg25(16)), superseded before release by the firmware review fixes in tmg25(17)',
}


def release_label(root=None):
    """The one place the tree's release label comes from: RELEASE at the tree root. Never the folder name."""
    label = ((root or Path(__file__).resolve().parents[1]) / 'RELEASE').read_text().strip()
    if not re.fullmatch(r'TMG[0-9]+', label):
        raise ValueError('RELEASE must hold one label such as TMG8')
    return label


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def tag_name(label):
    """The release tag of a TMG label: TMG24 -> fw/tmg24, exactly (no other spelling is looked up)."""
    if not isinstance(label, str) or not TMG_LABEL.fullmatch(label):
        raise ValueError('not a TMG label: ' + repr(label))
    return 'fw/' + label.lower()


_TAG_RECORDS = {}


def tag_record(label, root=None):
    """The build record (firmware/build-inputs.json) of the label's release tag, read from git in the repository at
    root (default: this tree's), or None when there is no such tag or the tag has no firmware/build-inputs.json (the
    tags before the single tree). None never widens a check: the caller then allows no changed nuttx_bth.bin. A git
    that cannot run fails the caller (OSError), and so does a record that is not JSON."""
    root = Path(root or ROOT)
    tag = tag_name(label)
    key = (str(root), tag)
    if key not in _TAG_RECORDS:
        r = subprocess.run(['git', '-C', str(root), 'rev-parse', '-q', '--verify', 'refs/tags/' + tag + '^{commit}'],
                           capture_output=True, text=True)
        record = None
        if r.returncode == 0 and re.fullmatch(r'[0-9a-f]{40}', r.stdout.strip()):
            s = subprocess.run(['git', '-C', str(root), 'show', r.stdout.strip() + ':firmware/build-inputs.json'], capture_output=True)
            if s.returncode == 0:
                record = json.loads(s.stdout)
                if not isinstance(record, dict):
                    raise ValueError(tag + ': firmware/build-inputs.json is not an object')
        _TAG_RECORDS[key] = record
    return copy_record(_TAG_RECORDS[key])


def copy_record(record):
    return None if record is None else json.loads(json.dumps(record))


def label_record(label, tree_spec, tree_label, records=None):
    """The build record that pins a TMG package's label: (record, where), or (None, why there is none). The tree's
    build-inputs.json for the tree's own label (../RELEASE); otherwise the label's release tag (records(label), default
    tag_record). It does not depend on which label RELEASE names."""
    if label == tree_label:
        return tree_spec, 'build-inputs.json'
    record = (records or tag_record)(label)
    if record is None:
        return None, 'no release tag ' + tag_name(label)
    return record, tag_name(label) + "'s build-inputs.json"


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
    # A build.py that doesn't know a release base (this tree's knows no 1.0.7.22) learns its stock package here, in this
    # process's copy only, and as emulator only: no build on it becomes a release. The file itself stays as it is.
    for base, stock in STOCK_PACKAGES.items():
        if base not in module.STOCK_BASES:
            module.STOCK_BASES += (base,)
            module.STOCK_SHAPES[base] = {'payloads': tuple(sorted(stock['payloads'])), 'container': 'official', 'phoneRelease': False,
                                         'stockZIPPath': ('inputs', stock['stockZIPPath'])}
    return module


def package_kind(label, base):
    """TMG for a TMG build, STOCK for the base's stock package (label STOCK-<base>); any other label is refused."""
    if isinstance(label, str) and TMG_LABEL.fullmatch(label):
        return 'TMG'
    if label == 'STOCK-' + base:
        return 'STOCK'
    raise ValueError('unknown package label ' + repr(label) + ': a package is TMGn or STOCK-' + base)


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
        if not isinstance(packages, list) or not 1 <= len(packages) <= 2:
            raise ValueError(name + ': packages must list one TMG package and at most one STOCK package')
        kinds = []
        for package in packages:
            if not isinstance(package, dict):
                raise ValueError(name + ': a package is an object')
            kinds.append(package_kind(package.get('label'), spec['stockBase']))
            zip_spec = package.get('zip', {})
            if (not isinstance(zip_spec, dict) or not isinstance(zip_spec.get('input'), str) or zip_spec['input'].startswith(('/', '~'))
                    or '..' in zip_spec['input'] or type(zip_spec.get('bytes')) is not int
                    or not re.fullmatch(r'[0-9a-f]{64}', zip_spec.get('sha256', ''))):
                raise ValueError(name + ': ' + package['label'] + ': zip needs a relative input path, bytes and sha256')
            accept = package.get('acceptCurrent')
            if not isinstance(accept, list) or not accept or len(set(accept)) != len(accept):
                raise ValueError(name + ': ' + package['label'] + ': acceptCurrent must list distinct versions')
            for version in accept:
                version_parts(version)
        # The first package is the default the phone selects at launch; the line lists the shapes it allows.
        if tuple(kinds) not in line['shapes']:
            raise ValueError(name + ': ' + line['rule'])
        # The accepted versions, per shape and kind where the line names them (after the shape: they depend on it).
        if line['accept'] is not None:
            allowed = line['accept'].get(tuple(kinds), {})
            for package, kind in zip(packages, kinds):
                for version in package['acceptCurrent']:
                    if version not in allowed.get(kind, ()):
                        raise ValueError(name + ': ' + package['label'] + ': a ' + kind + ' package in a release of '
                                         + ' + '.join(tuple(kinds)) + ' on stock ' + spec['stockBase'] + ' accepts glasses only on '
                                         + ' or '.join(allowed.get(kind, ()) or ('no version',)))
        if len({p['zip']['sha256'] for p in packages}) != len(packages):
            raise ValueError(name + ': two packages share one ZIP')
        if spec.get('hosts') != list(line['hosts']):
            raise ValueError(name + ': hosts must be exactly ' + json.dumps(list(line['hosts'])))
    return data['releases']


def refuse_unpinned_stock(name, spec):
    """On a line with stockPin, a STOCK package's ZIP must be that ZIP, by size and SHA-256, whatever base the tree is on.
    Every mode checks the ZIP's bytes against the package's own pin, so refusing the pin is enough; it runs before the
    ZIP is read."""
    line = RELEASE_LINES.get(spec['stockBase'])
    if line is None or not line['stockPin'] or package_kind(spec['firmware'], spec['stockBase']) != 'STOCK':
        return
    if (spec['zip']['bytes'], spec['zip']['sha256']) != (line['stockPin']['bytes'], line['stockPin']['sha256']):
        raise ValueError(name + ': ' + spec['firmware'] + ' is not the official stock ' + spec['stockBase'] + ' ZIP that phone_pins.py pins')


def packages(spec):
    """Each package of a release as the checks below read it: its label (as firmware), the release's stock base and
    hosts, its ZIP and accepted versions, and its kind (TMG or STOCK)."""
    return [{'firmware': p['label'], 'stockBase': spec['stockBase'], 'hosts': spec['hosts'], 'zip': p['zip'], 'acceptCurrent': p['acceptCurrent'],
             'kind': package_kind(p['label'], spec['stockBase'])} for p in spec['packages']]


def package_spec(spec, label=None):
    """The package of a release with that label; with no label, the first (the default)."""
    found = [p for p in packages(spec) if label is None or p['firmware'] == label]
    if not found:
        raise ValueError('no package ' + repr(label) + ' in this release')
    return found[0]


def tree_label_for(spec, tree_label=None):
    """The tree's release label, read only where a check needs it. A TMG package is compared with it. A STOCK package
    on a stockPin line is not: a tree label is TMGn or EMU-ONLY-<NAME>, never STOCK-<base>, and its ZIP is the pinned
    official stock ZIP, never a tree build. So such a package is also checked in an emuOnly tree, whose EMU-ONLY label
    release_label() refuses to read (the private 1.0.7.22 port tree). Every other package reads the label as before."""
    if tree_label:
        return tree_label
    line = RELEASE_LINES.get(spec['stockBase'])
    if line is not None and line['stockPin'] and package_kind(spec['firmware'], spec['stockBase']) == 'STOCK':
        return None
    return release_label()


def phone_release(build, base):
    """build.py's phoneRelease for the base: a build on it may become a phone release. Only true or false is read."""
    value = build.package_shape(base)['phoneRelease']
    if not isinstance(value, bool):
        raise ValueError('stock ' + base + ': build.py phoneRelease must be true or false')
    return value


def phone_stock(build, base):
    """The base's unchanged stock package may be a phone release package: on every phoneRelease base, and on a base
    whose release line sets phoneStock (1.0.7.22). phoneStock must be true or false and needs the line's stockPin, so
    the package it lets through is always the pinned official ZIP. It never lets a TMG build through (phone_release)."""
    release = phone_release(build, base)
    line = RELEASE_LINES.get(base)
    if line is None:
        return release
    if not isinstance(line.get('phoneStock'), bool):
        raise ValueError('stock ' + base + ': the release line\'s phoneStock must be true or false')
    if line['phoneStock'] and not line.get('stockPin'):
        raise ValueError('stock ' + base + ': a release line with phoneStock needs stockPin')
    return release or line['phoneStock']


def refuse_emulator_only(name, spec, build=None, tree_spec=None, tree_label=None):
    """An emulator-only build never becomes a phone release: not on a base that has none, not under an EMU name, and
    not under an emuOnly tree's label or ZIP. Every mode runs this itself, before it reads the release ZIP."""
    build = build or load_build()
    tree_spec = tree_spec if tree_spec is not None else json.loads((FW/'build-inputs.json').read_text())
    tree_label = tree_label_for(spec, tree_label)
    # A TMG build needs a phone release base (build.py phoneRelease). The base's unchanged stock package needs only
    # phone_stock: phoneRelease, or its release line's phoneStock (1.0.7.22).
    stock = package_kind(spec['firmware'], spec['stockBase']) == 'STOCK'
    if not (phone_stock(build, spec['stockBase']) if stock else phone_release(build, spec['stockBase'])):
        raise ValueError(name + ': stock ' + spec['stockBase'] + ' has no phone release (emulator only)')
    if '-EMU-ONLY-' in spec['zip']['input']:
        raise ValueError(name + ': an -EMU-ONLY- ZIP cannot be a phone release')
    # Every mode checks the ZIP's bytes against this pinned SHA-256 before using them, so refusing the pin is enough.
    if spec['zip']['sha256'] in SUPERSEDED_ZIPS:
        raise ValueError(name + ': this ZIP is superseded (' + SUPERSEDED_ZIPS[spec['zip']['sha256']] + ') and cannot be a phone release')
    if build.emu_only(tree_spec):
        if spec['firmware'] == tree_label:
            raise ValueError(name + ': ' + tree_label + ' is the label of an emuOnly tree')
        if spec['zip']['sha256'] == tree_spec['archive']['sha256']:
            raise ValueError(name + ': this is the ZIP of an emuOnly tree')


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


def resolve(spec, inputs, name='release', build=None, tree_spec=None, tree_label=None):
    """The release ZIP under $TURBO_INPUTS, refused if it is an emulator-only build, unless its size and SHA-256 are
    the pinned ones, or unless its own shape and cores are on its stock base."""
    build = build or load_build()
    refuse_emulator_only(name, spec, build, tree_spec, tree_label)
    refuse_unpinned_stock(name, spec)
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
    build = build or load_build()
    tree_spec = tree_spec if tree_spec is not None else json.loads((FW/'build-inputs.json').read_text())
    tree_label = tree_label_for(spec, tree_label)
    refuse_emulator_only(name, spec, build, tree_spec, tree_label)
    refuse_unpinned_stock(name, spec)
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
    # build record pins (bth.BTHSHA256): the tree's build-inputs.json for the tree's label, else the label's release tag.
    # With no record, or no bth block in it, the Bluetooth core must be the stock member.
    changed = set() if kind == 'STOCK' else {'nuttx_ap.bin'}
    record, where = label_record(spec['firmware'], tree_spec, tree_label, records) if kind == 'TMG' else (None, '')
    if record is not None and 'bth' in record:
        changed.add('nuttx_bth.bin')
        if sha256(payloads['nuttx_bth.bin']) != record['bth']['BTHSHA256']:
            raise ValueError(name + ': nuttx_bth.bin is not the BTH image ' + where + ' pins')
    for member, data in payloads.items():
        if member not in changed and data != stock_payloads[member]:
            why = ''
            if member == 'nuttx_bth.bin' and kind == 'TMG':
                why = ' (no BTH image is pinned for %s: %s)' % (spec['firmware'], where if record is None else where + ' has no bth block')
            raise ValueError(name + ': ' + member + ' is not the stock ' + base + ' member' + why)
    if kind == 'STOCK' and manifest_data != stock_manifest:
        raise ValueError(name + ': OtaFileInfo.json is not the stock ' + base + ' manifest')
    # A TMG package carries its own AP: the stock package under a TMG label is refused.
    if kind == 'TMG' and payloads['nuttx_ap.bin'] == stock_payloads['nuttx_ap.bin']:
        raise ValueError(name + ': ' + spec['firmware'] + ' carries the stock ' + base + ' AP; a TMG package must be a TMG build')
    # Never mix cores, and the base in releases.json is the one the ZIP's own cores report.
    if core_identity(build, payloads, base) != core_identity(build, stock_payloads, base):
        raise ValueError(name + ': cores differ from stock ' + base)
    if kind == 'TMG' and spec['firmware'] == tree_label and (spec['zip']['sha256'] != tree_spec['archive']['sha256'] or base != tree_spec['stockBase']):
        raise ValueError(name + ': ' + tree_label + ' is the tree label but this is not the ZIP in build-inputs.json')
    # A package under a released label is that release's ZIP: the one its tag records (whatever RELEASE now says).
    if kind == 'TMG' and spec['firmware'] != tree_label and record is not None and (
            spec['zip']['sha256'] != record.get('archive', {}).get('sha256') or base != record.get('stockBase')):
        raise ValueError(name + ': ' + spec['firmware'] + ' is released as ' + tag_name(spec['firmware']) + ' but this is not the ZIP that tag records')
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


def render(releases, computed):
    names = list(releases)
    if not names:
        raise ValueError('no release to render')
    defined = ['defined(TIO_RELEASE_%s)' % n.upper() for n in names]
    lines = ['// Generated by phone_pins.py from releases.json and the exact release ZIPs; do not edit.',
             '// TIO_RELEASE_<NAME> selects a release (build.sh TIO_RELEASE=cN, turbo-package.sh --release cN). With no',
             '// define, the only release is selected when there is one; with several, no define is a compile error.',
             '#ifndef TIO_FIRMWARE_PINS_H', '#define TIO_FIRMWARE_PINS_H']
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


def compute_all(releases, inputs):
    """Per release, [(pins, members, policy)] for every package in order, each ZIP resolved and checked."""
    build = load_build()
    return {name: [release_pins(name, p, resolve(p, inputs, name, build), build) for p in packages(spec)]
            for name, spec in releases.items()}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--releases', type=Path, default=ED/'releases.json')
    parser.add_argument('--inputs', type=Path, help='$TURBO_INPUTS: the release ZIP paths in releases.json are relative to it')
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--write', type=Path, metavar='DIR')
    mode.add_argument('--check', type=Path, metavar='DIR')
    mode.add_argument('--resolve', metavar='RELEASE', help="print the checked path of that release's ZIP (the first package, or --package)")
    mode.add_argument('--tree-release', action='store_true', help="print the release whose ZIP is the tree's build")
    mode.add_argument('--verify', metavar='RELEASE', help='check --zip is that release (the first package, or --package) and matches its firmware-pins JSON in --dir')
    parser.add_argument('--package', metavar='LABEL', help='with --resolve or --verify: the package of the release with this label (for example STOCK-1.0.6.11)')
    parser.add_argument('--zip', type=Path)
    parser.add_argument('--dir', type=Path, default=ED)
    args = parser.parse_args(argv)
    try:
        if args.tree_release:
            tree = json.loads((FW/'build-inputs.json').read_text())
            if load_build().emu_only(tree):
                raise ValueError('--tree-release: emuOnly tree has no phone release')
        if args.package is not None and args.resolve is None and args.verify is None:
            raise ValueError('--package goes with --resolve or --verify')
        releases = load_releases(args.releases)
        if args.tree_release:
            found = [n for n, s in releases.items() if package_spec(s)['firmware'] == release_label() and package_spec(s)['zip']['sha256'] == tree['archive']['sha256']]
            if not found:
                raise ValueError('no release carries the tree build ' + release_label())
            print(found[0])
            return 0
        if args.resolve is not None:
            if args.inputs is None or args.resolve not in releases:
                raise ValueError('--resolve needs --inputs and a known release')
            print(resolve(package_spec(releases[args.resolve], args.package), args.inputs, args.resolve))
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
        outputs = render(releases, compute_all(releases, args.inputs))
        if args.write is not None:
            args.write.mkdir(parents=True, exist_ok=True)
            for name, data in outputs.items():
                (args.write / name).write_bytes(data)
            print('PHONEPINS_WRITTEN')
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
        print('PHONEPINS_OK ' + ', '.join(releases))
        return 0
    except (OSError, ValueError, KeyError, AssertionError, zipfile.BadZipFile, RuntimeError) as error:
        print(f'PHONEPINS_ERROR: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
