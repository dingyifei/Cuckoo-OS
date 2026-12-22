#import "HostCompatibility.h"
#include <assert.h>
int main(void){@autoreleasepool{
    struct {struct mach_header_64 h;struct uuid_command c;} image={0};
    image.h.magic=MH_MAGIC_64;image.h.filetype=MH_EXECUTE;image.h.ncmds=1;image.h.sizeofcmds=sizeof(image.c);image.c.cmd=LC_UUID;image.c.cmdsize=sizeof(image.c);
    // 1.0.37/557: download-only without its own marker; the full profile "ios1037" only with the exact marker on the exact image.
    NSString *const U37=@"539482CD-EB3C-3A17-B4F2-620F527DF8A0";
    NSDictionary *n=@{@"CFBundleIdentifier":@"com.rayneo.venus.pub",@"CFBundleShortVersionString":@"1.0.37",@"CFBundleVersion":@"557"};
    assert([TIOHostDownloadOnlyUUID(n) isEqual:U37]);
    for(NSArray *pair in @[@[@"1.0.37",@"556"],@[@"1.0.37",@"558"],@[@"1.0.36",@"557"],@[@"1.0.38",@"557"],@[@"1.0.37",@""],@[@"1.0.21",@"1"]])assert(!TIOHostDownloadOnlyUUID(@{@"CFBundleShortVersionString":pair[0],@"CFBundleVersion":pair[1]}));
    assert(!TIOHostDownloadOnlyUUID(@{}));assert(!TIOHostProfileFor(NULL,n));assert(!TIOHostProfileFor(NULL,@{}));
    [[[NSUUID alloc]initWithUUIDString:U37] getUUIDBytes:image.c.uuid];
    assert(TIOHostDownloadOnlyImageMatches((const void *)&image,n));
    assert([TIOHostProfileFor((const void *)&image,n) isEqual:@"ios1037-download"]);assert(!TIOHostFullImageMatches((const void *)&image,n));
    // The image checks: one UUID bit, a bad command size or a dylib header all fail.
    image.c.uuid[0]^=1;assert(!TIOHostDownloadOnlyImageMatches((const void *)&image,n));assert(!TIOHostProfileFor((const void *)&image,n));image.c.uuid[0]^=1;
    image.c.cmdsize=8;assert(!TIOHostDownloadOnlyImageMatches((const void *)&image,n));image.c.cmdsize=sizeof(image.c);
    image.h.filetype=MH_DYLIB;assert(!TIOHostProfileFor((const void *)&image,n));image.h.filetype=MH_EXECUTE;
    NSMutableDictionary *other=[n mutableCopy];other[@"CFBundleIdentifier"]=@"example.other";
    assert(!TIOHostDownloadOnlyImageMatches((const void *)&image,other));assert(!TIOHostProfileFor((const void *)&image,other));
    other=[n mutableCopy];other[@"CFBundleVersion"]=@"558";assert(!TIOHostProfileFor((const void *)&image,other));
    // A missing or unknown marker is the download-only profile, the retired profile names included.
    for(id marker in @[@"ios1021",@"ios1021-download",@"ios1011",@"ios1011-download",@"ios1037-download",@"IOS1037",@"ios1037 ",@"ios1037-full",@"",@"ios107",@1037,@[@"ios1037"],NSNull.null]){
        NSMutableDictionary *m=[n mutableCopy];m[@"TIOHostProfile"]=marker;
        assert([TIOHostProfileFor((const void *)&image,m) isEqual:@"ios1037-download"]);assert(!TIOHostFullImageMatches((const void *)&image,m));assert(!TIOHostFullExpectedUUID(m));
    }
    NSMutableDictionary *marked=[n mutableCopy];marked[@"TIOHostProfile"]=@"ios1037";
    assert([TIOHostProfileFor((const void *)&image,marked) isEqual:@"ios1037"]);assert(TIOHostFullImageMatches((const void *)&image,marked));
    assert([TIOHostFullExpectedUUID(marked) isEqual:U37]);
    assert([TIOHostFullMarkerProfile(marked) isEqual:@"ios1037"]&&!TIOHostFullMarkerProfile(n));
    // The marker widens nothing else: another bundle, build, version or image stays out.
    NSMutableDictionary *wrong=[marked mutableCopy];wrong[@"CFBundleIdentifier"]=@"example.other";
    assert(!TIOHostProfileFor((const void *)&image,wrong));assert(!TIOHostFullImageMatches((const void *)&image,wrong));
    for(NSArray *kv in @[@[@"CFBundleVersion",@"556"],@[@"CFBundleVersion",@"558"],@[@"CFBundleShortVersionString",@"1.0.21"],@[@"CFBundleShortVersionString",@"1.0.38"]]){
        wrong=[marked mutableCopy];wrong[kv[0]]=kv[1];assert(!TIOHostFullImageMatches((const void *)&image,wrong));assert(!TIOHostProfileFor((const void *)&image,wrong));
        assert(!TIOHostFullMarkerProfile(wrong));   // on its own too, before any image is compared
    }
    image.c.uuid[15]^=1;assert(!TIOHostProfileFor((const void *)&image,marked));assert(!TIOHostFullImageMatches((const void *)&image,marked));image.c.uuid[15]^=1;
    // Older RayNeo AI releases (their own version, build and Runner UUID) fail
    // closed: no profile, no full features, no download-only guard, with or without any marker.
    NSArray *older=@[@[@"1.0.2",@"67",@"EEEA85E5-4114-313C-B651-73C90A6B5D3C"],@[@"1.0.4",@"195",@"261C8E78-F955-3D7D-85F7-13B9082972CF"],
        @[@"1.0.5",@"201",@"748FD301-DA60-3095-A244-9BD0558FACA5"],@[@"1.0.6",@"218",@"98A03B57-E816-3BA1-9778-E55FABE8D762"],
        @[@"1.0.7",@"230",@"410DEFDB-F937-39EA-ACF2-F616ABFF9D0B"],@[@"1.0.11",@"259",@"22724C97-2EF9-388D-8E6A-6E051855A555"],
        @[@"1.0.21",@"1",@"74DA0780-DCF0-384F-9E84-1AC12F56CDF5"]];
    for(NSArray *host in older){
        [[[NSUUID alloc]initWithUUIDString:host[2]] getUUIDBytes:image.c.uuid];
        for(id marker in @[NSNull.null,@"ios1037",@"ios1037-download",@"ios1021",@"ios1021-download",@"ios1011",@"ios1011-download",@"ios107"]){
            NSMutableDictionary *info=[@{@"CFBundleIdentifier":@"com.rayneo.venus.pub",@"CFBundleShortVersionString":host[0],@"CFBundleVersion":host[1]} mutableCopy];
            if(marker!=NSNull.null)info[@"TIOHostProfile"]=marker;
            assert(!TIOHostProfileFor((const void *)&image,info));assert(!TIOHostFullImageMatches((const void *)&image,info));
            assert(!TIOHostDownloadOnlyImageMatches((const void *)&image,info));assert(!TIOHostFullExpectedUUID(info));assert(!TIOHostDownloadOnlyUUID(info));
        }
    }
    // Every combination of image, bundle, version, build and marker: only 1.0.37/557 on its own image has a profile, and only the
    // exact marker makes it the full one.
    NSUInteger full=0,cases=0;
    for(NSString *uuid in @[U37,@"539482CD-EB3C-3A17-B4F2-620F527DF8A1",@"74DA0780-DCF0-384F-9E84-1AC12F56CDF5",@"22724C97-2EF9-388D-8E6A-6E051855A555"])
    for(id bundle in @[@"com.rayneo.venus.pub",@"example.other",NSNull.null])
    for(NSString *version in @[@"1.0.21",@"1.0.37",@"1.0.36",@"1.0.38",@"1.0.22",@""])
    for(id build in @[@"1",@1,@"557",@557,@"556",@"558",@"2",@""])
    for(id marker in @[NSNull.null,@"ios1021",[@"ios1021" mutableCopy],@"ios1037",[@"ios1037" mutableCopy],@"ios1021-download",@"ios1037-download",@"IOS1037",@"ios1037 ",@" ios1037",
            @"ios1037-full",@"ios1036",@"ios1038",@"ios103",@"",@1037,@[@"ios1037"]]){
        [[[NSUUID alloc]initWithUUIDString:uuid] getUUIDBytes:image.c.uuid];const void *h=&image;
        NSMutableDictionary *i=[@{@"CFBundleShortVersionString":version,@"CFBundleVersion":build} mutableCopy];
        if(bundle!=NSNull.null)i[@"CFBundleIdentifier"]=bundle;
        if(marker!=NSNull.null)i[@"TIOHostProfile"]=marker;
        BOOL info37=[bundle isEqual:@"com.rayneo.venus.pub"]&&[version isEqual:@"1.0.37"]&&[[build description] isEqual:@"557"],is37=info37&&[uuid isEqual:U37],m37=[marker isEqual:@"ios1037"];
        NSString *want=is37?(m37?@"ios1037":@"ios1037-download"):nil,*got=TIOHostProfileFor(h,i);
        assert(want?[got isEqual:want]:!got);
        assert(TIOHostProfileIsDownloadOnly(got)==(is37&&!m37));
        assert(TIOHostFullImageMatches(h,i)==(is37&&m37));
        NSString *uuidOf=TIOHostFullExpectedUUID(i);assert(info37&&m37?[uuidOf isEqual:U37]:!uuidOf);
        full+=is37&&m37;cases++;
    }
    // Both spellings of the build (string, number) and of the marker (constant, mutable) reach the full host.
    assert(full==4&&cases==4*3*6*8*17);
    for(id other in @[@1,@"ios1037",@"ios1021",@"ios1021-download"])assert(!TIOHostProfileIsDownloadOnly(other));
    assert(!TIOHostProfileIsDownloadOnly(nil));
    // A build that is not the RayNeo app (the UI preview, the Mac tests) has no host profile either.
    [[[NSUUID alloc]initWithUUIDString:U37] getUUIDBytes:image.c.uuid];
    NSDictionary *preview=@{@"CFBundleIdentifier":@"example.preview",@"CFBundleShortVersionString":@"1.0",@"CFBundleVersion":@"1"};
    assert(!TIOHostProfileFor((const void *)&image,preview));assert(!TIOHostFullImageMatches((const void *)&image,preview));
    puts("PASS host version/build/UUID guards; 1.0.37/557 download-only profile exact; the full profile only on its exact marker and image; older releases and other apps match nothing");
}}
