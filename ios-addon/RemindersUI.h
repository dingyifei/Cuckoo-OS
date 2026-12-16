#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
/* The Reminders page (Glasses > On the glasses): what RemindersPage.h says, drawn with the kit's rows. */
FOUNDATION_EXPORT UIViewController *TIORemindersController(void);
#if TIO_UI_PREVIEW
/* The same page with fixed facts: no EventKit, no settings. */
FOUNDATION_EXPORT UIViewController *TIORemindersPreviewController(NSDictionary *facts);
#endif
NS_ASSUME_NONNULL_END
