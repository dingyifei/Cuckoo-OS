"""TMG23: the notification card's two call sites as built, read from the AP image of a firmware ZIP.

The card draws and measures with its 16 px font through two retargeted stock calls (src/notif-v1/notif_card.c):
  'Call site notif_label_font'  the card label style function's long-mode call (stock 1.0.6.11 0x108c_2258);
  'Call site notif_layout_font' the card layout's layout pass on its page root (0x108c_37c4), whose thunk sets the
                                layout's measuring font in the caller's r6 from notif_card_measure_font(page = r4, r6).
Since tmg23n(9) (the card under the board guard, decomp dirty/emu/tmg23-notif/paging CARD-GUARD.md) the label site is the
stock long-mode call alone, and the font is chosen and set only at the layout site, from one read of the guard.

The thunk's register contract was read on the stock bytes of the layout function (decomp dirty/emu/tmg23-notif
static/dis and build/BUILD.md): r6 is written once by mov r6,r0 right after the 20 px getter, nothing reads it before
the site, every path to its first read (mov r10,r6) passes the site once, and the caller reloads r0 after the site and
writes r1 to r3 before reading them; r4 holds the page there (mov r4,r0 in its third instruction, and no instruction on
any path from it to the site writes r4). That reading holds for these exact bytes only, so this test pins the SHA-256 of the
whole stock layout function (its code and its literal pool) and of the label style function, and fails on any other
base or any other byte.

Symbols come from a plain build of the tree that must be the given ZIP byte for byte, as in battery_hook_image_test.py
(--built DIR uses a build already made; otherwise the tree is built once in the toolchain container, or with
--llvm-bin on the host).

Checks:
  1. stock: the label style function and the layout function have their pinned SHA-256; the long-mode BL goes to the
     long-mode setter with movs r1,#1; mov r0,r4 before it and mov r0,r4 after it; the layout's 20 px getter BL is
     followed by mov r6,r0, the layout-pass BL goes to the layout pass and is followed by ldr r0,[r4,#8];
  2. built: both functions are the stock bytes except the 4 bytes of each site; the sites are BLs to
     notif_card_long_mode and notif_card_layout_thunk;
  3. built: the thunk is push {r4,lr}; BL the layout pass; mov r0,r4; mov r1,r6; BL notif_card_measure_font; mov r6,r0;
     pop {r4,pc};
  4. built: in the stock part of the image no other BL, BLX, B.W or B<c>.W reaches the two targets, and no aligned word
     holds a pointer to them;
  5. built (TMG23, the card's 16 px font is made at the first card, never at boot, and since tmg23n(9) only after G read
     true): in the module's code, every 32-bit branch to the font constructor tft_card16_font_new lies inside
     notif_card_font, every one to notif_card_font inside notif_card_measure_font or (TMG24) notif_card_font_guarded,
     every one to notif_card_measure_font inside the thunk, and every one to notif_card_font_guarded inside the music
     page's rows_font (music_service.c, after the page's labels exist); no aligned word of the module's code or
     read-only data holds a pointer to any of them. With check 4, the constructor runs only under the layout site. notif_card_long_mode reaches no font
     code: its only 32-bit branch is the one to the stock long-mode setter.
  6. built (the font licenses, OFL condition 2): the linked AP image holds turbo-px16's notice tft_uni16_notice (the bytes
     of src/font-v1/LICENSES/unifont-OFL.txt: the font's name, the copyright notice and the whole license text) and
     Fusion's TFT_NOTICE (tools/font_tables.py notice()), each exactly once, NUL-terminated, in the module's read-only data.
  7. stock (tmg23n(9)): r4 is the page at the layout site: mov r4,r0 at 0x108c_3690, and no instruction on the paths
     from there to the site (the linear run and the three out-of-line blocks that rejoin it) writes r4; read by a small
     Thumb-2 classifier that refuses any encoding it does not know (the bytes are pinned by check 1).
  8. stock and built (tmg23n(9), the font check's getter, a normal link.ld row): lv_obj_get_style_prop (0x1056_bcf8, its
     code and literal pool) has its pinned SHA-256, with the NULL test (cbnz r0 over the __assert call), the selector
     part | state (ldrh r4,[r0,#0x30]; orrs r1,r4), the style lookup call and the default-value call; the text_font
     setter (menu_text_font, 0x1056_d0fc) passes movs r1,#0x5a to lv_obj_set_local_style_prop (0x1056_c88c); and in the
     built notif_card_font_on every BL to the getter has movs r1,#0 and movs r2,#0x5a before it in the function.
No pins of the tree are checked and nothing touches a device.

  python3 -I firmware/tests/notif_card_image_test.py --zip <firmware ZIP> --stock <stock 1.0.6.11 ZIP> [--llvm-bin DIR | --built DIR]
"""
from pathlib import Path
import argparse,hashlib,importlib.util,struct,sys
FW=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('notif_hook_image',FW/'tests/battery_hook_image_test.py')
H=importlib.util.module_from_spec(spec);spec.loader.exec_module(H)
sys.path.insert(0,str(FW/'tools'))
import font_tables as FT  # noqa: E402  (its notice(), Fusion's in-image notice text)
FLASH=H.FLASH
STYLE=(0x108c_2204,0x108c_2270)    # the card label style function and its literal pool (stock 1.0.6.11)
STYLE_SHA='616a61d08021d384003be8120aa174e76485605fd6c1c90b83d8ab95687c73b3'
LABEL_SITE=0x108c_2258             # its long-mode call
LONG_MODE=0x104e_64f8              # lv_label_set_long_mode
LAYOUT=(0x108c_3688,0x108c_3c6c)   # the card layout function and its literal pool
LAYOUT_SHA='a4990fd363e6f33b5544a59005b61106ef4df483f58aeced188c99d413f86986'
GETTER_SITE=0x108c_375e            # the layout's 20 px getter call (its measuring font)
GETTER=0x106f_ab88
LAYOUT_SITE=0x108c_37c4            # the layout's layout-pass call on its page root
UPDATE_LAYOUT=0x1056_a2dc
MOVS_R1_1,MOV_R0_R4,MOVS_R0_20,MOV_R6_R0,LDR_R0_R4_8=0x2101,0x4620,0x2014,0x4606,0x68a0
MOV_R4_R0,MOV_R1_R6=0x4604,0x4631
PAGE_MOV=0x108c_3690               # mov r4,r0: the page in r4 from here
# the paths from PAGE_MOV to the layout site: the linear run and the out-of-line blocks it branches to that come back
# (to 0x108c_373c, 0x108c_375c and 0x108c_37aa); the early exit at 0x108c_3bd2 returns and never reaches the site
GET_STYLE=(0x1056_bcf8,0x1056_bd68)  # lv_obj_get_style_prop and its literal pool
GET_STYLE_SHA='7b74dbd419e362c55742fcf25d44fd4cd337df822134ca89624a796a51cbe87e'
GET_SELECTOR,GET_DEFAULT,ASSERT=0x1056_ba0c,0x1057_9b28,0x104b_351c
TEXT_FONT_SETTER,SET_LOCAL_PROP=0x1056_d0fc,0x1056_c88c
R4_PATHS=((0x108c_3692,LAYOUT_SITE),(0x108c_3bda,0x108c_3bde),(0x108c_3bde,0x108c_3be8),(0x108c_3be8,0x108c_3bf6))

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

def sha(b):return hashlib.sha256(b).hexdigest()
def span(image,lo,hi):return image[lo-FLASH:hi-FLASH]
def extent(symbols,addr):
    """[addr, the next symbol's address): a function's bytes as far as the symbol table tells."""
    return addr,min(v for v in symbols.values() if v>addr)
def check(tree_zip,stock_zip,symbols,mapping=None):
    image,stock=H.ap(tree_zip),H.ap(stock_zip)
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
    # 4. no other way in from the stock part of the image
    watched={wrap:'notif_card_long_mode',thunk:'notif_card_layout_thunk'}
    found=set()
    for off in range(0,len(stock)-8-3,2):
        a=FLASH+off
        got=H.branch32(image,a)
        if got and got[1] in watched:found.add((a,got[1]))
        if off%4==0 and struct.unpack_from('<I',image,off)[0]&~1 in watched:found.add((a,'pointer'))
    want={(LABEL_SITE,wrap),(LAYOUT_SITE,thunk)}
    assert found==want,'other ways into the card hooks: %s'%sorted('%#x'%f[0] for f in found-want)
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
    print('PASS notif card image: label style BL %#x -> notif_card_long_mode %#x (the stock call alone); layout BL %#x -> '
          'notif_card_layout_thunk %#x (stock call, then r6 = notif_card_measure_font %#x (page r4, stock r6), r4 the page '
          'on every path); both functions are stock outside their sites and match the pinned stock bytes; nothing else in '
          'the stock part reaches either target; the card font is made only under the layout site; both font notices are '
          'in the image'%(LABEL_SITE,wrap,LAYOUT_SITE,thunk,measure))
    return 0
if __name__=='__main__':sys.exit(main())
