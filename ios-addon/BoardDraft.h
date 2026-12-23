#import <Foundation/Foundation.h>
#include "BoardRecord.h"
/* The dashboard layout that is being arranged on this phone, one draft for each pair of glasses, and what is known of the layout
 * on them. A draft and the glasses' layout are kept as records, so what is read back passes the glasses' own check. No file and no
 * file name holds the pair's id. Main thread only. */

/* What a layout read from the glasses did to the draft: it was taken over, the draft stays as it is, or the user has to choose. */
typedef NS_ENUM(NSInteger,TIOBoardMet){TIOBoardMetTaken,TIOBoardMetKept,TIOBoardMetAsk};

@interface TIOBoardDraft:NSObject
- (instancetype)initWithFolder:(NSURL *)folder defaults:(NSUserDefaults *)defaults;
/* The pair connected now; nil: none, and the draft of the pair edited last stays open. */
- (void)usePair:(NSString *)peer;
@property(nonatomic,readonly) TIOBoardLayout draft;
/* Kept in memory at once and written shortly afterwards. */
- (void)setDraft:(const TIOBoardLayout *)layout;
/* Writes what is not written yet, also of the pairs that were open before: on leaving the page and in the background. NO: the open draft
 * could not be written. */
- (BOOL)flush;
/* Goes up when the draft of one pair of glasses gives way to another pair's. Not when the draft of no pair does: a pair without a draft
 * takes that one over, and one that has its own opens that, which shows as another layout. */
@property(nonatomic,readonly) NSUInteger opened;
@property(nonatomic,readonly) BOOL differs;     /* the draft is not the layout the glasses hold, as far as this phone knows */
@property(nonatomic,readonly) BOOL builtIn;     /* the glasses hold no layout of their own */
@property(nonatomic,readonly) BOOL foreign;     /* the last reading gave a layout that this app cannot read */
@property(nonatomic,readonly) BOOL writeFailed;
@property(nonatomic,readonly) uint32_t client;     /* this phone's number for this pair in the layout messages */
@property(nonatomic,readonly) uint32_t generation; /* the glasses' save counter that goes with base */
@property(nonatomic,readonly) NSData *base;        /* the glasses' layout as last known: empty for the built-in one, nil when never read */
@property(nonatomic,readonly) NSDictionary *pending; /* a COMMIT or RESET whose outcome is not known; nil when there is none */
/* A layout was read from the glasses: empty data for the built-in one, nil for one that this app cannot read. */
- (TIOBoardMet)met:(NSData *)layout generation:(uint32_t)generation;
/* The two answers to TIOBoardMetAsk. Neither sends anything. */
- (void)takeGlasses;
- (void)keepPhone;
/* The draft as the next record to send; nil with the checker's reason and offset when it does not encode. */
- (NSData *)nextSend:(unsigned *)code offset:(size_t *)offset;
/* Before a COMMIT or RESET goes out. NO: not written, so it must not be sent. */
- (BOOL)beginPending:(NSString *)kind bytes:(NSData *)bytes before:(uint32_t)generation;
- (void)endPending;
/* The glasses confirmed: they hold these bytes, or the built-in layout again. */
- (void)saved:(NSData *)bytes generation:(uint32_t)generation;
- (void)resetTo:(uint32_t)generation;
@end
