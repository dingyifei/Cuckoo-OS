#import "TDPhoneRun.h"
#import "TDPhoneReply.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#include "backup_word.h"
#include <assert.h>
static uint32_t SampleCaps=TD_CAPS_SENT,SampleDetent=0; // SampleDetent 0: the fixed value the caps imply
static uint8_t SampleSource=2; // where the language is from (lang_flag.h)
static NSData *Packet(TDCommand q,unsigned kind,unsigned state,int64_t net,uint64_t absolute){
 TDSample s={.build=TD_BUILD_TMG6,.kind=kind,.session=q.session,.sequence=q.sequence,.caps=SampleCaps,.detent=SampleDetent?SampleDetent:(SampleCaps&TD_CAP_KNOB_DETENT)?TK_DETENT_DEFAULT:(SampleCaps&TD_CAP_MENU_CAROUSEL)?TK_DETENT_RAW:TK_DETENT_LEGACY,.extension_valid=7,.nand_total=128000,.nand_available=64000,.tile_generation=5,.language=1,.language_source=SampleSource,.settings_flags=3,.valid=1u<<TD_LV_USED};s.values[TD_LV_USED]=1024;memset(s.build_sha,0xab,32);
 if(state){s.extension_valid|=TD_EXT_CALIBRATION;s.calibration_state=state;s.calibration_window=q.session;s.calibration_elapsed=2000;s.calibration_samples=8;s.calibration_net=net;s.calibration_absolute=absolute;s.calibration_sequence=q.sequence;}
 uint8_t bytes[TD_WIRE_BYTES];assert(td_encode(&s,bytes,sizeof bytes));return [NSData dataWithBytes:bytes length:sizeof bytes];
}
// A status as TMG4 or TMG5 sent it: a good packet with the old build, name, abilities and wheel step, and a right checksum.
static NSData *OldFormat(TDCommand q,unsigned family,unsigned kind){
 NSMutableData *d=[Packet(q,kind,0,0,0) mutableCopy];uint8_t *p=d.mutableBytes;
 uint32_t build=family<<16|1,caps=family==5?TD_CAPS_TMG5:TD_CAPS_ALL,detent=TK_DETENT_LEGACY;
 memcpy(p+28,&build,4);p[127]=(uint8_t)('0'+family);memcpy(p+160,&caps,4);memcpy(p+188,&detent,4);
 uint32_t crc=td_crc(p,252);memcpy(p+252,&crc,4);return d;
}
static NSDictionary *Status(TDRuntimeSession *s){return s.status;}
// The one command a host without features may send (TDPhoneBridge.m Passes). Of the five commands of command.h only the status
// question is one; a changed, cut or lengthened copy of it is none either.
static void StatusQuestionOnly(void){
 const TDCommand commands[]={{TDQ_START,7,1,600000},{TDQ_STOP,7,2,0},{TDQ_STATUS,7,1,0},{TDQ_KNOB_START,7,1,TK_MAX_LEASE_MS},{TDQ_KNOB_STOP,7,2,0}};unsigned passed=0;
 for(unsigned i=0;i<5;i++){
  uint8_t raw[TDQ_BYTES];assert(td_command_encode(commands[i],raw,sizeof raw));NSData *packet=[NSData dataWithBytes:raw length:sizeof raw];
  BOOL status=commands[i].op==TDQ_STATUS;assert(TDStatusQuestion(packet)==status);passed+=status;
  if(!status)continue;
  for(NSUInteger at=0;at<sizeof raw;at++){NSMutableData *bad=[packet mutableCopy];((uint8_t *)bad.mutableBytes)[at]^=1;assert(!TDStatusQuestion(bad));}
  assert(!TDStatusQuestion([packet subdataWithRange:NSMakeRange(0,23)]));NSMutableData *more=[packet mutableCopy];[more appendBytes:"" length:1];assert(!TDStatusQuestion(more));
 }
 assert(passed==1&&!TDStatusQuestion(nil)&&!TDStatusQuestion((NSData *)@"status"));
}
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
  assert([r query]);SampleCaps=caps;SampleDetent=tmg9?detent:0;now=101;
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
 SampleCaps=TD_CAPS_SENT;SampleDetent=0;
}}
static void RejectedStart(void){@autoreleasepool{
 __block double now=100;__block TDCommand sent;__block __weak TDRuntimeSession *weak=nil;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"host-peer";} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand q){sent=q;weak.fileBusy=YES;return YES;}];weak=r;
 assert([r beginCalibration]);TDSample s={.build=TD_BUILD_TMG6,.kind=TD_CALIBRATION,.session=sent.session,.sequence=sent.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT,.calibration_result=TK_BLOCKED};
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
  assert([r query]);TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=kind?TD_CAPS_SENT:TD_CAPS_TMG24,.detent=TK_DETENT_DEFAULT};
  if(kind==1){s.extension_valid=TD_EXT_BACKUP;s.backup=(TDBackupWord){.flags=TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME,.items=16,.members=7,.present=7,.bytes=13115972u,.free_kib=5000,.total_kib=18432,.ms=40};}
  if(kind==2){s.extension_valid=TD_EXT_BACKUP;s.backup=(TDBackupWord){.flags=TD_BK_VOLUME,.free_kib=18000,.total_kib=18432,.ms=3};}
  uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w));assert([r receive:[NSData dataWithBytes:w length:sizeof w] device:@"bk"]);
  NSDictionary *b=r.status[@"backup"];
  if(kind==0)assert(![b[@"reported"]boolValue]&&[b[@"verdict"]unsignedIntValue]==TD_BACKUP_CANNOT_TELL&&[b[@"reason"]unsignedIntValue]==TD_BKR_NOT_REPORTED&&!b[@"bytes"]);
  if(kind==1)assert([b[@"reported"]boolValue]&&[b[@"verdict"]unsignedIntValue]==TD_BACKUP_COMPLETE&&[b[@"bytes"]unsignedIntValue]==13115972u&&[b[@"total_kib"]unsignedIntValue]==18432&&[b[@"members"]unsignedIntValue]==7);
  if(kind==2)assert([b[@"verdict"]unsignedIntValue]==TD_BACKUP_MISSING&&[b[@"reason"]unsignedIntValue]==TD_BKR_NO_MANIFEST&&[b[@"free_kib"]unsignedIntValue]==18000);
 }
 (void)weak;
}}
// A verdict is shown only while it answers the last status question on this connection. Every way out of that leaves "older" and the
// time, never a verdict or a number; the next answer brings the verdict back.
static void BackupAge(void){@autoreleasepool{
 const TDBackupWord whole={.flags=TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME,.items=16,.members=7,.present=7,.bytes=13115972u,.free_kib=5000,.total_kib=18432,.ms=40};
 for(unsigned way=0;way<11;way++){
  __block TDCommand sent;__block double now=100;__block BOOL allowed=YES,send=YES;__block NSString *peer=@"age";
  TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return peer;} allowed:^BOOL{return allowed;} clock:^{return now;} send:^BOOL(TDCommand q){sent=q;return send;}];
  NSData *(^reply)(unsigned)=^NSData *(unsigned result){TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT,.calibration_result=result};
   if(result==TK_OK){s.extension_valid=TD_EXT_BACKUP;s.backup=whole;}uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w));return [NSData dataWithBytes:w length:sizeof w];};
  assert(![r.status[@"backup"]count]&&[TDBackupHeadline(r.status[@"backup"])isEqual:@"backup.verdict.notChecked"]);NSDate *before=NSDate.date;
  assert([r query]&&[r receive:reply(TK_OK) device:@"age"]);assert([r.status[@"backup"][@"verdict"]unsignedIntValue]==TD_BACKUP_COMPLETE);
  now=160;assert([r.status[@"backup"][@"verdict"]unsignedIntValue]==TD_BACKUP_COMPLETE); // time alone does not end it while the connection stands
  switch(way){
   case 0:assert([r query]);break;                                             // asked again, no answer yet
   case 1:assert([r query]);now=176;break;                                     // no answer in time
   case 2:assert([r query]&&[r receive:reply(TK_BLOCKED) device:@"age"]);break; // the glasses refused
   case 3:send=NO;assert(![r query]);break;                                    // could not be sent
   case 4:r.fileBusy=YES;assert(![r query]);break;                             // refused here: a file is under way
   case 5:[r transportFailed];break;
   case 6:[r linkChanged:YES];break;                                           // out of range, a restart
   case 7:[r linkChanged:NO];break;                                            // back: perhaps restarted or updated
   case 8:allowed=NO;break;                                                    // an update started, or the app is not in front
   case 9:[r invalidate];break;                                                // background
   case 10:assert([r query]);[r linkChanged:YES];assert([r receive:reply(TK_OK) device:@"age"]);break; // the answer is from before the drop
  }
  NSDictionary *b=r.status[@"backup"];
  if(way==0){assert([b isEqual:@{@"asking":@YES}]&&[TDBackupHeadline(b)isEqual:@"backup.verdict.notChecked"]);[r linkChanged:YES];b=r.status[@"backup"];} // no time while a refresh simply runs; a link drop meanwhile brings it
  if(!([b[@"older"]boolValue]&&!b[@"verdict"]&&!b[@"flags"]&&!b[@"present"]&&[b[@"read_at"]timeIntervalSinceDate:before]>=0)){fprintf(stderr,"way %u: %s\n",way,b.description.UTF8String);abort();}
  assert([TDBackupHeadline(b)isEqual:@"backup.verdict.notChecked"]&&b.count==2); // "older" and the time: nothing else of the old answer can reach the page
  allowed=send=YES;r.fileBusy=NO;now=200;[r poll];assert([r query]&&[r receive:reply(TK_OK) device:@"age"]&&[r.status[@"backup"][@"verdict"]unsignedIntValue]==TD_BACKUP_COMPLETE);
  peer=@"other";assert(![r.status[@"backup"]count]); // other glasses inherit nothing, not even the time
 }
}}
// What the detail rows may claim: "Not found" and "Done" only when the glasses could check.
static void BackupKnown(void){@autoreleasepool{
 const struct {uint32_t flags;BOOL manifest,adopt;} rows[]={
  {TD_BK_VOLUME,YES,YES},{0,NO,NO},{TD_BK_UNSURE,NO,NO},{TD_BK_VOLUME|TD_BK_UNSURE,NO,NO},{TD_BK_MANIFEST|TD_BK_VOLUME|TD_BK_UNSURE,YES,NO},
  {TD_BK_MANIFEST|TD_BK_TOO_BIG,YES,YES},{TD_BK_UNSURE|TD_BK_ADOPTING,NO,YES},{TD_BK_VOLUME|TD_BK_ADOPT_OWED,YES,YES}};
 for(unsigned i=0;i<sizeof rows/sizeof *rows;i++){
  __block TDCommand sent;TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"kn";} allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(TDCommand q){sent=q;return YES;}];assert([r query]);
  TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT,.extension_valid=TD_EXT_BACKUP};
  s.backup.flags=rows[i].flags;if(rows[i].flags&TD_BK_VOLUME){s.backup.free_kib=5000;s.backup.total_kib=18432;}
  uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w)&&[r receive:[NSData dataWithBytes:w length:sizeof w] device:@"kn"]);
  NSDictionary *b=r.status[@"backup"];assert([b[@"manifest_known"]boolValue]==rows[i].manifest&&[b[@"adopt_known"]boolValue]==rows[i].adopt);
  if(rows[i].flags&TD_BK_UNSURE)assert([TDBackupHeadline(b)isEqual:@"backup.verdict.cannotTell"]); // a fresh answer that is unsure
 }
}}
// Caps bit 18 (this start runs on the embedded Bluetooth controller file) reaches the page as the spare-file line, alone and with the backup bit, and
// goes away with the next status without it.
static void SpareBluetooth(void){@autoreleasepool{
 __block TDCommand sent;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"sb";} allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(TDCommand q){sent=q;return YES;}];
 const uint32_t caps[]={TD_CAPS_TMG24,TD_CAPS_TMG24|TD_STATE_OWN_BTC,TD_CAPS_SENT,TD_CAPS_SENT|TD_STATE_OWN_BTC,TD_CAPS_SENT};
 for(unsigned i=0;i<sizeof caps/sizeof *caps;i++){
  assert([r query]);TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=caps[i],.detent=TK_DETENT_DEFAULT};
  uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w));assert([r receive:[NSData dataWithBytes:w length:sizeof w] device:@"sb"]);
  assert((TDSpareBluetoothText(r.status)!=nil)==(i==1||i==3));
 }
 // The warning outlives its answer, with the time; a new answer without the bit or other glasses end it.
 for(unsigned way=0;way<6;way++){
  __block TDCommand q0;__block double now=100;__block NSString *peer=@"sb";__block BOOL allowed=YES;
  TDRuntimeSession *o=[[TDRuntimeSession alloc]initWithPeer:^{return peer;} allowed:^BOOL{return allowed;} clock:^{return now;} send:^BOOL(TDCommand q){q0=q;return YES;}];
  void (^answer)(uint32_t,unsigned)=^(uint32_t bits,unsigned result){TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=q0.session,.sequence=q0.sequence,.caps=bits,.detent=TK_DETENT_DEFAULT,.calibration_result=result};
   uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w)&&[o receive:[NSData dataWithBytes:w length:sizeof w] device:@"sb"]);};
  assert([o query]);answer(TD_CAPS_TMG24|TD_STATE_OWN_BTC,TK_OK);NSString *fresh=TDSpareBluetoothText(o.status);assert([fresh isEqual:TIOText(@"runtime.bluetooth.spare")]);NSDate *at=o.status[@"spare"][@"read_at"];
  switch(way){case 0:[o linkChanged:YES];break;case 1:[o linkChanged:NO];break;case 2:assert([o query]);now=116;break;case 3:assert([o query]);answer(TD_CAPS_TMG24,TK_BLOCKED);break;case 4:[o invalidate];break;case 5:allowed=NO;break;}
  NSString *old=TDSpareBluetoothText(o.status);
  if(!(old&&![old isEqual:fresh]&&[old containsString:TDReadTime(at)])){fprintf(stderr,"spare way %u: %s\n",way,old.UTF8String);abort();}
  allowed=YES;now=200;[o poll];assert([o query]);answer(TD_CAPS_TMG24|TD_STATE_OWN_BTC,TK_OK);assert([TDSpareBluetoothText(o.status)isEqual:fresh]);
  if(way&1){assert([o query]);answer(TD_CAPS_TMG24,TK_OK);}else peer=@"other";
  assert(!TDSpareBluetoothText(o.status));
 }
}}
// The wear-chip check of TMG27 up to 1.0.7.22.1 (caps bit 21): its line for every result those glasses can send, and no line from glasses without it,
// as newer firmware is.
static void WearCheck(void){@autoreleasepool{
 const uint32_t all=TW_S_CONTROLS|TW_S_BUSES|TW_S_AFTER,hit=1u|1u<<5|(0x2Bu-0x28u)<<7|TW_W_WHO_OK|TW_W_REV_OK|0x20u<<16|0x22u<<24;
 const struct {BOOL probe,word;uint32_t w,f;const char *key;const char *has[4];} rows[]={
  {NO,NO,0,0,NULL,{0}},{YES,NO,0,0,"runtime.wear.pending",{0}},{YES,YES,0,all,"runtime.wear.none",{0}},
  {YES,YES,hit,all,NULL,{"port 1","0x2B","0x20","0x22"}},{YES,YES,hit&~(0x22u<<24|TW_W_REV_OK),all|TW_S_TIME,NULL,{"port 1","0x2B","0x20","revision not read"}},
  {YES,YES,0,TW_S_BUSES|TW_S_AW,"runtime.wear.controls",{0}},{YES,YES,0,TW_S_CONTROLS|TW_S_AFTER|TW_S_BUS0,"runtime.wear.bus",{0}},{YES,YES,0,all|TW_S_TIME,"runtime.wear.time",{0}},
  {YES,YES,0,all&~TW_S_AFTER,"runtime.wear.none",{0}}};
 __block TDCommand sent;__block NSString *peer=@"wear";TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return peer;} allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(TDCommand q){sent=q;return YES;}];
 assert(!TDWearText(r.status[@"sample"]));NSString *before=TIOUILanguage();TIOSetUILanguageOverride(@"en");
 for(unsigned i=0;i<sizeof rows/sizeof *rows;i++){
  assert([r query]);TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=rows[i].probe?TD_CAPS_SENT|TD_CAP_WEAR_PROBE:TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT,.extension_valid=rows[i].word?TD_EXT_WEAR:0,.wear={rows[i].w,(uint8_t)rows[i].f}};
  uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w)&&[r receive:[NSData dataWithBytes:w length:sizeof w] device:@"wear"]);
  NSString *text=TDWearText(r.status[@"sample"]),*after=TIOText(@"runtime.wear.after");
  if(!rows[i].probe){assert(!text);continue;}
  if(rows[i].key)assert([text hasPrefix:TIOText(@(rows[i].key))]);
  for(unsigned k=0;k<4;k++)if(rows[i].has[k])if(![text containsString:@(rows[i].has[k])]){fprintf(stderr,"wear %u: %s\n",i,text.UTF8String);abort();}
  assert([text hasSuffix:after]==(rows[i].word&&!(rows[i].f&TW_S_AFTER)));
 }
 // The refresh state of the backup and the wear word share one status and don't disturb each other.
 assert([r query]);TDSample both={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=TD_CAPS_SENT|TD_CAP_WEAR_PROBE,.detent=TK_DETENT_DEFAULT,.extension_valid=TD_EXT_BACKUP|TD_EXT_WEAR,.wear={0,(uint8_t)all}};
 both.backup=(TDBackupWord){.flags=TD_BK_VOLUME,.free_kib=18300,.total_kib=18432};td_backup_refresh_put(&both.backup,TD_RF_RUNNING);
 uint8_t w[TD_WIRE_BYTES];assert(td_encode(&both,w,sizeof w)&&[r receive:[NSData dataWithBytes:w length:sizeof w] device:@"wear"]);
 assert(r.backupRefresh==TD_RF_RUNNING&&[TDWearText(r.status[@"sample"])isEqual:TIOText(@"runtime.wear.none")]);
 peer=@"other";assert(!TDWearText(r.status[@"sample"]));TIOSetUILanguageOverride(before);   // other glasses inherit nothing
}}
// The build that may be named is the last answer's, and only while it answers the last question on this connection. Every way out of that
// takes it away, also where status[@"identity"] still holds the code: the glasses may have been updated meanwhile.
static void CurrentBuild(void){@autoreleasepool{
 NSString *hex=[@"" stringByPaddingToLength:64 withString:@"ab" startingAtIndex:0],*zeros=[@"" stringByPaddingToLength:64 withString:@"0" startingAtIndex:0];
 for(unsigned way=0;way<14;way++){
  __block TDCommand sent;__block double now=100;__block BOOL allowed=YES,send=YES;__block NSString *peer=@"build";
  TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return peer;} allowed:^BOOL{return allowed;} clock:^{return now;} send:^BOOL(TDCommand q){sent=q;return send;}];
  BOOL (^answer)(uint8_t,unsigned)=^BOOL(uint8_t byte,unsigned result){TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=sent.session,.sequence=sent.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT,.calibration_result=result};memset(s.build_sha,byte,32);
   uint8_t w[TD_WIRE_BYTES];assert(td_encode(&s,w,sizeof w));return [r receive:[NSData dataWithBytes:w length:sizeof w] device:@"build"];};
  assert(!r.currentBuild&&[r query]&&!r.currentBuild&&answer(0xab,way&1?TK_BLOCKED:TK_OK)&&[r.currentBuild isEqual:hex]);   // "blocked" names the build too
  now=160;assert([r.currentBuild isEqual:hex]);   // time alone doesn't end it
  BOOL kept=NO;   // the session still holds the code for its other users
  switch(way){
   case 0:assert([r query]);kept=YES;break;                                     // asked again, no answer yet
   case 1:assert([r query]);[r transportFailed];kept=YES;break;                 // the file failed
   case 2:assert([r query]);[r fileNotAccepted];kept=YES;break;
   case 3:assert([r query]);[r fileDelivered];now=164;break;                    // no answer in time
   case 4:assert([r query]);now=176;kept=YES;break;                             // no word of the file for 15 s
   case 5:send=NO;assert(![r query]);kept=YES;break;                            // could not be sent
   case 6:r.fileBusy=YES;assert(![r query]);kept=YES;break;                     // refused here: a file is under way
   case 7:[r linkChanged:YES];kept=YES;break;                                   // out of range, a restart
   case 8:[r linkChanged:NO];kept=YES;break;                                    // back: perhaps restarted or updated
   case 9:allowed=NO;kept=YES;break;                                            // an install stage, or the app is not in front
   case 10:[r invalidate];kept=YES;break;                                       // background
   case 11:peer=@"other";break;                                                 // other glasses
   case 12:assert([r query]);[r linkChanged:YES];assert(answer(0xab,TK_OK));kept=YES;break;   // the answer is from before the drop
   case 13:{__block NSString *told=nil;r.ended=^(TDStatusEnding e,NSString *build,BOOL tapped){(void)e;(void)tapped;told=build;};
    assert([r query]&&answer(0,TK_OK)&&[told isEqual:zeros]);kept=YES;break;}   // zeros name no build; the memory of known glasses is told all the same
  }
  if(r.currentBuild||([r.status[@"identity"][@"build"]length]==64)!=kept){fprintf(stderr,"build way %u: %s, %s\n",way,r.currentBuild.UTF8String,[r.status[@"identity"]description].UTF8String);abort();}
  peer=@"build";allowed=send=YES;r.fileBusy=NO;now=200;[r poll];if(r.pending)[r transportFailed];r.ended=nil;
  assert(!r.currentBuild&&[r query]&&answer(0xab,TK_OK)&&[r.currentBuild isEqual:hex]);   // the next answer brings it back
  // The one told of the answer sees the build, and when it asks again at once the build is gone after that.
  __weak TDRuntimeSession *weak=r;__block NSString *seen=nil;r.ended=^(TDStatusEnding e,NSString *build,BOOL tapped){(void)build;(void)tapped;if(e!=TDStatusAnswered)return;seen=weak.currentBuild;assert([weak query]);};
  assert([r query]&&answer(0xab,TK_OK)&&[seen isEqual:hex]&&r.pending&&!r.currentBuild);
 }
}}
// Glasses on TMG4 or TMG5 count as glasses that don't answer: their status is refused, the question stays open and nothing of it is kept.
static void OldFormatsRefused(void){
 for(unsigned family=4;family<=5;family++){
  __block TDCommand q;TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"family";} allowed:^BOOL{return YES;} clock:^{return 100.;} send:^BOOL(TDCommand c){q=c;return YES;}];
  assert([r query]&&![r receive:OldFormat(q,family,TD_STATUS) device:@"family"]&&r.pending&&!r.glassesCaps&&!r.glassesFirmware&&![r.status[@"sample"]count]);
  assert([r receive:Packet(q,TD_STATUS,0,0,0) device:@"family"]&&!r.pending&&r.glassesCaps==TD_CAPS_SENT&&[r.glassesFirmware isEqual:@"TMG6"]&&[r.status[@"sample"][@"firmware"]isEqual:@"TMG6"]);
 }
}
// Going to the background or a link change with no measurement under way cancels none, and the page must not say so.
static void StateAfterInvalidate(void){
 __block NSString *peer=@"state";__block TDCommand q;__block double now=100;TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return peer;} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand c){q=c;return YES;}];
 [r invalidate];assert([r.status[@"state"] isEqual:@"idle"]);assert([r query]);[r invalidate];assert([r.status[@"state"] isEqual:@"idle"]&&!r.pending);
 assert([r query]);assert([r receive:Packet(q,TD_STATUS,TK_ABSENT,600,600) device:peer]&&[r.status[@"state"] isEqual:@"ready"]);[r invalidate];assert([r.status[@"state"] isEqual:@"unavailable"]);
 assert([r beginCalibration]);[r invalidate];assert([r.status[@"state"] isEqual:@"canceled"]);peer=@"other";
}
// How a status question ends, and what the memory of known glasses is told (TDPhoneBridge.m hands `ended` on).
static void Endings(void){@autoreleasepool{
 __block NSString *peer=@"end";__block TDCommand q;__block double now=100;__block BOOL allowed=YES,sends=YES,open=YES;__block unsigned sent=0;NSMutableArray *ends=[NSMutableArray new];
 TDRuntimeSession *(^fresh)(void)=^TDRuntimeSession *{
  now=100;allowed=sends=open=YES;sent=0;peer=@"end";[ends removeAllObjects];
  TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return peer;} allowed:^BOOL{return allowed;} clock:^{return now;} send:^BOOL(TDCommand c){q=c;sent+=sends;return sends;}];
  r.open=^BOOL{return open;};r.ended=^(TDStatusEnding e,NSString *build,BOOL tapped){[ends addObject:@[@(e),build?:@"",@(tapped)]];};return r;};
 NSString *hex=[@"" stringByPaddingToLength:64 withString:@"ab" startingAtIndex:0];
 BOOL (^last)(TDRuntimeSession *,TDStatusEnding,NSString *,BOOL)=^BOOL(TDRuntimeSession *r,TDStatusEnding e,NSString *build,BOOL tapped){return ends.count==1&&[ends[0] isEqual:(@[@(e),build,@(tapped)])]&&r.ending==e&&!r.pending&&r.unanswered==(e!=TDStatusAnswered);};
 // Answered: before the file's end, a moment before the 3 s after it are over, and "blocked", which names the build too.
 TDRuntimeSession *r=fresh();assert(r.ending==TDStatusNotEnded&&!r.unanswered&&[r ask]&&sent==1&&[r receive:Packet(q,TD_STATUS,0,0,0) device:peer]&&last(r,TDStatusAnswered,hex,YES));
 r=fresh();assert([r ask]);now=105;[r fileDelivered];now=107.9;assert(r.pending&&[r receive:Packet(q,TD_STATUS,0,0,0) device:peer]&&last(r,TDStatusAnswered,hex,YES));
 r=fresh();assert([r ask]);TDSample blocked={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=q.session,.sequence=q.sequence,.caps=TD_CAPS_SENT,.detent=TK_DETENT_DEFAULT,.calibration_result=TK_BLOCKED};memset(blocked.build_sha,0xab,32);
 uint8_t wire[TD_WIRE_BYTES];assert(td_encode(&blocked,wire,sizeof wire)&&[r receive:[NSData dataWithBytes:wire length:sizeof wire] device:peer]&&last(r,TDStatusAnswered,hex,YES)&&[r.status[@"state"] isEqual:@"blocked"]);
 // `refused` says so while that answer counts: not while the next question is out, after a lost link, for other glasses or once they answer in full.
 void (^refuse)(void)=^{TDSample s=blocked;s.session=q.session;s.sequence=q.sequence;uint8_t b[TD_WIRE_BYTES];assert(td_encode(&s,b,sizeof b)&&[r receive:[NSData dataWithBytes:b length:sizeof b] device:peer]);};
 assert(r.refused&&[r ask]&&!r.refused);refuse();assert(r.refused&&[r ask]&&[r receive:Packet(q,TD_STATUS,0,0,0) device:peer]&&!r.refused);
 assert([r ask]);refuse();assert(r.refused);[r linkChanged:YES];assert(!r.refused);[r linkChanged:NO];assert(!r.refused);
 assert([r ask]);refuse();assert(r.refused);peer=@"other";assert(!r.refused);peer=@"end";
 assert([r ask]);refuse();assert(r.refused&&[r ask]);[r fileDelivered];now+=3;assert(!r.refused&&r.ending==TDStatusSilent);
 // Silent: the file arrived and 3 s went by. A second word about the file does not give more time, and a late answer counts for nothing.
 r=fresh();assert([r ask]);now=110;[r fileDelivered];now=112;[r fileDelivered];now=113;[r poll];assert(last(r,TDStatusSilent,@"",YES)&&![r receive:Packet(q,TD_STATUS,0,0,0) device:peer]&&ends.count==1);
 // It also takes the firmware's name and code away; a question that failed on our side leaves them, and the next answer brings them back.
 r=fresh();assert([r ask]&&[r receive:Packet(q,TD_STATUS,0,0,0) device:peer]&&[r.status[@"identity"][@"build"] isEqual:hex]);
 assert([r ask]);[r transportFailed];assert(r.ending==TDStatusNotDelivered&&[r.status[@"identity"][@"build"] isEqual:hex]);
 assert([r ask]);[r fileDelivered];now+=3;[r poll];assert(r.ending==TDStatusSilent&&![r.status[@"identity"] count]);
 assert([r ask]&&[r receive:Packet(q,TD_STATUS,0,0,0) device:peer]&&[r.status[@"identity"][@"build"] isEqual:hex]);
 // Stuck: no word of the file for 15 s, or RayNeo did not accept it. Not delivered: the file failed.
 r=fresh();assert([r ask]);now=114.9;[r poll];assert(r.pending&&!r.idleForOTA&&!ends.count);now=115;[r poll];assert(last(r,TDStatusStuck,@"",YES));
 r=fresh();assert([r ask]);[r fileNotAccepted];assert(last(r,TDStatusStuck,@"",YES));
 r=fresh();assert([r ask]);[r transportFailed];assert(last(r,TDStatusNotDelivered,@"",YES));
 // Interrupted: nothing was sent, the app left the front, the link went down (an answer after that names no build).
 r=fresh();sends=NO;assert(![r ask]&&last(r,TDStatusInterrupted,@"",YES));
 r=fresh();assert([r ask]);allowed=NO;[r poll];assert(last(r,TDStatusInterrupted,@"",YES));
 r=fresh();assert([r ask]);[r fileDelivered];[r linkChanged:YES];[r linkChanged:NO];now=103;[r poll];assert(last(r,TDStatusInterrupted,@"",YES));
 r=fresh();assert([r ask]);[r linkChanged:YES];assert([r receive:Packet(q,TD_STATUS,0,0,0) device:peer]&&last(r,TDStatusAnswered,@"",YES));
 r=fresh();assert([r ask]);peer=@"other";[r poll];assert(!ends.count&&r.ending==TDStatusNotEnded&&!r.unanswered);   // other glasses were asked nothing
 // Closed: the automatic question is refused and changes nothing; the tapped one goes out.
 r=fresh();open=NO;assert(![r query]&&!sent&&!r.pending&&r.ending==TDStatusNotEnded&&[r ask]&&sent==1);
 // A tap while an automatic question is out: nothing more is sent, and it counts as tapped. The next automatic one doesn't.
 r=fresh();assert([r query]&&[r ask]&&sent==1);[r fileDelivered];now=103;[r poll];assert(last(r,TDStatusSilent,@"",YES));
 [ends removeAllObjects];assert([r query]);[r fileDelivered];now=106;[r poll];assert(last(r,TDStatusSilent,@"",NO));
 [ends removeAllObjects];assert([r query]&&[r receive:Packet(q,TD_STATUS,0,0,0) device:peer]&&last(r,TDStatusAnswered,hex,NO));
 // A calibration command keeps its 3 s and ends no status question; a tap while it is out is refused.
 r=fresh();assert([r beginCalibration]&&![r ask]&&sent==1);[r fileDelivered];now=103;[r poll];assert(!r.pending&&!ends.count&&r.ending==TDStatusNotEnded);
}}
// fileOverdue counts from when the file under way left, not from the last status question. A collection run's START or STOP
// (TDPhoneBridge.m send: sets fileBusy without a question) is not overdue at once, however old the last question is; it is after
// TDStatusFileSeconds. A status question is overdue at the same moment as before.
static void FileOverdue(void){
 __block double now=100;__block TDCommand sent={0};__block __weak TDRuntimeSession *weak=nil;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"overdue";} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand q){sent=q;weak.fileBusy=YES;return YES;}];weak=r;
 // No question ever asked (_sentAt 0): a START file leaves at 1000.
 now=1000;assert(!r.fileOverdue);r.fileBusy=YES;assert(!r.fileOverdue);now=1000+TDStatusFileSeconds-0.001;assert(!r.fileOverdue);now=1000+TDStatusFileSeconds;assert(r.fileOverdue);
 r.fileBusy=YES;assert(r.fileOverdue);   // still the same file: no new stamp
 r.fileBusy=NO;assert(!r.fileOverdue);
 // A status question at 2000, answered; a STOP file at 3000 measures from 3000.
 now=2000;assert([r query]&&r.fileBusy&&!r.fileOverdue);assert([r receive:Packet(sent,TD_STATUS,0,0,0) device:@"overdue"]);now=2001;r.fileBusy=NO;
 now=3000;r.fileBusy=YES;assert(!r.fileOverdue);now=3000+TDStatusFileSeconds-0.001;assert(!r.fileOverdue);now=3000+TDStatusFileSeconds;assert(r.fileOverdue);r.fileBusy=NO;
 // A status question whose file never ends: overdue at TDStatusFileSeconds after it was sent, as before.
 now=4000;assert([r query]&&r.pending&&r.fileBusy);now=4000+TDStatusFileSeconds-0.001;assert(!r.fileOverdue&&r.pending);
 now=4000+TDStatusFileSeconds;assert(r.fileOverdue&&!r.pending&&r.ending==TDStatusStuck);r.fileBusy=NO;assert(!r.fileOverdue);
 // A delivered question without an answer: the file is done, so nothing is overdue; the question ends silent.
 now=5000;assert([r query]);now=5001;r.fileBusy=NO;[r fileDelivered];now=5000+TDStatusFileSeconds+TDAnswerSeconds;assert(!r.fileOverdue&&r.ending==TDStatusSilent);
}
// A STOP queued behind a file in flight (TDPhoneBridge.m: pendingStop) goes out from that file's terminal callback, by send:
// -> fileStarted, while fileBusy is still YES; the callback then sets fileBusy=YES again. The STOP counts from its own start.
static void QueuedStopOverdue(void){
 __block double now=100;TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"queued";} allowed:^BOOL{return YES;} clock:^{return now;} send:^BOOL(TDCommand q){(void)q;return YES;}];
 [r fileStarted];assert(r.fileBusy&&!r.fileOverdue);             // the START leaves at 100; stop() is queued meanwhile
 now=110;[r fileStarted];r.fileBusy=YES;                          // its terminal at 110: the STOP leaves, then fileBusy=task!=nil
 now=110+TDStatusFileSeconds-0.001;assert(r.fileBusy&&!r.fileOverdue);   // with the START's stamp it was overdue from 115
 now=110+TDStatusFileSeconds;assert(r.fileOverdue);
 r.fileBusy=NO;assert(!r.fileOverdue);
}
// Every source of the language is accepted and shown as it came: 0 nothing stored, 1 RayNeo's language, 2 the stored one.
static void LanguageSources(void){
 __block TDCommand sent;__block __weak TDRuntimeSession *weak=nil;
 TDRuntimeSession *r=[[TDRuntimeSession alloc]initWithPeer:^{return @"language";} allowed:^BOOL{return YES;} clock:^{return 100.;} send:^BOOL(TDCommand q){sent=q;weak.fileBusy=YES;return YES;}];weak=r;
 for(SampleSource=0;SampleSource<=2;SampleSource++){assert([r query]&&[r receive:Packet(sent,TD_STATUS,0,0,0) device:@"language"]);r.fileBusy=NO;assert([r.status[@"sample"][@"language"]isEqual:@1]&&[r.status[@"sample"][@"language_source"]isEqual:@(SampleSource)]);}
 SampleSource=2;
}
int main(void){@autoreleasepool{
 Endings();
 CurrentBuild();StateAfterInvalidate();StatusQuestionOnly();LanguageSources();
 BackupWord();BackupAge();BackupKnown();SpareBluetooth();WearCheck();
 OldFormatsRefused();
 RejectedStart();LeaseOrdering();GlassesCaps();FileOverdue();QueuedStopOverdue();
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
 // The store refuses an old format too; the refused sample doesn't use up its sequence number.
 TDPhoneStore *store=[[TDPhoneStore alloc]initWithDevice:@"store"];assert([store begin:12]);TDCommand sq={TDQ_START,12,1,600000};
 for(unsigned family=4;family<=5;family++)assert(![store receive:OldFormat(sq,family,TD_SAMPLE) fromDevice:@"store"]&&!store.count);
 assert([store receive:Packet(sq,TD_SAMPLE,0,0,0) fromDevice:@"store"]&&store.count==1);[store end];
 assert([store begin:11]&&!store.count);sq=(TDCommand){TDQ_START,11,1,600000};assert([store receive:Packet(sq,TD_SAMPLE,0,0,0) fromDevice:@"store"]&&store.count==1);sq.sequence=2;assert(![store receive:Packet(sq,TD_STATUS,0,0,0) fromDevice:@"store"]&&store.count==1);assert([store receive:Packet(sq,TD_SAMPLE,0,0,0) fromDevice:@"store"]&&store.count==2);
 NSData *raw=Packet((TDCommand){TDQ_STATUS,1,1,0},TD_STATUS,0,0,0);NSDictionary *event=Event(raw);assert([event[@"message"][@"payload"]length]==571&&[TDPhoneReply(event)isEqual:raw]);NSMutableData *bad=[event[@"message"][@"payload"]mutableCopy];((uint8_t *)bad.mutableBytes)[312]='A';assert(!TDPhoneReply(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"payload":bad}}));assert(!TDPhoneReply(@{}));
 NSLog(@"PASS runtime phone: kinds/correlation, both file-ACK orders, single queued finish, leases/uncertain ownership, synthetic-free estimate policy and strict 571-byte carrier");
}return 0;}
