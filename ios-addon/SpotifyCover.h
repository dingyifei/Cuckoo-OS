#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
/* A thumbnail at most maxPixel a side, or NULL. Only a JPEG or PNG of at most 8 MiB and 2048 pixels a side is decoded; the
 * size is read from the header first (SpotifyCover.m). Spotify's covers and the album-cover lookup's artwork both come here. */
FOUNDATION_EXPORT CGImageRef TMSpotifyThumbnail(NSData *encoded,CGFloat maxPixel) CF_RETURNS_RETAINED;
FOUNDATION_EXPORT NSData *TMGrayCover(CGImageRef image);
