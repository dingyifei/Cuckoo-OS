// TIOScreenHold: one hold per feature, the screen stays on while any is left. argv: the ios-addon folder, whose sources must
// write UIApplication.idleTimerDisabled nowhere else.
#undef NDEBUG
#import "../TIOScreenHold.h"
#include <assert.h>
static BOOL Flag;
int main(int argc,char **argv){@autoreleasepool{
 assert(argc==2);NSString *root=@(argv[1]);NSMutableArray *other=[NSMutableArray new];
 for(NSString *f in [NSFileManager.defaultManager enumeratorAtPath:root]){
  if(![f.pathExtension isEqual:@"m"]||[f hasPrefix:@"build/"]||[f hasSuffix:@"Tests.m"]||[f.lastPathComponent isEqual:@"TIOScreenHold.m"])continue;
  NSString *s=[NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:f] encoding:NSUTF8StringEncoding error:nil];
  if([s rangeOfString:@"sharedApplication\\.idleTimerDisabled\\s*=[^=]|setIdleTimerDisabled:" options:NSRegularExpressionSearch].length)[other addObject:f];
 }
 if(other.count)fprintf(stderr,"these write the flag themselves: %s\n",[other componentsJoinedByString:@", "].UTF8String);
 assert(!other.count);
 TIOScreenHoldSetFlag(^BOOL{return Flag;},^(BOOL on){Flag=on;});
 // A battery log that ends during a copy leaves the copy its hold, and the other way round.
 TIOScreenHold(@"battery",YES);TIOScreenHold(@"copy",YES);assert(Flag);TIOScreenHold(@"battery",NO);assert(Flag&&TIOScreenHeld(@"copy")&&!TIOScreenHeld(@"battery"));TIOScreenHold(@"copy",NO);assert(!Flag);
 // Navigation that starts during a copy and ends after it leaves nothing on; one that goes on keeps it.
 TIOScreenHold(@"copy",YES);TIOScreenHold(@"navigation",YES);TIOScreenHold(@"copy",NO);assert(Flag);TIOScreenHold(@"navigation",NO);assert(!Flag);
 // A feature counts once, however often it takes or gives back its hold; giving back what it does not have changes nothing.
 TIOScreenHold(@"copy",YES);TIOScreenHold(@"copy",YES);TIOScreenHold(@"battery",NO);assert(Flag);TIOScreenHold(@"copy",NO);assert(!Flag);TIOScreenHold(@"copy",NO);assert(!Flag);
 // The RayNeo app's own value comes back, and a hold taken again sets a flag that was cleared meanwhile.
 Flag=YES;TIOScreenHold(@"copy",YES);TIOScreenHold(@"copy",NO);assert(Flag);TIOScreenHold(@"battery",NO);assert(Flag);
 Flag=NO;TIOScreenHold(@"copy",YES);Flag=NO;TIOScreenHold(@"copy",YES);assert(Flag);TIOScreenHold(@"copy",NO);assert(!Flag);
 puts("screen-hold: PASS");
}return 0;}
