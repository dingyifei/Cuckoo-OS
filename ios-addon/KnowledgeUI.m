#import "KnowledgeUI.h"
#import "TIOLanguage.h"
#import "KnowledgeClient.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#import "TIOKit.h"
@interface TIOKnowledgePanel:UITableViewController
@property(nonatomic) TIOKnowledgeClient *client;
@property(nonatomic) NSDictionary *sources,*job;
@property(nonatomic) NSString *status;
@end
/* The state, and under it the answer or the error when there is one: no empty line without. */
static NSString *StatusAndText(id status,id text){
    BOOL words=[text isKindOfClass:NSString.class]&&[text length];return words?[NSString stringWithFormat:@"%@\n%@",status,text]:[NSString stringWithFormat:@"%@",status];
}
@implementation TIOKnowledgePanel
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"hub.row.knowledge");TIOStyleResearchTable(self);self.job=TIOKnowledgeSnapshot();self.status=TIOText(@"projectmanager · 只读查询");[self refreshSources];
    // The (i) is named after the page, and its one topic has a heading (TIOHelpView), as the other pages' help does.
    TIOAttachInfo(self,TIOText(@"hub.row.knowledge"),[NSString stringWithFormat:@"%@\n%@",TIOText(@"连接你的知识"),TIOText(@"从眼镜提问，让 Agent 查证来源。")]);}
- (void)dealloc{[self.client cancel];}
- (void)viewDidDisappear:(BOOL)animated{[super viewDidDisappear:animated];if(!self.navigationController||!self.view.window)[self.client cancel];}
- (void)alert:(NSString *)text{TIONotice(self,TIOText(@"common.ui.knowledge.notice.title"),text);}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return 4;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==0?4:s==1?[self.sources[@"sources"] count]:s==2?2:MAX(1,[self.job[@"results"] count]);}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return @[TIOText(@"连接与权限"),TIOText(@"数据来源"),TIOText(@"查询与结果"),TIOText(@"本次引用来源")][s];}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{if(s==0)return TIOText(@"knowledge.footer.token");if(s==1)return TIOText(@"只查询 Mac 已归档数据，不刷新微信、不读实时数据库。命中片段经 Codex 处理，答案会交给当前自有模型。");if(s==2)return TIOText(@"长查询保留在 Mac；刷新结果可继续查看。本版未接 APNs，退出后不保证主动通知。");return nil;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip{
    UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];TIOStyleResearchCell(c);c.textLabel.numberOfLines=0;c.detailTextLabel.numberOfLines=0;c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    // The agent is a value row that opens the choice list; an agent stored by an earlier build without an executor says so.
    if(ip.section==0&&ip.row==1){NSString *agent=TIOSelectedAgent(),*format=TIOText(@"knowledge.agent.value.notConnected");TIOKitValueRow(c,TIOText(@"knowledge.agent.title"),TIOKnowledgeAgentConnected(agent)?agent:[NSString stringWithFormat:format,agent]);c.accessibilityIdentifier=@"knowledge-agent";return c;}
    if(ip.section==0){c.textLabel.text=@[TIOText(@"知识库工具"),@"",TIOText(@"连接配置"),TIOText(@"刷新连接状态")][ip.row];if(ip.row==0){UISwitch *s=[UISwitch new];s.on=TIOKnowledgeEnabled();[s addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];c.accessoryView=s;c.detailTextLabel.text=TIOText(@"允许语音调用只读知识库");}if(ip.row==2)c.detailTextLabel.text=TIOKnowledgeEndpoint().length?TIOKnowledgeEndpoint():TIOText(@"设置 HTTPS 地址与专用令牌");if(ip.row==3)c.detailTextLabel.text=self.status;}
    else if(ip.section==1){NSDictionary *s=self.sources[@"sources"][ip.row];c.textLabel.text=s[@"name"];c.detailTextLabel.text=[NSString stringWithFormat:TIOText(@"%@ · %@ 条\n更新时间：%@\n%@%@"),[s[@"available"] boolValue]?TIOText(@"可读取"):TIOText(@"不可用"),s[@"count"]?:@0,s[@"updatedAt"]?:TIOText(@"未知"),s[@"scope"]?:@"",[s[@"partial"] boolValue]?TIOText(@"\n存在范围限制或跳过文件"):@""];c.accessoryType=UITableViewCellAccessoryNone;}
    else if(ip.section==2){c.textLabel.text=ip.row==0?TIOText(@"发起查询"):TIOText(@"刷新最近结果");c.detailTextLabel.text=ip.row==0?TIOText(@"例如：微信中某项目最近有什么进展？"):StatusAndText(self.job[@"status"]?:TIOText(@"尚无查询"),self.job[@"answer"]?:self.job[@"error"]);}
    else {NSArray *r=self.job[@"results"];if(!r.count){c.textLabel.text=TIOText(@"暂无引用");c.detailTextLabel.text=TIOText(@"完成查询后显示实际来源。");}else{NSDictionary *e=r[ip.row];c.textLabel.text=e[@"title"];c.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@\n%@",e[@"sourceLabel"]?:@"",e[@"messageAt"]==NSNull.null?e[@"updatedAt"]:e[@"messageAt"]?:e[@"updatedAt"],e[@"excerpt"]?:@""];}c.accessoryType=UITableViewCellAccessoryNone;}return c;
}
- (void)toggle:(UISwitch *)s{TIOSetKnowledgeEnabled(s.on);if(s.on&&!TIOKnowledgeEnabled()){s.on=NO;[self alert:TIOText(@"请先配置连接，并选择 Codex。")];}}
- (void)refreshSources{[self.client cancel];self.client=[TIOKnowledgeClient new];self.status=TIOText(@"连接中…");__weak typeof(self) weak=self;[self.client sources:^(NSDictionary *j,NSString *e){weak.sources=j;weak.status=e?:TIOText(@"Mac 服务已连接 · Codex 按查询启动");[weak.tableView reloadData];}];}
- (void)configure{UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOText(@"知识库连接") message:TIOText(@"私有 HTTPS 网关。令牌不回显，留空保留。") preferredStyle:UIAlertControllerStyleAlert];[a addTextFieldWithConfigurationHandler:^(UITextField *f){f.text=TIOKnowledgeEndpoint();f.placeholder=@"https://…/api/turbo-knowledge";f.autocapitalizationType=UITextAutocapitalizationTypeNone;}];[a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=TIOText(@"专用连接令牌");f.secureTextEntry=YES;}];[a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];[a addAction:[UIAlertAction actionWithTitle:TIOText(/*i18n:ui*/@"保存") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){BOOL ok=TIOConfigureKnowledge(a.textFields[0].text,a.textFields[1].text);a.textFields[1].text=@"";if(ok)[self refreshSources];else [self alert:TIOText(@"地址或令牌无效，未保存。")]; }]];[self presentViewController:a animated:YES completion:nil];}
- (void)chooseAgent{
    // Only an agent with an executor can be picked (TIOSelectKnowledgeAgent), so a pick never turns the tool off.
    __weak typeof(self) weak=self;
    UIViewController *page=[[TIOKitChoiceController alloc]initWithTitle:TIOText(@"knowledge.agent.title") model:TIOKnowledgeAgentChoices(TIOSelectedAgent()) footer:nil chose:^(NSInteger index){
        NSArray<NSString *> *agents=TIOKnowledgeAgents();if(index>=0&&index<(NSInteger)agents.count&&TIOSelectKnowledgeAgent(agents[index]))[weak.tableView reloadData];
    }];
    [self.navigationController pushViewController:page animated:YES];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip{[t deselectRowAtIndexPath:ip animated:YES];if(ip.section==0){if(ip.row==1)[self chooseAgent];if(ip.row==2)[self configure];if(ip.row==3)[self refreshSources];return;}if(ip.section!=2)return;
    if(ip.row==1){[self.client cancel];self.client=[TIOKnowledgeClient new];__weak typeof(self) weak=self;[self.client refreshLast:^(NSDictionary *j,NSString *e){if(j)weak.job=j;if(e)[weak alert:e];[weak.tableView reloadData];}];return;}
    UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOText(@"让 Codex 查知识库") message:TIOText(@"仅检索已归档资料，不执行写入。") preferredStyle:UIAlertControllerStyleAlert];[a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=TIOText(@"输入想查询的问题");}];[a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];[a addAction:[UIAlertAction actionWithTitle:TIOText(@"查询") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){NSString *q=a.textFields[0].text?:@"";if(q.length<2||q.length>200){[self alert:TIOText(@"请输入2至200字。")];return;}[self.client cancel];self.client=[TIOKnowledgeClient new];self.job=@{@"status":TIOText(@"查询中…")};[self.tableView reloadData];__weak typeof(self) weak=self;[self.client query:@{@"query":q,@"source":@"all"} completion:^(NSDictionary *j,NSString *e){if(j)weak.job=j;if(e)[weak alert:e];[weak.tableView reloadData];}];}]];[self presentViewController:a animated:YES completion:nil];
}
@end
void TIOOpenKnowledge(UIViewController *host){[host.navigationController pushViewController:[[TIOKnowledgePanel alloc]initWithStyle:UITableViewStyleInsetGrouped] animated:YES];}
