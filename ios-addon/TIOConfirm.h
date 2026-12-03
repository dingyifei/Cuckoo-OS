#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT UIViewController *_Nullable TIOTopController(void);
FOUNDATION_EXPORT void TIONotice(UIViewController *_Nullable from, NSString *title, NSString *_Nullable message);
FOUNDATION_EXPORT void TIOConfirm(UIViewController *_Nullable from, NSString *title, NSString *_Nullable message,
                                  NSString *action, BOOL destructive, void(^confirmed)(void));
FOUNDATION_EXPORT void TIOChoose(UIViewController *_Nullable from, NSString *title, NSString *_Nullable message,
                                 NSArray<NSString *> *options, NSInteger selected, NSIndexSet *_Nullable destructive,
                                 void(^chosen)(NSInteger index));
/* The page's (i): a sheet with the body as help text. Paragraphs are apart by a blank line; a paragraph of more than one
 * line whose first line is short and ends without a stop starts with that line as its heading. */
FOUNDATION_EXPORT void TIOAttachInfo(UIViewController *vc, NSString *title, NSString *body);
/* The same help text as a scroll view, for a page that shows it in full (About Turbo). */
FOUNDATION_EXPORT UIScrollView *TIOHelpView(NSString *body);
NS_ASSUME_NONNULL_END
