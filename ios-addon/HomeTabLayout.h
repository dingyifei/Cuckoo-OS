#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSString *TIOHomeTabName(NSString *label);
// Full touch-sized targets only. Collapse verified same-name descendants;
// never collapse unrelated full-button duplicates.
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIOHomeTabCandidates(NSArray<NSDictionary *> *hits);
// Pure validation: only the four observed official tabs, in order, near the
// bottom of a portrait viewport. An incomplete/ambiguous tree is not a tab bar.
FOUNDATION_EXPORT NSDictionary *TIOHomeTabLayout(NSArray<NSDictionary *> *nodes,double width,double height,double safeBottom);
// The bar's frame ({x,y,width,height}) for a window size and bottom inset; nil outside a portrait phone window.
FOUNDATION_EXPORT NSDictionary *TIOHomeTabFrame(double width,double height,double safeBottom);

// How the tray is drawn. Held: from the last validated layout, while the host's Semantics tree is empty.
typedef NS_ENUM(NSInteger,TIOHomeTabPresentation){TIOHomeTabHidden=0,TIOHomeTabHeld=1,TIOHomeTabValidated=2};
FOUNDATION_EXPORT NSString *TIOHomeTabPresentationName(TIOHomeTabPresentation presentation);
// A hold ends this many seconds after it began.
FOUNDATION_EXPORT const double TIOHomeTabHoldSeconds;
typedef struct{
    BOOL trayOn;                    // the stored "Turbo in the tab bar" switch (Settings > App)
    BOOL enabled,active,presented,keyboard,voiceOver,flutterRoot;   // enabled: no host tap went unconfirmed since launch
    NSUInteger semanticsNodes;      // Semantics nodes the walk of this pass found
    BOOL freshLayout;               // TIOHomeTabLayout accepted this pass's walk
    BOOL lastLayout;                // a last validated layout exists for this window size and inset
    BOOL coldStart;                 // this process has neither seen a published tree nor held the bar yet
    TIOHomeTabPresentation previous;
    double heldSeconds;             // since the current hold began (read only when previous is held)
}TIOHomeTabInputs;
typedef struct{
    TIOHomeTabPresentation presentation;
    BOOL fallback;                  // the floating Turbo button is shown
    BOOL frozen;                    // the app is not active: change nothing, walk nothing
    const char *state;              // a stable key for status and the state text
}TIOHomeTabDecision;
// With the switch off, every state is hidden ("tray-off") and the bar is taken out of the window; the floating button
// is shown unless a page or the keyboard covers the host, as with the switch on. With it on, the table is unchanged.
FOUNDATION_EXPORT TIOHomeTabDecision TIOHomeTabDecide(TIOHomeTabInputs inputs);

// The quick re-check chain (0, 100, 250, 500 ms, then every 250 ms, within the hold bound) goes on after a pass when
// this says so. A chain started by activation runs until the bar is validated, so a tree published in parts on return
// is re-checked quickly too; a chain started by entering a hold runs while the walk finds the tree empty.
FOUNDATION_EXPORT BOOL TIOHomeTabQuickContinues(BOOL fromActivation,BOOL walkedEmpty,TIOHomeTabPresentation presentation);

// A host-tab tap made while the bar is held waits for a validating walk at most this long.
FOUNDATION_EXPORT const double TIOHomeTabTapSeconds;
typedef NS_ENUM(NSInteger,TIOHomeTabTapAction){TIOHomeTabTapNone=0,TIOHomeTabTapKeep,TIOHomeTabTapDeliver,TIOHomeTabTapDrop};
// slot NSNotFound: no tap waiting. Deliver only in a pass whose own walk validated the bar.
FOUNDATION_EXPORT TIOHomeTabTapAction TIOHomeTabPendingTap(NSUInteger slot,double tappedAt,double now,TIOHomeTabPresentation presentation);

// The persisted last layout: {"version":1,"width","height","inset","titles":[four names]}. Built only from a layout
// TIOHomeTabLayout accepted; read back only for the same window size and inset and one of the official title sets.
FOUNDATION_EXPORT NSDictionary *TIOHomeTabStoredLayout(NSDictionary *layout,double width,double height,double safeBottom);
FOUNDATION_EXPORT NSArray<NSString *> *TIOHomeTabStoredTitles(id stored,double width,double height,double safeBottom);

// The trip badge on the TurboIO button. The tray reads the navigation notice's userInfo (NavigationNotice.h), never the
// service: YES while a trip runs, with its whole minutes left (1 or more; -1 when not known) or, for the 3 s between
// arrival and the trip's end, arrived (minutes -1). A time of 0 minutes is never taken.
FOUNDATION_EXPORT BOOL TIOHomeTabTripFromNotice(NSDictionary *userInfo,NSInteger *minutes,BOOL *arrived);
// "11 min" under an hour, "2 h" (to the nearest hour) from an hour on, "Arrived" once arrived; nil when the time is not
// known (or less than a minute).
FOUNDATION_EXPORT NSString *TIOHomeTabTripBadge(NSInteger minutes,BOOL arrived);
// The button's VoiceOver label: "Cuckoo" ("咕咕" in Chinese), or during a trip "Cuckoo, navigating, 11 minutes left", then "Cuckoo, you have arrived".
FOUNDATION_EXPORT NSString *TIOHomeTabTurboLabel(BOOL navigating,BOOL arrived,NSInteger minutes);
// The badge changes at most once a minute: YES when wanted should replace shown now. A badge that appears or goes away
// (a trip starts or ends) does so at once, and so does the arrived badge (arrived: wanted is it).
FOUNDATION_EXPORT const double TIOHomeTabBadgeSeconds;
FOUNDATION_EXPORT BOOL TIOHomeTabBadgeDue(NSString *shown,NSString *wanted,BOOL arrived,double shownAt,double now);

// ---- The floating Cuckoo button's own window (OwnWindow.m, Addon.m) ----
// One window of the scene, as the chooser sees it. ours: one of our windows (TIOOwnWindow: the REC pill, the button's window).
typedef struct{BOOL ours,key,hidden;double level,width,height;}TIOEntryWindowInfo;
// The host's window, never one of ours: the key window when it is shown and at the normal level (0); else the shown window at
// the normal level with the largest area. NSNotFound when there is none.
FOUNDATION_EXPORT NSUInteger TIOEntryHostIndex(const TIOEntryWindowInfo *windows,NSUInteger count);
// hostFound: the chooser found a window; presented: anything is presented on the host window's root (recorded only: the
// host's own UI may be presented over a native root, so it never hides the button); alert: the topmost presented controller
// is a UIAlertController; hubOpen: the top controller is inside our hub.
typedef struct{BOOL hostFound,presented,alert,hubOpen;}TIOEntryInputs;
// Why the button is shown or hidden: "shown", "no-host", "hub-open" or "alert" (never over a host dialog). Shown only for
// "shown", also while other controllers are presented.
FOUNDATION_EXPORT const char *TIOEntryState(TIOEntryInputs inputs);
// The button's window frame in the host window's coordinates: top right, below the safe top, 58 wide, hit high.
typedef struct{double x,y,width,height;}TIOEntryRect;
FOUNDATION_EXPORT TIOEntryRect TIOEntryFrame(double hostWidth,double safeTop,double hit);
