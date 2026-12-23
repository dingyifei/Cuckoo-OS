#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// The release's packages (FirmwarePins.h TIO_FW_PACKAGES), in order: the first is the default the phone selects at
// every launch. Each entry holds its name, kind (TMG or STOCK), bundle resource, ZIP size and SHA-256, AP and manifest
// pins, payload totals, member pins, OtaVersion and accepted versions. nil for an index past the end or an entry
// whose member pins are unusable. Which one is selected is kept by ExperimentalOTAFlash.m (TIOOTASelectedPackage).
FOUNDATION_EXPORT NSUInteger TIOOTAPackageCount(void);
FOUNDATION_EXPORT NSDictionary * _Nullable TIOOTAPackageAt(NSUInteger index);
// The name a person reads for a package: the TMG label, or "Stock <base>" for the stock package.
FOUNDATION_EXPORT NSString *TIOOTAPackageDisplayName(NSDictionary * _Nullable package);
// The file name of a package's ZIP in the addon's own store: <its SHA-256>.zip.
FOUNDATION_EXPORT NSString *TIOOTAPackageArchiveName(NSDictionary * _Nullable package);
// Every member of the package read by name from the folder (a regular file of the pinned size whose SHA-256 is the
// member pin), held in memory; nil with one plain message when a member is missing or different.
NSDictionary<NSString *,NSData *> * _Nullable TIOCopyExperimentalOTAPayloads(NSURL *directory,NSDictionary * _Nullable package,NSError **error);
// The package's exact ZIP bytes (size and SHA-256). Integrity approval never means authorization to flash.
// The payloads of a package whose pins differ from the bundled stock package's, sorted (the manifest excluded); with no
// stock package, a TMG package's AP. Empty for the stock package itself.
FOUNDATION_EXPORT NSArray<NSString *> *TIOOTAChangedPayloads(NSDictionary * _Nullable package);
FOUNDATION_EXPORT NSDictionary * _Nullable TIOCheckExperimentalOTA(NSData *data, NSDictionary * _Nullable package, NSError **error);
FOUNDATION_EXPORT NSDictionary * _Nullable TIOReadExperimentalOTA(NSURL *file, NSDictionary * _Nullable package, NSError **error);
// Copies the package's exact ZIP bytes into the store. The source is checked first: a bad one changes nothing. A stored copy that is the
// package is kept; one that is not (a copy cut off by a full phone, say) is replaced as a whole, or left as it is when that fails.
FOUNDATION_EXPORT NSDictionary * _Nullable TIOImportExperimentalOTA(NSURL *source, NSURL *directory, NSDictionary * _Nullable package, NSError **error);
// The package's copy in the store, checked. With none there, or a bad one, the copy in the app (bundled) is imported in its place. With no
// copy in either place: nil, and no error.
FOUNDATION_EXPORT NSDictionary * _Nullable TIOStoredExperimentalOTA(NSURL *directory, NSURL * _Nullable bundled, NSDictionary * _Nullable package, NSError **error);
// The official ota/<folder> check for the package: TIOCopyExperimentalOTAPayloads succeeds. A summary, NOT a flash approval.
FOUNDATION_EXPORT NSDictionary * _Nullable TIOCheckOfficialOTADirectory(NSURL *directory, NSDictionary * _Nullable package, NSError **error);
// The package stop (fail closed): the names in the app's download folder (otaRoot = <container>/Library/Application
// Support/ota) that are not accounted for; empty when the folder is clean or does not exist yet, nil with a message
// when it cannot be read. Accounted for: a regular file whose size and SHA-256 are one of the release's package ZIPs
// (any name); Strix_OS_<v> folders and Strix_OS_<v>.zip files of a version below the release's base (left by older
// flashes, contents not read); the release's own Strix_OS_<base> folder and Strix_OS_<base>.zip, which before the
// download (afterDownload NO) are about to be replaced. After the download the ZIP must be a package's bytes and every
// file of the folder a member some package pins (name, size and SHA-256). Everything else is foreign: hidden or
// non-UTF-8 names, links and other file types, a newer or unknown version, more than 64 entries. Nothing is changed.
FOUNDATION_EXPORT NSArray<NSString *> * _Nullable TIOOTAForeignPackagesIn(NSURL *otaRoot, BOOL afterDownload, NSError **error);
// The same check as facts, for the page and the wire log; it changes nothing and stops nothing. afterDownload, readable, unexpected (the
// names above) and entries: each thing in the folder and each file of the release's own folder, as {entry, kind (file, folder, other),
// bytes (files), expected}. Other folders are named, never listed. A name that is no file, folder or ZIP name RayNeo's firmware uses has
// every part that could be an ID or a serial number replaced by <id>. No file is quoted.
FOUNDATION_EXPORT NSDictionary *TIOOTAFolderFacts(NSURL *otaRoot, BOOL afterDownload);
// This build's release (a cN name from releases.json, today c41) and its official folder name (Strix_OS_<base>),
// the same for every package of the release.
FOUNDATION_EXPORT NSString *TIOOTARelease(void);
// The hosts this release was made for (releases.json hosts, as turbo-package.sh names them: 1037-full). Empty when the
// pins hold no list or one that is not a list of names; flash authorization then refuses on every host.
FOUNDATION_EXPORT NSArray<NSString *> *TIOOTAReleaseHosts(void);
FOUNDATION_EXPORT NSString *TIOOTAReleaseFolder(void);
NS_ASSUME_NONNULL_END
