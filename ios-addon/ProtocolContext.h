#import <Foundation/Foundation.h>
#import "FeatureList.h"
// Main-thread runtime context only. Neither a connected-state assertion nor a
// saved session. Each operation must still require its own device response.
void TIOProtocolObserveCall(id plugin,NSString *method,NSDictionary *args);
void TIOProtocolObserveEvent(NSDictionary *event);
// The gate. For our features, glasses that Cuckoo OS doesn't know aren't there: while it is closed, TIOProtocolPlugin() and
// TIOProtocolDevice() answer nil. It is open while the pair RayNeo sends to has an entry in the memory of known glasses
// (GlassesKnown.h), and always on a host that doesn't ask first (TIOHostAsksFirst). No message from the glasses opens it but the
// answer to a status question that the user tapped (TDGlassesAsk). Opening and closing post TIOProtocolDeviceDidChangeNotification.
BOOL TIOGlassesOpen(void);
// Closing it makes the features forget what still runs on the glasses, so the flash check would find them idle. The check given here
// is asked first, while they still know; one YES is kept until the app is closed. Main thread.
void TIOGlassesSetBusyCheck(BOOL(^running)(void));
BOOL TIOGlassesBusyAtClosing(void);
// RayNeo's connection, as every sender of ours takes it, under the sender's own name (FeatureList.h): nil until the stock app
// has used it, while that feature is off on this host and while the gate is closed.
id TIOProtocolPlugin(TIOFeature feature);
// The same connection on every host, for two files alone: Glasses runtime (TDPhoneBridge.m), which without features sends only its
// status question, and the installer reading (InstallerCheck.m), which sends only its own requests. package.test.mjs checks that.
id TIOProtocolStatusPlugin(void);
NSString *TIOProtocolDevice(void);
// The pair RayNeo sends to, known or not. Only for what must see glasses that aren't known yet: Glasses runtime, the hub's card,
// the version read for texts, and the firmware wizard (package.test.mjs holds the list).
NSString *TIOProtocolConnectedDevice(void);
// Why a pair (nil: any) isn't there for a feature, without naming the one that is connected: no-glasses, other-glasses or gate, as the
// list of map requests calls them (NavigationTrace.h). nil: it is there.
NSString *TIOProtocolWhyAbsent(NSString *pair);
NSDictionary *TIOProtocolRoute(NSInteger business);
extern NSString *const TIOProtocolDeviceDidChangeNotification;
// The glasses link as the stock app's own channel reports it: its bleStateChanged and mfiStateChanged events carry the
// device's isConnected. TIOProtocolDevice() is only the last device the stock app sent to, and stays set out of range.
// Unknown until the first such event in this process; up while any device reports connected.
// A link can be lost, and come back, without such an event. So for glasses that an event has named, other signs count too:
//  - A file that failed while its device says isConnected NO is a loss. RayNeo reports every file sent since the app was opened in one
//    burst then; the first one counts, and the rest change and post nothing.
//  - A message from the glasses, or a file delivered to them (unless its device says isConnected NO), is a link that is up.
//  - For 2 s after a loss or a return the signs count for nothing: they may still be about the link before. RayNeo's link events always count.
typedef NS_ENUM(NSInteger,TIOProtocolLink){TIOProtocolLinkUnknown=-1,TIOProtocolLinkDown=0,TIOProtocolLinkUp=1};
void TIOProtocolObserveLink(NSDictionary *event);   // every decoded rayneonet event, on the main thread
TIOProtocolLink TIOProtocolLinkState(void);
// While held says YES the signs count for nothing and only RayNeo's link events do. The channel hook holds them from the moment a firmware
// update is authorized: the lock reads a loss during an update as the first half of "the glasses have restarted" (TIOLockFlashWatch).
void TIOProtocolHoldLinkSigns(BOOL(^held)(void));
extern NSString *const TIOProtocolLinkDidChangeNotification;   // posted when TIOProtocolLinkState() changes
// Posted at every link event whose device does not say isConnected YES, also while others are up, and once at a loss that a failed file
// told; its object is that device's id.
extern NSString *const TIOProtocolGlassesLostNotification;
BOOL TIOProtocolSendBusiness(TIOFeature feature,NSInteger business,NSData *payload);
// The same over a connection the caller has from one of the two functions above; nil refuses.
BOOL TIOProtocolDeliver(id plugin,NSInteger business,NSData *payload);
// Version/device scoped, sanitized templates only. No payload text, paths,
// device identifiers, credentials, old session IDs or live-ready flags on disk.
NSDictionary *TIOProtocolTemplate(NSString *kind,NSString *device);
BOOL TIOProtocolSaveTemplate(NSString *kind,NSString *device,NSDictionary *value);
NSDictionary *TIOProtocolSanitize(NSString *kind,NSDictionary *value);
NSDictionary *TIOProtocolDefaultSubtitle(void);
