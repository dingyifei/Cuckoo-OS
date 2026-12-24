#import <Foundation/Foundation.h>
#include "shell_codec.h"
/* Developer > Glasses shell, Tier A, the phone side without UIKit (shell_codec.h has the wire). Eleven fixed commands that only
 * read on the glasses: version, uptime, free, df, ls, stat, cat, ps, log, peek32 and brstate. No free text goes out.
 *
 * One switch, "Read-only commands", stored (suite org.turboio.addon.shell, key readOnlyOn), off unless the user turned it on.
 * Nothing is sent on a launch, a connection or a timer: only a tap on a command sends, and only while the switch is on.
 *
 * A command: OPEN when no session is open (the first command of the page), the path in PATH pieces when it takes one, then RUN
 * page by page until the glasses mark the last one or the command's cap is reached. One request at a time, 10 s for each answer.
 * CLOSE when the page closes or the switch goes off. Answers from other glasses, of another session or to another request are
 * dropped. The output lives in RAM only and goes when the page closes; saveTo: writes one file on the user's tap.
 *
 * The phone refuses first (refusalForCommand:path:), the glasses again with their own gate. An update, the flash copy and the
 * backup refresh hold back every request, CLOSE included, not only a command's first: one that starts mid-command ends it, and a
 * SESSION retry asks every refusal again before its new OPEN. One exemption: the app leaving the front still sends CLOSE for an open
 * session (stop), as it reads nothing and frees the glasses' session at once. Main thread only, but the functions. */
NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString *const TIOGlassesShellSuite;        /* org.turboio.addon.shell */
FOUNDATION_EXPORT NSString *const TIOGlassesShellReadOnlyKey;  /* readOnlyOn */
/* A turbo_shell_v1 reply, decided from its bytes alone (business 15). Any thread. */
BOOL TIOGlassesShellIsReply(NSDictionary *event);
/* A TSQ: carrier that holds a request the glasses could take (tsq_rule OK). Any thread. */
BOOL TIOGlassesShellIsRequest(NSData *carrier);
/* The commands in the page's order, and each one's name as the glasses' table has it. */
FOUNDATION_EXPORT const unsigned TIOGlassesShellCommands[TSH_CMD_LAST];
NSString *TIOGlassesShellName(unsigned cmd);
/* cmd's output as the page shows it: the text when it is UTF-8 without control characters but line feed and tab, else a hex dump. log is
 * always text, with U+FFFD for each control character and each sequence that is no UTF-8: its pages are cut out of the glasses' ring at
 * any byte. */
NSString *TIOGlassesShellShown(unsigned cmd,NSData *output);

typedef NS_ENUM(NSInteger,TIOGlassesShellState){TIOGlassesShellIdle,TIOGlassesShellOpening,TIOGlassesShellSendingPath,TIOGlassesShellRunning};

@interface TIOGlassesShell:NSObject
@property(nonatomic,copy) NSString *_Nullable (^peer)(void);   /* the connected, known glasses' id; nil while they are away */
@property(nonatomic,copy) BOOL (^allowed)(void);               /* the app is in front */
@property(nonatomic,copy) BOOL (^installing)(void);            /* the firmware update gate's stage is not 0 */
@property(nonatomic,copy) BOOL (^copying)(void);               /* the flash copy or the installer mark reading runs */
@property(nonatomic,copy) int (^backupRefresh)(void);          /* TDBackupRefresh from an answer that counts now, -1 while unknown */
@property(nonatomic,copy) uint32_t (^caps)(void);              /* the glasses' status caps, 0 while unknown */
@property(nonatomic,copy) BOOL (^send)(NSData *carrier);       /* one 74-byte TSQ: carrier, business 15 */
@property(nonatomic,copy) NSTimeInterval (^clock)(void);       /* monotonic */
@property(nonatomic,copy,nullable) void (^changed)(void);
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
/* The switch. Turning it off ends a command under way and closes the session. Turning it on sends nothing. */
@property(nonatomic) BOOL readOnlyOn;
@property(nonatomic,readonly) TIOGlassesShellState state;
@property(nonatomic,readonly) BOOL running;
@property(nonatomic,readonly) uint32_t session;               /* 0 while none is open */
/* The command shown: what runs now or ran last, its path (normalised), and what came back. */
@property(nonatomic,readonly) unsigned command;
@property(nonatomic,readonly,copy,nullable) NSString *path;
@property(nonatomic,readonly,copy,nullable) NSData *output;
@property(nonatomic,readonly) BOOL finished;                  /* the last command ended with its whole output, or its cap */
@property(nonatomic,readonly) BOOL truncated;                 /* the output stops at the command's cap */
@property(nonatomic,readonly,nullable) NSString *problem;     /* why the last command ended early: a Localization key */
@property(nonatomic,readonly) unsigned result;                /* the glasses' result when they refused, else 0 */
/* nil when any command may go now, else why not (a Localization key). */
- (NSString *_Nullable)refusal;
/* The same for this command and path, the path rules included. */
- (NSString *_Nullable)refusalForCommand:(unsigned)cmd path:(NSString *_Nullable)path;
/* A tap. arg: log's bytes from the end (0: TSH_LOG_DEFAULT); ignored otherwise. NO when refused: problem says why. */
- (BOOL)run:(unsigned)cmd path:(NSString *_Nullable)path arg:(uint32_t)arg;
- (void)stop;                                                 /* a tap, or the app left the front: ends the command and the session */
- (void)close;                                                /* the page closed: CLOSE, and the output is forgotten */
- (void)tick;                                                 /* once a second while running */
- (void)linkDown;
/* A turbo_shell_v1 reply. YES: it was one, whoever it was for. */
- (BOOL)consume:(NSDictionary *)event;
/* Writes the output, as it came, to folder/last-output (folder 0700, excluded from backup; file 0600). nil when there is none or it failed. */
- (NSURL *_Nullable)saveTo:(NSURL *)folder;
@end
NS_ASSUME_NONNULL_END
