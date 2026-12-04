// The C34 teleprompter list hold: which bridge calls are held (ListHoldRules.m) and what each build identity means.
// The payloads are built the way the stock app's appear in the owner's wire log of 2026-12-04: business 20, protobuf
// f1 = 1, f2 = 1, f3 = JSON {"action": 2, "type": 1, "total", "chunkinfo", "items"}, then f4 empty, f5 = 0, f6 = 0.
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
#import "ListHoldRules.h"

static NSMutableData *Varint(NSMutableData *d, uint64_t v) {
    do {uint8_t b = v & 0x7f; v >>= 7; if (v) b |= 0x80; [d appendBytes:&b length:1];} while (v);
    return d;
}
static NSData *PacketOfType(uint64_t type, NSString *json) {
    NSData *j = [json dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *d = [NSMutableData data];
    Varint(d, 1 << 3 | 0); Varint(d, 1);
    Varint(d, 2 << 3 | 0); Varint(d, type);
    Varint(d, 3 << 3 | 2); Varint(d, j.length); [d appendData:j];
    Varint(d, 4 << 3 | 2); Varint(d, 0);
    Varint(d, 5 << 3 | 0); Varint(d, 0);
    Varint(d, 6 << 3 | 0); Varint(d, 0);
    return d;
}
static NSData *Packet(NSString *json) { return PacketOfType(1, json); }
static NSString *Item(NSString *title, NSString *preview) {
    return [NSString stringWithFormat:@"{\"did\": \"d1\", \"pin\": false, \"title\": \"%@\", \"offset\": 0, \"scroll\": 1, \"total\": 2963, \"timestamp\": 1796344255, \"preview\": \"%@\", \"timezone\": -28800}", title, preview];
}
// As long as the real one (594 bytes of JSON in the log), so the 2-byte length varint of f3 is exercised.
static NSString *List(NSString *chunkinfo, NSString *items) {
    NSMutableString *j = [NSMutableString stringWithString:@"{\"action\": 2, \"type\": 1, \"total\": 2"];
    if (chunkinfo) [j appendFormat:@", \"chunkinfo\": %@", chunkinfo];
    if (items) [j appendFormat:@", \"items\": %@", items];
    [j appendString:@"}"];
    return j;
}
static NSString *TwoItems(void) {
    return [NSString stringWithFormat:@"[%@, %@]", Item(@"Talk notes 会议", @"Good morning everyone, thank you for coming. Today I want to talk about three things that matter … ’quoted’ 😀"),
            Item(@"Script", @"First line of the second script, shorter than the other one.")];
}
static NSString *Chunk(id chunkid) {
    return [NSString stringWithFormat:@"{\"chunkid\": %@, \"total_items\": 2, \"islast\": true}", chunkid];
}
static NSDictionary *Args(id business, id payload) {
    NSMutableDictionary *a = [@{@"businessId": business, @"deviceId": @"dev-test", @"needAck": @NO, @"priority": @1, @"version": @1} mutableCopy];
    if (payload) a[@"payload"] = payload;
    return a;
}
// FlutterStandardTypedData stands in: an object whose `data` is the bytes.
@interface FakeTyped : NSObject
@property(nonatomic, copy) NSData *data;
@end
@implementation FakeTyped
@end

// The chunk number of a call that is held when nothing is kept, else nil (the hold's first decision on a connection).
static NSNumber *TIOListHoldChunkOf(id method, id arguments) {
    TIOListHoldMessage m;
    if (!TIOListHoldParse(method, arguments, &m)) return nil;
    return TIOListHoldStepFor(m, 0) == TIOListHoldPass ? nil : @(m.chunk);
}
static TIOListHoldMessage Parsed(NSString *json) {
    TIOListHoldMessage m = {NO, -1, -1};
    assert(TIOListHoldParse(@"rayneonet_sendMessage", Args(@20, Packet(json)), &m));
    return m;
}
static NSString *Update(int type, NSString *chunkinfo, NSString *items) {
    NSMutableString *j = [NSMutableString stringWithFormat:@"{\"action\": 2, \"type\": %d, \"total\": 2", type];
    if (chunkinfo) [j appendFormat:@", \"chunkinfo\": %@", chunkinfo];
    if (items) [j appendFormat:@", \"items\": %@", items];
    [j appendString:@"}"];
    return j;
}

static void Held(void) {
    NSData *real = Packet(List(Chunk(@1), TwoItems()));
    assert(real.length > 500);
    assert([TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, real)) isEqual:@1]);
    FakeTyped *typed = [FakeTyped new]; typed.data = real;
    assert([TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, typed)) isEqual:@1]);
    assert([TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20.0, real)) isEqual:@1]);
    // Later chunks keep their number; a missing or unusable chunk number counts as 1, a new list.
    assert([TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(List(Chunk(@3), TwoItems())))) isEqual:@3]);
    for (NSString *info in @[@"null", @"{}", @"[]", @"3", Chunk(@0), Chunk(@-2), Chunk(@"\"2\""), Chunk(@"2.5"), Chunk(@"true")])
        assert([TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(List(info, TwoItems())))) isEqual:@1]);
    assert([TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(List(nil, TwoItems())))) isEqual:@1]);
    // One item is enough, of any shape: the glasses start warming for any entry.
    assert([TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(List(Chunk(@1), @"[{}]")))) isEqual:@1]);
    assert([TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(@"{\"action\":2,\"items\":[1]}"))) isEqual:@1]);
}

static void Passed(void) {
    // An empty list starts no warming on the glasses, so it passes and their list sync completes.
    for (NSString *items in @[@"[]", @"{}", @"\"a\"", @"null", @"1"])
        assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(List(Chunk(@1), items)))));
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(List(Chunk(@1), nil)))));
    // Other actions and types on business 20: the state sync sent on every connect (f2 = 10, action 1), and the rest.
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, PacketOfType(10, @"{\"checksum\": \"\", \"state\": null, \"pageOffset\": 0, \"highLightOffset\": 0, \"action\": 1}"))));
    for (NSNumber *type in @[@0, @2, @10, @11, @257])
        assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, PacketOfType(type.unsignedLongLongValue, List(Chunk(@1), TwoItems())))));
    for (NSString *action in @[@"1", @"3", @"\"2\"", @"2.5", @"true", @"null"]) {
        NSString *j = [NSString stringWithFormat:@"{\"action\": %@, \"type\": 1, \"items\": %@}", action, TwoItems()];
        assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(j))));
    }
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet([NSString stringWithFormat:@"{\"type\": 1, \"items\": %@}", TwoItems()]))));
    // The same payload on any other business, method or business type passes.
    NSData *real = Packet(List(Chunk(@1), TwoItems()));
    for (id business in @[@15, @14, @19, @21, @22, @200, @-20, @2, @20.5, @"20", @YES, [NSNull null]])
        assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(business, real)));
    assert(!TIOListHoldChunkOf(@"rayneonet_sendFile", Args(@20, real)));
    assert(!TIOListHoldChunkOf(nil, Args(@20, real)));
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", nil));
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", @[@20]));
    // The weather and clock sends of the connect burst pass now.
    for (NSString *cmd in @[@"current_weather_update", @"weather_update", @"clock_update", @"dashboard_config", @"sync_time"]) {
        NSString *j = [NSString stringWithFormat:@"{\"cmd\": \"%@\", \"payload\": {\"value\": 0, \"mode\": 0, \"data\": \"\"}}", cmd];
        assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@15, PacketOfType(18, j))));
    }
}

static void Malformed(void) {
    NSData *good = Packet(List(Chunk(@1), TwoItems()));
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, nil)));
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, [NSData data])));
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, @"payload")));
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, @{@"data": good})));
    // Every truncation of a real packet is refused, or still names chunk 1 only when f2 and f3 are whole.
    for (NSUInteger n = 0; n < good.length; n++) {
        NSNumber *chunk = TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, [good subdataWithRange:NSMakeRange(0, n)]));
        assert(!chunk || [chunk isEqual:@1]);
    }
    // Field 2 and field 3 must both be there; the list in another field is not read.
    NSData *j = [List(Chunk(@1), TwoItems()) dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *no2 = [NSMutableData data]; Varint(no2, 3 << 3 | 2); Varint(no2, j.length); [no2 appendData:j];
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, no2)));
    NSMutableData *no3 = [NSMutableData data]; Varint(no3, 2 << 3 | 0); Varint(no3, 1); Varint(no3, 7 << 3 | 2); Varint(no3, j.length); [no3 appendData:j];
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, no3)));
    // The JSON must be an object.
    for (NSString *json in @[@"[2]", @"items", @"{\"action\": 2, \"items\": [1]", @"null", @""])
        assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, Packet(json))));
    // A length that runs past the end, an unknown wire type, a varint that never ends.
    uint8_t past[] = {0x10, 0x01, 0x1a, 0x20, '{', '}'};
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, [NSData dataWithBytes:past length:sizeof past])));
    uint8_t wire3[] = {0x10, 0x01, 0x0b, 0x1a, 0x02, '{', '}'};
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, [NSData dataWithBytes:wire3 length:sizeof wire3])));
    uint8_t endless[12]; memset(endless, 0xff, sizeof endless);
    assert(!TIOListHoldChunkOf(@"rayneonet_sendMessage", Args(@20, [NSData dataWithBytes:endless length:sizeof endless])));
}

// Every list type the glasses rebuild after (1 full sync, 2 pin, 3 add, 4 delete, 5 content update): with nothing
// kept, any message with entries is held except a delete, which cannot fill the glasses' empty list; an untitled
// document is held too (the glasses then warm the did and the date).
static void Types(void) {
    for (int type = 1; type <= 5; type++) {
        TIOListHoldMessage m = Parsed(Update(type, Chunk(@1), TwoItems()));
        assert(m.entries && m.type == type && m.chunk == 1);
        TIOListHoldStep step = TIOListHoldStepFor(m, 0);
        if (type == 1) assert(step == TIOListHoldRestart);
        else if (type == 4) assert(step == TIOListHoldPass);
        else assert(step == TIOListHoldKeep);
        // The phone's incremental pushes carry chunkinfo too, or none: the step is the same.
        assert(TIOListHoldStepFor(Parsed(Update(type, nil, TwoItems())), 0) == step);
        // With no entries nothing can fill the list: it passes.
        for (NSString *items in @[@"[]", @"null", @"{}"]) {
            TIOListHoldMessage e = Parsed(Update(type, Chunk(@1), items));
            assert(!e.entries && TIOListHoldStepFor(e, 0) == TIOListHoldPass);
        }
        assert(TIOListHoldStepFor(Parsed(Update(type, Chunk(@1), nil)), 0) == TIOListHoldPass);
    }
    NSString *untitled = [NSString stringWithFormat:@"[%@]", Item(@"", @"")];
    assert(TIOListHoldStepFor(Parsed(Update(3, Chunk(@1), untitled)), 0) == TIOListHoldKeep);
    assert(TIOListHoldStepFor(Parsed(Update(1, Chunk(@1), untitled)), 0) == TIOListHoldRestart);
    // A missing or unusable type is not a full sync and not a delete: held, appended.
    for (NSString *t in @[@"null", @"\"1\"", @"1.5", @"true"]) {
        NSString *j = [NSString stringWithFormat:@"{\"action\": 2, \"type\": %@, \"items\": %@}", t, TwoItems()];
        TIOListHoldMessage m = Parsed(j);
        assert(m.type == 0 && TIOListHoldStepFor(m, 0) == TIOListHoldKeep && TIOListHoldStepFor(m, 3) == TIOListHoldKeep);
    }
}

// With calls kept, every list message is kept after them in order, except chunk 1 of a full sync, which replaces them.
static void Steps(void) {
    for (int type = 2; type <= 5; type++) {
        assert(TIOListHoldStepFor(Parsed(Update(type, Chunk(@1), TwoItems())), 1) == TIOListHoldKeep);
        assert(TIOListHoldStepFor(Parsed(Update(type, Chunk(@1), @"[]")), 1) == TIOListHoldKeep);
    }
    assert(TIOListHoldStepFor(Parsed(Update(1, Chunk(@1), TwoItems())), 5) == TIOListHoldRestart);
    assert(TIOListHoldStepFor(Parsed(Update(1, Chunk(@1), @"[]")), 5) == TIOListHoldClearPass);
    assert(TIOListHoldStepFor(Parsed(Update(1, Chunk(@1), @"[]")), 0) == TIOListHoldPass);
    assert(TIOListHoldStepFor(Parsed(Update(1, Chunk(@2), TwoItems())), 1) == TIOListHoldKeep);
    assert(TIOListHoldStepFor(Parsed(Update(1, Chunk(@2), @"[]")), 1) == TIOListHoldKeep);
    assert(TIOListHoldStepFor(Parsed(Update(1, Chunk(@2), @"[]")), 0) == TIOListHoldPass);

    // A session, applied the way ListHold.m applies the steps: what is sent now, and what is kept for the release.
    NSArray *session = @[
        @[@"sync",  Update(1, Chunk(@1), TwoItems())],  // the reply to the glasses' request: kept
        @[@"add",   Update(3, Chunk(@1), TwoItems())],  // a new document: after it
        @[@"pin",   Update(2, Chunk(@1), TwoItems())],
        @[@"del",   Update(4, Chunk(@1), TwoItems())],  // a delete with documents kept: after them, in order
        @[@"edit",  Update(5, Chunk(@1), TwoItems())],
        @[@"sync2", Update(1, Chunk(@1), TwoItems())],  // a new full sync: replaces all of the above
        @[@"add2",  Update(3, nil, TwoItems())],
        @[@"empty", Update(1, Chunk(@1), @"[]")],       // every document deleted: the kept calls go, the empty list is sent
        @[@"del2",  Update(4, Chunk(@1), TwoItems())],  // nothing kept: the glasses' list is empty, a delete passes
        @[@"add3",  Update(3, Chunk(@1), TwoItems())],  // and a new document is held again
    ];
    NSMutableArray *kept = [NSMutableArray array], *sent = [NSMutableArray array];
    NSArray *keptAfter[10] = {
        @[@"sync"], @[@"sync", @"add"], @[@"sync", @"add", @"pin"], @[@"sync", @"add", @"pin", @"del"],
        @[@"sync", @"add", @"pin", @"del", @"edit"], @[@"sync2"], @[@"sync2", @"add2"], @[], @[], @[@"add3"]};
    for (NSUInteger i = 0; i < session.count; i++) {
        NSString *name = session[i][0];
        switch (TIOListHoldStepFor(Parsed(session[i][1]), kept.count)) {
            case TIOListHoldPass: [sent addObject:name]; break;
            case TIOListHoldClearPass: [kept removeAllObjects]; [sent addObject:name]; break;
            case TIOListHoldRestart: [kept removeAllObjects]; [kept addObject:name]; break;
            case TIOListHoldKeep: [kept addObject:name]; break;
        }
        assert([kept isEqual:keptAfter[i]]);
    }
    assert([sent isEqual:(@[@"empty", @"del2"])]);
}

static void Verdicts(void) {
    NSString *tmg21 = @"513d497d0f9f17279d869197ca9047943193af7afa2a3681b4e6c253b2dc0038";
    assert([TIOListHoldTMG21Build isEqual:tmg21]);
    assert(TIOListHoldVerdictForBuild(tmg21) == TIOListHoldUnsafe);
    assert(TIOListHoldVerdictForBuild(tmg21.uppercaseString) == TIOListHoldUnsafe);
    assert(TIOListHoldVerdictForBuild(@"43da81aa54696471c47c193c73371daf9fcb74b5ce5ead8d3107fd90dbf20771") == TIOListHoldSafe); // TMG20
    assert(TIOListHoldVerdictForBuild([@"0" stringByPaddingToLength:64 withString:@"0" startingAtIndex:0]) == TIOListHoldSafe);
    for (id bad in @[@"", [tmg21 substringToIndex:63], [tmg21 stringByAppendingString:@"0"], [[tmg21 substringToIndex:63] stringByAppendingString:@"g"],
                     [NSNull null], @64])
        assert(TIOListHoldVerdictForBuild(bad) == TIOListHoldUnknown);
    assert(TIOListHoldVerdictForBuild(nil) == TIOListHoldUnknown);
    assert([TIOListHoldVerdictName(TIOListHoldUnknown) isEqual:@"unknown"]);
    assert([TIOListHoldVerdictName(TIOListHoldUnsafe) isEqual:@"tmg21"]);
    assert([TIOListHoldVerdictName(TIOListHoldSafe) isEqual:@"safe"]);
}

int main(void) {
    @autoreleasepool {Held(); Passed(); Malformed(); Types(); Steps(); Verdicts();}
    puts("PASS list hold: business-20 teleprompter list messages that could fill the glasses' list are held and kept in order (every list type, untitled documents too), a full sync replaces what is kept, an empty one and a delete with nothing kept pass; other business-20 sends, weather and malformed payloads pass; malformed identities are refused");
    return 0;
}
