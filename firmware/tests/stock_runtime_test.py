"""Stock runtime windows: the patch set leaves stock's native app-package loader, its phone-driven UI service (business
0x18 on RNLink) and RNLink itself alone. Offline; it reads the stock ZIP and touches no device.

  python3 -I firmware/tests/stock_runtime_test.py --stock <stock ZIP of the tree's base>

WINDOWS holds the runtime survey of each stock base: code windows (stock functions, each pinned by the sha256 of its
bytes) and RAM windows (stock data the runtime reads: the API table registry and the function tables its records point
to, the UI service's object and interface table, RNLink's interface tables; each pinned by the sha256 of its initial
bytes in the .data image). A tree on a base with no survey fails closed. The test reads build-inputs.json (stockBase,
stockAP and edits, the newOnly rows among them), link.ld, trampolines.S, src/, include/ and ImageWireFormat.h, and the
AP of --stock (refused unless its sha256 is stockAP), and fails when

 1. an edit's patched bytes [address, address + len(before)) meet a code window: call sites, raw edits and every Entry
    trampoline's displaced prologue;
 2. an Entry trampoline's entry or its resume address (entry + 4) lies in a code window;
 3. a RAM address the firmware names lies in a RAM window: a link.ld row with a RAM address (0x1800_0000 up to
    0x1b60_0000), or a RAM hex token of trampolines.S (its ldr rX,=... literals), src/, include/ or ImageWireFormat.h.
    Every one counts as possibly written, a superset: the test cannot tell a read from a write;
 4. a hooked function is reachable from a code window by direct calls. From every code window it follows each BL,
    B.W (T4), B<c>.W (T3) and 16-bit B (T2) whose target lies outside the function, as a full transitive closure (on
    1.0.7.22: 2556 functions over 19 levels). The survey pins the closure's size with all four kinds and without the
    16-bit B (2556 and 1708 on 1.0.7.22, measured with closure() itself), and the test fails when either differs, so a
    check 4 that stops following a branch kind fails (without BL 11, without B.W 2438, without B<c>.W 2506, without
    the 16-bit B 1708 on 1.0.7.22); the refusal names the kinds the survey followed (a literal kept with the counts,
    not CALLS) and each of them check 4 no longer follows. A hit is a target that is an Entry trampoline's entry, or a reached
    function whose bounds hold an edit's patched bytes (the function holding a call site, a raw edit or an Entry
    trampoline). The linear decode inside a function's approximate bounds also reads its literal pool, and a pool word
    whose halfword decodes as a 16-bit B is followed like a real B. What following the 16-bit B adds on 1.0.7.22
    (measured outside the repo, the last two counts with capstone): without it the closure holds 1708 functions, so
    848 are reached only through a 16-bit B. For 837 of them each such B site is a word that a load (literal) reads
    (LDR, LDR.W, LDRD or VLDR with the PC as base, decoded at every even offset). None of the other 11 is a function
    entry reached through a B that is code: 4 lie in the bounds of a function the closure without 16-bit B reaches, 3
    are branch targets inside a function, 2 are reached through B sites that are 64-bit constants in a literal pool
    (read by no decoded load) and 2 are function entries reached by BL behind those. A closure that follows a branch
    only from an instruction start of a recursive descent from the function it leaves reaches 1252 functions, 36 of
    them only through a 16-bit B, each in the bounds of a function the closure without 16-bit B reaches. So on 1.0.7.22
    following the 16-bit B adds no hook that check 4 would otherwise miss, and no function to plant a self-check row on;
    it only adds functions (a later edit to one is refused as reached from a code window), and it stays for a tail
    call on a later base. The 16-bit conditional branches (B<c> T1, CBZ and CBNZ) are not followed: inside the
    approximate bounds, literal pool words decode as B<c> (T1) and chain through unrelated code (on 1.0.7.22 such a
    chain reaches screen_state after 28 levels). The code pointers of the API tables (the registry's records) are
    checked at depth 0: none is an entry or a function holding an edit. Their deeper closure reaches the screen_state
    Entry trampoline (the PIN lock's screen gate) at depth 3, by design; it is printed as information, not checked;
 5. a stock control transfer lands inside an edit's patched bytes past their start (address + 2 up to the end, even
    addresses; for an Entry trampoline the second half of its B.W). Every even offset of the whole AP is decoded as BL,
    B.W, B<c>.W, B, B<c>, CBZ/CBNZ, WLS/LE (Armv8.1-M loops, which this image uses) and ADR/ADR.W, with the table of
    every TBB/TBH (its entries up to the bound of the CMP in the 8 halfwords before it, else 256), and every 4-byte
    aligned word of the AP (code and the .data image) equal to such an address or that address | 1 is counted. Data
    decoded as code can give a false hit; on 1.0.7.22 there are none. For each Entry trampoline it prints the branch
    sites and pointer words that reach the entry itself (information) and the hits inside (must be 0).

Every stage must have something to check: the test fails when the survey has no code or no RAM windows, or when it
enumerates no edit, no RAM address, no reached function, no API code pointer or no stock transfer. When the checks
pass, a self-check plants rows in memory, one at a time, and requires each to be refused by its named line: a call
site inside a code window (check 1); an Entry trampoline whose resume address is a code window's start (2); a link.ld
row naming RAM inside a RAM window (3); an Entry trampoline on the deepest function of the closure and on an API table
code pointer (4; none on a function reached only through a 16-bit B, see check 4), and a closure that does not follow
the 16-bit B (4, refused by the pinned closure size); a call site whose second halfword a stock BL lands on (5); and one
plant for each of the seven empty-stage lines: a survey with no code windows, a survey
with no RAM windows, a tree with no edits, no RAM address named (link.ld without its RAM rows, no source scanned), a
closure that follows no branch kind, an API registry of no record, and an image with no stock transfer decoded. The
nearest-RAM-token line of run() (`min(..., default=None)`) runs with no token in the no-RAM-address plant, where the
default gives None. A survey with no RAM windows returns before that line: it reaches the line only when the
no-RAM-windows guard is removed (p722(34)'s message says the line takes an empty RAM survey; no planted row does).

Limits. Function bounds are approximate (a push-lr scan): a function runs from its start to the first PUSH {..., lr}
at an instruction start after its first return or unconditional branch, by a linear decode, and the bounds that hold
an edit are the same approximation. The bound can be too long: a literal pool, or a function without that prologue,
makes it run on into the next function. It can also be too short: it stops at a literal pool word whose low halfword
reads as PUSH {..., lr}, or at the PUSH of a cold block the compiler placed after an early return. Code past such an
early stop that only a 16-bit conditional branch (B<c> T1, CBZ or CBNZ) reaches lies in no reached function's bounds,
so check 4 does not see a hook or a patched instruction there. Calls are direct only: no indirect calls, no callbacks
registered at run time, no vtables except the API tables at depth 0. A RAM write through a base plus an offset (a
link.ld symbol plus a structure field) is checked at the base only. The windows were measured on 1.0.7.22 only (a
recursive-descent decode with capstone, outside the repo); on any other base the runtime survey must be redone before
this test can pass.
"""
from pathlib import Path
import argparse, copy, hashlib, importlib.util, json, struct, zipfile

FW = Path(__file__).resolve().parents[1]
FLASH = 0x1019_0000
RAM = (0x1800_0000, 0x1b60_0000)
SCANNED = ('trampolines.S', 'src', 'include', 'ImageWireFormat.h')   # RAM hex tokens (link.ld is read by row)
CALLS = ('bl', 'b.w', 'b<c>.w', 'b')   # the branches check 4 follows out of a function

# The runtime survey, per stock base. Code windows: (name, start, end, sha256 of the AP bytes [start, end)); each end is
# where the function's body (a recursive descent from its start) and then its literal pool end, which is the next
# PUSH {..., lr} unless a note says otherwise. RAM windows: (name, start, end, sha256 of the initial bytes in the .data
# image). apiRegistry: (first record, records, record size, offset of the table pointer, offset of the table size).
# closure: the functions closure() reaches from the code windows following CALLS, and following CALLS without the 16-bit
# B (check 4 refuses any other pair, so it cannot stop following a branch kind unnoticed). closureCalls: the branch kinds
# CALLS named when the survey measured them, kept here as a literal so the refusal names them even when CALLS is edited.
WINDOWS = {
    '1.0.7.22': {
        'ap': '65a125b69a6cc8dd72a9e63fb5ca2933db82ec0e29a735fe2bfdead382f836ed',
        'code': (
            # The native app-package loader.
            ('package verify entry', 0x1077_f8a0, 0x1077_f91c, '6d5838916fd1d823582e5a22e2d37dfa7035626062668e68feb85ba064fa12b3'),
            ('get-api region', 0x1078_8ecc, 0x1078_a7d4, '68e9d23ae59e2c1745b7da0d9b1a5bdd2e44ab1b102d37b5a254381bb4e7c416'),
            ('signed-identity loader', 0x1078_bfe0, 0x1078_d620, '779c60c0c5bad462d17311fc63046b05d4c5b57f0358366430dcb3f284b08af4'),
            ('registry leaf', 0x1079_0730, 0x1079_0750, '72705a86e3ef05fcd9981d49edc98830f06346eaae13997d742a758514141e42'),
            ('matcher leaf', 0x1079_0750, 0x1079_0784, 'b9d2ee1e33ca205f5b141452b3cde9e8de1641ac82cf6a89df698befb1647808'),
            ('flag leaf', 0x1079_0784, 0x1079_07b8, '5abf01d3d0ba15a8af4a2d94cdc6b88426baae43f422ffe99eb867446be72619'),
            ('package device entry', 0x108c_7818, 0x108c_7b68, 'de8f6b8c3fea90c51e312c4e06cbce7a1ce2af8cd5b68e1e674ba380e3d041d0'),
            # One function: the literal pool after its B at +0xe38 is data inside it, not its end.
            ('package parser/container', 0x108c_84e0, 0x108c_9ba8, '58c574c8d9c8163a4afe67bb6123514aed63d5d513f8be98268355ddc9319ded'),
            ('package integrity wrapper', 0x108c_cf30, 0x108c_cfa4, '59ef08513cc0e2149bae0d546a80c860eadf455c309fdef0b7541d8da29d3ba8'),
            ('package integrity second entry', 0x108c_d00c, 0x108c_d052, 'ac89fbb2c267207dee1ae79453c74d8c0143e84abd46a76a3f2753be6bba3358'),
            # The business-0x18 UI service: the lock and unlock helpers, its send path and its interface table's
            # functions, the two RNLink callbacks, the register function (a blx with r2 = 0x18 at +0xb4; it starts with
            # the ldr of its object before its PUSH), the stop function (the same shape), the two getters that hand out
            # its interface table (each returns one of the table's addresses from its literal pool) and the function
            # that installs the two (it stores their results at +0 and +8 of the object it fills). Other functions of
            # the module that none of these windows names are not surveyed.
            ('ui18 helpers', 0x1089_5708, 0x1089_5a84, 'f75b3bf36d72a0f4487975df7a1678e976905fb9b581e126c35a62d744f0d6a1'),
            ('ui18 callback a', 0x1089_5a84, 0x1089_5c20, 'b4f0ad74007bd4c29e3bade611c5683328aecce84311bc92d33e25b170c67884'),
            ('ui18 callback b', 0x1089_5c20, 0x1089_5cd8, '46ec48a6b7df7df10fac2a2a90c7d9d5a3c0818413a16a6dc3986aacb35dfdbd'),
            ('ui18 register', 0x1089_5cd8, 0x1089_5f8c, '3acac8f16437172e96b2a7b07d3225a8f0c8c71db746b0ef1ee19e4c5f228aa8'),
            ('ui18 stop', 0x1089_5f8c, 0x1089_6048, 'b07c6ef75b7555b98b568ce6273233658f4cc49ea371e2a38b0d6bb678c6993c'),
            ('ui18 table getters', 0x1089_6048, 0x1089_6060, '0bb13fa3e9979d1cc9eddd10dd84284af43850ed20b1e0aec8a439a513cf119e'),
            ('ui18 table installer', 0x1089_3688, 0x1089_3758, 'af246f7f2fe4730debdb4d644df7e24d7eecf352902b1f5b5dbe0152e2488a14'),
            # RNLink: the functions of its 48-slot interface table (all but one slot) with their helpers, then its core
            # (the instance getter, the 13-slot map table's functions, the getter of its 7-slot table and the rest up
            # to the end of the function at 0x106b_358c). link.ld's tdp_rnlink_send (slot 4) lies in the first: calling
            # it is fine, patching is not.
            ('rnlink interface', 0x106b_2608, 0x106b_3238, 'c8c50f3e8316317a72bbdd8fa9890f22ed2792038eb09cfa7afefd1ea8cf8382'),
            ('rnlink core', 0x106b_3238, 0x106b_35ac, 'be5ebd3d49e4cf0232a807b96cdfab7ec68c8f8dcfdf3106ed7333677e1d7472'),
            # The 7 functions of the 7-slot table, in three runs of adjacent functions: slots 3, 4 and 2; slot 1; slots
            # 6, 0 and 5. Each run ends where its last function's literal pool ends.
            ('rnlink 7-slot functions a', 0x108a_1fa4, 0x108a_20ec, '8170ad5905899356effa46448a59af566e0ee4d4f3af3668f1b52b116fabad05'),
            ('rnlink 7-slot functions b', 0x108a_2128, 0x108a_220c, '143c1d93e824ce255a713091b8fbdfea75957914a443f04d8cfa53f4787e7b30'),
            ('rnlink 7-slot functions c', 0x108a_2428, 0x108a_2850, '9a1d5e2b39ed57f7ec0480a7acb80f9e162bd5bf5902281be62b5214325bf5eb'),
        ),
        'ram': (
            ('API table registry', 0x1824_2278, 0x1824_2778, '9f2f00361548f4fbd85f3588e4fd832fed50c77a2930907722404358f589dd3a'),
            # The span of the 20 tables its records point to (the gaps between them hold other tables).
            ('API function tables', 0x1824_2778, 0x1824_2b84, '8e8b78ee3dd8cae58d6a9f046e3c539e004313e81b75e7d11cf52e7c232305ad'),
            # Its largest offset in the service's functions is the byte at +0x4c (the next address any code names is
            # +0x54).
            ('ui18 object', 0x1829_de8c, 0x1829_dedc, 'cb8a5f592d7acb0e34727ce926c145b2948b832e0f2f2d4074b92808e8664824'),
            ('ui18 interface table', 0x1824_c02c, 0x1824_c03c, '4a509a1c786375733f8c7925234d4e57d79c54eb75bebe5460f5c3397f8927b9'),
            ('rnlink interface table', 0x1823_9fb4, 0x1823_a074, 'd9ae543705599f60fe83cce333b88a2efe01fc2c6867416ec309f4bce4e985a0'),
            ('rnlink map table', 0x1823_a0d0, 0x1823_a104, '4087dd3ebf0c4d4bf5bbe57831930a9bcc21b2200f05e11f0fb62a91b9d5e41c'),
            # The table rnlink core's third getter returns: 7 code pointers, then data that is not code.
            ('rnlink 7-slot table', 0x1823_a104, 0x1823_a120, 'a26ebfbfe17bcded39945d34e32efcfd266d1a17b2aaf7d5b48f0a38e9f72210'),
        ),
        'apiRegistry': (0x1824_2278, 20, 0x40, 56, 60),
        'closure': (2556, 1708),
        'closureCalls': ('bl', 'b.w', 'b<c>.w', 'b'),
    },
}


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class Thumb:
    """A small Thumb decoder over one AP image (VA = FLASH + file offset), with the .data image read at run-time
    addresses through the copy descriptor (tools/rebase_apply.py data_copy)."""

    def __init__(self, ap, data_copy):
        self.ap = ap
        self.hw = memoryview(ap)[:len(ap) & ~1].cast('H')
        self.top = FLASH + 2 * len(self.hw)
        src, end, dst, self.delta = data_copy(ap)
        self.data = (dst, dst + (end - src))
        self._ends, self._callees, self._words, self._transfers = {}, {}, {}, None   # the self-check reruns the checks

    def h(self, va):
        return self.hw[(va - FLASH) >> 1]

    def size(self, va):
        return 4 if self.h(va) >> 11 in (0x1d, 0x1e, 0x1f) else 2

    def ram(self, va, n):
        assert self.data[0] <= va and va + n <= self.data[1], 'RAM %#x + %d is not in the copied .data' % (va, n)
        return self.ap[va - self.delta:va - self.delta + n]

    def push_lr(self, va):
        h = self.h(va)
        return (h & 0xff00) == 0xb500 or (h == 0xe92d and bool(self.h(va + 2) & 0x4000))

    def ends_flow(self, va):
        """A return or an unconditional branch: POP {..., pc}, BX, B, B.W, POP.W with the PC, LDR pc, [sp], #4."""
        h = self.h(va)
        if (h & 0xff00) == 0xbd00 or (h & 0xff87) == 0x4700 or (h & 0xf800) == 0xe000:
            return True
        h2 = self.h(va + 2)
        return (h == 0xe8bd and bool(h2 & 0x8000)) or (h == 0xf85d and h2 == 0xfb04) or \
            ((h & 0xf800) == 0xf000 and (h2 & 0xd000) == 0x9000)

    def fn_end(self, start):
        """The approximate end of the function at `start`: the first PUSH {..., lr} at an instruction start (a linear
        decode) after its first return or unconditional branch."""
        end = self._ends.get(start)
        if end is None:
            end, seen = start, False
            while end < self.top - 4:
                if seen and end > start and self.push_lr(end):
                    break
                seen = seen or self.ends_flow(end)
                end += self.size(end)
            self._ends[start] = end
        return end

    def branch(self, va):
        """(target, kind) of a direct branch at va, else None: BL, B.W, B<c>.W, WLS/LE, B, B<c>, CBZ/CBNZ."""
        k = (va - FLASH) >> 1
        h = self.hw[k]
        top = h >> 11
        if top == 0x1e:
            if k + 1 >= len(self.hw):
                return None
            h2 = self.hw[k + 1]
            s, j1, j2 = (h >> 10) & 1, (h2 >> 13) & 1, (h2 >> 11) & 1
            if h2 & 0xd000 in (0xd000, 0x9000):   # BL, B.W (T4)
                off = (s << 24) | ((1 ^ j1 ^ s) << 23) | ((1 ^ j2 ^ s) << 22) | ((h & 0x3ff) << 12) | ((h2 & 0x7ff) << 1)
                return va + 4 + off - (s << 25), 'bl' if h2 & 0x4000 else 'b.w'
            if h2 & 0xd000 == 0x8000 and (h >> 6) & 0xe != 0xe:   # B<c>.W (T3)
                off = (s << 20) | (j2 << 19) | (j1 << 18) | ((h & 0x3f) << 12) | ((h2 & 0x7ff) << 1)
                return va + 4 + off - (s << 21), 'b<c>.w'
            if (h & 0xff80) == 0xf000 and (h2 & 0xf001) == 0xc001:   # WLS (forward) or LE (backward, Rn = 15)
                off = ((h2 >> 1) & 0x3ff) << 2 | ((h2 >> 11) & 1) << 1
                return (va + 4 - off, 'le') if h & 0xf == 0xf else (va + 4 + off, 'wls')
            return None
        if top == 0x1c:   # B (T2)
            off = (h & 0x7ff) << 1
            return va + 4 + off - (0x1000 if off & 0x800 else 0), 'b'
        if top in (0x1a, 0x1b) and (h >> 8) & 0xf < 0xe:   # B<c> (T1)
            off = (h & 0xff) << 1
            return va + 4 + off - (0x200 if off & 0x100 else 0), 'b<c>'
        if (h & 0xf500) == 0xb100:   # CBZ, CBNZ
            return va + 4 + (((h >> 9) & 1) << 6 | ((h >> 3) & 0x1f) << 1), 'cbz'
        return None

    def callees(self, start, end, calls=CALLS):
        """(site, target) of every branch of a kind in `calls` in [start, end), by a linear decode, whose target is
        outside it."""
        key = (start, end, calls)
        out = self._callees.get(key)
        if out is None:
            out, va = [], start
            while va < end:
                hit = self.branch(va)
                if hit and hit[1] in calls and not start <= hit[0] < end:
                    out.append((va, hit[0]))
                va += self.size(va)
            self._callees[key] = out
        return out

    def transfers(self):
        """Every (site, target, kind) decoded at every even offset of the AP: the direct branches of branch(), ADR and
        ADR.W results (kind adr), and the entries of every TBB/TBH table (bound: the CMP of the index register in the
        8 halfwords before it, else 256 entries). Also returns the number of tables that had no CMP bound."""
        if self._transfers is None:
            self._transfers = self._decode_transfers()
        return self._transfers

    def _decode_transfers(self):
        out, hw, unbound = [], self.hw, 0
        for k in range(len(hw) - 1):
            h = hw[k]
            top = h >> 11
            if top in (0x1a, 0x1b, 0x1c, 0x1e) or (h & 0xf500) == 0xb100:
                va = FLASH + 2 * k
                hit = self.branch(va)
                if hit:
                    out.append((va, *hit))
                elif top == 0x1e and (h & 0xfbff) in (0xf20f, 0xf2af) and not hw[k + 1] & 0x8000:   # ADR.W
                    h2 = hw[k + 1]
                    imm = ((h >> 10) & 1) << 11 | ((h2 >> 12) & 7) << 8 | (h2 & 0xff)
                    out.append((va, ((va + 4) & ~3) + (imm if (h & 0xfbff) == 0xf20f else -imm), 'adr'))
            elif (h & 0xf800) == 0xa000:   # ADR (T1)
                va = FLASH + 2 * k
                out.append((va, ((va + 4) & ~3) + ((h & 0xff) << 2), 'adr'))
            elif h == 0xe8df and (hw[k + 1] & 0xffe0) == 0xf000:   # TBB, TBH [pc, Rm]
                rm, half, bound = hw[k + 1] & 0xf, bool(hw[k + 1] & 0x10), None
                for back in range(1, 9):
                    if k - back < 0:
                        break
                    p1 = hw[k - back]
                    if p1 >> 11 == 0x05 and (p1 >> 8) & 7 == rm:   # CMP Rm, #imm8 (T1)
                        bound = (p1 & 0xff) + 1
                        break
                    p2 = hw[k - back + 1]
                    if back > 1 and p1 == 0xf1b0 | rm and (p2 & 0xff00) == 0x0f00:   # CMP.W Rm, #imm8
                        bound = (p2 & 0xff) + 1
                        break
                if bound is None:
                    bound, unbound = 256, unbound + 1
                va = FLASH + 2 * k
                for j in range(bound):
                    at = 2 * k + 4 + (2 * j if half else j)
                    if at + (2 if half else 1) > len(self.ap):
                        break
                    entry = struct.unpack_from('<H', self.ap, at)[0] if half else self.ap[at]
                    out.append((va, va + 4 + 2 * entry, 'tbh' if half else 'tbb'))
        return out, unbound

    def words(self, value):
        """The VAs of the 4-byte aligned words of the AP equal to `value`."""
        out = self._words.get(value)
        if out is None:
            out, pat = [], struct.pack('<I', value)
            at = self.ap.find(pat)
            while at >= 0:
                if at % 4 == 0:
                    out.append(FLASH + at)
                at = self.ap.find(pat, at + 1)
            self._words[value] = out
        return out


def ram_tokens(fw, link_text, rebase, scanned=SCANNED):
    """(source, value) of every RAM address the firmware names: link.ld rows, and the hex tokens of `scanned`."""
    out = []
    for line in link_text.splitlines():
        m = rebase.LINK_SYMBOL.match(line)
        if m and RAM[0] <= int(m.group(4), 16) < RAM[1]:
            out.append(('link.ld ' + m.group(2), int(m.group(4), 16)))
    for part in scanned:
        p = fw / part
        for q in ([p] if p.is_file() else sorted(x for x in p.rglob('*') if x.is_file())):
            try:
                text = q.read_text()
            except UnicodeDecodeError:
                continue
            for m in rebase.HEX.finditer(text):
                v = int(m.group(1), 16)
                if RAM[0] <= v < RAM[1]:
                    out.append((str(q.relative_to(fw)), v))
    return out


def survey(base):
    """The runtime survey of `base`, or SystemExit (fail closed)."""
    w = WINDOWS.get(base)
    if w is None:
        raise SystemExit('FAIL stock runtime: no runtime survey for stock %s (windows are kept for %s); the runtime survey '
                         'must be redone for that base (the loader, the UI service and RNLink windows, their RAM data, '
                         'and the checks here) before this test can pass' % (base, ', '.join(sorted(WINDOWS))))
    return w


def closure(th, code, calls=CALLS):
    """{function start: depth} of the direct-branch closure of the code windows: every branch of a kind in `calls` out of
    a code window (depth 1) or out of a reached function's bounds (fn_end), whose target lies in the AP and in no code
    window."""
    def outside(t):
        return FLASH <= t < th.top and not any(s <= t < e for _n, s, e, _ in code)
    depth, frontier = {}, []
    for _n, s, e, _ in code:
        for _site, t in th.callees(s, e, calls):
            if t not in depth and outside(t):
                depth[t] = 1
                frontier.append(t)
    level = 1
    while frontier:
        nxt = []
        for f in frontier:
            for _site, t in th.callees(f, th.fn_end(f), calls):
                if t not in depth and outside(t):
                    depth[t] = level + 1
                    nxt.append(t)
        frontier, level = nxt, level + 1
    return depth


def run(spec, ap, link_text, fw, windows=None, th=None, calls=CALLS, scanned=SCANNED):
    """All checks. Returns (problems, info lines, counts). `ap` must already be the stockAP image; `th` its Thumb (made
    here when None). counts also holds the closure (depth) and the API code pointers (api) for the self-check. `calls`
    (the branch kinds check 4 follows) and `scanned` (the sources check 3 reads) are CALLS and SCANNED except in the
    self-check's empty-stage plants."""
    rebase = load(fw / 'tools/rebase_apply.py', 'stock_runtime_rebase')
    w = windows if windows is not None else survey(spec['stockBase'])
    th = th if th is not None else Thumb(ap, rebase.data_copy)
    bad, info = [], []
    if w['ap'] != spec['stockAP']:
        bad.append('the %s runtime survey was made on AP %s, not stockAP %s: redo the survey' % (spec['stockBase'], w['ap'][:16], spec['stockAP'][:16]))
    code, ram = w['code'], w['ram']
    if not code:
        bad.append('the survey has no code windows: checks 1, 2 and 4 would check nothing')
    if not ram:
        bad.append('the survey has no RAM windows: check 3 would check nothing')
    for name, start, end, sha in code:
        if not (FLASH <= start < end <= th.top) or hashlib.sha256(ap[start - FLASH:end - FLASH]).hexdigest() != sha:
            bad.append('code window %s [%#x, %#x): bytes are not the surveyed ones (changed image or window)' % (name, start, end))
    for name, start, end, sha in ram:
        try:
            ok = hashlib.sha256(th.ram(start, end - start)).hexdigest() == sha
        except AssertionError:
            ok = False
        if not ok:
            bad.append('RAM window %s [%#x, %#x): initial bytes are not the surveyed ones (changed image or window)' % (name, start, end))
    spans = sorted([(s, e, n) for n, s, e, _ in code] + [(s, e, n) for n, s, e, _ in ram])
    for (s1, e1, n1), (s2, e2, n2) in zip(spans, spans[1:]):
        if s2 < e1:
            bad.append('windows %s and %s overlap' % (n1, n2))
    if bad:
        return bad, info, None

    def in_code(a, b=None):
        b = a + 1 if b is None else b
        return [n for n, s, e, _ in code if a < e and s < b]

    edits = [(e['role'], int(e['address'], 16), int(e['address'], 16) + len(e['before']) // 2) for e in spec['edits']]
    entries = [(role, a) for role, a, _ in edits if role.startswith('Entry trampoline ')]
    if not edits:
        bad.append('no edits enumerated from build-inputs.json: checks 1, 2, 4 and 5 would check nothing')
    # 1. patched bytes in a code window.
    for role, a, b in edits:
        for n in in_code(a, b):
            bad.append('edit %s [%#x, %#x) patches bytes in code window %s' % (role, a, b, n))
    # 2. entry and resume addresses in a code window.
    for role, a in entries:
        for what, at in (('entry', a), ('resume address', a + 4)):
            for n in in_code(at):
                bad.append('%s: its %s %#x lies in code window %s' % (role, what, at, n))
    # 3. RAM addresses the firmware names, in a RAM window.
    tokens = ram_tokens(fw, link_text, rebase, scanned)
    if not tokens:
        bad.append('no RAM address named by link.ld or the scanned sources: check 3 would check nothing')
    for source, v in tokens:
        for n, s, e, _ in ram:
            if s <= v < e:
                bad.append('%s names RAM %#x in RAM window %s [%#x, %#x) (counted as written)' % (source, v, n, s, e))
    near = min(((min(abs(v - s), abs(v - (e - 1))), source) for source, v in tokens for _n, s, e, _ in ram), default=None)
    # 4. the direct-branch closure of the code windows, and the API tables at depth 0.
    def hooked(start, end):
        """What a reached function [start, end) hooks: an Entry trampoline entry at its start, or patched bytes inside."""
        out = [role for role, a in entries if a == start]
        return out + [role for role, a, b in edits if a < end and start < b and role not in out]
    depth = closure(th, code, calls)
    if not depth:
        bad.append('the direct-branch closure of the code windows is empty: check 4 would check nothing')
    for f in sorted(depth):
        for role in hooked(f, th.fn_end(f)):
            bad.append('closure: %#x (reached from a code window at depth %d, bounds [%#x, %#x)) hooks %s' % (f, depth[f], f, th.fn_end(f), role))
    levels = max(depth.values(), default=0)
    no_b = closure(th, code, tuple(c for c in calls if c != 'b'))
    if (len(depth), len(no_b)) != tuple(w['closure']):
        missing = [k for k in w['closureCalls'] if k not in calls]
        bad.append('closure: %d functions following %s, %d without the 16-bit B; the survey measured %d and %d following '
                   '%s: check 4 must follow each of them%s' % (
                       len(depth), ', '.join(calls) or 'no branch kind', len(no_b), *w['closure'], ', '.join(w['closureCalls']),
                       ' (it does not follow %s)' % ', '.join(missing) if missing else ''))
    first, count, stride, at_ptr, at_size = w['apiRegistry']
    tables = [n for n, s, e, _ in ram if s <= first and first + count * stride <= e]
    if not tables:
        bad.append('the API registry [%#x, +%d x %d) is not inside a RAM window' % (first, count, stride))
    api = []
    for i in range(count):
        rec = th.ram(first + i * stride, stride)
        ptr, size = struct.unpack_from('<I', rec, at_ptr)[0], struct.unpack_from('<I', rec, at_size)[0]
        if size % 4 or not any(s <= ptr and ptr + size <= e for _n, s, e, _ in ram):
            bad.append('API record %d (interface %#x): table [%#x, +%d) is not inside a RAM window' % (i, struct.unpack_from('<I', rec, 4)[0], ptr, size))
            continue
        for k, v in enumerate(struct.unpack('<%dI' % (size // 4), th.ram(ptr, size))):
            if FLASH <= v < th.top:
                api.append((struct.unpack_from('<I', rec, 4)[0], k, v & ~1))
    if not api:
        bad.append('the API tables hold no code pointer: the depth-0 check would check nothing')
    for iid, k, f in api:
        for role in hooked(f, th.fn_end(f)):
            bad.append('API table of interface %#x, word %d: %#x hooks %s (depth 0)' % (iid, k, f, role))
    reach, frontier, level = {}, [f for _i, _k, f in api], 0
    seen = set(frontier)
    while frontier:   # information only: what the API tables reach deeper down
        nxt = []
        for f in frontier:
            for role in hooked(f, th.fn_end(f)):
                reach.setdefault(role, level)
            for site, t in th.callees(f, th.fn_end(f)):
                if FLASH <= t < th.top and t not in seen:
                    seen.add(t)
                    nxt.append(t)
        frontier, level = nxt, level + 1
    # 5. stock control transfers into the patched bytes past their start.
    transfers, unbound = th.transfers()
    if not transfers:
        bad.append('no stock transfer decoded from the AP: check 5 would check nothing')
    wanted = {x for _r, a, b in edits for x in range(a, b, 2)}
    by_target = {}
    for site, t, kind in transfers:
        t &= ~1 if kind == 'adr' else ~0
        if t in wanted:
            by_target.setdefault(t, []).append((site, kind))
    displaced = 0
    for role, a, b in edits:
        found = []
        for x in range(a + 2, b, 2):
            displaced += 1
            found += ['a stock %s at %#x lands at %#x' % (kind, site, x) for site, kind in by_target.get(x, [])]
            for v in (x, x | 1):
                for at in th.words(v):
                    ram_va = at - FLASH + th.delta
                    where = '.data word (RAM %#x)' % ram_va if th.data[0] <= ram_va < th.data[1] else 'word'
                    found.append('a stock %s at %#x holds %#x' % (where, at, v))
        bad += ['%s [%#x, %#x): %s, inside its patched bytes' % (role, a, b, f) for f in found]
        if role.startswith('Entry trampoline '):
            hits = by_target.get(a, [])
            kinds = sorted({k for _s, k in hits})
            info.append('  %-40s %#x: %d branch or ADR site(s) to the entry%s, %d pointer word(s) to it; %d inside' % (
                role, a, len(hits), ' (%s)' % ', '.join(kinds) if kinds else '', len(th.words(a | 1)), len(found)))
    if unbound:
        info.append('  %d TBB/TBH tables had no CMP bound and were read as 256 entries' % unbound)
    info.append('API tables, deeper (information, not checked): %s' % (
        ', '.join('%s at depth %d' % (r, d) for r, d in sorted(reach.items(), key=lambda x: x[1])) or 'no hooked function'))
    if near:
        info.append('RAM tokens: the nearest to a RAM window is %s, %d bytes away' % (near[1], near[0]))
    counts = dict(code=len(code), ram=len(ram), edits=len(edits), entries=len(entries), tokens=len(tokens),
                  link=sum(1 for s, _ in tokens if s.startswith('link.ld ')), reached=len(depth), levels=levels, no_b=len(no_b),
                  api_records=count, api=len(api), displaced=displaced, transfers=len(transfers),
                  depth=depth, api_pointers=api)
    return bad, info, counts


def self_check(spec, ap, link_text, fw, w, th, clean):
    """Plant one row at a time in memory and rerun the checks: each must be refused by its named line. `clean` is the
    counts of the passing run (its closure and API code pointers). Returns (cases run, problems)."""
    code, ram = w['code'], w['ram']

    def in_code(a, b):
        return [n for n, s, e, _ in code if a < e and s < b]

    def plant(role, at):
        return dict(spec, edits=list(spec['edits']) + [{'role': role, 'address': '%#x' % at, 'before': '00bf00bf'}])

    cases, problems = [], []
    name, start = code[0][0], code[0][1]
    cases.append(('check 1: a call site 4 bytes into code window %s' % name, plant('Self-check call site', start + 4), link_text, w,
                  'edit Self-check call site [%#x, %#x) patches bytes in code window %s' % (start + 4, start + 8, name)))
    name, start = next((n, s) for n, s, _e, _ in code if not in_code(s - 4, s))
    cases.append(('check 2: an Entry trampoline 4 bytes before code window %s' % name, plant('Entry trampoline self_check', start - 4),
                  link_text, w, 'Entry trampoline self_check: its resume address %#x lies in code window %s' % (start, name)))
    name, start = ram[0][0], ram[0][1]
    cases.append(('check 3: a link.ld row naming RAM 8 bytes into RAM window %s' % name, spec,
                  link_text + '\ntio_self_check = %#x;\n' % (start + 8), w,
                  'link.ld tio_self_check names RAM %#x in RAM window %s' % (start + 8, name)))
    depth = clean['depth']
    deep = max(depth.values())
    f = min(t for t, d in depth.items() if d == deep)
    cases.append(('check 4: an Entry trampoline on %#x, which the closure reaches at depth %d (the deepest)' % (f, deep),
                  plant('Entry trampoline self_check', f), link_text, w,
                  'closure: %#x (reached from a code window at depth %d' % (f, deep)))
    iid, k, f = clean['api_pointers'][0]
    cases.append(('check 4: an Entry trampoline on %#x, word %d of the API table of interface %#x' % (f, k, iid),
                  plant('Entry trampoline self_check', f), link_text, w,
                  'API table of interface %#x, word %d: %#x hooks Entry trampoline self_check' % (iid, k, f)))
    cases.append(('check 4: a closure that does not follow the 16-bit B', spec, link_text, w,
                  'without the 16-bit B; the survey measured %d and %d following %s: check 4 must follow each of them '
                  '(it does not follow b)' % (*w['closure'], ', '.join(w['closureCalls'])),
                  dict(calls=tuple(c for c in CALLS if c != 'b'))))
    site, t = next((s, t) for s, t, kind in th.transfers()[0] if kind == 'bl' and FLASH <= t - 2 and t + 2 <= th.top and not in_code(t - 2, t + 2))
    cases.append(('check 5: a call site at %#x, whose second halfword the stock bl at %#x lands on' % (t - 2, site),
                  plant('Self-check call site', t - 2), link_text, w, 'a stock bl at %#x lands at %#x' % (site, t)))
    rebase = load(fw / 'tools/rebase_apply.py', 'stock_runtime_rebase')
    no_ram_rows = '\n'.join(line for line in link_text.splitlines() if not (
        rebase.LINK_SYMBOL.match(line) and RAM[0] <= int(rebase.LINK_SYMBOL.match(line).group(4), 16) < RAM[1]))
    first, _count, stride, at_ptr, at_size = w['apiRegistry']
    no_transfers = copy.copy(th)
    no_transfers._transfers = ([], 0)
    cases.append(('empty stage: a survey with no code windows', spec, link_text, dict(w, code=()), 'the survey has no code windows'))
    cases.append(('empty stage: a survey with no RAM windows', spec, link_text, dict(w, ram=()), 'the survey has no RAM windows'))
    cases.append(('empty stage: a tree with no edits', dict(spec, edits=[]), link_text, w, 'no edits enumerated'))
    cases.append(('empty stage: no RAM address named (link.ld without its RAM rows, no source scanned)', spec, no_ram_rows, w,
                  'no RAM address named by link.ld or the scanned sources', dict(scanned=())))
    cases.append(('empty stage: a closure that follows no branch kind', spec, link_text, w,
                  'the direct-branch closure of the code windows is empty', dict(calls=())))
    cases.append(('empty stage: an API registry of no record', spec, link_text, dict(w, apiRegistry=(first, 0, stride, at_ptr, at_size)),
                  'the API tables hold no code pointer'))
    cases.append(('empty stage: an image with no stock transfer decoded', spec, link_text, w,
                  'no stock transfer decoded from the AP', dict(th=no_transfers)))
    for label, s, text, win, want, *opts in cases:
        kw = dict(opts[0]) if opts else {}
        bad, _info, _n = run(s, ap, text, fw, win, kw.pop('th', th), **kw)
        if not any(want in line for line in bad):
            problems.append('self-check: %s was not refused (no line holds "%s")' % (label, want))
    return len(cases), problems


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--stock', type=Path, required=True, help="the stock ZIP of the tree's base")
    args = parser.parse_args()
    spec = json.loads((FW / 'build-inputs.json').read_text())
    w = survey(spec['stockBase'])
    with zipfile.ZipFile(args.stock) as z:
        ap = z.read('nuttx_ap.bin')
    got = hashlib.sha256(ap).hexdigest()
    if got != spec['stockAP']:
        raise SystemExit('FAIL stock runtime: the AP of %s (sha256 %s) is not build-inputs.json stockAP %s' % (args.stock, got, spec['stockAP']))
    link_text = (FW / 'link.ld').read_text()
    th = Thumb(ap, load(FW / 'tools/rebase_apply.py', 'stock_runtime_rebase').data_copy)
    bad, info, n = run(spec, ap, link_text, FW, w, th)
    for line in info:
        print(line)
    if not bad:
        cases, bad = self_check(spec, ap, link_text, FW, w, th, n)
    if bad:
        for line in bad:
            print('FAIL stock runtime: ' + line)
        raise SystemExit('stock runtime: %d problem(s)' % len(bad))
    print('PASS stock runtime (%s): %d code windows and %d RAM windows match the survey; %d edits (%d Entry trampolines) '
          'outside the code windows; %d RAM addresses named (%d link.ld rows) outside the RAM windows; direct-branch closure '
          'of the code windows: %d functions over %d levels (%d without the 16-bit B, both as surveyed), none hooked; API '
          'tables: %d records, %d code pointers, none '
          'hooked (depth 0); displaced ranges: %d addresses inside %d edits, no stock transfer of %d decoded or pointer word '
          'lands there; self-check: %d planted rows, each refused by its named line' % (
              spec['stockBase'], n['code'], n['ram'], n['edits'], n['entries'], n['tokens'], n['link'], n['reached'],
              n['levels'], n['no_b'], n['api_records'], n['api'], n['displaced'], n['edits'], n['transfers'], cases))


if __name__ == '__main__':
    main()
