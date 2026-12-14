#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import "SpotifyCover.h"
#import "music.h"
#include <assert.h>
#include <string.h>
static NSData *GrayReference(CGImageRef image){if(!image)return nil;NSMutableData *d=[NSMutableData dataWithLength:TM_COVER_BYTES];CGColorSpaceRef cs=CGColorSpaceCreateDeviceGray();CGContextRef ctx=CGBitmapContextCreate(d.mutableBytes,144,144,8,144,cs,kCGImageAlphaNone);CGColorSpaceRelease(cs);if(!ctx)return nil;CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);CGContextDrawImage(ctx,CGRectMake(0,0,144,144),image);CGContextRelease(ctx);return d;}
static CGImageRef MakeImage(size_t w,size_t h,void(^draw)(CGContextRef)){NSMutableData *d=[NSMutableData dataWithLength:w*h*4];CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();CGContextRef c=CGBitmapContextCreate(d.mutableBytes,w,h,8,w*4,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);CGColorSpaceRelease(cs);draw(c);CGImageRef img=CGBitmapContextCreateImage(c);CGContextRelease(c);return img;}
static NSData *Encode(CGImageRef image,CFStringRef type){NSMutableData *d=[NSMutableData data];CGImageDestinationRef dst=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)d,type,1,NULL);assert(dst);CGImageDestinationAddImage(dst,image,NULL);assert(CGImageDestinationFinalize(dst));CFRelease(dst);return d;}
static NSData *PNG(CGImageRef image){return Encode(image,CFSTR("public.png"));}
static CGImageRef Flat(size_t w,size_t h){return MakeImage(w,h,^(CGContextRef c){CGContextSetGrayFillColor(c,.5,1);CGContextFillRect(c,CGRectMake(0,0,w,h));});}
// A PNG that is only its signature, an IHDR declaring w x h (1-bit gray) and IEND: no pixel data at all.
static uint32_t Crc(const uint8_t *p,size_t n){uint32_t c=0xffffffffu;for(size_t i=0;i<n;i++){c^=p[i];for(int k=0;k<8;k++)c=(c&1)?0xedb88320u^(c>>1):c>>1;}return c^0xffffffffu;}
static NSData *PNGHeader(uint32_t w,uint32_t h){
 NSMutableData *d=[NSMutableData dataWithBytes:"\x89PNG\r\n\x1a\n" length:8];const uint8_t len[4]={0,0,0,13};
 const uint8_t ihdr[17]={'I','H','D','R',(uint8_t)(w>>24),(uint8_t)(w>>16),(uint8_t)(w>>8),(uint8_t)w,(uint8_t)(h>>24),(uint8_t)(h>>16),(uint8_t)(h>>8),(uint8_t)h,1,0,0,0,0};
 uint32_t c=Crc(ihdr,17);const uint8_t crc[4]={(uint8_t)(c>>24),(uint8_t)(c>>16),(uint8_t)(c>>8),(uint8_t)c};
 const uint8_t iend[12]={0,0,0,0,'I','E','N','D',0xAE,0x42,0x60,0x82};
 [d appendBytes:len length:4];[d appendBytes:ihdr length:17];[d appendBytes:crc length:4];[d appendBytes:iend length:12];return d;
}
int main(void){@autoreleasepool{CGImageRef sample=MakeImage(300,300,^(CGContextRef c){CGContextSetGrayFillColor(c,1,1);CGContextFillRect(c,CGRectMake(0,150,300,150));CGContextSetGrayFillColor(c,0,1);CGContextFillRect(c,CGRectMake(0,0,150,150));CGContextSetGrayFillColor(c,128.0/255.0,1);CGContextFillRect(c,CGRectMake(150,0,150,150));});NSData *png=PNG(sample);CGImageRef thumb=TMSpotifyThumbnail(png,360);assert(thumb);NSData *out=TMGrayCover(thumb),*ref=GrayReference(thumb);assert(out.length==TM_COVER_BYTES&&[out isEqualToData:ref]);CGImageRelease(thumb);CGImageRelease(sample);
CGImageRef wide=MakeImage(400,200,^(CGContextRef c){CGContextSetGrayFillColor(c,1,1);CGContextFillRect(c,CGRectMake(0,0,400,200));CGContextSetGrayFillColor(c,0,1);CGContextFillRect(c,CGRectMake(0,0,100,200));CGContextSetGrayFillColor(c,0,1);CGContextFillRect(c,CGRectMake(300,0,100,200));CGContextSetGrayFillColor(c,.5,1);CGContextFillRect(c,CGRectMake(100,0,200,200));});NSData *wideOut=TMGrayCover(wide);assert(wideOut.length==20736);const uint8_t *p=wideOut.bytes;assert(p[72*144+5]>110&&p[72*144+5]<145&&p[72*144+138]>110&&p[72*144+138]<145&&p[72*144+72]>110&&p[72*144+72]<145);CGImageRelease(wide);
assert(TMSpotifyThumbnail([@"bad png" dataUsingEncoding:NSUTF8StringEncoding],360)==NULL);NSMutableData *large=[NSMutableData dataWithLength:9*1024*1024];assert(TMSpotifyThumbnail(large,360)==NULL);
// C38 review NET-4: only a JPEG or PNG of at most 2048 px a side is decoded, the size read from the image properties first.
// 2048 a side still works, in PNG and JPEG (Spotify's covers); 2049 on either side does not, nor a GIF or a TIFF; a PNG that
// is only a header declaring 60000 x 60000 is refused too (ImageIO gives no size for it, and an unknown size is refused).
{CGImageRef edge=Flat(2048,2048);for(NSData *d in @[PNG(edge),Encode(edge,CFSTR("public.jpeg"))]){CGImageRef t=TMSpotifyThumbnail(d,360);assert(t&&CGImageGetWidth(t)==360);CGImageRelease(t);}CGImageRelease(edge);
 CGImageRef wideOver=Flat(2049,64),tallOver=Flat(64,2049),small=Flat(300,300);
 assert(TMSpotifyThumbnail(PNG(wideOver),360)==NULL&&TMSpotifyThumbnail(PNG(tallOver),360)==NULL&&TMSpotifyThumbnail(Encode(wideOver,CFSTR("public.jpeg")),360)==NULL);
 assert(TMSpotifyThumbnail(Encode(small,CFSTR("com.compuserve.gif")),360)==NULL&&TMSpotifyThumbnail(Encode(small,CFSTR("public.tiff")),360)==NULL);
 CGImageRef ok=TMSpotifyThumbnail(Encode(small,CFSTR("public.jpeg")),360);assert(ok);CGImageRelease(ok);
 assert(TMSpotifyThumbnail(PNGHeader(60000,60000),360)==NULL);
 CGImageRelease(wideOver);CGImageRelease(tallOver);CGImageRelease(small);}
puts("SpotifyCoverTests PASS");}return 0;}
