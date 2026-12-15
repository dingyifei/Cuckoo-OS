"""TMG23: the notification card's two call sites as built on stock 1.0.7.22, read from the AP image of a firmware ZIP.

The card draws and measures with its 16 px font through two retargeted stock calls (src/notif-v1/notif_card.c):
  'Call site notif_label_font'  the card label style function's long-mode call (stock 1.0.7.22 0x109d_a0b8);
  'Call site notif_layout_font' the card layout's layout pass on its page root (0x109d_b680), whose thunk sets the
                                layout's measuring font in the caller's r6 from notif_card_measure_font(page = r4, r6).
Since tmg23n(9) (the card under the board guard, decomp dirty/emu/tmg23-notif/paging CARD-GUARD.md) the label site is the
stock long-mode call alone, and the font is chosen and set only at the layout site, from one read of the guard.

1.0.7.22 only, like src/stock_layout.h: every stock address and hash below is the 1.0.7.22 AP's (stockAP 65a125b6...),
and the test refuses any other stock AP. The 1.0.6.11 readings and pins are this test as it was before p722(40) (the
TMG24 line's, unchanged since tmg24(69)); a 1.0.6.11 tree is built from its own commits. What the design relies on was
read again on 1.0.7.22 (the card re-read, decomp dirty/re-1.0.7.22/port-1/notif-card-10722/NOTIF-CARD-10722-REREAD.md,
sections 1 and 2) and is checked here on those bytes; nothing was run on an emulator or a device:
  - the label style function is 1.0.6.11's instructions with its callees moved: the site passes r0 = the label and
    r1 = 1 (DOT); the card build calls it once per card label (app name, title, subtitle, body), with no kind input;
  - the layout keeps the thunk's contract: r4 is the page from mov r4,r0 on every path to the site, r6 is written by
    mov r6,r0 after the 20 px getter and nothing else writes it before the layout reads it, and the caller reloads r0
    and writes r1 to r3 after the site before reading them. It reads r6 (the measuring font the thunk gives) in the
    body measure and the two header-width measures, so those measure with the card font (check 10);
  - 1.0.7.22 changed the layout's body measure: it passes the text flag 0 where 1.0.6.11 passed 4. 1.0.7.22's text
    engine has no flag bit 2 any more and always takes the path bit 2 selected, which 1.0.6.11's card labels took
    through their bit-7 byte; so the measure and the draw select the same text path as on 1.0.6.11 (the re-read's
    R3-8 to R3-10, read on both images). Whether the rewritten wrap breaks a given body into the same lines at 472 px
    is not determined here: that needs the emulator (the re-read's section 7, item 1);
  - the layout runs only for an item of kind 1 (check 9): from the card fill when the item's +5 is 1, and from the
    language callback when the page's +0x60 is not 0 and its +0x61 is 1. 1.0.7.22 adds kind 4 (item +5 == 4), which
    reaches neither; so the layout site needs no kind test, and a kind-4 card's hidden labels keep the font of the last
    kind-1 layout.
Those readings hold for these exact bytes only, so this test pins the SHA-256 of each stock function it reads (its code
and its literal pool) and fails on any other byte.

Symbols come from a plain build of the tree that must be the given ZIP byte for byte, as in battery_hook_image_test.py
(--built DIR uses a build already made; otherwise the tree is built once in the toolchain container, or with
--llvm-bin on the host). Paths are read with tests/stock_layout_test.py's walker (walk and flow: fall-through, branch
and table targets; a call falls through) and its reaching-writes dataflow, both of which refuse an instruction they do
not know.

Checks:
  1. stock: the AP is the pinned 1.0.7.22 AP; the label style function and the layout have their pinned SHA-256; the
     long-mode BL goes to the long-mode setter with movs r1,#1; mov r0,r4 before it and mov r0,r4 after it; the
     layout's 20 px getter BL is preceded by movs r0,#20 and followed by mov r6,r0, the layout-pass BL goes to the
     layout pass and is followed by ldr r0,[r4,#8];
  2. built: both functions are the stock bytes except the 4 bytes of each site; the sites are BLs to
     notif_card_long_mode and notif_card_layout_thunk;
  3. built: the thunk is push {r4,lr}; BL the layout pass; mov r0,r4; mov r1,r6; BL notif_card_measure_font; mov r6,r0;
     pop {r4,pc};
  4. built: in the stock part of the image no other BL, BLX, B.W or B<c>.W reaches the two targets or the card font
     functions (notif_card_measure_font, notif_card_font, notif_card_font_guarded and the constructor
     tft_card16_font_new), and no aligned word holds a pointer to any of them;
  5. built (who makes the card's 16 px font; when it is made, never at boot and since tmg23n(9) only after G read true,
     is the host steps' claim): in the module's code, every 32-bit branch to the font constructor tft_card16_font_new
     lies inside notif_card_font, every one to notif_card_font inside notif_card_measure_font or (TMG24)
     notif_card_font_guarded, every one to notif_card_measure_font inside the thunk, and every one to
     notif_card_font_guarded inside the music page's rows_font (music_service.c, after the page's labels exist; it makes
     the font if no card made it yet); no aligned word of the module's code or read-only data holds a pointer to any of
     them. With check 4, the constructor is reached only through notif_card_font, from the layout site's
     notif_card_measure_font or from the music page's rows_font, as far as 32-bit branches and aligned words show (a
     16-bit branch in the module is not followed). notif_card_long_mode reaches no font code: its only 32-bit branch is
     the one to the stock long-mode setter.
  6. built (the font licenses, OFL condition 2): the linked AP image holds turbo-px16's notice tft_uni16_notice (the bytes
     of src/font-v1/LICENSES/unifont-OFL.txt: the font's name, the copyright notice and the whole license text) and
     Fusion's TFT_NOTICE (tools/font_tables.py notice()), each exactly once, NUL-terminated, in the module's read-only data.
  7. stock (tmg23n(9)): r4 is the page at the layout site: mov r4,r0 at 0x109d_b54c, and no instruction on the paths
     from there to the site (the linear run and the three out-of-line blocks that rejoin it) writes r4; read by a small
     Thumb-2 classifier that refuses any encoding it does not know (the bytes are pinned by check 1).
  8. stock and built (tmg23n(9), the font check's getter, a normal link.ld row): lv_obj_get_style_prop (0x105a_1214, its
     code and literal pool) has its pinned SHA-256, with the NULL test (cbnz r0 over the __assert call), the selector
     part | state (ldrh r4,[r0,#0x30]; orrs r1,r4), the style lookup call and the default-value call; the text_font
     setter (menu_text_font, 0x105a_2a02) passes movs r1,#0x5a to lv_obj_set_local_style_prop (0x105a_1f54); and in the
     built notif_card_font_on every BL to the getter has movs r1,#0 and movs r2,#0x5a before it in the function.
  9. stock (1.0.7.22, the kind gate): the card fill and the language callback have their pinned SHA-256; the layout's
     only callers in the stock image are the BL in the fill and the BL in the language callback, and no aligned word
     points at it; in the fill, ldrb r6,[r1,#5] (the item's +5, r1 the fill's item argument), cmp r6,#1 and beq to the
     kind-1 block, and with that beq's taken edge removed the layout call cannot be reached from the fill's entry; in
     the language callback, ldrb.w r2,[r0,#0x61], cmp r2,#1 and bne past the call, and with the bne's fall-through edge
     removed the layout call cannot be reached from its entry.
 10. stock (1.0.7.22, the measuring font): in the layout, the only write of r6 that reaches the body measure (mov r2,r6
     before the text size call) and the two header-width calls (mov r1,r6) is the mov r6,r0 after the 20 px getter,
     and every path from the layout's entry to each of them passes the layout site; the body measure is the text size
     call with r2 = r6, line space 6 at [sp] (movs r2,#6; str r2,[sp]) and the text flag 0 at [sp,#8] (str r3,[sp,#8],
     whose r3 is only movs r3,#0).
No pins of the tree are checked and nothing touches a device.

  python3 -I firmware/tests/notif_card_image_test.py --zip <firmware ZIP> --stock <stock 1.0.7.22 ZIP> [--llvm-bin DIR | --built DIR]
"""
from pathlib import Path
import argparse,hashlib,importlib.util,struct,sys
FW=Path(__file__).resolve().parents[1]
def load(name,path):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module
H=load('notif_hook_image',FW/'tests/battery_hook_image_test.py')
L=load('notif_card_paths',FW/'tests/stock_layout_test.py')   # its walker and reaching-writes dataflow (checks 9 and 10)
sys.path.insert(0,str(FW/'tools'))
import font_tables as FT  # noqa: E402  (its notice(), Fusion's in-image notice text)
FLASH=H.FLASH
STOCK_AP='65a125b69a6cc8dd72a9e63fb5ca2933db82ec0e29a735fe2bfdead382f836ed'   # stock 1.0.7.22 nuttx_ap.bin
STYLE=(0x109d_a064,0x109d_a0d0)    # the card label style function and its literal pool (stock 1.0.7.22)
STYLE_SHA='28f7646bbb30bcd24598e34aea166db87627cbadc31c442104a2fb5fe270cebf'
LABEL_SITE=0x109d_a0b8             # its long-mode call
LONG_MODE=0x1053_2d3c              # lv_label_set_long_mode
LAYOUT=(0x109d_b544,0x109d_bb24)   # the card layout function and its literal pool
LAYOUT_SHA='f676ea214a9379b7125ddd3ae42e981858abbcebd5d30f67f9d7004d7dc8164c'
GETTER_SITE=0x109d_b61a            # the layout's 20 px getter call (its measuring font)
GETTER=0x1079_b00c
LAYOUT_SITE=0x109d_b680            # the layout's layout-pass call on its page root
UPDATE_LAYOUT=0x1059_f76c
MOVS_R1_1,MOV_R0_R4,MOVS_R0_20,MOV_R6_R0,LDR_R0_R4_8=0x2101,0x4620,0x2014,0x4606,0x68a0
MOV_R4_R0,MOV_R1_R6=0x4604,0x4631
PAGE_MOV=0x109d_b54c               # mov r4,r0: the page in r4 from here
# the paths from PAGE_MOV to the layout site: the linear run and the out-of-line blocks it branches to that come back
# (to 0x109d_b5f8, 0x109d_b618 and 0x109d_b666); the early exit at 0x109d_ba8a returns and never reaches the site
GET_STYLE=(0x105a_1214,0x105a_1284)  # lv_obj_get_style_prop and its literal pool
GET_STYLE_SHA='244a423d8ee915f8290405805c3c5a4bf97423c01df39c9edc64fbe17d94fca0'
GET_SELECTOR,GET_DEFAULT,ASSERT=0x105a_0ef8,0x105b_0a98,0x104f_a944
TEXT_FONT_SETTER,SET_LOCAL_PROP=0x105a_2a02,0x105a_1f54
R4_PATHS=((0x109d_b54e,LAYOUT_SITE),(0x109d_ba92,0x109d_ba96),(0x109d_ba96,0x109d_baa0),(0x109d_baa0,0x109d_baae))
# check 9: who runs the layout. The card fill (item in r1) and the language callback (the page in r0), and their calls
FILL=(0x109d_bb24,0x109d_bc38)
FILL_SHA='72b5eb0b43225baee0556bd7525c186cc6875a444ed3d9c2e25a073e0c5d0797'
LANG=(0x109d_bd20,0x109d_bd68)
LANG_SHA='310c31e8ee2c8bfc3388ab38430445cfd0c56e75d7e25e8df93c6299b4c8efdf'
LAYOUT_CALLERS={0x109d_bc0c:'the card fill, for an item whose +5 is 1',0x109d_bd40:'the language callback, for a page whose +0x61 is 1'}
FILL_GATE=((0x109d_bb34,'4e79'),(0x109d_bb3a,'012e13d0'))   # ldrb r6,[r1,#5]; ...; cmp r6,#1; beq 0x109d_bb66
FILL_KIND1=(0x109d_bb3c,0x109d_bb66)   # the beq's taken edge: the kind-1 block
LANG_GATE=(0x109d_bd38,'90f86120012a02d1')   # ldrb.w r2,[r0,#0x61]; cmp r2,#1; bne 0x109d_bd46
LANG_KIND1=(0x109d_bd3e,0x109d_bd40)   # the bne's fall-through edge: the layout call
# check 10: the measuring font in r6 and the body measure
R6_SET=GETTER_SITE+4               # mov r6,r0
R6_READS={0x109d_b740:'the body measure (mov r2,r6)',0x109d_b7f2:'the first header-width measure (mov r1,r6)',
          0x109d_b7fe:'the second header-width measure (mov r1,r6)'}
MEASURE_CALL,MEASURE=0x109d_b742,0x1052_4e50   # bl lv_text_get_size (size, text, font, letter space, [line space, max width, flag])
MEASURE_ARGS=((0x109d_b724,0x2300),(0x109d_b730,0x9302),(0x109d_b73a,0x2206),(0x109d_b73c,0x9200),(0x109d_b740,0x4632))
# movs r3,#0; str r3,[sp,#8] (flag 0); movs r2,#6; str r2,[sp] (line space 6); mov r2,r6 (font)

def writes(hw,hw2):
    """The registers a Thumb-2 instruction writes (lr for BL; conservative: a conditional write counts), or None for an
    encoding this classifier does not know."""
    if hw>>11 in (0x1d,0x1e,0x1f):                    # 32-bit
        if hw&0xfe50==0xe810 or hw&0xfe50==0xe910:    # LDM (IA/DB): the list, and rn with writeback
            return {r for r in range(16) if hw2>>r&1}|({hw&0xf} if hw&0x20 else set())
        if hw&0xfe40==0xe800 or hw&0xfe40==0xe900:    # STM: rn with writeback
            return {hw&0xf} if hw&0x20 else set()
        if hw&0xfe40==0xe840 or hw&0xfe40==0xe940:    # LDRD/STRD (imm), LDREX family
            w={hw&0xf} if hw&0x20 and hw&0x100 or hw&0xfe40==0xe840 and hw&0x20 else set()
            return ({hw2>>12,hw2>>8&0xf}|w) if hw&0x10 else w
        if hw&0xfe00==0xea00:                         # data processing (shifted register)
            op,rd=hw>>5&0xf,hw2>>8&0xf
            return set() if op in (0,4,8,13) and rd==0xf and hw&0x10 else {rd}
        if hw&0xf800==0xf000 and hw2&0x8000:          # branches and misc control: BL writes lr
            return {14} if hw2&0x5000==0x5000 else set()
        if hw&0xf800==0xf000:                         # data processing (modified or plain immediate)
            return {hw2>>8&0xf}
        if hw&0xfe00==0xf800:                         # loads and stores (single)
            w={hw&0xf} if not hw&0x80 and hw2&0x800 and hw2&0x100 else set()
            return ({hw2>>12}|w) if hw&0x10 else w
        if hw&0xff00==0xfa00:                         # data processing (register)
            return {hw2>>8&0xf}
        if hw&0xff80==0xfb00:                         # multiply (32-bit result)
            return {hw2>>8&0xf}
        if hw&0xff80==0xfb80:                         # long multiply and divide
            return {hw2>>12,hw2>>8&0xf} if hw>>4&7 not in (1,3) else {hw2>>8&0xf}
        return None
    top=hw>>8
    if top<0x18:return {hw&7}                         # shifts (immediate)
    if top<0x20:return {hw&7}                         # add/sub register or imm3
    if top<0x28:return {top&7}                        # movs imm8
    if top<0x30:return set()                          # cmp imm8
    if top<0x40:return {top&7}                        # adds/subs imm8
    if top<0x44:return set() if hw>>6&0xf in (8,10,11) else {hw&7}   # data processing: tst, cmp, cmn write nothing
    if top==0x44 or top==0x46:return {(hw>>4&8)|(hw&7)}               # add/mov (high registers)
    if top==0x45:return set()                         # cmp (high registers)
    if top==0x47:return {14} if hw&0x80 else set()    # bx / blx
    if top<0x50:return {top&7}                        # ldr literal
    if top<0x60:return {hw&7} if hw>>9&7>=3 else set()   # load/store (register): ldrsb and the loads write rt
    if top<0x90:return {hw&7} if hw&0x800 else set()     # load/store (immediate)
    if top<0xa0:return {top&7} if hw&0x800 else set()    # load/store (sp-relative)
    if top<0xb0:return {top&7}                        # adr / add rd, sp
    if top in (0xb0,0xb1,0xb3,0xb4,0xb5,0xb9,0xbb,0xbe,0xbf):return set()   # sp adjust, cbz/cbnz, push, bkpt, it/hints
    if top in (0xb2,0xba):return {hw&7}               # extend, reverse
    if top in (0xbc,0xbd):return {r for r in range(8) if hw>>r&1}|({15} if top==0xbd else set())   # pop
    if top<0xc8:return set()                          # stm (writeback to rn only for an rn outside the list)
    if top<0xd0:return {r for r in range(8) if hw>>r&1}|{top&7}  # ldm
    if top<0xe8:return set()                          # conditional branch, svc, b
    return None
def r4_unwritten(stock):
    """Check 7: mov r4,r0 at PAGE_MOV, then no write of r4 on R4_PATHS; returns the instructions read."""
    assert H.half(stock,PAGE_MOV)==MOV_R4_R0,'stock: no mov r4,r0 at %#x'%PAGE_MOV
    n=0
    for lo,hi in R4_PATHS:
        a=lo
        while a<hi:
            hw=H.half(stock,a);size=4 if hw>>11 in (0x1d,0x1e,0x1f) else 2
            w=writes(hw,H.half(stock,a+2) if size==4 else 0)
            assert w is not None,'stock: an instruction at %#x (%04x) the r4 check does not know'%(a,hw)
            assert 4 not in w,'stock: the instruction at %#x writes r4 on the way to the layout site'%a
            a+=size;n+=1
        assert a==hi,'stock: the path %#x..%#x does not end on an instruction boundary'%(lo,hi)
    return n

# Paths on the stock image (checks 9 and 10, and notif_geom_image_test.py): tests/stock_layout_test.py's walk graph of
# one function (fall-through, branch and table targets; a call falls through, a return or an unconditional branch ends
# a path) and its reaching-writes dataflow (a call writes r0-r3, r12 and lr). Both refuse an instruction they do not know.
_GRAPHS={}
def graph(image,entry):
    """(instructions reached from entry, successors, the walker's image, predecessors, IT-conditional instructions)."""
    key=(id(image),entry)
    if key not in _GRAPHS:
        img=_GRAPHS.setdefault((id(image),'image'),(L.Image(image),))[0]
        try:reached,preds,conds=L.flow(img,entry)
        except L.Fail as e:raise AssertionError('stock: the function at %#x does not decode for the path checks: %s'%(entry,e))
        succ={}
        for b,ps in preds.items():
            for a in ps:succ.setdefault(a,set()).add(b)
        _GRAPHS[key]=(reached,succ,img,preds,conds)
    return _GRAPHS[key]
def reach(image,entry,start=None,cut=(),cut_edges=()):
    """The instructions reachable from start (the entry by default) in the function at entry, never entering an
    instruction of cut nor taking an edge of cut_edges; each cut instruction and edge must exist."""
    reached,succ=graph(image,entry)[:2]
    for a in cut:assert a in reached,'stock: %#x is not an instruction reached in the function at %#x'%(a,entry)
    for a,b in cut_edges:assert b in succ.get(a,()),'stock: no edge %#x -> %#x in the function at %#x'%(a,b,entry)
    start=entry if start is None else start
    seen,work={start},[start]
    while work:
        x=work.pop()
        for y in succ.get(x,()):
            if y not in seen and y not in cut and (x,y) not in cut_edges:seen.add(y);work.append(y)
    return seen
def writers(image,entry,use,reg):
    """The instructions whose write of r<reg> can reach the instruction at use ('entry' when a path writes it nowhere)."""
    reached,_s,img,preds,conds=graph(image,entry)
    assert use in reached,'stock: %#x is not an instruction reached in the function at %#x'%(use,entry)
    try:return L.reaching_writes(img,entry,preds,conds,use,reg)
    except L.Fail as e:raise AssertionError('stock: r%d at %#x in the function at %#x: %s'%(reg,use,entry,e))

def sha(b):return hashlib.sha256(b).hexdigest()
def span(image,lo,hi):return image[lo-FLASH:hi-FLASH]
def places(found):
    """A census difference for a message: branch sites and (address, 'pointer') words, in hex."""
    return sorted('%#x'%f if isinstance(f,int) else '%#x (a pointer word)'%f[0] for f in found)
def extent(symbols,addr):
    """[addr, the next symbol's address): a function's bytes as far as the symbol table tells."""
    return addr,min(v for v in symbols.values() if v>addr)
def check(tree_zip,stock_zip,symbols,mapping=None):
    image,stock=H.ap(tree_zip),H.ap(stock_zip)
    assert sha(stock)==STOCK_AP,'stock: the AP is not the stock 1.0.7.22 AP this test was read on (sha256 %s)'%sha(stock)
    names=('notif_card_long_mode','notif_card_layout_thunk','notif_card_font','notif_card_measure_font')
    missing=[n for n in names if n not in symbols]
    assert not missing,'symbols.json lacks %s'%missing
    wrap,thunk,font,measure=(symbols[n] for n in names)
    module=(FLASH+len(stock)-8,FLASH+len(image)-8)
    assert all(module[0]<=a<module[1] for a in (wrap,thunk,font,measure)),'a card symbol lies outside the module'
    # 1. the stock bytes the design was read on
    assert sha(span(stock,*STYLE))==STYLE_SHA,'stock: the label style function is not the bytes the card was designed on'
    assert sha(span(stock,*LAYOUT))==LAYOUT_SHA,'stock: the layout function is not the bytes the r6 contract was read on'
    assert H.branch32(stock,LABEL_SITE)==('bl',LONG_MODE),'stock: no BL to the long-mode setter at %#x'%LABEL_SITE
    assert (H.half(stock,LABEL_SITE-4),H.half(stock,LABEL_SITE-2),H.half(stock,LABEL_SITE+4))==(MOVS_R1_1,MOV_R0_R4,MOV_R0_R4),'stock: the long-mode call is not movs r1,#1; mov r0,r4; bl; mov r0,r4'
    assert H.half(stock,GETTER_SITE-2)==MOVS_R0_20 and H.branch32(stock,GETTER_SITE)==('bl',GETTER) and H.half(stock,GETTER_SITE+4)==MOV_R6_R0,'stock: the measuring font is not movs r0,#20; bl getter; mov r6,r0'
    assert H.branch32(stock,LAYOUT_SITE)==('bl',UPDATE_LAYOUT) and H.half(stock,LAYOUT_SITE+4)==LDR_R0_R4_8,'stock: the layout pass call is not bl; ldr r0,[r4,#8]'
    # 2. the built functions: stock bytes but the sites
    for (lo,hi),site,target,what in ((STYLE,LABEL_SITE,wrap,'label style'),(LAYOUT,LAYOUT_SITE,thunk,'layout')):
        a,b=bytearray(span(stock,lo,hi)),bytearray(span(image,lo,hi))
        a[site-lo:site-lo+4]=b[site-lo:site-lo+4]=b'\0'*4
        assert a==b,'built %s function differs from stock outside its call site'%what
        assert H.expect_branch(image,site,'bl',what+' site')==target,'the %s site does not BL to its target'%what
    # 3. the thunk
    assert H.half(image,thunk)==0xb510,'thunk: not push {r4,lr}'
    assert H.expect_branch(image,thunk+2,'bl','thunk stock call')==UPDATE_LAYOUT,'thunk: the first BL is not the layout pass'
    assert (H.half(image,thunk+6),H.half(image,thunk+8))==(MOV_R0_R4,MOV_R1_R6),'thunk: not mov r0,r4; mov r1,r6 after the stock call'
    assert H.expect_branch(image,thunk+10,'bl','thunk font call')==measure,'thunk: the second BL is not notif_card_measure_font'
    assert (H.half(image,thunk+14),H.half(image,thunk+16))==(MOV_R6_R0,0xbd10),'thunk: not mov r6,r0; pop {r4,pc}'
    # 8. the font check's getter and the text_font property
    lo,hi=GET_STYLE
    assert sha(span(stock,lo,hi))==GET_STYLE_SHA,'stock: lv_obj_get_style_prop is not the bytes its contract was read on'
    assert H.half(stock,lo+0xa)==0xb990 and H.branch32(stock,lo+0x2e)==('bl',ASSERT),'stock: the getter\'s NULL test is not cbnz r0 over __assert'
    assert (H.half(stock,lo+0x34),H.half(stock,lo+0x38))==(0x8e04,0x4321),'stock: the getter\'s selector is not part | state (+0x30)'
    assert H.branch32(stock,lo+0x3c)==('bl',GET_SELECTOR) and H.branch32(stock,lo+0x52)==('bl',GET_DEFAULT),'stock: the getter\'s lookup and default calls moved'
    assert H.half(stock,TEXT_FONT_SETTER+0xa)==0x215a and H.branch32(stock,TEXT_FONT_SETTER+0xc)==('bl',SET_LOCAL_PROP),'stock: the text_font setter does not pass 0x5a'
    getter=symbols.get('tio_lv_obj_get_style_prop',GET_STYLE[0]|1)&~1
    assert getter==GET_STYLE[0],'the link row tio_lv_obj_get_style_prop is not %#x'%GET_STYLE[0]
    on=symbols.get('notif_card_font_on')
    assert on is not None,'symbols.json lacks notif_card_font_on'
    lo,hi=extent(symbols,on)
    sites=[a for a in range(lo,hi-3,2) if H.branch32(image,a)==('bl',getter)]
    assert sites,'notif_card_font_on does not call the getter'
    for a in sites:
        before={H.half(image,b) for b in range(lo,a,2)}
        assert 0x2100 in before and 0x225a in before,'notif_card_font_on: no movs r1,#0 / movs r2,#0x5a before the getter call at %#x'%a
    # 7. r4 is the page at the layout site
    n=r4_unwritten(stock)
    print('layout site: r4 = the page from mov r4,r0 at %#x; %d instructions on its paths to %#x, none writes r4'%(PAGE_MOV,n,LAYOUT_SITE))
    # 9. the kind gate: the layout runs only for an item of kind 1
    for (lo,hi),digest,what in ((FILL,FILL_SHA,'card fill'),(LANG,LANG_SHA,'language callback')):
        assert sha(span(stock,lo,hi))==digest,'stock: the %s is not the bytes the kind gate was read on'%what
    assert all(span(stock,a,a+len(hx)//2)==bytes.fromhex(hx) for a,hx in FILL_GATE),'stock: the fill\'s kind test is not ldrb r6,[r1,#5]; cmp r6,#1; beq'
    assert H.branch16(stock,FILL_KIND1[0])==('b<c>',FILL_KIND1[1]),'stock: the fill\'s kind-1 branch does not go to %#x'%FILL_KIND1[1]
    assert writers(stock,FILL[0],FILL_GATE[0][0],1)=={'entry'},'stock: the fill\'s kind load does not read its item argument (r1)'
    assert writers(stock,FILL[0],FILL_GATE[1][0],6)=={FILL_GATE[0][0]},'stock: the fill compares something else than the item\'s +5'
    fill_call=[a for a in LAYOUT_CALLERS if FILL[0]<=a<FILL[1]][0]
    assert fill_call in reach(stock,FILL[0]),'stock: the fill does not reach its layout call'
    assert fill_call not in reach(stock,FILL[0],cut_edges=(FILL_KIND1,)),'stock: the fill reaches the layout without taking its kind-1 branch'
    assert span(stock,LANG_GATE[0],LANG_GATE[0]+8)==bytes.fromhex(LANG_GATE[1]),'stock: the language callback\'s kind test is not ldrb.w r2,[r0,#0x61]; cmp r2,#1; bne'
    assert H.branch16(stock,LANG_KIND1[0])==('b<c>',0x109d_bd46) and writers(stock,LANG[0],LANG_GATE[0]+4,2)=={LANG_GATE[0]},'stock: the language callback does not branch past its layout call on its own kind load'
    lang_call=[a for a in LAYOUT_CALLERS if LANG[0]<=a<LANG[1]][0]
    assert lang_call==LANG_KIND1[1] and lang_call in reach(stock,LANG[0]),'stock: the language callback does not reach its layout call'
    assert lang_call not in reach(stock,LANG[0],cut_edges=(LANG_KIND1,)),'stock: the language callback reaches the layout without its kind-1 test'
    # 10. the measuring font in r6 reaches the measures, and the body measure's arguments
    for use,what in R6_READS.items():
        assert writers(stock,LAYOUT[0],use,6)=={R6_SET},'stock: r6 at %s (%#x) is not only the mov r6,r0 at %#x'%(what,use,R6_SET)
        assert use not in reach(stock,LAYOUT[0],cut=(LAYOUT_SITE,)),'stock: %s (%#x) is reached without passing the layout site'%(what,use)
    assert H.branch32(stock,MEASURE_CALL)==('bl',MEASURE) and all(H.half(stock,a)==hw for a,hw in MEASURE_ARGS),'stock: the body measure is not the text size call with font r6, line space 6 and flag 0'
    assert writers(stock,LAYOUT[0],MEASURE_ARGS[1][0],3)=={MEASURE_ARGS[0][0]} and writers(stock,LAYOUT[0],MEASURE_CALL,2)=={MEASURE_ARGS[4][0]},'stock: the body measure\'s flag or font register has another writer'
    # 4. no other way in from the stock part of the image, to the two hooks or to the card font functions; check 9's
    # census of the layout's callers
    fonts={n:symbols.get(n) for n in ('notif_card_measure_font','notif_card_font','notif_card_font_guarded','tft_card16_font_new')}
    assert all(v is not None for v in fonts.values()),'symbols.json lacks %s'%' and '.join(n for n,v in fonts.items() if v is None)
    watched={wrap:'notif_card_long_mode',thunk:'notif_card_layout_thunk',**{v:n for n,v in fonts.items()}}
    found,callers=set(),set()
    for off in range(0,len(stock)-8-3,2):
        a=FLASH+off
        got=H.branch32(image,a)
        if got and got[1] in watched:found.add((a,got[1]))
        got=H.branch32(stock,a)
        if got and got[1]==LAYOUT[0]:callers.add(a)
        if off%4==0:
            w=struct.unpack_from('<I',image,off)[0]&~1
            if w in watched:found.add((a,'pointer'))
            if struct.unpack_from('<I',stock,off)[0]&~1==LAYOUT[0]:callers.add((a,'pointer'))
    want={(LABEL_SITE,wrap),(LAYOUT_SITE,thunk)}
    assert found==want,'other ways into the card hooks or the card font functions: %s'%sorted('%#x'%f[0] for f in found-want)
    assert callers==set(LAYOUT_CALLERS),'stock: the layout\'s callers are not the fill and the language callback: %s'%places(callers^set(LAYOUT_CALLERS))
    print('kind gate: the layout %#x is called only by %s; the fill reaches its call only through its kind-1 branch at %#x, '
          'the language callback only through its kind-1 test at %#x'%(LAYOUT[0],' and '.join('%#x (%s)'%kv for kv in sorted(LAYOUT_CALLERS.items())),
                                                                       FILL_KIND1[0],LANG_KIND1[0]))
    # 5. the card font's constructor: only notif_card_font calls it, and only the card hooks call notif_card_font
    if mapping is not None:
        (text_lo,text_hi),(ro_lo,ro_hi),runs=mapping
        ctor=symbols.get('tft_card16_font_new')
        assert ctor is not None and text_lo<=ctor<text_hi,'symbols.json lacks tft_card16_font_new in the module text'
        guarded,rows=symbols.get('notif_card_font_guarded'),symbols.get('rows_font')
        assert guarded is not None and rows is not None,'symbols.json lacks notif_card_font_guarded or the music page rows_font'
        inside={ctor:[extent(symbols,font)],font:[extent(symbols,measure),extent(symbols,guarded)],measure:[extent(symbols,thunk)],
                guarded:[extent(symbols,rows)]}
        calls={ctor:[],font:[],measure:[],guarded:[]}
        for lo,hi,kind in runs:
            if kind!='t':continue
            for a in range(lo,hi-3,2):
                got=H.branch32(image,a)
                if got and got[1] in calls:calls[got[1]].append(a)
        for target,sites in calls.items():
            assert sites,'no branch to %#x in the module'%target
            bad=[a for a in sites if not any(lo<=a<hi for lo,hi in inside[target])]
            assert not bad,'branches to %#x from outside its callers: %s'%(target,['%#x'%a for a in bad])
        for lo,hi in ((text_lo,text_hi),(ro_lo,ro_hi)):
            for a in range(lo+(-lo%4),hi-3,4):
                w=struct.unpack_from('<I',image,a-FLASH)[0]&~1
                assert w not in (ctor,font,measure,guarded),'a module word at %#x points at %#x'%(a,w)
        # the label site's wrapper reaches no font code: one 32-bit branch, to the stock long-mode setter
        lo,hi=extent(symbols,wrap)
        branches=[(a,H.branch32(image,a)) for a in range(lo,hi-3,2) if H.branch32(image,a)]
        assert [b for a,b in branches]==[('b.w',LONG_MODE)] or [b for a,b in branches]==[('bl',LONG_MODE)],'notif_card_long_mode: branches %s, not the stock long-mode call alone'%branches
        print('card font constructor %#x: called from notif_card_font only (%s); notif_card_font from notif_card_measure_font and '
              'notif_card_font_guarded only (%s); notif_card_measure_font from the thunk only (%s); notif_card_font_guarded from the music '
              'page rows_font only (%s); notif_card_long_mode reaches only the stock long-mode setter'%(
            ctor,', '.join('%#x'%a for a in calls[ctor]),', '.join('%#x'%a for a in calls[font]),', '.join('%#x'%a for a in calls[measure]),
            ', '.join('%#x'%a for a in calls[guarded])))
    # 6. the font notices are in the linked image (OFL condition 2): turbo-px16's tft_uni16_notice, the bytes of
    # LICENSES/unifont-OFL.txt (name, copyright notice, whole license text), and Fusion's TFT_NOTICE, each once,
    # NUL-terminated, in the module part of the image
    for what,text in (('turbo-px16 notice (LICENSES/unifont-OFL.txt)',(FW/'src/font-v1/LICENSES/unifont-OFL.txt').read_bytes()),
                      ('Fusion TFT_NOTICE (tools/font_tables.py notice())',FT.notice().encode('ascii'))):
        n=image.count(text+b'\0')
        assert n==1,'the %s is in the linked AP image %d times, not once'%(what,n)
        at=FLASH+image.find(text+b'\0')
        assert module[0]<=at<module[1],'the %s lies outside the module part of the image (%#x)'%(what,at)
        if mapping is not None:
            assert ro_lo<=at<ro_hi,'the %s is not in the module read-only data (%#x)'%(what,at)
        print('%s: %d bytes at %#x'%(what,len(text),at))
    return wrap,thunk,measure
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--zip',type=Path,required=True);parser.add_argument('--stock',type=Path,required=True)
    source=parser.add_mutually_exclusive_group()
    source.add_argument('--llvm-bin',type=Path);source.add_argument('--built',type=Path,help='a plain build of the tree already made (one StrixOS-*.zip and symbols.json)')
    args=parser.parse_args()
    if args.built:symbols,runs=H.built_symbols(args.zip.resolve(),args.built.resolve())
    else:symbols,runs=H.build_symbols(args.zip.resolve(),args.stock.resolve(),args.llvm_bin.resolve() if args.llvm_bin else None)
    wrap,thunk,measure=check(args.zip,args.stock,symbols,runs)
    print('PASS notif card image (stock 1.0.7.22): label style BL %#x -> notif_card_long_mode %#x (the stock call alone); layout BL %#x -> '
          'notif_card_layout_thunk %#x (stock call, then r6 = notif_card_measure_font %#x (page r4, stock r6), r4 the page '
          'on every path); both functions are stock outside their sites and match the pinned stock bytes; nothing else in '
          'the stock part reaches either target or the four card font functions; the layout runs only for a kind-1 item '
          '(the fill and the language callback, each behind its kind-1 test), and the thunk\'s r6 is the font of the body '
          'measure (line space 6, flag 0) and both header measures; the card font\'s constructor is reached only through '
          'notif_card_font, and that only from the layout site\'s notif_card_measure_font and from the music page\'s '
          'rows_font (through notif_card_font_guarded), by the module\'s 32-bit branches, with no aligned word pointing '
          'at any of them; both font notices are in the image'%(LABEL_SITE,wrap,LAYOUT_SITE,thunk,measure))
    return 0
if __name__=='__main__':sys.exit(main())
