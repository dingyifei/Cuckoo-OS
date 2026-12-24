"""Execute exact native UI function bodies with host-owned widget/ABI providers.

The production function slices are not rewritten. Full ARM compilation and the
stock-byte ABI audit independently cover the surrounding target layout.

The slices of focus_menu_native.c and menu10.c read stock fields through
stock_layout.h names, so the test models that include them are compiled with
the tree's base flags (tests/host_layout.py). The module tile files
(focus_menu.c, tio_text.c, tile_config.c) are compiled with the same flags, so
the model and the objects share one tile model (14 items on 1.0.6.11) and never
mix 13- and 14-item objects. UBSan reports fail the run
(-fno-sanitize-recover=undefined).

The slices reach the module tail through the test models' own tail() stubs, so
this driver also checks that both production files define tail() as the one
canary-checked accessor of menu9.h, and reach the tail no other way.

On a 1.0.7.22 tree (TD_STOCK_10722 in the base flags) the slices are wider,
because the 1.0.7.22 Focus grid overlay is the controller itself: from slot() to
fm_destroy of focus_menu_native.c (the list layout and item callbacks of its
1.0.7.22 block, fm_list_changing, deleted, dispose, tick, room, live_sync,
the line under the app in stock's own list, fm_relayout, fm_sync, fm_show, fm_hide, fm_destroy), and menu10.c's 1.0.7.22
records reader and page check (records, tile_of, m8_page_up), the tile hook
(m8_hook_tile) and m8_hook_launch_id with the lifecycle hooks. The models'
1.0.7.22 forms read the stock objects through tests/stock_words_host.h (one
target word per host word). Five mutants of m8_hook_tile (the tile's object taken
for its picture; the tile read before stock's per-tile builder runs, which the
model's builder stub fills in; the tile id taken for the icon row; an app without
a drawing not left alone; the picture at x 0) must each fail
native_lifecycle_test. That checks our code's use of TIO_STOCK_MENU_TILE_IMAGE
against the host model, not that stock keeps its picture there: it has one stock
witness in tests/stock_layout_test.py and a run-time second witness from the
emulator read E4. Mutants of the line under the app (line_sync, line_close,
line_tick, line_open and menu_line.h's ml_tile) must each fail native_ui_test.
"""
from pathlib import Path
import argparse,importlib.util,subprocess,tempfile
FW=Path(__file__).resolve().parents[1]
CC=['xcrun','clang','-std=c11','-O1','-g','-Wall','-Wextra','-Werror','-fsanitize=address,undefined','-fno-sanitize-recover=undefined']
TAIL='static M8NativeTail *tail(void *app){return m8_tail(app);}'
MODULE=['src/focus-v1/focus_menu.c','src/common-v1/tio_text.c','src/menu-grid-v2/tile_config.c']
def host_layout():
    spec=importlib.util.spec_from_file_location('native_ui_host_layout',FW/'tests'/'host_layout.py')
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def main():
    parser=argparse.ArgumentParser();parser.add_argument('--out',type=Path);args=parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='tmg4-native-ui-') as tmp:
        out=args.out or Path(tmp);out.mkdir(parents=True,exist_ok=True)
        base=host_layout().flags()
        focus=(FW/'src/focus-v1/focus_menu_native.c').read_text()
        control=next(line for line in focus.splitlines() if line.startswith('typedef struct {FMView view;'))
        sync=focus[focus.index('void fm_sync(void *app)'):focus.index('\nvoid fm_show(void *app)')]
        show=focus[focus.index('void fm_show(void *app)'):focus.index('\nvoid fm_hide(void *app)')]   # the real show path: back to the active timer rate
        live=focus[focus.index('static bool phone_linked(void)'):focus.index('\nvoid fm_relayout(unsigned rows)')]   # TMG8 live tile state: the production gatherers over stubbed services
        legacy=focus[focus.index('static void hide_legacy(void *app)'):focus.index('\nstatic void deleted(')]   # the real stock-row hiding fm_sync calls
        plain=focus[focus.index('static TNNavSlot *slot(void *a)'):focus.index('\n/* Hides stock')]   # the real slot(), detail() and fm_menu_plain(): an unarmed menu is busy, never plain
        assert plain.count('static bool detail(')==1 and plain.count('bool fm_menu_plain(')==1,'focus_menu_native.c: slot(), detail() and fm_menu_plain() must precede hide_legacy'
        ten='-DTD_STOCK_10722=1' in base
        if ten:   # 1.0.7.22: the whole controller, from slot() to fm_destroy, as one slice
            region=focus[focus.index('static TNNavSlot *slot(void *a)'):focus.index('\n/* Knob step state')]
            for name in ('static const FMListLayout layout=','void fm_list_changing(void *app)','static void tick(void *t)','static bool room(void)','static void line_sync(void *app)','static void line_tick(void *t)','void fm_relayout(unsigned rows)','void fm_sync(void *app)','void fm_show(void *app)','void fm_hide(void *app)'):
                assert region.count(name)==1,'focus_menu_native.c: want one %s in the slot()..fm_destroy slice'%name
            assert region.count('void fm_destroy(void *app)')==2,'focus_menu_native.c: want the 1.0.7.22 and the 1.0.6.11 fm_destroy in the slice'
            (out/'focus_native_sync.inc').write_text('#include "common-v1/menu_wheel.h"\n#include "focus-v1/tile_state.h"\n#include "focus-v1/tile_picture.h"\n#include "focus-v1/menu_line.h"\n'+control+'\n'+region+'\n')
        else:
            (out/'focus_native_sync.inc').write_text('#include "common-v1/menu_wheel.h"\n#include "focus-v1/tile_state.h"\n'+control+'\n'+plain+'\n'+legacy+'\n'+live+'\n'+sync+'\n'+show+'\n')
        menu=(FW/'src/music-runtime-v1/menu10.c').read_text()
        for name,text in (('focus_menu_native.c',focus),('menu10.c',menu)):
            assert text.count(TAIL)==1 and text.count('M8NativeTail *tail(')==1,name+': tail() must be exactly '+TAIL
            assert 'TIO_STOCK_MENU_BYTES' not in text,name+': reaches the tail without the canary check of menu9.h'
        lifecycle=menu[menu.index('void m8_hook_hide(void *app)'):menu.index('\nvoid m8_hook_wheel(void *app')]
        event=menu[menu.index('bool m8_hook_event(void *app,void *event)'):menu.index('\nvoid tio_hook_file(')]
        if ten:   # 1.0.7.22: stock launches by id through m8_hook_launch_id; the records reader and m8_page_up it and the event hook use
            reader=menu[menu.index('static M8Records *records(void *app)'):menu.index("\n/* Call sites of stock's record builder")]
            tile=menu[menu.index('void m8_hook_tile(void *app,int i)'):menu.index("\n/* Entry of stock's label key")]
            launch=menu[menu.index('bool m8_hook_launch_id(const char *id)'):menu.index("\n/* Entry of stock's knob listener")]
            (out/'menu_lifecycle.inc').write_text(reader+'\n'+tile+'\n'+launch+'\n'+lifecycle+'\n'+event+'\n')
        else:
            (out/'menu_lifecycle.inc').write_text(lifecycle+'\n'+event+'\n')
        objects=[]
        for path in MODULE:   # the same base flags as the models: one tile model on both sides of the link
            obj=out/(Path(path).stem+'.o')
            subprocess.run([*CC,*base,'-I',str(out),'-I',str(FW/'src'),'-c',str(FW/path),'-o',str(obj)],check=True)
            objects.append(obj)
        for name,extra in [('native_ui_test',objects),('native_lifecycle_test',[])]:
            exe=out/name
            subprocess.run([*CC,*base,'-I',str(out),'-I',str(FW/'src'),str(FW/'tests'/(name+'.c')),*[str(o) for o in extra],'-o',str(exe)],check=True)
            subprocess.run([str(exe)],check=True)
        if ten:   # the line under the app: each mutant compiles and must fail native_ui_test
            inc,head=(out/'focus_native_sync.inc').read_text(),(FW/'src/focus-v1/menu_line.h').read_text()
            mutants=(('',0,'static void line_tick(','static void line_tick('),   # unchanged: the way the mutants are built passes
                     ('the drawn place not looked at',1,'drawn>-.02f&&drawn<.02f&&','(void)drawn,'),
                     ("the knob's sum not looked at",1,'&&sum>-.02f&&sum<.02f?','&&((void)sum,1)?'),
                     ('the index not checked against the list',1,'if(i<0||i>=n)return -1;','(void)n;'),
                     ('a page over the list not looked at',0,'fm_menu_plain(app)?ml_tile(app):-1','ml_tile(app)'),
                     ('the renderer not asked',0,'if(!w.idle(w.ctx))return;',''),
                     ('a sleeping panel drawn on',0,'if(!s||!s->line_timer||!focus_screen_on())return;','if(!s||!s->line_timer)return;'),
                     ('the pointer kept when stock clears the root',0,'s->line_label=NULL;}\nstatic void line_close','(void)s;}\nstatic void line_close'),
                     ('the label kept without its DELETE event',0,'{m8_native_api.delete_root(o);return;}   /* its','{}   /* its'),
                     ('an empty line left standing',0,'m8_native_api.hidden(s->line_label,true);return;}','(void)0;return;}'),
                     ('the same text set again',0,'if(strcmp(tio_lv_label_get_text(s->line_label),st.line)){','if(1){'),
                     ('a shown label shown again',0,'if(native_has_flag(s->line_label,TIO_STOCK_OBJ_FLAG_HIDDEN))m8_native_api.hidden(s->line_label,false);','m8_native_api.hidden(s->line_label,false);'),
                     ('the timer left running',0,'if(timer)stream_timer_delete(timer);','(void)timer;'),
                     ('the label left on the root',0,'if(label)m8_native_api.delete_root(label);','(void)label;'),
                     ("another menu's timer goes on",0,'if(slot(app)!=s){line_close(s);return;}','(void)s;'),
                     ('a second timer',0,'if(!s->line_timer)s->line_timer=','if(1)s->line_timer='),
                     ('the line left when the grid comes',0,'line_open(app);return;}\n line_close(s);','line_open(app);return;}'),
                     ('the line left when the menu goes',0,'TNNavSlot *s=slot(app);if(s)line_close(s);FMControl','TNNavSlot *s=slot(app);FMControl'),
                     ('the line left when the list hides',0,' if(s)line_close(s);\n',''),
                     ('no line after the change from the grid',0,'if(rows==TML_CAROUSEL)fm_destroy(app);relayout_show(app,rows);return;','if(rows==TML_CAROUSEL)fm_destroy(app);else relayout_show(app,rows);return;'),
                     ('no line after a change under a page or on a dark panel',0,'if(rows==TML_CAROUSEL?!native_has_flag(root,TIO_STOCK_OBJ_FLAG_HIDDEN):fm_menu_plain(app))fm_show(app);','(void)rows;if(fm_menu_plain(app))fm_show(app);'),
                     ('no line after a change under a page when the grid had no controller',0,'if(tail(app))relayout_show(app,rows);','if(tail(app)&&fm_menu_plain(app))relayout_show(app,rows);'),
                     ('a timer for a hidden list',0,'if(rows==TML_CAROUSEL?!native_has_flag(root,TIO_STOCK_OBJ_FLAG_HIDDEN):','if(rows==TML_CAROUSEL?true:'),
                     ('the knob does not ask for the line',0,' line_sync(app);\n if(!c||',' if(!c||'))
            for n,(label,header,old,new) in enumerate(mutants):
                text=head if header else inc;assert text.count(old)==1,'the line under the app: want one %r'%old
                mdir=out/('line-mutant-%d'%n);(mdir/'focus-v1').mkdir(parents=True,exist_ok=True)
                text=text.replace(old,new).replace('#include "../','#include "') if header else text.replace(old,new)
                (mdir/'focus-v1/menu_line.h').write_text(text if header else head.replace('#include "../','#include "'))
                (mdir/'focus_native_sync.inc').write_text(inc if header else text);exe=mdir/'native_ui_test'
                subprocess.run([*CC,*base,'-I',str(mdir),'-I',str(FW/'src'),str(FW/'tests'/'native_ui_test.c'),*[str(o) for o in objects],'-o',str(exe)],check=True)
                assert (subprocess.run([str(exe)],capture_output=True).returncode!=0)==bool(label),'native_ui_test passes with %s'%label if label else 'the unchanged copy fails'
            print('PASS mutants of the line under the app: native_ui_test fails with '+'; '.join(m[0] for m in mutants if m[0]))
        if ten:   # m8_hook_tile: each mutant compiles and must fail native_lifecycle_test
            good=(out/'menu_lifecycle.inc').read_text()
            read='void *image=ptr((uint8_t *)ptr(app,TIO_STOCK_MENU_TILE_BEGIN)+(size_t)i*TIO_STOCK_MENU_TILE_BYTES,TIO_STOCK_MENU_TILE_IMAGE);'
            mutants=(("the tile's object taken for its picture",((read,read.replace('TILE_IMAGE','TILE_OBJ')),)),
                     ("the tile read before stock's builder runs",((read,''),('stock_tile(app,i);if(','void *image=NULL;if(i>=0)image='+read[len('void *image='):]+'stock_tile(app,i);if('))),
                     ('the tile id taken for the icon row',(('fm_icon_row((unsigned)k)','(unsigned)k'),)),
                     ('an app without a drawing not left alone',(('if(row==FM_ART_NONE)return;',''),)),
                     ('the picture at x 0',(('native_align(image,1,21,0)','native_align(image,1,0,0)'),)))
            for n,(label,changes) in enumerate(mutants):
                text=good
                for old,new in changes:
                    assert text.count(old)==1,'menu10.c m8_hook_tile: want one %r'%old
                    text=text.replace(old,new)
                mdir=out/('tile-mutant-%d'%n);mdir.mkdir(exist_ok=True);(mdir/'menu_lifecycle.inc').write_text(text)
                exe=mdir/'native_lifecycle_test'
                subprocess.run([*CC,*base,'-I',str(mdir),'-I',str(FW/'src'),str(FW/'tests'/'native_lifecycle_test.c'),'-o',str(exe)],check=True)
                assert subprocess.run([str(exe)],capture_output=True).returncode!=0,'native_lifecycle_test passes with %s'%label
            print('PASS m8_hook_tile mutants: native_lifecycle_test fails with %s'%' and with '.join(label for label,_c in mutants))
if __name__=='__main__':main()
