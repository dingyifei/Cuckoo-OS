#import <UIKit/UIKit.h>

FOUNDATION_EXPORT UIViewController *TIOExperimentalOTAController(void);
#if TIO_UI_PREVIEW
FOUNDATION_EXPORT void TIOOTAWizardUseFixture(NSString *name);
FOUNDATION_EXPORT void TIOOTAWizardSetFixturePackage(id packageOK);
#endif
