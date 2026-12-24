"""tools/rebase_apply.py --check --stock, the gate's fw-rebase stage, seen to refuse: the comparison of the tree with the stock image (check_stock) names
every planted difference and nothing else, and the command itself fails when any one of its four checks reports something. stock_base_test.py and
new_only_test.py hold the other three checks (the table hashes, the newOnly hash and the addresses in the files) by calling them.

  python3 -I firmware/tests/rebase_check_test.py --stock <stock ZIP of the tree's base>"""
from pathlib import Path
import argparse,contextlib,copy,importlib.util,io,json,re,shutil,sys,tempfile
FW=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('rebase_check_apply',FW/'tools/rebase_apply.py');rebase=importlib.util.module_from_spec(spec);spec.loader.exec_module(rebase)
def main():
    parser=argparse.ArgumentParser();parser.add_argument('--stock',type=Path,required=True);stock=parser.parse_args().stock
    table=rebase.load_table();tree=json.loads((FW/'build-inputs.json').read_text());col=rebase.column(table,tree['stockBase'])
    with tempfile.TemporaryDirectory(prefix='rebase-check-') as tmp:
        fw=Path(tmp);shutil.copy(FW/'build.py',fw);text=(FW/'trampolines.S').read_text()
        def check(tree,text,table):
            (fw/'build-inputs.json').write_text(json.dumps(tree));(fw/'trampolines.S').write_text(text);return rebase.check_stock(fw,table,stock)
        assert check(tree,text,table)==[]
        # One of each kind of difference, all in one copy: a patch site's bytes, displaced bytes that are not the site's, a jump back to another
        # site, the two literals of the file callback, a string, and the way from a RAM address to its place in the image.
        bad,wrong=copy.deepcopy(tree),copy.deepcopy(table);want=[]
        site=next(e for e in bad['edits'] if e['kind']=='bl');site['before']='%02x'%(int(site['before'][:2],16)^1)+site['before'][2:];want.append('edit %r before bytes'%site['role'])
        names=[e['role'].removeprefix('Entry trampoline ') for e in bad['edits'] if e['role'].startswith('Entry trampoline ')]
        first,second,third=names[:3];row=lambda name:re.search(r'^stock_%s:\n\.byte ([^\n]+)\nb\.w resume_%s$'%(name,name),text,re.M)
        a,b=row(first),row(second);last=a[1].split(',')[-1]
        broken=text.replace(a[0],a[0].replace(a[1],a[1][:-len(last)]+hex(int(last,0)^1)));broken=broken.replace(b[0],b[0].replace('b.w resume_'+second,'b.w resume_'+third))
        want+=['trampoline prologue '+first,'trampoline prologue '+second]
        value=lambda name:next(v for v in wrong['values'] if v['name']==name)
        for name in ('file_callback_struct','stream_register_target'):v=value(name);v[col]=hex(int(v[col],16)+4);want.append('stock registration literal for '+name)
        string=next(v for v in wrong['values'] if v['kind']=='data');key=col+'String' if wrong['format']=='turboio-rebase-2' else 'string';string[key]=string[key][:-1];want.append('data string '+string['name'])
        base=wrong['bases'][tree['stockBase']];delta=base['dataFileDelta'];base['dataFileDelta']=hex(int(delta,16)+4);want.append('table dataFileDelta %s is not the stock image\'s %#x'%(base['dataFileDelta'],int(delta,16)))
        got=check(bad,broken,wrong);assert sorted(got)==sorted(want),(sorted(set(got)^set(want)))
        try:check({**tree,'stockAP':'0'*64},text,table)
        except AssertionError as error:assert 'stock ZIP is not the tree stockAP' in str(error),error
        else:raise SystemExit('accepted: a stock ZIP that is not the tree\'s')
    # The command: each check's word alone stops it, and with none it passes.
    checks=('table_pin_problems','new_only_pin_problems','problems','check_stock');was={n:getattr(rebase,n) for n in checks};argv=sys.argv
    def command(says):
        for n in checks:setattr(rebase,n,lambda *a,n=n:['planted in '+n] if n==says else [])
        sys.argv=['rebase_apply.py','--check','--stock',str(stock)]
        try:
            with contextlib.redirect_stdout(io.StringIO()) as out:rebase.main()
            return out.getvalue()
        except SystemExit as error:return str(error.code)
        finally:
            sys.argv=argv
            for n,f in was.items():setattr(rebase,n,f)
    assert command(None).startswith('PASS rebase: '),command(None)
    for name in checks:said=command(name);assert said.startswith('REBASE CHECK FAIL') and said.endswith('planted in '+name),(name,said)
    print('PASS rebase check: the %s image against the tree names a changed patch site, displaced bytes, a jump back, both callback literals, a string and the data offset, each once and nothing else; '
          'the command fails on each of its %d checks alone'%(tree['stockBase'],len(checks)))
if __name__=='__main__':main()
