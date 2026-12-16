#!/usr/bin/env python3
"""A card whose notification is gone from the phone is skipped (src/notif-v1/notif_gone.c): the two redirected calls, in the
stock 1.0.7.22 AP and in the built one. It proves, on the bytes:

 1. stock: the Removed branch of ANCS's event handler calls the cancel with the event's UID (r4, which the handler read from
    the event), only for event 2 (cmp r5,#2; bne), and uses no result;
 2. stock: "may this card show" has exactly two callers, tryShowNextItem with the copy of the first waiting card and
    handleIncomingDisplayItem with the arriving card, both as (service, item), and no stored pointer; each tests r0 right after
    the call, and 0 goes to the log text of a skipped item. The cancel has three callers and no stored pointer;
 3. stock: the receive path puts the notification, which it copies to the card's +8, to the text test, and for a text then
    reads the message reply switch (service +0x11f). The text test has four callers and no stored pointer;
 4. stock: the seven functions this was read on are the pinned bytes;
 5. built: the same seven functions are stock's outside the two calls, the arriving card's call included: a text that stock
    held for its own message arrives there with the phone's number and an old time, and is stock's. The two calls go to
    notif_gone_cancel and notif_gone_may_show; stock's three functions are reached from their other stock callers and ours
    only, and nothing else in the stock part reaches ours.
No pins of the tree are checked and nothing touches a device.

  python3 -I firmware/tests/notif_gone_image_test.py --zip <firmware ZIP> --stock <stock 1.0.7.22 ZIP> [--llvm-bin DIR | --built DIR]
"""
from pathlib import Path
import argparse,hashlib,importlib.util,struct,sys
FW=Path(__file__).resolve().parents[1]
def load(name,path):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module
H=load('notif_gone_hook_image',FW/'tests/battery_hook_image_test.py')
FLASH=H.FLASH
STOCK_AP='65a125b69a6cc8dd72a9e63fb5ca2933db82ec0e29a735fe2bfdead382f836ed'
CANCEL,MAY_SHOW,IS_TEXT=0x1084_b90c,0x1083_c800,0x1083_8f40
REMOVED,WAITING,ARRIVING=0x1084_d088,0x1084_4c10,0x1084_7f72
SITES={REMOVED:(CANCEL,'notif_gone_cancel'),WAITING:(MAY_SHOW,'notif_gone_may_show')}
CALLERS={CANCEL:{0x1084_ca72,REMOVED,0x1084_d116},MAY_SHOW:{WAITING,ARRIVING},
         IS_TEXT:{0x1084_41a6,0x1084_a2c4,0x1084_a496,0x1084_a55c}}
PINNED={   # (start, end): the next function's first instruction; SHA-256 of the bytes
    'ANCS event handler':((0x1084_cfd8,0x1084_d350),'5fa8522cc2146281c9cf0f50a1482f772af583b57524d02fda7baf65fcaee24c'),
    'cancel':((0x1084_b90c,0x1084_b930),'e1bd6be74790c8e8d300b9b2d4cdc3cb2232747ade39aa0deab9b4885b4c64c1'),
    '"may this card show"':((0x1083_c800,0x1083_c840),'e1ee0d52e03b91fe80ee3a0da9cfbe1787f472415ce73116cfcd60db6c63d80d'),
    'text test':((0x1083_8f40,0x1083_8f58),'84fe15ca0b0a61c8f31c08a47e5869da2fe096334268275991a42d44f64cf34a'),
    'tryShowNextItem':((0x1084_4ae4,0x1084_4e64),'82b55ad3737210b2a10d98ebcbcfa85bd4152f702d4a627598cd43304a203c4e'),
    'handleIncomingDisplayItem':((0x1084_7c3c,0x1084_8148),'dcf56c247abcd9f37bbd46897c7d315ac693ea19ca5d38718397236a143a37ac'),
    'receive path':((0x1084_a2b0,0x1084_a36c),'ca167557136bf5e6754ac894e3b1ba336fb5edb263ae296f3dbbd13006d3d7c7'),
}
BYTES=(   # (address, bytes, what): the arguments before each call and the use after it
    (0x1084_d048,'022d','cmp r5,#2: the event is Removed'),
    (0x1084_d086,'2046','mov r0,r4: the UID, for the cancel'),
    (0x1084_d08c,'0123','movs r3,#1: the cancel gives no result'),
    (0x1084_4c0a,'204607f11001','mov r0,r4; add.w r1,r7,#0x10: the service and the copy of the first waiting card'),
    (0x1084_4c14,'0346002840f09080','mov r3,r0; cmp r0,#0; bne.w to the display path'),
    (0x1084_a2bc,'08460c46','mov r0,r1; mov r4,r1: the notification, for the text test'),
    (0x1084_a2c8,'20b395f81f11','cbz r0; ldrb.w r1,[r5,#0x11f]: only a text reads the message reply switch'),
    (0x1084_a31e,'214607f10800','mov r1,r4; add.w r0,r7,#8: the notification, copied to the card at r7'),
    (0x1084_7f6e,'21462846','mov r1,r4; mov r0,r5: the arriving card and the service'),
    (0x1084_7f76,'064600284ed1','mov r6,r0; cmp r0,#0; bne to the display path'),
)

def span(image,lo,hi):return image[lo-FLASH:hi-FLASH]
def reach(image,size,targets):
    """{target: {address}} of every 32-bit branch to, and every stored word (any even address) equal to, each target."""
    found={t:set() for t in targets}
    for off in range(0,size-3,2):
        got=H.branch32(image,FLASH+off)
        if got and got[1] in found:found[got[1]].add(FLASH+off)
        word=struct.unpack_from('<I',image,off)[0]&~1
        if word in found:found[word].add(('pointer',FLASH+off))
    return found
def check_stock(stock):
    assert hashlib.sha256(stock).hexdigest()==STOCK_AP,'stock: not the stock 1.0.7.22 AP this test was read on'
    for what,((lo,hi),digest) in PINNED.items():
        assert hashlib.sha256(span(stock,lo,hi)).hexdigest()==digest,'stock: the %s is not the bytes the calls were read on'%what
    for at,want,what in BYTES:
        assert span(stock,at,at+len(want)//2)==bytes.fromhex(want),'stock: at %#x not %s'%(at,what)
    for site,(target,_name) in SITES.items():
        assert H.branch32(stock,site)==('bl',target),'stock: no BL to %#x at %#x'%(target,site)
    found=reach(stock,len(stock),CALLERS)
    assert found==CALLERS,'stock: the callers are not the listed ones: %s'%found
def check_built(stock,image,symbols):
    ours={name:symbols[name] for name in ('notif_gone_cancel','notif_gone_may_show')}
    for what,((lo,hi),_digest) in PINNED.items():
        a,b=bytearray(span(stock,lo,hi)),bytearray(span(image,lo,hi))
        for site in SITES:
            if lo<=site<hi:a[site-lo:site-lo+4]=b[site-lo:site-lo+4]=b'\0'*4
        assert a==b,'the built %s differs from stock outside the two calls'%what
    for site,(_target,name) in SITES.items():
        assert H.branch32(image,site)==('bl',ours[name]),'the call at %#x does not go to %s'%(site,name)
    module=len(stock)-8
    found=reach(image,len(image),[*CALLERS,*ours.values()])
    for target,name in ((CANCEL,'notif_gone_cancel'),(MAY_SHOW,'notif_gone_may_show'),(IS_TEXT,'notif_gone_may_show')):
        lo=ours[name];hi=min(v for v in symbols.values() if v>lo)
        assert lo-FLASH>=module,'%s lies outside the module'%name
        rest=CALLERS[target]-set(SITES)
        mine=found[target]-rest
        assert rest<=found[target] and mine and all(isinstance(a,int) and lo<=a<hi for a in mine),'%#x is not reached from its stock callers and %s only: %s'%(target,name,found[target])
        stockside={a for a in found[lo] if not isinstance(a,int) or a-FLASH<module}
        want={s for s,(_t,n) in SITES.items() if n==name}
        assert stockside==want,'%s is not reached from its calls only: %s'%(name,stockside)
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--zip',type=Path,required=True);parser.add_argument('--stock',type=Path,required=True)
    source=parser.add_mutually_exclusive_group()
    source.add_argument('--llvm-bin',type=Path);source.add_argument('--built',type=Path,help='a plain build of the tree already made (one StrixOS-*.zip and symbols.json)')
    args=parser.parse_args()
    stock=H.ap(args.stock)
    check_stock(stock)
    if args.built:symbols,_runs=H.built_symbols(args.zip.resolve(),args.built.resolve())
    else:symbols,_runs=H.build_symbols(args.zip.resolve(),args.stock.resolve(),args.llvm_bin.resolve() if args.llvm_bin else None)
    check_built(stock,H.ap(args.zip),symbols)
    print('PASS notif gone image (stock 1.0.7.22): the Removed event\'s cancel and the first waiting card\'s "may this card show" go '
          'to notif_gone_cancel %#x and notif_gone_may_show %#x with stock\'s arguments; the %d functions around them are stock outside '
          'those calls, the arriving card\'s call included; nothing else reaches ours'%(symbols['notif_gone_cancel'],symbols['notif_gone_may_show'],len(PINNED)))
    return 0
if __name__=='__main__':sys.exit(main())
