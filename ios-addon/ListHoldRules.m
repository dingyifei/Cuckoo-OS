#import "ListHoldRules.h"

NSString *const TIOListHoldTMG21Build=@"513d497d0f9f17279d869197ca9047943193af7afa2a3681b4e6c253b2dc0038";

// One protobuf varint at *at, which moves past it. NO if it runs off the end or is longer than 10 bytes.
static BOOL Varint(const uint8_t *p,NSUInteger n,NSUInteger *at,uint64_t *out){
    uint64_t v=0;
    for(unsigned shift=0;shift<70;shift+=7){
        if(*at>=n)return NO;
        uint8_t b=p[(*at)++];v|=(uint64_t)(b&0x7f)<<shift;
        if(!(b&0x80)){*out=v;return YES;}
    }
    return NO;
}

// Field 2 (wire type 0) and the bytes of field 3 (wire type 2) of a protobuf message. NO unless every field parses and
// both are present; a later copy of either field wins, as protobuf parsers do.
static BOOL Fields(NSData *data,uint64_t *field2,NSData **field3){
    const uint8_t *p=data.bytes;NSUInteger n=data.length,at=0;BOOL have2=NO;*field3=nil;
    while(at<n){
        uint64_t key=0,v=0;if(!Varint(p,n,&at,&key))return NO;
        uint64_t field=key>>3;unsigned wire=(unsigned)(key&7);
        if(wire==0){if(!Varint(p,n,&at,&v))return NO;if(field==2){*field2=v;have2=YES;}}
        else if(wire==1){if(n-at<8)return NO;at+=8;}
        else if(wire==5){if(n-at<4)return NO;at+=4;}
        else if(wire==2){
            if(!Varint(p,n,&at,&v)||v>n-at)return NO;
            if(field==3)*field3=[data subdataWithRange:NSMakeRange(at,(NSUInteger)v)];
            at+=(NSUInteger)v;
        }
        else return NO;
    }
    return have2&&*field3;
}

static NSData *PayloadBytes(id payload){
    if([payload isKindOfClass:NSData.class])return payload;
    if(!payload||[payload isKindOfClass:NSString.class]||[payload isKindOfClass:NSNumber.class]||
       [payload isKindOfClass:NSArray.class]||[payload isKindOfClass:NSDictionary.class])return nil;
    id data=nil;
    @try{data=[payload valueForKey:@"data"];}@catch(__unused NSException *e){return nil;}
    return [data isKindOfClass:NSData.class]?data:nil;
}

static BOOL Integer(id v,NSInteger *out){
    if(![v isKindOfClass:NSNumber.class]||CFGetTypeID((__bridge CFTypeRef)v)==CFBooleanGetTypeID())return NO;
    double d=[v doubleValue];if(d!=floor(d)||d<-1e9||d>1e9)return NO;
    *out=(NSInteger)d;return YES;
}

NSNumber *TIOListHoldChunkOf(id method,id arguments){
    if(![method isKindOfClass:NSString.class]||![method isEqualToString:@"rayneonet_sendMessage"])return nil;
    if(![arguments isKindOfClass:NSDictionary.class])return nil;
    NSInteger business=0;if(!Integer(((NSDictionary *)arguments)[@"businessId"],&business)||business!=20)return nil;
    NSData *bytes=PayloadBytes(((NSDictionary *)arguments)[@"payload"]);if(!bytes)return nil;
    uint64_t type=0;NSData *json=nil;if(!Fields(bytes,&type,&json)||type!=1||!json.length)return nil;
    id body=nil;
    @try{body=[NSJSONSerialization JSONObjectWithData:json options:0 error:nil];}@catch(__unused NSException *e){return nil;}
    if(![body isKindOfClass:NSDictionary.class])return nil;
    NSInteger action=0;if(!Integer(((NSDictionary *)body)[@"action"],&action)||action!=2)return nil;
    id items=((NSDictionary *)body)[@"items"];
    if(![items isKindOfClass:NSArray.class]||![(NSArray *)items count])return nil;
    id info=((NSDictionary *)body)[@"chunkinfo"];NSInteger chunk=0;
    if([info isKindOfClass:NSDictionary.class]&&Integer(((NSDictionary *)info)[@"chunkid"],&chunk)&&chunk>0)return @(chunk);
    return @1;
}

TIOListHoldVerdict TIOListHoldVerdictForBuild(NSString *build){
    if(![build isKindOfClass:NSString.class]||build.length!=64)return TIOListHoldUnknown;
    NSCharacterSet *hex=[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"];
    if([build stringByTrimmingCharactersInSet:hex].length)return TIOListHoldUnknown;
    return [build.lowercaseString isEqualToString:TIOListHoldTMG21Build]?TIOListHoldUnsafe:TIOListHoldSafe;
}

NSString *TIOListHoldVerdictName(TIOListHoldVerdict verdict){
    switch(verdict){
        case TIOListHoldUnknown:return @"unknown";
        case TIOListHoldUnsafe:return @"tmg21";
        case TIOListHoldSafe:return @"safe";
    }
    return @"unknown";
}
