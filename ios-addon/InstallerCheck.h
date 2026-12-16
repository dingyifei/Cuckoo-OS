#import <Foundation/Foundation.h>
#import "InstallerMark.h"
/* The question before RayNeo's 1.0.7.22 goes onto glasses that run 1.0.6.11 (TMG26 reports that version too): which of their two
 * installer copies is in use? Only copy A lets the install be authorized (ExperimentalOTAFlash.m asks here). The firmware page shows the
 * answer and starts the reading, on a tap; the reading itself is InstallerMark.h's.
 *
 * On a host without features (RayNeo AI 1.0.37) this is the only thing of ours, beside Glasses runtime's status question, that sends to
 * the glasses. That opening is this file: out, the reading's own requests and nothing else (TIOInstallerMarkRequest); in, the answers and
 * the file of the session it started; both only while it runs. Main thread, but TIOInstallerCheckConsumeFile. */
NS_ASSUME_NONNULL_BEGIN
TIOInstallerStand TIOInstallerCheckStand(void);
NSString *_Nullable TIOInstallerCheckRefusal(NSString *_Nullable device);   /* the gate's question: nil when the glasses it would authorize have said A */
NSString *TIOInstallerCheckText(void);                       /* what stands under the row, in the UI language */
void TIOInstallerCheckRead(void);                            /* a tap on Read: reads, after asking for the glasses' status if that is not known */
void TIOInstallerCheckStop(void);                            /* a tap on Stop. Either does nothing when the row was drawn before the last change */
void TIOInstallerCheckLook(void);                            /* once a second while the firmware page shows: goes on once the status is there */
BOOL TIOInstallerMarkSend(NSData *carrier);                  /* the reader's way to the glasses, on every host */
BOOL TIOInstallerCheckConsume(NSDictionary *event);          /* a reply, on a host without features. YES: it was the reading's */
BOOL TIOInstallerCheckConsumeFile(NSDictionary *event);      /* any file event of a flash dump, on a host without features: ends here. Any thread */
TIOInstallerMark *TIOInstallerMarkShared(void);              /* the app's one reader; in FlashDumpUI.m */
NS_ASSUME_NONNULL_END
