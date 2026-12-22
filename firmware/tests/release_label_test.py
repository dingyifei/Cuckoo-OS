"""The release label comes from RELEASE, never from the folder name (build.py archive name and phone_pins.py)."""
from pathlib import Path
import importlib.util,json,re,shutil,subprocess,sys,tempfile
FW=Path(__file__).resolve().parents[1]
def load(path,name):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def release_inputs():
    """The tree's build-inputs.json for a fixture with a release label: as it is on a release tree; on an emuOnly tree
    (the 1.0.7.22 port) the same inputs on stock 1.0.6.11, a phone release base, with emuOnly false."""
    inputs=json.loads((FW/'build-inputs.json').read_text())
    return inputs if not inputs.get('emuOnly') else dict(inputs,stockBase='1.0.6.11',emuOnly=False)
def stage(root,label,folder):
    """A copy of the two label readers inside a folder with a deliberately misleading name."""
    tree=root/folder;(tree/'tools').mkdir(parents=True)
    shutil.copyfile(FW/'build.py',tree/'build.py');shutil.copyfile(FW/'tools/phone_pins.py',tree/'tools/phone_pins.py')
    (tree/'build-inputs.json').write_text(json.dumps(release_inputs(),indent=2)+'\n')
    if label is not None:(tree/'RELEASE').write_text(label)
    return tree
def product(label):
    """The rename (tmg24): CuckooOS from TMG24 on; TMG23 and earlier, and every non-TMG label, keep TurboIO."""
    m=re.match(r'TMG([0-9]+)(?![0-9])',label)
    return 'CuckooOS' if m and int(m.group(1))>=24 else 'TurboIO'
def want_name(base,label,emu):
    return 'StrixOS-%s-%s-%s-%s.zip'%(base,product(label),label,'EMU-ONLY-NOT-FOR-DEVICE' if emu else 'CANDIDATE-NOT-APPROVED')
def refused(f,why,start='emuOnly:'):
    """Refusals of the emuOnly rules are AssertionErrors whose message starts with emuOnly: (or the given start)."""
    try:f()
    except AssertionError as e:
        assert str(e).startswith(start),(why,str(e));return
    except OSError as e:raise SystemExit('accepted: %s (it went on to read a file: %s)'%(why,e))
    raise SystemExit('accepted: '+why)
def optimized(tree,base):
    """`build.py --show archive-name --base <base>` of a tree, run with assertions off (python3 -O)."""
    return subprocess.run([sys.executable,'-O','-I','-B',str(tree/'build.py'),'--show','archive-name','--base',base],capture_output=True,text=True)
def main():
    release=(FW/'RELEASE').read_text()
    build=load(FW/'build.py','release_label_build');pins=load(FW/'tools/phone_pins.py','release_label_pins')
    inputs=json.loads((FW/'build-inputs.json').read_text());base=inputs['stockBase'];emu=build.emu_only(inputs)
    if emu:
        # An emuOnly tree (1.0.7.22 at the port): an EMU-ONLY-<NAME> label, read by build.py; the phone pin tool refuses it.
        assert re.fullmatch(r'EMU-ONLY-[A-Z0-9]+\n',release) and 'TMG' not in release,'RELEASE of an emuOnly tree is one EMU-ONLY-<NAME> label and a newline'
        try:pins.release_label()
        except ValueError:pass
        else:raise SystemExit('phone_pins.py read the EMU label of an emuOnly tree')
    else:
        assert re.fullmatch(r'TMG[0-9]+\n',release),'RELEASE is exactly one label and a newline'
    label=release.strip()
    # The real tree: the readers agree with the file, and the pinned archive name has no stored copy.
    assert build.release_label()==label and (emu or pins.release_label()==label)
    assert base in build.STOCK_BASES
    assert build.archive_name()==want_name(base,label,build.emu_only(inputs))
    # The stock base in the name comes from build-inputs.json stockBase too, never from a folder name. A base that can
    # never be a phone release (phoneRelease False) gets the EMU name, and asking for the candidate name is refused. An
    # emuOnly tree's EMU label takes no candidate name on any base (S3 review F2): a phone base given to it is refused.
    for other in build.STOCK_BASES:
        phone=build.package_shape(other)['phoneRelease']
        assert build.archive_name(base=other,emu_only=True)==want_name(other,label,True)
        if not phone:
            assert build.archive_name(base=other)==want_name(other,label,True)
            refused(lambda:build.archive_name(base=other,emu_only=False),'candidate name for %s'%other)
        elif emu:
            refused(lambda:build.archive_name(base=other),'the candidate name under the EMU label %s on %s'%(label,other))
            refused(lambda:build.archive_name(base=other,emu_only=False),'the candidate name under the EMU label %s on %s'%(label,other))
        else:
            assert build.archive_name(base=other)==want_name(other,label,False)
            assert build.archive_name(base=other,emu_only=False)==want_name(other,label,False)
        # The same query run as a script with assertions off (python3 -O, S5 review B2-1): the refusal is an explicit
        # raise, so it stays; a release label still gets the candidate name.
        if phone:
            r=optimized(FW,other)
            if emu:assert r.returncode and r.stderr.strip().splitlines()[-1].startswith('AssertionError: emuOnly: the EMU label'),('-O',other,r.stdout,r.stderr)
            else:assert r.returncode==0 and r.stdout.strip()==want_name(other,label,False),('-O',other,r.stdout,r.stderr)
    if emu:
        # The audit's name check (S5 review B2-5): an emuOnly tree's ZIP must carry exactly its archive name, so the same
        # EMU tail under a release label, or another base, is refused before the ZIP is read.
        for other_name in ('StrixOS-%s-CuckooOS-TMG25-EMU-ONLY-NOT-FOR-DEVICE.zip'%base,want_name('1.0.6.11',label,True)):
            refused(lambda:build.audit(Path('no-stock.zip'),Path('no-folder')/other_name,inputs),'the audit of a ZIP named %s'%other_name)
    # 1.0.6.11 is a phone release base since the TMG12 release build: the candidate name is allowed there under a release
    # label, and a 1.0.6.11 tree without emuOnly is accepted.
    assert build.package_shape('1.0.6.11')['phoneRelease']
    if not emu:assert build.archive_name(base='1.0.6.11',emu_only=False)==want_name('1.0.6.11',label,False)
    assert build.emu_only({'stockBase':'1.0.6.11'}) is False
    # The emulator-only mode stays for future bases: a fixture copy of build.py whose 1.0.6.11 shape has no phone
    # release gets the EMU name by default, and the candidate name and a tree without emuOnly are refused there.
    fixture=load(FW/'build.py','release_label_build_no_phone');fixture.STOCK_SHAPES['1.0.6.11']=dict(fixture.STOCK_SHAPES['1.0.6.11'],phoneRelease=False)
    assert not fixture.package_shape('1.0.6.11')['phoneRelease']
    assert fixture.archive_name(base='1.0.6.11')==want_name('1.0.6.11',label,True)
    refused(lambda:fixture.archive_name(base='1.0.6.11',emu_only=False),'candidate name for a base with no phone release')
    refused(lambda:fixture.emu_only({'stockBase':'1.0.6.11'}),'a tree that is not emuOnly on a base with no phone release')
    assert fixture.emu_only({'stockBase':'1.0.6.11','emuOnly':True}) is True
    refused(lambda:build.emu_only({'stockBase':base,'emuOnly':'true'}),'emuOnly that is not a bool')
    assert 'name' not in json.loads((FW/'build-inputs.json').read_text()).get('archive',{}),'the archive name has one source: RELEASE'
    with tempfile.TemporaryDirectory(prefix='release-label-') as tmp:
        tmp=Path(tmp)
        inputs=release_inputs();base=inputs['stockBase']   # the fixtures below are release trees
        # A folder called like an old release must not change the label: it is the file that decides.
        for folder,value in (('release-tmg2','TMG9\n'),('firmware','TMG11\n'),('release-tmg7','TMG7\n')):
            tree=stage(tmp/folder.replace('.','_'),value,folder)
            b=load(tree/'build.py','b_'+folder.replace('-','_').replace('.','_'));p=load(tree/'tools/phone_pins.py','p_'+folder.replace('-','_').replace('.','_'))
            want=value.strip()
            assert b.release_label()==p.release_label()==want,(folder,b.release_label(),p.release_label())
            assert b.archive_name()==want_name(base,want,b.emu_only(json.loads((tree/'build-inputs.json').read_text())))
            assert b.archive_name(base='1.0.6.11')==b.archive_name(base='1.0.6.11',emu_only=False)==want_name('1.0.6.11',want,False)
        # The name follows emuOnly of the copied build-inputs.json: the same copy with emuOnly true gets the EMU name. An
        # emuOnly tree is built only under an EMU-ONLY-<NAME> label (check_label, since board2(1)), so a release label
        # there is refused, and the EMU label gets the EMU name.
        tree=stage(tmp/'emu','TMG12\n','release-tmg12');(tree/'build-inputs.json').write_text(json.dumps(dict(inputs,emuOnly=True)))
        b=load(tree/'build.py','b_emu')
        assert b.emu_only(json.loads((tree/'build-inputs.json').read_text())) is True
        refused(lambda:b.archive_name(),'a release label (TMG12) in an emuOnly tree')
        # Given a base (S5 review B2-4): the tree's emuOnly refuses the candidate name whatever RELEASE says, and the EMU
        # name under a release label is refused as build() refuses it; also with assertions off.
        for other in build.STOCK_BASES:
            if build.package_shape(other)['phoneRelease']:
                for kw in ({},{'emu_only':False}):
                    refused(lambda:b.archive_name(base=other,**kw),'the candidate name for an emuOnly tree under TMG12 on %s'%other,
                            'emuOnly: build-inputs.json marks this tree emuOnly')
            refused(lambda:b.archive_name(base=other,emu_only=True),'the EMU name under a release label (TMG12) on %s'%other,
                    'emuOnly: an emuOnly tree must be labelled EMU-ONLY-<NAME>')
        r=optimized(tree,'1.0.6.11')
        assert r.returncode and r.stderr.strip().splitlines()[-1].startswith('AssertionError: emuOnly: build-inputs.json marks this tree emuOnly'),('-O',r.stdout,r.stderr)
        (tree/'RELEASE').write_text('EMU-ONLY-FIXTURE\n');b=load(tree/'build.py','b_emu2')
        assert b.archive_name()==want_name(base,'EMU-ONLY-FIXTURE',True) and b.archive_name().endswith('-EMU-ONLY-NOT-FOR-DEVICE.zip')
        refused(lambda:b.archive_name(emu_only=False),'candidate name for an emuOnly tree')
        # And the other way: the EMU label on a tree that is not emuOnly is refused.
        tree=stage(tmp/'emulabel','EMU-ONLY-FIXTURE\n','release-emulabel')
        refused(lambda:load(tree/'build.py','b_emulabel').archive_name(),'an EMU label on a tree that is not emuOnly')
        refused(lambda:load(tree/'build.py','b_emulabel_base').archive_name(base='1.0.6.11'),'the candidate name under an EMU label, given a phone base')
        # Changing only the file changes the label, with the folder name constant.
        tree=stage(tmp/'same','TMG8\n','release-tmg8')
        first=load(tree/'tools/phone_pins.py','p_same_1').release_label();(tree/'RELEASE').write_text('TMG9\n')
        assert first=='TMG8' and load(tree/'tools/phone_pins.py','p_same_2').release_label()=='TMG9'
        # The product in the name (tmg24 rename): TMG24 and later say CuckooOS, keeping the base, the label and the safety
        # tail; TMG23 and earlier keep TurboIO, so every recorded name is unchanged. Spelled out, not via want_name.
        for value,want in (('TMG24\n','StrixOS-%s-CuckooOS-TMG24-CANDIDATE-NOT-APPROVED.zip'%base),('TMG25\n','StrixOS-%s-CuckooOS-TMG25-CANDIDATE-NOT-APPROVED.zip'%base),
                           ('TMG100\n','StrixOS-%s-CuckooOS-TMG100-CANDIDATE-NOT-APPROVED.zip'%base),('TMG23\n','StrixOS-%s-TurboIO-TMG23-CANDIDATE-NOT-APPROVED.zip'%base),
                           ('TMG2\n','StrixOS-%s-TurboIO-TMG2-CANDIDATE-NOT-APPROVED.zip'%base),('TMG9\n','StrixOS-%s-TurboIO-TMG9-CANDIDATE-NOT-APPROVED.zip'%base)):
            tree=stage(tmp/('name-'+value.strip().lower()),value,'release-name');b=load(tree/'build.py','b_name_'+value.strip().lower())
            assert not b.emu_only(inputs) and b.archive_name()==want,(value,b.archive_name())
        assert build.archive_name(base='1.0.6.11',emu_only=True).endswith('-'+label+'-EMU-ONLY-NOT-FOR-DEVICE.zip')
        assert build.twin_archive_name('1.0.6.11','TMG24-INJECT-3')=='StrixOS-1.0.6.11-CuckooOS-TMG24-INJECT-3-NOT-FOR-DEVICE.zip'
        assert build.twin_archive_name('1.0.6.11','TMG23-INJECT-3')=='StrixOS-1.0.6.11-TurboIO-TMG23-INJECT-3-NOT-FOR-DEVICE.zip'
        # A missing or malformed RELEASE fails closed; nothing falls back to the folder name.
        for bad in (None,'','tmg8\n','TMG8 TMG9\n','TMG\n','release-tmg8\n'):
            tree=stage(tmp/('bad%d'%abs(hash(bad))),bad,'release-tmg5')
            for reader,name in ((load(tree/'build.py','bb'),'release_label'),(load(tree/'tools/phone_pins.py','pp'),'release_label')):
                try:getattr(reader,name)()
                except (AssertionError,ValueError,OSError):continue
                raise SystemExit('malformed RELEASE accepted: %r'%(bad,))
    print('PASS release label: one source (RELEASE), folder-name independent, fails closed; build.py archive name and phone_pins.py agree; EMU name for emuOnly trees and bases with no phone release, also given a base and under python3 -O; CuckooOS in the name from TMG24 on, TurboIO up to TMG23')
if __name__=='__main__':main()
