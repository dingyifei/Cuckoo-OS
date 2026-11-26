"""The battery readout never writes to the battery chips (TMG18 rule; decomp batt/READOUT-PLAN.md rules 1 and 2).

Three checks, each on the real build inputs:
  1. link.ld binds no MAX17335 write path of stock 1.0.6.11: none of the write primitives, the write-protect toggles,
     and no function that calls them (FORBIDDEN: `idx.py --promoted callers` of 0x1061_f19c, 0x1061_f21c, 0x1061_c76c,
     0x1061_cc38 and 0x1061_cc44, plus the two manual-charge helpers that call the setters). Every link.ld symbol inside
     the driver's code span must be one of the four gauge read symbols.
  2. The battery objects, compiled by build.py's own compile path (build.build(..., compile_only=True), the same flags
     as a release), reference no symbol outside ALLOWED_EXTERNAL plus what the battery objects define themselves
     (llvm-nm -u). So the module cannot call any other stock function, and no write primitive at all.
  3. The register table in battery_codec.c holds exactly the 28 registers of the readout plan, once each, and never the
     command register 0x60 (parsed from the source text, the one table both sides compile).
No pins are checked, no ZIP is written, and nothing touches a device.

  python3 -I firmware/tests/battery_readonly_test.py --stock <stock ZIP> --llvm-bin <llvm bin dir> [--out NEW_DIR]
"""
from pathlib import Path
import argparse,importlib.util,re,tempfile
FW=Path(__file__).resolve().parents[1]
SOURCES=('battery-v1/battery_codec.c','battery-v1/battery_native.c','battery-v1/battery_service.c')
# Stock 1.0.6.11 entries (even addresses) of the gauge write path. Witness: idx.py --promoted callers, 2026-11-25.
FORBIDDEN={
    0x1061_f19c:'max17335 write primitive',0x1061_f21c:'max17335 double write (CommStat)',
    0x1061_c76c:'write-protect set (CommStat)',0x1061_cc38:'write-protect unlock',0x1061_cc44:'write-protect lock',
    0x1061_cc50:'setter',0x1061_ccf0:'keep-alive feed (Status := 0xffdf)',0x1061_cd7c:'setter',0x1061_ce14:'setter',
    0x1061_cf04:'setter',0x1061_cfa4:'setter',0x1061_d124:'setter',0x1061_db88:'interrupt handler (acknowledge writes)',
    0x1061_e564:'update_shadow_ram',0x1061_e6a8:'setter',0x1061_e7f4:'chip init (configuration writes)',
    0x1078_eb2c:'charge logic writer',0x1078_fd94:'charge logic writer',0x108a_6744:'console max17335 write',
    0x1078_f38c:'manual-charge helper',0x1078_f518:'manual-charge helper',
}
DRIVER_SPAN=(0x1061_c740,0x1061_f2ba)   # FUN_1061c740 (read wrapper) .. end of FUN_1061f21c (double write)
GAUGE={'gauge_read_raw':0x1061_f12d,'gauge_awake':0x1061_d569,'gauge_dev_left':0x1061_d549,'gauge_dev_right':0x1061_d559}
ALLOWED_EXTERNAL=set(GAUGE)|{'nav_monitors','nav_link','fm_system','tgr_ota_status','nav_bonded','nav_connection',
    'tdp_rnlink_send','memcpy','memset','memcmp','__aeabi_memcpy','__aeabi_memset','__aeabi_memclr','__aeabi_memcpy4',
    '__aeabi_memset4','__aeabi_memclr4','__aeabi_memcpy8','__aeabi_memclr8','__aeabi_memset8'}
REGISTERS={0x06,0x1a,0x1c,0x1b,0x05,0x10,0x23,0x17,0x35,0x07,0x11,0x20,0x14,0xbe,0x08,0x09,0x0a,
           0x1a4,0x1a5,0x1a8,0x1a9,0x1ab,0x1ac,0x1ad,0x1af,0x1b3,0x1c7,0x1d7}

def link_symbols():
    out={}
    for line in (FW/'link.ld').read_text().splitlines():
        m=re.fullmatch(r'\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(0x[0-9a-fA-F]+)\s*;\s*',line)
        if m:out[m.group(1)]=int(m.group(2),16)
    return out
def check_link():
    syms=link_symbols()
    for name,addr in GAUGE.items():
        assert syms.get(name)==addr,'link.ld: %s is not %#x'%(name,addr)
    for name,addr in syms.items():
        assert addr&~1 not in FORBIDDEN,'link.ld binds a gauge write path: %s = %#x (%s)'%(name,addr,FORBIDDEN[addr&~1])
        if DRIVER_SPAN[0]<=addr<DRIVER_SPAN[1]:
            assert name in GAUGE,'link.ld binds %s = %#x inside the MAX17335 driver; only the four gauge read symbols may'%(name,addr)
    return len(syms)
def check_registers():
    text=(FW/'src/battery-v1/battery_codec.c').read_text()
    body=re.search(r'const uint16_t tba_regs\[TBA_PAGES\]\[TBA_WORDS\]=\{(.*?)\n\};',text,re.S)
    assert body,'battery_codec.c: tba_regs not found'
    code=re.sub(r'/\*.*?\*/','',body.group(1),flags=re.S)
    rows=re.findall(r'\{([^{}]*)\}',code)
    assert len(rows)==4,'tba_regs: %d pages, expected 4'%len(rows)
    regs=[]
    for row in rows:
        cells=[c.strip() for c in row.split(',') if c.strip()]
        assert len(cells)==8,'tba_regs: a page has %d slots, expected 8'%len(cells)
        regs+=[int(c,16) for c in cells if c!='TBA_NONE']
    assert 0x60 not in regs,'tba_regs reads the command register 0x60'
    assert len(regs)==len(set(regs))==len(REGISTERS) and set(regs)==REGISTERS,'tba_regs differs from the readout plan: %s'%sorted(set(regs)^REGISTERS)
    return len(regs)
def load_build():
    spec=importlib.util.spec_from_file_location('battery_readonly_build',FW/'build.py')
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def check_objects(stock,llvm,out):
    build=load_build()
    result=build.build(stock,llvm,out,compile_only=True)
    spec=build.load_spec()
    objects={}
    for i,row in enumerate(spec['sources']):
        if row['source'] in SOURCES:
            objects[row['source']]=out/(str(i)+'-'+(build.HERE/'src'/row['source']).parent.name+'-'+Path(row['source']).stem+'.o')
    assert set(objects)==set(SOURCES),'build-inputs.json does not list every battery source: %s'%sorted(set(SOURCES)-set(objects))
    assert all(o.is_file() for o in objects.values()) and result['compiled']>=len(objects),'battery objects missing from the compile-only output'
    defined=set()
    for o in objects.values():defined|=set(build.run([llvm/'llvm-nm','--defined-only','-j',o]).split())
    used={}
    for src,o in objects.items():
        for sym in build.run([llvm/'llvm-nm','-u','-j',o]).split():
            assert sym in ALLOWED_EXTERNAL or sym in defined,'%s references %s, which is not on the read-only allow-list'%(src,sym)
            used.setdefault(sym,[]).append(src)
    for name in GAUGE:
        assert name in used,'no battery object calls %s (the read path is not the one checked here)'%name
    return sorted(s for s in used if s not in defined)
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--stock',type=Path,required=True);parser.add_argument('--llvm-bin',type=Path,required=True);parser.add_argument('--out',type=Path)
    args=parser.parse_args()
    n_link=check_link();n_regs=check_registers()
    with tempfile.TemporaryDirectory(prefix='tmg18-battery-ro-') as tmp:
        root=args.out.resolve() if args.out else Path(tmp)/'run'
        assert not root.exists(),'Choose a fresh output directory'
        root.mkdir(parents=True)
        external=check_objects(args.stock.resolve(),args.llvm_bin.resolve(),root/'build')
    print('PASS battery read-only: link.ld (%d symbols) binds none of %d gauge write-path entries and only the four gauge read symbols inside the driver; '
          'the battery objects reference only %s; the register table is the plan\'s %d registers, no 0x60'%(n_link,len(FORBIDDEN),' '.join(external),n_regs))
if __name__=='__main__':main()
