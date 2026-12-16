#import "TIOKitModel.h"
#import "TIOLanguage.h"

#pragma mark Spoken text

NSString *TIOKitSpoken(NSArray<NSString *> *parts){
 NSMutableArray<NSString *> *kept=[NSMutableArray new];
 for(NSString *part in parts){
  if(![part isKindOfClass:NSString.class])continue;
  NSString *p=[[part stringByReplacingOccurrencesOfString:@" · " withString:@", "] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if(p.length)[kept addObject:p];
 }
 return [kept componentsJoinedByString:@", "];
}

#pragma mark Glasses status card

const NSInteger TIOKitNoBattery=-1;

static BOOL KnownPercent(NSInteger percent){return percent>=0&&percent<=100;}
NSString *TIOKitBatterySpoken(BOOL left, NSInteger percent){
 if(!KnownPercent(percent))return nil;
 NSString *key=left?@"kit.battery.left":@"kit.battery.right",*format=TIOText(key);
 return [NSString stringWithFormat:format,[NSString stringWithFormat:@"%ld%%",(long)percent]];
}
NSString *TIOKitGaugesSpoken(NSInteger left, NSInteger right, NSString *leftReason, NSString *rightReason){
 NSString *(^side)(BOOL,NSInteger,NSString *)=^NSString *(BOOL isLeft,NSInteger percent,NSString *reason){
  if(KnownPercent(percent))return TIOKitBatterySpoken(isLeft,percent);
  return reason.length?TIOKitSpoken(@[TIOText(isLeft?@"kit.battery.leftName":@"kit.battery.rightName"),reason]):@"";
 };
 return TIOKitSpoken(@[side(YES,left,leftReason),side(NO,right,rightReason)]);
}

@implementation TIOKitGlassesInfo
- (instancetype)init{
 if(!(self=[super init]))return nil;
 _name=@"";_statusWord=@"";_leftPercent=_rightPercent=TIOKitNoBattery;return self;
}
- (NSString *)spokenLabel{
 return TIOKitSpoken(@[_name?:@"",_detail?:@"",_statusWord?:@"",TIOKitBatterySpoken(YES,_leftPercent)?:@"",TIOKitBatterySpoken(NO,_rightPercent)?:@"",_statusLine?:@""]);
}
@end

#pragma mark Running strips and tiles

NSString *TIOKitStripSpoken(NSString *title, NSString *detail){return TIOKitSpoken(@[title?:@"",detail?:@""]);}
NSString *TIOKitTileState(NSString *state, BOOL live){
 if(state.length)return state;
 return live?TIOText(@"kit.running"):nil;
}
NSString *TIOKitTileSpoken(NSString *title, NSString *state, BOOL live){return TIOKitSpoken(@[title?:@"",TIOKitTileState(state,live)?:@""]);}

#pragma mark Setting rows

NSString *TIOKitSaveStateText(TIOKitSaveState state){
 switch(state){
  case TIOKitSaveSending:return TIOText(@"kit.sending");
  case TIOKitSaveSaved:return TIOText(@"kit.saved");
  case TIOKitSaveFailed:return TIOText(@"kit.notSaved");
  default:return nil;
 }
}
NSString *TIOKitRowSpokenLabel(TIOKitRowKind kind, NSString *title, NSString *detail, TIOKitSaveState state){
 return TIOKitSpoken(@[title?:@"",detail?:@"",kind==TIOKitRowSwitch?TIOKitSaveStateText(state)?:@"":@""]);
}
NSString *TIOKitRowSpokenValue(TIOKitRowKind kind, NSString *value, TIOKitSaveState state){
 if(kind==TIOKitRowSwitch||kind==TIOKitRowDestructive||kind==TIOKitRowAction)return nil;
 // An unavailable row has no state of its own: nothing is sent to glasses that cannot take the setting.
 NSString *spoken=TIOKitSpoken(@[value?:@"",kind==TIOKitRowUnavailable?@"":TIOKitSaveStateText(state)?:@""]);
 return spoken.length?spoken:nil;
}

NSString *TIOKitSwitchWord(BOOL on){return TIOText(on?@"kit.on":@"kit.off");}

#pragma mark Unavailable page

NSString *TIOKitUnavailableTitle(TIOKitUnavailable cause){return TIOText(cause==TIOKitUnavailableNoAnswer?@"kit.unavailable.noAnswer":cause==TIOKitUnavailableNeedsFirmware?@"kit.unavailable.firmware":@"kit.unavailable.notConnected");}
NSString *TIOKitUnavailableDetail(TIOKitUnavailable cause){return TIOText(cause==TIOKitUnavailableNoAnswer?@"kit.unavailable.noAnswerDetail":cause==TIOKitUnavailableNeedsFirmware?@"kit.unavailable.firmwareDetail":@"kit.unavailable.notConnectedDetail");}
NSString *TIOKitUnavailableAction(TIOKitUnavailable cause){return TIOText(cause==TIOKitUnavailableNeedsFirmware?@"kit.unavailable.update":@"kit.unavailable.tryAgain");}
NSString *TIOKitUnavailableReason(TIOKitUnavailable cause){return TIOText(cause==TIOKitUnavailableNoAnswer?@"kit.unavailable.noAnswer":cause==TIOKitUnavailableNeedsFirmware?@"kit.unavailable.firmware":@"kit.unavailable.notConnectedShort");}

#pragma mark Stepper settle rule

const NSTimeInterval TIOKitSettleDelay=0.6;

@implementation TIOKitSettle{NSTimeInterval (^_clock)(void);double _value;NSTimeInterval _tapped;BOOL _pending;}
- (instancetype)initWithValue:(double)reported clock:(NSTimeInterval (^)(void))clock{
 if(!(self=[super init]))return nil;
 _reported=reported;_value=reported;
 _clock=[clock copy];
 if(!_clock)_clock=^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;};
 return self;
}
- (BOOL)pending{return _pending;}
- (double)value{return _pending?_value:_reported;}
- (void)tap:(double)value{_value=value;_tapped=_clock();_pending=YES;}
- (NSTimeInterval)due{return _pending?_tapped+TIOKitSettleDelay:0;}
- (BOOL)settle:(double *)value{
 if(!_pending||_clock()<self.due)return NO;
 return [self flush:value];
}
- (BOOL)flush:(double *)value{
 if(!_pending)return NO;
 _pending=NO;
 if(_value==_reported)return NO;
 _reported=_value;if(value)*value=_value;return YES;
}
@end

#pragma mark Choice list

@interface TIOKitChoice()
@property(nonatomic,copy,readwrite) NSString *title;
@property(nonatomic,copy,readwrite) NSString *detail;
@property(nonatomic,readwrite) BOOL available;
@end
@implementation TIOKitChoice
+ (instancetype)choiceWithTitle:(NSString *)title detail:(NSString *)detail{
 TIOKitChoice *c=[self new];c.title=title?:@"";c.detail=detail;c.available=YES;return c;
}
+ (instancetype)unavailableChoiceWithTitle:(NSString *)title reason:(NSString *)reason{
 TIOKitChoice *c=[self new];c.title=title?:@"";c.detail=reason;c.available=NO;return c;
}
@end

@implementation TIOKitChoiceModel
- (instancetype)initWithChoices:(NSArray<TIOKitChoice *> *)choices current:(NSInteger)current{
 if(!(self=[super init]))return nil;
 _choices=[choices copy]?:@[];_current=(current>=0&&current<(NSInteger)_choices.count)?current:-1;return self;
}
- (BOOL)canChoose:(NSInteger)index{return index>=0&&index<(NSInteger)_choices.count&&_choices[index].available;}
- (BOOL)choose:(NSInteger)index{
 if(![self canChoose:index]||index==_current)return NO;
 _current=index;return YES;
}
- (NSString *)spokenLabelAt:(NSInteger)index{return index>=0&&index<(NSInteger)_choices.count?_choices[index].title:@"";}
- (NSString *)spokenValueAt:(NSInteger)index{
 if(index<0||index>=(NSInteger)_choices.count)return nil;
 NSString *spoken=TIOKitSpoken(@[_choices[index].detail?:@""]);return spoken.length?spoken:nil;
}
@end

#pragma mark Form

NSString *const TIOKitFormMessageKey=@"";

NSString *TIOKitFieldSpoken(NSString *label, NSString *error){
 if(!error.length)return label?:@"";
 NSString *key=@"kit.fieldError",*format=TIOText(key);
 return [NSString stringWithFormat:format,label?:@"",error];
}

@interface TIOKitFormField()
@property(nonatomic,copy,readwrite) NSString *key,*label;
@property(nonatomic,readwrite) BOOL secret;
@end
@implementation TIOKitFormField
+ (instancetype)fieldWithKey:(NSString *)key label:(NSString *)label text:(NSString *)text{
 TIOKitFormField *f=[self new];f.key=key;f.label=label?:@"";f.text=text?:@"";return f;
}
+ (instancetype)secretFieldWithKey:(NSString *)key label:(NSString *)label saved:(BOOL)saved{
 TIOKitFormField *f=[self fieldWithKey:key label:label text:@""];f.secret=YES;f.saved=saved;f.literal=YES;return f;
}
@end

@implementation TIOKitFormModel{
 NSMutableDictionary<NSString *,NSString *> *_typed;     /* key -> text, only for fields the user changed */
 NSMutableDictionary<NSString *,NSString *> *_fieldErrors;    /* key -> a failed save's error, until the field is edited */
 NSMutableSet<NSString *> *_touched,*_shown;
}
- (instancetype)initWithFields:(NSArray<TIOKitFormField *> *)fields{
 if(!(self=[super init]))return nil;
 _fields=[fields copy]?:@[];_typed=[NSMutableDictionary new];_fieldErrors=[NSMutableDictionary new];
 _touched=[NSMutableSet new];_shown=[NSMutableSet new];return self;
}
- (TIOKitFormField *)fieldForKey:(NSString *)key{
 for(TIOKitFormField *f in _fields)if([f.key isEqual:key])return f;
 return nil;
}
- (NSString *)textForKey:(NSString *)key{return _typed[key]?:[self fieldForKey:key].text?:@"";}
- (void)setText:(NSString *)text forKey:(NSString *)key{
 TIOKitFormField *f=[self fieldForKey:key];if(!f)return;
 text=text?:@"";
 if([text isEqual:f.text])[_typed removeObjectForKey:key];else _typed[key]=[text copy];
 [_touched addObject:key];[_fieldErrors removeObjectForKey:key];[self refresh];
}
- (void)setEditingKey:(NSString *)editingKey{_editingKey=[editingKey copy];[self refresh];}
- (NSString *)checkError:(TIOKitFormField *)f{
 NSString *text=[self textForKey:f.key];
 if(f.secret&&f.saved&&!text.length)return nil;   // an empty secret field keeps the saved secret
 return f.check?f.check(text):nil;
}
/* Which checks are on screen: a field's check shows once the field was left after typing, or once the form has changes,
 * but not while the user is typing into it for the first time; a shown one stays until the text passes. */
- (void)refresh{
 BOOL changed=self.changed;
 if(!changed){_failed=NO;_failureMessage=nil;}   // back to what is saved: nothing is left unsaved
 for(TIOKitFormField *f in _fields){
  if(![self checkError:f]){[_shown removeObject:f.key];continue;}
  if(![f.key isEqual:_editingKey]&&(changed||[_touched containsObject:f.key]))[_shown addObject:f.key];
 }
}
- (BOOL)changed{return _typed.count>0;}
- (BOOL)valid{
 for(TIOKitFormField *f in _fields)if([self checkError:f])return NO;
 return YES;
}
- (BOOL)canSave{return self.changed&&self.valid&&!_saving;}
- (NSString *)errorForKey:(NSString *)key{
 if(_fieldErrors[key])return _fieldErrors[key];
 TIOKitFormField *f=[self fieldForKey:key];
 return f&&[_shown containsObject:key]?[self checkError:f]:nil;
}
- (NSString *)placeholderForKey:(NSString *)key{
 TIOKitFormField *f=[self fieldForKey:key];
 if(f.secret&&f.saved)return TIOText(@"kit.secretSaved");
 return f.placeholder;
}
- (NSDictionary<NSString *,NSString *> *)valuesToSave{
 NSMutableDictionary *out=[NSMutableDictionary new];
 for(TIOKitFormField *f in _fields){
  NSString *text=[self textForKey:f.key];
  if(f.secret&&!_typed[f.key])continue;
  out[f.key]=text;
 }
 return out;
}
- (NSString *)failureSpoken{return _failed?TIOKitSpoken(@[TIOText(@"kit.notSaved"),_failureMessage?:@""]):nil;}
- (BOOL)beginSave{
 if(!self.canSave)return NO;
 _saving=YES;_failed=NO;_failureMessage=nil;return YES;
}
- (void)saveFailed:(NSDictionary<NSString *,NSString *> *)errors{
 _saving=NO;_failed=YES;
 NSString *message=errors[TIOKitFormMessageKey];_failureMessage=[message isKindOfClass:NSString.class]&&message.length?[message copy]:nil;
 for(NSString *key in errors)if([self fieldForKey:key]&&errors[key].length)_fieldErrors[key]=[errors[key] copy];
 [self refresh];
}
- (void)saveSucceeded{
 _saving=NO;_failed=NO;_failureMessage=nil;
 for(TIOKitFormField *f in _fields){
  NSString *typed=_typed[f.key];if(!typed)continue;
  if(f.secret){if(typed.length)f.saved=YES;}else f.text=typed;
 }
 [_typed removeAllObjects];[_fieldErrors removeAllObjects];[_touched removeAllObjects];[_shown removeAllObjects];[self refresh];
}
@end
