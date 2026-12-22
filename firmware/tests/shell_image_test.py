"""The glasses shell in the linked module: what it can call and which addresses it holds. Host only (macOS: xcrun llvm-objdump).

  python3 -I firmware/tests/shell_image_test.py --built <build folder with module.elf, module.bin and the objects> [--zip <its ZIP>]

  1. The functions of the three shell-v1 objects (read from the build folder) lie in the module in one piece, each once,
     with nothing else between them. That piece is the range checked below.
  2. Every BL and B.W out of the range goes to a stock read of shell_readonly_test's list (READS, SHARED), to one of the
     module functions it lists (OURS), or to the library. There is no indirect call or jump (no blx rN, bx rN other than lr,
     or write to pc) but the compiler's own switch tables (tbb, tbh).
  3. Every 32-bit constant in the range (literal words, movw/movt pairs, immediates) that is an address is
     TSH_PEEK_CHIP_ID (0x40080000), a callee, inside the module, or four bytes of the shell's own string literals, the
     release label or its CRC polynomial: no other peripheral, RAM, flash or stock address. 0x40080000 is held only by shell_io_chip_id (its
     one load, which must be its only load through a register), run_request (the compare that selects it) and command
     (the text it prints; the compiler may inline command into shell_job). A movt's low half is the value its register
     was last given by movw or a mov of an immediate; any other write to the register forgets it.
  4. From the rest of the module the shell is entered at shell_native_message and shell_native_tick only (job_entry is
     handed to stock's queue as a pointer, never called from the module).
  5. The module holds the tree's release label (firmware/RELEASE) as a string: the version command answers it.
  6. --zip: the AP in the ZIP ends with this module.bin.
The checks are then repeated on altered copies of the listing, which must all be refused."""
from pathlib import Path
import argparse,bisect,importlib.util,json,re,struct,subprocess,zipfile
FW=Path(__file__).resolve().parents[1];FLASH=0x10190000
s=importlib.util.spec_from_file_location('shell_readonly_test',FW/'tests/shell_readonly_test.py');RO=importlib.util.module_from_spec(s);s.loader.exec_module(RO)
CHIP_ID=0x4008_0000;CHIP_HOLDERS={'shell_io_chip_id','run_request','command','shell_job'}   # command may be inlined into shell_job
ENTRIES={'shell_native_message','shell_native_tick'}
def run(*a):return subprocess.run([str(x) for x in a],check=True,capture_output=True,text=True).stdout
def listing(elf):
    """[(address, mnemonic, operands)] and the functions {address: name}, from the ELF."""
    code=[];names={}
    for line in run('xcrun','llvm-objdump','-d','--no-show-raw-insn','--triple=thumbv8.1m.main-none-eabi',elf).splitlines():
        m=re.match(r'^([0-9a-f]{8}) <(.+)>:$',line)
        if m:names[int(m[1],16)]=m[2];continue
        m=re.match(r'^([0-9a-f]{8}):\s+(\S+)\s*(.*)$',line)
        if m:code.append((int(m[1],16),m[2],re.sub(r'\s*@.*$','',m[3])))
    return code,names
def functions(built):
    """Every function the three shell-v1 objects define."""
    objects=sorted(built.glob('*-shell-v1-*.o'));assert len(objects)==len(RO.SOURCES),'the build folder holds %d shell objects'%len(objects)
    out=[]
    for o in objects:
        for line in run('xcrun','llvm-objdump','--syms',o).splitlines():
            m=re.match(r'^[0-9a-f]{8} .{6}F \S+\s+[0-9a-f]{8} (?:\.hidden )?(\S+)$',line)
            if m:out.append(m[1])
    # Only global names: the compiler may inline a static one (command goes into shell_job in the real build).
    assert len(out)>40 and {'tsh_crc','shell_io_chip_id','shell_job','shell_request'}<=set(out),'the object listing was not understood'
    return out
def extent(names,made):
    """(first, end): the unbroken run of shell functions around tsh_crc."""
    order=sorted(names);at=[a for a in order if names[a]=='tsh_crc'];assert len(at)==1,'tsh_crc is not in the module exactly once'
    i=j=order.index(at[0]);made_set=set(made)
    while i and names[order[i-1]] in made_set:i-=1
    while j+1<len(order) and names[order[j+1]] in made_set:j+=1
    inside=[names[a] for a in order[i:j+1]]
    for n in made_set:
        assert inside.count(n)<=made.count(n),'%s is in the range more often than in the objects'%n
        assert inside.count(n)==made.count(n),'the shell function %s lies outside the range or is missing from it'%n
    return order[i],(order[j+1] if j+1<len(order) else None)
def target(ops):
    m=re.match(r'(?:\w+, )?0x([0-9a-f]+)\b',ops);return int(m[1],16) if m else None
def check(code,names,link,whole,base,made):
    order=sorted(names);owner=lambda a:names[order[bisect.bisect_right(order,a)-1]]
    by={}
    for a,n in names.items():by.setdefault(n,[]).append(a)
    first,end=extent(names,made);end=end if end is not None else base+whole
    allowed={link[n]&~1:n for n in RO.READS}|{link[n]&~1:n for n in RO.SHARED}
    ours={}
    for n in RO.OURS:assert len(by.get(n,()))==1,'%s is not in the module exactly once'%n;ours[by[n][0]]=n
    lib={link[n]&~1:n for n in RO.LIBRARY if n in link}|{a:n for a,n in names.items() if RO.library(n)}|{link[n]&~1:n for n in link if RO.library(n)}
    for a,n in names.items():   # the linker's own long jumps to the library: movw r12, movt r12, bx r12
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
            if not mine and t is not None and first<=t<end:assert names.get(t) in ENTRIES,'%#x (%s) enters the shell at %#x'%(a,owner(a),t)
        elif mine and op in ('tbb','tbh'):tables+=1
        elif mine:
            assert not (op.startswith('blx') or (op.startswith('bx') and ops!='lr')),'indirect call at %#x: %s %s'%(a,op,ops)
            assert not re.match(r'(pc)\b',ops) or op=='cmp','write to pc at %#x: %s %s'%(a,op,ops)
        if not mine:continue
        m=re.match(r'(\w+), #(0x[0-9a-f]+|\d+)$',ops);dest=re.match(r'(r\d+|lr|ip)\b',ops)
        if op=='movt' and m:constants.append((a,int(m[2],0)<<16|pairs.get(m[1],0)&0xffff));pairs.pop(m[1],None)
        elif op=='.word':constants.append((a,int(ops,16)))
        else:
            constants+=[(a,int(v,0)) for v in re.findall(r'#(0x[0-9a-f]+|\d+)\b',ops) if int(v,0)>=RO.RO.FAST_RAM_BASE]
            if op in ('movw','mov','movs','mov.w','movs.w') and m:pairs[m[1]]=int(m[2],0)
            elif dest:pairs.pop(dest[1],None)
    for t,froms in calls.items():assert t in allowed or t in ours or t in lib,'%#x calls %#x, not on the read-only list'%(froms[0],t)
    missing=[n for a,n in list(allowed.items())+list(ours.items()) if a not in calls];assert not missing,'never called from the shell: %s'%missing
    callees={t|1 for t in allowed}|{t|1 for t in ours}
    holders=set()
    for a,v in constants:
        assert not RO.RO.FAST_RAM_BASE<=(v&~1)<0x133b00,'%#x holds a fast-RAM code address %#x'%(a,v)
        if v==CHIP_ID:holders.add(owner(a));continue
        if not (0x10000000<=v<0x70000000 or 0xe0000000<=v<0xf0000000):continue   # flash, RAM, flash windows, peripherals, the core's own registers
        if v in callees or base<=v&~1<base+whole:continue
        if v in TEXT:continue
        raise AssertionError('%#x (%s) holds the address-like constant %#x'%(a,owner(a),v))
    assert 'shell_io_chip_id' in holders and holders<=CHIP_HOLDERS,'0x40080000 is held by %s'%sorted(holders)
    load=[c for c in code if by['shell_io_chip_id'][0]<=c[0]<min(x for x in order if x>by['shell_io_chip_id'][0]) and c[1].startswith('ldr') and '[' in c[2] and 'pc' not in c[2]]
    assert len(load)==1,'shell_io_chip_id: %d loads through a register, not one'%len(load)
    return dict(start=first,end=end,functions=sum(1 for a in names if first<=a<end),calls={allowed.get(t) or ours.get(t) or lib.get(t):len(f) for t,f in calls.items()},tables=tables,constants=len(constants),holders=sorted(holders))
# The sources' own string literals that a compiler may load as words when it copies a short literal: the aligned four-byte
# chunks of their text from its start (offsets 0, 4, 8, ...), never one in the peripheral range 0x40000000..0x5fffffff (a
# printable chunk there would hide a peripheral address); and the CRC polynomial. LITERAL_WINDOWS: every window, for the
# refusals below.
SRC=''.join((FW/'src'/x).read_text() for x in RO.SOURCES)+(FW/'src/shell-v1/shell_codec.h').read_text()+(FW/'src/shell-v1/shell_core.h').read_text()
LABEL=(FW/'RELEASE').read_text().strip()   # a literal of shell_native.c too: build.py gives it as TIO_RELEASE_LABEL
LITERALS=[t for t in re.findall(r'"([ -~]*?)"',SRC) if t.isascii()]+[LABEL]
PERIPHERAL=range(0x40000000,0x60000000)
LITERAL_WINDOWS={struct.unpack('<I',t[i:i+4].encode())[0] for t in LITERALS for i in range(len(t)-3)}
TEXT={v for v in (struct.unpack('<I',t[i:i+4].encode())[0] for t in LITERALS for i in range(0,len(t)-3,4)) if v not in PERIPHERAL}|{0xedb88320}
def refuse(what,*a):
    try:check(*a)
    except AssertionError:refuse.count+=1;return
    raise SystemExit('FAIL: not refused: '+what)
refuse.count=0
def main():
    p=argparse.ArgumentParser();p.add_argument('--built',type=Path,required=True);p.add_argument('--zip',type=Path);a=p.parse_args()
    link=RO.RO.link_symbols();code,names=listing(a.built/'module.elf');module=(a.built/'module.bin').read_bytes()
    base=int(json.loads((FW/'build-inputs.json').read_text())['moduleVA'],16)
    made=functions(a.built);got=check(code,names,link,len(module),base,made)
    assert re.search(rb'(?<![0-9A-Za-z.])'+re.escape(LABEL.encode())+rb'\0',module),'the module does not hold the release label '+LABEL
    note='no ZIP given'
    if a.zip:
        ap=zipfile.ZipFile(a.zip).read('nuttx_ap.bin');where=ap.find(module)
        assert where>=0 and where+FLASH==base and ap.find(module,where+1)<0,'the ZIP does not hold this module';note='in the ZIP\'s AP at %#x'%base
    refusals(code,names,link,len(module),base,made,got)
    print('PASS shell image: %#x..%#x, %d functions, %d switch tables, no indirect call; calls out: %s; %d constants, 0x40080000 only in %s; %s; %d altered listings refused'%(
        got['start'],got['end'],got['functions'],got['tables'],' '.join('%s x%d'%(k,v) for k,v in sorted(got['calls'].items())),got['constants'],', '.join(got['holders']),note,refuse.count))
def refusals(code,names,link,whole,base,made,got):
    args=lambda c=code,n=names:(c,n,link,whole,base,made)
    inside=next(i for i,(x,op,ops) in enumerate(code) if got['start']<x<got['end'] and op=='bl');x,op,ops=code[inside]
    for what,new in (('a call to the NAND erase','0x%x'%0x104b_7a4a),('a call to the NAND block write','0x%x'%0x1097_660c),('a call to open for writing (re_write)',hex(link['re_write']&~1) if 're_write' in link else '0x%x'%0x1090_fff0)):
        refuse(what,*args(code[:inside]+[(x,op,new)]+code[inside+1:]))
    for what,ins in (('an indirect call',(x,'blx','r3')),('a jump through a register',(x,'bx','r3')),('a NAND controller address',(x,'.word','0x40198000')),
                     ('a RAM address',(x,'.word',hex(0x1975_dd50))),('a stock flash address (ioctl)',(x,'.word',hex(0x1090_f14f))),('a second peripheral word',(x,'.word','0x40080004')),
                     ('a fast-RAM word',(x,'.word','0x12dae1')),
                     *[('a literal window in the peripheral range (%#x)'%v,(x,'.word',hex(v))) for v in sorted(LITERAL_WINDOWS&set(PERIPHERAL))[:1]],
                     *[('a literal window not at a 4-byte step (%#x)'%v,(x,'.word',hex(v))) for v in sorted(w for w in LITERAL_WINDOWS-TEXT if w not in PERIPHERAL and 0x10000000<=w<0x70000000)[:1]]):
        refuse(what,*args(code[:inside]+[ins]+code[inside:]))
    # 0x40080000 in a function other than the three.
    by={n:y for y,n in names.items() if got['start']<=y<got['end']}
    k=next(i for i,(y,op,ops) in enumerate(code) if y>=by['shell_tick']);refuse('the chip ID in shell_tick',*args(code[:k]+[(code[k][0],'.word','0x40080000')]+code[k:]))
    # A second load in shell_io_chip_id.
    k=next(i for i,(y,op,ops) in enumerate(code) if y>=by['shell_io_chip_id']);refuse('a second load in shell_io_chip_id',*args(code[:k]+[(code[k][0],'ldr','r1, [r0, #0x4]')]+code[k:]))
    # Entries from outside.
    outside=next(i for i,(y,op,ops) in enumerate(code) if not got['start']<=y<got['end'] and op=='bl')
    # job_entry is the one static name used here: its address is handed to stock's queue, so it is always emitted.
    for n in ('shell_job','shell_request','job_entry','shell_io_chip_id'):refuse('a call into '+n+' from outside',*args(code[:outside]+[(code[outside][0],'bl','0x%x'%by[n])]+code[outside+1:]))
    # The range: a shell function elsewhere, a stranger between them, and a call changed in each single function.
    far=max(names)+0x100
    for n in ('tsh_path_rule','tsh_crc','shell_io_gate'):refuse(n+' outside the range',*args(code,{**{y:m for y,m in names.items() if y!=by[n]},far:n}))
    refuse('a function that is not the shell\'s inside the range',*args(code,{**names,by['shell_tick']:'port_stranger'}))
    changed=0
    for y,n in names.items():
        if not got['start']<=y<got['end']:continue
        stop=min(z for z in names if z>y);k=next((k for k,(z,op,ops) in enumerate(code) if y<=z<stop and op=='bl'),None)
        if k is not None:refuse('an erase call in '+n,*args(code[:k]+[(code[k][0],'bl','0x%x'%0x104b_7a4a)]+code[k+1:]));changed+=1
    assert changed>20,'only %d functions had a call to change'%changed
if __name__=='__main__':main()
