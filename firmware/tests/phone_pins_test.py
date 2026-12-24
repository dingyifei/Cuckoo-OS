"""The phone pin generator (tools/phone_pins.py): version strings, release validation, the stock-base and tree checks,
the two packages of a release (a TMG build first, the base's stock package second) and their label checks, the tag rule (a
TMG package is the ZIP its label's release tag records), candidates (a release whose firmware is built from the tree), the build
codes by which the phone names the running firmware, the emulator-only refusals, rendering, and --check catching a changed or stale output.
Usage: phone_pins_test.py ZIP [ZIP ...] (release ZIPs in any order; a release ZIP not given is read from $TURBO_INPUTS
at its releases.json path). The tree checks read the build record of the first release's TMG label (tree_record), or a
planted copy: the live tree's build-inputs.json when the label is RELEASE's, else the one in its tag fw/<label>.
$TURBO_INPUTS must be set: the stock 1.0.7.22 ZIP is read from there."""
from pathlib import Path
import ast,contextlib,copy,hashlib,importlib.util,io,json,os,shutil,subprocess,sys,tempfile,zipfile
FW=Path(__file__).resolve().parents[1]
ED=FW.parent/'ios-addon'
CORES=('nuttx_ap.bin','nuttx_apc1.bin','nuttx_bth.bin')
def load(path,name):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def refused(call,why):
    try:call()
    except (ValueError,AssertionError,KeyError):return
    raise SystemExit('accepted: '+why)
def refused_with(call,why,text):
    try:call()
    except (ValueError,AssertionError,KeyError,OSError) as error:   # OSError: a call that read a file it should have refused first
        if text in str(error):return
        raise SystemExit('refused for the wrong reason: '+why+': '+str(error))
    raise SystemExit('accepted: '+why)
def rewrite_zip(src,replace,rename=None):
    """A copy of ZIP src (bytes) with some members replaced ({name: bytes}) or renamed ({old: new}), its manifest rows
    rewritten to match (Name, Size, Md5), so only the generator's stock-base checks can refuse it."""
    rename=rename or {};out=io.BytesIO()
    with zipfile.ZipFile(io.BytesIO(src)) as z,zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED) as dst:
        rows=json.loads(z.read('OtaFileInfo.json'))
        for r in rows:
            if r['Name'] in replace:r['Size']=len(replace[r['Name']]);r['Md5']=hashlib.md5(replace[r['Name']]).hexdigest()
            r['Name']=rename.get(r['Name'],r['Name'])
        dst.writestr('OtaFileInfo.json',json.dumps(rows))
        for n in z.namelist():
            if n!='OtaFileInfo.json':dst.writestr(rename.get(n,n),replace.get(n,z.read(n)))
    return out.getvalue()
def with_code(raw,record,old,new):
    """The ZIP raw, a build whose AP carries the build code old, and its record, as the same build with the code new would be: the
    ZIP with the other 32 bytes in its AP, and the record with that AP and that ZIP."""
    with zipfile.ZipFile(io.BytesIO(raw)) as z:ap=z.read('nuttx_ap.bin')
    assert bytes.fromhex(old) in ap;ap=ap.replace(bytes.fromhex(old),bytes.fromhex(new));raw=rewrite_zip(raw,{'nuttx_ap.bin':ap})
    archive={'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest(),'md5':hashlib.md5(raw).hexdigest()}
    return raw,{**copy.deepcopy(record),'APSHA256':hashlib.sha256(ap).hexdigest(),'archive':{**record['archive'],**archive}}
TMG27_CODE='d05c7eca8d0ec9ad23acfc16f96dec332f8b96fd5d9f05793ca6ccf2cd04c638'
def git(root,*args):subprocess.run(['git','-C',str(root),'-c','user.name=t','-c','user.email=t@example.invalid','-c','commit.gpgsign=false','-c','tag.gpgsign=false',*args],check=True,capture_output=True)
def plant_tag(root,label,record):
    """An annotated release tag fw/<label> in the scratch repository at root, whose firmware/build-inputs.json is record; None: the tag
    has no such file."""
    path=Path(root)/'firmware/build-inputs.json';path.parent.mkdir(parents=True,exist_ok=True);path.unlink(missing_ok=True)
    if record is not None:path.write_text(json.dumps(record))
    git(root,'add','-A','firmware');git(root,'commit','-q','--allow-empty','-m',label);git(root,'tag','-a','-m',label,'fw/'+label.lower());path.unlink(missing_ok=True)
def plant_sources(fw,spec):
    """The scratch tree at fw gets this tree's build.py and, at every path that a build's identity covers (build.py build_input_identity),
    a made-up source file; the animation asset is the real one. tree_identity(fw,spec) is then what a build of it writes down."""
    shutil.copy(FW/'build.py',fw/'build.py');build=load(fw/'build.py','plant_sources_build')
    bluetooth=[row['path'] for row in spec['bth']['sources']]+[build.bth_link_script(spec['stockBase']).relative_to(build.HERE).as_posix()]
    for name in build.unit_paths(spec)+bluetooth+['link.ld','trampolines.S','ImageWireFormat.h','src/firmware_profile.h']:
        path=fw/name;path.parent.mkdir(parents=True,exist_ok=True);path.write_text('made-up '+name+'\n')
    (fw/'baseline').mkdir(exist_ok=True);shutil.copy(FW/'baseline/animation-frames.l8',fw/'baseline')
def tree_identity(fw,spec):return load(fw/'build.py','tree_identity_build').tree_identity(spec)
def former_deny_list():
    """The ZIPs that a typed list in tools/phone_pins.py refused before the tag rule, read from that file at fw/tmg27, the last release with the list."""
    text=subprocess.run(['git','-C',str(FW.parent),'show','refs/tags/fw/tmg27:firmware/tools/phone_pins.py'],check=True,capture_output=True,text=True).stdout
    return ast.literal_eval(next(n.value for n in ast.parse(text).body if isinstance(n,ast.Assign) and n.targets[0].id=='SUPERSEDED_ZIPS'))
# Each planted emulator-only condition, refused by every mode of a throwaway copy of the tool (its own repository with the
# release tag, an emuOnly tree, label in its own RELEASE, releases.json and the release ZIP copied under its own inputs).
# --resolve must refuse it on its own, with no path printed; --write must leave no output folder.
EMU_PLANTS={
    'a release carrying the emuOnly tree label':('label',"label of an emuOnly tree"),
    'a release that is the emuOnly tree build record':('record',"TMG98: no release tag fw/tmg98"),
    'a release ZIP with the -EMU-ONLY- name':('name',"an -EMU-ONLY- ZIP cannot be a phone release"),
    'a release on a stock base with no phone release':('base',"has no phone release"),
    # An older emulator-only ZIP: plain name, another label, not the tree record, listed under the phone base 1.0.7.22, and with a
    # release tag that records it. Only its own bytes give it away: another base's package shape (the stock
    # 1.0.5.12 ZIP itself), or another base's cores in the 1.0.7.22 shape (C41's ZIP with the stock 1.0.5.12 cores).
    'an older emulator-only ZIP with the 1.0.5.12 shape':('shape',"the ZIP is not a build on stock 1.0.7.22"),
    'an older emulator-only ZIP with 1.0.5.12 cores':('cores',"the ZIP is not a build on stock 1.0.7.22"),
}
NO_PHONE_FROM="'1.0.7.22': {'payloads': _PAYLOADS_10722, 'container': 'official', 'phoneRelease': True,"
def no_phone_build_source():
    """build.py with stock 1.0.7.22 marked as a base with no phone release: the fixture for the emulator-only base mode,
    which no base of the real tree uses."""
    text=(FW/'build.py').read_text()
    if text.count(NO_PHONE_FROM)!=1:raise SystemExit('build.py: the 1.0.7.22 shape line for the no-phone fixture is not found exactly once')
    return text.replace(NO_PHONE_FROM,NO_PHONE_FROM.replace('True','False'))
def no_phone_build(tmp):
    (Path(tmp)/'build.py').write_text(no_phone_build_source());module=load(Path(tmp)/'build.py','phone_pins_no_phone_build')
    assert not module.package_shape('1.0.7.22')['phoneRelease'];return module
def emu_stand_in(plant,release_zip,build):
    """The bytes of an emulator-only stand-in: the stock 1.0.5.12 ZIP itself, or the release ZIP with AP, APC1 and BTH
    replaced by the stock 1.0.5.12 cores."""
    stock=build.stock_zip_path('1.0.5.12').read_bytes()
    if plant=='shape':return stock
    with zipfile.ZipFile(io.BytesIO(stock)) as old:cores={n:old.read(n) for n in CORES}
    return rewrite_zip(Path(release_zip).read_bytes(),cores)
def emu_planted(tool,why,releases_file,zips,name,plant=None,tree_inputs=None):
    with tempfile.TemporaryDirectory(prefix='phone-pins-plant-') as tmp:
        tmp=Path(tmp);fw=tmp/'firmware';git(tmp,'init','-q');plant_tag(tmp,'TMG27',tree_inputs);(fw/'tools').mkdir(parents=True)
        shutil.copy(tool,fw/'tools/phone_pins.py')
        if plant=='base':(fw/'build.py').write_text(no_phone_build_source())
        else:shutil.copy(FW/'build.py',fw/'build.py')
        # The copy's tree is emuOnly, with its own label and a build record that is no release's ZIP (the real record
        # is C41's ZIP), except where a plant makes the release that record or that label.
        tree=copy.deepcopy(tree_inputs);tree['emuOnly']=True;tree['archive']={**tree['archive'],'sha256':'0'*64}
        (fw/'RELEASE').write_text('TMG99\n')
        # The plants change the release's first (TMG) package, which every mode checks before it reads the second.
        data=json.loads(Path(releases_file).read_text());rel=data['releases'][name];spec=rel['packages'][0]
        source=zips[spec['zip']['sha256']]
        if plant=='label':spec['label']='TMG99'
        if plant=='record':spec['label']='TMG98';tree['archive']={**tree['archive'],'sha256':spec['zip']['sha256'],'bytes':spec['zip']['bytes']}
        if plant=='name':spec['zip']['input']='tmg99/StrixOS-1.0.7.22-CuckooOS-TMG99-EMU-ONLY-NOT-FOR-DEVICE.zip'
        inputs=tmp/'inputs'
        if plant in ('shape','cores'):
            raw=emu_stand_in(plant,source,load(FW/'build.py','phone_pins_plant_build_'+plant))   # the real tree's stock ZIP paths
            spec['label']='TMG98';spec['zip']={'input':'tmg98/StrixOS-1.0.7.22-CuckooOS-TMG98-CANDIDATE-NOT-APPROVED.zip',
                'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
            plant_tag(tmp,'TMG98',{'stockBase':'1.0.7.22','archive':{'bytes':len(raw),'sha256':spec['zip']['sha256']}})
            (inputs/'tmg98').mkdir(parents=True);(inputs/spec['zip']['input']).write_bytes(raw)
        data['releases']={name:rel}
        (fw/'build-inputs.json').write_text(json.dumps(tree));(tmp/'releases.json').write_text(json.dumps(data))
        target=inputs/spec['zip']['input']
        if not target.exists():target.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(source,target)
        copy_pp=load(fw/'tools/phone_pins.py','phone_pins_plant_'+(plant or 'none'))
        def run(*argv):
            out,err=io.StringIO(),io.StringIO()
            with contextlib.redirect_stdout(out),contextlib.redirect_stderr(err):code=copy_pp.main(['--releases',str(tmp/'releases.json'),*argv])
            return code,out.getvalue(),err.getvalue()
        code,out,err=run('--resolve',name,'--inputs',str(inputs))
        if plant is None:
            if (code,out)!=(0,str(target)+'\n'):raise SystemExit('refused without a plant: '+err)
            return
        text=EMU_PLANTS[why][1]
        if code==0 or out or text not in err:raise SystemExit('--resolve accepted '+why+': exit %d, %r %r'%(code,out,err))
        code,out,err=run('--verify',name,'--zip',str(target),'--dir',str(ED))
        if code==0 or text not in err:raise SystemExit('--verify accepted '+why+': '+err)
        for mode in ('--write','--check'):
            dest=tmp/('out'+mode)
            code,out,err=run('--inputs',str(inputs),mode,str(dest))
            if code==0 or text not in err or dest.exists():raise SystemExit(mode+' accepted '+why+': '+err)
@contextlib.contextmanager
def stock_pin(pp,raw):
    """The 1.0.7.22 line with its stock pin moved to these bytes, in memory: what then refuses them is not the pin."""
    line=pp.RELEASE_LINES['1.0.7.22'];pp.RELEASE_LINES['1.0.7.22']=dict(line,stockPin={'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()})
    try:yield
    finally:pp.RELEASE_LINES['1.0.7.22']=line
def preprocess(header,defines):
    """Run the C preprocessor over a FirmwarePins.h with the given -D flags: (exit code, TIO_FW_RELEASE line, stderr)."""
    with tempfile.TemporaryDirectory(prefix='phone-pins-cpp-') as tmp:
        (Path(tmp)/'FirmwarePins.h').write_bytes(header)
        (Path(tmp)/'probe.m').write_text('#include "FirmwarePins.h"\nRELEASE_IS TIO_FW_RELEASE\n')
        r=subprocess.run(['xcrun','clang','-E','-P','-x','objective-c',*defines,str(Path(tmp)/'probe.m')],capture_output=True,text=True)
        line=[l for l in r.stdout.splitlines() if l.startswith('RELEASE_IS ')]
        return r.returncode,(line[0] if line else None),r.stderr
def tree_record(pp,releases):
    """The tree the checks read: (record, label, where) for the first release's TMG label, through pp.label_record, as
    phone_pins.py reads a package's own label. That is fw/<label>'s firmware/build-inputs.json when the label is tagged,
    and the live firmware/build-inputs.json when it is RELEASE's label (a release in progress, before its tag). Any
    other label with no tag fails: the test does not skip."""
    label=pp.package_spec(next(iter(releases.values())))['firmware']
    live=json.loads((FW/'build-inputs.json').read_text(encoding='utf-8'))
    record,where=pp.label_record(label,live,pp.release_label())
    if record is None:raise SystemExit(where+': the tree checks read the build record of '+label+', the first release label')
    return record,label,where
def candidates(release,recorded,zip_path,own):
    """A release whose firmware is this tree's own and not released: c42 on the label own (TMG28, or a name of the later form), in a copy
    of the tool with a repository of its own (tag fw/tmg27, RELEASE own, C41 released beside it). The build is C41's ZIP under own's name
    and with the build code of this scratch tree in its AP (with_code), with its record and that code beside it."""
    with tempfile.TemporaryDirectory(prefix='phone-pins-candidate-') as tmp:
        tmp=Path(tmp);fw=tmp/'firmware';inputs=Path(os.environ['TURBO_INPUTS']);git(tmp,'init','-q');plant_tag(tmp,'TMG27',recorded);(fw/'tools').mkdir()
        shutil.copy(FW/'tools/phone_pins.py',fw/'tools');plant_sources(fw,recorded)
        build=load(FW/'build.py','phone_pins_candidate_build');opened=build.without_outputs(recorded)
        def tree(spec,label=own):(fw/'build-inputs.json').write_text(json.dumps(spec));(fw/'RELEASE').write_text(label+'\n')
        tree(opened);code=tree_identity(fw,opened);c41_raw=zip_path.read_bytes();good,made=with_code(c41_raw,recorded,TMG27_CODE,code)
        zip_spec={'input':'tmg28/x.zip',**{k:made['archive'][k] for k in ('bytes','sha256')}};name=zip_path.name.replace('TMG27',own)
        def built(folder,raw=good,record=made,name=name,identity=code):
            folder=tmp/folder;folder.mkdir();(folder/name).write_bytes(raw)
            if identity is not None:(folder/'identity.sha256').write_text(identity+'\n')
            if record is not None:(folder/'build-inputs.pinned.json').write_text(json.dumps(record))
            return str(folder)
        def candidate(label=own,**first):
            r=copy.deepcopy(release);r['packages'][0]={'label':label,'acceptCurrent':['1.0.7.22'],**first};return r
        codes={'TMG27':TMG27_CODE}
        def run(releases,*argv):
            (tmp/'releases.json').write_text(json.dumps({'schema':1,'buildCodes':codes,'releases':releases}))
            pp=load(fw/'tools/phone_pins.py','phone_pins_candidate_copy');out,err=io.StringIO(),io.StringIO()
            with contextlib.redirect_stdout(out),contextlib.redirect_stderr(err):code=pp.main(['--releases',str(tmp/'releases.json'),'--inputs',str(inputs),*argv])
            return code,out.getvalue(),err.getvalue()
        def ok(want,releases,*argv):
            code,out,err=run(releases,*argv);assert code==0 and want in out,(argv,code,out,err);return out
        def no(text,releases,*argv):
            code,out,err=run(releases,*argv);assert code==1 and not out and text in err,(argv,code,out,err)
        both={'c41':release,'c42':candidate()}
        # Where the TMG ZIP comes from follows from the label alone; two candidates of one label are both built, never looked up.
        assert ok('',both,'--source','c41')=='released\n' and ok('',{**both,'c43':candidate()},'--source','c42')==ok('',{**both,'c43':candidate()},'--source','c43')=='tree\n'
        # Another label, a released label without its zip, an emulator-only tree and an unknown release are refused by --source, and in
        # every mode that reads the whole list.
        modes=(('--check',str(tmp/'none')),('--write',str(tmp/'none')))
        for text,releases,spec in (('c42: TMG21 has no release tag fw/tmg21 and is not the label of this tree ('+own+')',{**both,'c42':candidate('TMG21')},opened),
                                   ('c42: TMG29 has no release tag fw/tmg29 and is not the label',{**both,'c42':candidate('TMG29')},opened),
                                   ('c42: TMG27 is released (fw/tmg27), so its entry needs the zip',{**both,'c42':candidate('TMG27')},opened),
                                   ('c42: '+own+' is the label of an emuOnly tree',both,{**opened,'emuOnly':True})):
            tree(spec)
            for argv in (('--source','c42'),*modes,('--tree',built('refused'),'--release','c42','--out',str(tmp/'none'))):no(text,releases,*argv)
            shutil.rmtree(tmp/'refused');assert not (tmp/'none').exists()
        tree(opened);no('--source needs a known release',both,'--source','c43')
        # The committed pins do not know a candidate: --write gives C41's alone, byte for byte, takes a stale file away, and --check
        # accepts that; the candidate's stock package is still checked.
        (tmp/'alone').mkdir();(tmp/'with').mkdir();(tmp/'with/firmware-pins-c42.json').write_text('{}')
        ok('PHONEPINS_WRITTEN c41\n',{'c41':release},'--write',str(tmp/'alone'));ok('PHONEPINS_WRITTEN c41; c42 takes its firmware from a build of this tree\n',both,'--write',str(tmp/'with'))
        files=lambda d:{p.name:p.read_bytes() for p in (tmp/d).iterdir()}
        assert files('with')==files('alone')=={n:(ED/n).read_bytes() if n!='FirmwarePins.h' else files('alone')[n] for n in ('FirmwarePins.h','firmware-pins-c41.json')}
        ok('PHONEPINS_OK c41; c42 takes',both,'--check',str(tmp/'with'))
        other_stock=candidate();other_stock['packages'][1]=copy.deepcopy(other_stock['packages'][1]);other_stock['packages'][1]['zip']['sha256']='1'*64
        no('is not the official stock 1.0.7.22 ZIP',{**both,'c42':other_stock},'--check',str(tmp/'with'))
        # No stored ZIP stands for a candidate; its stock package is one like any other.
        no('c42: '+own+' has no zip in releases.json: its firmware is built from the tree',both,'--resolve','c42');no('has no zip in releases.json',both,'--verify','c42','--zip',str(zip_path),'--dir',str(ED))
        ok(release['packages'][1]['zip']['input'],both,'--resolve','c42','--package','STOCK-1.0.7.22')
        # The pins from the build: C42's two packages alone, with the ZIP's own size and hash; the folder is new, and whole or not there.
        folder=built('build');out=tmp/'pins/made';ok('PHONEPINS_TREE_OK c42: '+own+' from the build of this tree, SHA-256 '+zip_spec['sha256'],both,'--tree',folder,'--release','c42','--out',str(out))
        assert {p.name for p in out.iterdir()}=={'FirmwarePins.h','firmware-pins-c42.json'} and [p.name for p in out.parent.iterdir()]==['made']
        pins=json.loads((out/'firmware-pins-c42.json').read_text())
        assert (pins['release'],pins['name'],pins['zipBytes'],pins['zipSHA256'],[p['name'] for p in pins['packages']])==('c42',own,len(good),zip_spec['sha256'],[own,'STOCK-1.0.7.22'])
        assert (pins['otaVersion'],pins['folder'],pins['acceptOsVersions'])==('Strix OS 1.0.7.22','Strix_OS_1.0.7.22',['Strix OS 1.0.7.22'])   # RayNeo's version, whatever our name is
        header=(out/'FirmwarePins.h').read_bytes()
        for defines in ([],['-DTIO_RELEASE_C42=1']):assert preprocess(header,defines)[:2]==(0,'RELEASE_IS @"c42"')
        assert b'zip='+zip_spec['sha256'].encode() in header and b'RELEASE_C41' not in header and b'release=c41' not in header
        # These pins name the build by its own code, beside the released ones; the committed list never does before the release.
        assert ('#define TIO_KNOWN_BUILDS @{@"%s":@"TMG27",@"%s":@"%s"}\n'%(TMG27_CODE,code,own)).encode() in header and code.encode() not in files('with')['FirmwarePins.h']
        codes[own]=code
        for argv in modes:no('c42: '+own+' is not released: leave out its build code',both,*argv)
        codes[own]='1d'*32;no('c42: the build code of '+own+' in releases.json is not the one of this build',both,'--tree',folder,'--release','c42','--out',str(tmp/'none'));del codes[own]
        ok('PHONEPINS_RELEASE_OK c42',both,'--verify','c42','--package','STOCK-1.0.7.22','--zip',str(inputs/release['packages'][1]['zip']['input']),'--dir',str(out))
        make=lambda folder,to='none':('--tree',folder,'--release','c42','--out',str(tmp/to))
        no('exists: choose a new folder',both,*make(folder,'pins/made'));no('c41: TMG27 is released: its pins are made from the ZIP its tag records',both,'--tree',folder,'--release','c41','--out',str(tmp/'none'))
        for argv in (('--tree',folder,'--release','c42'),('--tree',folder,'--out',str(tmp/'none')),('--check',str(ED),'--release','c42','--out',str(tmp/'none'))):no('--release and --out go together, with --tree',both,*argv)
        no('needs --inputs and a known release',both,'--tree',folder,'--release','c43','--out',str(tmp/'none'))
        # A build that is not what its record says, or not of this tree's inputs, or not a TMG build on this stock gives no pins. The last two
        # are C41's own ZIP. It carries its own code, so beside that code only the tree's sources refuse it, and beside the tree's code only its AP.
        flipped=bytearray(good);flipped[-1]^=1;stock=(inputs/release['packages'][1]['zip']['input']).read_bytes()
        named=lambda raw,**change:{**copy.deepcopy(made),'archive':{'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest(),'md5':hashlib.md5(raw).hexdigest()},**change}
        for i,(text,args) in enumerate((('not the ZIP that build-inputs.pinned.json beside it records',{'raw':bytes(flipped)}),('this tree records no build',{'record':None}),
                ('built from other inputs',{'record':{**made,'moduleVA':'0x0'}}),('No such file',{'name':zip_path.name}),('No such file',{'name':name.replace(own,own+'-INJECT-3')}),
                ('nuttx_bth.bin is not the BTH image',{'raw':stock,'record':named(stock)}),('built from other sources than this tree holds now',{'identity':None}),
                ('built from other sources than this tree holds now',{'raw':c41_raw,'record':recorded,'identity':TMG27_CODE}),
                ('c42: the build code of '+own+' is not in its nuttx_ap.bin',{'raw':c41_raw,'record':recorded}))):
            no(text,both,*make(built('bad%d'%i,**args)))
        codes['TMG9']=code;no('two labels share one build code',both,*make(folder));del codes['TMG9']
        # Nor does a build of this tree as it was before a source file changed.
        source=fw/'link.ld';was=source.read_text();source.write_text(was+'changed\n');no('was built from other sources than this tree holds now',both,*make(folder));source.write_text(was)
        # A zip typed under a label that is not released: refused in an open tree, and in one that records a release unless it is that very
        # ZIP. Even then only the build gives the pins, and it must be the recorded ZIP.
        typed={**both,'c42':candidate(zip=zip_spec)}
        for argv in (make(folder),*modes,('--resolve','c42')):no("c42: "+own+": build-inputs.json records no ZIP; a release whose firmware is not released yet lists no zip",typed,*argv)
        tree(made);assert ok('',typed,'--source','c42')=='tree\n';ok('PHONEPINS_TREE_OK c42: '+own,typed,*make(built('recorded'),'recorded-pins'))
        # Its build is known by the ZIP that the tree records, and the code beside it must be one that this ZIP's AP carries.
        for i,(text,identity) in enumerate((('the build code of '+own+' is not in its nuttx_ap.bin',code[32:]+code[:32]),('a build code is 64 lower-case hex digits',''))):no(text,typed,*make(built('recorded-code%d'%i,identity=identity)))
        wrong={**both,'c42':candidate(zip={**zip_spec,'sha256':'0'*64})};no('this is not the ZIP that build-inputs.json records',wrong,*make(folder))
        no('not the ZIP that build-inputs.json records',typed,*make(built('recorded-other',raw=bytes(flipped))))
        # Output pins under a release that lists no zip are another release's, as a merge leaves them: the committed pins are neither made nor
        # accepted until open takes them out.
        for argv in (('--check',str(tmp/'with')),('--write',str(tmp/'none'))):no('c42: build-inputs.json records a build, but this release lists no zip: run release_pins.py open '+own,both,*argv)
        # With its tag the label is released: no candidate any more.
        plant_tag(tmp,own,made);tree(made);assert ok('',typed,'--source','c42')=='released\n';no('c42: '+own+' is released (fw/'+own.lower()+'), so its entry needs the zip',both,'--source','c42')
        assert not (tmp/'none').exists()
def main():
    if not os.environ.get('TURBO_INPUTS'):raise SystemExit('TURBO_INPUTS is not set: the stock 1.0.7.22 ZIP is read from there')
    pp=load(FW/'tools/phone_pins.py','phone_pins_under_test')
    zips={hashlib.sha256(Path(p).read_bytes()).hexdigest():Path(p) for p in sys.argv[1:]}
    releases=pp.load_releases(ED/'releases.json')
    for release in releases.values():
        for spec in pp.packages(release):
            if spec['zip'] and spec['zip']['sha256'] not in zips:
                p=Path(os.environ['TURBO_INPUTS'])/spec['zip']['input']
                if p.is_file() and hashlib.sha256(p.read_bytes()).hexdigest()==spec['zip']['sha256']:zips[spec['zip']['sha256']]=p
    def zip_of(spec):return zips[spec['zip']['sha256']]
    def zip_spec(raw,name='x/x.zip'):return {'input':name,'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
    # The tree the checks below read: the build record of the first release's TMG label (TMG27's, the tree C41's TMG27
    # package was built from). See tree_record.
    tree_inputs,tree_label,where=tree_record(pp,releases);T=(tree_inputs,tree_label)
    # A record that names a package's own ZIP, planted as its release tag's: what then refuses the package is a check behind the tag rule.
    def names(spec,bth=True):
        record={**copy.deepcopy(tree_inputs),'archive':{'bytes':spec['zip']['bytes'],'sha256':spec['zip']['sha256']},'stockBase':spec['stockBase']}
        if not bth:record.pop('bth')
        return lambda label:copy.deepcopy(record) if label==spec['firmware'] else None
    NOT_RECORDED="this is not the ZIP that fw/tmg27's build-inputs.json records"
    tree_zip=zips.get(tree_inputs['archive']['sha256'])
    if tree_zip is None:raise SystemExit('give the ZIP '+where+' records ('+tree_label+') as an argument, or put it at its releases.json path')
    build=pp.load_build()
    stock10722=build.stock_zip_path('1.0.7.22');stock10512=build.stock_zip_path('1.0.5.12');stock1055=build.stock_zip_path('1.0.5.5')
    # C41, written out by hand, on stock 1.0.7.22 for the 1.0.37 full host: TMG27 first (for glasses on 1.0.7.22 only) and RayNeo's own
    # ZIP second (which releases may exist has a test of its own, phone_release_line_test.py).
    release=releases['c41']
    assert [(p['firmware'],p['kind'],p['stockBase'],p['hosts'],p['acceptCurrent'],p['zip']) for p in pp.packages(release)]==[
        ('TMG27','TMG','1.0.7.22',['1037-full'],['1.0.7.22'],
         {'input':'tmg27/StrixOS-1.0.7.22-CuckooOS-TMG27-CANDIDATE-NOT-APPROVED.zip','bytes':11104081,'sha256':'2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602'}),
        ('STOCK-1.0.7.22','STOCK','1.0.7.22',['1037-full'],['1.0.6.11','1.0.7.22'],
         {'input':'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip','bytes':10720077,'sha256':'2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'})]
    c41=pp.package_spec(release);c41_zip=zip_of(c41);stock=pp.package_spec(release,'STOCK-1.0.7.22');stock_zip=zip_of(stock)
    assert stock_zip.read_bytes()==stock10722.read_bytes()
    # C41's TMG27 package is the ZIP TMG27's build record names, with the Bluetooth image it pins (written out by hand).
    assert c41_zip==tree_zip and (c41['zip']['bytes'],c41['zip']['sha256'])==(tree_inputs['archive']['bytes'],tree_inputs['archive']['sha256'])
    assert tree_inputs['stockBase']=='1.0.7.22' and tree_inputs['bth']['BTHSHA256']=='48760c0ade1abda162d5461622eb1f603a9f0dd8687e996eab21064ea7624df1'
    with zipfile.ZipFile(c41_zip) as z:assert hashlib.sha256(z.read('nuttx_bth.bin')).hexdigest()==tree_inputs['bth']['BTHSHA256']
    # Version strings, written out by hand.
    assert pp.query_code('1.0.5.12')=='01.00.05.0012' and pp.query_code('1.0.5.5')=='01.00.05.0005' and pp.query_code('1.0.7.22')=='01.00.07.0022'
    assert pp.feed_version_name('1.0.7.22')=='0100070022' and pp.feed_version_name('1.0.5.12')=='0100050012'
    assert pp.os_version('1.0.7.22')=='Strix OS 1.0.7.22'
    for bad in ('1.0.5','1.0.5.12.1','v1.0.5.5','1.0.5.x','',None):refused(lambda:pp.version_parts(bad),'version '+repr(bad))
    # C41's own ZIP passes and yields this policy, with 20 member pins (19 payloads and the manifest) and 19 manifest rows.
    pins,members,policy=pp.release_pins('c41',c41,c41_zip,build,*T)
    assert (pins['name'],policy['release'],policy['stockBase'],policy['otaVersion'],policy['folder'],policy['feedVersionName'],policy['feedVersionCode'])==('TMG27','c41','1.0.7.22','Strix OS 1.0.7.22','Strix_OS_1.0.7.22','0100070022',100070022)
    assert policy['acceptOsVersions']==['Strix OS 1.0.7.22'] and policy['acceptQueryCodes']==['01.00.07.0022']
    assert len(members)==20 and 'OtaFileInfo.json' in members and 'nuttx_ota.bin' in members and 'com.rayneo.gold_miner.rnp' in members and 'rives.bin' not in members
    with zipfile.ZipFile(c41_zip) as z:assert len(json.loads(z.read('OtaFileInfo.json')))==19 and len(z.namelist())==20
    assert members['nuttx_ap.bin']==[pins['apBytes'],pins['apSHA256']]==[tree_inputs['APBytes'],tree_inputs['APSHA256']]
    # A payload is sent in slices of 51200 bytes: one that ends on a slice's edge has no empty slice after it.
    own=pp.read_archive
    try:
        for size,slices in ((1,1),(51199,1),(51200,1),(51201,2),(102400,2),(102401,3)):
            pp.read_archive=lambda raw,base:(b'[]',{'nuttx_ap.bin':bytes(size),'x':b'x'});edge=pp.pins_for(ED/'releases.json','TMG98','1.0.7.22')
            assert (edge['payloadBytes'],edge['payloadSlices'])==(size+1,slices+1),(size,edge['payloadSlices'])
    finally:pp.read_archive=own
    # The ZIP must be the pinned one: another file, a wrong size or a wrong SHA-256 is refused, in release_pins and in resolve.
    refused_with(lambda:pp.release_pins('c41',c41,stock10722,build,*T),'c41 with the stock 1.0.7.22 ZIP','ZIP does not match releases.json')
    for key,value in (('bytes',c41['zip']['bytes']+1),('sha256','0'*64)):
        wrong=copy.deepcopy(c41);wrong['zip'][key]=value
        refused_with(lambda:pp.release_pins('c41',wrong,c41_zip,build,*T),'c41 with a wrong '+key,NOT_RECORDED)
        refused_with(lambda:pp.release_pins('c41',wrong,c41_zip,build,*T,names(wrong)),'c41 with a wrong '+key+', recorded','ZIP does not match releases.json')
        with tempfile.TemporaryDirectory(prefix='phone-pins-pin-') as tmp:
            target=Path(tmp)/c41['zip']['input'];target.parent.mkdir(parents=True);shutil.copyfile(c41_zip,target)
            refused_with(lambda:pp.resolve(wrong,tmp,'c41',build,*T),'c41 with a wrong '+key+' (--resolve)',NOT_RECORDED)
            refused_with(lambda:pp.resolve(wrong,tmp,'c41',build,*T,names(wrong)),'c41 with a wrong '+key+', recorded (--resolve)','release ZIP does not match its pin')
    # Another stock base: the ZIP's own shape and cores are 1.0.7.22, so its bytes refuse it.
    for base in ('1.0.6.11','1.0.5.12','1.0.5.5'):
        wrong=copy.deepcopy(c41);wrong['stockBase']=base
        refused_with(lambda:pp.release_pins('c41',wrong,c41_zip,build,*T),'c41 on stock '+base,NOT_RECORDED)
        refused_with(lambda:pp.release_pins('c41',wrong,c41_zip,build,*T,names(wrong)),'c41 on stock '+base+', recorded','not a build on stock '+base)
    # The tree's own label, before its tag: the ZIP the tree's build-inputs.json records and no other; a tree with no archive in it records none.
    untagged={**c41,'firmware':'TMG98'}
    assert pp.release_pins('c41',untagged,c41_zip,build,tree_inputs,'TMG98')[0]=={**pins,'name':'TMG98'}
    refused_with(lambda:pp.release_pins('c41',untagged,c41_zip,build,{**tree_inputs,'archive':{'bytes':c41['zip']['bytes'],'sha256':'0'*64}},'TMG98'),'another ZIP under the tree label','TMG98: this is not the ZIP that build-inputs.json records')
    for none in ({},{'archive':{}},{'archive':None}):
        open_tree={k:v for k,v in tree_inputs.items() if k!='archive'}|none
        refused_with(lambda:pp.release_pins('c41',untagged,c41_zip,build,open_tree,'TMG98'),'a ZIP under the label of a tree that records none','TMG98: build-inputs.json records no ZIP')
    # The same under a name of the later form. Only our name changes: the version that the glasses and RayNeo's update path read stays 1.0.7.22.
    later_name={**c41,'firmware':'1.0.7.22.998'}
    assert pp.release_pins('c41',later_name,c41_zip,build,tree_inputs,'1.0.7.22.998')==({**pins,'name':'1.0.7.22.998'},members,policy)
    refused_with(lambda:pp.release_pins('c41',later_name,c41_zip,build,*T),'1.0.7.22.998 with no tag','1.0.7.22.998: no release tag fw/1.0.7.22.998')
    refused_with(lambda:pp.release_pins('c41',{**c41,'firmware':'1.0.6.11.1'},c41_zip,build,tree_inputs,'1.0.6.11.1'),'a name of another stock base','unknown package label')
    # Once the label has its tag, the tree's file no longer counts: not to refuse the released ZIP, and not to allow another.
    moved={**copy.deepcopy(tree_inputs),'archive':{'bytes':1,'sha256':'0'*64}};other_pin={**c41,'zip':{**c41['zip'],'bytes':1,'sha256':'0'*64}}
    assert pp.release_pins('c41',c41,c41_zip,build,moved,'TMG27')==(pins,members,policy)
    refused_with(lambda:pp.release_pins('c41',other_pin,c41_zip,build,moved,'TMG27'),'a ZIP that only the tree records, under a released label',NOT_RECORDED)
    # The stock package passes and yields the stock pins: every member, the AP and the manifest included, is the stock
    # 1.0.7.22 ZIP's; the same target as the TMG package, and its own accepted versions.
    spins,smembers,spolicy=pp.release_pins('c41',stock,stock_zip,build,*T)
    with zipfile.ZipFile(stock10722) as z:stock_rows=z.read('OtaFileInfo.json');stock_ap=z.read('nuttx_ap.bin');stock_bth=z.read('nuttx_bth.bin')
    assert spins['name']=='STOCK-1.0.7.22' and (spins['zipBytes'],spins['zipSHA256'])==(10720077,stock['zip']['sha256'])
    assert spins['apSHA256']==hashlib.sha256(stock_ap).hexdigest()!=pins['apSHA256'] and spins['manifestSHA256']==hashlib.sha256(stock_rows).hexdigest()
    assert spolicy=={**policy,'acceptOsVersions':['Strix OS 1.0.6.11','Strix OS 1.0.7.22'],'acceptQueryCodes':['01.00.06.0011','01.00.07.0022']}
    assert len(smembers)==20 and {n for n in members if n not in ('nuttx_ap.bin','nuttx_bth.bin','OtaFileInfo.json')}=={n for n in smembers if smembers[n]==members[n]}
    # Package labels: a build of ours has a release label (TMGn or 1.0.7.22.n) and the stock package is STOCK-<base>; any other label is refused.
    assert pp.package_kind('TMG12','1.0.7.22')==pp.package_kind('1.0.7.22.1','1.0.7.22')=='TMG' and pp.package_kind('STOCK-1.0.7.22','1.0.7.22')=='STOCK'
    for label in ('1.0.7.22','1.0.6.11.1','1.0.7.22.0','TMG012','STOCK-1.0.6.11','stock-1.0.7.22','STOCK','STOCK-','TMG','tmg12','TMG12a','RELEASE','',None,12):
        refused_with(lambda:pp.package_kind(label,'1.0.7.22'),'package label '+repr(label),'unknown package label')
        refused_with(lambda:pp.release_pins('c41',{**stock,'firmware':label},stock_zip,build,*T),'a package labelled '+repr(label),'unknown package label')
    # The stock package is the stock ZIP and nothing else. Other bytes under the STOCK label are refused by the pin of the release
    # line; and with that pin moved to them, one changed member, a changed AP, or a reformatted manifest (same payloads, rows
    # rewritten) is still refused, each by the comparison with the stock ZIP.
    with zipfile.ZipFile(stock_zip) as z:simages=bytearray(z.read('images.bin'))
    with zipfile.ZipFile(c41_zip) as z:c41_ap=z.read('nuttx_ap.bin')
    simages[len(simages)//2]^=1
    for what,raw,text in (('a changed images.bin',rewrite_zip(stock_zip.read_bytes(),{'images.bin':bytes(simages)}),'images.bin is not the stock 1.0.7.22 member'),
                          ('the TMG27 AP',rewrite_zip(stock_zip.read_bytes(),{'nuttx_ap.bin':c41_ap}),'nuttx_ap.bin is not the stock 1.0.7.22 member'),
                          ('the whole TMG27 ZIP',c41_zip.read_bytes(),'is not the stock 1.0.7.22 member'),
                          ('a rewritten manifest',rewrite_zip(stock_zip.read_bytes(),{}),'OtaFileInfo.json is not the stock 1.0.7.22 manifest')):
        with tempfile.TemporaryDirectory(prefix='phone-pins-stock-') as tmp:
            path=Path(tmp)/'stock.zip';path.write_bytes(raw);changed={**stock,'zip':zip_spec(raw,'stock.zip')}
            for call in (lambda:pp.release_pins('c41',changed,path,build,*T),lambda:pp.resolve(changed,tmp,'c41',build,*T)):
                refused_with(call,'a STOCK package with '+what,'is not the official stock 1.0.7.22 ZIP that phone_pins.py pins')
            with stock_pin(pp,raw):refused_with(lambda:pp.release_pins('c41',changed,path,build,*T),'a STOCK package with '+what+', pin moved',text)
    # The stock ZIP file itself must be the one build-inputs.json records.
    refused_with(lambda:pp.release_pins('c41',stock,stock_zip,build,{**tree_inputs,'stockZIP':'0'*64},tree_label),'a stock ZIP the tree does not record','is not the one recorded in build-inputs.json')
    # The stock ZIP under a TMG label is refused by the tag rule, and with a record that names it by its own bytes: by its AP, or with a
    # BTH image in the record first for its Bluetooth core; the release's ZIP with only its AP put back to stock by its AP again.
    under=lambda label:{**c41,'firmware':label,'zip':stock['zip']}
    refused_with(lambda:pp.release_pins('c41',under('TMG98'),stock_zip,build,*T),'the stock ZIP under a TMG label','TMG98: no release tag fw/tmg98: only a released ZIP is listed with a zip')
    refused_with(lambda:pp.release_pins('c41',under('TMG98'),stock_zip,build,*T,names(under('TMG98'),bth=False)),'the stock ZIP under a TMG label, recorded','carries the stock 1.0.7.22 AP')
    refused_with(lambda:pp.release_pins('c41',under('TMG27'),stock_zip,build,*T),'the stock ZIP under TMG27',NOT_RECORDED)
    refused_with(lambda:pp.release_pins('c41',under('TMG27'),stock_zip,build,*T,names(under('TMG27'))),'the stock ZIP under TMG27, recorded',"nuttx_bth.bin is not the BTH image fw/tmg27's build-inputs.json pins")
    with tempfile.TemporaryDirectory(prefix='phone-pins-stock-ap-') as tmp:
        raw=rewrite_zip(c41_zip.read_bytes(),{'nuttx_ap.bin':stock_ap});path=Path(tmp)/'tmg-stock-ap.zip';path.write_bytes(raw);spec={**c41,'zip':zip_spec(raw)}
        refused_with(lambda:pp.release_pins('c41',spec,path,build,*T,names(spec)),'the TMG27 ZIP with the stock AP','carries the stock 1.0.7.22 AP')
    # Every member but AP must be the stock 1.0.7.22 member: one changed byte in images.bin (manifest rewritten to match,
    # recorded, so only the stock comparison can refuse it).
    with zipfile.ZipFile(c41_zip) as z:images=bytearray(z.read('images.bin'))
    images[len(images)//2]^=1
    with tempfile.TemporaryDirectory(prefix='phone-pins-member-') as tmp:
        raw=rewrite_zip(c41_zip.read_bytes(),{'images.bin':bytes(images),'nuttx_bth.bin':stock_bth});path=Path(tmp)/'member.zip';path.write_bytes(raw);spec={**c41,'firmware':'TMG98','zip':zip_spec(raw)}
        refused_with(lambda:pp.release_pins('c41',spec,path,build,*T,names(spec,bth=False)),'a non-stock images.bin','images.bin is not the stock 1.0.7.22 member')
    # An emulator-only build is never a phone release. Each probe is refused with its own message, and the same inputs
    # without the emuOnly condition are accepted (the ZIP and label probes use c41, the real release).
    # C41's ZIP also changes the Bluetooth core, which only a label whose own record pins that image may carry; the probes
    # under another label use an AP-only copy of it (its nuttx_bth.bin put back to stock), labelled TMG98, with a planted record
    # that names it and has no bth block.
    ap_dir=tempfile.TemporaryDirectory(prefix='phone-pins-ap-only-');ap_raw=rewrite_zip(c41_zip.read_bytes(),{'nuttx_bth.bin':stock_bth})
    ap_zip=Path(ap_dir.name)/'ap-only.zip';ap_zip.write_bytes(ap_raw)
    ap_only={**c41,'firmware':'TMG98','zip':zip_spec(ap_raw,'x/ap-only.zip')}
    real_tree={'archive':{'sha256':'0'*64},'stockBase':c41['stockBase']}
    pp.release_pins('c41',ap_only,ap_zip,build,real_tree,'TMG99',names(ap_only,bth=False))
    # The Bluetooth core is keyed by the package label's own build record, never by what RELEASE names (tools/phone_pins.py
    # label_record). On a later tree (planted: label TMG28, its own pins, its own BTH, no release), C41's TMG27 package
    # passes with the same pins: its nuttx_bth.bin is the image its tag's record pins and its ZIP is the one that record
    # names. Both with a planted record and through the real tag fw/tmg27, read with git.
    tagged=lambda label:copy.deepcopy(tree_inputs) if label=='TMG27' else None
    later={**copy.deepcopy(tree_inputs),'archive':{'bytes':1,'sha256':'2'*64,'md5':'0'*32}}
    later['bth']={**later['bth'],'BTHSHA256':'3'*64}
    assert pp.release_pins('c41',c41,c41_zip,build,later,'TMG28',tagged)==(pins,members,policy)
    assert pp.release_pins('c41',c41,c41_zip,build,later,'TMG28')==(pins,members,policy)
    # The same members in another ZIP under TMG27 are not the ZIP that tag records.
    with tempfile.TemporaryDirectory(prefix='phone-pins-rezipped-') as tmp:
        raw=rewrite_zip(c41_zip.read_bytes(),{});path=Path(tmp)/'rezipped.zip';path.write_bytes(raw)
        refused_with(lambda:pp.release_pins('c41',{**c41,'zip':zip_spec(raw)},path,build,later,'TMG28'),'another ZIP under TMG27',NOT_RECORDED)
    # A patched BTH that is not the image its label's record pins is refused, also in a ZIP the record names: under a tagged label and
    # under the tree's own; so is the stock BTH under TMG27, whose record pins a patched one.
    with zipfile.ZipFile(c41_zip) as z:other_bth=bytearray(z.read('nuttx_bth.bin'))
    other_bth[len(other_bth)//2]^=1;other_raw=rewrite_zip(c41_zip.read_bytes(),{'nuttx_bth.bin':bytes(other_bth)})
    other_zip=Path(ap_dir.name)/'other-bth.zip';other_zip.write_bytes(other_raw);other={**c41,'zip':zip_spec(other_raw,'x/other-bth.zip')}
    stock_bth_27={**ap_only,'firmware':'TMG27'}
    for spec,path,why in ((other,other_zip,'a BTH fw/tmg27 does not pin'),(stock_bth_27,ap_zip,'the stock BTH under TMG27')):
        for records in ((tagged,),()):   # the planted record, then the real tag
            refused_with(lambda:pp.release_pins('c41',spec,path,build,later,'TMG28',*records),why,NOT_RECORDED)
        refused_with(lambda:pp.release_pins('c41',spec,path,build,later,'TMG28',names(spec)),why+', recorded',"nuttx_bth.bin is not the BTH image fw/tmg27's build-inputs.json pins")
    own_other={**other,'firmware':'TMG98'}
    refused_with(lambda:pp.release_pins('c41',own_other,other_zip,build,names(own_other)('TMG98'),'TMG98'),'a BTH the tree does not pin, under the tree label','nuttx_bth.bin is not the BTH image build-inputs.json pins')
    # The pin is the record's own: a record (planted in place of the tag) that pins this other BTH and records its ZIP
    # lets it pass; with no release tag the ZIP is refused, and a record with no bth block needs the stock BTH (fail closed).
    planted={**copy.deepcopy(tree_inputs),'archive':{'bytes':len(other_raw),'sha256':other['zip']['sha256']}}
    planted['bth']={**planted['bth'],'BTHSHA256':hashlib.sha256(bytes(other_bth)).hexdigest()}
    pp.release_pins('c41',other,other_zip,build,later,'TMG28',lambda label:planted if label=='TMG27' else None)
    no_bth={k:v for k,v in planted.items() if k!='bth'}
    refused_with(lambda:pp.release_pins('c41',c41,c41_zip,build,later,'TMG28',lambda label:None),'C41 with no release tag for its label','TMG27: no release tag fw/tmg27: only a released ZIP is listed with a zip')
    refused_with(lambda:pp.release_pins('c41',other,other_zip,build,later,'TMG28',lambda label:no_bth),'a patched BTH whose tag has no bth block',"fw/tmg27's build-inputs.json has no bth block")
    # A package under a released label is the ZIP its tag records, on the tag's base: another archive or base is refused.
    for key,value in (('archive',{'bytes':1,'sha256':'4'*64}),('stockBase','1.0.6.11')):
        moved={**copy.deepcopy(tree_inputs),key:value}
        refused_with(lambda:pp.release_pins('c41',c41,c41_zip,build,later,'TMG28',lambda label:moved),'c41 with a tag record of another '+key,NOT_RECORDED)
    # Labels map to tags exactly; a label with no tag has no record.
    assert pp.tag_name('TMG25')=='fw/tmg25' and pp.tag_name('TMG9')=='fw/tmg9' and pp.tag_name('1.0.7.22.1')=='fw/1.0.7.22.1'
    for label in ('tmg25','TMG25a','TMG024','STOCK-1.0.7.22','1.0.7.22','fw/tmg25','',None):
        for call in (pp.tag_name,pp.tag_record):refused_with(lambda:call(label),'tag of '+repr(label),'not a release label')
    assert pp.tag_record('TMG240') is None and pp.tag_record('1.0.7.22.999') is None
    # A tag's record comes from git's clear answers only, and from this repository only. In a scratch repository: a tag with a record, a tag
    # from before the single tree (it records no ZIP), no tag; a record that is no JSON object, a tag on something else, a ref file that
    # is empty, broken or cannot be read and a folder that is no repository are errors, never "no tag". A caller's GIT_DIR changes nothing, and
    # neither does a local replacement of the record (git replace).
    with tempfile.TemporaryDirectory(prefix='phone-pins-tags-') as tmp,tempfile.TemporaryDirectory(prefix='phone-pins-no-repo-') as none:
        git(tmp,'init','-q');plant_tag(tmp,'TMG1',None);plant_tag(tmp,'TMG2',{'archive':{'sha256':'a'*64}});plant_tag(tmp,'TMG3',[1]);plant_tag(tmp,'1.0.7.22.2',{'archive':{'sha256':'b'*64}})
        git(tmp,'tag','fw/tmg4','refs/tags/fw/tmg2:firmware/build-inputs.json')
        was=os.environ.get('GIT_DIR');os.environ['GIT_DIR']=str(FW.parent/'.git')   # it has fw/tmg27, and other tags TMG2 and TMG3
        try:
            assert [pp.tag_record(label,tmp) for label in ('TMG1','TMG2','TMG27','1.0.7.22.2','1.0.7.22.1')]==[{},{'archive':{'sha256':'a'*64}},None,{'archive':{'sha256':'b'*64}},None]
            refused_with(lambda:pp.tag_record('TMG3',tmp),'a record that is a list','fw/tmg3: firmware/build-inputs.json is not an object')
            refused_with(lambda:pp.tag_record('TMG4',tmp),'a tag on a file','fw/tmg4: git ls-tree failed')
            refused_with(lambda:pp.tag_record('TMG27',none),'a folder that is no repository','fw/tmg27: git show-ref failed')
            for label,content,mode in (('TMG5',b'',0o644),('TMG6',b'garbage\n',0o644),('TMG7',b'x',0)):
                ref=Path(tmp)/'.git/refs/tags/fw'/label.lower();ref.write_bytes(content);ref.chmod(mode)
                refused_with(lambda:pp.tag_record(label,tmp),'a broken ref file','fw/%s: git show-ref failed (exit 1), so the release tag cannot be read'%label.lower())
                ref.unlink();assert pp.tag_record(label,tmp) is None
        finally:
            os.environ.pop('GIT_DIR') if was is None else os.environ.update(GIT_DIR=was)
        git(tmp,'replace','refs/tags/fw/tmg2:firmware/build-inputs.json','refs/tags/fw/1.0.7.22.2:firmware/build-inputs.json');pp._TAG_RECORDS.clear()
        assert pp.tag_record('TMG2',tmp)=={'archive':{'sha256':'a'*64}}
        path=os.environ['PATH'];os.environ['PATH']=none
        try:refused_with(lambda:pp.tag_record('TMG5',tmp),'no git to ask','git')
        finally:os.environ['PATH']=path
    # The build code that the released phone builds name a label by: the newest tag app/cN that has one, by its number. A tag without the key or
    # without the file is passed over, and so is a tag of another name; a tag that git cannot read is an error, never "no code".
    with tempfile.TemporaryDirectory(prefix='phone-pins-app-tags-') as tmp,tempfile.TemporaryDirectory(prefix='phone-pins-no-repo-') as none:
        git(tmp,'init','-q');path=Path(tmp)/'ios-addon/releases.json';path.parent.mkdir()
        for tag,value in (('c9',{'buildCodes':{'TMG9':'9a'*32,'TMG8':'8a'*32}}),('c10',{'buildCodes':{'TMG9':'1a'*32}}),('c11',{'schema':1}),('c12',None),('c99-test',{'buildCodes':{'TMG9':'ff'*32}})):
            path.unlink(missing_ok=True)
            if value is not None:path.write_text(json.dumps(value))
            git(tmp,'add','-A');git(tmp,'commit','-q','--allow-empty','-m',tag);git(tmp,'tag','-a','-m',tag,'app/'+tag)
        assert [pp.shipped_code(label,tmp) for label in ('TMG9','TMG8','TMG7')]==[('1a'*32,'app/c10'),('8a'*32,'app/c9'),None]
        # The newest phone release up to a number, whether it has codes or not.
        old=('app/c9',{'TMG9':'9a'*32,'TMG8':'8a'*32})
        assert [pp.newest_codes(limit,tmp) for limit in (8,9,10,11,12,99)]==[None,old,('app/c10',{'TMG9':'1a'*32}),('app/c11',{}),('app/c12',{}),('app/c12',{})]
        (Path(tmp)/'.git/refs/tags/app/c13').write_bytes(b'');refused_with(lambda:pp.newest_codes(9,tmp),'a broken phone release tag, newest','git tag failed, so the phone release tags cannot be read')
        refused_with(lambda:pp.newest_codes(9,none),'a folder that is no repository, newest','git tag failed');refused_with(lambda:pp.shipped_code('TMG9',tmp),'a broken phone release tag','git tag failed, so the phone release tags cannot be read')
        refused_with(lambda:pp.shipped_code('TMG9',none),'a folder that is no repository','git tag failed')
    with tempfile.TemporaryDirectory(prefix='phone-pins-no-phone-') as tmp:
        nophone=no_phone_build(tmp)
        for spec,path in ((c41,c41_zip),(stock,stock_zip)):refused_with(lambda:pp.release_pins('c41',spec,path,nophone,*T),spec['firmware']+' on a stock base with no phone release','has no phone release')
    # A ZIP of another base listed under 1.0.7.22 is refused by its own bytes: the stock 1.0.5.12 package.
    old_shape={**copy.deepcopy(c41),'firmware':'TMG98','zip':zip_spec(stock10512.read_bytes())}
    refused_with(lambda:pp.release_pins('c41',old_shape,stock10512,build,*T,names(old_shape)),'a 1.0.5.12 ZIP listed under 1.0.7.22','not a build on stock 1.0.7.22')
    # An emulator image says so in its own bytes: refused with a release name and a record that names it. The notice is put into
    # the AP's last zero bytes before its 8-byte trailer, so that everything else about this build still passes.
    with zipfile.ZipFile(ap_zip) as z:marked=bytearray(z.read('nuttx_ap.bin'))
    notice=build.EMU_NOTICE.encode();at=len(marked)-8-len(notice);marked[at:at+len(notice)]=notice
    raw=rewrite_zip(ap_raw,{'nuttx_ap.bin':bytes(marked)});emu_image=Path(ap_dir.name)/'emu-image.zip';emu_image.write_bytes(raw)
    named={**ap_only,'zip':zip_spec(raw,'emu-image.zip')}
    refused_with(lambda:pp.release_pins('c41',named,emu_image,build,real_tree,'TMG99',names(named,bth=False)),'an emulator image under a release name','holds an emulator-only image')
    refused_with(lambda:pp.resolve(named,ap_dir.name,'c41',build,real_tree,'TMG99',names(named,bth=False)),'the same through resolve','holds an emulator-only image')
    # The notice of the check is the one the module carries.
    board=(FW/'src/board-emu-v2/board.c').read_text();assert board.count('tb_notice[]="TurboIO " TIO_RELEASE_LABEL')==1 and build.EMU_NOTICE+'";' in board
    emu_tree={'archive':{'sha256':ap_only['zip']['sha256']},'stockBase':c41['stockBase'],'emuOnly':True}
    refused_with(lambda:pp.release_pins('c41',ap_only,ap_zip,build,{**emu_tree,'archive':{'sha256':'0'*64}},ap_only['firmware']),'the label of an emuOnly tree','label of an emuOnly tree')
    refused_with(lambda:pp.release_pins('c41',ap_only,ap_zip,build,emu_tree,'TMG99'),'the ZIP of an emuOnly tree','TMG98: no release tag fw/tmg98')
    refused_with(lambda:pp.release_pins('c41',c41,c41_zip,build,{**tree_inputs,'emuOnly':True},tree_label),'c41 under an emuOnly tree','label of an emuOnly tree')
    emu_name=copy.deepcopy(c41);emu_name['zip']['input']='tmg27/StrixOS-1.0.7.22-CuckooOS-TMG27-EMU-ONLY-NOT-FOR-DEVICE.zip'
    refused_with(lambda:pp.release_pins('c41',emu_name,c41_zip,build,*T),'an -EMU-ONLY- input name','-EMU-ONLY-')
    refused_with(lambda:pp.pins_for(stock1055,'TMG9','1.0.7.22'),'a 1.0.5.5 ZIP read with the 1.0.7.22 package shape','payload manifest rows')
    # Same row count, one payload renamed (in the ZIP and its manifest): only the payload-name check can refuse it.
    with tempfile.TemporaryDirectory(prefix='phone-pins-names-') as tmp:
        renamed=Path(tmp)/'renamed.zip';renamed.write_bytes(rewrite_zip(c41_zip.read_bytes(),{},{'amap_rtos_sdk':'amap_rtos_sdx'}))
        refused_with(lambda:pp.pins_for(renamed,'TMG27','1.0.7.22'),'a ZIP with a renamed payload, same row count','payload names are not the stock')
    # --tree: a plain build of the tree against the record of the tree's label, in copies of the tool with a repository of their own. The
    # build folder holds C41's ZIP under the tree's release name. A released label takes its tag's record and not the tree's file; an
    # untagged one the tree's file, or in an open tree the record beside the ZIP; and only a file with exactly the tree's release name is read.
    tmg27='StrixOS-1.0.7.22-CuckooOS-TMG27-CANDIDATE-NOT-APPROVED.zip';other_archive={**tree_inputs,'archive':{**tree_inputs['archive'],'sha256':'0'*64}}
    no_archive={k:v for k,v in tree_inputs.items() if k!='archive'};opened=build.without_outputs(tree_inputs);good=c41_zip.read_bytes();flipped=bytearray(good);flipped[-1]^=1
    for why,label,tag,tree,name,raw,want,*beside in (
        ('a released tree',             'TMG27',tree_inputs,  tree_inputs,  tmg27,good,'TMG27: the build has SHA-256 '+c41['zip']['sha256']+", as fw/tmg27's build-inputs.json records"),
        ('a released tree, other pins', 'TMG27',tree_inputs,  other_archive,tmg27,good,"as fw/tmg27's build-inputs.json records"),
        ('a changed released tree',     'TMG27',other_archive,tree_inputs,  tmg27,good,ValueError("not the ZIP that fw/tmg27's build-inputs.json records: TMG27 is released, so a changed tree needs the next label")),
        ('a release with no record',    'TMG27',None,         tree_inputs,  tmg27,good,ValueError("not the ZIP that fw/tmg27's build-inputs.json records")),
        ('one other byte',              'TMG27',tree_inputs,  tree_inputs,  tmg27,bytes(flipped),ValueError("not the ZIP that fw/tmg27's build-inputs.json records")),
        ('an untagged tree',            'TMG28',tree_inputs,  tree_inputs,  tmg27.replace('27','28'),good,'as build-inputs.json records'),
        ('an untagged tree, other pins','TMG28',tree_inputs,  other_archive,tmg27.replace('27','28'),good,ValueError('not the ZIP that build-inputs.json records')),
        ('an untagged tree, a pin gone','TMG28',tree_inputs,  no_archive,   tmg27.replace('27','28'),good,ValueError('holds some output pins but not archive')),
        ('an open tree',                'TMG28',tree_inputs,  opened,       tmg27.replace('27','28'),good,'as build-inputs.pinned.json beside it records',tree_inputs),
        ('an open tree, no record',     'TMG28',tree_inputs,  opened,       tmg27.replace('27','28'),good,ValueError('this tree records no build')),
        ('an open tree, other record',  'TMG28',tree_inputs,  opened,       tmg27.replace('27','28'),good,ValueError('not the ZIP that build-inputs.pinned.json beside it records'),other_archive),
        ('an open tree, other sources', 'TMG28',tree_inputs,  opened,       tmg27.replace('27','28'),good,ValueError('built from other sources than this tree holds now'),tree_inputs,'0'*64),
        ('an open tree, no identity',   'TMG28',tree_inputs,  opened,       tmg27.replace('27','28'),good,ValueError('built from other sources than this tree holds now'),tree_inputs,None),
        ('an open tree, other inputs',  'TMG28',tree_inputs,  opened,       tmg27.replace('27','28'),good,ValueError('built from other inputs'),{**tree_inputs,'stockZIP':'0'*64}),
        ('a released label, open tree', 'TMG27',tree_inputs,  opened,       tmg27,good,"as fw/tmg27's build-inputs.json records",other_archive),
        ('the same, a changed build',   'TMG27',other_archive,opened,       tmg27,good,ValueError('TMG27 is released, so a changed tree needs the next label'),tree_inputs),
        ('the ZIP of another label',    'TMG28',tree_inputs,  tree_inputs,  tmg27,good,ValueError('No such file')),
        ('an inject twin',              'TMG27',tree_inputs,  tree_inputs,  tmg27.replace('TMG27','TMG27-INJECT-3'),good,ValueError('No such file')),
        ('an emulator-only tree',       'EMU-ONLY-X',tree_inputs,{**tree_inputs,'emuOnly':True},tmg27,good,'emulator-only tree: nothing for the phone')):
        with tempfile.TemporaryDirectory(prefix='phone-pins-tree-') as tmp:
            tmp=Path(tmp);git(tmp,'init','-q');plant_tag(tmp,'TMG27',tag);(tmp/'firmware/tools').mkdir();(tmp/'build').mkdir()
            shutil.copy(FW/'tools/phone_pins.py',tmp/'firmware/tools');plant_sources(tmp/'firmware',tree_inputs)
            (tmp/'firmware/build-inputs.json').write_text(json.dumps(tree));(tmp/'firmware/RELEASE').write_text(label+'\n');(tmp/'build'/name).write_bytes(raw)
            if beside:   # what the build wrote beside its ZIP: its record, and the identity of its sources (another one, or none)
                (tmp/'build/build-inputs.pinned.json').write_text(json.dumps(beside[0]));identity=(beside+[tree_identity(tmp/'firmware',tree)])[1]
                if identity:(tmp/'build/identity.sha256').write_text(identity+'\n')
            copy_pp=load(tmp/'firmware/tools/phone_pins.py','phone_pins_tree_copy');out,err=io.StringIO(),io.StringIO()
            with contextlib.redirect_stdout(out),contextlib.redirect_stderr(err):code=copy_pp.main(['--tree',str(tmp/'build')])
            if isinstance(want,str):assert code==0 and out.getvalue().startswith('PHONEPINS_TREE_OK ') and want in out.getvalue(),(why,out.getvalue(),err.getvalue())
            else:assert code==1 and not out.getvalue() and str(want) in err.getvalue(),(why,out.getvalue(),err.getvalue())
    # Every mode refuses each emulator-only condition on its own, --resolve included; the unplanted copy resolves c41.
    emu_planted(FW/'tools/phone_pins.py',None,ED/'releases.json',zips,'c41',None,tree_inputs)
    for why,(plant,_text) in EMU_PLANTS.items():emu_planted(FW/'tools/phone_pins.py',why,ED/'releases.json',zips,'c41',plant,tree_inputs)
    # The tag rule against ZIPs that must never be flashed: the 17 that a typed list refused before it (emulator-only TMG12 candidates, TMG21,
    # and ZIPs that a later one of the same label replaced). Each is refused by the rule, before its ZIP is read (the path does not exist),
    # in release_pins and in --resolve, under every label: with a release tag, because the tag records another ZIP (its size and base are
    # given right, so only the hash is wrong); with none, because it is no release; and under the tree's own label before its tag, because the
    # tree records another. The ZIP that each tag does record gets past the rule: that call fails only at the missing file.
    replaced=former_deny_list();assert len(replaced)==17
    counts={'tag':0,'none':0,'old':0}
    for n in range(2,41):
        label='TMG%d'%n;tag='fw/tmg%d'%n;record=pp.tag_record(label);archive=(record or {}).get('archive')
        if record is None:kind,text='none',label+': no release tag '+tag+': only a released ZIP is listed with a zip'
        elif not archive:kind,text='old',label+': '+tag+"'s build-inputs.json records no ZIP"
        else:kind,text='tag',label+': this is not the ZIP that '+tag+"'s build-inputs.json records"
        counts[kind]+=1
        spec=lambda sha:{**c41,'firmware':label,'stockBase':(record or {}).get('stockBase') or '1.0.7.22','zip':{'input':'x/x-CANDIDATE-NOT-APPROVED.zip','bytes':(archive or {}).get('bytes',1),'sha256':sha}}
        modes=lambda sha,tree=T:(lambda:pp.release_pins('c41',spec(sha),Path(ap_dir.name)/'missing.zip',build,*tree),lambda:pp.resolve(spec(sha),ap_dir.name,'c41',build,*tree))
        for sha in replaced:
            for call in modes(sha):refused_with(call,'the replaced ZIP '+sha[:8]+' under '+label,text)
            if kind=='none':
                for call in modes(sha,(tree_inputs,label)):refused_with(call,'the replaced ZIP '+sha[:8]+' under the tree label '+label,label+': this is not the ZIP that build-inputs.json records')
        if kind=='tag' and record.get('stockBase'):   # TMG9's record names no stock base, so nothing passes under it
            for call in modes(archive['sha256']):refused_with(call,"the ZIP of "+tag+', which does not exist here','No such file or directory')
    assert counts['tag']>=15 and counts['old']==7 and counts['none']>=4,counts
    with tempfile.TemporaryDirectory(prefix='phone-pins-resolve-') as tmp:
        target=Path(tmp)/c41['zip']['input'];target.parent.mkdir(parents=True);shutil.copyfile(c41_zip,target)
        assert pp.resolve(c41,tmp,'c41',build,*T)==target
    # --resolve hands out a stored ZIP only for a release tag. In a copy of the tool, in a repository without the tag, whose tree is TMG27 and
    # records C41's ZIP: --check and --resolve's own function take the tree's record, the mode itself names no path. With the tag it does.
    with tempfile.TemporaryDirectory(prefix='phone-pins-untagged-') as tmp:
        tmp=Path(tmp);git(tmp,'init','-q');(tmp/'firmware/tools').mkdir(parents=True);target=tmp/'inputs'/c41['zip']['input'];target.parent.mkdir(parents=True);shutil.copyfile(c41_zip,target)
        for file in ('tools/phone_pins.py','build.py'):shutil.copy(FW/file,tmp/'firmware'/file)
        (tmp/'firmware/RELEASE').write_text('TMG27\n')
        for tagged_now in (False,True):
            if tagged_now:plant_tag(tmp,'TMG27',tree_inputs)
            (tmp/'firmware/build-inputs.json').write_text(json.dumps(tree_inputs));copy_pp=load(tmp/'firmware/tools/phone_pins.py','phone_pins_untagged_%d'%tagged_now)
            assert copy_pp.resolve(copy_pp.package_spec(release),tmp/'inputs','c41')==target
            out,err=io.StringIO(),io.StringIO()
            with contextlib.redirect_stdout(out),contextlib.redirect_stderr(err):code=copy_pp.main(['--resolve','c41','--releases',str(ED/'releases.json'),'--inputs',str(tmp/'inputs')])
            if tagged_now:assert (code,out.getvalue())==(0,str(target)+'\n'),err.getvalue()
            else:assert code==1 and not out.getvalue() and 'c41: no release tag fw/tmg27: --resolve names only a released ZIP' in err.getvalue(),err.getvalue()
    for own in ('TMG28','1.0.7.22.1'):candidates(release,tree_inputs,c41_zip,own)
    # releases.json validation.
    data=json.loads((ED/'releases.json').read_text())
    def bad_releases(mutate,why):
        d=copy.deepcopy(data);mutate(d)
        with tempfile.NamedTemporaryFile('w',suffix='.json',delete=False) as f:json.dump(d,f)
        try:refused(lambda:pp.load_releases(f.name),why)
        finally:Path(f.name).unlink()
    P=lambda d:d['releases']['c41']['packages']
    for i in (0,1):
        bad_releases(lambda d:P(d)[i]['zip'].update(input='/abs/zip'),'absolute ZIP path')
        bad_releases(lambda d:P(d)[i]['zip'].update(input='../zip'),'parent ZIP path')
        bad_releases(lambda d:P(d)[i]['zip'].update(sha256='X'*64),'malformed SHA-256')
        bad_releases(lambda d:P(d)[i].update(zip=None),'a null ZIP')
        bad_releases(lambda d:P(d)[i].update(zip={}),'an empty ZIP entry')
        bad_releases(lambda d:P(d)[i].update(acceptCurrent=['1.0.7.22','1.0.7.22']),'duplicate accepted version')
        bad_releases(lambda d:P(d)[i].update(acceptCurrent=[]),'no accepted version')
        bad_releases(lambda d:P(d)[i].update(acceptCurrent=['1.0.7']),'malformed accepted version')
    bad_releases(lambda d:P(d)[1].pop('zip'),'a stock package without a ZIP')   # a TMG package without one is a candidate: candidates()
    # The packages: one TMG build first, then the base's stock package; labels as above; distinct ZIPs; the
    # single-package keys of the old schema are refused.
    bad_releases(lambda d:P(d).reverse(),'stock package first')
    bad_releases(lambda d:P(d).pop(0),'stock package only')
    bad_releases(lambda d:P(d).pop(1),'TMG package only')
    bad_releases(lambda d:P(d).clear(),'no package')
    bad_releases(lambda d:P(d).append({**copy.deepcopy(P(d)[1]),'zip':{'input':'x.zip','bytes':1,'sha256':'0'*64}}),'three packages')
    bad_releases(lambda d:P(d).__setitem__(1,{**copy.deepcopy(P(d)[1]),'label':'TMG27'}),'two TMG packages')
    bad_releases(lambda d:P(d)[1].update(label='STOCK-1.0.6.11'),'a stock package of another base')
    bad_releases(lambda d:P(d)[1].update(label='RECOVERY'),'an unknown label')
    bad_releases(lambda d:P(d)[0].update(label='tmg27'),'malformed firmware label')
    bad_releases(lambda d:P(d)[1].update(zip=copy.deepcopy(P(d)[0]['zip'])),'two packages with one ZIP')
    bad_releases(lambda d:d['releases']['c41'].update(packages=P(d)[0]),'packages not a list')
    for old,value in (('firmware','TMG12'),('zip',{'input':'x.zip','bytes':1,'sha256':'0'*64}),('acceptCurrent',['1.0.7.22'])):
        bad_releases(lambda d:d['releases']['c41'].update({old:value}),'the old top-level '+old)
    # The build codes: none without the key; each label ours, each code well formed and its own. A label that no release lists stays.
    def codes_of(value):
        with tempfile.NamedTemporaryFile('w',suffix='.json',delete=False) as f:json.dump(value,f)
        try:return pp.load_build_codes(f.name)
        finally:Path(f.name).unlink()
    assert codes_of({k:v for k,v in data.items() if k!='buildCodes'})=={} and codes_of(data)==data['buildCodes'] and data['buildCodes']['TMG27']==TMG27_CODE
    earlier={'TMG9':'1d'*32,'TMG27':TMG27_CODE,'1.0.7.22.1':'2e'*32};assert codes_of({'buildCodes':earlier})==earlier
    for why,codes,text in (('a stock label',{'STOCK-1.0.7.22':'1d'*32},"not a release label: 'STOCK-1.0.7.22'"),('RayNeo\'s version',{'1.0.7.22':'1d'*32},"not a release label: '1.0.7.22'"),
                           ('63 digits',{'TMG27':TMG27_CODE[1:]},'64 lower-case hex digits'),('upper case',{'TMG27':TMG27_CODE.upper()},'64 lower-case hex digits'),('zeros',{'TMG27':'0'*64},'not all zeros'),
                           ('a number',{'TMG27':1},'64 lower-case hex digits'),('null',{'TMG27':None},'64 lower-case hex digits'),('one code twice',{**earlier,'TMG10':TMG27_CODE},'two labels share one build code'),('a list',[TMG27_CODE],'an object of label')):
        refused_with(lambda:codes_of({'buildCodes':codes}),'build codes: '+why,text)
    # Hosts and stock bases are in phone_release_line_test.py.
    bad_releases(lambda d:d.update(releases={}),'no release')
    bad_releases(lambda d:d.update(schema=2),'another schema')
    for name in ('default','C41','c','c23a','r22'):
        bad_releases(lambda d:d['releases'].update({name:d['releases']['c41']}),'release name '+name)
    # Two releases are valid input.
    two=copy.deepcopy(data);two['releases']={'c41':copy.deepcopy(data['releases']['c41']),'c42':copy.deepcopy(data['releases']['c41'])}
    with tempfile.NamedTemporaryFile('w',suffix='.json',delete=False) as f:json.dump(two,f)
    try:assert list(pp.load_releases(f.name))==['c41','c42']
    finally:Path(f.name).unlink()
    # Rendering. One release: one block, selected with no define (the header defines TIO_RELEASE_C41 itself). Its JSON is
    # the default package's pins plus the policy at the top level, and "packages" with both entries; there is no firmware-pins.json.
    computed={'c41':[(pins,members,policy),(spins,smembers,spolicy)]}
    out=pp.render({'c41':release},computed);header=out['FirmwarePins.h']
    written=json.loads(out['firmware-pins-c41.json'])
    assert set(out)=={'FirmwarePins.h','firmware-pins-c41.json'} and {k:v for k,v in written.items() if k!='packages'}=={**pins,**policy}
    assert [e['name'] for e in written['packages']]==['TMG27','STOCK-1.0.7.22'] and [e['resource'] for e in written['packages']]==['TurboWeReadCandidate.zip','TurboStockFirmware.zip']
    assert written['packages'][0]=={**pins,'kind':'TMG','resource':'TurboWeReadCandidate.zip','otaVersion':policy['otaVersion'],'acceptOsVersions':policy['acceptOsVersions'],'acceptQueryCodes':policy['acceptQueryCodes']}
    assert written['packages'][1]=={**spins,'kind':'STOCK','resource':'TurboStockFirmware.zip','otaVersion':spolicy['otaVersion'],'acceptOsVersions':spolicy['acceptOsVersions'],'acceptQueryCodes':spolicy['acceptQueryCodes']}
    text=header.decode()
    # The table of build codes is no release's own: one line before the first block, in the file's order, and the block is the same with and without it.
    coded=pp.render({'c41':release},computed,earlier)['FirmwarePins.h'].decode();line=lambda table:'#define TIO_KNOWN_BUILDS '+table+'\n'
    assert line('@{}') in text and coded==text.replace(line('@{}'),line('@{@"%s":@"TMG9",@"%s":@"TMG27",@"%s":@"1.0.7.22.1"}'%('1d'*32,TMG27_CODE,'2e'*32)))
    assert coded.count('TIO_KNOWN_BUILDS')==1 and coded.index('TIO_KNOWN_BUILDS')<coded.index('#if !defined(TIO_RELEASE_C41)')
    assert text.count('#define TIO_FW_DEFAULT_ZIP_SHA256 @"'+pins['zipSHA256']+'"')==1 and '#define TIO_FW_ZIP_SHA256 ' not in text and '#define TIO_RELEASE_C41 1' in text and '#error' not in text
    assert '#if defined(TIO_RELEASE_C41)' in text and '#define TIO_FW_RELEASE @"c41"' in text and '#define TIO_FW_PACKAGE_COUNT 2u' in text
    assert '#define TIO_FW_OTA_VERSION @"Strix OS 1.0.7.22"' in text and '#define TIO_FW_OTA_FOLDER @"Strix_OS_1.0.7.22"' in text and '#define TIO_FW_DEFAULT_NAME @"TMG27"' in text
    assert '#define TIO_FW_RELEASE_MARKER "ota release=c41; firmware=TMG27; zip='+pins['zipSHA256']+'; accepts Strix OS 1.0.7.22; target Strix OS 1.0.7.22; package=STOCK-1.0.7.22; zip='+spins['zipSHA256']+'; accepts Strix OS 1.0.6.11, Strix OS 1.0.7.22; target Strix OS 1.0.7.22"' in text
    # The hosts are releases.json's, in the header and in the JSON: flash authorization reads them.
    assert '#define TIO_FW_HOSTS @[@"1037-full"]\n' in text and text.count('TIO_FW_HOSTS')==1 and written['hosts']==release['hosts']==['1037-full']
    other_host=pp.release_pins('c41',{**c41,'hosts':['1099-full']},c41_zip,build,*T)[2]
    assert other_host=={**policy,'hosts':['1099-full']} and b'#define TIO_FW_HOSTS @[@"1099-full"]\n' in pp.render({'c41':release},{'c41':[(pins,members,other_host)]})['FirmwarePins.h']
    package_line=[line for line in text.splitlines() if line.startswith('#define TIO_FW_PACKAGES ')]
    assert len(package_line)==1 and package_line[0].count('@"memberPins":@{')==2 and package_line[0].index('@"name":@"TMG27"')<package_line[0].index('@"name":@"STOCK-1.0.7.22"')
    for entry_members in (members,smembers):
        for name,(size,digest) in entry_members.items():assert '@"%s":@[@%d,@"%s"]'%(name,size,digest) in package_line[0],name
    assert preprocess(header,[])[:2]==(0,'RELEASE_IS @"c41"') and preprocess(header,['-DTIO_RELEASE_C41=1'])[:2]==(0,'RELEASE_IS @"c41"')
    # Two releases: one block each in order, no define is a compile error, and so are two defines.
    two_releases={'c41':release,'c42':{**copy.deepcopy(release),'builds':'fixture'}}
    out2=pp.render(two_releases,{'c41':[(pins,members,{**policy,'release':'c41'})],'c42':[(pins,members,{**policy,'release':'c42'})]})
    text2=out2['FirmwarePins.h'].decode()
    assert set(out2)=={'FirmwarePins.h','firmware-pins-c41.json','firmware-pins-c42.json'}
    assert '#define TIO_RELEASE_' not in text2 and '#error "more than one TIO_RELEASE_<NAME> defined"' in text2 and '#error "several releases: define one TIO_RELEASE_<NAME>"' in text2
    assert text2.index('#if defined(TIO_RELEASE_C41)')<text2.index('#elif defined(TIO_RELEASE_C42)')
    assert preprocess(out2['FirmwarePins.h'],['-DTIO_RELEASE_C42=1'])[:2]==(0,'RELEASE_IS @"c42"')
    for defines,why in (([],'several releases'),(['-DTIO_RELEASE_C41=1','-DTIO_RELEASE_C42=1'],'more than one')):
        code,_line,err=preprocess(out2['FirmwarePins.h'],defines)
        if code==0 or why not in err:raise SystemExit('two releases with '+repr(defines)+' did not fail with '+why+': '+err)
    with tempfile.TemporaryDirectory(prefix='phone-pins-c41-') as tmp:
        tmp=Path(tmp);inputs=tmp/'inputs';target=inputs/c41['zip']['input'];stock_target=inputs/stock['zip']['input']
        for source,to in ((c41_zip,target),(stock_zip,stock_target)):to.parent.mkdir(parents=True);shutil.copyfile(source,to)
        def quiet(*argv):
            with contextlib.redirect_stdout(io.StringIO()) as printed,contextlib.redirect_stderr(io.StringIO()):code=pp.main(list(argv))
            return code,printed.getvalue()
        # C41 alone, whatever else releases.json lists: the gate's pins stage checks the committed files of the whole list.
        alone=tmp/'releases.json';alone.write_text(json.dumps({**data,'releases':{'c41':data['releases']['c41']}}))
        IN=('--releases',str(alone),'--inputs',str(inputs))
        # --resolve prints the first package's path, and --package names the other one.
        for argv,want in (((),target),(('--package','STOCK-1.0.7.22'),stock_target),(('--package','TMG27'),target)):
            assert quiet(*IN,'--resolve','c41',*argv)==(0,str(want)+'\n'),argv
        # A listed TMG package needs its build code, and that one stands in its AP. A label that no release lists must be released, and its code the one
        # that a released phone build has: here TMG9 and 1.0.7.22.1 are, by made-up tags.
        shipped={'TMG9':('1d'*32,'app/c41'),'1.0.7.22.1':('2e'*32,'app/c41')};own_record,own_shipped=pp.tag_record,pp.shipped_code
        pp.tag_record=lambda label,root=None:{} if label in (*shipped,'TMG8') else own_record(label,root);pp.shipped_code=lambda label,root=None:shipped.get(label)
        def coded_as(codes,mode='--check'):
            planted=tmp/'coded.json';planted.write_text(json.dumps({'schema':1,'releases':{'c41':data['releases']['c41']},**({} if codes is None else {'buildCodes':codes})}));to=tmp/'coded'
            with contextlib.redirect_stdout(io.StringIO()),contextlib.redirect_stderr(io.StringIO()) as err:code=pp.main(['--releases',str(planted),'--inputs',str(inputs),mode,str(to)])
            return code,err.getvalue()
        assert coded_as(earlier,'--write')==coded_as(earlier)==(0,'') and (tmp/'coded/FirmwarePins.h').read_text()==coded
        for codes,why in ((None,'c41: TMG27 has no build code in releases.json buildCodes'),({'TMG9':'1d'*32},'c41: TMG27 has no build code in releases.json buildCodes'),
                          ({'TMG27':'e'+TMG27_CODE[1:]},'c41: the build code of TMG27 is not in its nuttx_ap.bin'),
                          ({**earlier,'TMG9':'3f'*32},'buildCodes: TMG9: this is not the build code that app/c41 has'),
                          ({**earlier,'TMG8':'3f'*32},'buildCodes: TMG8: no release lists its ZIP, and no tag app/cN has its build code'),
                          ({**earlier,'TMG29':'3f'*32},'buildCodes: TMG29: no release lists its ZIP, and it has no release tag fw/tmg29')):
            for mode in ('--check','--write'):
                code,err=coded_as(codes,mode);assert code==1 and why in err,(codes,mode,err)
        # The codes of the newest phone release must all be there. It is asked for up to the newest release of the list, C41 here.
        own_newest=pp.newest_codes;pp.newest_codes=lambda limit,root=None:{41:('app/c41',{'TMG27':TMG27_CODE,'TMG9':'1d'*32})}[limit]
        for mode in ('--check','--write'):
            code,err=coded_as({'TMG27':TMG27_CODE},mode);assert code==1 and 'buildCodes: app/c41 names TMG9 by its build code and this list does not: merge that release first' in err,(mode,err)
            assert coded_as(earlier,mode)==(0,'')
        pp.newest_codes=own_newest
        assert (tmp/'coded/FirmwarePins.h').read_text()==coded;pp.tag_record,pp.shipped_code=own_record,own_shipped
        # --write gives C41's committed pins, byte for byte: its JSON, and its block in the header (the whole header while it is the only
        # release); --check accepts what --write wrote.
        out_dir=tmp/'out';assert quiet(*IN,'--write',str(out_dir))[0]==0 and quiet(*IN,'--check',str(out_dir))[0]==0
        header=pp.render({'c41':release},computed,data['buildCodes'])['FirmwarePins.h'];out['FirmwarePins.h']=header
        assert {p.name:p.read_bytes() for p in out_dir.iterdir()}==out and out['firmware-pins-c41.json']==(ED/'firmware-pins-c41.json').read_bytes()
        committed=(ED/'FirmwarePins.h').read_bytes();assert '\n'.join(pp.block('c41',computed['c41'])).encode() in committed and (list(releases)!=['c41'] or committed==header)
        # --verify: each ZIP only as its own package; unknown release names and package labels, or --package without
        # --resolve/--verify, are refused.
        verify=lambda path,*argv:quiet('--releases',str(alone),'--verify','c41','--zip',str(path),'--dir',str(out_dir),*argv)[0]
        STOCK=('--package','STOCK-1.0.7.22')
        assert verify(target)==0 and verify(stock_target,*STOCK)==0 and verify(stock_target)==1 and verify(target,*STOCK)==1
        for label in ('STOCK-1.0.6.11','TMG11','stock',''):
            assert quiet(*IN,'--resolve','c41','--package',label)[0]==1 and verify(stock_target,'--package',label)==1,label
        assert quiet(*IN,'--package','STOCK-1.0.7.22','--write',str(tmp/'nowhere'))[0]==1 and not (tmp/'nowhere').exists()
        for name in ('c99','c20','c38','c39','c40','default','C41',''):
            assert quiet(*IN,'--resolve',name)[0]==1 and quiet('--releases',str(alone),'--verify',name,'--zip',str(target),'--dir',str(out_dir))[0]==1,name
        # --verify of a changed JSON is refused: a top-level value, or the stock package's entry.
        pins_json=out_dir/'firmware-pins-c41.json';original=pins_json.read_bytes()
        changed=json.loads(original);changed['feedVersionCode']+=1;pins_json.write_text(json.dumps(changed));assert verify(target)==1
        changed=json.loads(original);changed['packages'][1]['apMD5']='0'*32;pins_json.write_text(json.dumps(changed));assert verify(target)==0 and verify(stock_target,*STOCK)==1
        # --check catches a changed byte and a stale release file (also the old firmware-pins.json).
        assert quiet(*IN,'--check',str(out_dir))[0]==1;pins_json.write_bytes(original);assert quiet(*IN,'--check',str(out_dir))[0]==0
        changed=bytearray(out['FirmwarePins.h']);changed[-3]^=1;(out_dir/'FirmwarePins.h').write_bytes(changed);assert quiet(*IN,'--check',str(out_dir))[0]==1
        assert quiet(*IN,'--write',str(out_dir))[0]==0 and quiet(*IN,'--check',str(out_dir))[0]==0
        for stale in ('firmware-pins-c40.json','firmware-pins.json'):
            (out_dir/stale).write_text('{}');assert quiet(*IN,'--check',str(out_dir))[0]==1,stale;(out_dir/stale).unlink()
        assert quiet(*IN,'--check',str(out_dir))[0]==0
        # A release ZIP whose bytes differ from its pin is refused before anything is read from it.
        for path,argv,other in ((stock_target,STOCK,()),(target,(),STOCK)):
            good=path.read_bytes();bad=bytearray(good);bad[100]^=1;path.write_bytes(bad)
            assert quiet(*IN,'--check',str(out_dir))[0]==1 and quiet(*IN,'--resolve','c41',*argv)[0]==1 and quiet(*IN,'--resolve','c41',*other)[0]==0
            path.write_bytes(good)
    print('PASS phone pins: tree checks on the first release label record ('+where+'), version strings, C41 (TMG27 on 1.0.7.22, 1037-full, the ZIP and BTH its build record names) and its policy, the BTH keyed by the label own record (TMG27 on a TMG28 tree, by a planted record and by the real fw/tmg27; another BTH, no bth block and another ZIP refused), its two packages (TMG27 default, STOCK-1.0.7.22 = the pinned stock ZIP, and equal to the stock ZIP file in every member and the manifest with that pin moved; the TMG ZIP under the STOCK label, the stock ZIP under a TMG label and unknown labels refused; --resolve/--verify --package), ZIP size/SHA-256/base/stock-member/tree checks, emulator-only refusals in every mode (base mode on a fixture build.py), the tag rule (a tagged label only with the ZIP its tag records, the tree label before its tag only with the ZIP the tree records, any other label not at all; the 17 ZIPs of the former list refused by it under TMG2 to TMG40; --resolve only with a tag; git errors are no missing tag; --tree on a build of the tree), candidates (built from the tree under its own untagged label only, left out of the committed pins, no stored or typed ZIP), the build codes (a listed label by its AP, another one by its tag and the newest phone release tag that has it), releases.json validation, one block per release with the single release chosen without a define and several releases needing one, --check catches changed and stale outputs')
if __name__=='__main__':main()
