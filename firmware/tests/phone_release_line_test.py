"""The phone release line of tools/phone_pins.py (RELEASE_LINES): which releases may exist. On stock 1.0.7.22 (RayNeo AI 1.0.37)
a release is for host 1037-full only and lists two packages: a TMG build first, for glasses on 1.0.7.22 only, never on 1.0.6.11,
and RayNeo's own stock 1.0.7.22 ZIP second, by the size and hash pinned in phone_pins.py, for glasses on 1.0.6.11 or 1.0.7.22.
Every other stock base, host, shape, label and accepted version is refused, 1.0.6.11 and a stock package alone included.
Needs $TURBO_INPUTS (the official stock 1.0.7.22 ZIP is read from there). Reads no TMG ZIP; writes only temp folders."""
from pathlib import Path
import contextlib,copy,hashlib,importlib.util,io,json,os,tempfile,zipfile
FW=Path(__file__).resolve().parents[1]
OFFICIAL={'input':'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip','bytes':10720077,
          'sha256':'2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b'}
STOCK611={'input':'tmg12-emu/stock/Strix-OS-1.0.6.11-members-canonical.zip','bytes':9447267,
          'sha256':'5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e'}
def tmg_zip(n):return {'input':'tmg%d/StrixOS-1.0.7.22-CuckooOS-TMG%d-CANDIDATE-NOT-APPROVED.zip'%(n,n),'bytes':10500000,'sha256':'%064x'%n}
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
SHAPE='the packages must be a TMG build first and STOCK-1.0.7.22 second'
TMG_ONLY='a TMG package on stock 1.0.7.22 accepts glasses only on 1.0.7.22'
STOCK_ONLY='a STOCK package on stock 1.0.7.22 accepts glasses only on 1.0.6.11 or 1.0.7.22'
HOST='hosts must be exactly ["1037-full"]'
BASE='a phone release is built only on stock 1.0.7.22'
S=lambda accept=('1.0.6.11','1.0.7.22'):package('STOCK-1.0.7.22',OFFICIAL,accept)
T=lambda accept=('1.0.7.22',),n=30:package('TMG%d'%n,tmg_zip(n),accept)
N=lambda label='1.0.7.22.1',accept=('1.0.7.22',):package(label,tmg_zip(30),accept)   # a release named after a stock base
def release(packages,hosts=('1037-full',),base='1.0.7.22'):return {'hosts':list(hosts),'stockBase':base,'packages':copy.deepcopy(packages)}
def write_releases(tmp,releases):
    p=Path(tmp)/'releases.json';p.write_text(json.dumps({'schema':1,'releases':releases}));return p
def main():
    if not os.environ.get('TURBO_INPUTS'):raise SystemExit('TURBO_INPUTS is not set: the official stock 1.0.7.22 ZIP is read from there')
    inputs=Path(os.environ['TURBO_INPUTS'])
    pp=load(FW/'tools/phone_pins.py','release_line_pins');build=pp.load_build()
    # The line, written out by hand.
    assert pp.RELEASE_LINES=={
        '1.0.7.22':{'hosts':('1037-full',),'shape':('TMG','STOCK'),'accept':{'TMG':('1.0.7.22',),'STOCK':('1.0.6.11','1.0.7.22')},
                    'stockPin':{'bytes':OFFICIAL['bytes'],'sha256':OFFICIAL['sha256']},'rule':SHAPE}},pp.RELEASE_LINES
    # A phone release needs build.py's phoneRelease for its base, and only true or false is read.
    assert pp.phone_release(build,'1.0.7.22') is True
    def with_phone(value):
        module=pp.load_build();module.STOCK_SHAPES['1.0.7.22']=dict(module.STOCK_SHAPES['1.0.7.22'],phoneRelease=value);return module
    for value in (1,'yes',None):refused_with(lambda:pp.phone_release(with_phone(value),'1.0.7.22'),'build.py phoneRelease '+repr(value),'phoneRelease must be true or false')
    # A tree on such a base may be a candidate; on a base without it a tree must set emuOnly and has no candidate name.
    assert build.emu_only({'stockBase':'1.0.7.22','emuOnly':False}) is False
    assert build.archive_name(base='1.0.7.22',emu_only=False).endswith('-CANDIDATE-NOT-APPROVED.zip')
    nophone=with_phone(False)
    refused_with(lambda:nophone.emu_only({'stockBase':'1.0.7.22'}),'a tree that is not emuOnly, no phone base','emuOnly:')
    refused_with(lambda:nophone.emu_only({'stockBase':'1.0.7.22','emuOnly':False}),'emuOnly false, no phone base','emuOnly:')
    refused_with(lambda:nophone.archive_name(base='1.0.7.22',emu_only=False),'the candidate name, no phone base','emuOnly:')
    # The release file.
    good={'TMG + stock':release([T(),S()]),
          'stock for the step to 1.0.7.22 only':release([T(),S(['1.0.6.11'])]),
          'stock for the way back only':release([T(),S(['1.0.7.22'])]),
          '1.0.7.22.1 + stock':release([N(),S()])}
    old=[package('TMG26',tmg_zip(26),['1.0.6.11']),package('STOCK-1.0.6.11',STOCK611,['1.0.6.11'])]
    bad=[('a TMG build for 1.0.6.11',release([T(['1.0.6.11']),S()]),TMG_ONLY),
         ('a TMG build for both versions',release([T(['1.0.6.11','1.0.7.22']),S()]),TMG_ONLY),
         ('a TMG build for both versions, reversed',release([T(['1.0.7.22','1.0.6.11']),S()]),TMG_ONLY),
         ('a TMG build for 1.0.5.12',release([T(['1.0.5.12']),S()]),TMG_ONLY),
         ('a TMG build for 1.0.8.10 too',release([T(['1.0.7.22','1.0.8.10']),S()]),TMG_ONLY),
         ('stock for 1.0.5.12 too',release([T(),S(['1.0.5.12','1.0.6.11'])]),STOCK_ONLY),
         ('stock for 1.0.8.10',release([T(),S(['1.0.8.10'])]),STOCK_ONLY),
         ('an empty accept list',release([T([]),S()]),'acceptCurrent must list distinct versions'),
         ('a malformed version',release([T(),S(['1.0.7'])]),'not a four-part Strix version'),
         ('a TMG build alone',release([T()]),SHAPE),
         ('stock alone',release([S()]),SHAPE),
         ('stock alone, for 1.0.6.11 only',release([S(['1.0.6.11'])]),SHAPE),
         ('stock first',release([S(),T()]),SHAPE),
         ('two stock packages',release([S(),dict(S(),zip=tmg_zip(31))]),SHAPE),
         ('two TMG packages',release([T(),T(n=31)]),SHAPE),
         ('three packages',release([T(),S(),dict(S(),zip=tmg_zip(31))]),SHAPE),
         ('no package',release([]),SHAPE),
         ('STOCK-1.0.6.11 second',release([T(),old[1]]),"unknown package label 'STOCK-1.0.6.11'"),
         ('a release named after another stock base',release([N('1.0.6.11.1'),S()]),"unknown package label '1.0.6.11.1'"),
         ("RayNeo's version as our label",release([N('1.0.7.22'),S()]),"unknown package label '1.0.7.22'"),
         ('1.0.7.22.1 for 1.0.6.11',release([N(accept=['1.0.6.11']),S()]),TMG_ONLY),
         ('two builds of ours',release([T(),N()]),SHAPE),
         ('glasses on a release label',release([N(accept=['1.0.7.22.1']),S()]),'not a four-part Strix version'),
         ('stock for a release label',release([T(),S(['1.0.7.22','1.0.7.22.1'])]),'not a four-part Strix version'),
         ('a release label as the stock base',release([N(),S()],base='1.0.7.22.1'),'not a four-part Strix version'),
         ('STOCK-1.0.7.22.1 second',release([T(),dict(S(),label='STOCK-1.0.7.22.1')]),"unknown package label 'STOCK-1.0.7.22.1'"),
         ('one ZIP twice',release([dict(T(),zip=dict(OFFICIAL)),S()]),'two packages share one ZIP')]
    bad+=[('hosts '+json.dumps(hosts),release([T(),S()],hosts),HOST) for hosts in ([],['1021-full'],['1037'],['1037-full','1021-full'],['1037-full','1037-full'],['1041-full'])]
    bad+=[('base '+base,dict(release(old,['1021-full']),stockBase=base),BASE) for base in ('1.0.5.5','1.0.5.12','1.0.6.11','1.0.6.12','1.0.8.10')]
    with tempfile.TemporaryDirectory(prefix='release-line-') as tmp:
        for why,rel in good.items():
            assert [p['kind'] for p in pp.packages(pp.load_releases(write_releases(tmp,{'c50':rel}))['c50'])]==['TMG','STOCK'],why
        for why,rel,text in bad:refused_with(lambda:pp.load_releases(write_releases(tmp,{'c50':rel})),why,text)
        # A bad release beside a good one still refuses the file.
        refused_with(lambda:pp.load_releases(write_releases(tmp,{'c50':good['TMG + stock'],'c51':release([S()])})),'stock alone beside a good release','c51: '+SHAPE)
    # Before any ZIP is read: the emulator-only refusals and the stock pin.
    tree={'stockBase':'1.0.7.22','archive':{'sha256':'0'*64}};tmg,stock=pp.packages(good['TMG + stock'])
    for spec in (tmg,stock):
        pp.refuse_emulator_only('c50',spec,build,tree,'TMG99');pp.refuse_unpinned_stock('c50',spec)
        refused_with(lambda:pp.refuse_emulator_only('c50',spec,nophone,tree,'TMG99'),spec['kind']+' on a base with no phone release','stock 1.0.7.22 has no phone release (emulator only)')
        refused_with(lambda:pp.refuse_emulator_only('c50',dict(spec,zip=dict(spec['zip'],input='x/x-EMU-ONLY-NOT-FOR-DEVICE.zip')),build,tree,'TMG99'),spec['kind']+' with an -EMU-ONLY- name','-EMU-ONLY-')
    for key,value in (('sha256',STOCK611['sha256']),('bytes',OFFICIAL['bytes']+1)):
        refused_with(lambda:pp.refuse_unpinned_stock('c50',dict(stock,zip=dict(OFFICIAL,**{key:value}))),'STOCK-1.0.7.22 with another '+key,'is not the official stock 1.0.7.22 ZIP that phone_pins.py pins')
    # The real official ZIP as the second package: --resolve, release_pins, and the policy, written out by hand.
    path=pp.resolve(stock,inputs,'c50',build,tree,'TMG99')
    assert path==inputs/OFFICIAL['input'] and hashlib.sha256(path.read_bytes()).hexdigest()==OFFICIAL['sha256']
    tree['stockZIP']=OFFICIAL['sha256'];pins,members,policy=pp.release_pins('c50',stock,path,build,tree,'TMG99')
    assert (pins['name'],pins['zipBytes'],pins['zipSHA256'],len(members))==('STOCK-1.0.7.22',10720077,OFFICIAL['sha256'],20)
    assert policy=={'release':'c50','stockBase':'1.0.7.22','hosts':['1037-full'],'otaVersion':'Strix OS 1.0.7.22','folder':'Strix_OS_1.0.7.22',
                    'feedVersionName':'0100070022','feedVersionCode':100070022,'acceptOsVersions':['Strix OS 1.0.6.11','Strix OS 1.0.7.22'],
                    'acceptQueryCodes':['01.00.06.0011','01.00.07.0022']},policy
    with zipfile.ZipFile(path) as z:assert {n:[len(z.read(n)),hashlib.sha256(z.read(n)).hexdigest()] for n in z.namelist()}==members
    # The same bytes under a TMG label are refused: with no release tag by the tag rule, with a planted record that names them by the stock-AP check.
    official=dict(tmg,firmware='TMG98',zip=dict(OFFICIAL));record={'stockBase':'1.0.7.22','archive':{'bytes':OFFICIAL['bytes'],'sha256':OFFICIAL['sha256']}}
    refused_with(lambda:pp.release_pins('c50',official,path,build,tree,'TMG99'),'the official ZIP under TMG98','TMG98: no release tag fw/tmg98')
    refused_with(lambda:pp.release_pins('c50',official,path,build,tree,'TMG99',lambda label:record),'the official ZIP under TMG98, recorded','a TMG package must be a TMG build')
    # A changed member under the STOCK label: refused by the stock pin before the ZIP is read, even with its own pin.
    with tempfile.TemporaryDirectory(prefix='release-line-zip-') as tmp:
        raw=bytearray(path.read_bytes());raw[len(raw)//2]^=1;changed=Path(tmp)/'changed.zip';changed.write_bytes(raw)
        spec=dict(stock,zip={'input':'changed.zip','bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()})
        for why,call in (('release_pins',lambda:pp.release_pins('c50',spec,changed,build,tree,'TMG99')),('--resolve',lambda:pp.resolve(spec,tmp,'c50',build,tree,'TMG99'))):
            refused_with(call,'a changed official ZIP ('+why+')','is not the official stock 1.0.7.22 ZIP that phone_pins.py pins')
        # Every mode of the tool refuses a TMG build for 1.0.6.11 as soon as the release file is read, and writes nothing.
        file=write_releases(tmp,{'c50':release([T(['1.0.6.11']),S()])})
        for argv in (('--resolve','c50'),('--resolve','c50','--package','STOCK-1.0.7.22'),('--write',str(Path(tmp)/'out')),('--check',tmp),('--verify','c50','--zip',str(path))):
            out,err=io.StringIO(),io.StringIO()
            with contextlib.redirect_stdout(out),contextlib.redirect_stderr(err):code=pp.main(['--releases',str(file),'--inputs',str(inputs),*argv])
            if code==0 or out.getvalue() or TMG_ONLY not in err.getvalue():raise SystemExit('accepted a TMG build for 1.0.6.11 with '+argv[0]+': '+err.getvalue())
        assert not (Path(tmp)/'out').exists()
    print('PASS phone release line: 1.0.7.22 for 1037-full only, a TMG build for 1.0.7.22 first and STOCK-1.0.7.22 for 1.0.6.11 and/or 1.0.7.22 second; '
          'the stock package is the pinned official ZIP (by pin, before the ZIP is read); no package on a base without a phone release; '
          '%d accepted and %d refused release shapes'%(len(good),len(bad)))
if __name__=='__main__':main()
