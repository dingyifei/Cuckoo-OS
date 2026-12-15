#!/usr/bin/env python3
"""Synthetic fixtures for two rules and two reviewed-entry checks of tools/rebase_derive.py --propose (port to stock 1.0.7.22):

  - the positional set-aside (positional_set_aside): a disagreeing align or entry is set aside only when sig agrees,
    call agrees with at least two paired votes under its 75 % rule, and x's T1 bounded body differs from the new image
    at that method's answer; no other method is ever set aside. evaluate() runs it through call_and_set_aside, which
    first writes the call record (the disabled one under --disable-method call); the row's proof then records the
    set-aside under positionalSetAside;
  - edge2's body rule (Methods.edge2): a bad edge counts, and blames, only inside x's own code (its bounded body, or an
    ABI range's bytes when they reach further); a bad edge past it, even one starting exactly at the body's end, is
    listed in badOutsideBody and does not disagree;
  - a REVIEWED_SITES entry's site pairs (reviewed_pairs): a pair holds when the new site has its pinned bytes and both
    sites name the row, the old one x and the new one the proposal: a BL (or B.W) to it, with the same link bit at
    both; a literal load of its word; or a field access whose base load and offset add up to it. One case per check,
    on either side: another BL target, link bit, literal word, base word or field offset; an odd site; a pin that is
    short, runs out of the image or does not match; an old site out of the image; a pair listed twice; no pairs. Each
    gives exactly one problem, which names the pair, and for an odd site, a pin or an image range the site at fault;
  - the form's row kinds (pairs_form_problems): only a RAM row (value-ram, or link.ld with both values in RAM) or an
    ABI range may use site pairs or the pairs method, which needs pairs listed; the tool's entries pass, and the
    module refuses to load with one code row added.

The set-aside, edge2 and site-pair cases build two small Thumb images in memory and run the tool's own code on them;
the row-kind cases give pairs_form_problems small entries, and run the module's own source with one entry added. The
method records the set-aside reads (sig, call, body, align, entry and the others) are given here in the form
evaluate() writes them, call's through the tool's own tally, so each case names the one condition that fails.
evaluate() is a closure in propose(): the hook cases call call_and_set_aside with a proof dict, and one source check
pins that evaluate() calls it once, before it counts agree and disagree. Offline: no stock ZIP, no TURBO_INPUTS, no
device. Every address is FLASH (or DATA_RUNTIME) plus a small offset, written that way because tests/ is scanned for
stock addresses. The live 1.0.6.11 to 1.0.7.22 pair is tests/rebase_propose_10722_test.py."""
import importlib.util
import inspect
import struct
from pathlib import Path

FW = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('rebase_rules_derive', FW/'tools/rebase_derive.py')
der = importlib.util.module_from_spec(spec)
spec.loader.exec_module(der)
FLASH = der.FLASH
PUSH, POP, NOP, MOVS1, MOVS2, ADDS2, BXLR, LDR = 0xb510, 0xbd10, 0xbf00, 0x2001, 0x2002, 0x3002, 0x4770, 0x4800


def image(size, placed):
    """size bytes of zero halfwords with each (offset, bytes) of placed written in."""
    raw = bytearray(size)
    for off, data in placed:
        raw[off:off + len(data)] = data
    return bytes(raw)


def code(at, *parts):
    """Thumb code at VA at: an int is one halfword, ('bl', target) a BL to target."""
    out = b''
    for part in parts:
        out += struct.pack('<H', part) if isinstance(part, int) else der.t4_encode(at + len(out), part[1], True)
    return out


def judge(answer, proposal, **extra):
    """A method's record as evaluate() writes it (rebase_derive judge)."""
    return dict(extra, state='none' if answer is None else 'agree' if answer == proposal else 'disagree',
                **({'answer': hex(answer)} if answer is not None else {}))


def counted(votes, proposal):
    """A call (or lit) record as evaluate()'s counted() writes it from its paired votes, through the tool's tally."""
    a, n, k = der.tally(votes)
    return judge(a, proposal, votes='%d of %d paired votes for %s' % (n, k, hex(a) if a is not None else 'no single address'),
                 paired=k)


def disagreeing(m):
    """The methods that reject the row in evaluate(): every disagreeing counting method does."""
    return [k for k in der.COUNTING if k in m and m[k]['state'] == 'disagree']


def set_aside_cases():
    # x's bounded body W, 12 bytes: push {r4,lr}; movs r0,#1; bl A; adds r0,#2; pop {r4,pc}
    x, a_old, p, a_new = FLASH + 0x40, FLASH + 0x100, FLASH + 0x80, FLASH + 0x140
    body = lambda at, target, imm=MOVS1: code(at, PUSH, imm, ('bl', target), ADDS2, POP)
    old = image(0x200, [(x - FLASH, body(x, a_old)), (a_old - FLASH, code(a_old, BXLR))])
    y = FLASH + 0x60                       # align's answer: a neighbour that differs from W at +2 (movs r0,#2)
    q = FLASH + 0xa0                       # an address no method but call names
    near = FLASH + 0x200 - 8               # an answer whose 12 bytes would run past the new image's end
    callee = (a_new - FLASH, code(a_new, BXLR))
    new = image(0x200, [(p - FLASH, body(p, a_new)), (y - FLASH, body(y, a_new, MOVS2)), callee])
    same = image(0x200, [(p - FLASH, body(p, a_new)), (y - FLASH, body(y, FLASH + 0x180)), callee])
    # W at T1 masks a literal load's offset field, so a neighbour that differs only there matches W
    lit = lambda at, imm8: code(at, PUSH, LDR | imm8, ADDS2, POP, 0, 0, 0, 0)
    old_lit = image(0x200, [(x - FLASH, lit(x, 1))])
    new_lit = image(0x200, [(p - FLASH, lit(p, 1)), (y - FLASH, lit(y, 2))])

    def run(o, n, typ='code', disabled=(), answer=y, votes=(p, p), sig=True, body=p, entry=None, others=None):
        methods = der.Methods(o, n, {}, disabled)
        m = {'sig': judge(p if sig else None, p), 'call': counted(votes, p), 'body': judge(body, p),
             'align': judge(answer, p)}
        if entry is not None:
            m['entry'] = judge(entry, p)
        m.update(others or {})
        return der.positional_set_aside(methods, typ, x, m), m

    cases = 0
    want = ("align answer %s set aside: sig agrees; call 2 of 2 paired votes for %s; x's T1 bounded body (12 bytes) "
            "differs at the answer from +2" % (hex(y), hex(p)))
    # 1, 2. the clean twin-run case, for a code row and an edit row: set aside, and no method is left disagreeing (the
    #       row is accepted as shift)
    for typ in ('code', 'edit'):
        got, m = run(old, new, typ=typ)
        assert got == {'align': want}, (typ, got)
        assert m['align'] == {'state': 'none', 'answer': hex(y)} and not disagreeing(m), (typ, m)
        cases += 1
    # 3. align and entry both slid onto the neighbour: both are set aside
    got, m = run(old, new, entry=y)
    assert got == {'align': want, 'entry': 'entry' + want[len('align'):]} and not disagreeing(m), got
    cases += 1
    # 4. sig agrees, but call's two paired votes and body name align's answer: call does not agree, so nothing is set
    #    aside; call, body and align disagree and the row stays rejected
    got, m = run(old, new, votes=(y, y), body=y)
    assert got == {} and disagreeing(m) == ['call', 'body', 'align'], (got, disagreeing(m))
    cases += 1
    # 5. only align and entry are ever set aside: with all three conditions holding, edge, lit, body, start and edge2
    #    disagree as well (lit, body and start at the neighbour, where W differs; edge and edge2 records carry no answer).
    #    Only align is set aside, and the others still reject the row
    bad_edge = {'state': 'disagree', 'good': [], 'bad': ['a bad edge']}
    got, m = run(old, new, body=y, others={'edge': bad_edge, 'lit': counted((y, y), p), 'start': judge(y, p),
                                           'edge2': dict(bad_edge, blame=[])})
    assert got == {'align': want} and disagreeing(m) == ['edge', 'lit', 'body', 'start', 'edge2'], (got, disagreeing(m))
    cases += 1
    # Each of these refuses, and align stays disagreeing (with call when call disagrees):
    # 6. call disabled (--disable-method call), even with call's record still agreeing
    # 7. call with one paired vote (it does not locate)
    # 8, 9. call has no 75 % answer: 2 of 3 and 2 of 4 paired votes (state none, though at least two are paired)
    # 10. call disagrees: its 3 paired votes name another address
    # 11. sig has no single answer
    # 12. W matches the new image at align's answer (a copy of x there; its BL displacement is masked)
    # 13. W matches at align's answer under T1 only (the literal load's offset differs)
    # 14. W would run past the new image's end at the answer: not counted as differing
    # 15, 16. the rule off (--disable-method set-aside), and an ABI range
    for o, n, kw, rest in ((old, new, {'disabled': ('call',)}, []), (old, new, {'votes': (p,)}, []),
                           (old, new, {'votes': (p, p, y)}, []), (old, new, {'votes': (p, p, y, y)}, []),
                           (old, new, {'votes': (q, q, q)}, ['call']), (old, new, {'sig': False}, []),
                           (old, same, {}, []), (old_lit, new_lit, {}, []), (old, new, {'answer': near}, []),
                           (old, new, {'disabled': ('set-aside',)}, []), (old, new, {'typ': 'abi'}, [])):
        got, m = run(o, n, **kw)
        assert got == {} and disagreeing(m) == rest + ['align'], (kw, got, disagreeing(m))
        cases += 1

    # The hook: call_and_set_aside writes m['call'], then runs the rule on m and records it in the proof
    def hook(n=new, disabled=(), votes=(p, p)):
        methods = der.Methods(old, n, {}, disabled)
        m, proof = {'sig': judge(p, p), 'body': judge(p, p), 'align': judge(y, p)}, {'proposal': 'a row'}
        der.call_and_set_aside(methods, 'code', x, m, proof, None if votes is None else lambda: counted(votes, p))
        return m, proof

    hooks = 0
    # 1. the rule applies: m['call'] is the counted record, and the proof holds positionalSetAside with its text
    m, proof = hook()
    assert m['call'] == counted((p, p), p) and proof == {'proposal': 'a row', 'positionalSetAside': {'align': want}}, (m, proof)
    assert not disagreeing(m), m
    hooks += 1
    # 2. the rule does not apply (W matches at align's answer): no positionalSetAside key
    # 3. --disable-method call: call is the disabled record, and no key
    # 4. --disable-method set-aside: call is counted as usual, and no key
    # 5. a row with no call votes: no call record, and no key
    for kw, call in (({'n': same}, counted((p, p), p)), ({'disabled': ('call',)}, {'state': 'none', 'note': 'disabled'}),
                     ({'disabled': ('set-aside',)}, counted((p, p), p)), ({'votes': None}, None)):
        m, proof = hook(**kw)
        assert m.get('call') == call and proof == {'proposal': 'a row'} and disagreeing(m) == ['align'], (kw, m, proof)
        hooks += 1
    # 6. evaluate() (a closure in propose(), so read from its source) calls it exactly once, before it counts agree and
    #    disagree
    lines = inspect.getsource(der.propose).splitlines()
    at = next(i for i, line in enumerate(lines) if line.startswith('    def evaluate('))
    end = next(i for i in range(at + 1, len(lines)) if lines[i].strip() and not lines[i].startswith(' ' * 5))
    ev = '\n'.join(lines[at:end])
    assert ev.count('call_and_set_aside(') == 1, ev.count('call_and_set_aside(')
    assert ev.index('call_and_set_aside(') < ev.index('\n        agree = [k for k in COUNTING '), 'hook after the count'
    hooks += 1
    return cases, hooks


def edge2_cases():
    # x: push; bl A; pop {r4,pc} (8 bytes, its bounded body), then the next function: push; bl B; pop
    x, p = FLASH + 0x40, FLASH + 0x100
    a_old, b_old, a_new, b_new, wrong = FLASH + 0x180, FLASH + 0x190, FLASH + 0x1a0, FLASH + 0x1b0, FLASH + 0x1c0
    pair = lambda at, a, b: code(at, PUSH, ('bl', a), POP, PUSH, ('bl', b), POP)
    # the same, but the next function starts with its BL, so B's BL starts exactly at the end of x's body (+8)
    tight = lambda at, a, b: code(at, PUSH, ('bl', a), POP, ('bl', b), POP)
    rows = {a_old: (a_new, 'linkld a'), b_old: (b_new, 'linkld b')}

    def walk(first, second, n=0, shape=pair):
        old = image(0x200, [(x - FLASH, shape(x, a_old, b_old))])
        new = image(0x200, [(p - FLASH, shape(p, first, second))])
        methods = der.Methods(old, new, {})
        return methods.edge2(x, p, n, der.Anchors(methods, rows, {}))

    good_a, good_b = '%s->%s (linkld a)' % (hex(a_old), hex(a_new)), '%s->%s (linkld b)' % (hex(b_old), hex(b_new))
    bad_a, bad_b = '%s->%s (linkld a)' % (hex(a_old), hex(wrong)), '%s->%s (linkld b)' % (hex(b_old), hex(wrong))
    cases = 0
    # 1. every edge lands: agree, and no badOutsideBody key (the proofs of such rows stay byte-identical)
    got = walk(a_new, b_new)
    assert got['state'] == 'agree' and got['good'] == [good_a, good_b] and 'badOutsideBody' not in got, got
    cases += 1
    # 2. a bad edge past x's body (+10, in the next function): listed; it neither disagrees nor blames
    got = walk(a_new, wrong)
    assert got['state'] == 'agree' and got['good'] == [good_a] and got['bad'] == [] and got['blame'] == [], got
    assert got['badOutsideBody'] == ['+10 ' + bad_b], got
    cases += 1
    # 3. the same bad edge inside x's body: disagrees and blames its anchor row
    got = walk(wrong, b_new)
    assert got['state'] == 'disagree' and got['bad'] == [bad_a], got
    assert got['blame'] == [('code', a_old)] and 'badOutsideBody' not in got, got
    cases += 1
    # 4. an ABI range of 16 bytes from x reaches into the next function: there the bad edge is in x's own code
    got = walk(a_new, wrong, n=16)
    assert got['state'] == 'disagree' and got['blame'] == [('code', b_old)] and 'badOutsideBody' not in got, got
    cases += 1
    # 5. a BL starting exactly at the end of x's body (+8) is past it: listed; it neither disagrees nor blames
    got = walk(a_new, wrong, shape=tight)
    assert got['state'] == 'agree' and got['good'] == [good_a] and got['bad'] == [] and got['blame'] == [], got
    assert got['badOutsideBody'] == ['+8 ' + bad_b], got
    cases += 1
    # 6. the last instruction before x's return (the BL at +2) with a bad edge still disagrees and blames; the good edge
    #    at +8 still counts as good
    got = walk(wrong, b_new, shape=tight)
    assert got['state'] == 'disagree' and got['bad'] == [bad_a] and got['good'] == [good_b], got
    assert got['blame'] == [('code', a_old)] and 'badOutsideBody' not in got, got
    cases += 1
    # 7-10. edge-lit: x is push; nop; pop {r4,pc} (6 bytes), then push; nop; pop, with the halfword at +k a literal load
    #   of an accepted value row's old word whose new word is wrong:
    #   7. +8, past x's body: listed;
    #   8. +6, starting exactly at the end of x's body: listed;
    #   9. +2, the last instruction before x's return: bad;
    #   10. +8 again, for an ABI range of 10 bytes, so the load is the range's last halfword (x + n - 2): bad
    word_old, word_new, word_bad = 0x12340000, 0x12350000, 0x12360000
    pool = FLASH + 0x80   # the pool word lies past the 64-byte walk in both images
    text = 'literal %s->%s (value w)' % (hex(word_old), hex(word_bad))

    def lit_image(at, k, pool_at, word):
        halves = [PUSH, NOP, POP, PUSH, NOP, POP]
        halves[k // 2] = LDR | (pool_at - ((at + k + 4) & ~3)) // 4
        return image(0x200, [(at - FLASH, code(at, *halves)), (pool_at - FLASH, struct.pack('<I', word))])

    for k, n, inside in ((8, 0, False), (6, 0, False), (2, 0, True), (8, 10, True)):
        methods = der.Methods(lit_image(x, k, pool, word_old), lit_image(p, k, pool + (p - x), word_bad), {})
        got = methods.edge2(x, p, n, der.Anchors(methods, {}, {word_old: (word_new, 'value w')}))
        if inside:
            assert got['state'] == 'disagree' and got['bad'] == [text] and got['blame'] == [('value', word_old)], (k, n, got)
            assert 'badOutsideBody' not in got, (k, n, got)
        else:
            assert got['state'] == 'none' and got['bad'] == [] and got['blame'] == [], (k, n, got)
            assert got['badOutsideBody'] == ['+%d %s' % (k, text)], (k, n, got)
        cases += 1
    return cases


def pairs_cases():
    # A row at x (old) and p (new); each image has a BL to it, a literal load of a RAM word, and a field access
    x, p, s_old, s_new = FLASH + 0x100, FLASH + 0x140, FLASH + 0x40, FLASH + 0x60
    ram_old, ram_new, base_old, base_new, off = 0x12340010, 0x12350010, 0x12340000, 0x12350000, 0x1c0
    pin = lambda image_, at, n: (n, der.sha(image_[at - FLASH:at - FLASH + n]))

    def site(at, kind, target, word=None, link=True, offset=off):
        """At `at`: a BL (or B.W, link False) to target (bl); or ldr r3,[pc] of `word` from the pool at +8 then, for
        field, ldr.w r0,[r3,#offset]."""
        if kind == 'bl':
            return [(at - FLASH, der.t4_encode(at, target, link) + code(at + 4, NOP, NOP))]
        ldr = code(at, LDR | (3 << 8) | ((at + 8 - ((at + 4) & ~3)) // 4))
        body = ldr + (struct.pack('<HH', 0xf8d3, offset) if kind == 'field' else code(at, NOP, NOP))
        return [(at - FLASH, body), (at + 8 - FLASH, struct.pack('<I', word))]

    def run(kind, typ, xv, pv, base=None, word_old=None, word_new=None, target_old=x, target_new=p, link_old=True,
            off_old=off, off_new=off, so=None, sn=None, n=4, bad_pin=False, twice=False):
        """reviewed_pairs on one pair (twice: the same pair listed twice) between an old image with the site at s_old
        and a new one with it at s_new; so and sn default to the decoded instruction (the ldr.w, for field)."""
        o = image(0x200, site(s_old, kind, target_old, word_old, link_old, off_old))
        new = image(0x200, site(s_new, kind, target_new, word_new, True, off_new))
        so = s_old + (2 if kind == 'field' else 0) if so is None else so
        sn = s_new + (2 if kind == 'field' else 0) if sn is None else sn
        size, digest = pin(new, sn, n)
        pair = (so, sn, size, '0' * 64 if bad_pin else digest)
        return der.reviewed_pairs(o, new, (pair, pair) if twice else (pair,), typ, xv, pv, base)

    bl_text = '1 reviewed site pair names %s: bl %s->%s' % (hex(p), hex(s_old), hex(s_new))
    head = lambda so, sn: 'pair %s->%s: ' % (hex(so), hex(sn))
    naming = lambda kind, so, sn, xv, pv: head(so, sn) + 'not a %s naming %s and %s in the two images' % (kind, hex(xv), hex(pv))
    lit_args = ('lit', 'ram', ram_old, ram_new)
    field_args = ('field', 'ram', base_old + off, base_new + off, (base_old, base_new))
    cases = 0
    # 1. bl: a BL to x in the old image and to p in the new one names the row
    text, why = run('bl', 'abi', x, p)
    assert why == [] and text == bl_text, (text, why)
    cases += 1
    # 2. bl to another new address: a problem, and the pair is not named in the text
    text, why = run('bl', 'abi', x, p, target_new=p + 0x20)
    assert why == [naming('bl', s_old, s_new, x, p)] and text.startswith('0 reviewed site pairs'), (text, why)
    cases += 1
    # 3. the pinned bytes do not match: a problem naming the new site
    text, why = run('bl', 'code', x | 1, p | 1, bad_pin=True)
    assert why == [head(s_old, s_new) + 'the 4 bytes at the new site %s are not the pinned ones' % hex(s_new)], why
    cases += 1
    # 4. lit: a literal load of the RAM word in each image names a RAM row
    text, why = run(*lit_args, word_old=ram_old, word_new=ram_new)
    assert why == [] and text.endswith('lit %s->%s' % (hex(s_old), hex(s_new))), (text, why)
    cases += 1
    # 5. lit of another word in the new image: a problem
    text, why = run(*lit_args, word_old=ram_old, word_new=ram_new + 4)
    assert why == [naming('lit', s_old, s_new, ram_old, ram_new)], why
    cases += 1
    # 6. field: [r3,#0x1c0] with r3 loaded from the base in each image names base + 0x1c0
    text, why = run(*field_args, word_old=base_old, word_new=base_new)
    assert why == [] and text.endswith('field %s->%s' % (hex(s_old + 2), hex(s_new + 2))), (text, why)
    cases += 1
    # 7. field whose register the new image loads from another word (the accepted base + 0x100), so the new site reads
    #    base + 0x2c0, not p, though its offset alone is the row's: a problem
    text, why = run(*field_args, word_old=base_old, word_new=base_new + 0x100)
    assert why == [naming('field', s_old + 2, s_new + 2, base_old + off, base_new + off)], why
    cases += 1
    # 8. field whose accepted base is another value than the one the site loads: a problem
    text, why = run('field', 'ram', base_old + off, base_new + off, (base_old, base_new + 0x100), base_old, base_new)
    assert why == [naming('field', s_old + 2, s_new + 2, base_old + off, base_new + off)], why
    cases += 1
    # 9. no pairs at all: a problem
    text, why = der.reviewed_pairs(b'', b'', (), 'ram', ram_old, ram_new)
    assert why == ['no pairs listed'], why
    cases += 1
    # The old image's half, each a problem with the new half as in case 1, 4 or 6:
    # 10. the old site is a BL to another target than x
    text, why = run('bl', 'abi', x, p, target_old=x + 0x20)
    assert why == [naming('bl', s_old, s_new, x, p)] and text.startswith('0 reviewed site pairs'), (text, why)
    cases += 1
    # 11. the old site is a B.W to x, the new one a BL to p: the link bit differs
    text, why = run('bl', 'abi', x, p, link_old=False)
    assert why == [naming('bl', s_old, s_new, x, p)], why
    cases += 1
    # 12. the old site loads another word than x
    text, why = run(*lit_args, word_old=ram_old + 4, word_new=ram_new)
    assert why == [naming('lit', s_old, s_new, ram_old, ram_new)], why
    cases += 1
    # 13, 14. the old site's field offset, or the new site's, is not the row's (+0x1bc): base + off is then not x, or
    #         not p
    for kw in ({'off_old': off - 4}, {'off_new': off - 4}):
        text, why = run(*field_args, word_old=base_old, word_new=base_new, **kw)
        assert why == [naming('field', s_old + 2, s_new + 2, base_old + off, base_new + off)], (kw, why)
        cases += 1
    # The pair itself, each a problem that names the site at fault:
    # 15, 16. an odd old site, an odd new site (the new pin taken at that odd site, so it matches)
    text, why = run('bl', 'abi', x, p, so=s_old + 1)
    assert why == [head(s_old + 1, s_new) + 'the old site %s is odd' % hex(s_old + 1)], why
    cases += 1
    text, why = run('bl', 'abi', x, p, sn=s_new + 1)
    assert why == [head(s_old, s_new + 1) + 'the new site %s is odd' % hex(s_new + 1)], why
    cases += 1
    # 17. the same pair listed twice: the first still holds and is named once; the second is a problem
    text, why = run('bl', 'abi', x, p, twice=True)
    assert why == [head(s_old, s_new) + 'listed more than once'] and text == bl_text, (text, why)
    cases += 1
    # 18. a pin of 2 bytes, shorter than the 4 bytes decoded at the new site
    text, why = run('bl', 'abi', x, p, n=2)
    assert why == [head(s_old, s_new) + 'its pin of 2 bytes is shorter than the 4 bytes decoded at the new site %s'
                   % hex(s_new)], why
    cases += 1
    # 19. the old site's 4 bytes run past the old image's end
    end = FLASH + 0x200
    text, why = run('bl', 'abi', x, p, so=end - 2)
    assert why == [head(end - 2, s_new) + 'the old site %s is outside the old image' % hex(end - 2)], why
    cases += 1
    # 20. the pinned bytes at the new site run past the new image's end
    text, why = run('bl', 'abi', x, p, sn=end - 4, n=8)
    assert why == [head(s_old, end - 4) + 'the 8 pinned bytes at the new site %s run outside the new image' % hex(end - 4)], why
    cases += 1
    return cases


def pairs_form_cases():
    """pairs_form_problems, which the module runs on REVIEWED_SITES when it loads: the site-pairs form only on a RAM row
    (value-ram, or link.ld with both values in RAM) or an ABI range, and the pairs method only with pairs listed."""
    ram, code_at = der.DATA_RUNTIME + 0x10, FLASH + 0x41
    entry = lambda old, new, method='pairs', pairs=((FLASH + 0x40, FLASH + 0x80, 4, '0' * 64),): dict(
        {'old': old, 'new': new, 'bytes': None, 'votes': (method, 'text'), 'reason': 'r'}, **({'pairs': pairs} if pairs else {}))
    form = ': the site-pairs form is for RAM rows and ABI ranges only'
    cases = 0
    # 1. the tool's own entries: no problem, and exactly the four reviewed ones use the form (two RAM rows named here,
    #    and two ABI ranges, whose names are stock addresses)
    assert der.pairs_form_problems(der.REVIEWED_SITES) == [], der.pairs_form_problems(der.REVIEWED_SITES)
    users = sorted(k for k, v in der.REVIEWED_SITES.items() if 'pairs' in v or v['votes'][0] == 'pairs')
    assert [k for k in users if k[1] != 'abi-range'] == [('1.0.7.22', 'linkld', 'tio_notif_page'),
                                                        ('1.0.7.22', 'value-ram', 'native_light_peak')] and \
        [k[:2] for k in users if k[1] == 'abi-range'] == [('1.0.7.22', 'abi-range')] * 2, users
    cases += 1
    # 2-4. a RAM link.ld row, a value-ram row and an ABI range may use it (the pairs method or another one)
    for key, e in ((('t', 'linkld', 'a'), entry(ram, ram + 4)), (('t', 'value-ram', 'b'), entry(ram, ram + 4, 'lit')),
                   (('t', 'abi-range', 'c'), entry(code_at - 1, code_at + 0x3f))):
        assert der.pairs_form_problems({key: e}) == [], key
        cases += 1
    # 5-9. a code link.ld row, an edit, a code value, and a link.ld row with only its old, or only its new, value in
    #      RAM may not, even with another method than pairs; one problem each
    for key, e in ((('t', 'linkld', 'a'), entry(code_at, code_at + 0x40)), (('t', 'edit', 'b'), entry(code_at - 1, code_at + 0x3f)),
                   (('t', 'value-code', 'c'), entry(code_at, code_at + 0x40, 'lit')), (('t', 'linkld', 'd'), entry(ram, code_at)),
                   (('t', 'linkld', 'e'), entry(code_at, ram))):
        assert der.pairs_form_problems({key: e}) == ['%s %s %s%s' % (key + (form,))], (key, der.pairs_form_problems({key: e}))
        cases += 1
    # 10. the pairs method with no pairs listed, on an ABI range
    key = ('t', 'abi-range', 'f')
    assert der.pairs_form_problems({key: entry(code_at - 1, code_at + 0x3f, pairs=None)}) == \
        ['t abi-range f: its method is pairs, but it lists no pairs'], key
    cases += 1
    # 11. the module refuses to load with such an entry: its source, one code-row entry added to REVIEWED_SITES, raises
    #     SystemExit naming it
    path = FW/'tools/rebase_derive.py'
    source, anchor = path.read_text(), 'REVIEWED_SITES = {\n'
    assert source.count(anchor) == 1, 'REVIEWED_SITES opening line'
    bad = anchor + ("    ('t', 'linkld', 'a_code_row'): {'old': FLASH + 0x41, 'new': FLASH + 0x81, 'bytes': (4, '0' * 64), "
                    "'pairs': ((FLASH + 0x40, FLASH + 0x80, 4, '0' * 64),), 'votes': ('pairs', 'text'), 'reason': 'r'},\n")
    module = importlib.util.module_from_spec(importlib.util.spec_from_file_location('rebase_rules_bad_derive', path))
    try:
        exec(compile(source.replace(anchor, bad), str(path), 'exec'), module.__dict__)
        got = None
    except SystemExit as error:
        got = str(error)
    assert got == 'rebase_derive: t linkld a_code_row' + form, got
    cases += 1
    return cases


def main():
    assert {'call', 'set-aside'} <= set(der.DISABLE_METHODS), der.DISABLE_METHODS
    assert der.SET_ASIDE_METHODS == ('align', 'entry'), der.SET_ASIDE_METHODS
    (a, h), b, c, d = set_aside_cases(), edge2_cases(), pairs_cases(), pairs_form_cases()
    print('PASS rebase rules: positional set-aside %d cases, call_and_set_aside hook %d cases, edge2 body rule %d cases, '
          'reviewed site pairs %d cases (synthetic images), site-pairs row kinds %d cases' % (a, h, b, c, d))


if __name__ == '__main__':
    main()
