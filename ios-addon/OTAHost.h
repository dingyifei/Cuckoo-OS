#import <Foundation/Foundation.h>

// The exact full hosts: RayNeo AI 1.0.21/1 and 1.0.37/557, each with the packager's own TIOHostProfile marker.
// On both, the two update addresses are patched and the local update server answers them. Matching this does NOT
// allow a transfer by itself: TIOOTAFlashAuthorize also checks the pinned main image (TIOHostFullImageMatches) and
// the other conditions; see ExperimentalOTAFlash.m.
static inline BOOL TIOOTA1021HostMatches(NSDictionary *info) {
    return [info[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"] &&
        [info[@"CFBundleShortVersionString"] isEqual:@"1.0.21"] &&
        [info[@"CFBundleVersion"] isEqual:@"1"] &&
        [info[@"TIOHostProfile"] isEqual:@"ios1021"];
}
static inline BOOL TIOOTA1037HostMatches(NSDictionary *info) {
    return [info[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"] &&
        [info[@"CFBundleShortVersionString"] isEqual:@"1.0.37"] &&
        [info[@"CFBundleVersion"] isEqual:@"557"] &&
        [info[@"TIOHostProfile"] isEqual:@"ios1037"];
}
// "ios1021", "ios1037" or nil.
static inline NSString *TIOOTAHostProfile(NSDictionary *info) {
    return TIOOTA1021HostMatches(info)?@"ios1021":TIOOTA1037HostMatches(info)?@"ios1037":nil;
}
static inline BOOL TIOOTAHostMatches(NSDictionary *info) {return TIOOTAHostProfile(info)!=nil;}
// The running full host as releases.json names it (package.mjs RELEASE_HOST_NAMES, turbo-package.sh --host); nil for any other app.
static inline NSString *TIOOTAReleaseHostName(NSDictionary *info) {
    return TIOOTA1021HostMatches(info)?@"1021-full":TIOOTA1037HostMatches(info)?@"1037-full":nil;
}

// The two patched Dart string records of the host's App.framework/App: the replacement
// strings and cached hashes, at the host's offsets. patch-route.mjs ROUTE_PROFILES holds the same table.
static inline NSArray<NSNumber *> *TIOOTARouteOffsets(NSString *profile) {
    if([profile isEqual:@"ios1021"])return @[@46796656,@37435136];
    if([profile isEqual:@"ios1037"])return @[@52951584,@43249952];
    return nil;
}
static inline BOOL TIOOTARouteFileMatches(NSString *file,NSString *profile) {
    NSArray *offsets=TIOOTARouteOffsets(profile);if(!offsets)return NO;
    NSFileHandle *handle=[NSFileHandle fileHandleForReadingAtPath:file];BOOL ok=handle!=nil;
    @try {
        NSArray *strings=@[@"http://127.0.0.1:18794/g/xxxxxxxA78p2M",@"http://127.0.0.1:18794/g/xxxxxxxxxxCCXhB"];
        NSArray *hashes=@[@352684455,@555237387];
        for(NSUInteger i=0;i<offsets.count&&ok;i++) {
            NSData *expected=[strings[i] dataUsingEncoding:NSASCIIStringEncoding];
            [handle seekToFileOffset:[offsets[i] unsignedLongLongValue]-12];
            NSData *record=[handle readDataOfLength:12+expected.length];
            if(record.length!=12+expected.length){ok=NO;break;}
            uint32_t hash;uint64_t length;memcpy(&hash,record.bytes,4);memcpy(&length,(const uint8_t *)record.bytes+4,8);
            ok=hash==[hashes[i] unsignedIntValue]&&length==expected.length*2&&
                !memcmp((const uint8_t *)record.bytes+12,expected.bytes,expected.length);
        }
    }@catch(NSException *e){(void)e;ok=NO;}@finally{[handle closeFile];}
    return ok;
}
