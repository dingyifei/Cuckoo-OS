"""TMG23: the notification card's geometry sites as built on stock 1.0.7.22, read from the AP image of a firmware ZIP.

The card takes the owner's geometry (square corners, padding 4, a 532 px card, title and body without the indent, the card
6 px higher) through two retargeted calls in the card's align step (src/notif-v1/notif_geom.c):
  'Call site notif_geometry'  the align step's layout pass on the card (stock 1.0.7.22 0x109d_b330), whose thunk passes the
                              step's page (r4) to notif_card_geometry, which makes the stock call and then sets the geometry;
  'Call site notif_lift'      the align step's lv_obj_align (card, TOP_MID, 0, 8) (0x109d_b348), whose thunk asks
                              notif_card_lift_y for the y (2 when the geometry applies) and makes the stock call.

1.0.7.22 only, like src/stock_layout.h: every stock address and hash below is the 1.0.7.22 AP's (stockAP 65a125b6...),
and the test refuses any other stock AP. The 1.0.6.11 readings and pins are this test as it was before p722(41) (as at
fw/tmg23 and on the TMG24 line); a 1.0.6.11 tree is built from its own commits. What the module relies on was read
again on 1.0.7.22 (the card re-read, decomp dirty/re-1.0.7.22/port-1/notif-card-10722/NOTIF-CARD-10722-REREAD.md,
sections 2 and 3) and is checked here on those bytes; nothing was run on an emulator or a device:
  - the align step keeps the page in r4 (mov r4,r0, the only write of r4 before the sites), makes its layout pass on
    the card at every step that has a card, before any kind test, and reloads r0 from [r4,#0x48] and sets r1 to r3
    after each site before reading them. New on 1.0.7.22: it reaches the lift call when +0x61 is 1 or 4 (a kind-4
    card is also put at TOP_MID). notif_card_lift_y and notif_geom_applies test +0x61 == 1, so a kind-4 card keeps
    y 8 and takes no geometry (tests/notif_geom_test.c runs a kind-4 page, its G5 case 6). Its seven callers are the
    layout (after its writes), show_item's end, the show handler, the page build and three show, hide and slide paths;
    those three were not compared with 1.0.6.11 (the re-read's section 7, item 7);
  - the show handler copies the item's +4 and +5 to the page's +0x60 and +0x61 on every path to show_item, to its own
    align-step call and to the kind-4 in-place update; so +0x61 is the kind of the card shown when the geometry reads it;
  - the layout writes the container height, the label and reply bar visibility and the panel width on every pass and
    then calls the align step (after that call it makes a layout pass on the card and three more calls before it
    returns); show_item runs the card fill, which runs the layout for a kind-1 item
    (notif_card_image_test.py check 9), before its align step on every path. New on 1.0.7.22, show_item also:
    restores the kind-4 widget's saved panel radius and border when the item is not kind 4, before the fill; styles
    the panel and the card for kind 2 or 4; after the fill, lets the kind-4 widget fill its own objects and set the
    panel's and card's heights. The align step, and so the geometry, comes after all of them;
  - the suggestion predicate is item +4 != 0 and +5 == 2 (the 1.0.6.11 bytes); the kind-4 predicate, new, is
    item +4 != 0 and +5 == 4; the language callback re-runs the layout only for +0x60 != 0 and +0x61 == 1 and, new,
    runs show_item on the page's own copy for a kind-4 item;
  - the panel's radius: the page build gives the panel 12 when it makes it; the kind-4 widget saves the panel's radius
    and sets 12 on a kind-4 show, and writes the saved value back at the head of the next show_item of another kind.
    The radius setter's other calls in the card code and the widget code pass other objects (check 9's census). So the
    restore's 12 (notif_geom.c STOCK_RADIUS) is what stock writes, except in the known cosmetic case (the re-read's
    R2-9, notif_geom.c's header): a kind-4 card after a geometry card saves radius 0, and once G is false the next card
    of another kind gets 0 back while the G-false branch writes nothing. That fix waits for an emulator observation.
Those readings hold for these exact bytes only, so this test pins the SHA-256 of each stock function it reads (code and
literal pool) and fails on any other byte. Paths and register writes are read with notif_card_image_test.py's helpers,
which use tests/stock_layout_test.py's walker and reaching-writes dataflow (a call falls through; both refuse an
instruction they do not know).

Symbols come from a plain build of the tree that must be the given ZIP byte for byte, as in battery_hook_image_test.py
(--built DIR uses a build already made; otherwise the tree is built once in the toolchain container, or with --llvm-bin
on the host).

Checks:
  1. stock: the AP is the pinned 1.0.7.22 AP; the thirteen functions have their pinned SHA-256; the align step's mov r4,r0
     is the only write of r4 that reaches its two sites; its layout-pass BL is followed by ldrb.w r3,[r4,#0x61] and lies
     on every path to the kind test; the kind test is cmp r3,#1; beq to the lift block; cmp r3,#4; bne past it, on that
     load of r3, and with the beq's taken edge and the bne's fall-through edge removed the lift call cannot be reached
     (with only the kind-1 edge removed it still can: kind 4); the lift block is movs r3,#8; movs r2,#0; movs r1,#2;
     ldr r0,[r4,#0x48]; BL lv_obj_align; movs r2,#9; the align step's only callers in the stock image are the seven
     listed, and no aligned word points at it; the two predicates are item +4 != 0 and +5 == 2 and == 4;
  2. built: the align step is the stock bytes except the 4 bytes of each site; the sites are BLs to
     notif_card_geometry_thunk and notif_card_lift_thunk; the other pinned functions are the stock bytes, but the layout
     outside 'Call site notif_layout_font' (checked by notif_card_image_test.py) and the page build outside 'Call site
     notif_scroll_event';
  3. built: the geometry thunk is mov r1,r4; b.w notif_card_geometry. The lift thunk is push {r0,r1,r2,lr}; mov r0,r4;
     mov r1,r3; bl notif_card_lift_y; mov r3,r0; pop.w {r0,r1,r2,lr}; b.w lv_obj_align (the stock callee);
  4. built: in the stock part of the image no other BL, BLX, B.W or B<c>.W reaches the two thunks or their C entries
     (notif_card_geometry and notif_card_lift_y), and no aligned word holds a pointer to any of the four; in the module,
     every 32-bit branch to notif_card_geometry or notif_card_lift_y lies in its thunk (a 16-bit branch is not
     followed), and no aligned word of the module's code or read-only data points at any of the four;
  5. pitch 18 (the body's text line space 0, and 6 back on a card that keeps stock): stock: the card build and the label
     style function have their pinned SHA-256, the card build gives the body line space 6 (movs r2,#0; movs r1,#6;
     ldr.w r0,[r4,#0x2b0]; BL lv_obj_set_style_text_line_space) and the label style function 0, and the stock image's
     32-bit branches to that setter (every halfword decoded) are exactly the 31 listed, each read: only the card build
     and the label style function write a card label's line space (indirect calls and style objects are not covered);
     built: the card build is the stock bytes, and notif_card_geometry holds exactly two calls of the setter, BL or a
     B.W tail call (0 on a geometry card, 6 back on a stock one);
  6. stepped intensity (the app name at lens-mid 0x007700 and the icon at opa 0x77 on a geometry card, stock's lens-full
     and opa 255 back on a stock one): stock: the label style function (pinned in 5) gives its label text colour lens-full
     (movs r5,#0; mov.w r3,#0xff00; strb r5,[r7,#6]; strh r3,[r7,#4]; mov r2,r5; mov r0,r4; ldr r1,[r7,#4]; BL
     lv_obj_set_style_text_color: the colour bytes 00 ff 00, blue green red); the card build (pinned in 5) calls it right
     after storing each of the four labels (str.w r0,[r4,#0x2ac / 0x2a0 / 0x2a4 / 0x2b0]) and makes the icon with
     lv_image_create, stored at +0x29c; in the card code [0x109d_99cc, 0x109d_fc00) and the kind-4 widget's code
     [0x1074_1600, 0x1074_2c40) (the re-read's ranges) the 32-bit branches to lv_obj_set_style_text_color are exactly
     the 16 listed and to lv_obj_set_style_opa exactly the 5 listed, each read on its bytes (CENSUS below): only the
     label style function writes a card label's colour, and nothing writes the icon's opa (indirect calls and style
     objects are not covered); built: the same branches in those ranges (no new one), and notif_card_geometry holds
     exactly one call of each setter, BL or a B.W tail call.
  7. stock (+0x60 and +0x61): in the show handler, the strb.w of +0x60 stores the item's +4 (its register's only reaching
     write is ldrb.w from [r5,#4]) and the strb.w of +0x61 stores the item's +5 (ldrb from [r5,#5]), where r5 is the
     handler's item argument (mov r5,r1 with r1 unwritten from the entry) and r4 its page (mov r4,r0); each store lies on
     every path from the entry to the show_item call, the handler's align-step call and the kind-4 in-place update; the
     show_item call is a BL to show_item right after mov r1,r5; mov r0,r4, which are the only writes of r1 and r0 that
     reach it, and r5 and r4 at those moves are only the handler's item and page;
  8. stock (show_item's order): the fill call lies on every path from show_item's entry to its align-step call; the
     restore of the kind-4 widget (the call with r0 = page +0x390 before the fill) is reached only when the kind-4
     predicate returned 0, and the fill call never reaches it; the layout's BL at 0x109d_ba08 goes to the align step
     (only its target is checked; on the bytes it comes after the layout's writes, and a layout pass on the card and
     three more calls follow it before the layout returns);
  9. stock (the panel's radius): the page build gives the panel radius 12 (movs r1,#0xc; ldr.w r0,[r4,#0x294]; BL the
     radius setter); the widget's save and set, restore, hide and dispatch functions have their pinned SHA-256, the set
     passes 12 to the radius setter and the restore the saved word (widget +0x180), and the dispatch runs the hide (which
     runs the restore) for an item that is not kind 4 and the widget fill otherwise; the 32-bit branches to the radius
     setter in the card code and the widget code are exactly the 11 listed, each read (RADIUS_CENSUS); built: the same
     branches there, and notif_card_geometry holds exactly two calls of the radius setter (0 on a geometry card, 12 on a
     stock one).
No pins of the tree are checked and nothing touches a device.

  python3 -I firmware/tests/notif_geom_image_test.py --zip <firmware ZIP> --stock <stock 1.0.7.22 ZIP> [--llvm-bin DIR | --built DIR]
"""
from pathlib import Path
import argparse,hashlib,importlib.util,struct,sys
FW=Path(__file__).resolve().parents[1]
def load(name,path):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module
H=load('notif_geom_hook_image',FW/'tests/battery_hook_image_test.py')
C=load('notif_geom_card_image',FW/'tests/notif_card_image_test.py')   # its stock AP pin and path helpers (reach, writers)
FLASH=H.FLASH
STOCK_AP=C.STOCK_AP
PINNED={   # stock 1.0.7.22 functions the geometry was read on: (start, end) -> SHA-256 of their bytes (code and pool)
    'align step':((0x109d_b324,0x109d_b368),'c9501d3145032c3dda14e195a59badc1e7f95a662dafe077397687457dfb3e7e'),
    'card layout':((0x109d_b544,0x109d_bb24),'f676ea214a9379b7125ddd3ae42e981858abbcebd5d30f67f9d7004d7dc8164c'),
    'language callback':((0x109d_bd20,0x109d_bd68),'310c31e8ee2c8bfc3388ab38430445cfd0c56e75d7e25e8df93c6299b4c8efdf'),
    'card fill':((0x109d_bb24,0x109d_bc38),'72b5eb0b43225baee0556bd7525c186cc6875a444ed3d9c2e25a073e0c5d0797'),
    'show_item':((0x109d_bc38,0x109d_bd20),'ee05da32fe170627a09426ec5d869a486b02c0282db008b0d633079c7e469185'),
    'show handler':((0x109d_de10,0x109d_ef24),'ea1b5da0ac1c1c03e4c371942a62e4c8d371bb1dc081c3ff04236c07fbd6131f'),
    'suggestion predicate':((0x109d_f166,0x109d_f17a),'4fd86a9e3f64c4c5de187a3d9adb4c9343cfcc16e18a40e07a75a4d72bf47d01'),
    'kind-4 predicate':((0x1074_1af8,0x1074_1b0c),'7946659e8fbaa4d861712fb7a30b4dc962fde830eda10f8d5ac15dd3f510346c'),
    'page build':((0x109d_b368,0x109d_b51c),'62bd3ffae8bc785ae40c6eaacab55f1e5431c10976e0d389f2ac216c81554991'),
    'widget save and set':((0x1074_1e8c,0x1074_1f34),'888f5917ab796eafd15c93008277370b796326fa49b735512bad92ad54d3317d'),
    'widget restore':((0x1074_240c,0x1074_245c),'bb990a4a682885f50f61f93bb4257f02fcfa1860a346c409543d8c960c8829d5'),
    'widget hide':((0x1074_2480,0x1074_24a4),'a95329133ba52a120ddaf344d9cbd1e596469283a8d98dd43ca96729073b21d9'),
    'widget dispatch':((0x1074_24a4,0x1074_24ca),'f1c2ee06d3c5b29d07cb762ddd7d7184daaebad3393a78df07c9f073f2c8ca80'),
}
BUILT_SITES={'align step':(0x109d_b330,0x109d_b348),'card layout':(0x109d_b680,),'page build':(0x109d_b3e0,)}   # edits inside
ALIGN=PINNED['align step'][0]
GEOM_SITE=0x109d_b330      # bl lv_obj_update_layout (card)
LIFT_SITE=0x109d_b348      # bl lv_obj_align (card, TOP_MID, 0, 8)
KIND_TEST=(0x109d_b338,'012b01d0042b0fd1')   # cmp r3,#1; beq 0x109d_b340; cmp r3,#4; bne 0x109d_b360
LIFT_BLOCK=0x109d_b340
KIND_EDGES=((0x109d_b33a,LIFT_BLOCK),(0x109d_b33e,LIFT_BLOCK))   # kind 1 (the beq taken), kind 4 (the bne not taken)
UPDATE_LAYOUT=0x1059_f76c
OBJ_ALIGN=0x1059_e854
ALIGN_CALLERS={0x109d_b508:'the page build, after the card build',
               0x109d_ba08:'the card layout, after its writes (a layout pass on the card and three more calls follow)',
               0x109d_bd14:'show_item, at its end',0x109d_eec2:'the show handler',
               0x109d_c6b0:'a show path (a layout pass on the card follows)',0x109d_c720:'a hide path (a layout pass follows)',
               0x109d_ca96:'a slide path (a layout pass follows)'}
PREDICATES={'suggestion predicate':'0079','kind-4 predicate':'0079'}   # ldrb r0,[r0,#4] at +4 (then cbz), +5 at +0xa
PREDICATE_KIND={'suggestion predicate':'5879831e','kind-4 predicate':'5879031f'}   # ldrb r0,[r3,#5]; subs r3,r0,#2 or #4
MOV_R4_R0,MOV_R1_R4,MOV_R0_R4,MOV_R1_R3,MOV_R3_R0=0x4604,0x4621,0x4620,0x4619,0x4603
PUSH_R0_R2_LR,POP_W=0xb507,(0xe8bd,0x4007)
LINE_SPACE=0x105a_2a2e     # lv_obj_set_style_text_line_space (obj, value, selector)
PITCH_PINNED={   # pitch 18: the two stock functions that set the card labels' line space
    'card build':((0x109d_a5e8,0x109d_a718),'281843ece14e3bb3435a8d49a77b209892e5ece8f5546c7d58e9961017e834a8'),
    'label style':((0x109d_a064,0x109d_a0d0),'28f7646bbb30bcd24598e34aea166db87627cbadc31c442104a2fb5fe270cebf'),
}
BODY_LS_CALL=0x109d_a6fe   # movs r2,#0; movs r1,#6; ldr.w r0,[r4,#0x2b0]; bl lv_obj_set_style_text_line_space
LABEL_LS_CALL=0x109d_a0aa  # movs r2,r5 (0); mov r1,r5 (0); mov r0,r4; bl lv_obj_set_style_text_line_space
OTHER='outside the notification card and the kind-4 widget: its own object (the re-read\'s R4-5)'
LS_CALLERS={   # every 32-bit branch to the line space setter in the stock image, and what it sets (read on the bytes)
    0x109d_a0b0:'the label style function: 0 on its label (the card build passes each card label, once per page)',
    0x109d_a706:'the card build: 6 on the body label (+0x2b0)',
    0x109d_9a1c:'the card code\'s label maker 0x109d_99cc: 4 on the label it has just made (for another widget\'s struct)',
    0x1074_1bd4:'the kind-4 widget: 4 on its own label (widget +0x14)',0x1074_1cf6:'the kind-4 widget: 3 on its own label (widget +0x18)',
    0x109e_143c:'a page build after the card code with no BL caller: its own label',0x109e_2ad6:'the same page build: its own label',
    0x10a2_3710:'the page +0x30c widget\'s label style function: the labels that widget makes',
    0x1070_fb78:'a style copy helper: one object\'s line space onto another',
    **{a:OTHER for a in (0x1070_1b70,0x1072_38ae,0x1072_3d7c,0x1072_804a,0x1072_ad24,0x1072_b130,0x1073_9b14,0x1073_a030,0x1073_aa24,
                         0x1073_abe4,0x1074_e086,0x1074_ec70,0x1075_0964,0x1083_8452,0x10a1_2692,0x10a1_3c3a,0x10a1_bbf0,0x10a1_ddc2,
                         0x10a1_de46,0x10a2_1904,0x10a3_a3fe,0x10a4_60dc)},
}
TEXT_COLOR=0x105a_29cc     # lv_obj_set_style_text_color (obj, colour, selector): link.ld native_text_color
OBJ_OPA=0x105a_2a9c        # lv_obj_set_style_opa (obj, opa, selector), style property 0x5f: link.ld menu_opa
RADIUS=0x105a_2a70         # lv_obj_set_style_radius (obj, radius, selector): link.ld tio_lv_obj_set_style_radius
LABEL_STYLE=0x109d_a064    # the card's label style function (PITCH_PINNED 'label style')
LABEL_COLOR_CALL=0x109d_a082   # movs r5,#0; mov.w r3,#0xff00; strb r5,[r7,#6]; strh r3,[r7,#4]; mov r2,r5; mov r0,r4; ldr r1,[r7,#4]
LABEL_COLOR_BYTES='00254ff47f43bd71bb802a4620467968'
LABEL_STYLE_CALLS={0x109d_a678:0x2ac,0x109d_a688:0x2a0,0x109d_a698:0x2a4,0x109d_a6fa:0x2b0}   # app name, title, subtitle, body
ICON_CREATE,IMAGE_CREATE,ICON_FIELD=0x109d_a630,0x105b_176c,0x29c   # bl lv_image_create (panel); str.w r0,[r4,#0x29c] at +8
CARD_CODE=(0x109d_99cc,0x109d_fc00)
WIDGET_CODE=(0x1074_1600,0x1074_2c40)
CENSUS={   # every 32-bit branch in the card code and the widget code to the two setters, and the object it passes (read on the bytes)
    TEXT_COLOR:{0x109d_9a08:'the label maker 0x109d_99cc: the label it has just made',
                0x109d_a092:'the label style function: its label (the card build passes the four labels, once per page)',
                0x109d_a868:'the reply bar refresh 0x109d_a7b0: [r5,#0x14]',
                0x109d_ab64:'the function after the reply bar build: sb, its own object',
                0x109d_f124:'the function at 0x109d_f0ce: sb, its own object',
                0x109d_f280:'the page +0x334 widget: [r4,#0xc] of its struct',0x109d_f33e:'the page +0x334 widget: [r4,#0x10]',
                0x109d_f420:'the page +0x334 widget: [r4,#0x18]',0x109d_f54e:'the page +0x334 widget: [r4,#0x30]',
                0x109d_f650:'the page +0x334 widget: [r4,#0x4c]',
                0x1074_1708:'the kind-4 widget\'s label maker 0x1074_16d4: the label it has just made',
                0x1074_1cbc:'the kind-4 widget\'s build: a label it has just made',0x1074_1cec:'the kind-4 widget\'s build: its label (widget +0x18)',
                0x1074_22d2:'the kind-4 widget: r6, its own object',
                0x1074_25cc:'the second builder 0x1074_2530: [r4,#0xc] of its widget',0x1074_25fc:'the second builder: [r4,#0x14]'},
    OBJ_OPA:{0x109d_a172:'the fade animation callback 0x109d_a164: its animation\'s object, the card (+0x48)',
             0x109d_a3d0:'0x109d_a3c4 (opa 255): called on [r4,#0x14] and [r4,#0x28] of its callers, or their r5',
             0x109d_a3f6:'0x109d_a3ea (opa 255): called on the card (+0x48) or its callers\' r5',
             0x109d_f110:'the function at 0x109d_f0ce: r6, its own object',0x109d_f29c:'the page +0x334 widget: [r4,#0xc] of its struct'},
}
RADIUS_CENSUS={   # every 32-bit branch to the radius setter in the card code and the widget code (read on the bytes)
    0x109d_ab0c:'the reply bar build: 20 on each pill it makes',
    0x109d_b1aa:'the function at 0x109d_b0dc: the panel\'s radius copied onto its own object (page +0x44)',
    0x109d_b48e:'the page build: 12 on the panel it has just made (+0x294)',
    0x109d_efb8:'the function at 0x109d_ef6c: 0 on the object it has just made',
    0x1074_1c74:'the kind-4 widget\'s build: 0x7fff (round) on a pill it has made',
    0x1074_1ef4:'the widget save and set: 12 on the panel (the parent of widget +4), after saving the panel\'s radius once a run',
    0x1074_2428:'the widget restore: the saved radius (widget +0x180) on the panel, when one was saved',
    0x1074_2550:'the second builder 0x1074_2530 (its only caller 0x1073_b1ee, another widget instance): 24 on the parent of its widget +4',
    0x1074_2806:'the widget code: 8 on an object it has just made',0x1074_2898:'the widget code: 0x7fff on an object it has just made',
    0x1074_28f0:'the widget code: 0x7fff on an object it has just made'}
PANEL_RADIUS=(0x109d_b486,'2a460c21d4f89402')   # mov r2,r5 (0); movs r1,#0xc; ldr.w r0,[r4,#0x294]; then bl the radius setter
WIDGET_SET=(0x1074_1eee,'284600220c21')         # mov r0,r5; movs r2,#0; movs r1,#0xc; then bl the radius setter
WIDGET_RESTORE=(0x1074_2422,'0022d4f88011')     # movs r2,#0; ldr.w r1,[r4,#0x180]; then bl the radius setter
DISPATCH_FN=0x1074_24a4   # the widget dispatch (show_item's head call)
DISPATCH=((0x1074_24b0,0x1074_1af8),(0x1074_24b8,0x1074_2480),(0x1074_24c4,0x1074_1f34))   # kind-4 test; hide; widget fill
HIDE_RESTORE=(0x1074_248c,0x1074_240c)          # the hide's call of the restore
# 7. the show handler's page kind stores and the calls they must precede
SHOW=PINNED['show handler'][0]
ITEM_MOV,PAGE_MOV_SH=0x109d_de22,0x109d_de20   # mov r5,r1 (the item); mov r4,r0 (the page)
STORES={0x109d_e5ce:('84f86090',0x109d_de72,'95f80490',9),0x109d_e5d8:('84f86130',0x109d_e5d2,'6b79',3)}
# store -> (its bytes, the load whose value it stores, that load's bytes, the register)
SHOW_CALLS={0x109d_ee84:'show_item',0x109d_eec2:'the align step',0x109d_ee56:'the kind-4 in-place update'}
SHOW_ITEM_CALL,SHOW_ITEM_ARGS=0x109d_ee84,0x109d_ee80   # bl show_item; mov r1,r5; mov r0,r4 right before it
# 8. show_item's order
ITEM=PINNED['show_item'][0]
FILL_CALL,ITEM_ALIGN_CALL,RESTORE_CALL=0x109d_bcc4,0x109d_bd14,0x109d_bc5e
RESTORE_GATE=(0x109d_bc56,0x109d_bc58)          # cbnz r0 (the kind-4 predicate's result) past the restore: its fall-through
LAYOUT_ALIGN_CALL=0x109d_ba08

def sha(b):return hashlib.sha256(b).hexdigest()
def span(image,lo,hi):return image[lo-FLASH:hi-FLASH]
def extent(symbols,addr):
    """[addr, the next symbol's address): a function's bytes as far as the symbol table tells."""
    return addr,min(v for v in symbols.values() if v>addr)
def calls_to(image,lo,hi,target):
    return [a for a in range(lo&~1,hi-3,2) if H.branch32(image,a) in (('bl',target),('b.w',target))]
def check(tree_zip,stock_zip,symbols,mapping=None):
    image,stock=H.ap(tree_zip),H.ap(stock_zip)
    assert sha(stock)==STOCK_AP,'stock: the AP is not the stock 1.0.7.22 AP this test was read on (sha256 %s)'%sha(stock)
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
    for site in (GEOM_SITE,LIFT_SITE):
        assert C.writers(stock,ALIGN[0],site,4)=={ALIGN[0]+4},'stock: r4 at the align step\'s site %#x is not only its mov r4,r0'%site
    assert H.branch32(stock,GEOM_SITE)==('bl',UPDATE_LAYOUT),'stock: no BL to the layout pass at %#x'%GEOM_SITE
    assert span(stock,GEOM_SITE+4,GEOM_SITE+8)==bytes.fromhex('94f86130'),'stock: the layout pass is not followed by ldrb.w r3,[r4,#0x61]'
    assert KIND_TEST[0] not in C.reach(stock,ALIGN[0],cut=(GEOM_SITE,)),'stock: the align step reaches its kind test without its layout pass'
    assert span(stock,KIND_TEST[0],KIND_TEST[0]+8)==bytes.fromhex(KIND_TEST[1]) and C.writers(stock,ALIGN[0],KIND_TEST[0],3)=={GEOM_SITE+4},'stock: the align step\'s kind test is not cmp r3,#1; beq; cmp r3,#4; bne on its +0x61 load'
    assert LIFT_SITE not in C.reach(stock,ALIGN[0],cut_edges=KIND_EDGES),'stock: the lift call is reached for a kind other than 1 and 4'
    assert LIFT_SITE in C.reach(stock,ALIGN[0],cut_edges=KIND_EDGES[:1]),'stock: the lift call is not reached for kind 4'
    assert [H.half(stock,LIFT_SITE-8+2*i) for i in range(4)]==[0x2308,0x2200,0x2102,0x6ca0],'stock: the align call is not movs r3,#8; movs r2,#0; movs r1,#2; ldr r0,[r4,#0x48]'
    assert H.branch32(stock,LIFT_SITE)==('bl',OBJ_ALIGN) and H.half(stock,LIFT_SITE+4)==0x2209,'stock: no BL to lv_obj_align followed by movs r2,#9 at %#x'%LIFT_SITE
    for what,lead in PREDICATES.items():
        lo=PINNED[what][0][0]
        assert span(stock,lo+4,lo+6)==bytes.fromhex(lead) and span(stock,lo+0xa,lo+0xe)==bytes.fromhex(PREDICATE_KIND[what]),'stock: the %s is not item +4 != 0 and its +5 test'%what
    # 2. the built functions: stock bytes but the edit sites inside them
    for what,((lo,hi),_d) in PINNED.items():
        a,b=bytearray(span(stock,lo,hi)),bytearray(span(image,lo,hi))
        for site in BUILT_SITES.get(what,()):
            a[site-lo:site-lo+4]=b[site-lo:site-lo+4]=b'\0'*4
        assert a==b,'the built %s differs from stock outside its edit sites'%what
    assert H.expect_branch(image,GEOM_SITE,'bl','geometry site')==gthunk,'the geometry site does not BL to notif_card_geometry_thunk'
    assert H.expect_branch(image,LIFT_SITE,'bl','lift site')==lthunk,'the lift site does not BL to notif_card_lift_thunk'
    # 3. the thunks
    assert H.half(image,gthunk)==MOV_R1_R4,'geometry thunk: not mov r1,r4'
    assert H.expect_branch(image,gthunk+2,'b.w','geometry thunk tail call')==geom,'geometry thunk: not b.w notif_card_geometry'
    assert [H.half(image,lthunk+2*i) for i in range(3)]==[PUSH_R0_R2_LR,MOV_R0_R4,MOV_R1_R3],'lift thunk: not push {r0,r1,r2,lr}; mov r0,r4; mov r1,r3'
    assert H.expect_branch(image,lthunk+6,'bl','lift thunk y call')==lift,'lift thunk: the BL is not notif_card_lift_y'
    assert H.half(image,lthunk+10)==MOV_R3_R0 and (H.half(image,lthunk+12),H.half(image,lthunk+14))==POP_W,'lift thunk: not mov r3,r0; pop.w {r0,r1,r2,lr}'
    assert H.expect_branch(image,lthunk+16,'b.w','lift thunk stock call')==OBJ_ALIGN,'lift thunk: the stock call is not b.w lv_obj_align'
    # 7. +0x60 and +0x61 are the shown item's +4 and +5, on every path to show_item, the align step and the update
    assert C.writers(stock,SHOW[0],ITEM_MOV,1)=={'entry'},'stock: the show handler\'s mov r5,r1 does not read its item argument (r1 as the handler was entered)'
    for store,(code,load,load_code,reg) in STORES.items():
        assert span(stock,store,store+4)==bytes.fromhex(code) and span(stock,load,load+len(load_code)//2)==bytes.fromhex(load_code),'stock: the show handler\'s store at %#x is not the page kind store from the item'%store
        assert C.writers(stock,SHOW[0],store,reg)=={load} and C.writers(stock,SHOW[0],store,4)=={PAGE_MOV_SH} and C.writers(stock,SHOW[0],load,5)=={ITEM_MOV},'stock: the show handler\'s store at %#x does not copy the item argument\'s field to the page'%store
        cut=C.reach(stock,SHOW[0],cut=(store,))
        for call,what in SHOW_CALLS.items():
            assert call in C.reach(stock,SHOW[0]) and call not in cut,'stock: the show handler reaches %s (%#x) without its store at %#x'%(what,call,store)
    assert (H.branch32(stock,SHOW_ITEM_CALL)==('bl',ITEM[0]) and span(stock,SHOW_ITEM_ARGS,SHOW_ITEM_CALL)==bytes.fromhex('29462046')
            and C.writers(stock,SHOW[0],SHOW_ITEM_CALL,1)=={SHOW_ITEM_ARGS} and C.writers(stock,SHOW[0],SHOW_ITEM_CALL,0)=={SHOW_ITEM_ARGS+2}),'stock: show_item\'s r1 and r0 are not mov r1,r5; mov r0,r4 right before its call'
    assert C.writers(stock,SHOW[0],SHOW_ITEM_ARGS,5)=={ITEM_MOV} and C.writers(stock,SHOW[0],SHOW_ITEM_ARGS+2,4)=={PAGE_MOV_SH},'stock: show_item is not called on the handler\'s page and item'
    # 8. show_item: the fill before the align step, the widget restore only for an item that is not kind 4, before the fill
    assert ITEM_ALIGN_CALL not in C.reach(stock,ITEM[0],cut=(FILL_CALL,)),'stock: show_item reaches its align step without its fill'
    assert H.branch32(stock,FILL_CALL)==('bl',PINNED['card fill'][0][0]) and H.branch32(stock,ITEM_ALIGN_CALL)==('bl',ALIGN[0]),'stock: show_item\'s fill or align call moved'
    assert H.branch32(stock,RESTORE_CALL)==('bl',DISPATCH_FN) and span(stock,RESTORE_CALL-4,RESTORE_CALL)==bytes.fromhex('04f56470'),'stock: show_item\'s head call is not the widget dispatch on page +0x390'
    assert RESTORE_CALL not in C.reach(stock,ITEM[0],cut_edges=(RESTORE_GATE,)),'stock: show_item reaches the widget restore for a kind-4 item'
    assert RESTORE_CALL not in C.reach(stock,ITEM[0],start=FILL_CALL),'stock: show_item reaches the widget restore after its fill'
    assert H.branch32(stock,LAYOUT_ALIGN_CALL)==('bl',ALIGN[0]),'stock: the layout does not call the align step at %#x'%LAYOUT_ALIGN_CALL
    # 9. the panel's radius: the page build's 12, the widget's set and restore
    for (at,code),what in ((PANEL_RADIUS,'the page build\'s 12 on the panel'),(WIDGET_SET,'the widget\'s 12'),(WIDGET_RESTORE,'the widget\'s restore')):
        end=at+len(code)//2
        assert span(stock,at,end)==bytes.fromhex(code) and H.branch32(stock,end)==('bl',RADIUS),'stock: %s is not the radius call read'%what
    assert [H.branch32(stock,a) for a,_t in DISPATCH]==[('bl',t) for _a,t in DISPATCH] and H.branch32(stock,HIDE_RESTORE[0])==('bl',HIDE_RESTORE[1]),'stock: the widget dispatch or hide does not call the kind-4 test, the hide and the restore, or the fill'
    assert DISPATCH[1][0] not in C.reach(stock,DISPATCH_FN,cut_edges=((DISPATCH[0][0]+4,DISPATCH[0][0]+6),)),'stock: the widget dispatch hides the widget after a kind-4 test that held'
    # 4. no other way in; the align step's callers; censuses of the setters
    watched={gthunk:'notif_card_geometry_thunk',lthunk:'notif_card_lift_thunk',geom:'notif_card_geometry',lift:'notif_card_lift_y'}
    found,ls_callers,aligns=set(),set(),set()
    setters=(TEXT_COLOR,OBJ_OPA,RADIUS)
    style={t:set() for t in setters};built_style={t:set() for t in setters}
    in_code=lambda a:CARD_CODE[0]<=a<CARD_CODE[1] or WIDGET_CODE[0]<=a<WIDGET_CODE[1]
    for off in range(0,len(stock)-8-3,2):
        addr=FLASH+off
        got=H.branch32(image,addr)
        if got and got[1] in watched:found.add((addr,got[1]))
        if got and got[1] in built_style and in_code(addr):built_style[got[1]].add(addr)
        got=H.branch32(stock,addr)
        if got and got[1]==LINE_SPACE:ls_callers.add(addr)
        if got and got[1]==ALIGN[0]:aligns.add(addr)
        if got and got[1] in style and in_code(addr):style[got[1]].add(addr)
        if off%4==0:
            if struct.unpack_from('<I',image,off)[0]&~1 in watched:found.add((addr,'pointer'))
            if struct.unpack_from('<I',stock,off)[0]&~1==ALIGN[0]:aligns.add((addr,'pointer'))
    want={(GEOM_SITE,gthunk),(LIFT_SITE,lthunk)}
    assert found==want,'other ways into the geometry thunks or their C entries: %s'%sorted('%#x'%f[0] for f in found-want)
    assert aligns==set(ALIGN_CALLERS),'stock: the align step\'s callers are not the seven listed: %s'%C.places(aligns^set(ALIGN_CALLERS))
    # 5. pitch 18
    for what,((lo,hi),digest) in PITCH_PINNED.items():
        assert sha(span(stock,lo,hi))==digest,'stock: the %s is not the bytes pitch 18 was read on'%what
        assert span(image,lo,hi)==span(stock,lo,hi) or what=='label style','the built %s differs from stock'%what
    assert span(stock,BODY_LS_CALL,BODY_LS_CALL+8)==bytes.fromhex('00220621d4f8b002') and H.branch32(stock,BODY_LS_CALL+8)==('bl',LINE_SPACE),'stock: the card build does not give the body line space 6'
    assert span(stock,LABEL_LS_CALL,LABEL_LS_CALL+6)==bytes.fromhex('2a4629462046') and H.branch32(stock,LABEL_LS_CALL+6)==('bl',LINE_SPACE),'stock: the label style function does not give the labels line space 0'
    assert ls_callers==set(LS_CALLERS),'stock: the branches to lv_obj_set_style_text_line_space are not the %d listed: %s'%(len(LS_CALLERS),sorted('%#x'%a for a in ls_callers^set(LS_CALLERS)))
    lo,hi=extent(symbols,geom)
    assert len(calls_to(image,lo,hi,LINE_SPACE))==2,'notif_card_geometry: %d calls of lv_obj_set_style_text_line_space, not 2'%len(calls_to(image,lo,hi,LINE_SPACE))
    # 6. stepped intensity
    assert span(stock,LABEL_COLOR_CALL,LABEL_COLOR_CALL+16)==bytes.fromhex(LABEL_COLOR_BYTES) and H.branch32(stock,LABEL_COLOR_CALL+16)==('bl',TEXT_COLOR),'stock: the label style function does not give its label lens-full'
    for call,off in LABEL_STYLE_CALLS.items():
        assert span(stock,call-4,call)==bytes.fromhex('c4f8')+struct.pack('<H',off) and H.branch32(stock,call)==('bl',LABEL_STYLE),'stock: the card build does not style the label at +%#x at %#x'%(off,call)
    assert H.branch32(stock,ICON_CREATE)==('bl',IMAGE_CREATE) and span(stock,ICON_CREATE+8,ICON_CREATE+12)==bytes.fromhex('c4f8')+struct.pack('<H',ICON_FIELD),'stock: the card build does not keep its lv_image_create result at +0x29c'
    for target,listed in list(CENSUS.items())+[(RADIUS,RADIUS_CENSUS)]:
        assert style[target]==set(listed),'stock: the card and widget code\'s branches to %#x are not the %d listed: %s'%(target,len(listed),sorted('%#x'%a for a in style[target]^set(listed)))
        assert built_style[target]==set(listed),'built: the card and widget code\'s branches to %#x changed: %s'%(target,sorted('%#x'%a for a in built_style[target]^set(listed)))
    for target,what,count in ((TEXT_COLOR,'lv_obj_set_style_text_color',1),(OBJ_OPA,'lv_obj_set_style_opa',1),(RADIUS,'lv_obj_set_style_radius',2)):
        n=calls_to(image,lo,hi,target)
        assert len(n)==count,'notif_card_geometry: %d calls of %s, not %d'%(len(n),what,count)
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
    print('align step %#x: called only by %s'%(ALIGN[0],'; '.join('%#x %s'%kv for kv in sorted(ALIGN_CALLERS.items()))))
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
    print('PASS notif geometry image (stock 1.0.7.22): align step BL %#x -> notif_card_geometry_thunk %#x (mov r1,r4; b.w '
          'notif_card_geometry %#x); BL %#x -> notif_card_lift_thunk %#x (y from notif_card_lift_y %#x, then b.w lv_obj_align), '
          'the lift call reached for +0x61 == 1 or 4 only; the align step is stock outside its two sites, its seven callers '
          'are the listed ones, and the %d stock functions match their pinned bytes; nothing else in the stock part reaches '
          'the thunks or their C entries (32-bit branches and aligned words), and in the module only the thunks branch to '
          'the C entries (32-bit branches; no aligned module word points at any of the four); the show handler stores the '
          'item\'s +4 and +5 at +0x60 and +0x61 on every path to show_item, its align call and the kind-4 update, and calls '
          'show_item with mov r1,r5; mov r0,r4 (its item and page); show_item fills before it aligns and restores the kind-4 widget only for '
          'another kind, before the fill; pitch 18: the card build (body line space 6) and the label style function are '
          'pinned, the %d stock callers of the line space setter are the listed ones, notif_card_geometry calls it twice; '
          'stepped intensity: the label style function gives lens-full, the card build styles the four labels and keeps the '
          'icon at +0x29c, the card and widget code\'s %d text colour and %d opa branches are the listed ones (stock and '
          'built), notif_card_geometry calls each setter once; the panel radius: 12 from the page build, the kind-4 '
          'widget\'s set and restore, %d radius branches listed, notif_card_geometry calls the setter twice'%(
              GEOM_SITE,gthunk,geom,LIFT_SITE,lthunk,lift,len(PINNED),len(LS_CALLERS),len(CENSUS[TEXT_COLOR]),
              len(CENSUS[OBJ_OPA]),len(RADIUS_CENSUS)))
    return 0
if __name__=='__main__':sys.exit(main())
