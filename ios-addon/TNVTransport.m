#import "TNVTransport.h"
#import "NativeNavigation.h"
#import "SendLeftovers.h"
#import "display_carrier.h"
#import "DisplayDiagnostics.h"
#include <TargetConditionals.h>
static NSDictionary *FileAttributes(BOOL directory){
 NSMutableDictionary *a=[@{NSFilePosixPermissions:directory?@0700:@0600} mutableCopy];
#if TARGET_OS_IOS
 // Ephemeral BLE carrier bytes, usable after first unlock during real navigation.
 // This is not a request for less protection on user data, cookies or transcripts.
 a[NSFileProtectionKey]=NSFileProtectionCompleteUntilFirstUserAuthentication;
#endif
 return a;
}
static NSDictionary *ScopedArgs;
BOOL TNVIsScopedCall(NSString *method,NSDictionary *args){return NSThread.isMainThread&&ScopedArgs&&args==ScopedArgs&&[method isEqual:@"rayneonet_sendFile"];}
// Canonically rebuild every supported packet, rejecting mismatched lengths,
// reserved fields, CRCs, geometry and op-specific fields before SDK access.
static uint32_t U32(const uint8_t *p){return p[0]|((uint32_t)p[1]<<8)|((uint32_t)p[2]<<16)|((uint32_t)p[3]<<24);}
static unsigned U16(const uint8_t *p){return p[0]|((unsigned)p[1]<<8);}
static BOOL Valid(NSData *d){return [d isKindOfClass:NSData.class]&&tn_packet_valid(d.bytes,d.length);}
// The files RayNeo has taken and not finished with: its own number for the file -> the folder. For all transports, because a new session gets a new
// one and an old file's result may still come. The result can overtake the answer that gives the number, so while the newest file (Asked) has no
// answer the numbers of all results are kept.
static NSMutableDictionary<NSString *,NSURL *> *Out;static NSString *Asked;static NSMutableSet<NSString *> *Overtook;
static void RemoveFolder(NSURL *dir){[NSFileManager.defaultManager removeItemAtURL:dir error:nil];}
// native: its number, nil without one. refused: RayNeo said that it did not take the file. With neither, it may still have it.
static void Answered(NSString *task,NSURL *dir,NSString *native,BOOL refused){
 BOOL over=refused;if([task isEqual:Asked]){over=over||(native&&[Overtook containsObject:native]);Asked=nil;Overtook=nil;}
 if(over){RemoveFolder(dir);return;}
 if(native){if(!Out)Out=[NSMutableDictionary new];Out[native]=dir;}
}
@implementation TNVTransport {
 NSURL *_root;NSString *_device;NSString *(^_current)(void);BOOL(^_call)(NSString *,NSDictionary *,void(^)(id));
}
- (instancetype)initWithRoot:(NSURL *)root device:(NSString *)device currentDevice:(NSString *(^)(void))current call:(BOOL(^)(NSString *,NSDictionary *,void(^)(id)))call{
 if((self=[super init])){_root=root;_device=[device copy];_current=[current copy];_call=[call copy];}return self;
}
- (void)send:(NSData *)packet task:(NSString *)task submitted:(TNVSubmitted)done{
 NSAssert(NSThread.isMainThread,@"main only");if(!done)return;
 if(!Valid(packet)||!_root.isFileURL||!_device.length||!_current||![_current() isEqual:_device]||!_call||ScopedArgs||![task isKindOfClass:NSString.class]||![[NSUUID alloc]initWithUUIDString:task]){done(NO,nil);return;}
 NSFileManager *fm=NSFileManager.defaultManager;NSError *err=nil;
 if(![fm createDirectoryAtURL:_root withIntermediateDirectories:YES attributes:FileAttributes(YES) error:&err]){done(NO,nil);return;}
 NSDictionary *attr=[fm attributesOfItemAtPath:_root.path error:&err];if([attr[NSFileType] isEqual:NSFileTypeDirectory])TIOClearSendLeftovers(_root);NSArray *items=[fm contentsOfDirectoryAtURL:_root includingPropertiesForKeys:nil options:0 error:&err];
 if(err||![attr[NSFileType] isEqual:NSFileTypeDirectory]||!items||items.count>=512){done(NO,nil);return;}
 if(![fm setAttributes:FileAttributes(YES) ofItemAtPath:_root.path error:&err]){done(NO,nil);return;}
 NSURL *dir=[_root URLByAppendingPathComponent:task isDirectory:YES];
 if(![fm createDirectoryAtURL:dir withIntermediateDirectories:NO attributes:FileAttributes(YES) error:&err]){done(NO,nil);return;}
 if(![dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:&err]){RemoveFolder(dir);done(NO,nil);return;}
 NSURL *url=[dir URLByAppendingPathComponent:@"turbo-navigation.tnv"];
 if(![packet writeToURL:url options:NSDataWritingWithoutOverwriting error:&err]){RemoveFolder(dir);done(NO,nil);return;}
 if(![fm setAttributes:FileAttributes(NO) ofItemAtPath:url.path error:&err]){RemoveFolder(dir);done(NO,nil);return;}
 NSDictionary *args=@{@"deviceId":_device,@"filePath":url.path,@"taskId":task};
 __block BOOL completed=NO;
 void(^finish)(BOOL,NSString *,BOOL)=^(BOOL ok,NSString *nativeTask,BOOL refused){NSString *pinned=[nativeTask copy];dispatch_async(dispatch_get_main_queue(),^{if(completed)return;completed=YES;Answered(task,dir,ok?pinned:nil,refused);done(ok,pinned);});};
 BOOL invoked=NO;ScopedArgs=args;Asked=[task copy];Overtook=[NSMutableSet new];
 TDPDiagRecord(@"native_before",@{@"bytes":@(packet.length),@"op":@(((const uint8_t *)packet.bytes)[5]),@"request":@(U32((const uint8_t *)packet.bytes+12))});
 @try{invoked=_call(@"rayneonet_sendFile",args,^(id result){
  BOOL dict=[result isKindOfClass:NSDictionary.class];NSMutableDictionary *n=[@{@"dictionary":@(dict),@"null":@(result==nil||result==NSNull.null),@"hasSuccess":@(dict&&result[@"success"]!=nil),@"success":@(dict&&[result[@"success"] isEqual:@YES])} mutableCopy];
  if(dict)for(NSString *key in @[@"code",@"errorCode"]){if([result[key] isKindOfClass:NSNumber.class])n[key]=result[key];}
  id nativeTask=dict?result[@"taskId"]:nil;
  BOOL validTask=[nativeTask isKindOfClass:NSString.class]&&[nativeTask length]>0&&[nativeTask length]<=256;
  n[@"hasTask"]=@(validTask);n[@"taskMatch"]=@(validTask&&[nativeTask isEqual:task]);
  TDPDiagRecord(@"native_result",n);finish(dict&&[result[@"success"] isEqual:@YES]&&validTask,validTask?nativeTask:nil,dict?result[@"success"]&&![result[@"success"] isEqual:@YES]:result&&result!=NSNull.null);
 });}
 @catch(NSException *e){TDPDiagRecord(@"native_exception",@{});invoked=NO;}@finally{ScopedArgs=nil;}
 TDPDiagRecord(@"native_return",@{@"invoked":@(invoked)});
 if(!invoked)finish(NO,nil,YES);
 // Keep bounded files for uncertain native ownership. Never delete on timeout: the folder goes with the file's own result, below.
}
+ (void)fileResult:(NSDictionary *)e{
 if((!Out.count&&!Asked)||![e isKindOfClass:NSDictionary.class]||(![e[@"eventType"] isEqual:@"fileShareSuccess"]&&![e[@"eventType"] isEqual:@"fileShareFailed"])||![e[@"role"] isEqual:@"sender"])return;
 NSString *native=e[@"taskId"];if(![native isKindOfClass:NSString.class])return;
 NSURL *dir=Out[native];if(dir){[Out removeObjectForKey:native];RemoveFolder(dir);}else [Overtook addObject:native];
}
- (void)cleanup:(NSString *)task{if(![[NSUUID alloc]initWithUUIDString:task])return;NSURL *dir=[_root URLByAppendingPathComponent:task isDirectory:YES];[Out removeObjectsForKeys:[Out allKeysForObject:dir]];RemoveFolder(dir);}
@end
