#import "WireLog.h"
#import "DownloadOnlySafety.h"
#import "lock_codec.h"
#import "heading_codec.h"
#include "board/tb_cfg.h"
#import "TIOLanguage.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <pthread.h>
#import <stdatomic.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <math.h>
#import <errno.h>
#import <CommonCrypto/CommonDigest.h>

// ============================================================ constants and state
static const unsigned long long kDefaultRotate = 20ull << 20;   // 20 MB per file
static const unsigned long long kDefaultCap = 200ull << 20;     // 200 MB in total
static const NSUInteger kFlushBytes = 64 * 1024;
static const NSUInteger kMaxPending = 8u << 20;                  // queued estimate; beyond it records are dropped and counted
static const NSUInteger kHeadBytes = 32;                         // bytes kept as hex outside the glasses protocol; the rest only as length and SHA-256
static const NSUInteger kHexCap = 65536;                         // glasses protocol frames: hex in full up to this per field
static const NSUInteger kItemCap = 4096;
static const NSUInteger kUnknownCap = 1024;                       // a payload in a record without any business id: in full only up to this
static const int kDepthCap = 16;
static NSString *const kAutoStartKey = @"TIOWireLogAutoStart";

static atomic_bool gActive;
static atomic_ullong gSeq, gRecords, gDropped, gPending, gBytes;
static atomic_bool gFault, gFailed; // gFailed: the observer threw; queued records are discarded
static NSLock *Lock(void) { static NSLock *l; static dispatch_once_t o; dispatch_once(&o, ^{ l = [NSLock new]; }); return l; }
static NSString *gDisabledReason;       // under Lock
static NSMutableSet<NSString *> *gWrapped; // under Lock
static NSString *gBridgeChannel;        // under Lock
static NSString *gCurrentFile;          // under Lock
static NSURL *gDirOverride;             // under Lock

static dispatch_queue_t Q(void) {
    static dispatch_queue_t q; static dispatch_once_t o;
    dispatch_once(&o, ^{ q = dispatch_queue_create("org.turboio.wirelog", DISPATCH_QUEUE_SERIAL); });
    return q;
}

// ============================================================ redaction
static NSArray<NSString *> *Words(NSString *key) {
    NSMutableArray<NSString *> *out = [NSMutableArray new];
    NSMutableString *cur = [NSMutableString new];
    NSUInteger n = key.length;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [key characterAtIndex:i];
        BOOL upper = c >= 'A' && c <= 'Z', lower = c >= 'a' && c <= 'z', digit = c >= '0' && c <= '9';
        if (!upper && !lower && !digit) { if (cur.length) { [out addObject:[cur copy]]; [cur setString:@""]; } continue; }
        if (upper && cur.length) {
            // Word boundaries: fooBar -> foo|Bar, APIKey -> API|Key. cur holds lowercase, so look at the source.
            unichar src = [key characterAtIndex:i - 1];
            BOOL prevUpper = src >= 'A' && src <= 'Z';
            BOOL nextLower = i + 1 < n && [key characterAtIndex:i + 1] >= 'a' && [key characterAtIndex:i + 1] <= 'z';
            if (!prevUpper || nextLower) { [out addObject:[cur copy]]; [cur setString:@""]; }
        }
        [cur appendFormat:@"%C", (unichar)(upper ? c + 32 : c)];
    }
    if (cur.length) [out addObject:[cur copy]];
    return out;
}

// Hard: the key alone marks the value as a credential. Soft: a bare "key", "session" or "sign" is only
// a credential when its value looks like one (long, no spaces), so {key:"brightness"} stays readable.
static NSSet<NSString *> *HardWords(void) {
    static NSSet *w; static dispatch_once_t o;
    dispatch_once(&o, ^{
        w = [NSSet setWithArray:@[@"token", @"tokens", @"auth", @"authorization", @"authorisation", @"secret", @"secrets",
                                  @"password", @"passwd", @"pwd", @"cookie", @"cookies", @"signature", @"signatures",
                                  @"ticket", @"tickets", @"credential", @"credentials", @"bearer", @"jwt"]];
    });
    return w;
}
// Words that name a device or person identifier: sn, serial(Number), mac(Address), uuid.
static NSSet<NSString *> *IdentifierWords(void) {
    static NSSet *w; static dispatch_once_t o;
    dispatch_once(&o, ^{ w = [NSSet setWithArray:@[@"sn", @"serial", @"mac", @"uuid", @"udid", @"imei"]]; });
    return w;
}
// ONE list for the key rule (TIOWireLogKeyIsSensitive: the words run together, "deviceid", anywhere in a key) and the
// free-text rule (RedactStringAt's pair pattern: the words joined by an optional _, . or -, "device[_.-]?id", inside a
// name before = or :), so the two cannot drift apart. Each entry is one identifier name split into its words.
// appcert: RayNeo AI 1.0.37's app certificate (appCertWire); keyalias: the name of its Keychain key (keyAlias).
static NSArray<NSArray<NSString *> *> *IdentifierNames(void) {
    static NSArray *n; static dispatch_once_t o;
    dispatch_once(&o, ^{ n = @[@[@"device", @"id"], @[@"account", @"id"], @[@"user", @"id"], @[@"app", @"cert"], @[@"key", @"alias"]]; });
    return n;
}
// Names of the user's contact, sign-in and network data, written as two words. Like IdentifierNames they go to both rules
// (the key rule's run-together match and the free-text pair pattern), but they are no identifiers, so TIOWireLogIdentifierNames leaves
// them out. One-word names of the same kind are PrivateWords.
static NSArray<NSArray<NSString *> *> *PrivatePairNames(void) {
    static NSArray *n; static dispatch_once_t o;
    dispatch_once(&o, ^{ n = @[@[@"phone", @"number"], @[@"pass", @"code"], @[@"verify", @"code"], @[@"sms", @"code"]]; });
    return n;
}
// Whole words that mark the value as the user's: Wi-Fi network names, mail addresses, PINs and one-time codes. A word counts only
// whole (pinned, shipping, telemetry stay readable). Places are IsPlaceName's and IsLocationValue's: they hide a number without its
// length.
static NSArray<NSString *> *PrivateWordList(void) {
    return @[@"ssid", @"bssid", @"email", @"pin", @"otp", @"passcode", @"captcha"];
}
// A phone number's words count only as the last word of a name (phone, userPhone, contact_mobile, homeTel) or before "number"
// (PrivatePairNames): RayNeo's phoneTotalDurationMs is a time, not a number to call.
static NSArray<NSString *> *PhoneWordList(void) { return @[@"phone", @"mobile", @"tel"]; }
static NSSet<NSString *> *PrivateWords(void) {
    static NSSet *w; static dispatch_once_t o;
    dispatch_once(&o, ^{ w = [NSSet setWithArray:PrivateWordList()]; });
    return w;
}
NSArray<NSString *> *TIOWireLogIdentifierNames(void) {
    NSMutableArray<NSString *> *out = [NSMutableArray new];
    for (NSArray<NSString *> *name in IdentifierNames()) [out addObject:[name componentsJoinedByString:@"_"]];
    return out;
}
BOOL TIOWireLogKeyIsSensitive(NSString *key) {
    if (![key isKindOfClass:NSString.class] || !key.length) return NO;
    static NSArray<NSString *> *suffixes; static NSSet<NSString *> *benignKey; static dispatch_once_t o;
    dispatch_once(&o, ^{
        suffixes = @[@"token", @"secret", @"password", @"passwd", @"cookie", @"credential", @"credentials", @"signature",
                     @"authcode", @"authkey", @"apikey", @"appkey", @"accesskey", @"secretkey", @"privatekey", @"signkey", @"sessionkey"];
        benignKey = [NSSet setWithArray:@[@"monkey", @"turkey", @"hockey", @"donkey", @"whiskey", @"jockey", @"hotkey"]];
    });
    NSArray<NSString *> *words = Words(key);
    NSMutableString *joined = [NSMutableString new];
    for (NSString *w in words) {
        if ([HardWords() containsObject:w] || [IdentifierWords() containsObject:w] || [PrivateWords() containsObject:w]) return YES;
        [joined appendString:w];
    }
    if ([PhoneWordList() containsObject:words.lastObject ?: @""]) return YES;
    // Device, account and user identifiers and RayNeo AI 1.0.37's app identity (IdentifierNames): deviceId, device_id,
    // accountId, userId, bindDeviceIdList, appCertWire, keyAlias.
    for (NSArray<NSString *> *name in [IdentifierNames() arrayByAddingObjectsFromArray:PrivatePairNames()]) if ([joined containsString:[name componentsJoinedByString:@""]]) return YES;
    // A key that is just "id" (id, ID, _id): the stock app passes device identifiers under it. taskId and businessId stay readable.
    if ([joined isEqualToString:@"id"]) return YES;
    // "identifier" alone: CBPeripheral and CBCentral carry the device's ID under it. bundleIdentifier stays readable.
    if ([joined isEqualToString:@"identifier"]) return YES;
    if ([joined isEqualToString:@"address"] || [joined isEqualToString:@"bluetoothaddress"]) return YES;
    // apiKey, sessionKey, secret_key: "key" closing a longer name. keyCode, keyName and keyboard are left alone.
    NSString *last = words.lastObject;
    if (words.count >= 2 && ([last isEqualToString:@"key"] || [last isEqualToString:@"keys"])) return YES;
    for (NSString *s in suffixes) if ([joined hasSuffix:s]) return YES;
    // All-lowercase compounds such as "pushkey" or "clientkey".
    if (joined.length > 3 && [joined hasSuffix:@"key"] && ![benignKey containsObject:joined]) return YES;
    return NO;
}
static BOOL KeyIsSoft(NSString *key) {
    NSArray<NSString *> *w = Words(key);
    return w.count == 1 && ([w[0] isEqualToString:@"key"] || [w[0] isEqualToString:@"keys"] || [w[0] isEqualToString:@"session"] ||
                            [w[0] isEqualToString:@"sessions"] || [w[0] isEqualToString:@"sign"]);
}
static BOOL LooksLikeCredential(id v) {
    if ([v isKindOfClass:NSData.class]) return [(NSData *)v length] >= 8;
    if (![v isKindOfClass:NSString.class]) return NO;
    NSString *s = v;
    return s.length >= 16 && [s rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound;
}

// ---- names whose value is about the user, on every channel ----
// Where they are, the lens prescription, their name, and the names they gave to devices. Not credentials: a number under such a name is
// written as hidden, without its length.
static BOOL IsPlaceName(NSArray<NSString *> *words) {
    static NSSet<NSString *> *place; static dispatch_once_t o;
    dispatch_once(&o, ^{ place = [NSSet setWithArray:@[@"latitude", @"longitude", @"lat", @"lng", @"lon", @"latlng", @"latlon", @"altitude", @"coordinate", @"coordinates"]]; });
    for (NSString *w in words) if ([place containsObject:w]) return YES;   // also centerLatitude, latitudeDelta
    return NO;
}
// A location given as a text, a number or a list of them ("location": "48.21,16.48", [48.21, 16.48]). A map, or a list that
// holds maps, keeps its shape: its fields are judged by their own names (latitude, speed …).
static BOOL IsLocationValue(NSString *key, id val) {
    if ([val isKindOfClass:NSDictionary.class] || ![Words(key) containsObject:@"location"]) return NO;
    if ([val isKindOfClass:NSArray.class]) for (id e in (NSArray *)val) if ([e isKindOfClass:NSDictionary.class]) return NO;
    return YES;
}
// A map that describes a device (the fields of RayNeo's device record): its "name" is the one the user chose.
static BOOL IsDeviceRecord(NSDictionary *map) {
    for (NSString *k in @[@"bondState", @"bleState", @"brState", @"mfiState", @"isConnected", @"isPair", @"glassesSn", @"mainBtMAC", @"deviceType"]) if (map[k]) return YES;
    return NO;
}
// text: in text traffic speed and direction are the user's anywhere, elsewhere only beside a position.
static BOOL IsPrivateName(NSString *key, NSDictionary *map, BOOL text) {
    NSArray<NSString *> *words = Words(key);
    if (IsPlaceName(words) || [words containsObject:@"prescription"]) return YES;
    NSString *joined = [words componentsJoinedByString:@""], *last = words.lastObject;
    for (NSString *t in @[@"username", @"nickname", @"realname", @"devicename", @"glassesname", @"bluetoothname"]) if ([joined hasSuffix:t]) return YES;
    if ([key isEqualToString:@"name"]) return IsDeviceRecord(map);
    if (![@[@"speed", @"heading", @"bearing", @"course"] containsObject:last ?: @""]) return NO;
    if (text) return YES;
    for (id k in map) if ([k isKindOfClass:NSString.class] && IsPlaceName(Words(k))) return YES;
    return NO;
}
static NSString *RedactedMarker(NSUInteger len);
// {device: {name: …}} and {devices: [{name: …}]}, when the record has none of the fields above.
static id WithoutDeviceName(id v) {
    if ([v isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray new]; for (id e in (NSArray *)v) [out addObject:WithoutDeviceName(e)];
        return out;
    }
    id name = [v isKindOfClass:NSDictionary.class] ? ((NSDictionary *)v)[@"name"] : nil;
    if (![name isKindOfClass:NSString.class]) return v;
    NSMutableDictionary *out = [v mutableCopy]; out[@"name"] = RedactedMarker([(NSString *)name length]);
    return out;
}
// A file's name is somebody's text. Its folder, its ending and a name that is only an id (RayNeo names scripts by UUID) stay, and so do the
// fixed names of our own files, as whole names: they say which feature sent one.
static BOOL OnlyOf(NSString *s, NSString *letters, NSUInteger most);
static NSString *WithoutFileName(NSString *path) {
    NSRange slash = [path rangeOfString:@"/" options:NSBackwardsSearch];
    NSString *folder = slash.location == NSNotFound ? @"" : [path substringToIndex:slash.location + 1], *file = [path substringFromIndex:folder.length];
    NSRange dot = [file rangeOfString:@"." options:NSBackwardsSearch];
    NSString *ending = dot.location == NSNotFound ? @"" : [file substringFromIndex:dot.location], *stem = [file substringToIndex:file.length - ending.length];
    if ([@[@"turbo-diagnostics.tdg", @"turbo-focus.tfp", @"turbo-music.tmu", @"turbo-navigation.tnv", @"turbo-display.tdp", @"turbo-app.tax", @"turbo-photo.timg"] containsObject:file]) return path;
    if (!file.length || (stem.length >= 16 && OnlyOf(stem, @"0123456789abcdefABCDEF-", 64))) return path;
    BOOL known = [@[@".txt", @".md", @".json", @".bin", @".img", @".zip", @".tar", @".gz", @".lz4", @".log", @".wav", @".mp3", @".m4a", @".aac", @".opus", @".ogg", @".pcm", @".png", @".jpg", @".jpeg", @".heic", @".pdf", @".doc", @".docx", @".srt", @".tap", @".db"] containsObject:ending.lowercaseString];
    return [NSString stringWithFormat:@"%@%@%@", folder, RedactedMarker(file.length), known ? ending : @""];
}

static NSString *RedactedMarker(NSUInteger len) { return [NSString stringWithFormat:@"<redacted len=%lu>", (unsigned long)len]; }
// A hidden text that holds one of RayNeo's own fixed words for why an update stopped keeps those words beside its
// length, so that a failed update can be read from the log: "<redacted len=45 stop=start_ack_timeout>". The list is closed. Each word is a fixed token of
// RayNeo AI 1.0.37's update code, listed by where it uses them: the failure
// taxonomy (device_not_connected .. transfer_session_failed), the download and its checks (ota_page_exit,
// invalid_download_url, md5_check_failed, package_integrity_check_failed; the manifest checks file_missing .. validation_exception, which
// RayNeo follows with a colon and a file name, of which only the word is kept), the start (start_ack_timeout,
// transfer_start_delivery_uncertain), the glasses' failure event (glass_handle_files_failed), the check after the restart
// (post_reboot_version_match, version_mismatch_after_reconnect, reconnect_timeout) and the update check (api_failed). A word counts
// only as a whole token (no letter, digit or "_" on either side); nothing else of the text is written, and at most four words, each once.
static NSArray<NSString *> *UpdateStopWordsIn(NSString *s) {
    static NSRegularExpression *re; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray<NSString *> *words = @[@"device_not_connected", @"transfer_session_failed", @"gray_release_api_failed", @"package_integrity_check_failed",
                                       @"post_reboot_verification_failed", @"ota_page_exit", @"invalid_download_url", @"md5_check_failed", @"file_missing",
                                       @"file_size_mismatch", @"file_md5_mismatch", @"unsafe_manifest_path", @"manifest_invalid", @"validation_exception",
                                       @"package_version_mismatch", @"start_ack_timeout", @"transfer_start_delivery_uncertain", @"glass_handle_files_failed",
                                       @"post_reboot_version_match", @"version_mismatch_after_reconnect", @"reconnect_timeout", @"api_failed"];
        re = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"(?<![A-Za-z0-9_])(%@)(?![A-Za-z0-9_])", [words componentsJoinedByString:@"|"]] options:0 error:nil];
    });
    // Cheap first: every word has a "_", and a log line is short. A longer text is not searched (its length alone is written).
    if (![s isKindOfClass:NSString.class] || s.length > 16384 || [s rangeOfString:@"_"].location == NSNotFound) return nil;
    NSMutableArray<NSString *> *found = [NSMutableArray new];
    for (NSTextCheckingResult *hit in [re matchesInString:s options:0 range:NSMakeRange(0, s.length)]) {
        NSString *w = [s substringWithRange:hit.range];
        if (![found containsObject:w]) [found addObject:w];
        if (found.count == 4) break;
    }
    return found.count ? found : nil;
}
static NSString *TextMarker(NSString *s) {
    NSArray<NSString *> *stop = UpdateStopWordsIn(s);
    return stop ? [NSString stringWithFormat:@"<redacted len=%lu stop=%@>", (unsigned long)s.length, [stop componentsJoinedByString:@","]] : RedactedMarker(s.length);
}
NSArray<NSString *> *TIOWireLogUpdateStopWords(NSString *text) { return UpdateStopWordsIn(text) ?: @[]; }

// Calling-thread copies of Flutter's typed data and error, made by Snap and encoded by JV on the writer queue.
@interface TIOWireSnapTyped : NSObject
@property (nonatomic, copy) NSData *data;
@property (nonatomic) NSUInteger type;
@end
@implementation TIOWireSnapTyped
@end
@interface TIOWireSnapError : NSObject
@property (nonatomic, strong) id code, message, details;
@end
@implementation TIOWireSnapError
@end

static NSUInteger ValueLength(id v) {
    if ([v isKindOfClass:NSString.class]) return [(NSString *)v length];
    if ([v isKindOfClass:NSData.class]) return [(NSData *)v length];
    if ([v isKindOfClass:TIOWireSnapTyped.class]) return [(TIOWireSnapTyped *)v data].length;
    if ([v isKindOfClass:NSArray.class] || [v isKindOfClass:NSDictionary.class]) return [(id)v count];
    if (!v || v == NSNull.null) return 0;
    @try { return [[v description] length]; } @catch (__unused id e) { return 0; }
}

// Whose message a record holds. Unknown: no business id anywhere in it. Near: an update message stands in another branch of
// the same record. That counts like yes, but unlike yes a map below that names another business stays out of it.
typedef NS_ENUM(NSInteger, WLUpdate) { WLUpdateUnknown, WLUpdateNo, WLUpdateNear, WLUpdateYes };
static id WithoutFirmware(id v, NSString *key, WLUpdate update, int depth);
static WLUpdate UpdateInside(id v, int depth);
static id JV(id v, int depth);

// What the recorder writes itself in a tree (the class of an object it does not read, a typed list, a piece of firmware). Only these stay readable in text
// traffic: the same names in the traffic are treated like any other.
static const void *kOwnMark = &kOwnMark;
static NSDictionary *OwnMark(NSDictionary *d) { objc_setAssociatedObject(d, kOwnMark, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC); return d; }
static BOOL IsOwnMark(NSDictionary *d) { return objc_getAssociatedObject(d, kOwnMark) != nil; }
static NSString *TypedName(NSUInteger t) {
    static NSArray *names; static dispatch_once_t o;
    dispatch_once(&o, ^{ names = @[@"uint8", @"int32", @"int64", @"float32", @"float64"]; });
    return t < names.count ? names[t] : @"?";
}

// ---- lock records: the PIN is never written ----
// A "TLK:" record (lock_codec.h) that sets a PIN is logged as its kind, request number and length only. Its hex, its
// checksum and any digest of it would each give the four digits away: there are only 10,000 PINs to try. Bytes that
// hold "TLK:" but are not a record the codec accepts are hidden as unreadable. Every other valid record is kept.
typedef NS_ENUM(NSInteger, WLLock) { WLLockNone, WLLockSetPIN, WLLockUnreadable };
static WLLock LockRecordIn(NSData *d, uint32_t *request) {
    if ([d rangeOfData:[NSData dataWithBytes:"TLK:" length:4] options:0 range:NSMakeRange(0, d.length)].location == NSNotFound) return WLLockNone;
    uint8_t raw[32]; TLKCommand q;
    if (!tlk_uncarrier(d.bytes, d.length, raw, false) || !tlk_decode(raw, sizeof raw, &q)) return WLLockUnreadable;
    *request = q.request;
    return q.op == TLK_OP_SET_PIN ? WLLockSetPIN : WLLockNone;
}
// What is written in place of the bytes, or nil when they may be written.
static NSDictionary *HiddenLockRecord(NSData *d) {
    uint32_t request = 0;
    switch (LockRecordIn(d, &request)) {
        case WLLockSetPIN: return @{@"$lockRecord": @"set PIN", @"request": @(request), @"len": @(d.length)};
        case WLLockUnreadable: return @{@"$lockRecord": @"unreadable", @"len": @(d.length)};
        default: return nil;
    }
}
// The same for a text: the record itself, or "TLK:" spelled as hex, as a list of numbers or as Base64, wherever in the encoded bytes
// it starts: with 0, 1 or 2 bytes in front of a group of three the same four characters give three different texts.
static NSString *HiddenLockText(NSString *s) {
    static NSRegularExpression *re; static dispatch_once_t o;
    dispatch_once(&o, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"TLK:|VExLOj|[FVl1]RMSz[opqr]|[BFJNRVZdhlptx159]UTEs6|\\b84\\s*,\\s*76\\s*,\\s*75\\s*,\\s*58\\b|(?i:54(?:[\\s,:-]|0x)*4c(?:[\\s,:-]|0x)*4b(?:[\\s,:-]|0x)*3a)" options:0 error:nil];
    });
    if (![re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)]) return nil;
    uint32_t request = 0;
    NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
    WLLock kind = d ? LockRecordIn(d, &request) : WLLockUnreadable;
    if (kind == WLLockSetPIN) return [NSString stringWithFormat:@"<lock record, set PIN, request=%u, len=%lu>", request, (unsigned long)s.length];
    if (kind == WLLockNone && tlk_uncarrier(d.bytes, d.length, (uint8_t[32]){0}, false)) return nil; // a valid record of another kind
    return [NSString stringWithFormat:@"<lock record, unreadable, len=%lu>", (unsigned long)s.length];
}
// The bytes of a list of byte values (a Dart List<int> arrives as an array of numbers); nil for a shorter or any other list.
static NSData *ListBytes(NSArray *a) {
    if (a.count < 4) return nil;
    NSMutableData *d = [NSMutableData dataWithCapacity:a.count];
    for (id e in a) {
        if (![e isKindOfClass:NSNumber.class]) return nil;
        long long x = [e longLongValue]; uint8_t b = x >= 0 && x <= 255 ? (uint8_t)x : 0;
        [d appendBytes:&b length:1];
    }
    return d;
}
// The same for such a list.
static NSDictionary *HiddenLockList(NSArray *a) { NSData *d = ListBytes(a); return d ? HiddenLockRecord(d) : nil; }

// The user's numeric user folder (user_<digits>) and app container UUIDs in paths are masked in every
// recorded string, whatever its length.
NSString *TIOWireLogScrubIdentifiers(NSString *s) {
    if (![s isKindOfClass:NSString.class] || s.length < 6) return s;
    BOOL user = [s rangeOfString:@"user_"].location != NSNotFound;
    BOOL container = [s rangeOfString:@"Application"].location != NSNotFound || [s rangeOfString:@"AppGroup"].location != NSNotFound || [s rangeOfString:@"PluginKitPlugin"].location != NSNotFound;
    if (!user && !container) return s;
    static NSRegularExpression *userRe, *containerRe; static dispatch_once_t o;
    dispatch_once(&o, ^{
        userRe = [NSRegularExpression regularExpressionWithPattern:@"(?:(?<![A-Za-z0-9])|(?<=2[Ff]))user_[0-9]+" options:0 error:nil];
        // The slash as it is, as JSON writes it inside a text (\/ or \u002f), and percent-encoded (%2F, %252F).
        containerRe = [NSRegularExpression regularExpressionWithPattern:@"((?:/|\\\\u002[Ff]|%(?:25)*2[Ff])(?:Application|AppGroup|PluginKitPlugin)(?:\\\\*/|\\\\+u002[Ff]|%(?:25)*2[Ff]))[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}" options:0 error:nil];
    });
    NSString *out = s;
    if (user) out = [userRe stringByReplacingMatchesInString:out options:0 range:NSMakeRange(0, out.length) withTemplate:@"user_<n>"];
    if (container) out = [containerRe stringByReplacingMatchesInString:out options:0 range:NSMakeRange(0, out.length) withTemplate:@"$1<uuid>"];
    return out;
}

static NSString *RedactStringAt(NSString *s, int depth) {
    NSString *lock = HiddenLockText(s);
    if (lock) return lock;
    // A text longer than the patterns take is its length only, also when the mask of a user folder makes it that long: otherwise a token in it stays.
    NSUInteger length = s.length;
    s = TIOWireLogScrubIdentifiers(s);
    if (s.length > 262144) return RedactedMarker(length);
    if (length < 7) return s;   // "id=" and the shortest value masked below
    static NSRegularExpression *authorization, *whole, *bearer, *jwt, *identity, *mac, *pair, *more, *nested; static dispatch_once_t o;
    dispatch_once(&o, ^{
        // An Authorization header's value is hidden whole, up to the end of its field or line (a quotation mark, a backslash, &, a
        // comma, ; } ] or a line break): "Basic <base64>" and "Bearer <token> more" alike, not only their first word. The name ends in
        // authorization (Proxy-Authorization, x_authorization; not authorizationStatus); group 1 is the value, the name stays.
        authorization = [NSRegularExpression regularExpressionWithPattern:@"(?<![A-Za-z0-9_-])(?>[A-Za-z0-9_-]*authori[sz]ation(?![A-Za-z0-9_-]))\\\\?\"?[\\s]*[:=][\\s]*(?:Optional\\([\\s]*)*\\\\?\"?((?!<redacted)[^\"'\\\\\\r\\n&,;}\\]]+)" options:NSRegularExpressionCaseInsensitive error:nil];
        // Without such a name: Bearer or Basic and a credential, and the rest of its field. A credential is eight or more characters with a
        // digit, +, / or = or a small letter before a capital in them, so "Basic settings changed" stays. A Bearer of any other eight or more
        // characters hides just them, as before.
        bearer = [NSRegularExpression regularExpressionWithPattern:@"\\b(?:Bearer|Basic)\\s+(?=[A-Za-z0-9._~+/=-]{8})(?=[A-Za-z0-9._~+/=-]*?(?-i:[0-9+/=]|[a-z][A-Z]))[^\"'\\\\\\r\\n&,;}\\]]*|\\bBearer\\s+[A-Za-z0-9._~+/=-]{8,}" options:NSRegularExpressionCaseInsensitive error:nil];
        // A MAC address in free text, six hex pairs with one kind of separator, not inside a longer run of them (addr:AA:BB:…
        // and RayNeo-AA:BB:… are hidden; a seventh pair or a hex digit next to it is no MAC address).
        mac = [NSRegularExpression regularExpressionWithPattern:@"(?<![0-9A-Fa-f])(?<![0-9A-Fa-f]{2}[:-])[0-9A-Fa-f]{2}([:-])[0-9A-Fa-f]{2}(?:\\1[0-9A-Fa-f]{2}){4}(?![0-9A-Fa-f])(?![:-][0-9A-Fa-f]{2})" options:0 error:nil];
        jwt = [NSRegularExpression regularExpressionWithPattern:@"\\beyJ[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]*" options:0 error:nil];
        // The value shape of RayNeo AI 1.0.37's key alias, app_identity_v2:<digits>:<64 hex>, wherever it appears.
        identity = [NSRegularExpression regularExpressionWithPattern:@"app_identity_v2:[0-9]+:[0-9A-Fa-f]{64}" options:NSRegularExpressionCaseInsensitive error:nil];
        // name=value, name: value, "name":"value" and the same with escaped quotes, for names that contain a credential word or an
        // identifier (one of IdentifierNames: device_id, device-id, device.id, deviceId ... keyAlias), and for a name that is just
        // "id", "_id" or "identifier", as CoreBluetooth
        // prints it: "<CBPeripheral: 0x…, identifier = <UUID>, name = …>" (not valid, grid, task_id or bundleIdentifier).
        // A name with a credential word is looked for once per run of name characters, from its start and as a whole, (?>…): tried
        // again from every position, a long hex or Base64 text held the writer queue for minutes. So a word that begins another one needs
        // one branch for both (secret, secret.key): the first that fits stays, and the longer one is not tried any more.
        NSMutableArray<NSString *> *ids = [NSMutableArray new];
        for (NSArray<NSString *> *name in [IdentifierNames() arrayByAddingObjectsFromArray:PrivatePairNames()]) [ids addObject:[name componentsJoinedByString:@"[_.-]?"]];
        // PrivateWords and the place words as whole words of a name, where Words() would split it: at its start, after _ or -,
        // at a small-to-capital step (wifiSsid, userEmail) and before a capital that starts a word (SSIDName); and the same at the end
        // (pinCode, PIN_CODE). Case is compared only there, (?-i:…): pinned, shipping, latency, telemetry and LATENCY stay readable.
        // One look per run of name characters, from its start, (?>…), as for the credential words.
        NSArray<NSString *> *wordList = [PrivateWordList() arrayByAddingObjectsFromArray:@[@"latitude", @"longitude", @"lat", @"lng", @"lon", @"location", @"coordinates?"]];
        NSString *wordShape = @"(?<![A-Za-z0-9_-])(?>[A-Za-z0-9_-]*?(?-i:(?<![A-Za-z0-9])|(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z]))(?:%@)(?-i:(?![A-Za-z0-9])|(?<=[a-z0-9])(?=[A-Z])|(?=[A-Z][a-z]))[A-Za-z0-9_-]*)";
        NSString *wordNames = [NSString stringWithFormat:wordShape, [wordList componentsJoinedByString:@"|"]];
        NSString *phoneNames = [NSString stringWithFormat:
            @"(?<![A-Za-z0-9_-])(?>[A-Za-z0-9_-]*?(?-i:(?<![A-Za-z0-9])|(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z]))(?:%@)(?![A-Za-z0-9_-]))",
            [PhoneWordList() componentsJoinedByString:@"|"]];
        // credNames, the credential and identifier names, also go to the whole rule below; names adds the private words and places.
        NSString *credNames = [NSString stringWithFormat:
            @"(?<![A-Za-z0-9_-])_?id(?:entifier)?|(?<![A-Za-z0-9_-])(?>[A-Za-z0-9_-]*(?:token|secret(?:[_.-]?key)?|password|passwd|cookie|signature|credential|ticket|authorization|authcode|api[_.-]?key|app[_.-]?key|access[_.-]?key|%@|serial(?:[_.-]?number)?|mac[_.-]?address|uuid)[A-Za-z0-9_-]*)"
             "|(?<![A-Za-z0-9_-])(?:(?:[A-Za-z0-9]+_)?(?:sn|mac|imei|udid)|address|bluetooth_?address)"   // whole names: not asn, machine or snapshot
             "|(?<![A-Za-z0-9_-])[A-Za-z0-9]*[a-z0-9](?-i:Sn|SN|Mac|MAC|Imei|IMEI|Udid|UDID)",       // deviceMac, glassesSn
            [ids componentsJoinedByString:@"|"]];
        NSString *names = [NSString stringWithFormat:@"%@|%@|%@", credNames, wordNames, phoneNames];
        // "Four or more" is written as four and then any number: with {4,} and with ++ the engine keeps a state for each character, gives up at
        // 100,000 to 200,000 of them, and then finds nothing from that value on. Spaces are [\s]*, not \s*, for the same reason.
        NSString *part = @"[^\"&\\s,}\\\\\\]]", *one = [NSString stringWithFormat:@"(?!<redacted)%@{4}%@*", part, part];
        NSString *between = @"\\\\?\"?[\\s]*[:=][\\s]*(?:Optional\\([\\s]*)*\\\\?\"?", *value = [NSString stringWithFormat:@"(%@)(%@)", between, one];
        pair = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"(%@)%@", names, value] options:NSRegularExpressionCaseInsensitive error:nil];
        // A second pass, after the first one: it can only hide more, also where the value of one of its names is itself a name with a value.
        // Names whose words may have a space between them, and then end there ("session keyboard" is no name): a key that is private or
        // signs, a session or auth key, an auth code, the device's MAC and serial number, the Bluetooth address. "sign" is a word of its
        // own (not "design key"), or starts with a capital after a small letter. mac and sn end the name (not deviceSnapshot). And the first
        // list's two-word names with a space: serial number, api, app, access and secret key (not "serial numbers", not "monkey key").
        NSString *spaced =
            @"(?<![A-Za-z0-9_-])(?>[A-Za-z0-9_-]*(?:(?:private|session|auth|(?:(?<![A-Za-z])sign|(?-i:(?<=[a-z0-9])Sign)))(?:[_.-]?key(?!board)| key(?![A-Za-z0-9]))"
             "|auth(?:[_.-]?code| code(?![A-Za-z0-9]))|bluetooth[ _.-]?address|device[ _.-]?(?:mac|sn)(?![A-Za-z0-9])"
             "|(?:serial number|(?:api|app|access|secret) key)(?![A-Za-z0-9]))[A-Za-z0-9_-]*)";
        // The contact, network, PIN and code names (PrivateWords, the phone words, PrivatePairNames) hide their whole value:
        // spaces, ' and ; included, up to a double quotation mark, a backslash, &, a comma, } ] or a line break, so "phone: +1 555 123 4567",
        // "ssid: My Home Wifi" and "email: o'brien@example.com" go whole. Group 1 is the value, the name stays. It is found together with
        // pair, more and nested (below) and their ranges are hidden as one, so it never hides less than they do. Places keep the pair rule.
        NSMutableArray<NSString *> *pairNames = [NSMutableArray new];
        for (NSArray<NSString *> *name in PrivatePairNames()) [pairNames addObject:[name componentsJoinedByString:@"[_.-]?"]];
        // So do the secret names and the identifiers that wirelog.info.body says are replaced, when they END the
        // name: token, password, passwd, cookie, secret, credential, signature, ticket, authorization, auth code, the api/app/access/secret/
        // session/private/auth/sign key names, device/account/user id, serial number, and sn and mac as words of their own (glassesSn,
        // device_mac; not asn). "token: abcd efgh" and "Cookie: sid=abcd1234; auth=efgh5678" go whole. A name with more words after it
        // (authorizationStatus, tokenCount, cookieEnabled) and bare id, identifier, address, uuid, imei and udid keep the pair rule, whose
        // value is one token: "id=2 at=copy" keeps "at=copy". Places stay on the pair rule too.
        // A secret word may end the name with a plural s or a value suffix (cookies, credentials, secrets, tokenValue,
        // api_key_values); the identifiers (device/account/user id, serial number, sn, mac) take no suffix.
        NSString *credWhole =
            @"(?<![A-Za-z0-9_-])(?>[A-Za-z0-9_-]*?(?:(?:token|passw(?:or)?d|cookie|secret|credential|signature|ticket|authori[sz]ation|auth[ _.-]?code"
             "|(?:api|app|access|secret|session|private|auth|(?<![A-Za-z])sign|(?-i:(?<=[a-z0-9])Sign))[ _.-]?key)(?:s|[_.-]?values?)?"   // Cookies, credentials, tokenValue
             "|(?:device|account|user)[ _.-]?id|serial[ _.-]?number|(?-i:(?<![A-Za-z0-9])|(?<=[a-z0-9])(?=[A-Z]))(?:sn|mac))(?![A-Za-z0-9_-]))";
        NSString *wholeNames = [NSString stringWithFormat:@"%@|%@|(?<![A-Za-z0-9_-])(?>[A-Za-z0-9_-]*(?:%@)[A-Za-z0-9_-]*)|%@",
            [NSString stringWithFormat:wordShape, [PrivateWordList() componentsJoinedByString:@"|"]], phoneNames, [pairNames componentsJoinedByString:@"|"], credWhole];
        whole = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"(?:%@)%@((?!<redacted)[^\"\\\\\\r\\n&,}\\]]+)", wholeNames, between] options:NSRegularExpressionCaseInsensitive error:nil];
        // And any name of either pass with one or two more words after a dot: token.value, device.id.old, token.a.b. Two at most: with no
        // limit, a run of "token.a" was tried to its end from every "token" in it (minutes for 256 KB).
        more = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"((?:%@)(?:\\.(?>[A-Za-z0-9_-][A-Za-z0-9_-]*)){0,2}+|(?:%@)(?:\\.(?>[A-Za-z0-9_-][A-Za-z0-9_-]*)){1,2}+)%@", spaced, names, value] options:NSRegularExpressionCaseInsensitive error:nil];
        // A value ends at a space, a comma or a quotation mark. If it is itself one of these names with a value (secret.key: token: abcd), all of that
        // is hidden. At most eight such names in a row, so that a long text of nothing else costs no more than its length.
        NSString *any = [NSString stringWithFormat:@"(?:%@|%@)(?:\\.(?>[A-Za-z0-9_-][A-Za-z0-9_-]*)){0,2}+", spaced, names];
        nested = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"(%@)(%@)((?:%@%@){1,8}+%@)", any, between, any, between, one] options:NSRegularExpressionCaseInsensitive error:nil];
    });
    NSString *out = s;
    // JSON carried inside a string value: parse it, redact it as a tree, and keep the result only if something changed.
    NSUInteger first = 0;
    while (first < out.length && [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[out characterAtIndex:first]]) first++;
    if (first < out.length && ([out characterAtIndex:first] == '{' || [out characterAtIndex:first] == '[') && depth < kDepthCap) {
        id parsed = [NSJSONSerialization JSONObjectWithData:[out dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (parsed) {
            // Only an update message inside the text is searched: whether the text itself belongs to another message isn't known here.
            id red = JV(UpdateInside(parsed, 0) == WLUpdateYes ? WithoutFirmware(parsed, nil, WLUpdateUnknown, 0) : parsed, depth + 1);
            NSData *a = [NSJSONSerialization dataWithJSONObject:parsed options:NSJSONWritingSortedKeys error:nil];
            NSData *b = [NSJSONSerialization isValidJSONObject:red] ? [NSJSONSerialization dataWithJSONObject:red options:NSJSONWritingSortedKeys error:nil] : nil;
            if (b && ![a isEqualToData:b]) out = [[NSString alloc] initWithData:b encoding:NSUTF8StringEncoding] ?: out;
        }
    }
    // First what any of these finds in the same text, so that none takes away a name or a value that another one needs and the union is
    // hidden: the value shapes (bearer, jwt, identity, mac: the whole match), the authorization and whole rules (their group 1) and pair,
    // more and nested (group 3). The value shapes are no pass of their own, because a value that begins with their marker
    // would then be skipped by the rest ("Authorization: Basic ab;cd" would keep ";cd"). Then the second pass on what is left.
    // Most texts have no such name: for those it stays at two looks.
    for (int round = 0; round < 2; round++) {
        NSMutableIndexSet *hide = [NSMutableIndexSet new];
        for (NSRegularExpression *re in round ? @[more] : @[bearer, jwt, identity, mac, authorization, whole, pair, more, nested]) {
            if (re == nested && !hide.count) break;   // the last name of such a row is found alone, too
            NSUInteger group = re == authorization || re == whole ? 1 : re == pair || re == more || re == nested ? 3 : 0;
            for (NSTextCheckingResult *hit in [re matchesInString:out options:0 range:NSMakeRange(0, out.length)]) [hide addIndexesInRange:[hit rangeAtIndex:group]];
        }
        if (!hide.count) break;
        NSMutableString *m = [out mutableCopy];
        [hide enumerateRangesWithOptions:NSEnumerationReverse usingBlock:^(NSRange r, __unused BOOL *stop) { [m replaceCharactersInRange:r withString:RedactedMarker(r.length)]; }];
        out = [m copy];
    }
    return out;
}

// ============================================================ JSON-safe tree
static id KVC(id o, NSString *k) { @try { return [o valueForKey:k]; } @catch (__unused id e) { return nil; } }

static NSString *HexUpTo(NSData *d, NSUInteger cap, BOOL *truncated) {
    static const char digits[] = "0123456789abcdef";
    NSUInteger n = MIN(d.length, cap);
    *truncated = d.length > n;
    char *buf = malloc(n * 2 + 1);
    const uint8_t *p = d.bytes;
    for (NSUInteger i = 0; i < n; i++) { buf[2 * i] = digits[p[i] >> 4]; buf[2 * i + 1] = digits[p[i] & 15]; }
    NSString *s = [[NSString alloc] initWithBytesNoCopy:buf length:n * 2 encoding:NSASCIIStringEncoding freeWhenDone:YES];
    return s ?: @"";
}

static NSString *SHA256Hex(NSData *d) {
    unsigned char md[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes, (CC_LONG)d.length, md);
    NSMutableString *out = [NSMutableString stringWithCapacity:2 * CC_SHA256_DIGEST_LENGTH];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", md[i]];
    return out;
}

static NSDictionary *BytesObjectCapped(NSData *d, NSString *kind, NSUInteger cap) {
    NSDictionary *lock = HiddenLockRecord(d); // before any hex or digest is made
    if (lock) return lock;
    BOOL t = NO; NSString *hex = HexUpTo(d, cap, &t);
    NSMutableDictionary *m = [@{@"$hex": hex, @"len": @(d.length), @"sha256": SHA256Hex(d)} mutableCopy];
    if (kind) m[@"kind"] = kind;
    if (t) m[@"truncated"] = @YES;
    return m;
}
// Any byte field outside the glasses protocol: length, SHA-256 and at most the first 32 bytes as hex ($hex).
static NSDictionary *BytesObject(NSData *d, NSString *kind) { return BytesObjectCapped(d, kind, kHeadBytes); }

// How much of text traffic is shown. None: what was said or measured, so no text, number or yes/no. Codes: a text or a number only under a
// known name (a code, an id, a count), and yes/no; but nothing below a key "data", which is the content of a launcher command: a stock
// stands under "code" there. All: a text as under Codes, and every number that has a name.
typedef NS_ENUM(NSInteger, WLShow) { WLShowNone, WLShowCodes, WLShowAll };
static id TextSafe(id v, NSString *key, WLShow show, int depth);
static NSDictionary *TextBytes(NSData *d, WLShow show, int depth, NSString **json);
static NSDictionary *HiddenBytes(NSUInteger length);
static BOOL IsFieldName(NSString *s);
static BOOL IsMarker(id v);
static BOOL OnlyArguments(NSDictionary *map);

// ---- glasses protocol frames: device traffic is kept in full ----
// The rayneonet glasses frames are what the wire log exists to record: the payload (or data) bytes of
// rayneonet_sendMessage arguments and of the replies to it on the RayneoNet bridge, and of the frames in
// the receive events on the rayneonet event channel (value.payload / value.message.payload, any
// eventType). Matched on channel + method + field, never on size. These fields are re-encoded with the
// full hex (up to kHexCap); every other byte field keeps head + SHA-256. Two exceptions: pieces of a firmware file (UpdatePiece below),
// and every frame that is not known to be free of private content, which is written as its envelope (FrameValue).
static NSArray<NSString *> *ProtocolByteKeys(void) { return @[@"payload", @"data"]; }
static BOOL ProtocolChannel(NSString *channel) { return [channel isKindOfClass:NSString.class] && [channel.lowercaseString containsString:@"rayneo"] && TIOWireLogClassifyChannel(channel) == TIOWireLogChannelFull; }
BOOL TIOWireLogIsProtocolCall(NSString *channel, NSString *method) { return ProtocolChannel(channel) && [method isEqual:@"rayneonet_sendMessage"]; }
BOOL TIOWireLogIsProtocolEventChannel(NSString *channel) { return ProtocolChannel(channel) && [channel.lowercaseString containsString:@"rayneonet"]; }
static NSDictionary *ProtocolBytes(id v) {
    if ([v isKindOfClass:NSData.class]) return BytesObjectCapped(v, nil, kHexCap);
    if ([v isKindOfClass:TIOWireSnapTyped.class]) { TIOWireSnapTyped *t = v; return BytesObjectCapped(t.data, [@"typed:" stringByAppendingString:TypedName(t.type)], kHexCap); }
    return nil;
}

// ---- update messages (business 9): never the firmware itself ----
// The id may be a number or its digits as text. The plugin cuts it to one byte, so 265 goes out as 9 too.
static WLUpdate UpdateByID(NSDictionary *d) {
    WLUpdate found = WLUpdateUnknown;
    for (id k in d) {
        if (![k isKindOfClass:NSString.class] || [[(NSString *)k stringByReplacingOccurrencesOfString:@"_" withString:@""] caseInsensitiveCompare:@"businessid"] != NSOrderedSame) continue;
        id n = d[k];
        BOOL digits = [n isKindOfClass:NSString.class] && [(NSString *)n length] && [(NSString *)n rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location == NSNotFound;
        if (digits || [n isKindOfClass:NSNumber.class]) { if (([n longLongValue] & 0xff) == 9) return WLUpdateYes; found = WLUpdateNo; }
    }
    return found;
}
// The same for a whole record: its own id, else what is inside it. One update message in it is enough for yes.
static WLUpdate UpdateInside(id v, int depth) {
    if ([v isKindOfClass:NSSet.class]) v = [(NSSet *)v allObjects];
    if (depth > kDepthCap) return WLUpdateUnknown;
    BOOL map = [v isKindOfClass:NSDictionary.class];
    WLUpdate found = map ? UpdateByID(v) : WLUpdateUnknown;
    if (found != WLUpdateUnknown || (!map && ![v isKindOfClass:NSArray.class])) return found;
    for (id e in map ? [(NSDictionary *)v allValues] : (NSArray *)v) {
        WLUpdate one = UpdateInside(e, depth + 1);
        if (one == WLUpdateYes) return one;
        if (one == WLUpdateNo) found = one;
    }
    return found;
}
static BOOL FrameVar(const uint8_t *p, NSUInteger n, NSUInteger *at, uint64_t *v) {
    *v = 0;
    for (unsigned i = 0; i < 10; i++) { if (*at >= n) return NO; uint8_t b = p[(*at)++]; *v |= (uint64_t)(b & 127) << (i * 7); if (!(b & 128)) return YES; }
    return NO;
}
// What to write in place of an update frame that carries file bytes: the piece's name, start and size as the frame says
// them, how many bytes it holds and their SHA-256 (the same range of the file in the ZIP has the same one). Returns nil only
// for a frame that was read to its end and holds no file bytes: that one is written like any other glasses frame. A frame
// that cannot be read gives its length and SHA-256 alone. A frame with "TLK:" in it gives no SHA-256: it could hold a lock
// record with a PIN. (Our own firmware has that text too, so one piece of it goes without.) Fields: 1 version, 2 type,
// 3 JSON, 4 file bytes, 5 and 6 numbers (TIOOTAFrame in ExperimentalOTAFlash.m reads the same form).
static NSDictionary *UpdatePiece(NSData *frame) {
    NSDictionary *lock = HiddenLockRecord(frame); // before any digest is made
    NSDictionary *(^unreadable)(void) = ^NSDictionary *{ return OwnMark(lock ?: @{@"$update": @"unreadable", @"len": @(frame.length), @"sha256": SHA256Hex(frame)}); };
    const uint8_t *p = frame.bytes; NSUInteger n = frame.length, at = 0; unsigned seen = 0; uint64_t type = 0;
    NSData *json = nil, *file = nil;
    while (at < n) {
        uint64_t tag, v;
        if (!FrameVar(p, n, &at, &tag) || !FrameVar(p, n, &at, &v)) return unreadable();
        uint64_t field = tag >> 3, wire = tag & 7;
        if (field < 1 || field > 6 || (seen & (1u << field))) return unreadable();
        seen |= 1u << field;
        if (field == 3 || field == 4) {
            if (wire != 2 || v > n - at) return unreadable();
            NSData *part = [frame subdataWithRange:NSMakeRange(at, (NSUInteger)v)]; at += (NSUInteger)v;
            if (field == 3) json = part; else file = part;
        } else if (wire != 0) return unreadable();
        else if (field == 2) type = v;
    }
    if (!file.length) return nil;
    NSMutableDictionary *out = [@{@"$update": @(type), @"len": @(n), @"bytes": @(file.length)} mutableCopy];
    if (lock) out[@"$lockRecord"] = lock[@"$lockRecord"]; else out[@"sha256"] = SHA256Hex(file);
    id d = json.length ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil] : nil;
    if ([d isKindOfClass:NSDictionary.class]) {
        id name = d[@"Name"], start = d[@"Start"], size = d[@"Size"];
        if ([name isKindOfClass:NSString.class] && [name length] <= 128) out[@"name"] = RedactStringAt(name, 0);
        if ([start isKindOfClass:NSNumber.class]) out[@"start"] = start;
        if ([size isKindOfClass:NSNumber.class]) out[@"size"] = size;
    }
    return OwnMark(out);
}
static BOOL NumbersOnly(NSArray *a) { for (id e in a) if (![e isKindOfClass:NSNumber.class]) return NO; return YES; }
// Bytes written as text: runs of more than 64 characters of hex or Base64, and lists of more than 16 numbers, each replaced
// by its length, wherever in the text they stand. A SHA-256 (64 digits) stays. The four walks: both Base64 alphabets as one
// run, unless it has "/" and also "-" or "_", as a path does; then each alphabet alone; then numbers. One walk each, so a
// long text costs no more than its length.
typedef NS_ENUM(int, WLRun) { WLRunAny, WLRunStandard, WLRunURL, WLRunNumbers, WLRunCount };
static BOOL RunCharacter(unichar c, int kind) {
    if ((c >= '0' && c <= '9') || c == '\n' || c == '\r') return YES;   // Base64 in lines is one run
    if (kind == WLRunNumbers) return c == ',' || c == ' ' || c == '\t';
    if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '=') return YES;
    // The backslash: JSON text writes "/" as "\/".
    return (kind != WLRunURL && (c == '+' || c == '/' || c == '\\')) || (kind != WLRunStandard && (c == '-' || c == '_'));
}
static NSString *WithoutByteRuns(NSString *s) {
    for (int kind = 0; kind < WLRunCount && s.length >= 32; kind++) {
        NSUInteger n = s.length, kept = 0;
        NSMutableData *d = [NSMutableData dataWithLength:n * sizeof(unichar)];
        unichar *c = d.mutableBytes; [s getCharacters:c range:NSMakeRange(0, n)];
        NSMutableString *out = nil;
        for (NSUInteger i = 0; i < n;) {
            if (!RunCharacter(c[i], kind)) { i++; continue; }
            NSUInteger from = i, commas = 0; BOOL slash = NO, dash = NO;
            for (; i < n && RunCharacter(c[i], kind); i++) { commas += c[i] == ','; slash |= c[i] == '/'; dash |= c[i] == '-' || c[i] == '_'; }
            if (kind == WLRunNumbers ? commas < 16 : i - from <= 64 || (slash && dash)) continue;
            if (!out) out = [NSMutableString new];
            [out appendString:[s substringWithRange:NSMakeRange(kept, from - kept)]];
            [out appendString:RedactedMarker(i - from)];
            kept = i;
        }
        if (out) { [out appendString:[s substringFromIndex:kept]]; s = out; }
    }
    return s;
}
// The one pass that takes firmware out of a record, before anything in it is encoded. Returns the tree with every piece
// replaced, or the same object when there is nothing to replace. It goes through the whole record, so it doesn't matter how
// deep the bytes sit, under which name, or whether the id stands beside them, above them or in another branch.
// Update message: bytes are judged by UpdatePiece. A payload that is no bytes (a list, a longer text) is no form the app is
// known to use, and neither are bytes written as numbers or inside a text under another name: only their length is kept.
// What is below an update message, and the reply to one, belongs to it whatever other id it names.
// No id at all: bytes are replaced only when they read as a piece with a name or a start, by the type and the length alone, and
// numbers or byte runs in a payload only above kUnknownCap. Another message: left alone.
// Still written, by design: runs of up to 64 characters and lists of up to 16 numbers.
static id WithoutFirmware(id v, NSString *key, WLUpdate update, int depth) {
    if (!v || depth > kDepthCap) return v;
    if ([v isKindOfClass:NSSet.class]) v = [(NSSet *)v allObjects]; // JV writes a set as a list too
    BOOL map = [v isKindOfClass:NSDictionary.class];
    WLUpdate own = map ? UpdateByID(v) : WLUpdateUnknown;
    if (own == WLUpdateYes || (own == WLUpdateNo && update != WLUpdateYes)) update = own;
    if (update == WLUpdateUnknown && depth == 0) { update = UpdateInside(v, 0); if (update == WLUpdateYes) update = WLUpdateNear; }
    BOOL isUpdate = update == WLUpdateYes || update == WLUpdateNear, payload = [ProtocolByteKeys() containsObject:key];
    NSData *bytes = [v isKindOfClass:NSData.class] ? v : [v isKindOfClass:TIOWireSnapTyped.class] ? [(TIOWireSnapTyped *)v data] : nil;
    if (bytes) {
        NSDictionary *piece = update == WLUpdateNo ? nil : UpdatePiece(bytes);
        if (!piece || isUpdate) return piece ?: v;
        if (!piece[@"name"] && !piece[@"start"]) return v;
        // It only looks like one: the name and a digest could be somebody's text.
        NSMutableDictionary *form = [@{@"$update": piece[@"$update"], @"len": piece[@"len"]} mutableCopy];
        if (piece[@"$lockRecord"]) form[@"$lockRecord"] = piece[@"$lockRecord"];
        return OwnMark(form);
    }
    if (isUpdate) {
        if (map && ((NSDictionary *)v)[@"$typed"]) { id n = ((NSDictionary *)v)[@"len"]; return RedactedMarker([n isKindOfClass:NSNumber.class] ? [n unsignedIntegerValue] : 0); }
        if ([v isKindOfClass:NSArray.class] && (payload || ([(NSArray *)v count] > 16 && NumbersOnly(v)))) return RedactedMarker([(NSArray *)v count]);
        if ([v isKindOfClass:NSString.class]) return payload && [(NSString *)v length] > 64 ? RedactedMarker([(NSString *)v length]) : WithoutByteRuns(RedactStringAt(v, 0)); // first the rules that need the text whole: lock records, paths, named values
    } else if (update == WLUpdateUnknown && payload) {
        if ([v isKindOfClass:NSArray.class] && [(NSArray *)v count] > kUnknownCap && NumbersOnly(v)) return RedactedMarker([(NSArray *)v count]);
        if ([v isKindOfClass:NSString.class] && [(NSString *)v length] > kUnknownCap) return WithoutByteRuns(RedactStringAt(v, 0));
    }
    if (map) {
        NSMutableDictionary *out = nil;
        for (id k in (NSDictionary *)v) {
            id val = ((NSDictionary *)v)[k]; NSString *name = [k isKindOfClass:NSString.class] ? k : nil;
            if (TIOWireLogKeyIsSensitive(name) || (KeyIsSoft(name) && LooksLikeCredential(val))) continue; // JVDictionary hides it whole
            id clean = WithoutFirmware(val, name, update, depth + 1);
            if (clean != val) { if (!out) out = [(NSDictionary *)v mutableCopy]; out[k] = clean; }
        }
        return out ?: v;
    }
    if ([v isKindOfClass:NSArray.class]) {
        NSMutableArray *out = nil; NSUInteger i = 0;
        for (id e in (NSArray *)v) {
            id clean = WithoutFirmware(e, nil, update, depth + 1);
            if (clean != e) { if (!out) out = [(NSArray *)v mutableCopy]; out[i] = clean; }
            i++;
        }
        return out ?: v;
    }
    if ([v isKindOfClass:TIOWireSnapError.class]) {
        TIOWireSnapError *e = v, *out = [TIOWireSnapError new];
        out.code = WithoutFirmware(e.code, nil, update, depth + 1); out.message = WithoutFirmware(e.message, nil, update, depth + 1); out.details = WithoutFirmware(e.details, nil, update, depth + 1);
        return out;
    }
    return v;
}
static id JVRecord(id v) { return JV(WithoutFirmware(v, nil, WLUpdateUnknown, 0), 0); }

// ---- what stays in full, and what is opened ----
// The rule is closed. Four business numbers stay in full: 6 capabilities (JSON without an envelope: names of functions and their versions,
// such as app.aisubtitle.segment, both ways), 9 update (its firmware is taken out above), 11 the glasses' log and 16 pairing, which the log
// export uses. The launcher (15) stays in full for the commands listed in LauncherFrame, and the heading channel (88) for the messages that
// thd_known (heading_codec.h) knows: motion and compass values, and the glasses' own lines about their calibration. Any other frame, also one with a
// number nobody knows, is written as its envelope, and one that cannot be read as its length.
static BOOL IsDeviceBusiness(id number) {
    if (![number isKindOfClass:NSNumber.class]) return NO;
    uint8_t b = (uint8_t)[number integerValue];   // the bridge keeps the low byte, too
    return b == 6 || b == 9 || b == 11 || b == 16;
}
// 13 assistant, 14 recorder, 19 captions, 20 teleprompter, 21 notifications, 22 to-dos, 23 to 27 proactive AI and its services, 29 Live
// Rewind: their numbers are times, counters and ids, and stay. 32 navigation: any number can be a position, so the names alone stay.
static WLShow ShowOf(id business) {
    uint8_t b = [business isKindOfClass:NSNumber.class] ? (uint8_t)[business integerValue] : 0;
    return b == 32 ? WLShowNone : b == 13 || b == 14 || (b >= 19 && b <= 29) ? WLShowAll : WLShowCodes;
}
// The number a map names, spelled as UpdateByID reads it; nil for none. Two that differ count as an unknown one.
static id BusinessOf(id map) {
    if (![map isKindOfClass:NSDictionary.class]) return nil;
    id found = nil;
    for (id k in (NSDictionary *)map) {
        if (![k isKindOfClass:NSString.class] || [[(NSString *)k stringByReplacingOccurrencesOfString:@"_" withString:@""] caseInsensitiveCompare:@"businessid"] != NSOrderedSame) continue;
        id n = ((NSDictionary *)map)[k];
        if (n == NSNull.null) continue;
        if ([n isKindOfClass:NSString.class] && OnlyOf(n, @"0123456789", 18)) n = @([(NSString *)n longLongValue]);
        found = found && ![found isEqual:n] ? @255 : n;
    }
    return found;
}
// One number from two places; two that differ count as an unknown one, so nothing is shown for either.
static id OneBusiness(id a, id b) { return !a ? b : b && ![a isEqual:b] ? @255 : a; }
// The number of a whole message: its own and that of the map under "message".
static id MessageBusiness(id v) {
    NSDictionary *map = [v isKindOfClass:NSDictionary.class] ? v : nil;
    return OneBusiness(BusinessOf(map), BusinessOf(map[@"message"]));
}
// The bytes of a frame, as bytes or as a list of byte values; nil for anything else.
static NSData *FrameBytes(id value) {
    if ([value isKindOfClass:NSData.class]) return value;
    if ([value isKindOfClass:TIOWireSnapTyped.class]) return [(TIOWireSnapTyped *)value type] == 0 ? [(TIOWireSnapTyped *)value data] : nil;
    return [value isKindOfClass:NSArray.class] ? ListBytes(value) : nil;
}
// The names with a value in a JSON text, and in what was read from it. A name that stands twice in one object is read once, so then they differ.
static NSUInteger NamesWritten(NSString *json) {
    NSUInteger found = 0; BOOL inText = NO;
    for (NSUInteger i = 0; i < json.length; i++) {
        unichar c = [json characterAtIndex:i];
        if (inText && c == '\\') i++; else if (c == '"') inText = !inText; else if (c == ':' && !inText) found++;
    }
    return found;
}
static NSUInteger NamesRead(id v) {
    NSUInteger found = 0;
    if ([v isKindOfClass:NSDictionary.class]) { found = [(NSDictionary *)v count]; v = [(NSDictionary *)v allValues]; }
    if ([v isKindOfClass:NSArray.class]) for (id e in (NSArray *)v) found += NamesRead(e);
    return found;
}
// The data of a listed stock command, as it is or as JSON in a text: nothing, or only what the text rule shows, too (a number or yes/no
// with a name, one short word). Battery and light come as {"chargeType":…} and {"lux":…}.
static BOOL IsPlainData(id data) {
    if (!data || data == NSNull.null || [data isEqual:@""]) return YES;
    if ([data isKindOfClass:NSString.class] && [(NSString *)data hasPrefix:@"{"]) {
        id map = [NSJSONSerialization JSONObjectWithData:[(NSString *)data dataUsingEncoding:NSUTF8StringEncoding] ?: NSData.data options:0 error:nil];
        if (NamesRead(map) != NamesWritten(data)) return NO;
        data = map;
    }
    return data && [TextSafe(data, @"code", WLShowAll, 0) isEqual:data];
}
// A message about the dashboard's layout that its own reader takes in the direction of its tag: TBS: from the phone, TBR: from the glasses.
// It holds numbers only: a token that ends after two minutes, counters, places on a page and the numbers of apps and titles.
static BOOL BoardFrame(NSData *frame) {
    uint8_t raw[TB_CFG_RAW_MAX]; TBCfgPacket q;
    for (int reply = 0; reply < 2; reply++) { size_t n = tb_cfg_unwrap(frame.bytes, frame.length, raw, sizeof raw, reply); if (n) return tb_cfg_decode(raw, n, &q, reply); }
    return NO;
}
// A launcher frame: nil when it stays in full, otherwise what is written. It stays in full only if it can be read to its end, has nothing
// beside the command and its arguments, and the command is listed here: requests, settings and states without a name, a place, a health value or a text.
// Opened are, among others: generalStatus (prescription, name of the glasses), generalSettings, device_name_change, sync_user_name,
// sync_account_info, focus_mode (hours), sync_time (time zone), set_ai_wakeup_word, glass_preview and sync_apps (apps), the analytics
// reports, widget_uninstall and turbo_app_v1 (the name somebody gave a card or an app), and every card and configuration of the dashboard (mail, taxi, flight, weather, stocks, clocks, health, the user's own cards).
// Add a command only after reading what it carries.
static NSDictionary *LauncherFrame(NSData *frame) {
    static NSSet<NSString *> *plain, *records; static dispatch_once_t o;
    dispatch_once(&o, ^{
        plain = [NSSet setWithArray:@[@"request_general_status", @"request_general_settings", @"brightness_change", @"privacy_config", @"crown_config", @"wakeup_config",
                                      @"display_config", @"head_gestures", @"set_ai_voice_wakeup", @"set_ai_model_str", @"set_ai_lang", @"set_ai_work_mode", @"set_ai_state",
                                      @"life_log_guide", @"life_log_guide_launch", @"life_log_switch", @"life_log_switch_result", @"setup_control", @"factory_reset", @"factory_reset_ack",
                                      @"battery_change", @"hall_state", @"mic_status", @"screen_status",
                                      // Our firmware's replies: fixed records of numbers. turbo_media_v1 has song texts, too: see below.
                                      @"turbo_music_v1", @"turbo_nav_v1", @"turbo_focus_v1", @"turbo_diagnostics_v1", @"turbo_display_v1", @"turbo_media_v1"]];
        // Our firmware's 74-byte records (type 127): lock, battery, flash copy, language, media switch, menu, tiles, and the camera's
        // commands and answers, which are numbers. A camera record with a piece of a picture is longer: see below. The dashboard's layout has a rule of
        // its own (BoardFrame).
        records = [NSSet setWithArray:@[@"TLK:", @"TKA:", @"TBQ:", @"TBA:", @"TDQ:", @"TDR:", @"TLG:", @"TLA:", @"TMS:", @"TMR:", @"TML:", @"TMA:", @"TTL:", @"TTA:", @"TCM:", @"TCA:"]];
    });
    NSString *json = nil;
    NSMutableDictionary *envelope = [TextBytes(frame, WLShowCodes, 0, &json) mutableCopy];
    if (!json) return envelope;   // it cannot be read, or it has no JSON
    for (NSString *k in envelope) if (![envelope[k] isKindOfClass:NSNumber.class] && ![k isEqualToString:@"message"] && ![envelope[k] isEqual:(@{@"$hidden": @"bytes", @"len": @0})]) return envelope;
    if ([envelope[@"type"] isEqual:@127]) {
        if (json.length < 4) return envelope;
        NSString *tag = [json substringToIndex:4];
        if ([records containsObject:tag] && json.length == 68 && OnlyOf([json substringFromIndex:4], @"0123456789abcdef", 64)) return nil;
        if (BoardFrame(frame)) return nil;
        if ([tag hasSuffix:@":"] && OnlyOf([tag substringToIndex:3], @"ABCDEFGHIJKLMNOPQRSTUVWXYZ", 3)) envelope[@"record"] = tag;
        // camera.h: "TCM1", version, operation, result, 0, then session, sequence and three numbers of 4 bytes each, checksum, picture. The first
        // 28 bytes stay, the picture and the checksum over it don't.
        if ([tag isEqualToString:@"TCM:"] && json.length > 68 && OnlyOf([json substringFromIndex:4], @"0123456789abcdef", 480) && [json hasPrefix:@"TCM:54434d3101"]) envelope[@"record"] = [json substringToIndex:60];
        return envelope;
    }
    id map = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    id command = [map isKindOfClass:NSDictionary.class] ? ((NSDictionary *)map)[@"cmd"] : nil, payload = command ? ((NSDictionary *)map)[@"payload"] : nil;
    // The glasses' answer to a card (type 19) is one small whole number, the result: 0 is yes. It stays when nothing else is in the answer.
    id result = [envelope[@"type"] isEqual:@19] && [payload isKindOfClass:NSDictionary.class] && [(NSDictionary *)payload count] == 1 && [(NSDictionary *)map count] == 2 ? ((NSDictionary *)payload)[@"value"] : nil;
    if ([command isKindOfClass:NSString.class] && [result isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)result) != CFBooleanGetTypeID() && fabs([result doubleValue]) < 1000 && [result doubleValue] == (double)[result integerValue])
        envelope[@"message"] = [envelope[@"message"] stringByReplacingOccurrencesOfString:@"\"<hidden number>\"" withString:[result stringValue]];
    if (![command isKindOfClass:NSString.class] || ![plain containsObject:command] || [(NSDictionary *)map count] != (payload ? 2u : 1u)) return envelope;
    // Listed, but in a form that the command isn't known to have: opened.
    if (NamesRead(map) != NamesWritten(json) || (payload && (![payload isKindOfClass:NSDictionary.class] || !OnlyArguments(payload)))) return envelope;
    for (NSString *k in @[@"value", @"mode", @"version"]) if (payload[k] && ![payload[k] isKindOfClass:NSNumber.class]) return envelope;
    if ([command hasPrefix:@"turbo_"] && !([payload[@"data"] isKindOfClass:NSString.class] && OnlyOf(payload[@"data"], @"0123456789abcdef", 4096))) return envelope;   // our records are hex
    if (![command hasPrefix:@"turbo_"] && !IsPlainData(payload[@"data"])) return envelope;
    if (![command isEqualToString:@"turbo_media_v1"]) return nil;
    // media_codec.h: "TMN1", version, kind, page, pages, generation, 16 bytes, checksum. Kinds 1 (state) and 5 (track) are numbers, 2 to 4 are
    // title, artist and album: their first 12 bytes stay, the text and its checksum don't.
    id hex = [payload isKindOfClass:NSDictionary.class] ? ((NSDictionary *)payload)[@"data"] : nil;
    if (![hex isKindOfClass:NSString.class] || [(NSString *)hex length] != 64 || !OnlyOf(hex, @"0123456789abcdef", 64) || ![(NSString *)hex hasPrefix:@"544d4e3101"]) return envelope;
    NSString *kind = [(NSString *)hex substringWithRange:NSMakeRange(10, 2)];
    if ([kind isEqualToString:@"01"] || [kind isEqualToString:@"05"]) return nil;
    envelope[@"record"] = [(NSString *)hex substringToIndex:24];
    return envelope;
}
// What stands under payload or data of a message with such a frame.
static id FrameValue(id value, id business) {
    BOOL heading = [business isEqual:@(THD_BUSINESS)];
    NSData *bytes = heading || ([business isKindOfClass:NSNumber.class] && (uint8_t)[business integerValue] == 15) ? FrameBytes(value) : nil;
    if (heading && bytes && thd_known(bytes.bytes, bytes.length)) return ProtocolBytes([value isKindOfClass:NSArray.class] ? bytes : value);
    if (!bytes || heading) return TextSafe(value, nil, ShowOf(business), 0);
    return LauncherFrame(bytes) ?: ProtocolBytes([value isKindOfClass:NSArray.class] ? bytes : value);
}
// A message whose frame is opened: everything goes through TextSafe. Only what the link itself says stays, why something was not sent: a
// reply that is a text, errorMessage, and message as long as no frame number stands beside or above it.
static id FrameSafe(id v, id business, BOOL link, int depth) {
    WLShow show = ShowOf(business) == WLShowAll ? WLShowAll : WLShowCodes;
    if ([v isKindOfClass:NSString.class]) return JV(v, depth);
    if ([v isKindOfClass:TIOWireSnapError.class]) {
        TIOWireSnapError *e = v;
        return @{@"$error": @{@"code": TextSafe(e.code, @"code", show, depth + 1), @"message": JV(e.message, depth + 1), @"details": TextSafe(e.details, nil, show, depth + 1)}};
    }
    id safe = TextSafe(v, nil, show, depth);
    if (![v isKindOfClass:NSDictionary.class] || ![safe isKindOfClass:NSMutableDictionary.class] || IsOwnMark(v)) return safe;
    NSDictionary *map = v; NSMutableDictionary *out = safe;
    id own = BusinessOf(map), number = own ?: business;
    // The heading channel's bytes stay only when no number above names another channel.
    if (business && [number isEqual:@(THD_BUSINESS)]) number = OneBusiness(business, number);
    for (NSString *k in ProtocolByteKeys()) if (map[k]) out[k] = FrameValue(map[k], number);
    link = link && !own;
    id message = map[@"message"], why = map[@"errorMessage"];
    if ([message isKindOfClass:NSDictionary.class] || (link && [message isKindOfClass:NSString.class])) out[@"message"] = FrameSafe(message, number, link, depth + 1);
    if ([why isKindOfClass:NSString.class]) out[@"errorMessage"] = JV(why, depth + 1);
    return out;
}
// A message of the link without a frame number (connection, files), and what stands beside a device frame: hidden are the values under
// payload or data, whatever their type, and a map inside that names another business.
static void HideLooseFrames(id encoded, id original) {
    if ([original isKindOfClass:TIOWireSnapError.class] && [encoded isKindOfClass:NSDictionary.class]) {
        encoded = ((NSDictionary *)encoded)[@"$error"]; original = @{@"details": [(TIOWireSnapError *)original details] ?: NSNull.null};
    }
    if ([original isKindOfClass:NSDictionary.class] && [encoded isKindOfClass:NSMutableDictionary.class] && !IsOwnMark(original)) {
        for (NSString *k in (NSDictionary *)original) {
            id value = ((NSDictionary *)original)[k], inner = BusinessOf(value); NSString *slot = TIOWireLogScrubIdentifiers(k);
            if ([ProtocolByteKeys() containsObject:k]) ((NSMutableDictionary *)encoded)[slot] = TextSafe(value, nil, WLShowCodes, 0);
            else if (inner && !IsDeviceBusiness(inner)) ((NSMutableDictionary *)encoded)[slot] = FrameSafe(value, inner, NO, 0);
            else HideLooseFrames(((NSDictionary *)encoded)[slot], value);
        }
    } else if ([original isKindOfClass:NSArray.class] && [encoded isKindOfClass:NSMutableArray.class]) {
        NSArray *from = original; NSMutableArray *to = encoded;
        for (NSUInteger i = 0; i < MIN(from.count, MIN(to.count, kItemCap)); i++) {
            id inner = BusinessOf(from[i]);
            if (inner && !IsDeviceBusiness(inner)) to[i] = FrameSafe(from[i], inner, NO, 0); else HideLooseFrames(to[i], from[i]);
        }
    }
}
// A message with a device frame: its bytes in full. `original` is the recorder's own snapshot or decoded tree (plain dictionaries) after
// WithoutFirmware: a piece of firmware is a dictionary there, so it is never written in full.
static void PromoteProtocolFields(id encoded, id original) {
    if (![encoded isKindOfClass:NSMutableDictionary.class] || ![original isKindOfClass:NSDictionary.class]) return;
    for (NSString *k in ProtocolByteKeys()) {
        NSDictionary *full = ProtocolBytes(((NSDictionary *)original)[k]);
        if (full) ((NSMutableDictionary *)encoded)[k] = full;
    }
}
// A failed file transfer gives iOS's own sentence, and that can quote the file's name: from the first quotation mark to the last one the
// text is written as its length. The apostrophe of "couldn't" is the mark that closes a single quotation, so it counts only after an opening one.
static id WithoutQuotes(id text) {
    if (![text isKindOfClass:NSString.class]) return text;
    NSString *s = text, *marks = @"\"\u201c\u201d\u201e\u201f\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\u2018";
    NSRange first = [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:marks]];
    if (first.location == NSNotFound) return s;
    NSRange last = [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:[s characterAtIndex:first.location] == 0x2018 ? [marks stringByAppendingString:@"\u2019"] : marks] options:NSBackwardsSearch];
    NSUInteger from = first.location + 1, to = last.location > first.location ? last.location : s.length;
    return [s stringByReplacingCharactersInRange:NSMakeRange(from, to - from) withString:RedactedMarker(to - from)];
}
// Two events of the link hold more than its state. fileShareFailed: see above. onRNAnalyticsEvent reports each web request that the glasses
// make through the phone, with its host, path and error text (netproxy_http_request_finished): text traffic. A report nobody knows, and one
// that names a glasses business or answers a call that does (no such report is known), keeps codes at most.
static BOOL IsReport(id v) { return [v isKindOfClass:NSDictionary.class] && [((NSDictionary *)v)[@"eventType"] isEqual:@"onRNAnalyticsEvent"]; }
static WLShow ShowOfReport(NSDictionary *report, id business) {
    if (business) return MIN(ShowOf(business), WLShowCodes);
    return [report[@"eventId"] isEqual:@"netproxy_http_request_finished"] ? WLShowAll : WLShowCodes;
}
static id WithoutFailedName(id v) {
    if (![v isKindOfClass:NSDictionary.class] || ![((NSDictionary *)v)[@"eventType"] isEqual:@"fileShareFailed"]) return v;
    NSMutableDictionary *out = [(NSDictionary *)v mutableCopy];
    for (NSString *k in @[@"error", @"message", @"errorMessage"]) {
        id e = out[k];
        if ([e isKindOfClass:NSDictionary.class] && ((NSDictionary *)e)[@"message"]) { NSMutableDictionary *m = [(NSDictionary *)e mutableCopy]; m[@"message"] = WithoutQuotes(m[@"message"]); out[k] = m; }
        else if (e) out[k] = WithoutQuotes(e);
    }
    return out;
}
// A value of the link (arguments, a reply, an event) as it is written. given: the number of the call that a reply belongs to; numbers of its
// own that differ from it, or from each other, count as an unknown one.
static id LinkValue(id v, id given) {
    id business = OneBusiness(given, MessageBusiness(v));
    if (IsReport(v)) return TextSafe(v, nil, ShowOfReport(v, business), 1);
    v = WithoutFailedName(v);
    if (business && !IsDeviceBusiness(business)) return FrameSafe(v, business, YES, 1);
    if (!business && ([v isKindOfClass:NSData.class] || [v isKindOfClass:TIOWireSnapTyped.class] || [v isKindOfClass:NSArray.class])) return TextSafe(v, nil, WLShowCodes, 1);   // it could be the frame itself
    id out = JV(v, 1);
    HideLooseFrames(out, v);
    if (business) {
        PromoteProtocolFields(out, v);
        if ([v isKindOfClass:NSDictionary.class] && [out isKindOfClass:NSDictionary.class]) PromoteProtocolFields(((NSDictionary *)out)[@"message"], ((NSDictionary *)v)[@"message"]);
    }
    return out;
}

static BOOL IsParameters(NSString *key);
static NSString *RuleName(NSDictionary *map, NSString *key);
// text: the map belongs to text traffic (below): its values go through TextSafe, and a key that is no field name is hidden, too.
static id JVDictionary(NSDictionary *d, int depth, BOOL text, WLShow show) {
    NSMutableArray<NSArray *> *pairs = [NSMutableArray new];
    for (id k in d) {
        NSString *ks = [k isKindOfClass:NSString.class] ? k : [NSString stringWithFormat:@"%@", k];
        [pairs addObject:@[ks, d[k]]];
    }
    [pairs sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithCapacity:pairs.count];
    NSUInteger count = 0;
    for (NSArray *p in pairs) {
        if (++count > kItemCap) { out[@"$truncated"] = @(pairs.count - kItemCap); break; }
        id val = p[1];
        BOOL hide = val != NSNull.null && (TIOWireLogKeyIsSensitive(p[0]) || (KeyIsSoft(p[0]) && LooksLikeCredential(val)));
        NSString *outKey = text && !IsFieldName(p[0]) ? RedactedMarker([(NSString *)p[0] length]) : TIOWireLogScrubIdentifiers(p[0]);
        if (out[outKey]) outKey = [NSString stringWithFormat:@"%@#%lu", outKey, (unsigned long)count];
        NSString *word = Words(p[0]).lastObject ?: @"";
        if ([@[@"device", @"devices", @"peer", @"glasses"] containsObject:word]) val = WithoutDeviceName(val);
        if (hide) out[outKey] = RedactedMarker(ValueLength(val));
        else if (val != NSNull.null && (IsPrivateName(p[0], d, text) || IsLocationValue(p[0], val))) out[outKey] = [val isKindOfClass:NSNumber.class] ? @"<hidden number>" : IsMarker(val) ? val : RedactedMarker(ValueLength(val));
        else if (!text && [val isKindOfClass:NSString.class] && ([word isEqualToString:@"name"] || [word isEqualToString:@"path"]) && [[Words(p[0]) componentsJoinedByString:@""] hasSuffix:[@"file" stringByAppendingString:word]]) out[outKey] = WithoutFileName(JV(val, depth + 1));
        else if (text) out[outKey] = TextSafe(val, RuleName(d, p[0]), IsParameters(p[0]) || (show == WLShowCodes && [p[0] isEqual:@"data"]) ? WLShowNone : show, depth + 1);
        else if ([p[0] isEqual:@"chunkData"] && val != NSNull.null) out[outKey] = HiddenBytes(ValueLength(val));   // a piece of a file, also of a teleprompter script
        else out[outKey] = JV(val, depth + 1);
    }
    return out;
}

static id JV(id v, int depth) {
    if (!v || v == NSNull.null) return NSNull.null;
    if (depth > kDepthCap) return @"<depth limit>";
    if ([v isKindOfClass:NSString.class]) return RedactStringAt(v, depth);
    if ([v isKindOfClass:NSNumber.class]) {
        if (CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID()) return v;
        double dv = [v doubleValue];
        if (isnan(dv) || isinf(dv)) return [v description];
        return v;
    }
    if ([v isKindOfClass:NSData.class]) return BytesObject(v, @"bytes");
    if ([v isKindOfClass:NSDictionary.class]) return JVDictionary(v, depth, NO, WLShowNone);
    if ([v isKindOfClass:NSArray.class] || [v isKindOfClass:NSSet.class]) {
        NSArray *a = [v isKindOfClass:NSSet.class] ? [(NSSet *)v allObjects] : v;
        NSDictionary *lock = HiddenLockList(a);
        if (lock) return lock;
        NSMutableArray *out = [NSMutableArray arrayWithCapacity:MIN(a.count, kItemCap)];
        for (id e in a) {
            if (out.count >= kItemCap) { [out addObject:@{@"$truncated": @(a.count - kItemCap)}]; break; }
            [out addObject:JV(e, depth + 1)];
        }
        return out;
    }
    if ([v isKindOfClass:NSDate.class]) return @{@"$date": @([(NSDate *)v timeIntervalSince1970])};
    if ([v isKindOfClass:TIOWireSnapTyped.class]) {
        TIOWireSnapTyped *t = v;
        return BytesObject(t.data, [@"typed:" stringByAppendingString:TypedName(t.type)]);
    }
    if ([v isKindOfClass:TIOWireSnapError.class]) {
        TIOWireSnapError *e = v;
        return @{@"$error": [@{@"code": JV(e.code, depth + 1), @"message": JV(e.message, depth + 1), @"details": JV(e.details, depth + 1)} mutableCopy]};
    }
    NSString *cls = NSStringFromClass([v class]);
    if ([cls isEqualToString:@"FlutterStandardTypedData"]) {
        id data = KVC(v, @"data"), type = KVC(v, @"type");
        NSUInteger t = [type isKindOfClass:NSNumber.class] ? [type unsignedIntegerValue] : NSNotFound;
        if ([data isKindOfClass:NSData.class]) return BytesObject(data, [@"typed:" stringByAppendingString:TypedName(t)]);
    }
    if ([cls isEqualToString:@"FlutterError"])
        return @{@"$error": @{@"code": JV(KVC(v, @"code"), depth + 1), @"message": JV(KVC(v, @"message"), depth + 1), @"details": JV(KVC(v, @"details"), depth + 1)}};
    if ([cls isEqualToString:@"NSObject"]) return @{@"$": @"sentinel (FlutterMethodNotImplemented)"};
    // An unknown class (a newer plugin's reply type, say) is kept as its class and a short description.
    // A description that throws is not the recorder's problem: the record keeps the class name only.
    NSString *desc = nil;
    @try { desc = [v description]; } @catch (__unused id e) { desc = nil; }
    if (![desc isKindOfClass:NSString.class]) return @{@"$class": cls, @"$desc": @"<description unavailable>"};
    // Masked before it is cut, because half an id is no longer seen as one; but not the whole of a very long one, which the patterns skip.
    desc = RedactStringAt(desc.length > 4096 ? [desc substringToIndex:4096] : desc, depth);
    return @{@"$class": cls, @"$desc": desc.length > 256 ? [desc substringToIndex:256] : desc};
}

id TIOWireLogJSON(id value) { return JVRecord(value); }

// ============================================================ text traffic: what people say, read and receive
// On the channels and methods below no text is written, only its length. The rule is closed: a text is shown only under a known name
// that holds a code (a state, a type, an id, a language) and only if it looks like one, so a field nobody knows is hidden. Field names,
// numbers with a name (but not a position: IsPrivateName), yes/no values, order and times stay. Bytes there are speech or text: length only, no first bytes, and no
// digest, because a short text is quickly guessed from its digest.
BOOL TIOWireLogIsText(NSString *channel, NSString *method) {
    static NSArray<NSString *> *names; static dispatch_once_t o;
    dispatch_once(&o, ^{
        // Assistant, speech recognition, captions and translation, spoken answers, memos, notifications, to-dos. vad_status is the main
        // plugin's event channel: captions with their translation, and the questions and hints of proactive AI. Then calendar, reminders
        // and calls (rayneo_native_plugin), and the questions to the map's assistant (queryAgentPoi, agent_frames).
        // Last the app's own log lines, from both sides (onNativeLog, appendPluginLogs): they quote questions, answers and glasses frames.
        names = @[@"_voice_assistant_", @"_ask_ai_", @"_always_on_", @"_live_rewind_", @"_asr_", @"_vad_status_", @"_fuzzy_", @"translat", @"caption", @"subtitle",
                  @"_tts_", @"_memo_", @"notif", @"_todo_", @"_rayneo_native_plugin_", @"_phone_state_", @"_agent_", @"_logging_", @"_plugin_logs_",
                  // Places, routes and the position (the map plugin, its views, whose names end in a number, and its location messages), the taxi
                  // link, walking or driving, the title of the teleprompter script (volume_key) and startProactiveAi (user name, position).
                  @"_native_map_", @"_amap_link_", @"_activity_recognition_", @"_volume_key_", @"_proactive_ai_"];
    });
    // Two channels of the native plugin only measure the app (memory, what keeps it running).
    if ([channel isEqual:@"rayneo_native_plugin/process_memory"] || [channel isEqual:@"rayneo_native_plugin/keepalive_diagnostics"]) return NO;
    for (NSString *s in @[channel ?: @"", method ?: @""]) {
        if (s.length > 200) continue;   // no name is that long
        NSString *words = [NSString stringWithFormat:@"_%@_", [Words(s) componentsJoinedByString:@"_"]];   // onAsrResult -> _on_asr_result_
        for (NSString *n in names) if ([words containsString:n]) return YES;
    }
    return NO;
}
static BOOL OnlyOf(NSString *s, NSString *letters, NSUInteger most) {
    return s.length && s.length <= most && [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:letters].invertedSet].location == NSNotFound;
}
#define WL_LETTERS @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"
// A key of text traffic is shown if it is written like a field name: one word that starts small, no spaces and no other alphabet. A
// person's name or a sentence as a key is hidden. New field names stay readable, so their number and order can be followed.
static BOOL IsFieldName(NSString *s) {
    return OnlyOf(s, WL_LETTERS, 48) && !([s characterAtIndex:0] >= 'A' && [s characterAtIndex:0] <= 'Z') && !([s characterAtIndex:0] >= '0' && [s characterAtIndex:0] <= '9');
}
// What stands under such a name was said: the parameters of a spoken command, or of a tool that the model calls.
static BOOL IsParameters(NSString *key) {
    static NSSet<NSString *> *names; static dispatch_once_t o;
    dispatch_once(&o, ^{ names = [NSSet setWithArray:@[@"param", @"params", @"parameter", @"parameters", @"slot", @"slots", @"arg", @"args", @"argument", @"arguments"]]; });
    return [names containsObject:Words(key).lastObject ?: @""];
}
// The payload of a launcher command: value, mode, data, and version in the dashboard's.
static BOOL OnlyArguments(NSDictionary *map) {
    for (id k in map) if (![@[@"value", @"mode", @"data", @"version"] containsObject:k]) return NO;
    return YES;
}
// The name by which a value is judged. "name" in a connection report and "tag" in a log line say which event or part of the app it is;
// anywhere else both can be somebody's words. "value" beside "mode" is a launcher command's own argument, if the map has nothing but the
// fields of such a command; anywhere else it can be a measurement.
static NSString *RuleName(NSDictionary *map, NSString *key) {
    if ([key isEqualToString:@"name"] && [map[@"eventType"] isEqual:@"connectionReport"]) return @"event";
    if ([key isEqualToString:@"tag"] && map[@"level"]) return @"event";
    if ([key isEqualToString:@"value"] && map[@"mode"] && [map[key] isKindOfClass:NSNumber.class] && fabs([map[key] doubleValue]) < 1000 && OnlyArguments(map)) return @"code";
    return key;
}
// Five digits, or four without a letter: it could be a number that somebody was told.
static BOOL LooksLikeNumber(NSString *s) {
    NSUInteger digits = 0, letters = 0;
    for (NSUInteger i = 0; i < s.length; i++) { unichar c = [s characterAtIndex:i]; if (c >= '0' && c <= '9') digits++; else if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) letters++; }
    return digits > 4 || (digits == 4 && !letters);
}
// A web address or the path of a file: more than one slash, or one in front. "audio/pcm" is neither.
static BOOL IsAddress(NSString *s) { return [s hasPrefix:@"/"] || [s componentsSeparatedByString:@"/"].count > 2; }
// The only names whose text is shown, as whole names (errorCode and error_code alike), and only one short word of it. To see another
// one, add it here. IDs and versions may look like a number. "result" is not here: it is also what a spoken command answered.
typedef NS_ENUM(NSInteger, WLName) { WLNameOther, WLNameCode, WLNameID, WLNameCount };
static WLName KindOfName(NSString *key) {
    static NSSet<NSString *> *codes, *ids, *counts; static dispatch_once_t o;
    dispatch_once(&o, ^{
        codes = [NSSet setWithArray:@[@"type", @"event", @"eventtype", @"eventname", @"messagetype", @"waketype", @"exittype", @"intentbiztype", @"confirmtype", @"targettype",
                                      @"action", @"stage", @"state", @"statename", @"status", @"phase", @"code", @"errorcode", @"reasoncode", @"resultcode",
                                      @"reason", @"endreason", @"rawreason", @"stopreason", @"cmd", @"mode", @"enginemode", @"displaymode", @"layoutmode", @"domain", @"intent", @"sub",
                                      @"commandname", @"toolname", @"role", @"scope", @"business", @"direction", @"source", @"audiosource", @"audioorigin", @"lang", @"language",
                                      @"languagecode", @"sourcelanguage", @"targetlanguage", @"transcriptionsourcelanguage", @"level", @"fileprefix", @"codec", @"method",
                                      // Why a web request of the glasses failed (onRNAnalyticsEvent).
                                      @"failurestage", @"failurereason", @"exceptiontype", @"nativeerrordomain", @"bridgefailurestage", @"bridgefailurereason", @"bridgeexceptiontype", @"deliverystatus"]];
        ids = [NSSet setWithArray:@[@"sid", @"sessionid", @"runtimesessionid", @"dialogid", @"roundid", @"round", @"taskid", @"requestid", @"commandrequestid", @"queryid",
                                    @"msgid", @"messageid", @"customid", @"streamid", @"eventid", @"proactivehintid", @"callid", @"traceid", @"version", @"businessid",
                                    @"requestmsgid", @"proxyerrorcode", @"nativeerrorcode"]];
        // For numbers only: counts, and the states in the glasses' general status.
        counts = [NSSet setWithArray:@[@"count", @"total", @"index", @"seq", @"sequence", @"size", @"len", @"length", @"progress", @"priority", @"unread", @"battery", @"batttemp", @"brightness", @"lux",
                                       @"chargetype", @"hallstatus", @"micstatus", @"screenstatus"]];
    });
    NSString *name = key ? [Words(key) componentsJoinedByString:@""] : @"";
    return [ids containsObject:name] ? WLNameID : [codes containsObject:name] ? WLNameCode : [counts containsObject:name] ? WLNameCount : WLNameOther;
}
static BOOL IsShown(NSString *s, NSString *key) {
    WLName kind = KindOfName(key);
    return (kind == WLNameID || (kind == WLNameCode && !LooksLikeNumber(s))) && OnlyOf(s, WL_LETTERS @".:/#+-", 64) && !IsAddress(s);
}
static BOOL IsMarker(id v) {
    NSString *s = v;
    if (![v isKindOfClass:NSString.class] || ![s hasPrefix:@"<redacted len="] || ![s hasSuffix:@">"]) return NO;
    NSString *inner = [s substringWithRange:NSMakeRange(14, s.length - 15)];
    NSRange stop = [inner rangeOfString:@" stop="];
    if (stop.location == NSNotFound) return OnlyOf(inner, @"0123456789", 12);
    // Only words of the closed list after "stop=".
    NSArray<NSString *> *words = [[inner substringFromIndex:NSMaxRange(stop)] componentsSeparatedByString:@","];
    NSString *joined = [words componentsJoinedByString:@" "];
    return OnlyOf([inner substringToIndex:stop.location], @"0123456789", 12) && words.count <= 4 && [UpdateStopWordsIn(joined) isEqualToArray:words];
}
static NSDictionary *HiddenBytes(NSUInteger length) { return @{@"$hidden": @"bytes", @"len": @(length)}; }
static BOOL Varint(const uint8_t *p, NSUInteger n, NSUInteger *i, uint64_t *v) {
    *v = 0;
    for (int shift = 0; shift < 64 && *i < n; shift += 7) { uint8_t b = p[(*i)++]; *v |= (uint64_t)(b & 127) << shift; if (!(b & 128)) return YES; }
    return NO;
}
// Bytes of text traffic: their length. The glasses' envelope (protobuf: 1 version, 2 type, 3 JSON text, 4 bytes, 5 sequence, 6 mode) is opened: its numbers
// stay, its JSON goes through the rule, its bytes are a length again. Anything else is the length alone. json: the JSON as it came, only
// for an envelope that was read to its end.
static NSDictionary *TextBytes(NSData *d, WLShow show, int depth, NSString **json) {
    NSDictionary *lock = HiddenLockRecord(d);
    if (lock) return lock;
    NSMutableDictionary *out = [NSMutableDictionary new]; NSString *found = nil;
    const uint8_t *p = d.bytes; NSUInteger i = 0, n = d.length;
    while (i < n) {
        uint64_t tag = 0, value = 0;
        if (!Varint(p, n, &i, &tag) || !Varint(p, n, &i, &value) || tag < 8) return HiddenBytes(n);
        uint64_t field = tag >> 3, wire = tag & 7;
        if (field > 6 || (wire != 0 && wire != 2)) return HiddenBytes(n);
        NSString *name = @[@"version", @"type", @"message", @"data", @"sequence", @"mode"][field - 1];
        if (out[name]) return HiddenBytes(n);
        if (wire == 0) { out[name] = @(value); continue; }
        if (value > n - i) return HiddenBytes(n);
        NSData *part = [d subdataWithRange:NSMakeRange(i, (NSUInteger)value)]; i += (NSUInteger)value;
        NSString *text = field == 3 ? [[NSString alloc] initWithData:part encoding:NSUTF8StringEncoding] : nil;
        if (text) found = text;
        out[name] = text ? TextSafe(text, nil, show, depth + 1) : HiddenBytes(part.length);
    }
    if (![out[@"version"] isEqual:@1] || ![out[@"type"] isKindOfClass:NSNumber.class]) return HiddenBytes(n);
    out[@"len"] = @(n);
    if (json) *json = found;
    return out;
}
// key: the name the value stands under; the elements of a list and JSON inside a text have none. show: None inside the parameters of a
// spoken command, where every text, number and yes/no is something that was said.
static id TextSafe(id v, NSString *key, WLShow show, int depth) {
    if (!v || v == NSNull.null) return NSNull.null;
    if (depth > kDepthCap) return @"<depth limit>";
    if ([v isKindOfClass:NSString.class]) {
        NSString *s = v, *lock = HiddenLockText(s);
        if (lock) return lock;
        if (IsMarker(s)) return s;   // the firmware pass already wrote a length
        // JSON carried as text keeps its shape, whatever its length.
        NSRange start = [s rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet.invertedSet];
        if (start.length && ([s characterAtIndex:start.location] == '{' || [s characterAtIndex:start.location] == '[')) {
            NSData *utf8 = [s dataUsingEncoding:NSUTF8StringEncoding];
            id parsed = utf8 ? [NSJSONSerialization JSONObjectWithData:utf8 options:0 error:nil] : nil, safe = parsed ? TextSafe(parsed, nil, show, depth + 1) : nil;
            NSData *json = safe && [NSJSONSerialization isValidJSONObject:safe] ? [NSJSONSerialization dataWithJSONObject:safe options:NSJSONWritingSortedKeys error:nil] : nil;
            return (json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil) ?: TextMarker(s);   // "[FotaService] ..." is no JSON
        }
        return show != WLShowNone && IsShown(s, key) ? RedactStringAt(s, depth) : TextMarker(s);
    }
    if ([v isKindOfClass:NSNumber.class] || [v isKindOfClass:NSDate.class]) {
        BOOL yesNo = [v isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID();
        return show == WLShowAll || (show == WLShowCodes && (yesNo || KindOfName(key) != WLNameOther)) ? JV(v, depth) : @"<hidden number>";
    }
    NSData *bytes = [v isKindOfClass:NSData.class] ? v : [v isKindOfClass:TIOWireSnapTyped.class] ? [(TIOWireSnapTyped *)v data] : nil;
    if (bytes) return TextBytes(bytes, show, depth, nil);
    if ([v isKindOfClass:NSDictionary.class]) {
        NSDictionary *m = v;
        if (!IsOwnMark(m)) return JVDictionary(m, depth, YES, show);
        return m[@"$typed"] ? @{@"$typed": m[@"$typed"], @"len": m[@"len"], @"values": @{@"$hidden": @"numbers", @"len": m[@"len"]}} : m;
    }
    if ([v isKindOfClass:NSArray.class]) {
        NSArray *a = v; NSDictionary *lock = HiddenLockList(a);
        if (lock) return lock;
        // A number in a list has no name and can be a letter or a piece of speech: hidden, also in a short or a mixed list.
        NSUInteger numbers = 0, empty = 0; for (id e in a) if ([e isKindOfClass:NSNumber.class]) numbers++; else if (e == NSNull.null) empty++;
        if (numbers && numbers + empty == a.count) return @{@"$hidden": @"numbers", @"len": @(a.count)};
        NSMutableArray *out = [NSMutableArray arrayWithCapacity:MIN(a.count, kItemCap)];
        for (id e in a) {
            if (out.count >= kItemCap) { [out addObject:@{@"$truncated": @(a.count - kItemCap)}]; break; }
            [out addObject:[e isKindOfClass:NSNumber.class] ? @"<hidden number>" : TextSafe(e, nil, show, depth + 1)];
        }
        return out;
    }
    if ([v isKindOfClass:TIOWireSnapError.class]) {
        TIOWireSnapError *e = v;
        return @{@"$error": @{@"code": TextSafe(e.code, @"code", show, depth + 1), @"message": TextSafe(e.message, @"message", show, depth + 1), @"details": TextSafe(e.details, @"details", show, depth + 1)}};
    }
    return @{@"$class": NSStringFromClass([v class])};   // no description: it could hold a text
}

// ============================================================ standard codec decoder (no Flutter dependency)
typedef struct { const uint8_t *p; NSUInteger n, i; BOOL bad; int depth; } Reader;
static uint8_t RB(Reader *r) { if (r->i >= r->n) { r->bad = YES; return 0; } return r->p[r->i++]; }
static const uint8_t *RBytes(Reader *r, NSUInteger len) {
    if (r->bad || len > r->n - r->i) { r->bad = YES; return NULL; }
    const uint8_t *q = r->p + r->i; r->i += len; return q;
}
static NSUInteger RSize(Reader *r) {
    uint8_t b = RB(r);
    if (b < 254) return b;
    const uint8_t *q = RBytes(r, b == 254 ? 2 : 4);
    if (!q) return 0;
    uint32_t v = 0; memcpy(&v, q, b == 254 ? 2 : 4);
    return b == 254 ? (uint16_t)v : v;
}
static void Align(Reader *r, NSUInteger a) { NSUInteger m = r->i % a; if (m) r->i += a - m; if (r->i > r->n) r->bad = YES; }

// Type bytes of Flutter's StandardMessageCodec (dart:services message_codecs.dart, FlutterStandardCodec on iOS;
// checked against -[FlutterStandardWriter writeValue:] in the 1.0.7 app's Flutter.framework).
enum {
    kStdNull = 0, kStdTrue = 1, kStdFalse = 2, kStdInt32 = 3, kStdInt64 = 4, kStdLargeInt = 5, kStdFloat64 = 6,
    kStdString = 7, kStdUint8List = 8, kStdInt32List = 9, kStdInt64List = 10, kStdFloat64List = 11,
    kStdList = 12, kStdMap = 13, kStdFloat32List = 14,
};
static id RV(Reader *r);
static id RTyped(Reader *r, NSString *name, NSUInteger width, NSUInteger align, int kind) {
    NSUInteger count = RSize(r);
    Align(r, align);
    if (r->bad || count > (r->n - r->i) / width) { r->bad = YES; return nil; }
    const uint8_t *q = RBytes(r, count * width);
    if (!q) return nil;
    NSMutableArray *vals = [NSMutableArray new];
    for (NSUInteger k = 0; k < count && k < kItemCap; k++) {
        const uint8_t *e = q + k * width;
        if (kind == 0) { int32_t x; memcpy(&x, e, 4); [vals addObject:@(x)]; }
        else if (kind == 1) { int64_t x; memcpy(&x, e, 8); [vals addObject:@(x)]; }
        else if (kind == 2) { double x; memcpy(&x, e, 8); [vals addObject:@(x)]; }
        else { float x; memcpy(&x, e, 4); [vals addObject:@(x)]; }
    }
    return OwnMark(@{@"$typed": name, @"len": @(count), @"values": vals});
}

static id RV(Reader *r) {
    if (r->bad) return nil;
    if (++r->depth > 48) { r->bad = YES; return nil; }
    id out = nil;
    uint8_t t = RB(r);
    switch (t) {
        case kStdNull: out = NSNull.null; break;
        case kStdTrue: out = @YES; break;
        case kStdFalse: out = @NO; break;
        case kStdInt32: { const uint8_t *q = RBytes(r, 4); if (q) { int32_t x; memcpy(&x, q, 4); out = @(x); } break; }
        case kStdInt64: { const uint8_t *q = RBytes(r, 8); if (q) { int64_t x; memcpy(&x, q, 8); out = @(x); } break; }
        case kStdLargeInt: // the digits as size-prefixed UTF-8; kept as a string
        case kStdString: {
            NSUInteger len = RSize(r); const uint8_t *q = RBytes(r, len);
            if (q) { out = [[NSString alloc] initWithBytes:q length:len encoding:NSUTF8StringEncoding]; if (!out) r->bad = YES; }
            break;
        }
        case kStdFloat64: { Align(r, 8); const uint8_t *q = r->bad ? NULL : RBytes(r, 8); if (q) { double x; memcpy(&x, q, 8); out = @(x); } break; }
        case kStdUint8List: { NSUInteger len = RSize(r); const uint8_t *q = RBytes(r, len); if (q) out = [NSData dataWithBytes:q length:len]; break; }
        case kStdInt32List: out = RTyped(r, @"int32", 4, 4, 0); break;
        case kStdInt64List: out = RTyped(r, @"int64", 8, 8, 1); break;
        case kStdFloat64List: out = RTyped(r, @"float64", 8, 8, 2); break;
        case kStdFloat32List: out = RTyped(r, @"float32", 4, 4, 3); break;
        case kStdList: {
            NSUInteger count = RSize(r);
            if (r->bad || count > r->n - r->i) { r->bad = YES; break; }
            NSMutableArray *a = [NSMutableArray new];
            for (NSUInteger k = 0; k < count && !r->bad; k++) { id e = RV(r); if (r->bad) break; [a addObject:e ?: NSNull.null]; }
            if (!r->bad) out = a;
            break;
        }
        case kStdMap: {
            NSUInteger count = RSize(r);
            if (r->bad || count > (r->n - r->i) / 2) { r->bad = YES; break; }
            NSMutableDictionary *m = [NSMutableDictionary new];
            for (NSUInteger k = 0; k < count && !r->bad; k++) {
                id key = RV(r), val = RV(r);
                if (r->bad) break;
                NSString *ks = [key isKindOfClass:NSString.class] ? key : [NSString stringWithFormat:@"%@", key];
                m[ks] = val ?: NSNull.null;
            }
            if (!r->bad) out = m;
            break;
        }
        default: r->bad = YES; break; // custom (pigeon) types start at 128
    }
    r->depth--;
    if (!out) r->bad = YES;
    return out;
}

id TIOWireLogDecodeStandard(NSData *data, BOOL *ok) {
    Reader r = {data.bytes, data.length, 0, NO, 0};
    id v = data.length ? RV(&r) : nil;
    BOOL good = v && !r.bad && r.i == r.n;
    if (ok) *ok = good;
    return good ? v : nil;
}

static NSDictionary *TryMethodCall(NSData *d) {
    if (d.length < 3 || ((const uint8_t *)d.bytes)[0] != kStdString) return nil;
    Reader r = {d.bytes, d.length, 0, NO, 0};
    id method = RV(&r);
    if (r.bad || ![method isKindOfClass:NSString.class]) return nil;
    id args = RV(&r);
    if (r.bad || r.i != r.n) return nil;
    return @{@"codec": @"methodCall", @"method": method, @"arguments": args};
}
static NSDictionary *TryEnvelope(NSData *d) {
    if (d.length < 2) return nil;
    uint8_t first = ((const uint8_t *)d.bytes)[0];
    Reader r = {d.bytes, d.length, 1, NO, 0};
    if (first == 0) {
        id v = RV(&r);
        if (r.bad || r.i != r.n) return nil;
        return @{@"codec": @"envelope", @"value": v};
    }
    if (first == 1) {
        id code = RV(&r), msg = RV(&r), det = RV(&r);
        if (r.bad || r.i != r.n || ![code isKindOfClass:NSString.class]) return nil;
        return @{@"codec": @"errorEnvelope", @"code": code, @"message": msg, @"details": det};
    }
    return nil;
}
static NSDictionary *TryMessage(NSData *d) {
    BOOL ok = NO; id v = TIOWireLogDecodeStandard(d, &ok);
    return ok ? @{@"codec": @"message", @"value": v} : nil;
}

// link: an event of the rayneonet channel, or a sendMessage call (or its reply) that the bridge hook did not record itself.
// For a reply, asked says whose message its call was, and question is the number of that call. Firmware is taken out first; the text rules
// then work on what is left.
static NSDictionary *DecodeMessage(NSData *data, BOOL preferEnvelope, BOOL link, BOOL text, WLUpdate asked, id question) {
    if (!data.length) return @{@"codec": @"empty", @"len": @0};
    NSDictionary *hit = nil;
    if (preferEnvelope) hit = TryEnvelope(data) ?: TryMethodCall(data) ?: TryMessage(data);
    else hit = TryMethodCall(data) ?: TryEnvelope(data) ?: TryMessage(data);
    // Not the standard codec, so nobody knows what is in it: the pigeon messages have types of their own, and the first 32 bytes of a location
    // are the position. Its length alone, whatever the channel.
    if (!hit) return @{@"codec": @"raw", @"data": HiddenLockRecord(data) ?: HiddenBytes(data.length), @"len": @(data.length)};
    hit = WithoutFirmware(hit, nil, asked, 0);
    NSMutableDictionary *out = [(text ? TextSafe(hit, nil, WLShowAll, 0) : JV(hit, 0)) mutableCopy];
    if (text && hit[@"arguments"]) out[@"arguments"] = TextSafe(hit[@"arguments"], nil, WLShowAll, 1);   // the codec's own name, not a command's parameters
    NSString *body = [hit[@"codec"] isEqual:@"envelope"] ? @"value" : [hit[@"codec"] isEqual:@"methodCall"] ? @"arguments" : nil;
    // The number of the call only hides more here: a reply on this path that names none doesn't count as device traffic.
    if (link && [hit[body ?: @""] isKindOfClass:NSDictionary.class] && !IsOwnMark(hit[body])) out[body] = LinkValue(hit[body], IsDeviceBusiness(question) && !MessageBusiness(hit[body]) ? nil : question);
    else if (link && body) out[body] = TextSafe(hit[body], nil, WLShowAll, 1);   // a list or a bare text is no form the link is known to use
    else if (link && [hit[@"codec"] isEqual:@"errorEnvelope"]) { out[@"code"] = TextSafe(hit[@"code"], @"code", WLShowCodes, 1); out[@"details"] = TextSafe(hit[@"details"], nil, WLShowCodes, 1); }
    else if (link) out = [@{@"codec": hit[@"codec"], @"data": HiddenLockRecord(data) ?: HiddenBytes(data.length)} mutableCopy];   // no known form at all
    out[@"len"] = @(data.length);
    return out;
}
NSDictionary *TIOWireLogDecodeMessage(NSData *data, BOOL preferEnvelope) { return DecodeMessage(data, preferEnvelope, NO, NO, WLUpdateUnknown, nil); }

// ============================================================ channel policy
TIOWireLogChannelClass TIOWireLogClassifyChannel(NSString *channel) {
    if (![channel isKindOfClass:NSString.class] || !channel.length) return TIOWireLogChannelIgnored;
    NSString *l = channel.lowercaseString;
    BOOL ours = NO;
    for (NSString *t in @[@"rayneo", @"venus", @"voice_assistant", @"ask_ai", @"always_on"]) if ([l containsString:t]) { ours = YES; break; }
    if (!ours) return TIOWireLogChannelIgnored;
    // app_identity: the rayneo_app_identity/key channel of RayNeo AI 1.0.37 (a Keychain key per alias that signs a challenge).
    // health: its rayneo_native_plugin/health_dashboard and health_dashboard_events channels carry what the Health app knows of the user.
    // platform_integrity: its rayneo_platform_integrity/evidence channel (1.0.37), a proof of the phone and the app made for its registration.
    for (NSString *t in @[@"http", @"login", @"account", @"oauth", @"passport", @"auth", @"cloud", @"userinfo", @"push", @"analytics", @"arms_rum", @"app_identity", @"platform_integrity", @"health"])
        if ([l containsString:t]) return TIOWireLogChannelOpaque;
    return TIOWireLogChannelFull;
}

// Methods that carry credentials or account state are logged by name and size only, whatever the channel.
// appidentity: RayNeo AI 1.0.37's rayneonet_registerAppIdentity {appCertWire, keyAlias} and rayneonet_clearAppIdentity.
BOOL TIOWireLogMethodIsSizeOnly(NSString *method) {
    if (![method isKindOfClass:NSString.class]) return NO;
    NSString *l = method.lowercaseString;
    for (NSString *t in @[@"token", @"login", @"auth", @"password", @"credential", @"secret", @"appidentity"]) if ([l containsString:t]) return YES;
    return NO;
}

// The certificate calls: rayneonet_registerAppIdentity hands RayNeo AI 1.0.37's app certificate to its connection library,
// rayneonet_clearAppIdentity takes it back. Their result is written as one word, "answered" or "error", on every path: no
// size, no error code, no text. No record of the call at all means that the app had no certificate to hand over.
static BOOL IsCertificateCall(NSString *method) { return [method isKindOfClass:NSString.class] && [method.lowercaseString containsString:@"appidentity"]; }
// The reply as the bridge gives it. An error is Flutter's error object, its "not implemented" object, or a map that says
// success or ok is false. Objects that are not plain are judged by class name only.
static BOOL WLPlain(id o);
static NSString *CertificateAnswer(id value) {
    const char *name = value ? class_getName(object_getClass(value)) : "";
    if (!strcmp(name, "FlutterError") || !strcmp(name, "NSObject")) return @"error";
    if (WLPlain(value) && [value isKindOfClass:NSDictionary.class])
        for (NSString *k in @[@"success", @"ok"]) {
            id v = ((NSDictionary *)value)[k];
            if (WLPlain(v) && [v isKindOfClass:NSNumber.class] && ![v boolValue]) return @"error";
        }
    return @"answered";
}
// The same from the encoded reply: an empty one means that nobody handles the call, and one that cannot be read is an error.
static NSString *CertificateAnswerFromReply(NSData *reply) {
    NSDictionary *d = TryEnvelope(reply);
    return [d[@"codec"] isEqual:@"envelope"] ? CertificateAnswer(d[@"value"]) : @"error";
}

// ============================================================ writer (all state below lives on Q())
static int wFd = -1;
static unsigned long long wSize, wRotate = 20ull << 20, wCap = 200ull << 20;
static NSUInteger wRecordsInFile;
static NSMutableData *wBuf;
static dispatch_source_t wTimer;
static NSString *wPath;
static NSURL *wDir;
static NSDateFormatter *wISO, *wName;

NSURL *TIOWireLogDirectory(void) {
    [Lock() lock]; NSURL *o = gDirOverride; [Lock() unlock];
    if (o) return o;
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory();
    return [NSURL fileURLWithPath:[docs stringByAppendingPathComponent:@"turbo-wirelog"] isDirectory:YES];
}

static NSDateFormatter *Formatter(NSString *format) {
    NSDateFormatter *f = [NSDateFormatter new];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    f.dateFormat = format;
    return f;
}
static NSString *ISOString(NSTimeInterval t) {
    if (!wISO) wISO = Formatter(@"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'");
    return [wISO stringFromDate:[NSDate dateWithTimeIntervalSince1970:t]];
}

static void Fail(NSString *reason);
// A write that fails (the phone's storage is full) ends the recording with the reason: what is in the buffer is lost, and the
// recorder must not go on as if it had been written.
static void FlushBuffer(void) {
    if (wFd < 0 || !wBuf.length) return;
    const uint8_t *p = wBuf.bytes; NSUInteger left = wBuf.length;
    while (left) {
        ssize_t w = write(wFd, p, left);
        if (w < 0) { if (errno == EINTR) continue; break; }
        p += w; left -= (NSUInteger)w;
    }
    wSize += wBuf.length - left;
    [wBuf setLength:0];
    if (left) Fail(@"cannot write the log file");
}

static void EnforceCap(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:wDir.path error:nil] ?: @[];
    NSMutableArray<NSString *> *old = [NSMutableArray new];
    for (NSString *n in names) if ([n hasPrefix:@"wirelog-"] && [n hasSuffix:@".jsonl"] && ![wPath.lastPathComponent isEqualToString:n]) [old addObject:n];
    [old sortUsingSelector:@selector(compare:)];
    unsigned long long total = 0; NSMutableDictionary<NSString *, NSNumber *> *sizes = [NSMutableDictionary new];
    for (NSString *n in old) { struct stat st; unsigned long long s = stat([wDir.path stringByAppendingPathComponent:n].fileSystemRepresentation, &st) == 0 ? (unsigned long long)st.st_size : 0; sizes[n] = @(s); total += s; }
    // Leave room for the file being written so the whole directory stays at or under the cap.
    unsigned long long limit = wCap > wRotate ? wCap - wRotate : 0;
    for (NSString *n in old) {
        if (total <= limit) break;
        if (unlink([wDir.path stringByAppendingPathComponent:n].fileSystemRepresentation) == 0) total -= sizes[n].unsignedLongLongValue;
    }
}

static void CloseFile(NSDictionary *footer) {
    if (wFd < 0) return;
    if (footer) {
        NSData *j = [NSJSONSerialization dataWithJSONObject:footer options:NSJSONWritingSortedKeys error:nil];
        if (j) { [wBuf appendData:j]; [wBuf appendBytes:"\n" length:1]; }
    }
    FlushBuffer();
    close(wFd); wFd = -1; wSize = 0; wRecordsInFile = 0;
    [Lock() lock]; gCurrentFile = nil; [Lock() unlock];
}

static NSDictionary *HeaderRecord(void) {
    return @{@"type": @"header", @"schema": @1, @"tool": @"wirelog", @"started": ISOString(NSDate.date.timeIntervalSince1970),
             @"mono": @(NSProcessInfo.processInfo.systemUptime),
             @"note": @"records are written by one queue; sort by seq. mono is systemUptime seconds. Redacted values and all texts of the assistant, captions, notifications and the like read <redacted len=N>."};
}

// File names carry a UTC millisecond stamp that only ever increases within the process and never falls behind the
// newest file already on disk. Name order is therefore creation order, which is what the cap deletes by, and a name
// freed by the cap can never be handed to a newer file.
static int64_t wLastNameMs;
static BOOL OpenFile(void) {
    if (!wDir) wDir = TIOWireLogDirectory();
    if (!wBuf) wBuf = [NSMutableData new];
    [NSFileManager.defaultManager createDirectoryAtURL:wDir withIntermediateDirectories:YES attributes:nil error:nil];
    // Kept out of iCloud and computer backups; the in-app export shares the files directly.
    [wDir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    if (!wName) wName = Formatter(@"yyyyMMdd'T'HHmmss.SSS'Z'");
    for (NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:wDir.path error:nil] ?: @[]) {
        if (![n hasPrefix:@"wirelog-"] || ![n hasSuffix:@".jsonl"]) continue;
        NSDate *d = [wName dateFromString:[n substringWithRange:NSMakeRange(8, n.length - 8 - 6)]];
        if (d) wLastNameMs = MAX(wLastNameMs, (int64_t)llround(d.timeIntervalSince1970 * 1000));
    }
    NSString *path = nil;
    for (int tries = 0; tries < 1000; tries++) {
        wLastNameMs = MAX((int64_t)llround(NSDate.date.timeIntervalSince1970 * 1000), wLastNameMs + 1);
        path = [wDir.path stringByAppendingPathComponent:[NSString stringWithFormat:@"wirelog-%@.jsonl", [wName stringFromDate:[NSDate dateWithTimeIntervalSince1970:(wLastNameMs + 0.5) / 1000.0]]]];
        wFd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL, 0600);
        if (wFd >= 0 || errno != EEXIST) break;
    }
    if (wFd < 0) return NO;
    wPath = path; wSize = 0; wRecordsInFile = 0; [wBuf setLength:0];
    [Lock() lock]; gCurrentFile = path.lastPathComponent; [Lock() unlock];
    NSData *h = [NSJSONSerialization dataWithJSONObject:HeaderRecord() options:NSJSONWritingSortedKeys error:nil];
    [wBuf appendData:h]; [wBuf appendBytes:"\n" length:1];
    EnforceCap();
    return YES;
}

static void StartTimer(void) {
    if (wTimer) return;
    wTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, Q());
    dispatch_source_set_timer(wTimer, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), 2 * NSEC_PER_SEC, 100 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(wTimer, ^{ @try { FlushBuffer(); } @catch (__unused id e) {} });
    dispatch_resume(wTimer);
}
static void StopTimer(void) { if (wTimer) { dispatch_source_cancel(wTimer); wTimer = nil; } }

static void AppendLine(NSData *line) {
    if (wFd < 0 && !OpenFile()) @throw [NSException exceptionWithName:@"WireLogOpen" reason:@"cannot open the log file" userInfo:nil];
    StartTimer();
    if (wRecordsInFile > 0 && wSize + wBuf.length + line.length + 1 > wRotate) {
        CloseFile(nil);
        if (!OpenFile()) @throw [NSException exceptionWithName:@"WireLogOpen" reason:@"cannot rotate the log file" userInfo:nil];
    }
    [wBuf appendData:line]; [wBuf appendBytes:"\n" length:1];
    wRecordsInFile++;
    if (wBuf.length >= kFlushBytes) FlushBuffer();
}

static NSDictionary *FooterRecord(void) {
    [Lock() lock]; NSString *why = gDisabledReason; NSArray *wrapped = gWrapped.allObjects; [Lock() unlock];
    return @{@"type": @"footer", @"records": @(atomic_load(&gRecords)), @"dropped": @(atomic_load(&gDropped)),
             @"wrappedChannels": [wrapped sortedArrayUsingSelector:@selector(compare:)] ?: @[], @"disabledReason": why ?: NSNull.null,
             @"wall": ISOString(NSDate.date.timeIntervalSince1970)};
}

// ============================================================ records
// Runs on Q(). The recorder must never take the host app down, so nothing here may throw.
static void CloseSession(void) { @try { StopTimer(); CloseFile(FooterRecord()); } @catch (__unused id e) { if (wFd >= 0) { close(wFd); wFd = -1; } } }
static void Fail(NSString *reason) {
    atomic_store(&gFailed, YES);
    atomic_store(&gActive, NO);
    [Lock() lock]; if (!gDisabledReason) gDisabledReason = reason ?: @"error"; [Lock() unlock];
    dispatch_async(Q(), ^{ CloseSession(); });
}

static NSString *ThreadTag(void) {
    if (NSThread.isMainThread) return @"main";
    NSString *name = NSThread.currentThread.name;
    return [NSString stringWithFormat:@"bg-%x%@%@", pthread_mach_thread_np(pthread_self()), name.length ? @":" : @"", name ?: @""];
}

static NSMutableDictionary *NewRecordSeq(NSString *dir, NSString *channel, NSNumber *reserved) {
    if (atomic_exchange(&gFault, NO)) @throw [NSException exceptionWithName:@"WireLogFault" reason:@"injected" userInfo:nil];
    return [@{@"seq": reserved ?: @(atomic_fetch_add(&gSeq, 1) + 1), @"mono": @(NSProcessInfo.processInfo.systemUptime),
              @"wallEpoch": @(NSDate.date.timeIntervalSince1970), @"dir": dir, @"channel": channel ?: @"?", @"thread": ThreadTag()} mutableCopy];
}

static NSMutableDictionary *NewRecord(NSString *dir, NSString *channel) { return NewRecordSeq(dir, channel, nil); }

// A file event of the flash copy (FlashDump.h) or of a screenshot (GlassesShot.h): its transfer id starts with "tiodump1" in hex, with or without the UUID's
// dashes. Its progress events carry the bytes themselves, possibly personal. Read from the raw message, so a shape
// the decoder does not know is covered too.
static BOOL IsFlashCopyFile(NSData *raw) {
    NSRange all = NSMakeRange(0, raw.length);
    if ([raw rangeOfData:[@"fileShare" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:all].location == NSNotFound) return NO;
    for (NSString *id_ in @[@"74696f64756d7031", @"74696F64756D7031", @"74696f64-756d-7031", @"74696F64-756D-7031"])
        if ([raw rangeOfData:[id_ dataUsingEncoding:NSUTF8StringEncoding] options:0 range:all].location != NSNotFound) return YES;
    return NO;
}

static NSString *PeekMethod(NSData *d);
// rec may carry _raw (NSData) and _env (NSNumber): decoded on the writer queue, not on the caller. _method and _business are the method and
// the glasses business that a reply belongs to: they decide whether the reply is text traffic and are not written.
static void WLEnqueue(NSMutableDictionary *rec) {
    if (!atomic_load(&gActive)) return;
    NSData *raw = rec[@"_raw"];
    // Raw bytes and the structural snapshots both end up as hex or JSON, so the backlog estimate counts them tripled.
    NSUInteger estimate = 512 + (raw.length + [rec[@"_est"] unsignedIntegerValue]) * 3;
    if (atomic_load(&gPending) + estimate > kMaxPending) { atomic_fetch_add(&gDropped, 1); return; }
    atomic_fetch_add(&gPending, estimate);
    dispatch_async(Q(), ^{
        @try {
            if (!atomic_load(&gFailed) && !([rec[@"_proto"] boolValue] && IsFlashCopyFile(rec[@"_raw"]))) { // a normal Stop still drains what was queued before it; the flash copy's and the screenshot's files leave no record
                NSMutableDictionary *r = rec;
                NSData *bytes = r[@"_raw"];
                BOOL protocolCall = TIOWireLogIsProtocolCall(r[@"channel"], r[@"method"]);
                NSString *method = r[@"method"] ?: r[@"_method"] ?: PeekMethod(bytes);
                BOOL sendsFrame = TIOWireLogIsProtocolCall(r[@"channel"], method), text = !sendsFrame && TIOWireLogIsText(r[@"channel"], method);
                BOOL link = !text && (sendsFrame || [r[@"_proto"] boolValue]);
                // A reply has no business id of its own: it is judged by that of its call (_update).
                WLUpdate call = r[@"_update"] ? [r[@"_update"] integerValue] : UpdateInside(r[@"_jv_arguments"], 0); [r removeObjectForKey:@"_update"];
                for (NSString *k in @[@"_jv_arguments", @"_jv_value", @"_jv_fields"]) {
                    if (!r[k]) continue;
                    @try { r[k] = WithoutFirmware(r[k], nil, [k isEqualToString:@"_jv_value"] ? call : WLUpdateUnknown, 0); } @catch (__unused id e) { r[k] = @{@"$unencodable": @YES}; }
                }
                id business = r[@"_business"];
                // Snapshots taken on the calling thread (_jv_x) are encoded and redacted here, off that thread.
                for (NSString *k in [r.allKeys copy]) {
                    if (![k hasPrefix:@"_jv_"]) continue;
                    id field = nil;
                    @try { field = protocolCall ? LinkValue(r[k], business) : text ? TextSafe(r[k], nil, WLShowAll, 0) : JV(r[k], 0); } @catch (__unused id e) { field = @{@"$unencodable": @YES}; }
                    r[[k substringFromIndex:4]] = field;
                    [r removeObjectForKey:k];
                }
                [r removeObjectsForKeys:@[@"_est", @"_method", @"_business"]];
                if (bytes) {
                    // Unknown shapes (newer plugin builders, custom codec types) end up as their length, never as a lost session.
                    NSDictionary *d = nil;
                    NSData *question = r[@"_call"]; [r removeObjectForKey:@"_call"];
                    @try { id asked = question ? TryMethodCall(question)[@"arguments"] : nil; d = DecodeMessage(bytes, [r[@"_env"] boolValue], link, text, asked ? UpdateInside(asked, 0) : WLUpdateUnknown, sendsFrame ? MessageBusiness(asked) : nil); } @catch (__unused id e) { d = nil; }
                    if (![d isKindOfClass:NSDictionary.class]) d = @{@"codec": @"raw", @"data": HiddenBytes(bytes.length), @"len": @(bytes.length)};
                    [r removeObjectForKey:@"_raw"]; [r removeObjectForKey:@"_env"]; [r removeObjectForKey:@"_proto"];
                    BOOL sizeOnly = [d[@"codec"] isEqual:@"methodCall"] && TIOWireLogMethodIsSizeOnly(PeekMethod(bytes)); // the name as it came, not as it is written
                    for (NSString *k in d) {
                        if (sizeOnly && ([k isEqualToString:@"arguments"] || [k isEqualToString:@"value"])) continue;
                        if (!r[k]) r[k] = d[k]; else if (![k isEqualToString:@"len"]) r[[@"decoded_" stringByAppendingString:k]] = d[k];
                    }
                    if (sizeOnly) r[@"opaque"] = @YES;
                    id v = d[@"value"];
                    if ([v isKindOfClass:NSDictionary.class] && [v[@"eventType"] isKindOfClass:NSString.class] && !r[@"eventType"]) r[@"eventType"] = v[@"eventType"];
                }
                r[@"wall"] = ISOString([r[@"wallEpoch"] doubleValue]);
                [r removeObjectForKey:@"wallEpoch"];
                NSData *line = [NSJSONSerialization isValidJSONObject:r] ? [NSJSONSerialization dataWithJSONObject:r options:NSJSONWritingSortedKeys error:nil] : nil;
                if (!line) line = [NSJSONSerialization dataWithJSONObject:@{@"seq": r[@"seq"] ?: @0, @"dir": r[@"dir"] ?: @"?", @"error": @"unencodable record"} options:0 error:nil];
                AppendLine(line);
                atomic_fetch_add(&gRecords, 1); atomic_fetch_add(&gBytes, line.length + 1);
            }
        } @catch (NSException *e) {
            Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]);
        }
        atomic_fetch_sub(&gPending, estimate);
    });
}

// ============================================================ session control
BOOL TIOWireLogActive(void) { return atomic_load(&gActive); }

BOOL TIOWireLogStart(void) {
    if (atomic_load(&gActive)) return YES;
    [Lock() lock]; gDisabledReason = nil; [Lock() unlock];
    atomic_store(&gSeq, 0); atomic_store(&gRecords, 0); atomic_store(&gDropped, 0); atomic_store(&gBytes, 0); atomic_store(&gFailed, NO);
    atomic_store(&gActive, YES); // the file opens lazily on the writer queue; the caller never waits on I/O
    return YES;
}

void TIOWireLogStop(void) {
    if (!atomic_exchange(&gActive, NO)) return;
    dispatch_async(Q(), ^{ CloseSession(); });
}

void TIOWireLogFlush(void (^done)(void)) {
    dispatch_async(Q(), ^{ @try { FlushBuffer(); } @catch (__unused id e) {} if (done) dispatch_async(dispatch_get_main_queue(), done); });
}

NSArray<NSURL *> *TIOWireLogFiles(void) {
    NSURL *dir = TIOWireLogDirectory();
    NSMutableArray<NSURL *> *out = [NSMutableArray new];
    for (NSString *n in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil] sortedArrayUsingSelector:@selector(compare:)])
        if ([n hasPrefix:@"wirelog-"] && [n hasSuffix:@".jsonl"]) [out addObject:[dir URLByAppendingPathComponent:n]];
    return out;
}

NSDictionary *TIOWireLogLiveStatus(void) {
    [Lock() lock];
    NSDictionary *s = @{@"active": @(atomic_load(&gActive)), @"records": @(atomic_load(&gRecords)), @"dropped": @(atomic_load(&gDropped)),
                        @"bytes": @(atomic_load(&gBytes)), @"file": gCurrentFile ?: @"", @"disabledReason": gDisabledReason ?: @"",
                        @"incomplete": @(TIOWireLogRecordingIncomplete()), @"hookParts": @(TIOWireLogHookParts()),
                        @"wrappedChannels": [gWrapped.allObjects sortedArrayUsingSelector:@selector(compare:)] ?: @[]};
    [Lock() unlock];
    return s;
}

NSDictionary *TIOWireLogStatus(void) {
    unsigned long long total = 0;
    NSArray<NSURL *> *files = TIOWireLogFiles();
    for (NSURL *u in files) { struct stat st; if (stat(u.fileSystemRepresentation, &st) == 0) total += (unsigned long long)st.st_size; }
    NSMutableDictionary *s = [TIOWireLogLiveStatus() mutableCopy];
    s[@"files"] = @(files.count); s[@"totalBytes"] = @(total);
    return s;
}

BOOL TIOWireLogAutoStartEnabled(void) { return [NSUserDefaults.standardUserDefaults boolForKey:kAutoStartKey]; }
void TIOWireLogSetAutoStart(BOOL on) { [NSUserDefaults.standardUserDefaults setBool:on forKey:kAutoStartKey]; }
void TIOWireLogMaybeAutoStart(void) { if (TIOWireLogAutoStartEnabled()) TIOWireLogStart(); }

static void ObserveBackground(void) {
    static dispatch_once_t o;
    dispatch_once(&o, ^{
        // Plain notification names: no UIKit import, so the host tests link against Foundation only.
        [NSNotificationCenter.defaultCenter addObserverForName:@"UIApplicationDidEnterBackgroundNotification" object:nil queue:nil usingBlock:^(__unused NSNotification *n) {
            dispatch_async(Q(), ^{ @try { FlushBuffer(); } @catch (__unused id e) {} });
        }];
    });
}

// ============================================================ hook entry points
@interface TIOWireLogContext : NSObject
@property (nonatomic) BOOL claimed;
@property (nonatomic, copy) NSString *channel;
@end
@implementation TIOWireLogContext
@end
static __thread __unsafe_unretained TIOWireLogContext *tlsContext;

static void NoteWrapped(NSString *channel) {
    [Lock() lock]; if (!gWrapped) gWrapped = [NSMutableSet new]; [gWrapped addObject:channel]; [Lock() unlock];
}

NSString *TIOWireLogClaimBridgeCall(void) {
    TIOWireLogContext *ctx = tlsContext;
    if (!ctx && !atomic_load(&gActive)) return nil; // idle cost: two loads
    [Lock() lock];
    NSString *ch = ctx.channel;
    if (ch) gBridgeChannel = ch; else ch = gBridgeChannel ?: @"com.rayneo/sdk";
    [Lock() unlock];
    if (ctx) ctx.claimed = YES;
    return ch;
}

// Plain: an object of Foundation's or CoreFoundation's own classes (what the Flutter codec builds), or of
// Flutter's typed-data and error classes themselves (matched by exact class name, so never a subclass).
// Decided from the runtime class alone, without sending the object a message, so an object that answers
// differently per read (a subclass or a proxy) is never read by the recorder, and the guard after it sees
// exactly what it would have seen without the recorder.
static BOOL WLPlain(id o) {
    if (!o) return NO;
    Class c = object_getClass(o);
    const char *image = c ? class_getImageName(c) : NULL;
    if (image && !strncmp(image, "/System/Library/Frameworks/", 27) && (strstr(image, "/CoreFoundation.framework/") || strstr(image, "/Foundation.framework/"))) return YES;
    const char *name = c ? class_getName(c) : "";
    return !strcmp(name, "FlutterStandardTypedData") || !strcmp(name, "FlutterError");
}
// The call itself: a plain dictionary or Flutter's own FlutterMethodCall class (not a subclass).
static BOOL WLCallReadable(id call) { return call && (WLPlain(call) || !strcmp(class_getName(object_getClass(call)), "FlutterMethodCall")); }
static id WLCallField(id call, NSString *key) { return WLCallReadable(call) ? KVC(call, key) : nil; }
static NSDictionary *WLClassOnly(id o) { return OwnMark(@{@"$class": @(class_getName(object_getClass(o))), @"$unread": @YES}); }

// A structural copy taken on the calling thread: containers are rebuilt, immutable strings and data are shared,
// nothing is encoded, redacted or described here. `bytes` accumulates a size estimate for the backlog bound.
// Objects that are not plain are recorded by class name only and never messaged.
static id Snap(id v, NSUInteger *bytes, int depth) {
    *bytes += 16;
    if (!v) return nil;
    if (!WLPlain(v)) return WLClassOnly(v);
    if (depth > kDepthCap) return @"<depth limit>";
    // Shared leaves: immutable value objects only.
    if ([v isKindOfClass:NSNumber.class] || v == NSNull.null || [v isKindOfClass:NSDate.class]) return v;
    if ([v isKindOfClass:NSString.class]) { *bytes += [(NSString *)v length]; return [[NSString alloc] initWithString:v]; }
    if ([v isKindOfClass:NSData.class]) { *bytes += [(NSData *)v length]; return [[NSData alloc] initWithData:v]; }
    if ([v isKindOfClass:NSDictionary.class]) {
        // One internal enumeration: no keyed lookups, and a key is checked before anything is sent to it.
        NSMutableDictionary *m = [NSMutableDictionary dictionaryWithCapacity:MIN([(NSDictionary *)v count], kItemCap)];
        __block NSUInteger n = 0;
        [(NSDictionary *)v enumerateKeysAndObjectsUsingBlock:^(id k, id val, BOOL *stop) {
            if (++n > kItemCap) { *stop = YES; return; }
            id key;
            if (WLPlain(k) && [k isKindOfClass:NSString.class]) key = [[NSString alloc] initWithString:k];
            else if (WLPlain(k) && [k isKindOfClass:NSNumber.class]) key = [NSString stringWithFormat:@"%@", k];
            else key = [NSString stringWithFormat:@"$key:%s#%lu", class_getName(object_getClass(k)), (unsigned long)n];
            if (m[key]) key = [NSString stringWithFormat:@"%@#%lu", key, (unsigned long)n];
            m[key] = Snap(val, bytes, depth + 1) ?: NSNull.null;
        }];
        return m;
    }
    if ([v isKindOfClass:NSArray.class] || [v isKindOfClass:NSSet.class] || [v isKindOfClass:NSOrderedSet.class]) {
        // Sets and ordered sets become arrays, element by element; each element is checked by Snap itself.
        NSMutableArray *a = [NSMutableArray new];
        for (id e in (id<NSFastEnumeration>)v) { if (a.count >= kItemCap) break; [a addObject:Snap(e, bytes, depth + 1) ?: NSNull.null]; }
        return a;
    }
    const char *name = class_getName(object_getClass(v));
    if (!strcmp(name, "FlutterStandardTypedData")) {
        id data = KVC(v, @"data"), type = KVC(v, @"type");
        if (![data isKindOfClass:NSData.class] || !WLPlain(data)) return WLClassOnly(v);
        TIOWireSnapTyped *t = [TIOWireSnapTyped new];
        t.data = [[NSData alloc] initWithData:data]; t.type = WLPlain(type) && [type isKindOfClass:NSNumber.class] ? [type unsignedIntegerValue] : NSNotFound;
        *bytes += t.data.length;
        return t;
    }
    if (!strcmp(name, "FlutterError")) {
        TIOWireSnapError *e = [TIOWireSnapError new];
        e.code = Snap(KVC(v, @"code"), bytes, depth + 1); e.message = Snap(KVC(v, @"message"), bytes, depth + 1); e.details = Snap(KVC(v, @"details"), bytes, depth + 1);
        return e;
    }
    return WLClassOnly(v); // any other plain class (NSURL, NSValue, ...) is named, not read
}

static const void *kBridgeLink = &kBridgeLink;

id TIOWireLogWrapBridgeResult(NSString *channel, id call, id result) {
    if (!atomic_load(&gActive)) return result;
    @try {
        NSString *origin = TIOChannelCallOrigin(result); // the original block: the wrapper below lives in the addon
        id method = WLCallField(call, @"method");
        NSString *methodName = WLPlain(method) && [method isKindOfClass:NSString.class] ? [method copy] : @"?";
        BOOL sizeOnly = TIOWireLogMethodIsSizeOnly(methodName), certificate = IsCertificateCall(methodName);
        NSMutableDictionary *rec = NewRecord(@"d2n.call", channel);
        NSNumber *callSeq = rec[@"seq"];
        rec[@"method"] = methodName; rec[@"origin"] = origin;
        NSUInteger bytes = 0;
        WLUpdate update = WLUpdateUnknown; // its reply is checked for firmware bytes too
        if (sizeOnly) rec[@"opaque"] = @YES;
        else {
            id arguments = Snap(WLCallField(call, @"arguments"), &bytes, 0);
            update = UpdateInside(arguments, 0);
            rec[@"_jv_arguments"] = arguments; rec[@"_est"] = @(bytes);
        }
        id business = MessageBusiness(rec[@"_jv_arguments"]);
        WLEnqueue(rec);
        if (!result) return nil; // no reply block: the call stands alone, and stays a call without one
        NSTimeInterval t0 = NSProcessInfo.processInfo.systemUptime;
        void (^original)(id) = result;
        __block atomic_flag recorded = ATOMIC_FLAG_INIT;
        id wrapper = [^(id value) {
            original(value); // first and unchanged: the observer only looks afterwards
            if (!atomic_load(&gActive) || atomic_flag_test_and_set(&recorded)) return;
            @try {
                NSMutableDictionary *r = NewRecord(@"d2n.result", channel);
                r[@"callSeq"] = callSeq; r[@"method"] = methodName; r[@"origin"] = origin;
                r[@"latencyMs"] = @(round((NSProcessInfo.processInfo.systemUptime - t0) * 10000.0) / 10.0);
                if (sizeOnly) r[@"opaque"] = @YES;
                if (certificate) r[@"answer"] = CertificateAnswer(value);
                r[@"_update"] = @(update);
                if (!sizeOnly) { NSUInteger vb = 0; r[@"_jv_value"] = Snap(value, &vb, 0); r[@"_est"] = @(vb); r[@"_business"] = business; }
                WLEnqueue(r);
            } @catch (NSException *e) { Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]); }
        } copy];
        // Lets TIOWireLogBridgeForwarded link a forwarded call to this record.
        objc_setAssociatedObject(wrapper, kBridgeLink, @{@"callSeq": callSeq, @"channel": channel ?: @"?", @"origin": origin}, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return wrapper;
    } @catch (NSException *e) {
        Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]);
        return result;
    }
}

void TIOWireLogBridgeForwarded(id wrappedResult, id call) {
    if (!atomic_load(&gActive) || !wrappedResult) return;
    @try {
        NSDictionary *link = objc_getAssociatedObject(wrappedResult, kBridgeLink);
        if (!link) return; // not a recorder wrapper: the original call was not recorded either
        id method = WLCallField(call, @"method");
        NSString *methodName = WLPlain(method) && [method isKindOfClass:NSString.class] ? [method copy] : @"?";
        NSMutableDictionary *r = NewRecord(@"d2n.forwarded", link[@"channel"]);
        r[@"callSeq"] = link[@"callSeq"]; r[@"method"] = methodName; r[@"origin"] = link[@"origin"];
        if (TIOWireLogMethodIsSizeOnly(methodName)) r[@"opaque"] = @YES;
        else { NSUInteger bytes = 0; r[@"_jv_arguments"] = Snap(WLCallField(call, @"arguments"), &bytes, 0); r[@"_est"] = @(bytes); }
        WLEnqueue(r);
    } @catch (NSException *e) { Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]); }
}

static BOOL PrefersEnvelope(NSString *channel) {
    NSString *l = channel.lowercaseString;
    return [l containsString:@"event"] || [l containsString:@"rayneonet"];
}

void TIOWireLogNativeToDart(NSString *channel, NSData *message) {
    if (!atomic_load(&gActive)) return;
    @try {
        TIOWireLogChannelClass c = TIOWireLogClassifyChannel(channel);
        if (c == TIOWireLogChannelIgnored) return;
        NSMutableDictionary *rec = NewRecord(@"n2d.message", channel);
        if (c == TIOWireLogChannelOpaque) { rec[@"opaque"] = @YES; rec[@"bytes"] = @(message.length); }
        else if (message.length) { rec[@"_raw"] = [message isKindOfClass:NSData.class] ? [message copy] : [NSData data]; rec[@"_env"] = @(PrefersEnvelope(channel)); rec[@"_proto"] = @(TIOWireLogIsProtocolEventChannel(channel)); }
        else rec[@"len"] = @0;
        WLEnqueue(rec);
    } @catch (NSException *e) { Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]); }
}

void TIOWireLogNativeNote(NSString *kind, NSDictionary *fields) {
    if (!atomic_load(&gActive)) return;
    @try {
        NSMutableDictionary *rec = NewRecord(@"native.note", @"native");
        rec[@"kind"] = [kind isKindOfClass:NSString.class] ? [kind copy] : @"?";
        if ([fields isKindOfClass:NSDictionary.class]) rec[@"_jv_fields"] = [fields copy];
        WLEnqueue(rec);
    } @catch (NSException *e) { Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]); }
}

// The method name of a standard-codec method call, read without decoding the arguments.
static NSString *PeekMethod(NSData *d) {
    if (![d isKindOfClass:NSData.class] || d.length < 3 || ((const uint8_t *)d.bytes)[0] != kStdString) return nil;
    Reader r = {d.bytes, d.length, 0, NO, 0};
    id m = RV(&r);
    return !r.bad && [m isKindOfClass:NSString.class] ? m : nil;
}

typedef void (^TIOWireReply)(NSData *);
typedef void (^TIOWireHandler)(NSData *, TIOWireReply);
static const void *kWrappedHandler = &kWrappedHandler;

id TIOWireLogWrapHandler(NSString *channel, id handler) {
    if (!handler || TIOWireLogClassifyChannel(channel) == TIOWireLogChannelIgnored) return handler;
    // The two- and three-argument setters can call each other; never wrap a wrapper.
    if (objc_getAssociatedObject(handler, kWrappedHandler)) return handler;
    NoteWrapped(channel);
    TIOWireHandler original = handler;
    BOOL channelOpaque = TIOWireLogClassifyChannel(channel) == TIOWireLogChannelOpaque;
    TIOWireHandler wrapper = [^(NSData *message, TIOWireReply reply) {
        if (!atomic_load(&gActive)) { original(message, reply); return; }
        NSString *peek = nil;
        BOOL sizeOnly = channelOpaque;
        @try { peek = PeekMethod(message); sizeOnly = sizeOnly || TIOWireLogMethodIsSizeOnly(peek); } @catch (__unused id e) { sizeOnly = YES; }
        BOOL certificate = IsCertificateCall(peek);
        TIOWireLogContext *ctx = [TIOWireLogContext new];
        ctx.channel = channel;
        NSNumber *callSeq = nil; NSTimeInterval t0 = NSProcessInfo.processInfo.systemUptime;
        TIOWireReply wrapped = reply;
        NSString *origin = nil;
        NSData *question = nil; // the call's own bytes: its reply is judged by them, on the writer queue
        @try {
            if (reply && !sizeOnly && [message isKindOfClass:NSData.class]) question = [message copy];
            origin = TIOChannelCallOrigin(reply);
            callSeq = @(atomic_fetch_add(&gSeq, 1) + 1); // reserved now so the result can point at its call
            if (reply) {
                __block atomic_flag recorded = ATOMIC_FLAG_INIT;
                wrapped = [^(NSData *response) {
                    reply(response); // forwarded first and unchanged
                    if (ctx.claimed || !atomic_load(&gActive) || atomic_flag_test_and_set(&recorded)) return;
                    @try {
                        NSMutableDictionary *r = NewRecord(@"d2n.result", channel);
                        r[@"callSeq"] = callSeq; r[@"origin"] = origin;
                        r[@"latencyMs"] = @(round((NSProcessInfo.processInfo.systemUptime - t0) * 10000.0) / 10.0);
                        if (certificate) { r[@"opaque"] = @YES; r[@"method"] = peek; r[@"answer"] = CertificateAnswerFromReply(response); }
                        else if (sizeOnly) { r[@"opaque"] = @YES; r[@"bytes"] = @(response.length); if (peek) r[@"method"] = peek; }
                        else if (response.length) { r[@"_raw"] = [response copy]; r[@"_env"] = @YES; r[@"_method"] = peek; if (question) { r[@"_call"] = question; r[@"_est"] = @(question.length); } } else r[@"len"] = @0;
                        WLEnqueue(r);
                    } @catch (NSException *e) { Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]); }
                } copy];
            }
        } @catch (NSException *e) { Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]); wrapped = reply; }
        TIOWireLogContext *previous = tlsContext;
        tlsContext = ctx;
        @try { original(message, wrapped); }
        @finally { tlsContext = previous; }
        if (ctx.claimed || !atomic_load(&gActive)) return; // the bridge hook recorded this call itself
        @try {
            NSMutableDictionary *r = NewRecordSeq(@"d2n.call", channel, callSeq);
            r[@"origin"] = origin;
            if (certificate) { r[@"opaque"] = @YES; r[@"method"] = peek; }
            else if (sizeOnly) { r[@"opaque"] = @YES; r[@"bytes"] = @(message.length); if (peek) r[@"method"] = peek; }
            else if (message.length) { r[@"_raw"] = [message copy]; r[@"_env"] = @NO; } else r[@"len"] = @0;
            WLEnqueue(r);
        } @catch (NSException *e) { Fail([NSString stringWithFormat:@"%@: %@", e.name, e.reason ?: @""]); }
    } copy];
    objc_setAssociatedObject(wrapper, kWrappedHandler, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return wrapper;
}

static int64_t (*PriorSetHandler)(id, SEL, id, id);
static int64_t SetHandlerHook(id self, SEL cmd, id channel, id handler) {
    id h = handler;
    @try { h = TIOWireLogWrapHandler(channel, handler); } @catch (__unused id e) { h = handler; }
    return PriorSetHandler(self, cmd, channel, h);
}
// Same with a task queue (background plugins such as activity_recognition use it). A nil handler removes a
// handler and passes straight through.
static int64_t (*PriorSetHandlerQ)(id, SEL, id, id, id);
static int64_t SetHandlerQHook(id self, SEL cmd, id channel, id handler, id queue) {
    id h = handler;
    @try { h = TIOWireLogWrapHandler(channel, handler); } @catch (__unused id e) { h = handler; }
    return PriorSetHandlerQ(self, cmd, channel, h, queue);
}

static Method CheckedSetter(NSString *selector, unsigned args) {
    Method m = class_getInstanceMethod(NSClassFromString(@"FlutterEngine"), NSSelectorFromString(selector));
    if (!m || method_getNumberOfArguments(m) != args) return NULL;
    for (unsigned i = 2; i < args; i++) { char *t = method_copyArgumentType(m, i); BOOL ok = t && t[0] == '@'; free(t); if (!ok) return NULL; }
    char *r = method_copyReturnType(m); BOOL okReturn = r && (r[0] == 'v' || r[0] == 'q' || r[0] == 'l' || r[0] == 'Q'); free(r);
    return okReturn ? m : NULL;
}

// Both parts are kept apart: one replaced setter is not a complete recorder. Recording may still run with one part, or
// with none (the bridge hook and sendOnChannel still record), but TIOWireLogHookParts tells the mark and the page it is incomplete.
static atomic_int gHookParts;
BOOL TIOInstallWireLogHook(void) {
    ObserveBackground();
    int parts = atomic_load(&gHookParts);
    if (!(parts & TIOWireLogHookPlain)) {
        Method m = CheckedSetter(@"setMessageHandlerOnChannel:binaryMessageHandler:", 4);
        if (m) { PriorSetHandler = (void *)method_setImplementation(m, (IMP)SetHandlerHook); parts |= TIOWireLogHookPlain; }
    }
    if (!(parts & TIOWireLogHookTaskQueue)) {
        Method m = CheckedSetter(@"setMessageHandlerOnChannel:binaryMessageHandler:taskQueue:", 5);
        if (m) { PriorSetHandlerQ = (void *)method_setImplementation(m, (IMP)SetHandlerQHook); parts |= TIOWireLogHookTaskQueue; }
    }
    atomic_store(&gHookParts, parts);
    return parts == TIOWireLogHookComplete;
}
NSInteger TIOWireLogHookParts(void) { return atomic_load(&gHookParts); }
BOOL TIOWireLogRecordingIncomplete(void) { return atomic_load(&gHookParts) != TIOWireLogHookComplete; }
NSString *TIOWireLogPillText(void) {
    return [NSString stringWithFormat:@"● %@", TIOText(TIOWireLogRecordingIncomplete() ? @"wirelog.pill.incomplete" : @"wirelog.pill")];
}
NSString *TIOWireLogPillAccessibility(void) {
    return TIOText(TIOWireLogRecordingIncomplete() ? @"wirelog.pill.accessibility.incomplete" : @"wirelog.pill.accessibility");
}
NSString *TIOWireLogIncompleteLine(void) { return TIOWireLogRecordingIncomplete() ? TIOText(@"wirelog.incomplete") : nil; }

// ============================================================ test support
void TIOWireLogConfigure(NSURL *directory, unsigned long long rotateBytes, unsigned long long capBytes) {
    atomic_store(&gActive, NO);
    dispatch_sync(Q(), ^{ StopTimer(); CloseFile(nil); wDir = directory; wRotate = rotateBytes ?: kDefaultRotate; wCap = capBytes ?: kDefaultCap; });
    [Lock() lock]; gDirOverride = directory; gDisabledReason = nil; gWrapped = nil; [Lock() unlock];
    atomic_store(&gSeq, 0); atomic_store(&gRecords, 0); atomic_store(&gDropped, 0); atomic_store(&gBytes, 0); atomic_store(&gPending, 0); atomic_store(&gFailed, NO);
}
void TIOWireLogDrainForTest(void) { dispatch_sync(Q(), ^{ FlushBuffer(); }); }
void TIOWireLogInjectFaultForTest(void) { atomic_store(&gFault, YES); }
