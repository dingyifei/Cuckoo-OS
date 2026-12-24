"""The screenshot reads the memory that stock's display code uses, and chooses as that code does. Host only: reads the stock AP,
compiles one small C program, touches no device.

  python3 -I firmware/tests/shot_stock_test.py --stock <stock ZIP> [--out NEW_DIR]

  1. Each of the eight stock_lcd_*_ldr rows of link.ld is a 16-bit LDR (literal), and its word is the address listed here.
  2. Stock's own functions, run from the image's bytes by the small Thumb interpreter below, on a model of its RAM:
     - its display capture, which gives a PC tool the address, the row length and the panel's row for each eye, against
       src/dump-v1/dump_shot.c compiled for the host (picture, panel_row), for every state the compositor can leave: the four
       selectors, the eye flag, all shifts, the panel's row from -128 to 127. The capture asks the eye flag alone; the controller and dump_shot.c ask
       the selector too. The two agree because the compositor clears the flag and the shifts at the start of each compose and
       sets the flag only with selector 3, a shift only with selector 2 or 3; other states are not compared;
     - its question whether the controller is sending, and whether the panels are on: the word and the byte that dump_io_screen reads.
     The model holds the state at the offsets of stock_layout.h, so a wrong offset there shows here as well.
  3. Six altered copies of dump_shot.c and an altered word of each row must be refused."""
from pathlib import Path
import argparse, importlib.util, re, struct, subprocess, tempfile, zipfile

FW = Path(__file__).resolve().parents[1]
FLASH = 0x10190000
spec = importlib.util.spec_from_file_location('shot_dump_readonly', FW/'tests/dump_readonly_test.py')
RO = importlib.util.module_from_spec(spec)
spec.loader.exec_module(RO)
# Separate digits in test-only addresses, as in dump_readonly_test.py.
WORDS = {'main': 0x201f_1d40, 'left': 0x2029_0040, 'right': 0x2027_b5c0, 'state': 0x1829_ad80, 'frames': 0x1829_ae60,
         'busy': 0x196f_ac9c, 'compose': 0x196f_aca8, 'panel': 0x19df_7364}
CAPTURE = -0x1a    # from the state row to the entry of stock's display capture
BUSY, PANEL = -2, -2   # from the busy and the panel row to the entry of their questions
CAPTURE_HELPERS = 2    # its first two calls (clear the answer, fill in the picture's size) are not run
STACK, ANSWER, STOP = 0x1f00_0000, 0x1e00_0000, 0xffff_fffe
SCAN_BYTES = 302*280


class Fail(Exception):
    pass


class Thumb:
    """The few Thumb-2 instructions those functions use; anything else ends the test."""

    def __init__(self, ap, ram, words):
        self.ap, self.ram, self.words, self.r = ap, dict(ram), words, [0]*16
        self.n = self.z = self.c = self.v = 0
        self.skip, self.calls = [], 0

    def byte(self, a):
        if FLASH <= a < FLASH+len(self.ap):
            at = a-FLASH
            return self.words[at] if at in self.words else self.ap[at]
        if a not in self.ram:
            raise Fail('stock reads %#x, which the model does not have' % a)
        return self.ram[a]

    def load(self, a, n):
        return sum(self.byte(a+i) << 8*i for i in range(n))

    def store(self, a, v, n):
        for i in range(n):
            self.ram[a+i] = v >> 8*i & 255

    def flags(self, a, b, carry):
        t = a+b+carry
        r = t & 0xffffffff
        self.n, self.z, self.c, self.v = r >> 31, int(r == 0), t >> 32, (~(a ^ b) & (a ^ r)) >> 31 & 1
        return r

    def nz(self, r):
        self.n, self.z = r >> 31, int(r == 0)
        return r

    def cond(self, c):
        t = (self.z, self.c, self.n, self.v, self.c and not self.z, self.n == self.v, not self.z and self.n == self.v, True)[c >> 1]
        return bool(t) != bool(c & 1 and c != 15)

    def run(self, entry, r0=0):
        r = self.r
        r[0], r[13], r[14], pc = r0, STACK, STOP | 1, entry
        for _ in range(500):
            if pc == STOP:
                return r[0]
            h = self.load(pc, 2)
            wide = h >> 11 in (0x1d, 0x1e, 0x1f)
            g = self.load(pc+2, 2) if wide else 0
            here, pc = pc, pc+(4 if wide else 2)
            in_it = bool(self.skip)
            if in_it and not self.cond(self.skip.pop(0)):
                continue
            pc = (self.wide(here, h, g, pc) if wide else self.narrow(here, h, pc, in_it))
        raise Fail('stock code does not end')

    def narrow(self, here, h, pc, in_it):
        r, lo, n3 = self.r, h & 7, h >> 3 & 7
        set_ = (lambda x: x) if in_it else self.nz
        if h & 0xf800 == 0x2000: r[h >> 8 & 7] = set_(h & 255)
        elif h & 0xf800 == 0x2800: self.flags(r[h >> 8 & 7], ~(h & 255) & 0xffffffff, 1)
        elif h & 0xf000 == 0x3000:
            i, neg = h >> 8 & 7, h & 0x800
            saved = self.n, self.z, self.c, self.v
            r[i] = self.flags(r[i], ~(h & 255) & 0xffffffff if neg else h & 255, 1 if neg else 0)
            if in_it: self.n, self.z, self.c, self.v = saved
        elif h & 0xfc00 == 0x1800:
            b = r[h >> 6 & 7]
            r[lo] = self.flags(r[n3], ~b & 0xffffffff if h & 0x200 else b, 1 if h & 0x200 else 0)
        elif h & 0xff00 == 0x4600: r[lo | h >> 4 & 8] = r[h >> 3 & 15]
        elif h & 0xff00 == 0x4400: r[lo | h >> 4 & 8] = (r[lo | h >> 4 & 8]+r[h >> 3 & 15]) & 0xffffffff
        elif h & 0xffc0 == 0x4340: r[lo] = set_(r[lo]*r[n3] & 0xffffffff)
        elif h & 0xf800 == 0x4800: r[h >> 8 & 7] = self.load((here+4 & ~3)+(h & 255)*4, 4)
        elif h & 0xf800 == 0x6000: self.store(r[n3]+(h >> 6 & 31)*4, r[lo], 4)
        elif h & 0xf800 == 0x6800: r[lo] = self.load(r[n3]+(h >> 6 & 31)*4, 4)
        elif h & 0xf800 == 0xa800: r[h >> 8 & 7] = r[13]+(h & 255)*4
        elif h & 0xffc0 == 0xb240: r[lo] = (r[n3] & 255 ^ 128)-128 & 0xffffffff
        elif h & 0xfe00 == 0xb400:
            regs = [i for i in range(8) if h >> i & 1]+([14] if h & 0x100 else [])
            for i in reversed(regs): r[13] -= 4; self.store(r[13], r[i], 4)
        elif h & 0xfe00 == 0xbc00:
            for i in range(8):
                if h >> i & 1: r[i] = self.load(r[13], 4); r[13] += 4
            if h & 0x100: pc = self.load(r[13], 4) & ~1; r[13] += 4
        elif h & 0xf500 == 0xb100:
            if (r[lo] == 0) != bool(h & 0x800): pc = here+4+(h >> 9 & 1)*64+(h >> 3 & 31)*2
        elif h & 0xff00 == 0xbf00 and h & 15:
            c, m = h >> 4 & 15, h & 15
            n = 4-(m & -m).bit_length()+1
            self.skip = [c]+[c & 14 | m >> 3-i & 1 for i in range(n-1)]
        elif h & 0xf000 == 0xd000 and h >> 8 & 15 < 14:
            if self.cond(h >> 8 & 15): pc = here+4+((h & 255 ^ 128)-128)*2
        elif h & 0xf800 == 0xe000: pc = here+4+((h & 0x7ff ^ 0x400)-0x400)*2
        elif h != 0xbf00: raise Fail('unknown instruction %04x at %#x' % (h, here))
        return pc

    def wide(self, here, h, g, pc):
        r, rn, rd, rt = self.r, h & 15, g >> 8 & 15, g >> 12
        if h == 0xe92d:
            for i in reversed(range(16)):
                if g >> i & 1: r[13] -= 4; self.store(r[13], r[i], 4)
        elif h == 0xe8bd:
            for i in range(16):
                if g >> i & 1:
                    v = self.load(r[13], 4); r[13] += 4
                    if i == 15: pc = v & ~1
                    else: r[i] = v
        elif h & 0xf800 == 0xf000 and g & 0xd000 == 0xd000:
            s, i1, i2 = h >> 10 & 1, 1 ^ g >> 13 & 1 ^ h >> 10 & 1, 1 ^ g >> 11 & 1 ^ h >> 10 & 1
            to = here+4+(-s << 24 | i1 << 23 | i2 << 22 | (h & 0x3ff) << 12 | (g & 0x7ff) << 1)
            self.calls += 1
            if self.calls > self.helpers: r[14] = pc | 1; pc = to
        elif h & 0xfff0 == 0xf890: r[rt] = self.byte(r[rn]+(g & 0xfff))
        elif h & 0xfff0 == 0xf990: r[rt] = (self.byte(r[rn]+(g & 0xfff)) ^ 128)-128 & 0xffffffff
        elif h == 0xf8df: r[rt] = self.load((here+4 & ~3)+(g & 0xfff), 4)
        elif h & 0xfbe0 in (0xf000, 0xf040, 0xf060) and not g & 0x8000:   # and, mov (orr of nothing), mvn (orn of nothing), immediate
            i12 = (h >> 10 & 1) << 11 | (g >> 12 & 7) << 8 | g & 255
            if i12 >> 10 == 0: v = (i12 & 255)*(1, 0x10001, 0x1000100, 0x1010101)[i12 >> 8]
            else: v = (0x80 | i12 & 127) >> (i12 >> 7) | (0x80 | i12 & 127) << 32-(i12 >> 7) & 0xffffffff
            op = h & 0xfbe0
            if op == 0xf000: r[rd] = r[rn] & v
            elif rn == 15: r[rd] = v if op == 0xf040 else ~v & 0xffffffff
            else: raise Fail('unknown instruction %04x %04x at %#x' % (h, g, here))
        elif h & 0xfff0 == 0xf110 and rd == 15 and not h & 0x400 and not g & 0x7000: self.flags(r[rn], g & 255, 0)   # cmn.w
        elif h & 0xfff0 == 0xea20 and g & 0x30 == 0x20:   # bic.w with an arithmetic shift
            m = r[g & 15]
            r[rd] = r[rn] & ~((m-(m >> 31 << 32)) >> ((g >> 12 & 7) << 2 | g >> 6 & 3)) & 0xffffffff
        elif h & 0xfff0 == 0xe8d0 and g & 0xff0 == 0xfe0 and g & 15 == 15: r[rt] = self.load(r[rn], 4)   # ldaex
        elif h & 0xfff0 == 0xe8c0 and g & 0xff0 == 0xfe0: self.store(r[rn], r[rt], 4); r[g & 15] = 0      # stlex, always taken
        else: raise Fail('unknown instruction %04x %04x at %#x' % (h, g, here))
        return pc


def rows(ap, link, changed=None):
    """{row: its word}, each read as the module reads it: a 16-bit LDR (literal) at the row's address."""
    out = {}
    for name in WORDS:
        at = (link['stock_lcd_%s_ldr' % name] & ~1)-FLASH
        ins = struct.unpack_from('<H', ap, at)[0]
        if ins & 0xf800 != 0x4800:
            raise Fail('stock_lcd_%s_ldr is no 16-bit LDR (literal)' % name)
        out[name] = struct.unpack_from('<I', ap, (at+4 & ~3)+(ins & 255)*4)[0]
    if changed:
        out[changed] += 4
    return out


def check_rows(words):
    for name, want in WORDS.items():
        if words[name] != want:
            raise Fail('stock_lcd_%s_ldr loads %#x, not %#x' % (name, words[name], want))


def layout():
    text = (FW/'src/stock_layout.h').read_text()
    return {n: int(v, 16) for n, v in re.findall(r'^#define TIO_STOCK_LCD_(\w+) (0x[0-9a-f]+)u$', text, re.M)}


def capture(ap, link, words, at, state):
    """What stock's display capture answers for (selector, flag, left shift, right shift, panel row)."""
    selector, eyes, left, right, row = state
    base = words['state']
    ram = {base+at['SELECTOR']: selector, base+at['EYES']: eyes, base+at['SHIFT_LEFT']: left & 255, base+at['SHIFT_RIGHT']: right & 255, base+at['PANEL_ROW']: row & 255}
    ram.update({0x196f_ac74+i: 0 for i in range(4)})   # its own count of questions
    m = Thumb(ap, ram, {})
    m.helpers = CAPTURE_HELPERS
    if m.run((link['stock_lcd_state_ldr'] & ~1)+CAPTURE, ANSWER) != 0:
        raise Fail('stock\'s capture refuses the question')
    f = lambda o: m.load(ANSWER+o, 4)
    if f(0x20) != at['ROW_BYTES'] or f(0x2c) != at['ROW_BYTES'] or f(0x24) != f(0x30):
        raise Fail('stock\'s rows are not %d bytes long' % at['ROW_BYTES'])
    return f(0x1c), f(0x28), f(0x24)


DRIVER = '''#include "%s"
#include <stdio.h>
static uint8_t main_[3*%d+64];
unsigned dump_io_shot_gate(void){return 0;}bool dump_io_screen(TDDScreen *s){(void)s;return false;}bool dump_io_uncovered(void){return true;}void dump_io_build(char o[8]){(void)o;}
uint32_t dump_io_ms(void){return 0;}uint32_t dump_io_random(void){return 1;}void *dump_io_alloc(size_t a,size_t n){(void)a;(void)n;return NULL;}bool dump_io_post(uint8_t c,const TDDJob *j){(void)c;(void)j;return false;}
int main(void){int e,y,l,r,p;while(scanf("%%d %%d %%d %%d %%d",&e,&y,&l,&r,&p)==5){
 const TDDScreen s={.main=main_+32,.left=main_+32+%d,.right=main_+32+2*%d,.stride=%d,.margin=%d,.selector=(uint8_t)e,.eyes=(uint8_t)y,.shift_left=(int8_t)l,.shift_right=(int8_t)r,.panel_row=(int8_t)p};
 printf("%%ld %%ld %%u\\n",(long)(picture(&s,TDD_EYE_LEFT)-s.main),(long)(picture(&s,TDD_EYE_RIGHT)-s.main),panel_row(&s));}return 0;}
'''


def ours(out, name, source, at, states):
    """The same for dump_shot.c: (buffer number, offset in it) for each eye, and the panel's row."""
    c, exe = out/(name+'.c'), out/name
    copy = out/(name+'-shot.c')
    copy.write_text(source)
    c.write_text(DRIVER % (copy.name, SCAN_BYTES, SCAN_BYTES, SCAN_BYTES, at['ROW_BYTES'], at['MARGIN']))
    subprocess.run(['xcrun', 'clang', '-std=c11', '-Wall', '-Wextra', '-fsanitize=address,undefined', '-I', str(FW/'src/dump-v1'), str(c),
                    str(FW/'src/dump-v1/dump_codec.c'), '-o', str(exe)], check=True, capture_output=True, text=True)
    text = subprocess.run([str(exe)], input=''.join('%d %d %d %d %d\n' % s for s in states), check=True, capture_output=True, text=True).stdout
    return [tuple(map(int, line.split())) for line in text.splitlines()]


def compare(stock, mine, words, states):
    buffers = [words['main'], words['left'], words['right']]
    place = lambda v: buffers[(v+32)//SCAN_BYTES]+(v+32) % SCAN_BYTES-32
    if len(mine) != len(states):
        raise Fail('the C program answered %d of %d states' % (len(mine), len(states)))
    for state, want, (left, right, row) in zip(states, stock, mine):
        got = place(left), place(right), row
        if got != want:
            raise Fail('selector %d, eye flag %d, shifts %d and %d, panel row %d: stock sends %#x, %#x at row %d, we read %#x, %#x at row %d' % (*state, *want, *got))


def questions(ap, link, words, at):
    for value in (0, 1, 0x4000, 0x8000_0000):
        m = Thumb(ap, {words['busy']+i: value >> 8*i & 255 for i in range(4)}, {})
        m.helpers = 0
        if m.run((link['stock_lcd_busy_ldr'] & ~1)+BUSY) != (value != 0):
            raise Fail('stock does not take the word %#x as "the controller is sending"' % value)
    for value in (0, 1, 2, 255):
        m = Thumb(ap, {words['panel']+at['PANEL_ON']: value}, {})
        m.helpers = 0
        if m.run((link['stock_lcd_panel_ldr'] & ~1)+PANEL) != value:
            raise Fail('stock\'s panel question does not return the byte at %#x' % at['PANEL_ON'])


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--stock', type=Path, required=True)
    p.add_argument('--out', type=Path)
    a = p.parse_args()
    RO.check_stock(a.stock)
    ap, link, at = zipfile.ZipFile(a.stock).read('nuttx_ap.bin'), RO.link_symbols(), layout()
    words = rows(ap, link)
    check_rows(words)
    questions(ap, link, words, at)
    shifts = (-128, -17, -16, -15, -1, 0, 1, 2, 15, 16, 17, 127)
    states = [(s, 0, 0, 0, row) for s in (0, 1) for row in range(-128, 128)]
    states += [(s, e, l, r, row) for s, e in ((2, 0), (3, 0), (3, 1)) for l in shifts for r in shifts for row in (-128, -1, 0, 1, 60, 127)]
    stock = [capture(ap, link, words, at, s) for s in states]
    source = (FW/'src/dump-v1/dump_shot.c').read_text()
    refused = 0

    def refuse(what, f, *args):
        nonlocal refused
        try:
            f(*args)
        except Fail:
            refused += 1
            return
        raise SystemExit('FAIL: not refused: '+what)
    with tempfile.TemporaryDirectory(prefix='shot-stock-') as tmp:
        out = a.out.resolve() if a.out else Path(tmp)
        out.mkdir(parents=True, exist_ok=True)
        compare(stock, ours(out, 'shot', source, at, states), words, states)
        for n, (what, old, new) in enumerate((
                ('the eyes swapped', '(eye==TDD_EYE_RIGHT?s->right:s->left)', '(eye==TDD_EYE_RIGHT?s->left:s->right)'),
                ('the eye buffers never used', 's->selector==LCD_EACH&&s->eyes?', 'false?'),
                ('a shift without its limit', '-limited(shift,s->margin)', '-shift'),
                ('a shift the other way', '-limited(', '+limited('),
                ('the panel\'s row with every selector', '(s->selector==LCD_PART||s->selector==LCD_EACH)&&s->panel_row>0', 's->panel_row>0'),
                ('a negative panel row', '&&s->panel_row>0?', '?'))):
            assert source.count(old) == 1, 'the altered copy "%s" no longer fits dump_shot.c' % what
            refuse(what, compare, stock, ours(out, 'bad%d' % n, source.replace(old, new), at, states), words, states)
    for name in WORDS:
        refuse('another word at the row '+name, check_rows, rows(ap, link, name))
    print('PASS shot stock: the 8 display rows load the listed addresses; stock\'s display capture and dump_shot.c give the same address and row for both eyes in %d states; '
          'its two questions read our word and byte; %d bad cases refused' % (len(states), refused))


if __name__ == '__main__':
    try:
        main()
    except Fail as e:
        raise SystemExit('FAIL: %s' % e)
