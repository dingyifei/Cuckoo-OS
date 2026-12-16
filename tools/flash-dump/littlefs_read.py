"""A read-only littlefs reader (disk format 2.0 and 2.1), standard library only, for partition images out of a flash dump.

Written from littlefs's public on-disk specification (SPEC.md). It follows commits and their CRCs, create and delete
splices, hard and soft tails, a pending move, inline and CTZ files. It repairs nothing: what does not check out raises
LittlefsError. `pages` holds every page it had to rely on, so a caller can tell whether an unreadable page mattered. Of a
metadata pair that is every page of both blocks: an unreadable one ends the log early, and an older state looks whole."""
import struct
import zlib


class LittlefsError(Exception):
    pass


def crc(value, data):
    return zlib.crc32(data, value ^ 0xffffffff) ^ 0xffffffff


class Image:
    def __init__(self, data, block=131072, page=2048):
        if not data or len(data) % block:
            raise LittlefsError('the image is not a whole number of blocks')
        self.data, self.block, self.page, self.count, self.pages = data, block, page, len(data) // block, set()
        self.dirs, self.moves = {}, {}
        self.move = None
        self.globals = bytes(12)
        self.files = {}
        self.folders = []
        self._mount()

    def read(self, block, off, n):
        if not 0 <= block < self.count or off < 0 or n < 0 or off + n > self.block:
            raise LittlefsError('a pointer leaves the partition (block %#x, offset %d, %d bytes)' % (block, off, n))
        at = block * self.block + off
        if n:
            self.pages.update(range(at // self.page, (at + n - 1) // self.page + 1))
        return self.data[at:at + n]

    def _commits(self, block):
        """(revision, tags) of one metadata block up to its last whole commit, or None."""
        raw = self.data[block * self.block:(block + 1) * self.block]
        if len(raw) != self.block:
            raise LittlefsError('a metadata pointer leaves the partition (block %#x)' % block)
        base = block * self.block
        self.pages.update(range(base // self.page, (base + self.block) // self.page))
        check, prior, at, good, tags, pending = crc(0xffffffff, raw[:4]), 0xffffffff, 4, False, [], []
        while at + 4 <= self.block:
            word = raw[at:at + 4]
            tag = struct.unpack('>I', word)[0] ^ prior
            if tag >> 31:
                break
            kind, ident, size = tag >> 20 & 0x7ff, tag >> 10 & 0x3ff, tag & 0x3ff
            body = 0 if size == 0x3ff else size
            if at + 4 + body > self.block:
                break
            check = crc(check, word)
            if kind & 0x780 == 0x500:                       # CRC of the commit; its size covers the padding
                if body < 4 or struct.unpack('<I', raw[at + 4:at + 8])[0] != check:
                    break
                tags += pending
                pending, good = [], True
                prior = tag ^ (kind & 1) << 31
                check, at = 0xffffffff, at + 4 + body
                continue
            check = crc(check, raw[at + 4:at + 4 + body])
            pending.append((kind, ident, size, raw[at + 4:at + 4 + body]))
            prior, at = tag, at + 4 + body
        return (struct.unpack('<I', raw[:4])[0], tags) if good else None

    def _pair(self, pair):
        pair = tuple(pair)
        if pair in self.dirs:
            return self.dirs[pair]
        both = [self._commits(b) for b in pair]
        if both == [None, None]:
            raise LittlefsError('no whole commit in metadata blocks %#x and %#x' % pair)
        if None in both:
            rev, tags = both[0] or both[1]
        else:
            newer = (both[0][0] - both[1][0]) & 0xffffffff
            rev, tags = both[0] if newer < 0x80000000 else both[1]
        entries, tail = [], None
        for kind, ident, size, body in tags:
            group = kind >> 8
            if kind == 0x401:
                if ident > len(entries):
                    raise LittlefsError('a create outside its folder')
                entries.insert(ident, {})
            elif kind == 0x4ff:
                if ident >= len(entries):
                    raise LittlefsError('a delete outside its folder')
                del entries[ident]
            elif group in (0, 2):
                if group == 0 and ident != 0x3ff:            # a compacted block has no create records: a name makes its place
                    entries += [{} for _ in range(ident + 1 - len(entries))]
                if ident >= len(entries):
                    raise LittlefsError('an entry outside its folder')
                entries[ident]['name' if group == 0 else 'struct'] = (kind, body)
            elif group == 6:
                if len(body) != 8:
                    raise LittlefsError('a damaged tail')
                tail = (kind & 1, struct.unpack('<II', body))
            elif kind == 0x7ff and len(body) == 12:
                self.moves[pair] = body
        self.dirs[pair] = (entries, tail)
        return self.dirs[pair]

    def _mount(self):
        # The thread of every metadata pair, from the superblock; it gives the pending move.
        pair, seen = (0, 1), set()
        order = []
        while 0xffffffff not in pair:
            if frozenset(pair) in seen:
                raise LittlefsError('the list of metadata blocks runs in a circle')
            seen.add(frozenset(pair))
            entries, tail = self._pair(pair)
            order.append(pair)
            pair = tail[1] if tail else (0xffffffff,) * 2
        for p in order:
            body = self.moves.get(p)
            if body:
                self.globals = bytes(a ^ b for a, b in zip(self.globals, body))
        tag, a, b = struct.unpack('<3I', self.globals)
        if tag >> 20 & 0x700:
            self.move = (frozenset((a, b)), tag >> 10 & 0x3ff)
        first = self.dirs[(0, 1)][0]
        if not first or first[0].get('name') != (0x0ff, b'littlefs'):
            raise LittlefsError('no littlefs superblock')
        sb = struct.unpack('<6I', first[0]['struct'][1][:24])
        if sb[0] >> 16 != 2 or sb[1] != self.block or sb[2] != self.count:
            raise LittlefsError('superblock: version %#x, %d blocks of %d bytes; the image has %d of %d' % (sb[0], sb[2], sb[1], self.count, self.block))
        self._walk((0, 1), '', set())

    def _walk(self, pair, prefix, seen):
        while True:
            if frozenset(pair) in seen:
                raise LittlefsError('a folder contains itself')
            seen.add(frozenset(pair))
            entries, tail = self._pair(pair)
            for i, e in enumerate(entries):
                kind, name = e.get('name', (None, None))
                if kind not in (1, 2) or self.move == (frozenset(pair), i):
                    continue
                path = prefix + '/' + name.decode('utf-8', 'replace')
                what, body = e.get('struct', (None, None))
                if kind == 2:
                    if what != 0x200 or len(body) != 8:
                        raise LittlefsError('folder %s has no metadata pair' % path)
                    self.folders.append(path)
                    self._walk(struct.unpack('<II', body), path, seen)
                else:
                    self.files[path] = (what, body)
            if not tail or not tail[0]:
                return
            pair = tail[1]

    def size(self, path):
        what, body = self.files[path]
        return struct.unpack('<II', body)[1] if what == 0x202 else len(body)

    def content(self, path):
        what, body = self.files[path]
        if what == 0x201:
            return bytes(body)
        if what != 0x202 or len(body) != 8:
            raise LittlefsError('%s has no content record' % path)
        head, size = struct.unpack('<II', body)
        if not size:
            return b''
        if size > len(self.data):
            raise LittlefsError('%s is larger than its partition' % path)
        # Block i of a file starts with ctz(i)+1 pointers back (none in block 0).
        skip = lambda i: 4 * ((i & -i).bit_length()) if i else 0
        starts, at = [0], 0
        while at + self.block - skip(len(starts) - 1) < size:
            at += self.block - skip(len(starts) - 1)
            starts.append(at)
        parts, block, blocks = [], head, {}
        for i in range(len(starts) - 1, -1, -1):
            end = min(size, starts[i + 1] if i + 1 < len(starts) else size)
            parts.append(self.read(block, skip(i), end - starts[i]))
            blocks[i] = block, struct.unpack('<%dI' % (skip(i) // 4), self.read(block, 0, skip(i)))
            if i:
                block = blocks[i][1][0]
        # Pointer k of block i is block i - 2^k. The walk above needs only the first of each; littlefs takes the longest jump.
        for i, (_, back) in blocks.items():
            for k, to in enumerate(back):
                if to != blocks[i - (1 << k)][0]:
                    raise LittlefsError('%s: pointer %d of its block %d is wrong' % (path, k, i))
        return b''.join(reversed(parts))
