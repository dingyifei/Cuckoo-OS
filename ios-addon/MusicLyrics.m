#import "MusicLyrics.h"
#import <math.h>
static const NSInteger TMPauseMs=5000;
static const NSUInteger TMMaxLineBytes=240,TMMaxLines=192;   // what the lens takes (music.c index_lyrics, TM_LINES)
NSArray<NSDictionary *> *TMParseLRC(NSString *input){
 if(![input isKindOfClass:NSString.class]||input.length>200000)return @[];
 NSRegularExpression *stamp=[NSRegularExpression regularExpressionWithPattern:@"\\[(\\d{1,3}):(\\d{2})(?:[.:](\\d{1,3}))?\\]" options:0 error:nil],
                     *word=[NSRegularExpression regularExpressionWithPattern:@"<\\d{1,3}:\\d{2}(?:[.:]\\d{1,3})?>" options:0 error:nil],
                     *offsetRE=[NSRegularExpression regularExpressionWithPattern:@"\\[offset:\\s*([+-]?\\d+)\\s*\\]" options:NSRegularExpressionCaseInsensitive error:nil];
 NSTextCheckingResult *off=[offsetRE firstMatchInString:input options:0 range:NSMakeRange(0,input.length)];
 NSInteger offset=off?[[input substringWithRange:[off rangeAtIndex:1]] integerValue]:0;offset=MAX(-60000,MIN(60000,offset));
 NSMutableArray<NSDictionary *> *lines=[NSMutableArray new];
 for(NSString *line in [input componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]){
  NSArray<NSTextCheckingResult *> *matches=[stamp matchesInString:line options:0 range:NSMakeRange(0,line.length)];if(!matches.count)continue;
  NSString *text=[line substringFromIndex:NSMaxRange(matches.lastObject.range)];
  text=[word stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0,text.length) withTemplate:@""];   // a time before each word: not text
  text=[[[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet] componentsJoinedByString:@""];
  for(NSTextCheckingResult *m in matches){
   NSInteger min=[[line substringWithRange:[m rangeAtIndex:1]] integerValue],sec=[[line substringWithRange:[m rangeAtIndex:2]] integerValue];if(sec>59)continue;
   NSRange r=[m rangeAtIndex:3];NSString *frac=r.location==NSNotFound?@"":[line substringWithRange:r];
   NSInteger ms=frac.integerValue*(frac.length==1?100:frac.length==2?10:1);
   NSInteger t=(min*60+sec)*1000+ms-offset;   // [offset:+500] makes the lines come 500 ms earlier, a minus later (the LRC format)
   if(t<=86400000)[lines addObject:@{@"ms":@(t),@"text":text}];
  }
 }
 [lines sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(id a,id b){return [a[@"ms"] compare:b[@"ms"]];}];
 // The lens shows one row at a time, so of two lines with one time (an original and its translation, two voices) only the last was ever
 // seen. They become one row, in the file's order, while the lens takes its length.
 NSMutableArray<NSDictionary *> *rows=[NSMutableArray new];NSInteger last=0;
 for(NSUInteger i=0;i<lines.count;i++){
  NSInteger t=[lines[i][@"ms"] integerValue];NSString *text=lines[i][@"text"],*before=rows.lastObject[@"text"];
  if(!text.length){   // a time without words: the singing stops. A long pause shows an ellipsis instead of the last line; a short one nothing
   if(!rows.count||t==last||(i+1<lines.count&&[lines[i+1][@"ms"] integerValue]-t<TMPauseMs))continue;
   text=@"…";
  }
  if(rows.count&&t==last){
   NSString *both=[NSString stringWithFormat:@"%@ / %@",before,text];
   if(![before isEqual:text]&&[both lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=TMMaxLineBytes)rows[rows.count-1]=@{@"ms":rows.lastObject[@"ms"],@"text":both};
   continue;
  }
  if(rows.count==TMMaxLines)break;
  [rows addObject:@{@"ms":@(MAX(0,t)),@"text":text}];last=t;
 }
 return rows;
}
static NSDictionary *None(void){return @{ @"kind":@"none", @"rows":@[] };}
NSURL *TMLRCLIBGetURL(NSString *title,NSString *artist,NSString *album,uint32_t durationMs){if(!title.length||!artist.length)return nil;NSURLComponents *c=[NSURLComponents componentsWithString:@"https://lrclib.net/api/get"];c.queryItems=@[[NSURLQueryItem queryItemWithName:@"track_name" value:title],[NSURLQueryItem queryItemWithName:@"artist_name" value:artist],[NSURLQueryItem queryItemWithName:@"duration" value:[NSString stringWithFormat:@"%ld",lround(durationMs/1000.0)]]];c.percentEncodedQuery=[c.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];return c.URL;}
NSURL *TMLRCLIBSearchURL(NSString *title,NSString *artist){if(!title.length)return nil;NSURLComponents *c=[NSURLComponents componentsWithString:@"https://lrclib.net/api/search"];NSURLQueryItem *track=[NSURLQueryItem queryItemWithName:@"track_name" value:title];
 c.queryItems=artist.length?@[track,[NSURLQueryItem queryItemWithName:@"artist_name" value:artist]]:@[track];c.percentEncodedQuery=[c.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];return c.URL;}
static NSDictionary *RowsForObject(id obj){if(![obj isKindOfClass:NSDictionary.class])return None();id synced=obj[@"syncedLyrics"];if([synced isKindOfClass:NSString.class]){NSArray *rows=TMParseLRC(synced);return rows.count?@{@"kind":@"synced",@"rows":rows}:None();}id instrumental=obj[@"instrumental"];if([instrumental isKindOfClass:NSNumber.class]&&[instrumental boolValue])return @{@"kind":@"instrumental",@"rows":@[]};return None();}
static NSRegularExpression *Pattern(NSString *pattern){return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];}
static NSString *Trimmed(NSString *s){return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];}
static BOOL Has(NSString *s,NSString *set){return [s rangeOfString:set options:NSRegularExpressionSearch].location!=NSNotFound;}
static NSString *const Kana=@"[\\u3040-\\u30FA\\u31F0-\\u31FF]",*const Hangul=@"[\\u1100-\\u11FF\\u3130-\\u318F\\uAC00-\\uD7A3]",*const Hanzi=@"[\\u3400-\\u4DBF\\u4E00-\\u9FFF]";
// Live, acoustic, remix and the like are another recording and stay. The length check of the search refuses what slips through.
static NSString *PlainTitle(NSString *title){
 static NSRegularExpression *bracket,*dash,*tag;static dispatch_once_t once;
 dispatch_once(&once,^{
  bracket=Pattern(@"\\s*[(\\[（【]([^()\\[\\]（）【】]*)[)\\]）】]\\s*$");dash=Pattern(@"\\s+[-–—]\\s+([^-–—]*)$");
  tag=Pattern(@"^\\s*(?:(?:(?:feat|ft)\\.?|featuring|with|from)\\s.*|.*\\bre-?master.*|explicit|single|(?:single|album) version|(?:official )?(?:music |lyrics? )?(?:video|audio))\\s*$");
 });
 NSString *s=title;
 for(int i=0;i<3;i++){
  NSRange all=NSMakeRange(0,s.length);NSTextCheckingResult *m=[bracket firstMatchInString:s options:0 range:all]?:[dash firstMatchInString:s options:0 range:all];
  if(!m)break;
  NSString *inside=[s substringWithRange:[m rangeAtIndex:1]],*rest=[s substringToIndex:m.range.location];
  if(![tag firstMatchInString:inside options:0 range:NSMakeRange(0,inside.length)]||!Trimmed(rest).length)break;
  s=rest;
 }
 return Trimmed(s);
}
static NSRegularExpression *ArtistSeparator(void){
 static NSRegularExpression *separator;static dispatch_once_t once;
 // An x in front of another separator belongs to the name ("First X & Second"), and so does one that starts it ("First, X Second").
 dispatch_once(&once,^{separator=Pattern(@"\\s*(?:[,，、;；/]\\s*|\\s&\\s|\\s(?:feat|ft)\\.?\\s|\\sfeaturing\\s|\\sx\\s(?!(?:&|x|(?:feat|ft)\\.?|featuring)\\s))");});
 return separator;
}
static NSString *FirstArtist(NSString *artist){
 NSTextCheckingResult *m=[ArtistSeparator() firstMatchInString:artist options:0 range:NSMakeRange(0,artist.length)];
 NSString *first=m?Trimmed([artist substringToIndex:m.range.location]):artist;
 return first.length?first:artist;
}
NSArray<NSString *> *TMLyricsPlainNames(NSString *title,NSString *artist){
 NSString *t=PlainTitle(title),*a=FirstArtist(artist?:@"");
 // Japanese keeps its kanji. A Chinese name goes to Simplified, or to Traditional when it is Simplified already.
 NSString *both=[t stringByAppendingString:a];
 if(Has(both,Hanzi)&&!Has(both,Kana))for(NSString *script in @[@"Hant-Hans",@"Hans-Hant"]){
  NSString *t2=[t stringByApplyingTransform:script reverse:NO]?:t,*a2=[a stringByApplyingTransform:script reverse:NO]?:a;
  if(![t2 isEqual:t]||![a2 isEqual:a]){t=t2;a=a2;break;}
 }
 return [t isEqual:title]&&[a isEqual:artist?:@""]?nil:@[t,a];
}
// A name for comparing: without case, accents, width, punctuation and the Chinese script; a title also without its tags.
static NSString *Key(NSString *name){
 NSString *s=[name stringByFoldingWithOptions:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch|NSWidthInsensitiveSearch locale:nil];
 s=[s stringByApplyingTransform:@"Hant-Hans" reverse:NO]?:s;
 return [[s componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet] componentsJoinedByString:@""];
}
static NSString *TitleKey(NSString *title){return Key(PlainTitle(title));}
static NSSet<NSString *> *ArtistKeys(NSString *artist){
 NSMutableSet *keys=[NSMutableSet new];
 NSString *lines=[ArtistSeparator() stringByReplacingMatchesInString:artist options:0 range:NSMakeRange(0,artist.length) withTemplate:@"\n"];
 for(NSString *name in [lines componentsSeparatedByString:@"\n"]){NSString *key=Key(name);if(key.length)[keys addObject:key];}
 return keys;
}
// The plainer names find more than the song asked for ("Tyler, The Creator" is asked as "Tyler"), and so does a title without an artist, so
// there the length alone is not enough.
static BOOL SameSong(NSDictionary *item,NSString *title,NSString *artist){
 id t=item[@"trackName"],a=item[@"artistName"];
 if(![t isKindOfClass:NSString.class]||![TitleKey(t) isEqual:TitleKey(title)])return NO;
 return !artist.length||([a isKindOfClass:NSString.class]&&[ArtistKeys(a) intersectsSet:ArtistKeys(artist)]);
}
// artist: nil for the published names, which are matched by length alone. Else every result must be the same song by SameSong: given for the
// plainer names, and empty for a song without an artist, where the title is compared.
static NSDictionary *RowsForSong(NSData *body,NSInteger status,uint32_t durationMs,NSString *title,NSString *artist){
 if(status!=200||!body.length)return None();
 id obj=[NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
 if([obj isKindOfClass:NSDictionary.class])return RowsForObject(obj);
 if(![obj isKindOfClass:NSArray.class])return None();
 NSString *script=!title?nil:Has(title,Kana)?Kana:Has(title,Hangul)?Hangul:Has(title,Hanzi)?Hanzi:nil;NSDictionary *first=nil;
 for(id item in obj){
  if(![item isKindOfClass:NSDictionary.class]||![item[@"syncedLyrics"] isKindOfClass:NSString.class])continue;
  if(durationMs){
   id duration=item[@"duration"];if(![duration isKindOfClass:NSNumber.class])continue;
   double dur=[duration doubleValue];if(!isfinite(dur)||dur<0||fabs(dur-durationMs/1000.0)>2)continue;
   if(artist&&!SameSong(item,title,artist))continue;
  }else if(title&&[item[@"trackName"] isKindOfClass:NSString.class]&&![TitleKey(item[@"trackName"]) isEqual:TitleKey(title)])continue;
  NSDictionary *r=RowsForObject(item);if(![r[@"kind"] isEqual:@"synced"])continue;
  if(!script||Has(item[@"syncedLyrics"],script))return r;
  if(!first)first=r;
 }
 return first?:None();
}
NSDictionary *TMLRCLIBRows(NSData *body,NSInteger status,uint32_t durationMs){return RowsForSong(body,status,durationMs,nil,nil);}
NSDictionary *TMLRCLIBRowsForTitle(NSData *body,NSInteger status,uint32_t durationMs,NSString *title){return RowsForSong(body,status,durationMs,title,nil);}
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
- (void)ask:(NSArray<NSURL *> *)urls title:(NSString *)title artist:(NSString *)artist durationMs:(uint32_t)durationMs done:(void(^)(NSDictionary *found,BOOL failed))done{
 if(!urls.count){done(None(),NO);return;}
 NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:urls[0]];request.HTTPMethod=@"GET";[request setValue:@"TurboIO-ios107/1.0" forHTTPHeaderField:@"User-Agent"];
 self.http(request,^(NSData *body,NSHTTPURLResponse *response,NSError *error){
  if(error||(response.statusCode>=400&&response.statusCode!=404&&response.statusCode<=599)){done(None(),YES);return;}
  NSDictionary *found=RowsForSong(body,response.statusCode,durationMs,title,artist);
  if(![found[@"kind"] isEqual:@"none"]){done(found,NO);return;}
  [self ask:[urls subarrayWithRange:NSMakeRange(1,urls.count-1)] title:title artist:artist durationMs:durationMs done:done];
 });
}
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{
 NSDictionary *hit=trackID.length?[_cache objectForKey:trackID]:nil;
 if(hit&&(!hit[@"until"]||[hit[@"until"] doubleValue]>NSProcessInfo.processInfo.systemUptime)){if(done)done(hit[@"rows"],hit[@"kind"],NO);return;}
 // A title alone (a radio stream's "Live") fits anybody's song: with neither an artist nor a length no result can be checked.
 if(!title.length||durationMs>=TMLongestSongMs||(!artist.length&&!durationMs)){if(done)done(@[],@"none",NO);return;}
 NSMutableArray<NSURL *> *urls=[NSMutableArray new];NSURL *get=TMLRCLIBGetURL(title,artist,album,durationMs);
 if(get)[urls addObject:get];
 [urls addObject:TMLRCLIBSearchURL(title,artist)];
 void(^finish)(NSDictionary *,BOOL,BOOL)=^(NSDictionary *found,BOOL failed,BOOL keep){
  if(trackID.length&&keep){
   NSMutableDictionary *kept=[found mutableCopy];
   if([found[@"kind"] isEqual:@"none"])kept[@"until"]=@(NSProcessInfo.processInfo.systemUptime+TMMissSeconds);
   [self.cache setObject:kept forKey:trackID];
  }
  if(done)done(found[@"rows"],found[@"kind"],failed);
 };
 // With the length and an artist known, a match can be checked, so plainer names may be tried once too. The published names are answered by then: if this
 // one request fails, the song has no synced lyrics as before, only not for the next hour.
 NSArray<NSString *> *plain=durationMs&&artist.length?TMLyricsPlainNames(title,artist):nil;
 [self ask:urls title:title artist:artist.length?nil:@"" durationMs:durationMs done:^(NSDictionary *found,BOOL failed){
  if(failed||!plain||![found[@"kind"] isEqual:@"none"]){finish(found,failed,!failed);return;}
  [self ask:@[TMLRCLIBSearchURL(plain[0],plain[1])] title:title artist:artist durationMs:durationMs done:^(NSDictionary *more,BOOL lost){finish(more,NO,!lost);}];
 }];
}
@end
