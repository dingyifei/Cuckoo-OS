"""TMG23: the notification card's two call sites as built, read from the AP image of a firmware ZIP.

The card draws and measures with its 16 px font through two retargeted stock calls (src/notif-v1/notif_card.c):
  'Call site notif_label_font'  the card label style function's long-mode call (stock 1.0.6.11 0x108c_2258);
  'Call site notif_layout_font' the card layout's layout pass on its page root (0x108c_37c4), whose thunk sets the
                                layout's measuring font in the caller's r6.

The thunk's register contract was read on the stock bytes of the layout function (decomp dirty/emu/tmg23-notif
static/dis and build/BUILD.md): r6 is written once by mov r6,r0 right after the 20 px getter, nothing reads it before
the site, every path to its first read (mov r10,r6) passes the site once, and the caller reloads r0 after the site and
writes r1 to r3 before reading them. That reading holds for these exact bytes only, so this test pins the SHA-256 of the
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
  3. built: the thunk is push {r4,lr}; BL the layout pass; mov r4,r0; BL notif_card_font; cbz r0 over the next
     instruction; mov r6,r0; mov r0,r4; pop {r4,pc};
  4. built: in the stock part of the image no other BL, BLX, B.W or B<c>.W reaches the two targets, and no aligned word
     holds a pointer to them;
  5. built (TMG23, the card's 16 px font is made at the first card, never at boot): in the module's code, every 32-bit
     branch to the font constructor tft_card16_font_new lies inside notif_card_font, and every one to notif_card_font
     inside notif_card_long_mode or the thunk; no aligned word of the module's code or read-only data holds a pointer
     to either. With check 4, the constructor runs only under the two card sites.
  6. built (the font licenses, OFL condition 2): the linked AP image holds turbo-px16's notice tft_uni16_notice (the bytes
     of src/font-v1/LICENSES/unifont-OFL.txt: the font's name, the copyright notice and the whole license text) and
     Fusion's TFT_NOTICE (tools/font_tables.py notice()), each exactly once, NUL-terminated, in the module's read-only data.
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

def sha(b):return hashlib.sha256(b).hexdigest()
def span(image,lo,hi):return image[lo-FLASH:hi-FLASH]
def extent(symbols,addr):
    """[addr, the next symbol's address): a function's bytes as far as the symbol table tells."""
    return addr,min(v for v in symbols.values() if v>addr)
def check(tree_zip,stock_zip,symbols,mapping=None):
    image,stock=H.ap(tree_zip),H.ap(stock_zip)
    names=('notif_card_long_mode','notif_card_layout_thunk','notif_card_font')
    missing=[n for n in names if n not in symbols]
    assert not missing,'symbols.json lacks %s'%missing
    wrap,thunk,font=(symbols[n] for n in names)
    module=(FLASH+len(stock)-8,FLASH+len(image)-8)
    assert all(module[0]<=a<module[1] for a in (wrap,thunk,font)),'a card symbol lies outside the module'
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
    seq=[H.half(image,thunk)]
    assert seq[0]==0xb510,'thunk: not push {r4,lr}'
    assert H.expect_branch(image,thunk+2,'bl','thunk stock call')==UPDATE_LAYOUT,'thunk: the first BL is not the layout pass'
    assert H.half(image,thunk+6)==0x4604,'thunk: not mov r4,r0 after the stock call'
    assert H.expect_branch(image,thunk+8,'bl','thunk font call')==font,'thunk: the second BL is not notif_card_font'
    assert H.branch16(image,thunk+12)==('cbz',thunk+16) and H.half(image,thunk+12)&0x7==0 and not H.half(image,thunk+12)&0x800,'thunk: not cbz r0 over the next instruction'
    assert (H.half(image,thunk+14),H.half(image,thunk+16),H.half(image,thunk+18))==(MOV_R6_R0,MOV_R0_R4,0xbd10),'thunk: not mov r6,r0; mov r0,r4; pop {r4,pc}'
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
        inside={ctor:[extent(symbols,font)],font:[extent(symbols,wrap),extent(symbols,thunk)]}
        calls={ctor:[],font:[]}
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
                assert w not in (ctor,font),'a module word at %#x points at %#x'%(a,w)
        print('card font constructor %#x: called from notif_card_font only (%s); notif_card_font called from the two hooks only (%s)'%(
            ctor,', '.join('%#x'%a for a in calls[ctor]),', '.join('%#x'%a for a in calls[font])))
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
    return wrap,thunk,font
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--zip',type=Path,required=True);parser.add_argument('--stock',type=Path,required=True)
    source=parser.add_mutually_exclusive_group()
    source.add_argument('--llvm-bin',type=Path);source.add_argument('--built',type=Path,help='a plain build of the tree already made (one StrixOS-*.zip and symbols.json)')
    args=parser.parse_args()
    if args.built:symbols,runs=H.built_symbols(args.zip.resolve(),args.built.resolve())
    else:symbols,runs=H.build_symbols(args.zip.resolve(),args.stock.resolve(),args.llvm_bin.resolve() if args.llvm_bin else None)
    wrap,thunk,font=check(args.zip,args.stock,symbols,runs)
    print('PASS notif card image: label style BL %#x -> notif_card_long_mode %#x; layout BL %#x -> notif_card_layout_thunk %#x '
          '(stock call, then r6 = notif_card_font %#x when not NULL); both functions are stock outside their sites and '
          'match the pinned stock bytes; nothing else in the stock part reaches either target; the card font is made only '
          'under them; both font notices are in the image'%(LABEL_SITE,wrap,LAYOUT_SITE,thunk,font))
    return 0
if __name__=='__main__':sys.exit(main())
