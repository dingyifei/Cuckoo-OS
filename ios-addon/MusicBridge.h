#import <Foundation/Foundation.h>
BOOL TMMusicReply(NSDictionary *event,NSDictionary **reply);
/* What the phone knows about the glasses' music page (TMU1), for the note shown before anything is synced. Present: the
 * glasses answered a status (any caps: every firmware whose status the phone reads has TMU1), or music from any app is
 * latched on this link. Unknown: no status of these glasses yet. Stock firmware never answers a status, so the phone
 * cannot tell "too old" from "not asked yet" and never says the firmware is old. */
typedef NS_ENUM(NSInteger,TMGlassesMusic){TMGlassesMusicUnknown,TMGlassesMusicPresent};
TMGlassesMusic TMGlassesMusicFor(uint32_t caps,BOOL mediaLatched);
/* The note before anything is synced: "nothing sent to the glasses yet" when present, a neutral "not synced yet" when
 * unknown. */
NSString *TMMusicIdleNote(TMGlassesMusic support);
@interface TMMusicBridge:NSObject
@property(nonatomic,copy) void(^command)(NSDictionary *);
@property(nonatomic,copy) NSDictionary *(^snapshot)(void);
@property(nonatomic,readonly) BOOL busy;
// One native file in flight across music (TMU1) and navigation (TNV1). fileInFlight: this bridge owns the link now.
// waiting: a packet is ready and only the link is missing. peerFileInFlight (set by the owner): the other feature holds the link.
@property(nonatomic,readonly) BOOL fileInFlight,waiting;
@property(nonatomic,copy) BOOL(^peerFileInFlight)(void);
@property(nonatomic,readonly) BOOL active;
@property(nonatomic,readonly) BOOL closing;   // a CLOSE was asked for and is not through yet; active still says YES
@property(nonatomic,readonly) NSString *note;
// Asked for the note while nothing is synced (set by the owner). Unset: unknown.
@property(nonatomic,copy) TMGlassesMusic(^glassesMusic)(void);
// The bridge's clock (seconds, monotonic). Unset: the system uptime. Host tests set a virtual one.
@property(nonatomic,copy) NSTimeInterval(^clock)(void);
- (void)openWithCover:(NSData *)cover lyrics:(NSArray *)lyrics;
- (void)assetsCover:(NSData *)cover lyrics:(NSArray *)lyrics;
- (void)pump;
- (BOOL)recover;   // Re-arm a failed session on the same glasses; does not send an OPEN.
- (void)reopen;
- (void)changed;
// Asks the glasses whether the page is up and lit, with a packet that changes nothing there, and calls `then` once if it is. Never when the
// page is closed or dark, the link is lost first, or an OPEN or CLOSE is asked for meanwhile. A second call replaces the first.
- (void)whenAwake:(void(^)(void))then;
- (void)close;
- (void)closeForTrip;   // -close for a trip's start. A failed session gets its CLOSE too, and is forgotten when no answer comes.
- (BOOL)consume:(NSDictionary *)event;
@end
