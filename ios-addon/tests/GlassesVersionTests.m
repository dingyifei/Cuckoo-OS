// The Strix OS version read from RayNeo's own version reply, and the texts it picks (GlassesVersion.h).
#import "GlassesVersion.h"
#import "ProtocolContext.h"
#import "TIOLanguage.h"
#import "KnownForTests.h"
#include <assert.h>
BOOL TIOFeatureOn(TIOFeature feature){return NO;} BOOL TIOHostAsksFirst(void){return NO;}   // ProtocolContext.m asks it for senders; there are none here
static void V(NSMutableData *d,NSUInteger n){do{uint8_t b=n&127;n>>=7;if(n)b|=128;[d appendBytes:&b length:1];}while(n);}
static NSDictionary *Reply(NSUInteger business,NSUInteger type,id json,NSString *device){
    NSMutableData *d=[NSMutableData new];V(d,8);V(d,1);V(d,16);V(d,type);NSData *j=[NSJSONSerialization dataWithJSONObject:json options:0 error:nil];V(d,26);V(d,j.length);[d appendData:j];
    return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@(business),@"deviceId":device,@"payload":d}};
}
static void Link(BOOL up){TIOProtocolObserveLink(@{@"eventType":@"bleStateChanged",@"device":@{@"id":@"a",@"isConnected":@(up)}});}
int main(int argc,char **argv){@autoreleasepool{
    assert(argc==2);
    for(NSString *v in @[@"Strix OS 1.0.6.11",@"1.0.6.11",@"Strix OS 1.0.5.12",@"Strix OS 1.0.4.12"])assert(TIOGlassesSystemFromVersion(v)==TIOGlassesSystemOld);
    for(NSString *v in @[@"Strix OS 1.0.7.22",@"1.0.7.22"])assert(TIOGlassesSystemFromVersion(v)==TIOGlassesSystem10722);
    for(id v in @[@"",@"Strix OS 1.0.6.12",@"1.0.7.15",@"1.0.7.220",@"1.0.8.1",@"1.0.6",@"1.0.6.11 ",@"TMG26",@1,NSNull.null])assert(TIOGlassesSystemFromVersion(v)==TIOGlassesSystemUnknown);
    assert(TIOGlassesSystemFromVersion(nil)==TIOGlassesSystemUnknown);

    // Only a type-1 reply of the glasses in use counts, and each one replaces the last.
    id plugin=[NSObject new];NSDictionary *old=@{@"OsVersion":@"Strix OS 1.0.6.11",@"OtaValidationConfirmed":@YES},*new=@{@"OsVersion":@"Strix OS 1.0.7.22",@"OtaValidationConfirmed":@NO};
    assert(TIOGlassesSystemNow()==TIOGlassesSystemUnknown&&!TIOCardsRefusedByGlasses());   // the card pages stay while the system is unknown
    TIOGlassesVersionObserveEvent(Reply(9,1,old,@"a"));assert(TIOGlassesSystemNow()==TIOGlassesSystemUnknown);   // RayNeo has not sent to any glasses yet
    TIOProtocolObserveCall(plugin,@"rayneonet_sendMessage",@{@"deviceId":@"a"});assert(TIOGlassesSystemNow()==TIOGlassesSystemOld&&!TIOCardsRefusedByGlasses());
    TIOGlassesVersionObserveEvent(Reply(15,1,new,@"a"));TIOGlassesVersionObserveEvent(Reply(9,5,new,@"a"));assert(TIOGlassesSystemNow()==TIOGlassesSystemOld);
    TIOGlassesVersionObserveEvent(Reply(9,1,new,@"a"));assert(TIOGlassesSystemNow()==TIOGlassesSystem10722&&TIOCardsRefusedByGlasses());   // E3: 1.0.7.22 takes no card
    TIOGlassesVersionObserveEvent(Reply(9,1,@{},@"a"));assert(TIOGlassesSystemNow()==TIOGlassesSystemUnknown&&!TIOCardsRefusedByGlasses());
    TIOGlassesVersionObserveEvent(Reply(9,1,old,@"b"));assert(TIOGlassesSystemNow()==TIOGlassesSystemUnknown);   // other glasses
    for(id junk in @[@{},@[],@{@"eventType":@"messageReceived"},@{@"eventType":@"messageReceived",@"message":@{@"businessId":@9}}])TIOGlassesVersionObserveEvent(junk);
    // The link drops, as it does when an update restarts the glasses: unknown until the next reply.
    Link(YES);TIOGlassesVersionObserveEvent(Reply(9,1,old,@"a"));assert(TIOGlassesSystemNow()==TIOGlassesSystemOld);
    Link(NO);assert(TIOGlassesSystemNow()==TIOGlassesSystemUnknown);Link(YES);assert(TIOGlassesSystemNow()==TIOGlassesSystemUnknown);
    TIOGlassesVersionObserveEvent(Reply(9,1,new,@"a"));assert(TIOGlassesSystemNow()==TIOGlassesSystem10722);

    // The memory of known glasses hears every version, also one that no package accepts and one that isn't confirmed; from each pair.
    TIOGlassesKnown *known=TIOGlassesKnown.shared;
    TIOGlassesVersionObserveEvent(Reply(9,1,@{@"OsVersion":@"Strix OS 1.0.9.99",@"OtaValidationConfirmed":@NO},@"a"));
    TIOGlassesVersionObserveEvent(Reply(9,1,old,@"b"));
    assert([[known versionOf:@"a"] isEqual:@"Strix OS 1.0.9.99"]&&[[known versionOf:@"b"] isEqual:@"Strix OS 1.0.6.11"]&&[known.lastVersionPair isEqual:@"b"]);
    TIOGlassesVersionObserveEvent(Reply(15,1,new,@"a"));TIOGlassesVersionObserveEvent(Reply(9,5,new,@"a"));TIOGlassesVersionObserveEvent(Reply(9,1,@{@"OsVersion":@7},@"a"));
    assert([[known versionOf:@"a"] isEqual:@"Strix OS 1.0.9.99"]&&[known.lastVersionPair isEqual:@"b"]);
    // A link event and RayNeo's own disconnect take the version of that pair; a disconnect that names no pair takes all of them.
    Link(YES);assert([known versionOf:@"a"]);Link(NO);assert(![known versionOf:@"a"]&&[known versionOf:@"b"]);
    TIOProtocolObserveCall(plugin,@"rayneonet_disconnect",@{@"deviceId":@"b"});assert(![known versionOf:@"b"]);
    for(NSString *d in @[@"a",@"b"])TIOGlassesVersionObserveEvent(Reply(9,1,old,d));
    TIOProtocolObserveCall(plugin,@"rayneonet_sendMessage",@{@"deviceId":@"a"});assert([known versionOf:@"a"]&&[known versionOf:@"b"]);
    TIOProtocolObserveCall(plugin,@"rayneonet_disconnect",@{});assert(![known versionOf:@"a"]&&![known versionOf:@"b"]);
    // Two pairs, the calls as RayNeo makes them: they name the pair in a device map. The other pair's takes nothing from the pair in
    // use; its own forgets it, and so does one whose map has no id that can be read.
    for(NSString *method in @[@"rayneonet_disconnect",@"rayneonet_unbondDevice"]){
        for(id gone in @[@"a",@"",NSNull.null]){
            for(NSString *d in @[@"b",@"a"])TIOGlassesVersionObserveEvent(Reply(9,1,old,d));
            TIOProtocolObserveCall(plugin,@"rayneonet_sendMessage",@{@"deviceId":@"a"});
            TIOProtocolObserveCall(plugin,method,@{@"device":@{@"id":@"b",@"name":@"RayNeo"},@"connectType":NSNull.null});
            assert([TIOProtocolDevice() isEqual:@"a"]&&TIOProtocolStatusPlugin()==plugin&&[known versionOf:@"a"]&&![known versionOf:@"b"]&&TIOGlassesSystemNow()==TIOGlassesSystemOld);
            TIOProtocolObserveCall(plugin,method,@{@"device":@{@"id":gone,@"name":@"RayNeo"},@"connectType":NSNull.null});
            assert(!TIOProtocolDevice()&&!TIOProtocolStatusPlugin()&&![known versionOf:@"a"]);
        }
    }
    // The glasses' answer to the start of an install: only a refusal is kept, and it stays.
    for(NSDictionary *r in @[Reply(9,4,@{@"Result":@YES},@"a"),Reply(9,4,@{},@"a"),Reply(9,1,@{@"Result":@NO},@"a"),Reply(15,4,@{@"Result":@NO},@"a")]){TIOGlassesVersionObserveEvent(r);assert(!known.startRefused);}
    TIOGlassesVersionObserveEvent(Reply(9,4,@{@"Result":@NO},@"a"));assert(known.startRefused);
    TIOGlassesVersionObserveEvent(Reply(9,4,@{@"Result":@YES},@"a"));assert(known.startRefused);

    // Up to 1.0.6.11 every text is today's; on 1.0.7.22 and on an unknown version, the second one.
    NSDictionary *table=TIOGlassesTextTable();
    for(NSString *key in table){
        assert([TIOGlassesTextKey(key,TIOGlassesSystemOld) isEqual:key]);
        for(NSNumber *s in @[@(TIOGlassesSystemUnknown),@(TIOGlassesSystem10722)])assert([TIOGlassesTextKey(key,s.integerValue) isEqual:table[key]]&&![table[key] isEqual:key]);
    }
    NSString *turn=@"menu.wheel.perTurn";
    assert([TIOGlassesTextKey(turn,TIOGlassesSystemOld) isEqual:turn]&&[TIOGlassesTextKey(turn,TIOGlassesSystemUnknown) isEqual:turn]&&![TIOGlassesTextKey(turn,TIOGlassesSystem10722) isEqual:turn]);
    assert([TIOGlassesTextKey(@"menu.info.tiles",TIOGlassesSystem10722) isEqual:@"menu.info.tiles"]);

    // Both texts exist in every language and differ; the second one names the version it says something about.
    NSMutableDictionary *pairs=[table mutableCopy];pairs[turn]=TIOGlassesTextKey(turn,TIOGlassesSystem10722);
    for(NSString *key in pairs)for(NSString *lang in @[TIOLangEnglish,TIOLangChinese]){
        NSString *first=TIOTextForLanguage(key,lang),*second=TIOTextForLanguage(pairs[key],lang);
        assert(![second isEqual:pairs[key]]&&![second isEqual:first]);
        if(table[key]&&![key isEqual:@"ota.install.after"])assert([second containsString:@"1.0.7.22"]);
        // Glasses with older firmware stop at both ends and look the same from here, so the menu's help says what each does.
        if([key isEqual:@"menu.info.layout"])assert([second containsString:[lang isEqual:TIOLangChinese]?@"再转一次":@"next turn"]&&[second containsString:[lang isEqual:TIOLangChinese]?@"使用较旧的固件时":@"With older firmware"]);
    }

    // No page shows one of these texts without asking for the version: its key is only ever passed to TIOGlassesTextKey.
    NSString *root=@(argv[1]);NSUInteger pages=0;
    for(NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:nil]){
        if(![f hasSuffix:@".m"]||[f hasSuffix:@"Tests.m"]||[@[@"Localization.m",@"GlassesVersion.m"] containsObject:f])continue;
        NSString *s=[NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:f] encoding:NSUTF8StringEncoding error:nil];assert(s);
        s=[s stringByReplacingOccurrencesOfString:@"/*i18n:id*/" withString:@""];
        for(NSString *key in [table.allKeys arrayByAddingObject:turn]){
            NSString *literal=[NSString stringWithFormat:@"@\"%@\"",key];
            NSUInteger all=[s componentsSeparatedByString:literal].count-1,asked=[s componentsSeparatedByString:[@"TIOGlassesTextKey(" stringByAppendingString:literal]].count-1;
            if(all!=asked){fprintf(stderr,"%s shows %s without the glasses' version\n",f.UTF8String,key.UTF8String);return 1;}
            pages+=asked;
        }
    }
    assert(pages==table.count+1);
    puts("GlassesVersion PASS: the version reply of the glasses in use, cleared by a lost link, and the texts it picks");
}return 0;}
