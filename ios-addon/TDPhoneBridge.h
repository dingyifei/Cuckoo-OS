#import <UIKit/UIKit.h>
#import "TDPhoneRun.h"
UIViewController *TDDiagnosticsController(void);
BOOL TDDiagnosticsConsume(NSDictionary *event);
BOOL TDDiagnosticsPauseForOTA(void);
/* The capability bits the connected glasses reported in their last status sample (0 when unknown or another peer). */
uint32_t TDGlassesCaps(void);
/* The same, only from a sample that arrived at or after `uptime` (NSProcessInfo systemUptime), else 0. */
uint32_t TDGlassesCapsAfter(double uptime);
/* YES when the connected glasses report the TMG8 caps bit (carousel menu layout). TMG7 and older glasses never do. */
BOOL TDGlassesReportTMG8Caps(void);
/* YES when the connected glasses report TD_CAP_KNOB_DETENT (the TMG9 bit): the knob detent is adjustable. TMG8 and older glasses never do. */
BOOL TDGlassesReportTMG9DetentCaps(void);
/* The detent of the last fresh status sample: the live D from TMG9 glasses (300..600 in steps of 50), the fixed 300 or 600 from older ones, 0 when unknown. */
uint32_t TDGlassesDetent(void);
/* Asks the glasses for a status sample so the two calls above can answer. For features, which do it by themselves: false when a
 * request cannot start now, and always while none of them is on or the gate (ProtocolContext.h) is closed. */
BOOL TDGlassesCapsRefresh(void);
/* The status question the user tapped for, the one thing of ours that may go to glasses Cuckoo OS doesn't know; their answer makes
 * them known. Only from a tap: package.test.mjs holds the list of callers. */
typedef NS_ENUM(NSInteger,TDAsked){
 TDAskedOut,              /* it went out, or one that was already out counts as tapped now */
 TDAskedInstallConfirmed, /* the flash gate's stage 1 */
 TDAskedInstallStarted,   /* stage 2 */
 TDAskedInstallStopped,   /* stage 3, or the glasses refused the start */
 TDAskedNoGlasses,        /* RayNeo has not sent to any yet, or reported the link down */
 TDAskedNotNow,           /* another file is under way, the app is not in front, or RayNeo did not take it */
};
TDAsked TDGlassesAsk(void);
BOOL TDGlassesAsking(void);   /* a question is out */
/* The install as the flash gate has it, and its start refused by the glasses as a stop. Asks and changes nothing. */
TDInstall TDGlassesInstall(void);
BOOL TDGlassesInstallStarted(void);   /* since the app was opened, a stopped one too: the last answer is of the firmware before it */
BOOL TDGlassesRefused(void);          /* the connected glasses answered the last status question with a refusal (TDPhoneRun.h) */
/* The connected glasses aren't known, no install is under way, and they took the user's last question without an answer, as RayNeo's own
 * firmware does (TDRuntimeSession silent). NO while a question is out and after a lost link. An answer of ours can also get lost, come late or
 * be one that this build can't read, so it is NO too for glasses that sent anything of ours since they connected, and those that were
 * known until that question have to be asked once more. For the Reminders page, never for a flash. */
BOOL TDGlassesSilent(void);
void TDGlassesHeard(NSDictionary *event);   /* every messageReceived event, payload as NSData; for TDGlassesSilent alone. Main thread. */
extern NSString *const TDGlassesSilentDidChangeNotification;   /* what it says may have changed; posted on the main queue afterwards */
NSString *TDAskedText(TDAsked asked);   /* why no question went out, nil when one did */
/* Once the question is over: what to tell the user when the glasses still aren't known. nil while it is out and when they are. */
NSString *TDGlassesAskProblem(void);
/* Told how each status question ends, before the memory of known glasses learns it. For the firmware wizard (OTAWizardLook.m). */
void TDGlassesSetEnded(void(^ended)(NSString *pair,TDStatusEnding ending,BOOL tapped));
/* The session and run of the glasses last asked or shown; nil before. */
TDRuntimeSession *TDGlassesSession(TDPhoneRun **run);
/* The protocol name from the connected glasses' last status sample, always "TMG6" (TMG6 and later), nil when unknown. */
NSString *TDGlassesFirmware(void);
/* Main thread: the glasses answered. After a status question userInfo has "device" (the pair) and, when they name it, "language" and
 * "language_source" (diagnostics.h). */
extern NSString *const TDGlassesStatusDidChangeNotification;
/* The connected glasses' build identity from a fresh status sample (64 hex digits), or nil. */
NSString *TDGlassesBuild(void);
/* The refresh state of the connected glasses' recovery backup (TDBackupRefresh, diagnostics.h), and one word for it (TDPhoneRun.h,
 * "look"). Only from an answer that counts now: -1 and nil before one, after a lost link or a newer question. They ask nothing. */
int TDGlassesBackupRefresh(void);
NSString *TDGlassesBackupLook(void);
