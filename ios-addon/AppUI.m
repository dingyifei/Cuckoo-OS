#import "AppUI.h"
#import "TIOLanguage.h"
#import "AppBridge.h"
#import "AppPackage.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
static void Notice(UIViewController *v,NSString *s){TIONotice(v,TIOText(@"common.editor.appsTitle"),s);}
static NSArray<NSDictionary *> *Builtins(void){return @[
 @{@"resource":@"TurboAppSDKExample",@"name":TIOText(@"每日简报"),@"detail":TIOText(@"2 页 · 入门交互 · 已安装的同版本无需重装")},
 @{@"resource":@"TurboAppSDKWeather",@"name":TIOText(@"天气 · 图标示例"),@"detail":TIOText(@"3 页 · 天气图标 / 预报 / 指数 · 非实时数据")},
 @{@"resource":@"TurboAppSDKMusic",@"name":TIOText(@"音乐播放器 · 演示"),@"detail":TIOText(@"4 页 · 封面 / 歌词 / 暂停态 · 不播放音频")},
 @{@"resource":@"TurboAppSDKDevice",@"name":TIOText(@"设备状态 · 示例"),@"detail":TIOText(@"2 页 · 自定义图标 / 容量 / 额度 · 固定数据")}];}
static NSDictionary *BuiltinPackage(NSUInteger index,NSString **error){if(index>=Builtins().count)return nil;NSString *path=[NSBundle.mainBundle pathForResource:Builtins()[index][@"resource"] ofType:@"zip"];return TAPReadPackage(path?[NSData dataWithContentsOfFile:path]:nil,error);}
@interface TAPPreview:UIView
@property(nonatomic,strong) NSDictionary *document;
@property(nonatomic) NSUInteger page;
@property(nonatomic) NSUInteger focus; // which button (in page order) is focused; the wheel position on the glasses
@end
@implementation TAPPreview
// Lens preview: mirrors app_view.c (TMG7). Always black with the green ramp, never the phone theme.
// Buttons are text focus items: the focused one lens-full with a 24x3 caret 4 px under its baseline, the others
// lens-mid (lens-high below 18 px). No outline, no fill. 14 px text is retired and draws at 16.
// The helpers sit inside the class so the design-literals audit exempts them with the rest of the lens surface.
static UIColor *TAPLens(CGFloat green){return [UIColor colorWithRed:0 green:green blue:0 alpha:1];}
static CGFloat TAPFont(CGFloat font){return font<16?16:font;}
// TMG8 brightness rule (app_view.h TAP_ART_BAND_B): imagery and the progress fill are lens-mid unless the item lies wholly in band B (y 112..172).
static BOOL TAPInBandB(CGRect r){return r.origin.y>=112&&CGRectGetMaxY(r)<=172;}
- (void)setDocument:(NSDictionary *)d{_document=d;[self setNeedsDisplay];}
- (void)setPage:(NSUInteger)p{_page=p;_focus=0;[self setNeedsDisplay];}
- (void)setFocus:(NSUInteger)f{_focus=f;[self setNeedsDisplay];}
- (void)drawRect:(CGRect)rect{
 CGContextRef ctx=UIGraphicsGetCurrentContext();[UIColor.blackColor setFill];UIRectFill(self.bounds);NSArray *pages=_document[@"pages"];if(_page>=pages.count)return;
 CGContextSaveGState(ctx);CGFloat scale=self.bounds.size.width/540;CGContextScaleCTM(ctx,scale,scale);
 UIColor *full=TAPLens(1),*high=TAPLens(176/255.0),*mid=TAPLens(119/255.0),*track=TAPLens(56/255.0);NSUInteger button=0;CGRect caret=CGRectNull;
 for(NSDictionary *c in pages[_page][@"components"]){CGRect r=CGRectMake([c[@"x"]doubleValue],[c[@"y"]doubleValue],[c[@"w"]doubleValue],[c[@"h"]doubleValue]);NSString *kind=c[@"kind"];BOOL label=[kind isEqual:@"text"]||[kind isEqual:@"button"];
  if(label)r.size.height=MIN(MAX(r.size.height,TAPFont([c[@"font"]doubleValue])+4),180-r.origin.y); // the box grows with a retired size, as on the glasses
  CGContextSaveGState(ctx);CGContextClipToRect(ctx,r);
  if(label){
   CGFloat font=TAPFont([c[@"font"]doubleValue]);UIColor *color=full;
   if([kind isEqual:@"button"]){BOOL on=button++==_focus;color=on?full:(font>=18?mid:high);if(on)caret=CGRectMake(r.origin.x,MIN(r.origin.y+font+1+4,180-3),24,3);}
   NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.lineBreakMode=NSLineBreakByClipping;[c[@"text"]drawInRect:r withAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:font],NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:style}];
  }else if([kind isEqual:@"frame"]){[mid setStroke];[[UIBezierPath bezierPathWithRect:CGRectInset(r,.5,.5)]stroke];}
  else if([kind isEqual:@"progress"]){UIColor *fill=TAPInBandB(r)?full:mid;[track setFill];UIRectFill(r);r.size.width*=[c[@"value"]doubleValue]/100;[fill setFill];UIRectFill(r);}
  else if([kind isEqual:@"image"]){NSDictionary *a=_document[@"assets"][c[@"asset"]];NSData *data=[[NSData alloc]initWithBase64EncodedString:a[@"pixels"] options:0];const uint8_t *b=data.bytes;unsigned w=[a[@"width"]unsignedIntValue],h=[a[@"height"]unsignedIntValue];if(w&&data.length==w*h/8){[TAPInBandB(r)?full:mid setFill];for(unsigned y=0;y<h;y++)for(unsigned x=0;x<w;x++)if(b[y*(w/8)+x/8]&(128>>(x%8)))UIRectFill(CGRectMake(r.origin.x+x,r.origin.y+y,1,1));}}
  CGContextRestoreGState(ctx);
 }
 if(!CGRectIsNull(caret)){[full setFill];[[UIBezierPath bezierPathWithRoundedRect:caret cornerRadius:2]fill];}
 CGContextRestoreGState(ctx);
}
@end
@interface TAPReview:UIViewController
@property NSDictionary *package;
@property TAPPreview *preview;
@property UILabel *status;
@property UIButton *install;
@end
@implementation TAPReview
- (void)viewDidLoad{[super viewDidLoad];self.title=_package[@"document"][@"name"];self.view.backgroundColor=TIOPaper();
 UINavigationBarAppearance *appearance=[UINavigationBarAppearance new];[appearance configureWithDefaultBackground];appearance.backgroundColor=TIOPaper();appearance.titleTextAttributes=@{NSForegroundColorAttributeName:TIOInk()};self.navigationItem.standardAppearance=appearance;self.navigationItem.scrollEdgeAppearance=appearance;
 _preview=[TAPPreview new];_preview.document=_package[@"document"];_preview.layer.cornerRadius=12;_preview.clipsToBounds=YES;[_preview.heightAnchor constraintEqualToAnchor:_preview.widthAnchor multiplier:180.0/540].active=YES;
 NSMutableArray *names=[NSMutableArray new];for(NSDictionary *p in _package[@"document"][@"pages"])[names addObject:p[@"id"]];UISegmentedControl *pages=[[UISegmentedControl alloc]initWithItems:names];pages.selectedSegmentIndex=0;pages.accessibilityLabel=TIOText(@"apps.review.pages");[pages.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;[pages setTitleTextAttributes:@{NSFontAttributeName:TIODesignFont(TIODesignTextStyleSubheadline)} forState:UIControlStateNormal];[pages addTarget:self action:@selector(page:) forControlEvents:UIControlEventValueChanged];
 UILabel *info=[UILabel new];info.numberOfLines=0;info.font=TIODesignFont(TIODesignTextStyleSubheadline);info.adjustsFontForContentSizeCategory=YES;info.textColor=TIOInk();info.text=[NSString stringWithFormat:TIOText(@"%@ · v%@\n%lu 页 · %@ 字节（解压）\n540 × 180 原生组件预览，字体以镜片为准。\n权限：%@\nZIP SHA-256\n%@"),_package[@"document"][@"id"],_package[@"document"][@"version"],(unsigned long)names.count,_package[@"unpackedBytes"],[_package[@"document"][@"permissions"]count]?TIOText(@"后端按钮事件（此版尚不外发）"):TIOText(@"无网络、麦克风或定位权限"),_package[@"zipSHA256"]];
 UIButton *query=[UIButton buttonWithType:UIButtonTypeSystem];[query setTitle:TIOText(@"查询眼镜当前槽位") forState:UIControlStateNormal];[query addTarget:self action:@selector(query) forControlEvents:UIControlEventTouchUpInside];TIOStyleAction(query,NO,NO);[query.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;
 _install=[UIButton buttonWithType:UIButtonTypeSystem];[_install setTitle:TIOText(@"确认安装这个应用") forState:UIControlStateNormal];[_install addTarget:self action:@selector(confirm) forControlEvents:UIControlEventTouchUpInside];TIOStyleAction(_install,YES,NO);[_install.heightAnchor constraintGreaterThanOrEqualToConstant:TIOButtonHeight].active=YES;
 _status=[UILabel new];_status.numberOfLines=0;_status.font=TIODesignFont(TIODesignTextStyleSubheadline);_status.adjustsFontForContentSizeCategory=YES;_status.textColor=TIOInk();
 UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:scroll];[NSLayoutConstraint activateConstraints:@[[scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],[scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]]];UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[_preview,pages,info,query,_install,_status]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=18;stack.translatesAutoresizingMaskIntoConstraints=NO;[scroll addSubview:stack];[NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:20],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],[stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-20]]];[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:@"TAPPhoneChanged" object:nil];[self refresh];}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)refresh{_status.text=TAPPhoneBridge.shared.note;_install.enabled=TAPPhoneBridge.shared.ready;}
- (void)page:(UISegmentedControl *)s{_preview.page=s.selectedSegmentIndex;}
- (void)query{[TAPPhoneBridge.shared query];}
- (void)confirm{TAPPhoneBridge *b=TAPPhoneBridge.shared;if(!b.ready){Notice(self,TIOText(@"common.editor.querySlotsFirst"));return;}NSString *peer=[b.peer copy];NSDictionary *snapshot=b.snapshot,*package=_package;TIOConfirm(self,TIOText(@"common.editor.appInstallTitle"),TIOText(@"common.editor.appInstallPrompt"),TIOText(@"common.editor.appInstallAction"),NO,^{if(!b.ready||![b.peer isEqual:peer]||![b.snapshot isEqual:snapshot]){Notice(self,TIOText(@"会话状态已变化，请重新查询和确认。"));return;}[b install:package];});}
@end
#include "AppGallery.inc"
/* The count is the catalogue's, so the line says what the App Gallery tab lists; with no catalogue in the build it names no number. */
static NSString *GalleryHeadline(NSUInteger count){
 if(!count)return TIOText(@"apps.headline.none");
 NSString *format=TIOText(@"apps.headline.count");return count==1?TIOText(@"apps.headline.one"):[NSString stringWithFormat:format,(unsigned long)count];
}
@interface TAPLibrary:UITableViewController<UIDocumentPickerDelegate>
@property BOOL importing;
@property NSInteger mode;
@property UISegmentedControl *tabs;
@property UIButton *tabMenu;
@end
@implementation TAPLibrary
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];TAPFitHeader(self.tableView);}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];[self styleTabs];}
// Three segments cannot hold scaled titles at accessibility sizes, so there the same choice is a menu button.
- (void)styleTabs{BOOL ax=UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);UIFont *font=TIODesignFont(TIODesignTextStyleSubheadline);
 [_tabs setTitleTextAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:TIODesignColor(TIODesignColorLabel)} forState:UIControlStateNormal];
 [_tabs setTitleTextAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:TIODesignColor(TIODesignColorAccent)} forState:UIControlStateSelected];
 _tabs.hidden=ax;_tabMenu.hidden=!ax;if(!ax)return;
 NSMutableArray<UIAction *> *actions=[NSMutableArray new];__weak typeof(self) weak=self;
 for(NSInteger index=0;index<_tabs.numberOfSegments;index++){
  UIAction *action=[UIAction actionWithTitle:[_tabs titleForSegmentAtIndex:index] image:nil identifier:nil handler:^(UIAction *x){typeof(self) strong=weak;strong.tabs.selectedSegmentIndex=index;[strong switchTab:strong.tabs];[strong styleTabs];}];
  action.state=index==_tabs.selectedSegmentIndex?UIMenuElementStateOn:UIMenuElementStateOff;[actions addObject:action];
 }
 UIButtonConfiguration *c=_tabMenu.configuration;c.title=[_tabs titleForSegmentAtIndex:MAX(0,_tabs.selectedSegmentIndex)];_tabMenu.configuration=c;_tabMenu.menu=[UIMenu menuWithChildren:actions];}
/* The page opens on the tab its title names, My apps; the App Gallery and the guide are one tap away. */
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"hub.row.developerApps");self.mode=0;TIOStyleResearchTable(self);
 TIOAttachInfo(self,TIOText(@"hub.row.developerApps"),[@[TIOText(@"hub.info.topic.editor.appFlow"),TIOText(@"hub.info.topic.editor.appInstall")] componentsJoinedByString:@"\n\n"]);
 self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=96;
 UILabel *title=[UILabel new];title.text=TIOText(@"把想法，戴在眼前。");title.font=TIODesignFontWeight(TIODesignTextStyleTitle2,UIFontWeightSemibold);title.adjustsFontForContentSizeCategory=YES;title.textColor=TIOInk();title.numberOfLines=0;title.accessibilityTraits|=UIAccessibilityTraitHeader;
 UILabel *detail=[UILabel new];detail.text=GalleryHeadline(GalleryItems().count);detail.numberOfLines=0;detail.textColor=TIODesignColor(TIODesignColorLabelSecondary);detail.font=TIODesignFont(TIODesignTextStyleSubheadline);detail.adjustsFontForContentSizeCategory=YES;detail.accessibilityIdentifier=@"apps-headline";
 _tabs=[[UISegmentedControl alloc]initWithItems:@[TIOText(@"我的应用"),TIOText(@"应用广场"),TIOText(@"开发指南")]];_tabs.selectedSegmentIndex=0;_tabs.selectedSegmentTintColor=TIODesignColor(TIODesignColorAccentSoft);[_tabs.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;[_tabs addTarget:self action:@selector(switchTab:) forControlEvents:UIControlEventValueChanged];_tabs.accessibilityIdentifier=@"apps-sections";
 _tabMenu=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *menuStyle=UIButtonConfiguration.tintedButtonConfiguration;menuStyle.baseForegroundColor=TIODesignColor(TIODesignColorAccent);menuStyle.background.backgroundColor=TIODesignColor(TIODesignColorAccentSoft);menuStyle.cornerStyle=UIButtonConfigurationCornerStyleCapsule;menuStyle.image=[UIImage systemImageNamed:@"chevron.up.chevron.down"];menuStyle.imagePlacement=NSDirectionalRectEdgeTrailing;menuStyle.imagePadding=TIOSpace2;
 _tabMenu.configuration=menuStyle;_tabMenu.showsMenuAsPrimaryAction=YES;_tabMenu.accessibilityIdentifier=@"apps-sections-menu";[_tabMenu.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;[self styleTabs];
 UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[title,detail,_tabs,_tabMenu]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=TIOSpace3;stack.translatesAutoresizingMaskIntoConstraints=NO;
 UIView *h=[UIView new];[h addSubview:stack];h.layoutMargins=UIEdgeInsetsMake(TIOSpace3,TIOSpace5,TIOSpace3,TIOSpace5);
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:h.layoutMarginsGuide.topAnchor],[stack.bottomAnchor constraintEqualToAnchor:h.layoutMarginsGuide.bottomAnchor],[stack.leadingAnchor constraintEqualToAnchor:h.layoutMarginsGuide.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:h.layoutMarginsGuide.trailingAnchor]]];
 self.tableView.tableHeaderView=h;TAPFitHeader(self.tableView);[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:@"TAPPhoneChanged" object:nil];}
- (void)querySlotsOnEntry{if(_mode==0&&!_importing&&!TAPPhoneBridge.shared.busy)[TAPPhoneBridge.shared query];}
- (void)switchTab:(UISegmentedControl *)tabs{self.mode=tabs.selectedSegmentIndex;[self refresh];[self.tableView setContentOffset:CGPointMake(0,-self.tableView.adjustedContentInset.top) animated:NO];[self querySlotsOnEntry];}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)viewWillAppear:(BOOL)a{[super viewWillAppear:a];[self refresh];}
- (void)viewDidAppear:(BOOL)a{[super viewDidAppear:a];[self querySlotsOnEntry];}
- (void)refresh{[self.tableView reloadData];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table{return _mode==2?1:2;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return _mode==2?4:_mode==1?(s?GalleryItems().count:Builtins().count):(s?4:2);}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return _mode==2?TIOText(@"从零到一个原生小应用"):_mode==1?(s?TIOText(@"MCP 灵感模板 · 连接自己的 Server"):TIOText(@"精选 · 先试一试")):(s?TIOText(@"眼镜应用槽位 · 最多四个"):TIOText(@"安装与管理"));}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return _mode==2?TIOText(@"MCP、数据获取与凭据都在你自己的 Server。手机预览并确认安装，眼镜只运行有界原生界面。"):_mode==1?(s?TIOText(@"以上是可安装的离线模板，不代表对应在线服务已连接；详情内可复制开发提示词。"):TIOText(@"示例均为固定数据，音乐示例不播放音频。")):(s?TIOText(@"旋钮滚动选择，短按执行，长按退出。最多四个应用，只运行一个。"):TAPPhoneBridge.shared.note);}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];TIOStyleResearchCell(c);c.detailTextLabel.numberOfLines=2;TAPPhoneBridge *b=TAPPhoneBridge.shared;
 if(_mode==2){c.textLabel.text=@[TIOText(@"复制完整开发任务"),TIOText(@"复制 Skill 安装命令"),TIOText(@"仪表盘与 App SDK 文档"),TIOText(@"Server 与发布边界")][p.row];c.detailTextLabel.text=@[TIOText(@"交给 Agent：开发、打包、校验、导入"),TIOText(@"由你确认后安装到自己的 Agent"),TIOText(@"API、Schema、ZIP、测试与 GitHub 分发"),TIOText(@"查看快照更新、权限和已知限制")][p.row];c.imageView.image=[UIImage systemImageNamed:@[@"doc.on.doc",@"terminal",@"book.closed",@"server.rack"][p.row]];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(_mode==1){NSDictionary *item=p.section?GalleryItems()[p.row]:Builtins()[p.row];c.textLabel.text=item[@"name"];c.detailTextLabel.text=p.section?[NSString stringWithFormat:TIOText(@"%@ · 离线模板\n%@"),item[@"category"],item[@"purpose"]]:item[@"detail"];c.detailTextLabel.numberOfLines=UIContentSizeCategoryIsAccessibilityCategory(t.traitCollection.preferredContentSizeCategory)?0:3;c.accessibilityIdentifier=[(p.section?@"recipe-":@"builtin-")stringByAppendingString:p.section?item[@"id"]:item[@"resource"]];if(p.section){c.imageView.image=[UIImage systemImageNamed:item[@"symbol"]]?:[UIImage systemImageNamed:@"app"] ;c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;}else{NSDictionary *pkg=BuiltinPackage(p.row,nil);TAPPreview *preview=[[TAPPreview alloc]initWithFrame:CGRectMake(0,0,108,36)];preview.document=pkg[@"document"];preview.layer.cornerRadius=5;preview.clipsToBounds=YES;c.accessoryView=preview;}return c;}
 if(!p.section){c.textLabel.text=p.row?(_importing?TIOText(@"正在校验…"):TIOText(@"导入应用 ZIP")):(b.busy?TIOText(@"正在等待眼镜…"):TIOText(@"查询四槽状态"));c.detailTextLabel.text=p.row?TIOText(@"预览每页、核对权限与 SHA-256 后安装"):TIOText(@"只读查询，不启动应用、不自动刷固件");c.imageView.image=[UIImage systemImageNamed:p.row?@"square.and.arrow.down":@"arrow.clockwise"];}else{id row=b.snapshot?b.snapshot[@"slots"][p.row]:nil;BOOL live=[row isKindOfClass:NSDictionary.class]&&![row[@"tombstone"]boolValue];c.textLabel.text=live?row[@"name"]:[NSString stringWithFormat:TIOText(@"槽位 %ld · %@"),(long)p.row+1,b.snapshot?TIOText(@"空闲"):TIOText(@"未读取")];c.detailTextLabel.text=live?[NSString stringWithFormat:@"%@ · v%@%@",row[@"id"],row[@"version"],[b.snapshot[@"activeSlot"]integerValue]==p.row?TIOText(@" · 正在运行"):@""]:TIOText(@"从手机导入，眼镜“我的应用”中打开");c.imageView.image=[UIImage systemImageNamed:live?@"app.dashed":@"plus.app"];c.accessoryType=live?UITableViewCellAccessoryDisclosureIndicator:UITableViewCellAccessoryNone;}return c;}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{[t deselectRowAtIndexPath:p animated:YES];if(_mode==2){if(p.row==0)CopyPrompt(self,DeveloperPrompt());else if(p.row==1)CopyPrompt(self,@"npx skills add dingyifei/Turbo-IO --skill turboio-developer -g");else if(p.row==2)[UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://github.com/dingyifei/Turbo-IO/blob/main/docs/DEVELOPER_ECOSYSTEM.md"] options:@{} completionHandler:nil];else Notice(self,TIOText(@"common.editor.appFlowPrompt"));return;}if(_mode==1){if(p.section){TAPRecipe *v=[[TAPRecipe alloc]initWithStyle:UITableViewStyleInsetGrouped];v.item=GalleryItems()[p.row];[self.navigationController pushViewController:v animated:YES];}else{NSString *error=nil;NSDictionary *package=BuiltinPackage(p.row,&error);if(!package){Notice(self,error?:TIOText(@"common.editor.samplePackageMissing"));return;}TAPReview *review=[TAPReview new];review.package=package;[self.navigationController pushViewController:review animated:YES];}return;}TAPPhoneBridge *b=TAPPhoneBridge.shared;if(b.busy||_importing){Notice(self,TIOText(@"common.editor.operationInProgress"));return;}if(!p.section){if(!p.row){[b query];return;}UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[UTTypeZIP] asCopy:NO];picker.delegate=self;picker.allowsMultipleSelection=NO;[self presentViewController:picker animated:YES completion:nil];return;}
 id row=b.snapshot?b.snapshot[@"slots"][p.row]:nil;if(![row isKindOfClass:NSDictionary.class]||[row[@"tombstone"]boolValue])return;if(!b.ready){Notice(self,TIOText(@"common.editor.querySlotsAgain"));return;}NSString *peer=[b.peer copy];unsigned slot=(unsigned)p.row;TIOChoose(self,row[@"name"],TIOText(@"common.editor.appSlotDetail"),@[TIOText(@"common.editor.appOpen"),TIOText(@"common.editor.appStop"),TIOText(@"common.editor.appUninstall")],-1,[NSIndexSet indexSetWithIndex:2],^(NSInteger index){unsigned op=[@[@3,@4,@5][index] unsignedIntValue];if(![peer isEqual:b.peer]){Notice(self,TIOText(@"设备变化，未发送。"));return;}[b operate:op slot:slot expected:row];});}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls{if(urls.count!=1||_importing)return;_importing=YES;[self refresh];NSURL *url=urls[0];__weak typeof(self) weak=self;dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{BOOL scoped=[url startAccessingSecurityScopedResource];__block NSData *zip=nil;NSFileCoordinator *coordinator=[[NSFileCoordinator alloc]initWithFilePresenter:nil];[coordinator coordinateReadingItemAtURL:url options:0 error:nil byAccessor:^(NSURL *file){NSFileHandle *h=[NSFileHandle fileHandleForReadingFromURL:file error:nil];@try{zip=[h readDataUpToLength:24577 error:nil];}@finally{[h closeAndReturnError:nil];}}];if(scoped)[url stopAccessingSecurityScopedResource];NSString *error=nil;NSDictionary *package=TAPReadPackage(zip,&error);dispatch_async(dispatch_get_main_queue(),^{TAPLibrary *s=weak;if(!s)return;s.importing=NO;[s refresh];if(!s.view.window)return;if(!package){Notice(s,error?:TIOText(@"读取失败。请先把文件下载到本机后重试。"));return;}TAPReview *review=[TAPReview new];review.package=package;[s.navigationController pushViewController:review animated:YES];});});}
@end
UIViewController *TAPAppsController(void){return [[TAPLibrary alloc]initWithStyle:UITableViewStyleInsetGrouped];}
