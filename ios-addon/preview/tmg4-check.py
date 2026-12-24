"""Assert the real injected UI report and the preview shot matrix.

Every screen is shot in the same matrix (preview/shoot.sh):
  EN and ZH-Hans x light and dark at the default text size, plus one accessibility
  content-size pass (EN, light).  Stems are <screen>-<lang>-<appearance> and
  <screen>-en-light-ax.  Each report records the interface style and content-size
  category the process actually rendered with, so a shot cannot pass on a simulator
  that ignored the requested setting.  With --one-pass each screen was opened once, in
  English and light at the default text size.
"""
from pathlib import Path
import hashlib,json,re,sys

LANGS=('en','zh-Hans')
APPEARANCES=('light','dark')
STANDARD_SIZE='UICTContentSizeCategoryL'
AX_SIZE='UICTContentSizeCategoryAccessibilityXXXL'
KNOB_STEP_SCREENS=('knob-tmg9','knob-tmg9-confirmed','knob-tmg9-failed','knob-tmg9-sending','knob-tmg9-left','knob-tmg8','knob-fast','knob-fast-saved','knob-fast-late')
TABLE_SCREENS=('tiles','tiles-v2','tiles-v3','tiles-v4','runtime','knob')
# Screens whose navigation title is localized today; the others only assert the process language.
BENCH_SCREENS=('push-testBench','bench-lyrics','bench-song','bench-card','bench-timer')
# The Glasses lock page with canned glasses (docs/lock-design.md §4): screen -> (phase, switch on, the card's action id or None,
# wrong tries). lock-saved and lock-failed set After folding to 10 min on the page; lock-unread has glasses that never answer;
# lock-update a glasses update that was started (no action, nothing sent); lock-nomotion the worn switch on without head motion.
LOCK_SCREENS={'lock-off':('off',False,None,0),'lock-unlocked':('unlocked',True,'lock-lock-now',0),'lock-locked':('locked',True,'lock-unlock',0),'lock-wrong':('locked',True,'lock-unlock',3),
              'lock-saved':('unlocked',True,'lock-lock-now',0),'lock-failed':('unlocked',True,'lock-lock-now',0),'lock-unread':('unknown',False,'lock-read',0),
              'lock-update':('unknown',False,None,0),'lock-nomotion':('unlocked',True,'lock-lock-now',0)}
# A timer chosen on the page: screen -> (the value After folding shows, the state it says, the fold time the card names).
LOCK_SAVES={'lock-saved':(10,'saved',10),'lock-failed':(10,'notSaved',5)}
# The unavailable page every Turbo page shows when it cannot work here (TIOKit.h TIOKitUnavailableView; the
# lock's hub row is always there): screen -> (the page, the cause). Glasses not connected offers Try again; Needs newer
# firmware offers Update firmware, since the preview's host has Glasses firmware.
UNAVAILABLE_SCREENS={'battery-unsupported':('battery','firmware'),'battery-none':('battery','connect'),'battery-lab-none':('batteryLab','connect'),
                     'lock-unsupported':('lock','firmware'),'lock-none':('lock','connect')}
UNAVAILABLE_WORDS={'en':{'connect':('Glasses not connected','Turn them on and keep them near this phone.','Try again'),
                         'firmware':('Needs newer firmware','Update the glasses firmware, then open this page again.','Update firmware'),
                         'battery':'Battery','batteryLab':'Battery lab','lock':'Glasses lock'},
    'zh-Hans':{'connect':('眼镜未连接','请打开眼镜，并放在这部手机附近。','重试'),
               'firmware':('需要更新的固件','请先更新眼镜固件，再打开此页面。','更新固件'),
               'battery':'电池','batteryLab':'电池实验室','lock':'眼镜锁'}}
# The Battery page with canned glasses (docs/battery-design.md §5): screen -> (the sides that show values, the level
# each gauge shows, the charge limit row: 'needs' for glasses without the limit, 'held' for TMG20 glasses holding at 80 %,
# 'off' for TMG20 glasses before a level is chosen).
BATTERY_SCREENS={'battery-ok':(('left','right'),(84,84),'needs'),'battery-right-unreadable':(('left',),(84,None),'needs'),
                 'battery-tmg18':(('left','right'),(84,84),'needs'),'battery-limit':(('left','right'),(80,80),'held'),
                 'battery-limit-off':(('left','right'),(80,80),'off')}
# Developer › Battery lab: the hold, the log and the limit's details moved there from the Battery page.
BATTERY_HOLD=('battery-holding',)   # TMG19 glasses during a 10 s hold (docs/battery-design.md §7)
BATTERY_LOG=('battery-recording',)   # The battery log recording, one sample taken
# Raw values open: TMG20 glasses holding both sides at the 80 % charge limit, TMG18 glasses (no hold, no chip flags) and
# TMG19 glasses whose right chip answers no register.
BATTERY_LAB=('battery-lab','battery-lab-tmg18','battery-lab-right-unreadable')
BATTERY_READINGS=('battery-readings','battery-readings-right-unreadable')   # All readings, behind the Battery page (TMG19)
BATTERY_TMG18=('battery-tmg18','battery-lab-tmg18')   # TMG18 glasses: 4 pages, no hold
BATTERY_RIGHT_DEAD=('battery-right-unreadable','battery-lab-right-unreadable','battery-readings-right-unreadable')
BATTERY_CHOICE=('battery-limit-choice',)   # the level list the Charge limit row opens, 80 % chosen
# The Battery page popped together with All readings over it while it reads slow glasses: the Glasses page under it shows
# what the shared link does then. Closed while covered, the page ends its readout as it does when it leaves by itself.
# battery-closed-background: the same after a trip to the background (which uncovers nothing) and a pull to refresh in All
# readings, so the readout running at Close is the one All readings started over the covered page.
BATTERY_CLOSED={screen:{'en':('Glasses','Reading stopped.'),'zh-Hans':('眼镜','已停止读取。')} for screen in ('battery-closed','battery-closed-background')}
# The shared building blocks of the new phone structure (TIOKit.h) on canned data (PreviewFixtures.m, TIOPreviewKitController).
KIT_SCREENS=('kit-home','kit-settings','kit-choice','kit-form')
# The Turbo pages (Addon.m TIOPanel on ResearchCatalog.m) as the preview builds them (MapKit, image lab and display phone on;
# no Apple AI, no wire log): screen -> [(English group title, Chinese group title, row ids)]. Home's tiles are in its header,
# and Home has no group under them: Transcript cleanup and Lifelog are on the Recordings page.
HUB_PAGES={
 'hub':[],
 'hub-running':[],   # Home during a trip and a focus timer (PreviewFixtures.m TIOPreviewStartTrip)
 'glasses':[('Firmware','固件',['experimentalOTA']),('On the glasses','眼镜上',['menuLayout','board','developerApps','reminders','textSize']),
            ('Protect','保护',['glassesLock','chargeLimit']),('','',['glassesBattery'])],
 'settings':[('Assistant','助手',['mode','api','hermes','search','knowledge','aboutMe']),('Voice','语音',['tts','pauseMusic','ttsSpeed','exit']),
             ('Privacy and data','隐私与数据',['capture','history','archive']),('App','应用',['language']),('','',['about','fontLicenses','developer'])],
 'developer':[('Logs','日志',['glassesLog','sensorLog','flashDump','glassesShot']),('Status','状态',['status','languageStatus','diagnosticsRuntime','glassesShell','tools','prompt','cameraCounters','notifCounts']),
              ('Tests','测试',['testReplies','ttsTest','todoTest']),
              ('Labs','实验室',['batteryLab','headingProbe','testBench','displayPhone','imageRXLab','clenchLab','dashboardEditor','dashboardCard','a2ui','subtitleHUD']),('Tools','工具',['featureCodes'])]}
# settings-unset: Settings with Custom model chosen and no endpoint (preview/Main.m), so Answer with says nothing answers.
HUB_PAGES['settings-unset']=HUB_PAGES['settings']
# settings-nokey: Custom model chosen with an endpoint and a model but no key, which TIORequest refuses the same way.
HUB_PAGES['settings-nokey']=HUB_PAGES['settings']
# Every screen that is the Settings page, so a check that applies to Settings applies to its variants too.
SETTINGS_SCREENS=('settings','settings-unset','settings-nokey')
HUB_TILES=['navigation','camera','focus','music','localTranslation','recordings']
HUB_SWITCHES={'tts','pauseMusic','capture','testReplies'}
# Home's strips for the preview's trip: Coit Tower, 11 minutes left; the focus timer has no End.
HUB_RUNNING={'en':{'trip':'Navigating to Coit Tower','end':'End','running':'Running','focus':'Focus timer','captions':'Live captions'},
             'zh-Hans':{'trip':'正在导航前往Coit Tower','end':'结束','running':'运行中','focus':'专注计时','captions':'实时字幕'}}
# Home's Recordings and Music tiles as VoiceOver reads them in the preview: no prepared audio files, no song followed.
HUB_TILE_STATES={'en':{'recordings':'Recordings, No audio yet','music':'Music'},'zh-Hans':{'recordings':'录音, 还没有音频','music':'音乐'}}
HUB_ACTIONS={'ttsTest','archive'}
# Values the preview's state fixes: no glasses, the language setting on automatic, an empty conversation memory, the
# RayNeo assistant answering. With no glasses the charge limit cannot be chosen (the Battery page's guard), so its row is
# greyed with why; the glasses shell's row too (GlassesShellUI.h), until glasses report its caps bit.
HUB_VALUES={'en':{'language':'Automatic','history':'0 of 50','exit':'Not on this version','chargeLimit':'Not connected','textSize':'Not connected','glassesShell':'Not connected','mode':'RayNeo assistant'},
            'zh-Hans':{'language':'自动','history':'0 / 50','exit':'此版本不可用','chargeLimit':'未连接','textSize':'未连接','glassesShell':'未连接','mode':'RayNeo 助手'}}
# Values a screen's own state changes: Answer with names what answers, and with Custom model chosen but no endpoint nothing does.
HUB_SCREEN_VALUES={'settings-unset':{'en':{'mode':'No answer'},'zh-Hans':{'mode':'无法回答'}}}
HUB_SCREEN_VALUES['settings-nokey']=HUB_SCREEN_VALUES['settings-unset']
HUB_UNAVAILABLE=('exit','chargeLimit','textSize','glassesShell')
LOCALIZED_TITLE=('tiles','tiles-v2','tiles-v3','tiles-v4','layout','layout-tmg7','layout-failed','layout-unread','runtime','knob','captions')+KNOB_STEP_SCREENS+BENCH_SCREENS+tuple(LOCK_SCREENS)+tuple(UNAVAILABLE_SCREENS)+tuple(BATTERY_SCREENS)+BATTERY_HOLD+BATTERY_LOG+BATTERY_LAB+BATTERY_READINGS+BATTERY_CHOICE+tuple(BATTERY_CLOSED)+KIT_SCREENS[1:]+('glasses','settings','settings-unset','settings-nokey','developer','confirm-capture','confirm-capture-answered','confirm-capture-cancelled','info-settings','info-clenchLab','info-knowledge')
LOCALIZED_TITLE+=('layout-10722','layout-10722-rows','layout-unknown')
LOCALIZED_TITLE+=('push-api','push-api-saved','push-search','push-search-saved','push-aboutMe','push-aboutMe-saved')   # the form pages (FORM_PAGES below)
# Glasses › Menu and wheel (MenuLayoutUI.m) with canned glasses: TMG8 (carousel stored), older glasses (three rows, Carousel disabled),
# a refused layout, a layout read that could not be sent, and the wheel step fixtures.
# The last three: glasses on Strix OS 1.0.7.22 (carousel, three rows), and glasses whose Strix OS and tiles are not known.
LAYOUT_SCREENS=('layout','layout-tmg7','layout-failed','layout-unread')+KNOB_STEP_SCREENS+('layout-10722','layout-10722-rows','layout-unknown')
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
                 'stopped':'Lifelog is not running','noSaved':'No saved audio','noLifelog':'Lifelog audio cannot be saved on this version.','files':['Team sync.m4a','Interview with Dana.mp3'],'copy':'copy'},
           'zh-Hans':{'title':'录音','segments':['音频','文字','全天智记'],'noAudio':'还没有音频','text':'导入转写文字','import':'导入 TXT 或 MD',
                 'groups':['文字','音频'],'saved':'已保存音频','savedText':'已保存文字','save':'保存音频','unavailable':'此版本不可用',
                 'stopped':'全天智记未运行','noSaved':'没有已保存的音频','noLifelog':'此版本无法保存全天智记的音频。','files':['周会.m4a','采访记录.mp3'],'copy':'副本'}}
# Navigation: the settings are Options rows that show their state (both fixtures choose Live), and the ⋯ menu holds actions only.
NAV_WORDS={'en':{'header':'Options','footer':'The trip keeps running when you leave this page.','position':'Position','live':'Live','roads':'Nearby roads','area':'Map without a route',
                 'display':'Keep glasses display on','on':'On','off':'Off','reconnect':'Reconnect glasses','steps':'Route steps','asked':'Map requests from glasses','about':'About background guidance'},
           'zh-Hans':{'header':'选项','footer':'离开本页后，行程仍会继续。','position':'位置','live':'实时','roads':'周边道路','area':'无路线时的地图',
                      'display':'眼镜屏幕常亮','on':'开','off':'关','reconnect':'重新连接眼镜','steps':'路线步骤','asked':'眼镜的地图请求','about':'关于后台导航'}}

# Developer › Glasses runtime: the recovery backup with canned glasses (TDPhoneUI.m TDPhonePreviewController): screen -> (the
# verdict, the File list row, the Files to restore row). Every page has the group; glasses that do not report it say so.
RUNTIME_BACKUP={'runtime-backup':(('Backup looks complete','备份看起来完整'),('Parses; lists the installer','可解析；列出了安装程序'),('7 listed · 7 present','列出 7 · 存在 7')),
    'runtime-backup-missing':(('Backup missing','没有备份'),('Not found','未找到'),('Not reported','未报告')),
    'runtime-backup-incomplete':(('Backup looks incomplete','备份看起来不完整'),('Parses; lists the installer','可解析；列出了安装程序'),('7 listed · 6 present · 1 missing','列出 7 · 存在 6 · 缺失 1')),
    'runtime-backup-unchecked':(('Not checked','未检查'),('Not checked','未检查'),('Not checked','未检查')),
    'runtime-backup-older':(('Not checked','未检查'),('Not checked','未检查'),('Not checked','未检查')),
    'runtime-backup-unreported':(('Cannot tell','无法判断'),('Not reported','未报告'),('Not reported','未报告'))}
# With a refresh state (glasses on 1.0.7.22): no row about a copy after the last update, and a footer of its own.
RUNTIME_REFRESH={'runtime-backup-verified':(('Backup complete','备份完整'),('Parses; lists the installer','可解析；列出了安装程序'),('7 listed · 7 present','列出 7 · 存在 7')),
    'runtime-backup-running':(('Backup in progress','正在备份'),('Not found','未找到'),('Not reported','未报告')),
    'runtime-backup-previous':(("Older version's backup",'旧版本的备份'),('Parses; lists the installer','可解析；列出了安装程序'),('7 listed · 7 present','列出 7 · 存在 7'))}
RUNTIME_BACKUP.update(RUNTIME_REFRESH)
RUNTIME_BACKUP['runtime-spare-bluetooth']=RUNTIME_BACKUP['runtime-current']=RUNTIME_BACKUP['runtime-backup'];RUNTIME_BACKUP['runtime']=RUNTIME_BACKUP['knob']=RUNTIME_BACKUP['runtime-backup-unreported']
# Developer › Flash copy with canned glasses (FlashCopyFixtures.m): screen -> (state, rows of each group, the row that starts or
# goes on: its title and, when it is greyed, why; a piece of the state's detail).
FLASH_COPY={'flashcopy-new':(('No copy yet','尚无副本'),[['status','backup','run'],[],[]],('Copy flash','复制闪存'),None,None),
    'flashcopy-older':(('No copy yet','尚无副本'),[['status','backup','run'],[],[]],('Copy flash','复制闪存'),('Needs newer firmware','需要更新的固件'),None),
    'flashcopy-first':(('Not complete','未完成'),[['status','backup','run'],[],['share','delete']],('Continue copying','继续复制'),None,('takes up to about 11 min','最多约需 11 分钟')),
    'flashcopy-refused':(('Not complete','未完成'),[['status','backup','run'],['personal'],['share','delete']],('Continue copying','继续复制'),('Switch off Record channel traffic and Start recording at launch on the Wire log page.','请在“通信记录”页关闭“记录通道通信”和“启动时自动开始记录”。'),None),
    'flashcopy-outdated':(('Out of date','已过时'),[['status','again'],[],[]],None,None,('A new copy is needed','需要重新复制')),
    'flashcopy-running':(('Copying…','正在复制…'),[['status','backup','run'],[],[]],('Stop','停止'),None,('96 KB/s','96 KB/s')),
    'flashcopy-finished':(('Complete','已完成'),[['status','backup','run'],['personal'],['share','delete']],('Copy flash','复制闪存'),('Complete','已完成'),('58.1 MB','58.1 MB')),
    'flashcopy-installing':(('No copy yet','尚无副本'),[['status','backup','run'],[],[]],('Copy flash','复制闪存'),('Close RayNeo completely and open it again after the flash.','刷写完成后，请彻底关闭 RayNeo 再重新打开。'),None),
    'flashcopy-other':(('Complete, of other firmware','已完成，来自其他固件'),[['status','backup','run'],['personal'],['share','delete']],('Copy flash','复制闪存'),
        ("The glasses changed since this copy was started: they have other firmware or another recovery backup. A new copy is needed.",'这份副本开始后，眼镜已发生变化：固件或恢复备份与之前不同。需要重新复制。'),('58.1 MB','58.1 MB')),
    'flashcopy-temperature':(('Not complete','未完成'),[['status','backup','run'],[],['share','delete']],('Continue copying','继续复制'),None,('wait 5 minutes and try again','等待 5 分钟后再试')),
    'flashcopy-noanswer':(('Not complete','未完成'),[['status','backup','run'],[],['share','delete']],('Continue copying','继续复制'),None,
        ('No answer from the glasses. Turn Bluetooth off in Settings, wait 10 seconds and turn it on again. Never tap Unpair, Unbind, Remove or Forget This Device. Then try again.',
         '眼镜没有回应。请在“设置”中关闭蓝牙，等待 10 秒后重新打开。切勿轻点“解绑”“取消配对”“移除”或“忽略此设备”。然后再试。')),
    'flashcopy-transfer':(('Not complete','未完成'),[['status','backup','run'],[],['share','delete']],('Continue copying','继续复制'),None,
        ('A part did not arrive whole after three tries. If notifications or other glasses functions have stopped too, turn Bluetooth off in Settings, wait 10 seconds and turn it on again. Never tap Unpair, Unbind, Remove or Forget This Device. Then try again.',
         '某一段尝试三次后仍未完整收到。如果通知或其他眼镜功能也停止响应，请在“设置”中关闭蓝牙，等待 10 秒后重新打开。切勿轻点“解绑”“取消配对”“移除”或“忽略此设备”。然后再试。')),
    'flashcopy-installer-a':(('No copy yet','尚无副本'),[['status','backup','run'],[],[]],('Copy flash','复制闪存'),None,None),
    'flashcopy-installer-b':(('No copy yet','尚无副本'),[['status','backup','run'],[],[]],('Copy flash','复制闪存'),None,None)}
# The amount (flashDump.detail.amount): what is there, of the 58.1 MB, with a whole percent that reads 100
# only for a whole copy. Every screen of a started copy that hasn't changed under it shows it.
FLASH_AMOUNT={'en':r'\d+\.\d MB of 58\.1 MB \((\d+) %\)','zh-Hans':r'\d+\.\d MB / 58\.1 MB（(\d+)%）'}
FLASH_AMOUNT_SCREENS={'flashcopy-first':False,'flashcopy-refused':False,'flashcopy-running':False,'flashcopy-noanswer':False,'flashcopy-transfer':False,
                      'flashcopy-finished':True,'flashcopy-other':True}   # True: the whole copy, 100 %
# The installer's group ends the page on every one of them: the value, and why the mark cannot be read now.
INSTALLER={'flashcopy-installer-a':(('A','A'),None),'flashcopy-installer-b':(('B','B'),None),
    'flashcopy-older':(('Not read','未读取'),('Needs newer firmware','需要更新的固件')),
    'flashcopy-running':(('Not read','未读取'),('Not while the flash copy runs.','复制闪存期间不可用。')),
    'flashcopy-installing':(('Not read','未读取'),('Close RayNeo completely and open it again after the flash.','刷写完成后，请彻底关闭 RayNeo 再重新打开。'))}
LOCALIZED_TITLE+=tuple(RUNTIME_BACKUP)+tuple(FLASH_COPY)+('push-diagnosticsRuntime','push-notifCounts','push-notifCounts-saved')

def han(s):return any('㐀'<=c<='鿿' for c in s)
ONE_PASS=False   # --one-pass: each screen once, English and light (the release gate)
def matrix():
    """(suffix, language, appearance, content-size category) for every shot of a screen."""
    if ONE_PASS:return [('-en-light','en','light',STANDARD_SIZE)]
    cells=[('-'+lang+'-'+look,lang,look,STANDARD_SIZE) for look in APPEARANCES for lang in LANGS]
    return cells+[('-en-light-ax','en','light',AX_SIZE)]
def backup_group(report):
    """The recovery backup's group on Glasses runtime, found by its verdict row."""
    found=[s for s in report['sections'] if s['rows'] and s['rows'][0]['id']=='backup-verdict'];assert len(found)==1,'one recovery backup group'
    return found[0]
def check_component(screen,report,lang,stem):
    """The editor's properties page of an icon, as its toolbar opens it: position, size and the icon."""
    assert report['screen']==('组件属性' if lang=='zh-Hans' else 'Properties') and [len(s['rows']) for s in report['sections']]==[5],'the component page in '+str(stem)+': '+report['screen']
def check_runtime_backup(screen,report,lang,stem):
    tag=' in '+str(stem);i=lang=='zh-Hans';rows=backup_group(report)['rows'];verdict,manifest,members=RUNTIME_BACKUP[screen]
    assert len(rows)==(5 if screen in RUNTIME_REFRESH else 6) and rows[0]['title']==verdict[i] and rows[0]['status'].strip(),'the verdict and its reason'+tag+': '+rows[0]['title']
    assert rows[1]['status']==manifest[i] and rows[2]['status'].startswith(members[i]),'the file list and its files'+tag+': '+rows[1]['status']+' / '+rows[2]['status']
    spare=[r for s in report['sections'] for r in s['rows'] if r['id']=='runtime-spare-bluetooth']
    assert len(spare)==(screen=='runtime-spare-bluetooth'),'the Bluetooth line only on the spare file'+tag
    # The canned glasses send a build code that no release has. Without a current answer no firmware is named.
    build=('Not known','未知')[i] if screen in ('runtime-backup-unchecked','runtime-backup-older') else ('Cuckoo OS, unknown build','咕咕OS，未知构建')[i]+'\n'+'4'*64
    assert report['sections'][0]['rows'][1]['status']==build,'the running firmware'+tag+': '+report['sections'][0]['rows'][1]['status']
    if screen not in ('runtime','knob','runtime-current'):assert (spare or rows[:1])[0]['rendered'],'the row to look at is on screen'+tag
def check_flash_copy(screen,report,lang,stem):
    tag=' in '+str(stem);i=lang=='zh-Hans';state,groups,run,why,detail=FLASH_COPY[screen];sections=report['sections']
    assert report['controllerClass']=='TIOFlashDumpPage','not the Flash copy page'+tag+': '+report['controllerClass']
    assert [[r['id'] for r in s['rows']] for s in sections]==[['flash-dump-'+k for k in g] for g in groups+[['installer','installer-read']] if g],'rows'+tag+': '+str([[r['id'] for r in s['rows']] for s in sections])
    rows={r['id'][11:]:r for s in sections for r in s['rows']}
    assert rows['status']['axValue']==state[i] and (not detail or detail[i] in rows['status']['axLabel']),'the state and its detail'+tag+': '+rows['status']['axLabel']+' / '+rows['status']['axValue']
    if screen in FLASH_AMOUNT_SCREENS:
        found=re.search(FLASH_AMOUNT[lang],rows['status']['axLabel']);assert found,'the amount with its percent'+tag+': '+rows['status']['axLabel']
        assert (int(found.group(1))==100)==FLASH_AMOUNT_SCREENS[screen],'100 % only for a whole copy'+tag+': '+found.group(0)
    # A word for why stands in the value, a sentence under the title (in the label).
    if run:assert (rows['run']['axLabel']==run[i] and rows['run'].get('axValue','')==(why[i] if why else '') or why and rows['run']['axLabel'].startswith(run[i]) and why[i].rstrip('.。') in rows['run']['axLabel']) and rows['run']['enabled']==(not why),'the start row'+tag+': '+str(rows['run'])
    mark,no=INSTALLER.get(screen,(('Not read','未读取'),None));read=rows['installer-read'];title=('Read installer mark','读取安装程序标记')[i]
    assert rows['installer']['axValue']==mark[i] and sections[-1]['title']==('Installer','安装程序')[i],'the installer in use'+tag+': '+str(rows['installer'])
    assert read['axLabel'].startswith(title) and read['enabled']==(not no) and (not no or no[i].rstrip('.。') in read['axLabel']+' '+read.get('axValue','')),'the row that reads the mark'+tag+': '+str(read)
    text=' '.join(r['axLabel']+' '+r['axValue'] for r in rows.values())+' '.join(s['footer'] for s in sections)
    assert 'flashDump.' not in text and (han(text) if i else not han(text)),'language'+tag
# Developer › Glasses shell with canned glasses (GlassesShellFixtures.m): screen -> (the groups after the switch, the status value, a
# text in the status, the commands enabled). The switch is on in all four; refused: glasses without caps bit 22, every command greyed
# with the word; result: ls of /mnt/nand_ota answered, its output and Save; error: the locked glasses refused, no output group.
SHELL_COMMANDS=['cmd-'+c for c in ('version','uptime','free','df','ls','stat','cat','ps','log','peek32','brstate')]
GLASSES_SHELL={'shell-idle':([['status'],SHELL_COMMANDS],('Ready','就绪'),None,True),
    'shell-refused':([['status'],SHELL_COMMANDS],('Not now','暂不可用'),('Needs newer firmware','需要更新的固件'),False),
    'shell-result':([['status'],SHELL_COMMANDS,['output','save']],('Done','完成'),('ls /mnt/nand_ota','ls /mnt/nand_ota'),True),
    'shell-error':([['status'],SHELL_COMMANDS],('Not done','未完成'),('Unlock the glasses first.','请先解锁眼镜。'),True)}
LOCALIZED_TITLE+=tuple(GLASSES_SHELL)
def check_glasses_shell(screen,report,lang,stem):
    """What VoiceOver gets (the report's vo* fields, read from every row's own accessibility elements, preview/Main.m SpokenRowFacts)."""
    tag=' in '+str(stem);i=lang=='zh-Hans';groups,state,detail,enabled=GLASSES_SHELL[screen];sections=report['sections']
    assert report['controllerClass']=='TIOGlassesShellPage','not the Glasses shell page'+tag+': '+report['controllerClass']
    assert [[r['id'] for r in s['rows']] for s in sections]==[['glasses-shell-switch']]+[['glasses-shell-'+k for k in g] for g in groups],'rows'+tag+': '+str([[r['id'] for r in s['rows']] for s in sections])
    rows={r['id'][14:]:r for s in sections for r in s['rows']}
    assert rows['switch']['switchOn'] is True,'the switch is on'+tag
    assert all(r['voElements']==1 for k,r in rows.items() if k!='output'),'one element a row'+tag+': '+str({k:r['voElements'] for k,r in rows.items()})
    assert rows['status']['voValue']==state[i] and (not detail or detail[i] in rows['status']['voLabel']),'the state and its detail'+tag+': '+rows['status']['voLabel']+' / '+rows['status']['voValue']
    for c in SHELL_COMMANDS:   # every command row is spoken, and names its command first
        assert rows[c]['voLabel'].startswith(c[4:]),'command '+c+' is not named in what VoiceOver reads'+tag+': '+repr(rows[c]['voLabel'])
        assert rows[c]['enabled']==enabled and rows[c]['voDimmed']==(not enabled),'the command '+c+tag
        if not enabled:assert rows[c]['voValue']==detail[i],'why, at '+c+tag+': '+rows[c]['voValue']
    if 'output' in rows:assert rows['output']['voLabel'] and rows['save']['voLabel'] and rows['save']['voButton'],'output and Save are spoken'+tag
    assert [s['title'] for s in sections][2:4]==[('Commands','命令')[i]]+([('Output','输出')[i]] if 'output' in rows else []),'group titles'+tag
    text=' '.join(r['voLabel']+' '+r['voValue'] for k,r in rows.items() if k!='output')+' '.join(s['footer'] for s in sections)
    assert 'shell.' not in text and (han(text) if i else not han(text)),'language'+tag
# Developer › Heading test with canned glasses (HeadingProbeFixtures.m): screen -> (the state, a text under it, the action row, is it
# enabled, the difference, the marks).
HEADING_PROBE={'heading-idle':(('Off','未运行'),None,'start',True,'–',0),
    'heading-running':(('Running','运行中'),None,'stop',True,'+6°',2),
    'heading-uncalibrated':(('Running','运行中'),('28° of 30°, up and down 9° of 15°','左右 28° / 30°，上下 9° / 15°'),'stop',True,'–',1),
    'heading-rejected':(('Running','运行中'),("refused the last calibration: readings don't fit each other (4)",'拒绝了上一次校准：读数互不相符（4）'),'stop',True,'–',1),
    'heading-neutral':(('Running','运行中'),('without a direction (reason 4)','没有方向（原因 4）'),'stop',True,'–',1),
    'heading-silent':(('No answer','没有回应'),("glasses' log",'眼镜日志'),'stop',True,'–',0),
    'heading-refused':(('Off','未运行'),('(-2)','（-2）'),'start',True,'–',0),
    'heading-trip':(('Off','未运行'),None,'start',False,'–',0)}
HEADING_PROBE['heading-marks']=HEADING_PROBE['heading-running']   # the same, scrolled to the marks
HEADING_PROBE['heading-details']=HEADING_PROBE['heading-rejected']   # the same, scrolled to the calibration
# The rows the glasses' word on their calibration fills: Stage, Left and right, Up and down, Last try.
HEADING_DETAILS={'heading-running':(('1 of 3','1 / 3'),('36° of 40°','36° / 40°'),('17° of 25°','17° / 25°'),('Accepted','已接受')),
    'heading-uncalibrated':(('0 of 3','0 / 3'),('28° of 30°','28° / 30°'),('9° of 15°','9° / 15°'),('None since the last (re)start','（重新）开始后无')),
    'heading-rejected':(('0 of 3','0 / 3'),('41° of 30°','41° / 30°'),('18° of 15°','18° / 15°'),("Refused: readings don't fit each other (4)",'已拒绝：读数互不相符（4）'))}
HEADING_DETAILS['heading-marks']=HEADING_DETAILS['heading-running'];HEADING_DETAILS['heading-details']=HEADING_DETAILS['heading-rejected']
LOCALIZED_TITLE+=tuple(HEADING_PROBE)
def check_heading_probe(screen,report,lang,stem):
    tag=' in '+str(stem);i=lang=='zh-Hans';state,detail,action,enabled,difference,marks=HEADING_PROBE[screen];sections=report['sections']
    assert report['controllerClass']=='TIOHeadingProbePage','not the Heading test page'+tag+': '+report['controllerClass']
    want=[['status',action],['dials','difference','mark'],['valid','reason','turn','confidence','mode','age','rate','first'],['ready','stage','sideways','upDown','cells','try','readings','restarts','quality','sensor']]+([['mark-'+str(n) for n in range(marks)]+['copy']] if marks else [])
    assert [[r['id'] for r in s['rows']] for s in sections]==[['heading-probe-'+k for k in g] for g in want],'rows'+tag+': '+str([[r['id'] for r in s['rows']] for s in sections])
    rows={r['id'][14:]:r for s in sections for r in s['rows']}
    assert rows['status']['voValue']==state[i] and (not detail or detail[i] in rows['status']['voLabel']),'the state and its detail'+tag+': '+rows['status']['voLabel']+' / '+rows['status']['voValue']
    assert rows[action]['enabled']==enabled and rows['mark']['enabled']==bool(marks) and rows['difference']['voValue']==difference,'the action, Mark and the difference'+tag
    told=tuple(rows[k]['voValue'] for k in ('stage','sideways','upDown','try'))
    assert told==tuple(w[i] for w in HEADING_DETAILS.get(screen,(('–','–'),)*4)),'what the glasses say about their calibration'+tag+': '+str(told)
    text=' '.join(r['voLabel']+' '+r['voValue'] for r in rows.values())+' '.join(s['title']+' '+s['footer'] for s in sections)
    assert 'headingProbe.' not in text and (han(text) if i else not han(text)),'language'+tag
# Developer › Glasses screenshot with canned glasses (GlassesShotFixtures.m): screen -> (the rows, the state and a text under it, why Take
# screenshot is greyed, the title over the picture).
SHOT_FREE=['eye','take','later'];SHOT_PICTURE=['taken','picture','save','share','delete']
GLASSES_SHOT={'screenshot-ready':([SHOT_FREE],None,None,None),
    'screenshot-firmware':([SHOT_FREE],None,('Needs newer firmware','需要更新的固件'),None),
    'screenshot-off':([SHOT_FREE],None,('switched Cuckoo OS off for this start','本次启动关闭了 Cuckoo OS'),None),
    'screenshot-taken':([SHOT_FREE,SHOT_PICTURE],None,None,('Picture','截图')),
    'screenshot-earlier':([['status']+SHOT_FREE,SHOT_PICTURE],(('Not taken','未截到'),('The glasses display is off','眼镜屏幕已关闭')),None,('Earlier picture','之前的截图')),
    'screenshot-counting':([['status','stop']],(('In 5 s','5 秒后'),None),None,None)}
LOCALIZED_TITLE+=tuple(GLASSES_SHOT)
def check_glasses_shot(screen,report,lang,stem):
    tag=' in '+str(stem);i=lang=='zh-Hans';groups,state,why,over=GLASSES_SHOT[screen];sections=report['sections']
    assert report['controllerClass']=='TIOGlassesShotPage','not the Glasses screenshot page'+tag+': '+report['controllerClass']
    assert [[r['id'] for r in s['rows']] for s in sections]==[['glasses-shot-'+k for k in g] for g in groups],'rows'+tag+': '+str([[r['id'] for r in s['rows']] for s in sections])
    rows={r['id'][13:]:r for s in sections for r in s['rows']}
    assert all(r['voElements']==1 and r['voLabel'] for r in rows.values()),'one spoken element a row'+tag+': '+str({k:r['voElements'] for k,r in rows.items()})
    if state:assert rows['status']['voValue']==state[0][i] and (not state[1] or state[1][i] in rows['status']['voLabel']),'the state and why'+tag+': '+rows['status']['voLabel']+' / '+rows['status']['voValue']
    if 'take' in rows:
        assert rows['take']['enabled']==rows['later']['enabled']==(not why),'the two actions'+tag
        assert not why or why[i] in rows['take']['voLabel']+rows['take']['voValue'],'why no picture may be taken'+tag+': '+rows['take']['voLabel']+' / '+rows['take']['voValue']
        assert rows['eye']['voValue']==('Left eye','左眼')[i],'the eye'+tag
    if over:assert sections[1]['title']==over[i] and rows['picture']['voValue']==rows['taken']['voValue']!='','the title over the picture, and its time'+tag+': '+sections[1]['title']
    text=' '.join(r['voLabel'] for r in rows.values())+' '.join(s['title']+' '+s['footer'] for s in sections)
    assert 'shot.' not in text and (han(text) if i else not han(text)),'language'+tag
NOTIF_COUNTS={'push-notifCounts':{},'push-notifCounts-saved':{'total':'4','delayUnder2s':'2','delay2to5s':'0','delay5to30s':'1','delayOver30s':'1','delayUnknown':'0',
    'bodyNearCap':'1','anyEmoji':'1','anyScript':'1','replacement':'0','repeatSameLink':'0','noName':'1','malformed':'0'}}
def check_notif_counts(screen,report,lang,stem):
    """Notification counts: no rows before the first arrival, then a value in every row and four latest lines without a title."""
    tag=' in '+str(stem);zh=lang=='zh-Hans';sections=report['sections'];want=NOTIF_COUNTS[screen]
    assert report['controllerClass']=='TIONotifReportPage','not the Notification counts page'+tag+': '+report['controllerClass']
    if not want:assert not sections,'rows without an arrival'+tag;return
    assert len(sections)==7,'five groups, the latest lines and Copy counts'+tag+': '+str(len(sections))
    assert [r['id'] for r in sections[-2]['rows']]==['notif-counts-latest-'+str(n) for n in range(4)] and [r['id'] for r in sections[-1]['rows']]==['notif-counts-copy'],'latest lines and Copy counts'+tag
    rows={r['id'][13:]:r for s in sections[:-2] for r in s['rows']}
    assert all(r['title'] and r['status'] for r in rows.values()),'a row without its title or value'+tag
    assert {k:rows[k]['status'] for k in want}==want,'counts'+tag+': '+str({k:rows[k]['status'] for k in want})
    texts=[s['title'] for s in sections[:-1]]+[r['title'] for s in sections for r in s['rows']]
    assert all(han(t)==zh for t in texts) and not any('notifCounts.' in t for t in texts),'language'+tag+': '+str([t for t in texts if han(t)!=zh])
    assert not any('Example' in r['title'] for r in sections[-2]['rows']),'a notification title in the latest lines'+tag
def check_table(screen,report,lang,stem,size):
    sections=report['sections'];text=' '.join([report['screen']]+[s['title'] for s in sections]+[str(r[k]) for s in sections for r in s['rows'] for k in ('title','status')])
    assert 'tmg4.' not in text,'untranslated key in '+str(stem)
    if screen in ('tiles','tiles-v2','tiles-v3','tiles-v4'):
        ours=7 if screen=='tiles-v4' else 6
        assert not report['editing'] or report['selectionWhileEditing'],'tile actions are unselectable while reordering'
        assert len(sections)==3 and len(sections[0]['rows'])==(0 if screen in ('tiles-v3','tiles-v4') else 7)
        assert not any(r['movable'] for r in sections[0]['rows'])
        custom=sections[1]['rows'];assert len(custom)==ours and all(r['movable'] for r in custom)
        assert all(r["editingSwitch"] for r in custom if r["switchOn"] is not None),"editing mode hid visibility controls"
        # At accessibility sizes the rows legitimately scroll past the first screen.
        assert size==AX_SIZE or all(r["rendered"] for r in custom),"custom tile fixture must be visible"
        switches=[r['switchOn'] for r in custom if r['switchOn'] is not None];assert len(switches)==ours-1 and switches.count(False)==2 and switches.count(True)==ours-3
        assert custom[0]['switchOn'] is None and custom[0]['accessory']==3,'Camera must stay visible in reversed fixture'
        # Glasses that answer in version 3: our six, reversed, under the names the 1.0.7.22 menu shows. Version 4 has the Tuner too.
        names={'en':['Camera','My Apps','Pomodoro','Music','Cuckoo Nav','Cuckoo Display'],'zh-Hans':['遥控拍照','我的应用','番茄时钟','音乐','咕咕导航','咕咕显示']}[lang]
        if screen=='tiles-v4':names.insert(2,{'en':'Tuner','zh-Hans':'调音器'}[lang])
        assert screen not in ('tiles-v3','tiles-v4') or [r['title'] for r in custom]==names,'tile names of 1.0.7.22 in '+str(stem)+': '+str([r['title'] for r in custom])
        assert {r['id'] for r in sections[2]['rows']}=={'tiles-read','tiles-save','tiles-reset'}
        # The order was read, so Save is offered with Read and Restore (tiles-unread pins the other side).
        assert all(r['enabled'] for r in sections[2]['rows']),'Save, Read and Restore once the order was read in '+str(stem)
    else:
        # Status, recovery backup, calibration, capture, resources, integrity. These glasses do not report the backup; its group
        # is there all the same and says so (check_runtime_backup). The wheel step moved to Glasses › Menu and wheel (check_layout).
        knob=[s for s in sections if any(r['id']=='knob-start' for r in s['rows'])];assert len(knob)==1,'one calibration group in '+str(stem)
        knob=knob[0]['rows']
        assert len(sections)==6 and len(sections[0]['rows'])==8 and len(backup_group(report)['rows'])==6 and len(knob)==5,'section shape in '+str(stem)
        assert {r['id'] for r in knob[2:]}=={'knob-start','knob-finish','knob-cancel'}
        if screen=='knob':assert '4800' in knob[1]['status'],'completed one-turn fixture missing'
        assert not any(r['id'].startswith('knob-step') for s in sections for r in s['rows']),'the wheel step is still on the runtime page in '+str(stem)
        # The fixture's older glasses (600 counts), and the D they report in the status rows.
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
    'knob-tmg9-left':(0,True,None,('on',450,'4.4',None,True)),
    'knob-fast':(0,True,None,('on',400,'5.0',None,True)),'knob-fast-saved':(0,True,None,('on',400,'5.0',None,True)),
    # The first read failed (Not read); the page's second read brought the layout, so that line is gone.
    'knob-fast-late':(0,True,None,('on',400,'5.0',None,True)),
    'layout-10722':(0,True,None,('on',400,'5.0',None,True)),'layout-10722-rows':(2,True,None,('on',400,'5.0',None,True)),
    'layout-unknown':(2,True,None,('on',400,'5.0',None,True))}
# The fast-turns row under the wheel step: (level word, save state). Any other screen: the reason the wheel step has, or newer firmware.
FAST_FIXTURES={'knob-fast':('fastNormal',None),'knob-fast-saved':('fastStrong','saved'),'knob-fast-late':('fastNormal',None)}
# What the lens preview's summary says besides the layout: the tile in focus, or that the tiles were not read. layout-unread has only the
# stock tiles of 1.0.6.11, because no order was read. layout-10722 hides Music, so RayNeo's first tile is in focus, under its new name.
MENU_FOCUS={'layout-10722':{'en':'Voice Memo focused','zh-Hans':'焦点在录音'},'layout-unread':{'en':'Recorder focused','zh-Hans':'焦点在录音'},'layout-unknown':{'en':'apps not read yet','zh-Hans':'应用尚未读取'}}
MENU_FOCUS_READ={'en':'Music focused','zh-Hans':'焦点在音乐'}
# The tiles the picture draws, as picture ids (MenuLens.h): RayNeo's nine on 1.0.7.22, then ours reversed without the hidden ones; nine empty
# squares once the link of glasses of unknown version has dropped.
STOCK_10722=[0,14,1,2,3,13,4,5,6]
MENU_TILES={'layout-10722':STOCK_10722+[12,11,10,8,7],'layout-10722-rows':STOCK_10722+[12,11,10,9],'layout-unknown':[15]*9}
# The wheel's words on 1.0.7.22 and on glasses of unknown version (GlassesVersion.h): the footer, and on 1.0.7.22 the items per turn.
MENU_FOOTER_ANY={'en':'Smaller steps move faster; on Strix OS 1.0.7.22 only inside Cuckoo pages.','zh-Hans':'步长越小，移动越快；在 Strix OS 1.0.7.22 上只在咕咕页面内有效。'}
MENU_PER_TURN_PAGES={'en':'inside Cuckoo pages','zh-Hans':'在咕咕页面内'}
MENU_WORDS={'en':{'layout':'Layout','wheel':'Wheel','tiles':'Tiles','step':'Wheel step','fast':'Fast turns','fastNormal':'Normal','fastStrong':'Strong','items':'items per turn','footer':'Smaller steps move the menu faster.','needs':'Needs newer firmware',
                  'carousel':'Carousel needs newer firmware.','unread':'Not read yet','tileRow':'Tile order and visibility','saved':'Saved on the glasses','notSaved':'Not saved','sending':'Sending…','notRead':'Not read'},
    'zh-Hans':{'layout':'布局','wheel':'旋钮','tiles':'入口','step':'旋钮步长','fast':'快速转动','fastNormal':'标准','fastStrong':'强','items':'每圈约','footer':'步长越小，菜单移动越快。','needs':'需要更新的固件',
               'carousel':'轮播需要更新的眼镜固件。','unread':'尚未读取','tileRow':'入口顺序与显示','saved':'已保存到眼镜','notSaved':'未保存','sending':'正在发送…','notRead':'未能读取'}}
def check_layout(screen,report,lang,stem,size):
    """The lens preview, the layout segments with their save line, the wheel step as one setting row and the tile order row. The first two
    rows are on screen at every size; at the accessibility size the wheel row's Retry may be below the fold, so it is checked when present."""
    selected,carousel,line,wheel=MENU_FIXTURES[screen];w=MENU_WORDS[lang];tag=' in '+str(stem);sections=report['sections']
    facts=report['layout'];kit={};[kit.setdefault(f['id'],[]).append(f) for f in report['kit']]
    assert report['controllerClass']=='TIOMenuLayoutUI','not the Menu and wheel page'+tag+': '+report['controllerClass']
    assert [[r['id'] for r in s['rows']] for s in sections]==[['layout-lens'],['layout-choice'],['knob-step','knob-fast'],['layout-tiles']],'rows'+tag
    assert [s['title'] for s in sections]==['',w['layout'],w['wheel'],w['tiles']],'group titles'+tag+': '+str([s['title'] for s in sections])
    assert 'segments' in facts and 'preview' in facts,'no layout segments or lens preview on screen'+tag
    segments=facts['segments']
    assert [x['title'] for x in segments]==SEGMENTS[lang],'segment titles'+tag+': '+str([x['title'] for x in segments])
    assert [bool(x['selected']) for x in segments]==[i==selected for i in range(3)],'wrong selected layout'+tag
    assert [bool(x['enabled']) for x in segments]==[carousel,True,True],'Carousel must be enabled only for TMG8 glasses'+tag
    assert facts['previewIsElement'] and facts['preview'].strip(),'lens preview must be one VoiceOver element'+tag
    assert SEGMENTS[lang][selected] in facts['preview'],'preview summary does not name the layout'+tag
    assert MENU_FOCUS.get(screen,MENU_FOCUS_READ)[lang] in facts['preview'],'preview summary: the tile in focus, or that none is known'+tag+': '+facts['preview']
    assert screen not in MENU_TILES or facts['previewTiles']==MENU_TILES[screen],'tiles in the picture'+tag+': '+str(facts['previewTiles'])
    assert bool(facts['previewSingle'])==(screen=='layout-10722'),'one tile and no song line only in the carousel of 1.0.7.22'+tag
    # The layout footer says only why Carousel cannot be chosen; what each layout does is behind the page's (i).
    footer=facts.get('footer','')
    if carousel:assert footer=='','no layout footer while Carousel can be chosen'+tag+': '+footer
    else:
        # Carousel greyed: once a status sample told that the glasses' firmware lacks it, the footnote says so in the shared words and
        # names no release (the sample's label is only the protocol family). Before any sample nothing is claimed about the firmware:
        # the layout's own line says Not read.
        unread=wheel[0]=='unread'
        assert footer==('' if unread else w['carousel']),'Carousel greyed: why, and only when the firmware is known'+tag+': '+footer
        assert not re.search(r'TMG[0-9]|1\.0\.7\.22\.[0-9]',footer),'a release code in the footnote'+tag+': '+footer
    now=screen.startswith('layout-10722');footerAny=now or screen=='layout-unknown'
    assert sections[2]['footer']==(MENU_FOOTER_ANY[lang] if footerAny else w['footer']),'wheel footer'+tag+': '+sections[2]['footer']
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
        assert r['enabled'] is False and r['axDimmed']==1 and r['stepperValue'] is None and r['axValue']==w['needs'],'the wheel step needs newer firmware (TMG9) on these glasses'+tag+': '+r.get('axValue','')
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
    assert (MENU_PER_TURN_PAGES[lang] in label)==now,'items per turn inside our pages only on 1.0.7.22'+tag+': '+label
    fast=sections[2]['rows'][1];level=FAST_FIXTURES.get(screen)
    assert fast.get('axLabel')==w['fast'],'fast turns row'+tag+': '+str(fast.get('axLabel'))
    if level:assert fast['enabled'] and fast['axValue']==', '.join([w[level[0]]]+([w[level[1]]] if level[1] else [])),'fast turns value and state'+tag+': '+fast['axValue']
    else:assert fast['enabled'] is False and fast['axValue']==w['unread' if wheel[0]=='unread' else 'needs'],'fast turns need newer firmware on these glasses'+tag+': '+fast['axValue']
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
LOCK_WORDS={'en':{'off':'Off','unlocked':'Unlocked','locked':'Locked','unknown':'Not read yet','wrong':'wrong tries while locked',
                  'always':'This phone can always unlock the glasses.','group':'Lock','idle':'Also while worn','noMotion':'Worn glasses lock after this time too.','motionUnsupported':'Head motion: not supported on this firmware','update':'close RayNeo and open it again, then unlock','min':'%d min','folding':'Locks %d min after folding',
                  'offLine':'do not ask for a PIN','lock-unlock':'Unlock glasses','lock-lock-now':'Lock now','lock-read':'Read again','dismiss':'Dismiss',
                  'saved':'Saved on the glasses','notSaved':'Not saved','storage':'could not save the setting','noReply':'did not answer'},
    'zh-Hans':{'off':'关闭','unlocked':'已解锁','locked':'已锁定','unknown':'尚未读取','wrong':'锁定期间输错',
               'always':'这部手机始终可以解锁眼镜。','group':'锁定','idle':'佩戴时也计时','noMotion':'佩戴时也会在这段时间后锁定。','motionUnsupported':'头部动作：此固件不支持','update':'请关闭 RayNeo 并重新打开，再解锁','min':'%d 分钟','folding':'折叠 %d 分钟后锁定',
               'offLine':'不会要求输入 PIN','lock-unlock':'解锁眼镜','lock-lock-now':'立即锁定','lock-read':'重新读取','dismiss':'知道了',
               'saved':'已保存到眼镜','notSaved':'未保存','storage':'眼镜无法保存设置','noReply':'眼镜没有回应'}}
def check_unavailable(screen,report,lang,stem):
    """One pattern on every page that cannot work here (S15): no groups and no controls, the shared empty state with what is wrong,
    what to do and its one button, the same words on every page for the same cause, and no release or feature code."""
    page,cause=UNAVAILABLE_SCREENS[screen];w=UNAVAILABLE_WORDS[lang];tag=' in '+str(stem)
    facts={};[facts.setdefault(f['id'],f) for f in report['kit']]
    assert report['screen']==w[page],'page title'+tag+': '+report['screen']
    assert not report['sections'],'no groups or controls under the unavailable page'+tag
    assert not any(k in facts for k in ('battery-gauges','battery-status','lock-card')),'no gauges or lock card on the unavailable page'+tag
    title,detail,action=w[cause];t,d,a=(facts.get('kit-unavailable-'+k) for k in ('title','detail','action'))
    assert t and t['text']==title and t['element'] and not t['hidden'],'what is wrong'+tag+': '+str(t)
    assert d and d['text']==detail and d['element'] and not d['hidden'],'what to do'+tag+': '+str(d)
    assert a and a['text']==action and a['element'] and a['button'] and a['enabled'] and not a['hidden'] and a['frame'][3]>=44,'its one button'+tag+': '+str(a)
    assert t['frame'][1]<d['frame'][1]<a['frame'][1],'title, sentence and button, in that order'+tag
    text=' '.join(str(f.get('text') or '') for f in facts.values())
    assert not re.search(r'[A-Z]{2,}[0-9]',text) and not re.search(r'\b(kit|battery|lock|hub)\.[a-zA-Z]',text),'a code or an untranslated key'+tag+': '+text
    assert (han(text) if lang=='zh-Hans' else not han(text)),'page language'+tag
def check_lock(screen,report,lang,stem,size):
    """The Glasses lock page: one state card with the state, its one action and what the card's last action did, then one
    group with the feature switch and, while it is on, the two timers and Change PIN; a timer that was changed says where the
    change is, and only that row does."""
    phase,on,action,wrong=LOCK_SCREENS[screen];w=LOCK_WORDS[lang];tag=' in '+str(stem);sections=report['sections']
    rows={r['id']:r for s in sections for r in s['rows']};facts={};[facts.setdefault(f['id'],f) for f in report['kit']]
    text=' '.join(str(r.get(k) or '') for r in rows.values() for k in ('title','status','axLabel','axValue'))+' '+' '.join(s['title']+' '+s['footer'] for s in sections)+' '+\
         ' '.join(str(f.get('label') or '') for f in report['kit'] if f['id'].startswith('lock-'))
    assert 'hub.row.' not in text and not re.search(r'\b(lock|kit)\.[a-z]',text),'untranslated key'+tag   # a key, not a sentence that ends in "unlock."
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
    if phase=='unknown':assert w['update' if screen=='lock-update' else 'noReply'] in label,'what the read did shows on the card'+tag+': '+label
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
        assert idle['axLabel'].endswith(w['noMotion' if screen=='lock-nomotion' else 'idle']) and idle['axValue']==w['min']%5,'When idle'+tag+': '+idle['axLabel']+' '+idle['axValue']
        assert w['motionUnsupported'] in idle['axLabel'],'the head-motion line under When idle'+tag+': '+idle['axLabel']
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
    sent=report.get('lockSent');assert sent==(['QUERY','SET_TIME'] if screen in LOCK_SAVES else [] if screen=='lock-update' else ['QUERY']),'commands sent'+tag+': '+str(sent)
BATTERY_WORDS={'en':{'holdRow':'Hold','hold':'Measurement only','on':'On','off':'Off','yes':'Yes','no':'No','holding':'6 s left','log':'does not run in the background','logOff':'Not recording',
                     'title':'Battery','labTitle':'Battery lab','readingsTitle':'All readings','limitGroup':'Charge limit','health':'Health','left':'Left','right':'Right',
                     'both':'Both sides','holdGroup':'Measurement: hold charging','logGroup':'Battery log','rawGroup':'Raw values',
                     'leftPct':'Left %d%%','rightPct':'Right %d%%','leftName':'Left','rightName':'Right','noValue':'No value','leftValue':'Left %s','rightValue':'Right %s',
                     'held':'Held at 80%','target':'Stop charging at','saved':'Saved on the glasses','full':'Charge to full this time','needs':'Needs newer firmware',
                     'heldLine':'The glasses keep this limit until they restart; the phone sends it again on each connect.','readAt':'Read at 12:00:00. Pull down to read again.','readAtShort':'Read at 12:00:00',
                     'readings':'All readings','capacity':'Capacity','cycles':'Cycles','temperature':'Temperature','voltage':'Voltage','choiceOff':'100% (off)',
                     'choiceFooter':'Each side stops charging at this level and charges again once it is 5 below it.',
                     'offLine':'Off: charges to full','unreadable':'This side did not give any value.','footerMain':'The cycle count is the most reliable figure.'},
    'zh-Hans':{'holdRow':'暂停状态','hold':'仅用于测量','on':'开','off':'关','yes':'是','no':'否','holding':'剩余 6 秒','log':'不在后台运行','logOff':'未在记录',
               'title':'电池','labTitle':'电池实验室','readingsTitle':'全部读数','limitGroup':'充电上限','health':'健康','left':'左侧','right':'右侧',
               'both':'两侧','holdGroup':'测量：暂停充电','logGroup':'电池记录','rawGroup':'原始数值',
               'leftPct':'左侧 %d%%','rightPct':'右侧 %d%%','leftName':'左侧','rightName':'右侧','noValue':'无数值','leftValue':'左侧 %s','rightValue':'右侧 %s',
               'held':'保持在 80%','target':'充到此电量停止','saved':'已保存到眼镜','full':'本次充满','needs':'需要更新的固件',
               'heldLine':'眼镜重启前会一直保持这个上限；手机在每次连接时重新发送。','readAt':'读取时间 12:00:00。下拉可重新读取。','readAtShort':'读取时间 12:00:00',
               'readings':'全部读数','capacity':'容量','cycles':'循环次数','temperature':'温度','voltage':'电压','choiceOff':'100%（关闭）',
               'choiceFooter':'每侧充到此电量即停止充电，降到比它低 5 个百分点后再继续充电。',
               'offLine':'关闭：充满为止','unreadable':'这一侧没有返回任何数值。','footerMain':'循环次数是最可靠的数字。'}}
# The Health table of the fixture's chips (left, right): capacity against the 120 mAh label, whole cycles, 10 mV.
HEALTH_VALUES={'capacity':('99%','96%'),'cycles':('152','151'),'temperature':('25.5 °C','26.0 °C'),'voltage':('3.98 V','3.98 V')}
LOG_ROWS=('battery-log-log-record','battery-log-log-status','battery-log-log-share')
LIMIT_ROWS=('battery-limit-target','battery-limit-report','battery-limit-status','battery-limit-sides','battery-limit-charger','battery-limit-full')
LIMIT_WORDS={'en':{'held':'Held at 80%','side':'held','full':'Charge to full this time','footer':'charge it again once it shows less than this level minus 5','charger':'USB; has not asked'},
    'zh-Hans':{'held':'保持在 80%','side':'已保持','full':'本次充满','footer':'显示电量降到比它低 5 个百分点以上后再继续充电','charger':'USB；自眼镜启动以来未询问'}}
HOLD_ROWS=('battery-hold-hold-status','battery-hold-hold-ended','battery-hold-hold-10s','battery-hold-hold-60s','battery-hold-hold-10m','battery-hold-hold-release')
# The fixture's chips (BatteryInfoUI.m PreviewWord): side -> row id suffix -> text the value must contain.
BATTERY_VALUES={'left':{'cycles':'152.25','level':'80.5','voltage':'3.980','current':'-12.5','temperature':'25.5','capacity':'118.5','voltage-range':'4.26','temperature-range':'45'},
    'right':{'cycles':'151.25','level':'80.0','voltage':'3.975','current':'-11.7','temperature':'26.0','capacity':'115.5'}}
def battery_page(report,lang,stem,title):
    """The rows by id, every footer, the words on the page (rows, VoiceOver, groups and the battery views) and the checks every
    battery page shares: its title, nothing untranslated, the page language."""
    tag=' in '+str(stem);sections=report['sections']
    rows={r['id']:r for s in sections for r in s['rows']};footer=' '.join(s['footer'] for s in sections)
    facts={};[facts.setdefault(f['id'],f) for f in report['kit'] if f['id'].startswith(('battery-','kit-choice-'))]
    text=' '.join([report['screen']]+[s['title'] for s in sections]+[str(r.get(k) or '') for r in rows.values() for k in ('title','status','axLabel','axValue')]
                  +[str(f.get(k) or '') for f in facts.values() for k in ('label','text')])+' '+footer
    assert report['screen']==title,'page title'+tag+': '+report['screen']
    assert not re.search(r'\b(battery|kit|hub)\.[a-zA-Z]',text),'untranslated key'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text)),'page language'+tag
    return tag,sections,rows,footer,facts,text
def check_battery(screen,report,lang,stem,size):
    """The Battery page (S3): two gauges and, while the glasses hold a limit, one status line under them; the charge limit row
    (the level and where it is, or greyed with why) with Charge to full this time; one Health table of four readings for both
    sides; All readings. Nothing of Battery lab is here, and no internal code."""
    sides,levels,limit=BATTERY_SCREENS[screen];w=BATTERY_WORDS[lang]
    tag,sections,rows,footer,facts,text=battery_page(report,lang,stem,w['title'])
    assert report['controllerClass']=='TIOBatteryUI','not the Battery page'+tag+': '+report['controllerClass']
    assert not re.search(r'[A-Z]{2,}[0-9]',text),'an internal code on the Battery page'+tag
    assert [s['title'] for s in sections]==[w['limitGroup'],w['health'],''],'groups'+tag+': '+str([s['title'] for s in sections])
    health=(['battery-health-sides'] if size==STANDARD_SIZE else [])+['battery-health-'+k for k in ('capacity','cycles','temperature','voltage')]
    want=[['battery-limit-target']+(['battery-limit-full'] if limit=='held' else []),health,['battery-readings']]
    assert [[r['id'] for r in s['rows']] for s in sections]==want,'rows'+tag+': '+str([[r['id'] for r in s['rows']] for s in sections])
    # The gauges: one element that reads both sides; a side that gave no value says so in its ring.
    g=facts.get('battery-gauges');assert g and g['element'] and not g['hidden'],'gauges'+tag
    spoken=[(w['leftPct'] if i==0 else w['rightPct'])%v if v is not None else (w['leftName'] if i==0 else w['rightName'])+', '+w['noValue'] for i,v in enumerate(levels)]
    assert g['label']==', '.join(spoken),'gauges label'+tag+': '+g['label']
    pill=facts.get('battery-status')
    if limit in ('held','off'):assert pill and pill['label']==w['held' if limit=='held' else 'offLine'] and not pill['hidden'] and pill['frame'][1]>g['frame'][1],'the status line under the gauges'+tag+': '+str(pill)
    else:assert not pill,'no status line from glasses without the limit'+tag
    # The level row: the chosen level and Saved on the glasses, opening the list; glasses without the limit grey it with why.
    target=rows['battery-limit-target'];assert target['axLabel']==w['target'],'level row title'+tag+': '+target['axLabel']
    if limit=='held':
        assert target['axValue']=='80%, '+w['saved'] and target['accessory']==1 and target['axButton']==1 and target['enabled'],'level row'+tag+': '+target['axValue']
        full=rows['battery-limit-full'];assert full['axLabel']==w['full'] and full['accessory']==0 and full['axButton']==1 and not full['axValue'],'full charge row'+tag
        assert sections[0]['footer']==w['heldLine'],'limit footer'+tag+': '+sections[0]['footer']
    elif limit=='off':   # nothing chosen yet: the default level, nothing stored on the glasses to say Saved or Not saved
        assert target['axValue']==w['choiceOff'] and target['accessory']==1 and target['axButton']==1 and target['enabled'],'level row before a choice'+tag+': '+target['axValue']
        assert sections[0]['footer']==w['heldLine'],'limit footer'+tag+': '+sections[0]['footer']
    else:assert target['enabled'] is False and target['axDimmed']==1 and target['axValue']==w['needs'] and sections[0]['footer']=='','greyed level row'+tag+': '+target['axValue']
    # Health: each row one element, its sides in its value; a side not read shows a dash.
    for name,(left,right) in HEALTH_VALUES.items():
        r=rows['battery-health-'+name];right=right if 'right' in sides else '—'
        assert r['axLabel']==w[name] and r['axValue']==(w['leftValue']%left)+', '+(w['rightValue']%right),'health row'+tag+': '+r['axLabel']+' / '+r['axValue']
    if size==STANDARD_SIZE:assert rows['battery-health-sides']['axLabel']=='' and rows['battery-health-sides']['axValue']=='','the column names are not read'+tag
    assert sections[1]['footer']==w['readAt'],'read line under the table'+tag+': '+sections[1]['footer']
    readings=rows['battery-readings'];assert readings['axLabel']==w['readings'] and readings['accessory']==1 and readings['axButton']==1,'All readings row'+tag
    assert not any(k.startswith(('battery-hold-','battery-log-','battery-raw-','battery-left-','battery-right-','battery-both-')) for k in rows),'Battery lab or All readings rows on the page'+tag
    assert not any(k in rows for k in LIMIT_ROWS[1:5]),'the limit details are in Battery lab'+tag
def check_battery_readings(screen,report,lang,stem):
    """All readings: every reading of each side, as the Battery page listed them, and both sides; no chip flags. A side that
    gave no value has no rows and says so, and then there is no Both sides group."""
    w=BATTERY_WORDS[lang];tag,sections,rows,footer,facts,text=battery_page(report,lang,stem,w['readingsTitle'])
    dead=screen in BATTERY_RIGHT_DEAD
    assert [s['title'] for s in sections]==[w['left'],w['right']]+([] if dead else [w['both']]),'groups'+tag+': '+str([s['title'] for s in sections])
    for side in ('left','right'):
        for name,want in BATTERY_VALUES[side].items():
            key='battery-%s-%s'%(side,name)
            if side=='right' and dead:assert key not in rows,'unreadable side shows '+key+tag
            else:assert key in rows and want in rows[key]['status'],key+tag+': '+str(rows.get(key))
    if dead:
        assert not sections[1]['rows'] and not any(k.startswith(('battery-right-','battery-both-')) for k in rows),'one side unreadable: no rows, no Both sides'+tag
        assert sections[1]['footer']==w['unreadable'],'one side unreadable: it says so'+tag+': '+sections[1]['footer']
    else:assert '115.5' in rows['battery-both-capacity']['status'],'both sides: the lower capacity'+tag
    assert sections[0]['footer']==w['readAtShort'],'read line'+tag+': '+sections[0]['footer']
    assert not any(k.endswith(('-par-en','-block-dis','-chg-wdt','-charge-fet','-block-chg','-avg-current')) for k in rows),'chip flags are in Battery lab'+tag
def check_battery_lab(screen,report,lang,stem):
    """Developer › Battery lab: the current and the chip flags of each side, the limit's details with the report switch (TMG20),
    the hold measurement, the battery log and the raw values, with their texts as the Battery page had them. TMG18 glasses
    have no chip flags, and their hold group is one greyed row that says why (the hold rows send HOLD and RELEASE, so they stay
    off glasses without it); a side that gave no value has no rows and says so, and its raw values show dashes."""
    w=BATTERY_WORDS[lang];lw=LIMIT_WORDS[lang];tag,sections,rows,footer,facts,text=battery_page(report,lang,stem,w['labTitle'])
    lab=screen=='battery-lab';raw=screen in BATTERY_LAB;holding=screen in BATTERY_HOLD;hold=screen not in BATTERY_TMG18;dead=screen in BATTERY_RIGHT_DEAD
    assert [s['title'] for s in sections]==[w['left'],w['right']]+([w['limitGroup']] if lab else [])+[w['holdGroup'],w['logGroup'],w['rawGroup']],'groups'+tag+': '+str([s['title'] for s in sections])
    flags=['current']+(['avg-current','par-en','block-dis','chg-wdt','charge-fet','block-chg'] if hold else [])
    for side in ('left','right'):
        ids=[r['id'] for r in sections[0 if side=='left' else 1]['rows']]
        if side=='right' and dead:
            assert not ids and not any(k.startswith('battery-right-') for k in rows) and sections[1]['footer']==w['unreadable'],'one side unreadable: no rows, it says so'+tag+': '+sections[1]['footer']
            continue
        assert ids==['battery-%s-%s'%(side,k) for k in flags],'side rows'+tag+': '+str(ids)
        if not hold:continue
        assert rows['battery-%s-par-en'%side]['status']==w['on'] and rows['battery-%s-block-dis'%side]['status']==w['off'] and rows['battery-%s-chg-wdt'%side]['status']==w['off'],'chip flags'+tag
        if holding:assert rows['battery-%s-block-chg'%side]['status']==w['yes'] and rows['battery-%s-charge-fet'%side]['status']==w['off'],'held chip'+tag
        else:assert rows['battery-%s-charge-fet'%side]['status']==w['on'] and rows['battery-%s-block-chg'%side]['status']==w['no'] and '60.0' in rows['battery-%s-avg-current'%side]['status'],'charging chip'+tag
    assert '-12.5' in rows['battery-left-current']['status'] or holding,'left current'+tag
    if hold:assert all(k in rows for k in HOLD_ROWS) and w['hold'] in footer,'the hold section'+tag
    else:
        # A feature older firmware lacks stays visible, greyed, with why; nothing in its group sends HOLD or RELEASE.
        group=[s for s in sections if s['title']==w['holdGroup']][0];r=rows.get('battery-hold-hold-status')
        assert [x['id'] for x in group['rows']]==['battery-hold-hold-status'] and not group['footer'] and w['hold'] not in footer,'TMG18 glasses: one greyed hold row'+tag+': '+str(group)
        assert r['axLabel']==w['holdRow'] and r['enabled'] is False and r['axDimmed']==1 and r['axValue']==w['needs'] and r['accessory']==0,'the hold greyed with why'+tag+': '+str(r)
    assert all(k in rows for k in LOG_ROWS) and w['log'] in footer,'the log section'+tag
    if holding:assert w['holding'] in rows['battery-hold-hold-status']['status'],'hold status'+tag+': '+rows['battery-hold-hold-status']['status']
    if screen in BATTERY_LOG:
        status=rows['battery-log-log-status']['status'];assert status.startswith('1') and '12:00:00' in status and rows['battery-log-log-record']['switchOn'] is True,'log status'+tag+': '+status
    else:assert rows['battery-log-log-status']['status']==w['logOff'] and rows['battery-log-log-record']['switchOn'] is False,'log off'+tag
    if lab:
        assert all(k in rows for k in LIMIT_ROWS[1:5]) and rows['battery-limit-report']['switchOn'] is False,'limit details, the report off (its default)'+tag
        assert rows['battery-limit-status']['status']==lw['held'] and lw['charger'] in rows['battery-limit-charger']['status'],'limit status and charger'+tag
        s=rows['battery-limit-sides']['status'];assert s.count(lw['side'])==2 and s.count('80%')==2,'each side'+tag+': '+s
        assert lw['footer'] in sections[2]['footer'],'limit footer'+tag
    else:assert not any(k in rows for k in LIMIT_ROWS),'glasses without the limit: no limit details'+tag
    if raw:
        assert [r['id'] for r in sections[-1]['rows']]==['battery-raw-raw-toggle','battery-raw-left','battery-raw-right'],'raw values open'+tag
        # The TMG20 lab glasses hold at 80: their RepSOC is the reply's LEVEL words (19560 / 19420); the others read 80.5 / 80.0 %.
        soc=('0x4C68','0x4BDC') if lab else ('0x5080','0x5000')
        left=rows['battery-raw-left']['status'];assert 'RepSOC '+soc[0] in left and '1C7 nPackCfg 0x3C40' in left,'raw values'+tag
        right=rows['battery-raw-right']['status']
        if dead:assert 'RepSOC —' in right and '0x' not in right,'raw values of the unreadable side'+tag
        else:assert 'RepSOC '+soc[1] in right,'raw values of the right side'+tag
    else:assert [r['id'] for r in sections[-1]['rows']]==['battery-raw-raw-toggle'],'raw values closed'+tag
    assert w['footerMain'] in sections[-1]['footer'],'what the readings mean, under the raw values'+tag+': '+sections[-1]['footer']
    assert 'battery-limit-target' not in rows and 'battery-limit-full' not in rows and not any(k.startswith('battery-health-') for k in rows) and 'battery-gauges' not in facts,'Battery page rows in the lab'+tag
def check_battery_choice(screen,report,lang,stem):
    """The level list: the nine levels in order, 80 % marked, and the footer that says what a level does."""
    w=BATTERY_WORDS[lang];tag,sections,rows,footer,facts,text=battery_page(report,lang,stem,w['target'])
    assert report['controllerClass']=='TIOKitChoiceController','not the level list'+tag
    choices=[r for s in sections for r in s['rows']]
    assert [r['axLabel'] for r in choices]==['%d%%'%v for v in range(60,100,5)]+[w['choiceOff']],'levels'+tag+': '+str([r['axLabel'] for r in choices])
    assert [r['axSelected'] for r in choices]==[1 if i==4 else 0 for i in range(9)] and [r['accessory'] for r in choices].count(3)==1,'80 % marked'+tag
    assert sections[0]['footer']==w['choiceFooter'],'footer'+tag+': '+sections[0]['footer']
def check_battery_closed(screen,report,lang,stem):
    """Both pages popped at once: the readout the Battery page started is canceled, not left running until it ends."""
    title,note=BATTERY_CLOSED[screen][lang];tag,sections,rows,footer,facts,text=battery_page(report,lang,stem,title)
    assert report['controllerClass']=='UIViewController' and not sections,'back on the page under Battery'+tag+': '+report['controllerClass']
    line=facts.get('battery-closed-readout');assert line and line['text']==note,'the readout stopped with the page'+tag+': '+str(line and line['text'])
KIT_WORDS={'en':{'left':'Left 80%','right':'Right 80%','end':'End','running':'Running','saved':'Saved on the glasses','sending':'Sending…','notSaved':'Not saved',
                 'on':'On','needs':'TMG20','error':', error: ','secret':'Saved · tap to replace','save':'Save','comma':', ','perTurn':'5 items per turn',
                 'gaugesAlone':'Left 84%, Right, No value'},
    'zh-Hans':{'left':'左侧 80%','right':'右侧 80%','end':'结束','running':'运行中','saved':'已保存到眼镜','sending':'正在发送…','notSaved':'未保存',
               'on':'开','needs':'TMG20','error':'，错误：','secret':'已保存 · 轻点可替换','save':'保存','comma':', ','perTurn':'每圈 5 项',
               'gaugesAlone':'左侧 84%, 右侧, 无数值'}}
TIO_RING=116   # a battery gauge's diameter at the Large text size (TIOKit.m KitRing)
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
            assert len(names)==3 and abs(long['frame'][3]-(names[1]['frame'][3]+32))<1,'long-name card height'+tag+': '+str(long['frame'])+' '+str(names[1]['frame'])
        # The Glasses page's card draws the two gauges in place of the bars and reads them as the bars are read; the gauges
        # alone read a side with no value with its reason.
        rings,gauges=facts['kit-card-gauges'],facts['kit-gauges']
        assert rings['element'] and rings['button']==0 and w['left'] in rings['label'] and w['right'] in rings['label'],'gauges card'+tag+': '+rings['label']
        assert rings['frame'][3]>=TIO_RING,'the gauges are in the card'+tag+': '+str(rings['frame'])
        assert gauges['element'] and gauges['label']==w['gaugesAlone'],'gauges alone'+tag+': '+gauges['label']
    elif screen=='kit-settings':
        charge,full,wheel,textsize,worn,read,clear=(rows['kit-row-'+k] for k in ('charge','full','wheel','textsize','worn','read','clear'))
        assert full['axButton']==1 and full['axLabel'].strip() and not full['axValue'] and full['accessory']==0,'action row'+tag+': '+full['axValue']
        assert charge['axValue'].endswith(w['saved']) and charge['axButton']==1 and charge['accessory']==1,'value row with its state'+tag+': '+charge['axValue']
        assert wheel['stepperValue']==400 and wheel['stepperEnabled'] and wheel['axAdjustable']==1 and wheel['axValue']=='400, '+w['sending'],'stepper row'+tag+': '+wheel['axValue']
        assert wheel['axLabel'].count(KIT_WORDS[lang]['comma'])==1 and wheel['axLabel'].endswith(w['perTurn']),'the detail line is read after the title'+tag+': '+wheel['axLabel']
        # A reload between a tap and its settle keeps the tap and still settles it once; a reuse sends a waiting tap at once.
        settle=report['kitSettle'];assert settle=={'shownAfterReload':450,'spokenAfterReload':'450','settledBeforeDelay':0,'settled':[450,500]},'stepper reload'+tag+': '+str(settle)
        assert textsize['axValue'].endswith(w['notSaved']),'failed row'+tag+': '+textsize['axValue']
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
            assert result['hidden'],'the old result does not stand beside the error in the edited address'+tag
        if size==STANDARD_SIZE:assert rows['kit-form-switch-1-0']['switchOn'] is True and rows['kit-form-destructive-2']['axButton']==1,'switch and destructive rows'+tag
# The choice pages that Settings rows open (Addon.m on TIOKitChoiceController), as the preview builds them: no Apple AI,
# no endpoint, no Hermes, the default speed, the language left on Automatic. screen -> (English title, Chinese title, English options,
# Chinese options, the checked option, the options that cannot be chosen, whether Play sample is on the page, the page's
# one footer in English and Chinese or None). push-language-rayneo is Language with glasses that use the language set in RayNeo AI.
SPEEDS=['0.9×','1.0×','1.2×','1.35×','1.5×']
LANGUAGE_PAGE=('Language','语言',['Automatic','English','Chinese'],['自动','English','中文'],0,set(),False)
# push-mode-unset: Custom model chosen with no endpoint. The checkmark is on what answers, so with nothing answering no option
# has it, Custom model keeps its reason, and the footer says what a question gets instead.
CHOICE_PAGES={'push-mode':('Answer with','回答方式',['RayNeo assistant','Custom model','Hermes'],['RayNeo 助手','自有模型','Hermes'],0,{1,2},False,None),
              'push-mode-unset':('Answer with','回答方式',['RayNeo assistant','Custom model','Hermes'],['RayNeo 助手','自有模型','Hermes'],-1,{1,2},False,
                                 ('Nothing can answer now, so questions get an error reply.','现在没有可用的回答方式，提问只会收到错误提示。')),
              'push-ttsSpeed':('Voice speed','朗读速度',SPEEDS,SPEEDS,2,set(),True,None),
              'push-language':LANGUAGE_PAGE+(('The glasses use the same language.','眼镜也使用同一语言。'),),
              'push-language-rayneo':LANGUAGE_PAGE+(('The glasses use the language set for them in RayNeo AI.','眼镜使用在 RayNeo AI 中为其设置的语言。'),)}
# push-mode-nokey: Custom model chosen with an endpoint and a model but no key. A turn stops before sending, as with no
# endpoint, so nothing is checked and Custom model is greyed with the missing key as its reason.
CHOICE_PAGES['push-mode-nokey']=CHOICE_PAGES['push-mode-unset']
CHOICE_SAMPLE={'en':'Play sample','zh-Hans':'试听'}
# screen -> (the option that cannot be chosen, the reason it shows in place of its description).
CUSTOM_UNSET=(1,{'en':'Set an endpoint in Custom model first.','zh-Hans':'请先在“自有模型”中设置接口地址。'})
CHOICE_REASONS={'push-mode':CUSTOM_UNSET,'push-mode-unset':CUSTOM_UNSET,
                'push-mode-nokey':(1,{'en':'Save an API key in Custom model first.','zh-Hans':'请先在“自有模型”中保存 API 密钥。'})}
def check_choice(screen,report,lang,stem):
    """A Settings choice: one row per option with its one-line description, the checkmark on the current option alone, an
    option that cannot be chosen greyed with its reason; no test responder and no old name in Answer with; Play sample as a
    command under Voice speed's options; a footer only where the page names a consequence (Language: which language the glasses use)."""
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
    reason=CHOICE_REASONS.get(screen)
    if reason:assert choices[reason[0]]['status']==reason[1][lang],'the option that cannot work says why'+tag+': '+choices[reason[0]]['status']
    action=[r for r in rows if r['id']=='kit-choice-action']
    if sample:assert len(action)==1 and action[0]['axButton']==1 and action[0]['axLabel']==CHOICE_SAMPLE[lang] and action[0]['accessory']==0 and not action[0]['axValue'],'Play sample'+tag
    else:assert not action and len(report['sections'])==1,'no command on the page'+tag
    footers=[s['footer'] for s in report['sections'] if s['footer']]
    assert footers==([footer[1] if zh else footer[0]] if footer else []),'footer'+tag+': '+str(footers)
# The form pages that Settings rows open (Addon.m on TIOKitFormController), with nothing saved and with the preview's saved
# settings (push-<key>-saved: Addon.m TIOPreviewUseSavedSettings). screen -> (row key, saved). Per page: English and Chinese
# title, group titles, row ids in order and the footer each group shows: the table's, or for a group with a button the
# sentence over that button (kit-form-footer-<group>), as Custom model's Keychain line is.
FORM_PAGES={'push-api':('api',False),'push-api-saved':('api',True),'push-search':('search',False),'push-search-saved':('search',True),
            'push-aboutMe':('aboutMe',False),'push-aboutMe-saved':('aboutMe',True)}
FORM_LAYOUT={'api':('Custom model','自有模型',[('Connection','连接'),('Use','使用'),('','')],
                    ['kit-form-endpoint','kit-form-model','kit-form-key','kit-form-switch-1-0','kit-form-switch-1-1','kit-form-destructive-2'],['keychain','','']),
             'search':('Web search','联网搜索',[('Connection','连接'),('Use','使用'),('','')],['kit-form-key','kit-form-switch-1-0','kit-form-destructive-2'],['','sensitive','']),
             'aboutMe':('About me','关于我',[('',''),('','')],['kit-form-aboutMe','kit-form-destructive-1'],['model',''])}
FORM_WORDS={'en':{'secret':'Saved · tap to replace','paste':'Paste the key','save':'Save','api':'Test connection','search':'Test search',
                  'answer':'Answer with this model','thinking':'Deep thinking','unset':'Needs a saved endpoint','nokey':'Needs a key',
                  'sensitive':'Search terms go to TinyFish, so it is not for sensitive searches.','model':'Stays on this phone and is sent with each request to your model.',
                  'keychain':'The key stays in this phone’s Keychain, and a new endpoint needs a new key.'},
            'zh-Hans':{'secret':'已保存 · 轻点可替换','paste':'粘贴密钥','save':'保存','api':'测试连接','search':'测试搜索',
                       'answer':'用此模型回答','thinking':'深度思考','unset':'需要先保存接口地址','nokey':'需要密钥',
                       'sensitive':'检索词会发送给 TinyFish，因此不适合敏感搜索。','model':'只保存在这台手机上，并随每次请求发送给你的模型。',
                       'keychain':'密钥只保存在这台手机的钥匙串中，更换接口地址需要新的密钥。'}}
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
    facts={};[facts.setdefault(f['id'],f) for f in report['kit']]
    # A group with a button (Test connection, Test search) shows its footer over the button, where the table does not report it.
    for i,(s,f) in enumerate(zip(sections,footers)):
        over=facts.get('kit-form-footer-%d'%i)
        # At accessibility sizes that footer is below the fold of Custom model and Web search, so the table has not built it.
        if over is None and i==0 and page in ('api','search') and size==AX_SIZE:continue
        shown=s['footer'] or (over['text'] if over and not over['hidden'] else '')
        assert shown==(w[f] if f else '') and not (s['footer'] and over),'footer of group %d'%i+tag+': '+shown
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
        # Pause music reads as on until it is set, and the preview never sets it.
        if key=='pauseMusic':assert r['switchOn'] is True,'Pause music is on by default'+tag+': '+str(r['switchOn'])
        if key in HUB_SWITCHES:assert r['switchOn'] is not None and r['axButton']==1 and r['axValue'] in ((('开' if zh else 'On'),'1') if r['switchOn'] else (('关' if zh else 'Off'),'0')),'switch row'+tag+': '+r['id']+' '+r['axValue']
        elif key in HUB_ACTIONS:assert r['accessory']==0 and r['axButton']==1 and not r['axValue'],'command row'+tag+': '+r['id']
        elif key in HUB_UNAVAILABLE:assert r['enabled'] is False and r['axDimmed']==1 and r['axValue']==HUB_VALUES[lang][key],'unavailable row says why'+tag+': '+r['id']+' '+r['axValue']
        else:assert r['accessory']==1 and r['axButton']==1 and r['switchOn'] is None,'value row'+tag+': '+r['id']
        want=HUB_SCREEN_VALUES.get(screen,{}).get(lang,{}).get(key) or HUB_VALUES[lang].get(key)
        if want and key not in HUB_UNAVAILABLE:assert r['axValue']==want,'value'+tag+': '+r['id']+' '+r['axValue']
    facts={};[facts.setdefault(f['id'],f) for f in report['kit']]
    home=screen in ('hub','hub-running')
    # The top bar, outer slot first: Close, then the page's (i) (Settings and Developer), then the page's own buttons.
    bar=[f['id'] for f in report['kit'] if f.get('bar')]
    assert bar==(['hub-close','hub-settings'] if home else ['hub-close','info-button'] if screen in SETTINGS_SCREENS+('developer',) else ['hub-close']),'top bar order'+tag+': '+str(bar)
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
        # Recordings counts the Audio list (none in the preview: its empty state's words); Music has no state while the player
        # follows no song, as here.
        t=HUB_TILE_STATES[lang];assert facts['hub-recordings']['label']==t['recordings'],'the Recordings tile counts its files'+tag+': '+facts['hub-recordings']['label']
        assert facts['hub-music']['label']==t['music'],'no Music state without a followed song'+tag+': '+facts['hub-music']['label']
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
# A confirm is a sheet at the moment of the action (TIOConfirm.m), the warning in it; each page has its own (i), whose
# topics have headings. confirm-<row> is the row's page with its switch just turned on; info-<page> is the page's (i) open.
CONFIRM_SCREENS={'confirm-capture':{'en':('Save Lifelog text?','Make sure everyone in them agrees.','Save text','Cancel'),
                                    'zh-Hans':('保存智记文字？','请确保对话中的每个人都同意。','保存文字','取消')},
                # The confirms Tile order (tiles-leave, tiles-restore) ask before they act.
                'tiles-leave':{'en':('Discard tile changes?','The new order and visibility are not saved on the glasses.','Discard','Cancel'),
                               'zh-Hans':('放弃入口的更改？','新的顺序和显示设置尚未保存到眼镜。','放弃更改','取消')},
                # The out-of-date flash copy's one button (the sheet is long: check_confirm does not ask for a short one).
                'flashcopy-again':{'en':('Delete the copy and start again?','make no voice recording until the copy has ended','Delete copy and start again','Cancel'),
                                   'zh-Hans':('删除副本并重新开始？','复制结束前请勿录音','删除副本并重新开始','取消')},
                'board-reset':{'en':('Reset to the built-in layout?','Your layout is removed from the glasses and from this phone.','Reset layout','Cancel'),
                               'zh-Hans':('恢复内置布局？','你的布局将从眼镜和手机上删除。','恢复内置布局','取消')},
                'tiles-restore':{'en':('Restore the built-in order?','The glasses get the built-in tile order with every tile shown.','Restore','Cancel'),
                                 'zh-Hans':('恢复内置顺序？','眼镜将恢复内置的入口顺序，并显示全部入口。','恢复','取消')}}
INFO_SCREENS={'info-settings':{'en':('Settings',['Answer with','Custom model','Hermes','Web search','About me','Read answers aloud','Pause music','Save Lifelog text','Conversation memory'],'Done'),
                               'zh-Hans':('设置',['回答方式','自有模型','Hermes','联网搜索','关于我','朗读回答','暂停音乐','保存智记文字','对话上下文'],'完成')},
              'info-hermes':{'en':('Hermes',['What it does','What is sent','Long tasks',"When Hermes can't answer",'Permission','Setting it up'],'Done'),
                             'zh-Hans':('Hermes',['它做什么','会发送什么','耗时的任务','Hermes 无法回答时','征求同意','如何设置'],'完成')},
              'info-clenchLab':{'en':('Clench Lab',['Lab sessions'],'Done'),'zh-Hans':('咬合实验',['实验记录'],'完成')},
              'info-knowledge':{'en':('Knowledge & agents',['Connect your knowledge'],'Done'),'zh-Hans':('知识库与 Agent',['连接你的知识'],'完成')},
              'info-menuLayout':{'en':('Menu and wheel',['Layout','Wheel step','Fast turns','Tile order and visibility','Picture'],'Done'),'zh-Hans':('菜单与旋钮',['布局','旋钮步长','快速转动','入口顺序与显示','示意图'],'完成')},
              'info-board':{'en':('Dashboard',['Pages','The ends','Sending','The picture'],'Done'),'zh-Hans':('仪表盘',['页面','两端','发送','预览图'],'完成')},
              'info-flashDump':{'en':('Flash copy',['What it is','Order and time','What it changes','What it leaves out','During a copy','When it does not run','Checking the backup','Privacy','If the glasses drop'],'Done'),
                                'zh-Hans':('闪存副本',['这是什么','顺序和时间','会改变什么','不包含什么','复制期间','何时不会运行','检查备份','隐私','眼镜断开时'],'完成')},
              'info-glassesShot':{'en':('Glasses screenshot',['What it is',"What it can't show",'How to take one','When it does not work','Where it goes'],'Done'),
                                  'zh-Hans':('眼镜截图',['这是什么','截不到什么','如何截图','什么时候不能用','保存在哪里'],'完成')},
              'info-diagnosticsRuntime':{'en':('Glasses runtime',['Recovery backup','What is checked','After an update','Spare Bluetooth file','Backup complete'],'Done'),
                                         'zh-Hans':('眼镜运行状态',['恢复备份','检查什么','更新之后','备用蓝牙文件','备份完整'],'完成')}}
def check_confirm(screen,report,lang,stem,size):
    tag=' in '+str(stem);title,warning,action,cancel=CONFIRM_SCREENS[screen][lang];facts={f['id']:f for f in report['kit']}
    assert report['controllerClass']=='TIOConfirmSheet' and report['screen']==title,'the confirm sheet is open'+tag+': '+report['controllerClass']+' '+report['screen']
    parts=[facts.get(k) for k in ('confirm-title','confirm-message','confirm-action','confirm-cancel')];assert all(parts),'title, message, action and Cancel'+tag
    head,message,act,back=parts
    assert head['text']==title and warning in message['text'],'the question and its warning'+tag+': '+message['text']
    # (Traits such as button are read only while an assistive technology runs; the words are always there.)
    assert act['label']==act['text']==action and back['label']==back['text']==cancel and not act['hidden'] and not back['hidden'],'the action names it, then Cancel'+tag
    assert head['frame'][1]<message['frame'][1]<act['frame'][1]<back['frame'][1] and min(act['frame'][3],back['frame'][3])>=44,'order and button height'+tag
    text=' '.join(str(f.get(k) or '') for f in report['kit'] for k in ('label','text'))
    assert not re.search(r'\b[a-z]+\.[a-z]+\.[a-z]',text) and (han(text) if lang=='zh-Hans' else not han(text)),'language'+tag
    # As tall as its words: at the usual text size the whole sheet, Cancel included, is in the lower half of the window,
    # under the page it asks about.
    height=report['windowSize'][1]
    if size==STANDARD_SIZE:assert (head['frame'][1]>height/2 or screen=='flashcopy-again') and back['frame'][1]+back['frame'][3]<=height,'a short sheet'+tag+': '+str(head['frame'])+' of '+str(height)
# The same action runs on the same answer: confirm-<row>-answered taps the sheet's action, -cancelled its Cancel. Once the
# sheet has gone the page is back on top, with the row's switch on only after the action.
CONFIRM_ANSWERS={'confirm-capture-answered':('capture',True),'confirm-capture-cancelled':('capture',False)}
def check_confirm_answer(screen,report,lang,stem):
    tag=' in '+str(stem);key,on=CONFIRM_ANSWERS[screen];zh=lang=='zh-Hans'
    assert report['controllerClass']=='TIOPanel' and report['screen']==('设置' if zh else 'Settings'),'the sheet has gone and Settings is on top'+tag+': '+report['controllerClass']
    assert not any(f['id'].startswith('confirm-') for f in report['kit']),'no confirm left on screen'+tag
    rows=[r for s in report['sections'] for r in s['rows'] if r.get('id')=='hub-'+key];assert len(rows)==1,'the row'+tag
    assert rows[0]['switchOn'] is on and rows[0]['axValue'] in ((('开' if zh else 'On'),'1') if on else (('关' if zh else 'Off'),'0')),'the answer'+(' ran' if on else ' left the switch off')+tag+': '+str(rows[0]['switchOn'])
# Dashboard and Dashboard cards keep Close and their two buttons with room for the name: the bar draws the whole title, and a footer
# names no feature code.
BAR_TITLE_SCREENS={'push-dashboardEditor':('Dashboard cards','仪表盘卡片',['hub-close','hub-dashboard-add','hub-dashboard-source']),
                   'push-board':('Dashboard','仪表盘',['hub-close','info-button','board-edit'])}
def check_bar_title(screen,report,lang,stem,size):
    tag=' in '+str(stem);en,zh,bar=BAR_TITLE_SCREENS[screen];title=report.get('barTitle') or {}
    assert [f['id'] for f in report['kit'] if f.get('bar')]==bar and all(f['label'].strip() for f in report['kit'] if f.get('bar')),'Close, then the labelled buttons'+tag
    assert title.get('title')==(zh if lang=='zh-Hans' else en) and title.get('shown') and title.get('whole'),'the bar shows the whole title'+tag+': '+str(title)
    # A user page names no feature code (they belong on Developer pages): the footer says what it means instead.
    footers=[s.get('footer') or '' for s in report['sections']];assert (any(footers) or screen=='push-board') and not any(re.search(r'\bT[A-Z]{2}[0-9]\b',f) for f in footers),'no feature code in a footer'+tag+': '+str(footers)
def check_info(screen,report,lang,stem):
    tag=' in '+str(stem);title,headings,done=INFO_SCREENS[screen][lang]
    assert report['controllerClass']=='TIOInfoSheet' and report['screen']==title,'the (i) is open'+tag+': '+report['controllerClass']
    found=sorted((int(f['id'].rsplit('-',1)[1]),f['text']) for f in report['kit'] if f['id'].startswith('info-heading-'))
    bodies={int(f['id'].rsplit('-',1)[1]):f['text'] for f in report['kit'] if f['id'].startswith('info-body-')}
    assert [t for _,t in found]==headings,'one heading per topic'+tag+': '+str([t for _,t in found])
    assert all(bodies.get(i,'').strip() for i,_ in found),'every heading has its text'+tag
    bar=[f for f in report['kit'] if f.get('bar')];assert [f['id'] for f in bar]==['info-done'] and bar[0]['label']==done,'Done'+tag
    text=' '.join(t for _,t in found)+' '+' '.join(bodies.values())
    # No release name either (TMG8): the help says "newer firmware". Codes are matched next to Chinese text too, where \b sees no boundary.
    assert not re.search(r'\bhub\.[a-z]',text) and not re.search(r'(?<![A-Za-z0-9])T[A-Z]{2}[0-9](?![A-Za-z0-9])|TMG[0-9]|1\.0\.7\.22\.[0-9]',text),'no key, feature code or release name'+tag
    assert (han(text) if lang=='zh-Hans' else not han(text)),'language'+tag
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
            assert detail['text']==w['noLifelog'],'the empty state does not ask to turn on what this version does not have'+tag+': '+detail['text']
# The focus timer (FocusUI.inc): screen -> (duration segments in minutes, the one chosen, the clock, End and reset shown). push-focus is
# the page from Home with nothing stored; focus-custom has 40 minutes typed before and a session paused at 30:00 (TIOFocusPreviewController);
# focus-minutes is Focus duration with 200 typed and saved; focus-shortened is a 25 minute session at 24:00 whose length was set to
# 15 while it ran, then paused, so more time is left than the length now chosen; focus-paused is focus-custom's session paused at
# 30:00 with 15 then saved in Focus duration: the paused session keeps its 30:00 and its End and reset, and 15 is chosen for the next.
FOCUS_SCREENS={'push-focus':([15,25,45],1,'25:00',False),'focus-custom':([15,25,45,40],3,'30:00',True),'focus-shortened':([15,25,45],0,'24:00',True),
               'focus-paused':([15,25,45,40],0,'30:00',True)}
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
# edits and taps Back; tiles-restore taps Restore: these two show their question. tiles-kept edits, then the page reads by itself.
TILE_SCREENS=('tiles-unread','tiles-kept','tiles-leave','tiles-restore')
TILE_WORDS={'en':{'kept':'The glasses were read. Your unsaved order is still shown: Save to glasses sends it, Read from glasses replaces it.','uncertain':'No verified acknowledgement. Open the menu on the glasses and read again; no automatic retry.','tiles-leave':'Discard tile changes?','tiles-restore':'Restore the built-in order?'},
            'zh-Hans':{'kept':'已读取眼镜上的设置。此处仍显示你未保存的顺序：“保存到眼镜”会发送它，“读取眼镜设置”会替换它。','uncertain':'未收到有效确认。请打开眼镜菜单并重新读取，不会自动重试。','tiles-leave':'放弃入口的更改？','tiles-restore':'恢复内置顺序？'}}
def check_tiles(screen,report,lang,stem):
    """Save is not offered before the order was read, so a failed read is never followed by a write of the built-in order; leaving
    with an edit and Restore each ask first."""
    tag=' in '+str(stem);w=TILE_WORDS[lang]
    if screen not in ('tiles-unread','tiles-kept'):
        # The confirm sheet (TIOConfirm); check_confirm pins its warning, its action and Cancel (CONFIRM_SCREENS).
        assert report['controllerClass']=='TIOConfirmSheet' and report['screen']==w[screen],'the question before it acts'+tag+': '+report['controllerClass']+' '+report['screen'];return
    assert report['controllerClass']=='TIOTileEditor','not Tile order'+tag
    sections=report['sections'];actions={r['id']:r for r in sections[2]['rows']};custom=sections[1]['rows']
    if screen=='tiles-kept':
        # The edit is still there, Save can send it, and the line under the actions says so.
        assert all(actions[k]['enabled'] for k in ('tiles-read','tiles-save','tiles-reset')) and sections[2]['footer']==w['kept'],'the kept order'+tag+': '+sections[2]['footer'];return
    assert actions['tiles-save']['enabled'] is False and actions['tiles-read']['enabled'] and actions['tiles-reset']['enabled'],'Save off, Read and Restore on'+tag
    # Without the guard the tapped Save reads again and writes the built-in order: the footer would then say it was saved.
    assert sections[2]['footer']==w['uncertain'],'the tapped Save wrote nothing'+tag+': '+sections[2]['footer']
    assert not any(r['movable'] for r in custom) and custom[-1]['switchOn'] is None and custom[-1]['accessory']==3,'the built-in order, not editable'+tag
# Music (MusicUI.m): Screen timeout is a value row (music); its choice page (music-timeout); a song from another app with the TMG25
# controls row (music-controls): Previous, Play or pause and Next, each a button of at least 44 pt that can be pressed, the middle one
# reading the shown state, and the status line starting with the word for the accepted command. Both pages end the Glasses
# group with Lyrics lead, a stepper at its default.
# The page has no Spotify section and Developer has no Spotify sign-in: no Spotify word on the page.
MUSIC_SCREENS=('music','music-timeout','music-controls')
MUSIC_WORDS={'en':{'timeout':'Screen timeout','choices':['Never','30 s','1 min'],'never':'Dark after 1 min with nothing playing','developer':'Developer',
                   'controls':['Previous','Play or pause','Next'],'playing':'Playing','lead':['Lyrics lead','0.5 s']},
             'zh-Hans':{'timeout':'息屏时间','choices':['常亮','30 秒','1 分钟'],'never':'没有播放时，1 分钟后息屏','developer':'开发者',
                        'controls':['上一首','播放或暂停','下一首'],'playing':'播放中','lead':['歌词提前','0.5 秒']}}
def check_music(screen,report,lang,stem):
    tag=' in '+str(stem);w=MUSIC_WORDS[lang];rows=[r for s in report['sections'] for r in s['rows']]
    # No Spotify anywhere on the page: section titles and footers, every row's title, status and VoiceOver label.
    if screen in ('music','music-controls'):
        texts=[str(s['title']) for s in report['sections']]+[str(s.get('footer')) for s in report['sections']]+[str(r.get(k)) for r in rows for k in ('title','status','axLabel')]
        assert not any('Spotify' in x for x in texts),'no Spotify section, row or footer'+tag+': '+str([x for x in texts if 'Spotify' in x])
        glasses=report['sections'][1]['rows'];lead=glasses[-1]
        assert len(glasses)==4 and lead['id']=='music-lyrics-lead' and [lead['axLabel'],lead['axValue']]==w['lead'] and lead['stepperValue']==500 and lead['stepperEnabled'] and lead['axAdjustable']==1,'Lyrics lead is the last Glasses row, a stepper at 0.5 s'+tag+': '+str(lead)
    if screen=='music':
        timeout=[r for r in rows if r['id']=='music-timeout'];assert len(timeout)==1,'one Screen timeout row'+tag
        t=timeout[0];assert t['axLabel']==w['timeout'] and t['axValue'] in w['choices'] and t['accessory']==1 and t['axButton']==1 and t['speedStep'] is None,'Screen timeout is a value row, no segments'+tag+': '+str(t)
        assert w['developer'] not in [s['title'] for s in report['sections']],'no developer rows on the Music page'+tag
    elif screen=='music-controls':
        now=report['sections'][0]['rows'];facts={}
        for f in report['kit']:
            if not f['hidden']:facts.setdefault(f['id'],f)   # the table keeps reused cells as hidden subviews: the row on screen
        assert len(now)==3 and now[1]['id']=='music-controls','the song, the controls row, the status'+tag+': '+str([r['id'] for r in now])
        for key,label in zip(('music-control-previous','music-control-play','music-control-next'),w['controls']):
            f=facts.get(key);assert f and f['label']==label and f['button'] and f['enabled'] and not f['hidden'] and f['frame'][3]>=44,'a 44 pt button that can be pressed'+tag+': '+str(f)
        assert facts['music-control-play']['value']==w['playing'],'Play or pause reads the shown state'+tag+': '+str(facts['music-control-play'])
        assert now[2]['title'].startswith(w['playing']),'the status line says the accepted command'+tag+': '+now[2]['title']
    elif screen=='music-timeout':
        assert report['controllerClass']=='TIOKitChoiceController' and report['screen']==w['timeout'],'the Screen timeout choice page'+tag
        assert [r['axLabel'] for r in rows]==w['choices'] and [r['axSelected'] for r in rows].count(1)==1,'three choices, one chosen'+tag
        assert [r['axValue'] or '' for r in rows]==[w['never'],'',''],'Never says when the page goes dark'+tag+': '+str([r['axValue'] for r in rows])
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
        assert nav['grabberClear'],'the details must scroll below the grabber, never under it: '+str(stem)+' '+nav['grabberGap']
        assert nav['modeControlVisible']!=active,'Walk/Cycle/Drive must be hidden while navigating and shown otherwise: '+str(stem)
        assert not active or nav['searchText'].strip(),'the collapsed top card must still show the destination: '+str(stem)
        # Options: Position (a value row with its choice page), Nearby roads, Map without a route and Keep glasses display on (switches), in that
        # order, each one element read as title and state; the footer says leaving the page does not end the trip.
        w=NAV_WORDS[lang];opts=nav['options']
        assert nav['optionsVisible'] and nav['optionsHeader']==w['header'] and nav['optionsFooter']==w['footer'],'the Options group, its header and footer: '+str(stem)
        assert [o['id'] for o in opts]==['nav-option-source','nav-option-roads','nav-option-area','nav-option-display'],'the settings are the Options rows, Position first (no simulation start with Live): '+str(stem)+' '+str([o['id'] for o in opts])
        source,roads,area,display=opts
        assert source['label']==w['position'] and source['value']==w['live'] and source['chevron'] and source['button'] and source['switchOn'] is None,'Position shows Live and opens its choice page: '+str(stem)+' '+str(source)
        for row,title in ((roads,w['roads']),(area,w['area']),(display,w['display'])):
            assert row['label']==title and row['switchOn'] in (True,False) and not row['chevron'],'a switch row: '+str(stem)+' '+str(row)
            assert row['value'] in ((w['on'],'1') if row['switchOn'] else (w['off'],'0')),'the switch row reads its state: '+str(stem)+' '+str(row)
        # At rest every setting and the footer are on screen, as drawn, not one scroll away. The status notes sit under the
        # buttons, or at accessibility sizes in the details above Options, never under the whole group.
        if report['contentSizeCategory']==STANDARD_SIZE:
            assert all(o['onScreen'] for o in opts) and nav['optionsFooterOnScreen'],'every Options row and the footer show at rest: '+str(stem)+' '+str([o['onScreen'] for o in opts])
            assert nav['notes']=='footer','the status notes sit under the buttons: '+str(stem)+' '+nav['notes']
        else:assert nav['notes']=='beforeOptions','at large text the status notes come before Options: '+str(stem)+' '+nav['notes']
        # The ⋯ menu: actions only (Reconnect glasses during a trip, the route's steps, the glasses' map requests, About), no setting.
        assert nav['menu']==([w['reconnect']] if active else [])+[w['steps'],w['asked'],w['about']],'the ⋯ menu holds actions only: '+str(stem)+' '+str(nav['menu'])
        # Its spoken hint names exactly what the menu holds now: Reconnect glasses only during a trip.
        hint=nav.get('menuHint','')
        assert all(item in hint for item in nav['menu']) and (active or w['reconnect'] not in hint),'the ⋯ hint names the menu as it is: '+str(stem)+' '+hint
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
# The Hermes page (HermesUI.m) without and with a connection, with made-up tasks (PreviewFixtures.m), and the page of the one
# that waits for an OK: screen -> the rows in their groups.
HERMES_USE=['hermes-connection','hermes-answer','hermes-new']
HERMES_SCREENS={'push-hermes':[HERMES_USE],'push-hermes-saved':[HERMES_USE],'hermes-tasks':[['hermes-task-0','hermes-task-1'],['hermes-waiting-0'],HERMES_USE,['hermes-answer-0','hermes-answer-1']],
                'hermes-permission':[['hermes-question'],['hermes-command','hermes-detail','hermes-allow','hermes-deny'],['hermes-state','hermes-stop']],
                'hermes-connection':[['kit-form-address','kit-form-key'],['kit-form-destructive-1']]}
HERMES_WORDS={'en':{'unset':'Not set','needs':'Not set up','working':'Working on it…','ok':'Needs your OK','allow':'Allow once','deny':"Don't allow",'stop':'Stop','form':'Connection'},
              'zh-Hans':{'unset':'未设置','needs':'尚未设置','working':'正在处理…','ok':'需要你同意','allow':'允许一次','deny':'不允许','stop':'停止','form':'连接'}}
def check_hermes(screen,report,lang,stem):
    tag=' in '+str(stem);w=HERMES_WORDS[lang];rows={r['id']:r for s in report['sections'] for r in s['rows']};form=screen=='hermes-connection'
    assert report['controllerClass']==('TIOKitFormController' if form else 'TIOHermesTaskPage' if screen=='hermes-permission' else 'TIOHermesPage'),'page'+tag+': '+report['controllerClass']
    assert report['screen']==(w['form'] if form else 'Hermes') and [[r['id'] for r in s['rows']] for s in report['sections']]==HERMES_SCREENS[screen],'title and rows'+tag
    if 'hermes-answer' in rows:
        saved=screen!='push-hermes';assert rows['hermes-connection']['axValue']==('hermes.example' if saved else w['unset']),'connection'+tag
        if saved:assert rows['hermes-answer']['switchOn'] is (screen=='hermes-tasks'),'the switch follows Answer with'+tag
        else:assert rows['hermes-answer']['switchOn'] is None and rows['hermes-answer']['axDimmed']==1 and rows['hermes-answer']['axValue']==w['needs'],'greyed without a connection'+tag
    if screen=='hermes-tasks':assert rows['hermes-task-0']['axLabel'].endswith(w['working']) and rows['hermes-task-1']['axLabel'].endswith(w['ok']),'states'+tag
    if screen=='hermes-permission':
        assert rows['hermes-command']['title']=='send_mail' and rows['hermes-detail']['title'] and [rows['hermes-'+k]['axLabel'] for k in ('allow','deny','stop')]==[w['allow'],w['deny'],w['stop']],'what Hermes wants, and the answers'+tag
    text=' '.join(s['title']+' '+s['footer'] for s in report['sections'])+' '.join(str(r.get(k) or '') for r in rows.values() for k in ('title','axLabel','axValue'))
    assert not re.search(r'\b(hub|kit|hermes)\.(?!example)[a-zA-Z]',text) and (han(text) if lang=='zh-Hans' else not han(text)),'page language'+tag+': '+text
# Glasses › Dashboard (BoardUI.m) over glasses made up on the phone (BoardFixtures.inc): its first page in each state, screen -> (the line at
# the bottom, the button, whether it can be pressed). push-board is the real page opened from its row, without glasses.
BOARD_FIRST={'board':(('The glasses use the built-in layout','眼镜正在使用内置布局'),('Send to glasses','发送到眼镜'),False),
             'board-changed':(('Changed on this phone, not sent yet','已在手机上更改，尚未发送'),('Send to glasses','发送到眼镜'),True),
             'board-sending':(('Sending… 2 of 4','正在发送… 2/4'),('Cancel','取消'),True),
             'board-failed':(('Not saved. Unfold and unlock the glasses','未保存。请展开并解锁眼镜'),('Send again','再次发送'),True),
             'board-firmware':(('Needs newer firmware','需要更新的固件'),('Update firmware','更新固件'),True),
             'push-board':(('Glasses not connected','眼镜未连接'),('Send to glasses','发送到眼镜'),False),
             'board-aside':(('The glasses kept restarting, so they went back to the built-in layout','眼镜反复重启，因此改用了内置布局'),('Send to glasses','发送到眼镜'),True),
             'board-off':(('The glasses kept restarting, so they switched this dashboard off','眼镜反复重启，因此关闭了此仪表盘'),('Reset layout','恢复内置布局'),True),
             'board-kept':(('Saved on the glasses','已保存到眼镜'),('Send to glasses','发送到眼镜'),False),
             'board-edit':(('The glasses use the built-in layout','眼镜正在使用内置布局'),('Send to glasses','发送到眼镜'),False)}
BOARD_PAGES=['page-left-2','page-left-1','page-main','page-right-1','page-right-2','page-right-3','add']
# The footer of the pages, and what the Reset row says when it can't be pressed.
BOARD_NOTES={'board-changed':("Events won't show",'日程不会显示'),'board-kept':("This layout has parts this app can't change",'此布局含有本 App 无法更改的部分')}
BOARD_RESET={'board':('Nothing to reset','无需恢复'),'board-edit':('Nothing to reset','无需恢复'),'board-changed':('Nothing to reset','无需恢复'),'board-sending':('Nothing to reset','无需恢复'),
             'board-failed':('Nothing to reset','无需恢复'),'board-firmware':('Needs newer firmware','需要更新的固件'),'push-board':('Not connected','未连接')}
# The pages under it: screen -> (class, title, the headers of the groups).
BOARD_UNDER={'board-main':('TIOBoardMainEditor',('Main','主页面'),['',('Clock','时钟'),('Shown when there is something','有内容时显示')]),
             'board-page':('TIOBoardSideEditor',('Left 1','左 1'),['','',('Blocks','内容'),'']),
             'board-page-list':('TIOBoardSideEditor',('Right 1','右 1'),['','',('Blocks','内容'),'']),
             'board-block':('TIOBoardChooser',('Choose a block','选择内容'),['',('Apps','应用'),('Actions','操作'),('Information','信息')]),
             'board-ends':('TIOKitChoiceController',('Left end','左端'),['']),
             'board-conflict':('UIAlertController',('The glasses have another layout','眼镜上是另一份布局'),None)}
BOARD_UNDER['board-main-busy']=BOARD_UNDER['board-main']
BOARD_CELLS={'board-page':[(r,c) for r in range(2) for c in range(4)],'board-page-list':[(0,0),(0,1)]}
BOARD_SCROLLED=('board-changed','board-kept','board-main','board-page-list')   # shown at their end, where the picture may have left the screen
BOARD_SHA={}   # the picture's bytes for a screen and a language: the same whatever the appearance and the text size
LOCALIZED_TITLE+=tuple(BOARD_FIRST)+tuple(BOARD_UNDER)+('push-fontLicenses',)
def check_board(screen,report,lang,stem,size):
    tag=' in '+str(stem);zh=int(lang=='zh-Hans');large=size==AX_SIZE;sections=report['sections'];rows={r['id'][6:]:r for s in sections for r in s['rows']}
    facts={f['id']:f for f in report['kit'] if not f.get('hidden')};lens=report['lens'];ids=[[r['id'][6:] for r in s['rows']] for s in sections]
    text=' '.join([report['screen'],lens.get('summary','')]+[s['title']+' '+s['footer'] for s in sections]+[str(r.get(k) or '') for r in rows.values() for k in ('title','status','voLabel','voValue')]+[str(f.get('label') or '') for f in facts.values()])
    assert (han(text) if zh else not han(text)),'page language'+tag
    assert not re.search(r'\b(board|kit|hub)\.[a-zA-Z]',text) and not re.search(r'\b(record|token|CRC|TB[SR]|TMG[0-9]*)\b',text),'a key or a word of the protocol'+tag
    assert all(r.get('voLabel') or r['title'] for k,r in rows.items() if k not in ('preview','bar','grid')),'every row speaks'+tag   # these three have elements of their own
    if lens or screen not in BOARD_SCROLLED+('board-block','board-ends','board-conflict'):
        assert lens['element'] and lens['summary'],'the picture is one element that says what it shows'+tag
        if screen!='push-board':assert BOARD_SHA.setdefault((screen,lang),lens['sha256'])==lens['sha256'],'the picture depends on the appearance or the text size'+tag
    if screen in BOARD_FIRST:
        line,button,on=BOARD_FIRST[screen];last=['undo','reset'] if screen in ('board-changed','board-sending','board-failed','board-firmware') else ['reset']
        assert report['controllerClass']=='TIOBoardHome' and report['screen']==('Dashboard','仪表盘')[zh],'the Dashboard page'+tag
        assert ids==[['preview']]+([['bar']] if large else [])+[BOARD_PAGES,(['click'] if screen=='board-kept' else [])+['leftEnd','rightEnd','hold'],last],'rows'+tag+': '+str(ids)
        assert [s['title'] for s in sections]==['']+(['']if large else [])+[('Pages','页面')[zh],('Controls','操作')[zh],''],'headers'+tag
        note=sections[-3]['footer'];assert note.startswith(BOARD_NOTES[screen][zh]) if screen in BOARD_NOTES else not note,'the note under the pages'+tag+': '+note
        no=BOARD_RESET.get(screen);assert rows['reset']['voDimmed']==(no is not None) and rows['reset']['voValue']==(no[zh] if no else ''),'Reset, or why not'+tag+': '+rows['reset']['voValue']
        assert (lens['page']==0 if screen not in BOARD_SCROLLED else True) and rows['leftEnd']['voValue']==('Dimmer','调暗')[zh] and rows['page-left-1']['voValue']==('Tools','工具')[zh],'values'+tag
        fixed=screen=='board-kept';assert rows['page-main']['voDimmed']==fixed and rows['page-main']['voValue']==((("Can't be changed here",'无法在此更改') if fixed else ('Pixel clock','像素时钟'))[zh]),'Main'+tag
        status,send=facts.get('board-status'),facts.get('board-send')
        if large and screen in BOARD_SCROLLED:assert not status and not send,'the bar goes with the rows'+tag
        else:assert status and send and status['element'] and status['label'].startswith(line[zh]) and send['label']==send['text']==button[zh] and bool(send['enabled'])==on,'the line and the button'+tag+': '+str(status)+str(send)
        assert not send or send['frame'][3]>=50 and status['frame'][1]+status['frame'][3]<=send['frame'][1],'the button under the line'+tag
        if not large:assert send['frame'][1]+send['frame'][3]<=report['windowSize'][1]-30,'both stay on the screen'+tag+': '+str(send['frame'])
        editing=screen=='board-edit';assert bool(report['editing'])==editing and [k for k in BOARD_PAGES if rows[k]['movable']]==([] if screen=='board-sending' else [k for k in BOARD_PAGES if k not in ('page-main','add')]),'pages that move'+tag
        bar=[f for f in report['kit'] if f.get('bar')];assert [f['id'] for f in bar]==['hub-close','info-button','board-edit'] and bar[2]['label']==((('Done','完成') if editing else ('Edit','编辑'))[zh]) and bar[2]['enabled']==(screen!='board-sending'),'Close, (i) and Edit'+tag+': '+str(bar)
        return
    cls,title,headers=BOARD_UNDER[screen];assert report['controllerClass']==cls and report['screen']==title[zh],'the page'+tag+': '+report['controllerClass']+' '+report['screen']
    if headers is not None:assert [s['title'] for s in sections]==[h and h[zh] for h in headers],'headers'+tag
    if screen in ('board-main','board-main-busy'):
        assert ids[1]==['clock','style','size','position','24h'] and ids[2]==['item-%d'%(1<<i) for i in (0,1,2,3,4,5,9,8,10)]+['countdown'],'rows'+tag+': '+str(ids)
        example=facts.get('board-example');assert large or screen in BOARD_SCROLLED or example['segments']==[('Idle','空闲')[zh],('Busy','忙碌')[zh],('On route','导航中')[zh]] and example['selected']==int(screen=='board-main-busy'),'the example'+tag
    if screen in BOARD_CELLS:
        cells=['cell-%d-%d'%c for c in BOARD_CELLS[screen]];assert ids==[['preview'],['gridSize','name'],cells if large else ['grid'],['delete']],'rows'+tag+': '+str(ids)
        if not large:
            on_page=[facts.get('board-'+c) for c in cells];assert all(f and f['element'] and f['button'] and min(f['frame'][2:])>=44 and f['label'].startswith(('Row 1' if c[5]=='0' else 'Row 2','第 1 行' if c[5]=='0' else '第 2 行')[zh]) for c,f in zip(cells,on_page)),'cells to tap'+tag+': '+str(on_page)
    if screen=='board-block':
        assert ids[0]==['block-empty'] and [len(g) for g in ids[1:]]==[13,2,8],'what can be chosen'+tag
        assert [k for k,r in rows.items() if r['accessory']==3]==['block-9-4'] and [k for k,r in rows.items() if not r['enabled']]==['block-5-0','block-6-0'],'the current one, and those without room'+tag
    if screen=='board-ends':assert len(sections[0]['rows'])==11 and [i for i,r in enumerate(sections[0]['rows']) if r['axSelected']==1]==[2] and sections[0]['footer'],'the ends'+tag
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
            if screen in RUNTIME_BACKUP:check_runtime_backup(screen,report,lang,stem)
            if screen in FLASH_COPY:check_flash_copy(screen,report,lang,stem)
            if screen in GLASSES_SHELL:check_glasses_shell(screen,report,lang,stem)
            if screen in HEADING_PROBE:check_heading_probe(screen,report,lang,stem)
            if screen in GLASSES_SHOT:check_glasses_shot(screen,report,lang,stem)
            if screen in NOTIF_COUNTS:check_notif_counts(screen,report,lang,stem)
            if screen=='editor-component':check_component(screen,report,lang,stem)
            if screen in LAYOUT_SCREENS:check_layout(screen,report,lang,stem,size)
            if screen in PANELS:check_panel(screen,report,lang,stem)
            if screen in BENCH_SCREENS:check_bench(screen,report,lang,stem,size)
            if screen in LOCK_SCREENS:check_lock(screen,report,lang,stem,size)
            if screen in UNAVAILABLE_SCREENS:check_unavailable(screen,report,lang,stem)
            if screen in BATTERY_SCREENS:check_battery(screen,report,lang,stem,size)
            if screen in BATTERY_HOLD+BATTERY_LOG+BATTERY_LAB:check_battery_lab(screen,report,lang,stem)
            if screen in BATTERY_READINGS:check_battery_readings(screen,report,lang,stem)
            if screen in BATTERY_CHOICE:check_battery_choice(screen,report,lang,stem)
            if screen in BATTERY_CLOSED:check_battery_closed(screen,report,lang,stem)
            if screen in KIT_SCREENS:check_kit(screen,report,lang,stem,size)
            if screen in HUB_PAGES:check_hub(screen,report,lang,stem,size)
            if screen in CHOICE_PAGES:check_choice(screen,report,lang,stem)
            if screen in FORM_PAGES:check_form(screen,report,lang,stem,size)
            if screen in CAMERA_SCREENS or screen=='camera-quality':check_camera(screen,report,lang,stem)
            if screen in RECORDINGS_SCREENS:check_recordings(screen,report,lang,stem,size)
            if screen in KNOWLEDGE_SCREENS:check_knowledge(screen,report,lang,stem)
            if screen in HERMES_SCREENS:check_hermes(screen,report,lang,stem)
            if screen in FOCUS_SCREENS or screen=='focus-minutes':check_focus(screen,report,lang,stem)
            if screen in TILE_SCREENS:check_tiles(screen,report,lang,stem)
            if screen in MUSIC_SCREENS:check_music(screen,report,lang,stem)
            if screen=='push-developerApps':check_apps(screen,report,lang,stem)
            if screen in BOARD_FIRST or screen in BOARD_UNDER:check_board(screen,report,lang,stem,size)
            if screen in CONFIRM_SCREENS:check_confirm(screen,report,lang,stem,size)
            if screen in INFO_SCREENS:check_info(screen,report,lang,stem)
            if screen in CONFIRM_ANSWERS:check_confirm_answer(screen,report,lang,stem)
            if screen in BAR_TITLE_SCREENS:check_bar_title(screen,report,lang,stem,size)
            if screen=='ota':title=report.get('barTitle') or {};assert title.get('shown') and title.get('whole'),'the update page shows its whole title in '+str(stem)+': '+str(title)
            sha=hashlib.sha256(png.read_bytes()).hexdigest();shas[(lang,look,size)]=sha
            receipts.append({'screen':screen,'language':lang,'appearance':look,'contentSize':size,'sha256':sha,'sections':len(report['sections'])})
        if ONE_PASS:continue
        for lang in LANGS:
            assert shas[(lang,'light',STANDARD_SIZE)]!=shas[(lang,'dark',STANDARD_SIZE)],screen+' '+lang+': light and dark shots are identical'
        assert shas[('en','light',STANDARD_SIZE)]!=shas[('en','light',AX_SIZE)],screen+': accessibility size shot is identical to the default size'
    (root/'tmg4-check.json').write_text(json.dumps({'passed':True,'matrix':[[s,l,a,c] for s,l,a,c in matrix()],'screens':receipts,'deviceIO':False,'hardwareValidated':False},indent=2)+'\n')
    print('PREVIEW MATRIX PASS: '+str(len(receipts))+' shots ('+str(len(screens))+' screens x '+str(len(matrix()))+')')
if __name__=='__main__':
    argv=sys.argv[1:]
    if argv[0]=='--one-pass':ONE_PASS=True;argv=argv[1:]
    check(Path(argv[0]),argv[1:])
