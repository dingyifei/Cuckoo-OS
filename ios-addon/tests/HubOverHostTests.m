// How our pages are presented over RayNeo's (TIOCreateTurboHub in ResearchUI.m), with the real UIKit (Mac Catalyst). RayNeo's app delegate replaces
// its root controller when the app comes back while its view has no window, and iOS drops our pages with it; so they must not take that view away.
// This reads the settings of the page that the function makes: nothing is presented here, and no window is asked.
#import <UIKit/UIKit.h>
#import "ResearchUI.h"
#import "FeatureList.h"
#import "ProtocolContext.h"
#include <stdio.h>
#include <stdlib.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#__VA_ARGS__);abort();} } while(0)
static BOOL Over;static TIOFeature Asked=TIOFeatureCount;
BOOL TIOFeatureOn(TIOFeature feature){Asked=feature;return Over;}
NSString *TIOProtocolDevice(void){return nil;} id TIOProtocolPlugin(TIOFeature feature){return nil;} NSDictionary *TIOOTAFlashStatus(void){return @{};}   // the Focus page in ResearchUI.m links them
int main(void){@autoreleasepool{
 for(int over=0;over<2;over++){
  Over=over;Asked=TIOFeatureCount;UIViewController *root=[UIViewController new];UINavigationController *hub=TIOCreateTurboHub(root);
  CHECK(Asked==TIOFeature_hubOverHost&&hub.view.tag==7920&&hub.viewControllers.firstObject==root);
  // The switch off: as before, RayNeo's view leaves the window.
  CHECK(hub.modalPresentationStyle==(over?UIModalPresentationOverFullScreen:UIModalPresentationFullScreen));
  if(!over)continue;
  CHECK(hub.modalPresentationCapturesStatusBarAppearance&&hub.view.accessibilityViewIsModal);
  // Nothing of RayNeo's page shows through, in light and in dark.
  for(UIUserInterfaceStyle style=UIUserInterfaceStyleLight;style<=UIUserInterfaceStyleDark;style++){
   CGFloat alpha=0;UIColor *paper=[hub.view.backgroundColor resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:style]];
   CHECK([paper getRed:NULL green:NULL blue:NULL alpha:&alpha]&&alpha==1&&!hub.view.hidden&&hub.view.alpha==1);
  }
 }
 puts("PASS hub over host: the hub is made for over the full screen, opaque, with its own status bar; the switch off is a full-screen page (settings only, nothing presented)");
}return 0;}
