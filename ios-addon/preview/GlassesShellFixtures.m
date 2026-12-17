// Canned glasses for the preview's shell- screens (preview/Main.m). GlassesShell.m and the shared codec run; only the glasses and
// what they answer are made up. Foundation only.
#import "../GlassesShell.h"
#include "../diagnostics.h"

static NSString *const Peer=@"preview-glasses";
/* What the made-up glasses list in /mnt/nand_ota. */
static NSData *Listing(void){
 return [@"f 2318 OtaFileInfo.json\nf 4194304 app_ap.bin\nf 1048576 app_bth.bin\nf 131072 boot2.bin\nf 2097152 resource.bin\nf 64 .br-receipt\nd 0 retained\n" dataUsingEncoding:NSUTF8StringEncoding];
}
/* idle: the switch on, glasses that can, nothing run yet. refused: glasses without the shell's caps bit. result: ls of /mnt/nand_ota,
 * answered. error: cat of /etc/hostname, which the locked glasses refuse. The answers come in later turns of the main queue, as
 * from a link. Settings go to their own suite, never the real one. */
TIOGlassesShell *TIOGlassesShellFixture(NSString *name){
 if(![@[@"idle",@"refused",@"result",@"error"] containsObject:name])return nil;
 NSUserDefaults *defaults=[[NSUserDefaults alloc]initWithSuiteName:[TIOGlassesShellSuite stringByAppendingString:@".preview"]];[defaults setBool:YES forKey:TIOGlassesShellReadOnlyKey];
 TIOGlassesShell *shell=[[TIOGlassesShell alloc]initWithDefaults:defaults];__weak TIOGlassesShell *weak=shell;
 shell.peer=^NSString *{return Peer;};shell.allowed=^BOOL{return YES;};shell.installing=^BOOL{return NO;};shell.copying=^BOOL{return NO;};shell.backupRefresh=^int{return -1;};
 shell.caps=^uint32_t{return [name isEqual:@"refused"]?TD_CAPS_SENT&~TD_CAP_SHELL_A:TD_CAPS_SENT;};
 shell.send=^BOOL(NSData *carrier){
  uint8_t raw[TSH_RAW];TSHRequest q;if(!tsq_uncarrier(carrier.bytes,carrier.length,raw)||!tsq_decode(raw,TSH_RAW,&q)||tsq_rule(&q)!=TSH_R_OK)return NO;
  TSHReply r={.session=q.session,.sequence=q.sequence,.op=q.op,.cmd=q.cmd};
  if(q.op==TSH_OP_OPEN&&[name isEqual:@"error"])r.result=TSH_R_LOCKED;
  else if(q.op==TSH_OP_OPEN){uint32_t w[2]={TSH_LEASE_S,TSH_CAPS};r.session=0x5e551011u;r.length=8;r.total=8;r.flags=TSH_F_LAST;memcpy(r.payload,w,8);}
  else if(q.op==TSH_OP_RUN){NSData *all=Listing();uint32_t n=q.arg<all.length?(uint32_t)MIN((NSUInteger)TSH_PAGE,all.length-q.arg):0;
   memcpy(r.payload,(const uint8_t *)all.bytes+q.arg,n);r.offset=q.arg;r.length=(uint16_t)n;r.total=(uint32_t)all.length;if(q.arg+n>=all.length)r.flags=TSH_F_LAST;}
  uint8_t record[TSH_REPLY_MAX],wire[TSH_WIRE_MAX];size_t m=tsr_envelope(wire,record,tsr_encode(record,&r));NSData *answer=[NSData dataWithBytes:wire length:m];
  dispatch_async(dispatch_get_main_queue(),^{[weak consume:@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":answer}}];});
  return YES;
 };
 if([name isEqual:@"result"])(void)[shell run:TSH_CMD_LS path:@"/mnt/nand_ota" arg:0];
 if([name isEqual:@"error"])(void)[shell run:TSH_CMD_CAT path:@"/etc/hostname" arg:0];
 return shell;
}
