#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The weather and clock hold (C34). TMG21's font module hangs the glasses within seconds of the phone's weather and
// clock updates (business 15: current_weather_update, weather_update, clock_update), so the glasses restart every 24 s
// while the phone is connected. The hold keeps those three sends from the glasses until the connected glasses' build
// identity has been read on this connection and is not TMG21's. These are the pure rules; WeatherHold.m applies them.

// TMG21's build identity (the status sample's 32-byte build hash, as 64 lowercase hex digits).
FOUNDATION_EXPORT NSString *const TIOWeatherHoldTMG21Build;

// The held commands' names, in the order the stock app sends them.
FOUNDATION_EXPORT NSArray<NSString *> *TIOWeatherHoldCommands(void);

// The command a bridge call carries when it is one of the three: method rayneonet_sendMessage, businessId 15, a payload
// (NSData, or an object whose `data` is NSData) that is a protobuf message whose field 3 is UTF-8 JSON with a string
// "cmd" equal to one of TIOWeatherHoldCommands(). Anything else, malformed input included, gives nil.
FOUNDATION_EXPORT NSString *_Nullable TIOWeatherHoldCommandOf(id _Nullable method, id _Nullable arguments);

typedef NS_ENUM(NSInteger, TIOWeatherHoldVerdict) {
    TIOWeatherHoldUnknown = 0, // no build identity read on this connection yet: hold
    TIOWeatherHoldUnsafe,      // TMG21: hold for the whole connection
    TIOWeatherHoldSafe,        // any other identity: send, and release what was held
};
// nil or anything but 64 hex digits is Unknown; TMG21's identity (any case) is Unsafe; every other identity is Safe.
FOUNDATION_EXPORT TIOWeatherHoldVerdict TIOWeatherHoldVerdictForBuild(NSString *_Nullable build);
FOUNDATION_EXPORT NSString *TIOWeatherHoldVerdictName(TIOWeatherHoldVerdict verdict);

NS_ASSUME_NONNULL_END
