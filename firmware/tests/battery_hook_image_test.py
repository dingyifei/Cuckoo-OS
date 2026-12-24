"""TMG19 charge hold: the keep-alive hook as built, read from the AP image of a firmware ZIP (not from trampolines.S).

The source-level check (battery_readonly_test.py check 4) reads trampolines.S and build-inputs.json. This one decodes the
shipped bytes, so it also covers what the assembler and linker made of them.

Symbols: the test builds the tree once into a scratch directory (build.py, a plain build, about 10 s), requires that
build to be the given ZIP byte for byte, and takes the module's addresses from that build's symbols.json and its code
and data runs from that build's module.elf. So the names below belong to exactly the bytes under test. The build runs in the pinned toolchain container (toolchain/run.sh, which
needs Docker); --llvm-bin runs it on the host with that toolchain instead. --built DIR uses a plain build the caller
already made (the gate's fw-build directory: one StrixOS-*.zip, its symbols.json and module.elf) in place of a new one, and requires
that build to be the given ZIP byte for byte in the same way.

Checks:
  1. the gauge worker's call: BL at 0x1078_fa06 -> the keep-alive entry 0x1061_ccf0 (stock, unchanged);
  2. the entry: B.W at 0x1061_ccf0 -> hold_hook_keepalive;
  3. the hook: push {r0-r4,lr}; BL -> battery_hold_skip; cmp r0,#0; pop.w {r0-r4,lr}; bne to the skip path;
     B.W -> stock_keepalive; skip path movs r0,#0; bx lr;
  4. stock_keepalive: the four relocated stock bytes f0b5 83b0, then B.W -> 0x1061_ccf4 (the keep-alive's third
     instruction);
  5. battery_hold_skip is the only caller of tbl_keepalive (TMG20: the manual hold and the charge limit together);
  6. nothing else in the image reaches the entry, the resume point, the hook, battery_hold_skip, stock_keepalive or
     tbl_keepalive: the scan decodes BL, BLX, B.W (T4), B<c>.W (T3), the 16-bit B (T2) and B<c> (T1), CBZ and CBNZ, and
     reads every aligned word for a stored pointer to one of them (with or without the Thumb bit). It decodes at every
     halfword of the stock part of the image and of the data runs inside the module's .text (the relocated stock bytes
     of the trampolines run as code); in the module's code runs it decodes at each instruction start, walked from the
     build's ARM mapping symbols ($t, $d in module.elf), so the second half of a 32-bit instruction is not read as a
     16-bit branch; the module's .rodata is data and is read for stored pointers only (TMG21's longer .text moved
     .rodata strings and trampoline encodings so that three such non-instructions decoded as branches into the path).
  7. TMG20's report: the BL at the opcode-1 Batt Report (0x1065_27a0) goes to battery_report_batt (stock: to the
     battery-level getter 0x1065_0a40), followed by stock's mov r9,r0 in both images; battery_report_batt calls the
     getter once and tbl_report once; the getter's other six stock callers are unchanged and nothing else calls it;
     nothing else reaches battery_report_batt or tbl_report (branch or stored pointer).
It also checks that the stock image has f0b5 83b0 at the entry and the same BL at 0x1078_fa06. No pins are checked and
nothing touches a device.

  python3 -I firmware/tests/battery_hook_image_test.py --zip <firmware ZIP> --stock <stock 1.0.6.11 ZIP> [--llvm-bin DIR | --built DIR]
"""
from pathlib import Path
import argparse,json,struct,subprocess,sys,tempfile,zipfile
FW=Path(__file__).resolve().parents[1]
FLASH=0x1019_0000
# Per stock base (build-inputs.json stockBase). 1.0.7.22: from capstone decodes of both
# images: the keep-alive, its one caller (the worker, same body but two log line numbers) and the getter are the same code.
STOCK_SITES={
 # base: (keep-alive entry, its third instruction, the worker's BL, the Batt Report call, the getter)
 '1.0.6.11':(0x1061_ccf0,0x1061_ccf4,0x1078_fa06,0x1065_27a0,0x1065_0a40),
 '1.0.7.22':(0x1067_5bf4,0x1067_5bf8,0x1088_620a,0x1089_9778,0x1089_80b8),
}
def stock_base():
    base=json.loads((FW/'build-inputs.json').read_text()).get('stockBase')
    assert base in STOCK_SITES,'battery_hook_image_test: no stock sites for stockBase %r'%(base,)
    return base
ENTRY,RESUME,CALLER,REPORT_SITE,GETTER=STOCK_SITES[stock_base()]
# ENTRY: keep-alive entry; RESUME: its third instruction, where stock_keepalive goes back; CALLER: the gauge worker's BL
# to the keep-alive; REPORT_SITE: TMG20, the opcode-1 Batt Report's call of the battery-level getter;
# GETTER: the getter (batt_shown_level)
RELOCATED=bytes.fromhex('f0b583b0')   # push {r4-r7,lr}; sub sp,#0xc (both bases)
MOV_R9_R0=0x4681         # the instruction after the call in stock: mov r9,r0

def ap(zip_path):
    with zipfile.ZipFile(zip_path) as z:return z.read('nuttx_ap.bin')
def half(image,addr):return struct.unpack_from('<H',image,addr-FLASH)[0]
def sx(value,bits):return value-(1<<bits) if value>>(bits-1)&1 else value
def branch32(image,addr):
    """A Thumb-2 BL, BLX, B.W (T4) or B<c>.W (T3) at addr: (kind, target), or None."""
    h1,h2=half(image,addr),half(image,addr+2)
    if h1>>11!=0b11110 or not h2>>15:return None
    s=h1>>10&1;j1=h2>>13&1;j2=h2>>11&1
    kind={0b1101:'bl',0b1100:'blx',0b1001:'b.w'}.get(h2>>12&0b1101)   # T4 forms: BL 11x1, BLX 11x0, B.W 10x1
    if kind:
        i1=1-(j1^s);i2=1-(j2^s)
        target=addr+4+sx((s<<24)|(i1<<23)|(i2<<22)|((h1&0x3ff)<<12)|((h2&0x7ff)<<1),25)
        return kind,(target&~3 if kind=='blx' else target)
    if h2>>14&1 or (h1>>6&0xf)>=0b1110:return None   # T3 B<c>.W: 10x0 with a real condition
    return 'b<c>.w',addr+4+sx((s<<20)|(j2<<19)|(j1<<18)|((h1&0x3f)<<12)|((h2&0x7ff)<<1),21)
def branch16(image,addr):
    """A 16-bit B (T2), B<c> (T1), CBZ or CBNZ at addr: (kind, target), or None."""
    h=half(image,addr)
    if h>>11==0b11100:return 'b',addr+4+sx((h&0x7ff)<<1,12)
    if h>>12==0b1101 and (h>>8&0xf)<0b1110:return 'b<c>',addr+4+sx((h&0xff)<<1,9)
    if h&0xf500==0xb100:return 'cbz',addr+4+((h>>9&1)<<6|(h>>3&0x1f)<<1)
    return None
def expect_branch(image,addr,kind,what):
    got=branch32(image,addr)
    assert got and got[0]==kind,'%s: no %s at %#x (%s)'%(what,kind,addr,image[addr-FLASH:addr-FLASH+4].hex())
    return got[1]
def build_symbols(tree_zip,stock_zip,llvm):
    """Builds the tree once (in the toolchain container when llvm is None); the build must be the given ZIP byte for
    byte. Returns its symbols.json and its module.elf runs (mapping())."""
    with tempfile.TemporaryDirectory(prefix='tmg19-hook-image-') as tmp:
        out=Path(tmp)/'build'
        if llvm:cmd=[sys.executable,'-I',str(FW/'build.py'),'--stock',str(stock_zip),'--llvm-bin',str(llvm),'--out',str(out)]
        else:cmd=['bash',str(FW/'toolchain/run.sh'),'--ro',str(stock_zip),'--rw',tmp,'--',
                  'python3','-I',str(FW/'build.py'),'--stock',str(stock_zip),'--llvm-bin','/opt/llvm/bin','--out',str(out)]
        r=subprocess.run(cmd,capture_output=True,text=True)
        assert r.returncode==0,'the tree does not build: '+r.stdout[-2000:]+r.stderr[-2000:]
        return built_symbols(tree_zip,out)   # (symbols, mapping) of that build
def built_symbols(tree_zip,out):
    """The symbols.json and the module.elf runs (mapping()) of the plain build in out, whose one ZIP must be the given
    ZIP byte for byte."""
    zips=sorted(out.glob('StrixOS-*.zip'))
    assert len(zips)==1,'expected one ZIP from the tree build in %s'%out
    assert zips[0].read_bytes()==Path(tree_zip).read_bytes(),'the tree does not build the given ZIP, so its symbols do not describe it'
    return {k:v&~1 for k,v in json.loads((out/'symbols.json').read_text()).items()},mapping(out/'module.elf')
def mapping(elf):
    """The module's .text and .rodata ranges and the .text code and data runs, from module.elf's ARM mapping symbols
    ($t starts Thumb code, $d starts data; ELF for the Arm Architecture, mapping symbols): ((text_lo, text_hi),
    (rodata_lo, rodata_hi), [(start, end, 't' or 'd')])."""
    b=Path(elf).read_bytes()
    assert b[:4]==b'\x7fELF' and b[4]==1 and b[5]==1,'module.elf is not a 32-bit little-endian ELF'
    shoff,=struct.unpack_from('<I',b,0x20);shentsize,shnum,shstrndx=struct.unpack_from('<HHH',b,0x2e)
    sh=[struct.unpack_from('<10I',b,shoff+i*shentsize) for i in range(shnum)]
    cstr=lambda table,off:b[table[4]+off:b.index(b'\0',table[4]+off)].decode()
    index={cstr(sh[shstrndx],h[0]):i for i,h in enumerate(sh)}
    assert '.text' in index and '.rodata' in index and '.symtab' in index,'module.elf lacks .text, .rodata or .symtab'
    text,rodata,symtab=sh[index['.text']],sh[index['.rodata']],sh[index['.symtab']]
    marks={}
    for i in range(symtab[5]//16):
        name,value,_,_,_,shndx=struct.unpack_from('<IIIBBH',b,symtab[4]+i*16)
        n=cstr(sh[symtab[6]],name)
        if n[:2] in ('$t','$d','$a') and n[2:3] in ('','.'):
            assert n[:2]!='$a','module.elf has Arm (not Thumb) code at %#x'%value
            if shndx==index['.text']:marks[value]=n[1]
    t=(text[3],text[3]+text[5])
    starts=sorted(marks)
    assert starts and starts[0]==t[0] and marks[starts[0]]=='t','module .text does not start with a $t mapping symbol'
    runs=[(a,(starts[i+1] if i+1<len(starts) else t[1]),marks[a]) for i,a in enumerate(starts)]
    return t,(rodata[3],rodata[3]+rodata[5]),runs
def check(tree_zip,stock_zip,symbols,runs):
    image,stock=ap(tree_zip),ap(stock_zip)
    module=(FLASH+len(stock)-8,FLASH+len(image)-8)   # the module is appended before the 8-byte trailer
    in_module=lambda a:module[0]<=a<module[1]
    text,rodata,code_runs=runs
    assert text[0]==module[0] and text[1]<=rodata[0] and rodata[1]<=module[1],'module.elf sections do not match the module in the image'
    # Where branches are decoded (check 6): every halfword outside the module and in .text data runs; each instruction
    # start of .text code runs (a 32-bit instruction's first halfword is 0b11101, 0b11110 or 0b11111 in its top bits);
    # nowhere in .rodata.
    starts=set();data_runs=[]
    for lo,hi,kind in code_runs:
        if kind=='d':data_runs.append((lo,hi));continue
        a=lo
        while a<hi:
            starts.add(a);a+=4 if half(image,a)>>11 in (0b11101,0b11110,0b11111) else 2
        assert a==hi,'a 32-bit instruction runs past the code run that ends at %#x'%hi
    decodes=lambda a:not in_module(a) or a in starts or any(lo<=a<hi for lo,hi in data_runs)
    names=('hold_hook_keepalive','battery_hold_skip','stock_keepalive','tbl_keepalive','battery_report_batt','tbl_report')
    missing=[n for n in names if n not in symbols]
    assert not missing,'symbols.json lacks %s'%missing
    hook,decide,keep,tbh,report,trep=(symbols[n] for n in names)
    assert all(in_module(a) for a in (hook,decide,keep,tbh,report,trep)),'a hook symbol lies outside the module'
    assert stock[ENTRY-FLASH:ENTRY-FLASH+4]==RELOCATED,'stock: the keep-alive entry is not f0b583b0'
    assert branch32(stock,CALLER)==('bl',ENTRY),'stock: no BL to the keep-alive at %#x'%CALLER
    # 1. the worker's call
    assert expect_branch(image,CALLER,'bl','worker call')==ENTRY,'the worker no longer calls the keep-alive entry'
    # 2. the entry trampoline
    assert expect_branch(image,ENTRY,'b.w','entry trampoline')==hook,'the entry does not branch to hold_hook_keepalive'
    # 3. the hook
    assert half(image,hook)==0xb51f,'hook: not push {r0-r4,lr}'
    assert expect_branch(image,hook+2,'bl','hook decision call')==decide,'hook: the BL does not go to battery_hold_skip'
    assert half(image,hook+6)==0x2800,'hook: not cmp r0,#0'
    assert (half(image,hook+8),half(image,hook+10))==(0xe8bd,0x401f),'hook: not pop.w {r0-r4,lr}'
    assert branch16(image,hook+12)==('b<c>',hook+18) and half(image,hook+12)>>8==0xd1,'hook: not bne to the skip path'
    assert expect_branch(image,hook+14,'b.w','hook branch to stock_keepalive')==keep,'hook: the B.W does not go to stock_keepalive'
    assert (half(image,hook+18),half(image,hook+20))==(0x2000,0x4770),'hook: the skip path is not movs r0,#0; bx lr'
    # 4. stock_keepalive
    assert image[keep-FLASH:keep-FLASH+4]==RELOCATED,'stock_keepalive does not replay f0b583b0'
    assert expect_branch(image,keep+4,'b.w','stock_keepalive return')==RESUME,'stock_keepalive does not go back to %#x'%RESUME
    # 7, the stock side: the report site and its neighbour
    assert branch32(stock,REPORT_SITE)==('bl',GETTER) and half(stock,REPORT_SITE+4)==MOV_R9_R0,'stock: the Batt Report call is not bl %#x; mov r9,r0'%GETTER
    assert expect_branch(image,REPORT_SITE,'bl','report call')==report and half(image,REPORT_SITE+4)==MOV_R9_R0,'the Batt Report call does not go to battery_report_batt'
    stock_getter_calls={FLASH+o for o in range(0,len(stock)-11,2) if branch32(stock,FLASH+o) in (('bl',GETTER),('b.w',GETTER))}
    # 5 and 6. every way in
    end_of=lambda start:min([v for v in symbols.values() if v>start]+[module[1]])
    decide_end,report_end=end_of(decide),end_of(report)
    watched={ENTRY:'the keep-alive entry',RESUME:'the resume point',hook:'hold_hook_keepalive',decide:'battery_hold_skip',keep:'stock_keepalive',tbh:'tbl_keepalive',
             report:'battery_report_batt',trep:'tbl_report',GETTER:'the battery-level getter'}
    allowed={(CALLER,ENTRY),(ENTRY,hook),(hook+2,decide),(hook+14,keep),(keep+4,RESUME),(REPORT_SITE,report)}
    allowed|={(a,GETTER) for a in stock_getter_calls-{REPORT_SITE}}   # stock's other callers, unchanged
    found=set();tbh_callers=set();getter_calls=set();trep_calls=set()
    end=len(image)-8
    for off in range(0,end-3,2):
        a=FLASH+off
        for got in ((branch32(image,a),branch16(image,a)) if decodes(a) else ()):
            # Stock's own bytes, unchanged, can't be a branch into our module: it lies past the end of the stock image. Two halves of
            # neighbouring stock instructions can still read as one.
            if got and got[1]>=FLASH+len(stock) and stock[off:off+4]==image[off:off+4]:continue
            if got and got[1] in watched:
                if got[1]==tbh and decide<=a<decide_end and got[0] in ('bl','b.w'):tbh_callers.add(a)
                elif got[1]==GETTER and report<=a<report_end and got[0]=='bl':getter_calls.add(a)
                elif got[1]==trep and report<=a<report_end and got[0] in ('bl','b.w'):trep_calls.add(a)
                else:found.add((a,got[1]))
        if off%4==0:
            word=struct.unpack_from('<I',image,off)[0]
            if word&~1 in watched and not (word&~1==GETTER and stock[off:off+4]==image[off:off+4]):found.add((a,'pointer',word&~1))   # a getter pointer stock has too is stock's
    extra=sorted(f for f in found if f not in allowed)
    assert not extra,'other ways into the hook path: '+', '.join('%#x -> %s%s'%(f[0],'stored pointer to ' if len(f)==3 else '',watched[f[-1]]) for f in extra)
    assert allowed<=found,'branch scan missed %s'%sorted(allowed-found)
    assert len(tbh_callers)==1,'battery_hold_skip calls tbl_keepalive %d times, expected once'%len(tbh_callers)
    assert len(getter_calls)==1 and len(trep_calls)==1,'battery_report_batt calls the getter %d and tbl_report %d times, expected once each'%(len(getter_calls),len(trep_calls))
    assert len(stock_getter_calls)==7,'stock has %d calls of the getter, expected 7 (R5.2)'%len(stock_getter_calls)
    return hook,decide,keep,report
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--zip',type=Path,required=True);parser.add_argument('--stock',type=Path,required=True)
    source=parser.add_mutually_exclusive_group()
    source.add_argument('--llvm-bin',type=Path);source.add_argument('--built',type=Path,help='a plain build of the tree already made (one StrixOS-*.zip and symbols.json)')
    args=parser.parse_args()
    assert args.llvm_bin is None or args.llvm_bin.is_dir(),'--llvm-bin: no such directory'
    assert args.built is None or args.built.is_dir(),'--built: no such directory'
    if args.built:symbols,runs=built_symbols(args.zip.resolve(),args.built.resolve())
    else:symbols,runs=build_symbols(args.zip.resolve(),args.stock.resolve(),args.llvm_bin.resolve() if args.llvm_bin else None)
    hook,decide,keep,report=check(args.zip,args.stock,symbols,runs)
    print('PASS battery hook image: worker BL %#x -> %#x; entry B.W -> hold_hook_keepalive %#x; hook BL -> battery_hold_skip %#x, B.W -> stock_keepalive %#x; '
          'stock_keepalive replays f0b583b0 and B.W -> %#x; battery_hold_skip is tbl_keepalive\'s only caller; no other branch (32- or 16-bit; every stock halfword, the module\'s instruction starts by its mapping symbols) or stored pointer into the path; '
          'the Batt Report BL %#x -> battery_report_batt %#x, which calls the getter and tbl_report once each; the getter\'s six other stock callers unchanged; '
          'symbols from a %s equal to the ZIP'%(CALLER,ENTRY,hook,decide,keep,RESUME,REPORT_SITE,report,'build of the tree (%s)'%args.built if args.built else 'rebuild'))
if __name__=='__main__':main()
