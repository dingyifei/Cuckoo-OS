#import <UIKit/UIKit.h>
// Developer > Notification counts: the notification ledger (NotifLedger.h) as a read-only table, its latest eight
// arrivals and Copy counts. The page only reads the ledger: it asks the glasses for nothing and changes nothing.
UIViewController *TIONotifReportController(void);
#if TIO_UI_PREVIEW
void TIONotifReportPreviewFill(void);   // a few made-up arrivals, so the preview can show the filled page
#endif
