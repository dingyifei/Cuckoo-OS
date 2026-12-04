#import <Foundation/Foundation.h>
// Crash record (C35): reads the glasses' log archive and the crash record inside it. Pure functions: no I/O, no UIKit,
// no network. The archive is what the stock "log task" (business 11, PbMsg type 16) makes the glasses send:
// venus_<n>_log.tar.lz4, one LZ4 frame around a POSIX ustar archive. Its member rn_crash_<time>.lz4 (crashlog.lz4 when
// the glasses had no clock) is the panic text the glasses saved to their NOR crash slot at the last crash, as one LZ4
// frame. The glasses add that member only while the slot holds a valid record; an export never clears the slot.

NS_ASSUME_NONNULL_BEGIN

// XXH32, as LZ4 frames use it for the header, block and content checksums.
FOUNDATION_EXPORT uint32_t TIOXXH32(const void *bytes, size_t length, uint32_t seed);

// One whole LZ4 frame, strictly: magic, version, reserved bits, block size and the header checksum are checked; block
// and content checksums and the content size are checked when the frame has them; the frame must end with its end
// mark at exactly the end of the data. Matches may reach into earlier blocks (linked frames). Returns nil with a short
// reason in *why (when why is not NULL) for anything else, or when the output would pass maxOutput.
FOUNDATION_EXPORT NSData *_Nullable TIOLZ4DecodeFrameStrict(NSData *frame, NSUInteger maxOutput, NSString *_Nullable *_Nullable why);

// The regular-file members of a ustar archive, in order: @{@"name": NSString, @"data": NSData}. Checks the magic, the
// header checksum and the size against the data; refuses absolute names, ".." and names that are not UTF-8; skips
// directories; refuses every other member type. Ends at the first zero block or at the exact end of the data. nil
// with *why for a broken archive, more than maxEntries members, or a member larger than maxEntryBytes.
FOUNDATION_EXPORT NSArray<NSDictionary *> *_Nullable TIOTarEntries(NSData *tar, NSUInteger maxEntries, NSUInteger maxEntryBytes, NSString *_Nullable *_Nullable why);

// YES for a top-level rn_crash_<time>.lz4 or crashlog.lz4.
FOUNDATION_EXPORT BOOL TIOCrashRecordIsMemberName(NSString *name);
// "2026-12-03 21:14:05" from rn_crash_2026.12.03_21.14.05.123.lz4 (the glasses' local clock at the crash); nil when
// the name carries no time (crashlog.lz4) or the time is not in that form.
FOUNDATION_EXPORT NSString *_Nullable TIOCrashRecordTime(NSString *memberName);

// The lines worth reading first: the fault, its registers, the assert, the reset mode and the faulting task's backtrace
// (the first task the panic dumps; the other tasks' stacks stay in the full text), in the order they appear, at most
// maxLines, each cut to 300 characters.
FOUNDATION_EXPORT NSArray<NSString *> *TIOCrashFaultLines(NSString *text, NSUInteger maxLines);

// Panic text bytes to a string: UTF-8, else Latin-1; control characters (C0 except tab and newline, DEL, C1) removed.
FOUNDATION_EXPORT NSString *TIOCrashText(NSData *bytes);

// The whole read, archive bytes in:
//   @{@"result":@"found", @"name":…, @"time":… (optional), @"text":NSString, @"textBytes":@n, @"faultLines":NSArray,
//     @"members":@n}
//   @{@"result":@"none", @"members":@n}   no crash record in the archive (the glasses' slot is empty or invalid, or
//                                          they could not add it)
//   @{@"result":@"unreadable", @"name":…, @"time":… (optional), @"why":@"record: …", @"record":NSData (the member's raw
//     bytes), @"members":@n}               the record member is there but does not decode
//   nil with *why                          the archive itself cannot be read ("archive: …")
FOUNDATION_EXPORT NSDictionary *_Nullable TIOCrashArchiveRead(NSData *archive, NSString *_Nullable *_Nullable why);

// Limits used by TIOCrashArchiveRead.
FOUNDATION_EXPORT const NSUInteger TIOCrashArchiveMaxBytes;   // decoded tar
FOUNDATION_EXPORT const NSUInteger TIOCrashTextMaxBytes;      // decoded record

NS_ASSUME_NONNULL_END
