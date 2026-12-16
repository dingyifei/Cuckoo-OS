#import "TodoCodec.h"
#import "TodoProtocol.h"
#import <CoreFoundation/CoreFoundation.h>

static const unsigned long long kMaxID=9223372036854775807ULL;   // the glasses read eventID with strtoull; our parsers stop at int64
static const NSUInteger kTitleBytes=800;                         // the glasses clamp a stored to-do title at 800 bytes (survey 03, finding 5)
static const NSUInteger kDeleteIDs=256;                          // the glasses ignore IDs past 256 in one eventIDList (survey 03, finding 7)

static void Varint(NSMutableData *d,uint64_t v){do{uint8_t b=v&127;v>>=7;if(v)b|=128;[d appendBytes:&b length:1];}while(v);}
static NSData *JSON(id object){
    if(![NSJSONSerialization isValidJSONObject:object])return nil;
    return [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys|NSJSONWritingWithoutEscapingSlashes error:nil];
}
NSData *TIOTodoFrame(NSUInteger type,NSDictionary *body){
    if(!type||type>127||![body isKindOfClass:NSDictionary.class])return nil;
    NSData *json=JSON(body);if(!json.length)return nil;
    NSMutableData *d=[NSMutableData data];
    Varint(d,1<<3);Varint(d,1);                // 1: version 1
    Varint(d,2<<3);Varint(d,type);             // 2: type
    Varint(d,(3<<3)|2);Varint(d,json.length);[d appendData:json];
    Varint(d,(4<<3)|2);Varint(d,0);            // 4: empty bytes
    Varint(d,5<<3);Varint(d,0);                // 5: 0
    Varint(d,6<<3);Varint(d,0);                // 6: 0
    return d;
}
NSDictionary *TIOTodoStatusBody(void){return @{@"eventType":@1,@"todoThirdPartyBindStatus":@0,@"statusCode":@0};}
NSDictionary *TIOTodoQueryBody(BOOL needFullData){return @{@"queryType":@0,@"eventType":@1,@"lastSyncTime":@0,@"eventIDList":@[],@"needFullData":@(needFullData)};}
static BOOL IsBool(id v){return [v isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)v)==CFBooleanGetTypeID();}
static BOOL IsInteger(id v){return [v isKindOfClass:NSNumber.class]&&!IsBool(v)&&!CFNumberIsFloatType((__bridge CFNumberRef)v);}
NSDictionary *TIOTodoRowBody(unsigned long long eventID,NSString *title,BOOL done,BOOL important,unsigned long long createMs,unsigned long long modifiedMs){
    if(!eventID||eventID>kMaxID||![title isKindOfClass:NSString.class]||!title.length)return nil;
    NSUInteger bytes=[title lengthOfBytesUsingEncoding:NSUTF8StringEncoding];if(!bytes||bytes>kTitleBytes)return nil;
    if(createMs>kMaxID||modifiedMs>kMaxID)return nil;
    return @{@"eventType":@1,@"eventID":@(eventID),@"title":title,@"status":@(done?1:0),@"isImportant":@(important),
             @"createTime":@(createMs),@"lastModifiedTime":@(modifiedMs),@"eventSource":@0};
}
static BOOL ValidRow(NSDictionary *row){
    if(![row isKindOfClass:NSDictionary.class])return NO;
    id ident=row[@"eventID"],title=row[@"title"],status=row[@"status"];
    if(!IsInteger(ident)||[ident unsignedLongLongValue]==0||[ident unsignedLongLongValue]>kMaxID||[ident longLongValue]<0)return NO;
    if(![title isKindOfClass:NSString.class]||![title length]||[title lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>kTitleBytes)return NO;
    if(!IsInteger(status)||([status integerValue]!=0&&[status integerValue]!=1))return NO;
    return IsInteger(row[@"eventType"])&&[row[@"eventType"] integerValue]==1;
}
static NSDictionary *ListBody(NSArray *rows,uint32_t chunk,NSUInteger batch,BOOL last){
    return @{@"batchNo":@(batch),@"chunkId":@(chunk),@"isLastBatch":@(last),@"eventList":rows};
}
NSArray<NSDictionary *> *TIOTodoListBodies(NSArray<NSDictionary *> *rows,uint32_t chunkId,NSUInteger budget){
    if(![rows isKindOfClass:NSArray.class]||!chunkId||chunkId>0x7fffffffu||budget<256)return nil;
    NSMutableSet *seen=[NSMutableSet set];
    for(NSDictionary *row in rows){if(!ValidRow(row)||[seen containsObject:row[@"eventID"]])return nil;[seen addObject:row[@"eventID"]];}
    // The envelope around the rows, with the widest batch number and a false isLastBatch, bounds the overhead.
    NSUInteger overhead=JSON(ListBody(@[],chunkId,rows.count+1,NO)).length;
    NSMutableArray<NSArray *> *groups=[NSMutableArray array];NSMutableArray *cur=[NSMutableArray array];NSUInteger used=overhead;
    for(NSDictionary *row in rows){
        NSUInteger n=JSON(row).length+1;   // the row and its comma
        if(overhead+n>budget)return nil;
        if(cur.count&&used+n>budget){[groups addObject:cur];cur=[NSMutableArray array];used=overhead;}
        [cur addObject:row];used+=n;
    }
    [groups addObject:cur];
    NSMutableArray *out=[NSMutableArray array];
    for(NSUInteger i=0;i<groups.count;i++){
        NSDictionary *body=ListBody(groups[i],chunkId,i+1,i+1==groups.count);
        if(JSON(body).length>budget)return nil;   // never reached when the bound above holds; kept as the check of record
        [out addObject:body];
    }
    return out;
}
NSArray<NSDictionary *> *TIOTodoDeleteBodies(NSArray<NSNumber *> *eventIDs,uint32_t chunkId){
    if(![eventIDs isKindOfClass:NSArray.class]||!eventIDs.count||!chunkId||chunkId>0x7fffffffu)return nil;
    for(id v in eventIDs)if(!IsInteger(v)||[v longLongValue]<=0)return nil;
    NSMutableArray *out=[NSMutableArray array];
    for(NSUInteger i=0;i<eventIDs.count;i+=kDeleteIDs){
        NSArray *part=[eventIDs subarrayWithRange:NSMakeRange(i,MIN(kDeleteIDs,eventIDs.count-i))];
        [out addObject:@{@"chunkId":@(chunkId),@"scheduleTotal":@0,@"todoTotal":@(part.count),@"eventIDList":part}];
    }
    return out;
}
// A decimal ID or time as the glasses print it: a JSON integer, or a quoted decimal (their reader takes both).
static NSString *Decimal(id v){
    NSString *s=nil;
    if(IsInteger(v)){if([v longLongValue]<0)return nil;s=[v stringValue];}
    else if([v isKindOfClass:NSString.class])s=v;
    if(!s.length||s.length>19||([s length]>1&&[s hasPrefix:@"0"]))return nil;
    if([s rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location!=NSNotFound)return nil;
    if(s.length==19&&[s compare:@"9223372036854775807" options:NSLiteralSearch]==NSOrderedDescending)return nil;
    return s;
}
static NSNumber *Count(id v){return IsInteger(v)?v:@(-1);}
NSDictionary *TIOTodoReceipt(NSData *payload){
    NSDictionary *e=TIOTodoEnvelope(payload);if(![e[@"type"] isEqual:@14])return nil;
    NSDictionary *b=e[@"json"];id fails=b[@"failList"];
    if(fails&&![fails isKindOfClass:NSArray.class])return nil;
    return @{@"chunkId":Count(b[@"chunkId"]),@"successCount":Count(b[@"successCount"]),@"todoTotal":Count(b[@"todoTotal"]),
             @"scheduleTotal":Count(b[@"scheduleTotal"]),@"failCount":@([fails count])};
}
NSDictionary *TIOTodoQueryReply(NSData *payload){
    NSDictionary *e=TIOTodoEnvelope(payload);if(![e[@"type"] isEqual:@16])return nil;
    NSDictionary *b=e[@"json"];NSArray *list=b[@"dataList"];id last=b[@"isLastBatch"];
    if(![list isKindOfClass:NSArray.class]||list.count>4000||(last&&!IsBool(last)))return nil;
    NSMutableArray *items=[NSMutableArray array];NSMutableSet *seen=[NSMutableSet set];NSUInteger schedules=0;
    for(id row in list){
        if(![row isKindOfClass:NSDictionary.class])return nil;
        id kind=row[@"eventType"];
        if(kind&&(!IsInteger(kind)||([kind integerValue]!=0&&[kind integerValue]!=1)))return nil;
        if(kind&&[kind integerValue]==0){schedules++;continue;}
        NSString *wire=Decimal(row[@"eventID"]);id status=row[@"status"];
        if(!wire||[seen containsObject:wire]||!IsInteger(status)||([status integerValue]!=0&&[status integerValue]!=1))return nil;
        [seen addObject:wire];
        NSMutableDictionary *item=[@{@"wireId":wire,@"status":status} mutableCopy];
        NSString *lm=Decimal(row[@"lastModifiedTime"]),*off=Decimal(row[@"offlineCompletedModifiedTime"]);
        if(lm)item[@"rawModifiedTime"]=lm;
        if(off&&![off isEqual:@"0"])item[@"rawOfflineTime"]=off;
        [items addObject:item];
    }
    return @{@"items":items,@"schedules":@(schedules),@"isLastBatch":@(last?[last boolValue]:YES),@"batchNo":Count(b[@"batchNo"])};
}
