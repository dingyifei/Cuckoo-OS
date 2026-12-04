#import "GlassesLogGate.h"
#import "A2UIProbe.h"
#include <assert.h>
// Host tests for the crash record fetch's gate. Synthetic events only; no I/O.
static NSDictionary *Ack(NSString *device, NSNumber *value, NSString *task) {
    return @{@"eventType": @"messageReceived", @"message": @{@"businessId": @11, @"deviceId": device,
             @"payload": TIOA2UIPacket(17, 0, @{@"cmd": @"start_log_task_ack", @"payload": @{@"mode": @0, @"value": value, @"data": task}})}};
}
static NSMutableDictionary *File(NSString *type, NSString *device, NSString *task) {
    NSMutableDictionary *e = [@{@"eventType": type, @"device": @{@"id": device}, @"role": @"receiver", @"taskId": task} mutableCopy];
    if ([type isEqual:@"fileShareSuccess"]) { e[@"fileName"] = @"venus_123_log.tar.lz4"; e[@"filePath"] = @"/private/mock/venus_123_log.tar.lz4"; }
    return e;
}
static BOOL (^const Yes)(NSDictionary *) = ^BOOL(NSDictionary *s) { (void)s; return YES; };
static BOOL (^const No)(NSDictionary *) = ^BOOL(NSDictionary *s) { (void)s; return NO; };
static BOOL Consumed(NSDictionary *d) { return [d[@"consume"] boolValue]; }

int main(void) { @autoreleasepool {
    NSString *task = @"73920000-1234-4567-8123-000000008642", *compact = [task stringByReplacingOccurrencesOfString:@"-" withString:@""];

    // No round: nothing is taken. A failed persist opens nothing.
    TIOGlassesLogGate *g = [[TIOGlassesLogGate alloc] initWithSnapshot:nil];
    assert(!Consumed([g accept:Ack(@"dev", @0, compact)]));
    assert(![g beginForDevice:@"dev" persist:No] && !g.roundOpen && [g.snapshot isEqual:@{}]);
    assert(![g beginForDevice:@"" persist:Yes]);
    __block NSDictionary *saved = nil;
    assert([g beginForDevice:@"dev" persist:^BOOL(NSDictionary *s) { saved = s; return YES; }]);
    assert([saved isEqual:g.snapshot] && [saved[@"open"] isEqual:@YES] && g.roundOpen && [g ownsRequestForDevice:@"dev"] && ![g ownsRequestForDevice:@"other"]);
    assert(![g beginForDevice:@"dev" persist:Yes]);   // one round at a time

    // ACK (the glasses send the task id as 32 hex digits), then the archive: the candidate, and the round is over.
    NSDictionary *d = [g accept:Ack(@"dev", @0, compact)];
    assert(Consumed(d) && [d[@"ack"][@"taskID"] isEqual:task] && [d[@"ack"][@"status"] isEqual:@0] && !d[@"candidate"]);
    assert(!Consumed([g accept:Ack(@"other", @0, compact)]));                              // another device's ACK
    assert(Consumed([g accept:File(@"fileShareStart", @"dev", compact)]));
    assert(Consumed([g accept:File(@"fileShareProgress", @"dev", compact)]));
    assert(!Consumed([g accept:File(@"fileShareProgress", @"other", compact)]));
    NSMutableDictionary *sender = File(@"fileShareProgress", @"dev", compact); sender[@"role"] = @"sender";
    assert(!Consumed([g accept:sender]));
    assert(!Consumed([g accept:File(@"fileShareSuccess", @"dev", NSUUID.UUID.UUIDString)]));   // another task, round has its own
    NSMutableDictionary *wrong = File(@"fileShareSuccess", @"dev", compact); wrong[@"fileName"] = @"voice.ogg";
    assert([[g accept:wrong][@"mismatch"] boolValue] && g.roundOpen);
    d = [g accept:File(@"fileShareSuccess", @"dev", task)];
    assert(Consumed(d) && [d[@"candidate"][@"taskID"] isEqual:task] && !g.roundOpen && ![g ownsRequestForDevice:@"dev"]);
    // The settled task's late events and its second ACK (value 4 can follow value 0) stay away from Flutter.
    assert([[g accept:File(@"fileShareSuccess", @"dev", task)][@"retired"] boolValue]);
    assert([[g accept:Ack(@"dev", @4, task)][@"retired"] boolValue]);
    // A task the fetch never saw is the RayNeo app's: not taken.
    assert(!Consumed([g accept:Ack(@"dev", @0, NSUUID.UUID.UUIDString)]));
    assert(!Consumed([g accept:File(@"fileShareSuccess", @"dev", NSUUID.UUID.UUIDString)]));
    assert(!Consumed([g accept:@{@"eventType": @"unrelated"}]));

    // Persisted: the known task survives a restart.
    TIOGlassesLogGate *restored = [[TIOGlassesLogGate alloc] initWithSnapshot:g.snapshot];
    assert(!restored.roundOpen && [[restored accept:File(@"fileShareProgress", @"dev", task)][@"retired"] boolValue]);

    // The glasses' refusals and failures arrive as ACKs of this round; the caller closes it.
    g = [[TIOGlassesLogGate alloc] initWithSnapshot:nil];
    assert([g beginForDevice:@"dev" persist:Yes]);
    d = [g accept:Ack(@"dev", @1, @"")];
    assert(Consumed(d) && [d[@"ack"][@"status"] isEqual:@1] && [d[@"ack"][@"taskID"] isEqual:@""] && g.roundOpen);
    assert(![g closeWithPersist:No] && g.roundOpen);   // a failed persist changes nothing
    assert([g closeWithPersist:Yes] && !g.roundOpen && ![g closeWithPersist:Yes]);
    // Closed before an ACK with a task: the device's next ACK is this round's late answer, retired with its files.
    NSString *late = NSUUID.UUID.UUIDString.lowercaseString;
    assert([g.snapshot[@"orphan"] isEqual:@YES]);
    assert([[g accept:Ack(@"dev", @0, late)][@"retired"] boolValue]);
    assert([[g accept:File(@"fileShareSuccess", @"dev", late)][@"retired"] boolValue]);
    assert(!Consumed([g accept:Ack(@"dev", @0, NSUUID.UUID.UUIDString)]));   // only the one

    // Value 4 after value 0 within the round; a failed transfer.
    g = [[TIOGlassesLogGate alloc] initWithSnapshot:nil];
    assert([g beginForDevice:@"dev" persist:Yes]);
    assert(Consumed([g accept:Ack(@"dev", @0, task)]));
    d = [g accept:Ack(@"dev", @4, task)];
    assert(Consumed(d) && [d[@"ack"][@"status"] isEqual:@4]);
    assert([[g accept:File(@"fileShareFailed", @"dev", task)][@"failed"] boolValue]);
    assert([[g accept:Ack(@"dev", @0, NSUUID.UUID.UUIDString)][@"mismatch"] boolValue]);   // another task while ours is known
    assert([g closeWithPersist:Yes] && [g.snapshot[@"orphan"] isEqual:@NO]);
    assert([[g accept:File(@"fileShareSuccess", @"dev", task)][@"retired"] boolValue]);

    // An archive before its ACK is held; it is accepted only when the ACK names its task.
    g = [[TIOGlassesLogGate alloc] initWithSnapshot:nil];
    assert([g beginForDevice:@"dev" persist:Yes]);
    assert([[g accept:File(@"fileShareSuccess", @"dev", task)][@"awaitingAck"] boolValue]);
    assert(!Consumed([g accept:File(@"fileShareProgress", @"dev", task)]));   // not known yet: only the success is held
    d = [g accept:Ack(@"dev", @0, task)];
    assert(Consumed(d) && d[@"candidate"] && !g.roundOpen);
    // Held, then an ACK for another task: refused, and the held task is retired.
    g = [[TIOGlassesLogGate alloc] initWithSnapshot:nil];
    assert([g beginForDevice:@"dev" persist:Yes]);
    assert([[g accept:File(@"fileShareSuccess", @"dev", task)][@"awaitingAck"] boolValue]);
    d = [g accept:Ack(@"dev", @0, late)];
    assert([d[@"mismatch"] boolValue] && !d[@"candidate"] && g.roundOpen);
    assert([[g accept:File(@"fileShareSuccess", @"dev", task)][@"retired"] boolValue]);
    // Held, then closed without an ACK: the held task is retired too.
    g = [[TIOGlassesLogGate alloc] initWithSnapshot:nil];
    assert([g beginForDevice:@"dev" persist:Yes]);
    assert([[g accept:File(@"fileShareSuccess", @"dev", task)][@"awaitingAck"] boolValue]);
    assert([g closeWithPersist:Yes]);
    assert([[g accept:File(@"fileShareSuccess", @"dev", task)][@"retired"] boolValue]);

    // An open round survives a restart as open (the caller closes it at launch).
    g = [[TIOGlassesLogGate alloc] initWithSnapshot:nil];
    assert([g beginForDevice:@"dev" persist:Yes]);
    assert(Consumed([g accept:Ack(@"dev", @0, task)]));
    restored = [[TIOGlassesLogGate alloc] initWithSnapshot:g.snapshot];
    assert(restored.roundOpen && [restored ownsRequestForDevice:@"dev"] && [[restored accept:File(@"fileShareSuccess", @"dev", task)] objectForKey:@"candidate"]);

    // Rounds never run out: the newest 32 tasks stay known, the oldest go.
    g = [[TIOGlassesLogGate alloc] initWithSnapshot:nil];
    NSMutableArray *tasks = [NSMutableArray new];
    for (int k = 0; k < 40; k++) {
        NSString *t = NSUUID.UUID.UUIDString.lowercaseString;
        [tasks addObject:t];
        assert([g beginForDevice:(k % 2 ? @"dev" : @"dev2") persist:Yes]);
        assert(Consumed([g accept:Ack(k % 2 ? @"dev" : @"dev2", @0, t)]));
        assert([g closeWithPersist:Yes]);
    }
    NSArray *known = g.snapshot[@"known"];
    assert(known.count == 32 && [known.lastObject isEqual:tasks.lastObject] && ![known containsObject:tasks[7]] && [known containsObject:tasks[8]]);
    restored = [[TIOGlassesLogGate alloc] initWithSnapshot:g.snapshot];
    assert([restored.snapshot[@"known"] isEqual:known]);

    NSLog(@"PASS: rounds open, settle and close; refusals and failures; late ACK of a closed round; held archive before its ACK; restart; 32 newest tasks kept; persist failures change nothing; no I/O");
} return 0; }
