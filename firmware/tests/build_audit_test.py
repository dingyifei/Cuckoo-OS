"""build.py's build() and audit(), from the stock ZIP to the audited package, on a made-up stock release: 19 small members with the
version blocks, startup descriptors and manifest of 1.0.7.22's shape, and a stand-in for the compiler and linker that hands out modules
made here. So every check that stands between a wrong image and a release is seen to refuse, not only to pass on the good build:
- build(): the ZIP is stock, the module, the padding and the edits, worked out here a second time; it refuses edit sites that are not
  stock's, a trampoline whose displaced bytes or jump back are wrong, a recovery table that is not this build's, a second function at the
  backup worker's address, and test code that only an emulator image may hold;
- audit(): a changed ZIP whose sizes and hashes all agree again (as a fault in build() would leave them) is refused for each rule: bytes
  outside the edits, edits over each other, the module's own bytes, the header, the trailer, each startup descriptor, the version block, the
  padding after the module, the name of a fault-injection twin, and the same for the Bluetooth core with its partition limit;
- safe_zip(): a member that is a symlink, and one with the right size and another MD5;
- bth_check_stock_symbols(): a stock address in the link script that no pin covers.
No RayNeo bytes, no container, no device."""
from pathlib import Path
import contextlib,copy,hashlib,importlib.util,json,struct,tempfile,zipfile
FW=Path(__file__).resolve().parents[1]
BASE='1.0.7.22'
def load(path,name):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
build=load(FW/'build.py','build_audit_build');elf32=load(FW/'tests/stock_abi_test.py','build_audit_elf').elf32
FLASH,BTH=0x10190000,0x0c000000
DESCRIPTORS=(0x408,0x414,0x574,0x580,0x58c,0x5a0,0x674)   # written out by hand: 1.0.7.22's startup copies (SRAM data at +0x5a0)
sha=lambda data,kind='sha256':hashlib.new(kind,data).hexdigest()
def refused(call,why,text=''):
    try:call()
    except (AssertionError,ValueError) as error:
        if text in str(error):return
        raise SystemExit('refused for the wrong reason: %s: %r'%(why,str(error)))
    raise SystemExit('accepted: '+why)
def image(core,size,head):
    """A made-up core: no two neighbouring bytes alike, its version block at +0x20 or, in the AP, behind the descriptors."""
    data=bytearray((i*37+(i>>8)*11+7)&0xff|1 for i in range(size));data[:len(head)]=head
    block=('\0SW_VER="Strix OS 1.0.7"\0BUILD_VER=22\0REV_INFO=%s:nx_bestbsp_%s\0'%('ab12cd34',core)).encode();at=0x700 if core=='ap' else 0x20
    data[at:at+len(block)]=block;return bytes(data)
AP=bytearray(image('ap',0x800,b'\xff\xff\xff\xff'));AP[0x140:0x144]=bytes.fromhex('80b500af');AP=bytes(AP)   # push {r7,lr}; add r7,sp,#0
BTHCORE=image('bth',0x200,b'\xff\xff\xff\xff')
def at(data,where,value):return data[:where]+value+data[where+len(value):]
def rows_of(files,rows):
    return [{**r,'Size':len(files[r['Name']]),'Md5':sha(files[r['Name']],'md5')} for r in rows]
def stock_release():
    names=list(build.package_shape(BASE)['payloads']);first=list(build.RECOVERY_MEMBERS)
    files={n:b'made-up '+n.encode() for n in names}|{'nuttx_ap.bin':AP,'nuttx_bth.bin':BTHCORE,'nuttx_apc1.bin':image('apc1',0x100,b'')}
    rows=[{'Name':n,'Version':'1','Size':0,'Md5':'','BurnMode':(1 if i<5 else 2) if n in first else 3} for i,n in enumerate(first+[n for n in names if n not in first])]
    return files,rows_of(files,rows)
def write(path,files,rows):
    build.write_archive(path,{**files,'OtaFileInfo.json':(json.dumps(rows,indent=2)+'\n').encode()});return path
def edit(role,at,start,before,kind,**more):
    return {'offset':hex(at),'address':'0x%08x'%(start+at),'before':before.hex(),'role':role,'kind':kind,**more}
AP_VA,BTH_VA=FLASH+len(AP)-8,BTH+len(BTHCORE)-8
TABLE=32;MODULE=TABLE+224+8192+2   # code, 16 spare bytes, the recovery table at +32, two bytes more, so the AP needs padding
def bw(site,target):
    """A B.W, encoded here on its own: both directions, near enough that the two J bits are 1."""
    delta=target-site-4;assert -(1<<20)<=delta<(1<<20);return struct.pack('<HH',0xf000|(0x400 if delta<0 else 0)|delta>>12&0x3ff,0xb800|delta>>1&0x7ff)
bl=lambda site,target:(lambda a,b:struct.pack('<HH',a,b|0x4000))(*struct.unpack('<HH',bw(site,target)))
CODE=bytes.fromhex('00bf7047')*2+bytes.fromhex('80b500af')+bw(AP_VA+12,FLASH+0x144)+bytes(16)   # hook_one, hook_two, stock_two: the displaced bytes and the jump back
BTHCODE=bytes.fromhex('00bf7047')
def toolchain(code=CODE,table=None,more={},drift=0):
    """A stand-in for build.py run(): every module is CODE and the table that build.py gave the assembler (or another one). more: further functions; drift: how far
    the table's symbol is from the table."""
    where={'hook_one':AP_VA,'hook_two':AP_VA+4,'stock_two':AP_VA+8,'rw_worker_entry':AP_VA+2,**more};marks={'__module_start':AP_VA,'__module_end':AP_VA+MODULE,'br_image_table':AP_VA+TABLE+drift}
    def run(arguments):
        a=[str(x) for x in arguments];tool=Path(a[0]).name
        if '--version' in a:return tool+' of the test\n'
        if tool=='llvm-nm':
            symbols={'__bth_module_start':BTH_VA,'__bth_module_end':BTH_VA+4,'bth_rx_hook':BTH_VA} if 'bth' in Path(a[-1]).name else {**where,**marks}
            return '' if '-u' in a else ''.join('%s T %x\n'%row for row in symbols.items())
        out=Path(a[-1] if tool=='llvm-objcopy' else a[a.index('-o')+1])
        if tool=='llvm-objcopy':out.write_bytes(BTHCODE if 'bth' in out.name else code+(table or (out.parent/'recovery.bin').read_bytes())+b'\x01\x02')
        elif tool=='ld.lld':out.write_bytes(elf32([(n,v|1,1,2,1) for n,v in where.items()],(AP_VA,MODULE)))
        return ''
    return run
@contextlib.contextmanager
def patched(**names):
    was={n:getattr(build,n) for n in names}
    for n,v in names.items():setattr(build,n,v)
    try:yield
    finally:
        for n,v in was.items():setattr(build,n,v)
def main():
    with tempfile.TemporaryDirectory(prefix='build-audit-') as tmp:
        tmp=Path(tmp);stock,rows=stock_release();stock_zip=write(tmp/'stock.zip',stock,rows);n=0
        spec={'stockBase':BASE,'stockZIP':sha(stock_zip.read_bytes()),'stockAP':sha(AP),'stockMembers':{k:sha(v) for k,v in stock.items()},
              'toolchain':{'clang':'clang of the test','lld':'ld.lld of the test'},'moduleVA':hex(AP_VA),'sources':[{'source':'recovery-v1/worker.c'}],'extras':[],'editCount':3,
              'edits':[edit('Raw',0x100,FLASH,AP[0x100:0x102],'raw',after='0000',pad=0),edit('Call site one',0x120,FLASH,AP[0x120:0x126],'bl',target='hook_one',pad=1),
                       edit('Entry trampoline two',0x140,FLASH,AP[0x140:0x144],'bw',target='hook_two',pad=0)],
              'bth':{'moduleVA':hex(BTH_VA),'sources':[],'editCount':2,'stockSymbols':{'bth_made_up':{'address':'0x0c000101','bytes':BTHCORE[0x100:0x104].hex()}},
                     'edits':[edit('Rx',0x120,BTH,BTHCORE[0x120:0x124],'bw',target='bth_rx_hook'),edit('Literal',0x140,BTH,BTHCORE[0x140:0x144],'raw',after='00000000')]}}
        # The checks against this tree's own tables have tests of their own (new_only_test.py, stock_base_test.py); here only that both ask them.
        asked=[]
        def ask(name,answer=None):return lambda *a,**k:(asked.append(name),answer)[1]
        identity=({},'1f'*32)
        def built(change=None,**tools):
            nonlocal n
            n+=1;tree=copy.deepcopy(spec)
            if change:change(tree)
            with patched(run=toolchain(**tools),load_spec=lambda:tree,rebase_state=ask('rebase_state',BASE),tree_module_start=ask('tree_module_start'),
                         build_input_identity=lambda *a:identity,bth_link_symbols=lambda root=None,base=None:{'bth_made_up':0x0c000101}):
                build.build(stock_zip,Path('/no-llvm'),tmp/('out%d'%n))
            return tmp/('out%d'%n)
        with patched(check_new_only=ask('check_new_only'),check_emu_overlay=ask('check_emu_overlay')):
            # The good build, and its image worked out here.
            out=built();assert sorted(asked)==['check_emu_overlay']*2+['check_new_only']*2+['rebase_state','tree_module_start'],asked
            made=json.loads((out/'build-inputs.pinned.json').read_text());archive=out/build.archive_name(base=BASE)
            with zipfile.ZipFile(archive) as z:
                files={i:z.read(i) for i in z.namelist()}   # the same build gives the same ZIP on any day: sorted names, one fixed date, mode 0600, deflate
                assert [(i.filename,i.date_time,i.external_attr>>16,i.compress_type) for i in z.infolist()]==[(i,(2026,10,27,0,0,0),0o100600,8) for i in sorted(files)]
            new_rows=json.loads(files.pop('OtaFileInfo.json'));ap,bth=files['nuttx_ap.bin'],files['nuttx_bth.bin'];table=(out/'recovery.bin').read_bytes()
            want=bytearray(AP[:-8]+CODE+table+b'\x01\x02'+bytes(2)+AP[-8:]);assert len(want)%4==0 and struct.unpack('<I',table[:4])[0]==len(want)
            want[0x100:0x102]=bytes(2);want[0x120:0x126]=bl(FLASH+0x120,AP_VA)+bytes.fromhex('00bf');want[0x140:0x144]=bw(FLASH+0x140,AP_VA+4)
            assert ap==bytes(want),'the AP is not stock, the module, two zero bytes and the three edits'
            want=bytearray(BTHCORE[:-8]+BTHCODE+BTHCORE[-8:]);want[0x120:0x124]=bw(BTH+0x120,BTH_VA);want[0x140:0x144]=bytes(4)
            assert bth==bytes(want) and new_rows==rows_of(files,rows) and {k for k in files if files[k]!=stock[k]}=={'nuttx_ap.bin','nuttx_bth.bin'}
            assert build.audit(stock_zip,archive,made)['passed'] is True
            # build(): what it must not turn into an image.
            def other(at,value,row=1,part=None):
                def change(tree):(tree if part is None else tree[part])['edits'][row][at]=value
                return change
            refused(lambda:built(other('before','000000000000')),'an edit whose site does not hold the bytes it replaces')
            refused(lambda:built(other('before','00000000',0,'bth')),'a Bluetooth edit on other stock bytes','pin mismatch: bth edit Rx before')
            for wrong in ('80b400af','80b501af'):refused(lambda:built(code=at(CODE,8,bytes.fromhex(wrong))),'a trampoline that runs %s and not the bytes it displaces'%wrong)
            for back in (0x140,0x146):refused(lambda:built(code=at(CODE,12,bw(AP_VA+12,FLASH+back))),'a trampoline that returns to +%#x and not behind its site'%back)
            refused(lambda:built(table=table[:40]+b'\0'+table[41:]),'a module with another recovery table','recovery: final layout drift or stale table')
            for drift in (-4,4):refused(lambda:built(drift=drift),'a recovery table %d bytes from its symbol'%-drift,'recovery: final layout drift or stale table')
            refused(lambda:built(more={'folded':AP_VA+2}),"another function at the backup worker's address",'module symbol rw_worker_entry: folded at the same address')
            for what in (dict(more={'re_idle_read':AP_VA+16}),dict(more={'br_fault_step':AP_VA+16}),dict(code=at(CODE,16,b'[BRF] fault'))):refused(lambda:built(**what),'emulator test code in a release image: %s'%what,'emulator-only code in a module that is not emuOnly')
            # audit(): the package with some bytes changed and every size and hash made right again, so that only the rule itself can refuse it.
            def package(changes,edits=(),bth_edits=(),name=None,twin=0):
                nonlocal n
                n+=1;now={**files,**changes};tree=copy.deepcopy(made);folder=tmp/('package%d'%n);folder.mkdir();a,b=now['nuttx_ap.bin'],now['nuttx_bth.bin'];start=len(AP)-8
                if set(changes)-{'nuttx_ap.bin'}:   # the AP's recovery table names the other cores and files, so it follows them
                    a=now['nuttx_ap.bin']=at(a,start+TABLE,build.recovery_table(now,rows,len(a)));tree['moduleSHA256']=sha(a[start:start+MODULE])
                tree['edits']+=edits;tree['editCount']+=len(edits);tree['bth']['edits']+=bth_edits;tree['bth']['editCount']+=len(bth_edits)
                path=write(folder/(name or archive.name),now,rows_of(now,rows));raw=path.read_bytes()
                tree.update(APBytes=len(a),APSHA256=sha(a),archive={'bytes':len(raw),'sha256':sha(raw),'md5':sha(raw,'md5')});tree['bth'].update(BTHBytes=len(b),BTHSHA256=sha(b))
                return lambda:build.audit(stock_zip,path,tree,twin)
            def named(core,start,where,value,role='Planted'):return [edit(role,where,start,core[where:where+len(value)],'raw',after=value.hex(),pad=0)]
            assert package({})()['passed'] is True and package({'nuttx_ap.bin':at(ap,0x200,b'\0')},named(AP,FLASH,0x200,b'\0'))()['passed'] is True   # a listed edit is no fault
            assert package({'nuttx_bth.bin':at(bth,0x180,b'\0')},bth_edits=named(BTHCORE,BTH,0x180,b'\0'))()['passed'] is True
            for where in (0x10,0x200,0x126,len(AP)-9):refused(package({'nuttx_ap.bin':at(ap,where,b'\0')}),'an AP byte at %#x that no edit names'%where)
            for where in (0x18,0x180,0x124,len(BTHCORE)-9):refused(package({'nuttx_bth.bin':at(bth,where,b'\0')}),'a Bluetooth byte at %#x that no edit names'%where)
            refused(package({},named(AP,FLASH,0x200,b'\0')),'a listed edit that the AP does not carry');refused(package({},bth_edits=named(BTHCORE,BTH,0x180,b'\0')),'a listed edit that the Bluetooth core does not carry')
            twice=copy.deepcopy(made['edits'][0]);refused(package({},[{**twice,'role':'Raw again'}]),'two edits on one site')
            twice=copy.deepcopy(made['bth']['edits'][1]);refused(package({},bth_edits=[{**twice,'role':'Literal again'}]),'two Bluetooth edits on one site')
            for where in (0xff,0x101):   # half on the edit at +0x100, from either side
                refused(package({},[{**named(AP,FLASH,where,b'..')[0],'after':ap[where:where+2].hex()}]),'an edit at %#x that runs into another'%where)
            for where in (0x13e,0x142):
                refused(package({},bth_edits=[{**named(BTHCORE,BTH,where,b'....')[0],'after':bth[where:where+4].hex()}]),'a Bluetooth edit at %#x that runs into another'%where)
            # The module itself, in both cores, and the hash of each whole image.
            for where in (0,len(CODE)-1,MODULE-1):refused(package({'nuttx_ap.bin':at(ap,len(AP)-8+where,bytes([ap[len(AP)-8+where]^1]))}),'another byte at +%#x of the module'%where)
            for where in (0,3):refused(package({'nuttx_bth.bin':at(bth,len(BTHCORE)-8+where,bytes([bth[len(BTHCORE)-8+where]^1]))}),'another byte at +%d of the Bluetooth module'%where)
            assert package({'nuttx_bth.bin':bth[:-8]+bytes(4)+bth[-8:]})()['passed'] is True
            for where in range(4):refused(package({'nuttx_bth.bin':bth[:-8]+at(bytes(4),where,b'\1')+bth[-8:]}),'a byte %d behind the Bluetooth module'%where)
            for part,key in ((None,'APSHA256'),('bth','BTHSHA256')):
                tree=copy.deepcopy(made);(tree if part is None else tree[part])[key]='0'*64;refused(lambda:build.audit(stock_zip,archive,tree),'an image that is not the recorded %s'%key)
            # Not even a listed edit may touch these.
            refused(package({'nuttx_ap.bin':at(ap,8,b'\0')},named(AP,FLASH,8,b'\0')),'an edit in the AP header')
            refused(package({'nuttx_bth.bin':at(bth,8,b'\0')},bth_edits=named(BTHCORE,BTH,8,b'\0')),'an edit in the Bluetooth header')
            for where in DESCRIPTORS:
                for k in (0,11):refused(package({'nuttx_ap.bin':at(ap,where+k,b'\0')},named(AP,FLASH,where+k,b'\0')),'an edit in the startup descriptor at %#x'%where)
            where=AP.index(b'REV_INFO=')+9;refused(package({'nuttx_ap.bin':at(ap,where,b'0')},named(AP,FLASH,where,b'0')),'an AP that names another stock build','come from different stock builds')
            for what,core,data in (('AP','nuttx_ap.bin',ap),('Bluetooth core','nuttx_bth.bin',bth)):refused(package({core:data[:-1]+b'\0'}),'another trailer of the '+what)
            for where in (len(ap)-9,len(ap)-10):refused(package({'nuttx_ap.bin':at(ap,where,b'\1')}),'a byte at %#x behind the module'%where)
            refused(package({'smf.json':b'made-up smf.JSON'}),'another companion file')
            name=build.twin_archive_name(BASE,'%s-INJECT-3'%build.release_label());refused(package({},name=name),'a fault-injection twin as a normal build','inject twin:')
            refused(package({},twin=3),'a normal name for a twin','inject twin:');assert package({},name=name,twin=3)()['passed'] is True
        # The Bluetooth core's own partition: 0x180000 bytes, written out by hand (nuttx_ota.bin's table), and not one more.
        big=BTHCORE[:-8]+bytes(0x180000-len(BTHCORE))+BTHCORE[-8:]
        for more,call in ((0,lambda check:check()),(4,lambda check:refused(check,'a Bluetooth core over its partition','partition cap'))):
            data=big[:-8]+bytes(more)+big[-8:];record={'BTHBytes':len(data),'BTHSHA256':sha(data),'edits':[],'editCount':0,'moduleVA':hex(BTH_VA),'moduleBytes':4,'moduleSHA256':sha(bytes(4))}
            call(lambda:build.audit_bth(BTHCORE,data,record))
        # A stock address that the link script names and no pin covers, or the other way round.
        for linked,pins in ((('bth_made_up','bth_second'),('bth_made_up',)),(('bth_made_up',),('bth_made_up','bth_second'))):
            row=spec['bth']['stockSymbols']['bth_made_up']
            with patched(bth_link_symbols=lambda root=None,base=None:{k:0x0c000101 for k in linked}):
                refused(lambda:build.bth_check_stock_symbols(BTHCORE,{'stockSymbols':{k:row for k in pins}},BASE),'link script %s, pins %s'%(linked,pins),'pin mismatch: bth.stockSymbols names')
        # safe_zip: every row's MD5 and size, each alone, and no symlink.
        own=lambda path:build.safe_zip(path,sha(path.read_bytes()),BASE)
        for key,value in (('Md5','0'*32),('Size',1)):
            wrong=copy.deepcopy(rows);wrong[0][key]=value;refused(lambda:own(write(tmp/('row-%s.zip'%key),stock,wrong)),'a manifest row with another '+key)
        link=tmp/'link.zip'
        with zipfile.ZipFile(link,'w') as z:
            for i,(name,data) in enumerate({**stock,'OtaFileInfo.json':json.dumps(rows).encode()}.items()):
                info=zipfile.ZipInfo(name);info.external_attr=(0o120777 if i==0 else 0o100600)<<16;z.writestr(info,data)
        refused(lambda:own(link),'a member that is a symlink')
    print('PASS build and audit: on a made-up stock release the ZIP is stock, the module and the edits, byte for byte; build() refuses an edit site that is not stock\'s, a wrong trampoline, '
          'a stale recovery table, a shared worker address and emulator test code; audit() refuses every byte, header, trailer, descriptor, version and padding that no rule allows, in both cores, however well the hashes agree')
if __name__=='__main__':main()
