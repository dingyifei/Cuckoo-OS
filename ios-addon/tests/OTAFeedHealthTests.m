// The self-test of the local download source: one that fails is repeated by itself, one that fails again is counted for the page, and coming
// back to the app tests again. Never a new listener, an open window or a grant.
#import "ExperimentalOTAFeed.m"
#include <assert.h>
static int Silent(uint16_t port){   // a client that connects and sends nothing: the source waits 2 s for it
    int fd=socket(AF_INET,SOCK_STREAM,0);struct sockaddr_in a={0};a.sin_len=sizeof a;a.sin_family=AF_INET;a.sin_port=htons(port);a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    assert(fd>=0&&connect(fd,(struct sockaddr *)&a,sizeof a)==0);return fd;
}
static NSInteger Failures(void){return [TIOExperimentalOTAFeedStatus()[@"healthFailures"] integerValue];}
static BOOL Passed(void){return [TIOExperimentalOTAFeedStatus()[@"healthPassed"] boolValue];}
static BOOL Until(NSTimeInterval seconds,BOOL (^done)(void)){
    NSTimeInterval end=NSProcessInfo.processInfo.systemUptime+seconds;
    while(!done()){if(NSProcessInfo.processInfo.systemUptime>end)return NO;CFRunLoopRunInMode(kCFRunLoopDefaultMode,.02,false);}
    return YES;
}
int main(void){@autoreleasepool{
    TIOExperimentalOTAFeed *feed=SharedFeed=[TIOExperimentalOTAFeed new];BootstrapEligible=YES;
    assert([feed startOnPort:0 error:nil]);uint16_t port=feed.port;
    ScheduleHealthCheck();assert(Until(3,^BOOL{return Passed();})&&Failures()==0);
    // Busy for 4 s with two clients that say nothing: the test gives up after 2 s, and its repeat passes with nobody touching the phone.
    int a=Silent(port),b=Silent(port);ScheduleHealthCheck();
    assert(Until(4,^BOOL{return Failures()==1;})&&!Passed());
    if(!Until(12,^BOOL{return Passed();})){NSLog(@"FAIL: a failed self-test is not repeated");return 1;}
    assert(Failures()==0);close(a);close(b);
    // A listener that answers nobody: the repeat fails too, and that is the end of it. It still counts as running, and nothing replaces it.
    dispatch_source_t listener=[feed valueForKey:@"listener"];dispatch_suspend(listener);
    ScheduleHealthCheck();assert(Until(12,^BOOL{return Failures()==2;})&&!Passed());
    assert(!Until(HealthRepeatSeconds+3,^BOOL{return Failures()>2;}));
    // The app comes to the front while a test is still running: that one is taken for it, and its failure is followed by a repeat again.
    ScheduleHealthCheck();ScheduleHealthCheck();assert(Until(12,^BOOL{return Failures()==4;})&&!Passed());
    NSDictionary *s=TIOExperimentalOTAFeedStatus();
    assert([s[@"running"] boolValue]&&![s[@"armed"] boolValue]&&[s[@"port"] intValue]==port&&[s[@"startAttempts"] intValue]==0&&SharedFeed==feed&&[feed valueForKey:@"listener"]==listener);
    // It answers again: the next test passes and clears the count.
    dispatch_resume(listener);ScheduleHealthCheck();assert(Until(4,^BOOL{return Passed();})&&Failures()==0);
    [feed stop];ScheduleHealthCheck();assert(!Until(1,^BOOL{return Failures()>0;}));   // no listener: nothing to test
    NSLog(@"PASS: a failed self-test is repeated once, then counted; no new listener, no window; no glasses IO");
}return 0;}
