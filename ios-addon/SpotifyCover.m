#import "SpotifyCover.h"
#import "music.h"
#import <ImageIO/ImageIO.h>
/* Only a JPEG or PNG of at most TMCoverMaxSide pixels a side is decoded. The size comes from the file's header (the image
 * properties), read before any pixels, so a small file that declares a huge image is refused without the memory a decode
 * would take. Spotify's and Apple's covers are a few hundred pixels at most (Apple's artworkUrl100: 100). */
static const double TMCoverMaxSide=2048;
static BOOL TMCoverDecodable(CGImageSourceRef src){
 NSString *type=(__bridge NSString *)CGImageSourceGetType(src);
 if(!([type isEqual:@"public.jpeg"]||[type isEqual:@"public.png"])||CGImageSourceGetCount(src)<1)return NO;
 NSDictionary *p=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));
 id w=p[(__bridge id)kCGImagePropertyPixelWidth],h=p[(__bridge id)kCGImagePropertyPixelHeight];
 if(![w isKindOfClass:NSNumber.class]||![h isKindOfClass:NSNumber.class])return NO;
 double width=[w doubleValue],height=[h doubleValue];
 return width>=1&&height>=1&&width<=TMCoverMaxSide&&height<=TMCoverMaxSide;
}
CGImageRef TMSpotifyThumbnail(NSData *encoded,CGFloat maxPixel){if(!encoded.length||encoded.length>8*1024*1024)return NULL;CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)encoded,NULL);if(!src)return NULL;if(!TMCoverDecodable(src)){CFRelease(src);return NULL;}NSDictionary *opts=@{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge id)kCGImageSourceThumbnailMaxPixelSize:@((size_t)maxPixel),(__bridge id)kCGImageSourceCreateThumbnailWithTransform:@YES};CGImageRef img=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opts);CFRelease(src);return img;}
NSData *TMGrayCover(CGImageRef image){if(!image)return nil;size_t w=CGImageGetWidth(image),h=CGImageGetHeight(image),side=MIN(w,h);if(!side)return nil;CGRect crop=CGRectMake((w-side)/2.0,(h-side)/2.0,side,side);CGImageRef square=CGImageCreateWithImageInRect(image,crop);if(!square)return nil;NSMutableData *d=[NSMutableData dataWithLength:TM_COVER_BYTES];CGColorSpaceRef cs=CGColorSpaceCreateDeviceGray();CGContextRef ctx=CGBitmapContextCreate(d.mutableBytes,144,144,8,144,cs,kCGImageAlphaNone);CGColorSpaceRelease(cs);if(!ctx){CGImageRelease(square);return nil;}CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);CGContextDrawImage(ctx,CGRectMake(0,0,144,144),square);CGContextRelease(ctx);CGImageRelease(square);return d;}
