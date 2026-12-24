/* The draft store (BoardDraft.h): one file for each pair of glasses that never names it, what a reading of the glasses does to an
 * unsent draft, and what a damaged file or a failed write leaves. */
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import "BoardDraft.h"
#include "board/tb_cfg.h"
#include <sys/stat.h>
#include <unistd.h>

static unsigned Checks;
#define CHECK(c,...) do{Checks++;if(!(c)){fprintf(stderr,"%s:%d: CHECK(%s) ",__FILE__,__LINE__,#c);fprintf(stderr,"" __VA_ARGS__);fprintf(stderr,"\n");exit(1);}}while(0)
static NSString *const PairA=@"AA:BB:CC:00:11:22",*const PairB=@"RayNeo-iO-7788";

/* The settings of this run alone, in a file beside the drafts: two runs at once must not meet, and nothing stays behind. */
static NSURL *Folder;static NSUserDefaults *Defaults;static NSString *Suite;
static void Tidy(void){@autoreleasepool{chmod(Folder.path.fileSystemRepresentation,0700);[Defaults removePersistentDomainForName:Suite];[NSFileManager.defaultManager removeItemAtPath:Suite.stringByDeletingLastPathComponent error:nil];}}
static NSFileManager *FM(void){return NSFileManager.defaultManager;}
static void Clean(void){
 chmod(Folder.path.fileSystemRepresentation,0700);[FM() removeItemAtURL:Folder error:nil];
 [Defaults removePersistentDomainForName:Suite];
}
static TIOBoardDraft *Store(void){return [[TIOBoardDraft alloc]initWithFolder:Folder defaults:Defaults];}
static NSArray<NSString *> *Files(void){return [[FM() contentsOfDirectoryAtPath:Folder.path error:nil]?:@[] sortedArrayUsingSelector:@selector(compare:)];}
static NSString *Name(NSString *pair){
 NSData *d=[pair dataUsingEncoding:NSUTF8StringEncoding];unsigned char h[32];CC_SHA256(d.bytes,(CC_LONG)d.length,h);
 NSMutableString *s=[NSMutableString new];for(int i=0;i<16;i++)[s appendFormat:@"%02x",h[i]];return s;
}
static NSURL *File(NSString *pair){return [Folder URLByAppendingPathComponent:[Name(pair) stringByAppendingString:@".plist"]];}
static NSMutableDictionary *Plist(NSString *pair){return [[NSDictionary dictionaryWithContentsOfURL:File(pair)] mutableCopy];}
static void Put(NSString *pair,NSDictionary *v){CHECK([[NSPropertyListSerialization dataWithPropertyList:v format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil] writeToURL:File(pair) atomically:YES]);}
static void Writable(BOOL yes){CHECK(!chmod(Folder.path.fileSystemRepresentation,yes?0700:0500));}
static void Wait(double s){[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:s]];}

/* Layout number k: the built-in one with k more pages' worth of difference. */
static TIOBoardLayout L(int k){TIOBoardLayout l;tio_board_default(&l);l.clock[0]=(uint8_t)(1+k%7);if(k)l.beyond_l[0]=TB_BEYOND_LIST,l.beyond_l[1]=0;return l;}
static NSData *Bytes(TIOBoardLayout l,uint32_t gen){uint8_t r[TB_REC_MAX];size_t n=tio_board_encode(&l,gen,r,NULL,NULL);CHECK(n);return [NSData dataWithBytes:r length:n];}
static BOOL Is(TIOBoardDraft *d,TIOBoardLayout l){TIOBoardLayout is=d.draft;return !memcmp(&is,&l,sizeof l);}
static BOOL Base(TIOBoardDraft *d,TIOBoardLayout l){NSData *b=Bytes(l,0);return d.base&&tio_board_same(d.base.bytes,d.base.length,b.bytes,b.length);}
static void Set(TIOBoardDraft *d,TIOBoardLayout l){[d setDraft:&l];}
static TIOBoardLayout Default(void){TIOBoardLayout l;tio_board_default(&l);return l;}

static void Pairs(void){
 Clean();TIOBoardDraft *d=Store();
 CHECK(Is(d,Default())&&!d.differs&&!d.builtIn&&!d.base&&!d.pending&&!d.foreign&&!d.writeFailed);
 CHECK(!Files().count,"nothing is written before there is something to keep");
 [d usePair:nil];CHECK(Is(d,Default()));
 Set(d,L(1));CHECK(d.differs&&!Files().count);Wait(.2);CHECK(!Files().count,"written too early");Wait(.6);CHECK([Files() isEqual:@[@"local.plist"]]);
 /* the first pair takes the draft made without one; the next pair doesn't */
 [d usePair:PairA];CHECK(Is(d,L(1))&&[Files() isEqual:@[[Name(PairA) stringByAppendingString:@".plist"]]],"local draft not taken over");CHECK(!d.opened,"still the same draft");
 Set(d,L(2));[d usePair:PairB];CHECK(Is(d,Default())&&!d.differs);CHECK(d.opened==1);[d usePair:PairB];[d usePair:nil];CHECK(d.opened==1);
 CHECK([Plist(PairA)[@"draft"] isEqual:Bytes(L(2),0)],"the open draft is written before the swap");
 Set(d,L(3));CHECK([d flush]);
 [d usePair:PairA];CHECK(Is(d,L(2)));[d usePair:PairB];CHECK(Is(d,L(3)));
 [d usePair:nil];CHECK(Is(d,L(3)),"no pair: the draft edited last stays");
 /* restart, no pair connected: the pair used last */
 d=Store();CHECK(Is(d,L(3)));[d usePair:PairA];d=Store();CHECK(Is(d,L(2)));
 /* a pair with a file of its own does not take a local draft */
 [Defaults removePersistentDomainForName:Suite];d=Store();CHECK(Is(d,Default()));Set(d,L(4));CHECK([d flush]);[d usePair:PairA];CHECK(Is(d,L(2))&&Files().count==3);
 /* the local draft is taken over from the file too, when another pair was open */
 [d usePair:@"third"];CHECK(Is(d,L(4))&&Files().count==3&&![Files() containsObject:@"local.plist"]);
 CHECK(d.client&&d.client==Store().client);
 /* no file, name or setting holds the id, and only this user can read them */
 for(NSString *f in Files()){
  CHECK(f.length==32+6,"%s",f.UTF8String);NSData *all=[NSData dataWithContentsOfURL:[Folder URLByAppendingPathComponent:f]];struct stat s;
  CHECK(!stat([Folder URLByAppendingPathComponent:f].fileSystemRepresentation,&s)&&(s.st_mode&0777)==0600);
  for(NSString *id in @[PairA,PairB,@"third"]){
   CHECK([f rangeOfString:id].location==NSNotFound&&[all rangeOfData:[id dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0,all.length)].location==NSNotFound);
   CHECK([[Defaults persistentDomainForName:Suite].description rangeOfString:id].location==NSNotFound);
  }
 }
 struct stat s;CHECK(!stat(Folder.fileSystemRepresentation,&s)&&(s.st_mode&0777)==0700);
 NSNumber *out=nil;NSURL *fresh=[NSURL fileURLWithPath:Folder.path];CHECK([fresh getResourceValue:&out forKey:NSURLIsExcludedFromBackupKey error:nil]&&out.boolValue);
}
/* A phone restored from a backup has the settings, which name the pair used last, but not the files. */
static void Restored(void){
 for(int left=0;left<3;left++)for(int restart=0;restart<2;restart++)for(int same=0;same<2;same++){
  Clean();TIOBoardDraft *d=Store();
  if(left==2){Set(d,L(6));CHECK([d flush]);Writable(NO);}   /* the backup was made while the local draft was taken over but not written yet */
  [d usePair:PairA];if(left==1){Set(d,L(1));CHECK([d flush]);}
  if(left==2)Writable(YES);d=nil;[FM() removeItemAtURL:Folder error:nil];
  d=Store();CHECK(Is(d,Default())&&!d.differs&&!d.base&&!Files().count);Set(d,L(2));CHECK([d flush]&&[Files() isEqual:@[@"local.plist"]],"left %d: arranged for a pair that may never come",left);
  if(restart){d=Store();CHECK(Is(d,L(2)));}
  [d usePair:same?PairA:PairB];CHECK(Is(d,L(2))&&!d.opened&&![Files() containsObject:@"local.plist"],"left %d restart %d same %d: not handed over",left,restart,same);
  [d usePair:same?PairB:PairA];CHECK(Is(d,Default()),"only the first one takes it");
 }
}
static void Damage(void){
 Clean();TIOBoardDraft *d=Store();[d usePair:PairA];Set(d,L(1));[d met:Bytes(L(2),9) generation:7];[d keepPhone];uint32_t client=d.client;
 CHECK([d beginPending:@"send" bytes:Bytes(L(1),5) before:7]);
 NSDictionary *good=Plist(PairA);CHECK(good.count==7&&[good[@"client"] isEqual:@(client)]&&[good[@"gen"] isEqual:@7]&&[good[@"sends"] isEqual:@5]);
 d=Store();CHECK(Is(d,L(1))&&Base(d,L(2))&&d.generation==7&&d.client==client&&[d.pending[@"kind"] isEqual:@"send"]&&[d.pending[@"bytes"] isEqual:Bytes(L(1),5)]&&[d.pending[@"before"] isEqual:@7]);
 NSURL *old=[Folder URLByAppendingPathComponent:[Name(PairA) stringByAppendingString:@".old"]];
 /* a file that can't be used is kept beside, and the store starts empty */
 NSData *torn=[[NSData dataWithContentsOfURL:File(PairA)] subdataWithRange:NSMakeRange(0,60)];CHECK([torn writeToURL:File(PairA) atomically:YES]);
 d=Store();CHECK(Is(d,Default())&&!d.base&&!d.pending&&[[NSData dataWithContentsOfURL:old] isEqual:torn]&&![FM() fileExistsAtPath:File(PairA).path]);
 struct{NSString *key;id value;}wrong[]={{@"v",@2},{@"v",@YES},{@"v",nil},{@"client",@"7"},{@"client",@-1},{@"sends",@4294967296},{@"sends",@1.5},{@"gen",NSData.data},{@"draft",@"x"},{@"base",@3},{@"pending",@[]},
  {@"pending",@{@"kind":@"other",@"bytes":NSData.data,@"before":@1,@"at":NSDate.date}},{@"pending",@{@"kind":@"send",@"before":@1,@"at":NSDate.date}},{@"pending",@{@"kind":@"send",@"bytes":NSData.data,@"at":NSDate.date}}};
 for(unsigned i=0;i<sizeof wrong/sizeof *wrong;i++){
  NSMutableDictionary *v=[good mutableCopy];v[wrong[i].key]=wrong[i].value;[FM() removeItemAtURL:old error:nil];Put(PairA,v);
  d=Store();CHECK(Is(d,Default())&&!d.base&&!d.pending&&d.generation==0&&[FM() fileExistsAtPath:old.path],"case %u",i);
 }
 /* one record that the check refuses is dropped, the rest stays */
 NSMutableData *bad=[good[@"draft"] mutableCopy];((uint8_t *)bad.mutableBytes)[TB_REC_NLEFT]^=1;
 NSMutableDictionary *v=[good mutableCopy];v[@"draft"]=bad;Put(PairA,v);d=Store();CHECK(Is(d,L(2))&&Base(d,L(2))&&d.generation==7&&!d.differs,"without a draft: what the glasses hold");
 v=[good mutableCopy];v[@"base"]=bad;Put(PairA,v);d=Store();CHECK(Is(d,L(1))&&!d.base&&d.generation==0&&d.client==client);
}
/* Every row of what a reading does. */
static void Readings(void){
 enum{NEVER=-1,BUILTIN=0};
 struct{int draft,base,glasses;TIOBoardMet is;int draftAfter,baseAfter;const char *what;}row[]={
  {NEVER,NEVER,BUILTIN,TIOBoardMetTaken,0,0,"first reading, built-in"},
  {NEVER,NEVER,3,TIOBoardMetTaken,3,3,"first reading, a layout"},
  {1,1,BUILTIN,TIOBoardMetKept,1,0,"the glasses fell back; the draft is what they held"},
  {2,1,BUILTIN,TIOBoardMetKept,2,0,"the glasses fell back, unsent changes"},
  {BUILTIN,1,BUILTIN,TIOBoardMetKept,0,0,"the draft is the built-in one too"},
  {1,1,3,TIOBoardMetTaken,3,3,"nothing unsent"},
  {1,1,1,TIOBoardMetTaken,1,1,"nothing changed"},
  {2,1,1,TIOBoardMetKept,2,1,"unsent changes on the current layout"},
  {2,BUILTIN,BUILTIN,TIOBoardMetKept,2,0,"unsent changes on the built-in layout"},
  {2,NEVER,BUILTIN,TIOBoardMetKept,2,0,"arranged before the first reading"},
  {2,1,2,TIOBoardMetKept,2,2,"another way led to the same layout"},
  {2,1,3,TIOBoardMetAsk,2,1,"two layouts"},
  {2,BUILTIN,3,TIOBoardMetAsk,2,0,"two layouts, built-in before"},
  {2,NEVER,3,TIOBoardMetAsk,2,NEVER,"two layouts, never read"},
  {BUILTIN,1,3,TIOBoardMetAsk,0,1,"changed back to the built-in one, unsent"},
 };
 for(unsigned i=0;i<sizeof row/sizeof *row;i++)for(int answer=0;answer<2;answer++){
  Clean();TIOBoardDraft *d=Store();[d usePair:PairA];const char *w=row[i].what;
  if(row[i].base!=NEVER){CHECK([d met:row[i].base?Bytes(L(row[i].base),77):NSData.data generation:4]==TIOBoardMetTaken,"%s",w);}
  if(row[i].draft!=NEVER)Set(d,row[i].draft?L(row[i].draft):Default());
  int g=row[i].glasses;NSData *read=g?Bytes(L(g),1234):NSData.data;
  CHECK([d met:read generation:9]==row[i].is,"%s",w);
  for(int again=0;again<2;again++){
   CHECK(Is(d,row[i].draftAfter?L(row[i].draftAfter):Default()),"%s: draft",w);
   if(row[i].baseAfter==NEVER)CHECK(!d.base,"%s: base",w);else CHECK(row[i].baseAfter?Base(d,L(row[i].baseAfter)):(d.base&&!d.base.length),"%s: base",w);
   CHECK(d.builtIn==(row[i].baseAfter==0)&&!d.foreign&&d.generation==(row[i].is==TIOBoardMetAsk?(row[i].base==NEVER?0:4):9),"%s: generation %u",w,d.generation);
   CHECK(d.differs==(row[i].draftAfter!=(row[i].baseAfter==NEVER?0:row[i].baseAfter)),"%s: differs",w);
   if(row[i].is==TIOBoardMetAsk)break;
   CHECK([d flush]);d=Store();   /* the same after a restart */
  }
  if(answer)[d takeGlasses];else [d keepPhone];
  if(row[i].is!=TIOBoardMetAsk){CHECK(Is(d,row[i].draftAfter?L(row[i].draftAfter):Default()),"%s: an answer without a question",w);continue;}
  CHECK(Is(d,answer?L(g):row[i].draft?L(row[i].draft):Default())&&Base(d,L(g))&&d.generation==9&&d.differs==!answer,"%s: answer %d",w,answer);
  d=Store();CHECK(Base(d,L(g))&&d.generation==9&&d.differs==!answer,"%s: answer %d after a restart",w,answer);
 }
 /* a layout that was only ever read from the glasses is not thrown away when they lose it: this may be the last copy */
 for(int again=0;again<2;again++){
  Clean();TIOBoardDraft *r=Store();[r usePair:PairA];CHECK([r met:Bytes(L(3),9) generation:9]==TIOBoardMetTaken);if(again){CHECK([r flush]);r=Store();}
  CHECK([r met:NSData.data generation:10]==TIOBoardMetKept&&Is(r,L(3))&&r.differs&&r.builtIn&&r.generation==10);
 }
 /* a layout this app can't read changes nothing but the flag, and the next good reading clears it */
 Clean();TIOBoardDraft *d=Store();[d usePair:PairA];[d met:Bytes(L(1),0) generation:4];Set(d,L(2));
 NSMutableData *newer=[Bytes(L(3),0) mutableCopy];((uint8_t *)newer.mutableBytes)[4]=3;
 for(NSData *g in @[NSNull.null,newer]){
  CHECK([d met:(id)g==NSNull.null?nil:g generation:9]==TIOBoardMetKept&&d.foreign&&Is(d,L(2))&&Base(d,L(1))&&d.generation==4);[d takeGlasses];CHECK(Is(d,L(2)));
  CHECK([d met:Bytes(L(1),0) generation:4]==TIOBoardMetKept&&!d.foreign);
 }
 /* nor does the flag of one pair go to the next */
 CHECK([d met:nil generation:9]==TIOBoardMetKept&&d.foreign);[d usePair:PairB];CHECK(!d.foreign&&Is(d,Default()));[d usePair:PairA];
 /* a question does not outlive the pair it was about */
 CHECK([d met:Bytes(L(3),0) generation:9]==TIOBoardMetAsk);[d usePair:PairB];[d takeGlasses];CHECK(Is(d,Default())&&!d.base);
}
static void Sending(void){
 Clean();TIOBoardDraft *d=Store();[d usePair:PairA];CHECK([d met:NSData.data generation:3]==TIOBoardMetTaken);
 Set(d,L(1));unsigned code=9;size_t off=9;NSData *n=[d nextSend:&code offset:&off];CHECK([n isEqual:Bytes(L(1),1)]&&!code&&!off);
 CHECK([[d nextSend:NULL offset:NULL] isEqual:n],"a number is used up only by a send");
 CHECK([d beginPending:@"send" bytes:n before:3]&&[Plist(PairA)[@"pending"][@"bytes"] isEqual:n],"written before it returns");
 [d endPending];CHECK(!d.pending&&!Plist(PairA)[@"pending"]);CHECK([[d nextSend:NULL offset:NULL] isEqual:Bytes(L(1),2)]);
 n=[d nextSend:NULL offset:NULL];CHECK([d beginPending:@"send" bytes:n before:3]);[d saved:n generation:4];
 CHECK(!d.pending&&!d.differs&&Base(d,L(1))&&d.generation==4&&!d.builtIn);d=Store();CHECK(!d.pending&&!d.differs&&d.generation==4);
 NSMutableDictionary *v=Plist(PairA);v[@"sends"]=@(UINT32_MAX);Put(PairA,v);d=Store();CHECK([[d nextSend:NULL offset:NULL] isEqual:Bytes(L(1),1)],"0 is no number of a send");
 /* a draft that does not encode is not sent */
 TIOBoardLayout broken=L(2);broken.nl=4;[d setDraft:&broken];CHECK(![d nextSend:&code offset:&off]&&code==TB_CHK_COUNTS&&off==TB_REC_NLEFT&&![d flush]&&d.writeFailed);
 Set(d,L(1));CHECK([d flush]&&!d.writeFailed);
 /* reset */
 Set(d,L(5));CHECK([d beginPending:@"reset" bytes:nil before:4]&&[d.pending[@"kind"] isEqual:@"reset"]);CHECK([Store().pending[@"kind"] isEqual:@"reset"]);
 [d resetTo:5];CHECK(Is(d,Default())&&d.builtIn&&!d.differs&&!d.pending&&d.generation==5);d=Store();CHECK(Is(d,Default())&&d.builtIn&&!d.pending&&d.generation==5);
}
static void FailedWrites(void){
 Clean();TIOBoardDraft *d=Store();[d usePair:PairA];Set(d,L(1));CHECK([d flush]);uint32_t client=d.client;
 Writable(NO);Set(d,L(2));CHECK(![d flush]&&d.writeFailed&&Is(d,L(2)),"kept in memory");
 CHECK(![d beginPending:@"send" bytes:Bytes(L(2),8) before:1]&&!d.pending,"nothing pending that is not written");
 CHECK([[d nextSend:NULL offset:NULL] isEqual:Bytes(L(2),1)]);
 [d usePair:PairB];CHECK(Is(d,Default())&&!d.writeFailed);uint32_t other=d.client;CHECK(other&&other==d.client,"from memory");
 [d usePair:PairA];CHECK(Is(d,L(2))&&d.writeFailed&&d.client==client,"another pair in between");
 Writable(YES);CHECK([d flush]&&!d.writeFailed&&Is(Store(),L(2)));[d usePair:PairB];CHECK(d.client==other);
 /* what one pair's failed write left is written while another pair is open, as soon as there is room, and what was arranged on the other one stays */
 for(int changed=0;changed<2;changed++){
  Clean();d=Store();[d usePair:PairA];Set(d,L(1));CHECK([d flush]);client=d.client;[d usePair:PairB];Set(d,L(4));CHECK([d flush]);[d usePair:PairA];
  Writable(NO);Set(d,L(2));[d usePair:PairB];CHECK(Is(d,L(4))&&!d.writeFailed);CHECK([d flush]&&[Plist(PairA)[@"draft"] isEqual:Bytes(L(1),0)],"the open draft has nothing to write");
  if(changed)Set(d,L(5));Writable(YES);CHECK([d flush]&&!d.writeFailed);
  CHECK([Plist(PairA)[@"draft"] isEqual:Bytes(L(2),0)]&&[Plist(PairA)[@"client"] isEqual:@(client)],"changed %d: left unwritten",changed);CHECK([Plist(PairB)[@"draft"] isEqual:Bytes(L(changed?5:4),0)]);
  Set(d,L(6));CHECK([d flush]);TIOBoardDraft *again=Store();CHECK(Is(again,L(6)));[again usePair:PairA];CHECK(Is(again,L(2))&&!again.writeFailed&&again.client==client,"after a restart");[again usePair:PairB];
  /* on the store that had the failed write: what it kept in memory must be gone */
  [d usePair:PairA];CHECK(Is(d,L(2))&&!d.writeFailed&&d.client==client,"changed %d: still kept as unwritten",changed);
  Set(d,L(3));CHECK([d flush]);[d usePair:PairB];CHECK([d flush]&&[Plist(PairA)[@"draft"] isEqual:Bytes(L(3),0)],"written once, not again over something newer");
 }
 /* the same when the first pair is back before there is room */
 Clean();d=Store();[d usePair:PairA];Set(d,L(1));CHECK([d flush]);Writable(NO);Set(d,L(2));[d usePair:PairB];[d usePair:PairA];CHECK(Is(d,L(2))&&d.writeFailed);Writable(YES);
 Set(d,L(3));CHECK([d flush]);[d usePair:PairB];CHECK([d flush]&&[Plist(PairA)[@"draft"] isEqual:Bytes(L(3),0)],"opened again: its older contents were written over it");
 /* an open draft that can't be written does not keep the other pair's back */
 Clean();d=Store();[d usePair:PairA];Set(d,L(1));CHECK([d flush]);Writable(NO);Set(d,L(2));[d usePair:PairB];Writable(YES);
 TIOBoardLayout broken=L(4);broken.nl=4;Set(d,broken);CHECK(![d flush]&&d.writeFailed&&[Plist(PairA)[@"draft"] isEqual:Bytes(L(2),0)],"the open one failed, the other one was left too");
 /* the same for the local draft that a pair had taken over: it goes when that pair's file is there, and no third pair finds it */
 Clean();d=Store();Set(d,L(3));CHECK([d flush]);Writable(NO);[d usePair:PairA];CHECK(d.writeFailed);[d usePair:PairB];Writable(YES);CHECK([d flush]);
 CHECK([Plist(PairA)[@"draft"] isEqual:Bytes(L(3),0)]&&![Files() containsObject:@"local.plist"]);[d usePair:@"third"];CHECK(Is(d,Default()));
 /* taking over the local draft fails to write: it is neither lost nor gone from the disk */
 Clean();d=Store();Set(d,L(3));CHECK([d flush]);Writable(NO);[d usePair:PairA];CHECK(Is(d,L(3))&&d.writeFailed&&[Files() isEqual:@[@"local.plist"]]);
 Writable(YES);CHECK([d flush]&&Is(Store(),L(3))&&[Files() isEqual:@[[Name(PairA) stringByAppendingString:@".plist"]]],"written later: the local file goes then");
 /* it is the first pair's from then on: a second new pair doesn't take it too, before and after a restart, and the first one finds it again */
 for(int restart=0;restart<2;restart++){
  Clean();d=Store();Set(d,L(3));CHECK([d flush]);Writable(NO);[d usePair:PairA];CHECK(Is(d,L(3))&&d.writeFailed);if(restart){d=Store();CHECK(Is(d,L(3))&&d.writeFailed);}
  [d usePair:PairB];CHECK(Is(d,Default())&&!d.differs,"restart %d: a second pair took it",restart);if(restart)d=Store();
  Writable(YES);[d usePair:PairA];CHECK(Is(d,L(3)),"restart %d",restart);CHECK([d flush]&&Is(Store(),L(3))&&![Files() containsObject:@"local.plist"]);[d usePair:PairB];CHECK(Is(d,Default()));
 }
 /* a new start with the second pair as the one used last, which has no file either: the local draft is still the first pair's, so what is
  * arranged now is not put over it, and what the second pair writes does not remove it */
 Clean();d=Store();Set(d,L(3));CHECK([d flush]);Writable(NO);[d usePair:PairA];CHECK(d.writeFailed);[d usePair:PairB];d=Store();
 CHECK(Is(d,Default())&&!d.differs,"the draft of the first pair is open without it");Writable(YES);Set(d,L(5));CHECK([d flush]);
 [d usePair:PairB];CHECK(Is(d,L(5)));[d usePair:PairA];CHECK(Is(d,L(3)),"the first pair's draft is lost");CHECK([d flush]&&[Files() count]==2&&![Files() containsObject:@"local.plist"]);
 Clean();
}
int main(void){@autoreleasepool{
 NSString *own=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"tio-board-drafts-%d",getpid()]];Suite=[own stringByAppendingPathComponent:@"settings"];Folder=[NSURL fileURLWithPath:[own stringByAppendingPathComponent:@"drafts"] isDirectory:YES];
 [NSFileManager.defaultManager removeItemAtPath:own error:nil];CHECK([NSFileManager.defaultManager createDirectoryAtPath:own withIntermediateDirectories:YES attributes:nil error:nil]);atexit(Tidy);
 Defaults=[[NSUserDefaults alloc]initWithSuiteName:Suite];
 Pairs();Restored();Damage();Readings();Sending();FailedWrites();
 printf("board-draft: %u checks\n",Checks);
}return 0;}
