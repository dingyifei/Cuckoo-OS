#import <Foundation/Foundation.h>
#import "GlassesVersion.h"
/* What the phone's picture of the glasses menu (MenuLens.h, MenuLayoutUI.m) may show, and what the tiles are called. Foundation only.
 * Rule: the picture never shows a tile the glasses may not have. It can show fewer: Muse (RayNeo adds it by the glasses' sales region)
 * and plug-in apps are not known to the phone and are never drawn. */
typedef NS_ENUM(NSInteger,TIOMenuList){
 TIOMenuListUnknown, /* not known which menu the glasses have: empty squares, no tile */
 TIOMenuListOld,     /* up to 1.0.6.11: seven stock tiles the phone knows, then ours */
 TIOMenuList10722,   /* 1.0.7.22: nine stock tiles, then ours */
};
enum {TIOMenuTileMusic=9};
/* system: what the version reply says (GlassesVersion.h). model: the tile version the glasses answered with on this visit of the page, 0 for
 * none. Either one is enough; if they contradict each other, one is from before an update, and the list is unknown. */
TIOMenuList TIOMenuListFor(TIOGlassesSystem system,NSUInteger model);
/* The tiles to draw, as picture ids (MenuLens.h) in menu order. tiles and hidden are the order read in that model (MenuLayout.h); nil when it
 * was not read, and then ours are left out. Unknown gives one full page of empty squares. */
NSArray<NSNumber *> *TIOMenuPictureTiles(TIOMenuList list,NSUInteger model,NSArray<NSNumber *> *tiles,NSUInteger hidden);
/* The index of the tile in focus: Music when it is drawn, else the first. */
NSUInteger TIOMenuPictureFocus(NSArray<NSNumber *> *tiles);
/* layout: 1 carousel, 2 or 3 rows. YES for a carousel with one tile at rest, as RayNeo's own on 1.0.7.22; also while the list is unknown. */
BOOL TIOMenuPictureSingle(TIOMenuList list,NSUInteger layout);
/* The line under the icon ("Playing · …") is in the picture only for the old carousel, and only for Music. On 1.0.7.22 it depends on our
 * firmware whether the glasses have one, so the picture leaves it out. */
BOOL TIOMenuPictureHasStatus(TIOMenuList list,NSUInteger layout,NSUInteger tile);
/* The string key of a tile's name: on 1.0.7.22 the name the glasses show, else the phone's older one. An empty square reads "Not read yet". */
NSString *TIOMenuTileKey(NSUInteger tile,TIOMenuList list);
