// The flash gate for a release with a TMG build first and RayNeo's stock firmware of its base second, both on 1.0.7.22,
// each package through the whole transfer with its own files, ZIP size, target and manifest.
// argv: <TMG ZIP> <TMG folder> <stock folder>. No device IO.
#import "ExperimentalOTAFlash.h"
#import "ExperimentalOTA.h"
#import "FirmwarePins.h"
#import <CommonCrypto/CommonDigest.h>
#include <assert.h>
static void V(NSMutableData *d,NSUInteger n){do{uint8_t b=n&127;n>>=7;if(n)b|=128;[d appendBytes:&b length:1];}while(n);}
static NSData *F(NSUInteger type,id json,NSData *binary){NSMutableData *d=[NSMutableData new];V(d,8);V(d,1);V(d,16);V(d,type);if(json){NSData *j=[NSJSONSerialization dataWithJSONObject:json options:0 error:nil];V(d,26);V(d,j.length);[d appendData:j];}if(binary){V(d,34);V(d,binary.length);[d appendData:binary];}return d;}
// The type-5 target of both packages is written out by hand, and so is stock's transfer; the TMG build's transfer is worked out in main from
// the ZIP and the folder given. So a wrong generated value fails. test.py gives the TMG build's label from releases.json (TIO_TEST_TMG).
static NSString *const Target=@"Strix OS 1.0.7.22";
typedef struct {const char *name,*apMD5;unsigned zipBytes,apBytes,slices,bytes;} Want;
static Want Wants[2]={{TIO_TEST_TMG,"",0,0,0,0},{"STOCK-1.0.7.22","592d6a2d3660ad5c78b021422e41a3ec",10720077,9258876,382,19006400}};
static TIOOTAFlashGate *Ready(NSURL *dir){TIOOTAFlashGate *g=[TIOOTAFlashGate new];NSError *e=nil;assert([g prepareDirectory:dir device:@"TEST_DEVICE" uptime:10 error:&e]);return g;}
static NSString *MD5(NSData *d){uint8_t x[CC_MD5_DIGEST_LENGTH];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CC_MD5(d.bytes,(CC_LONG)d.length,x);
#pragma clang diagnostic pop
    NSMutableString *s=[NSMutableString new];for(unsigned i=0;i<sizeof(x);i++)[s appendFormat:@"%02x",x[i]];return s;}
int main(int argc,const char **argv){@autoreleasepool{
    assert(argc==4);NSURL *dirs[2]={[NSURL fileURLWithPath:@(argv[2])],[NSURL fileURLWithPath:@(argv[3])]};
    // The TMG build's transfer: its ZIP's size, its AP, and every file but the manifest in pieces of 51,200 bytes.
    {Want *w=&Wants[0];static char md5[33];NSData *ap=[NSData dataWithContentsOfURL:[dirs[0] URLByAppendingPathComponent:@"nuttx_ap.bin"]];assert(ap);
     strlcpy(md5,MD5(ap).UTF8String,sizeof md5);w->apMD5=md5;w->apBytes=(unsigned)ap.length;w->zipBytes=(unsigned)[NSData dataWithContentsOfFile:@(argv[1])].length;assert(w->zipBytes);
     for(NSString *n in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dirs[0].path error:nil])if(![n isEqual:@"OtaFileInfo.json"]){NSUInteger size=[NSData dataWithContentsOfURL:[dirs[0] URLByAppendingPathComponent:n]].length;w->bytes+=(unsigned)size;w->slices+=(unsigned)((size+51199)/51200);}}
    assert(TIOOTAPackageCount()==2&&!TIOOTAPackageAt(2));NSDictionary *pk[2]={TIOOTAPackageAt(0),TIOOTAPackageAt(1)};
    assert(TIOOTASelectedPackageIndex()==0&&[TIOOTASelectedPackage()[@"name"] isEqual:@TIO_TEST_TMG]);   // the default at every launch
    assert(TIOOTAAutoUpdateDisabled(@{@"test_ota_firmware_auto_update":@"false"}));assert(TIOOTAAutoUpdateDisabled(@{@"test_ota_firmware_auto_update":@NO}));
    for(id v in @[@"true",@YES,@0,@1,@"unknown",NSNull.null])assert(!TIOOTAAutoUpdateDisabled(@{@"test_ota_firmware_auto_update":v}));assert(!TIOOTAAutoUpdateDisabled(@{}));assert(!TIOOTAAutoUpdateDisabled(@{@"one_ota_firmware_auto_update":@"false",@"two_ota_firmware_auto_update":@"true"}));
    // Per package: which glasses versions let it go on (TIOOTAVersionFits). The TMG build only onto 1.0.7.22 read on this connection, never onto
    // 1.0.6.11; stock onto 1.0.6.11 (with the installer reading) and onto 1.0.7.22 read on this connection (the way back from the TMG build).
    for(int i=0;i<2;i++){assert([pk[i][@"name"] isEqual:@(Wants[i].name)]&&[pk[i][@"otaVersion"] isEqual:Target]);}
    assert([pk[0][@"acceptOsVersions"] isEqual:@[@"Strix OS 1.0.7.22"]]&&[pk[1][@"acceptOsVersions"] isEqual:(@[@"Strix OS 1.0.6.11",@"Strix OS 1.0.7.22"])]);
    assert(TIOOTAVersionFits(pk[0],@"Strix OS 1.0.7.22",YES)&&!TIOOTAVersionFits(pk[0],@"Strix OS 1.0.7.22",NO));
    assert(!TIOOTAVersionFits(pk[0],@"Strix OS 1.0.6.11",YES)&&!TIOOTAVersionFits(pk[0],@"Strix OS 1.0.6.11",NO));
    assert(TIOOTAVersionFits(pk[1],@"Strix OS 1.0.6.11",YES)&&TIOOTAVersionFits(pk[1],@"Strix OS 1.0.6.11",NO));
    assert(TIOOTAVersionFits(pk[1],@"Strix OS 1.0.7.22",YES)&&!TIOOTAVersionFits(pk[1],@"Strix OS 1.0.7.22",NO));
    for(NSString *other in @[@"Strix OS 1.0.5.5",@"Strix OS 1.0.5.12",@"Strix OS 1.0.4.12",@"1.0.5.12",@"Strix OS 1.0.5.6",@"1.0.6.11",@"1.0.7.22",@"Strix OS 1.0.7.2",@"Strix OS 1.0.7.220",@"Strix OS 1.0.8.1",@"strix os 1.0.7.22",@""])
        for(int i=0;i<2;i++)for(int here=0;here<2;here++)assert(!TIOOTAVersionFits(pk[i],other,here));
    for(int i=0;i<2;i++)assert(!TIOOTAVersionFits(pk[i],nil,YES));
    assert(!TIOOTAInstallerCheckNeeded(pk[0],@"Strix OS 1.0.7.22")&&!TIOOTAInstallerCheckNeeded(pk[0],@"Strix OS 1.0.6.11"));
    assert(TIOOTAInstallerCheckNeeded(pk[1],@"Strix OS 1.0.6.11")&&!TIOOTAInstallerCheckNeeded(pk[1],@"Strix OS 1.0.7.22"));
    for(int i=0;i<2;i++)for(NSString *v in @[@"Strix OS 1.0.6.11",@"Strix OS 1.0.7.22"])assert(!TIOOTAAlreadyRuns(pk[i],v));
    // The selection: only the two packages, and a capture refused for a package that is not the selected one.
    NSError *selErr=nil;assert(!TIOOTASelectPackage(2,&selErr)&&selErr&&TIOOTASelectedPackageIndex()==0);
    {TIOOTAFlashGate *g=[TIOOTAFlashGate new];NSError *e=nil;assert(![g prepareDirectory:dirs[1] package:1 device:@"TEST_DEVICE" uptime:10 error:&e]&&e&&[g.status[@"stage"] intValue]==0);}
    for(int i=0;i<2;i++){
        NSUInteger gen=TIOOTASelectionGeneration();NSError *err=nil;assert(TIOOTASelectPackage(i,&err)&&TIOOTASelectedPackageIndex()==(NSUInteger)i&&TIOOTASelectionGeneration()==gen+(i?1:0));
        const Want *w=&Wants[i];NSURL *dir=dirs[i],*previous=dirs[1-i];NSDictionary *package=TIOOTASelectedPackage();assert([package isEqual:pk[i]]);
        assert(TIO_FW_ZIP_BYTES==w->zipBytes&&TIO_FW_AP_BYTES==w->apBytes&&[TIO_FW_AP_MD5 isEqual:@(w->apMD5)]&&TIO_FW_PAYLOAD_SLICES==w->slices&&TIO_FW_PAYLOAD_BYTES==w->bytes);
        // Each folder only under its own package: the other package's files are refused, for the copy and for the capture.
        assert(!TIOCopyExperimentalOTAPayloads(previous,package,nil));
        {TIOOTAFlashGate *g=[TIOOTAFlashGate new];NSError *e=nil;assert(![g prepareDirectory:previous device:@"TEST_DEVICE" uptime:10 error:&e]&&e&&[g.status[@"stage"] intValue]==0);}
        {TIOOTAFlashGate *g=[TIOOTAFlashGate new];NSError *e=nil;assert(![g prepareDirectory:dir package:1-i device:@"TEST_DEVICE" uptime:10 error:&e]&&e);assert([g prepareDirectory:dir package:i device:@"TEST_DEVICE" uptime:10 error:&e]&&[g.status[@"package"] isEqual:@(w->name)]);}
        NSDictionary *files=TIOCopyExperimentalOTAPayloads(dir,package,nil);assert(files.count==20&&files.count==TIO_FW_MEMBER_PINS.count);NSArray *manifest=[NSJSONSerialization JSONObjectWithData:files[@"OtaFileInfo.json"] options:0 error:nil];
        assert(manifest.count==19);BOOL apSeen=NO;
        for(NSDictionary *row in manifest)if([row[@"Name"] isEqual:@"nuttx_ap.bin"]){apSeen=YES;assert([row[@"Md5"] isEqual:@(w->apMD5)]);assert([row[@"Size"] unsignedIntegerValue]==w->apBytes);}
        assert(apSeen);
        NSData *start=F(4,@{@"Mode":@2},nil),*version=F(5,@{@"OtaVersion":Target},nil),*info=F(6,manifest,nil);
        // Closed by default: only the empty reads, idle and this package's ZIP size pass at stage 0.
        TIOOTAFlashGate *g=[TIOOTAFlashGate new];assert(![g allows:start device:@"TEST_DEVICE" uptime:10]);assert(![g allows:info device:@"TEST_DEVICE" uptime:10]);
        assert([g allows:F(1,nil,nil) device:@"TEST_DEVICE" uptime:10]);assert([g allows:F(2,nil,nil) device:@"TEST_DEVICE" uptime:10]);assert([g allows:F(3,@{@"OtaSize":@(w->zipBytes)},nil) device:@"TEST_DEVICE" uptime:10]);
        assert(![g allows:F(3,@{@"OtaSize":@(Wants[1-i].zipBytes)},nil) device:@"TEST_DEVICE" uptime:10]);
        // Regression: the real official failure recovery asks idle with type 11.
        // A blocked Mode 2 start must not prevent this harmless recovery query.
        assert([g.status[@"failure"] length]>0);
        assert([g allows:F(11,nil,nil) device:@"TEST_DEVICE" uptime:10]);
        assert(![g allows:F(11,@{@"Mode":@2},nil) device:@"TEST_DEVICE" uptime:10]);
        assert(![g allows:F(11,nil,[NSData dataWithBytes:"x" length:1]) device:@"TEST_DEVICE" uptime:10]);
        for(NSUInteger t=4;t<256;t++)if(t!=11)assert(![g allows:F(t,nil,nil) device:@"TEST_DEVICE" uptime:10]);
        g=Ready(dir);assert([g allows:F(3,@{@"OtaSize":@(w->zipBytes)},nil) device:@"TEST_DEVICE" uptime:10]&&![g allows:F(3,@{@"OtaSize":@(Wants[1-i].zipBytes)},nil) device:@"TEST_DEVICE" uptime:10]);
        g=Ready(dir);assert(![g allows:start device:@"OTHER_DEVICE" uptime:11]);assert(![g allows:F(4,@{@"Mode":@1},nil) device:@"TEST_DEVICE" uptime:11]);assert([g cancel]);assert(![g allows:start device:@"TEST_DEVICE" uptime:11]);
        g=Ready(dir);assert(![g allows:start device:@"TEST_DEVICE" uptime:910]);assert(![g.status[@"authorized"] boolValue]);
        g=Ready(dir);assert([g allows:start device:@"TEST_DEVICE" uptime:11]);assert(![g cancel]);assert(![g allows:info device:@"TEST_DEVICE" uptime:12]);assert([g.status[@"stage"] intValue]==3);
        g=Ready(dir);assert([g allows:start device:@"TEST_DEVICE" uptime:11]);assert([g allows:version device:@"TEST_DEVICE" uptime:12]);assert([g allows:info device:@"TEST_DEVICE" uptime:13]);
        // Any other target version ends the session: 1.0.6.11 too.
        for(NSString *other in @[@"Strix OS 1.0.5.5",@"Strix OS 1.0.5.12",@"Strix OS 1.0.4.12",@"1.0.5.12",@"Strix OS 1.0.5.6",@"Strix OS 1.0.6.11",@"1.0.6.11",@"Strix OS 1.0.7.22",@"1.0.7.22",@"Strix OS 1.0.7.2",@"Strix OS 1.0.8.1"]){if([other isEqual:Target])continue;
            TIOOTAFlashGate *probe=Ready(dir);assert([probe allows:start device:@"TEST_DEVICE" uptime:11]);assert(![probe allows:F(5,@{@"OtaVersion":other},nil) device:@"TEST_DEVICE" uptime:12]);assert([probe.status[@"stage"] intValue]==3);}
        // After a good start and a wrong target the session stays closed: the right target and the manifest are refused too.
        g=Ready(dir);assert([g allows:start device:@"TEST_DEVICE" uptime:11]);assert(![g allows:F(5,@{@"OtaVersion":@"Strix OS 9.9.9.9"},nil) device:@"TEST_DEVICE" uptime:12]);assert([g.status[@"failure"] length]>0);
        assert(![g allows:version device:@"TEST_DEVICE" uptime:13]);assert(![g allows:info device:@"TEST_DEVICE" uptime:14]);
        // The whole transfer of this package's files.
        g=Ready(dir);assert([g allows:start device:@"TEST_DEVICE" uptime:11]);assert([g allows:version device:@"TEST_DEVICE" uptime:12]);assert([g allows:info device:@"TEST_DEVICE" uptime:13]);
        NSUInteger slices=0,total=0;
        for(NSDictionary *row in manifest){NSString *name=row[@"Name"];NSData *file=files[name];assert(file);for(NSUInteger at=0;at<file.length;at+=51200){NSUInteger size=MIN((NSUInteger)51200,file.length-at);NSData *part=[file subdataWithRange:NSMakeRange(at,size)];assert([g allows:F(7,@{@"Name":name,@"Start":@(at),@"Size":@(size)},part) device:@"TEST_DEVICE" uptime:20]);slices++;total+=size;}}
        assert([g.status[@"validatedSlices"] unsignedIntegerValue]==slices);assert([g.status[@"validatedSliceBytes"] unsignedIntegerValue]==total);
        assert(slices==w->slices&&total==w->bytes);
        for(NSString *name in files){if([name isEqual:@"OtaFileInfo.json"])continue;
            TIOOTAFlashGate *probe=Ready(dir);assert([probe allows:start device:@"TEST_DEVICE" uptime:11]);assert([probe allows:version device:@"TEST_DEVICE" uptime:12]);assert([probe allows:info device:@"TEST_DEVICE" uptime:13]);
            uint8_t byte=((const uint8_t *)[files[name] bytes])[0]^1;
            assert(![probe allows:F(7,@{@"Name":name,@"Start":@0,@"Size":@1},[NSData dataWithBytes:&byte length:1]) device:@"TEST_DEVICE" uptime:14]);
        }
        // The other package's manifest, and its AP and Bluetooth core slices, are refused in this package's session.
        NSArray *previousManifest=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:[previous URLByAppendingPathComponent:@"OtaFileInfo.json"]] options:0 error:nil];assert(previousManifest.count==19&&![previousManifest isEqual:manifest]);
        TIOOTAFlashGate *oldGate=Ready(dir);assert([oldGate allows:start device:@"TEST_DEVICE" uptime:11]);assert([oldGate allows:version device:@"TEST_DEVICE" uptime:12]);assert(![oldGate allows:F(6,previousManifest,nil) device:@"TEST_DEVICE" uptime:13]);
        for(NSString *name in @[@"nuttx_ap.bin",@"nuttx_bth.bin"]){NSData *theirs=[NSData dataWithContentsOfURL:[previous URLByAppendingPathComponent:name]];NSData *mine=files[name];assert(theirs&&![theirs isEqual:mine]);
            NSUInteger at=0;while(at<MIN(theirs.length,mine.length)&&[[theirs subdataWithRange:NSMakeRange(at,MIN((NSUInteger)51200,theirs.length-at))] isEqual:[mine subdataWithRange:NSMakeRange(at,MIN((NSUInteger)51200,mine.length-at))]])at+=51200;
            assert(at<theirs.length);NSUInteger size=MIN((NSUInteger)51200,theirs.length-at);
            TIOOTAFlashGate *probe=Ready(dir);assert([probe allows:start device:@"TEST_DEVICE" uptime:11]&&[probe allows:version device:@"TEST_DEVICE" uptime:12]&&[probe allows:info device:@"TEST_DEVICE" uptime:13]);
            assert(![probe allows:F(7,@{@"Name":name,@"Start":@(at),@"Size":@(size)},[theirs subdataWithRange:NSMakeRange(at,size)]) device:@"TEST_DEVICE" uptime:14]&&[probe.status[@"stage"] intValue]==3);}
        NSData *ap=files[@"nuttx_ap.bin"];NSMutableData *bad=[[ap subdataWithRange:NSMakeRange(0,51200)] mutableCopy];((uint8_t *)bad.mutableBytes)[50]^=1;
        assert(![g allows:F(7,@{@"Name":@"nuttx_ap.bin",@"Start":@0,@"Size":@51200},bad) device:@"TEST_DEVICE" uptime:21]);assert([g.status[@"stage"] intValue]==3);
        assert([g allows:F(11,nil,nil) device:@"TEST_DEVICE" uptime:22]);assert([g.status[@"stage"] intValue]==3);
        // A manifest that names another AP (the old AP MD5, and the other package's) is refused.
        for(NSString *md5 in @[@"9156b9419c3557e9bd72dc61692d0b4b",@(Wants[1-i].apMD5)]){
            g=Ready(dir);assert([g allows:start device:@"TEST_DEVICE" uptime:11]);assert([g allows:version device:@"TEST_DEVICE" uptime:12]);NSMutableArray *old=[manifest mutableCopy];for(NSUInteger k=0;k<old.count;k++){if([old[k][@"Name"] isEqual:@"nuttx_ap.bin"]){NSMutableDictionary *row=[old[k] mutableCopy];row[@"Md5"]=md5;old[k]=row;}}assert(![g allows:F(6,old,nil) device:@"TEST_DEVICE" uptime:13]);}
        for(NSDictionary *badRange in @[@{@"Name":@"../nuttx_ap.bin",@"Start":@0,@"Size":@1},@{@"Name":@"nuttx_ap.bin",@"Start":@(-1),@"Size":@1},@{@"Name":@"nuttx_ap.bin",@"Start":@0,@"Size":@YES},@{@"Name":@"nuttx_ap.bin",@"Start":@(w->apBytes),@"Size":@2}]){
            g=Ready(dir);assert([g allows:start device:@"TEST_DEVICE" uptime:11]);assert([g allows:version device:@"TEST_DEVICE" uptime:12]);assert([g allows:info device:@"TEST_DEVICE" uptime:13]);assert(![g allows:F(7,badRange,[NSData dataWithBytes:"xx" length:2]) device:@"TEST_DEVICE" uptime:14]);
        }
        // One rule broken at a time, all else as it must be: more than 51,200 bytes in one piece, the manifest sent as a file, and a start far
        // behind the file's end. That last one must be refused by its number: comparing its byte would read outside the file.
        NSData *list=files[@"OtaFileInfo.json"];NSArray *odd=@[@[@"nuttx_ap.bin",@0,[ap subdataWithRange:NSMakeRange(0,51201)]],@[@"OtaFileInfo.json",@0,[list subdataWithRange:NSMakeRange(0,1)]],@[@"nuttx_ap.bin",@(UINT32_MAX),[NSData dataWithBytes:"x" length:1]]];
        if(!i)for(NSArray *o in odd){
            g=Ready(dir);assert([g allows:start device:@"TEST_DEVICE" uptime:11]&&[g allows:version device:@"TEST_DEVICE" uptime:12]&&[g allows:info device:@"TEST_DEVICE" uptime:13]&&[g allows:F(7,@{@"Name":@"nuttx_ap.bin",@"Start":@0,@"Size":@51200},[ap subdataWithRange:NSMakeRange(0,51200)]) device:@"TEST_DEVICE" uptime:14]);
            assert(![g allows:F(7,@{@"Name":o[0],@"Start":o[1],@"Size":@([o[2] length])},o[2]) device:@"TEST_DEVICE" uptime:15]&&[g.status[@"stage"] intValue]==3&&[g.status[@"validatedSlices"] intValue]==1);
        }
    }
    // Back to the default.
    {NSError *err=nil;assert(TIOOTASelectPackage(0,&err)&&TIOOTASelectedPackageIndex()==0);}
    NSData *start=F(4,@{@"Mode":@2},nil);
    NSMutableData *dup=[start mutableCopy];V(dup,16);V(dup,4);assert(!TIOOTAFrame(dup));assert(!TIOOTAFrame([NSData dataWithBytes:"\x08\x81\x00\x10\x04" length:5]));
    // No number has more than 32 bits, in field 5 either, whose value nothing else looks at.
    NSMutableData *fits=[start mutableCopy];V(fits,40);NSMutableData *wide=[fits mutableCopy];[fits appendBytes:"\xff\xff\xff\xff\x0f" length:5];[wide appendBytes:"\x80\x80\x80\x80\x10" length:5];assert(TIOOTAFrame(fits)&&!TIOOTAFrame(wide));
    assert(!TIOOTAFlashBuild());assert(!TIOOTAFlashProtected());assert(!TIOOTAFlashAuthorize(nil));
    // The stops on this test binary, which is no host: the host stop always, then a request stop for a feed
    // status that lacks the count or counts one, then a package stop for anything foreign in the folder.
    assert(!TIOOTARayNeoHost()&&!TIOOTAKnownHost());
    // Not RayNeo AI and not a flash build: the guard is not involved at all, as before.
    assert(!TIOOTAFlashBlockCall(@{@"method":@"rayneonet_sendMessage",@"arguments":@{@"businessId":@9,@"deviceId":@"TEST_DEVICE",@"payload":start}}));
    NSString *ota=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];NSURL *otaURL=[NSURL fileURLWithPath:ota];
    NSArray *stops=TIOOTAStopsIn(otaURL,@{@"foreignRequests":@0},NO);assert(stops.count==1&&[stops[0][@"stop"] isEqual:@"host"]&&[stops[0][@"message"] length]);
    stops=TIOOTAStopsIn(otaURL,@{},NO);assert(stops.count==2&&[stops[1][@"stop"] isEqual:@"request"]);
    stops=TIOOTAStopsIn(otaURL,@{@"foreignRequests":@3},YES);assert(stops.count==2&&[stops[1][@"count"] intValue]==3);
    stops=TIOOTAStopsIn(otaURL,(NSDictionary *)@[],YES);assert(stops.count==2&&[stops[1][@"stop"] isEqual:@"request"]);
    assert([NSFileManager.defaultManager createDirectoryAtPath:[ota stringByAppendingPathComponent:@"Strix_OS_1.0.8.1"] withIntermediateDirectories:YES attributes:nil error:nil]);
    stops=TIOOTAStopsIn(otaURL,@{@"foreignRequests":@0},NO);assert(stops.count==2&&[stops[1][@"stop"] isEqual:@"package"]&&[stops[1][@"names"] isEqual:@[@"Strix_OS_1.0.8.1"]]&&[stops[1][@"message"] containsString:@"Strix_OS_1.0.8.1"]);
    assert([[TIOOTAFlashStatus()[@"stops"] valueForKey:@"stop"] isEqual:(@[@"host",@"package"])]&&![TIOOTAFlashStatus()[@"knownHost"] boolValue]);
    NSError *stopError=nil;assert(!TIOOTACheckStops(NO,&stopError)&&stopError.localizedDescription.length);
    // Unreadable folder: a file where the folder should be.
    NSString *notDir=[ota stringByAppendingPathComponent:@"file"];assert([[NSData dataWithBytes:"x" length:1] writeToFile:notDir atomically:NO]);
    stops=TIOOTAStopsIn([NSURL fileURLWithPath:notDir],@{@"foreignRequests":@0},NO);assert(stops.count==2&&[stops[1][@"stop"] isEqual:@"package"]&&[stops[1][@"names"] count]==0);
    [NSFileManager.defaultManager removeItemAtPath:ota error:nil];   // only this test's own temporary folder
    NSLog(@"PASS: " TIO_TEST_TMG " + stock 1.0.7.22, each selected in turn: closed by default, 900s grant, device binding, Mode 2 only, target Strix OS 1.0.7.22 from each entry, version/manifest ordering, all slices of each package (%u / %u), the other package's files, manifest and slices refused; the TMG build accepted on 1.0.7.22 only, stock on 1.0.6.11 and 1.0.7.22; no device IO",Wants[0].slices,Wants[1].slices);
}return 0;}
