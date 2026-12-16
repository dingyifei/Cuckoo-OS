// The lyrics lead in the real bridge's packets (MusicBridge.m): with no lead an OPEN and a CLOCK have the bytes written out below,
// with one only the position's four bytes differ; a change is one CLOCK and no OPEN, however quick the taps and whatever is in
// flight; a closed page gets nothing, and the next OPEN has the lead. The packet coder is replaced by a recorder (the other music
// groups test music.c's), the file link accepts and confirms at once when told to, and time is virtual.
#import "MusicBridge.h"
#import "ProtocolContext.h"
#import "TIOGlassesFileTransport.h"
#import "DisplayDiagnostics.h"
#include "MusicLead.h"
#include "music.h"
#include <stdio.h>
static unsigned Checks,Failed;
#define CHECK(x) do { Checks++; if(!(x)){Failed++;fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);} } while(0)

NSString *TIOProtocolDevice(void){return @"peer";}
TIOProtocolLink TIOProtocolLinkState(void){return TIOProtocolLinkUp;}
NSString *const TIOProtocolLinkDidChangeNotification=@"linkChange";
id TIOProtocolPlugin(TIOFeature feature){return nil;}
void TDPDiagConfigure(NSURL *url){}
void TDPDiagRecord(NSString *event,NSDictionary *numbers){}
typedef struct{unsigned op;uint32_t sid,gen,seq;}Head;
static Head Last;static unsigned Sent[TM_QUERY+1];static NSData *State;   // the last OPEN's or CLOCK's data
size_t tm_encode(void *dst,size_t cap,unsigned op,unsigned flags,uint32_t sid,uint32_t gen,uint32_t seq,uint32_t off,const void *data,size_t n){
 Last=(Head){op,sid,gen,seq};Sent[op]++;if(op==TM_OPEN||op==TM_CLOCK)State=[NSData dataWithBytes:data length:n];return n+32;
}
uint32_t tm_crc(const void *data,size_t n){return 0;}
bool tm_decode(const void *data,size_t n,TMPacket *q){return true;}
@implementation TIOGlassesFileTransport
- (instancetype)initWithRoot:(NSURL *)root device:(NSString *)device currentDevice:(NSString *(^)(void))current call:(BOOL(^)(NSString *,NSDictionary *,void(^)(id)))call fileName:(NSString *)fileName validator:(TIOGlassesFileValidator)validator{return [super init];}
- (void)send:(NSData *)packet task:(NSString *)task submitted:(TIOGlassesFileSubmitted)done{done(YES,@"native");}
- (void)cleanup:(NSString *)task{}
@end

static double Time=1000;static TMMusicBridge *Bridge;
static uint32_t Position,Lead;static BOOL Playing;
// The glasses confirm the packet in flight: file done, then the answer (TMA1, accepted or no session).
static void Answer(unsigned result){
 uint8_t raw[32]={'T','M','A','1',1,TM_ACK,result,3};uint32_t words[]={Last.sid,Last.gen,Last.seq};memcpy(raw+8,words,sizeof words);
 NSMutableString *hex=[NSMutableString new];for(unsigned i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_music_v1",@"payload":@{@"data":hex}} options:0 error:nil];
 NSMutableData *wire=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26,(uint8_t)json.length} length:6];[wire appendData:json];
 [Bridge consume:@{@"eventType":@"fileShareSuccess",@"device":@{@"id":@"peer"},@"taskId":@"native",@"fileName":@"turbo-music.tmu",@"role":@"sender"}];
 [Bridge consume:@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer",@"businessId":@15,@"payload":wire}}];
}
static void Run(double seconds){for(double end=Time+seconds;Time<end;Time+=.15){[Bridge pump];if(Bridge.busy)Answer(TM_OK);}}
static void Set(uint32_t lead){Lead=lead;[Bridge changed];}   // what the player does for a change on the playing song
static unsigned Total(void){unsigned n=0;for(unsigned i=0;i<=TM_QUERY;i++)n+=Sent[i];return n;}
static uint32_t At(void){const uint8_t *p=State.bytes;return p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}

int main(void){@autoreleasepool{
 Bridge=[TMMusicBridge new];Bridge.clock=^NSTimeInterval{return Time;};Position=61234;Playing=YES;
 Bridge.snapshot=^NSDictionary *{return @{@"title":@"Song",@"artist":@"Artist",@"position":@(TMLeadPosition(Position,Lead)),@"duration":@200000,@"playing":@(Playing),@"mode":@2,@"request":@9};};
 // No lead: the bytes of the state, written out. 61234 = 0xef32, 200000 = 0x30d40.
 uint8_t today[TM_STATE_BYTES]={0x32,0xef,0,0, 0x40,0x0d,3,0, 1,2,0,0, 9,0,0,0};memcpy(today+16,"Song",4);memcpy(today+112,"Artist",6);
 NSData *plain=[NSData dataWithBytes:today length:sizeof today];
 [Bridge openWithCover:nil lyrics:@[@{@"ms":@0,@"text":@"one"}]];CHECK(Sent[TM_OPEN]==1&&[State isEqual:plain]);Run(2);
 CHECK(Sent[TM_LYRICS]==1&&Total()==2);State=nil;Set(0);Run(1);CHECK(Sent[TM_CLOCK]==1&&[State isEqual:plain]);
 // A lead of 500 ms moves the four bytes of the position and no other: 61734 = 0xf126.
 today[0]=0x26;today[1]=0xf1;NSData *led=[NSData dataWithBytes:today length:sizeof today];
 unsigned all=Total();Set(500);Run(5);CHECK(Total()==all+1&&Sent[TM_CLOCK]==2&&[State isEqual:led]);
 // The next keepalive carries it too.
 Run(16);CHECK(Sent[TM_CLOCK]==3&&[State isEqual:led]);

 // Three settled changes while a packet is in flight: one CLOCK after it, with the last value.
 all=Total();Set(750);CHECK(Bridge.busy&&Total()==all+1);Set(1000);Set(1250);Set(1500);CHECK(Total()==all+1);
 Run(5);CHECK(Total()==all+2&&At()==62734&&Sent[TM_OPEN]==1);

 // A new song's OPEN still waits behind that packet: it goes out with the new lead, and no CLOCK follows it.
 Set(1750);CHECK(Bridge.busy);Position=0;[Bridge openWithCover:nil lyrics:nil];all=Total();Set(2000);Run(5);
 CHECK(Total()==all+1&&Sent[TM_OPEN]==2&&Last.op==TM_OPEN&&At()==2000);

 // The page was closed on the lens and the phone has not heard of it: the CLOCK is answered "no session" and the bridge goes
 // quiet. Closed, a change sends nothing; the next OPEN has the lead as it is then.
 all=Total();Set(2250);CHECK(Total()==all+1);Answer(TM_NO_SESSION);CHECK(!Bridge.active);
 Set(2500);Run(30);CHECK(Total()==all+1&&Sent[TM_OPEN]==2);
 [Bridge reopen];CHECK(Sent[TM_OPEN]==3&&At()==2500);

 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];   // the bridge's session counter
 if(Failed){fprintf(stderr,"music-lead-packets: %u of %u checks failed\n",Failed,Checks);return 1;}
 printf("music-lead-packets: PASS (%u checks)\n",Checks);
}return 0;}
