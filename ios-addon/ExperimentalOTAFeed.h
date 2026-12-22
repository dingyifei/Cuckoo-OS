#import <Foundation/Foundation.h>

// Private loopback source, not a flasher. No Bluetooth calls or official cache writes.
// Production arming remains compile-time disabled until same-version cache and
// official host acceptance are verified. Test executables explicitly opt in.
@interface TIOExperimentalOTAFeed : NSObject
@property(nonatomic,readonly) uint16_t port;
- (BOOL)startOnPort:(uint16_t)port error:(NSError **)error;
// Opens the download window for the selected package (TIOOTASelectedPackage): the ZIP must be that package's exact
// bytes. A later change of selection closes the window.
- (BOOL)armArchive:(NSURL *)archive lifetime:(NSTimeInterval)seconds error:(NSError **)error;
// The same for a given package, opened only if the selection generation is still the one given.
- (BOOL)armArchive:(NSURL *)archive package:(NSDictionary *)package generation:(NSUInteger)generation lifetime:(NSTimeInterval)seconds error:(NSError **)error;
- (void)disarm;
- (void)stop;
- (NSDictionary *)status;
// Bounded loopback HTTP round-trip; call off main, never authorizes anything.
- (BOOL)checkHealth;
@end
// status also carries foreignRequests (the request stop: requests on the query addresses that are neither a firmware check
// nor an app check, or name a field twice, or were refused for their method, headers or host; each also closes an open window), otherVersionQueries (firmware checks for
// glasses the selected package does not accept, answered with no offer) and lastForeignRequest (kind, route, field
// names; for a refused one refusedFor: malformed, host, encoding, length or method). In a wire-log build (TIO_WIRE_LOG=1) every request but the health probe is recorded as a native note
// ota.feed.request (TIOOTAFeedRequestRecord) and its answer as ota.feed.reply (TIOOTAFeedReplyRecord).
// What stands for a request field whose name is not a known one, in lastForeignRequest and in the records.
FOUNDATION_EXPORT NSString *const TIOOTAFeedUnknownField;
// The request as the wire log keeps it: method, route (query-a, query-b, download, download-stale, other), sizes,
// header names, and for a query each field by its name if that is a known one ("unknown field" and lengths if not), with its value only for packageType, packageName, versionCode,
// appVersion, glassesType, deviceType and glassesOsVersion and its length for every other field; a download's Range.
FOUNDATION_EXPORT NSDictionary *TIOOTAFeedRequestRecord(NSString *method, NSString *target, NSDictionary *headers, NSUInteger requestBytes, NSString *token, NSString *kind);
// The answer: status, body size, whether an update was offered and the fields we set (the download address as
// http://127.0.0.1:<port>/p/<token>/<file>), and a download's Content-Range.
FOUNDATION_EXPORT NSDictionary *TIOOTAFeedReplyRecord(NSInteger status, NSUInteger bodyBytes, NSDictionary *response, NSDictionary *extra);
// Opt-in package marker plus exact host/path checks; normal builds never listen.
void TIOStartExperimentalOTAFeedIfMarked(void);
NSDictionary *TIOExperimentalOTAFeedStatus(void);
BOOL TIOBeginExperimentalOTAPreparation(NSError **error);
void TIOCancelExperimentalOTAPreparation(void);
void TIORefreshExperimentalOTAReport(void);
