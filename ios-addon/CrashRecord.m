#import "CrashRecord.h"
#include <string.h>

const NSUInteger TIOCrashArchiveMaxBytes = 64u << 20;
const NSUInteger TIOCrashTextMaxBytes = 1u << 20;   // the glasses capture at most 0x72000 bytes of panic text
static const NSUInteger kMaxMembers = 70000;        // the glasses stop at 0xffff
static const NSUInteger kLineMax = 300;

static void SetWhy(NSString **why, NSString *s) { if (why) *why = s; }

#pragma mark XXH32

static const uint32_t P1 = 2654435761U, P2 = 2246822519U, P3 = 3266489917U, P4 = 668265263U, P5 = 374761393U;
static inline uint32_t Rotl(uint32_t x, int r) { return (x << r) | (x >> (32 - r)); }
static inline uint32_t Rd32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

uint32_t TIOXXH32(const void *bytes, size_t length, uint32_t seed) {
    const uint8_t *p = bytes, *end = p + length;
    uint32_t h;
    if (length >= 16) {
        const uint8_t *limit = end - 16;
        uint32_t v1 = seed + P1 + P2, v2 = seed + P2, v3 = seed, v4 = seed - P1;
        do {
            v1 = Rotl(v1 + Rd32(p) * P2, 13) * P1; p += 4;
            v2 = Rotl(v2 + Rd32(p) * P2, 13) * P1; p += 4;
            v3 = Rotl(v3 + Rd32(p) * P2, 13) * P1; p += 4;
            v4 = Rotl(v4 + Rd32(p) * P2, 13) * P1; p += 4;
        } while (p <= limit);
        h = Rotl(v1, 1) + Rotl(v2, 7) + Rotl(v3, 12) + Rotl(v4, 18);
    } else {
        h = seed + P5;
    }
    h += (uint32_t)length;
    while (p + 4 <= end) { h += Rd32(p) * P3; h = Rotl(h, 17) * P4; p += 4; }
    while (p < end) { h += (uint32_t)(*p) * P5; h = Rotl(h, 11) * P1; p++; }
    h ^= h >> 15; h *= P2; h ^= h >> 13; h *= P3; h ^= h >> 16;
    return h;
}

#pragma mark LZ4 frame

typedef struct { NSMutableData *data; size_t len, max; } Output;

// Room for `extra` more bytes, within the cap. The buffer may move: read mutableBytes after this.
static BOOL Reserve(Output *o, size_t extra) {
    if (extra > o->max - o->len) return NO;
    size_t need = o->len + extra;
    if (need > o->data.length) {
        size_t grown = o->data.length * 2 + 65536;
        o->data.length = MAX(need, MIN(grown, o->max));
    }
    return YES;
}

// One compressed block appended to the output; a match may reach back into earlier blocks.
static BOOL DecodeBlock(const uint8_t *s, size_t n, Output *o, NSString **why) {
    size_t i = 0;
    while (i < n) {
        uint8_t token = s[i++];
        size_t literals = token >> 4;
        if (literals == 15) {
            uint8_t c;
            do {
                if (i >= n) { SetWhy(why, @"truncated block"); return NO; }
                c = s[i++]; literals += c;
                if (literals > o->max) { SetWhy(why, @"too large"); return NO; }
            } while (c == 255);
        }
        if (literals > n - i) { SetWhy(why, @"truncated block"); return NO; }
        if (!Reserve(o, literals)) { SetWhy(why, @"too large"); return NO; }
        memcpy((uint8_t *)o->data.mutableBytes + o->len, s + i, literals);
        o->len += literals; i += literals;
        if (i == n) return YES;   // the last sequence has literals only
        if (n - i < 2) { SetWhy(why, @"truncated block"); return NO; }
        size_t offset = (size_t)s[i] | (size_t)s[i + 1] << 8; i += 2;
        size_t length = token & 15;
        if (length == 15) {
            uint8_t c;
            do {
                if (i >= n) { SetWhy(why, @"truncated block"); return NO; }
                c = s[i++]; length += c;
                if (length > o->max) { SetWhy(why, @"too large"); return NO; }
            } while (c == 255);
        }
        length += 4;
        if (offset == 0 || offset > o->len) { SetWhy(why, @"bad match offset"); return NO; }
        if (!Reserve(o, length)) { SetWhy(why, @"too large"); return NO; }
        uint8_t *dst = (uint8_t *)o->data.mutableBytes + o->len;
        const uint8_t *src = dst - offset;
        if (offset >= length) memcpy(dst, src, length);
        else for (size_t k = 0; k < length; k++) dst[k] = src[k];   // overlapping copy repeats the pattern
        o->len += length;
    }
    return YES;
}

NSData *TIOLZ4DecodeFrameStrict(NSData *frame, NSUInteger maxOutput, NSString **why) {
    if (![frame isKindOfClass:NSData.class] || frame.length < 7) { SetWhy(why, @"too short"); return nil; }
    const uint8_t *b = frame.bytes;
    size_t n = frame.length;
    if (!(b[0] == 0x04 && b[1] == 0x22 && b[2] == 0x4D && b[3] == 0x18)) { SetWhy(why, @"not an LZ4 frame"); return nil; }
    uint8_t flg = b[4], bd = b[5];
    if ((flg >> 6) != 1 || (flg & 0x02)) { SetWhy(why, @"unknown frame version"); return nil; }
    if (flg & 0x01) { SetWhy(why, @"dictionary frame"); return nil; }
    if (bd & 0x8F) { SetWhy(why, @"bad block descriptor"); return nil; }
    unsigned sizeID = (bd >> 4) & 7;
    if (sizeID < 4) { SetWhy(why, @"bad block size"); return nil; }
    size_t blockMax = (size_t)1 << (2 * sizeID + 8);
    BOOL blockSums = (flg >> 4) & 1, hasSize = (flg >> 3) & 1, contentSum = (flg >> 2) & 1;
    size_t headerEnd = 6 + (hasSize ? 8 : 0);
    if (n < headerEnd + 1) { SetWhy(why, @"too short"); return nil; }
    if (((TIOXXH32(b + 4, headerEnd - 4, 0) >> 8) & 0xff) != b[headerEnd]) { SetWhy(why, @"header checksum"); return nil; }
    uint64_t contentSize = 0;
    if (hasSize) for (int k = 7; k >= 0; k--) contentSize = contentSize << 8 | b[6 + k];
    size_t i = headerEnd + 1;
    Output o = { [NSMutableData new], 0, maxOutput };
    for (;;) {
        if (n - i < 4) { SetWhy(why, @"no end mark"); return nil; }
        uint32_t word = Rd32(b + i); i += 4;
        if (word == 0) break;
        BOOL stored = word >> 31;
        size_t length = word & 0x7fffffff;
        if (length > blockMax) { SetWhy(why, @"block too large"); return nil; }
        if (length > n - i) { SetWhy(why, @"truncated"); return nil; }
        if (blockSums) {   // checked before decoding, so a damaged block reads as damaged
            if (n - i - length < 4) { SetWhy(why, @"truncated"); return nil; }
            if (TIOXXH32(b + i, length, 0) != Rd32(b + i + length)) { SetWhy(why, @"block checksum"); return nil; }
        }
        if (stored) {
            if (!Reserve(&o, length)) { SetWhy(why, @"too large"); return nil; }
            memcpy((uint8_t *)o.data.mutableBytes + o.len, b + i, length);
            o.len += length;
        } else {
            size_t before = o.len;
            if (!DecodeBlock(b + i, length, &o, why)) return nil;
            if (o.len - before > blockMax) { SetWhy(why, @"block too large"); return nil; }
        }
        i += length + (blockSums ? 4 : 0);
    }
    if (contentSum) {
        if (n - i < 4) { SetWhy(why, @"truncated"); return nil; }
        if (TIOXXH32(o.data.bytes, o.len, 0) != Rd32(b + i)) { SetWhy(why, @"content checksum"); return nil; }
        i += 4;
    }
    if (i != n) { SetWhy(why, @"bytes after the frame"); return nil; }
    if (hasSize && contentSize != o.len) { SetWhy(why, @"content size"); return nil; }
    o.data.length = o.len;
    return o.data;
}

#pragma mark ustar

// The number in a header field: octal digits, after optional leading spaces, up to a NUL or a space. Base-256 and
// anything else are refused.
static BOOL Octal(const uint8_t *f, size_t width, uint64_t *value) {
    size_t k = 0;
    while (k < width && f[k] == ' ') k++;
    uint64_t v = 0;
    size_t digits = 0;
    for (; k < width && f[k] >= '0' && f[k] <= '7'; k++, digits++) {
        if (v >> 60) return NO;
        v = v << 3 | (uint64_t)(f[k] - '0');
    }
    if (!digits) return NO;
    if (k < width && f[k] != 0 && f[k] != ' ') return NO;
    *value = v;
    return YES;
}

static NSString *Field(const uint8_t *f, size_t width) {
    size_t k = 0;
    while (k < width && f[k]) k++;
    return [[NSString alloc] initWithBytes:f length:k encoding:NSUTF8StringEncoding];
}

static BOOL SafeName(NSString *name) {
    if (!name.length || [name hasPrefix:@"/"]) return NO;
    for (NSString *part in [name componentsSeparatedByString:@"/"]) if ([part isEqual:@".."]) return NO;
    return YES;
}

// Calls visit(name, range of the data) for each regular-file member; visit returns NO to stop.
static BOOL WalkTar(NSData *tar, NSUInteger maxEntries, NSUInteger maxEntryBytes, NSString **why, BOOL (^visit)(NSString *name, NSRange data)) {
    if (![tar isKindOfClass:NSData.class]) { SetWhy(why, @"no archive"); return NO; }
    const uint8_t *b = tar.bytes;
    size_t n = tar.length, at = 0, entries = 0;
    static const uint8_t zero[512];
    while (at < n) {
        if (n - at < 512) { SetWhy(why, @"truncated header"); return NO; }
        const uint8_t *h = b + at;
        if (!memcmp(h, zero, 512)) return YES;   // end of archive
        BOOL posix = !memcmp(h + 257, "ustar\0" "00", 8), gnu = !memcmp(h + 257, "ustar  \0", 8);
        if (!posix && !gnu) { SetWhy(why, @"not a ustar header"); return NO; }
        uint64_t stored, size;
        if (!Octal(h + 148, 8, &stored)) { SetWhy(why, @"bad header checksum field"); return NO; }
        uint64_t sumUnsigned = 0;
        int64_t sumSigned = 0;
        for (size_t k = 0; k < 512; k++) {
            uint8_t c = (k >= 148 && k < 156) ? ' ' : h[k];
            sumUnsigned += c; sumSigned += (int8_t)c;
        }
        if (stored != sumUnsigned && (int64_t)stored != sumSigned) { SetWhy(why, @"header checksum"); return NO; }
        if (!Octal(h + 124, 12, &size)) { SetWhy(why, @"bad size field"); return NO; }
        if (size > maxEntryBytes) { SetWhy(why, @"member too large"); return NO; }
        size_t padded = ((size_t)size + 511) & ~(size_t)511;
        if (padded > n - at - 512) { SetWhy(why, @"member past the end"); return NO; }
        uint8_t type = h[156];
        if (type == '0' || type == 0) {
            if (++entries > maxEntries) { SetWhy(why, @"too many members"); return NO; }
            NSString *name = Field(h, 100), *prefix = Field(h + 345, 155);
            if (!name || !prefix) { SetWhy(why, @"member name is not UTF-8"); return NO; }
            if (prefix.length) name = [prefix stringByAppendingFormat:@"/%@", name];
            if (!SafeName(name)) { SetWhy(why, @"unsafe member name"); return NO; }
            if (!visit(name, NSMakeRange(at + 512, (NSUInteger)size))) return YES;
        } else if (type != '5') {
            SetWhy(why, @"unsupported member type"); return NO;
        }
        at += 512 + padded;
    }
    return YES;
}

NSArray<NSDictionary *> *TIOTarEntries(NSData *tar, NSUInteger maxEntries, NSUInteger maxEntryBytes, NSString **why) {
    NSMutableArray *out = [NSMutableArray new];
    BOOL ok = WalkTar(tar, maxEntries, maxEntryBytes, why, ^BOOL(NSString *name, NSRange data) {
        [out addObject:@{@"name": name, @"data": [tar subdataWithRange:data]}];
        return YES;
    });
    return ok ? out : nil;
}

#pragma mark The record

BOOL TIOCrashRecordIsMemberName(NSString *name) {
    if (![name isKindOfClass:NSString.class]) return NO;
    if ([name isEqual:@"crashlog.lz4"]) return YES;
    static NSRegularExpression *rx;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ rx = [NSRegularExpression regularExpressionWithPattern:@"\\Arn_crash_[^/\\x00]{1,32}\\.lz4\\z" options:0 error:nil]; });
    return [rx numberOfMatchesInString:name options:0 range:NSMakeRange(0, name.length)] == 1;
}

NSString *TIOCrashRecordTime(NSString *memberName) {
    if (![memberName isKindOfClass:NSString.class]) return nil;
    static NSRegularExpression *rx;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ rx = [NSRegularExpression regularExpressionWithPattern:@"\\Arn_crash_([0-9]{4})\\.([0-9]{2})\\.([0-9]{2})_([0-9]{2})\\.([0-9]{2})\\.([0-9]{2})\\.[0-9]{3}\\.lz4\\z" options:0 error:nil]; });
    NSTextCheckingResult *m = [rx firstMatchInString:memberName options:0 range:NSMakeRange(0, memberName.length)];
    if (!m) return nil;
    NSString *(^g)(NSUInteger) = ^NSString *(NSUInteger k) { return [memberName substringWithRange:[m rangeAtIndex:k]]; };
    return [NSString stringWithFormat:@"%@-%@-%@ %@:%@:%@", g(1), g(2), g(3), g(4), g(5), g(6)];
}

NSString *TIOCrashText(NSData *bytes) {
    if (![bytes isKindOfClass:NSData.class] || !bytes.length) return @"";
    NSString *s = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:bytes encoding:NSISOLatin1StringEncoding] ?: @"";
    // Unit by unit, so a control character followed by a combining mark goes too; C0 except tab and newline, DEL, C1.
    NSUInteger n = s.length, k = 0;
    unichar *units = malloc(MAX(n, (NSUInteger)1) * sizeof(unichar));
    if (!units) return @"";
    [s getCharacters:units range:NSMakeRange(0, n)];
    for (NSUInteger i = 0; i < n; i++) {
        unichar u = units[i];
        if ((u < 0x20 && u != '\n' && u != '\t') || (u >= 0x7f && u <= 0x9f)) continue;
        units[k++] = u;
    }
    return [[NSString alloc] initWithCharactersNoCopy:units length:k freeWhenDone:YES];
}

NSArray<NSString *> *TIOCrashFaultLines(NSString *text, NSUInteger maxLines) {
    if (![text isKindOfClass:NSString.class] || !maxLines) return @[];
    static NSArray<NSString *> *needles;
    static dispatch_once_t once;
    // The fault and its reason, the registers, the assert, the reset mode and the backtrace.
    dispatch_once(&once, ^{ needles = @[@"PANIC", @"Fault", @"CFSR", @"MMFAR", @"BFAR", @"HFSR", @"violation", @"Assert", @"assert", @"up_dump_register", @"reset mode", @"backtrace"]; });
    NSMutableArray *hits = [NSMutableArray new];
    __block NSString *faultTask = nil;
    [text enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        // The panic dumps the faulting task's stack first, then every other task's: only the first task's lines here.
        NSRange bt = [line rangeOfString:@"backtrace|"];
        if (bt.location != NSNotFound) {
            NSString *rest = [line substringFromIndex:NSMaxRange(bt)];
            NSRange colon = [rest rangeOfString:@":"];
            NSString *task = [(colon.location == NSNotFound ? rest : [rest substringToIndex:colon.location]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (!faultTask) faultTask = task;
            else if (![task isEqual:faultTask]) return;
        }
        for (NSString *k in needles) {
            if ([line rangeOfString:k].location == NSNotFound) continue;
            NSString *t = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (t.length > kLineMax) t = [t substringToIndex:[t rangeOfComposedCharacterSequenceAtIndex:kLineMax].location];
            [hits addObject:t];
            break;
        }
        if (hits.count >= maxLines) *stop = YES;
    }];
    return hits;
}

NSDictionary *TIOCrashArchiveRead(NSData *archive, NSString **why) {
    NSString *w = nil;
    NSData *tar = TIOLZ4DecodeFrameStrict(archive, TIOCrashArchiveMaxBytes, &w);
    if (!tar) { SetWhy(why, [@"archive: " stringByAppendingString:w ?: @"unreadable"]); return nil; }
    __block NSUInteger members = 0;
    __block NSString *pick = nil;
    __block NSRange pickRange = {0, 0};
    BOOL ok = WalkTar(tar, kMaxMembers, TIOCrashArchiveMaxBytes, &w, ^BOOL(NSString *name, NSRange data) {
        members++;
        // The glasses add one record; with more, the latest time wins, and the later member on a tie.
        if (TIOCrashRecordIsMemberName(name) && (!pick || [name compare:pick] != NSOrderedAscending)) { pick = name; pickRange = data; }
        return YES;
    });
    if (!ok) { SetWhy(why, [@"archive: " stringByAppendingString:w ?: @"unreadable"]); return nil; }
    if (!pick) return @{@"result": @"none", @"members": @(members)};
    NSData *record = [tar subdataWithRange:pickRange];
    NSMutableDictionary *r = [@{@"name": pick, @"members": @(members)} mutableCopy];
    NSString *time = TIOCrashRecordTime(pick);
    if (time) r[@"time"] = time;
    NSData *bytes = TIOLZ4DecodeFrameStrict(record, TIOCrashTextMaxBytes, &w);
    if (!bytes) {
        r[@"result"] = @"unreadable";
        r[@"why"] = [@"record: " stringByAppendingString:w ?: @"unreadable"];
        r[@"record"] = record;
        return r;
    }
    NSString *text = TIOCrashText(bytes);
    r[@"result"] = @"found";
    r[@"text"] = text;
    r[@"textBytes"] = @(bytes.length);
    r[@"faultLines"] = TIOCrashFaultLines(text, 60);
    return r;
}
