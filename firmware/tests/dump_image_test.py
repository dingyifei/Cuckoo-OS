"""The flash dump and the screenshot in the linked module: what it can call and which addresses it holds. Host only (macOS: xcrun llvm-objdump).

  python3 -I firmware/tests/dump_image_test.py --built <build folder with module.elf and module.bin> [--zip <its ZIP>]

  1. The functions of the seven dump-v1 objects (read from the build folder) lie in the module in one piece, each once, with
     nothing else between them. That piece is the range checked below, so no function of the dump goes unchecked.
  2. Every BL and B.W out of that range goes to a stock address of dump_readonly_test's list, or to the few functions of ours
     that dump_readonly_test lists, and the library routines. There is no indirect call or jump (no blx rN, bx rN other than lr, or write to pc) but the
     compiler's own switch tables (tbb, tbh).
  3. Every 32-bit constant in the range (literal words, movw/movt pairs, immediates) that is an address is the NOR read window's
     base (once), one of the LDR rows (stock's file sender's two; its display's eight, in dump_io_screen only), a callee, or inside the module itself: no peripheral, RAM or other stock address.
  4. From the rest of the module the dump is entered at dump_native_message, dump_native_tick, dump_native_frames (from
     the lock's cover code only) and the range rule's table; stock enters it at dump_hook_select. One exception: the backup refresh's three hash adapters (recovery-v1/target_io.c
     brt_hash_*) use the three MD5 functions, which read no flash.
  5. --zip: the AP in the ZIP ends with this module.bin, and its call site at 0x106a_19a2 goes to dump_hook_select.
The checks are then repeated on altered copies of the listing, which must all be refused."""
from pathlib import Path
import argparse,bisect,importlib.util,re,struct,subprocess,zipfile
FW=Path(__file__).resolve().parents[1];FLASH=0x10190000
s=importlib.util.spec_from_file_location('dump_readonly_test',FW/'tests/dump_readonly_test.py');RO=importlib.util.module_from_spec(s);s.loader.exec_module(RO)
NOR_WINDOW=0x30000000
def run(*a):return subprocess.run([str(x) for x in a],check=True,capture_output=True,text=True).stdout
def listing(elf):
    """[(address, mnemonic, operands)], functions {address: name} and the data words, from the ELF."""
    code=[];names={};words={};at=None
    for line in run('xcrun','llvm-objdump','-d','--no-show-raw-insn','--triple=thumbv8.1m.main-none-eabi',elf).splitlines():
        m=re.match(r'^([0-9a-f]{8}) <(.+)>:$',line)
        if m:names[int(m[1],16)]=m[2];continue
        m=re.match(r'^([0-9a-f]{8}):\s+(\S+)\s*(.*)$',line)
        if m:code.append((int(m[1],16),m[2],re.sub(r'\s*@.*$','',m[3])))
    return code,names
def functions(built):
    """Every function the seven dump-v1 objects define."""
    objects=sorted(built.glob('*-dump-v1-*.o'));assert len(objects)==len(RO.SOURCES),'the build folder holds %d dump objects'%len(objects)
    out=[]
    for o in objects:
        for line in run('xcrun','llvm-objdump','--syms',o).splitlines():
            m=re.match(r'^[0-9a-f]{8} .{6}F \S+\s+[0-9a-f]{8} (?:\.hidden )?(\S+)$',line)
            if m:out.append(m[1])
    assert len(out)>50 and 'tdd_range' in out and 'dump_io_note' in out,'the object listing was not understood'
    return out
def extent(names,made):
    """(first, end): the unbroken run of dump functions around tdd_range. Two objects may have a static of the same name."""
    order=sorted(names);at=[a for a in order if names[a]=='tdd_range'];assert len(at)==1,'tdd_range is not in the module exactly once'
    i=j=order.index(at[0]);made_set=set(made)
    while i and names[order[i-1]] in made_set:i-=1
    while j+1<len(order) and names[order[j+1]] in made_set:j+=1
    assert j+1<len(order),'the module ends inside the dump'
    inside=[names[a] for a in order[i:j+1]]
    for n in made_set:
        assert inside.count(n)<=made.count(n),'%s is in the range more often than in the objects'%n
        assert inside.count(n)==made.count(n) or n not in names.values(),'the dump function %s lies outside the range or is missing from it'%n
    return order[i],order[j+1]
def target(ops):
    m=re.match(r'(?:\w+, )?0x([0-9a-f]+)\b',ops);return int(m[1],16) if m else None
MD5_ENTRIES={'tdd_md5_start','tdd_md5_add','tdd_md5_end'};MD5_CALLERS={'brt_hash_init','brt_hash_update','brt_hash_final'};COVER_CALLERS={'cover_drop','cover_settle'}
def check(code,names,link,whole,base,made):
    order=sorted(names);caller=lambda a:names[order[bisect.bisect_right(order,a)-1]]
    by={}
    for a,n in names.items():by.setdefault(n,[]).append(a)
    one=lambda n:by[n][0] if len(by.get(n,()))==1 else (_ for _ in ()).throw(AssertionError('%s is not in the module exactly once'%n))
    first,end=extent(names,made);ours=sorted(n for a,n in names.items() if first<=a<end)
    allowed={link[n]&~1:n for n in RO.READS if not n.endswith('_ldr')}|{link[n]&~1:n for n in RO.SHARED}
    inside=dict((by[n][0],n) for n in RO.OURS)
    lib={link[n]&~1:n for n in RO.LIBRARY if n in link}|{a:n for a,n in names.items() if RO.library(n)}|{link[n]&~1:n for n in link if RO.library(n)}
    # The linker's own long jumps to the library routines: movw r12, movt r12, bx r12, read here.
    for a,n in names.items():
        m=re.fullmatch(r'__Thumb\w*Thunk_(\w+)',n)
        if m and RO.library(m[1]):
            i=next(i for i,c in enumerate(code) if c[0]==a);(x,y,z)=code[i:i+3];num=lambda c:int(c[2].split('#')[1],0)
            assert (x[1],y[1],z[1:])==('movw','movt',('bx','r12')) and num(y)<<16|num(x)==link[m[1]],'the linker thunk %s'%n
            lib[a]=m[1]
    calls={};pairs={};constants=[];tables=0
    for a,op,ops in code:
        mine=first<=a<end
        if re.match(r'(bl?|b(eq|ne|hs|lo|mi|pl|vs|vc|hi|ls|ge|lt|gt|le)|cbn?z)(\.w|\.n)?$',op):
            t=target(ops);assert t is not None or not mine,'%#x %s %s'%(a,op,ops)
            if mine and not first<=t<end:calls.setdefault(t,[]).append(a)
            if not mine and t is not None and first<=t<end:assert names.get(t) in ('dump_native_message','dump_native_tick') or names.get(t)=='dump_native_frames' and caller(a) in COVER_CALLERS or names.get(t) in MD5_ENTRIES and caller(a) in MD5_CALLERS,'%#x enters the dump at %#x'%(a,t)
        elif mine and op in ('tbb','tbh'):tables+=1
        elif mine:
            assert not (op.startswith('blx') or (op.startswith('bx') and ops!='lr')),'indirect call at %#x: %s %s'%(a,op,ops)
            assert not re.match(r'(pc)\b',ops) or op=='cmp','write to pc at %#x: %s %s'%(a,op,ops)
        if not mine:continue
        m=re.match(r'(\w+), #(0x[0-9a-f]+|\d+)$',ops)
        if op=='movw' and m:pairs[m[1]]=int(m[2],0)
        elif op=='movt' and m:constants.append((a,int(m[2],0)<<16|pairs.get(m[1],0)))
        elif op=='.word':constants.append((a,int(ops,16)))
        else:constants+=[(a,int(v,0)) for v in re.findall(r'#(0x[0-9a-f]+|\d+)\b',ops) if int(v,0)>=RO.FAST_RAM_BASE]
    for t,froms in calls.items():assert t in allowed or t in inside or t in lib,'%#x calls %#x, not on the read-only list'%(froms[0],t)
    missing=[n for a,n in allowed.items() if a not in calls];assert not missing,'never called from the module: %s'%missing
    screen={link[n] for n in RO.READS if n.startswith('stock_lcd_')};windows=0;callees={t|1 for t in allowed}|{t|1 for t in inside}|{link[n] for n in RO.READS}
    for a,v in constants:
        # Stock code also executes from fast RAM. Reject code and Thumb pointers before any data exemptions.
        assert not RO.FAST_RAM_BASE<=(v&~1)<0x133b00,'%#x holds a fast-RAM code address %#x'%(a,v)
        if v==NOR_WINDOW:windows+=1;continue
        assert v not in screen or caller(a)=='dump_io_screen','%#x holds a row of stock\'s display'%a
        if not (0x10000000<=v<0x70000000 or 0xe0000000<=v<0xf0000000):continue   # flash, RAM, flash windows, peripherals, the core's own registers
        if v in callees or base<=v&~1<base+whole:continue
        if v in (0x67452301,0xefcdab89,0x98badcfe,0x1032_5476) or any(v==k for k in MD5):continue
        if v in (0x31514454,0x31524454):continue            # "TDQ1", "TDR1"
        if v in TEXT:continue
        if v in (0x18000000,0x1fffffff) and one('dump_io_hold')<=a<one('dump_io_fast'):continue   # dump_literal's range test, compared with, never read
        if v==0xe8000000 and caller(a)=='screen_literal':continue   # the same test there: minus 0x18000000, added before the compare
        raise AssertionError('%#x holds the address-like constant %#x'%(a,v))
    assert windows==1,'the NOR window appears %d times'%windows
    return dict(start=first,end=end,functions=len(ours),calls={allowed.get(t) or inside.get(t) or lib.get(t):len(f) for t,f in calls.items()},tables=tables,constants=len(constants))
MD5={int(x,16) for x in re.findall(r'0x([0-9a-f]{8})u',(FW/'src/dump-v1/dump_md5.c').read_text())}
# The sources' own string and number constants that a compiler may load as words: four bytes of their text.
SRC=''.join((FW/'src/dump-v1'/n).read_text() for n in ('dump_codec.c','dump_proto.c','dump_list.c','dump_shot.c','dump_proto.h','dump_md5.c','dump_native.c'))
TEXT={struct.unpack('<I',t[i:i+4].encode())[0] for t in re.findall(r'"([ -~]*?)"',SRC) for i in range(len(t)-3) if t.isascii()}|{0xedb88320,0x10000000}
def main():
    p=argparse.ArgumentParser();p.add_argument('--built',type=Path,required=True);p.add_argument('--zip',type=Path);a=p.parse_args()
    link=RO.link_symbols();code,names=listing(a.built/'module.elf');module=(a.built/'module.bin').read_bytes();base=min(names)
    import json;base=int(json.loads((FW/'build-inputs.json').read_text())['moduleVA'],16)
    made=functions(a.built);got=check(code,names,link,len(module),base,made)
    note='no ZIP given'
    if a.zip:
        ap=zipfile.ZipFile(a.zip).read('nuttx_ap.bin');at=0x106a_19a2-FLASH;h,l=struct.unpack_from('<HH',ap,at)
        s=h>>10&1;d=(s<<24|(1^((l>>13&1)^s))<<23|(1^((l>>11&1)^s))<<22|(h&0x3ff)<<12|(l&0x7ff)<<1)-((1<<25) if s else 0)
        hook=[x for x,n in names.items() if n=='dump_hook_select'];assert h&0xf800==0xf000 and l&0xd000==0xd000 and [0x106a_19a2+4+d]==hook,'the call site does not go to dump_hook_select'
        where=ap.find(module);assert where>=0 and where+FLASH==base and ap.find(module,where+1)<0,'the ZIP does not hold this module';note='in the ZIP\'s AP at %#x, hooked at 0x106a_19a2'%base
    # Altered listings: each must be refused.
    inside=next(i for i,(x,op,ops) in enumerate(code) if got['start']<x<got['end'] and op=='bl');x,op,ops=code[inside]
    erase=0x104b_7a4a
    for what,new in (('a call to the NAND erase','0x%x'%erase),('a call to open',hex(0x1090_f588)),):
        refuse(what,code[:inside]+[(x,op,new)]+code[inside+1:],names,link,len(module),base,made)
    for what,ins in (('an indirect call',(x,'blx','r3')),('a jump through a register',(x,'bx','r3')),('a NAND controller address',(x,'.word','0x40198000')),('a RAM address',(x,'.word',hex(0x1975_dd50))),('the erase entry as a constant',(x,'.word',hex(erase|1))),('a second NOR window',(x,'.word','0x30000000')),('a scan buffer',(x,'.word','0x201f1d40')),('a row of stock\'s display outside dump_io_screen',(x,'.word','0x%x'%link['stock_lcd_main_ldr']))):
        refuse(what,code[:inside]+[ins]+code[inside:],names,link,len(module),base,made)
    # A data pointer can escape through a callback without a direct call in the dump.
    for what,ins in (('fast-RAM word',[(x,'.word','0x12dae1')]),
                     ('fast-RAM movw/movt',[(x,'movw','r0, #0xdae1'),(x,'movt','r0, #0x12')])):
        refuse(what,code[:inside]+ins+code[inside:],names,link,len(module),base,made)
    # Entries from outside: the MD5 exception holds for its three callers only, and gives them no other entry.
    at={n:x for x,n in names.items()}
    def outside(n):
        stop=min(y for y in names if y>at[n]);return next(k for k,(y,op,ops) in enumerate(code) if at[n]<=y<stop and op=='bl')
    for what,n,to in (('MD5 called from the lock','lock_native_open','tdd_md5_add'),('a NOR read from a hash adapter','brt_hash_update','dump_io_nor'),('the gate from a hash adapter','brt_hash_update','dump_io_gate'),('the display\'s words from a hash adapter','brt_hash_update','dump_native_frames')):
        k=outside(n);refuse(what,code[:k]+[(code[k][0],'bl','0x%x'%at[to])]+code[k+1:],names,link,len(module),base,made)
    # The range itself: a dump function elsewhere, a stranger between them, and a call changed in each single function.
    by={n:x for x,n in names.items() if got['start']<=x<got['end']};far=max(names)
    for n in ('temperature','dump_io_note','tdd_range'):
        refuse(n+' outside the range',code,{**{x:m for x,m in names.items() if x!=by[n]},far:n},link,len(module),base,made)
    refuse('a function that is not the dump\'s inside the range',code,{**names,by['temperature']:'port_stranger'},link,len(module),base,made)
    changed=0
    for x,n in names.items():
        if not got['start']<=x<got['end']:continue
        stop=min(y for y in names if y>x);k=next((k for k,(y,op,ops) in enumerate(code) if x<=y<stop and op=='bl'),None)
        if k is not None:refuse('an erase call in '+n,code[:k]+[(code[k][0],'bl','0x%x'%erase)]+code[k+1:],names,link,len(module),base,made);changed+=1
    print('PASS dump image: %#x..%#x, %d functions, %d switch tables, no indirect call; calls out: %s; %d constants, none a write entry, peripheral or RAM address; %s; %d altered listings refused'%(got['start'],got['end'],got['functions'],got['tables'],' '.join('%s x%d'%(k,v) for k,v in sorted(got['calls'].items())),got['constants'],note,refuse.count))
def refuse(what,code,names,link,n,base,made):
    try:check(code,names,link,n,base,made)
    except AssertionError:refuse.count+=1;return
    raise SystemExit('FAIL: not refused: '+what)
refuse.count=0
if __name__=='__main__':main()
