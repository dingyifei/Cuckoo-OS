#import <UIKit/UIKit.h>
FOUNDATION_EXPORT UIColor *TIOInk(void);
FOUNDATION_EXPORT UIColor *TIOAccent(void);
FOUNDATION_EXPORT UIColor *TIOPaper(void);
FOUNDATION_EXPORT void TIOStyleResearchTable(UITableViewController *controller);
FOUNDATION_EXPORT void TIOStyleResearchCell(UITableViewCell *cell);
FOUNDATION_EXPORT void TIOCloseResearch(UIViewController *source);
/* A page with changes it has not saved (Tile order). Before the Turbo hub closes over it, TIOCloseResearch asks it: YES when it
 * asked the user, and it calls leave once they agree; NO lets the hub close at once. */
@protocol TIOLeaveGuard<NSObject>
- (BOOL)confirmLeaving:(void(^)(void))leave;
@end
FOUNDATION_EXPORT UINavigationController *TIOCreateTurboHub(UIViewController *root);
FOUNDATION_EXPORT UIImage *TIOHubIcon(NSString *symbol,NSInteger section);
FOUNDATION_EXPORT void TIOHubReload(void);
/* The one button of a page whose feature needs newer firmware (TIOKitUnavailableView): opens Glasses firmware over page,
 * as its row on the Glasses page does. nil where this host has no such row, so the page shows no button. */
FOUNDATION_EXPORT dispatch_block_t TIOGlassesFirmwareOpener(UIViewController *page);
/* Glasses are connected, but Cuckoo OS hasn't asked them yet (the gate in ProtocolContext.h is closed on them). Never on RayNeo AI 1.0.21. */
FOUNDATION_EXPORT BOOL TIOGlassesUnasked(void);
/* The hub's question to them, over a page that is already open above the hub's (Navigation). Nothing once they have been asked. */
FOUNDATION_EXPORT void TIOAskGlasses(UIViewController *page);
FOUNDATION_EXPORT UIViewController *TIOFocusController(void);
FOUNDATION_EXPORT void TIOStyleAction(UIButton *button,BOOL primary,BOOL destructive);
FOUNDATION_EXPORT UIView *TIOEmptyState(NSString *symbol,NSString *title,NSString *detail);
