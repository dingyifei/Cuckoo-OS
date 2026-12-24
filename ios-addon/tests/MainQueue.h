// Runs what is on the main queue now, and what that puts there in turn. It ends when its own blocks have run, not after a fixed time: a
// wait of a millisecond is over before its first turn when the machine is busy.
#pragma once
#import <Foundation/Foundation.h>
static void Pump(void){for(int i=0;i<2;i++){__block BOOL ran=NO;dispatch_async(dispatch_get_main_queue(),^{ran=YES;});while(!ran)CFRunLoopRunInMode(kCFRunLoopDefaultMode,1,true);}}
