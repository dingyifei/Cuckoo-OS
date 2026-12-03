#import "NavigationService.h"
#include <assert.h>
// The Position choice the Navigation page plans and starts with: Live until the user picks Simulate, and kept by the
// service's defaults, so a new page (each open builds one) and a new service start from the saved choice. macOS, no
// UIKit; this binary's own defaults domain is cleared before and after. Built with -DTIO_MAPKIT_ENABLED=1
// -DNSHomeDirectory=TIOTestHome.
static NSString *Home;
NSString *NSHomeDirectory(void){assert(Home.length);return Home;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
// NativeNavigationUI.m (UIKit) is not linked: the service's lifecycle marks go nowhere.
void TNVLifecycle(NSString *event){}
void TNVReplayPaused(BOOL paused){}

int main(void){@autoreleasepool{
    Home=NSTemporaryDirectory();NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;NSString *domain=NSProcessInfo.processInfo.processName;
    [defaults removePersistentDomainForName:domain];
    TIONavigationSeams *seams=[TIONavigationSeams new];seams.locator=[CLLocationManager new];
    TIONavigationService *s=[[TIONavigationService alloc]initWithSeams:seams];
    assert(!s.simulationChosen);                                   // nothing saved: Live
    [s attachPage:nil];assert(!s.simulationChosen);                // a new page with no trip forgets the plan, not the choice
    s.simulationChosen=YES;assert(s.simulationChosen);
    [s attachPage:nil];assert(s.simulationChosen);                 // the next open starts from Simulate
    TIONavigationService *later=[[TIONavigationService alloc]initWithSeams:[TIONavigationSeams new]];assert(later.simulationChosen); // kept in the defaults
    later.simulationChosen=NO;assert(!s.simulationChosen&&!later.simulationChosen);
    [defaults removePersistentDomainForName:domain];
    puts("PASS navigation source: Live until Simulate is chosen; the choice outlives the page and the service");
}return 0;}
