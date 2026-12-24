// The assistant's own code (Addon.m from its first line to the Answer with helpers: the hooks, the turn and the request;
// test.py cuts it into addon-assistant.inc), with what RayNeo's app and the glasses would do around it made up. Every web
// request of the process ends in the stand-in below. Settings are this test's own. The assistant's Keychain code is the app's,
// not the preview's; its four calls end in Items below, never in the host's keychain.
#undef TIO_UI_PREVIEW
#import "addon-assistant.inc"
#include <assert.h>
#include <stdio.h>

// ---- The Keychain: what is asked for must match in all that the query names, as in the real one ----
static NSMutableArray<NSMutableDictionary *> *Items;static NSString *Kept;   // Kept: an account that can't be deleted
static BOOL Silent;                                                          // no list of what there is
static NSArray<NSMutableDictionary *> *Matching(CFDictionaryRef query) {
    NSMutableArray *found=[NSMutableArray new];
    for(NSMutableDictionary *item in Items){BOOL all=YES;for(id k in @[(__bridge id)kSecClass,(__bridge id)kSecAttrService,(__bridge id)kSecAttrAccount]){id want=((__bridge NSDictionary *)query)[k];if(want&&![want isEqual:item[k]])all=NO;}if(all)[found addObject:item];}
    return found;
}
OSStatus SecItemCopyMatching(CFDictionaryRef query,CFTypeRef *result) {
    NSDictionary *q=(__bridge NSDictionary *)query;NSArray<NSMutableDictionary *> *found=Matching(query);BOOL all=[q[(__bridge id)kSecMatchLimit] isEqual:(__bridge id)kSecMatchLimitAll];
    if(all&&Silent)return errSecInteractionNotAllowed;
    if(!found.count)return errSecItemNotFound;
    assert(all==!q[(__bridge id)kSecReturnData]&&all==[q[(__bridge id)kSecReturnAttributes] boolValue]);   // one key, or the list without keys
    if(!all){*result=CFBridgingRetain(found[0][(__bridge id)kSecValueData]);return errSecSuccess;}
    NSMutableArray *rows=[NSMutableArray new];for(NSDictionary *item in found){NSMutableDictionary *row=[item mutableCopy];[row removeObjectForKey:(__bridge id)kSecValueData];[rows addObject:row];}
    *result=CFBridgingRetain(rows);return errSecSuccess;
}
OSStatus SecItemAdd(CFDictionaryRef attributes,CFTypeRef *result) {[Items addObject:[(__bridge NSDictionary *)attributes mutableCopy]];return errSecSuccess;}
OSStatus SecItemUpdate(CFDictionaryRef query,CFDictionaryRef attributes) {
    NSArray<NSMutableDictionary *> *found=Matching(query);for(NSMutableDictionary *item in found)[item addEntriesFromDictionary:(__bridge NSDictionary *)attributes];return found.count?errSecSuccess:errSecItemNotFound;
}
OSStatus SecItemDelete(CFDictionaryRef query) {
    NSArray *found=Matching(query);if(!found.count)return errSecItemNotFound;
    for(NSDictionary *item in found){if([item[(__bridge id)kSecAttrAccount] isEqual:Kept])return errSecInteractionNotAllowed;[Items removeObjectIdenticalTo:item];}
    return errSecSuccess;
}

// ---- What the assistant uses of other files ----
static NSMutableArray<NSString *> *Spoken;   // what the speech was given, in order
@implementation TIOVoiceTTS
- (void)beginTurn {}
- (void)appendFullText:(NSString *)text finished:(BOOL)done {[Spoken addObject:[NSString stringWithFormat:@"[%@] %d",text,done]];}
- (void)cancel {}
@end
@implementation TIOKnowledgeClient
- (void)query:(NSDictionary *)input completion:(void (^)(NSDictionary *,NSString *))done {}
- (void)refreshLast:(void (^)(NSDictionary *,NSString *))done {}
- (void)cancel {}
@end
void TIOImportKnowledgeConnection(void) {}
@implementation TIOHermesHost @end   // the pages have a test of their own
BOOL TIOKnowledgeEnabled(void) {return NO;}
BOOL TIOGlassesOpen(void) {return YES;}
NSString *TIOHostProfile(void) {return nil;}
void TIONotice(UIViewController *from,NSString *title,NSString *message) {}
void TIOTodoObserveNlp(id listener,id response) {}
void TIOTodoSetChatContext(id listener,id response) {}
BOOL TIOTodoIsToolDispatching(void) {return NO;}
void TIOTodoCreateFromTool(NSString *title,void (^done)(NSDictionary *)) {}
void TIOAssistantAudioWake(void) {}
void TIOAssistantAudioResponseComplete(void) {}
void TMMusicPauseForVoice(void) {}
static BOOL AppleThere;
static NSMutableArray<NSDictionary *> *AppleAsked;
NSDictionary *TIOAppleModelAvailability(void) {return @{@"available":@(AppleThere)};}
id TIOAppleModelRespond(NSString *question,NSArray *history,NSString *instructions,NSString *language,BOOL stream,void (^update)(NSString *,BOOL,NSString *)) {
    [AppleAsked addObject:@{@"question":question,@"history":history}];
    dispatch_async(dispatch_get_main_queue(),^{update(@"Apple ",NO,nil);update(@"Apple says hi.",YES,nil);});return NSObject.new;
}

// ---- RayNeo's side ----
@interface RayNeoNlpResultWrapper:NSObject
@property(nonatomic) id sub,dialogId,sessionId,domain,intent,round,query,spoken,answer,finished,offline,command,hasNextRound,rawData;
@end
@implementation RayNeoNlpResultWrapper @end
static NSMutableArray<NSString *> *Out;   // what RayNeo's own code was given, in order
static NSUInteger Stopped;
static void StockAsr(id self,SEL cmd,id text,BOOL final,id sid) {[Out addObject:[NSString stringWithFormat:@"asr %@ %d",text,final]];}
static void StockNlp(id self,SEL cmd,RayNeoNlpResultWrapper *r) {[Out addObject:[NSString stringWithFormat:@"nlp [%@] %@",r.answer,r.finished]];}
static void StockDone(id self,SEL cmd) {[Out addObject:@"done"];}
static void StockAudio(id self,SEL cmd) {}
static id StockHelper(id self,SEL cmd) {static id one;if(!one)one=[NSClassFromString(@"rayneo_venus_sdk_plugin.VoiceAssistantHelper") new];return one;}
static void StockStop(id self,SEL cmd) {Stopped++;}

// ---- Every web request ends here ----
@interface Web:NSURLProtocol {@public NSData *body;}
@end
static NSMutableArray<Web *> *Asked;
@implementation Web
+ (BOOL)canInitWithRequest:(NSURLRequest *)r {return YES;}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)r {return r;}
- (void)stopLoading {}
- (void)head:(NSInteger)status type:(NSString *)type {[self.client URLProtocol:self didReceiveResponse:[[NSHTTPURLResponse alloc]initWithURL:self.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":type}] cacheStoragePolicy:NSURLCacheStorageNotAllowed];}
- (void)say:(NSString *)text {[self.client URLProtocol:self didLoadData:[text dataUsingEncoding:NSUTF8StringEncoding]];}
- (void)end {[self.client URLProtocolDidFinishLoading:self];}
- (void)fail:(NSInteger)code {[self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:code userInfo:nil]];}
- (void)startLoading {
    NSInputStream *in=self.request.HTTPBodyStream;NSMutableData *all=[NSMutableData dataWithData:self.request.HTTPBody?:NSData.data];
    if(in){[in open];uint8_t b[4096];NSInteger n;while((n=[in read:b maxLength:sizeof b])>0)[all appendBytes:b length:(NSUInteger)n];[in close];}
    body=all;dispatch_async(dispatch_get_main_queue(),^{[Asked addObject:self];});
}
@end
static NSURLSessionConfiguration *(*StockConfiguration)(id,SEL);
static NSURLSessionConfiguration *OnlyWeb(id self,SEL cmd) {NSURLSessionConfiguration *c=StockConfiguration(self,cmd);c.protocolClasses=@[Web.class];return c;}

static void WaitAt(int line,BOOL (^done)(void)) {
    NSDate *start=NSDate.date;
    while(!done()){if(-start.timeIntervalSinceNow>20){fprintf(stderr,"nothing came, line %d\n%s\n",line,Out.description.UTF8String);abort();}[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];}
}
#define Wait(...) WaitAt(__LINE__,__VA_ARGS__)
// Hermes' clock and timers, made up.
static double Now=1000;
static NSMutableArray<NSArray *> *Timers;
static void Settle(void) {for(int i=0;i<12;i++)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];}

static void Pass(double seconds) {
    for(double end=Now+seconds;;){
        NSArray *next=nil;for(NSArray *t in Timers)if([t[0] doubleValue]<=end&&(!next||[t[0] doubleValue]<[next[0] doubleValue]))next=t;
        if(!next){Now=end;return;}
        [Timers removeObjectIdenticalTo:next];Now=MAX(Now,[next[0] doubleValue]);((dispatch_block_t)next[1])();Settle();
    }
}

// ---- The turns ----
static NSString *const Custom=@"https://model.example/v1/chat/completions",*const Own=@"https://hermes.example/p/glasses",*const Run=@"run_0123456789abcdef0123456789abcdef";
static NSString *OwnKey;
static NSObject *Listener;
static NSUInteger Turn;
static void Same(int line,id got,id want) {if(![got isEqual:want]){fprintf(stderr,"line %d: got %s\nwant %s\n",line,[got description].UTF8String,[want description].UTF8String);abort();}}
#define SAME(got,...) Same(__LINE__,got,__VA_ARGS__)
static NSMutableArray<NSArray *> *Posted;   // the notifications
static void Fresh(NSInteger mode) {
    [Hermes() forgetWaiting];   // what the case before left
    for(NSString *k in Prefs.dictionaryRepresentation.allKeys)[Prefs removeObjectForKey:k];
    [Prefs setInteger:mode forKey:@"mode"];[Prefs setBool:YES forKey:@"voiceExitCommands"];
    [Prefs setObject:Custom forKey:@"endpoint"];[Prefs setObject:@"my-model" forKey:@"model"];StoreKey(Custom,@"custom-key");
    [Prefs setObject:Own forKey:@"hermesAddress"];StoreKey(Own,OwnKey);
    Controller=[TIOController new];Listener=[NSObject new];Out=[NSMutableArray new];Asked=[NSMutableArray new];AppleAsked=[NSMutableArray new];AppleThere=YES;Stopped=0;Spoken=[NSMutableArray new];
}
// The wearer said it and RayNeo's cloud recognised it; its own plain chat answer follows.
static void Hear(NSString *text,BOOL final) {AsrHook(Listener,@selector(onAsrResult:isFinish:sessionId:),text,final,[NSString stringWithFormat:@"s%lu",(unsigned long)Turn]);}
static void Cloud(id command) {
    RayNeoNlpResultWrapper *r=[RayNeoNlpResultWrapper new];r.domain=r.intent=@"chat";r.sub=@"workflow";r.offline=@NO;r.finished=@YES;r.command=command;
    r.sessionId=[NSString stringWithFormat:@"s%lu",(unsigned long)Turn];r.answer=@"RayNeo says hi.";
    NlpHook(Listener,@selector(onNlpResult:),r);CompleteHook(Listener,@selector(onResponseComplete));
}
static void Say(NSString *text) {Turn++;AudioStartHook(Listener,@selector(onAudioRecordStart));Hear(text,YES);Cloud(nil);}
static void Over(void) {Wait(^BOOL{return Controller.responseDone;});Settle();}
static NSString *Address(Web *w) {return w.request.URL.absoluteString;}
static NSArray *Said(Web *w) {return [[NSJSONSerialization JSONObjectWithData:w->body options:0 error:nil][@"messages"] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"role != 'system'"]];}
static NSString *Piece(NSString *text,BOOL end) {return [NSString stringWithFormat:@"data: {\"choices\":[{\"delta\":{\"content\":\"%@\"}%@}]}\n\n",text,end?@",\"finish_reason\":\"stop\"":@""];}

// The four choices there were before: what each does with one question, word for word.
static void AsBefore(void) {
    NSString *q=@"What is new?",*heard=@"asr What is new? 1";
    // RayNeo assistant: all of it goes through.
    Fresh(0);Say(q);Settle();SAME(Out,@[heard,@"nlp [RayNeo says hi.] 1",@"done"]);assert(!Asked.count&&!AppleAsked.count&&![Controller.history snapshot].count);
    // Test replies.
    Fresh(1);Say(q);Over();assert(Out.count==3&&[Out[1] hasPrefix:@"nlp ["]&&[Out[1] hasSuffix:@"] 1"]&&![Out[1] containsString:@"RayNeo says"]&&[Out[2] isEqual:@"done"]&&!Asked.count);
    // Custom model: its address, its key, the pieces, the history.
    Fresh(2);Say(q);Wait(^BOOL{return Asked.count==1;});
    assert([Address(Asked[0]) isEqual:Custom]&&[[Asked[0].request valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer custom-key"]);
    [Asked[0] head:200 type:@"text/event-stream"];[Asked[0] say:Piece(@"Custom ",NO)];Wait(^BOOL{return Out.count==2;});[Asked[0] say:Piece(@"says hi.",YES)];Over();
    SAME(Out,@[heard,@"nlp [Custom ] 0",@"nlp [says hi.] 0",@"nlp [] 1",@"done"]);
    NSArray *history=@[@{@"role":@"user",@"content":q},@{@"role":@"assistant",@"content":@"Custom says hi."}];
    SAME([Controller.history snapshot],history);
    Out=[NSMutableArray new];Say(@"And now?");Wait(^BOOL{return Asked.count==2;});
    SAME(Said(Asked[1]),[history arrayByAddingObject:@{@"role":@"user",@"content":@"And now?"}]);
    // New speech ends the answer; nothing of it comes later.
    Hear(@"Wait",NO);[Asked[1] head:200 type:@"text/event-stream"];[Asked[1] say:Piece(@"late",YES)];Settle();SAME(Out,@[@"asr And now? 1",@"asr Wait 0"]);
    // Its service can't be reached: Apple answers when that is switched on, an error otherwise.
    Fresh(2);[Prefs setBool:YES forKey:@"appleFallback"];Say(q);Wait(^BOOL{return Asked.count==1;});[Asked[0] fail:NSURLErrorCannotConnectToHost];Over();
    SAME(Out,@[heard,@"nlp [[On-device] Apple ] 0",@"nlp [says hi.] 1",@"done"]);
    Fresh(2);Say(q);Wait(^BOOL{return Asked.count==1;});[Asked[0] fail:NSURLErrorCannotConnectToHost];Over();assert(Out.count==3&&[Out[1] hasPrefix:@"nlp [\n["]&&!AppleAsked.count&&![Controller.history snapshot].count);
    Fresh(2);[Prefs removeObjectForKey:@"endpoint"];Say(q);Over();assert(Out.count==3&&[Out[1] hasPrefix:@"nlp [\n["]&&!Asked.count);
    // Apple on-device.
    Fresh(3);Say(q);Over();SAME(Out,@[heard,@"nlp [Apple ] 0",@"nlp [says hi.] 1",@"done"]);assert(!Asked.count);
    SAME([Controller.history snapshot],@[@{@"role":@"user",@"content":q},@{@"role":@"assistant",@"content":@"Apple says hi."}]);
    // With every choice an exit word ends the window, and a command stays RayNeo's.
    for(NSInteger mode=0;mode<4;mode++){
        Fresh(mode);Say(q);Hear(@"Never mind.",YES);Settle();assert(Stopped==1&&Controller.voiceExited);
        Fresh(mode);Turn++;Hear(@"Set a timer",YES);Cloud(NSObject.new);Settle();SAME(Out,@[@"asr Set a timer 1",@"nlp [RayNeo says hi.] 1",@"done"]);assert(!Asked.count&&!AppleAsked.count);
    }
}

// The Custom model stops at the length limit it was given: more of it while the model may think first, a normal answer with
// a line of ours when there is text, and an error that says why when there is none.
static void TooLong(void) {
    NSString *q=@"What is new?",*heard=@"asr What is new? 1";
    NSString *(^limit)(NSString *)=^(NSString *text){return [Piece(text,YES) stringByReplacingOccurrencesOfString:@"stop" withString:@"length"];};
    for(int off=0;off<2;off++){
        Fresh(2);[Prefs setBool:off forKey:@"deepseekDisableThinking"];Say(q);Wait(^BOOL{return Asked.count==1;});
        NSDictionary *body=[NSJSONSerialization JSONObjectWithData:Asked[0]->body options:0 error:nil];assert([body[@"max_tokens"] integerValue]==(off?1024:4096)&&[body[@"thinking"][@"type"] isEqual:@"disabled"]==off);
        [Asked[0] head:200 type:@"text/event-stream"];[Asked[0] say:Piece(@"One, two",NO)];Wait(^BOOL{return Out.count==2;});[Asked[0] say:limit(@", thr")];Over();
        SAME(Out,@[heard,@"nlp [One, two] 0",@"nlp [, thr] 0",@"nlp [\n[Cut off at the length limit.]] 0",@"nlp [] 1",@"done"]);
        SAME([Controller.history snapshot],(@[@{@"role":@"user",@"content":q},@{@"role":@"assistant",@"content":@"One, two, thr"}]));
    }
    // The line belongs to that answer alone.
    Say(@"And now?");Wait(^BOOL{return Asked.count==2;});[Asked[1] head:200 type:@"text/event-stream"];[Asked[1] say:Piece(@"Yes.",YES)];Over();assert([[Controller.history snapshot].lastObject[@"content"] isEqual:@"Yes."]);
    // Without text: turning Deep thinking off is advice only for a request that let the model think.
    for(int off=0;off<2;off++)for(NSString *text in @[@"",@" "]){
        Fresh(2);[Prefs setBool:off forKey:@"deepseekDisableThinking"];Say(q);Wait(^BOOL{return Asked.count==1;});[Asked[0] head:200 type:@"text/event-stream"];[Asked[0] say:limit(text)];Over();
        SAME(Out.lastObject,@"done");NSString *said=Out[Out.count-2];
        assert([said containsString:@"The model reached its length limit before it wrote an answer."]&&[said containsString:@"Deep thinking"]==!off&&![Controller.history snapshot].count);
    }
    for(NSString *language in @[@"en",@"zh"]){
        NSString *plain=TIOWebStatusText(@"lengthEmpty",language),*advice=TIOWebStatusText(@"lengthEmpty.thinking",language),*name=[language isEqual:@"en"]?@"Deep thinking":@"深度思考";
        assert(plain.length&&[advice hasPrefix:plain]&&[advice containsString:name]&&![plain containsString:name]);
    }
}

// The same words twice under one session id, which RayNeo keeps over several rounds.
static void Twice(void) {
    NSString *q=@"And the next one?";
    Fresh(2);Say(q);
    for(NSUInteger round=1;;round++){
        Wait(^BOOL{return Asked.count==round;});SAME([Said(Asked.lastObject).lastObject objectForKey:@"content"],q);
        [Asked.lastObject head:200 type:@"text/event-stream"];[Asked.lastObject say:Piece(@"Here it is.",YES)];Over();assert([Out.lastObject isEqual:@"done"]);
        if(round==3)break;
        // A new recording, once with a part of the words first and once without.
        AudioStartHook(Listener,@selector(onAudioRecordStart));if(round==1)Hear(@"And the",NO);Hear(q,YES);Cloud(nil);
    }
    // A final text that is reported again within one recording is one question, with all its words.
    Fresh(2);Turn++;AudioStartHook(Listener,@selector(onAudioRecordStart));Hear(q,YES);Hear(@"And the",NO);Hear(q,YES);Cloud(nil);Hear(q,YES);Cloud(nil);
    Wait(^BOOL{return Asked.count==1;});SAME([Said(Asked[0]).lastObject objectForKey:@"content"],q);Settle();assert(Asked.count==1);[Controller cancel];
}

// ---- Read aloud ----
static void Aloud(NSInteger mode) {Fresh(mode);[Prefs setBool:YES forKey:@"ttsEnabled"];VoiceTTS=[TIOVoiceTTS new];}
// Our own answer breaks off after its first sentence. The speech is told that this was the end: only then does it give the
// audio back to the app that played before.
static void BreaksOff(void) {
    NSString *first=@"The first sentence. ";
    for(int how=0;how<4;how++){
        Aloud(2);Say(@"What is new?");Wait(^BOOL{return Asked.count==1;});
        if(how==3){[Asked[0] fail:NSURLErrorNetworkConnectionLost];Over();SAME(Spoken,@[]);continue;}   // nothing was said yet
        [Asked[0] head:200 type:@"text/event-stream"];[Asked[0] say:Piece(first,NO)];Wait(^BOOL{return Out.count==2;});SAME(Spoken,@[@"[The first sentence. ] 0"]);
        if(how==0)[Asked[0] fail:NSURLErrorNetworkConnectionLost];                                         // the connection
        else if(how==1)[Controller emitText:@"Another one." done:NO error:nil generation:Controller.generation];   // a text that takes back what was shown
        else {Controller.responseTemplate=NSObject.new;[Controller emitText:[first stringByAppendingString:@"More."] done:NO error:nil generation:Controller.generation];}   // no reply to copy
        Over();SAME(Spoken,(@[@"[The first sentence. ] 0",@"[The first sentence. ] 1"]));assert([Out.lastObject isEqual:@"done"]);
    }
    // With the voice off nothing is read aloud, neither a whole answer nor one that breaks off, though the speech is there.
    for(int whole=0;whole<2;whole++){
        Aloud(2);[Prefs setBool:NO forKey:@"ttsEnabled"];Say(@"What is new?");Wait(^BOOL{return Asked.count==1;});
        [Asked[0] head:200 type:@"text/event-stream"];[Asked[0] say:Piece(first,whole)];if(!whole){Wait(^BOOL{return Out.count==2;});[Asked[0] fail:NSURLErrorNetworkConnectionLost];}
        Over();assert([Out[1] containsString:@"The first sentence. "]&&[Out.lastObject isEqual:@"done"]&&VoiceTTS);SAME(Spoken,@[]);
    }
}

// Digits alone are read in the app's language, also when that was changed since the app started.
static void SpokenLanguage(void) {
    for(NSInteger mode=0;mode<3;mode+=2)for(NSString *language in @[@"zh-Hans",@"en"]){
        Aloud(mode);TIOSetUILanguageOverride(language);Say(@"What is new?");SAME(VoiceTTS.fallbackLanguage,language);[Controller cancel];Settle();
    }
}

// RayNeo's own answer: it comes in pieces, each only what is new.
static void Part(NSString *text) {
    RayNeoNlpResultWrapper *r=[RayNeoNlpResultWrapper new];r.domain=r.intent=@"chat";r.sub=@"workflow";r.offline=@NO;r.finished=@NO;r.answer=text;
    r.sessionId=[NSString stringWithFormat:@"s%lu",(unsigned long)Turn];NlpHook(Listener,@selector(onNlpResult:),r);
}
static void OwnAnswer(void) {
    // A piece that is the start of the answer again, or that starts with all there was, is said like any other.
    for(NSArray *parts in @[@[@"The first. ",@"The",@" second."],@[@"1",@"10",@" times."]]){
        Aloud(0);Turn++;Hear(@"What is new?",YES);for(NSString *part in parts)Part(part);CompleteHook(Listener,@selector(onResponseComplete));Settle();
        SAME(Spoken.lastObject,([NSString stringWithFormat:@"[%@] 1",[parts componentsJoinedByString:@""]]));
    }
    // Speaking into it ends it, whether its end comes late or never. The next answer is read alone.
    for(int late=0;late<2;late++){
        Aloud(0);Turn++;Hear(@"What is new?",YES);Part(@"An old answer. ");Hear(@"And",NO);NSUInteger said=Spoken.count;
        if(late){CompleteHook(Listener,@selector(onResponseComplete));Settle();assert(Spoken.count==said);}
        Hear(@"And tomorrow?",YES);Part(@"A new one.");CompleteHook(Listener,@selector(onResponseComplete));Settle();
        SAME([Spoken subarrayWithRange:NSMakeRange(said,Spoken.count-said)],(@[@"[A new one.] 0",@"[A new one.] 1"]));
    }
}

// ---- Hermes ----
static NSString *Event(NSInteger seq,NSString *name,NSDictionary *more) {
    NSMutableDictionary *j=[@{@"event":name,@"run_id":Run,@"seq":@(seq)} mutableCopy];[j addEntriesFromDictionary:more];
    return [NSString stringWithFormat:@"data: %@\n\n",[[NSString alloc]initWithData:[NSJSONSerialization dataWithJSONObject:j options:0 error:nil] encoding:NSUTF8StringEncoding]];
}
static Web *Next(NSUInteger count) {Wait(^BOOL{return Asked.count==count;});return Asked.lastObject;}
static void Ends(Web *w,NSInteger status,NSString *body) {[w head:status type:@"application/json"];[w say:body];[w end];Settle();}
static Web *Accept(void) {   // the start accepted, its stream open
    Wait(^BOOL{return [Address(Asked.lastObject) isEqual:[Own stringByAppendingString:@"/v1/runs"]];});NSUInteger n=Asked.count;
    [Asked.lastObject head:202 type:@"application/json"];[Asked.lastObject say:[NSString stringWithFormat:@"{\"run_id\":\"%@\"}",Run]];[Asked.lastObject end];
    Web *stream=Next(n+1);assert([Address(stream) hasSuffix:@"/events"]);[stream head:200 type:@"text/event-stream"];return stream;
}
static void NoLink(void) {for(NSUInteger n=Asked.count;!Controller.responseDone;n++){[Next(n) fail:NSURLErrorNotConnectedToInternet];Settle();Pass(Controller.responseDone?0:1);if(!Controller.responseDone&&Asked.count==n)Pass(7);}}
static NSString *Line(NSString *key) {NSString *line=TIOTextForLanguage(key,@"en");assert(![line isEqual:key]);return line;}
static NSMutableSet<NSString *> *Hosts;   // that a turn in mode 4 reached
static void Reached(void) {for(Web *w in Asked){[Hosts addObject:w.request.URL.host];assert([[w.request valueForHTTPHeaderField:@"Authorization"] isEqual:[@"Bearer " stringByAppendingString:OwnKey]]);}}

// However a voice turn ends while Hermes is chosen, the Custom model, set up and ready here, hears nothing of it.
static void NeverCustom(void) {
    NSString *q=@"What is new?",*heard=@"asr What is new? 1";Hosts=[NSMutableSet new];
    Fresh(4);Say(q);Web *start=Next(1);assert([[NSJSONSerialization JSONObjectWithData:start->body options:0 error:nil][@"input"] isEqual:q]);
    Web *stream=Accept();[stream say:Event(0,@"message.delta",@{@"delta":@"Hermes "})];Wait(^BOOL{return Out.count==2;});
    [stream say:Event(1,@"run.completed",@{@"output":@"Hermes says hi."})];Over();
    SAME(Out,@[heard,@"nlp [Hermes ] 0",@"nlp [says hi.] 1",@"done"]);Reached();
    // Refused in every way.
    for(NSNumber *status in @[@400,@401,@404,@405]){Fresh(4);[Prefs setBool:YES forKey:@"appleFallback"];Say(q);Ends(Next(1),status.integerValue,@"{}");Over();assert(Out.count==3&&!AppleAsked.count);Reached();}
    // No way to Hermes: the question is kept, also when Apple could answer, and goes to Hermes alone, whoever answers by then.
    for(int fallback=0;fallback<2;fallback++){
        Fresh(4);[Prefs setBool:fallback forKey:@"appleFallback"];Say(q);NoLink();Settle();
        SAME(Out,@[heard,[NSString stringWithFormat:@"nlp [%@] 1",Line(@"hermes.kept")],@"done"]);assert(!AppleAsked.count&&![Controller.history snapshot].count&&Hermes().tasks[0].phase==TIOHermesWaiting);
        [Prefs setInteger:2 forKey:@"mode"];NSUInteger n=Asked.count;Pass(30);Next(n+1);Reached();
    }
    // The next question that Hermes takes brings the kept one along.
    Fresh(4);Say(q);NoLink();NSUInteger tries=Asked.count;Say(@"And now?");[Next(tries+1) head:202 type:@"application/json"];[Asked.lastObject say:[NSString stringWithFormat:@"{\"run_id\":\"%@\"}",Run]];[Asked.lastObject end];Wait(^BOOL{return Asked.count==tries+3;});Reached();
    [Controller cancel];Settle();[Hermes() forgetAllWithKey:nil];Settle();
    // Not set up: no address, no key, an address that isn't one.
    for(int i=0;i<3;i++)for(int fallback=0;fallback<2;fallback++){
        Fresh(4);[Prefs setBool:fallback forKey:@"appleFallback"];
        if(i==0)[Prefs removeObjectForKey:@"hermesAddress"];else if(i==1)StoreKey(Own,@"");else [Prefs setObject:Custom forKey:@"hermesAddress"];
        assert(AnswerModeInEffect(4)==(fallback?3:-1));
        Say(q);Over();assert(!Asked.count&&AppleAsked.count==(NSUInteger)fallback&&(fallback||[Out[1] containsString:Line(@"hub.mode.hermes.unset")]));
    }
    Fresh(4);assert(AnswerModeInEffect(4)==4);[Prefs removeObjectForKey:@"endpoint"];assert(AnswerModeInEffect(4)==4&&AnswerModeInEffect(2)==-1);
    // A command stays RayNeo's.
    Fresh(4);Turn++;Hear(@"Set a timer",YES);Cloud(NSObject.new);Settle();assert(!Asked.count&&[Out[1] isEqual:@"nlp [RayNeo says hi.] 1"]);
    SAME(Hosts,[NSSet setWithObject:@"hermes.example"]);
    // The test on the Custom model page is no voice turn and still asks the Custom model.
    Fresh(4);TIORequest *test=[TIORequest new];test.config=@{@"endpoint":Custom,@"model":@"my-model",@"key":@"typed-key"};[test startQuestion:@"Test"];
    assert([Address(Next(1)) isEqual:Custom]);[test cancel];
}

static NSArray *Rows(NSString *question,NSString *answer) {return @[@{@"role":@"user",@"content":question},@{@"role":@"assistant",@"content":answer}];}
static NSString *Nlp(NSString *text,BOOL done) {return [NSString stringWithFormat:@"nlp [%@] %d",text,done];}
static NSUInteger Stops(void) {NSUInteger n=0;for(Web *w in Asked)if([Address(w) hasSuffix:@"/stop"])n++;return n;}
static void StopArrives(void) {Wait(^BOOL{return Stops()==1;});Ends(Asked.lastObject,200,@"{}");assert(!Hermes().tasks.count);}

// Our own lines are shown and stay out of the history; every end of a turn says what happened.
static void Lines(void) {
    NSString *q=@"What is new?",*heard=@"asr What is new? 1",*working=Line(@"hermes.working");
    Fresh(4);Say(q);Web *stream=Accept();Pass(8);[stream say:Event(0,@"message.delta",@{@"delta":@"Hermes says "})];Wait(^BOOL{return Out.count==3;});
    [stream say:Event(1,@"run.completed",@{@"output":@"Hermes says hi."})];Over();
    SAME(Out,@[heard,Nlp(working,NO),Nlp(@"\nHermes says ",NO),Nlp(@"hi.",YES),@"done"]);SAME([Controller.history snapshot],Rows(q,@"Hermes says hi."));
    // That pair goes to Apple later on, never to the Custom model.
    [Prefs setInteger:2 forKey:@"mode"];Say(@"And now?");SAME(Said(Next(3)),@[@{@"role":@"user",@"content":@"And now?"}]);[Controller cancel];
    [Prefs setInteger:3 forKey:@"mode"];Say(@"And now?");Over();SAME(AppleAsked[0][@"history"],Rows(q,@"Hermes says hi."));
    // What Apple answers with that pair in view may repeat it, and so may its next answer: none of it goes there either.
    Say(@"When was that again?");Over();[Prefs setInteger:2 forKey:@"mode"];NSUInteger asked=Asked.count;Say(@"And now?");SAME(Said(Next(asked+1)),@[@{@"role":@"user",@"content":@"And now?"}]);[Controller cancel];
    assert([Controller.history snapshot].count==6);
    // With no answer of Hermes in view Apple's goes along, as before.
    Fresh(3);Say(q);Over();[Prefs setInteger:2 forKey:@"mode"];Say(@"And now?");SAME(Said(Next(1)),([Rows(q,@"Apple says hi.") arrayByAddingObject:@{@"role":@"user",@"content":@"And now?"}]));[Controller cancel];
    // An answer Apple gave in place of a Hermes that is not set up was meant for Hermes as well.
    Fresh(4);[Prefs setBool:YES forKey:@"appleFallback"];[Prefs removeObjectForKey:@"hermesAddress"];Say(q);Over();Settle();SAME([Controller.history snapshot],Rows(q,@"[On-device] Apple says hi."));assert(![Controller.history snapshotWithoutHermes].count);
    // A failed run: how far it got, then the problem. Not a finished answer, so not in the history.
    Fresh(4);Say(q);stream=Accept();[stream say:Event(0,@"run.failed",@{@"output":@"Two of three."})];Over();
    SAME(Out,@[heard,Nlp([NSString stringWithFormat:@"Two of three.\n%@",Line(@"hermes.problem.failed")],YES),@"done"]);assert(![Controller.history snapshot].count);
    Fresh(4);Say(q);[Accept() say:Event(0,@"run.completed",@{@"output":@""})];Over();SAME(Out,@[heard,Nlp(Line(@"hermes.problem.failed"),YES),@"done"]);assert(![Controller.history snapshot].count);
    // More than fits on the glasses: the history has all of it.
    Fresh(4);Say(q);NSString *lots=[@"" stringByPaddingToLength:700 withString:@"abcdefghi " startingAtIndex:0];lots=[lots stringByAppendingString:@"."];
    [Accept() say:Event(0,@"run.completed",@{@"output":lots})];Over();SAME(Out[1],Nlp([NSString stringWithFormat:@"%@…\n%@",[lots substringToIndex:600],Line(@"hermes.cut")],YES));SAME([Controller.history snapshot],Rows(q,lots));
    // Permission is given on the phone, not here.
    Fresh(4);Say(q);[Accept() say:Event(0,@"approval.request",@{@"request_id":@"q1",@"command":@"x"})];Over();SAME(Out,@[heard,Nlp(Line(@"hermes.needsOK"),YES),@"done"]);
    for(TIOHermesTask *t in Hermes().tasks)[t stop];StopArrives();
    // Every problem has a line of its own, in both languages.
    for(NSString *language in @[@"What",@"什么"]){NSMutableSet *lines=[NSMutableSet new];for(int p=TIOHermesNoConnection;p<=TIOHermesUnsent;p++)[lines addObject:HermesProblemLine((TIOHermesProblem)p,language)];
        assert(lines.count==TIOHermesUnsent);for(NSString *line in lines)assert(![line hasPrefix:@"hermes."]);}
    // In the language of the question.
    Fresh(4);[Prefs removeObjectForKey:@"hermesAddress"];Say(@"有什么新消息？");Over();SAME(Out[1],Nlp(@"请先在“Hermes”中填写地址和密钥。",YES));
}

// An exit word, new speech and another choice stop an open answer. A task that goes on in the background is none of theirs.
static void Stops4(void) {
    NSString *q=@"What is new?",*heard=@"asr What is new? 1";
    for(int how=0;how<3;how++){
        Fresh(4);Say(q);Web *stream=Accept();[stream say:Event(0,@"message.delta",@{@"delta":@"Hermes "})];Wait(^BOOL{return Out.count==2;});
        if(how==0)Hear(@"Never mind.",YES);else if(how==1)Hear(@"Wait",NO);else [Controller cancel];   // what -setAnswerMode: does first
        StopArrives();[stream say:Event(1,@"run.completed",@{@"output":@"Hermes says hi."})];Settle();
        NSArray *shown=@[heard,@"nlp [Hermes ] 0"];SAME(Out,how==1?[shown arrayByAddingObject:@"asr Wait 0"]:shown);assert(Stopped==(how==0)&&![Controller.history snapshot].count);
    }
    Fresh(4);Say(q);Web *stream=Accept();Pass(8);[stream say:@": keepalive\n\n"];Settle();Pass(17);assert(Controller.responseDone);
    SAME(Out,@[heard,Nlp(Line(@"hermes.working"),NO),Nlp([@"\n" stringByAppendingString:Line(@"hermes.later")],YES),@"done"]);
    Hear(@"Never mind.",YES);Say(@"And now?");Hear(@"Wait",NO);[Controller cancel];Settle();
    NSUInteger away=0;for(TIOHermesTask *t in Hermes().tasks)away+=t.phase==TIOHermesAway;
    assert(away==1&&!Stops());
    for(TIOHermesTask *t in Hermes().tasks)[t stop];Settle();
}

// A run that went on in the background, as each of the cases below finds it.
static void Background(void) {
    Say(@"Look through my mail");Accept();Pass(25);assert(Controller.responseDone&&Hermes().tasks.count==1&&Hermes().tasks[0].phase==TIOHermesAway&&[Prefs arrayForKey:@"hermesRuns"].count==1);
}
// The one stop with the old key, and then nothing more.
static void Dropped(NSUInteger asked) {
    Web *stop=Next(asked+1);assert([Address(stop) isEqual:([NSString stringWithFormat:@"%@/v1/runs/%@/stop",Own,Run])]&&[[stop.request valueForHTTPHeaderField:@"Authorization"] isEqual:[@"Bearer " stringByAppendingString:OwnKey]]);
    Ends(stop,200,@"{}");Pass(100000);assert(Asked.count==asked+1&&!Hermes().tasks.count&&![Prefs arrayForKey:@"hermesRuns"]);
}
// What the Hermes page saves and removes.
static void Connection(void) {
    NSString *other=@"https://other.example",*key=[@"" stringByPaddingToLength:40 withString:@"another-" startingAtIndex:0];
    [Hermes() forgetAllWithKey:nil];   // what the cases before left
    Fresh(0);StoreKey(Own,@"");[Prefs removeObjectForKey:@"hermesAddress"];
    for(NSString *wrong in @[@"",@"http://hermes.example",@"https://hermes.example/v1/runs"])SAME(HermesSave(wrong,key).allKeys,@[@"address"]);
    SAME(HermesSave(other,@"short"),(@{@"key":TIOText(@"hub.hermes.key.error")}));SAME(HermesSave(other,@""),(@{@"key":TIOText(@"hub.hermes.key.missing")}));
    assert(!HermesReady()&&![Prefs stringForKey:@"hermesAddress"]&&!ReadKey(other).length&&AnswerModeInEffect(4)==-1);
    assert(!HermesSave(@" https://hermes.example/p/glasses/ ",OwnKey)&&HermesReady()&&[HermesAddress().absoluteString isEqual:Own]&&[ReadKey(Own) isEqual:OwnKey]);
    for(id value in Prefs.dictionaryRepresentation.allValues)assert(![[value description] containsString:OwnKey]);
    // The same address without a key keeps both, and a task goes on.
    Fresh(4);Background();NSUInteger asked=Asked.count;assert(!HermesSave(Own,@"")&&HermesReady()&&Hermes().tasks.count==1);
    // Another address: the old key goes and its task with it.
    assert(!HermesSave(other,key)&&!ReadKey(Own).length&&[ReadKey(other) isEqual:key]&&[HermesAddress().absoluteString isEqual:other]);Dropped(asked);
    assert([Prefs integerForKey:@"mode"]==4);
    // Remove takes everything and gives the answers back to RayNeo; another choice stays.
    for(NSNumber *mode in @[@4,@2]){
        Fresh(4);StoreKey(other,@"");Background();asked=Asked.count;[Prefs setObject:mode forKey:@"mode"];
        assert(HermesRemove()&&!HermesReady()&&![Prefs stringForKey:@"hermesAddress"]&&![Prefs stringForKey:@"hermesConversation"]&&!ReadKey(Own).length);
        assert([Prefs integerForKey:@"mode"]==(mode.integerValue==4?0:2));Dropped(asked);
    }
    assert(HermesRemove());
    // An open answer is stopped first, and the stop has the key although it is gone by then.
    Fresh(4);Say(@"What is new?");Accept();asked=Asked.count;assert(HermesRemove());Settle();assert(Asked.count>asked);
    for(NSUInteger i=asked;i<Asked.count;i++)assert([Address(Asked[i]) hasSuffix:@"/stop"]);
    assert([[Asked.lastObject.request valueForHTTPHeaderField:@"Authorization"] isEqual:[@"Bearer " stringByAppendingString:OwnKey]]&&!Hermes().tasks.count);
    // Clear conversation memory: the next question starts a conversation, and a task goes on.
    Fresh(4);Background();assert([Prefs stringForKey:@"hermesConversation"]);[Controller.history appendQuestion:@"a" answer:@"b" hermes:NO];ClearHistory();
    assert(![Prefs stringForKey:@"hermesConversation"]&&![Controller.history snapshot].count&&![Prefs integerForKey:@"mode"]&&Hermes().tasks.count==1);HermesRemove();Settle();
}
// The Custom model page: one key at a time, and Remove deletes each that was ever saved there. The keys of Hermes and of the
// search service stay, and so does everything of others, whatever its account is called.
static NSString *const Service=@"io.turboio.official-private-addon",*const Search=@"https://api.search.tinyfish.ai";
static NSArray<NSString *> *Accounts(void) {
    NSMutableArray *rows=[NSMutableArray new];for(NSDictionary *item in Items)[rows addObject:[NSString stringWithFormat:@"%@ %@",item[(__bridge id)kSecAttrService],item[(__bridge id)kSecAttrAccount]]];
    return [rows sortedArrayUsingSelector:@selector(compare:)];
}
static void ModelKeys(void) {
    NSString *a=@"https://a.example/v1/chat/completions",*b=@"https://b.example/v1/chat/completions",*c=@"https://c.example/chat/completions";
    Items=[NSMutableArray new];Fresh(2);StoreKey(Search,@"search-key");
    NSArray *others=@[@[@"com.rayneo.venus",a],@[@"com.rayneo.venus",Custom],@[@"io.turboio.official-knowledge",@"bridge-token"],@[@"TurboIO.DashboardBackend.v1",@"active"]];
    for(NSArray *o in others)[Items addObject:[@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:o[0],(__bridge id)kSecAttrAccount:o[1],(__bridge id)kSecValueData:NSData.data} mutableCopy]];
    StoreKey(Custom,@"");NSArray *stay=Accounts();assert(stay.count==6);
    NSArray *(^with)(NSString *)=^(NSString *address){return [[stay arrayByAddingObject:[NSString stringWithFormat:@"%@ %@",Service,address]] sortedArrayUsingSelector:@selector(compare:)];};
    // Another address takes the old key along; the same one without a key, or with another name, keeps it.
    assert(CustomModelSave(a,@"one",@"key-a")&&[ReadKey(a) isEqual:@"key-a"]);SAME(Accounts(),with(a));
    assert(CustomModelSave(a,@"two",@"")&&[ReadKey(a) isEqual:@"key-a"]&&[[Prefs stringForKey:@"model"] isEqual:@"two"]);
    assert(CustomModelSave(b,@"two",@"key-b")&&!ReadKey(a).length&&[ReadKey(b) isEqual:@"key-b"]&&[[Prefs stringForKey:@"endpoint"] isEqual:b]);SAME(Accounts(),with(b));
    // Remove, also with keys that an earlier version left behind.
    StoreKey(a,@"key-a");StoreKey(c,@"key-c");assert(Items.count==stay.count+3);[Controller.history appendQuestion:@"q" answer:@"a"];
    assert(CustomModelRemove());SAME(Accounts(),stay);assert(![Prefs stringForKey:@"endpoint"]&&![Prefs stringForKey:@"model"]&&![Controller.history snapshot].count);
    assert([ReadKey(Own) isEqual:OwnKey]&&[ReadKey(Search) isEqual:@"search-key"]&&HermesReady());
    assert(CustomModelRemove());SAME(Accounts(),stay);   // nothing to remove
    // The Keychain keeps an old key, the one in use, or doesn't say what it has: the custom model stays as it is, its key too.
    for(int how=0;how<3;how++){
        assert(CustomModelSave(b,@"two",@"key-b"));StoreKey(a,@"key-a");Kept=how==0?a:how==1?b:nil;Silent=how==2;
        assert(!CustomModelRemove()&&[[Prefs stringForKey:@"endpoint"] isEqual:b]&&[ReadKey(b) isEqual:@"key-b"]);Kept=nil;Silent=NO;
    }
    assert(CustomModelRemove());SAME(Accounts(),stay);
}

// A question that waits: Clear, Remove and another address take it along. One that may have arrived under the old key is given
// up when the key changes, with a notice that has no run to be named after.
static void Waits(void) {
    NSString *q=@"What is new?",*other=@"https://other.example",*key=[@"" stringByPaddingToLength:40 withString:@"another-" startingAtIndex:0];
    for(int how=0;how<3;how++){
        Fresh(4);Posted=[NSMutableArray new];Say(q);NoLink();assert(Hermes().tasks.count==1);
        if(how==0)ClearHistory();else if(how==1)assert(HermesRemove());else assert(!HermesSave(other,key));
        NSUInteger asked=Asked.count;Pass(100000);assert(!Hermes().tasks.count&&Asked.count==asked&&!Posted.count);
    }
    Fresh(4);StoreKey(other,@"");Say(q);NoLink();NSUInteger asked=Asked.count;Pass(30);[Next(asked+1) fail:NSURLErrorNetworkConnectionLost];Settle();
    assert(!HermesSave(Own,OwnKey)&&Hermes().tasks.count==1&&!HermesSave(Own,key)&&!Hermes().tasks.count);
    SAME(Posted,(@[@[@"waiting",@{@"title":Line(@"hermes.notify.problem"),@"body":Line(@"hermes.problem.unsent")}]]));
}
// The file that saves typing: read once, gone each time, its key nowhere but in the Keychain.
static void File(void) {
    NSString *path=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/CuckooHermes.json"];NSFileManager *files=NSFileManager.defaultManager;
    NSData *(^json)(id)=^(id j){return [NSJSONSerialization dataWithJSONObject:j options:0 error:nil];};NSData *good=json(@{@"address":Own,@"key":OwnKey});
    NSMutableData *big=[good mutableCopy];[big appendData:[[@"" stringByPaddingToLength:9000 withString:@" " startingAtIndex:0] dataUsingEncoding:NSUTF8StringEncoding]];
    void (^none)(void)=^{Fresh(0);StoreKey(Own,@"");[Prefs removeObjectForKey:@"hermesAddress"];};
    none();HermesImport();assert(!HermesReady());
    assert([good writeToFile:path atomically:YES]);HermesImport();assert(HermesReady()&&[ReadKey(Own) isEqual:OwnKey]&&![files fileExistsAtPath:path]&&![Prefs integerForKey:@"mode"]);
    for(NSData *refused in @[big,NSData.data,[@"no json" dataUsingEncoding:NSUTF8StringEncoding],json(@[Own,OwnKey]),json(@{@"address":Own}),json(@{@"address":@7,@"key":@[]}),json(@{@"address":@"http://hermes.example",@"key":OwnKey}),json(@{@"address":Own,@"key":@"short"})]){
        none();assert([refused writeToFile:path atomically:YES]);HermesImport();assert(!HermesReady()&&![Prefs stringForKey:@"hermesAddress"]&&!ReadKey(Own).length&&![files fileExistsAtPath:path]);
    }
    // A file that cannot be read goes too.
    none();assert([good writeToFile:path atomically:YES]&&[files setAttributes:@{NSFilePosixPermissions:@0} ofItemAtPath:path error:nil]);
    assert(![NSData dataWithContentsOfFile:path]);HermesImport();assert(!HermesReady()&&!ReadKey(Own).length&&![files fileExistsAtPath:path]);
    // A refused file leaves what is saved.
    Fresh(0);NSData *short1=json(@{@"address":@"https://other.example",@"key":@"short"});assert([short1 writeToFile:path atomically:YES]);HermesImport();assert(HermesReady()&&[HermesAddress().absoluteString isEqual:Own]&&![files fileExistsAtPath:path]);
}

// "You'll get a notification" is kept: for a permission and for the end, under the task's id, and the last answers have it.
static void Notifies(void) {
    Fresh(4);[Hermes() clearAnswers];Posted=[NSMutableArray new];Say(@"Look through my mail");Web *stream=Accept();[stream say:Event(0,@"approval.request",@{@"request_id":@"q1",@"command":@"delete_mail"})];Over();
    SAME(Posted,(@[@[Run,@{@"title":@"Hermes needs your OK",@"body":Line(@"hermes.notify.ok.body")}]]));
    NSUInteger asked=Asked.count;for(int i=0;i<10&&Asked.count==asked;i++)Pass(1);Ends(Next(asked+1),200,[NSString stringWithFormat:@"{\"run_id\":\"%@\",\"status\":\"completed\",\"output\":\"Three letters.\"}",Run]);
    SAME(Posted[1],(@[Run,@{@"title":@"Hermes is done",@"body":@"Three letters."}]));assert(Posted.count==2&&Hermes().answers.count==1);
    // An answer on the glasses needs none.
    Say(@"What is new?");[Accept() say:Event(0,@"run.completed",@{@"output":@"Nothing."})];Over();assert(Posted.count==2&&Hermes().answers.count==2);
    ClearHistory();assert(!Hermes().answers.count);
}

int main(void) {@autoreleasepool {
    Method m=class_getClassMethod(NSURLSessionConfiguration.class,@selector(ephemeralSessionConfiguration));StockConfiguration=(void *)method_setImplementation(m,(IMP)OnlyWeb);
    Class helper=objc_allocateClassPair(NSObject.class,"rayneo_venus_sdk_plugin.VoiceAssistantHelper",0);
    class_addMethod(helper,NSSelectorFromString(@"stopWorkflow"),(IMP)StockStop,"v@:");class_addMethod(object_getClass(helper),NSSelectorFromString(@"shared"),(IMP)StockHelper,"@@:");objc_registerClassPair(helper);
    OriginalAsr=StockAsr;OriginalNlp=(void *)StockNlp;OriginalComplete=StockDone;OriginalAudioStart=StockAudio;VoiceExitReady=YES;
    TIOSetUILanguageOverride(@"en");
    NSString *suite=[NSString stringWithFormat:@"org.turboio.tests.assistant.%d",getpid()];Prefs=[[NSUserDefaults alloc]initWithSuiteName:suite];Items=[NSMutableArray new];
    OwnKey=[@"" stringByPaddingToLength:40 withString:@"made-up_" startingAtIndex:0];Timers=[NSMutableArray new];
    Hermes().clock=^{return Now;};Hermes().after=^(double s,dispatch_block_t work){[Timers addObject:@[@(Now+s),[work copy]]];};
    Posted=[NSMutableArray new];HermesPost=^(NSString *task,NSDictionary *notice){[Posted addObject:@[task,notice]];};
    AsBefore();TooLong();Twice();BreaksOff();SpokenLanguage();OwnAnswer();NeverCustom();Lines();Stops4();Connection();Waits();File();Notifies();ModelKeys();
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:suite];
    puts("hermes-assistant: the four older choices as before, Hermes' answers, lines and stops, and nothing of them to the Custom model");
}return 0;}
