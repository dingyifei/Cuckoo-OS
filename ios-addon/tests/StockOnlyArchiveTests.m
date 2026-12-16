// A release that holds RayNeo's own firmware and nothing else (C40, stock 1.0.7.22): its one package, the ZIP and the unpacked folder.
// The form for a TMG build with a stock package beside it is ExperimentalOTATests.m and ExperimentalOTADirectoryTests.m; test.py picks
// by the release's entry. argv: <its ZIP> <its folder> <folder of another firmware> <ZIPs that must be refused>...
#import "ExperimentalOTA.h"
#import "FirmwarePins.h"
#import "TIOLanguage.h"
#include <assert.h>
int main(int argc,const char **argv){@autoreleasepool{
    assert(argc>=5);NSURL *source=[NSURL fileURLWithPath:@(argv[1])],*folder=[NSURL fileURLWithPath:@(argv[2]) isDirectory:YES],*other=[NSURL fileURLWithPath:@(argv[3]) isDirectory:YES];NSError *error=nil;
    // One package, written out by hand so a wrong generated value fails.
    assert(TIOOTAPackageCount()==1);NSDictionary *stock=TIOOTAPackageAt(0);assert(stock&&!TIOOTAPackageAt(1));
    assert([stock[@"name"] isEqual:@"STOCK-1.0.7.22"]&&[stock[@"kind"] isEqual:@"STOCK"]&&[stock[@"resource"] isEqual:@"TurboStockFirmware.zip"]);
    assert([stock[@"zipBytes"] intValue]==10720077&&[stock[@"zipSHA256"] isEqual:@"2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b"]);
    assert([stock[@"acceptOsVersions"] isEqual:@[@"Strix OS 1.0.6.11"]]&&[TIO_FW_OTA_VERSION isEqual:@"Strix OS 1.0.7.22"]&&[TIO_FW_OTA_FOLDER isEqual:@"Strix_OS_1.0.7.22"]);
    // The install takes its target from the package's entry, not from TIO_FW_OTA_VERSION above, so the entry is checked too.
    assert([stock[@"otaVersion"] isEqual:@"Strix OS 1.0.7.22"]);
    NSString *name=[NSString stringWithFormat:TIOText(@"ota.package.stockName"),@"1.0.7.22"];assert([TIOOTAPackageDisplayName(stock) isEqual:name]&&[TIOOTAChangedPayloads(stock) isEqual:@[]]);
    // The ZIP: accepted with nothing changed in it; every other ZIP, no data, one changed byte and no package are refused.
    NSData *data=[NSData dataWithContentsOfURL:source];assert(data);NSDictionary *ok=TIOCheckExperimentalOTA(data,stock,&error);assert(ok&&!error);
    assert([ok[@"candidate"] isEqual:name]&&[ok[@"package"] isEqual:@"STOCK-1.0.7.22"]&&[ok[@"changedPayloads"] isEqual:@[]]&&[ok[@"unchangedPayloadCount"] intValue]==19);
    assert([ok[@"integrityPassed"] boolValue]&&![ok[@"sent"] boolValue]&&![ok[@"officialDispatchConnected"] boolValue]);
    for(int i=4;i<argc;i++){NSData *wrong=[NSData dataWithContentsOfFile:@(argv[i])];assert(wrong.length>1000000&&!TIOCheckExperimentalOTA(wrong,stock,&error)&&[error.localizedDescription containsString:name]);}
    NSMutableData *bad=[data mutableCopy];((uint8_t *)bad.mutableBytes)[100]^=1;assert(!TIOCheckExperimentalOTA(bad,stock,&error));
    assert(!TIOCheckExperimentalOTA([NSData data],stock,&error)&&!TIOCheckExperimentalOTA(data,nil,&error));
    // Into the store under its own name, and never over a file that stands there with other bytes.
    NSFileManager *fm=NSFileManager.defaultManager;NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[@"tio-stock-only-" stringByAppendingString:NSUUID.UUID.UUIDString]] isDirectory:YES];
    assert([fm createDirectoryAtURL:root withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions:@0700} error:nil]);NSURL *store=[root URLByAppendingPathComponent:@"store" isDirectory:YES];
    for(int i=4;i<argc;i++)assert(!TIOImportExperimentalOTA([NSURL fileURLWithPath:@(argv[i])],store,stock,&error)&&![fm fileExistsAtPath:store.path]);
    error=nil;assert(TIOImportExperimentalOTA(source,store,stock,&error)&&!error);
    NSURL *saved=[store URLByAppendingPathComponent:@"2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b.zip"];assert([[NSData dataWithContentsOfURL:saved] isEqual:data]&&TIOReadExperimentalOTA(saved,stock,&error));
    assert([bad writeToURL:saved atomically:NO]&&!TIOImportExperimentalOTA(source,store,stock,&error)&&[[NSData dataWithContentsOfURL:saved] isEqual:bad]);
    // RayNeo's download folder: this ZIP counts as the release's own under any name; another firmware's ZIP is foreign, also a TMG one.
    NSURL *ota=[root URLByAppendingPathComponent:@"ota" isDirectory:YES];assert([fm createDirectoryAtURL:ota withIntermediateDirectories:NO attributes:nil error:nil]);
    assert([data writeToURL:[ota URLByAppendingPathComponent:@"fota_1765432100000.bin"] atomically:NO]&&[data writeToURL:[ota URLByAppendingPathComponent:@"Strix_OS_1.0.7.22.zip"] atomically:NO]);
    assert([TIOOTAForeignPackagesIn(ota,NO,nil) isEqual:@[]]&&[TIOOTAForeignPackagesIn(ota,YES,nil) isEqual:@[]]&&[TIOOTAFolderFacts(ota,YES)[@"unexpected"] count]==0);
    for(int i=4;i<argc;i++){NSString *n=[NSString stringWithFormat:@"other-%d.zip",i];NSURL *at=[ota URLByAppendingPathComponent:n];assert([fm copyItemAtURL:[NSURL fileURLWithPath:@(argv[i])] toURL:at error:nil]);
        assert([TIOOTAForeignPackagesIn(ota,NO,nil) isEqual:@[n]]&&[TIOOTAForeignPackagesIn(ota,YES,nil) isEqual:@[n]]&&[TIOOTAFolderFacts(ota,YES)[@"unexpected"] isEqual:@[n]]);assert([fm removeItemAtURL:at error:nil]);}
    // The unpacked folder: all 19 files and the manifest; another firmware's folder, a changed, missing or linked file are refused.
    error=nil;NSDictionary *good=TIOCheckOfficialOTADirectory(folder,stock,&error);assert(good&&!error&&[good[@"checkedMembers"] intValue]==20&&[good[@"candidate"] isEqual:name]&&[good[@"package"] isEqual:@"STOCK-1.0.7.22"]);
    assert(![good[@"flashAuthorized"] boolValue]&&![good[@"transferSessionBound"] boolValue]);
    assert([fm fileExistsAtPath:other.path]&&!TIOCheckOfficialOTADirectory(other,stock,&error)&&[error.localizedDescription containsString:name]);
    for(int scenario=0;scenario<3;scenario++){
        NSURL *copy=[root URLByAppendingPathComponent:[NSString stringWithFormat:@"case-%d",scenario] isDirectory:YES];assert([fm copyItemAtURL:folder toURL:copy error:nil]&&TIOCheckOfficialOTADirectory(copy,stock,nil));
        NSURL *target=[copy URLByAppendingPathComponent:@"nuttx_ota.bin"];NSMutableData *bytes=[[NSData dataWithContentsOfURL:target] mutableCopy];
        if(scenario==0){((uint8_t *)bytes.mutableBytes)[10]^=1;assert([bytes writeToURL:target atomically:NO]);}else assert([fm removeItemAtURL:target error:nil]);
        if(scenario==2)assert([fm createSymbolicLinkAtURL:target withDestinationURL:[folder URLByAppendingPathComponent:@"nuttx_ota.bin"] error:nil]);
        assert(!TIOCheckOfficialOTADirectory(copy,stock,&error));}
    assert([fm removeItemAtURL:root error:nil]);   // only this test's own temporary folder
    NSLog(@"PASS: stock-only release: one package, RayNeo's own 1.0.7.22; %d other ZIPs refused, changed ZIP and folder refused; no device IO",argc-4);
}return 0;}
