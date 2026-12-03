"""Assert the real injected UI report and the preview shot matrix.

Every screen is shot in the same matrix (preview/shoot.sh):
  EN and ZH-Hans x light and dark at the default text size, plus one accessibility
  content-size pass (EN, light).  Stems are <screen>-<lang>-<appearance> and
  <screen>-en-light-ax.  Each report records the interface style and content-size
  category the process actually rendered with, so a shot cannot pass on a simulator
  that ignored the requested setting.
"""
from pathlib import Path
import hashlib,json,re,sys

LANGS=('en','zh-Hans')
APPEARANCES=('light','dark')
STANDARD_SIZE='UICTContentSizeCategoryL'
AX_SIZE='UICTContentSizeCategoryAccessibilityXXXL'
KNOB_STEP_SCREENS=('knob-tmg9','knob-tmg9-confirmed','knob-tmg9-failed','knob-tmg9-sending','knob-tmg9-left','knob-tmg8')
TABLE_SCREENS=('tiles','runtime','knob')
# Screens whose navigation title is localized today; the others only assert the process language.
BENCH_SCREENS=('push-testBench','bench-lyrics','bench-song','bench-card','bench-timer')
# The Glasses lock page with canned glasses (docs/lock-design.md §4): screen -> (phase, switch on, the card's action id or None,
# wrong tries). lock-saved and lock-failed set After folding to 10 min on the page; lock-unread has glasses that never answer.
LOCK_SCREENS={'lock-off':('off',False,None,0),'lock-unlocked':('unlocked',True,'lock-lock-now',0),'lock-locked':('locked',True,'lock-unlock',0),'lock-wrong':('locked',True,'lock-unlock',3),
              'lock-saved':('unlocked',True,'lock-lock-now',0),'lock-failed':('unlocked',True,'lock-lock-now',0),'lock-unread':('unknown',False,'lock-read',0)}
# A timer chosen on the page: screen -> (the value After folding shows, the state it says, the fold time the card names).
LOCK_SAVES={'lock-saved':(10,'saved',10),'lock-failed':(10,'notSaved',5)}
# The explanation page (device feedback 5: the hub row is always there): screen -> the reason shown.
LOCK_UNAVAILABLE={'lock-unsupported':'unsupported','lock-none':'connect'}
# The Battery page with canned glasses (docs/battery-design.md §5): screen -> the sides that show values.
BATTERY_SCREENS={'battery-ok':('left','right'),'battery-right-unreadable':('left',),'battery-tmg18':('left','right')}
BATTERY_UNAVAILABLE=('battery-unsupported',)
BATTERY_HOLD=('battery-holding',)   # TMG19 glasses during a 10 s hold (docs/battery-design.md §7)
BATTERY_LOG=('battery-recording',)   # C29: the battery log recording, one sample taken
BATTERY_LIMIT=('battery-limit',)   # C30: TMG20 glasses holding both sides at the 80 % charge limit
# The shared building blocks of the new phone structure (TIOKit.h) on canned data (PreviewFixtures.m, TIOPreviewKitController).
KIT_SCREENS=('kit-home','kit-settings','kit-choice','kit-form')
# The Turbo pages (Addon.m TIOPanel on ResearchCatalog.m) as the preview builds them (MapKit, image lab and display phone on;
# no Apple AI, no wire log): screen -> [(English group title, Chinese group title, row ids)]. Home's tiles are in its header,
# and Home has no group under them: Transcript cleanup and Lifelog are on the Recordings page.
HUB_PAGES={
 'hub':[],
 'hub-running':[],   # Home during a trip and a focus timer (PreviewFixtures.m TIOPreviewStartTrip)
 'glasses':[('Firmware','固件',['experimentalOTA']),('On the glasses','眼镜上',['menuLayout','dashboardEditor','developerApps','glassesLanguage']),
            ('Protect','保护',['glassesLock','glassesBattery'])],
 'settings':[('Assistant','助手',['mode','api','search','knowledge','aboutMe']),('Voice','语音',['tts','ttsSpeed','exit']),
             ('Privacy and data','隐私与数据',['capture','history','archive']),('App','应用',['language','tray']),('','',['about','developer'])],
 'developer':[('Logs','日志',['glassesLog','sensorLog']),('Status','状态',['status','languageStatus','diagnosticsRuntime','tools','prompt','cameraCounters']),
              ('Tests','测试',['testReplies','ttsTest','todoTest']),
              ('Labs','实验室',['testBench','displayPhone','imageRXLab','clenchLab','dashboardCard','a2ui','subtitleHUD']),('Tools','工具',['featureCodes'])]}
HUB_TILES=['navigation','camera','focus','music','localTranslation','recordings']
HUB_SWITCHES={'tts','capture','tray','testReplies'}
# Home's strips and tray badge for the preview's trip: Coit Tower, 11 minutes left; the focus timer has no End.
HUB_RUNNING={'en':{'trip':'Navigating to Coit Tower','end':'End','running':'Running','focus':'Focus timer','captions':'Live captions',
                   'badge':'11 min','turbo':'TurboIO, navigating, 11 minutes left'},
             'zh-Hans':{'trip':'正在导航前往Coit Tower','end':'结束','running':'运行中','focus':'专注计时','captions':'实时字幕',
                        'badge':'11 分钟','turbo':'TurboIO，正在导航，剩余 11 分钟'}}
HUB_ACTIONS={'ttsTest','archive'}
# Values the preview's state fixes: no glasses, the language setting on automatic, an empty conversation memory.
HUB_VALUES={'en':{'language':'Automatic','glassesLanguage':'Not synced','history':'0 of 50','exit':'Not on this version'},
            'zh-Hans':{'language':'自动','glassesLanguage':'未同步','history':'0 / 50','exit':'此版本不可用'}}
LOCALIZED_TITLE=('tiles','layout','layout-tmg7','layout-failed','layout-unread','runtime','knob','captions')+KNOB_STEP_SCREENS+BENCH_SCREENS+tuple(LOCK_SCREENS)+tuple(LOCK_UNAVAILABLE)+tuple(BATTERY_SCREENS)+BATTERY_UNAVAILABLE+BATTERY_HOLD+BATTERY_LOG+BATTERY_LIMIT+KIT_SCREENS[1:]+('glasses','settings','developer')
LOCALIZED_TITLE+=('push-api','push-api-saved','push-search','push-search-saved','push-aboutMe','push-aboutMe-saved')   # the form pages (FORM_PAGES below)
# Glasses › Menu and wheel (MenuLayoutUI.m) with canned glasses: TMG8 (carousel stored), older glasses (three rows, Carousel disabled),
# a refused layout, a layout read that could not be sent, and the wheel step fixtures.
LAYOUT_SCREENS=('layout','layout-tmg7','layout-failed','layout-unread')+KNOB_STEP_SCREENS
SEGMENTS={'en':['Carousel','2 rows','3 rows'],'zh-Hans':['轮播','两排','三排']}
PANELS={'nav':'TIOMapKitNavigationPanel','nav-active':'TIOMapKitNavigationPanel','captions':'TIOAppleCaptionPanel'}
# The captions fixture runs with glasses sync on: the privacy pill says the caption text goes to the glasses.
CAPTION_PRIVACY={'en':'Text goes to the glasses','zh-Hans':'文字会发送到眼镜'}
# Settings › Knowledge & agents (KnowledgeUI.m): knowledge-agent is its Agent list, open over it; knowledge-legacy is the page
# with an agent an earlier build let the user pick (Hermes), which has no executor. Only Codex can be chosen.
KNOWLEDGE_SCREENS=('knowledge-agent','knowledge-legacy')
KNOWLEDGE_WORDS={'en':{'page':'Knowledge & agents','reason':'Not connected','legacy':'Hermes, Not connected'},
                 'zh-Hans':{'page':'知识库与 Agent','reason':'未接入','legacy':'Hermes, 未接入'}}
KNOWLEDGE_AGENTS=['Codex','Claude Code','Hermes','WorkBuddy','OpenClaw']
# The Recordings page (RecordingExportsUI.m): screen -> (segment shown, canned files). push-recordings opens it from Home as
# its tile does (no files in the preview); the others push it with PreviewFixtures.m's canned lists. 'busy': Lifelog shown
# while an audio copy is still being made, its saved list not read yet.
RECORDINGS_SCREENS={'push-recordings':(0,False),'recordings-text':(1,False),'recordings-lifelog':(2,False),'recordings-files':(0,True),'recordings-lifelog-files':(2,True),
                    'recordings-lifelog-busy':(2,'busy')}
REC_WORDS={'en':{'title':'Recordings','segments':['Audio','Text','Lifelog'],'noAudio':'No audio yet','text':'Import a transcript','import':'Import TXT or MD',
                 'groups':['Text','Audio'],'saved':'Saved audio','savedText':'Saved text','save':'Save audio','unavailable':'Not on this version',
                 'stopped':'Lifelog is not running','noSaved':'No saved audio','files':['Team sync.m4a','Interview with Dana.mp3'],'copy':'copy'},
           'zh-Hans':{'title':'录音','segments':['音频','文字','全天智记'],'noAudio':'还没有音频','text':'导入转写文字','import':'导入 TXT 或 MD',
                 'groups':['文字','音频'],'saved':'已保存音频','savedText':'已保存文字','save':'保存音频','unavailable':'此版本不可用',
                 'stopped':'全天智记未运行','noSaved':'没有已保存的音频','files':['周会.m4a','采访记录.mp3'],'copy':'副本'}}
# Navigation: the settings are Options rows that show their state (both fixtures choose Live), and the ⋯ menu holds actions only.
NAV_WORDS={'en':{'header':'Options','footer':'The trip keeps running when you leave this page.','position':'Position','live':'Live','roads':'Nearby roads',
                 'display':'Keep glasses display on','on':'On','off':'Off','reconnect':'Reconnect glasses','steps':'Route steps','about':'About background guidance'},
           'zh-Hans':{'header':'选项','footer':'离开本页后，行程仍会继续。','position':'位置','live':'实时','roads':'周边道路',
                      'display':'眼镜屏幕常亮','on':'开','off':'关','reconnect':'重新连接眼镜','steps':'路线步骤','about':'关于后台导航'}}

def han(s):return any('㐀'<=c<='鿿' for c in s)
def matrix():
    """(suffix, language, appearance, content-size category) for every shot of a screen."""
    cells=[('-'+lang+'-'+look,lang,look,STANDARD_SIZE) for look in APPEARANCES for lang in LANGS]
    return cells+[('-en-light-ax','en','light',AX_SIZE)]
def check_table(screen,report,lang,stem,size):
    sections=report['sections'];text=' '.join([report['screen']]+[s['title'] for s in sections]+[str(r[k]) for s in sections for r in s['rows'] for k in ('title','status')])
    assert 'tmg4.' not in text,'untranslated key in '+str(stem)
    if screen=='tiles':
        assert not report['editing'] or report['selectionWhileEditing'],'tile actions are unselectable while reordering'
        assert len(sections)==3 and len(sections[0]['rows'])==7 and not any(r['movable'] for r in sections[0]['rows'])
        custom=sections[1]['rows'];assert len(custom)==6 and all(r['movable'] for r in custom)
        assert all(r["editingSwitch"] for r in custom if r["switchOn"] is not None),"editing mode hid visibility controls"
        # At accessibility sizes the rows legitimately scroll past the first screen.
        assert size==AX_SIZE or all(r["rendered"] for r in custom),"custom tile fixture must be visible"
        switches=[r['switchOn'] for r in custom if r['switchOn'] is not None];assert len(switches)==5 and switches.count(False)==2 and switches.count(True)==3
        assert custom[0]['switchOn'] is None and custom[0]['accessory']==3,'Camera must stay visible in reversed fixture'
        assert {r['id'] for r in sections[2]['rows']}=={'tiles-read','tiles-save','tiles-reset'}
        # The order was read, so Save is offered with Read and Restore (tiles-unread pins the other side).
        assert all(r['enabled'] for r in sections[2]['rows']),'Save, Read and Restore once the order was read in '+str(stem)
    else:
        # Status, calibration, capture, resources, integrity. The wheel step moved to Glasses › Menu and wheel (check_layout).
        assert len(sections)==5 and len(sections[0]['rows'])==8 and len(sections[1]['rows'])==5,'section shape in '+str(stem)
        assert {r['id'] for r in sections[1]['rows'][2:]}=={'knob-start','knob-finish','knob-cancel'}
        if screen=='knob':assert '4800' in sections[1]['rows'][1]['status'],'completed one-turn fixture missing'
        assert not any(r['id'].startswith('knob-step') for s in sections for r in s['rows']),'the wheel step is still on the runtime page in '+str(stem)
        # The fixture's older TMG4-style glasses, and the D they report in the status rows.
        assert 'TMG4' in sections[0]['rows'][1]['status'] and '4'*8 in sections[0]['rows'][1]['status'],'wrong fixture glasses in '+str(stem)
        assert '600' in sections[0]['rows'][6]['status'],'the status detent row must show the reported D in '+str(stem)
        text=' '.join(s['footer'] for s in sections)
        assert 'tmg8.' not in text and 'tmg9.' not in text,'untranslated key in '+str(stem)
# Glasses › Menu and wheel with each canned glasses (MenuLayoutUI.m TIOMenuLayoutPreviewController):
#   screen -> (selected layout, Carousel enabled, layout save line, wheel step)
#   wheel step: ('off', items per turn of the fixed D), ('unread',) when no status was read, or ('on', stepper value, items per turn,
#   save state, stepper enabled)
MENU_FIXTURES={'layout':(0,True,None,('off','6.7')),'layout-tmg7':(2,False,None,('off','3.3')),
    'layout-failed':(0,True,'notSaved',('off','6.7')),'layout-unread':(2,False,'notRead',('unread',)),'knob-tmg8':(0,True,None,('off','6.7')),
    'knob-tmg9':(0,True,None,('on',400,'5.0',None,True)),'knob-tmg9-confirmed':(0,True,None,('on',450,'4.4','saved',True)),
    'knob-tmg9-failed':(0,True,None,('on',450,'4.4','notSaved',True)),'knob-tmg9-sending':(0,True,None,('on',450,'4.4','sending',False)),
    # 450 tapped and the page left before the tap settled: the page opened in its place reads 450 from the glasses, so the tap was sent on leaving.
    'knob-tmg9-left':(0,True,None,('on',450,'4.4',None,True))}
MENU_WORDS={'en':{'layout':'Layout','wheel':'Wheel','tiles':'Tiles','step':'Wheel step','items':'items per turn','footer':'Smaller steps move the menu faster.','needs':'Needs TMG9',
                  'unread':'Not read yet','tileRow':'Tile order and visibility','saved':'Saved on the glasses','notSaved':'Not saved','sending':'Sending…','notRead':'Not read'},
    'zh-Hans':{'layout':'布局','wheel':'滚轮','tiles':'入口','step':'滚轮步长','items':'每圈约','footer':'步长越小，菜单移动越快。','needs':'需要 TMG9',
               'unread':'尚未读取','tileRow':'入口顺序与显示','saved':'已保存到眼镜','notSaved':'未保存','sending':'正在发送…','notRead':'未能读取'}}
def check_layout(screen,report,lang,stem,size):
    """The lens preview, the layout segments with their save line, the wheel step as one setting row and the tile order row. The first two
    rows are on screen at every size; at the accessibility size the wheel row's Retry may be below the fold, so it is checked when present."""
    selected,carousel,line,wheel=MENU_FIXTURES[screen];w=MENU_WORDS[lang];tag=' in '+str(stem);sections=report['sections']
    facts=report['layout'];kit={};[kit.setdefault(f['id'],[]).append(f) for f in report['kit']]
    assert report['controllerClass']=='TIOMenuLayoutUI','not the Menu and wheel page'+tag+': '+report['controllerClass']
    assert [[r['id'] for r in s['rows']] for s in sections]==[['layout-lens'],['layout-choice'],['knob-step'],['layout-tiles']],'rows'+tag
    assert [s['title'] for s in sections]==['',w['layout'],w['wheel'],w['tiles']],'group titles'+tag+': '+str([s['title'] for s in sections])
    assert 'segments' in facts and 'preview' in facts,'no layout segments or lens preview on screen'+tag
    segments=facts['segments']
    assert [x['title'] for x in segments]==SEGMENTS[lang],'segment titles'+tag+': '+str([x['title'] for x in segments])
    assert [bool(x['selected']) for x in segments]==[i==selected for i in range(3)],'wrong selected layout'+tag
    assert [bool(x['enabled']) for x in segments]==[carousel,True,True],'Carousel must be enabled only for TMG8 glasses'+tag
    assert facts['previewIsElement'] and facts['preview'].strip(),'lens preview must be one VoiceOver element'+tag
    assert SEGMENTS[lang][selected] in facts['preview'],'preview summary does not name the layout'+tag
    # The layout footer says only why Carousel cannot be chosen; what each layout does is behind the page's (i).
    footer=facts.get('footer','')
    if carousel:assert footer=='','no layout footer while Carousel can be chosen'+tag+': '+footer
    else:
        # The version is named once a status sample told it; before that the footnote names only what Carousel needs.
        unread=wheel[0]=='unread'
        assert 'TMG8' in footer and (('TMG6' not in footer and 'TMG7' not in footer) if unread else ('TMG6' in footer and 'TMG7' in footer)),'older glasses footnote must name TMG8 and the version they run'+tag+': '+footer
        assert (han(footer) if lang=='zh-Hans' else not han(footer)),'footnote language'+tag
    assert sections[2]['footer']==w['footer'],'wheel footer'+tag+': '+sections[2]['footer']
    # The layout's save line under the segments: one element that names the layout and its state; Retry only when not saved or not read.
    assert 'layout-save' in kit and 'layout-retry' in kit,'no layout save line'+tag
    save,retry=kit['layout-save'][0],kit['layout-retry'][0]
    assert save['hidden']==(line is None),'layout save line'+tag
    if line:assert save['element'] and save['label']==w['layout']+', '+w[line],'layout save line words'+tag+': '+save['label']
    assert retry['hidden']==(line is None),'layout Retry'+tag
    # The wheel step: one row whose element reads title, items per turn, then value and state.
    r=sections[2]['rows'][0];label=r.get('axLabel','')
    if wheel[0]=='unread':
        # No status sample: nothing to compute items per turn from, and the value says why the row cannot be used.
        assert label==w['step'] and r['enabled'] is False and r['axDimmed']==1 and r['stepperValue'] is None and r['axValue']==w['unread'],'unread wheel step'+tag+': '+label+' / '+r.get('axValue','')
    else:assert label.startswith(w['step']) and w['items'] in label,'wheel row label'+tag+': '+label
    if wheel[0]=='unread':pass
    elif wheel[0]=='off':
        items=wheel[1]
        assert items in label,'items per turn of the fixed step'+tag+': '+label
        assert r['enabled'] is False and r['axDimmed']==1 and r['stepperValue'] is None and r['axValue']==w['needs'],'the wheel step needs TMG9 on these glasses'+tag+': '+r.get('axValue','')
    else:
        _,value,items,state,enabled=wheel
        assert items in label,'items per turn of the shown step'+tag+': '+label
        assert r['stepperValue']==value and 300<=r['stepperValue']<=600 and r['stepperValue']%50==0,'stepper value'+tag+': '+str(r['stepperValue'])
        assert r['stepperEnabled']==enabled and r['axAdjustable']==1 and r['axDimmed']==(0 if enabled else 1),'stepper live except while sending'+tag
        assert r['axValue']==', '.join([str(value)]+([w[state]] if state else [])),'wheel value and state'+tag+': '+r['axValue']
        # At the accessibility size the wheel row is below the fold: the table keeps its cell hidden there, so Retry can only be counted
        # at the standard size; at the accessibility size no Retry may show unless the step is not saved.
        shown=[f for f in kit.get('kit-row-retry',[]) if not f['hidden']]
        if size==STANDARD_SIZE:assert len(shown)==(1 if state=='notSaved' else 0),'Retry only when the step is not saved'+tag
        else:assert len(shown)<=(1 if state=='notSaved' else 0),'Retry only when the step is not saved'+tag
    tiles=sections[3]['rows'][0]
    assert tiles['axLabel']==w['tileRow'] and tiles['accessory']==1 and tiles['axButton']==1 and tiles['enabled'],'tile order row'+tag
    text=' '.join([report['screen'],footer,facts.get('preview','')]+[s['title']+' '+s['footer'] for s in sections]+[str(r.get(k) or '') for s in sections for r in s['rows'] for k in ('title','status','axLabel','axValue')])
    assert not re.search(r'\b(tmg[0-9]|menu|kit|hub)\.[a-zA-Z]',text),'untranslated key'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text)),'page language'+tag
def check_bench(screen,report,lang,stem,size):
    """The Glasses test bench: eleven sections of demo-data rows, the fixtures behind them and nothing untranslated."""
    sections=report['sections'];ids=[[r['id'] for r in s['rows']] for s in sections]
    assert report['controllerClass']=='TIOGlassesTestBench','not the test bench in '+str(stem)+': '+report['controllerClass']
    assert len(sections)==11,'bench sections in '+str(stem)+': '+str(len(sections))
    assert ids[0]==['bench-demo'],'the demo-data label must be the first row: '+str(stem)
    assert ids[1]==['bench-lyric-'+x for x in ('en3','en4','en4s','en5','enell','ennext','zh3','zh4')],'lyric fixtures in '+str(stem)
    assert ids[2]==['bench-song-show','bench-song-playing','bench-song-position','bench-song-stop','bench-song-status'],'song rows in '+str(stem)
    assert ids[3]==['bench-card-preset-typical','bench-card-preset-three100','bench-card-preset-empty'],'card presets in '+str(stem)
    assert ids[4]==['bench-card-weekly','bench-card-claude5h','bench-card-claudeWeek'] and ids[5]==['bench-card-ramFree','bench-card-ramTotal'] and ids[6]==['bench-card-diskFree','bench-card-diskTotal'] and ids[7]==['bench-card-icon1','bench-card-icon2','bench-card-icon3'],'the ten card values in '+str(stem)
    assert ids[8]==['bench-card-text','bench-card-send','bench-card-remove','bench-card-status'],'card actions in '+str(stem)
    assert ids[9]==['bench-timer-start','bench-timer-pause','bench-timer-stop','bench-timer-status'],'timer rows in '+str(stem)
    assert ids[10]==['bench-note-tile','bench-note-camera','bench-note-route'],'on-glasses notes in '+str(stem)
    rows=[r for s in sections for r in s['rows']]
    assert all(r['enabled'] for r in rows),'a bench row is unselectable (no firmware stage in the preview): '+str(stem)
    text=' '.join([report['screen']]+[s['title'] for s in sections]+[str(r[k]) for r in rows for k in ('title','status')])
    assert 'bench.' not in text and 'tmg8.' not in text,'untranslated key in '+str(stem)
    demo=rows[0];assert ('demo' in demo['title'].lower() if lang=='en' else '演示' in demo['title']),'demo-data label in '+str(stem)
    # The preview card: "typical" everywhere except bench-card, which loads "three 100%". The card text row carries the wire text and its size.
    card={r['id']:r for r in rows};want='TDC1;100;100;100;375;1280;1400;2000;0;1;2' if screen=='bench-card' else 'TDC1;99;90;85;375;1280;1400;2000;0;1;2'
    assert card['bench-card-text']['title']==want and ('120' in card['bench-card-text']['status']),'card text in '+str(stem)+': '+card['bench-card-text']['title']
    selected=[r['id'] for r in rows if r['id'].startswith('bench-card-preset-') and r['accessory']==3]
    assert selected==['bench-card-preset-'+('three100' if screen=='bench-card' else 'typical')],'selected preset in '+str(stem)+': '+str(selected)
    assert card['bench-card-weekly']['status']==('100%' if screen=='bench-card' else '99%'),'weekly value in '+str(stem)
    assert card['bench-card-ramFree']['status']=='37.5 GB' and card['bench-card-diskFree']['status']=='1.4 TB','units in '+str(stem)
    if screen=='bench-song':
        assert card['bench-song-playing']['switchOn'] is True and '1:05' in card['bench-song-position']['status'] and '4:00' in card['bench-song-position']['status'],'song state in '+str(stem)
    else:
        assert card['bench-song-playing']['switchOn'] is False and '0:00' in card['bench-song-position']['status'],'song state in '+str(stem)
    # Fixture text reaches the screen in both languages: the Chinese lyric previews are Chinese whatever the phone's language.
    assert han(card['bench-lyric-zh3']['status']) and not han(card['bench-lyric-en3']['status']),'lyric previews in '+str(stem)
    assert (han(card['bench-note-tile']['status']) if lang=='zh-Hans' else not han(card['bench-note-tile']['status'])),'note language in '+str(stem)
    assert '30' in card['bench-note-tile']['status'] and ('Live view' in card['bench-note-camera']['status'] or '实时取景' in card['bench-note-camera']['status']),'on-screen notes in '+str(stem)
    assert not card['bench-note-route']['status'].strip()=='' ,'route note in '+str(stem)
LOCK_WORDS={'en':{'off':'Off','unlocked':'Unlocked','locked':'Locked','unknown':'Not read yet','wrong':'wrong tries since last unlock','footer':'can always unlock them',
                  'always':'This phone can always unlock the glasses.','group':'Lock','idle':'Also while worn','min':'%d min','folding':'Locks %d min after folding',
                  'offLine':'do not ask for a PIN','lock-unlock':'Unlock glasses','lock-lock-now':'Lock now','lock-read':'Read again','dismiss':'Dismiss',
                  'saved':'Saved on the glasses','notSaved':'Not saved','storage':'could not save the setting','noReply':'did not answer'},
    'zh-Hans':{'off':'关闭','unlocked':'已解锁','locked':'已锁定','unknown':'尚未读取','wrong':'上次解锁后输错','footer':'始终可以解锁眼镜',
               'always':'这部手机始终可以解锁眼镜。','group':'锁定','idle':'佩戴时也计时','min':'%d 分钟','folding':'折叠 %d 分钟后锁定',
               'offLine':'不会要求输入 PIN','lock-unlock':'解锁眼镜','lock-lock-now':'立即锁定','lock-read':'重新读取','dismiss':'知道了',
               'saved':'已保存到眼镜','notSaved':'未保存','storage':'眼镜无法保存设置','noReply':'眼镜没有回应'}}
LOCK_REASONS={'en':{'unsupported':'do not have the lock','connect':'Connect the glasses'},'zh-Hans':{'unsupported':'没有锁定功能','connect':'请连接眼镜'}}
def check_lock_unavailable(screen,report,lang,stem):
    tag=' in '+str(stem);rows=[r for s in report['sections'] for r in s['rows']];footer=' '.join(s['footer'] for s in report['sections'])
    assert not rows,'no controls on the explanation page'+tag
    assert not re.search(r'\block\.[a-z]',footer) and LOCK_REASONS[lang][LOCK_UNAVAILABLE[screen]] in footer and LOCK_WORDS[lang]['footer'] in footer,'explanation'+tag+': '+footer
    assert (han(footer) if lang=='zh-Hans' else not han(footer)),'page language'+tag
def check_lock(screen,report,lang,stem,size):
    """The Glasses lock page (S4): one state card with the state, its one action and what the card's last action did, then one
    group with the feature switch and, while it is on, the two timers and Change PIN; a timer that was changed says where the
    change is, and only that row does."""
    phase,on,action,wrong=LOCK_SCREENS[screen];w=LOCK_WORDS[lang];tag=' in '+str(stem);sections=report['sections']
    rows={r['id']:r for s in sections for r in s['rows']};facts={};[facts.setdefault(f['id'],f) for f in report['kit']]
    text=' '.join(str(r.get(k) or '') for r in rows.values() for k in ('title','status','axLabel','axValue'))+' '+' '.join(s['title']+' '+s['footer'] for s in sections)+' '+\
         ' '.join(str(f.get('label') or '') for f in report['kit'] if f['id'].startswith('lock-'))
    assert 'lock.' not in text and 'hub.row.' not in text and not re.search(r'\bkit\.[a-z]',text),'untranslated key'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text)),'page language'+tag
    # The card: its words are one element that starts with the state; its one action is a labelled button at least 44 pt tall.
    card=facts.get('lock-card');assert card and card['element'] and not card['hidden'],'state card'+tag
    label=card['label'];assert label.startswith(w[phase]),'card state'+tag+': '+label
    if wrong:assert str(wrong) in label and w['wrong'] in label,'wrong tries on the card'+tag+': '+label
    else:assert w['wrong'] not in label,'no wrong tries'+tag+': '+label
    shown=[i for i in ('lock-read','lock-unlock','lock-lock-now') if i in facts and not facts[i]['hidden']]
    assert shown==([action] if action else []),'card action'+tag+': '+str(shown)
    if action:
        b=facts[action];assert b['label']==w[action] and b['element'] and b['button'] and b['enabled'] and b['frame'][3]>=44,'card action button'+tag+': '+str(b)
    dismiss=facts.get('lock-dismiss');assert bool(dismiss and not dismiss['hidden'])==bool(wrong),'Dismiss goes with the wrong tries'+tag
    if wrong:assert dismiss['label']==w['dismiss'] and dismiss['element'] and dismiss['button'] and dismiss['enabled'],'Dismiss'+tag
    if phase=='unlocked':assert w['folding']%LOCK_SAVES.get(screen,(5,None,5))[2] in label,'the card names the fold time the glasses have'+tag+': '+label
    if phase=='off':assert w['offLine'] in label,'the card says what Off means'+tag+': '+label
    if phase=='unknown':assert w['noReply'] in label,'what the read did shows on the card'+tag+': '+label
    # One group under it, with the reassurance as its footer. The fixtures are firmware without the motion hook: no worn
    # switch, and When idle says it counts while worn.
    assert [s['title'] for s in sections]==[w['group']],'one group'+tag+': '+str([s['title'] for s in sections])
    ids=[r['id'] for r in sections[0]['rows']];assert ids==(['lock-enable','lock-fold','lock-idle','lock-change-pin'] if on else ['lock-enable']),'rows'+tag+': '+str(ids)
    assert rows['lock-enable']['switchOn'] is on,'Lock with PIN switch'+tag
    assert sections[0]['footer']==w['always'],'footer under the group'+tag+': '+sections[0]['footer']
    assert all(r['axLabel'].strip() for r in rows.values()),'a row without a VoiceOver label'+tag
    if on:
        fold,idle,pin=rows['lock-fold'],rows['lock-idle'],rows['lock-change-pin']
        assert all(r['accessory']==1 and r['axButton'] for r in (fold,idle,pin)),'value rows open their page'+tag
        assert idle['axLabel'].endswith(w['idle']) and idle['axValue']==w['min']%5,'When idle'+tag+': '+idle['axLabel']+' '+idle['axValue']
        value,state,_=LOCK_SAVES.get(screen,(5,None,5))
        assert fold['axValue']==(w['min']%value+(', '+w[state] if state else '')),'After folding'+tag+': '+fold['axValue']
        if state=='notSaved':
            assert w['storage'] in fold['axLabel'],'why it was not saved'+tag+': '+fold['axLabel']
            # At accessibility sizes the row may be below the fold, so the table has not built it.
            retries=[f for f in report['kit'] if f['id']=='kit-row-retry' and not f['hidden']];assert len(retries)==1 or (size==AX_SIZE and not retries),'one visible Retry'+tag
    saves=[r['id'] for r in rows.values() if any(w[k] in r['axLabel']+' '+r['axValue'] for k in ('saved','notSaved'))]
    assert saves==(['lock-fold'] if screen in LOCK_SAVES else []),'only the row that changed says so'+tag+': '+str(saves)
    # What the glasses were sent: the read on entry, and for a timer picked on its list page SET_TIME alone on that read's
    # token; going to the list and back neither drops the token nor reads again.
    sent=report.get('lockSent');assert sent==(['QUERY','SET_TIME'] if screen in LOCK_SAVES else ['QUERY']),'commands sent'+tag+': '+str(sent)
BATTERY_WORDS={'en':{'footer':'cycle count is the most reliable','unreadable':'did not give any value','unsupported':'no battery readout',
                     'hold':'Measurement only','on':'On','off':'Off','yes':'Yes','holding':'6 s left','log':'does not run in the background','logOff':'Not recording'},
    'zh-Hans':{'footer':'循环次数是最可靠','unreadable':'没有返回任何数值','unsupported':'没有电池读取功能',
               'hold':'仅用于测量','on':'开','off':'关','yes':'是','holding':'剩余 6 秒','log':'不在后台运行','logOff':'未在记录'}}
LOG_ROWS=('battery-log-log-record','battery-log-log-status','battery-log-log-share')
LIMIT_ROWS=('battery-limit-target','battery-limit-report','battery-limit-status','battery-limit-sides','battery-limit-charger','battery-limit-full')
LIMIT_WORDS={'en':{'held':'Held at 80%','side':'held','full':'Charge to full this time','footer':'charge it again once it shows less than this level minus 5','charger':'USB; has not asked'},
    'zh-Hans':{'held':'保持在 80%','side':'已保持','full':'本次充满','footer':'显示电量低于此值减 5 后再继续充电','charger':'USB；自眼镜启动以来未询问'}}
HOLD_ROWS=('battery-hold-hold-status','battery-hold-hold-ended','battery-hold-hold-10s','battery-hold-hold-60s','battery-hold-hold-10m','battery-hold-hold-release')
# The fixture's chips (BatteryInfoUI.m PreviewWord): side -> row id suffix -> text the value must contain.
BATTERY_VALUES={'left':{'cycles':'152.25','level':'80.5','voltage':'3.980','current':'-12.5','temperature':'25.5','capacity':'118.5','voltage-range':'4.26','temperature-range':'45'},
    'right':{'cycles':'151.25','level':'80.0','voltage':'3.975','current':'-11.7','temperature':'26.0','capacity':'115.5'}}
def check_battery(screen,report,lang,stem):
    tag=' in '+str(stem);w=BATTERY_WORDS[lang]
    rows={r['id']:r for s in report['sections'] for r in s['rows']};footer=' '.join(s['footer'] for s in report['sections'])
    text=' '.join(str(r[k]) for r in rows.values() for k in ('title','status'))+footer
    assert 'battery.' not in text and 'hub.row.' not in text,'untranslated key'+tag
    for side in ('left','right'):
        shown=side in BATTERY_SCREENS[screen]
        for name,want in BATTERY_VALUES[side].items():
            key='battery-%s-%s'%(side,name)
            if shown:assert key in rows and want in rows[key]['status'],key+tag+': '+str(rows.get(key))
            else:assert key not in rows,'unreadable side shows '+key+tag
    if screen=='battery-ok':
        for side in ('left','right'):
            assert rows['battery-%s-par-en'%side]['status']==w['on'] and rows['battery-%s-block-dis'%side]['status']==w['off'],'measurement rows'+tag
            assert rows['battery-%s-charge-fet'%side]['status']==w['on'] and '60.0' in rows['battery-%s-avg-current'%side]['status'],'measurement rows'+tag
        assert all(k in rows for k in HOLD_ROWS) and w['hold'] in footer,'the hold section'+tag
        assert all(k in rows for k in LOG_ROWS) and w['log'] in footer and rows['battery-log-log-status']['status']==w['logOff'] and rows['battery-log-log-record']['switchOn'] is False,'the log section'+tag
        assert not any(k in rows for k in LIMIT_ROWS),'TMG19 glasses: no charge limit section'+tag
    if screen=='battery-tmg18':assert not any(k in rows for k in HOLD_ROWS) and 'battery-left-par-en' not in rows,'TMG18 glasses: no hold, no measurement rows'+tag
    if screen in ('battery-ok','battery-tmg18'):assert '115.5' in rows['battery-both-capacity']['status'],'both sides: the lower capacity'+tag
    else:assert 'battery-both-capacity' not in rows and w['unreadable'] in footer,'one side unreadable'+tag+': '+footer
    raw=rows['battery-raw-left']['status'];assert 'RepSOC 0x5080' in raw and '1C7 nPackCfg 0x3C40' in raw,'raw values'+tag
    if screen=='battery-right-unreadable':assert 'RepSOC —' in rows['battery-raw-right']['status'],'raw values of the unreadable side'+tag
    assert w['footer'] in footer,'footer'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text.replace('°C',''))),'page language'+tag
def check_battery_hold(screen,report,lang,stem):
    tag=' in '+str(stem);w=BATTERY_WORDS[lang]
    rows={r['id']:r for s in report['sections'] for r in s['rows']};footer=' '.join(s['footer'] for s in report['sections'])
    text=' '.join(str(r[k]) for r in rows.values() for k in ('title','status'))+footer
    assert 'battery.' not in text,'untranslated key'+tag
    assert all(k in rows for k in HOLD_ROWS) and w['holding'] in rows['battery-hold-hold-status']['status'],'hold status'+tag+': '+str(rows.get('battery-hold-hold-status'))
    for side in ('left','right'):
        assert rows['battery-%s-block-chg'%side]['status']==w['yes'] and rows['battery-%s-charge-fet'%side]['status']==w['off'],'held chip'+tag
    assert w['hold'] in footer,'hold footer'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text.replace('°C',''))),'page language'+tag
def check_battery_log(screen,report,lang,stem):
    tag=' in '+str(stem);w=BATTERY_WORDS[lang]
    rows={r['id']:r for s in report['sections'] for r in s['rows']};footer=' '.join(s['footer'] for s in report['sections'])
    text=' '.join(str(r[k]) for r in rows.values() for k in ('title','status'))+footer
    assert 'battery.' not in text,'untranslated key'+tag
    status=rows['battery-log-log-status']['status'];assert status.startswith('1') and '12:00:00' in status,'log status'+tag+': '+status
    assert all(k in rows for k in LOG_ROWS) and w['log'] in footer and rows['battery-log-log-record']['switchOn'] is True,'log section'+tag
    assert '80.5' in rows['battery-left-level']['status'],'the sample shows on the page'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text.replace('°C',''))),'page language'+tag
def check_battery_limit(screen,report,lang,stem):
    tag=' in '+str(stem);w=LIMIT_WORDS[lang]
    rows={r['id']:r for s in report['sections'] for r in s['rows']};footer=' '.join(s['footer'] for s in report['sections'])
    text=' '.join(str(r[k]) for r in rows.values() for k in ('title','status'))+footer
    assert 'battery.' not in text,'untranslated key'+tag
    assert all(k in rows for k in LIMIT_ROWS),'limit rows'+tag+': '+str([k for k in LIMIT_ROWS if k not in rows])
    assert rows['battery-limit-target']['status']=='80%' and rows['battery-limit-report']['switchOn'] is False,'80 % chosen, the report off (its default)'+tag
    assert w['charger'] in rows['battery-limit-charger']['status'],'charger row'+tag+': '+rows['battery-limit-charger']['status']
    assert rows['battery-limit-status']['status']==w['held'],'limit status'+tag+': '+rows['battery-limit-status']['status']
    sides=rows['battery-limit-sides']['status'];assert sides.count(w['side'])==2 and sides.count('80%')==2,'each side'+tag+': '+sides
    assert rows['battery-limit-full']['title']==w['full'] and w['footer'] in footer,'full charge row and footer'+tag
    assert all(k in rows for k in HOLD_ROWS) and all(k in rows for k in LOG_ROWS),'the hold and log sections stay'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text.replace('°C',''))),'page language'+tag
def check_battery_unavailable(screen,report,lang,stem):
    tag=' in '+str(stem);rows=[r for s in report['sections'] for r in s['rows']];footer=' '.join(s['footer'] for s in report['sections'])
    assert not rows,'no rows on the explanation page'+tag
    assert 'battery.' not in footer and BATTERY_WORDS[lang]['unsupported'] in footer and BATTERY_WORDS[lang]['footer'] in footer,'explanation'+tag+': '+footer
KIT_WORDS={'en':{'left':'Left 80%','right':'Right 80%','end':'End','running':'Running','saved':'Saved on the glasses','sending':'Sending…','notSaved':'Not saved',
                 'on':'On','needs':'TMG20','error':', error: ','secret':'Saved · tap to replace','save':'Save','comma':', ','perTurn':'5 items per turn'},
    'zh-Hans':{'left':'左侧 80%','right':'右侧 80%','end':'结束','running':'运行中','saved':'已保存到眼镜','sending':'正在发送…','notSaved':'未保存',
               'on':'开','needs':'TMG20','error':'，错误：','secret':'已保存 · 轻点可替换','save':'保存','comma':', ','perTurn':'每圈 5 项'}}
def check_kit(screen,report,lang,stem,size):
    """Each control is one labelled element whose words carry its state, in the page's language; tiles are two columns,
    one at accessibility sizes; targets are at least 44 pt."""
    tag=' in '+str(stem);w=KIT_WORDS[lang]
    facts={};rows={r['id']:r for s in report['sections'] for r in s['rows']}
    for f in report['kit']:facts.setdefault(f['id'],f)
    text=' '.join([report['screen']]+[str(f.get(k) or '') for f in report['kit'] for k in ('label','value','text','placeholder')]+
                  [str(r.get(k) or '') for r in rows.values() for k in ('title','status','axLabel','axValue')]+[s['title']+' '+s['footer'] for s in report['sections']])
    assert not re.search(r'\bkit\.[a-zA-Z]',text),'untranslated key'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text)),'page language'+tag
    assert all(r['axLabel'].strip() for r in rows.values() if r['id'].startswith(('kit-row-','kit-choice-','kit-form-switch-','kit-form-destructive-'))),'a row without a VoiceOver label'+tag
    if screen=='kit-home':
        card=facts['kit-card'];label=card['label']
        assert card['element'] and card['button']==1 and card['frame'][3]>=44,'the card is one button'+tag
        assert label.startswith('RayNeo iO') and w['left'] in label and w['right'] in label and label.index(w['left'])<label.index(w['right']),'card label'+tag+': '+label
        strip,end=facts['kit-strip-0'],facts['kit-strip-0-end']
        assert strip['element'] and 'Coit Tower' in strip['label'] and strip['label'].count(', ')>=1,'strip label'+tag+': '+strip['label']
        assert end['label']==w['end'] and 'Coit Tower' in end['value'] and not end['hidden'],'End names what it ends'+tag
        tiles=[facts.get('kit-tile-%d'%i) for i in range(6)];assert all(tiles) and 'kit-tile-6' not in facts,'six tiles'+tag
        assert all(t['element'] and t['button']==1 and t['label'].strip() and t['frame'][3]>=88 for t in tiles),'tiles are labelled buttons'+tag
        assert tiles[0]['label'].endswith(w['running']),'the live tile says so in words'+tag+': '+tiles[0]['label']
        columns={round(t['frame'][0]) for t in tiles};assert len(columns)==(1 if size==AX_SIZE else 2),'tile columns'+tag+': '+str(sorted(columns))
        # A name that wraps: the card fits its words with 16 pt above and below, not the extra line a narrow first guess measured.
        if size==STANDARD_SIZE:
            long,names=facts['kit-card-long'],[f for f in report['kit'] if f['id']=='kit-card-name']
            assert len(names)==2 and abs(long['frame'][3]-(names[1]['frame'][3]+32))<1,'long-name card height'+tag+': '+str(long['frame'])+' '+str(names[-1]['frame'])
    elif screen=='kit-settings':
        charge,full,wheel,language,worn,read,clear=(rows['kit-row-'+k] for k in ('charge','full','wheel','language','worn','read','clear'))
        assert full['axButton']==1 and full['axLabel'].strip() and not full['axValue'] and full['accessory']==0,'action row'+tag+': '+full['axValue']
        assert charge['axValue'].endswith(w['saved']) and charge['axButton']==1 and charge['accessory']==1,'value row with its state'+tag+': '+charge['axValue']
        assert wheel['stepperValue']==400 and wheel['stepperEnabled'] and wheel['axAdjustable']==1 and wheel['axValue']=='400, '+w['sending'],'stepper row'+tag+': '+wheel['axValue']
        assert wheel['axLabel'].count(KIT_WORDS[lang]['comma'])==1 and wheel['axLabel'].endswith(w['perTurn']),'the detail line is read after the title'+tag+': '+wheel['axLabel']
        # A reload between a tap and its settle keeps the tap and still settles it once; a reuse sends a waiting tap at once.
        settle=report['kitSettle'];assert settle=={'shownAfterReload':450,'spokenAfterReload':'450','settledBeforeDelay':0,'settled':[450,500]},'stepper reload'+tag+': '+str(settle)
        assert language['axValue'].endswith(w['notSaved']),'failed row'+tag+': '+language['axValue']
        assert [f['hidden'] for f in report['kit'] if f['id']=='kit-row-retry'].count(False)==1,'one visible Retry'+tag
        assert worn['enabled'] is False and worn['axDimmed']==1 and w['needs'] in worn['axValue'],'unavailable row says why'+tag+': '+worn['axValue']
        # While an assistive technology runs on the simulator UIKit gives the switch its own value "1" (VoiceOver says "on"); otherwise the row says the word.
        assert read['switchOn'] is True and read['axValue'] in (w['on'],'1') and read['axButton']==1,'switch row'+tag+': '+read['axValue']
        assert clear['axButton']==1 and not clear['axValue'],'destructive row'+tag
    elif screen=='kit-choice':
        choices=[rows.get('kit-choice-%d'%i) for i in range(3)];assert all(choices),'three options'+tag
        assert [c['accessory']==3 for c in choices]==[True,False,False] and [c['axSelected'] for c in choices]==[1,0,0],'the current option has the checkmark'+tag
        assert choices[1]['enabled'] is False and choices[1]['axDimmed']==1 and choices[1]['axValue'].strip(),'the unavailable option says why'+tag
        assert all(c['axValue'].strip() for c in choices),'each option has its description'+tag
    else:
        save,endpoint,key=facts['kit-form-save'],facts['kit-field-endpoint'],facts['kit-field-key']
        assert save['label']==w['save'] and save['enabled'] is False,'Save is off while a field is invalid'+tag
        assert w['error'] in endpoint['label'] and endpoint['text'].startswith('http://'),'the error is read with the field'+tag+': '+endpoint['label']
        assert key['placeholder']==w['secret'] and key['text']=='','a saved secret is not read back'+tag
        # At accessibility sizes the action's footer and the rows under it are below the fold, so the table has not built them.
        if size==STANDARD_SIZE or 'kit-form-action-0' in facts:
            action,result=facts['kit-form-action-0'],facts['kit-form-result-0']
            assert action['label'].strip() and action['frame'][3]>=44 and result['element'] and result['label'].strip(),'action and its result'+tag
        if size==STANDARD_SIZE:assert rows['kit-form-switch-1-0']['switchOn'] is True and rows['kit-form-destructive-2']['axButton']==1,'switch and destructive rows'+tag
# The choice pages that Settings rows open (Addon.m on TIOKitChoiceController), as the preview builds them: no Apple AI,
# no endpoint, the default speed, the language left on Automatic. screen -> (English title, Chinese title, English options,
# Chinese options, the checked option, the options that cannot be chosen, whether Play sample is on the page, the page's
# one footer in English and Chinese or None). Language is the same page from Settings and from Glasses.
SPEEDS=['0.9×','1.0×','1.2×','1.35×','1.5×']
LANGUAGE_PAGE=('Language','语言',['Automatic','English','Chinese'],['自动','English','中文'],0,set(),False,('The glasses use the same language.','眼镜也使用同一语言。'))
CHOICE_PAGES={'push-mode':('Answer with','回答方式',['RayNeo assistant','Custom model'],['RayNeo 助手','自有模型'],0,{1},False,None),
              'push-ttsSpeed':('Voice speed','朗读速度',SPEEDS,SPEEDS,2,set(),True,None),
              'push-language':LANGUAGE_PAGE,'push-glassesLanguage':LANGUAGE_PAGE}
CHOICE_SAMPLE={'en':'Play sample','zh-Hans':'试听'}
def check_choice(screen,report,lang,stem):
    """A Settings choice: one row per option with its one-line description, the checkmark on the current option alone, an
    option that cannot be chosen greyed with its reason; no test responder and no old name in Answer with; Play sample as a
    command under Voice speed's options; a footer only where the page names a consequence (Language: the glasses follow)."""
    tag=' in '+str(stem);zh=lang=='zh-Hans';title,title_zh,options,options_zh,current,unavailable,sample,footer=CHOICE_PAGES[screen]
    assert report['controllerClass']=='TIOKitChoiceController','not the choice page'+tag+': '+report['controllerClass']
    assert report['screen']==(title_zh if zh else title),'page title'+tag+': '+report['screen']
    rows=[r for s in report['sections'] for r in s['rows']];choices=[r for r in rows if re.fullmatch(r'kit-choice-\d+',r['id'])]
    assert [c['id'] for c in choices]==['kit-choice-%d'%i for i in range(len(options))],'options'+tag+': '+str([r['id'] for r in rows])
    assert [c['title'] for c in choices]==(options_zh if zh else options),'option titles'+tag+': '+str([c['title'] for c in choices])
    assert [c['accessory']==3 for c in choices]==[i==current for i in range(len(choices))] and [c['axSelected'] for c in choices]==[i==current for i in range(len(choices))],'the checkmark'+tag
    for i,c in enumerate(choices):
        assert c['status'].strip() and '\n' not in c['status'] and c['axValue'].strip(),'one line under each option'+tag+': '+c['id']
        assert c['enabled']==(i not in unavailable) and c['axDimmed']==(i in unavailable),'an option that cannot be chosen'+tag+': '+c['id']
    text=' '.join([report['screen']]+[s['title']+' '+s['footer'] for s in report['sections']]+[str(r.get(k) or '') for r in rows for k in ('title','status','axLabel','axValue')])
    assert not re.search(r'\b(hub|kit)\.[a-zA-Z]',text),'untranslated key'+tag
    assert (han(text) if zh else not han(text)),'page language'+tag
    assert not re.search(r'Random|随机|Test replies|测试回复|Response model|回答模型|app default|官方默认',text),'the test responder or an old name'+tag
    action=[r for r in rows if r['id']=='kit-choice-action']
    if sample:assert len(action)==1 and action[0]['axButton']==1 and action[0]['axLabel']==CHOICE_SAMPLE[lang] and action[0]['accessory']==0 and not action[0]['axValue'],'Play sample'+tag
    else:assert not action and len(report['sections'])==1,'no command on the page'+tag
    footers=[s['footer'] for s in report['sections'] if s['footer']]
    assert footers==([footer[1] if zh else footer[0]] if footer else []),'footer'+tag+': '+str(footers)
# The form pages that Settings rows open (Addon.m on TIOKitFormController), with nothing saved and with the preview's saved
# settings (push-<key>-saved: Addon.m TIOPreviewUseSavedSettings). screen -> (row key, saved). Per page: English and Chinese
# title, group titles, row ids in order and the footers the table reports (Custom model's sits over its Test button).
FORM_PAGES={'push-api':('api',False),'push-api-saved':('api',True),'push-search':('search',False),'push-search-saved':('search',True),
            'push-aboutMe':('aboutMe',False),'push-aboutMe-saved':('aboutMe',True)}
FORM_LAYOUT={'api':('Custom model','自有模型',[('Connection','连接'),('Use','使用'),('','')],
                    ['kit-form-endpoint','kit-form-model','kit-form-key','kit-form-switch-1-0','kit-form-switch-1-1','kit-form-destructive-2'],['','','']),
             'search':('Web search','联网搜索',[('Connection','连接'),('Use','使用'),('','')],['kit-form-key','kit-form-switch-1-0','kit-form-destructive-2'],['','sensitive','']),
             'aboutMe':('About me','关于我',[('',''),('','')],['kit-form-aboutMe','kit-form-destructive-1'],['model',''])}
FORM_WORDS={'en':{'secret':'Saved · tap to replace','paste':'Paste the key','save':'Save','api':'Test connection','search':'Test search',
                  'answer':'Answer with this model','thinking':'Deep thinking','unset':'Needs a saved endpoint','nokey':'Needs a key',
                  'sensitive':'Search terms go to TinyFish, so it is not for sensitive searches.','model':'Stays on this phone and is sent with each request to your model.'},
            'zh-Hans':{'secret':'已保存 · 轻点可替换','paste':'粘贴密钥','save':'保存','api':'测试连接','search':'测试搜索',
                       'answer':'用此模型回答','thinking':'深度思考','unset':'需要先保存接口地址','nokey':'需要密钥',
                       'sensitive':'检索词会发送给 TinyFish，因此不适合敏感搜索。','model':'只保存在这台手机上，并随每次请求发送给你的模型。'}}
def check_form(screen,report,lang,stem,size):
    """A typed setting: labelled fields that show what is saved but never a saved key, Save off until something changes,
    a switch greyed with its reason while it cannot work, the red button at the bottom greyed while nothing is saved, and
    the consequence line as a footer."""
    tag=' in '+str(stem);zh=lang=='zh-Hans';page,saved=FORM_PAGES[screen];title,title_zh,groups,ids,footers=FORM_LAYOUT[page];w=FORM_WORDS[lang]
    assert report['controllerClass']=='TIOKitFormController','not the form page'+tag+': '+report['controllerClass']
    assert report['screen']==(title_zh if zh else title),'page title'+tag+': '+report['screen']
    sections=report['sections'];rows={r['id']:r for s in sections for r in s['rows']}
    assert [s['title'] for s in sections]==[g[1] if zh else g[0] for g in groups],'group titles'+tag+': '+str([s['title'] for s in sections])
    assert [r['id'] for s in sections for r in s['rows']]==ids,'rows'+tag+': '+str([r['id'] for s in sections for r in s['rows']])
    assert [s['footer'] for s in sections]==[w[f] if f else '' for f in footers],'footers'+tag+': '+str([s['footer'] for s in sections])
    facts={};[facts.setdefault(f['id'],f) for f in report['kit']]
    assert facts['kit-form-save']['label']==w['save'] and facts['kit-form-save']['enabled'] is False,'Save is off until something changes'+tag
    destructive=rows[ids[-1]];assert destructive['axButton']==1 and destructive['axDimmed']==(0 if saved else 1),'the red button is greyed while nothing is saved'+tag
    def field(key):return facts.get('kit-field-'+key) if size==AX_SIZE else facts['kit-field-'+key]
    if page in ('api','search'):
        key=field('key')
        if key:assert key['secure'] and key['text']=='' and key['placeholder']==(w['secret'] if saved else w['paste'] if page=='api' else 'sk-tinyfish-…'),'the key field'+tag+': '+key['placeholder']
        action=facts.get('kit-form-action-0')
        if size==STANDARD_SIZE or action:assert action['label']==w[page] and action['frame'][3]>=44 and facts['kit-form-result-0']['hidden'],'the test button, no result yet'+tag
    if page=='api':
        endpoint,model=field('endpoint'),field('model')
        if endpoint:assert endpoint['text']==('https://example.com/v1/chat/completions' if saved else '') and model['text']==('my-model' if saved else ''),'saved endpoint and model'+tag
        answer,thinking=rows['kit-form-switch-1-0'],rows['kit-form-switch-1-1']
        assert answer['switchOn'] is saved and answer['axDimmed']==(0 if saved else 1),'Answer with this model follows the saved endpoint'+tag
        assert (answer['axLabel']==w['answer']) if saved else (answer['axLabel'].startswith(w['answer']) and answer['axLabel'].endswith(w['unset'])),'the greyed switch says why'+tag+': '+answer['axLabel']
        assert thinking['switchOn'] is True and thinking['axDimmed']==0 and thinking['axLabel']==w['thinking'],'Deep thinking, on by default'+tag
    elif page=='search':
        toggle=rows['kit-form-switch-1-0']
        assert toggle['switchOn'] is saved and toggle['axDimmed']==(0 if saved else 1),'the search switch needs a saved key'+tag
        assert not saved or toggle['axLabel']==TITLE_SEARCH[lang],'search switch'+tag
        if not saved:assert toggle['axLabel'].endswith(w['nokey']),'the greyed switch says why'+tag+': '+toggle['axLabel']
    else:
        about=field('aboutMe')
        if about:assert about['text']==('Call me Alex. I design products in Toronto.' if saved else ''),'About me text'+tag
    text=' '.join([report['screen']]+[s['title']+' '+s['footer'] for s in sections]+[str(r.get(k) or '') for r in rows.values() for k in ('axLabel','axValue')]
                  +[str(f.get(k) or '') for f in report['kit'] for k in ('label','placeholder')])
    assert not re.search(r'\b(hub|kit)\.[a-zA-Z]',text),'untranslated key'+tag
    assert (han(text) if zh else not han(text)),'page language'+tag
TITLE_SEARCH={'en':'Web search','zh-Hans':'联网搜索'}
def check_hub(screen,report,lang,stem,size):
    """A Turbo page: its groups and rows in order, each row one VoiceOver element with its title alone in the label (no
    description under it) and a state in the value slot; switches, commands and the unavailable row as their kinds; on Home
    the status card as one button and the six tiles by key; on Glasses the same card, not a button."""
    tag=' in '+str(stem);zh=lang=='zh-Hans';sections=report['sections'];expected=HUB_PAGES[screen]
    assert report['controllerClass']=='TIOPanel','not the Turbo page'+tag+': '+report['controllerClass']
    assert [s['title'] for s in sections]==[g[1] if zh else g[0] for g in expected],'group titles'+tag+': '+str([s['title'] for s in sections])
    assert [[r['id'] for r in s['rows']] for s in sections]==[['hub-'+k for k in g[2]] for g in expected],'rows'+tag
    footers=[s['footer'] for s in sections];labs=[i for i,g in enumerate(expected) if g[0]=='Labs']
    assert all(f=='' for i,f in enumerate(footers) if i not in labs) and all(footers[i].strip() for i in labs),'footers'+tag+': '+str(footers)
    rows=[r for s in sections for r in s['rows']];limit=20 if zh else 40
    # The card's, tiles' and gear's words count too: Home has no group under its tiles.
    text=' '.join([report['screen']]+[s['title']+' '+s['footer'] for s in sections]+[str(r.get(k) or '') for r in rows for k in ('axLabel','axValue')]
                  +[str(f.get('label') or '') for f in report['kit'] if f['id'].startswith('hub-')])
    assert not re.search(r'\bhub\.[a-z]',text),'untranslated key'+tag
    assert (han(text) if zh else not han(text)),'page language'+tag
    if screen!='developer':assert not re.search(r'[A-Z]{2,}[0-9]',text),'an internal code outside the Developer page'+tag
    for r in rows:
        key=r['id'][4:];label=r.get('axLabel','')
        assert label.strip() and ', ' not in label and '，' not in label,'a row is one element with its title alone'+tag+': '+r['id']+' '+label
        assert len(r.get('axValue',''))<=limit,'value too long'+tag+': '+r['id']
        # The value follows the switch. While an assistive technology runs on the simulator UIKit gives the switch its own value ("1" or "0"); otherwise the row says the word.
        if key in HUB_SWITCHES:assert r['switchOn'] is not None and r['axButton']==1 and r['axValue'] in ((('开' if zh else 'On'),'1') if r['switchOn'] else (('关' if zh else 'Off'),'0')),'switch row'+tag+': '+r['id']+' '+r['axValue']
        elif key in HUB_ACTIONS:assert r['accessory']==0 and r['axButton']==1 and not r['axValue'],'command row'+tag+': '+r['id']
        elif key=='exit':assert r['enabled'] is False and r['axDimmed']==1 and r['axValue']==HUB_VALUES[lang]['exit'],'unavailable row says why'+tag
        else:assert r['accessory']==1 and r['axButton']==1 and r['switchOn'] is None,'value row'+tag+': '+r['id']
        want=HUB_VALUES[lang].get(key)
        if want and key!='exit':assert r['axValue']==want,'value'+tag+': '+r['id']+' '+r['axValue']
    facts={};[facts.setdefault(f['id'],f) for f in report['kit']]
    home=screen in ('hub','hub-running')
    if home or screen=='glasses':
        card=facts.get('hub-glasses-card');assert card and card['element'] and card['label'].startswith('RayNeo iO'),'status card'+tag
        assert card['button']==(1 if home else 0) and card['frame'][3]>=44,'the card opens Glasses from Home only'+tag
        # No glasses in the preview: the pill says so (the stock app's link events, not a remembered device id).
        assert card['label'].endswith('未连接' if zh else 'Not connected'),'the card says the glasses are not connected'+tag+': '+card['label']
    else:assert 'hub-glasses-card' not in facts,'no card'+tag
    if home:
        tiles=[facts.get('hub-'+k) for k in HUB_TILES];assert all(tiles),'six tiles by key'+tag+': '+str([k for k in HUB_TILES if 'hub-'+k not in facts])
        assert [round(t['frame'][1]) for t in tiles]==sorted(round(t['frame'][1]) for t in tiles),'tiles in order'+tag
        assert all(t['element'] and t['button']==1 and t['label'].strip() and t['frame'][3]>=88 for t in tiles),'tiles are labelled buttons'+tag
        columns={round(t['frame'][0]) for t in tiles};assert len(columns)==(1 if size==AX_SIZE else 2),'tile columns'+tag+': '+str(sorted(columns))
        # One height for every tile: a title is one line and a row of tiles is as tall as the first.
        assert len({round(t['frame'][3]) for t in tiles})==1,'tile heights'+tag+': '+str(sorted({round(t['frame'][3]) for t in tiles}))
        w=HUB_RUNNING[lang];assert facts['hub-localTranslation']['label']==w['captions'],'the captions tile title'+tag+': '+facts['hub-localTranslation']['label']
        gear=facts.get('hub-settings');assert gear and gear['label']==('设置' if zh else 'Settings'),'the gear opens Settings'+tag
        strips=[f for f in report['kit'] if f['id'].startswith('hub-running-')]
        if screen=='hub':assert not strips and not facts['hub-navigation']['label'].endswith(w['running']),'nothing runs on idle Home'+tag
        else:
            # The trip's strip: the summary's words, one button that opens Navigation, and End naming what it ends.
            trip,end,focus=facts.get('hub-running-navigation'),facts.get('hub-running-navigation-end'),facts.get('hub-running-focus')
            assert trip and trip['element'] and trip['button']==1 and trip['label'].startswith(w['trip']),'trip strip'+tag+': '+str(trip and trip['label'])
            assert end and end['label']==w['end'] and end['value']==w['trip'] and not end['hidden'],'End names the trip'+tag
            assert focus and focus['element'] and focus['button']==1 and focus['label'].startswith(w['focus']),'focus strip'+tag
            assert 'hub-running-focus-end' not in facts,'the focus strip has no End (its stop is on its page, behind a confirm)'+tag
            assert trip['frame'][1]<focus['frame'][1]<tiles[0]['frame'][1],'strips above the tiles, the trip first'+tag
            assert facts['hub-navigation']['label'].endswith(w['running']),'the Navigation tile says Running'+tag+': '+facts['hub-navigation']['label']
    else:assert 'hub-settings' not in facts and not any(f['id'].startswith('hub-') and f['id'][4:] in HUB_TILES for f in report['kit']),'no gear, no tiles'+tag
def check_tray(screen,report,lang,stem):
    """The tray over the host's tab bar during the preview's trip: the badge with the minutes left sits on TurboIO, and
    VoiceOver reads it with TurboIO, not as an element of its own."""
    tag=' in '+str(stem);w=HUB_RUNNING[lang];tray={f['id']:f for f in report['tray']}
    bar,badge,turbo=tray.get('turboio-official-home-tabs'),tray.get('home-tab-trip-badge'),tray.get('home-tab-TurboIO')
    assert bar and not bar['hidden'] and badge and turbo,'the tray, its badge and TurboIO'+tag+': '+str(sorted(tray))
    assert badge['text']==w['badge'] and not badge['hidden'] and not badge['element'],'badge words'+tag+': '+badge['text']
    assert turbo['label']==w['turbo'],'TurboIO is read with the trip'+tag+': '+turbo['label']
    bx,by,bw,bh=badge['frame'];tx,ty,tw,th=turbo['frame']
    assert tx<=bx+bw/2<=tx+tw and by<ty+th/2 and bx>=0 and bx+bw<=bar['frame'][0]+bar['frame'][2]+12,'the badge sits on TurboIO'+tag+': '+str(badge['frame'])+' '+str(turbo['frame'])
    others=[f for k,f in tray.items() if k.startswith('home-tab-') and k not in ('home-tab-trip-badge','home-tab-TurboIO')]
    assert len(others)==4 and all(f['label']==f['id'][9:] for f in others),'the other tabs are read by name alone'+tag
# The Camera remote page (camera-v1/CameraUI.m): screen -> state. push-camera is the page as opened, camera-running the
# camera on (Take photo and Stop), camera-stopped after the app went to the background (the glasses still hold the link),
# camera-linklost after the stock app reported the camera's glasses gone: the same countdown, and the status says why.
CAMERA_SCREENS={'push-camera':'idle','camera-running':'running','camera-stopped':'stopped','camera-linklost':'lost'}
CAMERA_WORDS={'en':{'start':'Start camera','take':'Take photo','stop':'Stop','again':'Camera can start again in','lost':'Bluetooth disconnected; camera stopped.','options':'Options','titles':['Quality','View','Countdown','Zoom'],'quality':['Fast','Balanced','Sharp','Detailed']},
    'zh-Hans':{'start':'开启相机','take':'拍照','stop':'停止','again':'秒后可重新开启相机','lost':'蓝牙连接中断，已停止相机','options':'选项','titles':['画质','取景方向','倒计时','变焦'],'quality':['快速','均衡','清晰','细腻']}}
def check_camera(screen,report,lang,stem):
    """One primary button that says what it does now, Stop only while the camera runs, the options as one group of rows
    (each one VoiceOver element with its value), and the Quality choice named for what the user gets."""
    tag=' in '+str(stem);w=CAMERA_WORDS[lang];zh=lang=='zh-Hans';rows=[r for s in report['sections'] for r in s['rows']]
    text=' '.join([report['screen']]+[s['title']+' '+s['footer'] for s in report['sections']]+[str(r.get(k) or '') for r in rows for k in ('axLabel','axValue')]
                  +[str(f.get(k) or '') for f in report['kit'] if f['id'].startswith('camera-') for k in ('label','text')])
    assert not re.search(r'\bcamera\.[a-z]',text) and not re.search(r'[A-Z]{2,}[0-9]',text),'untranslated key or internal code'+tag
    assert (han(text) if zh else not han(text)),'page language'+tag
    if screen=='camera-quality':
        assert report['controllerClass']=='TIOKitChoiceController' and report['screen']==w['titles'][0],'the Quality choice'+tag
        assert [r['axLabel'] for r in rows]==w['quality'] and all(r['axValue'].strip() and re.search(r'[0-9]',r['axValue']) for r in rows),'quality names and descriptions'+tag
        assert [r['axSelected'] for r in rows].count(1)==1 and report['sections'][0]['footer'].strip(),'one current quality and the footer'+tag
        return
    state=CAMERA_SCREENS[screen];facts={f['id']:f for f in report['kit'] if f['id'].startswith('camera-')}
    assert report['controllerClass']=='TCView','not the camera page'+tag+': '+report['controllerClass']
    assert [s['title'] for s in report['sections']]==[w['options']] and report['sections'][0]['footer'].strip(),'one Options group with its footer'+tag
    assert [r['id'] for r in rows]==['camera-quality','camera-view','camera-countdown','camera-zoom'],'option rows'+tag
    assert [r['axLabel'] for r in rows]==w['titles'] and all(r['axValue'].strip() and len(r['axValue'])<=(20 if zh else 40) for r in rows),'each row reads its title and value'+tag
    assert all(r['accessory']==1 and r['axButton']==1 for r in rows[:3]) and rows[0]['axValue'] in w['quality'],'value rows'+tag
    zoom=rows[3];assert zoom['axAdjustable']==1 and zoom['axValue'].endswith('×') and zoom['axDimmed']==(0 if state=='running' else 1),'zoom row works only while the camera runs'+tag
    primary,stop,status=facts['camera-primary'],facts['camera-stop'],facts['camera-status']
    assert not primary['hidden'] and primary['frame'][3]>=44 and status['text'].strip(),'primary button and status line'+tag
    if state=='idle':assert primary['label']==w['start'] and primary['enabled'] and stop['hidden'],'Start camera alone'+tag+': '+primary['label']
    elif state=='running':assert primary['label']==w['take'] and primary['enabled'] and not stop['hidden'] and stop['label']==w['stop'] and stop['enabled'] and stop['frame'][3]>=44,'Take photo with Stop'+tag
    else:assert w['again'] in primary['label'] and not primary['enabled'] and stop['hidden'],'the restart countdown'+tag+': '+primary['label']
    if state=='lost':assert status['text'].startswith(w['lost']),'a lost link says why the camera stopped'+tag+': '+status['text']
def check_recordings(screen,report,lang,stem,size):
    """One page, three segments: the segment shown, its list as rows (one VoiceOver element each, title then detail) or the
    empty state that says what to do, Text's Import action, and Lifelog's saved text, audio switch and saved copies."""
    segment,files=RECORDINGS_SCREENS[screen];w=REC_WORDS[lang];tag=' in '+str(stem);zh=lang=='zh-Hans'
    assert report['controllerClass']=='TIORecordingsPanel','not the Recordings page'+tag+': '+report['controllerClass']
    assert report['screen']==w['title'],'title'+tag+': '+report['screen']
    facts={};[facts.setdefault(f['id'],f) for f in report['kit']]
    seg=facts.get('rec-segments');assert seg and seg['segments']==w['segments'] and seg['selected']==segment,'segments'+tag+': '+str(seg)
    sections=report['sections'];rows={r['id']:r for s in sections for r in s['rows']}
    text=' '.join([report['screen']]+[s['title']+' '+s['footer'] for s in sections]+[str(r.get(k) or '') for r in rows.values() for k in ('axLabel','axValue')]
                  +[str(f.get(k) or '') for f in report['kit'] for k in ('label','text')]+[' '.join(f.get('segments',[])) for f in report['kit']])
    assert not re.search(r'\brecordings\.[a-z]',text),'untranslated key'+tag
    assert (han(text) if zh else not han(text)),'page language'+tag
    assert not re.search(r'[A-Z]{2,}[0-9]',text),'an internal code'+tag
    assert all(r['axLabel'].strip() for r in rows.values()),'a row without its VoiceOver label'+tag
    # The empty state's title, sentence and button are plain UIKit views: the report has the text they show.
    title,detail,action=facts.get('rec-empty-title'),facts.get('rec-empty-detail'),facts.get('rec-empty-action')
    empty=None if title is None else title['text']
    assert empty is None or (detail and detail['text'].strip() and not title['hidden'] and not detail['hidden']),'an empty state says what to do'+tag
    if segment==0 and files:
        assert [s['title'] for s in sections]==[''] and list(rows)==['rec-audio-0','rec-audio-1'],'audio rows'+tag+': '+str(list(rows))
        for r,name in zip(rows.values(),w['files']):
            assert r['axLabel'].startswith(name+(', ')) and '12-03' in r['axLabel'] and r['accessory']==1 and r['axButton']==1 and not r['axValue'],'audio row'+tag+': '+r['axLabel']
        assert w['copy'] in sections[0]['footer'] and empty is None,'the footer says a copy is shared; no empty state'+tag
    elif segment==0:
        assert not sections and empty==w['noAudio'] and action is None,'no audio: the empty state, no button'+tag+': '+str(empty)
    elif segment==1:
        assert not sections and empty==w['text'],'Text: the empty state'+tag+': '+str(empty)
        assert action and action['text']==w['import'] and action['enabled'] and action['frame'][3]>=44 and not action['hidden'],'Text: the Import button'+tag
    else:
        assert [s['title'] for s in sections]==w['groups']+([w['saved']] if files is True else []),'Lifelog groups'+tag+': '+str([s['title'] for s in sections])
        saved=rows['rec-lifelog-text'];assert saved['axLabel']==w['savedText'] and saved['accessory']==1 and saved['axButton']==1,'saved text row'+tag
        save=rows['rec-lifelog-save']
        if files=='busy':
            # The Lifelog state is read even while the page is busy: the switch shows it, never "Not on this version";
            # the saved list is not read yet, so neither its rows nor its empty state show.
            assert save['switchOn'] is True and save['axValue']!=w['unavailable'] and save['axLabel'].startswith(w['save']+(', ')) and w['stopped'] in save['axLabel'],'busy: the audio switch'+tag+': '+save['axLabel']+' / '+save['axValue']
            assert not any(k.startswith('rec-saved-') for k in rows) and empty is None,'busy: no saved list yet'+tag
        elif files:
            # While an assistive technology runs on the simulator UIKit gives the switch its own value "1".
            assert save['switchOn'] is True and save['axButton']==1 and save['axLabel'].startswith(w['save']+(', ')) and w['stopped'] in save['axLabel'] and '120' in save['axLabel'],'audio switch'+tag+': '+save['axLabel']
            assert [k for k in rows if k.startswith('rec-saved-')]==['rec-saved-0','rec-saved-1'] and 'opus' in rows['rec-saved-0']['axLabel'] and 'pcm' in rows['rec-saved-1']['axLabel'],'saved copies'+tag
            assert sections[1]['footer'].strip() and empty is None,'the switch footer; no empty state'+tag
        else:
            assert save['enabled'] is False and save['axDimmed']==1 and save['axValue']==w['unavailable'] and save['switchOn'] is None,'no Lifelog controller: the row says why'+tag+': '+save['axValue']
            assert not sections[1]['footer'] and empty==w['noSaved'] and action is None,'no saved audio: the empty state'+tag+': '+str(empty)
# The focus timer (FocusUI.inc): screen -> (duration segments in minutes, the one chosen, the clock, End and reset shown). push-focus is
# the page from Home with nothing stored; focus-custom has 40 minutes typed before and a session paused at 30:00 (TIOFocusPreviewController);
# focus-minutes is Focus duration with 200 typed and saved; focus-shortened is a 25 minute session at 24:00 whose length was set to
# 15 while it ran, then paused, so more time is left than the length now chosen.
FOCUS_SCREENS={'push-focus':([15,25,45],1,'25:00',False),'focus-custom':([15,25,45,40],3,'30:00',True),'focus-shortened':([15,25,45],0,'24:00',True)}
FOCUS_WORDS={'en':{'min':'%d min','form':'Focus duration','field':'Minutes','range':'Enter a whole number from 5 to 120.','notSaved':'Not saved'},
             'zh-Hans':{'min':'%d 分钟','form':'专注时长','field':'分钟数','range':'请输入 5 到 120 之间的整数。','notSaved':'未保存'}}
def check_focus(screen,report,lang,stem):
    """A custom length stays among the duration choices, chosen; End and reset shows only while a session runs or is paused; a length
    outside 5 to 120 minutes is refused with the reason under the field, and what was typed stays."""
    tag=' in '+str(stem);w=FOCUS_WORDS[lang];facts={}
    for f in report['kit']:facts.setdefault(f['id'],f)
    if screen=='focus-minutes':
        assert report['controllerClass']=='TIOKitFormController' and report['screen']==w['form'],'the Focus duration form'+tag+': '+report['screen']
        field,failure,save=facts.get('kit-field-minutes'),facts.get('kit-form-failure'),facts.get('kit-form-save')
        assert field and field['text']=='200' and field['label'].startswith(w['field']) and field['label'].endswith(w['range']),'200 kept, the reason under the field'+tag+': '+str(field)
        assert failure and not failure['hidden'] and failure['label'].startswith(w['notSaved']) and save and save['enabled'],'Not saved over the form, Save offered again'+tag
        return
    minutes,chosen,clock,session=FOCUS_SCREENS[screen]
    assert report['controllerClass']=='TIOFocus','not the focus timer'+tag+': '+report['controllerClass']
    seg=facts.get('focus-duration');assert seg and seg['segments']==[w['min']%m for m in minutes] and seg['selected']==chosen,'duration choices'+tag+': '+str(seg)
    assert facts['focus-clock']['text']==clock,'clock'+tag+': '+facts['focus-clock']['text']
    reset=facts.get('focus-reset');assert reset and reset['hidden']==(not session),'End and reset only with a session to end'+tag
# Tile order (MenuLayoutUI.m TIOTileEditorPreviewController): tiles-unread's first read is not sent and Save is tapped after it; tiles-leave
# edits and taps Back; tiles-restore taps Restore. The last two show their question.
TILE_SCREENS=('tiles-unread','tiles-leave','tiles-restore')
TILE_WORDS={'en':{'uncertain':'No verified acknowledgment. Open the glasses menu and read again; no automatic retry.','tiles-leave':'Discard tile changes?','tiles-restore':'Restore the built-in order?'},
            'zh-Hans':{'uncertain':'未收到有效确认。请打开眼镜菜单并重新读取，不会自动重试。','tiles-leave':'放弃入口的更改？','tiles-restore':'恢复内置顺序？'}}
def check_tiles(screen,report,lang,stem):
    """Save is not offered before the order was read, so a failed read is never followed by a write of the built-in order; leaving
    with an edit and Restore each ask first."""
    tag=' in '+str(stem);w=TILE_WORDS[lang]
    if screen!='tiles-unread':
        assert report['controllerClass']=='UIAlertController' and report['screen']==w[screen],'the question before it acts'+tag+': '+report['controllerClass']+' '+report['screen'];return
    assert report['controllerClass']=='TIOTileEditor','not Tile order'+tag
    sections=report['sections'];actions={r['id']:r for r in sections[2]['rows']};custom=sections[1]['rows']
    assert actions['tiles-save']['enabled'] is False and actions['tiles-read']['enabled'] and actions['tiles-reset']['enabled'],'Save off, Read and Restore on'+tag
    # Without the guard the tapped Save reads again and writes the built-in order: the footer would then say it was saved.
    assert sections[2]['footer']==w['uncertain'],'the tapped Save wrote nothing'+tag+': '+sections[2]['footer']
    assert not any(r['movable'] for r in custom) and custom[-1]['switchOn'] is None and custom[-1]['accessory']==3,'the built-in order, not editable'+tag
# Music (MusicUI.m): Screen timeout is a value row (music); its choice page (music-timeout); the question a new Client ID asks while signed in
# (music-clientid, TMMusicPreviewController).
MUSIC_SCREENS=('music','music-timeout','music-clientid')
MUSIC_WORDS={'en':{'timeout':'Screen timeout','choices':['Never','30 s','1 min'],'change':'Change the Client ID?'},
             'zh-Hans':{'timeout':'熄屏时间','choices':['常亮','30 秒','1 分钟'],'change':'更换 Client ID？'}}
def check_music(screen,report,lang,stem):
    tag=' in '+str(stem);w=MUSIC_WORDS[lang];rows=[r for s in report['sections'] for r in s['rows']]
    if screen=='music':
        timeout=[r for r in rows if r['id']=='music-timeout'];assert len(timeout)==1,'one Screen timeout row'+tag
        t=timeout[0];assert t['axLabel']==w['timeout'] and t['axValue'] in w['choices'] and t['accessory']==1 and t['axButton']==1 and t['speedStep'] is None,'Screen timeout is a value row, no segments'+tag+': '+str(t)
    elif screen=='music-timeout':
        assert report['controllerClass']=='TIOKitChoiceController' and report['screen']==w['timeout'],'the Screen timeout choice page'+tag
        assert [r['axLabel'] for r in rows]==w['choices'] and [r['axSelected'] for r in rows].count(1)==1,'three choices, one chosen'+tag
    else:assert report['controllerClass']=='UIAlertController' and report['screen']==w['change'],'a new Client ID asks first'+tag+': '+report['screen']
# My apps (AppUI.m) opened from the Glasses page. The preview bundles no app catalogue, so the headline names no count (it said 20 whatever
# the catalogue held), and the page opens on the tab its title names.
APPS_WORDS={'en':{'tabs':['My apps','App Gallery','Developer guide'],'headline':'Connect your own server and create your own small apps.'},
            'zh-Hans':{'tabs':['我的应用','应用广场','开发指南'],'headline':'连接你自己的 Server，创造自己的小应用。'}}
def check_apps(screen,report,lang,stem):
    tag=' in '+str(stem);w=APPS_WORDS[lang];facts={}
    for f in report['kit']:facts.setdefault(f['id'],f)
    assert report['controllerClass']=='TAPLibrary','not My apps'+tag
    tabs=facts.get('apps-sections');assert tabs and tabs['segments']==w['tabs'] and tabs['selected']==0 and tabs['segments'][0]==report['screen'],'opens on the tab its title names'+tag+': '+str(tabs)
    assert [len(s['rows']) for s in report['sections']]==[2,4],'the My apps tab: install, then four slots'+tag
    headline=facts.get('apps-headline');assert headline and headline['text']==w['headline'] and not re.search(r'[0-9]',headline['text']),'the count is the catalogue\'s'+tag+': '+str(headline)
def check_panel(screen,report,lang,stem):
    assert report['controllerClass']==PANELS[screen],'not the real panel in '+str(stem)+': '+report['controllerClass']
    if screen in ('nav','nav-active'):
        nav=report['navigation'];active=screen=='nav-active'
        assert nav['routeLoaded'] and nav['metrics'].strip() and nav['title'].strip(),'stub route did not reach the panel: '+str(stem)
        assert nav['navigating']==active,'wrong navigation state in '+str(stem)
        assert nav['endVisible']==active,'End must show only while navigating: '+str(stem)
        assert nav['startVisible']!=active,'Start must hide while navigating: '+str(stem)
        assert nav['lastActionOnScreen'],'the last action button is clipped or off screen (Apple Maps unreachable): '+str(stem)+' '+nav['lastActionFrame']
        assert nav['modeControlVisible']!=active,'Walk/Cycle/Drive must be hidden while navigating and shown otherwise: '+str(stem)
        assert not active or nav['searchText'].strip(),'the collapsed top card must still show the destination: '+str(stem)
        # Options: Position (a value row with its choice page), Nearby roads and Keep glasses display on (switches), in that
        # order, each one element read as title and state; the footer says leaving the page does not end the trip.
        w=NAV_WORDS[lang];opts=nav['options']
        assert nav['optionsVisible'] and nav['optionsHeader']==w['header'] and nav['optionsFooter']==w['footer'],'the Options group, its header and footer: '+str(stem)
        assert [o['id'] for o in opts]==['nav-option-source','nav-option-roads','nav-option-display'],'the settings are the Options rows, Position first (no simulation start with Live): '+str(stem)+' '+str([o['id'] for o in opts])
        source,roads,display=opts
        assert source['label']==w['position'] and source['value']==w['live'] and source['chevron'] and source['button'] and source['switchOn'] is None,'Position shows Live and opens its choice page: '+str(stem)+' '+str(source)
        for row,title in ((roads,w['roads']),(display,w['display'])):
            assert row['label']==title and row['switchOn'] in (True,False) and not row['chevron'],'a switch row: '+str(stem)+' '+str(row)
            assert row['value'] in ((w['on'],'1') if row['switchOn'] else (w['off'],'0')),'the switch row reads its state: '+str(stem)+' '+str(row)
        # At rest every setting and the footer are on screen, as drawn, not one scroll away. The status notes sit under the
        # buttons, or at accessibility sizes in the details above Options, never under the whole group.
        if report['contentSizeCategory']==STANDARD_SIZE:
            assert all(o['onScreen'] for o in opts) and nav['optionsFooterOnScreen'],'every Options row and the footer show at rest: '+str(stem)+' '+str([o['onScreen'] for o in opts])
            assert nav['notes']=='footer','the status notes sit under the buttons: '+str(stem)+' '+nav['notes']
        else:assert nav['notes']=='beforeOptions','at large text the status notes come before Options: '+str(stem)+' '+nav['notes']
        # The ⋯ menu: actions only (Reconnect glasses during a trip, the route's steps, About), no setting.
        assert nav['menu']==([w['reconnect']] if active else [])+[w['steps'],w['about']],'the ⋯ menu holds actions only: '+str(stem)+' '+str(nav['menu'])
    else:
        assert report['sections'] and any(s['rows'] for s in report['sections']),'captions fixture rendered no rows: '+str(stem)
        # Never "Nothing leaves this iPhone" while glasses sync sends the caption text to the glasses.
        lang='zh-Hans' if report['preferredLanguage'].startswith('zh') else 'en'
        pills=[f for f in report['kit'] if f['id']=='captions-privacy']
        assert len(pills)==1 and pills[0]['label']==CAPTION_PRIVACY[lang] and pills[0]['element'] and not pills[0]['hidden'],'the privacy pill with glasses sync: '+str(stem)+' '+str(pills)
def check_knowledge(screen,report,lang,stem):
    tag=' in '+str(stem);w=KNOWLEDGE_WORDS[lang];rows=[r for s in report['sections'] for r in s['rows']]
    if screen=='knowledge-agent':
        assert report['controllerClass']=='TIOKitChoiceController' and report['screen']=='Agent','not the Agent list'+tag+': '+report['controllerClass']
        assert [r['axLabel'] for r in rows]==KNOWLEDGE_AGENTS,'every agent is listed'+tag
        assert [r['axSelected'] for r in rows]==[1,0,0,0,0] and rows[0]['enabled'] and rows[0]['axDimmed']==0,'Codex, the one with an executor, is current and can be chosen'+tag
        assert all(not r['enabled'] and r['axDimmed']==1 and r['axValue']==w['reason'] for r in rows[1:]),'the others are greyed with the reason'+tag
    else:
        assert report['controllerClass']=='TIOKnowledgePanel' and report['screen']==w['page'],'not the Knowledge page'+tag+': '+report['controllerClass']
        agent=[r for r in rows if r['id']=='knowledge-agent']
        assert len(agent)==1 and agent[0]['axLabel']=='Agent' and agent[0]['axValue']==w['legacy'] and agent[0]['enabled'],'the stored agent says it has no executor'+tag+': '+str(agent)
        assert rows[0]['switchOn'] is False,'the knowledge tool is off without an executor'+tag
def check(root,screens):
    receipts=[]
    for screen in screens:
        shas={}
        for suffix,lang,look,size in matrix():
            stem=root/(screen+suffix);png=stem.with_suffix('.png');report=json.loads(stem.with_suffix('.json').read_text())
            assert png.stat().st_size>20000 and report['deviceIO'] is False and report['hardwareValidated'] is False
            assert report['preferredLanguage'].startswith(lang),'wrong process language in '+str(stem)
            assert report['interfaceStyle']==look,'wrong appearance in '+str(stem)+': '+report['interfaceStyle']
            assert report['contentSizeCategory']==size,'wrong text size in '+str(stem)+': '+report['contentSizeCategory']
            if screen in LOCALIZED_TITLE:assert not han(report['screen']) if lang=='en' else han(report['screen']),'wrong UI language: '+str(stem)
            if screen in TABLE_SCREENS:check_table(screen,report,lang,stem,size)
            if screen in LAYOUT_SCREENS:check_layout(screen,report,lang,stem,size)
            if screen in PANELS:check_panel(screen,report,lang,stem)
            if screen in BENCH_SCREENS:check_bench(screen,report,lang,stem,size)
            if screen in LOCK_SCREENS:check_lock(screen,report,lang,stem,size)
            if screen in LOCK_UNAVAILABLE:check_lock_unavailable(screen,report,lang,stem)
            if screen in BATTERY_SCREENS:check_battery(screen,report,lang,stem)
            if screen in BATTERY_UNAVAILABLE:check_battery_unavailable(screen,report,lang,stem)
            if screen in BATTERY_HOLD:check_battery_hold(screen,report,lang,stem)
            if screen in BATTERY_LOG:check_battery_log(screen,report,lang,stem)
            if screen in BATTERY_LIMIT:check_battery_limit(screen,report,lang,stem)
            if screen in KIT_SCREENS:check_kit(screen,report,lang,stem,size)
            if screen in HUB_PAGES:check_hub(screen,report,lang,stem,size)
            if screen in CHOICE_PAGES:check_choice(screen,report,lang,stem)
            if screen in FORM_PAGES:check_form(screen,report,lang,stem,size)
            if screen=='tray':check_tray(screen,report,lang,stem)
            if screen in CAMERA_SCREENS or screen=='camera-quality':check_camera(screen,report,lang,stem)
            if screen in RECORDINGS_SCREENS:check_recordings(screen,report,lang,stem,size)
            if screen in KNOWLEDGE_SCREENS:check_knowledge(screen,report,lang,stem)
            if screen in FOCUS_SCREENS or screen=='focus-minutes':check_focus(screen,report,lang,stem)
            if screen in TILE_SCREENS:check_tiles(screen,report,lang,stem)
            if screen in MUSIC_SCREENS:check_music(screen,report,lang,stem)
            if screen=='push-developerApps':check_apps(screen,report,lang,stem)
            sha=hashlib.sha256(png.read_bytes()).hexdigest();shas[(lang,look,size)]=sha
            receipts.append({'screen':screen,'language':lang,'appearance':look,'contentSize':size,'sha256':sha,'sections':len(report['sections'])})
        for lang in LANGS:
            assert shas[(lang,'light',STANDARD_SIZE)]!=shas[(lang,'dark',STANDARD_SIZE)],screen+' '+lang+': light and dark shots are identical'
        assert shas[('en','light',STANDARD_SIZE)]!=shas[('en','light',AX_SIZE)],screen+': accessibility size shot is identical to the default size'
    (root/'tmg4-check.json').write_text(json.dumps({'passed':True,'matrix':[[s,l,a,c] for s,l,a,c in matrix()],'screens':receipts,'deviceIO':False,'hardwareValidated':False},indent=2)+'\n')
    print('PREVIEW MATRIX PASS: '+str(len(receipts))+' shots ('+str(len(screens))+' screens x '+str(len(matrix()))+')')
if __name__=='__main__':check(Path(sys.argv[1]),sys.argv[2:])
