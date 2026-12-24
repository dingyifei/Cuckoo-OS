#import "ExperimentalOTAUI.h"
#import "FirmwarePins.h"
#import "ExperimentalOTA.h"
#import "ExperimentalOTAFeed.h"
#import "ExperimentalOTAGuard.h"
#import "ExperimentalOTAFlash.h"
#import "FirmwareNames.h"
#import "OTAWizardModel.h"
#import "InstallerCheck.h"
#import "OTAWizardLook.h"
#import "ResearchUI.h"
#import "TIODesign.h"
#import "TIOConfirm.h"
#import "TIOKitModel.h"
#import "TIOLanguage.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdarg.h>
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif

static NSDictionary *(^Inputs)(void);
static void (^RefreshReport)(void);
static BOOL (^OpenDownload)(NSError **);
static void (^CloseDownload)(void);
static BOOL (^Authorize)(NSError **);
static BOOL (^Revoke)(void);
static BOOL (^DisableAuto)(void);
static BOOL (^VerifyPackage)(NSDictionary *,NSError **);
static BOOL (^ImportPackage)(NSURL *,NSDictionary *,NSError **);
static BOOL (^CheckDirectory)(NSDictionary *,NSError **);
// The package picker: the selection itself lives in ExperimentalOTAFlash.m (TIOOTASelectPackage); these read and
// change it, and the generation tells a check that finished after a change that its result is stale.
static NSUInteger (^SelectedIndex)(void);
static NSUInteger (^SelectionGeneration)(void);
static BOOL (^SelectPackage)(NSUInteger,NSError **);
// The card's "Firmware now", for the page only. It stays out of Inputs, so nothing on this page can come to depend on it.
static NSString *(^GlassesFirmware)(void);
static BOOL FixtureMode;

static NSURL *StoreDirectory(void) {
    return [NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/ExperimentalOTA"] isDirectory:YES];
}

static NSDictionary *SelectedPackage(void) { return TIOOTAPackageAt(SelectedIndex()); }

// The selected package's name: "Stock <base>" for the stock package, else our release's label.
static NSString *FirmwareName(void) { return TIOOTAPackageDisplayName(SelectedPackage()); }

static NSString *StepName(NSInteger step) {
    return TIOText(step==1?@"ota.step.check":step==2?@"ota.step.download":@"ota.step.install");
}

static NSString *TIOFormat(NSString *key, ...) {
    va_list arguments;va_start(arguments,key);
    NSString *result=[[NSString alloc] initWithFormat:TIOText(key) arguments:arguments];
    va_end(arguments);
    return result;
}

// Each look also goes into the wire log while that records, with Auto Update as the preferences have it: the log is what step by step
// evidence is judged by. Names are masked there (TIOOTAFolderFacts); the page shows them as they are.
static NSDictionary *LookAtFolder(BOOL afterDownload) {
    NSDictionary *facts=TIOOTAFolderFacts(TIOOTAAppDownloadFolder(),afterDownload);
#if TIO_WIRE_LOG
    TIOWireLogNativeNote(@"ota.folder",TIOOTAFolderNote(facts,NSUserDefaults.standardUserDefaults.dictionaryRepresentation));
#endif
    return facts;
}
static NSString *ShortStatus(NSString *value) {
    if (!value.length) return @"";
    NSUInteger limit=[TIOUILanguage() hasPrefix:@"zh"]?26:40;   // room for our firmware's whole name, such as 1.0.7.22.1: cut, it reads like RayNeo's version
    if (value.length<=limit) return value;
    NSUInteger budget=limit-1;
    __block NSUInteger boundary=0;
    [value enumerateSubstringsInRange:NSMakeRange(0,value.length)
                              options:NSStringEnumerationByComposedCharacterSequences
                           usingBlock:^(__unused NSString *substring,NSRange range,__unused NSRange enclosingRange,BOOL *stop) {
        if (NSMaxRange(range)>budget) { *stop=YES;return; }
        boundary=NSMaxRange(range);
    }];
    return [[value substringToIndex:boundary] stringByAppendingString:@"…"];
}

// The checks Continue waits for (canContinueFromCheck in OTAWizardModel.m), in the order step 1 lists them. The version
// read is what Install waits for (canAuthorize), so step 1 lists it apart.
static NSArray<NSString *> *ContinueChecks(void) { return @[@"package",@"source",@"protect",@"autoUpdate"]; }

@interface TIOWizardStepControl : UIControl
@property(nonatomic) NSInteger step;
@property(nonatomic) UIImageView *icon;
@property(nonatomic) UILabel *caption;
@end
@implementation TIOWizardStepControl @end

// A row whose button can stand under its text: at the accessibility text sizes a button beside the text takes half of the width.
// Without such a button it is a plain cell. UIKit measures and lays out the words; the cell adds the button's height below them.
@interface TIOOTACell : UITableViewCell
@property(nonatomic) UIButton *fixUnder;
@end
@implementation TIOOTACell
- (void)setFixUnder:(UIButton *)button {
    if (_fixUnder==button) return;
    [_fixUnder removeFromSuperview];_fixUnder=button;
    if (button) {[self.contentView addSubview:button];self.isAccessibilityElement=NO;}
    // VoiceOver reads the words, then the button.
    self.accessibilityElements=button?@[self.textLabel,self.detailTextLabel,button]:nil;
    [self setNeedsLayout];
}
// The button's own size, or with its title on more lines where the row is narrower than that.
- (CGSize)fixSizeIn:(CGFloat)width {
    CGFloat most=width-2*TIOSpace4;CGSize size=self.fixUnder.bounds.size;
    if (size.width<=most) return size;
    // Measured as text: a button fitted to a width answers with the height of one line.
    UIButtonConfiguration *look=self.fixUnder.configuration;NSDirectionalEdgeInsets in=look.contentInsets;
    CGRect title=[look.title boundingRectWithSize:CGSizeMake(most-in.leading-in.trailing,CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingUsesFontLeading
        attributes:@{NSFontAttributeName:TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold)} context:nil];
    return CGSizeMake(most,MAX(ceil(title.size.height+in.top+in.bottom),TIOHitMin));
}
- (CGSize)systemLayoutSizeFittingSize:(CGSize)target withHorizontalFittingPriority:(UILayoutPriority)across verticalFittingPriority:(UILayoutPriority)down {
    CGSize size=[super systemLayoutSizeFittingSize:target withHorizontalFittingPriority:across verticalFittingPriority:down];
    if (self.fixUnder) size.height+=TIOSpace2+[self fixSizeIn:target.width].height;
    return size;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.fixUnder) return;
    CGSize fix=[self fixSizeIn:self.contentView.bounds.size.width];
    CGRect words=CGRectUnion(self.textLabel.frame,self.detailTextLabel.frame);
    // The words stand where they would in a row without the button's height.
    CGFloat top=(self.contentView.bounds.size.height-TIOSpace2-fix.height-words.size.height)/2,up=top-CGRectGetMinY(words);
    for (UIView *view in @[self.imageView,self.textLabel,self.detailTextLabel]) view.frame=CGRectOffset(view.frame,0,up);
    self.fixUnder.bounds=CGRectMake(0,0,fix.width,fix.height);
    self.fixUnder.center=CGPointMake(CGRectGetMinX(self.detailTextLabel.frame)+fix.width/2,top+words.size.height+TIOSpace2+fix.height/2);
}
@end

@interface TIOOTAWizard : UIViewController<UITableViewDataSource,UITableViewDelegate,UIDocumentPickerDelegate>
@property(nonatomic) UITableView *tableView;
@property(nonatomic) UIView *header;
@property(nonatomic) UILabel *subtitle;
@property(nonatomic) UIStackView *stepStrip;
@property(nonatomic) NSArray<TIOWizardStepControl *> *stepControls;
@property(nonatomic) UIVisualEffectView *actionBar;
@property(nonatomic) UIButton *primary;
@property(nonatomic) UIButton *secondary;
@property(nonatomic) UILabel *reason;
@property(nonatomic) UIView *cardHolder;
@property(nonatomic) UIView *card;
@property(nonatomic,copy) NSString *cardKey;
@property(nonatomic) NSLayoutConstraint *cardHeight;
@property(nonatomic) BOOL largeTitleWas;
@property(nonatomic) NSDictionary *snapshot;
@property(nonatomic) NSInteger step;
@property(nonatomic) BOOL choseStep;
@property(nonatomic) BOOL initializedStep;
@property(nonatomic) NSNumber *packageOK;
@property(nonatomic) NSNumber *directoryOK;
@property(nonatomic,copy) NSDictionary *folder;   // the last look at RayNeo's download folder (TIOOTAFolderFacts)
@property(nonatomic,copy) NSDictionary *lookSeen;   // whose recovery backup, and which row, the page shows
@property(nonatomic) NSError *packageError;
@property(nonatomic) NSError *directoryError;
@property(nonatomic) BOOL packageMissing;
@property(nonatomic) BOOL packageBusy;
@property(nonatomic) BOOL directoryBusy;
@property(nonatomic) BOOL actionBusy;
@property(nonatomic) NSTimer *timer;
@property(nonatomic,copy) NSString *renderedLayout;
// Step 1's groups, each @{title, rows (keys), passed (count, on the folded row's group)}; empty on the other steps.
@property(nonatomic,copy) NSArray<NSDictionary *> *checkSections;
@property(nonatomic) BOOL passedOpen;
@property(nonatomic) UISegmentedControl *packagePicker;
- (void)refreshSnapshot;
- (void)startPackageVerification;
- (void)startDirectoryCheck;
- (void)startFolderCheck;
@end

@implementation TIOOTAWizard
+ (void)initialize {
    if (self!=TIOOTAWizard.class) return;
    Inputs=^{ NSMutableDictionary *in=[@{@"installer":@{@"stand":@(TIOInstallerCheckStand()),@"text":TIOInstallerCheckText()},@"flash":TIOOTAFlashStatus()?:@{},@"feed":TIOExperimentalOTAFeedStatus()?:@{},
#if TIO_WIRE_LOG
                       @"recordAtLaunch":@(TIOWireLogAutoStartEnabled()),
#endif
                       @"guard":TIOOTAGuardStatus()?:@{},@"prefs":NSUserDefaults.standardUserDefaults.dictionaryRepresentation?:@{}} mutableCopy];
                       [in addEntriesFromDictionary:TIOOTALookInputs()];return in; };
    RefreshReport=^{ TIORefreshExperimentalOTAReport(); };
    OpenDownload=^BOOL(NSError **error){ return TIOBeginExperimentalOTAPreparation(error); };
    CloseDownload=^{ TIOCancelExperimentalOTAPreparation(); };
    Authorize=^BOOL(NSError **error){ return TIOOTALookAuthorize(^BOOL(NSError **e){return TIOOTAFlashAuthorize(e);},error); };
    Revoke=^BOOL{ return TIOOTAFlashCancel(); };
    DisableAuto=^BOOL{ return TIOOTAFlashDisableAutoUpdate(); };
    // The package's own ZIP in the store (named by its SHA-256), or, with none there or a bad one, its fixed bundle resource
    // copied there; each is checked against that package's pins before use.
    VerifyPackage=^BOOL(NSDictionary *package,NSError **error){
        NSString *resource=package[@"resource"];
        NSURL *bundled=resource.length?[NSBundle.mainBundle URLForResource:resource.stringByDeletingPathExtension withExtension:resource.pathExtension]:nil;
        NSError *why=nil;
        if (TIOStoredExperimentalOTA(StoreDirectory(),bundled,package,&why)) return YES;
        if (error) *error=why?:[NSError errorWithDomain:@"TIOOTAWizard" code:404 userInfo:nil];
        return NO;
    };
    ImportPackage=^BOOL(NSURL *source,NSDictionary *package,NSError **error){ return TIOImportExperimentalOTA(source,StoreDirectory(),package,error)!=nil; };
    CheckDirectory=^BOOL(NSDictionary *package,NSError **error){
        NSURL *directory=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:[@"Library/Application Support/ota/" stringByAppendingString:TIO_FW_OTA_FOLDER]] isDirectory:YES];
        return TIOCheckOfficialOTADirectory(directory,package,error)!=nil;
    };
    SelectedIndex=^NSUInteger{ return TIOOTASelectedPackageIndex(); };
    SelectionGeneration=^NSUInteger{ return TIOOTASelectionGeneration(); };
    SelectPackage=^BOOL(NSUInteger index,NSError **error){ return TIOOTASelectPackage(index,error); };
    GlassesFirmware=^NSString *{ return TIOOTALookFirmware(); };
}

static NSString *InfoBody(void) {
    NSDictionary *package=SelectedPackage();
    if ([package[@"kind"] isEqual:@"STOCK"]) {
        return TIOFormat(@"ota.info.bodyStock",TIO_FW_BASE);
    }
    return TIOFormat(@"ota.info.body",FirmwareName(),TIO_FW_BASE);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=TIOText(@"ota.title");
    self.view.backgroundColor=TIODesignColor(TIODesignColorBg);
    self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeAlways;
    TIOAttachInfo(self,TIOText(@"ota.info.title"),InfoBody());
    [self buildTable];
    [self buildActionBar];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(didBecomeActive)
        name:UIApplicationDidBecomeActiveNotification object:nil];
    [self refreshSnapshot];
}

- (void)dealloc {
    [self.timer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)buildTable {
    UITableView *table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView=table;
    table.translatesAutoresizingMaskIntoConstraints=NO;
    table.dataSource=self;
    table.delegate=self;
    table.backgroundColor=TIODesignColor(TIODesignColorBg);
    table.separatorColor=TIODesignColor(TIODesignColorSeparator);
    table.rowHeight=UITableViewAutomaticDimension;
    table.estimatedRowHeight=56;
    table.sectionHeaderTopPadding=8;
    [self.view addSubview:table];
    [NSLayoutConstraint activateConstraints:@[
        [table.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];
    UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,table.bounds.size.width,148)];
    self.header=header;
    UILabel *subtitle=[UILabel new];self.subtitle=subtitle;
    subtitle.translatesAutoresizingMaskIntoConstraints=NO;
    subtitle.text=TIOFormat(@"ota.subtitle",FirmwareName());
    subtitle.font=TIODesignFont(TIODesignTextStyleSubheadline);
    subtitle.textColor=TIODesignColor(TIODesignColorLabelSecondary);
    subtitle.numberOfLines=0;
    subtitle.adjustsFontForContentSizeCategory=YES;
    subtitle.accessibilityIdentifier=@"ota-subtitle";
    [header addSubview:subtitle];
    [NSLayoutConstraint activateConstraints:@[
        [subtitle.topAnchor constraintEqualToAnchor:header.topAnchor constant:4],
        [subtitle.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:20],
        [subtitle.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-20]
    ]];
    NSMutableArray *controls=[NSMutableArray array];
    for (NSInteger n=1;n<=3;n++) {
        TIOWizardStepControl *control=[TIOWizardStepControl new];control.step=n;
        UIImageView *icon=[UIImageView new];control.icon=icon;icon.contentMode=UIViewContentModeScaleAspectFit;
        [icon.widthAnchor constraintEqualToConstant:TIOHitMin*0.64].active=YES;
        [icon.heightAnchor constraintEqualToConstant:TIOHitMin*0.64].active=YES;
        UILabel *caption=[UILabel new];control.caption=caption;
        caption.font=TIODesignFont(TIODesignTextStyleFootnote);
        caption.adjustsFontForContentSizeCategory=YES;
        caption.textAlignment=NSTextAlignmentCenter;
        caption.text=StepName(n);
        UIStackView *column=[[UIStackView alloc] initWithArrangedSubviews:@[icon,caption]];
        column.axis=UILayoutConstraintAxisVertical;column.spacing=6;column.alignment=UIStackViewAlignmentCenter;
        column.userInteractionEnabled=NO;
        column.translatesAutoresizingMaskIntoConstraints=NO;
        [control addSubview:column];
        [NSLayoutConstraint activateConstraints:@[
            [column.centerXAnchor constraintEqualToAnchor:control.centerXAnchor],
            [column.topAnchor constraintEqualToAnchor:control.topAnchor constant:TIOSpace1],
            [column.bottomAnchor constraintEqualToAnchor:control.bottomAnchor constant:-TIOSpace1],
            [column.leadingAnchor constraintGreaterThanOrEqualToAnchor:control.leadingAnchor],
            [column.trailingAnchor constraintLessThanOrEqualToAnchor:control.trailingAnchor]
        ]];
        [control.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;
        control.isAccessibilityElement=YES;
        control.accessibilityIdentifier=[NSString stringWithFormat:@"ota-step-%ld",(long)n];
        [control addTarget:self action:@selector(selectStep:) forControlEvents:UIControlEventTouchUpInside];
        [controls addObject:control];
    }
    self.stepControls=controls;
    UIStackView *strip=[[UIStackView alloc] initWithArrangedSubviews:controls];self.stepStrip=strip;
    strip.translatesAutoresizingMaskIntoConstraints=NO;
    strip.axis=UILayoutConstraintAxisHorizontal;
    strip.distribution=UIStackViewDistributionFillEqually;
    [header addSubview:strip];
    UIView *holder=[UIView new];self.cardHolder=holder;holder.translatesAutoresizingMaskIntoConstraints=NO;
    [header addSubview:holder];
    self.cardHeight=[holder.heightAnchor constraintEqualToConstant:0];self.cardHeight.active=YES;
    [NSLayoutConstraint activateConstraints:@[
        [strip.topAnchor constraintEqualToAnchor:subtitle.bottomAnchor constant:14],
        [strip.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:20],
        [strip.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-20],
        [strip.bottomAnchor constraintEqualToAnchor:holder.topAnchor constant:-TIOSpace3],
        [holder.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:TIOSpace5],
        [holder.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-TIOSpace5],
        [holder.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-TIOSpace1]
    ]];
    table.tableHeaderView=header;
}

- (void)buildActionBar {
    UIVisualEffectView *bar=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
    self.actionBar=bar;bar.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:bar];
    UIView *hairline=[UIView new];hairline.translatesAutoresizingMaskIntoConstraints=NO;
    hairline.backgroundColor=TIODesignColor(TIODesignColorSeparator);
    [bar.contentView addSubview:hairline];
    UIButton *primary=[UIButton buttonWithType:UIButtonTypeSystem];self.primary=primary;
    primary.accessibilityIdentifier=@"ota-primary";
    [primary.heightAnchor constraintGreaterThanOrEqualToConstant:50].active=YES;
    [primary addTarget:self action:@selector(primaryTapped) forControlEvents:UIControlEventTouchUpInside];
    UIButton *secondary=[UIButton buttonWithType:UIButtonTypeSystem];self.secondary=secondary;
    secondary.accessibilityIdentifier=@"ota-secondary";
    [secondary.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;
    [secondary addTarget:self action:@selector(secondaryTapped) forControlEvents:UIControlEventTouchUpInside];
    UILabel *reason=[UILabel new];self.reason=reason;
    reason.font=TIODesignFont(TIODesignTextStyleFootnote);reason.textColor=TIODesignColor(TIODesignColorLabelSecondary);
    reason.adjustsFontForContentSizeCategory=YES;reason.numberOfLines=0;reason.textAlignment=NSTextAlignmentCenter;
    reason.accessibilityIdentifier=@"ota-reason";reason.hidden=YES;
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[reason,primary,secondary]];
    stack.translatesAutoresizingMaskIntoConstraints=NO;
    stack.axis=UILayoutConstraintAxisVertical;stack.spacing=8;
    [bar.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [hairline.topAnchor constraintEqualToAnchor:bar.contentView.topAnchor],
        [hairline.leadingAnchor constraintEqualToAnchor:bar.contentView.leadingAnchor],
        [hairline.trailingAnchor constraintEqualToAnchor:bar.contentView.trailingAnchor],
        [hairline.heightAnchor constraintEqualToConstant:.5],
        [stack.topAnchor constraintEqualToAnchor:bar.contentView.topAnchor constant:12],
        [stack.leadingAnchor constraintEqualToAnchor:bar.contentView.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:bar.contentView.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-8]
    ]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    TIODesignFitLargeTitle(self);
    if (fabs(self.header.bounds.size.width-self.tableView.bounds.size.width)>.5) {
        CGRect frame=self.header.frame;frame.size.width=self.tableView.bounds.size.width;
        self.header.frame=frame;self.tableView.tableHeaderView=self.header;
    }
    CGFloat height=self.actionBar.hidden?0:CGRectGetHeight(self.actionBar.bounds);
    if (fabs(self.tableView.contentInset.bottom-height)>.5) {
        UIEdgeInsets inset=self.tableView.contentInset;inset.bottom=height;self.tableView.contentInset=inset;
        inset=self.tableView.verticalScrollIndicatorInsets;inset.bottom=height;self.tableView.verticalScrollIndicatorInsets=inset;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.largeTitleWas=self.navigationController.navigationBar.prefersLargeTitles;
    self.navigationController.navigationBar.prefersLargeTitles=YES;
    RefreshReport();
    [self refreshSnapshot];
    [self runChecksIfNeeded];
    [self startFolderCheck];
    if (!FixtureMode && (self.step>=2 || [self.snapshot[@"suggestedStep"] integerValue]>=2)) [self startDirectoryCheck];
    [self.timer invalidate];
    self.timer=[NSTimer timerWithTimeInterval:1 target:self selector:@selector(timerTick) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.navigationController.navigationBar.prefersLargeTitles=self.largeTitleWas;
    [self.timer invalidate];self.timer=nil;
}

- (void)didBecomeActive {
    RefreshReport();
    [self refreshSnapshot];
    [self runChecksIfNeeded];
    [self startFolderCheck];
    if (!FixtureMode && (self.step>=2 || [self.snapshot[@"suggestedStep"] integerValue]>=2)) [self startDirectoryCheck];
}

- (void)timerTick { if (!FixtureMode) TIOInstallerCheckLook(); [self refreshSnapshot]; }

- (void)runChecksIfNeeded {
    if (FixtureMode) return;
    if (!self.packageOK && !self.packageBusy) [self startPackageVerification];
    if (!self.directoryOK && !self.directoryBusy && (self.step>=2 || [self.snapshot[@"suggestedStep"] integerValue]>=2)) {
        [self startDirectoryCheck];
    }
}

- (void)refreshSnapshot {
    NSMutableDictionary *inputs=[Inputs() mutableCopy]?:[NSMutableDictionary dictionary];
    if (self.packageOK) inputs[@"packageOK"]=self.packageOK;
    if (self.directoryOK) inputs[@"directoryOK"]=self.directoryOK;
    if (self.folder) inputs[@"folder"]=self.folder;
    NSDictionary *next=TIOOTAWizardSnapshot(inputs);
    if (!self.initializedStep || !self.choseStep) {
        self.step=MAX(1,MIN(3,[next[@"suggestedStep"] integerValue]));
        self.initializedStep=YES;
    }
    self.snapshot=next;self.lookSeen=inputs[@"lookSeen"];
    self.checkSections=[self listsChecks]?[self checkSectionsFor:next]:@[];
    NSString *layout=[self layoutSignature];
    BOOL relayout=![layout isEqualToString:self.renderedLayout];self.renderedLayout=layout;
    [self updateHeader];
    [self updateButtons];
    // Step 1's groups come and go with the checks, so a change of rows reloads the whole table.
    if (relayout) {
        [self.tableView reloadData];
    } else {
        for (NSIndexPath *path in self.tableView.indexPathsForVisibleRows) {
            UITableViewCell *cell=[self.tableView cellForRowAtIndexPath:path];
            if (cell) [self configureCell:cell at:path];
        }
    }
    if (!FixtureMode && !self.choseStep && self.step>=2 && !self.directoryOK && !self.directoryBusy && !self.actionBusy) {
        [self startDirectoryCheck];
    }
}

- (NSInteger)maxReachable {
    if ([self.snapshot[@"stage"] integerValue]>=1) return 3;
    if (![self.snapshot[@"canContinueFromCheck"] boolValue]) return 1;
    return [self.snapshot[@"directory"] integerValue]==TIOOTACheckOK?3:2;
}

- (void)updateHeader {
    BOOL unavailable=[self.snapshot[@"phase"] integerValue]==TIOOTAPhaseUnavailable;
    self.subtitle.text=TIOFormat(@"ota.subtitle",FirmwareName());
    self.stepStrip.hidden=unavailable;
    for (TIOWizardStepControl *control in self.stepControls) {
        NSInteger n=control.step;
        BOOL current=n==self.step,completed=n<self.step;
        NSString *symbol=completed?@"checkmark.circle.fill":[NSString stringWithFormat:current?@"%ld.circle.fill":@"%ld.circle",(long)n];
        UIImageSymbolConfiguration *configuration=[UIImageSymbolConfiguration configurationWithPointSize:24];
        control.icon.image=[[UIImage systemImageNamed:symbol] imageByApplyingSymbolConfiguration:configuration];
        control.icon.tintColor=completed?TIODesignColor(TIODesignColorStatusOk):current?TIODesignColor(TIODesignColorAccentFill):TIODesignColor(TIODesignColorLabelSecondary);
        control.caption.text=StepName(n);
        control.caption.font=current?TIODesignFontWeight(TIODesignTextStyleFootnote,UIFontWeightSemibold):TIODesignFont(TIODesignTextStyleFootnote);
        control.caption.adjustsFontSizeToFitWidth=YES;control.caption.minimumScaleFactor=.7;
        control.caption.textColor=(current||completed)?TIODesignColor(TIODesignColorLabel):TIODesignColor(TIODesignColorLabelSecondary);
        control.enabled=n<=[self maxReachable];
        control.accessibilityTraits=UIAccessibilityTraitButton|(current?UIAccessibilityTraitSelected:0);
        control.accessibilityLabel=TIOFormat(@"ota.step.accessibility",(long)n,StepName(n));
    }
}

- (BOOL)listsChecks { return self.step==1 && [self.snapshot[@"phase"] integerValue]!=TIOOTAPhaseUnavailable; }

// Step 1 lists first a stop that lasts for the whole launch, with its reason: nothing on the page can clear it, so it has no
// Fix. Then only what needs the user: the checks Continue waits for that have not passed (titled Checking while they
// are all still running), then the version read while Install still waits for it, then in a wire-log build "Start recording
// at launch" while it is off. The passed checks fold into one row.
- (NSArray<NSDictionary *> *)checkSectionsFor:(NSDictionary *)s {
    NSMutableArray *sections=[NSMutableArray arrayWithObject:@{@"title":TIOText(@"ota.package.pick"),@"rows":@[@"picker"]}];
    NSMutableArray *lasting=[NSMutableArray array];
    for (NSDictionary *stop in s[@"lastingStops"]) [lasting addObject:[@"stop." stringByAppendingString:stop[@"stop"]]];
    if (lasting.count) [sections addObject:@{@"title":TIOText(@"ota.stop.title"),@"rows":lasting}];
    if ([s[@"folderText"] length]) [sections addObject:@{@"title":TIOText(@"ota.state.attention"),@"rows":@[@"folder"]}];
    NSMutableArray *open=[NSMutableArray array],*passed=[NSMutableArray array];BOOL needs=NO;
    for (NSString *key in ContinueChecks()) {
        TIOOTACheck state=[s[key] integerValue];
        if (state==TIOOTACheckOK) [passed addObject:key]; else {[open addObject:key];if (state!=TIOOTACheckPending) needs=YES;}
    }
    if (open.count) [sections addObject:@{@"title":TIOText(needs?@"ota.group.needs":@"ota.state.pending"),@"rows":open}];
    if ([s[@"version"] integerValue]==TIOOTACheckOK) [passed addObject:@"version"];
    else [sections addObject:@{@"title":TIOText(@"ota.group.install"),@"rows":@[@"version"]}];
#if TIO_WIRE_LOG
    // The wire log's own switch, apart from the checks: it holds no step.
    if (s[@"recordAtLaunch"]) {
        if ([s[@"recordAtLaunchListed"] boolValue]) [sections addObject:@{@"title":TIOText(@"hub.row.wireLog"),@"rows":@[@"recordAtLaunch"]}];
        else [passed addObject:@"recordAtLaunch"];
    }
#endif
    if (passed.count) [sections addObject:@{@"passed":@(passed.count),@"rows":[@[@"passed"] arrayByAddingObjectsFromArray:self.passedOpen?passed:@[]]}];
    return sections;
}

// Each group's title is part of it: a check that goes from running to failed keeps the same rows but turns Checking into
// Needs you, and only a reload redraws a section header.
- (NSString *)layoutSignature {
    NSMutableArray *groups=[NSMutableArray array];
    for (NSDictionary *section in self.checkSections) [groups addObject:[NSString stringWithFormat:@"%@:%@:%@",section[@"title"]?:@"",[section[@"rows"] componentsJoinedByString:@","],section[@"footer"]?:@""]];
    NSString *rows=[self listsChecks]?[groups componentsJoinedByString:@"|"]:[NSString stringWithFormat:@"%lu",(unsigned long)[self rowCount]];
    // The installer row and the look show their whole text, so a longer one needs a new height.
    // So does another text size, which the 1 s timer finds: measured inside the change itself, the page's header keeps the old size. And at the accessibility sizes a button that comes or goes, because it stands under the text.
    NSString *size=self.traitCollection.preferredContentSizeCategory;
    if ([self largeText]) size=[size stringByAppendingFormat:@":%@:%@:%d:%@:%@:%@:%@",self.snapshot[@"installerTap"],[self look][@"check"],self.actionBusy,self.snapshot[@"version"],self.snapshot[@"package"],self.snapshot[@"autoUpdate"],self.snapshot[@"recordAtLaunch"]];
    return [NSString stringWithFormat:@"%ld|%@|%@|%@|%@",(long)self.step,self.snapshot[@"phase"],size,rows,[[self.snapshot[@"installerNeeded"] boolValue]?self.snapshot[@"installerText"]:@"" stringByAppendingFormat:@"|%@|%@|%@",[self lookText],self.snapshot[@"installText"],[self.snapshot[@"folderText"] stringByAppendingFormat:@"%@%@",self.snapshot[@"alreadyRuns"],self.snapshot[@"versionText"]]]];
}

- (NSString *)keyAt:(NSIndexPath *)path {
    if (![self listsChecks] || path.section<0 || path.section>=(NSInteger)self.checkSections.count) return nil;
    NSArray *rows=self.checkSections[path.section][@"rows"];
    return path.row>=0 && path.row<(NSInteger)rows.count?rows[path.row]:nil;
}

// The checks Continue waits for that the user has to act on: failed or waiting for an action, not ones still running.
- (NSUInteger)needCount {
    NSUInteger n=0;
    for (NSString *key in ContinueChecks()) {
        TIOOTACheck state=[self.snapshot[key] integerValue];
        if (state==TIOOTACheckFail || state==TIOOTACheckAction) n++;
    }
    return n;
}

// Step 1's card: the version on the glasses and the one this app installs, over one summary pill. The pill reads the
// Continue button's own state (updateButtons sets it first), so it never says something needs the user beside an enabled
// Continue, nor that all is ready beside a disabled one; a disabled Continue with nothing to fix says checking, or the
// install's stage, with the failure in full after a stopped install. A stop that lasts comes before both: no fix and no
// waiting turns Continue on.
- (void)updateCard {
    NSDictionary *s=self.snapshot;
    BOOL unavailable=[s[@"phase"] integerValue]==TIOOTAPhaseUnavailable,show=[self listsChecks];
    NSInteger stage=[s[@"stage"] integerValue];NSUInteger need=[self needCount];
    TIODesignStatus tone=TIODesignStatusNeutral;
    NSString *word=TIOText(@"ota.state.pending"),*tag=@"checking",*failure=@"";
    if (self.primary.enabled) {tone=TIODesignStatusOk;word=TIOText(@"ota.summary.ready");tag=@"ready";}
    else if ([s[@"lastingStops"] count]) {tone=TIODesignStatusDanger;word=TIOText(@"ota.stop.title");tag=@"stop";}
    else if (need) {tone=TIODesignStatusWarn;word=need==1?TIOText(@"ota.summary.one"):TIOFormat(@"ota.summary.many",(long)need);tag=@"needs";}
    else if (stage>=1) {
        word=TIOText(TIOOTAWizardHubStatusKey(s));tag=stage==3?@"stopped":@"stage";
        if (stage==3) {tone=TIODesignStatusDanger;failure=TIOFormat(@"ota.install.failed",s[@"failure"]?:@"");}
    }
    // Not OK means either no version was read or the one read is not one the package accepts, so the card says neither.
    NSString *glasses=[s[@"alreadyRuns"] length]?s[@"alreadyRuns"]:[s[@"version"] integerValue]==TIOOTACheckOK?TIOFormat(@"ota.version.accepted",FirmwareName()):TIOText(@"ota.card.unconfirmed");
    NSString *app=FirmwareName();
    // From a confirmed install on, the glasses' last answer says nothing about what runs there: no line.
    NSString *firmware=stage==0?GlassesFirmware():@"";
    // The 1 s timer calls this every tick. Rebuild the card and re-fit the header only when what they show changes
    // (words, step, availability, width, text size); a rebuilt card would drop the VoiceOver focus every second.
    CGFloat fitWidth=self.tableView.bounds.size.width>0?self.tableView.bounds.size.width:self.view.bounds.size.width;
    NSString *key=[NSString stringWithFormat:@"%d|%d|%@|%@|%@|%@|%@|%@|%.0f|%@",show,unavailable,tag,word,glasses,firmware,app,failure,fitWidth,self.traitCollection.preferredContentSizeCategory];
    if ([key isEqualToString:self.cardKey]&&self.tableView.tableHeaderView==self.header) return;
    self.cardKey=key;
    [self.card removeFromSuperview];self.card=nil;
    if (show) {
        UIView *card=[self cardWithGlasses:glasses firmware:firmware app:app tone:tone word:word tag:tag failure:failure];
        card.translatesAutoresizingMaskIntoConstraints=NO;
        [self.cardHolder addSubview:card];
        [NSLayoutConstraint activateConstraints:@[
            [card.topAnchor constraintEqualToAnchor:self.cardHolder.topAnchor],
            [card.bottomAnchor constraintEqualToAnchor:self.cardHolder.bottomAnchor],
            [card.leadingAnchor constraintEqualToAnchor:self.cardHolder.leadingAnchor],
            [card.trailingAnchor constraintEqualToAnchor:self.cardHolder.trailingAnchor]]];
        self.card=card;
        self.cardHeight.active=NO;
    } else {
        self.cardHeight.active=YES;
    }
    CGFloat width=self.tableView.bounds.size.width>0?self.tableView.bounds.size.width:self.view.bounds.size.width;
    if (width<=0) width=UIScreen.mainScreen.bounds.size.width;
    // Keep the installed height while measuring: a zero-height frame fights the step strip's 44 pt minimum.
    self.header.frame=CGRectMake(0,0,width,MAX(self.header.frame.size.height,unavailable?44:1));
    [self.header setNeedsLayout];[self.header layoutIfNeeded];
    CGFloat height=unavailable?44:[self.header systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height)
        withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
    CGRect frame=self.header.frame;frame.size.height=MAX(height,unavailable?44:0);
    self.header.frame=frame;self.tableView.tableHeaderView=self.header;
}

static UILabel *CardLabel(UIFont *font,TIODesignColorToken color,NSString *text) {
    UILabel *label=[UILabel new];label.font=font;label.textColor=TIODesignColor(color);label.text=text;
    label.numberOfLines=0;label.adjustsFontForContentSizeCategory=YES;
    return label;
}

// One element for VoiceOver: the two versions, between them the firmware that runs (unless empty), then the pill's word (and a stopped
// install's failure).
- (UIView *)cardWithGlasses:(NSString *)glasses firmware:(NSString *)firmware app:(NSString *)app tone:(TIODesignStatus)tone word:(NSString *)word
                        tag:(NSString *)tag failure:(NSString *)failure {
    BOOL ax=UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    UIStackView *root=[UIStackView new];root.axis=UILayoutConstraintAxisVertical;root.spacing=TIOSpace2;
    NSMutableArray<NSString *> *spoken=[NSMutableArray new];
    for (NSArray<NSString *> *pair in @[@[TIOText(@"ota.card.glasses"),glasses],@[TIOText(@"ota.card.firmware"),firmware],@[TIOText(@"ota.card.app"),app]]) {
        if (!pair[1].length) continue;
        [spoken addObjectsFromArray:pair];
        UILabel *name=CardLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorLabelSecondary,pair[0]);
        UILabel *value=CardLabel(TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold),TIODesignColorLabel,pair[1]);
        // Beside its name the value keeps to the right and wraps there; at accessibility sizes it goes under the name.
        value.textAlignment=ax?NSTextAlignmentNatural:NSTextAlignmentRight;
        [name setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [name setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [value setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        UIStackView *line=[[UIStackView alloc] initWithArrangedSubviews:@[name,value]];
        line.axis=ax?UILayoutConstraintAxisVertical:UILayoutConstraintAxisHorizontal;
        line.spacing=ax?TIOSpace1/2:TIOSpace3;line.alignment=ax?UIStackViewAlignmentFill:UIStackViewAlignmentFirstBaseline;
        [root addArrangedSubview:line];
    }
    UIView *pill=TIODesignStatusPill(tone,word);pill.accessibilityIdentifier=[@"ota-summary-" stringByAppendingString:tag];
    UIView *spacer=[UIView new];
    [spacer setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *pillLine=[[UIStackView alloc] initWithArrangedSubviews:@[pill,spacer]];pillLine.alignment=UIStackViewAlignmentCenter;
    [root setCustomSpacing:TIOSpace3 afterView:root.arrangedSubviews.lastObject];
    [root addArrangedSubview:pillLine];
    if (failure.length) [root addArrangedSubview:CardLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorStatusDanger,failure)];
    UIView *card=[UIView new];
    card.backgroundColor=TIODesignColor(TIODesignColorBgRaised);
    card.layer.cornerRadius=TIORadiusLG;card.layer.cornerCurve=kCACornerCurveContinuous;
    root.translatesAutoresizingMaskIntoConstraints=NO;root.userInteractionEnabled=NO;[card addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [root.topAnchor constraintEqualToAnchor:card.topAnchor constant:TIOSpace4],
        [root.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-TIOSpace4],
        [root.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:TIOSpace4],
        [root.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-TIOSpace4]]];
    card.isAccessibilityElement=YES;card.accessibilityTraits=UIAccessibilityTraitStaticText;
    card.accessibilityIdentifier=@"ota-version-card";
    card.accessibilityLabel=TIOKitSpoken(spoken);
    card.accessibilityValue=TIOKitSpoken(@[word,failure]);
    return card;
}

- (void)selectStep:(TIOWizardStepControl *)sender {
    if (sender.step>[self maxReachable]) return;
    self.choseStep=YES;
    if (sender.step==self.step) return;
    self.step=sender.step;
    [self refreshSnapshot];
    [self runChecksIfNeeded];
}

// "Go on" stands there once the version is read, because the choice is about those glasses, and until it is made.
- (NSString *)goOn {
    NSDictionary *view=[self look];
    return [view[@"settled"] boolValue]||[self.snapshot[@"version"] integerValue]!=TIOOTACheckOK?nil:view[@"goOn"];
}

- (void)updateButtons {
    NSDictionary *s=self.snapshot;
    BOOL unavailable=[s[@"phase"] integerValue]==TIOOTAPhaseUnavailable;
    self.actionBar.hidden=unavailable;
    if (unavailable) { [self updateCard];return; }
    NSInteger stage=[s[@"stage"] integerValue];
    NSString *primaryTitle=nil,*secondaryTitle=nil;
    BOOL primaryEnabled=NO,primaryDestructive=NO,secondaryDestructive=NO;
    if (self.step==1) {
        primaryTitle=TIOText(@"ota.continue");
        primaryEnabled=[s[@"canContinueFromCheck"] boolValue];
    } else if (self.step==2) {
        NSDictionary *b=TIOOTAWizardDownloadButtons(s);
        primaryTitle=TIOText(b[@"primary"]);primaryEnabled=[b[@"primaryEnabled"] boolValue];
        if (b[@"secondary"]) { secondaryTitle=TIOText(b[@"secondary"]);secondaryDestructive=[b[@"secondaryDestructive"] boolValue]; }
    } else {
        if (stage==0) {
            primaryTitle=TIOText(@"ota.install.authorize");
            primaryEnabled=[s[@"canAuthorize"] boolValue];primaryDestructive=YES;
        } else if (stage==2) {
            primaryTitle=TIOText(@"ota.hub.installing");
        } else {
            primaryTitle=TIOText(@"common.goRayNeo");primaryEnabled=YES;
        }
        if (stage==1) secondaryTitle=TIOText(@"ota.install.revoke");
        else if ([self goOn]) secondaryTitle=TIOText([self goOn]);
    }
    // "Fix the items above" only while step 1 lists something for the user to fix; otherwise the card says why.
    BOOL showReason=self.step==1 && !primaryEnabled && [self needCount]>0 && ![s[@"lastingStops"] count];
    self.reason.hidden=!showReason;
    self.reason.text=showReason?TIOText(@"ota.continue.why"):nil;
    [self.primary setTitle:primaryTitle forState:UIControlStateNormal];
    TIOStyleAction(self.primary,YES,primaryDestructive);
    BOOL authorizedExit=self.step==3 && (stage==1 || stage==3);
    self.primary.enabled=primaryEnabled&&!self.actionBusy&&
        (authorizedExit || (!self.packageBusy&&!self.directoryBusy));
    self.secondary.hidden=!secondaryTitle;
    if (secondaryTitle) {
        [self.secondary setTitle:secondaryTitle forState:UIControlStateNormal];
        TIOStyleAction(self.secondary,NO,secondaryDestructive);
        self.secondary.enabled=!self.actionBusy;
    }
    [self.view setNeedsLayout];
    [self updateCard];
}

// Steps 2 and 3, and the unavailable page; step 1's rows are in checkSections.
- (NSUInteger)rowCount {
    if ([self.snapshot[@"phase"] integerValue]==TIOOTAPhaseUnavailable) return 1;
    if (self.step==2) return 3;
    return [self installRows].count;
}
// Step 3's rows. The installer reading stands there only for a package that waits for it, and on no other step: the answer ends
// with the connection, and a recording of RayNeo's own start has to be over before the first tap.
- (NSArray<NSString *> *)installRows {
    NSMutableArray *rows=[NSMutableArray arrayWithObjects:@"version",@"directory",nil];
    if ([self.snapshot[@"installerNeeded"] boolValue]) [rows addObject:@"installer"];
    if ([self look]) [rows addObject:@"look"];
    [rows addObject:@"session"];
    if ([self.snapshot[@"stage"] integerValue]>=1 && ![self.snapshot[@"startRefused"] boolValue]) [rows addObject:@"after"];   // nothing restarts after a refusal
    return rows;
}
// The recovery backup, before anything is authorized; nil where the host doesn't ask.
- (NSDictionary *)look { return [self.snapshot[@"stage"] integerValue]==0?self.snapshot[@"lookView"]:nil; }
- (NSString *)lookText {
    NSMutableArray *lines=[NSMutableArray array];for (NSString *key in [self look][@"text"]) [lines addObject:TIOText(key)];
    return [lines componentsJoinedByString:@"\n"];
}
- (BOOL)largeText { return UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory); }
// A row's button: beside its text, or under it at the accessibility text sizes.
- (void)put:(UIButton *)button in:(UITableViewCell *)cell {
    if ([self largeText] && [cell isKindOfClass:TIOOTACell.class]) ((TIOOTACell *)cell).fixUnder=button; else cell.accessoryView=button;
}
// With its whole text, as the installer reading. "Go on" is the page's second button.
- (void)configureLook:(UITableViewCell *)cell {
    NSDictionary *view=[self look];NSString *text=[self lookText],*hold=view[@"hold"];
    if (view[@"check"] && !self.actionBusy) [self put:[self fixButton:TIOText(view[@"check"]) identifier:@"ota-fix-look" tag:7] in:cell];
    cell.accessibilityIdentifier=@"ota-check-look";
    [self finishCell:cell title:TIOText(@"ota.look.title") detail:text state:[view[@"settled"] boolValue]?TIOOTACheckOK:[hold hasPrefix:@"asking"]?TIOOTACheckPending:TIOOTACheckAction];
    cell.detailTextLabel.text=text;
    if ([hold isEqual:@"stuck"] && !FixtureMode) TIOOTALookStuckShown();
}
// With its whole reason: what to do now stands only there.
- (void)configureInstaller:(UITableViewCell *)cell {
    NSDictionary *s=self.snapshot;NSInteger tap=[s[@"installerTap"] integerValue];NSString *detail=s[@"installerText"];
    if (tap && !self.actionBusy) [self put:[self fixButton:TIOText(tap==1?@"ota.installer.button":@"flashDump.stop") identifier:@"ota-fix-installer" tag:tap==1?5:6] in:cell];
    cell.accessibilityIdentifier=@"ota-check-installer";
    [self finishCell:cell title:TIOText(@"flashDump.installer.read") detail:detail state:[s[@"installer"] integerValue]];
    cell.detailTextLabel.text=detail;
}

- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView { return [self listsChecks]?(NSInteger)self.checkSections.count:1; }
- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (![self listsChecks]) return [self rowCount];
    return section<(NSInteger)self.checkSections.count?[self.checkSections[section][@"rows"] count]:0;
}
- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if ([self.snapshot[@"phase"] integerValue]==TIOOTAPhaseUnavailable) return TIOText(@"ota.title");
    if ([self listsChecks]) return section<(NSInteger)self.checkSections.count?self.checkSections[section][@"title"]:nil;
    return StepName(self.step);
}
// Under the picker, what a stock flash costs, only while the stock package is picked.
- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    NSString *text=[self listsChecks]&&section<(NSInteger)self.checkSections.count?self.checkSections[section][@"footer"]:nil;
    return text.length?text:nil;
}
- (UITableViewCell *)tableView:(__unused UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    BOOL fold=[[self keyAt:path] isEqual:@"passed"];
    UITableViewCell *cell=[[TIOOTACell alloc] initWithStyle:fold?UITableViewCellStyleValue1:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    [self configureCell:cell at:path];
    return cell;
}
// The folded row opens and closes the passed checks in place; a tap on any other row does nothing.
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (![[self keyAt:path] isEqual:@"passed"]) return;
    self.passedOpen=!self.passedOpen;
    self.checkSections=[self checkSectionsFor:self.snapshot];self.renderedLayout=[self layoutSignature];
    [tableView reloadData];[tableView layoutIfNeeded];
    UITableViewCell *fold=[tableView cellForRowAtIndexPath:path];
    if (fold) UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,fold);
}
- (void)tableView:(__unused UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(__unused NSInteger)section {
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        UILabel *label=((UITableViewHeaderFooterView *)view).textLabel;
        TIODesignStyleHeaderLabel(label);
    }
}

- (void)tableView:(__unused UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(__unused NSIndexPath *)path {
    TIOStyleResearchCell(cell);
    [self configureCell:cell at:path];
}

- (UIButton *)fixButton:(NSString *)title identifier:(NSString *)identifier tag:(NSInteger)tag {
    UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *configuration=UIButtonConfiguration.tintedButtonConfiguration;
    configuration.buttonSize=UIButtonConfigurationSizeSmall;
    configuration.title=title;
    configuration.cornerStyle=UIButtonConfigurationCornerStyleCapsule;
    configuration.background.backgroundColor=TIODesignColor(TIODesignColorAccentSoft);
    configuration.baseForegroundColor=TIODesignColor(TIODesignColorAccent);
    configuration.contentInsets=NSDirectionalEdgeInsetsMake(TIOSpace2,14,TIOSpace2,14);
    configuration.titleTextAttributesTransformer=^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *attributes){
        NSMutableDictionary *next=[attributes mutableCopy];next[NSFontAttributeName]=TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold);return next;
    };
    button.configuration=configuration;
    button.accessibilityIdentifier=identifier;
    button.tag=tag;
    [button addTarget:self action:@selector(fixTapped:) forControlEvents:UIControlEventTouchUpInside];
    // At least 44 pt by its frame, not by constraints: a cell measured again with a constrained accessory came out the
    // accessory's height, which cut a status that wraps beside it.
    [button sizeToFit];
    CGRect frame=button.frame;frame.size.width=MAX(frame.size.width,TIOHitMin);frame.size.height=MAX(frame.size.height,TIOHitMin);button.frame=frame;
    return button;
}

- (void)configureCell:(UITableViewCell *)cell at:(NSIndexPath *)path {
    NSDictionary *s=self.snapshot;
    cell.accessoryView=nil;cell.detailTextLabel.accessibilityLabel=nil;
    if ([cell isKindOfClass:TIOOTACell.class]) ((TIOOTACell *)cell).fixUnder=nil;
    cell.imageView.image=nil;
    cell.textLabel.textColor=TIODesignColor(TIODesignColorLabel);
    cell.detailTextLabel.textColor=TIODesignColor(TIODesignColorLabelSecondary);
    cell.textLabel.font=TIODesignFont(TIODesignTextStyleBody);
    cell.detailTextLabel.font=TIODesignFont(TIODesignTextStyleSubheadline);
    cell.textLabel.adjustsFontForContentSizeCategory=YES;cell.detailTextLabel.adjustsFontForContentSizeCategory=YES;
    cell.textLabel.numberOfLines=0;
    cell.detailTextLabel.numberOfLines=0;
    cell.selectionStyle=UITableViewCellSelectionStyleNone;
    cell.accessibilityIdentifier=nil;
    TIOOTACheck state=TIOOTACheckPending;
    NSString *title=nil,*detail=nil;BOOL whole=NO;   // whole: steps 2 and 3 show this text in full
    NSInteger row=path.row;
    if ([s[@"phase"] integerValue]==TIOOTAPhaseUnavailable) {
        title=TIOText(@"ota.unavailable");
        detail=@"";
        cell.imageView.image=[UIImage systemImageNamed:@"info.circle"];
    } else if ([self listsChecks]) {
        NSString *key=[self keyAt:path];
        if ([key isEqual:@"picker"]) {
            // The package picker across the row, under its group's title: the first package at every launch; disabled
            // once a transfer has started. What each package holds is in the page's (i).
            UISegmentedControl *picker=[self pickerForStage:[s[@"stage"] integerValue]];
            if (picker.superview!=cell.contentView) {
                picker.translatesAutoresizingMaskIntoConstraints=NO;[cell.contentView addSubview:picker];
                UILayoutGuide *margins=cell.contentView.layoutMarginsGuide;
                [NSLayoutConstraint activateConstraints:@[
                    [picker.topAnchor constraintEqualToAnchor:margins.topAnchor],[picker.bottomAnchor constraintEqualToAnchor:margins.bottomAnchor],
                    [picker.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],[picker.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor]]];
            }
            cell.textLabel.text=nil;cell.detailTextLabel.text=nil;cell.isAccessibilityElement=NO;
            cell.accessibilityIdentifier=@"ota-package-picker-row";
            return;
        }
        if ([key isEqual:@"passed"]) { [self configurePassed:cell section:path.section];return; }
#if TIO_WIRE_LOG
        if ([key isEqual:@"recordAtLaunch"]) {
            TIOOTACheck recording=[s[@"recordAtLaunch"] integerValue];
            if (recording==TIOOTACheckAction && !self.actionBusy) [self put:[self fixButton:TIOText(@"ota.fix") identifier:@"ota-fix-recordAtLaunch" tag:4] in:cell];
            cell.accessibilityIdentifier=@"ota-check-recordAtLaunch";
            [self finishCell:cell title:TIOText(@"wirelog.autostart") detail:TIOText(recording==TIOOTACheckOK?@"ota.record.on":@"ota.record.off") state:recording];
            return;
        }
#endif
        if ([key hasPrefix:@"stop."]) {
            NSString *kind=[key substringFromIndex:5];
            cell.accessibilityIdentifier=[@"ota-stop-" stringByAppendingString:kind];
            [self finishCell:cell title:TIOText([kind isEqual:@"host"]?@"ota.stop.host.title":@"ota.stop.request.title") detail:TIOOTAWizardLastingStopText(s,kind) state:TIOOTACheckFail];
            return;
        }
        if ([key isEqual:@"folder"]) {
            cell.accessibilityIdentifier=@"ota-check-folder";
            [self finishCell:cell title:TIOText(@"ota.folder.title") detail:s[@"folderText"] state:TIOOTACheckAction];
            return;
        }
        // Each check with its full status and its one action, wherever it is listed.
        if ([key isEqual:@"package"]) {
            title=TIOFormat(@"ota.check.package",FirmwareName());
            state=[s[@"package"] integerValue];
            detail=state==TIOOTACheckOK?TIOText(@"ota.package.ok"):
                   state==TIOOTACheckPending?TIOText(@"ota.package.checking"):
                   self.packageMissing?TIOText(@"ota.package.missing"):TIOText(@"ota.package.bad");
            if (state==TIOOTACheckFail && !self.actionBusy) [self put:[self fixButton:TIOText(@"ota.package.import") identifier:@"ota-fix-package" tag:1] in:cell];
            cell.accessibilityIdentifier=@"ota-check-package";
        } else if ([key isEqual:@"source"]) {
            title=TIOText(@"ota.check.source");state=[s[@"source"] integerValue];
            detail=TIOText(state==TIOOTACheckOK?@"ota.source.ok":state==TIOOTACheckPending?@"ota.source.pending":@"ota.source.fail");
            cell.accessibilityIdentifier=@"ota-check-source";
        } else if ([key isEqual:@"protect"]) {
            title=TIOText(@"ota.check.protect");state=[s[@"protect"] integerValue];
            detail=TIOText(state==TIOOTACheckOK?@"ota.protect.ok":@"ota.protect.fail");
            cell.accessibilityIdentifier=@"ota-check-protect";
        } else if ([key isEqual:@"autoUpdate"]) {
            title=TIOText(@"ota.check.auto");state=[s[@"autoUpdate"] integerValue];
            TIOAutoUpdateState autoState=[s[@"autoUpdateState"] integerValue];
            detail=TIOText(autoState==TIOAutoUpdateOff?@"ota.auto.off":autoState==TIOAutoUpdateOn?@"ota.auto.on":@"ota.auto.missing");
            if (state==TIOOTACheckAction && !self.actionBusy) [self put:[self fixButton:TIOText(@"ota.fix") identifier:@"ota-fix-autoUpdate" tag:2] in:cell];
            cell.accessibilityIdentifier=@"ota-check-autoUpdate";
        } else if ([key isEqual:@"version"]) {
            // The version read's one action, the same Fix as on the Install step: where to read it.
            title=TIOText(@"ota.check.version");state=[s[@"version"] integerValue];
            detail=[self versionStatus];
            whole=[s[@"alreadyRuns"] length] || [s[@"versionText"] length];
            // On glasses that run it already there is nothing to fix.
            if (![s[@"alreadyRuns"] length] && state!=TIOOTACheckOK && !self.actionBusy) [self put:[self fixButton:TIOText(@"ota.fix") identifier:@"ota-fix-version" tag:3] in:cell];
            cell.accessibilityIdentifier=@"ota-check-version";
        } else return;
    } else if (self.step==2) {
        if (row==0) {
            title=TIOText(@"ota.step.download");
            BOOL armed=[s[@"downloadArmed"] boolValue];
            detail=armed?TIOFormat(@"ota.download.window",TIOOTAFormatClock([s[@"downloadSecondsLeft"] integerValue])):TIOText(@"ota.download.closed");
            state=armed?TIOOTACheckOK:TIOOTACheckPending;
            cell.accessibilityIdentifier=@"ota-download-window";
        } else if (row==1) {
            cell.textLabel.text=TIOText(@"ota.download.how");
            cell.detailTextLabel.text=@"";
            cell.textLabel.numberOfLines=0;
            cell.textLabel.font=TIODesignFont(TIODesignTextStyleFootnote);
            cell.textLabel.textColor=TIODesignColor(TIODesignColorLabelSecondary);
            cell.accessibilityIdentifier=@"ota-download-how";
            return;
        } else {
            title=TIOText(@"ota.download.verify");state=[s[@"directory"] integerValue];
            detail=[self directoryStatus];cell.accessibilityIdentifier=@"ota-download-directory";
            if ([s[@"folderText"] length]) {detail=s[@"folderText"];state=TIOOTACheckAction;whole=YES;}
        }
    } else {
        NSArray<NSString *> *rows=[self installRows];NSString *key=row<(NSInteger)rows.count?rows[row]:nil;
        if (!key) return;
        if ([key isEqual:@"installer"]) { [self configureInstaller:cell];return; }
        if ([key isEqual:@"look"]) { [self configureLook:cell];return; }
        if ([key isEqual:@"version"]) {
            title=TIOText(@"ota.check.version");state=[s[@"version"] integerValue];
            detail=[self versionStatus];
            whole=[s[@"alreadyRuns"] length] || [s[@"versionText"] length];
            // On glasses that run it already there is nothing to fix.
            if (![s[@"alreadyRuns"] length] && state!=TIOOTACheckOK && !self.actionBusy) [self put:[self fixButton:TIOText(@"ota.fix") identifier:@"ota-fix-version" tag:3] in:cell];
            cell.accessibilityIdentifier=@"ota-install-version";
        } else if ([key isEqual:@"directory"]) {
            title=TIOText(@"ota.download.verify");state=[s[@"directory"] integerValue];
            detail=[self directoryStatus];cell.accessibilityIdentifier=@"ota-install-directory";
            if ([s[@"folderText"] length]) {detail=s[@"folderText"];state=TIOOTACheckAction;whole=YES;}
        } else if ([key isEqual:@"session"]) {
            NSInteger stage=[s[@"stage"] integerValue];
            title=TIOText(@"ota.step.install");
            if (stage==1) {detail=TIOText(@"ota.install.authorized");state=TIOOTACheckOK;}
            else if (stage==2) {detail=TIOFormat(@"ota.install.sending",(unsigned long)[s[@"validatedSlices"] unsignedIntegerValue]);state=TIOOTACheckPending;}
            else if (stage==3) {
                detail=TIOFormat(@"ota.install.failed",s[@"failure"]?:@"");
                state=TIOOTACheckFail;cell.detailTextLabel.textColor=TIODesignColor(TIODesignColorStatusDanger);
            } else if ([s[@"installText"] length]) {detail=s[@"installText"];state=TIOOTACheckAction;whole=YES;}   // why, for as long as nothing is authorized again
            else {detail=TIOText(@"ota.install.notAuthorized");state=TIOOTACheckPending;}
            cell.accessibilityIdentifier=@"ota-install-session";
        } else {
            // RayNeo stays open until the glasses have reconnected, so the wire log has the first connection of the new firmware.
            cell.textLabel.text=TIOText(@"ota.install.after");
            cell.detailTextLabel.text=@"";
            cell.textLabel.font=TIODesignFont(TIODesignTextStyleFootnote);
            cell.textLabel.textColor=TIODesignColor(TIODesignColorLabelSecondary);
            cell.accessibilityIdentifier=@"ota-install-after";
            return;
        }
    }
    [self finishCell:cell title:title detail:detail state:state];
    if (whole || ([cell.accessibilityIdentifier isEqual:@"ota-install-session"] && [s[@"startRefused"] boolValue])) cell.detailTextLabel.text=detail;   // after a refused start what to do now stands only there
}

- (void)finishCell:(UITableViewCell *)cell title:(NSString *)title detail:(NSString *)detail state:(TIOOTACheck)state {
    NSDictionary *s=self.snapshot;
    cell.textLabel.text=title;
    // Step 1 shows each check's status in full; steps 2 and 3 still shorten theirs.
    cell.detailTextLabel.text=[self listsChecks]?detail:ShortStatus(detail);
    if (title && [s[@"phase"] integerValue]!=TIOOTAPhaseUnavailable) {
        NSString *symbol=state==TIOOTACheckOK?@"checkmark.circle.fill":
                         state==TIOOTACheckFail?@"xmark.circle.fill":
                         state==TIOOTACheckAction?@"exclamationmark.triangle.fill":@"clock";
        UIColor *color=state==TIOOTACheckOK?TIODesignColor(TIODesignColorStatusOk):
                       state==TIOOTACheckFail?TIODesignColor(TIODesignColorStatusDanger):
                       state==TIOOTACheckAction?TIODesignColor(TIODesignColorStatusWarn):TIODesignColor(TIODesignColorLabelSecondary);
        UIImageSymbolConfiguration *configuration=[UIImageSymbolConfiguration configurationWithPointSize:20];
        UIImage *image=[[UIImage systemImageNamed:symbol] imageByApplyingSymbolConfiguration:configuration];
        cell.imageView.image=[[image imageWithTintColor:color] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        cell.imageView.accessibilityLabel=TIOText(state==TIOOTACheckOK?@"ota.state.ok":state==TIOOTACheckFail?@"ota.state.blocked":state==TIOOTACheckAction?@"ota.state.attention":@"ota.state.pending");
        // The state symbol is decorative; VoiceOver hears the state ahead of the detail text.
        cell.imageView.isAccessibilityElement=NO;
        cell.detailTextLabel.accessibilityLabel=[NSString stringWithFormat:@"%@. %@",cell.imageView.accessibilityLabel,detail?:@""];
    }
}

// The passed checks folded into one row: how many, and Show or Hide; a tap opens or closes them under it.
- (void)configurePassed:(UITableViewCell *)cell section:(NSInteger)section {
    NSUInteger n=[self.checkSections[section][@"passed"] unsignedIntegerValue];
    cell.textLabel.text=n==1?TIOText(@"ota.passed.one"):TIOFormat(@"ota.passed.many",(long)n);
    cell.detailTextLabel.text=TIOText(self.passedOpen?@"ota.passed.hide":@"ota.passed.show");
    cell.detailTextLabel.font=TIODesignFont(TIODesignTextStyleBody);
    UIImageSymbolConfiguration *configuration=[[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleFootnote]
        configurationByApplyingConfiguration:[UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightSemibold]];
    UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:self.passedOpen?@"chevron.up":@"chevron.down" withConfiguration:configuration]];
    chevron.tintColor=TIODesignColor(TIODesignColorLabelTertiary);chevron.isAccessibilityElement=NO;
    cell.accessoryView=chevron;
    cell.selectionStyle=UITableViewCellSelectionStyleDefault;
    cell.accessibilityTraits=UIAccessibilityTraitButton;
    cell.accessibilityIdentifier=@"ota-passed";
}

- (NSString *)versionStatus {
    NSDictionary *s=self.snapshot;
    if ([s[@"alreadyRuns"] length]) return TIOFormat(@"ota.version.already",s[@"alreadyRuns"]);
    if ([s[@"versionText"] length]) return s[@"versionText"];
    if ([s[@"version"] integerValue]!=TIOOTACheckOK) return TIOText(@"ota.version.stale");
    // The read counts only when the selected package accepts the version it reported (TIOOTAFlashStatus).
    return TIOFormat(@"ota.version.accepted",FirmwareName());
}

// One segmented control, kept across the 1 s refreshes so a touch or VoiceOver focus is not lost.
- (UISegmentedControl *)pickerForStage:(NSInteger)stage {
    if (!self.packagePicker) {
        NSMutableArray *names=[NSMutableArray array];
        for (NSUInteger i=0;i<TIOOTAPackageCount();i++) [names addObject:TIOOTAPackageDisplayName(TIOOTAPackageAt(i))];
        UISegmentedControl *picker=[[UISegmentedControl alloc] initWithItems:names];
        picker.accessibilityIdentifier=@"ota-package-picker";
        picker.accessibilityLabel=TIOText(@"ota.package.pick");
        [picker addTarget:self action:@selector(packageChanged:) forControlEvents:UIControlEventValueChanged];
        picker.apportionsSegmentWidthsByContent=YES;   // our name is longer than the stock one, and half of a narrow screen would cut it
        [picker sizeToFit];
        self.packagePicker=picker;
    }
    self.packagePicker.selectedSegmentIndex=(NSInteger)SelectedIndex();
    self.packagePicker.enabled=stage<2&&!self.actionBusy;
    return self.packagePicker;
}

// A change of package: refused once a transfer has started; otherwise the gate has cancelled a stage-1 authorization
// and the feed's window closes. Every check made for the previous package is dropped and the wizard returns to Check.
- (void)packageChanged:(UISegmentedControl *)picker {
    NSUInteger index=(NSUInteger)MAX(0,picker.selectedSegmentIndex);
    if (self.actionBusy || index==SelectedIndex()) { picker.selectedSegmentIndex=(NSInteger)SelectedIndex();return; }
    NSError *error=nil;
    if (!SelectPackage(index,&error)) {
        picker.selectedSegmentIndex=(NSInteger)SelectedIndex();
        [self refreshSnapshot];
        TIONotice(self,TIOText(@"ota.package.notChanged"),error.localizedDescription);
        return;
    }
    CloseDownload();
    self.packageOK=nil;self.packageError=nil;self.packageMissing=NO;
    self.directoryOK=nil;self.directoryError=nil;
    self.step=1;self.choseStep=YES;
    TIOAttachInfo(self,TIOText(@"ota.info.title"),InfoBody());
    RefreshReport();
    [self refreshSnapshot];
    [self runChecksIfNeeded];
}

- (NSString *)directoryStatus {
    TIOOTACheck state=[self.snapshot[@"directory"] integerValue];
    if (state==TIOOTACheckOK) return TIOFormat(@"ota.download.ok",FirmwareName());
    if (state==TIOOTACheckPending) return TIOText(@"ota.download.waiting");
    return ShortStatus(self.directoryError.localizedDescription?:TIOText(@"ota.download.waiting"));
}

- (void)startPackageVerification {
    if (FixtureMode || self.packageBusy || self.actionBusy) return;
    self.packageBusy=YES;self.packageOK=nil;self.packageError=nil;self.packageMissing=NO;
    [self refreshSnapshot];
    // The package selected now; a result that arrives after a change of selection is dropped and the check runs again.
    NSDictionary *package=SelectedPackage();NSUInteger generation=SelectionGeneration();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSError *error=nil;BOOL ok=VerifyPackage(package,&error);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.packageBusy=NO;
            if (generation!=SelectionGeneration()) { [self refreshSnapshot];[self runChecksIfNeeded];return; }
            self.packageOK=@(ok);self.packageError=error;
            self.packageMissing=!ok && [error.domain isEqual:@"TIOOTAWizard"] && error.code==404;
            [self refreshSnapshot];
        });
    });
}

- (void)startDirectoryCheck {
    if (FixtureMode || self.directoryBusy || self.actionBusy) return;
    self.directoryBusy=YES;self.directoryOK=nil;self.directoryError=nil;
    [self refreshSnapshot];
    // The folder is checked against the package selected now (a folder holding the other package fails with the
    // member mismatch message); a result that arrives after a change of selection is dropped.
    NSDictionary *package=SelectedPackage();NSUInteger generation=SelectionGeneration();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSError *error=nil;BOOL ok=CheckDirectory(package,&error);
        NSDictionary *folder=ok?LookAtFolder(YES):nil;   // while RayNeo still downloads or unpacks, other names come and go
        dispatch_async(dispatch_get_main_queue(), ^{
            self.directoryBusy=NO;
            if (generation!=SelectionGeneration()) { [self refreshSnapshot];return; }
            self.directoryOK=@(ok);self.directoryError=error;
            if (folder) self.folder=folder;
            [self refreshSnapshot];
        });
    });
}

// When the page opens: what Authorize would refuse later shows now. Not while the download is open. A folder that already holds the whole
// package is judged as after the download; startDirectoryCheck does that again when a download has just finished.
- (void)startFolderCheck {
    if (FixtureMode || self.actionBusy || [self.snapshot[@"stage"] integerValue]!=0 || [self.snapshot[@"downloadArmed"] boolValue]) return;
    NSDictionary *package=SelectedPackage();NSUInteger generation=SelectionGeneration();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSDictionary *folder=LookAtFolder(CheckDirectory(package,nil));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation!=SelectionGeneration()) return;
            self.folder=folder;[self refreshSnapshot];
        });
    });
}

- (void)runAction:(BOOL(^)(NSError **error))action completion:(void(^)(BOOL ok,NSError *error))completion {
    if (self.actionBusy) return;
    self.actionBusy=YES;[self updateButtons];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSError *error=nil;BOOL ok=action(&error);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.actionBusy=NO;
            RefreshReport();
            [self refreshSnapshot];
            if (completion) completion(ok,error);
        });
    });
}

- (void)fixTapped:(UIButton *)sender {
    if (self.actionBusy) return;
    if (sender.tag==1) {
        UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeZIP] asCopy:YES];
        picker.allowsMultipleSelection=NO;picker.delegate=self;
        [self presentViewController:picker animated:YES completion:nil];
    } else if (sender.tag==2) {
        [self fixAutoUpdate];
    } else if (sender.tag==3) {
        [self openVersionInstructions];
    } else if (sender.tag==5 || sender.tag==6) {   // what the button said, not what would fit by now
        if (!FixtureMode) { if (sender.tag==5) TIOInstallerCheckRead(); else TIOInstallerCheckStop(); }
        [self refreshSnapshot];
    } else if (sender.tag==7) {
        NSString *why=FixtureMode?nil:TIOOTALookCheck();[self refreshSnapshot];
        if (why) TIONotice(self,TIOText(@"ota.look.title"),why);
    }
#if TIO_WIRE_LOG
    // The same question as the switch on the Wire log page. It changes the next launch, not the recording now.
    if (sender.tag==4) {
        TIOConfirm(self,TIOText(@"wirelog.autostart.title"),TIOText(@"wirelog.record.message"),TIOText(@"wirelog.autostart.action"),NO,^{
            TIOWireLogSetAutoStart(YES);[self refreshSnapshot];
        });
    }
#endif
}

- (void)fixAutoUpdate {
    if ([self.snapshot[@"autoUpdateState"] integerValue]==TIOAutoUpdateOn && [self.snapshot[@"autoUpdateFixable"] boolValue]) {
        TIOConfirm(self,TIOText(@"ota.fix.autoOn.title"),TIOText(@"ota.fix.autoOn.message"),
                   TIOText(@"ota.fix.autoOn.action"),NO,^{
            [self runAction:^BOOL(__unused NSError **error){return DisableAuto();} completion:^(BOOL wrote,__unused NSError *error){
                if (!wrote) [self showAutoUpdateInstructions];
            }];
        });
    } else {
        [self showAutoUpdateInstructions];
    }
}

- (void)showAutoUpdateInstructions {
    TIOConfirm(self,TIOText(@"ota.fix.autoMissing.title"),TIOText(@"ota.fix.autoMissing.message"),
               TIOText(@"common.goRayNeo"),NO,^{TIOCloseResearch(self);});
}

- (void)openVersionInstructions {
    TIOConfirm(self,TIOText(@"ota.fix.version.title"),TIOText(@"ota.fix.version.message"),
               TIOText(@"common.goRayNeo"),NO,^{TIOCloseResearch(self);});
}

- (void)primaryTapped {
    if (self.actionBusy) return;
    NSDictionary *s=self.snapshot;
    NSInteger stage=[s[@"stage"] integerValue];
    if (self.step==3 && (stage==1 || stage==3)) { TIOCloseResearch(self);return; }
    if (self.packageBusy || self.directoryBusy) return;
    if (self.step==1) {
        if (![s[@"canContinueFromCheck"] boolValue]) return;
        self.step=2;self.choseStep=YES;[self refreshSnapshot];[self runChecksIfNeeded];
        return;
    }
    if (self.step==2) {
        NSString *action=TIOOTAWizardDownloadButtons(s)[@"primaryAction"];
        if ([action isEqual:@"continue"]) {
            self.step=3;self.choseStep=YES;[self refreshSnapshot];return;
        }
        if ([action isEqual:@"leave"]) { TIOCloseResearch(self);return; }
        if (![s[@"canDownload"] boolValue]) return;
        [self runAction:^BOOL(NSError **error){return OpenDownload(error);} completion:^(BOOL ok,NSError *error){
            if (!ok) TIONotice(self,TIOText(@"ota.download.failed"),error.localizedDescription);
        }];
        return;
    }
    if (stage==2 || ![s[@"canAuthorize"] boolValue]) return;
    TIOConfirm(self,TIOFormat(@"ota.install.confirm.title",FirmwareName()),
               TIOText(@"ota.install.confirm.message"),TIOText(@"ota.install.confirm.action"),YES,^{
        // TIOOTAFlashAuthorize calls the main-thread-only TDPPhonePauseForOTA.
        if (self.actionBusy) return;
        self.actionBusy=YES;[self updateButtons];
        NSError *error=nil;BOOL ok=Authorize(&error);
        self.actionBusy=NO;
        RefreshReport();
        [self refreshSnapshot];
        if (!ok) TIONotice(self,TIOText(@"ota.install.notAuthorized"),error.localizedDescription);
    });
}

- (void)secondaryTapped {
    if (self.actionBusy) return;
    NSString *downloadAction=self.step==2?TIOOTAWizardDownloadButtons(self.snapshot)[@"secondaryAction"]:nil;
    if ([downloadAction isEqual:@"stop"]) {
        [self runAction:^BOOL(__unused NSError **error){CloseDownload();return YES;} completion:nil];
    } else if ([downloadAction isEqual:@"continue"]) {
        if (self.packageBusy || self.directoryBusy) return;
        self.step=3;self.choseStep=YES;[self refreshSnapshot];
    } else if (self.step==3 && [self goOn]) {
        NSArray<NSString *> *confirm=[self look][@"confirm"];NSDictionary *seen=self.lookSeen;dispatch_block_t go=^{ if (!FixtureMode) TIOOTALookGoOn(seen);[self refreshSnapshot]; };
        if (!confirm.count) { go();return; }   // "Go on anyway": the row is the warning already
        NSMutableArray *message=[NSMutableArray array];for (NSUInteger i=1;i<confirm.count;i++) [message addObject:TIOText(confirm[i])];
        TIOConfirm(self,TIOText(confirm[0]),[message componentsJoinedByString:@"\n\n"],TIOText([self goOn]),YES,go);
    } else if (self.step==3 && [self.snapshot[@"stage"] integerValue]==1) {
        [self runAction:^BOOL(__unused NSError **error){return Revoke();} completion:^(BOOL ok,__unused NSError *error){
            if (ok) TIONotice(self,TIOText(@"ota.install.revoked"),nil);
        }];
    }
}

- (void)documentPicker:(__unused UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count!=1 || self.actionBusy || self.packageBusy) return;
    NSURL *source=urls.firstObject;
    self.packageBusy=YES;self.packageOK=nil;self.packageError=nil;
    [self refreshSnapshot];
    NSDictionary *package=SelectedPackage();NSUInteger generation=SelectionGeneration();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        BOOL access=[source startAccessingSecurityScopedResource];
        NSError *error=nil;BOOL ok=ImportPackage(source,package,&error);
        if (access) [source stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.packageBusy=NO;
            if (generation!=SelectionGeneration()) { [self refreshSnapshot];[self runChecksIfNeeded];return; }
            self.packageError=error;
            if (ok) [self startPackageVerification];
            else {self.packageOK=@NO;self.packageMissing=NO;[self refreshSnapshot];}
        });
    });
}
@end

UIViewController *TIOExperimentalOTAController(void) { return [TIOOTAWizard new]; }

#if TIO_UI_PREVIEW
// The package check's result in place of the fixture's: NSNull leaves it running, a number is its result, nil the fixture's.
static id FixturePackageOK;
void TIOOTAWizardSetFixturePackage(id packageOK) { FixturePackageOK=packageOK; }
void TIOOTAWizardUseFixture(NSString *name) {
    [TIOOTAWizard class]; // Force +initialize before replacing the action blocks.
    FixtureMode=YES;
    NSString *fixture=[name copy];
    Inputs=^{
        NSMutableDictionary *inputs=[TIOOTAWizardFixture(fixture) mutableCopy];
        if (FixturePackageOK) inputs[@"packageOK"]=FixturePackageOK==NSNull.null?nil:FixturePackageOK;
        return (NSDictionary *)inputs;
    };
    RefreshReport=^{};
    OpenDownload=^BOOL(__unused NSError **error){return YES;};
    CloseDownload=^{};
    Authorize=^BOOL(__unused NSError **error){return YES;};
    Revoke=^BOOL{return YES;};
    DisableAuto=^BOOL{return YES;};
    VerifyPackage=^BOOL(__unused NSDictionary *package,__unused NSError **error){return YES;};
    ImportPackage=^BOOL(__unused NSURL *source,__unused NSDictionary *package,__unused NSError **error){return YES;};
    CheckDirectory=^BOOL(__unused NSDictionary *package,__unused NSError **error){return YES;};
    // Glasses that run this release's build; with missing-key they have not answered.
    NSString *code=[@"" stringByPaddingToLength:64 withString:@"1" startingAtIndex:0];
    GlassesFirmware=^NSString *{return TIOFirmwareShownIn(@{code:TIO_FW_DEFAULT_NAME},[fixture isEqualToString:@"missing-key"]?nil:code);};
    // The preview keeps its own selection; the gate's is never touched.
    static NSUInteger fixtureIndex,fixtureGeneration;fixtureIndex=0;
    SelectedIndex=^NSUInteger{return fixtureIndex;};
    SelectionGeneration=^NSUInteger{return fixtureGeneration;};
    SelectPackage=^BOOL(NSUInteger index,__unused NSError **error){if(!TIOOTAPackageAt(index))return NO;if(index!=fixtureIndex){fixtureIndex=index;fixtureGeneration++;}return YES;};
}
#endif
