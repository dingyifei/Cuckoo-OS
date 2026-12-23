#!/usr/bin/env python3
"""tools/release_pins.py (open, record) and the two states of a tree in build.py, an open one and one that records a release. In
scratch repositories with the real phone_pins.py and build.py, the newest released ZIP that ios-addon/releases.json lists and RayNeo's
stock ZIP, both from $TURBO_INPUTS. The container build is a stand-in: it hands out that released ZIP as the build of the next label,
with the build code of the scratch tree in its AP (phone_pins_test.py with_code), and its record and that code beside it, so every check of
the ZIP's own bytes is the real one. No container, no device.
- build.py: what an output pin is, a tree with only some of them, and which record an audit takes;
- open: only a label newer than every release tag, and on the tree's own stock base when it names one; the inputs stay byte for byte, the output pins go, no phone file changes; a recorded
  label that is not tagged is reopened, and everything record wrote goes back, the build code too;
- record: only the clean, open tree of a label without a tag, with exactly one release that waits for its ZIP; every refusal and every
  build that fails, moves HEAD, dirties the tree, has other inputs or sources, hands out another ZIP or carries another build code writes nothing;
- a tag that git cannot read and a file whose changes git is told to ignore stop the command."""
from pathlib import Path
import copy,hashlib,importlib.util,json,os,re,shutil,subprocess,sys,tempfile
FW=Path(__file__).resolve().parents[1]
ED=FW.parent/'ios-addon'
BUILD='''import json,os,subprocess,sys
from pathlib import Path
out,ref,commit=sys.argv[1:];fw=Path(__file__).resolve().parents[1];repo=fw.parent;mode=os.environ['T_MODE']
assert ref=='--ref' and commit==subprocess.run(['git','-C',repo,'rev-parse','HEAD'],capture_output=True,text=True,check=True).stdout.strip()
if mode=='fails':sys.exit('stand-in build failed')
spec=json.loads(subprocess.run(['git','-C',repo,'show',commit+':firmware/build-inputs.json'],capture_output=True,check=True).stdout)
made=json.loads(Path(os.environ['T_RECORD']).read_text());raw=Path(os.environ['T_ZIP']).read_bytes()
if mode=='other inputs':made['stockZIP']='0'*64
if mode=='other MD5':made['archive']['md5']='0'*32
if mode=='other bytes':raw=raw[:-1]+bytes([raw[-1]^1])
if mode=='other stock member':made['bth']['BTHSHA256']='0'*64
out=Path(out);out.mkdir();(out/os.environ['T_NAME']).write_bytes(raw)
sys.path.insert(0,str(fw));import build;(out/'build-inputs.pinned.json').write_text(json.dumps(made))
(out/'identity.sha256').write_text((os.environ['T_OLD_CODE'] if mode=='other sources' else build.tree_identity(spec))+'\\n')
if mode=='dirty':(repo/'late.txt').write_text('x')
if mode=='moved':subprocess.run(['git','-C',repo,'-c','user.name=t','-c','user.email=t@example.invalid','-c','commit.gpgsign=false','commit','-q','--allow-empty','-m','x'],check=True)
'''
def load(path,name):
    spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def git(root,*args):
    return subprocess.run(['git','-C',str(root),'-c','user.name=t','-c','user.email=t@example.invalid','-c','commit.gpgsign=false','-c','tag.gpgsign=false',*args],check=True,capture_output=True,text=True).stdout
def refused_with(call,why,text):
    try:call()
    except AssertionError as error:
        if text in str(error):return
        raise SystemExit('refused for the wrong reason: '+why+': '+str(error))
    raise SystemExit('accepted: '+why)
def following(label):
    """The next label of the same form: TMG27 -> TMG28, 1.0.7.22.9 -> 1.0.7.22.10."""
    return re.sub('[0-9]+$',lambda m:str(int(m[0])+1),label)
def states(recorded,tmp,pins_test):
    """build.py on its own, in a scratch tree: the released record, the open tree of the same inputs, and what lies between."""
    pins_test.plant_sources(tmp,recorded);(tmp/'RELEASE').write_text('TMG98\n');b=load(tmp/'build.py','release_pins_states');inputs=b.without_outputs(recorded)
    assert b.recorded(recorded) is True and b.recorded(inputs) is False and b.without_outputs(inputs)==inputs
    gone=[k for k in recorded if k not in inputs]+['bth.'+k for k in recorded['bth'] if k not in inputs['bth']]
    # Compared without their order: build.py writes its pins in one order, an older record may hold them in another.
    assert sorted(gone)==sorted(['moduleBytes','moduleSHA256','APBytes','archive','APSHA256','bth.moduleBytes','bth.moduleSHA256','bth.BTHBytes','bth.BTHSHA256']),gone
    for kept,whole in ((inputs['edits'],recorded['edits']),(inputs['bth']['edits'],recorded['bth']['edits'])):
        for k,w in zip(kept,whole,strict=True):assert k==(w if w['kind']=='raw' else {x:v for x,v in w.items() if x!='after'})
    assert [e['kind'] for e in recorded['bth']['edits']].count('raw')==2   # their after bytes are the patch itself
    # Some pins without the others are no record: a pin that is missing, or one that is left in an open tree.
    def lacking(change,base,text):
        spec=copy.deepcopy(base);change(spec);refused_with(lambda:b.recorded(spec),'a tree with only some output pins ('+text+')',text)
        assert b.recorded({**spec,'emuOnly':True}) is False   # an emulator-only tree is always open
    lacking(lambda s:s.pop('APSHA256'),recorded,'but not APSHA256:');lacking(lambda s:s['bth'].pop('BTHSHA256'),recorded,'but not bth.BTHSHA256:')
    lacking(lambda s:s['edits'][0].pop('after'),recorded,'but not edit '+recorded['edits'][0]['role']+' after:')
    lacking(lambda s:s['edits'][0].update(after='00'),inputs,'but not moduleBytes, ');lacking(lambda s:s.update(archive={}),inputs,'but not moduleBytes, ')
    # One pin: a recorded tree's must be what the build made; a build without one writes it down.
    spec={'APBytes':1};refused_with(lambda:b.pin(spec,'APBytes',2,False),'another value','pin mismatch: APBytes: build-inputs.json pins 1, this build made 2.')
    refused_with(lambda:b.pin({},'APBytes',2,False),'no value','pins null');b.pin(spec,'APBytes',2,True);assert spec=={'APBytes':2}
    # The record an audit takes: the tree's own, else the one beside the ZIP, and that only from the same inputs, label and sources.
    zip_path=tmp/'build/x.zip';beside=tmp/'build/build-inputs.pinned.json';stamp=tmp/'build/identity.sha256';stamp.parent.mkdir();identity=b.tree_identity(inputs)
    assert identity==b.tree_identity(recorded);stamp.write_text(identity+'\n')
    refused_with(lambda:b.build_record(zip_path,inputs),'an open tree and no record','this tree records no build')
    beside.write_text(json.dumps(recorded));assert b.build_record(zip_path,inputs)==recorded
    for path in ('src/firmware_profile.h',recorded['bth']['sources'][0]['path'],'link.ld','build.py','RELEASE'):
        was=(tmp/path).read_text();(tmp/path).write_text('TMG99\n' if path=='RELEASE' else was+'\n');refused_with(lambda:b.build_record(zip_path,inputs),'a build from before '+path+' changed','built from other sources than this tree holds now')
        assert b.build_record(zip_path,recorded)==recorded;(tmp/path).write_text(was);assert b.build_record(zip_path,inputs)==recorded   # a recorded tree has its own pins
    stamp.unlink();refused_with(lambda:b.build_record(zip_path,inputs),'a build with no identity','built from other sources');stamp.write_text(identity)
    beside.write_text(json.dumps({**recorded,'stockZIP':'0'*64}));refused_with(lambda:b.build_record(zip_path,inputs),'a record of other inputs','built from other inputs')
def main():
    inputs=os.environ.get('TURBO_INPUTS')
    if not inputs:raise SystemExit('TURBO_INPUTS is not set: the released ZIP and the stock ZIP are read from there')
    real=load(FW/'tools/phone_pins.py','release_pins_real');data=json.loads((ED/'releases.json').read_text(encoding='utf-8'))
    listed={n:r for n,r in data['releases'].items() if 'zip' in r['packages'][0] and real.tag_record(r['packages'][0]['label'])}
    old=max(listed,key=lambda n:int(n[1:]));entry=listed[old];old_label=entry['packages'][0]['label'];recorded=real.tag_record(old_label)
    pins_test=load(FW/'tests/phone_pins_test.py','release_pins_sources');label=following(old_label);new='c%d'%(int(old[1:])+1);old_zip=Path(inputs)/entry['packages'][0]['zip']['input']
    data['buildCodes']=codes={old_label:data['buildCodes'][old_label]}   # the scratch repository has no phone release tag to check another label's by
    waiting=copy.deepcopy(entry);waiting['packages'][0]={'label':label,'acceptCurrent':['1.0.7.22']}
    with tempfile.TemporaryDirectory(prefix='release-pins-test-') as tmp:
        tmp=Path(tmp).resolve();(tmp/'states').mkdir();states(recorded,tmp/'states',pins_test)
        repo,store=tmp/'repo',tmp/'inputs';fw,ed=repo/'firmware',repo/'ios-addon'
        for d in (fw/'tools',fw/'toolchain',ed):d.mkdir(parents=True)
        for package in entry['packages']:
            to=store/package['zip']['input'];to.parent.mkdir(parents=True);shutil.copyfile(Path(inputs)/package['zip']['input'],to)
        pins_test.plant_sources(fw,recorded)
        for name in ('tools/phone_pins.py','tools/release_pins.py'):shutil.copy(FW/name,fw/name)
        (fw/'toolchain/build.sh').write_text('exec python3 -I "$(dirname "$0")/stand_in.py" "$@"\n');(fw/'toolchain/stand_in.py').write_text(BUILD)
        as_json=lambda value:json.dumps(value,indent=2,ensure_ascii=False)+'\n'
        (fw/'RELEASE').write_text(old_label+'\n');(fw/'build-inputs.json').write_text(as_json(recorded));(ed/'releases.json').write_text(as_json({**data,'releases':{old:entry}}))
        def next_build(label,name):
            """The stand-in's ZIP and record for the open tree of label from now on: (ZIP, record, build code)."""
            code=pins_test.tree_identity(fw,recorded);raw,made=pins_test.with_code(old_zip.read_bytes(),recorded,codes[old_label],code)
            env.update(T_NAME=name,T_ZIP=str(tmp/(label+'.zip')),T_RECORD=str(tmp/(label+'.json')));Path(env['T_ZIP']).write_bytes(raw);Path(env['T_RECORD']).write_text(as_json(made));return raw,made,code
        env={**{k:v for k,v in os.environ.items() if not k.startswith('GIT_')},'TURBO_INPUTS':str(store)}
        def tool(*args,mode='good',script='release_pins.py',**extra):
            r=subprocess.run([sys.executable,'-I',str(fw/'tools'/script),*args],capture_output=True,text=True,env={**env,'T_MODE':mode,**extra},cwd=tmp);return r.returncode,r.stdout,r.stderr
        def phone(*args):code,out,err=tool(*args,'--inputs',str(store),script='phone_pins.py');assert code==0,err
        def files():return {p.relative_to(tmp).as_posix():p.read_bytes() for root in (repo,store) for p in root.rglob('*') if p.is_file() and '.git/' not in p.as_posix() and '__pycache__' not in p.parts}
        def commit(text):git(repo,'add','-A');git(repo,'commit','-q','--allow-empty','-m',text)
        def refuse(why,text,*args,mode='good',keep=True,**extra):
            before=files();code,out,err=tool(*args,mode=mode,**extra);assert code!=0 and not out and text in err,(why,code,out,err)
            assert not keep or files()==before,(why,'wrote something')
        git(repo,'init','-q');(repo/'.gitignore').write_text('__pycache__/\n');phone('--write',str(ed));commit('released')
        refuse('no release tag at all','no fw/<label> release tag','open',label)
        git(repo,'tag','fw/'+old_label.lower())
        # A tag that git cannot read is not a label that nobody released: neither the label's own nor another one.
        for name in (old_label,'TMG2'):
            ref=repo/'.git/refs/tags/fw'/name.lower();was=ref.read_bytes() if ref.exists() else None;ref.write_bytes(b'')
            refuse('open with a broken tag fw/'+name.lower(),'fw/%s: git show-ref failed'%name.lower() if name==old_label else 'ignoring broken ref refs/tags/fw/tmg2','open',old_label if name==old_label else label)
            ref.unlink() if was is None else ref.write_bytes(was)
        # open
        base=recorded['stockBase']
        for bad,text in ((old_label,old_label+' is released (tag fw/'),('TMG9','TMG9 is not newer than the newest release (fw/'),('tmg28','not a release label'),('TMG028','not a release label'),('','not a release label'),
                         (base,'not a release label'),(base+'.0','not a release label'),('9.9.9.9.1','the label 9.9.9.9.1 is a release on stock 9.9.9.9, not on '+base)):refuse('open '+bad,text,'open',bad)
        refuse('record in a released tree',old_label+' is released','record')
        def spec_as(**change):(fw/'build-inputs.json').write_text(as_json({**json.loads((fw/'build-inputs.json').read_text()),**change}))
        spec_as(emuOnly=True);refuse('open an emulator-only tree','emulator-only','open',label);git(repo,'checkout','-q','.')
        before=files();code,out,err=tool('open',label);assert code==0,err
        opened=as_json(real.load_build().without_outputs(recorded)).encode()
        assert {k:v for k,v in files().items() if before.get(k)!=v}=={'repo/firmware/RELEASE':(label+'\n').encode(),'repo/firmware/build-inputs.json':opened}
        # record: what it refuses before it builds
        raw,made,identity=next_build(label,old_zip.name.replace(old_label,label));assert identity!=codes[old_label]
        refuse('a tree with changes and no release for the label','exactly one release whose first package is '+label+'; it has none','record')
        def list_releases(**releases):(ed/'releases.json').write_text(as_json({**data,'releases':{old:entry,**releases}}))
        list_releases(**{new:waiting});refuse('an uncommitted tree','changes or untracked files: commit the code','record');commit('open')
        (repo/'x').write_text('x');refuse('an untracked file','changes or untracked files: commit the code','record');(repo/'x').unlink()
        for mark in ('assume-unchanged','skip-worktree'):   # git status shows no change of such a file
            git(repo,'update-index','--'+mark,'firmware/link.ld');(fw/'link.ld').write_text('changed\n');assert not git(repo,'status','--porcelain')
            refuse('a hidden change ('+mark+')','git is told to ignore changes to firmware/link.ld','record');git(repo,'update-index','--no-'+mark,'firmware/link.ld');git(repo,'checkout','-q','firmware/link.ld')
        listed_zip=copy.deepcopy(waiting);listed_zip['packages'][0]['zip']={**entry['packages'][0]['zip'],'sha256':'0'*64}
        for why,text,releases in (('two releases with the label','it has '+new+', c999',{new:waiting,'c999':waiting}),('a ZIP that the open tree does not record',new+' already lists a ZIP',{new:listed_zip})):
            list_releases(**releases);commit(why);refuse(why,text,'record');git(repo,'reset','-q','--hard','HEAD^')
        spec_as(emuOnly=True);commit('emu');refuse('an emulator-only tree','emulator-only','record');git(repo,'reset','-q','--hard','HEAD^')
        refuse('no inputs folder','set TURBO_INPUTS','record',TURBO_INPUTS='')
        # ... and after it
        # The last two get the released ZIP itself. It carries its own build code: beside that code only the tree's sources refuse it, and beside
        # the code of this tree only its AP.
        released=dict(T_ZIP=str(old_zip),T_RECORD=str(tmp/'released.json'),T_OLD_CODE=codes[old_label]);Path(released['T_RECORD']).write_text(as_json(recorded))
        for mode,text,extra in (('fails','failed; nothing was written',{}),('other inputs','built from other inputs',{}),('other bytes','is not the ZIP that build-inputs.pinned.json beside it records',{}),
                                ('other MD5','is not the ZIP that its build wrote down; nothing was written',{}),('other stock member','nuttx_bth.bin is not the BTH image',{}),
                                ('other sources','built from other sources than this tree holds now',released),('other code','the build code of '+label+' is not in its nuttx_ap.bin',released)):refuse(mode,text,'record',mode=mode,**extra)
        refuse('a tree changed during the build','since the build began; nothing was written','record',mode='dirty',keep=False);(repo/'late.txt').unlink();assert not git(repo,'status','--porcelain')
        head=git(repo,'rev-parse','HEAD').strip();refuse('HEAD moved during the build','HEAD moved during the build of '+head,'record',mode='moved');git(repo,'reset','-q','--hard',head)
        # The record: the ZIP in the inputs folder, the pins in the tree, the release's entry, and the phone pins; nothing else.
        before=files();code,out,err=tool('record');assert code==0,err
        rel=label.lower()+'/'+env['T_NAME'];sha=hashlib.sha256(raw).hexdigest();after=files()
        assert {k for k in after if before.get(k)!=after[k]}=={'inputs/'+rel,'repo/firmware/build-inputs.json','repo/ios-addon/releases.json','repo/ios-addon/FirmwarePins.h','repo/ios-addon/firmware-pins-%s.json'%new} and set(before)<=set(after)
        assert after['inputs/'+rel]==raw and json.loads(after['repo/firmware/build-inputs.json'])==made
        listed=json.loads(after['repo/ios-addon/releases.json']);first=listed['releases'][new]['packages'][0]
        assert listed['buildCodes']=={**codes,label:identity} and ('@"%s":@"%s"}\n'%(identity,label)).encode() in after['repo/ios-addon/FirmwarePins.h']
        assert list(first)==['label','zip','acceptCurrent'] and first=={**waiting['packages'][0],'zip':{'input':rel,'bytes':len(raw),'sha256':sha}}
        for line in ('Built from commit: '+head,'ZIP: '+env['T_NAME'],'ZIP sha256: '+sha,'Build identity: '+identity,'AP (nuttx_ap.bin) sha256: '+made['APSHA256'],'BTH (nuttx_bth.bin) sha256: '+recorded['bth']['BTHSHA256']):assert '\n'+line in out,(line,out)
        phone('--check',str(ed));commit('record');refuse('a tree that is already recorded','already records a build of '+label,'record')
        # Reopened for a late fix, everything is as before the record but the stored ZIP, which nothing lists any more.
        code,out,err=tool('open',label);assert code==0,err
        assert files()=={**before,'inputs/'+rel:raw},[k for k,v in files().items() if before.get(k)!=v]
        commit('reopened');phone('--check',str(ed));code,out,err=tool('record');assert code==0 and files()==after,err
        commit('recorded again');git(repo,'tag','fw/'+label.lower())
        for args in (('open',label),('record',)):refuse('a released label',label+' is released (tag fw/'+label.lower()+')',*args)
        # The next release under a name of the later form: newer than every TMGn, in the same steps. Only our name changes: the phone's pins
        # still say the stock version. Once its tag is there, no TMGn can be opened any more, and the numbers count as numbers.
        named=base+'.1' if real.parse_label(label)[1] is None else following(label);last='c%d'%(int(new[1:])+1)
        code,out,err=tool('open',named);assert code==0 and (fw/'RELEASE').read_text()==named+'\n',err
        waiting['packages'][0]['label']=named;listed_now=json.loads((ed/'releases.json').read_text());listed_now['releases'][last]=waiting;(ed/'releases.json').write_text(as_json(listed_now));commit('open '+named)
        raw,made,named_code=next_build(named,'StrixOS-%s-CuckooOS-%s-CANDIDATE-NOT-APPROVED.zip'%(base,named));assert named_code not in (identity,codes[old_label])
        listed_now['buildCodes']['TMG1']=named_code;(ed/'releases.json').write_text(as_json(listed_now));commit('its code under another label')
        refuse('the build code of another label','two labels share one build code','record');git(repo,'reset','-q','--hard','HEAD^')
        code,out,err=tool('record');assert code==0 and '\nZIP: '+env['T_NAME']+'\n' in out,err
        assert (store/named/env['T_NAME']).read_bytes()==raw;pins=json.loads((ed/('firmware-pins-%s.json'%last)).read_text())
        assert (pins['name'],pins['stockBase'],pins['otaVersion'],pins['folder'],pins['packages'][0]['kind'])==(named,base,'Strix OS '+base,'Strix_OS_'+base,'TMG'),pins
        assert json.loads((ed/'releases.json').read_text())['buildCodes']=={**codes,label:identity,named:named_code}
        phone('--check',str(ed));commit('record '+named);git(repo,'tag','fw/'+named)
        for bad,text in ((named,named+' is released (tag fw/'+named+')'),('TMG999','TMG999 is not newer than the newest release (fw/'+named+')')):refuse('open '+bad+' after '+named,text,'open',bad)
        git(repo,'tag','fw/'+base+'.10');refuse('open number 9 after 10',base+'.9 is not newer than the newest release (fw/'+base+'.10)','open',base+'.9');code,out,err=tool('open',base+'.11');assert code==0,err
    print('PASS release pins: build.py tells an open tree from a recorded one and refuses one between; open takes only a label newer than every release tag (TMGn, then <base>.n on its own base) and only the output pins out; record writes the ZIP, the pins, the entry, the build code and the phone pins of the clean commit, and nothing after a refusal or a bad build; a reopened label goes back byte for byte; a tagged one is frozen')
if __name__=='__main__':main()
