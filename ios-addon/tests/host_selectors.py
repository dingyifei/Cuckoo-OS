"""Host selector parity: every host method the addon hooks or calls, with its exact
Objective-C type encoding, read offline from the stock images (no device).

Usage: python3 -I tests/host_selectors.py <edition dir> <Runner.app> [<Runner.app> ...]

For each app: each listed method must exist in the named image with exactly the
listed encoding, and that encoding must satisfy the check the addon itself makes
before hooking or calling (the Signature()/CheckedSetter() predicates, copied below
as `accept`). test.py runs it on every stock app it is given; a host build where
any row differs fails here, and the addon's own runtime check would leave that
hook off. Each selector must also still appear in the
addon source file named in the row, so a hook added or renamed there without a
row here fails too. The C strings the addon depends on (C_STRINGS, such as a
notification name it observes) must be whole strings in the named host image,
and the source file must use them, not the wrong name the row lists.
"""
import importlib.util, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('objc_methods', HERE / 'objc_methods.py')
objc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(objc)

P = 'rayneo_venus_sdk_plugin.'
R, F = 'Runner', 'Frameworks/Flutter.framework/Flutter'
K = 'Frameworks/ffmpegkit.framework/ffmpegkit'
# (image, class, '+'/'-', selector, exact encoding, (return chars, [argument chars...]) the addon accepts, source file)
HOOKED = [
    (R, P + 'AiResultListenerBridge', '-', 'onAsrResult:isFinish:sessionId:', 'v36@0:8@16B24@28', ('v', ['@', 'Bc', '@']), 'Addon.m'),
    (R, P + 'AiResultListenerBridge', '-', 'onNlpResult:', 'v24@0:8@16', ('v', ['@']), 'Addon.m'),
    (R, P + 'AiResultListenerBridge', '-', 'onResponseComplete', 'v16@0:8', ('v', []), 'Addon.m'),
    (R, P + 'AiResultListenerBridge', '-', 'onAudioRecordStart', 'v16@0:8', ('v', []), 'Addon.m'),
    (R, P + 'AiResultListenerBridge', '-', 'onError:message:', 'v28@0:8i16@20', ('v', ['qQlLiI@', '@']), 'NoNetworkTurnHost.m'),
    (R, P + 'AlwaysOnResultListenerBridge', '-', 'onAlwaysOnResponse:', 'v24@0:8@16', ('v', ['@']), 'Addon.m'),
    (R, P + 'RayneoNetPluginBridge', '-', 'handleMethodCall:result:', 'v32@0:8@16@?24', ('v', ['@', '@']), 'DownloadOnlySafety.m'),
    (R, 'RayNeoAppStateAdapterImpl', '-', 'isAppInForeground', 'B16@0:8', ('Bc', []), 'NoNetworkTurnHost.m'),
    # The stock answer player (AssistantAudio.m): its session setup and the end of each answer.
    (R, 'RayNeoAudioPlayerAdapterImpl', '-', 'onCreate:', 'B24@0:8@16', ('Bc', ['@']), 'AssistantAudio.m'),
    (R, 'RayNeoAudioPlayerAdapterImpl', '-', 'onStart', 'B16@0:8', ('Bc', []), 'AssistantAudio.m'),
    (R, 'RayNeoAudioPlayerAdapterImpl', '-', 'onPlayAudio:', 'B24@0:8@16', ('Bc', ['@']), 'AssistantAudio.m'),
    (R, 'RayNeoAudioPlayerAdapterImpl', '-', 'onSendFinish', 'B16@0:8', ('Bc', []), 'AssistantAudio.m'),
    (R, 'RayNeoAudioPlayerAdapterImpl', '-', 'handleBufferQueueDrained', 'v16@0:8', ('v', []), 'AssistantAudio.m'),
    (R, 'RayNeoAudioPlayerAdapterImpl', '-', 'onDestroy', 'B16@0:8', ('Bc', []), 'AssistantAudio.m'),
    # The teleprompter's volume keys (AssistantAudio.m, hooked on 1.0.37 only).
    (R, 'Runner.VolumeKeyInterceptor', '-', 'onListenWithArguments:eventSink:', '@32@0:8@16@?24', ('@', ['@', '@']), 'AssistantAudio.m'),
    (F, 'FlutterEngine', '-', 'sendOnChannel:message:binaryReply:', 'v40@0:8@16@24@?32', ('v', ['@', '@', '@']), 'DownloadOnlySafety.m'),
    (F, 'FlutterEngine', '-', 'setMessageHandlerOnChannel:binaryMessageHandler:', 'q32@0:8@16@?24', ('vqlQ', ['@', '@']), 'WireLog.m'),
    (F, 'FlutterEngine', '-', 'setMessageHandlerOnChannel:binaryMessageHandler:taskQueue:', 'q40@0:8@16@?24@32', ('vqlQ', ['@', '@', '@']), 'WireLog.m'),
]
CALLED = [
    (R, P + 'VoiceAssistantHelper', '+', 'shared', '@16@0:8', ('@', []), 'Addon.m'),
    (R, P + 'VoiceAssistantHelper', '-', 'stopWorkflow', 'v16@0:8', ('v', []), 'Addon.m'),
    (R, P + 'AlwaysOnDebugAudioController', '-', 'getStatus', '@16@0:8', ('@', []), 'AlwaysOnAudioNative.m'),
    (R, P + 'AlwaysOnDebugAudioController', '-', 'configureDumpWithArguments:', 'B24@0:8@16', ('Bc', ['@']), 'AlwaysOnAudioNative.m'),
    (F, 'FlutterEngine', '-', 'ensureSemanticsEnabled', 'v16@0:8', ('v', []), 'HomeTabBridge.m'),
    (F, 'FlutterViewController', '-', 'engine', '@16@0:8', ('@', []), 'HomeTabBridge.m'),
    (F, 'FlutterMethodCall', '+', 'methodCallWithMethodName:arguments:', '@32@0:8@16@24', ('@', ['@', '@']), 'ExperimentalOTAFlash.m'),
    (F, 'FlutterStandardTypedData', '+', 'typedDataWithBytes:', '@24@0:8@16', ('@', ['@']), 'ProtocolContext.m'),
    (F, 'FlutterStandardMethodCodec', '+', 'sharedInstance', '@16@0:8', ('@', []), 'GlassesChannelHook.m'),
    (F, 'FlutterStandardMethodCodec', '-', 'decodeEnvelope:', '@24@0:8@16', ('@', ['@']), 'GlassesChannelHook.m'),
    (F, 'FlutterStandardMethodCodec', '-', 'encodeSuccessEnvelope:', '@24@0:8@16', ('@', ['@']), 'GlassesChannelHook.m'),
    # The stock FFmpegKit turns a recording into WAV. Only respondsToSelector: guards these at run time, never the types.
    # executeWithArguments: returns an FFmpegSession, whose superclass AbstractSession holds getReturnCode.
    (K, 'FFmpegKit', '+', 'executeWithArguments:', '@24@0:8@16', ('@', ['@']), 'RecordingTranscribe.m'),
    (K, 'AbstractSession', '-', 'getReturnCode', '@16@0:8', ('@', []), 'RecordingTranscribe.m'),
    (K, 'ReturnCode', '+', 'isSuccess:', 'B24@0:8@16', ('Bc', ['@']), 'RecordingTranscribe.m'),
]
# Key-value fields the voice takeover copies between official wrappers (Addon.m CopyResponse, TodoRuntime.m).
WRAPPER_FIELDS = {
    'RayNeoNlpResultWrapper': {'sub': '@', 'dialogId': '@', 'sessionId': '@', 'domain': '@', 'intent': '@', 'round': 'i',
                               'query': '@', 'spoken': '@', 'answer': '@', 'finished': 'B', 'offline': 'B', 'command': '@',
                               'hasNextRound': 'B', 'rawData': '@'},
    'NlpCommandWrapper': {'name': '@', 'params': '@'},
}
SWIFT_SYMBOLS = [('_$s23rayneo_venus_sdk_plugin28AlwaysOnDebugAudioControllerC6sharedACvpZ', 'AlwaysOnAudioNative.m')]
# C strings the addon depends on in a host image, as exact NUL-terminated strings:
# (image, string, source file that must use it as an @"..." literal, literal that must not appear in that file).
# Flutter posts its semantics update under the value of FlutterSemanticsUpdateNotification, not under the
# constant's own name; an observer of the wrong name never fires.
C_STRINGS = [
    (F, 'FlutterSemanticsUpdate', 'HomeTabBridge.m', 'FlutterSemanticsUpdateNotification'),
]


def parse(types):
    """'v36@0:8@16B24@28' -> ('v', ['@', ':', '@', 'B', '@']) first characters only."""
    out, i = [], 0
    while i < len(types):
        c = types[i]
        if c in 'rnNoORV':  # qualifiers
            i += 1
            continue
        out.append(c)
        i += 1
        if c == '@' and i < len(types) and types[i] == '?':
            i += 1
        if c == '^':
            i += 1
        while i < len(types) and types[i].isdigit():
            i += 1
    return out[0], out[1:]


def accepted(types, accept):
    ret, args = parse(types)
    want_ret, want_args = accept
    if ret not in want_ret or args[:2] != ['@', ':'] or len(args) - 2 != len(want_args):
        return False
    return all(a in allowed for a, allowed in zip(args[2:], want_args))


def main():
    edition, apps = Path(sys.argv[1]), [Path(a) for a in sys.argv[2:]]
    assert apps, 'usage: host_selectors.py <edition> <Runner.app>...'
    rows = HOOKED + CALLED
    for image, cls, kind, sel, types, accept, source in rows:
        assert accepted(types, accept), f'table row {cls} {sel}: {types} fails the addon check {accept}'
        text = (edition / source).read_text()
        assert f'"{sel}"' in text or f'@selector({sel})' in text, f'{sel} no longer appears in {source}'
    for symbol, source in SWIFT_SYMBOLS:
        assert symbol.lstrip('_') in (edition / source).read_text(), f'{symbol} no longer appears in {source}'
    for _image, string, source, wrong in C_STRINGS:
        text = (edition / source).read_text()
        assert f'@"{string}"' in text, f'{string} no longer appears in {source}'
        assert f'"{wrong}"' not in text, f'{source} uses {wrong}, which the host never posts'
    for app in apps:
        tables = {}
        for image in sorted({row[0] for row in rows}):
            assert (app / image).is_file(), f'{app.name}: {image} is missing; give a whole stock app'
            tables[image] = objc.methods(str(app / image))
        for image, cls, kind, sel, types, _accept, _source in rows:
            got = tables[image].get((cls, kind, sel))
            assert got == types, f'{app.name}: {kind}[{cls} {sel}] is {got!r}, expected {types!r}'
        for cls, fields in WRAPPER_FIELDS.items():
            for field, t in fields.items():
                getter = tables[R].get((cls, '-', field))
                setter = tables[R].get((cls, '-', 'set' + field[0].upper() + field[1:] + ':'))
                assert getter and parse(getter)[0] == t, f'{app.name}: {cls}.{field} getter {getter!r}'
                assert setter and parse(setter) == ('v', ['@', ':', t]), f'{app.name}: {cls}.{field} setter {setter!r}'
        symbols = objc.external_symbols(str(app / R))   # the names `nm -g` lists, read from the symbol table
        for symbol, _source in SWIFT_SYMBOLS:
            assert symbol in symbols, f'{app.name}: missing {symbol}'
        strings = {image: objc.c_strings(str(app / image)) for image in {row[0] for row in C_STRINGS}}
        for image, string, _source, _wrong in C_STRINGS:
            assert string.encode() in strings[image], f'{app.name}: {image} has no C string {string!r}'
        count = len(rows) + sum(2 * len(f) for f in WRAPPER_FIELDS.values()) + len(SWIFT_SYMBOLS) + len(C_STRINGS)
        print(f'PASS {app}: {count} host methods, wrapper fields, symbols and C strings with the expected encodings')


if __name__ == '__main__':
    main()
