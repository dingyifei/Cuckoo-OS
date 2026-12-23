#!/usr/bin/env python3
"""The commit-level gate cache: a half of the gate (firmware or phone) is skipped when a gate run that ran that half in
full passed on exactly the same inputs. Only scripts/turbo-gate.sh at the commit level reads it; --candidate and
--release never read it. Nothing here touches a device.

  gate_cache.py check  HALF --inputs DIR --stock ZIP --toolchain IMAGE [--app1037 APP] --out KEYFILE
  gate_cache.py record HALF --key KEYFILE --inputs DIR --report REPORT

check computes the half's key into KEYFILE and exits 0 for a hit (a recorded pass with the same key), 1 for anything
else; it prints one line saying which and why. record stores a pass for a key computed by check, when the gate passed,
ran the half's stages and the tree is still clean at the same commit.

What the key covers (every input of the half; a change anywhere means the half runs):
  firmware: every tracked file outside ios-addon/, and in ios-addon/ the files the firmware checks read (test.py, its
            step times and manifest, AppUI.m, releases.json, the firmware pins, and the phone's copies of diagnostics,
            backup_word and the header they include, which tmg4-host compiles, and of the mini-app view, which
            fw-layout's sdk_native compiles); the other $TURBO_INPUTS files and folders the
            firmware checks read (FIRMWARE_EXTERNAL, with the source fonts); the optional lens_metrics.py
            next to the checkout.
  phone:    every tracked file; the stock 1.0.37 app's Info.plist, pinned binaries and FFmpegKit; the stock ZIP of
            every release's stock package, and stock 1.0.7.22.
  Both:     the stock ZIP of the tree's base and the toolchain image (each half reads a build of the tree); the git tags
            (a release's ZIP is the one its tag records, and the font table tests read a tag); the host tools; the
            cache entry's own format version.
No hit when the tree is not clean (any change, any untracked file, any file that git is told to ignore changes to),
when HEAD has no commit, or when the entry is missing, unreadable or for another key.
"""
from pathlib import Path
import argparse, hashlib, json, os, subprocess, sys, time

REPO = Path(__file__).resolve().parents[1]
VERSION = 3
# Inputs under $TURBO_INPUTS that the firmware checks read (stock_base, new_only, the font tables): folders are hashed file by file.
FIRMWARE_EXTERNAL = ('tmg12-emu/stock', 'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip', 'fonts')
FIRMWARE_PHONE_FILES = ('ios-addon/test.py', 'ios-addon/tests/step-seconds.json', 'ios-addon/tests/manifest.json',
                        'ios-addon/AppUI.m', 'ios-addon/releases.json', 'ios-addon/FirmwarePins.h',
                        'ios-addon/diagnostics.c', 'ios-addon/diagnostics.h', 'ios-addon/backup_word.c', 'ios-addon/backup_word.h',
                        'ios-addon/knob_calibration.h',   # diagnostics.h includes it
                        'ios-addon/app.c', 'ios-addon/app.h', 'ios-addon/app_view.c', 'ios-addon/app_view.h')   # fw-layout's sdk_native builds them


def git(*args):
    """git in this repository and no other, whatever GIT_DIR and the caller's other GIT_* variables name, and with its own objects,
    not a local replacement of them (git replace)."""
    env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')} | {'GIT_NO_REPLACE_OBJECTS': '1'}
    return subprocess.run(['git', '-C', str(REPO), *args], capture_output=True, text=True, check=True, env=env).stdout


def clean():
    """No change, no untracked file, and no file whose changes git is told not to show: assume-unchanged (a lower-case letter in
    ls-files -v) or skip-worktree (S)."""
    return (git('status', '--porcelain', '--untracked-files=all') == ''
            and not any(row[0].islower() or row[0] == 'S' for row in git('ls-files', '-v').splitlines()))


def sha_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as stream:
        for block in iter(lambda: stream.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def tools():
    def out(cmd):
        # A tool that gives no answer makes no key: its error text would be another one in every run.
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode:
            raise SystemExit('gate_cache: %s failed, so there is no key: %s' % (' '.join(cmd), r.stderr.strip()))
        return r.stdout.strip()
    return {'python3': out(['python3', '--version']), 'node': out(['node', '--version']),
            'clang': out(['xcrun', 'clang', '--version']).splitlines()[0],
            # The macOS SDK by name, and the one a plain `xcrun clang` takes, which can be another.
            'macosx-sdk': out(['xcrun', '--sdk', 'macosx', '--show-sdk-version']), 'default-sdk': os.path.realpath(out(['xcrun', '--show-sdk-path'])),
            'xcode': out(['xcodebuild', '-version']), 'macos': out(['sw_vers', '-productVersion'])}


def tracked(keep):
    """sha256 over `git ls-tree -r HEAD` rows whose path keep() accepts (mode, type, object, path)."""
    rows = [row for row in git('ls-tree', '-r', '--full-tree', 'HEAD').splitlines() if keep(row.split('\t', 1)[1])]
    return {'files': len(rows), 'sha256': hashlib.sha256('\n'.join(rows).encode()).hexdigest()}


def firmware_file(path):
    if not path.startswith('ios-addon/'):
        return True
    return path in FIRMWARE_PHONE_FILES or (path.startswith('ios-addon/firmware-pins') and path.endswith('.json'))


def external(inputs, rel):
    path = Path(inputs) / rel
    if path.is_file():
        return sha_file(path)
    if not path.is_dir():
        return 'absent'
    rows = ['%s %s' % (f.relative_to(path).as_posix(), sha_file(f)) for f in sorted(path.rglob('*')) if f.is_file()]
    return hashlib.sha256('\n'.join(rows).encode()).hexdigest()


def key(half, args):
    parts = {'version': VERSION, 'half': half, 'tools': tools(), 'stock': sha_file(args.stock), 'toolchain': args.toolchain,
             'tags': hashlib.sha256(git('show-ref', '--tags').encode()).hexdigest()}
    if half == 'firmware':
        parts['tracked'] = tracked(firmware_file)
        parts['external'] = {rel: external(args.inputs, rel) for rel in FIRMWARE_EXTERNAL}
        lens = [p for p in (REPO.parent.parent / 'ds2/tools/lens_metrics.py', REPO.parent / 'ds2/tools/lens_metrics.py') if p.is_file()]
        parts['lensMetrics'] = sha_file(lens[0]) if lens else 'absent'
    else:
        parts['tracked'] = tracked(lambda path: True)
        # host_selectors.py reads the FFmpegKit.
        app = Path(args.app1037)
        parts['app1037'] = {rel: sha_file(app / rel) if (app / rel).is_file() else 'absent' for rel in (
            'Info.plist', 'Runner', 'Frameworks/App.framework/App', 'Frameworks/Flutter.framework/Flutter',
            'Frameworks/RayneoNet.framework/RayneoNet', 'Frameworks/ffmpegkit.framework/ffmpegkit')}
        releases = json.loads((REPO / 'ios-addon/releases.json').read_text())['releases']
        stock = {}
        for name, release in releases.items():
            for package in release['packages'][1:]:
                path = Path(args.inputs) / package['zip']['input']
                stock[package['label']] = sha_file(path) if path.is_file() else 'absent'
        parts['stockPackages'] = stock
        # The firmware of test.py's 1.0.37 host groups (its --stock-1722 default).
        stock1722 = Path(args.inputs) / 'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip'
        parts['stock1722'] = sha_file(stock1722) if stock1722.is_file() else 'absent'
    parts['digest'] = hashlib.sha256(json.dumps(parts, sort_keys=True).encode()).hexdigest()
    return parts


def entry_path(inputs, half, digest):
    return Path(inputs) / 'gate-cache' / ('%s-%s.json' % (half, digest))


def check(args):
    head = git('rev-parse', 'HEAD').strip()
    parts = key(args.half, args)
    parts['head'] = head
    parts['cleanAtStart'] = clean()
    Path(args.out).write_text(json.dumps(parts, indent=1, sort_keys=True) + '\n')
    digest = parts['digest']
    if not parts['cleanAtStart']:
        print('%s half: run (the tree has changes or untracked files; no cache with a dirty tree)' % args.half)
        return 1
    path = entry_path(args.inputs, args.half, digest)
    try:
        entry = json.loads(path.read_text())
    except FileNotFoundError:
        print('%s half: run (no recorded pass for key %s)' % (args.half, digest[:16]))
        return 1
    except (OSError, ValueError) as error:
        print('%s half: run (the cache entry for key %s is unreadable: %s)' % (args.half, digest[:16], error))
        return 1
    want = {k: v for k, v in parts.items() if k not in ('head', 'cleanAtStart')}
    if entry.get('passed') is not True or entry.get('key') != want:
        print('%s half: run (the cache entry for key %s does not match)' % (args.half, digest[:16]))
        return 1
    print('%s half: skip (passed with key %s at %s, %s level, %s)' % (
        args.half, digest[:16], entry.get('head', '?')[:12], entry.get('level', '?'), entry.get('recordedAt', '?')))
    return 0


def record(args):
    parts = json.loads(Path(args.key).read_text())
    report = json.loads(Path(args.report).read_text())
    head = git('rev-parse', 'HEAD').strip()
    if not parts.get('cleanAtStart') or not clean() or head != parts.get('head'):
        print('%s half: not recorded (the tree was not clean, or HEAD moved during the run)' % args.half)
        return 0
    if report.get('status') != 'PASS':
        print('%s half: not recorded (the gate did not pass)' % args.half)
        return 0
    key_parts = {k: v for k, v in parts.items() if k not in ('head', 'cleanAtStart')}
    entry = {'key': key_parts, 'passed': True, 'head': head, 'level': report.get('level'),
             'recordedAt': time.strftime('%Y-%m-%dT%H:%M:%S%z'), 'gateSeconds': report.get('seconds')}
    path = entry_path(args.inputs, args.half, parts['digest'])
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(entry, indent=1, sort_keys=True) + '\n')
    os.replace(temporary, path)
    print('%s half: recorded the pass for key %s' % (args.half, parts['digest'][:16]))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('command', choices=('check', 'record'))
    parser.add_argument('half', choices=('firmware', 'phone'))
    parser.add_argument('--inputs', required=True)
    parser.add_argument('--stock')
    parser.add_argument('--toolchain')
    parser.add_argument('--app1037')
    parser.add_argument('--out')
    parser.add_argument('--key')
    parser.add_argument('--report')
    args = parser.parse_args()
    if args.command == 'check':
        if not (args.stock and args.out and args.toolchain and (args.half == 'firmware' or args.app1037)):
            parser.error('check needs --stock, --out, --toolchain and (phone) --app1037')
        return check(args)
    if not (args.key and args.report):
        parser.error('record needs --key and --report')
    return record(args)


if __name__ == '__main__':
    sys.exit(main())
