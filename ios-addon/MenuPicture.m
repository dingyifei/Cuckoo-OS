#import "MenuPicture.h"
#import "MenuLens.h"
#include "tile_models.h"
TIOMenuList TIOMenuListFor(TIOGlassesSystem system,NSUInteger model){
 TIOMenuList said=system==TIOGlassesSystem10722?TIOMenuList10722:system==TIOGlassesSystemOld?TIOMenuListOld:TIOMenuListUnknown;
 TIOMenuList answered=model==3||model==4?TIOMenuList10722:model==1||model==2?TIOMenuListOld:TIOMenuListUnknown;
 if(!said||!answered)return said?:answered;
 return said==answered?said:TIOMenuListUnknown;
}
/* RayNeo's own nine on 1.0.7.22, in its built-in order: Voice Memo, Translation, Live Captions, Live Answers, To-Dos, Navigation, Teleprompter,
 * Life Log, Focus. The same nine in every language. */
static const uint8_t Stock10722[]={0,TIOMenuLensTranslation,1,2,3,TIOMenuLensStockNavigation,4,5,6};
NSArray<NSNumber *> *TIOMenuPictureTiles(TIOMenuList list,NSUInteger model,NSArray<NSNumber *> *tiles,NSUInteger hidden){
 NSMutableArray<NSNumber *> *out=[NSMutableArray new];
 if(list==TIOMenuListUnknown){for(unsigned i=0;i<9;i++)[out addObject:@(TIOMenuLensUnknown)];return out;}
 const TIOTileModel *m=TIOMenuListFor(TIOGlassesSystemUnknown,model)==list?TIOTileModelFor((unsigned)model):NULL; /* NULL: no answer in this list's version */
 if(list==TIOMenuList10722)for(unsigned i=0;i<sizeof Stock10722;i++)[out addObject:@(Stock10722[i])];
 else if(!m)for(unsigned i=0;i<7;i++)[out addObject:@(i)]; /* the seven that every version up to 1.0.6.11 has */
 else for(unsigned i=0;i<m->stock;i++){unsigned picture=TIOTilePicture(m->version,i);if(picture!=TIO_TILE_NO_PICTURE)[out addObject:@(picture)];}
 if(!m||tiles.count!=m->ours)return out;
 for(NSNumber *tile in tiles){
  NSUInteger k=tile.unsignedIntegerValue;if(k>=m->ours||(hidden&(1u<<k)))continue;
  unsigned picture=TIOTilePicture(m->version,m->stock+(unsigned)k);if(picture!=TIO_TILE_NO_PICTURE)[out addObject:@(picture)];
 }
 return out;
}
NSUInteger TIOMenuPictureFocus(NSArray<NSNumber *> *tiles){NSUInteger i=[tiles indexOfObject:@(TIOMenuTileMusic)];return i==NSNotFound?0:i;}
BOOL TIOMenuPictureSingle(TIOMenuList list,NSUInteger layout){return layout==TIOMenuLensCarousel&&list!=TIOMenuListOld;}
BOOL TIOMenuPictureHasStatus(TIOMenuList list,NSUInteger layout,NSUInteger tile){return layout==TIOMenuLensCarousel&&list==TIOMenuListOld&&tile==TIOMenuTileMusic;}
NSString *TIOMenuTileKey(NSUInteger tile,TIOMenuList list){
 static NSString *const old[]={@"tmg4.tile.0",@"tmg4.tile.1",@"tmg4.tile.2",@"tmg4.tile.3",@"tmg4.tile.4",@"tmg4.tile.5",@"tmg4.tile.6",@"tmg4.tile.7",@"tmg4.tile.8",@"tmg4.tile.9",@"tmg4.tile.10",@"tmg4.tile.11",@"tmg4.tile.12"};
 static NSString *const now[]={
  /*i18n:id*/@"menu.tile.voiceMemo",/*i18n:id*/@"tmg4.tile.1",/*i18n:id*/@"menu.tile.liveAnswers",/*i18n:id*/@"menu.tile.todos",/*i18n:id*/@"tmg4.tile.4",
  /*i18n:id*/@"menu.tile.lifeLog",/*i18n:id*/@"menu.tile.focus",/*i18n:id*/@"menu.tile.cuckooDisplay",/*i18n:id*/@"menu.tile.cuckooNav",/*i18n:id*/@"tmg4.tile.9",
  /*i18n:id*/@"menu.tile.pomodoro",/*i18n:id*/@"tmg4.tile.11",/*i18n:id*/@"menu.tile.camera",
  /*i18n:id*/@"tmg4.tile.8",/*i18n:id*/@"menu.tile.translation",/*i18n:id*/@"menu.wheel.unread",/*i18n:id*/@"menu.tile.tuner"};
 _Static_assert(sizeof now/sizeof*now==TIOMenuLensIconCount,"one name per outline");
 if(tile>=TIOMenuLensIconCount)return nil;
 return list==TIOMenuList10722||tile>=sizeof old/sizeof*old?now[tile]:old[tile];
}
