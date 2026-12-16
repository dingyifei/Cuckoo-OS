// Full 1.0.37 host (ios1037, C40): OTAHost.h host and route record checks, the twin of OTAHost1021Tests.m.
// argv: <stock 1.0.37 App> <1.0.37 App patched by patch-route.mjs ios1037> [<1.0.21 App patched for ios1021>]
#import "OTAHost.h"
#import "HostCompatibility.h"
#include <assert.h>
static NSString *Tmp;
static void Mutations(NSString *file,NSString *profile){
    NSMutableData *record=[[NSData dataWithContentsOfFile:file] mutableCopy];assert(record);
    for(NSNumber *offset in TIOOTARouteOffsets(profile))for(NSNumber *delta in @[@0,@-12,@-8,@10]){
        NSUInteger i=offset.unsignedIntegerValue+delta.integerValue;((uint8_t *)record.mutableBytes)[i]^=1;
        assert([record writeToFile:Tmp atomically:YES]);assert(!TIOOTARouteFileMatches(Tmp,profile));
        ((uint8_t *)record.mutableBytes)[i]^=1;
    }
    assert([[record subdataWithRange:NSMakeRange(0,[TIOOTARouteOffsets(profile)[0] unsignedIntegerValue])] writeToFile:Tmp atomically:YES]);assert(!TIOOTARouteFileMatches(Tmp,profile));
}
int main(int argc,char **argv){@autoreleasepool{
    assert(argc==3||argc==4);Tmp=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSDictionary *full=@{@"CFBundleIdentifier":@"com.rayneo.venus.pub",@"CFBundleShortVersionString":@"1.0.37",@"CFBundleVersion":@"557",@"TIOHostProfile":@"ios1037"};
    assert(TIOOTA1037HostMatches(full)&&[TIOOTAHostProfile(full) isEqual:@"ios1037"]&&TIOOTAHostMatches(full)&&!TIOOTA1021HostMatches(full));
    // The other full host is not this one, and a marker on the other app version is no host at all.
    NSDictionary *other=@{@"CFBundleIdentifier":@"com.rayneo.venus.pub",@"CFBundleShortVersionString":@"1.0.21",@"CFBundleVersion":@"1",@"TIOHostProfile":@"ios1021"};
    assert(TIOOTA1021HostMatches(other)&&!TIOOTA1037HostMatches(other)&&[TIOOTAHostProfile(other) isEqual:@"ios1021"]);
    NSMutableDictionary *crossed=[other mutableCopy];crossed[@"TIOHostProfile"]=@"ios1037";assert(!TIOOTAHostProfile(crossed));
    for(NSString *key in full){
        NSMutableDictionary *bad=[full mutableCopy];[bad removeObjectForKey:key];assert(!TIOOTAHostProfile(bad));
        bad[key]=@"invalid";assert(!TIOOTAHostProfile(bad));
    }
    for(NSArray *kv in @[@[@"TIOHostProfile",@"ios1021"],@[@"TIOHostProfile",@"ios1037-download"],@[@"TIOHostProfile",@"ios1036"],@[@"TIOHostProfile",@"ios1038"],@[@"TIOHostProfile",@"IOS1037"],@[@"TIOHostProfile",@1037],
            @[@"CFBundleVersion",@"556"],@[@"CFBundleVersion",@"558"],@[@"CFBundleVersion",@"1"],@[@"CFBundleVersion",@557],@[@"CFBundleShortVersionString",@"1.0.21"],@[@"CFBundleShortVersionString",@"1.0.36"],@[@"CFBundleShortVersionString",@"1.0.38"]]){
        NSMutableDictionary *bad=[full mutableCopy];bad[kv[0]]=kv[1];assert(!TIOOTAHostProfile(bad));
    }
    // Features stay off on this host.
    assert(!TIOHostFeatureExpectedUUID(full)&&[TIOHostFullExpectedUUID(full) isEqual:@"539482CD-EB3C-3A17-B4F2-620F527DF8A0"]);
    assert([TIOOTARouteOffsets(@"ios1037") isEqual:(@[@52951584,@43249952])]);
    for(id p in @[@"ios1037-download",@"ios1036",@"ios1038",@"IOS1037",@""])assert(!TIOOTARouteOffsets(p));
    NSString *stock=@(argv[1]),*patched=@(argv[2]);
    assert(!TIOOTARouteFileMatches(stock,@"ios1037")&&!TIOOTARouteFileMatches(stock,@"ios1021"));
    assert(TIOOTARouteFileMatches(patched,@"ios1037")&&!TIOOTARouteFileMatches(patched,@"ios1021")&&!TIOOTARouteFileMatches(patched,@"ios1037-download"));
    if(argc==4){NSString *patched21=@(argv[3]);assert(TIOOTARouteFileMatches(patched21,@"ios1021")&&!TIOOTARouteFileMatches(patched21,@"ios1037"));}
    assert(!TIOOTARouteFileMatches(@"/nonexistent/TurboIO-test",@"ios1037"));
    Mutations(patched,@"ios1037");
    [NSFileManager.defaultManager removeItemAtPath:Tmp error:nil];
    NSLog(@"PASS: 1.0.37 full host marker exact, near misses and the 1.0.21 marker refused; route records at the 1.0.37 offsets only%s",argc==4?"; the patched 1.0.21 App refused":"");
}return 0;}
