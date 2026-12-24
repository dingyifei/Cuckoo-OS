/* The memory of known glasses (GlassesKnown.m, the real file): what creates an entry, which version it gets, what deletes it,
 * what is kept over a restart, and what a damaged value counts as. Its settings are in a temporary folder of this run alone,
 * never in the app's suite, and are removed at the end, also after a failed check. */
#import "GlassesKnown.h"
#include <stdio.h>
#include <stdlib.h>

static NSString *const A=@"pair-a",*const B=@"pair-b",*const V1=@"1.0.7.22",*const V2=@"1.0.6.11";
static NSString *Folder,*Suite;
static NSUserDefaults *Store;
static NSMutableArray<NSString *> *Changes;

static void Clean(void){[Store removePersistentDomainForName:Suite];[NSFileManager.defaultManager removeItemAtPath:Folder error:nil];}
static void Check(BOOL ok,const char *name){if(ok)return;fprintf(stderr,"glasses-known FAIL: %s\n",name);Clean();exit(1);}

static NSString *Hex(NSString *digit){return [@"" stringByPaddingToLength:64 withString:digit startingAtIndex:0];}
/* RayNeo starts again: the same settings, nothing else. */
static TIOGlassesKnown *Restart(void){
 Store=[[NSUserDefaults alloc]initWithSuiteName:Suite];TIOGlassesKnown *k=[[TIOGlassesKnown alloc]initWithDefaults:Store];
 Changes=[NSMutableArray new];k.changed=^(NSString *pair,BOOL known){[Changes addObject:[NSString stringWithFormat:@"%@ %@",pair,known?@"known":@"gone"]];};
 return k;
}
static TIOGlassesKnown *Fresh(void){[Store removeObjectForKey:@"known.v1"];return Restart();}
static void Tap(TIOGlassesKnown *k,NSString *pair){[k answered:pair build:Hex(@"a") tapped:YES linkSeen:YES];}
static NSDictionary *Stored(NSString *pair){return [Store dictionaryForKey:@"known.v1"][pair];}

static void Answers(void){
 TIOGlassesKnown *k=Fresh();
 Check(![k known:A]&&![k known:nil]&&![k known:@""],"nothing stored: no pair is known");
 [k answered:A build:Hex(@"a") tapped:NO linkSeen:YES];Check(![k known:A]&&!Changes.count,"an automatic answer creates no entry");
 [k answered:A build:@"abc" tapped:YES linkSeen:YES];[k answered:A build:Hex(@"g") tapped:YES linkSeen:YES];[k answered:A build:nil tapped:YES linkSeen:YES];
 Check(![k known:A],"a build code in a wrong form creates no entry");
 [k answered:A build:Hex(@"0") tapped:YES linkSeen:YES];Check(![k known:A]&&!Changes.count,"a tapped answer with a zero build creates no entry");
 Tap(k,A);Check([k known:A]&&[Changes isEqual:@[@"pair-a known"]],"a tapped answer creates the entry, before any version");
 Check([Stored(A)[@"build"]isEqual:Hex(@"a")]&&[Stored(A)[@"time"]isKindOfClass:NSDate.class]&&!Stored(A)[@"os"],"the entry holds build and time, and no version yet");
 [k answered:A build:Hex(@"b") tapped:NO linkSeen:YES];Check([k known:A]&&[Stored(A)[@"build"]isEqual:Hex(@"b")]&&Changes.count==1,"an automatic answer refreshes the entry without a change notice");
 [k answered:A build:Hex(@"0") tapped:NO linkSeen:YES];Check(![k known:A]&&[Changes.lastObject isEqual:@"pair-a gone"]&&Changes.count==2,"an automatic answer with a zero build deletes the entry");
 Tap(k,A);[k answered:A build:Hex(@"0") tapped:YES linkSeen:YES];Check(![k known:A],"a tapped answer with a zero build deletes the entry");
 NSString *longest=[@"" stringByPaddingToLength:200 withString:@"p" startingAtIndex:0],*over=[longest stringByAppendingString:@"p"];Tap(k,longest);Tap(k,over);
 Check([k known:longest]&&![k known:over]&&[Store dictionaryForKey:@"known.v1"].count==1,"a pair's name has at most 200 characters");
}
static void Versions(void){
 TIOGlassesKnown *k=Fresh();
 [k versionRead:V1 pair:A];Check(![k known:A]&&!Changes.count,"a version alone creates no entry");
 Tap(k,A);Check([Stored(A)[@"os"]isEqual:V1],"link events seen: the entry takes the noted version at once");
 [k versionRead:V1 pair:A];Check([k known:A],"the same version keeps the entry");
 [k versionRead:V2 pair:A];Check(![k known:A]&&[Changes.lastObject isEqual:@"pair-a gone"],"version, answer, another version: gone");

 k=Fresh();Tap(k,A);[k versionRead:V1 pair:A];Check([k known:A]&&[Stored(A)[@"os"]isEqual:V1],"answer before the first version: the entry takes the first one read");
 [k versionRead:V2 pair:A];Check(![k known:A],"answer, first version, another version: gone");

 k=Fresh();[k versionRead:V1 pair:A];[k linkLost:A];Tap(k,A);Check([k known:A]&&!Stored(A)[@"os"],"version, link drop, answer: the old version isn't taken");
 [k versionRead:V2 pair:A];Check([k known:A]&&[Stored(A)[@"os"]isEqual:V2],"version, link drop, answer: the next version read is taken");

 k=Fresh();[k versionRead:V1 pair:A];[k answered:A build:Hex(@"a") tapped:YES linkSeen:NO];Check([k known:A]&&!Stored(A)[@"os"],"no link events in this run: the noted version isn't taken");
 [k versionRead:V2 pair:A];Check([k known:A]&&[Stored(A)[@"os"]isEqual:V2],"no link events in this run: the next version read is taken");
 [k answered:A build:Hex(@"a") tapped:YES linkSeen:NO];Check([Stored(A)[@"os"]isEqual:V2],"the same build answers again: the entry keeps its version");
 [k answered:A build:Hex(@"b") tapped:YES linkSeen:NO];Check([k known:A]&&!Stored(A)[@"os"],"another build answers, no link events: the old version isn't kept");

 k=Fresh();[k versionRead:V1 pair:A];Tap(k,A);[k versionRead:V2 pair:A];[k answered:A build:Hex(@"a") tapped:NO linkSeen:YES];
 Check(![k known:A],"another version while an automatic question is open, then its answer: no entry");

 k=Fresh();[k versionRead:V1 pair:A];[k versionRead:V2 pair:B];
 Check([[k versionOf:A]isEqual:V1]&&[[k versionOf:B]isEqual:V2]&&[k.lastVersionPair isEqual:B],"each pair has its noted version, and the last pair read is known");
 [k linkLost:B];Check([[k versionOf:A]isEqual:V1]&&![k versionOf:B]&&[k.lastVersionPair isEqual:B],"a link drop forgets that pair's noted version only, not which pair was read last");
 [k linkLost:nil];Check(![k versionOf:A],"a disconnect without a pair forgets every noted version");
 [k versionRead:(id)@7 pair:A];[k versionRead:@"" pair:A];Check(![k versionOf:A]&&[k.lastVersionPair isEqual:B],"a version in a wrong form is no version");
}
static void Deletions(void){
 TIOGlassesKnown *k=Fresh();
 [k versionRead:V1 pair:A];Tap(k,A);[k linkLost:A];Check([k known:A],"a link drop keeps the entry");
 [k silent:A tapped:NO];Check([k known:A],"a missed automatic question keeps the entry");
 [k silent:A tapped:YES];Check(![k known:A]&&[Changes.lastObject isEqual:@"pair-a gone"],"a tapped question that ended silent deletes the entry");

 k=Fresh();Tap(k,A);Tap(k,B);Check([k known:A]&&[k known:B]&&[Stored(A)count]&&[Stored(B)count],"two pairs: one entry each");
 [k versionRead:V1 pair:A];[k versionRead:V2 pair:B];Check([k known:A]&&[k known:B],"two pairs: one pair's version doesn't touch the other's entry");
 [k forget:A];Check(![k known:A]&&[k known:B]&&[Changes.lastObject isEqual:@"pair-a gone"],"forget one pair: the other stays");
 NSUInteger n=Changes.count;[k forget:A];Check(Changes.count==n,"forget an unknown pair: no change notice");
 Tap(k,A);n=Changes.count;[k forgetAll];
 Check(![k known:A]&&![k known:B]&&Changes.count==n+2&&[Changes containsObject:@"pair-b gone"],"an install is authorized: every pair is forgotten, each with a notice");
 Check(![Store objectForKey:@"known.v1"],"an install is authorized: the whole key is deleted");
 k=Restart();Check(![k known:A]&&![k known:B],"an install is authorized: gone for a new reader too");
}
static void Kept(void){
 TIOGlassesKnown *k=Fresh();
 [k versionRead:V1 pair:A];Tap(k,A);Tap(k,B);k=Restart();
 Check([k known:A]&&[k known:B]&&![k versionOf:A]&&!k.lastVersionPair&&!k.startRefused,"a restart keeps the entries and nothing of the run");
 [k versionRead:V1 pair:B];Check([Stored(B)[@"os"]isEqual:V1],"an entry that waited over a restart takes the first version read");
 [k versionRead:V2 pair:A];Check(![k known:A]&&[k known:B],"another version after a restart deletes the entry");

 /* The stored form since C41, written out. A later build must read it: don't change it here, add a new key instead. */
 NSDictionary *c41=@{@"build":Hex(@"a"),@"time":[NSDate dateWithTimeIntervalSince1970:1797000000],@"os":V1};
 Fresh();[Store setObject:@{A:c41} forKey:@"known.v1"];k=Restart();Check([k known:A],"an entry written by C41 is known");
 [k versionRead:V1 pair:A];Check([k known:A]&&[Stored(A)isEqual:c41],"an entry written by C41 keeps its version");

 for(id damaged in @[@"text",@7,@[A],@{A:@"text"},@{A:@{}},@{A:@{@"build":Hex(@"a")}},@{A:@{@"build":@"abc",@"time":NSDate.date}},@{A:@{@"build":Hex(@"a"),@"time":@"now"}},@{A:@{@"build":Hex(@"a"),@"time":NSDate.date,@"os":@7}}]){
  Fresh();[Store setObject:damaged forKey:@"known.v1"];k=Restart();NSString *name=[NSString stringWithFormat:@"a damaged value counts as none: %@",damaged];
  Check(![k known:A],name.UTF8String);
  [k answered:A build:Hex(@"a") tapped:NO linkSeen:YES];[k versionRead:V1 pair:A];Check(![k known:A],[name stringByAppendingString:@" (then an automatic answer)"].UTF8String);
  Tap(k,A);Check([k known:A],[name stringByAppendingString:@" (then a tapped answer)"].UTF8String);
 }
 Fresh();[Store setObject:@{A:@"text",B:c41} forKey:@"known.v1"];k=Restart();Check(![k known:A]&&[k known:B],"a damaged entry doesn't spoil the other pair's");
}
int main(void){@autoreleasepool{
 Folder=[NSTemporaryDirectory()stringByAppendingPathComponent:[@"glasses-known." stringByAppendingString:NSUUID.UUID.UUIDString]];
 if(![NSFileManager.defaultManager createDirectoryAtPath:Folder withIntermediateDirectories:NO attributes:nil error:nil]){fputs("glasses-known FAIL: no temporary folder\n",stderr);return 1;}
 Suite=[Folder stringByAppendingPathComponent:@"io.turboio.test.glasses-known"];Store=[[NSUserDefaults alloc]initWithSuiteName:Suite];
 Answers();Versions();Deletions();Kept();Clean();
 puts("glasses-known PASS");
}return 0;}
