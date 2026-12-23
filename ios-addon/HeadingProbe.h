#import <Foundation/Foundation.h>
#include "heading_codec.h"
/* Developer > Heading test, without UIKit: one session of stock's own heading channel on the glasses (heading_codec.h), and the
 * phone's compass beside it.
 *
 * START goes out only from -start, a tap, and only to connected glasses. Nothing else begins a session. STOP goes out when the user
 * stops, when the page closes, when the app goes to the background, when RayNeo turns to another pair, and when something comes up
 * that the test must not run beside (hold). STOP goes only to the glasses that got the START. When they can't get it now, it waits
 * until they are back, whatever the reason: another pair, glasses that Cuckoo OS doesn't know at the moment, a lost link. Glasses
 * end the session themselves only when their link drops; a STOP that comes after that finds nothing to end and does no harm.
 *
 * Values come from the first moment, but without a direction until the glasses have a calibration they accept. Each says why, and
 * adviceText puts it in words: what to do, or, after a minute of such values, that the glasses don't accept the calibration, or that
 * they haven't seen enough to try one.
 *
 * Answers count only from those glasses and for the session started last. Five seconds without a value is said (silent), and so are
 * more than three seconds without a new one (stalled); the session goes on, because the glasses may still be measuring. When the
 * glasses refuse the START, the session ends at once, with a STOP only when their answer doesn't show that nothing runs
 * (thd_refused_idle). That STOP may not reach the sensors: after -101 stock has already let go of a session that may still begin.
 * Only a new START takes it up again, so the page says to tap Start and then Stop. Main thread only, but the function. */
NS_ASSUME_NONNULL_BEGIN
/* A message of the glasses for the session started last, decided from its bytes. Any thread. */
BOOL TIOHeadingProbeIsReply(NSDictionary *event);

/* One pair of values, as the user marked it. */
@interface TIOHeadingMark:NSObject
@property(nonatomic,readonly) THDValue value;
@property(nonatomic,readonly) BOOL valid;                        /* NO: the glasses gave no direction, so there is no difference */
@property(nonatomic,readonly) double phone,difference;           /* degrees; difference: glasses minus phone, -180 to 180 */
@property(nonatomic,readonly) NSTimeInterval at;                 /* seconds since the start */
@end

@interface TIOHeadingProbe:NSObject
@property(nonatomic,copy) NSString *_Nullable (^peer)(void);     /* the connected, known glasses' id; nil while they are away */
@property(nonatomic,copy) BOOL (^allowed)(void);                 /* the app is not in the background */
@property(nonatomic,copy) NSString *_Nullable (^hold)(void);     /* what the test must not run beside, a Localization key; nil: nothing */
@property(nonatomic,copy) BOOL (^send)(NSData *command,NSString *peer);
@property(nonatomic,copy) void (^compass)(BOOL on);              /* the phone's compass, whose values come to -phoneHeading:error: */
@property(nonatomic,copy) NSTimeInterval (^clock)(void);         /* monotonic */
@property(nonatomic,copy,nullable) void (^changed)(void);
@property(nonatomic,readonly) BOOL running;                      /* START went out and no STOP since */
@property(nonatomic,readonly) BOOL silent;                       /* running, and no value came within 5 s of the start */
@property(nonatomic,readonly) BOOL accepted;                     /* running, and the glasses said that they took the START */
@property(nonatomic,readonly) BOOL stalled;                      /* running, and the last value came more than 3 s ago */
@property(nonatomic,readonly,nullable) NSString *problem;        /* why the last session ended or didn't start: a Localization key */
- (NSString *_Nullable)problemText;                              /* problem in words, with the glasses' number when they refused */
/* The session that runs. After it ended there is no value, and the counts stay for the text until the next start. */
@property(nonatomic,readonly) BOOL hasValue;
@property(nonatomic,readonly) THDValue value;
@property(nonatomic,readonly) NSTimeInterval age;                /* since the last value came */
@property(nonatomic,readonly) double rate;                       /* values a second, over the last 2 s */
@property(nonatomic,readonly) NSUInteger count;                  /* values since the start */
@property(nonatomic,readonly) NSTimeInterval firstValid;         /* from the start to the first valid value; -1: none yet */
@property(nonatomic,readonly) BOOL hasPhone;
@property(nonatomic,readonly) double phone;                      /* the phone's magnetic heading */
@property(nonatomic,readonly) BOOL hasPair;                      /* a valid value under 1.5 s old, and the phone's */
@property(nonatomic,readonly) BOOL canMark;                      /* the same with any value, valid or not */
@property(nonatomic,readonly) double difference;                 /* of the pair: glasses minus phone, -180 to 180 */
@property(nonatomic,readonly,copy) NSArray<TIOHeadingMark *> *marks;
/* Why there is no direction, and how far the calibration is. */
@property(nonatomic,readonly) unsigned reason;                   /* THD_REASON_*, the most frequent one of the invalid values in the last 2 s */
@property(nonatomic,readonly) NSUInteger restarts;               /* how often the glasses threw away what they had gathered */
@property(nonatomic,readonly) double sideways,upDown;            /* degrees the head moved across since then; the glasses count only steady readings, so they may have less */
- (NSString *_Nullable)adviceText;                               /* nil unless values come that are invalid */
- (NSString *_Nullable)refusal;                                  /* nil when a start may go now, else why not (a Localization key) */
- (BOOL)start;                                                   /* a tap. A new session forgets the marks and counts of the one before */
- (void)stop;                                                    /* a tap */
- (void)close;                                                   /* the page closed: STOP, and everything shown is forgotten */
- (void)background;
- (void)peerChanged;                                             /* the glasses or the link changed */
- (void)tick;                                                    /* a few times a second while running */
- (BOOL)mark;                                                    /* NO unless canMark */
- (void)phoneHeading:(double)degrees error:(double)error;        /* error below 0: the phone has no heading */
/* YES: it was for the session started last, whether it told anything new or not. */
- (BOOL)consume:(NSDictionary *)event;
/* The marks and a summary, in the UI language. Numbers only: no place, no date, nothing that names the phone or the glasses. */
- (NSString *)text;
@end
NSString *TIOHeadingDegrees(double degrees);                     /* "123°", never "360°" */
NSString *TIOHeadingDifference(double degrees);                  /* "+4°" */
NSString *TIOHeadingMode(unsigned mode);                         /* the mode in words */
NSString *TIOHeadingConfidence(double confidence);               /* "0.93"; also the quality */
NSString *TIOHeadingYesNo(uint8_t value);                        /* a byte that should be 0 or 1; else its number */
NSString *TIOHeadingReason(THDValue value);                      /* the reason in words with its number, or the number alone */
NSString *TIOHeadingSensor(uint8_t sensor);
NSString *TIOHeadingTurn(THDValue value);                        /* "35° right" */
NSString *TIOHeadingMarkText(TIOHeadingMark *mark);              /* one mark on one line, without its number */
NS_ASSUME_NONNULL_END
