#import <Foundation/Foundation.h>
/* The envelope of RayNeo's own messages (to-dos, voice control, captions), read in one place. Fields: 1 version, 2 type,
 * 3 JSON, 4 bytes, 5 sequence, 6 mode. 5 and 6 are optional 32-bit numbers: checked, then ignored. Each field comes at most
 * once, the version is 1 and the type must be there. The caller decides about the JSON and about field 4, of which it gets
 * the length only. (A2UIProtocol.m reads the app messages, which have other rules.) */
static inline BOOL TIOStockEnvelopeNumber(const uint8_t *bytes,NSUInteger size,NSUInteger *cursor,uint64_t *value) {
    *value=0;
    for(unsigned i=0;i<10;i++) {
        if(*cursor>=size)return NO;
        uint8_t b=bytes[(*cursor)++];
        if(i==9&&(b&0xfe))return NO;
        *value|=(uint64_t)(b&127)<<(7*i);
        if(!(b&128))return YES;
    }
    return NO;
}
static inline BOOL TIOStockEnvelopeRead(NSData *data,uint64_t *type,NSData *__strong *json,uint64_t *binary) {
    *type=0;*json=nil;*binary=0;
    if(![data isKindOfClass:NSData.class]||!data.length||data.length>262144)return NO;
    const uint8_t *bytes=data.bytes;NSUInteger size=data.length,cursor=0;uint64_t version=0;unsigned seen=0;
    while(cursor<size) {
        uint64_t key=0,value=0;
        if(!TIOStockEnvelopeNumber(bytes,size,&cursor,&key))return NO;
        uint64_t tag=key>>3,wire=key&7;
        if(tag<1||tag>6||(seen&(1u<<tag)))return NO;
        seen|=1u<<tag;
        if(!TIOStockEnvelopeNumber(bytes,size,&cursor,&value))return NO;
        if(tag==3||tag==4) {
            if(wire!=2||value>size-cursor)return NO;
            if(tag==3)*json=[data subdataWithRange:NSMakeRange(cursor,(NSUInteger)value)];else *binary=value;
            cursor+=(NSUInteger)value;
        } else {
            if(wire!=0||(tag>4&&value>UINT32_MAX))return NO;
            if(tag==1)version=value;else if(tag==2)*type=value;
        }
    }
    return version==1&&(seen&(1u<<2));
}
