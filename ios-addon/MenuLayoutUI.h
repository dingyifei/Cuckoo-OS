#import <UIKit/UIKit.h>
#import "MenuLayout.h"
#import "TIOKitModel.h"
/* Glasses › Menu and wheel: the lens preview, the layout, the wheel step (TMG9) and the way to the tile order. */
UIViewController *TIOMenuLayoutController(void);

UIViewController *TIOTileEditorController(void);
/* The Glasses page's Text size row: Small or Medium for RayNeo's pages, stored on the glasses. One setting and one link for all of these. */
extern NSString *const TIOTextSizeDidChangeNotification;   /* main thread: the row shows something else */
void TIOTextSizeRead(void);                                /* asks the glasses, only while their size is not known: for the size, or first for what they can do */
NSString *TIOTextSizeValue(void);
NSString *TIOTextSizeUnavailableReason(void);              /* nil when a size can be chosen */
TIOKitSaveState TIOTextSizeSaveState(void);
void TIOTextSizeRetry(void);
UIViewController *TIOTextSizeChoiceController(void);
#if TIO_UI_PREVIEW
/* The page with canned glasses. fixture: @"tmg8" (TMG8 glasses, carousel stored), @"tmg7" (older glasses, three rows), @"layout-failed" (TMG8 glasses
 * refuse the 2-row layout), @"layout-unread" (nothing reaches the glasses), @"layout-10722" and @"layout-10722-rows" (Strix OS 1.0.7.22, carousel or
 * three rows), @"layout-unknown" (the Strix OS is not known, and the link dropped after the tiles were read), or a wheel step fixture:
 * @"knob-tmg9" (TMG9 glasses, D = 400),
 * @"knob-tmg9-confirmed" (450 saved and read back), @"knob-tmg9-failed" (the glasses refuse the 450), @"knob-tmg9-sending" (450 sent, no answer yet),
 * @"knob-tmg9-left" (450 tapped, the page left before the tap settled and opened again), @"knob-tmg8" (TMG8 glasses, fixed at 300), or a fast
 * turns fixture: @"knob-fast" (Normal read from the glasses), @"knob-fast-saved" (Strong chosen and stored) or @"knob-fast-late" (the first read
 * is not sent, the second one is answered). */
UIViewController *TIOMenuLayoutPreviewController(NSString *fixture);
/* Tile order with canned glasses. fixture: @"" (an order read), @"unread" (the first read fails, then Save is tapped), @"leave" (an edit,
 * then Back), @"restore" (Restore tapped), @"v2" (1.0.6.11 glasses), @"v3" (only the six custom tiles) or @"v4" (the seven with Tuner). */
UIViewController *TIOTileEditorPreviewController(NSString *fixture);
#endif
