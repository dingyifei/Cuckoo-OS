"""Is the recovery backup in a flash dump the package we think it is? Offline; reads only.

  python3 -I tools/flash-dump/check_backup.py <folder from the phone's Flash copy page> --zip <firmware ZIP> [--zip <another>]

The ZIP is the package the backup should hold. On 1.0.6.11 firmware, and on Cuckoo OS for 1.0.7.22 once the app's Glasses runtime
page says "Backup complete", that is the ZIP of the firmware that runs on the glasses. RayNeo's own 1.0.7.22 does not renew the backup:
then it is the ZIP of the firmware that ran before it (see README.md). --zip can be given more than once: the output then says which of
the ZIPs the backup holds, and the result is for the first one.

Prints the glasses' firmware and when the oldest and the newest part were read. Reads region 6 of the dump (the nand_ota partition, littlefs), finds OtaFileInfo.json and compares every member the glasses
keep there (BurnMode 1 and 2) with the ZIP by SHA-256. One of four results, also as the exit code:
  0 COMPLETE    OtaFileInfo.json and every member that it keeps are there, each with the ZIP's bytes. After a transfer the
                glasses write a shorter list, only the rows of the members they keep: that exact form counts too, and so does
                the exact form in which TMG27's backup refresh writes those rows (indented, see lists_of)
  1 INCOMPLETE  something of a backup is there, but not all of it, or not this ZIP's bytes
  2 ABSENT      the partition is readable and holds no backup (or was never written)
  3 READ ERROR  the dump does not show it: region 6 is missing or damaged, an unreadable page lies where it matters, the
                file list and the parts of region 6 are of different firmware, the manifest does not name the firmware of
                the copy and of every part, or does not count the unreadable pages of each part of region 6, or the phone
                found that the glasses' backup changed after the copy began, or later saw other firmware on them
                (only C39 and later write that down). Also any unexpected error of this tool
There is no result, and the backup was not judged, with
  4             wrong arguments, or --help
  5             a ZIP that is missing, damaged, or not what its own OtaFileInfo.json says
The answer is the last line of the output. No line that starts with RESULT means no answer, whatever the exit code: Python itself
ends with 1 or 2 when it cannot run this file.
COMPLETE says that the files are right. Files that the list does not name are not compared. It does not say that the glasses can restore from them."""
from pathlib import Path
import argparse
import hashlib
import json
import re
import sys
import time
import traceback
import zipfile
import zlib
sys.path.insert(0, str(Path(__file__).resolve().parent))
from littlefs_read import Image, LittlefsError
REGION, BYTES, SEGMENT, MANIFEST, INSTALLER = 6, 144 * 131072, 0x200000, 'OtaFileInfo.json', 'nuttx_ota.bin'
COMPLETE, INCOMPLETE, ABSENT, READ_ERROR, BAD_ARGUMENTS, BAD_ZIP = range(6)
NAMES = ('COMPLETE', 'INCOMPLETE', 'ABSENT', 'READ ERROR')
sha = lambda b: hashlib.sha256(b).hexdigest()

NO_ANSWER = 'The answer is the last line. No line that starts with RESULT means no answer, whatever the exit code.'


def say(*lines):
    """Prints what may hold text from the copy: one line each, control characters escaped, and never a line that looks like the result."""
    for line in lines:
        line = ''.join(c if c.isprintable() else c.encode('unicode_escape').decode() for c in line)
        print('  ' + line if line.startswith('RESULT') else line)


def kept(manifest):
    """{name: row} of the members the glasses keep, from an OtaFileInfo.json."""
    rows = json.loads(manifest)
    if not isinstance(rows, list) or not all(isinstance(r, dict) and isinstance(r.get('Name'), str) for r in rows):
        raise ValueError('not a list of members')
    return {r['Name']: r for r in rows if r.get('BurnMode') in (1, 2)}


def lists_of(manifest):
    """The three forms in which the glasses keep a package's list, each built here from the ZIP's own rows and compared byte for byte:
    the package's own bytes; the list that stock firmware writes after a transfer: only the rows it keeps, same fields, same order,
    no spaces (seen in the emulator after an update); and the list that TMG27's backup refresh writes: the same kept rows, indented by
    two spaces, one newline at the end. The refresh renders a template that the firmware build makes with json.dumps(rows, indent=2)
    + '\\n' from the package's kept rows (firmware/build.py recovery_table, check_recovery_table) and fills in only nuttx_ap.bin's MD5
    (firmware/src/recovery-v1/backup_manifest.c format, backup_refresh.c, where it is rendered, written to a temporary and renamed)."""
    rows = [r for r in json.loads(manifest) if r.get('BurnMode') in (1, 2)]
    return {manifest: "the ZIP's, byte for byte",
            json.dumps(rows, separators=(',', ':'), ensure_ascii=False).encode(): "the ZIP's kept rows as the glasses write them, byte for byte",
            (json.dumps(rows, indent=2) + '\n').encode(): "the ZIP's kept rows as TMG27's backup refresh writes them, byte for byte"}


def package_of(path):
    """({member: bytes}, SHA-256) of a firmware ZIP that is whole: it opens, lists its members, has them, and each has its listed size and MD5."""
    try:
        with zipfile.ZipFile(path) as z:
            package = {n: z.read(n) for n in z.namelist()}
        digest = sha(Path(path).read_bytes())
    except (OSError, zipfile.BadZipFile, zlib.error, EOFError, ValueError, RuntimeError) as e:   # RuntimeError: also an unknown compression
        raise ValueError('cannot be read (%s: %s)' % (type(e).__name__, e))
    if MANIFEST not in package:
        raise ValueError('has no %s: not a firmware ZIP' % MANIFEST)
    try:
        want = kept(package[MANIFEST])
    except ValueError as e:
        raise ValueError('its %s does not parse (%s)' % (MANIFEST, e))
    if INSTALLER not in want:
        raise ValueError('its %s does not list %s' % (MANIFEST, INSTALLER))
    wrong = sorted(n for n, r in want.items() if n not in package or len(package[n]) != r.get('Size') or hashlib.md5(package[n]).hexdigest() != str(r.get('Md5', '')).lower())
    if wrong:
        raise ValueError('is not what its own %s says: %s' % (MANIFEST, ', '.join(wrong)))
    return package, digest


def last_stop(record):
    """[one line on why the phone's last run stopped], or [] without one. For the reader only: no result depends on it."""
    last = record.get('lastStop')
    if last is None:
        return []
    number = lambda v, top: type(v) is int and 0 < v < top
    if not isinstance(last, dict) or not re.fullmatch(r'flashDump\.problem\.[A-Za-z0-9]{1,40}', str(last.get('problem'))) or not number(last.get('at'), 1 << 32):
        return ['last stop: not readable']
    return ['last stop: %s, %s%s%s' % (time.strftime('%Y-%m-%d %H:%M:%S %z', time.localtime(last['at'])), last['problem'].rsplit('.', 1)[1],
                                       ', the glasses\' result %d' % last['result'] if number(last.get('result'), 256) else '',
                                       ', at part %s' % last['part'] if re.fullmatch('[0-9]{1,2}[.][0-9a-f]{1,8}', str(last.get('part'))) else '')]


def about(folder):
    """(lines on the firmware and the times of the parts, why the dump cannot be judged or None). The phone's rule for a copy
    that is out of date (FlashDump.m, outdated) ends here in a reason: such a copy gets no result about the backup."""
    try:
        record = json.loads((Path(folder) / 'manifest.json').read_text())
        rows = [r for r in record['segments'].values() if r.get('state') == 'ok']
        named = lambda b: isinstance(b, str) and re.fullmatch('[0-9a-f]{64}', b) is not None
        unnamed = sum(not named(r.get('build')) for r in rows)
        times = sorted(r['at'] for r in rows if isinstance(r.get('at'), (int, float)))
        build, parts = record.get('build'), {r.get('build') for r in rows if r.get('region') in (0, REGION)}
    except (OSError, ValueError, KeyError, AttributeError, TypeError) as e:
        return [], 'the manifest cannot be read (%s)' % type(e).__name__
    when = lambda t: time.strftime('%Y-%m-%d %H:%M:%S %z', time.localtime(t))
    lines = ['firmware: %s, build %s' % (record.get('firmware') or 'no label', build) if build else
             'firmware: the manifest does not say',
             'parts read: %s' % ('oldest %s, newest %s' % (when(times[0]), when(times[-1])) if times else 'the manifest has no times')] + last_stop(record)
    if record.get('otherFirmware'):
        return lines, 'the phone saw other firmware on the glasses after this copy: it does not show what they hold now, and is not judged'
    if record.get('outdated'):
        return lines, 'the glasses\' backup changed after this copy began: the copy shows an older state and is not judged'
    if not named(build) or unnamed:
        return lines, 'the manifest does not name the firmware of %s: whether the copy is of one firmware is not known, so it is not judged' % (
            'the copy' if not named(build) else '%d of %d parts' % (unnamed, len(rows)))
    if len(parts | ({build} if parts else set())) > 1:
        return lines, 'the file list and the parts of region 6 are of different firmware: %s' % ', '.join(sorted(parts | {build}))
    return lines, None


def load(folder):
    """(image, unreadable pages) of region 6, or a reason string."""
    folder = Path(folder)
    try:
        record = json.loads((folder / 'manifest.json').read_text())
        rows = [r for r in record['segments'].values() if r.get('region') == REGION]
        image = (folder / 'region-06.img').read_bytes()
    except (OSError, ValueError, KeyError, AttributeError) as e:
        return 'the dump has no readable manifest and region 6 (%s)' % type(e).__name__
    if len(image) != BYTES:
        return 'region 6 has %d of %d bytes' % (len(image), BYTES)
    have, lost = {}, set()
    number = lambda v: type(v) is int and v >= 0
    for r in rows:
        if r.get('state') == 'ok':
            if not number(r.get('lost')) or not isinstance(r.get('lostPages'), list) or not all(map(number, r['lostPages'])) or len(r['lostPages']) > r['lost']:
                return 'the manifest does not say how many pages could not be read in the part of region 6 at %s' % (hex(r['offset']) if number(r.get('offset')) else '?')
            have[r['offset']] = r
            if r['lost'] > len(r['lostPages']):                      # the glasses name the first eight only
                lost.update(range(r['offset'] // 2048, (r['offset'] + r['length']) // 2048))
            lost.update(r['lostPages'])
    for at in range(0, BYTES, SEGMENT):
        n = min(SEGMENT, BYTES - at)
        if at not in have or have[at]['length'] != n:
            return 'region 6 is not complete: no part at %#x' % at
        if sha(image[at:at + n]) != have[at].get('sha256'):
            return 'the part of region 6 at %#x is not the one the phone received' % at
    return image, lost


def check(image, lost, package):
    """(result, lines) for the partition image against {member: bytes} of a ZIP that package_of() has accepted."""
    want, forms = kept(package[MANIFEST]), lists_of(package[MANIFEST])
    if image.count(b'\xff') == len(image):
        return (READ_ERROR, ['every readable byte is erased, but %d pages could not be read' % len(lost)]) if lost else (ABSENT, ['the partition was never written'])
    try:
        fs = Image(image)
    except LittlefsError as e:
        return READ_ERROR, ['the file system cannot be read: %s%s' % (e, '; %d pages were unreadable' % len(lost) if lost else '')]
    if lost & fs.pages:
        return READ_ERROR, ['an unreadable page lies in the file system\'s own records (region pages %s)' % sorted(lost & fs.pages)[:8]]
    names = {p[1:] for p in fs.files if p.count('/') == 1}
    lines, bad, unsure = ['files: %s' % (', '.join('%s (%d)' % (n, fs.size('/' + n)) for n in sorted(names)) or 'none')], [], []

    def content(name):
        before, fs.pages = fs.pages, set()
        try:
            data = fs.content('/' + name)
            if lost & fs.pages:
                unsure.append('%s: unreadable pages' % name)
                return None
            return data
        except LittlefsError as e:                                  # an unreadable page with block pointers also ends here
            if lost & fs.pages:
                unsure.append('%s: unreadable pages' % name)
            else:
                bad.append('%s: damaged (%s)' % (name, e))
            return None
        finally:
            fs.pages |= before
    own = None
    if MANIFEST in names:
        raw = content(MANIFEST)
        if raw is not None:
            try:
                own = kept(raw)
            except ValueError:
                bad.append('%s does not parse' % MANIFEST)
        if own is not None:
            if INSTALLER not in own:
                bad.append('%s does not list %s: a two-step restore would stop' % (MANIFEST, INSTALLER))
            if set(own) != set(want):
                bad.append('the manifest lists %s, the ZIP %s' % (sorted(own), sorted(want)))
            if raw in forms:
                lines.append('manifest: %s' % forms[raw])
    elif not names & set(want):
        return ABSENT, lines + ['no %s and none of the members' % MANIFEST]
    else:
        bad.append('no %s: the installer would not use this backup' % MANIFEST)
    if own is not None:                                             # the backup against its own manifest, whatever the ZIP
        wrong = []
        for name, row in sorted(own.items()):
            data = content(name) if name in names else None
            if name in names and data is None:
                continue                                           # unreadable or damaged: content() has said so
            if data is None or len(data) != row.get('Size') or hashlib.md5(data).hexdigest() != str(row.get('Md5', '')).lower():
                wrong.append(name)
        lines.append('against its own manifest: %s' % ('not right: ' + ', '.join(wrong) if wrong else 'not all files can be read' if unsure or bad else 'all %d listed files are there with the right size and MD5' % len(own)))
        bad += ['%s: not what the backup\'s own manifest says' % n for n in wrong]
        if raw not in forms:                                        # the installer follows this list, so every byte of it counts
            bad.append('%s: not the ZIP\'s bytes (%d of %d bytes, sha256 %s)' % (MANIFEST, len(raw), len(package[MANIFEST]), sha(raw)))
    same = others = 0
    for name in sorted(want):
        if name not in names:
            bad.append('%s: missing' % name)
            continue
        data = content(name)
        if data is None:
            continue
        if sha(data) == sha(package[name]):
            same += 1
            lines.append('%s: equal, sha256 %s' % (name, sha(data)))
        else:
            others += own is not None and name in own and str(own[name].get('Md5', '')).lower() == hashlib.md5(data).hexdigest()
            bad.append('%s: not the ZIP\'s bytes (%d of %d bytes, sha256 %s)' % (name, len(data), len(package[name]), sha(data)))
    if bad and others and others + same == len(want):
        lines.append('every member matches the backup\'s own manifest: this is a whole backup of another package')
    if unsure:
        return READ_ERROR, lines + list(dict.fromkeys(unsure + bad))
    return (INCOMPLETE if bad else COMPLETE), lines + list(dict.fromkeys(bad))


def run(argv):
    p = argparse.ArgumentParser(description='Compare the recovery backup in a flash dump with a firmware ZIP.', epilog=NO_ANSWER)
    p.add_argument('dump', type=Path)
    p.add_argument('--zip', type=Path, required=True, action='append', help='the firmware ZIP the backup should hold: that of the firmware that runs on the glasses, on Cuckoo OS for 1.0.7.22 once Glasses runtime in the app says "Backup complete". RayNeo\'s own 1.0.7.22 does not renew the backup: then that of the firmware that ran before it. Can be given more than once, to learn which one the backup holds; the result is for the first')
    try:
        a = p.parse_args(argv)
    except SystemExit:
        return BAD_ARGUMENTS                                         # --help too: 0 means COMPLETE and nothing else
    packages = []
    for path in a.zip:                                               # every ZIP before anything is judged
        try:
            packages.append((path, *package_of(path)))
        except ValueError as e:
            say('the ZIP %s %s' % (path.name, e))
            print('RESULT: none, the backup was not judged: give the right ZIP')
            return BAD_ZIP
    got, results = load(a.dump), []
    lines, mixed = about(a.dump)
    say(*lines)
    got = mixed or got
    for path, package, digest in packages:
        say('ZIP: %s, sha256 %s' % (path.name, digest))
        result, lines = (READ_ERROR, [got]) if isinstance(got, str) else check(*got, package)
        results.append(result)
        say(*lines)
        if len(a.zip) > 1:
            print('with this ZIP: %s' % NAMES[result])
    if COMPLETE in results:
        say('the backup holds: %s' % a.zip[results.index(COMPLETE)].name)
    result = results[0]                                              # the first ZIP is the one that is expected
    print('RESULT: %s' % NAMES[result])
    return result


def guarded(run, argv, name, result):
    """run(argv). An error that nobody thought of gives no answer about the copy: it ends like one that the copy does not show."""
    try:
        return run(argv)
    except Exception as e:
        traceback.print_exc()
        print('an unexpected error of this tool (%s): nothing was judged' % type(e).__name__)
        print('RESULT: %s' % name)
        return result


def main(argv=None):
    return guarded(run, argv, NAMES[READ_ERROR], READ_ERROR)


if __name__ == '__main__':
    sys.exit(main())
