"""The flash dump and the screenshot never write the flash (docs/flash-dump-design.md). What the linker script and the compiled objects show;
tests/dump_image_test.py shows the same on the linked module.

  1. link.ld binds none of the listed 1.0.7.22 flash entries, including NOR veneers, their fast-RAM bodies and the
     boot-route and OTA-flag writers. The dump's own symbols have exactly the addresses listed here (READS).
  2. The dump-v1 objects, compiled by build.py's own compile path, together leave exactly the symbols of EXTERNAL
     undefined: no file open, read, write, sync, rename or delete, no ioctl, no erase or program.
  3. One edit belongs to the dump: the BL retarget of stock's file sender entry.
The stock AP is checked against the tree's existing pin. No ZIP is written and nothing touches a device.

  python3 -I firmware/tests/dump_readonly_test.py --stock <stock ZIP> --llvm-bin <llvm bin dir> [--out NEW_DIR]
"""
from pathlib import Path
import argparse,hashlib,importlib.util,json,re,tempfile,zipfile
FW=Path(__file__).resolve().parents[1]
SOURCES=tuple('dump-v1/dump_%s.c'%n for n in ('codec','md5','proto','core','list','shot','native'))
# Region bound, not a link target. As in new_only_test.py, separate digits in test-only addresses.
FAST_RAM_BASE=0x10_0000
# Even addresses, purpose and SHA-256 of the first eight bytes in the stock AP.
# Keep the chip ID and failure trace forbidden too, though they are not themselves writes.
FORBIDDEN={
    0x1097_63a8:('NAND device: erase','ca2d3aa62ababc78ca5ddb885ee494af900400eb8791917f9b4430c55efcb296'),
    0x1097_660c:('NAND device: block write','56040a2c8ebf93331009cecf206310451b44bf298159603e056a0d52cc42eaf5'),
    0x1097_6530:('NAND device: mark bad','c858a2380ae584344cb1692270cc43ed23c7f9339a5f88d815bd4cf9e78f3b8e'),
    0x1097_6458:('NAND device: ioctl','4c5b29e22a52f62bcc68eca538c80441f712fe282e884cea4f090113c4c598ce'),
    0x104b_7a4a:('NAND chip: erase','a65d34e4eebe31a1923043e03f9759980a4dfe71f9081aa55623ab1f8aa4a712'),
    0x104b_7ad0:('NAND chip: program','78171628adf11343d4abf61a09e9d4290dd8d591de351eb25d41a3c55f0ddac3'),
    0x104b_7c28:('NAND chip: mark bad','b297febaa388d51b1233a0d2e351978836a70dfcf4343eba4e1c1a1c5a2d9406'),
    0x104b_7ce8:('NAND chip: read chip ID','3ba4a289f74be972e1141b74d3c0ab24598470096bfb0f3e465e2b4f511f4f3e'),
    0x1099_7820:('bad-block map: allocate','f25bfe0082abc31613f7ecbdff67de0cb24ac332fde0d3505adad7315f9d8735'),
    0x1099_79f4:('bad-block map: report a failed write','37729d562fb240ca41e96ac2cbf8813890de1e82ef05665ba7fc0637f25fdc60'),
    0x1099_7948:('bad-block map: change','a35154de5d600019c24efe1865cc828f1efb17e0ac238911d1ddfdb9b73d6e0d'),
    0x1099_7a30:('bad-block map: save','5167bca1d56a827d4687d933657268051fafad5fcbfc9036d87bdf48712a6482'),
    0x1086_bb98:('NOR: write','1af5f0432a7c50e091707791d9dbd4c36fb77182fdea6de9d5e07e515744aa13'),
    0x1050_6540:('NOR: program','1b2e6bfbcd26ac8edbff5902a7d177cd7b7df915ea9e6c151c21b0f058b51a87'),
    0x1047_3330:('log data: write','8387c818e16654c82c692d99e760e24c4429ef808da25b4aa6dfc27a0ca91664'),
    0x1047_3380:('log data: erase','850255741dc8d9e4b94e33d9244a0fd5a1ec550519cecbe379297387a1429b4b'),
    0x1047_3894:('user data: flash update','2a7b7f831ac814a1d8dcf398732d2e92847f32a741bd1df13b15f7c61b4dcd13'),
    0x1047_3c40:('user data: register','ec864228755e68a46ebe8a4220361ed9adeaf4aa08705b8de04845404ef8fd68'),
    0x1086_c050:('NOR: erase','57b0b4f212df71286e20e5b6619c237c8a54543dd685efa21668462a7094fb63'),
    0x1086_ba98:('NOR: sector erase','cd3eb6ca56c5e280a44d7626fd72789c067ef4b19801b7cc6e11257a9e8c8756'),
    0x1086_c6b0:('NOR API: erase','3d67ad109f47ddb7ea008c5a3b69ed94ff31f728c8e78053e19db35801b1940c'),
    0x1086_b758:('NOR API: write','b3a311c0779161beb378173e48fbce9a5019539cea6070bf9ef4925da24959dc'),
    0x1086_c178:('NOR chip: erase','07653bc9bcb553770dd0da358bae3b7b98b18ec0c3ff388fc800d3e58a6d4066'),
    0x1086_c690:('NOR chip: write','ba69f24c235f502a87369ce3abc4a1c82ffca9bd40068e895f5366313828b3ab'),
    0x12_dae0:('NOR: write (fast RAM)','535808c669dfb039edd51efb58328f7605f72c532b963ecd91173df28f6a773f'),
    0x12_d908:('NOR: erase (fast RAM)','23aff6d81192f9b713671f9cde285be7cc76510d2a01c2cd13d65334e0fb208d'),
    0x12_d850:('NOR: sector erase (fast RAM)','f05c982ae5d9ed16c103611a3bcce24e13a38ca82c23d08c5f8b27b2224e7618'),
    0x12_d2a0:('NOR API: erase (fast RAM)','84840da579e1468d786b046cca7e7ffe9f1ae5bacaedb88e4468a922a1186296'),
    0x12_d3d4:('NOR API: write (fast RAM)','86695304595f91b396cbaae54196af53868ca06aac8ed60d5815373585d35440'),
    0x10_11c4:('NOR chip: erase (fast RAM)','b9e5bced6b6099b9f8f2c52994897b53d03e96aa8bf8be29b7a09e2c18d28a81'),
    0x10_13a0:('NOR chip: write (fast RAM)','308792c4765aef8005db1fe1cd25f82901d0f9d2b7a0a4bee5bf7e8e5632513e'),
    0x1050_6454:('NOR: erase block','3442196f441d996205757ea744477c9ed60175b460664101215cce64a63c698c'),
    0x109c_0f10:('boot record: route','4b450a76aef479d58e2d5a1512a11cb68dd17ccdf6829c4467b72527934a863f'),
    0x1086_8e20:('boot record: OTA flag','35cc6379f2c05d20f57f5ffaf1fda46eebacaa275df93da59404920ddca1020c'),
    0x1019_6574:('boot record: startup OTA flag','1ab67e8462e8908cb23f03179bed8016c930eff6c4890b2e841b9e0687923725'),
}
READS={'stock_find_mtd':0x1092_2bfd,'stock_inode_release':0x1092_2a61,'stock_nand_lock':0x1097_6389,'stock_nand_unlock':0x1097_6363,
    'stock_nand_map':0x1099_77dd,'stock_nand_read':0x104b_7b2d,'stock_nand_bad':0x104b_7be1,'stock_nand_geometry':0x104b_7c9d,
    'stock_nor_read':0x1050_6611,'stock_opendir':0x1096_cd59,'stock_readdir':0x1096_cde3,'stock_closedir':0x1096_cdad,
    'stock_stat':0x1091_0277,'stock_ft_select':0x106a_26c5,'stock_ft_interval':0x106a_1aff,'stock_ft_asked_ldr':0x106a_1df7,
    'stock_ft_state_ldr':0x106a_2425,'stock_rnl_alloc':0x106b_5d25,'stock_rnl_free':0x106b_5ead,
    # The screenshot: eight LDR instructions whose words are the display's memory; no display routine of stock is bound.
    'stock_lcd_main_ldr':0x1068_b763,'stock_lcd_left_ldr':0x1068_b703,'stock_lcd_right_ldr':0x1068_d163,'stock_lcd_state_ldr':0x1068_b6fb,
    'stock_lcd_frames_ldr':0x1068_dd57,'stock_lcd_busy_ldr':0x1068_becb,'stock_lcd_compose_ldr':0x1068_c611,'stock_lcd_panel_ldr':0x1089_057b}
# Already bound by other parts of the module: status reads, heap, time, random, log, and the link's own send and queue.
SHARED={'fm_battery_level','fm_battery_monitor','fm_system','gauge_awake','gauge_charger_type','gauge_dev_left','gauge_dev_right','gauge_read_raw',
    'native_log','nav_bonded','nav_connection','nav_link','nav_monitors','stock_ctl_post','stream_free','stream_memalign','stream_tick','tap_fs_statfs',
    'tap_random','tdp_rnlink_send','tgr_ota_status'}
OURS={'lock_dump_any','lock_dump_slot','lock_native_open',                # lock-v1/lock_native.c
      'lock_cover_up','lock_cover_gone','lock_shell_slot',                 # the same: is a lock screen drawn, is a shell session open
      'tb_guard_off',                                                      # board-emu-v2/tb_guard.c: the boot guard's decision
      'br_copy_question'}                                                  # recovery-v1/hooks.c: the gate's task-table question
LIBRARY={'memcpy','memset','memcmp','strlen'}
EXTERNAL=set(READS)|SHARED|OURS|LIBRARY
EDIT={'role':'Call site dump_select','kind':'bl','address':hex(0x106a_19a2),'before':'00f08ffe','target':'dump_hook_select','pad':0}
def check_entries(ap,entries):
    for addr,(purpose,digest) in entries.items():
        # The two startup copies containing the reviewed NOR functions.
        if FAST_RAM_BASE<=addr<0x1155a0:off=0x6bf0+addr-FAST_RAM_BASE
        elif 0x1155a0<=addr<0x1338a0:off=0x202ac+addr-0x1155a0
        else:off=addr-0x10190000
        assert 0<=off<=len(ap)-8 and hashlib.sha256(ap[off:off+8]).hexdigest()==digest, \
            'stock AP entry differs: %#x (%s)'%(addr,purpose)
def check_stock(stock):
    with zipfile.ZipFile(stock) as z:ap=z.read('nuttx_ap.bin')
    assert hashlib.sha256(ap).hexdigest()==json.loads((FW/'build-inputs.json').read_text())['stockAP'],'stock AP mismatch'
    check_entries(ap,FORBIDDEN)
    # Regression: the old list used to pass silently on the new image.
    old=(0x1084_c3e0,0x1084_c0c4,0x1084_bfec,0x1084_c490,0x1047_094a,0x1047_09d0,
         0x1047_0b28,0x1047_0d3c,0x1087_1f94,0x1087_2168,0x1087_20bc,0x1087_21a4,
         0x1082_5908,0x104b_f088,0x1042_c3f4,0x1042_c444,0x1042_c958,0x1042_cd04)
    try:check_entries(ap,dict(zip(old,FORBIDDEN.values())))
    except AssertionError:return
    raise AssertionError('accepted the 1.0.6.11 list on 1.0.7.22')
def link_symbols(text=None):
    out={}
    if text is None:text=(FW/'link.ld').read_text()
    for line in text.splitlines():
        m=re.fullmatch(r'\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(0x[0-9a-fA-F]+)\s*;\s*',line)
        if m:out[m.group(1)]=int(m.group(2),16)
    return out
def check_link(text=None):
    syms=link_symbols(text)
    for name,addr in syms.items():assert addr&~1 not in FORBIDDEN,'link.ld binds a forbidden flash entry: %s = %#x (%s)'%(name,addr,FORBIDDEN[addr&~1][0])
    for name,addr in READS.items():assert syms.get(name)==addr,'link.ld: %s is not %#x'%(name,addr)
    assert SHARED<=set(syms),'link.ld lacks %s'%sorted(SHARED-set(syms))
    return len(syms)
def check_static(stock):
    check_stock(stock)
    n=check_link()
    try:check_link((FW/'link.ld').read_text()+'\nextra_nor = %#x;\n'%(0x1086_c050|1))
    except AssertionError as e:
        if 'extra_nor' not in str(e):raise
    else:raise AssertionError('accepted an extra NOR erase veneer in link.ld')
    return n
def check_edit():
    spec=json.loads((FW/'build-inputs.json').read_text());dump=[e for e in spec['edits'] if str(e.get('target','')).startswith('dump_')]
    assert len(dump)==1 and {k:dump[0].get(k) for k in EDIT}==EDIT,'the dump\'s edits: %r'%dump
    for e in spec['edits']:assert int(e['address'],16)&~1 not in FORBIDDEN,'an edit lands on a forbidden flash entry: %r'%e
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
    n=check_static(a.stock);listed=check_edit()
    for bad in ('tap_fs_open','tap_fs_fwrite','stock_nand_erase','dump_io_extra'):   # the list itself must refuse
        try:check_names(EXTERNAL|{bad})
        except AssertionError:continue
        raise AssertionError('the list accepts '+bad)
    with tempfile.TemporaryDirectory(prefix='dump-ro-') as tmp:
        root=a.out.resolve() if a.out else Path(tmp)/'run';assert not root.exists(),'Choose a fresh output directory';root.mkdir(parents=True)
        outside=check_objects(a.stock.resolve(),a.llvm_bin.resolve(),root/'build',listed)
    print('PASS dump read-only: link.ld (%d symbols) binds none of %d forbidden flash entries; the %d dump objects reference exactly %d outside symbols; one edit, at %s'%(n,len(FORBIDDEN),len(SOURCES),len(outside),EDIT['address']))
if __name__=='__main__':main()
