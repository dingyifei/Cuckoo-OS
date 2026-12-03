#import <UIKit/UIKit.h>
// Apple Maps navigation page (TIO_MAPKIT_ENABLED builds). A view of TIONavigationService
// (NavigationService.h), which holds the trip and drives the TNV/TNR glasses session
// through the DisplayPhoneUI entry points; leaving the page does not end a trip.
UIViewController *TIOMapKitNavigationController(void);
