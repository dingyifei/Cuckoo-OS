#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The teleprompter list hold (C34). TMG21's font module restarts the glasses a few seconds after the phone answers
// their request for the teleprompter document list with a list that has entries: the glasses then warm a glyph cache
// with the 20 px and 24 px fonts, asking for glyph bitmaps with no draw buffer, and TMG21's pixel fonts write those
// bitmaps through a null pointer (decomp si/recovery-tmg21/Q7-crash-path.md). An empty list starts no warming. So,
// with the phone connected, TMG21 restarts every 24 s. The hold keeps that reply from the glasses until the connected
// glasses' build identity has been read on this connection and is not TMG21's. These are the pure rules; ListHold.m
// applies them.

// TMG21's build identity (the status sample's 32-byte build hash, as 64 lowercase hex digits).
FOUNDATION_EXPORT NSString *const TIOListHoldTMG21Build;

// The chunk number of a held list reply, or nil for every other call. A held reply is a bridge call with method
// rayneonet_sendMessage, businessId 20 and a payload (NSData, or an object whose `data` is NSData) that is a protobuf
// message with field 2 = 1 (the list) and field 3 = UTF-8 JSON: an object with "action" 2 and an "items" array that is
// not empty. The chunk is "chunkinfo"."chunkid" when that is a positive integer, else 1. Malformed input gives nil.
FOUNDATION_EXPORT NSNumber *_Nullable TIOListHoldChunkOf(id _Nullable method, id _Nullable arguments);

typedef NS_ENUM(NSInteger, TIOListHoldVerdict) {
    TIOListHoldUnknown = 0, // no build identity read on this connection yet: hold
    TIOListHoldUnsafe,      // TMG21: hold for the whole connection
    TIOListHoldSafe,        // any other identity: send, and release what was held
};
// nil or anything but 64 hex digits is Unknown; TMG21's identity (any case) is Unsafe; every other identity is Safe.
FOUNDATION_EXPORT TIOListHoldVerdict TIOListHoldVerdictForBuild(NSString *_Nullable build);
FOUNDATION_EXPORT NSString *TIOListHoldVerdictName(TIOListHoldVerdict verdict);

NS_ASSUME_NONNULL_END
