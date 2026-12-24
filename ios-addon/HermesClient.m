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
static const NSUInteger AnswersMost=25,NoticeMost=100,WaitingMost=10;
static const NSUInteger BodyMost=4*1024*1024,ShownMost=600,AwayMost=3;
typedef NS_ENUM(NSInteger,TIOHermesRequest) {TIOHermesRequestStart,TIOHermesRequestStream,TIOHermesRequestState,TIOHermesRequestStop};

@interface TIOHermesTask () {
    @public
    TIOHermesRun _run;
    NSURL *_base;                    // a run stays with the Hermes it was started on
    NSString *_runID,*_conversation,*_requestKey;
    NSData *_body;                   // the start, the same bytes on every try after one that may have arrived; in memory, and in the file while it is kept
    NSDate *_asked,*_taken;          // _taken: when Hermes took a kept question; nil for any other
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
- (TIOHermesProblem)why {return _run.phase==TIOHermesWaiting?_run.last:TIOHermesNoProblem;}
- (TIOHermesNews *)wants {return _run.phase==TIOHermesAway?_wants:nil;}
- (void)allow:(BOOL)allow done:(void (^)(NSString *))done {[_client allow:allow task:self done:done];}
- (void)stop {_update=nil;[_client take:self event:TIOHermesEventStop code:0 wait:0];}
@end

// The address or its certificate has to be set right first; another try changes nothing.
static BOOL BadCertificate(NSError *error) {
    if(![error.domain isEqual:NSURLErrorDomain])return NO;
    switch(error.code){
        case NSURLErrorAppTransportSecurityRequiresSecureConnection:case NSURLErrorServerCertificateHasBadDate:case NSURLErrorServerCertificateUntrusted:
        case NSURLErrorServerCertificateHasUnknownRoot:case NSURLErrorServerCertificateNotYetValid:
            return YES;
    }
    return NO;
}
// Whether a request failed before anything of it was sent. Any other failure may have come after Hermes had it.
static BOOL NeverLeft(NSURLSessionTask *task,NSError *error) {
    if(task.countOfBytesSent>0||![error.domain isEqual:NSURLErrorDomain])return NO;
    switch(error.code){
        case NSURLErrorNotConnectedToInternet:case NSURLErrorDataNotAllowed:case NSURLErrorInternationalRoamingOff:case NSURLErrorCallIsActive:
        case NSURLErrorCannotFindHost:case NSURLErrorDNSLookupFailed:case NSURLErrorCannotConnectToHost:case NSURLErrorSecureConnectionFailed:
            return YES;
    }
    return BadCertificate(error);
}

@implementation TIOHermesClient {
    NSUserDefaults *_store;
    NSURL *(^_address)(void);
    NSString *(^_key)(NSURL *);
    NSMutableArray<TIOHermesTask *> *_live,*_answers;
    NSURLSession *_session;
    NSData *_written;                // what the file holds
    BOOL _read;                      // the file was read, or there was none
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
    for(TIOHermesTask *t in _live)if(t.phase==TIOHermesAway||t.phase==TIOHermesDropping||t.phase==TIOHermesWaiting)[taken addObject:t->_conversation];
    NSString *free=name;
    for(NSUInteger i=2;[taken containsObject:free];i++)free=[name stringByAppendingFormat:@"-%lu",(unsigned long)i];
    return free;
}
- (TIOHermesTask *)ask:(NSString *)question update:(TIOHermesUpdate)update {
    NSURL *base=_address();NSDate *asked=NSDate.date;NSData *body=TIOHermesStartBody(question,asked,nil);
    if(!base||!body||!TIOHermesKeyValid(_key(base)))return nil;
    TIOHermesTask *t=[TIOHermesTask new];
    t->_run=TIOHermesMake(_rules);t->_client=self;t->_base=base;t->_body=body;t->_update=[update copy];t->_asked=asked;t->_question=[question copy];
    t->_conversation=[self freeConversation];t->_requestKey=NSUUID.UUID.UUIDString.lowercaseString;
    [_live addObject:t];
    [self take:t event:TIOHermesEventStart code:0 wait:0];
    return t;
}
- (void)restore {[self restoreRuns];[self readWaiting];}
- (void)restoreRuns {
    NSArray *rows=[_store arrayForKey:RunsKey];if(!rows.count)return;
    NSURL *base=_address();
    if(base)for(NSDictionary *row in rows){
        if(![row isKindOfClass:NSDictionary.class]||!TIOHermesRunIDValid(row[@"run"])||![row[@"asked"] isKindOfClass:NSDate.class]||![row[@"conversation"] isKindOfClass:NSString.class])continue;
        TIOHermesTask *t=[TIOHermesTask new];
        t->_asked=row[@"asked"];t->_client=self;t->_base=base;t->_runID=row[@"run"];t->_conversation=row[@"conversation"];
        if([row[@"taken"] isKindOfClass:NSDate.class])t->_taken=row[@"taken"];
        t->_run=TIOHermesRestore(_rules,_clock(),-(t->_taken?:t->_asked).timeIntervalSinceNow,[row[@"stop"] isEqual:@YES]);
        [_live addObject:t];[self schedule:t];
    }
    [self save];
}
// The questions that wait, each with the bytes, key, conversation and address of its start, so that after one that may have
// arrived every later one is the same request to Hermes. Only in this file: the settings are part of every backup. Readable
// after the first unlock, as the key is, because the phone is mostly in a pocket. When it can't be written, no file is better
// than an old one, which would bring a deleted question back.
- (BOOL)saveWaiting {
    if(!_waitingFile||!_read)return NO;
    NSMutableArray *rows=[NSMutableArray new];
    for(TIOHermesTask *t in _live)if(t.phase==TIOHermesWaiting)
        [rows addObject:@{@"body":[[NSString alloc]initWithData:t->_body encoding:NSUTF8StringEncoding],@"key":t->_requestKey,@"conversation":t->_conversation,
            @"to":t->_base.absoluteString,@"asked":@(t->_asked.timeIntervalSince1970),@"sent":@(t->_run.unsure||t->_run.open)}];
    NSData *data=rows.count?[NSJSONSerialization dataWithJSONObject:rows options:NSJSONWritingSortedKeys error:nil]:nil;
    if(data==_written||[data isEqual:_written])return YES;
    if(!data)return [self dropFile];
    NSFileManager *files=NSFileManager.defaultManager;
    if([files createDirectoryAtURL:_waitingFile.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil]
        &&[data writeToURL:_waitingFile options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]){
        // The atomic write makes a new file each time, without the flag.
        [files setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:_waitingFile.path error:nil];
        [_waitingFile setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
        _written=data;return YES;
    }
    [self dropFile];return NO;
}
// NO: the file is still there. The next save tries again.
- (BOOL)dropFile {
    NSFileManager *files=NSFileManager.defaultManager;
    BOOL gone=!_waitingFile||[files removeItemAtURL:_waitingFile error:nil]||![files fileExistsAtPath:_waitingFile.path];
    _read=YES;_written=gone?nil:NSData.data;return gone;
}
// Until the phone was unlocked once after a restart the file can't be read. It then stays as it is, nothing is added to it, and
// the next call tries again.
- (void)readWaiting {
    if(!_waitingFile||_read)return;
    if(![NSFileManager.defaultManager fileExistsAtPath:_waitingFile.path]){_read=YES;return;}
    NSURL *base=_address();NSData *data=base?[NSData dataWithContentsOfURL:_waitingFile]:nil;if(!data)return;
    _read=YES;_written=data;
    NSArray *rows=data.length<=1024*1024?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
    if([rows isKindOfClass:NSArray.class])for(NSDictionary *row in rows){
        if(![row isKindOfClass:NSDictionary.class]||![row[@"to"] isEqual:base.absoluteString]||![row[@"asked"] isKindOfClass:NSNumber.class]||!isfinite([row[@"asked"] doubleValue]))continue;
        BOOL texts=YES;for(NSString *name in @[@"body",@"key",@"conversation"])texts=texts&&[row[name] isKindOfClass:NSString.class]&&[row[name] length];
        NSData *body=texts?[row[@"body"] dataUsingEncoding:NSUTF8StringEncoding]:nil;NSString *question=TIOHermesBodyQuestion(body);
        if(!question||![[NSUUID alloc]initWithUUIDString:row[@"key"]])continue;
        TIOHermesTask *t=[TIOHermesTask new];
        t->_client=self;t->_base=base;t->_body=body;t->_question=question;t->_requestKey=row[@"key"];t->_conversation=row[@"conversation"];
        t->_asked=[NSDate dateWithTimeIntervalSince1970:[row[@"asked"] doubleValue]];
        double age=-t->_asked.timeIntervalSinceNow;
        // Asked in the future: the phone's clock was set back, so nobody knows whether Hermes still has the key.
        t->_run=TIOHermesRestoreWaiting(_rules,_clock(),age<-300?_rules.forgetAfter:age,[row[@"sent"] isEqual:@YES]);
        [_live addObject:t];[self schedule:t];
    }
    [self saveWaiting];[self changed];
}
- (NSArray<TIOHermesTask *> *)waiting {return [_live filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(TIOHermesTask *t,NSDictionary *b){return t.phase==TIOHermesWaiting;}]];}
- (void)tryWaiting {[self readWaiting];for(TIOHermesTask *t in self.waiting)[self take:t event:TIOHermesEventLink code:0 wait:0];}
- (void)forgetWaiting {[self readWaiting];for(TIOHermesTask *t in self.waiting)[t stop];if(!_read)[self dropFile];}
- (void)keyChanged {
    [self readWaiting];
    for(TIOHermesTask *t in self.waiting)if(t->_run.unsure||t->_run.open){t->_run.rules.forgetAfter=0;[self take:t event:TIOHermesEventTick code:0 wait:0];}
}
// The same words, however recognised: without regard to case and to the marks of a sentence around them. Any other sign is part
// of the question, such as the last one of "C#" or "15%".
static BOOL SameQuestion(NSString *a,NSString *b) {
    NSMutableCharacterSet *around=[NSCharacterSet.whitespaceAndNewlineCharacterSet mutableCopy];[around addCharactersInString:@".,?!;:…。，、？！；：¿¡“”‘’«»「」『』"];
    return [[a stringByTrimmingCharactersInSet:around] caseInsensitiveCompare:[b stringByTrimmingCharactersInSet:around]]==NSOrderedSame;
}
// Another question with the same words in that phase, which is Waiting or Starting: a run found after a restart has no words.
- (TIOHermesTask *)like:(TIOHermesTask *)t in:(TIOHermesPhase)phase {for(TIOHermesTask *other in _live)if(other!=t&&other.phase==phase&&SameQuestion(other->_question,t->_question))return other;return nil;}

// The runs Hermes may still be working on, without question and answer, and the questions that wait. NO: those could not be stored.
- (BOOL)save {
    NSMutableArray *rows=[NSMutableArray new];
    for(TIOHermesTask *t in _live)if(t->_runID&&(t.phase==TIOHermesStreaming||t.phase==TIOHermesAway||t.phase==TIOHermesStopping)){
        NSMutableDictionary *row=[@{@"run":t->_runID,@"asked":t->_asked,@"conversation":t->_conversation,@"stop":@(t.phase==TIOHermesStopping)} mutableCopy];
        row[@"taken"]=t->_taken;[rows addObject:row];
    }
    if(rows.count)[_store setObject:rows forKey:RunsKey];else [_store removeObjectForKey:RunsKey];
    return [self saveWaiting];
}

- (void)newConversation {[_store removeObjectForKey:ConversationKey];}
- (void)forgetAllWithKey:(NSString *)key {
    for(TIOHermesTask *t in _live){
        [self close:t];t->_update=nil;t->_run.phase=TIOHermesEnded;
        if(!t->_runID||!TIOHermesKeyValid(key))continue;
        NSMutableURLRequest *r=[self request:TIOHermesRunURL(t->_base,t->_runID,@"stop") key:key];r.HTTPMethod=@"POST";
        [[self.session dataTaskWithRequest:r] resume];
    }
    [_live removeAllObjects];[self dropFile];[self save];[self newConversation];[self clearAnswers];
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

// A later question with the same words takes the place of a kept one. A kept one that may have arrived is found by its start and its
// run stopped; any other just goes. The caller saves.
- (void)replace:(TIOHermesTask *)kept {
    if(!kept->_run.unsure&&!kept->_run.open){[kept stop];return;}
    kept->_run.phase=TIOHermesDropping;kept->_run.startedAt=kept->_run.nextAt=_clock();kept->_run.tries=0;[self schedule:kept];
}
// A kept question that Hermes took only after the same words were asked again: that later one has its run now, so the earlier one is
// stopped. Not before, because the later one could still be refused.
- (void)stopTakenSince:(TIOHermesTask *)t {
    for(TIOHermesTask *other in [_live copy])
        if(other!=t&&other.phase==TIOHermesAway&&other->_question&&[other->_taken compare:t->_asked]==NSOrderedDescending&&SameQuestion(other->_question,t->_question))[other stop];
}
- (void)take:(TIOHermesTask *)t event:(TIOHermesEvent)event code:(int)code wait:(double)wait {
    NSUInteger away=0;for(TIOHermesTask *other in _live)if(other!=t&&(other.phase==TIOHermesAway||(other.phase==TIOHermesWaiting&&other->_run.open)))away++;
    TIOHermesPhase before=t.phase;TIOHermesProblem why=t.why;
    // Kept questions leave one place free for a long answer to a new one. One whose words are being asked again holds still
    // meanwhile, so Hermes doesn't get both.
    t->_run.rules.mayLeave=before==TIOHermesWaiting?away<AwayMost-1&&![self like:t in:TIOHermesStarting]:away<AwayMost;
    TIOHermesTask *like=before==TIOHermesStarting?[self like:t in:TIOHermesWaiting]:nil;   // the same words, kept already
    t->_run.rules.keeps=_waitingFile&&_read;t->_run.rules.full=!like&&self.waiting.count>=WaitingMost;
    TIOHermesStep step=TIOHermesTake(&t->_run,event,_clock(),code,wait);unsigned todo=step.actions;
    if(event==TIOHermesEventAccepted){
        if(before==TIOHermesWaiting)t->_taken=NSDate.date;
        else if(like)[self replace:like];   // asked again and taken now
        if(before==TIOHermesWaiting||before==TIOHermesStarting)[self stopTakenSince:t];
    }
    if(todo&TIOHermesShowKept&&like){
        // Kept once. The later one stays, unless only the earlier one may have arrived: Hermes would then work on both.
        // When both may have arrived, the earlier one is found and stopped.
        if((like->_run.unsure||like->_run.open)&&!(t->_run.unsure||t->_run.open))t->_run.phase=TIOHermesEnded;else [self replace:like];
    }
    // No start of this question can have arrived yet, so this one may say when it is sent.
    if(todo&TIOHermesSendStart&&t.phase==TIOHermesWaiting&&!t->_run.unsure)t->_body=TIOHermesStartBody(t->_question,t->_asked,NSDate.date);
    if(todo&TIOHermesCloseRequest)[self close:t];
    if(t.phase==TIOHermesEnded)[_live removeObjectIdenticalTo:t];
    BOOL stored=!(todo&(TIOHermesKeep|TIOHermesForget))||[self save];
    if(todo&TIOHermesShowKept&&!stored&&t.phase==TIOHermesWaiting){   // not stored, so not promised; one that may have arrived is found and stopped
        if(t->_run.unsure||t->_run.open)t->_run.phase=TIOHermesDropping;else {t->_run.phase=TIOHermesEnded;[_live removeObjectIdenticalTo:t];}
        [self save];   // the others, without this one
        step=(TIOHermesStep){TIOHermesShowProblem,TIOHermesNoConnection};todo=step.actions;
    }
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
    if(t.phase!=before||t.why!=why)[self changed];
    if(event==TIOHermesEventAccepted&&(before==TIOHermesStarting||before==TIOHermesWaiting))[self tryWaiting];   // Hermes is in reach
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
    if(!status||(good&&error)){[self take:t event:neverLeft?TIOHermesEventNoLink:TIOHermesEventBroken code:neverLeft&&BadCertificate(error) wait:0];return;}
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
- (void)previewWaiting:(NSString *)question {
    TIOHermesTask *t=[TIOHermesTask new];t->_question=question;t->_asked=NSDate.date;t->_body=TIOHermesStartBody(question,t->_asked,nil);
    t->_base=_address();t->_requestKey=NSUUID.UUID.UUIDString;t->_conversation=@"preview";
    t->_run=TIOHermesRestoreWaiting(_rules,_clock(),0,false);t->_run.open=true;t->_run.lastByte=1e15;[_live addObject:t];   // a start that never ends
}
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
    NSString *start=TIOHermesExcerpt(task.answer.result,NoticeMost);BOOL done=!problem&&start.length;
    NSString *title=TIOText(done?@"hermes.notify.title":@"hermes.notify.problem");
    if(done&&-task.asked.timeIntervalSinceNow>=600){
        NSString *format=TIOText(@"hermes.notify.late");
        title=[NSString stringWithFormat:format,[NSDateFormatter localizedStringFromDate:task.asked dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle]];
    }
    return @{@"title":title,@"body":start.length?start:TIOText(TIOHermesProblemKey(problem))};
}
