"""TMG23: the notification card's geometry sites as built, read from the AP image of a firmware ZIP.

The card takes the owner's geometry (square corners, padding 4, a 532 px card, title and body without the indent, the card
6 px higher) through two retargeted calls in the card's align step (src/notif-v1/notif_geom.c):
  'Call site notif_geometry'  the align step's layout pass on the card (stock 1.0.6.11 0x108c_3494), whose thunk passes the
                              step's page (r4) to notif_card_geometry, which makes the stock call and then sets the geometry;
  'Call site notif_lift'      the align step's lv_obj_align (card, TOP_MID, 0, 8) (0x108c_34a8), whose thunk asks
                              notif_card_lift_y for the y (2 when the geometry applies) and makes the stock call.

What the module reads was read on stock bytes (decomp dirty/emu/tmg23-notif geometry/GEOMETRY.md, static/STATIC.md, and
u16/build/BUILD16.md): the align step keeps the page in r4 from its third instruction on and reloads r0 from [r4,#0x48]
and sets r1 to r3 after each site; the layout writes the container height, the label and reply bar visibility and the
panel width on every pass and calls the align step at its end; show_item and the fill run the layout before the align
step; the show handler copies the item to the page (+0x60, +0x61) on every path to show_item; the suggestion predicate is
item +4 != 0 and +5 == 2; the language callback re-runs the layout only for +0x60 != 0 and +0x61 == 1. Those readings hold
for these exact bytes only, so this test pins the SHA-256 of each of those stock functions and fails on any other base or
any other byte.

Symbols come from a plain build of the tree that must be the given ZIP byte for byte, as in battery_hook_image_test.py
(--built DIR uses a build already made; otherwise the tree is built once in the toolchain container, or with --llvm-bin
on the host).

Checks:
  1. stock: the seven functions have their pinned SHA-256; the align step's mov r4,r0, its layout-pass BL followed by
     ldrb.w r3,[r4,#0x61], and its movs r3,#8; movs r2,#0; movs r1,#2; ldr r0,[r4,#0x48]; BL lv_obj_align; movs r2,#9;
  2. built: the align step is the stock bytes except the 4 bytes of each site; the sites are BLs to
     notif_card_geometry_thunk and notif_card_lift_thunk; the other pinned functions but the layout (which holds
     'Call site notif_layout_font', checked by notif_card_image_test.py) are the stock bytes;
  3. built: the geometry thunk is mov r1,r4; b.w notif_card_geometry. The lift thunk is push {r0,r1,r2,lr}; mov r0,r4;
     mov r1,r3; bl notif_card_lift_y; mov r3,r0; pop.w {r0,r1,r2,lr}; b.w lv_obj_align (the stock callee);
  4. built: in the stock part of the image no other BL, BLX, B.W or B<c>.W reaches the two thunks, and no aligned word
     holds a pointer to them; in the module, every 32-bit branch to notif_card_geometry or notif_card_lift_y lies in its
     thunk, and no aligned module word points at either;
  5. pitch 18 (the body's text line space 0, and 6 back on a card that keeps stock): stock: the card build and the label
     style function have their pinned SHA-256, the card build gives the body line space 6 (movs r2,#0; movs r1,#6;
     ldr.w r0,[r4,#0x1fc]; BL lv_obj_set_style_text_line_space) and the label style function 0, and the stock image's
     32-bit branches to that setter (every halfword decoded) are exactly the 17 listed, so in the notification page no
     other code sets the body's line space (indirect calls and style objects are not covered); built: the card build is
     the stock bytes, and notif_card_geometry holds exactly two calls of the setter, BL or a B.W tail call (0 on a
     geometry card, 6 back on a stock one);
  6. stepped intensity (the app name at lens-mid 0x007700 and the icon at opa 0x77 on a geometry card, stock's lens-full
     and opa 255 back on a stock one): stock: the label style function (pinned in 5) gives its label text colour lens-full
     (movs r5,#0; mov.w r3,#0xff00; strb r5,[r7,#6]; strh r3,[r7,#4]; mov r2,r5; mov r0,r4; ldr r1,[r7,#4]; BL
     lv_obj_set_style_text_color: the colour bytes 00 ff 00, blue green red); the card build (pinned in 5) calls it right
     after storing each of the four labels (str.w r0,[r4,#0x1f8 / 0x1ec / 0x1f0 / 0x1fc]) and makes the icon with
     lv_image_create, stored at +0x1e8; in the card code [0x108c_1b7c, 0x108c_7400) (static/STATIC.md's range) the 32-bit
     branches to lv_obj_set_style_text_color are exactly the 10 listed and to lv_obj_set_style_opa exactly the 5 listed,
     each read on its bytes (CENSUS below): only the label style function writes a card label's colour, and nothing
     writes the icon's opa (indirect calls and style objects are not covered); built: the same branches in the card code
     (no new one), and notif_card_geometry holds exactly one call of each setter, BL or a B.W tail call.
No pins of the tree are checked and nothing touches a device.

  python3 -I firmware/tests/notif_geom_image_test.py --zip <firmware ZIP> --stock <stock 1.0.6.11 ZIP> [--llvm-bin DIR | --built DIR]
"""
from pathlib import Path
import argparse,hashlib,importlib.util,struct,sys
FW=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('notif_geom_hook_image',FW/'tests/battery_hook_image_test.py')
H=importlib.util.module_from_spec(spec);spec.loader.exec_module(H)
FLASH=H.FLASH
PINNED={   # stock 1.0.6.11 functions the geometry was read on: (start, end) -> SHA-256 of their bytes (code and pool)
    'align step':((0x108c_3488,0x108c_34c8),'672fa458982f6e7a8d33ea7f1c0ed6995f682a02ca36f16f1fb7472c2fc4631a'),
    'card layout':((0x108c_3688,0x108c_3c6c),'a4990fd363e6f33b5544a59005b61106ef4df483f58aeced188c99d413f86986'),
    'language callback':((0x108c_3c6c,0x108c_3c9c),'7e154a5f73ac35f769fd350af602fbdfe8af94931ba09b08c4d6b1720ccf17f2'),
    'card fill':((0x108c_3c9c,0x108c_3db0),'21e231806e663375e7bb78458a1b13277f0f505daf24a143b0d8abba426511c3'),
    'show_item':((0x108c_3db0,0x108c_3e30),'b985763818dc6ead434cdd3e248e16271beac7861833575e7509025a9e73d579'),
    'show handler':((0x108c_5df0,0x108c_6740),'a2dd35e42308810458d4b66bbc77bf90e4080fdb5eedf93daf78a2a44a210698'),
    'suggestion predicate':((0x108c_697a,0x108c_698e),'4fd86a9e3f64c4c5de187a3d9adb4c9343cfcc16e18a40e07a75a4d72bf47d01'),
}
ALIGN=PINNED['align step'][0]
GEOM_SITE=0x108c_3494      # bl lv_obj_update_layout (card)
LIFT_SITE=0x108c_34a8      # bl lv_obj_align (card, TOP_MID, 0, 8)
UPDATE_LAYOUT=0x1056_a2dc
OBJ_ALIGN=0x1056_93f0
MOV_R4_R0,MOV_R1_R4,MOV_R0_R4,MOV_R1_R3,MOV_R3_R0=0x4604,0x4621,0x4620,0x4619,0x4603
PUSH_R0_R2_LR,POP_W=0xb507,(0xe8bd,0x4007)
LINE_SPACE=0x1056_d128     # lv_obj_set_style_text_line_space (obj, value, selector)
PITCH_PINNED={   # pitch 18: the two stock functions that set the card labels' line space
    'card build':((0x108c_27a4,0x108c_28d4),'be19344a9cbe3c1705fa824ad0edfdcaa7c8f8496a542fef636aa88d4449e5e6'),
    'label style':((0x108c_2204,0x108c_2270),'616a61d08021d384003be8120aa174e76485605fd6c1c90b83d8ab95687c73b3'),
}
BODY_LS_CALL=0x108c_28ba   # movs r2,#0; movs r1,#6; ldr.w r0,[r4,#0x1fc]; bl lv_obj_set_style_text_line_space
LABEL_LS_CALL=0x108c_224a  # movs r2,r5 (0); mov r1,r5 (0); mov r0,r4; bl lv_obj_set_style_text_line_space
LS_CALLERS={0x106b_66fa,0x106d_087e,0x106d_1462,0x106d_3158,0x1076_fbda,0x108c_1bcc,0x108c_2250,0x108c_28c2,0x108e_3a70,
            0x108e_5898,0x108e_591c,0x108e_aadc,0x108f_05c4,0x108f_06b4,0x108f_08be,0x108f_9b42,0x108f_fa14}

TEXT_COLOR=0x1056_d0c6     # lv_obj_set_style_text_color (obj, colour, selector): link.ld native_text_color
OBJ_OPA=0x1056_d180        # lv_obj_set_style_opa (obj, opa, selector), style property 0x5f: link.ld menu_opa
LABEL_STYLE=0x108c_2204    # the card's label style function (PITCH_PINNED 'label style')
LABEL_COLOR_CALL=0x108c_2222   # movs r5,#0; mov.w r3,#0xff00; strb r5,[r7,#6]; strh r3,[r7,#4]; mov r2,r5; mov r0,r4; ldr r1,[r7,#4]
LABEL_COLOR_BYTES='00254ff47f43bd71bb802a4620467968'
LABEL_STYLE_CALLS={0x108c_2834:0x1f8,0x108c_2844:0x1ec,0x108c_2854:0x1f0,0x108c_28b6:0x1fc}   # app name, title, subtitle, body
ICON_CREATE,IMAGE_CREATE,ICON_FIELD=0x108c_27ec,0x1057_a180,0x1e8   # bl lv_image_create (panel); str.w r0,[r4,#0x1e8] at +8
CARD_CODE=(0x108c_1b7c,0x108c_7400)
CENSUS={   # every 32-bit branch in the card code to the two setters, and the object it passes (read on the bytes)
    TEXT_COLOR:{0x108c_1bb8:'FUN_108c1b7c: the label it has just made',
                0x108c_2232:'the label style function: its label (the card build passes the four labels, once per page)',
                0x108c_2a24:'FUN_108c296c (reply bar): [r5,#0x14]',0x108c_2d20:'FUN_108c2bcc: r9, its own object',
                0x108c_6938:'FUN_108c68e2: r9, its own object',0x108c_6a8e:'FUN_108c69a8: [r4,#0xc] of its widget',
                0x108c_6b4c:'FUN_108c69a8: [r4,#0x10]',0x108c_6c2e:'FUN_108c69a8: [r4,#0x18]',
                0x108c_6d5a:'FUN_108c69a8: [r4,#0x30]',0x108c_6e5a:'FUN_108c69a8: [r4,#0x4c]'},
    OBJ_OPA:{0x108c_2312:'gap_108c2304, the fade callback: its animation var, the card (+0x48; FUN_108c5034 at 0x108c_511e)',
             0x108c_2574:'FUN_108c2568 (opa 255): called on [r4,#0x14], [r4,#0x28] and r5 of its callers',
             0x108c_259a:'FUN_108c258e (opa 255): called on the card (+0x48) and r5 of FUN_108c46b0',
             0x108c_6924:'FUN_108c68e2: r6, its own object',0x108c_6aaa:'FUN_108c69a8: [r4,#0xc] of its widget'},
}

def sha(b):return hashlib.sha256(b).hexdigest()
def span(image,lo,hi):return image[lo-FLASH:hi-FLASH]
def extent(symbols,addr):
    """[addr, the next symbol's address): a function's bytes as far as the symbol table tells."""
    return addr,min(v for v in symbols.values() if v>addr)
def check(tree_zip,stock_zip,symbols,mapping=None):
    image,stock=H.ap(tree_zip),H.ap(stock_zip)
    names=('notif_card_geometry_thunk','notif_card_lift_thunk','notif_card_geometry','notif_card_lift_y')
    missing=[n for n in names if n not in symbols]
    assert not missing,'symbols.json lacks %s'%missing
    gthunk,lthunk,geom,lift=(symbols[n] for n in names)
    module=(FLASH+len(stock)-8,FLASH+len(image)-8)
    assert all(module[0]<=a<module[1] for a in (gthunk,lthunk,geom,lift)),'a geometry symbol lies outside the module'
    # 1. the stock bytes the geometry was read on
    for what,((lo,hi),digest) in PINNED.items():
        assert sha(span(stock,lo,hi))==digest,'stock: the %s is not the bytes the geometry was read on'%what
    assert H.half(stock,ALIGN[0]+4)==MOV_R4_R0,'stock: the align step does not keep the page in r4'
    assert H.branch32(stock,GEOM_SITE)==('bl',UPDATE_LAYOUT),'stock: no BL to the layout pass at %#x'%GEOM_SITE
    assert span(stock,GEOM_SITE+4,GEOM_SITE+8)==bytes.fromhex('94f86130'),'stock: the layout pass is not followed by ldrb.w r3,[r4,#0x61]'
    assert [H.half(stock,LIFT_SITE-8+2*i) for i in range(4)]==[0x2308,0x2200,0x2102,0x6ca0],'stock: the align call is not movs r3,#8; movs r2,#0; movs r1,#2; ldr r0,[r4,#0x48]'
    assert H.branch32(stock,LIFT_SITE)==('bl',OBJ_ALIGN) and H.half(stock,LIFT_SITE+4)==0x2209,'stock: no BL to lv_obj_align followed by movs r2,#9 at %#x'%LIFT_SITE
    # 2. the built align step: stock bytes but the two sites
    a,b=bytearray(span(stock,*ALIGN)),bytearray(span(image,*ALIGN))
    for site in (GEOM_SITE,LIFT_SITE):
        a[site-ALIGN[0]:site-ALIGN[0]+4]=b[site-ALIGN[0]:site-ALIGN[0]+4]=b'\0'*4
    assert a==b,'the built align step differs from stock outside its two sites'
    for what,((lo,hi),_d) in PINNED.items():   # the layout holds 'Call site notif_layout_font' (notif_card_image_test.py)
        if what not in ('align step','card layout'):
            assert span(image,lo,hi)==span(stock,lo,hi),'the built %s differs from stock'%what
    assert H.expect_branch(image,GEOM_SITE,'bl','geometry site')==gthunk,'the geometry site does not BL to notif_card_geometry_thunk'
    assert H.expect_branch(image,LIFT_SITE,'bl','lift site')==lthunk,'the lift site does not BL to notif_card_lift_thunk'
    # 3. the thunks
    assert H.half(image,gthunk)==MOV_R1_R4,'geometry thunk: not mov r1,r4'
    assert H.expect_branch(image,gthunk+2,'b.w','geometry thunk tail call')==geom,'geometry thunk: not b.w notif_card_geometry'
    assert [H.half(image,lthunk+2*i) for i in range(3)]==[PUSH_R0_R2_LR,MOV_R0_R4,MOV_R1_R3],'lift thunk: not push {r0,r1,r2,lr}; mov r0,r4; mov r1,r3'
    assert H.expect_branch(image,lthunk+6,'bl','lift thunk y call')==lift,'lift thunk: the BL is not notif_card_lift_y'
    assert H.half(image,lthunk+10)==MOV_R3_R0 and (H.half(image,lthunk+12),H.half(image,lthunk+14))==POP_W,'lift thunk: not mov r3,r0; pop.w {r0,r1,r2,lr}'
    assert H.expect_branch(image,lthunk+16,'b.w','lift thunk stock call')==OBJ_ALIGN,'lift thunk: the stock call is not b.w lv_obj_align'
    # 4. no other way in: the stock part reaches the thunks only at the two sites; only the thunks reach the C entries
    watched={gthunk:'notif_card_geometry_thunk',lthunk:'notif_card_lift_thunk'}
    found,ls_callers=set(),set()
    style={t:set() for t in CENSUS};built_style={t:set() for t in CENSUS}
    for off in range(0,len(stock)-8-3,2):
        addr=FLASH+off
        got=H.branch32(image,addr)
        if got and got[1] in watched:found.add((addr,got[1]))
        if got and got[1] in CENSUS and CARD_CODE[0]<=addr<CARD_CODE[1]:built_style[got[1]].add(addr)
        got=H.branch32(stock,addr)
        if got and got[1]==LINE_SPACE:ls_callers.add(addr)
        if got and got[1] in CENSUS and CARD_CODE[0]<=addr<CARD_CODE[1]:style[got[1]].add(addr)
        if off%4==0 and struct.unpack_from('<I',image,off)[0]&~1 in watched:found.add((addr,'pointer'))
    want={(GEOM_SITE,gthunk),(LIFT_SITE,lthunk)}
    assert found==want,'other ways into the geometry thunks: %s'%sorted('%#x'%f[0] for f in found-want)
    # 5. pitch 18
    for what,((lo,hi),digest) in PITCH_PINNED.items():
        assert sha(span(stock,lo,hi))==digest,'stock: the %s is not the bytes pitch 18 was read on'%what
        assert span(image,lo,hi)==span(stock,lo,hi) or what=='label style','the built %s differs from stock'%what
    assert span(stock,BODY_LS_CALL,BODY_LS_CALL+8)==bytes.fromhex('00220621d4f8fc01') and H.branch32(stock,BODY_LS_CALL+8)==('bl',LINE_SPACE),'stock: the card build does not give the body line space 6'
    assert span(stock,LABEL_LS_CALL,LABEL_LS_CALL+6)==bytes.fromhex('2a4629462046') and H.branch32(stock,LABEL_LS_CALL+6)==('bl',LINE_SPACE),'stock: the label style function does not give the labels line space 0'
    assert ls_callers==LS_CALLERS,'stock: the branches to lv_obj_set_style_text_line_space are not the 17 listed: %s'%sorted('%#x'%a for a in ls_callers^LS_CALLERS)
    lo,hi=extent(symbols,geom)
    ls_bl=[a for a in range(lo&~1,hi-3,2) if H.branch32(image,a) in (('bl',LINE_SPACE),('b.w',LINE_SPACE))]
    assert len(ls_bl)==2,'notif_card_geometry: %d calls of lv_obj_set_style_text_line_space, not 2'%len(ls_bl)
    # 6. stepped intensity
    assert span(stock,LABEL_COLOR_CALL,LABEL_COLOR_CALL+16)==bytes.fromhex(LABEL_COLOR_BYTES) and H.branch32(stock,LABEL_COLOR_CALL+16)==('bl',TEXT_COLOR),'stock: the label style function does not give its label lens-full'
    for call,off in LABEL_STYLE_CALLS.items():
        assert span(stock,call-4,call)==bytes.fromhex('c4f8')+struct.pack('<H',off) and H.branch32(stock,call)==('bl',LABEL_STYLE),'stock: the card build does not style the label at +%#x at %#x'%(off,call)
    assert H.branch32(stock,ICON_CREATE)==('bl',IMAGE_CREATE) and span(stock,ICON_CREATE+8,ICON_CREATE+12)==bytes.fromhex('c4f8')+struct.pack('<H',ICON_FIELD),'stock: the card build does not keep its lv_image_create result at +0x1e8'
    for target,listed in CENSUS.items():
        assert style[target]==set(listed),'stock: the card code\'s branches to %#x are not the %d listed: %s'%(target,len(listed),sorted('%#x'%a for a in style[target]^set(listed)))
        assert built_style[target]==set(listed),'built: the card code\'s branches to %#x changed: %s'%(target,sorted('%#x'%a for a in built_style[target]^set(listed)))
    for target,what in ((TEXT_COLOR,'lv_obj_set_style_text_color'),(OBJ_OPA,'lv_obj_set_style_opa')):
        n=[a for a in range(lo&~1,hi-3,2) if H.branch32(image,a) in (('bl',target),('b.w',target))]
        assert len(n)==1,'notif_card_geometry: %d calls of %s, not 1'%(len(n),what)
    if mapping is not None:
        (text_lo,text_hi),(ro_lo,ro_hi),runs=mapping
        inside={geom:[extent(symbols,gthunk)],lift:[extent(symbols,lthunk)]}
        calls={geom:[],lift:[]}
        for lo,hi,kind in runs:
            if kind!='t':continue
            for addr in range(lo,hi-3,2):
                got=H.branch32(image,addr)
                if got and got[1] in calls:calls[got[1]].append(addr)
        for target,sites in calls.items():
            assert sites,'no branch to %#x in the module'%target
            bad=[s for s in sites if not any(lo<=s<hi for lo,hi in inside[target])]
            assert not bad,'branches to %#x from outside its thunk: %s'%(target,['%#x'%s for s in bad])
        for lo,hi in ((text_lo,text_hi),(ro_lo,ro_hi)):
            for addr in range(lo+(-lo%4),hi-3,4):
                w=struct.unpack_from('<I',image,addr-FLASH)[0]&~1
                assert w not in (geom,lift,gthunk,lthunk),'a module word at %#x points at %#x'%(addr,w)
        print('notif_card_geometry %#x reached only from its thunk (%s); notif_card_lift_y %#x only from its thunk (%s)'%(
            geom,', '.join('%#x'%s for s in calls[geom]),lift,', '.join('%#x'%s for s in calls[lift])))
    return gthunk,lthunk,geom,lift
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--zip',type=Path,required=True);parser.add_argument('--stock',type=Path,required=True)
    source=parser.add_mutually_exclusive_group()
    source.add_argument('--llvm-bin',type=Path);source.add_argument('--built',type=Path,help='a plain build of the tree already made (one StrixOS-*.zip and symbols.json)')
    args=parser.parse_args()
    if args.built:symbols,runs=H.built_symbols(args.zip.resolve(),args.built.resolve())
    else:symbols,runs=H.build_symbols(args.zip.resolve(),args.stock.resolve(),args.llvm_bin.resolve() if args.llvm_bin else None)
    gthunk,lthunk,geom,lift=check(args.zip,args.stock,symbols,runs)
    print('PASS notif geometry image: align step BL %#x -> notif_card_geometry_thunk %#x (mov r1,r4; b.w notif_card_geometry '
          '%#x); BL %#x -> notif_card_lift_thunk %#x (y from notif_card_lift_y %#x, then b.w lv_obj_align); the align step is '
          'stock outside its two sites and the seven stock functions match their pinned bytes; nothing else reaches the '
          'thunks or their C entries; pitch 18: the card build (body line space 6) and the label style function are '
          'pinned, the 17 stock callers of the line space setter are the listed ones, notif_card_geometry calls it twice; '
          'stepped intensity: the label style function gives lens-full, the card build styles the four labels and keeps the '
          'icon at +0x1e8, the card code\'s 10 text colour and 5 opa branches are the listed ones (stock and built), '
          'notif_card_geometry calls each setter once'%(GEOM_SITE,gthunk,geom,LIFT_SITE,lthunk,lift))
    return 0
if __name__=='__main__':sys.exit(main())
