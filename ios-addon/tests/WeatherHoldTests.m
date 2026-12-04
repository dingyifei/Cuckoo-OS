// The C34 weather and clock hold: which bridge calls are held (WeatherHoldRules.m) and what each build identity means.
// The payloads are built the way the stock app's appear in the owner's wire log of 2026-12-04: business 15, protobuf
// f1 = 1, f2 = 18, f3 = JSON with "cmd", then f4 empty, f5 = 0, f6 = 0.
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
#import "WeatherHoldRules.h"

static NSMutableData *Varint(NSMutableData *d, uint64_t v) {
    do {uint8_t b = v & 0x7f; v >>= 7; if (v) b |= 0x80; [d appendBytes:&b length:1];} while (v);
    return d;
}
static NSData *Packet(NSString *json) {
    NSData *j = [json dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *d = [NSMutableData data];
    Varint(d, 1 << 3 | 0); Varint(d, 1);
    Varint(d, 2 << 3 | 0); Varint(d, 18);
    Varint(d, 3 << 3 | 2); Varint(d, j.length); [d appendData:j];
    Varint(d, 4 << 3 | 2); Varint(d, 0);
    Varint(d, 5 << 3 | 0); Varint(d, 0);
    Varint(d, 6 << 3 | 0); Varint(d, 0);
    return d;
}
static NSString *Cmd(NSString *cmd) {
    // As long as the real ones: the 2-byte length varint of f3 is exercised (146 and 324 bytes in the log).
    return [NSString stringWithFormat:@"{\"cmd\": \"%@\", \"payload\": {\"value\": 0, \"mode\": 0, \"data\": \"[{\\\"location\\\": \\\"Somewhere\\\", \\\"temp\\\": 17, \\\"icon\\\": 350, \\\"des\\\": \\\"Shower Rain\\\", \\\"temp_range\\\": \\\"21°/14°\\\"}]\", \"ts\": \"1796356284\"}}", cmd];
}
static NSDictionary *Args(NSNumber *business, id payload) {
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

static void Held(void) {
    assert([TIOWeatherHoldCommands() isEqual:(@[@"current_weather_update", @"weather_update", @"clock_update"])]);
    for (NSString *cmd in TIOWeatherHoldCommands()) {
        NSData *p = Packet(Cmd(cmd));
        assert(p.length > 140);
        assert([TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, p)) isEqual:cmd]);
        FakeTyped *typed = [FakeTyped new]; typed.data = p;
        assert([TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, typed)) isEqual:cmd]);
        // Short JSON (one-byte length) too.
        NSString *small = [NSString stringWithFormat:@"{\"cmd\":\"%@\"}", cmd];
        assert([TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, Packet(small))) isEqual:cmd]);
    }
}

static void Passed(void) {
    // Everything else the stock app sent in the same connect burst passes, on business 15 and elsewhere.
    for (NSString *cmd in @[@"sync_time", @"language_change", @"dashboard_config", @"system_unints_config", @"sync_account_info",
                            @"sync_user_name", @"life_log_guide", @"life_log_switch", @"request_general_status", @"request_general_settings",
                            @"weather_update_v2", @"clock", @"Weather_update", @"weather_update ", @""])
        assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, Packet(Cmd(cmd)))));
    NSData *weather = Packet(Cmd(@"weather_update"));
    for (NSNumber *business in @[@9, @11, @14, @16, @20, @21, @22, @150, @-15])
        assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(business, weather)));
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15.5, weather)));
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendFile", Args(@15, weather)));
    assert(!TIOWeatherHoldCommandOf(nil, Args(@15, weather)));
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", nil));
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", @[@15]));
    NSMutableDictionary *stringBusiness = [Args(@15, weather) mutableCopy]; stringBusiness[@"businessId"] = @"15";
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", stringBusiness));
}

static void Malformed(void) {
    NSData *good = Packet(Cmd(@"clock_update"));
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, nil)));
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, [NSData data])));
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, @"payload")));
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, @{@"data": good})));
    // Every truncation of a real packet is refused or still names the command only when f3 is whole.
    for (NSUInteger n = 0; n < good.length; n++) {
        NSString *cmd = TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, [good subdataWithRange:NSMakeRange(0, n)]));
        assert(!cmd || [cmd isEqual:@"clock_update"]);
    }
    // The JSON must be an object with a string cmd.
    for (NSString *json in @[@"[\"clock_update\"]", @"{\"cmd\": 1}", @"{\"cmd\": [\"clock_update\"]}", @"{\"Cmd\": \"clock_update\"}",
                             @"clock_update", @"{\"cmd\": \"clock_update\"", @"null"])
        assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, Packet(json))));
    // A cmd in another field than 3 is not read.
    NSData *j = [@"{\"cmd\":\"clock_update\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *other = [NSMutableData data]; Varint(other, 7 << 3 | 2); Varint(other, j.length); [other appendData:j];
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, other)));
    // A length that runs past the end, an unknown wire type, a varint that never ends.
    uint8_t past[] = {0x1a, 0x20, '{', '}'};
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, [NSData dataWithBytes:past length:sizeof past])));
    uint8_t wire3[] = {0x0b, 0x1a, 0x02, '{', '}'};
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, [NSData dataWithBytes:wire3 length:sizeof wire3])));
    uint8_t endless[12]; memset(endless, 0xff, sizeof endless);
    assert(!TIOWeatherHoldCommandOf(@"rayneonet_sendMessage", Args(@15, [NSData dataWithBytes:endless length:sizeof endless])));
}

static void Verdicts(void) {
    NSString *tmg21 = @"513d497d0f9f17279d869197ca9047943193af7afa2a3681b4e6c253b2dc0038";
    assert([TIOWeatherHoldTMG21Build isEqual:tmg21]);
    assert(TIOWeatherHoldVerdictForBuild(tmg21) == TIOWeatherHoldUnsafe);
    assert(TIOWeatherHoldVerdictForBuild(tmg21.uppercaseString) == TIOWeatherHoldUnsafe);
    assert(TIOWeatherHoldVerdictForBuild(@"43da81aa54696471c47c193c73371daf9fcb74b5ce5ead8d3107fd90dbf20771") == TIOWeatherHoldSafe); // TMG20
    assert(TIOWeatherHoldVerdictForBuild([@"0" stringByPaddingToLength:64 withString:@"0" startingAtIndex:0]) == TIOWeatherHoldSafe);
    for (id bad in @[@"", [tmg21 substringToIndex:63], [tmg21 stringByAppendingString:@"0"], [[tmg21 substringToIndex:63] stringByAppendingString:@"g"],
                     [NSNull null], @64])
        assert(TIOWeatherHoldVerdictForBuild(bad) == TIOWeatherHoldUnknown);
    assert(TIOWeatherHoldVerdictForBuild(nil) == TIOWeatherHoldUnknown);
    assert([TIOWeatherHoldVerdictName(TIOWeatherHoldUnknown) isEqual:@"unknown"]);
    assert([TIOWeatherHoldVerdictName(TIOWeatherHoldUnsafe) isEqual:@"tmg21"]);
    assert([TIOWeatherHoldVerdictName(TIOWeatherHoldSafe) isEqual:@"safe"]);
}

int main(void) {
    @autoreleasepool {Held(); Passed(); Malformed(); Verdicts();}
    puts("PASS weather hold: the three business-15 weather and clock commands are held and nothing else; malformed payloads and identities are refused");
    return 0;
}
