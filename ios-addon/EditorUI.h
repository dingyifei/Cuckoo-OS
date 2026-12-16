#import <UIKit/UIKit.h>
UIViewController *TCEEditorController(void);
#if TIO_UI_PREVIEW
/* Preview-only pages ("draft", "ai", "crop"; "component" is the draft with a component selected, whose
 * properties page preview/Main.m opens) for the screenshot gate. */
UIViewController *TCEPreviewController(NSString *kind);
#endif
