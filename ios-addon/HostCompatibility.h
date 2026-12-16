#import <Foundation/Foundation.h>
#import <mach-o/loader.h>
#import <mach-o/dyld.h>
#include <string.h>

// The two known hosts: RayNeo AI 1.0.21/1 and 1.0.37/557. One image serves two profiles, told
// apart only by the packager's Info.plist marker TIOHostProfile (both IPAs share the Runner UUID):
//   "ios1021"           the full 1.0.21 build: features on, every TMG transfer frame through the flash gate;
//   "ios1037"           the full 1.0.37 build: features off (TIOHostFeatureImageMatches is 1.0.21 only). It has no
//                       flash gate yet, so TIOOTADownloadOnlyHost (ExperimentalOTAFlash.m) holds it as download-only;
//   anything else, missing included: "ios1021-download" or "ios1037-download", the refusing download-only guard.
// On a download-only profile the addon installs only the rayneonet channel hook,
// which carries the OTA transfer guard. Exact version, build and UUID; no ranges.
// Any other app version, older RayNeo AI releases included, matches nothing here: no
// profile, no features, no flashing (the packager refuses to build for it as well).
static inline NSString *TIOHostDownloadOnlyUUID(NSDictionary *info) {
    NSString *version=info[@"CFBundleShortVersionString"];
    NSString *build=[info[@"CFBundleVersion"] description];
    if([version isEqual:@"1.0.21"]&&[build isEqual:@"1"])return @"74DA0780-DCF0-384F-9E84-1AC12F56CDF5";
    if([version isEqual:@"1.0.37"]&&[build isEqual:@"557"])return @"539482CD-EB3C-3A17-B4F2-620F527DF8A0";
    return nil;
}
static inline BOOL TIOHostIs1021(NSDictionary *info) {
    return [info[@"CFBundleShortVersionString"] isEqual:@"1.0.21"]&&[[info[@"CFBundleVersion"] description] isEqual:@"1"];
}
static inline BOOL TIOHostIs1037(NSDictionary *info) {
    return [info[@"CFBundleShortVersionString"] isEqual:@"1.0.37"]&&[[info[@"CFBundleVersion"] description] isEqual:@"557"];
}
static inline BOOL TIOHostImageUUIDIs(const struct mach_header *h,NSString *expected) {
    if(!expected||!h||h->magic!=MH_MAGIC_64||h->filetype!=MH_EXECUTE||h->ncmds>1024||h->sizeofcmds>1024*1024)return NO;
    const uint8_t *p=(const uint8_t *)h+sizeof(struct mach_header_64),*end=p+h->sizeofcmds;
    for(uint32_t i=0;i<h->ncmds;i++){
        if((size_t)(end-p)<sizeof(struct load_command))return NO;
        const struct load_command *c=(const void *)p;
        if(c->cmdsize<sizeof(*c)||c->cmdsize%8||c->cmdsize>(size_t)(end-p))return NO;
        if(c->cmd==LC_UUID){if(c->cmdsize!=sizeof(struct uuid_command))return NO;return [[[[NSUUID alloc]initWithUUIDBytes:((const struct uuid_command *)c)->uuid] UUIDString] isEqual:expected];}
        p+=c->cmdsize;
    }
    return NO;
}
// The packager's marker for the full 1.0.21 profile (C20). Only this exact string selects it.
#define TIO_HOST_PROFILE_1021_FULL @"ios1021"
static inline BOOL TIOHost1021FullMarker(NSDictionary *info) {
    return [info[@"TIOHostProfile"] isKindOfClass:NSString.class]&&[info[@"TIOHostProfile"] isEqualToString:TIO_HOST_PROFILE_1021_FULL];
}
// The packager's marker for the full 1.0.37 profile (C40). Only this exact string selects it.
#define TIO_HOST_PROFILE_1037_FULL @"ios1037"
static inline BOOL TIOHost1037FullMarker(NSDictionary *info) {
    return [info[@"TIOHostProfile"] isKindOfClass:NSString.class]&&[info[@"TIOHostProfile"] isEqualToString:TIO_HOST_PROFILE_1037_FULL];
}
// "ios1021" for its marker on 1.0.21/1, "ios1037" for its marker on 1.0.37/557, else nil: a marker never selects the
// other app version. (The image UUID is checked by the callers.)
static inline NSString *TIOHostFullMarkerProfile(NSDictionary *info) {
    if(TIOHost1021FullMarker(info)&&TIOHostIs1021(info))return TIO_HOST_PROFILE_1021_FULL;
    if(TIOHost1037FullMarker(info)&&TIOHostIs1037(info))return TIO_HOST_PROFILE_1037_FULL;
    return nil;
}
// The host's UUID, only with its full-profile marker. This and TIOHostFullImageMatches serve the OTA feed and the
// flash authorization only. Features never ask them: they ask TIOHostFeatureImageMatches below.
static inline NSString *TIOHostFullExpectedUUID(NSDictionary *info) {
    return [info[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"]&&TIOHostFullMarkerProfile(info)?TIOHostDownloadOnlyUUID(info):nil;
}
static inline BOOL TIOHostFullImageMatches(const struct mach_header *h,NSDictionary *info) {
    return TIOHostImageUUIDIs(h,TIOHostFullExpectedUUID(info));
}
// Features (voice, to-do, captions, the tray, Always-On audio, the subtitle template) run on the full 1.0.21/1 host
// only. Written without TIOHostFullMarkerProfile on purpose, so a new full host never turns them on by itself.
static inline NSString *TIOHostFeatureExpectedUUID(NSDictionary *info) {
    return [info[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"]&&TIOHost1021FullMarker(info)&&TIOHostIs1021(info)?TIOHostDownloadOnlyUUID(info):nil;
}
static inline BOOL TIOHostFeatureImageMatches(const struct mach_header *h,NSDictionary *info) {
    return TIOHostImageUUIDIs(h,TIOHostFeatureExpectedUUID(info));
}
static inline BOOL TIOHostDownloadOnlyImageMatches(const struct mach_header *h,NSDictionary *info) {
    return [info[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"]&&TIOHostImageUUIDIs(h,TIOHostDownloadOnlyUUID(info));
}
// The download-only runtime profiles: a known image without its own full-profile marker. The packager
// writes the 1.0.21 string as the Info.plist marker; other modules ask TIOHostProfileIsDownloadOnly. The C15-era
// spelling "ios1011-download" is retired: as a marker it is just another non-full marker (download-only).
#define TIO_HOST_PROFILE_DOWNLOAD_ONLY @"ios1021-download"
#define TIO_HOST_PROFILE_1037_DOWNLOAD_ONLY @"ios1037-download"
static inline BOOL TIOHostProfileIsDownloadOnly(id profile) {
    return [profile isEqual:TIO_HOST_PROFILE_DOWNLOAD_ONLY]||[profile isEqual:TIO_HOST_PROFILE_1037_DOWNLOAD_ONLY];
}
// The download-only profile's name for this app version.
static inline NSString *TIOHostDownloadOnlyProfile(NSDictionary *info) {
    return TIOHostIs1037(info)?TIO_HOST_PROFILE_1037_DOWNLOAD_ONLY:TIO_HOST_PROFILE_DOWNLOAD_ONLY;
}
// For a known image: "ios1021" or "ios1037" with its own full-profile marker, its download-only profile otherwise
// (missing or unknown marker); nil for anything else (an unknown app or version, older RayNeo AI
// releases included, or a build that is not the RayNeo app, such as a preview).
static inline NSString *TIOHostProfileFor(const struct mach_header *h,NSDictionary *info) {
    if(![info[@"CFBundleIdentifier"] isEqual:@"com.rayneo.venus.pub"])return nil;
    if(TIOHostDownloadOnlyImageMatches(h,info))return TIOHostFullMarkerProfile(info)?:TIOHostDownloadOnlyProfile(info);
    return nil;
}
// Header of the running process's main executable (the image whose path is the
// main bundle's executable), looked up once; NULL when not found.
static inline const struct mach_header *TIOHostMainImage(void) {
    static const struct mach_header *image;static dispatch_once_t once;
    dispatch_once(&once,^{
        const char *executable=NSBundle.mainBundle.executablePath.fileSystemRepresentation;
        for(uint32_t i=0;i<_dyld_image_count();i++){const char *name=_dyld_get_image_name(i);if(name&&executable&&strcmp(name,executable)==0){image=_dyld_get_image_header(i);break;}}
    });
    return image;
}
// Whether our features are on for the running host: YES on the full 1.0.21/1 build (marker and image), NO on 1.0.37 with or
// without its marker, on every download-only build and on anything else. The same answer as TIOHostFeatureImageMatches for
// this process. Defined in Addon.m; a host test or preview without Addon.m defines its own.
FOUNDATION_EXPORT BOOL TIOHostFeaturesOn(void);
// Profile of the running host's main executable image; nil when unknown. Defined in Addon.m.
FOUNDATION_EXPORT NSString *TIOHostProfile(void);
// YES only on the download-only host when the rayneonet transport hook that
// applies the (flag-independent) OTA refusal is installed and recorded ready.
// Defined in Addon.m on top of TIODownloadOnlyGuardActiveFor (DownloadOnlySafety.h).
// The UI must show a loud warning when the profile is download-only and this is NO.
FOUNDATION_EXPORT BOOL TIOHostDownloadOnlyGuardActive(void);
