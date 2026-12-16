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
- (void)viewDidLoad {[super viewDidLoad];TIODesignStyleTable(self);}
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

// Settings › Hermes.
@interface TIOHermesPage : TIOHermesTable
@property(nonatomic) TIOHermesHost *host;
@end
@implementation TIOHermesPage
- (void)viewDidLoad {[super viewDidLoad];self.title=TIOText(@"hub.row.hermes");}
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
    return @[[TIOHermesGroup group:nil rows:use footer:TIOText(@"hub.hermes.footer")]];
}
@end

UIViewController *TIOHermesController(TIOHermesHost *host) {
    TIOHermesPage *page=[[TIOHermesPage alloc]initWithStyle:UITableViewStyleInsetGrouped];page.host=host;return page;
}
