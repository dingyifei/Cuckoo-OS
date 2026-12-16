// Which tiles the phone's picture of the glasses menu may show, and their names (MenuPicture.h).
#import "MenuPicture.h"
#import "MenuLens.h"
#include <assert.h>

static NSArray<NSNumber *> *const None=nil;
static const TIOGlassesSystem Systems[]={TIOGlassesSystemUnknown,TIOGlassesSystemOld,TIOGlassesSystem10722};

static void Lists(void){
    enum {U=TIOMenuListUnknown,O=TIOMenuListOld,N=TIOMenuList10722};
    // Rows: the system not known, old, 1.0.7.22. Columns: no answer, then tile versions 1, 2 and 3.
    const TIOMenuList want[3][4]={{U,O,O,N},{O,O,O,U},{N,U,U,N}};
    for(unsigned s=0;s<3;s++)for(NSUInteger model=0;model<4;model++)assert(TIOMenuListFor(Systems[s],model)==want[s][model]);
    assert(TIOMenuListFor(TIOGlassesSystemUnknown,4)==U);   // a version this phone does not know
}

static void Tiles(void){
    NSArray *builtIn=@[@0,@1,@2,@3,@4,@5],*reversed=@[@5,@4,@3,@2,@1,@0];
    // 1.0.7.22: RayNeo's nine with Translation second, then ours.
    NSArray *nine=@[@0,@14,@1,@2,@3,@13,@4,@5,@6];
    assert([TIOMenuPictureTiles(TIOMenuList10722,3,builtIn,0) isEqual:([nine arrayByAddingObjectsFromArray:@[@7,@8,@9,@10,@11,@12]])]);
    assert([TIOMenuPictureTiles(TIOMenuList10722,3,reversed,0x03) isEqual:([nine arrayByAddingObjectsFromArray:@[@12,@11,@10,@9]])]);   // Display and Navigation hidden
    for(NSNumber *model in @[@0,@3])assert([TIOMenuPictureTiles(TIOMenuList10722,model.unsignedIntegerValue,None,0) isEqual:nine]);
    // An order that was read in another version, or that is not whole, is not this menu's.
    assert([TIOMenuPictureTiles(TIOMenuList10722,2,builtIn,0) isEqual:nine]&&[TIOMenuPictureTiles(TIOMenuList10722,0,builtIn,0) isEqual:nine]);
    assert([TIOMenuPictureTiles(TIOMenuList10722,3,@[@0,@1],0) isEqual:nine]);
    // Up to 1.0.6.11: the seven the phone knows; 1.0.6.11's fifth tile has no picture.
    NSArray *seven=@[@0,@1,@2,@3,@4,@5,@6];
    for(NSUInteger model=0;model<4;model++)assert([TIOMenuPictureTiles(TIOMenuListOld,model,None,0) isEqual:seven]);
    for(NSUInteger model=1;model<3;model++){
        assert([TIOMenuPictureTiles(TIOMenuListOld,model,builtIn,0) isEqual:([seven arrayByAddingObjectsFromArray:@[@7,@8,@9,@10,@11,@12]])]);
        assert([TIOMenuPictureTiles(TIOMenuListOld,model,reversed,0x04) isEqual:([seven arrayByAddingObjectsFromArray:@[@12,@11,@10,@8,@7]])]);   // Music hidden
    }
    assert([TIOMenuPictureTiles(TIOMenuListOld,3,builtIn,0) isEqual:seven]);
    // Not known: no tile at all, whatever else is at hand.
    NSArray *squares=@[@15,@15,@15,@15,@15,@15,@15,@15,@15];
    for(NSUInteger model=0;model<4;model++)assert([TIOMenuPictureTiles(TIOMenuListUnknown,model,builtIn,0) isEqual:squares]);
    // Each list can be drawn as it is, in every layout.
    for(NSArray<NSNumber *> *list in @[TIOMenuPictureTiles(TIOMenuList10722,3,builtIn,0),TIOMenuPictureTiles(TIOMenuListOld,2,builtIn,0),squares])
        for(NSUInteger layout=1;layout<=3;layout++){
            uint8_t ids[TIOMenuLensSlotMax];assert(list.count<=TIOMenuLensSlotMax);
            for(NSUInteger i=0;i<list.count;i++)ids[i]=list[i].unsignedCharValue;
            TIOMenuLensSlot slots[TIOMenuLensSlotMax];assert(TIOMenuLensSlots((TIOMenuLensLayout)layout,ids,list.count,TIOMenuPictureFocus(list),slots)>0);
        }
    // Music is in focus where it is drawn, else the first tile.
    assert(TIOMenuPictureFocus(TIOMenuPictureTiles(TIOMenuList10722,3,builtIn,0))==11&&TIOMenuPictureFocus(TIOMenuPictureTiles(TIOMenuListOld,2,builtIn,0))==9);
    assert(TIOMenuPictureFocus(nine)==0&&TIOMenuPictureFocus(squares)==0&&TIOMenuPictureFocus(@[])==0);
}

static void Carousel(void){
    for(NSUInteger layout=1;layout<=3;layout++){
        BOOL carousel=layout==1;
        assert(TIOMenuPictureSingle(TIOMenuList10722,layout)==carousel&&TIOMenuPictureSingle(TIOMenuListUnknown,layout)==carousel&&!TIOMenuPictureSingle(TIOMenuListOld,layout));
        // The song line: only up to 1.0.6.11, only in the carousel, only under Music.
        for(NSUInteger tile=0;tile<TIOMenuLensIconCount;tile++){
            assert(TIOMenuPictureHasStatus(TIOMenuListOld,layout,tile)==(carousel&&tile==9));
            assert(!TIOMenuPictureHasStatus(TIOMenuList10722,layout,tile)&&!TIOMenuPictureHasStatus(TIOMenuListUnknown,layout,tile));
        }
    }
}

static void Names(void){
    NSArray *now=@[@"menu.tile.voiceMemo",@"tmg4.tile.1",@"menu.tile.liveAnswers",@"menu.tile.todos",@"tmg4.tile.4",@"menu.tile.lifeLog",@"menu.tile.focus",
                   @"menu.tile.cuckooDisplay",@"menu.tile.cuckooNav",@"tmg4.tile.9",@"menu.tile.pomodoro",@"tmg4.tile.11",@"menu.tile.camera",
                   @"tmg4.tile.8",@"menu.tile.translation",@"menu.wheel.unread"];
    for(NSUInteger tile=0;tile<16;tile++){
        assert([TIOMenuTileKey(tile,TIOMenuList10722) isEqual:now[tile]]);
        NSString *before=tile<13?[NSString stringWithFormat:@"tmg4.tile.%lu",(unsigned long)tile]:now[tile];
        assert([TIOMenuTileKey(tile,TIOMenuListOld) isEqual:before]&&[TIOMenuTileKey(tile,TIOMenuListUnknown) isEqual:before]);
    }
    assert(!TIOMenuTileKey(16,TIOMenuList10722)&&!TIOMenuTileKey(16,TIOMenuListOld));
}

int main(int argc,char **argv){@autoreleasepool{
    (void)argc;(void)argv;
    Lists();
    Tiles();
    Carousel();
    Names();
    puts("MenuPicture PASS: no tile without a known menu, RayNeo's nine and ours on 1.0.7.22, the song line only up to 1.0.6.11");
}return 0;}
