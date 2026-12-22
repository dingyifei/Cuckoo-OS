#import <Foundation/Foundation.h>
// The navigation trace: evidence for background stalls, written by TIONavigationService during a trip. One JSON object
// per line, only ever appended: the whole file is never written again (the old trace rewrote up to 900 events every
// 5 s, about 1 GB in two hours). Ticks wait in memory and go out with the next lifecycle event, or after 60 s at most;
// a lifecycle event goes out at once. The current trip is mapkit-navigation-trace.jsonl and the trip before it
// mapkit-navigation-trace-previous.jsonl, both in Library/Application Support/TurboIOPrivateAddon (0700), each file
// 0600 with protection until the first unlock. A trip's first line carries the header (build, backgroundLocationMode,
// time) and its last line is {"event":"end","reason":...} (only event, reason, t and time, with "partial":true, when
// the full line does not serialise). A trip whose process died has no end line; the next trip
// start appends {"event":"end","reason":"unrecorded"} to it before it becomes the previous file. One trip's file keeps
// ticks up to TIONavigationTraceTickCap bytes and lifecycle events up to TIONavigationTraceEventCap; the end line is
// always written. No coordinates are stored.
extern const unsigned long long TIONavigationTraceTickCap,TIONavigationTraceEventCap;
extern const NSTimeInterval TIONavigationTraceFlushSeconds;

// The file operations the trace uses. There is no operation that writes a whole file.
@protocol TIONavigationTraceFiles<NSObject>
- (BOOL)makeDirectory:(NSString *)path;                       // 0700, with its parents
- (BOOL)append:(NSData *)data toFile:(NSString *)path;        // creates the file 0600, protected until the first unlock
- (NSData *)tailOfFile:(NSString *)path length:(NSUInteger)length;  // the last bytes; nil when there is no file
- (BOOL)moveFile:(NSString *)from to:(NSString *)to;           // a rename that replaces to
- (void)removeFile:(NSString *)path;
@end
@interface TIONavigationTraceDiskFiles:NSObject<TIONavigationTraceFiles>
@end

@interface TIONavigationTrace:NSObject
// clock is the service's (system uptime); it paces the flushes.
- (instancetype)initWithDirectory:(NSString *)directory files:(id<TIONavigationTraceFiles>)files clock:(NSTimeInterval(^)(void))clock NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@property(nonatomic,readonly,copy) NSString *path,*previousPath;
@property(nonatomic,readonly) BOOL open;                  // a trip is being written
@property(nonatomic,readonly) unsigned long long tripBytes; // bytes this trip's file holds
@property(nonatomic,readonly) NSUInteger droppedTicks,droppedEvents;
- (void)startTrip:(NSDictionary *)header;   // closes an unended trip's file, rotates, writes the header line at once
- (void)tick:(NSDictionary *)line;          // kept in memory until the next event or TIONavigationTraceFlushSeconds
- (void)event:(NSDictionary *)line;         // the waiting ticks, then this line
- (void)endTrip:(NSDictionary *)line;       // as -event:, always written; then the trace is closed until the next start
@end

// Each time the glasses asked for the map without a route: when, whether the app was in front, and how far it got. No position is stored. The reason is
// written at every step, so when a request stops silently, or the app is closed, the last step is already in the list. The newest TIOMapRequestKeep
// are kept in map-requests.json in Library/Application Support/TurboIOPrivateAddon (0600, protected until the first unlock). Main thread only.
@interface TIOMapRequests:NSObject
+ (instancetype)shared;
- (instancetype)initWithPath:(NSString *)path NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@property(nonatomic,readonly,copy) NSString *why;                // the reason of the request under way; nil: none is
@property(nonatomic,readonly) NSArray<NSDictionary *> *recent;   // newest first: time (seconds since 1970), app (active, inactive or background), why
- (void)askedIn:(NSString *)app why:(NSString *)why;   // a new request, now the one under way
- (void)noteIn:(NSString *)app why:(NSString *)why;    // one that is over at once; the one under way stays
- (void)now:(NSString *)why;                           // the request under way got this far; nothing when none is
- (void)done:(NSString *)why;                          // it is over; nil keeps its reason
@end
extern const NSUInteger TIOMapRequestKeep;
NSArray<NSString *> *TIOMapRequestReasons(void);       // every reason; its words are nav.asked.<reason>
NSArray<NSString *> *TIOMapRequestLines(NSArray<NSDictionary *> *recent,NSUInteger most);   // the list as the Navigation page shows it
