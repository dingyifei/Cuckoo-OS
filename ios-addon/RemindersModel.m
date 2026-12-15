#import "RemindersModel.h"
#import "TodoCodec.h"
#import <CommonCrypto/CommonDigest.h>
#import <CoreFoundation/CoreFoundation.h>

const NSUInteger TIORemindersOpenCap=999;
const NSUInteger TIORemindersDoneCap=99;
static const NSUInteger kTitleChars=200,kTitleUnits=240,kTitleBytes=800;
static const NSUInteger kIDMax=1024,kMapMax=2000;

static NSData *SortedJSON(id o){
    if(![NSJSONSerialization isValidJSONObject:o])return nil;
    return [NSJSONSerialization dataWithJSONObject:o options:NSJSONWritingSortedKeys|NSJSONWritingWithoutEscapingSlashes error:nil];
}
static NSString *Hex(const unsigned char *md,NSUInteger n){NSMutableString *s=[NSMutableString string];for(NSUInteger i=0;i<n;i++)[s appendFormat:@"%02x",md[i]];return s;}
unsigned long long TIORemindersEventID(NSString *key){
    NSData *d=[[@"tio-reminder:" stringByAppendingString:key?:@""] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char md[CC_SHA256_DIGEST_LENGTH];CC_SHA256(d.bytes,(CC_LONG)d.length,md);
    unsigned long long v=0;for(int i=0;i<8;i++)v=(v<<8)|md[i];
    v&=(1ULL<<53)-1;return v?v:1;
}
static NSCharacterSet *Blank(void){
    static NSCharacterSet *set;static dispatch_once_t once;
    dispatch_once(&once,^{
        // C0 and C1 controls, line and paragraph breaks, and spaces. Not the format characters (Cf): a zero-width
        // joiner holds an emoji sequence together.
        NSMutableCharacterSet *m=[NSMutableCharacterSet characterSetWithRange:NSMakeRange(0,0x20)];
        [m addCharactersInRange:NSMakeRange(0x7f,0x21)];
        [m formUnionWithCharacterSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        set=[m copy];
    });
    return set;
}
NSString *TIORemindersClampTitle(NSString *title){
    if(![title isKindOfClass:NSString.class])return nil;
    NSMutableArray *words=[NSMutableArray array];
    for(NSString *w in [title componentsSeparatedByCharactersInSet:Blank()])if(w.length)[words addObject:w];
    NSString *flat=[words componentsJoinedByString:@" "];
    if(!flat.length)return nil;
    __block NSUInteger chars=0,units=0,bytes=0,end=0;
    [flat enumerateSubstringsInRange:NSMakeRange(0,flat.length) options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *c,NSRange r,__unused NSRange e,BOOL *stop){
        NSUInteger b=[c lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if(chars+1>kTitleChars||units+r.length>kTitleUnits||bytes+b>kTitleBytes){*stop=YES;return;}
        chars++;units+=r.length;bytes+=b;end=NSMaxRange(r);
    }];
    NSString *cut=[[flat substringToIndex:end] stringByTrimmingCharactersInSet:Blank()];
    return cut.length?cut:nil;
}
static BOOL IsBool(id v){return [v isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)v)==CFBooleanGetTypeID();}
static BOOL IsInteger(id v){return [v isKindOfClass:NSNumber.class]&&!IsBool(v)&&!CFNumberIsFloatType((__bridge CFNumberRef)v);}
static BOOL OptionalDate(id v){return !v||[v isKindOfClass:NSDate.class];}
static NSDictionary *Valid(id r){
    if(![r isKindOfClass:NSDictionary.class])return nil;
    id ident=r[@"id"],ext=r[@"ext"],done=r[@"completed"],prio=r[@"priority"];
    if(![ident isKindOfClass:NSString.class]||![ident length]||[ident length]>kIDMax)return nil;
    if(ext&&(![ext isKindOfClass:NSString.class]||[ext length]>kIDMax))return nil;
    id date=r[@"occurrence"];if(date&&(![date isKindOfClass:NSString.class]||[date length]>kIDMax))return nil;
    if(!IsBool(done)||(prio&&(!IsInteger(prio)||[prio integerValue]<0||[prio integerValue]>9)))return nil;
    for(NSString *k in @[@"completedAt",@"due",@"created",@"modified"])if(!OptionalDate(r[k]))return nil;
    return r;
}
static unsigned long long Seconds(NSDate *d){double t=d.timeIntervalSince1970;return t>0?(unsigned long long)t:0;}
static NSInteger Rank(NSDictionary *r){NSInteger p=[r[@"priority"] integerValue];return p?p:10;}
// The clock time as it was set, without a zone: a trip to another time zone does not make it another date.
NSString *TIORemindersOccurrence(NSDateComponents *due){
    if(!due)return @"";
    NSInteger hour=due.hour==NSDateComponentUndefined?0:due.hour,minute=due.minute==NSDateComponentUndefined?0:due.minute;
    return [NSString stringWithFormat:@"%ld-%02ld-%02ld %02ld:%02ld",(long)due.year,(long)due.month,(long)due.day,(long)hour,(long)minute];
}
static NSComparisonResult Later(NSDate *a,NSDate *b){   // nil sorts after any date
    if(a&&b)return [a compare:b];
    return a?NSOrderedAscending:(b?NSOrderedDescending:NSOrderedSame);
}
NSString *const TIORemindersOrderSettingKey=@"TIORemindersOrder";
TIORemindersOrder TIORemindersOrderFromSetting(id value){
    return [value isKindOfClass:NSString.class]&&[value isEqualToString:@"due"]?TIORemindersOrderDue:TIORemindersOrderStable;
}
NSString *TIORemindersOrderSettingValue(TIORemindersOrder order){return order==TIORemindersOrderDue?@"due":@"stable";}
// Due order: row i of a push (open rows first, then done rows) gets (chunkId << 11) | (i + 1). At most 999 + 99 rows,
// so the low 11 bits never overflow; chunkId is below 2^31, so the ID is below 2^42 (inside 53 bits, never 0).
static const unsigned kRankBits=11;
_Static_assert(999+99<(1u<<11),"rank field holds every row of a push");
static unsigned long long RankID(uint32_t chunkId,NSUInteger i){return ((unsigned long long)chunkId<<kRankBits)|(unsigned long long)(i+1);}
NSDictionary *TIORemindersPlan(NSArray<NSDictionary *> *reminders,NSDate *now,NSCalendar *calendar,NSUInteger openCap){
    return TIORemindersPlanInOrder(reminders,now,calendar,openCap,TIORemindersOrderStable,0);
}
NSDictionary *TIORemindersPlanInOrder(NSArray<NSDictionary *> *reminders,NSDate *now,NSCalendar *calendar,NSUInteger openCap,
                                      TIORemindersOrder order,uint32_t chunkId){
    BOOL due=order==TIORemindersOrderDue;
    if(order!=TIORemindersOrderStable&&!due)return nil;
    if(due&&(!chunkId||chunkId>0x7fffffffu))return nil;
    if(!openCap||openCap>TIORemindersOpenCap)openCap=TIORemindersOpenCap;
    NSDate *dayStart=[calendar startOfDayForDate:now];
    NSUInteger invalid=0,untitled=0,collisions=0;
    NSMutableArray<NSDictionary *> *valid=[NSMutableArray array];
    NSCountedSet *exts=[NSCountedSet set];NSMutableSet *ids=[NSMutableSet set],*localIDs=[NSMutableSet set];
    for(id r in [reminders isKindOfClass:NSArray.class]?reminders:@[]){
        NSDictionary *v=Valid(r);if(!v||[localIDs containsObject:v[@"id"]]){invalid++;continue;}
        [valid addObject:v];[localIDs addObject:v[@"id"]];if([v[@"ext"] length])[exts addObject:v[@"ext"]];
    }
    // The external identifier is the key: it survives a full sync, the local one does not. Reminders that share one all
    // use their local one: if one of them kept it, the next would take over its eventID, and its tick, once it is gone.
    // A repeating reminder gets another eventID for each date, so a tick names the date it was made for.
    [valid sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"id"] compare:b[@"id"] options:NSLiteralSearch];}];
    NSMutableArray *open=[NSMutableArray array],*done=[NSMutableArray array];
    for(NSDictionary *r in valid){
        NSString *ext=r[@"ext"]?:@"";BOOL own=[exts countForObject:ext]==1;
        NSString *key=own?[@"x:" stringByAppendingString:ext]:[@"i:" stringByAppendingString:r[@"id"]];
        if(r[@"occurrence"])key=[key stringByAppendingFormat:@"@%@",r[@"occurrence"]];
        BOOL completed=[r[@"completed"] boolValue];NSDate *at=r[@"completedAt"];
        if(completed&&!(at&&[at compare:dayStart]!=NSOrderedAscending))continue;   // completed before today: not sent
        NSString *title=TIORemindersClampTitle(r[@"title"]);
        if(!title){untitled++;continue;}
        unsigned long long eventID=TIORemindersEventID(key);
        if([ids containsObject:@(eventID)]){collisions++;continue;}
        [ids addObject:@(eventID)];
        NSMutableDictionary *e=[r mutableCopy];e[@"_eventID"]=@(eventID);e[@"_title"]=title;
        NSMutableDictionary *entry=[@{@"id":r[@"id"],@"ext":own?ext:@""} mutableCopy];if(r[@"occurrence"])entry[@"occurrence"]=r[@"occurrence"];
        e[@"_entry"]=entry;
        [(completed?done:open) addObject:e];
    }
    [open sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
        NSComparisonResult c=Later(a[@"due"],b[@"due"]);if(c)return c;
        if(Rank(a)!=Rank(b))return Rank(a)<Rank(b)?NSOrderedAscending:NSOrderedDescending;
        c=Later(a[@"created"],b[@"created"]);if(c)return c;
        return [a[@"id"] compare:b[@"id"] options:NSLiteralSearch];
    }];
    [done sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
        NSComparisonResult c=[b[@"completedAt"] compare:a[@"completedAt"]];if(c)return c;
        return [a[@"id"] compare:b[@"id"] options:NSLiteralSearch];
    }];
    NSUInteger dropped=open.count>openCap?open.count-openCap:0;
    if(dropped)[open removeObjectsInRange:NSMakeRange(openCap,dropped)];
    if(done.count>TIORemindersDoneCap)[done removeObjectsInRange:NSMakeRange(TIORemindersDoneCap,done.count-TIORemindersDoneCap)];
    NSMutableArray *rows=[NSMutableArray array],*fpRows=[NSMutableArray array];NSMutableDictionary *map=[NSMutableDictionary dictionary];
    NSDictionary *(^Row)(NSDictionary *,unsigned long long)=^NSDictionary *(NSDictionary *e,unsigned long long eventID){
        NSDate *created=e[@"created"],*modified=e[@"modified"]?:created;
        NSInteger p=[e[@"priority"] integerValue];
        return TIOTodoRowBody(eventID,e[@"_title"],[e[@"completed"] boolValue],p>=1&&p<=4,
                              created?Seconds(created)*1000ULL:0,modified?Seconds(modified):0);
    };
    for(NSDictionary *e in [open arrayByAddingObjectsFromArray:done]){
        // Stable order: the hashed ID; the glasses then draw by it. Due order: the row's rank in this push, under a
        // prefix of this push's chunkId, so the glasses' ascending-ID order is ours and no ID is used by two pushes.
        unsigned long long eventID=due?RankID(chunkId,rows.count):[e[@"_eventID"] unsignedLongLongValue];
        NSDictionary *row=Row(e,eventID);
        if(!row)continue;   // not reached: the clamp keeps every title inside the row's bounds
        if(due)[fpRows addObject:Row(e,rows.count+1)];   // the same row with the rank alone: chunkId does not change the fingerprint
        [rows addObject:row];
        map[[@(eventID) stringValue]]=e[@"_entry"];
    }
    // Stable order keeps rem(3)'s fingerprint; due order hashes a marker and the rank rows, so a flip always pushes and
    // a new chunkId alone never does.
    NSMutableData *json=[NSMutableData data];
    if(due)[json appendData:[@"due:" dataUsingEncoding:NSUTF8StringEncoding]];
    [json appendData:SortedJSON(due?fpRows:rows)?:[NSData data]];
    unsigned char md[CC_SHA256_DIGEST_LENGTH];CC_SHA256(json.bytes,(CC_LONG)json.length,md);
    NSDateComponents *c=[calendar components:NSCalendarUnitYear|NSCalendarUnitMonth|NSCalendarUnitDay fromDate:now];
    return @{@"rows":rows,@"map":map,@"open":@(open.count),@"done":@(done.count),@"dropped":@(dropped),@"untitled":@(untitled),
             @"invalid":@(invalid),@"collisions":@(collisions),@"fingerprint":Hex(md,CC_SHA256_DIGEST_LENGTH),
             @"day":[NSString stringWithFormat:@"%04ld-%02ld-%02ld",(long)c.year,(long)c.month,(long)c.day],
             @"order":TIORemindersOrderSettingValue(order)};
}
static NSDictionary *Find(NSDictionary *entry,NSDictionary *byID){
    NSDictionary *r=byID[entry[@"id"]];NSString *ext=entry[@"ext"];
    // The local identifier changes on a full sync; the external one does not. Only an unambiguous match counts.
    if(!r&&ext.length)for(NSDictionary *c in byID.allValues)if([c[@"ext"] isEqual:ext]){if(r)return nil;r=c;}
    // A repeating reminder that was completed stands at its next date: the row was for the one before.
    NSString *sent=entry[@"occurrence"],*now=r[@"occurrence"];
    return sent==now||[sent isEqual:now]?r:nil;
}
NSDictionary *TIORemindersTickWrite(NSDictionary *tick,NSDictionary *map,NSDictionary *byID){
    NSString *wire=tick[@"wireId"];id status=tick[@"status"];
    if(![wire isKindOfClass:NSString.class]||!IsInteger(status)||([status integerValue]!=0&&[status integerValue]!=1))return nil;
    NSDictionary *entry=map[wire];if(!entry)return nil;
    NSDictionary *r=Find(entry,byID);if(!r)return nil;
    BOOL want=[status integerValue]==1;
    if([r[@"completed"] boolValue]==want)return @{};
    return @{@"id":r[@"id"],@"ext":r[@"ext"]?:@"",@"completed":@(want)};
}
static double TimeSeconds(NSString *raw){double v=raw.doubleValue;return v>=1e11?v/1000.0:v;}
NSArray<NSDictionary *> *TIORemindersOfflineWrites(NSDictionary *reply,NSDictionary *map,NSDictionary *byID){
    NSMutableArray *out=[NSMutableArray array];NSMutableSet *written=[NSMutableSet set];
    for(NSDictionary *item in reply[@"items"]){
        if(![item[@"status"] isEqual:@1]||!item[@"rawOfflineTime"])continue;
        NSDictionary *entry=map[item[@"wireId"]];if(!entry)continue;
        NSDictionary *r=Find(entry,byID);if(!r||[r[@"completed"] boolValue]||[written containsObject:r[@"id"]])continue;
        NSDate *changed=r[@"modified"]?:r[@"created"];
        if(changed&&TimeSeconds(item[@"rawOfflineTime"])<=changed.timeIntervalSince1970)continue;   // changed on the phone since: the phone wins
        [written addObject:r[@"id"]];
        [out addObject:@{@"id":r[@"id"],@"ext":r[@"ext"]?:@"",@"completed":@YES}];
    }
    return out;
}
NSArray<NSNumber *> *TIORemindersStaleDone(NSDictionary *reply,NSDictionary *plan){
    NSMutableSet *carried=[NSMutableSet set];
    for(NSDictionary *row in plan[@"rows"])if([row[@"eventID"] isKindOfClass:NSNumber.class])[carried addObject:[row[@"eventID"] stringValue]];
    NSMutableSet *stale=[NSMutableSet set];
    for(NSDictionary *item in reply[@"items"]){
        NSString *wire=item[@"wireId"];
        if(![item[@"status"] isEqual:@1]||![wire isKindOfClass:NSString.class]||[carried containsObject:wire])continue;
        unsigned long long v=strtoull(wire.UTF8String,NULL,10);   // TIOTodoQueryReply keeps only decimals up to 2^63-1
        if(v)[stale addObject:@(v)];
    }
    return [stale.allObjects sortedArrayUsingSelector:@selector(compare:)];
}
static BOOL Decimal(NSString *s){
    return [s isKindOfClass:NSString.class]&&s.length&&s.length<=19&&!(s.length>1&&[s hasPrefix:@"0"])&&
        [s rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location==NSNotFound;
}
static BOOL ValidMap(id m){
    if(![m isKindOfClass:NSDictionary.class]||[m count]>kMapMax)return NO;
    for(id k in m){
        NSDictionary *v=m[k];
        if(!Decimal(k)||![v isKindOfClass:NSDictionary.class]||v.count!=(v[@"occurrence"]?3:2))return NO;
        if(![v[@"id"] isKindOfClass:NSString.class]||![v[@"id"] length]||[v[@"id"] length]>kIDMax)return NO;
        if(![v[@"ext"] isKindOfClass:NSString.class]||[v[@"ext"] length]>kIDMax)return NO;
        if(v[@"occurrence"]&&(![v[@"occurrence"] isKindOfClass:NSString.class]||[v[@"occurrence"] length]>kIDMax))return NO;
    }
    return YES;
}
static BOOL ValidState(NSDictionary *s){
    if(![s isKindOfClass:NSDictionary.class]||![s[@"v"] isEqual:@1])return NO;
    NSString *fp=s[@"fp"],*day=s[@"day"];id chunk=s[@"chunk"];
    if(![fp isKindOfClass:NSString.class]||(fp.length&&fp.length!=64)||![day isKindOfClass:NSString.class]||day.length>10)return NO;
    if(!IsInteger(chunk)||[chunk longLongValue]<0||[chunk longLongValue]>0x7fffffff)return NO;
    return ValidMap(s[@"map"])&&ValidMap(s[@"prev"]);
}
NSData *TIORemindersStateEncode(NSDictionary *state){return ValidState(state)?SortedJSON(state):nil;}
NSDictionary *TIORemindersStateDecode(NSData *data){
    if(![data isKindOfClass:NSData.class]||!data.length||data.length>(1u<<20))return nil;
    id s=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return ValidState(s)?s:nil;
}
NSDictionary *TIORemindersStateAfterPush(NSDictionary *state,NSDictionary *plan,uint32_t chunkId){
    if(!ValidState(state))state=nil;
    NSDictionary *map=plan[@"map"]?:@{},*prev=state[@"map"]?:@{};
    if([prev isEqual:map])prev=state[@"prev"]?:@{};
    return @{@"v":@1,@"fp":plan[@"fingerprint"]?:@"",@"day":plan[@"day"]?:@"",@"chunk":@(chunkId&0x7fffffffu),@"map":map,@"prev":prev};
}
NSDictionary *TIORemindersStateMap(NSDictionary *state){
    if(!ValidState(state))return @{};
    NSMutableDictionary *m=[state[@"prev"] mutableCopy];[m addEntriesFromDictionary:state[@"map"]];return m;
}
uint32_t TIORemindersNextChunk(NSDictionary *state){
    long long c=ValidState(state)?[state[@"chunk"] longLongValue]:0;
    return c<=0||c>=0x7fffffff?1:(uint32_t)(c+1);
}
BOOL TIORemindersNeedsPush(NSDictionary *state,NSDictionary *plan,BOOL linkCameUp){
    if(linkCameUp||!ValidState(state))return YES;
    return ![state[@"fp"] isEqual:plan[@"fingerprint"]]||![state[@"day"] isEqual:plan[@"day"]];
}
