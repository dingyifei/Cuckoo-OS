"""TMG9 knob: run the REAL m8_hook_wheel body (sliced from menu10.c, not rewritten) and the real tio_menu_wheel_step against a stock model
faithful to the disassembly. The driver also proves the harness is not vacuous: the TMG8 body (writes the scroll position
TIO_MENU_SCROLL_POSITION_OFFSET, never the selected index TIO_STOCK_MENU_SELECTED) and a body that still hands stock a doubled delta must both
FAIL the same checks, and it checks the source for the scaled-delta path directly.

The model takes its stock layout from stock_layout.h through the tree's base flags (tests/host_layout.py). The module tile files
(focus_menu.c, tio_text.c, tile_config.c) are compiled with the same flags, so the model and the objects share one tile model (14 items on
1.0.6.11) and never mix 13- and 14-item objects. UBSan stays recoverable here, because the two old bodies must reach their FAIL lines; instead
the real body's run must print no UBSan "runtime error".

On a 1.0.7.22 tree (TD_STOCK_10722 in the base flags) the knob is stock's: the driver slices menu10.c's
m8_page_up, m8_hook_knob (the entry of stock's knob listener) and m8_hook_wheel (the observer and the page routing), checks in the
source that the knob passes stock the raw count plus only what the fast-turn rule gives (tio_knob_counts, common-v1/knob_fast.h: 0 while
the turn is slow or the setting is off), that past an end it makes one jump and one stock step back, that fm_sync comes last, and that the
wheel hook neither steps nor calls stock's wheel, then runs tests/tmg9_wheel_hook_test.c's 1.0.7.22 form on the real bodies. Nine mutants
must fail the same checks: fm_sync before stock's step, a doubled count, a doubled extra, the page check dropped, no wrap at all, a fast
turn not held at the end, the wrap without a crossing in this event, no step back, and the row left where the jump put it; and so must the
wheel hook without its look at stock's shortcut chooser, and without its look at a notification card."""
from pathlib import Path
import argparse,importlib.util,subprocess,tempfile
FW=Path(__file__).resolve().parents[1]
OLD='''  if(target>=0){*word(app,TIO_STOCK_MENU_SELECTED)=(uint32_t)target;*word(app,TIO_STOCK_MENU_FRAME)=UINT32_MAX;native_snap(app);return;}'''
TMG8='''  if(target>=0){
    *(float *)((uint8_t *)app+TIO_MENU_SCROLL_POSITION_OFFSET)=(float)target;native_snap(app);
    m8_hook_label_index(app,target);(void)m8_hook_frame(app,tio_frame_start(target));return;
  }'''
FALLBACK='  if(target==FM_STEP_NO_CONTROL)stock_wheel(app,delta);'
SCALED='  stock_wheel(app,delta*2);'   # the TMG8 path: stock still gets a doubled delta for item movement
CC=['xcrun','clang','-std=c11','-O1','-g','-Wall','-Wextra','-Werror','-Wno-unused-function','-fsanitize=address,undefined']
MODULE=('src/focus-v1/focus_menu.c','src/common-v1/tio_text.c','src/menu-grid-v2/tile_config.c')
def host_layout():
    spec=importlib.util.spec_from_file_location('tmg9_wheel_host_layout',FW/'tests'/'host_layout.py')
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def module_objects(out,base):
    """The module tile files, compiled once with the tree's base flags, like the model."""
    objects=[]
    for path in MODULE:
        obj=out/(Path(path).stem+'.o')
        subprocess.run([*CC,*base,'-I',str(out),'-I',str(FW/'src'),'-c',str(FW/path),'-o',str(obj)],check=True)
        objects.append(obj)
    return objects
def build(out,name,body,base,objects):
    (out/'wheel_hook.inc').write_text(body)
    exe=out/name
    subprocess.run([*CC,*base,'-I',str(out),'-I',str(FW/'src'),str(FW/'tests/tmg9_wheel_hook_test.c'),*[str(o) for o in objects],'-o',str(exe)],check=True)
    return subprocess.run([str(exe)],capture_output=True,text=True)
def code(text):
    """Source without comments and strings, so the checks look at code only."""
    import re
    return re.sub(r'/\*.*?\*/|//[^\n]*|"(?:\\.|[^"\\])*"',' ',text,flags=re.S)
KNOB_STEP='stock_knob(delta+more,motion);'
KNOB_BACK='stock_knob(delta<0?TKF_TILE_COUNTS:-TKF_TILE_COUNTS,motion);'
KNOB_ROW='*(float *)((uint8_t *)motion+TIO_STOCK_MOTION_POSITION)=past>0?-.5f:(float)count-.5f;'
CARD='  if(m8_page_up(app)&&tio_card_on_screen())return;\n'
CHOOSER='  if(m8_page_up(app)&&ptr(stock_chooser(),TIO_STOCK_CHOOSER_COVER))return;\n'
def main_10722(out,menu,base):
    """1.0.7.22: m8_hook_knob passes stock the raw count, goes on over an end, then syncs the grid; m8_hook_wheel only observes and routes pages."""
    page=menu[menu.index('bool m8_page_up(void *app){'):menu.index("\n/* Call sites of stock's record builder")]
    knob=menu[menu.index('static int past_end(void *motion){'):menu.index("\n/* Stock's own rebuild")]
    wheel=menu[menu.index('void m8_hook_wheel(void *app,int delta){'):menu.index('\nbool m8_hook_event(void *app,void *event)')]
    def pp(name,text):   # the slice as the 1.0.7.22 compile sees it (its #if branches resolved), comments and strings blanked
        (out/name).write_text(text+'\n')
        return code(subprocess.run(['xcrun','clang','-E','-P',*base,'-I',str(FW/'src'),str(out/name)],check=True,capture_output=True,text=True).stdout)
    k,w=pp('knob_pp.c',knob),pp('wheel_pp.c',wheel)
    assert 'tgr_knob_observe(' in w and 'm8_page_knob(' in w,'the 1.0.7.22 m8_hook_wheel keeps the observer and the page routing'
    assert k.count('stock_knob(')==3 and k.count('stock_knob(delta,motion)')==1 and k.count('stock_knob(delta+more,motion)')==1,'m8_hook_knob must hand stock the raw count, with the rule\'s extra only over the armed list'
    assert knob.count(KNOB_BACK)==1 and k.count('stock_motion_jump(')==1 and knob.count(KNOB_ROW)==1,'over an end m8_hook_knob makes one jump, one stock step back and one write of the row\'s position'
    assert 'TIO_STOCK_MENU_SELECTED)=' not in knob.replace(' ',''),'the selected index stays stock\'s to write'
    assert k.count('more')==2 and k.count('more=tio_knob_counts(delta,')==1,'the extra comes from tio_knob_counts and nothing else'
    assert knob.count(KNOB_STEP)==1 and k.count('fm_sync(')==1 and k.replace(' ','').replace('\n','').endswith('fm_sync(app);}}'),'m8_hook_knob must call fm_sync once, last'
    assert 'm8_hook_wheel(app,(int)delta)' in knob and 'm8_page_up(app)' in knob,'m8_hook_knob must route pages through m8_hook_wheel and m8_page_up'
    assert 'stock_wheel(' not in w and 'fm_wheel_step(' not in w and 'TIO_STOCK_MENU_SELECTED' not in w,'on 1.0.7.22 m8_hook_wheel neither steps nor reaches stock'
    assert '*2' not in (k+w).replace(' ',''),'no scaling of the count'
    objects=module_objects(out,base)
    real=build(out,'wheel_hook_test',page+'\n'+knob+'\n'+wheel+'\n',base,objects)
    print(real.stdout+real.stderr,end='')
    assert real.returncode==0,'the real m8_hook_knob and m8_hook_wheel bodies failed the stock model'
    assert 'runtime error' not in real.stderr,'the real bodies printed a UBSan report'
    mutants=(('sync first',knob.replace(KNOB_STEP,'fm_sync(app);'+KNOB_STEP).replace('    fm_sync(app);}\n}','    }\n}')),
             ('doubled count',knob.replace(KNOB_STEP,'stock_knob(delta*2+more,motion);')),
             ('doubled extra',knob.replace(KNOB_STEP,'stock_knob(delta+more*2,motion);')),
             ('no page check',knob.replace('if(!m8_page_up(app))','if(1)')),
             ('no wrap',knob.replace('tio_knob_wrap()','false')),
             ('no hold',knob.replace('tio_knob_wrap()','(tio_knob_wrap(),true)')),
             ('no crossing',knob.replace('past!=was','((void)was,true)')),
             ('no step back',knob.replace(KNOB_BACK,'')),
             ('row left behind',knob.replace(KNOB_ROW,'')))
    counts=[]
    for name,text in mutants:
        assert text!=knob,'mutant %s did not apply'%name
        r=build(out,'wheel_hook_'+name.replace(' ','_')+'_test',page+'\n'+text+'\n'+wheel+'\n',base,objects)
        assert r.returncode!=0 and 'FAIL' in r.stderr,'the %s mutant must fail the stock-model checks'%name
        counts.append('%s %d'%(name,r.stderr.count('FAIL line')))
    assert wheel.count(CHOOSER)==1,'m8_hook_wheel must drop the counts of an open page under the shortcut chooser'
    r=build(out,'wheel_hook_no_chooser_check_test',page+'\n'+knob+'\n'+wheel.replace(CHOOSER,'')+'\n',base,objects)
    assert r.returncode!=0 and 'FAIL' in r.stderr,'the mutant without the chooser check must fail the stock-model checks'
    counts.append('no chooser check %d'%r.stderr.count('FAIL line'))
    assert wheel.count(CARD)==1,'m8_hook_wheel must drop the counts of an open page under a notification card'
    r=build(out,'wheel_hook_no_card_check_test',page+'\n'+knob+'\n'+wheel.replace(CARD,'')+'\n',base,objects)
    assert r.returncode!=0 and 'FAIL' in r.stderr,'the mutant without the card check must fail the stock-model checks'
    counts.append('no card check %d'%r.stderr.count('FAIL line'))
    print('PASS tmg9 wheel host 1.0.7.22: the real knob and wheel bodies pass; mutants fail it (%s lines of failures)'%', '.join(counts))
def main():
    parser=argparse.ArgumentParser();parser.add_argument('--out',type=Path);args=parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='tmg9-wheel-') as tmp:
        out=args.out or Path(tmp);out.mkdir(parents=True,exist_ok=True)
        menu=(FW/'src/music-runtime-v1/menu10.c').read_text()
        base=host_layout().flags()
        if '-DTD_STOCK_10722=1' in base:
            main_10722(out,menu,base)
            return
        body=menu[menu.index('void m8_hook_wheel(void *app,int delta){'):menu.index('\nbool m8_hook_event(void *app,void *event)')].replace('m8_hook_wheel','wheel_hook')
        assert body.count('*word(app,TIO_STOCK_MENU_SELECTED)=(uint32_t)target;*word(app,TIO_STOCK_MENU_FRAME)=UINT32_MAX;native_snap(app);return;')==1,'m8_hook_wheel must use the TIO_STOCK_MENU_SELECTED + native_snap path'
        assert 'TIO_MENU_SCROLL_POSITION_OFFSET' not in body and 'm8_hook_label_index' not in body,'m8_hook_wheel must not write TIO_MENU_SCROLL_POSITION_OFFSET or call the label/frame hooks itself'
        # No 2x / scaled delta path anywhere: the helper is gone, the hook hands stock nothing but the unscaled delta, and only when there is no controller.
        wheel_h=code((FW/'src/common-v1/menu_wheel.h').read_text());hook=code(body)
        assert 'tio_menu_wheel_scaled' not in wheel_h and 'tio_menu_wheel_scaled' not in code(menu) and 'tio_menu_wheel_wrap' not in code(menu),'the scaled delta path must be gone'
        assert hook.count('stock_wheel(')==1 and FALLBACK in body,'stock_wheel may only see the unscaled delta, and only without a controller'
        assert 'fm_wheel_step(' in hook and 'delta*2' not in hook.replace(' ','') and '*2' not in hook.replace(' ',''),'no scaling of the delta in m8_hook_wheel'
        assert 'int64_t d=delta*2' not in wheel_h.replace(' ','') and 'delta*2' not in wheel_h.replace(' ',''),'no scaling of the delta in menu_wheel.h'
        native=code((FW/'src/focus-v1/focus_menu_native.c').read_text())
        assert 'tio_menu_wheel_step(&c->step,index,count,delta,now,tio_knob_detent())' in native.replace('\n',''),'fm_wheel_step must pass the live D'
        objects=module_objects(out,base)
        real=build(out,'wheel_hook_test',body+'\n',base,objects)
        print(real.stdout+real.stderr,end='')
        assert real.returncode==0,'the real m8_hook_wheel body failed the stock model'
        assert 'runtime error' not in real.stderr,'the real m8_hook_wheel body run printed a UBSan report'
        # The harness must catch the old bodies: otherwise it proves nothing.
        assert OLD in body
        old=build(out,'wheel_hook_tmg8_test',body.replace(OLD,TMG8)+'\n',base,objects)
        assert old.returncode!=0 and 'FAIL' in old.stderr,'the TMG8 body (scroll position write) must fail the stock-model checks'
        scaled=build(out,'wheel_hook_scaled_test',body.replace(FALLBACK,SCALED)+'\n',base,objects)
        assert scaled.returncode!=0 and 'FAIL' in scaled.stderr,'a body that still hands stock a doubled delta must fail the stock-model checks'
        print('PASS tmg9 wheel host: the TMG8 body fails this harness (%d lines of failures), a doubled-delta body fails it (%d), the real body passes'%(old.stderr.count('FAIL line'),scaled.stderr.count('FAIL line')))
if __name__=='__main__':main()
