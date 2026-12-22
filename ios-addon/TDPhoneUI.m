#import "TDPhoneUI.h"
#import "TIOConfirm.h"
#import "TIOLanguage.h"
#import "LanguageFlag.h"
#import "TIODesign.h"
#import "GlassesVersion.h"
#import "FeatureList.h"
#import "FirmwareNames.h"
#import "TDPhoneBridge.h"
#import "ProtocolContext.h"
#import "GlassesLockUI.h"
#import "ExperimentalOTAFlash.h"
#include "knob_calibration.h"
#include "backup_word.h"
/* The wheel step setting moved to Glasses › Menu and wheel (MenuLayoutUI.m); this page keeps the measurements. */
@interface TDPanel:UITableViewController
@property(nonatomic,strong) TDPhoneRun *run;
@property(nonatomic,strong) TDRuntimeSession *runtime;
@property(nonatomic) BOOL preview;
@property(nonatomic) BOOL statusOnly;
@property(nonatomic,copy) NSString *refused; /* why the last tap sent no question, until one goes out */
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) UILabel *intro;
@property(nonatomic) TIOGlassesSystem infoSystem; /* the Strix OS the page's (i) was written for */
@property(nonatomic,copy) NSArray<NSNumber *> *backupRows; /* the TDBackupRow values on screen, as last counted */
@property(nonatomic,copy) NSArray<NSArray<NSString *> *> *motionRows; /* the head-motion check's rows, as last counted */
/* C41 P5, the repeat of a backup check that ran out of time (td_backup_repeat_answer): a question of this visit is out (waiting), the
 * answer the run rests on, and whether it is still checking or gave up. */
@property(nonatomic) BOOL waiting,checking,gaveUp;
@property(nonatomic,strong) NSDictionary *repeatAnswer;
@end
enum {TDSectionStatus,TDSectionBackup,TDSectionCalibration,TDSectionCapture,TDSectionResources,TDSectionIntegrity,TDSectionMotion,TDSectionCount};
enum {TDBackupRowVerdict,TDBackupRowManifest,TDBackupRowMembers,TDBackupRowSize,TDBackupRowAdopt,TDBackupRowSpace,TDBackupRowCount};
static NSArray *Rows(void){return @[
 @[@"lv_configured_bytes",TIOText(@"LVGL 配置容量"),@"B"],@[@"lv_used_bytes",TIOText(@"LVGL 当前用量"),@"B"],@[@"lv_peak_bytes",TIOText(@"LVGL 历史峰值"),@"B"],
 @[@"lv_free_bytes",TIOText(@"LVGL 空闲量"),@"B"],@[@"lv_largest_free_bytes",TIOText(@"LVGL 最大空闲块"),@"B"],
 @[@"system_arena_bytes",TIOText(@"系统堆统计容量"),@"B"],@[@"system_used_bytes",TIOText(@"系统堆用量"),@"B"],@[@"system_peak_bytes",TIOText(@"系统堆峰值"),@"B"],@[@"system_free_bytes",TIOText(@"系统堆空闲量"),@"B"],@[@"system_largest_free_bytes",TIOText(@"系统最大空闲块"),@"B"],
 @[@"instrumented_owned_bytes",TIOText(@"已接入统计的扩展分配"),@"B"],@[@"instrumented_owned_peak_bytes",TIOText(@"已接入统计的分配峰值"),@"B"],
 @[@"allocation_failures",TIOText(@"分配失败"),TIOText(@"次")],@[@"rx_packets",TIOText(@"接收包数"),TIOText(@"包")],@[@"rx_bytes",TIOText(@"接收数据量"),@"B"],@[@"rx_max_ms",TIOText(@"接收处理最大耗时"),@"ms"],
 @[@"render_submissions",TIOText(@"渲染提交数（非 FPS）"),TIOText(@"次")],@[@"render_max_ms",TIOText(@"提交最大耗时"),@"ms"],@[@"errors",TIOText(@"扩展错误计数"),TIOText(@"次")]];}
static NSString *RuntimeFormat(NSString *key,...){va_list args;va_start(args,key);NSString *value=[[NSString alloc]initWithFormat:TIOText(key) arguments:args];va_end(args);return value;}
static NSString *RuntimeState(NSString *state);
@implementation TDPanel{TDBackupRepeat _repeat;}
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"hub.row.diagnosticsRuntime");
 [self shareButton];
 self.infoSystem=self.system;[self attachInfo];
 UILabel *intro=[[UILabel alloc]initWithFrame:CGRectMake(20,0,320,130)];intro.numberOfLines=0;intro.font=TIODesignFont(TIODesignTextStyleFootnote);intro.adjustsFontForContentSizeCategory=YES;intro.textColor=TIODesignColor(TIODesignColorLabelSecondary);
 self.intro=intro;[self updateIntro];
 self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=90;
 UIView *header=[[UIView alloc]initWithFrame:CGRectMake(0,0,360,130)];intro.autoresizingMask=UIViewAutoresizingFlexibleWidth;[header addSubview:intro];self.tableView.tableHeaderView=header;
}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];UIView *header=self.tableView.tableHeaderView;CGFloat width=CGRectGetWidth(self.tableView.bounds);CGSize size=[self.intro sizeThatFits:CGSizeMake(MAX(1,width-40),CGFLOAT_MAX)];self.intro.frame=CGRectMake(20,12,width-40,ceil(size.height));CGFloat height=ceil(size.height)+24;if(fabs(CGRectGetHeight(header.frame)-height)>.5||CGRectGetWidth(header.frame)!=width){header.frame=CGRectMake(0,0,width,height);self.tableView.tableHeaderView=header;}}
/* Back, Share, (i) and Close leave the title little room: at the largest text sizes it lost its end. It shrinks a little instead. */
- (void)fitTitle{
 UINavigationController *n=self.navigationController;if(!n||n.viewControllers.firstObject==self||self.navigationItem.titleView)return;
 NSDictionary *look=n.navigationBar.standardAppearance.titleTextAttributes;UILabel *title=[UILabel new];title.text=self.title;UIFont *font=look[NSFontAttributeName]?:title.font;title.font=[font fontWithSize:MIN(font.pointSize,UIFont.labelFontSize)];   /* a bar's title does not grow with the text size */
 title.textColor=look[NSForegroundColorAttributeName]?:TIODesignColor(TIODesignColorLabel);
 title.adjustsFontSizeToFitWidth=YES;title.minimumScaleFactor=.8;title.accessibilityTraits=UIAccessibilityTraitHeader;self.navigationItem.titleView=title;
}
- (void)shareButton{self.navigationItem.rightBarButtonItem=self.statusOnly?nil:[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(share)];}
/* Where Cuckoo OS asks first, the line on top says that nothing is asked before the tap, and after a question without an answer, or a
 * tap that sent none, what to do. */
- (void)updateIntro{
 NSString *problem=self.refused;if(!problem&&(self.statusOnly||TIOHostAsksFirst()))problem=TDStatusEndingText(self.runtime.ending);
 NSString *text=problem?:TIOText(self.statusOnly?@"runtime.recorder.intro":@"tmg4.runtime.intro");
 if([text isEqual:self.intro.text])return;self.intro.text=text;[self.view setNeedsLayout];
}
/* The sections on screen, as TDSection values. */
- (NSInteger)part:(NSInteger)section{static const NSInteger parts[]={TDSectionStatus,TDSectionBackup,TDSectionResources};return self.statusOnly?parts[section]:section;}
/* "Sync language now" (row 7) belongs to the glasses' language. Without it the Bluetooth line (8) follows the wheel step. */
- (BOOL)languageRow{return !self.statusOnly&&(self.preview||TIOFeatureOn(TIOFeature_glassesLanguage));}
/* The Bluetooth line (8) and the wear-chip line (9) are each there only when the glasses report one. */
- (NSIndexPath *)place:(NSIndexPath *)p{
 NSInteger part=[self part:p.section],row=p.row;if(part==TDSectionStatus){if(!self.languageRow&&row>=7)row++;if(!self.ownBluetoothFile&&row>=8)row++;}
 return [NSIndexPath indexPathForRow:row inSection:part];
}
/* C41: the head-motion check (GlassesLock.h) is the last part, where the lock is on. It is asked for with the status question and at no
 * other time; the page's redraw only shows what is known. */
- (BOOL)motionPart{return !self.statusOnly&&!self.preview&&TIOFeatureOn(TIOFeature_lock);}
- (void)readMotion{if(self.motionPart)TIOGlassesLockReadCheck();}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self fitTitle];[self endRepeat];if(!self.statusOnly&&!TIOHostAsksFirst()){self.waiting=[self.runtime query]||self.runtime.pending;[self readMotion];}__weak typeof(self) weak=self;self.timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){(void)t;[weak stepRepeat];[weak refresh];}];}
/* C41 P5: when the glasses ran out of time, the page asks again by itself, one tick (1 s) after each answer, TD_BACKUP_TRIES
 * questions in all. Only the 1 s timer calls this, and only through query (never the tapped ask). A run starts from an answer to
 * this visit's own question: the one asked on opening, or on a host that asks first (1.0.37) the owner's tapped one; that host's
 * first question still goes out only on a tap. Not where runtime tools are off (nothing goes out by itself there), and query's gate
 * (TIOGlassesOpen) stops it for glasses that aren't known. The run belongs to this visit: opening, a tap and closing end it
 * (endRepeat), and the timer stops with the page. */
- (void)endRepeat{_repeat=(TDBackupRepeat){0};self.waiting=self.checking=self.gaveUp=NO;self.repeatAnswer=nil;}
- (BOOL)repeats{return !self.preview&&TIOFeatureOn(TIOFeature_runtimeTools);}
- (void)stepRepeat{
 NSDictionary *b=self.runtime.status[@"backup"];
 if(_repeat.again){   /* the answer is still the current one: no link change, no other question since */
  BOOL link=TIOProtocolLinkState()!=TIOProtocolLinkDown&&b==self.repeatAnswer,updating=[TIOOTAFlashStatus()[@"stage"]unsignedIntegerValue]!=0;
  if(td_backup_repeat_go(&_repeat,self.repeats&&self.timer!=nil,link,updating)&&[self.runtime query])self.waiting=YES;else [self endRepeat];
  return;
 }
 if(!self.waiting||self.runtime.pending)return;
 self.waiting=NO;if(![b[@"reported"]boolValue]){[self endRepeat];return;}   /* no answer, an older one, or glasses without the word */
 TDBackupWord w={.flags=[b[@"flags"]unsignedIntValue],.members=[b[@"members"]unsignedCharValue],.present=[b[@"present"]unsignedCharValue],.missing=[b[@"missing"]unsignedCharValue],.failed=[b[@"failed"]unsignedCharValue]};
 enum TDBackupStep step=self.repeats?td_backup_repeat_answer(&_repeat,&w):TD_BKS_STOP;
 self.repeatAnswer=b;self.checking=step==TD_BKS_AGAIN;self.gaveUp=step==TD_BKS_GAVE_UP;
}
/* While the run checks, the backup part keeps the answer it rests on (a question out reads "asking"). */
- (NSDictionary *)backupShown{return self.checking?self.repeatAnswer:self.runtime.status[@"backup"];}
/* The run's own reason line, nil for the answer's own: "Checking, n of 7" while it runs; once it gave up, and while that answer is
 * on screen, the ran-out-of-time text (also in state 6, whose verdict says "not known"). Without the file list: no count. */
- (NSString *)repeatReason:(NSDictionary *)b{
 unsigned n=_repeat.done,members=_repeat.members;
 if(self.checking)return members?RuntimeFormat(/*i18n:id*/@"backup.reason.checking",n,members):RuntimeState(@"querying");
 if(self.gaveUp&&b==self.repeatAnswer)return members?RuntimeFormat(/*i18n:id*/@"backup.reason.time",n,members):TIOText(@"backup.reason.timeList");
 return nil;
}
/* The page may be older than the glasses: opened before RayNeo reached them, or with the other pair. It shows the ones it asked. */
- (void)ask{
 if(self.preview){(void)[self.runtime ask];return;}
 [self endRepeat];TDPhoneRun *run=nil;self.refused=TDAskedText(TDGlassesAsk());TDRuntimeSession *runtime=TDGlassesSession(&run);if(runtime){self.runtime=runtime;self.run=run;}self.waiting=!self.refused;[self readMotion];[self refresh];
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.timer invalidate];self.timer=nil;[self endRepeat];[self.run checkpoint];}
- (void)attachInfo{
 NSString *info=TIOText(TIOGlassesTextKey(@"backup.info",self.infoSystem));
 if(self.infoSystem!=TIOGlassesSystemOld)info=[NSString stringWithFormat:@"%@\n\n%@",info,TIOText(@"backup.info.compared")];   /* only the glasses check contents, when they write the backup, and only from 1.0.7.22 on */
 TIOAttachInfo(self,TIOText(@"hub.row.diagnosticsRuntime"),info);
}
/* The canned glasses of the preview run 1.0.6.11. */
- (TIOGlassesSystem)system{return self.preview?TIOGlassesSystemOld:TIOGlassesSystemNow();}
- (void)refresh{[self.run poll];[self.runtime poll];
 /* The short page becomes the whole one when its answer makes the glasses known, and the other way round. */
 BOOL only=!TIOFeatureOn(TIOFeature_runtimeTools)||!TIOGlassesOpen();if(!self.preview&&only!=self.statusOnly){self.statusOnly=only;[self shareButton];}
 TIOGlassesSystem system=self.system;if(system!=self.infoSystem){self.infoSystem=system;[self attachInfo];}[self updateIntro];[self.tableView reloadData];}
static NSString *Value(id value){return !value||value==NSNull.null?TIOText(@"未测"):[value description];}
static NSString *Bytes(id value){return !value||value==NSNull.null?TIOText(@"未测"):[NSByteCountFormatter stringFromByteCount:[value longLongValue] countStyle:NSByteCountFormatterCountStyleMemory];}
static NSString *RuntimeState(NSString *state){return TIOText([@"tmg4.runtime.state." stringByAppendingString:state?:@"idle"]);}
/* The recovery backup (caps bit 17). Every line follows the installer's own checks (backup_word.c); see the section footer. */
/* "older": an answer to an earlier question, or from before the link changed. Only its time is shown, nothing of what it said. */
static NSString *BackupReason(NSDictionary *b,TIOGlassesSystem system){
 if([b[@"older"]boolValue])return RuntimeFormat(/*i18n:id*/@"backup.reason.older",TDReadTime(b[@"read_at"]));
 if([b[@"asking"]boolValue])return RuntimeState(@"querying");
 if(!b.count)return TIOText(@"backup.reason.notAsked");
 switch([b[@"reason"]unsignedIntValue]){
  case TD_BKR_NONE:return TIOText(TIOGlassesTextKey(@"backup.reason.none",system));case TD_BKR_NOT_REPORTED:return TIOText(@"backup.reason.notReported");
  case TD_BKR_ADOPT:return system==TIOGlassesSystem10722?TIOText(@"backup.reason.unsure"):TIOText(@"backup.reason.adopt");case TD_BKR_NO_MANIFEST:return TIOText(@"backup.reason.noManifest");
  case TD_BKR_TOO_BIG:return TIOText(@"backup.reason.tooBig");case TD_BKR_UNREADABLE:return TIOText(@"backup.reason.unreadable");
  case TD_BKR_NOT_ARRAY:return TIOText(@"backup.reason.notArray");case TD_BKR_NO_INSTALLER:return TIOText(@"backup.reason.noInstaller");
  case TD_BKR_MEMBER_MISSING:return TIOText(@"backup.reason.memberMissing");case TD_BKR_MEMBER_FAILS:return TIOText(@"backup.reason.memberFails");
  case TD_BKR_VERIFIED:return TIOText(@"backup.reason.verified");
  /* Running or stalled: wait, for up to 8 minutes from the first such answer on this connection (TDBackupWaitSeconds); then, and for
   * "not complete" at any time, the one text that says to restart once. */
  case TD_BKR_RUNNING:case TD_BKR_STALLED:return TIOText([b[@"overdue"]boolValue]?@"backup.reason.notComplete":@"backup.reason.running");
  case TD_BKR_OLDER:return TIOText(@"backup.reason.previous");
  case TD_BKR_NOT_COMPLETE:return TIOText(@"backup.reason.notComplete");case TD_BKR_NOT_KNOWN:return TIOText(@"backup.reason.notKnown");
  case TD_BKR_REFUSED:return TIOText(@"backup.reason.refused");
  /* C41: the glasses' time ran out, with how far they got once the list was read. */
  case TD_BKR_TIME:return [b[@"members"]unsignedIntValue]?RuntimeFormat(/*i18n:id*/@"backup.reason.time",[b[@"present"]unsignedIntValue],[b[@"members"]unsignedIntValue]):TIOText(@"backup.reason.timeList");
  default:return TIOText(@"backup.reason.unsure");}
}
/* Green only where it means "a failed update can be undone": contents checked when the backup was written, or a whole list up to 1.0.6.11, where the copy is
 * the last confirmed update. Elsewhere a whole list may be an older version's. */
static UIColor *BackupColor(NSDictionary *b,TIOGlassesSystem system){
 if(!b[@"verdict"])return TIODesignColor(TIODesignColorLabel);
 switch([b[@"verdict"]unsignedIntValue]){
  case TD_BACKUP_COMPLETE:return [b[@"reason"]unsignedIntValue]==TD_BKR_VERIFIED||system==TIOGlassesSystemOld?TIODesignColor(TIODesignColorStatusOk):TIODesignColor(TIODesignColorLabel);
  case TD_BACKUP_RUNNING:return TIODesignColor(TIODesignColorLabel);
  case TD_BACKUP_CANNOT_TELL:case TD_BACKUP_OLDER:return TIODesignColor(TIODesignColorStatusWarn);
  default:return TIODesignColor(TIODesignColorStatusDanger);}
}
static NSString *BackupManifest(NSDictionary *b,uint32_t f){
 if(!(f&TD_BK_MANIFEST))return [b[@"manifest_known"]boolValue]?TIOText(@"backup.manifest.absent"):TIOText(@"backup.checkFailed");
 if(f&TD_BK_TOO_BIG)return TIOText(@"backup.manifest.tooBig");
 if(!(f&TD_BK_READ))return TIOText(@"backup.manifest.unreadable");
 if(!(f&TD_BK_ARRAY))return TIOText(@"backup.manifest.notArray");
 return (f&TD_BK_OTA_LISTED)?TIOText(@"backup.manifest.ok"):TIOText(@"backup.manifest.noInstaller");
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{(void)tableView;return self.statusOnly?3:self.motionPart?TDSectionCount:TDSectionMotion;}
/* One more row, last, only when the last status answer said that start ran on the embedded Bluetooth controller file (caps bit 18).
 * It stays when the answer gets old, then with its time.
 * Without the bit nothing is shown: older firmware cannot report it, so its absence says nothing. */
- (BOOL)ownBluetoothFile{return TDSpareBluetoothText(self.runtime.status)!=nil;}
/* What the wear-chip check found, only from glasses that have it. Nothing happens on a tap: the glasses don't repeat the check. */
- (BOOL)wearRow{return TDWearText(self.runtime.status[@"sample"])!=nil;}
/* Counting keeps the list, so a row can't change its meaning between its count and its cell when an answer ends in between. */
- (NSInteger)countBackupRows{
 NSMutableArray<NSNumber *> *rows=[NSMutableArray new];BOOL copy=TDBackupShowsCopy(self.backupShown,self.system);
 for(NSInteger row=0;row<TDBackupRowCount;row++)if(row!=TDBackupRowAdopt||copy)[rows addObject:@(row)];
 self.backupRows=rows;return rows.count;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{(void)tableView;section=[self part:section];return section==TDSectionStatus?(self.languageRow?8:7)+(self.ownBluetoothFile?1:0)+(self.wearRow?1:0):section==TDSectionBackup?[self countBackupRows]:section==TDSectionCalibration?5:section==TDSectionCapture?3:section==TDSectionResources?Rows().count:section==TDSectionMotion?(self.motionRows=TIOGlassesLockCheckRows()).count:3;}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section{(void)tableView;section=[self part:section];return @[TIOText(@"tmg4.runtime.status"),TIOText(@"backup.title"),TIOText(@"tmg4.knob.title"),TIOText(@"采集"),TIOText(@"资源与耗时"),TIOText(@"诊断完整性"),TIOText(@"lock.check.row")][section];}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section{(void)tableView;section=[self part:section];return section==TDSectionStatus?(self.statusOnly?TIOText(@"runtime.recorder.footer"):TIOText(@"tmg4.runtime.footer")):section==TDSectionBackup?([self.runtime.status[@"backup"][@"refresh"]intValue]?TIOText(@"backup.footer.refresh"):TIOText(@"backup.footer")):section==TDSectionCalibration?TIOText(@"tmg4.knob.instructions"):section==TDSectionMotion?TIOText(@"lock.check.footer"):nil;}
/* Start, Finish and Cancel are capsule buttons: the one that moves the measurement forward is filled,
 * Cancel is soft, and an action that does not apply right now is dimmed and not tappable. */
- (void)styleKnobAction:(UITableViewCell *)c row:(NSInteger)row status:(NSDictionary *)status calibration:(NSDictionary *)cal{
 NSString *titles[]={TIOText(@"tmg4.knob.start"),TIOText(@"tmg4.knob.finish"),TIOText(@"tmg4.knob.cancel")};NSString *ids[]={@"knob-start",@"knob-finish",@"knob-cancel"};
 BOOL lease=[status[@"holdsLease"]boolValue];
 BOOL enabled=row==0?!lease&&![status[@"pending"]boolValue]&&![status[@"fileBusy"]boolValue]:row==1?lease:(lease||cal.count);
 [self styleCapsule:c title:titles[row] identifier:ids[row] enabled:enabled primary:row<2];
}
- (void)styleCapsule:(UITableViewCell *)c title:(NSString *)title identifier:(NSString *)identifier enabled:(BOOL)enabled primary:(BOOL)primary{
 c.detailTextLabel.text=nil;c.backgroundColor=UIColor.clearColor;c.backgroundView=nil;c.selectedBackgroundView=nil;c.selectionStyle=UITableViewCellSelectionStyleNone;
 c.textLabel.text=title;c.textLabel.hidden=YES; /* the capsule label below is drawn instead, so the table styling cannot recolor it */
 UIColor *ink=!enabled?TIODesignColor(TIODesignColorLabelTertiary):primary?TIODesignColor(TIODesignColorOnAccent):TIODesignColor(TIODesignColorAccent);
 UIView *capsule=[UIView new];capsule.translatesAutoresizingMaskIntoConstraints=NO;capsule.userInteractionEnabled=NO;capsule.layer.cornerRadius=TIOButtonHeight/2;capsule.layer.cornerCurve=kCACornerCurveContinuous;
 capsule.backgroundColor=!enabled?TIODesignColor(TIODesignColorBgSunken):primary?TIODesignColor(TIODesignColorAccentFill):TIODesignColor(TIODesignColorAccentSoft);
 UILabel *label=[UILabel new];label.translatesAutoresizingMaskIntoConstraints=NO;label.text=title;label.textAlignment=NSTextAlignmentCenter;label.numberOfLines=0;label.textColor=ink;label.font=TIODesignFont(TIODesignTextStyleHeadline);label.adjustsFontForContentSizeCategory=YES;label.isAccessibilityElement=NO;
 [capsule addSubview:label];[c.contentView insertSubview:capsule atIndex:0];
 [NSLayoutConstraint activateConstraints:@[[label.leadingAnchor constraintEqualToAnchor:capsule.leadingAnchor constant:TIOSpace4],[label.trailingAnchor constraintEqualToAnchor:capsule.trailingAnchor constant:-TIOSpace4],[label.topAnchor constraintEqualToAnchor:capsule.topAnchor constant:TIOSpace3],[label.bottomAnchor constraintEqualToAnchor:capsule.bottomAnchor constant:-TIOSpace3]]];
 NSLayoutConstraint *tall=[capsule.heightAnchor constraintGreaterThanOrEqualToConstant:primary?TIOButtonHeight:TIOHitMin];
 [NSLayoutConstraint activateConstraints:@[[capsule.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:TIOSpace4],[capsule.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-TIOSpace4],[capsule.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:TIOSpace1],[capsule.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-TIOSpace1],tall]];
 c.userInteractionEnabled=enabled;c.accessibilityTraits=UIAccessibilityTraitButton|(enabled?0:UIAccessibilityTraitNotEnabled);c.accessibilityLabel=title;c.accessibilityIdentifier=identifier;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)p{
 (void)tableView;p=[self place:p];UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.selectionStyle=UITableViewCellSelectionStyleNone;c.detailTextLabel.textColor=UIColor.secondaryLabelColor;c.textLabel.numberOfLines=0;c.detailTextLabel.numberOfLines=0;
 /* Without the code of an answer that still counts, its other rows aren't shown either. Only here: features read their caps elsewhere. The
  * firmware's own row is stricter: it needs the answer to the last question on this connection. */
 NSDictionary *status=self.runtime.status,*identity=TDGlassesInstallStarted()?nil:status[@"identity"],*sample=identity.count?status[@"sample"]:nil,*cal=status[@"calibration"];
 if(p.section==TDSectionStatus){
  if(p.row==0){c.textLabel.text=TIOText(@"tmg4.runtime.refresh");c.detailTextLabel.text=RuntimeState(status[@"state"]);c.accessibilityIdentifier=@"runtime-refresh";c.userInteractionEnabled=![status[@"pending"]boolValue]&&![status[@"fileBusy"]boolValue];c.textLabel.textColor=c.userInteractionEnabled?TIODesignColor(TIODesignColorAccent):TIODesignColor(TIODesignColorLabelTertiary);c.accessibilityTraits=UIAccessibilityTraitButton|(c.userInteractionEnabled?0:UIAccessibilityTraitNotEnabled);c.selectionStyle=UITableViewCellSelectionStyleDefault;}
  else if(p.row==1){c.textLabel.text=TIOText(@"tmg4.runtime.identity");NSString *build=self.runtime.currentBuild;c.detailTextLabel.text=build?[NSString stringWithFormat:@"%@\n%@",TIOFirmwareShown(build),build]:[status[@"backup"][@"asking"]boolValue]?RuntimeState(@"querying"):TIOFirmwareShown(nil);c.detailTextLabel.font=TIODesignMonospacedDigitFont(TIODesignTextStyleCaption);c.detailTextLabel.adjustsFontForContentSizeCategory=YES;c.detailTextLabel.lineBreakMode=NSLineBreakByWordWrapping;   /* the name breaks between words, the code still anywhere */}
  else if(p.row==2){c.textLabel.text=TIOText(@"tmg4.runtime.caps");c.detailTextLabel.text=sample[@"caps"]?RuntimeFormat(/*i18n:id*/@"tmg4.runtime.caps.format",[sample[@"caps"]unsignedIntValue]):TIOText(@"未测");}
  else if(p.row==3){c.textLabel.text=TIOText(@"tmg4.runtime.nand");BOOL known=[sample[@"nand_total"]isKindOfClass:NSNumber.class]||[sample[@"nand_available"]isKindOfClass:NSNumber.class];c.detailTextLabel.text=known?RuntimeFormat(/*i18n:id*/@"tmg4.runtime.nand.format",Bytes(sample[@"nand_total"]),Bytes(sample[@"nand_available"])):TIOText(@"未测");}
  else if(p.row==4){c.textLabel.text=TIOText(@"tmg4.runtime.language");id language=sample[@"language"],source=sample[@"language_source"];if(!language||language==NSNull.null)c.detailTextLabel.text=TIOText(@"未测");else c.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@",TIOText([language intValue]?@"tmg4.runtime.lang.zh":@"tmg4.runtime.lang.en"),TIOText([source intValue]==1?/*i18n:id*/@"tmg4.runtime.fromRayNeo":[source intValue]==2?/*i18n:id*/@"tmg4.runtime.saved":/*i18n:id*/@"tmg4.runtime.default")];}
  else if(p.row==5){c.textLabel.text=TIOText(@"tmg4.runtime.tiles");id generation=sample[@"tile_generation"];c.detailTextLabel.text=!generation||generation==NSNull.null?TIOText(@"未测"):RuntimeFormat(/*i18n:id*/@"tmg4.runtime.tiles.format",Value(generation),TIOText(([sample[@"settings_flags"]unsignedIntValue]&4)?@"tmg4.runtime.pendingMenu":@"tmg4.runtime.applied"));}
  else if(p.row==6){c.textLabel.text=TIOText(@"tmg4.runtime.detent");id detent=sample[@"detent"];BOOL legacy=[detent isKindOfClass:NSNumber.class]&&[detent unsignedIntValue]==TK_DETENT_LEGACY&&!([sample[@"caps"]unsignedIntValue]&(TD_CAP_MENU_CAROUSEL|TD_CAP_KNOB_DETENT));c.detailTextLabel.text=![detent isKindOfClass:NSNumber.class]?TIOText(@"未测"):legacy?RuntimeFormat(/*i18n:id*/@"tmg4.runtime.detent.format",Value(detent)):RuntimeFormat(/*i18n:id*/@"tmg8.runtime.detent.format",Value(detent));}
  else if(p.row==8){c.textLabel.text=TIOText(@"runtime.bluetooth");c.detailTextLabel.text=TDSpareBluetoothText(status);c.detailTextLabel.textColor=TIODesignColor(TIODesignColorStatusWarn);c.accessibilityIdentifier=@"runtime-spare-bluetooth";}
  else if(p.row==9){c.textLabel.text=TIOText(@"runtime.wear");c.detailTextLabel.text=TDWearText(sample)?:TIOText(@"未测");c.accessibilityIdentifier=@"runtime-wear";}
  else{c.textLabel.text=TIOText(@"tmg4.runtime.sync");c.detailTextLabel.text=TIOText(@"tmg4.runtime.syncHint");c.accessibilityIdentifier=@"language-sync";c.textLabel.textColor=TIODesignColor(TIODesignColorAccent);c.accessibilityTraits=UIAccessibilityTraitButton;c.selectionStyle=UITableViewCellSelectionStyleDefault;}
 }else if(p.section==TDSectionBackup){
  NSInteger row=self.backupRows[p.row].integerValue;TIOGlassesSystem system=self.system;
  NSDictionary *b=self.backupShown;BOOL word=[b[@"reported"]boolValue];uint32_t f=[b[@"flags"]unsignedIntValue];
  NSString *none=!b[@"verdict"]?TIOText(@"backup.verdict.notChecked"):word&&![b[@"manifest_known"]boolValue]?TIOText(@"backup.checkFailed"):TIOText(@"backup.notReported");
  if(row==TDBackupRowVerdict){c.textLabel.text=TIOText(TDBackupHeadline(b));c.textLabel.textColor=BackupColor(b,system);c.textLabel.font=TIODesignFont(TIODesignTextStyleHeadline);c.detailTextLabel.text=[self repeatReason:b]?:BackupReason(b,system);c.accessibilityIdentifier=@"backup-verdict";}
  else if(row==TDBackupRowManifest){c.textLabel.text=TIOText(@"backup.manifest");c.detailTextLabel.text=word?BackupManifest(b,f):none;}
  else if(row==TDBackupRowMembers){c.textLabel.text=TIOText(@"backup.members");c.detailTextLabel.text=word&&(f&TD_BK_ARRAY)?RuntimeFormat(/*i18n:id*/@"backup.members.format",[b[@"members"]unsignedIntValue],[b[@"present"]unsignedIntValue],[b[@"missing"]unsignedIntValue],[b[@"failed"]unsignedIntValue]):none;}
  else if(row==TDBackupRowSize){c.textLabel.text=TIOText(@"backup.size");c.detailTextLabel.text=word&&(f&TD_BK_ARRAY)?Bytes(b[@"bytes"]):none;}
  else if(row==TDBackupRowAdopt){c.textLabel.text=TIOText(@"backup.adopt");c.detailTextLabel.text=!word?none:(f&TD_BK_ADOPTING)?TIOText(@"backup.adopt.running"):(f&TD_BK_ADOPT_OWED)?TIOText(@"backup.adopt.owed"):[b[@"adopt_known"]boolValue]?TIOText(@"backup.adopt.none"):TIOText(@"backup.checkFailed");}
  else{c.textLabel.text=TIOText(@"backup.space");c.detailTextLabel.text=word&&(f&TD_BK_VOLUME)?RuntimeFormat(/*i18n:id*/@"backup.space.format",Bytes(@([b[@"free_kib"]unsignedLongLongValue]*1024)),Bytes(@([b[@"total_kib"]unsignedLongLongValue]*1024))):word?TIOText(@"backup.checkFailed"):none;}
 }else if(p.section==TDSectionCalibration){
  if(p.row==0){c.textLabel.text=TIOText(@"tmg4.knob.state");NSString *state=RuntimeState(status[@"state"]);if(cal[@"state"]&&[@[@"ready",@"querying",@"finished"]containsObject:status[@"state"]]){unsigned value=[cal[@"state"]unsignedIntValue];state=TIOText(value==TK_ACTIVE?@"tmg4.runtime.state.rotating":value==TK_FINISHED?@"tmg4.runtime.state.finished":value==TK_EXPIRED?@"tmg4.runtime.state.expired":value==TK_OVERFLOW?@"tmg4.runtime.state.overflow":@"tmg4.runtime.state.canceled");}c.detailTextLabel.text=cal.count?RuntimeFormat(/*i18n:id*/@"tmg4.knob.progress",state,Value(cal[@"samples"]),Value(cal[@"net"]),Value(cal[@"absolute"])):state;}
  else if(p.row==1){c.textLabel.text=TIOText(@"tmg4.knob.estimate");id value=status[@"estimate"];c.detailTextLabel.text=value&&value!=NSNull.null?RuntimeFormat(/*i18n:id*/@"tmg4.knob.result",value):TIOText(@"tmg4.knob.noEstimate");}
  else{[self styleKnobAction:c row:p.row-2 status:status calibration:cal];}
 }else if(p.section==TDSectionCapture){if(p.row==0){c.textLabel.text=TIOText(@"自动采集 10 分钟");UISwitch *toggle=[UISwitch new];toggle.on=self.run.active;[toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];c.accessoryView=toggle;}else if(p.row==1){c.textLabel.text=self.run.status;c.detailTextLabel.text=[NSString stringWithFormat:TIOText(@"已记录 %lu 条 · 剩余 %.0f 秒"),(unsigned long)self.run.store.count,self.run.remaining];}else{c.textLabel.text=self.run.saveStatus;c.detailTextLabel.text=TIOText(@"每轮独立保存 · 最多 100 轮，不覆盖旧报告");}}
 else if(p.section==TDSectionResources){NSArray *row=Rows()[p.row];NSDictionary *metrics=self.run.active&&self.run.store.age<5?self.run.store.latest[@"metrics"]:sample[@"metrics"];id value=metrics[row[0]];c.textLabel.text=row[1];c.detailTextLabel.text=!value||value==NSNull.null?TIOText(@"未测"):[NSString stringWithFormat:@"%@ %@",value,row[2]];}
 else if(p.section==TDSectionMotion){NSArray<NSString *> *row=self.motionRows[p.row];c.textLabel.text=row[0];c.detailTextLabel.text=row[1];c.accessibilityIdentifier=row[2];}
 else{NSString *key=@[@"probe_ms",@"ring_overwritten",@"sequence"][p.row];c.textLabel.text=@[TIOText(@"本次采样耗时（毫秒）"),TIOText(@"眼镜事件环覆盖数"),TIOText(@"最新采样序号")][p.row];c.detailTextLabel.text=Value(self.run.store.latest[key]);}
 return c;
}
/* The capsules are buttons, not list rows: no hairline between them. Hide the separator with a zero-length one, exactly as wide as the cell (an inset larger than the cell draws the line in the margin outside the card). */
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)p{(void)tableView;p=[self place:p];if(p.section==TDSectionCalibration&&p.row>=2)cell.separatorInset=UIEdgeInsetsMake(0,cell.bounds.size.width,0,0);}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)p{
 [tableView deselectRowAtIndexPath:p animated:YES];p=[self place:p];if(p.section==TDSectionStatus&&p.row==0)[self ask];else if(p.section==TDSectionStatus&&p.row==7){if(!self.preview)TIOLanguageFlagSync();}
 else if(p.section==TDSectionCalibration){if(p.row==2)[self.runtime beginCalibration];else if(p.row==3)[self.runtime finishCalibration];else if(p.row==4)[self.runtime cancelCalibration];}[self refresh];
}
- (void)toggle:(UISwitch *)sender{
 if(sender.on){if(![self.run start])sender.on=NO;}else [self.run stop:@"user_stop"];[self refresh];
}
- (void)share{
 if(!self.run.reportDirectory){TIONotice(self,TIOText(@"common.ui.tdPhone.noReport.title"),TIOText(@"common.ui.tdPhone.noReport.message"));return;}
 NSURL *dir=[[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]URLByAppendingPathComponent:[@"TurboDiagnostics-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];NSFileManager *fm=NSFileManager.defaultManager;NSError *error=nil;
 if(![fm createDirectoryAtURL:dir withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions:@0700} error:&error])return;
 NSURL *json=[dir URLByAppendingPathComponent:@"diagnostics.json"],*md=[dir URLByAppendingPathComponent:@"diagnostics.md"];
 if(![[self.run reportJSON]writeToURL:json options:NSDataWritingWithoutOverwriting error:&error]||![[self.run reportMarkdown]writeToURL:md atomically:YES encoding:NSUTF8StringEncoding error:&error]){[fm removeItemAtURL:dir error:nil];return;}
 for(NSURL *f in @[json,md])[fm setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:f.path error:nil];
 UIActivityViewController *a=[[UIActivityViewController alloc]initWithActivityItems:@[json,md] applicationActivities:nil];a.popoverPresentationController.barButtonItem=self.navigationItem.rightBarButtonItem;
 a.completionWithItemsHandler=^(UIActivityType type,BOOL completed,NSArray *items,NSError *failure){(void)type;(void)completed;(void)items;(void)failure;[fm removeItemAtURL:dir error:nil];};[self presentViewController:a animated:YES completion:nil];
}
@end
UIViewController *TDPhoneController(TDPhoneRun *run,TDRuntimeSession *runtime,BOOL statusOnly){
 TDPanel *p=[[TDPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];p.run=run;p.runtime=runtime;p.statusOnly=statusOnly;return p;
}

#if TIO_UI_PREVIEW
/* Fixtures: unavailable, normal, active, completed, on older TMG6-style glasses (600 counts); spare-bluetooth, on glasses that
 * started on the embedded Bluetooth controller file; backup (a complete one), backup-missing, backup-incomplete (a listed file
 * is absent) and backup-unchecked (no answer yet); backup-verified, backup-running and backup-previous, from glasses that send a state; backup-older and spare-bluetooth-older (those two, after a link drop); recorder (the
 * 1.0.37 host, before the first tap) and recorder-unanswered (after a question that got no answer). The codec is the real one; only the glasses are simulated. The wheel step fixtures are on the Menu and wheel page (TIOMenuLayoutPreviewController). */
UIViewController *TDPhonePreviewController(NSString *fixture){
 __block TKState knob={0};__block __weak TDRuntimeSession *weak=nil;BOOL unavailable=[fixture isEqual:@"unavailable"];__block BOOL answered=NO;__block NSTimeInterval later=0;
 TDRuntimeSession *runtime=[[TDRuntimeSession alloc]initWithPeer:^{return @"preview-runtime";} allowed:^BOOL{return YES;} clock:^{return NSProcessInfo.processInfo.systemUptime+later;} send:^BOOL(TDCommand q){
  weak.fileBusy=YES;if(q.op==TDQ_KNOB_START)knob=(TKState){.window=q.session,.sequence=q.sequence,.start_sequence=q.sequence,.state=TK_ACTIVE,.lease_ms=30000,.elapsed=800,.samples=4,.net=2400,.absolute=2400};
  else if(q.op==TDQ_KNOB_STOP){knob.state=TK_FINISHED;knob.sequence=q.sequence;knob.elapsed=2000;knob.samples=8;knob.net=4800;knob.absolute=4800;}
  TDSample s={.build=TD_BUILD_TMG6,.kind=q.op==TDQ_STATUS?TD_STATUS:TD_CALIBRATION,.session=q.session,.sequence=q.sequence,.caps=TD_CAPS_TMG6,.detent=TK_DETENT_LEGACY};memset(s.build_sha,0x44,32);
  if([fixture isEqual:@"recorder-unanswered"]){weak.fileBusy=NO;return YES;}   // the file arrives, no answer
  if(([fixture hasSuffix:@"-older"]&&answered)){weak.fileBusy=NO;return NO;}
  answered=YES;
  if([fixture isEqual:@"backup-unchecked"]){weak.fileBusy=NO;return NO;}
  if([fixture hasPrefix:@"backup"]||[fixture hasPrefix:@"spare-bluetooth"]){
   s.caps=(TD_CAPS_SENT&~TD_CAP_WEAR_PROBE)|([fixture hasPrefix:@"spare"]?TD_STATE_OWN_BTC:0);s.detent=TK_DETENT_DEFAULT;s.extension_valid=TD_EXT_BACKUP;
   s.backup=(TDBackupWord){.flags=TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME,.items=16,.members=7,.present=7,.bytes=13115972u,.free_kib=5000,.total_kib=18432,.ms=40};
   if([fixture isEqual:@"backup-verified"]||[fixture isEqual:@"backup-previous"]){s.backup.items=7;td_backup_refresh_put(&s.backup,[fixture isEqual:@"backup-verified"]?TD_RF_VERIFIED:TD_RF_OLDER);}
   if([fixture isEqual:@"backup-running"]){s.backup=(TDBackupWord){.flags=TD_BK_VOLUME,.free_kib=18300,.total_kib=18432,.ms=5};td_backup_refresh_put(&s.backup,TD_RF_RUNNING);}
   if([fixture isEqual:@"backup-missing"])s.backup=(TDBackupWord){.flags=TD_BK_VOLUME,.free_kib=18300,.total_kib=18432,.ms=5};
   if([fixture isEqual:@"backup-incomplete"]){s.backup.present=6;s.backup.missing=1;s.backup.bytes=3237000u;}
   uint8_t wire[TD_WIRE_BYTES];if(!td_encode(&s,wire,sizeof wire)){weak.fileBusy=NO;return NO;}[weak receive:[NSData dataWithBytes:wire length:sizeof wire] device:@"preview-runtime"];weak.fileBusy=NO;return YES;
  }
  if(!unavailable){s.extension_valid=TD_EXT_NAND|TD_EXT_TILES|TD_EXT_LANGUAGE;s.nand_total=536870912;s.nand_available=268435456;s.tile_generation=7;s.language=TIOGlassesLanguageCode(TIOUILanguage());s.language_source=1;s.settings_flags=3;s.valid=7;s.values[TD_LV_TOTAL]=16777216;s.values[TD_LV_USED]=4194304;s.values[TD_LV_PEAK]=5242880;}
  if(knob.window){s.extension_valid|=TD_EXT_CALIBRATION;s.calibration_state=knob.state;s.calibration_window=knob.window;s.calibration_elapsed=knob.elapsed;s.calibration_samples=knob.samples;s.calibration_net=knob.net;s.calibration_absolute=knob.absolute;s.calibration_sequence=knob.sequence;}
  uint8_t raw[TD_WIRE_BYTES];if(!td_encode(&s,raw,sizeof raw)){weak.fileBusy=NO;return NO;}[weak receive:[NSData dataWithBytes:raw length:sizeof raw] device:@"preview-runtime"];weak.fileBusy=NO;return YES;
 }];weak=runtime;
 if([fixture hasSuffix:@"-older"]){[runtime query];[runtime linkChanged:YES];}
 if([fixture isEqual:@"recorder-unanswered"]){[runtime ask];[runtime fileDelivered];later=TDAnswerSeconds+1;[runtime poll];}
 if([fixture isEqual:@"completed"]||[fixture isEqual:@"active"]){[runtime beginCalibration];if([fixture isEqual:@"completed"])[runtime finishCalibration];}
 TDPhoneStore *store=[[TDPhoneStore alloc]initWithDevice:@"preview-runtime"];
 NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory()stringByAppendingPathComponent:@"TurboRuntimePreviewReports"] isDirectory:YES];TDPhoneRun *run=[[TDPhoneRun alloc]initWithStore:store root:root clock:^{return NSProcessInfo.processInfo.systemUptime;} sendStart:^BOOL(uint32_t sid,uint32_t lease){(void)sid;(void)lease;return NO;} sendStop:^{}];
 TDPanel *panel=(TDPanel *)TDPhoneController(run,runtime,[fixture hasPrefix:@"recorder"]);panel.preview=YES;
 return panel;
}
#endif
