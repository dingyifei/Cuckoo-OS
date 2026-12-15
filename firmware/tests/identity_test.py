"""Build-input identity is path/HEAD/pin independent and input sensitive."""
from pathlib import Path
import copy,importlib.util,json,shutil,tempfile
FW=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('tmg4_build_identity',FW/'build.py');build=importlib.util.module_from_spec(spec);spec.loader.exec_module(build)
def flags(root):return ['-Os','-I',str(root/'src'),'-include',str(root/'src/firmware_profile.h')]
def main():
    inputs=json.loads((FW/'build-inputs.json').read_text());versions=inputs['toolchain'];asset='f758dd6e3cdf5fc6550238df26e46111e9d45d098b9d95f649626ea58210ee1d'
    original=build.build_input_identity(inputs,versions,flags(FW),asset)[1]
    with tempfile.TemporaryDirectory(prefix='tmg4-identity-') as tmp:
        target=Path(tmp)/'different-checkout';target.mkdir()
        for name in ('src','include'):shutil.copytree(FW/name,target/name)
        for name in ('build.py','link.ld','trampolines.S','ImageWireFormat.h'):shutil.copyfile(FW/name,target/name)
        build.HERE=target
        assert build.build_input_identity(inputs,versions,flags(target),asset)[1]==original
        changed=copy.deepcopy(inputs);changed['APSHA256']='0'*64;changed['archive']['sha256']='1'*64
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
    build.HERE=FW
    assert 'identityCarryOver' not in inputs and build.load_spec()==inputs
    print('PASS identity: canonical paths, derived-pin/test exclusion, listed units always in, no per-file pin rows, source/order/toolchain sensitivity, build.py hashed live, identityCarryOver refused, and no HEAD/time dependency')
if __name__=='__main__':main()
