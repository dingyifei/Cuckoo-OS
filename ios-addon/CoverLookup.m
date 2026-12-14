#import "CoverLookup.h"
#include "media_codec.h"   // TMN_TRUNC_* bits
#import <math.h>
static NSString *Str(id v){return [v isKindOfClass:NSString.class]?v:@"";}
static NSString *Trim(id v){return [Str(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];}
static NSRegularExpression *Pattern(NSString *pattern){return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];}
// What a final bracket or " - " part holds when it only tags the release, not the recording: feat./ft./featuring/with,
// any remaster, Explicit, Single, EP. "Live", "Acoustic" and the like stay: they name another recording.
static BOOL IsTag(NSString *inside){
 static NSRegularExpression *tag;static dispatch_once_t once;
 dispatch_once(&once,^{tag=Pattern(@"^\\s*(?:(?:feat|ft)\\.?\\s|featuring\\s|with\\s|.*remaster|explicit\\s*$|single\\s*$|ep\\s*$)");});
 return [tag firstMatchInString:inside options:0 range:NSMakeRange(0,inside.length)]!=nil;
}
static NSString *StripTags(NSString *s){
 static NSRegularExpression *bracket,*dash;static dispatch_once_t once;
 dispatch_once(&once,^{bracket=Pattern(@"\\s*[(\\[【]([^()\\[\\]【】]*)[)\\]】]\\s*$");dash=Pattern(@"\\s+[-–—]\\s+([^-–—]*)$");});
 for(int i=0;i<4;i++){
  NSRange all=NSMakeRange(0,s.length);NSTextCheckingResult *m=[bracket firstMatchInString:s options:0 range:all]?:[dash firstMatchInString:s options:0 range:all];
  if(!m||!IsTag([s substringWithRange:[m rangeAtIndex:1]]))break;
  NSString *rest=[s substringToIndex:m.range.location];
  if(!Trim(rest).length)break;   // a title that is only a tag keeps it
  s=rest;
 }
 return s;
}
NSString *TMCoverFold(NSString *text,BOOL keepTags){
 NSString *s=Trim(text);if(!s.length)return @"";
 s=s.precomposedStringWithCompatibilityMapping;   // NFKC: full-width letters, digits and brackets to their plain forms
 s=[s stringByFoldingWithOptions:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch|NSWidthInsensitiveSearch locale:nil];
 NSString *simplified=[s stringByApplyingTransform:@"Hant-Hans" reverse:NO];if(simplified)s=simplified;
 if(!keepTags)s=StripTags(s);
 static NSCharacterSet *drop;static dispatch_once_t once;
 dispatch_once(&once,^{NSMutableCharacterSet *set=[NSMutableCharacterSet punctuationCharacterSet];
  [set formUnionWithCharacterSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];[set formUnionWithCharacterSet:NSCharacterSet.controlCharacterSet];drop=[set copy];});
 return [[s componentsSeparatedByCharactersInSet:drop] componentsJoinedByString:@""];
}
NSArray<NSString *> *TMCoverArtists(NSString *field){
 static NSRegularExpression *separator;static dispatch_once_t once;
 dispatch_once(&once,^{separator=Pattern(@"\\s*(?:[,&/、;，；＆]|(?<=\\s)(?:feat|ft)\\.?(?=\\s)|(?<=\\s)featuring(?=\\s))\\s*");});
 NSString *s=Trim(field);NSMutableArray *out=[NSMutableArray new];NSUInteger start=0;
 for(NSTextCheckingResult *m in [separator matchesInString:s options:0 range:NSMakeRange(0,s.length)]){
  NSString *part=TMCoverFold([s substringWithRange:NSMakeRange(start,m.range.location-start)],YES);if(part.length)[out addObject:part];
  start=NSMaxRange(m.range);
 }
 NSString *last=TMCoverFold([s substringFromIndex:start],YES);if(last.length)[out addObject:last];
 return out;
}
static BOOL Any(NSString *s,NSCharacterSet *set){return [s rangeOfCharacterFromSet:set].location!=NSNotFound;}
static NSCharacterSet *Ranges(const unichar (*ranges)[2],unsigned n){
 NSMutableCharacterSet *set=[NSMutableCharacterSet new];for(unsigned i=0;i<n;i++)[set addCharactersInRange:NSMakeRange(ranges[i][0],ranges[i][1]-ranges[i][0]+1)];return set;
}
static BOOL Country(NSString *cc){
 if(cc.length!=2)return NO;for(NSUInteger i=0;i<2;i++){unichar c=[cc characterAtIndex:i];if(c<'a'||c>'z')return NO;}return YES;
}
NSArray<NSString *> *TMCoverStorefronts(NSString *title,NSString *artist,NSString *region){
 static NSCharacterSet *hangul,*kana,*han;static dispatch_once_t once;
 dispatch_once(&once,^{
  static const unichar h[][2]={{0x1100,0x11FF},{0x3130,0x318F},{0xAC00,0xD7A3}},k[][2]={{0x3040,0x30FF},{0x31F0,0x31FF},{0xFF66,0xFF9F}},c[][2]={{0x3400,0x4DBF},{0x4E00,0x9FFF},{0xF900,0xFAFF}};
  hangul=Ranges(h,3);kana=Ranges(k,3);han=Ranges(c,3);
 });
 NSString *text=[Str(title) stringByAppendingString:Str(artist)],*home=Str(region).lowercaseString;
 if(!Country(home))home=@"us";
 NSString *first=Any(text,hangul)?@"kr":Any(text,kana)?@"jp":Any(text,han)?@"cn":home;
 NSString *second=![home isEqual:first]?home:![first isEqual:@"us"]?@"us":nil;
 return second?@[first,second]:@[first];
}
NSURL *TMITunesSearchURL(NSString *title,NSString *artist,NSString *country){
 NSString *t=Trim(title),*a=Trim(artist);if(!t.length||!a.length||!Country(Str(country)))return nil;
 NSURLComponents *c=[NSURLComponents componentsWithString:@"https://itunes.apple.com/search"];
 c.queryItems=@[[NSURLQueryItem queryItemWithName:@"term" value:[NSString stringWithFormat:@"%@ %@",t,a]],[NSURLQueryItem queryItemWithName:@"media" value:@"music"],
                [NSURLQueryItem queryItemWithName:@"entity" value:@"song"],[NSURLQueryItem queryItemWithName:@"country" value:country],[NSURLQueryItem queryItemWithName:@"limit" value:@"10"]];
 // A literal + in a query reads as a space; & and = inside the term must not end it.
 NSMutableCharacterSet *allowed=[NSCharacterSet.URLQueryAllowedCharacterSet mutableCopy];[allowed removeCharactersInString:@"+&="];
 NSMutableArray *parts=[NSMutableArray new];
 for(NSURLQueryItem *item in c.queryItems)[parts addObject:[NSString stringWithFormat:@"%@=%@",item.name,[item.value stringByAddingPercentEncodingWithAllowedCharacters:allowed]]];
 c.percentEncodedQuery=[parts componentsJoinedByString:@"&"];
 return c.URL;
}
BOOL TMITunesArtAllowed(NSURL *url){
 if(![url isKindOfClass:NSURL.class])return NO;
 NSURLComponents *c=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];NSString *host=c.host.lowercaseString;
 return [c.scheme.lowercaseString isEqual:@"https"]&&([host isEqual:@"mzstatic.com"]||[host hasSuffix:@".mzstatic.com"])&&!c.user&&!c.password&&!c.fragment&&(!c.port||c.port.integerValue==443);
}
NSArray<NSDictionary *> *TMITunesCandidates(NSData *body){
 if(![body isKindOfClass:NSData.class]||!body.length||body.length>4*1024*1024)return nil;
 id j=[NSJSONSerialization JSONObjectWithData:body options:0 error:NULL];
 NSArray *results=[j isKindOfClass:NSDictionary.class]&&[j[@"results"] isKindOfClass:NSArray.class]?j[@"results"]:nil;if(!results)return nil;
 NSMutableArray *out=[NSMutableArray new];
 for(id r in results){
  if(out.count>=50)break;
  if(![r isKindOfClass:NSDictionary.class])continue;
  id kind=r[@"kind"],wrapper=r[@"wrapperType"];
  if((kind&&![kind isEqual:@"song"])||(wrapper&&![wrapper isEqual:@"track"]))continue;   // a music video, an album, an artist
  NSString *title=Trim(r[@"trackName"]),*artist=Trim(r[@"artistName"]),*art=Str(r[@"artworkUrl100"]);
  NSURL *url=art.length&&art.length<=2048?[NSURL URLWithString:art]:nil;
  if(!title.length||!artist.length||!TMITunesArtAllowed(url))continue;
  double ms=[r[@"trackTimeMillis"] isKindOfClass:NSNumber.class]?[r[@"trackTimeMillis"] doubleValue]:0;if(!isfinite(ms)||ms<0||ms>86400000)ms=0;
  [out addObject:@{@"title":title,@"artist":artist,@"album":Trim(r[@"collectionName"]),@"duration_ms":@((uint32_t)ms),@"art":url}];
 }
 return out;
}
static double Number(id v){double d=[v isKindOfClass:NSNumber.class]?[v doubleValue]:0;return isfinite(d)&&d>0?d:0;}
NSURL *TMITunesPick(NSArray<NSDictionary *> *candidates,NSDictionary *song){
 unsigned cut=[song[@"truncated"] isKindOfClass:NSNumber.class]?[song[@"truncated"] unsignedIntValue]:0;
 NSString *title=TMCoverFold(song[@"title"],NO),*titleTags=TMCoverFold(song[@"title"],YES),*album=TMCoverFold(song[@"album"],NO);
 NSArray<NSString *> *artists=TMCoverArtists(song[@"artist"]);NSString *artist=artists.firstObject;double duration=Number(song[@"duration_ms"]);
 if(!title.length||!artist.length||(!duration&&!album.length))return nil;
 // A cut artist list still has its first name whole, unless that name is all there is.
 BOOL artistCut=(cut&TMN_TRUNC_ARTIST)&&artists.count==1;
 NSURL *best;BOOL bestAlbum=NO;double bestGap=INFINITY;
 for(NSDictionary *c in [candidates isKindOfClass:NSArray.class]?candidates:@[]){
  if(![c isKindOfClass:NSDictionary.class]||![c[@"art"] isKindOfClass:NSURL.class])continue;
  NSString *candidateTitle=TMCoverFold(c[@"title"],NO);
  // A title the glasses cut can end inside its tag, so the start is also tried with the tags kept on both sides.
  BOOL titleOK=(cut&TMN_TRUNC_TITLE)?[candidateTitle hasPrefix:title]||[TMCoverFold(c[@"title"],YES) hasPrefix:titleTags]:[candidateTitle isEqual:title];
  if(!titleOK)continue;
  BOOL artistOK=NO;for(NSString *a in TMCoverArtists(c[@"artist"]))if(artistCut?[a hasPrefix:artist]:[a isEqual:artist]){artistOK=YES;break;}
  if(!artistOK)continue;
  NSString *candidateAlbum=TMCoverFold(c[@"album"],NO);
  BOOL albumOK=album.length&&candidateAlbum.length&&((cut&TMN_TRUNC_ALBUM)?[candidateAlbum hasPrefix:album]:[candidateAlbum isEqual:album]);
  double length=Number(c[@"duration_ms"]),gap=duration&&length?fabs(duration-length):INFINITY;
  if(!albumOK&&!(gap<=2000))continue;
  if(!best||(albumOK&&!bestAlbum)||(albumOK==bestAlbum&&gap<bestGap)){best=c[@"art"];bestAlbum=albumOK;bestGap=gap;}
 }
 return TMITunesArtAllowed(best)?best:nil;
}

// The same fixed client name the lyrics lookup sends (SpotifyLyrics.m): nothing about the user, the phone or the account.
static NSString *const TMCoverUserAgent=@"TurboIO-ios107/1.0";
static NSURLRequest *Request(NSURL *url){NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:url];r.HTTPMethod=@"GET";[r setValue:TMCoverUserAgent forHTTPHeaderField:@"User-Agent"];return r;}
static void OnMain(void(^block)(void)){if(NSThread.isMainThread)block();else dispatch_async(dispatch_get_main_queue(),block);}
static NSInteger Status(NSHTTPURLResponse *response){return [response isKindOfClass:NSHTTPURLResponse.class]?response.statusCode:0;}
@implementation TMCoverLookup{TMSpotifyHTTP _http;NSString *(^_region)(void);NSTimeInterval(^_clock)(void);NSCache *_searches,*_images;NSTimeInterval _backoffUntil;}
+ (instancetype)shared{
 static TMCoverLookup *s;static dispatch_once_t once;
 dispatch_once(&once,^{s=[[self alloc]initWithHTTP:TMSpotifyDefaultHTTP() region:^NSString *{return [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];}
                                            clock:^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;}];});
 return s;
}
- (instancetype)initWithHTTP:(TMSpotifyHTTP)http region:(NSString *(^)(void))region clock:(NSTimeInterval(^)(void))clock{
 if((self=[super init])){_http=[http copy];_region=[region copy];_clock=[clock copy];_searches=[NSCache new];_searches.countLimit=50;_images=[NSCache new];_images.countLimit=20;}
 return self;
}
- (void)coverForSong:(NSDictionary *)song done:(void(^)(NSData *,NSTimeInterval))done{
 NSAssert(NSThread.isMainThread,@"main only");
 void(^finish)(NSData *,NSTimeInterval)=^(NSData *image,NSTimeInterval retry){OnMain(^{if(done)done(image,retry);});};
 NSString *title=Trim(song[@"title"]),*artist=Trim(song[@"artist"]);
 // A song the rule can never match is not asked about: no title or artist, or neither a duration nor an album.
 if(!TMCoverFold(title,NO).length||!TMCoverArtists(artist).count||(!Number(song[@"duration_ms"])&&!TMCoverFold(song[@"album"],NO).length)){finish(nil,0);return;}
 [self search:TMCoverStorefronts(title,artist,_region?_region():nil) at:0 song:song done:finish];
}
- (void)search:(NSArray<NSString *> *)stores at:(NSUInteger)index song:(NSDictionary *)song done:(void(^)(NSData *,NSTimeInterval))done{
 if(index>=stores.count){done(nil,0);return;}   // every storefront answered and none matched: final for this song
 NSString *title=Trim(song[@"title"]),*artist=Trim(song[@"artist"]);
 NSString *key=[NSString stringWithFormat:@"%@|%@|%@",stores[index],TMCoverFold(title,YES),TMCoverFold(artist,YES)];
 NSArray *cached=[_searches objectForKey:key];
 if(cached){[self pick:cached stores:stores at:index song:song done:done];return;}
 NSTimeInterval wait=_backoffUntil-_clock();if(wait>0){done(nil,MAX(20,wait));return;}
 NSURL *url=TMITunesSearchURL(title,artist,stores[index]);if(!url){done(nil,0);return;}
 __weak typeof(self) weak=self;
 _http(Request(url),^(NSData *body,NSHTTPURLResponse *response,NSError *error){OnMain(^{
  TMCoverLookup *s=weak;NSInteger status=Status(response);if(!s){done(nil,0);return;}
  if(status==403||status==429){s->_backoffUntil=s->_clock()+60;done(nil,60);return;}   // Apple's rate limit: nothing more for 60 s
  if(error||!status||status>=500){done(nil,20);return;}
  NSArray *found=status==200?TMITunesCandidates(body):nil;
  if(!found){done(nil,0);return;}   // not a search answer: final for this song, and nothing is cached
  [s->_searches setObject:found forKey:key];
  [s pick:found stores:stores at:index song:song done:done];
 });});
}
- (void)pick:(NSArray *)candidates stores:(NSArray<NSString *> *)stores at:(NSUInteger)index song:(NSDictionary *)song done:(void(^)(NSData *,NSTimeInterval))done{
 NSURL *art=TMITunesPick(candidates,song);
 if(!art){[self search:stores at:index+1 song:song done:done];return;}   // no match here: the other storefront, if any
 NSString *key=art.absoluteString;NSData *hit=[_images objectForKey:key];if(hit){done(hit,0);return;}
 __weak typeof(self) weak=self;
 _http(Request(art),^(NSData *body,NSHTTPURLResponse *response,NSError *error){OnMain(^{
  TMCoverLookup *s=weak;NSInteger status=Status(response);
  if(error||!status||status>=500||status==403||status==429){done(nil,20);return;}
  if(!s||status!=200||!body.length||body.length>8*1024*1024){done(nil,0);return;}
  [s->_images setObject:body forKey:key];done(body,0);
 });});
}
@end
