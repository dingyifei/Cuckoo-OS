#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOKit.h"
// Phone-local persistent focus timer. No network, microphone or glasses command.
@interface TIOFocus:UIViewController
@property UILabel *clockLabel,*status,*eyeNote;
@property UISegmentedControl *target;
@property UIButton *peekButton;
@property UIButton *toggle,*resetButton;
@property UISegmentedControl *duration;
@property NSArray<NSNumber *> *durations; /* the minutes of each duration segment: 15, 25, 45 and the last custom length */
@property NSTimer *ticker;
@property NSUserDefaults *prefs;
#if TIO_UI_PREVIEW
@property(copy) void(^previewAction)(TIOFocus *page); /* the fixture's change, made once the page is on screen */
#endif
@end
/* The length typed into Focus duration: a whole number of minutes from 5 to 120, else 0, which the form refuses. */
static NSInteger TIOFocusMinutes(NSString *text){
 NSString *t=[text?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
 if(!t.length||t.length>3||[t rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location!=NSNotFound)return 0;
 NSInteger n=t.integerValue;return n>=5&&n<=120?n:0;
}
@implementation TIOFocus
- (BOOL)eyeMode{return self.target.selectedSegmentIndex==1;}
- (double)remaining{if(self.eyeMode)return TFFocusBridge.shared.remaining;double end=[self.prefs doubleForKey:@"end"];return end>0?MAX(0,end-NSDate.date.timeIntervalSince1970):[self.prefs doubleForKey:@"remaining"];}
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"hub.row.focus");TIOAttachInfo(self,TIOText(@"hub.row.focus"),TIOText(@"focus.info.body"));if(!self.prefs)self.prefs=[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.focus"];[self.prefs registerDefaults:@{@"minutes":@25,@"remaining":@1500}];self.view.backgroundColor=TIOPaper();
 /* Before custom lengths were kept apart, one lived only in "minutes": keep it as the custom choice. */
 NSInteger stored=[self.prefs integerForKey:@"minutes"];if(stored>=5&&stored<=120&&![@[@15,@25,@45] containsObject:@(stored)]&&![self.prefs integerForKey:@"custom"])[self.prefs setInteger:stored forKey:@"custom"];
 UIImageSymbolConfiguration *timerSymbol=[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleLargeTitle scale:UIImageSymbolScaleLarge];UIImageView *art=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"timer" withConfiguration:timerSymbol]];art.tintColor=TIOAccent();art.contentMode=UIViewContentModeCenter;art.accessibilityIdentifier=@"focus-blended-art";[art.heightAnchor constraintGreaterThanOrEqualToConstant:96].active=YES;art.isAccessibilityElement=NO;
 self.clockLabel=[UILabel new];self.clockLabel.text=@"25:00";self.clockLabel.textColor=TIOInk();self.clockLabel.font=TIODesignMonospacedDigitFontMagnified(TIODesignTextStyleLargeTitle,2,120);self.clockLabel.numberOfLines=1;self.clockLabel.adjustsFontSizeToFitWidth=YES;self.clockLabel.minimumScaleFactor=.5;self.clockLabel.accessibilityTraits|=UIAccessibilityTraitUpdatesFrequently;self.clockLabel.textAlignment=NSTextAlignmentCenter;self.clockLabel.accessibilityIdentifier=@"focus-clock";self.status=[UILabel new];self.status.text=TIOText(@"给这一件事，一点完整的时间。");self.status.numberOfLines=0;self.status.adjustsFontForContentSizeCategory=YES;self.status.font=TIODesignFont(TIODesignTextStyleSubheadline);self.status.textColor=TIODesignColor(TIODesignColorLabelSecondary);self.status.textAlignment=NSTextAlignmentCenter;
 self.duration=[UISegmentedControl new];self.duration.accessibilityIdentifier=@"focus-duration";[self syncDurations];[self.duration addTarget:self action:@selector(changeDuration) forControlEvents:UIControlEventValueChanged];
 self.toggle=[UIButton buttonWithType:UIButtonTypeSystem];[self.toggle setTitle:@" " forState:UIControlStateNormal];TIODesignStyleButton(self.toggle,TIODesignButtonPrimary);[self.toggle.heightAnchor constraintGreaterThanOrEqualToConstant:TIOButtonHeight].active=YES;[self.toggle addTarget:self action:@selector(toggleTimer) forControlEvents:UIControlEventTouchUpInside];self.toggle.accessibilityIdentifier=@"focus-toggle";
 UIButton *reset=[UIButton buttonWithType:UIButtonTypeSystem];[reset setTitle:TIOText(@"结束并重置") forState:UIControlStateNormal];[reset addTarget:self action:@selector(confirmReset) forControlEvents:UIControlEventTouchUpInside];TIODesignStyleButton(reset,TIODesignButtonDestructive);[reset.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;reset.accessibilityIdentifier=@"focus-reset";self.resetButton=reset;
 self.target=[[UISegmentedControl alloc]initWithItems:@[TIOText(@"手机本机"),TIOText(@"眼镜独立计时")]];self.target.selectedSegmentIndex=[self.prefs boolForKey:@"eyeMode"]?1:0;self.target.accessibilityIdentifier=@"focus-target";[self.target addTarget:self action:@selector(changeTarget) forControlEvents:UIControlEventValueChanged];
 self.peekButton=[UIButton buttonWithType:UIButtonTypeSystem];[self.peekButton setTitle:TIOText(@"刷新 / 查看眼镜计时") forState:UIControlStateNormal];[self.peekButton addTarget:self action:@selector(peek) forControlEvents:UIControlEventTouchUpInside];TIODesignStyleButton(self.peekButton,TIODesignButtonSecondary);[self.peekButton.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;
 UIButton *more=[UIButton buttonWithType:UIButtonTypeSystem];[more setTitle:TIOText(@"更多设置 · 休息与测试") forState:UIControlStateNormal];[more addTarget:self action:@selector(more) forControlEvents:UIControlEventTouchUpInside];{UIButtonConfiguration *plain=UIButtonConfiguration.plainButtonConfiguration;plain.title=more.currentTitle;plain.baseForegroundColor=TIODesignColor(TIODesignColorAccent);plain.titleTextAttributesTransformer=^NSDictionary *(NSDictionary *a){NSMutableDictionary *d=[a mutableCopy];d[NSFontAttributeName]=TIODesignFont(TIODesignTextStyleSubheadline);return d;};more.configuration=plain;}[more.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;
 UILabel *note=[UILabel new];note.text=TIOText(@"手机本机计时 · 后台不会重置");note.numberOfLines=0;note.adjustsFontForContentSizeCategory=YES;note.textColor=TIOInk();self.eyeNote=note;note.font=TIODesignFont(TIODesignTextStyleCaption);note.textColor=TIODesignColor(TIODesignColorLabelSecondary);note.textAlignment=NSTextAlignmentCenter;
 UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[art,self.status,self.clockLabel,TIODesignSegmentedChoice(self.duration,TIOText(@"focus.duration")),TIODesignSegmentedChoice(self.target,TIOText(@"focus.target")),self.toggle,self.peekButton,reset,more,note]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=TIOSpace3;UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;scroll.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;scroll.contentInset=UIEdgeInsetsMake(0,0,88,0);scroll.accessibilityIdentifier=@"focus-safe-scroll";[self.view addSubview:scroll];[NSLayoutConstraint activateConstraints:@[[scroll.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],[scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor]]];stack.translatesAutoresizingMaskIntoConstraints=NO;[scroll addSubview:stack];[NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:24],[stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-24],[stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:24],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],[stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-48]]];[self refresh];}
/* 15, 25 and 45 minutes, then the last custom length: once chosen it stays one tap away, also on the next visit. */
- (void)syncDurations{
 NSInteger custom=[self.prefs integerForKey:@"custom"],minutes=[self.prefs integerForKey:@"minutes"];NSMutableArray<NSNumber *> *list=[@[@15,@25,@45] mutableCopy];if(custom>=5&&custom<=120&&![list containsObject:@(custom)])[list addObject:@(custom)];
 NSString *format=TIOText(@"hub.status.focus.idle"); /* "25 min", as Home's Focus timer tile says it */
 if(![list isEqual:self.durations]){self.durations=list;[self.duration removeAllSegments];for(NSNumber *m in list)[self.duration insertSegmentWithTitle:[NSString stringWithFormat:format,(long)m.integerValue] atIndex:self.duration.numberOfSegments animated:NO];}
 NSUInteger i=[list indexOfObject:@(minutes)];self.duration.selectedSegmentIndex=i==NSNotFound?UISegmentedControlNoSegment:(NSInteger)i;
}
/* End and reset only while there is a session to end: running or paused. A reset stores exactly the chosen length as what is left,
 * so in phone mode any other time left is a paused session, also one with more left than a length shortened while it ran. */
- (void)showReset:(BOOL)shown{if(self.resetButton.hidden==shown)self.resetButton.hidden=!shown;}
- (void)refresh{if(self.eyeMode){TFFocusBridge *b=TFFocusBridge.shared;[b pump];NSDictionary *q=b.snapshot;unsigned state=[q[@"status"]unsignedIntValue],phase=[q[@"phase"]unsignedIntValue];NSInteger seconds=(NSInteger)ceil(b.remaining);if(state==TF_IDLE||state==TF_STOPPED)seconds=[self.prefs integerForKey:@"minutes"]*60;self.clockLabel.text=q?[NSString stringWithFormat:@"%02ld:%02ld",(long)seconds/60,(long)seconds%60]:@"--:--";BOOL round=state==TF_RUNNING||state==TF_PAUSED;NSString *start=b.starting?TIOText(@"focus.start.asking"):round?nil:b.startNote;self.status.text=start?start:!q?TIOText(@"focus.glasses.unknown"):state==TF_RUNNING?(phase?TIOText(@"休息中"):TIOText(@"专注中")):state==TF_PAUSED?TIOText(/*i18n:ui*/@"已暂停"):state==TF_DONE?TIOText(@"这一轮完成了"):TIOText(@"准备开始");UIButtonConfiguration *cfg=self.toggle.configuration;cfg.title=round&&!b.ready?TIOText(@"连接并刷新状态"):state==TF_RUNNING?TIOText(@"暂停"):state==TF_PAUSED?TIOText(@"继续"):TIOText(@"开始专注");self.toggle.configuration=cfg;self.toggle.enabled=!b.busy||(b.asking&&!b.starting&&!round);self.duration.enabled=!round&&!b.busy;self.peekButton.hidden=NO;self.peekButton.enabled=!b.busy;[self showReset:q&&round];NSString *help=TIOText(@"\n前3秒完整显示，随后小提示；10秒后释放亮屏保持，随后按系统息屏。短按暂停/继续，长按停止并退出（TFP1-04）；手机断连也可操作。抬头需开启原厂头控；到时空闲才提醒。重启眼镜会中断本轮计时。");self.eyeNote.text=start?[help substringFromIndex:1]:[b.note stringByAppendingString:help];return;}self.toggle.enabled=YES;self.peekButton.hidden=YES;self.eyeNote.text=TIOText(@"本机计时 · 返回或切后台不会重置\n不向眼镜发送，不提供手机后台提醒。");double left=[self remaining];if([self.prefs doubleForKey:@"end"]>0&&left<=0){[self.prefs setDouble:0 forKey:@"end"];[self.prefs setDouble:0 forKey:@"remaining"];}NSInteger seconds=(NSInteger)ceil(left);self.clockLabel.text=[NSString stringWithFormat:@"%02ld:%02ld",(long)seconds/60,(long)seconds%60];BOOL running=[self.prefs doubleForKey:@"end"]>0;UIButtonConfiguration *cfg=self.toggle.configuration;cfg.title=running?TIOText(@"暂停专注"):left<=0?TIOText(@"再来一轮"):TIOText(@"开始 / 继续");self.toggle.configuration=cfg;self.duration.enabled=!running;[self showReset:running||(left>0&&left!=[self.prefs integerForKey:@"minutes"]*60)];self.status.text=left<=0?TIOText(@"这一轮完成了，休息一下。"):running?TIOText(@"专注进行中"):TIOText(@"这次，专注一件事。");}
- (void)toggleTimer{if(self.eyeMode){TFFocusBridge *b=TFFocusBridge.shared;unsigned state=[b.snapshot[@"status"]unsignedIntValue];BOOL round=state==TF_RUNNING||state==TF_PAUSED;if(round&&!b.ready){[b query];[self refresh];return;}
 /* Start, also without a fresh status: the bridge asks the glasses first and never replaces a round that runs or is paused there. */
 [b perform:state==TF_RUNNING?TF_PAUSE:state==TF_PAUSED?TF_RESUME:TF_START seconds:round?0:(unsigned)[self.prefs integerForKey:@"minutes"]*60 phase:0];[self refresh];return;}double left=[self remaining];if([self.prefs doubleForKey:@"end"]>0){[self.prefs setDouble:left forKey:@"remaining"];[self.prefs setDouble:0 forKey:@"end"];}else{if(left<=0)left=[self.prefs integerForKey:@"minutes"]*60;[self.prefs setDouble:NSDate.date.timeIntervalSince1970+left forKey:@"end"];}[self refresh];}
- (void)changeDuration{NSInteger i=self.duration.selectedSegmentIndex;if(i<0||i>=(NSInteger)self.durations.count)return;[self useMinutes:self.durations[i].integerValue];}
- (void)confirmReset{__weak typeof(self) w=self;TIOConfirm(self,TIOText(@"common.ui.focus.reset.title"),TIOText(@"common.ui.focus.reset.message"),TIOText(@"common.ui.focus.reset.action"),YES,^{[w reset];});}
- (void)reset{if(self.eyeMode){[TFFocusBridge.shared perform:TF_STOP seconds:0 phase:0];[self refresh];return;}[self.prefs setDouble:0 forKey:@"end"];[self.prefs setDouble:[self.prefs integerForKey:@"minutes"]*60 forKey:@"remaining"];[self refresh];}
- (void)changeTarget{[TFFocusBridge.shared cancelStart];[self.prefs setBool:self.eyeMode forKey:@"eyeMode"];if(self.eyeMode)[TFFocusBridge.shared query];[self refresh];}
- (void)peek{TFFocusBridge *b=TFFocusBridge.shared;[b cancelStart];if(b.ready&&[b.snapshot[@"sid"]unsignedIntValue])[b perform:TF_PEEK seconds:0 phase:0];else[b query];[self refresh];}
- (void)more{if(self.eyeMode)[TFFocusBridge.shared cancelStart];__weak typeof(self) w=self;NSArray *rest=@[@{@"sec":@300,@"phase":@1},@{@"sec":@900,@"phase":@2},@{@"sec":@30,@"phase":@0}];NSMutableArray *options=[NSMutableArray arrayWithObject:TIOText(@"common.ui.focus.more.custom")];if(self.eyeMode)[options addObjectsFromArray:@[TIOText(@"common.ui.focus.more.short"),TIOText(@"common.ui.focus.more.long"),TIOText(@"common.ui.focus.more.test")]];TIOChoose(self,TIOText(@"common.ui.focus.more.title"),TIOText(@"common.ui.focus.more.message"),options,-1,nil,^(NSInteger index){if(index==0){[w customDuration];return;}if(index<1||index>3)return;NSDictionary *p=rest[index-1];[TFFocusBridge.shared perform:TF_START seconds:[p[@"sec"]unsignedIntValue] phase:[p[@"phase"]unsignedIntValue]];[w refresh];});}
/* Focus duration is a form: a length outside 5 to 120 minutes is refused with the reason under the field and what was typed stays.
 * A saved length becomes the custom duration choice; a running or paused session keeps its time left (useMinutes:). */
- (TIOKitFormController *)minutesForm{
 TIOKitFormField *field=[TIOKitFormField fieldWithKey:@"minutes" label:TIOText(@"focus.minutes.label") text:[NSString stringWithFormat:@"%ld",(long)[self.prefs integerForKey:@"minutes"]]];field.keyboardType=UIKeyboardTypeNumberPad;field.literal=YES;
 NSString *range=TIOText(@"focus.minutes.range");__weak typeof(self) w=self;
 TIOKitFormSection *section=[TIOKitFormSection sectionWithHeader:nil footer:TIOText(@"focus.minutes.footer") items:@[[TIOKitFormItem itemWithField:field]]];
 return [[TIOKitFormController alloc]initWithTitle:TIOText(@"专注时长") sections:@[section] save:^(NSDictionary<NSString *,NSString *> *values,void(^done)(NSDictionary<NSString *,NSString *> *)){
  NSInteger n=TIOFocusMinutes(values[@"minutes"]);if(!n){done(@{@"minutes":range});return;}
  TIOFocus *s=w;[s useMinutes:n];done(nil);if(s.navigationController)[s.navigationController popToViewController:s animated:YES];
 }];
}
- (void)customDuration{[self.navigationController pushViewController:[self minutesForm] animated:YES];}
/* The phone's own timer, also while the glasses' one is selected: a running or paused session keeps the time it has left, and
 * the new length starts with the next session. Only with no session (the clock at the old length, or a round finished) is the
 * new length what is left at once. A paused session is any other time left (see showReset:), so it is told apart before the
 * length changes. The glasses are sent nothing. */
- (void)useMinutes:(NSInteger)n{
 if(self.eyeMode)[TFFocusBridge.shared cancelStart];
 BOOL session=[self.prefs doubleForKey:@"end"]>0||[self pausedSession];
 [self.prefs setInteger:n forKey:@"minutes"];if(![@[@15,@25,@45] containsObject:@(n)])[self.prefs setInteger:n forKey:@"custom"];[self syncDurations];if(!session){[self.prefs setDouble:0 forKey:@"end"];[self.prefs setDouble:n*60 forKey:@"remaining"];}[self refresh];
}
- (BOOL)pausedSession{double left=[self.prefs doubleForKey:@"remaining"];return [self.prefs doubleForKey:@"end"]<=0&&left>0&&left!=[self.prefs integerForKey:@"minutes"]*60;}
- (void)viewWillAppear:(BOOL)a{[super viewWillAppear:a];if(self.eyeMode)[TFFocusBridge.shared query];[self refresh];[self.ticker invalidate];__weak typeof(self) w=self;self.ticker=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){[w refresh];}];}
#if TIO_UI_PREVIEW
- (void)viewDidAppear:(BOOL)a{[super viewDidAppear:a];void(^action)(TIOFocus *)=self.previewAction;self.previewAction=nil;if(action)action(self);}
#endif
- (void)viewDidDisappear:(BOOL)a{[super viewDidDisappear:a];if(self.eyeMode)[TFFocusBridge.shared cancelStart];[self.ticker invalidate];self.ticker=nil;}
@end
#if TIO_UI_PREVIEW
/* Canned states on a store of their own, so the real timer's store and every other screen stay as they are. custom: 40 minutes
 * typed before and a session paused at 30:00; minutes: Focus duration opened, 200 typed and saved; shortened: a 25 minute session
 * running at 24:00, the length set to 15 through the form (which leaves a running timer alone), then paused; paused: custom's
 * session paused at 30:00, then 15 typed into Focus duration and saved, which keeps the paused session. */
UIViewController *TIOFocusPreviewController(NSString *fixture){
 BOOL paused=[fixture isEqual:@"paused"],custom=[fixture isEqual:@"custom"]||paused,shortened=[fixture isEqual:@"shortened"];if(!custom&&!shortened&&![fixture isEqual:@"minutes"])return nil;
 NSUserDefaults *prefs=[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.preview.focus"];
 [prefs setInteger:custom?40:25 forKey:@"minutes"];[prefs setInteger:custom?40:0 forKey:@"custom"];[prefs setDouble:custom?30*60:25*60 forKey:@"remaining"];[prefs setDouble:0 forKey:@"end"];[prefs setBool:NO forKey:@"eyeMode"];
 TIOFocus *page=[TIOFocus new];page.prefs=prefs;
 /* Pushed over a stand-in for Home, as the Focus timer tile pushes it. */
 UIViewController *home=[UIViewController new];home.title=TIOText(@"hub.title");home.view.backgroundColor=TIODesignColor(TIODesignColorBg);
 UINavigationController *hub=TIOCreateTurboHub(home);[hub pushViewController:page animated:NO];
 if(shortened)page.previewAction=^(TIOFocus *p){[p.prefs setDouble:NSDate.date.timeIntervalSince1970+24*60 forKey:@"end"];[p useMinutes:15];[p toggleTimer];};
 else if(!custom||paused)page.previewAction=^(TIOFocus *p){
  TIOKitFormController *form=[p minutesForm];[p.navigationController pushViewController:form animated:NO];[form.model setText:paused?@"15":@"200" forKey:@"minutes"];[form reloadForm];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
   for(UIBarButtonItem *item in form.navigationItem.rightBarButtonItems)if([item.accessibilityIdentifier isEqual:@"kit-form-save"])[UIApplication.sharedApplication sendAction:item.action to:item.target from:item forEvent:nil];
  });
 };
 return hub;
}
#endif
