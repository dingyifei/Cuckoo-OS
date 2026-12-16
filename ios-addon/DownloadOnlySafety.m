#import "DownloadOnlySafety.h"
#import "HostCompatibility.h"
#include <dlfcn.h>
#include <stdatomic.h>
#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#endif

static BOOL Signature(Method m,NSUInteger n){
    if(!m||method_getNumberOfArguments(m)!=n)return NO;
    char *r=method_copyReturnType(m);BOOL ok=r&&r[0]=='v';free(r);
    for(NSUInteger i=2;i<n;i++){char *t=method_copyArgumentType(m,(unsigned)i);ok=ok&&t&&t[0]=='@';free(t);}
    return ok;
}
NSString *TIOChannelHookTargetFailure(Class bridge,Class engine){
    if(!bridge)return @"bridge class missing";
    if(!Signature(class_getInstanceMethod(bridge,NSSelectorFromString(@"handleMethodCall:result:")),4))return @"bridge handleMethodCall:result: missing or signature mismatch";
    if(!engine)return @"FlutterEngine class missing";
    if(!Signature(class_getInstanceMethod(engine,NSSelectorFromString(@"sendOnChannel:message:binaryReply:")),5))return @"FlutterEngine sendOnChannel:message:binaryReply: missing or signature mismatch";
    return nil;
}
BOOL TIODownloadOnlyGuardActiveFor(NSString *profile,BOOL hookInstalled,BOOL transportHookReady){
    return TIOHostProfileIsDownloadOnly(profile)&&hookInstalled&&transportHookReady;
}
static NSString *Unprivate(NSString *p){return [p hasPrefix:@"/private/"]?[p substringFromIndex:8]:p;}
BOOL TIOChannelResultImageIsStock(NSString *imagePath,NSString *addonImagePath,NSString *bundlePath){
    if(![imagePath isKindOfClass:NSString.class]||!imagePath.length||![bundlePath isKindOfClass:NSString.class]||!bundlePath.length)return NO;
    NSString *image=Unprivate(imagePath.stringByStandardizingPath),*bundle=Unprivate(bundlePath.stringByStandardizingPath);
    if([addonImagePath isKindOfClass:NSString.class]&&[image isEqual:Unprivate(addonImagePath.stringByStandardizingPath)])return NO;
    if([image.lastPathComponent hasPrefix:@"Turbo"])return NO;
    return [image hasPrefix:[bundle stringByAppendingString:@"/"]];
}
NSString *const TIOCallOriginRayNeo=@"rayneo";
NSString *const TIOCallOriginCuckoo=@"cuckoo";
NSString *const TIOCallOriginUnknown=@"unknown";
struct TIOBlockLayout{void *isa;int flags;int reserved;void *invoke;};
static uintptr_t BlockInvoke(id reply){
    static Class block;static dispatch_once_t once;dispatch_once(&once,^{block=NSClassFromString(@"NSBlock");});
    if(!reply||!block||![reply isKindOfClass:block])return 0;
    void *invoke=((__bridge struct TIOBlockLayout *)reply)->invoke;
#if __has_feature(ptrauth_calls)
    invoke=ptrauth_strip(invoke,ptrauth_key_function_pointer);
#endif
    return (uintptr_t)invoke;
}
static NSString *OriginOfInvoke(uintptr_t invoke,NSString *addonImage,NSString *bundle){
    Dl_info theirs={0};if(!invoke||!dladdr((const void *)invoke,&theirs)||!theirs.dli_fname)return TIOCallOriginUnknown;
    NSString *image=@(theirs.dli_fname);
    if(TIOChannelResultImageIsStock(image,addonImage,bundle))return TIOCallOriginRayNeo;
    NSString *plain=Unprivate(image.stringByStandardizingPath);
    if(addonImage.length&&[plain isEqual:Unprivate(addonImage.stringByStandardizingPath)])return TIOCallOriginCuckoo;
    BOOL bundled=bundle.length&&[plain hasPrefix:[Unprivate(bundle.stringByStandardizingPath) stringByAppendingString:@"/"]];
    return bundled&&[plain.lastPathComponent hasPrefix:@"Turbo"]?TIOCallOriginCuckoo:TIOCallOriginUnknown;
}
NSString *TIOChannelCallOriginIn(id reply,NSString *addonImagePath,NSString *bundlePath){return OriginOfInvoke(BlockInvoke(reply),addonImagePath,bundlePath);}
// The answers for the reply blocks seen lately are kept (one word per slot: the code address and the answer), so a repeated
// call costs one class test and one compare.
NSString *TIOChannelCallOrigin(id reply){
    static _Atomic(uint64_t) seen[8];
    uintptr_t invoke=BlockInvoke(reply);if(!invoke)return TIOCallOriginUnknown;
    NSString *const answers[]={TIOCallOriginUnknown,TIOCallOriginRayNeo,TIOCallOriginCuckoo};
    _Atomic(uint64_t) *slot=&seen[(invoke>>4)%8];uint64_t kept=atomic_load_explicit(slot,memory_order_relaxed);
    if(kept>>2==invoke&&(kept&3)<3)return answers[kept&3];
    static NSString *addonImage,*bundle;static dispatch_once_t once;
    dispatch_once(&once,^{Dl_info mine={0};if(dladdr((const void *)&BlockInvoke,&mine)&&mine.dli_fname)addonImage=@(mine.dli_fname);bundle=NSBundle.mainBundle.bundlePath;});
    NSString *origin=OriginOfInvoke(invoke,addonImage,bundle);
    uint64_t code=origin==TIOCallOriginRayNeo?1:origin==TIOCallOriginCuckoo?2:0;
    atomic_store_explicit(slot,(uint64_t)invoke<<2|code,memory_order_relaxed);
    return origin;
}
NSString *TIODownloadOnlyGuardLevelFor(NSString *profile,BOOL hookInstalled,BOOL transportHookReady,BOOL stockTrafficSeen){
    if(!TIODownloadOnlyGuardActiveFor(profile,hookInstalled,transportHookReady))return @"danger";
    return stockTrafficSeen?@"ok":@"warn";
}
TIOAutoUpdateReading TIOAutoUpdateReadingFor(NSDictionary *preferences){
    if(![preferences isKindOfClass:NSDictionary.class])return TIOAutoUpdateReadingMissing;
    NSUInteger found=0;
    for(id key in preferences){
        if(![key isKindOfClass:NSString.class]||![key hasSuffix:@"_ota_firmware_auto_update"])continue;found++;
        id v=preferences[key];
        BOOL off=[v isKindOfClass:NSString.class]?[v isEqual:@"false"]:
            ([v isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)v)==CFBooleanGetTypeID()&&![v boolValue]);
        if(!off)return TIOAutoUpdateReadingOn;
    }
    return found?TIOAutoUpdateReadingOff:TIOAutoUpdateReadingMissing;
}
NSString *TIOAutoUpdateReadingName(TIOAutoUpdateReading state){
    return state==TIOAutoUpdateReadingOff?@"off":state==TIOAutoUpdateReadingMissing?@"missing":@"on";
}
NSDictionary *TIOFirmwareExportSafetyModel(NSString *profile,BOOL hookInstalled,BOOL transportHookReady,BOOL stockTrafficSeen,NSDictionary *preferences){
    BOOL guard=TIODownloadOnlyGuardActiveFor(profile,hookInstalled,transportHookReady);
    NSString *guardLevel=TIODownloadOnlyGuardLevelFor(profile,hookInstalled,transportHookReady,stockTrafficSeen);
    NSString *guardKey=[guardLevel isEqual:@"ok"]?@"fwexport.guard.on":[guardLevel isEqual:@"warn"]?@"fwexport.guard.waiting":@"fwexport.guard.off";
    TIOAutoUpdateReading autoUpdate=TIOAutoUpdateReadingFor(preferences);
    NSString *autoLevel=autoUpdate==TIOAutoUpdateReadingOff?@"ok":autoUpdate==TIOAutoUpdateReadingMissing?@"warn":@"danger";
    NSString *level=[guardLevel isEqual:@"danger"]||autoUpdate==TIOAutoUpdateReadingOn?@"danger":
        [guardLevel isEqual:@"warn"]||autoUpdate==TIOAutoUpdateReadingMissing?@"warn":@"ok";
    NSMutableDictionary *m=[@{
        @"guardActive":@(guard),@"stockTrafficSeen":@(stockTrafficSeen),@"guardLevel":guardLevel,
        @"guardKey":guardKey,@"guardDetail":[guardKey stringByAppendingString:@".detail"],
        @"autoUpdate":TIOAutoUpdateReadingName(autoUpdate),@"autoLevel":autoLevel,
        @"autoKey":[@"fwexport.auto." stringByAppendingString:TIOAutoUpdateReadingName(autoUpdate)],
        @"autoDetail":[[@"fwexport.auto." stringByAppendingString:TIOAutoUpdateReadingName(autoUpdate)] stringByAppendingString:@".detail"],
        @"safe":@([guardLevel isEqual:@"ok"]&&autoUpdate==TIOAutoUpdateReadingOff),@"level":level,
    } mutableCopy];
    // The guard banner outranks the Auto Update one: without the guard nothing stops a transfer.
    // Auto Update ON is next (danger); a guard with no stock traffic seen yet outranks a missing reading.
    if(!guard)m[@"bannerKey"]=@"fwexport.banner.unguarded";
    else if(autoUpdate==TIOAutoUpdateReadingOn)m[@"bannerKey"]=@"fwexport.banner.autoOn";
    else if(!stockTrafficSeen)m[@"bannerKey"]=@"fwexport.banner.noTraffic";
    else if(autoUpdate==TIOAutoUpdateReadingMissing)m[@"bannerKey"]=@"fwexport.banner.autoMissing";
    return m;
}
NSDictionary *TIOFirmwareExportSafetyModelFull(BOOL gateReady,BOOL stockTrafficSeen,BOOL authorized,NSDictionary *preferences){
    // Green needs runtime evidence, as on the download-only host: a stock rayneonet call has passed
    // the hook in this launch. Until then a locked gate is amber (fwexport.guard.waiting).
    NSString *guardLevel=!gateReady?@"danger":authorized||!stockTrafficSeen?@"warn":@"ok";
    NSString *guardKey=!gateReady?@"fwexport.guard.off":authorized?@"fwexport.guard.authorized":!stockTrafficSeen?@"fwexport.guard.waiting":@"fwexport.guard.locked";
    TIOAutoUpdateReading autoUpdate=TIOAutoUpdateReadingFor(preferences);
    NSString *autoLevel=autoUpdate==TIOAutoUpdateReadingOff?@"ok":autoUpdate==TIOAutoUpdateReadingMissing?@"warn":@"danger";
    NSString *level=[guardLevel isEqual:@"danger"]||autoUpdate==TIOAutoUpdateReadingOn?@"danger":
        [guardLevel isEqual:@"warn"]||autoUpdate==TIOAutoUpdateReadingMissing?@"warn":@"ok";
    NSMutableDictionary *m=[@{
        @"guardActive":@(gateReady),@"stockTrafficSeen":@(stockTrafficSeen),@"authorized":@(gateReady&&authorized),@"guardLevel":guardLevel,
        @"guardKey":guardKey,@"guardDetail":[guardKey stringByAppendingString:@".detail"],
        @"autoUpdate":TIOAutoUpdateReadingName(autoUpdate),@"autoLevel":autoLevel,
        @"autoKey":[@"fwexport.auto." stringByAppendingString:TIOAutoUpdateReadingName(autoUpdate)],
        @"autoDetail":[[@"fwexport.auto." stringByAppendingString:TIOAutoUpdateReadingName(autoUpdate)] stringByAppendingString:@".detail"],
        @"safe":@([guardLevel isEqual:@"ok"]&&autoUpdate==TIOAutoUpdateReadingOff),@"level":level,
    } mutableCopy];
    if(!gateReady)m[@"bannerKey"]=@"fwexport.banner.unguarded";
    else if(autoUpdate==TIOAutoUpdateReadingOn)m[@"bannerKey"]=@"fwexport.banner.autoOn";
    else if(authorized)m[@"bannerKey"]=@"fwexport.banner.authorized";
    else if(!stockTrafficSeen)m[@"bannerKey"]=@"fwexport.banner.noTraffic";
    else if(autoUpdate==TIOAutoUpdateReadingMissing)m[@"bannerKey"]=@"fwexport.banner.autoMissing";
    return m;
}
