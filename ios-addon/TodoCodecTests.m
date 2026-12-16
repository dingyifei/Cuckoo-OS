#import "TodoCodec.h"
#import "TodoProtocol.h"
#include <assert.h>
// Synthetic data only. A glasses reply packet in the stock framing (fields 1-6).
static NSData *Reply(unsigned type,id object){
    NSData *json=[NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    uint8_t prefix[]={8,1,16,(uint8_t)type,26};NSMutableData *d=[NSMutableData dataWithBytes:prefix length:sizeof(prefix)];
    NSUInteger n=json.length;do{uint8_t b=n&127;n>>=7;if(n)b|=128;[d appendBytes:&b length:1];}while(n);
    [d appendData:json];uint8_t tail[]={34,0,40,0,48,0};[d appendBytes:tail length:sizeof(tail)];return d;
}
static NSDictionary *Row(unsigned long long ident,NSString *title){return TIOTodoRowBody(ident,title,NO,NO,1796580000000ULL,1796580000ULL);}
static NSUInteger JSONLength(id o){return [NSJSONSerialization dataWithJSONObject:o options:NSJSONWritingSortedKeys|NSJSONWritingWithoutEscapingSlashes error:nil].length;}
int main(void){@autoreleasepool{
    // Framing: exactly the six stock fields, in order, around sorted JSON with unescaped slashes.
    NSData *status=TIOTodoFrame(9,TIOTodoStatusBody());
    const uint8_t *b=status.bytes;
    assert(b[0]==8&&b[1]==1&&b[2]==16&&b[3]==9&&b[4]==26);
    NSString *json=[[NSString alloc]initWithData:[status subdataWithRange:NSMakeRange(6,b[5])] encoding:NSUTF8StringEncoding];
    assert([json isEqual:@"{\"eventType\":1,\"statusCode\":0,\"todoThirdPartyBindStatus\":0}"]);
    assert(status.length==6u+b[5]+6u);
    const uint8_t tail[]={34,0,40,0,48,0};assert(!memcmp(b+status.length-6,tail,6));
    assert([TIOTodoEnvelope(status)[@"type"] isEqual:@9]);
    NSDictionary *slash=Row(5,@"a/b");NSData *f=TIOTodoFrame(6,@{@"eventList":@[slash]});
    assert([[[NSString alloc]initWithData:f encoding:NSISOLatin1StringEncoding] containsString:@"\"a/b\""]);
    assert(!TIOTodoFrame(0,@{})&&!TIOTodoFrame(128,@{}));
    NSData *query=TIOTodoFrame(15,TIOTodoQueryBody(NO));
    assert([TIOTodoEnvelope(query)[@"json"] isEqual:(@{@"queryType":@0,@"eventType":@1,@"lastSyncTime":@0,@"eventIDList":@[],@"needFullData":@NO})]);

    // Rows: the ID range, the 800-byte title bound in UTF-8 (not characters), the units of the two times.
    assert(Row(1,@"x")&&Row(9223372036854775807ULL,@"x"));
    assert(!Row(0,@"x")&&!Row(9223372036854775808ULL,@"x")&&!Row(1,@""));
    NSString *cjk=[@"" stringByPaddingToLength:266 withString:@"字" startingAtIndex:0];   // 798 bytes
    assert(Row(2,cjk)&&!Row(2,[cjk stringByAppendingString:@"字"]));
    NSDictionary *r=TIOTodoRowBody(3,@"t",YES,YES,1796580000123ULL,1796580000456ULL);
    assert([r[@"status"] isEqual:@1]&&[r[@"isImportant"] isEqual:@YES]&&[r[@"eventType"] isEqual:@1]&&[r[@"eventSource"] isEqual:@0]);
    assert([r[@"createTime"] isEqual:@1796580000123ULL]&&[r[@"lastModifiedTime"] isEqual:@1796580000456ULL]);

    // Lists: one chunkId, batchNo 1..n, isLastBatch on the last only, no total, every body within budget, order kept.
    NSMutableArray *rows=[NSMutableArray array];
    for(unsigned i=1;i<=50;i++)[rows addObject:Row(1000+i,[NSString stringWithFormat:@"synthetic item %u",i])];
    NSArray *bodies=TIOTodoListBodies(rows,77,1024);
    assert(bodies.count>1);
    NSMutableArray *back=[NSMutableArray array];
    for(NSUInteger i=0;i<bodies.count;i++){
        NSDictionary *body=bodies[i];
        assert(JSONLength(body)<=1024&&[body[@"chunkId"] isEqual:@77]&&[body[@"batchNo"] isEqual:@(i+1)]&&!body[@"total"]);
        assert([body[@"isLastBatch"] boolValue]==(i+1==bodies.count));
        [back addObjectsFromArray:body[@"eventList"]];
        NSDictionary *decoded=TIOTodoEnvelope(TIOTodoFrame(6,body))[@"json"];
        assert([decoded[@"eventList"] isEqual:body[@"eventList"]]);
    }
    assert([back isEqual:rows]);
    NSArray *one=TIOTodoListBodies(rows,77,1u<<20);
    assert(one.count==1&&[one[0][@"isLastBatch"] boolValue]&&[one[0][@"batchNo"] isEqual:@1]);
    NSArray *empty=TIOTodoListBodies(@[],1,4096);
    assert(empty.count==1&&[empty[0][@"eventList"] count]==0&&[empty[0][@"isLastBatch"] boolValue]);
    assert(!TIOTodoListBodies(rows,0,4096)&&!TIOTodoListBodies(rows,0x80000000u,4096));
    assert(!TIOTodoListBodies(@[Row(9,@"a"),Row(9,@"b")],1,4096));                     // duplicate eventID
    assert(!TIOTodoListBodies(@[Row(9,cjk)],1,300));                                   // one row over budget
    NSMutableDictionary *bad=[Row(9,@"a") mutableCopy];bad[@"eventType"]=@0;assert(!TIOTodoListBodies(@[bad],1,4096));
    bad=[Row(9,@"a") mutableCopy];bad[@"status"]=@2;assert(!TIOTodoListBodies(@[bad],1,4096));
    bad=[Row(9,@"a") mutableCopy];bad[@"eventID"]=@"9";assert(!TIOTodoListBodies(@[bad],1,4096));

    // Deletes: 256 IDs per message at most.
    NSMutableArray *ids=[NSMutableArray array];for(unsigned i=1;i<=600;i++)[ids addObject:@(i)];
    NSArray *del=TIOTodoDeleteBodies(ids,5);
    assert(del.count==3&&[del[0][@"eventIDList"] count]==256&&[del[2][@"eventIDList"] count]==88&&[del[1][@"chunkId"] isEqual:@5]);
    // Every message names its own to-do count: the glasses delete as many IDs as todoTotal says.
    for(NSDictionary *d in del)assert([d[@"todoTotal"] isEqual:@([d[@"eventIDList"] count])]&&[d[@"scheduleTotal"] isEqual:@0]);
    assert(!TIOTodoDeleteBodies(@[],5)&&!TIOTodoDeleteBodies(@[@0],5)&&!TIOTodoDeleteBodies(@[@YES],5)&&!TIOTodoDeleteBodies(@[@1],0));

    // Receipt (type 14).
    NSDictionary *rc=TIOTodoReceipt(Reply(14,@{@"sourceType":@1,@"chunkId":@5,@"scheduleTotal":@0,@"todoTotal":@12,@"successCount":@256,@"failList":@[@7]}));
    assert([rc[@"chunkId"] isEqual:@5]&&[rc[@"successCount"] isEqual:@256]&&[rc[@"todoTotal"] isEqual:@12]&&[rc[@"failCount"] isEqual:@1]);
    assert([TIOTodoReceipt(Reply(14,@{}))[@"chunkId"] isEqual:@(-1)]);
    assert(!TIOTodoReceipt(Reply(16,@{}))&&!TIOTodoReceipt(Reply(14,@{@"failList":@"x"})));

    // Query reply (type 16): IDs, states and times only; schedule rows counted, never kept; titles dropped.
    NSDictionary *q=TIOTodoQueryReply(Reply(16,@{@"todoTotal":@3,@"scheduleTotal":@1,@"batchNo":@1,@"isLastBatch":@YES,@"dataList":@[
        @{@"eventType":@1,@"eventID":@9007199254740993LL,@"status":@1,@"title":@"secret",@"lastModifiedTime":@1796580000,@"offlineCompletedModifiedTime":@1796583600000LL},
        @{@"eventID":@"42",@"status":@0,@"offlineCompletedModifiedTime":@0},
        @{@"eventType":@0,@"eventID":@5,@"title":@"meeting"}]}));
    assert([q[@"items"] count]==2&&[q[@"schedules"] isEqual:@1]&&[q[@"isLastBatch"] boolValue]);
    assert([q[@"items"][0] isEqual:(@{@"wireId":@"9007199254740993",@"status":@1,@"rawModifiedTime":@"1796580000",@"rawOfflineTime":@"1796583600000"})]);
    assert([q[@"items"][1] isEqual:(@{@"wireId":@"42",@"status":@0})]);
    for(id badID in @[@"042",@"-1",@(-1),@1.5,@YES,@"9223372036854775808"])
        assert(!TIOTodoQueryReply(Reply(16,@{@"dataList":@[@{@"eventID":badID,@"status":@0}]})));
    assert(!TIOTodoQueryReply(Reply(16,@{@"dataList":@[@{@"eventID":@1,@"status":@0},@{@"eventID":@"1",@"status":@1}]})));   // duplicate
    assert(!TIOTodoQueryReply(Reply(16,@{@"dataList":@[@{@"eventType":@2,@"eventID":@1,@"status":@0}]})));
    assert(!TIOTodoQueryReply(Reply(16,@{@"dataList":@{}}))&&!TIOTodoQueryReply(Reply(14,@{@"dataList":@[]})));
    puts("PASS: to-do codec; stock six-field framing, list batching under a byte budget, 256-ID deletes, receipts, query replies without titles. Synthetic data only.");
}return 0;}
