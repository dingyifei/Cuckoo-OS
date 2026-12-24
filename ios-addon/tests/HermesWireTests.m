// What goes to Hermes and what comes back (HermesWire.m), with made-up bytes in the form of its Runs API. No network.
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdio.h>
#import "HermesWire.h"

static NSString *const Run=@"run_0123456789abcdef0123456789abcdef";
static NSData *D(NSString *text) {return [text dataUsingEncoding:NSUTF8StringEncoding];}
static NSString *Frame(NSInteger seq,NSString *name,NSDictionary *fields) {
    NSMutableDictionary *j=[@{@"event":name,@"run_id":Run,@"timestamp":@1.5} mutableCopy];[j addEntriesFromDictionary:fields];
    if(seq>=0)j[@"seq"]=@(seq);
    NSString *json=[[NSString alloc]initWithData:[NSJSONSerialization dataWithJSONObject:j options:0 error:nil] encoding:NSUTF8StringEncoding];
    return [NSString stringWithFormat:@"%@data: %@\n\n",seq>=0?[NSString stringWithFormat:@"id: %ld\n",(long)seq]:@"",json];
}
static NSString *Delta(NSInteger seq,NSString *text) {return Frame(seq,@"message.delta",@{@"delta":text});}
// The whole stream, in pieces of `size` bytes; every way to cut it must give the same.
static TIOHermesAnswer *Read(NSString *stream,NSUInteger size,NSUInteger limit,TIOHermesEvent *last) {
    TIOHermesStream *reader=[[TIOHermesStream alloc]initWithRunID:Run];TIOHermesAnswer *answer=[[TIOHermesAnswer alloc]initWithLimit:limit];
    NSData *bytes=D(stream);NSString *shown=@"";
    for(NSUInteger i=0;i<bytes.length;i+=size){
        NSArray<TIOHermesNews *> *news=[reader append:[bytes subdataWithRange:NSMakeRange(i,MIN(size,bytes.length-i))]];
        assert(news.count&&!reader.failed);
        for(TIOHermesNews *n in news){
            [answer take:n];if(last&&n.event!=TIOHermesEventActivity)*last=n.event;
            assert([answer.shown hasPrefix:shown]||!shown.length);shown=answer.shown;   // it only grows
        }
    }
    return answer;
}
static void Gives(NSString *stream,NSString *expected) {
    for(NSUInteger size=1;size<=64;size+=size<4?1:20){
        TIOHermesEvent last=TIOHermesEventStart;TIOHermesAnswer *a=Read(stream,size,0,&last);
        if(![a.shown isEqual:expected])fprintf(stderr,"got [%s], want [%s]\n",a.shown.UTF8String,expected.UTF8String);
        assert([a.shown isEqual:expected]&&[a.full isEqual:expected]&&!a.cut&&last==TIOHermesEventDone);
    }
}

static void Addresses(void) {
    assert([TIOHermesBase(@" https://hermes.example/ ").absoluteString isEqual:@"https://hermes.example"]);
    assert([TIOHermesBase(@"https://hermes.example:8443/p/glasses/").absoluteString isEqual:@"https://hermes.example:8443/p/glasses"]);
    for(NSString *bad in @[@"",@"http://hermes.example",@"https://",@"https://me@hermes.example",@"https://me:pw@hermes.example",@"https://hermes.example/?a=1",
        @"https://hermes.example/#x",@"https://hermes.example/v1",@"https://hermes.example/p/",@"https://hermes.example/p/a/b",@"https://hermes.example/p/..",@"https://hermes.example/p/a%2fb"])
        assert(!TIOHermesBase(bad));
    NSString *key=[@"" stringByPaddingToLength:32 withString:@"aB3-_" startingAtIndex:0];
    assert(TIOHermesKeyValid(key)&&!TIOHermesKeyValid([key substringFromIndex:1])&&!TIOHermesKeyValid([key stringByAppendingString:@"\n"])&&!TIOHermesKeyValid([key stringByAppendingString:@" x"]));
    assert(!TIOHermesKeyValid([@"" stringByPaddingToLength:257 withString:@"a" startingAtIndex:0]));
    assert(TIOHermesRunIDValid(Run)&&!TIOHermesRunIDValid(nil)&&!TIOHermesRunIDValid(@7)&&!TIOHermesRunIDValid(@"run_../../v1/skills/0123456789abcd")&&!TIOHermesRunIDValid([Run uppercaseString]));
    NSURL *base=TIOHermesBase(@"https://hermes.example/p/glasses");
    assert([TIOHermesRunURL(base,Run,nil).path isEqual:[@"/p/glasses/v1/runs/" stringByAppendingString:Run]]);
    assert([TIOHermesRunURL(base,Run,@"events").path hasSuffix:@"/events"]);
}

static void Bodies(void) {
    NSDate *asked=[NSDate dateWithTimeIntervalSince1970:1000000000];NSData *one=TIOHermesStartBody(@" What's next? \n",asked,nil),*two=TIOHermesStartBody(@"What's next?",asked,nil);
    assert([one isEqual:two]);   // the same bytes on every try
    NSDictionary *j=[NSJSONSerialization JSONObjectWithData:one options:0 error:nil];
    assert([j[@"input"] isEqual:@"What's next?"]&&[j[@"instructions"] length]&&j.count==2);
    NSISO8601DateFormatter *time=[NSISO8601DateFormatter new];time.timeZone=NSTimeZone.localTimeZone;assert([j[@"instructions"] containsString:[time stringFromDate:asked]]);
    NSDate *sent=[asked dateByAddingTimeInterval:3600];NSString *late=[NSJSONSerialization JSONObjectWithData:TIOHermesStartBody(@"What's next?",asked,sent) options:0 error:nil][@"instructions"];
    assert([late containsString:[time stringFromDate:asked]]&&[late containsString:[time stringFromDate:sent]]&&![j[@"instructions"] containsString:[time stringFromDate:sent]]);
    assert([late containsString:@"sent only now"]&&![j[@"instructions"] containsString:@"sent only now"]);
    assert([TIOHermesBodyQuestion(one) isEqual:@"What's next?"]&&!TIOHermesBodyQuestion(D(@"{}"))&&!TIOHermesBodyQuestion(D(@"[]")));
    assert(!TIOHermesStartBody(@"  ",asked,nil)&&!TIOHermesStartBody([@"" stringByPaddingToLength:16001 withString:@"a" startingAtIndex:0],asked,nil));
    assert([TIOHermesApprovalBody(YES,@"q1") isEqual:D(@"{\"choice\":\"once\",\"request_id\":\"q1\"}")]&&[TIOHermesApprovalBody(NO,nil) isEqual:D(@"{\"choice\":\"deny\"}")]);
    assert([TIOHermesAcceptedRunID(D([NSString stringWithFormat:@"{\"run_id\":\"%@\",\"status\":\"started\"}",Run])) isEqual:Run]);
    assert(!TIOHermesAcceptedRunID(D(@"{\"run_id\":\"x\"}"))&&!TIOHermesAcceptedRunID(D(@"[]"))&&!TIOHermesAcceptedRunID(D(@"<html>")));
}

static void States(void) {
    TIOHermesNews *(^state)(NSString *,NSDictionary *)=^(NSString *status,NSDictionary *more){
        NSMutableDictionary *j=[@{@"run_id":Run,@"status":status} mutableCopy];[j addEntriesFromDictionary:more];
        return TIOHermesState([NSJSONSerialization dataWithJSONObject:j options:0 error:nil],Run);
    };
    assert(state(@"queued",@{}).event==TIOHermesEventRunning&&state(@"running",@{}).event==TIOHermesEventRunning&&state(@"stopping",@{}).event==TIOHermesEventRunning);
    assert(state(@"failed",@{}).event==TIOHermesEventFailed&&state(@"cancelled",@{}).event==TIOHermesEventCancelled&&state(@"interrupted",@{}).event==TIOHermesEventInterrupted);
    TIOHermesNews *done=state(@"completed",@{@"output":@"It is booked."});assert(done.event==TIOHermesEventDone&&[done.text isEqual:@"It is booked."]);
    assert([state(@"completed",@{@"output":NSNull.null}).text isEqual:@""]);
    TIOHermesNews *ask=state(@"waiting_for_approval",@{@"approval":@{@"request_id":@"q1",@"command":@"rm old.txt"}});
    assert(ask.event==TIOHermesEventNeedsOK&&[ask.requestID isEqual:@"q1"]&&[ask.command isEqual:@"rm old.txt"]);
    assert(state(@"waiting_for_approval",@{}).event==TIOHermesEventNeedsOK&&!state(@"waiting_for_approval",@{}).question);
    // A tool's question has only its name as the command; what it would do is in the description.
    ask=state(@"waiting_for_approval",@{@"approval":@{@"request_id":@"q2",@"command":@"<send_mail> (plugin approval rule)",@"description":@"To Anna: I'm not coming."}});
    assert([ask.command isEqual:@"<send_mail> (plugin approval rule)"]&&[ask.detail isEqual:@"To Anna: I'm not coming."]);
    // The number is the same for the same question and another one for the next.
    int first=state(@"waiting_for_approval",@{@"approval":@{@"request_id":@"q1"}}).question;
    assert(first>0&&ask.question>0&&first!=ask.question&&first==state(@"waiting_for_approval",@{@"approval":@{@"request_id":@"q1",@"command":@"x"}}).question);
    NSString *lots=[@"" stringByPaddingToLength:3000 withString:@"a" startingAtIndex:0];
    ask=state(@"waiting_for_approval",@{@"approval":@{@"command":lots}});
    assert(ask.command.length==2001&&[ask.command hasSuffix:@"…"]&&!ask.detail);
    // The step limit: Hermes calls it failed and still says how far it got.
    TIOHermesNews *partly=state(@"failed",@{@"output":@"Two of three are done."});
    assert(partly.event==TIOHermesEventFailed&&[partly.text isEqual:@"Two of three are done."]);
    assert(!state(@"new word",@{})&&!TIOHermesState(D(@"{}"),Run)&&!TIOHermesState(D(@"{\"run_id\":\"run_other\",\"status\":\"completed\"}"),Run));
}

static void Streams(void) {
    NSDictionary *(^out)(NSString *)=^(NSString *text){return @{@"output":text};};
    // The usual way: the pieces are the answer. The comment lines are the server's own.
    Gives([NSString stringWithFormat:@": open\n\n%@%@: keepalive\n\n%@: stream closed\n\n",Delta(0,@"It is 今天 "),Delta(1,@"sunny."),Frame(2,@"run.completed",out(@"It is 今天 sunny."))],@"It is 今天 sunny.");
    // No pieces at all, an end that is missing, and an answer cleaned of white space.
    Gives(Frame(0,@"run.completed",out(@"Yes.")),@"Yes.");
    Gives([Delta(0,@"Yes, at ") stringByAppendingString:Frame(1,@"run.completed",out(@"Yes, at nine."))],@"Yes, at nine.");
    Gives([Delta(0,@"Yes.\n\n") stringByAppendingString:Frame(1,@"run.completed",out(@"Yes."))],@"Yes.\n\n");
    Gives([Delta(0,@"Yes.") stringByAppendingString:Frame(1,@"run.completed",out(@""))],@"Yes.");
    // Said before a tool, streamed or not; the final answer has only the part after it.
    NSString *tool=Frame(2,@"tool.started",@{@"tool":@"calendar",@"preview":@"today"}),*end=Frame(5,@"run.completed",out(@"Lunch at one."));
    Gives([@[Delta(0,@"Let me look."),Frame(1,@"message.interim",@{@"text":@"Let me look.",@"already_streamed":@YES}),tool,Frame(3,@"tool.completed",@{@"tool":@"calendar"}),Delta(4,@"Lunch at one."),end] componentsJoinedByString:@""],@"Let me look.\nLunch at one.");
    Gives([@[Frame(1,@"message.interim",@{@"text":@"Let me look.",@"already_streamed":@NO}),tool,end] componentsJoinedByString:@""],@"Let me look.\nLunch at one.");
    // An answer that is not what was streamed is added, never put in its place.
    Gives([Delta(0,@"Maybe two.") stringByAppendingString:end],@"Maybe two.\nLunch at one.");
    // The start of what was said before a tool is an answer of its own, and so is a repetition of all of it already there.
    Gives([@[Delta(0,@"No problem, I'll check."),tool,Frame(5,@"run.completed",out(@"No"))] componentsJoinedByString:@""],@"No problem, I'll check.\nNo");
    Gives([@[Delta(0,@"No problem, I'll check."),tool,Delta(3,@"N"),Frame(5,@"run.completed",out(@"No"))] componentsJoinedByString:@""],@"No problem, I'll check.\nNo");
    Gives([@[Delta(0,@"Done."),tool,Frame(5,@"run.completed",out(@"Done."))] componentsJoinedByString:@""],@"Done.");
    // An unknown event, reasoning and another run's event are no text.
    Gives([@[Frame(0,@"reasoning.available",@{@"text":@"hmm"}),Frame(1,@"brand.new",@{}),[Delta(2,@"no") stringByReplacingOccurrencesOfString:Run withString:@"run_other"],end] componentsJoinedByString:@""],@"Lunch at one.");
    // Windows line ends.
    Gives([[Delta(0,@"Yes.") stringByAppendingString:Frame(1,@"run.completed",out(@"Yes."))] stringByReplacingOccurrencesOfString:@"\n" withString:@"\r\n"],@"Yes.");
}

static void Joining(void) {
    // The stream broke in the middle of an event; the server repeats what came after the last number.
    TIOHermesStream *reader=[[TIOHermesStream alloc]initWithRunID:Run];TIOHermesAnswer *answer=[[TIOHermesAnswer alloc]initWithLimit:0];
    assert(reader.lastSeq==-1);
    void (^feed)(NSString *)=^(NSString *text){for(TIOHermesNews *n in [reader append:D(text)])[answer take:n];};
    feed(Delta(0,@"One "));feed([Delta(1,@"two ") substringToIndex:20]);
    assert(reader.lastSeq==0);
    [reader newConnection];
    feed(Delta(0,@"One "));feed(Delta(1,@"two "));feed(Delta(2,@"three"));
    assert(reader.lastSeq==2&&[answer.shown isEqual:@"One two three"]);
    // Part of it is no longer kept: what follows is a part of its own, and the final answer is complete.
    [reader newConnection];
    feed(Frame(-1,@"replay.truncated",@{@"oldest_retained_seq":@9}));feed(Delta(9,@"five."));
    feed(Frame(10,@"run.completed",@{@"output":@"One two three four five."}));
    assert([answer.shown isEqual:@"One two three\nfive.\nOne two three four five."]);
    // Permission, and the other ends.
    reader=[[TIOHermesStream alloc]initWithRunID:Run];
    TIOHermesNews *ask=[reader append:D(Frame(0,@"approval.request",@{@"request_id":@"q1",@"command":@"rm old.txt"}))].firstObject;
    assert(ask.event==TIOHermesEventNeedsOK&&[ask.requestID isEqual:@"q1"]&&[ask.command isEqual:@"rm old.txt"]);
    TIOHermesNews *failed=[reader append:D(Frame(1,@"run.failed",@{@"output":@"Two of three are done."}))].firstObject;
    assert(failed.event==TIOHermesEventFailed&&[failed.text isEqual:@"Two of three are done."]);
    assert([reader append:D(Frame(2,@"run.cancelled",@{}))].firstObject.event==TIOHermesEventCancelled);
    assert([reader append:D(Frame(3,@"run.interrupted",@{}))].firstObject.event==TIOHermesEventInterrupted);
}

// Lines of our own between the pieces of an answer: on the glasses, never in the answer.
static void Notes(void) {
    TIOHermesNews *(^news)(TIOHermesEvent,NSString *)=^(TIOHermesEvent event,NSString *text){TIOHermesNews *n=[TIOHermesNews new];n.event=event;n.text=text;return n;};
    TIOHermesAnswer *a=[[TIOHermesAnswer alloc]initWithLimit:0];
    [a note:@"Working on it…"];
    assert([a.shown isEqual:@"Working on it…"]&&!a.full.length);
    [a take:news(TIOHermesEventText,@"Lunch ")];[a take:news(TIOHermesEventText,@"at one")];
    assert([a.shown isEqual:@"Working on it…\nLunch at one"]);
    [a take:news(TIOHermesEventDone,@"Lunch at one.")];
    assert([a.shown isEqual:@"Working on it…\nLunch at one."]&&[a.full isEqual:@"Lunch at one."]);
    // Only the final answer after the line.
    a=[[TIOHermesAnswer alloc]initWithLimit:0];[a note:@"Working on it…"];[a take:news(TIOHermesEventDone,@"Yes.")];
    assert([a.shown isEqual:@"Working on it…\nYes."]&&[a.full isEqual:@"Yes."]);
    // Between two parts there is one line end, not two.
    a=[[TIOHermesAnswer alloc]initWithLimit:0];[a take:news(TIOHermesEventText,@"Let me look.")];[a note:@"Working on it…"];
    TIOHermesNews *tool=news(TIOHermesEventActivity,nil);tool.boundary=YES;[a take:tool];[a take:news(TIOHermesEventDone,@"Yes.")];
    assert([a.shown isEqual:@"Let me look.\nWorking on it…\nYes."]&&[a.full isEqual:@"Let me look.\nYes."]);
    // A failed run: what there is of an answer, then the problem. The line fits also when the answer was cut.
    a=[[TIOHermesAnswer alloc]initWithLimit:10];[a note:@"Working on it…"];[a take:news(TIOHermesEventFailed,@"1234567890123")];
    [a note:@"Hermes couldn't finish this."];
    assert([a.shown isEqual:@"Working on it…\n1234567890…\nHermes couldn't finish this."]&&a.cut&&[a.full isEqual:@"1234567890123"]);
    a=[[TIOHermesAnswer alloc]initWithLimit:0];[a take:news(TIOHermesEventFailed,@"")];assert(!a.shown.length);
    // The result is the final answer without what was said on the way; until there is one, and without one, all of the text.
    a=[[TIOHermesAnswer alloc]initWithLimit:0];[a take:news(TIOHermesEventText,@"Let me look.")];[a take:tool];assert([a.result isEqual:@"Let me look."]);
    [a take:news(TIOHermesEventDone,@" Yes.\n")];assert([a.result isEqual:@"Yes."]&&[a.full isEqual:@"Let me look.\nYes."]);
    a=[[TIOHermesAnswer alloc]initWithLimit:0];[a take:news(TIOHermesEventText,@"Let me look.")];[a take:news(TIOHermesEventDone,@" ")];assert([a.result isEqual:@"Let me look."]);
}

static void Limits(void) {
    TIOHermesAnswer *a=Read([Delta(0,@"12345") stringByAppendingString:Frame(1,@"run.completed",@{@"output":@"1234567890123"})],7,10,NULL);
    assert([a.shown isEqual:@"1234567890…"]&&a.cut&&[a.full isEqual:@"1234567890123"]);
    // A character of several units is never cut in two.
    a=Read(Frame(0,@"run.completed",@{@"output":@"123456789👩‍🚀x"}),7,10,NULL);
    assert([a.shown isEqual:@"123456789…"]&&a.cut);
    a=Read(Frame(0,@"run.completed",@{@"output":@"1234567890"}),7,10,NULL);
    assert([a.shown isEqual:@"1234567890"]&&!a.cut);
    // Not a stream, no line end within 256 KB, and bytes that are no text.
    TIOHermesStream *reader=[[TIOHermesStream alloc]initWithRunID:Run];
    assert(![reader append:D(@"data: <html>\n\n")]&&reader.failed&&![reader append:D(Delta(0,@"x"))]);
    [reader newConnection];
    assert(!reader.failed&&[reader append:D(Delta(0,@"x"))].count==1);
    assert(![reader append:[NSMutableData dataWithLength:256*1024+1]]&&reader.failed);
    [reader newConnection];
    assert(![reader append:[NSData dataWithBytes:"data: \xff\n" length:8]]&&reader.failed);
}

// Test connection wants all four, wherever they stand; anything else is no Hermes this client can use.
static void Capable(void) {
    NSArray *names=@[@"run_submission",@"run_events_sse",@"run_stop",@"runs_idempotency"];NSMutableDictionary *all=[NSMutableDictionary new];
    for(NSString *name in names)all[name]=@YES;
    all[@"runs_idempotency"]=@{@"supported":@YES};
    NSData *(^json)(id)=^(id j){return [NSJSONSerialization dataWithJSONObject:j options:0 error:nil];};
    assert(TIOHermesCapable(json(all))&&TIOHermesCapable(json(@{@"object":@"x",@"features":all})));
    for(NSString *name in names)for(id wrong in @[NSNull.null,@NO,@"yes",@{@"supported":@NO},@{}]){NSMutableDictionary *less=[all mutableCopy];less[name]=wrong;assert(!TIOHermesCapable(json(less))&&!TIOHermesCapable(json(@{@"features":less})));}
    for(id j in @[@{},@[],@{@"features":@[]}])assert(!TIOHermesCapable(json(j)));
    assert(!TIOHermesCapable(D(@"<html>"))&&!TIOHermesCapable(NSData.data));
    NSMutableSet *keys=[NSMutableSet new];for(int p=TIOHermesNoConnection;p<=TIOHermesUnsent;p++)[keys addObject:TIOHermesProblemKey((TIOHermesProblem)p)];assert(keys.count==TIOHermesUnsent);
}

int main(void) {@autoreleasepool {
    Capable();
    Addresses();Bodies();States();Streams();Joining();Notes();Limits();
    puts("hermes-wire: addresses, bodies, the event stream cut anywhere, joining again, and an answer that only grows");
}return 0;}
