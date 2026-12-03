#import "HubPages.h"
#import "TIOLanguage.h"

@implementation TIOHubTop{UIStackView *_stack;}
- (instancetype)initWithInfo:(TIOKitGlassesInfo *)info tiles:(NSArray<TIOKitTile *> *)tiles{
 if(!(self=[super initWithFrame:CGRectZero]))return nil;
 _card=[[TIOKitGlassesCard alloc]initWithInfo:info];_card.accessibilityIdentifier=@"hub-glasses-card";
 _stack=[[UIStackView alloc]initWithArrangedSubviews:@[_card]];_stack.axis=UILayoutConstraintAxisVertical;_stack.spacing=TIOSpace3;
 if(tiles){
  _running=[TIOKitRunningStack new];_grid=[TIOKitTileGrid new];_grid.tiles=tiles;
  // The heading sits on the grouped table's header inset, like the group titles under it.
  UILabel *heading=[UILabel new];heading.text=TIOText(@"hub.group.start");heading.numberOfLines=0;TIODesignStyleHeaderLabel(heading);heading.accessibilityTraits=UIAccessibilityTraitHeader;
  UIView *headingRow=[UIView new];heading.translatesAutoresizingMaskIntoConstraints=NO;[headingRow addSubview:heading];
  [NSLayoutConstraint activateConstraints:@[[heading.topAnchor constraintEqualToAnchor:headingRow.topAnchor],[heading.bottomAnchor constraintEqualToAnchor:headingRow.bottomAnchor],
   [heading.leadingAnchor constraintEqualToAnchor:headingRow.leadingAnchor constant:TIOSpace4],[heading.trailingAnchor constraintEqualToAnchor:headingRow.trailingAnchor constant:-TIOSpace4]]];
  for(UIView *v in @[_running,headingRow,_grid])[_stack addArrangedSubview:v];
  [_stack setCustomSpacing:TIOSpace6 afterView:_running];[_stack setCustomSpacing:TIOSpace2 afterView:headingRow];[self setRunningItems:@[]];
 }
 // The inset grouped table puts its groups on its own layout margins (20 pt on a large phone, more in landscape), so the
 // card, the heading and the tiles take the same margins from the table rather than a fixed inset.
 self.preservesSuperviewLayoutMargins=YES;self.directionalLayoutMargins=NSDirectionalEdgeInsetsZero;
 _stack.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:_stack];
 [NSLayoutConstraint activateConstraints:@[[_stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:TIOSpace2],[_stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-TIOSpace2],
  [_stack.leadingAnchor constraintEqualToAnchor:self.layoutMarginsGuide.leadingAnchor],[_stack.trailingAnchor constraintEqualToAnchor:self.layoutMarginsGuide.trailingAnchor]]];
 return self;
}
/* A hidden strip stack takes no room and no spacing, so the card's own spacing decides the gap above the heading. */
- (void)setRunningItems:(NSArray<TIOKitRunningItem *> *)items{
 if(!_running)return;
 _running.items=items;[_stack setCustomSpacing:items.count?TIOSpace3:TIOSpace6 afterView:_card];
}
@end

@interface TIOHubTextPage:UIViewController
@property(nonatomic,copy) NSString *body;
@end
@implementation TIOHubTextPage
- (void)loadView{
 UIView *view=[UIView new];view.backgroundColor=TIODesignColor(TIODesignColorBg);
 UITextView *text=[UITextView new];text.translatesAutoresizingMaskIntoConstraints=NO;text.backgroundColor=UIColor.clearColor;
 text.text=self.body;text.editable=NO;text.selectable=YES;text.dataDetectorTypes=UIDataDetectorTypeNone;
 text.font=TIODesignFont(TIODesignTextStyleBody);text.textColor=TIODesignColor(TIODesignColorLabel);text.adjustsFontForContentSizeCategory=YES;
 text.textContainerInset=UIEdgeInsetsMake(TIOSpace4,TIOSpace5,TIOSpace6,TIOSpace5);text.accessibilityIdentifier=@"hub-about-text";
 [view addSubview:text];
 [NSLayoutConstraint activateConstraints:@[[text.topAnchor constraintEqualToAnchor:view.topAnchor],[text.bottomAnchor constraintEqualToAnchor:view.bottomAnchor],
  [text.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],[text.trailingAnchor constraintEqualToAnchor:view.trailingAnchor]]];
 self.view=view;
}
@end

UIViewController *TIOHubTextController(NSString *title, NSString *body){
 TIOHubTextPage *page=[TIOHubTextPage new];page.title=title;page.body=body;return page;
}

@interface TIOHubCodesPage:UITableViewController
@property(nonatomic,copy) NSArray<NSDictionary *> *rows;
@end
@implementation TIOHubCodesPage
- (void)viewDidLoad{[super viewDidLoad];TIODesignStyleTable(self);}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return (NSInteger)self.rows.count;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path{
 NSDictionary *row=self.rows[path.row];
 UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"hub-code"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"hub-code"];
 cell.textLabel.text=row[@"title"];cell.textLabel.numberOfLines=0;
 cell.detailTextLabel.text=row[@"code"];cell.detailTextLabel.font=TIODesignMonospacedDigitFont(TIODesignTextStyleBody);cell.detailTextLabel.adjustsFontForContentSizeCategory=YES;
 cell.selectionStyle=UITableViewCellSelectionStyleNone;cell.accessibilityIdentifier=[@"hub-code-" stringByAppendingString:row[@"key"]];
 TIODesignStyleRow(cell);return cell;
}
@end

UIViewController *TIOHubCodesController(NSString *title, NSArray<NSDictionary *> *catalog){
 TIOHubCodesPage *page=[[TIOHubCodesPage alloc]initWithStyle:UITableViewStyleInsetGrouped];page.title=title;
 page.rows=[catalog filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"code.length > 0"]];
 return page;
}
