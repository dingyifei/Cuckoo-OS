#import "ExperimentalOTA.h"
#import "FirmwarePins.h"
#import "TIOLanguage.h"
#include <assert.h>
int main(int argc,const char **argv){@autoreleasepool{
    assert(argc==3);NSURL *source=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];NSError *error=nil;
    // The release's packages: the TMG build first (the default), then the stock package of its base.
    assert(TIOOTAPackageCount()==2);NSDictionary *tmg=TIOOTAPackageAt(0),*stock=TIOOTAPackageAt(1);assert(tmg&&stock&&!TIOOTAPackageAt(2));
    assert([tmg[@"kind"] isEqual:@"TMG"]&&[stock[@"kind"] isEqual:@"STOCK"]&&[stock[@"name"] isEqual:[@"STOCK-" stringByAppendingString:TIO_FW_BASE]]);
    NSString *stockName=[NSString stringWithFormat:TIOText(@"ota.package.stockName"),TIO_FW_BASE];
    assert([TIOOTAPackageDisplayName(stock) isEqual:stockName]&&[TIOOTAPackageDisplayName(tmg) isEqual:tmg[@"name"]]);
    assert([tmg[@"resource"] isEqual:@"TurboWeReadCandidate.zip"]&&[stock[@"resource"] isEqual:@"TurboStockFirmware.zip"]);
    assert(!TIOCheckExperimentalOTA([NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]],nil,&error));
    // argv[2] is the stock ZIP of the base: refused as the TMG package, accepted as the stock package only.
    NSData *stockData=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]];assert(stockData);
    assert(!TIOCheckExperimentalOTA(stockData,tmg,nil));
    error=nil;NSDictionary *stockOK=TIOCheckExperimentalOTA(stockData,stock,&error);assert(stockOK&&!error);
    assert([stockOK[@"candidate"] isEqual:stockName]&&[stockOK[@"changedPayloads"] isEqual:@[]]&&[stockOK[@"package"] isEqual:stock[@"name"]]);
    NSData *data=[NSData dataWithContentsOfURL:source];assert(data);
    assert(!TIOCheckExperimentalOTA(data,stock,&error));
    error=nil;NSDictionary *ok=TIOCheckExperimentalOTA(data,tmg,&error);assert(ok&&!error);
    // The summary is the pins' difference from the stock package (C39: TMG26 changes the AP and the Bluetooth core).
    {NSMutableArray *diff=[NSMutableArray array];NSDictionary *tp=tmg[@"memberPins"],*sp=stock[@"memberPins"];
     for(NSString *n in [tp.allKeys sortedArrayUsingSelector:@selector(compare:)])if(![n isEqual:@"OtaFileInfo.json"]&&![tp[n] isEqual:sp[n]])[diff addObject:n];
     assert([diff containsObject:@"nuttx_ap.bin"]&&[ok[@"changedPayloads"] isEqual:diff]&&[TIOOTAChangedPayloads(tmg) isEqual:diff]&&[TIOOTAChangedPayloads(stock) isEqual:@[]]);
     assert([ok[@"unchangedPayloadCount"] unsignedIntegerValue]==tp.count-1-diff.count&&[stockOK[@"unchangedPayloadCount"] unsignedIntegerValue]==sp.count-1);
     if([tmg[@"name"] isEqual:@"TMG26"])assert([diff isEqual:(@[@"nuttx_ap.bin",@"nuttx_bth.bin"])]&&[ok[@"unchangedPayloadCount"] unsignedIntegerValue]==14);}assert([ok[@"integrityPassed"] boolValue]);assert(![ok[@"sent"] boolValue]);assert(![ok[@"officialDispatchConnected"] boolValue]);NSString *identity=[@"Cuckoo OS " stringByAppendingString:tmg[@"name"]];assert([ok[@"candidate"] isEqual:identity]);
    assert(!TIOCheckExperimentalOTA([NSData data],tmg,&error));assert([error.localizedDescription containsString:tmg[@"name"]]);
    assert(!TIOCheckExperimentalOTA([NSData data],stock,&error));assert([error.localizedDescription containsString:TIOOTAPackageDisplayName(stock)]);
    NSMutableData *bad=[data mutableCopy];((uint8_t *)bad.mutableBytes)[100]^=1;assert(!TIOCheckExperimentalOTA(bad,tmg,&error));
    NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[@"tio-ota-tests-" stringByAppendingString:NSUUID.UUID.UUIDString]] isDirectory:YES];
    NSFileManager *fm=NSFileManager.defaultManager;assert([fm createDirectoryAtURL:root withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions:@0700} error:nil]);
    NSURL *badFile=[root URLByAppendingPathComponent:@"invalid.zip"],*store=[root URLByAppendingPathComponent:@"store" isDirectory:YES];
    assert([bad writeToURL:badFile atomically:NO]);assert(!TIOImportExperimentalOTA(badFile,store,tmg,&error));assert(![fm fileExistsAtPath:store.path]);
    error=nil;assert(TIOImportExperimentalOTA(source,store,tmg,&error));assert(!error);
    NSURL *saved=[store URLByAppendingPathComponent:TIOOTAPackageArchiveName(tmg)];assert([TIOOTAPackageArchiveName(tmg) isEqual:[tmg[@"zipSHA256"] stringByAppendingString:@".zip"]]);assert([[NSData dataWithContentsOfURL:saved] isEqual:data]);
    assert(TIOReadExperimentalOTA(saved,tmg,&error));assert(!TIOReadExperimentalOTA(saved,stock,nil));
    NSDate *mtime=[fm attributesOfItemAtPath:saved.path error:nil][NSFileModificationDate];
    assert(TIOImportExperimentalOTA(source,store,tmg,&error));assert([[fm attributesOfItemAtPath:saved.path error:nil][NSFileModificationDate] isEqual:mtime]);
    // The stock package goes into its own file beside the TMG one; the TMG ZIP is never accepted as the stock package.
    NSURL *stockSource=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[2]]];
    assert(!TIOImportExperimentalOTA(source,store,stock,nil));error=nil;assert(TIOImportExperimentalOTA(stockSource,store,stock,&error)&&!error);
    NSURL *stockSaved=[store URLByAppendingPathComponent:TIOOTAPackageArchiveName(stock)];assert([[NSData dataWithContentsOfURL:stockSaved] isEqual:stockData]&&[[NSData dataWithContentsOfURL:saved] isEqual:data]);
    assert([bad writeToURL:saved atomically:NO]);assert(!TIOImportExperimentalOTA(source,store,tmg,&error));assert([[NSData dataWithContentsOfURL:saved] isEqual:bad]);
    // C40 stop 1: the release's own ZIPs are accounted for by their bytes under any name (RayNeo's app names the saved
    // ZIP after the download address; that name on 1.0.37 is not known), before and after the download. The same size
    // with one byte changed is foreign after the download, and before it too unless it has the release ZIP's name.
    NSURL *ota=[root URLByAppendingPathComponent:@"ota" isDirectory:YES];assert([fm createDirectoryAtURL:ota withIntermediateDirectories:NO attributes:nil error:nil]);
    NSString *releaseZip=[TIOOTAReleaseFolder() stringByAppendingString:@".zip"];
    assert([data writeToURL:[ota URLByAppendingPathComponent:@"fota_1765432100000.bin"] atomically:NO]&&[stockData writeToURL:[ota URLByAppendingPathComponent:releaseZip] atomically:NO]);
    assert([TIOOTAForeignPackagesIn(ota,NO,nil) isEqual:@[]]&&[TIOOTAForeignPackagesIn(ota,YES,nil) isEqual:@[]]);
    assert([bad writeToURL:[ota URLByAppendingPathComponent:releaseZip] atomically:NO]);
    assert([TIOOTAForeignPackagesIn(ota,NO,nil) isEqual:@[]]&&[TIOOTAForeignPackagesIn(ota,YES,nil) isEqual:@[releaseZip]]);
    assert([bad writeToURL:[ota URLByAppendingPathComponent:@"other.zip"] atomically:NO]);
    assert([TIOOTAForeignPackagesIn(ota,NO,nil) isEqual:@[@"other.zip"]]);
    assert(!TIOOTAForeignPackagesIn([NSURL URLWithString:@"https://127.0.0.1/ota"],NO,&error)&&error);
    assert([TIOOTAForeignPackagesIn([root URLByAppendingPathComponent:@"missing"],YES,nil) isEqual:@[]]);
    // The same look as facts: the same names are unexpected, every entry has its size, and only the log's names are masked.
    NSURL *facts=[root URLByAppendingPathComponent:@"facts" isDirectory:YES],*own=[facts URLByAppendingPathComponent:TIOOTAReleaseFolder() isDirectory:YES];
    assert([fm createDirectoryAtURL:own withIntermediateDirectories:YES attributes:nil error:nil]&&[fm createDirectoryAtURL:[facts URLByAppendingPathComponent:@"Strix_OS_1.0.5.12"] withIntermediateDirectories:NO attributes:nil error:nil]);
    assert([data writeToURL:[facts URLByAppendingPathComponent:@"fota_1765432100000.bin"] atomically:NO]);
    NSData *five=[@"12345" dataUsingEncoding:NSUTF8StringEncoding];
    for(NSString *name in @[@"AB12CD34-9f3e77.txt",@"deadbeef.zip",@"someone@example.com.zip",@"left over.zip"])assert([five writeToURL:[facts URLByAppendingPathComponent:name] atomically:NO]);
    assert([five writeToURL:[own URLByAppendingPathComponent:@"extra.bin"] atomically:NO]&&[five writeToURL:[[facts URLByAppendingPathComponent:@"Strix_OS_1.0.5.12"] URLByAppendingPathComponent:@"secret.bin"] atomically:NO]);
    for(NSNumber *after in @[@NO,@YES]){
        NSDictionary *f=TIOOTAFolderFacts(facts,after.boolValue);NSArray *foreign=TIOOTAForeignPackagesIn(facts,after.boolValue,nil);
        assert([f[@"readable"] isEqual:@YES]&&[f[@"afterDownload"] isEqual:after]&&[f[@"unexpected"] isEqual:foreign]&&foreign.count==(after.boolValue?5:4));
        NSMutableDictionary *by=[NSMutableDictionary new];NSUInteger wrong=0;for(NSDictionary *e in f[@"entries"]){by[e[@"entry"]]=e;if(![e[@"expected"] boolValue])wrong++;}
        assert([f[@"entries"] count]==8&&wrong==foreign.count);
        assert([by[@"fota_<id>.bin"] isEqual:(@{@"entry":@"fota_<id>.bin",@"kind":@"file",@"bytes":@(data.length),@"expected":@YES})]);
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
    // Deletes only this test's UUID-named temporary directory.
    assert([fm removeItemAtURL:root error:nil]);
    NSLog(@"PASS: two packages (TMG default, stock second), each ZIP only under its own package, pinned candidate, invalid rejection, isolated copy, idempotence, corrupt existing copy preserved; no device IO");
}return 0;}
