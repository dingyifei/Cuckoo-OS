#import "GlassesShell.h"
#include "diagnostics.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

NSString *const TIOGlassesShellSuite=@"org.turboio.addon.shell";
NSString *const TIOGlassesShellReadOnlyKey=@"readOnlyOn";
static const NSTimeInterval ReplySeconds=10,LeaseMargin=30;   /* a session idle for its lease less this is taken as gone: the next command opens a new one */
const unsigned TIOGlassesShellCommands[TSH_CMD_LAST]={TSH_CMD_VERSION,TSH_CMD_UPTIME,TSH_CMD_FREE,TSH_CMD_DF,TSH_CMD_LS,TSH_CMD_STAT,TSH_CMD_CAT,TSH_CMD_PS,TSH_CMD_LOG,TSH_CMD_PEEK32,TSH_CMD_BRSTATE};
NSString *TIOGlassesShellName(unsigned cmd){
 static NSString *const name[TSH_CMD_LAST+1]={@"",@"version",@"uptime",@"free",@"df",@"ls",@"stat",@"cat",@"ps",@"log",@"peek32",@"brstate"};
 return cmd<=TSH_CMD_LAST?name[cmd]:@"";
}
static uint32_t U32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static BOOL Reply(NSDictionary *event,TSHReply *r){
 if(![event isKindOfClass:NSDictionary.class]||![event[@"eventType"] isEqual:@"messageReceived"])return NO;NSDictionary *m=event[@"message"];
 if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@15]||![m[@"payload"] isKindOfClass:NSData.class])return NO;
 NSData *p=m[@"payload"];uint8_t raw[TSH_REPLY_MAX];size_t n=0;
 return tsr_unenvelope(p.bytes,p.length,raw,&n)&&tsr_decode(raw,n,r);
}
BOOL TIOGlassesShellIsReply(NSDictionary *event){TSHReply r;return Reply(event,&r);}
BOOL TIOGlassesShellIsRequest(NSData *carrier){
 if(![carrier isKindOfClass:NSData.class])return NO;uint8_t raw[TSH_RAW];TSHRequest q;
 return tsq_uncarrier(carrier.bytes,carrier.length,raw)&&tsq_decode(raw,TSH_RAW,&q)&&tsq_rule(&q)==TSH_R_OK;
}
/* The bytes as text; a sequence that is no UTF-8 becomes one U+FFFD. */
static NSString *Lossy(NSData *d){
 NSMutableString *text=[NSMutableString new];const uint8_t *b=d.bytes;NSUInteger size=d.length;
 for(NSUInteger at=0,n=0;at<size;at+=n){
  NSUInteger whole=b[at]<0x80?1:b[at]>=0xc2&&b[at]<0xe0?2:b[at]>=0xe0&&b[at]<0xf0?3:b[at]>=0xf0&&b[at]<0xf5?4:0,most=whole?:3;   /* 0: no start of a character */
  for(n=1;n<most&&at+n<size&&(b[at+n]&0xc0)==0x80;)n++;
  [text appendString:(n==whole?[[NSString alloc]initWithBytes:b+at length:n encoding:NSUTF8StringEncoding]:nil)?:@"\uFFFD"];
 }
 return text;
}
/* Text as it is when it is one; a cap can cut the last character, so up to three bytes at the end may go. */
NSString *TIOGlassesShellShown(unsigned cmd,NSData *output){
 if(!output.length)return @"";
 static NSCharacterSet *bad;static dispatch_once_t once;
 dispatch_once(&once,^{NSMutableCharacterSet *s=[NSCharacterSet.controlCharacterSet mutableCopy];[s removeCharactersInString:@"\n\t"];[s addCharactersInRange:NSMakeRange(0xfffd,1)];bad=s;});
 if(cmd==TSH_CMD_LOG)return [[Lossy(output) componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"\uFFFD"];
 for(NSUInteger cut=0;cut<4&&cut<output.length;cut++){
  NSString *s=[[NSString alloc]initWithData:[output subdataWithRange:NSMakeRange(0,output.length-cut)] encoding:NSUTF8StringEncoding];
  if(s){if([s rangeOfCharacterFromSet:bad].location==NSNotFound)return s;break;}
 }
 NSMutableString *dump=[NSMutableString new];const uint8_t *b=output.bytes;
 for(NSUInteger at=0;at<output.length;at+=16){
  [dump appendFormat:@"%08lx ",(unsigned long)at];
  for(NSUInteger i=at;i<at+16&&i<output.length;i++)[dump appendFormat:@" %02x",b[i]];
  [dump appendString:@"\n"];
 }
 return dump;
}
static NSString *Reason(unsigned r){
 switch(r){
  case TSH_R_INVALID:return @"shell.result.invalid";case TSH_R_SESSION:case TSH_R_SEQUENCE:return @"shell.result.session";case TSH_R_BUSY:return @"shell.result.busy";
  case TSH_R_BLOCKED:return @"shell.result.blocked";case TSH_R_LOCKED:return @"shell.result.locked";case TSH_R_EARLY:return @"shell.result.early";
  case TSH_R_UPDATE:return @"shell.result.update";case TSH_R_INSTALL:return @"shell.result.install";case TSH_R_REFRESH:return @"shell.result.refresh";
  case TSH_R_COPY:return @"shell.result.copy";case TSH_R_PATH:return @"shell.result.path";case TSH_R_NOTFOUND:return @"shell.result.notFound";
  case TSH_R_NOTFILE:return @"shell.result.notFile";case TSH_R_ADDR:return @"shell.result.address";case TSH_R_IO:return @"shell.result.io";
  case TSH_R_TIER:return @"shell.result.tier";case TSH_R_CMD:return @"shell.result.command";case TSH_R_LONG:return @"shell.result.long";
  default:return @"shell.result.invalid";
 }
}

@implementation TIOGlassesShell{
 NSUserDefaults *_defaults;NSString *_peerNow;NSMutableData *_out;
 uint32_t _sequence,_asked,_lease,_offset,_wanted,_logArg;uint8_t _askedOp;unsigned _piece,_pieces;BOOL _retried,_closeAfter;NSString *_held;
 NSTimeInterval _since,_lastRequest;char _normal[TSH_PATH_MAX+1];
}
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults{
 if((self=[super init])){
  _defaults=defaults;_peer=^NSString *{return nil;};_allowed=^BOOL{return NO;};_installing=^BOOL{return NO;};_copying=^BOOL{return NO;};_backupRefresh=^int{return -1;};
  _caps=^uint32_t{return 0;};_send=^BOOL(NSData *d){(void)d;return NO;};_clock=^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;};
  _sequence=arc4random_uniform(0x10000);
 }
 return self;
}
- (BOOL)readOnlyOn{return [_defaults boolForKey:TIOGlassesShellReadOnlyKey];}
- (void)setReadOnlyOn:(BOOL)on{
 if(on==self.readOnlyOn)return;
 [_defaults setBool:on forKey:TIOGlassesShellReadOnlyKey];
 if(!on){[self close];return;}   /* off: nothing of a command stays, on the glasses or here */
 [self tell];
}
- (BOOL)running{return _state!=TIOGlassesShellIdle;}
- (NSData *)output{return _out?[_out copy]:nil;}
- (void)tell{if(self.changed)self.changed();}
- (void)enter:(TIOGlassesShellState)state{_state=state;[self tell];}
/* What holds every request back, CLOSE included: an update under way, the flash copy or installer reading, the backup refresh.
 * The glasses' own gate refuses these too, but nothing of the shell may even reach them then. */
- (NSString *)hold{
 if(self.installing())return @"shell.problem.installing";
 if(self.copying())return @"shell.problem.copying";
 int refresh=self.backupRefresh();if(refresh==TD_RF_RUNNING||refresh==TD_RF_STALLED)return @"shell.problem.backupRefresh";
 return nil;
}
/* The one way a request goes out: to the glasses the command started with, with the next sequence number, and only while nothing
 * holds it back (hold): asked again for every request, so a copy or refresh that starts mid-command stops the next page. */
- (BOOL)request:(TSHRequest)q{
 if(!_peerNow||![self.peer() isEqual:_peerNow])return NO;
 if((_held=[self hold]))return NO;
 if(!++_sequence)++_sequence;
 q.sequence=_sequence;if(q.op!=TSH_OP_OPEN)q.session=_session;_asked=q.sequence;_askedOp=q.op;_since=_lastRequest=self.clock();
 uint8_t raw[TSH_RAW],out[TSH_CARRIER];tsq_encode(raw,&q);size_t n=tsq_carrier(out,raw);
 return n==TSH_CARRIER&&self.send([NSData dataWithBytes:out length:n]);
}
/* The one way out of a command. NO, so that a failed send can end with it. */
- (BOOL)end:(NSString *)problem{
 _state=TIOGlassesShellIdle;_problem=problem;_finished=!problem;[self tell];return NO;
}
/* A request that did not go out: held back (hold), or the send failed. */
- (BOOL)unsent{NSString *why=_held?:@"shell.problem.send";_held=nil;return [self end:why];}
/* CLOSE is held back like any request (hold): during a copy, a refresh or an update the session is only forgotten here, and the
 * glasses end it after its lease (600 s); it holds nothing but a path. CLOSE is sent while the app is in the background: it reads
 * nothing and frees the glasses' session at once. */
- (void)closeSession{
 if(_session&&!self.running)(void)[self request:(TSHRequest){.op=TSH_OP_CLOSE}];   /* not answered here: the lease ends it anyway */
 _session=0;_held=nil;
}
- (NSString *)refusal{return [self refusalWhileRunning:NO];}
/* Everything that refuses a tap; while running (the SESSION retry) all of it but the request open now. */
- (NSString *)refusalWhileRunning:(BOOL)running{
 if(!self.readOnlyOn)return @"shell.problem.off";
 if(!running&&self.running)return @"shell.problem.running";
 if(!self.peer().length)return @"shell.problem.away";
 if(self.installing())return @"shell.problem.installing";   /* before the caps: during an install they are unknown or of the old firmware */
 if(!self.allowed())return @"shell.problem.notNow";
 uint32_t caps=self.caps();if(!caps)return @"shell.problem.asking";if(!(caps&TD_CAP_SHELL_A))return @"shell.problem.caps";
 if(self.copying())return @"shell.problem.copying";
 int refresh=self.backupRefresh();if(refresh==TD_RF_RUNNING||refresh==TD_RF_STALLED)return @"shell.problem.backupRefresh";   /* may be old: the glasses refuse as well */
 return nil;
}
/* The path as C text, or NULL when it has a zero byte or is no UTF-8: the rules then refuse it. */
static const char *PathText(NSString *path){
 const char *p=path.UTF8String;return p&&strlen(p)==[path lengthOfBytesUsingEncoding:NSUTF8StringEncoding]?p:NULL;
}
- (NSString *)refusalForCommand:(unsigned)cmd path:(NSString *)path{
 if(!tsh_cap(cmd))return @"shell.problem.command";
 NSString *no=[self refusal];if(no)return no;
 if(!tsh_takes_path(cmd))return nil;
 if(!path.length)return @"shell.problem.noPath";
 const char *p=PathText(path);char normal[TSH_PATH_MAX+1];unsigned rule=p?tsh_path_rule(p,cmd,normal):TSH_R_PATH;
 return rule==TSH_R_OK?nil:rule==TSH_R_LONG?@"shell.problem.long":@"shell.problem.path";
}
- (BOOL)run:(unsigned)cmd path:(NSString *)path arg:(uint32_t)arg{
 NSString *no=[self refusalForCommand:cmd path:path];
 if(no){   /* the status then names the command that was refused, with no output of an earlier one */
  if(!self.running){_command=tsh_cap(cmd)?cmd:0;_path=nil;_out=nil;_problem=no;_result=0;_finished=_truncated=NO;[self tell];}
  return NO;
 }
 if(_closeAfter){_closeAfter=NO;_session=0;}   /* the answer to the request left open would come too late to close with */
 _peerNow=self.peer();_command=cmd;_out=[NSMutableData new];_finished=_truncated=_retried=NO;_problem=nil;_result=0;_offset=0;_path=nil;_pieces=0;
 if(tsh_takes_path(cmd)){(void)tsh_path_rule(PathText(path),cmd,_normal);_path=@(_normal);_pieces=tsh_path_count(_normal);}
 _wanted=_logArg=cmd==TSH_CMD_LOG?(arg?MIN(arg,tsh_cap(TSH_CMD_LOG)):TSH_LOG_DEFAULT):0;   /* _logArg: what a retry asks for again */
 if(_session&&self.clock()-_lastRequest>=_lease-LeaseMargin)_session=0;   /* the glasses have let it go, or are about to */
 return [self begin];
}
- (BOOL)begin{
 if(_session)return [self opened];
 [self enter:TIOGlassesShellOpening];
 return [self request:(TSHRequest){.op=TSH_OP_OPEN,.arg=TSH_TIER_A}]||[self unsent];
}
- (BOOL)opened{
 if(!_pieces){[self enter:TIOGlassesShellRunning];return [self ask];}
 _piece=0;[self enter:TIOGlassesShellSendingPath];return [self piece];
}
- (BOOL)piece{
 TSHRequest q={.op=TSH_OP_PATH,.part=(uint8_t)(_piece<<4|_pieces)};tsh_path_split(_normal,_piece,q.data);
 return [self request:q]||[self unsent];
}
/* The next page: by its offset, but log by the bytes still wanted from the end of the ring (tsh_log_window) and peek32 by its one address. */
- (BOOL)ask{
 uint32_t arg=_command==TSH_CMD_LOG?_wanted:_command==TSH_CMD_PEEK32?TSH_PEEK_CHIP_ID:_offset;
 return [self request:(TSHRequest){.op=TSH_OP_RUN,.cmd=(uint8_t)_command,.arg=arg}]||[self unsent];
}
- (void)refused:(unsigned)result{
 _result=result;
 if(result==TSH_R_SESSION||result==TSH_R_SEQUENCE){   /* the glasses ended the session (lease, a gate, a restart): once more with a new one */
  _session=0;
  if(!_retried){   /* every refusal of a tap is asked again first, but the one of the command running now */
   NSString *no=[self refusalWhileRunning:YES];if(no){[self end:no];return;}
   _retried=YES;_result=0;_offset=0;_wanted=_logArg;_out=[NSMutableData new];[self begin];return;
  }
 }
 if(result!=TSH_R_BUSY&&result!=TSH_R_PATH&&result!=TSH_R_NOTFOUND&&result!=TSH_R_NOTFILE&&result!=TSH_R_ADDR&&result!=TSH_R_IO)_session=0;   /* a gate or a malformed request: open a new one next time */
 /* Under /proc/ the glasses cat only meminfo and <pid>/status; their PATH then says so, not the generic word */
 [self end:result==TSH_R_PATH&&_command==TSH_CMD_CAT&&[_path hasPrefix:@"/proc/"]?@"shell.result.procPath":Reason(result)];
}
- (BOOL)consume:(NSDictionary *)event{
 TSHReply r;if(!Reply(event,&r))return NO;
 BOOL asked=[event[@"message"][@"deviceId"] isEqual:_peerNow]&&r.sequence==_asked&&r.op==_askedOp;
 if(_closeAfter&&asked){   /* the command was stopped or the page closed while this was open: now the session can be closed */
  _closeAfter=NO;if(r.op==TSH_OP_OPEN&&r.result==TSH_R_OK)_session=r.session;else if(r.result!=TSH_R_OK)_session=0;[self closeSession];return YES;
 }
 if(!self.running||!asked)return YES;   /* not for the request open now */
 if(r.op==TSH_OP_OPEN){
  if(r.result!=TSH_R_OK){[self refused:r.result];return YES;}
  if(!r.session||r.length!=8||!(U32(r.payload+4)&TSH_TIER_A)){[self end:@"shell.problem.reply"];return YES;}
  _session=r.session;_lease=U32(r.payload);if(_lease>TSH_LEASE_S)_lease=TSH_LEASE_S;
  [self opened];return YES;
 }
 if(r.session!=_session&&(r.result==TSH_R_OK||r.session))return YES;   /* a refusal need not name the session */
 if(r.result!=TSH_R_OK){[self refused:r.result];return YES;}
 if(r.op==TSH_OP_PATH){
  if(_state!=TIOGlassesShellSendingPath)return YES;
  if(++_piece<_pieces)[self piece];else{[self enter:TIOGlassesShellRunning];[self ask];}
  return YES;
 }
 if(r.op!=TSH_OP_RUN||_state!=TIOGlassesShellRunning)return YES;
 BOOL paged=_command!=TSH_CMD_LOG&&_command!=TSH_CMD_PEEK32;
 if(r.cmd!=_command||(paged&&r.offset!=_offset)){[self end:@"shell.problem.reply"];return YES;}
 uint32_t cap=tsh_cap(_command),room=cap>_out.length?cap-(uint32_t)_out.length:0;
 [_out appendBytes:r.payload length:MIN((uint32_t)r.length,room)];
 if((r.flags&TSH_F_TRUNCATED)||r.length>room)_truncated=YES;
 if((r.flags&TSH_F_LAST)||_out.length>=cap){if(_out.length>=cap&&!(r.flags&TSH_F_LAST))_truncated=YES;[self end:nil];return YES;}
 if(_command==TSH_CMD_PEEK32||r.length!=TSH_PAGE){[self end:@"shell.problem.reply"];return YES;}   /* only a last page is short; peek32 has one */
 if(_command==TSH_CMD_LOG){
  if(r.total!=TSH_TOTAL_UNKNOWN&&r.total<_wanted)_wanted=r.total;   /* the ring holds less than was asked for */
  if(_wanted<=TSH_PAGE){[self end:@"shell.problem.reply"];return YES;}   /* never 0, which would mean the default */
  _wanted-=TSH_PAGE;
 }else _offset+=TSH_PAGE;
 [self ask];return YES;
}
/* A request still open is answered before the glasses take another one (BUSY): CLOSE follows its answer. */
- (void)letGo{if(self.running)_closeAfter=YES;else [self closeSession];}
- (void)stop{BOOL was=self.running;[self letGo];if(was)[self end:@"shell.problem.stopped"];}
- (void)close{
 [self letGo];_state=TIOGlassesShellIdle;_out=nil;_path=nil;_command=0;_problem=nil;_result=0;_finished=_truncated=NO;[self tell];
}
- (void)linkDown{_session=0;_closeAfter=NO;if(self.running)[self end:@"shell.problem.dropped"];}   /* the glasses end the session on a disconnect */
- (void)tick{
 if(!self.running)return;
 if(![self.peer() isEqual:_peerNow]){[self linkDown];return;}
 NSString *no=!self.readOnlyOn?@"shell.problem.off":[self hold]?:(self.allowed()?nil:@"shell.problem.notNow");
 if(no){[self letGo];[self end:no];return;}
 if(self.clock()-_since>=ReplySeconds){_session=0;[self end:@"shell.problem.noAnswer"];}   /* nothing to wait for: the lease ends it */
}
- (NSURL *)saveTo:(NSURL *)folder{
 NSData *d=self.output;if(!d.length||self.running)return nil;NSFileManager *fm=NSFileManager.defaultManager;
 if(![fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil])return nil;
 [fm setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:folder.path error:nil];[folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
 /* Created at 0600 from the start, in a side file renamed over the old one when whole: never readable by others, never half
  * written; on any failure the side file goes. */
 NSURL *u=[folder URLByAppendingPathComponent:@"last-output"];NSString *part=[u.path stringByAppendingString:@".part"];
 int fd=open(part.fileSystemRepresentation,O_WRONLY|O_CREAT|O_TRUNC|O_NOFOLLOW|O_CLOEXEC,0600);if(fd<0)return nil;
 BOOL ok=fchmod(fd,0600)==0;const uint8_t *b=d.bytes;size_t left=d.length;
 while(ok&&left){ssize_t n=write(fd,b,left);if(n<0&&errno==EINTR)continue;if(n<=0)ok=NO;else{b+=n;left-=(size_t)n;}}
 if(close(fd))ok=NO;
 if(!ok||rename(part.fileSystemRepresentation,u.fileSystemRepresentation)){unlink(part.fileSystemRepresentation);return nil;}
 return u;
}
@end
