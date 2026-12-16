"""The flash dump never writes the flash (docs/flash-dump-design.md). What the linker script and the compiled objects show;
tests/dump_image_test.py shows the same on the linked module.

  1. link.ld binds none of stock 1.0.7.22's NAND or NOR write, erase, format, bad-block-mark, map-write or boot-record
     entries (FORBIDDEN), and the dump's own symbols have exactly the addresses listed here (READS).
  2. The dump-v1 objects, compiled by build.py's own compile path, together leave exactly the symbols of EXTERNAL
     undefined: no file open, read, write, sync, rename or delete, no ioctl, no erase or program.
  3. One edit belongs to the dump: the BL retarget of stock's file sender entry.
No pins are checked, no ZIP is written, and nothing touches a device.

  python3 -I firmware/tests/dump_readonly_test.py --stock <stock ZIP> --llvm-bin <llvm bin dir> [--out NEW_DIR]
"""
from pathlib import Path
import argparse,importlib.util,json,re,tempfile
FW=Path(__file__).resolve().parents[1]
SOURCES=tuple('dump-v1/dump_%s.c'%n for n in ('codec','md5','proto','core','list','native'))
# Stock 1.0.7.22 entries (even addresses), paired with the 1.0.6.11 ones of decomp si/flash-dump-1 storage.md 2a to 2d and safety.md
# by the function map; the NAND device's erase, mark bad and ioctl by their slots in the device table next to block write.
FORBIDDEN={
    0x1097_63a8:'NAND device: erase',0x1097_660c:'NAND device: block write',0x1097_6530:'NAND device: mark bad',0x1097_6458:'NAND device: ioctl',
    0x104b_7a4a:'NAND chip: erase',0x104b_7ad0:'NAND chip: program',0x104b_7c28:'NAND chip: mark bad',0x104b_7ce8:'NAND chip: format',
    0x1099_7820:'bad-block map: allocate',0x1099_79f4:'bad-block map: replace',0x1099_7948:'bad-block map: change',0x1099_7a30:'bad-block map: save',
    0x1086_bb98:'NOR: write',0x1050_6540:'NOR: program or erase',0x1047_3330:'boot record writer',0x1047_3380:'boot record writer',
    0x1047_3894:'boot record writer',0x1047_3c40:'boot record writer'}
READS={'stock_find_mtd':0x1092_2bfd,'stock_inode_release':0x1092_2a61,'stock_nand_lock':0x1097_6389,'stock_nand_unlock':0x1097_6363,
    'stock_nand_map':0x1099_77dd,'stock_nand_read':0x104b_7b2d,'stock_nand_bad':0x104b_7be1,'stock_nand_geometry':0x104b_7c9d,
    'stock_nor_read':0x1050_6611,'stock_opendir':0x1096_cd59,'stock_readdir':0x1096_cde3,'stock_closedir':0x1096_cdad,
    'stock_stat':0x1091_0277,'stock_ft_select':0x106a_26c5,'stock_ft_interval':0x106a_1aff,'stock_ft_asked_ldr':0x106a_1df7,
    'stock_ft_state_ldr':0x106a_2425,'stock_rnl_alloc':0x106b_5d25,'stock_rnl_free':0x106b_5ead}
# Already bound by other parts of the module: status reads, heap, time, random, log, and the link's own send and queue.
SHARED={'fm_battery_level','fm_battery_monitor','fm_system','gauge_awake','gauge_charger_type','gauge_dev_left','gauge_dev_right','gauge_read_raw',
    'native_log','nav_bonded','nav_connection','nav_link','nav_monitors','stock_ctl_post','stream_free','stream_memalign','stream_tick','tap_fs_statfs',
    'tap_random','tdp_rnlink_send','tgr_ota_status'}
OURS={'lock_dump_any','lock_dump_slot','lock_native_open'}                # lock-v1/lock_native.c
LIBRARY={'memcpy','memset','memcmp','strlen'}
EXTERNAL=set(READS)|SHARED|OURS|LIBRARY
EDIT={'role':'Call site dump_select','kind':'bl','address':hex(0x106a_19a2),'before':'00f08ffe','target':'dump_hook_select','pad':0}
def link_symbols():
    out={}
    for line in (FW/'link.ld').read_text().splitlines():
        m=re.fullmatch(r'\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(0x[0-9a-fA-F]+)\s*;\s*',line)
        if m:out[m.group(1)]=int(m.group(2),16)
    return out
def check_link():
    syms=link_symbols()
    for name,addr in syms.items():assert addr&~1 not in FORBIDDEN,'link.ld binds a flash write: %s = %#x (%s)'%(name,addr,FORBIDDEN[addr&~1])
    for name,addr in READS.items():assert syms.get(name)==addr,'link.ld: %s is not %#x'%(name,addr)
    assert SHARED<=set(syms),'link.ld lacks %s'%sorted(SHARED-set(syms))
    return len(syms)
def check_edit():
    spec=json.loads((FW/'build-inputs.json').read_text());dump=[e for e in spec['edits'] if str(e.get('target','')).startswith('dump_')]
    assert len(dump)==1 and {k:dump[0].get(k) for k in EDIT}==EDIT,'the dump\'s edits: %r'%dump
    for e in spec['edits']:assert int(e['address'],16)&~1 not in FORBIDDEN,'an edit lands on a flash write entry: %r'%e
    return [r['source'] for r in spec['sources']]
def library(name):return name in LIBRARY or re.fullmatch(r'__aeabi_mem(cpy|set|clr|move)[48]?',name) is not None
def check_names(undefined):
    """undefined: every symbol the objects leave open, minus what they define themselves."""
    used={s for s in undefined if not s.startswith('__aeabi_')};odd=sorted(s for s in undefined if s not in EXTERNAL and not library(s))
    assert not odd,'the dump objects reference %s, not on the read-only list'%odd
    missing=sorted(EXTERNAL-LIBRARY-used);assert not missing,'listed but not referenced (the list would hide a change): %s'%missing
def check_objects(stock,llvm,out,listed):
    spec=importlib.util.spec_from_file_location('dump_readonly_build',FW/'build.py');build=importlib.util.module_from_spec(spec);spec.loader.exec_module(build)
    folder={p.name for p in (FW/'src/dump-v1').glob('*.c')};assert folder=={Path(s).name for s in SOURCES},'src/dump-v1 holds %s'%sorted(folder)
    assert set(SOURCES)<=set(listed),'build-inputs.json does not list every dump source'
    build.build(stock,llvm,out,compile_only=True)
    objects=[out/(str(i)+'-dump-v1-'+Path(s).stem+'.o') for i,s in enumerate(listed) if s in SOURCES]
    assert len(objects)==len(SOURCES) and all(o.is_file() for o in objects),'dump objects missing from the compile-only output'
    names=lambda flag:{s for o in objects for s in build.run([llvm/'llvm-nm',flag,'-j',o]).split()}
    outside=names('-u')-names('--defined-only');check_names(outside);return sorted(outside)
def main():
    p=argparse.ArgumentParser();p.add_argument('--stock',type=Path,required=True);p.add_argument('--llvm-bin',type=Path,required=True);p.add_argument('--out',type=Path);a=p.parse_args()
    n=check_link();listed=check_edit()
    for bad in ('tap_fs_open','tap_fs_fwrite','stock_nand_erase','dump_io_extra'):   # the list itself must refuse
        try:check_names(EXTERNAL|{bad})
        except AssertionError:continue
        raise AssertionError('the list accepts '+bad)
    with tempfile.TemporaryDirectory(prefix='dump-ro-') as tmp:
        root=a.out.resolve() if a.out else Path(tmp)/'run';assert not root.exists(),'Choose a fresh output directory';root.mkdir(parents=True)
        outside=check_objects(a.stock.resolve(),a.llvm_bin.resolve(),root/'build',listed)
    print('PASS dump read-only: link.ld (%d symbols) binds none of %d flash write entries; the %d dump objects reference exactly %d outside symbols; one edit, at %s'%(n,len(FORBIDDEN),len(SOURCES),len(outside),EDIT['address']))
if __name__=='__main__':main()
