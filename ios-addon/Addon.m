#if TIO_APPLE_AI
#import "AppleAI.h"
#import "AppleAICore.h"
#import "NoNetworkTurn.h"
#endif
#import "camera-v1/CameraUI.h"
extern BOOL TDPPhoneAutomaticIdle(void);
#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import "Core.h"
#import "LanguageFlag.h"
#import "MediaSwitch.h"
#import "LocalTranslationEntry.h"
#import "OwnWindow.h"
#import "EntryButton.h"
#import "RecordingsUI.h"
#import "AlwaysOnAudio.h"
#import "WebSearch.h"
#import "HermesClient.h"
#import "HermesUI.h"
#import "TodoRuntime.h"
#import "GlassesChannelHook.h"
#import "TodoProtocol.h"
#import "MusicPlayer.h"
#import "AssistantAudio.h"
#import "RemindersRuntime.h"
#import "RemindersUI.h"
#import "TDPhoneBridge.h"
#if TIO_MAPKIT_ENABLED
#import "MapKitNavigationUI.h"
#import "NavigationService.h"
#endif
#import "ResearchCatalog.h"
#import "HostCompatibility.h"
#import "FirmwareExportUI.h"
#import "DownloadOnlySafety.h"
#import "ExperimentalOTAUI.h"
#if TIO_WIRE_LOG
#import "WireLogUI.h"
#endif
#import "ExperimentalOTAFeed.h"
#import "ExperimentalOTAFlash.h"
#import "ResearchUI.h"
#import "HubPages.h"
#import "BoardUI.h"
#import "BoardSend.h"
#import "BoardFontLicenses.h"
#import <math.h>
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "ProtocolContext.h"
#import "GlassesKnown.h"
#import "GlassesVersion.h"
#import "OTAWizardModel.h"
#import "ExperimentalOTAGuard.h"
#import "MenuLayoutUI.h"
#import "GlassesLockUI.h"
#import "BatteryInfoUI.h"
#import "KnowledgeUI.h"
#import "KnowledgeClient.h"
#import "A2UIProbe.h"
#import "DashboardCard.h"
#import "GlassesTestBenchUI.h"
#import "EditorUI.h"
#import "AppUI.h"
#import "EditorAI.h"
#import "FlashDumpUI.h"
#import "GlassesShellUI.h"
#import "GlassesShotUI.h"
#import "HeadingProbeUI.h"
#import "NotifReportUI.h"
#import "GlassesLogProbe.h"
#import "SyslogPullUI.h"
#import "SubtitleHUD.h"
#import "VoiceTTS.h"
#if __has_include("TIOLanguage.h")
#import "TIOLanguage.h"
static NSString *AddonUILanguage(void){NSString *l=TIOUILanguage();return TIOScriptLanguageIsChinese(l)?@"zh-Hans":@"en";}
#else
static NSString *AddonUILanguage(void){NSString *l=NSLocale.preferredLanguages.firstObject?:@"en";return TIOScriptLanguageIsChinese(l)?@"zh-Hans":@"en";}
#endif
#if TIO_IMAGE_RX_LAB
#import "ImageUploadUI.h"
#import "ClenchLabUI.h"
#endif
#if TIO_DISPLAY_PHONE
#import "DisplayPhoneUI.h"
#endif

#ifndef TIO_TARGET_BUNDLE_ID
#define TIO_TARGET_BUNDLE_ID "com.rayneo.venus.pub"
#endif
static NSString *const TargetBundle=@TIO_TARGET_BUNDLE_ID;

// No Frida, inline patching, device credentials or official token access.
static NSString *const Domain=@"io.turboio.official-private-addon";
static NSUserDefaults *Prefs;
static TIOTranscriptArchive *Archive;
static dispatch_queue_t ArchiveQueue;
static NSString *Diagnostic=/*i18n:id*/@"尚未收到回调";
static BOOL HooksReady=NO;
static UIButton *Entry;
static void (*OriginalAsr)(id,SEL,id,BOOL,id);
static void (*OriginalNlp)(id,SEL,id);
static void (*OriginalComplete)(id,SEL);
static void (*OriginalAlwaysOn)(id,SEL,id);
static void (*OriginalAudioStart)(id,SEL);
static BOOL VoiceExitReady=NO;
static NSUInteger CompletionEvents;
static TIOVoiceTTS *VoiceTTS;

#if TIO_UI_PREVIEW
// The simulator preview is signed without entitlements and has no Keychain: its keys live in memory for one launch.
static NSMutableDictionary<NSString *,NSString *> *PreviewKeys;
#else
static NSDictionary *KeyQuery(NSString *host) {return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:Domain,(__bridge id)kSecAttrAccount:host};}
#endif
static NSString *ReadKey(NSString *host) {
#if TIO_UI_PREVIEW
    return PreviewKeys[host]?:@"";
#else
    NSMutableDictionary *q=[KeyQuery(host) mutableCopy];q[(__bridge id)kSecReturnData]=@YES;
    CFTypeRef out=NULL; if(SecItemCopyMatching((__bridge CFDictionaryRef)q,&out)!=errSecSuccess)return @"";
    return [[NSString alloc]initWithData:CFBridgingRelease(out) encoding:NSUTF8StringEncoding]?:@"";
#endif
}
static BOOL TTSOn(void){return [Prefs boolForKey:@"ttsEnabled"];}
static BOOL StoreKey(NSString *host,NSString *key) {
#if TIO_UI_PREVIEW
    if(!PreviewKeys)PreviewKeys=[NSMutableDictionary new];
    PreviewKeys[host]=key.length?key:nil;return YES;
#else
    NSDictionary *q=KeyQuery(host);
    if(!key.length){OSStatus s=SecItemDelete((__bridge CFDictionaryRef)q);return s==errSecSuccess||s==errSecItemNotFound;}
    NSDictionary *attrs=@{(__bridge id)kSecValueData:[key dataUsingEncoding:NSUTF8StringEncoding],(__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly};
    OSStatus result=SecItemUpdate((__bridge CFDictionaryRef)q,(__bridge CFDictionaryRef)attrs);
    if(result==errSecItemNotFound){NSMutableDictionary *all=[q mutableCopy];[all addEntriesFromDictionary:attrs];result=SecItemAdd((__bridge CFDictionaryRef)all,NULL);}
    return result==errSecSuccess;
#endif
}
// The addresses that have a key here; nil when the Keychain doesn't say.
static NSArray<NSString *> *KeyHosts(void) {
#if TIO_UI_PREVIEW
    return PreviewKeys.allKeys?:@[];
#else
    NSDictionary *q=@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:Domain,(__bridge id)kSecReturnAttributes:@YES,(__bridge id)kSecMatchLimit:(__bridge id)kSecMatchLimitAll};
    CFTypeRef out=NULL;OSStatus s=SecItemCopyMatching((__bridge CFDictionaryRef)q,&out);if(s==errSecItemNotFound)return @[];if(s!=errSecSuccess)return nil;
    NSMutableArray *hosts=[NSMutableArray new];
    for(NSDictionary *item in CFBridgingRelease(out)){id host=item[(__bridge id)kSecAttrAccount];if([host isKindOfClass:NSString.class])[hosts addObject:host];}
    return hosts;
#endif
}
// Deletes the custom model's keys for every address but this one. An address of the custom model ends in /chat/completions
// (TIOValidateEndpoint); Hermes' address and the search service's never do, so their keys stay.
static BOOL DropModelKeys(NSString *keep) {
    NSArray<NSString *> *hosts=KeyHosts();BOOL gone=hosts!=nil;
    for(NSString *host in hosts)if(TIOValidateEndpoint(host)&&![host isEqual:keep])gone&=StoreKey(host,@"");
    return gone;
}
// Hermes (Answer with 4): its address is in the settings, its key in the Keychain under that address and nowhere else.
static NSURL *HermesAddress(void){return TIOHermesBase([Prefs stringForKey:@"hermesAddress"]);}
static BOOL HermesReady(void){NSURL *base=HermesAddress();return base&&TIOHermesKeyValid(ReadKey(base.absoluteString));}
// An ordinary notification of the app, which iOS passes on to the glasses. One for each task: a later one takes its place.
static void (^HermesPost)(NSString *task,NSDictionary<NSString *,NSString *> *notice)=^(NSString *task,NSDictionary<NSString *,NSString *> *notice){
    UNMutableNotificationContent *content=[UNMutableNotificationContent new];content.title=notice[@"title"];content.body=notice[@"body"];content.sound=UNNotificationSound.defaultSound;
    [UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:[UNNotificationRequest requestWithIdentifier:[@"cuckoo.hermes." stringByAppendingString:task] content:content trigger:nil] withCompletionHandler:nil];
};
static TIOHermesClient *Hermes(void){
    static TIOHermesClient *client;static dispatch_once_t once;
    dispatch_once(&once,^{client=[[TIOHermesClient alloc]initWithStore:Prefs address:^{return HermesAddress();} key:^(NSURL *base){return ReadKey(base.absoluteString);}];
        NSURL *library=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
        client.waitingFile=[library URLByAppendingPathComponent:@"TurboIOPrivateAddon/hermes-waiting.json"];
        // A kept question that ends without a run has no id: such notices share one place.
        client.notify=^(TIOHermesTask *task,unsigned notify,TIOHermesProblem problem){HermesPost(task.ident?:@"waiting",TIOHermesNotice(task,notify,problem));};});
    return client;
}
// A line of ours on the glasses, in the language of the question, as the Custom model's are.
static NSString *HermesLine(NSString *key,NSString *question){return TIOTextForLanguage(key,TIOScriptLanguage(question,AddonUILanguage()));}
static NSString *HermesProblemLine(TIOHermesProblem problem,NSString *question){return HermesLine(TIOHermesProblemKey(problem),question);}
static id Get(id obj,NSString *key) {if(!obj)return nil;@try{return [obj valueForKey:key];}@catch(NSException *e){return nil;}}
static NSString *String(id obj) {return [obj isKindOfClass:NSString.class]?obj:@"";}
// The top controller of the host's window, never of one of ours (OwnWindow.h), so the hub is never presented from our window.
static UIViewController *TopController(void) {
    UIWindow *window=TIOHostWindow();
    UIViewController *c=window.rootViewController;while(c.presentedViewController)c=c.presentedViewController;return c;
}
static void Alert(NSString *t,NSString *m){TIONotice(nil,t,m);}

@interface TIORequest : TIOWebChatRequest
@property(nonatomic,copy) NSArray<NSDictionary *> *history;
// Test connection on the Custom model page: the typed endpoint, model and key in place of the saved ones.
@property(nonatomic,copy) NSDictionary<NSString *,NSString *> *config;
@property(nonatomic) BOOL voiceTurn;   // a question from the glasses; the tests on the pages are none
@property(nonatomic) TIOHermesTask *hermesTask;   // while its turn is open; a run that goes on after that is the client's alone
@property(nonatomic) BOOL hermesTurn;             // history keeps it from the Custom model: asked while Hermes was chosen, also when Apple answers it, or answered with such a turn in view
#if TIO_APPLE_AI
@property(nonatomic) BOOL configMissing;
@property(nonatomic) BOOL appleCancelled;
@property(nonatomic) id appleTask;
- (void)startAppleQuestion:(NSString *)question marker:(BOOL)marker;
#endif
- (void)startQuestion:(NSString *)question;
@end
@implementation TIORequest
#if TIO_APPLE_AI
- (void)startAppleQuestion:(NSString *)question marker:(BOOL)marker {
    NSString *language=TIOAppleLanguageForText(question);
    void(^outer)(NSString *,BOOL,NSString *)=[self.update copy];__weak typeof(self) weak=self;
    id task=TIOAppleModelRespond(question,self.history?:@[],TIOAppleInstructions(language,[Prefs stringForKey:@"aboutMe"]),language,UIApplication.sharedApplication.applicationState==UIApplicationStateActive,^(NSString *text,BOOL done,NSString *code){
        typeof(self) s=weak;if(!s||s.appleCancelled)return;
        if(outer)outer([(marker?TIOAppleFallbackMarker(language):@"") stringByAppendingString:text?:@""],done,code?TIOAppleErrorMessage(code):nil);
    });self.appleTask=task;
    if(!task&&!self.appleCancelled&&outer)outer(@"",YES,TIOAppleErrorMessage(TIOAppleModelAvailability()[@"reason"]?:@"other"));
}
- (void)cancelApple {self.appleCancelled=YES;SEL selector=NSSelectorFromString(@"cancel");if([self.appleTask respondsToSelector:selector])((void(*)(id,SEL))objc_msgSend)(self.appleTask,selector);self.appleTask=nil;}
#endif
- (void)cancel {
#if TIO_APPLE_AI
    [self cancelApple];
#endif
    [self.hermesTask stop];self.hermesTask=nil;[super cancel];
}
// Apple on-device in place of a Hermes that is not set up, by the switch that does it for the Custom model.
- (BOOL)appleAnswersHermesQuestion:(NSString *)question {
#if TIO_APPLE_AI
    if(TIOAppleShouldFallback(4,self.voiceTurn,[Prefs boolForKey:@"appleFallback"],YES,0)&&[TIOAppleModelAvailability()[@"available"] boolValue]){self.historyText=nil;[self startAppleQuestion:question marker:YES];return YES;}
#endif
    return NO;
}
- (void)startHermesQuestion:(NSString *)question {
    __weak typeof(self) weak=self;BOOL ready=HermesReady();self.hermesTurn=YES;self.historyText=@"";
    if(ready)self.hermesTask=[Hermes() ask:question update:^(TIOHermesTask *task,unsigned show,TIOHermesProblem problem){[weak hermesTask:task shows:show problem:problem question:question];}];
    if(self.hermesTask||(!ready&&[self appleAnswersHermesQuestion:question]))return;
    if(self.update)self.update(ready?HermesProblemLine(TIOHermesRejected,question):HermesLine(@"hub.mode.hermes.unset",question),YES,nil);
}
- (void)hermesTask:(TIOHermesTask *)task shows:(unsigned)show problem:(TIOHermesProblem)problem question:(NSString *)question {
    TIOHermesAnswer *answer=task.answer;BOOL over=(show&TIOHermesEndsTurn)!=0;
    // Our lines stand beside the answer, so the text only grows; history gets the answer alone, and only a finished one.
    if(show&TIOHermesShowWorking)[answer note:HermesLine(@"hermes.working",question)];
    else if(show&TIOHermesShowAnswerEnd){
        if(answer.cut)[answer note:HermesLine(@"hermes.cut",question)];
        else if(!answer.full.length)[answer note:HermesProblemLine(TIOHermesRunFailed,question)];
        self.historyText=answer.full;
    }
    else if(show&TIOHermesShowProblem)[answer note:HermesProblemLine(problem,question)];
    else if(show&TIOHermesShowLater)[answer note:HermesLine(@"hermes.later",question)];
    else if(show&TIOHermesShowLaterNoLink)[answer note:HermesLine(@"hermes.laterNoLink",question)];
    else if(show&TIOHermesShowKept)[answer note:HermesLine(@"hermes.kept",question)];
    else if(show&TIOHermesShowNeedsOK)[answer note:HermesLine(@"hermes.needsOK",question)];
    if(over)self.hermesTask=nil;
    if(self.update)self.update(answer.shown,over,nil);
}
- (void)startQuestion:(NSString *)question {
    // First of all: what follows sends every other mode to the Custom model's address.
    if(self.voiceTurn&&[Prefs integerForKey:@"mode"]==4){[self startHermesQuestion:question];return;}
#if TIO_APPLE_AI
    NSInteger appleMode=[Prefs integerForKey:@"mode"];
    if(TIOAppleShouldUseAppleMode(appleMode,self.voiceTurn)){[self startAppleQuestion:question marker:NO];return;}
    if(self.voiceTurn&&appleMode==2){
        void(^outer)(NSString *,BOOL,NSString *)=[self.update copy];__weak typeof(self) weak=self;
        self.update=^(NSString *text,BOOL done,NSString *error){typeof(self) s=weak;if(!s||s.appleCancelled)return;
            if(done&&error&&TIOAppleShouldFallback(appleMode,s.voiceTurn,[Prefs boolForKey:@"appleFallback"],s.modelTransportFailed||s.configMissing,text.length)&&[TIOAppleModelAvailability()[@"available"] boolValue]){s.update=outer;[s startAppleQuestion:question marker:YES];return;}
            if(outer)outer(text,done,error);
        };
    }
#endif
    NSDictionary<NSString *,NSString *> *config=self.config;
    NSString *endpoint=(config?config[@"endpoint"]:[Prefs stringForKey:@"endpoint"])?:@"",*model=(config?config[@"model"]:[Prefs stringForKey:@"model"])?:@"";
    NSURL *url=TIOValidateEndpoint(endpoint); NSString *key=(config?config[@"key"]:ReadKey(endpoint))?:@"";
    NSDictionary *payload=TIOChatRequestWithHistory(model,question,_history?:@[]);
    if(!url||!payload||!key.length){
#if TIO_APPLE_AI
        self.configMissing=YES;
#endif
        if(self.update)self.update(@"",YES,TIOWebStatusText(@"config.missing",TIOScriptLanguage(question,AddonUILanguage())));return;}
    // Optional provider extension, sent only when explicitly selected by user.
    NSMutableDictionary *body=[payload mutableCopy];if([Prefs boolForKey:@"deepseekDisableThinking"])body[@"thinking"]=@{@"type":@"disabled"};
    else body[@"max_tokens"]=@4096;   // thinking counts too; as much as the transcript clean-up asks of the same model
    NSString *searchKey=TIOFeatureOn(TIOFeature_webSearch)&&[Prefs boolForKey:@"tinyfishEnabled"]?ReadKey(@"https://api.search.tinyfish.ai"):@"";
    TIOImportKnowledgeConnection();if(TIOFeatureOn(TIOFeature_knowledge)&&TIOKnowledgeEnabled()){TIOKnowledgeClient *client=[TIOKnowledgeClient new];self.cancelKnowledge=^{[client cancel];};self.knowledgeQuery=^(NSDictionary *input,BOOL statusOnly,void(^done)(NSDictionary *)){void(^completion)(NSDictionary *,NSString *)=^(NSDictionary *j,NSString *e){done(j?:@{@"status":@"failed"});};if(statusOnly)[client refreshLast:completion];else [client query:input completion:completion];};}
    [self startEndpoint:url key:key payload:body searchKey:searchKey];
}
@end

@interface TIOController : NSObject
@property(nonatomic) TIORequest *request;
@property(nonatomic) NSUInteger generation;
@property(nonatomic,weak) id listener;
@property(nonatomic) NSString *asr;
@property(nonatomic) NSString *sid;
@property(nonatomic) id responseTemplate;
@property(nonatomic) NSString *emitted;
@property(nonatomic) BOOL ownsTurn;
@property(nonatomic) BOOL started;
@property(nonatomic) BOOL responseDone;
@property(nonatomic) NSMutableSet<NSString *> *seenFinals;
@property(nonatomic) NSString *captureEpoch;
@property(nonatomic) TIOConversationHistory *history;
@property(nonatomic,copy) NSString *requestQuestion;
@property(nonatomic) BOOL voiceExited;
@property(nonatomic) TIOTodoTurnGate *taskGate;
@property(nonatomic,copy) NSString *officialTTSAnswer;
@property(nonatomic) BOOL officialTTSActive;
- (BOOL)exitVoice;
- (void)dropOfficialVoice;
#if TIO_APPLE_AI
- (BOOL)takeLocalTurn:(id)response question:(NSString *)question listener:(id)listener;
#endif
@end
static TIOController *Controller;

static id CopyResponse(id source,NSString *answer,BOOL final) {
    // Only use the observed wrapper class. Do not call guessed Swift addresses.
    Class cls=NSClassFromString(@"RayNeoNlpResultWrapper");if(!cls||![source isKindOfClass:cls])return nil;
    id copy=[cls new];
    @try {
        for(NSString *field in @[@"sub",@"dialogId",@"sessionId",@"domain",@"intent",@"round",@"query",@"spoken",@"answer",@"finished",@"offline",@"command",@"hasNextRound",@"rawData"]) {id v=[source valueForKey:field];if(v)[copy setValue:v forKey:field];}
        [copy setValue:answer forKey:@"answer"];[copy setValue:@"" forKey:@"spoken"];[copy setValue:@(final) forKey:@"finished"];
    }@catch(NSException *e){return nil;}
    return copy;
}
@implementation TIOController
- (instancetype)init {if((self=[super init])){_seenFinals=[NSMutableSet set];_captureEpoch=NSUUID.UUID.UUIDString;_history=[TIOConversationHistory new];_taskGate=[TIOTodoTurnGate new];}return self;}
- (void)cancel {++_generation;[_request cancel];_request=nil;_ownsTurn=NO;_started=NO;_responseDone=NO;_responseTemplate=nil;_emitted=@"";_officialTTSAnswer=@"";_officialTTSActive=NO;[Prefs setObject:@"controller.cancel" forKey:@"ttsLastReset"];[VoiceTTS cancel];}
- (BOOL)exitVoice {
    if(!VoiceExitReady||!TIOGlassesOpen())return NO;   // glasses that aren't known yet: RayNeo handles the sentence itself
    Class cls=NSClassFromString(@"rayneo_venus_sdk_plugin.VoiceAssistantHelper");
    id helper=((id(*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"shared"));
    if(!helper)return NO;
    // Cancel our stream before asking the official workflow to stop, so a late
    // network delta cannot re-open the page. New audio start releases this gate.
    [self cancel];_voiceExited=YES;_asr=@"";_sid=@"";
    ((void(*)(id,SEL))objc_msgSend)(helper,NSSelectorFromString(@"stopWorkflow"));
    Diagnostic=TIOText(@"语音退出已调用官方停止入口；等待镜片确认");
    return YES;
}
- (void)acceptAsr:(NSString *)text finished:(BOOL)final session:(NSString *)sid listener:(id)listener {
    if(![Prefs integerForKey:@"mode"]||!text.length)return;
    if(!final){if(_ownsTurn&&_started){[self cancel];}_asr=text;return;}
    NSString *identity=[NSString stringWithFormat:@"%@|%@",sid,text];
    // Reported again. A part of the words may have come in between, so the question is the whole text once more.
    if([_seenFinals containsObject:identity]){if([_sid isEqual:sid])_asr=text;return;}
    if(_seenFinals.count>=256)[_seenFinals removeAllObjects];[_seenFinals addObject:identity];
    [self cancel];[_taskGate beginTurn];_listener=listener;_asr=text;_sid=sid;
    // Do not seize an unknown response shape. Wait for an eligible official template.
    Diagnostic=TIOText(@"ASR final 已到达，等待官方聊天回包模板");
}
// An answer that breaks off: what was shown of it is all there is to say. The speech ends with it and gives the audio back.
- (void)endSpeechWith:(NSString *)shown {if(TTSOn()&&shown.length)[VoiceTTS appendFullText:shown finished:YES];}
- (void)emitText:(NSString *)text done:(BOOL)done error:(NSString *)error generation:(NSUInteger)gen {
    if(gen!=_generation||!_ownsTurn||_responseDone||!_listener)return;
    NSString *prior=_emitted;
    if(error)text=[(_emitted?:@"") stringByAppendingFormat:@"\n[%@]",error];
    NSString *delta=TIOAppendDelta(_emitted?:@"",text);
    if(!delta){
        // Close an owned turn even if a provider rewrites a previous chunk.
        // Keep ownership until the next turn so late official chunks stay suppressed.
        [_request cancel];_request=nil;_responseDone=YES;[self endSpeechWith:prior];
        id failure=CopyResponse(_responseTemplate,TIOWebStatusText(@"stream.rewritten",TIOScriptLanguage(_requestQuestion?:@"",AddonUILanguage())),YES);
        if(failure)OriginalNlp(_listener,NSSelectorFromString(@"onNlpResult:"),failure);
        OriginalComplete(_listener,NSSelectorFromString(@"onResponseComplete"));
        Diagnostic=@"模型输出不是追加流，已提交错误收尾";return;
    }
    if(delta.length||done){id wrapper=CopyResponse(_responseTemplate,delta,done);if(!wrapper){[_request cancel];_request=nil;_responseDone=YES;[self endSpeechWith:prior];OriginalComplete(_listener,NSSelectorFromString(@"onResponseComplete"));Diagnostic=@"回复模板复制失败，已提交收尾";return;}OriginalNlp(_listener,NSSelectorFromString(@"onNlpResult:"),wrapper);_emitted=[text copy];if(error)[self endSpeechWith:prior];else if(TTSOn())[VoiceTTS appendFullText:text finished:done];}
    if(done){_responseDone=YES;if(!error&&_request&&text.length)[_history appendQuestion:_requestQuestion answer:_request.historyText?:text hermes:_request.hermesTurn];Diagnostic=error?@"自定义回复失败，已提交错误收尾":@"自定义回复结束，已提交官方收尾回调";OriginalComplete(_listener,NSSelectorFromString(@"onResponseComplete"));}
}
- (BOOL)receiveNlp:(id)response listener:(id)listener {
    NSString *domain=String(Get(response,@"domain")),*intent=String(Get(response,@"intent")),*sub=String(Get(response,@"sub"));
    BOOL offline=[Get(response,@"offline") boolValue];
    // Metadata whitelist: no question, answer, rawData, IDs or tokens in diagnostics.
    NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-"];
    NSString *(^safe)(NSString *)=^NSString *(NSString *s){return s.length<64&&[s rangeOfCharacterFromSet:allowed.invertedSet].location==NSNotFound?s:@"(other)";};
    Diagnostic=[NSString stringWithFormat:@"NLP domain=%@ / intent=%@ / sub=%@ / offline=%d",safe(domain),safe(intent),safe(sub),offline];
    id command=Get(response,@"command");
    if([_taskGate observeDomain:domain intent:intent command:String(Get(command,@"name")) params:Get(command,@"params") session:String(Get(response,@"sessionId")) expectedSession:_sid?:@"" sameListener:listener==_listener]){
        // Invalidate in-flight private deltas before forwarding the official
        // command. Keep subsequent acknowledgement and completion official too.
        [self cancel];Diagnostic=TIOText(@"官方待办接管本轮；自有回复已取消，完成回调交回官方");
    }
    if(_taskGate.official)return NO;
    BOOL eligible=TIOIsEligibleChat(domain,intent,sub,offline,Get(response,@"command")!=nil);
    if(eligible)
        [Prefs setObject:@"chat" forKey:@"verifiedChatDomain"];
    if(![Prefs integerForKey:@"mode"]||listener!=_listener||!_asr.length||offline)return NO;
    NSString *sid=String(Get(response,@"sessionId"));if(_sid.length&&sid.length&&![_sid isEqual:sid])return NO;
    // Exact chat-domain allowlist must be confirmed on the current phone. Skill commands are never replaced.
    NSString *approved=[Prefs stringForKey:@"verifiedChatDomain"];
    if(!approved.length||![domain isEqual:approved]||!eligible)return NO;
    if(_ownsTurn)return YES;
    if(!TIOGlassesOpen())return NO;   // no new turn for them; one already taken is finished, or RayNeo's page might wait for its end
    _responseTemplate=response;_ownsTurn=YES;_started=YES;_emitted=@"";NSUInteger gen=_generation;
    if([Prefs integerForKey:@"mode"]==1){
        NSString *test=[TIOText(@"私用模型测试 ") stringByAppendingString:[NSUUID.UUID.UUIDString substringToIndex:6]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{[self emitText:test done:YES error:nil generation:gen];});
    }else{
        _request=[TIORequest new];
        _request.voiceTurn=YES;
        __weak typeof(self) weakSelf=self;
        TIOTodoSetChatContext(listener,response);
        if(TIOFeatureOn(TIOFeature_todoCreate))_request.createTodo=^(NSString *title,void (^completion)(NSDictionary *result)){TIOTodoCreateFromTool(title,completion);};
        _requestQuestion=[_asr copy];NSInteger mode=[Prefs integerForKey:@"mode"];
        NSArray *all=[_history snapshot],*others=[_history snapshotWithoutHermes];_request.history=mode==3||mode==4?all:others;
        _request.hermesTurn=mode==3&&all.count!=others.count;   // Apple's answer may repeat what Hermes said before
        _request.update=^(NSString *text,BOOL done,NSString *error){[weakSelf emitText:text done:done error:error generation:gen];};
        [_request startQuestion:_asr];
    }
    return YES;
}
#if TIO_APPLE_AI
- (BOOL)takeLocalTurn:(id)response question:(NSString *)question listener:(id)listener {
    NSString *trim=[question stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(listener!=_listener||_ownsTurn||_voiceExited||!trim.length)return NO;
    NSString *prior=_asr;NSUInteger generation=_generation;_asr=trim;
    BOOL accepted=[self receiveNlp:response listener:listener];
    if(!accepted&&generation==_generation)_asr=prior;
    return accepted;
}
#endif
- (id)observeOfficialVoice:(id)response {
    if(!TTSOn()||!TIOIsEligibleChat(String(Get(response,@"domain")),String(Get(response,@"intent")),String(Get(response,@"sub")),[Get(response,@"offline") boolValue],Get(response,@"command")!=nil))return response;
    NSString *answer=String(Get(response,@"answer"));if(!answer.length)return response;
    if(!_officialTTSActive){_officialTTSActive=YES;_officialTTSAnswer=@"";[Prefs setObject:@"official.answer" forKey:@"ttsLastReset"];[VoiceTTS beginTurn];}
    NSString *full=[_officialTTSAnswer?:@"" stringByAppendingString:answer];   // RayNeo sends only what is new each time
    _officialTTSAnswer=full;
    [VoiceTTS appendFullText:full finished:[Get(response,@"finished") boolValue]];
    // Only for eligible chat text: suppress a potential official spoken-text
    // duplicate while preserving the wrapper's display and command metadata.
    return String(Get(response,@"spoken")).length?(CopyResponse(response,answer,[Get(response,@"finished") boolValue])?:response):response;
}
- (void)completeOfficialVoice {
    if(_officialTTSActive&&_officialTTSAnswer.length)[VoiceTTS appendFullText:_officialTTSAnswer finished:YES];
    [self dropOfficialVoice];
}
// New speech ends RayNeo's answer too: a late end of it must not read it from the start, nor the next answer begin with it.
- (void)dropOfficialVoice {_officialTTSActive=NO;_officialTTSAnswer=@"";}
@end

#if TIO_APPLE_AI
static void AsrHook(id self,SEL cmd,id text,BOOL final,id sid) {
    NSString *copy=[String(text) copy],*session=[String(sid) copy];
    void (^work)(void)=^{
        BOOL duplicate=final&&[Controller.seenFinals containsObject:[NSString stringWithFormat:@"%@|%@",session,copy]];
        id token=TIONoNetworkBeginAsr(self,copy,final,session,duplicate,Controller.generation);
        @try {
            TIONoNetworkWillAsr(copy);
            if(final&&[Prefs boolForKey:@"voiceExitCommands"]&&TIOIsVoiceExitCommand(copy)&&[Controller exitVoice])return;
            if(Controller.voiceExited)return;
            if(copy.length&&[Prefs boolForKey:@"ttsEnabled"]){[Prefs setObject:@"user.asr" forKey:@"ttsLastReset"];[VoiceTTS cancel];[Controller dropOfficialVoice];}
            OriginalAsr(self,cmd,text,final,sid);
            [Controller acceptAsr:copy finished:final session:session listener:self];
            TIONoNetworkDidAcceptAsr(token,self,copy,final,session);
        } @finally { TIONoNetworkEndAsr(token); }
    };
    TIONoNetworkSubmit(TIONoNetworkAsrEvent,self,NO,work);
}
#else
static void AsrHook(id self,SEL cmd,id text,BOOL final,id sid) {
    NSString *copy=String(text),*session=String(sid);
    void (^work)(void)=^{
        if(final&&[Prefs boolForKey:@"voiceExitCommands"]&&TIOIsVoiceExitCommand(copy)&&[Controller exitVoice])return;
        if(Controller.voiceExited)return;
        // The official app reopens the microphone automatically after a
        // response. Only recognized user speech, not audio-start, is a barge-in.
        if(copy.length&&[Prefs boolForKey:@"ttsEnabled"]){[Prefs setObject:@"user.asr" forKey:@"ttsLastReset"];[VoiceTTS cancel];[Controller dropOfficialVoice];}
        OriginalAsr(self,cmd,text,final,sid);
        [Controller acceptAsr:copy finished:final session:session listener:self];
    };
    if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);
}
#endif
// A new recording is a new sentence, also when its words and its session are those of the one before. Its answer is read in the
// language that is set now, where the text itself has none.
#if TIO_APPLE_AI
static void AudioStartHook(id self,SEL cmd) {
    TIOAssistantAudioWake();
    void (^work)(void)=^{TIONoNetworkAudioStart();TMMusicPauseForVoice();Controller.voiceExited=NO;VoiceTTS.fallbackLanguage=AddonUILanguage();[Controller.seenFinals removeAllObjects];[Controller.taskGate beginTurn];OriginalAudioStart(self,cmd);};
    TIONoNetworkSubmit(TIONoNetworkAudioEvent,self,NO,work);
}
#else
static void AudioStartHook(id self,SEL cmd) {
    TIOAssistantAudioWake();
    void (^work)(void)=^{TMMusicPauseForVoice();Controller.voiceExited=NO;VoiceTTS.fallbackLanguage=AddonUILanguage();[Controller.seenFinals removeAllObjects];[Controller.taskGate beginTurn];OriginalAudioStart(self,cmd);};
    if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);
}
#endif
#if TIO_APPLE_AI
static void NlpHook(id self,SEL cmd,id value) {
    void (^work)(void)=^{if(Controller.voiceExited)return;if(TIOTodoIsToolDispatching()){OriginalNlp(self,cmd,value);return;}if(TIONoNetworkNlp(self,value))return;TIOTodoObserveNlp(self,value);if(![Controller receiveNlp:value listener:self])OriginalNlp(self,cmd,[Controller observeOfficialVoice:value]);};
    void (^submit)(void)=^{TIONoNetworkSubmit(TIONoNetworkNlpEvent,self,TIOTodoIsToolDispatching(),work);};
    if(NSThread.isMainThread)submit();else dispatch_async(dispatch_get_main_queue(),submit);
}
#else
static void NlpHook(id self,SEL cmd,id value) {
    // Route decisions on the main queue to serialize ASR, cancellation and stream completion.
    void (^work)(void)=^{if(Controller.voiceExited)return;if(TIOTodoIsToolDispatching()){OriginalNlp(self,cmd,value);return;}TIOTodoObserveNlp(self,value);if(![Controller receiveNlp:value listener:self])OriginalNlp(self,cmd,[Controller observeOfficialVoice:value]);};
    if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);
}
#endif
#if TIO_APPLE_AI
static void CompleteHook(id self,SEL cmd) {
    TIOAssistantAudioResponseComplete();
    void (^work)(void)=^{CompletionEvents++;if(Controller.voiceExited)return;if(TIONoNetworkComplete(self))return;[Controller completeOfficialVoice];if(![Prefs integerForKey:@"mode"]||!(Controller.listener==self&&Controller.ownsTurn))OriginalComplete(self,cmd);};
    TIONoNetworkSubmit(TIONoNetworkCompleteEvent,self,NO,work);
}
#else
static void CompleteHook(id self,SEL cmd) {
    TIOAssistantAudioResponseComplete();
    void (^work)(void)=^{CompletionEvents++;if(Controller.voiceExited)return;[Controller completeOfficialVoice];if(![Prefs integerForKey:@"mode"]||!(Controller.listener==self&&Controller.ownsTurn))OriginalComplete(self,cmd);};
    if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);
}
#endif
static void AlwaysOnHook(id self,SEL cmd,id value) {
    OriginalAlwaysOn(self,cmd,value);
    if(![Prefs boolForKey:@"captureFinalText"]||![Get(value,@"finish") boolValue])return;
    NSString *text=String(Get(value,@"text")),*round=String(Get(value,@"roundId"));
    id r=Get(value,@"role");NSString *role=[r respondsToSelector:@selector(stringValue)]?[r stringValue]:String(r);
    NSString *identity=round.length?[NSString stringWithFormat:@"%@:%@",Controller.captureEpoch,round]:@"";
    dispatch_async(ArchiveQueue,^{NSError *error=nil;BOOL ok=[Archive recordText:text round:identity role:role at:NSDate.date error:&error];dispatch_async(dispatch_get_main_queue(),^{Diagnostic=ok?TIOText(@"全天智记最终文字已保存到扩展本机归档"):TIOText(@"全天智记归档失败，官方数据未改");});});
}

// A download-only host keeps one plain list on the root page: no tiles, no gear, no other page.
static BOOL FlatHub(void){return TIOHubIsFlat(TIOHostProfile());}
// About Turbo: only what is about Turbo as a whole. Each other topic is behind the (i) of the page it is about, and the
// build codes are under Developer › Feature codes.
static NSString *AboutBody(void){return TIOText(@"hub.info.body");}
// The (i) of Settings and of Developer: one topic per row that needs more than its title, under the row's name.
static NSString *PageHelp(NSString *page){
    if ([page isEqual:TIOHubPageSettings]) return [@[TIOText(@"hub.info.topic.mode"),TIOText(@"hub.info.topic.api"),TIOText(@"hub.info.topic.hermes"),TIOText(@"hub.info.topic.search"),TIOText(@"hub.info.topic.aboutMe"),
        TIOText(@"hub.info.topic.voice"),TIOText(@"hub.info.topic.pauseMusic"),TIOText(@"hub.info.topic.capture"),TIOText(@"hub.info.topic.history")] componentsJoinedByString:@"\n\n"];
    if ([page isEqual:TIOHubPageDeveloper]) {
        NSString *tools=TIOText(@"hub.info.topic.tools");
        return [@[TIOText(@"hub.info.topic.developer"),[NSString stringWithFormat:tools,TIOText(TIOKnowledgeEnabled()?@"hub.info.tools.active":@"hub.info.tools.inactive")]] componentsJoinedByString:@"\n\n"];
    }
    return nil;
}
// Answer with, as a turn would run now: whether Custom model can send (TIOCustomModelProblem, the stored endpoint, model
// and the key TIORequest reads), whether Hermes can (HermesReady), the Apple model and its fallback switch decide whether the stored choice answers
// (TIOAnswerModeInEffect). A build without Apple on-device never falls back to it.
static NSString *CustomModelProblem(void){NSString *endpoint=[Prefs stringForKey:@"endpoint"]?:@"";return TIOCustomModelProblem(endpoint,[Prefs stringForKey:@"model"]?:@"",ReadKey(endpoint));}
static BOOL AppleModelAvailable(void){
#if TIO_APPLE_AI
    return [TIOAppleModelAvailability()[@"available"] boolValue];
#else
    return NO;
#endif
}
// Apple's availability is asked only when the result depends on it (TIOAnswerModeNeedsApple): asking loads the Apple
// module, which Settings would otherwise do each time it is drawn.
static BOOL AppleModelAvailableFor(NSInteger mode,BOOL ready,BOOL fallback){return TIOAnswerModeNeedsApple(mode,ready,fallback)&&AppleModelAvailable();}
static BOOL AnswerModeReady(NSInteger mode){return mode==4?HermesReady():!CustomModelProblem();}
static NSInteger AnswerModeInEffect(NSInteger mode){
    BOOL ready=AnswerModeReady(mode),fallback=[Prefs boolForKey:@"appleFallback"];
    return TIOAnswerModeInEffect(mode,ready,AppleModelAvailableFor(mode,ready,fallback),fallback);
}
// The Custom model page's Save, with an address and a name that were checked. One key at a time: another address takes the old
// key along. NO when the Keychain doesn't take the new one, and then nothing changes.
static BOOL CustomModelSave(NSString *url,NSString *name,NSString *key){
    if(key.length&&!StoreKey(url,key))return NO;
    [Controller cancel];if(![[Prefs stringForKey:@"endpoint"] isEqual:url]||![[Prefs stringForKey:@"model"] isEqual:name])[Controller.history clear];
    [Prefs setObject:url forKey:@"endpoint"];[Prefs setObject:name forKey:@"model"];DropModelKeys(url);return YES;
}
// The keys go first, the one in use last: if the Keychain keeps one, the custom model stays as it is.
static BOOL CustomModelRemove(void){
    NSString *stored=[Prefs stringForKey:@"endpoint"]?:@"";
    if(!DropModelKeys(stored)||(stored.length&&!StoreKey(stored,@"")))return NO;
    [Controller cancel];[Controller.history clear];[Prefs removeObjectForKey:@"endpoint"];[Prefs removeObjectForKey:@"model"];return YES;
}
// The Hermes page's Save and the file below: nil, or the form's errors. One key at a time: another address takes the old
// key and the old tasks along.
static NSDictionary<NSString *,NSString *> *HermesSave(NSString *address,NSString *key){
    NSURL *base=TIOHermesBase(address),*old=HermesAddress();
    if(!base)return @{@"address":TIOText(@"hub.hermes.address.error")};
    NSString *now=base.absoluteString,*oldKey=old?ReadKey(old.absoluteString):@"";
    if(!TIOHermesKeyValid(key.length?key:ReadKey(now)))return @{@"key":TIOText(key.length?@"hub.hermes.key.error":@"hub.hermes.key.missing")};
    if(key.length&&!StoreKey(now,key))return @{@"key":TIOText(@"hub.form.keychainFailed")};
    [Controller cancel];
    if(old&&![old isEqual:base]){[Hermes() forgetAllWithKey:oldKey];StoreKey(old.absoluteString,@"");}
    else if(old&&key.length&&![key isEqual:oldKey])[Hermes() keyChanged];
    [Prefs setObject:now forKey:@"hermesAddress"];return nil;
}
// The key goes first: if the Keychain keeps it, nothing else changes.
static BOOL HermesRemove(void){
    NSURL *base=HermesAddress();NSString *key=base?ReadKey(base.absoluteString):@"";
    if(base&&!StoreKey(base.absoluteString,@""))return NO;
    [Controller cancel];[Hermes() forgetAllWithKey:key];[Prefs removeObjectForKey:@"hermesAddress"];
    if([Prefs integerForKey:@"mode"]==4)[Prefs setInteger:0 forKey:@"mode"];
    return YES;
}
// Documents/CuckooHermes.json, {"address":…,"key":…}, saves typing the key. The file goes whether or not it is accepted, and
// also when it cannot be read, so the key stays in the Keychain alone.
static void HermesImport(void){
    NSString *path=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/CuckooHermes.json"];
    NSDictionary *file=[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];if(![file[NSFileType] isEqual:NSFileTypeRegular])return;
    NSData *data=[file[NSFileSize] unsignedLongLongValue]<=8192?[NSData dataWithContentsOfFile:path]:NSData.data;
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];if(!data)return;
    NSDictionary *j=data.length?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
    if([j isKindOfClass:NSDictionary.class])HermesSave(String(j[@"address"]),String(j[@"key"]));
}
static TIOHermesHost *HermesHost(void){
    TIOHermesHost *host=[TIOHermesHost new];host.client=Hermes();host.address=^{return HermesAddress();};host.key=^(NSURL *base){return ReadKey(base.absoluteString);};
    host.save=^(NSString *address,NSString *key){return HermesSave(address,key);};host.remove=^{return HermesRemove();};host.chosen=^BOOL{return [Prefs integerForKey:@"mode"]==4;};
    return host;
}
// Clear conversation memory: also the conversation Hermes would go on with, its last answers and the questions that wait.
static void ClearHistory(void){
    [Controller cancel];[Controller.history clear];[Hermes() newConversation];[Hermes() clearAnswers];[Hermes() forgetWaiting];[Prefs setInteger:0 forKey:@"mode"];
}
// The Answer with choice that Test replies replaced, for as long as the app runs (the choice itself starts at the RayNeo
// assistant on every launch).
static NSInteger ModeBeforeTestReplies;

// The card rows, hidden for glasses that take no card (GlassesVersion.h); a group left with no row goes too.
static BOOL CardsRefused(NSString *key){return TIOCardsRefusedByGlasses()&&[@[@"dashboardEditor",@"dashboardCard",@"a2ui"] containsObject:key];}
static NSDictionary *WithoutRefusedCards(NSDictionary *group){
    NSArray *rows=[group[@"rows"] filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *row,NSDictionary *b){(void)b;return !CardsRefused(row[@"key"]);}]];
    if (rows.count==[group[@"rows"] count]) return group;
    if (!rows.count) return nil;
    NSMutableDictionary *copy=[group mutableCopy];copy[@"rows"]=rows;return copy;
}

@interface TIOPanel : UITableViewController
@property(nonatomic) TIORequest *testRequest;
@property(nonatomic,copy) NSString *page;
@property(nonatomic) NSArray<NSDictionary *> *sections;   // the table's groups; Home's tiles are in the header instead
@property(nonatomic) NSArray<NSDictionary *> *tileRows;
@property(nonatomic) TIOHubTop *top;
// Home while it is on screen: the strips and tiles follow what runs, at most once a second (-liveUpdate).
@property(nonatomic) NSTimer *liveTimer;
@property(nonatomic) NSTimeInterval liveAt;
@property(nonatomic) BOOL liveQueued,onScreen;
@property(nonatomic) NSTimer *askTimer;   // waits for the answer of -askGlasses:from:
// Home's Recordings tile: the Audio list's count from the last read (each refresh reads it again, off the main queue).
@property(nonatomic) NSNumber *recordingFiles;
@property(nonatomic) BOOL countingRecordings;
- (void)openKey:(NSString *)key;
- (void)askGlasses:(dispatch_block_t)open from:(UIViewController *)page;
@end

@implementation TIOPanel
- (BOOL)home {return !self.page.length&&!FlatHub();}
// The card says only what is already in memory: whether the glasses are connected now, the last lock QUERY, and the
// last battery readout or charge limit reply. Showing it starts no read. It names no firmware: that needs a current answer to
// the status question (FirmwareNames.h), and the card asks none. Developer › Glasses runtime names it.
- (TIOKitGlassesInfo *)glassesInfo {
    TIOKitGlassesInfo *info=[TIOKitGlassesInfo new];info.name=TIOText(@"hub.card.name");
    // The pill follows the stock app's own link events (ProtocolContext.h): a device id alone stays set while the
    // glasses are out of range or off. Before the first such event in this process, a device the stock app has sent to
    // counts as connected, as the stock app only sends over a live link.
    BOOL seen=TIOProtocolConnectedDevice().length>0;TIOProtocolLink link=TIOProtocolLinkState();
    BOOL connected=link==TIOProtocolLinkUp||(link==TIOProtocolLinkUnknown&&seen);
    info.status=connected?TIODesignStatusOk:TIODesignStatusNeutral;info.statusWord=TIOText(connected?@"hub.card.connected":@"hub.card.notConnected");
    info.opens=self.home;info.gauges=[self.page isEqual:TIOHubPageGlasses];
    // A host with the flat list asks the glasses nothing for its card, and glasses that aren't known say nothing: name and pill only.
    if (seen&&!FlatHub()&&!TIOGlassesOpen()) info.statusLine=TIOText(TDGlassesAsking()?@"ota.look.reading":@"hub.ask.card");
    if (!TIOProtocolDevice().length||FlatHub()) return info;
    NSString *lock=TIOGlassesLockHubStatus();
    if (lock.length) info.detail=[lock isEqual:TIOText(@"lock.state.off")]?TIOText(@"hub.card.lockOff"):lock;
    NSInteger left=TIOKitNoBattery,right=TIOKitNoBattery;NSString *line=nil;
    TIOBatteryCachedState(&left,&right,&line);
    info.leftPercent=left>=0?left:TIOKitNoBattery;info.rightPercent=right>=0?right:TIOKitNoBattery;info.statusLine=line;
    return info;
}
// A tile shows a state only when one is known and cheap: the focus timer's time, a running trip ("Running"), the song the
// player follows (Playing or Paused) and how many audio files the Recordings page lists. Never a description. Camera and
// Live captions have none: each stops when its page leaves the screen, so neither runs while Home shows. Its title is one
// line (TIOHubTileTitle), so the tiles have one height.
- (NSArray<TIOKitTile *> *)tiles {
    NSMutableArray<TIOKitTile *> *tiles=[NSMutableArray new];__weak typeof(self) weak=self;
    for (NSDictionary *row in self.tileRows) {
        NSString *key=row[@"key"],*state=nil;BOOL live=NO;
        if ([key isEqual:@"focus"]) {NSDictionary *facts=[self factsForKey:key];state=TIOHubValue(key,facts);live=[facts[@"focusRemaining"] doubleValue]>0;}
        if ([key isEqual:@"music"]||[key isEqual:@"recordings"]) {NSDictionary *facts=[self factsForKey:key];state=TIOHubValue(key,facts);live=[facts[@"musicPlaying"] boolValue];}
#if TIO_MAPKIT_ENABLED
        if ([key isEqual:@"navigation"]) live=TIONavigationService.existing.summary.running;
#endif
        TIOKitTile *tile=[TIOKitTile tileWithSymbol:row[@"icon"] section:[row[@"tint"] integerValue] title:TIOHubTileTitle(row) state:state live:live open:^{[weak openKey:key];}];
        tile.identifier=[@"hub-" stringByAppendingString:key];[tiles addObject:tile];
    }
    return tiles;
}
// What runs now, one strip each; tapping a strip opens the function's page. A trip's End ends it as the page's End does,
// with no confirm. The focus timer's stop lives on its own page behind a confirm (FocusUI.inc), so its strip has no End.
- (NSArray<TIOKitRunningItem *> *)runningItems {
    NSMutableArray<TIOKitRunningItem *> *items=[NSMutableArray new];__weak typeof(self) weak=self;
#if TIO_MAPKIT_ENABLED
    NSDictionary *trip=TIONavigationStrip(TIONavigationService.existing.summary);
    if (trip) {
        // One STOP: a trip that is already over is not ended again (a second press before the strip goes).
        TIOKitRunningItem *item=[TIOKitRunningItem itemWithSymbol:trip[@"symbol"] title:trip[@"title"] detail:trip[@"detail"] end:^{TIONavigationEndOutsidePage(TIONavigationService.existing);}];
        item.open=^{[weak openKey:@"navigation"];};item.identifier=@"hub-running-navigation";[items addObject:item];
    }
#endif
    NSDictionary *focus=[self factsForKey:@"focus"];
    if ([focus[@"focusRemaining"] doubleValue]>0) {
        TIOKitRunningItem *item=[TIOKitRunningItem itemWithSymbol:@"timer" title:TIOText(@"hub.row.focus") detail:TIOHubValue(@"focus",focus) end:nil];
        item.open=^{[weak openKey:@"focus"];};item.identifier=@"hub-running-focus";[items addObject:item];
    }
    [items addObjectsFromArray:TIOHermesStrips(Hermes(),self,^{[weak openKey:@"hermes"];})];
    return items;
}
// Home while it is on screen: the strips and the tiles' state lines change in place, never by a table reload, at most
// once a second; a strip that appears or goes away (a trip or the timer starts or ends) does so at once. The timer runs
// only while Home is on screen and something runs.
- (void)liveUpdate {
    if (!self.home||!self.top.grid) return;
    NSArray<TIOKitRunningItem *> *items=[self runningItems];NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    BOOL same=[[items valueForKey:@"identifier"] isEqual:[self.top.running.items valueForKey:@"identifier"]];
    if (same&&now-self.liveAt<1) {
        if (!self.liveQueued) {self.liveQueued=YES;__weak typeof(self) weak=self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((self.liveAt+1-now)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{weak.liveQueued=NO;[weak liveUpdate];});}
        return;
    }
    // The header is measured again; it is set again only when a strip came, went or changed its height.
    self.liveAt=now;[self.top setRunningItems:items];self.top.grid.tiles=[self tiles];[self fitHeader];
    [self followLive];
}
// Also while the Music tile shows a song the player follows, so Playing and Paused stay current on Home.
- (void)followLive {
    BOOL want=self.home&&self.onScreen&&(self.top.running.items.count>0||TMMusicHubFacts()!=nil);
    if (want&&!self.liveTimer) {__weak typeof(self) weak=self;self.liveTimer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){[weak liveUpdate];}];}
    else if (!want) {[self.liveTimer invalidate];self.liveTimer=nil;}
}
- (void)viewDidAppear:(BOOL)animated {[super viewDidAppear:animated];self.onScreen=YES;[self followLive];[self readTextSize];}
- (void)viewDidDisappear:(BOOL)animated {[super viewDidDisappear:animated];self.onScreen=NO;[self followLive];}
// The stock app reported the link going up or down: only the card changes (a -refresh would ask the Glasses page's lock bits).
- (void)linkChanged {if (!self.top) return;self.top.card.info=[self glassesInfo];[self fitHeader];}
// What TIOHubValue needs for one row, read from the phone's own settings and memory.
- (NSDictionary *)factsForKey:(NSString *)key {
    if ([key isEqual:@"language"]) return @{@"language":TIOUILanguageOverride()?:@"auto"};
    if ([key isEqual:@"languageStatus"]) return @{@"languageStatus":TIOLanguageFlagStatus()[@"state"]?:@""};
    // Answer with names what answers now, which is not always what was chosen (AnswerModeInEffect).
    if ([key isEqual:@"mode"]) return @{@"mode":@(AnswerModeInEffect([Prefs integerForKey:@"mode"]))};
    if ([key isEqual:@"api"]) return @{@"model":[Prefs stringForKey:@"model"]?:@""};
    if ([key isEqual:@"hermes"]) return @{@"hermesReady":@(HermesReady())};
    if ([key isEqual:@"search"]) return @{@"searchKey":@(ReadKey(@"https://api.search.tinyfish.ai").length>0),@"searchOn":@([Prefs boolForKey:@"tinyfishEnabled"])};
    if ([key isEqual:@"knowledge"]) return TIOKnowledgeEnabled()?@{@"knowledgeAgent":TIOSelectedAgent()}:@{};
    if ([key isEqual:@"aboutMe"]) return @{@"aboutMe":[Prefs stringForKey:@"aboutMe"]?:@""};
    if ([key isEqual:@"ttsSpeed"]) return @{@"ttsSpeed":@(TIOVoiceTTSSpeedMultiplier(Prefs))};
    if ([key isEqual:@"history"]) return @{@"history":@([Controller.history snapshot].count)};
    if ([key isEqual:@"status"]) return @{@"hooks":@(HooksReady)};
    if ([key isEqual:@"focus"]) {
        NSUserDefaults *focus=[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.focus"];
        return @{@"focusRemaining":@([focus doubleForKey:@"end"]-NSDate.date.timeIntervalSince1970),@"focusMinutes":@([focus integerForKey:@"minutes"])};
    }
    if ([key isEqual:@"music"]) return TMMusicHubFacts()?:@{};
    if ([key isEqual:@"recordings"]) return self.recordingFiles?@{@"recordingFiles":self.recordingFiles}:@{};
    NSString *text=nil;
    if ([key isEqual:@"glassesLock"]) text=TIOGlassesLockHubStatus();
    else if ([key isEqual:@"chargeLimit"]) text=TIOChargeLimitValue();
    else if ([key isEqual:@"reminders"]) text=TIORemindersHubStatus();
    else if ([key isEqual:@"textSize"]) text=TIOTextSizeValue();
    else if ([key isEqual:@"board"]) text=TIOBoardHubValue();
    else if ([key isEqual:@"firmwareExport"]) text=TIOFirmwareExportHubStatus();
    else if ([key isEqual:@"experimentalOTA"]) {
        NSDictionary *snapshot=TIOOTAWizardSnapshot(@{@"flash":TIOOTAFlashStatus()?:@{},@"feed":TIOExperimentalOTAFeedStatus()?:@{},@"guard":TIOOTAGuardStatus()?:@{},@"prefs":NSUserDefaults.standardUserDefaults.dictionaryRepresentation?:@{},@"startRefused":@(TIOHostAsksFirst()&&TIOGlassesKnown.shared.startRefused)});
        NSString *statusKey=TIOOTAWizardHubStatusKey(snapshot);
        text=[statusKey isEqual:@"ota.hub.download"] ? [NSString stringWithFormat:TIOText(statusKey),TIOOTAFormatClock([snapshot[@"downloadSecondsLeft"] integerValue])] : TIOText(statusKey);
    }
#if TIO_WIRE_LOG
    else if ([key isEqual:@"wireLog"]) text=TIOWireLogStatusLine();
#endif
#if TIO_APPLE_AI
    else if ([key isEqual:@"appleAI"]) text=TIOAppleAIStatusLine();
#endif
    return text?@{@"text":text}:@{};
}
// Home and the Glasses page start with the status card; Home adds the running strips and the tiles under it.
- (void)updateTop {
    if (self.page.length&&![self.page isEqual:TIOHubPageGlasses]) {self.tableView.tableHeaderView=nil;self.top=nil;return;}
    TIOKitGlassesInfo *info=[self glassesInfo];NSArray<TIOKitTile *> *tiles=self.home?[self tiles]:nil;
    if (!self.top) {
        self.top=[[TIOHubTop alloc]initWithInfo:info tiles:tiles];
        [self.top.card addTarget:self action:@selector(openGlasses) forControlEvents:UIControlEventTouchUpInside];
    } else {self.top.card.info=info;if(tiles)self.top.grid.tiles=tiles;}
    if (self.home) {[self.top setRunningItems:[self runningItems]];self.liveAt=NSProcessInfo.processInfo.systemUptime;[self followLive];}
    self.tableView.tableHeaderView=self.top;[self fitHeader];
}
// Home: the gear opens Settings, and the close button stays (TIOHubNavigation adds it). A host with the flat list has no
// Settings, so its root keeps the (i) with the About Turbo text. Settings and Developer have their own (i).
- (void)updateBar {
    UINavigationItem *item=self.navigationItem;
    if (self.home) {
        UIBarButtonItem *gear=nil;for (UIBarButtonItem *b in item.rightBarButtonItems) if (b.tag==7923) gear=b;
        if (!gear) {
            gear=[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:self action:@selector(openSettings)];
            gear.tag=7923;gear.accessibilityIdentifier=@"hub-settings";item.rightBarButtonItems=[(item.rightBarButtonItems?:@[]) arrayByAddingObject:gear];
        }
        gear.accessibilityLabel=TIOText(@"hub.page.settings");
    } else if (!self.page.length) TIOAttachInfo(self,TIOText(@"hub.row.about"),AboutBody());
    else {NSString *help=PageHelp(self.page);if (help) TIOAttachInfo(self,TIOHubPageTitle(self.page,TIOHostProfile()),help);}
}
- (void)fitHeader {
    UIView *header=self.tableView.tableHeaderView;CGFloat width=self.tableView.bounds.size.width;
    if (!header||width<=0) return;
    CGSize size=[header systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    if (fabs(header.frame.size.height-size.height)>.5||fabs(header.frame.size.width-width)>.5) {header.frame=CGRectMake(0,0,width,size.height);self.tableView.tableHeaderView=header;}
}
- (void)viewDidLayoutSubviews {[super viewDidLayoutSubviews];[self fitHeader];}
- (void)refresh {
    NSString *profile=TIOHostProfile();NSMutableArray<NSDictionary *> *groups=[NSMutableArray new];NSArray<NSDictionary *> *tiles=@[];
    for (NSDictionary *found in TIOHubSectionsForProfile(self.page,profile)) {NSDictionary *group=WithoutRefusedCards(found);if (!group) continue;if ([group[@"group"] integerValue]==TIOHubGroupTiles) tiles=group[@"rows"];else [groups addObject:group];}
    self.sections=groups;self.tileRows=tiles;
    // The Glasses lock row is always shown: hiding it on a stale or refused caps sample would lose Unlock
    // exactly while locked. Its page explains when the glasses are missing or lack the lock. Only a page that has the
    // row asks for the capability bits: the Glasses page, never Home and never the download-only host.
    if ([[groups valueForKeyPath:@"@unionOfArrays.rows.key"] containsObject:@"glassesLock"]) TIOGlassesLockHubRefresh();
    self.title=TIOHubPageTitle(self.page,profile);
    [self updateBar];[self updateTop];
    [self.tableView reloadData];
    if (self.home) [self countRecordings];
    [self readTextSize];
}
// Only while the page with the row is on screen: the layout page shares the link and asks for itself.
- (void)readTextSize {if (self.onScreen&&[[self.sections valueForKeyPath:@"@unionOfArrays.rows.key"] containsObject:@"textSize"]) TIOTextSizeRead();}
// The status sample says whether these glasses have the text size, and may come after the page was opened.
- (void)glassesAnswered {[self textSizeChanged];[self readTextSize];}
// The Recordings tile's count, read again at each refresh of Home: the RayNeo app adds files while Turbo is closed.
- (void)countRecordings {
    if (self.countingRecordings) return;
    self.countingRecordings=YES;__weak typeof(self) weak=self;
    TIORecordingsCountAudio(^(NSUInteger count){
        typeof(self) s=weak;if (!s) return;
        s.countingRecordings=NO;if ([s.recordingFiles isEqual:@(count)]) return;
        s.recordingFiles=@(count);if (s.home&&s.top.grid) {s.top.grid.tiles=[s tiles];[s fitHeader];}
    });
}
- (void)viewDidLoad {
    [super viewDidLoad];self.page=self.page?:@"";TIOStyleResearchTable(self);
    self.tableView.tableHeaderView=nil;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(cancelPanelTest) name:@"TIOResearchClosed" object:nil];
    for (NSString *name in @[@"TIOHubReload",TIOUILanguageDidChangeNotification,UIApplicationDidBecomeActiveNotification,TIOProtocolDeviceDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:name object:nil];
    // The glasses confirm a language about two seconds after a choice or a return to the app; Developer's row that says so
    // follows without a -refresh (which would ask the Glasses page's lock bits again).
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(languageFlagChanged) name:TIOLanguageFlagDidChangeNotification object:nil];
    // The same for the charge limit: its row and the card's battery line follow a change, a reply or a retry.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(chargeLimitChanged) name:TIOChargeLimitDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(textSizeChanged) name:TIOTextSizeDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(boardChanged) name:TIOBoardDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(glassesAnswered) name:TDGlassesStatusDidChangeNotification object:nil];
#if TIO_MAPKIT_ENABLED
    // A running trip shows on Home's strip and Navigation tile. Not -refresh: on the Glasses page it would also ask for the
    // lock bits. The service posts at once for a start or an end and at most once a second for its numbers.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(liveUpdate) name:TIONavigationServiceDidChangeNotification object:nil];
#endif
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(liveUpdate) name:TIOHermesDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(linkChanged) name:TIOProtocolLinkDidChangeNotification object:nil];
    [self refresh];
}
- (void)languageFlagChanged {[self reloadRow:@"languageStatus"];}
- (void)chargeLimitChanged {[self linkChanged];[self reloadRow:@"chargeLimit"];}
- (void)textSizeChanged {[self reloadRow:@"textSize"];}
- (void)boardChanged {[self reloadRow:@"board"];}
- (void)reloadRow:(NSString *)key {
    [self.sections enumerateObjectsUsingBlock:^(NSDictionary *group,NSUInteger section,BOOL *stop){
        [group[@"rows"] enumerateObjectsUsingBlock:^(NSDictionary *row,NSUInteger index,BOOL *inner){
            if ([row[@"key"] isEqual:key]) [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:(NSInteger)index inSection:(NSInteger)section]] withRowAnimation:UITableViewRowAnimationNone];
        }];
    }];
}
- (void)viewWillAppear:(BOOL)animated {[super viewWillAppear:animated];[self refresh];}
- (void)cancelPanelTest {[_testRequest cancel];_testRequest=nil;}
- (void)dealloc {[NSNotificationCenter.defaultCenter removeObserver:self];[_testRequest cancel];[_liveTimer invalidate];}
- (void)close {[_testRequest cancel];[self dismissViewControllerAnimated:YES completion:nil];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {return self.sections.count;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {return [self.sections[section][@"rows"] count];}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {NSString *title=self.sections[section][@"title"];return title.length?title:nil;}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {NSString *footer=self.sections[section][@"footer"];return footer.length?footer:nil;}
// Rows: title left and the current state right. A switch for an on/off setting, an accent command for a test or an
// export, a greyed row with the reason when it cannot work here; no icons and nothing under the title.
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *row=self.sections[ip.section][@"rows"][ip.row];NSString *key=row[@"key"],*title=row[@"title"];
    UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    NSDictionary<NSString *,NSArray<NSString *> *> *toggles=@{@"tts":@[@"ttsEnabled",NSStringFromSelector(@selector(ttsToggle:))],
        @"exit":@[@"voiceExitCommands",NSStringFromSelector(@selector(voiceExit:))],@"capture":@[@"captureFinalText",NSStringFromSelector(@selector(capture:))]};
    NSArray<NSString *> *toggle=toggles[key];
    if ([key isEqual:@"exit"]&&!VoiceExitReady) TIOKitUnavailableRow(cell,title,TIOHubValue(key,@{}));
    // Stored by AssistantAudio.m alone (unset reads as on); the next answer follows it.
    else if ([key isEqual:@"pauseMusic"]) TIOKitSwitchRow(cell,title,TIOAssistantAudioPausesMusic(),^(BOOL on){TIOAssistantAudioSetPausesMusic(on);});
    // The test responder, out of Answer with: on selects it as that list did; off goes back to the choice it replaced.
    else if ([key isEqual:@"testReplies"]) {__weak typeof(self) weak=self;TIOKitSwitchRow(cell,title,[Prefs integerForKey:@"mode"]==1,^(BOOL on){[weak setTestReplies:on];});}
    else if (toggle) {UISwitch *control=TIOKitSwitchRow(cell,title,[Prefs boolForKey:toggle[0]],^(BOOL on){});[control addTarget:self action:NSSelectorFromString(toggle[1]) forControlEvents:UIControlEventValueChanged];}
    else if ([@[@"ttsTest",@"archive"] containsObject:key]) TIOKitActionRow(cell,title);
    // Stored on the glasses: the row says where the level is, as the Battery page's does; glasses without the limit say why.
    else if ([key isEqual:@"chargeLimit"]) {
        NSString *why=TIOChargeLimitUnavailableReason();
        if (why) TIOKitUnavailableRow(cell,title,why);
        else {TIOKitSaveState state=TIOChargeLimitSaveState();TIOKitValueRow(cell,title,TIOHubValue(key,[self factsForKey:key]));
            TIOKitRowSetDetail(cell,state==TIOKitSaveFailed?TIOChargeLimitNote():nil);TIOKitRowSetSaveState(cell,state,state==TIOKitSaveFailed?^{TIOChargeLimitRetry();}:nil);}
    }
    // Greyed with the reason until the glasses report the shell's caps bit (GlassesShellUI.h).
    else if ([key isEqual:@"glassesShell"]) {NSString *why=TIOGlassesShellUnavailableReason();if (why) TIOKitUnavailableRow(cell,title,why);else TIOKitValueRow(cell,title,nil);}
    else if ([key isEqual:@"textSize"]) {
        NSString *why=TIOTextSizeUnavailableReason();
        if (why) TIOKitUnavailableRow(cell,title,why);
        else {TIOKitSaveState state=TIOTextSizeSaveState();TIOKitValueRow(cell,title,TIOHubValue(key,[self factsForKey:key]));
            TIOKitRowSetSaveState(cell,state,state==TIOKitSaveFailed?^{TIOTextSizeRetry();}:nil);}
    }
    else TIOKitValueRow(cell,title,TIOHubValue(key,[self factsForKey:key]));
    cell.accessibilityIdentifier=[@"hub-" stringByAppendingString:key];
    return cell;
}

// Voice speed: the five steps of TIOVoiceTTSSpeedMultiplier. The page stays open after a choice, so Play sample speaks
// the test sentence at the speed just chosen.
- (void)ttsSpeed {
    NSArray<NSString *> *titles=@[@"0.9×",@"1.0×",@"1.2×",@"1.35×",@"1.5×"];
    NSArray<NSString *> *details=@[TIOText(@"hub.ttsSpeed.slower"),TIOText(@"hub.ttsSpeed.normal"),TIOText(@"hub.ttsSpeed.default"),TIOText(@"hub.ttsSpeed.faster"),TIOText(@"hub.ttsSpeed.fastest")];
    NSMutableArray<TIOKitChoice *> *choices=[NSMutableArray new];
    for (NSUInteger step=0;step<titles.count;step++) [choices addObject:[TIOKitChoice choiceWithTitle:titles[step] detail:details[step]]];
    TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:choices current:TIOVoiceTTSSpeedStep(Prefs)];__weak typeof(self) weak=self;
    TIOKitChoiceController *page=[[TIOKitChoiceController alloc]initWithTitle:TIOText(@"hub.row.ttsSpeed") model:model footer:nil chose:^(NSInteger step){[Prefs setInteger:step forKey:@"ttsSpeedStep"];[weak.tableView reloadData];}];
    [page setActionTitle:TIOText(@"hub.ttsSpeed.sample") run:^(NSInteger step){[weak testTTS];}];
    [self.navigationController pushViewController:page animated:YES];
}
- (void)ttsToggle:(UISwitch *)sender {[Prefs setBool:sender.on forKey:@"ttsEnabled"];if(!sender.on)[VoiceTTS cancel];[self.tableView reloadData];}
- (void)testTTS {
    [Prefs setObject:TIOText(@"已触发固定短句测试") forKey:@"ttsTestDiagnostic"];
    if(!TTSOn()){Alert(TIOText(@"hub.ttsTest.off.title"),TIOText(@"hub.ttsTest.off.message"));return;}
    [Prefs setObject:@"manual.test" forKey:@"ttsLastReset"];
    [VoiceTTS beginTurn];[VoiceTTS appendFullText:@"Cuckoo OS voice test. 这是咕咕OS中文语音测试。" /*i18n:keep*/ finished:YES];
    [Prefs setObject:VoiceTTS.status?:@"" forKey:@"ttsTestImmediate"];
    [self.tableView reloadData];
    __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{[Prefs setObject:VoiceTTS.status?:@"" forKey:@"ttsTestDiagnostic"];[weak.tableView reloadData];});
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{[Prefs setObject:VoiceTTS.status?:@"" forKey:@"ttsTestDiagnostic"];[weak.tableView reloadData];});
}
- (void)voiceExit:(UISwitch *)sender {[Prefs setBool:sender.on forKey:@"voiceExitCommands"];}
// About me: one field that wraps over as many lines as the text needs, saved with the existing rule (white space folded
// to single spaces, at most 500 characters); the field then shows the text as stored.
- (void)configureAboutMe {
    NSString *saved=[Prefs stringForKey:@"aboutMe"]?:@"";__block __weak TIOKitFormController *weakForm=nil;__block __weak TIOKitFormItem *weakClear=nil;
    TIOKitFormField *field=[TIOKitFormField fieldWithKey:@"aboutMe" label:TIOText(@"hub.aboutMe.label") text:saved];field.placeholder=TIOText(@"hub.aboutMe.placeholder");
    TIOKitFormItem *clear=[TIOKitFormItem destructiveItemWithTitle:TIOText(@"common.clear") run:^{
        TIOKitFormController *form=weakForm;if(!form)return;
        TIOConfirm(form,TIOText(@"hub.aboutMe.clear.title"),nil,TIOText(@"common.clear"),YES,^{
            [Prefs removeObjectForKey:@"aboutMe"];TIOSetUserProfile(nil);
            [form.model fieldForKey:@"aboutMe"].text=@"";weakClear.enabled=NO;[form reloadForm];
        });
    }];
    clear.enabled=saved.length>0;weakClear=clear;
    TIOKitFormSave save=^(NSDictionary<NSString *,NSString *> *values,void (^done)(NSDictionary<NSString *,NSString *> *)){
        NSString *v=TIOSanitizeAboutMe(values[@"aboutMe"]);if(v.length)[Prefs setObject:v forKey:@"aboutMe"];else [Prefs removeObjectForKey:@"aboutMe"];TIOSetUserProfile(v);
        done(nil);
        TIOKitFormController *form=weakForm;[form.model fieldForKey:@"aboutMe"].text=v;weakClear.enabled=v.length>0;[form reloadForm];
    };
    TIOKitFormController *form=[[TIOKitFormController alloc]initWithTitle:TIOText(@"hub.row.aboutMe") sections:@[
        [TIOKitFormSection sectionWithHeader:nil footer:TIOText(@"hub.aboutMe.footer") items:@[[TIOKitFormItem itemWithField:field]]],
        [TIOKitFormSection sectionWithHeader:nil footer:nil items:@[clear]]] save:save];
    weakForm=form;[self.navigationController pushViewController:form animated:YES];
}
// Web search: the key in the Keychain, a switch that turns search off and keeps the key, the existing test with its
// result under the button, and Remove key behind a confirm. The switch needs a saved key; the first key saved turns
// search on, as Save and enable did, and a key saved later leaves the switch where it is.
- (void)configureSearch {
    NSString *host=@"https://api.search.tinyfish.ai";BOOL hasKey=ReadKey(host).length>0;__weak typeof(self) weak=self;
    __block __weak TIOKitFormController *weakForm=nil;__block __weak TIOKitFormItem *weakRemove=nil;
    TIOKitFormField *key=[TIOKitFormField secretFieldWithKey:@"key" label:TIOText(@"hub.form.apiKey") saved:hasKey];key.placeholder=@"sk-tinyfish-…";
    NSString *badKey=TIOText(@"hub.search.key.error");
    BOOL (^wellFormed)(NSString *)=^BOOL(NSString *text){return [text hasPrefix:@"sk-tinyfish-"]&&[text rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location==NSNotFound;};
    key.check=^NSString *(NSString *text){return !text.length||wellFormed(text)?nil:badKey;};
    TIOKitFormItem *test=[TIOKitFormItem actionItemWithTitle:TIOText(@"hub.search.test") run:^(NSDictionary<NSString *,NSString *> *values,void (^done)(NSString *,BOOL)){
        TIOPanel *panel=weak;
        if(!panel||![Prefs boolForKey:@"tinyfishEnabled"]||!ReadKey(host).length){done(TIOText(@"hub.search.test.off"),NO);return;}
        [panel.testRequest cancel];TIORequest *request=[TIORequest new];panel.testRequest=request;__weak TIORequest *weakRequest=request;NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
        request.update=^(NSString *text,BOOL finished,NSString *error){
            if(!finished)return;
            TIORequest *ran=weakRequest;NSUInteger searches=ran.searchCount;TIOPanel *owner=weak;if(ran&&owner.testRequest==ran)owner.testRequest=nil;
            done(TIOSearchTestResult(error,searches,NSProcessInfo.processInfo.systemUptime-start),!error&&searches>0);
        };
        [request startQuestion:@"Search the web for the official address of the TinyFish Search API and answer in one sentence with the official source URL."];
    }];
    TIOKitFormItem *toggle=[TIOKitFormItem switchItemWithTitle:TIOText(@"hub.row.search") on:hasKey&&[Prefs boolForKey:@"tinyfishEnabled"] changed:^(BOOL on){[Prefs setBool:on forKey:@"tinyfishEnabled"];[Controller cancel];}];
    NSString *noKey=TIOText(@"hub.status.search.nokey");toggle.enabled=hasKey;toggle.detail=hasKey?nil:noKey;
    TIOKitFormItem *remove=[TIOKitFormItem destructiveItemWithTitle:TIOText(@"hub.search.remove") run:^{
        TIOKitFormController *form=weakForm;if(!form)return;
        TIOConfirm(form,TIOText(@"hub.search.remove.title"),TIOText(@"hub.search.remove.message"),TIOText(@"hub.form.remove"),YES,^{
            [Controller cancel];[Prefs setBool:NO forKey:@"tinyfishEnabled"];BOOL ok=StoreKey(host,@"");
            if(!ok)Alert(TIOText(@"未移除"),TIOText(@"钥匙串删除失败；搜索已关闭。"));
            BOOL left=ReadKey(host).length>0;[form.model fieldForKey:@"key"].saved=left;toggle.on=NO;toggle.enabled=left;toggle.detail=left?nil:noKey;weakRemove.enabled=left;[form reloadForm];
        });
    }];
    remove.enabled=hasKey;weakRemove=remove;
    TIOKitFormSave save=^(NSDictionary<NSString *,NSString *> *values,void (^done)(NSDictionary<NSString *,NSString *> *)){
        NSString *typed=values[@"key"]?:@"";BOOL first=!ReadKey(host).length;
        if(!wellFormed(typed)){done(@{@"key":badKey});return;}
        if(!StoreKey(host,typed)){done(@{@"key":TIOText(@"hub.form.keychainFailed")});return;}
        [Controller cancel];if(first)[Prefs setBool:YES forKey:@"tinyfishEnabled"];
        done(nil);
        toggle.enabled=YES;toggle.detail=nil;toggle.on=[Prefs boolForKey:@"tinyfishEnabled"];weakRemove.enabled=YES;[weakForm reloadForm];
    };
    TIOKitFormController *form=[[TIOKitFormController alloc]initWithTitle:TIOText(@"hub.row.search") sections:@[
        [TIOKitFormSection sectionWithHeader:TIOText(@"hub.form.connection") footer:nil items:@[[TIOKitFormItem itemWithField:key],test]],
        [TIOKitFormSection sectionWithHeader:TIOText(@"hub.form.use") footer:TIOText(@"hub.search.footer") items:@[toggle]],
        [TIOKitFormSection sectionWithHeader:nil footer:nil items:@[remove]]] save:save];
    weakForm=form;[self.navigationController pushViewController:form animated:YES];
}
- (void)capture:(UISwitch *)sender {
    if(!sender.on){[Prefs setBool:NO forKey:@"captureFinalText"];return;}
    sender.on=NO;
    TIOConfirm(self,TIOText(@"hub.confirm.capture.title"),TIOText(@"hub.alert.capture.message"),TIOText(@"hub.confirm.capture.action"),NO,^{Controller.captureEpoch=NSUUID.UUID.UUIDString;[Prefs setBool:YES forKey:@"captureFinalText"];[self.tableView reloadData];});
}
// Custom model: a form page. Save keeps the existing rules (an HTTPS chat/completions address, a model name, the key in
// the Keychain under that address) and clears the conversation memory when the address or the model changes. It no
// longer resets Answer with: the switch here sets the same mode the Answer with page does, and needs a saved address.
// Deep thinking is on unless the stored "disable thinking" preference is set; the preference keeps its meaning.
- (void)configure {
    NSString *saved=[Prefs stringForKey:@"endpoint"]?:@"",*probe=TIOText(@"测试");__weak typeof(self) weak=self;
    __block __weak TIOKitFormController *weakForm=nil;__block __weak TIOKitFormItem *weakRemove=nil;
    NSString *badModel=TIOText(@"hub.api.model.error");
    // The rule the address breaks, by name (TIOEndpointProblem), not one sentence for all of them.
    NSString *(^badEndpoint)(NSString *)=^NSString *(NSString *text){NSString *problem=TIOEndpointProblem(text?:@"");return problem?TIOText([@"hub.api.endpoint.error." stringByAppendingString:problem]):nil;};
    TIOKitFormField *endpoint=[TIOKitFormField fieldWithKey:@"endpoint" label:TIOText(@"hub.api.endpoint") text:saved];
    endpoint.literal=YES;endpoint.keyboardType=UIKeyboardTypeURL;endpoint.placeholder=@"https://…/v1/chat/completions";
    endpoint.check=^NSString *(NSString *text){return badEndpoint(text);};
    TIOKitFormField *model=[TIOKitFormField fieldWithKey:@"model" label:TIOText(@"hub.api.model") text:[Prefs stringForKey:@"model"]];
    model.literal=YES;model.placeholder=TIOText(@"hub.api.model.placeholder");
    model.check=^NSString *(NSString *text){return TIOChatRequest(text,probe)?nil:badModel;};
    TIOKitFormField *key=[TIOKitFormField secretFieldWithKey:@"key" label:TIOText(@"hub.form.apiKey") saved:saved.length&&ReadKey(saved).length];
    key.placeholder=TIOText(@"hub.form.keyPlaceholder");
    // The existing API test, sent to what is typed: a key typed here, else the one saved for the typed address.
    TIOKitFormItem *test=[TIOKitFormItem actionItemWithTitle:TIOText(@"hub.api.test") run:^(NSDictionary<NSString *,NSString *> *values,void (^done)(NSString *,BOOL)){
        TIOPanel *panel=weak;NSString *url=TIOValidateEndpoint(values[@"endpoint"]?:@"").absoluteString,*name=values[@"model"]?:@"";
        if(!panel||!url.length){done(badEndpoint(values[@"endpoint"])?:TIOText(@"hub.api.endpoint.error.invalid"),NO);return;}
        if(!TIOChatRequest(name,probe)){done(badModel,NO);return;}
        NSString *secret=values[@"key"].length?values[@"key"]:ReadKey(url);
        if(!secret.length){done(TIOText(@"hub.api.test.noKey"),NO);return;}
        [panel.testRequest cancel];TIORequest *request=[TIORequest new];request.config=@{@"endpoint":url,@"model":name,@"key":secret};panel.testRequest=request;
        __weak TIORequest *weakRequest=request;NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
        request.update=^(NSString *text,BOOL finished,NSString *error){
            if(!finished)return;
            TIORequest *ran=weakRequest;TIOPanel *owner=weak;if(ran&&owner.testRequest==ran)owner.testRequest=nil;
            NSString *format=TIOText(@"hub.api.test.ok");
            if(error)done(error,NO);else done([NSString stringWithFormat:format,NSProcessInfo.processInfo.systemUptime-start],YES);
        };
        [request startQuestion:@"Reply with exactly: API test passed."];
    }];
    TIOKitFormItem *answer=[TIOKitFormItem switchItemWithTitle:TIOText(@"hub.api.answer") on:[Prefs integerForKey:@"mode"]==2 changed:^(BOOL on){[weak setAnswerMode:on?2:0];}];
    NSString *unset=TIOText(@"hub.api.answer.unset");answer.enabled=TIOValidateEndpoint(saved)!=nil;answer.detail=answer.enabled?nil:unset;
    TIOKitFormItem *thinking=[TIOKitFormItem switchItemWithTitle:TIOText(@"hub.api.thinking") on:![Prefs boolForKey:@"deepseekDisableThinking"] changed:^(BOOL on){[Prefs setBool:!on forKey:@"deepseekDisableThinking"];}];
    TIOKitFormItem *remove=[TIOKitFormItem destructiveItemWithTitle:TIOText(@"hub.api.remove") run:^{
        TIOKitFormController *form=weakForm;if(!form)return;
        NSString *message=TIOText([Prefs integerForKey:@"mode"]==2?@"hub.api.remove.messageAnswer":@"hub.api.remove.message");
        TIOConfirm(form,TIOText(@"hub.api.remove.title"),message,TIOText(@"hub.form.remove"),YES,^{
            if(!CustomModelRemove()){Alert(TIOText(@"未移除"),TIOText(@"hub.api.remove.failed"));return;}
            if([Prefs integerForKey:@"mode"]==2)[weak setAnswerMode:0];
            // What was typed and not saved stays in the fields.
            for(TIOKitFormField *f in form.model.fields){f.text=@"";f.saved=NO;}
            answer.on=NO;answer.enabled=NO;answer.detail=unset;weakRemove.enabled=NO;[form reloadForm];
        });
    }];
    remove.enabled=saved.length||[Prefs stringForKey:@"model"].length;weakRemove=remove;
    TIOKitFormSave save=^(NSDictionary<NSString *,NSString *> *values,void (^done)(NSDictionary<NSString *,NSString *> *)){
        NSString *name=values[@"model"]?:@"",*typedKey=values[@"key"]?:@"";NSURL *valid=TIOValidateEndpoint(values[@"endpoint"]?:@"");
        if(!valid){done(@{@"endpoint":badEndpoint(values[@"endpoint"])?:TIOText(@"hub.api.endpoint.error.invalid")});return;}
        if(!TIOChatRequest(name,probe)){done(@{@"model":badModel});return;}
        NSString *url=valid.absoluteString;
        if(!CustomModelSave(url,name,typedKey)){done(@{@"key":TIOText(@"hub.form.keychainFailed")});return;}
        done(nil);
        // The address as stored, whether a key is saved for it, and the rows that need a saved address.
        TIOKitFormController *form=weakForm;[form.model fieldForKey:@"endpoint"].text=url;[form.model fieldForKey:@"key"].saved=ReadKey(url).length>0;
        answer.enabled=YES;answer.detail=nil;weakRemove.enabled=YES;[form reloadForm];
    };
    TIOKitFormController *form=[[TIOKitFormController alloc]initWithTitle:TIOText(@"hub.row.api") sections:@[
        [TIOKitFormSection sectionWithHeader:TIOText(@"hub.form.connection") footer:TIOText(@"hub.api.footer") items:@[[TIOKitFormItem itemWithField:endpoint],[TIOKitFormItem itemWithField:model],[TIOKitFormItem itemWithField:key],test]],
        [TIOKitFormSection sectionWithHeader:TIOText(@"hub.form.use") footer:nil items:@[answer,thinking]],
        [TIOKitFormSection sectionWithHeader:nil footer:nil items:@[remove]]] save:save];
    weakForm=form;[self.navigationController pushViewController:form animated:YES];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *row=self.sections[ip.section][@"rows"][ip.row];
    [tableView deselectRowAtIndexPath:ip animated:YES];
    [self openKey:row[@"key"]];
}
- (void)openPage:(NSString *)page {TIOPanel *child=[[TIOPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];child.page=page;[self.navigationController pushViewController:child animated:YES];}
- (void)openGlasses {__weak typeof(self) weak=self;[self askBefore:^{[weak openPage:TIOHubPageGlasses];}];}
// Glasses that are connected but not known yet: one question before a page that sends to them. Music, navigation, the focus timer and
// others also work on the phone alone, so the page opens without it too.
- (void)askBefore:(dispatch_block_t)open {
    if (!TIOGlassesUnasked()) {open();return;}
    [self.askTimer invalidate];__weak typeof(self) weak=self;   // an earlier tap no longer opens its page
    TIOChoose(self,TIOText(@"hub.ask.title"),TIOText(@"hub.ask.message"),@[TIOText(@"hub.ask.ask"),TIOText(@"hub.ask.without")],NSNotFound,nil,^(NSInteger index){if (index==0) [weak askGlasses:open from:weak];else if (index==1) open();});
}
// The answer opens the page, also "blocked", which names the build. Without one a notice says what to do. Leaving `page` ends the wait, not the question.
- (void)askGlasses:(dispatch_block_t)open from:(UIViewController *)page {
    NSString *refused=TDAskedText(TDGlassesAsk());if (refused) {TIONotice(page,TIOText(@"hub.ask.ask"),refused);return;}
    [self.askTimer invalidate];[self linkChanged];__weak typeof(self) weak=self;__weak UIViewController *asked=page;
    self.askTimer=[NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer){
        UIViewController *from=asked;if (!from.viewIfLoaded.window||from.navigationController.topViewController!=from) {[timer invalidate];return;}
        NSString *problem=nil;if (!TIOGlassesOpen()&&!(problem=TDGlassesAskProblem())) return;   // still asking
        [timer invalidate];[weak linkChanged];if (problem) TIONotice(from,TIOText(@"hub.ask.ask"),problem);else open();
    }];
}
- (void)openSettings {[self openPage:TIOHubPageSettings];}
- (void)openKey:(NSString *)key {
    // A row whose key names a page opens that page (Developer).
    if ([TIOHubSectionsForProfile(key,TIOHostProfile()) count]) {[self openPage:key];return;}
    // The download-only host never shows the TMG flash wizard, even if a stale route asks for it.
    if ([key isEqual:@"experimentalOTA"] && TIOHostProfileIsDownloadOnly(TIOHostProfile())) {TIONotice(self,TIOText(@"hub.row.experimentalOTA"),TIOText(@"fwexport.wizard.blocked"));return;}
    // Only a row this host shows opens its page, whatever asks: a row whose feature is off is not in the catalog.
    if (!TIOHubPageOfKey(key,TIOHostProfile())) return;
    if (CardsRefused(key)) return;   // glasses on 1.0.7.22 take no card (GlassesVersion.h)
    __weak typeof(self) weak=self;
    if (TIOHubKeyUsesGlasses(key)) {[self askBefore:^{[weak showKey:key];}];return;}
    [self showKey:key];
}
// What -openKey: has let through.
- (void)showKey:(NSString *)key {
    UIViewController *screen=nil;
#if TIO_APPLE_AI
    if([key isEqual:@"appleAI"]){[self.navigationController pushViewController:TIOAppleAIController() animated:YES];return;}
#endif
    if ([key isEqual:@"firmwareExport"]) screen=TIOFirmwareExportController();
    else if ([key isEqual:@"experimentalOTA"]) screen=TIOExperimentalOTAController();
#if TIO_MAPKIT_ENABLED
    else if ([key isEqual:@"navigation"]) screen=TIOMapKitNavigationController();
#endif
    else if ([key isEqual:@"camera"]) screen=TCCameraController();
    else if ([key isEqual:@"cameraCounters"]) screen=TCCameraCountersController();
    else if ([key isEqual:@"notifCounts"]) screen=TIONotifReportController();
    else if ([key isEqual:@"focus"]) screen=TIOFocusController();
    else if ([key isEqual:@"menuLayout"]) screen=TIOMenuLayoutController();
    else if ([key isEqual:@"board"]) screen=TIOBoardController();
    else if ([key isEqual:@"glassesLock"]) screen=TIOGlassesLockController();
    else if ([key isEqual:@"glassesBattery"]) screen=TIOBatteryController();
    else if ([key isEqual:@"chargeLimit"]) {if (!TIOChargeLimitUnavailableReason()) screen=TIOChargeLimitChoiceController();}
    else if ([key isEqual:@"textSize"]) {if (!TIOTextSizeUnavailableReason()) screen=TIOTextSizeChoiceController();}
    else if ([key isEqual:@"batteryLab"]) screen=TIOBatteryLabController();
    else if ([key isEqual:@"developerApps"]) screen=TAPAppsController();
    else if ([key isEqual:@"reminders"]) screen=TIORemindersController();
    else if ([key isEqual:@"dashboardEditor"]) {
        TCEAIConfigure(^NSDictionary *{NSString *e=[Prefs stringForKey:@"endpoint"]?:@"";return @{@"endpoint":e,@"model":[Prefs stringForKey:@"model"]?:@"",@"key":ReadKey(e)?:@"",@"disableThinking":@([Prefs boolForKey:@"deepseekDisableThinking"])};});
        screen=TCEEditorController();
    } else if ([key isEqual:@"language"]) {
        // The language of this app's pages. The pages on the glasses use the language RayNeo AI sets for the glasses, or with older
        // firmware this choice, which LanguageFlagRuntime.m sends there. The line under the choice says which.
        NSArray *values=@[@"auto",@"en",@"zh"];
        NSUInteger found=[values indexOfObject:TIOUILanguageOverride()];NSInteger selected=found==NSNotFound?0:(NSInteger)found;
        TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:@[
            [TIOKitChoice choiceWithTitle:TIOText(@"hub.status.language.auto") detail:TIOText(@"hub.language.auto.detail")],
            [TIOKitChoice choiceWithTitle:TIOText(@"hub.status.language.en") detail:TIOText(@"hub.language.en.detail")],
            [TIOKitChoice choiceWithTitle:TIOText(@"hub.status.language.zh") detail:TIOText(@"hub.language.zh.detail")]] current:selected];
        screen=[[TIOKitChoiceController alloc]initWithTitle:TIOText(@"hub.row.language") model:model footer:TIOHubLanguageFooter(TIOGlassesFollowRayNeo()) chose:^(NSInteger index){
            if (index<0 || index>=values.count) return;
            TIOSetUILanguageOverride(values[index]);
            // The setter invalidates its cache but does not post here.
            TIOUILanguage();
            [NSNotificationCenter.defaultCenter postNotificationName:TIOUILanguageDidChangeNotification object:nil];
            TIOHubReload();
        }];
    } else if ([key isEqual:@"knowledge"]) {TIOOpenKnowledge(self);return;}
    else if ([key isEqual:@"music"]) screen=TMMusicController();
    else if ([key isEqual:@"localTranslation"]) {TIOOpenLocalTranslation(self);return;}
    else if ([key isEqual:@"about"]) screen=TIOHubTextController(TIOText(@"hub.row.about"),AboutBody());
    else if ([key isEqual:@"fontLicenses"]) screen=TIOHubTextController(TIOText(@"hub.row.fontLicenses"),@(tio_board_font_licenses_page()));
    else if ([key isEqual:@"featureCodes"]) screen=TIOHubCodesController(TIOText(@"hub.row.featureCodes"),TIOHubCatalogForProfile(TIOHostProfile()));
    else if ([key isEqual:@"diagnosticsRuntime"]) screen=TDDiagnosticsController();
    else if ([key isEqual:@"glassesLog"]) screen=TIOGlassesLogController();
    else if ([key isEqual:@"sensorLog"]) screen=TIOSyslogPullController();
    else if ([key isEqual:@"flashDump"]) screen=TIOFlashDumpController();
    else if ([key isEqual:@"glassesShot"]) screen=TIOGlassesShotController();
    else if ([key isEqual:@"glassesShell"]) {if (!TIOGlassesShellUnavailableReason()) screen=TIOGlassesShellController();}
    else if ([key isEqual:@"headingProbe"]) screen=TIOHeadingProbeController();
#if TIO_WIRE_LOG
    else if ([key isEqual:@"wireLog"]) screen=TIOWireLogController();
#endif
#if TIO_IMAGE_RX_LAB && TIO_DISPLAY_PHONE
    else if ([key isEqual:@"displayPhone"]) screen=TDPPhoneController();
#endif
#if TIO_IMAGE_RX_LAB
    else if ([key isEqual:@"imageRXLab"]) screen=TIOImageUploadLabController();
    else if ([key isEqual:@"clenchLab"]) screen=TIOClenchLabController();
#endif
    else if ([key isEqual:@"dashboardCard"]) screen=TDCDashboardController();
    else if ([key isEqual:@"testBench"]) screen=TIOGlassesTestBenchController();
    else if ([key isEqual:@"a2ui"]) screen=TIOA2UIController();
    else if ([key isEqual:@"subtitleHUD"]) screen=TIOSubtitleHUDController();
    else if ([key isEqual:@"ttsSpeed"]) {[self ttsSpeed];return;}
    else if ([key isEqual:@"ttsTest"]) {[self testTTS];return;}
    else if ([key isEqual:@"aboutMe"]) {[self configureAboutMe];return;}
    else if ([key isEqual:@"languageStatus"]) {
        NSDictionary *diagnostics=@{@"ui":TIOLanguageDiagnostics(),@"glasses":TIOLanguageFlagStatus()};
        NSData *data=[NSJSONSerialization dataWithJSONObject:diagnostics options:NSJSONWritingPrettyPrinted error:nil];
        TIONotice(self,TIOText(@"hub.row.languageStatus"),[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding]?:@"{}");return;
    } else if ([@[@"tts",@"pauseMusic",@"exit",@"capture",@"testReplies"] containsObject:key]) return;
    else if ([key isEqual:@"recordings"]) screen=TIORecordingsController();
    else {[self performKey:key];return;}
    if (screen) [self.navigationController pushViewController:screen animated:YES];
}
// Answer with: the mode values are 0 RayNeo assistant, 1 the test responder (Developer > Tests), 2 Custom model,
// 3 Apple on-device and 4 Hermes, which needs its address and key (HermesReady). Custom model needs a valid endpoint and its key first (CustomModelProblem): without them a turn
// stops before sending, so the option is greyed with what is missing. The checkmark
// is on what answers now (AnswerModeInEffect): a stored choice that cannot work keeps its reason and loses the mark, and
// when nothing answers, no option has it and the footer says what a question gets instead.
- (void)chooseAnswerMode {
    NSMutableArray<NSNumber *> *modes=[NSMutableArray arrayWithObjects:@0,@2,nil];
    NSMutableArray<TIOKitChoice *> *choices=[NSMutableArray arrayWithObject:[TIOKitChoice choiceWithTitle:TIOText(@"hub.status.mode.official") detail:TIOText(@"hub.mode.official.detail")]];
    NSString *problem=CustomModelProblem();
    [choices addObject:!problem?[TIOKitChoice choiceWithTitle:TIOText(@"hub.status.mode.custom") detail:TIOText(@"hub.mode.custom.detail")]
                               :[TIOKitChoice unavailableChoiceWithTitle:TIOText(@"hub.status.mode.custom") reason:TIOText([@"hub.mode.custom." stringByAppendingString:problem])]];
#if TIO_APPLE_AI
    NSDictionary *availability=TIOAppleModelAvailability();[modes addObject:@3];
    [choices addObject:[availability[@"available"] boolValue]?[TIOKitChoice choiceWithTitle:TIOText(@"hub.status.mode.apple") detail:TIOText(@"hub.mode.apple.detail")]
                                                             :[TIOKitChoice unavailableChoiceWithTitle:TIOText(@"hub.status.mode.apple") reason:TIOAppleErrorMessage(availability[@"reason"])]];
#endif
    [modes addObject:@4];
    [choices addObject:HermesReady()?[TIOKitChoice choiceWithTitle:TIOText(@"hub.status.mode.hermes") detail:TIOText(@"hub.mode.hermes.detail")]
                                    :[TIOKitChoice unavailableChoiceWithTitle:TIOText(@"hub.status.mode.hermes") reason:TIOText(@"hub.mode.hermes.unset")]];
    NSInteger answering=AnswerModeInEffect([Prefs integerForKey:@"mode"]);
    NSUInteger current=answering<0?NSNotFound:[modes indexOfObject:@(answering)];__weak typeof(self) weak=self;
    TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:choices current:current==NSNotFound?-1:(NSInteger)current];
    [self.navigationController pushViewController:[[TIOKitChoiceController alloc]initWithTitle:TIOText(@"hub.row.mode") model:model footer:answering<0?TIOText(@"hub.mode.none.footer"):nil chose:^(NSInteger index){[weak setAnswerMode:modes[(NSUInteger)index].integerValue];}] animated:YES];
}
// Test replies: on remembers the choice it replaces; off goes back to that choice when it still answers by itself
// (TIOAnswerModeAfterTestReplies), else to the RayNeo assistant.
- (void)setTestReplies:(BOOL)on {
    NSInteger mode=[Prefs integerForKey:@"mode"];
    if(on){if(mode!=1)ModeBeforeTestReplies=mode;[self setAnswerMode:1];return;}
    if(mode!=1){[self.tableView reloadData];return;}   // a switch drawn before another page changed the choice
    BOOL ready=AnswerModeReady(ModeBeforeTestReplies),fallback=[Prefs boolForKey:@"appleFallback"];
    [self setAnswerMode:TIOAnswerModeAfterTestReplies(ModeBeforeTestReplies,ready,AppleModelAvailableFor(ModeBeforeTestReplies,ready,fallback),fallback)];
}
- (void)setAnswerMode:(NSInteger)i {
#if TIO_APPLE_AI
    if(i==3){NSDictionary *availability=TIOAppleModelAvailability();if(![availability[@"available"] boolValue]){Alert(TIOText(@"apple.model.unavailable"),TIOAppleErrorMessage(availability[@"reason"]));return;}}
#endif
    [Controller cancel];[Prefs setInteger:i forKey:@"mode"];[self.tableView reloadData];
    // Once per phone: every start sets the choice back to the RayNeo assistant, and whoever chooses again has read it.
    if(i&&![Prefs boolForKey:@"takeoverNoticeShown"]){[Prefs setBool:YES forKey:@"takeoverNoticeShown"];Alert(TIOText(@"hub.notice.takeover.title"),TIOText(@"hub.notice.takeover.message"));}
}
- (void)performKey:(NSString *)key {
    if ([key isEqual:@"mode"]) {[self chooseAnswerMode];return;}
    if ([key isEqual:@"api"]) {[self configure];return;}
    if ([key isEqual:@"hermes"]) {
        HermesImport();
        __weak typeof(self) weak=self;TIOHermesHost *host=HermesHost();host.choose=^(BOOL on){[weak setAnswerMode:on?4:0];};
        [self.navigationController pushViewController:TIOHermesController(host) animated:YES];return;
    }
    if ([key isEqual:@"search"]) {[self configureSearch];return;}
    if ([key isEqual:@"todoTest"]) {TIOOpenTodoRuntime(self);return;}
    if ([key isEqual:@"tools"]) {NSString *format=TIOText(@"hub.alert.tools.message");Alert(TIOText(@"hub.row.tools"),[NSString stringWithFormat:format,TIOKnowledgeEnabled()?TIOText(@"hub.info.tools.active"):TIOText(@"hub.info.tools.inactive")]);return;}
    if ([key isEqual:@"history"]) {TIOConfirm(self,TIOText(@"hub.confirm.history.title"),TIOText(@"hub.alert.history.message"),TIOText(@"hub.confirm.history.action"),YES,^{ClearHistory();[self.tableView reloadData];});return;}
    if ([key isEqual:@"prompt"]) {Alert(TIOText(@"当前系统提示词"),TIOSystemPrompt([Prefs stringForKey:@"model"]?:TIOText(@"尚未配置")));return;}
    if ([key isEqual:@"archive"]) {dispatch_async(ArchiveQueue,^{NSError *error=nil;NSArray *urls=[Archive exportAt:NSDate.date error:&error];dispatch_async(dispatch_get_main_queue(),^{if(!urls){Alert(TIOText(@"暂无可分享文件"),error.localizedDescription?:TIOText(@"导出失败，原件未改。"));return;}UIActivityViewController *sheet=[[UIActivityViewController alloc]initWithActivityItems:urls applicationActivities:nil];sheet.popoverPresentationController.sourceView=self.view;sheet.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,100,1,1);[self presentViewController:sheet animated:YES completion:nil];});});return;}
    if ([key isEqual:@"status"]) {NSString *message=[[TIOText(Diagnostic) stringByAppendingFormat:TIOText(@"\n官方完成回调：%lu；语音退出入口：%@"),(unsigned long)CompletionEvents,VoiceExitReady?TIOText(@"已校验"):TIOText(@"不可用")] copy];TIONotice(self,TIOText(@"hub.row.status"),message);[self.tableView reloadData];return;}
}
@end
BOOL TIOGlassesUnasked(void) {return !TIOGlassesOpen()&&TIOProtocolConnectedDevice().length>0;}
// No "without the glasses" here: the page is open already. The answer opens the gate, whose notice wakes what waits for the glasses.
void TIOAskGlasses(UIViewController *page) {
    if (!TIOGlassesUnasked()) return;
    TIOPanel *panel=nil;for (UIViewController *under in page.navigationController.viewControllers) if ([under isKindOfClass:TIOPanel.class]) panel=(TIOPanel *)under;
    TIOConfirm(page,TIOText(@"hub.ask.title"),TIOText(@"hub.ask.message"),TIOText(@"hub.ask.ask"),NO,^{[panel askGlasses:^{} from:page];});
}
// Update firmware on a page whose feature needs newer firmware: only where this host lists Glasses firmware, so the
// download-only host, which never shows the flash wizard, gets no button.
dispatch_block_t TIOGlassesFirmwareOpener(UIViewController *page) {
    if (!TIOHubPageOfKey(@"experimentalOTA",TIOHostProfile())) return nil;
    __weak UIViewController *weak=page;
    return ^{UIViewController *p=weak;UINavigationController *nav=p.navigationController;UIViewController *screen=nav?TIOExperimentalOTAController():nil;if (screen) [nav pushViewController:screen animated:YES];};
}


// Simulator-only host uses these same UIKit controllers, no official binary,
// credentials, hardware hooks or network-backed model service.
#if TIO_UI_PREVIEW
// The push-<key>-saved screens (preview/Main.m): Custom model, Web search and About me with something saved.
static BOOL PreviewSaved;
void TIOPreviewUseSavedSettings(void){PreviewSaved=YES;}
// The hermes- screens: its address and key saved, and with tasks also some made-up ones (PreviewFixtures.m).
static BOOL PreviewHermes,PreviewHermesTasks;
void TIOPreviewUseHermes(BOOL tasks){PreviewHermes=YES;PreviewHermesTasks=tasks;}
extern void TIOPreviewFillHermes(TIOHermesClient *client);
UIViewController *TIOCreateTurboPreview(void){
    Prefs=[[NSUserDefaults alloc]initWithSuiteName:@"io.turboio.research.preview"];
    [Prefs registerDefaults:@{@"appleFallback":@YES,@"mode":@0,@"voiceExitCommands":@YES,@"ttsEnabled":@YES}];
    // Answer with's states come from the launch (-previewAnswerMode 2 -previewEndpoint https://…), so a launch without
    // them is on the RayNeo assistant with no endpoint, whatever an earlier launch chose.
    NSUserDefaults *launch=NSUserDefaults.standardUserDefaults;NSString *endpoint=[launch stringForKey:@"previewEndpoint"];
    [Prefs setInteger:[launch integerForKey:@"previewAnswerMode"] forKey:@"mode"];
    if (endpoint.length) [Prefs setObject:endpoint forKey:@"endpoint"]; else [Prefs removeObjectForKey:@"endpoint"];
    // Likewise no model, no key (the preview keeps keys in memory, see StoreKey), search off, no About me and deep
    // thinking on, unless the screen asks for saved settings: then the custom model answers, search is on and About me is set.
    for (NSString *name in @[@"model",@"aboutMe",@"tinyfishEnabled",@"deepseekDisableThinking"]) [Prefs removeObjectForKey:name];
    NSString *previewModel=[launch stringForKey:@"previewModel"];if (previewModel.length) [Prefs setObject:previewModel forKey:@"model"];
    if (PreviewSaved) {
        NSString *url=@"https://example.com/v1/chat/completions";
        [Prefs setObject:url forKey:@"endpoint"];[Prefs setObject:@"my-model" forKey:@"model"];[Prefs setInteger:2 forKey:@"mode"];StoreKey(url,@"preview");
        StoreKey(@"https://api.search.tinyfish.ai",@"preview");[Prefs setBool:YES forKey:@"tinyfishEnabled"];
        [Prefs setObject:@"Call me Alex. I design products in Toronto." forKey:@"aboutMe"];
    }
    for (NSString *name in @[@"hermesAddress",@"hermesRuns",@"hermesConversation"]) [Prefs removeObjectForKey:name];
    if (PreviewSaved||PreviewHermes) {
        NSString *address=@"https://hermes.example/p/glasses";
        [Prefs setObject:address forKey:@"hermesAddress"];StoreKey(address,[@"" stringByPaddingToLength:40 withString:@"preview-" startingAtIndex:0]);
        if (PreviewHermes) [Prefs setInteger:4 forKey:@"mode"];
        if (PreviewHermesTasks) TIOPreviewFillHermes(Hermes());
    }
    TIOSetUserProfile([Prefs stringForKey:@"aboutMe"]);
    VoiceTTS=[TIOVoiceTTS new];VoiceTTS.fallbackLanguage=AddonUILanguage();VoiceTTS.willBeginTurn=^{TMMusicPauseForVoice();};
    Controller=[TIOController new];Diagnostic=TIOText(@"界面预览：未连接眼镜，未加载官方通信库");
    ArchiveQueue=dispatch_queue_create("io.turboio.preview.archive",DISPATCH_QUEUE_SERIAL);
    Archive=[[TIOTranscriptArchive alloc]initWithDirectory:[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"ResearchPreview"]]];
    TIOPanel *root=[[TIOPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];root.page=@"";
    return TIOCreateTurboHub(root);
}
// Opens a page (glasses, settings, developer) or a row's screen from Home the way a user gets there: each page on
// the way is pushed, then the row is opened on its own page. NO when this host has no such page or row.
BOOL TIOPreviewOpenHub(UINavigationController *hub,NSString *key){
    NSString *profile=TIOHostProfile();TIOPanel *panel=(TIOPanel *)hub.viewControllers.firstObject;
    NSString *page=TIOHubSectionsForProfile(key,profile).count?key:TIOHubPageOfKey(key,profile);
    NSArray<NSString *> *path=page?TIOHubPathToPage(page,profile):nil;
    if (!path||![panel isKindOfClass:TIOPanel.class]) return NO;
    for (NSString *step in [path subarrayWithRange:NSMakeRange(1,path.count-1)]) {
        TIOPanel *child=[[TIOPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];child.page=step;[hub pushViewController:child animated:NO];panel=child;
    }
    if (![page isEqual:key]) [panel openKey:key];
    return YES;
}
#endif

static BOOL TIOInsideTurboHub(UIViewController *top) {
    for(UIViewController *current=top;current;current=current.presentingViewController) {
        if(current.view.tag==7920||current.navigationController.view.tag==7920)return YES;
    }
    return NO;
}

@interface TIOEntryTarget : NSObject
+ (void)show;
@end
@implementation TIOEntryTarget
+ (void)show {
    UIViewController *top=TopController();
    if(!top||TIOInsideTurboHub(top))return;
    static UINavigationController *hub;
    if(!hub){TIOPanel *root=[[TIOPanel alloc]initWithStyle:UITableViewStyleInsetGrouped];root.page=@"";hub=TIOCreateTurboHub(root);}
    [hub popToRootViewControllerAnimated:NO];Entry.hidden=YES;[top presentViewController:hub animated:YES completion:nil];
}
@end
static BOOL Signature(Class cls,NSString *name,NSUInteger argc,const char *returnType,NSArray<NSString *> *types) {
    Method m=class_getInstanceMethod(cls,NSSelectorFromString(name));if(!m||method_getNumberOfArguments(m)!=argc)return NO;
    char *r=method_copyReturnType(m);BOOL ok=r&&r[0]==returnType[0];free(r);
    for(NSUInteger i=2;i<argc;i++){char *t=method_copyArgumentType(m,(unsigned)i);NSString *allowed=types[i-2];if(!t||![allowed containsString:[NSString stringWithFormat:@"%c",t[0]]])ok=NO;free(t);}return ok;
}
#import "HostCompatibility.h"
#import "OTAHost.h"
static const struct mach_header *MainImage(void) {return TIOHostMainImage();}
NSString *TIOHostProfile(void) {
#if TIO_UI_PREVIEW
    // -previewHostProfile ios1037 shows the pages as that host has them. No host test and no product build has this.
    {NSString *shown=[NSUserDefaults.standardUserDefaults stringForKey:@"previewHostProfile"];if(shown.length)return shown;}
#endif
    if(![NSBundle.mainBundle.bundleIdentifier isEqual:TargetBundle])return nil;
    // Same test as the refusal (TIOOTADownloadOnlyHost): a pinned image without its full
    // marker OR the packager's download-only TIOHostProfile marker. Load, the hub catalog, the guard
    // row and the refusal must never disagree about the download-only host.
    if(TIOOTADownloadOnlyHost())return TIO_HOST_PROFILE_DOWNLOAD_ONLY;
    return TIOHostProfileFor(MainImage(),NSBundle.mainBundle.infoDictionary);
}
// The download-only host's only protection against an OTA session is the
// business-9 refusal in TIOOTAFlashBlockCall, applied by the rayneonet hook.
// That refusal is flag-independent (TIOOTADownloadOnlyBlockCall), so this
// needs the hook installed and recorded ready, not TIOOTAFlashBuild().
BOOL TIOHostDownloadOnlyGuardActive(void) {
    return TIODownloadOnlyGuardActiveFor(TIOHostProfile(),TIOGlassesChannelHookInstalled(),[TIOOTAGuardStatus()[@"transportHookReady"] boolValue])&&
        TIOOTADownloadOnlyHost();
}
// The floating button lives in its own window (a TIOOwnWindow, never key) just above the host's content and below alerts and
// the REC pill. A subview of the host's window was covered by any view the host added later, or landed in the pill's window.
static TIOOwnWindow *EntryWindow;
static NSString *EntryNoted;
// One line per change of the chosen host window or of the button's state, the last 50 kept: tmp/TurboIOPrivateAddon-entry.txt.
static void NoteEntry(UIWindow *host,BOOL presented,UIViewController *top,NSString *state,NSString *reason){
    UIWindowScene *scene=host.windowScene;
    NSString *what=[NSString stringWithFormat:@"host=%@ level=%.0f bounds=%.0fx%.0f key=%d scene=%ld; presented=%d top=%@; entry frame=%@ hidden=%d; state=%@",
        host?NSStringFromClass(host.class):@"none",host.windowLevel,host.bounds.size.width,host.bounds.size.height,host.isKeyWindow,scene?(long)scene.activationState:-2L,
        presented,top?NSStringFromClass(top.class):@"none",EntryWindow?NSStringFromCGRect(EntryWindow.frame):@"none",EntryWindow?EntryWindow.hidden:1,state];
    if([what isEqual:EntryNoted])return;EntryNoted=what;
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:@"TurboIOPrivateAddon-entry.txt"];
    NSMutableArray *lines=[[[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil]?:@"" componentsSeparatedByString:@"\n"] mutableCopy];
    [lines removeObject:@""];
    NSDateFormatter *f=[NSDateFormatter new];f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];f.dateFormat=@"HH:mm:ss.SSS";
    [lines addObject:[NSString stringWithFormat:@"%@ %@; reason=%@",[f stringFromDate:NSDate.date],what,reason]];
    if(lines.count>50)[lines removeObjectsInRange:NSMakeRange(0,lines.count-50)];
    [[[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
// Puts the button's window over the host's window and shows it unless there is no host window, our hub is open or a host
// alert is on top (TIOEntryState). Other presented controllers don't hide it: the host's own UI may be presented over a
// native root. YES once a host window exists.
static BOOL SyncEntry(NSString *reason){
    UIWindow *host=TIOHostWindow();UIViewController *root=host.rootViewController,*top=root;while(top.presentedViewController)top=top.presentedViewController;
    BOOL presented=root.presentedViewController!=nil;
    const char *state=TIOEntryState((TIOEntryInputs){host!=nil,presented,[top isKindOfClass:UIAlertController.class],top!=nil&&TIOInsideTurboHub(top)});
    if(!Entry){Entry=[UIButton buttonWithType:UIButtonTypeSystem];Entry.backgroundColor=TIODesignColor(TIODesignColorAccentFill);[Entry setTitleColor:TIODesignColor(TIODesignColorOnAccent) forState:UIControlStateNormal];Entry.titleLabel.font=TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold);Entry.layer.cornerRadius=TIOHitMin/2;[Entry addTarget:TIOEntryTarget.class action:@selector(show) forControlEvents:UIControlEventTouchUpInside];}
    // The language can change under Settings while the button stands there.
    NSString *title=TIOText(@"hub.entry");if(![[Entry titleForState:UIControlStateNormal] isEqual:title]){[Entry setTitle:title forState:UIControlStateNormal];Entry.accessibilityLabel=TIOText(@"hub.title");}
    if(host&&host.windowScene&&EntryWindow.windowScene!=host.windowScene){
        // Never more than one: the old window (of a scene that went away) is hidden and let go.
        EntryWindow.hidden=YES;EntryWindow=[[TIOOwnWindow alloc]initWithWindowScene:host.windowScene];
        EntryWindow.windowLevel=UIWindowLevelNormal+1;EntryWindow.backgroundColor=UIColor.clearColor;
        UIViewController *vc=[UIViewController new];vc.view.backgroundColor=UIColor.clearColor;EntryWindow.rootViewController=vc;
        Entry.frame=vc.view.bounds;Entry.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[vc.view addSubview:Entry];
    }
    if(EntryWindow&&host){
        TIOEntryRect r=TIOEntryFrame(host.bounds.size.width,host.safeAreaInsets.top,TIOHitMin);
        CGRect frame=[host convertRect:CGRectMake(r.x,r.y,r.width,r.height) toCoordinateSpace:host.windowScene.coordinateSpace];
        if(!CGRectEqualToRect(EntryWindow.frame,frame))EntryWindow.frame=frame;
    }
    EntryWindow.hidden=strcmp(state,"shown")!=0;
    Entry.hidden=NO;   // inside its window, which alone is hidden and shown
    NoteEntry(host,presented,top,@(state),reason);
    return host!=nil;
}
// YES once the host window exists and the entry is in place.
static BOOL AddEntry(void) {
    return SyncEntry(@"start");
}
// Once a second, as the REC pill does: the frame from the host's safe area, the hidden state and the right scene.
static void EntryTimerBegin(void){
    static NSTimer *timer;if(timer)return;
    timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){SyncEntry(@"timer");}];
}
// Start as soon as the host window exists, so the button can be on screen from
// the first active frame: every 100 ms for at most 5 s, stopping at the first success.
static void PollEntry(NSUInteger left) {
    if(AddEntry()||!left)return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{PollEntry(left-1);});
}
__attribute__((constructor)) static void Load(void) {
    // Do not message Foundation/UIKit or create an ObjC autorelease pool under
    // the remote loader lock. All setup runs on main after scheduling via C API.
    dispatch_async(dispatch_get_main_queue(),^{
        @autoreleasepool {
            if(![NSBundle.mainBundle.bundleIdentifier isEqual:TargetBundle])return;
            TIOStartExperimentalOTAFeedIfMarked();
            // Whatever of ours starts by itself asks for its feature's name (FeatureList.h), also the parts that send.
            if(TIOFeatureOn(TIOFeature_captions))dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{TIOCaptionRunFixedProbeIfRequested();});
            Prefs=[[NSUserDefaults alloc]initWithSuiteName:Domain];
            BOOL downloadOnly=TIOHostProfileIsDownloadOnly(TIOHostProfile());
            if(TIOFeatureOn(TIOFeature_glassesLanguage))TIOLanguageFlagStart();
            if(TIOFeatureOn(TIOFeature_music))TIOMediaSetPlayer(^{(void)TMPlayer.shared;});
            if(TIOFeatureOn(TIOFeature_music))TIOMediaStart();
            if(TIOFeatureOn(TIOFeature_stayUnlocked))TIOGlassesLockStart();
            if(TIOFeatureOn(TIOFeature_chargeLimit))TIOChargeLimitStart();
            if(TIOFeatureOn(TIOFeature_battery))TIOBatteryLevelsStart();
            if(TIOFeatureOn(TIOFeature_screenshot))TIOGlassesShotStart();
            if(TIOFeatureOn(TIOFeature_recordings))TIOAOKeepCopiesOutOfBackup([NSURL fileURLWithPath:NSHomeDirectory()]);
            if(![Prefs boolForKey:@"ttsCloudRemoved"]){BOOL removed=StoreKey(@"",@"");[Prefs removeObjectForKey:@"ttsEngine"];if(removed)[Prefs setBool:YES forKey:@"ttsCloudRemoved"];} // ttsCloudRemoved: cleanup of the deleted Alibaba TTS Keychain item (account "") and engine pref; retry failed deletion next launch
            [Prefs registerDefaults:@{@"appleFallback":@YES,@"voiceExitCommands":@YES,@"ttsEnabled":@YES}];
            TIOSetUserProfile([Prefs stringForKey:@"aboutMe"]);
            Controller=[TIOController new];
            VoiceTTS=[TIOVoiceTTS new];VoiceTTS.fallbackLanguage=AddonUILanguage();VoiceTTS.willBeginTurn=^{TMMusicPauseForVoice();};
            // Research rows are explicit routes now, not a chain of table hooks.
            [Prefs registerDefaults:@{@"appleFallback":@YES,@"voiceExitCommands":@YES,@"ttsEnabled":@YES}];
            TIOSetUserProfile([Prefs stringForKey:@"aboutMe"]);
            // Hermes tasks from before the app closed go on to their end, whoever answers now. Without one nothing is sent.
            if(TIOFeatureOn(TIOFeature_voice))[Hermes() restore];
            // After them: a file with another address ends them.
            if(TIOFeatureOn(TIOFeature_voice))HermesImport();
            // Do not automatically resume model takeover. Text capture remains opt-in and persistent.
            [Prefs setInteger:0 forKey:@"mode"]; // Keep the explicitly chosen text-save preference across launches.
            [Prefs removeObjectForKey:@"verifiedChatDomain"];
            NSURL *library=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
            Archive=[[TIOTranscriptArchive alloc]initWithDirectory:[library URLByAppendingPathComponent:@"TurboIOPrivateAddon" isDirectory:YES]];ArchiveQueue=dispatch_queue_create("io.turboio.private.archive",DISPATCH_QUEUE_SERIAL);


            Class voice=NSClassFromString(@"rayneo_venus_sdk_plugin.AiResultListenerBridge"),ao=NSClassFromString(@"rayneo_venus_sdk_plugin.AlwaysOnResultListenerBridge");
            BOOL valid=TIOFeatureOn(TIOFeature_voice)&&Signature(voice,@"onAsrResult:isFinish:sessionId:",5,"v",@[@"@",@"Bc",@"@"])&&Signature(voice,@"onNlpResult:",3,"v",@[@"@"])&&Signature(voice,@"onResponseComplete",2,"v",@[])&&Signature(ao,@"onAlwaysOnResponse:",3,"v",@[@"@"]);
            if(valid){OriginalAsr=(void *)method_setImplementation(class_getInstanceMethod(voice,NSSelectorFromString(@"onAsrResult:isFinish:sessionId:")),(IMP)AsrHook);OriginalNlp=(void *)method_setImplementation(class_getInstanceMethod(voice,NSSelectorFromString(@"onNlpResult:")),(IMP)NlpHook);OriginalComplete=(void *)method_setImplementation(class_getInstanceMethod(voice,NSSelectorFromString(@"onResponseComplete")),(IMP)CompleteHook);if(TIOFeatureOn(TIOFeature_alwaysOn))OriginalAlwaysOn=(void *)method_setImplementation(class_getInstanceMethod(ao,NSSelectorFromString(@"onAlwaysOnResponse:")),(IMP)AlwaysOnHook);HooksReady=YES;Diagnostic=TIOText(@"版本和 ObjC 回调签名匹配，等待真实事件");}else Diagnostic=TIOText(@"版本或 ABI 不匹配：未修改任何回调");
            Class helper=NSClassFromString(@"rayneo_venus_sdk_plugin.VoiceAssistantHelper");
            VoiceExitReady=valid&&Signature(object_getClass(helper),@"shared",2,"@",@[])&&Signature(helper,@"stopWorkflow",2,"v",@[])&&Signature(voice,@"onAudioRecordStart",2,"v",@[]);
            if(VoiceExitReady)OriginalAudioStart=(void *)method_setImplementation(class_getInstanceMethod(voice,NSSelectorFromString(@"onAudioRecordStart")),(IMP)AudioStartHook);
            // The answer player plays under Playback when "Pause music for the assistant" is on (AssistantAudio.h).
            if(valid&&VoiceExitReady&&TIOFeatureOn(TIOFeature_assistantAudio))TIOAssistantAudioInstall();
#if TIO_APPLE_AI
            if(valid&&VoiceExitReady&&TIOFeatureOn(TIOFeature_noNetwork))TIONoNetworkInstall(voice,
                ^BOOL(id value,NSString *question,id listener){return [Controller takeLocalTurn:value question:question listener:listener];},
                ^(id listener,id value){if(Controller.voiceExited)return;if(TIOTodoIsToolDispatching()){OriginalNlp(listener,NSSelectorFromString(@"onNlpResult:"),value);return;}TIOTodoObserveNlp(listener,value);if(![Controller receiveNlp:value listener:listener])OriginalNlp(listener,NSSelectorFromString(@"onNlpResult:"),[Controller observeOfficialVoice:value]);},
                ^(id listener){if(Controller.voiceExited)return;[Controller completeOfficialVoice];if(![Prefs integerForKey:@"mode"]||!(Controller.listener==listener&&Controller.ownsTurn))OriginalComplete(listener,NSSelectorFromString(@"onResponseComplete"));},
                ^{TIONoNetworkSnapshot *state=[TIONoNetworkSnapshot new];state.mode=[Prefs integerForKey:@"mode"];state.appleFallback=[Prefs boolForKey:@"appleFallback"];state.verified=[[Prefs stringForKey:@"verifiedChatDomain"] length]>0;state.hooksReady=HooksReady;state.voiceExitReady=VoiceExitReady;state.listener=Controller.listener;state.ownsTurn=Controller.ownsTurn;state.responseDone=Controller.responseDone;state.voiceExited=Controller.voiceExited;state.generation=Controller.generation;state.sid=Controller.sid?:@"";state.asr=Controller.asr?:@"";id timeout=[Prefs objectForKey:@"noNetworkTimeout"];state.timeout=[timeout isKindOfClass:NSNumber.class]?timeout:nil;state.stopHost=[Prefs boolForKey:@"noNetworkStopHost"]&&TIOGlassesOpen();state.forceForeground=[Prefs boolForKey:@"noNetworkForceForeground"];return state;},
                ^{id instance=((id(*)(id,SEL))objc_msgSend)(helper,NSSelectorFromString(@"shared"));if(instance)((void(*)(id,SEL))objc_msgSend)(instance,NSSelectorFromString(@"stopWorkflow"));});
#endif
            if(valid){TIOInstallGlassesChannelHook();if(TIOFeatureOn(TIOFeature_todoList))TIOInstallTodoRuntime();}
            // Download-only host: no feature hooks, only the rayneonet channel hook so
            // TIOOTAFlashBlockCall refuses every OTA frame but the empty version query.
            else if(downloadOnly)TIOInstallGlassesChannelHook();
            // Full host: the same hook carries the flash gate (TIOOTAFlashBlockCall), so it is
            // installed on the full host whatever the voice and AlwaysOn signature checks said.
            // TIOInstallGlassesChannelHook returns at once if the hook is already in place.
            if(TIOOTAFullHost())TIOInstallGlassesChannelHook();
            // Off unless the Reminders page's switch was turned on; then the RayNeo app's to-do messages are held from here on.
            if(TIOFeatureOn(TIOFeature_reminders)&&TIOGlassesChannelHookInstalled())TIORemindersStart();
#if TIO_IMAGE_RX_LAB
            if(TIOFeatureOn(TIOFeature_clench))TIOClenchLabInstallRecovery();
#endif
            if(TIOFeatureOn(TIOFeature_camera))TCCameraReportLoaded();
            NSMutableString *loadInfo=[NSMutableString stringWithFormat:@"setup reached; hooks=%d; version=%d; voiceClass=%d; alwaysOnClass=%d\n",valid,TIOHostProfile()!=nil,voice!=Nil,ao!=Nil];
#if TIO_DISPLAY_PHONE
#if TIO_DISPLAY_FLASH
            [loadInfo appendString:@"display extension=TMG-OTA-PHONE-01; loopback restart recovery; OTA default locked\n"];
#else
            [loadInfo appendString:@"display extension=MUSIC-OTA-PHONE-01; numeric diagnostics; OTA writes disabled; legacy N8W retained\n"];
#endif
#endif
            NSDictionary *traffic=TIOGlassesChannelTrafficStatus();   // the hook adds a line at the first call of each kind
            [loadInfo appendFormat:@"features=%@; cuckooCalls=%@; unknownCalls=%@\n",TIOFeatureNamesOn(),traffic[@"cuckooCalls"],traffic[@"unknownCalls"]];
            [loadInfo appendFormat:@"assistantAudio=%@\n",TIOAssistantAudioInstallState()];
            [loadInfo appendFormat:@"hostProfile=%@; transportHook=%d; downloadOnlyGuard=%d; stockTraffic=%d\n%@\n",TIOHostProfile()?:@"none",TIOGlassesChannelHookInstalled(),TIOHostDownloadOnlyGuardActive(),TIOGlassesChannelStockTrafficSeen(),TIOOTADownloadOnlyGuardMarker];
            // Full host: every OTA frame goes through the flash gate; transfer frames need one authorization.
            if(TIOOTAFullHost())[loadInfo appendFormat:@"fullHost=1\n%@\n",TIOOTAFullHostGuardMarker];
            if([TIOHostProfile() isEqual:TIO_HOST_PROFILE_1037_FULL])[loadInfo appendString:@"this build: RayNeo AI 1.0.37 with the flash gate on; not download-only\n"];
            // The hook appends "stockTraffic=1; first stock call ..." to this file when a stock rayneonet call first passes it.
            // The image and the packager's marker should agree; say so when only one selects the download-only host.
            NSString *imageProfile=TIOHostProfileFor(MainImage(),NSBundle.mainBundle.infoDictionary),*markerProfile=NSBundle.mainBundle.infoDictionary[@"TIOHostProfile"];
            if(downloadOnly&&!(imageProfile&&[imageProfile isEqual:markerProfile]))[loadInfo appendFormat:@"HOST PROFILE MISMATCH: image=%@; marker=%@; treated as download-only\n",imageProfile?:@"none",[markerProfile isKindOfClass:NSString.class]?markerProfile:@"none"];
            // A failed hook on the download-only host leaves the stock OTA path unguarded: say so.
            if(downloadOnly&&!TIOGlassesChannelHookInstalled())[loadInfo appendFormat:@"DOWNLOAD-ONLY GUARD NOT ACTIVE: rayneonet hook install failed (%@); do not open the firmware page\n",TIOGlassesChannelHookFailure()];
            if(TIOOTAFullHost()&&!TIOGlassesChannelHookInstalled())[loadInfo appendFormat:@"FLASH GATE NOT ACTIVE: rayneonet hook install failed (%@); do not open the firmware page\n",TIOGlassesChannelHookFailure()];
            [loadInfo appendFormat:@"bundle=%@; version=%@; build=%@\n",NSBundle.mainBundle.bundleIdentifier,[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"],[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"]];
            for(uint32_t i=0;i<_dyld_image_count();i++){const char *name=_dyld_get_image_name(i);if(name&&[[NSString stringWithUTF8String:name].lastPathComponent isEqual:@"Runner"]){const struct mach_header *h=_dyld_get_image_header(i);[loadInfo appendFormat:@"Runner image index=%u magic=%x\n",i,h->magic];}}
            for(NSString *sel in @[@"onAsrResult:isFinish:sessionId:",@"onNlpResult:",@"onResponseComplete",@"onAlwaysOnResponse:"]){Method m=class_getInstanceMethod([sel isEqual:@"onAlwaysOnResponse:"]?ao:voice,NSSelectorFromString(sel));[loadInfo appendFormat:@"%@ %s\n",sel,m?method_getTypeEncoding(m):"missing"];}
            [loadInfo writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"TurboIOPrivateAddon-load.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){AddEntry();if(TIOFeatureOn(TIOFeature_voice))[Hermes() tryWaiting];}];
            [NSNotificationCenter.defaultCenter addObserverForName:@"TIOResearchClosed" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){AddEntry();}];
            PollEntry(50);
            EntryTimerBegin();
        }
    });
}
