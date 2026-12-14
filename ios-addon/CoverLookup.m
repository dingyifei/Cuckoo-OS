#import "CoverLookup.h"
#include "media_codec.h"   // TMN_TRUNC_* bits
#import <math.h>
static NSString *Str(id v){return [v isKindOfClass:NSString.class]?v:@"";}
static NSString *Trim(id v){return [Str(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];}
static NSRegularExpression *Pattern(NSString *pattern){return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];}
// What a final bracket or " - " part holds when it only tags the release, not the recording. The part is split on "/" and ";",
// and every piece must be a tag: feat./ft./featuring/with and names (commas and & join the names), or Explicit, Single, EP
// or a whole remaster tag ("Remastered", "2011 Remaster", "Remastered 2009 Version", "Digitally Remastered"), several of
// those joined by commas. "Live", "Acoustic", "Demo", "Instrumental" and the like stay, also next to a remaster tag ("Live /
// 2011 Remaster", "Remastered Live Version"): they name another recording.
static BOOL IsTag(NSString *inside){
 static NSRegularExpression *names,*release;static NSCharacterSet *split;static dispatch_once_t once;
 dispatch_once(&once,^{
  names=Pattern(@"^\\s*(?:(?:feat|ft)\\.?\\s|featuring\\s|with\\s)");
  release=Pattern(@"^\\s*(?:explicit|single|ep|(?:\\d{4}\\s*-?\\s*)?(?:digital(?:ly)?\\s+)?re-?master(?:ed)?(?:\\s+(?:version|edition))?(?:\\s*-?\\s*\\d{4})?(?:\\s+(?:version|edition))?)\\s*$");
  split=[NSCharacterSet characterSetWithCharactersInString:@"/;"];
 });
 for(NSString *piece in [inside componentsSeparatedByCharactersInSet:split]){
  if([names firstMatchInString:piece options:0 range:NSMakeRange(0,piece.length)])continue;
  for(NSString *tag in [piece componentsSeparatedByString:@","])if(![release firstMatchInString:tag options:0 range:NSMakeRange(0,tag.length)])return NO;
 }
 return YES;
}
// The text with its trailing tags dropped; *stripped says whether any was.
static NSString *StripTags(NSString *s,BOOL *stripped){
 static NSRegularExpression *bracket,*dash;static dispatch_once_t once;
 dispatch_once(&once,^{bracket=Pattern(@"\\s*[(\\[【]([^()\\[\\]【】]*)[)\\]】]\\s*$");dash=Pattern(@"\\s+[-–—]\\s+([^-–—]*)$");});
 for(int i=0;i<4;i++){
  NSRange all=NSMakeRange(0,s.length);NSTextCheckingResult *m=[bracket firstMatchInString:s options:0 range:all]?:[dash firstMatchInString:s options:0 range:all];
  if(!m||!IsTag([s substringWithRange:[m rangeAtIndex:1]]))break;
  NSString *rest=[s substringToIndex:m.range.location];
  if(!Trim(rest).length)break;   // a title that is only a tag keeps it
  s=rest;if(stripped)*stripped=YES;
 }
 return s;
}
static NSString *Fold(NSString *text,BOOL keepTags,BOOL *stripped){
 if(stripped)*stripped=NO;
 NSString *s=Trim(text);if(!s.length)return @"";
 s=s.precomposedStringWithCompatibilityMapping;   // NFKC: full-width letters, digits and brackets to their plain forms
 s=[s stringByFoldingWithOptions:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch|NSWidthInsensitiveSearch locale:nil];
 NSString *simplified=[s stringByApplyingTransform:@"Hant-Hans" reverse:NO];if(simplified)s=simplified;
 // Composed again: Foundation's NFKC leaves a half-width voiced mark as a combining one (ｶﾞ to カ U+3099), which the full
 // width ガ only equals once both are in one form.
 s=s.precomposedStringWithCanonicalMapping;
 if(!keepTags)s=StripTags(s,stripped);
 static NSCharacterSet *drop;static dispatch_once_t once;
 dispatch_once(&once,^{NSMutableCharacterSet *set=[NSMutableCharacterSet punctuationCharacterSet];
  [set formUnionWithCharacterSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];[set formUnionWithCharacterSet:NSCharacterSet.controlCharacterSet];drop=[set copy];});
 return [[s componentsSeparatedByCharactersInSet:drop] componentsJoinedByString:@""];
}
NSString *TMCoverFold(NSString *text,BOOL keepTags){return Fold(text,keepTags,NULL);}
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
  // Kana without U+30FB (the middle dot, also used between the parts of a transliterated Chinese name), U+30FC (the
  // prolonged sound mark) and its half-width form U+FF70: neither is a kana letter, so alone they do not make text Japanese.
  static const unichar h[][2]={{0x1100,0x11FF},{0x3130,0x318F},{0xAC00,0xD7A3}},k[][2]={{0x3040,0x30FA},{0x30FD,0x30FF},{0x31F0,0x31FF},{0xFF66,0xFF6F},{0xFF71,0xFF9F}},
                     c[][2]={{0x3400,0x4DBF},{0x4E00,0x9FFF},{0xF900,0xFAFF}};
  hangul=Ranges(h,3);kana=Ranges(k,5);han=Ranges(c,3);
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
/* The song's artists against a candidate's artist field. Every name in the song's field is one of the candidate's, so a band
 * whose name holds a separator ("Earth, Wind & Fire") never matches an artist named after its first piece; or the two whole
 * fields fold equal. In a field the glasses cut only the last name can be cut: it needs only to start one of the candidate's. */
static BOOL SameArtists(NSArray<NSString *> *song,NSString *songField,BOOL cut,NSString *field){
 if(!song.count)return NO;
 if(!cut&&songField.length&&[TMCoverFold(field,YES) isEqual:songField])return YES;
 NSArray<NSString *> *theirs=TMCoverArtists(field);
 for(NSUInteger i=0;i<song.count;i++){
  BOOL start=cut&&i+1==song.count,found=NO;
  for(NSString *a in theirs)if(start?[a hasPrefix:song[i]]:[a isEqual:song[i]]){found=YES;break;}
  if(!found)return NO;
 }
 return YES;
}
NSURL *TMITunesPick(NSArray<NSDictionary *> *candidates,NSDictionary *song){
 unsigned cut=[song[@"truncated"] isKindOfClass:NSNumber.class]?[song[@"truncated"] unsignedIntValue]:0;
 BOOL stripped=NO;NSString *title=Fold(song[@"title"],NO,&stripped),*titleTags=TMCoverFold(song[@"title"],YES),*album=TMCoverFold(song[@"album"],NO);
 NSArray<NSString *> *artists=TMCoverArtists(song[@"artist"]);NSString *artistField=TMCoverFold(song[@"artist"],YES);double duration=Number(song[@"duration_ms"]);
 if(!title.length||!artists.count||(!duration&&!album.length))return nil;
 NSURL *best;BOOL bestAlbum=NO;double bestGap=INFINITY;
 for(NSDictionary *c in [candidates isKindOfClass:NSArray.class]?candidates:@[]){
  if(![c isKindOfClass:NSDictionary.class]||![c[@"art"] isKindOfClass:NSURL.class])continue;
  NSString *candidateTitle=TMCoverFold(c[@"title"],NO);
  // A title the glasses cut can end inside its tag, so the start is also tried with the tags kept on both sides. When a tag
  // was dropped from the cut title, the cut fell inside that tag and the head before it is whole: it must be equal ("Hey"
  // never takes "Hey Jude"). Only a cut that fell in the title itself leaves a start to compare.
  BOOL titleOK=(cut&TMN_TRUNC_TITLE)?(stripped?[candidateTitle isEqual:title]:[candidateTitle hasPrefix:title])||[TMCoverFold(c[@"title"],YES) hasPrefix:titleTags]:[candidateTitle isEqual:title];
  if(!titleOK)continue;
  if(!SameArtists(artists,artistField,cut&TMN_TRUNC_ARTIST,c[@"artist"]))continue;
  NSString *candidateAlbum=TMCoverFold(c[@"album"],NO);
  BOOL albumOK=album.length&&candidateAlbum.length&&((cut&TMN_TRUNC_ALBUM)?[candidateAlbum hasPrefix:album]:[candidateAlbum isEqual:album]);
  double length=Number(c[@"duration_ms"]),gap=duration&&length?fabs(duration-length):INFINITY;
  if(!albumOK&&!(gap<=2000))continue;
  if(!best||(albumOK&&!bestAlbum)||(albumOK==bestAlbum&&gap<bestGap)){best=c[@"art"];bestAlbum=albumOK;bestGap=gap;}
 }
 return TMITunesArtAllowed(best)?best:nil;
}

// The headers this lookup sets: the same fixed client name the lyrics lookup sends (SpotifyLyrics.m), and a fixed language,
// so the transport's own Accept-Language (built from the phone's language list) is replaced. Neither says anything about
// the user, the phone or the account.
static NSString *const TMCoverUserAgent=@"TurboIO-ios107/1.0",*const TMCoverLanguage=@"en";
static NSURLRequest *Request(NSURL *url){
 NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:url];r.HTTPMethod=@"GET";
 [r setValue:TMCoverUserAgent forHTTPHeaderField:@"User-Agent"];[r setValue:TMCoverLanguage forHTTPHeaderField:@"Accept-Language"];return r;
}
static void OnMain(void(^block)(void)){if(NSThread.isMainThread)block();else dispatch_async(dispatch_get_main_queue(),block);}
static NSInteger Status(NSHTTPURLResponse *response){return [response isKindOfClass:NSHTTPURLResponse.class]?response.statusCode:0;}
// One ask: the song, its storefronts, whether it may search (NO: the cached searches only), whether it is still wanted (asked
// before every request it would send) and its done.
@interface TMCoverAsk:NSObject
@property NSDictionary *song;@property NSArray<NSString *> *stores;@property BOOL searches;
@property(copy) BOOL(^wanted)(void);@property(copy) void(^done)(NSData *,NSTimeInterval);
@end
@implementation TMCoverAsk
@end
@implementation TMCoverLookup{
 TMSpotifyHTTP _http;NSString *(^_region)(void);NSTimeInterval(^_clock)(void);NSCache *_searches,*_images;NSTimeInterval _backoffUntil;
 NSMutableDictionary<NSString *,NSMutableArray *> *_pending;   // a request out (search or artwork) -> the asks waiting for its answer
}
+ (instancetype)shared{
 static TMCoverLookup *s;static dispatch_once_t once;
 dispatch_once(&once,^{s=[[self alloc]initWithHTTP:TMSpotifyDefaultHTTP() region:^NSString *{return [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];}
                                            clock:^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;}];});
 return s;
}
- (instancetype)initWithHTTP:(TMSpotifyHTTP)http region:(NSString *(^)(void))region clock:(NSTimeInterval(^)(void))clock{
 if((self=[super init])){_http=[http copy];_region=[region copy];_clock=[clock copy];_searches=[NSCache new];_searches.countLimit=50;_images=[NSCache new];_images.countLimit=20;_pending=[NSMutableDictionary new];}
 return self;
}
- (void)coverForSong:(NSDictionary *)song done:(void(^)(NSData *,NSTimeInterval))done{[self coverForSong:song searches:YES wanted:nil done:done];}
- (void)coverForSong:(NSDictionary *)song searches:(BOOL)searches wanted:(BOOL(^)(void))wanted done:(void(^)(NSData *,NSTimeInterval))done{
 NSAssert(NSThread.isMainThread,@"main only");
 void(^finish)(NSData *,NSTimeInterval)=^(NSData *image,NSTimeInterval retry){OnMain(^{if(done)done(image,retry);});};
 NSString *title=Trim(song[@"title"]),*artist=Trim(song[@"artist"]);
 // A song the rule can never match is not asked about: no title or artist, or neither a duration nor an album.
 if(!TMCoverFold(title,NO).length||!TMCoverArtists(artist).count||(!Number(song[@"duration_ms"])&&!TMCoverFold(song[@"album"],NO).length)){finish(nil,0);return;}
 TMCoverAsk *ask=[TMCoverAsk new];ask.song=song;ask.stores=TMCoverStorefronts(title,artist,_region?_region():nil);ask.searches=searches;ask.wanted=wanted;ask.done=finish;
 [self search:ask at:0];
}
/* Sends one request, or waits for the same one already out: a second ask for a search or an artwork that is on its way
 * takes that answer instead of sending its own. process turns the answer into the result (and fills the caches) once; then
 * runs for every ask waiting. An ask that is no longer wanted sends nothing and ends with no cover, final. */
- (void)fetch:(NSURL *)url key:(NSString *)key ask:(TMCoverAsk *)ask process:(id(^)(TMCoverLookup *s,NSData *body,NSInteger status,NSError *error,NSTimeInterval *retry))process
         then:(void(^)(id result,NSTimeInterval retry))then{
 NSMutableArray *waiting=_pending[key];
 if(waiting){[waiting addObject:[then copy]];return;}
 if(ask.wanted&&!ask.wanted()){ask.done(nil,0);return;}
 waiting=[NSMutableArray arrayWithObject:[then copy]];_pending[key]=waiting;
 __weak typeof(self) weak=self;
 _http(Request(url),^(NSData *body,NSHTTPURLResponse *response,NSError *error){OnMain(^{
  TMCoverLookup *s=weak;NSTimeInterval retry=0;id result=nil;
  if(s){if(s->_pending[key]==waiting)[s->_pending removeObjectForKey:key];result=process(s,body,Status(response),error,&retry);}
  for(void(^w)(id,NSTimeInterval) in waiting)w(result,retry);
 });});
}
- (void)search:(TMCoverAsk *)ask at:(NSUInteger)index{
 if(index>=ask.stores.count){ask.done(nil,0);return;}   // every storefront answered and none matched: final for this song
 NSString *title=Trim(ask.song[@"title"]),*artist=Trim(ask.song[@"artist"]);
 NSString *key=[NSString stringWithFormat:@"%@|%@|%@",ask.stores[index],TMCoverFold(title,YES),TMCoverFold(artist,YES)];
 NSArray *cached=[_searches objectForKey:key];
 if(cached){[self pick:cached ask:ask at:index];return;}
 if(!ask.searches){ask.done(nil,0);return;}   // the cached searches only
 NSTimeInterval wait=_backoffUntil-_clock();if(wait>0){ask.done(nil,MAX(20,wait));return;}
 NSURL *url=TMITunesSearchURL(title,artist,ask.stores[index]);if(!url){ask.done(nil,0);return;}
 __weak typeof(self) weak=self;
 [self fetch:url key:[@"search|" stringByAppendingString:key] ask:ask process:^id(TMCoverLookup *s,NSData *body,NSInteger status,NSError *error,NSTimeInterval *retry){
  if(status==403||status==429){s->_backoffUntil=s->_clock()+60;*retry=60;return nil;}   // Apple's rate limit: nothing more for 60 s
  if(error||!status||status>=500){*retry=20;return nil;}
  NSArray *found=status==200?TMITunesCandidates(body):nil;
  if(found)[s->_searches setObject:found forKey:key];   // a miss too; not a search answer: final for this song, nothing cached
  return found;
 } then:^(NSArray *found,NSTimeInterval retry){
  TMCoverLookup *s=weak;if(!s||!found){ask.done(nil,s?retry:0);return;}
  [s pick:found ask:ask at:index];
 }];
}
- (void)pick:(NSArray *)candidates ask:(TMCoverAsk *)ask at:(NSUInteger)index{
 NSURL *art=TMITunesPick(candidates,ask.song);
 if(!art){[self search:ask at:index+1];return;}   // no match here: the other storefront, if any
 NSString *key=art.absoluteString;NSData *hit=[_images objectForKey:key];if(hit){ask.done(hit,0);return;}
 NSTimeInterval wait=_backoffUntil-_clock();if(wait>0){ask.done(nil,MAX(20,wait));return;}   // Apple's rate limit holds the artwork too
 [self fetch:art key:[@"image|" stringByAppendingString:key] ask:ask process:^id(TMCoverLookup *s,NSData *body,NSInteger status,NSError *error,NSTimeInterval *retry){
  if(error||!status||status>=500||status==403||status==429){*retry=20;return nil;}
  if(status!=200||!body.length||body.length>8*1024*1024)return nil;
  [s->_images setObject:body forKey:key];return body;
 } then:^(NSData *body,NSTimeInterval retry){ask.done(body,retry);}];
}
@end
