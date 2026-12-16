#import <Foundation/Foundation.h>
// Which Strix OS the connected glasses run, for texts only. It is the OsVersion of the last type-1 reply (the one
// RayNeo's own Software version page asks for), read as it passes; nothing is sent for it and nothing is stored on the
// phone. It decides nothing: the flash gate keeps its own read (ExperimentalOTAFlash.h). Main thread.
typedef NS_ENUM(NSInteger,TIOGlassesSystem){
    TIOGlassesSystemUnknown,   // no reply yet, the glasses left, or a version these texts were not checked on
    TIOGlassesSystemOld,       // 1.0.6.11 or earlier
    TIOGlassesSystem10722,     // 1.0.7.22
};
TIOGlassesSystem TIOGlassesSystemFromVersion(NSString *osVersion);   // "Strix OS 1.0.6.11" or "1.0.6.11"
void TIOGlassesVersionObserveEvent(NSDictionary *event);             // every messageReceived event, payload as NSData; tells GlassesKnown.h too
TIOGlassesSystem TIOGlassesSystemNow(void);
// The string key to show for `key` on that system. A key whose text is true only up to 1.0.6.11 has a second text that
// is true on every version, shown unless the system is known to be 1.0.6.11 or earlier. Any other key comes back as it is.
NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem system);
NSDictionary<NSString *,NSString *> *TIOGlassesTextTable(void);      // key -> its second text's key
