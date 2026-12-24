"""Host core tests and unsigned iOS shim checks; no device, microphone or network."""
import os
import plistlib
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent

def run(args):
    subprocess.run(list(map(str, args)), check=True)

def caption_page(folder):
    """The Live captions page and its microphone input as a Mac Catalyst program, with Apple's audio and speech stood in for."""
    shared=HERE.parent/'local-translation/src'
    sdk=subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
    page=folder/'AppleCaptionPanel.swift'   # one file, so the tests reach the page's private parts
    page.write_text((HERE/'src/AppleCaptionPanel.swift').read_text()+(HERE/'src/AppleCaptionPanelTests.swift').read_text())
    plist=folder/'Info.plist'
    plist.write_bytes(plistlib.dumps({'CFBundleIdentifier':'io.turboio.caption-page-test','NSMicrophoneUsageDescription':'not used'}))
    exe=folder/'caption-page'
    host=[]
    for source in (HERE.parent/'LocalTranslationEntry.m',HERE.parent/'TIOScreenHold.m',HERE/'src/CaptionHostStubs.m'):
        host.append(folder/(source.stem+'.o'))
        run(['xcrun','--sdk','macosx','clang','-target','arm64-apple-ios26.0-macabi','-isysroot',sdk,'-iframework',sdk+'/System/iOSSupport/System/Library/Frameworks',
             '-fobjc-arc','-fmodules','-DTIO_APPLE_AI=1','-I',HERE.parent,'-c',source,'-o',host[-1]])
    bridge=folder/'bridge.h';bridge.write_text('#import "TIOScreenHold.h"\n#import "LocalTranslationEntry.h"\n')
    run(['xcrun','--sdk','macosx','swiftc','-swift-version','5','-parse-as-library','-target','arm64-apple-ios26.0-macabi','-sdk',sdk,
         '-Fsystem',sdk+'/System/iOSSupport/System/Library/Frameworks','-Xlinker','-sectcreate','-Xlinker','__TEXT','-Xlinker','__info_plist','-Xlinker',plist,
         '-import-objc-header',bridge,'-Xcc','-I'+str(HERE.parent),*host,page,HERE/'src/AppleAICore.swift',*[shared/(name+'.swift') for name in ('RealtimeText','MicrophoneInput','TIODesign','CaptionChrome')],
         '-o',exe])
    home=folder/'home';home.mkdir()
    subprocess.run([str(exe)],check=True,env={**os.environ,'CFFIXED_USER_HOME':str(home)},timeout=300)

def main():
    with tempfile.TemporaryDirectory(prefix='turbo-apple-ai-tests-') as folder:
        core = Path(folder) / 'core'
        run(['xcrun', 'swiftc', '-swift-version', '5', '-parse-as-library',
             HERE/'src/AppleAICore.swift', HERE/'src/AppleAICoreTests.swift', '-o', core])
        run([core])
        caption_page(Path(folder))
        out=Path(folder)/'out'
        run(['python3',HERE/'build.py','--out',out])
        import json,re
        dylib=out/'TurboAppleAI.dylib'
        symbols=subprocess.check_output(['nm',str(dylib)],text=True)
        for name in ['TIOAppleAIProbe','TIOAppleLLM','TIOAppleLLMTask','TIOAppleSpeech','TIOAppleSpeechTask','TIOAppleCaptionPanel','TIOAppleCaptionHost']: assert '_OBJC_CLASS_$_'+name in symbols
        for name in ['TIOCaptionHost','TIOCaptionLocalPanel','TIOCaptionPhoneProbe']: assert '_OBJC_CLASS_$_'+name not in symbols
        links=subprocess.check_output(['otool','-L',str(dylib)],text=True)
        info=json.loads((out/'build-info.json').read_text())
        for framework in ('FoundationModels','Speech','Translation'):
            if framework in info['sdkFrameworks']: assert framework+'.framework' in links
        assert '/usr/lib/swift/libswiftCore.dylib' in links
        commands=subprocess.check_output(['otool','-l',str(dylib)],text=True)
        assert re.search(r'minos\s+26\.0',commands)
        assert info['version']=='APPLE-AI-01'
        print('PASS apple-ai ios build')

if __name__ == '__main__':
    main()
