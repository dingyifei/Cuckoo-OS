// A release with a TMG build first and RayNeo's stock firmware of its base second, both on 1.0.7.22: both ZIPs, both unpacked
// folders and the download folder.
// argv: <TMG ZIP> <stock ZIP> <TMG folder> <stock folder> <the release's base stock ZIP>.
#import "ExperimentalOTA.h"
#import "FirmwarePins.h"
#import "TIOLanguage.h"
#import <CommonCrypto/CommonDigest.h>
#include <assert.h>
#include <signal.h>
#include <sys/resource.h>
// test.py gives the release's name and its TMG build's label from releases.json (TIO_TEST_RELEASE, TIO_TEST_TMG). What its
// entry must say is worked out in main from the ZIP and the folders given; stock's is written out by hand. So a wrong generated value fails.
typedef struct {const char *name,*kind,*resource,*sha;int bytes,unchanged;} Want;
static Want Wants[2]={
    {TIO_TEST_TMG,"TMG","TurboWeReadCandidate.zip","",0,0},
    {"STOCK-1.0.7.22","STOCK","TurboStockFirmware.zip","2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b",10720077,19}};
static NSString *SHA256(NSData *d){uint8_t x[CC_SHA256_DIGEST_LENGTH];CC_SHA256(d.bytes,(CC_LONG)d.length,x);NSMutableString *s=[NSMutableString new];for(unsigned i=0;i<sizeof(x);i++)[s appendFormat:@"%02x",x[i]];return s;}
int main(int argc,const char **argv){@autoreleasepool{
    assert(argc==6);NSError *error=nil;NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *sources[2]={[NSURL fileURLWithPath:@(argv[1])],[NSURL fileURLWithPath:@(argv[2])]};
    NSURL *folders[2]={[NSURL fileURLWithPath:@(argv[3]) isDirectory:YES],[NSURL fileURLWithPath:@(argv[4]) isDirectory:YES]};
    NSData *zips[2]={[NSData dataWithContentsOfURL:sources[0]],[NSData dataWithContentsOfURL:sources[1]]};assert(zips[0]&&zips[1]);
    // The TMG build's entry, from its files: the ZIP's size and SHA-256, and the payloads that are not stock's byte for byte.
    static char sha[65];strlcpy(sha,SHA256(zips[0]).UTF8String,sizeof sha);Wants[0].sha=sha;Wants[0].bytes=(int)zips[0].length;NSMutableArray *changed=[NSMutableArray array];
    for(NSString *n in [[fm contentsOfDirectoryAtPath:folders[1].path error:nil] sortedArrayUsingSelector:@selector(compare:)])
        if(![n isEqual:@"OtaFileInfo.json"]){NSData *stockFile=[NSData dataWithContentsOfURL:[folders[1] URLByAppendingPathComponent:n]];assert(stockFile);if(![stockFile isEqual:[NSData dataWithContentsOfURL:[folders[0] URLByAppendingPathComponent:n]]])[changed addObject:n];}
    Wants[0].unchanged=19-(int)changed.count;
    // The release: two packages, the TMG build first (the default), stock 1.0.7.22 second; one target and one folder for the release.
    assert(TIOOTAPackageCount()==2&&!TIOOTAPackageAt(2));NSDictionary *pk[2]={TIOOTAPackageAt(0),TIOOTAPackageAt(1)};assert(pk[0]&&pk[1]);
    assert([TIOOTARelease() isEqual:@TIO_TEST_RELEASE]&&[TIO_FW_BASE isEqual:@"1.0.7.22"]&&[TIOOTAReleaseFolder() isEqual:@"Strix_OS_1.0.7.22"]&&[TIOOTAReleaseHosts() isEqual:@[@"1037-full"]]);
    assert([TIO_FW_OTA_VERSION isEqual:@"Strix OS 1.0.7.22"]&&[TIO_FW_OTA_FOLDER isEqual:@"Strix_OS_1.0.7.22"]&&[TIO_FW_FEED_VERSION_NAME isEqual:@"0100070022"]&&TIO_FW_FEED_VERSION_CODE==100070022);
    // The target version stands in each package's entry (the install takes it from there), with the versions each accepts:
    // The TMG build only glasses on 1.0.7.22, stock both 1.0.6.11 (the step to 1.0.7.22) and 1.0.7.22 (the way back from the TMG build).
    NSString *stockName=[NSString stringWithFormat:TIOText(@"ota.package.stockName"),@"1.0.7.22"];NSString *names[2]={[NSString stringWithFormat:TIOText(@"firmware.known"),@TIO_TEST_TMG],stockName};
    for(int i=0;i<2;i++){NSDictionary *p=pk[i];const Want *w=&Wants[i];
        assert([p[@"name"] isEqual:@(w->name)]&&[p[@"kind"] isEqual:@(w->kind)]&&[p[@"resource"] isEqual:@(w->resource)]);
        assert([p[@"zipBytes"] intValue]==w->bytes&&[p[@"zipSHA256"] isEqual:@(w->sha)]&&zips[i].length==(NSUInteger)w->bytes);
        assert([p[@"otaVersion"] isEqual:@"Strix OS 1.0.7.22"]);
        assert([p[@"memberPins"] count]==20&&[p[@"memberPins"][@"OtaFileInfo.json"] isKindOfClass:NSArray.class]);
        assert([TIOOTAPackageDisplayName(p) isEqual:names[i]]&&[TIOOTAPackageArchiveName(p) isEqual:[@(w->sha) stringByAppendingString:@".zip"]]);}
    assert([pk[0][@"acceptOsVersions"] isEqual:@[@"Strix OS 1.0.7.22"]]&&[pk[0][@"acceptQueryCodes"] isEqual:@[@"01.00.07.0022"]]&&[pk[0][@"acceptVersionsText"] isEqual:@"1.0.7.22"]);
    assert([pk[1][@"acceptOsVersions"] isEqual:(@[@"Strix OS 1.0.6.11",@"Strix OS 1.0.7.22"])]&&[pk[1][@"acceptQueryCodes"] isEqual:(@[@"01.00.06.0011",@"01.00.07.0022"])]);
    // The TMG build changes the AP and the Bluetooth core against stock 1.0.7.22; the stock package changes nothing.
    assert([changed isEqual:(@[@"nuttx_ap.bin",@"nuttx_bth.bin"])]&&[TIOOTAChangedPayloads(pk[0]) isEqual:changed]&&[TIOOTAChangedPayloads(pk[1]) isEqual:@[]]);
    {NSDictionary *tp=pk[0][@"memberPins"],*sp=pk[1][@"memberPins"];NSMutableArray *diff=[NSMutableArray array];assert([[NSSet setWithArray:tp.allKeys] isEqual:[NSSet setWithArray:sp.allKeys]]);
     for(NSString *n in [tp.allKeys sortedArrayUsingSelector:@selector(compare:)])if(![n isEqual:@"OtaFileInfo.json"]&&![tp[n] isEqual:sp[n]])[diff addObject:n];
     assert([diff isEqual:TIOOTAChangedPayloads(pk[0])]);}
    // Each ZIP passes under its own entry only: size, SHA-256 and member pins; the summary names the package and the payloads it changes.
    NSDictionary *oks[2];
    for(int i=0;i<2;i++){error=nil;NSDictionary *ok=TIOCheckExperimentalOTA(zips[i],pk[i],&error);assert(ok&&!error);oks[i]=ok;
        assert([ok[@"package"] isEqual:pk[i][@"name"]]&&[ok[@"changedPayloads"] isEqual:TIOOTAChangedPayloads(pk[i])]&&[ok[@"unchangedPayloadCount"] intValue]==Wants[i].unchanged);
        assert([ok[@"integrityPassed"] boolValue]&&![ok[@"sent"] boolValue]&&![ok[@"officialDispatchConnected"] boolValue]);
        // Not interchangeable: the other package's ZIP under this entry is refused, with this package's name in the message.
        error=nil;assert(!TIOCheckExperimentalOTA(zips[1-i],pk[i],&error)&&[error.localizedDescription containsString:names[i]]);
        // One changed byte, a cut ZIP, no data and no package are refused.
        NSMutableData *bad=[zips[i] mutableCopy];((uint8_t *)bad.mutableBytes)[100]^=1;assert(!TIOCheckExperimentalOTA(bad,pk[i],&error));
        bad=[zips[i] mutableCopy];((uint8_t *)bad.mutableBytes)[bad.length/2]^=0x40;assert(!TIOCheckExperimentalOTA(bad,pk[i],&error));
        assert(!TIOCheckExperimentalOTA([zips[i] subdataWithRange:NSMakeRange(0,zips[i].length-1)],pk[i],&error));
        assert(!TIOCheckExperimentalOTA([NSData data],pk[i],&error)&&[error.localizedDescription containsString:names[i]]);
        assert(!TIOCheckExperimentalOTA(zips[i],nil,&error));}
    assert([oks[0][@"candidate"] isEqual:@"Cuckoo OS " TIO_TEST_TMG]&&[oks[1][@"candidate"] isEqual:stockName]);
    // argv[5], the release's base stock ZIP, is stock 1.0.7.22 itself: the stock package, never the TMG build.
    {NSData *base=[NSData dataWithContentsOfFile:@(argv[5])];assert([base isEqual:zips[1]]&&TIOCheckExperimentalOTA(base,pk[1],nil)&&!TIOCheckExperimentalOTA(base,pk[0],nil));}
    // The store: each package's ZIP under its own name, beside the other; never the other package's ZIP, the same copy kept, a bad one replaced by the exact bytes and by nothing else.
    NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[@"tio-tmg1722-" stringByAppendingString:NSUUID.UUID.UUIDString]] isDirectory:YES];
    assert([fm createDirectoryAtURL:root withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions:@0700} error:nil]);
    NSURL *store=[root URLByAppendingPathComponent:@"store" isDirectory:YES],*badFile=[root URLByAppendingPathComponent:@"invalid.zip"];
    {NSMutableData *bad=[zips[0] mutableCopy];((uint8_t *)bad.mutableBytes)[100]^=1;assert([bad writeToURL:badFile atomically:NO]);}
    for(int i=0;i<2;i++){assert(!TIOImportExperimentalOTA(badFile,store,pk[i],&error)&&!TIOImportExperimentalOTA(sources[1-i],store,pk[i],&error));assert(![fm fileExistsAtPath:store.path]);}
    NSURL *saved[2];NSData *five=[@"12345" dataUsingEncoding:NSUTF8StringEncoding];
    for(int i=0;i<2;i++){error=nil;assert(TIOImportExperimentalOTA(sources[i],store,pk[i],&error)&&!error);saved[i]=[store URLByAppendingPathComponent:TIOOTAPackageArchiveName(pk[i])];
        assert([[NSData dataWithContentsOfURL:saved[i]] isEqual:zips[i]]&&TIOReadExperimentalOTA(saved[i],pk[i],&error)&&!TIOReadExperimentalOTA(saved[i],pk[1-i],nil));}
    assert([[NSData dataWithContentsOfURL:saved[0]] isEqual:zips[0]]&&[[NSData dataWithContentsOfURL:saved[1]] isEqual:zips[1]]);
    for(int i=0;i<2;i++){NSDate *mtime=[fm attributesOfItemAtPath:saved[i].path error:nil][NSFileModificationDate];
        assert(TIOImportExperimentalOTA(sources[i],store,pk[i],&error)&&[[fm attributesOfItemAtPath:saved[i].path error:nil][NSFileModificationDate] isEqual:mtime]);
        // What stands under the package's name but is not the package (a changed byte, a copy cut off, an empty file, one too long, the other
        // package) stays as it is for every bad source, itself included, and gives way to the exact package.
        NSMutableData *bad=[zips[i] mutableCopy];((uint8_t *)bad.mutableBytes)[100]^=1;NSMutableData *longer=[zips[i] mutableCopy];[longer appendData:[NSData dataWithBytes:"x" length:1]];
        for(NSData *wrong in @[bad,[zips[i] subdataWithRange:NSMakeRange(0,zips[i].length/3)],[NSData data],longer,zips[1-i]]){
            assert([wrong writeToURL:saved[i] atomically:NO]);
            for(NSURL *source in @[badFile,sources[1-i],saved[i],[root URLByAppendingPathComponent:@"none.zip"]]){error=nil;assert(!TIOImportExperimentalOTA(source,store,pk[i],&error)&&error&&[[NSData dataWithContentsOfURL:saved[i]] isEqual:wrong]);}
            error=nil;assert(TIOImportExperimentalOTA(sources[i],store,pk[i],&error)&&!error&&[[NSData dataWithContentsOfURL:saved[i]] isEqual:zips[i]]);
            assert([[fm attributesOfItemAtPath:saved[i].path error:nil][NSFilePosixPermissions] intValue]==0600&&[[NSData dataWithContentsOfURL:saved[1-i]] isEqual:zips[1-i]]);
            // The firmware page's look: the stored copy, and when that is bad the one in the app.
            assert([wrong writeToURL:saved[i] atomically:NO]);
            error=nil;assert(!TIOStoredExperimentalOTA(store,nil,pk[i],&error)&&error&&!TIOStoredExperimentalOTA(store,badFile,pk[i],nil)&&!TIOStoredExperimentalOTA(store,sources[1-i],pk[i],nil)&&[[NSData dataWithContentsOfURL:saved[i]] isEqual:wrong]);
            error=nil;assert(TIOStoredExperimentalOTA(store,sources[i],pk[i],&error)&&!error&&[[NSData dataWithContentsOfURL:saved[i]] isEqual:zips[i]]);
            assert(TIOStoredExperimentalOTA(store,badFile,pk[i],&error)&&!error);}   // a good stored copy needs no other
        // A write that ends in the middle (here at a file size limit, as on a full phone) leaves no part of the package under its name, and
        // a bad copy as it was; with room again the import goes through.
        struct rlimit was;assert(!getrlimit(RLIMIT_FSIZE,&was));struct rlimit little={1000000,was.rlim_max};signal(SIGXFSZ,SIG_IGN);
        for(int there=0;there<2;there++){assert([fm removeItemAtURL:saved[i] error:nil]&&(!there||[five writeToURL:saved[i] atomically:NO]));
            assert(!setrlimit(RLIMIT_FSIZE,&little));error=nil;NSDictionary *cut=TIOImportExperimentalOTA(sources[i],store,pk[i],&error);assert(!setrlimit(RLIMIT_FSIZE,&was));
            assert(!cut&&error&&(there?[[NSData dataWithContentsOfURL:saved[i]] isEqual:five]:![fm fileExistsAtPath:saved[i].path])&&[fm contentsOfDirectoryAtPath:store.path error:nil].count==(NSUInteger)(1+there));
            error=nil;assert(TIOStoredExperimentalOTA(store,sources[i],pk[i],&error)&&!error&&[[NSData dataWithContentsOfURL:saved[i]] isEqual:zips[i]]);}
        assert([fm removeItemAtURL:saved[i] error:nil]);error=nil;assert(!TIOStoredExperimentalOTA(store,nil,pk[i],&error)&&!error&&![fm fileExistsAtPath:saved[i].path]);
        assert(TIOImportExperimentalOTA(sources[i],store,pk[i],&error));}
    // The unpacked folders: each passes under its own entry with all 20 members; the other package's folder, a changed, missing or linked
    // member, and a member of the other package put in its place are refused.
    for(int i=0;i<2;i++){error=nil;NSDictionary *good=TIOCheckOfficialOTADirectory(folders[i],pk[i],&error);
        assert(good&&!error&&[good[@"checkedMembers"] intValue]==20&&[good[@"candidate"] isEqual:oks[i][@"candidate"]]&&[good[@"package"] isEqual:pk[i][@"name"]]);
        assert(![good[@"flashAuthorized"] boolValue]&&![good[@"transferSessionBound"] boolValue]);
        assert(!TIOCheckOfficialOTADirectory(folders[1-i],pk[i],&error)&&[error.localizedDescription containsString:names[i]]);
        for(int scenario=0;scenario<4;scenario++){
            NSURL *copy=[root URLByAppendingPathComponent:[NSString stringWithFormat:@"case-%d-%d",i,scenario] isDirectory:YES];assert([fm copyItemAtURL:folders[i] toURL:copy error:nil]&&TIOCheckOfficialOTADirectory(copy,pk[i],nil));
            NSURL *target=[copy URLByAppendingPathComponent:scenario==3?@"nuttx_bth.bin":@"nuttx_ota.bin"];NSMutableData *bytes=[[NSData dataWithContentsOfURL:target] mutableCopy];
            if(scenario==0){((uint8_t *)bytes.mutableBytes)[10]^=1;assert([bytes writeToURL:target atomically:NO]);}else assert([fm removeItemAtURL:target error:nil]);
            if(scenario==2)assert([fm createSymbolicLinkAtURL:target withDestinationURL:[folders[i] URLByAppendingPathComponent:@"nuttx_ota.bin"] error:nil]);
            if(scenario==3)assert([fm copyItemAtURL:[folders[1-i] URLByAppendingPathComponent:@"nuttx_bth.bin"] toURL:target error:nil]);
            assert(!TIOCheckOfficialOTADirectory(copy,pk[i],&error));}}
    // RayNeo's download folder (the package stop): both packages' ZIPs are the release's own under any name, before and after the download. The same
    // size with one byte changed is foreign after the download, and before it too unless it has the release ZIP's name.
    NSURL *ota=[root URLByAppendingPathComponent:@"ota" isDirectory:YES];assert([fm createDirectoryAtURL:ota withIntermediateDirectories:NO attributes:nil error:nil]);
    NSString *releaseZip=@"Strix_OS_1.0.7.22.zip";NSMutableData *bad=[zips[0] mutableCopy];((uint8_t *)bad.mutableBytes)[100]^=1;
    for(int i=0;i<2;i++){
        assert([zips[i] writeToURL:[ota URLByAppendingPathComponent:@"fota_1765432100000.bin"] atomically:NO]&&[zips[1-i] writeToURL:[ota URLByAppendingPathComponent:releaseZip] atomically:NO]);
        assert([TIOOTAForeignPackagesIn(ota,NO,nil) isEqual:@[]]&&[TIOOTAForeignPackagesIn(ota,YES,nil) isEqual:@[]]&&[TIOOTAFolderFacts(ota,YES)[@"unexpected"] count]==0);}
    assert([bad writeToURL:[ota URLByAppendingPathComponent:releaseZip] atomically:NO]);
    assert([TIOOTAForeignPackagesIn(ota,NO,nil) isEqual:@[]]&&[TIOOTAForeignPackagesIn(ota,YES,nil) isEqual:@[releaseZip]]);
    assert([bad writeToURL:[ota URLByAppendingPathComponent:@"other.zip"] atomically:NO]);
    assert([TIOOTAForeignPackagesIn(ota,NO,nil) isEqual:@[@"other.zip"]]);
    assert(!TIOOTAForeignPackagesIn([NSURL URLWithString:@"https://127.0.0.1/ota"],NO,&error)&&error);
    assert([TIOOTAForeignPackagesIn([root URLByAppendingPathComponent:@"missing"],YES,nil) isEqual:@[]]);
    // The release folder after the download: either package's unpacked files are pinned members; a changed one is foreign, and before the
    // download the folder is not read. A folder of a newer version is foreign, an older one is a leftover.
    for(int i=0;i<2;i++){NSURL *dl=[root URLByAppendingPathComponent:[NSString stringWithFormat:@"dl-%d",i] isDirectory:YES],*own=[dl URLByAppendingPathComponent:@"Strix_OS_1.0.7.22" isDirectory:YES];
        assert([fm createDirectoryAtURL:dl withIntermediateDirectories:NO attributes:nil error:nil]&&[fm copyItemAtURL:folders[i] toURL:own error:nil]&&[zips[i] writeToURL:[dl URLByAppendingPathComponent:releaseZip] atomically:NO]);
        assert([TIOOTAForeignPackagesIn(dl,YES,nil) isEqual:@[]]&&[TIOOTAForeignPackagesIn(dl,NO,nil) isEqual:@[]]);
        NSURL *ap=[own URLByAppendingPathComponent:@"nuttx_ap.bin"];NSMutableData *b=[[NSData dataWithContentsOfURL:ap] mutableCopy];((uint8_t *)b.mutableBytes)[10]^=1;assert([b writeToURL:ap atomically:NO]);
        assert([TIOOTAForeignPackagesIn(dl,YES,nil) isEqual:@[@"Strix_OS_1.0.7.22/nuttx_ap.bin"]]&&[TIOOTAForeignPackagesIn(dl,NO,nil) isEqual:@[]]);
        assert([fm createDirectoryAtURL:[dl URLByAppendingPathComponent:@"Strix_OS_1.0.6.11"] withIntermediateDirectories:NO attributes:nil error:nil]&&[fm createDirectoryAtURL:[dl URLByAppendingPathComponent:@"Strix_OS_1.0.8.1"] withIntermediateDirectories:NO attributes:nil error:nil]);
        assert([TIOOTAForeignPackagesIn(dl,NO,nil) isEqual:@[@"Strix_OS_1.0.8.1"]]);}
    // The same look as facts: the same names are unexpected, every entry has its size, and only the log's names are masked.
    NSURL *facts=[root URLByAppendingPathComponent:@"facts" isDirectory:YES],*own=[facts URLByAppendingPathComponent:TIOOTAReleaseFolder() isDirectory:YES];
    assert([fm createDirectoryAtURL:own withIntermediateDirectories:YES attributes:nil error:nil]&&[fm createDirectoryAtURL:[facts URLByAppendingPathComponent:@"Strix_OS_1.0.5.12"] withIntermediateDirectories:NO attributes:nil error:nil]);
    assert([zips[0] writeToURL:[facts URLByAppendingPathComponent:@"fota_1765432100000.bin"] atomically:NO]);
    for(NSString *name in @[@"AB12CD34-9f3e77.txt",@"deadbeef.zip",@"someone@example.com.zip",@"left over.zip"])assert([five writeToURL:[facts URLByAppendingPathComponent:name] atomically:NO]);
    assert([five writeToURL:[own URLByAppendingPathComponent:@"extra.bin"] atomically:NO]&&[five writeToURL:[[facts URLByAppendingPathComponent:@"Strix_OS_1.0.5.12"] URLByAppendingPathComponent:@"secret.bin"] atomically:NO]);
    for(NSNumber *after in @[@NO,@YES]){
        NSDictionary *f=TIOOTAFolderFacts(facts,after.boolValue);NSArray *foreign=TIOOTAForeignPackagesIn(facts,after.boolValue,nil);
        assert([f[@"readable"] isEqual:@YES]&&[f[@"afterDownload"] isEqual:after]&&[f[@"unexpected"] isEqual:foreign]&&foreign.count==(after.boolValue?5:4));
        NSMutableDictionary *by=[NSMutableDictionary new];NSUInteger wrong=0;for(NSDictionary *e in f[@"entries"]){by[e[@"entry"]]=e;if(![e[@"expected"] boolValue])wrong++;}
        assert([f[@"entries"] count]==8&&wrong==foreign.count);
        assert([by[@"fota_<id>.bin"] isEqual:(@{@"entry":@"fota_<id>.bin",@"kind":@"file",@"bytes":@(zips[0].length),@"expected":@YES})]);
        assert([by[@"Strix_OS_1.0.5.12"] isEqual:(@{@"entry":@"Strix_OS_1.0.5.12",@"kind":@"folder",@"expected":@YES})]&&[by[TIOOTAReleaseFolder()][@"expected"] isEqual:@YES]);
        assert([by[@"left over.zip"] isEqual:(@{@"entry":@"left over.zip",@"kind":@"file",@"bytes":@5,@"expected":@NO})]&&by[@"<id>-<id>.txt"]&&by[@"<id>.zip"]&&by[@"<id>"]);
        assert([by[[TIOOTAReleaseFolder() stringByAppendingString:@"/extra.bin"]][@"expected"] isEqual:@(!after.boolValue)]);
        NSString *all=[f[@"entries"] description];for(NSString *no in @[@"AB12",@"9f3e",@"deadbeef",@"someone",@"1765432100000",@"secret",root.path])assert(![all containsString:no]);
    }
    NSDictionary *none=TIOOTAFolderFacts([root URLByAppendingPathComponent:@"missing"],YES);assert([none[@"readable"] isEqual:@YES]&&![none[@"entries"] count]&&![none[@"unexpected"] count]);
    assert([TIOOTAFolderFacts(badFile,NO)[@"readable"] isEqual:@NO]);
    // More than 64 entries: one stop, without reading them.
    NSURL *many=[root URLByAppendingPathComponent:@"many" isDirectory:YES];assert([fm createDirectoryAtURL:many withIntermediateDirectories:NO attributes:nil error:nil]);
    for(int i=0;i<65;i++){NSString *name=[NSString stringWithFormat:@"Strix_OS_1.0.5.%d",i];assert([fm createDirectoryAtURL:[many URLByAppendingPathComponent:name] withIntermediateDirectories:NO attributes:nil error:nil]);}
    assert([TIOOTAForeignPackagesIn(many,NO,nil) count]==1);
    for(NSDictionary *e in TIOOTAFolderFacts(many,NO)[@"entries"])assert([e[@"expected"] isEqual:@NO]);
    assert([fm removeItemAtURL:root error:nil]);   // only this test's own temporary folder
    NSLog(@"PASS: " TIO_TEST_TMG " + stock 1.0.7.22: each package's target, folder and versions in its own entry, each ZIP and folder only under its own package, changed bytes and members refused, isolated store copies, download folder; no device IO");
}return 0;}
