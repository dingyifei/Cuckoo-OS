// A clock of the test's own for code that waits with dispatch_after, so that no check depends on how fast the machine is. The test and the
// code are built with LATER_CLOCK (test.py), which sends both calls here; one test source includes this file. Time stands still until Pass().
#pragma once
#import <Foundation/Foundation.h>
#include <assert.h>
static double LaterNow=1;static NSMutableArray<NSArray *> *LaterWaiting;
dispatch_time_t dispatch_time(dispatch_time_t when,int64_t delta){assert(when==DISPATCH_TIME_NOW&&delta>=0);return (dispatch_time_t)(LaterNow*NSEC_PER_SEC+.5)+(uint64_t)delta;}
void dispatch_after(dispatch_time_t when,dispatch_queue_t queue,dispatch_block_t block){
 assert(queue==dispatch_get_main_queue());
 @synchronized(NSArray.class){if(!LaterWaiting)LaterWaiting=[NSMutableArray new];[LaterWaiting addObject:@[@(when),[block copy]]];}
}
/* What is on the main queue now runs. */
static void LaterDrain(void){for(int i=0;i<8;i++)CFRunLoopRunInMode(kCFRunLoopDefaultMode,0,true);}
/* The clock goes on by this much; what comes due runs at its time, in order. */
static void Pass(double seconds){
 double end=LaterNow+seconds;LaterDrain();
 for(;;){
  NSArray *next=nil;
  @synchronized(NSArray.class){
   for(NSArray *w in LaterWaiting)if([w[0] unsignedLongLongValue]<=(uint64_t)(end*NSEC_PER_SEC+.5)&&(!next||[w[0] compare:next[0]]==NSOrderedAscending))next=w;
   if(next)[LaterWaiting removeObjectIdenticalTo:next];
  }
  if(!next)break;
  LaterNow=MAX(LaterNow,[next[0] unsignedLongLongValue]/(double)NSEC_PER_SEC);((dispatch_block_t)next[1])();LaterDrain();
 }
 LaterNow=end;
}
