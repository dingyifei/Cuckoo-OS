"""The release label: which names a release may have (build.py parse_label, the only place that knows them), and that it comes from
RELEASE, never from the folder name (build.py archive name and phone_pins.py)."""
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
    """CuckooOS from TMG24 on and under every <base>.r label; TMG23 and earlier, and an EMU-ONLY label, keep TurboIO."""
    m=re.match(r'TMG([0-9]+)(?![0-9])',label)
    return 'CuckooOS' if (int(m.group(1))>=24 if m else not label.startswith('EMU-')) else 'TurboIO'
def names_base(label):
    """The stock base in a <base>.r label, None for the others."""
    return label.rpartition('.')[0] or None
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
def grammar(build,pins):
    """The two forms of a release label, their order and their tags, written out by hand; phone_pins.py answers as build.py does."""
    order=('TMG1','TMG2','TMG9','TMG10','TMG23','TMG27','TMG28','TMG100','1.0.6.11.7','1.0.7.22.1','1.0.7.22.2','1.0.7.22.9','1.0.7.22.10','1.0.8.10.1')
    for form in (build,pins):
        got=[form.parse_label(label) for label in order]
        assert [base for _order,base in got]==[None]*8+['1.0.6.11']+['1.0.7.22']*4+['1.0.8.10']
        assert all(a[0]<b[0] for a,b in zip(got,got[1:])),got
        for bad in ('','TMG','TMG0','TMG028','tmg28','TMG28 ','TMG28\n',' TMG28','TMG28a','TMG28.1','TMG２８','TMG-28','TMG28-INJECT-3','EMU-ONLY-X','STOCK-1.0.7.22',
                    '1.0.7.22','1.0.7.22.0','1.0.7.22.01','1.0.07.22.1','1.0.7.22.1.1','1.0.7.22.','1.0.7.22.x','1.0.7.22.1\n','1.0.7.22.1-INJECT-3','v1.0.7.22.1','1.0.7.22-1','1.0.22.1','fw/tmg28',None,28):
            assert form.parse_label(bad) is None,bad
    assert [pins.tag_name(label) for label in ('TMG28','1.0.7.22.1')]==['fw/tmg28','fw/1.0.7.22.1'] and sorted(order,key=pins.label_order,reverse=True)==list(reversed(order))
    for bad in ('TMG028','tmg28','1.0.7.22','1.0.7.22.01','EMU-ONLY-X',None):
        for call in (pins.tag_name,pins.label_order):
            try:call(bad)
            except ValueError as error:assert 'not a release label' in str(error),error
            else:raise SystemExit('%s took %r'%(call.__name__,bad))
    # The label of a release names its own base or none; a package on another base refuses it. RayNeo's version alone is no release.
    for label,base,kind in (('TMG28','1.0.7.22','TMG'),('TMG28','1.0.6.11','TMG'),('1.0.7.22.1','1.0.7.22','TMG'),('1.0.7.22.1','1.0.6.11',None),('1.0.6.11.1','1.0.7.22',None),('1.0.7.22','1.0.7.22',None)):
        try:got=pins.package_kind(label,base)
        except ValueError as error:assert kind is None and 'unknown package label' in str(error),(label,base,error)
        else:assert got==kind,(label,base,got)
    # RayNeo's own version never takes the fifth part: not as a stock base, not as a version of the glasses.
    refused(lambda:build.stock_base({'stockBase':'1.0.7.22.1'}),'a release label as stock base','build-inputs.json stockBase')
    assert build.stock_versions('1.0.7.22')=={'SW_VER':'Strix OS 1.0.7','BUILD_VER':'22'}
    # A twin's label is a release label and its number; nothing else is one.
    for label in ('TMG28','1.0.7.22.1'):
        twin=build.twin_label(label,3);assert twin==label+'-INJECT-3' and build.twin_number(twin)==3 and build.product_name(twin)=='CuckooOS'
        assert build.twin_archive_name('1.0.7.22',twin)=='StrixOS-1.0.7.22-CuckooOS-%s-INJECT-3-NOT-FOR-DEVICE.zip'%label
        for bad in (label,label+'-INJECT-',label+'-INJECT-0',label+'-INJECT-3-INJECT-3','EMU-ONLY-X-INJECT-3','1.0.7.22-INJECT-3'):
            assert build.twin_number(bad) is None,bad
            refused(lambda:build.twin_archive_name('1.0.7.22',bad),'a twin name for '+bad,'inject twin:')
        refused(lambda:build.twin_label(twin,3),'a twin of a twin','inject twin:')
    refused(lambda:build.twin_label('1.0.7.22',3),'a twin of a stock version','inject twin:')
def main():
    release=(FW/'RELEASE').read_text()
    build=load(FW/'build.py','release_label_build');pins=load(FW/'tools/phone_pins.py','release_label_pins')
    grammar(build,pins)
    inputs=json.loads((FW/'build-inputs.json').read_text());base=inputs['stockBase'];emu=build.emu_only(inputs)
    if emu:
        # An emuOnly tree (1.0.7.22 at the port): an EMU-ONLY-<NAME> label, read by build.py; the phone pin tool refuses it.
        assert re.fullmatch(r'EMU-ONLY-[A-Z0-9]+\n',release) and 'TMG' not in release,'RELEASE of an emuOnly tree is one EMU-ONLY-<NAME> label and a newline'
        try:pins.release_label()
        except ValueError:pass
        else:raise SystemExit('phone_pins.py read the EMU label of an emuOnly tree')
    else:
        assert re.fullmatch(r'(TMG|%s\.)[1-9][0-9]*\n'%re.escape(base),release),'RELEASE is exactly one label and a newline'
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
        if names_base(label) not in (None,other):   # a label that names its base has no name on another one
            for kw in ({},{'emu_only':False},{'emu_only':True}):refused(lambda:build.archive_name(base=other,**kw),'%s on %s'%(label,other),'the label %s is'%label)
            continue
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
    unnamed=names_base(label) is None   # the live label may stand on any base; else these are checked on the copies below only
    if not emu and unnamed:assert build.archive_name(base='1.0.6.11',emu_only=False)==want_name('1.0.6.11',label,False)
    assert build.emu_only({'stockBase':'1.0.6.11'}) is False
    # The emulator-only mode stays for future bases: a fixture copy of build.py whose 1.0.6.11 shape has no phone
    # release gets the EMU name by default, and the candidate name and a tree without emuOnly are refused there.
    fixture=load(FW/'build.py','release_label_build_no_phone');fixture.STOCK_SHAPES['1.0.6.11']=dict(fixture.STOCK_SHAPES['1.0.6.11'],phoneRelease=False)
    assert not fixture.package_shape('1.0.6.11')['phoneRelease']
    if unnamed:assert fixture.archive_name(base='1.0.6.11')==want_name('1.0.6.11',label,True)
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
        if unnamed:assert build.archive_name(base='1.0.6.11',emu_only=True).endswith('-'+label+'-EMU-ONLY-NOT-FOR-DEVICE.zip')
        # A label that names its stock base: the ZIP carries RayNeo's version first and the label where TMGn stands. On another base, in
        # the tree or in the question, it has no name and builds nothing; neither has it with assertions off.
        for value,want in (('1.0.7.22.1\n','StrixOS-1.0.7.22-CuckooOS-1.0.7.22.1-CANDIDATE-NOT-APPROVED.zip'),('1.0.7.22.12\n','StrixOS-1.0.7.22-CuckooOS-1.0.7.22.12-CANDIDATE-NOT-APPROVED.zip')):
            value_label=value.strip();key=value_label.replace('.','_');tree=stage(tmp/('named-'+key),value,'release-tmg9');b=load(tree/'build.py','b_named_'+key)
            (tree/'build-inputs.json').write_text(json.dumps(dict(inputs,stockBase='1.0.7.22')))
            assert b.release_label()==load(tree/'tools/phone_pins.py','p_named_'+key).release_label()==value_label
            assert b.archive_name()==b.archive_name(base='1.0.7.22')==b.archive_name(base='1.0.7.22',emu_only=False)==want
            assert b.compile_flags(dict(inputs,stockBase='1.0.7.22'))[-1]=='-DTIO_RELEASE_LABEL="%s"'%value_label
            wrong='the label %s is '%value_label
            for kw in ({},{'emu_only':False},{'emu_only':True}):refused(lambda:b.archive_name(base='1.0.6.11',**kw),value_label+' on 1.0.6.11, asked',wrong)
            r=optimized(tree,'1.0.6.11');assert r.returncode and ('AssertionError: '+wrong) in r.stderr,('-O',r.stdout,r.stderr)
            (tree/'build-inputs.json').write_text(json.dumps(dict(inputs,stockBase='1.0.6.11')))
            for why,call in (('archive_name',b.archive_name),('compile_flags',lambda:b.compile_flags(dict(inputs,stockBase='1.0.6.11'))),
                             ('build',lambda:b.build(tmp/'no-stock.zip',tmp/'no-llvm',tmp/'no-out')),('audit',lambda:b.audit(tmp/'no-stock.zip',tmp/want,dict(inputs,stockBase='1.0.6.11')))):
                refused(call,value_label+' in a tree on 1.0.6.11: '+why,wrong)
            assert not (tmp/'no-out').exists()
        assert build.twin_archive_name('1.0.6.11','TMG24-INJECT-3')=='StrixOS-1.0.6.11-CuckooOS-TMG24-INJECT-3-NOT-FOR-DEVICE.zip'
        assert build.twin_archive_name('1.0.6.11','TMG23-INJECT-3')=='StrixOS-1.0.6.11-TurboIO-TMG23-INJECT-3-NOT-FOR-DEVICE.zip'
        # A missing or malformed RELEASE fails closed; nothing falls back to the folder name.
        for bad in (None,'','tmg8\n','TMG8 TMG9\n','TMG\n','release-tmg8\n','TMG08\n','1.0.7.22\n','1.0.7.22.0\n','1.0.7.22.01\n','1.0.7.22.1.1\n','1.0.7.22.1-INJECT-3\n','STOCK-1.0.7.22\n'):
            tree=stage(tmp/('bad%d'%abs(hash(bad))),bad,'release-tmg5')
            for reader,name in ((load(tree/'build.py','bb'),'release_label'),(load(tree/'tools/phone_pins.py','pp'),'release_label')):
                try:getattr(reader,name)()
                except (AssertionError,ValueError,OSError):continue
                raise SystemExit('malformed RELEASE accepted: %r'%(bad,))
    print('PASS release label: TMGn and <base>.r in one grammar, in order, each on its own stock base; one source (RELEASE), folder-name independent, fails closed; build.py archive name and phone_pins.py agree; EMU name for emuOnly trees and bases with no phone release, also given a base and under python3 -O; CuckooOS in the name from TMG24 on, TurboIO up to TMG23')
if __name__=='__main__':main()
