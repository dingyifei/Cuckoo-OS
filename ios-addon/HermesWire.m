#import "HermesWire.h"

static const NSUInteger AnswerMost=64000,EventMost=256*1024,StreamMost=4*1024*1024;
static NSString *Text(id value) {return [value isKindOfClass:NSString.class]?value:@"";}
static NSDictionary *Object(NSData *data) {
    if(!data.length||data.length>StreamMost)return nil;
    id value=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class]?value:nil;
}
static BOOL Only(NSString *text,NSString *characters) {
    return [text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:characters].invertedSet].location==NSNotFound;
}

NSURL *TIOHermesBase(NSString *input) {
    if(![input isKindOfClass:NSString.class])return nil;
    NSURLComponents *c=[NSURLComponents componentsWithString:[input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
    if(![c.scheme.lowercaseString isEqual:@"https"]||!c.host.length||c.user||c.password||c.query||c.fragment)return nil;
    NSString *path=c.percentEncodedPath?:@"";
    while([path hasSuffix:@"/"])path=[path substringToIndex:path.length-1];
    if(path.length){
        NSString *profile=[path hasPrefix:@"/p/"]?[path substringFromIndex:3]:@"";
        if(!profile.length||profile.length>64||!Only(profile,@"abcdefghijklmnopqrstuvwxyz0123456789-_"))return nil;
    }
    c.percentEncodedPath=path;
    return c.URL;
}
BOOL TIOHermesKeyValid(NSString *key) {
    return [key isKindOfClass:NSString.class]&&key.length>=32&&key.length<=256&&Only(key,@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_");
}
BOOL TIOHermesRunIDValid(id value) {
    NSString *text=Text(value);
    return text.length==36&&[text hasPrefix:@"run_"]&&Only([text substringFromIndex:4],@"0123456789abcdef");
}
NSURL *TIOHermesRunURL(NSURL *base,NSString *runID,NSString *part) {
    NSString *address=[base.absoluteString stringByAppendingFormat:@"/v1/runs/%@",runID];
    return [NSURL URLWithString:part?[address stringByAppendingFormat:@"/%@",part]:address];
}
NSData *TIOHermesStartBody(NSString *question,NSDate *asked,NSDate *sent) {
    NSString *input=[Text(question) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!input.length||input.length>16000)return nil;
    // Added to Hermes' own instructions, not in their place. Of the user and the phone only the time and its zone go along.
    NSString *rules=@"This question was spoken to smart glasses and recognised by machine, so words may be wrong. The answer is shown on a very small screen and may be read aloud. Answer in the language of the question, in one to three short sentences of plain text: no Markdown, no lists, no tables, no links. If the question asks for something that takes long, do it and put the result first.";
    NSISO8601DateFormatter *time=[NSISO8601DateFormatter new];time.timeZone=NSTimeZone.localTimeZone;
    NSString *at=[time stringFromDate:asked];
    rules=[rules stringByAppendingString:sent?[NSString stringWithFormat:@" It was asked at %@ but is sent only now, at %@: do nothing whose time has passed, and say so.",at,[time stringFromDate:sent]]
        :[NSString stringWithFormat:@" It was asked at %@. If a clock you can read shows more than ten minutes later, do nothing whose time has passed, and say so.",at]];
    return [NSJSONSerialization dataWithJSONObject:@{@"input":input,@"instructions":rules} options:NSJSONWritingSortedKeys error:nil];
}
NSString *TIOHermesBodyQuestion(NSData *body) {NSString *input=Text(Object(body)[@"input"]);return input.length?input:nil;}
NSData *TIOHermesApprovalBody(BOOL allow,NSString *requestID) {
    NSMutableDictionary *body=[@{@"choice":allow?@"once":@"deny"} mutableCopy];
    if(requestID.length)body[@"request_id"]=requestID;
    return [NSJSONSerialization dataWithJSONObject:body options:NSJSONWritingSortedKeys error:nil];
}
NSString *TIOHermesAcceptedRunID(NSData *body) {
    id ident=Object(body)[@"run_id"];
    return TIOHermesRunIDValid(ident)?ident:nil;
}

BOOL TIOHermesCapable(NSData *body) {
    NSDictionary *j=Object(body),*features=[j[@"features"] isKindOfClass:NSDictionary.class]?j[@"features"]:@{};
    for(NSString *name in @[@"run_submission",@"run_events_sse",@"run_stop",@"runs_idempotency"]){
        id value=features[name]?:j[name];if([value isKindOfClass:NSDictionary.class])value=value[@"supported"];
        if(![value isKindOfClass:NSNumber.class]||![value boolValue])return NO;
    }
    return YES;
}
NSString *TIOHermesProblemKey(TIOHermesProblem problem) {
    static NSString *const names[]={[TIOHermesNoConnection]=@"noConnection",[TIOHermesBadToken]=@"token",[TIOHermesNotHermes]=@"notHermes",[TIOHermesBusy]=@"busy",[TIOHermesDown]=@"down",[TIOHermesRejected]=@"rejected",
        [TIOHermesRunFailed]=@"failed",[TIOHermesRunStopped]=@"stopped",[TIOHermesRestarted]=@"restarted",[TIOHermesLost]=@"lost",[TIOHermesTooMany]=@"tooMany",[TIOHermesNotStopped]=@"notStopped",
        [TIOHermesFull]=@"full",[TIOHermesUnsent]=@"unsent"};
    NSString *name=problem>0&&problem<sizeof names/sizeof *names?names[problem]:nil;
    return [@"hermes.problem." stringByAppendingString:name?:@"failed"];
}

@implementation TIOHermesNews @end

static TIOHermesNews *News(TIOHermesEvent event) {TIOHermesNews *news=[TIOHermesNews new];news.event=event;return news;}
// A run that reached Hermes' step limit has failed too, and its output is the summary Hermes wrote then.
static TIOHermesNews *Final(TIOHermesEvent event,NSDictionary *j) {
    TIOHermesNews *news=News(event);NSString *output=Text(j[@"output"]);
    if(output.length>AnswerMost)output=[output substringToIndex:[output rangeOfComposedCharacterSequenceAtIndex:AnswerMost].location];
    news.text=output;return news;
}
static NSString *Bounded(NSString *text) {
    if(!text.length)return nil;
    return text.length>2000?[[text substringToIndex:[text rangeOfComposedCharacterSequenceAtIndex:2000].location] stringByAppendingString:@"…"]:text;
}
// FNV-1a. The same id gives the same number after every state request; never 0.
static int Number(NSString *ident) {
    uint32_t h=2166136261u;
    for(const char *c=ident.UTF8String;c&&*c;c++)h=(h^(uint8_t)*c)*16777619u;
    h&=0x7fffffff;return h?(int)h:1;
}
static TIOHermesNews *Question(id value) {
    NSDictionary *j=[value isKindOfClass:NSDictionary.class]?value:@{};
    TIOHermesNews *news=News(TIOHermesEventNeedsOK);
    NSString *ident=Text(j[@"request_id"]);
    if(ident.length&&ident.length<=256){news.requestID=ident;news.question=Number(ident);}
    news.command=Bounded(Text(j[@"command"]));news.detail=Bounded(Text(j[@"description"]));
    return news;
}

TIOHermesNews *TIOHermesState(NSData *body,NSString *runID) {
    NSDictionary *j=Object(body);if(![j[@"run_id"] isEqual:runID])return nil;
    NSString *status=Text(j[@"status"]);
    if([status isEqual:@"completed"])return Final(TIOHermesEventDone,j);
    if([status isEqual:@"failed"])return Final(TIOHermesEventFailed,j);
    if([status isEqual:@"waiting_for_approval"])return Question(j[@"approval"]);
    NSDictionary<NSString *,NSNumber *> *others=@{@"queued":@(TIOHermesEventRunning),@"running":@(TIOHermesEventRunning),@"stopping":@(TIOHermesEventRunning),
        @"cancelled":@(TIOHermesEventCancelled),@"interrupted":@(TIOHermesEventInterrupted)};
    NSNumber *event=others[status];
    return event?News((TIOHermesEvent)event.integerValue):nil;
}

@implementation TIOHermesStream {
    NSString *_runID;
    NSMutableData *_buffer;
    NSMutableArray<NSString *> *_lines;
    NSUInteger _bytes;
}
- (instancetype)initWithRunID:(NSString *)runID {if((self=[super init])){_runID=[runID copy];_lastSeq=-1;[self newConnection];}return self;}
- (void)newConnection {_buffer=[NSMutableData new];_lines=[NSMutableArray new];_bytes=0;_failed=NO;}
// One event, or nil for one that says nothing new. The number is in the data too, so the id line is not needed.
- (TIOHermesNews *)event {
    NSString *payload=[_lines componentsJoinedByString:@"\n"];[_lines removeAllObjects];
    NSDictionary *j=Object([payload dataUsingEncoding:NSUTF8StringEncoding]);
    if(!j){_failed=YES;return nil;}
    if(j[@"run_id"]&&![j[@"run_id"] isEqual:_runID])return nil;
    NSString *name=Text(j[@"event"]);
    // Events before the oldest kept one are lost. The final answer comes whole, so only the pieces in between are missing.
    if([name isEqual:@"replay.truncated"]){TIOHermesNews *gap=News(TIOHermesEventActivity);gap.boundary=YES;return gap;}
    if([j[@"seq"] isKindOfClass:NSNumber.class]){
        NSInteger seq=[j[@"seq"] integerValue];if(seq<=_lastSeq)return nil;_lastSeq=seq;
    }
    if([name isEqual:@"message.delta"]){
        NSString *delta=Text(j[@"delta"]);if(!delta.length)return nil;
        TIOHermesNews *news=News(TIOHermesEventText);news.text=delta;return news;
    }
    if([name isEqual:@"message.interim"]){
        // Said before or between tools ("I'll check your calendar"). It is not part of the final answer.
        NSString *said=Text(j[@"text"]);BOOL streamed=[j[@"already_streamed"] isKindOfClass:NSNumber.class]&&[j[@"already_streamed"] boolValue];
        TIOHermesNews *news=News(streamed||!said.length?TIOHermesEventActivity:TIOHermesEventText);
        if(news.event==TIOHermesEventText)news.text=said;
        news.boundary=YES;return news;
    }
    if([name isEqual:@"tool.started"]){TIOHermesNews *news=News(TIOHermesEventActivity);news.boundary=YES;return news;}
    if([name isEqual:@"approval.request"])return Question(j);
    if([name isEqual:@"run.completed"])return Final(TIOHermesEventDone,j);
    if([name isEqual:@"run.failed"])return Final(TIOHermesEventFailed,j);
    if([name isEqual:@"run.cancelled"])return News(TIOHermesEventCancelled);
    if([name isEqual:@"run.interrupted"])return News(TIOHermesEventInterrupted);
    return nil;
}
- (NSArray<TIOHermesNews *> *)append:(NSData *)data {
    if(_failed)return nil;
    _bytes+=data.length;if(_bytes>StreamMost){_failed=YES;return nil;}
    [_buffer appendData:data];
    NSMutableArray *out=[NSMutableArray new];
    const uint8_t *p=_buffer.bytes;NSUInteger n=_buffer.length,start=0;
    for(NSUInteger i=0;i<n&&!_failed;i++){
        if(p[i]!='\n')continue;
        NSString *line=[[NSString alloc]initWithBytes:p+start length:i-start encoding:NSUTF8StringEncoding];start=i+1;
        if(!line){_failed=YES;break;}
        if([line hasSuffix:@"\r"])line=[line substringToIndex:line.length-1];
        if([line hasPrefix:@"data:"])[_lines addObject:[line substringFromIndex:[line hasPrefix:@"data: "]?6:5]];
        else if(!line.length&&_lines.count){TIOHermesNews *news=[self event];if(news)[out addObject:news];}
    }
    [_buffer replaceBytesInRange:NSMakeRange(0,start) withBytes:NULL length:0];
    if(_buffer.length>EventMost)_failed=YES;
    // What was read before the fault still counts; the next call reports it.
    if(_failed&&!out.count)return nil;
    if(!out.count&&data.length)[out addObject:News(TIOHermesEventActivity)];
    return out;
}
@end

@implementation TIOHermesAnswer {
    NSUInteger _limit,_used;              // _used: how much of _shown is the answer
    NSMutableString *_full,*_shown;
    NSMutableArray<NSNumber *> *_parts;   // where the parts of _full start
    BOOL _boundary,_afterNote;
    NSString *_final;
}
- (instancetype)initWithLimit:(NSUInteger)limit {if((self=[super init])){_limit=limit;_full=[NSMutableString new];_shown=[NSMutableString new];_parts=[NSMutableArray new];_boundary=YES;}return self;}
- (NSString *)shown {return [_shown copy];}
- (NSString *)full {return [_full copy];}
- (NSString *)result {return _final?:self.full;}
- (void)add:(NSString *)text {
    if(!text.length)return;
    if(_boundary){
        _boundary=NO;
        if(_full.length&&![_full hasSuffix:@"\n"])[self put:@"\n"];
        [_parts addObject:@(_full.length)];
    }
    [self put:text];
}
- (void)put:(NSString *)text {
    [_full appendString:text];
    if(_cut)return;
    if(_afterNote){_afterNote=NO;[_shown appendString:@"\n"];if([text isEqual:@"\n"])return;}
    if(!_limit||_used+text.length<=_limit){[_shown appendString:text];_used+=text.length;return;}
    // Never half of a character that takes several units.
    NSUInteger room=_limit-_used;
    [_shown appendString:[text substringToIndex:[text rangeOfComposedCharacterSequenceAtIndex:room].location]];
    [_shown appendString:@"…"];_cut=YES;
}
- (void)note:(NSString *)line {
    if(!line.length)return;
    if(_shown.length&&![_shown hasSuffix:@"\n"])[_shown appendString:@"\n"];
    [_shown appendString:line];_afterNote=YES;
}
- (void)take:(TIOHermesNews *)news {
    if(news.event==TIOHermesEventDone||news.event==TIOHermesEventFailed){[self finish:news.text?:@""];return;}
    if(news.event==TIOHermesEventText){
        if(news.boundary)_boundary=YES;
        if(_full.length<AnswerMost)[self add:news.text?:@""];
    }
    if(news.boundary)_boundary=YES;
}
// The final answer comes whole. Normally it is the last part that was streamed, perhaps with an end that is missing.
// Nothing already shown is taken back: what does not fit any part is added as a new one.
- (void)finish:(NSString *)output {
    NSCharacterSet *space=NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *final=[output stringByTrimmingCharactersInSet:space];if(!final.length)return;
    _final=final;
    for(NSNumber *start in _parts){
        NSString *part=[[_full substringFromIndex:start.unsignedIntegerValue] stringByTrimmingCharactersInSet:space];
        if(!part.length)continue;
        // More than the answer may stand there only in the part that was still open: before a tool it is another sentence.
        if([part isEqual:final]||(!_boundary&&start==_parts.lastObject&&[part hasPrefix:final]))return;
        if([final hasPrefix:part]){
            // Space that was streamed after the part is already there.
            NSString *rest=[final substringFromIndex:part.length];unichar last=[_full characterAtIndex:_full.length-1];
            if([space characterIsMember:last]){NSUInteger i=0;while(i<rest.length&&[space characterIsMember:[rest characterAtIndex:i]])i++;rest=[rest substringFromIndex:i];}
            _boundary=NO;[self add:rest];return;
        }
    }
    _boundary=YES;[self add:final];
}
@end
