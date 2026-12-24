// Glasses > Dashboard with the real UIKit (Mac Catalyst): the first page, Main, the side pages, the block chooser and the picture (BoardUI.m,
// BoardLensView.m), over the real draft store in a folder of the test. The table is driven through its data source and delegate. What it pins:
// - every page and list has its rows and words in both languages, and each row and cell speaks;
// - a change on a page is in the draft at once and changes nothing else; a switch or a choice that is refused changes nothing;
// - a grid that some blocks don't fit in asks first, and after any grid change every list is whole or was counted in the question;
// - pages move by hand and by VoiceOver, across Main, never more than three on a side; delete asks only for a page with blocks;
// - a page, a question or a list of choices that was opened for a draft that somebody else has replaced since does nothing;
// - at the largest text sizes the cells of a page are rows, and the line and the button stand among the rows;
// - at the text sizes below those no word of a block's name is broken in its cell;
// - leaving the page and the background write the draft;
// - with the real link (BoardLink.m) on made-up glasses: opening asks and reads once, nothing is sent without a press, and nothing at all to
//   glasses that take no layout; a press sends once and the rows are off meanwhile; leaving cancels, a swipe back that is let go does not;
//   each question comes once and its answer counts for the glasses it was about; a reset takes the draft only when the glasses confirmed it.
#define TIO_UI_PREVIEW 1
#include <UIKit/UIKit.h>
#include <stdio.h>
#include <stdlib.h>
static NSMutableArray<NSString *> *Told;   /* what VoiceOver was told */
static void Tell(UIAccessibilityNotifications what,id words){(void)what;[Told addObject:[words description]];}
#define UIAccessibilityPostNotification Tell
/* Mac Catalyst draws every text size as the default one, so the text sizes below the accessibility ones are made here. */
#import <dlfcn.h>
#import <objc/runtime.h>
#import "../TIODesign.h"
static double Larger=1;
static UIFont *Enlarged(UIFont *f){return Larger==1?f:[f fontWithSize:f.pointSize*Larger];}
static UIFont *FontNow(TIODesignTextStyle style){return Enlarged(TIODesignFont(style));}
static UIFont *FontFor(TIODesignTextStyle style,UITraitCollection *t){return Enlarged(TIODesignFontForTraits(style,t));}
#define TIODesignFont FontNow
#define TIODesignFontForTraits FontFor
#include "../BoardUI.m"
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)

// ---- What the pages link to
static NSString *AskedTitle,*AskedMessage,*InfoTitle,*InfoBody;static NSArray<NSString *> *AskedOptions;static void(^Answer)(NSInteger);static unsigned Questions;
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){(void)from;(void)destructive;Questions++;AskedTitle=title;AskedMessage=message;AskedOptions=@[action];Answer=^(NSInteger i){(void)i;confirmed();};}
void TIOChoose(UIViewController *from,NSString *title,NSString *message,NSArray<NSString *> *options,NSInteger selected,NSIndexSet *destructive,void(^chosen)(NSInteger)){(void)from;(void)selected;(void)destructive;Questions++;AskedTitle=title;AskedMessage=message;AskedOptions=options;Answer=[chosen copy];}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;InfoTitle=title;InfoBody=body;}
void TIOStyleResearchTable(UITableViewController *c){TIODesignStyleTable(c);}
/* The glasses. Able: what they can do while they are connected. */
static TIOBoardDraft *Drafts;static TIOBoardLink *Link;static TIOBoardToy *Toy;static TIOBoardAbility Able;static TIOBoardWidgetsState Widgets,TodoWidget;static double Time;
static unsigned Asked,FirstAsks,FirmwareOpened;static BOOL Unasked,NoFirmwarePage,Refuses;static TDInstall Install;
NSString *const TIOBoardDidChangeNotification=@"TIOBoardDidChange";
TIOBoardDraft *TIOBoardDraftShared(void){return Drafts;}
TIOBoardLink *TIOBoardLinkShared(void){return Link;}
TIOBoardAbility TIOBoardAbilityNow(void){return Toy.peer?Able:TIOBoardAbilityNotConnected;}
static void Changed(void){[NSNotificationCenter.defaultCenter postNotificationName:TIOBoardDidChangeNotification object:nil];}
BOOL TIOBoardAskGlasses(void){Asked++;Changed();return YES;}
TIOBoardWidgetsState TIOBoardWidgetsNow(void){return Widgets;}
TIOBoardWidgetsState TIOBoardWidgetsTodosNow(void){return TodoWidget;}
TDInstall TDGlassesInstall(void){return Install;}
BOOL TDGlassesRefused(void){return Refuses;}
BOOL TIOGlassesUnasked(void){return Unasked;}
void TIOAskGlasses(UIViewController *page){(void)page;FirstAsks++;}
dispatch_block_t TIOGlassesFirmwareOpener(UIViewController *page){(void)page;return NoFirmwarePage?nil:^{FirmwareOpened++;};}
static void Reply(NSInteger option){CHECK(Answer!=nil);void(^a)(NSInteger)=Answer;Answer=nil;a(option);}

/* A finger's event: there is no UIApplication here to pass it on. */
static void Fire(UIControl *control,UIControlEvents events){
 __block unsigned heard=0;
 [control enumerateEventHandlers:^(UIAction *action,id target,SEL selector,UIControlEvents on,BOOL *stop){
  (void)stop;if(!(on&events))return;
  heard++;if(action)[action performWithSender:control target:nil];else ((void(*)(id,SEL,id))[target methodForSelector:selector])(target,selector,control);
 }];
 CHECK(heard);
}

// ---- The hub's navigation: pages come and go at once
@interface Nav:UINavigationController
@end
@implementation Nav
/* There is no window, so UIKit does not call these; a page's children hear of it as they would from UIKit. */
static void Appear(UIViewController *v){[v loadViewIfNeeded];[v viewWillAppear:NO];for(UIViewController *c in v.childViewControllers)Appear(c);[v viewDidAppear:NO];}
static void Vanish(UIViewController *v){[v viewWillDisappear:NO];for(UIViewController *c in v.childViewControllers)Vanish(c);[v viewDidDisappear:NO];}
- (void)pushViewController:(UIViewController *)v animated:(BOOL)animated{(void)animated;UIViewController *was=self.topViewController;[super pushViewController:v animated:NO];if(was)Vanish(was);Appear(v);}
- (UIViewController *)popViewControllerAnimated:(BOOL)animated{(void)animated;UIViewController *gone=[super popViewControllerAnimated:NO];if(gone){Vanish(gone);Appear(self.topViewController);}return gone;}
- (NSArray<UIViewController *> *)popToViewController:(UIViewController *)v animated:(BOOL)animated{(void)animated;NSArray *gone=[super popToViewController:v animated:NO];if(gone.count){Vanish(gone.lastObject);Appear(v);}return gone;}
@end
/* In memory: the preference folder is the user's. */
@interface Settings:NSUserDefaults
@end
@implementation Settings{NSMutableDictionary *_all;}
- (id)objectForKey:(NSString *)key{return _all[key];}
- (void)setObject:(id)value forKey:(NSString *)key{if(!_all)_all=[NSMutableDictionary new];_all[key]=value;}
@end
/* In the app a pushed page loads at once and appears a moment later, with the next layout. */
static UIViewController *Pushed(UINavigationController *nav,void(^push)(void)){
 __block UIViewController *page=nil;Method m=class_getInstanceMethod(Nav.class,@selector(pushViewController:animated:));
 IMP was=method_setImplementation(m,imp_implementationWithBlock(^(Nav *n,UIViewController *v,BOOL animated){(void)n;(void)animated;page=v;}));push();method_setImplementation(m,was);
 CHECK(page!=nil);(void)nav;[page loadViewIfNeeded];return page;
}
static NSURL *Folder;static NSUserDefaults *Defaults;static TIOBoardHome *Home;static Nav *Hub;
static NSDate *Clock(void){NSDateComponents *c=[NSDateComponents new];c.year=2026;c.month=12;c.day=4;c.hour=13;c.minute=47;return [[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian] dateFromComponents:c];}
/* Another visit to the page. */
static void Visit(void){
 Home=[[TIOBoardHome alloc]initWithDrafts:Drafts link:Link];Home.desk.now=^{return Clock();};Hub=[[Nav alloc]initWithRootViewController:[UIViewController new]];[Hub pushViewController:Home animated:NO];
}
/* The page over a draft (NULL: the built-in layout, never touched). prepare: what the glasses are and hold; without it none are connected. */
static void OpenOn(const TIOBoardLayout *draft,void(^prepare)(void)){
 if([Hub.viewControllers containsObject:Home]){[Hub popToRootViewControllerAnimated:NO];Vanish(Home);}   /* the page of the test before still listens */
 [NSFileManager.defaultManager removeItemAtURL:Folder error:nil];Drafts=[[TIOBoardDraft alloc]initWithFolder:Folder defaults:Defaults];NSString *pair=[NSString stringWithFormat:@"pair-%u",Checks];[Drafts usePair:pair];
 if(draft)[Drafts setDraft:draft];
 Toy=[TIOBoardToy new];Toy.peer=nil;Able=TIOBoardAbilityReady;Widgets=TodoWidget=TIOBoardWidgetsNotKnown;Asked=FirstAsks=FirmwareOpened=Questions=0;Unasked=NoFirmwarePage=Refuses=NO;Install=TDInstallNone;Answer=nil;Told=[NSMutableArray new];
 if(prepare){Toy.peer=pair;prepare();}
 TIOBoardToy *toy=Toy;Link=[[TIOBoardLink alloc]initWithPeer:^{return toy.peer;} allowed:^BOOL{return !Install;} can:^BOOL{return Able==TIOBoardAbilityReady;} clock:^{return Time;} send:^BOOL(NSData *wire){return [toy take:wire];} drafts:Drafts];
 Link.changed=^{Changed();};Visit();
}
static void Open(const TIOBoardLayout *draft){OpenOn(draft,nil);}
/* The answers arrive, up to n of them. */
static void Pump(unsigned n){while(n--&&Toy.answers.count){NSDictionary *a=Toy.answers.firstObject;[Toy.answers removeObjectAtIndex:0];[Link consume:a];}}
static void Settled(void){Pump(99);}
/* Until something that comes a moment later has come; NO after ten seconds. */
static BOOL Comes(BOOL(^what)(void)){NSDate *end=[NSDate dateWithTimeIntervalSinceNow:10];while(!what()&&end.timeIntervalSinceNow>0)[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];return what();}
static TIOBoardLayout Now(void){return Drafts.draft;}
static TIOBoardLayout BuiltIn(void){TIOBoardLayout l;tio_board_default(&l);return l;}
static BOOL Same(TIOBoardLayout a,TIOBoardLayout b){return !memcmp(&a,&b,sizeof a);}

// ---- The page on top as its table sees it
static UITableViewController *Top(void){UIViewController *v=Hub.topViewController;return v==Home?Home.table:(UITableViewController *)v;}
static UITableViewCell *Cell(NSIndexPath *p){UITableViewController *t=Top();return [t tableView:t.tableView cellForRowAtIndexPath:p];}
static NSIndexPath *Find(NSString *key){
 UITableViewController *t=Top();
 for(NSInteger s=0;s<[t numberOfSectionsInTableView:t.tableView];s++)for(NSInteger r=0;r<[t tableView:t.tableView numberOfRowsInSection:s];r++)
  if([Cell(At(r,s)).accessibilityIdentifier isEqual:[@"board-" stringByAppendingString:key]])return At(r,s);
 return nil;
}
static id Row1(UITableViewCell *c){return c.isAccessibilityElement?c:c.accessibilityElements.firstObject;}
static NSString *Label(NSString *key){NSIndexPath *p=Find(key);CHECK(p!=nil);return [Row1(Cell(p)) accessibilityLabel];}
static NSString *Value(NSString *key){NSIndexPath *p=Find(key);CHECK(p!=nil);return [Row1(Cell(p)) accessibilityValue]?:@"";}
static BOOL Off(NSString *key){NSIndexPath *p=Find(key);CHECK(p!=nil);return ([Row1(Cell(p)) accessibilityTraits]&UIAccessibilityTraitNotEnabled)!=0;}
static void Tap(NSString *key){NSIndexPath *p=Find(key);CHECK(p!=nil);UITableViewController *t=Top();CHECK(!Off(key));[t tableView:t.tableView didSelectRowAtIndexPath:p];}
static void Turn(NSString *key,BOOL on){NSIndexPath *p=Find(key);CHECK(p!=nil);UISwitch *s=(UISwitch *)Cell(p).accessoryView;CHECK([s isKindOfClass:UISwitch.class]&&s.on!=on);s.on=on;Fire(s,UIControlEventValueChanged);}
/* The list of choices on top. */
static TIOKitChoiceController *List(void){CHECK([Hub.topViewController isKindOfClass:TIOKitChoiceController.class]);return (TIOKitChoiceController *)Hub.topViewController;}
static NSArray<NSString *> *Titles(void){return [List().model.choices valueForKey:@"title"];}
static void Choose(NSString *title){NSUInteger i=[Titles() indexOfObject:title];CHECK(i!=NSNotFound);TIOKitChoiceController *c=List();[c tableView:c.tableView didSelectRowAtIndexPath:At((NSInteger)i,0)];CHECK(Hub.topViewController!=c);}
static NSString *Footer(NSInteger s){UITableViewController *t=Top();return [t tableView:t.tableView titleForFooterInSection:s];}
static NSString *Header(NSInteger s){UITableViewController *t=Top();return [t tableView:t.tableView titleForHeaderInSection:s];}
static UIView *Named(UIView *v,NSString *name){if([v.accessibilityIdentifier isEqual:name])return v;for(UIView *w in v.subviews){UIView *f=Named(w,name);if(f)return f;}return nil;}
static TIOBoardLensView *Lens(void){return (TIOBoardLensView *)Named(Cell(At(0,0)).contentView,@"board-lens");}
static NSString *Caption(void){return ((UILabel *)Named(Cell(At(0,0)).contentView,@"board-caption")).text;}
/* A cell of a side page, as a finger finds it. */
static TIOBoardCanvasCell *Square(unsigned row,unsigned col){return (TIOBoardCanvasCell *)Named(Cell(Find(@"grid")),[NSString stringWithFormat:@"board-cell-%u-%u",row,col]);}
static void Press(unsigned row,unsigned col){TIOBoardCanvasCell *c=Square(row,col);CHECK(c!=nil);Fire(c,UIControlEventTouchUpInside);CHECK([Hub.topViewController isKindOfClass:TIOBoardChooser.class]);}
static void Back(void){[Hub popViewControllerAnimated:NO];}
static NSArray<UIAccessibilityCustomAction *> *Actions(NSString *key){return [Row1(Cell(Find(key))) accessibilityCustomActions];}
static BOOL Do(NSString *key,NSString *action){for(UIAccessibilityCustomAction *a in Actions(key))if([a.name isEqual:action])return a.actionHandler(a);return NO;}
static NSArray<NSString *> *Keys(void){
 NSMutableArray *all=[NSMutableArray new];UITableViewController *t=Top();
 for(NSInteger s=0;s<[t numberOfSectionsInTableView:t.tableView];s++)for(NSInteger r=0;r<[t tableView:t.tableView numberOfRowsInSection:s];r++)[all addObject:[Cell(At(r,s)).accessibilityIdentifier substringFromIndex:6]];
 return all;
}
/* Every word on the page on top is a word, and each row speaks. */
static void Texts(UIView *v){
 if([v isKindOfClass:UILabel.class]){NSString *t=((UILabel *)v).text;CHECK(![t containsString:@"board."]&&![t containsString:@"%@"]&&![t containsString:@"%l"]&&![t containsString:@"$"]);}
 for(UIView *w in v.subviews)Texts(w);
}
static void Readable(void){
 UITableViewController *t=Top();CHECK(Hub.topViewController.title.length&&![Hub.topViewController.title containsString:@"."]);
 for(NSInteger s=0;s<[t numberOfSectionsInTableView:t.tableView];s++){
  for(NSString *words in @[Header(s)?:@"-",Footer(s)?:@"-"])CHECK(words.length&&![words containsString:@"board."]);
  for(NSInteger r=0;r<[t tableView:t.tableView numberOfRowsInSection:s];r++){
   UITableViewCell *c=Cell(At(r,s));Texts(c);if([Named(c,@"board-lens") isKindOfClass:UIView.class]||[c.accessibilityIdentifier isEqual:@"board-grid"])continue;
   CHECK([[Row1(c) accessibilityLabel] length]);
  }
 }
}

/* The contrast of two colors as WCAG counts it. */
static double Light(UIColor *color,UIUserInterfaceStyle look){
 CGFloat c[4];[[color resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:look]] getRed:c green:c+1 blue:c+2 alpha:c+3];
 double sum=0;for(int i=0;i<3;i++)sum+=(double[]){.2126,.7152,.0722}[i]*(c[i]<=.04045?c[i]/12.92:pow((c[i]+.055)/1.055,2.4));return sum;
}
static double Contrast(UIColor *a,UIColor *b,UIUserInterfaceStyle look){double x=Light(a,look),y=Light(b,look);return (MAX(x,y)+.05)/(MIN(x,y)+.05);}
static void FirstPage(void){
 Open(NULL);
 CHECK([Home.title isEqual:@"Dashboard"]&&[InfoTitle isEqual:@"Dashboard"]&&[InfoBody containsString:@"The ends\n"]&&[InfoBody containsString:@"If there is only one to pick, the click opens it."]);
 CHECK([Keys() isEqual:(@[@"preview",@"page-left-2",@"page-left-1",@"page-main",@"page-right-1",@"page-right-2",@"page-right-3",@"add",@"leftEnd",@"rightEnd",@"hold",@"reset"])]);
 CHECK([Label(@"page-left-2") isEqual:@"Left 2, 2 × 2, 4 blocks"]&&[Value(@"page-left-2") isEqual:@"Quick"]&&[Label(@"page-main") isEqual:@"Main"]&&[Value(@"page-main") isEqual:@"Pixel clock"]);
 CHECK([Label(@"page-right-2") isEqual:@"Right 2, 4 × 2, 8 blocks"]&&[Value(@"page-right-2") isEqual:@""]&&!Off(@"add"));
 CHECK([Header(1) isEqual:@"Pages"]&&!Footer(1)&&[Value(@"leftEnd") isEqual:@"Dimmer"]&&[Value(@"rightEnd") isEqual:@"Brighter"]&&[Value(@"hold") isEqual:@"Back to Main"]);
 // The picture: Main first, then by the pager, a swipe and VoiceOver, never past an end.
 TIOBoardLensView *lens=Lens();UIPageControl *pager=(UIPageControl *)Named(Cell(At(0,0)),@"board-pager");
 /* Each dot is seen on the row, 3 to 1 or better. */
 for(NSNumber *look in @[@(UIUserInterfaceStyleLight),@(UIUserInterfaceStyleDark)])for(UIColor *dot in @[pager.pageIndicatorTintColor,pager.currentPageIndicatorTintColor])CHECK(Contrast(dot,TIODesignColor(TIODesignColorBgRaised),look.integerValue)>=3);
 CHECK(lens.pos==0&&pager.numberOfPages==6&&pager.currentPage==2&&pager.accessibilityElementsHidden&&[Caption() isEqual:@"Main · example data"]);
 CHECK(lens.isAccessibilityElement&&(lens.accessibilityTraits&UIAccessibilityTraitAdjustable)&&[lens.accessibilityLabel isEqual:@"Glasses preview"]&&[lens.accessibilityValue hasPrefix:@"Main, Pixel clock, Bottom, Date, "]);
 [lens accessibilityIncrement];CHECK(lens.pos==1&&pager.currentPage==3&&[Caption() isEqual:@"Right 1 · example data"]&&[lens.accessibilityValue isEqual:@"Right 1, Today, 1 row, 2 columns, To-do list, Schedule"]);
 for(int i=0;i<9;i++)[lens accessibilityIncrement];CHECK(lens.pos==3&&pager.currentPage==5);
 for(int i=0;i<9;i++)[lens accessibilityDecrement];CHECK(lens.pos==-2&&pager.currentPage==0);
 pager.currentPage=4;Fire(pager,UIControlEventValueChanged);CHECK(lens.pos==2&&lens.gestureRecognizers.count==2);
 CHECK(Same(Now(),BuiltIn())&&!Drafts.differs&&!Questions);
 // The language changes with the page open.
 TIOSetUILanguageOverride(@"zh");[NSNotificationCenter.defaultCenter postNotificationName:TIOUILanguageDidChangeNotification object:nil];
 CHECK([Home.title isEqual:@"仪表盘"]&&[Label(@"page-left-1") isEqual:@"左 1, 2 × 4，8 项内容"]&&[Caption() isEqual:@"右 2 · 示例数据"]&&[lens.accessibilityValue hasPrefix:@"右 2"]&&[Header(2) isEqual:@"操作"]);Readable();
 TIOSetUILanguageOverride(@"en");[NSNotificationCenter.defaultCenter postNotificationName:TIOUILanguageDidChangeNotification object:nil];CHECK([Home.title isEqual:@"Dashboard"]);Readable();
}

/* The first minute: another block on Left 1. */
static void SidePage(void){
 Open(NULL);Tap(@"page-left-1");CHECK([Top().title isEqual:@"Left 1"]&&Lens().pos==-1&&!(Lens().accessibilityTraits&UIAccessibilityTraitAdjustable)&&[Caption() isEqual:@"Left 1 · example data"]);
 CHECK([Keys() isEqual:(@[@"preview",@"gridSize",@"name",@"grid",@"delete"])]&&[Value(@"gridSize") isEqual:@"2 × 4"]&&[Value(@"name") isEqual:@"Tools"]&&[Header(2) isEqual:@"Blocks"]);Readable();
 TIOBoardCanvas *canvas=(TIOBoardCanvas *)Square(0,3).superview;CHECK(canvas.accessibilityElements.count==8);
 CHECK([Square(0,3).accessibilityLabel isEqual:@"Row 1, column 4, Prompter"]&&(Square(0,3).accessibilityTraits&UIAccessibilityTraitButton)&&canvas.accessibilityElements[3]==Square(0,3));
 canvas=[TIOBoardCanvas new];CHECK([canvas showPage:&Home.desk.layout->left[1]]&&![canvas showPage:&Home.desk.layout->left[1]]);canvas.frame=CGRectMake(0,0,311,canvas.intrinsicContentSize.height);[canvas layoutIfNeeded];
 for(TIOBoardCanvasCell *c in canvas.accessibilityElements){CHECK(c.frame.size.height>=44&&c.frame.size.width>=60&&CGRectContainsRect(canvas.bounds,CGRectInset(c.frame,.1,.1)));for(TIOBoardCanvasCell *d in canvas.accessibilityElements)CHECK(c==d||!CGRectIntersectsRect(CGRectInset(c.frame,-3,-3),CGRectInset(d.frame,-3,-3)));}
 /* The line around each cell shows on the row in light and in dark. When the appearance changes with the page open it takes the new colour: the old one has contrast enough too, so the colour itself is compared. */
 for(NSNumber *look in @[@(UIUserInterfaceStyleDark),@(UIUserInterfaceStyleLight),@(UIUserInterfaceStyleDark)]){
  canvas.overrideUserInterfaceStyle=look.integerValue;if(@available(iOS 17.0,macCatalyst 17.0,*))[canvas updateTraitsIfNeeded];[canvas layoutIfNeeded];CHECK(canvas.traitCollection.userInterfaceStyle==look.integerValue);
  UIColor *line=[TIODesignColor(TIODesignColorSeparator) resolvedColorWithTraitCollection:canvas.traitCollection];
  for(TIOBoardCanvasCell *c in canvas.accessibilityElements)CHECK(c.layer.borderWidth>=1&&CGColorEqualToColor(c.layer.borderColor,line.CGColor)&&Contrast([UIColor colorWithCGColor:c.layer.borderColor],TIODesignColor(TIODesignColorBgRaised),look.integerValue)>=1.3);
 }
 // The chooser: the glasses' names, what is there now, and what has no room.
 Press(0,3);CHECK([Top().title isEqual:@"Choose a block"]&&Keys().count==1+13+2+8);Readable();
 CHECK([Header(1) isEqual:@"Apps"]&&[Header(2) isEqual:@"Actions"]&&[Header(3) isEqual:@"Information"]);
 CHECK(([Row1(Cell(Find(@"block-9-4"))) accessibilityTraits]&UIAccessibilityTraitSelected)&&[Cell(Find(@"block-9-4")).textLabel.text isEqual:@"Prompter"]&&[Cell(Find(@"block-9-1")).detailTextLabel.text isEqual:@"Starts at once"]);
 for(NSString *app in @[@"block-9-3",@"block-9-10"])CHECK([Cell(Find(app)).detailTextLabel.text isEqual:@"Starts at once"]);CHECK(!Cell(Find(@"block-9-11")).detailTextLabel.text.length);   /* Assist and Lifelog, not Maps */
 CHECK(Off(@"block-5-0")&&[Cell(Find(@"block-5-0")).detailTextLabel.text isEqual:@"Needs 2 × 2 empty cells"]&&!Off(@"block-0-0")&&!Off(@"block-3-0"));
 UITableViewController *chooser=Top();[chooser tableView:chooser.tableView didSelectRowAtIndexPath:Find(@"block-5-0")];CHECK(Hub.topViewController==chooser&&Same(Now(),BuiltIn()));   /* greyed: nothing */
 Tap(@"block-9-9");TIOBoardLayout want=BuiltIn();want.left[1].block[3].arg=TB_APP_TODO;
 CHECK([Top().title isEqual:@"Left 1"]&&Same(Now(),want)&&[Square(0,3).accessibilityLabel isEqual:@"Row 1, column 4, To-do"]&&[Lens().accessibilityValue containsString:@"To-do"]);
 // Empty, then an information block of one cell with its size and, for a clock, its style.
 Press(1,3);Tap(@"block-empty");Press(1,2);Tap(@"block-empty");Press(0,2);Tap(@"block-empty");CHECK([Square(1,3).accessibilityLabel isEqual:@"Row 2, column 4, Empty"]&&Now().left[1].n==5);
 Press(0,2);CHECK(!Find(@"size")&&([Row1(Cell(Find(@"block-empty"))) accessibilityTraits]&UIAccessibilityTraitSelected));Tap(@"block-0-0");
 Press(0,2);CHECK([Value(@"size") isEqual:@"1 × 1"]&&[Value(@"clockStyle") isEqual:@"As Main"]);Readable();
 Tap(@"clockStyle");CHECK([Titles() isEqual:(@[@"As Main",@"Solid",@"Thin",@"Hollow",@"Pixel",@"Segment",@"Dots",@"Analog"])]);
 CHECK(!List().model.choices[7].available&&[List().model.choices[7].detail isEqual:@"Needs a larger block"]&&List().model.choices[2].available&&List().model.current==0);Back();
 Tap(@"size");CHECK([Titles() isEqual:(@[@"1 × 1",@"2 × 1"])]&&[List().model.choices[1].detail isEqual:@"2 rows, 1 column"]&&List().model.current==0);Choose(@"2 × 1");
 CHECK([Value(@"size") isEqual:@"2 × 1"]);Tap(@"clockStyle");Choose(@"Thin");CHECK([Value(@"clockStyle") isEqual:@"Thin"]);Back();
 CHECK([Square(0,2).accessibilityLabel isEqual:@"Rows 1 to 2, column 3, Clock"]&&!Square(1,2)&&[Caption() isEqual:@"Left 1 · example data · clock approximate"]&&Lens().result.clocks==1);
 // The clock's cells count as empty for what comes in its place; two free columns take a list.
 Press(0,3);Tap(@"block-empty");Press(0,2);Tap(@"block-5-0");CHECK([Square(0,2).accessibilityLabel isEqual:@"Rows 1 to 2, columns 3 to 4, To-do list"]&&!Lens().result.clocks);
 // The name, and a grid that shows none.
 Tap(@"name");CHECK(Titles().count==9&&[Titles()[0] isEqual:@"None"]&&List().model.current==1);Choose(@"Work");CHECK([Value(@"name") isEqual:@"Work"]&&Now().left[1].title==TB_TITLE_WORK);
 Back();CHECK(Hub.topViewController==Home&&Lens().pos==-1&&[Value(@"page-left-1") isEqual:@"Work"]&&[Label(@"page-left-1") isEqual:@"Left 1, 2 × 4, 5 blocks"]&&!Questions);
}

/* A block that is made larger, up or to the left, and small again: the chooser stays about it, and another block comes in its place, not beside it. */
static void Resized(void){
 TIOBoardLayout l=BuiltIn();for(unsigned cell=0;cell<4;cell++)CHECK(tio_board_block_remove(&l.left[1],tio_board_block_at(&l.left[1],cell/2,2+cell%2)));
 for(unsigned col=2;col<4;col++){
  NSString *larger=col==2?@"2 × 1":@"1 × 2";Open(&l);Tap(@"page-left-1");Press(1,col);Tap(@"block-0-0");Press(1,col);
  Tap(@"size");Choose(larger);CHECK([Value(@"size") isEqual:larger]);Tap(@"size");Choose(@"1 × 1");CHECK(Find(@"size")&&[Value(@"size") isEqual:@"1 × 1"]&&Find(@"clockStyle"));
  Tap(@"block-3-0");CHECK(Now().left[1].n==5&&Now().left[1].block[4].type==TB_BLK_EVENT);
 }
 // A style that needs a larger block stays chosen when the block gets smaller, and its row says why the glasses draw another one.
 l=BuiltIn();l.left[1]=(TIOBoardPage){.grid=TB_GRID_2X2};Open(&l);Tap(@"page-left-1");Press(0,0);Tap(@"block-0-0");Press(0,0);Tap(@"size");Choose(@"2 × 2");Tap(@"clockStyle");Choose(@"Analog");
 CHECK([Label(@"clockStyle") isEqual:@"Clock style"]&&[Value(@"clockStyle") isEqual:@"Analog"]);Tap(@"size");Choose(@"1 × 1");CHECK([Label(@"clockStyle") isEqual:@"Clock style, Needs a larger block"]&&[Value(@"clockStyle") isEqual:@"Analog"]);
 Tap(@"size");Choose(@"2 × 2");CHECK([Label(@"clockStyle") isEqual:@"Clock style"]&&[Value(@"clockStyle") isEqual:@"Analog"]);
 // "As Main" is Main's style, which can need a larger block too.
 l=BuiltIn();l.clock[0]=TB_STYLE_ANALOGUE;l.left[1]=(TIOBoardPage){.grid=TB_GRID_2X4};Open(&l);Tap(@"page-left-1");Press(0,0);Tap(@"block-0-0");Press(0,0);
 CHECK([Value(@"size") isEqual:@"1 × 1"]&&[Value(@"clockStyle") isEqual:@"As Main"]&&[Label(@"clockStyle") isEqual:@"Clock style, Needs a larger block"]);
 Tap(@"size");Choose(@"2 × 2");CHECK([Value(@"clockStyle") isEqual:@"As Main"]&&[Label(@"clockStyle") isEqual:@"Clock style"]);
}

/* On the narrowest and a common phone, at the default text size and at the two largest ones below the accessibility sizes, no word of a block's
 * name is broken and no name is cut off, and none is smaller than 12 pt. A shorter name stands in for a long one only where that has no room, and
 * VoiceOver says the long one. */
static void Names(void){
 static const double sizes[]={1,15.9/13,17.3/13};static const int widths[]={311,338};
 for(int zh=0;zh<2;zh++){
  TIOSetUILanguageOverride(zh?@"zh":@"en");
  for(unsigned s=0;s<3;s++)for(unsigned w=0;w<2;w++)for(unsigned grid=0;grid<TB_GRID_COUNT;grid++)for(unsigned type=0;type<=TB_BLK_ACTION;type++)for(unsigned arg=0;arg<=TB_APP_LIST;arg++){
   if(!TIOBoardBlockName(type,arg).length||(tio_board_is_info(type)&&arg))continue;
   TIOBoardPage page={.grid=(uint8_t)grid};if(!tio_board_choose(&page,0,0,type,arg))continue;
   Larger=sizes[s];TIOBoardCanvas *canvas=[TIOBoardCanvas new];[canvas showPage:&page];canvas.frame=CGRectMake(0,0,widths[w],canvas.intrinsicContentSize.height);[canvas layoutIfNeeded];
   TIOBoardCanvasCell *cell=canvas.accessibilityElements.firstObject;UILabel *name=cell.subviews.firstObject;[cell layoutIfNeeded];NSString *whole=TIOBoardBlockName(type,arg);BOOL fits=YES;
   for(NSString *word in [whole componentsSeparatedByString:@" "])if([word sizeWithAttributes:@{NSFontAttributeName:FontNow(TIODesignTextStyleFootnote)}].width>name.bounds.size.width)fits=NO;
   CHECK([name.text isEqual:fits||type!=TB_BLK_COUNT||zh?whole:@"Alerts"]&&[cell.accessibilityLabel hasSuffix:whole]);
   NSDictionary *font=@{NSFontAttributeName:name.font};CGSize room=name.bounds.size;
   for(NSString *word in [name.text componentsSeparatedByString:@" "])if([word sizeWithAttributes:font].width>room.width){fprintf(stderr,"%s: %.1f in %.1f, grid %u, %d pt wide, text %.1f\n",word.UTF8String,[word sizeWithAttributes:font].width,room.width,grid,widths[w],13*Larger);CHECK(NO);}
   CGFloat high=[name.text boundingRectWithSize:CGSizeMake(room.width,CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:font context:nil].size.height;CHECK(high<=3*name.font.lineHeight+1&&high<=cell.bounds.size.height);
   if(name.font.pointSize<12)fprintf(stderr,"%s: %.1f pt, grid %u, %d pt wide\n",name.text.UTF8String,name.font.pointSize,grid,widths[w]);CHECK(name.font.pointSize>=12&&name.font.pointSize<=13*Larger+.1);
  }
 }
 TIOSetUILanguageOverride(@"en");
 // The built-in Left 1: larger text stays larger, and a name that fits keeps the full size. With the page open the names follow the text size.
 TIOBoardLayout l=BuiltIn();TIOBoardCanvas *canvas=[TIOBoardCanvas new];canvas.frame=CGRectMake(0,0,311,200);
 for(int large=0;large<3;large++){
  Larger=large==1?sizes[2]:1;[canvas showPage:&l.left[1]];[canvas traitCollectionDidChange:nil];[canvas layoutIfNeeded];
  for(TIOBoardCanvasCell *c in canvas.accessibilityElements){UILabel *name=c.subviews.firstObject;CGFloat pt=name.font.pointSize;CHECK(large==1?pt>13&&pt<17.4:pt==13);if([name.text isEqual:@"Focus"])CHECK(fabs(pt-13*Larger)<.01);}
 }
 Larger=1;
}

/* Every list of the new page is whole, or the question counted it. */
static unsigned Lists(TIOBoardPage p,BOOL *whole){
 unsigned n=0;*whole=YES;
 for(int i=0;i<p.n;i++)if(p.block[i].type==TB_BLK_TODO_LIST||p.block[i].type==TB_BLK_SCHED_LIST){TBRect r;n++;CHECK(tb_span(p.grid,p.block[i].row,p.block[i].col,p.block[i].rows,p.block[i].cols,&r));if(r.h<TIO_BOARD_LIST_H)*whole=NO;}
 return n;
}
static void Grid(void){
 static const char *const names[]={"1 × 2","2 × 1","2 × 2","2 × 4","4 × 2","3 × 3","4 × 4"};
 Open(NULL);Tap(@"page-left-1");Tap(@"gridSize");CHECK(Titles().count==7&&List().model.current==3&&[List().model.choices[4].detail isEqual:@"4 rows, 2 columns, no name or time"]);
 // Four of eight go: asked, and Cancel leaves all as it was.
 Choose(@"2 × 2");CHECK(Questions==1&&[AskedTitle isEqual:@"Change to a 2\u00a0×\u00a02 grid?"]&&[AskedMessage isEqual:@"4 blocks don't fit and are removed."]&&[AskedOptions isEqual:@[@"Change grid"]]&&Same(Now(),BuiltIn()));
 Reply(0);CHECK(Now().left[1].grid==TB_GRID_2X2&&Now().left[1].n==4&&[Value(@"gridSize") isEqual:@"2 × 2"]&&((TIOBoardCanvas *)Square(0,0).superview).accessibilityElements.count==4);
 Tap(@"gridSize");Choose(@"4 × 2");CHECK(Questions==1&&Now().left[1].grid==TB_GRID_4X2&&Off(@"name")&&[Value(@"name") isEqual:@"Not shown in this grid"]);Readable();   /* all fit: no question */
 // A list that covers two columns takes one, so the tiles beside it stay and nothing is asked.
 TIOBoardLayout full=BuiltIn();TIOBoardPage *side=&full.right[0];memset(side->block,0,sizeof side->block);side->grid=TB_GRID_2X4;side->n=3;side->block[0]=(TBBlock){TB_BLK_TODO_LIST,0,0,2,2,0};side->block[1]=(TBBlock){TB_BLK_SHORTCUT,0,2,1,1,TB_APP_RECORDER};side->block[2]=(TBBlock){TB_BLK_SHORTCUT,1,2,1,1,TB_APP_CAPTIONS};
 Open(&full);Tap(@"page-right-1");Tap(@"gridSize");Choose(@"2 × 2");CHECK(!Questions&&Now().right[0].grid==TB_GRID_2X2&&Now().right[0].n==3);
 // A page with two lists to every grid.
 for(unsigned from=0;from<TB_GRID_COUNT;from++)for(unsigned to=0;to<TB_GRID_COUNT;to++){
  TIOBoardLayout l=BuiltIn();TIOBoardPage start;CHECK(!tio_board_regrid(&l.right[0],from,&start)||start.n<2);l.right[0]=start;
  Open(&l);Tap(@"page-right-1");Tap(@"gridSize");if(from==to){Back();continue;}
  Choose(@(names[to]));BOOL whole;
  if(Questions){CHECK([AskedMessage isEqual:@"1 block doesn't fit and is removed."]&&Same(Now(),l));Reply(0);}
  CHECK(Now().right[0].grid==to&&Now().right[0].n==start.n-Questions);
  CHECK(Lists(Now().right[0],&whole)+Questions==start.n&&whole);
 }
 // A list that a layout from elsewhere has made too low: whole again, or counted.
 TIOBoardLayout l=BuiltIn();l.right[0].grid=TB_GRID_4X4;l.right[0].n=1;l.right[0].block[0]=(TBBlock){TB_BLK_TODO_LIST,0,0,3,2,0};memset(&l.right[0].block[1],0,sizeof l.right[0].block[1]);
 for(unsigned to=0;to<TB_GRID_COUNT;to++){Open(&l);Tap(@"page-right-1");CHECK(Same(Now(),l));if(to==TB_GRID_4X4)continue;Tap(@"gridSize");Choose(@(names[to]));if(Questions)Reply(0);BOOL whole;CHECK(Lists(Now().right[0],&whole)+Questions==1&&whole);}
}

static void Main(void){
 Open(NULL);Tap(@"page-main");CHECK([Top().title isEqual:@"Main"]&&[Header(1) isEqual:@"Clock"]&&[Header(2) isEqual:@"Shown when there is something"]);Readable();
 CHECK([Keys() isEqual:(@[@"preview",@"clock",@"style",@"size",@"position",@"24h",@"item-1",@"item-2",@"item-4",@"item-8",@"item-16",@"item-32",@"item-512",@"item-256",@"item-1024",@"countdown"])]);
 CHECK([Label(@"24h") isEqual:@"24-hour time, Main's clock and the clock blocks. Other times stay in 24 hours."]);
 CHECK([Label(@"item-2") isEqual:@"Battery, Always shown at or below 20%"]&&[Value(@"countdown") isEqual:@"15 min"]&&[Value(@"style") isEqual:@"Pixel"]&&[Value(@"size") isEqual:@"Large"]&&[Value(@"position") isEqual:@"Bottom"]);
 TIOBoardLayout want=BuiltIn();
 Turn(@"item-8",NO);want.items&=(uint16_t)~TB_ITEM_TODO;CHECK(Same(Now(),want));Turn(@"item-512",YES);want.items|=TB_ITEM_PLAY;CHECK(Same(Now(),want));
 Turn(@"24h",NO);want.clock[3]|=TB_FMT_12H;CHECK(Same(Now(),want));
 CHECK([Label(@"countdown") hasPrefix:@"Event countdown"]);Tap(@"countdown");CHECK([Titles() isEqual:(@[@"Off",@"5 min",@"15 min",@"30 min"])]&&List().model.current==2);Choose(@"Off");want.items&=(uint16_t)~TB_ITEM_SOON;CHECK(Same(Now(),want)&&[Value(@"countdown") isEqual:@"Off"]);
 // A size that another style or place can't take changes with it, and the row says so until a size is chosen.
 Tap(@"size");CHECK([Titles() isEqual:(@[@"Medium",@"Large",@"Extra large"])]&&List().model.current==1);Choose(@"Extra large");CHECK([Value(@"size") isEqual:@"Extra large"]&&[Label(@"size") isEqual:@"Size"]);
 Tap(@"position");CHECK(Titles().count==8);Choose(@"Left");CHECK([Value(@"size") isEqual:@"Large"]&&[Label(@"size") isEqual:@"Size, Changed to fit"]);
 Tap(@"size");CHECK(!List().model.choices[2].available&&[List().model.choices[2].detail isEqual:@"Too wide for this position"]);Choose(@"Medium");CHECK([Label(@"size") isEqual:@"Size"]);
 Tap(@"style");CHECK([Titles() isEqual:(@[@"Pixel",@"Solid",@"Thin",@"Hollow",@"Segment",@"Dots",@"Analog"])]&&List().model.current==0);Choose(@"Hollow");
 CHECK([Value(@"size") isEqual:@"Large"]&&[Label(@"size") isEqual:@"Size, Changed to fit"]&&[Caption() hasSuffix:@"clock approximate"]);
 Tap(@"size");CHECK(!List().model.choices[0].available&&[List().model.choices[0].detail isEqual:@"Not in this style"]);Back();
 Back();Tap(@"page-main");CHECK([Label(@"size") isEqual:@"Size"]);   /* left and opened again */
 // At the top the style and the size rest.
 want=Now();Tap(@"position");Choose(@"Top, small");want.clock[2]=TB_POS_TOP;CHECK(Same(Now(),want)&&Off(@"style")&&[Value(@"style") isEqual:@"Set by position"]&&Off(@"size")&&!Off(@"position"));
 // No clock, no rows for it; but the clocks on the side pages follow 24-hour time, too.
 Turn(@"clock",NO);want.items|=TB_ITEM_CLOCK_HIDDEN;CHECK(Same(Now(),want)&&!Find(@"style")&&!Find(@"size")&&!Find(@"position")&&[Lens().accessibilityValue hasPrefix:@"Main, No clock"]);
 CHECK(Find(@"24h")&&[Value(@"24h") isEqual:@"Off"]);Turn(@"24h",YES);want.clock[3]&=(uint8_t)~TB_FMT_12H;CHECK(Same(Now(),want));Back();CHECK([Value(@"page-main") isEqual:@"No clock"]);
 // The example changes the picture and nothing else; what it has no room for says so.
 Open(NULL);Tap(@"page-main");UISegmentedControl *scene=(UISegmentedControl *)Named(Cell(At(0,0)),@"board-example");CHECK(scene.numberOfSegments==3&&[Label(@"item-16") isEqual:@"Next turn"]);
 uint16_t idle=Lens().result.shown;scene.selectedSegmentIndex=1;Fire(scene,UIControlEventValueChanged);CHECK(Lens().result.shown!=idle&&Same(Now(),BuiltIn()));
 Turn(@"item-512",YES);Turn(@"item-1024",YES);unsigned without=TIOBoardItemsWithoutRoom(Lens().result.shown,Lens().result.wanted);CHECK(without);
 static const unsigned items[]={TB_ITEM_BATTERY,TB_ITEM_EVENT,TB_ITEM_TODO,TB_ITEM_TURN,TB_ITEM_TIMER,TB_ITEM_REC,TB_ITEM_PLAY,TB_ITEM_WEATHER};
 for(unsigned i=0;i<8;i++)CHECK([Label([NSString stringWithFormat:@"item-%u",items[i]]) hasSuffix:@"No room in this example"]==((without&items[i])!=0));
 CHECK([Label(@"countdown") hasSuffix:@"No room in this example"]==((without&TB_ITEM_SOON)!=0));Readable();
 // The date that another setting hides is off, and on again with one tap; a countdown that the list does not have shows its minutes.
 TIOBoardLayout l=BuiltIn();l.clock[3]|=TB_FMT_NO_DATE;l.soon=10;Open(&l);Tap(@"page-main");CHECK([Value(@"item-1") isEqual:@"Off"]&&[Value(@"countdown") isEqual:@"10 min"]);Tap(@"countdown");CHECK(List().model.current==-1);Back();
 Turn(@"item-1",YES);l.clock[3]&=(uint8_t)~TB_FMT_NO_DATE;CHECK(Same(Now(),l));
}

static void Controls(void){
 Open(NULL);TIOBoardLayout want=BuiltIn();
 Tap(@"leftEnd");CHECK(Titles().count==TIO_BOARD_ENDS&&[List().title isEqual:@"Left end"]&&List().model.current==2&&[List().model.choices[4].title isEqual:@"Recorder"]&&[List().model.choices[4].detail isEqual:@"Starts with a click"]);
 Choose(@"Recorder");want.beyond_l[0]=TB_BEYOND_APP;want.beyond_l[1]=TB_APP_RECORDER;CHECK(Same(Now(),want)&&[Value(@"leftEnd") isEqual:@"Recorder"]&&[Value(@"rightEnd") isEqual:@"Brighter"]);
 Tap(@"rightEnd");CHECK([List().title isEqual:@"Right end"]);Choose(@"Nothing");want.beyond_r[0]=0;CHECK(Same(Now(),want));
 Tap(@"hold");CHECK([Titles() isEqual:(@[@"Back to Main",@"Last app"])]&&[List().model.choices[1].detail isEqual:@"Not Recorder, Captions, Assist or Lifelog"]);Choose(@"Last app");want.flags|=TB_FLAG_HOLD_APP;CHECK(Same(Now(),want)&&[Value(@"hold") isEqual:@"Last app"]);
 // Parts that these pages don't have rows for stay, and the page says so.
 TIOBoardLayout l=BuiltIn();l.beyond_r[0]=TB_BEYOND_DIAL;l.n2=1;l.layer2[0].grid=TB_GRID_2X2;l.flags|=TB_FLAG_LAYER2;
 Open(&l);CHECK([Value(@"rightEnd") isEqual:@"Brightness"]&&[Footer(1) isEqual:TIOText(@"board.kept")]&&[Value(@"click") isEqual:@"More pages"]);
 Tap(@"rightEnd");CHECK(List().model.current==-1);Back();Tap(@"click");CHECK([Titles() isEqual:(@[@"App list",@"More pages"])]&&List().model.current==1);Choose(@"App list");l.flags&=(uint8_t)~TB_FLAG_LAYER2;CHECK(Same(Now(),l)&&[Value(@"click") isEqual:@"App list"]);
 // A Main arranged by hand is shown and not opened.
 l=BuiltIn();l.main_mode=1;l.main_page=l.left[1];Open(&l);CHECK(Off(@"page-main")&&[Value(@"page-main") isEqual:@"Can't be changed here"]&&[Lens().accessibilityValue hasPrefix:@"Main, Tools"]&&Footer(1));Readable();
 // Events that the glasses don't pass on, only when the layout shows some and it is known.
 Open(NULL);CHECK(!Footer(1));Widgets=TIOBoardWidgetsPresent;Changed();CHECK(!Footer(1));Widgets=TIOBoardWidgetsAbsent;Changed();CHECK([Footer(1) isEqual:TIOText(@"board.schedule")]);
 // To-dos the same way, alone and with the events; not for a layout that shows none.
 TodoWidget=TIOBoardWidgetsAbsent;Changed();CHECK([Footer(1) isEqual:([NSString stringWithFormat:@"%@\n%@",TIOText(@"board.schedule"),TIOText(@"board.todos")])]);
 Widgets=TIOBoardWidgetsPresent;Changed();CHECK([Footer(1) isEqual:TIOText(@"board.todos")]);TodoWidget=TIOBoardWidgetsPresent;Changed();CHECK(!Footer(1));
 l=BuiltIn();l.items&=(uint16_t)~TB_ITEM_TODO;while(l.nr)tio_board_page_remove(&l,TIO_SIDE_RIGHT,0);Open(&l);TodoWidget=TIOBoardWidgetsAbsent;Changed();CHECK(!Footer(1));
}

static NSIndexPath *Target(NSInteger from,NSInteger row,NSInteger section){UITableViewController *t=Top();return [t tableView:t.tableView targetIndexPathForMoveFromRowAtIndexPath:At(from,Home.table.pagesGroup) toProposedIndexPath:At(row,section)];}
static void Drop(NSInteger from,NSInteger to){UITableViewController *t=Top();[t tableView:t.tableView moveRowAtIndexPath:At(from,Home.table.pagesGroup) toIndexPath:At(to,Home.table.pagesGroup)];[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];}
static void Pages(void){
 // Quick, Tools | Main | Today, 4 x 2, Apps
 Open(NULL);TIOBoardLayout was=BuiltIn();UITableViewController *t=Top();
 UIBarButtonItem *edit=Home.navigationItem.rightBarButtonItems.lastObject;CHECK([edit.accessibilityIdentifier isEqual:@"board-edit"]&&[edit.title isEqual:@"Edit"]);
 [Home toggleEdit];CHECK(t.tableView.editing&&[edit.title isEqual:@"Done"]&&!t.tableView.allowsSelectionDuringEditing);
 for(NSInteger r=0;r<8;r++)CHECK([t tableView:t.tableView canMoveRowAtIndexPath:At(r,1)]==(r!=2&&r<6)&&[t tableView:t.tableView canEditRowAtIndexPath:At(r,1)]==(r!=2&&r<6));
 CHECK(![t tableView:t.tableView canMoveRowAtIndexPath:At(0,2)]&&![t tableView:t.tableView canEditRowAtIndexPath:At(0,0)]);
 // Within a side anywhere; onto a full side nowhere; above Add page and inside the group always.
 CHECK([Target(0,1,1) isEqual:At(1,1)]&&[Target(0,2,1) isEqual:At(0,1)]&&[Target(0,5,1) isEqual:At(0,1)]&&[Target(5,3,1) isEqual:At(3,1)]&&[Target(3,6,1) isEqual:At(5,1)]&&[Target(3,1,2) isEqual:At(5,1)]&&[Target(5,0,0) isEqual:At(0,1)]&&[Target(3,2,1) isEqual:At(2,1)]);
 Drop(5,0);CHECK(Now().nl==3&&Now().nr==2&&Now().left[0].title==TB_TITLE_APPS&&Now().left[1].title==TB_TITLE_QUICK&&Now().right[1].grid==TB_GRID_4X2&&[Value(@"page-left-3") isEqual:@"Apps"]);
 CHECK([Target(5,0,1) isEqual:At(5,1)]&&[Target(4,1,1) isEqual:At(4,1)]&&[Target(4,3,1) isEqual:At(4,1)]);   /* now the left side is full */
 Drop(2,3);CHECK(Now().nl==2&&Now().nr==3&&Now().right[0].title==TB_TITLE_TOOLS&&Now().right[1].title==TB_TITLE_TODAY);Drop(3,2);Drop(0,5);CHECK(Same(Now(),was));
 // Delete: a page with blocks asks, with its number; an empty one doesn't.
 [t tableView:t.tableView commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:At(0,1)];
 CHECK(Questions==1&&[AskedTitle isEqual:@"Delete Left 2?"]&&[AskedMessage isEqual:@"Its 4 blocks are removed."]&&[AskedOptions isEqual:@[@"Delete page"]]&&Same(Now(),was));Reply(0);
 CHECK(Now().nl==1&&Now().left[0].title==TB_TITLE_TOOLS&&!Find(@"page-left-2")&&[Value(@"page-left-1") isEqual:@"Tools"]);[Home toggleEdit];CHECK(!t.tableView.editing);
}
static void AddAndMove(void){
 // One side has room: no question. The new page is empty, at the outer end, and opens.
 Open(NULL);Tap(@"add");CHECK(!Questions&&Now().nl==3&&[Top().title isEqual:@"Left 3"]&&Now().left[0].n==0&&Now().left[0].grid==TB_GRID_2X4&&Now().left[0].title==0&&Now().left[1].title==TB_TITLE_QUICK);
 CHECK([Square(0,0).accessibilityLabel isEqual:@"Row 1, column 1, Empty"]&&[Value(@"name") isEqual:@"None"]);Tap(@"delete");CHECK(!Questions&&Hub.topViewController==Home&&Now().nl==2&&Same(Now(),BuiltIn()));
 Tap(@"add");Back();CHECK(Lens().pos==-3&&Off(@"add")&&[Value(@"add") isEqual:@"3 on each side"]&&[Label(@"page-left-3") isEqual:@"Left 3, 2 × 4, empty"]);
 // Both sides have room: asked.
 TIOBoardLayout l=BuiltIn();CHECK(tio_board_page_remove(&l,TIO_SIDE_RIGHT,2));Open(&l);Tap(@"add");CHECK(Questions==1&&[AskedTitle isEqual:@"Add a page"]&&[AskedOptions isEqual:(@[@"Left of Main",@"Right of Main"])]&&Same(Now(),l));Reply(1);CHECK(Now().nr==3&&[Top().title isEqual:@"Right 3"]&&Now().right[2].n==0);
 // VoiceOver: a row moves its page by a step, across Main, and leaves out what can't be done.
 Open(&l);CHECK([[Actions(@"page-left-2") valueForKey:@"name"] isEqual:(@[@"Move right",@"Delete page"])]&&[[Actions(@"page-left-1") valueForKey:@"name"] isEqual:(@[@"Move left",@"Move right",@"Delete page"])]&&!Actions(@"page-main").count&&!Actions(@"add").count);
 CHECK(Do(@"page-left-1",@"Move right")&&Now().nl==1&&Now().nr==3&&[Value(@"page-right-1") isEqual:@"Tools"]&&[[Actions(@"page-left-1") valueForKey:@"name"] isEqual:@[@"Delete page"]]);
 CHECK([Told isEqual:@[@"Right 1"]]);   /* where the page is now */
 CHECK(Do(@"page-right-1",@"Move left")&&Same(Now(),l)&&[Told isEqual:(@[@"Right 1",@"Left 1"])]);CHECK(!Do(@"page-left-2",@"Move left")&&Told.count==2);
CHECK(Do(@"page-left-2",@"Delete page")&&Questions==1);Reply(0);CHECK(Now().nl==1);
 // A cell that becomes another row does not keep them.
 UITableViewCell *cell=[UITableViewCell new];TIOKitValueRow(cell,@"a",nil);TIOKitRowSetActions(cell,Actions(@"page-left-1"));CHECK([Row1(cell) accessibilityCustomActions].count);TIOKitActionRow(cell,@"b");CHECK(![Row1(cell) accessibilityCustomActions].count);
 // The last side page: no Edit button, one page in the picture.
 l=BuiltIn();while(l.nl)tio_board_page_remove(&l,TIO_SIDE_LEFT,0);while(l.nr>1)tio_board_page_remove(&l,TIO_SIDE_RIGHT,1);Open(&l);[Home toggleEdit];Do(@"page-right-1",@"Delete page");Reply(0);
 CHECK(!Home.navigationItem.rightBarButtonItems.count&&!Home.editing&&Lens().pos==0&&((UIPageControl *)Named(Cell(At(0,0)),@"board-pager")).numberOfPages==1);
 Tap(@"page-main");Back();Tap(@"add");Reply(0);Back();CHECK(Home.navigationItem.rightBarButtonItems.count==1);
 // From a side page's own page.
 Open(NULL);Tap(@"page-right-1");Tap(@"delete");CHECK([AskedTitle isEqual:@"Delete Right 1?"]&&[Top().title isEqual:@"Right 1"]);Reply(0);CHECK(Hub.topViewController==Home&&Now().nr==2&&Now().right[0].grid==TB_GRID_4X2);
}

/* Another layout takes the draft's place, as a reading or another pair of glasses does. */
static TIOBoardLayout Replaced(void){TIOBoardLayout l=BuiltIn();l.soon=30;while(l.nl)tio_board_page_remove(&l,TIO_SIDE_LEFT,0);[Drafts setDraft:&l];return l;}
static void SomebodyElse(void){
 TIOBoardLayout l;
 // A switch on a page that is about the old one, a cell, a list of choices, the grid.
 Open(NULL);Tap(@"page-main");UISwitch *old=(UISwitch *)Cell(Find(@"item-8")).accessoryView;l=Replaced();old.on=NO;Fire(old,UIControlEventValueChanged);CHECK(Same(Now(),l)&&Hub.topViewController==Home&&!Find(@"page-left-1")&&[Value(@"page-main") isEqual:@"Pixel clock"]);
 Open(NULL);Tap(@"page-left-1");Press(0,0);TIOBoardChooser *chooser=(TIOBoardChooser *)Top();NSIndexPath *p=Find(@"block-9-9");l=Replaced();[chooser tableView:chooser.tableView didSelectRowAtIndexPath:p];CHECK(Same(Now(),l)&&Hub.topViewController==Home);
 Open(NULL);Tap(@"hold");l=Replaced();Choose(@"Last app");CHECK(Same(Now(),l)&&[Value(@"hold") isEqual:@"Back to Main"]);
 Open(NULL);Tap(@"page-left-1");Tap(@"gridSize");l=Replaced();Choose(@"2 × 2");CHECK(Same(Now(),l)&&!Questions&&Hub.topViewController==Home);
 // Questions that were open meanwhile, also when the page has seen the new draft before the answer comes.
 for(int seen=0;seen<2;seen++){
  Open(NULL);Tap(@"page-left-1");Tap(@"gridSize");Choose(@"2 × 2");CHECK(Questions==1);l=Replaced();if(seen)[Home.desk stands:0];Reply(0);CHECK(Same(Now(),l)&&Hub.topViewController==Home);
  Open(NULL);Tap(@"page-right-1");Tap(@"delete");l=Replaced();if(seen)[Home.desk stands:0];Reply(0);CHECK(Same(Now(),l)&&Hub.topViewController==Home);
  Open(NULL);Do(@"page-right-1",@"Delete page");l=Replaced();if(seen)[Home.desk stands:0];Reply(0);CHECK(Same(Now(),l));
  Open(NULL);Tap(@"hold");Choose(@"Last app");Tap(@"undo");l=Replaced();if(seen)[Home.desk stands:0];Reply(0);CHECK(Same(Now(),l));
  l=BuiltIn();tio_board_page_remove(&l,TIO_SIDE_RIGHT,2);Open(&l);Tap(@"add");l=Replaced();if(seen)[Home.desk stands:0];Reply(1);CHECK(Same(Now(),l)&&Hub.topViewController==Home);
 }
 // The edit mode ends with the old draft.
 Open(NULL);[Home toggleEdit];Replaced();[Home.desk stands:0];CHECK(!Home.editing&&!Home.table.tableView.editing);
}

/* The draft is replaced after a page has loaded and before it appears: it keeps the rows that it had, for UIKit counts them before it asks for them,
 * does nothing any more, and leaves. */
static void ReplacedOnTheWay(void){
 for(int kind=0;kind<3;kind++){
  Open(NULL);if(kind==2)Tap(@"page-left-1");__block UIViewController *under=Hub.topViewController;
  TIOBoardList *page=(TIOBoardList *)Pushed(Hub,^{if(kind==0)[Home.table openMain];else if(kind==1)[Home.table openSide:TIO_SIDE_LEFT index:1];else [(TIOBoardSideEditor *)under openRow:0 col:0];});
  UITableView *t=page.tableView;page.view.frame=CGRectMake(0,0,390,800);NSInteger sections=[t numberOfSections];NSUInteger drawn=page.drawn.count;CHECK(sections>1&&drawn==(NSUInteger)sections);
  TIOBoardLayout l=Replaced();[Home.desk stands:0];CHECK(Hub.topViewController==Home);
  [page viewWillAppear:YES];CHECK(page.drawn.count==drawn&&[t numberOfSections]==sections);[t layoutIfNeeded];
  /* The pop came while UIKit was still pushing: the page is there after all. */
  [Hub pushViewController:page animated:NO];CHECK(Hub.topViewController==Home&&Same(Now(),l));
  for(NSInteger s=0;s<sections;s++)for(NSInteger i=0;i<[t numberOfRowsInSection:s];i++)[page tableView:t didSelectRowAtIndexPath:At(i,s)];
  CHECK(Hub.topViewController==Home&&!Questions&&Same(Now(),l));
 }
 /* A page that stays, and has a group less before UIKit asked for the rows. */
 TIOBoardLayout l=BuiltIn();CHECK(tio_board_choose(&l.left[1],0,0,TB_BLK_CLOCK,0));Open(&l);Tap(@"page-left-1");TIOBoardSideEditor *side=(TIOBoardSideEditor *)Top();
 TIOBoardChooser *c=(TIOBoardChooser *)Pushed(Hub,^{[side openRow:0 col:0];});c.view.frame=CGRectMake(0,0,390,800);CHECK([c.tableView numberOfSections]==5);
 CHECK([c editPage:^BOOL(TIOBoardPage *page){return tio_board_block_remove(page,tio_board_block_at(page,0,0));}]);CHECK([c.tableView numberOfSections]==4);
}

static TIOBoardBarLook *Bar(void){return Home.bar.look;}
static UIButton *Button(void){return (UIButton *)Named(Home.bar,@"board-send");}
/* The line and the button as they are drawn, too. */
static BOOL Says(NSString *line,NSString *button,BOOL on){
 BOOL ok=[Bar().line isEqual:line]&&[Bar().button isEqual:button]&&Bar().enabled==on&&[Named(Home.bar,@"board-status").accessibilityLabel isEqual:line]&&[Button().configuration.title isEqual:button]&&Button().enabled==on;
 if(!ok)fprintf(stderr,"the bar says: %s [%s] %d\n",Bar().line.UTF8String,Bar().button.UTF8String,Bar().enabled);
 return ok;
}
static void PressBar(void){Fire(Button(),UIControlEventTouchUpInside);}
static NSString *const Send=@"Send to glasses",*const BuiltInLine=@"The glasses use the built-in layout",*const ChangedLine=@"Changed on this phone, not sent yet",*const SavedLine=@"Saved on the glasses";
static TIOBoardLayout Soon(unsigned minutes){TIOBoardLayout l=BuiltIn();l.soon=(uint8_t)minutes;return l;}
static TIOBoardLayout Held(void){TIOBoardLayout l;if(!Toy.stored.length)return BuiltIn();CHECK(tio_board_decode(Toy.stored.bytes,Toy.stored.length,&l,NULL,NULL));return l;}
static unsigned Count(unsigned op){unsigned n=0;for(NSNumber *o in Toy.ops)n+=o.unsignedIntValue==op;return n;}

static void Undo(void){
 Open(NULL);CHECK(!Find(@"undo"));Tap(@"hold");Choose(@"Last app");CHECK(Find(@"undo")&&Drafts.differs);Tap(@"undo");
 CHECK([AskedTitle isEqual:@"Undo your changes?"]&&[AskedMessage isEqual:@"This phone goes back to the built-in layout."]&&Drafts.differs);Reply(0);CHECK(Same(Now(),BuiltIn())&&!Find(@"undo"));
 // The glasses hold a layout of their own: back to that one.
 TIOBoardLayout l=BuiltIn();l.soon=30;uint8_t bytes[TB_REC_MAX];size_t n=tio_board_encode(&l,7,bytes,NULL,NULL);
 Open(NULL);[Drafts met:[NSData dataWithBytes:bytes length:n] generation:7];CHECK([Home.desk stands:Home.table.turn]==NO&&Same(Now(),l)&&!Find(@"undo"));Tap(@"hold");Choose(@"Last app");Tap(@"undo");
 CHECK([AskedMessage isEqual:@"This phone goes back to the layout on the glasses."]);Reply(0);CHECK(Same(Now(),l));
 // The question is open while a reading finds that a COMMIT without an answer was saved: the draft is on the glasses now, and stays.
 OpenOn(NULL,^{[Toy store:&l];});Settled();Tap(@"hold");Choose(@"Last app");TIOBoardLayout mine=Now();PressBar();while(!Count(TB_OP_COMMIT))Pump(1);
 NSString *peer=Toy.peer;Toy.peer=nil;[Toy.answers removeAllObjects];[Link tick];Toy.peer=peer;Changed();CHECK(Link.busy&&Link.work==TIOBoardWorkRead);
 Tap(@"undo");CHECK([AskedMessage isEqual:@"This phone goes back to the layout on the glasses."]);Settled();CHECK(Says(SavedLine,Send,NO)&&!Find(@"undo"));Reply(0);CHECK(Same(Now(),mine)&&Same(Held(),mine)&&Says(SavedLine,Send,NO));
 // The first reading finds this draft on the glasses: they never had the built-in layout that the question named.
 OpenOn(&l,^{[Toy store:&l];});Tap(@"undo");CHECK([AskedMessage isEqual:@"This phone goes back to the built-in layout."]);Settled();CHECK(Says(SavedLine,Send,NO));Reply(0);CHECK(Same(Now(),l)&&Says(SavedLine,Send,NO));
 // It finds the built-in layout, as the question said: the answer counts.
 OpenOn(&l,^{});Tap(@"undo");Settled();CHECK(Says(ChangedLine,Send,YES));Reply(0);CHECK(Same(Now(),BuiltIn())&&Says(BuiltInLine,Send,NO));
}

/* The draft goes back to the last known layout while the glasses hold another one: they are read, and "Saved" is only said of what they hold. */
static void BackToAnOldOne(void){
 TIOBoardLayout old=Soon(5),theirs=Soon(30),mine;static NSString *const theirWords=@"This phone goes back to the layout on the glasses.";
 // Which of two layouts to keep was asked and not answered. Undo on a first visit: also the question names the glasses' layout.
 OpenOn(&old,^{[Toy store:&theirs];});Settled();CHECK(Questions==1&&[AskedTitle isEqual:@"The glasses have another layout"]);
 Tap(@"undo");CHECK([AskedMessage isEqual:theirWords]);Reply(0);CHECK(Comes(^BOOL{return Link.busy;}));Settled();CHECK(Questions==2&&Same(Now(),theirs)&&Says(SavedLine,Send,NO)&&!Find(@"undo"));
 // On a later visit: by Undo, by hand in a list, by hand on a page that stays open, and by a row that is still on the move.
 for(int by=0;by<4;by++){
  OpenOn(NULL,^{[Toy store:&old];});Settled();CHECK(Same(Now(),old));
  if(by==2){Tap(@"page-main");Turn(@"item-8",NO);Back();}else if(by==3)Drop(0,1);else{Tap(@"hold");Choose(@"Last app");}
  Back();[Toy store:&theirs];Visit();Settled();CHECK(Questions==1&&Drafts.differs&&!Same(Now(),old)&&Says(ChangedLine,Send,YES));
  if(by==0){Tap(@"undo");CHECK([AskedMessage isEqual:theirWords]);Reply(0);}
  else if(by==1){Tap(@"hold");Choose(@"Back to Main");}
  else if(by==2){Tap(@"page-main");Turn(@"item-8",YES);[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];CHECK(!Link.busy&&Hub.topViewController!=Home&&Same(Now(),old));Back();}
  else{UITableViewController *t=Top();[t tableView:t.tableView moveRowAtIndexPath:At(0,1) toIndexPath:At(1,1)];CHECK(!Link.busy&&Same(Now(),old));}
  CHECK(Comes(^BOOL{return Link.busy;}));Settled();CHECK(Same(Now(),theirs)&&Same(Held(),theirs)&&Says(SavedLine,Send,NO)&&!Count(TB_OP_BEGIN)&&Hub.topViewController==Home);
 }
 // Nobody said what became of a send, and it was stored: after Undo the phone's layout is the one that is not sent.
 OpenOn(NULL,^{[Toy store:&old];});Settled();Tap(@"hold");Choose(@"Last app");mine=Now();PressBar();while(!Count(TB_OP_COMMIT))Pump(1);
 [Toy.answers removeAllObjects];Toy.otherwise=^BOOL(const TBCfgPacket *q,TBCfgPacket *a){(void)q;(void)a;return NO;};for(int i=0;i<9&&Link.busy;i++){Time+=6;[Link tick];}
 CHECK(!Link.busy&&Says(@"The glasses didn't say whether the layout was saved.",@"Check again",YES));Toy.otherwise=nil;[Toy.answers removeAllObjects];
 Tap(@"undo");Reply(0);CHECK(Comes(^BOOL{return Link.busy;}));Settled();CHECK(Same(Now(),old)&&Same(Held(),mine)&&Says(ChangedLine,Send,YES)&&Find(@"undo"));
 // A layout that this app can't read: nothing here can bring it back.
 OpenOn(&mine,^{Toy.stored=[NSMutableData dataWithLength:60];Toy.generation=3;});CHECK(Find(@"undo"));Settled();CHECK(Drafts.differs&&!Find(@"undo")&&!Off(@"reset"));
}

static void Sending(void){
 // Opening asks once and reads once; a page above it and back is no new visit.
 OpenOn(NULL,^{});CHECK(Asked==1&&[Toy.ops isEqual:@[@(TB_OP_QUERY)]]&&Says(@"Reading the glasses' layout…",Send,NO)&&Off(@"reset"));
 Settled();CHECK(Says(BuiltInLine,Send,NO)&&[Told.lastObject isEqual:BuiltInLine]&&[Value(@"reset") isEqual:@"Nothing to reset"]);
 Tap(@"page-main");Turn(@"item-8",NO);Back();CHECK(Asked==1&&Toy.ops.count==1&&Says(ChangedLine,Send,YES)&&Bar().primary&&[TIOBoardHubValue() isEqual:@"Not sent yet"]);
 // One press sends once; nothing can be changed or opened meanwhile.
 TIOBoardLayout l=Now();[Home toggleEdit];Told=[NSMutableArray new];PressBar();CHECK(Toy.ops.count==2&&Link.busy&&[Bar().line hasPrefix:@"Sending… 1 of "]&&[Bar().button isEqual:@"Cancel"]&&!Bar().enabled&&!Button().enabled&&!Bar().primary);
 [Home.bar press];CHECK(Link.busy&&Toy.ops.count==2);
 UITableViewController *t=Top();NSIndexPath *main=Find(@"page-main"),*left=Find(@"page-left-1");CHECK(!Home.editing&&!Home.navigationItem.rightBarButtonItems.lastObject.enabled);
 CHECK(![t tableView:t.tableView shouldHighlightRowAtIndexPath:main]&&![t tableView:t.tableView canEditRowAtIndexPath:left]&&![t tableView:t.tableView canMoveRowAtIndexPath:left]);
 [t tableView:t.tableView didSelectRowAtIndexPath:main];CHECK(Hub.topViewController==Home&&[[Actions(@"page-left-1") valueForKey:@"name"] containsObject:@"Move left"]&&!Do(@"page-left-1",@"Move left")&&Same(Now(),l));
 CHECK(!Do(@"page-left-1",@"Delete page")&&!Questions);
 Pump(3);CHECK([Bar().line hasPrefix:@"Sending… 3 of "]);Settled();CHECK(Says(SavedLine,Send,NO)&&Same(Held(),l)&&!TIOBoardHubValue()&&Count(TB_OP_COMMIT)==1&&[Told isEqual:@[SavedLine]]);
 CHECK([t tableView:t.tableView shouldHighlightRowAtIndexPath:main]&&Home.navigationItem.rightBarButtonItems.lastObject.enabled&&!Off(@"reset"));
 // While the glasses store it nothing can be cancelled any more.
 Tap(@"hold");Choose(@"Last app");l=Now();PressBar();CHECK(Comes(^BOOL{return Bar().enabled;}));while(Count(TB_OP_COMMIT)<2)Pump(1);CHECK(Says(@"Checking that it was saved…",@"Cancel",NO));Settled();CHECK(Says(SavedLine,Send,NO)&&Same(Held(),l));
 // Cancel, once it is no longer under the finger that pressed Send.
 Tap(@"hold");Choose(@"Back to Main");l=Now();PressBar();Pump(1);CHECK(Comes(^BOOL{return Bar().enabled;})&&[Bar().button isEqual:@"Cancel"]);PressBar();
 CHECK(Says(@"Not sent. The glasses keep their layout.",Send,YES)&&Toy.ops.lastObject.unsignedIntValue==TB_OP_ABORT&&Same(Now(),l)&&!Same(Held(),l));Toy.answers.count?[Toy.answers removeAllObjects]:(void)0;
 // The words of a stop go with the next change; the glasses keep silent: said, and sent again with a press.
 Tap(@"leftEnd");Choose(@"Nothing");CHECK(Says(ChangedLine,Send,YES));
 PressBar();Toy.otherwise=^BOOL(const TBCfgPacket *q,TBCfgPacket *a){(void)q;(void)a;return NO;};[Toy.answers removeAllObjects];for(int i=0;i<3;i++){Time+=4;[Link tick];}
 CHECK(Says(@"Not saved. The glasses didn't answer.",@"Send again",YES)&&Bar().tone==TIOBoardToneBad);Toy.otherwise=nil;PressBar();Settled();CHECK(Says(SavedLine,Send,NO)&&Same(Held(),Now()));
 // A new visit reads again, and leaving during a send ends it; a swipe back that is let go does not.
 unsigned asked=Asked;Back();NSUInteger ops=Toy.ops.count;Visit();CHECK(Asked==asked+1&&Toy.ops.count==ops+1);Settled();CHECK(Says(SavedLine,Send,NO));
 Tap(@"hold");Choose(@"Last app");PressBar();Pump(1);[Home viewWillDisappear:YES];CHECK(Link.busy);[Home viewWillAppear:YES];[Home viewDidAppear:YES];CHECK(Link.busy&&Asked==asked+1);
 Back();CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomeCancelled&&Drafts.differs);
 // Closing the whole app over this page is leaving, too.
 [Toy.answers removeAllObjects];Visit();Settled();PressBar();CHECK(Link.busy);[Home viewDidDisappear:NO];CHECK(!Link.busy);
 // A layout that has the song line keeps it through a change and a send, also on glasses that can't show it.
 for(int can=0;can<2;can++){
  l=BuiltIn();l.items|=TB_ITEM_PLAY;OpenOn(NULL,^{Toy.said=can?TB_CFG_SONG:0;[Toy store:&l];});Settled();CHECK(Same(Now(),l));Tap(@"page-main");Turn(@"item-8",NO);Back();l.items&=(uint16_t)~TB_ITEM_TODO;
  PressBar();Settled();CHECK(Same(Held(),l)&&Same(Now(),l)&&(Held().items&TB_ITEM_PLAY));
 }
}

/* "Now playing" on Main: a switch, unless the connected glasses said that they can't show the song. Then a layout without it can't get it, and one that
 * has it can lose it. */
static UISwitch *SongSwitch(void){return (UISwitch *)Cell(Find(@"item-512")).accessoryView;}
static BOOL SongIs(BOOL on,BOOL older){
 NSString *words=on&&older?@"Now playing, Needs newer firmware":@"Now playing";CHECK([Label(@"item-512") isEqual:words]);
 if(older&&!on)return !SongSwitch()&&Off(@"item-512")&&[Value(@"item-512") isEqual:@"Needs newer firmware"];
 return [SongSwitch() isKindOfClass:UISwitch.class]&&SongSwitch().on==on&&!Off(@"item-512");
}
static void NowPlaying(void){
 for(int on=0;on<2;on++){
  TIOBoardLayout l=BuiltIn(),other=l;if(on)l.items|=TB_ITEM_PLAY;else other.items|=TB_ITEM_PLAY;
  // Not known: none connected, and connected but not read yet. The row follows the answer with the page open.
  Open(&l);Tap(@"page-main");CHECK(SongIs(on,NO));
  OpenOn(&l,^{[Toy store:&l];});Tap(@"page-main");CHECK(SongIs(on,NO));Settled();CHECK(!Link.busy&&Hub.topViewController!=Home&&SongIs(on,YES));Readable();
  // Out of range, and back.
  NSString *pair=Toy.peer;Toy.peer=nil;Changed();CHECK(SongIs(on,NO));Toy.peer=pair;Changed();Settled();CHECK(!Link.busy&&SongIs(on,YES));
  // The same glasses with newer firmware, and with older again.
  for(int newer=1;newer>=0;newer--){Toy.said=newer?TB_CFG_SONG:0;Able=TIOBoardAbilityNotKnown;Changed();Able=TIOBoardAbilityReady;Changed();CHECK(Link.busy);Settled();CHECK(Hub.topViewController!=Home&&SongIs(on,!newer)&&Same(Now(),l));}
  // It can be turned off there, and then not on again.
  if(on){Turn(@"item-512",NO);CHECK(Same(Now(),other)&&SongIs(NO,YES));}
  // Glasses that can: a switch both ways, and what it says arrives.
  OpenOn(&l,^{Toy.said=TB_CFG_SONG;[Toy store:&l];});Settled();Tap(@"page-main");CHECK(SongIs(on,NO));Turn(@"item-512",!on);CHECK(Same(Now(),other)&&SongIs(!on,NO));Back();PressBar();Settled();CHECK(Same(Held(),other));
 }
 // No room in the example, and glasses that can't: the glasses are the reason that counts.
 for(int can=0;can<2;can++){
  TIOBoardLayout l=BuiltIn();l.clock[1]=TB_SIZE_XL;l.items|=TB_ITEM_PLAY;OpenOn(&l,^{Toy.said=can?TB_CFG_SONG:0;[Toy store:&l];});Settled();Tap(@"page-main");
  UISegmentedControl *scene=(UISegmentedControl *)Named(Cell(At(0,0)),@"board-example");scene.selectedSegmentIndex=1;Fire(scene,UIControlEventValueChanged);
  CHECK(TIOBoardItemsWithoutRoom(Lens().result.shown,Lens().result.wanted)&TB_ITEM_PLAY);CHECK([Label(@"item-512") isEqual:can?@"Now playing, No room in this example":@"Now playing, Needs newer firmware"]);
 }
}

static void TwoLayouts(void){
 TIOBoardLayout mine=Soon(5),theirs=Soon(30);
 // Nothing unsent here: the glasses' layout is taken without a word, and a page that was opened meanwhile closes.
 OpenOn(NULL,^{[Toy store:&theirs];});Tap(@"page-left-1");Settled();CHECK(!Questions&&Same(Now(),theirs)&&Hub.topViewController==Home&&Says(SavedLine,Send,NO));
 // Two layouts: asked once, when this page is on top; neither answer sends.
 OpenOn(&mine,^{[Toy store:&theirs];});Tap(@"page-main");Settled();CHECK(!Questions);Back();CHECK(Questions==1&&[AskedTitle isEqual:@"The glasses have another layout"]&&[AskedOptions isEqual:(@[@"Use the glasses' layout",@"Keep this phone's"])]);
 Changed();Tap(@"page-main");Back();CHECK(Questions==1&&Same(Now(),mine)&&Bar().enabled);PressBar();CHECK(Questions==2&&!Count(TB_OP_BEGIN));   /* put away, a press asks again */
 Able=TIOBoardAbilityNotKnown;Changed();Able=TIOBoardAbilityReady;Changed();CHECK(Link.busy);Settled();CHECK(Questions==3);   /* their firmware was asked anew: read anew, and asked for that reading */
 Reply(0);CHECK(Same(Now(),theirs)&&Says(SavedLine,Send,NO)&&!Count(TB_OP_BEGIN)&&Questions==3);
 OpenOn(&mine,^{[Toy store:&theirs];});Settled();CHECK(Questions==1);Reply(1);CHECK(Same(Now(),mine)&&Says(ChangedLine,Send,YES)&&!Count(TB_OP_BEGIN));PressBar();Settled();CHECK(Questions==1&&Same(Held(),mine)&&Says(SavedLine,Send,NO));
 // Changed here while the layout is being read: kept, and asked.
 OpenOn(NULL,^{[Toy store:&theirs];});Tap(@"hold");Choose(@"Last app");mine=Now();Settled();CHECK(Questions==1&&Same(Now(),mine));
 // The glasses changed since the last reading: found by the send, which stops and asks.
 OpenOn(NULL,^{});Settled();Tap(@"hold");Choose(@"Last app");mine=Now();[Toy store:&theirs];PressBar();Settled();CHECK(Questions==1&&[AskedTitle isEqual:@"The glasses have another layout"]&&[Bar().line hasPrefix:@"The layout on the glasses has changed."]&&Same(Held(),theirs)&&Same(Now(),mine));
 Reply(1);PressBar();Settled();CHECK(Same(Held(),mine)&&Says(SavedLine,Send,NO));
 // One that this app can't read: nothing is asked before a press, and nothing sent before the answer.
 OpenOn(&mine,^{Toy.stored=[NSMutableData dataWithLength:60];Toy.generation=3;});Settled();CHECK(!Questions&&[Bar().line hasPrefix:@"The layout on the glasses comes from a newer version"]&&Bar().enabled&&!Off(@"reset"));
 PressBar();CHECK(Questions==1&&[AskedTitle isEqual:@"Replace the layout on the glasses?"]&&!Count(TB_OP_BEGIN));Reply(0);Settled();CHECK(Questions==1&&Same(Held(),mine)&&Says(SavedLine,Send,NO));
 // Another pair of glasses: its own draft, asked and read anew. An answer about the first pair does nothing.
 theirs=Soon(30);OpenOn(&mine,^{[Toy store:&theirs];});Settled();CHECK(Questions==1);Toy.peer=@"others";[Toy store:NULL];Toy.answers.count?[Toy.answers removeAllObjects]:(void)0;[Link tick];Changed();CHECK(Asked==2);Settled();Reply(0);CHECK(Same(Now(),BuiltIn())&&Says(BuiltInLine,Send,NO));
}

/* The glasses hold another layout than the last known one, and the reading that would find it fails. A change that is put back does not make it
 * "Saved on the glasses": they are read again. */
static void NotReadAndPutBack(void){
 TIOBoardLayout old=Soon(5),theirs=Soon(30);static NSString *const failed=@"Couldn't read the layout";
 for(unsigned k=0;k<8;k++){
  BOOL silent=k&1,undo=k&2,lost=k&4;   /* the glasses refuse or say nothing; put back by Undo or by hand; the link was lost during the reading */
  void(^fail)(void)=^{Settled();for(int i=0;i<9&&Link.busy;i++){Time+=6;[Link tick];Settled();}CHECK(!Link.busy);};
  void(^putBack)(void)=^{Tap(@"hold");Choose(@"Last app");CHECK(Drafts.differs);if(undo){Tap(@"undo");Reply(0);}else{Tap(@"hold");Choose(@"Back to Main");}CHECK(!Drafts.differs);};
  OpenOn(NULL,^{[Toy store:&old];});Settled();CHECK(Same(Now(),old)&&Says(SavedLine,Send,NO));Back();[Toy store:&theirs];
  Toy.otherwise=^BOOL(const TBCfgPacket *q,TBCfgPacket *a){(void)q;a->result=TB_R_BLOCKED;return !silent;};
  Visit();if(lost){NSString *peer=Toy.peer;Toy.peer=nil;[Toy.answers removeAllObjects];[Link tick];Changed();Toy.peer=peer;Changed();}
  fail();CHECK([Bar().line hasPrefix:failed]&&[Bar().button isEqual:@"Try again"]);
  /* They still don't answer: the page says so again. */
  putBack();CHECK(Comes(^BOOL{return Link.busy;}));fail();CHECK([Bar().line hasPrefix:failed]&&[Bar().button isEqual:@"Try again"]&&Same(Now(),old));
  /* They do: the page has what they hold. */
  Toy.otherwise=nil;putBack();CHECK(Comes(^BOOL{return Link.busy;}));Settled();CHECK(Same(Now(),theirs)&&Says(SavedLine,Send,NO)&&!Count(TB_OP_BEGIN));
  /* Once they were read, a change that is put back asks nothing more. */
  NSUInteger ops=Toy.ops.count;putBack();[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];CHECK(!Link.busy&&Toy.ops.count==ops&&Says(SavedLine,Send,NO));
 }
}

static void Resetting(void){
 TIOBoardLayout l=Soon(30);
 OpenOn(NULL,^{[Toy store:&l];});Settled();CHECK(!Off(@"reset"));Tap(@"reset");CHECK([AskedTitle isEqual:@"Reset to the built-in layout?"]&&[AskedMessage isEqual:@"Your layout is removed from the glasses and from this phone."]&&!Count(TB_OP_RESET));
 Reply(0);Pump(1);CHECK(Count(TB_OP_RESET)==1&&Says(@"Going back to the built-in layout…",Send,NO)&&Same(Now(),l)&&!Do(@"page-left-1",@"Move left")&&!Do(@"page-left-1",@"Delete page")&&Questions==1&&Same(Now(),l));Settled();
 CHECK(Same(Now(),BuiltIn())&&!Toy.stored.length&&Says(BuiltInLine,Send,NO)&&[Told.lastObject isEqual:BuiltInLine]&&Off(@"reset")&&!Find(@"undo"));
 // On a second visit the layout is read again. No reset can go out until that has ended, so none is offered.
 OpenOn(NULL,^{[Toy store:&l];});Settled();Back();Visit();CHECK(Link.busy&&Off(@"reset")&&[Value(@"reset") isEqual:@"Asking…"]);Settled();CHECK(!Off(@"reset"));
 Tap(@"reset");Reply(0);Settled();CHECK(Count(TB_OP_RESET)==1&&Same(Now(),BuiltIn())&&Says(BuiltInLine,Send,NO));
 // The glasses can't: the draft stays.
 OpenOn(NULL,^{[Toy store:&l];});Settled();Toy.otherwise=^BOOL(const TBCfgPacket *q,TBCfgPacket *a){if(q->op==TB_OP_RESET)a->result=TB_R_STORAGE;return YES;};Tap(@"reset");Reply(0);Settled();
 CHECK(Same(Now(),l)&&[Bar().line hasPrefix:@"Not reset."]&&[Bar().button isEqual:@"Reset layout"]&&!Bar().primary);PressBar();CHECK(Questions==2);
 // The answer comes when other glasses are connected, whose draft looks the same.
 OpenOn(NULL,^{[Toy store:&l];});Settled();NSString *first=Toy.peer;void(^connect)(NSString *)=^(NSString *pair){Toy.peer=pair;[Link tick];Changed();Settled();CHECK(Same(Now(),l)&&!Link.busy);};
 // A reading finds the glasses in another state while the question is open: its words were about the old one, and the answer does nothing.
 for(int off=0;off<2;off++){
  OpenOn(NULL,^{[Toy store:&l];Toy.said=off?1u<<17:0;Toy.guard=off?1u<<24:0;});Settled();Tap(@"reset");CHECK([AskedMessage hasSuffix:@"This dashboard comes back when the glasses next start."]==off);
  Toy.said=off?0:1u<<17;Toy.guard=off?0:1u<<24;CHECK([Link read]);Settled();Reply(0);CHECK(!Count(TB_OP_RESET)&&!Link.busy&&Same(Now(),l));
  Tap(@"reset");CHECK([AskedMessage hasSuffix:@"This dashboard comes back when the glasses next start."]==!off);CHECK([Link read]);Settled();Reply(0);Settled();CHECK(Count(TB_OP_RESET)==1&&Same(Now(),BuiltIn()));   /* read again, the same state: the answer counts */
 }
 OpenOn(NULL,^{[Toy store:&l];});Settled();first=Toy.peer;connect(@"yet others");connect(first);Tap(@"reset");connect(@"yet others");Reply(0);CHECK(!Count(TB_OP_RESET)&&!Link.busy);
}

static void Guards(void){
 TIOBoardLayout l=Soon(30);
 // Set aside: the same layout again only after a question; a changed one without.
 OpenOn(NULL,^{[Toy store:&l];Toy.said=1u<<16;});Settled();CHECK([Bar().line hasPrefix:@"The glasses kept restarting, so they went back"]&&Bar().enabled&&!Off(@"reset")&&!Questions);
 PressBar();Settled();CHECK(Questions==1&&[AskedTitle isEqual:@"Send your layout again?"]&&!Count(TB_OP_BEGIN));Toy.said=0;Reply(0);Settled();CHECK(Count(TB_OP_COMMIT)==1&&Says(SavedLine,Send,NO)&&Questions==1);
 OpenOn(NULL,^{[Toy store:&l];Toy.said=1u<<16;});Settled();Tap(@"hold");Choose(@"Last app");PressBar();Settled();CHECK(!Questions&&Count(TB_OP_COMMIT)==1);
 // Switched off: a reset is the way out, and it says what it does.
 OpenOn(NULL,^{[Toy store:&l];Toy.said=1u<<17;Toy.guard=1u<<24;});Settled();CHECK([Bar().line hasSuffix:@"show RayNeo's instead"]&&[Bar().button isEqual:@"Reset layout"]&&Bar().enabled&&[TIOBoardHubValue() isEqual:@"Switched off"]);
 PressBar();CHECK([AskedMessage hasSuffix:@"This dashboard comes back when the glasses next start."]&&!Count(TB_OP_RESET));Reply(0);Settled();CHECK(Says(@"This dashboard comes back when the glasses next start",Send,NO)&&Same(Now(),BuiltIn())&&!TIOBoardHubValue());
 // Not known yet: only another look.
 OpenOn(&l,^{Toy.said=7u<<16;});Settled();CHECK([Bar().line hasPrefix:@"The glasses can't say yet"]&&[Bar().button isEqual:@"Try again"]&&Off(@"reset"));Toy.said=0;PressBar();Settled();CHECK(Says(ChangedLine,Send,YES));
 // Folded or locked: another line than for a send, and read again with a press.
 OpenOn(NULL,^{Toy.otherwise=^BOOL(const TBCfgPacket *q,TBCfgPacket *a){(void)q;a->result=TB_R_BLOCKED;return YES;};});Settled();CHECK([Bar().line hasPrefix:@"Couldn't read the layout. Unfold"]&&[Bar().button isEqual:@"Try again"]);Toy.otherwise=nil;PressBar();Settled();CHECK(Says(BuiltInLine,Send,NO));
 // The glasses refuse a page: its row says so and Send rests until something changes.
 for(int left=0;left<2;left++){
  OpenOn(&l,^{});Settled();NSData *sent=[Drafts nextSend:NULL offset:NULL];size_t off=0;while(off<sent.length){TIOBoardPlace at=tio_board_place(sent.bytes,sent.length,off);if(at.at==(left?TIO_AT_LEFT:TIO_AT_RIGHT)&&at.page==!left)break;off++;}CHECK(off<sent.length);
  Toy.otherwise=^BOOL(const TBCfgPacket *q,TBCfgPacket *a){if(q->op==TB_OP_COMMIT){a->result=TB_R_RECORD;a->a=TB_CHK_SIZE;a->b=(uint32_t)off;}return YES;};PressBar();Settled();
  NSString *row=left?@"page-left-2":@"page-right-2",*name=left?@"Left 2":@"Right 2";
  CHECK([Bar().line containsString:name]&&!Bar().enabled&&[Label(row) isEqual:[name stringByAppendingString:@", The glasses can't use this"]]&&[Label(@"page-right-1") hasSuffix:@"blocks"]&&[Label(@"page-left-1") hasSuffix:@"blocks"]);
 }
 Tap(@"page-left-2");Tap(@"gridSize");Choose(@"4 × 4");Back();CHECK(Says(ChangedLine,Send,YES)&&[Label(@"page-left-2") hasPrefix:@"Left 2, 4 × 4"]);
}

/* The page in words: the line and its button, the value on the hub, what VoiceOver was told, the questions, and each row and text of the table. */
static NSString *Page(void){
 NSMutableString *s=[NSMutableString stringWithFormat:@"%@ [%@] %d %d %ld hub %@ told %@ questions %u ops %@ caption %@\n",Bar().line,Bar().button,Bar().enabled,Bar().primary,(long)Bar().tone,TIOBoardHubValue(),Told,Questions,Toy.ops,Caption()];
 UITableViewController *t=Top();
 for(NSInteger g=0;g<[t numberOfSectionsInTableView:t.tableView];g++){
  [s appendFormat:@"%@ / %@\n",Header(g),Footer(g)];
  for(NSInteger r=0;r<[t tableView:t.tableView numberOfRowsInSection:g];r++){UITableViewCell *c=Cell(At(r,g));id row=Row1(c);[s appendFormat:@" %@: %@ = %@ (%llx)\n",c.accessibilityIdentifier,[row accessibilityLabel],[row accessibilityValue],(unsigned long long)[row accessibilityTraits]];}
 }
 return s;
}
/* Bits 19 to 23 of b in the answer to a QUERY have no meaning yet. Glasses that set them get the same page, word for word. */
static void BitsToCome(void){
 static const struct{uint32_t said,guard;}state[]={{0,0},{1u<<16,0},{1u<<17,1u<<24},{1u<<17,0},{7u<<16,0}};TIOBoardLayout l=Soon(30);
 for(unsigned i=0;i<2*sizeof state/sizeof *state;i++){
  NSString *plain=nil;BOOL stored=i%2;
  for(unsigned b=0;b<7;b++){
   uint32_t more=b?b<6?1u<<(18+b):31u<<19:0;OpenOn(NULL,^{if(stored)[Toy store:&l];Toy.said=state[i/2].said|more;Toy.guard=state[i/2].guard;});Settled();
   NSString *page=Page();CHECK(!Link.busy&&Bar().line.length&&Count(TB_OP_QUERY)==1);
   if(!b)plain=page;else if(![page isEqual:plain]){fprintf(stderr,"bits %06x, state %u:\n%s\nwithout them:\n%s\n",more,i,page.UTF8String,plain.UTF8String);CHECK(!"the same page");}
  }
 }
}

/* Whatever the glasses are, arranging works, and none that takes no layout gets a byte. */
static void Others(void){
 TIOBoardLayout l=Soon(30);
 void(^works)(void)=^{Tap(@"hold");NSString *other=List().model.current?@"Back to Main":@"Last app";TIOBoardLayout was=Now();Choose(other);CHECK(!Same(Now(),was)&&!Toy.ops.count&&Off(@"reset"));};
 Open(&l);CHECK(Says(@"Glasses not connected",Send,NO)&&[Value(@"reset") isEqual:@"Not connected"]);works();[Home.bar press];CHECK(!Toy.ops.count);
 OpenOn(&l,^{Unasked=YES;Toy.peer=nil;});CHECK(Says(@"Cuckoo OS hasn't asked these glasses yet",@"Ask these glasses",YES)&&!FirstAsks);PressBar();CHECK(FirstAsks==1);works();
 OpenOn(&l,^{Install=TDInstallConfirmed;});CHECK(Says(@"Not while a firmware update is under way",Send,NO));works();Install=TDInstallNone;Changed();CHECK(Toy.ops.count==1);
 // An update state that ends without a word from anybody: seen a little later, and then read. Nothing looks again otherwise, nor once the page is left.
 id(^looks)(void)=^{return [Home valueForKey:@"recheck"];};
 OpenOn(&l,^{Install=TDInstallConfirmed;});CHECK(Says(@"Not while a firmware update is under way",Send,NO)&&looks()&&!Toy.ops.count);Install=TDInstallNone;CHECK(Comes(^BOOL{return Toy.ops.count==1;})&&!looks());Settled();CHECK(Says(ChangedLine,Send,YES));
 Install=TDInstallConfirmed;Changed();CHECK(looks());Tap(@"page-main");CHECK(!looks());Changed();CHECK(!looks());Back();CHECK(looks());Install=TDInstallNone;Changed();CHECK(!looks());
 // An install that starts and stops while the page is open: the line and the Reset row follow by themselves. Glasses that go away, as for their restart, change nothing about that.
 OpenOn(&l,^{Install=TDInstallStarted;});CHECK(Says(@"An install was started. Leave RayNeo open until the glasses have restarted and reconnected. Then close it completely and open it again.",Send,NO)&&[Value(@"reset") isEqual:@"Updating firmware"]);works();
 Install=TDInstallStopped;CHECK(Comes(^BOOL{return Bar().tone==TIOBoardToneWarn;})&&Says(@"The install stopped. Close RayNeo completely and open it again.",Send,NO)&&[Value(@"reset") isEqual:@"Install stopped"]&&looks()&&!Toy.ops.count);
 Toy.peer=nil;Able=TIOBoardAbilityNotConnected;Changed();CHECK(Says(@"The install stopped. Close RayNeo completely and open it again.",Send,NO)&&[Value(@"reset") isEqual:@"Install stopped"]&&looks());
 // The same as the app has it: the authorization forgot the glasses, so they count as never asked and as not connected all the while.
 OpenOn(&l,^{Unasked=YES;Able=TIOBoardAbilityNotConnected;Install=TDInstallConfirmed;});CHECK(Says(@"Cuckoo OS hasn't asked these glasses yet",@"Ask these glasses",YES)&&looks());
 Install=TDInstallStarted;CHECK(Comes(^BOOL{return !Bar().enabled;})&&Says(@"An install was started. Leave RayNeo open until the glasses have restarted and reconnected. Then close it completely and open it again.",Send,NO)&&[Value(@"reset") isEqual:@"Updating firmware"]);works();
 Install=TDInstallStopped;CHECK(Comes(^BOOL{return Bar().tone==TIOBoardToneWarn;})&&Says(@"The install stopped. Close RayNeo completely and open it again.",Send,NO)&&[Value(@"reset") isEqual:@"Install stopped"]&&looks()&&!Toy.ops.count&&!FirstAsks);
 // Folded or locked glasses answer that they refuse. A later answer without that, by itself, is enough for the page to read.
 OpenOn(&l,^{Able=TIOBoardAbilityNotKnown;Refuses=YES;});NSString *unfold=@"Unfold and unlock the glasses, go to their home page, and keep this app open. If that doesn't help, restart the glasses.";
 CHECK(Says(unfold,@"Try again",YES)&&[Value(@"reset") isEqual:@"Not ready yet"]);works();PressBar();CHECK(Asked==2&&!Toy.ops.count&&Says(unfold,@"Try again",YES));
 Refuses=NO;Able=TIOBoardAbilityReady;Changed();CHECK(Toy.ops.count==1&&Asked==2);Settled();CHECK(Says(ChangedLine,Send,YES));
 // Another app was in front meanwhile, which makes the phone forget that answer: asked once more, and the same line after the same answer. Glasses
 // that are known, that are asked already, or whose page is closed are not.
 NSNotificationCenter *app=NSNotificationCenter.defaultCenter;void(^away)(void)=^{[app postNotificationName:UIApplicationWillResignActiveNotification object:nil];[app postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];};void(^again)(void)=^{[app postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];};
 OpenOn(&l,^{Able=TIOBoardAbilityNotKnown;Refuses=YES;});CHECK(Asked==1);away();Refuses=NO;again();CHECK(Asked==2&&!Toy.ops.count);Refuses=YES;Changed();CHECK(Says(unfold,@"Try again",YES)&&[Value(@"reset") isEqual:@"Not ready yet"]&&Asked==2);
 Able=TIOBoardAbilityAsking;away();again();CHECK(Asked==2);Able=TIOBoardAbilityNotConnected;away();again();CHECK(Asked==2);
 Refuses=NO;Able=TIOBoardAbilityReady;Changed();Settled();unsigned known=Asked;away();again();CHECK(Asked==known&&Says(ChangedLine,Send,YES));
 Able=TIOBoardAbilityNotKnown;[Hub popViewControllerAnimated:NO];away();again();CHECK(Asked==known);
 OpenOn(&l,^{Able=TIOBoardAbilityAsking;});CHECK(Says(@"Asking the glasses…",Send,NO));works();
 Able=TIOBoardAbilityNotKnown;Changed();CHECK(Says(@"The glasses didn't answer",@"Try again",YES)&&Asked==1);PressBar();CHECK(Asked==2&&!Toy.ops.count);
 Able=TIOBoardAbilityReady;Changed();CHECK(Toy.ops.count==1);
 OpenOn(&l,^{Able=TIOBoardAbilityNeedsFirmware;});CHECK(Says(@"Needs newer firmware",@"Update firmware",YES)&&!FirmwareOpened);works();PressBar();CHECK(FirmwareOpened==1);[Home askAgain];CHECK(Asked==2);
 NoFirmwarePage=YES;Changed();CHECK(Says(@"Needs newer firmware",Send,NO));Able=TIOBoardAbilityReady;Changed();Settled();[Home askAgain];CHECK(Asked==2);
 // The link goes during a send and comes back: asked and read again, and it is known what became of the send.
 OpenOn(&l,^{});Settled();PressBar();while(!Count(TB_OP_COMMIT))Pump(1);NSString *peer=Toy.peer;Toy.peer=nil;[Toy.answers removeAllObjects];[Link tick];CHECK(Says(@"Glasses not connected",Send,NO)&&Same(Now(),l));
 Toy.peer=peer;Changed();CHECK(Asked==2&&Link.busy);Settled();CHECK(Says(SavedLine,Send,NO)&&Same(Held(),l));
 // A reading that the background ended goes on when the app is back; an interruption changes nothing.
 OpenOn(NULL,^{});NSNotificationCenter *c=NSNotificationCenter.defaultCenter;[c postNotificationName:UIApplicationWillResignActiveNotification object:nil];[c postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];CHECK(Toy.ops.count==1&&Link.busy);
 [Toy.answers removeAllObjects];[Link leave];[c postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];CHECK(!Link.busy);[c postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];CHECK(Link.busy&&Toy.ops.count==2);Settled();CHECK(Says(BuiltInLine,Send,NO));
 // The draft can't be written: said a moment after the change.
 OpenOn(NULL,^{});Settled();[NSFileManager.defaultManager removeItemAtURL:Folder error:nil];CHECK([NSData.data writeToURL:Folder atomically:YES]);Tap(@"hold");Choose(@"Last app");CHECK(Says(ChangedLine,Send,YES));CHECK(Comes(^BOOL{return Bar().tone==TIOBoardToneWarn;})&&[Bar().line hasPrefix:@"Couldn't save your changes on this phone."]&&Bar().tone==TIOBoardToneWarn);
 // It stays said after a Send, which the phone stops itself, and when the glasses are gone or an install is confirmed.
 NSString *full=@"Couldn't save your changes on this phone. Check its free storage.";PressBar();Settled();CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomePhoneFault&&!Count(TB_OP_COMMIT)&&Says(full,Send,YES));
 Install=TDInstallConfirmed;Changed();CHECK(Says(full,Send,NO));Install=TDInstallNone;Toy.peer=nil;Changed();CHECK(Says(full,Send,NO));
 // In the other language with a page open.
 Open(NULL);TIOSetUILanguageOverride(@"zh");[NSNotificationCenter.defaultCenter postNotificationName:TIOUILanguageDidChangeNotification object:nil];CHECK(Says(@"眼镜未连接",@"发送到眼镜",NO)&&[Value(@"reset") isEqual:@"未连接"]);TIOSetUILanguageOverride(@"en");
}

static void LargestText(void){
 if(@available(iOS 17.0,*)){
  OpenOn(NULL,^{});Home.traitOverrides.preferredContentSizeCategory=UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;Home.table.traitOverrides.preferredContentSizeCategory=UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;[Home.view layoutIfNeeded];Settled();
  CHECK([Keys()[1] isEqual:@"bar"]&&[Home.bar isDescendantOfView:Cell(At(0,1))]&&Home.table.pagesGroup==2&&Says(BuiltInLine,Send,NO)&&[Header(2) isEqual:@"Pages"]);
  Drop(0,1);CHECK(Now().left[0].title==TB_TITLE_TOOLS);[Home.table tableView:Home.table.tableView commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:At(0,2)];Reply(0);CHECK(Now().nl==1&&Now().left[0].title==TB_TITLE_QUICK);
  CHECK([Target(0,1,1) isEqual:At(0,2)]);PressBar();Settled();CHECK(Says(SavedLine,Send,NO));
  Home.traitOverrides.preferredContentSizeCategory=UIContentSizeCategoryLarge;Home.table.traitOverrides.preferredContentSizeCategory=UIContentSizeCategoryLarge;[Home.view layoutIfNeeded];CHECK(!Find(@"bar")&&Home.bar.superview.superview==Home.view&&!Home.bar.superview.hidden);
 }
 Open(NULL);if(@available(iOS 17.0,*)){}else return;
 Tap(@"page-right-1");UITableViewController *page=Top();if(@available(iOS 17.0,*))page.traitOverrides.preferredContentSizeCategory=UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
 [page.view layoutIfNeeded];CHECK(LargeText(page.traitCollection));[(TIOBoardList *)page refresh];
 CHECK([Keys() isEqual:(@[@"preview",@"gridSize",@"name",@"cell-0-0",@"cell-0-1",@"delete"])]&&[Label(@"cell-0-1") isEqual:@"Row 1, column 2"]&&[Value(@"cell-0-1") isEqual:@"Schedule"]);
 Tap(@"cell-0-1");Tap(@"block-empty");CHECK([Value(@"cell-0-1") isEqual:@"Empty"]&&Now().right[0].n==1);
}

/* The picture is the glasses' drawing, byte for byte, and VoiceOver and the caption follow it. */
static NSData *Greens(TIOBoardLensView *lens){
 CGImageRef image=NULL;for(CALayer *l in lens.layer.sublayers)if(l.contents){image=(__bridge CGImageRef)l.contents;break;}CHECK(image&&CGImageGetWidth(image)==540&&CGImageGetHeight(image)==220);
 NSData *all=CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(image)));const uint8_t *b=all.bytes;NSMutableData *green=[NSMutableData dataWithLength:540*220];uint8_t *g=green.mutableBytes;
 for(int i=0;i<540*220;i++){g[i]=b[4*i+1];CHECK(!b[4*i]&&!b[4*i+2]);}
 return green;
}
static void Picture(void){
 Open(NULL);uint8_t record[TB_REC_MAX];TIOBoardLayout l=BuiltIn();size_t n=tio_board_encode(&l,0,record,NULL,NULL);TIOBoardLensResult r;NSMutableData *want=[NSMutableData dataWithLength:540*220];
 NSDate *now=Clock();TIOBoardLensWant w={.now=(int64_t)now.timeIntervalSince1970+[NSTimeZone.localTimeZone secondsFromGMTForDate:now],.level=80};
 for(int pos=-2;pos<=3;pos++){[Home.table turnTo:pos];CHECK(tio_board_lens_draw(record,n,pos,&w,want.mutableBytes,&r)&&[Greens(Lens()) isEqual:want]);}
 // The glasses' own language, a new minute, and none of it twice.
 [Home.table turnTo:-1];id was=Greens(Lens());TIOSetGlassesOwnLanguage(@"zh");[Lens() refresh];w.zh=1;CHECK(tio_board_lens_draw(record,n,-1,&w,want.mutableBytes,&r)&&[Greens(Lens()) isEqual:want]&&![was isEqual:want]);TIOSetGlassesOwnLanguage(nil);
 TIOBoardLensView *lens=[TIOBoardLensView new];__block NSDate *time=now;lens.now=^{return time;};[lens showLayout:&l page:0 scene:0];was=[(CALayer *)lens.layer.sublayers.firstObject contents];
 time=[now dateByAddingTimeInterval:30];[lens refresh];CHECK([(CALayer *)lens.layer.sublayers.firstObject contents]==was);time=[now dateByAddingTimeInterval:60];[lens refresh];CHECK([(CALayer *)lens.layer.sublayers.firstObject contents]!=was);
 // A clock in the phone's font: inside its box, at every size, 12 and 24 hours.
 for(unsigned style=TB_STYLE_SOLID;style<=TB_STYLE_HOLLOW;style++)for(unsigned size=TB_SIZE_L;size<=TB_SIZE_XL;size++)for(unsigned h12=0;h12<2;h12++){
  l=BuiltIn();l.clock[0]=(uint8_t)style;l.clock[1]=(uint8_t)size;l.clock[2]=TB_POS_BOTTOM;l.clock[3]=(uint8_t)(h12?TB_FMT_12H:0);[lens showLayout:&l page:0 scene:0];lens.frame=CGRectMake(0,0,540,220);[lens layoutIfNeeded];CHECK(lens.result.clocks==1);
  TIOBoardLensClock c=lens.result.clock[0];UIView *digits=lens.subviews.firstObject;UIGraphicsImageRendererFormat *f=[UIGraphicsImageRendererFormat new];f.scale=1;f.opaque=NO;
  UIImage *image=[[[UIGraphicsImageRenderer alloc]initWithSize:CGSizeMake(540,220) format:f] imageWithActions:^(UIGraphicsImageRendererContext *g){(void)g;[digits drawRect:digits.bounds];}];
  uint8_t *b=calloc(540*220,4);CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();CGContextRef g=CGBitmapContextCreate(b,540,220,8,540*4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);CGContextDrawImage(g,CGRectMake(0,0,540,220),image.CGImage);
  int x0=540,x1=-1,y0=220,y1=-1;for(int y=0;y<220;y++)for(int x=0;x<540;x++)if(b[4*(y*540+x)+1]>40){x0=MIN(x0,x);x1=MAX(x1,x);y0=MIN(y0,y);y1=MAX(y1,y);}
  CGContextRelease(g);CGColorSpaceRelease(space);free(b);
  if(!(x0>=c.x-3&&x1<=c.x+c.w+3&&abs(y0-c.y)<=3&&abs(y1-(c.y+c.h))<=3)){fprintf(stderr,"style %u size %u h12 %u: ink %d..%d, %d..%d in %d+%d, %d+%d\n",style,size,h12,x0,x1,y0,y1,c.x,c.w,c.y,c.h);CHECK(NO);}
 }
}

static void Kept(void){
 Open(NULL);Tap(@"hold");Choose(@"Last app");NSArray *(^files)(void)=^{return [NSFileManager.defaultManager contentsOfDirectoryAtURL:Folder includingPropertiesForKeys:nil options:0 error:nil];};
 TIOBoardLayout l=Now();[NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];CHECK(files().count);
 TIOBoardDraft *again=[[TIOBoardDraft alloc]initWithFolder:Folder defaults:Defaults];CHECK(Same(again.draft,l));
 Tap(@"leftEnd");Choose(@"Nothing");l=Now();Back();again=[[TIOBoardDraft alloc]initWithFolder:Folder defaults:Defaults];CHECK(Same(again.draft,l));
 // Nothing keeps a page that was left. Each is held by this test alone: a navigation controller without a window keeps any page that was popped.
 for(int kind=0;kind<4;kind++){
  __weak UIViewController *left;
  @autoreleasepool{
   Open(NULL);TIOBoardDesk *desk=Home.desk;UIViewController *page=kind==0?[[TIOBoardHome alloc]initWithDrafts:Drafts link:Link]:kind==1?[[TIOBoardMainEditor alloc]initWithDesk:desk]:kind==2?[[TIOBoardSideEditor alloc]initWithDesk:desk side:TIO_SIDE_LEFT index:1]:[[TIOBoardChooser alloc]initWithDesk:desk side:TIO_SIDE_LEFT index:1];
   Appear(page);UITableViewController *t=kind?(UITableViewController *)page:((TIOBoardHome *)page).table;
   for(NSInteger g=0;g<[t numberOfSectionsInTableView:t.tableView];g++)for(NSInteger r=0;r<[t tableView:t.tableView numberOfRowsInSection:g];r++)[t tableView:t.tableView cellForRowAtIndexPath:At(r,g)];
   Vanish(page);left=page;
  }
  @autoreleasepool{[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];}CHECK(!left);
 }
}

/* Only what changed is drawn again: a switch under a finger and VoiceOver's place stay. */
static void InPlace(void){
 Open(NULL);Tap(@"page-main");UITableViewController *t=Top();t.view.frame=CGRectMake(0,0,390,2400);[t.view layoutIfNeeded];
 NSIndexPath *todo=Find(@"item-8"),*style=Find(@"style");[t.tableView reloadData];[t.view layoutIfNeeded];
 UITableViewCell *cell=[t.tableView cellForRowAtIndexPath:todo],*clock=[t.tableView cellForRowAtIndexPath:style];CHECK(cell&&clock);UISwitch *s=(UISwitch *)cell.accessoryView;
 s.on=NO;Fire(s,UIControlEventValueChanged);CHECK(!(Now().items&TB_ITEM_TODO)&&[t.tableView cellForRowAtIndexPath:todo]==cell&&cell.accessoryView==s);
 Tap(@"style");Choose(@"Dots");[t.view layoutIfNeeded];CHECK([t.tableView cellForRowAtIndexPath:style]==clock&&[[Row1(clock) accessibilityValue] isEqual:@"Dots"]);
}

/* The first page's table as on screen, where a row that changes asks for its new height. The app's code is told that there is a window; UIKit
 * gets the truth. */
static BOOL Refilling;static unsigned Measured,Nested;
@interface ShownTable:UITableView
@end
@implementation ShownTable
- (UIWindow *)window{
 Dl_info from,here;BOOL page=dladdr(__builtin_return_address(0),&from)&&dladdr(&Measured,&here)&&from.dli_fbase==here.dli_fbase;return page?(UIWindow *)self:super.window;
}
- (void)reconfigureRowsAtIndexPaths:(NSArray<NSIndexPath *> *)paths{Refilling=YES;[super reconfigureRowsAtIndexPaths:paths];Refilling=NO;}
- (void)performBatchUpdates:(void(NS_NOESCAPE ^)(void))updates completion:(void(^)(BOOL))completion{if(Refilling)Nested++;else Measured++;[super performBatchUpdates:updates completion:completion];}
@end
/* Rows on screen that change together are measured once, after all of them have their new words. UIKit ends the app when a row asks for a
 * measurement while it is being filled and the table then needs one more row. */
static void OnScreen(void){
 TIOBoardLayout own=BuiltIn();CHECK(tio_board_choose(&own.left[1],0,3,TB_BLK_SHORTCUT,TB_APP_TODO));
 OpenOn(&own,^{});Settled();UITableView *t=Home.table.tableView;object_setClass(t,ShownTable.class);Home.view.frame=CGRectMake(0,0,390,2400);[t reloadData];[Home.view layoutIfNeeded];
 NSIndexPath *at=Find(@"page-left-1");CHECK([t cellForRowAtIndexPath:at]!=nil);
 Measured=Nested=0;CHECK(Do(@"page-left-1",@"Move left"));CHECK(!Nested&&Measured);CHECK(Comes(^BOOL{return Measured>1;})&&!Nested);CHECK([[Row1([t cellForRowAtIndexPath:at]) accessibilityLabel] isEqual:@"Left 1, 2 × 2, 4 blocks"]);
 /* A longer value that takes a second line, without a line of its own under the title. */
 Measured=Nested=0;Able=TIOBoardAbilityNotKnown;Changed();CHECK(!Nested&&Measured&&[Value(@"reset") isEqual:@"The glasses didn't answer"]);Able=TIOBoardAbilityReady;Changed();Settled();
 /* The glasses refuse the page. */
 Toy.otherwise=^BOOL(const TBCfgPacket *q,TBCfgPacket *a){
  if(q->op==TB_OP_COMMIT){uint8_t rec[TB_REC_MAX];TIOBoardLayout l=Now();size_t n=tio_board_encode(&l,1,rec,NULL,NULL);a->result=TB_R_RECORD;a->a=TB_CHK_SIZE;for(size_t o=0;o<n&&!a->b;o++){TIOBoardPlace p=tio_board_place(rec,n,o);if(p.at==TIO_AT_LEFT&&p.page==1)a->b=(uint32_t)o;}}
  return YES;
 };
 Measured=Nested=0;PressBar();Settled();CHECK(!Nested&&Comes(^BOOL{return Measured>0;})&&!Nested&&[[Row1([t cellForRowAtIndexPath:at]) accessibilityLabel] isEqual:@"Left 1, The glasses can't use this"]);
}

int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");Folder=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[@"board-page-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 Defaults=[Settings new];
 FirstPage();SidePage();Resized();Names();Grid();Main();Controls();Pages();AddAndMove();Undo();BackToAnOldOne();SomebodyElse();ReplacedOnTheWay();Sending();NowPlaying();TwoLayouts();NotReadAndPutBack();Resetting();Guards();BitsToCome();Others();LargestText();Picture();InPlace();OnScreen();Kept();
 [NSFileManager.defaultManager removeItemAtURL:Folder error:nil];
 printf("PASS: Dashboard, Main, side pages, block chooser and picture on the draft (%u checks)\n",Checks);
}return 0;}
