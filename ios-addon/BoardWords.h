#import <Foundation/Foundation.h>
#include "BoardEdit.h"
#import "BoardLink.h"
#import "BoardSend.h"
#import "TDPhoneRun.h"
NS_ASSUME_NONNULL_BEGIN
/* The words of the Dashboard pages that depend on something: names of pages, blocks and settings, the line and the button at the bottom, the
 * questions, and what VoiceOver reads for the picture. Texts that never change are looked up where they are shown. Nothing here asks or
 * changes anything. All of it is in the language of the app; the names of tiles and pages are the words the glasses draw. */

#pragma mark Pages and blocks

/* pos counts from Main: -1 is the page left of it ("Left 1"), 1 the one right of it, 0 Main. */
NSString *TIOBoardPageName(int pos);
/* The number of a page from its side and index in the layout, for the above; `left` is how many pages are left of Main. */
int TIOBoardPagePosition(int side,int i,int left);
/* The page's own name as the glasses show it; empty without one and in a grid that shows none. */
NSString *TIOBoardPageTitle(const TIOBoardPage *page);
/* "2 × 4, 8 blocks" */
NSString *TIOBoardPageDetail(const TIOBoardPage *page);
/* The value of Main's row: the style of its clock, or "No clock". */
NSString *TIOBoardMainValue(const TIOBoardLayout *layout);
NSString *TIOBoardTitleName(unsigned title);         /* TB_TITLE_*; "None" for none */
BOOL TIOBoardGridNamed(unsigned grid);               /* the grid has a row for the page's name and the time */
NSString *TIOBoardGridName(unsigned grid);           /* "2 × 4" */
NSString *TIOBoardGridDetail(unsigned grid);         /* "2 rows, 4 columns", and whether there is a row for the name */
NSString *TIOBoardSizeName(unsigned rows,unsigned cols);
NSString *TIOBoardSizeDetail(unsigned rows,unsigned cols);
NSString *TIOBoardBlockName(unsigned type,unsigned arg);
NSString *TIOBoardBlockShort(unsigned type,unsigned arg);   /* for a cell where the name has no room; the name itself when there is no shorter one */
NSString *_Nullable TIOBoardBlockDetail(unsigned type,unsigned arg);
/* Why a kind can't be chosen for a cell: "Needs 2 × 2 empty cells". */
NSString *TIOBoardNoRoom(unsigned grid,unsigned type);
/* "Row 1, columns 1 to 2" */
NSString *TIOBoardCellName(unsigned row,unsigned col,unsigned rows,unsigned cols);
/* A cell of a page for VoiceOver: "Row 1, column 2, Prompter", or "…, Empty". */
NSString *TIOBoardCellSpoken(const TIOBoardPage *page,unsigned row,unsigned col);

#pragma mark Main and the controls

NSString *TIOBoardStyleName(unsigned style);         /* TB_STYLE_*; "As Main" for TB_STYLE_MAIN */
NSString *TIOBoardClockSizeName(unsigned size);
NSString *TIOBoardPositionName(unsigned pos);
NSString *_Nullable TIOBoardClockReason(TIOBoardClockFit fit);
NSString *TIOBoardItemName(unsigned item);           /* TB_ITEM_*, those with a switch on the page */
NSString *TIOBoardCountdownName(unsigned minutes);
/* The switched-on items of Main that the picture had no room for: shown and wanted as BoardLens.h gives them. */
unsigned TIOBoardItemsWithoutRoom(uint16_t shown,uint16_t wanted);
NSString *TIOBoardEndName(unsigned kind,unsigned arg);
NSString *_Nullable TIOBoardEndDetail(unsigned kind,unsigned arg);

#pragma mark The picture

/* What the picture shows, for VoiceOver. pos as above; shown: what Main has drawn (BoardLens.h). */
NSString *TIOBoardSpoken(const TIOBoardLayout *layout,int pos,uint16_t shown);
/* The line under it. approximate: a clock in it is drawn with the phone's font. */
NSString *TIOBoardCaption(int pos,BOOL approximate);

#pragma mark The line and the button at the bottom

typedef NS_ENUM(NSInteger,TIOBoardTone){TIOBoardToneQuiet,TIOBoardToneGood,TIOBoardToneWarn,TIOBoardToneBad};
/* What a press on the button does. */
typedef NS_ENUM(NSInteger,TIOBoardDo){
 TIOBoardDoSend,
 TIOBoardDoCancel,
 TIOBoardDoFirstAsk,    /* the hub's question to glasses that were never asked */
 TIOBoardDoAskStatus,   /* what these glasses can do */
 TIOBoardDoRead,        /* reads the layout; settles an open outcome first */
 TIOBoardDoFirmware,
 TIOBoardDoReset
};
/* Everything the line depends on. */
typedef struct {
 BOOL unasked;                  /* connected, but never asked by Cuckoo OS */
 TDInstall updating;            /* a firmware install, and where it stands */
 BOOL refused;                  /* the glasses answered what they can do with a refusal: folded, locked or busy with a page */
 BOOL canUpdate;                /* there is a page to update the firmware from */
 TIOBoardAbility ability;
 TIOBoardWork work;
 TIOBoardPhase phase;
 TIOBoardOutcome outcome;
 BOOL edited;                   /* the layout on the phone changed since that outcome */
 BOOL canCancel;
 NSUInteger step,steps;
 TIOBoardGuard guard;
 BOOL differs,builtIn,foreign,writeFailed;   /* as TIOBoardDraft has them */
 TIOBoardPlace place;           /* for Refused */
 int leftPages;                 /* of the layout that was refused */
} TIOBoardBarState;
@interface TIOBoardBarLook:NSObject
@property(nonatomic,copy) NSString *line;
@property(nonatomic,copy,nullable) NSString *symbol;   /* nil: a spinner */
@property(nonatomic) TIOBoardTone tone;
@property(nonatomic,copy) NSString *button;
@property(nonatomic) TIOBoardDo action;
@property(nonatomic) BOOL enabled,primary;
@end
/* The one place that decides which state wins. */
TIOBoardBarLook *TIOBoardBar(const TIOBoardBarState *state);
/* Why "Reset layout" can't be used now; nil when it can. */
NSString *_Nullable TIOBoardResetReason(const TIOBoardBarState *state);
/* The value of the row on the Glasses page; nil for none. */
NSString *_Nullable TIOBoardHubWord(TIOBoardGuard guard,BOOL differs);

#pragma mark Questions

@interface TIOBoardAsk:NSObject
@property(nonatomic,copy) NSString *title;
@property(nonatomic,copy,nullable) NSString *message;
@property(nonatomic,copy) NSArray<NSString *> *options;   /* one: a confirm with this button; two: a choice */
@property(nonatomic) BOOL destructive;
@end
/* nil when the page is empty: it goes without a question. */
TIOBoardAsk *_Nullable TIOBoardAskDelete(int pos,unsigned blocks);
TIOBoardAsk *_Nullable TIOBoardAskGrid(unsigned grid,unsigned gone);   /* nil when no block goes */
TIOBoardAsk *TIOBoardAskAdd(void);                                     /* left, right */
TIOBoardAsk *TIOBoardAskUndo(BOOL builtIn);                            /* builtIn: the glasses hold no layout, or it was never read */
TIOBoardAsk *TIOBoardAskReset(TIOBoardGuard guard);
/* What the link wants to know before a send. TwoLayouts: the glasses' layout, the phone's. */
TIOBoardAsk *_Nullable TIOBoardAskBeforeSend(TIOBoardQuestion question);
NS_ASSUME_NONNULL_END
