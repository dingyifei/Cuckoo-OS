// The pages of Hermes (HermesUI.m) with the real UIKit (Mac Catalyst) and the real client, driven as a finger would: rows,
// switches, Save and the buttons. The assistant is the host below, Hermes' server the stand-in, the sheets only write down
// what they were asked to show.
#import <UIKit/UIKit.h>
#import "HermesUI.h"
#import "TIOKit.h"
#import "TIOLanguage.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- The sheets
static NSString *Told,*Asked,*Help;static dispatch_block_t Yes;
void TIONotice(UIViewController *from,NSString *title,NSString *message){(void)from;Told=[NSString stringWithFormat:@"%@|%@",title,message];}
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){(void)from;(void)destructive;Asked=[NSString stringWithFormat:@"%@|%@|%@",title,message,action];Yes=[confirmed copy];}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;Help=[NSString stringWithFormat:@"%@|%@",title,body];}

// ---- Hermes' server: each request waits in Requests until the test answers it
@interface Web:NSURLProtocol {@public NSData *body;}
@end
static NSMutableArray<Web *> *Requests;
@implementation Web
+ (BOOL)canInitWithRequest:(NSURLRequest *)r{(void)r;return YES;}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)r{return r;}
- (void)stopLoading{}
- (void)startLoading{
 NSInputStream *in=self.request.HTTPBodyStream;NSMutableData *all=[NSMutableData dataWithData:self.request.HTTPBody?:NSData.data];
 if(in){[in open];uint8_t b[4096];NSInteger n;while((n=[in read:b maxLength:sizeof b])>0)[all appendBytes:b length:(NSUInteger)n];[in close];}
 body=all;dispatch_async(dispatch_get_main_queue(),^{[Requests addObject:self];});
}
- (void)answer:(NSInteger)status json:(NSDictionary *)j{
 [self.client URLProtocol:self didReceiveResponse:[[NSHTTPURLResponse alloc]initWithURL:self.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:@{}] cacheStoragePolicy:NSURLCacheStorageNotAllowed];
 [self.client URLProtocol:self didLoadData:[NSJSONSerialization dataWithJSONObject:j options:0 error:nil]];[self.client URLProtocolDidFinishLoading:self];
}
@end
@interface TestClient:TIOHermesClient @end
@implementation TestClient
- (NSURLSessionConfiguration *)configuration{NSURLSessionConfiguration *c=NSURLSessionConfiguration.ephemeralSessionConfiguration;c.protocolClasses=@[Web.class];return c;}
@end
static void Settle(void){for(int i=0;i<12;i++)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];}
static Web *Next(NSUInteger count){for(NSDate *start=NSDate.date;Requests.count<count;){CHECK(-start.timeIntervalSinceNow<20);Settle();}CHECK(Requests.count==count);return Requests.lastObject;}

// ---- The assistant
static NSString *const Own=@"https://hermes.example/p/glasses";static NSString *Key,*Address;
static NSMutableDictionary<NSString *,NSString *> *Keys;static NSUserDefaults *Store;static BOOL Chosen,Stuck;static TIOHermesHost *Host;
static double Now=1000;static NSMutableArray<NSArray *> *Timers;
static void Pass(double seconds){
 for(double end=Now+seconds;;){
  NSArray *next=nil;for(NSArray *t in Timers)if([t[0] doubleValue]<=end&&(!next||[t[0] doubleValue]<[next[0] doubleValue]))next=t;
  if(!next){Now=end;return;}
  [Timers removeObjectIdenticalTo:next];Now=MAX(Now,[next[0] doubleValue]);((dispatch_block_t)next[1])();Settle();
 }
}
static void Fresh(BOOL saved){
 for(NSString *k in @[@"hermesRuns",@"hermesConversation"])[Store removeObjectForKey:k];
 Requests=[NSMutableArray new];Timers=[NSMutableArray new];Keys=[NSMutableDictionary new];Address=saved?Own:nil;if(saved)Keys[Own]=Key;Chosen=Stuck=NO;Told=Asked=Help=nil;Yes=nil;
 Host=[TIOHermesHost new];Host.address=^{return Address?TIOHermesBase(Address):nil;};Host.key=^(NSURL *base){return Keys[base.absoluteString]?:@"";};
 Host.client=[[TestClient alloc]initWithStore:Store address:^{return Address?TIOHermesBase(Address):nil;} key:^(NSURL *base){return Keys[base.absoluteString];}];
 Host.client.clock=^{return Now;};Host.client.after=^(double s,dispatch_block_t work){[Timers addObject:@[@(Now+s),[work copy]]];};
 Host.save=^NSDictionary *(NSString *address,NSString *key){if(Stuck)return @{@"key":@"kept"};Address=TIOHermesBase(address).absoluteString;if(key.length)Keys[Address]=key;return nil;};
 Host.remove=^BOOL{if(Stuck)return NO;[Keys removeAllObjects];Address=nil;Chosen=NO;return YES;};Host.chosen=^BOOL{return Chosen;};Host.choose=^(BOOL on){Chosen=on;};
}

// ---- The pages, through the table's data source and delegate
static UINavigationController *Nav;
static UITableViewController *Top(void){   // without a window nothing appears by itself
 Settle();UIViewController *page=Nav.topViewController;[page loadViewIfNeeded];[page beginAppearanceTransition:YES animated:NO];[page endAppearanceTransition];return (UITableViewController *)page;
}
static UITableViewController *Open(UIViewController *page){Nav=[[UINavigationController alloc]initWithRootViewController:page];Nav.view.frame=CGRectMake(0,0,400,900);[page loadViewIfNeeded];[page beginAppearanceTransition:YES animated:NO];[page endAppearanceTransition];return (UITableViewController *)page;}
static UITableViewController *Page(void){return Open(TIOHermesController(Host));}
static NSIndexPath *Find(UITableViewController *page,NSString *ident){
 UITableView *t=page.tableView;id<UITableViewDataSource> d=t.dataSource;
 for(NSInteger s=0;s<[d numberOfSectionsInTableView:t];s++)for(NSInteger r=0;r<[d tableView:t numberOfRowsInSection:s];r++){NSIndexPath *p=[NSIndexPath indexPathForRow:r inSection:s];if([[d tableView:t cellForRowAtIndexPath:p].accessibilityIdentifier isEqual:ident])return p;}
 return nil;
}
static UITableViewCell *Cell(UITableViewController *page,NSString *ident){NSIndexPath *p=Find(page,ident);return p?[page.tableView.dataSource tableView:page.tableView cellForRowAtIndexPath:p]:nil;}
// What VoiceOver reads: the title with what stands under it, then the value.
static NSString *Says(UITableViewController *page,NSString *ident){
 UITableViewCell *c=Cell(page,ident);if(!c)return nil;id e=c.accessibilityElements.firstObject?:c;NSString *label=[e accessibilityLabel]?:c.textLabel.text,*value=[e accessibilityValue];
 return value.length?[NSString stringWithFormat:@"%@|%@",label,value]:label;
}
static void Tap(UITableViewController *page,NSString *ident){NSIndexPath *p=Find(page,ident);CHECK(p);[page.tableView.delegate tableView:page.tableView didSelectRowAtIndexPath:p];}
static UISwitch *Switch(UITableViewController *page,NSString *ident){static UITableViewCell *kept;kept=Cell(page,ident);UISwitch *s=(UISwitch *)kept.accessoryView;return [s isKindOfClass:UISwitch.class]?s:nil;}
// There is no UIApplication here, and only that sends a target its action.
static void Flip(UISwitch *s,BOOL on){CHECK(s);s.on=on;for(id target in s.allTargets)for(NSString *name in [s actionsForTarget:target forControlEvent:UIControlEventValueChanged]){SEL action=NSSelectorFromString(name);((void(*)(id,SEL,id))[target methodForSelector:action])(target,action,s);}}
static NSString *T(NSString *key){NSString *t=TIOText(key);CHECK(![t isEqual:key]);return t;}
static UIView *In(UIView *v,NSString *ident){if([v.accessibilityIdentifier isEqual:ident])return v;for(UIView *s in v.subviews){UIView *f=In(s,ident);if(f)return f;}return nil;}

static void NotSetUp(void){
 Fresh(NO);UITableViewController *page=Page();
 CHECK([page.title isEqual:@"Hermes"]&&[Says(page,@"hermes-connection") isEqual:@"Connection|Not set"]);
 CHECK([Help isEqual:([@"Hermes|" stringByAppendingString:T(@"hub.hermes.info")])]);
 CHECK(!Switch(page,@"hermes-answer")&&[Says(page,@"hermes-answer") isEqual:@"Answer with Hermes|Not set up"]);
 Keys[Own]=@"short";Address=Own;CHECK(!Switch(Page(),@"hermes-answer"));   // an address alone is not enough
}

static void Connect(void){
 Fresh(NO);UITableViewController *page=Page();Tap(page,@"hermes-connection");TIOKitFormController *form=(TIOKitFormController *)Top();CHECK([form isKindOfClass:TIOKitFormController.class]);[form loadViewIfNeeded];
 CHECK([form.title isEqual:@"Connection"]&&!form.navigationItem.rightBarButtonItem.enabled);
 Tap(form,@"kit-form-destructive-1");CHECK(!Asked);   // nothing to remove
 UIView *footer=[form.tableView.delegate tableView:form.tableView viewForFooterInSection:0];UIButton *test=(UIButton *)In(footer,@"kit-form-action-0");UILabel *result=(UILabel *)In(footer,@"kit-form-result-0");CHECK([test isKindOfClass:UIButton.class]&&result);
 void (^type)(NSString *,NSString *)=^(NSString *key,NSString *text){[form.model setText:text forKey:key];[form reloadForm];};
 void (^press)(void)=^{[test sendActionsForControlEvents:UIControlEventTouchUpInside];Settle();};
 NSString *(^line)(void)=^{return result.accessibilityLabel?:result.text;};
 // Nothing is asked before there is something to ask with.
 press();CHECK([line() containsString:T(@"hub.hermes.address.error")]);type(@"address",Own);press();CHECK([line() containsString:T(@"hub.hermes.key.missing")]);
 type(@"key",@"short");CHECK([[form.model errorForKey:@"key"] isEqual:T(@"hub.hermes.key.error")]&&!form.navigationItem.rightBarButtonItem.enabled);press();CHECK(!Requests.count);
 type(@"key",Key);press();Web *asked=Next(1);CHECK([asked.request.URL.absoluteString isEqual:[Own stringByAppendingString:@"/v1/capabilities"]]&&[[asked.request valueForHTTPHeaderField:@"Authorization"] isEqual:[@"Bearer " stringByAppendingString:Key]]);
 [asked answer:200 json:@{@"run_submission":@YES,@"run_events_sse":@YES,@"run_stop":@YES,@"runs_idempotency":@{@"supported":@YES}}];Settle();CHECK([line() containsString:@"Replied in"]);
 press();[Next(2) answer:401 json:@{}];Settle();CHECK([line() containsString:T(@"hermes.problem.token")]&&!Address);
 // A failed save keeps what was typed; a good one shows the address as stored and the key only as saved.
 UIBarButtonItem *save=form.navigationItem.rightBarButtonItem;CHECK(save.enabled);void (^tapSave)(void)=^{((void(*)(id,SEL))[save.target methodForSelector:save.action])(save.target,save.action);Settle();};
 Stuck=YES;tapSave();CHECK(form.model.failed&&[[form.model textForKey:@"key"] isEqual:Key]&&!Address);Stuck=NO;
 type(@"address",[Own stringByAppendingString:@"/ "]);tapSave();CHECK([Address isEqual:Own]&&[Keys[Own] isEqual:Key]&&[[form.model textForKey:@"address"] isEqual:Own]&&![form.model textForKey:@"key"].length&&[form.model fieldForKey:@"key"].saved);
 // The saved key is used for the test of its own address and for no other.
 press();[Next(3) answer:502 json:@{}];Settle();CHECK([line() containsString:T(@"hermes.problem.down")]);type(@"address",@"https://other.example");press();CHECK(Requests.count==3&&[line() containsString:T(@"hub.hermes.key.missing")]);
 // Back on the page it can be chosen.
 [Nav popViewControllerAnimated:NO];page=Page();CHECK([Says(page,@"hermes-connection") isEqual:@"Connection|hermes.example"]);UISwitch *answer=Switch(page,@"hermes-answer");CHECK(answer&&!answer.on);Flip(answer,YES);CHECK(Chosen&&Switch(Page(),@"hermes-answer").on);
}

static void Removing(void){
 Fresh(YES);Tap(Page(),@"hermes-connection");TIOKitFormController *form=(TIOKitFormController *)Top();[form loadViewIfNeeded];CHECK([[form.model textForKey:@"address"] isEqual:Own]&&![form.model textForKey:@"key"].length);
 Tap(form,@"kit-form-destructive-1");CHECK([Asked isEqual:([NSString stringWithFormat:@"%@|%@|%@",T(@"hub.hermes.remove.title"),T(@"hub.hermes.remove.message"),T(@"hub.form.remove")])]&&Address);
 Chosen=YES;Tap(form,@"kit-form-destructive-1");CHECK([Asked containsString:T(@"hub.hermes.remove.messageAnswer")]);
 Stuck=YES;Yes();CHECK([Told containsString:T(@"hub.api.remove.failed")]&&Address&&[[form.model textForKey:@"address"] isEqual:Own]);
 Stuck=NO;Told=nil;Yes();CHECK(!Told&&!Address&&!Keys.count&&![form.model textForKey:@"address"].length&&![form.model fieldForKey:@"key"].saved);
}

static void Conversation(void){
 Fresh(YES);[Store setObject:@"glasses-x" forKey:@"hermesConversation"];Tap(Page(),@"hermes-new");
 CHECK(![Store stringForKey:@"hermesConversation"]&&[Told isEqual:([NSString stringWithFormat:@"%@|%@",T(@"hub.hermes.new"),T(@"hub.hermes.new.message")])]);
}

// ---- Tasks
static NSString *const Run=@"run_0123456789abcdef0123456789abcdef";
static void Stream(Web *w,NSDictionary *event){
 [w.client URLProtocol:w didReceiveResponse:[[NSHTTPURLResponse alloc]initWithURL:w.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"text/event-stream"}] cacheStoragePolicy:NSURLCacheStorageNotAllowed];
 if(!event)return;
 NSMutableDictionary *j=[@{@"run_id":Run,@"seq":@0} mutableCopy];[j addEntriesFromDictionary:event];NSMutableData *d=[[@"data: " dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];[d appendData:[NSJSONSerialization dataWithJSONObject:j options:0 error:nil]];[d appendBytes:"\n\n" length:2];
 [w.client URLProtocol:w didLoadData:d];Settle();
}
static TIOHermesTask *Ask(NSString *question,NSDictionary *event){
 NSUInteger n=Requests.count;TIOHermesTask *t=[Host.client ask:question update:^(TIOHermesTask *task,unsigned show,TIOHermesProblem p){(void)task;(void)show;(void)p;}];CHECK(t);
 [Next(n+1) answer:202 json:@{@"run_id":Run}];Stream(Next(n+2),event);return t;
}
static Web *Poll(void){NSUInteger n=Requests.count;for(int i=0;i<70&&Requests.count==n;i++)Pass(1);return Next(n+1);}
static NSString *Footers(UITableViewController *page){NSMutableString *all=[NSMutableString new];for(NSInteger s=0;s<[page.tableView.dataSource numberOfSectionsInTableView:page.tableView];s++)[all appendFormat:@"%@|",[page.tableView.dataSource tableView:page.tableView titleForFooterInSection:s]?:@""];return all;}
static BOOL Posts(Web *w,NSString *part){return [w.request.HTTPMethod isEqual:@"POST"]&&[w.request.URL.path hasSuffix:[NSString stringWithFormat:@"/%@/%@",Run,part]];}

// A long task: on Home and on the page, its state, Stop after a question.
static void Running(void){
 Fresh(YES);UIViewController *home=[UIViewController new];CHECK(!TIOHermesStrips(Host.client,home,^{}).count&&!Find(Page(),@"hermes-task-0"));
 TIOHermesTask *t=Ask(@"Look through my mail",nil);CHECK(!TIOHermesStrips(Host.client,home,^{}).count);   // still an open answer on the glasses
 Pass(25);CHECK(t.phase==TIOHermesAway);Open(home);NSArray<TIOKitRunningItem *> *strips=TIOHermesStrips(Host.client,home,^{});
 CHECK(strips.count==1&&[strips[0].title isEqual:@"Hermes"]&&[strips[0].detail isEqual:([NSString stringWithFormat:@"%@ · Look through my mail",T(@"hermes.working")])]&&strips[0].end&&[strips[0].identifier isEqual:@"hub-running-hermes-0"]);
 strips[0].open();UITableViewController *page=Top();CHECK([Says(page,@"hermes-question") isEqual:@"Look through my mail"]&&[Says(page,@"hermes-state") isEqual:([NSString stringWithFormat:@"Status|%@",T(@"hermes.working")])]&&!Find(page,@"hermes-allow")&&!Find(page,@"hermes-text"));
 page=Page();CHECK([Says(page,@"hermes-task-0") containsString:@"Look through my mail"]&&[Says(page,@"hermes-task-0") containsString:T(@"hermes.working")]);Tap(page,@"hermes-task-0");page=Top();
 NSUInteger n=Requests.count;strips[0].end();CHECK([Asked isEqual:([NSString stringWithFormat:@"%@|%@|%@",T(@"hermes.stop.title"),T(@"hermes.stop.message"),T(@"hermes.stop")])]);Asked=nil;Settle();CHECK(Requests.count==n);
 Tap(page,@"hermes-stop");CHECK(Asked);Yes();Web *stop=Next(n+1);CHECK(Posts(stop,@"stop"));
 // The open page follows by itself: no second Stop, and no End on Home.
 CHECK([Says(page,@"hermes-state") containsString:T(@"hermes.stopping")]&&!Find(page,@"hermes-stop")&&!TIOHermesStrips(Host.client,home,^{})[0].end&&[TIOHermesStrips(Host.client,home,^{})[0].detail hasPrefix:T(@"hermes.stopping")]);
 [stop answer:200 json:@{}];Settle();CHECK([Says(page,@"hermes-state") containsString:T(@"hermes.state.stopped")]&&!TIOHermesStrips(Host.client,home,^{}).count&&!Find(Page(),@"hermes-answer-0"));
}

// Permission: what Hermes wants, both lines of it, and the two answers. The page says when one did not arrive or came too late.
static void Permission(void){
 NSDictionary *waits=@{@"event":@"approval.request",@"request_id":@"q1",@"command":@"send_mail",@"description":@"To Anna: I'm late"};
 Fresh(YES);UIViewController *home=[UIViewController new];TIOHermesTask *t=Ask(@"Write to Anna",waits);CHECK(t.phase==TIOHermesAway);Open(home);TIOKitRunningItem *strip=TIOHermesStrips(Host.client,home,^{})[0];CHECK([strip.detail hasPrefix:T(@"hermes.state.needsOK")]);strip.open();
 UITableViewController *page=Top();CHECK([Says(page,@"hermes-command") isEqual:@"send_mail"]&&[Says(page,@"hermes-detail") isEqual:@"To Anna: I'm late"]&&Find(page,@"hermes-allow")&&Find(page,@"hermes-deny")&&Find(page,@"hermes-stop"));
 NSUInteger n=Requests.count;Tap(page,@"hermes-allow");CHECK([Footers(page) containsString:T(@"kit.sending")]);Tap(page,@"hermes-allow");Tap(page,@"hermes-deny");   // once only
 Web *w=Next(n+1);Settle();CHECK(Requests.count==n+1&&Posts(w,@"approval")&&[[NSJSONSerialization JSONObjectWithData:w->body options:0 error:nil] isEqual:(@{@"choice":@"once",@"request_id":@"q1"})]);
 [w answer:503 json:@{}];Settle();CHECK([Footers(page) containsString:T(@"hermes.problem.down")]&&Find(page,@"hermes-allow"));
 Tap(page,@"hermes-allow");[Next(n+2) answer:200 json:@{}];Settle();CHECK(!Find(page,@"hermes-allow")&&!Find(page,@"hermes-command")&&[Says(page,@"hermes-state") containsString:T(@"hermes.working")]&&![Footers(page) containsString:T(@"hermes.problem.down")]);
 // The next one, without details; refused too late.
 [Poll() answer:200 json:@{@"run_id":Run,@"status":@"waiting_for_approval",@"approval":@{@"request_id":@"q2"}}];Settle();CHECK([Says(page,@"hermes-detail") isEqual:T(@"hermes.ok.noDetails")]&&!Find(page,@"hermes-command"));
 n=Requests.count;Tap(page,@"hermes-deny");w=Next(n+1);CHECK([[NSJSONSerialization JSONObjectWithData:w->body options:0 error:nil][@"choice"] isEqual:@"deny"]);[w answer:409 json:@{}];Settle();CHECK([Footers(page) containsString:T(@"hermes.ok.late")]&&!Find(page,@"hermes-deny"));
}

// The last answers: the start in the list, all of it on its page, and why one is missing.
static void Last(void){
 Fresh(YES);NSString *lots=[[@"" stringByPaddingToLength:899 withString:@"abcdefghi " startingAtIndex:0] stringByAppendingString:@"."];Ask(@"Tell me all",@{@"event":@"run.completed",@"output":lots});
 UITableViewController *page=Page();NSString *row=Says(page,@"hermes-answer-0");CHECK([row containsString:@"Tell me all"]&&[row containsString:@"…"]&&row.length<130);
 Tap(page,@"hermes-answer-0");UITableViewController *one=Top();CHECK([Says(one,@"hermes-text") isEqual:lots]&&!Find(one,@"hermes-state")&&!Find(one,@"hermes-problem"));
 Ask(@"Count to three",@{@"event":@"run.failed",@"output":@"One, two"});CHECK([Says(page,@"hermes-answer-0") containsString:@"Count to three"]&&[Says(page,@"hermes-answer-1") containsString:@"Tell me all"]);   // the list follows by itself
 Tap(page,@"hermes-answer-0");one=Top();CHECK([Says(one,@"hermes-text") isEqual:@"One, two"]&&[Says(one,@"hermes-problem") isEqual:T(@"hermes.problem.failed")]);
 // The row has the answer, its page also what Hermes said on the way there.
 Ask(@"Next train",@{@"event":@"message.delta",@"delta":@"I'll check your calendar first."});Pass(25);[Poll() answer:200 json:@{@"run_id":Run,@"status":@"completed",@"output":@"Take the 8:12."}];Settle();
 page=Page();CHECK([Says(page,@"hermes-answer-0") containsString:@"Take the 8:12."]&&![Says(page,@"hermes-answer-0") containsString:@"calendar"]);
 Tap(page,@"hermes-answer-0");CHECK([Says(Top(),@"hermes-text") isEqual:@"I'll check your calendar first.\nTake the 8:12."]);
 // After a restart of the app the question is gone; the time is not.
 Ask(@"Long",nil);Pass(25);TIOHermesClient *again=[[TestClient alloc]initWithStore:Store address:^{return TIOHermesBase(Own);} key:^(NSURL *base){(void)base;return Key;}];again.clock=Host.client.clock;again.after=Host.client.after;[again restore];
 NSString *detail=TIOHermesStrips(again,page,^{})[0].detail;CHECK([detail containsString:@"Task from "]&&![detail containsString:@"Long"]);
}

// Questions that wait: one strip for all of them, a list with the reason, and Delete after a question.
static void Unreachable(NSString *question){   // asked, and none of the four starts leaves
 NSUInteger n=Requests.count;[Host.client ask:question update:^(TIOHermesTask *t,unsigned s,TIOHermesProblem p){}];
 for(NSUInteger i=0;i<4;i++){Web *w=Next(n+i+1);[w.client URLProtocol:w didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];Settle();if(i<3)Pass(1<<i);}
}
static Web *Start(NSString *question){   // the last start of that question
 for(Web *w in Requests.reverseObjectEnumerator)if([w.request.URL.path hasSuffix:@"/v1/runs"]&&[[NSJSONSerialization JSONObjectWithData:w->body options:0 error:nil][@"input"] isEqual:question])return w;
 CHECK(!"asked");return nil;
}
static void Kept(void){
 NSURL *file=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"org.turboio.tests.hermes-page.%d.json",getpid()]]];
 Fresh(YES);Host.client.waitingFile=file;[Host.client restore];
 UIViewController *home=[UIViewController new];__block unsigned opened=0;dispatch_block_t list=^{opened++;};
 Unreachable(@"What's new?");TIOKitRunningItem *strip=TIOHermesStrips(Host.client,home,list)[0];CHECK(!strip.end&&[strip.detail isEqual:T(@"hermes.waiting.one")]);strip.open();CHECK(opened==1);
 Unreachable(@"Look through my mail");NSArray<TIOKitRunningItem *> *strips=TIOHermesStrips(Host.client,home,list);CHECK(strips.count==1&&[strips[0].detail isEqual:([NSString stringWithFormat:T(@"hermes.waiting.count"),2ul])]);
 // Opening the page sends them. While it is open it follows, also when only the reason changes.
 NSUInteger n=Requests.count;UITableViewController *page=Page();Next(n+2);CHECK([Says(page,@"hermes-waiting-0") containsString:@"What's new?"]&&[Says(page,@"hermes-waiting-0") containsString:T(@"hermes.problem.noConnection")]&&[Says(page,@"hermes-waiting-1") containsString:@"Look through my mail"]);
 [Start(@"What's new?") answer:401 json:@{}];[Start(@"Look through my mail") answer:503 json:@{}];Settle();CHECK([Says(page,@"hermes-waiting-0") containsString:T(@"hermes.problem.token")]&&[Says(page,@"hermes-waiting-1") containsString:T(@"hermes.problem.down")]);
 Tap(page,@"hermes-waiting-0");UITableViewController *one=Top();CHECK([Says(one,@"hermes-question") isEqual:@"What's new?"]&&[Says(one,@"hermes-state") containsString:T(@"hermes.waiting")]&&!Find(one,@"hermes-stop")&&[Footers(one) containsString:T(@"hermes.problem.token")]);
 Asked=nil;Tap(one,@"hermes-delete");CHECK([Asked containsString:T(@"hermes.delete.title")]&&Host.client.tasks.count==2);n=Requests.count;Yes();CHECK(Host.client.tasks.count==1&&Nav.topViewController!=one&&Requests.count==n);
 page=Page();CHECK([Says(page,@"hermes-waiting-0") containsString:@"Look through my mail"]&&!Find(page,@"hermes-waiting-1"));Next(n+1);
 // Hermes takes the question while the phone asks whether to delete it: its run is stopped.
 Tap(page,@"hermes-waiting-0");one=Top();Tap(one,@"hermes-delete");[Start(@"Look through my mail") answer:202 json:@{@"run_id":Run}];Settle();CHECK(Host.client.tasks[0].phase==TIOHermesAway);
 Yes();Web *stop=Next(n+2);CHECK(Posts(stop,@"stop")&&Nav.topViewController!=one);[stop answer:200 json:@{}];Settle();CHECK(!Host.client.tasks.count);
 // Hermes refuses it in that time: there is nothing left to stop, and the page stays to say so.
 Unreachable(@"Tell Anna");n=Requests.count;page=Page();Next(n+1);Tap(page,@"hermes-waiting-0");one=Top();Tap(one,@"hermes-delete");[Start(@"Tell Anna") answer:400 json:@{}];Settle();n=Requests.count;Yes();Settle();
 CHECK(Requests.count==n&&Nav.topViewController==one&&[Says(one,@"hermes-problem") isEqual:T(@"hermes.problem.rejected")]);
 Unreachable(@"Tell Anna");
 [Host.client forgetWaiting];CHECK(!TIOHermesStrips(Host.client,home,list).count&&!Find(Page(),@"hermes-waiting-0"));
}

int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");Key=[@"" stringByPaddingToLength:40 withString:@"made-up_" startingAtIndex:0];
 NSString *suite=[NSString stringWithFormat:@"org.turboio.tests.hermes-page.%d",getpid()];Store=[[NSUserDefaults alloc]initWithSuiteName:suite];
 NotSetUp();Connect();Removing();Conversation();Running();Permission();Last();Kept();
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:suite];
 printf("hermes-page: PASS, %u checks\n",Checks);
}return 0;}
