// Canned glasses for the preview's screenshot- screens (preview/Main.m). GlassesShot.m and dump_codec.c run; only the glasses, their
// answers and the drawing on them are made up. Foundation only.
#import "../GlassesShot.h"
#include "../diagnostics.h"
#import <CommonCrypto/CommonDigest.h>

static NSString *const Peer=@"preview-glasses";
/* A frame, a disc with a light edge and the 16 greys: something that shows at once when it is smoothed, cut or upside down. */
static NSData *Drawing(void){
 NSMutableData *file=[NSMutableData dataWithLength:TDD_SHOT_FILE_BYTES];uint8_t *p=file.mutableBytes;TDDShotHead h={.tries=1,.uptime=754000,.panel_row=60};tsc_encode(p,&h);p+=TDD_SHOT_HEAD;
 for(int y=0;y<(int)TDD_SHOT_HEIGHT;y++)for(int x=0;x<(int)TDD_SHOT_WIDTH;x++){
  int dx=x-110,dy=y-90,r=dx*dx+dy*dy,v=0;
  if(x<2||y<2||x>=538||y>=218)v=5;else if(r<70*70)v=r>66*66?15:r>62*62?0:3;
  else if(y>=182&&y<206&&x>=14&&x<526)v=(x-14)/32;
  else if(x>=220&&x<510&&((y>=40&&y<64)||(y>=84&&y<92)||(y>=102&&y<110&&x<440)))v=y<64?15:9;
  p[y*(int)TDD_SHOT_ROW+x/2]|=(uint8_t)(x&1?v:v<<4);
 }
 return file;
}
/* ready: nothing taken yet. firmware: glasses without the screenshot's caps bit. off: glasses that switched our features off for this start.
 * taken: a picture. earlier: one, and after it a try that the dark display refused. counting: 5 seconds before a picture. The clock stands
 * still, so every picture is the same. */
TIOGlassesShot *TIOGlassesShotFixture(NSString *name){
 if(![@[@"ready",@"firmware",@"off",@"taken",@"earlier",@"counting"] containsObject:name])return nil;
 NSFileManager *fm=NSFileManager.defaultManager;NSURL *box=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"GlassesShotPreview"].URLByStandardizingPath,*inbox=[box URLByAppendingPathComponent:@"tmp/ShareFileRecevier"];
 [fm removeItemAtURL:box error:nil];[fm createDirectoryAtURL:inbox withIntermediateDirectories:YES attributes:nil error:nil];
 TIOGlassesShot *shot=[[TIOGlassesShot alloc]initWithDirectory:[box URLByAppendingPathComponent:@"Screenshot"] sandbox:box];
 NSDateComponents *at=[NSDateComponents new];at.year=2026;at.month=1;at.day=15;at.hour=9;at.minute=41;NSDate *wall=[NSCalendar.currentCalendar dateFromComponents:at];
 shot.wall=^{return wall;};shot.clock=^NSTimeInterval{return 1000;};shot.peer=^NSString *{return Peer;};shot.allowed=^BOOL{return YES;};
 shot.caps=^uint32_t{return [name isEqual:@"firmware"]?TD_CAPS_SENT&~TD_CAP_SCREENSHOT:[name isEqual:@"off"]?TD_CAPS_SENT&~(TD_CAP_SCREENSHOT|TD_CAP_BOARD):TD_CAPS_SENT;};
 __block uint32_t asked=0;shot.send=^BOOL(NSData *carrier,NSString *peer){(void)peer;uint8_t raw[32];TDDCommand q;if(!tdd_uncarrier(carrier.bytes,carrier.length,raw,false)||!tdq_decode(raw,sizeof raw,&q))return NO;asked=q.sequence;return YES;};
 if([name isEqual:@"counting"]){(void)[shot takeLater];return shot;}
 if(![name isEqual:@"taken"]&&![name isEqual:@"earlier"])return shot;
 (void)[shot take];NSData *file=Drawing();unsigned char h[CC_MD5_DIGEST_LENGTH];CC_MD5(file.bytes,(CC_LONG)file.length,h);NSMutableString *md5=[NSMutableString new];for(unsigned i=0;i<sizeof h;i++)[md5 appendFormat:@"%02x",h[i]];
 NSURL *arrived=[inbox URLByAppendingPathComponent:md5];[file writeToURL:arrived atomically:NO];
 [shot fileEvent:@{@"eventType":@"fileShareSuccess",@"role":@"receiver",@"taskId":[NSString stringWithFormat:@"74696f64756d703100000001%08x",asked],@"device":@{@"id":Peer},@"filePath":arrived.path,@"fileName":[NSString stringWithFormat:@"tio-dump1.00000001.%08x.99.0.e848.c0.u0.bin",asked]}];
 if([name isEqual:@"taken"])return shot;
 (void)[shot take];TDDReply r={.op=TDD_OP_SHOT,.sequence=asked,.result=TDD_R_SCREEN_OFF};uint8_t raw[32],out[74];tdr_encode(raw,&r);
 (void)[shot consume:@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":[NSData dataWithBytes:out length:tdd_carrier(out,raw,true)]}}];return shot;
}
