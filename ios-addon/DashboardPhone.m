#import "DashboardCard.h"
#import "TIOLanguage.h"
#import "A2UIProbe.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#include "card.h"
#ifndef TDC_HOST_TEST
#import <UIKit/UIKit.h>
#import "ResearchUI.h"
#import "TIOConfirm.h"
#endif
#import <objc/message.h>
// Main-thread, explicit user action only. Snapshots stay in RAM. No file backups.
// Query -> single install -> query -> stable move-to-front -> query/verify.
static NSString *Device,*Op,*Note=/*i18n:id*/@"TDC1 测试卡 · 演示数据，未读取真实账户或 Mac";
static NSDictionary *Before,*SortBefore;
static NSString *Custom;   // card text from the Glasses test bench; nil sends the built-in demo values
static uint32_t Sequence;static NSUInteger Generation;
static BOOL Alternate,Installing;
static void Changed(NSString *s){Note=s;[NSNotificationCenter.defaultCenter postNotificationName:@"TDCDashboardChanged" object:nil];
#ifndef TDC_HOST_TEST
 // Metadata only, useful for USB inspection. Never save card snapshots.
 NSString *dir=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/DashboardCard"];
 [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
 NSData *d=[NSJSONSerialization dataWithJSONObject:@{@"status":s,@"sequence":@(Sequence),@"stage":Op?:@"idle",@"lensVerified":@NO} options:0 error:nil];[d writeToFile:[dir stringByAppendingPathComponent:@"status.json"] options:NSDataWritingAtomic error:nil];
#endif
}
static void Stop(NSString *s){Sequence=0;Generation++;Op=nil;Before=nil;SortBefore=nil;Installing=NO;Changed(s);}
static BOOL OTABusy(void){id stage=TIOOTAFlashStatus()[@"stage"];return [stage isKindOfClass:NSNumber.class]&&[stage doubleValue]!=0;}
static BOOL Send(NSDictionary *j,NSString *op){
 if(OTABusy()){Stop(TIOText(@"bench.blocked"));return NO;}   // nothing goes to the glasses while a firmware stage is running
 id plugin=TIOProtocolPlugin(TIOFeature_cards);if(Sequence||!j||!plugin||![Device isEqual:TIOProtocolDevice()]||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive){Stop(TIOText(@"未发送：请保持连接并停留前台，等待上一条回执"));return NO;}
 uint32_t seq=0x40000000+arc4random_uniform(0x3fffffff);NSData *packet=TDCRequest(seq,j);
 Class type=NSClassFromString(@"FlutterStandardTypedData"),callClass=NSClassFromString(@"FlutterMethodCall");SEL typed=NSSelectorFromString(@"typedDataWithBytes:"),make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
 if(!packet||![type respondsToSelector:typed]||![callClass respondsToSelector:make]||![plugin respondsToSelector:handle]){Stop(TIOText(@"宿主接口不可用；没有发送"));return NO;}
 NSMutableDictionary *args=[TIOProtocolRoute(15) mutableCopy];args[@"payload"]=((id(*)(id,SEL,id))objc_msgSend)(type,typed,packet);
 id call=((id(*)(id,SEL,id,id))objc_msgSend)(callClass,make,@"rayneonet_sendMessage",args);Sequence=seq;Op=op;NSUInteger gen=++Generation;
 Changed([NSString stringWithFormat:TIOText(@"正在%@ · %lu字节"),TIOText(op),(unsigned long)packet.length]);
 @try{((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[^(id value){/* transport callback is not a device ACK */} copy]);}@catch(NSException *e){Stop(TIOText(@"发送异常，结果未知；请先读取状态，不自动重发"));return NO;}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(Sequence==seq&&Generation==gen)Stop(TIOText(@"20秒未回执，结果未知；没有自动重发。请读取状态核对。"));});return YES;
}
static void Query(NSString *step){Send(@{@"cmd":@"dashboard_config",@"payload":@{@"version":@1,@"value":@0}},step);}
static NSData *Bytes(id x){if([x isKindOfClass:NSData.class])return x;@try{id d=[x valueForKey:@"data"];return [d isKindOfClass:NSData.class]?d:nil;}@catch(NSException *e){return nil;}}
static BOOL SameOthers(NSDictionary *a,NSDictionary *b){
 NSDictionary *sorted=TDCMoveFirst(b);if(!sorted)return NO;NSString *json=sorted[@"payload"][@"data"];NSDictionary *x=[NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];return TDCOrderVerified(a,x);
}
void TDCObserveEvent(NSDictionary *e){
 if(!Sequence)return;if(![Device isEqual:TIOProtocolDevice()]){Stop(TIOText(@"连接设备变化，已停止本轮操作"));return;}
 if(![e[@"eventType"] isEqual:@"messageReceived"])return;NSDictionary *m=e[@"message"];
 if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@15]||![m[@"deviceId"] isEqual:Device])return;
 NSDictionary *p=TIOA2UIDecode(Bytes(m[@"payload"]));if(![p[@"type"] isEqual:@19]||[p[@"sequence"] unsignedIntValue]!=Sequence||![p[@"mode"] isEqual:@2])return;
 NSDictionary *j=p[@"json"];NSString *op=Op;
 if([op hasPrefix:/*i18n:id*/@"读取"]){
  if(![j[@"cmd"] isEqual:@"dashboard_config"])return;
  id body=[j[@"payload"] isKindOfClass:NSDictionary.class]?j[@"payload"][@"data"]:nil;if([body isKindOfClass:NSString.class])body=[NSJSONSerialization JSONObjectWithData:[body dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
  if(!TDCValidSnapshot(body)){Stop(TIOText(@"配置格式无法确认，未修改顺序"));return;}Sequence=0;
  if([op isEqual:/*i18n:id*/@"读取原顺序"]){Before=body;Send(TDCInstall(Custom?:TDCDemoText(Alternate)),/*i18n:id*/@"安装测试卡");return;}
  if([op isEqual:/*i18n:id*/@"读取安装结果"]){
   if(!SameOthers(Before,body)){Stop(TIOText(@"其他卡片或排序发生变化，已停止置顶；请重新核对"));return;}
   SortBefore=body;NSDictionary *sort=TDCMoveFirst(body);if(!sort){Stop(TIOText(@"配置尚无测试卡，停止置顶"));return;}Send(sort,/*i18n:id*/@"置顶测试卡");return;
  }
  if([op isEqual:/*i18n:id*/@"读取最终顺序"]){BOOL ok=TDCOrderVerified(SortBefore,body)&&SameOthers(Before,body);Stop(ok?TIOText(@"配置确认：测试卡第1，其他卡片保留原顺序。请看镜片图标、数值和进度条。"):TIOText(@"配置回读不符，停止操作；没有删除或重试"));return;}
  NSArray *rows=body[@"widgets_v2"];NSUInteger at=[rows indexOfObjectPassingTest:^BOOL(id r,NSUInteger n,BOOL *stop){return [r[@"id"] isEqual:TDCIdentifier()];}];
  Stop(at==NSNotFound?TIOText(@"配置已读取：尚无测试卡"):[NSString stringWithFormat:TIOText(@"配置已读取：测试卡排第%lu，共%lu张内容卡"),(unsigned long)at+1,(unsigned long)rows.count]);return;
 }
 BOOL ok=NO;
 if([op isEqual:/*i18n:id*/@"置顶测试卡"]){
  if(![j[@"cmd"] isEqual:@"dashboard_update"])return;id payload=j[@"payload"];ok=[payload isKindOfClass:NSDictionary.class]&&[payload[@"value"] isEqual:@0];
 }else{if(![j[@"code"] isKindOfClass:NSNumber.class])return;ok=[j[@"code"] isEqual:@0];}
 Sequence=0;if(!ok){Stop(TIOText(@"眼镜拒绝本步，已停止；不自动重试、不修改其他卡片"));return;}
 if([op isEqual:/*i18n:id*/@"安装测试卡"])Query(/*i18n:id*/@"读取安装结果");else if([op isEqual:/*i18n:id*/@"置顶测试卡"])Query(/*i18n:id*/@"读取最终顺序");else Query(/*i18n:id*/@"读取当前状态");
}

// Glasses test bench entry points (ds3 p2): the same query, install, move-first, verify sequence as the panel below, with the card text the bench built.
BOOL TDCBenchInstall(NSString *text){
 DCValues values;NSData *data=[text isKindOfClass:NSString.class]?[text dataUsingEncoding:NSUTF8StringEncoding]:nil;
 if(!data||!dc_parse(data.bytes,data.length,&values)){Changed(TIOText(@"bench.card.invalid"));return NO;}
 if(Sequence){Changed(TIOText(@"正在等待眼镜回执，请稍候"));return NO;}
 if(OTABusy()){Stop(TIOText(@"bench.blocked"));return NO;}
 Device=TIOProtocolDevice();if(!Device.length){Stop(TIOText(@"请先返回官方首页确认眼镜连接"));return NO;}
 Custom=[text copy];Installing=YES;Query(/*i18n:id*/@"读取原顺序");return Sequence!=0;
}
BOOL TDCBenchRemove(void){
 if(Sequence){Changed(TIOText(@"正在等待眼镜回执，请稍候"));return NO;}
 Device=TIOProtocolDevice();if(!Device.length){Stop(TIOText(@"请先返回官方首页确认眼镜连接"));return NO;}
 return Send(TIOA2UIUninstall(TDCIdentifier()),/*i18n:id*/@"移除测试卡");
}
BOOL TDCBenchBusy(void){return Sequence!=0;}
NSString *TDCBenchNote(void){return TIOText(Note);}   // the note is a Chinese source string or an already localized sentence
#ifndef TDC_HOST_TEST
@interface TDCDashboardPanel:UITableViewController @end
@implementation TDCDashboardPanel
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"hub.row.dashboardCard");TIOAttachInfo(self,TIOText(@"hub.row.dashboardCard"),TIOText(@"hub.info.topic.editor.dashboard"));TIOStyleResearchTable(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=88;[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:@"TDCDashboardChanged" object:nil];}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
- (void)refresh{[self.tableView reloadData];}
- (NSInteger)tableView:(UITableView *)v numberOfRowsInSection:(NSInteger)s{return 6;}
- (UITableViewCell *)tableView:(UITableView *)v cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.textLabel.numberOfLines=0;c.detailTextLabel.numberOfLines=0;
 c.textLabel.text=@[TIOText(@"tmg8.card.title"),TIOText(/*i18n:ui*/@"读取当前卡片顺序"),TIOText(@"发送测试卡并排第一"),TIOText(@"切换演示数值，验证进度条"),TIOText(@"移除本测试卡"),TIOText(Note)][p.row];
 if(p.row==0)c.detailTextLabel.text=TIOText(@"tmg8.card.detail");
 if(p.row==3)c.detailTextLabel.text=TIOText(@"25% / 50% / 75%，RAM 64/128GB；再次点发送恢复原值。");
 TIOStyleResearchCell(c);c.selectionStyle=p.row==0||p.row==5?UITableViewCellSelectionStyleNone:UITableViewCellSelectionStyleDefault;return c;
}
- (void)tableView:(UITableView *)v didSelectRowAtIndexPath:(NSIndexPath *)p{[v deselectRowAtIndexPath:p animated:YES];if(p.row==0||p.row==5)return;if(Sequence){Changed(TIOText(@"正在等待眼镜回执，请稍候"));return;}
 Device=TIOProtocolDevice();if(!Device.length){Stop(TIOText(@"请先返回官方首页确认眼镜连接"));return;}if(p.row==1){Query(/*i18n:id*/@"读取当前状态");return;}
 if(p.row==4){TIOConfirm(self,TIOText(@"common.editor.dashboardRemoveTitle"),TIOText(@"common.editor.dashboardRemoveDetail"),TIOText(@"common.editor.remove"),YES,^{Send(TIOA2UIUninstall(TDCIdentifier()),/*i18n:id*/@"移除测试卡");});return;}
 TIOConfirm(self,TIOText(@"common.editor.dashboardInstallTitle"),TIOText(@"common.editor.dashboardPrompt"),TIOText(@"common.editor.dashboardInstallAction"),NO,^{Custom=nil;Alternate=p.row==3;Installing=YES;Query(/*i18n:id*/@"读取原顺序");});
}
@end
UIViewController *TDCDashboardController(void){return [[TDCDashboardPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];}
#endif
