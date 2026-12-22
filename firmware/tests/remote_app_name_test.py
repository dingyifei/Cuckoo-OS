#!/usr/bin/env python3
"""The app name the remote admits inside stock Navigation (remote_native.c input_allowed) is the name stock's launcher
table gives its Navigation entry, read from the stock AP itself (owner decision of 2026-11-14; phase F4). The chain is
the one of the tree's stock base (build-inputs.json stockBase); --stock must be that base's stock ZIP.

1.0.6.11, every step decoded from the image: stock launch-by-index is the one place in the AP flash where
`cmp r0,#7; [one halfword]; bhi; ldr r3,[pc,#imm]; lsls r0,r0,#4; ldr r0,[r3,r0]` occurs (a halfword scan that must
find exactly one hit; it cannot see a differently scheduled copy of the same code, and then fails rather than passes),
so the table has 8 entries of 16 bytes at the literal; entry 4 word 0 is a .data
address, mapped to a file offset by rebase_apply.data_offset (the .data copy descriptor, checked against
KNOWN_DATA_DELTA); the bytes there, up to the NUL, must equal the one string literal in input_allowed(). Every other
entry's word 0 must map to a NUL-preceded, NUL-terminated printable string too, so a moved table fails here.
An AP without exactly one such sequence is refused (1.0.5.12's launcher has 7 entries).

1.0.7.22 (port step S3): stock has no launch-by-index there; the menu launches a record's id text, and stock reaches its
app table by id. The chain, every step decoded from the image:
1. Stock's id-to-index function is the one place in the AP flash where the loop `movs r4,#0; movs r6,#stride;
   ldr.w r8,[pc,#imm]; mul r3,r6,r4; mov r1,r5; ldr.w r0,[r8,r3]; bl <compare>; cbz r0; adds r4,#1; cmp r4,#count; bne`
   (back to the mul) occurs: it compares the id with word 0 of each entry, so word 0 is the app id. The loop must give
   9 entries of 20 bytes.
2. Stock's entry lookup (the function stock's launch by id calls; it launches nothing for an id it does not find) is
   the one bl to that function followed by `cmp r0,#count-1; bls` whose target is `movs r3,#stride; ldr r4,[pc,#imm];
   mla r0,r3,r0,r4` with the same table literal. After it the lookup compares the id (`mov r0,r4; ldr r1,[pc,#imm];
   bl <the same compare>`) with exactly two more ids, which must be printable strings in .data as well.
3. Entry 4's word 0 must equal input_allowed's literal, as on 1.0.6.11 (Navigation is still entry 4: the port lane
   global-remote-v1 read it), and every entry's word 0 must be a NUL-preceded, NUL-terminated printable string.
4. The module's own record ids (menu_records.h m8_record_ids, the ids of the module tiles in stock's list) are none of
   the 11 ids stock's lookup knows: m8_records_append drops every stock record that carries one of our ids, so a
   collision would hide a stock app. Ids that reach stock's list from elsewhere (a service's stored list) are not seen.
5. The names in focus_list.h's fm_app_art are the nine table names, each with the icon row of its app, and neither of the
   two other ids is there. The glasses match RayNeo's tiles by these names; an app that a later RayNeo release renames
   would silently go back to its own picture.

Prints names as SHA-256 and length only. The source holds no stock address, so rebase_apply's leftover scan of tests/
stays clean.

The navigation service holds a second copy of the name (owner decision O6: stock Navigation on top ends the module's
own route). It must be the one string literal in nav_service.c's stock_navigation(), defined exactly once, and equal
the same stock entry, so a stock rename fails here for both files.

  python3 -I firmware/tests/remote_app_name_test.py --stock <the tree's stock ZIP> [--remote <remote_native.c>]
      [--nav <nav_service.c>] [--records <menu_records.h>] [--list <focus_list.h>]
"""
from pathlib import Path
import argparse, hashlib, importlib.util, json, re, struct, zipfile

FW = Path(__file__).resolve().parents[1]
NAVIGATION_ENTRY = 4
LAUNCHER_SHAPE = {'1.0.6.11': (8, 16), '1.0.7.22': (9, 20)}   # stockBase: (entries, entry bytes) of stock's launcher table
ICONS_10722 = ('recorder', 'live-captions', 'live-assist', 'todo', 'map', 'teleprompter', 'lifelog', 'do-not-disturb', 'translation')   # each entry's icon (tools/encode_icons.py NAMES), in the table's order
EXTRA_IDS_10722 = 2                                          # ids the 1.0.7.22 entry lookup compares beside the table


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def tree_base():
    """build.py's stock_base of build-inputs.json: the base whose chain this test runs."""
    build = load(FW/'build.py', 'remote_app_name_build')
    base = build.stock_base(json.loads((FW/'build-inputs.json').read_text()))
    assert base in LAUNCHER_SHAPE, 'remote_app_name_test: no launcher chain for stockBase %s' % base
    return base


def read_ap(path):
    with zipfile.ZipFile(path) as z:
        return z.read('nuttx_ap.bin')


def bl_target(at, h1, h2):
    """Target of a Thumb-2 bl at address `at`, or None when the two halfwords are not a bl."""
    if h1 >> 11 != 0x1e or h2 & 0xd000 != 0xd000:
        return None
    s = (h1 >> 10) & 1
    i1, i2 = 1 - (((h2 >> 13) & 1) ^ s), 1 - (((h2 >> 11) & 1) ^ s)
    off = (s << 24) | (i1 << 23) | (i2 << 22) | ((h1 & 0x3ff) << 12) | ((h2 & 0x7ff) << 1)
    return at + 4 + (off - (1 << 25) if s else off)


def b_target(at, h):
    """Target of a 16-bit conditional branch (b<cond> T1) at address `at`."""
    imm = h & 0xff
    return at + 4 + 2 * (imm - 256 if imm & 0x80 else imm)


def literal(ap, flash, at, imm):
    """The word a pc-relative load at address `at` with byte offset `imm` reads."""
    return struct.unpack_from('<I', ap, ((at + 4) & ~3) + imm - flash)[0]


class Data:
    """rebase_apply.data_copy of the image, read once (it hashes the whole image on every call)."""
    def __init__(self, ap, rebase):
        self.ap = ap
        self.src, self.end, self.dst, self.delta = rebase.data_copy(ap)

    def offset(self, va):
        assert self.dst <= va < self.dst + (self.end - self.src), 'an address is not in the copied data range'
        return va - self.delta

    def word(self, va):
        return struct.unpack_from('<I', self.ap, self.offset(va))[0]

    def string(self, va, what):
        off = self.offset(va)
        end = self.ap.index(b'\0', off)
        s = self.ap[off:end]
        assert self.ap[off - 1] == 0 and 0 < len(s) < 64 and all(0x20 < c < 0x7f for c in s), '%s is not a string' % what
        return s


def launcher_10611(ap, rebase, h):
    """(table, function, entry names, extra ids, how) through the 1.0.6.11 launch-by-index sequence."""
    hits = [i for i in range(len(h) - 6) if h[i] == 0x2807 and h[i + 2] & 0xff00 == 0xd800 and h[i + 3] & 0xff00 == 0x4b00
            and h[i + 4] == 0x0100 and h[i + 5] == 0x5818]
    assert len(hits) == 1, 'launch-by-index: %d candidate sequences, want exactly 1' % len(hits)
    f = rebase.FLASH + 2 * hits[0] - 2   # the function starts one halfword (its push) before the cmp
    ldr = h[hits[0] + 3]
    at = rebase.FLASH + 2 * (hits[0] + 3)   # the ldr r3,[pc,#imm]
    table = struct.unpack_from('<I', ap, ((at + 4) & ~3) + 4 * (ldr & 0xff) - rebase.FLASH)[0]
    names = []
    for i in range(LAUNCHER_SHAPE['1.0.6.11'][0]):
        word = struct.unpack_from('<I', ap, rebase.data_offset(ap, table + 16 * i))[0]
        off = rebase.data_offset(ap, word)
        end = ap.index(b'\0', off)
        s = ap[off:end]
        assert ap[off - 1] == 0 and 0 < len(s) < 64 and all(0x20 < c < 0x7f for c in s), 'entry %d word 0 is not a string' % i
        names.append(s)
    return table, f, names, [], 'the launch-by-index sequence at %#x' % f


def id_loop(ap, flash, h):
    """(halfword index of `movs r4,#0`, table, stride, count, compare target) of the 1.0.7.22 id-to-index loop."""
    hits = []
    for m in re.finditer(rb'(?=\x00\x24.\x26\xdf\xf8)', ap, re.S):
        i = m.start() // 2
        if m.start() & 1 or i >= len(h) - 15:
            continue
        if not (h[i + 1] & 0xff00 == 0x2600 and h[i + 3] & 0xf000 == 0x8000 and h[i + 4:i + 6] == (0xfb06, 0xf304)
                and h[i + 6] == 0x4629 and h[i + 7:i + 9] == (0xf858, 0x0003) and h[i + 11] & 0xfd07 == 0xb100
                and h[i + 12] == 0x3401 and h[i + 13] & 0xff00 == 0x2c00 and h[i + 14] & 0xff00 == 0xd100):
            continue
        compare = bl_target(flash + 2 * (i + 9), h[i + 9], h[i + 10])
        if compare is None or b_target(flash + 2 * (i + 14), h[i + 14]) != flash + 2 * (i + 4):
            continue
        table = literal(ap, flash, flash + 2 * (i + 2), h[i + 3] & 0xfff)
        hits.append((i, table, h[i + 1] & 0xff, h[i + 13] & 0xff, compare))
    assert len(hits) == 1, 'id to index: %d candidate loops, want exactly 1' % len(hits)
    return hits[0]


def function_start(h, i, limit=8):
    """Halfword index of the push (16- or 32-bit) that opens the function holding halfword i, at most `limit` back."""
    for j in range(i, max(i - limit, 0), -1):
        if h[j] & 0xfe00 == 0xb400 or h[j] == 0xe92d:
            return j
    raise AssertionError('id to index: no push within %d halfwords before the loop' % limit)


def launcher_10722(ap, rebase, h):
    """(table, id-to-index function, entry names, extra ids, how) through the 1.0.7.22 id-to-index loop and entry lookup."""
    flash = rebase.FLASH
    data = Data(ap, rebase)
    i, table, stride, count, compare = id_loop(ap, flash, h)
    assert (count, stride) == LAUNCHER_SHAPE['1.0.7.22'], 'id to index: %d entries of %d bytes, want %d of %d' % (
        (count, stride) + LAUNCHER_SHAPE['1.0.7.22'])
    f = flash + 2 * function_start(h, i)
    # The entry lookup: a bl to f, then cmp r0,#count-1; bls to movs r3,#stride; ldr r4,[pc,#imm]; mla r0,r3,r0,r4.
    lookups = []
    for m in re.finditer(rb'(?=.[\xf0-\xf7].[\xd0-\xdf\xf0-\xff]' + re.escape(bytes([count - 1])) + rb'\x28.\xd9)', ap, re.S):
        j = m.start() // 2
        if m.start() & 1 or bl_target(flash + 2 * j, h[j], h[j + 1]) != f:
            continue
        k = (b_target(flash + 2 * (j + 3), h[j + 3]) - flash) // 2
        if h[k] != 0x2300 | stride or h[k + 1] & 0xff00 != 0x4c00 or h[k + 2:k + 4] != (0xfb03, 0x4000):
            continue
        lookups.append((j, literal(ap, flash, flash + 2 * (k + 1), 4 * (h[k + 1] & 0xff))))
    assert len(lookups) == 1, 'entry lookup: %d bl to the id-to-index function followed by its bounds check, want 1' % len(lookups)
    j, lookup_table = lookups[0]
    assert lookup_table == table, 'entry lookup: its table is not the id-to-index table'
    # Its other ids: mov r0,r4; ldr r1,[pc,#imm]; bl <the same compare>, within the next 24 halfwords.
    extra = []
    for k in range(j + 4, j + 28):
        if h[k] == 0x4620 and h[k + 1] & 0xff00 == 0x4900 and bl_target(flash + 2 * (k + 2), h[k + 2], h[k + 3]) == compare:
            extra.append(data.string(literal(ap, flash, flash + 2 * (k + 1), 4 * (h[k + 1] & 0xff)), 'an entry lookup id'))
    assert len(extra) == EXTRA_IDS_10722 and len(set(extra)) == len(extra), \
        'entry lookup: %d distinct ids compared beside the table, want %d' % (len(set(extra)), EXTRA_IDS_10722)
    names = [data.string(data.word(table + stride * n), 'entry %d word 0' % n) for n in range(count)]
    return table, f, names, extra, "the id-to-index function at %#x and the entry lookup's call of it at %#x" % (f, flash + 2 * j)


CHAINS = {'1.0.6.11': launcher_10611, '1.0.7.22': launcher_10722}


def main():
    ap_ = argparse.ArgumentParser()
    ap_.add_argument('--stock', type=Path, required=True)
    ap_.add_argument('--remote', type=Path, default=FW/'src/global-remote-v1/remote_native.c')
    ap_.add_argument('--nav', type=Path, default=FW/'src/navigation-runtime-v1/nav_service.c')
    ap_.add_argument('--records', type=Path, default=FW/'src/music-runtime-v1/menu_records.h')
    ap_.add_argument('--list', type=Path, default=FW/'src/focus-v1/focus_list.h')
    a = ap_.parse_args()
    base = tree_base()
    rebase = load(FW/'tools/rebase_apply.py', 'remote_app_name_rebase')
    ap = read_ap(a.stock)
    h = struct.unpack_from('<%dH' % (len(ap) // 2), ap)
    table, f, names, extra, how = CHAINS[base](ap, rebase, h)
    nav = names[NAVIGATION_ENTRY]
    assert names.count(nav) == 1 and nav not in extra, 'the Navigation name must name one entry only'
    for path, function in ((a.remote, 'input_allowed'), (a.nav, 'stock_navigation')):
        want = one_literal(path, function)
        assert want == nav, '%s admits sha256=%s,len=%d; stock entry %d is sha256=%s,len=%d' % (
            function, hashlib.sha256(want).hexdigest(), len(want), NAVIGATION_ENTRY, hashlib.sha256(nav).hexdigest(), len(nav))
    ours = ''
    if base == '1.0.7.22':
        ids = record_ids(a.records)
        clash = [n for n, i in enumerate(ids) if i in names or i in extra]
        assert not clash, 'menu_records.h: module record ids %s are ids stock looks up' % clash
        ours = '; none of the %d module record ids is one of the %d ids stock looks up' % (len(ids), len(names) + len(extra))
        art = app_art(a.list)
        icons = load(FW/'tools/encode_icons.py', 'remote_app_name_icons').NAMES
        want = {name: icons.index(icon) for name, icon in zip(names, ICONS_10722, strict=True)}
        wrong = [n for n, name in enumerate(names) if art.get(name) != want[name]]
        assert not wrong, 'focus_list.h: fm_app_art has no or another icon row for the stock entries %s' % wrong
        assert not set(art) - set(names), 'focus_list.h: fm_app_art names an app that is not in the stock table'
        ours += '; the %d apps that get our icons are the table, each with its own icon row' % len(art)
    print('PASS remote app name: stock launcher table %#x (%d entries, read through %s) entry %d names the '
          'app input_allowed admits and the one stock_navigation compares with (sha256=%s,len=%d)%s' % (
              table, len(names), how, NAVIGATION_ENTRY, hashlib.sha256(nav).hexdigest(), len(nav), ours))


def one_literal(path, function):
    """The one string literal in the body of bool <function>(void), which must be defined exactly once in path."""
    text = path.read_text()
    heads = list(re.finditer(r'\bbool\s+' + function + r'\s*\(\s*void\s*\)\s*\{', text))
    assert heads, 'no definition of %s(void) in %s' % (function, path.name)
    assert len(heads) == 1, '%s(void) is defined %d times in %s, want once' % (function, len(heads), path.name)
    head = heads[0]
    depth, i = 1, head.end()
    while depth:   # the body, by brace depth (the function holds no brace inside a string)
        depth += {'{': 1, '}': -1}.get(text[i], 0); i += 1
    literals = re.findall(r'"((?:\\.|[^"\\])*)"', text[head.end():i - 1])
    assert len(literals) == 1, '%s must hold exactly one string literal, found %d' % (function, len(literals))
    return literals[0].encode()


def app_art(path):
    """The apps that get our icons: name -> icon row, from the FM_APP_ART pairs of fm_app_art[] in focus_list.h."""
    head = re.search(r'fm_app_art\[FM_APPS\]\s*=\s*\{(.*?)\};', path.read_text(), re.S)
    assert head, 'focus_list.h: no fm_app_art[FM_APPS] initializer'
    pairs = re.findall(r'FM_APP_ART\("([^"\\]*)",(\d+)\)', head.group(1))
    assert head.group(1).count('"') == 2 * len(pairs), 'focus_list.h: fm_app_art holds text outside FM_APP_ART pairs'
    art = {name.encode(): int(row) for name, row in pairs}
    assert len(art) == len(pairs), 'focus_list.h: fm_app_art names an app twice'
    return art


def record_ids(path):
    """The module record ids: the plain string literals of m8_record_ids[] in menu_records.h, one per module tile."""
    head = re.search(r'm8_record_ids\[M8_RECORD_TILES\]\s*=\s*\{([^}]*)\}', path.read_text())
    assert head, 'menu_records.h: no m8_record_ids[M8_RECORD_TILES] initializer'
    ids = re.findall(r'"([^"\\]*)"', head.group(1))
    assert len(ids) == 7 and len(set(ids)) == 7, 'menu_records.h: want seven distinct record ids, found %d' % len(set(ids))
    return [i.encode() for i in ids]


if __name__ == '__main__':
    main()
