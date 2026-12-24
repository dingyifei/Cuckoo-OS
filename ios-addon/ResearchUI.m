#import "ResearchUI.h"
#import "TIOLanguage.h"
#import "TIODesign.h"
#import "FeatureList.h"
/* Pre-design-system helpers. They only forward to TIODesign so existing call
 * sites keep compiling; new code uses TIODesign directly. */
UIColor *TIOInk(void){return TIODesignColor(TIODesignColorLabel);}
UIColor *TIOPaper(void){return TIODesignColor(TIODesignColorBg);}
UIColor *TIOAccent(void){return TIODesignColor(TIODesignColorAccent);}
static void Pin(UIView *v,UIView *p,CGFloat inset){v.translatesAutoresizingMaskIntoConstraints=NO;[p addSubview:v];[NSLayoutConstraint activateConstraints:@[[v.leadingAnchor constraintEqualToAnchor:p.leadingAnchor constant:inset],[v.trailingAnchor constraintEqualToAnchor:p.trailingAnchor constant:-inset],[v.topAnchor constraintEqualToAnchor:p.topAnchor constant:inset],[v.bottomAnchor constraintEqualToAnchor:p.bottomAnchor constant:-inset]]];}
static void TIOCloseResearchNow(UIViewController *source);
void TIOCloseResearch(UIViewController *source){
 if(!source)return;
 /* Close would drop changes the page on top has not saved (TIOLeaveGuard): it asks first, and the hub closes once the user agrees. */
 UINavigationController *nav=[source isKindOfClass:UINavigationController.class]?(UINavigationController *)source:source.navigationController;
 id top=nav.topViewController;
 if([top conformsToProtocol:@protocol(TIOLeaveGuard)]&&[(id<TIOLeaveGuard>)top confirmLeaving:^{TIOCloseResearchNow(source);}])return;
 TIOCloseResearchNow(source);
}
static void TIOCloseResearchNow(UIViewController *source){
 UIViewController *c=source;
 // A sheet may already be detached when its close action reaches us.
 if(!source.view.window&&source.presentingViewController)c=source.presentingViewController;
 NSMutableSet<NSValue *> *visited=[NSMutableSet new];
 while(c&&c.view.tag!=7920){
  NSValue *identity=[NSValue valueWithNonretainedObject:c];
  if([visited containsObject:identity])break;
  [visited addObject:identity];
  UIViewController *next=nil;
  for(id candidate in @[c.navigationController?:NSNull.null,c.tabBarController?:NSNull.null,
                       c.parentViewController?:NSNull.null,c.presentingViewController?:NSNull.null]){
   if(candidate!=NSNull.null&&candidate!=c&&![visited containsObject:[NSValue valueWithNonretainedObject:candidate]]){next=candidate;break;}
  }
  c=next;
 }
 UIViewController *shell=(c&&c.view.tag==7920)?c:source;
 [shell dismissViewControllerAnimated:YES completion:^{[NSNotificationCenter.defaultCenter postNotificationName:@"TIOResearchClosed" object:nil];}];
}
void TIOStyleResearchCell(UITableViewCell *c){TIODesignStyleRow(c);}
void TIOStyleResearchTable(UITableViewController *c){
 TIODesignStyleTable(c);
}

#include "FeatureComponents.inc"
#import "FocusBridge.h"
#import "focus.h"
#include "FocusUI.inc"

UIViewController *TIOFocusController(void){return [TIOFocus new];}

@interface TIOHubNavigation:UINavigationController<UINavigationControllerDelegate>
@end
@implementation TIOHubNavigation
- (void)viewDidLoad{
 [super viewDidLoad];self.delegate=self;self.view.tintColor=TIOAccent();
 self.navigationBar.prefersLargeTitles=YES;
 NSDictionary *title=@{NSForegroundColorAttributeName:TIOInk(),NSFontAttributeName:TIODesignFontWeight(TIODesignTextStyleHeadline,UIFontWeightMedium)};
 NSDictionary *large=@{NSForegroundColorAttributeName:TIOInk(),NSFontAttributeName:TIODesignFontWeight(TIODesignTextStyleLargeTitle,UIFontWeightBold)};
 UINavigationBarAppearance *a=[UINavigationBarAppearance new];[a configureWithDefaultBackground];
 a.backgroundColor=[TIOPaper() colorWithAlphaComponent:.92];a.shadowColor=UIColor.clearColor;a.titleTextAttributes=title;a.largeTitleTextAttributes=large;
 UINavigationBarAppearance *edge=[UINavigationBarAppearance new];[edge configureWithTransparentBackground];
 edge.shadowColor=UIColor.clearColor;edge.titleTextAttributes=title;edge.largeTitleTextAttributes=large;
 self.navigationBar.standardAppearance=a;self.navigationBar.scrollEdgeAppearance=edge;
}
- (void)closeResearch{TIOCloseResearch(self);}
// Every page: Close in the outer slot, the (i) inward of it, then the page's own buttons, however many it has.
- (void)ensureCloseForController:(UIViewController *)v{
 NSMutableArray<UIBarButtonItem *> *info=[NSMutableArray new],*other=[NSMutableArray new];UIBarButtonItem *close=nil;
 for(UIBarButtonItem *item in v.navigationItem.rightBarButtonItems?:@[]){
  if(item.tag==7921){close=item;continue;}
  if(item.tag==7922)[info addObject:item];else [other addObject:item];
 }
 if(!close){
  close=[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"xmark"] style:UIBarButtonItemStylePlain target:self action:@selector(closeResearch)];
  close.tag=7921;close.accessibilityIdentifier=@"hub-close";
 }
 close.accessibilityLabel=TIOText(@"common.close");
 NSMutableArray<UIBarButtonItem *> *items=[NSMutableArray arrayWithObject:close];
 [items addObjectsFromArray:info];[items addObjectsFromArray:other];
 if(![items isEqualToArray:v.navigationItem.rightBarButtonItems?:@[]])v.navigationItem.rightBarButtonItems=items;
}
- (void)navigationController:(UINavigationController *)n willShowViewController:(UIViewController *)v animated:(BOOL)animated{
 v.view.tintColor=TIOAccent();TIOStyleFeatureSurface(v.view);
 // The hub root has the large title; a sub-page pushes with a standard title unless it asked for the large one itself
 // (the firmware wizard and the caption panels set Always in viewDidLoad, which the line above has already run).
 UINavigationItem *item=v.navigationItem;
 if(v==self.viewControllers.firstObject)item.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeAlways;
 else if(item.largeTitleDisplayMode==UINavigationItemLargeTitleDisplayModeAutomatic)item.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeNever;
 if([v isKindOfClass:UITableViewController.class])TIOStyleResearchTable((UITableViewController *)v);
 [self ensureCloseForController:v];
}
- (void)navigationController:(UINavigationController *)n didShowViewController:(UIViewController *)v animated:(BOOL)animated{
 [self ensureCloseForController:v];
}
- (void)pushViewController:(UIViewController *)v animated:(BOOL)animated{
 if([self.viewControllers containsObject:v]){[self popToViewController:v animated:animated];return;}
 [super pushViewController:v animated:animated];
}
@end

UINavigationController *TIOCreateTurboHub(UIViewController *root){
 NSCAssert(root!=nil,@"Turbo hub requires a root controller");
 TIOHubNavigation *hub=[[TIOHubNavigation alloc]initWithRootViewController:root];
 /* A full-screen presentation takes RayNeo's view out of the window. When the user comes back from another app, RayNeo's app delegate
  * (deferFlutterViewUntilActive) then finds its view without a window, puts a black root controller in its place and gives the old one back
  * once the app is active. iOS ends every presentation of a root that is replaced, so our page was gone. Over the full screen, RayNeo's view
  * keeps its window and it leaves the root alone. Its view goes on as if our pages were not there: it gets no touches, but it isn't told
  * that it is covered either. The hub has to be opaque and to say how the status bar looks, which a full-screen page does by itself. */
 hub.modalPresentationStyle=UIModalPresentationFullScreen;
 if(TIOFeatureOn(TIOFeature_hubOverHost)){
  hub.modalPresentationStyle=UIModalPresentationOverFullScreen;hub.modalPresentationCapturesStatusBarAppearance=YES;
  hub.view.backgroundColor=TIOPaper();hub.view.accessibilityViewIsModal=YES;
 }
 hub.view.tag=7920;
 return hub;
}

UIImage *TIOHubIcon(NSString *symbol,NSInteger section){return TIODesignHubIcon(symbol,section);}

void TIOHubReload(void){
 if(NSThread.isMainThread)[NSNotificationCenter.defaultCenter postNotificationName:@"TIOHubReload" object:nil];
 else dispatch_async(dispatch_get_main_queue(),^{[NSNotificationCenter.defaultCenter postNotificationName:@"TIOHubReload" object:nil];});
}
