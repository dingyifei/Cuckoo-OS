// The refresh state of the recovery backup (flag bits 10 to 12) on the phone: what a session makes of an answer, and when the
// line about the copy after the last update may stand on the page.
#import "TDPhoneRun.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#include "backup_word.h"
#include <assert.h>
#define OK(...) assert((__VA_ARGS__))
#define LIST (TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME)
static const TDBackupWord Whole={.flags=LIST,.items=7,.members=7,.present=7,.bytes=13115972u,.free_kib=5000,.total_kib=18432,.ms=40};
static const TDBackupWord Absent={.flags=TD_BK_VOLUME,.free_kib=18000,.total_kib=18432,.ms=3};
static TDCommand Sent;
static NSString *Peer;
static NSTimeInterval Now=100;   // the session's clock
static TDRuntimeSession *Session(void){
 Peer=@"one";
 return [[TDRuntimeSession alloc]initWithPeer:^{return Peer;} allowed:^BOOL{return YES;} clock:^{return Now;} send:^BOOL(TDCommand q){Sent=q;return YES;}];
}
// A status answer whose word carries the state as these bits, whether or not it fits: the wire is patched after encoding.
static NSData *Answer(const TDBackupWord *word,unsigned state){
 TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=Sent.session,.sequence=Sent.sequence,.caps=word?TD_CAPS_SENT:TD_CAPS_TMG24,.detent=TK_DETENT_DEFAULT};
 if(word){s.extension_valid=TD_EXT_BACKUP;s.backup=*word;}
 uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w));
 if(word){uint32_t f=word->flags|state<<TD_BK_REFRESH_SHIFT;for(unsigned i=0;i<4;i++)w[232+i]=(uint8_t)(f>>(8*i));uint32_t c=td_crc(w,252);for(unsigned i=0;i<4;i++)w[252+i]=(uint8_t)(c>>(8*i));}
 return [NSData dataWithBytes:w length:sizeof w];
}
static void States(void){@autoreleasepool{
 const struct {const TDBackupWord *word;unsigned state;__unsafe_unretained NSString *headline;__unsafe_unretained NSString *look;int refresh;} rows[]={
  {&Whole,0,@"backup.verdict.complete",@"unknown",0},{&Whole,1,@"backup.verdict.running",@"running",1},{&Whole,2,@"backup.verdict.verified",@"verified",2},
  {&Whole,3,@"backup.verdict.previous",@"previous",3},{&Whole,4,@"backup.verdict.notComplete",@"incomplete",4},{&Whole,5,@"backup.verdict.stalled",@"stalled",5},
  {&Whole,6,@"backup.verdict.cannotTell",@"unknown",6},{&Whole,7,@"backup.verdict.cannotTell",@"unknown",7},
  // Without a file list: expected while the glasses renew the backup, a missing backup otherwise. "Verified" is then a contradiction.
  {&Absent,0,@"backup.verdict.missing",@"incomplete",0},{&Absent,1,@"backup.verdict.running",@"running",1},{&Absent,5,@"backup.verdict.stalled",@"stalled",5},
  {&Absent,2,@"backup.verdict.missing",@"incomplete",7},{&Absent,3,@"backup.verdict.missing",@"incomplete",3},
  {NULL,0,@"backup.verdict.cannotTell",@"unknown",-1}}; // glasses that report no backup
 for(unsigned i=0;i<sizeof rows/sizeof *rows;i++){
  TDRuntimeSession *r=Session();assert(r.backupRefresh==-1&&!r.backupLook);
  assert([r query]&&r.backupRefresh==-1&&!r.backupLook&&[r receive:Answer(rows[i].word,rows[i].state) device:@"one"]);
  NSDictionary *b=r.status[@"backup"];
  if(![TDBackupHeadline(b) isEqual:rows[i].headline]||![b[@"look"] isEqual:rows[i].look]||r.backupRefresh!=rows[i].refresh||![r.backupLook isEqual:rows[i].look]){fprintf(stderr,"row %u: %s\n",i,b.description.UTF8String);abort();}
  assert([r.status[@"sample"][@"caps"]unsignedIntValue]==(rows[i].word?TD_CAPS_SENT:TD_CAPS_TMG24)); // a strange state takes nothing else of the status with it
  // The state belongs to its answer: a link change leaves only "older" and the time, other glasses nothing.
  if(i%2){[r linkChanged:YES];b=r.status[@"backup"];assert(rows[i].word?b.count==2&&[b[@"older"]boolValue]:!b.count);}
  else{Peer=@"two";assert(![r.status[@"backup"]count]);}
  assert(r.backupRefresh==-1&&!r.backupLook);
 }
 // A refusal (locked, folded, an update) is no answer about the backup.
 TDRuntimeSession *r=Session();assert([r query]&&[r receive:Answer(&Whole,2) device:@"one"]&&[r.backupLook isEqual:@"verified"]&&[r query]);
 TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=Sent.session,.sequence=Sent.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT,.calibration_result=TK_BLOCKED};uint8_t w[TD_WIRE_BYTES];
 assert(td_encode(&s,w,sizeof w)&&[r receive:[NSData dataWithBytes:w length:sizeof w] device:@"one"]&&[r.status[@"state"]isEqual:@"blocked"]&&!r.backupLook&&r.backupRefresh==-1);
}}
// "Copy after the last update: Done" is true only where such a copy is made: not on 1.0.7.22, and not beside a refresh state.
static void CopyLine(void){@autoreleasepool{
 const TIOGlassesSystem systems[]={TIOGlassesSystemUnknown,TIOGlassesSystemOld,TIOGlassesSystem10722};const uint32_t copies[]={0,TD_BK_ADOPT_OWED,TD_BK_ADOPTING};
 for(unsigned state=0;state<8;state++)for(unsigned s=0;s<3;s++)for(unsigned f=0;f<3;f++){
  BOOL shown=TDBackupShowsCopy(@{@"reported":@YES,@"refresh":@(state),@"flags":@(LIST|copies[f]|state<<TD_BK_REFRESH_SHIFT)},systems[s]);
  assert(shown==(state==0&&(systems[s]==TIOGlassesSystemOld||(systems[s]==TIOGlassesSystemUnknown&&f))));
 }
 for(NSDictionary *none in @[@{},@{@"asking":@YES},@{@"older":@YES,@"read_at":NSDate.date},@{@"reported":@NO}])for(unsigned s=0;s<3;s++)assert(TDBackupShowsCopy(none,systems[s])==(systems[s]==TIOGlassesSystemOld));
 // Through a session: what the page has in its hands.
 for(unsigned state=0;state<2;state++){
  TDRuntimeSession *r=Session();assert([r query]&&[r receive:Answer(&Whole,state) device:@"one"]);NSDictionary *b=r.status[@"backup"];
  assert(TDBackupShowsCopy(b,TIOGlassesSystemOld)==!state&&!TDBackupShowsCopy(b,TIOGlassesSystemUnknown)&&!TDBackupShowsCopy(b,TIOGlassesSystem10722));
 }
}}
// The page follows the rule: its rows come from TDBackupShowsCopy, and the copy line's title stands only in the cell of that row.
static NSUInteger Count(NSString *text,NSString *part){return [text componentsSeparatedByString:part].count-1;}
static void Page(NSString *root){
 NSString *page=[NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:@"TDPhoneUI.m"] encoding:NSUTF8StringEncoding error:nil];assert(page);
 assert(Count(page,@"TDBackupShowsCopy(self.backupShown,self.system)")==1&&Count(page,@"if(row!=TDBackupRowAdopt||copy)[rows addObject:@(row)];")==1);
 assert(Count(page,@"section==TDSectionBackup?[self countBackupRows]:")==1&&Count(page,@"NSInteger row=self.backupRows[p.row].integerValue;")==1);
 assert(Count(page,@"@\"backup.adopt\"")==1&&Count(page,@"else if(row==TDBackupRowAdopt){c.textLabel.text=TIOText(@\"backup.adopt\");")==1&&!Count(page,@"p.row==TDBackupRow"));
 // The (i) says that this page compares no contents, so it also says what the glasses' own "Backup complete" means.
 assert(Count(page,@"if(self.infoSystem!=TIOGlassesSystemOld)info=")==1&&Count(page,@"TIOText(@\"backup.info.compared\")")==1);
 // Each reason a state brings has its own sentence, not the one for "something could not be checked".
 for(NSString *reason in @[@"VERIFIED",@"OLDER",@"NOT_COMPLETE",@"NOT_KNOWN",@"REFUSED"])assert(Count(page,[NSString stringWithFormat:@"case TD_BKR_%@:return TIOText(",reason])==1);
 // Running and stalled: wait, until the session says the 8 minutes are over; then the text of "not complete".
 assert(Count(page,@"case TD_BKR_RUNNING:case TD_BKR_STALLED:return TIOText([b[@\"overdue\"]boolValue]?@\"backup.reason.notComplete\":@\"backup.reason.running\");")==1&&!Count(page,@"backup.reason.stalled"));
 // C41: running out of time has its own sentence, with the count once the list was read.
 assert(Count(page,@"case TD_BKR_TIME:return [b[@\"members\"]unsignedIntValue]?RuntimeFormat(/*i18n:id*/@\"backup.reason.time\",[b[@\"present\"]unsignedIntValue],[b[@\"members\"]unsignedIntValue]):TIOText(@\"backup.reason.timeList\");")==1);
 // C41 P5: the repeat runs on the page's 1 s timer only, asks only through query, and closing the page ends it.
 assert(Count(page,@"[weak stepRepeat];[weak refresh];")==1&&Count(page,@"[self stepRepeat]")==0&&Count(page,@"[self.timer invalidate];self.timer=nil;[self endRepeat];")==1);
 assert(Count(page,@"td_backup_repeat_go(&_repeat,self.repeats&&self.timer!=nil,link,updating)&&[self.runtime query]")==1&&Count(page,@"td_backup_repeat_go(")==1);
}
// Every headline and sentence of a state is there in both languages, and no two states read the same.
static void Texts(void){@autoreleasepool{
 NSArray<NSArray<NSString *> *> *sets=@[
  @[@"backup.verdict.complete",@"backup.verdict.verified",@"backup.verdict.running",@"backup.verdict.stalled",@"backup.verdict.previous",@"backup.verdict.notComplete",@"backup.verdict.cannotTell",@"backup.verdict.incomplete",@"backup.verdict.missing"],
  @[@"backup.reason.none",@"backup.reason.none.any",@"backup.reason.verified",@"backup.reason.running",@"backup.reason.previous",@"backup.reason.notComplete",@"backup.reason.notKnown",@"backup.reason.refused",@"backup.reason.unsure",@"backup.reason.time",@"backup.reason.timeList",@"backup.reason.checking"],
  @[@"backup.footer",@"backup.footer.refresh"]];
 for(NSString *lang in @[TIOLangEnglish,TIOLangChinese])for(NSArray<NSString *> *keys in sets){
  NSMutableSet *texts=[NSMutableSet new];for(NSString *key in keys){NSString *text=TIOTextForLanguage(key,lang);assert(text.length&&![text isEqual:key]);[texts addObject:text];}
  assert(texts.count==keys.count);
 }
 // The (i) names the headline as the page shows it.
 for(NSString *lang in @[TIOLangEnglish,TIOLangChinese])assert([TIOTextForLanguage(@"backup.info.compared",lang)hasPrefix:[TIOTextForLanguage(@"backup.verdict.verified",lang)stringByAppendingString:@"\n"]]);
 // The 8-minute rule's two texts, as ruled, and the restart text names the headline it waits for word for word.
 OK([TIOTextForLanguage(@"backup.reason.running",TIOLangEnglish) isEqual:@"Wait for the recovery backup to finish. This can take up to 8 minutes."]&&[TIOTextForLanguage(@"backup.reason.running",TIOLangChinese) isEqual:@"请等待恢复备份完成，最多可能需要 8 分钟。"]);
 OK([TIOTextForLanguage(@"backup.reason.notComplete",TIOLangEnglish) isEqual:[NSString stringWithFormat:@"Don't start a firmware update. Restart the glasses once and wait 8 minutes. If it still doesn't say \"%@\", don't restart again; tell us.",TIOTextForLanguage(@"backup.verdict.verified",TIOLangEnglish)]]);
 OK([TIOTextForLanguage(@"backup.reason.notComplete",TIOLangChinese) isEqual:[NSString stringWithFormat:@"请不要开始固件更新。请重启眼镜一次，等待 8 分钟。如果仍未显示“%@”，请不要再次重启，并告诉我们。",TIOTextForLanguage(@"backup.verdict.verified",TIOLangChinese)]]);
 OK([TIOTextForLanguage(@"ota.look.running",TIOLangEnglish) isEqual:TIOTextForLanguage(@"backup.reason.running",TIOLangEnglish)]);
 for(NSString *lang in @[TIOLangEnglish,TIOLangChinese])for(NSString *key in @[@"backup.reason.running",@"backup.reason.notComplete",@"ota.look.running"])assert(![TIOTextForLanguage(key,lang) containsString:@"5"]);
}}
// The 8-minute rule (TDBackupWaitSeconds): "overdue" in the answer of a session, on its clock, and which text the page takes from it.
static NSString *Reason(NSDictionary *b){unsigned r=[b[@"reason"]unsignedIntValue];return r==TD_BKR_NOT_COMPLETE||((r==TD_BKR_RUNNING||r==TD_BKR_STALLED)&&[b[@"overdue"]boolValue])?@"backup.reason.notComplete":r==TD_BKR_RUNNING||r==TD_BKR_STALLED?@"backup.reason.running":@"other";}
static NSDictionary *Ask(TDRuntimeSession *r,unsigned state){assert([r query]&&[r receive:Answer(&Whole,state) device:@"one"]);return r.status[@"backup"];}
static void Wait(void){@autoreleasepool{
 OK(TDBackupWaitSeconds==480);
 for(unsigned first=1;first<=5;first+=4){   // running, stalled
  Now=1000;TDRuntimeSession *r=Session();NSDictionary *b=Ask(r,first);OK([b[@"overdue"]isEqual:@NO]&&[Reason(b) isEqual:@"backup.reason.running"]);
  // The page redraws every second and asks the status again; no new answer is needed for the time to pass.
  Now=1000+479;OK([Reason(r.status[@"backup"]) isEqual:@"backup.reason.running"]);Now=1000+479.999;OK([r.status[@"backup"][@"overdue"]isEqual:@NO]);
  Now=1000+480;OK([Reason(r.status[@"backup"]) isEqual:@"backup.reason.notComplete"]);
  // Answers that go on running or stalling keep the first time, either way round.
  Now=1000+300;r=Session();Ask(r,first);Now+=200;b=Ask(r,first==1?5:1);OK([Reason(b) isEqual:@"backup.reason.running"]);Now+=280;OK([Reason(r.status[@"backup"]) isEqual:@"backup.reason.notComplete"]);
  b=Ask(r,first);OK([Reason(b) isEqual:@"backup.reason.notComplete"]);
  // An answer that is neither, then running again: the wait starts anew.
  b=Ask(r,2);OK(!b[@"overdue"]&&[Reason(b) isEqual:@"other"]);b=Ask(r,first);OK([b[@"overdue"]isEqual:@NO]);Now+=479;OK([Reason(r.status[@"backup"]) isEqual:@"backup.reason.running"]);
  Now+=1;OK([Reason(r.status[@"backup"]) isEqual:@"backup.reason.notComplete"]);
  // A reconnect, down or up: the old answer is no longer current, and the next one waits anew.
  for(unsigned down=0;down<2;down++){[r linkChanged:down];OK(![r.status[@"backup"][@"overdue"]boolValue]&&![r.status[@"backup"][@"reason"]boolValue]);b=Ask(r,first);OK([b[@"overdue"]isEqual:@NO]);Now+=480;OK([Reason(r.status[@"backup"]) isEqual:@"backup.reason.notComplete"]);}
  // Other glasses: the same.
  Peer=@"two";[r invalidate];Peer=@"one";[r invalidate];b=Ask(r,first);OK([b[@"overdue"]isEqual:@NO]);
 }
 // "Not complete" says so at once, and stays so; firmware without a refresh state (state 0) and the other states carry no "overdue".
 Now=5000;TDRuntimeSession *r=Session();NSDictionary *b=Ask(r,4);OK(!b[@"overdue"]&&[Reason(b) isEqual:@"backup.reason.notComplete"]);Now+=10000;OK([Reason(r.status[@"backup"]) isEqual:@"backup.reason.notComplete"]);
 for(unsigned state=0;state<8;state++)if(state!=1&&state!=5){r=Session();b=Ask(r,state);Now+=1000;b=r.status[@"backup"];OK(!b[@"overdue"]);}
 r=Session();b=Ask(r,0);OK([b[@"reason"]unsignedIntValue]!=TD_BKR_RUNNING&&[b[@"reason"]unsignedIntValue]!=TD_BKR_STALLED&&[b[@"reason"]unsignedIntValue]!=TD_BKR_NOT_COMPLETE);
 // A refusal (locked) is no answer about the backup and leaves the time: still overdue after it.
 Now=9000;r=Session();Ask(r,1);Now+=480;OK([r query]);
 TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=Sent.session,.sequence=Sent.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT,.calibration_result=TK_BLOCKED};uint8_t w[TD_WIRE_BYTES];
 OK(td_encode(&s,w,sizeof w)&&[r receive:[NSData dataWithBytes:w length:sizeof w] device:@"one"]);b=Ask(r,1);OK([Reason(b) isEqual:@"backup.reason.notComplete"]);
}}
int main(int argc,char **argv){@autoreleasepool{
 assert(argc==2);
 States();CopyLine();Page(@(argv[1]));Texts();Wait();
 puts("BackupRefresh PASS: headline, word for the wizard and state from an answer that counts now; the copy line never on 1.0.7.22");
}return 0;}
