#import "GlassesVersion.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "GlassesKnown.h"
static NSString *Device,*Version;
TIOGlassesSystem TIOGlassesSystemFromVersion(NSString *v){
    if(![v isKindOfClass:NSString.class])return TIOGlassesSystemUnknown;
    if([v hasPrefix:@"Strix OS "])v=[v substringFromIndex:9];
    if([v rangeOfString:@"^[0-9]{1,4}(\\.[0-9]{1,4}){3}$" options:NSRegularExpressionSearch].location==NSNotFound)return TIOGlassesSystemUnknown;
    if([v isEqual:@"1.0.7.22"])return TIOGlassesSystem10722;
    return [v compare:@"1.0.6.11" options:NSNumericSearch]!=NSOrderedDescending?TIOGlassesSystemOld:TIOGlassesSystemUnknown;
}
void TIOGlassesVersionObserveEvent(NSDictionary *e){
    static dispatch_once_t once;dispatch_once(&once,^{
        // An update restarts the glasses: a version read before the link dropped says nothing about the next one.
        [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){
            (void)n;if(TIOProtocolLinkState()!=TIOProtocolLinkUp)Device=Version=nil;}];
    });
    if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"] isEqual:@"messageReceived"])return;
    NSDictionary *m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@9])return;
    NSDictionary *f=TIOOTAFrame(m[@"payload"]);id j=[f[@"json"] isKindOfClass:NSDictionary.class]?f[@"json"]:nil,v=j[@"OsVersion"],d=m[@"deviceId"];
    // The memory of known glasses: their answer to the start of an install, and every version, also one that no package accepts.
    if([f[@"type"] isEqual:@4]&&[j[@"Result"] isEqual:@NO])TIOGlassesKnown.shared.startRefused=YES;
    if(![f[@"type"] isEqual:@1])return;
    [TIOGlassesKnown.shared versionRead:v pair:d];
    Device=Version=nil;   // each reply replaces the last one
    if([v isKindOfClass:NSString.class]&&[d isKindOfClass:NSString.class]){Device=[d copy];Version=[v copy];}
}
TIOGlassesSystem TIOGlassesSystemNow(void){return Device&&[Device isEqual:TIOProtocolConnectedDevice()]?TIOGlassesSystemFromVersion(Version):TIOGlassesSystemUnknown;}
NSDictionary<NSString *,NSString *> *TIOGlassesTextTable(void){return @{
    @"menu.info.layout":/*i18n:id*/@"menu.info.layout.any",
    @"menu.info.wheel":/*i18n:id*/@"menu.info.wheel.any",
    @"menu.wheel.footer":/*i18n:id*/@"menu.wheel.footer.any",
    @"bench.notes.tile.detail":/*i18n:id*/@"bench.notes.tile.detail.any",
    @"backup.info":/*i18n:id*/@"backup.info.any",
    @"backup.reason.none":/*i18n:id*/@"backup.reason.none.any",
    @"ota.install.after":/*i18n:id*/@"ota.install.after.any",
};}
NSString *TIOGlassesTextKey(NSString *key,TIOGlassesSystem system){
    // The menu's step is known to be the pages' step only on 1.0.7.22; "items per turn" alone is true everywhere.
    if([key isEqual:/*i18n:id*/@"menu.wheel.perTurn"])return system==TIOGlassesSystem10722?/*i18n:id*/@"menu.wheel.perTurn.pages":key;
    return system==TIOGlassesSystemOld?key:TIOGlassesTextTable()[key]?:key;
}
