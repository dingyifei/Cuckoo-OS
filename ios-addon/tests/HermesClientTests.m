// Hermes' client (HermesClient.m) against a stand-in for its Runs API inside this process. The clock and the timers are
// made up, the settings belong to this test and are removed at the end. Nothing leaves the process and no key is stored.
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdio.h>
#import "HermesClient.h"
#import "TIOLanguage.h"

static NSString *const Run=@"run_0123456789abcdef0123456789abcdef";
static NSString *const Address=@"https://hermes.example/p/glasses";
static NSString *Key;
static NSData *D(NSString *text) {return [text dataUsingEncoding:NSUTF8StringEncoding];}
static NSData *J(NSDictionary *j) {return [NSJSONSerialization dataWithJSONObject:j options:0 error:nil];}
static NSString *Event(NSInteger seq,NSString *name,NSDictionary *more) {
    NSMutableDictionary *j=[@{@"event":name,@"run_id":Run,@"seq":@(seq)} mutableCopy];[j addEntriesFromDictionary:more];
    return [NSString stringWithFormat:@"id: %ld\ndata: %@\n\n",(long)seq,[[NSString alloc]initWithData:J(j) encoding:NSUTF8StringEncoding]];
}
static NSString *Delta(NSInteger seq,NSString *text) {return Event(seq,@"message.delta",@{@"delta":text});}

// ---- The server: each request waits here until the test answers it.
@interface Server:NSURLProtocol {@public NSData *body;}
@end
static NSMutableArray<Server *> *Asked;   // in order, all of them
static NSUInteger Closed;
static NSMutableArray<NSURLSessionConfiguration *> *Sessions;
@implementation Server
+ (BOOL)canInitWithRequest:(NSURLRequest *)r {return YES;}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)r {return r;}
- (void)startLoading {
    // A session hands the body over as a stream.
    NSInputStream *in=self.request.HTTPBodyStream;NSMutableData *all=[NSMutableData dataWithData:self.request.HTTPBody?:NSData.data];
    if(in){[in open];uint8_t b[4096];NSInteger n;while((n=[in read:b maxLength:sizeof b])>0)[all appendBytes:b length:(NSUInteger)n];[in close];}
    body=all;dispatch_async(dispatch_get_main_queue(),^{[Asked addObject:self];});
}
- (void)stopLoading {dispatch_async(dispatch_get_main_queue(),^{Closed++;});}
- (void)head:(NSInteger)status fields:(NSDictionary *)fields {
    [self.client URLProtocol:self didReceiveResponse:[[NSHTTPURLResponse alloc]initWithURL:self.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:fields] cacheStoragePolicy:NSURLCacheStorageNotAllowed];
}
- (void)say:(NSString *)text {[self.client URLProtocol:self didLoadData:D(text)];}
- (void)end {[self.client URLProtocolDidFinishLoading:self];}
- (void)answer:(NSInteger)status json:(NSDictionary *)j {[self head:status fields:@{@"Content-Type":@"application/json"}];[self.client URLProtocol:self didLoadData:J(j)];[self end];}
- (void)fail:(NSInteger)code {[self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:code userInfo:nil]];}
@end
@interface TestClient:TIOHermesClient @end
@implementation TestClient
- (NSURLSessionConfiguration *)configuration {NSURLSessionConfiguration *c=NSURLSessionConfiguration.ephemeralSessionConfiguration;c.protocolClasses=@[Server.class];[Sessions addObject:c];return c;}
@end

// ---- The made-up time.
static double Now;
static NSMutableArray<NSArray *> *Timers;
#define Wait(...) WaitAt(__LINE__,__VA_ARGS__)
#define Next(count) NextAt(__LINE__,count)
static void WaitAt(int line,BOOL (^done)(void)) {
    NSDate *start=NSDate.date;
    while(!done()){if(-start.timeIntervalSinceNow>20){fprintf(stderr,"nothing came, line %d\n",line);abort();}[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];}
}
static void Settle(void) {for(int i=0;i<12;i++)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];}
static void Pass(double seconds) {   // every timer that is due, each at its own time
    double end=Now+seconds;
    for(;;){
        NSArray *next=nil;for(NSArray *t in Timers)if([t[0] doubleValue]<=end&&(!next||[t[0] doubleValue]<[next[0] doubleValue]))next=t;
        if(!next)break;
        [Timers removeObjectIdenticalTo:next];Now=MAX(Now,[next[0] doubleValue]);((dispatch_block_t)next[1])();Settle();
    }
    Now=end;
}

static NSString *Suite;
static NSUserDefaults *Store;
static NSString *Base;       // what the settings hold now
static NSMutableArray<NSString *> *Seen;   // what the turn got
static NSMutableArray<NSString *> *Notes;
static TestClient *Client(void) {
    TestClient *c=[[TestClient alloc]initWithStore:Store address:^{return Base?TIOHermesBase(Base):nil;} key:^(NSURL *base){assert([base.absoluteString isEqual:Base]);return Key;}];
    c.clock=^{return Now;};c.after=^(double s,dispatch_block_t work){assert(s>=0);[Timers addObject:@[@(Now+s),[work copy]]];};
    c.notify=^(TIOHermesTask *t,unsigned what,TIOHermesProblem problem){[Notes addObject:[NSString stringWithFormat:@"%x/%d %@",what,problem,t.answer.full]];};
    return c;
}
static TestClient *Fresh(void) {
    Settle();   // what the case before sent last
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:Suite];Store=[[NSUserDefaults alloc]initWithSuiteName:Suite];
    for(NSString *k in @[@"hermesRuns",@"hermesConversation"])[Store removeObjectForKey:k];
    Asked=[NSMutableArray new];Timers=[NSMutableArray new];Seen=[NSMutableArray new];Notes=[NSMutableArray new];Sessions=[NSMutableArray new];Closed=0;Now=1000;Base=Address;
    return Client();
}
static TIOHermesTask *Ask(TIOHermesClient *c,NSString *question) {
    NSUInteger before=Asked.count,seen=Seen.count;
    TIOHermesTask *t=[c ask:question update:^(TIOHermesTask *task,unsigned show,TIOHermesProblem problem){[Seen addObject:[NSString stringWithFormat:@"%x/%d %@",show,problem,task.answer.shown]];}];
    assert(t&&Seen.count==seen);Wait(^BOOL{return Asked.count==before+1;});return t;
}
static NSString *Saw(unsigned show,int problem,NSString *text) {return [NSString stringWithFormat:@"%x/%d %@",show,problem,text];}
static Server *Last(void) {return Asked.lastObject;}
static Server *NextAt(int line,NSUInteger count) {WaitAt(line,^BOOL{return Asked.count==count;});return Asked.lastObject;}
static NSString *Header(Server *s,NSString *name) {return [s.request valueForHTTPHeaderField:name];}
static void Is(Server *s,NSString *method,NSString *part) {
    NSString *want=[Address stringByAppendingString:part];
    if(![s.request.URL.absoluteString isEqual:want])fprintf(stderr,"asked %s, want %s\n",s.request.URL.absoluteString.UTF8String,want.UTF8String);
    assert([s.request.URL.absoluteString isEqual:want]&&[s.request.HTTPMethod isEqual:method]&&[Header(s,@"Authorization") isEqual:[@"Bearer " stringByAppendingString:Key]]);
}
static NSString *const Events=@"/v1/runs/run_0123456789abcdef0123456789abcdef/events",*const State=@"/v1/runs/run_0123456789abcdef0123456789abcdef",*const Stop=@"/v1/runs/run_0123456789abcdef0123456789abcdef/stop";
// The start accepted and its stream open.
static Server *Accept(void) {
    NSUInteger n=Asked.count;Is(Last(),@"POST",@"/v1/runs");[Last() answer:202 json:@{@"run_id":Run,@"status":@"started"}];
    Server *stream=Next(n+1);Is(stream,@"GET",Events);[stream head:200 fields:@{@"Content-Type":@"text/event-stream"}];return stream;
}
static NSArray *Stored(void) {return [Store arrayForKey:@"hermesRuns"];}

static void Answer(void) {
    TestClient *c=Fresh();TIOHermesTask *t=Ask(c,@" What's on today? ");
    Server *start=Last();
    NSDictionary *body=[NSJSONSerialization JSONObjectWithData:start->body options:0 error:nil];
    assert([body[@"input"] isEqual:@"What's on today?"]&&body.count==2);
    assert([Header(start,@"Content-Type") isEqual:@"application/json"]&&Header(start,@"Idempotency-Key").length==36);
    NSString *name=Header(start,@"X-Hermes-Session-Key");assert([name hasPrefix:@"glasses-"]&&name.length==44&&[[Store stringForKey:@"hermesConversation"] isEqual:name]);
    assert(!Stored());
    Server *stream=Accept();
    assert(!Header(stream,@"Last-Event-ID")&&[Header(stream,@"Accept") isEqual:@"text/event-stream"]);
    // Stored without the question: the id, when, the conversation and whether it is to be stopped.
    assert(Stored().count==1&&[Stored()[0][@"run"] isEqual:Run]&&[Stored()[0] count]==4&&![Stored().description containsString:@"today"]);
    [stream say:Delta(0,@"Lunch ")];[stream say:Delta(1,@"at one.")];
    [stream say:Event(2,@"run.completed",@{@"output":@"Lunch at one."})];
    Wait(^BOOL{return t.phase==TIOHermesEnded;});
    NSArray *want=@[Saw(0,0,@"Lunch "),Saw(0,0,@"Lunch at one."),Saw(TIOHermesShowAnswerEnd,0,@"Lunch at one.")];
    if(![Seen isEqual:want])fprintf(stderr,"%s\n",Seen.description.UTF8String);
    assert([Seen isEqual:want]&&!Stored()&&!c.tasks.count&&!Notes.count);
    Pass(600);assert(Asked.count==2&&Seen.count==3);
    // The next question has the same conversation and another key; one session does it all, without cookies, cache or logins.
    Ask(c,@"And tomorrow?");assert([Header(Last(),@"X-Hermes-Session-Key") isEqual:name]&&![Header(Last(),@"Idempotency-Key") isEqual:Header(start,@"Idempotency-Key")]);
    assert(Sessions.count==1&&!Sessions[0].HTTPCookieStorage&&!Sessions[0].HTTPShouldSetCookies&&!Sessions[0].URLCache&&!Sessions[0].URLCredentialStorage);
}

// The same bytes with the same key on every try, and how a failure before sending differs from one after it.
static void Starting(void) {
    TestClient *c=Fresh();TIOHermesTask *t=Ask(c,@"Hello");
    [Last() fail:NSURLErrorTimedOut];Settle();Pass(1);
    Server *again=Next(2);assert([again->body isEqual:Asked[0]->body]&&[Header(again,@"Idempotency-Key") isEqual:Header(Asked[0],@"Idempotency-Key")]);
    [again answer:503 json:@{}];Settle();Pass(2);[Next(3) fail:NSURLErrorNetworkConnectionLost];Settle();Pass(4);
    [Next(4) fail:NSURLErrorNetworkConnectionLost];Settle();
    assert([Seen isEqual:@[Saw(TIOHermesShowProblem,TIOHermesNoConnection,@"")]]&&t.phase==TIOHermesDropping&&!Stored());
    // It may have arrived: the same start finds the run, and the run is stopped.
    Pass(8);Server *found=Next(5);assert([Header(found,@"Idempotency-Key") isEqual:Header(Asked[0],@"Idempotency-Key")]);
    [found answer:202 json:@{@"run_id":Run}];Is(Next(6),@"POST",Stop);assert([Stored()[0][@"stop"] isEqual:@YES]);
    [Last() answer:200 json:@{@"status":@"stopping"}];Wait(^BOOL{return t.phase==TIOHermesEnded;});
    assert(!Stored()&&Seen.count==1);
    // Nothing ever left the phone: there is nothing to look for.
    c=Fresh();t=Ask(c,@"Hello");
    for(NSUInteger n=1;n<=4;n++){[Next(n) fail:n%2?NSURLErrorNotConnectedToInternet:NSURLErrorCannotFindHost];Settle();if(n<4)Pass(1<<(n-1));}
    assert([Seen isEqual:@[Saw(TIOHermesShowProblem,TIOHermesNoConnection,@"")]]&&t.phase==TIOHermesEnded&&!c.tasks.count);
    Pass(600);assert(Asked.count==4);
}

static void Refusals(void) {
    struct {NSInteger status;TIOHermesProblem problem;} cases[]={{401,TIOHermesBadToken},{404,TIOHermesNotHermes},{400,TIOHermesRejected}};
    for(int i=0;i<3;i++){
        TestClient *c=Fresh();Ask(c,@"Hello");[Last() answer:cases[i].status json:@{}];Wait(^BOOL{return Seen.count==1;});
        assert([Seen[0] isEqual:Saw(TIOHermesShowProblem,cases[i].problem,@"")]);
    }
    // Another server: a page instead of a run id, and a redirect that is not followed.
    TestClient *c=Fresh();Ask(c,@"Hello");[Last() head:200 fields:@{@"Content-Type":@"text/html"}];[Last() say:@"<html>"];[Last() end];Wait(^BOOL{return Seen.count==1;});
    assert([Seen[0] isEqual:Saw(TIOHermesShowProblem,TIOHermesNotHermes,@"")]);
    c=Fresh();Ask(c,@"Hello");
    NSHTTPURLResponse *moved=[[NSHTTPURLResponse alloc]initWithURL:Last().request.URL statusCode:302 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Location":@"https://elsewhere.example/v1/runs"}];
    [Last().client URLProtocol:Last() wasRedirectedToRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://elsewhere.example/v1/runs"]] redirectResponse:moved];
    Wait(^BOOL{return Seen.count==1;});assert(Asked.count==1&&[Seen[0] isEqual:Saw(TIOHermesShowProblem,TIOHermesNotHermes,@"")]);
    // Busy: the pause Hermes asks for counts.
    c=Fresh();Ask(c,@"Hello");[Last() head:429 fields:@{@"Retry-After":@"5"}];[Last() end];Settle();
    Pass(4.5);assert(Asked.count==1);Pass(1);Is(Next(2),@"POST",@"/v1/runs");[Last() head:429 fields:@{@"Retry-After":@"60"}];[Last() end];
    Wait(^BOOL{return Seen.count==1;});assert([Seen[0] isEqual:Saw(TIOHermesShowProblem,TIOHermesBusy,@"")]);
}

static void Joining(void) {
    TestClient *c=Fresh();TIOHermesTask *t=Ask(c,@"Hello");Server *stream=Accept();
    [stream say:Delta(0,@"One ")];[stream say:Delta(1,@"two ")];Wait(^BOOL{return Seen.count==2;});[stream fail:NSURLErrorNetworkConnectionLost];Settle();Pass(1);
    stream=Next(3);Is(stream,@"GET",Events);assert([Header(stream,@"Last-Event-ID") isEqual:@"1"]);
    [stream head:200 fields:@{@"Content-Type":@"text/event-stream"}];[stream say:Delta(2,@"three")];
    Wait(^BOOL{return Seen.count==3;});assert([Seen.lastObject isEqual:Saw(0,0,@"One two three")]);
    // Over without an end, and then no longer there: the state has the answer.
    [stream end];Settle();Pass(1);stream=Next(4);[stream answer:404 json:@{}];
    Is(Next(5),@"GET",State);[Last() answer:200 json:@{@"run_id":Run,@"status":@"completed",@"output":@"One two three four."}];
    Wait(^BOOL{return t.phase==TIOHermesEnded;});assert([Seen.lastObject isEqual:Saw(TIOHermesShowAnswerEnd,0,@"One two three four.")]);
    // Something else than events closes the request, and it is tried again.
    c=Fresh();t=Ask(c,@"Hello");stream=Accept();[stream say:@"data: <html>\n\n"];Settle();assert(Closed);Pass(1);Is(Next(3),@"GET",Events);
}

// The answer takes long: the turn ends, the phone asks now and then, and the end comes as a notification.
static void Away(void) {
    TestClient *c=Fresh();TIOHermesTask *t=Ask(c,@"Look through my mail");Server *stream=Accept();
    Pass(8);assert([Seen isEqual:@[Saw(TIOHermesShowWorking,0,@"")]]);
    [stream say:@": keepalive\n\n"];Settle();Pass(10);[stream say:@": keepalive\n\n"];Settle();Pass(7);
    assert(Seen.count==2&&[Seen[1] isEqual:Saw(TIOHermesShowLater,0,@"")]&&t.phase==TIOHermesAway);
    Pass(5);Is(Next(3),@"GET",State);[Last() answer:200 json:@{@"run_id":Run,@"status":@"running"}];Settle();
    // Beside it, a question gets a conversation of its own.
    NSString *name=[Store stringForKey:@"hermesConversation"];
    TIOHermesTask *beside=Ask(c,@"What time is it?");assert([Header(Last(),@"X-Hermes-Session-Key") isEqual:[name stringByAppendingString:@"-2"]]);
    [beside stop];[Last() answer:202 json:@{@"run_id":@"run_ffffffffffffffffffffffffffffffff"}];
    assert([Next(5).request.URL.path hasSuffix:@"ffff/stop"]);[Last() answer:200 json:@{}];Wait(^BOOL{return c.tasks.count==1;});
    NSUInteger asked=Asked.count;Pass(10);Is(Next(asked+1),@"GET",State);
    [Last() answer:200 json:@{@"run_id":Run,@"status":@"waiting_for_approval",@"approval":@{@"request_id":@"q1"}}];Settle();
    assert([Notes isEqual:@[Saw(TIOHermesNotifyNeedsOK,0,@"")]]);
    asked=Asked.count;Pass(20);[Next(asked+1) answer:200 json:@{@"run_id":Run,@"status":@"completed",@"output":@"Three letters."}];
    Wait(^BOOL{return t.phase==TIOHermesEnded;});
    assert([Notes.lastObject isEqual:Saw(TIOHermesNotifyDone,0,@"Three letters.")]&&Seen.count==2&&!Stored());
    Ask(c,@"Thanks");assert([Header(Last(),@"X-Hermes-Session-Key") isEqual:name]);
}

// Three tasks may go on beside the assistant; a fourth long one is stopped.
static void Four(void) {
    TestClient *c=Fresh();
    for(int i=0;i<4;i++){
        Ask(c,@"Something long");NSString *run=[NSString stringWithFormat:@"run_%032x",i+1];
        NSUInteger n=Asked.count;[Last() answer:202 json:@{@"run_id":run}];Wait(^BOOL{return Asked.count>n;});
        for(int s=0;s<26;s++)Pass(1);
    }
    NSUInteger away=0;for(TIOHermesTask *t in c.tasks)away+=t.phase==TIOHermesAway;
    assert(away==3&&c.tasks.lastObject.phase==TIOHermesStopping);
    assert([Seen.lastObject isEqual:Saw(TIOHermesShowProblem,TIOHermesTooMany,@"")]);
    assert(Stored().count==4);
}

static void Stopping(void) {
    // In the middle of an answer: the stream closes, the stop goes out and nothing more is shown.
    TestClient *c=Fresh();TIOHermesTask *t=Ask(c,@"Hello");Server *stream=Accept();[stream say:Delta(0,@"One ")];Wait(^BOOL{return Seen.count==1;});
    [t stop];Is(Next(3),@"POST",Stop);Settle();assert(Closed&&[Stored()[0][@"stop"] isEqual:@YES]);
    [stream say:Delta(1,@"two")];
    // Without a link it is sent again until Hermes has it.
    [Last() fail:NSURLErrorNotConnectedToInternet];Settle();Pass(1);[Next(4) answer:503 json:@{}];Settle();Pass(2);Is(Next(5),@"POST",Stop);
    // The app ends in between: the next launch goes on with it.
    Asked=[NSMutableArray new];Timers=[NSMutableArray new];
    TestClient *later=Client();[later restore];assert(later.tasks.count==1&&later.tasks[0].phase==TIOHermesStopping);
    Pass(0);Is(Next(1),@"POST",Stop);[Last() answer:200 json:@{@"status":@"completed"}];
    Wait(^BOOL{return !later.tasks.count;});assert(!Stored()&&Seen.count==1&&!Notes.count);
    // Before the id is known the stop waits for it.
    c=Fresh();t=Ask(c,@"Hello");[t stop];assert(Asked.count==1);[Last() answer:202 json:@{@"run_id":Run}];Is(Next(2),@"POST",Stop);assert(!Seen.count);
}

static void Restart(void) {
    // Nothing stored, nothing sent: not even a session.
    TestClient *c=Fresh();[c restore];Pass(100000);assert(!Asked.count&&!Sessions.count&&!c.tasks.count&&!Timers.count);
    TIOHermesTask *t=Ask(c,@"Look through my mail");Accept();Pass(25);assert(t.phase==TIOHermesAway);
    Asked=[NSMutableArray new];Timers=[NSMutableArray new];
    c=Client();[c restore];assert(c.tasks.count==1);Pass(0);Is(Next(1),@"GET",State);
    [Last() answer:200 json:@{@"run_id":Run,@"status":@"completed",@"output":@"Three letters."}];Wait(^BOOL{return Notes.count==1;});
    assert([Notes[0] isEqual:Saw(TIOHermesNotifyDone,0,@"Three letters.")]&&!Stored());
    // A day later Hermes has forgotten it, so it isn't asked.
    c=Fresh();[Store setObject:@[@{@"run":Run,@"asked":[NSDate dateWithTimeIntervalSinceNow:-24*3600],@"conversation":@"x",@"stop":@NO}] forKey:@"hermesRuns"];
    [c restore];Pass(0);assert(!Asked.count&&[Notes isEqual:@[Saw(TIOHermesNotifyProblem,TIOHermesLost,@"")]]&&!Stored());
    // What is no stored run is dropped, and so is everything once there is no address.
    c=Fresh();NSArray *wrong=@[@"x",@{@"run":@"run_../x",@"asked":NSDate.date,@"conversation":@"x"},@{@"run":Run}];
    [Store setObject:wrong forKey:@"hermesRuns"];[c restore];assert(!c.tasks.count&&!Stored());
    c=Fresh();[Store setObject:@[@{@"run":Run,@"asked":NSDate.date,@"conversation":@"x",@"stop":@NO}] forKey:@"hermesRuns"];Base=nil;[c restore];Pass(100);assert(!c.tasks.count&&!Stored()&&!Asked.count);
}

// A question and its run stay with the address they started on, and nothing is sent without a key.
static void OneAddress(void) {
    TestClient *c=Fresh();Base=nil;TIOHermesUpdate none=^(TIOHermesTask *t,unsigned s,TIOHermesProblem p){abort();};
    assert(![c ask:@"Hello" update:none]);Base=Address;assert(![c ask:@"  " update:none]);
    NSString *kept=Key;Key=@"short";assert(![c ask:@"Hello" update:none]);Key=kept;
    Ask(c,@"Hello");[Last() fail:NSURLErrorTimedOut];Settle();
    Base=@"https://other.example";Pass(700);
    assert(Asked.count==1&&!c.tasks.count&&[Seen isEqual:(@[Saw(TIOHermesShowProblem,TIOHermesNoConnection,@"")])]);
}

// Remove, or another address: one stop each with the old key, and then nothing more, however long the app runs.
static void Forgotten(void) {
    TestClient *c=Fresh();TIOHermesTask *away=Ask(c,@"Look through my mail");Accept();Pass(25);assert(away.phase==TIOHermesAway);
    NSString *name=[Store stringForKey:@"hermesConversation"];TIOHermesTask *open=Ask(c,@"Hello");[Last() answer:202 json:@{@"run_id":@"run_ffffffffffffffffffffffffffffffff"}];Next(4);
    NSString *old=Key;Key=nil;Base=nil;NSUInteger seen=Seen.count;
    [c forgetAllWithKey:old];Next(6);Key=old;
    NSSet *stops=[NSSet setWithObjects:[Asked[4].request.URL.absoluteString stringByAppendingString:Header(Asked[4],@"Authorization")],[Asked[5].request.URL.absoluteString stringByAppendingString:Header(Asked[5],@"Authorization")],nil];
    NSString *bearer=[@"Bearer " stringByAppendingString:old];
    assert([stops isEqual:([NSSet setWithObjects:[NSString stringWithFormat:@"%@%@%@",Address,Stop,bearer],[NSString stringWithFormat:@"%@/v1/runs/run_ffffffffffffffffffffffffffffffff/stop%@",Address,bearer],nil])]);
    for(int i=4;i<6;i++)assert([Asked[i].request.HTTPMethod isEqual:@"POST"]);
    [Asked[4] answer:200 json:@{}];[Asked[5] fail:NSURLErrorNotConnectedToInternet];Settle();
    [away stop];[open stop];Base=@"https://other.example";Pass(100000);
    assert(Asked.count==6&&!Notes.count&&Seen.count==seen&&!c.tasks.count&&!Stored()&&away.phase==TIOHermesEnded);
    // The next one starts under another name.
    Base=Address;Ask(c,@"Hello");assert(![Header(Last(),@"X-Hermes-Session-Key") hasPrefix:name]);
    // New conversation: another name too, and a task that runs goes on.
    c=Fresh();away=Ask(c,@"Look through my mail");name=Header(Last(),@"X-Hermes-Session-Key");Accept();Pass(25);[c newConversation];
    Ask(c,@"Hello");NSString *fresh=Header(Last(),@"X-Hermes-Session-Key");assert([fresh hasPrefix:@"glasses-"]&&![fresh hasPrefix:name]&&away.phase==TIOHermesAway&&Stored().count==1);
}

// The server answers with another address: whoever follows it carries the key there.
static void Elsewhere(void) {
    NSURL *there=[NSURL URLWithString:@"https://elsewhere.example/"];Server *s=Last();
    [s.client URLProtocol:s wasRedirectedToRequest:[NSURLRequest requestWithURL:there] redirectResponse:[[NSHTTPURLResponse alloc]initWithURL:s.request.URL statusCode:302 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Location":there.absoluteString}]];
    Settle();[s head:302 fields:@{}];[s end];   // what is left of the answer when nobody follows
}
// Test connection asks what was typed, once, and says what is wrong.
static void TestConnection(void) {
    TestClient *c=Fresh();Base=nil;NSMutableArray *got=[NSMutableArray new];NSString *typed=[@"" stringByPaddingToLength:40 withString:@"typed-" startingAtIndex:0];
    void (^ask)(void)=^{NSUInteger n=Asked.count;[c testAddress:TIOHermesBase(@"https://typed.example/p/x/") key:typed done:^(TIOHermesProblem p){[got addObject:@(p)];}];Next(n+1);
        assert([Last().request.URL.absoluteString isEqual:@"https://typed.example/p/x/v1/capabilities"]&&[Last().request.HTTPMethod isEqual:@"GET"]&&[Header(Last(),@"Authorization") isEqual:[@"Bearer " stringByAppendingString:typed]]);};
    NSDictionary *all=@{@"run_submission":@YES,@"run_events_sse":@YES,@"run_stop":@YES,@"runs_idempotency":@{@"supported":@YES}};
    ask();[Last() answer:200 json:@{@"features":all}];Wait(^BOOL{return got.count==1;});
    ask();[Last() answer:200 json:@{@"features":@{@"run_submission":@YES}}];Wait(^BOOL{return got.count==2;});
    NSInteger statuses[]={401,403,404,302,429,502};for(NSUInteger i=0;i<6;i++){ask();[Last() answer:statuses[i] json:all];Wait(^BOOL{return got.count==3+i;});}
    ask();[Last() fail:NSURLErrorTimedOut];Wait(^BOOL{return got.count==9;});
    NSArray *want=@[@(TIOHermesNoProblem),@(TIOHermesNotHermes),@(TIOHermesBadToken),@(TIOHermesBadToken),@(TIOHermesNotHermes),@(TIOHermesNotHermes),@(TIOHermesBusy),@(TIOHermesDown),@(TIOHermesNoConnection)];
    if(![got isEqual:want])fprintf(stderr,"%s\n",got.description.UTF8String);
    assert([got isEqual:want]&&Asked.count==9&&!c.tasks.count&&!Stored());
    ask();Elsewhere();Wait(^BOOL{return got.count==10;});Settle();assert([got[9] isEqual:@(TIOHermesNotHermes)]&&Asked.count==10);
}

static BOOL Kept(NSString *text) {return [[Store persistentDomainForName:Suite].description containsString:text]||[Store.dictionaryRepresentation.description containsString:text];}
static NSDictionary *Body(Server *s) {return [NSJSONSerialization JSONObjectWithData:s->body options:0 error:nil];}

// The next time the phone asks for the state.
static Server *Poll(void) {NSUInteger n=Asked.count;for(int i=0;i<70&&Asked.count==n;i++)Pass(1);assert(Asked.count==n+1);Is(Last(),@"GET",State);return Last();}

// The permission question with all that Hermes says, and the wearer's answer to it.
static void Permission(void) {
    NSString *approval=[State stringByAppendingString:@"/approval"];TestClient *c=Fresh();TIOHermesTask *t=Ask(c,@"Clean up my mail");
    __block NSUInteger changes=0;id seen=[NSNotificationCenter.defaultCenter addObserverForName:TIOHermesDidChangeNotification object:c queue:nil usingBlock:^(NSNotification *n){changes++;}];
    [Accept() say:Event(0,@"approval.request",@{@"request_id":@"q1",@"command":@"delete_mail",@"description":@"Three letters"})];Wait(^BOOL{return t.phase==TIOHermesAway;});
    assert([t.wants.command isEqual:@"delete_mail"]&&[t.wants.detail isEqual:@"Three letters"]&&Notes.count==1&&changes&&!Kept(@"Three letters"));
    NSMutableArray *lines=[NSMutableArray new];void (^done)(NSString *)=^(NSString *line){[lines addObject:line?:@"taken"];};
    // Not delivered: it stays, and can be answered again.
    [t allow:YES done:done];Is(Next(3),@"POST",approval);assert([Body(Last()) isEqual:(@{@"choice":@"once",@"request_id":@"q1"})]&&[Header(Last(),@"Content-Type") isEqual:@"application/json"]);
    [Last() fail:NSURLErrorTimedOut];Wait(^BOOL{return lines.count==1;});[t allow:YES done:done];[Next(4) answer:401 json:@{}];Wait(^BOOL{return lines.count==2;});
    assert([lines isEqual:(@[@"hermes.problem.noConnection",@"hermes.problem.token"])]&&t.wants);
    // A state request may be out at the same time; its old news does not bring the question back.
    Pass(5);Server *state=Next(5);Is(state,@"GET",State);NSUInteger before=changes;
    [t allow:YES done:done];[Next(6) answer:200 json:@{}];Wait(^BOOL{return lines.count==3;});assert([lines[2] isEqual:@"taken"]&&!t.wants&&changes>before);
    NSDictionary *waiting=@{@"run_id":Run,@"status":@"waiting_for_approval",@"approval":@{@"request_id":@"q1",@"command":@"delete_mail"}};
    [state answer:200 json:waiting];Settle();assert(!t.wants&&Notes.count==1);
    // The next question is a new one. Refused, and then too late.
    NSMutableDictionary *second=[waiting mutableCopy];second[@"approval"]=@{@"request_id":@"q2"};NSUInteger n;[Poll() answer:200 json:second];Wait(^BOOL{return t.wants!=nil;});
    assert(Notes.count==2&&!t.wants.command&&!t.wants.detail);n=Asked.count;[t allow:NO done:done];Is(Next(n+1),@"POST",approval);assert([Body(Last()) isEqual:(@{@"choice":@"deny",@"request_id":@"q2"})]);
    [Last() answer:409 json:@{}];Wait(^BOOL{return lines.count==4;});assert([lines[3] isEqual:@"hermes.ok.late"]&&!t.wants);
    n=Asked.count;[t allow:YES done:done];Settle();assert(Asked.count==n&&[lines.lastObject isEqual:@"hermes.ok.late"]);
    // Hermes works again: nothing is open any more, and a task that is being stopped asks nothing.
    second[@"approval"]=@{@"request_id":@"q3"};[Poll() answer:200 json:second];Wait(^BOOL{return t.wants!=nil;});[Poll() answer:200 json:@{@"run_id":Run,@"status":@"running"}];Settle();assert(!t.wants);
    second[@"approval"]=@{@"request_id":@"q4"};[Poll() answer:200 json:second];Wait(^BOOL{return t.wants!=nil;});
    n=Asked.count;NSUInteger told=lines.count;[t allow:YES done:done];Next(n+1);Elsewhere();Wait(^BOOL{return lines.count==told+1;});Settle();assert(Asked.count==n+1&&t.wants&&[lines.lastObject isEqual:@"hermes.problem.notHermes"]);[t stop];assert(!t.wants);
    [NSNotificationCenter.defaultCenter removeObserver:seen];
}

// What the Hermes page lists: whole answers and how background tasks ended, in memory only.
static void Answers(void) {
    TestClient *c=Fresh();TIOHermesTask *t=Ask(c,@"My secret question");NSString *lots=[@"" stringByPaddingToLength:900 withString:@"abcdefghi " startingAtIndex:0];
    [Accept() say:Event(0,@"run.completed",@{@"output":lots})];Wait(^BOOL{return c.answers.count==1;});
    assert(c.answers[0]==t&&[t.question isEqual:@"My secret question"]&&t.answer.full.length==899&&!t.problem&&!Kept(@"secret")&&!Kept(@"abcdefghi"));
    // Nothing to read in these: no answer at all, and one that the wearer stopped.
    Ask(c,@"Hello");[Last() answer:401 json:@{}];Wait(^BOOL{return !c.tasks.count;});
    t=Ask(c,@"Hello");Server *stream=Accept();[stream say:Delta(0,@"One ")];Settle();NSUInteger n=Asked.count;[t stop];Is(Next(n+1),@"POST",Stop);[Last() answer:200 json:@{}];Wait(^BOOL{return !c.tasks.count;});assert(c.answers.count==1);
    // In the background the end counts, with or without text.
    t=Ask(c,@"Long");Accept();Pass(25);assert(!Kept(@"Long"));[Poll() answer:200 json:@{@"run_id":Run,@"status":@"interrupted"}];Wait(^BOOL{return c.answers.count==2;});
    assert(c.answers[0]==t&&t.problem==TIOHermesRestarted);
    t=Ask(c,@"Empty");Accept();Pass(25);[Poll() answer:200 json:@{@"run_id":Run,@"status":@"completed",@"output":@""}];Wait(^BOOL{return c.answers.count==3;});assert(t.problem==TIOHermesRunFailed);
    for(int i=0;i<25;i++){Ask(c,[NSString stringWithFormat:@"Question %d",i]);[Accept() say:Event(0,@"run.completed",@{@"output":@"Yes."})];Wait(^BOOL{return !c.tasks.count;});}
    assert(c.answers.count==25&&[c.answers[0].question isEqual:@"Question 24"]&&[c.answers[24].question isEqual:@"Question 0"]);
    [c clearAnswers];assert(!c.answers.count);
    // After a restart only the time is left of the question.
    Ask(c,@"Long");Accept();Pass(25);c=Client();[c restore];assert(c.tasks.count==1&&!c.tasks[0].question&&fabs(c.tasks[0].asked.timeIntervalSinceNow)<60);
    Ask(c,@"Hello");[Accept() say:Event(0,@"run.completed",@{@"output":@"Yes."})];Wait(^BOOL{return c.answers.count==1;});[c forgetAllWithKey:Key];assert(!c.answers.count);
}

// The notification: the first 100 characters, and nothing of what a permission is about.
static void Notices(void) {
    TestClient *c=Fresh();NSMutableArray<NSDictionary *> *got=[NSMutableArray new];c.notify=^(TIOHermesTask *t,unsigned what,TIOHermesProblem p){assert([t.ident isEqual:Run]);[got addObject:TIOHermesNotice(t,what,p)];};
    TIOHermesTask *t=Ask(c,@"Long");Accept();Pass(25);
    [Poll() answer:200 json:@{@"run_id":Run,@"status":@"waiting_for_approval",@"approval":@{@"request_id":@"q1",@"command":@"delete_mail",@"description":@"Three letters"}}];Wait(^BOOL{return got.count==1;});
    assert([got[0] isEqual:(@{@"title":@"Hermes needs your OK",@"body":@"Open Cuckoo to see what it wants to do."})]);
    NSString *hundred=[[@"" stringByPaddingToLength:97 withString:@"abcdefghi " startingAtIndex:0] stringByAppendingString:@"👩‍🚀yz"];
    [Poll() answer:200 json:@{@"run_id":Run,@"status":@"completed",@"output":[hundred stringByAppendingString:@" and more"]}];Wait(^BOOL{return got.count==2;});
    assert([got[1] isEqual:(@{@"title":@"Hermes is done",@"body":[hundred stringByAppendingString:@"…"]})]&&t.phase==TIOHermesEnded);
    // A summary of what was not finished, or the reason.
    Ask(c,@"Long");Accept();Pass(25);[Poll() answer:200 json:@{@"run_id":Run,@"status":@"failed",@"output":@"Two of\n\n three."}];Wait(^BOOL{return got.count==3;});
    assert([got[2] isEqual:(@{@"title":@"Hermes didn't finish",@"body":@"Two of three."})]);
    Ask(c,@"Long");Accept();Pass(25);[Poll() answer:404 json:@{}];Wait(^BOOL{return got.count==4;});
    assert([got[3] isEqual:(@{@"title":@"Hermes didn't finish",@"body":@"Hermes no longer knows this task."})]);
    Ask(c,@"Long");Accept();Pass(25);[Poll() answer:200 json:@{@"run_id":Run,@"status":@"completed",@"output":@""}];Wait(^BOOL{return got.count==5;});
    assert([got[4] isEqual:(@{@"title":@"Hermes didn't finish",@"body":@"Hermes couldn't finish this."})]);
    assert([TIOHermesExcerpt(hundred,100) isEqual:hundred]&&[TIOHermesExcerpt(@" a\n b ",100) isEqual:@"a b"]&&!TIOHermesExcerpt(@"",100).length);
}

int main(void) {@autoreleasepool {
    TIOSetUILanguageOverride(@"en");
    Key=[@"" stringByPaddingToLength:40 withString:@"made-up_" startingAtIndex:0];Suite=[NSString stringWithFormat:@"org.turboio.tests.hermes.%d",getpid()];
    Answer();Starting();Refusals();Joining();Away();Four();Stopping();Restart();OneAddress();Forgotten();TestConnection();Permission();Answers();Notices();
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:Suite];
    // Once with the real clock and timers: a start that finds no link is tried again by itself.
    Fresh();TestClient *c=[[TestClient alloc]initWithStore:Store address:^{return TIOHermesBase(Address);} key:^(NSURL *base){return Key;}];
    double a=c.clock();TIOHermesTask *t=Ask(c,@"Hello");[Last() fail:NSURLErrorNotConnectedToInternet];Next(2);assert(c.clock()-a>=1&&c.clock()-a<5);[t stop];
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:Suite];
    puts("hermes-client: starts, streams, joining, background tasks, stops and a restart against a stand-in; nothing left the process");
}return 0;}
