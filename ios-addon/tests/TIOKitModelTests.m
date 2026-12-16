#import <Foundation/Foundation.h>
#import "TIOKitModel.h"
#import "TIOLanguage.h"
#include <assert.h>
/* Host test (no UIKit) of TIOKitModel: the words VoiceOver reads for the card, strips, tiles and setting rows, the
 * stepper's settle rule on an injected clock, the choice list and the form's state. */

static NSTimeInterval Now;

static void SpokenText(void){
 assert([TIOKitSpoken(@[@"RayNeo iO",@"",@"TMG20 · Unlocked",@"  "]) isEqual:@"RayNeo iO, TMG20, Unlocked"]);
 assert([TIOKitSpoken(@[]) isEqual:@""]);
 assert([TIOKitSpoken(@[@"Saved · tap to replace"]) isEqual:@"Saved, tap to replace"]);
}

static void Card(void){
 TIOKitGlassesInfo *info=[TIOKitGlassesInfo new];
 assert(info.leftPercent==TIOKitNoBattery&&info.rightPercent==TIOKitNoBattery&&!info.opens);
 info.name=@"RayNeo iO";info.detail=@"TMG20 · Unlocked";info.statusWord=@"Connected";
 // Without battery values nothing about the battery is read: the bars are absent, not empty.
 assert([info.spokenLabel isEqual:@"RayNeo iO, TMG20, Unlocked, Connected"]);
 info.leftPercent=80;info.rightPercent=79;info.statusLine=@"Charging · holds at 80%";
 assert([info.spokenLabel isEqual:@"RayNeo iO, TMG20, Unlocked, Connected, Left 80%, Right 79%, Charging, holds at 80%"]);
 info.rightPercent=TIOKitNoBattery;info.detail=nil;
 assert([info.spokenLabel isEqual:@"RayNeo iO, Connected, Left 80%, Charging, holds at 80%"]);
 assert(!TIOKitBatterySpoken(YES,-1)&&!TIOKitBatterySpoken(NO,101)&&[TIOKitBatterySpoken(NO,0) isEqual:@"Right 0%"]);
 // The gauges: a side not known is read with the reason its gauge shows, or left out without one.
 assert([TIOKitGaugesSpoken(84,79,nil,nil) isEqual:@"Left 84%, Right 79%"]);
 assert([TIOKitGaugesSpoken(84,TIOKitNoBattery,nil,@"No value") isEqual:@"Left 84%, Right, No value"]);
 assert([TIOKitGaugesSpoken(TIOKitNoBattery,TIOKitNoBattery,nil,nil) isEqual:@""]);
}

static void StripsAndTiles(void){
 assert([TIOKitStripSpoken(@"Navigating to Coit Tower",@"Turn left in 120 m · 11 min left") isEqual:@"Navigating to Coit Tower, Turn left in 120 m, 11 min left"]);
 assert([TIOKitStripSpoken(@"Focus timer",nil) isEqual:@"Focus timer"]);
 // The live look never stands alone: a live tile without a state says Running.
 assert([TIOKitTileState(nil,YES) isEqual:@"Running"]&&!TIOKitTileState(nil,NO)&&!TIOKitTileState(@"",NO));
 assert([TIOKitTileState(@"25 min",YES) isEqual:@"25 min"]);
 assert([TIOKitTileSpoken(@"Navigation",nil,YES) isEqual:@"Navigation, Running"]);
 assert([TIOKitTileSpoken(@"Camera remote",nil,NO) isEqual:@"Camera remote"]);
 assert([TIOKitTileSpoken(@"Music",@"Not playing",NO) isEqual:@"Music, Not playing"]);
}

static void Rows(void){
 assert(!TIOKitSaveStateText(TIOKitSaveNone));
 assert([TIOKitSaveStateText(TIOKitSaveSending) isEqual:@"Sending…"]&&[TIOKitSaveStateText(TIOKitSaveSaved) isEqual:@"Saved on the glasses"]&&[TIOKitSaveStateText(TIOKitSaveFailed) isEqual:@"Not saved"]);
 // One element per row: title, value, state.
 assert([TIOKitRowSpokenLabel(TIOKitRowValue,@"Charge limit",nil,TIOKitSaveSaved) isEqual:@"Charge limit"]);
 assert([TIOKitRowSpokenValue(TIOKitRowValue,@"80%",TIOKitSaveSaved) isEqual:@"80%, Saved on the glasses"]);
 assert([TIOKitRowSpokenValue(TIOKitRowValue,@"Carousel",TIOKitSaveNone) isEqual:@"Carousel"]);
 assert(!TIOKitRowSpokenValue(TIOKitRowValue,nil,TIOKitSaveNone));
 assert([TIOKitRowSpokenValue(TIOKitRowStepper,@"400",TIOKitSaveSending) isEqual:@"400, Sending…"]);
 assert([TIOKitRowSpokenValue(TIOKitRowStepper,@"450",TIOKitSaveFailed) isEqual:@"450, Not saved"]);
 // A switch's value is the switch's own on or off, so its state follows the title.
 assert([TIOKitRowSpokenLabel(TIOKitRowSwitch,@"Stay unlocked while worn",nil,TIOKitSaveSaved) isEqual:@"Stay unlocked while worn, Saved on the glasses"]);
 assert(!TIOKitRowSpokenValue(TIOKitRowSwitch,@"On",TIOKitSaveSaved));
 assert([TIOKitRowSpokenLabel(TIOKitRowSwitch,@"Read answers aloud",nil,TIOKitSaveNone) isEqual:@"Read answers aloud"]);
 assert([TIOKitSwitchWord(YES) isEqual:@"On"]&&[TIOKitSwitchWord(NO) isEqual:@"Off"]);
 // The unavailable row's value slot is the reason; it never claims a save state.
 assert([TIOKitRowSpokenValue(TIOKitRowUnavailable,@"Needs TMG20",TIOKitSaveSaved) isEqual:@"Needs TMG20"]);
 // The detail line under the title follows it; on a switch row the state comes after both.
 assert([TIOKitRowSpokenLabel(TIOKitRowStepper,@"Wheel step",@"5 items per turn",TIOKitSaveSending) isEqual:@"Wheel step, 5 items per turn"]);
 assert([TIOKitRowSpokenLabel(TIOKitRowSwitch,@"Answer with this model",@"Uses your endpoint",TIOKitSaveFailed) isEqual:@"Answer with this model, Uses your endpoint, Not saved"]);
 // An action row is a command: its title only, no value even when given one.
 assert([TIOKitRowSpokenLabel(TIOKitRowAction,@"Test voice",nil,TIOKitSaveNone) isEqual:@"Test voice"]&&!TIOKitRowSpokenValue(TIOKitRowAction,@"x",TIOKitSaveSaved));
 assert([TIOKitRowSpokenLabel(TIOKitRowDestructive,@"Remove custom model",nil,TIOKitSaveNone) isEqual:@"Remove custom model"]&&!TIOKitRowSpokenValue(TIOKitRowDestructive,@"x",TIOKitSaveNone));
}

static void Settle(void){
 Now=100;
 TIOKitSettle *s=[[TIOKitSettle alloc]initWithValue:400 clock:^NSTimeInterval{return Now;}];
 double value=-1;
 assert(!s.pending&&s.due==0&&![s settle:&value]&&value==-1);
 // Three taps 0.3 s apart: nothing is reported until 0.6 s after the last one.
 [s tap:450];Now+=0.3;[s tap:500];Now+=0.3;[s tap:550];
 NSTimeInterval last=Now;assert(s.pending&&s.due==last+TIOKitSettleDelay);
 Now=last+0.59;assert(![s settle:&value]&&s.pending&&value==-1);
 Now=s.due;assert([s settle:&value]&&value==550&&s.reported==550&&!s.pending);
 // Reported once: asking again changes nothing.
 value=-1;Now+=5;assert(![s settle:&value]&&value==-1);
 // A burst that ends on the reported value settles without a report.
 [s tap:600];Now+=0.2;[s tap:550];Now+=TIOKitSettleDelay;assert(![s settle:&value]&&value==-1&&!s.pending&&s.reported==550);
 // The glasses' own value replaces the reported one (a failed save, a read back): tapping back to 550 reports again.
 s.reported=400;[s tap:550];Now+=TIOKitSettleDelay;assert([s settle:&value]&&value==550);
 // What the stepper shows: the pending tap, else the reported value.
 assert(s.value==550&&!s.pending);[s tap:600];assert(s.value==600);s.reported=500;assert(s.value==600&&s.pending);
 Now+=TIOKitSettleDelay;assert([s settle:&value]&&value==600&&s.value==600);s.reported=450;assert(s.value==450);
 // A row reused for another setting, or gone, sends its pending tap at once rather than losing it.
 value=-1;[s tap:500];Now+=0.1;assert([s flush:&value]&&value==500&&!s.pending&&s.reported==500);
 value=-1;assert(![s flush:&value]&&value==-1);                       // nothing pending: nothing sent
 [s tap:550];[s tap:500];assert(![s flush:&value]&&value==-1&&!s.pending);   // a burst back to the reported value sends nothing
 // A reload while a tap waits keeps the tap: the page passes its value again as reported, and the tap still settles once.
 [s tap:550];Now+=0.3;s.reported=500;assert(s.pending&&s.value==550&&![s settle:&value]);
 Now+=0.31;assert([s settle:&value]&&value==550);
 // The delay is 0.6 s.
 assert(fabs(TIOKitSettleDelay-0.6)<1e-9);
}

static void Choice(void){
 NSArray *choices=@[[TIOKitChoice choiceWithTitle:@"RayNeo assistant" detail:@"The app answers as it does today."],
                    [TIOKitChoice unavailableChoiceWithTitle:@"Custom model" reason:@"Set an endpoint in Custom model first."],
                    [TIOKitChoice choiceWithTitle:@"Apple on-device" detail:@"Answers on this iPhone, also offline."]];
 TIOKitChoiceModel *m=[[TIOKitChoiceModel alloc]initWithChoices:choices current:0];
 assert(m.current==0&&m.choices.count==3);
 assert([m canChoose:0]&&![m canChoose:1]&&[m canChoose:2]&&![m canChoose:-1]&&![m canChoose:3]);
 assert(![m choose:1]&&m.current==0);        // unavailable: nothing changes
 assert(![m choose:0]&&m.current==0);        // already current: no change to report
 assert([m choose:2]&&m.current==2);
 assert(![m choose:7]&&m.current==2);
 assert([[m spokenLabelAt:1] isEqual:@"Custom model"]&&[[m spokenValueAt:1] isEqual:@"Set an endpoint in Custom model first."]);
 assert(![choices[1] available]&&[choices[0] available]);
 assert(!m.choices[1].available&&[m.choices[1].detail isEqual:@"Set an endpoint in Custom model first."]);
 assert([[[TIOKitChoiceModel alloc]initWithChoices:choices current:9] current]==-1);
 assert(![[[TIOKitChoiceModel alloc]initWithChoices:@[[TIOKitChoice choiceWithTitle:@"Only" detail:nil]] current:0] spokenValueAt:0]);
}

static TIOKitFormModel *Form(BOOL keySaved){
 TIOKitFormField *endpoint=[TIOKitFormField fieldWithKey:@"endpoint" label:@"Endpoint" text:@"https://example.com/v1"];
 endpoint.check=^NSString *(NSString *text){return [text hasPrefix:@"https://"]?nil:@"Use an address that starts with https://";};
 TIOKitFormField *model=[TIOKitFormField fieldWithKey:@"model" label:@"Model" text:@""];
 model.check=^NSString *(NSString *text){return text.length?nil:@"Enter a model name";};
 TIOKitFormField *key=[TIOKitFormField secretFieldWithKey:@"key" label:@"API key" saved:keySaved];
 key.check=^NSString *(NSString *text){return text.length?nil:@"Enter a key";};
 key.placeholder=@"Required";
 return [[TIOKitFormModel alloc]initWithFields:@[endpoint,model,key]];
}

static void FormState(void){
 TIOKitFormModel *f=Form(YES);
 // Untouched: nothing changed, Save off, and no error shown although Model is empty.
 assert(!f.changed&&!f.valid&&!f.canSave&&![f errorForKey:@"model"]&&![f errorForKey:@"endpoint"]&&!f.failed&&!f.failureSpoken);
 assert([[f placeholderForKey:@"key"] isEqual:@"Saved · tap to replace"]&&[[f textForKey:@"key"] isEqual:@""]);
 assert(![f errorForKey:@"key"]);   // an empty field keeps the saved key
 // Typing into Endpoint: its own check waits until the user leaves the field, but the other fields' errors show.
 f.editingKey=@"endpoint";[f setText:@"http://example.com/v1" forKey:@"endpoint"];
 assert(f.changed&&!f.valid&&!f.canSave&&![f errorForKey:@"endpoint"]&&[[f errorForKey:@"model"] isEqual:@"Enter a model name"]);
 f.editingKey=nil;assert([[f errorForKey:@"endpoint"] isEqual:@"Use an address that starts with https://"]);
 // Back in the field the shown error stays until the text passes.
 f.editingKey=@"endpoint";[f setText:@"https://example.com/v" forKey:@"endpoint"];assert([f errorForKey:@"endpoint"]==nil);
 [f setText:@"http" forKey:@"endpoint"];f.editingKey=nil;assert([f errorForKey:@"endpoint"]!=nil);
 [f setText:@"https://example.com/v2" forKey:@"endpoint"];[f setText:@"my-model" forKey:@"model"];
 assert(f.changed&&f.valid&&f.canSave&&![f errorForKey:@"model"]);
 // The saved key is not sent unless a new one was typed.
 NSDictionary *values=f.valuesToSave;assert(values.count==2&&[values[@"endpoint"] isEqual:@"https://example.com/v2"]&&!values[@"key"]);
 // A failed save keeps everything typed and shows its error under the field it names.
 assert([f beginSave]&&f.saving&&!f.canSave&&![f beginSave]);
 [f saveFailed:@{@"endpoint":@"No reply from this address",@"nowhere":@"ignored"}];
 assert(!f.saving&&f.canSave&&[[f textForKey:@"endpoint"] isEqual:@"https://example.com/v2"]&&[[f textForKey:@"model"] isEqual:@"my-model"]);
 assert([[f errorForKey:@"endpoint"] isEqual:@"No reply from this address"]&&![f errorForKey:@"nowhere"]);
 // Editing the field clears that error.
 [f setText:@"https://example.com/v3" forKey:@"endpoint"];assert(![f errorForKey:@"endpoint"]&&f.canSave);
 // A failed save without field errors still keeps the text, and says so over the form: it is never only spoken.
 assert([f beginSave]&&!f.failed);[f saveFailed:nil];assert(!f.saving&&f.canSave&&[[f textForKey:@"endpoint"] isEqual:@"https://example.com/v3"]);
 assert(f.failed&&!f.failureMessage&&[f.failureSpoken isEqual:@"Not saved"]);
 // The next attempt clears the line; a message for the whole form goes under it.
 assert([f beginSave]&&!f.failed);[f saveFailed:@{TIOKitFormMessageKey:@"No reply from the server"}];
 assert(f.failed&&[f.failureMessage isEqual:@"No reply from the server"]&&[f.failureSpoken isEqual:@"Not saved, No reply from the server"]&&![f errorForKey:@"endpoint"]);
 // Field errors also show the line.
 assert([f beginSave]);[f saveFailed:@{@"endpoint":@"No reply from this address"}];assert(f.failed&&!f.failureMessage&&[[f errorForKey:@"endpoint"] isEqual:@"No reply from this address"]);
 [f setText:@"https://example.com/v3" forKey:@"endpoint"];assert(f.failed);   // still not saved after an edit
 // Typing a new key replaces the saved one; saving makes it the saved one and empties the field.
 [f setText:@"replacement-value" forKey:@"key"];values=f.valuesToSave;assert([values[@"key"] isEqual:@"replacement-value"]);
 assert([f beginSave]);[f saveSucceeded];
 assert(!f.failed&&!f.failureMessage);
 assert(!f.changed&&!f.saving&&!f.canSave&&f.valid&&[[f textForKey:@"endpoint"] isEqual:@"https://example.com/v3"]&&[[f textForKey:@"key"] isEqual:@""]);
 assert([f fieldForKey:@"key"].saved&&[[f placeholderForKey:@"key"] isEqual:@"Saved · tap to replace"]&&[[f fieldForKey:@"endpoint"].text isEqual:@"https://example.com/v3"]);
 // Typing back to the saved text is no change.
 [f setText:@"x" forKey:@"model"];assert(f.changed);[f setText:@"my-model" forKey:@"model"];assert(!f.changed&&!f.canSave);
 // A failure is forgotten once the form is back to what is saved: nothing is left unsaved.
 [f setText:@"x" forKey:@"model"];assert([f beginSave]);[f saveFailed:@{}];assert(f.failed);[f setText:@"my-model" forKey:@"model"];assert(!f.failed&&!f.failureSpoken);
 // Without a saved key the empty secret is checked like any field and shows its own placeholder.
 TIOKitFormModel *g=Form(NO);assert([[g placeholderForKey:@"key"] isEqual:@"Required"]);
 [g setText:@"my-model" forKey:@"model"];assert(g.changed&&!g.valid&&[[g errorForKey:@"key"] isEqual:@"Enter a key"]);
 [g setText:@"" forKey:@"nonexistent"];assert(![g fieldForKey:@"nonexistent"]&&[[g textForKey:@"nonexistent"] isEqual:@""]);
}

// The unavailable page: three causes, each with its own words, the row reason matching, and no release or feature code.
static void Unavailable(void){
 assert([TIOKitUnavailableTitle(TIOKitUnavailableNotConnected) isEqual:@"Glasses not connected"]&&[TIOKitUnavailableTitle(TIOKitUnavailableNeedsFirmware) isEqual:@"Needs newer firmware"]);
 assert([TIOKitUnavailableAction(TIOKitUnavailableNotConnected) isEqual:@"Try again"]&&[TIOKitUnavailableAction(TIOKitUnavailableNeedsFirmware) isEqual:@"Update firmware"]);
 assert([TIOKitUnavailableReason(TIOKitUnavailableNotConnected) isEqual:@"Not connected"]&&[TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware) isEqual:TIOKitUnavailableTitle(TIOKitUnavailableNeedsFirmware)]);
 NSRegularExpression *code=[NSRegularExpression regularExpressionWithPattern:@"[A-Z]{2,}[0-9]" options:0 error:nil];
 assert([TIOKitUnavailableTitle(TIOKitUnavailableNoAnswer) isEqual:@"The glasses didn't answer"]&&[TIOKitUnavailableAction(TIOKitUnavailableNoAnswer) isEqual:@"Try again"]&&[TIOKitUnavailableReason(TIOKitUnavailableNoAnswer) isEqual:TIOKitUnavailableTitle(TIOKitUnavailableNoAnswer)]);
 for(NSNumber *n in @[@(TIOKitUnavailableNotConnected),@(TIOKitUnavailableNeedsFirmware),@(TIOKitUnavailableNoAnswer)]){TIOKitUnavailable cause=n.integerValue;
  NSString *detail=TIOKitUnavailableDetail(cause);assert([detail hasSuffix:@"."]&&[detail componentsSeparatedByString:@". "].count==1);   // one sentence
  for(NSString *s in @[TIOKitUnavailableTitle(cause),detail,TIOKitUnavailableAction(cause),TIOKitUnavailableReason(cause)])assert(s.length&&![s hasPrefix:@"kit."]&&![code firstMatchInString:s options:0 range:NSMakeRange(0,s.length)]);
 }
 assert(![TIOKitUnavailableDetail(TIOKitUnavailableNotConnected) isEqual:TIOKitUnavailableDetail(TIOKitUnavailableNeedsFirmware)]);
}

static void Chinese(void){
 TIOSetUILanguageOverride(@"zh");
 assert([TIOKitSaveStateText(TIOKitSaveSaved) isEqual:@"已保存到眼镜"]&&[TIOKitSaveStateText(TIOKitSaveSending) isEqual:@"正在发送…"]&&[TIOKitSaveStateText(TIOKitSaveFailed) isEqual:@"未保存"]);
 assert([TIOKitBatterySpoken(YES,80) isEqual:@"左侧 80%"]&&[TIOKitTileState(nil,YES) isEqual:@"运行中"]);
 assert([TIOKitSwitchWord(YES) isEqual:@"开"]&&[TIOKitSwitchWord(NO) isEqual:@"关"]);
 TIOKitFormModel *f=Form(YES);assert([[f placeholderForKey:@"key"] isEqual:@"已保存 · 轻点可替换"]);
 assert([TIOKitFieldSpoken(@"模型",@"请输入模型名称") isEqual:@"模型，错误：请输入模型名称"]);
 [f setText:@"my-model" forKey:@"model"];assert([f beginSave]);[f saveFailed:nil];assert([f.failureSpoken isEqual:@"未保存"]);
 assert([TIOKitGaugesSpoken(TIOKitNoBattery,80,@"无数值",nil) isEqual:@"左侧, 无数值, 右侧 80%"]);
 assert([TIOKitUnavailableTitle(TIOKitUnavailableNotConnected) isEqual:@"眼镜未连接"]&&[TIOKitUnavailableReason(TIOKitUnavailableNotConnected) isEqual:@"未连接"]&&[TIOKitUnavailableTitle(TIOKitUnavailableNeedsFirmware) isEqual:@"需要更新的固件"]);
 for(NSString *key in @[@"kit.end",@"kit.retry",@"kit.battery.leftShort",@"kit.battery.rightShort",@"kit.battery.right",@"kit.battery.leftName",@"kit.battery.rightName",@"kit.fieldError",
                        @"kit.unavailable.notConnectedDetail",@"kit.unavailable.tryAgain",@"kit.unavailable.firmwareDetail",@"kit.unavailable.update",@"kit.unavailable.noAnswer",@"kit.unavailable.noAnswerDetail"]){
  NSString *zh=TIOText(key);assert(zh.length&&![zh isEqual:key]&&TIOHanCount(zh)>0);
 }
 TIOSetUILanguageOverride(@"en");
 assert([TIOText(@"kit.end") isEqual:@"End"]&&[TIOText(@"kit.retry") isEqual:@"Retry"]&&[TIOText(@"common.save") isEqual:@"Save"]);
 assert([TIOKitFieldSpoken(@"Endpoint",@"Enter a URL") isEqual:@"Endpoint, error: Enter a URL"]&&[TIOKitFieldSpoken(@"Model",nil) isEqual:@"Model"]);
}

int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");
 SpokenText();Card();StripsAndTiles();Rows();Settle();Choice();FormState();Unavailable();Chinese();
 puts("PASS: kit spoken labels, settle rule, choice and form state, unavailable page words");
}return 0;}
