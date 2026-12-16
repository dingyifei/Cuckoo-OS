#import "FeatureList.h"
#import "HostCompatibility.h"

typedef struct {
    __unsafe_unretained NSString *name;
    BOOL on1021, on1037;
} TIOFeatureDefinition;

static const TIOFeatureDefinition Features[] = {
#define TIO_FEATURE_ROW(name, on1021, on1037) {@#name, on1021, on1037},
    TIO_FEATURES(TIO_FEATURE_ROW)
#undef TIO_FEATURE_ROW
};

static BOOL Listed(TIOFeature feature) { return feature >= 0 && feature < TIOFeatureCount; }

NSString *TIOFeatureName(TIOFeature feature) { return Listed(feature) ? Features[feature].name : nil; }

BOOL TIOFeatureOnForProfile(TIOFeature feature, NSString *profile) {
    if (!Listed(feature)) return NO;
    if ([profile isEqual:TIO_HOST_PROFILE_1021_FULL]) return Features[feature].on1021;
    if ([profile isEqual:TIO_HOST_PROFILE_1037_FULL]) return Features[feature].on1037;
    return NO;
}

BOOL TIOFeatureOn(TIOFeature feature) {
    static NSString *profile; static dispatch_once_t once;
    dispatch_once(&once, ^{ profile = [TIOHostProfile() copy]; });
    return TIOFeatureOnForProfile(feature, profile);
}
