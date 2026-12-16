#!/usr/bin/env python3
"""repin.sh replaces build-inputs.json and RELEASE by a rename, in a scratch repository with stand-ins for the two builds. No container.
usage: repin_replace_test.py [repin.sh]   (default: the tree's own)"""
import json,os,subprocess,sys,tempfile
from pathlib import Path
TOOL=Path(sys.argv[1] if len(sys.argv)>1 else Path(__file__).resolve().parents[1]/'tools/repin.sh').read_bytes()
# The stand-in build: --repin writes new pins of the wanted length; the plain build notes which file it sees and may fail.
BUILD='''#!/bin/bash
set -e
fw=$(cd "$(dirname "$0")/.." && pwd); mkdir -p "$1"; printf ZIPDATA >"$1/a.zip"; echo id >"$1/identity.sha256"
python3 -I - "$fw" "$1" "${2:-}" <<'E'
import hashlib,json,os,sys
fw,out,mode=sys.argv[1:];z=b'ZIPDATA';st=os.stat(fw+'/build-inputs.json')
if mode=='--repin':
    open(out+'/build-inputs.pinned.json','w').write(json.dumps({'archive':{'sha256':hashlib.sha256(z).hexdigest(),'bytes':len(z)},'pad':'x'*int(os.environ['T_PAD'])}))
open(os.environ['T_SEEN']+(mode or 'plain'),'w').write('%d %d %s'%(st.st_ino,os.stat(fw+'/RELEASE').st_ino,open(fw+'/build-inputs.json').read()))
E
[ -n "${2:-}" ] || [ -z "${T_FAIL:-}" ] || exit 1
'''
def run(name,pad,label='TMG2',fail='',block=''):
    with tempfile.TemporaryDirectory() as d:
        d=Path(d).resolve();r=d/'r';fw=r/'firmware'
        for x in ('tools','toolchain','src','include','bth-v1'):(fw/x).mkdir(parents=True)
        (fw/'tools/repin.sh').write_bytes(TOOL);(fw/'toolchain/build.sh').write_text(BUILD)
        (fw/'build.py').write_text("import sys\nprint({'stock-zip':'/dev/null','archive-name':'a.zip'}.get(sys.argv[-1],'{}'))\n")
        for x in ('rebase_apply.py','repin_check.py'):(fw/'tools'/x).write_text('')
        old=json.dumps({'archive':{},'pad':'x'*100});(fw/'build-inputs.json').write_text(old);(fw/'RELEASE').write_text('TMG1\n')
        g=lambda *a:subprocess.run(['git','-C',str(r),'-c','user.name=t','-c','user.email=t@example.invalid',*a],check=True,capture_output=True,text=True).stdout
        g('init','-q');g('add','.');g('commit','-qm','x');g('tag','fw/tmg1')
        ino=[(fw/x).stat().st_ino for x in ('build-inputs.json','RELEASE')]
        keep=[open(fw/x,'rb') for x in ('build-inputs.json','RELEASE')]   # a reader that had the old files open
        if block:(fw/(block+'.tmp')).mkdir();(fw/(block+'.tmp')/'.gitkeep').write_text('');g('add','.');g('commit','-qm','y')
        e=dict(os.environ,TURBO_INPUTS=str(d),T_PAD=str(pad),T_SEEN=str(d/'seen'),T_FAIL=fail,TMPDIR=str(d))
        p=subprocess.run(['/bin/bash',str(fw/'tools/repin.sh'),'--label',label,'--out',str(d/'out')],env=e,capture_output=True,text=True)
        bad=[];want=0 if not (fail or block) else 2
        if p.returncode!=want:bad.append('exit %d, wanted %d: %s'%(p.returncode,want,p.stderr[-300:]))
        if [f.read() for f in keep]!=[old.encode(),b'TMG1\n']:bad.append('an open reader of the old file saw other bytes: overwritten in place')
        for f in keep:f.close()
        if not block and [str(x) for x in fw.iterdir() if x.name.endswith('.tmp')]:bad.append('a temporary file stayed behind')
        if not block:
            a,b,seen=(d/'seenplain').read_text().split(' ',2)
            if int(a)==ino[0] or int(b)==ino[1]:bad.append('the plain build saw the old file objects')
            if seen!=(d/'out/repin/build-inputs.pinned.json').read_text():bad.append('the plain build did not see the new pins')
        if want:
            if (fw/'build-inputs.json').read_text()!=old or (fw/'RELEASE').read_text()!='TMG1\n':bad.append('not restored')
            if g('status','--porcelain'):bad.append('not clean after the failure: '+g('status','--porcelain'))
        elif g('status','--porcelain').split()!=['M','firmware/RELEASE','M','firmware/build-inputs.json']:bad.append('unexpected changes: '+g('status','--porcelain'))
        print('%s %s%s'%('FAIL' if bad else 'ok  ',name,': '+'; '.join(bad) if bad else ''));return not bad
ok=[run('longer pins',900),run('shorter pins',1),run('same length',100),run('longer label',900,label='TMG100'),run('plain build fails, longer pins',900,fail='1'),
    run('plain build fails, shorter pins',1,fail='1'),run('the new label cannot be written',900,block='RELEASE'),run('the new pins cannot be written',900,block='build-inputs.json')]
sys.exit(0 if all(ok) else 1)
