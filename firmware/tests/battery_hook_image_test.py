"""TMG19 charge hold: the keep-alive hook as built, read from the AP image of a firmware ZIP (not from trampolines.S).

The source-level check (battery_readonly_test.py check 4) reads trampolines.S and build-inputs.json. This one decodes the
shipped bytes, so it also covers what the assembler and linker made of them. It checks the five branches of the hook:
  1. the gauge worker's call: BL at 0x1078_fa06 -> the keep-alive entry 0x1061_ccf0 (stock, unchanged);
  2. the entry: B.W at 0x1061_ccf0 -> the hook, which lies in the module (appended after the stock image);
  3. the hook: push {r0-r4,lr}; BL -> the decision function (in the module); cmp r0,#0; pop.w {r0-r4,lr}; bne to the
     skip path; B.W -> stock_keepalive (in the module); skip path movs r0,#0; bx lr;
  4. stock_keepalive: the four relocated stock bytes f0b5 83b0, then B.W -> 0x1061_ccf4 (the keep-alive's third
     instruction);
  5. nothing else in the image branches (BL, BLX, B.W, at any halfword) to the entry, the hook, the decision function,
     stock_keepalive or 0x1061_ccf4.
It also checks that the stock image has f0b5 83b0 at the entry and the same BL at 0x1078_fa06, so the addresses are
the right ones for this base. No pins are checked and nothing touches a device.

  python3 -I firmware/tests/battery_hook_image_test.py --zip <firmware ZIP> --stock <stock 1.0.6.11 ZIP>
"""
from pathlib import Path
import argparse,struct,zipfile
FLASH=0x1019_0000
ENTRY=0x1061_ccf0        # keep-alive entry (stock 1.0.6.11)
RESUME=0x1061_ccf4       # its third instruction, where stock_keepalive goes back
CALLER=0x1078_fa06       # the gauge worker's BL to the keep-alive
RELOCATED=bytes.fromhex('f0b583b0')   # push {r4-r7,lr}; sub sp,#0xc

def ap(zip_path):
    with zipfile.ZipFile(zip_path) as z:return z.read('nuttx_ap.bin')
def half(image,addr):return struct.unpack_from('<H',image,addr-FLASH)[0]
def branch32(image,addr):
    """Decodes a Thumb-2 BL, BLX or B.W (encoding T4) at addr: (kind, target), or None."""
    h1,h2=half(image,addr),half(image,addr+2)
    if h1>>11!=0b11110:return None
    op=h2>>12&0b1101
    if op==0b1101:kind='bl'
    elif op==0b1100:kind='blx'
    elif op==0b1001:kind='b.w'
    else:return None
    s=h1>>10&1;j1=h2>>13&1;j2=h2>>11&1
    i1=1-(j1^s);i2=1-(j2^s)
    imm=(s<<24)|(i1<<23)|(i2<<22)|((h1&0x3ff)<<12)|((h2&0x7ff)<<1)
    if s:imm-=1<<25
    target=addr+4+imm
    if kind=='blx':target&=~3
    return kind,target
def expect_branch(image,addr,kind,what):
    got=branch32(image,addr)
    assert got and got[0]==kind,'%s: no %s at %#x (%s)'%(what,kind,addr,image[addr-FLASH:addr-FLASH+4].hex())
    return got[1]
def check(tree_zip,stock_zip):
    image,stock=ap(tree_zip),ap(stock_zip)
    module=(FLASH+len(stock)-8,FLASH+len(image)-8)   # the module is appended before the 8-byte trailer
    in_module=lambda a:module[0]<=a<module[1]
    assert stock[ENTRY-FLASH:ENTRY-FLASH+4]==RELOCATED,'stock: the keep-alive entry is not f0b583b0'
    assert branch32(stock,CALLER)==('bl',ENTRY),'stock: no BL to the keep-alive at %#x'%CALLER
    # 1. the worker's call
    assert expect_branch(image,CALLER,'bl','worker call')==ENTRY,'the worker no longer calls the keep-alive entry'
    # 2. the entry trampoline
    hook=expect_branch(image,ENTRY,'b.w','entry trampoline')
    assert in_module(hook) and not hook&1,'the entry branches to %#x, outside the module'%hook
    # 3. the hook
    assert half(image,hook)==0xb51f,'hook: not push {r0-r4,lr}'
    decide=expect_branch(image,hook+2,'bl','hook decision call')
    assert in_module(decide) and decide!=hook,'hook: the decision call goes to %#x'%decide
    assert half(image,hook+6)==0x2800,'hook: not cmp r0,#0'
    assert (half(image,hook+8),half(image,hook+10))==(0xe8bd,0x401f),'hook: not pop.w {r0-r4,lr}'
    bne=half(image,hook+12)
    assert bne>>8==0xd1,'hook: not bne'
    skip=hook+12+4+((bne&0xff)-(0x100 if bne&0x80 else 0))*2
    stock_keepalive=expect_branch(image,hook+14,'b.w','hook branch to stock_keepalive')
    assert in_module(stock_keepalive) and stock_keepalive not in (hook,decide),'hook: stock_keepalive at %#x'%stock_keepalive
    assert skip==hook+18 and (half(image,skip),half(image,skip+2))==(0x2000,0x4770),'hook: the skip path is not movs r0,#0; bx lr'
    # 4. stock_keepalive
    assert image[stock_keepalive-FLASH:stock_keepalive-FLASH+4]==RELOCATED,'stock_keepalive does not replay f0b583b0'
    assert expect_branch(image,stock_keepalive+4,'b.w','stock_keepalive return')==RESUME,'stock_keepalive does not go back to %#x'%RESUME
    # 5. no other way in
    watched={ENTRY:'the keep-alive entry',hook:'the hook',decide:'the decision function',stock_keepalive:'stock_keepalive',RESUME:'the resume point'}
    allowed={(CALLER,ENTRY),(ENTRY,hook),(hook+2,decide),(hook+14,stock_keepalive),(stock_keepalive+4,RESUME)}
    found=set()
    for off in range(0,len(image)-8-3,2):
        got=branch32(image,FLASH+off)
        if got and got[1] in watched:found.add((FLASH+off,got[1]))
    extra=found-allowed
    assert not extra,'other branches into the hook path: '+', '.join('%#x -> %s'%(a,watched[t]) for a,t in sorted(extra))
    assert allowed<=found,'branch scan missed %s'%sorted(allowed-found)
    return hook,decide,stock_keepalive
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--zip',type=Path,required=True);parser.add_argument('--stock',type=Path,required=True)
    args=parser.parse_args()
    hook,decide,stock_keepalive=check(args.zip,args.stock)
    print('PASS battery hook image: worker BL %#x -> %#x; entry B.W -> hook %#x; hook BL -> %#x, B.W -> stock_keepalive %#x; '
          'stock_keepalive replays f0b583b0 and B.W -> %#x; no other branch into the path'%(CALLER,ENTRY,hook,decide,stock_keepalive,RESUME))
if __name__=='__main__':main()
