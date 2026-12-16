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
/* YES for one whole request of this reading and nothing else of the flash copy's protocol: the greeting, a row of the region table, the
 * record (region 7, 0x180000, 512 bytes, with the confirm flag), the end of the session. Compared field by field. */
BOOL TIOInstallerMarkRequest(NSData *carrier);
/* Where the question before an install stands (InstallerCheck.h). Only A lets it go on. NotKnown: the glasses have not said yet what they
 * can do, so wait and read. NoCapability: they have, and they cannot say which copy is in use. */
typedef NS_ENUM(NSInteger,TIOInstallerStand){TIOInstallerStandNotRead,TIOInstallerStandNotKnown,TIOInstallerStandReading,TIOInstallerStandA,TIOInstallerStandB,TIOInstallerStandUnclear,TIOInstallerStandNoCapability};
static inline TIOInstallerStand TIOInstallerStandFor(TIOInstallerCopy copy,BOOL answered,BOOL capable,BOOL reading){
 if(reading)return TIOInstallerStandReading;
 switch(copy){
  case TIOInstallerCopyA:return TIOInstallerStandA;
  case TIOInstallerCopyB:return TIOInstallerStandB;
  case TIOInstallerCopyUnclear:return TIOInstallerStandUnclear;
  case TIOInstallerCopyNotRead:break;
 }
 return !answered?TIOInstallerStandNotKnown:capable?TIOInstallerStandNotRead:TIOInstallerStandNoCapability;
}
/* A Localization key. */
static inline NSString *TIOInstallerStandText(TIOInstallerStand stand){
 switch(stand){
  case TIOInstallerStandA:return @"ota.installer.a";
  case TIOInstallerStandB:return @"ota.installer.b";
  case TIOInstallerStandUnclear:return @"ota.installer.unclear";
  case TIOInstallerStandNoCapability:return @"ota.installer.noCapability";
  case TIOInstallerStandReading:return @"ota.installer.reading";
  case TIOInstallerStandNotKnown:return @"ota.installer.notKnown";
  case TIOInstallerStandNotRead:break;
 }
 return @"ota.installer.notRead";
}

@class TIOFlashDump;
@interface TIOInstallerMark:NSObject
- (instancetype)initWithSandbox:(NSURL *)sandbox;         /* the folder the stock receiver's files must lie in */
@property(nonatomic,readonly) TIOFlashDump *reader;      /* its blocks, refusal, problem, cancel, tick, replies and file events */
@property(nonatomic,copy) NSUInteger (^changes)(void);   /* how often a connection came or went (TIOOTAFlashLinkChanges): an answer is of one connection */
@property(nonatomic,readonly) TIOInstallerCopy inUse;
@property(nonatomic,readonly) BOOL lapsed;               /* there was an answer and the connection changed since; NO again with the next reading. Ask inUse first */
- (BOOL)read;                                             /* a tap. NO when it may not start: the reader's refusal says why */
- (void)noteGlasses;                                      /* compares with what the glasses say now; sends nothing */
- (void)linkDown;
- (void)lost:(NSString *)glasses;                         /* one pair is gone, others may still be connected; nothing unless it is the pair that was read */
@end
NS_ASSUME_NONNULL_END
