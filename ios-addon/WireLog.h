#import <Foundation/Foundation.h>
// wirelog: a passive recorder for the Dart <-> native channel traffic of the host app.
// Compiled only with TIO_WIRE_LOG=1. It never changes arguments, results, ordering, threading or call counts;
// every entry point catches its own exceptions and switches the recorder off for the session if one fires.

// ---- session control (any thread) ----
FOUNDATION_EXPORT BOOL TIOWireLogActive(void);
FOUNDATION_EXPORT BOOL TIOWireLogStart(void);
FOUNDATION_EXPORT void TIOWireLogStop(void);
// active, records, dropped, bytes, file, files, totalBytes, disabledReason, incomplete, hookParts, wrappedChannels
FOUNDATION_EXPORT NSDictionary *TIOWireLogStatus(void);
// Counters only: no directory listing, safe to call from UI code often (active, records, dropped, bytes, file, disabledReason, incomplete, hookParts).
FOUNDATION_EXPORT NSDictionary *TIOWireLogLiveStatus(void);
FOUNDATION_EXPORT NSURL *TIOWireLogDirectory(void);
// Asks the writer queue to flush, then calls done on the main queue.
FOUNDATION_EXPORT void TIOWireLogFlush(void (^done)(void));
FOUNDATION_EXPORT NSArray<NSURL *> *TIOWireLogFiles(void);
// Off unless the user turns it on; start state does not otherwise survive a restart.
FOUNDATION_EXPORT BOOL TIOWireLogAutoStartEnabled(void);
FOUNDATION_EXPORT void TIOWireLogSetAutoStart(BOOL on);
FOUNDATION_EXPORT void TIOWireLogMaybeAutoStart(void);

// ---- hook entry points ----
// Call first thing in the bridge hook: marks the call as seen by the bridge (so the generic handler wrapper
// does not record it twice) and returns the channel name it arrived on.
FOUNDATION_EXPORT NSString *TIOWireLogClaimBridgeCall(void);
// Returns a block that forwards to `result` unchanged and records the call, the value and the latency.
// Returns `result` itself when recording is off. With a nil result it records the call alone and returns nil.
// Every d2n record (call, forwarded, result) carries `origin`: "rayneo", "cuckoo" or "unknown", as TIOChannelCallOrigin
// (DownloadOnlySafety.h) reads it from the original reply block. Events and notes are no one's call and have none.
FOUNDATION_EXPORT id TIOWireLogWrapBridgeResult(NSString *channel, id call, id result);
// The guard replaced the call with a checked copy (the teleprompter snapshot). Records what the plugin
// actually receives as d2n.forwarded, linked by callSeq to the d2n.call that recorded the original.
// `wrappedResult` is the block TIOWireLogWrapBridgeResult returned; anything else is ignored.
FOUNDATION_EXPORT void TIOWireLogBridgeForwarded(id wrappedResult, id call);
// Native -> Dart message (FlutterEngine sendOnChannel). Cheap; decoding happens on the writer queue.
FOUNDATION_EXPORT void TIOWireLogNativeToDart(NSString *channel, NSData *message);
// A native event that no channel carries (the assistant audio session: AssistantAudio.m), recorded as dir
// "native.note" with its kind and fields. The fields go through the same redaction as channel values; callers pass
// port types and flags, never port names or identifiers.
FOUNDATION_EXPORT void TIOWireLogNativeNote(NSString *kind, NSDictionary *fields);
// Wraps a FlutterBinaryMessageHandler for a matching channel; returns it unchanged otherwise.
FOUNDATION_EXPORT id TIOWireLogWrapHandler(NSString *channel, id handler);
// Replaces FlutterEngine's two handler setters. YES only when both are replaced; each part is kept on its own.
FOUNDATION_EXPORT BOOL TIOInstallWireLogHook(void);
// Which setters are replaced: plain (setMessageHandlerOnChannel:binaryMessageHandler:) and taskQueue (the same with taskQueue:).
// The plain one is enough for handlers set without a task queue; handlers set with one go past the plain hook.
typedef NS_OPTIONS(NSInteger, TIOWireLogHookPart) { TIOWireLogHookPlain = 1, TIOWireLogHookTaskQueue = 2, TIOWireLogHookComplete = 3 };
FOUNDATION_EXPORT NSInteger TIOWireLogHookParts(void);
// YES while either setter is not replaced (also before TIOInstallWireLogHook ran): messages to the handlers it would wrap are
// not recorded. Recording may still run; the REC mark and the Wire log page say it is incomplete. Also in the status as "incomplete".
FOUNDATION_EXPORT BOOL TIOWireLogRecordingIncomplete(void);
// The REC pill's text and VoiceOver label ("● REC", or the incomplete form), and the Wire log page's line, nil while complete.
// Here and not in WireLogUI.m so that a host test without UIKit reads exactly what the pill and the page show.
FOUNDATION_EXPORT NSString *TIOWireLogPillText(void);
FOUNDATION_EXPORT NSString *TIOWireLogPillAccessibility(void);
FOUNDATION_EXPORT NSString *TIOWireLogIncompleteLine(void);

// ---- channel policy ----
typedef NS_ENUM(NSInteger, TIOWireLogChannelClass) {
    TIOWireLogChannelIgnored = 0, // not a rayneo / venus channel: never recorded
    TIOWireLogChannelFull,        // recorded in full
    TIOWireLogChannelOpaque       // cloud, login, account, analytics, health, app-identity or platform-integrity traffic: channel name and byte count only
};
FOUNDATION_EXPORT TIOWireLogChannelClass TIOWireLogClassifyChannel(NSString *channel);
// Methods whose name contains token, login, auth, password, credential, secret or appidentity: name and size only, on any channel.
FOUNDATION_EXPORT BOOL TIOWireLogMethodIsSizeOnly(NSString *method);
// Text traffic, by channel or method name: assistant, speech recognition, captions and translation, memos, notifications, to-dos,
// calendar, calls, the map, the taxi link, activity, the volume keys, the main plugin's event channel (vad_status) and the app's own log lines. A text there is written as
// <redacted len=N>, bytes as their length. Only a code under a known name (type, state, sessionId, language, ...) stays. A text under an
// unknown name, a number in a list, and everything in the parameters of a spoken command are hidden.
FOUNDATION_EXPORT BOOL TIOWireLogIsText(NSString *channel, NSString *method);
// RayNeo's fixed words for why an update stopped (a closed list, WireLog.m), found in a text as whole tokens, at most four, each
// once, in order. A text the rule above writes as its length keeps these beside it: "<redacted len=45 stop=start_ack_timeout>".
FOUNDATION_EXPORT NSArray<NSString *> *TIOWireLogUpdateStopWords(NSString *text);

// ---- exposed for the host tests ----
FOUNDATION_EXPORT BOOL TIOWireLogKeyIsSensitive(NSString *key);
// The identifier names both redaction rules share (device_id ... key_alias, words joined by "_"): the key rule above
// and the free-text name=value rule (which takes "_", "." or "-" between the words). One list, so the two rules cannot
// drift apart. A name that is just "id" or "identifier" has its own line in both rules.
FOUNDATION_EXPORT NSArray<NSString *> *TIOWireLogIdentifierNames(void);
// user_<digits> -> user_<n>, and app container UUIDs in paths -> <uuid>. Applied to every recorded string.
FOUNDATION_EXPORT NSString *TIOWireLogScrubIdentifiers(NSString *s);
// An update message (business 9) that carries a piece of a firmware file keeps the piece's name, start, size and SHA-256,
// never its bytes (no SHA-256 when "TLK:" stands in it). Bytes that only look like one, without that business, keep their type and length.
// The other glasses protocol frames (rayneonet_sendMessage calls and their replies on a rayneo bridge channel, and receive events on the
// rayneonet event channel) keep their payload/data bytes in full, up to 64 KiB, only where they are known to hold nothing private: the
// businesses capabilities, update, log and pairing, the launcher commands listed in LauncherFrame, and the messages about the dashboard's
// layout (TBS:, TBR:) that their own reader takes. Every other frame is written as its envelope:
// version, type, its JSON with every text as its length, and the number of its bytes. A number in that JSON stays under the name of a code,
// an id or a count; in speech and text frames under any name; in navigation frames never. A frame that cannot be read, a payload that is no
// bytes, and a message in none of the usual forms are a length. The other fields of such a message follow the text rule; only the link's
// own error texts stay. Business numbers that differ within a call, its message and its reply count as an unknown one. File pieces (chunkData) are a length. Byte fields outside the protocol are length, SHA-256 and the first 32 bytes.
// Exception, everywhere: a "set PIN" lock record is written as its kind, request number and length, and a "TLK:" record
// the codec refuses as its length.
FOUNDATION_EXPORT BOOL TIOWireLogIsProtocolCall(NSString *channel, NSString *method);
FOUNDATION_EXPORT BOOL TIOWireLogIsProtocolEventChannel(NSString *channel);
// A redacted, JSON-safe copy of a Foundation / Flutter value tree.
FOUNDATION_EXPORT id TIOWireLogJSON(id value);
// Decodes a Flutter StandardMessageCodec buffer. ok=NO when the bytes are not a complete standard value.
FOUNDATION_EXPORT id TIOWireLogDecodeStandard(NSData *data, BOOL *ok);
// {codec: methodCall|envelope|errorEnvelope|message|raw, ...decoded fields or hex}. hint prefers envelope for event channels.
FOUNDATION_EXPORT NSDictionary *TIOWireLogDecodeMessage(NSData *data, BOOL preferEnvelope);
// Redirects the writer. Resets the session counters. Test only.
FOUNDATION_EXPORT void TIOWireLogConfigure(NSURL *directory, unsigned long long rotateBytes, unsigned long long capBytes);
// Blocks until everything queued so far is written and flushed. Test only.
FOUNDATION_EXPORT void TIOWireLogDrainForTest(void);
// Makes the next observed record throw inside the observer. Test only.
FOUNDATION_EXPORT void TIOWireLogInjectFaultForTest(void);
