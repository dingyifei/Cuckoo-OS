"""The phone release lines of tools/phone_pins.py (RELEASE_LINES, phone_stock): the 1.0.6.11 line (RayNeo AI 1.0.21)
keeps every rule it had, and the 1.0.7.22 line (RayNeo AI 1.0.37) allows two release shapes, on host 1037-full only.
C40's: RayNeo's own stock 1.0.7.22 ZIP, by the size and hash pinned in phone_pins.py, as the only package, for glasses on
1.0.6.11. C41's: a TMG build first, for glasses on 1.0.7.22 only (never 1.0.6.11, W4), and the same stock ZIP second, for
1.0.6.11 or 1.0.7.22. Since p723(22) (the owner's 2026-12-16 word) 1.0.7.22 is a phone release base in build.py
(phoneRelease true), so a TMG27 candidate tree may leave emuOnly and take the candidate name. A TMG build alone, the
stock package first, two of one kind and every other accepted version stay refused.
Needs $TURBO_INPUTS (the official stock 1.0.7.22 ZIP is read from there). Reads no TMG ZIP; writes only temp folders."""
from pathlib import Path
import contextlib,copy,hashlib,importlib.util,io,json,os,shutil,subprocess,tempfile,zipfile
FW=Path(__file__).resolve().parents[1]
OFFICIAL={'input':'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip','bytes':10720077,
          'sha256':'2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'}
STOCK611={'input':'tmg12-emu/stock/Strix-OS-1.0.6.11-members-canonical.zip','bytes':9447267,
          'sha256':'5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e'}
TMG24={'input':'tmg24/StrixOS-1.0.6.11-CuckooOS-TMG24-CANDIDATE-NOT-APPROVED.zip','bytes':9874298,
       'sha256':'0e179dc70aaeda2ecc2e56a74a0323f242008983c2c30b551a1dfae55fb71e84'}
TMG26={'input':'tmg26/StrixOS-1.0.7.22-CuckooOS-TMG26-CANDIDATE-NOT-APPROVED.zip','bytes':10500000,'sha256':'1'*64}
def load(path,name):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def refused_with(call,why,text):
    # text: one expected message, or a tuple of messages any of which is a valid refusal
    try:call()
    except (ValueError,AssertionError,KeyError,OSError) as error:
        if any(t in str(error) for t in (text if isinstance(text,tuple) else (text,))):return
        raise SystemExit('refused for the wrong reason: '+why+': '+str(error))
    raise SystemExit('accepted: '+why)
def package(label,zip_spec,accept):return {'label':label,'zip':dict(zip_spec),'acceptCurrent':list(accept)}
ONLY='the packages must be STOCK-1.0.7.22 alone, or a TMG build first and STOCK-1.0.7.22 second'
TMG_ONLY='a TMG package in a release of TMG + STOCK on stock 1.0.7.22 accepts glasses only on 1.0.7.22'
S7=lambda accept=('1.0.6.11',):package('STOCK-1.0.7.22',OFFICIAL,accept)
T26=lambda accept=('1.0.6.11',):package('TMG26',TMG26,accept)
T27=lambda accept=('1.0.7.22',):package('TMG27',dict(TMG26,input='tmg27/StrixOS-1.0.7.22-CuckooOS-TMG27-CANDIDATE-NOT-APPROVED.zip',sha256='5'*64),accept)
S6=lambda:package('STOCK-1.0.6.11',STOCK611,('1.0.5.12','1.0.6.11'))
T24=lambda:package('TMG24',TMG24,('1.0.5.12','1.0.6.11'))
def release(base,hosts,packages):return {'hosts':list(hosts),'stockBase':base,'packages':copy.deepcopy(packages)}
def write_releases(tmp,releases):
    p=Path(tmp)/'releases.json';p.write_text(json.dumps({'schema':1,'releases':releases}));return p
def main():
    if not os.environ.get('TURBO_INPUTS'):raise SystemExit('TURBO_INPUTS is not set: the official stock 1.0.7.22 ZIP is read from there')
    inputs=Path(os.environ['TURBO_INPUTS'])
    pp=load(FW/'tools/phone_pins.py','release_line_pins');build=pp.load_build()
    tree=json.loads((FW/'build-inputs.json').read_text())
    # The lines, written out by hand. The 1.0.6.11 line is the rule as it was: 1021-full only, a TMG build first, the
    # stock package second or none, any well-formed accepted version, and no stock pin of its own.
    assert pp.RELEASE_LINES=={
        '1.0.6.11':{'hosts':('1021-full',),'shapes':(('TMG',),('TMG','STOCK')),'accept':None,'stockPin':None,'phoneStock':False,
                    'rule':'the first package must be a TMG build and a second one must be STOCK-1.0.6.11'},
        '1.0.7.22':{'hosts':('1037-full',),'shapes':(('STOCK',),('TMG','STOCK')),
                    'accept':{('STOCK',):{'STOCK':('1.0.6.11',)},('TMG','STOCK'):{'TMG':('1.0.7.22',),'STOCK':('1.0.6.11','1.0.7.22')}},
                    'stockPin':{'bytes':OFFICIAL['bytes'],'sha256':OFFICIAL['sha256']},'phoneStock':True,
                    'rule':ONLY}},pp.RELEASE_LINES
    assert pp.RELEASE_BASES==('1.0.6.11','1.0.7.22') and pp.HOSTS==('1021-full','1037-full')
    # phone_stock is build.py's phoneRelease on every base but 1.0.7.22, whose release line opts in to its stock package
    # only. The rule is phone_pins.py's: build.py is hashed into the build identity compiled into the AP, so it carries
    # no c40 key (package_shape has no phoneStock). Since p723(22) phoneRelease is true on 1.0.7.22 too (the owner's
    # base word; it allows a candidate, no release). A base with no phone release whose line does not opt in has no
    # phone_stock (the 1.0.6.11 fixture).
    for base,want in (('1.0.5.5',(True,True)),('1.0.5.12',(True,True)),('1.0.6.11',(True,True)),('1.0.7.22',(True,True))):
        assert 'phoneStock' not in build.package_shape(base),base
        assert (pp.phone_release(build,base),pp.phone_stock(build,base))==want,base
    fixture=pp.load_build();fixture.STOCK_SHAPES['1.0.6.11']=dict(fixture.STOCK_SHAPES['1.0.6.11'],phoneRelease=False)
    assert (pp.phone_release(fixture,'1.0.6.11'),pp.phone_stock(fixture,'1.0.6.11'))==(False,False)
    for value in (1,'yes',None):
        bad=pp.load_build();bad.STOCK_SHAPES['1.0.7.22']=dict(bad.STOCK_SHAPES['1.0.7.22'],phoneRelease=value)
        refused_with(lambda:pp.phone_stock(bad,'1.0.7.22'),'build.py phoneRelease '+repr(value),'phoneRelease must be true or false')
        refused_with(lambda:pp.phone_release(bad,'1.0.7.22'),'build.py phoneRelease '+repr(value)+' (TMG)','phoneRelease must be true or false')
        with lines_patched(pp,'1.0.7.22',phoneStock=value):
            refused_with(lambda:pp.phone_stock(build,'1.0.7.22'),'line phoneStock '+repr(value),"phoneStock must be true or false")
    with lines_patched(pp,'1.0.7.22',drop='phoneStock'):
        refused_with(lambda:pp.phone_stock(build,'1.0.7.22'),'line without phoneStock',"phoneStock must be true or false")
    with lines_patched(pp,'1.0.7.22',stockPin=None):
        refused_with(lambda:pp.phone_stock(build,'1.0.7.22'),'phoneStock without stockPin','a release line with phoneStock needs stockPin')
    # A 1.0.7.22 tree may now be a candidate (p723(22)): not emuOnly, and the candidate ZIP name.
    assert build.emu_only({'stockBase':'1.0.7.22','emuOnly':False}) is False
    assert build.archive_name(base='1.0.7.22',emu_only=False).endswith('-CANDIDATE-NOT-APPROVED.zip')
    # The refusals of a base without a phone release, held on a fixture with 1.0.7.22 phoneRelease false.
    nophone=pp.load_build();nophone.STOCK_SHAPES['1.0.7.22']=dict(nophone.STOCK_SHAPES['1.0.7.22'],phoneRelease=False)
    refused_with(lambda:nophone.emu_only({'stockBase':'1.0.7.22'}),'a 1.0.7.22 tree that is not emuOnly, no phone base','emuOnly:')
    refused_with(lambda:nophone.emu_only({'stockBase':'1.0.7.22','emuOnly':False}),'emuOnly false on 1.0.7.22, no phone base','emuOnly:')
    refused_with(lambda:nophone.archive_name(base='1.0.7.22',emu_only=False),'the candidate name on 1.0.7.22, no phone base','emuOnly:')
    # The release file. Accepted: C40 (stock 1.0.7.22 alone), accepting 1.0.6.11 alone; C41 (a TMG build on 1.0.7.22 first,
    # stock second for 1.0.6.11 and 1.0.7.22, or one of them); and the 1.0.6.11 forms as before.
    good={'c40 stock alone':release('1.0.7.22',['1037-full'],[S7()]),
          'c41 TMG27 + stock':release('1.0.7.22',['1037-full'],[T27(),S7(['1.0.6.11','1.0.7.22'])]),
          'c41 stock for 1.0.6.11 only':release('1.0.7.22',['1037-full'],[T27(),S7(['1.0.6.11'])]),
          'c41 stock for the way back only':release('1.0.7.22',['1037-full'],[T27(),S7(['1.0.7.22'])]),
          'c37 TMG24 + stock':release('1.0.6.11',['1021-full'],[T24(),S6()]),
          'c37 TMG24 alone':release('1.0.6.11',['1021-full'],[T24()]),
          'c37 way-back shape':release('1.0.6.11',['1021-full'],[dict(T24(),acceptCurrent=['1.0.6.11','1.0.7.22'])])}
    both=release('1.0.7.22',['1037-full'],[T26(),S7()])   # RayNeo's package with a TMG build beside it, the TMG build for 1.0.6.11
    bad=[('1.0.7.22 TMG for 1.0.6.11 beside stock',both,TMG_ONLY),
         ('1.0.7.22 TMG for both versions',release('1.0.7.22',['1037-full'],[T27(['1.0.6.11','1.0.7.22']),S7()]),TMG_ONLY),
         ('1.0.7.22 TMG for 1.0.7.22 first but 1.0.6.11 too, reversed',release('1.0.7.22',['1037-full'],[T27(['1.0.7.22','1.0.6.11']),S7()]),TMG_ONLY),
         ('1.0.7.22 TMG for 1.0.5.12',release('1.0.7.22',['1037-full'],[T27(['1.0.5.12']),S7()]),TMG_ONLY),
         ('1.0.7.22 TMG + stock, stock for 1.0.5.12',release('1.0.7.22',['1037-full'],[T27(),S7(['1.0.5.12','1.0.6.11'])]),'a STOCK package in a release of TMG + STOCK on stock 1.0.7.22 accepts glasses only on 1.0.6.11 or 1.0.7.22'),
         ('1.0.7.22 TMG + stock, stock for 1.0.8.10',release('1.0.7.22',['1037-full'],[T27(),S7(['1.0.8.10'])]),'accepts glasses only on 1.0.6.11 or 1.0.7.22'),
         ('1.0.7.22 TMG + stock on 1021-full',release('1.0.7.22',['1021-full'],[T27(),S7()]),'hosts must be exactly ["1037-full"]'),
         ('1.0.7.22 TMG + stock on both hosts',release('1.0.7.22',['1037-full','1021-full'],[T27(),S7()]),'hosts must be exactly ["1037-full"]'),
         ('1.0.7.22 TMG + stock with an empty accept list',release('1.0.7.22',['1037-full'],[T27([]),S7()]),'acceptCurrent must list distinct versions'),
         ('1.0.6.11 stock alone',release('1.0.6.11',['1021-full'],[S6()]),'the first package must be a TMG build and a second one must be STOCK-1.0.6.11'),
         ('1.0.6.11 stock first',release('1.0.6.11',['1021-full'],[S6(),T24()]),'the first package must be a TMG build'),
         ('1.0.6.11 on 1037-full',release('1.0.6.11',['1037-full'],[T24(),S6()]),'hosts must be exactly ["1021-full"]'),
         ('1.0.6.11 on both hosts',release('1.0.6.11',['1021-full','1037-full'],[T24(),S6()]),'hosts must be exactly ["1021-full"]'),
         ('1.0.6.11 with STOCK-1.0.7.22',release('1.0.6.11',['1021-full'],[T24(),S7()]),"unknown package label 'STOCK-1.0.7.22'"),
         ('1.0.7.22 TMG alone',release('1.0.7.22',['1037-full'],[T26()]),ONLY),
         ('1.0.7.22 stock first',release('1.0.7.22',['1037-full'],[S7(),T26()]),ONLY),
         ('1.0.7.22 two stock packages',release('1.0.7.22',['1037-full'],[S7(),dict(S7(),zip=dict(TMG26))]),ONLY),
         ('1.0.7.22 two TMG packages',release('1.0.7.22',['1037-full'],[T26(),dict(T26(),label='TMG27',zip=dict(TMG26,sha256='2'*64))]),ONLY),
         ('1.0.7.22 three packages',release('1.0.7.22',['1037-full'],[T26(),S7(),dict(S7(),zip=dict(TMG26,sha256='3'*64))]),'packages must list'),
         ('1.0.7.22 no package',release('1.0.7.22',['1037-full'],[]),'packages must list'),
         ('1.0.7.22 with STOCK-1.0.6.11',release('1.0.7.22',['1037-full'],[S6()]),"unknown package label 'STOCK-1.0.6.11'"),
         ('1.0.7.22 TMG + STOCK-1.0.6.11',release('1.0.7.22',['1037-full'],[T26(),S6()]),"unknown package label 'STOCK-1.0.6.11'"),
         ('1.0.7.22 on 1021-full',release('1.0.7.22',['1021-full'],[S7()]),'hosts must be exactly ["1037-full"]'),
         ('1.0.7.22 on both hosts',release('1.0.7.22',['1037-full','1021-full'],[S7()]),'hosts must be exactly ["1037-full"]'),
         ('1.0.7.22 twice 1037-full',release('1.0.7.22',['1037-full','1037-full'],[S7()]),'hosts must be exactly ["1037-full"]'),
         ('1.0.7.22 on 1037',release('1.0.7.22',['1037'],[S7()]),'hosts must be exactly ["1037-full"]'),
         ('1.0.7.22 on an unknown host',release('1.0.7.22',['1041-full'],[S7()]),'hosts must be exactly ["1037-full"]'),
         ('1.0.7.22 with no hosts',release('1.0.7.22',[],[S7()]),'hosts must be exactly ["1037-full"]'),
         ('1.0.7.22 over itself too',release('1.0.7.22',['1037-full'],[S7(['1.0.6.11','1.0.7.22'])]),'accepts glasses only on 1.0.6.11'),
         ('1.0.7.22 over itself alone',release('1.0.7.22',['1037-full'],[S7(['1.0.7.22'])]),'accepts glasses only on 1.0.6.11'),
         ('1.0.7.22 accepting 1.0.5.12',release('1.0.7.22',['1037-full'],[S7(['1.0.5.12','1.0.6.11'])]),'accepts glasses only on 1.0.6.11'),
         ('1.0.7.22 TMG accepting 1.0.8.10',release('1.0.7.22',['1037-full'],[T26(['1.0.7.22','1.0.8.10']),S7()]),TMG_ONLY),
         ('1.0.7.22 accepting a malformed version',release('1.0.7.22',['1037-full'],[S7(['1.0.7'])]),'not a four-part Strix version'),
         ('1.0.7.22 one ZIP twice',release('1.0.7.22',['1037-full'],[dict(T27(),zip=dict(OFFICIAL)),S7()]),'two packages share one ZIP'),
         ('an unknown base 1.0.8.10',{'hosts':['1037-full'],'stockBase':'1.0.8.10','packages':[package('STOCK-1.0.8.10',TMG26,['1.0.7.22'])]},'built only on stock 1.0.6.11 or 1.0.7.22'),
         ('base 1.0.5.12',release('1.0.5.12',['1021-full'],[package('TMG11',TMG26,['1.0.5.12'])]),'built only on stock 1.0.6.11 or 1.0.7.22')]
    with tempfile.TemporaryDirectory(prefix='release-line-') as tmp:
        for why,rel in good.items():
            got=pp.load_releases(write_releases(tmp,{'c40':rel}))['c40']
            assert [p['kind'] for p in pp.packages(got)]==[pp.package_kind(p['label'],rel['stockBase']) for p in rel['packages']],why
        for why,rel,text in bad:refused_with(lambda:pp.load_releases(write_releases(tmp,{'c40':rel})),why,text)
        # Two releases of two lines in one file are valid input (each its own line's rules).
        assert list(pp.load_releases(write_releases(tmp,{'c37':good['c37 TMG24 + stock'],'c40':good['c40 stock alone']})))==['c37','c40']
    # Before any ZIP is read: the emulator-only refusals and the stock pin. A non-emuOnly tree on 1.0.6.11 (label TMG25)
    # and this tree, as build-inputs.json has it.
    tmg_tree={'stockBase':'1.0.6.11','archive':{'sha256':'0'*64}}
    pk=lambda rel,i=0:pp.packages(rel)[i]
    c40=pk(good['c40 stock alone']);tmg=pk(both)
    for t,label in ((tmg_tree,'TMG25'),(tree,None if build.emu_only(tree) else pp.release_label())):
        pp.refuse_emulator_only('c40',c40,build,t,label);pp.refuse_unpinned_stock('c40',c40)
    # On the phone base 1.0.7.22 a TMG build passes this check; the line's accepted versions refuse one for 1.0.6.11 (the CLI runs below).
    pp.refuse_emulator_only('c40',tmg,build,tmg_tree,'TMG25')
    refused_with(lambda:pp.refuse_emulator_only('c40',tmg,nophone,tmg_tree,'TMG25'),'a TMG build on 1.0.7.22, no phone base','stock 1.0.7.22 has no phone release (emulator only)')
    refused_with(lambda:pp.refuse_emulator_only('c40',dict(tmg,zip=dict(TMG26,input='p722/x-EMU-ONLY-NOT-FOR-DEVICE.zip')),fixture_phone(pp),tmg_tree,'TMG25'),'an -EMU-ONLY- name on 1.0.7.22 even with a phone base','-EMU-ONLY-')
    refused_with(lambda:pp.refuse_emulator_only('c40',dict(tmg,zip=dict(TMG26,sha256=tree['archive']['sha256'])),fixture_phone(pp),dict(tree,emuOnly=True),'TMG25'),'the emuOnly tree ZIP on 1.0.7.22','ZIP of an emuOnly tree')
    with lines_patched(pp,'1.0.7.22',phoneStock=False):
        refused_with(lambda:pp.refuse_emulator_only('c40',c40,nophone,tmg_tree,'TMG25'),'stock 1.0.7.22 without phoneStock, no phone base','stock 1.0.7.22 has no phone release')
    refused_with(lambda:pp.refuse_emulator_only('c37',pk(good['c37 TMG24 + stock'],1),fixture,tmg_tree,'TMG25'),'stock 1.0.6.11 on a no-phone fixture','stock 1.0.6.11 has no phone release')
    for key,value in (('sha256',STOCK611['sha256']),('bytes',OFFICIAL['bytes']+1)):
        refused_with(lambda:pp.refuse_unpinned_stock('c40',dict(c40,zip=dict(OFFICIAL,**{key:value}))),'STOCK-1.0.7.22 with another '+key,'is not the official stock 1.0.7.22 ZIP that phone_pins.py pins')
    # The 1.0.6.11 line has no stock pin: its stock package is checked against the stock ZIP file as before.
    assert pp.refuse_unpinned_stock('c37',dict(pk(good['c37 TMG24 + stock'],1),zip=dict(STOCK611,sha256='4'*64))) is None
    # The tree label is read for every package but a pinned-line STOCK package: on an emuOnly tree (EMU-ONLY label) a
    # 1.0.6.11 package, TMG or STOCK, is still refused before its ZIP is read, as before.
    assert pp.tree_label_for(c40) is None and pp.tree_label_for(tmg,'TMG25')=='TMG25'
    if build.emu_only(tree):
        for spec in pp.packages(good['c37 TMG24 + stock']):
            refused_with(lambda:pp.refuse_emulator_only('c37',spec,build),'a 1.0.6.11 '+spec['kind']+' package on an emuOnly tree','RELEASE must hold one label')
        refused_with(lambda:pp.refuse_emulator_only('c40',tmg,build),'a 1.0.7.22 TMG package on an emuOnly tree','RELEASE must hold one label')
    # The real official ZIP as C40's package: --resolve, release_pins, and the policy, written out by hand.
    path=pp.resolve(c40,inputs,'c40',build)
    assert path==inputs/OFFICIAL['input'] and hashlib.sha256(path.read_bytes()).hexdigest()==OFFICIAL['sha256']
    pins,members,policy=pp.release_pins('c40',c40,path,build)
    assert (pins['name'],pins['zipBytes'],pins['zipSHA256'],len(members))==('STOCK-1.0.7.22',10720077,OFFICIAL['sha256'],20)
    assert policy=={'release':'c40','stockBase':'1.0.7.22','hosts':['1037-full'],'otaVersion':'Strix OS 1.0.7.22','folder':'Strix_OS_1.0.7.22',
                    'feedVersionName':'0100070022','feedVersionCode':100070022,'acceptOsVersions':['Strix OS 1.0.6.11'],
                    'acceptQueryCodes':['01.00.06.0011']},policy
    with zipfile.ZipFile(path) as z:assert {n:[len(z.read(n)),hashlib.sha256(z.read(n)).hexdigest()] for n in z.namelist()}==members
    # The same bytes under a TMG label on 1.0.7.22 are refused: by the stock-AP check on the phone base, and (no phone base)
    # before it.
    # Either guard refuses stock bytes under a TMG label: the BTH-image check fires first when the fw/* tags are present.
    refused_with(lambda:pp.release_pins('c40',dict(tmg,zip=dict(OFFICIAL)),path,build,tmg_tree,'TMG25'),'the official ZIP under TMG26',('a TMG package must be a TMG build','is not the BTH image'))
    refused_with(lambda:pp.release_pins('c40',dict(tmg,zip=dict(OFFICIAL)),path,nophone,tmg_tree,'TMG25'),'the official ZIP under TMG26, no phone base','has no phone release')
    # A changed member under the STOCK label: refused by the stock pin before the ZIP is read, even with its own pin.
    with tempfile.TemporaryDirectory(prefix='release-line-zip-') as tmp:
        raw=bytearray(path.read_bytes());raw[len(raw)//2]^=1;changed=Path(tmp)/'changed.zip';changed.write_bytes(raw)
        spec=dict(c40,zip={'input':'x/changed.zip','bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()})
        refused_with(lambda:pp.release_pins('c40',spec,changed,build),'a changed official ZIP','is not the official stock 1.0.7.22 ZIP that phone_pins.py pins')
        refused_with(lambda:pp.resolve(spec,tmp,'c40',build),'a changed official ZIP (--resolve)','is not the official stock 1.0.7.22 ZIP that phone_pins.py pins')
    # Every mode of the tool on a releases file holding C40 and on one with a TMG build beside its package, in a copy of the inputs.
    with tempfile.TemporaryDirectory(prefix='release-line-main-') as tmp:
        tmp=Path(tmp);ins=tmp/'inputs';(ins/OFFICIAL['input']).parent.mkdir(parents=True);shutil.copyfile(path,ins/OFFICIAL['input'])
        rgood=tmp/'rgood';rgood.mkdir();fgood=write_releases(rgood,{'c40':good['c40 stock alone']})
        rboth=tmp/'rboth';rboth.mkdir();fboth=write_releases(rboth,{'c40':both})
        def run(*argv):
            out,err=io.StringIO(),io.StringIO()
            with contextlib.redirect_stdout(out),contextlib.redirect_stderr(err):code=pp.main(list(argv))
            return code,out.getvalue(),err.getvalue()
        assert run('--releases',str(fgood),'--inputs',str(ins),'--resolve','c40')==(0,str(ins/OFFICIAL['input'])+'\n','')
        assert run('--releases',str(fgood),'--inputs',str(ins),'--resolve','c40','--package','STOCK-1.0.7.22')[0]==0
        out=tmp/'out';code,_o,err=run('--releases',str(fgood),'--inputs',str(ins),'--write',str(out));assert code==0,err
        assert sorted(p.name for p in out.iterdir())==['FirmwarePins.h','firmware-pins-c40.json']
        assert run('--releases',str(fgood),'--inputs',str(ins),'--check',str(out))[0]==0
        assert run('--releases',str(fgood),'--verify','c40','--zip',str(path),'--dir',str(out))[0]==0
        written=json.loads((out/'firmware-pins-c40.json').read_text())
        assert [(e['name'],e['kind'],e['resource']) for e in written['packages']]==[('STOCK-1.0.7.22','STOCK','TurboStockFirmware.zip')]
        text=(out/'FirmwarePins.h').read_text()
        for line in ('#define TIO_FW_RELEASE @"c40"','#define TIO_FW_BASE @"1.0.7.22"','#define TIO_FW_OTA_VERSION @"Strix OS 1.0.7.22"',
                     '#define TIO_FW_OTA_FOLDER @"Strix_OS_1.0.7.22"','#define TIO_FW_FEED_VERSION_CODE 100070022',
                     '#define TIO_FW_DEFAULT_NAME @"STOCK-1.0.7.22"','#define TIO_FW_PACKAGE_COUNT 1u','#define TIO_RELEASE_C40 1'):
            assert text.count(line)==1,line
        r=subprocess.run(['xcrun','clang','-E','-P','-x','objective-c','-include',str(out/'FirmwarePins.h'),'-'],input='RELEASE_IS TIO_FW_RELEASE\n',capture_output=True,text=True)
        assert r.returncode==0 and 'RELEASE_IS @"c40"' in r.stdout,r.stderr
        # A changed byte in the stock ZIP copy is refused by every mode that reads it.
        raw=bytearray((ins/OFFICIAL['input']).read_bytes());raw[100]^=1;(ins/OFFICIAL['input']).write_bytes(raw)
        assert run('--releases',str(fgood),'--inputs',str(ins),'--resolve','c40')[0]==1 and run('--releases',str(fgood),'--inputs',str(ins),'--check',str(out))[0]==1
        # A TMG build for 1.0.6.11 beside the stock package: refused as soon as the release file is read, in every mode.
        for argv in (('--resolve','c40','--inputs',str(ins)),('--write',str(tmp/'outboth'),'--inputs',str(ins)),('--check',str(out),'--inputs',str(ins))):
            code,o,err=run('--releases',str(fboth),*argv)
            if code==0 or o or TMG_ONLY not in err:raise SystemExit('accepted a TMG build for 1.0.6.11 beside stock 1.0.7.22 with '+argv[0]+': '+err)
        assert not (tmp/'outboth').exists()
    print('PASS phone release lines: 1.0.6.11 line unchanged (1021-full, TMG first, stock second or none, no stock pin); '
          '1.0.7.22 line: STOCK-1.0.7.22 alone for 1.0.6.11 (C40), or a TMG build for 1.0.7.22 only first and STOCK-1.0.7.22 '
          'for 1.0.6.11 and/or 1.0.7.22 second (C41), 1037-full only, no other shape or version, '
          'stock package = the pinned official ZIP (by pin, before the ZIP is read); the line phoneStock (not build.py, a '
          'build-identity input) opens the stock package only, needs stockPin and true/false flags, '
          'a TMG build for 1.0.6.11 stays refused by the line (a 1.0.7.22 candidate tree is allowed since p723(22)); C40 resolves, pins, writes, checks and verifies '
          'from the real official ZIP; %d accepted and %d refused release shapes'%(len(good),len(bad)))
@contextlib.contextmanager
def lines_patched(pp,base,drop=None,**change):
    """phone_pins.py with one release line changed in memory for the block (the file is never written)."""
    old=pp.RELEASE_LINES[base];new=dict(old,**change)
    if drop:new.pop(drop)
    pp.RELEASE_LINES[base]=new
    try:yield
    finally:pp.RELEASE_LINES[base]=old
def fixture_phone(pp):
    """build.py with 1.0.7.22 marked as a phone release base: the fixture for the refusals that must hold even then."""
    module=pp.load_build();module.STOCK_SHAPES['1.0.7.22']=dict(module.STOCK_SHAPES['1.0.7.22'],phoneRelease=True)
    return module
if __name__=='__main__':main()
