#import <Foundation/Foundation.h>
#import "FeatureList.h"
// Main-thread runtime context only. Neither a connected-state assertion nor a
// saved session. Each operation must still require its own device response.
void TIOProtocolObserveCall(id plugin,NSString *method,NSDictionary *args);
void TIOProtocolObserveEvent(NSDictionary *event);
// RayNeo's connection, as every sender of ours takes it, under the sender's own name (FeatureList.h): nil until the stock app
// has used it, and always nil while that feature is off on this host.
id TIOProtocolPlugin(TIOFeature feature);
// The same connection on every host, for two files alone: Glasses runtime (TDPhoneBridge.m), which without features sends only its
// status question, and the installer reading (InstallerCheck.m), which sends only its own requests. package.test.mjs checks that.
id TIOProtocolStatusPlugin(void);
NSString *TIOProtocolDevice(void);
NSDictionary *TIOProtocolRoute(NSInteger business);
extern NSString *const TIOProtocolDeviceDidChangeNotification;
// The glasses link as the stock app's own channel reports it: its bleStateChanged and mfiStateChanged events carry the
// device's isConnected. TIOProtocolDevice() is only the last device the stock app sent to, and stays set out of range.
// Unknown until the first such event in this process; up while any device reports connected.
typedef NS_ENUM(NSInteger,TIOProtocolLink){TIOProtocolLinkUnknown=-1,TIOProtocolLinkDown=0,TIOProtocolLinkUp=1};
void TIOProtocolObserveLink(NSDictionary *event);   // every decoded rayneonet event, on the main thread
TIOProtocolLink TIOProtocolLinkState(void);
extern NSString *const TIOProtocolLinkDidChangeNotification;   // posted when TIOProtocolLinkState() changes
// Posted at every such event whose device does not say isConnected YES, also while others are up; its object is that device's id.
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
