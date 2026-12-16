#import "ExperimentalOTAFeed.h"
#import "ExperimentalOTA.h"
#import "ExperimentalOTAFlash.h"
#import "FirmwarePins.h"
#import <CommonCrypto/CommonDigest.h>
#include <assert.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <unistd.h>
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif

static NSDictionary *Fetch(uint16_t port,NSString *method,NSString *target,NSString *extra){
    int fd=socket(AF_INET,SOCK_STREAM,0);assert(fd>=0);struct sockaddr_in a={0};a.sin_family=AF_INET;a.sin_port=htons(port);a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    struct timeval t={5,0};setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&t,sizeof(t));assert(connect(fd,(struct sockaddr *)&a,sizeof(a))==0);
    NSData *req=[[NSString stringWithFormat:@"%@ %@ HTTP/1.1\r\n%@%@\r\n",method,target,[extra hasPrefix:@"Host:"]?@"":[NSString stringWithFormat:@"Host: 127.0.0.1:%u\r\n",port],extra?:@""] dataUsingEncoding:NSUTF8StringEncoding];assert(send(fd,req.bytes,req.length,0)==(ssize_t)req.length);
    NSMutableData *all=[NSMutableData new];uint8_t buf[65536];ssize_t n;while((n=recv(fd,buf,sizeof(buf),0))>0){[all appendBytes:buf length:(NSUInteger)n];assert(all.length<16777216);}assert(n==0);close(fd);
    NSData *sep=[@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];NSRange r=[all rangeOfData:sep options:0 range:NSMakeRange(0,all.length)];assert(r.location!=NSNotFound);
    NSString *header=[[NSString alloc]initWithData:[all subdataWithRange:NSMakeRange(0,r.location)] encoding:NSUTF8StringEncoding];NSData *body=[all subdataWithRange:NSMakeRange(NSMaxRange(r),all.length-NSMaxRange(r))];
    NSInteger status=[[[header componentsSeparatedByString:@" "] objectAtIndex:1] integerValue];return @{@"code":@(status),@"body":body,@"header":header};
}
static NSDictionary *Query(uint16_t port,NSString *path){NSDictionary *r=Fetch(port,@"GET",path,@"");assert([r[@"code"] intValue]==200);return [NSJSONSerialization JSONObjectWithData:r[@"body"] options:0 error:nil];}
// The release's feed policy, written out here by hand (not from FirmwarePins.h) so a wrong generated value fails.
// C39 (TMG26 on 1.0.6.11; the stock-only C40 has tests/StockOnlyFeedTests.m): flashes glasses that report 1.0.5.12 (TMG11) or 1.0.6.11 (stock, TMG12, or
// TMG26 flashed again); its releases.json entry must match.
static NSArray *Accepted(void){return @[@"01.00.05.0012",@"01.00.06.0011"];}
static NSString *const WantName=@"0100060011";static const int WantCode=100060011;static NSString *const WantFile=@"Strix_OS_1.0.6.11.zip";
int main(int argc,const char **argv){@autoreleasepool{
    assert([TIO_FW_ACCEPTED_QUERY_CODES isEqual:Accepted()]);
    // A feed request never changes the selection (only TIOOTASelectPackage does): checked after the queries and downloads below.
    assert(TIOOTASelectedPackageIndex()==0);const NSUInteger startGeneration=TIOOTASelectionGeneration();
    assert(argc==3);NSURL *stockFile=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[2]]];NSURL *file=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];NSError *error=nil;
    TIOExperimentalOTAFeed *feed=[TIOExperimentalOTAFeed new];assert([feed startOnPort:0 error:&error]);uint16_t port=feed.port;assert(port);
    TIOExperimentalOTAFeed *duplicate=[TIOExperimentalOTAFeed new];assert(![duplicate startOnPort:port error:&error]);assert(!duplicate.port);
    NSString *path=[@"/g/xxxxxxxA78p2M?packageType=firmware&packageName=strix%20OS&glassesType=S3&deviceType=iOS&versionCode=" stringByAppendingString:Accepted()[0]];assert(Query(port,path)[@"data"]==NSNull.null);
    // C40 stop 2: a request the server does not recognise is counted, by field names only, for the life of the process.
    assert([feed.status[@"foreignRequests"] intValue]==0);
    assert(Query(port,@"/g/xxxxxxxxxxCCXhB?sn=TEST_ONLY")[ @"data"]==NSNull.null);
    assert([feed.status[@"foreignRequests"] intValue]==1&&[feed.status[@"lastForeignRequest"][@"fieldNames"] isEqual:@[@"sn"]]&&[feed.status[@"lastForeignRequest"][@"route"] isEqual:@"query-b"]);
    assert(![[feed.status description] containsString:@"TEST_ONLY"]);
    // A field named twice is "invalid", and it is remembered with its field names as written, the repeat included.
    assert(Query(port,@"/g/xxxxxxxA78p2M?sn=TEST_ONLY_A&cu=x&sn=TEST_ONLY_B")[@"data"]==NSNull.null);
    assert([feed.status[@"foreignRequests"] intValue]==2&&[feed.status[@"lastForeignRequest"][@"kind"] isEqual:@"invalid"]&&[feed.status[@"lastForeignRequest"][@"route"] isEqual:@"query-a"]);
    assert([feed.status[@"lastForeignRequest"][@"fieldNames"] isEqual:(@[@"sn",@"cu",@"sn"])]);
    assert(![[feed.status description] containsString:@"TEST_ONLY"]);
    // A value standing where a name belongs is never kept: not the bare "?VALUE", not an encoded one, not a JSON query.
    NSUInteger odd=2;for(NSString *q in @[@"TEST_ONLY_C",@"sn%3DTEST_ONLY_D",@"%7B%22sn%22:%22TEST_ONLY_E%22%7D",@"newField=TEST_ONLY_F",@"=TEST_ONLY_G"]){
        assert(Query(port,[@"/g/xxxxxxxA78p2M?" stringByAppendingString:q])[@"data"]==NSNull.null);
        assert([feed.status[@"foreignRequests"] unsignedIntegerValue]==++odd&&[feed.status[@"lastForeignRequest"][@"fieldNames"] isEqual:@[TIOOTAFeedUnknownField]]);
        NSString *seen=[[feed.status description] stringByAppendingString:[TIOOTAFeedRequestRecord(@"GET",[@"/g/xxxxxxxA78p2M?" stringByAppendingString:q],@{},90,nil,@"unknown") description]];
        assert(![seen containsString:@"TEST_ONLY"]&&![seen containsString:@"newField"]);}
    // Refused before it was read (method, host, headers): an update request all the same, so it counts. Other addresses don't.
    #define RefusedFor(word) assert([feed.status[@"lastForeignRequest"][@"refusedFor"] isEqual:word])
    assert(!feed.status[@"lastForeignRequest"][@"refusedFor"]);
    assert([Fetch(port,@"POST",path,@"")[@"code"] intValue]==405);RefusedFor(@"method");
    assert([Fetch(port,@"GET",path,@"Host: evil.example\r\n")[@"code"] intValue]==400);RefusedFor(@"host");
    assert([Fetch(port,@"GET",path,@"X-Twice: 1\r\nx-twice: 2\r\n")[@"code"] intValue]==400);RefusedFor(@"malformed");
    assert(![feed.status.description containsString:@"evil.example"]);
    assert([Fetch(port,@"GET",path,@"Transfer-Encoding: chunked\r\n")[@"code"] intValue]==400);RefusedFor(@"encoding");
    assert([Fetch(port,@"GET",@"/../private",@"")[@"code"] intValue]==404);
    assert([Fetch(port,@"GET",path,@"Content-Length: 1\r\n")[@"code"] intValue]==400);RefusedFor(@"length");
    assert([feed.status[@"foreignRequests"] unsignedIntegerValue]==odd+5&&[feed.status[@"lastForeignRequest"][@"kind"] isEqual:@"refused"]&&[feed.status[@"lastForeignRequest"][@"route"] isEqual:@"query-a"]);
    assert([Fetch(port,@"POST",@"/private",@"")[@"code"] intValue]==405&&[feed.status[@"foreignRequests"] unsignedIntegerValue]==odd+5);
    assert(![feed armArchive:file lifetime:0 error:&error]);
    assert(TIOOTASelectedPackageIndex()==0&&TIOOTASelectionGeneration()==startGeneration);
#if TIO_OTA_FEED_ARMING_ENABLED
    assert(![feed armArchive:file lifetime:901 error:&error]);
    assert([feed armArchive:file lifetime:60 error:&error]);NSDictionary *metadata=Query(port,path)[@"data"];
    // Recognised requests that get no offer (an app check, a firmware check for other glasses) leave the window open.
    for(NSString *wrong in @[@"/g/xxxxxxxA78p2M?packageType=app",[path stringByReplacingOccurrencesOfString:Accepted()[0] withString:@"01.00.03.0015"]])assert(Query(port,wrong)[@"data"]==NSNull.null);
    assert([feed.status[@"armed"] boolValue]&&[feed.status[@"foreignRequests"] unsignedIntegerValue]==odd+5&&[feed.status[@"otherVersionQueries"] intValue]==1);
    // Every accepted current version gets the offer; every other known version gets nothing.
    for(NSString *code in @[@"01.00.03.0015",@"01.00.04.0012",@"01.00.05.0005",@"01.00.05.0012",@"01.00.05.0006",@"1.0.5.12",@"01.00.06.0011"]){
        NSString *query=[path stringByReplacingOccurrencesOfString:Accepted()[0] withString:code];
        if([Accepted() containsObject:code])assert([Query(port,query)[@"data"][@"versionCode"] intValue]==WantCode);else assert(Query(port,query)[@"data"]==NSNull.null);
    }
    assert([metadata[@"apkSize"] unsignedIntegerValue]==TIO_FW_ZIP_BYTES);assert([metadata[@"versionName"] isEqual:WantName]);assert([metadata[@"versionCode"] intValue]==WantCode);assert([[NSURL URLWithString:metadata[@"downloadUrl"]].lastPathComponent isEqual:WantFile]);
    NSData *zip=[NSData dataWithContentsOfURL:file];uint8_t digest[16];CC_MD5(zip.bytes,(CC_LONG)zip.length,digest);NSMutableString *md5=[NSMutableString new];for(unsigned i=0;i<16;i++)[md5 appendFormat:@"%02x",digest[i]];
    assert([metadata[@"apkMd5"] isEqual:md5]);assert(![metadata[@"apkMd5"] isEqual:@"bfc21e823f991962c852de22f02d62c1"]);
    NSString *download=[NSURL URLWithString:metadata[@"downloadUrl"]].path;NSDictionary *full=Fetch(port,@"GET",download,@"");assert([full[@"code"] intValue]==200);assert(TIOCheckExperimentalOTA(full[@"body"],TIOOTASelectedPackage(),nil));
    NSDictionary *head=Fetch(port,@"HEAD",download,@"");assert([head[@"body"] length]==0);assert(([head[@"header"] containsString:[NSString stringWithFormat:@"Content-Length: %u",TIO_FW_ZIP_BYTES]]));
    NSDictionary *part=Fetch(port,@"GET",download,@"Range: bytes=5-19\r\n");assert([part[@"code"] intValue]==206);assert([part[@"body"] isEqual:[full[@"body"] subdataWithRange:NSMakeRange(5,15)]]);
    part=Fetch(port,@"GET",download,[NSString stringWithFormat:@"Range: bytes=%u-\r\n",TIO_FW_ZIP_BYTES-14u]);assert([part[@"code"] intValue]==206);assert([part[@"body"] length]==14);
    for(NSString *range in @[@"bytes=-1",@"bytes=2-1",[NSString stringWithFormat:@"bytes=%u-",TIO_FW_ZIP_BYTES],@"bytes=1-2,4-5",@"bytes=99999999999999-"]){assert([Fetch(port,@"GET",download,[NSString stringWithFormat:@"Range: %@\r\n",range])[@"code"] intValue]==416);}
    // Firmware queries (accepted and refused codes), downloads, HEAD and ranges left the selection and its generation alone.
    assert(TIOOTASelectedPackageIndex()==0&&TIOOTASelectionGeneration()==startGeneration);
    [feed disarm];assert(Query(port,path)[@"data"]==NSNull.null);assert([Fetch(port,@"GET",download,@"")[@"code"] intValue]==404);
    assert([feed armArchive:file lifetime:0.01 error:&error]);usleep(20000);assert(![feed.status[@"armed"] boolValue]);assert(Query(port,path)[@"data"]==NSNull.null);
    assert([feed armArchive:file lifetime:60 error:&error]);NSString *next=[NSURL URLWithString:Query(port,path)[@"data"][@"downloadUrl"]].path;assert(![next isEqual:download]);assert([Fetch(port,@"GET",download,@"")[@"code"] intValue]==404);
    assert([Query(port,path)[@"data"][@"taskName"] isEqual:@"Cuckoo OS TMG26 PRIVATE EXPERIMENT"]&&[feed.status[@"package"] isEqual:@"TMG26"]);
    // The update text names the members that differ from the bundled stock package.
    assert([Query(port,path)[@"data"][@"updateDesc"] isEqual:@"PRIVATE EXPERIMENT: AP and BTH modified, other 14 payloads unchanged. Runtime unverified."]);
    // A change of selection closes the open window at once, even when the first package is picked again.
    assert(TIOOTASelectedPackageIndex()==0);NSUInteger generation=TIOOTASelectionGeneration();
    assert(TIOOTASelectPackage(1,&error)&&TIOOTASelectedPackageIndex()==1&&TIOOTASelectionGeneration()==generation+1);
    assert(![feed.status[@"armed"] boolValue]);assert(Query(port,path)[@"data"]==NSNull.null);assert([Fetch(port,@"GET",next,@"")[@"code"] intValue]==404);
    // With the stock package selected, the TMG ZIP is refused and the stock ZIP is served under its own name, size and MD5.
    assert(![feed armArchive:file lifetime:60 error:&error]);assert(![feed.status[@"armed"] boolValue]);
    assert([feed armArchive:stockFile lifetime:60 error:&error]);NSDictionary *stockMeta=Query(port,path)[@"data"];
    NSData *stockZip=[NSData dataWithContentsOfURL:stockFile];CC_MD5(stockZip.bytes,(CC_LONG)stockZip.length,digest);NSMutableString *stockMD5=[NSMutableString new];for(unsigned i=0;i<16;i++)[stockMD5 appendFormat:@"%02x",digest[i]];
    assert([stockMeta[@"taskName"] isEqual:@"Stock 1.0.6.11"]&&[stockMeta[@"apkSize"] unsignedIntegerValue]==stockZip.length&&stockZip.length==[TIOOTAPackageAt(1)[@"zipBytes"] unsignedIntegerValue]);
    assert([stockMeta[@"apkMd5"] isEqual:stockMD5]&&![stockMD5 isEqual:md5]&&[stockMeta[@"versionCode"] intValue]==WantCode&&[[NSURL URLWithString:stockMeta[@"downloadUrl"]].lastPathComponent isEqual:WantFile]);
    NSDictionary *stockBody=Fetch(port,@"GET",[NSURL URLWithString:stockMeta[@"downloadUrl"]].path,@"");assert([stockBody[@"code"] intValue]==200&&[stockBody[@"body"] isEqual:stockZip]);
    // The stock query and download did not switch back to TMG26 or move the generation either.
    assert(TIOOTASelectedPackageIndex()==1&&TIOOTASelectionGeneration()==generation+1);
    // An arm made for an older generation is refused; picking TMG26 again closes the stock window.
    assert(![feed armArchive:stockFile package:TIOOTAPackageAt(1) generation:generation lifetime:60 error:&error]);
    assert(TIOOTASelectPackage(0,&error));assert(![feed.status[@"armed"] boolValue]);assert(Query(port,path)[@"data"]==NSNull.null);
    assert(!TIOOTASelectPackage(2,&error)&&TIOOTASelectedPackageIndex()==0);
    // C40 stop 2 with the window open: each request the server does not recognise (no fields, a field twice, another
    // glasses type) gets no offer, closes the window and is counted; the download address stops answering.
    NSUInteger before=[feed.status[@"foreignRequests"] unsignedIntegerValue];
    for(NSString *wrong in @[@"/g/xxxxxxxA78p2M",[path stringByAppendingString:@"&packageType=firmware"],[path stringByReplacingOccurrencesOfString:@"S3" withString:@"OTHER"]]){
        assert([feed armArchive:file lifetime:60 error:&error]);NSString *url=[NSURL URLWithString:Query(port,path)[@"data"][@"downloadUrl"]].path;
        assert(Query(port,wrong)[@"data"]==NSNull.null);assert(![feed.status[@"armed"] boolValue]);
        assert([Fetch(port,@"GET",url,@"")[@"code"] intValue]==404);assert(Query(port,path)[@"data"]==NSNull.null);
        assert([feed.status[@"foreignRequests"] unsignedIntegerValue]==++before);
    }
    assert([feed.status[@"lastForeignRequest"][@"kind"] isEqual:@"unknown"]);
    // One refused for its method closes the window too.
    assert([feed armArchive:file lifetime:60 error:&error]&&[feed.status[@"armed"] boolValue]);
    assert([Fetch(port,@"POST",path,@"")[@"code"] intValue]==405&&![feed.status[@"armed"] boolValue]&&[feed.status[@"foreignRequests"] unsignedIntegerValue]==++before);
#else
    assert(![feed armArchive:file lifetime:60 error:&error]);assert(Query(port,path)[@"data"]==NSNull.null);
#endif
    // What the wire log keeps of a request and our reply (TIOOTAFeedRequestRecord / TIOOTAFeedReplyRecord): field names,
    // the readable fields' values, lengths for the rest; header names, not values; no token, no address, no serial.
    {
        NSString *q=@"/g/xxxxxxxA78p2M?packageType=firmware&packageName=strix%20OS&glassesType=S3&deviceType=iOS&versionCode=01.00.06.0011&appVersion=1.0.37&glassesOsVersion=1.0.6.11&sn=SERIAL0123456789&cu=CUSTOMER-77&fv=FV-SECRET-9";
        NSDictionary *r=TIOOTAFeedRequestRecord(@"GET",q,@{@"host":@"127.0.0.1:1",@"user-agent":@"Dart/3.4 (dart:io)",@"authorization":@"Bearer abcdefabcdef"},321,@"0123456789abcdef0123456789abcdef",@"firmware");
        assert([r[@"route"] isEqual:@"query-a"]&&[r[@"requestBytes"] intValue]==321&&[r[@"kind"] isEqual:@"firmware"]);
        assert([r[@"headerNames"] isEqual:(@[@"authorization",@"host",@"user-agent"])]);
        NSMutableDictionary *byName=[NSMutableDictionary new];for(NSDictionary *f in r[@"fields"])byName[f[@"name"]]=f;
        assert([byName[@"versionCode"][@"value"] isEqual:@"01.00.06.0011"]&&[byName[@"packageName"][@"value"] isEqual:@"strix OS"]&&[byName[@"appVersion"][@"value"] isEqual:@"1.0.37"]&&[byName[@"glassesOsVersion"][@"value"] isEqual:@"1.0.6.11"]);
        assert([byName[@"sn"][@"length"] intValue]==16&&!byName[@"sn"][@"value"]&&[byName[@"cu"][@"length"] intValue]==11&&[byName[@"fv"][@"length"] intValue]==11&&[r[@"fields"] count]==10);
        NSString *text=[[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:r options:0 error:nil] encoding:NSUTF8StringEncoding];
        for(NSString *secret in @[@"SERIAL0123456789",@"CUSTOMER-77",@"FV-SECRET-9",@"Bearer",@"abcdefabcdef",@"Dart/3.4",@"127.0.0.1"])assert(![text containsString:secret]);
        // A field named twice: both are in the record, by name and length.
        NSDictionary *twice=TIOOTAFeedRequestRecord(@"GET",@"/g/xxxxxxxA78p2M?sn=SECRET-1&cu=x&sn=SECRET-22",@{},90,nil,@"invalid");
        assert([[twice[@"fields"] valueForKey:@"name"] isEqual:(@[@"sn",@"cu",@"sn"])]&&[[twice[@"fields"] valueForKey:@"length"] isEqual:(@[@8,@1,@9])]&&!twice[@"fieldsUnreadable"]);
        NSDictionary *bare=TIOOTAFeedRequestRecord(@"GET",@"/g/xxxxxxxA78p2M?SECRETTOKEN",@{},90,nil,@"unknown")[@"fields"][0];
        assert([bare isEqual:(@{@"name":TIOOTAFeedUnknownField,@"nameLength":@11,@"length":@0})]);
        // All twelve names the app's update check is built with are known; the two that only get shown keep no value.
        NSArray *twelve=@[@"clientType",@"packageName",@"versionCode",@"fv",@"deviceType",@"appType",@"appVersion",@"glassesType",@"glassesOsVersion",@"sn",@"cu",@"packageType"];
        NSString *full=[NSString stringWithFormat:@"/g/xxxxxxxA78p2M?%@=V",[twelve componentsJoinedByString:@"=V&"]];
        NSArray *kept=TIOOTAFeedRequestRecord(@"GET",full,@{},90,nil,@"unknown")[@"fields"];
        assert([[kept valueForKey:@"name"] isEqual:twelve]&&[kept[0] isEqual:(@{@"name":@"clientType",@"length":@1})]&&[kept[5] isEqual:(@{@"name":@"appType",@"length":@1})]);
        NSString *token=@"0123456789abcdef0123456789abcdef",*zip=[NSString stringWithFormat:@"/p/%@/%@.zip",token,TIO_FW_OTA_FOLDER];
        NSDictionary *d=TIOOTAFeedRequestRecord(@"GET",zip,@{@"host":@"x",@"range":@"bytes=5-19"},90,token,nil);
        assert([d[@"route"] isEqual:@"download"]&&[d[@"range"] isEqual:@"bytes=5-19"]&&!d[@"fields"]);
        assert([TIOOTAFeedRequestRecord(@"GET",zip,@{},90,@"ffffffffffffffffffffffffffffffff",nil)[@"route"] isEqual:@"download-stale"]);
        assert([TIOOTAFeedRequestRecord(@"GET",@"/private/user_123?x=1",@{},90,token,nil)[@"route"] isEqual:@"other"]);
        assert(![[TIOOTAFeedRequestRecord(@"GET",@"/private/user_123?x=1",@{},90,token,nil) description] containsString:@"user_123"]);
        NSDictionary *offer=@{@"error_code":@1000,@"error_msg":@"success",@"data":@{@"taskName":@"Stock 1.0.6.11",@"versionName":@"0100060011",@"versionCode":@100060011,@"upgradeType":@1,@"apkSize":@9447267,@"apkMd5":@"00112233445566778899aabbccddeeff",
            @"downloadUrl":[NSString stringWithFormat:@"http://127.0.0.1:18794%@",zip]}};
        NSDictionary *reply=TIOOTAFeedReplyRecord(200,412,offer,@{});
        assert([reply[@"offered"] isEqual:@YES]&&[reply[@"data"][@"upgradeType"] isEqual:@1]&&[reply[@"data"][@"apkMd5"] isEqual:@"00112233445566778899aabbccddeeff"]&&[reply[@"bodyBytes"] intValue]==412);
        NSString *shape=[@"http://127.0.0.1:<port>/p/<token>/" stringByAppendingFormat:@"%@.zip",TIO_FW_OTA_FOLDER];
        assert([reply[@"data"][@"downloadUrl"] isEqual:shape]&&![[reply description] containsString:token]);
        assert([TIOOTAFeedReplyRecord(200,40,@{@"error_code":@1000,@"error_msg":@"success",@"data":NSNull.null},@{})[@"offered"] isEqual:@NO]);
        assert([TIOOTAFeedReplyRecord(206,15,nil,@{@"Content-Range":@"bytes 5-19/9447267"})[@"contentRange"] isEqual:@"bytes 5-19/9447267"]);
    }
#if TIO_WIRE_LOG && TIO_OTA_FEED_ARMING_ENABLED
    // The wire-log build (group feed-wirelog): every request and our reply reach the recorder as native notes, by route,
    // field names and sizes; no serial, no token, no raw target; the health probe stays out.
    {
        NSURL *logDir=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
        TIOWireLogConfigure(logDir,0,0);assert(TIOWireLogStart());
        assert(TIOOTASelectPackage(0,&error));assert([feed armArchive:file lifetime:60 error:&error]);
        NSString *q=[path stringByAppendingString:@"&appVersion=1.0.21&sn=SERIAL0123456789&cu=CUSTOMER-77"];
        NSString *url=[NSURL URLWithString:Query(port,q)[@"data"][@"downloadUrl"]].path;
        NSString *token=[url pathComponents][2];assert(token.length==32);
        assert([Fetch(port,@"GET",url,@"Range: bytes=5-19\r\n")[@"code"] intValue]==206);
        assert([feed checkHealth]);
        assert(Query(port,@"/g/xxxxxxxxxxCCXhB?sn=SERIAL0123456789")[@"data"]==NSNull.null);
        TIOWireLogStop();TIOWireLogDrainForTest();
        NSMutableString *all=[NSMutableString new];for(NSURL *u in TIOWireLogFiles())[all appendString:[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]?:@""];
        for(NSString *secret in @[@"SERIAL0123456789",@"CUSTOMER-77",token,@"__tio_health",@"/g/xxxxxxxA78p2M?"])assert([all rangeOfString:secret].location==NSNotFound);
        NSMutableArray *notes=[NSMutableArray new];
        for(NSString *line in [all componentsSeparatedByString:@"\n"]){if(!line.length)continue;NSDictionary *r=[NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if([r[@"dir"] isEqual:@"native.note"])[notes addObject:r];}
        assert(notes.count==6);
        assert([notes[0][@"kind"] isEqual:@"ota.feed.request"]&&[notes[0][@"fields"][@"route"] isEqual:@"query-a"]&&[notes[0][@"fields"][@"kind"] isEqual:@"firmware"]);
        NSMutableDictionary *byName=[NSMutableDictionary new];for(NSDictionary *f in notes[0][@"fields"][@"fields"])byName[f[@"name"]]=f;
        assert([byName[@"versionCode"][@"value"] isEqual:Accepted()[0]]&&[byName[@"appVersion"][@"value"] isEqual:@"1.0.21"]&&[byName[@"sn"][@"length"] intValue]==16&&[byName[@"cu"][@"length"] intValue]==11);
        assert([notes[1][@"kind"] isEqual:@"ota.feed.reply"]&&[notes[1][@"fields"][@"offered"] isEqual:@YES]&&[notes[1][@"fields"][@"data"][@"versionCode"] intValue]==WantCode&&[notes[1][@"fields"][@"status"] intValue]==200);
        assert([notes[2][@"fields"][@"route"] isEqual:@"download"]&&[notes[2][@"fields"][@"range"] isEqual:@"bytes=5-19"]);
        assert([notes[3][@"fields"][@"status"] intValue]==206&&[notes[3][@"fields"][@"bodyBytes"] intValue]==15&&[notes[3][@"fields"][@"contentRange"] hasPrefix:@"bytes 5-19/"]);
        assert([notes[4][@"fields"][@"kind"] isEqual:@"unknown"]&&[notes[5][@"fields"][@"offered"] isEqual:@NO]);
        [NSFileManager.defaultManager removeItemAtURL:logDir error:nil];
    }
#endif
    [feed stop];assert(!feed.port);assert(![feed.status[@"armed"] boolValue]);assert(![feed.status[@"running"] boolValue]);
    NSLog(@"PASS: C40 stop 2 (unrecognised requests counted by field names, an open window closed) and the request and reply records; loopback-only feed, the selected package only (window closed by a change of selection, stock served as Stock 1.0.6.11 with its own size and MD5), default no update, production gate / test-only transfer, strict HTTP, pinned bytes, expiry, revocation; no glasses IO");
}return 0;}
