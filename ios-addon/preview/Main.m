#import <UIKit/UIKit.h>
#import "ExperimentalOTAUI.h"
#import "OTAWizardModel.h"
#import "TIOLanguage.h"
#import "TIOConfirm.h"
#import "MenuLayoutUI.h"
#import "GlassesLockUI.h"
#import "BatteryInfoUI.h"
#import "TDPhoneUI.h"
#import "FlashDumpUI.h"
#import "GlassesShellUI.h"
#import "GlassesShotUI.h"
#import "HeadingProbeUI.h"
#import "RemindersUI.h"
#import "GlassesTestBenchUI.h"
#import "ResearchUI.h"
#import "EditorUI.h"
#import "EditorCrop.h"
#import "TIODesign.h"
#import "camera-v1/CameraUI.h"
#import "TIOKit.h"
#import "NotifReportUI.h"
#import "BoardUI.h"
#import <CommonCrypto/CommonDigest.h>
#include <stdio.h>
// Design-system gallery (docs/design-system): every token as TIODesign renders
// it, following the system appearance. DESIGN_SELFTEST compares the compiled
// UIKit values with the token tables.
static BOOL SameRGB(UIColor *color,UITraitCollection *traits,uint32_t want){
 CGFloat r=0,g=0,b=0,a=0;[[color resolvedColorWithTraitCollection:traits] getRed:&r green:&g blue:&b alpha:&a];
 uint32_t got=((uint32_t)lround(r*255)<<16)|((uint32_t)lround(g*255)<<8)|(uint32_t)lround(b*255);
 return got==want&&a==1;
}
static void DesignSelfTest(void){
 int bad=0;
 UITraitCollection *light=[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight];
 UITraitCollection *dark=[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark];
 for(NSInteger i=0;i<TIODesignColorTokenCount;i++){
  UIColor *c=TIODesignColor((TIODesignColorToken)i);
  if(!SameRGB(c,light,TIODesignColorRGB((TIODesignColorToken)i,NO))){bad++;fprintf(stderr,"DESIGN_BAD light %s\n",TIODesignColorName((TIODesignColorToken)i).UTF8String);}
  if(!SameRGB(c,dark,TIODesignColorRGB((TIODesignColorToken)i,YES))){bad++;fprintf(stderr,"DESIGN_BAD dark %s\n",TIODesignColorName((TIODesignColorToken)i).UTF8String);}
 }
 UITraitCollection *large=[UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryLarge];
 UITraitCollection *ax5=[UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
 for(NSInteger i=0;i<TIODesignTextStyleCount;i++){
  UIFont *f=TIODesignFontForTraits((TIODesignTextStyle)i,large);
  NSInteger css=TIODesignTextStyleCSSWeight((TIODesignTextStyle)i);
  NSString *name=f.fontName.lowercaseString;
  BOOL faceOK=css>=700?[name containsString:@"bold"]&&![name containsString:@"semibold"]:css>=600?[name containsString:@"semibold"]:css>=500?[name containsString:@"medium"]:(![name containsString:@"bold"]&&![name containsString:@"medium"]);
  if(fabs(f.pointSize-TIODesignTextStyleSize((TIODesignTextStyle)i))>.01||!faceOK){bad++;fprintf(stderr,"DESIGN_BAD font %ld %.2f %s\n",(long)i,f.pointSize,f.fontName.UTF8String);}
  if(TIODesignFontForTraits((TIODesignTextStyle)i,ax5).pointSize<=f.pointSize){bad++;fprintf(stderr,"DESIGN_BAD scaling %ld\n",(long)i);}
 }
 for(NSInteger section=0;section<4;section++){
  UIImage *icon=TIODesignHubIcon(@"gearshape",section);
  uint32_t fills[4][2]={{TIODesignColorRGB(TIODesignColorAccentFill,NO),TIODesignColorRGB(TIODesignColorAccentFill,YES)},
   {TIODesignColorRGB(TIODesignColorTileAssistant,NO),TIODesignColorRGB(TIODesignColorTileAssistant,YES)},
   {TIODesignColorRGB(TIODesignColorTileMedia,NO),TIODesignColorRGB(TIODesignColorTileMedia,YES)},
   {TIODesignColorRGB(TIODesignColorTileDeveloper,NO),TIODesignColorRGB(TIODesignColorTileDeveloper,YES)}};
  for(int mode=0;mode<2;mode++){
   UIImage *variant=[icon.imageAsset imageWithTraitCollection:mode?dark:light];
   UIGraphicsImageRenderer *r=[[UIGraphicsImageRenderer alloc]initWithSize:variant.size];
   UIImage *flat=[r imageWithActions:^(UIGraphicsImageRendererContext *ctx){[variant drawAtPoint:CGPointZero];}];
   CGImageRef cg=flat.CGImage;CGDataProviderRef provider=CGImageGetDataProvider(cg);NSData *bytes=(__bridge_transfer NSData *)CGDataProviderCopyData(provider);
   const uint8_t *px=bytes.bytes;size_t row=CGImageGetBytesPerRow(cg),bpp=CGImageGetBitsPerPixel(cg)/8;size_t x=(size_t)(3*flat.scale),y=(size_t)(15*flat.scale);
   const uint8_t *q=px+y*row+x*bpp;
   BOOL bgra=(CGImageGetBitmapInfo(cg)&kCGBitmapByteOrderMask)==kCGBitmapByteOrder32Little;
   uint32_t got=bgra?((uint32_t)q[2]<<16)|((uint32_t)q[1]<<8)|q[0]:((uint32_t)q[0]<<16)|((uint32_t)q[1]<<8)|q[2];
   if(got!=fills[section][mode]){bad++;fprintf(stderr,"DESIGN_BAD hub icon section %ld %s got %06x want %06x\n",(long)section,mode?"dark":"light",got,fills[section][mode]);}
  }
 }
 fprintf(stderr,"DESIGN_SELFTEST %s %d\n",bad?"FAIL":"PASS",bad);fflush(stderr);
}

static UILabel *GalleryLabel(NSString *text,TIODesignTextStyle style,TIODesignColorToken color){
 UILabel *l=[UILabel new];l.text=text;l.font=TIODesignFont(style);l.textColor=TIODesignColor(color);l.numberOfLines=0;l.adjustsFontForContentSizeCategory=YES;return l;
}
static UIViewController *TokensSample(void){
 UIViewController *page=[UIViewController new];page.title=@"Design tokens";page.view.backgroundColor=TIODesignColor(TIODesignColorBg);
 UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;[page.view addSubview:scroll];
 UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=TIOSpace4;stack.translatesAutoresizingMaskIntoConstraints=NO;
 stack.layoutMarginsRelativeArrangement=YES;stack.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(TIOSpace4,TIOSpace4,TIOSpace8,TIOSpace4);[scroll addSubview:stack];
 [NSLayoutConstraint activateConstraints:@[
  [scroll.topAnchor constraintEqualToAnchor:page.view.safeAreaLayoutGuide.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:page.view.bottomAnchor],
  [scroll.leadingAnchor constraintEqualToAnchor:page.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:page.view.trailingAnchor],
  [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
  [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor]]];
 NSArray<NSString *> *styles=@[@"Large title",@"Title 2",@"Title 3",@"Headline",@"Body",@"Subheadline",@"Footnote",@"Caption"];
 for(NSInteger i=0;i<TIODesignTextStyleCount;i++)[stack addArrangedSubview:GalleryLabel(styles[i],(TIODesignTextStyle)i,TIODesignColorLabel)];
 [stack addArrangedSubview:GalleryLabel(@"Secondary label",TIODesignTextStyleSubheadline,TIODesignColorLabelSecondary)];
 UIStackView *swatches=[UIStackView new];swatches.spacing=TIOSpace2;swatches.distribution=UIStackViewDistributionFillEqually;
 TIODesignColorToken swatchTokens[]={TIODesignColorBgRaised,TIODesignColorBgSunken,TIODesignColorAccent,TIODesignColorAccentSoft,TIODesignColorStatusOk,TIODesignColorStatusWarn,TIODesignColorStatusDanger};
 for(size_t i=0;i<sizeof swatchTokens/sizeof *swatchTokens;i++){
  UIView *v=[UIView new];v.backgroundColor=TIODesignColor(swatchTokens[i]);v.layer.cornerRadius=TIORadiusSM;v.layer.borderWidth=1;v.layer.borderColor=TIODesignColor(TIODesignColorSeparator).CGColor;
  [v.heightAnchor constraintEqualToConstant:TIOHitMin].active=YES;[swatches addArrangedSubview:v];
 }
 [stack addArrangedSubview:swatches];
 NSArray *roles=@[@"Start navigation",@"Open Apple Maps",@"Remove route",@"Erase everything"];
 for(NSInteger i=0;i<4;i++){UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:roles[i] forState:UIControlStateNormal];b.translatesAutoresizingMaskIntoConstraints=NO;TIODesignStyleButton(b,(TIODesignButtonRole)i);b.accessibilityIdentifier=[NSString stringWithFormat:@"tokens-button-%ld",(long)i];[stack addArrangedSubview:b];}
 UIStackView *pills=[UIStackView new];pills.axis=UILayoutConstraintAxisVertical;pills.spacing=TIOSpace2;pills.alignment=UIStackViewAlignmentLeading;
 [pills addArrangedSubview:TIODesignStatusPill(TIODesignStatusOk,@"Connected")];[pills addArrangedSubview:TIODesignStatusPill(TIODesignStatusWarn,@"Update ready")];
 [pills addArrangedSubview:TIODesignStatusPill(TIODesignStatusDanger,@"Failed")];[pills addArrangedSubview:TIODesignStatusPill(TIODesignStatusNeutral,@"Idle")];
 [stack addArrangedSubview:pills];
 UITableViewCell *row=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];row.textLabel.text=@"Show on glasses";row.detailTextLabel.text=@"Apple Maps turn-by-turn";
 row.accessoryType=UITableViewCellAccessoryDisclosureIndicator;TIODesignStyleRow(row);row.layer.cornerRadius=TIORadiusLG/2;row.clipsToBounds=YES;[row.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin+TIOSpace4].active=YES;[stack addArrangedSubview:row];
 UILabel *glasses=[UILabel new];glasses.text=@"Turn right";glasses.font=TIODesignLegacyFont(TIOLensTitleSize,UIFontWeightMedium);glasses.textColor=TIODesignColor(TIODesignColorLensFull);glasses.textAlignment=NSTextAlignmentCenter;
 UIView *lens=TIODesignLensPreviewCard(glasses,@"Glasses preview: Turn right in 100 metres",NO);[stack addArrangedSubview:lens];
 [stack addArrangedSubview:TIODesignEmptyState(@"eyeglasses",@"Glasses not connected",@"Turn them on and bring them near the phone.",@"Open settings",^{})];
 return page;
}

extern UIViewController *TIOCreateTurboPreview(void);
extern UIViewController *TMMusicController(void);
extern UIViewController *TMMusicPreviewController(NSString *fixture);
extern UIViewController *TIOFocusPreviewController(NSString *fixture);
extern NSDictionary *TIOPreviewOTAFixture(NSString *state);
extern UIViewController *TIOPreviewNavigationController(NSString *state);
extern NSDictionary *TIOPreviewNavigationFacts(UIViewController *panel);
extern UIViewController *TIOPreviewCaptionsController(NSString *fixture);
extern UIViewController *TIOPreviewKitController(NSString *name);
extern NSDictionary *TIOPreviewKitSettleFacts(void);
extern NSArray<NSString *> *TIOGlassesLockPreviewSent(void);
extern BOOL TIOPreviewOpenHub(UINavigationController *hub,NSString *key);
extern UIViewController *TIOPreviewRecordingsController(NSString *fixture);
extern NSDictionary *TIOPreviewRemindersFacts(NSString *state);
extern void TIOPreviewUseSavedSettings(void);
extern void TIOPreviewUseHermes(BOOL tasks);
extern void TIOPreviewStartTrip(void);

static BOOL HasArgument(NSString *name) {
    return [NSProcessInfo.processInfo.arguments containsObject:name];
}

static NSString *Argument(NSString *name) {
    NSArray<NSString *> *args=NSProcessInfo.processInfo.arguments;
    NSUInteger index=[args indexOfObject:name];
    return index!=NSNotFound && index+1<args.count ? args[index+1] : nil;
}

static void Visit(UIView *root,void(^block)(UIView *view)) {
    if (!root) return;
    block(root);
    for (UIView *child in root.subviews) Visit(child,block);
}

static BOOL EffectivelyHidden(UIView *view) {
    for (UIView *cursor=view;cursor;cursor=cursor.superview) {
        if (cursor.hidden || cursor.alpha<=.01) return YES;
    }
    return NO;
}

// The page's title as the navigation bar draws it: a crowded bar drops or squeezes the title label, so this reports the
// label carrying the title, whether it is drawn and whether it has its full width.
static NSDictionary *BarTitleFacts(UIViewController *controller) {
    UINavigationBar *bar=controller.navigationController.navigationBar;NSString *title=controller.navigationItem.title?:controller.title;
    if (!bar || !title.length) return @{};
    __block UILabel *found=nil;
    void (^look)(UIView *)=^(UIView *view){if (!found && [view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqual:title] && !EffectivelyHidden(view) && view.bounds.size.width>0) found=(UILabel *)view;};
    Visit(bar,look);
    if (!found) Visit(bar.window,look);   // a large title with a look of the page's own is not among the bar's views
    if (!found) return @{@"title":title,@"shown":@NO};
    CGRect frame=[found convertRect:found.bounds toView:nil];CGFloat least=found.adjustsFontSizeToFitWidth?found.minimumScaleFactor:1;   // it may shrink that far
    return @{@"title":title,@"shown":@YES,@"whole":@(frame.size.width+.5>=found.intrinsicContentSize.width*least),@"frame":@[@(frame.origin.x),@(frame.origin.y),@(frame.size.width),@(frame.size.height)]};
}

static UITableView *FindTable(UIViewController *controller) {
    if ([controller isKindOfClass:UITableViewController.class]) return ((UITableViewController *)controller).tableView;
    __block UITableView *found=nil;
    Visit(controller.view,^(UIView *view){if (!found && [view isKindOfClass:UITableView.class]) found=(UITableView *)view;});
    return found;
}

static NSString *HeaderTitle(UITableView *table,NSInteger section) {
    id<UITableViewDataSource> dataSource=table.dataSource;
    NSString *title=nil;
    if ([dataSource respondsToSelector:@selector(tableView:titleForHeaderInSection:)])
        title=[dataSource tableView:table titleForHeaderInSection:section];
    if (title.length) return title;
    id<UITableViewDelegate> delegate=table.delegate;
    UIView *header=[delegate respondsToSelector:@selector(tableView:viewForHeaderInSection:)] ?
        [delegate tableView:table viewForHeaderInSection:section] : nil;
    __block NSString *foldTitle=nil;
    Visit(header,^(UIView *view){
        if (foldTitle || ![view isKindOfClass:UIButton.class]) return;
        foldTitle=((UIButton *)view).configuration.title;
    });
    return foldTitle?:@"";
}

// The section a screen scrolls to, found by one of its rows so another group above it does not move the picture.
static NSIndexPath *RowPath(UITableView *table,NSString *identifier) {
    id<UITableViewDataSource> ds=table.dataSource;if (!ds) return nil;
    NSInteger sections=[ds respondsToSelector:@selector(numberOfSectionsInTableView:)]?[ds numberOfSectionsInTableView:table]:1;
    for (NSInteger section=0;section<sections;section++) for (NSInteger row=0;row<[ds tableView:table numberOfRowsInSection:section];row++) {
        NSIndexPath *path=[NSIndexPath indexPathForRow:row inSection:section];
        if ([[ds tableView:table cellForRowAtIndexPath:path].accessibilityIdentifier isEqual:identifier]) return path;
    }
    NSLog(@"WP5_ROW_NOT_FOUND %@",identifier);return nil;
}

// What VoiceOver reads for a shared-building-block row (TIOKit.h): the cell's one element. The Turbo pages' rows (hub-)
// and the rows of the pages built from the same row helpers: Glasses lock (lock-), Menu and wheel (knob-, layout-) and the
// camera page (camera-), whose zoom row is its own one element.
static BOOL HasAnyPrefix(NSString *identifier,NSArray<NSString *> *prefixes) {
    for (NSString *prefix in prefixes) if ([identifier hasPrefix:prefix]) return YES;
    return NO;
}
static NSDictionary *KitRowFacts(UITableViewCell *cell) {
    // rec-: the Recordings page's rows, built from the same helpers; music-: the Music page's Screen timeout row. battery-:
    // the Battery page's helper rows and Health table, whose cells are one element (the other battery pages' plain rows
    // add only their spoken words). notif-counts-: the value rows and Copy counts; a latest line is a plain row.
    NSString *identifier=cell.accessibilityIdentifier;
    BOOL helper=HasAnyPrefix(identifier,@[@"hub-",@"lock-",@"knob-",@"layout-",@"knowledge-",@"battery-",@"flash-dump-",@"notif-counts-",@"hermes-",@"board-"]);
    if (!HasAnyPrefix(identifier,@[@"kit-",@"camera-",@"rec-",@"music-",@"battery-health-"]) && !(helper && cell.accessibilityElements.count)) return @{};
    id element=cell.accessibilityElements.firstObject?:cell;
    UIAccessibilityTraits traits=[element accessibilityTraits];
    return @{@"axLabel":[element accessibilityLabel]?:@"",@"axValue":[element accessibilityValue]?:@"",
             @"axButton":@((traits&UIAccessibilityTraitButton)!=0),@"axSelected":@((traits&UIAccessibilityTraitSelected)!=0),
             @"axDimmed":@((traits&UIAccessibilityTraitNotEnabled)!=0),@"axAdjustable":@((traits&UIAccessibilityTraitAdjustable)!=0)};
}

// What VoiceOver gets from any row, whatever page or identifier: the elements the cell hands out (accessibilityElements), the
// first one's computed label, value and traits; a cell that hands out none is read by its shown texts (labels and text views,
// as UIKit composes a plain cell's label). Kept apart from KitRowFacts' ax fields so no other page's report changes.
static NSDictionary *SpokenRowFacts(UITableViewCell *cell) {
    NSArray *elements=cell.accessibilityElements;
    if (elements.count) {
        id element=elements.firstObject;UIAccessibilityTraits traits=[element accessibilityTraits];
        return @{@"voElements":@(elements.count),@"voLabel":[element accessibilityLabel]?:@"",@"voValue":[element accessibilityValue]?:@"",
                 @"voButton":@((traits&UIAccessibilityTraitButton)!=0),@"voDimmed":@((traits&UIAccessibilityTraitNotEnabled)!=0)};
    }
    NSMutableArray *texts=[NSMutableArray array];
    Visit(cell.contentView,^(UIView *view){
        if (EffectivelyHidden(view)) return;
        NSString *text=[view isKindOfClass:UILabel.class]?((UILabel *)view).text:[view isKindOfClass:UITextView.class]?((UITextView *)view).text:nil;
        if (text.length) [texts addObject:text];
    });
    return @{@"voElements":@0,@"voLabel":[texts componentsJoinedByString:@", "],@"voValue":@"",@"voButton":@NO,@"voDimmed":@(!cell.userInteractionEnabled)};
}

// The shared building blocks outside table rows (card, strips, tiles, form fields, footers, Save): label, value, traits and
// where they sit on screen, so the matrix can check the composed labels, the 44 pt targets and the one-column tile grid.
// Home's card and tiles carry hub- identifiers (the tiles are named by their keys) and are recorded the same way, as are
// the Glasses lock page's state card and its buttons (lock-), the Menu and wheel page's layout save line and its Retry
// (layout-save, layout-retry), the camera page's buttons and status line (camera-) and the Live captions pills (captions-).
static NSArray *KitFacts(UIViewController *controller) {
    NSMutableArray *facts=[NSMutableArray array];
    Visit(controller.view,^(UIView *view){
        NSString *identifier=view.accessibilityIdentifier;
        BOOL layoutLine=[identifier isEqual:@"layout-save"]||[identifier isEqual:@"layout-retry"];
        // focus- and apps-: the focus timer's duration, clock and End and reset; My apps' tabs and headline. battery-: the
        // Battery page's gauges, status pill and empty state, recorded when they are one element. confirm-: a confirm
        // sheet's words and buttons; info-: an (i) sheet's headings and paragraphs.
        if (!(HasAnyPrefix(identifier,@[@"kit-",@"camera-",@"rec-",@"captions-",@"focus-",@"apps-",@"confirm-",@"info-",@"music-control-",@"board-"])||(HasAnyPrefix(identifier,@[@"hub-",@"lock-",@"battery-"])&&view.isAccessibilityElement)||layoutLine) || [view isKindOfClass:UITableViewCell.class]) return;
        CGRect frame=[view convertRect:view.bounds toView:nil];
        NSMutableDictionary *fact=[@{@"id":identifier,@"label":view.accessibilityLabel?:@"",@"value":view.accessibilityValue?:@"",
            @"button":@((view.accessibilityTraits&UIAccessibilityTraitButton)!=0),@"element":@(view.isAccessibilityElement),@"hidden":@(EffectivelyHidden(view)),
            @"enabled":@(![view isKindOfClass:UIControl.class]||((UIControl *)view).enabled),
            @"frame":@[@(CGRectGetMinX(frame)),@(CGRectGetMinY(frame)),@(CGRectGetWidth(frame)),@(CGRectGetHeight(frame))]} mutableCopy];
        if ([view isKindOfClass:UITextField.class]) {
            UITextField *field=(UITextField *)view;
            fact[@"text"]=field.isSecureTextEntry?@"":field.text?:@"";fact[@"secure"]=@(field.isSecureTextEntry);
            fact[@"placeholder"]=field.attributedPlaceholder.string?:field.placeholder?:@"";
        } else if ([view isKindOfClass:UITextView.class]) fact[@"text"]=((UITextView *)view).text?:@"";
        // What a plain label or button shows: UIKit gives them their spoken words only while an assistive technology runs.
        else if ([view isKindOfClass:UILabel.class]) fact[@"text"]=((UILabel *)view).text?:@"";
        else if ([view isKindOfClass:UIButton.class]) fact[@"text"]=((UIButton *)view).configuration.title?:[(UIButton *)view titleForState:UIControlStateNormal]?:@"";
        else if ([view isKindOfClass:UISegmentedControl.class]) {
            // A page's segments: their titles and the one shown (hidden behind a menu at accessibility sizes).
            UISegmentedControl *control=(UISegmentedControl *)view;NSMutableArray *titles=[NSMutableArray array];
            for (NSInteger i=0;i<control.numberOfSegments;i++) [titles addObject:[control titleForSegmentAtIndex:i]?:@""];
            fact[@"segments"]=titles;fact[@"selected"]=@(control.selectedSegmentIndex);
        }
        [facts addObject:fact];
    });
    // The bar's buttons in their order, the outer one first (rightBarButtonItems).
    for (UIBarButtonItem *item in controller.navigationItem.rightBarButtonItems)
        if (HasAnyPrefix(item.accessibilityIdentifier,@[@"kit-",@"hub-",@"info-",@"board-"])) [facts addObject:@{@"id":item.accessibilityIdentifier,@"label":item.title?:item.accessibilityLabel?:@"",@"enabled":@(item.enabled),@"bar":@YES}];
    return facts;
}

static NSDictionary *ReportFor(UIViewController *controller) {
    [controller loadViewIfNeeded];
    UITableView *table=FindTable(controller);
    NSMutableArray *sections=[NSMutableArray array];
    if (table) {
        id<UITableViewDataSource> dataSource=table.dataSource;
        NSInteger sectionCount=[dataSource respondsToSelector:@selector(numberOfSectionsInTableView:)] ?
            [dataSource numberOfSectionsInTableView:table] : 1;
        for (NSInteger section=0;section<sectionCount;section++) {
            NSMutableArray *rows=[NSMutableArray array];
            NSInteger count=[dataSource tableView:table numberOfRowsInSection:section];
            for (NSInteger row=0;row<count;row++) {
                NSIndexPath *path=[NSIndexPath indexPathForRow:row inSection:section];
                UITableViewCell *cell=[table cellForRowAtIndexPath:path]?:[dataSource tableView:table cellForRowAtIndexPath:path];
                // A row helper's cell has no text labels of its own: its one element carries the title and the value.
                NSDictionary *kitRow=KitRowFacts(cell);
                NSMutableDictionary *row=[@{@"id":cell.accessibilityIdentifier?:@"",
                                  @"title":cell.textLabel.text?:kitRow[@"axLabel"]?:@"",
                                  @"status":cell.detailTextLabel.text?:kitRow[@"axValue"]?:@"",
                                  @"enabled":@(cell.userInteractionEnabled),
                                  @"movable":@([dataSource respondsToSelector:@selector(tableView:canMoveRowAtIndexPath:)]&&[dataSource tableView:table canMoveRowAtIndexPath:path]),
                                  @"speedStep":[cell.accessoryView isKindOfClass:UISegmentedControl.class]?@(((UISegmentedControl *)cell.accessoryView).selectedSegmentIndex):NSNull.null,
                                  @"switchOn":[cell.accessoryView isKindOfClass:UISwitch.class]?@(((UISwitch *)cell.accessoryView).on):NSNull.null,
                                  @"stepperValue":[cell.accessoryView isKindOfClass:UIStepper.class]?@(((UIStepper *)cell.accessoryView).value):NSNull.null,
                                  @"stepperEnabled":[cell.accessoryView isKindOfClass:UIStepper.class]?@(((UIStepper *)cell.accessoryView).enabled):NSNull.null,
                                  @"accessory":@(table.editing?cell.editingAccessoryType:cell.accessoryType),
                                  @"editingSwitch":@([cell.editingAccessoryView isKindOfClass:UISwitch.class]),
                                  @"rendered":@([table cellForRowAtIndexPath:path]!=nil)} mutableCopy];
                [row addEntriesFromDictionary:kitRow];[row addEntriesFromDictionary:SpokenRowFacts(cell)];[rows addObject:row];
            }
            NSString *footer=[dataSource respondsToSelector:@selector(tableView:titleForFooterInSection:)]?[dataSource tableView:table titleForFooterInSection:section]:nil;
            // shownTitle: what the header on screen says (null when it is not on screen), which a missed reload leaves stale.
            UITableViewHeaderFooterView *shown=[table headerViewForSection:section];
            id shownTitle=shown?(shown.textLabel.text?:@""):NSNull.null;
            [sections addObject:@{@"title":HeaderTitle(table,section),@"shownTitle":shownTitle,@"footer":footer?:@"",@"rows":rows}];
        }
    }
    __block NSString *subtitle=@"",*otaReason=@"";
    // The firmware wizard's step-1 card (its label and value as VoiceOver reads them) and the tone and word of its pill.
    __block NSDictionary *otaCard=@{},*otaSummary=@{};
    NSMutableArray *buttons=[NSMutableArray array],*steps=[NSMutableArray array];
    Visit(controller.view,^(UIView *view){
        NSString *identifier=view.accessibilityIdentifier;
        if ([identifier isEqual:@"ota-subtitle"] && [view isKindOfClass:UILabel.class] && !EffectivelyHidden(view))
            subtitle=((UILabel *)view).text?:@"";
        if ([identifier isEqual:@"ota-reason"] && [view isKindOfClass:UILabel.class] && !EffectivelyHidden(view)) otaReason=((UILabel *)view).text?:@"";
        if ([identifier isEqual:@"ota-version-card"] && !EffectivelyHidden(view)) otaCard=@{@"label":view.accessibilityLabel?:@"",@"value":view.accessibilityValue?:@""};
        if ([identifier hasPrefix:@"ota-summary-"] && !EffectivelyHidden(view)) otaSummary=@{@"tone":[identifier substringFromIndex:12],@"word":view.accessibilityLabel?:@""};
        if ([identifier isEqual:@"ota-primary"] || [identifier isEqual:@"ota-secondary"]) {
            UIButton *button=[view isKindOfClass:UIButton.class]?(UIButton *)view:nil;
            if (button) [buttons addObject:@{@"id":identifier,
                @"title":button.configuration.title?:[button titleForState:UIControlStateNormal]?:@"",
                @"enabled":@(button.enabled),@"hidden":@(EffectivelyHidden(button))}];
        }
        if ([identifier hasPrefix:@"ota-step-"] && !EffectivelyHidden(view)) {
            [steps addObject:@{@"id":identifier,@"label":view.accessibilityLabel?:@"",
                               @"selected":@((view.accessibilityTraits&UIAccessibilityTraitSelected)!=0)}];
        }
    });
    // The menu layout screen: its segmented control, the lens preview's VoiceOver summary and the footnote under the control.
    __block NSDictionary *layout=@{};
    Visit(controller.view,^(UIView *view){
        if([view.accessibilityIdentifier isEqual:@"layout-segments"]&&[view isKindOfClass:UISegmentedControl.class]){
            UISegmentedControl *control=(UISegmentedControl *)view;NSMutableArray *segments=[NSMutableArray array];
            for(NSInteger i=0;i<control.numberOfSegments;i++)[segments addObject:@{@"title":[control titleForSegmentAtIndex:i]?:@"",@"enabled":@([control isEnabledForSegmentAtIndex:i]),@"selected":@(control.selectedSegmentIndex==i)}];
            NSMutableDictionary *facts=[layout mutableCopy];facts[@"segments"]=segments;layout=facts;
        }
        if([view.accessibilityIdentifier isEqual:@"layout-preview"]){
            NSMutableDictionary *facts=[layout mutableCopy];facts[@"preview"]=view.accessibilityLabel?:@"";facts[@"previewIsElement"]=@(view.isAccessibilityElement);
            facts[@"previewTiles"]=[view valueForKey:@"visible"]?:@[];facts[@"previewSingle"]=[view valueForKey:@"single"];layout=facts;
        }
    });
    if(layout.count&&table){NSMutableDictionary *facts=[layout mutableCopy];facts[@"footer"]=[table.dataSource respondsToSelector:@selector(tableView:titleForFooterInSection:)]?[table.dataSource tableView:table titleForFooterInSection:1]?:@"":@"";layout=facts;}
    // The picture of a dashboard page: what VoiceOver reads for it, and its bytes, which depend on neither the appearance nor the text size.
    __block NSDictionary *lens=@{};
    Visit(controller.view,^(UIView *view){
        if (lens.count||![view.accessibilityIdentifier isEqual:@"board-lens"]) return;
        CGImageRef image=NULL;for (CALayer *layer in view.layer.sublayers) if (layer.contents) {image=(__bridge CGImageRef)layer.contents;break;}
        NSData *bytes=image?CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(image))):NSData.data;
        unsigned char hash[CC_SHA256_DIGEST_LENGTH];CC_SHA256(bytes.bytes,(CC_LONG)bytes.length,hash);
        NSMutableString *sum=[NSMutableString string];for (int i=0;i<CC_SHA256_DIGEST_LENGTH;i++) [sum appendFormat:@"%02x",hash[i]];
        lens=@{@"summary":view.accessibilityValue?:@"",@"sha256":sum,@"page":[view valueForKey:@"pos"],@"element":@(view.isAccessibilityElement)};
    });
    NSString *screen=controller.navigationItem.title?:controller.title?:@"";
    NSString *style=controller.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark?@"dark":controller.traitCollection.userInterfaceStyle==UIUserInterfaceStyleLight?@"light":@"unspecified";
    CGSize window=controller.view.window.bounds.size;
    return @{@"screen":screen,@"controllerClass":NSStringFromClass(controller.class),@"navigation":TIOPreviewNavigationFacts(controller),@"barTitle":BarTitleFacts(controller),
             @"windowSize":@[@(window.width),@(window.height)],
             @"interfaceStyle":style,@"contentSizeCategory":controller.traitCollection.preferredContentSizeCategory?:@"",@"subtitle":subtitle,@"layout":layout,@"lens":lens,
             @"otaCard":otaCard,@"otaSummary":otaSummary,@"otaReason":otaReason,
             @"preferredLanguage":NSLocale.preferredLanguages.firstObject?:@"",@"deviceIO":@NO,@"hardwareValidated":@NO,
             @"sections":sections,@"buttons":buttons,@"steps":steps,@"editing":@(table.editing),@"selectionWhileEditing":@(table.allowsSelectionDuringEditing),
             @"kit":KitFacts(controller),@"kitSettle":TIOPreviewKitSettleFacts(),@"lockSent":TIOGlassesLockPreviewSent()};
}

static void WriteReport(UINavigationController *navigation,UIViewController *fallback) {
    UIViewController *visible=navigation?:fallback;
    for (NSUInteger depth=0;visible && depth<16;depth++) {
        if (visible.presentedViewController) {visible=visible.presentedViewController;continue;}
        if ([visible isKindOfClass:UINavigationController.class]) {
            UIViewController *top=((UINavigationController *)visible).topViewController;
            if (top && top!=visible) {visible=top;continue;}
        }
        if ([visible isKindOfClass:UITabBarController.class]) {
            UIViewController *selected=((UITabBarController *)visible).selectedViewController;
            if (selected && selected!=visible) {visible=selected;continue;}
        }
        break;
    }
    visible=visible?:fallback;
    NSDictionary *report=ReportFor(visible);
    NSURL *documents=[NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *file=[documents URLByAppendingPathComponent:@"ui-report.json"];
    NSData *data=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:nil];
    if (data && [data writeToURL:file atomically:YES]) NSLog(@"WP5_REPORT_WRITTEN");
    else NSLog(@"WP5_REPORT_FAILED");
}

// Opens a page or a row's screen the way a user gets there from Home (TIOPreviewOpenHub in Addon.m).
static void SelectHubKey(UINavigationController *navigation,NSString *key) {
    if (!key.length) return;
    if (!TIOPreviewOpenHub(navigation,key)) NSLog(@"WP5_PUSH_NOT_FOUND %@",key);
}

static void ScrollHubBottom(UINavigationController *navigation) {
    UITableView *table=FindTable(navigation.topViewController);
    id<UITableViewDataSource> dataSource=table.dataSource;
    if (!table || !dataSource) return;
    NSInteger sections=[dataSource respondsToSelector:@selector(numberOfSectionsInTableView:)] ?
        [dataSource numberOfSectionsInTableView:table] : 1;
    for (NSInteger section=sections-1;section>=0;section--) {
        NSInteger rows=[dataSource tableView:table numberOfRowsInSection:section];
        if (!rows) continue;
        [table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:rows-1 inSection:section]
                     atScrollPosition:UITableViewScrollPositionBottom animated:NO];
        break;
    }
}

// The row's switch turned on as a finger would: the row scrolled into view, the switch moved and its action sent. On, not
// over: a setting an earlier launch left on still asks, as the page's switch handler asks whenever it is turned on.
static void TurnOnSwitchRow(UIViewController *page,NSString *identifier) {
    UITableView *table=FindTable(page);id<UITableViewDataSource> dataSource=table.dataSource;if (!dataSource) return;
    NSInteger sections=[dataSource respondsToSelector:@selector(numberOfSectionsInTableView:)]?[dataSource numberOfSectionsInTableView:table]:1;
    for (NSInteger section=0;section<sections;section++) for (NSInteger row=0;row<[dataSource tableView:table numberOfRowsInSection:section];row++) {
        NSIndexPath *path=[NSIndexPath indexPathForRow:row inSection:section];
        if (![[[dataSource tableView:table cellForRowAtIndexPath:path] accessibilityIdentifier] isEqual:identifier]) continue;
        [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];[table layoutIfNeeded];
        __block UISwitch *toggle=nil;UITableViewCell *cell=[table cellForRowAtIndexPath:path];
        if (cell) Visit(cell,^(UIView *view){if (!toggle&&[view isKindOfClass:UISwitch.class]) toggle=(UISwitch *)view;});
        if ([cell.accessoryView isKindOfClass:UISwitch.class]) toggle=(UISwitch *)cell.accessoryView;
        if (!toggle) {NSLog(@"WP5_SWITCH_NOT_FOUND %@",identifier);return;}
        [toggle setOn:YES animated:NO];[toggle sendActionsForControlEvents:UIControlEventValueChanged];return;
    }
    NSLog(@"WP5_ROW_NOT_FOUND %@",identifier);
}

// The page's (i), tapped.
static void TapInfo(UIViewController *page) {
    for (UIBarButtonItem *item in page.navigationItem.rightBarButtonItems)
        if ([item.accessibilityIdentifier isEqual:@"info-button"]) {[UIApplication.sharedApplication sendAction:item.action to:item.target from:item forEvent:nil];return;}
    NSLog(@"WP5_INFO_NOT_FOUND %@",NSStringFromClass(page.class));
}

// A real UIKit alert reproduces the timing of a credential Save action. No
// private UIAlertAction invocation is needed: the helper is called at the
// same point, just before or just after an animated source dismissal starts.
static void RunConfirmRaceCase(UIViewController *host, NSUInteger index,
                               NSMutableArray<NSDictionary *> *results, dispatch_block_t finished);

// With hubOverHost off, Cuckoo covers the app's root with a full-screen page, which takes the root out of the window. A caller that names no page must still be seen.
static void RunConfirmCoveredCase(UIViewController *host, NSUInteger kind,
                                  NSMutableArray<NSDictionary *> *results, dispatch_block_t finished) {
    if (kind==3) { finished(); return; }
    NSString *kindName=@[@"notice",@"confirm",@"choose"][kind],*title=[NSString stringWithFormat:@"race-%@-covered",kindName];
    UIViewController *cover=[UIViewController new];
    cover.view.backgroundColor=UIColor.systemBackgroundColor;cover.modalPresentationStyle=UIModalPresentationFullScreen;
    [host presentViewController:cover animated:NO completion:^{
        __block NSUInteger callbackCount=0;
        BOOL covered=host.view.window==nil && cover.view.window!=nil;
        if (kind==0) TIONotice(nil,title,@"race-message");
        else if (kind==1) TIOConfirm(nil,title,@"race-message",TIOText(@"common.ok"),NO,^{callbackCount++;});
        else TIOChoose(nil,title,@"race-message",@[TIOText(@"common.ok")],0,[NSIndexSet indexSetWithIndex:0],^(NSInteger chosen) {
            (void)chosen; callbackCount++;
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.85*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIViewController *top=cover.presentedViewController;Class shown=kind==1?NSClassFromString(@"TIOConfirmSheet"):UIAlertController.class;
            BOOL onScreen=shown && [top isKindOfClass:shown] && top.view.window!=nil && [top.title isEqualToString:title];
            BOOL pass=covered && onScreen && callbackCount==0;
            [results addObject:@{@"kind":kindName,@"state":@"covered",@"pass":@(pass),
                                 @"sourceWasVisible":@(covered),@"noPrematureTarget":@YES,@"targetOnScreen":@(onScreen),
                                 @"observedTitle":onScreen?top.title:@"",@"callbackCount":@(callbackCount)}];
            [host dismissViewControllerAnimated:NO completion:^{ RunConfirmCoveredCase(host,kind+1,results,finished); }];
        });
    }];
}

static void FinishConfirmRace(NSArray<NSDictionary *> *results) {
    BOOL passed=results.count==9;
    for (NSDictionary *entry in results) passed=passed && [entry[@"pass"] boolValue];
    NSDictionary *report=@{@"pass":@(passed),@"cases":results};
    NSURL *documents=[NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *path=[documents URLByAppendingPathComponent:@"confirm-race-report.json"];
    NSData *data=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:nil];
    BOOL written=data && [data writeToURL:path atomically:YES];
    // With --report the same result is also the screen report, for a screenshot tool that reads only that file.
    if (HasArgument(@"--report")) [data writeToURL:[documents URLByAppendingPathComponent:@"ui-report.json"] atomically:YES];
    fprintf(stderr,"CONFIRM_RACE_%s %lu\n",passed&&written?"PASS":"FAIL",(unsigned long)results.count);
    fflush(stderr);
}

static void RunConfirmRaceCase(UIViewController *host, NSUInteger index,
                               NSMutableArray<NSDictionary *> *results, dispatch_block_t finished) {
    if (index==6) { RunConfirmCoveredCase(host,0,results,finished); return; }
    NSUInteger kind=index%3;
    BOOL dismissing=index>=3;
    NSString *kindName=@[@"notice",@"confirm",@"choose"][kind];
    NSString *state=dismissing?@"dismissing":@"active";
    NSString *targetTitle=[NSString stringWithFormat:@"race-%@-%@",kindName,state];
    UIAlertController *source=[UIAlertController alertControllerWithTitle:@"race-source" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [source addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text=@"invalid"; }];
    [source addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:source animated:YES completion:^{
        __block NSUInteger callbackCount=0;
        void (^invoke)(void)=^{
            UIViewController *from=dismissing?host:nil;
            if (kind==0) TIONotice(from,targetTitle,@"race-message");
            else if (kind==1) TIOConfirm(from,targetTitle,@"race-message",TIOText(@"common.ok"),YES,^{callbackCount++;});
            else TIOChoose(from,targetTitle,@"race-message",@[TIOText(@"common.ok")],0,[NSIndexSet indexSetWithIndex:0],^(NSInteger chosen) {
                (void)chosen; callbackCount++;
            });
        };
        BOOL sourceWasVisible=source.presentingViewController!=nil && source.view.window!=nil;
        if (dismissing) [source dismissViewControllerAnimated:YES completion:nil];
        invoke();
        BOOL noPrematureTarget=(source.presentedViewController==nil &&
            (host.presentedViewController==source || host.presentedViewController==nil));
        if (!dismissing) [source dismissViewControllerAnimated:YES completion:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.85*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            // A notice and a choice are alerts; a confirm is the confirm sheet (TIOConfirm.m), titled with its question.
            UIViewController *top=host.presentedViewController;Class shown=kind==1?NSClassFromString(@"TIOConfirmSheet"):UIAlertController.class;
            BOOL onScreen=shown && [top isKindOfClass:shown] && top.view.window!=nil && !top.isBeingDismissed;
            BOOL expected=onScreen && [top.title isEqualToString:targetTitle];
            BOOL pass=sourceWasVisible && noPrematureTarget && expected && callbackCount==0;
            [results addObject:@{@"kind":kindName,@"state":state,@"pass":@(pass),
                                 @"sourceWasVisible":@(sourceWasVisible),@"noPrematureTarget":@(noPrematureTarget),
                                 @"targetOnScreen":@(expected),
                                 @"observedTitle":onScreen?(top.title?:@""):@"",
                                 @"callbackCount":@(callbackCount)}];
            dispatch_block_t next=^{ RunConfirmRaceCase(host,index+1,results,finished); };
            if (host.presentedViewController) [host dismissViewControllerAnimated:NO completion:next];
            else dispatch_async(dispatch_get_main_queue(),next);
        });
    }];
}

@interface TurboPreviewDelegate : NSObject<UIApplicationDelegate,UIWindowSceneDelegate>
@property(nonatomic,strong) UIWindow *window;
@end

@implementation TurboPreviewDelegate
- (BOOL)application:(__unused UIApplication *)application didFinishLaunchingWithOptions:(__unused NSDictionary *)options {return YES;}
- (UISceneConfiguration *)application:(__unused UIApplication *)application
    configurationForConnectingSceneSession:(UISceneSession *)session options:(__unused UISceneConnectionOptions *)options {
    UISceneConfiguration *configuration=[[UISceneConfiguration alloc] initWithName:@"Preview" sessionRole:session.role];
    configuration.delegateClass=TurboPreviewDelegate.class;
    return configuration;
}
- (void)scene:(UIScene *)scene willConnectToSession:(__unused UISceneSession *)session options:(__unused UISceneConnectionOptions *)options {
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    self.window=[[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    UIViewController *host=[UIViewController new];
    host.view.backgroundColor=UIColor.systemBackgroundColor;
    self.window.rootViewController=host;
    [self.window makeKeyAndVisible];

    if (HasArgument(@"--confirm-race-test")) {
        fprintf(stderr,"PREVIEW_READY confirm-race %s\n",NSStringFromClass(host.class).UTF8String);
        fflush(stderr);
        NSMutableArray<NSDictionary *> *results=[NSMutableArray array];
        dispatch_async(dispatch_get_main_queue(),^{
            RunConfirmRaceCase(host,0,results,^{ FinishConfirmRace(results); });
        });
        return;
    }

    NSString *screen=Argument(@"--screen")?:@"hub";
    // The name the screen was asked by: the ready and nil lines print it, since shoot.sh waits for that full name, while
    // the -unset and -nokey suffixes are stripped from screen below so it still chooses the page.
    NSString *askedScreen=screen;
    // <screen>-unset: that screen with Custom model chosen and no endpoint, so nothing answers (push-mode-unset, settings-unset).
    // Addon.m reads the choice from previewAnswerMode; a registered default is not stored, and a launch argument still wins.
    if ([screen hasSuffix:@"-unset"]) {[NSUserDefaults.standardUserDefaults registerDefaults:@{@"previewAnswerMode":@2}];screen=[screen substringToIndex:screen.length-6];}
    // <screen>-nokey: Custom model chosen with an endpoint and a model saved but no key, which Save allows; a turn stops
    // before sending, so nothing answers either (push-mode-nokey, settings-nokey).
    if ([screen hasSuffix:@"-nokey"]) {[NSUserDefaults.standardUserDefaults registerDefaults:@{@"previewAnswerMode":@2,@"previewEndpoint":@"https://example.com/v1/chat/completions",@"previewModel":@"my-model"}];screen=[screen substringToIndex:screen.length-6];}
    // push-language-rayneo: the Language page with glasses that said they use the language set for them in RayNeo AI.
    if ([screen isEqual:@"push-language-rayneo"]) {TIOSetGlassesOwnLanguage(TIOLangEnglish);screen=@"push-language";}
    NSString *fixture=Argument(@"--ota-fixture");
    BOOL wizard=HasArgument(@"--ota-wizard");
    if (fixture) {
        NSDictionary *value=wizard?TIOOTAWizardFixture(fixture):TIOPreviewOTAFixture(fixture);
        NSData *data=value?[NSJSONSerialization dataWithJSONObject:value options:NSJSONWritingSortedKeys error:nil]:nil;
        NSString *json=data?[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]:@"null";
        fprintf(stderr,"PREVIEW_OTA_FIXTURE %s %s\n",fixture.UTF8String,json.UTF8String);
        fflush(stderr);
    }
    // push-<row key> opens that row's screen from Home through the pages on the way; glasses, settings and developer are
    // those pages themselves, and voice is Settings scrolled to its Voice group.
    BOOL pushScreen=[screen hasPrefix:@"push-"];
    // push-<row key>-saved: the same screen with the preview's saved settings (TIOPreviewUseSavedSettings in Addon.m).
    BOOL saved=pushScreen&&[screen hasSuffix:@"-saved"];if (saved) TIOPreviewUseSavedSettings();
    if ([screen isEqual:@"push-notifCounts-saved"]) TIONotifReportPreviewFill();   // the page with a few made-up arrivals
    BOOL pageScreen=[@[@"glasses",@"settings",@"developer"] containsObject:screen];
    // camera-running and camera-stopped are the camera page opened from Home in a state it reaches only with a camera and
    // glasses; camera-linklost is the running camera after the stock app reports its glasses' link lost; camera-quality is
    // its Quality choice, open over it.
    BOOL cameraScreen=[@[@"camera-running",@"camera-stopped",@"camera-linklost",@"camera-quality"] containsObject:screen];
    // knowledge-agent is the Knowledge page's Agent list, open over it; knowledge-legacy is the page with an agent an earlier
    // build let the user pick, which has no executor. Every other screen starts with none stored (Codex).
    BOOL knowledgeScreen=[@[@"knowledge-agent",@"knowledge-legacy"] containsObject:screen];
    NSUserDefaults *knowledge=[[NSUserDefaults alloc] initWithSuiteName:@"io.turboio.official-knowledge"];
    if ([screen isEqual:@"knowledge-legacy"]) [knowledge setObject:@"Hermes" forKey:@"agent"]; else [knowledge removeObjectForKey:@"agent"];
    // The Hermes page: hermes-tasks with made-up tasks, hermes-permission the page of the one that waits for an OK,
    // hermes-connection its saved connection. push-hermes and push-hermes-saved are the page without and with one.
    BOOL hermesScreen=[screen hasPrefix:@"hermes-"];
    if (hermesScreen) TIOPreviewUseHermes(![screen isEqual:@"hermes-connection"]);
    // confirm-<row key> is that row's page with its switch turned on, so the switch's confirm sheet is open over it;
    // info-<page or row key> is that page with its (i) open.
    BOOL confirmScreen=[screen hasPrefix:@"confirm-"],infoScreen=[screen hasPrefix:@"info-"];
    // confirm-<row key>-answered taps the sheet's action and confirm-<row key>-cancelled its Cancel, to see what each
    // answer leaves on the page once the sheet has gone (--answer-confirm on confirm-<row key> taps the action too).
    NSString *confirmAnswer=!confirmScreen?nil:[screen hasSuffix:@"-answered"]?@"answered":[screen hasSuffix:@"-cancelled"]?@"cancelled":HasArgument(@"--answer-confirm")?@"answered":nil;
    NSString *confirmKey=!confirmScreen?nil:[screen hasSuffix:@"-answered"]?[screen substringWithRange:NSMakeRange(8,screen.length-8-9)]:
        [screen hasSuffix:@"-cancelled"]?[screen substringWithRange:NSMakeRange(8,screen.length-8-10)]:[screen substringFromIndex:8];
    TIOSetUILanguageOverride(@"auto");
    // hub-running is Home during a trip and a focus timer (the timer's end is stored, so every other screen starts with
    // none); the other screens have nothing running.
    BOOL running=[screen isEqual:@"hub-running"];
    NSUserDefaults *focus=[[NSUserDefaults alloc] initWithSuiteName:@"org.turboio.addon.focus"];
    if (running) {[focus setDouble:NSDate.date.timeIntervalSince1970+24*60+30 forKey:@"end"];TIOPreviewStartTrip();}
    else [focus removeObjectForKey:@"end"];
    dispatch_async(dispatch_get_main_queue(),^{
        UIViewController *presented=nil;
        UINavigationController *navigation=nil;
        UIViewController *captionsPage=nil; // pushed from the hub after it is on screen
        UIViewController *recordingsPage=nil; // the same
        if (wizard || HasArgument(@"--hub") || ([screen isEqual:@"hub"]||running||[screen isEqual:@"voice"]||pushScreen||pageScreen||cameraScreen||knowledgeScreen||hermesScreen||confirmScreen||infoScreen)) {
            if (wizard) TIOOTAWizardUseFixture(fixture?:@"ready-authorize");
            // --ota-package-late: the package check runs, then fails before the wizard's next tick, with the same rows open.
            if (wizard && HasArgument(@"--ota-package-late")) {
                TIOOTAWizardSetFixturePackage(NSNull.null);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{TIOOTAWizardSetFixturePackage(@NO);});
            }
            UIViewController *hub=TIOCreateTurboPreview();
            if ([hub isKindOfClass:UINavigationController.class]) {
                navigation=(UINavigationController *)hub;
                presented=hub;
            }
        } else if ([screen hasPrefix:@"editor-"]) {
            // Pages of the dashboard editor that no hub row opens directly.
            UIViewController *page=TCEPreviewController([screen substringFromIndex:7]);
            if ([page isKindOfClass:UINavigationController.class]) navigation=(UINavigationController *)page;
            else if (page) navigation=TIOCreateTurboHub(page);
            presented=navigation;
        } else if ([screen hasPrefix:@"kit-"]) {
            // The shared building blocks (TIOKit.h) with example content: kit-home, kit-settings, kit-choice, kit-form.
            UIViewController *page=TIOPreviewKitController([screen substringFromIndex:4]);
            if ([page isKindOfClass:UINavigationController.class]) navigation=(UINavigationController *)page;
            presented=navigation;
        } else if ([screen isEqual:@"tokens"]) {DesignSelfTest();navigation=[[UINavigationController alloc]initWithRootViewController:TokensSample()];presented=navigation;
        } else if ([screen isEqual:@"nav"]||[screen isEqual:@"nav-active"]) {
            // The real TIOMapKitNavigationPanel with a stub route; nav-active is the navigating state (End shown).
            UIViewController *page=TIOPreviewNavigationController([screen isEqual:@"nav-active"]?@"active":@"ready");
            if ([page isKindOfClass:UINavigationController.class]) navigation=(UINavigationController *)page;
            presented=navigation;
        } else if ([screen isEqual:@"captions"]) {
            // Pushed from the real hub, as production does, so the hub's navigation delegate styles it (its large title stays).
            captionsPage=TIOPreviewCaptionsController(Argument(@"--captions-fixture")?:@"listening");
            UIViewController *hub=captionsPage?TIOCreateTurboPreview():nil;
            if ([hub isKindOfClass:UINavigationController.class]) navigation=(UINavigationController *)hub;
            presented=navigation;
        } else if ([screen hasPrefix:@"recordings-"]) {
            // The Recordings page on one segment with canned lists (PreviewFixtures.m): recordings-text, recordings-lifelog,
            // recordings-files, recordings-lifelog-files, recordings-lifelog-busy. Pushed from the real hub as the Recordings tile pushes it.
            recordingsPage=TIOPreviewRecordingsController([screen substringFromIndex:11]);
            UIViewController *hub=recordingsPage?TIOCreateTurboPreview():nil;
            if ([hub isKindOfClass:UINavigationController.class]) navigation=(UINavigationController *)hub;
            presented=navigation;
        } else if ([screen isEqual:@"ota"]) {
            UIViewController *page=TIOExperimentalOTAController();
            if (page) navigation=[[UINavigationController alloc] initWithRootViewController:page];
            presented=navigation;
        } else if ([screen hasPrefix:@"bench-"]) {
            // The real Glasses test bench with canned values, scrolled to one section: bench-lyrics, bench-song, bench-card or bench-timer.
            UIViewController *page=TIOGlassesTestBenchPreviewController([screen substringFromIndex:6]);
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen isEqual:@"tiles"] || [screen hasPrefix:@"tiles-"]) {
            // Tile order with canned glasses: tiles, tiles-v2, tiles-v3, tiles-v4, tiles-unread, tiles-kept, tiles-leave and tiles-restore (TIOTileEditorPreviewController).
            UIViewController *page=TIOTileEditorPreviewController([screen isEqual:@"tiles"]?@"":[screen substringFromIndex:6]);
            if([page isKindOfClass:UINavigationController.class])navigation=(UINavigationController *)page;else if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen hasPrefix:@"focus-"]) {
            // The focus timer on a store of its own: focus-custom (a custom length kept, a session paused), focus-minutes (200 typed and saved),
            // focus-shortened (a session paused after its length was shortened), focus-paused (a new length saved while paused).
            UIViewController *page=TIOFocusPreviewController([screen substringFromIndex:6]);
            if([page isKindOfClass:UINavigationController.class])navigation=(UINavigationController *)page;presented=navigation;
        } else if ([screen hasPrefix:@"music-"]) {
            // The Music page with Screen timeout's choice page open (music-timeout) or a song from another app with the TMG25
            // controls row (music-controls).
            UIViewController *page=TMMusicPreviewController([screen substringFromIndex:6]);
            if(page)navigation=[[UINavigationController alloc] initWithRootViewController:page];presented=navigation;
        } else if ([screen isEqual:@"layout"] || [screen hasPrefix:@"layout-"] || [screen hasPrefix:@"knob-"]) {
            // The real Menu and wheel page with canned glasses: layout = TMG8 glasses (carousel stored), layout-tmg7 = older glasses,
            // layout-10722, layout-10722-rows and layout-unknown = Strix OS 1.0.7.22 or not known,
            // layout-failed, layout-unread and the wheel step's knob-tmg9, knob-tmg9-confirmed, knob-tmg9-failed, knob-tmg9-sending, knob-tmg9-left,
            // knob-tmg8 (see TIOMenuLayoutPreviewController).
            UIViewController *page=TIOMenuLayoutPreviewController([screen isEqual:@"layout"]?@"tmg8":[screen isEqual:@"layout-tmg7"]?@"tmg7":screen);
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen isEqual:@"board"] || [screen hasPrefix:@"board-"]) {
            // Glasses › Dashboard over glasses made up on the phone (BoardFixtures.inc says which screen shows what); push-board is the real
            // page without glasses.
            navigation=TIOCreateTurboHub(TIOBoardPreviewController(screen));presented=navigation;
        } else if ([screen hasPrefix:@"battery-"]) {
            // The real Battery page with canned glasses: battery-ok (both sides, TMG19), battery-tmg18 (4 pages, no hold),
            // battery-limit (TMG20 glasses holding both sides at the 80 % charge limit),
            // battery-right-unreadable (the right chip answers no register) and
            // battery-unsupported and battery-none (the unavailable page: glasses without the readout, no glasses); Battery lab
            // with battery-holding (TMG19 during a hold), battery-recording (the battery log on, one sample taken) and
            // battery-lab (as battery-limit); All readings with battery-readings; battery-limit-choice, the level list open over
            // the page; battery-limit-off (TMG20 glasses before a level is chosen); and battery-lab-tmg18,
            // battery-lab-right-unreadable, battery-lab-none and battery-readings-right-unreadable (Battery lab and All readings
            // with those glasses); battery-closed (the Battery page popped with All readings over it, while it reads: the
            // Glasses page under it says the readout stopped); battery-closed-background (the same after a trip to the
            // background and a pull to refresh in All readings).
            UIViewController *page=TIOBatteryPreviewController([screen substringFromIndex:8]);
            if([page isKindOfClass:UINavigationController.class])navigation=(UINavigationController *)page;
            else if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen hasPrefix:@"lock-"]) {
            // The real Glasses lock page with canned glasses: lock-off, lock-unlocked, lock-locked, lock-wrong (locked, 3 wrong tries),
            // lock-saved and lock-failed (After folding set to 10 min: stored, not saved), lock-unread (no answer yet),
            // lock-update (a glasses update was started), lock-nomotion (the worn switch on, glasses without head motion),
            // lock-unsupported and lock-none (the unavailable page: glasses without the lock, no glasses).
            UIViewController *page=TIOGlassesLockPreviewController([screen substringFromIndex:5]);
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen hasPrefix:@"reminders-"]) {
            // The real Reminders page with made-up facts (PreviewFixtures.m TIOPreviewRemindersFacts); no EventKit.
            UIViewController *page=TIORemindersPreviewController(TIOPreviewRemindersFacts([screen substringFromIndex:10]));
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen hasPrefix:@"flashcopy-"]) {
            // The real Flash copy page with canned glasses and a canned earlier run (FlashCopyFixtures.m); flashcopy-again is the
            // out-of-date copy with the question of its one button open. flashcopy-installer-a and -b: the installer's section
            // at the end of the page, with that answer.
            UIViewController *page=TIOFlashDumpPreviewController([screen isEqual:@"flashcopy-again"]?@"outdated":[screen substringFromIndex:10]);
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen hasPrefix:@"shell-"]) {
            // The real Glasses shell page with canned glasses (GlassesShellFixtures.m): shell-idle ready, shell-refused glasses without
            // the shell's caps bit, shell-result an ls answered (scrolled to its output), shell-error a cat the locked glasses refused.
            UIViewController *page=TIOGlassesShellPreviewController([screen substringFromIndex:6]);
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen hasPrefix:@"screenshot-"]) {
            // The real Glasses screenshot page with canned glasses (GlassesShotFixtures.m): screenshot-ready with no picture yet, -firmware
            // and -off greyed with the reason, -taken with a picture, -earlier with one and a later try that failed, -counting before one.
            UIViewController *page=TIOGlassesShotPreviewController([screen substringFromIndex:11]);
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen hasPrefix:@"heading-"]) {
            // The real Heading test page with canned glasses (HeadingProbeFixtures.m): heading-idle ready, heading-running with values and
            // two marks, heading-marks the same scrolled to them, heading-uncalibrated with values but no direction yet, heading-rejected after a refused calibration, heading-details the same scrolled to the calibration, heading-neutral without the glasses' word on their calibration, heading-silent without an answer, heading-refused after a refused start, heading-trip greyed because a trip runs.
            UIViewController *page=TIOHeadingProbePreviewController([screen substringFromIndex:8]);
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen isEqual:@"runtime"] || [screen isEqual:@"knob"] || [screen hasPrefix:@"runtime-"]) {
            // Developer › Glasses runtime; knob is its one-turn measurement, completed. runtime-backup and runtime-backup-<state> show
            // the recovery backup (-unreported: glasses whose firmware does not report it; -verified, -running and -previous: glasses
            // that send a refresh state), runtime-spare-bluetooth the Bluetooth
            // line, runtime-current the top of the page on current glasses. push-diagnosticsRuntime and info-diagnosticsRuntime are the real page and its (i), without glasses.
            NSString *part=[screen hasPrefix:@"runtime-"]?[screen substringFromIndex:8]:@"";
            NSString *runtimeFixture=Argument(@"--runtime-fixture")?:([screen isEqual:@"knob"]?@"completed":!part.length||[part isEqual:@"backup-unreported"]?@"normal":[part isEqual:@"current"]?@"backup":part);
            UIViewController *page=TDPhonePreviewController(runtimeFixture);
            if(page)navigation=TIOCreateTurboHub(page);presented=navigation;
        } else if ([screen isEqual:@"music"]) {
            UIViewController *page=TMMusicController();
            if (page) navigation=[[UINavigationController alloc] initWithRootViewController:page];
            presented=navigation;
        }
        if (!presented) {
            host.view.backgroundColor=UIColor.systemRedColor;
            fprintf(stderr,"PREVIEW_NIL %s\n",askedScreen.UTF8String);fflush(stderr);
            return;
        }
        presented.modalPresentationStyle=UIModalPresentationFullScreen;
        [host presentViewController:presented animated:NO completion:^{
            presented.view.accessibilityIdentifier=@"preview-ready";
            fprintf(stderr,"PREVIEW_READY %s %s\n",askedScreen.UTF8String,NSStringFromClass(presented.class).UTF8String);
            fflush(stderr);
            if (wizard) {
                [navigation pushViewController:TIOExperimentalOTAController() animated:NO];
                // --ota-step N taps step N in the strip (only a step the wizard lets the user reach opens); --ota-show-passed
                // then opens step 1's passed checks.
                NSString *otaStep=Argument(@"--ota-step");BOOL showPassed=HasArgument(@"--ota-show-passed");
                if (otaStep) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/3),dispatch_get_main_queue(),^{
                    Visit(navigation.topViewController.view,^(UIView *v){if([v.accessibilityIdentifier isEqual:[@"ota-step-" stringByAppendingString:otaStep]]&&[v isKindOfClass:UIControl.class])[(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];});
                });
                // After the step's table is laid out, as a user's tap would be.
                if (showPassed) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                    UITableView *table=FindTable(navigation.topViewController);id<UITableViewDataSource> ds=table.dataSource;
                    if (ds) for(NSInteger section=0;section<[ds numberOfSectionsInTableView:table];section++)for(NSInteger row=0;row<[ds tableView:table numberOfRowsInSection:section];row++){
                        NSIndexPath *ip=[NSIndexPath indexPathForRow:row inSection:section];
                        if([[[ds tableView:table cellForRowAtIndexPath:ip] accessibilityIdentifier] isEqual:@"ota-passed"]){[table.delegate tableView:table didSelectRowAtIndexPath:ip];return;}
                    }
                });
            } else if (captionsPage) {
                [navigation pushViewController:captionsPage animated:NO];
            } else if (recordingsPage) {
                [navigation pushViewController:recordingsPage animated:NO];
            } else if ([screen isEqual:@"hub"] || [screen isEqual:@"voice"] || pushScreen || pageScreen || cameraScreen || knowledgeScreen || hermesScreen || confirmScreen || infoScreen || HasArgument(@"--hub")) {
                NSString *key=pushScreen?[screen substringWithRange:NSMakeRange(5,screen.length-5-(saved?6:0))]:pageScreen?screen:cameraScreen?@"camera":knowledgeScreen?@"knowledge":hermesScreen?@"hermes":[screen isEqual:@"voice"]?@"settings":
                    confirmScreen?confirmKey:infoScreen?[screen substringFromIndex:5]:Argument(@"--push");
                if (key) SelectHubKey(navigation,key);
                // As a user's tap would, once the page has settled: the row's switch, or the page's (i).
                if (confirmScreen) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{TurnOnSwitchRow(navigation.topViewController,[@"hub-" stringByAppendingString:key]);});
                // Then the answer's button is tapped once the sheet is up; the report waits for the sheet to go (below).
                NSString *answerButton=[confirmAnswer isEqual:@"answered"]?@"confirm-action":confirmAnswer?@"confirm-cancel":nil;
                if (answerButton) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                    UIViewController *sheet=navigation.presentedViewController;if (!sheet) return;
                    Visit(sheet.view,^(UIView *v){if ([v.accessibilityIdentifier isEqual:answerButton]&&[v isKindOfClass:UIControl.class]) [(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];});
                });
                if (infoScreen) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{TapInfo(navigation.topViewController);});
                // After the push has settled, as the other screens' scrolls do: the page it lands on is then the top one.
                if (cameraScreen) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{TCCameraPreviewFixture(navigation.topViewController,[screen substringFromIndex:7]);});
                // The Agent row tapped, as a user opens the list.
                if ([screen isEqual:@"knowledge-agent"]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);[table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];});
                NSString *hermesRow=[screen isEqual:@"hermes-connection"]?@"hermes-connection":[screen isEqual:@"hermes-permission"]?@"hermes-task-1":nil;
                if (hermesRow) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);NSIndexPath *row=RowPath(table,hermesRow);if(row)[table.delegate tableView:table didSelectRowAtIndexPath:row];});
                // --form-text <field key>=<text>: typed into the form page just opened, to look at its error line and Save.
                NSString *typed=Argument(@"--form-text");NSRange split=typed?[typed rangeOfString:@"="]:NSMakeRange(NSNotFound,0);
                if (split.location!=NSNotFound) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{
                    TIOKitFormController *form=(TIOKitFormController *)navigation.topViewController;if (![form isKindOfClass:TIOKitFormController.class]) return;
                    [form.model setText:[typed substringFromIndex:NSMaxRange(split)] forKey:[typed substringToIndex:split.location]];[form reloadForm];
                });
            }
            // The group to look at, scrolled to its header: tile order's tiles, the one-turn measurement, the recovery backup.
            BOOL backupGroup=[screen hasPrefix:@"runtime-backup"];BOOL tileOrder=[screen isEqual:@"tiles"]||[screen isEqual:@"tiles-v2"]||[screen isEqual:@"tiles-v3"]||[screen isEqual:@"tiles-v4"];
            if(tileOrder||[screen isEqual:@"knob"]||backupGroup)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);NSInteger group=tileOrder?1:RowPath(table,backupGroup?@"backup-verdict":@"knob-start").section;if(table&&group){[table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:group] atScrollPosition:UITableViewScrollPositionTop animated:NO];CGPoint offset=table.contentOffset;offset.y=MAX(-table.adjustedContentInset.top,offset.y-36);[table setContentOffset:offset animated:NO];}});
            if([screen isEqual:@"runtime-spare-bluetooth"])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);NSIndexPath *row=RowPath(table,@"runtime-spare-bluetooth");if(row)[table scrollToRowAtIndexPath:row atScrollPosition:UITableViewScrollPositionMiddle animated:NO];});
            if([screen hasPrefix:@"flashcopy-installer-"])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);NSIndexPath *row=RowPath(table,@"flash-dump-installer");if(row)[table scrollToRowAtIndexPath:row atScrollPosition:UITableViewScrollPositionMiddle animated:NO];});
            if([screen isEqual:@"shell-result"])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);NSIndexPath *row=RowPath(table,@"glasses-shell-output");if(row)[table scrollToRowAtIndexPath:row atScrollPosition:UITableViewScrollPositionMiddle animated:NO];});
            if([screen isEqual:@"heading-details"])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);NSIndexPath *row=RowPath(table,@"heading-probe-sensor");if(row)[table scrollToRowAtIndexPath:row atScrollPosition:UITableViewScrollPositionBottom animated:NO];});
            if([screen isEqual:@"heading-marks"])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);NSIndexPath *row=RowPath(table,@"heading-probe-copy");if(row)[table scrollToRowAtIndexPath:row atScrollPosition:UITableViewScrollPositionBottom animated:NO];});
            // The one button of an out-of-date copy, tapped: its confirm sheet opens.
            if([screen isEqual:@"flashcopy-again"])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);NSIndexPath *row=RowPath(table,@"flash-dump-again");if(row)[table.delegate tableView:table didSelectRowAtIndexPath:row];});
            // More properties, tapped in the editor with a component selected.
            if([screen isEqual:@"editor-component"])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{SEL open=NSSelectorFromString(@"properties");UIViewController *page=navigation.topViewController;if([page respondsToSelector:open])[UIApplication.sharedApplication sendAction:open to:page from:nil forEvent:nil];});
            if(tileOrder)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.7*NSEC_PER_SEC)),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);[table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]];});
            if([screen isEqual:@"voice"])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{UITableView *table=FindTable(navigation.topViewController);id<UITableViewDataSource> ds=table.dataSource;for(NSInteger section=0;section<[ds numberOfSectionsInTableView:table];section++)for(NSInteger row=0;row<[ds tableView:table numberOfRowsInSection:section];row++){NSIndexPath *ip=[NSIndexPath indexPathForRow:row inSection:section];if([[[ds tableView:table cellForRowAtIndexPath:ip] accessibilityIdentifier] isEqual:@"hub-ttsSpeed"])[table scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionMiddle animated:NO];}});
            if (([screen isEqual:@"tokens"]||[screen isEqual:@"kit-home"])&&HasArgument(@"--scroll-bottom")) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{Visit(navigation.topViewController.view,^(UIView *v){if([v isKindOfClass:UIScrollView.class]&&![v isKindOfClass:UITableView.class]){UIScrollView *sv=(UIScrollView *)v;[sv setContentOffset:CGPointMake(0,MAX(0,sv.contentSize.height-sv.bounds.size.height+sv.adjustedContentInset.bottom)) animated:NO];}});});
            if (HasArgument(@"--scroll-bottom")) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{ScrollHubBottom(navigation);});
            // An answered confirm reports once the sheet has gone and the caller's work has run (tapped at 1.2 s). What the
            // answer saved is then put back, so the next launch starts from the settings this one found.
            NSString *previewSuite=@"io.turboio.research.preview";NSDictionary *saved=confirmAnswer?[NSUserDefaults.standardUserDefaults persistentDomainForName:previewSuite]?:@{}:nil;
            if (HasArgument(@"--report")) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((confirmAnswer?2.6:1.5)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                WriteReport(navigation,presented);if (saved) [NSUserDefaults.standardUserDefaults setPersistentDomain:saved forName:previewSuite];
            });
        }];
    });
}
@end

int main(int argc,char **argv) {
    @autoreleasepool {return UIApplicationMain(argc,argv,nil,NSStringFromClass(TurboPreviewDelegate.class));}
}
