#import "ProtocolContext.h"
#import "GlassesKnown.h"
#import "CaptionWire.h"
#import <objc/message.h>
#import <CommonCrypto/CommonDigest.h>
#include <math.h>
NSString *const TIOProtocolDeviceDidChangeNotification=@"TIOProtocolDeviceDidChange";
static __weak id CurrentPlugin;
static NSString *CurrentDevice;
static BOOL Text(id v){return [v isKindOfClass:NSString.class]&&[v length]>0&&[v length]<=200;}
static void Changed(void){dispatch_async(dispatch_get_main_queue(),^{[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolDeviceDidChangeNotification object:nil];});}
static BOOL Open,RanAtClosing;static BOOL(^Running)(void);   // Open: the pair in CurrentDevice is known
// The one function that closes the gate on glasses that are still connected, and so the one that asks what runs there.
static void SetOpen(BOOL open){
    if(Open&&!open&&CurrentPlugin&&Running&&Running())RanAtClosing=YES;
    Open=open;
}
static BOOL Known(NSString *device){
    if(!TIOHostAsksFirst())return NO;   // not asked there: TIOGlassesOpen()
    static dispatch_once_t once;dispatch_once(&once,^{TIOGlassesKnown.shared.changed=^(NSString *pair,BOOL known){if([pair isEqual:CurrentDevice]){SetOpen(known);Changed();}};});
    return [TIOGlassesKnown.shared known:device];
}
BOOL TIOGlassesOpen(void){return Open||!TIOHostAsksFirst();}
void TIOGlassesSetBusyCheck(BOOL(^running)(void)){Running=[running copy];}
BOOL TIOGlassesBusyAtClosing(void){return RanAtClosing;}
// RayNeo has left the pair. No device is there for anyone then, as before there was a gate.
static void Forget(void){CurrentPlugin=nil;CurrentDevice=nil;Open=NO;}
// The pair a disconnect or unbond names: RayNeo puts it there as device {id, ...}, not as deviceId. nil: none that can be read.
static NSString *NamedPair(NSDictionary *args){
    id pair=args[@"deviceId"],device=args[@"device"];if(!Text(pair))pair=[device isKindOfClass:NSDictionary.class]?device[@"id"]:nil;
    return Text(pair)?pair:nil;
}
void TIOProtocolObserveCall(id plugin,NSString *method,NSDictionary *args){
    if(![args isKindOfClass:NSDictionary.class])return;
    if([method hasPrefix:@"rayneonet_"]&&([method.lowercaseString containsString:@"disconnect"]||[method.lowercaseString containsString:@"unbond"]||[method.lowercaseString containsString:@"unbind"]||[method.lowercaseString containsString:@"unpair"])){
        // With two pairs RayNeo disconnects the other one too; the pair in use stays. Without a name it is everyone, as before.
        NSString *pair=NamedPair(args);[TIOGlassesKnown.shared linkLost:pair];if(!pair||[pair isEqual:CurrentDevice])Forget();return;
    }
    if(![@[@"rayneonet_sendMessage",@"rayneonet_sendFile"] containsObject:method]||!plugin||!Text(args[@"deviceId"]))return;
    if([args[@"deviceId"] isEqual:CurrentDevice]){CurrentPlugin=plugin;return;}
    BOOL known=Known(args[@"deviceId"]);if(!known)SetOpen(NO);   // closes while the pair before is still there to be asked about
    CurrentPlugin=plugin;CurrentDevice=[args[@"deviceId"] copy];SetOpen(known);Changed();
}
void TIOProtocolObserveEvent(NSDictionary *e){
    // Unknown events cannot establish a target or resurrect a dead plugin.
    if(![e isKindOfClass:NSDictionary.class])return;
    if([e[@"eventType"] isEqual:@"messageReceived"]){id m=e[@"message"];if([m isKindOfClass:NSDictionary.class]&&CurrentDevice&&Text(m[@"deviceId"])&&![m[@"deviceId"] isEqual:CurrentDevice])Forget();}
}
NSString *const TIOProtocolLinkDidChangeNotification=@"TIOProtocolLinkDidChange",*const TIOProtocolGlassesLostNotification=@"TIOProtocolGlassesLost";
static NSMutableDictionary<NSString *,NSNumber *> *Links;   // device id -> connected, as the last link event or sign of each said
TIOProtocolLink TIOProtocolLinkState(void){
    if(!Links.count)return TIOProtocolLinkUnknown;
    for(NSNumber *up in Links.allValues)if(up.boolValue)return TIOProtocolLinkUp;
    return TIOProtocolLinkDown;
}
static NSMutableDictionary<NSString *,NSNumber *> *LinkAt;   // device id -> uptime of its last loss or return
static const NSTimeInterval LinkSettles=2;static BOOL(^SignsHeld)(void);
void TIOProtocolHoldLinkSigns(BOOL(^held)(void)){SignsHeld=[held copy];}
static NSString *LinkDevice(NSDictionary *e){id d=e[@"device"];return [d isKindOfClass:NSDictionary.class]&&Text(d[@"id"])?d[@"id"]:nil;}
// up: nil when the event doesn't say. That changes no state, but counts as a loss for those who watch this one device.
static void SetLink(NSString *device,NSNumber *up){
    TIOProtocolLink before=TIOProtocolLinkState();if(!Links){Links=[NSMutableDictionary new];LinkAt=[NSMutableDictionary new];}
    NSNumber *was=Links[device];if(up&&(!up.boolValue||(was&&!was.boolValue)))LinkAt[device]=@(NSProcessInfo.processInfo.systemUptime);
    if(up)Links[[device copy]]=@(up.boolValue);
    if(!up.boolValue)[TIOGlassesKnown.shared linkLost:device];
    if(TIOProtocolLinkState()!=before)[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];
    if(!up.boolValue)[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolGlassesLostNotification object:device];
}
// Signs of a loss or a return without a link event (ProtocolContext.h). Every message and every file of a burst of thousands comes here, so
// what changes nothing ends at the recorded state.
static void ObserveSign(NSString *type,NSDictionary *e){
    BOOL failed=[type isEqual:@"fileShareFailed"],message=!failed&&[type isEqual:@"messageReceived"];NSString *device=nil;
    if(message){id m=e[@"message"];if([m isKindOfClass:NSDictionary.class]&&Text(m[@"deviceId"]))device=m[@"deviceId"];}
    else if(failed||[type isEqual:@"fileShareSuccess"])device=LinkDevice(e);
    NSNumber *was=device?Links[device]:nil;if(!was||was.boolValue!=failed)return;
    id connected=message?nil:e[@"device"][@"isConnected"];BOOL away=[connected isKindOfClass:NSNumber.class]&&![connected boolValue];
    if(failed!=away||NSProcessInfo.processInfo.systemUptime-LinkAt[device].doubleValue<LinkSettles||(SignsHeld&&SignsHeld()))return;
    SetLink(device,@(!failed));
}
void TIOProtocolObserveLink(NSDictionary *e){
    if(![e isKindOfClass:NSDictionary.class])return;
    id type=e[@"eventType"];if(![type isEqual:@"bleStateChanged"]&&![type isEqual:@"mfiStateChanged"]){ObserveSign(type,e);return;}
    NSString *device=LinkDevice(e);if(!device)return;
    id connected=e[@"device"][@"isConnected"];SetLink(device,[connected isKindOfClass:NSNumber.class]?connected:nil);
}
// A sender whose feature is off on this host, or whose glasses aren't known, gets no connection. Every sender asks here, at each
// send, and refuses when there is none.
id TIOProtocolPlugin(TIOFeature feature){return TIOFeatureOn(feature)&&TIOGlassesOpen()?CurrentPlugin:nil;}
id TIOProtocolStatusPlugin(void){return CurrentPlugin;}
NSString *TIOProtocolConnectedDevice(void){return CurrentPlugin?CurrentDevice:nil;}
NSString *TIOProtocolDevice(void){return TIOGlassesOpen()?TIOProtocolConnectedDevice():nil;}
NSString *TIOProtocolWhyAbsent(NSString *pair){
    if(!TIOProtocolConnectedDevice())return @"no-glasses";if(pair&&![pair isEqual:CurrentDevice])return @"other-glasses";
    return TIOGlassesOpen()?nil:@"gate";
}
NSDictionary *TIOProtocolRoute(NSInteger business){return TIOProtocolDevice()?@{@"deviceId":CurrentDevice,@"businessId":@(business)}:nil;}
BOOL TIOProtocolDeliver(id plugin,NSInteger business,NSData *payload){
    if(!NSThread.isMainThread||![payload isKindOfClass:NSData.class])return NO;
    Class td=NSClassFromString(@"FlutterStandardTypedData"),mc=NSClassFromString(@"FlutterMethodCall");SEL wrap=NSSelectorFromString(@"typedDataWithBytes:"),make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
    if(!plugin||![plugin respondsToSelector:handle]||![td respondsToSelector:wrap]||![mc respondsToSelector:make])return NO;
    NSString *device=TIOProtocolConnectedDevice();if(!device)return NO;   // the connection given is the permission, also for glasses that aren't known
    NSMutableDictionary *args=[@{@"deviceId":device,@"businessId":@(business)} mutableCopy];
    @try{
        args[@"payload"]=((id(*)(id,SEL,id))objc_msgSend)(td,wrap,payload);
        id call=((id(*)(id,SEL,id,id))objc_msgSend)(mc,make,@"rayneonet_sendMessage",args);
        ((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[^(id result){/* submission is not an ACK */} copy]);return YES;
    }@catch(NSException *e){return NO;}
}
BOOL TIOProtocolSendBusiness(TIOFeature feature,NSInteger business,NSData *payload){return TIOProtocolDeliver(TIOProtocolPlugin(feature),business,payload);}
static BOOL Number(id v){return [v isKindOfClass:NSNumber.class]&&isfinite([v doubleValue])&&fabs([v doubleValue])<=100000;}
NSDictionary *TIOProtocolSanitize(NSString *kind,NSDictionary *v){
    if(![v isKindOfClass:NSDictionary.class])return nil;
    if([kind isEqual:@"subtitle"]){NSDictionary *c=v[@"config"];if(![c isKindOfClass:NSDictionary.class]||![c[@"is_display"] isEqual:@YES])return nil;
        NSMutableDictionary *out=[NSMutableDictionary new];for(NSString *k in @[@"font_size",@"content_width",@"max_lines",@"is_display"]){if(c[k]){if(!Number(c[k]))return nil;out[k]=c[k];}}
        for(NSString *k in @[@"position",@"straight_view"]){id x=c[k];if(x){if(![x isKindOfClass:NSString.class]||![@[@"center",@"top",@"bottom",@"original",@"translation",@"both"] containsObject:x])return nil;out[k]=x;}}
        // Do not silently downgrade a future config containing unknown fields.
        if(out.count!=c.count)return nil;return @{@"config":out};
    }
    if([@[@"tele-auto",@"tele-manual"] containsObject:kind]){
        NSMutableDictionary *out=[NSMutableDictionary new];
        // AppCueingSettings.toJson emits these six layout fields in addition
        // to scroll/speed. Rejecting them discarded real completed samples.
        NSSet *numbers=[NSSet setWithArray:@[@"action",@"scroll",@"speed",@"pageOffset",@"highLightOffset",@"code",@"countdown",@"gear",@"depth",@"size",@"width",@"leading",@"fontSize",@"font_size",@"font",@"lineSpacing",@"line_space",@"fontWeight",@"contentWidth",@"content_width",@"position",@"align",@"displayMode",@"margin",@"textSize"]];
        for(NSString *part in @[@"prepare",@"start"]){id body=v[part];if(![body isKindOfClass:NSDictionary.class])return nil;NSMutableDictionary *b=[NSMutableDictionary new];for(NSString *k in body){if([@[@"did",@"total",@"checksum"] containsObject:k])continue;if(![numbers containsObject:k]||!Number(body[k]))return nil;b[k]=body[k];}
            if(![b[@"action"] isEqual:@1])return nil;b[@"did"]=@"template";b[@"total"]=@1;if(body[@"checksum"])b[@"checksum"]=@"00000000";out[part]=b;
        }
        NSInteger mode=[kind isEqual:@"tele-manual"]?3:2;if(![out[@"start"][@"scroll"] isEqual:@(mode)])return nil;
        // File route must be the observed basic contract; never persist a path.
        id keys=v[@"fileKeys"];if(![keys isKindOfClass:NSArray.class]||![[NSSet setWithArray:keys] isEqual:[NSSet setWithArray:@[@"deviceId",@"taskId",@"filePath"]]])return nil;out[@"fileKeys"]=@[@"deviceId",@"taskId",@"filePath"];return out;
    }return nil;
}
static NSString *Path(NSString *kind,NSString *device){
    if(!Text(device)||![@[@"subtitle",@"tele-auto",@"tele-manual"] containsObject:kind])return nil;
    NSDictionary *i=NSBundle.mainBundle.infoDictionary;NSString *identity=[NSString stringWithFormat:@"%@|%@|%@|%@",i[@"CFBundleIdentifier"]?:@"test",i[@"CFBundleShortVersionString"]?:@"test",i[@"CFBundleVersion"]?:@"test",device];NSData *d=[identity dataUsingEncoding:NSUTF8StringEncoding];unsigned char hash[CC_SHA256_DIGEST_LENGTH];CC_SHA256(d.bytes,(CC_LONG)d.length,hash);NSMutableString *s=[NSMutableString new];for(int n=0;n<CC_SHA256_DIGEST_LENGTH;n++)[s appendFormat:@"%02x",hash[n]];
    return [[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/ProtocolTemplates-v1"] stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@.json",s,kind]];
}
NSDictionary *TIOProtocolTemplate(NSString *kind,NSString *device){NSString *p=Path(kind,device);if(!p)return nil;NSDictionary *a=[NSFileManager.defaultManager attributesOfItemAtPath:p error:nil];if(![a[NSFileType] isEqual:NSFileTypeRegular]||[a[NSFileSize] unsignedIntegerValue]>8192)return nil;NSData *d=[NSData dataWithContentsOfFile:p];id j=d?[NSJSONSerialization JSONObjectWithData:d options:0 error:nil]:nil;if(![j isKindOfClass:NSDictionary.class]||![j[@"schema"] isEqual:@1])return nil;return TIOProtocolSanitize(kind,j[@"template"]);}
BOOL TIOProtocolSaveTemplate(NSString *kind,NSString *device,NSDictionary *value){NSDictionary *v=TIOProtocolSanitize(kind,value);NSString *p=Path(kind,device);if(!v||!p)return NO;[NSFileManager.defaultManager createDirectoryAtPath:p.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];NSData *d=[NSJSONSerialization dataWithJSONObject:@{@"schema":@1,@"template":v} options:0 error:nil];BOOL ok=[d writeToFile:p options:NSDataWritingAtomic error:nil];if(ok)[NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:p error:nil];return ok;}
NSDictionary *TIOProtocolDefaultSubtitle(void){
    NSDictionary *i=NSBundle.mainBundle.infoDictionary;if(![i[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"]||!TIOFeatureOn(TIOFeature_captions))return nil;
    NSDictionary *setup=TIOCaptionDefaultSetup(i[@"CFBundleShortVersionString"]);return setup?@{@"config":setup}:nil;
}
