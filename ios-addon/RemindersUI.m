#import "RemindersUI.h"
#import "RemindersPage.h"
#import "RemindersRuntime.h"
#import "RemindersSource.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#import "TIOKit.h"
#import "TIOLanguage.h"

@interface TIORemindersPanel:UITableViewController
@property(nonatomic,copy) NSArray<NSDictionary *> *sections;
@property(nonatomic,copy) NSDictionary *fixed;   // preview facts
@property(nonatomic,copy) NSDictionary *counts;
@property(nonatomic) NSUInteger reads;           // the newest read: an older one's answer is not shown
@end
@implementation TIORemindersPanel
- (void)viewDidLoad{
    [super viewDidLoad];self.title=TIOText(@"hub.row.reminders");
    TIOStyleResearchTable(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=48;
    TIOAttachInfo(self,self.title,TIORemindersPageInfo());
    if(!self.fixed){
        // Back from iPhone Settings the access may have changed; EventKit tells of a change to a list or a reminder.
        for(NSString *name in @[UIApplicationDidBecomeActiveNotification,TIORemindersDidChangeNotification,TIORemindersStatusDidChangeNotification])
            [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(read) name:name object:nil];
    }
    [self show:self.fixed?:@{}];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self read];}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)read{
    if(self.fixed||!self.isViewLoaded)return;
    // Not before there is access: this makes the store, and one that is older than the access may show no lists. The access can
    // also come through the RayNeo app's own question.
    if(TIORemindersAuthorization()==TIORemindersAccessFull)TIORemindersObserveChanges();
    NSUInteger mine=++self.reads;__weak typeof(self) weak=self;
    TIORemindersPageFacts(^(NSDictionary *facts){if(weak&&weak.reads==mine)[weak show:facts];});
}
- (void)show:(NSDictionary *)facts{
    // While the reminders are read again the last numbers stay on screen.
    if(facts[@"counts"]||[facts[@"failed"] boolValue])self.counts=facts[@"counts"];
    else if(self.counts){NSMutableDictionary *f=[facts mutableCopy];f[@"counts"]=self.counts;facts=f;}
    self.sections=facts.count?TIORemindersPageSections(facts):@[];[self.tableView reloadData];
}
- (NSDictionary *)rowAt:(NSIndexPath *)path{return self.sections[path.section][@"rows"][path.row];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return (NSInteger)self.sections.count;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return (NSInteger)[self.sections[section][@"rows"] count];}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section{NSString *s=self.sections[section][@"title"];return s.length?s:nil;}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section{NSString *s=self.sections[section][@"footer"];return s.length?s:nil;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path{
    NSDictionary *row=[self rowAt:path];NSString *kind=row[@"kind"];
    UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    __weak typeof(self) weak=self;
    if([kind isEqual:@"switch"])TIOKitSwitchRow(cell,row[@"title"],[row[@"on"] boolValue],^(BOOL on){[weak switched:row on:on];});
    else if([kind isEqual:@"action"])TIOKitActionRow(cell,row[@"title"]);
    else{TIOKitValueRow(cell,row[@"title"],row[@"value"]);cell.accessoryType=UITableViewCellAccessoryNone;cell.selectionStyle=UITableViewCellSelectionStyleNone;}
    TIOKitRowSetDetail(cell,row[@"detail"]);
    cell.accessibilityIdentifier=[@"reminders-" stringByAppendingString:row[@"id"]];
    return cell;
}
- (void)switched:(NSDictionary *)row on:(BOOL)on{
    if(self.fixed)return;
    if(row[@"list"])TIORemindersSetList(row[@"list"],on);
    else if([row[@"id"] isEqual:@"show"]&&on){
        [self.tableView reloadData];   // the switch shows off until the question is answered
        __weak typeof(self) weak=self;
        TIOConfirm(self,TIOText(@"reminders.show.title"),TIOText(@"reminders.show.message"),TIOText(@"reminders.show.action"),NO,^{TIORemindersSetShown(YES);TIOHubReload();[weak read];});
        return;
    }
    else if([row[@"id"] isEqual:@"show"]){TIORemindersSetShown(NO);TIOHubReload();}
    else if([row[@"id"] isEqual:@"due"])TIORemindersSetDueOrder(on);
    [self read];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path{
    [tableView deselectRowAtIndexPath:path animated:YES];
    if(self.fixed)return;
    NSString *ident=[self rowAt:path][@"id"];__weak typeof(self) weak=self;
    if([ident isEqual:@"allow"])TIORemindersRequestAccess(^(TIORemindersAccess access){[weak read];});
    else if([ident isEqual:@"settings"])[UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
    else if([ident isEqual:@"again"])[self read];
    else if([ident isEqual:@"giveBack"]){TIORemindersGiveBack();TIOHubReload();[self read];}
}
@end
UIViewController *TIORemindersController(void){return [[TIORemindersPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];}
#if TIO_UI_PREVIEW
UIViewController *TIORemindersPreviewController(NSDictionary *facts){TIORemindersPanel *page=[[TIORemindersPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];page.fixed=facts;return page;}
#endif
