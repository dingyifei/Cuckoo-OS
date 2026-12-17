// Which tiles the phone's picture of the glasses menu may show, and their names (MenuPicture.h).
#import "MenuPicture.h"
#import "MenuLens.h"
#import "TIOLanguage.h"
#include <assert.h>

static NSArray<NSNumber *> *const None=nil;
static const TIOGlassesSystem Systems[]={TIOGlassesSystemUnknown,TIOGlassesSystemOld,TIOGlassesSystem10722};

static void Lists(void){
    enum {U=TIOMenuListUnknown,O=TIOMenuListOld,N=TIOMenuList10722};
    // Rows: the system not known, old, 1.0.7.22. Columns: no answer, then tile versions 1 to 4.
    const TIOMenuList want[3][5]={{U,O,O,N,N},{O,O,O,U,U},{N,U,U,N,N}};
    for(unsigned s=0;s<3;s++)for(NSUInteger model=0;model<5;model++)assert(TIOMenuListFor(Systems[s],model)==want[s][model]);
    assert(TIOMenuListFor(TIOGlassesSystemUnknown,5)==U);   // a version this phone does not know
}

static void Tiles(void){
    NSArray *builtIn=@[@0,@1,@2,@3,@4,@5],*reversed=@[@5,@4,@3,@2,@1,@0];
    // 1.0.7.22: RayNeo's nine with Translation second, then ours.
    NSArray *nine=@[@0,@14,@1,@2,@3,@13,@4,@5,@6];
    assert([TIOMenuPictureTiles(TIOMenuList10722,3,builtIn,0) isEqual:([nine arrayByAddingObjectsFromArray:@[@7,@8,@9,@10,@11,@12]])]);
    assert([TIOMenuPictureTiles(TIOMenuList10722,3,reversed,0x03) isEqual:([nine arrayByAddingObjectsFromArray:@[@12,@11,@10,@9]])]);   // Display and Navigation hidden
    // Version 4 has our Tuner between the Focus timer and My Apps; no other version ever draws it.
    NSArray *seven4=@[@0,@1,@2,@3,@4,@5,@6],*sixteen=[nine arrayByAddingObjectsFromArray:@[@7,@8,@9,@10,@16,@11,@12]];
    assert([TIOMenuPictureTiles(TIOMenuList10722,4,seven4,0) isEqual:sixteen]&&sixteen.count==TIOMenuLensSlotMax);
    assert([TIOMenuPictureTiles(TIOMenuList10722,4,@[@6,@5,@4,@3,@2,@1,@0],0x21) isEqual:([nine arrayByAddingObjectsFromArray:@[@12,@16,@10,@9,@8]])]);   // Display and My Apps hidden
    assert([TIOMenuPictureTiles(TIOMenuList10722,4,seven4,0x10) isEqual:([nine arrayByAddingObjectsFromArray:@[@7,@8,@9,@10,@11,@12]])]);   // Tuner hidden
    assert([TIOMenuPictureTiles(TIOMenuList10722,3,seven4,0) isEqual:nine]&&[TIOMenuPictureTiles(TIOMenuList10722,4,builtIn,0) isEqual:nine]);   // an order of another version
    for(NSNumber *model in @[@0,@3,@4])assert([TIOMenuPictureTiles(TIOMenuList10722,model.unsignedIntegerValue,None,0) isEqual:nine]);
    // An order that was read in another version, or that is not whole, is not this menu's.
    assert([TIOMenuPictureTiles(TIOMenuList10722,2,builtIn,0) isEqual:nine]&&[TIOMenuPictureTiles(TIOMenuList10722,0,builtIn,0) isEqual:nine]);
    assert([TIOMenuPictureTiles(TIOMenuList10722,3,@[@0,@1],0) isEqual:nine]);
    // Up to 1.0.6.11: the seven the phone knows; 1.0.6.11's fifth tile has no picture.
    NSArray *seven=@[@0,@1,@2,@3,@4,@5,@6];
    for(NSUInteger model=0;model<5;model++)assert([TIOMenuPictureTiles(TIOMenuListOld,model,None,0) isEqual:seven]);
    for(NSUInteger model=1;model<3;model++){
        assert([TIOMenuPictureTiles(TIOMenuListOld,model,builtIn,0) isEqual:([seven arrayByAddingObjectsFromArray:@[@7,@8,@9,@10,@11,@12]])]);
        assert([TIOMenuPictureTiles(TIOMenuListOld,model,reversed,0x04) isEqual:([seven arrayByAddingObjectsFromArray:@[@12,@11,@10,@8,@7]])]);   // Music hidden
    }
    assert([TIOMenuPictureTiles(TIOMenuListOld,3,builtIn,0) isEqual:seven]);
    // Not known: no tile at all, whatever else is at hand.
    NSArray *squares=@[@15,@15,@15,@15,@15,@15,@15,@15,@15];
    for(NSUInteger model=0;model<5;model++)assert([TIOMenuPictureTiles(TIOMenuListUnknown,model,builtIn,0) isEqual:squares]);
    // Each list can be drawn as it is, in every layout.
    for(NSArray<NSNumber *> *list in @[TIOMenuPictureTiles(TIOMenuList10722,3,builtIn,0),sixteen,TIOMenuPictureTiles(TIOMenuListOld,2,builtIn,0),squares])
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
                   @"tmg4.tile.8",@"menu.tile.translation",@"menu.wheel.unread",@"menu.tile.tuner"];
    for(NSUInteger tile=0;tile<17;tile++){
        assert([TIOMenuTileKey(tile,TIOMenuList10722) isEqual:now[tile]]);
        NSString *before=tile<13?[NSString stringWithFormat:@"tmg4.tile.%lu",(unsigned long)tile]:now[tile];
        assert([TIOMenuTileKey(tile,TIOMenuListOld) isEqual:before]&&[TIOMenuTileKey(tile,TIOMenuListUnknown) isEqual:before]);
    }
    assert(!TIOMenuTileKey(17,TIOMenuList10722)&&!TIOMenuTileKey(17,TIOMenuListOld));
}

// Our six are called what the firmware of this tree calls them, the Tuner what the firmware with version 4 does (its TT_TILE_TUNER); RayNeo's nine what its 1.0.7.22 tables say, in English and Chinese.
static void Words(NSString *root){
    NSDictionary *stock=@{@0:@[@"Voice Memo",@"录音"],@14:@[@"Translation",@"翻译"],@1:@[@"Live Captions",@"实时字幕"],@2:@[@"Live Answers",@"有问必答"],
        @3:@[@"To-Dos",@"待办"],@13:@[@"Navigation",@"导航"],@4:@[@"Teleprompter",@"提词器"],@5:@[@"Life Log",@"全天智记"],@6:@[@"Focus",@"勿扰模式"],@16:@[@"Tuner",@"调音器"]};
    NSArray *languages=@[TIOLangEnglish,TIOLangChinese];
    for(NSNumber *tile in stock)for(NSUInteger i=0;i<2;i++)
        assert([TIOTextForLanguage(TIOMenuTileKey(tile.unsignedIntegerValue,TIOMenuList10722),languages[i]) isEqual:stock[tile][i]]);
    NSString *path=[root stringByAppendingPathComponent:@"../firmware/src/common-v1/tio_text.c"];
    NSString *source=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];assert(source.length);
    NSArray *ours=@[@"DISPLAY",@"NAVIGATION",@"MUSIC",@"FOCUS",@"APPS",@"CAMERA"];
    for(NSUInteger k=0;k<ours.count;k++){
        NSString *pattern=[NSString stringWithFormat:@"\\[TT_TILE_%@\\]=\"([^\"]+)\"",ours[k]];
        NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
        NSArray<NSTextCheckingResult *> *found=[re matchesInString:source options:0 range:NSMakeRange(0,source.length)];
        assert(found.count==2);   // the English table, then the Chinese one
        for(NSUInteger i=0;i<2;i++){
            NSString *name=[source substringWithRange:[found[i] rangeAtIndex:1]],*phone=TIOTextForLanguage(TIOMenuTileKey(7+k,TIOMenuList10722),languages[i]);
            name=[name stringByReplacingOccurrencesOfString:@"咕咕 " withString:@"咕咕"];   // this tree's firmware stays TMG26's, which writes a space there; TMG27 and the phone don't
            if(![phone isEqual:name]){fprintf(stderr,"%s: the glasses say %s, the phone %s\n",[ours[k] UTF8String],name.UTF8String,phone.UTF8String);exit(1);}
        }
    }
    for(NSString *lang in languages)for(NSString *key in @[@"menu.picture.unknown.a11y",@"menu.info.picture",@"menu.wheel.unread"])assert(![TIOTextForLanguage(key,lang) isEqual:key]);
}

int main(int argc,char **argv){@autoreleasepool{
    assert(argc==2);
    Lists();
    Tiles();
    Carousel();
    Names();
    Words(@(argv[1]));
    puts("MenuPicture PASS: no tile without a known menu, RayNeo's nine and ours on 1.0.7.22, the song line only up to 1.0.6.11");
}return 0;}
