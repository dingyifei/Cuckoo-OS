#import "WeatherHoldRules.h"

NSString *const TIOWeatherHoldTMG21Build=@"513d497d0f9f17279d869197ca9047943193af7afa2a3681b4e6c253b2dc0038";

NSArray<NSString *> *TIOWeatherHoldCommands(void){
    return @[@"current_weather_update",@"weather_update",@"clock_update"];
}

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

// The bytes of field 3 (wire type 2) of a protobuf message, or nil. Every field before it must parse.
static NSData *Field3(NSData *data){
    const uint8_t *p=data.bytes;NSUInteger n=data.length,at=0;
    while(at<n){
        uint64_t key=0,len=0;if(!Varint(p,n,&at,&key))return nil;
        uint64_t field=key>>3;unsigned wire=(unsigned)(key&7);
        if(wire==0){if(!Varint(p,n,&at,&len))return nil;}
        else if(wire==1){if(n-at<8)return nil;at+=8;}
        else if(wire==5){if(n-at<4)return nil;at+=4;}
        else if(wire==2){
            if(!Varint(p,n,&at,&len)||len>n-at)return nil;
            if(field==3)return [data subdataWithRange:NSMakeRange(at,(NSUInteger)len)];
            at+=(NSUInteger)len;
        }
        else return nil;
    }
    return nil;
}

static NSData *PayloadBytes(id payload){
    if([payload isKindOfClass:NSData.class])return payload;
    if(!payload||[payload isKindOfClass:NSString.class]||[payload isKindOfClass:NSNumber.class]||
       [payload isKindOfClass:NSArray.class]||[payload isKindOfClass:NSDictionary.class])return nil;
    id data=nil;
    @try{data=[payload valueForKey:@"data"];}@catch(__unused NSException *e){return nil;}
    return [data isKindOfClass:NSData.class]?data:nil;
}

NSString *TIOWeatherHoldCommandOf(id method,id arguments){
    if(![method isKindOfClass:NSString.class]||![method isEqualToString:@"rayneonet_sendMessage"])return nil;
    if(![arguments isKindOfClass:NSDictionary.class])return nil;
    id business=((NSDictionary *)arguments)[@"businessId"];
    if(![business isKindOfClass:NSNumber.class]||[business integerValue]!=15||[business doubleValue]!=15.0)return nil;
    NSData *bytes=PayloadBytes(((NSDictionary *)arguments)[@"payload"]);
    NSData *json=bytes?Field3(bytes):nil;if(!json.length)return nil;
    id body=nil;
    @try{body=[NSJSONSerialization JSONObjectWithData:json options:0 error:nil];}@catch(__unused NSException *e){return nil;}
    if(![body isKindOfClass:NSDictionary.class])return nil;
    id cmd=((NSDictionary *)body)[@"cmd"];
    if(![cmd isKindOfClass:NSString.class])return nil;
    for(NSString *held in TIOWeatherHoldCommands())if([held isEqualToString:cmd])return held;
    return nil;
}

TIOWeatherHoldVerdict TIOWeatherHoldVerdictForBuild(NSString *build){
    if(![build isKindOfClass:NSString.class]||build.length!=64)return TIOWeatherHoldUnknown;
    NSCharacterSet *hex=[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"];
    if([build stringByTrimmingCharactersInSet:hex].length)return TIOWeatherHoldUnknown;
    return [build.lowercaseString isEqualToString:TIOWeatherHoldTMG21Build]?TIOWeatherHoldUnsafe:TIOWeatherHoldSafe;
}

NSString *TIOWeatherHoldVerdictName(TIOWeatherHoldVerdict verdict){
    switch(verdict){
        case TIOWeatherHoldUnknown:return @"unknown";
        case TIOWeatherHoldUnsafe:return @"tmg21";
        case TIOWeatherHoldSafe:return @"safe";
    }
    return @"unknown";
}
