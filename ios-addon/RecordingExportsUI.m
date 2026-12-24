#if TIO_APPLE_AI
#import "RecordingTranscribe.h"
#import "AppleAICore.h"
#endif
#import <UIKit/UIKit.h>
#import "TIOLanguage.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#import "TIOKit.h"
#import "RecordingExports.h"
#import "RecordingText.h"
#import "AlwaysOnAudio.h"
#import "RecordingsUI.h"

/* What Home's Recordings tile opens: one page with the segments Audio, Text and Lifelog, in place of the Recording and text
 * sharing, Transcript cleanup, Saved text and Saved audio pages. The files it lists, the copies it shares, the guards before
 * a share and the Lifelog audio switch are theirs, unchanged. Each segment reads its own list when it is shown, as each of
 * those pages did when it opened, so the Lifelog state is asked for only on the Lifelog segment, and always when it shows. */
enum {SegmentAudio,SegmentText,SegmentLifelog};
@interface TIORecordingsPanel:UITableViewController<UIDocumentPickerDelegate>
@property(nonatomic) NSInteger segment;
@property(nonatomic,copy) NSArray<NSDictionary *> *audio,*saved;   // the prepared audio files; the saved Lifelog audio
@property(nonatomic,copy) NSDictionary *lifelog;                    // the RayNeo app's Lifelog audio state; nil when unavailable
@property(nonatomic) BOOL busy;
@property(nonatomic) NSMutableIndexSet *loaded;                     // the segments whose list was read
// Where the lists and the Lifelog state come from; the preview passes canned ones (PreviewFixtures.m).
@property(nonatomic,copy) NSArray<NSDictionary *> *(^audioFiles)(void);
@property(nonatomic,copy) NSArray<NSDictionary *> *(^savedFiles)(void);
@property(nonatomic,copy) NSDictionary *(^lifelogStatus)(void);
@property(nonatomic) UISegmentedControl *segments;
@property(nonatomic) UIView *choice;
@property(nonatomic) UIStackView *top;
@property(nonatomic) NSMutableDictionary<NSNumber *,UIView *> *empties;
#if TIO_APPLE_AI
@property(nonatomic) TIORecordingTranscriber *transcriber;
#endif
@end

static NSURL *Home(void){return [NSURL fileURLWithPath:NSHomeDirectory()];}
static NSString *Stamp(NSDate *date,NSString *format){NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=format;return [f stringFromDate:date]?:@"";}
static NSString *Bytes(NSNumber *bytes){return [NSByteCountFormatter stringFromByteCount:bytes.longLongValue countStyle:NSByteCountFormatterCountStyleFile];}
// A table header or footer whose content keeps to the table's margins, like the groups under it.
static UIView *Box(UIView *content,CGFloat top,CGFloat below){
    UIView *box=[UIView new];box.preservesSuperviewLayoutMargins=YES;box.directionalLayoutMargins=NSDirectionalEdgeInsetsZero;
    content.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:content];
    NSLayoutConstraint *bottom=[content.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-below];bottom.priority=UILayoutPriorityRequired-1;
    [NSLayoutConstraint activateConstraints:@[[content.topAnchor constraintEqualToAnchor:box.topAnchor constant:top],bottom,
        [content.leadingAnchor constraintEqualToAnchor:box.layoutMarginsGuide.leadingAnchor],[content.trailingAnchor constraintEqualToAnchor:box.layoutMarginsGuide.trailingAnchor]]];
    return box;
}

@implementation TIORecordingsPanel
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"hub.row.recordings");TIOStyleResearchTable(self);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{TIOClearOldShareCopies(Home());});
    self.loaded=[NSMutableIndexSet new];self.empties=[NSMutableDictionary new];
    if(!self.audioFiles)self.audioFiles=^NSArray *{return TIOPreparedAudioFiles(Home());};
    if(!self.savedFiles)self.savedFiles=^NSArray *{return TIOAOAudioFiles(Home());};
    if(!self.lifelogStatus)self.lifelogStatus=^NSDictionary *{return TIOAOStatus();};
    self.segments=[[UISegmentedControl alloc]initWithItems:@[TIOText(@"recordings.segment.audio"),TIOText(@"recordings.segment.text"),TIOText(@"recordings.segment.lifelog")]];
    self.segments.selectedSegmentIndex=self.segment;self.segments.accessibilityIdentifier=@"rec-segments";
    [self.segments addTarget:self action:@selector(picked:) forControlEvents:UIControlEventValueChanged];
    self.choice=TIODesignSegmentedChoice(self.segments,TIOText(@"hub.row.recordings"));
    self.top=[[UIStackView alloc]initWithArrangedSubviews:@[self.choice]];self.top.axis=UILayoutConstraintAxisVertical;
    self.tableView.tableHeaderView=Box(self.top,TIOSpace2,TIOSpace4);
    // The lists change outside this page (a share in the RayNeo app, a Lifelog session): pull down to read them again.
    self.refreshControl=[UIRefreshControl new];[self.refreshControl addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
    NSString *info=TIOText(@"recordings.info.body");
    TIOAttachInfo(self,TIOText(@"hub.row.recordings"),[NSString stringWithFormat:info,TIOText(@"hub.row.capture"),TIOText(@"recordings.lifelog.save")]);
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refresh];}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];[self fit];}
- (void)setSegment:(NSInteger)segment{_segment=MAX(SegmentAudio,MIN(SegmentLifelog,segment));if(!self.isViewLoaded)return;self.segments.selectedSegmentIndex=_segment;[self refresh];}
- (void)picked:(UISegmentedControl *)control{self.segment=control.selectedSegmentIndex;}
- (void)refresh{
    NSInteger segment=self.segment;BOOL lifelog=segment==SegmentLifelog;
    // The Lifelog state is read even while a share or a list read runs: unread, the switch row would say "Not on this version".
    if(lifelog){
        BOOL had=self.lifelog!=nil;self.lifelog=self.lifelogStatus();
        if(had!=(self.lifelog!=nil))[self.empties removeObjectForKey:@(SegmentLifelog)];   // its sentence depends on it
    }
    if(self.busy||segment==SegmentText){[self render];return;}
    NSArray *(^list)(void)=lifelog?self.savedFiles:self.audioFiles;self.busy=YES;[self render];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSArray *rows=list();dispatch_async(dispatch_get_main_queue(),^{
        if(lifelog)self.saved=rows;else self.audio=rows;[self.loaded addIndex:segment];[self idle];});});
}
// A share, an import or a list read has ended: a segment picked meanwhile reads its own list now.
- (void)idle{self.busy=NO;if(self.segment!=SegmentText&&![self.loaded containsIndex:self.segment])[self refresh];else [self render];}

#pragma mark Layout
// An empty list says what to do: under the segments for Audio and Text, under the switch for Lifelog's saved audio.
- (UIView *)emptyFor:(NSInteger)segment{
    UIView *view=self.empties[@(segment)];if(view)return view;__weak typeof(self) weak=self;
    if(segment==SegmentAudio)view=TIODesignEmptyState(@"waveform",TIOText(@"recordings.audio.empty.title"),TIOText(@"recordings.audio.empty.detail"),nil,nil);
    else if(segment==SegmentText)view=TIODesignEmptyState(@"doc.text",TIOText(@"recordings.text.empty.title"),TIOText(@"recordings.text.empty.detail"),TIOText(@"recordings.text.import"),^{[weak importText];});
    else{
        // With no Lifelog in this version the switch above is off for good, so the empty list does not ask to turn it on.
        NSString *format=TIOText(@"recordings.lifelog.empty.detail"),*detail=self.lifelog?[NSString stringWithFormat:format,TIOText(@"recordings.lifelog.save")]:TIOText(@"recordings.lifelog.empty.unavailable");
        view=TIODesignEmptyState(@"waveform",TIOText(@"recordings.lifelog.empty.title"),detail,nil,nil);
    }
    // Named for the preview's checks: the title, the sentence and the action.
    NSArray *names=@[@"rec-empty-title",@"rec-empty-detail"];NSUInteger label=0;
    for(UIView *v in [view isKindOfClass:UIStackView.class]?((UIStackView *)view).arrangedSubviews:@[]){
        if([v isKindOfClass:UILabel.class]&&label<names.count)v.accessibilityIdentifier=names[label++];
        else if([v isKindOfClass:UIButton.class])v.accessibilityIdentifier=@"rec-empty-action";
    }
    self.empties[@(segment)]=view;return view;
}
- (void)render{
    if(!self.busy)[self.refreshControl endRefreshing];
    NSInteger segment=self.segment;BOOL read=[self.loaded containsIndex:segment];
    BOOL empty=segment==SegmentText||(read&&!(segment==SegmentAudio?self.audio:self.saved).count);
    UIView *view=empty?[self emptyFor:segment]:nil,*header=segment==SegmentLifelog?nil:view;
    for(UIView *v in [self.top.arrangedSubviews copy])if(v!=self.choice&&v!=header){[self.top removeArrangedSubview:v];[v removeFromSuperview];}
    if(header&&header.superview!=self.top){[self.top addArrangedSubview:header];[self.top setCustomSpacing:TIOSpace8 afterView:self.choice];}
    self.tableView.tableFooterView=segment==SegmentLifelog&&view?Box(view,0,TIOSpace2):nil;
    [self.tableView reloadData];[self fit];
}
- (void)fit{
    CGFloat width=self.tableView.bounds.size.width;if(width<=0)return;
    for(UIView *view in @[self.tableView.tableHeaderView?:NSNull.null,self.tableView.tableFooterView?:NSNull.null]){
        if(![view isKindOfClass:UIView.class])continue;
        CGSize size=[view systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        if(fabs(view.frame.size.height-size.height)<=.5&&fabs(view.frame.size.width-width)<=.5)continue;
        view.frame=CGRectMake(0,0,width,size.height);
        if(view==self.tableView.tableHeaderView)self.tableView.tableHeaderView=view;else self.tableView.tableFooterView=view;
    }
}

#pragma mark Table
// Audio: the prepared files. Lifelog: the saved text, the audio switch, the saved audio. Text has no list of its own.
- (NSArray<NSString *> *)groups{
    if(self.segment==SegmentAudio)return self.audio.count?@[@"audio"]:@[];
    if(self.segment==SegmentText)return @[];
    return self.saved.count?@[@"text",@"save",@"saved"]:@[@"text",@"save"];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return self.groups.count;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{NSString *g=self.groups[s];return [g isEqual:@"audio"]?self.audio.count:[g isEqual:@"saved"]?self.saved.count:1;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{NSString *g=self.groups[s];
    return [g isEqual:@"text"]?TIOText(@"recordings.segment.text"):[g isEqual:@"save"]?TIOText(@"recordings.segment.audio"):[g isEqual:@"saved"]?TIOText(@"recordings.lifelog.saved"):nil;}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{NSString *g=self.groups[s];
    return [g isEqual:@"audio"]?TIOText(@"recordings.audio.footer"):[g isEqual:@"save"]&&self.lifelog?TIOText(@"recordings.lifelog.footer"):nil;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip{
    UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];NSString *g=self.groups[ip.section];
    if([g isEqual:@"audio"]){NSDictionary *r=self.audio[ip.row];TIOKitValueRow(c,r[@"name"],nil);TIOKitRowSetDetail(c,[NSString stringWithFormat:@"%@ · %@",Stamp(r[@"date"],@"MM-dd HH:mm"),Bytes(r[@"bytes"])]);c.accessibilityIdentifier=[NSString stringWithFormat:@"rec-audio-%ld",(long)ip.row];}
    else if([g isEqual:@"saved"]){NSDictionary *r=self.saved[ip.row];TIOKitValueRow(c,[NSString stringWithFormat:@"%@ · %@",r[@"kind"],Stamp(r[@"date"],@"MM-dd HH:mm:ss")],nil);TIOKitRowSetDetail(c,[NSString stringWithFormat:@"%@ · %@",[(NSURL *)r[@"url"] pathExtension],Bytes(r[@"bytes"])]);c.accessibilityIdentifier=[NSString stringWithFormat:@"rec-saved-%ld",(long)ip.row];}
    else if([g isEqual:@"text"]){TIOKitValueRow(c,TIOText(@"recordings.lifelog.text"),nil);c.accessibilityIdentifier=@"rec-lifelog-text";}
    else{
        // The RayNeo app's audio saving switch; without its controller (another app version) the row says so.
        NSString *title=TIOText(@"recordings.lifelog.save");c.accessibilityIdentifier=@"rec-lifelog-save";
        if(!self.lifelog){TIOKitUnavailableRow(c,title,TIOText(@"recordings.lifelog.unavailable"));return c;}
        __weak typeof(self) weak=self;__block __weak UISwitch *toggle=nil;
        toggle=TIOKitSwitchRow(c,title,[self.lifelog[@"dumpEnabled"] boolValue],^(BOOL on){[weak saveAudio:on toggle:toggle];});toggle.enabled=!self.busy;
        NSString *format=TIOText(@"recordings.lifelog.state");
        TIOKitRowSetDetail(c,[NSString stringWithFormat:format,TIOText([self.lifelog[@"alwaysOnRunning"] boolValue]?@"recordings.lifelog.running":@"recordings.lifelog.stopped"),self.lifelog[@"realtimePackets"]?:@0,self.lifelog[@"cachedPackets"]?:@0]);
    }
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip{[t deselectRowAtIndexPath:ip animated:YES];NSString *g=self.groups[ip.section];
    if([g isEqual:@"text"]){TIOChoose(self,TIOText(@"recordings.lifelog.text"),nil,@[TIOText(@"recordings.action.markdown"),TIOText(@"recordings.action.cleanup")],NSNotFound,nil,^(NSInteger index){if(index==0||index==1)TIOLifelogTextRun(self,index==1);});return;}
    if(self.busy)return;
    if([g isEqual:@"saved"]){[self shareSaved:ip.row];return;}
    if(![g isEqual:@"audio"]||ip.row>=(NSInteger)self.audio.count)return;NSURL *source=self.audio[ip.row][@"url"];
#if TIO_APPLE_AI
    [self audioActions:source];return;
#endif
    [self shareAudioAt:source];
}

#pragma mark Audio
- (void)showError:(NSString *)message{TIONotice(self,TIOText(@"common.ui.recordingExports.notice.title"),message);}
- (void)share:(NSURL *)file{UIActivityViewController *sheet=[[UIActivityViewController alloc]initWithActivityItems:@[file] applicationActivities:nil];
    // The copy goes once it was shared or the sheet was closed. Not when one way of sharing was cancelled, for the sheet may still be open, nor
    // after Copy, for it is pasted later: those go after a day (viewDidLoad).
    sheet.completionWithItemsHandler=^(UIActivityType type,BOOL completed,NSArray *items,NSError *error){if(!type||(completed&&![type isEqual:UIActivityTypeCopyToPasteboard]))TIORemoveShareCopy(Home(),file);};
    sheet.popoverPresentationController.sourceView=self.view;sheet.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,100,1,1);[self presentViewController:sheet animated:YES completion:nil];}
- (void)shareAudioAt:(NSURL *)source{self.busy=YES;dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSError *error=nil;NSURL *file=TIOAudioShareCopy(Home(),source,&error);dispatch_async(dispatch_get_main_queue(),^{[self idle];if(file)[self share:file];else [self showError:error.localizedDescription];});});}
#if TIO_APPLE_AI
- (void)audioActions:(NSURL *)source{
    NSArray *titles=@[TIOText(@"apple.recording.share"),TIOText(@"apple.recording.auto"),TIOText(@"apple.recording.en"),TIOText(@"apple.recording.zh")];
    TIOChoose(self,TIOText(@"apple.recording.title"),nil,titles,NSNotFound,nil,^(NSInteger index){if(index==0)[self shareAudioAt:source];else if(index>0&&index<4)[self transcribe:source language:@[@"auto",@"en",@"zh"][index-1]];});
}
- (void)transcribe:(NSURL *)source language:(NSString *)language{
    self.busy=YES;self.transcriber=[TIORecordingTranscriber new];
    UIAlertController *progress=[UIAlertController alertControllerWithTitle:TIOText(@"apple.recording.progress") message:@"" preferredStyle:UIAlertControllerStyleAlert];
    [progress addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action){[self.transcriber cancel];}]];
    [self presentViewController:progress animated:YES completion:nil];__weak typeof(self) weak=self;
    [self.transcriber transcribeFile:source language:language progress:^(NSString *stage,double fraction){progress.message=[NSString stringWithFormat:@"%@ %.0f%%",stage,fraction*100];} completion:^(NSString *markdown,NSString *error){typeof(self) s=weak;if(!s)return;s.transcriber=nil;[s idle];
        // The transcript is a text item: the same two actions as an imported file.
        dispatch_block_t show=^{if(error){[s showError:error];return;}
            TIOChoose(s,TIOText(@"apple.recording.result"),markdown,@[TIOText(@"recordings.action.markdown"),TIOText(@"recordings.action.cleanup")],NSNotFound,nil,^(NSInteger index){if(index==0){NSError *fileError=nil;NSURL *file=TIOMarkdownShareFile(Home(),source.lastPathComponent.stringByDeletingPathExtension,markdown,&fileError);if(file)[s share:file];else [s showError:fileError.localizedDescription];}
                else if(index==1)[s.navigationController pushViewController:TIORecordingCleanupController(markdown) animated:YES];
            });};
        if(progress.presentingViewController)[progress dismissViewControllerAnimated:YES completion:show];else show();
    }];
}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];if(self.isMovingFromParentViewController||self.navigationController.isBeingDismissed)[self.transcriber cancel];}
#endif

#pragma mark Text
- (void)importText{if(self.busy)return;UIDocumentPickerViewController *p=[[UIDocumentPickerViewController alloc]initWithDocumentTypes:@[@"public.plain-text",@"net.daringfireball.markdown"] inMode:UIDocumentPickerModeImport];p.delegate=self;p.allowsMultipleSelection=NO;[self presentViewController:p animated:YES completion:nil];}
- (void)documentPicker:(UIDocumentPickerViewController *)p didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls{NSURL *url=urls.firstObject;if(!url)return;self.busy=YES;dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSError *error=nil;NSNumber *size=nil;[url getResourceValue:&size forKey:NSURLFileSizeKey error:&error];NSString *text=nil;if(size&&size.unsignedLongLongValue<=8*1024*1024)text=[NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&error];dispatch_async(dispatch_get_main_queue(),^{[self idle];if(!text.length){[self showError:TIOText(@"只支持完整的 UTF-8 文本文件（不超过 8 MB / 200 万字符）。未读取官方历史全文。")];return;}[self textActions:text name:url.lastPathComponent.stringByDeletingPathExtension];});});}
// An imported file is a text item with two actions: a Markdown copy to share (as the import did before), or the cleanup
// editor, within the editor's own import limit.
- (void)textActions:(NSString *)text name:(NSString *)name{
    TIOChoose(self,name,nil,@[TIOText(@"recordings.action.markdown"),TIOText(@"recordings.action.cleanup")],NSNotFound,nil,^(NSInteger index){
        if(index==1){
            if([text lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>2*1024*1024||!TIORecordingTextChunks(text)){TIONotice(self,TIOText(@"common.ui.recordingText.notice.title"),TIOText(@"需要非空 UTF-8 TXT/MD，最多 30 万字符 / 2 MB；不会悄悄截断全文。"));return;}
            [self.navigationController pushViewController:TIORecordingCleanupController(text) animated:YES];return;
        }
        if(index!=0||self.busy)return;self.busy=YES;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSError *error=nil;NSURL *file=TIOMarkdownShareFile(Home(),name,text,&error);dispatch_async(dispatch_get_main_queue(),^{[self idle];if(file)[self share:file];else [self showError:TIOText(@"只支持完整的 UTF-8 文本文件（不超过 8 MB / 200 万字符）。未读取官方历史全文。")];});});
    });
}

#pragma mark Lifelog audio
- (void)message:(NSString *)text{TIONotice(self,TIOText(@"common.ui.alwaysOnAudio.notice.title"),text);}
- (void)saveAudio:(BOOL)requested toggle:(UISwitch *)toggle{toggle.on=[self.lifelog[@"dumpEnabled"] boolValue];if(!requested){BOOL ok=TIOAOSetAudioSaving(NO);[self refresh];if(!ok)[self message:TIOText(@"关闭未通过回读验证，请核对开关状态；没有删除音频。停止官方全天智记可停止新音频输入。")];return;}
    TIOConfirm(self,TIOText(@"common.ui.alwaysOnAudio.save.title"),TIOText(@"common.ui.alwaysOnAudio.save.message"),TIOText(@"common.ui.alwaysOnAudio.save.action"),NO,^{BOOL ok=TIOAOSetAudioSaving(YES);[self refresh];if(!ok)[self message:TIOText(@"设置未完全通过回读验证，请查看实际开关；可手动关闭。未启动智记。")];else [self message:TIOText(@"音频保存已开启。请用官方界面开启一次短智记，停止后回这里刷新。之前未保存的历史音频不会出现。")];});
}
- (void)shareSaved:(NSInteger)index{if(index>=(NSInteger)self.saved.count)return;NSDictionary *s=self.lifelogStatus();if(!s||[s[@"alwaysOnRunning"] boolValue]){[self message:TIOText(@"请先停止官方全天智记，等音频落盘后刷新再分享。")];return;}
    if([s[@"dumpEnabled"] boolValue]){[self message:TIOText(@"请先关闭上方音频保存开关，让官方写完文件尾，再刷新分享。不会删除原件。")];return;}
    NSURL *source=self.saved[index][@"url"];self.busy=YES;dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSError *error=nil;NSURL *copy=TIOAOAudioCopy(Home(),source,&error);dispatch_async(dispatch_get_main_queue(),^{[self idle];if(!copy){[self message:error.localizedDescription];return;}[self share:copy];});});
}
@end

UIViewController *TIORecordingsController(void){return [[TIORecordingsPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];}
void TIORecordingsCountAudio(void (^done)(NSUInteger count)){
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSUInteger count=TIOPreparedAudioFiles(Home()).count;dispatch_async(dispatch_get_main_queue(),^{if(done)done(count);});});
}
