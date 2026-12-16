#import <Foundation/Foundation.h>
/* The memory of known glasses: which pairs answered a status question that the owner asked by a tap, with their OS version
 * and firmware build. Only such an answer creates an entry. Plain Foundation: it sends nothing and asks nobody; the callers
 * tell it what happened. Main thread only. A pair is RayNeo's device id; a nil or malformed one is never known. */
@interface TIOGlassesKnown:NSObject
/* The app's one memory, in the suite "org.turboio.addon.glasses". */
+ (instancetype)shared;
/* Everything stored is under the one key "known.v1": pair -> {build: 64 hex digits, time: date, os: version, left out until
 * one is read}. An entry in a wrong form counts as none. */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
/* Called after the change is stored, once for each pair whose known: changed. */
@property(nonatomic,copy) void(^changed)(NSString *pair,BOOL known);

/* The pair has an entry. It doesn't wait for a version. */
- (BOOL)known:(NSString *)pair;

/* A status answer ("blocked" too) that fits the question still open, with no link loss in between; the caller checks that.
 * build: the 64 hex digits of the reply. All zero: not our firmware, the entry goes. Else a tapped question creates or
 * refreshes the entry, an automatic one only refreshes one that is there.
 * linkSeen: RayNeo has reported a link event in this run. Without one the noted version could be from before a flash, so a
 * new entry waits for the next version read. */
- (void)answered:(NSString *)pair build:(NSString *)build tapped:(BOOL)tapped linkSeen:(BOOL)linkSeen;
/* The question's file arrived and no answer came. Only a tapped question deletes the entry. Not for the other endings. */
- (void)silent:(NSString *)pair tapped:(BOOL)tapped;
/* The wizard shows "still on its way": the pair that was asked. */
- (void)forget:(NSString *)pair;
/* An install is authorized. */
- (void)forgetAll;

/* The glasses told RayNeo their OS version. Another one than the entry's deletes the entry. */
- (void)versionRead:(NSString *)version pair:(NSString *)pair;
/* The link was reported down, or RayNeo disconnects: the noted version goes, the entry stays. nil: every pair. */
- (void)linkLost:(NSString *)pair;
/* The version noted since the pair's link was last lost, or nil. */
- (NSString *)versionOf:(NSString *)pair;
/* The pair that told its version last. A lost link doesn't clear it. */
@property(nonatomic,readonly) NSString *lastVersionPair;

/* The glasses refused the start of an install in this run. Not stored. */
@property(nonatomic) BOOL startRefused;
@end
