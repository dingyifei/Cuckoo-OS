#import <UIKit/UIKit.h>
/* Glasses > Dashboard: arranges the home page of the glasses on this phone and sends it (BoardDraft.h, BoardLink.h). */
UIViewController *TIOBoardController(void);
/* The value of its row on the Glasses page, from what the phone knows; nil for none. Asks the glasses nothing. */
NSString *TIOBoardHubValue(void);
