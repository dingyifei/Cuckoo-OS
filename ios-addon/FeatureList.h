#import <Foundation/Foundation.h>

/* The one list of feature names, with one switch per name, for the one host our features run on (RayNeo AI 1.0.37). Every row,
 * sender, starter and reader of ours asks for its name here, so a feature is on or off in all its places at once. One name is
 * one thing the user can use alone.
 * The list says what our features may do on this host; whether they may send to the glasses that are connected is a
 * second question (the gate in ProtocolContext.h).
 *
 *   X(name, on)
 *
 * Switching a feature on or off is one commit that changes one word here. */
#define TIO_FEATURES(X) \
    X(base,             YES) /* wizard, language of our pages, wire log, about, developer, hook status, codes */ \
    X(status,           YES) /* Glasses runtime: the status question, from a tap */ \
    X(runtimeTools,     YES)  /* Glasses runtime: calibration and collection */ \
    X(pages,            YES)  /* Home, Glasses, Settings and Developer instead of one plain list */ \
    X(hubOverHost,      YES)  /* our pages lie over RayNeo's page, which stays in its window (TIOCreateTurboHub); NO: they take its place */ \
    X(flashCopy,        YES)  \
    X(glassesShell,     YES)  /* Developer > Glasses shell: read-only commands, sent only from a tap while its switch is on */ \
    X(headingProbe,      YES)  /* Developer > Heading test: stock's heading channel, started only from a tap */ \
    X(screenshot,       YES)  /* Developer > Glasses screenshot: one picture of what the glasses draw, asked for only by a tap */ \
    X(clench,           YES)  \
    X(crashRecord,      YES)  \
    X(sensorLog,        YES)  \
    X(notifCounts,      YES)  /* counts the notification copies the glasses send the phone; sends nothing */ \
    X(lock,             YES)  \
    X(stayUnlocked,     YES)  /* the lock page's switch, which sends by itself */ \
    X(battery,          YES)  \
    X(chargeLimit,      YES)  /* sends by itself */ \
    X(menu,             YES)  \
    X(display,          YES)  \
    X(apps,             YES)  \
    X(camera,           YES)  \
    X(focus,            YES)  \
    X(cards,            NO)  /* the dashboard editor, the developer dashboard, A2UI, the test bench's cards */ \
    X(board,            YES) /* the dashboard's layout: arranged here, sent on a tap */ \
    X(glassesLanguage,  YES)  \
    X(music,            YES)  \
    X(navigation,       YES)  \
    X(captions,         YES)  \
    X(voice,            YES)  \
    X(noNetwork,        YES)  \
    X(todoList,         YES)  \
    X(reminders,        YES) /* Apple Reminders as the glasses' to-do list; sends by itself once its page's switch is on */ \
    X(appleAI,          YES)  \
    X(knowledge,        YES)  \
    X(webSearch,        YES)  \
    X(assistantAudio,   YES)  \
    X(alwaysOn,         YES)  \
    X(recordings,       YES)  \
    X(localTranslation, YES)  \
    /* Off: RayNeo AI 1.0.37 changed under them, or this app turns them off. */ \
    X(todoCreate,       NO)  \
    X(imageUpload,      NO)

typedef NS_ENUM(NSInteger, TIOFeature) {
#define TIO_FEATURE_CASE(name, on) TIOFeature_##name,
    TIO_FEATURES(TIO_FEATURE_CASE)
#undef TIO_FEATURE_CASE
    TIOFeatureCount
};

/* Whether the feature is on in this process. The host is looked up once (TIOHostProfile: image and marker). */
FOUNDATION_EXPORT BOOL TIOFeatureOn(TIOFeature feature);
/* The same for a given host profile: only the full 1.0.37 host has features. Anything
 * else (the download-only build, an unknown app, nil) and any number outside the list is off. */
FOUNDATION_EXPORT BOOL TIOFeatureOnForProfile(TIOFeature feature, NSString *profile);
/* The name as it stands in the list, for tests and logs; nil for a number outside the list. */
FOUNDATION_EXPORT NSString *TIOFeatureName(TIOFeature feature);
/* Our features send nothing to glasses that Cuckoo OS doesn't know yet (the gate in ProtocolContext.h). NO only in the preview app,
 * which has no glasses, unless it is told which host to play. */
FOUNDATION_EXPORT BOOL TIOHostAsksFirst(void);
/* The names that are on in this process, for the load file: "all", or the names with commas, or "none". */
FOUNDATION_EXPORT NSString *TIOFeatureNamesOn(void);
