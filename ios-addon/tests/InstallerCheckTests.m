// The installer reading on a host without features (InstallerCheck.m, C40): what a tap does, what may go out, what may come in, and that
// both are shut again after every end. The wizard and the gate around it are in TMG4WizardTests.m.
#import "TMG4WizardHost.h"
#include <assert.h>
#include <stdio.h>
#import "InstallerGlasses.h"
static NSTimeInterval Now=100;
NSTimeInterval TMG4Now(void){return Now;}
static NSString *(^Asked)(NSString *);void TIOOTAFlashSetInstallerCheck(NSString *(^check)(NSString *)){Asked=[check copy];}   // the gate's side, filled by InstallerCheck.m's own +load
static NSString *Gate(void){return Asked(GPeer);}
static NSUInteger Changes;NSUInteger TIOOTAFlashLinkChanges(void){return Changes;}
static BOOL Says(NSString *key){NSString *t=TIOText(key);assert(t.length&&![t isEqual:key]);return [TIOInstallerCheckText() isEqual:t];}
static const TDDCommand Record={.op=TDD_OP_SEGMENT,.session=9,.sequence=5,.region=TDD_REGION_NOR,.offset=0x180000,.length=512,.flags=TDD_F_CONFIRM};
static BOOL Passes(TDDCommand q){return TIOInstallerMarkRequest(GRequest(q));}
// Shut: nothing goes out, not even the reading's own requests, and nothing that comes in is taken or acted on.
static void Shut(uint32_t session,uint32_t sequence){
 assert(!GMark.reader.running);NSUInteger sent=GSent.count;TIOInstallerStand stand=TIOInstallerCheckStand();
 assert(!TIOInstallerMarkSend(GRequest((TDDCommand){.op=TDD_OP_HELLO,.sequence=1}))&&!TIOInstallerMarkSend(GRequest(Record))&&GSent.count==sent);
 for(unsigned op=TDD_OP_HELLO;op<=TDD_OP_CANCEL;op++)assert(!TIOInstallerCheckConsume(GReply((TDDReply){.op=(uint8_t)op,.session=session,.sequence=sequence},GPeer)));
 NSDictionary *late=GFileEvent(session,sequence);assert(TIOInstallerCheckConsumeFile(late));GSpin();   // ends here, as every dump file does on this host
 assert([NSFileManager.defaultManager fileExistsAtPath:late[@"filePath"]]&&TIOInstallerCheckStand()==stand&&GSent.count==sent);assert([NSFileManager.defaultManager removeItemAtPath:late[@"filePath"] error:nil]);
}
int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");(void)TIOInstallerMarkShared();assert(Asked);
 // 1. The filter, field by field: the whole request counts, not its operation.
 assert(Passes((TDDCommand){.op=TDD_OP_HELLO,.sequence=1})&&Passes(Record)&&Passes((TDDCommand){.op=TDD_OP_CANCEL,.session=9,.sequence=6}));
 for(unsigned r=0;r<TDD_REGIONS;r++)assert(Passes((TDDCommand){.op=TDD_OP_REGION,.session=9,.sequence=2,.region=(uint8_t)r}));
 for(unsigned r=0;r<TDD_REGIONS;r++)if(r!=TDD_REGION_NOR){TDDCommand q=Record;q.region=(uint8_t)r;assert(!Passes(q));}
 for(NSNumber *at in @[@0,@0x40000,@0xe0000,@0x17fe00,@0x180200,@0x190000]){TDDCommand q=Record;q.offset=at.unsignedIntValue;assert(!Passes(q));}
 for(NSNumber *n in @[@0,@256,@511,@513,@1024,@0x200000]){TDDCommand q=Record;q.length=n.unsignedIntValue;assert(!Passes(q));}
 {TDDCommand q=Record;q.flags=0;assert(!Passes(q));q=Record;q.session=0;assert(!Passes(q));}
 for(unsigned op=TDD_OP_HELLO;op<=TDD_OP_CANCEL;op++)if(op!=TDD_OP_SEGMENT)for(unsigned i=0;i<3;i++){TDDCommand q={.op=(uint8_t)op,.session=op==TDD_OP_HELLO?0:9,.sequence=3};if(i==0)q.offset=0x180000;if(i==1)q.length=512;if(i==2)q.flags=TDD_F_CONFIRM;assert(!Passes(q));}
 assert(!TIOInstallerMarkRequest(nil)&&!TIOInstallerMarkRequest([@"TDQ:" dataUsingEncoding:NSUTF8StringEncoding]));
 {NSMutableData *d=[GRequest(Record) mutableCopy];[d appendBytes:"\0" length:1];assert(!TIOInstallerMarkRequest(d));d.length=73;assert(!TIOInstallerMarkRequest(d));}

 // 2. Before any tap: nothing is sent, the state says what to do, and the gate gets that text.
 assert(TIOInstallerCheckStand()==TIOInstallerStandNotKnown&&Says(@"ota.installer.notKnown")&&[Gate() isEqual:TIOInstallerCheckText()]);TIOInstallerCheckLook();Shut(9,1);assert(!GSent.count&&!GStatusAsked);
 // 3. A tap while the glasses' abilities are unknown asks first. No answer: the reason, and an answer that comes late starts nothing.
 TIOInstallerCheckRead();assert(GStatusAsked==1&&TIOInstallerCheckStand()==TIOInstallerStandReading&&Says(@"ota.installer.reading")&&Gate());
 Now+=19;TIOInstallerCheckLook();assert(TIOInstallerCheckStand()==TIOInstallerStandReading);Now+=2;GCaps=GCanRead;TIOInstallerCheckLook();assert(!GMark.reader.running&&!GSent.count&&Says(@"ota.installer.noAnswer")&&Gate());
 // A second tap while it asks stops it. No connection for the question: its reason.
 GCaps=0;TIOInstallerCheckRead();NSUInteger once=GStatusAsked;TIOInstallerCheckRead();assert(GStatusAsked==once);TIOInstallerCheckStop();assert(Says(@"flashDump.problem.stopped"));GCaps=GCanRead;TIOInstallerCheckLook();assert(!GMark.reader.running&&!GSent.count);
 assert(Says(@"ota.installer.notRead"));   // the reason went when the glasses said what they can do
 // No question is out, or it ended without an answer: the next look says so at once. The reason stays until other glasses come.
 GCaps=0;GAnswersStatus=NO;TIOInstallerCheckRead();assert(TIOInstallerCheckStand()==TIOInstallerStandReading);Now+=1;TIOInstallerCheckLook();assert(TIOInstallerCheckStand()==TIOInstallerStandNotKnown&&Says(@"ota.installer.noAnswer"));GAnswersStatus=YES;
 GPeer=nil;TIOInstallerCheckRead();assert(Says(@"flashDump.problem.away"));GPeer=@"fixture-peer";assert(Says(@"ota.installer.notKnown"));
 for(NSNumber *caps in @[@0,@(GCanRead)]){GCaps=caps.unsignedIntValue;GAway=YES;TIOInstallerCheckRead();assert(Says(@"flashDump.problem.away")&&!GSent.count);GAway=NO;assert(Says(GCaps?@"ota.installer.notRead":@"ota.installer.notKnown"));}GCaps=0;
 // The answer comes: the reading starts by itself, once, and sends its 13 requests and nothing else.
 TIOInstallerCheckRead();Now+=1;GCaps=GCanRead;TIOInstallerCheckLook();assert(GMark.reader.running&&GSent.count==1);TIOInstallerCheckLook();assert(GSent.count==1);
 GAnswer(99);assert(GSent.count==12&&GFile&&Gate());uint32_t last=GCommand(GSent.lastObject).sequence;GDeliver();
 assert(GSent.count==13&&TIOInstallerCheckStand()==TIOInstallerStandA&&Says(@"ota.installer.a")&&!Gate());for(NSData *d in GSent)assert(TIOInstallerMarkRequest(d));assert(GCommand(GSent[11]).offset==0x180000);
 GQuestions=[NSMutableArray new];Shut(9,last);assert(!Gate());
 // That A is of these glasses only. A tap on a Stop drawn before the end neither reads again nor loses it.
 assert([Asked(@"other-peer") isEqual:TIOText(@"ota.installer.otherGlasses")]&&Asked(nil));NSUInteger all=GSent.count;TIOInstallerCheckStop();assert(!Gate()&&GSent.count==all);

 // 4. B and unclear stop; a refusal, a drop and other firmware leave no answer. The way is shut after each.
 GRead(0x5a5a5a5a);assert(TIOInstallerCheckStand()==TIOInstallerStandB&&Says(@"ota.installer.b")&&Gate());Shut(9,GCommand(GSent.lastObject).sequence);
 GRead(7);assert(TIOInstallerCheckStand()==TIOInstallerStandUnclear&&Says(@"ota.installer.unclear")&&Gate());Shut(9,GCommand(GSent.lastObject).sequence);
 GRead(0xffffffff);assert(!Gate());GResult=TDD_R_EARLY;TIOInstallerCheckRead();GAnswer(99);assert(TIOInstallerCheckStand()==TIOInstallerStandNotRead&&Says(@"flashDump.problem.early")&&Gate());Shut(0,GCommand(GSent.lastObject).sequence);GResult=0;
 GRead(0xffffffff);[GMark linkDown];assert(TIOInstallerCheckStand()==TIOInstallerStandNotRead&&Says(@"ota.installer.lapsed")&&Gate());GCaps=0;assert(Says(@"ota.installer.lapsed"));GCaps=GCanRead;
 GRead(0xffffffff);assert(!Gate());Changes++;assert(TIOInstallerCheckStand()==TIOInstallerStandNotRead&&Says(@"ota.installer.lapsed")&&Gate());   // a change of the connection that the link state does not show
 TIOInstallerCheckRead();GAnswer(99);Changes++;GDeliver();assert(TIOInstallerCheckStand()==TIOInstallerStandNotRead&&Gate());GQuestions=[NSMutableArray new];   // or one in the middle
 TIOInstallerCheckRead();GAnswer(99);uint32_t broken=GCommand(GSent.lastObject).sequence;[GMark linkDown];GQuestions=[NSMutableArray new];GFile=nil;for(NSString *n in GInbox())[NSFileManager.defaultManager removeItemAtURL:[GBox URLByAppendingPathComponent:[@"tmp/ShareFileRecevier/" stringByAppendingString:n]] error:nil];assert(Says(@"flashDump.problem.dropped")&&Gate());Shut(9,broken);
 // Stop: the session is ended on the glasses, and what still comes of it is no answer.
 TIOInstallerCheckRead();GAnswer(99);uint32_t stopped=GCommand(GSent.lastObject).sequence;NSDictionary *late=GFile;GFile=nil;TIOInstallerCheckStop();assert(GCommand(GSent.lastObject).op==TDD_OP_CANCEL&&!GMark.reader.running&&Says(@"flashDump.problem.stopped"));
 assert(TIOInstallerCheckConsumeFile(late));GSpin();assert(TIOInstallerCheckStand()==TIOInstallerStandNotRead&&Gate());GQuestions=[NSMutableArray new];Shut(9,stopped);

 // No answer in the middle: the engine's own limit ends it, and a late answer finds the way shut.
 TIOInstallerCheckRead();GAnswer(4);uint32_t silent=GCommand(GSent.lastObject).sequence;for(int i=0;i<60&&GMark.reader.running;i++){Now++;[GMark.reader tick];}assert(Says(@"ota.installer.noAnswer")&&Gate());GQuestions=[NSMutableArray new];Shut(9,silent);
 // The same when not even the first request is answered. The flash copy's text, Bluetooth off and on, is not for this row.
 TIOInstallerCheckRead();silent=GCommand(GSent.lastObject).sequence;for(int i=0;i<60&&GMark.reader.running;i++){Now++;[GMark.reader tick];}
 assert([GMark.reader.problem isEqual:@"flashDump.problem.noAnswer"]&&Says(@"ota.installer.noAnswer")&&![TIOInstallerCheckText() containsString:@"Bluetooth"]&&Gate());GQuestions=[NSMutableArray new];Shut(0,silent);
 // And when the record is promised three times and its file never comes.
 TIOInstallerCheckRead();for(int i=0;i<600&&GMark.reader.running;i++){GAnswer(99);GFile=nil;Now++;[GMark.reader tick];}
 for(NSString *n in GInbox())assert([NSFileManager.defaultManager removeItemAtURL:[GBox URLByAppendingPathComponent:[@"tmp/ShareFileRecevier/" stringByAppendingString:n]] error:nil]);
 assert([GMark.reader.problem isEqual:@"flashDump.problem.transfer"]&&Says(@"ota.installer.noAnswer")&&Gate());GQuestions=[NSMutableArray new];Shut(9,GCommand(GSent.lastObject).sequence);

 // 5. While it runs: only answers and files of its own session, from its own glasses.
 TIOInstallerCheckRead();uint32_t hello=GCommand(GSent.lastObject).sequence;TDDReply greeting={.op=TDD_OP_HELLO,.session=9,.sequence=hello,.a=TDD_REGIONS,.b=TDD_SEGMENT_MAX};
 TDDReply other=greeting;other.sequence++;assert(!TIOInstallerCheckConsume(GReply(other,GPeer))&&!TIOInstallerCheckConsume(GReply(greeting,@"other glasses")));
 assert(!TIOInstallerCheckConsume(GReply((TDDReply){.op=TDD_OP_SEGMENT,.session=9,.sequence=hello},GPeer))&&!TIOInstallerCheckConsume(@{@"eventType":@"messageReceived"}));
 GAnswer(11);TDDCommand asked=GCommand(GSent.lastObject);assert(asked.op==TDD_OP_SEGMENT);
 assert(!TIOInstallerCheckConsume(GReply((TDDReply){.op=TDD_OP_SEGMENT,.session=8,.sequence=asked.sequence,.a=asked.offset,.b=asked.length},GPeer)));GAnswer(1);NSDictionary *own=GFile;GFile=nil;
 for(unsigned i=0;i<2;i++){NSMutableDictionary *e=[own mutableCopy];if(i)e[@"device"]=@{@"id":@"other glasses"};else e[@"taskId"]=[own[@"taskId"] stringByReplacingOccurrencesOfString:@"00000009" withString:@"00000008"];assert(TIOInstallerCheckConsumeFile(e));GSpin();assert(GMark.reader.running&&GInbox().count==1);}
 assert(!TIOInstallerCheckConsumeFile(@{@"eventType":@"fileShareSuccess",@"taskId":@"0123456789abcdef0123456789abcdef"}));   // the stock app's own goes on to it
 {TDDCommand wide=Record;wide.length=1024;wide.sequence=asked.sequence+1;NSUInteger n=GSent.count;assert(!TIOInstallerMarkSend(GRequest(wide))&&GSent.count==n);}   // open, but not for this
 GFile=own;GDeliver();assert(TIOInstallerCheckStand()==TIOInstallerStandA&&!GInbox().count);

 // The stock app goes on to other glasses in the middle: an answer of the first ones starts no request to the others, and Stop sends them none.
 TIOInstallerCheckRead();greeting.sequence=GCommand(GSent.lastObject).sequence;all=GSent.count;GPeer=@"other glasses";(void)TIOInstallerCheckConsume(GReply(greeting,@"fixture-peer"));assert(GSent.count==all&&!GMark.reader.running);GPeer=@"fixture-peer";GQuestions=[NSMutableArray new];
 TIOInstallerCheckRead();GAnswer(4);all=GSent.count;GPeer=@"other glasses";TIOInstallerCheckStop();assert(GSent.count==all&&!GMark.reader.running);GPeer=@"fixture-peer";GQuestions=[NSMutableArray new];GRead(0xffffffff);

 // 6. Glasses that have answered and cannot read it: a stop of its own, not a wait. An answer already read stays while they are silent.
 GCaps=0;assert(TIOInstallerCheckStand()==TIOInstallerStandA);[GMark linkDown];GCaps=GCannot;assert(TIOInstallerCheckStand()==TIOInstallerStandNoCapability&&Says(@"ota.installer.noCapability")&&Gate());
 NSUInteger n=GSent.count;TIOInstallerCheckRead();assert(GSent.count==n&&TIOInstallerCheckStand()==TIOInstallerStandNoCapability);
 [NSFileManager.defaultManager removeItemAtURL:GBox error:nil];puts("PASS installer check: the request filter, a tap with and without the status, A, B, unclear, refused, dropped, stopped, no capability, only its own session, shut after every end");
}return 0;}
