#import "TDPhoneRun.h"
#import "TDPhoneReply.h"
#include "diagnostics.h"
#include "backup_word.h"
#include <assert.h>
static uint32_t SampleBuild=TD_BUILD_TMG4,SampleCaps=TD_CAPS_ALL,SampleDetent=0; // SampleDetent 0: the fixed value the caps imply
static NSData *Packet(TDCommand q,unsigned kind,unsigned state,int64_t net,uint64_t absolute){
 TDSample s={.build=SampleBuild,.kind=kind,.session=q.session,.sequence=q.sequence,.caps=SampleCaps,.detent=SampleDetent?SampleDetent:(SampleCaps&TD_CAP_MENU_CAROUSEL)?TK_DETENT_RAW:TK_DETENT_LEGACY,.extension_valid=7,.nand_total=128000,.nand_available=64000,.tile_generation=5,.language=1,.language_source=2,.settings_flags=3,.valid=1u<<TD_LV_USED};s.values[TD_LV_USED]=1024;memset(s.build_sha,0xab,32);
 if(state){s.extension_valid|=TD_EXT_CALIBRATION;s.calibration_state=state;s.calibration_window=q.session;s.calibration_elapsed=2000;s.calibration_samples=8;s.calibration_net=net;s.calibration_absolute=absolute;s.calibration_sequence=q.sequence;}
 uint8_t bytes[TD_WIRE_BYTES];assert(td_encode(&s,bytes,sizeof bytes));return [NSData dataWithBytes:bytes length:sizeof bytes];
}
static NSDictionary *Status(TDRuntimeSession *s){return s.status;}
static NSData *Carrier(NSData *raw){NSMutableString *hex=[NSMutableString new];const uint8_t *p=raw.bytes;for(NSUInteger i=0;i<raw.length;i++)[hex appendFormat:@"%02x",p[i]];NSData *json=[[NSString stringWithFormat:@"{\"cmd\":\"turbo_diagnostics_v1\",\"payload\":{\"data\":\"%@\"}}",hex]dataUsingEncoding:NSUTF8StringEncoding];assert(json.length==564);uint8_t head[]={8,1,16,6,26,0xb4,4};NSMutableData *out=[NSMutableData dataWithBytes:head length:7];[out appendData:json];return out;}
static NSDictionary *Event(NSData *raw){return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":@"peer-one",@"payload":Carrier(raw)}};}
static void LeaseOrdering(void){
 for(unsigned order=0;order<3;order++){
  __block double now=100;__block TDCommand command;__block unsigned sends=0;__block __weak TDRuntimeSession *weak=nil;
  TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"lease";} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand q){command=q;sends++;weak.fileBusy=YES;return YES;}];weak=r;assert([r beginCalibration]);TDCommand start=command;
  if(order==1){now=101;r.fileBusy=NO;}
  if(order<2){now=102;assert([r receive:Packet(start,TD_CALIBRATION,TK_ACTIVE,600,600) device:@"lease"]);if(order==0){now=110;r.fileBusy=NO;}now=130;assert(r.idleForOTA);[r finishCalibration];assert(!r.holdsLease&&sends==1&&[r.status[@"state"]isEqual:@"expired"]);}
  else{now=131;[r poll];assert(!r.holdsLease&&!r.idleForOTA&&r.fileBusy);r.fileBusy=NO;assert(r.holdsLease&&!r.idleForOTA&&sends==1);now=160.999;assert(!r.idleForOTA);now=161;assert(r.idleForOTA);[r finishCalibration];assert(!r.holdsLease&&sends==1);}
 }
 // A queued Finish must not be dispatched by a late terminal after known expiry.
 __block double now=100;__block TDCommand command;__block unsigned sends=0;__block __weak TDRuntimeSession *weak=nil;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"queue";} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand q){command=q;sends++;weak.fileBusy=YES;return YES;}];weak=r;assert([r beginCalibration]);now=102;assert([r receive:Packet(command,TD_CALIBRATION,TK_ACTIVE,600,600) device:@"queue"]);now=129;[r finishCalibration];assert(sends==1);now=131;r.fileBusy=NO;assert(sends==1&&r.idleForOTA&&!r.holdsLease);
}
// Caps accessors the layout and knob screens read. TMG7 (and older) glasses never report the TMG8 bit, TMG8 never the TMG9 bit (TD_CAP_KNOB_DETENT).
static void GlassesCaps(void){@autoreleasepool{
 for(unsigned tier=0;tier<3;tier++){ // 0 = TMG7, 1 = TMG8, 2 = TMG9
  BOOL tmg8=tier>=1,tmg9=tier==2;uint32_t caps=tier==2?TD_CAPS_TMG9:tier==1?TD_CAPS_TMG8:TD_CAPS_TMG6,detent=tier==2?450:tier==1?300:600;
  __block double now=100;__block TDCommand sent;__block NSString *peer=@"caps-peer";__block __weak TDRuntimeSession *weak=nil;
  TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return peer;} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand q){sent=q;weak.fileBusy=YES;return YES;}];weak=r;
  assert(r.glassesCaps==0&&!r.glassesReportTMG8Caps&&!r.glassesReportTMG9DetentCaps&&!r.glassesDetent&&!r.glassesFirmware); // nothing is known before a status sample
  assert([r query]);SampleBuild=TD_BUILD_TMG6;SampleCaps=caps;SampleDetent=tmg9?detent:0;now=101;
  assert([r receive:Packet(sent,TD_STATUS,0,0,0) device:peer]);
  assert(r.glassesCaps==SampleCaps&&r.glassesReportTMG8Caps==tmg8&&r.glassesReportTMG9DetentCaps==tmg9&&r.glassesDetent==detent&&(r.glassesCaps&TD_CAP_NAV_PASSING)&&[r.glassesFirmware isEqual:@"TMG6"]); // TMG6 to TMG9 share the build field
  assert([r.status[@"sample"][@"detent"] unsignedIntValue]==detent); // the live D is what the status reports
  assert([r glassesCapsAfter:101]==SampleCaps&&[r glassesCapsAfter:100]==SampleCaps&&[r glassesCapsAfter:101.5]==0); // only a sample that arrived at or after the time (MediaRuntime's latch)
  now=101+TDGlassesCapsFreshSeconds;assert(r.glassesCaps==SampleCaps&&r.glassesReportTMG8Caps==tmg8&&r.glassesReportTMG9DetentCaps==tmg9&&r.glassesDetent==detent); // still fresh at the edge
  now=101+TDGlassesCapsFreshSeconds+1;assert([r glassesCapsAfter:0]==0);assert(r.glassesCaps==0&&!r.glassesReportTMG8Caps&&!r.glassesReportTMG9DetentCaps&&!r.glassesDetent&&!r.glassesFirmware); // a stale sample (a reflash in between) says nothing, not even the TMG9 bit
  now=100;assert(r.glassesCaps==0&&!r.glassesReportTMG8Caps&&!r.glassesReportTMG9DetentCaps&&!r.glassesDetent); // a clock that went backwards is not fresh either
  now=102;peer=@"another-glasses";assert(r.glassesCaps==0&&!r.glassesReportTMG8Caps&&!r.glassesReportTMG9DetentCaps&&!r.glassesDetent&&!r.glassesFirmware); // another peer inherits nothing
 }
 // A TMG9 status with a D off the step grid or outside 300..600 is not a valid sample: it cannot be encoded, and a patched wire is refused by td_decode.
 {TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=1,.sequence=1,.caps=TD_CAPS_TMG9,.detent=450},d;uint8_t wire[TD_WIRE_BYTES];
  assert(td_encode(&s,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d)&&d.detent==450);
  for(uint32_t bad=0;bad<=700;bad++){s.detent=bad;assert(td_encode(&s,wire,sizeof wire)==(bad>=300&&bad<=600&&bad%50==0));}}
 SampleBuild=TD_BUILD_TMG4;SampleCaps=TD_CAPS_ALL;SampleDetent=0;
}}
static void RejectedStart(void){@autoreleasepool{
 __block double now=100;__block TDCommand sent;__block __weak TDRuntimeSession *weak=nil;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"host-peer";} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand q){sent=q;weak.fileBusy=YES;return YES;}];weak=r;
 assert([r beginCalibration]);TDSample s={.build=TD_BUILD_TMG4,.kind=TD_CALIBRATION,.session=sent.session,.sequence=sent.sequence,.caps=TD_CAPS_ALL,.detent=600,.calibration_result=TK_BLOCKED};
 uint8_t raw[TD_WIRE_BYTES];assert(td_encode(&s,raw,sizeof raw));now=101;assert([r receive:[NSData dataWithBytes:raw length:sizeof raw] device:@"host-peer"]);
 printf("REPRO refused START: state=%s pending=%d holdsLease=%d fileBusy=%d expected_lease=0\n",[r.status[@"state"]UTF8String],r.pending,r.holdsLease,r.fileBusy);bool bad=r.holdsLease;
 now=102;r.fileBusy=NO;printf("REPRO file terminal after refused START: holdsLease=%d idleForOTA=%d expected_lease=0 expected_idle=1\n",r.holdsLease,r.idleForOTA);bad|=r.holdsLease;
 now=131;printf("REPRO 31s after send: holdsLease=%d (deadline renewed by file terminal)\n",r.holdsLease);
 assert(!bad);
}}

// The backup word reaches the page's sample dictionary: a TMG24 peer says "not reported", a bit-17 peer gives the verdict and its numbers.
static void BackupWord(void){@autoreleasepool{
 __block TDCommand sent;__block __weak TDRuntimeSession *weak=nil;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"bk";} allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(TDCommand q){sent=q;return YES;}];weak=r;
 for(unsigned kind=0;kind<3;kind++){
  assert([r query]);TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=kind?TD_CAPS_BACKUP:TD_CAPS_TMG24,.detent=TK_DETENT_DEFAULT};
  if(kind==1){s.extension_valid=TD_EXT_BACKUP;s.backup=(TDBackupWord){.flags=TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME,.items=16,.members=7,.present=7,.bytes=13115972u,.free_kib=5000,.total_kib=18432,.ms=40};}
  if(kind==2){s.extension_valid=TD_EXT_BACKUP;s.backup=(TDBackupWord){.flags=TD_BK_VOLUME,.free_kib=18000,.total_kib=18432,.ms=3};}
  uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w));assert([r receive:[NSData dataWithBytes:w length:sizeof w] device:@"bk"]);
  NSDictionary *b=r.status[@"sample"][@"backup"];
  if(kind==0)assert(![b[@"reported"]boolValue]&&[b[@"verdict"]unsignedIntValue]==TD_BACKUP_CANNOT_TELL&&[b[@"reason"]unsignedIntValue]==TD_BKR_NOT_REPORTED&&!b[@"bytes"]);
  if(kind==1)assert([b[@"reported"]boolValue]&&[b[@"verdict"]unsignedIntValue]==TD_BACKUP_COMPLETE&&[b[@"bytes"]unsignedIntValue]==13115972u&&[b[@"total_kib"]unsignedIntValue]==18432&&[b[@"members"]unsignedIntValue]==7);
  if(kind==2)assert([b[@"verdict"]unsignedIntValue]==TD_BACKUP_MISSING&&[b[@"reason"]unsignedIntValue]==TD_BKR_NO_MANIFEST&&[b[@"free_kib"]unsignedIntValue]==18000);
 }
 (void)weak;
}}
// Caps bit 18 (this start runs on the embedded Bluetooth controller file) reaches the page as own_btc, alone and with the backup bit, and
// goes away with the next status without it.
static void SpareBluetooth(void){@autoreleasepool{
 __block TDCommand sent;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"sb";} allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(TDCommand q){sent=q;return YES;}];
 const uint32_t caps[]={TD_CAPS_TMG24,TD_CAPS_TMG24|TD_STATE_OWN_BTC,TD_CAPS_BACKUP,TD_CAPS_BACKUP|TD_STATE_OWN_BTC,TD_CAPS_BACKUP};
 for(unsigned i=0;i<sizeof caps/sizeof *caps;i++){
  assert([r query]);TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=caps[i],.detent=TK_DETENT_DEFAULT};
  uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w));assert([r receive:[NSData dataWithBytes:w length:sizeof w] device:@"sb"]);
  assert([r.status[@"sample"][@"own_btc"]isEqual:@((BOOL)(i==1||i==3))]);
 }
}}
int main(void){@autoreleasepool{
 BackupWord();SpareBluetooth();
 for(unsigned family=4;family<=6;family++){SampleBuild=(family<<16)|1;__block TDCommand q;TDRuntimeSession *check=[[TDRuntimeSession alloc]initWithPeer:^{return @"family";} allowed:^BOOL{return YES;} clock:^{return 100.;} send:^BOOL(TDCommand command){q=command;return YES;}];assert([check query]);assert([check receive:Packet(q,TD_STATUS,0,0,0) device:@"family"]);assert(([check.status[@"sample"][@"firmware"] isEqual:[NSString stringWithFormat:@"TMG%u",family]]));}SampleBuild=TD_BUILD_TMG4;
 RejectedStart();LeaseOrdering();GlassesCaps();
 __block NSString *peer=@"peer-one";__block BOOL allowed=YES;__block double now=100;__block TDCommand sent={0};__block unsigned sends=0;__block __weak TDRuntimeSession *weak=nil;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return peer;} allowed:^BOOL{return allowed;} clock:^{return now;} send:^BOOL(TDCommand q){sent=q;sends++;weak.fileBusy=YES;return YES;}];weak=r;
 assert([r query]&&r.pending&&r.fileBusy&&sent.op==TDQ_STATUS);unsigned pure_sends=sends;assert(![r idleForOTA]&&sends==pure_sends);TDCommand query=sent;TDCommand wrong=sent;wrong.sequence++;assert(![r receive:Packet(wrong,TD_STATUS,0,0,0) device:peer]);assert(![r receive:Packet(query,TD_STATUS,0,0,0) device:@"other"]);assert(![r receive:Packet(query,TD_SAMPLE,0,0,0) device:peer]);assert([r receive:Packet(query,TD_STATUS,0,0,0) device:peer]&&!r.pending&&!r.holdsLease);assert([Status(r)[@"sample"][@"nand_available"]unsignedLongLongValue]==64000);assert(![r query]&&sends==1);r.fileBusy=NO;
 assert([r beginCalibration]&&r.holdsLease&&r.pending);TDCommand start=sent;unsigned before=sends;[r finishCalibration];assert(sends==before);assert([r receive:Packet(start,TD_CALIBRATION,TK_ACTIVE,600,600) device:peer]&&!r.pending&&sends==before);r.fileBusy=NO;assert(sends==before+1&&sent.op==TDQ_KNOB_STOP&&r.pending);TDCommand stop=sent;assert(![r receive:Packet(start,TD_CALIBRATION,TK_ACTIVE,600,600) device:peer]);assert([r receive:Packet(stop,TD_CALIBRATION,TK_FINISHED,4800,4800) device:peer]&&!r.holdsLease);assert([Status(r)[@"estimate"]unsignedLongLongValue]==4800);r.fileBusy=NO;
 // File terminal before START reply is the opposite valid ordering.
 assert([r beginCalibration]);start=sent;r.fileBusy=NO;before=sends;[r finishCalibration];assert(sends==before);assert([r receive:Packet(start,TD_CALIBRATION,TK_ACTIVE,600,600) device:peer]&&sends==before+1);stop=sent;r.fileBusy=NO;assert(r.holdsLease);assert([r receive:Packet(stop,TD_CALIBRATION,TK_FINISHED,500,1500) device:peer]&&Status(r)[@"estimate"]==NSNull.null);
 assert([r beginCalibration]);start=sent;r.fileBusy=NO;now+=3;[r poll];assert(!r.pending&&r.holdsLease);assert(![r receive:Packet(start,TD_CALIBRATION,TK_ACTIVE,600,600) device:peer]);before=sends;now+=31;[r poll];assert(!r.holdsLease&&sends==before);
 assert([r beginCalibration]);start=sent;r.fileBusy=NO;assert([r receive:Packet(start,TD_CALIBRATION,TK_ACTIVE,600,600) device:peer]);before=sends;[r invalidate];assert(!r.pending&&r.holdsLease&&sends==before);assert(![r beginCalibration]);now+=31;[r poll];assert(!r.holdsLease);assert([r query]);before=sends;[r transportFailed];assert(!r.pending&&r.fileBusy&&! [r query]&&sends==before);r.fileBusy=NO;
 assert([r beginCalibration]);start=sent;r.fileBusy=NO;assert([r receive:Packet(start,TD_CALIBRATION,TK_ACTIVE,600,600) device:peer]);[r cancelCalibration];stop=sent;assert(stop.op==TDQ_KNOB_STOP);assert([r receive:Packet(stop,TD_CALIBRATION,TK_FINISHED,4800,4800) device:peer]&&Status(r)[@"estimate"]==NSNull.null);r.fileBusy=NO;
 assert([r beginCalibration]);peer=@"peer-two";[r poll];assert(!r.pending&&!r.holdsLease&&![r query]);assert([[Status(r)description]rangeOfString:@"peer-one"].location==NSNotFound);
 // A synchronous response cannot be overwritten when submission returns.
 __block __weak TDRuntimeSession *syncWeak=nil;TDRuntimeSession *sync=[[TDRuntimeSession alloc]initWithPeer:^{return @"sync";} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand q){syncWeak.fileBusy=YES;assert([syncWeak receive:Packet(q,TD_STATUS,0,0,0) device:@"sync"]);return YES;}];syncWeak=sync;assert([sync query]&&!sync.pending&&[sync.status[@"sample"]count]);
 TDPhoneStore *autoStore=[[TDPhoneStore alloc]initWithBuild:0 device:@"store"];assert([autoStore begin:12]);
 TDSample newer={.build=TD_BUILD_TMG5,.session=12,.sequence=1,.caps=TD_CAPS_TMG5,.detent=600};uint8_t newerWire[TD_WIRE_BYTES];assert(td_encode(&newer,newerWire,sizeof newerWire));assert([autoStore receive:[NSData dataWithBytes:newerWire length:sizeof newerWire] fromDevice:@"store"]);
 newer.build=TD_BUILD_TMG4;newer.caps=TD_CAPS_ALL;newer.sequence=2;assert(td_encode(&newer,newerWire,sizeof newerWire));assert(![autoStore receive:[NSData dataWithBytes:newerWire length:sizeof newerWire] fromDevice:@"store"]);[autoStore end];assert([autoStore begin:12]);assert([autoStore receive:[NSData dataWithBytes:newerWire length:sizeof newerWire] fromDevice:@"store"]);
 TDPhoneStore *store=[[TDPhoneStore alloc]initWithBuild:TD_BUILD_TMG4 device:@"store"];assert([store begin:11]);TDCommand sq={TDQ_START,11,1,600000};assert([store receive:Packet(sq,TD_SAMPLE,0,0,0) fromDevice:@"store"]&&store.count==1);sq.sequence=2;assert(![store receive:Packet(sq,TD_STATUS,0,0,0) fromDevice:@"store"]&&store.count==1);assert([store receive:Packet(sq,TD_SAMPLE,0,0,0) fromDevice:@"store"]&&store.count==2);
 NSData *raw=Packet((TDCommand){TDQ_STATUS,1,1,0},TD_STATUS,0,0,0);NSDictionary *event=Event(raw);assert([event[@"message"][@"payload"]length]==571&&[TDPhoneReply(event)isEqual:raw]);NSMutableData *bad=[event[@"message"][@"payload"]mutableCopy];((uint8_t *)bad.mutableBytes)[312]='A';assert(!TDPhoneReply(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"payload":bad}}));assert(!TDPhoneReply(@{}));
 NSLog(@"PASS runtime phone: kinds/correlation, both file-ACK orders, single queued finish, leases/uncertain ownership, synthetic-free estimate policy and strict 571-byte carrier");
}return 0;}
