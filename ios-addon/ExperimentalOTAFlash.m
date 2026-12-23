#import "OTAHost.h"
#import "TIOLanguage.h"
#import "ExperimentalOTAFeed.h"
#import "ExperimentalOTAFlash.h"
#import "TIOGlassesFileTransport.h"
#import "AppTransport.h"
#import "AppBridge.h"
#import "ExperimentalOTA.h"
#import "FirmwarePins.h"
#import "ExperimentalOTAGuard.h"
#import "HostCompatibility.h"
#include <TargetConditionals.h>
#include <math.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>
#include <string.h>
#import <objc/runtime.h>
#import <objc/message.h>
#if TIO_IMAGE_RX_LAB
#import "ImageUploadTransport.h"
#endif
#if TIO_DISPLAY_PHONE
#import "DisplayPhoneTransport.h"
#endif
#if TIO_DISPLAY_PHONE && TIO_NATIVE_NAV
#import "TNVTransport.h"
#endif
#if TARGET_OS_IPHONE && TIO_DISPLAY_FLASH
#import "DisplayPhoneUI.h"
#endif
typedef BOOL (*TIOOTAScopedSender)(NSString *,NSDictionary *);
// one row per module that sends its own scoped rayneonet_sendFile; deleting a module deletes its row and its #import.
static const TIOOTAScopedSender ScopedFileSenders[]={
#if TIO_IMAGE_RX_LAB
 TIOImageUploadIsScopedCall,
#endif
#if TIO_DISPLAY_PHONE
 TDPPhoneIsScopedCall,
#endif
#if TIO_DISPLAY_PHONE && TIO_NATIVE_NAV
 TAPIsScopedCall,
 TNVIsScopedCall,
 TIOGlassesFileIsScopedCall,
#endif
 NULL};
NSUInteger TIOOTAScopedSenderCount(void){NSUInteger n=0;for(const TIOOTAScopedSender *s=ScopedFileSenders;*s;s++)n++;return n;}
BOOL TIOOTAFileCallBlocked(NSString *method,BOOL scopedImage,NSUInteger stage){
    if(![method isKindOfClass:NSString.class])return YES;
    // Compared from the literal's side, on a plain copy: a subclass's own -isEqual: or -lowercaseString never decides.
    method=[[NSString alloc] initWithString:method];
    if([@"rayneonet_sendFile" isEqualToString:method]&&scopedImage&&stage==0)return NO;
    NSString *lower=method.lowercaseString;
    return [lower containsString:@"sendfile"]||[lower containsString:@"ota"]||[lower containsString:@"upgrade"];
}
// The stock teleprompter's file send. Compiled in every build, no TIO_* flag.
// An allow-list: anything that is not exactly this shape stays refused by
// TIOOTAFileCallBlocked. The stock app sends {deviceId, filePath, taskId} with
// filePath <container>/Library/Application Support/user_<digits>/teleprompter/<UUID>
// and taskId the same UUID; newer app versions may stage under Documents/user_<digits>/teleprompter/.
// App 1.0.37 sends a cleaned copy instead when the script holds a character the glasses can't draw (an emoji, a star,
// a check mark, the copyright sign): <UUID>.venus1-cache/<UUID> beside the script, with the same three keys.
// That one further shape passes on 1.0.37 only, and only below Library/Application Support: the app sends no such copy
// from Documents.
// Limits beyond the observed shape, kept on purpose: deviceId at most 256
// characters, at most 20 digits after user_, file name a UUID in one case.
// Where the bytes go, read from the code only (not checked on the
// device): the stock 1.0.5.5 business-0x11 receiver assembles the file in RAM
// (at most 20 MiB, MD5-checked) and only business 0x14 consumes it, with about a
// 1 MiB RAM cap; no storage write was found, but indirect calls were not
// resolved. 1.0.5.12 is inferred to behave the same.
static const off_t TIOTeleprompterMaxBytes=1048576;
static NSString *const TIOTeleprompterCopySuffix=@".venus1-cache";
// A ZIP's end-of-central-directory record sits in the last 22 + 65535 bytes.
static const off_t TIOTeleprompterEOCDWindow=65557;
// Only objects of Foundation's or CoreFoundation's own classes: no subclass
// whose count, keys, characters or equality could answer differently per read.
static BOOL TeleprompterPlain(id o,Class kind){
    if(!o||![o isKindOfClass:kind])return NO;
    const char *image=class_getImageName(object_getClass(o));
    return image&&!strncmp(image,"/System/Library/Frameworks/",27)&&(strstr(image,"/CoreFoundation.framework/")||strstr(image,"/Foundation.framework/"));
}
static BOOL TeleprompterString(id v,NSUInteger max){return [v isKindOfClass:NSString.class]&&[(NSString *)v length]>0&&[(NSString *)v length]<=max;}
// Printable ASCII only: no NUL, no Unicode normalization questions.
static BOOL TeleprompterASCII(NSString *s){for(NSUInteger i=0;i<s.length;i++){unichar c=[s characterAtIndex:i];if(c<0x20||c>0x7e)return NO;}return YES;}
// Canonical 8-4-4-4-12 hex, all lower or all upper case.
static BOOL TeleprompterUUID(NSString *s){
    if(s.length!=36)return NO;BOOL upper=NO,lower=NO;
    for(NSUInteger i=0;i<36;i++){unichar c=[s characterAtIndex:i];
        if(i==8||i==13||i==18||i==23){if(c!='-')return NO;continue;}
        if(c>='0'&&c<='9')continue;
        if(c>='a'&&c<='f'){lower=YES;continue;}
        if(c>='A'&&c<='F'){upper=YES;continue;}
        return NO;
    }
    return !(upper&&lower);
}
static BOOL TeleprompterUser(NSString *s){
    if(![s hasPrefix:@"user_"]||s.length<6||s.length>25)return NO;
    for(NSUInteger i=5;i<s.length;i++){unichar c=[s characterAtIndex:i];if(c<'0'||c>'9')return NO;}
    return YES;
}
static NSString *TeleprompterRealPath(NSString *path){
    char resolved[PATH_MAX];if(!realpath(path.UTF8String,resolved))return nil;
    NSString *r=@(resolved);return TeleprompterASCII(r)?r:nil;
}
// One enumeration of a plain dictionary of plain strings into a fresh immutable
// dictionary of fresh strings. Everything after this reads only the snapshot,
// and the hook forwards the snapshot, so the plugin reads what was checked.
static NSDictionary *TeleprompterSnapshot(id args){
    if(!TeleprompterPlain(args,NSDictionary.class))return nil;
    NSMutableDictionary *m=[NSMutableDictionary dictionaryWithCapacity:3];
    for(id k in (NSDictionary *)args){
        if(m.count>=3)return nil;
        id v=[(NSDictionary *)args objectForKey:k];
        if(!TeleprompterPlain(k,NSString.class)||!TeleprompterPlain(v,NSString.class))return nil;
        NSString *key=[[NSString alloc] initWithString:k];if(m[key])return nil;
        m[key]=[[NSString alloc] initWithString:v];
    }
    return [m copy];
}
// Walks root/components with O_NOFOLLOW at every step, so no component can be
// a symlink at open time, then checks the file on the descriptor it opened.
// Accepted window: the plugin opens the path again after this check. Only the
// app writes under its container (UIFileSharingEnabled is false in RayNeo's app),
// and the glasses-side receiver is the backstop for anything swapped in between.
static BOOL TeleprompterFileOK(NSString *root,NSArray<NSString *> *components,NSString *path){
    struct stat ls,fs;
    if(lstat(path.UTF8String,&ls)||!S_ISREG(ls.st_mode))return NO;
    int dir=open(root.UTF8String,O_RDONLY|O_DIRECTORY|O_CLOEXEC);if(dir<0)return NO;
    for(NSUInteger i=0;i+1<components.count;i++){
        int next=openat(dir,components[i].UTF8String,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);close(dir);
        if(next<0)return NO;dir=next;
    }
    int fd=openat(dir,components.lastObject.UTF8String,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);close(dir);
    if(fd<0)return NO;
    BOOL ok=!fstat(fd,&fs)&&S_ISREG(fs.st_mode)&&fs.st_dev==ls.st_dev&&fs.st_ino==ls.st_ino&&fs.st_nlink==1&&fs.st_size>0&&fs.st_size<=TIOTeleprompterMaxBytes;
    // Not a ZIP: no "PK" at offset 0 and no end-of-central-directory signature in the tail
    // (catches a ZIP behind a BOM or any other prefix). Both reads use this descriptor.
    if(ok){uint8_t magic[2]={0,0};ssize_t n=pread(fd,magic,2,0);ok=n>=1&&!(n==2&&magic[0]=='P'&&magic[1]=='K');}
    if(ok){
        off_t start=fs.st_size>TIOTeleprompterEOCDWindow?fs.st_size-TIOTeleprompterEOCDWindow:0;size_t want=(size_t)(fs.st_size-start);
        uint8_t *tail=malloc(want);ok=tail!=NULL;
        if(ok){size_t got=0;while(got<want){ssize_t r=pread(fd,tail+got,want-got,start+(off_t)got);if(r<=0)break;got+=(size_t)r;}
            ok=got==want&&!memmem(tail,want,"PK\x05\x06",4);free(tail);}
    }
    close(fd);return ok;
}
static NSDictionary *TeleprompterCheck(NSString *container,NSString *method,id args,NSUInteger otaStage){
    if(otaStage!=0||!TeleprompterPlain(method,NSString.class))return nil;
    if(![@"rayneonet_sendFile" isEqualToString:[[NSString alloc] initWithString:method]])return nil;
    NSDictionary *a=TeleprompterSnapshot(args);
    if(a.count!=3||![[NSSet setWithArray:a.allKeys] isEqualToSet:[NSSet setWithObjects:@"deviceId",@"filePath",@"taskId",nil]])return nil;
    NSString *device=a[@"deviceId"],*path=a[@"filePath"],*task=a[@"taskId"];
    if(!TeleprompterString(device,256)||!TeleprompterString(path,PATH_MAX-1)||!TeleprompterString(task,36))return nil;
    if(!TeleprompterASCII(path)||![path hasPrefix:@"/"]||!TeleprompterUUID(task))return nil;
    // The container comes from the app (NSHomeDirectory()), never from the path.
    if(!TeleprompterString(container,PATH_MAX-1))return nil;
    container=[[NSString alloc] initWithString:container];
    if(!TeleprompterASCII(container)||![container hasPrefix:@"/"]||[container hasSuffix:@"/"])return nil;
    NSString *root=TeleprompterRealPath(container);if(!root)return nil;
    // iOS reports the container as /var/..., whose realpath is /private/var/...: accept either spelling of the same root.
    NSString *suffix=nil;
    for(NSString *prefix in @[container,root]){NSString *p=[prefix stringByAppendingString:@"/"];if([path hasPrefix:p]){suffix=[path substringFromIndex:p.length];break;}}
    if(!suffix)return nil;
    NSArray<NSString *> *c=[suffix componentsSeparatedByString:@"/"];NSUInteger user;
    if(c.count>=5&&[@"Library" isEqualToString:c[0]]&&[@"Application Support" isEqualToString:c[1]])user=2;
    else if(c.count==4&&[@"Documents" isEqualToString:c[0]])user=1;
    else return nil;
    // The script itself, or on 1.0.37 its cleaned copy, one folder down. The folder's name must be the task's, letter for letter.
    // Below Documents the count above is exactly 4, so only the script itself passes there.
    NSUInteger file=user+2;
    if(c.count==file+2&&TIOHostIs1037(NSBundle.mainBundle.infoDictionary)&&[[task stringByAppendingString:TIOTeleprompterCopySuffix] isEqualToString:c[file]])file++;
    if(c.count!=file+1||!TeleprompterUser(c[user])||![@"teleprompter" isEqualToString:c[user+1]]||![task isEqualToString:c[file]])return nil;
    // No symlink anywhere below the root, no "..", "." or "//": the resolved path is the path itself.
    NSString *expected=[[root stringByAppendingString:@"/"] stringByAppendingString:suffix];
    if(![expected isEqualToString:TeleprompterRealPath(path)])return nil;
    return TeleprompterFileOK(root,c,expected)?a:nil;
}
NSDictionary *TIOStockTeleprompterSendSnapshotIn(NSString *container,NSString *method,id args,NSUInteger otaStage){
    @try{return TeleprompterCheck(container,method,args,otaStage);}@catch(__unused id e){return nil;}
}
BOOL TIOStockTeleprompterSendAllowedIn(NSString *container,NSString *method,id args,NSUInteger otaStage){
    return TIOStockTeleprompterSendSnapshotIn(container,method,args,otaStage)!=nil;
}
BOOL TIOStockTeleprompterSendAllowed(NSString *method,id args,NSUInteger otaStage){
    return TIOStockTeleprompterSendAllowedIn(NSHomeDirectory(),method,args,otaStage);
}
// The call the hook forwards for an allowed teleprompter send: built from the
// method literal and the checked snapshot, never from the caller's objects.
id TIOStockTeleprompterForwardCall(NSDictionary *snapshot){
    Class cls=NSClassFromString(@"FlutterMethodCall");SEL make=NSSelectorFromString(@"methodCallWithMethodName:arguments:");
    if(![snapshot isKindOfClass:NSDictionary.class]||![cls respondsToSelector:make])return nil;
    @try{return ((id(*)(id,SEL,id,id))objc_msgSend)(cls,make,@"rayneonet_sendFile",snapshot);}@catch(__unused id e){return nil;}
}
static id Error(NSError **error,NSString *s){if(error)*error=[NSError errorWithDomain:@"TurboIO.OTAFlash" code:1 userInfo:@{NSLocalizedDescriptionKey:s}];return nil;}
static BOOL Number(id n,NSUInteger *out){
    if(![n isKindOfClass:NSNumber.class]||CFGetTypeID((__bridge CFTypeRef)n)==CFBooleanGetTypeID()||CFNumberIsFloatType((__bridge CFNumberRef)n)||[n longLongValue]<0)return NO;
    uint64_t v=[n unsignedLongLongValue];if(v>UINT32_MAX)return NO;*out=(NSUInteger)v;return YES;
}
// The RayneoNet plugin bridge narrows businessId with UInt8(truncating:),
// so 265 (9+256k) goes on the wire as business 9. Every send path and the
// receive monitor read the id through this helper: above 255 is malformed.
static BOOL Business(id n,NSUInteger *out){NSUInteger v=0;if(!Number(n,&v)||v>UINT8_MAX)return NO;*out=v;return YES;}
static BOOL Var(const uint8_t *b,NSUInteger n,NSUInteger *at,uint64_t *v){*v=0;for(unsigned i=0;i<5;i++){if(*at>=n)return NO;uint8_t x=b[(*at)++];if(i==4&&(x&0xf0))return NO;*v|=(uint64_t)(x&127)<<(i*7);if(!(x&128))return i==0||x!=0;}return NO;}
NSDictionary *TIOOTAFrame(NSData *data){
    if(![data isKindOfClass:NSData.class]||data.length<4||data.length>65536)return nil;
    const uint8_t *b=data.bytes;NSUInteger at=0;unsigned seen=0;uint64_t version=0,type=0;NSData *json=[NSData data],*binary=[NSData data];
    while(at<data.length){uint64_t key,v;if(!Var(b,data.length,&at,&key))return nil;unsigned tag=(unsigned)(key>>3),wire=key&7;
        if(tag<1||tag>6||(seen&(1u<<tag)))return nil;seen|=1u<<tag;
        if(tag==3||tag==4){if(wire!=2||!Var(b,data.length,&at,&v)||v>data.length-at)return nil;if(tag==3)json=[data subdataWithRange:NSMakeRange(at,(NSUInteger)v)];else binary=[data subdataWithRange:NSMakeRange(at,(NSUInteger)v)];at+=(NSUInteger)v;}
        else{if(wire!=0||!Var(b,data.length,&at,&v))return nil;if(tag==1)version=v;if(tag==2)type=v;if(tag==6&&v!=0)return nil;}
    }
    if(version!=1||!type)return nil;
    id obj=json.length?[NSJSONSerialization JSONObjectWithData:json options:0 error:nil]:@{};
    if(![obj isKindOfClass:NSDictionary.class]&&![obj isKindOfClass:NSArray.class])return nil;
    return @{@"type":@(type),@"json":obj,@"binary":binary};
}
// The package selection (TIOOTASelectPackage). Its own lock is held only around these two numbers and nothing is
// called inside it, so the gate, the feed and the wizard can read it while holding their own locks.
static NSUInteger SelectedPackage,SelectionGeneration;
static NSObject *SelectionLock(void){static NSObject *lock;static dispatch_once_t once;dispatch_once(&once,^{lock=[NSObject new];});return lock;}
NSUInteger TIOOTASelectedPackageIndex(void){@synchronized(SelectionLock()){return SelectedPackage;}}
NSUInteger TIOOTASelectionGeneration(void){@synchronized(SelectionLock()){return SelectionGeneration;}}
NSDictionary *TIOOTASelectedPackage(void){return TIOOTAPackageAt(TIOOTASelectedPackageIndex());}
@interface TIOOTAFlashGate()
- (BOOL)selectPackage:(NSUInteger)index error:(NSError **)error;
- (BOOL)revokeBeforeStart:(NSString *)reason kind:(NSString *)kind;
- (void)expire:(NSTimeInterval)now;
- (NSUInteger)grant;
- (BOOL)allows:(NSData *)payload device:(NSString *)device uptime:(NSTimeInterval)now grant:(NSUInteger)grant;
@end
@implementation TIOOTAFlashGate{
    // The capture made at authorization (stage 1) from the package selected then: its members, manifest, name,
    // OtaVersion and ZIP size. Cleared only by a cancel, which is refused once a transfer has started.
    NSDictionary<NSString *,NSData *> *_files;NSArray *_manifest;NSString *_device,*_failure,*_package,*_otaVersion;
    NSString *_revokedKind;   // "expired", "dropped", "again", "version" or "request": which page text goes with the reason below
    NSUInteger _grants;   // how many authorizations there were
    NSString *_revoked;   // why an unused authorization ended by itself; kept until the next one, or the user takes one back
    NSTimeInterval _deadline;NSUInteger _stage,_slices,_bytes,_zipBytes;BOOL _versionSent,_manifestSent;
}
- (BOOL)prepareDirectory:(NSURL *)directory device:(NSString *)device uptime:(NSTimeInterval)now error:(NSError **)error{
    @synchronized(self){return [self prepareDirectory:directory package:TIOOTASelectedPackageIndex() device:device uptime:now error:error];}
}
- (BOOL)prepareDirectory:(NSURL *)directory package:(NSUInteger)index device:(NSString *)device uptime:(NSTimeInterval)now error:(NSError **)error{
    @synchronized(self){
        if(_stage||![device isKindOfClass:NSString.class]||!device.length||device.length>200||!isfinite(now)||now<0){Error(error,TIOText(@"当前不是可授权状态或没有有效设备；未开放。"));return NO;}
        // The package selected at this moment, which must be the one the caller checked. On the app's gate a change of
        // selection takes this gate's lock (selectPackage:), so it cannot happen between this check and the capture.
        NSDictionary *package=TIOOTAPackageAt(index);
        if(!package||index!=TIOOTASelectedPackageIndex()){Error(error,TIOText(@"ota.package.changed"));return NO;}
        // Every member the package pins, read once and checked by size and SHA-256 (FirmwarePins.h); the slices are compared with these bytes.
        NSDictionary *files=TIOCopyExperimentalOTAPayloads(directory,package,error);if(!files)return NO;
        id manifest=[NSJSONSerialization JSONObjectWithData:files[@"OtaFileInfo.json"] options:0 error:nil];
        if(![manifest isKindOfClass:NSArray.class]){Error(error,[NSString stringWithFormat:TIOText(@"ota.identity.payloadMismatch"),@"OtaFileInfo.json",TIOOTAPackageDisplayName(package)]);return NO;}
        _files=files;_manifest=manifest;_package=[package[@"name"] copy];_otaVersion=[package[@"otaVersion"] copy];_zipBytes=[package[@"zipBytes"] unsignedIntegerValue];
        _device=[device copy];_deadline=now+900;_stage=1;_grants++;_failure=_revoked=_revokedKind=nil;return YES;
    }
}
// The one place the selection changes (TIOOTASelectPackage calls it on the app's gate). Under this gate's lock, so it
// and the gate's own transitions never interleave: refused at stage 2 or 3 (nothing changes, the capture stays);
// otherwise a stage-1 authorization is cancelled first, and the generation counter moves on.
- (BOOL)selectPackage:(NSUInteger)index error:(NSError **)error{
    @synchronized(self){
        if(!TIOOTAPackageAt(index)){Error(error,TIOText(@"ota.package.unknown"));return NO;}
        if(_stage>=2){Error(error,TIOText(@"ota.package.locked"));return NO;}
        if(index==TIOOTASelectedPackageIndex())return YES;
        [self cancel];
        @synchronized(SelectionLock()){SelectedPackage=index;SelectionGeneration++;}
        return YES;
    }
}
// The authorization that stands unused, by its number; 0 when there is none.
- (NSUInteger)grant{@synchronized(self){return _stage==1?_grants:0;}}
- (BOOL)allows:(NSData *)payload device:(NSString *)device uptime:(NSTimeInterval)now{@synchronized(self){return [self allows:payload device:device uptime:now grant:_grants];}}
// grant: what -grant said before the caller's own checks. A start goes out only under that authorization, so one that was checked while nothing
// was authorized, and then waited here while the files were read, is refused.
- (BOOL)allows:(NSData *)payload device:(NSString *)device uptime:(NSTimeInterval)now grant:(NSUInteger)grant{
    @synchronized(self){
        NSDictionary *f=TIOOTAFrame(payload);NSUInteger t=[f[@"type"] unsignedIntegerValue];id j=f[@"json"];NSData *binary=f[@"binary"];
        BOOL dict=[j isKindOfClass:NSDictionary.class],empty=dict&&[j count]==0&&!binary.length;
        // 1 = OS version, 2 = battery. Idle is 11, NOT 2: official 1.0.5
        // failure recovery was seen to send msgType=11.
        // Allow its empty read even after a blocked start so the official
        // recovery loop can establish that no glasses transfer is active.
        if((t==1||t==2||t==11)&&empty)return YES;
        NSUInteger n=0;
        // The size query: at stage 0 for the selected package's ZIP, from stage 1 on for the captured package's only.
        NSUInteger size=_stage?_zipBytes:[TIOOTASelectedPackage()[@"zipBytes"] unsignedIntegerValue];
        if(t==3&&dict&&[j count]==1&&Number(j[@"OtaSize"],&n)&&size&&n==size&&!binary.length)return YES;
        if(!_stage){if(t==4){NSString *name=TIOOTAPackageDisplayName(TIOOTASelectedPackage());_failure=_revoked?:[NSString stringWithFormat:TIOText(@"ota.identity.notAuthorized"),name,name];}return NO;}
        if(_stage==3||!isfinite(now)||now<0)return NO;
        [self expire:now];if(!_stage)return NO;
        BOOL ok=[device isEqual:_device];
        if(t==4)ok=ok&&_stage==1&&grant==_grants&&dict&&[j count]==1&&Number(j[@"Mode"],&n)&&n==2&&!binary.length;
        else if(t==5)ok=ok&&_stage==2&&dict&&_otaVersion.length&&[j isEqual:@{@"OtaVersion":_otaVersion}]&&!binary.length;
        else if(t==6)ok=ok&&_stage==2&&_versionSent&&[j isKindOfClass:NSArray.class]&&[j isEqual:_manifest]&&!binary.length;
        else if(t==7){
            NSUInteger start=0,size=0;NSString *name=dict?j[@"Name"]:nil;NSData *file=[name isKindOfClass:NSString.class]?_files[name]:nil;
            ok=ok&&_stage==2&&_manifestSent&&dict&&[j count]==3&&file&&![name isEqual:@"OtaFileInfo.json"]&&Number(j[@"Start"],&start)&&Number(j[@"Size"],&size)&&size>0&&size<=51200&&start<file.length&&size<=file.length-start&&binary.length==size;
            if(ok)ok=memcmp(binary.bytes,(const uint8_t *)file.bytes+start,size)==0;
            if(ok){_slices++;_bytes+=size;}
        }else ok=NO;
        if(!ok){_failure=TIOText(@"非预期设备、会话、清单或分片，发送被拒绝");if(_stage==2)_stage=3;return NO;}
        if(t==4)_stage=2;if(t==5)_versionSent=YES;if(t==6)_manifestSent=YES;return YES;
    }
}
- (BOOL)cancel{@synchronized(self){if(_stage>=2)return NO;_stage=0;_files=nil;_manifest=nil;_device=nil;_package=nil;_otaVersion=nil;_zipBytes=0;_deadline=0;_revoked=_revokedKind=nil;return YES;}}
// Ends an authorization that has not been used: stage 1 goes back to 0 with the reason as the failure. At any other stage nothing
// changes and the answer is NO, so a running transfer goes on.
- (BOOL)revokeBeforeStart:(NSString *)reason kind:(NSString *)kind{@synchronized(self){if(_stage!=1||![self cancel])return NO;_failure=_revoked=[reason copy];_revokedKind=[kind copy];return YES;}}
// The 15 minutes are over and no start went out: the authorization ends with that as its reason.
- (void)expire:(NSTimeInterval)now{@synchronized(self){if(_stage==1&&now>=_deadline)[self revokeBeforeStart:TIOText(@"ota.install.expired") kind:@"expired"];}}
- (NSDictionary *)status{@synchronized(self){return @{@"stage":@(_stage),@"authorized":@(_stage==1||_stage==2),@"started":@(_stage>=2),@"package":_package?:@"",@"versionMatched":@(_versionSent),@"manifestMatched":@(_manifestSent),@"validatedSlices":@(_slices),@"validatedSliceBytes":@(_bytes),@"failure":_failure?:@"",@"revoked":_revoked?:@"",@"revokedKind":_revokedKind?:@"",@"runtimeValidated":@NO};}}
@end
BOOL TIOOTAFlashBuild(void){
#if TARGET_OS_IPHONE && TIO_OTA_FLASH_ENABLED
#if TIO_DISPLAY_FLASH
    // Compiled experimental builds must stay gated even if Info.plist is stale.
    // Authorization/feed still require the exact marker below.
    return YES;
#else
    return TIOOTAHostMatches(NSBundle.mainBundle.infoDictionary);
#endif
#else
    return NO;
#endif
}
// Goes on while the phone sleeps, so 15 minutes are 15 minutes.
static NSTimeInterval Elapsed(void){return clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9;}
// The device and the reported OsVersion of the last accepted version read; cleared by a disconnect, unbind or unpair
// call and by every new type-1 reply.
static TIOOTAFlashGate *Gate;static NSString *ObservedDevice,*ObservedVersion;static BOOL ObservedHere;   // read on this connection
static NSString *ReportedVersion;   // the last reported version, accepted or not: for the page's words only (TIOOTAAlreadyRuns)
static BOOL ReportedWaits;          // and that reply did not call the last update confirmed: for the page's words only
static NSUInteger LinkChanges;   // how often a connection came or went
static NSString *LowDevice,*LowWord;   // the last word about Bluetooth LE, and whose; "authSuccess" is the only one for a link that is up
// What the last authorization of a package newer than 1.0.6.11 rests on: the connection (the count above at that time), the glasses and the
// version they reported. GrantOther: they have said something else since. GrantAsked: it also needed the installer reading.
// GrantEarly: Bluetooth LE wasn't up yet, so RayNeo AI's next try ends it and nothing is wrong.
static BOOL GrantOfConnection,GrantOther,GrantAsked,GrantEarly;static NSUInteger GrantChanges,GrantsDropped;static NSString *GrantDevice,*GrantVersion;
BOOL TIOOTAAutoUpdateDisabled(NSDictionary *preferences){
    if(![preferences isKindOfClass:NSDictionary.class])return NO;
    NSUInteger found=0;
    for(id key in preferences){if(![key isKindOfClass:NSString.class]||![key hasSuffix:@"_ota_firmware_auto_update"])continue;found++;
        id v=preferences[key];if([v isKindOfClass:NSString.class]){if(![v isEqual:@"false"])return NO;}
        else if(![v isKindOfClass:NSNumber.class]||CFGetTypeID((__bridge CFTypeRef)v)!=CFBooleanGetTypeID()||[v boolValue])return NO;
    }
    return found>0;
}
static TIOOTAFlashGate *Current(void){@synchronized(NSProcessInfo.processInfo){if(!Gate)Gate=[TIOOTAFlashGate new];return Gate;}}
BOOL TIOOTASelectPackage(NSUInteger index,NSError **error){return [Current() selectPackage:index error:error];}
// YES when at least one package of the release accepts this OsVersion (what a type-1 reply may store).
static BOOL AnyPackageAccepts(id version){
    if(![version isKindOfClass:NSString.class])return NO;
    for(NSUInteger i=0;i<TIOOTAPackageCount();i++)if([TIOOTAPackageAt(i)[@"acceptOsVersions"] containsObject:version])return YES;
    return NO;
}
// The flash session stage the file guard reads (test.py's stock-teleprompter group substitutes this seam).
static NSUInteger GateStage(void){return [[Current() status][@"stage"] unsignedIntegerValue];}
BOOL TIOOTAFlashProtected(void){
#if TARGET_OS_IPHONE && TIO_DISPLAY_FLASH
    if(!TIOOTAHostMatches(NSBundle.mainBundle.infoDictionary))return NO;
#endif
    // A download-only host has no flash path: the feed offers nothing there.
    if(TIOOTADownloadOnlyHost())return NO;
    return TIOOTAFlashBuild()&&[TIOOTAGuardStatus()[@"transportHookReady"] boolValue];
}
BOOL TIOOTAFlashDisableAutoUpdate(void){
    if(!TIOOTAFlashProtected())return NO;
    NSUserDefaults *p=NSUserDefaults.standardUserDefaults;NSMutableArray *keys=[NSMutableArray new];
    for(NSString *key in p.dictionaryRepresentation)if([key hasSuffix:@"_ota_firmware_auto_update"])[keys addObject:key];
    // Do not guess between accounts. The private pre-install preference backup
    // preserves the old value; no account identifiers are written to reports.
    if(keys.count!=1)return NO;id v=[p objectForKey:keys[0]];
    if([v isKindOfClass:NSString.class]&&([v isEqual:@"true"]||[v isEqual:@"false"]))[p setObject:@"false" forKey:keys[0]];
    else if([v isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)v)==CFBooleanGetTypeID())[p setBool:NO forKey:keys[0]];
    else return NO;
    [p synchronize];return YES;
}
static id Get(id obj,NSString *key){@try{return [obj valueForKey:key];}@catch(NSException *e){return nil;}}
// Download-only host, 1.0.37/557 without its full-profile marker. The refusal below is compiled in every
// build and depends on no TIO_* flag. 04: on 1.0.37 an addon with 03 refuses nothing. Raise the
// number, here and in the packager, the wrapper and the gate, whenever the guard covers more than before.
NSString *const TIOOTADownloadOnlyGuardMarker=@"ota guard=DOWNLOAD-ONLY-GUARD-04; flag-independent; businessId above 255 refused; stock teleprompter sendFile allow-listed; business 9 refused except the empty version query";
BOOL TIOOTADownloadOnlyHost(void){
    NSDictionary *info=NSBundle.mainBundle.infoDictionary;
    NSString *profile=TIOHostProfileFor(TIOHostMainImage(),info);id marker=info[@"TIOHostProfile"];
    // The packager's marker alone also counts: refusing more is the safe side.
    return TIOHostProfileIsDownloadOnly(profile)||TIOHostProfileIsDownloadOnly(marker);
}
// teleprompter (may be NULL) receives the checked snapshot when the call passes as the stock teleprompter send.
static BOOL DownloadOnlyBlock(id call,NSDictionary **teleprompter){
    NSString *method=Get(call,@"method");NSDictionary *args=Get(call,@"arguments");
    if(![method isKindOfClass:NSString.class])return YES;
    if([@"rayneonet_sendMessage" isEqualToString:method]){
        NSUInteger business=0;if(![args isKindOfClass:NSDictionary.class]||!Business(args[@"businessId"],&business))return YES;
        if(business!=9)return NO;
        id data=args[@"payload"];if(![data isKindOfClass:NSData.class])data=Get(data,@"data");
        return !TIOOTAIsEmptyVersionQuery(data);
    }
    // No addon file sender is scoped here: the download-only host sends nothing of its own.
    // The one stock file send let through is the narrow teleprompter shape; the stage must be 0 here too.
    NSUInteger stage=GateStage();
    NSDictionary *snapshot=TIOStockTeleprompterSendSnapshotIn(NSHomeDirectory(),method,args,stage);
    BOOL blocked=TIOOTAFileCallBlocked(method,snapshot!=nil,stage);
    if(teleprompter&&!blocked)*teleprompter=snapshot;
    return blocked;
}
BOOL TIOOTADownloadOnlyBlockCall(id call){return DownloadOnlyBlock(call,NULL);}
// Full host (profile ios1037 on 1.0.37/557): every business-9 frame goes through the one gate (TIOOTAFlashGate)
// in every build, whatever TIO_OTA_FLASH_ENABLED, TIO_DISPLAY_FLASH or TIO_DISPLAY_PHONE say. At stage 0
// the gate passes only the empty reads 1, 2, 11 and the size query 3 for the bundled ZIP; types 4 to 7
// need one authorization (TIOOTAFlashAuthorize), which only a flash build on the exact host can give.
NSString *const TIOOTAFullHostGuardMarker=@"ota guard=FULL-HOST-GATE-01; flag-independent; business 9 transfer frames refused without one confirmation; reads and the exact size query pass";
BOOL TIOOTAFullHost(void){
    if(TIOOTADownloadOnlyHost())return NO;
    NSDictionary *info=NSBundle.mainBundle.infoDictionary;
    NSString *profile=TIOHostProfileFor(TIOHostMainImage(),info);id marker=info[@"TIOHostProfile"];
    // Any one sign of a full build counts: refusing more is the safe side. The known image with any other marker
    // is download-only and was answered above. This opens no transfer: TIOOTAFlashAuthorize checks the exact host.
    return [profile isEqual:TIO_HOST_PROFILE_1037_FULL]||[marker isEqual:TIO_HOST_PROFILE_1037_FULL];
}
// The RayNeo AI app, any version (the bundle identifier only).
BOOL TIOOTARayNeoHost(void){return [NSBundle.mainBundle.infoDictionary[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"];}
// A host whose OTA guard profile this build knows: 1.0.37/557, download-only or full.
BOOL TIOOTAKnownHost(void){return TIOOTADownloadOnlyHost()||TIOOTAFullHost();}
// ---- the stops, checked before the download window opens and again at authorization; the request stop also at the start ----
static NSArray<NSDictionary *> *LastStops;
NSURL *TIOOTAAppDownloadFolder(void){return [NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/ota"] isDirectory:YES];}
// The text of the request stop, or nil when the server's count can be read and is 0.
static NSString *RequestStop(NSDictionary *feed,NSUInteger *count){
    NSUInteger requests=0;BOOL read=[feed isKindOfClass:NSDictionary.class]&&Number(feed[@"foreignRequests"],&requests);
    if(count)*count=requests;
    return read&&!requests?nil:[NSString stringWithFormat:TIOText(@"ota.stop.request"),(unsigned long)MAX(requests,(NSUInteger)1)];
}
NSArray<NSDictionary *> *TIOOTAStopsIn(NSURL *otaRoot,NSDictionary *feed,BOOL afterDownload){
    NSMutableArray<NSDictionary *> *stops=[NSMutableArray new];
    // 3. A host the guard does not know.
    if(!TIOOTAKnownHost())[stops addObject:@{@"stop":@"host",@"message":TIOText(@"ota.stop.host")}];
    // 2. An update request the local server did not recognise, in this process (the count is never reset).
    NSUInteger requests=0;NSString *request=RequestStop(feed,&requests);
    if(request)[stops addObject:@{@"stop":@"request",@"count":@(requests),@"message":request}];
    // 1. A foreign firmware package in the app's download folder.
    NSError *error=nil;NSArray<NSString *> *foreign=TIOOTAForeignPackagesIn(otaRoot,afterDownload,&error);
    if(!foreign)[stops addObject:@{@"stop":@"package",@"names":@[],@"message":error.localizedDescription?:TIOText(@"ota.stop.folderUnreadable")}];
    else if(foreign.count){NSArray *shown=foreign.count>5?[[foreign subarrayWithRange:NSMakeRange(0,5)] arrayByAddingObject:@"…"]:foreign;
        [stops addObject:@{@"stop":@"package",@"names":foreign,@"message":[NSString stringWithFormat:TIOText(@"ota.stop.package"),[shown componentsJoinedByString:@", "]]}];}
    @synchronized(NSProcessInfo.processInfo){LastStops=[stops copy];}
    return stops;
}
BOOL TIOOTACheckStops(BOOL afterDownload,NSError **error){
    NSArray<NSDictionary *> *stops=TIOOTAStopsIn(TIOOTAAppDownloadFolder(),TIOExperimentalOTAFeedStatus(),afterDownload);
    if(!stops.count)return YES;
    Error(error,stops[0][@"message"]);return NO;
}
// The file-call rule: an addon scoped sender, then the stock teleprompter shape (only at stage 0), else TIOOTAFileCallBlocked.
static BOOL FileCallBlock(NSString *method,id args,NSDictionary **teleprompter){
    // The pinned files path uses business 9 frames, never sendFile / ZIP mode.
    BOOL scopedImage=NO;for(const TIOOTAScopedSender *s=ScopedFileSenders;*s&&!scopedImage;s++)scopedImage=(*s)(method,args);
    NSUInteger stage=GateStage();
    // An addon scoped sender decides first; otherwise the stock teleprompter shape passes like a scoped call, only at stage 0.
    NSDictionary *snapshot=scopedImage?nil:TIOStockTeleprompterSendSnapshotIn(NSHomeDirectory(),method,args,stage);
    BOOL blocked=TIOOTAFileCallBlocked(method,scopedImage||snapshot,stage);
    if(teleprompter&&!blocked)*teleprompter=snapshot;
    return blocked;
}
// A well-formed rayneonet_sendMessage call with businessId 9 (the same reading the guard uses).
static BOOL Business9Call(id call){
    NSString *method=Get(call,@"method");NSDictionary *args=Get(call,@"arguments");NSUInteger business=0;
    return [method isKindOfClass:NSString.class]&&[@"rayneonet_sendMessage" isEqualToString:method]&&[args isKindOfClass:NSDictionary.class]&&Business(args[@"businessId"],&business)&&business==9;
}
// A disconnect, unbind or unpair call forgets the version read and revokes a stage 1 grant. RayNeo AI did it on purpose, so it isn't counted as
// a dropped connection (EndGrant).
static void ObserveDisconnect(id method){
    if(![method isKindOfClass:NSString.class])return;
    if([[method lowercaseString] containsString:@"disconnect"]||[[method lowercaseString] containsString:@"unbind"]||[[method lowercaseString] containsString:@"unpair"]){@synchronized(NSProcessInfo.processInfo){ObservedDevice=nil;ObservedVersion=nil;ReportedVersion=nil;}BOOL asked;@synchronized(NSProcessInfo.processInfo){asked=GrantAsked;}[Current() revokeBeforeStart:TIOText(asked?@"ota.installer.dropped":@"ota.version.dropped") kind:asked?@"dropped":@"version"];}
}
// The last refused business-9 frame, for a dry run on a new host (preparation-status.json,
// flashGate.lastRefusedFrame): its type, the names of its JSON keys, the Mode (type 4), OtaSize (type 3)
// and OtaVersion (type 5) values when present, the binary length, the gate stage and whether the host was
// download-only. Bookkeeping after the verdict only: it never changes what is refused. Glasses OTA frames
// carry no account data; other keys are kept by name only.
static NSDictionary *LastRefused;static NSUInteger RefusedFrames;
static void NoteRefused(id call){
    if(!Business9Call(call))return;
    NSDictionary *args=Get(call,@"arguments");id data=args[@"payload"];if(![data isKindOfClass:NSData.class])data=Get(data,@"data");
    NSDictionary *f=[data isKindOfClass:NSData.class]?TIOOTAFrame(data):nil;
    NSMutableDictionary *note=[@{@"type":f?f[@"type"]:@(-1),@"parsed":@(f!=nil),@"stage":@(GateStage()),@"downloadOnlyHost":@(TIOOTADownloadOnlyHost())} mutableCopy];
    if(f){
        id j=f[@"json"];note[@"binaryBytes"]=@([f[@"binary"] length]);
        if([j isKindOfClass:NSDictionary.class]){
            NSMutableArray *keys=[NSMutableArray new];
            for(id k in j)if([k isKindOfClass:NSString.class]&&keys.count<8)[keys addObject:[k length]>32?[k substringToIndex:32]:k];
            note[@"keys"]=[keys sortedArrayUsingSelector:@selector(compare:)];
            for(NSString *k in @[@"Mode",@"OtaSize"]){NSUInteger n=0;if(Number(j[k],&n))note[k]=@(n);}
            id v=j[@"OtaVersion"];if([v isKindOfClass:NSString.class])note[@"OtaVersion"]=[v length]>64?[v substringToIndex:64]:v;
        }else if([j isKindOfClass:NSArray.class])note[@"rows"]=@([j count]);
    }
    @synchronized(NSProcessInfo.processInfo){LastRefused=note;RefusedFrames++;}
}
// Called by the hook's guard stage (MethodHookStages.h) after a refusal; never throws.
void TIOOTAFlashNoteRefused(id call){@try{NoteRefused(call);}@catch(__unused id e){}}
// Between authorization and start the request stop still holds: a start frame (type 4) is refused, and the unused authorization ends,
// when the server has met a request it doesn't recognise since. Nothing is asked once the transfer runs: breaking it off would leave the
// glasses in the middle of a package. The server is asked here, outside the gate's lock: its status takes the process lock, which other
// code holds while it asks the gate.
static BOOL StartStopped(NSData *frame){
    if(GateStage()!=1||![TIOOTAFrame(frame)[@"type"] isEqual:@4])return NO;
    NSString *request=RequestStop(TIOExperimentalOTAFeedStatus(),NULL);
    return request&&[Current() revokeBeforeStart:request kind:@"request"];
}
typedef NS_ENUM(NSInteger,GrantEnd){GrantStands,GrantDropped,GrantContradicted};
static GrantEnd GrantNow(void){@synchronized(NSProcessInfo.processInfo){return !GrantOfConnection?GrantStands:LinkChanges!=GrantChanges?GrantDropped:GrantOther?GrantContradicted:GrantStands;}}
// Bluetooth LE is known not to be up for these glasses: they talk over MFi alone, and RayNeo AI tries again every 23 s.
static BOOL WaitsForLow(NSString *device){@synchronized(NSProcessInfo.processInfo){return device&&[LowDevice isEqual:device]&&![LowWord isEqual:@"authSuccess"];}}
// Takes back an unused authorization that no longer rests on what it was given for. The text names the row that is to be done again: the installer
// reading, or the version when no reading was needed. The second dropped connection since launch says to stop trying and send the log; one before Bluetooth LE was up
// is expected and doesn't count.
static BOOL EndGrant(GrantEnd why){
    BOOL again,asked,early;@synchronized(NSProcessInfo.processInfo){early=GrantEarly;again=GrantsDropped>0&&!early;asked=GrantAsked;}
    if(why==GrantStands)return NO;
    if(why==GrantContradicted)return [Current() revokeBeforeStart:TIOText(@"ota.version.changed") kind:@"version"];
    if(![Current() revokeBeforeStart:TIOText(again?@"ota.installer.droppedAgain":asked?@"ota.installer.dropped":@"ota.version.dropped") kind:again?@"again":asked?@"dropped":@"version"])return NO;
    if(!early)@synchronized(NSProcessInfo.processInfo){GrantsDropped++;}
    return YES;
}
// The same for what the authorization rests on: it counts as given the moment the files are read, a little before TIOOTAFlashAuthorize looks
// again. A start in between must not go out when the connection or the reported version has changed.
static BOOL StartOnOtherGround(NSData *frame){
    if(GateStage()!=1||![TIOOTAFrame(frame)[@"type"] isEqual:@4])return NO;
    GrantEnd why=GrantNow();EndGrant(why);return why!=GrantStands;
}
BOOL TIOOTAFlashBlockCallSnapshot(id call,NSDictionary **teleprompter){
    if(teleprompter)*teleprompter=nil;
    if(TIOOTADownloadOnlyHost())return DownloadOnlyBlock(call,teleprompter);
    // The full host takes the path below in every build; any other build only when it is a flash build.
    BOOL full=TIOOTAFullHost();
    // A RayNeo AI version the guard does not know (any but 1.0.37/557) gets the
    // download-only refusal in every build, whatever its TIO_* flags: business 9 but the empty version query, and
    // every OTA file call but the stock teleprompter send, are refused.
    if(!full&&TIOOTARayNeoHost())return DownloadOnlyBlock(call,teleprompter);
    if(!full&&!TIOOTAFlashBuild())return NO;
    NSString *method=Get(call,@"method");NSDictionary *args=Get(call,@"arguments");
    if(![method isKindOfClass:NSString.class])return YES;
    ObserveDisconnect(method);
    if([@"rayneonet_sendMessage" isEqualToString:method]){
        NSUInteger business=0;if(![args isKindOfClass:NSDictionary.class]||!Business(args[@"businessId"],&business))return YES;
        if(business!=9)return NO;
        id data=args[@"payload"];if(![data isKindOfClass:NSData.class])data=Get(data,@"data");
        // A flash build that is not the full host: only the empty version query.
        if(!full)return !TIOOTAIsEmptyVersionQuery(data);
        NSUInteger grant=[Current() grant];   // before the checks: a start counts only for the authorization they looked at
        if(StartStopped(data)||StartOnOtherGround(data))return YES;
        return ![Current() allows:data device:args[@"deviceId"] uptime:Elapsed() grant:grant];
    }
    return FileCallBlock(method,args,teleprompter);
}
BOOL TIOOTAFlashBlockCall(id call){return TIOOTAFlashBlockCallSnapshot(call,NULL);}
void TIOOTAFlashObserveEvent(NSDictionary *event){
    if(!TIOOTAFlashBuild()||![event[@"eventType"] isEqual:@"messageReceived"])return;
    NSDictionary *m=event[@"message"];NSUInteger business=0;if(![m isKindOfClass:NSDictionary.class]||!Business(m[@"businessId"],&business)||business!=9)return;
    NSDictionary *f=TIOOTAFrame(m[@"payload"]);id j=f[@"json"];
    // Every type-1 reply replaces the last read: it counts only when it names a version that at least one package
    // accepts and a confirmed last update. Authorization then checks that version against the selected package.
    if(![f[@"type"] isEqual:@1])return;
    BOOL dict=[j isKindOfClass:NSDictionary.class];NSString *said=dict&&[j[@"OsVersion"] isKindOfClass:NSString.class]?[[NSString alloc] initWithString:j[@"OsVersion"]]:nil;
    BOOL counts=AnyPackageAccepts(said)&&[j[@"OtaValidationConfirmed"] isEqual:@YES]&&[m[@"deviceId"] isKindOfClass:NSString.class],other=NO;
    @synchronized(NSProcessInfo.processInfo){
        ObservedDevice=counts?[m[@"deviceId"] copy]:nil;ObservedVersion=counts?said:nil;ObservedHere=counts;ReportedVersion=said;ReportedWaits=dict&&![j[@"OtaValidationConfirmed"] isEqual:@YES];
        if(GrantOfConnection&&!(counts&&[ObservedDevice isEqual:GrantDevice]&&[said isEqual:GrantVersion]))GrantOther=other=YES;
    }
    if(other)EndGrant(GrantContradicted);   // an unused authorization rests on what the glasses said; nothing once the transfer runs
}
void TIOOTAFlashObserveLink(NSDictionary *event){
    if(![event isKindOfClass:NSDictionary.class]||![@[@"bleStateChanged",@"mfiStateChanged"] containsObject:event[@"eventType"]])return;
    // Anything but a plain "still connected" counts: then the question is asked once too often, never too seldom. isConnected is YES while either
    // link is up, so with MFi up a Bluetooth LE loss, or a new connection after a missed drop, shows only in the word. RayNeo AI sends
    // "authSuccess" alone for a link that stands; every other word, a new or misspelled one and none at all, counts as a change.
    // Known limit: while the glasses talk over MFi only, LE coming up looks the same and asks once more.
    // MFi's own words don't count: it opens and closes while the glasses talk over LE, also for a transfer, so there isConnected alone decides.
    id device=event[@"device"],up=[device isKindOfClass:NSDictionary.class]?device[@"isConnected"]:nil;
    BOOL low=[event[@"eventType"] isEqual:@"bleStateChanged"];
    if([device isKindOfClass:NSDictionary.class]&&[device[@"id"] isKindOfClass:NSString.class]){   // an MFi event names the Bluetooth LE state as well
        id word=low?event[@"newState"]:device[@"bleState"];
        if(low||[word isKindOfClass:NSString.class])@synchronized(NSProcessInfo.processInfo){LowDevice=[device[@"id"] copy];LowWord=[word isKindOfClass:NSString.class]?[word copy]:@"";}
        // Bluetooth LE came up, or the glasses are gone altogether: from here on a lost connection is a real one and counts (EndGrant).
        @synchronized(NSProcessInfo.processInfo){if([GrantDevice isEqual:device[@"id"]]&&([word isEqual:@"authSuccess"]||![up isEqual:@YES]))GrantEarly=NO;}
    }
    BOOL stands=!low||[event[@"newState"] isEqual:@"authSuccess"];
    if(stands&&[up isKindOfClass:NSNumber.class]&&[up boolValue])return;
    BOOL grant;@synchronized(NSProcessInfo.processInfo){LinkChanges++;ObservedHere=NO;grant=GrantOfConnection;}
    if(grant)EndGrant(GrantDropped);   // nothing once the transfer runs
}
NSUInteger TIOOTAFlashLinkChanges(void){@synchronized(NSProcessInfo.processInfo){return LinkChanges;}}
static NSString *(^InstallerCheck)(NSString *);
void TIOOTAFlashSetInstallerCheck(NSString *(^check)(NSString *)){@synchronized(NSProcessInfo.processInfo){InstallerCheck=[check copy];}}
static NSString *const OldSystem=@"Strix OS 1.0.6.11",*const NewSystem=@"Strix OS 1.0.7.22";
BOOL TIOOTAVersionFits(NSDictionary *package,NSString *version,BOOL here){
    if(!version.length||![package[@"acceptOsVersions"] containsObject:version])return NO;
    NSString *target=package[@"otaVersion"];
    if([target isEqual:OldSystem])return YES;
    if([target isEqual:NewSystem]&&[version isEqual:NewSystem])return here;
    return [package[@"kind"] isEqual:@"STOCK"];
}
BOOL TIOOTAInstallerCheckNeeded(NSDictionary *package,NSString *version){
    return [package[@"kind"] isEqual:@"STOCK"]&&![package[@"otaVersion"] isEqual:OldSystem]&&
        !([package[@"otaVersion"] isEqual:NewSystem]&&[version isEqual:NewSystem]&&[package[@"acceptOsVersions"] containsObject:version]);
}
BOOL TIOOTAAlreadyRuns(NSDictionary *package,NSString *version){
    return version.length&&[package[@"kind"] isEqual:@"STOCK"]&&[package[@"otaVersion"] isEqual:version]&&![package[@"acceptOsVersions"] containsObject:version];
}
BOOL TIOOTAFlashAuthorize(NSError **error){
    NSDictionary *info=NSBundle.mainBundle.infoDictionary;
    // The exact full host (bundle, version, build, profile marker) and its pinned main image, checked once here:
    // the gate cannot leave stage 0 without this call, so frames are not checked against the host again.
    if(!TIOOTAHostMatches(info)||!TIOHostFullImageMatches(TIOHostMainImage(),info)){Error(error,TIOText(@"ota.authorize.host"));return NO;}
    NSDictionary *feed=TIOExperimentalOTAFeedStatus();
    if(![feed[@"bootstrapEligible"] boolValue]||![feed[@"running"] boolValue]||![feed[@"healthPassed"] boolValue]){Error(error,TIOText(@"未确认本机下载来源与健康检查，未授权。"));return NO;}
#if TARGET_OS_IPHONE && TIO_DISPLAY_PHONE
    TAPPhoneBridge *apps=TAPPhoneBridge.askedForOTA;
    if(apps.busy||apps.needsReadback){Error(error,TIOText(@"应用文件仍在传输或结果未知，先查询完成；未开放升级。"));return NO;}
#endif
    if(!TIOOTAFlashProtected()){Error(error,TIOText(@"没有试刷构建与发送保护；未开放。"));return NO;}
#if TARGET_OS_IPHONE && TIO_DISPLAY_FLASH
    if(!TDPPhonePauseForOTA()){Error(error,TIOText(@"显示文件仍在传输或结果未知，请等待终态；未开放升级。若任务无法收尾，先退出显示页并重启 App 重新检查。"));return NO;}
#endif
    if(!TIOOTAAutoUpdateDisabled(NSUserDefaults.standardUserDefaults.dictionaryRepresentation)){Error(error,TIOText(@"请先在官方眼镜软件版本页关闭自动更新；未读到明确关闭状态，不授予试刷权限。"));return NO;}
    // The last accepted version read, however old: a disconnect call or any later type-1 reply clears or replaces it.
    // The version it reported must be one the selected package accepts; the gate then captures that same package.
    NSString *device,*version,*reported;BOOL here;NSUInteger changes;@synchronized(NSProcessInfo.processInfo){device=ObservedDevice;version=ObservedVersion;here=ObservedHere;reported=ReportedVersion;changes=LinkChanges;}
    BOOL early=WaitsForLow(device);
    NSUInteger index=TIOOTASelectedPackageIndex();NSDictionary *package=TIOOTAPackageAt(index);
    if(!package){Error(error,TIOText(@"ota.package.unknown"));return NO;}
    if(TIOOTAAlreadyRuns(package,reported)){Error(error,[NSString stringWithFormat:TIOText(@"ota.version.already"),reported]);return NO;}
    if(!device.length||!TIOOTAVersionFits(package,version,here)){Error(error,[NSString stringWithFormat:TIOText(@"ota.version.recheck"),package[@"acceptVersionsText"]]);return NO;}
    NSURL *dir=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:[@"Library/Application Support/ota/" stringByAppendingString:TIO_FW_OTA_FOLDER]] isDirectory:YES];
    // The stops, after the download: the selected package's members are read first, so a folder that holds other
    // bytes keeps its member message; then any foreign package, unrecognised request or unknown host refuses.
    if(!TIOCopyExperimentalOTAPayloads(dir,package,error))return NO;
    if(!TIOOTACheckStops(YES,error))return NO;
    // The release must have been made for this host (its list in releases.json, through the pins). Last, so every other refusal keeps
    // its own message. A release with no list is for no host.
    NSString *host=TIOOTAReleaseHostName(info);
    if(!host||![TIOOTAReleaseHosts() containsObject:host]){Error(error,TIOText(@"ota.authorize.release"));return NO;}
    // Asked in the same step that authorizes, because the answer is only of this connection and ends with the authorization.
    BOOL asked=TIOOTAInstallerCheckNeeded(package,version);
    if(asked){
        NSString *(^check)(NSString *);@synchronized(NSProcessInfo.processInfo){check=InstallerCheck;}
        NSString *no=check&&NSThread.isMainThread?check(device):TIOText(@"ota.installer.notRead");
        if(no){Error(error,no);return NO;}
    }
    BOOL bound=![package[@"otaVersion"] isEqual:OldSystem];   // every package of a newer version
    @synchronized(NSProcessInfo.processInfo){GrantOfConnection=bound;GrantAsked=asked;GrantEarly=early&&WaitsForLow(device);GrantChanges=changes;GrantDevice=device;GrantVersion=version;GrantOther=![ObservedDevice isEqual:device]||![ObservedVersion isEqual:version];}
    if(![Current() prepareDirectory:dir package:index device:device uptime:Elapsed() error:error])return NO;
    // The files were read in between: a change of the connection or another version reply meanwhile found nothing to take back.
    GrantEnd why=GrantNow();
    if(why!=GrantStands){
        EndGrant(why);NSDictionary *now=[Current() status];NSString *no=[now[@"revoked"] length]?now[@"revoked"]:TIOText(@"ota.installer.dropped");
        // A start that slipped in between goes on, so there the text must not say that nothing was installed.
        Error(error,[now[@"started"] boolValue]?TIOText(@"ota.package.locked"):no);return NO;
    }
    return YES;
}
BOOL TIOOTAFlashCancel(void){return [Current() cancel];}
NSDictionary *TIOOTAFlashStatus(void){[Current() expire:Elapsed()];NSMutableDictionary *s=[[Current() status] mutableCopy];s[@"flashBuild"]=@(TIOOTAFlashBuild());s[@"fullHost"]=@(TIOOTAFullHost());
    @synchronized(NSProcessInfo.processInfo){s[@"refusedFrames"]=@(RefusedFrames);if(LastRefused)s[@"lastRefusedFrame"]=LastRefused;s[@"stops"]=LastStops?:@[];}
    s[@"knownHost"]=@(TIOOTAKnownHost());s[@"automaticUpdateDisabled"]=@(TIOOTAAutoUpdateDisabled(NSUserDefaults.standardUserDefaults.dictionaryRepresentation));NSUInteger index=TIOOTASelectedPackageIndex();NSDictionary *package=TIOOTAPackageAt(index);s[@"selectedPackageIndex"]=@(index);s[@"selectedPackage"]=package[@"name"]?:@"";
    NSString *glasses;@synchronized(NSProcessInfo.processInfo){glasses=ObservedDevice;}s[@"waitsForBluetooth"]=@(![package[@"otaVersion"] isEqual:OldSystem]&&WaitsForLow(glasses));
    // A version read counts for the wizard only when the selected package accepts the version it reported.
    @synchronized(NSProcessInfo.processInfo){s[@"recentTargetVersionRead"]=@(ObservedDevice.length>0&&TIOOTAVersionFits(package,ObservedVersion,ObservedHere));s[@"alreadyRuns"]=TIOOTAAlreadyRuns(package,ReportedVersion)?ReportedVersion:@"";s[@"installerCheck"]=@(TIOOTAInstallerCheckNeeded(package,ObservedVersion));}
    // For the page's words only: the version last reported when the selected package doesn't list it, and whether another package does.
    NSString *reported;BOOL waits;@synchronized(NSProcessInfo.processInfo){reported=ReportedVersion;waits=ReportedWaits;}BOOL listed=reported&&[package[@"acceptOsVersions"] containsObject:reported];
    s[@"refusedVersion"]=reported&&!listed?reported:@"";s[@"refusedFitsAnother"]=@(AnyPackageAccepts(reported));
    s[@"unconfirmedVersion"]=listed&&waits?reported:@"";return s;}   // the version fits, but the reply said that the last update is not confirmed
