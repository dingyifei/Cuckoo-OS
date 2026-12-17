// C41: the wire log's handler hook in whole, in part and not at all, with the real WireLog.m (Foundation only).
// argv: both | plain | queue | none = which of the stand-in FlutterEngine's two handler setters has the shape the hook accepts.
// The other one is there and works, but returns BOOL, so the hook leaves it alone (as when RayNeo's Flutter changes a setter).
// - Automatic start ("Start recording at launch"): recording starts in every case, and the status says incomplete unless both parts
//   are replaced. Before C41 the hook said YES with one part and nothing said the recording was incomplete.
// - Mark: the REC pill's text and VoiceOver label and the Wire log page's line say incomplete in exactly the same cases.
//   WireLogUI.m shows these three functions' results; package.test.mjs checks that it does.
// - Coverage: what goes past the hook. The stand-in's plain setter calls the taskQueue one with a nil queue, as Flutter's FlutterEngine
//   does, so with only the taskQueue part both kinds of handler are wrapped; with only the plain part a handler set with a task queue isn't.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "WireLog.h"
#import "TIOLanguage.h"
#include <stdio.h>
#include <stdlib.h>

static int Failures;
#define CHECK(cond, ...) do { if (!(cond)) { Failures++; fprintf(stderr, "FAIL %s:%d: ", __FILE__, __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

// Stand-in for what WireLog.m takes from DownloadOnlySafety.m.
NSString *TIOChannelCallOrigin(id reply) { return reply ? @"rayneo" : @"unknown"; }

static NSMutableDictionary<NSString *, id> *Handlers;
static int64_t PlainSetter(id self, SEL cmd, NSString *channel, id handler) {
    (void)cmd;
    SEL queued = NSSelectorFromString(@"setMessageHandlerOnChannel:binaryMessageHandler:taskQueue:");
    if ([self respondsToSelector:queued]) return ((int64_t (*)(id, SEL, id, id, id))objc_msgSend)(self, queued, channel, handler, nil);
    Handlers[channel] = handler; return 1;
}
static int64_t QueueSetter(id self, SEL cmd, NSString *channel, id handler, id queue) {
    (void)self; (void)cmd; (void)queue; Handlers[channel] = handler; return 1;
}

static NSString *Mode;
static BOOL Complete(void) { return [Mode isEqualToString:@"both"]; }

static void MakeEngine(void) {
    Class c = objc_allocateClassPair(NSObject.class, "FlutterEngine", 0);
    BOOL plainOK = [Mode isEqualToString:@"both"] || [Mode isEqualToString:@"plain"], queueOK = [Mode isEqualToString:@"both"] || [Mode isEqualToString:@"queue"];
    class_addMethod(c, NSSelectorFromString(@"setMessageHandlerOnChannel:binaryMessageHandler:"), (IMP)PlainSetter, plainOK ? "q@:@@?" : "B@:@@?");
    class_addMethod(c, NSSelectorFromString(@"setMessageHandlerOnChannel:binaryMessageHandler:taskQueue:"), (IMP)QueueSetter, queueOK ? "q@:@@?@" : "B@:@@?@");
    objc_registerClassPair(c);
}

static void TestAutoStart(void) {
    CHECK(TIOWireLogRecordingIncomplete(), "before the hook is installed the recording counts as incomplete");
    TIOWireLogSetAutoStart(YES);
    BOOL whole = TIOInstallWireLogHook();
    CHECK(whole == Complete(), "%s: the hook said %d", Mode.UTF8String, whole);
    NSInteger want = [Mode isEqualToString:@"both"] ? TIOWireLogHookComplete : [Mode isEqualToString:@"plain"] ? TIOWireLogHookPlain
        : [Mode isEqualToString:@"queue"] ? TIOWireLogHookTaskQueue : 0;
    CHECK(TIOWireLogHookParts() == want, "%s: parts %ld, want %ld", Mode.UTF8String, (long)TIOWireLogHookParts(), (long)want);
    CHECK(TIOInstallWireLogHook() == whole && TIOWireLogHookParts() == want, "%s: a second install changes nothing", Mode.UTF8String);
    TIOWireLogMaybeAutoStart();
    CHECK(TIOWireLogActive(), "%s: the automatic start records with any part of the hook", Mode.UTF8String);
    NSDictionary *s = TIOWireLogLiveStatus();
    CHECK([s[@"incomplete"] boolValue] == !Complete(), "%s: status incomplete=%s", Mode.UTF8String, [s[@"incomplete"] description].UTF8String);
    CHECK([s[@"hookParts"] integerValue] == want, "%s: status hookParts=%s", Mode.UTF8String, [s[@"hookParts"] description].UTF8String);
    CHECK(TIOWireLogRecordingIncomplete() == !Complete(), "%s: TIOWireLogRecordingIncomplete", Mode.UTF8String);
}

static void TestMark(void) {
    NSString *whole = [NSString stringWithFormat:@"● %@", TIOText(@"wirelog.pill")];
    NSString *part = [NSString stringWithFormat:@"● %@", TIOText(@"wirelog.pill.incomplete")];
    CHECK(![whole isEqualToString:part], "the two pill texts differ");
    CHECK([TIOWireLogPillText() isEqualToString:Complete() ? whole : part], "%s: pill reads %s", Mode.UTF8String, TIOWireLogPillText().UTF8String);
    CHECK([TIOWireLogPillAccessibility() isEqualToString:TIOText(Complete() ? @"wirelog.pill.accessibility" : @"wirelog.pill.accessibility.incomplete")],
          "%s: pill VoiceOver label %s", Mode.UTF8String, TIOWireLogPillAccessibility().UTF8String);
    NSString *line = TIOWireLogIncompleteLine();
    CHECK((line != nil) == !Complete(), "%s: the page's line is %s", Mode.UTF8String, line ? line.UTF8String : "nil");
    CHECK(!line || [line isEqualToString:TIOText(@"wirelog.incomplete")], "%s: the page's line is the incomplete text", Mode.UTF8String);
}

static void TestCoverage(void) {
    id engine = [NSClassFromString(@"FlutterEngine") new];
    id handler = [^(NSData *m, void (^r)(NSData *)) { (void)m; if (r) r(nil); } copy];
    ((int64_t (*)(id, SEL, id, id))objc_msgSend)(engine, NSSelectorFromString(@"setMessageHandlerOnChannel:binaryMessageHandler:"), @"rayneo_test/plain", handler);
    ((int64_t (*)(id, SEL, id, id, id))objc_msgSend)(engine, NSSelectorFromString(@"setMessageHandlerOnChannel:binaryMessageHandler:taskQueue:"), @"rayneo_test/queue", handler, [NSObject new]);
    NSArray *wrapped = TIOWireLogLiveStatus()[@"wrappedChannels"];
    NSInteger parts = TIOWireLogHookParts();
    // A handler set without a queue is wrapped by either part: the plain setter goes on through the taskQueue one.
    CHECK([wrapped containsObject:@"rayneo_test/plain"] == (parts != 0), "%s: plain handler wrapped=%d", Mode.UTF8String, [wrapped containsObject:@"rayneo_test/plain"]);
    CHECK((Handlers[@"rayneo_test/plain"] != handler) == (parts != 0), "%s: the engine keeps the wrapper for the plain handler", Mode.UTF8String);
    // A handler set with a task queue is wrapped only by the taskQueue part: this is what a missing taskQueue part loses.
    BOOL queued = (parts & TIOWireLogHookTaskQueue) != 0;
    CHECK([wrapped containsObject:@"rayneo_test/queue"] == queued, "%s: queued handler wrapped=%d", Mode.UTF8String, [wrapped containsObject:@"rayneo_test/queue"]);
    CHECK((Handlers[@"rayneo_test/queue"] != handler) == queued, "%s: the engine keeps the wrapper for the queued handler", Mode.UTF8String);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) { fprintf(stderr, "usage: %s both|plain|queue|none\n", argv[0]); return 2; }
        Mode = @(argv[1]);
        if (![@[@"both", @"plain", @"queue", @"none"] containsObject:Mode]) { fprintf(stderr, "unknown mode %s\n", argv[1]); return 2; }
        Handlers = [NSMutableDictionary new];
        NSURL *dir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"wirelog-hook-%d", getpid()]] isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
        TIOWireLogConfigure(dir, 0, 0);
        MakeEngine();
        TestAutoStart();
        TestMark();
        TestCoverage();
        TIOWireLogStop();
        TIOWireLogSetAutoStart(NO);
        TIOWireLogDrainForTest();
        [NSFileManager.defaultManager removeItemAtURL:dir error:nil];
        if (Failures) { fprintf(stderr, "wire-log-hook %s: %d failure(s)\n", argv[1], Failures); return 1; }
        printf("wire-log-hook %s: PASS\n", argv[1]);
    }
    return 0;
}
