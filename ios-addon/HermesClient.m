#import "HermesClient.h"
#import "TIOLanguage.h"
#include <time.h>

#if TIO_WIRE_LOG
// A wire-log build records the assistant channel, on which the app hands every Hermes answer to Dart. Only the wire log's
// text rule (TIOWireLogIsText, from the wirelog-text series) writes those texts as their length. Without it this line stops
// the build: Hermes and a wire log that would keep its answers word for word are never built together.
#import "WireLog.h"
static BOOL (*const HermesNeedsWireLogTextRule)(NSString *,NSString *) __attribute__((unused))=TIOWireLogIsText;
#endif

static NSString *const RunsKey=@"hermesRuns",*const ConversationKey=@"hermesConversation";
NSNotificationName const TIOHermesDidChangeNotification=@"TIOHermesDidChange";
static const NSUInteger AnswersMost=25,NoticeMost=100;
static const NSUInteger BodyMost=4*1024*1024,ShownMost=600,AwayMost=3;
typedef NS_ENUM(NSInteger,TIOHermesRequest) {TIOHermesRequestStart,TIOHermesRequestStream,TIOHermesRequestState,TIOHermesRequestStop};

@interface TIOHermesTask () {
    @public
    TIOHermesRun _run;
    NSURL *_base;                    // a run stays with the Hermes it was started on
    NSString *_runID,*_conversation,*_requestKey;
    NSData *_body;                   // the start, the same bytes on every try; in memory only
    NSDate *_asked;
    NSString *_question,*_settled;   // _settled: the permission question that was answered; the state may name it once more
    TIOHermesNews *_wants;
    TIOHermesProblem _problem;
    TIOHermesStream *_stream;
    TIOHermesUpdate _update;
    __weak TIOHermesClient *_client;
    // The open request.
    NSUInteger _token;               // counts them, so nothing late reaches the next one
    TIOHermesRequest _kind;
    NSURLSessionDataTask *_request;
    NSMutableData *_received;
    double _tickAt;                  // the time of the earliest pending timer, or 0
}
@end
@interface TIOHermesClient () <NSURLSessionDataDelegate>
- (void)take:(TIOHermesTask *)t event:(TIOHermesEvent)event code:(int)code wait:(double)wait;
- (void)allow:(BOOL)allow task:(TIOHermesTask *)t done:(void (^)(NSString *))done;
@end

@implementation TIOHermesTask
- (instancetype)init {if((self=[super init]))_answer=[[TIOHermesAnswer alloc]initWithLimit:ShownMost];return self;}
- (TIOHermesPhase)phase {return _run.phase;}
- (NSString *)question {return _question;}
- (NSDate *)asked {return _asked;}
- (NSString *)ident {return _runID;}
- (TIOHermesProblem)problem {return _problem;}
- (TIOHermesNews *)wants {return _run.phase==TIOHermesAway?_wants:nil;}
- (void)allow:(BOOL)allow done:(void (^)(NSString *))done {[_client allow:allow task:self done:done];}
- (void)stop {_update=nil;[_client take:self event:TIOHermesEventStop code:0 wait:0];}
@end

// Whether a request failed before anything of it was sent. Any other failure may have come after Hermes had it.
static BOOL NeverLeft(NSURLSessionTask *task,NSError *error) {
    if(task.countOfBytesSent>0||![error.domain isEqual:NSURLErrorDomain])return NO;
    switch(error.code){
        case NSURLErrorNotConnectedToInternet:case NSURLErrorDataNotAllowed:case NSURLErrorInternationalRoamingOff:case NSURLErrorCallIsActive:
        case NSURLErrorCannotFindHost:case NSURLErrorDNSLookupFailed:case NSURLErrorCannotConnectToHost:case NSURLErrorAppTransportSecurityRequiresSecureConnection:
        case NSURLErrorSecureConnectionFailed:case NSURLErrorServerCertificateHasBadDate:case NSURLErrorServerCertificateUntrusted:
        case NSURLErrorServerCertificateHasUnknownRoot:case NSURLErrorServerCertificateNotYetValid:
            return YES;
    }
    return NO;
}

@implementation TIOHermesClient {
    NSUserDefaults *_store;
    NSURL *(^_address)(void);
    NSString *(^_key)(NSURL *);
    NSMutableArray<TIOHermesTask *> *_live,*_answers;
    NSURLSession *_session;
}
- (instancetype)initWithStore:(NSUserDefaults *)store address:(NSURL *(^)(void))address key:(NSString *(^)(NSURL *))key {
    if((self=[super init])){
        _store=store;_address=[address copy];_key=[key copy];_live=[NSMutableArray new];_answers=[NSMutableArray new];_rules=TIOHermesDefaults();
        _clock=^{return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)/1e9;};   // goes on while the phone sleeps; systemUptime does not
        _after=^(double seconds,dispatch_block_t work){dispatch_after(dispatch_walltime(NULL,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),work);};
    }
    return self;
}
- (NSArray<TIOHermesTask *> *)tasks {return [_live copy];}
- (NSArray<TIOHermesTask *> *)answers {return [_answers copy];}
- (void)clearAnswers {[_answers removeAllObjects];[self changed];}
- (void)changed {[NSNotificationCenter.defaultCenter postNotificationName:TIOHermesDidChangeNotification object:self];}

// Hermes lets one run at a time write to a conversation, so a question beside a background task gets another name. A run
// that is only being stopped gives way at once and does not count.
- (NSString *)freeConversation {
    NSString *name=[_store stringForKey:ConversationKey];
    if(!name.length){name=[@"glasses-" stringByAppendingString:NSUUID.UUID.UUIDString.lowercaseString];[_store setObject:name forKey:ConversationKey];}
    NSMutableSet *taken=[NSMutableSet new];
    for(TIOHermesTask *t in _live)if(t.phase==TIOHermesAway||t.phase==TIOHermesDropping)[taken addObject:t->_conversation];
    NSString *free=name;
    for(NSUInteger i=2;[taken containsObject:free];i++)free=[name stringByAppendingFormat:@"-%lu",(unsigned long)i];
    return free;
}
- (TIOHermesTask *)ask:(NSString *)question update:(TIOHermesUpdate)update {
    NSURL *base=_address();NSData *body=TIOHermesStartBody(question);
    if(!base||!body||!TIOHermesKeyValid(_key(base)))return nil;
    TIOHermesTask *t=[TIOHermesTask new];
    t->_run=TIOHermesMake(_rules);t->_client=self;t->_base=base;t->_body=body;t->_update=[update copy];t->_asked=NSDate.date;t->_question=[question copy];
    t->_conversation=[self freeConversation];t->_requestKey=NSUUID.UUID.UUIDString.lowercaseString;
    [_live addObject:t];
    [self take:t event:TIOHermesEventStart code:0 wait:0];
    return t;
}
- (void)restore {
    NSArray *rows=[_store arrayForKey:RunsKey];if(!rows.count)return;
    NSURL *base=_address();
    if(base)for(NSDictionary *row in rows){
        if(![row isKindOfClass:NSDictionary.class]||!TIOHermesRunIDValid(row[@"run"])||![row[@"asked"] isKindOfClass:NSDate.class]||![row[@"conversation"] isKindOfClass:NSString.class])continue;
        TIOHermesTask *t=[TIOHermesTask new];
        t->_asked=row[@"asked"];t->_client=self;t->_base=base;t->_runID=row[@"run"];t->_conversation=row[@"conversation"];
        t->_run=TIOHermesRestore(_rules,_clock(),-t->_asked.timeIntervalSinceNow,[row[@"stop"] isEqual:@YES]);
        [_live addObject:t];[self schedule:t];
    }
    [self save];
}
// The runs Hermes may still be working on. No question and no answer.
- (void)save {
    NSMutableArray *rows=[NSMutableArray new];
    for(TIOHermesTask *t in _live)if(t->_runID&&(t.phase==TIOHermesStreaming||t.phase==TIOHermesAway||t.phase==TIOHermesStopping))
        [rows addObject:@{@"run":t->_runID,@"asked":t->_asked,@"conversation":t->_conversation,@"stop":@(t.phase==TIOHermesStopping)}];
    if(rows.count)[_store setObject:rows forKey:RunsKey];else [_store removeObjectForKey:RunsKey];
}

- (void)newConversation {[_store removeObjectForKey:ConversationKey];}
- (void)forgetAllWithKey:(NSString *)key {
    for(TIOHermesTask *t in _live){
        [self close:t];t->_update=nil;t->_run.phase=TIOHermesEnded;
        if(!t->_runID||!TIOHermesKeyValid(key))continue;
        NSMutableURLRequest *r=[self request:TIOHermesRunURL(t->_base,t->_runID,@"stop") key:key];r.HTTPMethod=@"POST";
        [[self.session dataTaskWithRequest:r] resume];
    }
    [_live removeAllObjects];[self save];[self newConversation];[self clearAnswers];
}
// What an answer outside a run means; 0 without one.
static TIOHermesProblem ProblemOf(NSInteger status) {
    if(status>=200&&status<300)return TIOHermesNoProblem;
    return !status?TIOHermesNoConnection:status==401||status==403?TIOHermesBadToken:status==429?TIOHermesBusy:status>=500?TIOHermesDown:TIOHermesNotHermes;
}
- (void)reach:(NSURLRequest *)request done:(void (^)(NSInteger status,NSData *body))done {
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
        done(!error&&[response isKindOfClass:NSHTTPURLResponse.class]?((NSHTTPURLResponse *)response).statusCode:0,data);
    }] resume];
}
- (void)testAddress:(NSURL *)base key:(NSString *)key done:(void (^)(TIOHermesProblem))done {
    NSMutableURLRequest *r=[self request:[NSURL URLWithString:[base.absoluteString stringByAppendingString:@"/v1/capabilities"]] key:key];r.timeoutInterval=15;
    [self reach:r done:^(NSInteger status,NSData *body){TIOHermesProblem problem=ProblemOf(status);done(problem||TIOHermesCapable(body)?problem:TIOHermesNotHermes);}];
}
// Beside the machine's one open request: the wearer's answer does not wait for a state request, nor end it.
- (void)allow:(BOOL)allow task:(TIOHermesTask *)t done:(void (^)(NSString *))done {
    TIOHermesNews *wants=t.wants;NSURL *base=_address();NSString *key=[base isEqual:t->_base]?_key(base):nil;
    if(!wants){done(@"hermes.ok.late");return;}
    if(!TIOHermesKeyValid(key)){done(TIOHermesProblemKey(TIOHermesNoConnection));return;}
    NSMutableURLRequest *r=[self request:TIOHermesRunURL(base,t->_runID,@"approval") key:key];r.HTTPMethod=@"POST";r.timeoutInterval=15;
    r.HTTPBody=TIOHermesApprovalBody(allow,wants.requestID);[r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [self reach:r done:^(NSInteger status,NSData *body){
        BOOL late=status==409||status==404;
        if(!late&&ProblemOf(status)){done(TIOHermesProblemKey(ProblemOf(status)));return;}
        t->_settled=wants.requestID;if(t->_wants==wants)t->_wants=nil;
        if(!late)[self take:t event:TIOHermesEventOKAnswered code:0 wait:0];
        [self changed];done(late?@"hermes.ok.late":nil);
    }];
}

- (void)take:(TIOHermesTask *)t event:(TIOHermesEvent)event code:(int)code wait:(double)wait {
    NSUInteger away=0;for(TIOHermesTask *other in _live)if(other!=t&&other.phase==TIOHermesAway)away++;
    t->_run.rules.mayLeave=away<AwayMost;TIOHermesPhase before=t.phase;
    TIOHermesStep step=TIOHermesTake(&t->_run,event,_clock(),code,wait);unsigned todo=step.actions;
    if(todo&TIOHermesCloseRequest)[self close:t];
    if(t.phase==TIOHermesEnded)[_live removeObjectIdenticalTo:t];
    if(todo&(TIOHermesKeep|TIOHermesForget))[self save];
    if(todo&TIOHermesSendStart)[self send:t kind:TIOHermesRequestStart];
    if(todo&TIOHermesOpenStream)[self send:t kind:TIOHermesRequestStream];
    if(todo&TIOHermesAskState)[self send:t kind:TIOHermesRequestState];
    if(todo&TIOHermesPostStop)[self send:t kind:TIOHermesRequestStop];
    [self schedule:t];
    unsigned show=todo&(TIOHermesShowWorking|TIOHermesEndsTurn),notify=todo&(TIOHermesNotifyDone|TIOHermesNotifyProblem|TIOHermesNotifyNeedsOK);
    if(t.phase==TIOHermesEnded&&(show&(TIOHermesShowAnswerEnd|TIOHermesShowProblem)||notify)){
        // An answer without a word is a failure, as on the glasses.
        t->_problem=step.problem?:t.answer.full.length?TIOHermesNoProblem:TIOHermesRunFailed;
        if(t.answer.full.length||notify)[_answers insertObject:t atIndex:0];
        if(_answers.count>AnswersMost)[_answers removeLastObject];
    }
    TIOHermesUpdate update=t->_update;
    if(todo&TIOHermesEndsTurn||t.phase==TIOHermesEnded)t->_update=nil;
    if(update&&(show||(event==TIOHermesEventText&&t.phase==TIOHermesStreaming)))update(t,show,step.problem);
    if(notify&&_notify)_notify(t,notify,step.problem);
    if(t.phase!=before)[self changed];
}
- (void)schedule:(TIOHermesTask *)t {
    double at=TIOHermesNextTick(&t->_run);
    if(!at||(t->_tickAt&&t->_tickAt<=at))return;   // a timer that comes first asks for the next one itself
    t->_tickAt=at;__weak typeof(self) weak=self;
    _after(MAX(0,at-_clock()),^{if(t->_tickAt!=at)return;t->_tickAt=0;[weak take:t event:TIOHermesEventTick code:0 wait:0];});
}

- (void)close:(TIOHermesTask *)t {t->_token++;[t->_request cancel];t->_request=nil;t->_received=nil;}
- (NSURLSessionConfiguration *)configuration {return NSURLSessionConfiguration.ephemeralSessionConfiguration;}
- (NSURLSession *)session {
    if(!_session){
        NSURLSessionConfiguration *c=[self configuration];
        c.HTTPCookieStorage=nil;c.HTTPShouldSetCookies=NO;c.URLCache=nil;c.URLCredentialStorage=nil;c.timeoutIntervalForRequest=60;   // the machine closes a silent request sooner
        _session=[NSURLSession sessionWithConfiguration:c delegate:self delegateQueue:NSOperationQueue.mainQueue];
    }
    return _session;
}
- (NSMutableURLRequest *)request:(NSURL *)url key:(NSString *)key {
    NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:url];
    [r setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];return r;
}
- (void)send:(TIOHermesTask *)t kind:(TIOHermesRequest)kind {
    [self close:t];t->_kind=kind;
    NSURL *base=_address();NSString *key=[base isEqual:t->_base]?_key(base):nil;
    if(!TIOHermesKeyValid(key)){
        // Another address, or no key to be had now: the same as no way to Hermes.
        NSUInteger token=t->_token;
        dispatch_async(dispatch_get_main_queue(),^{if(t->_token==token)[self take:t event:TIOHermesEventNoLink code:0 wait:0];});
        return;
    }
    NSString *part=kind==TIOHermesRequestStream?@"events":kind==TIOHermesRequestStop?@"stop":nil;
    NSURL *url=kind==TIOHermesRequestStart?[NSURL URLWithString:[base.absoluteString stringByAppendingString:@"/v1/runs"]]:TIOHermesRunURL(base,t->_runID,part);
    NSMutableURLRequest *r=[self request:url key:key];
    if(kind==TIOHermesRequestStart){
        r.HTTPMethod=@"POST";r.HTTPBody=t->_body;[r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [r setValue:t->_requestKey forHTTPHeaderField:@"Idempotency-Key"];
        [r setValue:t->_conversation forHTTPHeaderField:@"X-Hermes-Session-Key"];
    }else if(kind==TIOHermesRequestStop)r.HTTPMethod=@"POST";
    else if(kind==TIOHermesRequestStream){
        [r setValue:@"text/event-stream" forHTTPHeaderField:@"Accept"];
        if(!t->_stream)t->_stream=[[TIOHermesStream alloc]initWithRunID:t->_runID];
        [t->_stream newConnection];
        if(t->_stream.lastSeq>=0)[r setValue:[NSString stringWithFormat:@"%ld",(long)t->_stream.lastSeq] forHTTPHeaderField:@"Last-Event-ID"];
    }
    t->_received=[NSMutableData new];t->_request=[self.session dataTaskWithRequest:r];[t->_request resume];
}
- (TIOHermesTask *)taskOf:(NSURLSessionTask *)request {for(TIOHermesTask *t in _live)if(t->_request==request)return t;return nil;}

// The key never goes to another address.
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)r newRequest:(NSURLRequest *)q completionHandler:(void (^)(NSURLRequest *))done {
    done(nil);TIOHermesTask *t=[self taskOf:task];if(t)[self over:t response:r error:nil neverLeft:NO];
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    TIOHermesTask *t=[self taskOf:task];if(!t)return;
    if(t->_kind!=TIOHermesRequestStream||![task.response isKindOfClass:NSHTTPURLResponse.class]||((NSHTTPURLResponse *)task.response).statusCode!=200){
        if(t->_received.length+data.length<=BodyMost){[t->_received appendData:data];return;}
        [self close:t];[self take:t event:TIOHermesEventBroken code:0 wait:0];return;
    }
    NSUInteger token=t->_token;
    for(TIOHermesNews *news in [t->_stream append:data]){
        [self take:t news:news];
        if(t->_token!=token)return;   // that ended the request
    }
    if(t->_stream.failed){[self close:t];[self take:t event:TIOHermesEventBroken code:0 wait:0];}
}
- (void)take:(TIOHermesTask *)t news:(TIOHermesNews *)news {
    [t.answer take:news];
    TIOHermesNews *before=t->_wants;
    if(news.event==TIOHermesEventNeedsOK){
        if(![news.requestID isEqual:t->_settled]&&!(before&&[news.requestID isEqual:before.requestID]))t->_wants=news;
    }else if(news.event!=TIOHermesEventActivity)t->_wants=nil;
    [self take:t event:news.event code:news.question wait:0];
    if(t->_wants!=before)[self changed];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    TIOHermesTask *t=[self taskOf:task];if(!t)return;
    [self over:t response:[task.response isKindOfClass:NSHTTPURLResponse.class]?(NSHTTPURLResponse *)task.response:nil error:error neverLeft:error&&NeverLeft(task,error)];
}
// The open request is over: what it means for the run.
- (void)over:(TIOHermesTask *)t response:(NSHTTPURLResponse *)response error:(NSError *)error neverLeft:(BOOL)neverLeft {
    NSData *body=t->_received;NSInteger status=response.statusCode;TIOHermesRequest kind=t->_kind;[self close:t];
    BOOL good=status>=200&&status<300;
    if(!status||(good&&error)){[self take:t event:neverLeft?TIOHermesEventNoLink:TIOHermesEventBroken code:0 wait:0];return;}
    if(kind==TIOHermesRequestStart&&status<400){
        t->_runID=good?TIOHermesAcceptedRunID(body):nil;
        // A page or a redirect in place of a run id: something else answers at this address.
        [self take:t event:t->_runID?TIOHermesEventAccepted:TIOHermesEventRefused code:t->_runID?0:404 wait:0];return;
    }
    if(!good){[self take:t event:TIOHermesEventRefused code:(int)status wait:MAX(0,[response valueForHTTPHeaderField:@"Retry-After"].doubleValue)];return;}
    if(kind==TIOHermesRequestStop){[self take:t event:TIOHermesEventStopTaken code:0 wait:0];return;}
    TIOHermesNews *news=kind==TIOHermesRequestState?TIOHermesState(body,t->_runID):nil;
    if(news)[self take:t news:news];else [self take:t event:TIOHermesEventBroken code:0 wait:0];   // a stream that ended early, or no state
}
#if TIO_UI_PREVIEW
- (void)previewTask:(NSString *)question wants:(TIOHermesNews *)wants answer:(NSString *)answer problem:(TIOHermesProblem)problem {
    TIOHermesTask *t=[TIOHermesTask new];t->_question=question;t->_asked=NSDate.date;t->_wants=wants;t->_problem=problem;
    TIOHermesNews *end=[TIOHermesNews new];end.event=TIOHermesEventDone;end.text=answer;[t.answer take:end];
    BOOL over=answer||problem;t->_run.phase=over?TIOHermesEnded:TIOHermesAway;[over?_answers:_live addObject:t];
}
#endif
@end

NSString *TIOHermesExcerpt(NSString *text,NSUInteger limit) {
    NSMutableArray *words=[NSMutableArray new];
    for(NSString *word in [text?:@"" componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet])if(word.length)[words addObject:word];
    NSString *line=[words componentsJoinedByString:@" "];__block NSUInteger count=0,end=0;
    [line enumerateSubstringsInRange:NSMakeRange(0,line.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *c,NSRange range,NSRange whole,BOOL *stop){if(count==limit){*stop=YES;return;}count++;end=NSMaxRange(range);}];
    return end==line.length?line:[[line substringToIndex:end] stringByAppendingString:@"…"];
}
NSDictionary<NSString *,NSString *> *TIOHermesNotice(TIOHermesTask *task,unsigned notify,TIOHermesProblem problem) {
    if(notify&TIOHermesNotifyNeedsOK)return @{@"title":TIOText(@"hermes.notify.ok"),@"body":TIOText(@"hermes.notify.ok.body")};
    NSString *start=TIOHermesExcerpt(task.answer.full,NoticeMost);BOOL done=!problem&&start.length;
    return @{@"title":TIOText(done?@"hermes.notify.title":@"hermes.notify.problem"),@"body":start.length?start:TIOText(TIOHermesProblemKey(problem))};
}
