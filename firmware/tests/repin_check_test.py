"""tools/repin_check.py and the preflight of tools/repin.sh, on the host (no build, no container, no device).
- diff: a repin may change only derived output pins. Every output pin and a non-raw edit's after pass; any input pin
  (stock pins, an edit's site or before bytes, a raw edit's after, editCount, toolchain, toolchainImage, newOnly, the
  unit list, a new edit), a superseded ZIP and a per-file sha256 row are refused, each naming its path.
- phone: only release cN's first package, labelled as the tree, takes the new ZIP; nothing else in releases.json moves.
- repin.sh refuses before any build: a dirty tree, untracked files under firmware/, a released label (fw/<label> tag),
  a label not after the newest merged tag, a checkout without tags, an emulator-only label outside --out, --phone with
  --out; --label on a released label leaves RELEASE as it was; an unreleased label gets past the preflight."""
from pathlib import Path
import copy,hashlib,importlib.util,json,os,shutil,subprocess,tempfile
FW=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('repin_check_under_test',FW/'tools/repin_check.py');rc=importlib.util.module_from_spec(spec);spec.loader.exec_module(rc)
def stops(old,new,known=None):return rc.diff(old,new,{} if known is None else known)[1]
def main():
    old=json.loads((FW/'build-inputs.json').read_text(encoding='utf-8'))
    assert stops(old,copy.deepcopy(old))==[] and rc.diff(old,copy.deepcopy(old),{})[0]==[]
    # Every derived output pin may change.
    new=copy.deepcopy(old)
    for key in ('moduleBytes','APBytes'):new[key]+=4
    for key in ('moduleSHA256','APSHA256'):new[key]='a'*64
    new['archive']={'bytes':1,'sha256':'b'*64,'md5':'c'*32}
    raw=[i for i,e in enumerate(new['edits']) if e['kind']=='raw'];cooked=[i for i,e in enumerate(new['edits']) if e['kind']!='raw']
    assert cooked,'the tree has no branch edit to test with'
    for i in cooked:new['edits'][i]['after']='00bf00bf'
    if 'bth' in new:
        for key in ('moduleBytes','BTHBytes'):new['bth'][key]+=4
        for key in ('moduleSHA256','BTHSHA256'):new['bth'][key]='d'*64
        for e in new['bth']['edits']:
            if e['kind']!='raw':e['after']='00bf00bf'
    changed,why=rc.diff(old,new,{})
    assert why==[] and {p for p,_x,_y in changed}>={'moduleSHA256','APSHA256','archive.sha256','edits[%d].after'%cooked[0]},why
    # A new branch edit's first after (absent before its first repin) is an output too.
    first=copy.deepcopy(old);first['edits'][cooked[0]].pop('after',None)
    assert stops(first,old)==[]
    # Every input pin is refused, naming its path.
    def refused(mutate,path):
        new=copy.deepcopy(old);mutate(new);why=stops(old,new)
        assert any(path in w for w in why),(path,why)
    refused(lambda d:d.update(stockZIP='e'*64),'stockZIP')
    refused(lambda d:d.update(stockAP='e'*64),'stockAP')
    refused(lambda d:d['stockMembers'].update({next(iter(d['stockMembers'])):'e'*64}),'stockMembers.')
    refused(lambda d:d.update(editCount=d['editCount']+1),'editCount')
    refused(lambda d:d.update(moduleVA='0x10000000'),'moduleVA')
    refused(lambda d:d['edits'][cooked[0]].update(before='00000000'),'edits[%d].before'%cooked[0])
    refused(lambda d:d['edits'][cooked[0]].update(offset='0x0'),'edits[%d].offset'%cooked[0])
    # The .22 port has only branches. Test a raw edit in a separate fixture there.
    raw_spec=copy.deepcopy(old)
    index=raw[0] if raw else cooked[0]
    raw_spec['edits'][index]['kind']='raw'
    changed_raw=copy.deepcopy(raw_spec)
    changed_raw['edits'][index]['after']+='00'
    assert any('edits[%d].after'%index in reason for reason in stops(raw_spec,changed_raw))
    refused(lambda d:d['edits'].append(copy.deepcopy(d['edits'][0])),'edits[%d]'%len(old['edits']))
    refused(lambda d:d['toolchain'].update(clang='other'),'toolchain.clang')
    refused(lambda d:d['toolchainImage'].update(recipeSha256='e'*64),'toolchainImage.recipeSha256')
    refused(lambda d:d['sources'].pop(),'sources[%d]'%(len(old['sources'])-1))
    if 'newOnly' in old:refused(lambda d:d['newOnly'].update(note='changed'),'newOnly.note')
    if 'bth' in old:
        refused(lambda d:d['bth']['edits'][0].update(before='00000000'),'bth.edits[0].before')
        refused(lambda d:d['bth'].update(moduleVA='0x0c000000'),'bth.moduleVA')
        refused(lambda d:d['bth']['stockSymbols'].update(extra={'address':'0x0','bytes':'00'}),'bth.stockSymbols.extra')
    refused(lambda d:d.update(emuOnly=not d.get('emuOnly',False)),'emuOnly')
    # A superseded ZIP and a per-file sha256 row are refused too.
    new=copy.deepcopy(old);new['archive']['sha256']='f'*64
    assert any('superseded' in w for w in stops(old,new,{'f'*64:'a test candidate'}))
    assert all('superseded' not in w for w in rc.diff(old,old)[1]),'the tree ZIP is superseded'
    new=copy.deepcopy(old);new['sources'][0]['sha256']='0'*64
    assert any('per-file sha256 row is back: sources '+old['sources'][0]['source'] in w for w in stops(old,new))
    # phone: release cN's first package takes the ZIP; label, release, path and the rest of the file are checked.
    data={'schema':1,'releases':{'c38':{'hosts':['1021-full'],'packages':[{'label':'TMG25','zip':{'input':'tmg25/old.zip','bytes':1,'sha256':'1'*64},'acceptCurrent':['1.0.6.11']},
          {'label':'STOCK-1.0.6.11','zip':{'input':'s.zip','bytes':2,'sha256':'2'*64},'acceptCurrent':['1.0.6.11']}]}}}
    out,replaced=rc.update_release(copy.deepcopy(data),'c38','TMG25','tmg25/StrixOS-1.0.6.11-CuckooOS-TMG25-CANDIDATE-NOT-APPROVED.zip',b'zip')
    assert replaced=='1'*64 and out['releases']['c38']['packages'][1]==data['releases']['c38']['packages'][1]
    assert out['releases']['c38']['packages'][0]['zip']=={'input':'tmg25/StrixOS-1.0.6.11-CuckooOS-TMG25-CANDIDATE-NOT-APPROVED.zip','bytes':3,'sha256':hashlib.sha256(b'zip').hexdigest()}
    for args,text in ((('c39','TMG25','tmg25/a.zip'),'no release c39'),(('c38','TMG26','tmg25/a.zip'),'not TMG26'),
                      (('c38','TMG25','/abs/a.zip'),'not a candidate ZIP path'),(('c38','TMG25','tmg25/StrixOS-x-EMU-ONLY-NOT-FOR-DEVICE.zip'),'not a candidate ZIP path')):
        try:rc.update_release(copy.deepcopy(data),*args,b'zip');raise SystemExit('accepted: %r'%(args,))
        except ValueError as error:assert text in str(error),error
    preflight()
    print('PASS repin check: only output pins may change (every input pin, a raw edit, a new edit, a superseded ZIP and a sha256 row refused by path); --phone touches one package; repin.sh refuses a dirty tree, untracked files, a released or older label, a checkout without tags, an EMU label outside --out and --phone with --out, --phone without TURBO_OWNER_PHONE or with an app/cN tag, --out inside the repository, restores RELEASE, and lets an unreleased label through')
def git(root,*args):subprocess.run(['git','-C',str(root),*args],check=True,capture_output=True)
def preflight():
    with tempfile.TemporaryDirectory(prefix='repin-preflight-') as tmp:
        tmp=Path(tmp);repo=tmp/'repo';inputs=tmp/'inputs';inputs.mkdir()
        (repo/'firmware/tools').mkdir(parents=True);(repo/'firmware/src').mkdir();(repo/'ios-addon').mkdir()
        shutil.copy(FW/'tools/repin.sh',repo/'firmware/tools/repin.sh')
        # A stand-in build.py that fails every call: reaching it means the preflight passed.
        (repo/'firmware/build.py').write_text('import sys\nprint("stand-in build.py reached",file=sys.stderr)\nsys.exit(3)\n')
        (repo/'firmware/build-inputs.json').write_text('{}\n');(repo/'firmware/src/a.c').write_text('int a;\n');(repo/'ios-addon/releases.json').write_text('{}\n')
        (repo/'firmware/RELEASE').write_text('TMG24\n')
        git(tmp,'init','-q',str(repo));git(repo,'add','-A')
        git(repo,'-c','user.name=t','-c','user.email=t@example.invalid','commit','-q','-m','base')
        def run(*args,release=None,owner=None):
            if release:(repo/'firmware/RELEASE').write_text(release+'\n');git(repo,'-c','user.name=t','-c','user.email=t@example.invalid','commit','-q','-am','label '+release)
            env={k:v for k,v in os.environ.items() if k!='TURBO_OWNER_PHONE'};env['TURBO_INPUTS']=str(inputs)
            if owner:env['TURBO_OWNER_PHONE']=owner
            r=subprocess.run(['/bin/bash',str(repo/'firmware/tools/repin.sh'),*args],capture_output=True,text=True,env=env)
            return r.returncode,r.stdout+r.stderr
        def want(result,text):
            code,out=result
            assert code!=0 and text in out,(text,code,out)
        want(run(),'no fw/tmgN tag is merged into HEAD')
        git(repo,'tag','fw/tmg24')
        want(run(),'TMG24 is released (tag fw/tmg24)')
        want(run(release='TMG23'),'TMG23 is not after the newest release merged here (fw/tmg24)')
        want(run(release='TMG25'),'build.py --show stock-zip failed')
        (repo/'firmware/src/a.c').write_text('int a = 1;\n');want(run(),'uncommitted changes');git(repo,'checkout','-q','--','firmware/src/a.c')
        (repo/'firmware/src/b.h').write_text('');want(run(),'firmware/ has untracked files');(repo/'firmware/src/b.h').unlink()
        (repo/'.gitignore').write_text('*.inc\n');git(repo,'add','.gitignore');git(repo,'-c','user.name=t','-c','user.email=t@example.invalid','commit','-q','-m','ignore')
        (repo/'firmware/src/c.inc').write_text('');want(run(),'files git does not track');(repo/'firmware/src/c.inc').unlink()
        want(run('--label','TMG24'),'TMG24 is released (tag fw/tmg24)')
        assert (repo/'firmware/RELEASE').read_text()=='TMG25\n','--label on a released label left RELEASE changed'
        want(run('--label','tmg26'),'--label takes a label such as TMG26')
        want(run('--phone','c38','--out',str(tmp/'out')),'cannot go with --out')
        want(run('--phone','C38'),'--phone takes a release name')
        # --phone runs only with TURBO_OWNER_PHONE naming the same release, and never for a tagged app/cN.
        want(run('--phone','c38'),"needs the owner's word");want(run('--phone','c38',owner='c37'),"needs the owner's word")
        git(repo,'tag','app/c38');want(run('--phone','c38',owner='c38'),'app/c38 is tagged');git(repo,'tag','-d','app/c38')
        want(run('--phone','c38',owner='c38'),'build.py --show stock-zip failed')
        # --out never inside the repository, also through a .. in an existing part.
        want(run('--out',str(repo/'out')),'is inside the repository');want(run('--out',str(repo/'firmware')+'/../x'),'is inside the repository')
        want(run('--out',str(tmp/'new')+'/../x'),'no . or .. in its new part')
        (tmp/'exists').mkdir();want(run('--out',str(tmp/'exists')),'exists: choose a new folder')
        want(run(release='EMU-ONLY-TEST'),'EMU-ONLY-TEST is an emulator-only label')
        want(run('--out',str(tmp/'emu-out')),'build.py --show stock-zip failed')
        want(run(release='TMG25X'),'RELEASE holds TMG25X, not a label')
if __name__=='__main__':main()
