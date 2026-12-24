#import "WireLog.h"
#import "MethodHookStages.h"
#import "lock_codec.h"
#include "board/tb_cfg.h"
#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
#include <assert.h>
#include <signal.h>
#include <sys/resource.h>
static NSString *SHA(NSData *d) {
    unsigned char md[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(d.bytes, (CC_LONG)d.length, md);
    NSMutableString *s = [NSMutableString new]; for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [s appendFormat:@"%02x", md[i]];
    return s;
}

// Stand-ins for the Flutter classes the recorder recognises by name.
@interface FlutterStandardTypedData : NSObject
@property (nonatomic, strong) NSData *data;
@property (nonatomic) NSUInteger type;
@end
@implementation FlutterStandardTypedData
@end
@interface FlutterError : NSObject
@property (nonatomic, copy) NSString *code, *message;
@property (nonatomic, strong) id details;
@end
@implementation FlutterError
@end
// The recorder reads a call only through a plain dictionary or this exact class name.
@interface FlutterMethodCall : NSObject
@property (nonatomic, copy) NSString *method;
@property (nonatomic, strong) id arguments;
@end
@implementation FlutterMethodCall
@end
@interface Poison : NSObject
@end
@implementation Poison
- (NSString *)description { @throw [NSException exceptionWithName:@"Poison" reason:@"description" userInfo:nil]; }
@end
// Counts every message that reaches it. The recorder must send it none: a proxy or subclass could answer
// differently per read, and the OTA guard reads the same arguments after the recorder.
static NSUInteger ProxyMessages;
@interface CountingProxy : NSProxy
@end
@implementation CountingProxy
+ (instancetype)make { return [CountingProxy alloc]; }
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel { ProxyMessages++; return [NSObject instanceMethodSignatureForSelector:@selector(description)]; }
- (void)forwardInvocation:(NSInvocation *)inv { ProxyMessages++; __unsafe_unretained NSString *r = @"proxy"; [inv setReturnValue:&r]; }
@end
// A dictionary key (or set element) that counts every message the recorder could send it.
static NSUInteger KeyMessages;
@interface CountingKey : NSObject <NSCopying>
@end
@implementation CountingKey
- (NSUInteger)hash { KeyMessages++; return 7; }
- (BOOL)isEqual:(id)o { KeyMessages++; return o == self; }
- (id)copyWithZone:(NSZone *)z { KeyMessages++; return self; }
- (NSString *)description { KeyMessages++; return @"key"; }
@end
// A dictionary subclass that counts reads.
static NSUInteger SubclassReads;
@interface CountingDictionary : NSDictionary
@end
@implementation CountingDictionary { NSDictionary *_inner; }
- (instancetype)initWithInner:(NSDictionary *)d { if ((self = [super init])) _inner = d; return self; }
- (NSUInteger)count { SubclassReads++; return _inner.count; }
- (id)objectForKey:(id)k { SubclassReads++; return _inner[k]; }
- (NSEnumerator *)keyEnumerator { SubclassReads++; return _inner.keyEnumerator; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)st objects:(id __unsafe_unretained [])b count:(NSUInteger)n { SubclassReads++; return [_inner countByEnumeratingWithState:st objects:b count:n]; }
@end

// ---- a tiny StandardMessageCodec encoder, independent of the decoder under test; TestDecoder pins its bytes to the spec ----
static void PutSize(NSMutableData *d, NSUInteger n) {
    if (n < 254) { uint8_t b = (uint8_t)n; [d appendBytes:&b length:1]; }
    else if (n <= 0xffff) { uint8_t b = 254; uint16_t v = (uint16_t)n; [d appendBytes:&b length:1]; [d appendBytes:&v length:2]; }
    else { uint8_t b = 255; uint32_t v = (uint32_t)n; [d appendBytes:&b length:1]; [d appendBytes:&v length:4]; }
}
static void PutByte(NSMutableData *d, uint8_t b) { [d appendBytes:&b length:1]; }
static void PutValue(NSMutableData *d, id v);
static void PutAlign(NSMutableData *d, NSUInteger a) { while (d.length % a) PutByte(d, 0); }
static void PutValue(NSMutableData *d, id v) {
    if (v == NSNull.null) PutByte(d, 0);
    else if ([v isKindOfClass:NSString.class]) { NSData *u = [(NSString *)v dataUsingEncoding:NSUTF8StringEncoding]; PutByte(d, 7); PutSize(d, u.length); [d appendData:u]; }
    else if ([v isKindOfClass:NSData.class]) { PutByte(d, 8); PutSize(d, [(NSData *)v length]); [d appendData:v]; }
    else if ([v isKindOfClass:NSArray.class]) { PutByte(d, 12); PutSize(d, [(NSArray *)v count]); for (id e in v) PutValue(d, e); }
    else if ([v isKindOfClass:NSDictionary.class]) { PutByte(d, 13); PutSize(d, [(NSDictionary *)v count]); for (id k in [[v allKeys] sortedArrayUsingSelector:@selector(compare:)]) { PutValue(d, k); PutValue(d, v[k]); } }
    else if ([v isKindOfClass:NSNumber.class]) {
        const char *t = [v objCType];
        if (CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID()) PutByte(d, [v boolValue] ? 1 : 2);
        else if (t[0] == 'd') { PutByte(d, 6); PutAlign(d, 8); double x = [v doubleValue]; [d appendBytes:&x length:8]; }
        else if (t[0] == 'q') { PutByte(d, 4); int64_t x = [v longLongValue]; [d appendBytes:&x length:8]; }
        else { PutByte(d, 3); int32_t x = [v intValue]; [d appendBytes:&x length:4]; }
    }
}
static NSData *MethodCall(NSString *m, id args) { NSMutableData *d = [NSMutableData new]; PutValue(d, m); PutValue(d, args); return d; }
static NSData *Envelope(id value) { NSMutableData *d = [NSMutableData new]; PutByte(d, 0); PutValue(d, value); return d; }

static NSURL *TempDir(void) {
    NSURL *u = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[@"wirelog-test-" stringByAppendingString:NSUUID.UUID.UUIDString]] isDirectory:YES];
    return u;
}
static NSArray<NSDictionary *> *ReadAll(NSURL *dir, NSMutableArray<NSNumber *> *sizes) {
    NSMutableArray *out = [NSMutableArray new];
    for (NSString *n in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil] sortedArrayUsingSelector:@selector(compare:)]) {
        NSData *d = [NSData dataWithContentsOfFile:[dir.path stringByAppendingPathComponent:n]];
        [sizes addObject:@(d.length)];
        for (NSString *line in [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] componentsSeparatedByString:@"\n"]) {
            if (!line.length) continue;
            id j = [NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            assert([j isKindOfClass:NSDictionary.class]); // every line is a JSON object
            [out addObject:j];
        }
    }
    return out;
}
static NSArray<NSDictionary *> *Records(NSURL *dir) {
    NSMutableArray *r = [NSMutableArray new];
    for (NSDictionary *d in ReadAll(dir, [NSMutableArray new])) if (!d[@"type"]) [r addObject:d];
    return r;
}
static void Fresh(NSURL *dir, unsigned long long rotate, unsigned long long cap) { TIOWireLogConfigure(dir, rotate, cap); }

static void TestRedactionMore(void);
static void TestRedactionBareId(void);
static void TestRedactionDeviceIdText(void);
static void TestRedactionIdentifier(void);
static void TestRedactionIdInsideWords(void);
static void TestRedactionSerialAndAddressText(void);
static void TestRedactionLongRuns(void);
static void TestRedaction(void) {
    for (NSString *k in @[@"token", @"accessToken", @"access_token", @"refresh-token", @"Authorization", @"password", @"apiKey", @"API_KEY", @"APIKey",
                          @"cookie", @"Cookies", @"signature", @"ticket", @"credential", @"secret", @"clientSecret", @"authToken", @"jwt",
                          @"appkey", @"authcode", @"authCode", @"appKey", @"sessionKey", @"secret_key", @"pushkey", @"clientkey", @"sessionToken", @"oauthcode"])
        assert(TIOWireLogKeyIsSensitive(k));
    // False hits that must stay readable: glasses business fields.
    for (NSString *k in @[@"businessId", @"customId", @"keyboard", @"monkey", @"design", @"signal", @"assign", @"author", @"tokenizer",
                          @"eventType", @"payload", @"message", @"taskId", @"fileName", @"cmd", @"data", @"value", @"mode", @"turkey", @"ticketing",
                          @"key", @"keys", @"session", @"sign", @"keyCode", @"keyName", @"sessionId", @"hotkey", @"hockey"])
        assert(!TIOWireLogKeyIsSensitive(k));
    assert(!TIOWireLogKeyIsSensitive(@"") && !TIOWireLogKeyIsSensitive(nil));
    // Device, account and user identifiers, any case or separator.
    for (NSString *k in @[@"deviceId", @"DEVICE_ID", @"device_id", @"peerDeviceId", @"bindDeviceIdList", @"sn", @"SN", @"deviceSn", @"serial", @"serialNumber",
                          @"mac", @"macAddress", @"MAC_ADDRESS", @"uuid", @"UUID", @"deviceUUID", @"accountId", @"account_id", @"userId", @"USERID", @"Token"])
        assert(TIOWireLogKeyIsSensitive(k));
    for (NSString *k in @[@"machine", @"snapshot", @"serialize", @"businessId", @"taskId", @"sessionId", @"streamId"]) assert(!TIOWireLogKeyIsSensitive(k));
    NSDictionary *ids = TIOWireLogJSON(@{@"deviceId": @"AA:BB:CC:DD:EE:FF", @"sn": @"R1234", @"businessId": @9, @"q": @"device_id=ABCDEF12&x=1"});
    assert([ids[@"deviceId"] isEqualToString:@"<redacted len=17>"] && [ids[@"sn"] isEqualToString:@"<redacted len=5>"] && [ids[@"businessId"] isEqual:@9]);
    assert([ids[@"q"] isEqualToString:@"device_id=<redacted len=8>&x=1"]);
    // The user's user folder and app container UUIDs are masked in every string, short or long, and in keys.
    assert([TIOWireLogScrubIdentifiers(@"user_123") isEqualToString:@"user_<n>"]);
    assert([TIOWireLogScrubIdentifiers(@"/var/mobile/Containers/Data/Application/0A1B2C3D-4E5F-6789-ABCD-EF0123456789/Documents/user_98765/teleprompter/11111111-2222-3333-4444-555555555555")
            isEqualToString:@"/var/mobile/Containers/Data/Application/<uuid>/Documents/user_<n>/teleprompter/11111111-2222-3333-4444-555555555555"]);
    assert([TIOWireLogScrubIdentifiers(@"/private/var/containers/Bundle/Application/0a1b2c3d-4e5f-6789-abcd-ef0123456789/Runner.app") isEqualToString:@"/private/var/containers/Bundle/Application/<uuid>/Runner.app"]);
    assert([TIOWireLogScrubIdentifiers(@"superuser_1 and user_") isEqualToString:@"superuser_1 and user_"]);
    NSDictionary *paths = TIOWireLogJSON(@{@"user_42": @"user_42", @"list": @[@"Documents/user_7/x"]});
    assert([paths[@"user_<n>"] isEqualToString:@"user_<n>"] && [paths[@"list"][0] isEqualToString:@"Documents/user_<n>/x"]);

    NSDictionary *j = TIOWireLogJSON(@{@"businessId": @22, @"token": @"abcdef", @"nested": @{@"password": @"hunter2", @"customId": @7, @"list": @[@{@"Authorization": @"Bearer abc"}]},
                                       @"note": @"curl -H 'Authorization: Bearer abcdefghijklmnop' x", @"jwt": @"eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.c2ln",
                                       @"text": @"here eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.c2lnbmF0dXJl inside", @"plain": @"hello world, nothing secret"});
    assert([j[@"businessId"] isEqual:@22]);
    assert([j[@"token"] isEqualToString:@"<redacted len=6>"]);
    assert([j[@"nested"][@"password"] isEqualToString:@"<redacted len=7>"]);
    assert([j[@"nested"][@"customId"] isEqual:@7]);
    assert([j[@"nested"][@"list"][0][@"Authorization"] isEqualToString:@"<redacted len=10>"]);
    assert([j[@"note"] hasPrefix:@"curl -H 'Authorization: <redacted len="]); // bearer value replaced inside free text
    assert([j[@"note"] rangeOfString:@"abcdefghijklmnop"].location == NSNotFound);
    assert([j[@"jwt"] hasPrefix:@"<redacted"]);
    assert([j[@"text"] rangeOfString:@"eyJhbGci"].location == NSNotFound && [j[@"text"] hasPrefix:@"here <redacted len="] && [j[@"text"] hasSuffix:@"> inside"]);
    assert([j[@"plain"] isEqualToString:@"hello world, nothing secret"]);
    // A bare word that merely starts like a bearer header stays readable.
    assert([TIOWireLogJSON(@"Bearer of good news, long text") hasPrefix:@"Bearer of"]);
    // Redacting a value that is not a string still reports a length.
    assert([TIOWireLogJSON(@{@"secret": @[@1, @2, @3]})[@"secret"] isEqualToString:@"<redacted len=3>"]);
    assert([TIOWireLogJSON(@{@"apiKey": [NSData dataWithBytes:"abcd" length:4]})[@"apiKey"] isEqualToString:@"<redacted len=4>"]);
    TestRedactionMore();
    TestRedactionBareId();
    TestRedactionDeviceIdText();
    TestRedactionIdentifier();
    TestRedactionIdInsideWords();
    TestRedactionSerialAndAddressText();
    TestRedactionLongRuns();
}


// Serial numbers and addresses written as text under the names that mask a map key, and Swift's Optional(...) around a value.
static void TestRedactionSerialAndAddressText(void) {
    for (NSString *t in @[@"mac=AA:BB:CC:DD:EE:FF", @"mac: AA:BB:CC:DD:EE:FF", @"sn=R1234567", @"a, deviceMac=AA:BB:CC:DD:EE:FF", @"glassesSn: R1234567", @"bt_mac=AA:BB:CC:DD:EE:FF",
                          @"imei=R1234567", @"udid=R1234567", @"address=AA:BB:CC:DD:EE:FF", @"bluetoothAddress: AA:BB:CC:DD:EE:FF", @"sn: Optional(\"R1234567\")",
                          @"Optional(identifier: Optional(\"R1234567\"))", @"uuid: Optional(R1234567)"]) {
        NSString *out = TIOWireLogJSON(t);
        if ([out containsString:@"AA:BB"] || [out containsString:@"R1234567"] || ![out containsString:@"<redacted len="]) { fprintf(stderr, "not masked: %s -> %s\n", t.UTF8String, out.UTF8String); assert(0); }
    }
    // Words that only end or begin alike, and a value too short to be one, stay.
    for (NSString *t in @[@"asn=64512000", @"machine=iPhone17", @"snapshot=12345678", @"macro: expanded", @"addressBook=contacts", @"sn=12", @"state: Optional(\"connected\")"])
        assert([TIOWireLogJSON(t) isEqualToString:t]);
    for (NSString *k in @[@"address", @"bluetoothAddress", @"bluetooth_address"]) assert(TIOWireLogKeyIsSensitive(k));
    assert(!TIOWireLogKeyIsSensitive(@"addressBook"));
}

// A long text without a break (hex, Base64, one letter, credential words) must not hold the writer queue, and a name at its end is
// still found. The time limit is far above what a slow machine needs here and far below what a pattern that tries every length
// takes. It counts this thread's processor time, so a busy machine does not use it up.
static double Spent(void) { return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) / 1e9; }
static NSString *Run(NSString *unit, NSUInteger length) { return [@"" stringByPaddingToLength:length withString:unit startingAtIndex:0]; }
static void TestRedactionLongRuns(void) {
    NSMutableData *bytes = [NSMutableData dataWithLength:196608];
    uint32_t x = 39; for (NSUInteger i = 0; i < bytes.length; i++) { x = x * 1664525 + 1013904223; ((uint8_t *)bytes.mutableBytes)[i] = (uint8_t)(x >> 24); }
    NSMutableString *hex = [NSMutableString new]; for (NSUInteger i = 0; i < 131072; i++) [hex appendFormat:@"%02x", ((const uint8_t *)bytes.bytes)[i]];
    NSString *base64 = [bytes base64EncodedStringWithOptions:0], *urlSafe = [[base64 stringByReplacingOccurrencesOfString:@"+" withString:@"-"] stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    for (NSNumber *n in @[@8192, @262144]) {
        NSUInteger length = n.unsignedIntegerValue;
        for (NSString *t in @[Run(@"a", length), [hex substringToIndex:length], [base64 substringToIndex:length], [urlSafe substringToIndex:length], Run(@"token", length), Run(@"session key ", length), Run(@"private-key.", length), Run(@"serial number ", length), Run(@"api key ", length), Run(@"token.a", length)]) {
            double t0 = Spent();
            NSString *out = TIOWireLogJSON(t);
            double took = Spent() - t0;
            if (took > 10 || ![out isEqualToString:t]) { fprintf(stderr, "%lu characters of %s…: %.1f s\n", (unsigned long)length, [t substringToIndex:10].UTF8String, took); assert(0); }
        }
        // A value, a token or a name of that length is hidden itself (a name stays), and what stands behind it is still found.
        for (NSString *start in @[@"token=", @"note Bearer ", @"note eyJ", @"token.", @"session key: "]) {
            NSString *out = TIOWireLogJSON([NSString stringWithFormat:@"%@%@.abcdefgh.ab session key: abcdefgh12 password=secret99 Bearer abcdefgh13 end", start, Run(@"a", length - 100)]);
            BOOL found = YES; for (NSString *t in @[@"abcdefgh12", @"secret99", @"abcdefgh13"]) found = found && ![out containsString:t];
            if (!found || (![start isEqualToString:@"token."] && out.length > 250)) { fprintf(stderr, "%lu characters after %s: not hidden, or nothing found behind them\n", (unsigned long)length, start.UTF8String); assert(0); }
        }
        // Names that are each the value of the one before: hidden, and as quick.
        for (NSString *t in @[Run(@"secret: ", length), Run(@"token=", length)]) {
            double t0 = Spent();
            NSString *out = TIOWireLogJSON(t);
            double took = Spent() - t0;
            if (took > 10 || [out isEqualToString:t]) { fprintf(stderr, "%lu characters of %s…: %.1f s\n", (unsigned long)length, [t substringToIndex:6].UTF8String, took); assert(0); }
        }
        for (NSString *run in @[Run(@"a", length - 32), [hex substringToIndex:length - 32], Run(@"token", length - 32)])
            assert([TIOWireLogJSON([run stringByAppendingString:@"token=secret99"]) isEqualToString:[run stringByAppendingString:@"token=<redacted len=8>"]]);
        // Spaces where the value should be, and user folders, whose mask is longer than they are.
        for (NSString *t in @[[@"token=" stringByAppendingString:Run(@" ", length - 32)], [@"token" stringByAppendingString:Run(@"\n", length - 32)], [@"token=Optional(" stringByAppendingString:Run(@" ", length - 48)], Run(@"user_1 ", length - 32)]) {
            double t0 = Spent();
            NSString *out = TIOWireLogJSON([t stringByAppendingString:@", password=secret99"]);
            double took = Spent() - t0;
            if (took > 10 || [out containsString:@"secret99"]) { fprintf(stderr, "%lu characters of %s…: %.1f s, or not hidden behind them\n", (unsigned long)length, [t substringToIndex:6].UTF8String, took); assert(0); }
        }
    }
    // Longer than the patterns take, as it came or after the mask of the user folders: its length only.
    for (NSString *t in @[[NSString stringWithFormat:@"token=quince1234 %@ password=secret99", Run(@"a", 300000)], [Run(@"user_1 ", 262100) stringByAppendingString:@" password=secret99"]]) {
        double t0 = Spent();
        NSString *out = TIOWireLogJSON(t);
        double took = Spent() - t0;
        if (took > 10 || ![out isEqualToString:[NSString stringWithFormat:@"<redacted len=%lu>", (unsigned long)t.length]]) { fprintf(stderr, "%lu characters of %s…: %.1f s, or not its length\n", (unsigned long)t.length, [t substringToIndex:6].UTF8String, took); assert(0); }
    }
}

static void TestRedactionMore(void) {
    // Bare "key" / "session" / "sign" are credentials only when the value looks like one.
    NSDictionary *soft = TIOWireLogJSON(@{@"key": @"brightness", @"session": @"short", @"sign": @"x", @"keyCode": @4, @"sessionId": @"0123456789abcdef0123456789abcdef"});
    assert([soft[@"key"] isEqualToString:@"brightness"] && [soft[@"session"] isEqualToString:@"short"] && [soft[@"sign"] isEqualToString:@"x"]);
    assert([soft[@"keyCode"] isEqual:@4] && [soft[@"sessionId"] isEqualToString:@"0123456789abcdef0123456789abcdef"]);
    assert([TIOWireLogJSON(@{@"key": @"0123456789abcdef0123"})[@"key"] isEqualToString:@"<redacted len=20>"]);
    assert([TIOWireLogJSON(@{@"session": @"0123456789abcdef0123456789abcdef"})[@"session"] isEqualToString:@"<redacted len=32>"]);
    assert([TIOWireLogJSON(@{@"key": @"has spaces in it, long enough to count"})[@"key"] hasPrefix:@"has spaces"]);

    // JSON carried inside a string value.
    NSString *inner = @"{\"accessToken\":\"abcdef123456\",\"businessId\":22,\"nested\":\"{\\\"password\\\":\\\"hunter2hunter2\\\"}\"}";
    NSDictionary *j = TIOWireLogJSON(@{@"payload": inner, @"other": @"{\"a\": 1, \"b\" : 2}"});
    assert([j[@"payload"] rangeOfString:@"abcdef123456"].location == NSNotFound && [j[@"payload"] rangeOfString:@"hunter2"].location == NSNotFound);
    NSDictionary *back = [NSJSONSerialization JSONObjectWithData:[j[@"payload"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    assert([back[@"accessToken"] isEqualToString:@"<redacted len=12>"] && [back[@"businessId"] isEqual:@22]);
    assert([j[@"other"] isEqualToString:@"{\"a\": 1, \"b\" : 2}"]);               // JSON with nothing to hide is left byte-for-byte
    // Fragments that are not valid JSON, query strings, headers.
    NSString *cut = [TIOWireLogJSON(@"{\"token\":\"abcdefghijkl\", \"x\":") description];
    assert([cut rangeOfString:@"abcdefghijkl"].location == NSNotFound);
    NSString *url = TIOWireLogJSON(@"https://h.example/x?access_token=abc123def456&foo=1&appKey=zzzzzzzz");
    assert([url rangeOfString:@"abc123def456"].location == NSNotFound && [url rangeOfString:@"zzzzzzzz"].location == NSNotFound && [url containsString:@"foo=1"]);
    // The header's value goes whole, to the end of its line; the next line stays.
    NSString *hdr = TIOWireLogJSON(@"Authorization: Bearer abcdefghijklmnop and more text\nnext line stays");
    assert([hdr isEqualToString:@"Authorization: <redacted len=37>\nnext line stays"]);
    assert([TIOWireLogJSON(@"the token count is high, nothing to hide here")  isEqualToString:@"the token count is high, nothing to hide here"]);
}

// Every identifier in these four tests is made up.
// A value whose key is just "id": in a map of any depth, in JSON carried as text, and as a name inside a text.
static void TestRedactionBareId(void) {
    for (NSString *k in @[@"id", @"ID", @"Id", @"_id"]) assert(TIOWireLogKeyIsSensitive(k));
    NSDictionary *j = TIOWireLogJSON(@{@"id": @"AA:BB:CC:DD:EE:FF", @"list": @[@{@"id": @12345, @"name": @"left"}], @"none": @{@"id": NSNull.null}});
    assert([j[@"id"] isEqualToString:@"<redacted len=17>"] && [j[@"list"][0][@"id"] isEqualToString:@"<redacted len=5>"]);
    assert([j[@"list"][0][@"name"] isEqualToString:@"left"] && j[@"none"][@"id"] == NSNull.null);
    NSString *text = TIOWireLogJSON(@"{\"id\":7}");
    assert([text isEqualToString:@"{\"id\":\"<redacted len=1>\"}"]);
    for (NSString *s in @[@"connect id=AABBCCDDEEFF now", @"{name: left, id: AABBCCDDEEFF}", @"https://h.example/x?id=AABBCCDDEEFF&foo=1", @"cut {\"id\":\"AABBCCDDEEFF\", \"x\":", @"cut {\\\"id\\\":\\\"AABBCCDDEEFF\\\",",
                          @"_id = AABBCCDDEEFF", @"ID:AABBCCDDEEFF", @"id=AA:BB:CC:DD:EE:FF"]) {
        NSString *r = TIOWireLogJSON(s);
        assert([r containsString:@"<redacted len="] && ![r containsString:@"AABBCC"] && ![r containsString:@"EE:FF"]);
    }
    assert([TIOWireLogJSON(@"id=ABCD") isEqualToString:@"id=<redacted len=4>"]);
}
// device-id= inside a text, with the other separators and with account and user.
static void TestRedactionDeviceIdText(void) {
    assert([TIOWireLogJSON(@"open device-id=AABBCCDDEEFF&x=1") isEqualToString:@"open device-id=<redacted len=12>&x=1"]);
    for (NSString *n in @[@"device-id", @"Device-Id", @"device_id", @"deviceId", @"DEVICE-ID", @"peer-device-id", @"x-device-id", @"account-id", @"user-id"])
        for (NSString *sep in @[@"=", @": ", @" = ", @"\":\""]) {
            NSString *r = TIOWireLogJSON([NSString stringWithFormat:@"a %@%@AA:BB:CC:DD:EE:FF, then text", n, sep]);
            assert(([r isEqualToString:[NSString stringWithFormat:@"a %@%@<redacted len=17>, then text", n, sep]]));
        }
}
// "identifier", as CoreBluetooth prints a peripheral and a central (its own format strings), with the other separators, and as a key.
static void TestRedactionIdentifier(void) {
    NSString *u = @"00000000-1111-2222-3333-444444444444";
    assert(([TIOWireLogJSON([NSString stringWithFormat:@"<CBPeripheral: 0x100200300, identifier = %@, name = Glasses, mtu = 23, state = connected>", u])
             isEqualToString:@"<CBPeripheral: 0x100200300, identifier = <redacted len=36>, name = Glasses, mtu = 23, state = connected>"]));
    assert(([TIOWireLogJSON([NSString stringWithFormat:@"<CBCentral: 0x100200300 identifier = %@, MTU = 185>", u]) isEqualToString:@"<CBCentral: 0x100200300 identifier = <redacted len=36>, MTU = 185>"]));
    for (NSString *sep in @[@"=", @":", @" : ", @": ", @"\":\""])
        assert(([TIOWireLogJSON([NSString stringWithFormat:@"Identifier%@%@, end", sep, u]) isEqualToString:[NSString stringWithFormat:@"Identifier%@<redacted len=36>, end", sep]]));
    assert(TIOWireLogKeyIsSensitive(@"identifier") && TIOWireLogKeyIsSensitive(@"Identifier"));
    assert([TIOWireLogJSON(@{@"p": @[@{@"identifier": u}]})[@"p"][0][@"identifier"] isEqualToString:@"<redacted len=36>"]);
    NSDictionary *plain = @{@"bundleIdentifier": @"com.example.app", @"identifiers": @3, @"a": @"the identifier is unknown here", @"b": @"bundleIdentifier = com.example.app", @"c": @"reuse-identifier: cell-one"};
    assert([TIOWireLogJSON(plain) isEqual:plain]);
    // Known limit, also in the README: a device ID that stands alone in a text has no name to go by and stays.
    NSString *alone = [NSString stringWithFormat:@"connected to %@ now", u]; assert([TIOWireLogJSON(alone) isEqualToString:alone]);
}
// "id" inside a word, or as a word without a value, hides nothing.
static void TestRedactionIdInsideWords(void) {
    for (NSString *s in @[@"valid=abcdef, grid: 12345, paid=99999", @"task_id=abcdef12", @"task-id: abcdef12", @"taskId=abcdef12", @"businessId: 12345678", @"sessionId=0123456789abcdef", @"android: 14.0.1, width=1024",
                          @"the id is hidden, said the guide", @"identity: checked twice", @"I did: nothing unusual", @"video=enabled"])
        assert([TIOWireLogJSON(s) isEqualToString:s]);
    NSDictionary *plain = @{@"taskId": @"abcdef12", @"grid": @"abcdef12", @"valid": @YES, @"idx": @3, @"idle": @"abcdef12", @"streamId": @"abcdef12"};
    assert([TIOWireLogJSON(plain) isEqual:plain]);
}

static void TestJSON(void) {
    FlutterStandardTypedData *typed = [FlutterStandardTypedData new]; typed.data = [NSData dataWithBytes:"\x01\x02\xff" length:3]; typed.type = 0;
    FlutterError *err = [FlutterError new]; err.code = @"E1"; err.message = @"boom"; err.details = @{@"a": @1};
    id nested = @{@"b": @YES, @"n": NSNull.null, @"f": @2.5, @"i": @-3, @"nan": @(NAN), @"d": [NSData dataWithBytes:"\x00\x10\xab" length:3], @"t": typed,
                  @"e": err, @"sentinel": [NSObject new], @"arr": @[@1, @[@"x", @{@"y": NSNull.null}]], @1: @"numeric key", @"date": [NSDate dateWithTimeIntervalSince1970:5]};
    NSDictionary *j = TIOWireLogJSON(nested);
    assert([NSJSONSerialization isValidJSONObject:j]);
    assert([NSJSONSerialization dataWithJSONObject:j options:0 error:nil].length > 0);
    assert([j[@"b"] isEqual:@YES] && j[@"n"] == NSNull.null && [j[@"f"] isEqual:@2.5] && [j[@"i"] isEqual:@-3]);
    assert([j[@"nan"] isKindOfClass:NSString.class]);
    assert([j[@"d"][@"$hex"] isEqualToString:@"0010ab"] && [j[@"d"][@"len"] isEqual:@3]);
    assert([j[@"t"][@"$hex"] isEqualToString:@"0102ff"] && [j[@"t"][@"kind"] isEqualToString:@"typed:uint8"]);
    assert([j[@"e"][@"$error"][@"code"] isEqualToString:@"E1"] && [j[@"e"][@"$error"][@"details"][@"a"] isEqual:@1]);
    assert([j[@"sentinel"][@"$"] hasPrefix:@"sentinel"]);
    assert(j[@"arr"][1][1][@"y"] == NSNull.null);
    assert([j[@"1"] isEqualToString:@"numeric key"]);
    assert([j[@"date"][@"$date"] isEqual:@5]);
    // Bytes: length, SHA-256 and at most the first 32 bytes as hex.
    NSMutableData *big = [NSMutableData dataWithLength:70000]; ((uint8_t *)big.mutableBytes)[0] = 0xab;
    NSDictionary *b = TIOWireLogJSON(big);
    assert([b[@"len"] isEqual:@70000] && [b[@"truncated"] boolValue] && [b[@"$hex"] length] == 64 && [b[@"$hex"] hasPrefix:@"ab00"]);
    assert([b[@"sha256"] isEqualToString:SHA(big)]);
    NSDictionary *small = TIOWireLogJSON([NSData dataWithBytes:"\x01\x02" length:2]);
    assert([small[@"$hex"] isEqualToString:@"0102"] && !small[@"truncated"] && [small[@"sha256"] isEqualToString:SHA([NSData dataWithBytes:"\x01\x02" length:2])]);
    FlutterStandardTypedData *bigTyped = [FlutterStandardTypedData new]; bigTyped.data = big; bigTyped.type = 0;
    NSDictionary *bt = TIOWireLogJSON(bigTyped);
    assert([bt[@"$hex"] length] == 64 && [bt[@"len"] isEqual:@70000] && [bt[@"kind"] isEqualToString:@"typed:uint8"] && [bt[@"sha256"] isEqualToString:SHA(big)]);
    NSMutableData *rawBig = [NSMutableData dataWithLength:100]; memset(rawBig.mutableBytes, 0x80, 100);
    NSDictionary *rawRec = TIOWireLogDecodeMessage(rawBig, NO);
    assert([rawRec[@"codec"] isEqualToString:@"raw"] && [rawRec[@"data"] isEqual:(@{@"$hidden": @"bytes", @"len": @100})]);
    // Depth is bounded.
    id deep = @"leaf"; for (int i = 0; i < 40; i++) deep = @[deep];
    assert([NSJSONSerialization dataWithJSONObject:TIOWireLogJSON(deep) options:0 error:nil].length < 400);
}

// ---- fixtures written by hand from the StandardMessageCodec spec, independent of both the decoder and PutValue ----
// Type bytes: 0 null, 1 true, 2 false, 3 int32, 4 int64, 5 largeInt, 6 float64 (8-aligned), 7 string, 8 Uint8List,
// 9 Int32List (4-aligned), 10 Int64List (8), 11 Float64List (8), 12 list, 13 map, 14 Float32List (4).
static NSData *Hex(NSString *hex) {
    NSMutableData *d = [NSMutableData new];
    for (NSUInteger i = 0; i + 1 < hex.length; i += 2) { unsigned x = 0; sscanf([hex substringWithRange:NSMakeRange(i, 2)].UTF8String, "%2x", &x); uint8_t b = (uint8_t)x; [d appendBytes:&b length:1]; }
    return d;
}
static void Lit(NSMutableData *d, const char *bytes, NSUInteger n) { [d appendBytes:bytes length:n]; }
// A rayneonet receive event as captured on a phone (the first 32 bytes below are the capture, verbatim),
// completed with a "message" map: businessId int32 9, deviceId, a container path and a 300-byte Uint8List payload.
static NSData *CapturedEvent(NSData *payload) {
    NSMutableData *d = [Hex(@"000d0207096576656e745479706507126d65737361676553656e645375636365") mutableCopy];
    Lit(d, "ss", 2);                                                              // "messageSendSuccess" (0x12 bytes)
    Lit(d, "\x07\x07" "message" "\x0d\x04", 11);                                  // key "message", map of 4
    Lit(d, "\x07\x0a" "businessId" "\x03\x09\x00\x00\x00", 17);                   // int32 9
    Lit(d, "\x07\x08" "deviceId" "\x07\x11" "AA:BB:CC:DD:EE:FF", 29);
    NSString *path = @"/var/mobile/Containers/Data/Application/0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9/Documents/user_4242/x";
    NSData *utf8 = [path dataUsingEncoding:NSUTF8StringEncoding]; assert(utf8.length < 254);
    Lit(d, "\x07\x04" "note" "\x07", 7); uint8_t n = (uint8_t)utf8.length; [d appendBytes:&n length:1]; [d appendData:utf8];
    assert(payload.length >= 254 && payload.length <= 0xffff);
    Lit(d, "\x07\x07" "payload" "\x08\xfe", 11); uint16_t len = (uint16_t)payload.length; [d appendBytes:&len length:2]; [d appendData:payload];
    return d;
}
static NSData *Bytes300(void);
static NSData *UpdateFrame(unsigned type, NSString *json, NSData *file);
static NSData *ListFrame(void);
static FlutterStandardTypedData *Typed(NSData *d);
static FlutterMethodCall *Send(id payload);
static NSArray *Numbers(NSData *d);
static NSString *HexOf(NSData *d);
static BOOL IsFull(NSDictionary *b, NSData *d);
static void TestSpecFixtures(void) {
    // Every type byte, with the alignment padding the spec asks for (offsets count from the message start).
    NSData *all = [NSData dataWithBytes:"\x0c\x0f\x00\x01\x02\x03\xfe\xff\xff\xff\x04\x00\x00\x00\x00\x00\x01\x00\x00\x05\x02\x31\x66\x06\x00\x00\x00\x00\x00\x00\x04\x40\x07\x02\xc3\xa9\x08\x02\xde\xad\x09\x02\x00\x00\x07\x00\x00\x00\xf7\xff\xff\xff\x0a\x01\x00\x00\x05\x00\x00\x00\x00\x00\x00\x00\x0b\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xf8\x3f\x0e\x01\x00\x00\x00\x00\x00\x3f\x0d\x01\x07\x01\x6b\x03\x01\x00\x00\x00\x0c\x00" length:100];
    BOOL ok = NO; NSArray *v = TIOWireLogDecodeStandard(all, &ok);
    assert(ok && [v isKindOfClass:NSArray.class] && v.count == 15);
    assert(v[0] == NSNull.null && [v[1] isEqual:@YES] && [v[2] isEqual:@NO] && [v[3] isEqual:@-2] && [v[4] isEqual:@(1LL << 40)]);
    assert([v[5] isEqual:@"1f"] && [v[6] isEqual:@2.5] && [v[7] isEqual:@"é"] && [v[8] isEqual:[NSData dataWithBytes:"\xde\xad" length:2]]);
    assert([v[9][@"$typed"] isEqual:@"int32"] && [v[9][@"values"] isEqual:(@[@7, @-9])]);
    assert([v[10][@"$typed"] isEqual:@"int64"] && [v[10][@"values"] isEqual:@[@5]]);
    assert([v[11][@"$typed"] isEqual:@"float64"] && [v[11][@"values"] isEqual:@[@1.5]]);
    assert([v[12][@"$typed"] isEqual:@"float32"] && [v[12][@"values"] isEqual:@[@0.5]]);
    assert([v[13] isEqual:@{@"k": @1}] && [v[14] isEqual:@[]]);
    // A float64 that needs padding: its type byte sits at offset 2, so five zero bytes precede the value.
    NSData *padded = [NSData dataWithBytes:"\x0c\x01\x06\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xf8\x3f" length:16];
    v = TIOWireLogDecodeStandard(padded, &ok); assert(ok && [v isEqual:@[@1.5]]);
    // A method call and an error envelope, by hand.
    NSData *call = [NSData dataWithBytes:"\x07\x15" "rayneonet_sendMessage" "\x0d\x01\x07\x0a" "businessId" "\x03\x16\x00\x00\x00" length:42];
    NSDictionary *c = TIOWireLogDecodeMessage(call, NO);
    assert([c[@"codec"] isEqual:@"methodCall"] && [c[@"method"] isEqual:@"rayneonet_sendMessage"] && [c[@"arguments"][@"businessId"] isEqual:@22]);
    NSDictionary *err = TIOWireLogDecodeMessage([NSData dataWithBytes:"\x01\x07\x01" "E" "\x07\x02" "no" "\x00" length:9], YES);
    assert([err[@"codec"] isEqual:@"errorEnvelope"] && [err[@"code"] isEqual:@"E"] && [err[@"message"] isEqual:@"no"]);
    // The old off-by-one numbering is not the codec: a "string" under byte 6 is a float64 here and fails.
    assert([TIOWireLogDecodeMessage([NSData dataWithBytes:"\x00\x0c\x01\x06\x01k\x03\x01\x00\x00\x00" length:11], YES)[@"codec"] isEqual:@"raw"]);

    // The captured rayneonet receive event decodes as an envelope, on its own and through the recorder.
    NSData *frame = ListFrame(), *event = CapturedEvent(frame);
    assert([HexOf([event subdataWithRange:NSMakeRange(0, 32)]) isEqualToString:@"000d0207096576656e745479706507126d65737361676553656e645375636365"]);
    NSDictionary *e = TIOWireLogDecodeMessage(event, YES);
    assert([e[@"codec"] isEqual:@"envelope"] && [e[@"value"][@"eventType"] isEqual:@"messageSendSuccess"] && [e[@"value"][@"message"][@"businessId"] isEqual:@9]);
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", event);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *r = Records(dir);
    assert(r.count == 1 && [r[0][@"codec"] isEqual:@"envelope"] && [r[0][@"eventType"] isEqual:@"messageSendSuccess"]);
    NSDictionary *message = r[0][@"value"][@"message"];
    assert(IsFull(message[@"payload"], frame));                                         // promoted in full, not cut to 32 bytes
    assert([message[@"deviceId"] isEqualToString:@"<redacted len=17>"]);
    assert([message[@"note"] isEqualToString:@"/var/mobile/Containers/Data/Application/<uuid>/Documents/user_<n>/x"]);
    assert([r[0][@"len"] isEqual:@(event.length)]);
}

static void TestDecoder(void) {
    // PutValue writes the spec's bytes (checked against hand-written ones, not against the decoder).
    NSMutableData *pin = [NSMutableData new]; PutValue(pin, @{@"k": @[@1, @"é", [NSData dataWithBytes:"\xff" length:1], NSNull.null, @YES, @(1LL << 40), @0.5]});
    assert([pin isEqualToData:[NSData dataWithBytes:"\x0d\x01\x07\x01\x6b\x0c\x07\x03\x01\x00\x00\x00\x07\x02\xc3\xa9\x08\x01\xff\x00\x01\x04\x00\x00\x00\x00\x00\x01\x00\x00\x06\x00\x00\x00\x00\x00\x00\x00\xe0\x3f" length:40]]);
    NSDictionary *args = @{@"businessId": @22, @"token": @"s3cret", @"list": @[@YES, NSNull.null, @2.5, @"é"], @"blob": [NSData dataWithBytes:"\x01\x02" length:2], @"big": @(1LL << 40)};
    NSDictionary *call = TIOWireLogDecodeMessage(MethodCall(@"rayneonet_sendMessage", args), NO);
    assert([call[@"codec"] isEqualToString:@"methodCall"] && [call[@"method"] isEqualToString:@"rayneonet_sendMessage"]);
    assert([call[@"arguments"][@"businessId"] isEqual:@22] && [call[@"arguments"][@"token"] isEqualToString:@"<redacted len=6>"]);
    assert([call[@"arguments"][@"list"][2] isEqual:@2.5] && [call[@"arguments"][@"list"][3] isEqualToString:@"é"]);
    assert([call[@"arguments"][@"blob"][@"$hex"] isEqualToString:@"0102"] && [call[@"arguments"][@"big"] isEqual:@(1LL << 40)]);

    NSDictionary *ev = TIOWireLogDecodeMessage(Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @20, @"payload": [NSData dataWithBytes:"\xde\xad" length:2]}}), YES);
    assert([ev[@"codec"] isEqualToString:@"envelope"] && [ev[@"value"][@"message"][@"payload"][@"$hex"] isEqualToString:@"dead"]);

    NSMutableData *errEnv = [NSMutableData new]; PutByte(errEnv, 1); PutValue(errEnv, @"code"); PutValue(errEnv, @"msg"); PutValue(errEnv, NSNull.null);
    assert([TIOWireLogDecodeMessage(errEnv, YES)[@"codec"] isEqualToString:@"errorEnvelope"]);

    // A plain message, a long (>253) string, and a list of 300 ints use the extended size encodings.
    assert([TIOWireLogDecodeMessage(MethodCall(@"x", @[]), NO)[@"arguments"] isEqual:@[]]);
    NSString *longS = [@"" stringByPaddingToLength:300 withString:@"ab" startingAtIndex:0];
    NSMutableData *msg = [NSMutableData new]; PutValue(msg, longS);
    NSDictionary *m = TIOWireLogDecodeMessage(msg, NO);
    assert([m[@"codec"] isEqualToString:@"message"] && [m[@"value"] isEqualToString:longS]);
    NSMutableArray *ints = [NSMutableArray new]; for (int i = 0; i < 300; i++) [ints addObject:@(i)];
    NSMutableData *list = [NSMutableData new]; PutValue(list, ints);
    assert([[TIOWireLogDecodeMessage(list, NO)[@"value"] lastObject] isEqual:@299]);

    // Typed lists keep their alignment padding (int32 list after one byte of header).
    NSMutableData *typedList = [NSMutableData new];
    PutByte(typedList, 9); PutSize(typedList, 2); PutAlign(typedList, 4); int32_t a = 7, b = -9; [typedList appendBytes:&a length:4]; [typedList appendBytes:&b length:4];
    BOOL ok = NO; id v = TIOWireLogDecodeStandard(typedList, &ok);
    assert(ok && [v[@"values"] isEqual:(@[@7, @-9])] && [v[@"$typed"] isEqualToString:@"int32"]);

    // Custom (pigeon) types, truncation, trailing garbage, and a size that points past the end all fall back to a length.
    NSData *pigeon = [NSData dataWithBytes:"\x80\x01\x02" length:3];
    NSDictionary *raw = TIOWireLogDecodeMessage(pigeon, NO);
    assert([raw[@"codec"] isEqualToString:@"raw"] && [raw[@"data"] isEqual:(@{@"$hidden": @"bytes", @"len": @3})] && [raw[@"len"] isEqual:@3]);
    NSData *whole = MethodCall(@"m", @{@"a": @"hello"});
    assert([TIOWireLogDecodeMessage([whole subdataWithRange:NSMakeRange(0, whole.length - 2)], NO)[@"codec"] isEqualToString:@"raw"]);
    NSMutableData *trailing = [whole mutableCopy]; PutByte(trailing, 0);
    assert([TIOWireLogDecodeMessage(trailing, NO)[@"codec"] isEqualToString:@"raw"]);
    assert([TIOWireLogDecodeMessage([NSData dataWithBytes:"\x07\xfd" length:2], NO)[@"codec"] isEqualToString:@"raw"]);
    assert([TIOWireLogDecodeMessage([NSData data], NO)[@"codec"] isEqualToString:@"empty"]);
    // Every prefix of a valid buffer must be handled without crashing (the sanitizers watch this).
    for (NSUInteger n = 0; n < whole.length; n++) (void)TIOWireLogDecodeMessage([whole subdataWithRange:NSMakeRange(0, n)], NO);
}

static void TestChannelPolicy(void) {
    assert(TIOWireLogClassifyChannel(@"com.rayneo/sdk") == TIOWireLogChannelFull);
    assert(TIOWireLogClassifyChannel(@"com.rayneo/sdk/rayneonet") == TIOWireLogChannelFull);
    assert(TIOWireLogClassifyChannel(@"rayneo_venus_sdk_plugin/asr") == TIOWireLogChannelFull);
    assert(TIOWireLogClassifyChannel(@"voice_assistant_events") == TIOWireLogChannelFull);
    assert(TIOWireLogClassifyChannel(@"flutter/platform") == TIOWireLogChannelIgnored);
    assert(TIOWireLogClassifyChannel(@"") == TIOWireLogChannelIgnored && TIOWireLogClassifyChannel(nil) == TIOWireLogChannelIgnored);
    assert(TIOWireLogClassifyChannel(@"rayneo/account/login") == TIOWireLogChannelOpaque);
    assert(TIOWireLogClassifyChannel(@"rayneo_http_client") == TIOWireLogChannelOpaque);
    assert(TIOWireLogClassifyChannel(@"com.rayneo.venus/push") == TIOWireLogChannelOpaque);
    assert(TIOWireLogClassifyChannel(@"com.rayneo.venus/push/msg") == TIOWireLogChannelOpaque);
    assert(TIOWireLogClassifyChannel(@"rayneo_native_plugin/analytics_delivery") == TIOWireLogChannelOpaque);
    for (NSString *c in @[@"rayneo_native_plugin/health_dashboard", @"rayneo_native_plugin/health_dashboard_events"]) assert(TIOWireLogClassifyChannel(c) == TIOWireLogChannelOpaque);
    // What a flash is judged by stays in full: the connection, the firmware update and the messages to the glasses (the folder note is no channel).
    for (NSString *c in @[@"com.rayneo/sdk", @"com.rayneo/sdk/rayneonet", @"com.rayneo/sdk/rayneonet_event", @"rayneo_native_plugin", @"rayneo_venus_sdk_plugin"]) assert(TIOWireLogClassifyChannel(c) == TIOWireLogChannelFull);
    assert(TIOWireLogMethodIsSizeOnly(@"refreshToken") && TIOWireLogMethodIsSizeOnly(@"login") && TIOWireLogMethodIsSizeOnly(@"getAuthInfo") && TIOWireLogMethodIsSizeOnly(@"LOGIN_BY_CODE"));
    assert(!TIOWireLogMethodIsSizeOnly(@"rayneonet_sendMessage") && !TIOWireLogMethodIsSizeOnly(@"startAsr") && !TIOWireLogMethodIsSizeOnly(nil));
}

// The health channel in the log itself, both ways: the channel, the direction, the method and a size, and nothing of what was in it.
static void TestHealthBySize(void) {
    NSDictionary *steps = @{@"metrics": @[@{@"metricId": @"steps", @"status": @"ok", @"value": @48151, @"systemGoalValue": @48152}], @"heartRate": @"seventytwo"};
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); assert(TIOWireLogStart());
    TIOWireLogNativeToDart(@"rayneo_native_plugin/health_dashboard_events", Envelope(steps));
    void (^ask)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"rayneo_native_plugin/health_dashboard", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(steps)); });
    ask(MethodCall(@"queryHealthDashboardToday", @{@"goal": @48153}), ^(__unused NSData *d) {});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet_event", Envelope(@{@"eventType": @"bleStateChanged", @"newState": @"authSuccess"}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == 4);
    assert([r[0][@"bytes"] isEqual:@(Envelope(steps).length)] && [r[1][@"bytes"] isEqual:@(Envelope(steps).length)] && [r[2][@"method"] isEqual:@"queryHealthDashboardToday"]);
    for (NSUInteger i = 0; i < 3; i++) { assert([r[i][@"opaque"] isEqual:@YES] && !r[i][@"value"] && !r[i][@"arguments"] && !r[i][@"data"]); for (NSString *t in @[@"seventytwo", @"steps", @"heartRate", @"goal"]) assert(![r[i].description containsString:t]); }
    assert(!r[3][@"opaque"] && [r[3][@"value"][@"newState"] isEqual:@"authSuccess"]);
}

// The proof of the phone and the app in the log itself: call, answer and error by name and size. The field names are the app's, the values are made up.
static void TestEvidenceBySize(void) {
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); assert(TIOWireLogStart());
    NSData *proof = Envelope(@{@"evidence": @"quince-proof", @"available": @YES}), *ask = MethodCall(@"collect", @{@"clientDataHash": @"quince-hash", @"bindingValue": @"quince-binding"});
    NSMutableData *error = [NSMutableData new]; PutByte(error, 1); PutValue(error, @"quince_failed"); PutValue(error, @"quince"); PutValue(error, NSNull.null);
    for (NSData *answer in @[proof, error])
        ((void (^)(NSData *, void (^)(NSData *)))TIOWireLogWrapHandler(@"rayneo_platform_integrity/evidence", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(answer); }))(ask, ^(__unused NSData *d) {});
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == 4);
    NSUInteger calls = 0, bytes = 0;
    for (NSDictionary *one in r) {
        assert([one[@"opaque"] isEqual:@YES] && !one[@"value"] && !one[@"arguments"] && !one[@"data"] && !one[@"code"] && !one[@"message"]);
        calls += [one[@"method"] isEqual:@"collect"]; bytes += [one[@"bytes"] unsignedIntegerValue];
        for (NSString *t in @[@"quince", @"clientDataHash", @"bindingValue", @"available"]) assert(![one.description containsString:t]);
    }
    assert(calls >= 2 && bytes == proof.length + error.length + 2 * ask.length);
}

static void TestWriter(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 4000, 16000);
    assert(!TIOWireLogActive());
    assert(TIOWireLogStart() && TIOWireLogActive());
    for (int i = 0; i < 400; i++) TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"i": @(i), @"pad": @"xxxxxxxxxxxxxxxxxxxxxxxx"}));
    TIOWireLogStop();
    assert(!TIOWireLogActive());
    TIOWireLogDrainForTest();
    NSMutableArray *sizes = [NSMutableArray new];
    NSArray *all = ReadAll(dir, sizes);
    unsigned long long total = 0;
    for (NSNumber *s in sizes) { total += s.unsignedLongLongValue; assert(s.unsignedLongLongValue <= 4000); }   // rotation keeps every file within its limit
    assert(sizes.count > 1);
    assert(total <= 16000);                                                                                     // the cap holds for the whole directory
    assert(sizes.count <= 4);
    NSArray *recs = Records(dir);
    assert(recs.count > 20 && recs.count < 400);                                                                // the oldest files were dropped
    assert([recs.lastObject[@"i"] isEqual:@399] == NO); // i lives inside value, not at top level
    assert([recs.lastObject[@"value"][@"i"] isEqual:@399]);                                                    // the newest survive
    assert([recs.lastObject[@"eventType"] isEqualToString:@"messageReceived"]);
    NSNumber *prev = @0;
    for (NSDictionary *r in recs) { assert([r[@"seq"] longLongValue] > prev.longLongValue); prev = r[@"seq"]; }
    assert([all.firstObject[@"type"] isEqualToString:@"header"]);                                              // every file starts with a header
    assert([all.lastObject[@"type"] isEqualToString:@"footer"]);
    for (NSDictionary *r in recs) {
        assert([r[@"dir"] isEqualToString:@"n2d.message"] && [r[@"channel"] isEqualToString:@"com.rayneo/sdk/rayneonet"]);
        assert([r[@"codec"] isEqualToString:@"envelope"] && [r[@"thread"] length] && [r[@"mono"] doubleValue] > 0);
        assert([r[@"wall"] hasSuffix:@"Z"] && [r[@"wall"] length] == 24);
    }
    for (NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil]) assert([n hasPrefix:@"wirelog-"] && [n hasSuffix:@".jsonl"]);
    NSDictionary *st = TIOWireLogStatus();
    assert(![st[@"active"] boolValue] && [st[@"records"] unsignedLongLongValue] == 400 && [st[@"files"] unsignedIntegerValue] == sizes.count);

    // A record bigger than the rotation size still gets written, alone, instead of looping on rotation.
    Fresh(dir = TempDir(), 1000, 100000);
    TIOWireLogStart();
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"blob": [NSMutableData dataWithLength:2000]}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"small": @1}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    assert(Records(dir).count == 2);

    // Ignored and opaque channels.
    Fresh(dir = TempDir(), 0, 0);
    TIOWireLogStart();
    TIOWireLogNativeToDart(@"flutter/platform", MethodCall(@"x", @{}));
    TIOWireLogNativeToDart(@"rayneo/account/login", MethodCall(@"signIn", @{@"user": @"a", @"password": @"b"}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", [NSData dataWithBytes:"\x80\x01\x02" length:3]);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *r = Records(dir);
    assert(r.count == 2);
    assert([r[0][@"opaque"] boolValue] && [r[0][@"bytes"] isEqual:@(MethodCall(@"signIn", @{@"user": @"a", @"password": @"b"}).length)] && !r[0][@"arguments"] && !r[0][@"data"]);
    assert([r[1][@"codec"] isEqualToString:@"raw"] && [r[1][@"data"] isEqual:(@{@"$hidden": @"bytes", @"len": @3})]);

    // Off means off: nothing is written while stopped, and a stopped recorder writes no file at all.
    Fresh(dir = TempDir(), 0, 0);
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"a": @1}));
    TIOWireLogDrainForTest();
    assert(![NSFileManager.defaultManager fileExistsAtPath:dir.path]);
}

// A recording that starts during a flash copy sees its file events before the copy takes them: none of them leaves a trace.
static void TestFlashCopySkipped(void) {
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    NSData *secret = [@"flash bytes that are personal, 0123456789" dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *(^event)(NSString *, NSString *) = ^(NSString *type, NSString *task) { return @{@"eventType": type, @"role": @"receiver", @"taskId": task, @"fileName": @"f.bin", @"chunkData": secret}; };
    NSString *channel = @"com.rayneo/sdk/rayneonet_event";
    for (NSString *task in @[@"74696f64756d703143178baf00000002", @"74696F64-756D-7031-4317-8BAF00000002"]) {
        NSData *message = Envelope(event(@"fileShareProgress", task)); TIOWireLogNativeToDart(channel, message);
        NSMutableData *odd = [message mutableCopy]; [odd appendBytes:"\xfe" length:1]; TIOWireLogNativeToDart(channel, odd);   // not decodable
        TIOWireLogNativeToDart(channel, Envelope(event(@"fileShareSuccess", task)));
    }
    TIOWireLogNativeToDart(channel, Envelope(event(@"fileShareProgress", @"0123456789abcdef0123456789abcdef")));   // stock's own file is recorded as before
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *recs = Records(dir); assert(recs.count == 1 && [recs[0][@"eventType"] isEqual:@"fileShareProgress"] && [recs[0][@"value"][@"chunkData"][@"len"] isEqual:@(secret.length)]);
}

// A screenshot of the glasses (GlassesShot.h) while a recording runs: none of the picture gets into the log in any form, and the log has the
// one line that says that it was taken, with its time and result.
static void TestScreenshot(void) {
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    NSMutableData *picture = [NSMutableData dataWithLength:59464]; arc4random_buf(picture.mutableBytes, picture.length);
    NSString *channel = @"com.rayneo/sdk/rayneonet_event", *name = @"tio-dump1.0000abcd.9f8e7d6c.99.0.e848.c0.u0.bin";
    for (NSString *task in @[@"74696f64756d70310000abcd9f8e7d6c", @"74696F64-756D-7031-0000-ABCD9F8E7D6C"]) {
        NSMutableDictionary *(^event)(NSString *) = ^(NSString *type) { return [@{@"eventType": type, @"role": @"receiver", @"taskId": task, @"fileName": name, @"device": @{@"id": @"glasses-1"}} mutableCopy]; };
        TIOWireLogNativeToDart(channel, Envelope(event(@"fileShareStart")));
        for (NSUInteger at = 0; at < picture.length; at += 40960) { NSMutableDictionary *e = event(@"fileShareProgress"); e[@"chunkData"] = [picture subdataWithRange:NSMakeRange(at, MIN(40960u, picture.length - at))]; TIOWireLogNativeToDart(channel, Envelope(e)); }
        NSMutableDictionary *done = event(@"fileShareSuccess"); done[@"filePath"] = @"/tmp/ShareFileRecevier/0123456789abcdef0123456789abcdef"; TIOWireLogNativeToDart(channel, Envelope(done));
    }
    TIOWireLogNativeNote(@"screenshot taken", @{@"result": @"ok", @"eye": @0, @"seconds": @1.8, @"tries": @2}); TIOWireLogNativeNote(@"screenshot failed", @{@"result": @"screenOff", @"eye": @1, @"seconds": @0.2, @"glassesResult": @19});
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *recs = Records(dir); assert(recs.count == 2);
    NSDictionary *ok = recs[0], *no = recs[1];
    assert([ok[@"dir"] isEqual:@"native.note"] && [ok[@"kind"] isEqual:@"screenshot taken"] && [ok[@"wall"] length] > 0 && [ok[@"fields"] isEqual:(@{@"result": @"ok", @"eye": @0, @"seconds": @1.8, @"tries": @2})]);
    assert([no[@"kind"] isEqual:@"screenshot failed"] && [no[@"fields"][@"result"] isEqual:@"screenOff"] && [no[@"fields"][@"glassesResult"] isEqual:@19]);
    NSMutableData *all = [NSMutableData new]; for (NSURL *u in TIOWireLogFiles()) [all appendData:[NSData dataWithContentsOfURL:u]]; assert(all.length);
    for (NSUInteger at = 0; at + 12 <= picture.length; at += 1021) {   // 12 bytes of it: as they are, in hex, in base64 (a multiple of 3 from a multiple of 3)
        NSData *piece = [picture subdataWithRange:NSMakeRange(at / 3 * 3, 12)]; NSMutableString *hex = [NSMutableString new]; for (NSUInteger i = 0; i < 12; i++) [hex appendFormat:@"%02x", ((const uint8_t *)piece.bytes)[i]];
        for (NSData *form in @[piece, [hex dataUsingEncoding:NSUTF8StringEncoding], [hex.uppercaseString dataUsingEncoding:NSUTF8StringEncoding], [piece base64EncodedDataWithOptions:0]]) assert([all rangeOfData:form options:0 range:NSMakeRange(0, all.length)].location == NSNotFound);
    }
}

// Stands in for the real test (DownloadOnlySafety.m; its own group covers it): here the origin follows the block's identity.
static id StockBlock;
NSString *TIOChannelCallOrigin(id reply) { return !reply ? @"unknown" : reply == StockBlock ? @"rayneo" : @"cuckoo"; }
// Each d2n record says whose call it is; a call without a reply block is recorded alone, as unknown, and stays without one.
static void TestOrigin(void) {
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendMessage"; call.arguments = @{@"businessId": @22};
    __block int hits = 0; id stock = [^(__unused id v) { hits++; } copy], ours = [^(__unused id v) { hits += 10; } copy];
    StockBlock = stock;
    id w = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, stock); TIOWireLogBridgeForwarded(w, call); ((void (^)(id))w)(@1);
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ours))(@2);
    assert(TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, nil) == nil);
    call.method = @"refreshToken"; assert(TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, nil) == nil); // name only, as with a reply block
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"x"}));
    // A handler on another channel: the reply block Flutter passes, then none.
    void (^reply)(NSData *) = [^(__unused NSData *d) { hits += 100; } copy]; StockBlock = reply;
    void (^h)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"rayneo_venus_sdk_plugin/asr", ^(__unused NSData *m, void (^r)(NSData *)) { if (r) r(nil); });
    h(MethodCall(@"startAsr", @{}), reply); h(MethodCall(@"startAsr", @{}), nil);
    StockBlock = nil; TIOWireLogStop(); TIOWireLogDrainForTest();
    assert(hits == 111);
    NSMutableArray *got = [NSMutableArray new];
    for (NSDictionary *r in Records(dir)) [got addObject:[NSString stringWithFormat:@"%@ %@", r[@"dir"], r[@"origin"] ?: @"-"]];
    assert([got isEqual:(@[@"d2n.call rayneo", @"d2n.forwarded rayneo", @"d2n.result rayneo", @"d2n.call cuckoo", @"d2n.result cuckoo", @"d2n.call unknown", @"d2n.call unknown",
                           @"n2d.message -", @"d2n.result rayneo", @"d2n.call rayneo", @"d2n.call unknown"])]);
    NSDictionary *token = Records(dir)[6]; assert([token[@"opaque"] isEqual:@YES] && !token[@"arguments"]);
}

static void TestPassivity(void) {
    NSURL *dir = nil;
    __block int hits = 0; __block id seen = nil;
    id result = ^(id value) { hits++; seen = value; };
    FlutterMethodCall *call = [FlutterMethodCall new];
    NSDictionary *value = @{@"success": @YES, @"data": [NSData dataWithBytes:"\xaa" length:1]}, *hidden = @{@"$hidden": @"bytes", @"len": @1};
    // A device frame, a frame with text, and a call of the assistant: written in three ways, passed on in one.
    for (NSArray *row in @[@[@"rayneonet_sendMessage", @11], @[@"rayneonet_sendMessage", @22], @[@"voice_assistant_set_runtime_config", NSNull.null]]) {
        BOOL device = [row[1] isEqual:@11];
        Fresh(dir = TempDir(), 0, 0);
        hits = 0; seen = nil;
        NSDictionary *arguments = @{@"businessId": row[1], @"payload": [NSData dataWithBytes:"\x01" length:1], @"token": @"zzz"};
        call.method = row[0]; call.arguments = arguments;

        // Inactive: the very same block comes back, so nothing can have changed.
        assert(TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, result) == result);
        assert(TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, nil) == nil);

        TIOWireLogStart();
        id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, result);
        assert(wrapped != result && hits == 0);                    // recording the call must not run the result
        assert(call.arguments == arguments);                       // the plugin still gets the original arguments
        ((void (^)(id))wrapped)(value);
        assert(hits == 1 && seen == value);                        // exactly once, with the original object
        ((void (^)(id))wrapped)(@"again");
        assert(hits == 2 && [seen isEqual:@"again"]);              // later calls are forwarded too, never swallowed
        TIOWireLogStop(); TIOWireLogDrainForTest();
        NSArray *recs = Records(dir);
        assert(recs.count == 2);                                   // one call, one result (the repeat is not recorded twice)
        assert([recs[0][@"dir"] isEqualToString:@"d2n.call"] && [recs[0][@"method"] isEqualToString:row[0]]);
        assert([recs[0][@"arguments"][@"token"] isEqualToString:@"<redacted len=3>"]);
        assert([recs[1][@"dir"] isEqualToString:@"d2n.result"] && [recs[1][@"callSeq"] isEqual:recs[0][@"seq"]] && [recs[1][@"latencyMs"] doubleValue] >= 0);
        assert([recs[1][@"value"][@"success"] boolValue]);
        if (device) assert([recs[0][@"arguments"][@"payload"][@"$hex"] isEqualToString:@"01"] && [recs[1][@"value"][@"data"][@"$hex"] isEqualToString:@"aa"]);
        else assert([recs[0][@"arguments"][@"payload"] isEqual:hidden] && [recs[1][@"value"][@"data"] isEqual:hidden]);
    }
    call.method = @"rayneonet_sendMessage"; call.arguments = @{@"businessId": @9, @"payload": [NSData dataWithBytes:"\x01" length:1]};
    NSArray *recs = nil;

    // An exception inside the observer (injected fault) does not reach the caller; the recorder switches itself off.
    Fresh(dir = TempDir(), 0, 0);
    hits = 0; TIOWireLogStart();
    TIOWireLogInjectFaultForTest();
    id out = nil;
    @try { out = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, result); } @catch (__unused id e) { assert(!"observer exception reached the caller"); }
    assert(out == result);                                     // the caller still holds its own, unwrapped block
    ((void (^)(id))out)(@1);
    assert(hits == 1 && !TIOWireLogActive() && [TIOWireLogStatus()[@"disabledReason"] length] > 0);
    TIOWireLogDrainForTest();

    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"a": @1})); // inactive: a no-op, not a crash
    TIOWireLogDrainForTest();

    // An argument that is not a plain Foundation object (here one whose description throws) is recorded by its
    // class name only and never messaged; the caller is untouched and the recorder stays on.
    Fresh(dir = TempDir(), 0, 0);
    hits = 0; TIOWireLogStart();
    call.arguments = @{@"x": [Poison new]};
    @try { out = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, result); } @catch (__unused id e) { assert(!"observer exception reached the caller"); }
    ((void (^)(id))out)([Poison new]);
    assert(hits == 1);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    recs = Records(dir);
    assert(recs.count == 2 && [TIOWireLogStatus()[@"disabledReason"] length] == 0);
    assert([recs[0][@"arguments"][@"x"][@"$class"] isEqualToString:@"Poison"] && [recs[0][@"arguments"][@"x"][@"$unread"] boolValue]);
    assert([recs[1][@"value"][@"$class"] isEqualToString:@"Poison"]);
    // Reached directly (the JSON helper), a throwing description is kept as the class name, not a thrown exception.
    NSDictionary *poison = TIOWireLogJSON([Poison new]);
    assert([poison[@"$class"] isEqualToString:@"Poison"] && [poison[@"$desc"] isEqualToString:@"<description unavailable>"]);

    // Generic handler wrapper: same handler call count, same message object, same reply object and value.
    Fresh(dir = TempDir(), 0, 0);
    TIOWireLogStart();
    NSData *message = MethodCall(@"startAsr", @{@"lang": @"en"});
    NSData *response = Envelope(@{@"ok": @YES});
    __block int handlerCalls = 0, replyCalls = 0; __block NSData *gotMessage = nil, *gotReply = nil;
    void (^handler)(NSData *, void (^)(NSData *)) = ^(NSData *m, void (^reply)(NSData *)) { handlerCalls++; gotMessage = m; reply(response); };
    void (^wrappedHandler)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"rayneo_venus_sdk_plugin/asr", handler);
    assert((id)wrappedHandler != (id)handler);
    wrappedHandler(message, ^(NSData *r) { replyCalls++; gotReply = r; });
    assert(handlerCalls == 1 && replyCalls == 1 && gotMessage == message && gotReply == response);
    assert(TIOWireLogWrapHandler(@"flutter/platform", handler) == (id)handler);               // other channels are not touched at all
    assert([TIOWireLogStatus()[@"wrappedChannels"] containsObject:@"rayneo_venus_sdk_plugin/asr"]);
    // A handler that is also the bridge: the bridge claim suppresses the generic record (no duplicates).
    void (^bridgeHandler)(NSData *, void (^)(NSData *)) = ^(NSData *m, void (^reply)(NSData *)) {
        NSString *ch = TIOWireLogClaimBridgeCall();
        assert([ch isEqualToString:@"com.rayneo/sdk"]);
        id res = TIOWireLogWrapBridgeResult(ch, call, ^(id v) { reply(response); });
        ((void (^)(id))res)(@{@"success": @YES});
    };
    call.arguments = @{@"businessId": @1};
    ((void (^)(NSData *, void (^)(NSData *)))TIOWireLogWrapHandler(@"com.rayneo/sdk", bridgeHandler))(message, ^(NSData *r) {});
    // A handler with no reply, and an opaque channel.
    ((void (^)(NSData *, void (^)(NSData *)))TIOWireLogWrapHandler(@"rayneo_venus_sdk_plugin/always_on", ^(NSData *m, void (^reply)(NSData *)) { assert(reply == nil); }))(message, nil);
    ((void (^)(NSData *, void (^)(NSData *)))TIOWireLogWrapHandler(@"rayneo/account", ^(NSData *m, void (^reply)(NSData *)) { reply(m); }))(message, ^(NSData *r) {});
    TIOWireLogStop(); TIOWireLogDrainForTest();
    recs = Records(dir);
    NSMutableArray *dirs = [NSMutableArray new]; for (NSDictionary *x in recs) [dirs addObject:[NSString stringWithFormat:@"%@@%@", x[@"dir"], x[@"channel"]]];
    NSArray *want = @[@"d2n.call@rayneo_venus_sdk_plugin/asr", @"d2n.result@rayneo_venus_sdk_plugin/asr",
                      @"d2n.call@com.rayneo/sdk", @"d2n.result@com.rayneo/sdk",
                      @"d2n.call@rayneo_venus_sdk_plugin/always_on", @"d2n.call@rayneo/account", @"d2n.result@rayneo/account"];
    NSArray *sorted = [recs sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"seq"] compare:b[@"seq"]]; }];
    NSMutableArray *got = [NSMutableArray new]; for (NSDictionary *x in sorted) [got addObject:[NSString stringWithFormat:@"%@@%@", x[@"dir"], x[@"channel"]]];
    assert([[got sortedArrayUsingSelector:@selector(compare:)] isEqual:[want sortedArrayUsingSelector:@selector(compare:)]]);
    for (NSDictionary *x in recs) {
        if ([x[@"channel"] isEqual:@"rayneo_venus_sdk_plugin/asr"] && [x[@"dir"] isEqual:@"d2n.call"]) assert([x[@"method"] isEqualToString:@"startAsr"] && [x[@"arguments"][@"lang"] isEqualToString:@"en"]);
        if ([x[@"channel"] isEqual:@"rayneo_venus_sdk_plugin/asr"] && [x[@"dir"] isEqual:@"d2n.result"]) assert([x[@"codec"] isEqualToString:@"envelope"] && [x[@"value"][@"ok"] boolValue]);
        if ([x[@"channel"] isEqual:@"rayneo/account"]) assert(!x[@"data"] && !x[@"arguments"] && [x[@"opaque"] boolValue]);
    }
}


static void TestSizeOnly(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    // Bridge: a token method records its name and nothing else, on the call and on the result.
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"refreshToken"; call.arguments = @{@"refreshToken": @"zzzzzzzzzzzz", @"uid": @7};
    __block int hits = 0;
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(id v) { hits++; });
    ((void (^)(id))wrapped)(@{@"accessToken": @"aaaaaaaaaaaa", @"expires": @3600});
    assert(hits == 1);
    // Generic handler: the method name is read from the bytes, the arguments and the reply stay out of the log.
    NSData *msg = MethodCall(@"loginWithPassword", @{@"user": @"someone", @"pw": @"hunter2hunter2"});
    NSData *rep = Envelope(@{@"session": @"0123456789abcdef0123456789abcdef"});
    void (^h)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"rayneo_venus_sdk_plugin/user_center", ^(NSData *m, void (^reply)(NSData *)) { reply(rep); });
    h(msg, ^(NSData *r) { hits++; });
    assert(hits == 2);
    // A channel that is size-only as a whole.
    ((void (^)(NSData *, void (^)(NSData *)))TIOWireLogWrapHandler(@"com.rayneo.venus/push", ^(NSData *m, void (^reply)(NSData *)) { reply(rep); }))(MethodCall(@"register", @"bare-device-token-0123456789"), ^(NSData *r) {});
    // Native to Dart: a method call whose name says token.
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", MethodCall(@"onTokenRefreshed", @{@"value": @"tttttttttttt"}));
    TIOWireLogNativeToDart(@"com.rayneo.venus/push", MethodCall(@"onPush", @"bare-device-token-0123456789"));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSString *all = @"";
    for (NSURL *u in TIOWireLogFiles()) all = [all stringByAppendingString:[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]];
    for (NSString *secret in @[@"zzzzzzzzzzzz", @"aaaaaaaaaaaa", @"someone", @"hunter2", @"0123456789abcdef", @"bare-device-token", @"tttttttttttt"])
        assert([all rangeOfString:secret].location == NSNotFound);
    NSArray *recs = Records(dir);
    assert(recs.count == 8);
    NSInteger opaque = 0;
    for (NSDictionary *r in recs) { if ([r[@"opaque"] boolValue]) opaque++; assert(!r[@"arguments"] && !r[@"value"] && !r[@"data"]); }
    assert(opaque == 8);
    assert([recs[0][@"method"] isEqualToString:@"refreshToken"] && [recs[1][@"latencyMs"] doubleValue] >= 0);
    NSDictionary *login = nil; for (NSDictionary *r in recs) if ([r[@"method"] isEqual:@"loginWithPassword"] && [r[@"dir"] isEqual:@"d2n.call"]) login = r;
    assert(login && [login[@"bytes"] isEqual:@(msg.length)]);

    // Wrapping is idempotent (the two- and three-argument setters may call each other).
    id once = TIOWireLogWrapHandler(@"rayneo_venus_sdk_plugin/asr", ^(NSData *m, void (^reply)(NSData *)) {});
    assert(TIOWireLogWrapHandler(@"rayneo_venus_sdk_plugin/asr", once) == once);
    assert(TIOWireLogWrapHandler(@"rayneo_venus_sdk_plugin/asr", nil) == nil);
}

static void TestNaming(void) {
    // Tiny files and a tight cap force many rotations inside the same millisecond. Names must keep increasing, the
    // cap must delete the oldest file, and the newest record must always survive.
    NSURL *dir = TempDir();
    Fresh(dir, 420, 1300);
    TIOWireLogStart();
    const int n = 300;
    for (int i = 0; i < n; i++) TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"i": @(i), @"pad": @"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSString *> *names = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil] sortedArrayUsingSelector:@selector(compare:)];
    assert(names.count >= 2);
    long long lastFirstSeq = 0; unsigned long long total = 0;
    for (NSString *name in names) {
        NSData *d = [NSData dataWithContentsOfFile:[dir.path stringByAppendingPathComponent:name]];
        total += d.length;
        NSArray *lines = [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] componentsSeparatedByString:@"\n"];
        long long first = 0;
        for (NSString *line in lines) {
            if (!line.length) continue;
            NSDictionary *r = [NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if (r[@"seq"]) { first = [r[@"seq"] longLongValue]; break; }
        }
        assert(first > lastFirstSeq);   // name order is creation order
        lastFirstSeq = first;
    }
    assert(total <= 1300);
    NSArray *recs = Records(dir);
    assert([recs.lastObject[@"value"][@"i"] isEqual:@(n - 1)]);   // the newest record is in the newest file, never deleted by the cap
    // A second session in the same directory sorts after everything already there.
    NSString *newest = names.lastObject;
    Fresh(dir, 420, 1300);
    TIOWireLogStart();
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"again": @1}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *after = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil] sortedArrayUsingSelector:@selector(compare:)];
    assert([after.lastObject compare:newest] == NSOrderedDescending);
}

// A log file that cannot grow (here a file size limit; on the phone a full storage) ends the recording with its reason, instead
// of going on with the records lost. What was written before stays, and a later start records again.
static void TestWriteFails(void) {
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"i": @1})); TIOWireLogDrainForTest();
    assert(TIOWireLogActive() && Records(dir).count == 1);
    struct rlimit was, full; assert(getrlimit(RLIMIT_FSIZE, &was) == 0);
    full = was; full.rlim_cur = [TIOWireLogStatus()[@"totalBytes"] unsignedLongLongValue];
    void (*handler)(int) = signal(SIGXFSZ, SIG_IGN);
    assert(setrlimit(RLIMIT_FSIZE, &full) == 0);
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"i": @2})); TIOWireLogDrainForTest();
    BOOL active = TIOWireLogActive(); NSDictionary *st = TIOWireLogStatus();
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"i": @3})); TIOWireLogDrainForTest();   // the closing line fails too
    NSDictionary *after = TIOWireLogStatus();
    assert(setrlimit(RLIMIT_FSIZE, &was) == 0); signal(SIGXFSZ, handler);
    assert(!active && [st[@"disabledReason"] isEqual:@"cannot write the log file"]);
    assert(![after[@"active"] boolValue] && [after[@"records"] isEqual:st[@"records"]] && [after[@"file"] length] == 0);
    assert(Records(dir).count == 1);
    assert(TIOWireLogStart() && [TIOWireLogStatus()[@"disabledReason"] length] == 0);
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"i": @4})); TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *recs = Records(dir);
    assert(recs.count == 2 && [recs.lastObject[@"value"][@"i"] isEqual:@4] && [TIOWireLogStatus()[@"disabledReason"] length] == 0);
}

static void TestBacklogBound(void) {
    // The estimate covers call arguments and results too: a 3 MB argument is counted (about 9 MB) and dropped, not queued.
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendMessage";
    call.arguments = @{@"blob": [@"" stringByPaddingToLength:3u << 20 withString:@"ab" startingAtIndex:0]};
    __block int hits = 0;
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(id v) { hits++; });
    ((void (^)(id))wrapped)(@1);
    assert(hits == 1);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSDictionary *st = TIOWireLogStatus();
    assert([st[@"dropped"] unsignedLongLongValue] == 1);          // the call record
    assert([st[@"records"] unsignedLongLongValue] == 1);          // the small result record
}

// Arguments and results that are not plain Foundation objects are recorded by class name and never messaged.
static void TestUnreadObjects(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    ProxyMessages = 0; SubclassReads = 0;
    CountingDictionary *sub = [[CountingDictionary alloc] initWithInner:@{@"path": @"/x", @"taskId": @"y"}];
    id proxy = [CountingProxy make];
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendFile";
    call.arguments = @{@"nested": sub, @"proxy": proxy, @"plain": @"ok", @"list": @[proxy, @1]};
    __block int hits = 0;
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) { hits++; });
    ((void (^)(id))wrapped)(proxy);
    // A whole-argument subclass and a call that is neither a dictionary nor FlutterMethodCall are not read either.
    FlutterMethodCall *call2 = [FlutterMethodCall new]; call2.method = @"rayneonet_sendFile"; call2.arguments = sub;
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call2, ^(__unused id v) { hits++; }))(sub);
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", proxy, ^(__unused id v) { hits++; }))(@YES);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    assert(hits == 3 && ProxyMessages == 0 && SubclassReads == 0);
    NSArray *r = Records(dir);
    assert(r.count == 6);
    assert([r[0][@"arguments"][@"plain"] isEqualToString:@"ok"] && [r[0][@"arguments"][@"nested"][@"$class"] isEqualToString:@"CountingDictionary"]);
    assert([r[0][@"arguments"][@"proxy"][@"$class"] isEqualToString:@"CountingProxy"] && [r[0][@"arguments"][@"list"][0][@"$unread"] boolValue]);
    assert([r[1][@"value"][@"$class"] isEqualToString:@"CountingProxy"]);
    assert([r[2][@"arguments"][@"$class"] isEqualToString:@"CountingDictionary"] && [r[3][@"value"][@"$class"] isEqualToString:@"CountingDictionary"]);
    assert([r[4][@"method"] isEqualToString:@"?"] && !r[4][@"arguments"]);
}

// The guard forwards an allowed teleprompter send as a new call built from the checked snapshot. The recorder keeps the
// original d2n.call and adds the call the plugin received as d2n.forwarded with the same callSeq.
static void TestForwarded(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendFile";
    call.arguments = [@{@"path": @"/a", @"taskId": @"t"} mutableCopy];
    __block int hits = 0;
    id stock = ^(__unused id v) { hits++; };
    TIOWireLogBridgeForwarded(stock, call); // inactive: nothing
    TIOWireLogStart();
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, stock);
    FlutterMethodCall *checked = [FlutterMethodCall new]; checked.method = @"rayneonet_sendFile"; checked.arguments = @{@"path": @"/a", @"taskId": @"t", @"name": @"n"};
    TIOWireLogBridgeForwarded(wrapped, checked);
    TIOWireLogBridgeForwarded(stock, checked);   // not a recorder wrapper: ignored
    TIOWireLogBridgeForwarded(nil, checked);
    ((void (^)(id))wrapped)(@{@"success": @YES});
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *r = Records(dir);
    assert(hits == 1 && r.count == 3);
    assert([r[0][@"dir"] isEqualToString:@"d2n.call"] && !r[0][@"arguments"][@"name"]);
    assert([r[1][@"dir"] isEqualToString:@"d2n.forwarded"] && [r[1][@"callSeq"] isEqual:r[0][@"seq"]] && [r[1][@"arguments"][@"name"] isEqualToString:@"n"]);
    assert([r[2][@"dir"] isEqualToString:@"d2n.result"] && [r[2][@"callSeq"] isEqual:r[0][@"seq"]]);
}

// 1.0.11 (RayneoNet 1.4.0) builds new send_success / send_error / received shapes and assembles streams. The
// recorder assumes no shape: unknown values, unknown event types and undecodable bytes are recorded, the last ones as their length.
@interface RayneoSendResult : NSObject
@end
@implementation RayneoSendResult
@end
static void TestNewerShapes(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendMessage";
    call.arguments = @{@"businessId": @300, @"deviceId": @"fixture-peer", @"payload": [NSData dataWithBytes:"\x01\x02" length:2], @"streamId": @7, @"chunk": @[@0, @3]};
    __block int hits = 0;
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) { hits++; });
    ((void (^)(id))wrapped)(@{@"type": @"send_success", @"result": [RayneoSendResult new], @"lost": @[]});
    ((void (^)(id))wrapped)(@{@"type": @"send_error", @"code": @-3}); // a second answer is forwarded, recorded once
    // Events: a new event type, a pigeon value (custom type 0x80) inside an envelope, a cut envelope, and garbage.
    NSData *received = Envelope(@{@"eventType": @"received", @"message": @{@"businessId": @267, @"seq": @1, @"payload": [NSData dataWithBytes:"\xff" length:1]}});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet_event", received);
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet_event", [NSData dataWithBytes:"\x00\x0d\x01\x07\x01k\x80\x00" length:8]);
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet_event", [received subdataWithRange:NSMakeRange(0, received.length - 3)]);
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet_event", [NSData dataWithBytes:"\xfe\xfe\xfe" length:3]);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *r = Records(dir);
    assert(hits == 2 && r.count == 6 && [TIOWireLogStatus()[@"disabledReason"] length] == 0);
    assert([r[0][@"arguments"][@"businessId"] isEqual:@300] && [r[0][@"arguments"][@"chunk"] isEqual:(@{@"$hidden": @"numbers", @"len": @2})]);   // an unknown business number: hidden like a text
    assert([r[1][@"value"][@"type"] isEqualToString:@"send_success"] && [r[1][@"value"][@"result"][@"$class"] isEqualToString:@"RayneoSendResult"]);
    assert([r[2][@"eventType"] isEqualToString:@"received"] && [r[2][@"value"][@"message"][@"payload"][@"$hex"] isEqualToString:@"ff"]);
    for (NSUInteger i = 3; i < 6; i++) assert([r[i][@"codec"] isEqualToString:@"raw"] && [r[i][@"data"] isEqual:(@{@"$hidden": @"bytes", @"len": r[i][@"len"]})]);
}

// Snap copies containers element by element and reads keys only after checking their class.
static void TestSnapContainers(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    CountingKey *k1 = [CountingKey new], *k2 = [CountingKey new];
    NSDictionary *byKey = @{k1: @"a", @"plain": @"b", @5: @"five"};
    NSSet *set = [NSSet setWithObjects:k2, @"s", nil];
    NSOrderedSet *ordered = [NSOrderedSet orderedSetWithArray:@[@"o1", @"o2"]];
    NSMutableString *mutableString = [@"before" mutableCopy];
    KeyMessages = 0;
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_x";
    call.arguments = @{@"map": byKey, @"set": set, @"ordered": ordered, @"url": [NSURL URLWithString:@"https://example.invalid/"], @"s": mutableString, @"n": @1, @"date": [NSDate dateWithTimeIntervalSince1970:5]};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) {}))(nil);
    [mutableString setString:@"after"]; // the snapshot was taken before this
    TIOWireLogStop(); TIOWireLogDrainForTest();
    assert(KeyMessages == 0);
    NSDictionary *a = Records(dir)[0][@"arguments"];
    assert([a[@"map"][@"plain"] isEqualToString:@"b"] && [a[@"map"][@"5"] isEqualToString:@"five"]);
    BOOL keyMarked = NO; for (NSString *k in a[@"map"]) if ([k hasPrefix:@"$key:CountingKey#"]) keyMarked = YES;
    assert(keyMarked && [a[@"map"] count] == 3);
    assert([a[@"set"] isKindOfClass:NSArray.class] && [a[@"set"] count] == 2 && [a[@"set"] containsObject:@"s"]);
    assert([a[@"ordered"] isEqual:(@[@"o1", @"o2"])]);
    assert([a[@"url"][@"$class"] length] > 0 && [a[@"url"][@"$unread"] boolValue]);
    assert([a[@"s"] isEqualToString:@"before"] && [a[@"n"] isEqual:@1] && [a[@"date"][@"$date"] isEqual:@5]);
}

// Privacy: identifiers in d2n.call and d2n.forwarded, bytes as length + SHA-256 + head, folder out of backups.
static void TestPrivacy(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    NSString *path = @"/var/mobile/Containers/Data/Application/0A1B2C3D-4E5F-6789-ABCD-EF0123456789/Documents/user_98765/teleprompter/11111111-2222-3333-4444-555555555555";
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendFile";
    call.arguments = @{@"filePath": path, @"deviceId": @"AA:BB:CC:DD:EE:FF", @"blob": [NSMutableData dataWithLength:40]};
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) {});
    FlutterMethodCall *checked = [FlutterMethodCall new]; checked.method = @"rayneonet_sendFile"; checked.arguments = @{@"filePath": path, @"taskId": @"11111111-2222-3333-4444-555555555555"};
    TIOWireLogBridgeForwarded(wrapped, checked);
    ((void (^)(id))wrapped)(@{@"path": path});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"x", @"file": @"Documents/user_5/a", @"userId": @"12345678"}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *r = Records(dir);
    assert(r.count == 4);
    NSString *masked = @"/var/mobile/Containers/Data/Application/<uuid>/Documents/user_<n>/teleprompter/11111111-2222-3333-4444-555555555555";
    assert([r[0][@"arguments"][@"filePath"] isEqualToString:masked] && [r[0][@"arguments"][@"deviceId"] isEqualToString:@"<redacted len=17>"]);
    assert([r[0][@"arguments"][@"blob"][@"$hex"] length] == 64 && [r[0][@"arguments"][@"blob"][@"truncated"] boolValue] && [r[0][@"arguments"][@"blob"][@"sha256"] length] == 64);
    assert([r[1][@"dir"] isEqualToString:@"d2n.forwarded"] && [r[1][@"arguments"][@"filePath"] isEqualToString:masked]);
    assert([r[2][@"value"][@"path"] isEqualToString:masked]);
    assert([r[3][@"value"][@"file"] isEqualToString:@"Documents/user_<n>/a"] && [r[3][@"value"][@"userId"] isEqualToString:@"<redacted len=8>"]);
    // Nothing in the files mentions the raw identifiers.
    for (NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil]) {
        NSString *text = [NSString stringWithContentsOfFile:[dir.path stringByAppendingPathComponent:n] encoding:NSUTF8StringEncoding error:nil];
        assert([text rangeOfString:@"98765"].location == NSNotFound && [text rangeOfString:@"0A1B2C3D"].location == NSNotFound && [text rangeOfString:@"AA:BB"].location == NSNotFound);
    }
    // The folder is excluded from iCloud and computer backups (a fresh URL, so no cached value is read).
    NSNumber *excluded = nil;
    assert([[NSURL fileURLWithPath:dir.path isDirectory:YES] getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil] && excluded.boolValue);
}

// ---- text traffic: what people say, read and receive is written as its length. Every text here is made up. ----
static NSString *Len(NSUInteger n) { return [NSString stringWithFormat:@"<redacted len=%lu>", (unsigned long)n]; }
static NSString *FileText(void) {
    NSString *all = @"";
    for (NSURL *u in TIOWireLogFiles()) all = [all stringByAppendingString:[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]];
    return all;
}
// The record without the fields that differ from run to run, and without the origin (TestOrigin).
static NSDictionary *Steady(NSDictionary *r) { NSMutableDictionary *m = [r mutableCopy]; [m removeObjectsForKeys:@[@"seq", @"mono", @"wall", @"thread", @"len", @"callSeq", @"latencyMs", @"origin"]]; return m; }
// What the records say, without the clock, whose digits can be any number.
static NSString *Bodies(NSArray<NSDictionary *> *records) { NSMutableArray *a = [NSMutableArray new]; for (NSDictionary *r in records) [a addObject:[Steady(r) description]]; return [a componentsJoinedByString:@"\n"]; }
static int Differs(NSString *what, id got, id want) {
    if ([got isEqual:want]) return 0;
    fprintf(stderr, "%s:\n  got  %s\n  want %s\n", what.UTF8String, [[got description] UTF8String], [[want description] UTF8String]);
    return 1;
}
// Every channel of the app (1.0.21 and 1.0.37) that the recorder takes, and the methods of the shared
// channels, each with its decision. A new name of a later app belongs in one of these lists.
static void TestTextNames(void) {
    NSArray<NSString *> *texts = @[@"com.rayneo/sdk/vad_status", @"rayneo_native_common/logging", @"rayneo_native_map_plugin/agent_frames", @"rayneo_native_plugin", @"rayneo_native_plugin/calendar_changes",
        @"rayneo_native_plugin/calendar_log", @"rayneo_native_plugin/file_processing_progress", @"rayneo_native_plugin/incoming_call_hint", @"rayneo_native_plugin/phone_state", @"rayneo_translation_plugin",
        @"rayneo_translation_plugin/download_progress", @"rayneo_translation_plugin/offline_tts_playback", @"rayneo_translation_plugin/phone_capture_audio", @"rayneo_translation_plugin/tracking_events",
        @"rayneo_venus_sdk_plugin/always_on", @"rayneo_venus_sdk_plugin/always_on_events", @"rayneo_venus_sdk_plugin/ask_ai", @"rayneo_venus_sdk_plugin/ask_ai_asr", @"rayneo_venus_sdk_plugin/ask_ai_asr_events",
        @"rayneo_venus_sdk_plugin/ask_ai_events", @"rayneo_venus_sdk_plugin/asr", @"rayneo_venus_sdk_plugin/asr_events", @"rayneo_venus_sdk_plugin/live_rewind", @"rayneo_venus_sdk_plugin/live_rewind_events",
        @"rayneo_venus_sdk_plugin/voice_assistant_events", @"venus/phone_state", @"rayneo_fuzzy_sdk", @"rayneo_translation_plugin/test_resource_events", @"rayneo_translation_plugin/test_translation_events",
        // Places and the position, the taxi link, activity, and the title of the teleprompter script. The views' names end in a number.
        @"rayneo_native_map_plugin", @"rayneo_native_map_plugin/navigation_pb", @"rayneo_native_map_plugin/navigation_reroute", @"rayneo_native_map_view_0", @"rayneo_native_map_view_12", @"venus/volume_key", @"venus/volume_key_events",
        @"dev.flutter.pigeon.rayneo_activity_recognition_plugin.LocationWakeHostApiV2.start", @"dev.flutter.pigeon.rayneo_activity_recognition_plugin.ActivityRecognitionFlutterApiV2.onActivityEvent",
        @"dev.flutter.pigeon.rayneo_amap_link_plugin.AmapLinkFlutterApi.onBusinessMessage", @"dev.flutter.pigeon.rayneo_native_map_plugin.LocationFlutterApi.onLocationWithSession",
        @"dev.flutter.pigeon.rayneo_native_map_plugin.LocationHostApi.getCurrentLocation", @"dev.flutter.pigeon.rayneo_native_map_plugin.LocationHostApi.getCachedLocation"];
    NSArray<NSString *> *plain = @[@"com.rayneo/sdk", @"com.rayneo/sdk/rayneonet",
        @"rayneo_native_plugin/keepalive_diagnostics", @"rayneo_native_plugin/process_memory", @"rayneo_resource_manager", @"rayneo_venus_sdk_plugin", @"rayneo_venus_sdk_plugin/background_location",
        @"rayneo_venus_sdk_plugin/background_location_events", @"venus/app_launcher/v1", @"venus/app_package_metadata/v1", @"venus/background_runtime", @"venus/bugly_config", @"venus/phone_network",
        @"venus/volcengine_ab/v1", @"dev.flutter.pigeon.rayneo_resource_manager.ResourceManagerFlutterApi.onDownloadProgress", @"dev.flutter.pigeon.rayneo_venus_sdk_plugin.LocationForegroundHostApi.setLocationForegroundState"];
    NSArray<NSString *> *sizeOnly = @[@"com.rayneo.sdk/cloudsync/stream", @"com.rayneo.venus/push", @"com.rayneo.venus/push/msg", @"com.rayneo.venus/push/native_analytics", @"com.rayneo.venus/push/notification_opened",
        @"rayneo_cloud_sync_plugin", @"rayneo_native_plugin/analytics_delivery", @"rayneo_native_plugin/health_dashboard", @"rayneo_native_plugin/health_dashboard_events", @"rayneo_platform_integrity/evidence", @"venus/arms_rum", @"venus/firebase_analytics", @"venus/umeng_analytics"];
    // Methods of com.rayneo/sdk and rayneo_venus_sdk_plugin, which carry both kinds.
    NSArray<NSString *> *textMethods = @[@"appendPluginLogs", @"flushPendingPluginLogs", @"startTranslate", @"restartTranslate", @"stopTranslate", @"initTmkTranslationEngineIfNeeded", @"setCaptionProtocolSid",
        @"setCaptionAudioOrigin", @"updateCaptionPresentationPolicy", @"completeCaptionPresentationSync", @"setupOnlineTTS", @"startOnlineTTS", @"stopOnlineTTS", @"destroyOnlineTTS", @"syncForegroundNotificationContext",
        @"voice_assistant_set_server_headers", @"voice_assistant_set_runtime_config", @"voice_assistant_report_client_action_result", @"always_on_get_work_state", @"asr_start_teleprompter", @"onAsrResult",
        @"showNotification", @"memo_create", @"queryAgentPoi", @"resetAgentConversation", @"setAgentFavoriteLocations", @"startProactiveAi", @"stopProactiveAi"];
    NSArray<NSString *> *plainMethods = @[@"", @"rayneonet_sendMessage", @"rayneonet_sendFile", @"rayneonet_connect", @"rayneonet_setDeviceContext", @"rayneonet_getConnectedDevices", @"setTimbre", @"initAIRuntime",
        @"isAIRuntimeInitialized", @"airuntimeStartWorkflow", @"syncAiRuntimeDeviceContext", @"setLocationBackgroundPrearm", @"configureNativeLogRootPath",
        @"configureNativeLogLevel", @"stopAssistantIfSharedAudioMatches", @"hasResult"];
    int failures = 0;
    for (NSArray *row in @[@[texts, @(TIOWireLogChannelFull), @YES], @[plain, @(TIOWireLogChannelFull), @NO], @[sizeOnly, @(TIOWireLogChannelOpaque), NSNull.null]])
        for (NSString *c in row[0]) {
            failures += Differs([c stringByAppendingString:@", class"], @(TIOWireLogClassifyChannel(c)), row[1]);
            if (row[2] != NSNull.null) failures += Differs([c stringByAppendingString:@", text"], @(TIOWireLogIsText(c, nil)), row[2]);
        }
    for (NSString *c in @[@"com.rayneo/sdk", @"rayneo_venus_sdk_plugin"]) {
        for (NSString *m in textMethods) failures += Differs(m, @(TIOWireLogIsText(c, m)), @YES);
        for (NSString *m in plainMethods) failures += Differs(m, @(TIOWireLogIsText(c, m)), @NO);
    }
    if (failures) { fprintf(stderr, "names: %d faults\n", failures); abort(); }
}
static void TestTextTraffic(void) {
    NSString *said = @"turn on the light", *chinese = @"\u660e\u5929\u4e0b\u5348\u4e70\u725b\u5976", *events = @"rayneo_venus_sdk_plugin/voice_assistant_events";
    // Longer than the 262,144 characters up to which the older masking looks at a text.
    NSString *longText = [@"" stringByPaddingToLength:300000 withString:@"buy milk and eggs " startingAtIndex:0], *longJSON = [NSString stringWithFormat:@" {\"say\":\"%@\",\"n\":3}", longText];
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    NSMutableArray<NSArray *> *want = [NSMutableArray new];   // what, record without its clock fields
    void (^event)(NSString *, NSDictionary *, NSDictionary *) = ^(NSString *what, NSDictionary *value, NSDictionary *shown) {
        TIOWireLogNativeToDart(events, Envelope(value));
        NSMutableDictionary *r = [@{@"dir": @"n2d.message", @"channel": events, @"codec": @"envelope", @"value": shown} mutableCopy]; r[@"eventType"] = shown[@"eventType"];
        [want addObject:@[what, r]];
    };
    event(@"question, while speaking", @{@"eventType": @"asrResult", @"text": @"turn on", @"isFinish": @NO, @"sessionId": @"a1-b2"}, @{@"eventType": @"asrResult", @"text": Len(7), @"isFinish": @NO, @"sessionId": @"a1-b2"});
    event(@"question, at its end", @{@"eventType": @"asrResult", @"text": said, @"isFinish": @YES}, @{@"eventType": @"asrResult", @"text": Len(17), @"isFinish": @YES});
    event(@"question, Chinese", @{@"eventType": @"asrResult", @"text": chinese}, @{@"eventType": @"asrResult", @"text": Len(7)});
    event(@"question, two characters", @{@"eventType": @"asrResult", @"text": @"\u725b\u5976"}, @{@"eventType": @"asrResult", @"text": Len(2)});
    // A one-word answer looks like a code; a field nobody knows is hidden as well.
    event(@"answer", @{@"eventType": @"nlpResult", @"domain": @"chat", @"intent": @"chat", @"sub": @"workflow", @"answer": @"Yes", @"spoken": @"", @"query": said, @"brandNew": @"Paris", @"finished": @YES, @"round": @2, @"dialogId": @"d-9", @"errorCode": @-3},
          @{@"eventType": @"nlpResult", @"domain": @"chat", @"intent": @"chat", @"sub": @"workflow", @"answer": Len(3), @"spoken": Len(0), @"query": Len(17), @"brandNew": Len(5), @"finished": @YES, @"round": @2, @"dialogId": @"d-9", @"errorCode": @-3});
    event(@"names and values that only look like codes", @{@"status": said, @"moodState": @"tired", @"startTime": @"tomorrow", @"code": @"482913", @"taskId": @"1234567890", @"error_code": @"E_1003", @"$said": @"milk"},
          @{@"status": Len(17), @"moodState": Len(5), @"startTime": Len(8), @"code": Len(6), @"taskId": @"1234567890", @"error_code": @"E_1003", Len(5): Len(4)});
    // A to-do by voice: its text is JSON inside JSON, and no word in the parameters of a command is a code.
    event(@"to-do by voice", @{@"eventType": @"intent", @"commandName": @"create_task", @"commandParams": @{@"task": @"{\"content\":\"buy milk\",\"type\":\"shopping\",\"n\":2,\"more\":\"{\\\"note\\\":\\\"oat\\\"}\"}", @"hour": @7, @"daily": @YES, @"days": @[@2, @4]}},
          @{@"eventType": @"intent", @"commandName": @"create_task", @"commandParams": @{@"task": @"{\"content\":\"<redacted len=8>\",\"more\":\"{\\\"note\\\":\\\"<redacted len=3>\\\"}\",\"n\":\"<hidden number>\",\"type\":\"<redacted len=8>\"}",
                                                                                                           @"hour": @"<hidden number>", @"daily": @"<hidden number>", @"days": @{@"$hidden": @"numbers", @"len": @2}}});
    event(@"parameters under other names", @{@"slots": @{@"type": @"shopping", @"n": @2}, @"parameters": @{@"mode": @"milk"}, @"commandParam": @{@"type": @"shopping"}, @"toolArgs": @{@"state": @"tired"}},
          @{@"slots": @{@"type": Len(8), @"n": @"<hidden number>"}, @"parameters": @{@"mode": Len(4)}, @"commandParam": @{@"type": Len(8)}, @"toolArgs": @{@"state": Len(5)}});
    // The call of a tool by a model. The codec's own arguments are no such thing: the log line below keeps its fields.
    event(@"tool call", @{@"tool_calls": @[@{@"function": @{@"name": @"find_place", @"arguments": @"{\"mode\":\"milk\",\"n\":4}"}}], @"argument": @{@"type": @"milk"}},
          @{@"tool_calls": @[@{@"function": @{@"name": Len(10), @"arguments": @"{\"mode\":\"<redacted len=4>\",\"n\":\"<hidden number>\"}"}}], @"argument": @{@"type": Len(4)}});
    // A web address and a path are no codes, also under the name of one. A type with one slash and an id with a colon are.
    event(@"addresses and paths", @{@"source": @"https://paris.example/walk", @"reason": @"/Paris.txt", @"traceId": @"Documents/Paris/oat", @"audioSource": @"audio/pcm", @"callId": @"a:b-1"},
          @{@"source": Len(26), @"reason": Len(10), @"traceId": Len(19), @"audioSource": @"audio/pcm", @"callId": @"a:b-1"});
    // A known name speaks only for a value that stands right under it, and never for a number somebody was told.
    event(@"words behind a known name", @{@"type": @[@"buy", @"milk"], @"reason": @"[\"buy\",\"milk\"]", @"mode": @"\n[\"milk\"]", @"status": @"555-123-4567", @"code": @"7391", @"errorCode": @"404", @"state": @"v 2"},
          @{@"type": @[Len(3), Len(4)], @"reason": @"[\"<redacted len=3>\",\"<redacted len=4>\"]", @"mode": @"[\"<redacted len=4>\"]", @"status": Len(12), @"code": Len(4), @"errorCode": @"404", @"state": Len(3)});
    event(@"names that can hold somebody's words", @{@"field": @"Paris", @"tag": @"milk", @"name": @"Paris", @"result": @"milk", @"$class": @"milk", @"$typed": @"oat"},
          @{@"field": Len(5), @"tag": Len(4), @"name": Len(5), @"result": Len(4), Len(6): Len(4), [Len(6) stringByAppendingString:@"#2"]: Len(3)});
    // What a developer needs to follow a fault.
    event(@"connection report", @{@"eventType": @"connectionReport", @"name": @"ws_connect_success", @"data": @{@"name": @"Paris"}}, @{@"eventType": @"connectionReport", @"name": @"ws_connect_success", @"data": @{@"name": Len(5)}});
    NSDictionary *known = @{@"eventType": @"a6Send", @"event": @"translate", @"eventName": @"vad", @"messageType": @"asr", @"action": @"begin", @"toolName": @"web_search", @"stage": @"nlp", @"stateName": @"buffering", @"reason": @"link_loss",
                            @"endReason": @"idle", @"rawReason": @"exit", @"stopReason": @"manual", @"source": @"glasses", @"callId": @"c-1", @"traceId": @"ao_1", @"messageId": @"m-1", @"version": @"1.0.7.22", @"errorMessage": NSNull.null};
    event(@"names of events, stages and ids", known, known);
    NSString *swift = [NSString stringWithFormat:@"AsrResult(text: Optional(\"%@\"), isFinish: true)", chinese];
    event(@"Optional(...)", @{@"text": @"Optional(\"turn on the light\")", @"state": @"Optional(\"milk\")", @"result": swift}, @{@"text": Len(29), @"state": Len(16), @"result": Len(swift.length)});
    event(@"very long text", @{@"answer": longText, @"state": longText}, @{@"answer": Len(300000), @"state": Len(300000)});
    event(@"very long JSON", @{@"raw": longJSON}, @{@"raw": @"{\"n\":3,\"say\":\"<redacted len=300000>\"}"});
    event(@"cut JSON", @{@"raw": @"{\"answer\":\"buy milk"}, @{@"raw": Len(19)});
    event(@"lists, and texts as names", @{@"parts": @[@"buy", @[@"milk", @4], @{@"n": @4}], said: @YES, @"Paris": @1}, @{@"parts": @[Len(3), @[Len(4), @"<hidden number>"], @{@"n": @4}], Len(17): @YES, Len(5): @1});
    event(@"speech and text as bytes", @{@"audio": [said dataUsingEncoding:NSUTF8StringEncoding], @"utf8": @[@98, @117, @121, @33], @"short": @[@98, @117], @"cut": @[@[@98], @[NSNull.null, @117]]},
          @{@"audio": @{@"$hidden": @"bytes", @"len": @17}, @"utf8": @{@"$hidden": @"numbers", @"len": @4}, @"short": @{@"$hidden": @"numbers", @"len": @2}, @"cut": @[@{@"$hidden": @"numbers", @"len": @1}, @{@"$hidden": @"numbers", @"len": @2}]});
    event(@"credentials as before", @{@"accessToken": @"abc", @"deviceId": @"AA:BB"}, @{@"accessToken": Len(3), @"deviceId": Len(5)});
    // An error, a bare text and a message nobody can decode.
    NSMutableData *error = [NSMutableData new]; PutByte(error, 1); PutValue(error, @"asr_failed"); PutValue(error, @"did not understand: buy milk"); PutValue(error, @{@"heard": @"milk"});
    TIOWireLogNativeToDart(events, error);
    [want addObject:@[@"error", @{@"dir": @"n2d.message", @"channel": events, @"codec": @"errorEnvelope", @"code": @"asr_failed", @"message": Len(28), @"details": @{@"heard": Len(4)}}]];
    TIOWireLogNativeToDart(events, Envelope(@"milk"));
    [want addObject:@[@"bare text", @{@"dir": @"n2d.message", @"channel": events, @"codec": @"envelope", @"value": Len(4)}]];
    NSMutableData *odd = [Envelope(@"buy milk") mutableCopy]; PutByte(odd, 0xfe);
    TIOWireLogNativeToDart(events, odd);
    [want addObject:@[@"undecodable", @{@"dir": @"n2d.message", @"channel": events, @"codec": @"raw", @"data": @{@"$hidden": @"bytes", @"len": @(odd.length)}}]];
    // Captions, and a log line of the app that quotes the answer.
    TIOWireLogNativeToDart(@"rayneo_translation_plugin/tracking_events", Envelope(@{@"source_language": @"en", @"source_transcript": said, @"target_translation": chinese, @"mode": @3}));
    [want addObject:@[@"caption", @{@"dir": @"n2d.message", @"channel": @"rayneo_translation_plugin/tracking_events", @"codec": @"envelope", @"value": @{@"source_language": @"en", @"source_transcript": Len(17), @"target_translation": Len(7), @"mode": @3}}]];
    TIOWireLogNativeToDart(@"rayneo_native_common/logging", MethodCall(@"onNativeLog", @{@"level": @"info", @"tag": @"Helper", @"message": @"[NLP] answer=\"buy milk\"", @"timestampMillis": @5}));
    [want addObject:@[@"log line", @{@"dir": @"n2d.message", @"channel": @"rayneo_native_common/logging", @"codec": @"methodCall", @"method": @"onNativeLog", @"arguments": @{@"level": @"info", @"tag": @"Helper", @"message": Len(23), @"timestampMillis": @5}}]];
    // A method name with a credential word keeps its arguments out, also when the name itself is hidden.
    TIOWireLogNativeToDart(events, MethodCall(@"set token now", @{@"pin": @7391}));
    [want addObject:@[@"credential method", @{@"dir": @"n2d.message", @"channel": events, @"codec": @"methodCall", @"method": Len(13), @"opaque": @YES}]];
    // A typed list (int32, written by hand) keeps the recorder's own mark; its numbers are hidden.
    TIOWireLogNativeToDart(events, [NSData dataWithBytes:"\x00\x0d\x01\x07\x03pcm\x09\x02\x00\x00\x6d\x00\x00\x00\x69\x00\x00\x00" length:20]);
    [want addObject:@[@"typed list", @{@"dir": @"n2d.message", @"channel": events, @"codec": @"envelope", @"value": @{@"pcm": @{@"$typed": @"int32", @"len": @2, @"values": @{@"$hidden": @"numbers", @"len": @2}}}}]];
    // On the shared channel the method name decides, for the reply too.
    void (^ask)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/sdk", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(@{@"last": @"milk"})); });
    ask(MethodCall(@"voice_assistant_set_server_headers", @{@"headers": @{@"X-Place": @"Paris"}}), ^(__unused NSData *d) {});
    [want addObject:@[@"reply", @{@"dir": @"d2n.result", @"channel": @"com.rayneo/sdk", @"codec": @"envelope", @"value": @{@"last": Len(4)}}]];
    [want addObject:@[@"call", @{@"dir": @"d2n.call", @"channel": @"com.rayneo/sdk", @"codec": @"methodCall", @"method": @"voice_assistant_set_server_headers", @"arguments": @{@"headers": @{Len(7): Len(5)}}}]];
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == want.count);
    int failures = 0;
    for (NSUInteger i = 0; i < want.count; i++) failures += Differs(want[i][0], Steady(r[i]), want[i][1]);
    // Nothing of the texts is in the files, also not as hex, Base64 or a digest.
    NSString *file = FileText();
    for (NSString *t in @[said, chinese, @"milk", @"Paris", @"oat", @"paris", @"tomorrow", @"tired", @"shopping", @"turn", HexOf([@"milk" dataUsingEncoding:NSUTF8StringEncoding]), HexOf([@"turn" dataUsingEncoding:NSUTF8StringEncoding]),
                          SHA([said dataUsingEncoding:NSUTF8StringEncoding]), SHA(odd), @"sha256"])
        if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "text traffic: %d faults\n", failures); abort(); }
}
// Glasses frames that carry speech or text: the envelope is written, its texts and bytes as lengths. Device frames stay in full.
static NSData *Frame(NSUInteger type, NSString *json, NSData *bytes) {
    NSMutableData *d = [NSMutableData dataWithBytes:"\x08\x01" length:2];
    void (^varint)(NSUInteger) = ^(NSUInteger v) { while (v > 127) { PutByte(d, (uint8_t)(v & 127) | 128); v >>= 7; } PutByte(d, (uint8_t)v); };
    PutByte(d, 0x10); varint(type);
    if (json) { NSData *u = [json dataUsingEncoding:NSUTF8StringEncoding]; PutByte(d, 0x1a); varint(u.length); [d appendData:u]; }
    if (bytes) { PutByte(d, 0x22); varint(bytes.length); [d appendData:bytes]; }
    return d;
}
static void TestTextFrames(void) {
    NSString *chinese = @"\u4e70\u725b\u5976";
    NSData *todo = Frame(6, @"{\"eventList\":[{\"eventID\":7,\"title\":\"buy milk\",\"status\":0}],\"total\":1,\"isLastBatch\":true}", nil);
    NSData *caption = Frame(5, [NSString stringWithFormat:@"{\"sid\":\"s-1\",\"mode\":3,\"content\":{\"source_transcript\":\"milk\",\"target_translation\":\"%@\"}}", chinese], nil);
    NSData *speech = Frame(0xa3, nil, Bytes300()), *plain = [@"buy milk" dataUsingEncoding:NSUTF8StringEncoding], *device = Frame(3, @"{\"cmd\":\"mic_status\",\"payload\":{\"data\":\"\",\"mode\":0,\"value\":1}}", nil);
    NSDictionary *todoShown = @{@"len": @(todo.length), @"version": @1, @"type": @6, @"message": @"{\"eventList\":[{\"eventID\":7,\"status\":0,\"title\":\"<redacted len=8>\"}],\"isLastBatch\":true,\"total\":1}"};
    NSDictionary *captionShown = @{@"len": @(caption.length), @"version": @1, @"type": @5, @"message": @"{\"content\":{\"source_transcript\":\"<redacted len=4>\",\"target_translation\":\"<redacted len=3>\"},\"mode\":3,\"sid\":\"s-1\"}"};
    NSDictionary *speechShown = @{@"len": @(speech.length), @"version": @1, @"type": @0xa3, @"data": @{@"$hidden": @"bytes", @"len": @300}}, *plainShown = @{@"$hidden": @"bytes", @"len": @8}, *listShown = @{@"$hidden": @"numbers", @"len": @8};
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    FlutterMethodCall *(^send)(id, id) = ^(id business, id payload) { FlutterMethodCall *c = Send(payload); c.arguments = @{@"businessId": business, @"payload": payload, @"customId": @"m-1"}; return c; };
    // 0 to 4: a to-do list for the glasses, the copy the guard passed on and its reply; another call and its reply. The text of a reply
    // stays: it names a refusal. Bytes and numbers under another name and deeper inside are hidden, too.
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", send(@22, Typed(todo)), ^(__unused id v) {});
    TIOWireLogBridgeForwarded(wrapped, send(@22, todo));
    ((void (^)(id))wrapped)(@{@"success": @YES, @"data": todo, @"echo": plain, @"deep": @[@{@"part": plain, @"chunk": @[@0, @3]}, plain, Numbers(plain)], @"list": Numbers(plain)});
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", send(@20, plain), ^(__unused id v) {}))(@{@"success": @NO, @"message": @"not sent"});
    // 5 to 9: from the glasses, also with an unknown number, one above 255 (277 is 21 on the wire) and none.
    NSArray *received = @[@[@13, speech], @[@19, caption], @[@99, todo], @[@277, plain]];
    for (NSArray *x in received) TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": x[0], @"payload": x[1]}}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"payload": plain}}));
    // 10 and 11: a device frame, and an event without a frame.
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": device}}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"connected", @"device": @{@"name": @"left side"}, @"list": @[@1, @2, @3, @4]}));
    // 12 to 15: an error as the reply, and a reply that is nothing but bytes.
    FlutterError *refused = [FlutterError new]; refused.code = @"send"; refused.message = @"not connected"; refused.details = @{@"frame": plain};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", send(@21, plain), ^(__unused id v) {}))(refused);
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", send(@21, plain), ^(__unused id v) {}))(plain);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == 16);
    int failures = Differs(@"to-dos, call", r[0][@"arguments"], @{@"businessId": @22, @"payload": todoShown, @"customId": @"m-1"});
    failures += Differs(@"to-dos, forwarded", r[1][@"arguments"][@"payload"], todoShown);
    failures += Differs(@"to-dos, reply", r[2][@"value"], @{@"success": @YES, @"data": todoShown, @"echo": plainShown, @"deep": @[@{@"part": plainShown, @"chunk": @{@"$hidden": @"numbers", @"len": @2}}, plainShown, listShown], @"list": listShown});
    failures += Differs(@"teleprompter, not an envelope", r[3][@"arguments"][@"payload"], plainShown);
    failures += Differs(@"reply text", r[4][@"value"], @{@"success": @NO, @"message": @"not sent"});
    NSArray *shown = @[speechShown, captionShown, todoShown, plainShown, plainShown];
    for (NSUInteger i = 0; i < shown.count; i++) failures += Differs([NSString stringWithFormat:@"received frame %lu", (unsigned long)i], r[5 + i][@"value"][@"message"][@"payload"], shown[i]);
    if (!IsFull(r[10][@"value"][@"message"][@"payload"], device)) { fprintf(stderr, "device frame not in full\n"); failures++; }
    failures += Differs(@"event without a frame", r[11][@"value"], @{@"eventType": @"connected", @"device": @{@"name": Len(9)}, @"list": @[@1, @2, @3, @4]});
    failures += Differs(@"error reply", r[13][@"value"], @{@"$error": @{@"code": @"send", @"message": @"not connected", @"details": @{@"frame": plainShown}}});
    failures += Differs(@"bytes as the reply", r[15][@"value"], plainShown);
    for (NSDictionary *one in r) assert(!one[@"_business"] && !one[@"_method"]);
    NSString *file = FileText();
    for (NSString *t in @[@"milk", chinese, HexOf([@"milk" dataUsingEncoding:NSUTF8StringEncoding]), HexOf([chinese dataUsingEncoding:NSUTF8StringEncoding]), [HexOf(Bytes300()) substringToIndex:16], @"98,117,121", SHA(todo), SHA(caption), SHA(speech), SHA(plain)])
        if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "text frames: %d faults\n", failures); abort(); }
}
// What stands beside a frame with text, a frame without a number, file pieces, and a sendMessage call that the bridge hook did not record.
static void TestFramesOtherFields(void) {
    NSData *words = [@"buy milk" dataUsingEncoding:NSUTF8StringEncoding]; NSDictionary *bytesShown = @{@"$hidden": @"bytes", @"len": @8}, *numbersShown = @{@"$hidden": @"numbers", @"len": @3};
    NSArray *three = @[@109, @105, @107], *gap = @[@109, NSNull.null, @107]; NSString *base64 = @"bWlsaw==";
    NSDictionary *beside = @{@"businessId": @21, @"msgId": @"m-1", @"type": @"received", @"priority": @1, @"payload": @"buy milk", @"title": @"milk", @"b64": base64, @"note": three, @"gap": gap, @"message": @"milk", @"errorMessage": @"not sent"};
    NSDictionary *besideShown = @{@"businessId": @21, @"msgId": @"m-1", @"type": @"received", @"priority": @1, @"payload": Len(8), @"title": Len(4), @"b64": Len(8), @"note": numbersShown, @"gap": numbersShown, @"message": Len(4), @"errorMessage": @"not sent"};
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    // 0 and 1: as a call with its reply, a refusal that repeats words under an unknown name.
    FlutterMethodCall *call = Send(words); call.arguments = beside;
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) {}))(@{@"success": @NO, @"message": @"not sent", @"errorCode": @-1, @"title": @"milk", @"inner": @{@"message": @"milk"}});
    // 2 and 3: as an event, and the link's report that it could not send.
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": beside, @"title": @"milk"}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageSendError", @"message": @{@"msgId": @"m-1", @"businessId": @21}, @"errorCode": @-1, @"errorMessage": @"no channel"}));
    // 4 and 5: without a number, payload and data are hidden as a text, a list, a map and bytes.
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"x", @"message": @{@"payload": @"buy milk"}, @"data": three, @"state": @"two words"}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"x", @"payload": @{@"title": @"milk"}, @"list": @[@{@"data": words}]}));
    // 6 and 7: a piece of a file, as it comes and with a number beside it.
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"fileShareProgress", @"role": @"sender", @"taskId": @"t-1", @"progress": @50, @"chunkData": words}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"fileShareProgress", @"businessId": @17, @"chunkData": words}));
    // 8 to 11: a to-do list and a device frame through a handler, the reply first.
    void (^handler)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/sdk", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(@{@"success": @NO, @"message": @"not sent", @"data": words})); });
    for (NSNumber *business in @[@22, @11]) handler(MethodCall(@"rayneonet_sendMessage", @{@"businessId": business, @"payload": words}), ^(__unused NSData *d) {});
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == 12);
    int failures = Differs(@"call", r[0][@"arguments"], besideShown);
    failures += Differs(@"refusal", r[1][@"value"], @{@"success": @NO, @"message": @"not sent", @"errorCode": @-1, @"title": Len(4), @"inner": @{@"message": Len(4)}});
    failures += Differs(@"event", r[2][@"value"], @{@"eventType": @"messageReceived", @"message": besideShown, @"title": Len(4)});
    failures += Differs(@"not sent", r[3][@"value"], @{@"eventType": @"messageSendError", @"message": @{@"msgId": @"m-1", @"businessId": @21}, @"errorCode": @-1, @"errorMessage": @"no channel"});
    failures += Differs(@"no number, text and list", r[4][@"value"], @{@"eventType": @"x", @"message": @{@"payload": Len(8)}, @"data": numbersShown, @"state": @"two words"});
    failures += Differs(@"no number, map and bytes", r[5][@"value"], @{@"eventType": @"x", @"payload": @{@"title": Len(4)}, @"list": @[@{@"data": bytesShown}]});
    failures += Differs(@"file piece", r[6][@"value"], @{@"eventType": @"fileShareProgress", @"role": @"sender", @"taskId": @"t-1", @"progress": @50, @"chunkData": bytesShown});
    failures += Differs(@"file piece with a number", r[7][@"value"], @{@"eventType": @"fileShareProgress", @"businessId": @17, @"chunkData": bytesShown});
    for (NSUInteger i = 8; i < 12; i += 2) failures += Differs(@"handler, reply", r[i][@"value"], @{@"success": @NO, @"message": @"not sent", @"data": bytesShown});
    failures += Differs(@"handler, to-dos", r[9][@"arguments"], @{@"businessId": @22, @"payload": bytesShown});
    if (!IsFull(r[11][@"arguments"][@"payload"], words)) { fprintf(stderr, "handler, device frame not in full\n"); failures++; }
    if (failures) { fprintf(stderr, "other fields: %d faults\n", failures); abort(); }
    // Apart from that device frame nothing of the words is in the file.
    NSMutableArray *rest = [r mutableCopy]; [rest removeObjectAtIndex:11];
    NSString *file = [rest description];
    for (NSString *t in @[@"milk", base64, HexOf(words), SHA(words)]) if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); abort(); }
}
// The launcher's frames: in full only for the commands that LauncherFrame lists. A mail is written as its envelope, on every way.
static NSString *Command(NSString *name, NSString *payload) { return [NSString stringWithFormat:@"{\"cmd\":\"%@\",\"payload\":%@}", name, payload]; }
static void TestPrivateCards(void) {
    NSData *mail = Frame(18, Command(@"mail_update", @"{\"data\":\"[{\\\"provider\\\":\\\"home\\\",\\\"unread\\\":2,\\\"mails\\\":[{\\\"sender\\\":\\\"Mum\\\",\\\"title\\\":\\\"milk\\\",\\\"preview\\\":\\\"buy milk\\\"}]}]\",\"mode\":0,\"value\":0}"), [NSData data]);
    NSDictionary *mailShown = @{@"version": @1, @"type": @18, @"len": @(mail.length), @"data": @{@"$hidden": @"bytes", @"len": @0},
        @"message": @"{\"cmd\":\"mail_update\",\"payload\":{\"data\":\"[{\\\"mails\\\":[{\\\"preview\\\":\\\"<redacted len=8>\\\",\\\"sender\\\":\\\"<redacted len=3>\\\",\\\"title\\\":\\\"<redacted len=4>\\\"}],\\\"provider\\\":\\\"<redacted len=4>\\\",\\\"unread\\\":\\\"<hidden number>\\\"}]\",\"mode\":0,\"value\":0}}"};
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    // 0 to 5: a mail as a call, the copy the guard passed on, a reply that repeats it, as typed data, as a list, and from the glasses.
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(mail), ^(__unused id v) {});
    TIOWireLogBridgeForwarded(wrapped, Send(mail));
    ((void (^)(id))wrapped)(@{@"success": @YES, @"data": mail});
    (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(Typed(mail)), ^(__unused id v) {});
    (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(Numbers(mail)), ^(__unused id v) {});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": mail}}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == 6);
    int failures = 0;
    for (NSUInteger i = 0; i < 6; i++) failures += Differs([NSString stringWithFormat:@"mail %lu", (unsigned long)i], i == 2 ? r[i][@"value"][@"data"] : i == 5 ? r[i][@"value"][@"message"][@"payload"] : r[i][@"arguments"][@"payload"], mailShown);
    NSString *file = FileText();
    for (NSString *t in @[@"milk", @"Mum", HexOf([@"milk" dataUsingEncoding:NSUTF8StringEncoding]), SHA(mail), @"109,105,108,107"]) if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "private cards: %d faults\n", failures); abort(); }
}
static NSData *Sequence(NSMutableData *d) { [d appendBytes:"\x28\x05\x30\x01" length:4]; return d; }   // 5 sequence, 6 mode
// Every launcher command with something private in it, with a made-up word and a made-up number (48213) where the private part stands.
// What is shown beside its type and length is given for some. Then what stays in full.
static void TestLauncherFrames(void) {
    NSString *song = @"544d4e31010200030700000071756e6365000000000000000000000012345678", *track = @"544d4e310105000107000000e8030000010101000000000000000000deadbeef";   // TMN1 title "qunce", and track
    NSString *picture = @"TCM:54434d3101050000112233440700000000010000000000000000000098badcfe71756e636571756e6365";   // a camera record with a piece of a picture
    NSArray<NSArray *> *opened = @[   // type, JSON, what the JSON looks like in the log (or null: not compared)
        @[@1, @"{\"generalStatus\":{\"battery\":81,\"brightness\":7,\"bluetoothAddress\":\"quince\",\"deviceName\":\"quince\",\"isCharging\":true,\"micStatus\":0,\"focusMode\":{\"start\":48213},\"lensDegree\":48213}}",
          @"{\"generalStatus\":{\"battery\":81,\"bluetoothAddress\":\"<redacted len=6>\",\"brightness\":7,\"deviceName\":\"<redacted len=6>\",\"focusMode\":{\"start\":\"<hidden number>\"},\"isCharging\":true,\"lensDegree\":\"<hidden number>\",\"micStatus\":0}}"],
        @[@4, @"{\"generalSettings\":{\"sn\":\"quince\",\"tableSn\":\"quince\",\"wakeupWord\":\"quince\"}}", NSNull.null],
        @[@5, Command(@"device_name_change", @"{\"data\":\"quince\",\"mode\":0,\"value\":0}"), @"{\"cmd\":\"device_name_change\",\"payload\":{\"data\":\"<redacted len=6>\",\"mode\":0,\"value\":0}}"],
        @[@78, Command(@"sync_user_name", @"{\"data\":\"quince\",\"mode\":0,\"value\":0}"), NSNull.null], @[@79, Command(@"sync_user_name_ack", @"{\"data\":\"quince\",\"mode\":0,\"value\":0}"), NSNull.null],
        @[@78, Command(@"sync_account_info", @"{\"data\":48213,\"mode\":0,\"value\":48213}"), @"{\"cmd\":\"sync_account_info\",\"payload\":{\"data\":\"<hidden number>\",\"mode\":0,\"value\":\"<hidden number>\"}}"],
        @[@76, Command(@"analytics_log", @"{\"data\":{\"package_name\":\"quince\",\"misscall\":48213,\"count\":3}}"), @"{\"cmd\":\"analytics_log\",\"payload\":{\"data\":{\"count\":\"<hidden number>\",\"misscall\":\"<hidden number>\",\"package_name\":\"<redacted len=6>\"}}}"],
        @[@76, Command(@"umeng_report_bulk", @"{\"data\":[{\"conflict_app_name\":\"quince\"}]}"), NSNull.null],
        @[@18, Command(@"weather_update", @"{\"data\":\"[{\\\"location\\\":\\\"quince\\\",\\\"temp\\\":48213}]\",\"mode\":0,\"value\":0}"), NSNull.null], @[@18, Command(@"current_weather_update", @"{\"data\":{\"location_id\":\"quince\"}}"), NSNull.null],
        @[@18, Command(@"clock_update", @"{\"data\":[{\"location\":\"quince\"}]}"), NSNull.null], @[@18, Command(@"stock_update", @"{\"data\":[{\"name\":\"quince\",\"realtime\":48213}]}"), NSNull.null],
        // A stock by its code, a mail's counter, a health value under the name of a count: nothing below "data" goes by its name.
        @[@18, Command(@"stock_update", @"{\"data\":\"[{\\\"code\\\":\\\"quince\\\",\\\"total\\\":48213,\\\"is_open\\\":true}]\",\"mode\":0,\"value\":0}"),
          @"{\"cmd\":\"stock_update\",\"payload\":{\"data\":\"[{\\\"code\\\":\\\"<redacted len=6>\\\",\\\"is_open\\\":\\\"<hidden number>\\\",\\\"total\\\":\\\"<hidden number>\\\"}]\",\"mode\":0,\"value\":0}}"],
        @[@18, Command(@"health_update", @"{\"data\":[{\"type\":\"quince\",\"count\":48213,\"progress\":48213}],\"mode\":0,\"value\":1}"), NSNull.null],
        @[@18, Command(@"widget_uninstall", @"{\"data\":{\"id\":\"quince\"}}"), NSNull.null], @[@6, Command(@"turbo_app_v1", @"{\"data\":\"71756e6365\"}"), NSNull.null],
        @[@19, Command(@"dashboard_config", @"{\"data\":{\"stock\":[{\"name\":\"quince\"}]}}"), NSNull.null], @[@18, Command(@"dashboard_update", @"{\"data\":{\"news\":[\"quince\"]}}"), NSNull.null],
        @[@18, Command(@"widget_install", @"{\"data\":{\"type\":\"a2ui\",\"name\":\"quince\",\"extras\":\"{\\\"text\\\":\\\"quince\\\"}\"}}"), NSNull.null],
        @[@18, Command(@"recommend_update", @"{\"data\":{\"plate\":\"quince\"}}"), NSNull.null], @[@18, Command(@"news_update", @"{\"data\":[\"quince\"]}"), NSNull.null], @[@20, Command(@"mail_update", @"{\"data\":\"quince\"}"), NSNull.null],
        // The Health app's numbers: value and target per measurement (RayNeo AI 1.0.37), as a map and as JSON in a text.
        @[@18, Command(@"health_update", @"{\"data\":[{\"type\":\"step\",\"steps\":{\"target\":48213,\"value\":48213}}],\"mode\":0,\"value\":1}"),
          @"{\"cmd\":\"health_update\",\"payload\":{\"data\":[{\"steps\":{\"target\":\"<hidden number>\",\"value\":\"<hidden number>\"},\"type\":\"<redacted len=4>\"}],\"mode\":0,\"value\":1}}"],
        @[@18, Command(@"health_update", @"{\"data\":\"[{\\\"distance\\\":{\\\"value\\\":48213}}]\",\"mode\":0,\"value\":0}"), NSNull.null],
        @[@24, Command(@"glass_preview", @"{\"data\":{\"scence\":2,\"app\":{\"name\":\"quince\",\"action\":1}}}"), @"{\"cmd\":\"glass_preview\",\"payload\":{\"data\":{\"app\":{\"action\":\"<hidden number>\",\"name\":\"<redacted len=6>\"},\"scence\":\"<hidden number>\"}}}"],
        @[@99, Command(@"sync_apps", @"{\"data\":{\"version\":1,\"action\":2,\"apps\":[{\"pkgName\":\"quince\"}]}}"), @"{\"cmd\":\"sync_apps\",\"payload\":{\"data\":{\"action\":\"<hidden number>\",\"apps\":[{\"pkgName\":\"<redacted len=6>\"}],\"version\":\"<hidden number>\"}}}"],
        @[@120, Command(@"later_version", @"{\"data\":\"quince\",\"amount\":48213}"), NSNull.null], @[@3, Command(@"mic_status", @"{\"value\":1},\"note\":\"quince\""), NSNull.null],
        @[@6, Command(@"turbo_media_v1", [NSString stringWithFormat:@"{\"data\":\"%@\"}", song]), @"{\"cmd\":\"turbo_media_v1\",\"payload\":{\"data\":\"<redacted len=64>\"}}"],
        // "value" beside "mode" is no command's argument when a measurement stands around it.
        @[@18, Command(@"health_update", @"{\"metrics\":[{\"value\":72,\"mode\":1,\"target\":90}],\"mode\":1,\"value\":72}"), @"{\"cmd\":\"health_update\",\"payload\":{\"metrics\":[{\"mode\":1,\"target\":\"<hidden number>\",\"value\":\"<hidden number>\"}],\"mode\":1,\"value\":\"<hidden number>\"}}"],
        // Commands of the list in a form they aren't known to have.
        @[@6, Command(@"turbo_nav_v1", @"{\"data\":\"quince\",\"mode\":0,\"value\":0}"), NSNull.null], @[@6, Command(@"turbo_focus_v1", @"{\"data\":\"00ff\",\"street\":\"quince\"}"), NSNull.null], @[@5, Command(@"set_ai_state", @"{\"value\":\"quince\"}"), NSNull.null], @[@5, Command(@"set_ai_state", @"\"quince\""), NSNull.null],
        // A key that stands twice, also written with an escape or inside the data: only one of the two is read.
        @[@3, @"{\"cmd\":\"mic_status\",\"payload\":{\"value\":1},\"payload\":{\"title\":\"quince\"}}", NSNull.null], @[@3, @"{\"cmd\":\"mic_status\",\"\\u0063md\":\"mic_status\",\"payload\":{\"value\":1}}", NSNull.null],
        @[@3, Command(@"mic_status", @"{\"value\":1,\"value\":48213}"), NSNull.null], @[@3, Command(@"battery_change", @"{\"data\":\"{\\\"lux\\\":1,\\\"lux\\\":48213}\"}"), NSNull.null],
        // The data of a stock command: words, words or a list in an object, a number somebody was told.
        @[@16, Command(@"set_ai_model_str", @"{\"data\":\"quince tart\",\"mode\":0,\"value\":0}"), NSNull.null], @[@16, Command(@"set_ai_model_str", @"{\"data\":{\"model\":\"quince\"}}"), NSNull.null],
        @[@5, Command(@"crown_config", @"{\"data\":\"{\\\"double\\\":1,\\\"note\\\":\\\"quince\\\"}\"}"), NSNull.null], @[@5, Command(@"crown_config", @"{\"data\":[48213,1]}"), NSNull.null], @[@16, Command(@"set_ai_lang", @"{\"data\":\"48213\"}"), NSNull.null],
        // The answer to a card keeps its result. Not a result: a bigger number, a fraction, yes/no, or one with something beside it.
        @[@19, Command(@"weather_update", @"{\"value\":3}"), @"{\"cmd\":\"weather_update\",\"payload\":{\"value\":3}}"], @[@19, Command(@"dashboard_update", @"{\"value\":0}"), @"{\"cmd\":\"dashboard_update\",\"payload\":{\"value\":0}}"],
        @[@19, Command(@"health_update", @"{\"value\":48213}"), @"{\"cmd\":\"health_update\",\"payload\":{\"value\":\"<hidden number>\"}}"], @[@19, Command(@"health_update", @"{\"value\":7.5}"), @"{\"cmd\":\"health_update\",\"payload\":{\"value\":\"<hidden number>\"}}"],
        @[@19, Command(@"health_update", @"{\"value\":72,\"unit\":\"quince\"}"), @"{\"cmd\":\"health_update\",\"payload\":{\"unit\":\"<redacted len=6>\",\"value\":\"<hidden number>\"}}"], @[@18, Command(@"health_update", @"{\"value\":72}"), @"{\"cmd\":\"health_update\",\"payload\":{\"value\":\"<hidden number>\"}}"],
        @[@127, picture, Len(picture.length)], @[@127, @"TCM:71756e6365", Len(14)]];
    NSString *hex64 = [@"" stringByPaddingToLength:64 withString:@"0af1" startingAtIndex:0];
    NSArray<NSData *> *full = @[Frame(2, Command(@"brightness_change", @"{\"data\":\"\",\"mode\":1,\"value\":5}"), [NSData data]), Frame(1, Command(@"request_general_status", @"{\"data\":\"\",\"mode\":0,\"value\":0}"), [NSData data]), Frame(5, Command(@"crown_config", @"{\"data\":\"{\\\"double\\\":1}\",\"mode\":0,\"value\":0}"), nil),
        Frame(6, Command(@"turbo_music_v1", @"{\"data\":\"00ff\"}"), nil), Frame(6, Command(@"turbo_media_v1", [NSString stringWithFormat:@"{\"data\":\"%@\"}", track]), nil), Frame(127, [@"TBA:" stringByAppendingString:hex64], nil), Sequence([Frame(5, Command(@"head_gestures", @"{\"data\":\"\"}"), nil) mutableCopy]), Frame(127, [@"TMR:" stringByAppendingString:hex64], nil), Frame(127, [@"TCA:" stringByAppendingString:hex64], nil), Frame(127, [@"TCM:" stringByAppendingString:hex64], nil),
        // The data that stock commands are known to have: nothing, null, numbers with a name, one word.
        Frame(3, Command(@"battery_change", @"{\"data\":\"{\\\"chargeType\\\":1,\\\"batt_temp\\\":31}\",\"mode\":1,\"value\":73}"), nil), Frame(3, Command(@"battery_change", @"{\"value\":73,\"mode\":1,\"data\":null}"), nil), Frame(3, Command(@"brightness_change", @"{\"data\":\"{\\\"lux\\\": 12.5}\",\"mode\":1,\"value\":3}"), nil),
        Frame(16, Command(@"set_ai_lang", @"{\"data\":\"zh-CN\",\"mode\":0,\"value\":0}"), nil), Frame(20, Command(@"life_log_switch", @"{\"data\":{\"delay\":3},\"value\":1}"), nil)];
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    for (NSArray *x in opened) TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": Frame([x[0] unsignedIntegerValue], x[1], nil)}}));
    for (NSData *d in full) (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(d), ^(__unused id v) {});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"business_id": @"15", @"payload": full[0]}));   // the number as a text
    (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(Numbers(full[0])), ^(__unused id v) {});
    NSData *beside = Frame(3, Command(@"mic_status", @"{\"value\":1}"), [@"quince" dataUsingEncoding:NSUTF8StringEncoding]);   // a command of the list with bytes beside it
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": beside}}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == opened.count + full.count + 3);
    int failures = 0;
    for (NSUInteger i = 0; i < opened.count; i++) {
        NSDictionary *one = r[i][@"value"][@"message"][@"payload"]; NSString *what = [NSString stringWithFormat:@"opened %@ %@", opened[i][0], opened[i][1]];
        if (one[@"$hex"] || one[@"sha256"] || ![one[@"type"] isEqual:opened[i][0]] || ![one[@"len"] isEqual:@([Frame([opened[i][0] unsignedIntegerValue], opened[i][1], nil) length])]) { fprintf(stderr, "%s: not the envelope\n", what.UTF8String); failures++; }
        if (opened[i][2] != NSNull.null) failures += Differs(what, one[@"message"], opened[i][2]);
    }
    // A page of a song's title keeps the 12 bytes before the text, a piece of a picture the 28 bytes before the checksum; another record of
    // ours keeps its name.
    failures += Differs(@"song record", r[opened.count - 23][@"value"][@"message"][@"payload"][@"record"], [song substringToIndex:24]);
    failures += Differs(@"picture", r[opened.count - 2][@"value"][@"message"][@"payload"][@"record"], [picture substringToIndex:60]);
    failures += Differs(@"camera record", r[opened.count - 1][@"value"][@"message"][@"payload"][@"record"], @"TCM:");
    for (NSUInteger i = 0; i < full.count; i++) if (!IsFull(r[opened.count + i][@"arguments"][@"payload"], full[i])) { fprintf(stderr, "launcher frame %lu not in full\n", (unsigned long)i); failures++; }
    if (!IsFull(r[opened.count + full.count][@"value"][@"payload"], full[0])) { fprintf(stderr, "launcher frame with its number as a text not in full\n"); failures++; }
    if (!IsFull(r[opened.count + full.count + 1][@"arguments"][@"payload"], full[0])) { fprintf(stderr, "launcher frame as a list not in full\n"); failures++; }
    failures += Differs(@"bytes beside a command", r.lastObject[@"value"][@"message"][@"payload"], @{@"version": @1, @"type": @3, @"len": @(beside.length), @"message": @"{\"cmd\":\"mic_status\",\"payload\":{\"value\":\"<hidden number>\"}}", @"data": @{@"$hidden": @"bytes", @"len": @6}});
    NSString *file = FileText();
    if ([Bodies(r) containsString:@"48213"]) { fprintf(stderr, "a number in the log\n"); failures++; }
    for (NSString *t in @[@"quince", HexOf([@"quince" dataUsingEncoding:NSUTF8StringEncoding]), HexOf([@"48213" dataUsingEncoding:NSUTF8StringEncoding]), @"71756e6365", @"98badcfe", HexOf([@"71756e6365" dataUsingEncoding:NSUTF8StringEncoding])])
        if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "launcher frames: %d faults\n", failures); abort(); }
}
// The messages about the dashboard's layout: in full, both ways, short and long, when their own reader takes them in the direction of the
// tag. One digit changed, the other direction's tag, bytes before or behind it, or any text under the tag: the envelope, with
// the tag at most.
static void TestBoardFrames(void) {
    NSData *(^wire)(TBCfgPacket, BOOL) = ^NSData *(TBCfgPacket q, BOOL reply) {
        uint8_t raw[TB_CFG_RAW_MAX], out[TB_CFG_WIRE_MAX]; size_t n = tb_cfg_wrap(out, sizeof out, raw, tb_cfg_packet(raw, sizeof raw, &q, reply), reply);
        assert(n); return [NSData dataWithBytes:out length:n];
    };
    uint8_t piece[TB_CFG_DATA_MAX]; for (unsigned i = 0; i < sizeof piece; i++) piece[i] = (uint8_t)(i * 7 + 1);
    NSArray<NSArray *> *full = @[   // the frame, and whether the glasses send it
        @[wire((TBCfgPacket){.op = TB_OP_QUERY, .seq = 0x51525354, .c = 0x61626364}, NO), @NO], @[wire((TBCfgPacket){.op = TB_OP_QUERY, .sid = 0x71727374, .seq = 0x51525354, .a = 3, .b = 454, .c = 0x00020400}, YES), @YES],
        @[wire((TBCfgPacket){.op = TB_OP_CHUNK, .sid = 0x71727374, .seq = 9, .a = 208, .data = piece, .length = 38}, NO), @NO],
        @[wire((TBCfgPacket){.op = TB_OP_CHUNK, .sid = 0x71727374, .seq = 9, .data = piece, .length = sizeof piece}, NO), @NO], @[wire((TBCfgPacket){.op = TB_OP_GET, .sid = 0x71727374, .seq = 9, .b = 454, .data = piece, .length = sizeof piece}, YES), @YES],
        @[wire((TBCfgPacket){.op = TB_OP_COMMIT, .result = TB_R_RECORD, .sid = 0x71727374, .seq = 9, .a = 12, .b = 77}, YES), @YES]];
    assert([full[0][0] length] == 74 && [full[3][0] length] == 491 && [full[4][0] length] == 491);
    NSMutableArray<NSArray *> *opened = [NSMutableArray new];   // the frame, whether the glasses send it, and its tag
    for (NSArray *x in full) {
        NSData *d = x[0]; NSUInteger tag = d.length < 134 ? 6 : 7; NSString *name = [x[1] boolValue] ? @"TBR:" : @"TBS:", *other = [x[1] boolValue] ? @"TBS:" : @"TBR:";
        for (NSNumber *at in @[@(tag + 4 + 8), @(tag + 4 + 25), @(d.length - 1)]) { NSMutableData *m = [d mutableCopy]; uint8_t *c = (uint8_t *)m.mutableBytes + at.unsignedIntegerValue; *c = *c == '0' ? '1' : '0'; [opened addObject:@[m, x[1], name]]; }
        NSMutableData *turned = [d mutableCopy]; [turned replaceBytesInRange:NSMakeRange(tag, 4) withBytes:other.UTF8String]; [opened addObject:@[turned, x[1], other]];
        NSString *hex = [[NSString alloc] initWithData:[d subdataWithRange:NSMakeRange(tag + 4, d.length - tag - 4)] encoding:NSUTF8StringEncoding];
        [opened addObject:@[Frame(127, [name stringByAppendingString:hex.uppercaseString], nil), x[1], name]];
        [opened addObject:@[Frame(127, [NSString stringWithFormat:@"%@%@71756e6365", name, hex], nil), x[1], name]];
        [opened addObject:@[Frame(127, [name stringByAppendingString:hex], [@"quince" dataUsingEncoding:NSUTF8StringEncoding]), x[1], NSNull.null]];   // bytes beside it: not even the tag is looked at
    }
    [opened addObject:@[Frame(127, [@"TBS:" stringByPaddingToLength:68 withString:@"71756e6365" startingAtIndex:0], nil), @NO, @"TBS:"]]; [opened addObject:@[Frame(127, @"TBR:quince", nil), @YES, @"TBR:"]];
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    for (NSArray *x in [full arrayByAddingObjectsFromArray:opened]) {
        if ([x[1] boolValue]) TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": x[0]}}));
        else (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(x[0]), ^(__unused id v) {});
    }
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == full.count + opened.count);
    int failures = 0;
    for (NSUInteger i = 0; i < r.count; i++) {
        NSArray *x = i < full.count ? full[i] : opened[i - full.count]; NSDictionary *p = [x[1] boolValue] ? r[i][@"value"][@"message"][@"payload"] : r[i][@"arguments"][@"payload"];
        if (i < full.count) { if (!IsFull(p, x[0])) { fprintf(stderr, "layout message %lu not in full\n", (unsigned long)i); failures++; } continue; }
        if (p[@"$hex"] || p[@"sha256"] || ![p[@"type"] isEqual:@127] || ![(p[@"record"] ?: NSNull.null) isEqual:x[2]] || ![p[@"len"] isEqual:@([x[0] length])] || ![p[@"message"] hasPrefix:@"<redacted len="]) { fprintf(stderr, "layout message %lu: not the envelope and the tag\n", (unsigned long)i); failures++; }
    }
    NSString *file = FileText();
    for (NSString *t in @[@"quince", HexOf([@"quince" dataUsingEncoding:NSUTF8StringEncoding]), @"71756e6365", HexOf([@"71756e6365" dataUsingEncoding:NSUTF8StringEncoding])]) if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "layout messages: %d faults\n", failures); abort(); }
}
// The glasses shell (GlassesShell.h, Tier A): its requests (74-byte "TSQ:" records) and its replies (turbo_shell_v1) are on no list
// here, so neither is kept in full. A made-up word stands in a path piece of a request and in the output of a reply; it must not be in
// the file in any spelling: as text, hex, hex of hex, a list of numbers or Base64 at any of its three alignments. The same word under a
// listed tag and under a listed command is found, so the search itself works. The requests and replies are hand-made: their checksums
// don't matter to the recorder.
static NSArray<NSString *> *Spellings(NSData *word) {
    NSMutableArray *all = [NSMutableArray arrayWithObjects:[[NSString alloc] initWithData:word encoding:NSUTF8StringEncoding], HexOf(word), HexOf([HexOf(word) dataUsingEncoding:NSUTF8StringEncoding]),
                           [[Numbers(word) valueForKey:@"stringValue"] componentsJoinedByString:@","], nil];
    for (NSUInteger k = 0; k < 3; k++) {   // only the characters that the word alone decides
        NSMutableData *d = [NSMutableData dataWithLength:k]; [d appendData:word];
        NSString *b = [d base64EncodedStringWithOptions:0]; NSUInteger from = (k + 2) / 3 * 4, to = (k + word.length) / 3 * 4;
        [all addObject:[b substringWithRange:NSMakeRange(from, to - from)]];
    }
    return all;
}
static void TestShellCanary(void) {
    NSData *word = [@"quincexy" dataUsingEncoding:NSUTF8StringEncoding];
    // TSQ1, version 1, PATH (3), cat (7), part 0x01 (piece 0 of 1), session, sequence, arg 0, the 8 path bytes, CRC.
    uint8_t q[32] = {'T', 'S', 'Q', '1', 1, 3, 7, 0x01, 0x11, 0x22, 0x33, 0x44, 5, 0, 0, 0}; memcpy(q + 20, word.bytes, 8);
    // TSR1, version 1, OK, RUN (4), cat (7), session, sequence, offset 0, total 24, last page, 24 payload bytes, CRC; the word inside the payload.
    NSMutableData *reply = [NSMutableData dataWithBytes:(uint8_t[32]){'T', 'S', 'R', '1', 1, 0, 4, 7, 0x11, 0x22, 0x33, 0x44, 6, 0, 0, 0, 0, 0, 0, 0, 24, 0, 0, 0, 1, 0, 24, 0} length:32];
    [reply appendData:[@"file:" dataUsingEncoding:NSUTF8StringEncoding]]; [reply appendData:word]; [reply appendData:[@" read only\n" dataUsingEncoding:NSUTF8StringEncoding]];
    assert(reply.length == 32 + 24);
    NSData *record = [NSData dataWithBytes:q length:32];
    NSString *(^carrier)(NSString *) = ^(NSString *tag) { return [tag stringByAppendingString:HexOf(record)]; };
    NSString *(^answer)(NSString *) = ^(NSString *command) { return Command(command, [NSString stringWithFormat:@"{\"data\":\"%@\"}", HexOf(reply)]); };
    NSData *request = Frame(127, carrier(@"TSQ:"), nil), *shell = Frame(6, answer(@"turbo_shell_v1"), nil);
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(request), ^(__unused id v) {});
    (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(Numbers(request)), ^(__unused id v) {});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": request}}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": shell}}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); NSString *file = FileText();
    int failures = 0;
    if (r.count != 4) { fprintf(stderr, "shell: %lu records, not 4\n", (unsigned long)r.count); failures++; }
    for (NSString *t in Spellings(word)) if ([file containsString:t]) { fprintf(stderr, "shell: in the file: %s\n", t.UTF8String); failures++; }
    for (NSString *t in @[HexOf(request), HexOf(shell), SHA(request), SHA(shell)]) if ([file containsString:t]) { fprintf(stderr, "shell: a frame in full or its digest\n"); failures++; }
    // The control: the same word under a listed tag and a listed command is kept, so the search above would have found it.
    NSURL *control = TempDir(); Fresh(control, 0, 0); TIOWireLogStart();
    NSData *listedRequest = Frame(127, carrier(@"TDQ:"), nil), *listedReply = Frame(6, answer(@"turbo_diagnostics_v1"), nil);
    (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(listedRequest), ^(__unused id v) {});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": listedReply}}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSString *kept = FileText(), *hexOfHex = Spellings(word)[2];
    if (![kept containsString:HexOf(listedRequest)] || ![kept containsString:HexOf(listedReply)] || [kept componentsSeparatedByString:hexOfHex].count != 3) { fprintf(stderr, "shell: the control is not in the file\n"); failures++; }
    if (failures) { fprintf(stderr, "shell canary: %d faults\n", failures); abort(); }
}
// A frame that cannot be read, or that comes in a form the link isn't known to use: its length, never its first bytes or a digest.
static void TestUnreadableFrames(void) {
    NSData *card = Frame(18, Command(@"mail_update", @"{\"data\":\"quince\"}"), nil), *caption = Frame(5, @"{\"text\":\"quince\"}", nil), *bare = [Command(@"mail_update", @"{\"data\":\"quince\"}") dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *fixed = [card mutableCopy]; [fixed appendBytes:"\x3d\0\0\0\0" length:5];                  // a field of four bytes
    NSMutableData *later = [card mutableCopy]; [later appendBytes:"\x38\x05" length:2];                          // a field nobody knows
    NSMutableData *noType = [NSMutableData dataWithBytes:"\x08\x01" length:2]; [noType appendData:[card subdataWithRange:NSMakeRange(4, card.length - 4)]];
    NSData *cut = [card subdataWithRange:NSMakeRange(0, card.length - 3)];
    NSMutableArray *gap = [Numbers(card) mutableCopy]; [gap addObject:NSNull.null];
    FlutterStandardTypedData *wide = Typed(card); wide.type = 1;                                                // int32 values
    NSArray *bytes = @[cut, fixed, later, noType, bare], *others = @[gap, @[Numbers(card)], [card base64EncodedStringWithOptions:0], wide];
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    // Point 6: a launcher frame that cannot be read, in all the ways a message goes. Then the same card in forms that are no bytes.
    for (id payload in [bytes arrayByAddingObjectsFromArray:others]) {
        id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(payload), ^(__unused id v) {});
        TIOWireLogBridgeForwarded(wrapped, Send(payload));
        ((void (^)(id))wrapped)(@{@"success": @YES, @"data": payload, @"echo": payload});
        if (payload != wide) TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @15, @"payload": payload}}));
    }
    NSUInteger first = 9 * 4 - 1;
    // Point 7: a whole message without one of the usual forms: no envelope, a broken one, a list, a bare text; then an error, whose own text
    // stays, and a frame that answers a call without a number.
    NSDictionary *event = @{@"eventType": @"messageReceived", @"message": @{@"businessId": @21, @"payload": caption}};
    NSMutableData *plain = [NSMutableData new]; PutValue(plain, event);
    NSMutableData *broken = [Envelope(event) mutableCopy]; PutByte(broken, 0xfe);
    NSMutableData *error = [NSMutableData new]; PutByte(error, 1); PutValue(error, @"send"); PutValue(error, @"no channel"); PutValue(error, event);
    for (NSData *d in @[plain, broken, Envelope(@[@"quince", @{@"payload": caption}]), Envelope(@"quince"), error]) TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", d);
    FlutterMethodCall *noNumber = Send(caption); noNumber.arguments = @{@"payload": caption};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", noNumber, ^(__unused id v) {}))(caption);
    // Two numbers that disagree, and one spelled another way, as text.
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"businessId": @11, @"message": @{@"businessId": @21, @"payload": caption, @"title": @"quince"}}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"business_id": @"21", @"payload": caption, @"title": @"quince"}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"list": @[@{@"businessId": @21, @"title": @"quince"}]}));
    // Two numbers in one map, each way round: no device frame, whichever of them comes first.
    for (NSArray *x in @[@[@22, @11], @[@11, @22], @[@9, @21], @[@21, @16]])
        TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": x[0], @"business_id": x[1], @"payload": caption}}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == first + 14);
    int failures = 0;
    for (NSUInteger i = 0; i < bytes.count; i++) {
        NSDictionary *shown = @{@"$hidden": @"bytes", @"len": @([(NSData *)bytes[i] length])};
        NSArray *got = @[r[4 * i][@"arguments"][@"payload"], r[4 * i + 1][@"arguments"][@"payload"], r[4 * i + 2][@"value"][@"data"], r[4 * i + 2][@"value"][@"echo"], r[4 * i + 3][@"value"][@"message"][@"payload"]];
        for (id one in got) failures += Differs([NSString stringWithFormat:@"unreadable %lu", (unsigned long)i], one, shown);
    }
    failures += Differs(@"no envelope", Steady(r[first]), @{@"dir": @"n2d.message", @"channel": @"com.rayneo/sdk/rayneonet", @"codec": @"message", @"data": @{@"$hidden": @"bytes", @"len": @(plain.length)}});
    failures += Differs(@"broken envelope", r[first + 1][@"data"], @{@"$hidden": @"bytes", @"len": @(broken.length)});
    failures += Differs(@"bare text", r[first + 3][@"value"], Len(6));
    assert([r[first + 4][@"code"] isEqual:@"send"] && [r[first + 4][@"message"] isEqual:@"no channel"] && [r[first + 4][@"details"][@"eventType"] isEqual:@"messageReceived"]);
    failures += Differs(@"number as text", r[first + 8][@"value"][@"title"], Len(6));
    NSString *file = FileText();
    for (NSString *t in @[@"quince", HexOf([@"quince" dataUsingEncoding:NSUTF8StringEncoding]), @"113,117,105", [[card base64EncodedStringWithOptions:0] substringToIndex:24], @"sha256", @"$hex"]) if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "unreadable frames: %d faults\n", failures); abort(); }
}
// Navigation (business 32) shows its type, its length and its field names, no text and no number. Pieces of a file (17, 18) and the numbers
// nobody knows show no text. 11 (the log export) stays as it is, and so does 6, the names and versions of functions.
static void TestOtherBusinesses(void) {
    NSData *route = Frame(0x26, @"{\"destination_name\":\"quince\",\"latitude\":48.2134,\"distance\":48213,\"simulated\":true,\"stops\":[{\"name\":\"quince\",\"lng\":48.2135}]}", [@"quince" dataUsingEncoding:NSUTF8StringEncoding]), *piece = [@"\n\x10quince, a script" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *functions = [@"{\"type\":3,\"capabilities\":[{\"app.aisubtitle.segment\":\"1.4.0.0\"}]}" dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    for (NSArray *x in @[@[@32, route], @[@17, piece], @[@18, piece], @[@8, piece], @[@10, piece], @[@88, route], @[@11, piece], @[@6, functions]])
        TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": x[0], @"payload": x[1], @"msgId": @"m-1"}}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == 8);
    int failures = Differs(@"navigation", r[0][@"value"][@"message"], @{@"businessId": @32, @"msgId": @"m-1", @"payload": @{@"version": @1, @"type": @0x26, @"len": @(route.length), @"data": @{@"$hidden": @"bytes", @"len": @6},
        @"message": @"{\"destination_name\":\"<redacted len=6>\",\"distance\":\"<hidden number>\",\"latitude\":\"<hidden number>\",\"simulated\":\"<hidden number>\",\"stops\":[{\"lng\":\"<hidden number>\",\"name\":\"<redacted len=6>\"}]}"}});
    for (NSUInteger i = 1; i < 5; i++) failures += Differs([NSString stringWithFormat:@"business %@", r[i][@"value"][@"message"][@"businessId"]], r[i][@"value"][@"message"][@"payload"], @{@"$hidden": @"bytes", @"len": @(piece.length)});
    if (!IsFull(r[6][@"value"][@"message"][@"payload"], piece)) { fprintf(stderr, "business 11 not in full\n"); failures++; }
    if (!IsFull(r[7][@"value"][@"message"][@"payload"], functions)) { fprintf(stderr, "business 6 not in full\n"); failures++; }
    NSMutableArray *rest = [r mutableCopy]; [rest removeObjectsInRange:NSMakeRange(6, 2)];
    for (NSString *t in @[@"quince", @"48213", @"48.213", HexOf([@"quince" dataUsingEncoding:NSUTF8StringEncoding]), @"sha256"]) if ([Bodies(rest) containsString:t]) { fprintf(stderr, "in the log: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "other businesses: %d faults\n", failures); abort(); }
}
// Texts that take another way: the main plugin's event channel (captions, proactive AI), the app's log lines on the shared bridge, and the
// monitoring channel, which sends the question along.
// The heading channel (business 88) stays in full both ways, but only a whole message of that channel: motion and compass values, and the
// glasses' own lines about their calibration. Anything else under 88, and such a message under another number, stays hidden.
static NSData *Heading(uint8_t type, NSUInteger length) {
    NSMutableData *d = [NSMutableData dataWithLength:16 + length]; uint8_t *p = d.mutableBytes; memcpy(p, "NV\x01", 3); p[3] = type;
    p[4] = 7; p[8] = 9; p[12] = (uint8_t)length; p[13] = (uint8_t)(length >> 8);
    if (type < 0x80) p[16] = 9; else if (type == 0x85) { p[26] = (uint8_t)(length - 12); for (NSUInteger i = 28; i < d.length; i++) p[i] = 'q'; } else for (NSUInteger i = 16; i < d.length; i++) p[i] = (uint8_t)(i * 7);
    return d;
}
static NSData *Changed(NSData *d, NSUInteger at, uint8_t value) { NSMutableData *m = [d mutableCopy]; ((uint8_t *)m.mutableBytes)[at] = value; return m; }
static void TestHeadingFrames(void) {
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart(); int failures = 0;
    NSString *link = @"com.rayneo/sdk/rayneonet"; NSData *start = Heading(1, 12), *value = Heading(0x83, 39), *line = Heading(0x85, 12 + 140);
    void (^from)(id, id) = ^(id business, id payload) { TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": business, @"deviceId": @"AA:BB:CC:DD:EE:FF", @"payload": payload}})); };
    FlutterMethodCall *(^to)(id, id) = ^(id business, id payload) { FlutterMethodCall *c = Send(payload); c.arguments = @{@"businessId": business, @"payload": payload}; return c; };
    // In full: all seven types of the glasses, and both commands as bytes, as typed bytes and as a list, and on the way that the bridge hook doesn't see.
    NSArray *known = @[Heading(0x81, 12), Heading(0x82, 60), value, Heading(0x84, 255), line, Heading(0x86, 20), Heading(0x87, 102)];
    for (NSData *d in known) from(@88, d);
    for (id d in @[start, Typed(start), Numbers(start), Heading(2, 12)]) (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", to(@88, d), nil);
    TIOWireLogNativeToDart(link, MethodCall(@"rayneonet_sendMessage", @{@"businessId": @88, @"payload": start}));
    // Hidden: a wrong letter, version, type, length, rest or session; what is not of this channel; two numbers that differ; other numbers.
    NSMutableData *longer = [value mutableCopy]; [longer appendBytes:"quince" length:6]; NSMutableData *named = [value mutableCopy]; [named replaceBytesInRange:NSMakeRange(0, 6) withBytes:"quince"];
    NSArray *foreign = @[Changed(value, 0, 'n'), Changed(value, 1, 'M'), Changed(value, 2, 2), Changed(value, 3, 0x88), Changed(value, 3, 0x84), Changed(value, 3, 1), Changed(value, 12, 38), Changed(value, 14, 1), Changed(value, 4, 0), longer, named, [value subdataWithRange:NSMakeRange(0, 54)],
        Changed(line, 26, 141), Changed(start, 20, 1), Changed(start, 3, 3), [value subdataWithRange:NSMakeRange(0, 16)], [@"quince" dataUsingEncoding:NSUTF8StringEncoding], NSData.data];
    for (NSData *d in foreign) from(@88, d);
    NSArray *others = @[@13, @20, @32, @87, @89, @99, @344]; for (NSNumber *n in others) from(n, value);
    TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"messageReceived", @"businessId": @88, @"message": @{@"businessId": @21, @"payload": value}}));
    TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"messageReceived", @"message": @{@"payload": value}}));
    // Beside such a message everything stays as hidden as beside any other.
    TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @88, @"payload": value, @"title": @"quince", @"extra": value}}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); NSUInteger at = 0; assert(r.count == known.count + 5 + foreign.count + others.count + 3);
    for (NSData *d in known) { NSDictionary *m = r[at++][@"value"][@"message"]; if (!IsFull(m[@"payload"], d) || ![m[@"deviceId"] isEqual:Len(17)]) { fprintf(stderr, "heading type %02x not in full\n", ((const uint8_t *)d.bytes)[3]); failures++; } }
    for (NSUInteger i = 0; i < 4; i++) if (!IsFull(r[at++][@"arguments"][@"payload"], i < 3 ? start : Heading(2, 12))) { fprintf(stderr, "heading command %lu not in full\n", (unsigned long)i); failures++; }
    if (!IsFull(r[at++][@"arguments"][@"payload"], start)) { fprintf(stderr, "heading command on the channel not in full\n"); failures++; }
    for (NSUInteger i = 0; i < foreign.count + others.count; i++) failures += Differs([NSString stringWithFormat:@"hidden heading %lu", (unsigned long)i], r[at++][@"value"][@"message"][@"payload"], @{@"$hidden": @"bytes", @"len": @(i < foreign.count ? [foreign[i] length] : value.length)});
    for (NSUInteger i = 0; i < 2; i++) failures += Differs(@"heading, no clear number", r[at++][@"value"][@"message"][@"payload"], @{@"$hidden": @"bytes", @"len": @(value.length)});
    failures += Differs(@"beside a heading value", r[at][@"value"][@"message"][@"extra"], @{@"$hidden": @"bytes", @"len": @(value.length)}); failures += Differs(@"a text beside it", r[at][@"value"][@"message"][@"title"], Len(6)); if (!IsFull(r[at][@"value"][@"message"][@"payload"], value)) failures++;
    for (NSString *t in @[@"quince", HexOf([@"quince" dataUsingEncoding:NSUTF8StringEncoding])]) if ([FileText() containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    // The same the other way round, with 88 inside: in an event, a level deeper, and in the reply to a call with another number. And beside it,
    // the reply to a call with 88, which stays in full.
    Fresh(dir = TempDir(), 0, 0); TIOWireLogStart();
    TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"messageReceived", @"businessId": @21, @"message": @{@"businessId": @88, @"payload": value}}));
    TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"messageReceived", @"businessId": @88, @"payload": value, @"message": @{@"businessId": @21, @"message": @{@"businessId": @88, @"payload": value}}}));
    void (^answer)(id, NSDictionary *) = ^(id business, NSDictionary *reply) { ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", to(business, start), ^(id r) { (void)r; }))(reply); };
    NSArray *replies = @[@{@"businessId": @88, @"payload": value}, @{@"message": @{@"businessId": @88, @"payload": value}}, @{@"businessId": @88, @"message": @{@"payload": value}}];
    for (NSDictionary *reply in replies) answer(@13, reply);
    TIOWireLogDrainForTest(); if ([FileText() containsString:HexOf(value)] || Records(dir).count != 8) { fprintf(stderr, "a heading value where the numbers differ, or %lu records\n", (unsigned long)Records(dir).count); failures++; }
    for (NSDictionary *reply in replies) answer(@88, reply);
    TIOWireLogStop(); TIOWireLogDrainForTest(); if ([FileText() componentsSeparatedByString:HexOf(value)].count != 4) { fprintf(stderr, "replies to a heading command not in full\n"); failures++; }
    if (failures) { fprintf(stderr, "heading frames: %d faults\n", failures); abort(); }
    // Two minutes of a test as the glasses send it: 13 values a second, after every 12 the two long messages, and about one log line a second.
    // The file limits hold with these records as with any other.
    void (^run)(void) = ^{ TIOWireLogStart(); for (int i = 0; i < 1560; i++) { @autoreleasepool { from(@88, value); if (i % 12 == 11) { from(@88, Heading(0x84, 255)); from(@88, Heading(0x87, 102)); from(@88, line); } } } TIOWireLogStop(); TIOWireLogDrainForTest(); };
    NSMutableArray<NSNumber *> *sizes = [NSMutableArray new]; unsigned long long total = 0;
    Fresh(dir = TempDir(), 0, 0); run(); (void)ReadAll(dir, sizes); assert(sizes.count == 1 && Records(dir).count == 1950 && [TIOWireLogStatus()[@"dropped"] isEqual:@0]);
    printf("heading test of two minutes: %.2f MB in the log\n", sizes[0].doubleValue / 1e6); assert(sizes[0].unsignedLongLongValue < 3000000);
    [sizes removeAllObjects]; Fresh(dir = TempDir(), 100000, 400000); run(); (void)ReadAll(dir, sizes);
    for (NSNumber *n in sizes) { assert(n.unsignedLongLongValue <= 100000); total += n.unsignedLongLongValue; } assert(sizes.count > 1 && total <= 400000);
}
// RayNeo's fixed words for why an update stopped stay beside the length of a hidden text; a closed list, whole tokens.
static void TestUpdateStopWords(void) {
    assert([TIOWireLogUpdateStopWords(@"[FotaService] stop reason=start_ack_timeout") isEqual:@[@"start_ack_timeout"]]);
    assert([TIOWireLogUpdateStopWords(@"file_missing:/var/mobile/milk.bin") isEqual:@[@"file_missing"]]);
    assert([TIOWireLogUpdateStopWords(@"api_failed then gray_release_api_failed, api_failed") isEqual:(@[@"api_failed", @"gray_release_api_failed"])]);
    for (NSString *no in @[@"xstart_ack_timeout", @"start_ack_timeout_2", @"Start_Ack_Timeout", @"start ack timeout", @"milk", @"", @"api_failed2"])
        assert(TIOWireLogUpdateStopWords(no).count == 0);
    assert(TIOWireLogUpdateStopWords(nil).count == 0 && TIOWireLogUpdateStopWords((NSString *)@5).count == 0);
    NSString *five = @"ota_page_exit md5_check_failed reconnect_timeout api_failed device_not_connected";
    assert([TIOWireLogUpdateStopWords(five) isEqual:(@[@"ota_page_exit", @"md5_check_failed", @"reconnect_timeout", @"api_failed"])]);
    NSString *longLine = [[@"" stringByPaddingToLength:16385 withString:@"milk " startingAtIndex:0] stringByAppendingString:@" start_ack_timeout"];
    assert(TIOWireLogUpdateStopWords(longLine).count == 0);   // a long text is not searched
    // Through the recorder: a native log line and the app's own log lines keep the words, and nothing else of the line.
    NSString *line = @"[FotaService] transfer stopped: start_ack_timeout, file_missing:/var/mobile/milk_receipt.bin by Paris";
    NSString *app = @"[OTA] cancel ota_page_exit for Paris";
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    TIOWireLogNativeToDart(@"rayneo_native_common/logging", MethodCall(@"onNativeLog", @{@"level": @"warn", @"tag": @"FotaService", @"message": line, @"timestampMillis": @5}));
    void (^handler)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/sdk", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(nil); });
    handler(MethodCall(@"appendPluginLogs", @{@"logs": @[@{@"timestampMs": @6, @"level": @"INFO", @"source": @"flutter", @"message": app}, @{@"timestampMs": @7, @"level": @"INFO", @"source": @"flutter", @"message": @"buy milk"}, @{@"timestampMs": @8, @"level": @"INFO", @"source": @"flutter", @"message": @"verify: reconnect_timeout after Paris"}]}), ^(__unused NSData *d) {});
    // A text that only looks like the mark, with a word from outside the list, is a text like any other.
    TIOWireLogNativeToDart(@"rayneo_native_common/logging", MethodCall(@"onNativeLog", @{@"message": @"<redacted len=4 stop=milk>"}));
    TIOWireLogNativeToDart(@"rayneo_native_common/logging", MethodCall(@"onNativeLog", @{@"message": @"<redacted len=4 stop=api_failed>"}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSMutableArray<NSDictionary *> *r = [NSMutableArray new];
    for (NSDictionary *x in Records(dir)) if (![x[@"dir"] isEqual:@"d2n.result"]) [r addObject:x];   // the handler's empty reply
    assert(r.count == 4);
    int failures = Differs(@"native log line", r[0][@"arguments"], @{@"level": @"warn", @"tag": @"FotaService", @"message": [NSString stringWithFormat:@"<redacted len=%lu stop=start_ack_timeout,file_missing>", (unsigned long)line.length], @"timestampMillis": @5});
    failures += Differs(@"app log lines", r[1][@"arguments"], @{@"logs": @[@{@"timestampMs": @6, @"level": @"INFO", @"source": @"flutter", @"message": [NSString stringWithFormat:@"<redacted len=%lu stop=ota_page_exit>", (unsigned long)app.length]},
                                                                         @{@"timestampMs": @7, @"level": @"INFO", @"source": @"flutter", @"message": Len(8)},
                                                                         @{@"timestampMs": @8, @"level": @"INFO", @"source": @"flutter", @"message": @"<redacted len=37 stop=reconnect_timeout>"}]});
    failures += Differs(@"look-alike mark", r[2][@"arguments"], @{@"message": Len(26)});
    failures += Differs(@"mark of the list", r[3][@"arguments"], @{@"message": @"<redacted len=4 stop=api_failed>"});
    NSString *file = FileText();
    for (NSString *t in @[@"Paris", @"milk", @"receipt", @"/var/mobile", @"transfer stopped", @"[OTA]"]) if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "update-stop words: %d faults\n", failures); abort(); }
}
static void TestTextOtherWays(void) {
    NSString *events = @"com.rayneo/sdk/vad_status", *said = @"remind me to buy milk", *line = @"[VA_EVENT_RECEIVED] IntentRaisedEvent | query=remind me to buy milk params={task: milk}";
    NSDictionary *logs = @{@"logs": @[@{@"timestampMs": @5, @"level": @"INFO", @"source": @"flutter", @"message": line, @"errorText": @"milk", @"stackTraceText": NSNull.null}]};
    NSDictionary *logsShown = @{@"logs": @[@{@"timestampMs": @5, @"level": @"INFO", @"source": @"flutter", @"message": Len(line.length), @"errorText": Len(4), @"stackTraceText": NSNull.null}]};
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    // 0 to 2: a caption with its translation, a question and a hint.
    TIOWireLogNativeToDart(events, Envelope(@{@"type": @"cc", @"event": @"translate", @"data": @{@"text": said, @"translationText": @"Milch kaufen", @"role": @"guest", @"roundId": @"r1", @"finished": @YES}}));
    TIOWireLogNativeToDart(events, Envelope(@{@"type": @"proactiveAi", @"event": @"onAsrResult", @"data": @{@"text": said, @"taskId": @"t1", @"isFinish": @NO}}));
    TIOWireLogNativeToDart(events, Envelope(@{@"type": @"proactiveAi", @"event": @"onProactiveHint", @"data": @{@"text": @"{\"question\":\"buy milk\",\"answer\":\"Yes\"}", @"taskId": @"t1"}}));
    // 3 and 4: log lines as the app sends them, through the bridge, with the reply. An object the recorder does not read keeps its class; the
    // same name in the traffic does not count. 5 and 6: through a handler, where the reply is written first.
    FlutterMethodCall *append = [FlutterMethodCall new]; append.method = @"appendPluginLogs"; append.arguments = logs;
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", append, ^(__unused id v) {}))(@{@"unread": [Poison new], @"made": @{@"$class": @"milk", @"$unread": @YES}});
    void (^handler)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/sdk", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(@"milk")); });
    handler(MethodCall(@"appendPluginLogs", logs), ^(__unused NSData *d) {});
    // 7 and 8: the monitoring channel, by size.
    NSData *report = MethodCall(@"logEvent", @{@"name": @"va_query", @"group": @"voice_assistant", @"attributes": @{@"query": said, @"query_length": @21}});
    void (^monitor)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"venus/arms_rum", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(said)); });
    monitor(report, ^(__unused NSData *d) {});
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == 9);
    int failures = Differs(@"caption", r[0][@"value"], @{@"type": @"cc", @"event": @"translate", @"data": @{@"text": Len(21), @"translationText": Len(12), @"role": @"guest", @"roundId": @"r1", @"finished": @YES}});
    failures += Differs(@"question", r[1][@"value"], @{@"type": @"proactiveAi", @"event": @"onAsrResult", @"data": @{@"text": Len(21), @"taskId": @"t1", @"isFinish": @NO}});
    failures += Differs(@"hint", r[2][@"value"], @{@"type": @"proactiveAi", @"event": @"onProactiveHint", @"data": @{@"text": @"{\"answer\":\"<redacted len=3>\",\"question\":\"<redacted len=8>\"}", @"taskId": @"t1"}});
    failures += Differs(@"log lines, bridge", Steady(r[3]), @{@"dir": @"d2n.call", @"channel": @"com.rayneo/sdk", @"method": @"appendPluginLogs", @"arguments": logsShown});
    failures += Differs(@"log lines, bridge reply", r[4][@"value"], @{@"unread": @{@"$class": @"Poison", @"$unread": @YES}, @"made": @{Len(6): Len(4), Len(7): @YES}});
    failures += Differs(@"log lines, handler reply", r[5][@"value"], Len(4));
    failures += Differs(@"log lines, handler", Steady(r[6]), @{@"dir": @"d2n.call", @"channel": @"com.rayneo/sdk", @"codec": @"methodCall", @"method": @"appendPluginLogs", @"arguments": logsShown});
    failures += Differs(@"monitoring", Steady(r[8]), @{@"dir": @"d2n.call", @"channel": @"venus/arms_rum", @"method": @"logEvent", @"opaque": @YES, @"bytes": @(report.length)});
    NSString *file = FileText();
    for (NSString *t in @[@"milk", @"Milch", @"remind"]) if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "text by other ways: %d faults\n", failures); abort(); }
}
// Places, routes, rides and movement. A message whose codec has types of its own (pigeon) is its length on every channel: its first bytes
// are the position. Made-up names and numbers.
static NSData *OwnType(NSArray *values) {   // a list of one object of type 0x81, whose fields are a list
    NSMutableData *d = [NSMutableData dataWithBytes:"\x0c\x01\x81" length:3]; PutValue(d, values); return d;
}
static void TestPlaces(void) {
    NSString *map = @"rayneo_native_map_plugin", *pigeon = @"dev.flutter.pigeon.rayneo_native_map_plugin.LocationFlutterApi.onLocationWithSession";
    NSData *position = OwnType(@[@48.213482, @16.482134, @12.5]), *ride = OwnType(@[@"taxi", @1, @"{\"licensePlate\":\"quince\"}"]), *walk = OwnType(@[@"walking", @90]);
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    // 0 to 4: position, ride and activity, the same on a channel nobody knows, and a channel of the resource manager, which is no text traffic.
    NSArray *own = @[@[pigeon, position], @[@"dev.flutter.pigeon.rayneo_amap_link_plugin.AmapLinkFlutterApi.onBusinessMessage", ride], @[@"dev.flutter.pigeon.rayneo_activity_recognition_plugin.ActivityRecognitionFlutterApiV2.onActivityEvent", walk],
                     @[@"dev.flutter.pigeon.rayneo_later_plugin.Api.call", position], @[@"dev.flutter.pigeon.rayneo_resource_manager.ResourceManagerFlutterApi.onDownloadStart", ride]];
    for (NSArray *x in own) TIOWireLogNativeToDart(x[0], x[1]);
    // 5: the reply to getCurrentLocation.
    void (^ask)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"dev.flutter.pigeon.rayneo_native_map_plugin.LocationHostApi.getCurrentLocation", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(position); });
    ask([NSData dataWithBytes:"\x0c\x00" length:2], ^(__unused NSData *d) {});
    // 7 to 10: a search, a view's pins, the guidance bytes, the start of proactive AI, the volume keys.
    TIOWireLogNativeToDart(map, MethodCall(@"searchPoi", @{@"keyword": @"quince", @"cityName": @"quince", @"limit": @20, @"mode": @"walk"}));
    TIOWireLogNativeToDart(@"rayneo_native_map_view_3", MethodCall(@"setPins", @{@"pins": @[@{@"title": @"quince", @"subtitle": @"quince", @"index": @1}]}));
    TIOWireLogNativeToDart(@"rayneo_native_map_plugin/navigation_pb", Envelope(@{@"data": [@"quince street" dataUsingEncoding:NSUTF8StringEncoding], @"dataType": @2, @"pointCount": @9}));
    TIOWireLogNativeToDart(@"rayneo_venus_sdk_plugin", MethodCall(@"startProactiveAi", @{@"userName": @"quince", @"deviceName": @"quince", @"taskId": @"t-1", @"languageCode": @"en", @"isStream": @YES}));
    TIOWireLogNativeToDart(@"venus/volume_key", MethodCall(@"setEnabled", @{@"enabled": @YES, @"manuscriptTitle": @"quince"}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == 12);
    int failures = 0;
    for (NSUInteger i = 0; i < own.count; i++) failures += Differs(own[i][0], Steady(r[i]), @{@"dir": @"n2d.message", @"channel": own[i][0], @"codec": @"raw", @"data": @{@"$hidden": @"bytes", @"len": @([(NSData *)own[i][1] length])}});
    failures += Differs(@"position as a reply", r[5][@"data"], @{@"$hidden": @"bytes", @"len": @(position.length)});
    failures += Differs(@"search", r[7][@"arguments"], @{@"keyword": Len(6), @"cityName": Len(6), @"limit": @20, @"mode": @"walk"});
    failures += Differs(@"pins", r[8][@"arguments"], @{@"pins": @[@{@"title": Len(6), @"subtitle": Len(6), @"index": @1}]});
    failures += Differs(@"guidance", r[9][@"value"], @{@"data": @{@"$hidden": @"bytes", @"len": @13}, @"dataType": @2, @"pointCount": @9});
    failures += Differs(@"proactive AI", r[10][@"arguments"], @{@"userName": Len(6), @"deviceName": Len(6), @"taskId": @"t-1", @"languageCode": @"en", @"isStream": @YES});
    failures += Differs(@"volume keys", r[11][@"arguments"], @{@"enabled": @YES, @"manuscriptTitle": Len(6)});
    NSString *file = FileText(); NSMutableData *number = [NSMutableData new]; PutValue(number, @[@48.213482]);
    for (NSString *t in @[@"quince", @"walking", HexOf([@"quince" dataUsingEncoding:NSUTF8StringEncoding]), [HexOf(number) substringFromIndex:number.length * 2 - 16], @"sha256", @"$hex"]) if ([file containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "places: %d faults\n", failures); abort(); }
}
// Names whose value is about the user, on traffic that is recorded with its texts and on text traffic: the position, the lens prescription,
// the user's name, the names of devices and files. What stands beside them stays.
static void TestPrivateNames(void) {
    NSDictionary *record = @{@"name": @"quince", @"deviceType": @6, @"bleState": @"clientReady", @"prescription": @{@"right": @-4.8213, @"pd": @48.213}, @"deviceName": @"quince"};
    NSDictionary *recordShown = @{@"name": Len(6), @"deviceType": @6, @"bleState": @"clientReady", @"prescription": Len(2), @"deviceName": Len(6)};
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_getConnectedDevices"; call.arguments = @{};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) {}))(@[record]);                                                                          // 0, 1
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"bleStateChanged", @"device": record, @"peer": @{@"name": @"quince"}, @"devices": @[@{@"name": @"quince"}], @"name": @"kept"}));   // 2
    // 3: plain traffic. A direction beside a position is the user's, a speed alone is a setting. A map of places would be one, too.
    TIOWireLogNativeToDart(@"venus/background_runtime", Envelope(@{@"centerLatitude": @48.213, @"lon": @48.213, @"lat": @"48.213", @"heading": @48.213, @"coordinate": @{@"x": @48.213}, @"userName": @"quince", @"user_nick_name": @"quince", @"latencyMs": @12, @"platform": @"ios", @"player": @{@"speed": @2}}));
    // 4 and 5: text traffic, where a number with a name stays, but not a position or a speed.
    TIOWireLogNativeToDart(@"rayneo_venus_sdk_plugin", MethodCall(@"startProactiveAi", @{@"latitude": @48.213, @"longitude": @48.213, @"taskId": @"t-1", @"round": @3}));
    TIOWireLogNativeToDart(@"rayneo_native_map_plugin", MethodCall(@"feedAmapNavigationLocation", @{@"location": @{@"latitude": @48.213, @"altitude": @48.213, @"speed": @48.213, @"bearing": @48.213, @"latitudeDelta": @48.213}, @"currentSpeed": @48.213, @"distance": @120, @"errorCode": @0, @"path": @[@[@48.213, @48.213]]}));
    // 6 and 7: files. The folder, the ending and an id stay. 8 to 15: our own files keep their names, a name that only begins like one doesn't.
    FlutterMethodCall *file = [FlutterMethodCall new]; file.method = @"rayneonet_sendFile"; file.arguments = @{@"filePath": @"/Documents/scripts/quince speech.txt", @"fileName": @"quince.private", @"taskId": @"t"};
    (void)TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", file, ^(__unused id v) {});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"fileShareSuccess", @"fileName": @"11111111-2222-3333-4444-555555555555.txt", @"filePath": @"/tmp/quince"}));
    NSArray<NSString *> *ours = @[@"turbo-diagnostics.tdg", @"turbo-focus.tfp", @"turbo-music.tmu", @"turbo-navigation.tnv", @"turbo-display.tdp", @"turbo-app.tax", @"turbo-photo.timg"];
    for (NSString *n in [ours arrayByAddingObject:@"turbo-music.tmu.quince"]) TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"fileShareSuccess", @"fileName": n, @"filePath": [@"/tmp/" stringByAppendingString:n]}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == 16);
    NSString *no = @"<hidden number>";
    int failures = Differs(@"list of devices", r[1][@"value"], @[recordShown]);
    failures += Differs(@"event with a device", r[2][@"value"], @{@"eventType": @"bleStateChanged", @"device": recordShown, @"peer": @{@"name": Len(6)}, @"devices": @[@{@"name": Len(6)}], @"name": @"kept"});
    failures += Differs(@"plain traffic", r[3][@"value"], @{@"centerLatitude": no, @"lon": no, @"lat": Len(6), @"heading": no, @"coordinate": Len(1), @"userName": Len(6), @"user_nick_name": Len(6), @"latencyMs": @12, @"platform": @"ios", @"player": @{@"speed": @2}});
    failures += Differs(@"proactive AI", r[4][@"arguments"], @{@"latitude": no, @"longitude": no, @"taskId": @"t-1", @"round": @3});
    failures += Differs(@"map", r[5][@"arguments"], @{@"location": @{@"latitude": no, @"altitude": no, @"speed": no, @"bearing": no, @"latitudeDelta": no}, @"currentSpeed": no, @"distance": @120, @"errorCode": @0, @"path": @[@{@"$hidden": @"numbers", @"len": @2}]});
    failures += Differs(@"file sent", r[6][@"arguments"], @{@"filePath": @"/Documents/scripts/<redacted len=17>.txt", @"fileName": Len(14), @"taskId": @"t"});
    failures += Differs(@"file received", r[7][@"value"], @{@"eventType": @"fileShareSuccess", @"fileName": @"11111111-2222-3333-4444-555555555555.txt", @"filePath": @"/tmp/<redacted len=6>"});
    for (NSUInteger i = 0; i < ours.count; i++) failures += Differs(@"our own file", r[8 + i][@"value"], @{@"eventType": @"fileShareSuccess", @"fileName": ours[i], @"filePath": [@"/tmp/" stringByAppendingString:ours[i]]});
    failures += Differs(@"not our own file", r[15][@"value"], @{@"eventType": @"fileShareSuccess", @"fileName": Len(22), @"filePath": @"/tmp/<redacted len=22>"});
    NSString *all = Bodies(r);
    for (NSString *t in @[@"quince", @"48.213", @"4.8213", @"private"]) if ([all containsString:t]) { fprintf(stderr, "in the file: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "private names: %d faults\n", failures); abort(); }
}
// Two events of the link that hold more than its state, and messages whose numbers differ or are missing. Made-up words.
static void TestLinkMessages(void) {
    // The report on a web request that the glasses made through the phone (both RayNeo AI versions), as a map and as JSON in a text.
    NSDictionary *request = @{@"requestId": @"r-1", @"requestMsgId": @"12345", @"method": @"GET", @"targetHost": @"quince.example", @"targetPath": @"/geo/quince", @"success": @NO, @"failureStage": @"BRIDGE_RECEIVE", @"failureReason": @"MISSING_PAYLOAD", @"exceptionType": @"TimeoutException",
        @"exceptionMessage": @"Timeout [url=https://quince.example/?q=quince]", @"nativeErrorDomain": @"NSURLErrorDomain", @"nativeErrorCode": @"-1001", @"proxyErrorCode": @"10504", @"bridgeFailureStage": @"NONE", @"bridgeFailureReason": @"NO_DEVICE", @"bridge_failure_reason": @"two words", @"bridgeExceptionType": @"RNError", @"bridgeExceptionMessage": @"quince", @"deliveryStatus": @"UNAVAILABLE", @"httpStatusCode": @504, @"phoneTotalDurationMs": @48213};
    NSMutableDictionary *requestShown = [request mutableCopy];
    requestShown[@"targetHost"] = Len(14); requestShown[@"targetPath"] = Len(11); requestShown[@"exceptionMessage"] = Len(46); requestShown[@"bridge_failure_reason"] = Len(9); requestShown[@"bridgeExceptionMessage"] = Len(6);
    NSString *(^json)(NSDictionary *) = ^NSString *(NSDictionary *d) { return [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingSortedKeys error:nil] encoding:NSUTF8StringEncoding]; };
    NSString *link = @"com.rayneo/sdk/rayneonet", *word = @"quince";
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    for (id properties in @[request, json(request)]) TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"onRNAnalyticsEvent", @"eventId": @"netproxy_http_request_finished", @"properties": properties}));   // 0, 1
    // 2 to 8: a failed file. What stands in quotation marks is its length; the apostrophe is none. 8: another event keeps its sentence.
    NSArray<NSArray<NSString *> *> *sentences = @[@[@"The file \u201cquince.txt\u201d couldn\u2019t be opened.", @"The file \u201c<redacted len=10>\u201d couldn\u2019t be opened."], @[@"no \"quince\" or \"quince 2\" here", @"no \"<redacted len=20>\" here"],
        @[@"\u672a\u80fd\u6253\u5f00\u300cquince\u300d\u3002", @"\u672a\u80fd\u6253\u5f00\u300c<redacted len=6>\u300d\u3002"], @[@"\u2018quince\u2019 is gone", @"\u2018<redacted len=6>\u2019 is gone"], @[@"lost \u201equince", @"lost \u201e<redacted len=6>"], @[@"The link couldn\u2019t be used (RNError 3).", @"The link couldn\u2019t be used (RNError 3)."]];
    for (NSArray *x in sentences) TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"fileShareFailed", @"role": @"sender", @"taskId": @"t-1", @"error": @{@"message": x[0]}}));
    TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"bleStateChanged", @"error": @{@"message": @"state \"off\""}}));
    // 9 to 14: the call has one number, the map inside it or the reply another; then as it should be, with the same number or none inside.
    NSData *mail = Frame(1, @"{\"title\":\"quince\"}", nil), *version = Frame(1, @"{}", nil);
    NSDictionary *mailShown = @{@"version": @1, @"type": @1, @"len": @(mail.length), @"message": @"{\"title\":\"<redacted len=6>\"}"};
    FlutterMethodCall *mixed = Send(version); mixed.arguments = @{@"businessId": @9, @"payload": mail, @"message": @{@"businessId": @21, @"payload": mail, @"title": word}};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", mixed, ^(__unused id v) {}))(@{@"payload": mail});
    FlutterMethodCall *asked = Send(version); asked.arguments = @{@"businessId": @9, @"payload": version};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", asked, ^(__unused id v) {}))(@{@"businessId": @21, @"payload": mail, @"title": word});
    FlutterMethodCall *same = Send(version); same.arguments = @{@"businessId": @9, @"message": @{@"businessId": @9, @"payload": version}};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", same, ^(__unused id v) {}))(@{@"payload": version});
    // 15 to 18: a reply that the bridge hook didn't record is judged by the number of its call, too. The reply is written first.
    for (NSNumber *business in @[@21, @9]) {
        void (^h)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/sdk", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(@{@"ok": @YES, @"result": @"quince", @"message": @"sent"})); });
        h(MethodCall(@"rayneonet_sendMessage", @{@"businessId": business, @"payload": business.intValue == 21 ? mail : version}), ^(__unused NSData *d) {});
    }
    // 19 and 20: bytes that look like a piece of firmware, in a text channel and without a number: neither their name nor a digest.
    NSData *piece = UpdateFrame(1, @"{\"Name\":\"quince\",\"Start\":3}", [word dataUsingEncoding:NSUTF8StringEncoding]);
    TIOWireLogNativeToDart(@"rayneo_venus_sdk_plugin/ask_ai_events", Envelope(@{@"blob": piece}));
    TIOWireLogNativeToDart(link, Envelope(@{@"eventType": @"messageReceived", @"message": @{@"payload": piece}}));
    // 21 and 22: a reply can't turn the call's frame into device traffic.
    FlutterMethodCall *sent = Send(mail); sent.arguments = @{@"businessId": @21, @"payload": mail};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", sent, ^(__unused id v) {}))(@{@"businessId": @9, @"payload": mail});
    // 23 to 27: a report nobody knows, the known one with the number of a frame (navigation, launcher), and one as the answer to a mail.
    NSDictionary *(^report)(NSDictionary *) = ^NSDictionary *(NSDictionary *more) { NSMutableDictionary *m = [@{@"eventType": @"onRNAnalyticsEvent", @"eventId": @"netproxy_http_request_finished", @"errorMessage": word, @"errorCode": @3, @"phoneTotalDurationMs": @4821} mutableCopy]; [m addEntriesFromDictionary:more]; return m; };
    NSData *turn = Frame(1, @"{\"code\":4821}", nil);
    TIOWireLogNativeToDart(link, Envelope(report(@{@"eventId": @"glasses_other"})));
    TIOWireLogNativeToDart(link, Envelope(report(@{@"businessId": @32, @"payload": turn})));
    TIOWireLogNativeToDart(link, Envelope(report(@{@"message": @{@"businessId": @15, @"payload": mail}})));
    sent.arguments = @{@"businessId": @21, @"payload": mail};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", sent, ^(__unused id v) {}))(report(@{}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == 28);
    int failures = Differs(@"web request", r[0][@"value"], @{@"eventType": @"onRNAnalyticsEvent", @"eventId": @"netproxy_http_request_finished", @"properties": requestShown});
    failures += Differs(@"web request, JSON", r[1][@"value"][@"properties"], json(requestShown));
    for (NSUInteger i = 0; i < sentences.count; i++) failures += Differs(sentences[i][0], r[2 + i][@"value"][@"error"][@"message"], sentences[i][1]);
    failures += Differs(@"another event", r[8][@"value"][@"error"][@"message"], @"state \"off\"");
    failures += Differs(@"two numbers in a call", r[9][@"arguments"], @{@"businessId": @9, @"payload": mailShown, @"message": @{@"businessId": @21, @"payload": mailShown, @"title": Len(6)}});
    failures += Differs(@"its reply", r[10][@"value"], @{@"payload": mailShown});
    if (!IsFull(r[11][@"arguments"][@"payload"], version)) { fprintf(stderr, "device call not in full\n"); failures++; }
    failures += Differs(@"reply with another number", r[12][@"value"], @{@"businessId": @21, @"payload": mailShown, @"title": Len(6)});
    if (!IsFull(r[13][@"arguments"][@"message"][@"payload"], version) || !IsFull(r[14][@"value"][@"payload"], version)) { fprintf(stderr, "device frames with one number not in full\n"); failures++; }
    failures += Differs(@"other path, reply to a mail", r[15][@"value"], @{@"ok": @YES, @"result": Len(6), @"message": @"sent"});
    failures += Differs(@"other path, reply to an update", r[17][@"value"], @{@"ok": @YES, @"result": word, @"message": @"sent"});
    NSDictionary *form = @{@"$update": @1, @"len": @(piece.length)};
    failures += Differs(@"piece, text channel", r[19][@"value"][@"blob"], form);
    failures += Differs(@"piece without a number", r[20][@"value"][@"message"][@"payload"], form);
    failures += Differs(@"reply that says update", r[22][@"value"], @{@"businessId": @9, @"payload": mailShown});
    NSString *no = @"<hidden number>";
    NSDictionary *codes = report(@{@"errorMessage": Len(6), @"phoneTotalDurationMs": no});
    NSMutableDictionary *other = [codes mutableCopy], *launcher = [codes mutableCopy]; other[@"eventId"] = @"glasses_other"; launcher[@"message"] = @{@"businessId": @15, @"payload": mailShown};
    failures += Differs(@"a report nobody knows", r[23][@"value"], other);
    failures += Differs(@"a report with a navigation number", r[24][@"value"], (@{@"eventType": Len(18), @"eventId": Len(30), @"errorMessage": Len(6), @"errorCode": no, @"phoneTotalDurationMs": no, @"businessId": no, @"payload": @{@"version": @1, @"type": @1, @"len": @(turn.length), @"message": @"{\"code\":\"<hidden number>\"}"}}));
    failures += Differs(@"a report with a launcher number", r[25][@"value"], launcher);
    failures += Differs(@"a report as the answer to a mail", r[27][@"value"], codes);
    NSMutableArray *rest = [r mutableCopy]; [rest removeObjectAtIndex:17];
    for (NSString *t in @[word, HexOf([word dataUsingEncoding:NSUTF8StringEncoding]), SHA([word dataUsingEncoding:NSUTF8StringEncoding]), SHA(piece)]) if ([[rest description] containsString:t]) { fprintf(stderr, "in the log: %s\n", t.UTF8String); failures++; }
    if (failures) { fprintf(stderr, "messages of the link: %d faults\n", failures); abort(); }
}
// The same fields on traffic that carries no texts are written as before.
static void TestOtherTrafficUnchanged(void) {
    NSString *channel = @"venus/background_runtime";
    NSDictionary *value = @{@"eventType": @"route", @"text": @"plain words stay", @"answer": @"Yes", @"list": @[@1, @2, @3, @4, @5], @"two words": @"a b", @"json": @"{\"a\": 1, \"b\" : \"c d\"}"};
    NSData *bytes = [@"plain" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary *sent = [value mutableCopy], *shown = [value mutableCopy];
    sent[@"blob"] = bytes; shown[@"blob"] = @{@"$hex": HexOf(bytes), @"len": @5, @"sha256": SHA(bytes), @"kind": @"bytes"};
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    TIOWireLogNativeToDart(channel, Envelope(sent));
    void (^h)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/sdk", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(sent)); });
    h(MethodCall(@"rayneonet_connect", sent), ^(__unused NSData *d) {});
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendFile"; call.arguments = sent;
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) {}))(sent);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == 5);
    int failures = Differs(@"event", Steady(r[0]), @{@"dir": @"n2d.message", @"channel": channel, @"codec": @"envelope", @"eventType": @"route", @"value": shown});
    failures += Differs(@"reply", Steady(r[1]), @{@"dir": @"d2n.result", @"channel": @"com.rayneo/sdk", @"codec": @"envelope", @"eventType": @"route", @"value": shown});
    failures += Differs(@"call", Steady(r[2]), @{@"dir": @"d2n.call", @"channel": @"com.rayneo/sdk", @"codec": @"methodCall", @"method": @"rayneonet_connect", @"arguments": shown});
    failures += Differs(@"bridge call", Steady(r[3]), @{@"dir": @"d2n.call", @"channel": @"com.rayneo/sdk", @"method": @"rayneonet_sendFile", @"arguments": shown});
    failures += Differs(@"bridge reply", Steady(r[4]), @{@"dir": @"d2n.result", @"channel": @"com.rayneo/sdk", @"method": @"rayneonet_sendFile", @"value": shown});
    if (failures) abort();
}

// The hook's off-main sendFile hop (TIOMethodHookHopToMain): a call made on a background queue re-enters on
// main, the stock result block runs once and the recorder records the call and its result once, on main.
static void TestMainThreadHop(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    __block int stockCalls = 0, entries = 0, hops = 0;
    id stock = ^(__unused id v) { stockCalls++; };
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendFile"; call.arguments = @{@"path": @"/a"};
    __block void (^hook)(id, id);
    hook = ^(id c, id r) { // the first stages of MethodHook, in its order
        entries++;
        NSString *channel = TIOWireLogClaimBridgeCall();
        if (TIOMethodHookHopToMain(c, ^{ hook(c, r); })) { hops++; return; }
        assert(NSThread.isMainThread);
        id wrapped = TIOWireLogWrapBridgeResult(channel, c, r);
        ((void (^)(id))wrapped)(@{@"success": @YES});
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ hook(call, stock); });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (stockCalls == 0 && deadline.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    hook = nil;
    // Other methods never hop, even off main.
    FlutterMethodCall *other = [FlutterMethodCall new]; other.method = @"rayneonet_sendMessage";
    __block BOOL otherHopped = YES;
    dispatch_sync(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ otherHopped = TIOMethodHookHopToMain(other, ^{ assert(!"hopped"); }); });
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *r = Records(dir);
    assert(stockCalls == 1 && entries == 2 && hops == 1 && !otherHopped);
    assert(r.count == 2 && [r[0][@"dir"] isEqualToString:@"d2n.call"] && [r[1][@"dir"] isEqualToString:@"d2n.result"]);
    assert([r[0][@"thread"] isEqualToString:@"main"] && [r[1][@"callSeq"] isEqual:r[0][@"seq"]]);
}

// Glasses protocol frames are recorded in full; the same bytes anywhere else keep only head + SHA-256 + len.
static NSData *Bytes300(void) { NSMutableData *d = [NSMutableData dataWithLength:300]; for (int i = 0; i < 300; i++) ((uint8_t *)d.mutableBytes)[i] = (uint8_t)(i * 7 + 1); return d; }
static NSString *HexOf(NSData *d) { NSMutableString *s = [NSMutableString new]; const uint8_t *p = d.bytes; for (NSUInteger i = 0; i < d.length; i++) [s appendFormat:@"%02x", p[i]]; return s; }
static void AppendVar(NSMutableData *d, uint64_t v) { do { uint8_t b = v & 127; v >>= 7; if (v) b |= 128; [d appendBytes:&b length:1]; } while (v); }
// An update message (business 9) as the app and the glasses build it: 1 version, 2 type, 3 JSON, 4 file bytes.
static NSData *UpdateFrame(unsigned type, NSString *json, NSData *file) {
    NSMutableData *d = [NSMutableData new]; NSData *j = [json dataUsingEncoding:NSUTF8StringEncoding];
    AppendVar(d, 8); AppendVar(d, 1); AppendVar(d, 16); AppendVar(d, type);
    if (j) { AppendVar(d, 26); AppendVar(d, j.length); [d appendData:j]; }
    if (file) { AppendVar(d, 34); AppendVar(d, file.length); [d appendData:file]; }
    return d;
}
// Type 6, the list of files (made up), longer than 254 bytes.
static NSData *ListFrame(void) {
    NSMutableArray *a = [NSMutableArray new]; for (int i = 0; i < 8; i++) [a addObject:[NSString stringWithFormat:@"{\"name\":\"made-up-%d.bin\",\"size\":%d}", i, 1000 + i]];
    return UpdateFrame(6, [NSString stringWithFormat:@"[%@]", [a componentsJoinedByString:@","]], nil);
}
static BOOL IsFull(NSDictionary *b, NSData *d) { return [b[@"$hex"] isEqualToString:HexOf(d)] && [b[@"len"] isEqual:@(d.length)] && !b[@"truncated"] && [b[@"sha256"] isEqualToString:SHA(d)]; }
static BOOL IsHead(NSDictionary *b, NSData *d) { return [b[@"$hex"] isEqualToString:HexOf([d subdataWithRange:NSMakeRange(0, 32)])] && [b[@"len"] isEqual:@(d.length)] && [b[@"truncated"] boolValue] && [b[@"sha256"] isEqualToString:SHA(d)]; }
static void TestProtocolBytes(void) {
    NSData *frame = ListFrame();
    assert(TIOWireLogIsProtocolCall(@"com.rayneo/sdk", @"rayneonet_sendMessage") && !TIOWireLogIsProtocolCall(@"com.rayneo/sdk", @"rayneonet_sendFile"));
    assert(!TIOWireLogIsProtocolCall(@"com.example/sdk", @"rayneonet_sendMessage") && !TIOWireLogIsProtocolCall(@"rayneo/account/login", @"rayneonet_sendMessage"));
    assert(TIOWireLogIsProtocolEventChannel(@"com.rayneo/sdk/rayneonet") && !TIOWireLogIsProtocolEventChannel(@"rayneo_venus_sdk_plugin/asr"));
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    // 1. A business-9 sendMessage with the list of files as payload, and its reply with the same data field: in full.
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendMessage";
    call.arguments = @{@"businessId": @9, @"deviceId": @"AA:BB:CC:DD:EE:FF", @"payload": frame};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) {}))(@{@"success": @YES, @"data": frame, @"blob": frame});
    // 2. A Uint8List payload (typed data) on the same call: in full, with its kind.
    FlutterStandardTypedData *typed = [FlutterStandardTypedData new]; typed.data = frame; typed.type = 0;
    FlutterMethodCall *typedCall = [FlutterMethodCall new]; typedCall.method = @"rayneonet_sendMessage"; typedCall.arguments = @{@"businessId": @9, @"payload": typed};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", typedCall, ^(__unused id v) {}))(nil);
    // 3. The same bytes in another method on the bridge: head + hash.
    FlutterMethodCall *other = [FlutterMethodCall new]; other.method = @"rayneonet_sendFile"; other.arguments = @{@"payload": frame};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", other, ^(__unused id v) {}))(nil);
    // 4. A receive event on the rayneonet channel: the frame in full. The same event on another channel: head.
    NSData *event = Envelope(@{@"eventType": @"messageReceived", @"message": @{@"businessId": @9, @"deviceId": @"AA:BB:CC:DD:EE:FF", @"payload": frame, @"note": @"Documents/user_77/x"}});
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", event);
    TIOWireLogNativeToDart(@"rayneo_resource_manager", event);
    // 5. An undecodable 300-byte buffer on the rayneonet channel: it could be any frame, so its length alone.
    NSMutableData *garbage = [frame mutableCopy]; ((uint8_t *)garbage.mutableBytes)[0] = 0xfe;
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", garbage);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray *r = Records(dir);
    assert(r.count == 9);
    assert(IsFull(r[0][@"arguments"][@"payload"], frame) && [r[0][@"arguments"][@"deviceId"] isEqualToString:@"<redacted len=17>"]);
    assert(IsFull(r[1][@"value"][@"data"], frame) && IsHead(r[1][@"value"][@"blob"], frame));
    assert(IsFull(r[2][@"arguments"][@"payload"], frame) && [r[2][@"arguments"][@"payload"][@"kind"] isEqualToString:@"typed:uint8"]);
    assert(IsHead(r[4][@"arguments"][@"payload"], frame));
    assert(IsFull(r[6][@"value"][@"message"][@"payload"], frame) && [r[6][@"value"][@"message"][@"note"] isEqualToString:@"Documents/user_<n>/x"]);
    assert([r[6][@"value"][@"message"][@"deviceId"] isEqualToString:@"<redacted len=17>"]);
    assert(IsHead(r[7][@"value"][@"message"][@"payload"], frame));
    assert([r[8][@"codec"] isEqualToString:@"raw"] && [r[8][@"data"] isEqual:(@{@"$hidden": @"bytes", @"len": @(garbage.length)})]);
}

// ---- lock records: a "set PIN" is logged as its kind, request number and length, wherever it turns up ----
static NSData *LockWire(TLKCommand q) { uint8_t raw[32], wire[74]; tlk_encode(raw, &q); tlk_carrier(wire, raw, false); return [NSData dataWithBytes:wire length:sizeof wire]; }
static NSArray *Numbers(NSData *d) { NSMutableArray *a = [NSMutableArray new]; for (NSUInteger i = 0; i < d.length; i++) [a addObject:@(((const uint8_t *)d.bytes)[i])]; return a; }
static FlutterStandardTypedData *Typed(NSData *d) { FlutterStandardTypedData *t = [FlutterStandardTypedData new]; t.data = d; return t; }
static FlutterMethodCall *Send(id payload) { FlutterMethodCall *c = [FlutterMethodCall new]; c.method = @"rayneonet_sendMessage"; c.arguments = @{@"businessId": @15, @"payload": payload}; return c; }
static void TestLockPIN(void) {
    const uint8_t pin[4] = {7, 3, 9, 1};   // made up
    TLKCommand q = {.request = 0x01020304, .token = 0x0a0b0c0d, .client = 0x11121314, .op = TLK_OP_SET_PIN};
    memcpy(q.pin, pin, 4);
    uint8_t raw[32]; tlk_encode(raw, &q);
    NSData *wire = LockWire(q), *record = [NSData dataWithBytes:raw length:32];
    NSString *text = [[NSString alloc] initWithData:wire encoding:NSUTF8StringEncoding], *list = [Numbers(wire) componentsJoinedByString:@", "];
    // Records the codec does not accept: a wrong checksum, one byte short, a byte too many.
    NSMutableData *badSum = [wire mutableCopy]; ((uint8_t *)badSum.mutableBytes)[73] ^= 1;
    NSMutableData *longer = [wire mutableCopy]; [longer appendBytes:"\0" length:1];
    NSMutableData *noise = [NSMutableData dataWithBytes:"\xfe" length:1]; [noise appendData:wire];
    NSDictionary *hidden = @{@"$lockRecord": @"set PIN", @"request": @(q.request), @"len": @74};
    NSDictionary *(^unreadable)(NSUInteger) = ^(NSUInteger n) { return @{@"$lockRecord": @"unreadable", @"len": @(n)}; };
    NSString *(^lost)(NSString *) = ^(NSString *s) { return [NSString stringWithFormat:@"<lock record, unreadable, len=%lu>", (unsigned long)s.length]; };

    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    void (^stock)(id) = ^(__unused id v) {};
    NSMutableArray<NSArray *> *want = [NSMutableArray new]; // place, path, value
    __block NSUInteger row = 0;
    void (^expect)(NSString *, NSString *, id) = ^(NSString *place, NSString *path, id value) { [want addObject:@[place, @(row), path, value]]; };
    // The call, its reply, an error and the forwarded copy.
    void (^wrapped)(id) = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(wire), stock);
    expect(@"call", @"arguments.payload", hidden); row++;
    TIOWireLogBridgeForwarded(wrapped, Send(wire));
    expect(@"forwarded copy", @"arguments.payload", hidden); row++;
    wrapped(@{@"success": @YES, @"data": wire, @"echo": wire, @"text": text});
    expect(@"reply, protocol field", @"value.data", hidden); expect(@"reply, other field", @"value.echo", hidden);
    expect(@"reply, text", @"value.text", @"<lock record, set PIN, request=16909060, len=74>"); row++;
    wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(Typed(wire)), stock);
    expect(@"call, typed data", @"arguments.payload", hidden); row++;
    FlutterError *error = [FlutterError new]; error.code = @"send"; error.message = [@"failed: " stringByAppendingString:text]; error.details = Typed(wire);
    wrapped(error);
    expect(@"error, message", @"value.$error.message", lost(error.message)); expect(@"error, details", @"value.$error.details", hidden); row++;
    TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(Numbers(wire)), stock);
    expect(@"call, list of numbers", @"arguments.payload", hidden); row++;
    FlutterMethodCall *other = Send(wire); other.method = @"rayneonet_sendFile";
    TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", other, stock);
    expect(@"another method", @"arguments.payload", hidden); row++;
    // The native side: an event that repeats the frame, as bytes and as text, and a message nobody can decode.
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"eventType": @"sent", @"payload": wire, @"message": @{@"payload": wire, @"list": Numbers(wire)}}));
    expect(@"event", @"value.payload", hidden); expect(@"event, message", @"value.message.payload", hidden); expect(@"event, list", @"value.message.list", hidden); row++;
    NSString *spaced = [HexOf(wire).uppercaseString stringByReplacingOccurrencesOfString:@"4C4B" withString:@"4C 4B"], *base64 = [wire base64EncodedStringWithOptions:0];
    NSString *json = [NSString stringWithFormat:@"{\"p\":\"%@\"}", [[text substringFromIndex:6] stringByReplacingOccurrencesOfString:@":" withString:@"\\u003a"]];
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"hex": HexOf(wire), @"spaced": spaced, @"decimal": list, @"base64": base64, @"json": json}));
    expect(@"event, hex text", @"value.hex", lost(HexOf(wire))); expect(@"event, spaced hex", @"value.spaced", lost(spaced));
    expect(@"event, decimal text", @"value.decimal", lost(list)); expect(@"event, Base64", @"value.base64", lost(base64));
    expect(@"event, JSON text", @"value.json", @"{\"p\":\"<lock record, unreadable, len=68>\"}"); row++;
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", noise);
    expect(@"undecodable message", @"data", unreadable(75)); row++;
    // A call on another channel, recorded by the handler wrapper; a native note.
    ((void (^)(NSData *, id))TIOWireLogWrapHandler(@"rayneo_venus_sdk_plugin", ^(NSData *m, void (^reply)(NSData *)) { reply(m); }))(MethodCall(@"relay", @{@"payload": wire}), ^(__unused NSData *d) {});
    expect(@"other channel, reply", @"arguments.payload", hidden); row++;
    expect(@"other channel, call", @"arguments.payload", hidden); row++;
    TIOWireLogNativeNote(@"lock", @{@"sent": wire});
    expect(@"native note", @"fields.sent", hidden); row++;
    // Broken records: length only.
    for (NSData *d in @[badSum, [wire subdataWithRange:NSMakeRange(0, 73)], longer]) {
        TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(d), stock);
        expect(@"broken record", @"arguments.payload", unreadable(d.length)); row++;
    }
    NSUInteger firstReadable = row;
    // Every other record stays in full.
    NSMutableArray<NSData *> *readable = [NSMutableArray new];
    for (uint8_t op = TLK_OP_QUERY; op <= TLK_OP_LAST; op++) if (op != TLK_OP_SET_PIN)
        [readable addObject:LockWire((TLKCommand){.request = 5, .token = op == TLK_OP_QUERY || op == TLK_OP_DIAG ? 0 : 6, .client = 7, .op = op, .fold_min = 3, .idle_min = 4})];
    uint8_t answer[32], answerWire[74]; tlk_reply_encode(answer, &(TLKReply){.request = q.request, .client = q.client, .op = TLK_OP_SET_PIN}); tlk_carrier(answerWire, answer, true);
    [readable addObject:[NSData dataWithBytes:answerWire length:74]];
    for (NSData *d in readable) TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", Send(d), stock);
    NSString *unlock = [[NSString alloc] initWithData:readable[1] encoding:NSUTF8StringEncoding];
    TIOWireLogNativeNote(@"lock", @{@"text": unlock, @"plain": @"TLK is three letters", @"numbers": @[@84, @76, @75, @59]});
    TIOWireLogStop(); TIOWireLogDrainForTest();

    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == firstReadable + readable.count + 1);
    int failures = 0;
    for (NSArray *w in want) {
        id at = r[[w[1] unsignedIntegerValue]];
        for (NSString *k in [w[2] componentsSeparatedByString:@"."]) at = [at isKindOfClass:NSDictionary.class] ? at[k] : nil;
        if (![at isEqual:w[3]]) { fprintf(stderr, "lock record shown: %s\n", [w[0] UTF8String]); failures++; }
    }
    for (NSUInteger i = 0; i < readable.count; i++)
        if (!IsFull(r[firstReadable + i][@"arguments"][@"payload"], readable[i])) { fprintf(stderr, "record %lu not in full\n", (unsigned long)i); failures++; }
    NSDictionary *note = r.lastObject[@"fields"];
    assert([note[@"text"] isEqualToString:unlock] && [note[@"plain"] isEqualToString:@"TLK is three letters"] && [note[@"numbers"] isEqual:(@[@84, @76, @75, @59])]);

    // Nothing that gives the digits away is in the files. Export logs shares these same files (WireLogUI.m, TIOWireLogFiles).
    NSString *recordText = [text substringFromIndex:10], *sum = [recordText substringFromIndex:56];
    NSMutableArray<NSString *> *banned = [@[recordText, sum, [NSString stringWithFormat:@"%08x", tlk_crc(raw, 28)], [NSString stringWithFormat:@"%u", tlk_crc(raw, 28)], HexOf([sum dataUsingEncoding:NSUTF8StringEncoding]),
        [recordText substringWithRange:NSMakeRange(40, 16)], HexOf([@"7391" dataUsingEncoding:NSUTF8StringEncoding]), [HexOf(wire) substringToIndex:64], @"55, 51, 57, 49", @"55,51,57,49"] mutableCopy];
    for (NSData *d in @[wire, record, badSum, longer, noise, [wire subdataWithRange:NSMakeRange(0, 73)], MethodCall(@"relay", @{@"payload": wire}), [recordText dataUsingEncoding:NSUTF8StringEncoding]])
        [banned addObjectsFromArray:@[SHA(d), [[d base64EncodedStringWithOptions:0] substringFromIndex:20]]];
    NSArray<NSURL *> *shared = TIOWireLogFiles();
    assert(shared.count == 1);
    for (NSURL *u in shared) {
        NSString *file = [NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil];
        assert(file.length);
        for (NSString *b in banned) if ([file rangeOfString:b options:NSCaseInsensitiveSearch].location != NSNotFound) { fprintf(stderr, "in the file: %s\n", b.UTF8String); failures++; }
    }
    // The four digits themselves, outside the clock fields, which can hold any digits.
    for (NSDictionary *one in r) {
        NSMutableDictionary *m = [one mutableCopy]; [m removeObjectsForKeys:@[@"mono", @"wall", @"thread", @"latencyMs"]];
        NSString *s = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:m options:0 error:nil] encoding:NSUTF8StringEncoding];
        if ([s containsString:@"7391"]) { fprintf(stderr, "digits in record %s\n", [[one[@"seq"] description] UTF8String]); failures++; }
    }
    if (failures) { fprintf(stderr, "lock PIN: %d faults\n", failures); abort(); }
}

// Native notes (the assistant audio session): written only while recording, with their kind and fields, and the
// fields redacted like channel values.
static void TestNativeNote(void) {
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogNativeNote(@"wake", @{@"a": @1}); // stopped: nothing
    TIOWireLogStart();
    TIOWireLogNativeNote(@"player.create", @{@"session": @{@"category": @"AVAudioSessionCategoryPlayback", @"outputs": @[@"CarAudio"]},
                                             @"reason": @"eligible", @"deviceId": @"x1", @"accessToken": @"t"});
    TIOWireLogNativeNote(@"release", nil);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir);
    assert(r.count == 2);
    assert([r[0][@"dir"] isEqualToString:@"native.note"] && [r[0][@"kind"] isEqualToString:@"player.create"] && [r[0][@"channel"] isEqualToString:@"native"]);
    NSDictionary *f = r[0][@"fields"];
    assert([f[@"reason"] isEqualToString:@"eligible"] && [f[@"session"][@"outputs"] isEqual:@[@"CarAudio"]]);
    assert(![f[@"deviceId"] isEqual:@"x1"] && ![f[@"accessToken"] isEqual:@"t"]); // redacted
    assert([r[1][@"kind"] isEqualToString:@"release"] && !r[1][@"fields"]);
}

// RayNeo AI 1.0.37 hands an app certificate and the name of its Keychain key to its connection library:
// rayneonet_registerAppIdentity {appCertWire, keyAlias} and rayneonet_clearAppIdentity on com.rayneo/sdk, and the
// rayneo_app_identity/key channel. All three are recorded by name and size only, on every recording path; the other
// new app-certificate switches stay readable. Shapes from the 1.0.37 notes: the certificate is canonical Base64URL
// without padding, the alias is app_identity_v2:<n>:<64 hex>. The values below are made up here.
static void TestAppIdentity(void) {
    assert(TIOWireLogMethodIsSizeOnly(@"rayneonet_registerAppIdentity") && TIOWireLogMethodIsSizeOnly(@"rayneonet_clearAppIdentity"));
    assert(TIOWireLogMethodIsSizeOnly(@"RAYNEONET_REGISTERAPPIDENTITY"));
    assert(!TIOWireLogMethodIsSizeOnly(@"rayneonet_setAppCertProtocolEnabled") && !TIOWireLogMethodIsSizeOnly(@"rayneonet_isAppCertProtocolEnabled"));
    assert(TIOWireLogClassifyChannel(@"rayneo_app_identity/key") == TIOWireLogChannelOpaque);
    assert(TIOWireLogClassifyChannel(@"com.rayneo/sdk") == TIOWireLogChannelFull);
    // Second layer: the two field names are redacted wherever they appear, in any method or event.
    assert(TIOWireLogKeyIsSensitive(@"appCertWire") && TIOWireLogKeyIsSensitive(@"keyAlias") && TIOWireLogKeyIsSensitive(@"key_alias"));
    assert(TIOWireLogKeyIsSensitive(@"AppCert") && !TIOWireLogKeyIsSensitive(@"enabled") && !TIOWireLogKeyIsSensitive(@"keyCode"));
    NSMutableString *cert = [NSMutableString stringWithString:@"UkMBAQQ"];
    while (cert.length < 238) [cert appendString:@"q7_Zx-4Lm9"];
    [cert deleteCharactersInRange:NSMakeRange(238, cert.length - 238)];
    NSString *alias = @"app_identity_v2:1:9f3c2a7b5e1d4c6f8a0b2c4d6e8f0a1b3c5d7e9f1a2b3c4d5e6f7a8b9c0d1e2f";
    NSString *aliasTail = [alias substringFromIndex:18];
    NSURL *dir = TempDir();
    Fresh(dir, 0, 0);
    TIOWireLogStart();
    // Bridge path: the call and its result.
    FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_registerAppIdentity";
    call.arguments = @{@"appCertWire": cert, @"keyAlias": alias};
    __block int hits = 0;
    id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) { hits++; });
    // Forwarded path (as if the guard had replaced the call).
    TIOWireLogBridgeForwarded(wrapped, call);
    ((void (^)(id))wrapped)(@{@"keyAlias": alias, @"ok": @YES});
    FlutterMethodCall *clear = [FlutterMethodCall new]; clear.method = @"rayneonet_clearAppIdentity"; clear.arguments = @{@"keyAlias": alias};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", clear, ^(__unused id v) { hits++; }))(nil);
    // Generic handler path, on the plugin channel and on the key channel, call and reply.
    void (^h)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/sdk", ^(NSData *m, void (^reply)(NSData *)) { reply(Envelope(@{@"keyAlias": alias})); });
    h(MethodCall(@"rayneonet_registerAppIdentity", @{@"appCertWire": cert, @"keyAlias": alias}), ^(__unused NSData *r) { hits++; });
    void (^k)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"rayneo_app_identity/key", ^(NSData *m, void (^reply)(NSData *)) { reply(Envelope(@{@"publicKey": cert})); });
    k(MethodCall(@"sign", @{@"alias": alias, @"challenge": cert}), ^(__unused NSData *r) { hits++; });
    // Native to Dart, on both channels; and a value under the two field names inside an ordinary method.
    TIOWireLogNativeToDart(@"rayneo_app_identity/key", MethodCall(@"onKey", @{@"alias": alias, @"blob": cert}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk", MethodCall(@"rayneonet_clearAppIdentity", @{@"keyAlias": alias}));
    FlutterMethodCall *other = [FlutterMethodCall new]; other.method = @"rayneonet_getStatus"; other.arguments = @{@"appCertWire": cert, @"keyAlias": alias, @"enabled": @YES};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", other, ^(__unused id v) { hits++; }))(@{@"appCert": cert});
    // The switch stays readable.
    FlutterMethodCall *sw = [FlutterMethodCall new]; sw.method = @"rayneonet_setAppCertProtocolEnabled"; sw.arguments = @{@"enabled": @YES};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", sw, ^(__unused id v) { hits++; }))(@YES);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    assert(hits == 6);
    NSString *all = @"";
    for (NSURL *u in TIOWireLogFiles()) all = [all stringByAppendingString:[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]];
    // Neither value, nor any 24-character piece of them, reaches the file.
    for (NSString *secret in @[cert, alias, aliasTail, [cert substringWithRange:NSMakeRange(100, 24)], [aliasTail substringToIndex:24]])
        assert([all rangeOfString:secret].location == NSNotFound);
    NSArray<NSDictionary *> *recs = Records(dir);
    NSUInteger identity = 0, keyChannel = 0, readableSwitch = 0;
    for (NSDictionary *r in recs) {
        if ([r[@"method"] isEqual:@"rayneonet_registerAppIdentity"] || [r[@"method"] isEqual:@"rayneonet_clearAppIdentity"]) {
            identity++; assert([r[@"opaque"] boolValue] && !r[@"arguments"] && !r[@"value"]);
        }
        if ([r[@"channel"] isEqual:@"rayneo_app_identity/key"]) { keyChannel++; assert(!r[@"arguments"] && !r[@"value"] && !r[@"data"]); }
        if ([r[@"method"] isEqual:@"rayneonet_setAppCertProtocolEnabled"] && [r[@"dir"] isEqual:@"d2n.call"]) {
            readableSwitch++; assert([r[@"arguments"][@"enabled"] isEqual:@YES]);
        }
    }
    // Bridge call + forwarded + result, clear call + result, handler call + reply, native clear.
    assert(identity == 8);
    assert(keyChannel >= 2 && readableSwitch == 1);
}

// The app identity inside free text, where no dictionary key names it.
// The values are made up here and are NOT of the alias shape, so only the name=value rule can catch them: this fails
// without app_?cert / key_?alias in the free-text rule.
static void TestAppIdentityFreeText(void) {
    NSString *cert = @"UkMBAQQq7_Zx-4Lm9q7_Zx-4Lm9q7_Zx-4Lm9q7";
    NSString *alias = @"alias-made-up-for-the-test-0042";
    for (NSString *line in @[[NSString stringWithFormat:@"register failed keyAlias=%@ appCertWire=%@", alias, cert],
                             [NSString stringWithFormat:@"register failed: key_alias: %@, app_cert: %@", alias, cert],
                             [NSString stringWithFormat:@"{\"keyAlias\":\"%@\",\"appCertWire\":\"%@\"", alias, cert]]) {
        NSString *out = TIOWireLogJSON(line);
        assert([out rangeOfString:alias].location == NSNotFound && [out rangeOfString:cert].location == NSNotFound);
        assert([out hasPrefix:@"register failed"] || [out hasPrefix:@"{"]);
        NSString *nested = TIOWireLogJSON(@{@"msg": line})[@"msg"];
        assert([nested rangeOfString:alias].location == NSNotFound && [nested rangeOfString:cert].location == NSNotFound);
    }
    // The two rules share one list: every name in it is caught by both, written either way.
    NSArray<NSString *> *names = TIOWireLogIdentifierNames();
    assert([names containsObject:@"app_cert"] && [names containsObject:@"key_alias"] && [names containsObject:@"device_id"]);
    for (NSString *name in names) {
        NSArray<NSString *> *w = [name componentsSeparatedByString:@"_"];
        NSString *camel = [w[0] stringByAppendingString:[w[1] capitalizedString]];
        for (NSString *n in @[name, camel]) {
            assert(TIOWireLogKeyIsSensitive(n));
            NSString *out = TIOWireLogJSON([NSString stringWithFormat:@"note %@=abcdefgh1234, end", n]);
            assert([out rangeOfString:@"abcdefgh1234"].location == NSNotFound && [out hasSuffix:@", end"]);
        }
    }
    // Text that merely mentions the words stays readable.
    assert([TIOWireLogJSON(@"the key alias list is empty today") isEqualToString:@"the key alias list is empty today"]);
}

// The key alias by its value shape, app_identity_v2:<digits>:<64 hex>, wherever it appears, with no name before it.
// This fails without the value-shape rule.
static void TestAppIdentityShape(void) {
    NSString *alias = @"app_identity_v2:1:9f3c2a7b5e1d4c6f8a0b2c4d6e8f0a1b3c5d7e9f1a2b3c4d5e6f7a8b9c0d1e2f";
    NSString *tail = [alias substringFromIndex:18];
    for (NSString *line in @[[NSString stringWithFormat:@"signing with %@ failed", alias],
                             [NSString stringWithFormat:@"aliases [%@, %@]", alias, [alias uppercaseString]],
                             [NSString stringWithFormat:@"%@", alias]]) {
        NSString *out = TIOWireLogJSON(line);
        assert([out rangeOfString:tail options:NSCaseInsensitiveSearch].location == NSNotFound);
        assert([out containsString:@"<redacted len=82>"]);
        NSArray *inList = TIOWireLogJSON(@[line]);
        assert([inList[0] rangeOfString:tail options:NSCaseInsensitiveSearch].location == NSNotFound);
    }
    assert([TIOWireLogJSON(@"signing with x failed") isEqualToString:@"signing with x failed"]);
    // Near misses of the shape stay readable: too few hex digits, no digits between the colons.
    NSString *shortHex = @"app_identity_v2:1:9f3c2a7b5e1d";
    assert([TIOWireLogJSON(shortHex) isEqualToString:shortHex]);
    NSString *noDigits = [@"app_identity_v2::" stringByAppendingString:tail];
    assert([TIOWireLogJSON(noDigits) isEqualToString:noDigits]);
}

static NSString *AllText(void) {
    NSString *all = @"";
    for (NSURL *u in TIOWireLogFiles()) all = [all stringByAppendingString:[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]];
    return all;
}
// The certificate calls' results: "answered" or "error" on every path, and nothing else of the reply. This fails without
// the answer, and when an error's code or text or a reply's size is written.
static void TestCertificateAnswer(void) {
    NSString *cert = @"UkMBAQQq7_Zx-4Lm9q7_Zx-4Lm9q7_Zx-4Lm9q7";
    FlutterError *failed = [FlutterError new]; failed.code = @"APP_IDENTITY_REGISTER_FAILED"; failed.message = [@"refused " stringByAppendingString:cert]; failed.details = @{@"appCertWire": cert};
    NSArray *replies = @[NSNull.null, @YES, @{@"ok": @YES, @"keyAlias": @"made-up"}, failed, [NSObject new], @{@"success": @NO, @"message": cert}, @{@"ok": @NO}];
    NSArray *want = @[@"answered", @"answered", @"answered", @"error", @"error", @"error", @"error"];
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    __block NSUInteger hits = 0;
    for (NSUInteger i = 0; i < replies.count; i++) {
        FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_registerAppIdentity"; call.arguments = @{@"appCertWire": cert, @"keyAlias": @"made-up"};
        id reply = replies[i] == NSNull.null ? nil : replies[i];
        ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(id v) { hits++; assert(v == reply); }))(reply);
    }
    // The same over the encoded path: an answer, an error envelope, an empty reply (nobody handles the call).
    NSMutableData *bad = [NSMutableData new]; PutByte(bad, 1); PutValue(bad, @"APP_IDENTITY_REGISTER_FAILED"); PutValue(bad, cert); PutValue(bad, NSNull.null);
    for (NSData *encoded in @[Envelope(@{@"keyAlias": @"made-up"}), bad, [NSData data]]) {
        void (^h)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/sdk", ^(NSData *m, void (^reply)(NSData *)) { reply(encoded.length ? encoded : nil); });
        h(MethodCall(@"rayneonet_registerAppIdentity", @{@"appCertWire": cert}), ^(__unused NSData *r) { hits++; });
    }
    // Another method's result has no such word.
    FlutterMethodCall *other = [FlutterMethodCall new]; other.method = @"rayneonet_getStatus"; other.arguments = @{};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", other, ^(__unused id v) { hits++; }))(@1);
    TIOWireLogStop(); TIOWireLogDrainForTest();
    assert(hits == replies.count + 4);
    NSMutableArray *answers = [NSMutableArray new]; NSUInteger calls = 0;
    NSSet *allowed = [NSSet setWithArray:@[@"seq", @"mono", @"wall", @"dir", @"channel", @"thread", @"method", @"opaque", @"callSeq", @"latencyMs", @"answer", @"origin"]];
    for (NSDictionary *r in Records(dir)) {
        if (![r[@"method"] isEqual:@"rayneonet_registerAppIdentity"]) { assert(!r[@"answer"]); continue; }
        assert([[NSSet setWithArray:r.allKeys] isSubsetOfSet:allowed]);
        if ([r[@"dir"] isEqual:@"d2n.result"]) [answers addObject:r[@"answer"]]; else { calls++; assert(!r[@"answer"]); }
    }
    assert(calls == replies.count + 3);
    assert([[answers subarrayWithRange:NSMakeRange(0, want.count)] isEqual:want]);
    assert([[answers subarrayWithRange:NSMakeRange(want.count, 3)] isEqual:(@[@"answered", @"error", @"error"])]);
    NSString *all = AllText();
    for (NSString *secret in @[cert, [cert substringToIndex:16], @"APP_IDENTITY_REGISTER_FAILED", @"refused", @"made-up"]) assert(![all containsString:secret]);
}

// Firmware pieces: name, start, size and SHA-256 on every path, never the bytes (not even the 32 that other fields keep).
// The file bytes here are made up. This fails when a piece is written like another glasses frame.
static void TestFirmwarePieces(void) {
    NSData *file = Bytes300();
    NSString *json = @"{\"Name\":\"made-up.bin\",\"Start\":51200,\"Size\":300}";
    NSData *piece = UpdateFrame(7, json, file);
    BOOL (^isPiece)(NSDictionary *) = ^BOOL(NSDictionary *b) {
        return [b isEqual:@{@"$update": @7, @"name": @"made-up.bin", @"start": @51200, @"size": @300, @"bytes": @300, @"len": @(piece.length), @"sha256": SHA(file)}];
    };
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    id (^send)(id, id, id) = ^id(id business, id payload, id reply) {
        FlutterMethodCall *call = [FlutterMethodCall new]; call.method = @"rayneonet_sendMessage"; call.arguments = @{@"businessId": business, @"payload": payload};
        id wrapped = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", call, ^(__unused id v) {});
        TIOWireLogBridgeForwarded(wrapped, call);
        ((void (^)(id))wrapped)(reply); return nil;
    };
    FlutterStandardTypedData *typed = [FlutterStandardTypedData new]; typed.data = piece; typed.type = 0;
    NSMutableArray *numbers = [NSMutableArray new]; for (NSUInteger i = 0; i < file.length; i++) [numbers addObject:@(((const uint8_t *)file.bytes)[i])];
    NSMutableData *cut = [[piece subdataWithRange:NSMakeRange(0, piece.length - 1)] mutableCopy], *unknown = [piece mutableCopy]; AppendVar(unknown, 56); AppendVar(unknown, 1);
    send(@9, piece, @{@"success": @YES, @"data": piece, @"blob": piece});      // call, forwarded, result
    send(@265, typed, piece);                                                  // 265 goes out as 9; the reply is the piece itself
    for (id odd in @[cut, unknown, file, numbers, [file base64EncodedStringWithOptions:0]]) send(@9, odd, @{@"success": @NO});
    NSDictionary *event = @{@"eventType": @"messageSendSuccess", @"message": @{@"businessId": @9, @"payload": piece}};   // the plugin repeats what was sent
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(event));
    TIOWireLogNativeToDart(@"rayneo_venus_sdk_plugin/asr", Envelope(event));
    void (^h)(NSData *, void (^)(NSData *)) = TIOWireLogWrapHandler(@"com.rayneo/other", ^(NSData *m, void (^reply)(NSData *)) { reply(Envelope(@YES)); });
    h(MethodCall(@"rayneonet_sendMessage", @{@"businessId": @9, @"payload": piece}), ^(__unused NSData *r) {});
    // Everything else of an update stays readable: the same type without file bytes, and the list of files.
    NSData *plain = UpdateFrame(7, @"{\"Result\":0}", nil), *list = ListFrame();
    send(@9, plain, nil); send(@9, list, @{@"data": plain});
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == 31);
    assert(isPiece(r[0][@"arguments"][@"payload"]) && isPiece(r[1][@"arguments"][@"payload"]) && isPiece(r[2][@"value"][@"data"]) && isPiece(r[2][@"value"][@"blob"]) && [r[2][@"value"][@"success"] isEqual:@YES]);
    assert(isPiece(r[3][@"arguments"][@"payload"]) && isPiece(r[4][@"arguments"][@"payload"]) && isPiece(r[5][@"value"]));
    NSArray<NSData *> *oddBytes = @[cut, unknown, file];
    for (NSUInteger i = 0; i < 3; i++) assert([r[6 + 3 * i][@"arguments"][@"payload"] isEqual:(@{@"$update": @"unreadable", @"len": @(oddBytes[i].length), @"sha256": SHA(oddBytes[i])})]);
    assert([r[15][@"arguments"][@"payload"] isEqual:@"<redacted len=300>"] && [r[18][@"arguments"][@"payload"] isEqual:@"<redacted len=400>"]);
    assert(isPiece(r[21][@"value"][@"message"][@"payload"]) && isPiece(r[22][@"value"][@"message"][@"payload"]));
    NSUInteger other = [r[23][@"dir"] isEqual:@"d2n.call"] ? 23 : 24; assert(isPiece(r[other][@"arguments"][@"payload"]));
    assert(IsFull(r[25][@"arguments"][@"payload"], plain) && IsFull(r[28][@"arguments"][@"payload"], list) && IsFull(r[30][@"value"][@"data"], plain));
    // No eight bytes in a row of the file are in the log, as hex, as a list of numbers or as base64.
    NSString *all = AllText(), *hex = HexOf(file), *b64 = [file base64EncodedStringWithOptions:0];
    for (NSUInteger i = 0; i + 8 <= file.length; i += 8) assert(![all containsString:[hex substringWithRange:NSMakeRange(2 * i, 16)]]);
    for (NSUInteger i = 0; i + 12 <= b64.length; i += 12) assert(![all containsString:[b64 substringWithRange:NSMakeRange(i, 12)]]);
    assert(![all containsString:@"1,8,15,22"]);
}

// The same for forms the app isn't known to use: the id beside the bytes, above them, in another branch, as text or under
// another spelling, or no id at all; the bytes under any name, in lists, in an error, as numbers or as text. In none of the
// records may the made-up file bytes stand, not even the first 32. Fails with the rule that looked only at the id's own map.
static void TestFirmwareUnknownForms(void) {
    NSData *file = Bytes300(), *piece = UpdateFrame(7, @"{\"Name\":\"made-up.bin\",\"Start\":51200,\"Size\":300}", file);
    NSMutableData *cut = [[piece subdataWithRange:NSMakeRange(0, piece.length - 1)] mutableCopy];
    NSString *b64 = [file base64EncodedStringWithOptions:0];
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    NSUInteger records = 0;
    for (id bytes in @[piece, cut, Typed(piece), file, Numbers(file), b64, HexOf(file)]) {
        for (NSDictionary *form in @[
            @{@"eventType": @"sent", @"payload": bytes, @"message": @{@"businessId": @9}},          // the id in another branch
            @{@"businessId": @9, @"message": @{@"parts": @[@{@"chunk": bytes}]}},                    // the id above, another name, in a list
            @{@"businessId": @"9", @"payload": bytes}, @{@"business_id": @265, @"blob": bytes},      // as text; another spelling
            @{@"list": @[@{@"businessId": @22, @"payload": @"text"}, @{@"businessId": @9, @"x": @[bytes]}]}]) {
            if ([bytes isKindOfClass:FlutterStandardTypedData.class]) {                              // typed data only goes through the bridge
                FlutterMethodCall *c = [FlutterMethodCall new]; c.method = @"rayneonet_sendMessage"; c.arguments = form;
                TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", c, nil);
            } else TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(form));
            records++;
        }
    }
    // No id anywhere: what reads as a named piece is one, and in full or not, nothing long is written on the protocol fields.
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"payload": piece, @"message": @{@"blob": piece}}));
    // An error on an update call, and a reply on a channel without the bridge.
    FlutterError *error = [FlutterError new]; error.code = @"send"; error.message = b64; error.details = @{@"frame": Typed(piece)};
    ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", ({ FlutterMethodCall *c = Send(@"x"); c.arguments = @{@"businessId": @9}; c; }), ^(__unused id v) {}))(error);
    ((void (^)(NSData *, id))TIOWireLogWrapHandler(@"com.rayneo/other", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(@{@"data": piece})); }))(MethodCall(@"rayneonet_sendMessage", @{@"businessId": @9}), ^(__unused NSData *d) {});
    records += 5;
    // Firmware inside a longer text of an update message: after words, as numbers, in JSON, in lines of 64 characters.
    NSString *lines = [file base64EncodedStringWithOptions:NSDataBase64Encoding64CharacterLineLength], *numbers = [Numbers(file) componentsJoinedByString:@", "];
    for (NSString *text in @[[@"failed: " stringByAppendingString:b64], [@"{\"part\":\"" stringByAppendingString:[b64 stringByReplacingOccurrencesOfString:@"/" withString:@"\\/"]], [@"frame " stringByAppendingString:HexOf(file)], numbers, lines,
                             [NSString stringWithFormat:@"{\"part\":\"%@\",\"list\":[%@]}", b64, numbers]])
        { TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"businessId": @9, @"note": text})); records++; }
    // No id at all: a list or a text longer than the limit. The bytes are the file's, seven times.
    NSMutableData *big = [NSMutableData new]; for (int i = 0; i < 7; i++) [big appendData:file];
    for (id payload in @[Numbers(big), [big base64EncodedStringWithOptions:0]]) { TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"payload": payload})); records++; }
    // The reply belongs to its call: on a channel without the bridge, and when it names another business id. Two spellings that disagree.
    for (id part in @[cut, file, Numbers(file), b64, piece]) for (NSDictionary *answer in @[@{@"data": part}, @{@"businessId": @22, @"data": part}]) {
        ((void (^)(NSData *, id))TIOWireLogWrapHandler(@"com.rayneo/other", ^(__unused NSData *m, void (^reply)(NSData *)) { reply(Envelope(answer)); }))(MethodCall(@"rayneonet_sendMessage", @{@"businessId": @9}), ^(__unused NSData *d) {});
        FlutterMethodCall *c = Send(@"x"); c.arguments = @{@"businessId": @9, @"business_id": @22, @"payload": part};
        ((void (^)(id))TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", c, ^(__unused id v) {}))(answer);
        records += 4;
    }
    TIOWireLogNativeNote(@"update", @{@"set": [NSSet setWithObject:@{@"businessId": @9, @"payload": piece}]}); records++;
    NSUInteger firstKept = records;
    // Not firmware, so judged as any other message: one of device traffic in full, though it has the same form, one without an id as its
    // length, and a path and a short list in an update as they are.
    NSMutableData *longFrame = [NSMutableData dataWithLength:2000]; memset(longFrame.mutableBytes, 0xfe, 2000);
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"message": @{@"businessId": @11, @"payload": longFrame}}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"payload": longFrame}));
    NSString *path = @"/Documents/01234567-89AB-CDEF-0123-456789ABCDEF/rayneonet/receive/firmware/update";
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"businessId": @9, @"path": path, @"list": @[@1, @2, @3]}));
    // Texts that only look long: a SHA-256 in an update, and ordinary text above the limit, without an id (its length is its own) and as JSON
    // in another message.
    NSString *words = [@"" stringByPaddingToLength:3000 withString:@"plain words, 1, 2, 3. " startingAtIndex:0];
    NSString *inner = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:@{@"data": words} options:0 error:nil] encoding:NSUTF8StringEncoding];
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"businessId": @9, @"hash": SHA(file)}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"payload": words}));
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"businessId": @11, @"text": inner}));
    // The older rules see a text of an update whole: a container's UUID in a path, and a PIN record as Base64 in lines.
    TLKCommand pin = {.request = 1, .token = 2, .client = 3, .op = TLK_OP_SET_PIN, .pin = {7, 3, 9, 1}};   // made up
    NSString *record = [LockWire(pin) base64EncodedStringWithOptions:NSDataBase64Encoding76CharacterLineLength];
    NSString *container = @"file:///var/mobile/Containers/Data/Application/01234567-89AB-CDEF-0123-456789ABCDEF/Documents/rayneonet/receive/firmware/update/firmware.bin";
    TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"businessId": @9, @"path": container, @"lock": record, @"url": [[b64 stringByReplacingOccurrencesOfString:@"+" withString:@"-"] stringByReplacingOccurrencesOfString:@"/" withString:@"_"]}));
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == firstKept + 7);
    assert([r[firstKept + 3][@"value"][@"hash"] isEqualToString:SHA(file)] && [r[firstKept + 4][@"value"][@"payload"] isEqualToString:@"<redacted len=3000>"] && [r[firstKept + 5][@"value"][@"text"] isEqualToString:inner]);
    NSDictionary *older = r[firstKept + 6][@"value"];
    assert([older[@"path"] containsString:@"/Application/<uuid>/Documents/"] && [older[@"lock"] hasPrefix:@"<lock record, unreadable"] && [older[@"url"] isEqualToString:@"<redacted len=400>"]);
    assert(IsFull(r[firstKept][@"value"][@"message"][@"payload"], longFrame) && [r[firstKept + 1][@"value"][@"payload"] isEqual:(@{@"$hidden": @"bytes", @"len": @2000})]);
    assert([r[firstKept + 2][@"value"][@"path"] isEqualToString:path] && [r[firstKept + 2][@"value"][@"list"] isEqual:(@[@1, @2, @3])]);
    // Without an id it only looks like a piece: its type and its length. In the error of an update call it is one.
    NSDictionary *unknown = r[35][@"value"], *b = r[37][@"value"][@"$error"][@"details"][@"frame"], *form = @{@"$update": @7, @"len": @(piece.length)};
    assert([unknown[@"message"][@"blob"] isEqual:form] && [unknown[@"payload"] isEqual:form]);
    assert([b[@"name"] isEqualToString:@"made-up.bin"] && [b[@"start"] isEqual:@51200] && [b[@"sha256"] isEqualToString:SHA(file)]);
    NSString *all = AllText(), *hex = HexOf(file);
    for (NSUInteger i = 0; i + 8 <= file.length; i += 8) assert(![all containsString:[hex substringWithRange:NSMakeRange(2 * i, 16)]]);
    for (NSUInteger i = 0; i + 12 <= b64.length; i += 12) assert(![all containsString:[b64 substringWithRange:NSMakeRange(i, 12)]]);
    assert(![all containsString:@"1,8,15,22"] && ![all containsString:@"1, 8, 15, 22"]);
}

// An object the recorder does not know, with the description the test gives it.
static NSString *LongNoteText;
@interface TIOLongNote : NSObject
@end
@implementation TIOLongNote
- (NSString *)description { return LongNoteText; }
@end
// An app container's id and a lock record in the forms that the older patterns missed: the slash as JSON or a URL writes it, an id that a
// cut would halve, and a record as Base64 with one or two bytes in front of it. The ids and the PIN are made up.
static void TestOddForms(void) {
    NSString *uuid = @"0A1B2C3D-4E5F-6789-ABCD-EF0123456789";
    NSArray<NSArray<NSString *> *> *forms = @[@[@"/", @"/"], @[@"\\/", @"\\/"], @[@"\\\\\\/", @"\\\\\\/"], @[@"%2F", @"%2F"], @[@"%2f", @"%2f"], @[@"%252F", @"%252F"], @[@"\\u002f", @"\\u002f"]];
    int failures = 0;
    for (NSArray<NSString *> *f in forms) for (NSString *folder in @[@"Application", @"AppGroup", @"PluginKitPlugin"]) {
        NSString *text = [NSString stringWithFormat:@"got \"%@%@%@%@%@Documents%@user_98765%@a\"", f[0], folder, f[1], uuid, f[1], f[1], f[1]];
        failures += Differs(text, TIOWireLogScrubIdentifiers(text), [[text stringByReplacingOccurrencesOfString:uuid withString:@"<uuid>"] stringByReplacingOccurrencesOfString:@"user_98765" withString:@"user_<n>"]);
    }
    NSString *other = [@"Application " stringByAppendingString:uuid];   // no path: left alone
    failures += Differs(@"no path", TIOWireLogScrubIdentifiers(other), other);
    // The id starts at character 240 of the description and would be cut at 256.
    NSString *front = [[@"" stringByPaddingToLength:227 withString:@"-" startingAtIndex:0] stringByAppendingString:@"/Application/"];
    LongNoteText = [NSString stringWithFormat:@"%@%@/x%@", front, uuid, front];
    NSString *shown = TIOWireLogJSON([TIOLongNote new])[@"$desc"];
    NSString *(^described)(NSString *) = ^NSString *(NSString *t) { LongNoteText = t; return TIOWireLogJSON([TIOLongNote new])[@"$desc"]; };
    NSString *veryLong = described([@"token=quince1234, " stringByAppendingString:[@"" stringByPaddingToLength:300000 withString:@"-" startingAtIndex:0]]);   // longer than the patterns take
    failures += Differs(@"very long description", [veryLong substringToIndex:25], @"token=<redacted len=10>, ");   // A comma ends the whole value
    failures += Differs(@"cut description", shown, [[NSString stringWithFormat:@"%@<uuid>/x%@", front, front] substringToIndex:256]);
    TLKCommand q = {.request = 0x01020304, .token = 0x0a0b0c0d, .client = 0x11121314, .op = TLK_OP_SET_PIN, .pin = {7, 3, 9, 1}};
    for (NSUInteger before = 0; before < 6; before++) {
        NSMutableData *d = [[@"\x07\x7f=\x01z" dataUsingEncoding:NSUTF8StringEncoding] mutableCopy]; [d setLength:before]; [d appendData:[LockWire(q) subdataWithRange:NSMakeRange(6, 68)]];
        NSString *text = [d base64EncodedStringWithOptions:0];
        failures += Differs([NSString stringWithFormat:@"lock record, %lu bytes in front", (unsigned long)before], TIOWireLogJSON(text), [NSString stringWithFormat:@"<lock record, unreadable, len=%lu>", (unsigned long)text.length]);
    }
    if (failures) { fprintf(stderr, "odd forms: %d faults\n", failures); abort(); }
}

// A lock record that sets a PIN, or one nobody can read, sent or answered as an update message: no hex, no checksum and no
// digest of it on any path, whoever made the call. A digest is enough to try all 10,000 PINs.
static void TestLockInUpdate(void) {
    TLKCommand q = {.request = 0x01020304, .token = 0x0a0b0c0d, .client = 0x11121314, .op = TLK_OP_SET_PIN};
    memcpy(q.pin, (const uint8_t[4]){7, 3, 9, 1}, 4);   // made up
    NSData *wire = LockWire(q); NSMutableData *broken = [wire mutableCopy]; ((uint8_t *)broken.mutableBytes)[73] ^= 1;
    NSString *json = @"{\"Name\":\"made-up.bin\",\"Start\":0}";
    NSMutableArray<NSData *> *secret = [NSMutableArray new];
    for (NSData *d in @[wire, broken]) {
        NSMutableData *cut = [UpdateFrame(7, json, d) mutableCopy]; AppendVar(cut, 56); AppendVar(cut, 1);   // a field nobody knows
        [secret addObjectsFromArray:@[d, UpdateFrame(7, json, d), cut]];
    }
    NSURL *dir = TempDir(); Fresh(dir, 0, 0); TIOWireLogStart();
    void (^stock)(id) = ^(__unused id v) {}; StockBlock = stock;
    NSUInteger records = 0, firstPiece = NSNotFound;
    for (NSData *d in secret) for (id business in @[@9, @15, @"9", NSNull.null]) for (id payload in @[d, Typed(d), Numbers(d), [d base64EncodedStringWithOptions:0]]) {
        if (firstPiece == NSNotFound && d == secret[1]) firstPiece = records;
        FlutterMethodCall *c = Send(payload); c.arguments = @{@"businessId": business, @"payload": payload, @"other": payload};
        for (id reply in @[(id)stock, (id)^(__unused id v) {}]) {
            id w = TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", c, reply);
            TIOWireLogBridgeForwarded(w, c);
            ((void (^)(id))w)(@{@"data": payload, @"echo": payload});
            records += 3;
        }
        TIOWireLogWrapBridgeResult(@"com.rayneo/sdk", c, nil); records++;
        if ([payload isKindOfClass:NSData.class]) { TIOWireLogNativeToDart(@"com.rayneo/sdk/rayneonet", Envelope(@{@"payload": payload, @"message": @{@"businessId": business, @"payload": payload}})); records++; }
    }
    StockBlock = nil;
    TIOWireLogStop(); TIOWireLogDrainForTest();
    NSArray<NSDictionary *> *r = Records(dir); assert(r.count == records);
    NSMutableSet *origins = [NSMutableSet new]; for (NSDictionary *one in r) if (one[@"origin"]) [origins addObject:one[@"origin"]];
    assert([origins isEqual:([NSSet setWithArray:@[@"rayneo", @"cuckoo", @"unknown"]])]);
    // A readable piece keeps its name and start; only the digest is missing.
    NSDictionary *piece = r[firstPiece][@"arguments"][@"payload"];
    assert([piece[@"name"] isEqualToString:@"made-up.bin"] && [piece[@"start"] isEqual:@0] && [piece[@"$lockRecord"] isEqualToString:@"unreadable"] && !piece[@"sha256"]);
    NSString *all = AllText(); int failures = 0;
    for (NSData *d in secret) {
        NSString *hex = HexOf(d), *b64 = [d base64EncodedStringWithOptions:0];
        if ([all containsString:SHA(d)]) { fprintf(stderr, "digest of a lock record\n"); failures++; }
        for (NSUInteger i = 0; i + 16 <= hex.length; i += 2) if ([all rangeOfString:[hex substringWithRange:NSMakeRange(i, 16)] options:NSCaseInsensitiveSearch].location != NSNotFound) { fprintf(stderr, "bytes of a lock record at %lu\n", (unsigned long)i / 2); failures++; break; }
        for (NSUInteger i = 0; i + 12 <= b64.length; i += 4) if ([all containsString:[b64 substringWithRange:NSMakeRange(i, 12)]]) { fprintf(stderr, "Base64 of a lock record at %lu\n", (unsigned long)i); failures++; break; }
    }
    NSString *text = [[NSString alloc] initWithData:wire encoding:NSUTF8StringEncoding];
    for (NSString *part in @[[text substringFromIndex:66], [text substringWithRange:NSMakeRange(50, 16)]]) if ([all rangeOfString:part options:NSCaseInsensitiveSearch].location != NSNotFound) { fprintf(stderr, "text of a lock record\n"); failures++; }
    if (failures) { fprintf(stderr, "lock record in an update: %d faults\n", failures); abort(); }
}

// RayNeo AI's device snapshot names the glasses by a plain "id" (specs: the fourteen RNDevice fields; the values here are
// the spec's synthetic snapshot D, not a real device). It is hidden wherever the snapshot travels, with or without the
// other fields around it: the key rule hides every key that is just "id". This fails without that rule.
static void TestDeviceRecordId(void) {
    NSDictionary *snap = @{@"id": @"102030405060", @"name": @"Demo", @"mainBtMAC": @"", @"isConnected": @YES, @"bondState": @"bonded",
                           @"bleState": @"clientReady", @"mfiState": @"disconnected", @"brState": @"disconnected", @"deviceType": @6,
                           @"glassesSn": @"", @"allowNewAccountBind": @1, @"mfiSerialNumber": @"", @"advPairState": @2, @"prescription": @0};
    NSDictionary *one = TIOWireLogJSON(snap);
    assert([one[@"id"] isEqualToString:@"<redacted len=12>"]);
    assert([one[@"name"] isEqualToString:@"<redacted len=4>"] && [one[@"prescription"] isEqualToString:@"<hidden number>"] && [one[@"bondState"] isEqualToString:@"bonded"] && [one[@"deviceType"] isEqual:@6]);
    // As rayneonet_getConnectedDevices returns it, as an event's device map, as connect's arguments, and as JSON text.
    NSArray *list = TIOWireLogJSON(@[snap, snap]);
    assert([list[0][@"id"] isEqualToString:@"<redacted len=12>"] && [list[1][@"id"] isEqualToString:@"<redacted len=12>"]);
    NSDictionary *event = TIOWireLogJSON(@{@"eventType": @"bleStateChanged", @"device": snap});
    assert([event[@"device"][@"id"] isEqualToString:@"<redacted len=12>"] && [event[@"eventType"] isEqualToString:@"bleStateChanged"]);
    NSDictionary *connect = TIOWireLogJSON(@{@"device": @{@"id": @"102030405060", @"isPair": @NO, @"bleState": @"disconnected"}});
    assert([connect[@"device"][@"id"] isEqualToString:@"<redacted len=12>"] && [connect[@"device"][@"isPair"] isEqual:@NO]);
    NSString *text = TIOWireLogJSON([[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:@{@"device": snap} options:0 error:nil]
                                                          encoding:NSUTF8StringEncoding]);
    assert([text rangeOfString:@"102030405060"].location == NSNotFound);
    // A map that shares no field with the snapshot, as a newer RayNeo AI could send it.
    assert([TIOWireLogJSON(@{@"peer": @{@"id": @"102030405060", @"isPair": @NO}})[@"peer"][@"id"] isEqualToString:@"<redacted len=12>"]);
    // Ids with a name of their own stay readable beside it.
    NSDictionary *row = TIOWireLogJSON(@{@"id": @12345, @"deviceType": @6, @"businessId": @9, @"taskId": @"abcdef12"});
    assert([row[@"businessId"] isEqual:@9] && [row[@"taskId"] isEqualToString:@"abcdef12"] && [row[@"deviceType"] isEqual:@6]);
}

// The free-text rule joins each name's words with _, . or -, as the key rule ignores separators. This fails with the
// old separators (device.id=, key.alias=, api-key= and the rest were written as they are).
static void TestFreeTextSeparators(void) {
    for (NSString *name in @[@"device-id", @"device.id", @"key-alias", @"key.alias", @"app-cert", @"app.cert", @"account-id", @"user.id",
                             @"api-key", @"app.key", @"access-key", @"secret.key", @"serial-number", @"mac-address"]) {
        assert(TIOWireLogKeyIsSensitive(name));
        NSString *out = TIOWireLogJSON([NSString stringWithFormat:@"note %@=abcdefgh1234, end", name]);
        assert([out rangeOfString:@"abcdefgh1234"].location == NSNotFound && [out hasSuffix:@", end"]);
        NSString *colon = TIOWireLogJSON([NSString stringWithFormat:@"note %@: abcdefgh1234, end", name]);
        assert([colon rangeOfString:@"abcdefgh1234"].location == NSNotFound);
    }
    // One line for each name of the rule: its words run together or joined by _, . or -, before "=" and before ":". Nothing else changes.
    for (NSArray<NSString *> *words in @[
             @[@"api", @"key"],
             @[@"app", @"key"],
             @[@"access", @"key"],
             @[@"secret", @"key"],
             @[@"mac", @"address"],
             @[@"key", @"alias"],
             @[@"app", @"cert"],
             @[@"serial", @"number"],
             @[@"device", @"id"],
             @[@"account", @"id"],
             @[@"user", @"id"],
             @[@"X-API", @"KEY"],   // as RayNeo AI 1.0.21 and 1.0.37 have it in their code
         ])
        for (NSString *between in @[@"", @"_", @".", @"-"]) {
            NSString *name = [words componentsJoinedByString:between];
            for (NSString *sign in @[@"=", @": "]) {
                NSString *out = TIOWireLogJSON([NSString stringWithFormat:@"note {%@%@abcdefgh1234, end", name, sign]);
                NSString *want = [NSString stringWithFormat:@"note {%@%@<redacted len=12>, end", name, sign];
                if (![out isEqualToString:want]) { fprintf(stderr, "free text: %s\n", out.UTF8String); assert([out isEqualToString:want]); }
            }
        }
    // "secret" alone begins "secret.key": the longer name is still found, alone, at the end of another name and before more of it.
    for (NSString *name in @[@"client-secret.key", @"my.secret.key", @"secret.key-old", @"secret.key.alias", @"x-secret", @"secret"])
        assert([TIOWireLogJSON([NSString stringWithFormat:@"note %@=abcdefgh1234, end", name]) isEqual:([NSString stringWithFormat:@"note %@=<redacted len=12>, end", name])]);
    // The second list, one line for each name: also with a space between the words and in capitals; as a text, as JSON text, as a piece of
    // JSON that is not whole, with escaped quotes, and with one more word after a dot.
    for (NSArray<NSString *> *words in @[
             @[@"private", @"key"],
             @[@"sign", @"key"],
             @[@"session", @"key"],
             @[@"auth", @"key"],
             @[@"auth", @"code"],
             @[@"device", @"mac"],
             @[@"device", @"sn"],
             @[@"bluetooth", @"address"],
         ])
        for (NSString *between in @[@"", @"_", @".", @"-", @" "]) for (int upper = 0; upper < 2; upper++) {
            NSString *name = [words componentsJoinedByString:between]; if (upper) name = name.uppercaseString;
            for (NSString *form in @[@"note %@=%@, end", @"note {%@: %@, end", @"{\"a\":1,\"%@\":\"%@\"}", @"cut {\"%@\":\"%@\", end", @"cut {\\\"%@\\\":\\\"%@\\\" end", @"note %@.old=%@ end", @"note %@.new-one: %@ end"]) {
                NSString *out = TIOWireLogJSON([NSString stringWithFormat:form, name, @"abcdefgh1234"]), *want = [NSString stringWithFormat:form, name, @"<redacted len=12>"];
                if (![out isEqualToString:want]) { fprintf(stderr, "second list: %s\n", out.UTF8String); assert([out isEqualToString:want]); }
            }
        }
    // Every name of the first list too with one more word after a dot.
    for (NSString *name in @[@"token", @"secret", @"secret.key", @"password", @"cookie", @"signature", @"credential", @"ticket", @"authorization", @"api.key", @"app_key", @"access-key", @"device.id", @"account_id", @"userId",
                             @"app.cert", @"key-alias", @"serial", @"serial.number", @"mac.address", @"uuid", @"id", @"identifier", @"sn", @"imei", @"address", @"deviceMac", @"glassesSn"])
        for (NSString *form in @[@"note %@.old=%@ end", @"note %@.old: %@ end"]) {
            NSString *out = TIOWireLogJSON([NSString stringWithFormat:form, name, @"abcdefgh1234"]), *want = [NSString stringWithFormat:form, name, @"<redacted len=12>"];
            if (![out isEqualToString:want]) { fprintf(stderr, "dot: %s\n", out.UTF8String); assert([out isEqualToString:want]); }
        }
    // The second pass takes nothing back: the value of a name inside the value of another one stays hidden.
    for (NSString *t in @[@"session key: token: abcdefgh1234", @"token.old: secret: abcdefgh1234", @"device sn: password=abcdefgh1234"]) assert([TIOWireLogJSON(t) rangeOfString:@"abcdefgh1234"].location == NSNotFound);
    // A listed name whose value is a listed name with a value: all of it is hidden, up to eight names deep, also with quotes. A
    // credential name's whole value goes up to the comma, so a last value too short for the pair rule is hidden with it. These texts end with
    // ", end" because " end" after a space is part of a credential name's whole value.
    for (NSArray<NSString *> *row in @[@[@"note secret.key: token: abcdefgh1234, end", @"note secret.key: <redacted len=19>, end"], @[@"api.key: token=abcdefgh1234, end", @"api.key: <redacted len=18>, end"],
                                       @[@"sn: token: secret: abcdefgh1234, end", @"sn: <redacted len=27>, end"], @[@"secret.key: session key: abcdefgh1234, end", @"secret.key: <redacted len=25>, end"],
                                       @[@"secret.key: token.old: abcdefgh1234, end", @"secret.key: <redacted len=23>, end"], @[@"cut \"deviceId\": \"token\": \"abcdefgh1234\" end", @"cut \"deviceId\": \"<redacted len=21>\" end"],
                                       @[@"note token: secret: ab, end", @"note token: <redacted len=10>, end"]])
        if (![TIOWireLogJSON(row[0]) isEqual:row[1]]) { fprintf(stderr, "name in a name: %s\n", [TIOWireLogJSON(row[0]) UTF8String]); assert([TIOWireLogJSON(row[0]) isEqual:row[1]]); }
    // Ordinary text stays as it is.
    for (NSString *t in @[@"keyboard: qwertz-layout", @"session keyboard: qwertz-layout", @"sessionKeyboard=qwertz-layout", @"author code review: finished", @"author-code=reviewed", @"session started: 12:30:45", @"session.started: yesterday",
                          @"the design key: chartreuse", @"design-key=chartreuse", @"deviceSnapshot: complete", @"device snapshot: complete", @"device.snooze=tomorrow", @"deviceMachine=iPhone17", @"private keys are never logged", @"auth codec: opus-wide",
                          @"monkey.island: adventure", @"business.kind: firmware", @"bluetooth state: connected", @"the key is signed"])
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "ordinary text: %s\n", [TIOWireLogJSON(t) UTF8String]); assert([TIOWireLogJSON(t) isEqualToString:t]); }
    // The first list's two-word names with a space between the words too, and any name with two more words after a dot.
    unsigned wrong = 0;   // every row is tried and printed before the check
    for (NSArray<NSString *> *row in @[
             @[@"Serial Number: abcdefgh1234", @"Serial Number: <redacted len=12>"],
             @[@"API key: abcdefgh1234", @"API key: <redacted len=12>"],
             @[@"secret key = abcdefgh1234", @"secret key = <redacted len=12>"],
             @[@"access key: abcdefgh1234", @"access key: <redacted len=12>"],
             @[@"app key: abcdefgh1234", @"app key: <redacted len=12>"],
             @[@"Device Serial Number: abcdefgh1234", @"Device Serial Number: <redacted len=12>"],
             @[@"token.a.b=abcdefgh1234", @"token.a.b=<redacted len=12>"],
             @[@"token.a.b: abcdefgh1234", @"token.a.b: <redacted len=12>"],
             // As the value of another name, and the other way round (the pass for a name in a name).
             @[@"secret.key: api key: abcdefgh1234", @"secret.key: <redacted len=21>"],
             @[@"token.a.b: serial number: abcdefgh1234", @"token.a.b: <redacted len=27>"],
         ]) {
        NSString *out = TIOWireLogJSON(row[0]);
        if (![out isEqualToString:row[1]]) { fprintf(stderr, "first list, spaced or dotted: %s\n", out.UTF8String); wrong++; }
    }
    for (NSString *t in @[@"note key: abcdefgh1234", @"the monkey key: abcdefgh1234", @"session keyboard: abcdefgh1234", @"serial numbers: abcdefgh1234"])
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "ordinary text: %s\n", [TIOWireLogJSON(t) UTF8String]); wrong++; }
    assert(wrong == 0);
    // Words with another word between them stay readable.
    assert([TIOWireLogJSON(@"note device-type-id=abcdefgh1234 end") isEqualToString:@"note device-type-id=abcdefgh1234 end"]);
}

// ---- the pattern for named values against a simpler one ----
// A simpler pattern that is known to hide enough. It is here only to prove that nothing it hides can show: the recorder's starts a name once per
// run of name characters and takes it as a whole, which is faster but easy to get wrong. This one needs minutes for a long run, so
// the texts here are short. A later pattern may hide more than this one, never less.
static NSString *const OldPattern = @"((?<![A-Za-z0-9_-])_?id(?:entifier)?|[A-Za-z0-9_-]*(?:token|secret|password|passwd|cookie|signature|credential|ticket|authorization|authcode|api_?key|app_?key|access_?key|secret_?key|device[_-]?id|account[_-]?id|user[_-]?id|serial(?:_?number)?|mac_?address|uuid)[A-Za-z0-9_-]*"
    "|(?<![A-Za-z0-9_-])(?:(?:[A-Za-z0-9]+_)?(?:sn|mac|imei|udid)|address|bluetooth_?address)"
    "|(?<![A-Za-z0-9_-])[A-Za-z0-9]*[a-z0-9](?-i:Sn|SN|Mac|MAC|Imei|IMEI|Udid|UDID))"
    "(\\\\?\"?\\s*[:=]\\s*(?:Optional\\(\\s*)*\\\\?\"?)(?!<redacted)([^\"&\\s,}\\\\\\]]{4,})";
// The recorder's own pattern and every text that reaches it while the tests above run, taken as the recorder uses it.
static NSRegularExpression *PairPattern, *NestedPattern;
static NSMutableSet<NSString *> *PairTexts;
static NSArray *(*PriorMatches)(id, SEL, NSString *, NSMatchingOptions, NSRange);
static NSArray *WatchedMatches(NSRegularExpression *re, SEL cmd, NSString *text, NSMatchingOptions options, NSRange range) {
    // The first pass: its own pattern and the one for a name in a name, which hide what either finds. The other, with "private" in it, is not needed here.
    if ([re.pattern containsString:@"{1,8}+"]) @synchronized (PairTexts) { NestedPattern = re; }
    if ([re.pattern containsString:@"credential|ticket"] && ![re.pattern containsString:@"private"]) @synchronized (PairTexts) { PairPattern = re; if (text.length <= 400) [PairTexts addObject:[text copy]]; }
    return PriorMatches(re, cmd, text, options, range);
}
static Method MatchesMethod(void) { return class_getInstanceMethod(NSRegularExpression.class, @selector(matchesInString:options:range:)); }
static void WatchPattern(void) { PairTexts = [NSMutableSet new]; PriorMatches = (void *)method_setImplementation(MatchesMethod(), (IMP)WatchedMatches); }
static NSIndexSet *HiddenBy(NSRegularExpression *re, NSString *text) {
    NSMutableIndexSet *out = [NSMutableIndexSet new];
    for (NSTextCheckingResult *hit in [re matchesInString:text options:0 range:NSMakeRange(0, text.length)]) [out addIndexesInRange:[hit rangeAtIndex:3]];
    return out;
}
static uint32_t Dice(uint32_t n) { static uint32_t x = 39; x = x * 1664525 + 1013904223; return (x >> 16) % n; }   // the same texts in every run
static NSString *Pick(NSArray<NSString *> *a) { return a[Dice((uint32_t)a.count)]; }
static NSString *NameRun(NSUInteger n) { static const char c[] = "abcdefXYZ0189_-"; NSMutableString *s = [NSMutableString new]; while (s.length < n) [s appendFormat:@"%c", c[Dice(sizeof c - 1)]]; return s; }
static void TestOldPatternStillHidden(void) {
    method_setImplementation(MatchesMethod(), (IMP)PriorMatches);
    NSRegularExpression *old = [NSRegularExpression regularExpressionWithPattern:OldPattern options:NSRegularExpressionCaseInsensitive error:nil], *now = PairPattern;
    assert(old && now && now != old && NestedPattern);
    NSArray<NSString *> *words = @[@"token", @"Secret", @"password", @"passwd", @"cookie", @"signature", @"credential", @"ticket", @"Authorization", @"authcode", @"api_key", @"appKey", @"access_key", @"secretkey", @"device-id",
                                   @"deviceId", @"account_id", @"userId", @"serial", @"serialNumber", @"serial_number", @"mac_address", @"macAddress", @"UUID"];
    NSArray<NSString *> *whole = @[@"id", @"_id", @"identifier", @"sn", @"SN", @"bt_mac", @"mac", @"imei", @"udid", @"address", @"bluetoothAddress", @"bluetooth_address", @"deviceMac", @"glassesSn", @"phoneIMEI", @"asn", @"machine", @"valid", @"task_id",
                                   @"to\u212aen", @"\u017fecret", @"\u4ee4\u724ctoken"];   // letters that count as k and s when the case is ignored
    NSArray<NSString *> *separators = @[@"=", @":", @" = ", @": ", @"\":\"", @"\\\":\\\"", @"=\"", @": Optional(\"", @" : Optional( Optional(", @"\n:\t", @" ", @"", @",", @"=="];
    NSArray<NSString *> *values = @[@"secret99", @"R1234567", @"AA:BB:CC:DD:EE:FF", @"abc", @"a-b_c", @"0123456789abcdef", @"<redacted len=8>", @"token=secret99", @"\u4ee4\u724c12345"];
    NSArray<NSString *> *around = @[@"", @" ", @"\"", @"{\"", @"&", @", ", @"-", @"_", @"x", @"/", @"\U0001F600", @"<CBPeripheral: 0x1, "];
    NSMutableArray<NSString *> *made = [NSMutableArray new];
    // Keys of every length from 1 to 300 characters, with the word at the start, inside and at the end.
    for (NSUInteger n = 1; n <= 300; n++) for (int place = 0; place < 3; place++) {
        NSString *word = Pick(words);
        NSUInteger rest = n > word.length ? n - word.length : 0, before = place == 0 ? 0 : place == 2 ? rest : rest / 2;
        NSString *key = [[[NameRun(before) stringByAppendingString:word] stringByAppendingString:NameRun(rest - before)] substringToIndex:n];
        [made addObject:[NSString stringWithFormat:@"%@=secret99", key]];
        if (n <= 100) [made addObject:[NSString stringWithFormat:@"%@%@%@%@%@", Pick(around), key, Pick(separators), Pick(values), Pick(around)]];
    }
    // Several names, separators and values in one text.
    for (int i = 0; i < 3000; i++) {
        NSMutableString *t = [NSMutableString new];
        for (uint32_t k = 1 + Dice(4); k; k--) [t appendFormat:@"%@%@%@%@", Pick(around), Dice(3) ? Pick(Dice(2) ? words : whole) : NameRun(1 + Dice(20)), Pick(separators), Pick(values)];
        [made addObject:t];
    }
    // The record of TestLockPIN. The recorder hides it before this pattern, so none of the texts above may hold it; here it is given to both
    // patterns as it would look, alone and as a named value. Then the unlock record, which does reach the pattern, and the serial number forms.
    TLKCommand q = {.request = 0x01020304, .token = 0x0a0b0c0d, .client = 0x11121314, .op = TLK_OP_SET_PIN, .pin = {7, 3, 9, 1}};
    NSData *wire = LockWire(q);
    NSString *carrier = [[NSString alloc] initWithData:wire encoding:NSUTF8StringEncoding], *record = [carrier substringFromIndex:10];
    q.op = TLK_OP_UNLOCK;
    NSString *unlock = [[NSString alloc] initWithData:LockWire(q) encoding:NSUTF8StringEncoding];
    NSMutableArray<NSString *> *special = [NSMutableArray new];
    for (NSString *v in @[carrier, record, HexOf(wire), [wire base64EncodedStringWithOptions:0], unlock, @"7391", @"R1234567", @"Optional(\"R1234567\")", @"<lock record, set PIN, request=16909060, len=74>"])
        for (NSString *name in @[@"", @"pin=", @"token=", @"\"payload\":\"", @"sn: ", @"glassesSn=", @"serialNumber = ", @"a, deviceMac: "]) [special addObject:[name stringByAppendingString:v]];
    for (NSString *t in PairTexts) assert(![t containsString:record] && ![t containsString:HexOf(wire)]);

    NSArray<NSArray *> *groups = @[@[@"texts of these tests", PairTexts.allObjects], @[@"PIN and serial number forms", special], @[@"made-up texts", made]];
    NSUInteger faults = 0;
    for (NSArray *group in groups) {
        NSUInteger hidden = 0;
        for (NSString *t in group[1]) @autoreleasepool {
            NSIndexSet *was = HiddenBy(old, t);
            if (!was.count) continue;
            hidden++;
            NSMutableIndexSet *both = [HiddenBy(now, t) mutableCopy]; [both addIndexes:HiddenBy(NestedPattern, t)];
            if (![both containsIndexes:was] && ++faults <= 5) fprintf(stderr, "the old pattern hid more: %s\n", t.UTF8String);
        }
        printf("%s: %lu, the old pattern hides something in %lu\n", [group[0] UTF8String], (unsigned long)[group[1] count], (unsigned long)hidden);
        assert(hidden >= 20);   // a group without hits would prove nothing
    }
    if (faults) { fprintf(stderr, "old and new pattern: %lu texts show more than before\n", (unsigned long)faults); abort(); }
}

// A secret word followed by a plural s or a value suffix still ends the name for the whole rule; a name with another word
// after the secret word stays on the pair rule.
static void TestC41CredentialWholePlural(void) {
    NSArray<NSArray<NSString *> *> *cases = @[
        @[@"cookies: a=1; b=2", @"cookies: <redacted len=8>"],
        @[@"credentials: user pass, ok", @"credentials: <redacted len=9>, ok"],
        @[@"tokenValue: abcd efgh", @"tokenValue: <redacted len=9>"],
        @[@"secrets: abcd efgh, ok", @"secrets: <redacted len=9>, ok"],
        @[@"api_key_values: abcd efgh, ok", @"api_key_values: <redacted len=9>, ok"],
        // Identifiers take no suffix: sn and mac as words of their own, as before.
        @[@"glassesSn: R12 345, ok", @"glassesSn: <redacted len=7>, ok"],
        @[@"device_mac: AA BB, ok", @"device_mac: <redacted len=5>, ok"],
        // Still on the pair rule: one token of four or more characters.
        @[@"tokenCount: 1234 items, ok", @"tokenCount: <redacted len=4> items, ok"],
        @[@"cookieEnabled: true", @"cookieEnabled: <redacted len=4>"]];
    for (NSArray<NSString *> *c in cases) {
        NSString *out = TIOWireLogJSON(c[0]);
        if (![out isEqualToString:c[1]]) { fprintf(stderr, "plural whole rule: %s -> %s, want %s\n", c[0].UTF8String, out.UTF8String, c[1].UTF8String); assert(0); }
    }
    for (NSString *t in @[@"authorizationStatus: 3", @"tokenCount: 12 items, ok", @"asn: 1234 x", @"tokens2: 12 ab"])
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "plural whole rule changed: %s -> %s\n", t.UTF8String, [TIOWireLogJSON(t) UTF8String]); assert(0); }
}

// The whole rule takes only the secret names and the listed identifiers, and only when the word ends the name; the rest
// keeps the pair rule, whose value is one token of four or more characters.
static void TestC41CredentialWholeNarrowed(void) {
    for (NSString *t in @[@"id=2 at=copy, ok", @"authorizationStatus: 3", @"tokenCount: 12 items, ok",
                          @"passwordSet: yes", @"asn: 1234 x"])
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "narrowed whole rule changed: %s -> %s\n", t.UTF8String, [TIOWireLogJSON(t) UTF8String]); assert(0); }
    NSArray<NSArray<NSString *> *> *cases = @[
        @[@"accessToken: abcd efgh", @"accessToken: <redacted len=9>"],
        @[@"auth_token=abcd efgh&x=1", @"auth_token=<redacted len=9>&x=1"],
        @[@"sessionCookie: a=1; b=2, ok", @"sessionCookie: <redacted len=8>, ok"],
        @[@"glassesSn: R12 345, ok", @"glassesSn: <redacted len=7>, ok"],
        @[@"device_mac: AA BB, ok", @"device_mac: <redacted len=5>, ok"],
        // On the pair rule: one token of four or more characters. address is a pair name, so its first token stays hidden
        // (pair is unchanged); the rest of the line is readable again.
        @[@"address: 10.0.0.2 port 80, ok", @"address: <redacted len=8> port 80, ok"],
        // cookieEnabled holds "cookie", a pair name: "true" has four characters, so pair hides it.
        @[@"cookieEnabled: true", @"cookieEnabled: <redacted len=4>"],
        // tokenCount and uuid: the same.
        @[@"tokenCount: 1234 items, ok", @"tokenCount: <redacted len=4> items, ok"],
        @[@"uuid: 1234abcd and more", @"uuid: <redacted len=8> and more"],
        @[@"id=ABCDEF12 at=copy", @"id=<redacted len=8> at=copy"]];
    for (NSArray<NSString *> *c in cases) {
        NSString *out = TIOWireLogJSON(c[0]);
        if (![out isEqualToString:c[1]]) { fprintf(stderr, "narrowed whole rule: %s -> %s, want %s\n", c[0].UTF8String, out.UTF8String, c[1].UTF8String); assert(0); }
    }
}

// The credential and identifier names that wirelog.info.body says are replaced hide their whole value in free text, as the contact
// and network names do, in the same union; the value shapes (Bearer, Basic, JWT, MAC) join that union, so a value that begins with one is
// not cut short. Every value here is made up.
static void TestC41CredentialWhole(void) {
    NSArray<NSArray<NSString *> *> *cases = @[
        @[@"token: abcd efgh", @"token: <redacted len=9>"],
        @[@"Cookie: sid=abcd1234; auth=efgh5678", @"Cookie: <redacted len=27>"],
        @[@"Authorization: Basic ab;cd", @"Authorization: <redacted len=11>"],
        @[@"Authorization: Bearer abc123;def ghi\nnext", @"Authorization: <redacted len=21>\nnext"],
        @[@"password = correct horse battery, ok", @"password = <redacted len=21>, ok"],
        @[@"device_id: AB 12 CD, ok", @"device_id: <redacted len=8>, ok"],
        @[@"serial number: R12 345\nnext", @"serial number: <redacted len=7>\nnext"],
        @[@"sn=R12 345&x=1", @"sn=<redacted len=7>&x=1"],
        @[@"session key: abcd efgh, ok", @"session key: <redacted len=9>, ok"],
        // An old pair case, unchanged: a query string's value ends at &.
        @[@"device_id=ABCDEF12&x=1", @"device_id=<redacted len=8>&x=1"]];
    for (NSArray<NSString *> *c in cases) {
        NSString *out = TIOWireLogJSON(c[0]);
        if (![out isEqualToString:c[1]]) { fprintf(stderr, "credential whole value: %s -> %s, want %s\n", c[0].UTF8String, out.UTF8String, c[1].UTF8String); assert(0); }
    }
    for (NSString *t in @[@"keyboard: abcd efgh", @"latency: 1234 ms", @"snapshot: abcd efgh", @"session keyboard: qwertz layout", @"author code review: finished"])
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "benign credential text changed: %s -> %s\n", t.UTF8String, [TIOWireLogJSON(t) UTF8String]); assert(0); }
}

// An Authorization value is hidden whole, to the end of its field or line, not only its first word; and Basic or Bearer with a
// credential, without the name, to the end of the field. Every credential here is made up.
static void TestC41AuthorizationWhole(void) {
    NSString *basic = @"Basic dXNlcjpwYXNzd29yZA==", *bearer = @"Bearer abc.DEF-ghi_123 jkl";
    for (NSString *value in @[basic, bearer]) {
        NSString *hidden = [NSString stringWithFormat:@"<redacted len=%lu>", (unsigned long)value.length];
        NSArray<NSArray<NSString *> *> *cases = @[
            @[[@"Authorization: " stringByAppendingString:value], [@"Authorization: " stringByAppendingString:hidden]],
            @[[NSString stringWithFormat:@"Authorization: %@\r\nHost: h.example", value], [NSString stringWithFormat:@"Authorization: %@\r\nHost: h.example", hidden]],
            @[[NSString stringWithFormat:@"Proxy-Authorization=%@&x=1", value], [NSString stringWithFormat:@"Proxy-Authorization=%@&x=1", hidden]],
            // ' does not end a credential's value (the whole rule), so a closing quote and what follows on the line go too.
            @[[NSString stringWithFormat:@"curl -H 'authorization: %@' x", value], [NSString stringWithFormat:@"curl -H 'authorization: <redacted len=%lu>", (unsigned long)value.length + 3]],
            @[[NSString stringWithFormat:@"{\"Authorization\":\"%@\", \"x\":1", value], [NSString stringWithFormat:@"{\"Authorization\":\"%@\", \"x\":1", hidden]]];
        for (NSArray<NSString *> *c in cases) {
            NSString *out = TIOWireLogJSON(c[0]);
            if (![out isEqualToString:c[1]]) { fprintf(stderr, "authorization: %s -> %s, want %s\n", c[0].UTF8String, out.UTF8String, c[1].UTF8String); assert(0); }
        }
    }
    // A map's Authorization key was already hidden whole by the key rule.
    assert([TIOWireLogJSON(@{@"Authorization": basic})[@"Authorization"] isEqualToString:@"<redacted len=26>"]);
    // Without the name: the scheme, its credential and the rest of the field.
    assert([TIOWireLogJSON(@"sent Basic dXNlcjpwYXNzd29yZA== twice, then stopped") isEqualToString:@"sent <redacted len=32>, then stopped"]);
    // A Bearer word that is no credential hides only itself, as before the change.
    assert([TIOWireLogJSON(@"bearer connected to the phone") isEqualToString:@"<redacted len=16> to the phone"]);
    // A name with more words after its credential word keeps the pair rule, so a short status stays readable again.
    assert([TIOWireLogJSON(@"authorizationStatus: 3") isEqualToString:@"authorizationStatus: 3"]);
    // Text that only mentions the words stays.
    for (NSString *t in @[@"Bearer of good news, long text", @"basic mode on, more", @"the authorization page is open",
                          @"Basic settings changed on the glasses", @"basic information about the update"])
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "authorization text changed: %s -> %s\n", t.UTF8String, [TIOWireLogJSON(t) UTF8String]); assert(0); }
}

// Contact, sign-in, network and place names are hidden by the key rule and in free text, as whole words only; a MAC address in
// free text is hidden by its shape. Every value here is made up.
static void TestC41PrivateNames(void) {
    NSArray<NSString *> *keys = @[@"ssid", @"SSID", @"wifiSsid", @"wifi_ssid", @"bssid", @"BSSID", @"phone", @"userPhone", @"phoneNumber", @"phone_number", @"phonenumber",
                                  @"PHONE_NUMBER", @"mobile", @"contactMobile", @"tel", @"homeTel", @"email", @"userEmail", @"emailAddress", @"EMAIL", @"pin", @"pinCode", @"PIN_CODE",
                                  @"otp", @"otpCode", @"passcode", @"passCode", @"verifyCode", @"verify_code", @"verifycode", @"smsCode", @"sms_code", @"captcha", @"captchaCode"];
    for (NSString *k in keys) {
        if (!TIOWireLogKeyIsSensitive(k)) { fprintf(stderr, "key not hidden: %s\n", k.UTF8String); assert(0); }
        NSDictionary *j = TIOWireLogJSON(@{k: @"abcdefgh1234"});
        assert([[j.allValues.firstObject description] hasPrefix:@"<redacted"]);
    }
    // Places: hidden by IsPlaceName and IsLocationValue (a number without its length), not by the key rule.
    for (NSString *k in @[@"latitude", @"longitude", @"lat", @"lng", @"lon", @"location", @"coordinate", @"coordinates", @"userLocation"]) {
        NSDictionary *j = TIOWireLogJSON(@{k: @"48.213482,16.482134", @"n": @{k: @48.213482}});
        NSString *all = j.description;
        if ([all containsString:@"48.21"]) { fprintf(stderr, "place not hidden: %s\n", k.UTF8String); assert(0); }
    }
    // A location as a list of numbers or texts goes too; a list of maps keeps its shape, its fields judged by their names.
    for (id v in @[@[@48.213482, @16.482134], @[@"48.213482", @"16.482134"]]) assert(![[TIOWireLogJSON(@{@"location": v}) description] containsString:@"48.21"]);
    NSDictionary *fix = TIOWireLogJSON(@{@"location": @[@{@"latitude": @48.213482, @"accuracy": @5}]});
    assert([fix[@"location"][0][@"accuracy"] isEqual:@5] && [fix[@"location"][0][@"latitude"] isEqualToString:@"<hidden number>"]);
    // Words that only look like them stay readable, as keys and as names in free text.
    NSArray<NSString *> *benign = @[@"pinned", @"shipping", @"latency", @"LATENCY", @"telemetry", @"spinner", @"mapping", @"hotel", @"telnet", @"template", @"colon",
                                    @"flat", @"plateau", @"pinyin", @"opinion", @"otpless", @"emails2", @"phoneTotalDurationMs", @"mobileNetwork", @"telCount"];
    for (NSString *k in benign) {
        if (TIOWireLogKeyIsSensitive(k)) { fprintf(stderr, "benign key hidden: %s\n", k.UTF8String); assert(0); }
        NSString *t = [NSString stringWithFormat:@"note %@=abcdefgh1234 end", k];
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "benign text changed: %s\n", t.UTF8String); assert(0); }
    }
    // Free text: each name, with = and with ": ", in a quoted pair, and camel or snake case.
    for (NSString *k in [keys arrayByAddingObjectsFromArray:@[@"latitude", @"longitude", @"lat", @"lng", @"lon", @"location", @"coordinate", @"coordinates", @"userLocation", @"wifiSSIDName"]]) {
        // A comma ends the value for both rules (the names below hide the whole value up to the end of its field).
        for (NSString *form in @[@"note %@=abcdefgh1234, end", @"note %@: abcdefgh1234, end", @"{\"%@\":\"abcdefgh1234\", \"x\":1"]) {
            NSString *t = [NSString stringWithFormat:form, k], *out = TIOWireLogJSON(t);
            if ([out containsString:@"abcdefgh1234"]) { fprintf(stderr, "free text not hidden: %s -> %s\n", t.UTF8String, out.UTF8String); assert(0); }
            assert([out hasSuffix:@", end"] || [out hasSuffix:@"\"x\":1"]);
        }
    }
    // These names hide the whole value to the end of its field or line, not only its first word; the place names keep the
    // pair rule; look-alike names stay readable.
    NSArray<NSArray<NSString *> *> *whole = @[
        @[@"phone: +1 555 123 4567\nnext", @"phone: <redacted len=15>\nnext"],
        @[@"contact_mobile=+44 20 7946 0000&x=1", @"contact_mobile=<redacted len=16>&x=1"],
        @[@"ssid: My Home Wifi, rssi -60", @"ssid: <redacted len=12>, rssi -60"],
        @[@"{\"wifiSSID\":\"My Home Wifi\",\"band\":5}", @"{\"band\":5,\"wifiSSID\":\"<redacted len=12>\"}"],
        @[@"userEmail: jo doe@example.com, ok", @"userEmail: <redacted len=18>, ok"],
        // ' and ; are part of the value: they do not end it early.
        @[@"email: o'brien@example.com", @"email: <redacted len=19>"],
        @[@"pin=12;34", @"pin=<redacted len=5>"],
        @[@"note pin: 12;34 56, x", @"note pin: <redacted len=8>, x"],
        // A dotted name the pair rule's second pass (more) hides: still hidden here, since all four rules' ranges are hidden as one.
        @[@"user.email.old=abcd1234 end", @"user.email.old=<redacted len=8> end"],
        @[@"pin = 12 34\r\nnext", @"pin = <redacted len=5>\r\nnext"],
        @[@"verify_code: 123 456 end", @"verify_code: <redacted len=11>"],
        @[@"phoneNumber: 555 0100 end", @"phoneNumber: <redacted len=12>"]];
    for (NSArray<NSString *> *c in whole) {
        NSString *out = TIOWireLogJSON(c[0]);
        if (![out isEqualToString:c[1]]) { fprintf(stderr, "whole value: %s -> %s, want %s\n", c[0].UTF8String, out.UTF8String, c[1].UTF8String); assert(0); }
    }
    for (NSString *t in @[@"pinned: the first three tiles, more", @"phoneTotalDurationMs: 48213 ms, ok", @"telemetry: on for two days", @"shipping: next week sometime"])
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "benign whole value changed: %s -> %s\n", t.UTF8String, [TIOWireLogJSON(t) UTF8String]); assert(0); }
    assert([TIOWireLogJSON(@"location: 48.21, 16.48") isEqualToString:@"location: <redacted len=5>, 16.48"]);   // the pair rule, as before
    // MAC addresses in free text, by their shape; times, dates, UUIDs and IPv6 stay.
    assert([TIOWireLogJSON(@"link to AA:BB:CC:DD:EE:0F up") isEqualToString:@"link to <redacted len=17> up"]);
    assert([TIOWireLogJSON(@"peer aa-bb-cc-dd-ee-0f, rssi -60") isEqualToString:@"peer <redacted len=17>, rssi -60"]);
    for (NSString *t in @[@"addr:AA:BB:CC:DD:EE:0F", @"bdAddr=AA:BB:CC:DD:EE:0F x", @"RayNeo-AA:BB:CC:DD:EE:0F"])
        if ([TIOWireLogJSON(t) containsString:@"EE:0F"]) { fprintf(stderr, "MAC address not hidden: %s\n", t.UTF8String); assert(0); }
    for (NSString *t in @[@"at 12:34:56 on 2026-12-17", @"id 11111111-2222-3333-4444-555555555555 x", @"ip fe80::1:2:3:4:5 x", @"mixed AA:BB-CC:DD:EE:FF x",
                          @"seven AA:BB:CC:DD:EE:FF:11 x", @"before 1A:AA:BB:CC:DD:EE:FF x", @"ver 1.2.3.4.5.6 x"])
        if (![TIOWireLogJSON(t) isEqualToString:t]) { fprintf(stderr, "not a MAC address, changed: %s\n", t.UTF8String); assert(0); }
}

int main(void) {
    @autoreleasepool {
        WatchPattern();
        TestDeviceRecordId();
        TestFreeTextSeparators();
        TestCertificateAnswer();
        TestFirmwarePieces();
        TestFirmwareUnknownForms();
        TestLockInUpdate(); TestOddForms();
        TestAppIdentity();
        TestAppIdentityFreeText();
        TestAppIdentityShape();
        TestNativeNote();
        TestRedaction();
        TestJSON();
        TestSpecFixtures();
        TestDecoder();
        TestChannelPolicy(); TestHealthBySize(); TestEvidenceBySize();
        TestWriter();
        TestPassivity();
        TestOrigin(); TestFlashCopySkipped(); TestScreenshot();
        TestSizeOnly();
        TestTextNames(); TestTextTraffic(); TestUpdateStopWords(); TestHeadingFrames(); TestTextOtherWays(); TestTextFrames(); TestFramesOtherFields(); TestPrivateCards(); TestLauncherFrames(); TestBoardFrames(); TestShellCanary(); TestUnreadableFrames(); TestLinkMessages(); TestOtherBusinesses(); TestPlaces(); TestPrivateNames(); TestOtherTrafficUnchanged();
        TestNaming();
        TestWriteFails();
        TestBacklogBound();
        TestUnreadObjects();
        TestForwarded();
        TestNewerShapes();
        TestSnapContainers();
        TestPrivacy();
        TestMainThreadHop();
        TestProtocolBytes();
        TestLockPIN();
        TestC41PrivateNames();
        TestC41AuthorizationWhole();
        TestC41CredentialWhole();
        TestC41CredentialWholeNarrowed();
        TestC41CredentialWholePlural();
        TestOldPatternStillHidden();
        puts("WireLogTests: PASS");
    }
    return 0;
}
