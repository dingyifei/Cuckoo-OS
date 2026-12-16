#import <Foundation/Foundation.h>
#import "FeatureList.h"

/* The phone UI's places (docs/design-system) and every row on them. A page is named by a string: @"" is the root (Home on
 * the full host and with no profile, the one plain list on the download-only host), @"glasses" and @"settings" are
 * reached from Home (the status card and the gear), and a row whose key names a page opens it (@"developer" from
 * Settings). Where a control lives: it changes the glasses, Glasses; it changes the phone app or the assistant,
 * Settings; it only matters while one feature is in use, that feature's page. */
typedef NS_ENUM(NSInteger, TIOHubGroup) {
    TIOHubGroupTiles = 0,      /* Home: the function tiles, Home's only group */
    TIOHubGroupFirmware,       /* Glasses */
    TIOHubGroupOnGlasses,
    TIOHubGroupProtect,
    TIOHubGroupDetails,        /* Glasses' last group (no title): Battery details */
    TIOHubGroupAssistant,      /* Settings */
    TIOHubGroupVoice,
    TIOHubGroupPrivacy,
    TIOHubGroupApp,
    TIOHubGroupAbout,          /* Settings' last group (no title): About Turbo and Developer */
    TIOHubGroupLogs,           /* Developer */
    TIOHubGroupStatus,
    TIOHubGroupTests,
    TIOHubGroupLabs,
    TIOHubGroupTools,
    TIOHubGroupList,           /* the one plain list of the download-only and the 1.0.37 host (no title) */
};

FOUNDATION_EXPORT NSString *const TIOHubPageHome;        /* @"" */
FOUNDATION_EXPORT NSString *const TIOHubPageGlasses;     /* @"glasses" */
FOUNDATION_EXPORT NSString *const TIOHubPageSettings;    /* @"settings" */
FOUNDATION_EXPORT NSString *const TIOHubPageDeveloper;   /* @"developer" */

/* A row: key, localized title, SF Symbol icon, tint (the icon tile's colour as in TIODesignHubIcon: 0 Glasses,
 * 1 Assistant, 2 Media, 3 Developer), page, group (TIOHubGroup) and build code. */
/* The base rows (no host profile: the UI preview, the Mac tests, an unsupported app). */
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIOHubCatalog(void);
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIOHubSections(NSString *page);
/* Rows for a host profile (TIOHostProfile()). A download-only profile ("ios1021-download", "ios1037-download") gets only the stock firmware
 * export and the language row (and the wire log row in a TIO_WIRE_LOG build), as one plain list on the root page: no TMG
 * flash wizard, no feature rows, no other page. The full profile "ios1021" gets TIOHubCatalog() plus the firmware export
 * row under Developer > Tools. The full profile "ios1037" gets one plain list on the root page: the flash wizard, the language, the wire log
 * (TIO_WIRE_LOG build) and Glasses runtime, and no other page. Any other value gets TIOHubCatalog(). */
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIOHubCatalogForProfile(NSString *profile);

/* Every row belongs to one feature (FeatureList.h). The 1.0.37 host shows the rows whose feature is on there: as pages once
 * TIOFeature_pages is on, before that the recorder's short list. TIOHubRowsWhere is that paged catalog for any choice of
 * features; TIOHubFeatureOfKey is the row's feature, -1 for a key that is no row. */
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIOHubRowsWhere(BOOL (^on)(TIOFeature feature));
FOUNDATION_EXPORT NSInteger TIOHubFeatureOfKey(NSString *key);
/* The row's page sends to the glasses. On glasses Cuckoo OS doesn't know yet the hub asks before it opens one (ProtocolContext.h). */
FOUNDATION_EXPORT BOOL TIOHubKeyUsesGlasses(NSString *key);
/* YES when the root page is one plain list: the host then has no tiles, no gear and no other page, and only the keys of that list
 * open anything. */
FOUNDATION_EXPORT BOOL TIOHubIsFlat(NSString *profile);
/* The groups of one page in order: group, title ("" for none), footer ("" for none) and rows. Empty for a page that does
 * not exist on that host. */
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIOHubSectionsForProfile(NSString *page, NSString *profile);
FOUNDATION_EXPORT NSString *TIOHubGroupTitle(TIOHubGroup group);
FOUNDATION_EXPORT NSString *TIOHubGroupFooter(TIOHubGroup group);
/* The title a Home tile shows: the row's title, which fits one line, so a function has one name on every screen. */
FOUNDATION_EXPORT NSString *TIOHubTileTitle(NSDictionary *row);
/* The navigation title of a page: Turbo for the root, else the page's own name or the title of the row that opens it. */
FOUNDATION_EXPORT NSString *TIOHubPageTitle(NSString *page, NSString *profile);
/* The page a row is on, or nil when the host has no such row. */
FOUNDATION_EXPORT NSString *TIOHubPageOfKey(NSString *key, NSString *profile);
/* The pages a user passes from the root to reach a page, the root first and the page last; nil when the host has no
 * such page. */
FOUNDATION_EXPORT NSArray<NSString *> *TIOHubPathToPage(NSString *page, NSString *profile);

/* The text behind the root page's (i), and the line under the language choice. The 1.0.37 host has its own: its features are off, and
 * the choice there is for our pages only. */
FOUNDATION_EXPORT NSString *TIOHubAboutText(NSString *profile);
FOUNDATION_EXPORT NSString *TIOHubLanguageFooter(NSString *profile);

/* The value a row shows on the right: the current state in a word or two, never a description; nil for none. Bounded to
 * 40 composed characters (20 in Chinese), the ellipsis included. facts holds what the phone knows, in memory (Addon.m
 * reads it; nothing here asks the glasses):
 *   language        the stored UI language choice: auto, en or zh
 *   glassesLanguage the language flag link's status (TIOLanguageFlagStatus): a language only once the glasses confirmed it
 *   mode            NSNumber, the chosen responder
 *   model           the custom model's name
 *   searchKey, searchOn   NSNumber BOOLs: a TinyFish key is stored, web search is on
 *   knowledgeAgent  the agent answering knowledge queries, nil while the knowledge tools are off
 *   ttsSpeed        NSNumber, the voice speed multiplier
 *   history         NSNumber, answers in conversation memory
 *   aboutMe         the About me text
 *   hooks           NSNumber BOOL, the voice hooks are installed
 *   focusRemaining, focusMinutes   NSNumber: seconds left of a running focus timer, the timer's length
 *   languageStatus  the language flag link's state word (Developer page)
 *   text            a state another module already put in words (lock, charge limit, firmware wizard, export guard, wire log, Apple) */
FOUNDATION_EXPORT NSString *TIOHubValue(NSString *key, NSDictionary *facts);
