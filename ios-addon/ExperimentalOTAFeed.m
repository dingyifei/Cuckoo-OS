#import "ExperimentalOTAFeed.h"
#import "FirmwarePins.h"
#import "TIOLanguage.h"
#import "OTAHost.h"
#import "HostCompatibility.h"
#import <mach-o/dyld.h>
#import "ExperimentalOTAFlash.h"
#import "ExperimentalOTA.h"
#import "ExperimentalOTAGuard.h"
#import <TargetConditionals.h>
#import <CommonCrypto/CommonDigest.h>
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif
#include <arpa/inet.h>
#include <sys/socket.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <math.h>

#ifndef TIO_OTA_FEED_ARMING_ENABLED
#define TIO_OTA_FEED_ARMING_ENABLED 0
#endif
static NSError *FeedError(NSString *message){return [NSError errorWithDomain:@"TurboIO.OTAFeed" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];}
// The update text for a TMG package: the members whose pins differ from the bundled stock package's (the AP, and in a
// release that also patches the Bluetooth core, the BTH), and how many others are unchanged.
static NSString *ModifiedDescription(NSDictionary *package){
    NSArray<NSString *> *names=TIOOTAChangedPayloads(package);NSMutableArray *changed=[NSMutableArray array];
    for(NSString *name in names)[changed addObject:[name isEqual:@"nuttx_ap.bin"]?@"AP":[name isEqual:@"nuttx_bth.bin"]?@"BTH":name];
    NSUInteger same=[package[@"memberPins"] count]-1-names.count;   // the manifest is not a payload
    return [NSString stringWithFormat:@"PRIVATE EXPERIMENT: %@ modified, other %lu payloads unchanged. Runtime unverified.",[changed componentsJoinedByString:@" and "],(unsigned long)same];
}
static NSArray<NSString *> *QueryPaths(void){return @[@"/g/xxxxxxxA78p2M",@"/g/xxxxxxxxxxCCXhB"];}
// The query fields of a request target as written, in order and with any repeats; nil when the target cannot be read.
static NSArray<NSURLQueryItem *> *QueryFields(NSString *target){
    NSURLComponents *u=[NSURLComponents componentsWithString:[@"http://127.0.0.1" stringByAppendingString:[target stringByReplacingOccurrencesOfString:@"+" withString:@"%20"]]];
    return u?(u.queryItems?:@[]):nil;
}
// The query fields of a request target, in order, or nil when the target cannot be read or names a field twice.
static NSArray<NSURLQueryItem *> *QueryItems(NSString *target){
    NSArray<NSURLQueryItem *> *items=QueryFields(target);if(!items)return nil;NSMutableSet *seen=[NSMutableSet new];
    for(NSURLQueryItem *item in items){if([seen containsObject:item.name])return nil;[seen addObject:item.name];}
    return items;
}
// codes: the accepted current-version query codes of the selected package. "firmware" is a firmware check for glasses
// the package accepts; "firmware-other" the same check for any other version (answered with no offer); "app" an app
// check; "invalid" (a field twice, an unreadable target) and "unknown" (any other shape) are requests this server does
// not recognise: the request stop.
static NSString *QueryKind(NSString *target,NSArray *codes){
    NSArray<NSURLQueryItem *> *items=QueryItems(target);if(!items)return @"invalid";
    NSMutableDictionary *params=[NSMutableDictionary new];for(NSURLQueryItem *item in items)params[item.name]=item.value?:@"";
    if([params[@"packageType"] isEqual:@"firmware"]&&[params[@"packageName"] isEqual:@"strix OS"]&&[params[@"glassesType"] isEqual:@"S3"]&&[params[@"deviceType"] isEqual:@"iOS"]&&params[@"versionCode"])
        return [codes isKindOfClass:NSArray.class]&&[codes containsObject:params[@"versionCode"]]?@"firmware":@"firmware-other";
    if([params[@"packageType"] isEqual:@"app"])return @"app";
    return @"unknown";
}
static BOOL ForeignKind(NSString *kind){return [kind isEqual:@"unknown"]||[kind isEqual:@"invalid"];}
// The request fields whose values the wire log may keep: what the app says it is and what it asks for. Every other
// field (sn, cu, fv and anything new) is kept by name and length only.
static NSSet<NSString *> *ReadableFields(void){
    static NSSet *s;static dispatch_once_t once;
    dispatch_once(&once,^{s=[NSSet setWithArray:@[@"packageType",@"packageName",@"versionCode",@"appVersion",@"glassesType",@"deviceType",@"glassesOsVersion"]];});
    return s;
}
NSString *const TIOOTAFeedUnknownField=@"unknown field";
// A field's name only when it is one of those below; anything else could be a value standing where a name belongs (a
// bare "?SERIAL", a JSON query), so it is never kept or shown.
// Showing a name accepts nothing: what a request must look like is QueryKind's alone.
static NSString *FieldName(NSURLQueryItem *item){
    return [ReadableFields() containsObject:item.name]||[@[@"sn",@"cu",@"fv",
        @"clientType",   // App 1.0.37: 0x19609d4, 0x1960dfc
        @"appType",      // App 1.0.37: 0x1960a2c, 0x1960e54
        ] containsObject:item.name]?item.name:TIOOTAFeedUnknownField;
}
static NSArray<NSString *> *FieldNames(NSString *target){NSMutableArray *names=[NSMutableArray new];
    for(NSURLQueryItem *item in QueryFields(target)?:@[])if(names.count<32)[names addObject:FieldName(item)];return names;}
static NSString *Clip(NSString *s,NSUInteger n){if(![s isKindOfClass:NSString.class])return @"";NSMutableString *o=[NSMutableString new];
    for(NSUInteger i=0;i<s.length&&o.length<n;i++){unichar c=[s characterAtIndex:i];[o appendFormat:@"%C",(unichar)(c>=0x20&&c<0x7f?c:'?')];}return o;}
// The route a request took, never the raw target: the two query addresses, a download (with the token taken out), the
// health probe, or "other" with the target's length.
static NSString *Route(NSString *path,NSString *token,NSString *folder){
    if([path isEqual:QueryPaths()[0]])return @"query-a";if([path isEqual:QueryPaths()[1]])return @"query-b";
    if([path isEqual:@"/__tio_health"])return @"health";
    if([path hasPrefix:@"/p/"])return token.length&&[path isEqual:[NSString stringWithFormat:@"/p/%@/%@.zip",token,folder]]?@"download":@"download-stale";
    return @"other";
}
NSDictionary *TIOOTAFeedRequestRecord(NSString *method,NSString *target,NSDictionary *headers,NSUInteger requestBytes,NSString *token,NSString *kind){
    NSString *path=[[target?:@"" componentsSeparatedByString:@"?"] firstObject];NSString *route=Route(path,token,TIO_FW_OTA_FOLDER);
    NSMutableDictionary *r=[@{@"method":Clip(method,8),@"route":route,@"requestBytes":@(requestBytes),@"targetLength":@(target.length)} mutableCopy];
    if(kind.length)r[@"kind"]=kind;
    NSMutableArray *names=[NSMutableArray new];for(NSString *h in [headers.allKeys sortedArrayUsingSelector:@selector(compare:)])if(names.count<32)[names addObject:Clip(h,40)];
    r[@"headerNames"]=names;
    if([route hasPrefix:@"query"]){
        NSArray<NSURLQueryItem *> *items=QueryFields(target);NSMutableArray *fields=[NSMutableArray new];   // a repeated field too
        for(NSURLQueryItem *item in items?:@[]){if(fields.count>=32)break;
            NSString *name=FieldName(item),*value=item.value?:@"";
            if([ReadableFields() containsObject:item.name])[fields addObject:@{@"name":name,@"value":Clip(value,64)}];
            else if([name isEqual:TIOOTAFeedUnknownField])[fields addObject:@{@"name":name,@"nameLength":@(item.name.length),@"length":@(value.length)}];
            else [fields addObject:@{@"name":name,@"length":@(value.length)}];}
        r[@"fields"]=fields;if(!items)r[@"fieldsUnreadable"]=@YES;
    }
    NSString *range=headers[@"range"];
    if([route hasPrefix:@"download"]&&[range isKindOfClass:NSString.class])r[@"range"]=Clip(range,40);
    return r;
}
NSDictionary *TIOOTAFeedReplyRecord(NSInteger status,NSUInteger bodyBytes,NSDictionary *response,NSDictionary *extra){
    NSMutableDictionary *r=[@{@"status":@(status),@"bodyBytes":@(bodyBytes)} mutableCopy];
    id data=response[@"data"];
    if([response isKindOfClass:NSDictionary.class]&&!response[@"alive"]){
        r[@"offered"]=@([data isKindOfClass:NSDictionary.class]);
        if([data isKindOfClass:NSDictionary.class]){NSMutableDictionary *d=[NSMutableDictionary new];
            for(NSString *k in @[@"taskName",@"appName",@"packageName",@"versionName",@"versionCode",@"upgradeType",@"userScope",@"apkSize",@"apkMd5",@"updateDesc"])if(data[k])d[k]=data[k];
            // The download address carries the window's one-time token: kept as its shape only.
            NSString *url=data[@"downloadUrl"];if([url isKindOfClass:NSString.class])d[@"downloadUrl"]=[NSString stringWithFormat:@"http://127.0.0.1:<port>/p/<token>/%@",Clip(url.lastPathComponent,64)];
            r[@"data"]=d;}
    }
    if(extra[@"Content-Range"])r[@"contentRange"]=Clip(extra[@"Content-Range"],60);
    return r;
}
static BOOL SendAll(int fd,NSData *data){const uint8_t *p=data.bytes;NSUInteger n=data.length;while(n){ssize_t k=send(fd,p,MIN(n,65536),0);if(k<0&&errno==EINTR)continue;if(k<=0)return NO;p+=k;n-=(NSUInteger)k;}return YES;}
static void Reply(int fd,NSInteger status,NSData *body,NSString *mime,NSDictionary *extra,BOOL head){
    NSMutableString *h=[NSMutableString stringWithFormat:@"HTTP/1.1 %ld %@\r\nContent-Length: %lu\r\nContent-Type: %@\r\nCache-Control: no-store\r\nConnection: close\r\nX-Content-Type-Options: nosniff\r\n",(long)status,status==200?@"OK":status==206?@"Partial Content":@"Rejected",(unsigned long)body.length,mime];
    for(NSString *key in extra)[h appendFormat:@"%@: %@\r\n",key,extra[key]];
    [h appendString:@"\r\n"];if(SendAll(fd,[h dataUsingEncoding:NSUTF8StringEncoding])&&!head)SendAll(fd,body);
}
@implementation TIOExperimentalOTAFeed {
    dispatch_queue_t _queue;
    dispatch_source_t _listener;
    int _listenerFD;
    uint16_t _port;
    NSData *_archive;
    NSString *_token, *_md5;
    // The package the window serves and the selection generation it was opened under: a later change of selection
    // (TIOOTASelectPackage) closes the window, even when the first package is picked again.
    NSDictionary *_package;
    NSUInteger _generation;
    NSString *_healthNonce;
    NSTimeInterval _deadline;
    NSUInteger _queries, _downloads, _rejected;
    NSUInteger _firmwareQueries, _appQueries, _unknownQueries;
    // The request stop: requests on the query addresses this server does not recognise (unknown or invalid), counted for
    // the life of the process, and the field names of the last one.
    NSUInteger _foreignRequests, _otherVersionQueries;
    NSDictionary *_lastForeignRequest;
}
- (instancetype)init{if((self=[super init])){_queue=dispatch_queue_create("io.turboio.ota.loopback",DISPATCH_QUEUE_SERIAL);_listenerFD=-1;_healthNonce=NSUUID.UUID.UUIDString;}return self;}
- (uint16_t)port{@synchronized(self){return _port;}}
- (BOOL)startOnPort:(uint16_t)port error:(NSError **)error{
    @synchronized(self){
        if(_listener){if(error)*error=FeedError(TIOText(@"本机服务已启动，未替换监听器。"));return NO;}
        int fd=socket(AF_INET,SOCK_STREAM,0);if(fd<0){if(error)*error=FeedError(TIOText(@"创建本机监听器失败。"));return NO;}
        // Rebind after a previous process has left accepted connections in
        // TIME_WAIT. This is NOT SO_REUSEPORT: an active listener is exclusive.
        int reuse=1;
        if(setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&reuse,sizeof(reuse))){close(fd);if(error)*error=FeedError(TIOText(@"设置本机端口重启选项失败。"));return NO;}
        struct sockaddr_in addr={0};addr.sin_len=sizeof(addr);addr.sin_family=AF_INET;addr.sin_port=htons(port);addr.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
        // No SO_REUSEPORT: never share the endpoint with another process.
        if(bind(fd,(struct sockaddr *)&addr,sizeof(addr))||listen(fd,4)||fcntl(fd,F_SETFL,O_NONBLOCK)<0){int code=errno;close(fd);if(error)*error=[NSError errorWithDomain:@"TurboIO.OTAFeed.Socket" code:code userInfo:@{NSLocalizedDescriptionKey:TIOText(@"本机来源端口暂不可用；会重试，未改用其他地址或远程服务。")}];return NO;}
        socklen_t size=sizeof(addr);if(getsockname(fd,(struct sockaddr *)&addr,&size)){close(fd);return NO;}
        _port=ntohs(addr.sin_port);_listenerFD=fd;_listener=dispatch_source_create(DISPATCH_SOURCE_TYPE_READ,fd,0,_queue);
        __weak typeof(self) weakSelf=self;
        dispatch_source_set_event_handler(_listener,^{
            struct sockaddr_in peer={0};socklen_t count=sizeof(peer);int client=accept(fd,(struct sockaddr *)&peer,&count);
            if(client<0){int code=errno;if(code!=EAGAIN&&code!=EWOULDBLOCK&&code!=EINTR){[weakSelf stop];TIORefreshExperimentalOTAReport();}return;}
            @autoreleasepool{int one=1;setsockopt(client,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof(one));
                struct timeval timeout={2,0};setsockopt(client,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout));setsockopt(client,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
                fcntl(client,F_SETFL,fcntl(client,F_GETFL)&~O_NONBLOCK);
                if(peer.sin_addr.s_addr==htonl(INADDR_LOOPBACK))[weakSelf handleClient:client];
                close(client);
            }
        });
        dispatch_source_set_cancel_handler(_listener,^{close(fd);});dispatch_resume(_listener);return YES;
    }
}
- (BOOL)armArchive:(NSURL *)url lifetime:(NSTimeInterval)seconds error:(NSError **)error{
    NSUInteger generation=TIOOTASelectionGeneration();
    return [self armArchive:url package:TIOOTASelectedPackage() generation:generation lifetime:seconds error:error];
}
- (BOOL)armArchive:(NSURL *)url package:(NSDictionary *)package generation:(NSUInteger)generation lifetime:(NSTimeInterval)seconds error:(NSError **)error{
#if !TIO_OTA_FEED_ARMING_ENABLED
    (void)url;(void)package;(void)generation;(void)seconds;if(error)*error=FeedError(TIOText(@"刷机门禁尚未开放：需先验收官方入口与同版本缓存。"));return NO;
#else
#if TARGET_OS_IPHONE
    if(!TIOOTAFlashProtected()){if(error)*error=FeedError(TIOText(@"未确认发送保护，拒绝提供实验包。"));return NO;}
#endif
    if(!isfinite(seconds)||seconds<=0||seconds>900){if(error)*error=FeedError(TIOText(@"授权有效期必须在 0 至 900 秒之间。"));return NO;}
    if(!TIOReadExperimentalOTA(url,package,error))return NO;
    // Keep the verified exact bytes, so a later disk change cannot alter a reply; checked against this package's pin.
    NSData *data=[NSData dataWithContentsOfURL:url options:0 error:error];
    if(!data||!TIOCheckExperimentalOTA(data,package,error))return NO;
    unsigned char bytes[CC_MD5_DIGEST_LENGTH];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CC_MD5(data.bytes,(CC_LONG)data.length,bytes);
#pragma clang diagnostic pop
    NSMutableString *digest=[NSMutableString new];for(NSUInteger i=0;i<sizeof(bytes);i++)[digest appendFormat:@"%02x",bytes[i]];
    @synchronized(self){if(!_listener){if(error)*error=FeedError(TIOText(@"本机服务未启动。"));return NO;}
        // The selection changed while the ZIP was being checked: nothing is served for the old one.
        if(generation!=TIOOTASelectionGeneration()){if(error)*error=FeedError(TIOText(@"ota.package.changed"));return NO;}
        _archive=data;_md5=digest;_package=package;_generation=generation;_token=[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""];
        _deadline=NSProcessInfo.processInfo.systemUptime+seconds;return YES;}
#endif
}
// The window closes after its lifetime, and at once when the package selection has changed since it opened.
- (void)expireLocked{if(_archive&&(NSProcessInfo.processInfo.systemUptime>=_deadline||_generation!=TIOOTASelectionGeneration())){_archive=nil;_token=nil;_md5=nil;_package=nil;_deadline=0;}}
- (void)disarm{@synchronized(self){_archive=nil;_token=nil;_md5=nil;_package=nil;_deadline=0;}}
- (void)stop{@synchronized(self){[self disarm];if(_listener){dispatch_source_cancel(_listener);_listener=nil;}_listenerFD=-1;_port=0;}}
- (void)dealloc{if(_listener)dispatch_source_cancel(_listener);}
- (BOOL)checkHealth{
    uint16_t port=self.port;if(!port)return NO;
    int fd=socket(AF_INET,SOCK_STREAM,0);if(fd<0)return NO;
    struct timeval timeout={2,0};setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,sizeof(timeout));setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
    int one=1;setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof(one));
    struct sockaddr_in a={0};a.sin_len=sizeof(a);a.sin_family=AF_INET;a.sin_port=htons(port);a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    if(connect(fd,(struct sockaddr *)&a,sizeof(a))){close(fd);return NO;}
    NSData *request=[[NSString stringWithFormat:@"GET /__tio_health HTTP/1.1\r\nHost: 127.0.0.1:%u\r\n\r\n",port] dataUsingEncoding:NSASCIIStringEncoding];
    if(!SendAll(fd,request)){close(fd);return NO;}
    NSMutableData *data=[NSMutableData new];uint8_t bytes[512];ssize_t n=0;NSTimeInterval until=NSProcessInfo.processInfo.systemUptime+3;
    while(data.length<2048&&NSProcessInfo.processInfo.systemUptime<until&&(n=recv(fd,bytes,MIN(sizeof(bytes),2048-data.length),0))>0)[data appendBytes:bytes length:(NSUInteger)n];
    close(fd);if(n!=0)return NO;
    NSData *sep=[@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];NSRange at=[data rangeOfData:sep options:0 range:NSMakeRange(0,data.length)];if(at.location==NSNotFound)return NO;
    NSString *header=[[NSString alloc]initWithData:[data subdataWithRange:NSMakeRange(0,at.location)] encoding:NSASCIIStringEncoding];
    NSDictionary *body=[NSJSONSerialization JSONObjectWithData:[data subdataWithRange:NSMakeRange(NSMaxRange(at),data.length-NSMaxRange(at))] options:0 error:nil];
    return [header hasPrefix:@"HTTP/1.1 200 "]&&[body isKindOfClass:NSDictionary.class]&&[body[@"instance"] isEqual:_healthNonce]&&[body[@"alive"] isEqual:@YES];
}
- (NSDictionary *)status{@synchronized(self){[self expireLocked];
    // iOS 27 returned a false SO_ACCEPTCONN result on a working listener.
    // Never use that platform-dependent flag to restart/disarm a live source.
    // Lifecycle ownership is local; real availability is the HTTP health probe.
    BOOL live=_listener!=nil&&_listenerFD>=0;
    return @{@"running":@(live),@"port":@(_port),@"armed":@(_archive!=nil),@"package":_archive?_package[@"name"]:@"",@"remainingSeconds":@(_archive?MAX(0,ceil(_deadline-NSProcessInfo.processInfo.systemUptime)):0),@"queryCount":@(_queries),@"firmwareQueries":@(_firmwareQueries),@"appQueries":@(_appQueries),@"unknownQueries":@(_unknownQueries),@"downloadRequests":@(_downloads),@"rejectedCount":@(_rejected),@"foreignRequests":@(_foreignRequests),@"otherVersionQueries":@(_otherVersionQueries),@"lastForeignRequest":_lastForeignRequest?:@{},@"armingCompiledIn":@(TIO_OTA_FEED_ARMING_ENABLED),@"runtimeValidated":@NO};}}
- (void)foreignLocked:(NSString *)kind target:(NSString *)target{
    _foreignRequests++;_lastForeignRequest=@{@"kind":kind,@"route":Route([[target componentsSeparatedByString:@"?"] firstObject],nil,TIO_FW_OTA_FOLDER),@"fieldNames":FieldNames(target)};
    _archive=nil;_token=nil;_md5=nil;_package=nil;_deadline=0;
}
- (void)handleClient:(int)fd{
    // Headers and query may contain account/device identifiers. Never log or persist them; the wire-log build keeps
    // header names, field names and lengths, and only the ReadableFields values (TIOOTAFeedRequestRecord).
    NSMutableData *request=[NSMutableData new];NSData *end=[@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];NSTimeInterval until=NSProcessInfo.processInfo.systemUptime+2;
    while(request.length<16384&&NSProcessInfo.processInfo.systemUptime<until){uint8_t bytes[2048];ssize_t n=recv(fd,bytes,MIN(sizeof(bytes),16384-request.length),0);if(n<=0)break;[request appendBytes:bytes length:(NSUInteger)n];if([request rangeOfData:end options:0 range:NSMakeRange(0,request.length)].location!=NSNotFound)break;}
    NSString *text=[[NSString alloc]initWithData:request encoding:NSUTF8StringEncoding];NSRange terminator=[text rangeOfString:@"\r\n\r\n"];
    NSArray *lines=text&&terminator.location!=NSNotFound?[[text substringToIndex:terminator.location] componentsSeparatedByString:@"\r\n"]:@[];
    NSArray *first=lines.count?[lines[0] componentsSeparatedByString:@" "]:@[];
    NSMutableDictionary *headers=[NSMutableDictionary new];BOOL valid=first.count==3&&[first[2] isEqual:@"HTTP/1.1"];
    for(NSUInteger i=1;i<lines.count;i++){NSString *line=lines[i];NSRange colon=[line rangeOfString:@":"];if(colon.location==NSNotFound||colon.location==0){valid=NO;break;}NSString *name=[[line substringToIndex:colon.location] lowercaseString];if(headers[name])valid=NO;headers[name]=[[line substringFromIndex:colon.location+1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];}
    NSString *method=first.count?first[0]:@"",*target=first.count>1?first[1]:@"";
    BOOL head=[method isEqual:@"HEAD"];
    NSDictionary *response=nil;NSData *body=nil;NSString *mime=@"application/json";NSInteger code=200;NSDictionary *extra=@{};NSString *queryKind=nil,*refusedFor=nil;   // refusedFor: one of five fixed words, never a value
#if TIO_WIRE_LOG
    NSString *tokenAtRequest=nil;
#endif
    @synchronized(self){[self expireLocked];
#if TIO_WIRE_LOG
        tokenAtRequest=_token;
#endif
        refusedFor=!valid?@"malformed":![headers[@"host"] isEqual:[NSString stringWithFormat:@"127.0.0.1:%u",_port]]?@"host":headers[@"transfer-encoding"]?@"encoding":
            headers[@"content-length"]&&![headers[@"content-length"] isEqual:@"0"]?@"length":![method isEqual:@"GET"]&&!head?@"method":nil;
        if(refusedFor)code=[refusedFor isEqual:@"method"]?405:400;
        else if([target isEqual:@"/__tio_health"])response=@{@"alive":@YES,@"instance":_healthNonce};
        else if([QueryPaths() containsObject:[[target componentsSeparatedByString:@"?"] firstObject]]){
            _queries++;id data=NSNull.null;
            // An open window serves its own package, which is the selected one (expireLocked closed it otherwise).
            NSDictionary *package=_archive?_package:TIOOTASelectedPackage();
            NSString *kind=QueryKind(target,package[@"acceptQueryCodes"]);if([kind isEqual:@"firmware"])_firmwareQueries++;else if([kind isEqual:@"app"])_appQueries++;else _unknownQueries++;
            queryKind=kind;
            if([kind isEqual:@"firmware-other"])_otherVersionQueries++;
            // The request stop: a request this server does not recognise closes an open download window and is remembered
            // (by field names only, as written: a field named twice is listed twice) for the rest of the process;
            // preparation and authorization refuse while it stands.
            if(ForeignKind(kind))[self foreignLocked:kind target:target];
            if(_archive&&[kind isEqual:@"firmware"]){
                // The name and text RayNeo shows for the update: the stock package is named as plain stock firmware.
                BOOL stock=[package[@"kind"] isEqual:@"STOCK"];
                NSString *task=stock?[@"Stock " stringByAppendingString:TIO_FW_BASE]:[NSString stringWithFormat:@"Cuckoo OS %@ PRIVATE EXPERIMENT",package[@"name"]];
                NSString *desc=stock?[NSString stringWithFormat:@"Stock %@.",TIO_FW_BASE]:ModifiedDescription(package);
                data=@{@"taskName":task,@"appName":@"Strix OS",@"packageName":@"Strix OS",@"versionName":TIO_FW_FEED_VERSION_NAME,@"versionCode":@(TIO_FW_FEED_VERSION_CODE),@"upgradeType":@1,@"userScope":@0,@"updateDesc":desc,@"appIcon":@"",@"apkSize":@(_archive.length),@"apkMd5":_md5,@"downloadUrl":[NSString stringWithFormat:@"http://127.0.0.1:%u/p/%@/%@.zip",_port,_token,TIO_FW_OTA_FOLDER]};
            }
            response=@{@"error_code":@1000,@"error_msg":@"success",@"data":data};
        }else if(_archive&&[target isEqual:[NSString stringWithFormat:@"/p/%@/%@.zip",_token,TIO_FW_OTA_FOLDER]]){
            body=_archive;mime=@"application/zip";extra=@{@"Accept-Ranges":@"bytes"};
            NSString *range=headers[@"range"];
            if(range){
                NSRegularExpression *regex=[NSRegularExpression regularExpressionWithPattern:@"^bytes=([0-9]{1,10})-([0-9]{0,10})$" options:0 error:nil];NSTextCheckingResult *match=[regex firstMatchInString:range options:0 range:NSMakeRange(0,range.length)];
                if(!match)code=416;
                else{NSUInteger from=[[range substringWithRange:[match rangeAtIndex:1]] longLongValue];NSString *last=[range substringWithRange:[match rangeAtIndex:2]];NSUInteger to=last.length?(NSUInteger)last.longLongValue:body.length-1;
                    if(from>=body.length||to<from)code=416;
                    else{to=MIN(to,body.length-1);extra=@{@"Accept-Ranges":@"bytes",@"Content-Range":[NSString stringWithFormat:@"bytes %lu-%lu/%lu",(unsigned long)from,(unsigned long)to,(unsigned long)body.length]};body=[body subdataWithRange:NSMakeRange(from,to-from+1)];code=206;}
                }
                if(code==416)extra=@{@"Content-Range":[NSString stringWithFormat:@"bytes */%lu",(unsigned long)_archive.length]};
            }
            if(code<300)_downloads++;
        }else code=404;
        // An update request refused before it was read (its method, headers or host) is just as unrecognised. One too long,
        // cut off or not UTF-8 has no address to tell it by and doesn't count; nothing is offered for it either.
        if((code==400||code==405)&&[QueryPaths() containsObject:[[target componentsSeparatedByString:@"?"] firstObject]]){queryKind=@"refused";[self foreignLocked:queryKind target:target];NSMutableDictionary *last=[_lastForeignRequest mutableCopy];last[@"refusedFor"]=refusedFor;_lastForeignRequest=last;}
        if(code>=400){_rejected++;body=[NSData data];}
    }
    if(response)body=[NSJSONSerialization dataWithJSONObject:response options:0 error:nil];
    Reply(fd,code,body?:[NSData data],mime,extra,head);
#if TIO_WIRE_LOG
    // The update check as RayNeo's app makes it and our reply, as recorded: routes, field names, the readable
    // fields' values, lengths for the rest, header names, sizes and ranges. No query values beyond ReadableFields, no
    // token, no address. The health probe is our own and is not recorded.
    if(![target isEqual:@"/__tio_health"]){
        NSDictionary *req=TIOOTAFeedRequestRecord(method,target,headers,request.length,tokenAtRequest,queryKind);
        TIOWireLogNativeNote(@"ota.feed.request",req);
        NSMutableDictionary *rep=[TIOOTAFeedReplyRecord(code,head?0:body.length,response,extra) mutableCopy];rep[@"route"]=req[@"route"];if(refusedFor)rep[@"refusedFor"]=refusedFor;
        TIOWireLogNativeNote(@"ota.feed.reply",rep);
    }
#else
    (void)queryKind;(void)refusedFor;
#endif
    TIORefreshExperimentalOTAReport();
}
@end

static TIOExperimentalOTAFeed *SharedFeed;
static NSString *BootstrapFailure;
static BOOL BootstrapEligible;
static NSUInteger StartAttempts;
static NSInteger StartErrorCode;
static NSString *LaunchID;
static BOOL HealthPending,HealthPassed;
// The self-tests that failed since the last one that passed, and whether the next failure is followed by one repeat.
static NSUInteger HealthFailures;
static BOOL HealthRepeat;
static const NSTimeInterval HealthRepeatSeconds=3;
static NSTimeInterval HealthCheckedAt;
static void RunHealthCheck(void);
// A test at launch, on coming to the front and when the download is opened. One that fails is repeated once by itself: the source serves one
// client at a time, so a slow download is enough to fail it. A failure only keeps the page and the gate closed; the listener stays.
static void ScheduleHealthCheck(void){@synchronized(NSProcessInfo.processInfo){HealthRepeat=YES;}RunHealthCheck();}
static void RunHealthCheck(void){
    @synchronized(NSProcessInfo.processInfo){if(HealthPending||!BootstrapEligible||![SharedFeed.status[@"running"] boolValue])return;HealthPending=YES;}
    TIOExperimentalOTAFeed *feed=SharedFeed;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{BOOL ok=[feed checkHealth],repeat=NO;
        @synchronized(NSProcessInfo.processInfo){if(SharedFeed==feed){HealthPassed=ok;HealthFailures=ok?0:HealthFailures+1;HealthCheckedAt=NSDate.date.timeIntervalSince1970;}HealthPending=NO;repeat=!ok&&HealthRepeat;HealthRepeat=NO;}
        TIORefreshExperimentalOTAReport();
        if(repeat)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(HealthRepeatSeconds*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
#if TARGET_OS_IPHONE
            if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;   // coming back to the front tests anyway
#endif
            RunHealthCheck();
        });
    });
}
// Only the local listener is recovered. Never restore a download grant or a
// flash grant; neither is stored in preferences or inferred from old reports.
static BOOL EnsureFeedListening(void){
    @synchronized(NSProcessInfo.processInfo){
        if(!BootstrapEligible)return NO;
        if([SharedFeed.status[@"running"] boolValue])return YES;
        if([TIOOTAFlashStatus()[@"stage"] integerValue]>=2){BootstrapFailure=TIOText(@"已有升级会话，未重建来源或改变发送状态");return NO;}
        if(SharedFeed)[SharedFeed stop];else SharedFeed=[TIOExperimentalOTAFeed new];
        HealthPassed=NO;HealthFailures=0;HealthCheckedAt=0;StartAttempts++;NSError *error=nil;BOOL ok=[SharedFeed startOnPort:18794 error:&error];
        BootstrapFailure=ok?nil:error.localizedDescription;StartErrorCode=ok?0:error.code;return ok;
    }
}
NSDictionary *TIOExperimentalOTAFeedStatus(void){
    @synchronized(NSProcessInfo.processInfo){NSMutableDictionary *s=[(SharedFeed.status?:@{@"running":@NO,@"armed":@NO,@"armingCompiledIn":@NO,@"foreignRequests":@0}) mutableCopy];
        s[@"bootstrapEligible"]=@(BootstrapEligible);s[@"startAttempts"]=@(StartAttempts);s[@"startErrorCode"]=@(StartErrorCode);
        s[@"reason"]=BootstrapFailure?:@"";s[@"launchID"]=LaunchID?:@"";s[@"processIdentifier"]=@(NSProcessInfo.processInfo.processIdentifier);s[@"healthPassed"]=@(HealthPassed);s[@"healthFailures"]=@(HealthFailures);s[@"healthCheckedAt"]=@(HealthCheckedAt);return s;}
}
BOOL TIOBeginExperimentalOTAPreparation(NSError **error){
    if(!TIOOTAFlashProtected()){if(error)*error=FeedError(TIOText(@"此包没有启用发送保护；未开放下载。"));return NO;}
    if([TIOOTAFlashStatus()[@"stage"] integerValue]!=0){if(error)*error=FeedError(TIOText(@"已有授权或升级会话，未重建下载来源；不要重启或重复授权。"));return NO;}
    if(!EnsureFeedListening()){if(error)*error=FeedError(BootstrapFailure?:TIOText(@"本机来源尚未启动，未开放下载。"));TIORefreshExperimentalOTAReport();return NO;}
    ScheduleHealthCheck();
    // The stops before the download window opens: an unknown host, an unrecognised update request, or a foreign
    // package in the app's download folder (the release's own folder and ZIP are about to be replaced).
    if(!TIOOTACheckStops(NO,error)){TIORefreshExperimentalOTAReport();return NO;}
    // The selected package's own ZIP in the addon's store (the wizard copied it there from the bundle and checked it).
    // The window is opened for this package and this selection generation only.
    NSUInteger generation=TIOOTASelectionGeneration();NSDictionary *package=TIOOTASelectedPackage();
    if(!package){if(error)*error=FeedError(TIOText(@"ota.package.unknown"));return NO;}
    NSURL *directory=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/ExperimentalOTA"] isDirectory:YES];
    NSURL *archive=[directory URLByAppendingPathComponent:TIOOTAPackageArchiveName(package)];
    if(!TIOImportExperimentalOTA(archive,directory,package,error))return NO;
    BOOL ok=SharedFeed&&[SharedFeed armArchive:archive package:package generation:generation lifetime:900 error:error];TIORefreshExperimentalOTAReport();return ok;
}
void TIOCancelExperimentalOTAPreparation(void){[SharedFeed disarm];TIORefreshExperimentalOTAReport();}
void TIORefreshExperimentalOTAReport(void){
#if TARGET_OS_IPHONE
    // A failed bootstrap must replace stale status from the previous process.
    if(!BootstrapEligible&&!BootstrapFailure)return;
    static BOOL pending;@synchronized(NSProcessInfo.processInfo){if(pending)return;pending=YES;}
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{@autoreleasepool{
        NSURL *directory=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/ExperimentalOTA"] isDirectory:YES];
        NSFileManager *fm=NSFileManager.defaultManager;NSError *error=nil;
        if([fm createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:&error]&&[directory setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:&error]){
            NSMutableDictionary *report=[@{@"build":@"OTA-PREPARE-02",@"timestamp":@(NSDate.date.timeIntervalSince1970),@"processIdentifier":@(NSProcessInfo.processInfo.processIdentifier),@"launchID":LaunchID?:@"",@"feed":TIOExperimentalOTAFeedStatus(),@"guard":TIOOTAGuardStatus(),@"flashAuthorized":@NO,@"transferSessionBound":@NO} mutableCopy];
            if(TIOOTAFlashBuild()){report[@"build"]=@"TMG-OTA-PHONE-01";report[@"flashGate"]=TIOOTAFlashStatus();report[@"flashAuthorized"]=report[@"flashGate"][@"authorized"];}
            // The archive and the official folder are checked against the selected package.
            NSDictionary *package=TIOOTASelectedPackage();report[@"selectedPackage"]=package[@"name"]?:@"";
            NSURL *zip=[directory URLByAppendingPathComponent:TIOOTAPackageArchiveName(package)];error=nil;
            report[@"archive"]=TIOReadExperimentalOTA(zip,package,&error)?:@{@"integrityPassed":@NO};
            NSURL *official=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:[@"Library/Application Support/ota/" stringByAppendingString:TIO_FW_OTA_FOLDER]] isDirectory:YES];error=nil;
            report[@"officialDirectory"]=TIOCheckOfficialOTADirectory(official,package,&error)?:@{@"integrityPassed":@NO,@"note":error.localizedDescription?:TIOText(@"尚未读取")};
            NSURL *file=[directory URLByAppendingPathComponent:@"preparation-status.json"];
            NSData *data=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];
            [data writeToURL:file options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
            [fm setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:file.path error:nil];
        }
        @synchronized(NSProcessInfo.processInfo){pending=NO;}
    }});
#endif
}
void TIOStartExperimentalOTAFeedIfMarked(void){
    static dispatch_once_t once;
    dispatch_once(&once,^{
        LaunchID=NSUUID.UUID.UUIDString;
        NSBundle *bundle=NSBundle.mainBundle;
        if(!TIOOTAFlashBuild())return;
        // The full host (ios1037), with its profile marker, pinned image and route offsets.
        // There the feed runs before any flash authorization: answering the stock update check is not a transfer.
        NSString *profile=TIOOTAHostProfile(bundle.infoDictionary);
        if(!profile||!TIOHostFullImageMatches(TIOHostMainImage(),bundle.infoDictionary)){BootstrapFailure=TIOText(@"实验来源宿主版本/UUID/标记不匹配");TIORefreshExperimentalOTAReport();return;}
        NSString *file=[bundle.bundlePath stringByAppendingPathComponent:@"Frameworks/App.framework/App"];
        if(!TIOOTARouteFileMatches(file,profile)){BootstrapFailure=TIOText(@"实验查询路径或对象头不匹配，未启动服务");TIORefreshExperimentalOTAReport();return;}
        BootstrapEligible=YES;EnsureFeedListening();ScheduleHealthCheck();
        TIORefreshExperimentalOTAReport();
#if TARGET_OS_IPHONE
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;EnsureFeedListening();ScheduleHealthCheck();TIORefreshExperimentalOTAReport();}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;TIORefreshExperimentalOTAReport();}];
#endif
        // Bounded startup retries cover an old, pre-fix process's TIME_WAIT too.
        // All checks and retries keep both grants closed.
        for(NSNumber *delay in @[@2,@5,@10,@20,@40,@65,@95,@130])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
#if TARGET_OS_IPHONE
            if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
#endif
            if(![SharedFeed.status[@"running"] boolValue]){EnsureFeedListening();ScheduleHealthCheck();TIORefreshExperimentalOTAReport();}
        });
        // Never arm on startup. Production armArchive is itself disabled.
    });
}
