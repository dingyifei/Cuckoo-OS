"""The phone pin generator (tools/phone_pins.py): version strings, release validation, the stock-base and tree checks,
the two packages of a 1.0.6.11 release (a TMG build first, the base's stock package second) and their label checks, the
emulator-only and superseded-ZIP refusals, rendering, and --check catching a changed or stale output.
Usage: phone_pins_test.py ZIP [ZIP ...] (release ZIPs in any order; a release ZIP not given is read from $TURBO_INPUTS
at its releases.json path). The tree checks read the build record of the first release's TMG label (tree_record), or a
planted copy: fw/<label>'s build-inputs.json when the label is tagged, the live tree's when it is RELEASE's label (a
release in progress, before its tag: today C39's TMG26). Its ZIP must be given or found at its releases.json path.
$TURBO_INPUTS must be set: the stock 1.0.6.11 ZIP and the released TMG25 ZIP (C38's) are read from there."""
from pathlib import Path
import contextlib,copy,hashlib,importlib.util,io,json,os,shutil,subprocess,sys,tempfile,zipfile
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
# Each planted emulator-only condition, refused by every mode of a throwaway copy of the tool (emuOnly tree, label in
# its own RELEASE, releases.json and the release ZIP copied under its own inputs). --resolve must refuse it on its own,
# with no path printed; --write must leave no output folder.
EMU_PLANTS={
    'a release carrying the emuOnly tree label':('label',"label of an emuOnly tree"),
    'a release that is the emuOnly tree build record':('record',"ZIP of an emuOnly tree"),
    'a release ZIP with the -EMU-ONLY- name':('name',"an -EMU-ONLY- ZIP cannot be a phone release"),
    'a release on a stock base with no phone release':('base',"has no phone release"),
    # An older emulator-only ZIP after the tree is repinned: plain name, another label, not the tree record, listed
    # under the phone base 1.0.6.11. Only its own bytes give it away: another base's package shape (the stock
    # 1.0.5.12 ZIP itself), or another base's cores in the 1.0.6.11 shape (the C39 ZIP with the stock 1.0.5.12 cores).
    'an older emulator-only ZIP with the 1.0.5.12 shape':('shape',"the ZIP is not a build on stock 1.0.6.11"),
    'an older emulator-only ZIP with 1.0.5.12 cores':('cores',"the ZIP is not a build on stock 1.0.6.11"),
}
NO_PHONE_FROM="'container': 'canonical-members', 'phoneRelease': True,"
def no_phone_build_source():
    """build.py with stock 1.0.6.11 marked as a base with no phone release: the fixture for the emulator-only base mode,
    which the real tree no longer uses (1.0.6.11 became a phone release base with the TMG12 release build)."""
    text=(FW/'build.py').read_text()
    if text.count(NO_PHONE_FROM)!=1:raise SystemExit('build.py: the 1.0.6.11 shape line for the no-phone fixture is not found exactly once')
    return text.replace(NO_PHONE_FROM,NO_PHONE_FROM.replace('True','False'))
def no_phone_build(tmp):
    (Path(tmp)/'build.py').write_text(no_phone_build_source());module=load(Path(tmp)/'build.py','phone_pins_no_phone_build')
    assert not module.package_shape('1.0.6.11')['phoneRelease'];return module
def emu_stand_in(plant,release_zip,build):
    """The bytes of an emulator-only stand-in: the stock 1.0.5.12 ZIP itself, or the release ZIP with AP, APC1 and BTH
    replaced by the stock 1.0.5.12 cores."""
    stock=build.stock_zip_path('1.0.5.12').read_bytes()
    if plant=='shape':return stock
    with zipfile.ZipFile(io.BytesIO(stock)) as old:cores={n:old.read(n) for n in CORES}
    return rewrite_zip(Path(release_zip).read_bytes(),cores)
def emu_planted(tool,why,releases_file,zips,name,plant=None,tree_inputs=None):
    with tempfile.TemporaryDirectory(prefix='phone-pins-plant-') as tmp:
        tmp=Path(tmp);fw=tmp/'fw';(fw/'tools').mkdir(parents=True)
        shutil.copy(tool,fw/'tools/phone_pins.py')
        if plant=='base':(fw/'build.py').write_text(no_phone_build_source())
        else:shutil.copy(FW/'build.py',fw/'build.py')
        # The copy's tree is emuOnly, with its own label and a build record that is no release's ZIP (the real record
        # is C39's ZIP), except where a plant makes the release that record or that label.
        tree=copy.deepcopy(tree_inputs);tree['emuOnly']=True;tree['archive']={**tree['archive'],'sha256':'0'*64}
        (fw/'RELEASE').write_text('TMG99\n')
        # The copy's release keeps its first (TMG) package only; the plants change that package.
        data=json.loads(Path(releases_file).read_text());rel=data['releases'][name];rel['packages']=rel['packages'][:1];spec=rel['packages'][0]
        source=zips[spec['zip']['sha256']]
        if plant=='label':spec['label']='TMG99'
        if plant=='record':tree['archive']={**tree['archive'],'sha256':spec['zip']['sha256'],'bytes':spec['zip']['bytes']}
        if plant=='name':spec['zip']['input']='tmg99/StrixOS-1.0.6.11-CuckooOS-TMG99-EMU-ONLY-NOT-FOR-DEVICE.zip'
        inputs=tmp/'inputs'
        if plant in ('shape','cores'):
            raw=emu_stand_in(plant,source,load(FW/'build.py','phone_pins_plant_build_'+plant))   # the real tree's stock ZIP paths
            spec['label']='TMG98';spec['zip']={'input':'tmg98/StrixOS-1.0.6.11-CuckooOS-TMG98-CANDIDATE-NOT-APPROVED.zip',
                'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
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
def main():
    if not os.environ.get('TURBO_INPUTS'):raise SystemExit('TURBO_INPUTS is not set: the stock 1.0.6.11 ZIP is read from there')
    pp=load(FW/'tools/phone_pins.py','phone_pins_under_test')
    zips={hashlib.sha256(Path(p).read_bytes()).hexdigest():Path(p) for p in sys.argv[1:]}
    releases=pp.load_releases(ED/'releases.json')
    for release in releases.values():
        for spec in pp.packages(release):
            if spec['zip']['sha256'] not in zips:
                p=Path(os.environ['TURBO_INPUTS'])/spec['zip']['input']
                if p.is_file() and hashlib.sha256(p.read_bytes()).hexdigest()==spec['zip']['sha256']:zips[spec['zip']['sha256']]=p
    def zip_of(spec):return zips[spec['zip']['sha256']]
    # The tree the checks below read: the build record of the first release's TMG label (today TMG26's, the tree
    # C39's TMG26 package was built from). See tree_record.
    tree_inputs,tree_label,where=tree_record(pp,releases);T=(tree_inputs,tree_label)
    tree_zip=zips.get(tree_inputs['archive']['sha256'])
    if tree_zip is None:raise SystemExit('give the ZIP '+where+' records ('+tree_label+') as an argument, or put it at its releases.json path')
    build=pp.load_build()
    stock1611=build.stock_zip_path('1.0.6.11');stock10512=build.stock_zip_path('1.0.5.12');stock1055=build.stock_zip_path('1.0.5.5')
    # The three releases, written out by hand. C40 on stock 1.0.7.22 for the 1.0.37 full host, with one package, RayNeo's own
    # ZIP; C41 on the same base and host, TMG27 first (for glasses on 1.0.7.22 only) and the same ZIP second (their rule has a test
    # of its own, phone_release_line_test.py).
    assert list(releases)==['c39','c40','c41'],list(releases)
    assert [(p['firmware'],p['kind'],p['stockBase'],p['hosts'],p['acceptCurrent'],p['zip']) for p in pp.packages(releases['c41'])]==[
        ('TMG27','TMG','1.0.7.22',['1037-full'],['1.0.7.22'],
         {'input':'tmg27/StrixOS-1.0.7.22-CuckooOS-TMG27-CANDIDATE-NOT-APPROVED.zip','bytes':11104081,'sha256':'2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602'}),
        ('STOCK-1.0.7.22','STOCK','1.0.7.22',['1037-full'],['1.0.6.11','1.0.7.22'],
         {'input':'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip','bytes':10720077,'sha256':'2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'})]
    stock40=pp.package_spec(releases['c40']);stock40_zip=zip_of(stock40)
    tmg41=pp.package_spec(releases['c41']);tmg41_zip=zip_of(tmg41)
    assert [(p['firmware'],p['kind'],p['stockBase'],p['hosts'],p['acceptCurrent'],p['zip']) for p in pp.packages(releases['c40'])]==[('STOCK-1.0.7.22','STOCK','1.0.7.22',['1037-full'],['1.0.6.11'],
        {'input':'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip','bytes':10720077,'sha256':'2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'})]
    # C39 on stock 1.0.6.11 for the 1.0.21 full host, with two packages: TMG26
    # (the tree's own ZIP, the default) and stock 1.0.6.11 (the canonical stock ZIP, the same file build.py names).
    release21=releases['c39'];c39=pp.package_spec(release21);stock21=pp.package_spec(release21,'STOCK-1.0.6.11');c21_zip=zip_of(c39)
    assert [p['label'] for p in release21['packages']]==['TMG26','STOCK-1.0.6.11'] and [p['kind'] for p in pp.packages(release21)]==['TMG','STOCK']
    assert (c39['firmware'],c39['stockBase'],release21['hosts'],c39['acceptCurrent'])==('TMG26','1.0.6.11',['1021-full'],['1.0.5.12','1.0.6.11'])
    assert (c39['zip']['bytes'],c39['zip']['sha256'])==(10333562,'ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650')
    assert (stock21['stockBase'],stock21['acceptCurrent'])==('1.0.6.11',['1.0.5.12','1.0.6.11'])
    assert (stock21['zip']['bytes'],stock21['zip']['sha256'])==(9447267,'5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e')
    stock21_zip=zip_of(stock21);assert stock21_zip.read_bytes()==stock1611.read_bytes()
    # C39's TMG26 package is the ZIP TMG26's build record names, with the Bluetooth image it pins (written out by hand).
    assert c21_zip==tree_zip and (c39['zip']['bytes'],c39['zip']['sha256'])==(tree_inputs['archive']['bytes'],tree_inputs['archive']['sha256'])
    assert tree_inputs['stockBase']=='1.0.6.11' and tree_inputs['bth']['BTHSHA256']=='8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd'
    with zipfile.ZipFile(c21_zip) as z:assert hashlib.sha256(z.read('nuttx_bth.bin')).hexdigest()==tree_inputs['bth']['BTHSHA256']
    # Version strings, written out by hand.
    assert pp.query_code('1.0.5.12')=='01.00.05.0012' and pp.query_code('1.0.5.5')=='01.00.05.0005' and pp.query_code('1.0.6.11')=='01.00.06.0011'
    assert pp.feed_version_name('1.0.6.11')=='0100060011' and pp.feed_version_name('1.0.5.12')=='0100050012'
    assert pp.os_version('1.0.6.11')=='Strix OS 1.0.6.11'
    for bad in ('1.0.5','1.0.5.12.1','v1.0.5.5','1.0.5.x','',None):refused(lambda:pp.version_parts(bad),'version '+repr(bad))
    # C39's own ZIP passes and yields this policy, with 17 member pins (16 payloads and the manifest) and 16 manifest rows.
    pins,members,policy=pp.release_pins('c39',c39,c21_zip,build,*T)
    assert (pins['name'],policy['release'],policy['stockBase'],policy['otaVersion'],policy['folder'],policy['feedVersionName'],policy['feedVersionCode'])==('TMG26','c39','1.0.6.11','Strix OS 1.0.6.11','Strix_OS_1.0.6.11','0100060011',100060011)
    assert policy['acceptOsVersions']==['Strix OS 1.0.5.12','Strix OS 1.0.6.11'] and policy['acceptQueryCodes']==['01.00.05.0012','01.00.06.0011']
    assert len(members)==17 and 'OtaFileInfo.json' in members and 'nuttx_ota.bin' in members and 'amap_rtos_sdk' in members and 'rives.bin' not in members
    with zipfile.ZipFile(c21_zip) as z:assert len(json.loads(z.read('OtaFileInfo.json')))==16 and len(z.namelist())==17
    assert members['nuttx_ap.bin']==[pins['apBytes'],pins['apSHA256']]==[tree_inputs['APBytes'],tree_inputs['APSHA256']]
    # The ZIP must be the pinned one: another file, a wrong size or a wrong SHA-256 is refused, in release_pins and in resolve.
    refused_with(lambda:pp.release_pins('c39',c39,stock1611,build,*T),'c39 with the stock 1.0.6.11 ZIP','ZIP does not match releases.json')
    for key,value in (('bytes',c39['zip']['bytes']+1),('sha256','0'*64)):
        wrong=copy.deepcopy(c39);wrong['zip'][key]=value
        refused_with(lambda:pp.release_pins('c39',wrong,c21_zip,build,*T),'c39 with a wrong '+key,'ZIP does not match releases.json')
        with tempfile.TemporaryDirectory(prefix='phone-pins-pin-') as tmp:
            target=Path(tmp)/c39['zip']['input'];target.parent.mkdir(parents=True);shutil.copyfile(c21_zip,target)
            refused_with(lambda:pp.resolve(wrong,tmp,'c39',build,*T),'c39 with a wrong '+key+' (--resolve)','release ZIP does not match its pin')
    # Another stock base: the ZIP's own shape and cores are 1.0.6.11, so its bytes refuse it.
    for base in ('1.0.5.12','1.0.5.5'):
        wrong=copy.deepcopy(c39);wrong['stockBase']=base
        refused_with(lambda:pp.release_pins('c39',wrong,c21_zip,build,*T),'c39 on stock '+base,'not a build on stock '+base)
    # The tree's label must be carried by the tree's own ZIP.
    tree={'archive':{'sha256':'0'*64},'stockBase':c39['stockBase'],'bth':tree_inputs['bth']}   # the real BTH pin, so the ZIP check is what refuses
    refused_with(lambda:pp.release_pins('c39',c39,c21_zip,build,tree,c39['firmware']),'c39 named as the tree release with another ZIP','is the tree label but this is not the ZIP')
    # The stock package passes and yields the stock pins: every member, the AP and the manifest included, is the stock
    # 1.0.6.11 ZIP's; same policy as the TMG package (both accept 1.0.5.12 and 1.0.6.11, both target 1.0.6.11).
    spins,smembers,spolicy=pp.release_pins('c39',stock21,stock21_zip,build,*T)
    with zipfile.ZipFile(stock1611) as z:stock_rows=z.read('OtaFileInfo.json');stock_ap=z.read('nuttx_ap.bin')
    assert spins['name']=='STOCK-1.0.6.11' and (spins['zipBytes'],spins['zipSHA256'])==(9447267,stock21['zip']['sha256'])
    assert spins['apSHA256']==hashlib.sha256(stock_ap).hexdigest()!=pins['apSHA256'] and spins['manifestSHA256']==hashlib.sha256(stock_rows).hexdigest()
    assert spolicy==policy and len(smembers)==17 and {n for n in members if n not in ('nuttx_ap.bin','nuttx_bth.bin','OtaFileInfo.json')}=={n for n in smembers if smembers[n]==members[n]}
    # Package labels: a TMG build is TMGn and the stock package is STOCK-<base>; any other label is refused.
    assert pp.package_kind('TMG12','1.0.6.11')=='TMG' and pp.package_kind('STOCK-1.0.6.11','1.0.6.11')=='STOCK'
    for label in ('STOCK-1.0.5.12','stock-1.0.6.11','STOCK','STOCK-','TMG','tmg12','TMG12a','RELEASE','',None,12):
        refused_with(lambda:pp.package_kind(label,'1.0.6.11'),'package label '+repr(label),'unknown package label')
        refused_with(lambda:pp.release_pins('c39',{**stock21,'firmware':label},stock21_zip,build,*T),'a package labelled '+repr(label),'unknown package label')
    # The stock package is the stock ZIP and nothing else: one changed member, a changed AP, or a reformatted manifest
    # (same payloads, rows rewritten) under the STOCK label is refused, each by the stock comparison (pins rewritten to match).
    with zipfile.ZipFile(stock21_zip) as z:simages=bytearray(z.read('images.bin'))
    with zipfile.ZipFile(c21_zip) as z:c21_ap=z.read('nuttx_ap.bin')
    simages[len(simages)//2]^=1
    for what,raw,text in (('a changed images.bin',rewrite_zip(stock21_zip.read_bytes(),{'images.bin':bytes(simages)}),'images.bin is not the stock 1.0.6.11 member'),
                          ('the TMG12 AP',rewrite_zip(stock21_zip.read_bytes(),{'nuttx_ap.bin':c21_ap}),'nuttx_ap.bin is not the stock 1.0.6.11 member'),
                          ('a rewritten manifest',rewrite_zip(stock21_zip.read_bytes(),{}),'OtaFileInfo.json is not the stock 1.0.6.11 manifest')):
        with tempfile.TemporaryDirectory(prefix='phone-pins-stock-') as tmp:
            path=Path(tmp)/'stock.zip';path.write_bytes(raw)
            changed={**stock21,'zip':{'input':'stock/x.zip','bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}}
            refused_with(lambda:pp.release_pins('c39',changed,path,build,*T),'a STOCK package with '+what,text)
    # The TMG ZIP under the STOCK label, and the stock ZIP under a TMG label, are refused.
    refused_with(lambda:pp.release_pins('c39',{**stock21,'zip':c39['zip']},c21_zip,build,*T),'the TMG26 ZIP under STOCK-1.0.6.11','nuttx_ap.bin is not the stock 1.0.6.11 member')
    refused_with(lambda:pp.release_pins('c39',{**c39,'firmware':'TMG98','zip':stock21['zip']},stock21_zip,build,*T),'the stock ZIP under a TMG label','carries the stock 1.0.6.11 AP')
    # Under the tree's own label the stock ZIP is refused first for its Bluetooth core (not the BTH image the tree pins);
    # the tree's ZIP with only its AP put back to stock reaches the stock-AP refusal.
    refused_with(lambda:pp.release_pins('c39',{**c39,'zip':stock21['zip']},stock21_zip,build,*T),'the stock ZIP under TMG26','nuttx_bth.bin is not the BTH image build-inputs.json pins')
    with zipfile.ZipFile(stock21_zip) as z:stock_ap=z.read('nuttx_ap.bin')
    with tempfile.TemporaryDirectory(prefix='phone-pins-stock-ap-') as tmp:
        raw=rewrite_zip(c21_zip.read_bytes(),{'nuttx_ap.bin':stock_ap});path=Path(tmp)/'tmg-stock-ap.zip';path.write_bytes(raw)
        refused_with(lambda:pp.release_pins('c39',{**c39,'zip':{'input':'x/tmg-stock-ap.zip','bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}},path,build,*T),'the TMG26 ZIP with the stock AP','carries the stock 1.0.6.11 AP')
    # Every member but AP must be the stock 1.0.6.11 member: one changed byte in images.bin (manifest rewritten to match,
    # so only the stock comparison can refuse it), under another label so the tree check does not decide it.
    with zipfile.ZipFile(c21_zip) as z:images=bytearray(z.read('images.bin'))
    images[len(images)//2]^=1
    with tempfile.TemporaryDirectory(prefix='phone-pins-member-') as tmp:
        raw=rewrite_zip(c21_zip.read_bytes(),{'images.bin':bytes(images)});path=Path(tmp)/'member.zip';path.write_bytes(raw)
        changed=copy.deepcopy(c39);changed['firmware']='TMG98';changed['zip']={'input':'tmg98/x.zip','bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
        refused_with(lambda:pp.release_pins('c39',changed,path,build,*T),'a non-stock images.bin','images.bin is not the stock 1.0.6.11 member')
    # An emulator-only build is never a phone release. Each probe is refused with its own message, and the same inputs
    # without the emuOnly condition are accepted (the ZIP and label probes use c39, the real release).
    # C39's ZIP also changes the Bluetooth core, which only a label whose own record pins that image may carry; the probes
    # under other labels use an AP-only copy of it (its nuttx_bth.bin put back to stock), labelled TMG98 (no tag), a valid
    # TMG build under a label with no record.
    with zipfile.ZipFile(stock21_zip) as z:stock_bth=z.read('nuttx_bth.bin')
    ap_dir=tempfile.TemporaryDirectory(prefix='phone-pins-ap-only-');ap_raw=rewrite_zip(c21_zip.read_bytes(),{'nuttx_bth.bin':stock_bth})
    ap_zip=Path(ap_dir.name)/'ap-only.zip';ap_zip.write_bytes(ap_raw)
    ap_only={**c39,'firmware':'TMG98','zip':{'input':'x/ap-only.zip','bytes':len(ap_raw),'sha256':hashlib.sha256(ap_raw).hexdigest()}}
    real_tree={'archive':{'sha256':'0'*64},'stockBase':c39['stockBase']}
    pp.release_pins('c39',ap_only,ap_zip,build,real_tree,'TMG99')
    # The Bluetooth core is keyed by the package label's own build record, never by what RELEASE names (tools/phone_pins.py
    # label_record). On a later tree (planted: label TMG27, its own pins, its own BTH, no release), C39's TMG26 package
    # passes with the same pins: its nuttx_bth.bin is the image its tag's record pins and its ZIP is the one that record
    # names. fw/tmg26 does not exist before the release, so its record is planted here (tagged: TMG26's own record); the
    # real tag lookup with git is checked below on the released TMG25.
    tagged=lambda label:copy.deepcopy(tree_inputs) if label=='TMG26' else None
    later={**copy.deepcopy(tree_inputs),'archive':{'bytes':1,'sha256':'2'*64,'md5':'0'*32}}
    later['bth']={**later['bth'],'BTHSHA256':'3'*64}
    assert pp.release_pins('c39',c39,c21_zip,build,later,'TMG27',tagged)==(pins,members,policy)
    # TMG25, released with C38 (fw/tmg25, written out by hand): its package passes through the real tag, read with git, on
    # this tree and on the later one; C39's ZIP under the label TMG25 is not the ZIP that tag records.
    tmg25={'firmware':'TMG25','stockBase':'1.0.6.11','hosts':['1021-full'],'acceptCurrent':['1.0.5.12','1.0.6.11'],'kind':'TMG','zip':{
        'input':'tmg25/StrixOS-1.0.6.11-CuckooOS-TMG25-CANDIDATE-NOT-APPROVED.zip','bytes':9878997,
        'sha256':'aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7'}}
    tmg25_zip=Path(os.environ['TURBO_INPUTS'])/tmg25['zip']['input']
    for tree in (T,(later,'TMG27')):
        tmg25_pins,_members,_policy=pp.release_pins('c38',tmg25,tmg25_zip,build,*tree)
        assert (tmg25_pins['name'],tmg25_pins['zipSHA256'])==('TMG25',tmg25['zip']['sha256'])
        refused_with(lambda:pp.release_pins('c39',{**c39,'firmware':'TMG25'},c21_zip,build,*tree),'the TMG26 ZIP under TMG25','TMG25 is released as fw/tmg25 but this is not the ZIP that tag records')
    # A patched BTH that is not the image its label's record pins is refused: on the later tree (its tag record's pin) and under
    # the tree's own label (the tree's pin); so is the stock BTH under TMG26, whose record pins a patched one.
    with zipfile.ZipFile(c21_zip) as z:other_bth=bytearray(z.read('nuttx_bth.bin'))
    other_bth[len(other_bth)//2]^=1;other_raw=rewrite_zip(c21_zip.read_bytes(),{'nuttx_bth.bin':bytes(other_bth)})
    other_zip=Path(ap_dir.name)/'other-bth.zip';other_zip.write_bytes(other_raw)
    other={**c39,'zip':{'input':'x/other-bth.zip','bytes':len(other_raw),'sha256':hashlib.sha256(other_raw).hexdigest()}}
    refused_with(lambda:pp.release_pins('c39',other,other_zip,build,later,'TMG27',tagged),'a BTH fw/tmg26 does not pin, on a TMG27 tree',"nuttx_bth.bin is not the BTH image fw/tmg26's build-inputs.json pins")
    refused_with(lambda:pp.release_pins('c39',other,other_zip,build,*T),'a BTH the tree does not pin, under the tree label','nuttx_bth.bin is not the BTH image build-inputs.json pins')
    refused_with(lambda:pp.release_pins('c39',{**ap_only,'firmware':'TMG26'},ap_zip,build,later,'TMG27',tagged),'the stock BTH under TMG26, on a TMG27 tree',"nuttx_bth.bin is not the BTH image fw/tmg26's build-inputs.json pins")
    for what,raw_zip,spec in (('a BTH fw/tmg25 does not pin',other_zip,other),('the stock BTH',ap_zip,ap_only)):
        refused_with(lambda:pp.release_pins('c39',{**spec,'firmware':'TMG25'},raw_zip,build,later,'TMG27'),what+' under TMG25, by the real tag',"nuttx_bth.bin is not the BTH image fw/tmg25's build-inputs.json pins")
    # The pin is the record's own: a record (planted in place of the tag) that pins this other BTH and records its ZIP
    # lets it pass; the same ZIP with no record, or a record with no bth block, must carry the stock BTH (fail closed).
    planted={**copy.deepcopy(tree_inputs),'archive':{'bytes':len(other_raw),'sha256':other['zip']['sha256']}}
    planted['bth']={**planted['bth'],'BTHSHA256':hashlib.sha256(bytes(other_bth)).hexdigest()}
    pp.release_pins('c39',other,other_zip,build,later,'TMG27',lambda label:planted if label=='TMG26' else None)
    no_bth={k:v for k,v in planted.items() if k!='bth'}
    refused_with(lambda:pp.release_pins('c39',c39,c21_zip,build,later,'TMG27',lambda label:None),'the tree BTH with no release tag for its label','nuttx_bth.bin is not the stock 1.0.6.11 member (no BTH image is pinned for TMG26: no release tag fw/tmg26)')
    refused_with(lambda:pp.release_pins('c39',other,other_zip,build,later,'TMG27',lambda label:no_bth),'a patched BTH whose tag has no bth block',"fw/tmg26's build-inputs.json has no bth block")
    # A package under a released label is the ZIP its tag records, on the tag's base: another archive or base is refused.
    for key,value in (('archive',{'bytes':1,'sha256':'4'*64}),('stockBase','1.0.5.12')):
        moved={**copy.deepcopy(tree_inputs),key:value}
        refused_with(lambda:pp.release_pins('c39',c39,c21_zip,build,later,'TMG27',lambda label:moved),'c39 with a tag record of another '+key,'TMG26 is released as fw/tmg26 but this is not the ZIP that tag records')
    # Labels map to tags exactly; a label with no tag has no record.
    assert pp.tag_name('TMG25')=='fw/tmg25' and pp.tag_name('TMG9')=='fw/tmg9'
    for label in ('tmg25','TMG25a','STOCK-1.0.6.11','fw/tmg25','',None):refused_with(lambda:pp.tag_name(label),'tag of '+repr(label),'not a TMG label')
    assert pp.tag_record('TMG240') is None and pp.tag_record('TMG024') is None
    with tempfile.TemporaryDirectory(prefix='phone-pins-no-phone-') as tmp:
        refused_with(lambda:pp.release_pins('c39',c39,c21_zip,no_phone_build(tmp),*T),'a stock base with no phone release','has no phone release')
    # A ZIP of another base listed under 1.0.6.11 is refused by its own bytes: the stock 1.0.5.12 package.
    old_shape=copy.deepcopy(c39);old_shape['firmware']='TMG98';raw=stock10512.read_bytes()
    old_shape['zip']={'input':'tmg98/x.zip','bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
    refused_with(lambda:pp.release_pins('c39',old_shape,stock10512,build,*T),'a 1.0.5.12 ZIP listed under 1.0.6.11','not a build on stock 1.0.6.11')
    # An emulator image says so in its own bytes: refused with a release name, a free label and no record that marks it. The notice is put into
    # the AP's last zero bytes before its 8-byte trailer, so that everything else about this build still passes.
    with zipfile.ZipFile(ap_zip) as z:marked=bytearray(z.read('nuttx_ap.bin'))
    notice=build.EMU_NOTICE.encode();at=len(marked)-8-len(notice);marked[at:at+len(notice)]=notice
    raw=rewrite_zip(ap_raw,{'nuttx_ap.bin':bytes(marked)});emu_image=Path(ap_dir.name)/'emu-image.zip';emu_image.write_bytes(raw)
    named={**ap_only,'zip':{'input':'x/emu-image.zip','bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}}
    refused_with(lambda:pp.release_pins('c39',named,emu_image,build,real_tree,'TMG99'),'an emulator image under a release name','holds an emulator-only image')
    refused_with(lambda:pp.resolve({**named,'zip':{**named['zip'],'input':'emu-image.zip'}},ap_dir.name,'c39',build,real_tree,'TMG99'),'the same through resolve','holds an emulator-only image')
    # The notice of the check is the one the module carries.
    board=(FW/'src/board-emu-v2/board.c').read_text();assert board.count('tb_notice[]="TurboIO " TIO_RELEASE_LABEL')==1 and build.EMU_NOTICE+'";' in board
    emu_tree={'archive':{'sha256':ap_only['zip']['sha256']},'stockBase':c39['stockBase'],'emuOnly':True}
    refused_with(lambda:pp.release_pins('c39',ap_only,ap_zip,build,{**emu_tree,'archive':{'sha256':'0'*64}},ap_only['firmware']),'the label of an emuOnly tree','label of an emuOnly tree')
    refused_with(lambda:pp.release_pins('c39',ap_only,ap_zip,build,emu_tree,'TMG99'),'the ZIP of an emuOnly tree','ZIP of an emuOnly tree')
    refused_with(lambda:pp.release_pins('c39',c39,c21_zip,build,{**tree_inputs,'emuOnly':True},tree_label),'c39 under an emuOnly tree','label of an emuOnly tree')
    emu_name=copy.deepcopy(c39);emu_name['zip']['input']='tmg12/StrixOS-1.0.6.11-TurboIO-TMG12-EMU-ONLY-NOT-FOR-DEVICE.zip'
    refused_with(lambda:pp.release_pins('c39',emu_name,c21_zip,build,*T),'an -EMU-ONLY- input name','-EMU-ONLY-')
    refused_with(lambda:pp.pins_for(stock1055,'TMG9','1.0.6.11'),'a 1.0.5.5 ZIP read with the 1.0.6.11 package shape','payload manifest rows')
    # Same row count, one payload renamed (in the ZIP and its manifest): only the payload-name check can refuse it.
    with tempfile.TemporaryDirectory(prefix='phone-pins-names-') as tmp:
        renamed=Path(tmp)/'renamed.zip';renamed.write_bytes(rewrite_zip(c21_zip.read_bytes(),{},{'amap_rtos_sdk':'amap_rtos_sdx'}))
        refused_with(lambda:pp.pins_for(renamed,'TMG12','1.0.6.11'),'a ZIP with a renamed payload, same row count','payload names are not the stock')
    # --tree-release on an emuOnly tree: refused before any release lookup (a throwaway copy of the tool and build.py
    # whose build-inputs.json says emuOnly; the releases file it is given does not exist, so a lookup would fail differently).
    with tempfile.TemporaryDirectory(prefix='phone-pins-emu-') as tmp:
        tmp=Path(tmp);(tmp/'tools').mkdir()
        shutil.copy(FW/'tools/phone_pins.py',tmp/'tools');shutil.copy(FW/'build.py',tmp)
        (tmp/'build-inputs.json').write_text(json.dumps({**tree_inputs,'emuOnly':True}))
        copy_pp=load(tmp/'tools/phone_pins.py','phone_pins_emu_copy');err=io.StringIO()
        with contextlib.redirect_stderr(err):code=copy_pp.main(['--tree-release','--releases',str(tmp/'missing.json')])
        assert code==1 and '--tree-release: emuOnly tree has no phone release' in err.getvalue(),err.getvalue()
    # --tree-release on a planted copy (the tool, build.py, TMG26's record and a RELEASE): it names C39 for the label
    # TMG26, and on a later label (TMG27, same record) no release carries the tree build.
    for label,want in (('TMG26','c39\n'),('TMG27',None)):
        with tempfile.TemporaryDirectory(prefix='phone-pins-tree-') as tmp:
            tmp=Path(tmp);(tmp/'tools').mkdir()
            shutil.copy(FW/'tools/phone_pins.py',tmp/'tools');shutil.copy(FW/'build.py',tmp)
            (tmp/'build-inputs.json').write_text(json.dumps(tree_inputs));(tmp/'RELEASE').write_text(label+'\n')
            copy_pp=load(tmp/'tools/phone_pins.py','phone_pins_tree_'+label);out,err=io.StringIO(),io.StringIO()
            with contextlib.redirect_stdout(out),contextlib.redirect_stderr(err):code=copy_pp.main(['--tree-release','--releases',str(ED/'releases.json')])
            if want:assert (code,out.getvalue())==(0,want),(code,out.getvalue(),err.getvalue())
            else:assert code==1 and not out.getvalue() and 'no release carries the tree build '+label in err.getvalue(),err.getvalue()
    # Every mode refuses each emulator-only condition on its own, --resolve included; the unplanted copy resolves c39.
    emu_planted(FW/'tools/phone_pins.py',None,ED/'releases.json',zips,'c39',None,tree_inputs)
    for why,(plant,_text) in EMU_PLANTS.items():emu_planted(FW/'tools/phone_pins.py',why,ED/'releases.json',zips,'c39',plant,tree_inputs)
    # The superseded TMG12 emulator-only candidates 1 to 3, the first TMG17 and TMG18 ZIPs, TMG21, the first TMG22 ZIP and
    # the two earlier TMG23 candidates (written out by hand): valid 1.0.6.11 builds, so neither the base nor their bytes refuse them under another
    # label. Each is refused by its pin before its ZIP is read (the path given does not exist), in release_pins and in
    # --resolve; C39 itself resolves.
    superseded=('eacb5dcabc513570978edc31a47d3304b2bc361036d5b171e15bd4c3c281e9b5',
                'a8b9de49f2d5dc45311c5b19d61f96d9cc1acb2ed81ab55fb14534c0b68ad849',
                '007f1dd77b5b93eba3451e4df2ca6ba18264cee1444d9b97b40355b60f103325',
                'dbe8cfbb7e8733ffea62f144211bd3a0ac0716f61d6f94c7c31414760d1b7b87',
                'ba0c69eb5267338f32cd28cd863bbb3cf748e9f537e88acff8a9fe4ffa446894',
                'bdcdd08a74a514eeb85546e9ea60a2b1ed5e6fe2a5806ddbb4eca2b665d3fb30',
                '60df61ffceab2e8d5a3cd95290515623b50de38f45b0120d3deca9d554eb638c',
                '9a9b84231ca7dff7aa96b50754ff60de2f9f5b02efe04056e9bb56726377c838',
                'fc7f0cc055b2a3cda4b49e47b39c2aab766c4983ae5233ead4cdfa5e8ed6b34d',
                'e44840f288cefc5382983b16cab13d81f176748fca288aee86bdef9a6155c9ee',
                'b0071bf0248d6462f68362b2e80ca93ec22076060bbb3585b6af7c4f3b6f1a32',
                'ce9e71298a3e06d106b8a084eb1708417304b0c0fcda7a961cc00e654954f86f',
                'a732bd350901b47f0fb2234a682f26a3c47ac907daf9d81bacdd9a6c5506cead',
                '3dbd916ac07cf191b8d42ffa94e19f7f14f8c57b7809a1e710360e9b7a12bbc0',
                '0e179dc70aaeda2ecc2e56a74a0323f242008983c2c30b551a1dfae55fb71e84',
                '8c49ecc70ccce0263abb3b5af6a29cf45e7adb3a55269d48e2d31e829f4d4084',
                'f9219f538d6e0754dffa5ea17fae72b0f5ad66fc1585b0494afdc1b0e74a0aaa')
    assert set(superseded)==set(pp.SUPERSEDED_ZIPS)
    for sha in superseded:
        old=copy.deepcopy(c39);old['firmware']='TMG22';old['zip']={'input':'tmg22/StrixOS-1.0.6.11-TurboIO-TMG22-CANDIDATE-NOT-APPROVED.zip','bytes':9549068,'sha256':sha}
        with tempfile.TemporaryDirectory(prefix='phone-pins-old-candidate-') as tmp:
            refused_with(lambda:pp.release_pins('c39',old,Path(tmp)/'missing.zip',build,*T),'superseded candidate '+sha[:8],'this ZIP is superseded')
            refused_with(lambda:pp.resolve(old,tmp,'c39',build,*T),'superseded candidate '+sha[:8]+' (--resolve)','this ZIP is superseded')
    assert tree_inputs['archive']['sha256'] not in pp.SUPERSEDED_ZIPS
    # The TMG26 ZIP, which C39 carries, is not refused.
    assert 'ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650' not in pp.SUPERSEDED_ZIPS
    # TMG25, released with C38 (fw/tmg25, app/c38) and the way back from C39 + TMG26, is not superseded; nor is TMG24,
    # released with C37 (fw/tmg24, app/c37).
    assert 'aadba8709f8ebb0a9650196a9e195c8e40533ce1b5275b108fca283d9b27cdd7' not in pp.SUPERSEDED_ZIPS
    assert '60e9205f03e95b2bcd2c0cb2d21a85a5b9c3560577e5a79823d0d8c0bff16e9e' not in pp.SUPERSEDED_ZIPS
    with tempfile.TemporaryDirectory(prefix='phone-pins-resolve-') as tmp:
        target=Path(tmp)/c39['zip']['input'];target.parent.mkdir(parents=True);shutil.copyfile(c21_zip,target)
        assert pp.resolve(c39,tmp,'c39',build,*T)==target
    # releases.json validation.
    data=json.loads((ED/'releases.json').read_text())
    def bad_releases(mutate,why):
        d=copy.deepcopy(data);mutate(d)
        with tempfile.NamedTemporaryFile('w',suffix='.json',delete=False) as f:json.dump(d,f)
        try:refused(lambda:pp.load_releases(f.name),why)
        finally:Path(f.name).unlink()
    for i in (0,1):
        bad_releases(lambda d:d['releases']['c39']['packages'][i]['zip'].update(input='/abs/zip'),'absolute ZIP path')
        bad_releases(lambda d:d['releases']['c39']['packages'][i]['zip'].update(input='../zip'),'parent ZIP path')
        bad_releases(lambda d:d['releases']['c39']['packages'][i]['zip'].update(sha256='X'*64),'malformed SHA-256')
    # The packages: one TMG build first, then at most the base's stock package; labels as above; distinct ZIPs; the
    # single-package keys of the old schema are refused.
    P=lambda d:d['releases']['c39']['packages']
    bad_releases(lambda d:P(d).reverse(),'stock package first')
    bad_releases(lambda d:P(d).pop(0),'stock package only')
    bad_releases(lambda d:P(d).clear(),'no package')
    bad_releases(lambda d:P(d).append(copy.deepcopy(P(d)[1])),'three packages')
    bad_releases(lambda d:P(d).__setitem__(1,{**copy.deepcopy(P(d)[0]),'label':'TMG26'}),'two TMG packages')
    bad_releases(lambda d:P(d)[1].update(label='STOCK-1.0.5.12'),'a stock package of another base')
    bad_releases(lambda d:P(d)[1].update(label='RECOVERY'),'an unknown label')
    bad_releases(lambda d:P(d)[1].update(zip=copy.deepcopy(P(d)[0]['zip'])),'two packages with one ZIP')
    bad_releases(lambda d:d['releases']['c39'].update(packages=P(d)[0]),'packages not a list')
    for old,value in (('firmware','TMG12'),('zip',{'input':'x.zip','bytes':1,'sha256':'0'*64}),('acceptCurrent',['1.0.5.12'])):
        bad_releases(lambda d:d['releases']['c39'].update({old:value}),'the old top-level '+old)
    # One package (TMG only) is still valid input.
    one=copy.deepcopy(data);one['releases']['c39']['packages']=one['releases']['c39']['packages'][:1]
    with tempfile.NamedTemporaryFile('w',suffix='.json',delete=False) as f:json.dump(one,f)
    try:assert [p['firmware'] for p in pp.packages(pp.load_releases(f.name)['c39'])]==['TMG26']
    finally:Path(f.name).unlink()
    # The only host a 1.0.6.11 release may list is the 1.0.21 full host; 1.0.7.22 is in phone_release_line_test.py.
    for hosts in (['107'],['1011-full'],['107','1011-full'],['1021'],['1021-full','1011-full'],['1021-full','1021-full'],['1031-full'],['1037-full'],['1021-full','1037-full'],[],'1021-full'):
        bad_releases(lambda d:d['releases']['c39'].update(hosts=hosts),'hosts '+repr(hosts))
    # Packages of 1.0.6.11 fit no other stock base, 1.0.7.22 included.
    for base in ('1.0.5.12','1.0.5.5','1.0.6.12','1.0.7.22'):bad_releases(lambda d:d['releases']['c39'].update(stockBase=base),'stock base '+base)
    for i in (0,1):
        bad_releases(lambda d:P(d)[i].update(acceptCurrent=['1.0.5.12','1.0.5.12']),'duplicate accepted version')
        bad_releases(lambda d:P(d)[i].update(acceptCurrent=[]),'no accepted version')
        bad_releases(lambda d:P(d)[i].update(acceptCurrent=['1.0.6']),'malformed accepted version')
    bad_releases(lambda d:P(d)[0].update(label='tmg12'),'malformed firmware label')
    bad_releases(lambda d:d.update(releases={}),'no release')
    bad_releases(lambda d:d.update(schema=2),'another schema')
    for name in ('default','C39','c','c23a','r22'):
        bad_releases(lambda d:d['releases'].update({name:d['releases']['c39']}),'release name '+name)
    # Two releases are valid input (each cN on 1.0.6.11 for 1021-full).
    two=copy.deepcopy(data);two['releases']={'c39':copy.deepcopy(data['releases']['c39']),'c40':copy.deepcopy(data['releases']['c39'])}
    with tempfile.NamedTemporaryFile('w',suffix='.json',delete=False) as f:json.dump(two,f)
    try:assert list(pp.load_releases(f.name))==['c39','c40']
    finally:Path(f.name).unlink()
    # Rendering. One release: one block, selected with no define (the header defines TIO_RELEASE_C39 itself). Its JSON is
    # the default package's pins plus the policy at the top level, as before, and "packages" with both entries; there is
    # no firmware-pins.json.
    computed={'c39':[(pins,members,policy),(spins,smembers,spolicy)]}
    out=pp.render({'c39':release21},computed);header=out['FirmwarePins.h']
    written=json.loads(out['firmware-pins-c39.json'])
    assert set(out)=={'FirmwarePins.h','firmware-pins-c39.json'} and {k:v for k,v in written.items() if k!='packages'}=={**pins,**policy}
    assert [e['name'] for e in written['packages']]==['TMG26','STOCK-1.0.6.11'] and [e['resource'] for e in written['packages']]==['TurboWeReadCandidate.zip','TurboStockFirmware.zip']
    assert written['packages'][0]=={**pins,'kind':'TMG','resource':'TurboWeReadCandidate.zip','otaVersion':policy['otaVersion'],'acceptOsVersions':policy['acceptOsVersions'],'acceptQueryCodes':policy['acceptQueryCodes']}
    assert written['packages'][1]=={**spins,'kind':'STOCK','resource':'TurboStockFirmware.zip','otaVersion':spolicy['otaVersion'],'acceptOsVersions':spolicy['acceptOsVersions'],'acceptQueryCodes':spolicy['acceptQueryCodes']}
    text=header.decode()
    assert text.count('#define TIO_FW_DEFAULT_ZIP_SHA256 @"'+pins['zipSHA256']+'"')==1 and '#define TIO_FW_ZIP_SHA256 ' not in text and '#define TIO_RELEASE_C39 1' in text and '#error' not in text
    assert '#if defined(TIO_RELEASE_C39)' in text and '#define TIO_FW_RELEASE @"c39"' in text and '#define TIO_FW_PACKAGE_COUNT 2u' in text
    assert '#define TIO_FW_OTA_VERSION @"Strix OS 1.0.6.11"' in text and '#define TIO_FW_OTA_FOLDER @"Strix_OS_1.0.6.11"' in text and '#define TIO_FW_DEFAULT_NAME @"TMG26"' in text
    assert '#define TIO_FW_RELEASE_MARKER "ota release=c39; firmware=TMG26; zip='+pins['zipSHA256']+'; accepts Strix OS 1.0.5.12, Strix OS 1.0.6.11; target Strix OS 1.0.6.11; package=STOCK-1.0.6.11; zip='+spins['zipSHA256']+'; accepts Strix OS 1.0.5.12, Strix OS 1.0.6.11; target Strix OS 1.0.6.11"' in text
    # The hosts are releases.json's, in the header and in the JSON: flash authorization reads them (c40(4i)).
    assert '#define TIO_FW_HOSTS @[@"1021-full"]\n' in text and text.count('TIO_FW_HOSTS')==1 and written['hosts']==releases['c39']['hosts']==['1021-full']
    other_host=pp.release_pins('c39',{**c39,'hosts':['1037-full']},c21_zip,build,*T)[2]
    assert other_host=={**policy,'hosts':['1037-full']} and b'#define TIO_FW_HOSTS @[@"1037-full"]\n' in pp.render({'c39':release21},{'c39':[(pins,members,other_host)]})['FirmwarePins.h']
    package_line=[line for line in text.splitlines() if line.startswith('#define TIO_FW_PACKAGES ')]
    assert len(package_line)==1 and package_line[0].count('@"memberPins":@{')==2 and package_line[0].index('@"name":@"TMG26"')<package_line[0].index('@"name":@"STOCK-1.0.6.11"')
    for entry_members in (members,smembers):
        for name,(size,digest) in entry_members.items():assert '@"%s":@[@%d,@"%s"]'%(name,size,digest) in package_line[0],name
    assert preprocess(header,[])[:2]==(0,'RELEASE_IS @"c39"') and preprocess(header,['-DTIO_RELEASE_C39=1'])[:2]==(0,'RELEASE_IS @"c39"')
    # Two releases: one block each in order, no define is a compile error, and so are two defines.
    two_releases={'c39':c39,'c40':{**copy.deepcopy(c39),'builds':'fixture'}}
    out2=pp.render(two_releases,{'c39':[(pins,members,{**policy,'release':'c39'})],'c40':[(pins,members,{**policy,'release':'c40'})]})
    text2=out2['FirmwarePins.h'].decode()
    assert set(out2)=={'FirmwarePins.h','firmware-pins-c39.json','firmware-pins-c40.json'}
    assert '#define TIO_RELEASE_' not in text2 and '#error "more than one TIO_RELEASE_<NAME> defined"' in text2 and '#error "several releases: define one TIO_RELEASE_<NAME>"' in text2
    assert text2.index('#if defined(TIO_RELEASE_C39)')<text2.index('#elif defined(TIO_RELEASE_C40)')
    assert preprocess(out2['FirmwarePins.h'],['-DTIO_RELEASE_C40=1'])[:2]==(0,'RELEASE_IS @"c40"')
    for defines,why in (([],'several releases'),(['-DTIO_RELEASE_C39=1','-DTIO_RELEASE_C40=1'],'more than one')):
        code,_line,err=preprocess(out2['FirmwarePins.h'],defines)
        if code==0 or why not in err:raise SystemExit('two releases with '+repr(defines)+' did not fail with '+why+': '+err)
    # --write, --resolve and --verify in a copy of the inputs; unknown release names and package labels are refused.
    with tempfile.TemporaryDirectory(prefix='phone-pins-c39-') as tmp:
        tmp=Path(tmp);inputs=tmp/'inputs'
        target=inputs/c39['zip']['input'];target.parent.mkdir(parents=True);shutil.copyfile(c21_zip,target)
        stock_target=inputs/stock21['zip']['input'];stock_target.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(stock21_zip,stock_target)
        target40=inputs/stock40['zip']['input'];target40.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(stock40_zip,target40)
        target41=inputs/tmg41['zip']['input'];target41.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(tmg41_zip,target41)
        out_dir=tmp/'out'
        # --resolve prints the first package's path, and --package names the other one.
        for argv,want in ((['--resolve','c39'],target),(['--resolve','c39','--package','STOCK-1.0.6.11'],stock_target),(['--resolve','c39','--package','TMG26'],target),(['--resolve','c40'],target40),(['--resolve','c40','--package','STOCK-1.0.7.22'],target40)):
            printed=io.StringIO()
            with contextlib.redirect_stdout(printed),contextlib.redirect_stderr(io.StringIO()):assert pp.main(['--inputs',str(inputs),*argv])==0,argv
            assert printed.getvalue()==str(want)+'\n',(argv,printed.getvalue())
        with contextlib.redirect_stdout(io.StringIO()),contextlib.redirect_stderr(io.StringIO()):
            assert pp.main(['--inputs',str(inputs),'--write',str(out_dir)])==0
            assert pp.main(['--verify','c39','--zip',str(target),'--dir',str(out_dir)])==0
            assert pp.main(['--verify','c39','--package','STOCK-1.0.6.11','--zip',str(stock_target),'--dir',str(out_dir)])==0
            assert pp.main(['--verify','c40','--zip',str(target40),'--dir',str(out_dir)])==0
            # C41: TMG27 as its first package and RayNeo's ZIP as its second; neither in the other's place.
            assert pp.main(['--verify','c41','--zip',str(target41),'--dir',str(out_dir)])==0
            assert pp.main(['--verify','c41','--package','STOCK-1.0.7.22','--zip',str(target40),'--dir',str(out_dir)])==0
            assert pp.main(['--verify','c41','--zip',str(target40),'--dir',str(out_dir)])==1 and pp.main(['--verify','c41','--package','STOCK-1.0.7.22','--zip',str(target41),'--dir',str(out_dir)])==1
            for other in (target,stock_target):assert pp.main(['--verify','c40','--zip',str(other),'--dir',str(out_dir)])==1,other
            for label in ('TMG26','STOCK-1.0.6.11'):assert pp.main(['--inputs',str(inputs),'--resolve','c40','--package',label])==1,label
            # Each ZIP only as its own package; an unknown label, or --package without --resolve/--verify, is refused.
            assert pp.main(['--verify','c39','--zip',str(stock_target),'--dir',str(out_dir)])==1
            assert pp.main(['--verify','c39','--package','STOCK-1.0.6.11','--zip',str(target),'--dir',str(out_dir)])==1
            for label in ('STOCK-1.0.5.12','TMG11','stock',''):
                assert pp.main(['--inputs',str(inputs),'--resolve','c39','--package',label])==1,label
                assert pp.main(['--verify','c39','--package',label,'--zip',str(stock_target),'--dir',str(out_dir)])==1,label
            assert pp.main(['--inputs',str(inputs),'--package','STOCK-1.0.6.11','--write',str(tmp/'nowhere')])==1 and not (tmp/'nowhere').exists()
            for name in ('c99','c20','c32','c33','c34','c37','c38','default','C39',''):
                assert pp.main(['--inputs',str(inputs),'--resolve',name])==1,name
                assert pp.main(['--verify',name,'--zip',str(target),'--dir',str(out_dir)])==1,name
            # --verify of a changed JSON is refused: a top-level value, or the stock package's entry.
            original=(out_dir/'firmware-pins-c39.json').read_text()
            changed=json.loads(original);changed['feedVersionCode']+=1
            (out_dir/'firmware-pins-c39.json').write_text(json.dumps(changed))
            assert pp.main(['--verify','c39','--zip',str(target),'--dir',str(out_dir)])==1
            changed=json.loads(original);changed['packages'][1]['apMD5']='0'*32
            (out_dir/'firmware-pins-c39.json').write_text(json.dumps(changed))
            assert pp.main(['--verify','c39','--zip',str(target),'--dir',str(out_dir)])==0
            assert pp.main(['--verify','c39','--package','STOCK-1.0.6.11','--zip',str(stock_target),'--dir',str(out_dir)])==1
        assert sorted(p.name for p in out_dir.iterdir())==['FirmwarePins.h','firmware-pins-c39.json','firmware-pins-c40.json','firmware-pins-c41.json']
    # --check: the committed files match; a changed byte or a stale release file (also the old firmware-pins.json) is caught.
    with tempfile.TemporaryDirectory(prefix='phone-pins-') as tmp:
        tmp=Path(tmp);inputs=tmp/'inputs'
        target=inputs/c39['zip']['input'];target.parent.mkdir(parents=True);shutil.copyfile(c21_zip,target)
        stock_target=inputs/stock21['zip']['input'];stock_target.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(stock21_zip,stock_target)
        target40=inputs/stock40['zip']['input'];target40.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(stock40_zip,target40)
        target41=inputs/tmg41['zip']['input'];target41.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(tmg41_zip,target41)
        with contextlib.redirect_stdout(io.StringIO()),contextlib.redirect_stderr(io.StringIO()):
            assert pp.main(['--inputs',str(inputs),'--check',str(ED)])==0
            work=tmp/'out';assert pp.main(['--inputs',str(inputs),'--write',str(work)])==0
            assert sorted(p.name for p in work.iterdir())==['FirmwarePins.h','firmware-pins-c39.json','firmware-pins-c40.json','firmware-pins-c41.json']
            for made in work.iterdir():assert made.read_bytes()==(ED/made.name).read_bytes(),made.name
            # C39's own file and its block of the header are what C39 alone gives.
            assert (ED/'firmware-pins-c39.json').read_bytes()==out['firmware-pins-c39.json']
            alone=header.decode().split('#if defined(TIO_RELEASE_C39)\n',1)[1].split('#endif',1)[0];both=(ED/'FirmwarePins.h').read_text()
            assert alone.startswith('#define TIO_FW_RELEASE @"c39"') and alone==both.split('#if defined(TIO_RELEASE_C39)\n',1)[1].split('#elif defined(TIO_RELEASE_C40)\n',1)[0]
            changed=bytearray((work/'FirmwarePins.h').read_bytes());changed[-3]^=1;(work/'FirmwarePins.h').write_bytes(changed)
            assert pp.main(['--inputs',str(inputs),'--check',str(work)])==1
            assert pp.main(['--inputs',str(inputs),'--write',str(work)])==0 and pp.main(['--inputs',str(inputs),'--check',str(work)])==0
            for stale in ('firmware-pins-c99.json','firmware-pins.json'):
                (work/stale).write_text('{}');assert pp.main(['--inputs',str(inputs),'--check',str(work)])==1,stale;(work/stale).unlink()
            assert pp.main(['--inputs',str(inputs),'--check',str(work)])==0
            # A release ZIP whose bytes differ from its pin is refused before anything is read from it.
            sraw=stock_target.read_bytes();bad=bytearray(sraw);bad[100]^=1;stock_target.write_bytes(bad)
            assert pp.main(['--inputs',str(inputs),'--check',str(ED)])==1 and pp.main(['--inputs',str(inputs),'--resolve','c39','--package','STOCK-1.0.6.11'])==1
            assert pp.main(['--inputs',str(inputs),'--resolve','c39'])==0
            stock_target.write_bytes(sraw)
            raw=bytearray(target.read_bytes());raw[100]^=1;target.write_bytes(raw)
            assert pp.main(['--inputs',str(inputs),'--check',str(ED)])==1 and pp.main(['--inputs',str(inputs),'--resolve','c39'])==1
    print('PASS phone pins: tree checks on the first release label record ('+where+'), version strings, C39 (TMG26 on 1.0.6.11, 1021-full, the ZIP and BTH its build record names) and its policy, the BTH keyed by the label own record (TMG26 and the released fw/tmg25 on a TMG27 tree; another BTH, no tag, no bth block and another tag ZIP refused), its two packages (TMG26 default, STOCK-1.0.6.11 equal to the stock ZIP in every member and the manifest; a changed stock member, AP or manifest, the TMG ZIP under the STOCK label, the stock ZIP under a TMG label and unknown labels refused; --resolve/--verify --package), ZIP size/SHA-256/base/stock-member/tree checks, emulator-only refusals in every mode (base mode on a fixture build.py), superseded candidates refused by pin, releases.json validation (cN names, 1021-full only, 1.0.6.11 only), one block per release with the single release chosen without a define and several releases needing one, --check catches changed and stale outputs')
if __name__=='__main__':main()
