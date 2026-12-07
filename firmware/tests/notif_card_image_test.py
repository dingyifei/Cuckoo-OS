"""TMG23: the notification card's call site as built, read from the AP image of a firmware ZIP.

The card draws at 24 px through one retargeted stock call (src/notif-v1/notif_card.c):
  'Call site notif_label_font'  the card label style function's long-mode call (stock 1.0.6.11 0x108c_2258).

The wrapper relies on the style function as read on its stock bytes (r0 and r1 set again after the call), so this test
pins the SHA-256 of the whole stock function (its code and its literal pool) and fails on any other base or byte.

Symbols come from a plain build of the tree that must be the given ZIP byte for byte, as in battery_hook_image_test.py
(--built DIR uses a build already made; otherwise the tree is built once in the toolchain container, or with
--llvm-bin on the host).

Checks:
  1. stock: the label style function has its pinned SHA-256; the long-mode BL goes to the long-mode setter with
     movs r1,#1; mov r0,r4 before it and mov r0,r4 after it;
  2. built: the function is the stock bytes except the 4 bytes of the site, a BL to notif_card_long_mode;
  3. built: in the stock part of the image no other BL, BLX, B.W or B<c>.W reaches notif_card_long_mode, and no aligned
     word holds a pointer to it.
No pins of the tree are checked and nothing touches a device.

  python3 -I firmware/tests/notif_card_image_test.py --zip <firmware ZIP> --stock <stock 1.0.6.11 ZIP> [--llvm-bin DIR | --built DIR]
"""
from pathlib import Path
import argparse,hashlib,importlib.util,struct,sys
FW=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('notif_hook_image',FW/'tests/battery_hook_image_test.py')
H=importlib.util.module_from_spec(spec);spec.loader.exec_module(H)
FLASH=H.FLASH
STYLE=(0x108c_2204,0x108c_2270)    # the card label style function and its literal pool (stock 1.0.6.11)
STYLE_SHA='616a61d08021d384003be8120aa174e76485605fd6c1c90b83d8ab95687c73b3'
LABEL_SITE=0x108c_2258             # its long-mode call
LONG_MODE=0x104e_64f8              # lv_label_set_long_mode
MOVS_R1_1,MOV_R0_R4=0x2101,0x4620

def sha(b):return hashlib.sha256(b).hexdigest()
def span(image,lo,hi):return image[lo-FLASH:hi-FLASH]
def check(tree_zip,stock_zip,symbols):
    image,stock=H.ap(tree_zip),H.ap(stock_zip)
    names=('notif_card_long_mode','notif_card_font')
    missing=[n for n in names if n not in symbols]
    assert not missing,'symbols.json lacks %s'%missing
    wrap,font=(symbols[n] for n in names)
    module=(FLASH+len(stock)-8,FLASH+len(image)-8)
    assert all(module[0]<=a<module[1] for a in (wrap,font)),'a card symbol lies outside the module'
    # 1. the stock bytes the design was read on
    assert sha(span(stock,*STYLE))==STYLE_SHA,'stock: the label style function is not the bytes the card was designed on'
    assert H.branch32(stock,LABEL_SITE)==('bl',LONG_MODE),'stock: no BL to the long-mode setter at %#x'%LABEL_SITE
    assert (H.half(stock,LABEL_SITE-4),H.half(stock,LABEL_SITE-2),H.half(stock,LABEL_SITE+4))==(MOVS_R1_1,MOV_R0_R4,MOV_R0_R4),'stock: the long-mode call is not movs r1,#1; mov r0,r4; bl; mov r0,r4'
    # 2. the built function: stock bytes but the site
    for (lo,hi),site,target,what in ((STYLE,LABEL_SITE,wrap,'label style'),):
        a,b=bytearray(span(stock,lo,hi)),bytearray(span(image,lo,hi))
        a[site-lo:site-lo+4]=b[site-lo:site-lo+4]=b'\0'*4
        assert a==b,'built %s function differs from stock outside its call site'%what
        assert H.expect_branch(image,site,'bl',what+' site')==target,'the %s site does not BL to its target'%what
    # 3. no other way in from the stock part of the image
    watched={wrap:'notif_card_long_mode'}
    found=set()
    for off in range(0,len(stock)-8-3,2):
        a=FLASH+off
        got=H.branch32(image,a)
        if got and got[1] in watched:found.add((a,got[1]))
        if off%4==0 and struct.unpack_from('<I',image,off)[0]&~1 in watched:found.add((a,'pointer'))
    want={(LABEL_SITE,wrap)}
    assert found==want,'other ways into the card hooks: %s'%sorted('%#x'%f[0] for f in found-want)
    return wrap,font
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--zip',type=Path,required=True);parser.add_argument('--stock',type=Path,required=True)
    source=parser.add_mutually_exclusive_group()
    source.add_argument('--llvm-bin',type=Path);source.add_argument('--built',type=Path,help='a plain build of the tree already made (one StrixOS-*.zip and symbols.json)')
    args=parser.parse_args()
    if args.built:symbols,_=H.built_symbols(args.zip.resolve(),args.built.resolve())
    else:symbols,_=H.build_symbols(args.zip.resolve(),args.stock.resolve(),args.llvm_bin.resolve() if args.llvm_bin else None)
    wrap,font=check(args.zip,args.stock,symbols)
    print('PASS notif card image: label style BL %#x -> notif_card_long_mode %#x (notif_card_font %#x); the function is '
          'stock outside its site and matches the pinned stock bytes; nothing else in the stock part reaches the '
          'target'%(LABEL_SITE,wrap,font))
    return 0
if __name__=='__main__':sys.exit(main())
