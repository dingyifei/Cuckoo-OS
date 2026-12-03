#import <UIKit/UIKit.h>
#import "TIOKit.h"
NS_ASSUME_NONNULL_BEGIN

/* The parts of the Turbo pages that are not setting rows (Addon.m's TIOPanel draws the rows): the top of Home and of the
 * Glasses page, the About Turbo text and the Feature codes list. They take plain values; none of them talks to the
 * glasses. */

/* The table header of Home: the glasses status card, the running strips (empty until a feature puts one there), and the
 * function tiles under a Start heading. With tiles nil it is the card alone (the Glasses page, the download-only host). */
@interface TIOHubTop : UIView
- (instancetype)initWithInfo:(TIOKitGlassesInfo *)info tiles:(nullable NSArray<TIOKitTile *> *)tiles;
@property(nonatomic,strong,readonly) TIOKitGlassesCard *card;
@property(nonatomic,strong,readonly,nullable) TIOKitRunningStack *running;
@property(nonatomic,strong,readonly,nullable) TIOKitTileGrid *grid;
/* What runs now, one strip each. With none the strips take no room and the Start heading keeps a group's distance from
 * the card. */
- (void)setRunningItems:(NSArray<TIOKitRunningItem *> *)items;
@end

/* A page of help text with headings, as an (i) shows it (About Turbo). */
FOUNDATION_EXPORT UIViewController *TIOHubTextController(NSString *title, NSString *body);
/* Every row of the catalog that has a build code, its title and its code (Developer > Feature codes). */
FOUNDATION_EXPORT UIViewController *TIOHubCodesController(NSString *title, NSArray<NSDictionary *> *catalog);

NS_ASSUME_NONNULL_END
