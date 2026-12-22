#!/usr/bin/env python3
"""toolchain/build.sh --ref builds a commit from an export of that commit's own files. In scratch repositories, with stand-ins for the
container (run.sh runs the command on the host) and for build.py, which writes down every file and the stock ZIP it was given:
- the commit comes from the script's own repository, also when it is called in another checkout with GIT_DIR pointing there;
- a changed, an untracked and an ignored file of the working tree do not get in, nor does a local replacement of a git object;
- git attributes and settings of this computer that change an exported file, or leave one out, stop the run before the build;
- the stock ZIP is the commit's own (its folder in the repository, else the one its build.py names), and 1.0.5.5's for a record with no base;
- an unknown commit, a missing stock ZIP, a failing build and a taken OUT stop the run, and the export is removed every time.
Without --ref the script builds the working tree as it is. No container, no device."""
from pathlib import Path
import json,os,subprocess,tempfile
SCRIPT=(Path(__file__).resolve().parents[1]/'toolchain/build.sh').read_bytes()
RUN='''#!/bin/bash
printf '%s\\n' "$*" >>"$T_CALLS"; while [[ $1 != -- ]]; do shift; done; shift; exec "$@"
'''
BUILD='''import json,os,sys
from pathlib import Path
here=Path(__file__).resolve().parent;args=dict(zip(sys.argv[1::2],sys.argv[2::2]))
if '--show' in args:print(Path(os.environ['TURBO_INPUTS'])/'named-by-build-py.zip');sys.exit()
if os.environ.get('T_FAIL'):sys.exit('stand-in build failed')
out=Path(args['--out']);out.mkdir()
(out/'seen.json').write_text(json.dumps({'files':{p.relative_to(here).as_posix():p.read_text() for p in sorted(here.rglob('*')) if p.is_file() and p.suffix in ('.c','.h','.inc')},'stock':Path(args['--stock']).read_text()}))
'''
def git(root,*args):
    return subprocess.run(['git','-C',str(root),'-c','user.name=t','-c','user.email=t@example.invalid','-c','commit.gpgsign=false','-c','tag.gpgsign=false',*args],check=True,capture_output=True,text=True).stdout.strip()
def write(root,files):
    for name,text in files.items():p=Path(root)/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(text if isinstance(text,bytes) else text.encode())
def commit(root,files,tag):write(root,files);git(root,'add','-A');git(root,'commit','-qm',tag);git(root,'tag',tag)
def main():
    with tempfile.TemporaryDirectory(prefix='build-ref-') as tmp:
        tmp=Path(tmp).resolve();repo,other,inputs,cwd=tmp/'repo',tmp/'other',tmp/'inputs',tmp/'cwd';calls=tmp/'calls'
        for d in (repo,other,inputs,cwd):d.mkdir()
        write(inputs,{'named-by-build-py.zip':'the stock ZIP of the inputs folder'})
        tools={'firmware/toolchain/build.sh':SCRIPT,'firmware/toolchain/run.sh':RUN,'firmware/build.py':BUILD}
        pins=lambda **spec:{'firmware/build-inputs.json':json.dumps(spec)}
        stock=lambda base:'firmware-research/strix-%s/stock/Strix-OS-%s-original.zip'%(base,base)
        for root in (repo,other):git(root,'init','-q')
        commit(repo,{**tools,**pins(),'firmware/src/a.c':'one',stock('1.0.5.5'):'stock 1.0.5.5'},'v1')            # a record with no stock base
        commit(repo,{**pins(stockBase='1.0.5.12'),'firmware/src/a.c':'two',stock('1.0.5.12'):'stock 1.0.5.12','.gitignore':'*.inc\n'},'v2')
        commit(repo,{**pins(stockBase='1.0.7.22'),'firmware/src/a.c':'three'},'v3')                                 # its stock ZIP is not in the repository
        commit(repo,pins(stockBase='1.0;x'),'bad');git(repo,'checkout','-q','v3')
        commit(other,{**tools,**pins(stockBase='1.0.7.22'),'firmware/src/a.c':'the other checkout'},'v3')
        blob=git(repo,'hash-object','-w','firmware/build.py');git(repo,'replace',git(repo,'rev-parse','v3:firmware/src/a.c'),blob)
        write(repo,{'firmware/src/a.c':'changed','firmware/src/b.h':'untracked','firmware/src/c.inc':'ignored'})
        assert git(repo,'status','--porcelain').split()==['M','firmware/src/a.c','??','firmware/src/b.h']
        def run(name,*args,env={}):
            calls.write_text('');out=tmp/'out'/name
            r=subprocess.run(['/bin/bash',str(repo/'firmware/toolchain/build.sh'),str(out),*args],cwd=other,capture_output=True,text=True,
                env={**os.environ,'TURBO_INPUTS':str(inputs),'T_CALLS':str(calls),'GIT_DIR':str(other/'.git'),'GIT_WORK_TREE':str(other),**env})
            assert not Path(str(out)+'.src').exists(),name+': the export was left behind'
            seen=json.loads((out/'seen.json').read_text()) if (out/'seen.json').is_file() else None
            return r.returncode,r.stdout+r.stderr,seen
        def good(name,ref,text,stock_text):
            code,log,seen=run(name,'--ref',ref);assert code==0 and seen=={'files':{'src/a.c':text},'stock':stock_text},(name,code,log,seen)
            full=git(repo,'rev-parse',ref+'^{commit}');assert 'building commit '+full+' ('+ref+')' in log,log
            # The container takes the LLVM version from the commit's own record.
            assert calls.read_text().startswith('--pins '+str(tmp/'out'/name)+'.src/firmware/build-inputs.json --ro '),calls.read_text()
        good('head','HEAD','three','the stock ZIP of the inputs folder');good('v3','v3','three','the stock ZIP of the inputs folder')
        good('v2','v2','two','stock 1.0.5.12');good('v1','refs/tags/v1','one','stock 1.0.5.5')
        def bad(name,text,*args,env={},ran=False,status=None):
            code,log,seen=run(name,*args,env=env);assert code!=0 and (status is None or code==status) and seen is None and text in log and bool(calls.read_text())==ran,(name,code,log,seen)
        bad('unknown','no commit v9',"--ref",'v9',status=2);bad('empty','usage:','--ref','',status=2);bad('none','usage:','--ref',status=2);bad('two','usage:','--ref','v3','--compile-only',status=2)
        bad('option','no commit --all','--ref','--all',status=2);bad('base','bad stock base in bad','--ref','bad')
        bad('fails','stand-in build failed','--ref','v3',env={'T_FAIL':'1'},ran=True)
        (inputs/'named-by-build-py.zip').rename(inputs/'kept.zip');bad('stock','the stock ZIP of v3 was not found','--ref','v3');(inputs/'kept.zip').rename(inputs/'named-by-build-py.zip')
        # Attributes and settings outside the commit: git status shows nothing of them, and git archive follows them.
        info=repo/'.git/info/attributes';info.parent.mkdir(exist_ok=True);info.unlink(missing_ok=True)
        for name,file,text,setting in (('line-ends','firmware/build.py','firmware/build.py text eol=crlf\n',()),('left-out','firmware/src/a.c','firmware/src/** export-ignore\n',()),
                                       ('user-file','firmware/build.py','* text eol=crlf\n',('core.attributesFile',str(tmp/'user-attributes'))),('autocrlf','firmware/build.py','',('core.autocrlf','true'))):
            path=Path(setting[1]) if name=='user-file' else info;path.write_text(text)
            if setting:git(repo,'config',*setting)
            bad(name,'the export is not what the commit holds: ','--ref','v3',status=1);code,log,seen=run(name,'--ref','v3');assert file in log,(name,log)
            if setting:git(repo,'config','--unset',setting[0])
            path.unlink()
        good('no-attributes','v3','three','the stock ZIP of the inputs folder')
        (tmp/'out/taken').mkdir();bad('taken','choose a fresh output directory','--ref','v3',status=2)
        # Without --ref: the working tree, changes and all, in no export.
        code,log,seen=run('tree');assert code==0 and seen['files']=={'src/a.c':'changed','src/b.h':'untracked','src/c.inc':'ignored'},(code,log,seen)
        assert git(repo,'status','--porcelain').split()==['M','firmware/src/a.c','??','firmware/src/b.h'],'the working tree was touched'
    print("PASS build.sh --ref: the commit's own files, stock ZIP and pins from the script's own repository; no change, untracked or ignored file, no other checkout or GIT_DIR, no replaced object, no file that attributes outside the commit change; every failure stops and removes the export; without --ref the working tree")
if __name__=='__main__':main()
