"""The battery module never writes to the battery chips (TMG18 rule; decomp batt/READOUT-PLAN.md rules 1 and 2). TMG19's
charge hold keeps the rule: it can only skip stock's keep-alive write, through one entry trampoline, never add a write.

Five checks, each on the real build inputs:
  1. link.ld binds no MAX17335 write path of the stock base (1.0.6.11 or 1.0.7.22, STOCK_TABLES): none of the write primitives, the write-protect toggles,
     and no function that calls them (FORBIDDEN: `idx.py --promoted callers` of 0x1061_f19c, 0x1061_f21c, 0x1061_c76c,
     0x1061_cc38 and 0x1061_cc44, plus the two manual-charge helpers that call the setters). Every link.ld symbol inside
     the driver's code span must be one of the four gauge read symbols or resume_keepalive (the hold's trampoline resume).
  2. The battery objects, compiled by build.py's own compile path (build.build(..., compile_only=True), the same flags
     as a release), reference no symbol outside ALLOWED_EXTERNAL plus what the battery objects define themselves
     (llvm-nm -u). So the module cannot call any other stock function, and no write primitive at all.
  3. The register table in battery_codec.c holds exactly the 53 registers of the readout plan, TMG19's pages 4 and 5 and
     TMG20's page 6 (the charge steps' NV configuration), once each, and never the command register 0x60 (parsed from the source text, the one table both sides compile).
     TMG20's charge limit reads only RepSOC, VCell and Config2, all readout registers (battery_limit.c, parsed).
  4. The charge hold's patch: exactly one edit lands on the gauge driver or any write-path entry, the B.W entry
     trampoline on the keep-alive (0x1061_ccf0, before f0b583b0, target hold_hook_keepalive); the hook's branches go
     only to battery_hold_skip and stock_keepalive; stock_keepalive replays exactly the four relocated bytes and goes
     back to resume_keepalive; nothing else in trampolines.S names either.
  5. TMG20's report: exactly one edit targets battery_report_batt, the BL retarget at the opcode-1 Batt Report call
     (0x1065_27a0, before fef74ef9, the call of the battery-level getter 0x1065_0a40, a read of stock's battery topic),
     outside the driver; batt_shown_level binds that getter and nothing else.
No pins are checked, no ZIP is written, and nothing touches a device.

  python3 -I firmware/tests/battery_readonly_test.py --stock <stock ZIP> --llvm-bin <llvm bin dir> [--out NEW_DIR]
"""
from pathlib import Path
import argparse,importlib.util,json,re,tempfile
FW=Path(__file__).resolve().parents[1]
SOURCES=('battery-v1/battery_codec.c','battery-v1/battery_native.c','battery-v1/battery_service.c','battery-v1/battery_hold.c','battery-v1/battery_limit.c')
# The stock addresses below are per stock base; the tree's build-inputs.json stockBase picks one table (STOCK).
# Stock 1.0.6.11 entries (even addresses) of the gauge write path. Witness: idx.py --promoted callers, 2026-11-25.
# 1.0.7.22 (port lane battery-v1, 2026-12-10): each entry was matched to its 1.0.6.11 function by a capstone decode of
# both images (normalized listings identical, or differing only in log line numbers, the 0x1002/0x1003 event codes
# (0x1102/0x1103) and, in the interrupt-flag clear 0x1067_6028, the Status value 0x0000 -> 0x0020), and the caller
# sets of the write primitive (22 BL), the double write (1), the record mutex (13 + 13) and the write-protect toggles
# (2, 13 + 13) are the same functions in both images.
STOCK_TABLES={
 '1.0.6.11':dict(
  FORBIDDEN={
    0x1061_f19c:'max17335 write primitive',0x1061_f21c:'max17335 double write (CommStat)',
    0x1061_c76c:'write-protect set (CommStat)',0x1061_cc38:'write-protect unlock',0x1061_cc44:'write-protect lock',
    0x1061_cc50:'setter',0x1061_ccf0:'keep-alive feed (Status := 0xffdf)',0x1061_cd7c:'setter',0x1061_ce14:'setter',
    0x1061_cf04:'setter',0x1061_cfa4:'setter',0x1061_d124:'setter',0x1061_db88:'interrupt handler (acknowledge writes)',
    0x1061_e564:'update_shadow_ram',0x1061_e6a8:'setter',0x1061_e7f4:'chip init (configuration writes)',
    0x1078_eb2c:'charge logic writer',0x1078_fd94:'charge logic writer',0x108a_6744:'console max17335 write',
    0x1078_f38c:'manual-charge helper',0x1078_f518:'manual-charge helper',
  },
  DRIVER_SPAN=(0x1061_c740,0x1061_f2ba),   # FUN_1061c740 (read wrapper) .. end of FUN_1061f21c (double write)
  GAUGE={'gauge_read_raw':0x1061_f12d,'gauge_awake':0x1061_d569,'gauge_dev_left':0x1061_d549,'gauge_dev_right':0x1061_d559},
  HOLD_LINK={'gauge_ticks':0x104a_73ed,'resume_keepalive':0x1061_ccf5,'gauge_charger_type':0x1079_05bd,'batt_shown_level':0x1065_0a41},
  REPORT_SITE=0x1065_27a0,REPORT_BEFORE='fef74ef9',KEEPALIVE=0x1061_ccf0),
 '1.0.7.22':dict(
  FORBIDDEN={
    0x1067_80a4:'max17335 write primitive',0x1067_8124:'max17335 double write (CommStat)',
    0x1067_5670:'write-protect set (CommStat)',0x1067_5b3c:'write-protect unlock',0x1067_5b48:'write-protect lock',
    0x1067_5b54:'setter',0x1067_5bf4:'keep-alive feed (Status := 0xffdf)',0x1067_5c80:'setter',0x1067_5d18:'setter',
    0x1067_5e08:'setter',0x1067_5ea8:'setter',0x1067_6028:'setter (interrupt-flag clear; Status := 0x0020 in 1.0.7.22)',
    0x1067_6a90:'interrupt handler (acknowledge writes)',
    0x1067_746c:'update_shadow_ram',0x1067_75b0:'setter',0x1067_76fc:'chip init (configuration writes)',
    0x1088_5330:'charge logic writer',0x1088_6598:'charge logic writer',0x109b_d240:'console max17335 write',
    0x1088_5b90:'manual-charge helper',0x1088_5d1c:'manual-charge helper',
  },
  DRIVER_SPAN=(0x1067_5644,0x1067_81c2),   # the read wrapper (0x1067_5644) .. end of the double write (0x1067_8124 + 0x9e)
  GAUGE={'gauge_read_raw':0x1067_8035,'gauge_awake':0x1067_646d,'gauge_dev_left':0x1067_644d,'gauge_dev_right':0x1067_645d},
  HOLD_LINK={'gauge_ticks':0x104e_e3dd,'resume_keepalive':0x1067_5bf9,'gauge_charger_type':0x1088_6db1,'batt_shown_level':0x1089_80b9},
  REPORT_SITE=0x1089_9778,REPORT_BEFORE='fef79efc',KEEPALIVE=0x1067_5bf4),
}
def stock_base():
    base=json.loads((FW/'build-inputs.json').read_text()).get('stockBase')
    assert base in STOCK_TABLES,'battery_readonly_test: no stock table for stockBase %r'%(base,)
    return base
STOCK=STOCK_TABLES[stock_base()]
FORBIDDEN=STOCK['FORBIDDEN']
DRIVER_SPAN=STOCK['DRIVER_SPAN']
GAUGE=STOCK['GAUGE']
# TMG19 charge hold: the system tick (outside the driver), the keep-alive trampoline's resume point (inside it: the
# keep-alive's third instruction) and the one edit. TMG20 charge limit: SetChargerType's word through its getter (push;
# BASEPRI; ldr.w r5,[block,#0x118]; return), decomp batt CHARGE-LIMIT-RE-ANSWERS.md R2, re-read 2026-12-02 from the
# 1.0.6.11 bytes, the same body in 1.0.7.22; a read, outside the driver. TMG20 report: the battery-level getter (memset;
# topic read; ldrb r0,[r7,#0x14]), R5.1, the same body in 1.0.7.22; a read, outside the driver.
HOLD_LINK=STOCK['HOLD_LINK']
REPORT_SITE=STOCK['REPORT_SITE']   # the opcode-1 Batt Report's call of the battery-level getter
REPORT_EDIT={'role':'Call site batt_report','kind':'bl','before':STOCK['REPORT_BEFORE'],'target':'battery_report_batt','pad':0}
KEEPALIVE=STOCK['KEEPALIVE']   # the keep-alive's entry (FORBIDDEN above): the one edit allowed on the driver
KEEPALIVE_EDIT={'role':'Entry trampoline keepalive','kind':'bw','before':'f0b583b0','target':'hold_hook_keepalive','pad':0}
ALLOWED_EXTERNAL=set(GAUGE)|{'gauge_ticks','gauge_charger_type','batt_shown_level','lock_hold_any','nav_monitors','nav_link','fm_system','tgr_ota_status','nav_bonded','nav_connection',
    'tdp_rnlink_send','memcpy','memset','memcmp','__aeabi_memcpy','__aeabi_memset','__aeabi_memclr','__aeabi_memcpy4',
    '__aeabi_memset4','__aeabi_memclr4','__aeabi_memcpy8','__aeabi_memclr8','__aeabi_memset8'}
REGISTERS={0x06,0x1a,0x1c,0x1b,0x05,0x10,0x23,0x17,0x35,0x07,0x11,0x20,0x14,0xbe,0x08,0x09,0x0a,
           0x1a4,0x1a5,0x1a8,0x1a9,0x1ab,0x1ac,0x1ad,0x1af,0x1b3,0x1c7,0x1d7,
           # TMG19 pages 4 and 5 (decomp batt/HOLD-BUILD-PROPOSAL.md section 1)
           0x00,0x0b,0x28,0x2a,0x61,0xa3,0xaf,0xd9,0xf1,0xfb,0xdb,0x1d,0x1cc,0x1e4,0x1b5,0x1c1,0xab,
           # TMG20 page 6 (decomp batt CHARGE-LIMIT-RE-ANSWERS.md R8): nChgCfg0, nStepCurr, nStepVolt, nIChgCfg1,
           # nVChgCfg2, nIChgCfg2, nChgCfg1, nRSense
           0x1c2,0x1c4,0x1c5,0x1ce,0x1cd,0x1cf,0x1cb,0x19c}

def link_symbols():
    out={}
    for line in (FW/'link.ld').read_text().splitlines():
        m=re.fullmatch(r'\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(0x[0-9a-fA-F]+)\s*;\s*',line)
        if m:out[m.group(1)]=int(m.group(2),16)
    return out
def check_link():
    syms=link_symbols()
    for name,addr in list(GAUGE.items())+list(HOLD_LINK.items()):
        assert syms.get(name)==addr,'link.ld: %s is not %#x'%(name,addr)
    for name,addr in syms.items():
        assert addr&~1 not in FORBIDDEN,'link.ld binds a gauge write path: %s = %#x (%s)'%(name,addr,FORBIDDEN[addr&~1])
        if DRIVER_SPAN[0]<=addr<DRIVER_SPAN[1]:
            assert name in GAUGE or name=='resume_keepalive','link.ld binds %s = %#x inside the MAX17335 driver; only the four gauge read symbols and resume_keepalive may'%(name,addr)
    return len(syms)
def check_limit_registers():
    """TMG20: the charge limit reads only RepSOC and VCell (battery_limit.h TBL_REG_*) and Config2 (battery_hold.h
    TBH_CONFIG2), all of them readout registers, through the same read function as the readout."""
    regs={}
    for name in ('battery_limit.h','battery_hold.h'):
        for m in re.finditer(r'#define\s+(TBL_REG_\w+|TBH_CONFIG2)\s+(0x[0-9a-fA-F]+)u',(FW/'src/battery-v1'/name).read_text()):regs[m.group(1)]=int(m.group(2),16)
    assert regs=={'TBL_REG_REPSOC':0x06,'TBL_REG_VCELL':0x1a,'TBH_CONFIG2':0xab},'limit registers: %s'%regs
    assert set(regs.values())<=REGISTERS
    text=(FW/'src/battery-v1/battery_limit.c').read_text()
    # Every read goes through rd(), which counts it and calls the read function once; rd() is called with the three
    # registers only.
    direct=[text[m.start():m.start()+30] for m in re.finditer(r'\bread\(',text)]
    assert direct==['read(ctx,(unsigned)c,reg,out);'],'battery_limit.c calls the read function directly: %s'%direct
    assert len(re.findall(r'static int rd\(TBLimit \*l,TBARead read,void \*ctx,int c,uint16_t reg,uint16_t \*out\)\{l->reads\+\+;return read\(ctx,\(unsigned\)c,reg,out\);\}',text))==1,'battery_limit.c: rd() is not the reviewed one-line wrapper'
    reads=re.findall(r'\brd\(l,read,ctx,c,(\w+),',text)
    assert sorted(set(reads))==['TBH_CONFIG2','TBL_REG_REPSOC','TBL_REG_VCELL'],'battery_limit.c reads %s'%sorted(set(reads))
    return len(regs)
def check_registers():
    text=(FW/'src/battery-v1/battery_codec.c').read_text()
    body=re.search(r'const uint16_t tba_regs\[TBA_PAGES\]\[TBA_WORDS\]=\{(.*?)\n\};',text,re.S)
    assert body,'battery_codec.c: tba_regs not found'
    code=re.sub(r'/\*.*?\*/','',body.group(1),flags=re.S)
    rows=re.findall(r'\{([^{}]*)\}',code)
    assert len(rows)==7,'tba_regs: %d pages, expected 7'%len(rows)
    regs=[]
    for row in rows:
        cells=[c.strip() for c in row.split(',') if c.strip()]
        assert len(cells)==8,'tba_regs: a page has %d slots, expected 8'%len(cells)
        regs+=[int(c,16) for c in cells if c!='TBA_NONE']
    assert 0x60 not in regs,'tba_regs reads the command register 0x60'
    assert len(regs)==len(set(regs))==len(REGISTERS) and set(regs)==REGISTERS,'tba_regs differs from the readout plan: %s'%sorted(set(regs)^REGISTERS)
    return len(regs)
def check_hold_patch():
    spec=json.loads((FW/'build-inputs.json').read_text())
    touching=[e for e in spec['edits'] if DRIVER_SPAN[0]<=int(e['address'],16)<DRIVER_SPAN[1] or int(e['address'],16) in FORBIDDEN]
    assert len(touching)==1,'%d edits land on the MAX17335 driver or its write path, expected only the keep-alive trampoline'%len(touching)
    e=touching[0]
    assert {k:e.get(k) for k in KEEPALIVE_EDIT}==KEEPALIVE_EDIT and int(e['address'],16)==KEEPALIVE,'the driver edit is not the keep-alive entry trampoline: %r'%e
    text=(FW/'trampolines.S').read_text()
    stock=re.search(r'^stock_keepalive:\n(.*?)\n(?=\.balign|\Z)',text,re.M|re.S)
    # A comment before the next .balign belongs to what follows; any other line there, before or after it, is a third one and fails.
    assert stock and [l.strip() for l in stock.group(1).strip().splitlines() if not l.startswith('@')]==['.byte 0xf0,0xb5,0x83,0xb0','b.w resume_keepalive'],'stock_keepalive is not the four relocated bytes and the branch back'
    hook=re.search(r'^hold_hook_keepalive:\n(.*?)(?=\n\.balign|\n@|\Z)',text,re.M|re.S)
    assert hook,'trampolines.S: hold_hook_keepalive not found'
    targets=re.findall(r'^\s*(?:bl|b\.w|b|blx|bx)\s+([A-Za-z_]\w*)',hook.group(1),re.M)
    assert sorted(set(targets))==['battery_hold_skip','lr','stock_keepalive'],'hold_hook_keepalive branches to %s'%sorted(set(targets))
    rest=text.replace(stock.group(0),'').replace(hook.group(0),'')
    assert 'stock_keepalive' not in re.sub(r'\.(global|type) stock_keepalive.*','',rest) and 'resume_keepalive' not in rest,'something else in trampolines.S names the keep-alive'
    return e['address']
def check_report_patch():
    spec=json.loads((FW/'build-inputs.json').read_text())
    report=[e for e in spec['edits'] if e.get('target')=='battery_report_batt']
    assert len(report)==1,'%d edits target battery_report_batt, expected the one Batt Report call'%len(report)
    e=report[0]
    assert {k:e.get(k) for k in REPORT_EDIT}==REPORT_EDIT and int(e['address'],16)==REPORT_SITE and int(e['offset'],16)==REPORT_SITE-0x1019_0000,'the report edit is not the Batt Report call: %r'%e
    at=int(e['address'],16)
    assert not DRIVER_SPAN[0]<=at<DRIVER_SPAN[1] and at not in FORBIDDEN,'the report edit lands on the gauge driver'
    assert not any(e2.get('target')=='batt_shown_level' for e2 in spec['edits']),'an edit branches to the stock getter itself'
    return e['address']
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
    for name in list(GAUGE)+['gauge_ticks','gauge_charger_type','batt_shown_level','lock_hold_any']:
        assert name in used,'no battery object calls %s (the path is not the one checked here)'%name
    return sorted(s for s in used if s not in defined)
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--stock',type=Path,required=True);parser.add_argument('--llvm-bin',type=Path,required=True);parser.add_argument('--out',type=Path)
    args=parser.parse_args()
    n_link=check_link();n_regs=check_registers();check_limit_registers();edit=check_hold_patch();report=check_report_patch()
    with tempfile.TemporaryDirectory(prefix='tmg18-battery-ro-') as tmp:
        root=args.out.resolve() if args.out else Path(tmp)/'run'
        assert not root.exists(),'Choose a fresh output directory'
        root.mkdir(parents=True)
        external=check_objects(args.stock.resolve(),args.llvm_bin.resolve(),root/'build')
    print('PASS battery read-only: link.ld (%d symbols) binds none of %d gauge write-path entries and only the four gauge read symbols and resume_keepalive inside the driver; '
          'the battery objects reference only %s; the register table is the plan\'s %d registers, no 0x60, and the limit reads only RepSOC, VCell and Config2; the one driver edit is the keep-alive trampoline at %s; the report is the one BL retarget at %s'%(n_link,len(FORBIDDEN),' '.join(external),n_regs,edit,report))
if __name__=='__main__':main()
