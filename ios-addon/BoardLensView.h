#import <UIKit/UIKit.h>
#include "BoardRecord.h"
#include "BoardLens.h"
/* The picture of one dashboard page as the glasses draw it (BoardLens.h), with example data and the phone's time. The clocks that the glasses
 * draw in RayNeo's own font are put on top in the phone's. One VoiceOver element that says what the page shows. Give it the width; its
 * height follows. */
@interface TIOBoardLensView:UIView
/* pos counts from Main as in BoardWords.h; scene is TIO_BOARD_LENS_IDLE, _BUSY or _ROUTE. Drawn again only when something in it changed. */
- (void)showLayout:(const TIOBoardLayout *)layout page:(int)pos scene:(unsigned)scene;
/* The same once more, for a time or a language that may have changed. */
- (void)refresh;
@property(nonatomic,readonly) int pos;
@property(nonatomic,readonly) TIOBoardLensResult result;   /* of the picture shown: what Main had room for, and the clocks drawn here */
@property(nonatomic,copy) NSDate *(^now)(void);            /* nil: the phone's clock */
@property(nonatomic,copy) void(^drew)(void);               /* the picture changed with the minute */
/* With it the picture can be swiped, and VoiceOver can step through the pages: 1 for the page to the right. */
@property(nonatomic,copy) void(^step)(int by);
@end
