#import <Foundation/Foundation.h>

/* The one list of feature names, with one switch per name and host. Every row, sender, starter and reader of ours asks for
 * its name here, so a feature is on or off in all its places at once. One name is one thing the owner can use alone.
 * The list says what our features may do on this host; whether they may send to the glasses that are connected is a
 * second question (the gate in ProtocolContext.h).
 *
 *   X(name, on RayNeo AI 1.0.21, on RayNeo AI 1.0.37)
 *
 * Switching a feature on for 1.0.37 is one commit that changes one NO here. */
#define TIO_FEATURES(X) \
    X(base,             YES, YES) /* wizard, language of our pages, wire log, about, developer, hook status, codes */ \
    X(status,           YES, YES) /* Glasses runtime: the status question, from a tap */ \
    X(runtimeTools,     YES, YES)  /* Glasses runtime: calibration and collection */ \
    X(pages,            YES, YES)  /* Home, Glasses, Settings and Developer instead of one plain list */ \
    X(flashCopy,        YES, YES)  \
    X(glassesShell,     YES, YES)  /* Developer > Glasses shell: read-only commands, sent only from a tap while its switch is on */ \
    X(clench,           YES, YES)  \
    X(crashRecord,      YES, YES)  \
    X(sensorLog,        YES, YES)  \
    X(notifCounts,      YES, YES)  /* counts the notification copies the glasses send the phone; sends nothing */ \
    X(lock,             YES, YES)  \
    X(stayUnlocked,     YES, YES)  /* the lock page's switch, which sends by itself */ \
    X(battery,          YES, YES)  \
    X(chargeLimit,      YES, YES)  /* sends by itself */ \
    X(menu,             YES, YES)  \
    X(display,          YES, YES)  \
    X(apps,             YES, YES)  \
    X(camera,           YES, YES)  \
    X(focus,            YES, YES)  \
    X(cards,            YES, NO)  /* the dashboard editor, the developer dashboard, A2UI, the test bench's cards */ \
    X(glassesLanguage,  YES, YES)  \
    X(music,            YES, YES)  \
    X(navigation,       YES, YES)  \
    X(captions,         YES, YES)  \
    X(voice,            YES, YES)  \
    X(noNetwork,        YES, YES)  \
    X(todoList,         YES, YES)  \
    X(reminders,        YES, YES) /* Apple Reminders as the glasses' to-do list; sends by itself once its page's switch is on */ \
    X(appleAI,          YES, YES)  \
    X(knowledge,        YES, YES)  \
    X(webSearch,        YES, YES)  \
    X(assistantAudio,   YES, YES)  \
    X(alwaysOn,         YES, YES)  \
    X(recordings,       YES, YES)  \
    X(localTranslation, YES, YES)  \
    /* Never in C41: the host app changed under them, or they are off by decision. */ \
    X(tray,             YES, NO)  \
    X(todoCreate,       YES, NO)  \
    X(imageUpload,      YES, NO)

typedef NS_ENUM(NSInteger, TIOFeature) {
#define TIO_FEATURE_CASE(name, on1021, on1037) TIOFeature_##name,
    TIO_FEATURES(TIO_FEATURE_CASE)
#undef TIO_FEATURE_CASE
    TIOFeatureCount
};

/* Whether the feature is on in this process. The host is looked up once (TIOHostProfile: image and marker). */
FOUNDATION_EXPORT BOOL TIOFeatureOn(TIOFeature feature);
/* The same for a given host profile: the full 1.0.21 host has its column, the full 1.0.37 host has the other one, anything
 * else (download-only builds, an unknown app, nil) and any number outside the list is off. */
FOUNDATION_EXPORT BOOL TIOFeatureOnForProfile(TIOFeature feature, NSString *profile);
/* The name as it stands in the list, for tests and logs; nil for a number outside the list. */
FOUNDATION_EXPORT NSString *TIOFeatureName(TIOFeature feature);
/* On this host our features send nothing to glasses that Cuckoo OS doesn't know yet (the gate in ProtocolContext.h). 1.0.21: no. */
FOUNDATION_EXPORT BOOL TIOHostAsksFirst(void);
FOUNDATION_EXPORT BOOL TIOHostAsksFirstForProfile(NSString *profile);
/* The names that are on in this process, for the load file: "all", or the names with commas, or "none". */
FOUNDATION_EXPORT NSString *TIOFeatureNamesOn(void);
