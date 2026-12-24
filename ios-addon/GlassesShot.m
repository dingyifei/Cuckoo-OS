#import "GlassesShot.h"
#import "FlashDump.h"
#include "diagnostics.h"
#include <stdatomic.h>
#import <CommonCrypto/CommonDigest.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>

/* The glasses answer within 4 s, and end a transfer themselves 30 s after the phone's last request. */
static const NSTimeInterval ReplySeconds=10,QuietSeconds=35,CountSeconds=5,KeepSeconds=24*3600,ClockSlack=300;
static NSString *const Format=@"tio-screenshot-1",*const PNGName=@"last.png",*const FileName=@"last.bin",*const RecordName=@"last.json";
NSString *const TIOGlassesShotOK=@"ok";
static _Atomic uint32_t LastAsked;   /* the number of the last request, for file events without a name */

static BOOL Reply(NSDictionary *event,TDDReply *r){
 if(![event isKindOfClass:NSDictionary.class]||![event[@"eventType"] isEqual:@"messageReceived"])return NO;NSDictionary *m=event[@"message"];
 if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@15]||![m[@"payload"] isKindOfClass:NSData.class])return NO;
 NSData *p=m[@"payload"];uint8_t raw[32];if(!tdd_uncarrier(p.bytes,p.length,raw,true)||!tdr_decode(raw,sizeof raw,r))return NO;
 return r->op==TDD_OP_SHOT||(r->op==TDD_OP_END&&r->region==TDD_SHOT_REGION);
}
BOOL TIOGlassesShotIsReply(NSDictionary *event){TDDReply r;return Reply(event,&r);}
/* A transfer id: 8 bytes that every file of ours has, the session and the request's number. */
static BOOL Task(NSDictionary *event,uint32_t *session,uint32_t *sequence){
 if(!TIOFlashDumpOwnsFile(event))return NO;NSString *t=[event[@"taskId"] stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString;
 if(t.length!=32||[t rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location!=NSNotFound)return NO;
 *session=(uint32_t)strtoul([t substringWithRange:NSMakeRange(16,8)].UTF8String,NULL,16);*sequence=(uint32_t)strtoul([t substringFromIndex:24].UTF8String,NULL,16);return YES;
}
BOOL TIOGlassesShotOwnsFile(NSDictionary *event){
 uint32_t session,sequence;if(!Task(event,&session,&sequence))return NO;NSDictionary *n=TIOFlashDumpName(event[@"fileName"]);
 if(n)return [n[@"region"] unsignedIntValue]==TDD_SHOT_REGION;
 uint32_t asked=atomic_load(&LastAsked);return asked&&sequence==asked;
}
NSData *TIOGlassesShotPNG(NSData *file){
 TDDShotHead h;if(!tsc_decode(file.bytes,file.length,&h))return nil;
 NSMutableData *grey=[NSMutableData dataWithLength:TDD_SHOT_WIDTH*TDD_SHOT_HEIGHT];const uint8_t *in=(const uint8_t *)file.bytes+TDD_SHOT_HEAD;uint8_t *out=grey.mutableBytes;
 for(size_t i=0;i<TDD_SHOT_ROW*TDD_SHOT_HEIGHT;i++){out[2*i]=(uint8_t)((in[i]>>4)*17);out[2*i+1]=(uint8_t)((in[i]&15)*17);}   /* the left pixel is in the high half */
 NSMutableData *png=[NSMutableData new];CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);CGDataProviderRef from=CGDataProviderCreateWithCFData((__bridge CFDataRef)grey);
 CGImageRef image=CGImageCreate(TDD_SHOT_WIDTH,TDD_SHOT_HEIGHT,8,8,TDD_SHOT_WIDTH,space,(CGBitmapInfo)kCGImageAlphaNone,from,NULL,false,kCGRenderingIntentDefault);
 CGImageDestinationRef to=image?CGImageDestinationCreateWithData((__bridge CFMutableDataRef)png,CFSTR("public.png"),1,NULL):NULL;BOOL ok=NO;
 if(to){CGImageDestinationAddImage(to,image,NULL);ok=CGImageDestinationFinalize(to);CFRelease(to);}
 if(image)CGImageRelease(image);CGDataProviderRelease(from);CGColorSpaceRelease(space);return ok?png:nil;
}
static NSString *MD5(NSData *d){unsigned char h[CC_MD5_DIGEST_LENGTH];CC_MD5(d.bytes,(CC_LONG)d.length,h);NSMutableString *s=[NSMutableString new];for(unsigned i=0;i<sizeof h;i++)[s appendFormat:@"%02x",h[i]];return s;}
static NSString *EyeName(unsigned eye){return eye==TDD_EYE_RIGHT?@"right":@"left";}
static NSNumber *Stamp(NSDate *at){return @(round(at.timeIntervalSince1970*1000)/1000);}   /* finer than a second: two tries never have the same */

@implementation TIOGlassesShotPicture
- (instancetype)initWithFile:(NSData *)file png:(NSData *)png at:(NSDate *)at{
 if((self=[super init])){
  if(!tsc_decode(file.bytes,file.length,&_head)||!png.length)return nil;
  _png=png;_at=at;_black=YES;const uint8_t *p=(const uint8_t *)file.bytes+TDD_SHOT_HEAD;for(size_t i=0;i<TDD_SHOT_ROW*TDD_SHOT_HEIGHT&&_black;i++)_black=!p[i];
 }
 return self;
}
@end
static NSDictionary *Describe(TDDShotHead h,NSData *file,NSDate *at){
 NSString *build=[[NSString alloc]initWithBytes:h.build length:strnlen(h.build,sizeof h.build) encoding:NSASCIIStringEncoding]?:@"";
 return @{@"at":Stamp(at),@"md5":MD5(file),@"width":@(TDD_SHOT_WIDTH),@"height":@(TDD_SHOT_HEIGHT),@"eye":EyeName(h.eye),@"selector":@(h.selector),@"eyeBuffers":@(h.eyes),@"shiftLeft":@(h.shift_left),@"shiftRight":@(h.shift_right),
  @"panelRow":@(h.panel_row),@"tries":@(h.tries),@"composeClock":@(h.compose),@"uptimeMs":@(h.uptime),@"build":build};
}

@implementation TIOGlassesShot{
 NSURL *_directory,*_sandbox;NSDictionary *_described;   /* last.json's "picture" */
 NSString *_peerNow,*_leftPeer;uint32_t _session,_sequence,_left;unsigned _asked;NSTimeInterval _began,_since;unsigned _shown;
}
- (instancetype)initWithDirectory:(NSURL *)directory sandbox:(NSURL *)sandbox{
 if((self=[super init])){
  _directory=directory;_sandbox=sandbox;_peer=^NSString *{return nil;};_allowed=^BOOL{return NO;};_installing=^BOOL{return NO;};_copying=^BOOL{return NO;};_caps=^uint32_t{return 0;};_send=^BOOL(NSData *d,NSString *p){return NO;};
  _clock=^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;};_wall=^NSDate *{return NSDate.date;};[self load];
 }
 return self;
}
- (NSURL *)at:(NSString *)name{return [_directory URLByAppendingPathComponent:name isDirectory:NO];}
- (NSURL *)file{return _picture?[self at:PNGName]:nil;}
- (BOOL)running{return _state!=TIOGlassesShotIdle;}
- (unsigned)secondsLeft{return _state==TIOGlassesShotCounting?(unsigned)MAX(1.0,ceil(_since+CountSeconds-self.clock())):0;}
- (void)tell{_shown=self.secondsLeft;if(self.changed)self.changed();}
- (void)enter:(TIOGlassesShotState)state{_state=state;_since=self.clock();[self tell];}

/* ---- the folder */
- (BOOL)write:(NSData *)data to:(NSString *)name{
 NSFileManager *fm=NSFileManager.defaultManager;[fm createDirectoryAtURL:_directory withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
 [_directory setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];NSURL *u=[self at:name];
 return data&&[data writeToURL:u options:NSDataWritingAtomic error:nil]&&[fm setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:u.path error:nil];
}
- (void)forgetPicture{_picture=nil;_described=nil;for(NSString *n in @[PNGName,FileName])[NSFileManager.defaultManager removeItemAtURL:[self at:n] error:nil];}
- (BOOL)clear{_picture=nil;_described=nil;NSFileManager *fm=NSFileManager.defaultManager;return ![fm fileExistsAtPath:_directory.path]||[fm removeItemAtURL:_directory error:nil];}
- (BOOL)record:(NSDictionary *)fields{
 NSMutableDictionary *m=[fields mutableCopy];m[@"format"]=Format;if(_described)m[@"picture"]=_described;
 return [self write:[NSJSONSerialization dataWithJSONObject:m options:NSJSONWritingSortedKeys|NSJSONWritingPrettyPrinted error:nil] to:RecordName];
}
- (BOOL)fresh:(id)at{if(![at isKindOfClass:NSNumber.class])return NO;double age=self.wall().timeIntervalSince1970-[at doubleValue];return age<KeepSeconds&&age>-ClockSlack;}   /* a time to come tells no age */
/* Only a picture that last.json describes counts: a stop between two of the writes leaves none. */
- (void)load{
 NSData *b=[NSData dataWithContentsOfURL:[self at:RecordName]];id m=b?[NSJSONSerialization JSONObjectWithData:b options:0 error:nil]:nil;
 if(![m isKindOfClass:NSDictionary.class]||![m[@"format"] isEqual:Format]||![self fresh:m[@"at"]]){(void)[self clear];return;}
 id p=m[@"picture"];NSData *file=[NSData dataWithContentsOfURL:[self at:FileName]],*png=[NSData dataWithContentsOfURL:[self at:PNGName]];
 if([p isKindOfClass:NSDictionary.class]&&[self fresh:p[@"at"]]&&file&&[MD5(file) isEqual:p[@"md5"]])_picture=[[TIOGlassesShotPicture alloc]initWithFile:file png:png at:[NSDate dateWithTimeIntervalSince1970:[p[@"at"] doubleValue]]];
 if(_picture){_described=p;return;}
 [self forgetPicture];if(p){NSMutableDictionary *rest=[m mutableCopy];[rest removeObjectForKey:@"picture"];(void)[self record:rest];}
}
- (void)expire{if(self.running||(_picture&&[self fresh:_described[@"at"]]))return;BOOL had=_picture!=nil;_picture=nil;_described=nil;[self load];if(had!=(_picture!=nil))[self tell];}
- (BOOL)remove{if(self.running)return NO;_problem=nil;BOOL ok=[self clear];[self tell];return ok;}

/* ---- a try */
/* What stands against a try, whether one runs or not. */
- (NSString *)against{
 if(!self.peer().length)return @"away";
 if(self.installing())return @"installing";   /* before the caps: during an install they are unknown or of the old firmware */
 if(!self.allowed())return @"notNow";
 if(self.copying())return @"copying";
 uint32_t caps=self.caps();if(!caps)return @"asking";
 if(caps&TD_CAP_SCREENSHOT)return nil;
 return (caps&(TD_CAP_BOARD|TD_CAP_BOARD_STORE))==TD_CAP_BOARD_STORE?@"off":@"firmware";   /* the boot guard clears the board's bit too, and only that way it is clear beside the other */
}
- (NSString *)refusal{return self.running?@"running":[self against];}
/* The one end of a try. picture: the one it brought, already on the phone. */
- (void)end:(NSString *)result code:(unsigned)code{
 NSDate *now=self.wall();double seconds=round((self.clock()-_began)*10)/10;BOOL ok=[result isEqual:TIOGlassesShotOK];
 NSMutableDictionary *m=[@{@"at":ok?_described[@"at"]:Stamp(now),@"result":result,@"eye":EyeName(_asked),@"seconds":@(seconds)} mutableCopy];if(code)m[@"glassesResult"]=@(code);
 if(![self record:m]&&ok){[self forgetPicture];ok=NO;result=m[@"result"]=@"save";(void)[self record:m];}   /* a picture that nothing describes is none */
 _state=TIOGlassesShotIdle;_session=0;_sequence=0;_problem=ok?nil:result;
 if(self.ended){NSMutableDictionary *f=[@{@"result":result,@"eye":@(_asked),@"seconds":@(seconds)} mutableCopy];if(ok)f[@"tries"]=_described[@"tries"];if(code)f[@"glassesResult"]=@(code);self.ended(f);}
 [self tell];
}
- (void)cancelSession:(uint32_t)session at:(NSString *)peer{
 if(![self.peer() isEqual:peer])return;TDDCommand q={.op=TDD_OP_CANCEL,.session=session,.sequence=1+arc4random_uniform(UINT32_MAX-1)};
 uint8_t raw[32],out[74];tdq_encode(raw,&q);(void)self.send([NSData dataWithBytes:out length:tdd_carrier(out,raw,false)],peer);
}
/* The phone gives up: the glasses are told, at once or when their answer brings the session. */
- (void)give:(NSString *)result{
 if(_session)[self cancelSession:_session at:_peerNow];else if(_state==TIOGlassesShotAsking){_left=_sequence;_leftPeer=_peerNow;}
 [self end:result code:0];
}
- (BOOL)begin{
 if(self.running)return NO;_peerNow=[self.peer() copy];_asked=_eye;_began=self.clock();_problem=nil;
 NSString *no=[self against];if(no){[self end:no code:0];return NO;}
 return YES;
}
- (BOOL)take{if(![self begin])return NO;return [self ask];}
- (BOOL)takeLater{if(![self begin])return NO;[self enter:TIOGlassesShotCounting];return YES;}
- (BOOL)ask{
 _session=0;_sequence=1+arc4random_uniform(UINT32_MAX-1);_began=self.clock();atomic_store(&LastAsked,_sequence);[self enter:TIOGlassesShotAsking];
 TDDCommand q={.op=TDD_OP_SHOT,.region=(uint8_t)_asked,.sequence=_sequence};uint8_t raw[32],out[74];tdq_encode(raw,&q);
 if(self.send([NSData dataWithBytes:out length:tdd_carrier(out,raw,false)],_peerNow))return YES;
 [self end:@"send" code:0];return NO;
}
- (void)cancel{if(self.running)[self give:@"stopped"];}
- (void)linkDown{if(self.running)[self end:@"dropped" code:0];}
- (void)tick{
 if(!self.running)return;NSTimeInterval past=self.clock()-_since;
 if(![self.peer() isEqual:_peerNow]){[self linkDown];return;}
 if(self.installing()){[self give:@"installing"];return;}
 if(!self.allowed()){[self give:@"notNow"];return;}
 if(_state==TIOGlassesShotCounting){
  if(past<CountSeconds){if(self.secondsLeft!=_shown)[self tell];return;}
  NSString *no=[self against];if(no&&![no isEqual:@"asking"]){[self end:no code:0];return;}   /* asking: known at the tap, and the status has aged since */
  (void)[self ask];
 }else if(_state==TIOGlassesShotAsking){if(past>=ReplySeconds)[self give:@"noAnswer"];}
 else if(past>=QuietSeconds)[self give:@"transfer"];
}
static NSString *Reason(unsigned r){
 switch(r){
  case TDD_R_BLOCKED:return @"blocked";case TDD_R_LOCKED:return @"locked";case TDD_R_BUSY:return @"busy";case TDD_R_STOCK_BUSY:return @"stockBusy";case TDD_R_MEMORY:return @"memory";
  case TDD_R_TIMEOUT:case TDD_R_CANCELLED:case TDD_R_SEND:return @"transfer";case TDD_R_SCREEN_OFF:return @"screenOff";case TDD_R_SCREEN_BUSY:return @"screenBusy";case TDD_R_OFF:return @"off";
  default:return @"refused";
 }
}
- (BOOL)consume:(NSDictionary *)event{
 TDDReply r;if(!Reply(event,&r))return NO;NSString *from=event[@"message"][@"deviceId"];
 if((_state==TIOGlassesShotAsking||_state==TIOGlassesShotReceiving)&&[from isEqual:_peerNow]&&r.sequence==_sequence){
  if(r.op==TDD_OP_END){if(!_session||r.session==_session)[self end:Reason(r.result) code:r.result];}
  else if(r.result!=TDD_R_OK){if(_state==TIOGlassesShotAsking)[self end:Reason(r.result) code:r.result];}
  else if(!_session){_session=r.session;if(_state==TIOGlassesShotAsking)[self enter:TIOGlassesShotReceiving];}
 }else if(_left&&r.op==TDD_OP_SHOT&&r.sequence==_left&&[from isEqual:_leftPeer]){_left=0;if(r.result==TDD_R_OK)[self cancelSession:r.session at:from];}   /* the answer to a try that was given up */
 return YES;
}
- (void)fileEvent:(NSDictionary *)event{
 NSDictionary *d=event[@"device"];NSString *type=event[@"eventType"];uint32_t session=0,sequence=0;BOOL named=Task(event,&session,&sequence),done=[type isEqual:@"fileShareSuccess"];
 BOOL own=named&&(_state==TIOGlassesShotAsking||_state==TIOGlassesShotReceiving)&&[d isKindOfClass:NSDictionary.class]&&[d[@"id"] isEqual:_peerNow]&&sequence==_sequence&&(!_session||session==_session);
 if(!own){if(done)TIOFlashDumpDropFile(event,_sandbox);return;}
 _session=session;if(_state==TIOGlassesShotAsking)[self enter:TIOGlassesShotReceiving];   /* the file may overtake the answer */
 if([type isEqual:@"fileShareFailed"]){[self give:@"transfer"];return;}
 if(!done){_since=self.clock();return;}
 NSDictionary *n=TIOFlashDumpName(event[@"fileName"]);
 BOOL good=[n[@"session"] unsignedIntValue]==session&&[n[@"sequence"] unsignedIntValue]==sequence&&[n[@"region"] unsignedIntValue]==TDD_SHOT_REGION&&![n[@"offset"] unsignedIntValue]&&[n[@"length"] unsignedIntValue]==TDD_SHOT_FILE_BYTES;
 NSData *file=TIOFlashDumpTakeFile(event,_sandbox,TDD_SHOT_FILE_BYTES);TDDShotHead h;
 if(!good||!file||!tsc_decode(file.bytes,file.length,&h)||h.eye!=_asked){[self end:@"broken" code:0];return;}   /* it came to its end, so there is nothing to cancel */
 [self keep:file head:h];
}
- (void)keep:(NSData *)file head:(TDDShotHead)h{
 NSDate *now=self.wall();NSData *png=TIOGlassesShotPNG(file);TIOGlassesShotPicture *p=[[TIOGlassesShotPicture alloc]initWithFile:file png:png at:now];
 if(!p||![self write:file to:FileName]||![self write:png to:PNGName]){[self forgetPicture];[self end:@"save" code:0];return;}   /* one of the two may be the new one already */
 _picture=p;_described=Describe(h,file,now);[self end:TIOGlassesShotOK code:0];
}
@end
