#import <Foundation/Foundation.h>
// Host-only providers for executing the unchanged phone OTA policy offline.
NSString *TMG4Home(void);
NSTimeInterval TMG4Now(void);
NSDictionary *TMG4HostInfo(void);
NSDictionary *TMG4Prefs(void);
BOOL TDPPhonePauseForOTA(void);
// Main executable header seam (the full-host and download-only tests substitute it).
struct mach_header;
const struct mach_header *TMG4MainImage(void);
// The host route-file check (test.py's ios1037-full-guard feed seam; only FullHostGuardTests.m defines it).
BOOL TMG4RouteFileMatches(NSString *file, NSString *profile);
