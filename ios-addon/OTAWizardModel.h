#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, TIOAutoUpdateState) {
    TIOAutoUpdateMissing = 0,
    TIOAutoUpdateOn = 1,
    TIOAutoUpdateOff = 2,
};

typedef NS_ENUM(NSInteger, TIOOTACheck) {
    TIOOTACheckOK = 0,
    TIOOTACheckFail = 1,
    TIOOTACheckPending = 2,
    TIOOTACheckAction = 3,
};

typedef NS_ENUM(NSInteger, TIOOTAPhase) {
    TIOOTAPhaseUnavailable = 0,
    TIOOTAPhaseReady = 1,
    TIOOTAPhaseAuthorized = 2,
    TIOOTAPhaseInstalling = 3,
    TIOOTAPhaseFailed = 4,
};

FOUNDATION_EXPORT TIOAutoUpdateState TIOOTAAutoUpdateState(NSDictionary *prefs);
FOUNDATION_EXPORT NSUInteger TIOOTAAutoUpdateKeyCount(NSDictionary *prefs);
FOUNDATION_EXPORT BOOL TIOOTAAutoUpdateFixable(NSDictionary *prefs);
// A look at the folder for the wire log: its facts with the number of unexpected names in place of the names, and autoUpdate: on, off or
// "not set". Never the preference's name, which holds an account.
FOUNDATION_EXPORT NSDictionary *TIOOTAFolderNote(NSDictionary *facts, NSDictionary *prefs);
// The snapshot also carries stop (TIOOTACheckFail while a C40 stop stands), stopKinds (host, request, package) and
// stopMessage (the last check's first message); an unknown host or an unrecognised request blocks every step.
// revoked says why an authorization ended by itself before the install started ("" when none did). installText is what step 3 says about
// it: that reason, or once the installer reading is done again that the install can be authorized again; "" when there is nothing to say.
// alreadyRuns is the version when the glasses run what the stock package would install (flash alreadyRuns), else "": the version check fails.
// lastingStops lists, for step 1, the stops that last for the whole launch, as {stop:"host"} and {stop:"request", count,
// fieldNames}: of an unrecognised request the names of its fields only, never a value. It is empty while an install is
// authorized or running.
// recordAtLaunch is there only when the inputs have it (wire-log builds): OK while "Start recording at launch" is on, else
// TIOOTACheckAction. It is shown and never holds a step. recordAtLaunchListed says where step 1 lists it: on its own (YES)
// or with the passed checks.
// folderText is what the page says about unexpected files in RayNeo's download folder (the inputs' folder, TIOOTAFolderFacts), "" when there
// are none or it wasn't looked at. It only reports: opening the download and authorizing look again themselves, and refuse.
// installerNeeded is YES when the selected package waits for the installer reading (flash installerCheck, TIOOTAInstallerCheckNeeded)
// and nothing is authorized yet.
// installer is its check: OK only for copy A, or when it is not needed. The inputs' installer holds stand (TIOInstallerStand) and text;
// without them it stays an action. installerText is the text, and installerTap says whether the row offers Read (1), Stop (2) or nothing (0).
FOUNDATION_EXPORT NSDictionary *TIOOTAWizardSnapshot(NSDictionary *inputs);
// The reason step 1 shows for one of lastingStops ("host" or "request"); nil when that stop does not stand.
FOUNDATION_EXPORT NSString *TIOOTAWizardLastingStopText(NSDictionary *snapshot, NSString *kind);
FOUNDATION_EXPORT NSString *TIOOTAWizardHubStatusKey(NSDictionary *snapshot);
// The last line of the install step, for a host profile (TIOHostProfile()): what to do with RayNeo when the glasses restart. On the
// 1.0.37 host it stays open, so the wire log has the first connection of the new firmware.
FOUNDATION_EXPORT NSString *TIOOTAWizardRestartText(NSString *profile);
// Step 2 (download) buttons for a snapshot: primary/secondary are string keys (secondary absent when hidden),
// primaryAction is "continue", "open" or "leave", secondaryAction is "stop" or "continue".
FOUNDATION_EXPORT NSDictionary *TIOOTAWizardDownloadButtons(NSDictionary *snapshot);
// The line under the firmware choice for a package of the release `packages` (the entries of FirmwarePins.h, not what files are there):
// what stock 1.0.6.11 does to the recovery backup; for a release that lists only RayNeo's firmware, that it holds no way back; else "".
FOUNDATION_EXPORT NSString *TIOOTAWizardPackageNote(NSDictionary *package, NSArray<NSDictionary *> *packages);
FOUNDATION_EXPORT NSString *TIOOTAFormatClock(NSInteger seconds);
FOUNDATION_EXPORT NSArray<NSString *> *TIOOTAWizardFixtureNames(void);
FOUNDATION_EXPORT NSDictionary *TIOOTAWizardFixture(NSString *name);
