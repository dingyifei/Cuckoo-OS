"""The stock base is never mixed: build.py derives every version label from stockBase, refuses a stock set whose AP, APC1
and BTH come from different builds, refuses a stock ZIP whose package shape is not its base's, and refuses a tree whose
addresses are on another base. The tree's own stock ZIP (1.0.7.22) and one of another base (1.0.6.11), which must be
refused, are read for real from $TURBO_INPUTS, which must be exported. The address tables are held against their
reviewed SHA-256 (tools/rebase_apply.py TABLE_SHA256), and so are the newOnly rows (NEW_ONLY_SHA256)."""
from pathlib import Path
import copy,hashlib,importlib.util,json,os,shutil,struct,tempfile,zipfile
FW=Path(__file__).resolve().parents[1]
BASE,OTHER='1.0.7.22','1.0.6.11'
OFFICIAL='stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip'   # under $TURBO_INPUTS, never in the repository
def sha(data):return hashlib.sha256(data).hexdigest()
def load(path,name):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def refused(call,why,prefix=None):
    """call must refuse; with a prefix, only by an AssertionError whose message starts with it."""
    try:call()
    except AssertionError as e:
        assert prefix is None or str(e).startswith(prefix),'refused for another reason (%r): %s'%(str(e),why);return
    except SystemExit as e:
        assert prefix is None,'exited (%r) instead of an AssertionError %r: %s'%(e.code,prefix,why);return
    raise SystemExit('accepted: '+why)
def repack(path,files,rename={},drop=(),add={},prefix=''):
    """A stored ZIP of `files` with consistent manifest rows, with payloads renamed, dropped or added and names prefixed."""
    rows=[dict(r,Name=rename.get(r['Name'],r['Name'])) for r in json.loads(files['OtaFileInfo.json']) if r['Name'] not in drop]
    data={rename.get(n,n):b for n,b in files.items() if n!='OtaFileInfo.json' and n not in drop}
    for n,b in add.items():
        data[n]=b;rows.append(dict(rows[0],Name=n,Size=len(b),Md5=hashlib.md5(b).hexdigest()))
    data['OtaFileInfo.json']=json.dumps(rows,indent=1).encode()
    with zipfile.ZipFile(path,'w',zipfile.ZIP_STORED) as z:
        for n,b in sorted(data.items()):z.writestr(prefix+n,b)
    return path
def main():
    build=load(FW/'build.py','stock_base_build');rebase=load(FW/'tools/rebase_apply.py','stock_base_rebase');sz=load(FW/'tools/stock_zip.py','stock_base_stock_zip')
    # The bases are the endpoints of the table chain, and the tree is on the newest.
    pairs=[(t[0],t[1]) for t in rebase.TABLES]
    assert build.STOCK_BASES==(pairs[0][0],)+tuple(p[1] for p in pairs)==build.DEFINE_BASES,build.STOCK_BASES
    assert all(a[1]==b[0] for a,b in zip(pairs,pairs[1:])),pairs
    table=rebase.load_table();spec=json.loads((FW/'build-inputs.json').read_text());base=build.stock_base(spec)
    assert base==BASE==build.STOCK_BASES[-1]==table['to'],'this test is written for a tree on '+BASE
    assert build.stock_versions(BASE)=={'SW_VER':'Strix OS 1.0.7','BUILD_VER':'22'}
    flags=build.stock_defines(BASE)
    assert flags.count('-DTD_STOCK_10722=1')==1 and sum(f.endswith('=1') for f in flags)==1
    assert flags==['-DTD_STOCK_10412=0']+['-DTD_STOCK_%s=%d'%(x.replace('.',''),x==BASE) for x in build.DEFINE_BASES],flags
    refused(lambda:build.stock_defines('1.0.5.6'),'defines of an unknown base')
    refused(lambda:build.stock_base({'stockBase':'1.0.5.6'}),'unknown stock base')
    refused(lambda:build.stock_base({}),'missing stock base')
    # 1.0.7.22 is a phone release base, so a tree on it need not be emuOnly, and may; on a base with no phone release (a
    # copy of build.py) it must say so. The AP cap stays below the AP partition less the 8-byte trailer.
    assert build.emu_only({'stockBase':BASE}) is False and build.emu_only({'stockBase':BASE,'emuOnly':True}) is True
    assert build.emu_only(spec) is spec.get('emuOnly',False)
    no_phone=load(FW/'build.py','stock_base_build_no_phone');no_phone.STOCK_SHAPES[BASE]=dict(no_phone.STOCK_SHAPES[BASE],phoneRelease=False)
    refused(lambda:no_phone.emu_only({'stockBase':BASE}),'a tree that is not emuOnly on a base with no phone release','emuOnly:')
    refused(lambda:no_phone.emu_only({'stockBase':BASE,'emuOnly':False}),'emuOnly false on a base with no phone release','emuOnly:')
    assert no_phone.emu_only({'stockBase':BASE,'emuOnly':True}) is True
    assert build.ap_cap(BASE)==10_240_000 and set(build.STARTUP_DESCRIPTORS)==set(build.STOCK_BASES)
    assert build.PARTITION_END-build.FLASH==10_420_224-8 and build.ap_cap(BASE)<build.PARTITION_END-build.FLASH
    # The module address rule (build.module_start): FLASH + stock AP bytes - 8. The address is the table's own record
    # (rebase_apply scans tests/ over the AP windows, so no stock address is typed here).
    line=lambda va:'SECTIONS {\n . = %s;\n __module_start = .;\n}\n'%va;rec,rec6=table['bases'][BASE],table['bases'][OTHER]
    assert rec['stockAPBytes']==9_258_876 and build.module_start(line(rec['moduleVA']),9_258_876,BASE)==int(rec['moduleVA'],16)
    refused(lambda:build.module_start(line(rec6['moduleVA']),9_258_876,BASE),'a link.ld start that is not the base\'s','link.ld module start')
    refused(lambda:build.module_start(line(rec['moduleVA'])*2,9_258_876,BASE),'two module start lines','link.ld: 2 module start lines')
    assert build.tree_module_start()==int(table['moduleVA'][rebase.column(table,base)],16)
    # stockZIPProvenance belongs to a stock ZIP we put together ourselves; 1.0.7.22 is RayNeo's own.
    assert build.package_shape(BASE)['container']=='official' and 'stockZIPProvenance' not in spec and BASE not in sz.PINS
    with tempfile.TemporaryDirectory(prefix='stock-base-inputs-') as tmp:assert Path(build.stock_zip_path(BASE,Path(tmp)))==Path(tmp)/OFFICIAL
    saved=os.environ.pop('TURBO_INPUTS',None)
    try:refused(lambda:build.stock_zip_path(BASE),'the stock ZIP with no TURBO_INPUTS','TURBO_INPUTS is not set')
    finally:
        if saved is not None:os.environ['TURBO_INPUTS']=saved
    # Both stock ZIPs through safe_zip with their pins, then shape, cores and members.
    pin={b:sz.pinned(b) for b in (BASE,OTHER)};paths,files,names={},{},{}
    for b in (BASE,OTHER):
        paths[b]=Path(build.stock_zip_path(b))
        if not paths[b].is_file():raise SystemExit('stock ZIP of %s not found at %s'%(b,paths[b]))
        raw=paths[b].read_bytes();assert sha(raw)==pin[b]['container']['sha256'] and len(raw)==pin[b]['container']['bytes'],b
        files[b],rows=build.safe_zip(paths[b],sha(raw),b);names[b]=sorted(n for n in pin[b]['members'] if n!='OtaFileInfo.json')
        shape=build.package_shape(b);n=len(names[b])
        assert shape['base']==b and sorted(shape['payloads'])==names[b]==sorted(r['Name'] for r in rows) and (shape['manifestRows'],shape['archiveEntries'],shape['unchangedPayloads'])==(n,n+1,n-1),(b,shape)
        assert {n:sha(d) for n,d in files[b].items()}==pin[b]['members'] and build.core_identity(files[b],b)['buildVer']==b.rsplit('.',1)[1]
    members={'stockMembers':{n:pin[BASE]['members'][n] for n in names[BASE]}}
    build.check_stock_members(files[BASE],members,BASE);build.check_stock_members(files[BASE],spec)
    assert spec['stockZIP']==rec['stockZIP']==pin[BASE]['container']['sha256'] and spec['stockAP']==rec['stockAP']==pin[BASE]['members']['nuttx_ap.bin']
    # Mixed cores are refused for every core, and the whole other stock is not the base.
    for core in build.CORES:refused(lambda:build.core_identity({**files[BASE],core:files[OTHER][core]},BASE),'%s set with a %s %s'%(BASE,OTHER,core))
    refused(lambda:build.core_identity(files[OTHER],BASE),'%s stock read as %s'%(OTHER,BASE))
    # A REV_INFO from another build with the right version strings is still a mix.
    bth=files[BASE]['nuttx_bth.bin'];at=bth.index(b'REV_INFO=')+9;forged=bth[:at]+(b'0' if bth[at:at+1]!=b'0' else b'1')+bth[at+1:]
    refused(lambda:build.core_identity({**files[BASE],'nuttx_bth.bin':forged},BASE),'BTH from another REV_INFO')
    refused(lambda:build.check_stock_members({**files[BASE],'nuttx_bth.bin':forged},members,BASE),'unpinned member')
    refused(lambda:build.check_stock_members({**files[BASE],'nuttx_bth.bin':forged},spec),'unpinned member')
    # .data copy: the file offset delta is read from the AP's descriptor, and a descriptor with dst changed is refused.
    ap=files[BASE]['nuttx_ap.bin'];src,end,dst=struct.unpack_from('<3I',ap,0x674);assert rebase.data_file_delta(ap)==dst-(src-build.FLASH)==0x17fbf1e0
    bad=bytearray(ap);bad[0x674+8]^=1;refused(lambda:rebase.data_file_delta(bytes(bad)),'data copy descriptor with dst changed')
    with tempfile.TemporaryDirectory(prefix='stock-base-shape-') as tmp:
        # Package shape: a rename, drop+add, the other base's real ZIP and folder-prefixed names are refused by name (each
        # ZIP passed with its own SHA-256, so the shape check is what refuses). An unchanged repack passes.
        tmp=Path(tmp);f=files[BASE];own=lambda p:build.safe_zip(p,sha(p.read_bytes()),BASE)
        own(repack(tmp/'same.zip',f))
        refused(lambda:own(repack(tmp/'rename.zip',f,rename={'nuttx_ota.bin':'nuttx_ota2.bin'})),'payload renamed','package shape:')
        refused(lambda:own(repack(tmp/'swap.zip',f,drop=('lotties.bin',),add={'unknown_payload.bin':b'\0'*64})),'row dropped and unknown added','package shape:')
        refused(lambda:own(paths[OTHER]),'%s ZIP read as %s'%(OTHER,BASE),'package shape:')
        refused(lambda:own(repack(tmp/'prefix.zip',f,prefix='Strix_OS_1.0.7.22/')),'members under a folder prefix','package shape:')
    # The tree is wholly on its base, and a single stale address makes it neither.
    assert rebase.tree_state(FW)==base
    with tempfile.TemporaryDirectory(prefix='stock-base-') as tmp:
        tree=Path(tmp)/'firmware';shutil.copytree(FW,tree,ignore=shutil.ignore_patterns('build','__pycache__'))
        col=rebase.column(table,base);v=next(x for x in table['values'] if x['name']=='display_unit')
        path=tree/sorted(rebase.sites(v))[0];path.write_text(path.read_text().replace(v[col],v[rebase.other(col)],1))
        refused(lambda:rebase.tree_state(tree,table),'mixed tree')
        assert any('stale' in p for p in rebase.problems(tree,table,base))
        path.write_text(path.read_text().replace(v[rebase.other(col)],v[col],1));assert rebase.tree_state(tree,table)==base
        # A stock address the table does not know (an address of an older stock firmware, and arbitrary flash words) also makes the tree on neither base.
        for unknown in ['0x'+t for t in ('105f6170','10600000','184d0000')]:   # split so this file holds no stock-window token
            extra=tree/'src/common-v1/unknown_address_probe.h';extra.write_text('/* stock address %s */\n'%unknown)
            refused(lambda:rebase.tree_state(tree,table),'unknown stock-window token '+unknown)
            assert any(unknown in p for p in rebase.problems(tree,table,base)),unknown
            extra.unlink()
        assert rebase.tree_state(tree,table)==base
        only=json.loads((tree/'build-inputs.json').read_text())['newOnly']
        assert only['base']==base and any('newOnly' in p for p in rebase.problems(tree,table,table['from']))
        # An edit whose kind is not its table row's (format 2: bw, bl or raw, the same on both bases) makes the tree on
        # neither base.
        assert all(r.get('kind') in ('bw','bl','raw') for r in table['edits']),'a format-2 edit row without a kind'
        flipped=next(r for r in table['edits'] if r['kind'] in ('bw','bl'))['role']
        path=tree/'build-inputs.json';saved=path.read_bytes();bi=json.loads(saved)
        e=next(x for x in bi['edits'] if x['role']==flipped);e['kind']={'bw':'bl','bl':'bw'}[e['kind']]
        path.write_text(json.dumps(bi,indent=2)+'\n')
        refused(lambda:rebase.tree_state(tree,table),'edit %r with its kind flipped'%flipped)
        assert any(p.startswith('edit %r kind '%flipped) for p in rebase.problems(tree,table,base)),'kind flip of %r not reported'%flipped
        path.write_bytes(saved);assert rebase.tree_state(tree,table)==base
        # newOnly rows are held to their reviewed hash. Two functions swapped in link.ld and in their rows agree with
        # themselves and with the stock image, so only the hash catches them; a dropped block is caught too.
        assert rebase.new_only_pin_problems(tree)==[];link=tree/'link.ld';linked=link.read_text();bi=json.loads(saved)
        a,b=(next(r for r in bi['newOnly']['linkld'] if r['symbol']==s) for s in ('re_write','re_unlink'))
        link.write_text(linked.replace('re_write = '+a['address'],'re_write = @').replace('re_unlink = '+b['address'],'re_unlink = '+a['address']).replace('@',b['address']))
        for key in ('address','bytes','counterpart'):a[key],b[key]=b[key],a[key]
        path.write_text(json.dumps(bi,indent=2)+'\n')
        assert rebase.problems(tree,table,base)==[]==rebase.check_stock(tree,table,paths[BASE]),'the swap is caught before the hash'
        assert ['not the reviewed ones' in p for p in rebase.new_only_pin_problems(tree)]==[True],'two swapped newOnly functions pass'
        del bi['newOnly'];path.write_text(json.dumps(bi,indent=2)+'\n');assert rebase.new_only_pin_problems(tree)
        path.write_bytes(saved);link.write_text(linked);assert rebase.tree_state(tree,table)==base
        # An address table with one byte changed is not the reviewed one, and a table with a wrong pad, format or rejected
        # rows is refused.
        assert rebase.table_pin_problems(tree)==[];target=rebase.active_table_path(tree);good=target.read_text()
        target.write_text(good+'\n');assert ['is not the reviewed table' in p for p in rebase.table_pin_problems(tree)]==[True];target.write_text(good)
        wrong=copy.deepcopy(table);e=wrong['edits'][0];key=rebase.column(table,base)+'Pad';e[key]+=1
        assert any(repr(e['role']) in p for p in rebase.problems(tree,wrong,base)),'a wrong pad in the table is not reported'
        for key,value in (('format','turboio-rebase-1'),('rejected',[{'row':'placeholder'}])):
            target.write_text(json.dumps({**json.loads(good),key:value}))
            refused(lambda:rebase.load_table(fw=tree),'table with %s %r'%(key,value));refused(lambda:rebase.table_chain(tree),'chain with %s %r'%(key,value))
        target.write_text(good)
    print('PASS stock base: %s (labels, defines, stock ZIP path and pins, module address), package shapes by name, cores of %s and a forged '
          'REV_INFO refused, tree wholly on its base, stale and unknown stock addresses and a flipped edit kind (%s) refused, address tables '
          'and newOnly rows at their reviewed hashes'%(BASE,OTHER,flipped))
if __name__=='__main__':main()
