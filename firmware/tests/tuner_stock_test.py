#!/usr/bin/env python3
"""What the tuner's two hooks rely on in the stock AP of the tree's base (trampolines.S tuner_mode_shim and tuner_reader_shim,
src/tuner-v1/tuner_stock.c). The addresses come from build-inputs.json and link.ld; the pins there hold the bytes themselves.
Prints no stock bytes.

  python3 -I firmware/tests/tuner_stock_test.py --stock <the tree's stock ZIP>"""
import argparse, json, re, struct, zipfile
from pathlib import Path
FW = Path(__file__).resolve().parents[1]
FLASH = 0x10190000
def main():
    p = argparse.ArgumentParser(); p.add_argument('--stock', type=Path, required=True); a = p.parse_args()
    ap = zipfile.ZipFile(a.stock).read('nuttx_ap.bin')
    link = {k: int(v, 16) & ~1 for k, v in re.findall(r'^(\w+) = (0x[0-9a-f]+);', (FW/'link.ld').read_text(), re.M)}
    edit = {e['role']: int(e['address'], 16) for e in json.loads((FW/'build-inputs.json').read_text())['edits']}
    consts = {k: int(v) for k, v in re.findall(r'(TU_\w*MODE)=(\d+)', (FW/'src/tuner-v1/tuner_session.h').read_text())}
    h = lambda at: struct.unpack_from('<H', ap, at-FLASH)[0]
    w = lambda at: struct.unpack_from('<I', ap, at-FLASH)[0]
    def bl(at):
        x, y = h(at), h(at+2); assert x & 0xf800 == 0xf000 and y & 0xd000 == 0xd000, 'no BL at '+hex(at)
        s, j1, j2 = x >> 10 & 1, y >> 13 & 1, y >> 11 & 1
        v = s << 24 | (j1 ^ s ^ 1) << 23 | (j2 ^ s ^ 1) << 22 | (x & 0x3ff) << 12 | (y & 0x7ff) << 1
        return at+4+(v-(1 << 25) if s else v)
    def literal(at):
        assert h(at) & 0xf800 == 0x4800, 'no LDR literal at '+hex(at); return (h(at) >> 8) & 7, w((at+4 & ~3)+(h(at) & 0xff)*4)
    # open() stores its second argument (the callback) and its fourth (the context) where the two LDR rows point
    cb, ctx = literal(link['stock_algo_event_ldr'])[1], literal(link['stock_algo_ctx_ldr'])[1]
    assert cb >> 24 == ctx >> 24 == 0x19 and cb != ctx
    o = link['stock_algo_open']; stores = {}
    regs = {}   # the LDR literals and word stores of open, in order
    for at in range(o, o+0xd0, 2):
        if h(at) & 0xf800 == 0x4800: r, v = literal(at); regs[r] = v
        elif h(at) & 0xffc0 == 0x6000: stores.setdefault(regs.get(h(at) >> 3 & 7), h(at) & 7)
        elif h(at) & 0xfff0 == 0xf8c0 and h(at+2) & 0xfff == 0: stores.setdefault(regs.get(h(at) & 7), h(at+2) >> 12)
    assert h(o+10) == 0x460c and h(o+14) == 0x469b, 'open: r4 = the callback, r11 = the context'
    assert stores.get(cb) == 4 and stores.get(ctx) == 11, 'open stores the callback and the context at the two literals: '+repr(stores)
    # the mode the session is opened with has a format text, so open accepts it; the one the hook sets does not, so it can't be used there
    options = bl(o+16); table = options+12
    assert h(options+4) == 0x2808 and h(options+8) == 0xe8df and h(options+10) == 0xf000, 'the format text is chosen by a byte table for modes 0..8'
    def text(mode):
        at = table+2*ap[table-FLASH+mode]; return h(at) & 0xff00 == 0x4800 and literal(at)[1]
    assert text(consts['TU_MODE']) and not text(7) and consts['TU_MIC_MODE'] == 9
    # site 1: stock asks for the mode in force; then it sets the mode from the session's byte, whose address is in r8, and hands
    # the format text in r4 to the recorder. Nothing has read either before, but for the log
    site = edit['Call site algo_mode']
    assert bl(site) == link['stock_algo_get_mode'] and h(site+14) == 0xf898 and h(site+16) == 0, 'the mode in force; then ldrb r0,[r8]'
    setter = bl(site+22); assert h(site+26) == 0x4622 and h(site+28) == 0x4631 and h(site+30) == 0xf8d9, 'mov r2,r4; mov r1,r6; ldr r0,[r9]'
    load = site-0xa2; assert h(load) == 0xf8df and h(load+2) >> 12 == 8, 'ldr.w r8,=the mode byte'
    mode_byte = w((load+4 & ~3)+(h(load+2) & 0xfff))
    # at the end stock puts the earlier mode back only while the mode in force is the session's byte: so the hook sets the byte
    back = site-0x55a
    assert bl(back-4) == link['stock_algo_get_mode'] and literal(back) == (3, mode_byte) and h(back+2) == 0x781b and h(back+4) == 0x4298, 'ldr r3,=the byte; ldrb; cmp r0,r3'
    assert h(back+6) & 0xff00 == 0xd100 and bl(back+12) == setter and back+6+4+2*(h(back+6) & 0xff) == back+16, 'the bne leaves the earlier mode unset'
    shim = re.search(r'^tuner_mode_shim:\n(.*?)\n b\.w stock_algo_get_mode', (FW/'trampolines.S').read_text(), re.S | re.M).group(1)
    shim = [re.sub(r'\s*@.*', '', x).strip() for x in shim.splitlines()]
    assert shim == ['push {r3,lr}', 'mov r0,r8', 'bl tuner_options', 'cbz r0,1f', 'mov r4,r0', '1:', 'pop.w {r3,lr}'], shim
    # site 2: the reader's first question; a stopped session goes on at the end of the loop with r4 = the result
    site, end = edit['Call site algo_reader'], link['stock_algo_reader_end']
    assert bl(site) == link['stock_algo_stopped'] and h(site+4) & 0xfd00 == 0xb100 and h(site+6) == 0x2400, 'cbz r0; movs r4,#0'
    assert h(site+8) & 0xf800 == 0xe000 and site+8+4+2*(h(site+8) & 0x3ff) == end, 'b to the end of the loop'
    assert h(end+10) == 0x601c, 'str r4,[r3]: the result'
    ours = int(re.search(r'TU_NOT_OURS=(\d+)', (FW/'src/tuner-v1/tuner_stock.h').read_text()).group(1))
    assert ' bl tuner_reader\n cmp r0,#%d ' % ours in (FW/'trampolines.S').read_text()
    print('PASS tuner stock: the callback and context words, the format text of mode %d and none for 7, the text in r4 and the mode byte that also decides the way back, the reader\'s way out' % consts['TU_MODE'])
if __name__ == '__main__': main()
