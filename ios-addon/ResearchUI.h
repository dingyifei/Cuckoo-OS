#import <UIKit/UIKit.h>
FOUNDATION_EXPORT UIColor *TIOInk(void);
FOUNDATION_EXPORT UIColor *TIOAccent(void);
FOUNDATION_EXPORT UIColor *TIOPaper(void);
FOUNDATION_EXPORT void TIOStyleResearchTable(UITableViewController *controller);
FOUNDATION_EXPORT void TIOStyleResearchCell(UITableViewCell *cell);
FOUNDATION_EXPORT void TIOCloseResearch(UIViewController *source);
FOUNDATION_EXPORT UINavigationController *TIOCreateTurboHub(UIViewController *root);
FOUNDATION_EXPORT UIImage *TIOHubIcon(NSString *symbol,NSInteger section);
FOUNDATION_EXPORT void TIOHubReload(void);
FOUNDATION_EXPORT UIViewController *TIOFocusController(void);
FOUNDATION_EXPORT void TIOStyleAction(UIButton *button,BOOL primary,BOOL destructive);
FOUNDATION_EXPORT UIView *TIOEmptyState(NSString *symbol,NSString *title,NSString *detail);
