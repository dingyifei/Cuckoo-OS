#import <Foundation/Foundation.h>
// Separate opt-in build. PREPARE-02 cannot enable this gate.
NSDictionary *TIOOTAFrame(NSData *data);
BOOL TIOOTAAutoUpdateDisabled(NSDictionary *preferences);
@interface TIOOTAFlashGate:NSObject
// Stage 0 to 1. Captures the package selected at this moment (TIOOTASelectedPackage): its members read from the
// folder against its member pins, its manifest, its ZIP size (type 3) and its OtaVersion (type 5). From stage 1 on,
// every frame is compared with that capture only.
- (BOOL)prepareDirectory:(NSURL *)directory device:(NSString *)device uptime:(NSTimeInterval)now error:(NSError **)error;
// The same, refused unless the package at index is still the selected one at the moment of the capture.
- (BOOL)prepareDirectory:(NSURL *)directory package:(NSUInteger)index device:(NSString *)device uptime:(NSTimeInterval)now error:(NSError **)error;
- (BOOL)allows:(NSData *)payload device:(NSString *)device uptime:(NSTimeInterval)now;
- (NSDictionary *)status;
- (BOOL)cancel;
@end
BOOL TIOOTAFlashBuild(void);
NSUInteger TIOOTAScopedSenderCount(void);
BOOL TIOOTAFlashProtected(void);
BOOL TIOOTAFlashBlockCall(id call);
// Download-only host (1.0.37/557 without its full-profile marker): TIOOTAFlashBlockCall delegates to
// TIOOTADownloadOnlyBlockCall there, whatever TIO_* flags the build has.
FOUNDATION_EXPORT NSString *const TIOOTADownloadOnlyGuardMarker;
BOOL TIOOTADownloadOnlyHost(void);
BOOL TIOOTADownloadOnlyBlockCall(id call);
BOOL TIOOTAFileCallBlocked(NSString *method, BOOL scopedImage, NSUInteger stage);
// YES only for the stock teleprompter's rayneonet_sendFile: exactly
// {deviceId, filePath, taskId}, filePath a regular file of 1 byte to 1 MiB (not a
// ZIP) at <container>/Library/Application Support/user_<digits>/teleprompter/<UUID>
// or <container>/Documents/user_<digits>/teleprompter/<UUID> with no symlink,
// taskId that UUID, and OTA stage 0. Flag-independent; the full and the download-only profile use it.
// On app 1.0.37/557 only, also the cleaned copy that app makes of a script, below Library/Application Support and not
// below Documents: <UUID>.venus1-cache/<UUID> in the same teleprompter folder, both the taskId. Every other condition is the same.
// Also: no ZIP end-of-central-directory signature in the last 65557 bytes, deviceId
// at most 256 characters, at most 20 digits after user_, plain Foundation objects only.
BOOL TIOStockTeleprompterSendAllowed(NSString *method, id args, NSUInteger otaStage);
// The same check against an explicit container (tests); the app uses NSHomeDirectory().
BOOL TIOStockTeleprompterSendAllowedIn(NSString *container, NSString *method, id args, NSUInteger otaStage);
// The checked snapshot of args (a fresh immutable dictionary of fresh strings,
// read once from plain Foundation objects) when allowed, otherwise nil. Never throws.
NSDictionary *TIOStockTeleprompterSendSnapshotIn(NSString *container, NSString *method, id args, NSUInteger otaStage);
// A new FlutterMethodCall from the literal method name and that snapshot, or nil.
id TIOStockTeleprompterForwardCall(NSDictionary *snapshot);
// TIOOTAFlashBlockCall, and when the call passes as the stock teleprompter send,
// *teleprompterArgs (if given) receives the snapshot the hook must forward instead
// of the caller's arguments; it is nil for every other call.
BOOL TIOOTAFlashBlockCallSnapshot(id call, NSDictionary *_Nullable *_Nullable teleprompterArgs);
// Dry-run bookkeeping after a refusal: records the refused business-9 frame's shape for
// TIOOTAFlashStatus (refusedFrames, lastRefusedFrame). Never changes a verdict; never throws.
void TIOOTAFlashNoteRefused(id call);
// Full host (profile ios1037): TIOOTAFlashBlockCall sends every business-9 frame through
// the one gate there, whatever TIO_* flags the build has. At stage 0 the gate passes only the empty
// reads 1, 2, 11 and the size query 3 for the bundled ZIP; types 4 to 7 need TIOOTAFlashAuthorize.
// The packager requires this marker in the addon.
FOUNDATION_EXPORT NSString *const TIOOTAFullHostGuardMarker;
// YES on the full host, 1.0.37/557: the pinned image with its profile marker, or the full-profile marker alone.
// NO on the download-only host and on any other build.
BOOL TIOOTAFullHost(void);
// Stores the device and the reported OsVersion of the last type-1 reply, only when the last update is confirmed and
// at least one package accepts that version; every type-1 reply and every disconnect call clears the previous read.
void TIOOTAFlashObserveEvent(NSDictionary *event);
// Stage 1 for 15 minutes: needs the exact full host and its pinned image, a release made for that host, the feed, the hook protection,
// the interlocks, Auto Update read as off, a version read that the selected package accepts, and every member
// of the selected package in the folder.
BOOL TIOOTAFlashAuthorize(NSError **error);
// The package the user picked in the wizard: one in-memory selection for the process, the first package (the
// default) at every launch; nothing is stored. TIOOTASelectPackage is the only way it changes. It is refused once a
// transfer has started (stage 2 or 3); at stage 0 or 1 it cancels a stage-1 authorization, and the feed's download
// window and every cached check made for the previous selection are dropped (TIOOTASelectionGeneration counts the
// changes). Nothing else switches it: not the folder's contents, not a version read, not a feed request.
NSUInteger TIOOTASelectedPackageIndex(void);
NSDictionary *TIOOTASelectedPackage(void);
NSUInteger TIOOTASelectionGeneration(void);
BOOL TIOOTASelectPackage(NSUInteger index, NSError **error);
// The selected package's fields, for messages and tests (sizes as unsigned int, like the old literal pins). The gate
// never reads these: it reads the selected package at stage 0 and its capture from stage 1 on.
#define TIO_FW_NAME ((NSString *)TIOOTASelectedPackage()[@"name"])
#define TIO_FW_ZIP_BYTES ((unsigned int)[TIOOTASelectedPackage()[@"zipBytes"] unsignedIntegerValue])
#define TIO_FW_ZIP_SHA256 ((NSString *)TIOOTASelectedPackage()[@"zipSHA256"])
#define TIO_FW_AP_BYTES ((unsigned int)[TIOOTASelectedPackage()[@"apBytes"] unsignedIntegerValue])
#define TIO_FW_AP_MD5 ((NSString *)TIOOTASelectedPackage()[@"apMD5"])
#define TIO_FW_PAYLOAD_BYTES ((unsigned int)[TIOOTASelectedPackage()[@"payloadBytes"] unsignedIntegerValue])
#define TIO_FW_PAYLOAD_SLICES ((unsigned int)[TIOOTASelectedPackage()[@"payloadSlices"] unsignedIntegerValue])
#define TIO_FW_MEMBER_PINS ((NSDictionary *)TIOOTASelectedPackage()[@"memberPins"])
#define TIO_FW_ACCEPTED_OS_VERSIONS ((NSArray *)TIOOTASelectedPackage()[@"acceptOsVersions"])
#define TIO_FW_ACCEPTED_QUERY_CODES ((NSArray *)TIOOTASelectedPackage()[@"acceptQueryCodes"])
#define TIO_FW_ACCEPTED_VERSIONS_TEXT ((NSString *)TIOOTASelectedPackage()[@"acceptVersionsText"])
// The host stop: YES for the RayNeo AI app (bundle identifier only, any version), and for a host whose OTA guard profile
// this build knows (TIOOTADownloadOnlyHost or TIOOTAFullHost). On a RayNeo host that is neither, TIOOTAFlashBlockCall
// applies the download-only refusal in every build.
BOOL TIOOTARayNeoHost(void);
BOOL TIOOTAKnownHost(void);
// The app's download folder: <container>/Library/Application Support/ota.
NSURL *TIOOTAAppDownloadFolder(void);
// The stops, each fail closed, in a fixed order: {stop:"host"} (TIOOTAKnownHost is NO), {stop:"request", count}
// (feed lacks foreignRequests or it is not 0), {stop:"package", names} (TIOOTAForeignPackagesIn finds a name or cannot
// read otaRoot). Each carries a message. Empty when nothing stops. The last result is kept for TIOOTAFlashStatus
// (stops). TIOBeginExperimentalOTAPreparation checks them before the download window opens (afterDownload NO) and
// TIOOTAFlashAuthorize after the selected package's member check (afterDownload YES).
NSArray<NSDictionary *> *TIOOTAStopsIn(NSURL *otaRoot, NSDictionary *feed, BOOL afterDownload);
// TIOOTAStopsIn on the app's own folder and feed; NO with the first stop's message.
BOOL TIOOTACheckStops(BOOL afterDownload, NSError **error);
BOOL TIOOTAFlashCancel(void);
// Glasses on 1.0.6.11, TMG26 included, hold their installer twice, and an install of a newer stock version can overwrite the copy in use
// (InstallerCheck.h). So for the stock package of another version TIOOTAFlashAuthorize asks `check` last, on the main thread, with the device it
// would authorize: nil lets it go on, a text refuses with that text. Without a check, or off the main thread, that package is refused. The same question stands in
// TIOOTAFlashStatus as installerCheck, also while the glasses' version is not read yet. Glasses that run 1.0.7.22 already are not asked by a
// release that lists that version: 1.0.7.22 switches the flash window off at each start, so an install never reaches the copy in use
// (firmware/tests/window_off_image_test.py holds TMG builds to it).
void TIOOTAFlashSetInstallerCheck(NSString *_Nullable (^_Nullable check)(NSString *device));
BOOL TIOOTAInstallerCheckNeeded(NSDictionary *_Nullable package, NSString *_Nullable version);
// Whether a version read lets the package go on: the release must list it. A package of 1.0.7.22 counts 1.0.7.22 only when it was read on this
// connection (here), and a TMG build newer than 1.0.6.11 goes onto no other version, whatever its list or the installer reading says.
BOOL TIOOTAVersionFits(NSDictionary *_Nullable package, NSString *_Nullable version, BOOL here);
// The glasses reported the very version that the stock package would install, and its release doesn't accept it (its acceptOsVersions):
// there is nothing to install. Only the words go by this: the list alone refuses. TIOOTAFlashStatus has that version as alreadyRuns, else "".
BOOL TIOOTAAlreadyRuns(NSDictionary *_Nullable package, NSString *_Nullable version);
// Every decoded rayneonet event. One that tells of a drop or of a new connection, of any device, raises the
// count below and takes back an unused authorization of a package newer than 1.0.6.11. Any thread. The count goes up, never down.
void TIOOTAFlashObserveLink(NSDictionary *event);
NSUInteger TIOOTAFlashLinkChanges(void);
// Its refusedVersion is the OsVersion of the last reply when the selected package doesn't list it, else "", and refusedFitsAnother whether another
// package of the release does. unconfirmedVersion is that OsVersion when the package does list it and the reply did not call the last update
// confirmed, else "". All three are for the page's words; nothing is decided by them.
NSDictionary *TIOOTAFlashStatus(void);
BOOL TIOOTAFlashDisableAutoUpdate(void);
