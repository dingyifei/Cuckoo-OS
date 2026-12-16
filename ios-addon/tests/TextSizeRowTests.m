// The Text size row of the Glasses page and its list page (MenuLayoutUI.m) with the real UIKit (Mac Catalyst), the real link, codec and record;
// only the glasses and RayNeo's channel are simulated. What it pins: why the row is greyed; the row asks by itself what the glasses can do, so
// it works with the lock off; a size chosen in the list is Saved only once the glasses name it back, with Retry otherwise; the fast-turn level
// stays; and the Menu and wheel page, opened while a size is being saved, reads the layout once the shared link is free.
#include "../MenuLayoutUI.m"
#include "diagnostics.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- The glasses: the real codec on its two-bank file. Hold keeps the answers back, Full makes a write fail.
typedef struct {uint8_t p[2][20];int n[2];} Banks;
static Banks Stored;static BOOL Full,Hold;static TMLState State;static NSMutableArray<NSDictionary *> *Held;static NSMutableArray<NSNumber *> *Ops;
static int ReadBank(void *c,unsigned i,uint8_t *p,size_t cap){Banks *b=c;CHECK(b->n[i]<=(int)cap);memcpy(p,b->p[i],(size_t)b->n[i]);return b->n[i];}
static bool WriteBank(void *c,unsigned i,const uint8_t *p,size_t n){Banks *b=c;if(Full)return false;CHECK(n==20);memcpy(b->p[i],p,n);b->n[i]=20;return true;}
static const TMLIO IO={&Stored,ReadBank,WriteBank};
static void Glasses(NSDictionary *args){
 static uint32_t nonce=70;NSData *data=args[@"payload"];uint8_t raw[32],wire[74];TMLCommand q;if(!tml_uncarrier(data.bytes,data.length,raw,false))return;   // a question about the tiles
 CHECK(tml_decode(raw,32,&q));[Ops addObject:@(q.op)];unsigned result=tml_accept(&State,&q,1000,++nonce,true,&IO);tml_reply(raw,&State,&q,result);tml_carrier(wire,raw,true);
 NSDictionary *answer=@{@"eventType":@"messageReceived",@"message":@{@"deviceId":args[@"deviceId"],@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}};
 if(Hold)[Held addObject:answer];else TIOMenuLayoutConsume(answer);
}
static void Answer(void){Hold=NO;NSArray *held=[Held copy];[Held removeAllObjects];for(NSDictionary *e in held)TIOMenuLayoutConsume(e);}

// ---- RayNeo's channel
@interface FlutterStandardTypedData:NSObject @end
@implementation FlutterStandardTypedData +(id)typedDataWithBytes:(NSData *)d{return d;} @end
@interface FlutterMethodCall:NSObject @property(nonatomic) NSDictionary *args; @end
@implementation FlutterMethodCall +(id)methodCallWithMethodName:(NSString *)n arguments:(NSDictionary *)a{(void)n;FlutterMethodCall *c=[self new];c.args=a;return c;} @end
@interface Plugin:NSObject @end
@implementation Plugin -(void)handleMethodCall:(FlutterMethodCall *)c result:(id)r{(void)r;Glasses(c.args);} @end

// ---- What the page links to
static NSString *Device;static uint32_t Caps;static unsigned Asked;
NSString *const TIOProtocolLinkDidChangeNotification=@"link";
NSString *TIOProtocolDevice(void){return Device;} id TIOProtocolPlugin(TIOFeature f){(void)f;static Plugin *p;return p=p?:[Plugin new];} NSDictionary *TIOProtocolRoute(NSInteger b){return @{@"deviceId":Device?:@"",@"businessId":@(b)};}
TIOProtocolLink TIOProtocolLinkState(void){return TIOProtocolLinkUp;} void TIOProtocolObserveLink(NSDictionary *e){(void)e;}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
NSString *TDGlassesFirmware(void){return nil;} BOOL TDGlassesCapsRefresh(void){return NO;} uint32_t TDGlassesDetent(void){return 0;} uint32_t TDGlassesCaps(void){return Caps;}
void TIOGlassesLockHubRefresh(void){if(Device.length&&!Caps)Asked++;}   // GlassesLockUI.m: a status question, with the lock on or off
TIOGlassesSystem TIOGlassesSystemNow(void){return TIOGlassesSystem10722;} NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem s){(void)s;return key;}
void TIOAttachInfo(UIViewController *vc,NSString *t,NSString *b){(void)vc;(void)t;(void)b;}
void TIOConfirm(UIViewController *h,NSString *t,NSString *m,NSString *a,BOOL d,void(^go)(void)){(void)h;(void)t;(void)m;(void)a;(void)d;(void)go;}
void TIOStyleResearchTable(UITableViewController *c){(void)c;} void TIOStyleResearchCell(UITableViewCell *c){(void)c;}
UINavigationController *TIOCreateTurboHub(UIViewController *root){return [[UINavigationController alloc]initWithRootViewController:root];}

static unsigned KeptLevel(void){TMLStored s=tml_load(&IO);return tml_fast(&s);}
static unsigned KeptSize(void){TMLStored s=tml_load(&IO);return tml_text(&s);}
static void Pick(NSInteger size){   // as a tap in the list page
 TIOKitChoiceController *list=(TIOKitChoiceController *)TIOTextSizeChoiceController();[list loadViewIfNeeded];
 CHECK([list isKindOfClass:TIOKitChoiceController.class]&&[list.title isEqual:@"Text size"]&&[[list.model.choices valueForKey:@"title"] isEqual:(@[@"Small",@"Medium"])]&&[TIOTextSizeValue() isEqual:list.model.choices[(NSUInteger)list.model.current].title]);
 CHECK([list tableView:list.tableView titleForFooterInSection:0].length);[list tableView:list.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:size inSection:0]];
}

int main(void){@autoreleasepool{
 TIOSetUILanguageOverride(@"en");TIOMenuLayoutSetCapsSource(^uint32_t{return Caps;});Held=[NSMutableArray new];Ops=[NSMutableArray new];
 __block unsigned told=0;[NSNotificationCenter.defaultCenter addObserverForName:TIOTextSizeDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;told++;}];
 TMLStored s=tml_load(&IO);CHECK(tml_store_knob(&IO,&s,2,0,TML_FAST_STRONG+1));
 // Greyed, with why. Glasses that never said what they can do are asked that, and nothing else.
 TIOTextSizeRead();CHECK([TIOTextSizeUnavailableReason() isEqual:TIOKitUnavailableReason(TIOKitUnavailableNotConnected)]&&!TIOTextSizeValue()&&!Asked&&!Ops.count);
 Device=@"g";TIOTextSizeRead();CHECK([TIOTextSizeUnavailableReason() isEqual:TIOText(@"menu.wheel.unread")]&&Asked==1&&!Ops.count);
 Caps=TD_CAPS_TMG24|TD_CAP_KNOB_FAST;TIOTextSizeRead();CHECK([TIOTextSizeUnavailableReason() isEqual:TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware)]&&Asked==1&&!Ops.count);
 // Glasses with the size: one read brings it.
 Caps=TD_CAPS_SENT;CHECK([TIOTextSizeUnavailableReason() isEqual:TIOText(@"menu.wheel.unread")]);TIOTextSizeRead();TIOTextSizeRead();
 CHECK([Ops isEqual:@[@(TML_QUERY)]]&&!TIOTextSizeUnavailableReason()&&[TIOTextSizeValue() isEqual:@"Medium"]&&TIOTextSizeSaveState()==TIOKitSaveNone&&told==1);
 // Chosen: Sending until the glasses name it back, then Saved. The fast-turn level stays.
 Hold=YES;Pick(TML_TEXT_SMALL);CHECK(TIOTextSizeSaveState()==TIOKitSaveSending&&[TIOTextSizeValue() isEqual:@"Small"]);
 Answer();CHECK(TIOTextSizeSaveState()==TIOKitSaveSaved&&[TIOTextSizeValue() isEqual:@"Small"]&&KeptSize()==TML_TEXT_SMALL&&KeptLevel()==TML_FAST_STRONG&&told>=3);
 TIOSetUILanguageOverride(@"zh");CHECK([TIOTextSizeValue() isEqual:@"小"]);TIOSetUILanguageOverride(@"en");
 // The glasses cannot store it: Not saved, with the size that was chosen, and Retry sends it again.
 Full=YES;Pick(TML_TEXT_MEDIUM);CHECK(TIOTextSizeSaveState()==TIOKitSaveFailed&&[TIOTextSizeValue() isEqual:@"Medium"]&&KeptSize()==TML_TEXT_SMALL);
 Full=NO;TIOTextSizeRetry();CHECK(TIOTextSizeSaveState()==TIOKitSaveSaved&&KeptSize()==TML_TEXT_MEDIUM&&KeptLevel()==TML_FAST_STRONG);
 // The Menu and wheel page while a size is on its way: no second question over it, then its own read; both settings show.
 TIOTextSizeRead();[Link() query:nil];[Ops removeAllObjects];Hold=YES;Pick(TML_TEXT_SMALL);CHECK([Ops isEqual:@[@(TML_SET)]]);
 TIOMenuLayoutUI *page=[[TIOMenuLayoutUI alloc]initWithStyle:UITableViewStyleInsetGrouped];[page loadViewIfNeeded];[page viewWillAppear:NO];[page viewDidAppear:NO];[page tick];
 CHECK(Ops.count==1&&page.layoutWanted);Answer();CHECK(TIOTextSizeSaveState()==TIOKitSaveSaved);
 [page tick];CHECK([Ops isEqual:(@[@(TML_SET),@(TML_QUERY)])]&&!page.layoutWanted&&page.known==2&&page.saved==TIOMenuLayoutSaveNone&&Link().ready&&[page fastShown]==TML_FAST_STRONG);
 // A level set there leaves the size.
 [page stopTileRefresh];page.fastPick=TML_FAST_OFF;page.fastWaits=YES;[page sendFast];CHECK(page.fastSave==TIOKitSaveSaved&&KeptLevel()==TML_FAST_OFF&&KeptSize()==TML_TEXT_SMALL&&[TIOTextSizeValue() isEqual:@"Small"]);
 [page viewWillDisappear:NO];[page viewDidDisappear:NO];
 // Other glasses: the size of the ones before is not theirs.
 Device=@"h";CHECK([TIOTextSizeUnavailableReason() isEqual:TIOText(@"menu.wheel.unread")]&&!TIOTextSizeValue()&&TIOTextSizeSaveState()==TIOKitSaveNone);
 printf("PASS: text size row: why it is greyed, asked for, chosen, saved, retried, beside the fast-turn level (%u checks)\n",Checks);
}return 0;}
