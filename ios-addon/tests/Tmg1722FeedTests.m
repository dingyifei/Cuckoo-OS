// The download server of a release on 1.0.7.22 with a TMG build first and RayNeo's stock ZIP second.
// argv: <TMG ZIP> <stock 1.0.7.22 ZIP>. test.py gives the TMG build's label from releases.json (TIO_TEST_TMG).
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
static NSString *Ask(NSString *code){return [@"/g/xxxxxxxA78p2M?packageType=firmware&packageName=strix%20OS&glassesType=S3&deviceType=iOS&versionCode=" stringByAppendingString:code];}
static NSString *MD5(NSData *d){uint8_t x[CC_MD5_DIGEST_LENGTH];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CC_MD5(d.bytes,(CC_LONG)d.length,x);
#pragma clang diagnostic pop
    NSMutableString *s=[NSMutableString new];for(unsigned i=0;i<sizeof(x);i++)[s appendFormat:@"%02x",x[i]];return s;}
static NSString *SHA256(NSData *d){uint8_t x[CC_SHA256_DIGEST_LENGTH];CC_SHA256(d.bytes,(CC_LONG)d.length,x);NSMutableString *s=[NSMutableString new];for(unsigned i=0;i<sizeof(x);i++)[s appendFormat:@"%02x",x[i]];return s;}
// What the feed must say for a package, worked out from that package's own entry: "Strix OS 1.0.7.22" gives the file
// Strix_OS_1.0.7.22.zip, the versionName 0100070022 and the code 100070022.
static NSString *EntryFile(NSDictionary *p){return [[p[@"otaVersion"] stringByReplacingOccurrencesOfString:@" " withString:@"_"] stringByAppendingString:@".zip"];}
static NSString *EntryName(NSDictionary *p){NSArray *v=[[p[@"otaVersion"] stringByReplacingOccurrencesOfString:@"Strix OS " withString:@""] componentsSeparatedByString:@"."];assert(v.count==4);
    return [NSString stringWithFormat:@"%02d%02d%02d%04d",[v[0] intValue],[v[1] intValue],[v[2] intValue],[v[3] intValue]];}
// The release's feed policy, written out here by hand (not from FirmwarePins.h) so a wrong generated value fails.
// The TMG build (the default) flashes glasses that report 1.0.7.22 and nothing else, never 1.0.6.11; stock 1.0.7.22 flashes
// glasses on 1.0.6.11 or 1.0.7.22. Both target Strix OS 1.0.7.22; its releases.json entry must match.
static NSArray *TmgAccepted(void){return @[@"01.00.07.0022"];}
static NSArray *StockAccepted(void){return @[@"01.00.06.0011",@"01.00.07.0022"];}
static NSString *const WantName=@"0100070022";static const int WantCode=100070022;static NSString *const WantFile=@"Strix_OS_1.0.7.22.zip";
// The TMG build's size and SHA-256 are the given ZIP's own (main sets them).
static NSUInteger TmgBytes;static NSString *TmgSHA;
static const NSUInteger StockBytes=10720077;static NSString *const StockSHA=@"2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b";
// Every version code the glasses are known to have sent, and shapes that must never match.
static NSArray *Known(void){return @[@"01.00.03.0015",@"01.00.04.0012",@"01.00.05.0005",@"01.00.05.0006",@"01.00.05.0012",@"1.0.5.12",@"01.00.06.0001",@"01.00.06.0011",@"1.0.6.11",
    @"01.00.07.0002",@"01.00.07.0022",@"1.0.7.22",@"01.00.07.0023",@"01.00.08.0001"];}
int main(int argc,const char **argv){@autoreleasepool{
    // The two packages, in order, each with its own entry: the TMG build first and selected, stock 1.0.7.22 second.
    assert(TIOOTAPackageCount()==2&&[TIOOTAPackageAt(0)[@"name"] isEqual:@TIO_TEST_TMG]&&[TIOOTAPackageAt(1)[@"name"] isEqual:@"STOCK-1.0.7.22"]&&[TIO_FW_DEFAULT_NAME isEqual:@TIO_TEST_TMG]);
    assert([TIOOTAPackageAt(0)[@"kind"] isEqual:@"TMG"]&&[TIOOTAPackageAt(1)[@"kind"] isEqual:@"STOCK"]);
    assert([TIOOTAPackageAt(0)[@"acceptQueryCodes"] isEqual:TmgAccepted()]&&[TIOOTAPackageAt(1)[@"acceptQueryCodes"] isEqual:StockAccepted()]);
    assert([TIOOTAPackageAt(0)[@"acceptOsVersions"] isEqual:@[@"Strix OS 1.0.7.22"]]&&[TIOOTAPackageAt(1)[@"acceptOsVersions"] isEqual:(@[@"Strix OS 1.0.6.11",@"Strix OS 1.0.7.22"])]);
    for(NSUInteger i=0;i<2;i++){NSDictionary *p=TIOOTAPackageAt(i);
        assert([p[@"otaVersion"] isEqual:@"Strix OS 1.0.7.22"]&&[EntryFile(p) isEqual:WantFile]&&[EntryName(p) isEqual:WantName]&&EntryName(p).intValue==WantCode);}
    assert([TIO_FW_OTA_FOLDER isEqual:@"Strix_OS_1.0.7.22"]&&[TIO_FW_FEED_VERSION_NAME isEqual:WantName]&&TIO_FW_FEED_VERSION_CODE==WantCode&&[TIO_FW_BASE isEqual:@"1.0.7.22"]);
    assert([TIO_FW_ACCEPTED_QUERY_CODES isEqual:TmgAccepted()]);
    // A feed request never changes the selection (only TIOOTASelectPackage does): checked after the queries and downloads below.
    assert(TIOOTASelectedPackageIndex()==0);const NSUInteger startGeneration=TIOOTASelectionGeneration();
    assert(argc==3);NSURL *file=[NSURL fileURLWithPath:@(argv[1])],*stockFile=[NSURL fileURLWithPath:@(argv[2])];NSError *error=nil;
    // Each ZIP is the one its entry names, by size and SHA-256; stock's are also written out by hand.
    NSData *zip=[NSData dataWithContentsOfURL:file],*stockZip=[NSData dataWithContentsOfURL:stockFile];NSString *md5=MD5(zip),*stockMD5=MD5(stockZip);
    assert(zip&&stockZip);TmgBytes=zip.length;TmgSHA=SHA256(zip);
    assert(TmgBytes==[TIOOTAPackageAt(0)[@"zipBytes"] unsignedIntegerValue]&&[TmgSHA isEqual:TIOOTAPackageAt(0)[@"zipSHA256"]]);
    assert(stockZip.length==StockBytes&&stockZip.length==[TIOOTAPackageAt(1)[@"zipBytes"] unsignedIntegerValue]&&[SHA256(stockZip) isEqual:StockSHA]&&[StockSHA isEqual:TIOOTAPackageAt(1)[@"zipSHA256"]]);
    assert(![md5 isEqual:stockMD5]);
    TIOExperimentalOTAFeed *feed=[TIOExperimentalOTAFeed new];assert([feed startOnPort:0 error:&error]);uint16_t port=feed.port;assert(port);
    TIOExperimentalOTAFeed *duplicate=[TIOExperimentalOTAFeed new];assert(![duplicate startOnPort:port error:&error]);assert(!duplicate.port);
    NSString *path=Ask(TmgAccepted()[0]);
    // Closed until it is opened: no offer, whatever the glasses run.
    for(NSString *code in Known())assert(Query(port,Ask(code))[@"data"]==NSNull.null);
    // The request stop: a request the server does not recognise is counted, by field names only, for the life of the process.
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
    // With the TMG build selected only the TMG build's ZIP can be served: not the stock ZIP, not a missing file.
    assert(![feed armArchive:stockFile lifetime:60 error:&error]&&![feed.status[@"armed"] boolValue]);
    assert(![feed armArchive:[file URLByAppendingPathExtension:@"missing"] lifetime:60 error:&error]&&![feed.status[@"armed"] boolValue]);
    assert([feed armArchive:file lifetime:60 error:&error]&&[feed.status[@"package"] isEqual:@TIO_TEST_TMG]);NSDictionary *metadata=Query(port,path)[@"data"];const int otherBefore=[feed.status[@"otherVersionQueries"] intValue];
    // Recognised requests that get no offer (an app check, the TMG build asked for by glasses on 1.0.6.11) leave the window open.
    for(NSString *wrong in @[@"/g/xxxxxxxA78p2M?packageType=app",Ask(@"01.00.06.0011")])assert(Query(port,wrong)[@"data"]==NSNull.null);
    assert([feed.status[@"armed"] boolValue]&&[feed.status[@"foreignRequests"] unsignedIntegerValue]==odd+5&&[feed.status[@"otherVersionQueries"] intValue]==otherBefore+1);
    // The TMG build is offered to glasses on 1.0.7.22 and to nothing else: not 1.0.6.11, not 1.0.5.12, not any other code.
    for(NSString *code in Known()){
        if([TmgAccepted() containsObject:code])assert([Query(port,Ask(code))[@"data"][@"versionCode"] intValue]==WantCode);else assert(Query(port,Ask(code))[@"data"]==NSNull.null);
    }
    assert([feed.status[@"armed"] boolValue]);
    // The offer is the TMG build's own: its entry's size, its ZIP's MD5, the target's name, code and file.
    assert([metadata[@"apkSize"] unsignedIntegerValue]==TIO_FW_ZIP_BYTES&&TIO_FW_ZIP_BYTES==TmgBytes);assert([metadata[@"versionName"] isEqual:WantName]&&[metadata[@"versionName"] isEqual:EntryName(TIOOTAPackageAt(0))]);
    assert([metadata[@"versionCode"] intValue]==WantCode);assert([[NSURL URLWithString:metadata[@"downloadUrl"]].lastPathComponent isEqual:WantFile]&&[[NSURL URLWithString:metadata[@"downloadUrl"]].lastPathComponent isEqual:EntryFile(TIOOTAPackageAt(0))]);
    assert([metadata[@"apkMd5"] isEqual:md5]);
    NSString *download=[NSURL URLWithString:metadata[@"downloadUrl"]].path;NSDictionary *full=Fetch(port,@"GET",download,@"");assert([full[@"code"] intValue]==200);assert([full[@"body"] isEqual:zip]&&TIOCheckExperimentalOTA(full[@"body"],TIOOTASelectedPackage(),nil));
    NSDictionary *head=Fetch(port,@"HEAD",download,@"");assert([head[@"body"] length]==0);assert(([head[@"header"] containsString:[NSString stringWithFormat:@"Content-Length: %u",TIO_FW_ZIP_BYTES]]));
    NSDictionary *part=Fetch(port,@"GET",download,@"Range: bytes=5-19\r\n");assert([part[@"code"] intValue]==206);assert([part[@"body"] isEqual:[full[@"body"] subdataWithRange:NSMakeRange(5,15)]]);
    part=Fetch(port,@"GET",download,[NSString stringWithFormat:@"Range: bytes=%u-\r\n",TIO_FW_ZIP_BYTES-14u]);assert([part[@"code"] intValue]==206);assert([part[@"body"] length]==14);
    for(NSString *range in @[@"bytes=-1",@"bytes=2-1",[NSString stringWithFormat:@"bytes=%u-",TIO_FW_ZIP_BYTES],@"bytes=1-2,4-5",@"bytes=99999999999999-"]){assert([Fetch(port,@"GET",download,[NSString stringWithFormat:@"Range: %@\r\n",range])[@"code"] intValue]==416);}
    // Firmware queries (accepted and refused codes), downloads, HEAD and ranges left the selection and its generation alone.
    assert(TIOOTASelectedPackageIndex()==0&&TIOOTASelectionGeneration()==startGeneration);
    [feed disarm];assert(Query(port,path)[@"data"]==NSNull.null);assert([Fetch(port,@"GET",download,@"")[@"code"] intValue]==404);
    assert([feed armArchive:file lifetime:0.01 error:&error]);usleep(20000);assert(![feed.status[@"armed"] boolValue]);assert(Query(port,path)[@"data"]==NSNull.null);
    assert([feed armArchive:file lifetime:60 error:&error]);NSString *next=[NSURL URLWithString:Query(port,path)[@"data"][@"downloadUrl"]].path;assert(![next isEqual:download]);assert([Fetch(port,@"GET",download,@"")[@"code"] intValue]==404);
    assert([Query(port,path)[@"data"][@"taskName"] isEqual:@"Cuckoo OS " TIO_TEST_TMG " PRIVATE EXPERIMENT"]&&[feed.status[@"package"] isEqual:@TIO_TEST_TMG]);
    // The update text names the members that differ from the bundled stock 1.0.7.22 package (AP and BTH; the other 17 match).
    assert([Query(port,path)[@"data"][@"updateDesc"] isEqual:@"PRIVATE EXPERIMENT: AP and BTH modified, other 17 payloads unchanged. Runtime unverified."]);
    // A change of selection closes the open window at once, even when the first package is picked again.
    assert(TIOOTASelectedPackageIndex()==0);NSUInteger generation=TIOOTASelectionGeneration();
    assert(TIOOTASelectPackage(1,&error)&&TIOOTASelectedPackageIndex()==1&&TIOOTASelectionGeneration()==generation+1);
    assert([TIO_FW_ACCEPTED_QUERY_CODES isEqual:StockAccepted()]);
    assert(![feed.status[@"armed"] boolValue]);assert(Query(port,path)[@"data"]==NSNull.null);assert([Fetch(port,@"GET",next,@"")[@"code"] intValue]==404);
    // With the stock package selected, the TMG ZIP is refused and the stock ZIP is served under its own name, size and MD5.
    assert(![feed armArchive:file lifetime:60 error:&error]);assert(![feed.status[@"armed"] boolValue]);
    assert([feed armArchive:stockFile lifetime:60 error:&error]&&[feed.status[@"package"] isEqual:@"STOCK-1.0.7.22"]);
    // Stock 1.0.7.22 is offered to glasses on 1.0.6.11 and on 1.0.7.22; every other code gets nothing and the window stays open.
    NSDictionary *stockMeta=nil;
    for(NSString *code in Known()){id data=Query(port,Ask(code))[@"data"];
        if(![StockAccepted() containsObject:code]){assert(data==NSNull.null);continue;}
        assert([data[@"taskName"] isEqual:@"Stock 1.0.7.22"]&&[data[@"updateDesc"] isEqual:@"Stock 1.0.7.22."]&&![[data description] containsString:@TIO_TEST_TMG]&&![[data description] containsString:@"Cuckoo OS"]);
        assert([data[@"apkSize"] unsignedIntegerValue]==stockZip.length&&stockZip.length==[TIOOTAPackageAt(1)[@"zipBytes"] unsignedIntegerValue]&&TIO_FW_ZIP_BYTES==StockBytes);
        assert([data[@"apkMd5"] isEqual:stockMD5]&&[data[@"versionName"] isEqual:WantName]&&[data[@"versionName"] isEqual:EntryName(TIOOTAPackageAt(1))]&&[data[@"versionCode"] intValue]==WantCode);
        assert([[NSURL URLWithString:data[@"downloadUrl"]].lastPathComponent isEqual:WantFile]&&[[NSURL URLWithString:data[@"downloadUrl"]].lastPathComponent isEqual:EntryFile(TIOOTAPackageAt(1))]);
        if(stockMeta)assert([data[@"downloadUrl"] isEqual:stockMeta[@"downloadUrl"]]);stockMeta=data;}
    assert(stockMeta&&[feed.status[@"armed"] boolValue]);
    NSDictionary *stockBody=Fetch(port,@"GET",[NSURL URLWithString:stockMeta[@"downloadUrl"]].path,@"");assert([stockBody[@"code"] intValue]==200&&[stockBody[@"body"] isEqual:stockZip]);
    part=Fetch(port,@"GET",[NSURL URLWithString:stockMeta[@"downloadUrl"]].path,@"Range: bytes=5-19\r\n");assert([part[@"code"] intValue]==206&&[part[@"body"] isEqual:[stockZip subdataWithRange:NSMakeRange(5,15)]]);
    // The stock queries and download did not switch back to the TMG build or move the generation either.
    assert(TIOOTASelectedPackageIndex()==1&&TIOOTASelectionGeneration()==generation+1);
    // An arm made for an older generation is refused; picking the TMG build again closes the stock window.
    assert(![feed armArchive:stockFile package:TIOOTAPackageAt(1) generation:generation lifetime:60 error:&error]);
    assert(TIOOTASelectPackage(0,&error));assert(![feed.status[@"armed"] boolValue]);assert(Query(port,path)[@"data"]==NSNull.null);
    assert(!TIOOTASelectPackage(2,&error)&&TIOOTASelectedPackageIndex()==0&&[TIO_FW_ACCEPTED_QUERY_CODES isEqual:TmgAccepted()]);
    // Back on the TMG build, glasses on 1.0.6.11 again get nothing.
    assert([feed armArchive:file lifetime:60 error:&error]);assert(Query(port,Ask(@"01.00.06.0011"))[@"data"]==NSNull.null&&[feed.status[@"armed"] boolValue]);[feed disarm];
    // The request stop with the window open: each request the server does not recognise (no fields, a field twice, another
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
        NSString *q=@"/g/xxxxxxxA78p2M?packageType=firmware&packageName=strix%20OS&glassesType=S3&deviceType=iOS&versionCode=01.00.07.0022&appVersion=1.0.37&glassesOsVersion=1.0.7.22&sn=SERIAL0123456789&cu=CUSTOMER-77&fv=FV-SECRET-9";
        NSDictionary *r=TIOOTAFeedRequestRecord(@"GET",q,@{@"host":@"127.0.0.1:1",@"user-agent":@"Dart/3.4 (dart:io)",@"authorization":@"Bearer abcdefabcdef"},321,@"0123456789abcdef0123456789abcdef",@"firmware");
        assert([r[@"route"] isEqual:@"query-a"]&&[r[@"requestBytes"] intValue]==321&&[r[@"kind"] isEqual:@"firmware"]);
        assert([r[@"headerNames"] isEqual:(@[@"authorization",@"host",@"user-agent"])]);
        NSMutableDictionary *byName=[NSMutableDictionary new];for(NSDictionary *f in r[@"fields"])byName[f[@"name"]]=f;
        assert([byName[@"versionCode"][@"value"] isEqual:@"01.00.07.0022"]&&[byName[@"packageName"][@"value"] isEqual:@"strix OS"]&&[byName[@"appVersion"][@"value"] isEqual:@"1.0.37"]&&[byName[@"glassesOsVersion"][@"value"] isEqual:@"1.0.7.22"]);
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
        NSString *fullQuery=[NSString stringWithFormat:@"/g/xxxxxxxA78p2M?%@=V",[twelve componentsJoinedByString:@"=V&"]];
        NSArray *kept=TIOOTAFeedRequestRecord(@"GET",fullQuery,@{},90,nil,@"unknown")[@"fields"];
        assert([[kept valueForKey:@"name"] isEqual:twelve]&&[kept[0] isEqual:(@{@"name":@"clientType",@"length":@1})]&&[kept[5] isEqual:(@{@"name":@"appType",@"length":@1})]);
        NSString *token=@"0123456789abcdef0123456789abcdef",*zipPath=[NSString stringWithFormat:@"/p/%@/%@.zip",token,TIO_FW_OTA_FOLDER];
        NSDictionary *d=TIOOTAFeedRequestRecord(@"GET",zipPath,@{@"host":@"x",@"range":@"bytes=5-19"},90,token,nil);
        assert([d[@"route"] isEqual:@"download"]&&[d[@"range"] isEqual:@"bytes=5-19"]&&!d[@"fields"]);
        assert([TIOOTAFeedRequestRecord(@"GET",zipPath,@{},90,@"ffffffffffffffffffffffffffffffff",nil)[@"route"] isEqual:@"download-stale"]);
        assert([TIOOTAFeedRequestRecord(@"GET",@"/private/user_123?x=1",@{},90,token,nil)[@"route"] isEqual:@"other"]);
        assert(![[TIOOTAFeedRequestRecord(@"GET",@"/private/user_123?x=1",@{},90,token,nil) description] containsString:@"user_123"]);
        NSDictionary *offer=@{@"error_code":@1000,@"error_msg":@"success",@"data":@{@"taskName":@"Stock 1.0.7.22",@"versionName":@"0100070022",@"versionCode":@100070022,@"upgradeType":@1,@"apkSize":@10720077,@"apkMd5":@"00112233445566778899aabbccddeeff",
            @"downloadUrl":[NSString stringWithFormat:@"http://127.0.0.1:18794%@",zipPath]}};
        NSDictionary *reply=TIOOTAFeedReplyRecord(200,412,offer,@{});
        assert([reply[@"offered"] isEqual:@YES]&&[reply[@"data"][@"upgradeType"] isEqual:@1]&&[reply[@"data"][@"apkMd5"] isEqual:@"00112233445566778899aabbccddeeff"]&&[reply[@"bodyBytes"] intValue]==412);
        NSString *shape=[@"http://127.0.0.1:<port>/p/<token>/" stringByAppendingFormat:@"%@.zip",TIO_FW_OTA_FOLDER];
        assert([reply[@"data"][@"downloadUrl"] isEqual:shape]&&![[reply description] containsString:token]);
        assert([TIOOTAFeedReplyRecord(200,40,@{@"error_code":@1000,@"error_msg":@"success",@"data":NSNull.null},@{})[@"offered"] isEqual:@NO]);
        assert([TIOOTAFeedReplyRecord(206,15,nil,@{@"Content-Range":@"bytes 5-19/10720077"})[@"contentRange"] isEqual:@"bytes 5-19/10720077"]);
    }
#if TIO_WIRE_LOG && TIO_OTA_FEED_ARMING_ENABLED
    // The wire-log build (group feed-wirelog): every request and our reply reach the recorder as native notes, by route,
    // field names and sizes; no serial, no token, no raw target; the health probe stays out. The TMG build for glasses on 1.0.7.22
    // first, then stock 1.0.7.22 for glasses on 1.0.6.11.
    {
        NSURL *logDir=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
        TIOWireLogConfigure(logDir,0,0);assert(TIOWireLogStart());
        assert(TIOOTASelectPackage(0,&error));assert([feed armArchive:file lifetime:60 error:&error]);
        NSString *q=[path stringByAppendingString:@"&appVersion=1.0.37&sn=SERIAL0123456789&cu=CUSTOMER-77"];
        NSString *url=[NSURL URLWithString:Query(port,q)[@"data"][@"downloadUrl"]].path;
        NSString *token=[url pathComponents][2];assert(token.length==32);
        assert([Fetch(port,@"GET",url,@"Range: bytes=5-19\r\n")[@"code"] intValue]==206);
        assert([feed checkHealth]);
        assert(Query(port,@"/g/xxxxxxxxxxCCXhB?sn=SERIAL0123456789")[@"data"]==NSNull.null);
        assert(TIOOTASelectPackage(1,&error));assert([feed armArchive:stockFile lifetime:60 error:&error]);
        NSString *stockURL=[NSURL URLWithString:Query(port,[Ask(@"01.00.06.0011") stringByAppendingString:@"&appVersion=1.0.37&sn=SERIAL0123456789"])[@"data"][@"downloadUrl"]].path;
        NSString *stockToken=[stockURL pathComponents][2];assert(stockToken.length==32&&![stockToken isEqual:token]);
        TIOWireLogStop();TIOWireLogDrainForTest();
        NSMutableString *all=[NSMutableString new];for(NSURL *u in TIOWireLogFiles())[all appendString:[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]?:@""];
        for(NSString *secret in @[@"SERIAL0123456789",@"CUSTOMER-77",token,stockToken,@"__tio_health",@"/g/xxxxxxxA78p2M?"])assert([all rangeOfString:secret].location==NSNotFound);
        NSMutableArray *notes=[NSMutableArray new];
        for(NSString *line in [all componentsSeparatedByString:@"\n"]){if(!line.length)continue;NSDictionary *r=[NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if([r[@"dir"] isEqual:@"native.note"])[notes addObject:r];}
        assert(notes.count==8);
        assert([notes[0][@"kind"] isEqual:@"ota.feed.request"]&&[notes[0][@"fields"][@"route"] isEqual:@"query-a"]&&[notes[0][@"fields"][@"kind"] isEqual:@"firmware"]);
        NSMutableDictionary *byName=[NSMutableDictionary new];for(NSDictionary *f in notes[0][@"fields"][@"fields"])byName[f[@"name"]]=f;
        assert([byName[@"versionCode"][@"value"] isEqual:TmgAccepted()[0]]&&[byName[@"appVersion"][@"value"] isEqual:@"1.0.37"]&&[byName[@"sn"][@"length"] intValue]==16&&[byName[@"cu"][@"length"] intValue]==11);
        assert([notes[1][@"kind"] isEqual:@"ota.feed.reply"]&&[notes[1][@"fields"][@"offered"] isEqual:@YES]&&[notes[1][@"fields"][@"data"][@"versionCode"] intValue]==WantCode&&[notes[1][@"fields"][@"status"] intValue]==200);
        assert([notes[1][@"fields"][@"data"][@"taskName"] isEqual:@"Cuckoo OS " TIO_TEST_TMG " PRIVATE EXPERIMENT"]&&[notes[1][@"fields"][@"data"][@"apkSize"] unsignedIntegerValue]==TmgBytes&&[notes[1][@"fields"][@"data"][@"apkMd5"] isEqual:md5]);
        assert([notes[2][@"fields"][@"route"] isEqual:@"download"]&&[notes[2][@"fields"][@"range"] isEqual:@"bytes=5-19"]);
        assert([notes[3][@"fields"][@"status"] intValue]==206&&[notes[3][@"fields"][@"bodyBytes"] intValue]==15&&[notes[3][@"fields"][@"contentRange"] isEqual:([NSString stringWithFormat:@"bytes 5-19/%lu",(unsigned long)TmgBytes])]);
        assert([notes[4][@"fields"][@"kind"] isEqual:@"unknown"]&&[notes[5][@"fields"][@"offered"] isEqual:@NO]);
        assert([notes[6][@"kind"] isEqual:@"ota.feed.request"]&&[notes[6][@"fields"][@"kind"] isEqual:@"firmware"]);
        byName=[NSMutableDictionary new];for(NSDictionary *f in notes[6][@"fields"][@"fields"])byName[f[@"name"]]=f;
        assert([byName[@"versionCode"][@"value"] isEqual:@"01.00.06.0011"]&&[byName[@"sn"][@"length"] intValue]==16&&!byName[@"sn"][@"value"]);
        assert([notes[7][@"kind"] isEqual:@"ota.feed.reply"]&&[notes[7][@"fields"][@"offered"] isEqual:@YES]&&[notes[7][@"fields"][@"data"][@"taskName"] isEqual:@"Stock 1.0.7.22"]);
        assert([notes[7][@"fields"][@"data"][@"apkSize"] unsignedIntegerValue]==StockBytes&&[notes[7][@"fields"][@"data"][@"apkMd5"] isEqual:stockMD5]&&[notes[7][@"fields"][@"data"][@"versionCode"] intValue]==WantCode);
        [feed disarm];assert(TIOOTASelectPackage(0,&error));
        [NSFileManager.defaultManager removeItemAtURL:logDir error:nil];
    }
#endif
    [feed stop];assert(!feed.port);assert(![feed.status[@"armed"] boolValue]);assert(![feed.status[@"running"] boolValue]);
    NSLog(@"PASS: feed: " TIO_TEST_TMG " offered to glasses on 1.0.7.22 only (never 1.0.6.11, 1.0.5.12 or another code), stock 1.0.7.22 when picked offered to 1.0.6.11 and 1.0.7.22, each with its own entry's size, ZIP MD5, target name, code and file; C40 stop 2 (unrecognised requests counted by field names, an open window closed) and the request and reply records%s; loopback only, strict HTTP, pinned bytes, expiry, revocation; no glasses IO",
#if TIO_WIRE_LOG
        " and the wire-log notes"
#else
        ""
#endif
    );
}return 0;}
