#import "camera-v1/CameraUI.h"
#import "Brightness.h"
#import "TodoRuntime.h"
#if TIO_IMAGE_RX_LAB
#import "ImageUploadUI.h"
#import "ClenchLab.h"
#endif
#if TIO_DISPLAY_PHONE
#import "DisplayPhoneUI.h"
#import "DisplayDiagnostics.h"
#endif
#import "ProtocolContext.h"
#import "LanguageFlag.h"
#import "GlassesVersion.h"
#import "TodoProtocol.h"
#import "A2UIProbe.h"
#import "DashboardCard.h"
#import "BoardWidgets.h"
#import "EditorTransport.h"
#import "AppBridge.h"
#import "FlashDumpUI.h"
#import "GlassesShotUI.h"
#import "InstallerCheck.h"
#import "GlassesLogProbe.h"
#import "GlassesLogContract.h"
#import "SyslogPullUI.h"
#import "SubtitleHUD.h"
#import "ExperimentalOTAGuard.h"
#import "ExperimentalOTAFlash.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "GlassesChannelHook.h"
#import "NotifLedgerHook.h"
#import "RemindersRuntime.h"
#import "TDPhoneBridge.h"
#import "DownloadOnlySafety.h"
#import "HostCompatibility.h"
#import "MethodHookStages.h"
#include <stdatomic.h>
#include <os/lock.h>
#if TIO_WIRE_LOG
#import "WireLog.h"
#import "WireLogUI.h"
#endif

static void (*PriorMethod)(id,SEL,id,id);
static void (*PriorSend)(id,SEL,id,id,id);
static id Get(id o,NSString *k){@try{return [o valueForKey:k];}@catch(NSException *e){return nil;}}
static NSData *Data(id v){if([v isKindOfClass:NSData.class])return v;if([NSStringFromClass([v class]) isEqual:@"FlutterStandardTypedData"]){id d=Get(v,@"data");if([d isKindOfClass:NSData.class])return d;}return nil;}
static BOOL Installed;static NSString *InstallFailure;
// RayNeo AI 1.0.37 keeps a glasses log task whose request failed, as "perhaps sent", until the glasses answer; 1.0.21 drops it.
// The glasses never saw a request that the crash record fetch held back, so nothing would end that task before the app restarts. Its
// Dart side gets one made-up "failed" answer for the pair instead, after ours. Through PriorSend, past our own readers: the open
// fetch would take it for its own answer.
static __weak id EventEngine;static NSString *EventChannel;   // where RayNeo's last event went; main thread only
static void EndHeldLogTask(NSString *device){
    dispatch_async(dispatch_get_main_queue(),^{
        NSMutableDictionary *event=[TIOGlassesLogFailedAck(device) mutableCopy],*m=[event[@"message"] mutableCopy];
        m[@"payload"]=((id(*)(id,SEL,id))objc_msgSend)(NSClassFromString(@"FlutterStandardTypedData"),NSSelectorFromString(@"typedDataWithBytes:"),m[@"payload"]);event[@"message"]=m;
        id codec=((id(*)(id,SEL))objc_msgSend)(NSClassFromString(@"FlutterStandardMethodCodec"),@selector(sharedInstance)),engine=EventEngine;
        NSData *message=((id(*)(id,SEL,id))objc_msgSend)(codec,NSSelectorFromString(@"encodeSuccessEnvelope:"),event);
        if(engine&&message)PriorSend(engine,NSSelectorFromString(@"sendOnChannel:message:binaryReply:"),EventChannel,message,nil);   // an empty message would end the stream
    });
}
#if TIO_IMAGE_RX_LAB || TIO_DISPLAY_PHONE
static BOOL RouteFileEvent(id event,BOOL(^consume)(NSDictionary *),void(^completion)(BOOL)){
 if(![event isKindOfClass:NSDictionary.class]||!consume||!completion||
    (![[event objectForKey:@"eventType"] isEqual:@"fileShareSuccess"]&&![[event objectForKey:@"eventType"] isEqual:@"fileShareFailed"]))return NO;
 NSDictionary *snapshot=[event copy];
 void(^work)(void)=^{completion(consume(snapshot));};
 if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);
 return YES;
}
#endif
// Stock-traffic evidence. Stock calls reach MethodHook with the FlutterResult
// block that Flutter.framework (or the Runner) built; the addon's senders call
// -handleMethodCall:result: on the captured plugin with their own blocks or nil.
// So the origin is read from where the result block's invoke function lives, not
// from the call stack (TIOChannelCallOrigin, DownloadOnlySafety.m).
NSString *const TIOGlassesChannelStockTrafficNotification=@"TIOGlassesChannelStockTrafficSeen";
static _Atomic(uint64_t) StockCalls,CuckooCalls,UnknownCalls;
static os_unfair_lock EvidenceLock=OS_UNFAIR_LOCK_INIT;static NSTimeInterval FirstStockUptime;static NSString *FirstStockMethod;
static void AppendLoadInfo(NSString *line){
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:@"TurboIOPrivateAddon-load.txt"];
    NSFileHandle *file=[NSFileHandle fileHandleForWritingAtPath:path];if(!file)return;
    @try{[file seekToEndOfFile];[file writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];[file closeFile];}@catch(__unused NSException *e){}
}
// One test for whose call it is (TIOChannelCallOrigin, DownloadOnlySafety.h), shared with the wire log's origin field, so the counts
// and the log say the same. Evidence only: nothing is refused by it. Every call of ours counts as cuckoo; a call that cannot be told
// apart (no reply block, or one from elsewhere) counts as unknown, never as ours.
static void RecordStockEvidence(id call,id result){
    NSString *method=Get(call,@"method"),*origin=TIOChannelCallOrigin(result);
    if(![origin isEqual:TIOCallOriginRayNeo]){
        BOOL ours=[origin isEqual:TIOCallOriginCuckoo];
        if(atomic_fetch_add_explicit(ours?&CuckooCalls:&UnknownCalls,1,memory_order_relaxed))return;
        // None is expected before someone taps Refresh status: the load file names the first of each kind.
        NSString *line=[NSString stringWithFormat:@"%@Calls=1; first %@ call %@ at uptime %.1f\n",origin,origin,[method isKindOfClass:NSString.class]?method:@"?",NSProcessInfo.processInfo.systemUptime];
        dispatch_async(dispatch_get_main_queue(),^{AppendLoadInfo(line);});return;
    }
    if(![method isKindOfClass:NSString.class]||![method hasPrefix:@"rayneonet_"])return;
    if(atomic_fetch_add_explicit(&StockCalls,1,memory_order_relaxed))return;
    NSTimeInterval uptime=NSProcessInfo.processInfo.systemUptime;NSString *first=[method copy];
    os_unfair_lock_lock(&EvidenceLock);if(!FirstStockMethod){FirstStockUptime=uptime;FirstStockMethod=first;}os_unfair_lock_unlock(&EvidenceLock);
    // On main, so the line lands after Load has written the load info.
    dispatch_async(dispatch_get_main_queue(),^{
        AppendLoadInfo([NSString stringWithFormat:@"stockTraffic=1; first stock call %@ at uptime %.1f\n",first,uptime]);
        [NSNotificationCenter.defaultCenter postNotificationName:TIOGlassesChannelStockTrafficNotification object:nil];
    });
}
BOOL TIOGlassesChannelStockTrafficSeen(void){os_unfair_lock_lock(&EvidenceLock);BOOL seen=FirstStockMethod!=nil;os_unfair_lock_unlock(&EvidenceLock);return seen;}
NSDictionary *TIOGlassesChannelTrafficStatus(void){
    os_unfair_lock_lock(&EvidenceLock);NSString *method=FirstStockMethod;NSTimeInterval uptime=FirstStockUptime;os_unfair_lock_unlock(&EvidenceLock);
    NSMutableDictionary *d=[@{@"stockSeen":@(method!=nil),@"stockCalls":@(atomic_load(&StockCalls)),@"cuckooCalls":@(atomic_load(&CuckooCalls)),@"unknownCalls":@(atomic_load(&UnknownCalls))} mutableCopy];
    if(method){d[@"firstStockMethod"]=method;d[@"firstStockUptime"]=@(uptime);}
    return d;
}
// Our readers of RayNeo's own messages on the main queue, each under its feature's name (FeatureList.h).
static void ObserveEvent(NSDictionary *e){
    if(TIOFeatureOn(TIOFeature_display))TIOBrightnessObserveEvent(e);
    if(TIOFeatureOn(TIOFeature_cards)){TIOA2UIObserveEvent(e);TDCObserveEvent(e);TCEObserveEvent(e);}
    if(TIOFeatureOn(TIOFeature_board))TIOBoardObserveEvent(e);
    if(TIOFeatureOn(TIOFeature_apps))TAPObserveEvent(e);
    if(TIOFeatureOn(TIOFeature_captions))TIOSubtitleObserveEvent(e);
    if(TIOFeatureOn(TIOFeature_notifCounts))TIONotifLedgerObserveEvent(e);
}
static void ObserveCall(id plugin,NSString *method,NSDictionary *args){
    if(TIOFeatureOn(TIOFeature_cards))TIOA2UIObserveCall(plugin,method,args);
    if(TIOFeatureOn(TIOFeature_crashRecord))TIOGlassesLogObserveCall(plugin,method,args);
    if(TIOFeatureOn(TIOFeature_sensorLog))TIOSyslogObserveCall(plugin,method,args);
    if(TIOFeatureOn(TIOFeature_captions))TIOSubtitleObserveCall(plugin,method,args);
    if(TIOFeatureOn(TIOFeature_glassesLanguage))TIOLanguageFlagObserveCall(plugin,method,args);
}
static void MethodHook(id self,SEL cmd,id call,id result){
    // Fixed order (package.test.mjs checks it): wire log claim, main-thread hop, stock evidence, then
    // TIOMethodHookGuardStage (wire log wrap, guard, forward of the checked teleprompter copy, blocked reply), then the prior method.
    NSString *wireChannel=nil;
#if TIO_WIRE_LOG
    wireChannel=TIOWireLogClaimBridgeCall(); // passive; first so the sendFile re-dispatch below still counts as the bridge's
#endif
    if(TIOMethodHookHopToMain(call,^{MethodHook(self,cmd,call,result);}))return;
    // Evidence first: a stock call proves the stock path reaches this hook even when the guard refuses it below.
    // It must see the original result block: its origin check reads where that block's code lives, and the
    // wire log's wrapper block lives in the addon.
    RecordStockEvidence(call,result);
    TIOMethodHookGuardStage(wireChannel,call,result,
#if TIO_DISPLAY_PHONE
        ^(BOOL blocked){if([Get(call,@"method") isEqual:@"rayneonet_sendFile"])TDPDiagRecord(@"gate",@{@"blocked":@(blocked),@"otaStage":TIOOTAFlashStatus()[@"stage"]?:@0});},
#else
        nil,
#endif
        ^(id forwarded,id reply){
        // Only the reader that remembers the glasses and the connection is always on (Glasses runtime needs both). Every other one
        // watches the calls under its feature's name, and only the crash record holds one back.
        if(TIOFeatureOn(TIOFeature_crashRecord)&&TIOGlassesLogBlockCall(forwarded)){if(reply)((void(^)(id))reply)(@{@"success":@NO,@"message":@"Cuckoo OS crash record fetch is open: this log request is held back"});if([TIOHostProfile() isEqual:TIO_HOST_PROFILE_1037_FULL])EndHeldLogTask(Get(forwarded,@"arguments")[@"deviceId"]);return;}
        {NSString *method=Get(forwarded,@"method");id args=Get(forwarded,@"arguments");if([args isKindOfClass:NSDictionary.class]){void(^work)(void)=^{TIOProtocolObserveCall(self,method,args);ObserveCall(self,method,args);};if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);}}
        // While Reminders owns the to-do list, the RayNeo app's to-do messages stay here (RemindersSync.h).
        if(TIOFeatureOn(TIOFeature_reminders)&&TIORemindersHoldCall(forwarded,reply))return;
        if(TIOFeatureOn(TIOFeature_todoList)&&!TIORemindersIsSending()&&[Get(forwarded,@"method") isEqual:@"rayneonet_sendMessage"]){id args=Get(forwarded,@"arguments");if([args isKindOfClass:NSDictionary.class]&&[args[@"businessId"] isEqual:@22]){void (^work)(void)=^{TIOTodoObserveSnapshotMessage(args);};if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);}}
        PriorMethod(self,cmd,forwarded,reply);
    });
}
static void Send(id self,SEL cmd,NSString *channel,NSData *message,id reply){
#if TIO_WIRE_LOG
    TIOWireLogNativeToDart(channel,message); // before any gate or consumer below, so it sees every message once
#endif
#if TIO_IMAGE_RX_LAB
    // Clench Lab: counts only, never consumes; idle cost is one atomic load. Arrival is read before any decode.
    NSTimeInterval clenchArrival=0;if(TIOClenchTapActive()&&TIOFeatureOn(TIOFeature_clench)){clenchArrival=NSProcessInfo.processInfo.systemUptime;@try{TIOClenchTapChannel(channel,[message isKindOfClass:NSData.class]?message.length:0);}@catch(__unused id e){}}
#endif
    if([channel isKindOfClass:NSString.class]&&[channel.lowercaseString containsString:@"rayneonet"]&&message.length<262144){
        // Always on: the version reads, the connection state and Glasses runtime (TDPPhoneConsumeEvent). Every other reader asks for
        // its feature's name. Messages and files in our own formats end here in any case; everything else goes on to the stock app.
        Class cls=NSClassFromString(@"FlutterStandardMethodCodec");
        @try{if([cls respondsToSelector:@selector(sharedInstance)]){id codec=((id(*)(id,SEL))objc_msgSend)(cls,@selector(sharedInstance));id event=((id(*)(id,SEL,id))objc_msgSend)(codec,NSSelectorFromString(@"decodeEnvelope:"),message);
            if([event isKindOfClass:NSDictionary.class]){TIOOTAFlashObserveLink(event);dispatch_async(dispatch_get_main_queue(),^{EventEngine=self;EventChannel=channel;if(TIOFeatureOn(TIOFeature_camera))TCCameraObserveConnection(event);TIOProtocolObserveLink(event);});NSMutableDictionary *copy=[event mutableCopy];id original=copy[@"message"];if([original isKindOfClass:NSDictionary.class]){NSMutableDictionary *m=[original mutableCopy];NSData *data=Data(m[@"payload"]);if(data)m[@"payload"]=data;copy[@"message"]=m;}
                // The screenshot's and the flash copy's own files first: no other reader of file events may take their bytes for its own.
                if(TIOFeatureOn(TIOFeature_screenshot)&&TIOGlassesShotConsumeFile(copy)){if(reply)((void(^)(NSData *))reply)(nil);return;}
                if(TIOFeatureOn(TIOFeature_flashCopy)?TIOFlashDumpConsumeFile(copy):TIOInstallerCheckConsumeFile(copy)){if(reply)((void(^)(NSData *))reply)(nil);return;}
                // Sensor log: read-only copy to the main queue, only while its one request is open; the event continues unchanged.
                if(TIOFeatureOn(TIOFeature_sensorLog)&&TIOSyslogCapturing()){NSDictionary *seen=[copy copy];dispatch_async(dispatch_get_main_queue(),^{TIOSyslogObserveEvent(seen);});}
#if TIO_DISPLAY_PHONE
                if(TIOFeatureOn(TIOFeature_display))TDPDiagEnvelope(copy);
#endif
#if TIO_IMAGE_RX_LAB
                if(TIOFeatureOn(TIOFeature_clench))TIOClenchTapEvent(copy,clenchArrival); // copies what it keeps; the event continues unchanged
#endif
                if(TIOFeatureOn(TIOFeature_crashRecord)&&TIOGlassesLogConsumeEvent(copy)){if(reply)((void(^)(NSData *))reply)(nil);return;}}
#if TIO_IMAGE_RX_LAB || TIO_DISPLAY_PHONE
            // File results are siblings of messageReceived, not business messages.
            // Only our exact sender task is consumed; foreign events keep Flutter's path.
            if(RouteFileEvent(event, ^BOOL(NSDictionary *e){
                if(TIOFeatureOn(TIOFeature_apps))TAPObserveEvent(e); // Observe on main before the shared file router returns. Do not consume foreign tasks.
#if TIO_DISPLAY_PHONE
                if(TDPPhoneConsumeEvent(e))return YES;
#endif
#if TIO_IMAGE_RX_LAB
                return TIOFeatureOn(TIOFeature_imageUpload)&&TIOImageUploadLabConsumeFileEvent(e);
#else
                return NO;
#endif
            }, ^(BOOL owned){
                if(owned){if(reply)((void(^)(NSData *))reply)(nil);}else PriorSend(self,cmd,channel,message,reply);
            }))return;
#endif
            if([event isKindOfClass:NSDictionary.class]&&[event[@"eventType"] isEqual:@"messageReceived"]&&[event[@"message"] isKindOfClass:NSDictionary.class]){
                NSMutableDictionary *e=[event mutableCopy],*m=[event[@"message"] mutableCopy];NSData *data=Data(m[@"payload"]);if(data)m[@"payload"]=data;e[@"message"]=m;TIOOTAFlashObserveEvent(e);dispatch_async(dispatch_get_main_queue(),^{TDGlassesHeard(e);});NSDictionary *physical=TIOFeatureOn(TIOFeature_todoList)?TIOTodoPhysicalStatus(e):nil;
#if TIO_DISPLAY_PHONE
                if(TCCameraRouteReply(e,^(BOOL owned){if(owned){if(reply)((void(^)(NSData *))reply)(nil);}else PriorSend(self,cmd,channel,message,reply);}))return;
                if(TDPPhoneRouteReply(e,^(BOOL owned){if(owned){if(reply)((void(^)(NSData *))reply)(nil);}else PriorSend(self,cmd,channel,message,reply);}))return;
#endif
                if([m[@"businessId"] isEqual:@20]){
                    // Observe on main, then preserve Flutter delivery for business 20.
                    void(^work)(void)=^{TIOProtocolObserveEvent(e);ObserveEvent(e);PriorSend(self,cmd,channel,message,reply);};
                    if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);return;
                }
                // Ticks and list answers about the reminders: the RayNeo app never sent those rows and must not merge them.
                if(TIOFeatureOn(TIOFeature_reminders)&&TIORemindersConsume(e)){if(reply)((void(^)(NSData *))reply)(nil);return;}
                dispatch_async(dispatch_get_main_queue(),^{TIOProtocolObserveEvent(e);ObserveEvent(e);});
                dispatch_async(dispatch_get_main_queue(),^{TIOGlassesVersionObserveEvent(e);});   // reads a copy; the event goes on unchanged
                if(physical)dispatch_async(dispatch_get_main_queue(),^{TIOTodoObservePhysical(physical);});
            }
        }}@catch(NSException *e){}
    }PriorSend(self,cmd,channel,message,reply);
}
// Fails closed: when either target is missing or has another signature nothing is
// swapped, Installed stays NO and the reason is kept for the load info and the UI.
BOOL TIOInstallGlassesChannelHook(void){if(Installed)return YES;Class bridge=NSClassFromString(@"rayneo_venus_sdk_plugin.RayneoNetPluginBridge"),engine=NSClassFromString(@"FlutterEngine");NSString *failure=TIOChannelHookTargetFailure(bridge,engine);if(failure){InstallFailure=failure;return NO;}Method method=class_getInstanceMethod(bridge,NSSelectorFromString(@"handleMethodCall:result:"));Method send=class_getInstanceMethod(engine,NSSelectorFromString(@"sendOnChannel:message:binaryReply:"));PriorMethod=(void *)method_setImplementation(method,(IMP)MethodHook);PriorSend=(void *)method_setImplementation(send,(IMP)Send);Installed=YES;InstallFailure=nil;TIOOTARecordTransportHookReady();
    TIOProtocolHoldLinkSigns(^BOOL{id stage=TIOOTAFlashStatus()[@"stage"];return ![stage isKindOfClass:NSNumber.class]||[stage doubleValue]!=0;});   // from the authorization of an update on
    if(TIOFeatureOn(TIOFeature_notifCounts))(void)TIONotifLedgerCountingSince(); // Notification counts: counting starts now, not with the first message that arrives
#if TIO_WIRE_LOG
    // Each setter's result stays in WireLog.m: recording may start with one or none, and the REC pill and the page then say incomplete.
    (void)TIOInstallWireLogHook();TIOWireLogMaybeAutoStart();TIOWireLogUIInstall();
#endif
    return YES;}
BOOL TIOGlassesChannelHookInstalled(void){return Installed;}
NSString *TIOGlassesChannelHookFailure(void){return Installed?nil:(InstallFailure?:@"not attempted");}
