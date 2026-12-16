#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// Business 22 (0x16, to-dos and schedule): the messages the addon would send and the replies it would read.
// Pure: no I/O, no hooks, no logging. Decoding of the stock list (type 6) and the glasses' tick (type 4) stays in
// TodoProtocol.m; this file adds the sending side and the type 14 and 16 replies.
//
// Framing: the stock app writes all six PbMsg fields (1 version = 1, 2 type, 3 the JSON, 4 empty bytes, 5 = 0,
// 6 = 0). TIOTodoFrame writes the same six. The JSON keys are sorted and slashes are not escaped.
FOUNDATION_EXPORT NSData *_Nullable TIOTodoFrame(NSUInteger type,NSDictionary *body);

// Type 9, the data-source status the stock app sends before its lists: {eventType 1, todoThirdPartyBindStatus 0,
// statusCode 0}, the shape of the stock capture.
FOUNDATION_EXPORT NSDictionary *TIOTodoStatusBody(void);

// Type 15, a full query of the glasses' to-do list: {queryType 0, eventType 1, lastSyncTime 0, eventIDList [],
// needFullData}. The stock app sends needFullData false; what true adds to the reply is not known.
FOUNDATION_EXPORT NSDictionary *TIOTodoQueryBody(BOOL needFullData);

// One to-do row as the glasses take it. eventID: 1 ... 2^63-1. title: non-empty, at most 800 bytes of UTF-8.
// status 0 or 1. Both times in milliseconds. The stock app sends lastModifiedTime in seconds, but the glasses compare it
// as a plain number with the time of a tick made without the phone, which they keep in milliseconds; in seconds a row
// changed on the phone after such a tick would never open again on the glasses.
FOUNDATION_EXPORT NSDictionary *_Nullable TIOTodoRowBody(unsigned long long eventID,NSString *title,BOOL done,BOOL important,
                                                         unsigned long long createMs,unsigned long long modifiedMs);

// Type 6, the whole to-do list, cut into messages whose JSON is at most `budget` bytes. One chunkId for all of them;
// batchNo 1..n; isLastBatch only on the last. batchNo 1 clears the glasses' accumulator, later batches of the same
// chunkId append, and the last one replaces the list (stock 1.0.6.11, survey 06a and its check). No `total` key: a
// total larger than the items the glasses accept discards the whole transfer. An empty list gives one message that
// empties the list. Nil when a row is invalid, a row alone is over budget, or chunkId is 0 or over 2^31-1.
FOUNDATION_EXPORT NSArray<NSDictionary *> *_Nullable TIOTodoListBodies(NSArray<NSDictionary *> *rows,uint32_t chunkId,NSUInteger budget);

// Type 7, deletes by eventID: at most 256 IDs per message (the glasses ignore the rest). Nil for an empty or
// invalid list. The glasses read scheduleTotal and todoTotal and take the first scheduleTotal IDs for the calendar, the
// next todoTotal for to-dos and none after that, so a message without todoTotal deletes nothing. The glasses answer
// with type 14.
FOUNDATION_EXPORT NSArray<NSDictionary *> *_Nullable TIOTodoDeleteBodies(NSArray<NSNumber *> *eventIDs,uint32_t chunkId);

// Type 14, the receipt of a delete: chunkId, successCount, todoTotal, scheduleTotal (numbers; -1 when absent) and
// failCount. Nil for any other type or a malformed body.
FOUNDATION_EXPORT NSDictionary *_Nullable TIOTodoReceipt(NSData *payload);

// Type 16, the answer to a type 15 query. Returns {items: [{wireId, status, rawModifiedTime?, rawOfflineTime?}],
// schedules (count of schedule rows, which are not kept), isLastBatch, batchNo}. Titles are never kept: the addon
// needs IDs, states and times only. Nil for any other type or a malformed body.
FOUNDATION_EXPORT NSDictionary *_Nullable TIOTodoQueryReply(NSData *payload);
NS_ASSUME_NONNULL_END
