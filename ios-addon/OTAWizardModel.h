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
// Before an authorization it can also say that Bluetooth LE is still connecting (flash waitsForBluetooth); that blocks nothing.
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
// With lookNeeded in the inputs (anything but a plain NO) authorizing also needs a settled look at the recovery backup: look,
// lookDevice (the glasses the install is for) and lookKnown (they answered before). The snapshot then has lookView
// (TIOOTAWizardLookView); a look at other glasses counts as none, except that a lost "Go on" stays lost.
// startRefused (the inputs' word that the glasses said no to the start) counts only while no part was sent: the snapshot then reads as a
// stopped install with its own failure text.
// lookOverdue: the glasses have said running or stalled for 8 minutes on this connection; that row then says to restart once.
// lookHold names what stands before the look (TIOOTAWizardLookHold): nothing can be authorized then. Without lookNeeded nothing changes.
FOUNDATION_EXPORT NSDictionary *TIOOTAWizardSnapshot(NSDictionary *inputs);
// The reason step 1 shows for one of lastingStops ("host" or "request"); nil when that stop does not stand.
FOUNDATION_EXPORT NSString *TIOOTAWizardLastingStopText(NSDictionary *snapshot, NSString *kind);
FOUNDATION_EXPORT NSString *TIOOTAWizardHubStatusKey(NSDictionary *snapshot);
// The last line of the install step, for a host profile (TIOHostProfile()): what to do with RayNeo when the glasses restart. On the
// 1.0.37 host it stays open, so the wire log has the first connection of the new firmware. nil on every other host: there the text
// depends on the version that the package installs (GlassesVersion.h), and the page picks it.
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

// The look at the recovery backup before an install. Plain dictionaries and no side effect: the wizard passes events in and shows
// the view. Nothing here asks the glasses or remembers anything after the app closes.
//
// A look belongs to one pair of glasses: {device, row, choice, goOnGone, staleHeld}. Rows: none, silent, notDelivered, stale (checked, but the answer no
// longer counts), blocked, verified, previous, incomplete, unknown, running, stalled. choice: the owner chose to go on although
// the backup isn't known to be good. goOnGone: all glasses, not only this pair, that lost "Go on" to an answer; only a better
// answer gives it back. staleHeld: the glasses whose "stale" row came after "running" or "stalled" (C41): no "Go on" and no way-out
// line there, only "Check again"; kept per pair like goOnGone. A row this file doesn't know offers no "Go on" and settles nothing, so a new one needs its own line in
// the table.
//
// event: device (required) and kind:
//   answer   with look, the word TDGlassesBackupLook gives, and tapped (YES when the owner asked, NO for an automatic question)
//   blocked  the glasses answered that they can't look now; also with tapped
//   silent   the question went out and no answer came
//   notDelivered   the question didn't reach the glasses
//   stale    the last answer no longer counts (app left, link changed)
//   goOn     the owner chose to go on
// Any other kind changes nothing. An event of other glasses starts a new look, which keeps goOnGone and staleHeld.
FOUNDATION_EXPORT NSDictionary *TIOOTAWizardLookNext(NSDictionary *look, NSDictionary *event);
// What the row shows, as string keys: text (shown one after the other), check, goOn and confirm (both absent when not offered;
// confirm is what to ask before going on, title first), and settled. known: these glasses have answered a status question before.
FOUNDATION_EXPORT NSDictionary *TIOOTAWizardLookView(NSDictionary *look, BOOL known);
// The view while something stands before the look, with nothing to go on with: busy (something ran on the glasses when the gate closed),
// stuck (the question's file never ended), otherGlasses (the version was read from another pair than the one connected), asking, askingSelf (an automatic question: "Check glasses" makes it the owner's).
FOUNDATION_EXPORT NSDictionary *TIOOTAWizardLookHold(NSString *hold);
// The row that stands for these glasses; "none" without a look at them.
FOUNDATION_EXPORT NSString *TIOOTAWizardLookRow(NSDictionary *look, NSString *device);
// Whether an install may be authorized on these glasses after this look. NO without a look or for other glasses.
FOUNDATION_EXPORT BOOL TIOOTAWizardLookSettled(NSDictionary *look, NSString *device);
