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

BOOL TIOHostAsksFirstForProfile(NSString *profile) { return ![profile isEqual:TIO_HOST_PROFILE_1021_FULL]; }

static NSString *Profile(void) {
    static NSString *profile; static dispatch_once_t once;
    dispatch_once(&once, ^{ profile = [TIOHostProfile() copy]; });
    return profile;
}

BOOL TIOFeatureOn(TIOFeature feature) {
#if TIO_UI_PREVIEW
    if (!Profile()) return Listed(feature);   // the preview app is no host; its pages show everything unless it is told which host to play
#endif
    return TIOFeatureOnForProfile(feature, Profile());
}

BOOL TIOHostAsksFirst(void) {
#if TIO_UI_PREVIEW
    if (!Profile()) return NO;
#endif
    return TIOHostAsksFirstForProfile(Profile());
}

NSString *TIOFeatureNamesOn(void) {
    NSMutableArray *names = [NSMutableArray new];
    for (TIOFeature f = 0; f < TIOFeatureCount; f++) if (TIOFeatureOn(f)) [names addObject:Features[f].name];
    return names.count == TIOFeatureCount ? @"all" : names.count ? [names componentsJoinedByString:@","] : @"none";
}
