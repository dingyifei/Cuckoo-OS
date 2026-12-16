#import <UIKit/UIKit.h>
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
/* Asks the glasses for a status sample so the two calls above can answer; false when a request cannot start now, and always
 * on a host without features. */
BOOL TDGlassesCapsRefresh(void);
BOOL TDGlassesAskStatus(void);   /* the same question on every host, only after a tap: Glasses runtime aside, the installer reading (InstallerCheck.h) */
/* The firmware label of the connected glasses from their last status sample ("TMG6" covers TMG6 and TMG7), nil when unknown. */
NSString *TDGlassesFirmware(void);
extern NSString *const TDGlassesStatusDidChangeNotification;   /* main thread: the glasses answered a status question */
/* The connected glasses' build identity from a fresh status sample (64 hex digits), or nil. */
NSString *TDGlassesBuild(void);
/* The same, only from a sample that arrived at or after `uptime` (NSProcessInfo systemUptime). */
NSString *TDGlassesBuildAfter(double uptime);
/* The refresh state of the connected glasses' recovery backup (TDBackupRefresh, diagnostics.h), and one word for it (TDPhoneRun.h,
 * "look"). Only from an answer that counts now: -1 and nil before one, after a lost link or a newer question. They ask nothing. */
int TDGlassesBackupRefresh(void);
NSString *TDGlassesBackupLook(void);
