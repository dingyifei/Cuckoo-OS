"""Does the resource area in use hold the right bt_controller.bin? Offline; reads only.

  python3 -I tools/flash-dump/check_resource.py <folder from the phone's Flash copy page> --zip <stock ZIP of the firmware on the glasses> [--zip <another>]

The glasses have two resource areas, A (region 3) and B (region 4). The one in use is mounted as /mnt/nand_resource, the other as
/mnt/nand_resource_backup. Prints which one is in use and from what that was read, and the file's SHA-256 in both. Two signs:
  NOR word   the 32-bit word at 0x188044 of the main NOR, the one the firmware tests when it mounts the areas: 0x5a5a5a5a means B,
             every other value A. Only in a copy with the personal areas (region 7).
  file list  region 0 lists names and sizes under both mount points: the areas must be the ones it lists, the right way round.
Signs that disagree, or a list that fits neither way, are never decided. One of three results, also as the exit code:
  0 RIGHT       the area in use holds the first ZIP's bt_controller.bin, byte for byte
  1 WRONG       it holds another one, a damaged one or none
  3 CAN'T TELL  the copy does not show it: the area in use is not certain, a part is missing, changed, outdated or of other
                firmware, the phone later saw other firmware on the glasses (only C39 and later write that down), its unreadable
                pages are not counted or lie where it matters, or the file system does not check out. Also any unexpected error
                of this tool
If the list fits both ways (both areas hold the same files) and there is no NOR word, the area in use stays open; the result is then
RIGHT or WRONG only when it is the same for both areas. There is no result with
  4             wrong arguments, or --help
  5             a ZIP that is missing, damaged, not what its own OtaFileInfo.json says, or without bt_controller.bin
The answer is the last line of the output. No line that starts with RESULT means no answer, whatever the exit code: Python itself
ends with 1 or 2 when it cannot run this file.
Further ZIPs only name what an area holds. RIGHT says nothing about the rest of the area."""
from pathlib import Path
import argparse
import hashlib
import json
import struct
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_backup import BAD_ARGUMENTS, BAD_ZIP, MANIFEST, NO_ANSWER, about, guarded, package_of, say, sha
from littlefs_read import Image, LittlefsError
NAME, AREAS, BYTES, SEGMENT, PAGE = 'bt_controller.bin', {3: 'A', 4: 'B'}, 80 * 131072, 0x200000, 2048
WORD, IS_B = 0x188044, 0x5a5a5a5a
IN_USE, STANDBY = '/mnt/nand_resource/', '/mnt/nand_resource_backup/'
RIGHT, WRONG, CANT_TELL = 0, 1, 3
SAID = {RIGHT: "RIGHT, the resource area in use holds this ZIP's bt_controller.bin",
        WRONG: "WRONG, the resource area in use does not hold this ZIP's bt_controller.bin",
        CANT_TELL: "CAN'T TELL, the copy does not show it"}


class Open(Exception):
    """Why the copy does not show something."""


def need(ok, why):
    if not ok:
        raise Open(why)


def parts(folder):
    """{region: {offset: row}} of a copy that is of one firmware and not outdated (check_backup.py's rule, here for every region used)."""
    lines, why = about(folder)
    say(*lines)
    need(not why, why)
    record, out = json.loads((folder / 'manifest.json').read_text()), {}
    for r in record['segments'].values():
        if r.get('state') == 'ok' and r.get('region') in (0, 7, *AREAS):
            need(r.get('build') == record['build'], 'a part of region %d is of other firmware than the copy' % r['region'])
            out.setdefault(r['region'], {})[r.get('offset')] = r
    return out


def part(folder, rows, region, at, length):
    """The bytes of one part, as the phone received them, and its unreadable pages."""
    r, name = rows.get(region, {}).get(at), 'region %d, part at %#x' % (region, at)
    need(r and r.get('length') == length, '%s: not in the copy' % name)
    number = lambda v: type(v) is int and v >= 0
    need(number(r.get('lost')) and isinstance(r.get('lostPages'), list) and all(map(number, r['lostPages'])) and len(r['lostPages']) <= r['lost'],
         '%s: its unreadable pages are not counted' % name)
    try:
        with open(folder / ('region-%02d.img' % region), 'rb') as f:
            f.seek(at)
            data = f.read(length)
    except OSError as e:
        raise Open('%s: %s' % (name, type(e).__name__))
    need(sha(data) == r.get('sha256'), '%s: not the one the phone received' % name)
    return data, set(range(at // PAGE, (at + length) // PAGE)) if r['lost'] > len(r['lostPages']) else set(r['lostPages'])


def area(folder, rows, region):
    """({path: size}, the file's bytes, or None with a reason) of one area. Open when the copy does not show it."""
    image, lost = b'', set()
    for at in range(0, BYTES, SEGMENT):
        data, gone = part(folder, rows, region, at, SEGMENT)
        image, lost = image + data, lost | gone
    if image.count(b'\xff') == len(image):
        need(not lost, 'every readable byte is erased, but %d pages could not be read' % len(lost))
        return {}, None, 'never written'
    try:
        fs = Image(image)
    except LittlefsError as e:
        raise Open('the file system cannot be read: %s%s' % (e, '; %d pages were unreadable' % len(lost) if lost else ''))
    need(not lost & fs.pages, "an unreadable page lies in the file system's own records")
    sizes, fs.pages = {p: fs.size(p) for p in fs.files}, set()
    if '/' + NAME not in sizes:
        return sizes, None, 'no %s' % NAME
    try:
        data, why = fs.content('/' + NAME), None
    except LittlefsError as e:
        data, why = None, '%s is damaged (%s)' % (NAME, e)
    if lost & fs.pages:
        return sizes, None, Open('unreadable pages in %s' % NAME)
    return sizes, data, why


def listed(folder, rows):
    """{mount point: {path: size}} from the list of files."""
    r = rows.get(0, {}).get(0)
    try:
        text = (folder / 'region-00-inventory.txt').read_bytes()
    except OSError:
        raise Open('no list of files')
    need(r and sha(text) == r.get('sha256'), 'the list of files is not the one the phone received')
    lines, out = text.decode('utf-8', 'replace').splitlines(), {IN_USE: {}, STANDBY: {}}
    need(lines[:1] == ['TIO-DUMP-INVENTORY 1'] and lines[-1:] == ['end'], 'the list of files is not whole')
    for line in lines:
        word, _, rest = line.partition(' ')
        for root in out:
            need(not (word == 'x' and (rest + '/').startswith(root)), 'the list could not open %s' % rest)
            if word == 'f' and ' ' + root in line:
                size, _, path = rest.partition(' ')
                need(size.isdigit(), 'the list has no size for %s' % path)
                out[root]['/' + path[len(root):]] = int(size)
    return out


def nor_word(folder, rows):
    """The selector word, or None when the copy has no region 7 there."""
    at = WORD // SEGMENT * SEGMENT
    if at not in rows.get(7, {}):
        return None
    data, lost = part(folder, rows, 7, at, SEGMENT)
    need(not lost, 'the NOR part has unreadable pages')
    return struct.unpack('<I', data[WORD - at:WORD - at + 4])[0]


def judge(folder, want, names):
    """want: the expected bytes; names: {sha256: ZIP}. Prints what it finds; returns the result."""
    rows, seen = parts(folder), {}
    for n in AREAS:
        try:
            seen[n] = area(folder, rows, n)
            sizes, data, why = seen[n]
            said = '%d files, ' % len(sizes) + (str(why) if data is None else '%s %d bytes, sha256 %s, %s' % (
                NAME, len(data), sha(data), 'that of ' + names[sha(data)] if sha(data) in names else 'of none of the ZIPs given'))
        except Open as e:
            said = "can't tell: %s" % e
        say('area %s (region %d): %s' % (AREAS[n], n, said))
    word = nor_word(folder, rows)
    print('NOR word at %#x: %s' % (WORD, 'not in this copy (no region 7)' if word is None else '%#010x, area %s in use' % (word, 'B' if word == IS_B else 'A')))
    mounts, fits = listed(folder, rows), []
    for use, other in ((3, 4), (4, 3)):
        if all(n not in seen or seen[n][0] == mounts[root] for n, root in ((use, IN_USE), (other, STANDBY))):
            fits.append(use)
    both = len(fits) == 2
    print('file list: %s' % ('area %s in use' % AREAS[fits[0]] if len(fits) == 1 else 'fits both ways' if both else 'fits neither way'))
    need(fits, 'the list of files does not show the two areas as they are in the copy')
    if word is not None:
        use = 4 if word == IS_B else 3
        need(use in fits, 'the NOR word and the list of files disagree about the area in use')
        fits = [use]
    print('in use: %s' % ('area %s (region %d)' % (AREAS[fits[0]], fits[0]) if len(fits) == 1 else "can't tell which area, the result is for both"))
    results = set()
    for n in fits:
        need(n in seen, 'area %s is not shown by the copy' % AREAS[n])
        if isinstance(seen[n][2], Open):
            raise seen[n][2]
        results.add(RIGHT if seen[n][1] == want else WRONG)
    need(len(results) == 1, 'it would be right with one area in use and wrong with the other')
    return results.pop()


def run(argv):
    p = argparse.ArgumentParser(description='Which bt_controller.bin does the resource area in use hold?', epilog=NO_ANSWER)
    p.add_argument('dump', type=Path)
    p.add_argument('--zip', type=Path, required=True, action='append', help='the stock ZIP of the firmware on the glasses; more ZIPs only name what an area holds')
    try:
        a = p.parse_args(argv)
    except SystemExit:
        return BAD_ARGUMENTS
    files, names = [], {}
    for path in a.zip:
        try:
            package, digest = package_of(path)
            row = next((r for r in json.loads(package[MANIFEST]) if r['Name'] == NAME), None)
            if NAME not in package or not row or len(package[NAME]) != row.get('Size') or hashlib.md5(package[NAME]).hexdigest() != str(row.get('Md5', '')).lower():
                raise ValueError('has no %s as its own %s lists it' % (NAME, MANIFEST))
        except ValueError as e:
            say('the ZIP %s %s' % (path.name, e))
            print('RESULT: none, nothing was judged: give the right ZIP')
            return BAD_ZIP
        files.append(package[NAME])
        names.setdefault(sha(files[-1]), path.name)
        say('ZIP: %s, sha256 %s; its %s: %d bytes, sha256 %s' % (path.name, digest, NAME, len(files[-1]), sha(files[-1])))
    try:
        result = judge(a.dump, files[0], names)
    except Open as e:
        say("can't tell: %s" % e)
        result = CANT_TELL
    print('RESULT: %s' % SAID[result])
    return result


def main(argv=None):
    return guarded(run, argv, SAID[CANT_TELL], CANT_TELL)


if __name__ == '__main__':
    sys.exit(main())
