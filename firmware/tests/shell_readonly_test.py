"""The glasses shell (src/shell-v1) reads and never writes. What the sources, the linker script and the compiled objects
show; tests/shell_image_test.py shows the same on the linked module.

  1. Sources: src/shell-v1 holds exactly the three listed .c files and build-inputs.json lists them. Outside comments
     and strings, they name no write, remove, rename, mkdir, sync, truncate, mount or ioctl call, and no stdio open.
     re_open (which takes flags) is called exactly once, as re_open(path,SH_READ), and SH_READ is 1 (NuttX O_RDONLY).
     No edit of build-inputs.json enters the shell: stock reaches it only through tgr_native_message and the lock's tick.
  2. link.ld binds none of dump_readonly_test's forbidden flash entries, and the shell's reads have the addresses
     listed here (READS).
  3. The shell objects, compiled by build.py's own compile path, together leave exactly the symbols of EXTERNAL
     undefined: reads, the stock calls other parts of the module already use, our own accessors and the library.
Each rule is also tried on an altered copy, which must be refused. Rule 1 alone runs with --source-only (no stock ZIP,
no toolchain). Nothing touches a device.

  python3 -I firmware/tests/shell_readonly_test.py --stock <stock ZIP> --llvm-bin <llvm bin dir> [--out NEW_DIR]
  python3 -I firmware/tests/shell_readonly_test.py --source-only
"""
from pathlib import Path
import argparse,importlib.util,json,re,tempfile
FW=Path(__file__).resolve().parents[1]
SOURCES=tuple('shell-v1/shell_%s.c'%n for n in ('codec','core','native'))
s=importlib.util.spec_from_file_location('dump_readonly_test',FW/'tests/dump_readonly_test.py');RO=importlib.util.module_from_spec(s);s.loader.exec_module(RO)
# Reads: files read-only by descriptor (re_open with SH_READ only, rule 1), their modes and sizes, folders, volumes.
READS={'re_open':0x1090_f589,'re_read':0x1090_fb91,'re_seek':0x1090_f251,'re_close':0x1090_d8ed,'re_lstat':0x1091_0295,'tap_fs_errno':0x104f_a999,
       'stock_opendir':0x1096_cd59,'stock_readdir':0x1096_cde3,'stock_closedir':0x1096_cdad,'tap_fs_statfs':0x1091_02b5}
# Already bound by other parts of the module: the link's state, the OTA status, heap, time, random, the wall clock, the log,
# the job queue and the business-15 send, the task id.
SHARED={'nav_monitors','nav_link','fm_system','nav_connection','nav_bonded','tgr_ota_status','stream_memalign','stream_free','stream_tick',
        'tap_random','pmu_rtc_epoch','native_log','stock_ctl_post','tdp_rnlink_send','td_gettid'}
OURS={'lock_native_open','lock_dump_any','lock_shell_slot',            # lock-v1/lock_native.c
      'br_copy_question','br_refresh_status','br_receipt_fits',         # recovery-v1: the task-table question, the status, the receipt check,
      'br_update_busy',                                                 # and the update-busy getter (read only: refresh.h)
      'td_init','td_stock_light'}                                       # diagnostics-v1: the LVGL heap words, as the status reads them
LIBRARY={'memcpy','memset','memcmp','strlen'}
EXTERNAL=set(READS)|SHARED|OURS|LIBRARY
WRITES=re.compile(r'\b(re_write|re_unlink|stock_rename|tap_fs_mkdir|tap_fs_fsync|tap_fs_fwrite|tap_fs_fflush|tap_fs_fopen|tap_fs_fileno|'
                  r'fwrite|fopen|unlink|remove|rename|mkdir|rmdir|fsync|fflush|sync|truncate|ftruncate|mount|umount|ioctl|creat|'
                  r'stock_nand_\w+|stock_nor_\w+|stock_ft_\w+|dump_io_\w+|'
                  r'write|pwrite|\w*_write|\w*_unlink|\w*_remove|\w*_rename|\w*_mkdir|\w*_rmdir|\w*_truncate|\w*_f?sync)\s*\(')   # any prefix's write family
def code(text):
    """The text without comments and with every string literal emptied."""
    text=re.sub(r'/\*.*?\*/|//[^\n]*','',text,flags=re.S);return re.sub(r'"(?:\\.|[^"\\])*"','""',text)
def check_sources(texts,spec,folder):
    """texts: {source: text}. Returns the number of re_open calls checked (1)."""
    assert folder=={Path(x).name for x in SOURCES},'src/shell-v1 holds %s'%sorted(folder)
    listed=[r['source'] for r in spec['sources']];assert set(SOURCES)<=set(listed),'build-inputs.json does not list every shell source'
    for e in spec['edits']:assert not str(e.get('target','')).startswith(('shell_','tsh_','tsq_','tsr_')),'an edit enters the shell: %r'%e
    opens=0
    for name,text in texts.items():
        c=re.sub(r'\bextern\b[^;]*;','',code(text));m=WRITES.search(c);assert not m,'%s calls %s'%(name,m.group(1))   # declarations name, calls call
        calls=list(re.finditer(r'\bre_open\s*\(([^()]*)\)',c))
        for call in calls:
            assert re.fullmatch(r'\s*path\s*,\s*SH_READ\s*',call.group(1)),'%s: re_open(%s) is not re_open(path,SH_READ)'%(name,call.group(1));opens+=1
        assert len(re.findall(r'\bre_open\b',c))==len(calls),'%s: a re_open this check cannot read (a call with a nested call, or its address taken)'%name
    assert opens==1,'re_open is called %d times, not once'%opens
    native=code(texts['shell-v1/shell_native.c'])
    m=re.search(r'\benum\s*\{[^}]*\bSH_READ\s*=\s*(\w+)',native);assert m and m.group(1)=='1','SH_READ is not 1 (O_RDONLY)'
    assert len(re.findall(r'\bSH_READ\b',native))==2,'SH_READ is used other than in its one re_open'
    return opens
def source_rule():
    texts={x:(FW/'src'/x).read_text() for x in SOURCES};spec=json.loads((FW/'build-inputs.json').read_text())
    folder={p.name for p in (FW/'src/shell-v1').glob('*.c')}
    n=check_sources(texts,spec,folder)
    native='shell-v1/shell_native.c';t=texts[native];bad=[];tried=[]
    def alter(what,**change):
        tried.append(what)
        new=dict(texts);new.update(change.get('texts',{}))
        try:check_sources(new,change.get('spec',spec),change.get('folder',folder))
        except AssertionError:return
        bad.append(what)
    alter('re_open read-write',texts={native:t.replace('re_open(path,SH_READ)','re_open(path,3)')})
    alter('SH_READ 2',texts={native:t.replace('SH_READ=1','SH_READ=2')})
    alter('a second re_open',texts={native:t.replace('void shell_io_close(int fd)','int x(void){return re_open("/tmp/x",SH_READ);}\nvoid shell_io_close(int fd)')})
    alter('SH_READ elsewhere',texts={native:t.replace('void shell_io_close(int fd)','int y=SH_READ;\nvoid shell_io_close(int fd)')})
    for call in ('re_write(fd,p,n)','re_unlink(path)','stock_rename(a,b)','tap_fs_fopen(path,"wb")','tap_fs_mkdir(path,0)','ioctl(fd,1,0)','tap_fs_fsync(fd)','dump_io_nor(0,p,1)',
                 'write(fd,p,n)','tap_fs_write(fd,p,n)','tap_fs_unlink(path)','stock_remove(path)','tap_fs_rename(a,b)','stock_mkdir(path)','tap_fs_truncate(path,0)','stock_sync()'):
        alter(call,texts={native:t.replace('void shell_io_close(int fd){','void shell_io_close(int fd){(void)'+call+';')})
    alter('a fourth source',folder=folder|{'shell_more.c'})
    alter('an unlisted source',spec=dict(spec,sources=[r for r in spec['sources'] if r['source']!='shell-v1/shell_core.c']))
    alter('an edit into the shell',spec=dict(spec,edits=spec['edits']+[{'target':'shell_request'}]))
    assert not bad,'not refused: '+', '.join(bad)
    return n,len(tried)
def check_link(text=None):
    syms=RO.link_symbols(text)
    for name,addr in syms.items():assert addr&~1 not in RO.FORBIDDEN,'link.ld binds a forbidden flash entry: %s'%name
    for name,addr in READS.items():assert syms.get(name)==addr,'link.ld: %s is not %#x'%(name,addr)
    assert SHARED<=set(syms),'link.ld lacks %s'%sorted(SHARED-set(syms))
    return len(syms)
def library(name):return name in LIBRARY or re.fullmatch(r'__aeabi_mem(cpy|set|clr|move)[48]?',name) is not None
def check_names(undefined):
    """undefined: every symbol the objects leave open, minus what they define themselves."""
    used={x for x in undefined if not x.startswith('__aeabi_')};odd=sorted(x for x in undefined if x not in EXTERNAL and not library(x))
    assert not odd,'the shell objects reference %s, not on the read-only list'%odd
    missing=sorted(EXTERNAL-LIBRARY-used);assert not missing,'listed but not referenced (the list would hide a change): %s'%missing
def check_objects(stock,llvm,out,listed):
    spec=importlib.util.spec_from_file_location('shell_readonly_build',FW/'build.py');build=importlib.util.module_from_spec(spec);spec.loader.exec_module(build)
    build.build(stock,llvm,out,compile_only=True)
    objects=[out/(str(i)+'-shell-v1-'+Path(x).stem+'.o') for i,x in enumerate(listed) if x in SOURCES]
    assert len(objects)==len(SOURCES) and all(o.is_file() for o in objects),'shell objects missing from the compile-only output'
    names=lambda flag:{x for o in objects for x in build.run([llvm/'llvm-nm',flag,'-j',o]).split()}
    outside=names('-u')-names('--defined-only');check_names(outside);return sorted(outside)
def main():
    p=argparse.ArgumentParser();p.add_argument('--stock',type=Path);p.add_argument('--llvm-bin',type=Path);p.add_argument('--out',type=Path)
    p.add_argument('--source-only',action='store_true');a=p.parse_args()
    opens,mutations=source_rule()
    if a.source_only:
        print('PASS shell read-only (sources): %d sources, no write/remove/rename/mkdir/sync/mount/ioctl name, re_open once and read-only, no edit into the shell; %d altered copies refused'%(len(SOURCES),mutations));return
    if not a.stock or not a.llvm_bin:p.error('--stock and --llvm-bin, or --source-only')
    RO.check_stock(a.stock);n=check_link()
    try:check_link((FW/'link.ld').read_text()+'\nextra_write = %#x;\n'%(0x1097_660c|1))
    except AssertionError:pass
    else:raise AssertionError('accepted a NAND block write in link.ld')
    for bad in ('re_write','re_unlink','stock_rename','tap_fs_fopen','tap_fs_mkdir','tap_fs_fsync','ioctl','dump_io_nor','stock_nand_read'):   # the list itself must refuse
        try:check_names(EXTERNAL|{bad})
        except AssertionError:continue
        raise AssertionError('the list accepts '+bad)
    listed=[r['source'] for r in json.loads((FW/'build-inputs.json').read_text())['sources']]
    with tempfile.TemporaryDirectory(prefix='shell-ro-') as tmp:
        root=a.out.resolve() if a.out else Path(tmp)/'run';assert not root.exists(),'Choose a fresh output directory';root.mkdir(parents=True)
        outside=check_objects(a.stock.resolve(),a.llvm_bin.resolve(),root/'build',listed)
    print('PASS shell read-only: sources (re_open once, read-only; %d altered copies refused); link.ld (%d symbols) binds none of %d forbidden flash entries; the %d shell objects reference exactly %d outside symbols'%(mutations,n,len(RO.FORBIDDEN),len(SOURCES),len(outside)))
if __name__=='__main__':main()
