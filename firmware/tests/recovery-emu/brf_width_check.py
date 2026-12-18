"""Every [BRF] line the refresh can print, and every [TSH] line the glasses shell can print (src/shell-v1), fits 200 characters, with each field at its widest: %u as 4294967295, %d as
-2147483648, %s as the longest string its argument can give (string literals in the argument, or the table a lookup reads).
The whole formatted line counts, not stock's prefix. A %s whose values this check can't see, or another conversion, fails:
widen a field and this fails too. Usage: brf_width_check.py <recovery-v1 dir>"""
import re,sys
from pathlib import Path
LIMIT=200;WIDEST={'u':'4294967295','d':'-2147483648'}
src=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[2]/'src'/'recovery-v1'
FILES=['hooks.c','target_launch.c']+(['fault.c'] if (src/'fault.c').exists() else [])   # fault.c: emulator trees only (a candidate has none)

def strip_comments(t):return re.sub(r'/\*.*?\*/|//[^\n]*','',t,flags=re.S)
def literals(t):return [bytes(s,'utf-8').decode('unicode_escape') for s in re.findall(r'"((?:\\.|[^"\\])*)"',t)]
def table(text,name):
    """The string literals of a `name[]...={...}` initializer."""
    m=re.search(r'\b'+re.escape(name)+r'\s*\[[^\]]*\](?:\s*\[[^\]]*\])?\s*=\s*\{(.*?)\};',text,re.S)
    return literals(m.group(1)) if m else []
def calls(text,head):
    """(file text, the call's argument text) for every call starting with head( ."""
    out=[];i=0
    while True:
        i=text.find(head+'(',i)
        if i<0:return out
        j=i+len(head)+1;depth=1;k=j;q=False
        while depth:
            c=text[k]
            if q:
                if c=='\\':k+=1
                elif c=='"':q=False
            elif c=='"':q=True
            elif c=='(':depth+=1
            elif c==')':depth-=1
            k+=1
        out.append(text[j:k-1]);i=k
def split_args(a):
    parts=[];depth=0;q=False;cur=''
    i=0
    while i<len(a):
        c=a[i]
        if q:
            cur+=c
            if c=='\\':cur+=a[i+1];i+=1
            elif c=='"':q=False
        elif c=='"':q=True;cur+=c
        elif c in '([{':depth+=1;cur+=c
        elif c in ')]}':depth-=1;cur+=c
        elif c==',' and depth==0:parts.append(cur.strip());cur=''
        else:cur+=c
        i+=1
    if cur.strip():parts.append(cur.strip())
    return parts
def passed(texts,param):
    """A function's `const char *param`: the strings its callers pass there."""
    vals=[]
    for t in texts:
        for m in re.finditer(r'\b(\w+)\s*\(([^)]*\bconst char \*'+re.escape(param)+r'\b[^)]*)\)\s*\{',t):
            name,params=m.group(1),split_args(m.group(2));at=[i for i,x in enumerate(params) if re.search(r'\b'+re.escape(param)+r'$',x)][0]
            for u in texts:
                for a in calls(u,name):
                    args=split_args(a)
                    if len(args)>at and not args[at].startswith('const char'):vals+=literals(args[at])
    return vals
def widest_line(fmt,args,texts,where):
    convs=re.findall(r'%(.)',fmt.replace('%%',''))
    if len(convs)!=len(args):raise SystemExit('FAIL brf width: %s: %d conversions, %d arguments in %r'%(where,len(convs),len(args),fmt))
    out=[];k=0
    for piece in re.split(r'(%.)',fmt):
        if not piece.startswith('%') or piece=='%%':out.append(piece);continue
        c=piece[1];a=args[k];k+=1
        if c in WIDEST:out.append(WIDEST[c]);continue
        if c!='s':raise SystemExit('FAIL brf width: %s: conversion %%%s has no known width'%(where,c))
        vals=literals(a)
        for name in re.findall(r'\b(\w+)\s*[\[(]',a):
            for t in texts:vals+=table(t,name) if name!='counter_text' else []
        if 'counter_text' in a:vals+=table(texts[FILES.index('hooks.c')],'text')
        if re.fullmatch(r'\w+',a):vals+=passed(texts,a)
        if not vals:raise SystemExit('FAIL brf width: %s: the values of %r are not visible to this check'%(where,a))
        out.append(max(vals,key=len))
    return ''.join(out)
def check(texts):
    lines=[]
    for name,t in zip(FILES,texts):
        for a in calls(t,'BRF'):
            args=split_args(a)
            if args[0].startswith('event'):continue   # the macro's own definition
            event=literals(args[0]);fmt=''.join(literals(args[1]))
            if not event:continue
            lines.append((name,'[BRF] '+event[0]+' ms=%u tid=%d '+fmt,['stream_tick()','td_gettid()']+args[2:]))
        for a in calls(t,'native_log'):
            args=split_args(a)
            if len(args)>4 and '[BRF]' in args[4] and re.fullmatch(r'(\s*"(?:\\.|[^"\\])*")+\s*',args[4]):lines.append((name,''.join(literals(args[4])),args[5:]))
    if len(lines)<25:raise SystemExit('FAIL brf width: only %d [BRF] lines found: the parser lost some'%len(lines))
    worst=[]
    for name,fmt,args in lines:
        w=widest_line(fmt,args,texts,name+': '+fmt[:40])
        worst.append((len(w),w))
        if len(w)>LIMIT:raise SystemExit('FAIL brf width: %d characters at the widest (%d at most): %s'%(len(w),LIMIT,w))
    return len(lines),max(worst)
SHELL=src.parent/'shell-v1';SHELL_FILES=['shell_native.c','shell_core.c']
def check_tsh(texts):
    """The [TSH] lines: native_log calls whose format starts with [TSH]. At least one must be found."""
    lines=[]
    for name,t in zip(SHELL_FILES,texts):
        for a in calls(t,'native_log'):
            args=split_args(a)
            if len(args)>4 and '[TSH]' in args[4]:
                if not re.fullmatch(r'(\s*"(?:\\.|[^"\\])*")+\s*',args[4]):raise SystemExit('FAIL tsh width: %s: a [TSH] format that is not a literal'%name)
                lines.append((name,''.join(literals(args[4])),args[5:]))
    if not lines:raise SystemExit('FAIL tsh width: no [TSH] line found: the parser lost it')
    worst=[]
    for name,fmt,args in lines:
        w=widest_line(fmt,args,texts,name+': '+fmt[:40]);worst.append((len(w),w))
        if len(w)>LIMIT:raise SystemExit('FAIL tsh width: %d characters at the widest (%d at most): %s'%(len(w),LIMIT,w))
    return len(lines),max(worst)
def main():
    shell=[strip_comments((SHELL/f).read_text()) for f in SHELL_FILES]
    tn,(tlongest,_)=check_tsh(shell)
    t=shell[0].replace('bytes=%u",','bytes=%u wide=%u%u%u%u%u%u%u%u%u%u%u%u",',1).replace('(unsigned)us,bytes);','(unsigned)us,bytes,1,2,3,4,5,6,7,8,9,10,11,12);',1)
    assert t!=shell[0]
    try:check_tsh([t]+shell[1:]);raise SystemExit('FAIL tsh width: a widened field was not refused')
    except SystemExit as e:
        if not str(e).startswith('FAIL tsh width: ') or 'not refused' in str(e):raise
    print('PASS tsh width: %d [TSH] line(s), the longest %d characters at its widest (%d at most); a widened field is refused'%(tn,tlongest,LIMIT))
    texts=[strip_comments((src/f).read_text()) for f in FILES]
    n,(longest,line)=check(texts)
    # The check must fail when a field is widened: one more field on the longest line's source.
    i=FILES.index('target_launch.c');t=texts[i].replace('sleep_ms=%u"','sleep_ms=%u wider_field=%u%u%u%u"',1)
    t=t.replace('end->sleep_ms);','end->sleep_ms,1,2,3,4);',1)
    assert t!=texts[i]
    import io,contextlib
    try:check(texts[:i]+[t]+texts[i+1:]);raise SystemExit('FAIL brf width: a widened field was not refused')
    except SystemExit as e:
        if not str(e).startswith('FAIL brf width: ') or 'not refused' in str(e):raise
    print('PASS brf width: %d [BRF] lines, the longest %d characters at its widest (%d at most); a widened field is refused'%(n,longest,LIMIT))
if __name__=='__main__':main()
