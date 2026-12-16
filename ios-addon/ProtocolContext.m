#import "ProtocolContext.h"
#import "HostCompatibility.h"
#import <objc/message.h>
#import <CommonCrypto/CommonDigest.h>
#include <math.h>
NSString *const TIOProtocolDeviceDidChangeNotification=@"TIOProtocolDeviceDidChange";
static __weak id CurrentPlugin;
static NSString *CurrentDevice;
static BOOL Text(id v){return [v isKindOfClass:NSString.class]&&[v length]>0&&[v length]<=200;}
void TIOProtocolObserveCall(id plugin,NSString *method,NSDictionary *args){
    if(![args isKindOfClass:NSDictionary.class])return;
    if([method hasPrefix:@"rayneonet_"]&&([method.lowercaseString containsString:@"disconnect"]||[method.lowercaseString containsString:@"unbind"]||[method.lowercaseString containsString:@"unpair"])){if(!args[@"deviceId"]||[args[@"deviceId"] isEqual:CurrentDevice]){CurrentPlugin=nil;CurrentDevice=nil;}return;}
    if(![@[@"rayneonet_sendMessage",@"rayneonet_sendFile"] containsObject:method]||!plugin||!Text(args[@"deviceId"]))return;
    NSString *previous=CurrentDevice;
    CurrentPlugin=plugin;CurrentDevice=[args[@"deviceId"] copy];
    if(CurrentDevice&&![CurrentDevice isEqual:previous])dispatch_async(dispatch_get_main_queue(),^{
        [NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolDeviceDidChangeNotification object:nil];
    });
}
void TIOProtocolObserveEvent(NSDictionary *e){
    // Unknown events cannot establish a target or resurrect a dead plugin.
    if(![e isKindOfClass:NSDictionary.class])return;
    if([e[@"eventType"] isEqual:@"messageReceived"]){id m=e[@"message"];if([m isKindOfClass:NSDictionary.class]&&CurrentDevice&&Text(m[@"deviceId"])&&![m[@"deviceId"] isEqual:CurrentDevice]){CurrentDevice=nil;CurrentPlugin=nil;}}
}
NSString *const TIOProtocolLinkDidChangeNotification=@"TIOProtocolLinkDidChange",*const TIOProtocolGlassesLostNotification=@"TIOProtocolGlassesLost";
static NSMutableDictionary<NSString *,NSNumber *> *Links;   // device id -> isConnected, from the last link event of each
TIOProtocolLink TIOProtocolLinkState(void){
    if(!Links.count)return TIOProtocolLinkUnknown;
    for(NSNumber *up in Links.allValues)if(up.boolValue)return TIOProtocolLinkUp;
    return TIOProtocolLinkDown;
}
void TIOProtocolObserveLink(NSDictionary *e){
    if(![e isKindOfClass:NSDictionary.class]||![@[@"bleStateChanged",@"mfiStateChanged"] containsObject:e[@"eventType"]])return;
    NSDictionary *d=e[@"device"];if(![d isKindOfClass:NSDictionary.class]||!Text(d[@"id"]))return;
    BOOL said=[d[@"isConnected"] isKindOfClass:NSNumber.class],up=said&&[d[@"isConnected"] boolValue];
    TIOProtocolLink before=TIOProtocolLinkState();if(!Links)Links=[NSMutableDictionary new];
    if(said)Links[[d[@"id"] copy]]=@(up);
    if(TIOProtocolLinkState()!=before)[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];
    if(!up)[NSNotificationCenter.defaultCenter postNotificationName:TIOProtocolGlassesLostNotification object:d[@"id"]];
}
// C40: with features off no sender of ours gets the connection. Every sender asks here and refuses when there is none.
id TIOProtocolPlugin(void){return TIOHostFeaturesOn()?CurrentPlugin:nil;}
id TIOProtocolStatusPlugin(void){return CurrentPlugin;}
NSString *TIOProtocolDevice(void){return CurrentPlugin?CurrentDevice:nil;}
NSDictionary *TIOProtocolRoute(NSInteger business){return TIOProtocolDevice()?@{@"deviceId":CurrentDevice,@"businessId":@(business)}:nil;}
BOOL TIOProtocolDeliver(id plugin,NSInteger business,NSData *payload){
    if(!NSThread.isMainThread||![payload isKindOfClass:NSData.class])return NO;
    Class td=NSClassFromString(@"FlutterStandardTypedData"),mc=NSClassFromString(@"FlutterMethodCall");SEL wrap=NSSelectorFromString(@"typedDataWithBytes:"),make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
    if(!plugin||![plugin respondsToSelector:handle]||![td respondsToSelector:wrap]||![mc respondsToSelector:make])return NO;
    NSMutableDictionary *args=[TIOProtocolRoute(business)mutableCopy];if(![args[@"deviceId"]isEqual:TIOProtocolDevice()])return NO;
    @try{
        args[@"payload"]=((id(*)(id,SEL,id))objc_msgSend)(td,wrap,payload);
        id call=((id(*)(id,SEL,id,id))objc_msgSend)(mc,make,@"rayneonet_sendMessage",args);
        ((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[^(id result){/* submission is not an ACK */} copy]);return YES;
    }@catch(NSException *e){return NO;}
}
BOOL TIOProtocolSendBusiness(NSInteger business,NSData *payload){return TIOProtocolDeliver(TIOProtocolPlugin(),business,payload);}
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
    NSDictionary *i=NSBundle.mainBundle.infoDictionary;if(![i[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"]||!TIOHostFeatureExpectedUUID(i))return nil;
    // Verified on StrixOS 1.0.3.15. Not an assertion of compatibility with a
    // different firmware: the fresh preview ACK is mandatory every session.
    return @{@"config":@{@"font_size":@2,@"content_width":@100,@"max_lines":@5,@"position":@"center",@"is_display":@YES,@"straight_view":@"original"}};
}
