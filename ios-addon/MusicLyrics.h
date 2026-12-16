#import "MusicHTTP.h"
#import <stdint.h>
FOUNDATION_EXPORT NSArray<NSDictionary *> *TMParseLRC(NSString *input);
FOUNDATION_EXPORT NSURL *TMLRCLIBGetURL(NSString *title,NSString *artist,NSString *album,uint32_t durationMs);
FOUNDATION_EXPORT NSURL *TMLRCLIBSearchURL(NSString *title,NSString *artist);
/* The lyrics in an answer. Of a search's results: the first with synced lyrics and, with a known duration, a length within 2 s of it.
 * With the title: while the duration is unknown only a result of the same title counts, and one whose lyrics are in the title's own
 * script (kana, hangul or hanzi) goes before a romanized one. */
FOUNDATION_EXPORT NSDictionary *TMLRCLIBRows(NSData *body,NSInteger status,uint32_t durationMs);
FOUNDATION_EXPORT NSDictionary *TMLRCLIBRowsForTitle(NSData *body,NSInteger status,uint32_t durationMs,NSString *title);
/* @[title, artist] as a second search tries them when the published names find nothing: the title without its trailing release tags
 * (feat. and with, remastered, explicit, single or album version, from a film, official video), the first artist alone, and Chinese
 * names in the other script. nil when that is what was asked already. Asked only when the length and an artist are known, and what it finds
 * must have the same title (release tags aside), an artist in common and a length within 2 s. */
FOUNDATION_EXPORT NSArray<NSString *> *TMLyricsPlainNames(NSString *title,NSString *artist);
@interface TMLyrics:NSObject
+ (instancetype)shared;
- (instancetype)initWithHTTP:(TMHTTP)http;
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *rows,NSString *kind,BOOL failed))done;
@end
