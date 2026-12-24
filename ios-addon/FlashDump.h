#import <Foundation/Foundation.h>
#include "dump_codec.h"
/* Developer > Flash dump, the phone side without UIKit (docs/flash-dump-design.md). It asks the glasses for their flash
 * region by region, read only, and keeps the result in one private folder.
 *
 * Every run starts with a tap. Nothing is sent on a connection, on a launch or after a drop, and a run that ended never
 * goes on by itself: two runs in a row that ended because the glasses went away switch the dump off until the user
 * switches it on again (the guard against a crash loop that the phone drives).
 *
 * Order: region 0 (the list of files) and region 6 (the recovery backup) before anything else, then the rest, then, only
 * when the user confirmed them, the regions with personal data. Main thread only, but TIOFlashDumpOwnsFile.
 *
 * The same run can read one small part outside any copy (initWithSandbox:region:…): InstallerMark.h does. */
NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger,TIOFlashDumpState){TIOFlashDumpIdle,TIOFlashDumpGreeting,TIOFlashDumpChecking,TIOFlashDumpAsking,TIOFlashDumpReceiving,TIOFlashDumpSaving};
/* One segment of the plan. */
@interface TIOFlashDumpPart:NSObject
@property(nonatomic,readonly) unsigned region;
@property(nonatomic,readonly) uint32_t offset,length;
@end
/* The whole plan in order; private adds the regions with personal data. */
NSArray<TIOFlashDumpPart *> *TIOFlashDumpPlan(BOOL personal);
/* A file the glasses' dump sent, by its transfer id: these events never reach Flutter, whatever the state. Any thread. */
BOOL TIOFlashDumpOwnsFile(NSDictionary *event);
/* A file event of a flash dump as the main queue gets it (TIOFlashDumpConsumeFile, TIOInstallerCheckConsumeFile): without the
 * bytes of its chunkData, which come from the finished file, but with their count under TIOFlashDumpChunkBytesKey when it had
 * any (NSData, or Flutter's typed data with its `data`). A count that came with the event itself is dropped. Any thread. */
FOUNDATION_EXPORT NSString *const TIOFlashDumpChunkBytesKey;
NSDictionary *TIOFlashDumpEventForMain(NSDictionary *event);
/* A TDR: reply, decided from its bytes alone. Any thread. */
BOOL TIOFlashDumpIsReply(NSDictionary *event);
/* The fields of a dump file's name, nil when it is not one: session, sequence, region, offset, length, corrected, lost, pages. */
NSDictionary *_Nullable TIOFlashDumpName(NSString *name);

/* A finished file of ours in the stock receiver's folder, as its fileShareSuccess event names it. Drop removes it. Take gives its
 * bytes, nil unless it has exactly that length and the MD5 that is its name, and removes it in either case. The screenshot uses both. */
void TIOFlashDumpDropFile(NSDictionary *event,NSURL *sandbox);
NSData *_Nullable TIOFlashDumpTakeFile(NSDictionary *event,NSURL *sandbox,uint32_t length);

@interface TIOFlashDump:NSObject
@property(nonatomic,copy) NSString *_Nullable (^peer)(void);          /* the connected glasses' id, nil while they are away */
@property(nonatomic,copy) BOOL (^allowed)(void);                      /* app in front */
@property(nonatomic,copy) BOOL (^installing)(void);                   /* a firmware install was authorized or sent since the app started: no status question goes out until it starts again, so the caps are not to be had */
@property(nonatomic,copy) BOOL (^recording)(void);                    /* the wire log is recording */
@property(nonatomic,copy) int (^backupRefresh)(void);                 /* the recovery backup's refresh state (TDBackupRefresh, diagnostics.h) from an answer that counts now, -1 while unknown (the default) */
@property(nonatomic,copy) uint32_t (^caps)(void);
@property(nonatomic,copy) NSDictionary<NSString *,NSString *> *_Nullable (^firmware)(void);   /* what the glasses say they run: build (64 hex digits); nil while unknown. No name: the status has only its format's, which releases share */
@property(nonatomic,copy) BOOL (^send)(NSData *carrier);              /* business 15 */
@property(nonatomic,copy) NSNumber *_Nullable (^room)(void);          /* free bytes on this phone, nil while unknown; by default the sandbox's volume */
@property(nonatomic,copy) NSTimeInterval (^clock)(void);              /* monotonic */
@property(nonatomic,copy,nullable) void (^changed)(void);
/* directory: the dump's private folder. sandbox: the folder the stock receiver's files must lie in. */
- (instancetype)initWithDirectory:(NSURL *)directory sandbox:(NSURL *)sandbox;
/* A reader of one small part instead of a copy. It has no folder, no manifest and no count of drops, and needs no free space.
   startWithPersonal:NO reads the part once; taken gets its bytes when length, name and MD5 fit and no page was lost, after the
   file has been removed. Everything else, the refusals too, is as for a copy. */
- (instancetype)initWithSandbox:(NSURL *)sandbox region:(unsigned)region offset:(uint32_t)offset length:(uint32_t)length taken:(void (^)(NSData *bytes))taken;
@property(nonatomic,copy) NSString *_Nullable (^other)(void);         /* why not now when another run has the glasses' dump: a Localization key, else nil */
@property(nonatomic,readonly) TIOFlashDumpState state;
@property(nonatomic,readonly) BOOL running,personal;
@property(nonatomic,readonly) BOOL switchedOff;                       /* after two drops in a row */
@property(nonatomic,readonly,nullable) NSString *problem;             /* why the last run ended early: a Localization key. A start that was refused is no run and changes nothing here */
@property(nonatomic,readonly) unsigned currentRegion;
/* The part asked for or arriving now: its number in its region, from 1, and how many parts the region has. 0 and 0 while none is. */
@property(nonatomic,readonly) unsigned partNumber,partCount;
/* Bytes of flash kept and to keep of the plan the manifest was started with, without the list of files; the measured rate, 0 until a segment arrived. */
@property(nonatomic,readonly) uint64_t bytesDone,bytesTotal;
/* For the page alone: bytesDone and what came of the part that arrives now, counted from its own transfer's progress events
 * (the bytes of their chunkData, the receiver's own count; without chunkData, as on RayNeo AI 1.0.37, the event's integer `progress`
 * as a share of the part; at most the part's length). It goes back to bytesDone when the part
 * is asked for again, the next part is asked for, or the run ends, and is never saved, resumed from or written anywhere. tick
 * tells `changed` when it moved, so the page draws it at most once a second and never per chunk. */
@property(nonatomic,readonly) uint64_t bytesShown;
@property(nonatomic,readonly) double bytesPerSecond;
/* The last whole 2 MiB segment of this copy: its bytes and the seconds from the request to the finished file. 0 before one
   arrived. The first run ends by itself after the first such segment, so the user sees the time before going on. */
@property(nonatomic,readonly) double measuredBytes,measuredSeconds;
/* Seconds for what is still to copy at that speed, without or with the regions that hold personal data. */
- (double)secondsLeftWithPersonal:(BOOL)personal;
@property(nonatomic,readonly) BOOL started,finished,backupDone;       /* backupDone: regions 0 and 6 are complete; neither is ever YES while outdated */
/* The glasses changed since this copy was started: its parts are of another firmware, or of none that is known, or the first
   part of the backup region was read again and differs. Such a copy never goes on; only deleting it helps. */
@property(nonatomic,readonly) BOOL outdated;
/* The glasses this copy is of said that they run other firmware. A fact of the copy, kept in its manifest: it stays while they
   are away or their answer is old, until noteGlasses hears the copy's own firmware from them, or the copy is deleted. */
@property(nonatomic,readonly) BOOL otherFirmware;
- (void)noteGlasses;                                                  /* compares what the glasses say now, if they say anything; sends nothing */
@property(nonatomic,readonly) BOOL comparing;                         /* the first backup part is being read again, to compare it */
@property(nonatomic,readonly) unsigned lostPages,unstable;
@property(nonatomic,readonly,copy) NSArray<NSURL *> *files;           /* what the share sheet gets */
/* nil when a run may start now, else the reason (a Localization key). */
- (NSString *_Nullable)refusal;
- (NSString *_Nullable)refusalWithPersonal:(BOOL)personal;            /* the same for a run that adds the regions with personal data */
- (NSString *_Nullable)refusalForNewCopy;                             /* the same for a new copy after this one is deleted */
/* A tap. personal: the user confirmed the regions with personal data (kept for this dump). Goes on where the last run
   ended. NO when it may not start: refusalWithPersonal: says why. */
- (BOOL)startWithPersonal:(BOOL)personal;
- (void)cancel;                                                       /* a tap, or the app left the front */
- (void)switchOn;                                                     /* a tap, after switchedOff */
- (BOOL)deleteDump;                                                   /* a confirmed tap; not while running. Also what the receiver still holds of it */
- (void)tick;                                                         /* once a second while running */
- (void)linkDown;
/* A TDR: reply. YES: it was one. */
- (BOOL)consume:(NSDictionary *)event;
/* YES while a run is open and the event, a TDR: reply or a file event, is of its session: the greeting's answer, the answer to the last
   question, or a file that session sent. */
- (BOOL)expects:(NSDictionary *)event;
/* A file event that TIOFlashDumpOwnsFile took. */
- (void)fileEvent:(NSDictionary *)event;
@end
NS_ASSUME_NONNULL_END
