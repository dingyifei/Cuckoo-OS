// The list of feature names (FeatureList.h): which are on, and that only the full host has any.
#import "../FeatureList.h"
#import "../HostCompatibility.h"
#include <assert.h>

static NSUInteger Asked;
static NSString *Host = @"ios1037";
NSString *TIOHostProfile(void) { Asked++; return Host; }

int main(void) { @autoreleasepool {
    NSMutableSet *names = [NSMutableSet new], *on = [NSMutableSet new];
    for (TIOFeature f = 0; f < TIOFeatureCount; f++) {
        NSString *name = TIOFeatureName(f);
        assert(name.length && ![names containsObject:name]); [names addObject:name];
        if (TIOFeatureOnForProfile(f, @"ios1037")) [on addObject:name];
        // No other host has any feature, whatever its name looks like.
        for (id host in @[@"ios1021", @"ios1021-download", @"ios1037-download", @"ios1037 ", @"IOS1037", @"ios1038", @"", @1037]) assert(!TIOFeatureOnForProfile(f, host));
        assert(!TIOFeatureOnForProfile(f, nil));
    }
    assert(names.count == TIOFeatureCount);
    // The exact list for 1.0.37. Whoever switches a name on changes this line too.
    assert([on isEqual:([NSSet setWithArray:@[@"base", @"status", @"runtimeTools", @"pages", @"hubOverHost", @"flashCopy", @"glassesShell", @"headingProbe", @"screenshot", @"clench", @"crashRecord", @"sensorLog", @"notifCounts", @"lock", @"stayUnlocked", @"battery", @"chargeLimit", @"menu", @"board", @"display", @"apps", @"camera", @"focus", @"glassesLanguage", @"music", @"navigation", @"captions", @"voice", @"noNetwork", @"todoList", @"reminders", @"appleAI", @"knowledge", @"webSearch", @"assistantAudio", @"alwaysOn", @"recordings", @"localTranslation"]])]);
    // Off for good.
    for (NSString *never in @[@"todoCreate", @"imageUpload"]) assert([names containsObject:never] && ![on containsObject:never]);
    // A number outside the list is off and has no name.
    for (NSNumber *n in @[@(-1), @(TIOFeatureCount), @(NSIntegerMax)]) assert(!TIOFeatureOnForProfile(n.integerValue, @"ios1037") && !TIOFeatureName(n.integerValue));
    // The running host is asked once; a later change of the answer changes nothing.
    assert(TIOFeatureOn(TIOFeature_status) && !TIOFeatureOn(TIOFeature_todoCreate) && TIOHostAsksFirst() && Asked == 1);
    NSMutableArray *listed = [NSMutableArray new];
    for (TIOFeature f = 0; f < TIOFeatureCount; f++) if ([on containsObject:TIOFeatureName(f)]) [listed addObject:TIOFeatureName(f)];
    assert([TIOFeatureNamesOn() isEqual:[listed componentsJoinedByString:@","]]);
    Host = nil;
    assert(TIOFeatureOn(TIOFeature_status) && Asked == 1);
    puts("FeatureListTests: PASS");
} return 0; }
