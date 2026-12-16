#import "MusicLyrics.h"
#import <math.h>
NSArray<NSDictionary *> *TMParseLRC(NSString *input){if(![input isKindOfClass:NSString.class]||input.length>200000)return @[];
 NSRegularExpression *stamp=[NSRegularExpression regularExpressionWithPattern:@"\\[(\\d{1,3}):(\\d{2})(?:[.:](\\d{1,3}))?\\]" options:0 error:nil],*offsetRE=[NSRegularExpression regularExpressionWithPattern:@"\\[offset:\\s*([+-]?\\d+)\\s*\\]" options:NSRegularExpressionCaseInsensitive error:nil];
 NSTextCheckingResult *off=[offsetRE firstMatchInString:input options:0 range:NSMakeRange(0,input.length)];NSInteger offset=off?[[input substringWithRange:[off rangeAtIndex:1]]integerValue]:0;offset=MAX(-60000,MIN(60000,offset));NSMutableArray *rows=[NSMutableArray new];
 for(NSString *line in [input componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]){NSArray *matches=[stamp matchesInString:line options:0 range:NSMakeRange(0,line.length)];if(!matches.count)continue;
  NSString *text=[[line substringFromIndex:NSMaxRange([matches.lastObject range])]stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];text=[[text componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet]componentsJoinedByString:@""];if(!text.length)continue;
  for(NSTextCheckingResult *m in matches){NSInteger min=[[line substringWithRange:[m rangeAtIndex:1]]integerValue],sec=[[line substringWithRange:[m rangeAtIndex:2]]integerValue];if(sec>59)continue;NSRange r=[m rangeAtIndex:3];NSString *frac=r.location==NSNotFound?@"":[line substringWithRange:r];NSInteger ms=frac.integerValue*(frac.length==1?100:frac.length==2?10:1);NSInteger t=MAX(0,(min*60+sec)*1000+ms-offset);   // [offset:+500] makes the lines come 500 ms earlier, a minus later (the LRC format)
   if(t<=86400000)[rows addObject:@{@"ms":@(t),@"text":text}];}
 }[rows sortUsingComparator:^NSComparisonResult(id a,id b){return [a[@"ms"] compare:b[@"ms"]];}];return rows.count>192?[rows subarrayWithRange:NSMakeRange(0,192)]:rows;
}
static NSDictionary *None(void){return @{ @"kind":@"none", @"rows":@[] };}
NSURL *TMLRCLIBGetURL(NSString *title,NSString *artist,NSString *album,uint32_t durationMs){if(!title.length||!artist.length)return nil;NSURLComponents *c=[NSURLComponents componentsWithString:@"https://lrclib.net/api/get"];c.queryItems=@[[NSURLQueryItem queryItemWithName:@"track_name" value:title],[NSURLQueryItem queryItemWithName:@"artist_name" value:artist],[NSURLQueryItem queryItemWithName:@"duration" value:[NSString stringWithFormat:@"%ld",lround(durationMs/1000.0)]]];c.percentEncodedQuery=[c.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];return c.URL;}
NSURL *TMLRCLIBSearchURL(NSString *title,NSString *artist){if(!title.length)return nil;NSURLComponents *c=[NSURLComponents componentsWithString:@"https://lrclib.net/api/search"];NSURLQueryItem *track=[NSURLQueryItem queryItemWithName:@"track_name" value:title];
 c.queryItems=artist.length?@[track,[NSURLQueryItem queryItemWithName:@"artist_name" value:artist]]:@[track];c.percentEncodedQuery=[c.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];return c.URL;}
static NSDictionary *RowsForObject(id obj){if(![obj isKindOfClass:NSDictionary.class])return None();id synced=obj[@"syncedLyrics"];if([synced isKindOfClass:NSString.class]){NSArray *rows=TMParseLRC(synced);return rows.count?@{@"kind":@"synced",@"rows":rows}:None();}id instrumental=obj[@"instrumental"];if([instrumental isKindOfClass:NSNumber.class]&&[instrumental boolValue])return @{@"kind":@"instrumental",@"rows":@[]};return None();}
NSDictionary *TMLRCLIBRows(NSData *body,NSInteger status,uint32_t durationMs){if(status!=200||!body.length)return None();id obj=[NSJSONSerialization JSONObjectWithData:body options:0 error:nil];if([obj isKindOfClass:NSDictionary.class])return RowsForObject(obj);if([obj isKindOfClass:NSArray.class])for(id item in obj){if(![item isKindOfClass:NSDictionary.class]||![item[@"syncedLyrics"] isKindOfClass:NSString.class])continue;if(durationMs){id duration=item[@"duration"];if(![duration isKindOfClass:NSNumber.class])continue;double dur=[duration doubleValue];if(!isfinite(dur)||dur<0||fabs(dur-durationMs/1000.0)>2)continue;}NSDictionary *r=RowsForObject(item);if([r[@"kind"] isEqual:@"synced"])return r;}return None();}
// Nothing this long is asked about: it is most likely a podcast, a film or a concert, and its title need not go to lrclib. The rare song
// of that length gets no lyrics.
static const uint32_t TMLongestSongMs=30*60*1000;
// "No synced lyrics" is remembered this long, so two apps that take turns don't ask about the same songs again and again.
static const NSTimeInterval TMMissSeconds=3600;
@interface TMLyrics()@property(nonatomic,copy)TMHTTP http;@property NSCache *cache;@end
@implementation TMLyrics
+ (instancetype)shared{static TMLyrics *s;static dispatch_once_t once;dispatch_once(&once,^{s=[[self alloc]initWithHTTP:TMDefaultHTTP()];});return s;}
- (instancetype)initWithHTTP:(TMHTTP)http{if((self=[super init])){_http=[http copy];_cache=[NSCache new];_cache.countLimit=50;}return self;}
/* Asks one address after the other until one knows the lyrics: none is found when all of them answered without. A request that failed
 * ends the lookup as failed, and the player tries again later. */
- (void)ask:(NSArray<NSURL *> *)urls durationMs:(uint32_t)durationMs done:(void(^)(NSDictionary *found,BOOL failed))done{
 if(!urls.count){done(None(),NO);return;}
 NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:urls[0]];request.HTTPMethod=@"GET";[request setValue:@"TurboIO-ios107/1.0" forHTTPHeaderField:@"User-Agent"];
 self.http(request,^(NSData *body,NSHTTPURLResponse *response,NSError *error){
  if(error||(response.statusCode>=400&&response.statusCode!=404&&response.statusCode<=599)){done(None(),YES);return;}
  NSDictionary *found=TMLRCLIBRows(body,response.statusCode,durationMs);
  if(![found[@"kind"] isEqual:@"none"]){done(found,NO);return;}
  [self ask:[urls subarrayWithRange:NSMakeRange(1,urls.count-1)] durationMs:durationMs done:done];
 });
}
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{
 NSDictionary *hit=trackID.length?[_cache objectForKey:trackID]:nil;
 if(hit&&(!hit[@"until"]||[hit[@"until"] doubleValue]>NSProcessInfo.processInfo.systemUptime)){if(done)done(hit[@"rows"],hit[@"kind"],NO);return;}
 if(!title.length||durationMs>=TMLongestSongMs){if(done)done(@[],@"none",NO);return;}
 NSMutableArray<NSURL *> *urls=[NSMutableArray new];NSURL *get=TMLRCLIBGetURL(title,artist,album,durationMs);
 if(get)[urls addObject:get];
 [urls addObject:TMLRCLIBSearchURL(title,artist)];
 [self ask:urls durationMs:durationMs done:^(NSDictionary *found,BOOL failed){
  if(trackID.length&&!failed){
   NSMutableDictionary *kept=[found mutableCopy];
   if([found[@"kind"] isEqual:@"none"])kept[@"until"]=@(NSProcessInfo.processInfo.systemUptime+TMMissSeconds);
   [self.cache setObject:kept forKey:trackID];
  }
  if(done)done(found[@"rows"],found[@"kind"],failed);
 }];
}
@end
