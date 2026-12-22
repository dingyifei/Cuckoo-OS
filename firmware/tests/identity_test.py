"""Build-input identity is path/HEAD/pin independent and input sensitive."""
from pathlib import Path
import copy,importlib.util,json,shutil,subprocess,sys,tempfile
FW=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('tmg4_build_identity',FW/'build.py');build=importlib.util.module_from_spec(spec);spec.loader.exec_module(build)
def flags(root):return ['-Os','-I',str(root/'src'),'-include',str(root/'src/firmware_profile.h')]
# The carry-over's refusals with assertions off (python3 -O; S5 fix check G-new-2): this script loads build.py from the
# copy given, calls build_input_identity on each named spec and prints 'refused: <message>' or 'accepted'. It uses no
# assert itself, since -O would remove it.
OPTIMIZED='''import importlib.util,json,sys
from pathlib import Path
root=Path(sys.argv[1]);data=json.loads(Path(sys.argv[2]).read_text())
spec=importlib.util.spec_from_file_location('b',root/'build.py');b=importlib.util.module_from_spec(spec);spec.loader.exec_module(b)
b.HERE=root
print('optimize',sys.flags.optimize)
for name,inputs in data['cases']:
    try:
        b.build_input_identity(inputs,data['versions'],data['flags'],data['asset']);print(name,'accepted')
    except AssertionError as error:print(name,'refused:',error)
'''
def main():
    inputs=json.loads((FW/'build-inputs.json').read_text());versions=inputs['toolchain'];asset='f758dd6e3cdf5fc6550238df26e46111e9d45d098b9d95f649626ea58210ee1d'
    original=build.build_input_identity(inputs,versions,flags(FW),asset)[1]
    with tempfile.TemporaryDirectory(prefix='tmg4-identity-') as tmp:
        target=Path(tmp)/'different-checkout';target.mkdir()
        for name in ('src','include','bth-v1'):shutil.copytree(FW/name,target/name)
        for name in ('build.py','link.ld','trampolines.S','ImageWireFormat.h'):shutil.copyfile(FW/name,target/name)
        build.HERE=target
        assert build.build_input_identity(inputs,versions,flags(target),asset)[1]==original
        changed=copy.deepcopy(inputs);changed['APSHA256']='0'*64;changed['archive']={'sha256':'1'*64}
        for edit in changed['edits']:
            if edit['kind']!='raw':edit['after']='abcd'
        assert build.build_input_identity(changed,versions,flags(target),asset)[1]==original
        changed=copy.deepcopy(inputs);changed['sources'].reverse();assert build.build_input_identity(changed,versions,flags(target),asset)[1]!=original
        modified=target/'src/firmware_profile.h';old=modified.read_bytes();modified.write_bytes(old+b'\n/* changed source input */\n');assert build.build_input_identity(inputs,versions,flags(target),asset)[1]!=original;modified.write_bytes(old)
        root_header=target/'ImageWireFormat.h';old_header=root_header.read_bytes();root_header.write_bytes(old_header+b'\n/* changed consumed header */\n');assert build.build_input_identity(inputs,versions,flags(target),asset)[1]!=original;root_header.write_bytes(old_header)
        (target/'src/identity_test.c').write_text('test fixture must not affect firmware identity\n');assert build.build_input_identity(inputs,versions,flags(target),asset)[1]==original
        # A listed unit named like a test (src/font-v1/font_test.c is compiled into the module) is in the identity: the
        # outputs, not per-file rows, pin every compiled unit's bytes.
        named=[row['source'] for row in inputs['sources'] if row['source'].endswith(('_test.c','.test.c'))]
        for name in named:
            unit=target/'src'/name;old_unit=unit.read_bytes();unit.write_bytes(old_unit+b'\n/* changed listed unit */\n')
            assert build.build_input_identity(inputs,versions,flags(target),asset)[1]!=original,'listed unit %s is not in the identity'%name
            unit.write_bytes(old_unit)
        assert build.build_input_identity(inputs,versions,flags(target),asset)[1]==original
        # Unit rows hold their path only; a per-file sha256 row (or bth.linkScriptSHA256) is refused, never left unchecked,
        # and the refusal names the row's file.
        for where,key in (('sources','source'),('extras','path'))+((('bth.sources','path'),) if 'bth' in inputs else ()):
            stale=copy.deepcopy(inputs);rows=stale['bth']['sources'] if where=='bth.sources' else stale[where]
            rows[-1]['sha256']='0'*64
            try:build.build_input_identity(stale,versions,flags(target),asset);raise SystemExit('a %s sha256 row was accepted'%where)
            except AssertionError as error:
                assert 'build-inputs.json %s row %s carries sha256'%(where,rows[-1][key]) in str(error),error
        if 'bth' in inputs:
            stale=copy.deepcopy(inputs);stale['bth']['linkScriptSHA256']='0'*64
            try:build.build_input_identity(stale,versions,flags(target),asset);raise SystemExit('bth.linkScriptSHA256 was accepted')
            except AssertionError as error:assert 'bth.linkScriptSHA256 (bth-v1/bth_link.ld) is gone' in str(error),error
        # The Bluetooth module is in the identity: a build that differs only there has another build code. So are its input keys;
        # its output pins, the stock witnesses and another base's link script are not. A tree without the block has nothing of it.
        if 'bth' in inputs:
            identity=lambda data:build.build_input_identity(data,versions,flags(target),asset)
            script=build.bth_link_script(inputs['stockBase'])
            units=[row['path'] for row in inputs['bth']['sources']]+['bth-v1/bth_profile.h','bth-v1/bth_state.h','bth-v1/'+script.name]
            for name in units:
                unit=target/name;old_unit=unit.read_bytes();unit.write_bytes(old_unit+b'\n/* changed Bluetooth unit */\n')
                assert identity(inputs)[1]!=original,'%s is not in the identity'%name
                unit.write_bytes(old_unit)
            for other in sorted((target/'bth-v1').glob('*.ld')):
                if other.name==script.name:continue
                old_unit=other.read_bytes();other.write_bytes(old_unit+b'\n/* not this base */\n');assert identity(inputs)[1]==original,other.name;other.write_bytes(old_unit)
            def bth(change):
                data=copy.deepcopy(inputs);change(data['bth']);return identity(data)[1]
            raw=next(i for i,e in enumerate(inputs['bth']['edits']) if e['kind']=='raw');linked=next(i for i,e in enumerate(inputs['bth']['edits']) if e['kind']!='raw')
            for why,change in (('moduleVA',lambda b:b.update(moduleVA='0x0c000000')),('sources',lambda b:b['sources'].reverse()),('an edit less',lambda b:b['edits'].pop()),
                               ('raw after',lambda b:b['edits'][raw].update(after='00000000')),('before',lambda b:b['edits'][raw].update(before='00000000')),
                               ('target',lambda b:b['edits'][linked].update(target='another_hook'))):
                assert bth(change)!=original,'bth %s is not in the identity'%why
            for why,change in (('output pins',lambda b:b.update(moduleBytes=1,moduleSHA256='0'*64,BTHBytes=1,BTHSHA256='1'*64)),
                               ('linked after',lambda b:b['edits'][linked].update(after='abcd')),('stockSymbols',lambda b:b.update(stockSymbols={}))):
                assert bth(change)==original,'bth %s is in the identity'%why
            without=copy.deepcopy(inputs);del without['bth'];manifest,digest=identity(without)
            assert digest!=original and 'bth' not in manifest and not any(name.startswith('bth-v1/') for name,_ in manifest['files'])
            assert identity(inputs)[1]==original
        changed=copy.deepcopy(versions);changed['clang']+=' changed';assert build.build_input_identity(inputs,changed,flags(target),asset)[1]!=original
        assert build.build_input_identity(inputs,versions,flags(target),asset)[1]==original
        # build.py is a build input, always hashed live: any edit to it moves the identity. identityCarryOver, which once froze
        # its contribution, is gone: a spec that still carries the key is refused, by the identity and by load_spec.
        script=target/'build.py';old_script=script.read_bytes()
        script.write_bytes(old_script+b'\n# changed build script\n')
        assert build.build_input_identity(inputs,versions,flags(target),asset)[1]!=original
        script.write_bytes(old_script)
        assert build.build_input_identity(inputs,versions,flags(target),asset)[1]==original
        for row in ({'build.py':{'carried':'f'*64,'live':build.sha(old_script)}},{'build.py':'f'*64},{}):
            carried=copy.deepcopy(inputs);carried['identityCarryOver']=row
            try:build.build_input_identity(carried,versions,flags(target),asset);raise SystemExit('identityCarryOver %r was accepted'%(row,))
            except AssertionError as error:assert 'identityCarryOver is gone' in str(error),error
        (target/'build-inputs.json').write_text(json.dumps({**inputs,'identityCarryOver':{}}))
        try:build.load_spec();raise SystemExit('load_spec accepted identityCarryOver')
        except AssertionError as error:assert 'identityCarryOver is gone' in str(error),error
        # The port requires a retired identity to be refused even with assertions disabled.
        cases=Path(tmp)/'optimized.json'
        cases.write_text(json.dumps({'versions':versions,'flags':flags(target),'asset':asset,
                                     'cases':[['obsolete',carried]]}))
        r=subprocess.run([sys.executable,'-O','-I','-B','-c',OPTIMIZED,str(target),str(cases)],capture_output=True,text=True)
        assert r.returncode==0 and r.stdout.startswith('optimize 1\nobsolete refused: build-inputs.json identityCarryOver is gone:'),r.stdout+r.stderr
    build.HERE=FW
    # An emulator-only identity names itself (S5 review B2-6): emuOnly true puts emuOnly true in the manifest and moves
    # the identity; emuOnly false or absent gives the release manifest, without the key. The tree's own follows its flag.
    plain=copy.deepcopy(inputs);plain.pop('emuOnly',None)
    release,release_sha=build.build_input_identity(plain,versions,flags(FW),asset)
    emu,emu_sha=build.build_input_identity(dict(plain,emuOnly=True),versions,flags(FW),asset)
    assert emu.get('emuOnly') is True and emu_sha!=release_sha,'the identity of an emuOnly tree must carry emuOnly true'
    assert 'emuOnly' not in release and build.build_input_identity(dict(plain,emuOnly=False),versions,flags(FW),asset)==(release,release_sha)
    assert build.build_input_identity(inputs,versions,flags(FW),asset)[0].get('emuOnly') is (True if inputs.get('emuOnly') else None)
    assert 'identityCarryOver' not in inputs and build.load_spec()==inputs
    print('PASS identity: canonical paths, derived-pin/test exclusion, listed units always in, the files and inputs of the Bluetooth module in, no per-file pin rows, source/order/toolchain sensitivity, build.py hashed live, identityCarryOver refused, and no HEAD/time dependency')
if __name__=='__main__':main()
