// The download server of a release that holds RayNeo's own firmware and nothing else (C40, stock 1.0.7.22). The form for a TMG build with
// a stock package beside it is ExperimentalOTAFeedTests.m, which also has the request rules and the records in full; test.py picks by the
// release's entry. argv: <its ZIP> <ZIPs that must be refused>...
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
static NSDictionary *Fetch(uint16_t port,NSString *target,NSString *extra){
    int fd=socket(AF_INET,SOCK_STREAM,0);assert(fd>=0);struct sockaddr_in a={0};a.sin_family=AF_INET;a.sin_port=htons(port);a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    struct timeval t={5,0};setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&t,sizeof(t));assert(connect(fd,(struct sockaddr *)&a,sizeof(a))==0);
    NSData *req=[[NSString stringWithFormat:@"GET %@ HTTP/1.1\r\nHost: 127.0.0.1:%u\r\n%@\r\n",target,port,extra?:@""] dataUsingEncoding:NSUTF8StringEncoding];assert(send(fd,req.bytes,req.length,0)==(ssize_t)req.length);
    NSMutableData *all=[NSMutableData new];uint8_t buf[65536];ssize_t n;while((n=recv(fd,buf,sizeof(buf),0))>0){[all appendBytes:buf length:(NSUInteger)n];assert(all.length<16777216);}assert(n==0);close(fd);
    NSRange r=[all rangeOfData:[@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding] options:0 range:NSMakeRange(0,all.length)];assert(r.location!=NSNotFound);
    NSString *header=[[NSString alloc]initWithData:[all subdataWithRange:NSMakeRange(0,r.location)] encoding:NSUTF8StringEncoding];
    return @{@"code":@([[header componentsSeparatedByString:@" "][1] integerValue]),@"body":[all subdataWithRange:NSMakeRange(NSMaxRange(r),all.length-NSMaxRange(r))]};
}
static id Offer(uint16_t port,NSString *path){NSDictionary *r=Fetch(port,path,nil);assert([r[@"code"] intValue]==200);return [NSJSONSerialization JSONObjectWithData:r[@"body"] options:0 error:nil][@"data"];}
static NSString *Ask(NSString *code){return [@"/g/xxxxxxxA78p2M?packageType=firmware&packageName=strix%20OS&glassesType=S3&deviceType=iOS&versionCode=" stringByAppendingString:code];}
int main(int argc,const char **argv){@autoreleasepool{
    assert(argc>=3);NSURL *file=[NSURL fileURLWithPath:@(argv[1])];NSError *error=nil;NSArray *accepted=@[@"01.00.06.0011",@"01.00.07.0022"];
    assert([TIO_FW_ACCEPTED_QUERY_CODES isEqual:accepted]&&TIOOTAPackageCount()==1&&TIOOTASelectedPackageIndex()==0);const NSUInteger generation=TIOOTASelectionGeneration();
    TIOExperimentalOTAFeed *feed=[TIOExperimentalOTAFeed new];assert([feed startOnPort:0 error:&error]);uint16_t port=feed.port;assert(port);
    // Closed until it is opened: no offer, whatever the glasses run.
    for(NSString *code in accepted)assert(Offer(port,Ask(code))==NSNull.null);
#if TIO_OTA_FEED_ARMING_ENABLED
    // Only the release's own ZIP can be served: not a TMG build, not another stock firmware, not a missing file.
    for(int i=2;i<argc;i++){assert([NSData dataWithContentsOfFile:@(argv[i])].length>1000000&&![feed armArchive:[NSURL fileURLWithPath:@(argv[i])] lifetime:60 error:&error]&&![feed.status[@"armed"] boolValue]);}
    assert(![feed armArchive:[file URLByAppendingPathExtension:@"missing"] lifetime:60 error:&error]);
    assert([feed armArchive:file lifetime:60 error:&error]&&[feed.status[@"package"] isEqual:@"STOCK-1.0.7.22"]);
    // Glasses on 1.0.6.11 and on 1.0.7.22 get the offer; any other version gets nothing, and the window stays open.
    for(NSString *code in @[@"01.00.05.0005",@"01.00.05.0012",@"01.00.06.0001",@"01.00.07.0002",@"1.0.7.22",@"01.00.08.0001"])assert(Offer(port,Ask(code))==NSNull.null);
    NSData *zip=[NSData dataWithContentsOfURL:file];uint8_t digest[16];CC_MD5(zip.bytes,(CC_LONG)zip.length,digest);NSMutableString *md5=[NSMutableString new];for(unsigned i=0;i<16;i++)[md5 appendFormat:@"%02x",digest[i]];
    NSDictionary *data=nil;
    for(NSString *code in accepted){data=Offer(port,Ask(code));
        assert([data[@"taskName"] isEqual:@"Stock 1.0.7.22"]&&[data[@"versionName"] isEqual:@"0100070022"]&&[data[@"versionCode"] intValue]==100070022&&[data[@"apkSize"] intValue]==10720077&&[data[@"apkMd5"] isEqual:md5]);}
    // What RayNeo shows for it claims no change of ours and names no TMG build.
    assert([data[@"updateDesc"] length]&&![[data description] containsString:@"TMG"]&&![data[@"updateDesc"] containsString:@"modified,"]);
    NSString *download=[NSURL URLWithString:data[@"downloadUrl"]].path;assert([download.lastPathComponent isEqual:@"Strix_OS_1.0.7.22.zip"]);
    assert([Fetch(port,download,nil)[@"body"] isEqual:zip]);NSDictionary *part=Fetch(port,download,@"Range: bytes=5-19\r\n");assert([part[@"code"] intValue]==206&&[part[@"body"] isEqual:[zip subdataWithRange:NSMakeRange(5,15)]]);
    // There is no second package to pick, and nothing so far has changed the selection.
    assert(!TIOOTASelectPackage(1,&error)&&TIOOTASelectedPackageIndex()==0&&TIOOTASelectionGeneration()==generation&&[feed.status[@"armed"] boolValue]);
#if TIO_WIRE_LOG
    // In the recorder's build the offer is in the wire log by its name and size, without the serial number or the download token.
    {NSURL *dir=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];TIOWireLogConfigure(dir,0,0);assert(TIOWireLogStart());
     assert(Offer(port,[Ask(accepted[0]) stringByAppendingString:@"&sn=SERIAL0123456789"])!=NSNull.null);assert([Fetch(port,download,@"Range: bytes=0-9\r\n")[@"code"] intValue]==206);TIOWireLogStop();TIOWireLogDrainForTest();
     NSMutableString *all=[NSMutableString new];for(NSURL *u in TIOWireLogFiles())[all appendString:[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]?:@""];
     assert([all containsString:@"Stock 1.0.7.22"]&&[all containsString:@"10720077"]&&![all containsString:@"SERIAL0123456789"]&&![all containsString:download.pathComponents[2]]);[NSFileManager.defaultManager removeItemAtURL:dir error:nil];}
#endif
    // One request the server doesn't recognise closes the window, as in every release.
    assert(Offer(port,@"/g/xxxxxxxA78p2M")==NSNull.null&&![feed.status[@"armed"] boolValue]&&[feed.status[@"foreignRequests"] intValue]==1&&[Fetch(port,download,nil)[@"code"] intValue]==404);
#else
    assert(![feed armArchive:file lifetime:60 error:&error]);
#endif
    [feed stop];assert(!feed.port);
    NSLog(@"PASS: stock-only release: Stock 1.0.7.22 offered to 1.0.6.11 and 1.0.7.22 only, its own bytes served, %d other ZIPs refused; loopback only, no glasses IO",argc-2);
}return 0;}
