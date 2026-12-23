// The titles of pages (TIODesign.m) with the real UIKit (Mac Catalyst): a large title is as large as its line has room for and never cut, and a
// title between bar buttons shrinks before it is cut. A short title keeps the look of its bar.
#import "../TIODesign.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)
static UIFont *Large(UINavigationBarAppearance *a){return a.largeTitleTextAttributes[NSFontAttributeName];}
static CGFloat Width(NSString *title,UIFont *font){return ceil([title sizeWithAttributes:@{NSFontAttributeName:font}].width);}
int main(void){@autoreleasepool{
 UIViewController *root=[UIViewController new],*page=[UIViewController new];UINavigationController *nav=[[UINavigationController alloc]initWithRootViewController:root];
 UINavigationBar *bar=nav.navigationBar;[nav loadViewIfNeeded];[nav pushViewController:page animated:NO];
 UINavigationBarAppearance *edge=[UINavigationBarAppearance new];edge.largeTitleTextAttributes=@{NSForegroundColorAttributeName:UIColor.brownColor};
 edge.titleTextAttributes=@{NSForegroundColorAttributeName:UIColor.purpleColor};bar.scrollEdgeAppearance=edge;
 UIFont *full=TIODesignFontWeight(TIODesignTextStyleLargeTitle,UIFontWeightBold);page.title=@"Glasses firmware";CGFloat whole=Width(page.title,full);
 // Room: the bar without its margins.
 for(NSNumber *part in @[@1.2,@.9,@.7,@.55]){
  CGFloat sides=MAX(bar.layoutMargins.left,TIOSpace4)+MAX(bar.layoutMargins.right,TIOSpace4),room=whole*part.doubleValue;
  bar.frame=CGRectMake(0,0,room+sides,96);TIODesignFitLargeTitle(page);UINavigationItem *item=page.navigationItem;
  if(part.doubleValue>1){CHECK(!item.scrollEdgeAppearance&&!item.standardAppearance);continue;}
  CHECK(item.scrollEdgeAppearance&&item.standardAppearance);
  for(UINavigationBarAppearance *a in @[item.scrollEdgeAppearance,item.standardAppearance]){
   CHECK(Width(page.title,Large(a))<=room&&Large(a).pointSize<full.pointSize);
   CHECK(Width(page.title,[full fontWithSize:Large(a).pointSize+1])>room);   /* no smaller than it has to be */
  }
  CHECK([item.scrollEdgeAppearance.largeTitleTextAttributes[NSForegroundColorAttributeName] isEqual:UIColor.brownColor]);
  CHECK([item.scrollEdgeAppearance.titleTextAttributes[NSForegroundColorAttributeName] isEqual:UIColor.purpleColor]&&![Large(bar.scrollEdgeAppearance) isEqual:Large(item.scrollEdgeAppearance)]);   /* the other pages' bar is as it was */
  UINavigationBarAppearance *was=item.scrollEdgeAppearance;TIODesignFitLargeTitle(page);CHECK(item.scrollEdgeAppearance==was);   /* nothing to do: no new layout */
 }
 page.title=@"\u773c\u955c";TIODesignFitLargeTitle(page);CHECK(!page.navigationItem.scrollEdgeAppearance&&!page.navigationItem.standardAppearance);   /* a shorter title: the bar's look again */
 // The title between bar buttons.
 page.title=@"Dashboard cards";TIODesignFitTitle(page);UILabel *label=(UILabel *)page.navigationItem.titleView;
 CHECK([label isKindOfClass:UILabel.class]&&[label.text isEqual:page.title]&&label.font.pointSize<=UIFont.labelFontSize&&label.adjustsFontSizeToFitWidth&&label.minimumScaleFactor<.81&&label.minimumScaleFactor>0);
 CHECK((label.accessibilityTraits&UIAccessibilityTraitHeader)&&[label.textColor isEqual:TIODesignColor(TIODesignColorLabel)]);
 bar.standardAppearance.titleTextAttributes=@{NSForegroundColorAttributeName:UIColor.purpleColor,NSFontAttributeName:[UIFont systemFontOfSize:40]};
 page.title=@"Cards";TIODesignFitTitle(page);CHECK(page.navigationItem.titleView==label&&[label.text isEqual:@"Cards"]&&label.font.pointSize==UIFont.labelFontSize&&[label.textColor isEqual:UIColor.purpleColor]);
 bar.prefersLargeTitles=YES;root.title=@"Cuckoo";TIODesignFitTitle(root);CHECK(!root.navigationItem.titleView);   /* a first page keeps its large title */
 // A page without a navigation, and one without a title.
 UIViewController *alone=[UIViewController new];TIODesignFitLargeTitle(alone);TIODesignFitTitle(alone);CHECK(!alone.navigationItem.scrollEdgeAppearance);
 printf("title fit: PASS (%u checks)\n",Checks);
}return 0;}
