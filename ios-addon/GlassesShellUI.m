#import "GlassesShellUI.h"
#import "GlassesShell.h"
#import "AppPresence.h"
#import "ExperimentalOTAFlash.h"
#import "FlashDumpUI.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOKitModel.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#import <UIKit/UIKit.h>

static NSString *const ShellChanged=@"TIOGlassesShellChanged";
static NSTimer *Clock;   /* only while a command runs */
#if TIO_UI_PREVIEW
static TIOGlassesShell *Canned;   /* the shell- screens' model */
#endif
static void Changed(void){
 [NSNotificationCenter.defaultCenter postNotificationName:ShellChanged object:nil];
}
static TIOGlassesShell *Shell(void){
#if TIO_UI_PREVIEW
 if(Canned)return Canned;
#endif
 static TIOGlassesShell *shell;static dispatch_once_t once;
 dispatch_once(&once,^{
  shell=[[TIOGlassesShell alloc]initWithDefaults:[[NSUserDefaults alloc]initWithSuiteName:TIOGlassesShellSuite]];
  shell.peer=^NSString *{return TIOProtocolLinkState()==TIOProtocolLinkDown?nil:TIOProtocolDevice();};   /* known glasses only */
  shell.allowed=^BOOL{return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState);};
  shell.installing=^BOOL{id stage=TIOOTAFlashStatus()[@"stage"];return ![stage isKindOfClass:NSNumber.class]||[stage doubleValue]!=0;};
  shell.copying=^BOOL{return TIOFlashDumpRunning();};
  shell.backupRefresh=^int{return TDGlassesBackupRefresh();};shell.caps=^uint32_t{return TDGlassesCaps();};
  shell.send=^BOOL(NSData *d){return TIOGlassesShellSend(d);};
  __weak TIOGlassesShell *weak=shell;
  shell.changed=^{
   BOOL on=weak.running;if(on!=(Clock!=nil)){[Clock invalidate];Clock=on?[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){(void)t;[weak tick];}]:nil;}
   Changed();
  };
  NSNotificationCenter *c=NSNotificationCenter.defaultCenter;
  [c addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;if(TIOProtocolLinkState()==TIOProtocolLinkDown)[weak linkDown];Changed();}];
  [c addObserverForName:TDGlassesStatusDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;Changed();}];
  static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:c left:^{[weak stop];} back:nil];
 });
 return shell;
}
BOOL TIOGlassesShellConsume(NSDictionary *event){return TIOGlassesShellIsReply(event)&&[Shell() consume:event];}
/* The status question for unread caps, as the Flash copy page asks it: not while a flash copy or installer reading runs, and not
 * while the update gate is past stage 0 (or unknown). */
static BOOL MayAskCaps(void){
 if(TIOFlashDumpRunning())return NO;
 id stage=TIOOTAFlashStatus()[@"stage"];return [stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
}
/* Glasses whose caps are not known yet are asked, as the Flash copy page asks: the status question, not a shell command. */
NSString *TIOGlassesShellUnavailableReason(void){
 if(!TIOProtocolDevice().length)return TIOKitUnavailableReason(TIOKitUnavailableNotConnected);
 uint32_t caps=TDGlassesCaps();
 if(!caps){static NSTimeInterval asked;NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(MayAskCaps()&&(asked<=0||now-asked>=20)){asked=now;(void)TDGlassesCapsRefresh();}return TIOText(@"shell.unread");}
 return caps&TD_CAP_SHELL_A?nil:TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware);
}
static NSURL *SaveFolder(void){return [[NSURL fileURLWithPath:NSHomeDirectory()] URLByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/GlassesShell" isDirectory:YES];}
static NSString *Help(unsigned cmd){return TIOText([NSString stringWithFormat:@"shell.cmd.%@",TIOGlassesShellName(cmd)]);}
static NSString *Title(unsigned cmd){return cmd==TSH_CMD_PEEK32?[NSString stringWithFormat:@"peek32 0x%08x",TSH_PEEK_CHIP_ID]:TIOGlassesShellName(cmd);}
/* What ran or runs: the command and its path or byte count. */
static NSString *Called(TIOGlassesShell *s){return s.path?[NSString stringWithFormat:@"%@ %@",TIOGlassesShellName(s.command),s.path]:Title(s.command);}
static NSString *StateWord(TIOGlassesShell *s){
 if(s.running)return TIOText(@"shell.state.running");
 if(s.problem&&s.command)return TIOText(@"shell.state.failed");
 if(s.finished)return TIOText(@"shell.state.done");
 return TIOText([s refusal]?@"shell.state.notNow":@"shell.state.ready");
}
static NSString *StateDetail(TIOGlassesShell *s){
 if(s.running)return Called(s);
 if(s.problem)return s.command?[NSString stringWithFormat:@"%@\n%@",Called(s),TIOText(s.problem)]:TIOText(s.problem);
 NSString *format=TIOText(s.truncated?@"shell.detail.cut":@"shell.detail.done");   /* "%@ · %lu bytes" */
 if(s.finished)return [NSString stringWithFormat:format,Called(s),(unsigned long)s.output.length];
 NSString *no=[s refusal];return no?TIOText(no):nil;
}
/* An action that cannot be taken now: a word or two at the row's end, a sentence under the title. */
static void Refused(UITableViewCell *c,NSString *title,NSString *key){
 NSString *why=TIOText(key);BOOL sentence=[why hasSuffix:@"."]||[why hasSuffix:@"。"];
 TIOKitUnavailableRow(c,title,sentence?@"":why);if(sentence)TIOKitRowSetDetail(c,why);
}
static void ShellTraits(UITextField *f){
 f.autocorrectionType=UITextAutocorrectionTypeNo;f.autocapitalizationType=UITextAutocapitalizationTypeNone;f.spellCheckingType=UITextSpellCheckingTypeNo;
 f.smartQuotesType=UITextSmartQuotesTypeNo;f.smartDashesType=UITextSmartDashesTypeNo;f.smartInsertDeleteType=UITextSmartInsertDeleteTypeNo;f.keyboardType=UIKeyboardTypeASCIICapable;
}

@interface TIOGlassesShellPage:UITableViewController @end
@implementation TIOGlassesShellPage{NSTimer *_look;NSArray<NSArray<NSString *> *> *_rows;NSString *_lastPath,*_saved;NSArray *_drawn;}
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.glassesShell");TIOAttachInfo(self,TIOText(@"hub.row.glassesShell"),TIOText(@"shell.info"));
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:ShellChanged object:nil];(void)Shell();
}
- (void)look{
 static NSTimeInterval asked;NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
 if(Shell().readOnlyOn&&!Shell().running&&!TDGlassesCaps()&&TIOProtocolDevice().length&&MayAskCaps()&&(asked<=0||now-asked>=20)){asked=now;(void)TDGlassesCapsRefresh();}
 [self refresh];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self look];__weak typeof(self) weak=self;[_look invalidate];_look=[NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *t){(void)t;[weak look];}];}
/* Leaving the page ends the session and forgets the output; a sheet over it or the app in the background does not. */
- (void)viewDidDisappear:(BOOL)animated{
 [super viewDidDisappear:animated];[_look invalidate];_look=nil;
 if(self.isMovingFromParentViewController||self.isBeingDismissed||self.navigationController.isBeingDismissed)[Shell() close];
}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];}
/* The rows that fit now, taken when the table reloads: it draws, answers taps and writes its footers from them. */
- (NSArray<NSArray<NSString *> *> *)rowsNow{
 TIOGlassesShell *s=Shell();NSMutableArray *all=[NSMutableArray arrayWithObject:@[@"switch"]];if(!s.readOnlyOn)return all;
 [all addObject:s.running?@[@"status",@"stop"]:@[@"status"]];
 NSMutableArray *commands=[NSMutableArray new];for(unsigned i=0;i<TSH_CMD_LAST;i++)[commands addObject:[@"cmd-" stringByAppendingString:TIOGlassesShellName(TIOGlassesShellCommands[i])]];[all addObject:commands];
 if(s.output.length||s.finished)[all addObject:s.running||!s.output.length?@[@"output"]:@[@"output",@"save"]];   /* a refused command shows no output group */
 return all;
}
/* Everything the table shows. refresh redraws only when it changed: a reload makes a new output view, which drops what the
 * user selected in it (the 3 s look and every status answer come here). reload redraws regardless. */
- (NSArray *)drawnNow{
 TIOGlassesShell *s=Shell();
 return @[[self rowsNow],StateWord(s),StateDetail(s)?:@"",[s refusal]?:@"",_saved?:@"",@(s.output.length),s.output?:NSNull.null,@(s.finished),@(s.truncated),@(s.readOnlyOn),TIOUILanguage()?:@""];
}
- (void)refresh{NSArray *now=[self drawnNow];if([now isEqual:_drawn])return;_drawn=now;_rows=[self rowsNow];[self.tableView reloadData];}
- (void)reload{_drawn=nil;[self refresh];}
- (NSArray<NSArray<NSString *> *> *)groups{if(!_rows)_rows=[self rowsNow];return _rows;}
- (NSArray<NSString *> *)rows:(NSInteger)section{return [self groups][(NSUInteger)section];}
- (BOOL)applies:(NSString *)row{for(NSArray *s in [self rowsNow])if([s containsObject:row])return YES;return NO;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)v{return (NSInteger)[self groups].count;}
- (NSInteger)tableView:(UITableView *)v numberOfRowsInSection:(NSInteger)s{return (NSInteger)[self rows:s].count;}
- (NSString *)tableView:(UITableView *)v titleForHeaderInSection:(NSInteger)s{
 NSString *first=[self rows:s].firstObject;return [first hasPrefix:@"cmd-"]?TIOText(@"shell.commands"):[first isEqual:@"output"]?TIOText(@"shell.output"):nil;
}
- (NSString *)tableView:(UITableView *)v titleForFooterInSection:(NSInteger)s{
 NSString *first=[self rows:s].firstObject;
 return [first isEqual:@"switch"]?TIOText(@"shell.switch.footer"):[first hasPrefix:@"cmd-"]?TIOText(@"shell.commands.footer"):[first isEqual:@"output"]?TIOText(@"shell.output.footer"):nil;
}
static unsigned CommandOf(NSString *row){for(unsigned i=0;i<TSH_CMD_LAST;i++)if([row isEqual:[@"cmd-" stringByAppendingString:TIOGlassesShellName(TIOGlassesShellCommands[i])]])return TIOGlassesShellCommands[i];return 0;}
- (UITableViewCell *)tableView:(UITableView *)v cellForRowAtIndexPath:(NSIndexPath *)p{
 NSString *k=[self rows:p.section][(NSUInteger)p.row];TIOGlassesShell *s=Shell();UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:k];
 c.accessibilityIdentifier=[@"glasses-shell-" stringByAppendingString:k];
 if([k isEqual:@"switch"]){__weak typeof(self) weak=self;UISwitch *sw=TIOKitSwitchRow(c,TIOText(@"shell.switch"),s.readOnlyOn,^(BOOL on){[weak switched:on];});(void)sw;return c;}
 if([k isEqual:@"status"]){TIOKitValueRow(c,TIOText(@"shell.status"),StateWord(s));TIOKitRowSetDetail(c,StateDetail(s));c.accessoryType=UITableViewCellAccessoryNone;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if([k isEqual:@"stop"]){TIOKitActionRow(c,TIOText(@"shell.stop"));return c;}
 if([k isEqual:@"save"]){TIOKitActionRow(c,TIOText(@"shell.save"));TIOKitRowSetDetail(c,_saved);return c;}
 if([k isEqual:@"output"]){
  c.selectionStyle=UITableViewCellSelectionStyleNone;
  UITextView *t=[UITextView new];t.translatesAutoresizingMaskIntoConstraints=NO;t.editable=NO;t.selectable=YES;t.scrollEnabled=NO;t.backgroundColor=UIColor.clearColor;
  t.font=TIODesignMonospacedDigitFont(TIODesignTextStyleFootnote);t.adjustsFontForContentSizeCategory=YES;t.textColor=TIODesignColor(TIODesignColorLabel);t.textContainerInset=UIEdgeInsetsZero;t.textContainer.lineFragmentPadding=0;
  NSString *shown=TIOGlassesShellShown(s.command,s.output);t.text=shown.length?shown:TIOText(@"shell.output.empty");t.accessibilityIdentifier=@"glasses-shell-output-text";
  [c.contentView addSubview:t];UILayoutGuide *m=c.contentView.layoutMarginsGuide;
  [NSLayoutConstraint activateConstraints:@[[t.leadingAnchor constraintEqualToAnchor:m.leadingAnchor],[t.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],[t.topAnchor constraintEqualToAnchor:m.topAnchor],[t.bottomAnchor constraintEqualToAnchor:m.bottomAnchor]]];
  return c;
 }
 unsigned cmd=CommandOf(k);NSString *no=[s refusal];
 if(no)Refused(c,Title(cmd),no);else{TIOKitActionRow(c,Title(cmd));TIOKitRowSetDetail(c,Help(cmd));}
 return c;
}
- (void)switched:(BOOL)on{
 if(!on){Shell().readOnlyOn=NO;_saved=nil;[self reload];return;}
 [self reload];   /* the switch stays off until the user confirms: drawn again although nothing changed */
 TIOConfirm(self,TIOText(@"shell.confirm.title"),TIOText(@"shell.confirm.message"),TIOText(@"shell.confirm.action"),NO,^{Shell().readOnlyOn=YES;});
}
- (void)ask:(unsigned)cmd{
 BOOL log=cmd==TSH_CMD_LOG;__weak typeof(self) weak=self;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOGlassesShellName(cmd) message:TIOText(log?@"shell.log.message":cmd==TSH_CMD_CAT?@"shell.path.cat":@"shell.path.message") preferredStyle:UIAlertControllerStyleAlert];
 NSString *last=_lastPath;
 [a addTextFieldWithConfigurationHandler:^(UITextField *f){ShellTraits(f);if(log){f.keyboardType=UIKeyboardTypeNumberPad;f.placeholder=[NSString stringWithFormat:@"%u",TSH_LOG_DEFAULT];}else{f.placeholder=@"/mnt/nand_ota";f.text=last;}}];
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *alert=a;
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"shell.run") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
  (void)x;typeof(self) page=weak;if(!page)return;NSString *text=[alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]?:@"";
  if(log){long long n=text.longLongValue;(void)[Shell() run:cmd path:nil arg:text.length&&n>0?(uint32_t)MIN(n,(long long)tsh_cap(TSH_CMD_LOG)):0];return;}
  page->_lastPath=text;(void)[Shell() run:cmd path:text arg:0];}]];
 [self presentViewController:a animated:YES completion:nil];
}
- (void)tableView:(UITableView *)v didSelectRowAtIndexPath:(NSIndexPath *)p{
 [v deselectRowAtIndexPath:p animated:YES];NSString *k=[self rows:p.section][(NSUInteger)p.row];TIOGlassesShell *s=Shell();
 if(![self applies:k]){[self reload];return;}   /* drawn before the last change */
 if([k isEqual:@"stop"]){[s stop];return;}
 if([k isEqual:@"save"]){NSURL *u=[s saveTo:SaveFolder()];_saved=u?TIOText(@"shell.saved"):TIOText(@"shell.saveFailed");[self refresh];return;}
 unsigned cmd=CommandOf(k);if(!cmd)return;
 if([s refusal]){[self refresh];return;}
 _saved=nil;
 if(tsh_takes_path(cmd)||cmd==TSH_CMD_LOG){[self ask:cmd];return;}
 (void)[s run:cmd path:nil arg:0];
}
@end
UIViewController *TIOGlassesShellController(void){return [[TIOGlassesShellPage alloc]initWithStyle:UITableViewStyleInsetGrouped];}
#if TIO_UI_PREVIEW
extern TIOGlassesShell *TIOGlassesShellFixture(NSString *name);   /* preview/GlassesShellFixtures.m */
UIViewController *TIOGlassesShellPreviewController(NSString *fixture){
 Canned=TIOGlassesShellFixture(fixture);if(!Canned)return nil;Canned.changed=^{Changed();};
 return TIOGlassesShellController();
}
#endif
