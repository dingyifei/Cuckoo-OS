#import <Foundation/Foundation.h>
/* Which of the glasses' two installer copies is in use. They keep it twice in the main NOR, A at 0x40000 and B at 0xe0000, and
 * the record at 0x180000 names the copy in use. A tap (Developer > Flash copy) reads that record, 512 bytes, over the flash
 * copy's protocol (FlashDump.h). The answer is only in memory and only of this connection. */
NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger,TIOInstallerCopy){TIOInstallerCopyNotRead,TIOInstallerCopyA,TIOInstallerCopyB,TIOInstallerCopyUnclear};
/* What was read on this connection; main thread. NotRead again after a drop, with other glasses or other firmware, from "Start
 * install" until the app starts again, and while a new reading runs. So ask before an install is authorized, not after.
 * In FlashDumpUI.m; sends nothing. */
TIOInstallerCopy TIOInstallerCopyNow(void);
/* The record's bytes: NotRead unless there are 512 of them. */
TIOInstallerCopy TIOInstallerCopyFromRecord(NSData *_Nullable bytes);

@class TIOFlashDump;
@interface TIOInstallerMark:NSObject
- (instancetype)initWithSandbox:(NSURL *)sandbox;         /* the folder the stock receiver's files must lie in */
@property(nonatomic,readonly) TIOFlashDump *reader;      /* its blocks, refusal, problem, cancel, tick, replies and file events */
@property(nonatomic,readonly) TIOInstallerCopy inUse;
- (BOOL)read;                                             /* a tap. NO when it may not start: the reader's refusal says why */
- (void)noteGlasses;                                      /* compares with what the glasses say now; sends nothing */
- (void)linkDown;
- (void)lost:(NSString *)glasses;                         /* one pair is gone, others may still be connected; nothing unless it is the pair that was read */
@end
NS_ASSUME_NONNULL_END
