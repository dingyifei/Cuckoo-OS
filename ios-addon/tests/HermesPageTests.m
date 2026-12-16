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
static UITableViewController *Top(void){Settle();return (UITableViewController *)Nav.topViewController;}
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
 CHECK(!Switch(page,@"hermes-answer")&&[Says(page,@"hermes-answer") isEqual:@"Answer with Hermes|Needs address and key"]);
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

int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");Key=[@"" stringByPaddingToLength:40 withString:@"made-up_" startingAtIndex:0];
 NSString *suite=[NSString stringWithFormat:@"org.turboio.tests.hermes-page.%d",getpid()];Store=[[NSUserDefaults alloc]initWithSuiteName:suite];
 NotSetUp();Connect();Removing();Conversation();
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:suite];
 printf("hermes-page: PASS, %u checks\n",Checks);
}return 0;}
