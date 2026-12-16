#import <Foundation/Foundation.h>
/* Takes the file events of a flash dump (FlashDump.h TIOFlashDumpOwnsFile) before Flutter sees them. Any thread. */
BOOL TIOFlashDumpConsumeFile(NSDictionary *event);
BOOL TIOFlashDumpRunning(void);   /* a copy is being made, or the installer mark is being read (InstallerMark.h); main thread */
BOOL TIOFlashDumpConsume(NSDictionary *event);   /* a TDR: reply; main thread */
@class UIViewController;
UIViewController *TIOFlashDumpController(void);
#if TIO_UI_PREVIEW
UIViewController *TIOFlashDumpPreviewController(NSString *fixture);
#endif
