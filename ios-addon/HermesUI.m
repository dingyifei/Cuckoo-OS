#import "HermesUI.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOLanguage.h"

@implementation TIOHermesHost @end

// Address and key with Test connection, as the Custom model page has them. Both are needed, so there is no saved address
// without its key.
static UIViewController *ConnectionForm(TIOHermesHost *host) {
    NSURL *saved=host.address();__block __weak TIOKitFormController *weakForm=nil;__block __weak TIOKitFormItem *weakRemove=nil;
    NSString *badAddress=TIOText(@"hub.hermes.address.error"),*badKey=TIOText(@"hub.hermes.key.error");
    TIOKitFormField *address=[TIOKitFormField fieldWithKey:@"address" label:TIOText(@"hub.hermes.address") text:saved.absoluteString];
    address.literal=YES;address.keyboardType=UIKeyboardTypeURL;address.placeholder=@"https://…/p/glasses";
    address.check=^NSString *(NSString *text){return TIOHermesBase(text)?nil:badAddress;};
    TIOKitFormField *key=[TIOKitFormField secretFieldWithKey:@"key" label:TIOText(@"hub.hermes.key") saved:saved&&host.key(saved).length];
    key.placeholder=TIOText(@"hub.form.keyPlaceholder");
    key.check=^NSString *(NSString *text){return !text.length||TIOHermesKeyValid(text)?nil:badKey;};
    // Asks what is typed: a key typed here, else the one saved for the typed address.
    TIOKitFormItem *test=[TIOKitFormItem actionItemWithTitle:TIOText(@"hub.api.test") run:^(NSDictionary<NSString *,NSString *> *values,void (^done)(NSString *,BOOL)){
        NSURL *base=TIOHermesBase(values[@"address"]);if(!base){done(badAddress,NO);return;}
        NSString *secret=values[@"key"].length?values[@"key"]:host.key(base);
        if(!TIOHermesKeyValid(secret)){done(secret.length?badKey:TIOText(@"hub.hermes.key.missing"),NO);return;}
        NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
        [host.client testAddress:base key:secret done:^(TIOHermesProblem problem){
            NSString *format=TIOText(@"hub.api.test.ok");
            done(problem?TIOText(TIOHermesProblemKey(problem)):[NSString stringWithFormat:format,NSProcessInfo.processInfo.systemUptime-start],!problem);
        }];
    }];
    TIOKitFormItem *remove=[TIOKitFormItem destructiveItemWithTitle:TIOText(@"hub.hermes.remove") run:^{
        TIOKitFormController *form=weakForm;if(!form)return;
        TIOConfirm(form,TIOText(@"hub.hermes.remove.title"),TIOText(host.chosen()?@"hub.hermes.remove.messageAnswer":@"hub.hermes.remove.message"),TIOText(@"hub.form.remove"),YES,^{
            if(!host.remove()){TIONotice(form,TIOText(@"未移除"),TIOText(@"hub.api.remove.failed"));return;}
            for(TIOKitFormField *f in form.model.fields){f.text=@"";f.saved=NO;}
            weakRemove.enabled=NO;[form reloadForm];
        });
    }];
    remove.enabled=saved!=nil;weakRemove=remove;
    TIOKitFormSave save=^(NSDictionary<NSString *,NSString *> *values,void (^done)(NSDictionary<NSString *,NSString *> *)){
        NSDictionary *errors=host.save(values[@"address"]?:@"",values[@"key"]?:@"");done(errors);if(errors)return;
        // The address as stored.
        TIOKitFormController *form=weakForm;[form.model fieldForKey:@"address"].text=host.address().absoluteString;[form.model fieldForKey:@"key"].saved=YES;weakRemove.enabled=YES;[form reloadForm];
    };
    TIOKitFormController *form=[[TIOKitFormController alloc]initWithTitle:TIOText(@"hub.form.connection") sections:@[
        [TIOKitFormSection sectionWithHeader:nil footer:TIOText(@"hub.hermes.connection.footer") items:@[[TIOKitFormItem itemWithField:address],[TIOKitFormItem itemWithField:key],test]],
        [TIOKitFormSection sectionWithHeader:nil footer:nil items:@[remove]]] save:save];
    weakForm=form;return form;
}

// One row of the pages below: how it looks and what a tap does.
@interface TIOHermesRow : NSObject
@property(nonatomic,copy) NSString *ident;
@property(nonatomic,copy) void (^fill)(UITableViewCell *cell);
@property(nonatomic,copy) dispatch_block_t tap;
@end
@implementation TIOHermesRow
+ (instancetype)row:(NSString *)ident fill:(void (^)(UITableViewCell *))fill tap:(dispatch_block_t)tap {TIOHermesRow *r=[self new];r.ident=ident;r.fill=fill;r.tap=tap;return r;}
@end
@interface TIOHermesGroup : NSObject
@property(nonatomic,copy) NSString *header,*footer;
@property(nonatomic,copy) NSArray<TIOHermesRow *> *rows;
@end
@implementation TIOHermesGroup
+ (instancetype)group:(NSString *)header rows:(NSArray<TIOHermesRow *> *)rows footer:(NSString *)footer {TIOHermesGroup *g=[self new];g.header=header;g.rows=rows;g.footer=footer;return g;}
@end

// A table drawn from -groups each time something changed.
@interface TIOHermesTable : UITableViewController
@property(nonatomic) NSArray<TIOHermesGroup *> *shown;
- (NSArray<TIOHermesGroup *> *)groups;
- (void)refresh;
@end
@implementation TIOHermesTable
- (NSArray<TIOHermesGroup *> *)groups {return @[];}
- (void)viewDidLoad {
    [super viewDidLoad];TIODesignStyleTable(self);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:TIOHermesDidChangeNotification object:nil];
}
- (void)viewWillAppear:(BOOL)animated {[super viewWillAppear:animated];[self refresh];}
- (void)refresh {self.shown=[self groups];[self.tableView reloadData];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t {return (NSInteger)self.shown.count;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {return (NSInteger)self.shown[(NSUInteger)s].rows.count;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {return self.shown[(NSUInteger)s].header;}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {return self.shown[(NSUInteger)s].footer;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    TIOHermesRow *row=self.shown[(NSUInteger)ip.section].rows[(NSUInteger)ip.row];
    UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    row.fill(cell);cell.accessibilityIdentifier=row.ident;return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];TIOHermesRow *row=self.shown[(NSUInteger)ip.section].rows[(NSUInteger)ip.row];if(row.tap)row.tap();
}
@end

// ---- Tasks
static NSArray<TIOHermesTask *> *Background(TIOHermesClient *client) {
    return [client.tasks filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(TIOHermesTask *t,NSDictionary *b){return t.phase==TIOHermesAway||t.phase==TIOHermesStopping;}]];
}
static NSArray<TIOHermesTask *> *Waiting(TIOHermesClient *client) {
    return [client.tasks filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(TIOHermesTask *t,NSDictionary *b){return t.phase==TIOHermesWaiting;}]];
}
static NSString *AskedAt(TIOHermesTask *t) {return [NSDateFormatter localizedStringFromDate:t.asked dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];}
// The question, or when it was asked: the phone stores it only while it waits, so a restart of the app forgets that of a run.
static NSString *TaskTitle(TIOHermesTask *t,NSUInteger limit) {
    if(t.question.length)return TIOHermesExcerpt(t.question,limit);
    NSString *format=TIOText(@"hermes.task.from");
    return [NSString stringWithFormat:format,AskedAt(t)];
}
static NSString *TaskState(TIOHermesTask *t) {
    return TIOText(t.phase==TIOHermesWaiting?@"hermes.waiting":t.phase==TIOHermesStopping?@"hermes.stopping":t.phase==TIOHermesEnded?@"hermes.state.stopped":t.wants?@"hermes.state.needsOK":@"hermes.working");
}
static void AskToStop(UIViewController *from,TIOHermesTask *task) {
    TIOConfirm(from,TIOText(@"hermes.stop.title"),TIOText(@"hermes.stop.message"),TIOText(@"hermes.stop"),YES,^{[task stop];});
}

// The page of the question goes with it. Hermes may take the question before that is answered, and then its run is stopped.
static void AskToDelete(UIViewController *from,TIOHermesTask *task) {
    TIOConfirm(from,TIOText(@"hermes.delete.title"),TIOText(@"hermes.delete.message"),TIOText(@"hermes.delete"),YES,^{if(task.phase==TIOHermesEnded)return;[task stop];[from.navigationController popViewControllerAnimated:YES];});
}

// What was asked, what Hermes wants before it goes on, the whole answer, and Stop.
@interface TIOHermesTaskPage : TIOHermesTable
@property(nonatomic) TIOHermesTask *task;
@property(nonatomic) BOOL asking;               // an answer to the permission question is on its way
@property(nonatomic,copy) NSString *note;       // what became of it, when it did not arrive
@end
@implementation TIOHermesTaskPage
- (void)viewDidLoad {[super viewDidLoad];self.title=TIOText(@"hub.row.hermes");}
static TIOHermesRow *TextRow(NSString *ident,NSString *text) {
    return [TIOHermesRow row:ident fill:^(UITableViewCell *cell){cell.textLabel.text=text;cell.textLabel.numberOfLines=0;TIODesignStyleRow(cell);cell.selectionStyle=UITableViewCellSelectionStyleNone;} tap:nil];
}
- (void)allow:(BOOL)allow {
    if(self.asking)return;
    self.asking=YES;self.note=nil;[self refresh];__weak typeof(self) weak=self;
    [self.task allow:allow done:^(NSString *line){weak.asking=NO;weak.note=line;[weak refresh];}];
}
- (NSArray<TIOHermesGroup *> *)groups {
    TIOHermesTask *t=self.task;TIOHermesNews *wants=t.wants;NSString *full=t.answer.full,*note=self.asking?TIOText(@"kit.sending"):self.note?TIOText(self.note):nil;
    NSMutableArray *groups=[NSMutableArray new];__weak typeof(self) weak=self;
    [groups addObject:[TIOHermesGroup group:TIOText(@"hermes.group.question") rows:@[TextRow(@"hermes-question",t.question.length?t.question:TaskTitle(t,0))] footer:nil]];
    if(wants){
        // A tool's name stands in command and the rest in detail, so both are shown.
        NSMutableArray *rows=[NSMutableArray new];
        if(wants.command)[rows addObject:TextRow(@"hermes-command",wants.command)];
        if(wants.detail)[rows addObject:TextRow(@"hermes-detail",wants.detail)];
        if(!rows.count)[rows addObject:TextRow(@"hermes-detail",TIOText(@"hermes.ok.noDetails"))];
        [rows addObject:[TIOHermesRow row:@"hermes-allow" fill:^(UITableViewCell *cell){TIOKitActionRow(cell,TIOText(@"hermes.ok.allow"));} tap:^{[weak allow:YES];}]];
        [rows addObject:[TIOHermesRow row:@"hermes-deny" fill:^(UITableViewCell *cell){TIOKitDestructiveRow(cell,TIOText(@"hermes.ok.deny"));} tap:^{[weak allow:NO];}]];
        [groups addObject:[TIOHermesGroup group:TIOText(@"hermes.notify.ok") rows:rows footer:note]];
    }
    NSMutableArray *answer=[NSMutableArray new];
    if(full.length)[answer addObject:TextRow(@"hermes-text",full)];
    if(t.phase==TIOHermesEnded&&t.problem)[answer addObject:TextRow(@"hermes-problem",TIOText(TIOHermesProblemKey(t.problem)))];
    if(answer.count)[groups addObject:[TIOHermesGroup group:TIOText(@"hermes.group.answer") rows:answer footer:nil]];
    if(t.phase!=TIOHermesEnded||!answer.count){
        NSMutableArray *rows=[NSMutableArray arrayWithObject:[TIOHermesRow row:@"hermes-state" fill:^(UITableViewCell *cell){
            TIOKitValueRow(cell,TIOText(@"hub.group.status"),TaskState(t));cell.accessoryType=UITableViewCellAccessoryNone;cell.selectionStyle=UITableViewCellSelectionStyleNone;} tap:nil]];
        if(t.phase==TIOHermesAway)[rows addObject:[TIOHermesRow row:@"hermes-stop" fill:^(UITableViewCell *cell){TIOKitDestructiveRow(cell,TIOText(@"hermes.stop"));} tap:^{AskToStop(weak,t);}]];
        if(t.phase==TIOHermesWaiting)[rows addObject:[TIOHermesRow row:@"hermes-delete" fill:^(UITableViewCell *cell){TIOKitDestructiveRow(cell,TIOText(@"hermes.delete"));} tap:^{AskToDelete(weak,t);}]];
        [groups addObject:[TIOHermesGroup group:nil rows:rows footer:wants?nil:t.why?TIOText(TIOHermesProblemKey(t.why)):note]];
    }
    return groups;
}
@end
static UIViewController *TaskPage(TIOHermesTask *task) {
    TIOHermesTaskPage *page=[[TIOHermesTaskPage alloc]initWithStyle:UITableViewStyleInsetGrouped];page.task=task;return page;
}

NSArray<TIOKitRunningItem *> *TIOHermesStrips(TIOHermesClient *client,UIViewController *page,dispatch_block_t waiting) {
    NSMutableArray *strips=[NSMutableArray new];__weak UIViewController *weak=page;
    for(TIOHermesTask *t in Background(client)){
        NSString *detail=[NSString stringWithFormat:@"%@ · %@",TaskState(t),TaskTitle(t,40)];
        TIOKitRunningItem *strip=[TIOKitRunningItem itemWithSymbol:@"paperplane" title:TIOText(@"hub.row.hermes") detail:detail end:t.phase==TIOHermesAway?^{AskToStop(weak,t);}:nil];
        strip.open=^{[weak.navigationController pushViewController:TaskPage(t) animated:YES];};
        strip.identifier=[NSString stringWithFormat:@"hub-running-hermes-%lu",(unsigned long)strips.count];[strips addObject:strip];
    }
    NSUInteger count=Waiting(client).count;
    if(count){
        NSString *format=TIOText(@"hermes.waiting.count");
        TIOKitRunningItem *strip=[TIOKitRunningItem itemWithSymbol:@"clock" title:TIOText(@"hub.row.hermes") detail:count==1?TIOText(@"hermes.waiting.one"):[NSString stringWithFormat:format,(unsigned long)count] end:nil];
        strip.open=waiting;strip.identifier=@"hub-running-hermes-waiting";[strips addObject:strip];
    }
    return strips;
}

// Settings › Hermes.
@interface TIOHermesPage : TIOHermesTable
@property(nonatomic) TIOHermesHost *host;
@end
@implementation TIOHermesPage
- (void)viewDidLoad {[super viewDidLoad];self.title=TIOText(@"hub.row.hermes");TIOAttachInfo(self,self.title,TIOText(@"hub.hermes.info"));}
- (void)viewWillAppear:(BOOL)animated {[super viewWillAppear:animated];[self.host.client tryWaiting];}
- (TIOHermesRow *)rowOf:(TIOHermesTask *)t ident:(NSString *)ident detail:(NSString *)detail {
    __weak typeof(self) weak=self;
    return [TIOHermesRow row:ident fill:^(UITableViewCell *cell){TIOKitValueRow(cell,TaskTitle(t,100),nil);TIOKitRowSetDetail(cell,detail);}
        tap:^{[weak.navigationController pushViewController:TaskPage(t) animated:YES];}];
}
- (NSArray<TIOHermesGroup *> *)groups {
    TIOHermesHost *host=self.host;NSURL *base=host.address();BOOL ready=base&&TIOHermesKeyValid(host.key(base));__weak typeof(self) weak=self;
    NSArray *use=@[
        [TIOHermesRow row:@"hermes-connection" fill:^(UITableViewCell *cell){TIOKitValueRow(cell,TIOText(@"hub.form.connection"),ready?base.host:TIOText(@"hub.status.api.unset"));}
            tap:^{[weak.navigationController pushViewController:ConnectionForm(host) animated:YES];}],
        [TIOHermesRow row:@"hermes-answer" fill:^(UITableViewCell *cell){
            if(ready)TIOKitSwitchRow(cell,TIOText(@"hub.hermes.answer"),host.chosen(),^(BOOL on){host.choose(on);});
            else TIOKitUnavailableRow(cell,TIOText(@"hub.hermes.answer"),TIOText(@"hub.hermes.answer.unset"));
        } tap:nil],
        [TIOHermesRow row:@"hermes-new" fill:^(UITableViewCell *cell){TIOKitActionRow(cell,TIOText(@"hub.hermes.new"));}
            tap:^{[host.client newConversation];TIONotice(weak,TIOText(@"hub.hermes.new"),TIOText(@"hub.hermes.new.message"));}]];
    NSMutableArray *groups=[NSMutableArray new],*running=[NSMutableArray new],*kept=[NSMutableArray new],*last=[NSMutableArray new];
    for(TIOHermesTask *t in Background(host.client))[running addObject:[self rowOf:t ident:[NSString stringWithFormat:@"hermes-task-%lu",(unsigned long)running.count] detail:TaskState(t)]];
    for(TIOHermesTask *t in host.client.answers)[last addObject:[self rowOf:t ident:[NSString stringWithFormat:@"hermes-answer-%lu",(unsigned long)last.count]
        detail:t.answer.full.length?TIOHermesExcerpt(t.answer.result,100):TIOText(TIOHermesProblemKey(t.problem))]];
    if(running.count)[groups addObject:[TIOHermesGroup group:TIOText(@"hermes.group.running") rows:running footer:nil]];
    for(TIOHermesTask *t in Waiting(host.client))[kept addObject:[self rowOf:t ident:[NSString stringWithFormat:@"hermes-waiting-%lu",(unsigned long)kept.count] detail:[NSString stringWithFormat:@"%@ · %@",AskedAt(t),TIOText(TIOHermesProblemKey(t.why))]]];
    if(kept.count)[groups addObject:[TIOHermesGroup group:TIOText(@"hermes.waiting") rows:kept footer:TIOText(@"hermes.waiting.footer")]];
    [groups addObject:[TIOHermesGroup group:nil rows:use footer:TIOText(@"hub.hermes.footer")]];
    if(last.count)[groups addObject:[TIOHermesGroup group:TIOText(@"hermes.group.answers") rows:last footer:nil]];
    return groups;
}
@end

UIViewController *TIOHermesController(TIOHermesHost *host) {
    TIOHermesPage *page=[[TIOHermesPage alloc]initWithStyle:UITableViewStyleInsetGrouped];page.host=host;return page;
}
