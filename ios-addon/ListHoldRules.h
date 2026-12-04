#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The teleprompter list hold (C34). TMG21's font module restarts the glasses a few seconds after the phone answers
// their request for the teleprompter document list with a list that has entries: the glasses then warm a glyph cache
// with the 20 px and 24 px fonts, asking for glyph bitmaps with no draw buffer. TMG21's pixel fonts read the missing
// buffer's pixel pointer at address 0x10, which the MPU refuses: a MemManage fault, then a panic and a restart
// (decomp si/recovery-tmg21/Q7-crash-path.md; reproduced in the emulator). An empty list starts no warming. So,
// with the phone connected, TMG21 restarts every 24 s. The hold keeps that reply from the glasses until the connected
// glasses' build identity has been read on this connection and is not TMG21's. These are the pure rules; ListHold.m
// applies them.

// TMG21's build identity (the status sample's 32-byte build hash, as 64 lowercase hex digits).
FOUNDATION_EXPORT NSString *const TIOListHoldTMG21Build;

// A teleprompter list message from the phone: a bridge call with method rayneonet_sendMessage, businessId 20 and a
// payload (NSData, or an object whose `data` is NSData) that is a protobuf message with field 2 = 1 (the list) and
// field 3 = UTF-8 JSON, an object with "action" 2. Its "type" says what the glasses do with it (1 full sync, 2 pin,
// 3 add, 4 delete, 5 content update; decomp si/recovery-tmg21/T-teleprompter-file-list.md). The glasses rebuild their
// list after every one of them and warm the glyph cache whenever the rebuilt list has entries. A delete lists the
// deleted documents in "items".
typedef struct {
    BOOL entries;    // "items" is an array with at least one element
    NSInteger type;  // "type" when it is an integer, else 0
    NSInteger chunk; // "chunkinfo"."chunkid" when that is a positive integer, else 1
} TIOListHoldMessage;
enum { TIOListHoldFullSync = 1, TIOListHoldDelete = 4 };
// YES and *message filled for a teleprompter list message; NO for every other call and for malformed input.
FOUNDATION_EXPORT BOOL TIOListHoldParse(id _Nullable method, id _Nullable arguments, TIOListHoldMessage *message);

// What to do with a list message while the verdict is not Safe, given how many calls are kept. The kept calls are
// sent to the glasses in order once the verdict is Safe, so the glasses end up with the phone's list as it was sent.
typedef NS_ENUM(NSInteger, TIOListHoldStep) {
    TIOListHoldPass = 0,  // send it now
    TIOListHoldKeep,      // keep it after the kept calls
    TIOListHoldRestart,   // drop the kept calls and keep it: chunk 1 of a full sync with entries replaces the list
    TIOListHoldClearPass, // drop the kept calls and send it: a full sync with no entries leaves the list empty
};
// With nothing kept, the glasses' list is empty (every message that could fill it was kept), so a message that cannot
// fill it passes: a full sync with no entries, a delete, or a message with no entries. Any other message with entries
// is kept. With calls kept, every list message is kept after them, in order, except chunk 1 of a full sync, which
// replaces them (Restart with entries, ClearPass without).
FOUNDATION_EXPORT TIOListHoldStep TIOListHoldStepFor(TIOListHoldMessage message, NSUInteger kept);

typedef NS_ENUM(NSInteger, TIOListHoldVerdict) {
    TIOListHoldUnknown = 0, // no build identity read on this connection yet: hold
    TIOListHoldUnsafe,      // TMG21: hold for the whole connection
    TIOListHoldSafe,        // any other identity: send, and release what was held
};
// nil or anything but 64 hex digits is Unknown; TMG21's identity (any case) is Unsafe; every other identity is Safe.
FOUNDATION_EXPORT TIOListHoldVerdict TIOListHoldVerdictForBuild(NSString *_Nullable build);
FOUNDATION_EXPORT NSString *TIOListHoldVerdictName(TIOListHoldVerdict verdict);

NS_ASSUME_NONNULL_END
