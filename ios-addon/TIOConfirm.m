#import "TIOConfirm.h"
#import "TIOLanguage.h"
#import "ResearchUI.h"
#import "TIODesign.h"

static UIViewController *TIOPresentationSource(UIViewController *from);
static UIViewController *TIOWindowRoot(void);

// A confirm (docs/design-system/components/ConfirmSheet): a sheet as tall as its words, at most half the screen at the
// usual text sizes, with the title, the message, the action (red when it destroys something) and Cancel. Swiping it
// down cancels, as Cancel does.
@interface TIOConfirmSheet : UIViewController
- (instancetype)initWithTitle:(NSString *)title message:(NSString *)message action:(NSString *)action
                  destructive:(BOOL)destructive confirmed:(void(^)(void))confirmed;
@end

UIViewController *TIOTopController(void) {
    if (!NSThread.isMainThread) {
        __block UIViewController *result=nil;
        dispatch_sync(dispatch_get_main_queue(), ^{ result=TIOTopController(); });
        return result;
    }
    return TIOPresentationSource(TIOWindowRoot());
}

static UIViewController *TIOWindowRoot(void) {
    UIWindow *window=nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState!=UISceneActivationStateForegroundActive || ![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *candidate in ((UIWindowScene *)scene).windows) {
            if (candidate.isKeyWindow) { window=candidate; break; }
        }
        if (window) break;
    }
    // The host app also uses the legacy application-window lifecycle.
    if (!window) for (UIWindow *candidate in UIApplication.sharedApplication.windows) {
        if (candidate.isKeyWindow) { window=candidate; break; }
    }
    return window.rootViewController;
}

static UIViewController *TIOPresentationSource(UIViewController *from) {
    // A page under a full-screen one has no window, but what it presents is on screen: Cuckoo covers the app's root like that.
    if (!from || (!from.view.window && !from.presentedViewController)) return nil;
    while (from.isBeingDismissed && from.presentingViewController) from=from.presentingViewController;
    while (from.presentedViewController && !from.presentedViewController.isBeingDismissed) {
        from=from.presentedViewController;
    }
    return from.isBeingDismissed ? nil : from;
}

static UIViewController *TIOPresenter(UIViewController *from) {
    UIViewController *source=TIOPresentationSource(from);
    return source ?: TIOTopController();
}

// UIAlertAction handlers can run before UIKit finishes dismissing the alert.
// Wait for the presentation relationship to end before invoking a caller's work.
static void TIOAfterAlertDismissal(UIViewController *alert, dispatch_block_t work) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!alert.presentingViewController) { work(); return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NSEC_PER_SEC/60)),
                       dispatch_get_main_queue(), ^{ TIOAfterAlertDismissal(alert, work); });
    });
}

// An action handler may run before UIKit removes its source alert. The caller
// can also pass the controller underneath an alert that is already dismissing.
// A confirm sheet waits like an alert: nothing is put over a question still open.
static UIViewController *TIOPresentationBlocker(UIViewController *from) {
    UIViewController *cursor=(from && from.view.window) ? from : TIOWindowRoot();
    for (NSUInteger depth=0;cursor && depth<32;depth++) {
        if (cursor.presentingViewController &&
            (cursor.isBeingDismissed || [cursor isKindOfClass:UIAlertController.class] ||
             [cursor isKindOfClass:TIOConfirmSheet.class])) return cursor;
        UIViewController *next=cursor.presentedViewController;
        if (!next || next==cursor) break;
        cursor=next;
    }
    return nil;
}

static void TIOPresentAfterDismissal(UIViewController *from, void(^present)(UIViewController *presenter)) {
    UIViewController *blocker=TIOPresentationBlocker(from);
    if (blocker) {
        // Retain the outgoing alert until its presentation relationship ends.
        TIOAfterAlertDismissal(blocker, ^{ TIOPresentAfterDismissal(from,present); });
        return;
    }
    UIViewController *presenter=TIOPresenter(from);
    if (presenter) present(presenter);
}

void TIONotice(UIViewController *from, NSString *title, NSString *message) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ TIONotice(from,title,message); });
        return;
    }
    TIOPresentAfterDismissal(from, ^(UIViewController *presenter) {
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:TIOText(@"common.ok") style:UIAlertActionStyleCancel handler:nil]];
        [presenter presentViewController:alert animated:YES completion:nil];
    });
}

void TIOConfirm(UIViewController *from, NSString *title, NSString *message,
                NSString *action, BOOL destructive, void(^confirmed)(void)) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ TIOConfirm(from,title,message,action,destructive,confirmed); });
        return;
    }
    TIOPresentAfterDismissal(from, ^(UIViewController *presenter) {
        TIOConfirmSheet *sheet=[[TIOConfirmSheet alloc] initWithTitle:title message:message action:action destructive:destructive confirmed:confirmed];
        [presenter presentViewController:sheet animated:YES completion:nil];
    });
}

static UILabel *TIOSheetLabel(NSString *text, TIODesignTextStyle style, TIODesignColorToken color) {
    UILabel *label=[UILabel new];label.text=text;label.numberOfLines=0;label.font=TIODesignFont(style);
    label.textColor=TIODesignColor(color);label.adjustsFontForContentSizeCategory=YES;return label;
}

static UIButton *TIOSheetButton(NSString *title, TIODesignButtonRole role, NSString *identifier) {
    UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];button.translatesAutoresizingMaskIntoConstraints=NO;
    [button setTitle:title forState:UIControlStateNormal];TIODesignStyleButton(button,role);
    button.titleLabel.numberOfLines=0;button.accessibilityLabel=title;button.accessibilityIdentifier=identifier;return button;
}

@implementation TIOConfirmSheet {
    NSString *_message,*_action;BOOL _destructive,_answered;void(^_confirmed)(void);
    UIScrollView *_scroll;UIStackView *_stack;CGFloat _fitted;
}
- (instancetype)initWithTitle:(NSString *)title message:(NSString *)message action:(NSString *)action
                  destructive:(BOOL)destructive confirmed:(void(^)(void))confirmed {
    if (!(self=[super initWithNibName:nil bundle:nil])) return nil;
    self.title=title;_message=[message copy];_action=[action copy];_destructive=destructive;_confirmed=[confirmed copy];
    self.modalPresentationStyle=UIModalPresentationPageSheet;
    UISheetPresentationController *sheet=self.sheetPresentationController;
    __weak typeof(self) weak=self;
    // As tall as the words and buttons; at the largest text sizes up to the full sheet, where the content scrolls.
    UISheetPresentationControllerDetent *fit=[UISheetPresentationControllerDetent customDetentWithIdentifier:@"tio.confirm.fit"
        resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
        CGFloat height=weak?[weak fittingHeight]:0;
        return height>0?MIN(height,context.maximumDetentValue):context.maximumDetentValue*.5;
    }];
    sheet.detents=@[fit];sheet.prefersGrabberVisible=YES;sheet.preferredCornerRadius=TIORadiusLG;
    return self;
}
- (void)loadView {
    UIView *view=[UIView new];view.backgroundColor=TIODesignColor(TIODesignColorBgRaised);
    UILabel *title=TIOSheetLabel(self.title,TIODesignTextStyleTitle3,TIODesignColorLabel);
    title.accessibilityTraits|=UIAccessibilityTraitHeader;title.accessibilityIdentifier=@"confirm-title";
    UIStackView *words=[[UIStackView alloc] initWithArrangedSubviews:@[title]];words.axis=UILayoutConstraintAxisVertical;words.spacing=TIOSpace2;
    if (_message.length) {
        UILabel *message=TIOSheetLabel(_message,TIODesignTextStyleSubheadline,TIODesignColorLabelSecondary);
        message.accessibilityIdentifier=@"confirm-message";[words addArrangedSubview:message];
    }
    // The words sit a little further in than the buttons, as in the drawing.
    words.layoutMarginsRelativeArrangement=YES;words.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(0,TIOSpace2,0,TIOSpace2);
    UIButton *act=TIOSheetButton(_action,_destructive?TIODesignButtonDestructiveFilled:TIODesignButtonPrimary,@"confirm-action");
    [act addTarget:self action:@selector(confirm) forControlEvents:UIControlEventTouchUpInside];
    UIButton *cancel=TIOSheetButton(TIOText(@"common.cancel"),TIODesignButtonSecondary,@"confirm-cancel");
    [cancel addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];
    _stack=[[UIStackView alloc] initWithArrangedSubviews:@[words,act,cancel]];_stack.axis=UILayoutConstraintAxisVertical;_stack.spacing=TIOSpace3;
    [_stack setCustomSpacing:TIOSpace5 afterView:words];_stack.translatesAutoresizingMaskIntoConstraints=NO;
    _scroll=[UIScrollView new];_scroll.translatesAutoresizingMaskIntoConstraints=NO;_scroll.alwaysBounceVertical=NO;
    [_scroll addSubview:_stack];[view addSubview:_scroll];
    UILayoutGuide *content=_scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_scroll.topAnchor constraintEqualToAnchor:view.topAnchor],[_scroll.bottomAnchor constraintEqualToAnchor:view.bottomAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],[_scroll.trailingAnchor constraintEqualToAnchor:view.trailingAnchor],
        [_stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:TIOSpace8],
        [_stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-TIOSpace4],
        [_stack.leadingAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.leadingAnchor constant:TIOSpace4],
        [_stack.trailingAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.trailingAnchor constant:-TIOSpace4]
    ]];
    self.view=view;
}
// The stack's height at the sheet's width, with the top inset above it and the space under it. The sheet adds the
// bottom safe area itself.
- (CGFloat)fittingHeight {
    [self loadViewIfNeeded];
    CGFloat width=self.view.bounds.size.width;
    if (width<=0) width=(self.presentingViewController.view.bounds.size.width?:UIScreen.mainScreen.bounds.size.width);
    CGSize size=[_stack systemLayoutSizeFittingSize:CGSizeMake(width-2*TIOSpace4,UILayoutFittingCompressedSize.height)
                      withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    return ceil(size.height+TIOSpace8+TIOSpace4);
}
// A new width or text size: the sheet takes the new height.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat height=[self fittingHeight];
    if (fabs(height-_fitted)<.5) return;
    _fitted=height;UISheetPresentationController *sheet=self.sheetPresentationController;
    [sheet animateChanges:^{[sheet invalidateDetents];}];
}
- (void)answer:(BOOL)confirmed {
    if (_answered) return;
    _answered=YES;void(^work)(void)=confirmed?_confirmed:nil;_confirmed=nil;
    [self dismissViewControllerAnimated:YES completion:nil];
    // The caller's work runs once the sheet has gone, as it did after an alert.
    if (work) TIOAfterAlertDismissal(self,work);
}
- (void)confirm {[self answer:YES];}
- (void)cancel {[self answer:NO];}
- (BOOL)accessibilityPerformEscape {[self answer:NO];return YES;}
@end

/* Where a choice list opens. On iOS 26 an iPhone action sheet is a popover at this rect. A scroll view's bounds move
   with its content, so a fixed point near the top of a table scrolled down lies above the screen and the list cannot
   be seen (C31 fixed the same thing for the charge limit list). The anchor is 100 pt below the top of what is on
   screen, under any bars: where it was before on a page that is not scrolled. */
static CGRect TIOChooseAnchor(UIView *view) {
    CGRect bounds=view.bounds;
    CGFloat top=CGRectGetMinY(bounds);
    if ([view isKindOfClass:UIScrollView.class]) top+=((UIScrollView *)view).adjustedContentInset.top;
    return CGRectMake(CGRectGetMidX(bounds),top+100,1,1);
}

void TIOChoose(UIViewController *from, NSString *title, NSString *message,
               NSArray<NSString *> *options, NSInteger selected, NSIndexSet *destructive,
               void(^chosen)(NSInteger index)) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ TIOChoose(from,title,message,options,selected,destructive,chosen); });
        return;
    }
    TIOPresentAfterDismissal(from, ^(UIViewController *presenter) {
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleActionSheet];
        __weak UIAlertController *weakAlert=alert;
        [options enumerateObjectsUsingBlock:^(NSString *option, NSUInteger index, __unused BOOL *stop) {
            NSString *label=(selected>=0 && index==(NSUInteger)selected)?[option stringByAppendingString:@" ✓"]:option;
            UIAlertActionStyle style=[destructive containsIndex:index]?UIAlertActionStyleDestructive:UIAlertActionStyleDefault;
            [alert addAction:[UIAlertAction actionWithTitle:label style:style handler:^(__unused UIAlertAction *action) {
                UIAlertController *activeAlert=weakAlert;
                if (chosen && activeAlert) TIOAfterAlertDismissal(activeAlert, ^{ chosen((NSInteger)index); });
            }]];
        }];
        [alert addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
        UIPopoverPresentationController *popover=alert.popoverPresentationController;
        popover.sourceView=presenter.view;
        popover.sourceRect=TIOChooseAnchor(presenter.view);
        [presenter presentViewController:alert animated:YES completion:nil];
    });
}

@interface TIOInfoSheet : UIViewController
- (instancetype)initWithTitle:(NSString *)title body:(NSString *)body;
@end

/* Help text: paragraphs apart by a blank line. A paragraph of more than one line whose first line is short and ends
   without a stop ("Wheel step\nThe menu moves …") starts with that line as its heading, which VoiceOver lists as one. */
static BOOL TIOHelpHeading(NSString *line) {
    NSString *trimmed=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!trimmed.length || trimmed.length>48) return NO;
    unichar last=[trimmed characterAtIndex:trimmed.length-1];
    return ![[NSCharacterSet characterSetWithCharactersInString:@".:;!?。：；！？…"] characterIsMember:last];
}

UIScrollView *TIOHelpView(NSString *body) {
    UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=TIOSpace1;stack.translatesAutoresizingMaskIntoConstraints=NO;
    NSUInteger index=0;UIView *previous=nil;
    for (NSString *paragraph in [body componentsSeparatedByString:@"\n\n"]) {
        NSString *text=[paragraph stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
        if (!text.length) continue;
        NSRange split=[text rangeOfString:@"\n"];
        if (previous) [stack setCustomSpacing:TIOSpace5 afterView:previous];
        if (split.location!=NSNotFound && TIOHelpHeading([text substringToIndex:split.location])) {
            UILabel *heading=TIOSheetLabel([text substringToIndex:split.location],TIODesignTextStyleHeadline,TIODesignColorLabel);
            heading.accessibilityTraits|=UIAccessibilityTraitHeader;heading.accessibilityIdentifier=[NSString stringWithFormat:@"info-heading-%lu",(unsigned long)index];
            [stack addArrangedSubview:heading];text=[text substringFromIndex:NSMaxRange(split)];
        }
        UILabel *label=TIOSheetLabel(text,TIODesignTextStyleBody,TIODesignColorLabelSecondary);
        label.accessibilityIdentifier=[NSString stringWithFormat:@"info-body-%lu",(unsigned long)index++];
        [stack addArrangedSubview:label];previous=label;
    }
    UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;scroll.alwaysBounceVertical=YES;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:TIOSpace4],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-TIOSpace6],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:TIOSpace5],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-TIOSpace5]
    ]];
    return scroll;
}

@implementation TIOInfoSheet {
    NSString *_body;
}
- (instancetype)initWithTitle:(NSString *)title body:(NSString *)body {
    if ((self=[super init])) { self.title=title; _body=[body copy]; }
    return self;
}
- (void)loadView {
    UIView *view=[UIView new];
    view.backgroundColor=TIOPaper();
    UIScrollView *help=TIOHelpView(_body);
    [view addSubview:help];
    [NSLayoutConstraint activateConstraints:@[
        [help.topAnchor constraintEqualToAnchor:view.topAnchor],
        [help.bottomAnchor constraintEqualToAnchor:view.bottomAnchor],
        [help.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],
        [help.trailingAnchor constraintEqualToAnchor:view.trailingAnchor]
    ]];
    self.view=view;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeNever;
    // Done in the app's accent, semibold, as the form page's Save: the Done style filled it with system blue.
    UIBarButtonItem *done=[[UIBarButtonItem alloc] initWithTitle:TIOText(@"common.done") style:UIBarButtonItemStylePlain target:self action:@selector(closeInfo)];
    UIColor *accent=TIODesignColor(TIODesignColorAccent);done.tintColor=accent;done.accessibilityIdentifier=@"info-done";
    [done setTitleTextAttributes:@{NSFontAttributeName:TIODesignFontWeight(TIODesignTextStyleBody,UIFontWeightSemibold),NSForegroundColorAttributeName:accent} forState:UIControlStateNormal];
    self.navigationItem.rightBarButtonItem=done;
}
- (void)closeInfo { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

@interface TIOInfoButton : UIBarButtonItem
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,copy) NSString *infoTitle;
@property(nonatomic,copy) NSString *infoBody;
- (void)showInfo;
@end

@implementation TIOInfoButton
- (void)showInfo {
    UIViewController *presenter=TIOPresenter(self.owner);
    if (!presenter) return;
    TIOInfoSheet *sheet=[[TIOInfoSheet alloc] initWithTitle:self.infoTitle body:self.infoBody];
    UINavigationController *navigation=[[UINavigationController alloc] initWithRootViewController:sheet];
    navigation.navigationBar.prefersLargeTitles=NO;navigation.view.tintColor=TIODesignColor(TIODesignColorAccent);
    navigation.modalPresentationStyle=UIModalPresentationPageSheet;
    UISheetPresentationController *presentation=navigation.sheetPresentationController;
    presentation.detents=@[UISheetPresentationControllerDetent.mediumDetent,UISheetPresentationControllerDetent.largeDetent];
    presentation.prefersGrabberVisible=YES;
    presentation.preferredCornerRadius=16;
    [presenter presentViewController:navigation animated:YES completion:nil];
}
@end

void TIOAttachInfo(UIViewController *vc, NSString *title, NSString *body) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ TIOAttachInfo(vc,title,body); });
        return;
    }
    TIOInfoButton *button=[[TIOInfoButton alloc] initWithImage:[UIImage systemImageNamed:@"info.circle"]
        style:UIBarButtonItemStylePlain target:nil action:nil];
    button.owner=vc;
    button.infoTitle=title;
    button.infoBody=body;
    button.target=button;
    button.action=@selector(showInfo);
    button.tag=7922;
    button.accessibilityLabel=TIOText(@"common.info");
    button.accessibilityIdentifier=@"info-button";
    NSMutableArray<UIBarButtonItem *> *items=[vc.navigationItem.rightBarButtonItems mutableCopy] ?: [NSMutableArray array];
    NSIndexSet *old=[items indexesOfObjectsPassingTest:^BOOL(UIBarButtonItem *item, __unused NSUInteger index, __unused BOOL *stop) {
        return item.tag==7922;
    }];
    [items removeObjectsAtIndexes:old];
    // Close keeps the outer slot (the Turbo hub's, tag 7921) and the (i) sits inward of it.
    NSUInteger close=[items indexOfObjectPassingTest:^BOOL(UIBarButtonItem *item, __unused NSUInteger index, __unused BOOL *stop) {
        return item.tag==7921;
    }];
    [items insertObject:button atIndex:close==NSNotFound?0:close+1];
    vc.navigationItem.rightBarButtonItems=items;
}
