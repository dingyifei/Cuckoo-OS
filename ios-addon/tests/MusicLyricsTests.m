#import <Foundation/Foundation.h>
#import "MusicLyrics.h"
#import <objc/runtime.h>
#include <assert.h>

@interface TMHTTPTransaction:NSObject
- (instancetype)initWithDone:(TMHTTPDone)done cancel:(dispatch_block_t)cancel;
- (BOOL)acceptResponse:(NSURLResponse *)response;
- (void)appendData:(NSData *)data;
- (void)finishWithError:(NSError *)error;
- (void)refuseRedirect;
- (NSUInteger)bufferedLength;
@end
@interface TMHTTPDelegate:NSObject<NSURLSessionDataDelegate>
- (void)registerTransaction:(TMHTTPTransaction *)transaction forTask:(NSURLSessionTask *)task;
- (TMHTTPTransaction *)transactionForTask:(NSURLSessionTask *)task;
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler;
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data;
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error;
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler;
@end
@interface TMFakeTask:NSObject
@property(nonatomic,readonly)NSUInteger taskIdentifier;
@property(nonatomic)NSUInteger cancelCount;
- (instancetype)initWithID:(NSUInteger)i;
- (void)cancel;
@end
@implementation TMFakeTask{NSUInteger _taskIdentifier;}
- (instancetype)initWithID:(NSUInteger)i{if((self=[super init]))_taskIdentifier=i;return self;}
- (NSUInteger)taskIdentifier{return _taskIdentifier;}
- (void)cancel{self.cancelCount++;}
@end
static void PumpMainUntil(BOOL *ready){NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:60];while(!*ready&&[limit timeIntervalSinceNow]>0)[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.01]];assert(*ready);}
static NSHTTPURLResponse *HTTPResponse(void){return [[NSHTTPURLResponse alloc]initWithURL:[NSURL URLWithString:@"https://example.invalid/test"] statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];}
static void TestBoundedHTTPDelegate(void){TMHTTPDelegate *delegate=[TMHTTPDelegate new];NSData *fourMB=[NSMutableData dataWithLength:4*1024*1024];NSData *one=[NSMutableData dataWithLength:1];
 // Unknown content length is accepted; exactly 4 MiB is valid.
 __block TMFakeTask *task=[[TMFakeTask alloc]initWithID:11];__block BOOL ready=NO,main=NO;__block NSUInteger calls=0,received=0;TMHTTPTransaction *tx=[[TMHTTPTransaction alloc]initWithDone:^(NSData *b,NSHTTPURLResponse *r,NSError *e){calls++;main=NSThread.isMainThread;assert(!e&&r.statusCode==200);received=b.length;ready=YES;} cancel:^{task.cancelCount++;}];[delegate registerTransaction:tx forTask:(id)task];__block NSURLSessionResponseDisposition disp=NSURLSessionResponseCancel;[delegate URLSession:nil dataTask:(id)task didReceiveResponse:HTTPResponse() completionHandler:^(NSURLSessionResponseDisposition x){disp=x;}];assert(disp==NSURLSessionResponseAllow);assert(HTTPResponse().expectedContentLength<=0);[delegate URLSession:nil dataTask:(id)task didReceiveData:fourMB];assert(tx.bufferedLength==4*1024*1024);[delegate URLSession:nil task:(id)task didCompleteWithError:nil];PumpMainUntil(&ready);assert(main&&calls==1&&received==4*1024*1024&&task.cancelCount==0);
 // The first byte over the cap cancels before append; completion after cancel cannot call done twice.
 task=[[TMFakeTask alloc]initWithID:12];ready=NO;main=NO;calls=0;received=0;tx=[[TMHTTPTransaction alloc]initWithDone:^(NSData *b,NSHTTPURLResponse *r,NSError *e){calls++;main=NSThread.isMainThread;assert(e.code==NSURLErrorDataLengthExceedsMaximum&&b==nil);ready=YES;} cancel:^{task.cancelCount++;}];[delegate registerTransaction:tx forTask:(id)task];[delegate URLSession:nil dataTask:(id)task didReceiveResponse:HTTPResponse() completionHandler:^(NSURLSessionResponseDisposition x){assert(x==NSURLSessionResponseAllow);}];[delegate URLSession:nil dataTask:(id)task didReceiveData:fourMB];[delegate URLSession:nil dataTask:(id)task didReceiveData:one];[delegate URLSession:nil dataTask:(id)task didReceiveData:one];assert(tx.bufferedLength==4*1024*1024&&task.cancelCount==1);[delegate URLSession:nil task:(id)task didCompleteWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];PumpMainUntil(&ready);assert(main&&calls==1);
 // Declared oversized content is rejected before any body chunk is accepted.
 task=[[TMFakeTask alloc]initWithID:15];ready=NO;calls=0;tx=[[TMHTTPTransaction alloc]initWithDone:^(NSData *b,NSHTTPURLResponse *r,NSError *e){calls++;main=NSThread.isMainThread;assert(e.code==NSURLErrorDataLengthExceedsMaximum&&b==nil);ready=YES;} cancel:^{task.cancelCount++;}];[delegate registerTransaction:tx forTask:(id)task];NSHTTPURLResponse *largeHeader=[[NSHTTPURLResponse alloc]initWithURL:[NSURL URLWithString:@"https://example.invalid/large"] statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Length":@"4194305"}];[delegate URLSession:nil dataTask:(id)task didReceiveResponse:largeHeader completionHandler:^(NSURLSessionResponseDisposition x){assert(x==NSURLSessionResponseCancel);}];assert(task.cancelCount==1&&tx.bufferedLength==0);[delegate URLSession:nil task:(id)task didCompleteWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];PumpMainUntil(&ready);assert(main&&calls==1);
 // A terminal event arriving from a worker queue still completes only on main.
 ready=NO;main=NO;calls=0;tx=[[TMHTTPTransaction alloc]initWithDone:^(NSData *b,NSHTTPURLResponse *r,NSError *e){calls++;main=NSThread.isMainThread;assert(!e&&r.statusCode==200);ready=YES;} cancel:^{}];assert([tx acceptResponse:HTTPResponse()]);dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT,0),^{[tx finishWithError:nil];});PumpMainUntil(&ready);assert(main&&calls==1);
 // A non-HTTP response is canceled and completed exactly once.
 task=[[TMFakeTask alloc]initWithID:13];ready=NO;calls=0;tx=[[TMHTTPTransaction alloc]initWithDone:^(NSData *b,NSHTTPURLResponse *r,NSError *e){calls++;main=NSThread.isMainThread;assert(e.code==NSURLErrorBadServerResponse&&b==nil);ready=YES;} cancel:^{task.cancelCount++;}];[delegate registerTransaction:tx forTask:(id)task];NSURLResponse *nonHTTP=[[NSURLResponse alloc]initWithURL:[NSURL URLWithString:@"file:///tmp/x"] MIMEType:@"text/plain" expectedContentLength:NSURLResponseUnknownLength textEncodingName:nil];[delegate URLSession:nil dataTask:(id)task didReceiveResponse:nonHTTP completionHandler:^(NSURLSessionResponseDisposition x){assert(x==NSURLSessionResponseCancel);}];assert(task.cancelCount==1);[delegate URLSession:nil task:(id)task didCompleteWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];PumpMainUntil(&ready);assert(main&&calls==1);
 // Redirect refusal completes nil request; a later task completion is ignored.
 task=[[TMFakeTask alloc]initWithID:14];ready=NO;main=NO;calls=0;tx=[[TMHTTPTransaction alloc]initWithDone:^(NSData *b,NSHTTPURLResponse *r,NSError *e){calls++;main=NSThread.isMainThread;assert(e.code==NSURLErrorHTTPTooManyRedirects&&b==nil);ready=YES;} cancel:^{task.cancelCount++;}];[delegate registerTransaction:tx forTask:(id)task];__block BOOL nilRedirect=NO;[delegate URLSession:nil task:(id)task willPerformHTTPRedirection:HTTPResponse() newRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://elsewhere.invalid"]] completionHandler:^(NSURLRequest *r){nilRedirect=(r==nil);}];assert(nilRedirect&&task.cancelCount==1);[delegate URLSession:nil task:(id)task didCompleteWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];PumpMainUntil(&ready);assert(calls==1&&main);
}

static NSString *Fixture;static NSMutableArray *Seen;static NSInteger FakeStatus(NSString *p){if([p isEqual:@"/api/get"]){if([Fixture containsString:@"404"])return 404;if([Fixture containsString:@"plain_only"])return 200;if([Fixture containsString:@"instrumental"])return 200;return 200;}return 200;}
static NSData *BodyFor(NSString *p){NSString *n;if([p isEqual:@"/api/search"])n=@"lrclib_search.json";else n=Fixture;return [NSData dataWithContentsOfFile:[[[NSProcessInfo processInfo] arguments][1] stringByAppendingPathComponent:n]];}
static void Call(NSString *name,NSString *ident,NSString *expected,NSUInteger count){Fixture=name;Seen=[NSMutableArray new];TMHTTP fake=^(NSURLRequest *req,TMHTTPDone done){[Seen addObject:req];NSInteger st=FakeStatus(req.URL.path);done(BodyFor(req.URL.path),[[NSHTTPURLResponse alloc] initWithURL:req.URL statusCode:st HTTPVersion:@"HTTP/1.1" headerFields:nil],nil);};TMLyrics *lyrics=[[TMLyrics alloc]initWithHTTP:fake];__block BOOL ready=NO;[lyrics lyricsForID:ident title:@"Song" artist:@"Artist" album:@"Album private" durationMs:213573 done:^(NSArray *rows,NSString *kind,BOOL failed){assert(!failed);assert([kind isEqual:expected]);if([expected isEqual:@"synced"]){assert(rows.count==([name isEqual:@"lrclib_get_hit.json"]?2:1));assert([rows[0][@"ms"] unsignedIntegerValue]==([name isEqual:@"lrclib_get_hit.json"]?18800:1000));}ready=YES;}];NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:60];while(!ready&&[limit timeIntervalSinceNow]>0)[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.01]];assert(ready);assert(Seen.count==count);for(NSURLRequest *r in Seen){assert([r valueForHTTPHeaderField:@"User-Agent"]!=nil);if([r.URL.path isEqual:@"/api/get"]){NSURLComponents *c=[NSURLComponents componentsWithURL:r.URL resolvingAgainstBaseURL:NO];for(NSURLQueryItem *q in c.queryItems)assert(![q.name isEqual:@"album_name"]);}}}
static NSDictionary *FormDecodeURL(NSURL *url){NSURLComponents *c=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];NSMutableDictionary *out=[NSMutableDictionary new];for(NSString *pair in [c.percentEncodedQuery componentsSeparatedByString:@"&"]){NSRange eq=[pair rangeOfString:@"="];if(eq.location==NSNotFound)return nil;NSString *k=[[pair substringToIndex:eq.location] stringByRemovingPercentEncoding];NSString *raw=[pair substringFromIndex:eq.location+1];raw=[raw stringByReplacingOccurrencesOfString:@"+" withString:@" "];NSString *v=[raw stringByRemovingPercentEncoding];if(!k||!v)return nil;NSMutableArray *values=out[k]?:[NSMutableArray new];[values addObject:v];out[k]=values;}return out;}
static BOOL QueryMatches(NSURL *url,NSDictionary *expected,NSSet *allowed){NSDictionary *decoded=FormDecodeURL(url);if(decoded.count!=expected.count||![[NSSet setWithArray:decoded.allKeys] isEqual:allowed])return NO;for(NSString *key in expected){NSArray *values=decoded[key];if(values.count!=1||![values[0] isEqual:expected[key]])return NO;}return YES;}
static BOOL TestURLRoundTrip(void){NSString *title=@"A+B & C=%#曲",*artist=@"C++ / D=E & 20% 歌手";NSSet *getKeys=[NSSet setWithArray:@[@"track_name",@"artist_name",@"duration"]],*searchKeys=[NSSet setWithArray:@[@"track_name",@"artist_name"]];NSURL *get=TMLRCLIBGetURL(title,artist,@"PRIVATE album+field",180000),*search=TMLRCLIBSearchURL(title,artist);BOOL getOK=QueryMatches(get,@{@"track_name":title,@"artist_name":artist,@"duration":@"180"},getKeys),searchOK=QueryMatches(search,@{@"track_name":title,@"artist_name":artist},searchKeys);if(!getOK||!searchOK){fprintf(stderr,"URL form roundtrip RED get=%d search=%d\n",getOK,searchOK);return NO;}__block NSMutableArray<NSURLRequest *> *requests=[NSMutableArray new];TMLyrics *lyrics=[[TMLyrics alloc]initWithHTTP:^(NSURLRequest *request,TMHTTPDone done){[requests addObject:request];if([request.URL.path isEqual:@"/api/get"])done(nil,[[NSHTTPURLResponse alloc]initWithURL:request.URL statusCode:404 HTTPVersion:@"HTTP/1.1" headerFields:nil],nil);else done([@"[]" dataUsingEncoding:NSUTF8StringEncoding],[[NSHTTPURLResponse alloc]initWithURL:request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil],nil);}];__block BOOL finished=NO;[lyrics lyricsForID:@"url-roundtrip-unique" title:title artist:artist album:@"PRIVATE album+field" durationMs:180000 done:^(NSArray *rows,NSString *kind,BOOL failed){if(failed||![kind isEqual:@"none"]||rows.count)finished=NO;else finished=YES;}];// The third request is the same search with plainer names (the first artist alone); the two before it have the published names.
if(!finished||requests.count!=3||!QueryMatches(requests[2].URL,@{@"track_name":title,@"artist_name":@"C++"},searchKeys))return NO;[requests removeLastObject];for(NSURLRequest *r in requests){if([r valueForHTTPHeaderField:@"Authorization"]||[r valueForHTTPHeaderField:@"Cookie"])return NO;if(![[r valueForHTTPHeaderField:@"User-Agent"] isEqual:@"TurboIO-ios107/1.0"])return NO;NSSet *keys=[r.URL.path isEqual:@"/api/get"]?getKeys:searchKeys;if(![r.URL.path isEqual:@"/api/get"]&&![r.URL.path isEqual:@"/api/search"])return NO;if(!QueryMatches(r.URL,[r.URL.path isEqual:@"/api/get"]?@{@"track_name":title,@"artist_name":artist,@"duration":@"180"}:@{@"track_name":title,@"artist_name":artist},keys))return NO;if(![[FormDecodeURL(r.URL)[@"track_name"] firstObject] isEqual:title]||![[FormDecodeURL(r.URL)[@"artist_name"] firstObject] isEqual:artist])return NO;if([r.URL.path isEqual:@"/api/get"]&&[FormDecodeURL(r.URL)[@"album_name"] count])return NO;}puts("URL form roundtrip PASS");return YES;}

int main(int argc,const char **argv){@autoreleasepool{if(!TestURLRoundTrip())return 2;TestBoundedHTTPDelegate();assert(argc==2);NSString *root=[NSString stringWithUTF8String:argv[1]];NSURL *u=TMLRCLIBGetURL(@"Song",@"Artist",@"nonempty privacy value",213573);NSURLComponents *c=[NSURLComponents componentsWithURL:u resolvingAgainstBaseURL:NO];BOOL duration=NO;for(NSURLQueryItem *q in c.queryItems){if([q.name isEqual:@"duration"]){duration=[q.value isEqual:@"214"];assert(q.value!=nil);}assert(![q.name isEqual:@"album_name"]);}assert(duration);c=[NSURLComponents componentsWithURL:TMLRCLIBGetURL(@"Song",@"Artist",@"",213573) resolvingAgainstBaseURL:NO];for(NSURLQueryItem *q in c.queryItems)assert(![q.name isEqual:@"album_name"]);
// Malformed LRCLIB JSON must be ignored without selector exceptions or false duration matches.
NSData *badInstrumental=[@"{\"instrumental\":null}" dataUsingEncoding:NSUTF8StringEncoding];assert([TMLRCLIBRows(badInstrumental,200,1000)[@"kind"] isEqual:@"none"]);
NSData *emptyInstrumental=[@"{}" dataUsingEncoding:NSUTF8StringEncoding];assert([TMLRCLIBRows(emptyInstrumental,200,1000)[@"kind"] isEqual:@"none"]);
NSData *wrongInstrumental=[@"{\"instrumental\":{}}" dataUsingEncoding:NSUTF8StringEncoding];assert([TMLRCLIBRows(wrongInstrumental,200,1000)[@"kind"] isEqual:@"none"]);
NSData *missingDuration=[@"[{\"syncedLyrics\":\"[00:01.00]line\"}]" dataUsingEncoding:NSUTF8StringEncoding];assert([TMLRCLIBRows(missingDuration,200,1000)[@"kind"] isEqual:@"none"]);
NSData *nullDuration=[@"[{\"duration\":null,\"syncedLyrics\":\"[00:01.00]line\"}]" dataUsingEncoding:NSUTF8StringEncoding];assert([TMLRCLIBRows(nullDuration,200,1000)[@"kind"] isEqual:@"none"]);
NSData *wrongDuration=[@"[{\"duration\":{},\"syncedLyrics\":\"[00:01.00]line\"}]" dataUsingEncoding:NSUTF8StringEncoding];assert([TMLRCLIBRows(wrongDuration,200,1000)[@"kind"] isEqual:@"none"]);
NSData *stringDuration=[@"[{\"duration\":\"1\",\"syncedLyrics\":\"[00:01.00]line\"}]" dataUsingEncoding:NSUTF8StringEncoding];assert([TMLRCLIBRows(stringDuration,200,1000)[@"kind"] isEqual:@"none"]);
// The file's own offset: plus makes the lines come earlier, minus later, never before 0.
NSArray *parsed=TMParseLRC(@"[offset:+500]\n[00:01.00][00:02.00]two stamps");assert(parsed.count==2&&[parsed[0][@"ms"] integerValue]==500&&[parsed[1][@"ms"] integerValue]==1500);
parsed=TMParseLRC(@"[offset: -250 ]\n[00:01.00]one");assert(parsed.count==1&&[parsed[0][@"ms"] integerValue]==1250);
parsed=TMParseLRC(@"[offset:3000]\n[00:01.00]one");assert(parsed.count==1&&[parsed[0][@"ms"] integerValue]==0);
// Two lines of one time are one row, in the file's order, unless they are the same or too long for the lens together. Lines that an
// offset moves to 0 had different times and stay apart. A time before each word is not shown.
parsed=TMParseLRC(@"[00:05.00]original\n[00:05.00]translation\n[00:09.00]same\n[00:09.00]same\n[00:01.00]first");
assert(parsed.count==3&&[parsed[0][@"text"] isEqual:@"first"]&&[parsed[1][@"text"] isEqual:@"original / translation"]&&[parsed[1][@"ms"] integerValue]==5000&&[parsed[2][@"text"] isEqual:@"same"]);
{NSString *long1=[@"" stringByPaddingToLength:130 withString:@"a" startingAtIndex:0],*long2=[@"" stringByPaddingToLength:130 withString:@"b" startingAtIndex:0];
 parsed=TMParseLRC([NSString stringWithFormat:@"[00:05.00]%@\n[00:05.00]%@",long1,long2]);assert(parsed.count==1&&[parsed[0][@"text"] isEqual:long1]);}
parsed=TMParseLRC(@"[offset:9000]\n[00:01.00]one\n[00:02.00]two");assert(parsed.count==2&&[parsed[0][@"ms"] integerValue]==0&&[parsed[1][@"ms"] integerValue]==0&&[parsed[1][@"text"] isEqual:@"two"]);
parsed=TMParseLRC(@"[00:01.00]<00:01.00>word <00:01.50>by <00:02.00>word");assert(parsed.count==1&&[parsed[0][@"text"] isEqual:@"word by word"]);
// A time without words ends the line before it: an ellipsis for a pause of 5 s and more and after the last line, nothing for a shorter
// one, before the first line, or beside a line of the same time. A file of nothing but such times has no lyrics.
parsed=TMParseLRC(@"[00:00.00]\n[00:01.00]one\n[00:03.00]\n[00:04.00]two\n[00:06.00] \n[00:11.00]three\n[00:11.00]\n[00:15.00]");
assert([[parsed valueForKey:@"text"] isEqual:(@[@"one",@"two",@"…",@"three",@"…"])]&&[[parsed valueForKey:@"ms"] isEqual:(@[@1000,@4000,@6000,@11000,@15000])]);
assert(!TMParseLRC(@"[00:01.00]\n[00:09.00]").count);
Call(@"lrclib_get_hit.json",@"hit",@"synced",1);
Fixture=@"lrclib_get_instrumental.json"; // separate fake for instrumental shape
Call(@"lrclib_get_instrumental.json",@"inst",@"instrumental",1);
Call(@"lrclib_get_plain_only.json",@"plain",@"synced",2);Call(@"lrclib_404.json",@"404",@"synced",2);
// Per-instance cache: same track id second lookup issues no further request.
Fixture=@"lrclib_get_hit.json";Seen=[NSMutableArray new];TMHTTP fake=^(NSURLRequest *r,TMHTTPDone d){[Seen addObject:r];d(BodyFor(r.URL.path),[[NSHTTPURLResponse alloc] initWithURL:r.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil],nil);};TMLyrics *l=[[TMLyrics alloc]initWithHTTP:fake];__block int calls=0;void(^done)(void)=^{[l lyricsForID:@"cached" title:@"t" artist:@"a" album:@"" durationMs:213000 done:^(NSArray *r,NSString *k,BOOL f){assert(!f&&[k isEqual:@"synced"]);calls++;}];};done();assert(calls==1);done();assert(calls==2&&Seen.count==1);
// HTTP errors are surfaced and not cached.
__block int failures=0;TMHTTP bad=^(NSURLRequest *r,TMHTTPDone d){failures++;d(nil,nil,[NSError errorWithDomain:NSURLErrorDomain code:-1009 userInfo:nil]);};l=[[TMLyrics alloc]initWithHTTP:bad];for(int i=0;i<2;i++){__block BOOL ready=NO;[l lyricsForID:@"fail" title:@"t" artist:@"a" album:@"" durationMs:1 done:^(NSArray *r,NSString *k,BOOL f){assert(f);ready=YES;}];assert(ready);}assert(failures==2);
// The names a second search tries: no release tags, the first artist, Chinese in the other script; nil when nothing is left to change.
{NSArray *(^names)(NSString *,NSString *)=^NSArray *(NSString *t,NSString *a){return TMLyricsPlainNames(t,a);};
 assert(!names(@"Morning Signal",@"Example Artist")&&!names(@"Morning Signal (Live)",@"Example Artist")&&!names(@"Morning Signal - Acoustic",@"")&&!names(@"(feat. Somebody)",@"A"));
 for(NSString *t in @[@"Morning Signal (feat. Guest)",@"Morning Signal - Remastered 2011",@"Morning Signal (2011 Remaster) [Explicit]",@"Morning Signal - From \"A Film\"",@"Morning Signal（feat. Guest）",@"Morning Signal (Official Video)",@"Morning Signal - Single Version"])
  assert([names(t,@"Example Artist") isEqual:(@[@"Morning Signal",@"Example Artist"])]);
 for(NSString *a in @[@"First One, Second",@"First One & Second",@"First One feat. Second",@"First One / Second",@"First One、Second",@"First One x Second"])
  assert([names(@"Morning Signal",a) isEqual:(@[@"Morning Signal",@"First One"])]);
 assert(!names(@"Morning Signal",@"AC&DC")&&!names(@"Morning Signal",@"Maxxx"));
 for(NSString *a in @[@"First X & Second",@"First X feat. Second",@"First X x Second",@"First X, Second"])   // the X is the name's own
  assert([names(@"Morning Signal",a) isEqual:(@[@"Morning Signal",@"First X"])]);
 assert([names(@"Morning Signal",@"First One X Second") isEqual:(@[@"Morning Signal",@"First One"])]);
 assert([names(@"後來",@"劉若英") isEqual:(@[@"后来",@"刘若英"])]&&[names(@"后来",@"刘若英") isEqual:(@[@"後來",@"劉若英"])]);
 assert(!names(@"桜の国",@"歌手"));   // Japanese: kanji stay
}
// Of a search's results: the title's own script first, and while the length is unknown only the same title.
{NSData *(^json)(NSArray *)=^NSData *(NSArray *a){return [NSJSONSerialization dataWithJSONObject:a options:0 error:nil];};
 NSString *(^text)(NSDictionary *)=^NSString *(NSDictionary *r){return [r[@"rows"] firstObject][@"text"];};
 NSDictionary *romaji=@{@"trackName":@"夜の信号",@"duration":@200,@"syncedLyrics":@"[00:01.00]yoru no"},*kana=@{@"trackName":@"夜の信号",@"duration":@201,@"syncedLyrics":@"[00:01.00]よるの"},
              *other=@{@"trackName":@"Morning Signal (Live)",@"duration":@300,@"syncedLyrics":@"[00:01.00]live"},*same=@{@"trackName":@"morning signal - 2011 Remaster",@"duration":@200,@"syncedLyrics":@"[00:01.00]same"};
 assert([text(TMLRCLIBRowsForTitle(json(@[romaji,kana]),200,200000,@"夜の信号")) isEqual:@"よるの"]);
 assert([text(TMLRCLIBRowsForTitle(json(@[romaji]),200,200000,@"夜の信号")) isEqual:@"yoru no"]);   // better than none
 assert([text(TMLRCLIBRowsForTitle(json(@[other,same]),200,0,@"Morning Signal")) isEqual:@"same"]);
 assert([TMLRCLIBRowsForTitle(json(@[other]),200,0,@"Morning Signal")[@"kind"] isEqual:@"none"]);
 assert([text(TMLRCLIBRows(json(@[other,same]),200,0)) isEqual:@"live"]);   // without the title: as before
}
// The lookup uses them: the third request, only with a known length and artist. What it finds must be the same song: the title, one of the
// artists and the length. Its failure leaves the answer "none", which is then not remembered.
{NSMutableArray<NSURL *> *asked=[NSMutableArray new];__block NSArray *third=@[];__block BOOL lost=NO;
 TMLyrics *m=[[TMLyrics alloc]initWithHTTP:^(NSURLRequest *r,TMHTTPDone d){[asked addObject:r.URL];BOOL plain=![r.URL.query containsString:@"feat"]&&[r.URL.path isEqual:@"/api/search"];
  if(plain&&lost){d(nil,nil,[NSError errorWithDomain:NSURLErrorDomain code:-1001 userInfo:nil]);return;}
  d([NSJSONSerialization dataWithJSONObject:plain?third:@[] options:0 error:nil],[[NSHTTPURLResponse alloc] initWithURL:r.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil],nil);}];
 NSDictionary *(^item)(id,id,id)=^NSDictionary *(id title,id artist,id seconds){return @{@"trackName":title,@"artistName":artist,@"duration":seconds,@"syncedLyrics":@"[00:01.00]found"};};
 __block NSString *kind;
 void(^look)(NSString *,NSString *,uint32_t)=^(NSString *ident,NSString *artist,uint32_t ms){[asked removeAllObjects];kind=nil;
  [m lyricsForID:ident title:@"Morning Signal (feat. Guest)" artist:artist album:@"" durationMs:ms done:^(NSArray *r,NSString *k,BOOL f){assert(!f);kind=k;}];};
 NSString *both=@"Example Artist, Second";unsigned n=0;
 for(NSArray *c in @[@[item(@"Morning Signal",@"Example Artist",@201),@YES],@[item(@"MORNING SIGNAL - 2011 Remaster",@"Second feat. Example artist",@200),@YES],
                     @[item(@"Morning Signal Story",@"Example Artist",@201),@NO],@[item(@"Morning Signal (Live)",@"Example Artist",@200),@NO],
                     @[item(@"Morning Signal",@"Example Artists",@200),@NO],@[item(@"Morning Signal",@"Somebody",@200),@NO],@[item(@"Morning Signal",@"Example Artist",@203),@NO],
                     @[item(NSNull.null,@"Example Artist",@200),@NO],@[item(@"Morning Signal",NSNull.null,@200),@NO],@[@{@"duration":@200,@"syncedLyrics":@"[00:01.00]found"},@NO]]){
  third=@[c[0]];look([NSString stringWithFormat:@"tagged %u",n++],both,200000);assert(asked.count==3&&[kind isEqual:[c[1] boolValue]?@"synced":@"none"]);
 }
 // An artist with an X of its own is found by the name, and so is the one behind it.
 for(NSArray *c in @[@[@"First X",@"First X feat. Second"],@[@"Second",@"First X feat. Second"],@[@"X Second",@"First feat. Somebody, X Second"]]){
  third=@[item(@"Morning Signal",c[0],@200)];look([@"x " stringByAppendingString:c[0]],c[1],200000);assert([kind isEqual:@"synced"]&&asked.count==3);
 }
 third=@[item(@"Morning Signal Story",both,@200),item(@"Morning Signal",@"Second",@199)];look(@"the second result",both,200000);assert([kind isEqual:@"synced"]&&asked.count==3);
 look(@"no length",both,0);assert([kind isEqual:@"none"]&&asked.count==2);
 look(@"no artist",@"",200000);assert([kind isEqual:@"none"]&&asked.count==1);   // without an artist there is no get request either
 lost=YES;look(@"lost",both,200000);assert([kind isEqual:@"none"]&&asked.count==3);
 lost=NO;look(@"lost",both,200000);assert([kind isEqual:@"synced"]&&asked.count==3);look(@"lost",both,200000);assert([kind isEqual:@"synced"]&&!asked.count);
 // A song without an artist: one search, by the title, so the result must have that title and not only the length.
 for(NSArray *c in @[@[item(@"Intro to Something",@"Somebody",@96),@NO],@[item(NSNull.null,@"Somebody",@95),@NO],@[item(@"INTRO",@"Somebody",@96),@YES],@[item(@"Intro",NSNull.null,@95),@YES]]){
  third=@[c[0]];[asked removeAllObjects];kind=nil;
  [m lyricsForID:[NSString stringWithFormat:@"intro %u",n++] title:@"Intro" artist:@"" album:@"" durationMs:95000 done:^(NSArray *r,NSString *k,BOOL f){assert(!f);kind=k;}];
  assert(asked.count==1&&[kind isEqual:[c[1] boolValue]?@"synced":@"none"]);
 }
 // Without a length too (a stream) nothing is asked: the result that fits here could be anybody's song.
 third=@[item(@"Intro",@"Somebody",@95)];[asked removeAllObjects];kind=nil;
 [m lyricsForID:@"stream" title:@"Intro" artist:@"" album:@"" durationMs:0 done:^(NSArray *r,NSString *k,BOOL f){assert(!f&&!r.count);kind=k;}];
 assert(!asked.count&&[kind isEqual:@"none"]);
 // Chinese names: the result may be in the other script.
 third=@[@{@"trackName":@"后来",@"artistName":@"刘若英",@"duration":@200,@"syncedLyrics":@"[00:01.00]后来"}];
 TMLyrics *zh=[[TMLyrics alloc]initWithHTTP:^(NSURLRequest *r,TMHTTPDone d){BOOL other=[r.URL.query.stringByRemovingPercentEncoding containsString:@"后来"];
  d([NSJSONSerialization dataWithJSONObject:other?third:@[] options:0 error:nil],[[NSHTTPURLResponse alloc] initWithURL:r.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil],nil);}];
 [zh lyricsForID:@"zh" title:@"後來" artist:@"劉若英" album:@"" durationMs:200000 done:^(NSArray *r,NSString *k,BOOL f){kind=f?nil:k;}];assert([kind isEqual:@"synced"]);
}
// A miss is remembered for an hour (get and search each once), then asked again. Uptime is the test's own from here on.
{__block double uptime=1000;__block unsigned asked=0,answered=0;
 method_setImplementation(class_getInstanceMethod([NSProcessInfo.processInfo class],@selector(systemUptime)),imp_implementationWithBlock(^NSTimeInterval(id info){return uptime;}));
 TMLyrics *m=[[TMLyrics alloc]initWithHTTP:^(NSURLRequest *r,TMHTTPDone d){asked++;BOOL get=[r.URL.path isEqual:@"/api/get"];d([@"[]" dataUsingEncoding:NSUTF8StringEncoding],[[NSHTTPURLResponse alloc] initWithURL:r.URL statusCode:get?404:200 HTTPVersion:@"HTTP/1.1" headerFields:nil],nil);}];
 void(^miss)(uint32_t)=^(uint32_t ms){[m lyricsForID:[NSString stringWithFormat:@"miss %u",ms] title:@"t" artist:@"a" album:@"" durationMs:ms done:^(NSArray *r,NSString *k,BOOL f){assert(!f&&!r.count&&[k isEqual:@"none"]);answered++;}];};
 miss(180000);assert(asked==2&&answered==1);uptime+=3599;miss(180000);assert(asked==2&&answered==2);uptime+=2;miss(180000);assert(asked==4&&answered==3);
 // Half an hour and longer is no song: answered at once, nothing asked.
 miss(30*60*1000);miss(90*60*1000);assert(asked==4&&answered==5);miss(30*60*1000-1);assert(asked==6&&answered==6);
}
puts("MusicLyricsTests PASS");}return 0;}
