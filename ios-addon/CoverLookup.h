#import "MusicHTTP.h"   // TMHTTP: the addon's one HTTPS client type (ephemeral, no cookies, no redirects, 4 MiB cap)
#import <stdint.h>
/* Album covers for songs from the glasses (music from any app; owner decision 7, 2026-12-14): Apple's iTunes Search API,
 * which needs no key and no account. A search URL holds only the song's title and artist (one term), the storefront,
 * media=music, entity=song and limit=10. The headers the lookup sets are a fixed User-Agent and a fixed Accept-Language
 * (en), which replaces the one the transport would build from the phone's language list; the transport keeps no cookies.
 * The language does not change the answer (measured 2026-12-14 on jp, tw, us: the same names with en, zh-CN, ja or none).
 * The album and the duration never leave the phone: they only filter the answer. The artwork comes from Apple's image host
 * (*.mzstatic.com). Nothing is written to disk; the caches last for the app's session. A song is looked up by its text
 * alone. */

/* The text used for matching: Unicode NFKC (full-width to half-width), case, diacritic and width folding, Traditional to
 * Simplified Chinese, trailing tags dropped (in brackets at the end or after a final " - ", a part whose every piece split
 * on / ; and , is a tag: feat./ft./featuring/with and the names after it unless one holds a recording word ("feat. Guest,
 * Live" stays), a whole remaster tag ("Remastered", "2009 Stereo Remaster", "Remastered Album Version", "40th Anniversary
 * Remaster", "Remasterizado 2011"; not "Mono", "Mix", "Edit", "Single Version"), a year beside one, explicit, single, EP;
 * "Live / 2011 Remaster" stays), then punctuation, spaces and control characters removed. keepTags:YES leaves the tags in
 * (for a title the glasses cut, whose tag may be cut too). The text of a title the glasses cut may also end in the start of
 * a remaster tag ("- Remastered 201"); TMITunesPick drops that too. */
FOUNDATION_EXPORT NSString *TMCoverFold(NSString *text,BOOL keepTags);
/* The artists named in one AMS or iTunes artist field, split on , & / 、 ; and feat./ft./featuring, each folded. */
FOUNDATION_EXPORT NSArray<NSString *> *TMCoverArtists(NSString *field);
/* The storefronts to ask, in order, one or two, by the title and artist and the phone's region (two letters, us when none):
 * - Hangul: kr then us when the region is KR, otherwise us alone;
 * - kana (a middle dot ・ or a prolonged sound mark ー alone is not kana): jp, then the region (us when the region is JP);
 * - Han without kana: cn then tw when the region is CN, otherwise tw then us;
 * - otherwise the region, then us when the region is not us.
 * cn and kr are asked only from those regions: measured from a US network on 2026-12-14, both answered no result for every
 * term tried, while tw answered a Han term with the right song. That is a measurement, not a documented rule. */
FOUNDATION_EXPORT NSArray<NSString *> *TMCoverStorefronts(NSString *title,NSString *artist,NSString *region);
/* GET https://itunes.apple.com/search?term=<title artist>&media=music&entity=song&country=<cc>&limit=10, or nil without a
 * title, an artist or a two-letter storefront. */
FOUNDATION_EXPORT NSURL *TMITunesSearchURL(NSString *title,NSString *artist,NSString *country);
/* An artwork URL the phone will download: https on mzstatic.com or a subdomain, port 443, no user, password or fragment. */
FOUNDATION_EXPORT BOOL TMITunesArtAllowed(NSURL *url);
/* A search answer's usable results, in Apple's order: @{title, artist, album (strings), duration_ms (NSNumber, 0 unknown),
 * art (NSURL, artworkUrl100, allowed), compilation (BOOL: the album is credited to somebody else, "Various Artists" mostly)}. A result that is not a song, or has no title, artist or allowed artwork, is left out.
 * nil when the body is not a search answer (not JSON, or no results array). */
FOUNDATION_EXPORT NSArray<NSDictionary *> *TMITunesCandidates(NSData *body);
/* The artwork of the candidate that is the song, or nil. song: title, artist, album, duration_ms, truncated (TMN_TRUNC_*).
 * The rule (a wrong cover is worse than none):
 * - the folded titles are equal; a title the glasses cut needs only to start the candidate's, unless a tag was dropped from
 *   it (the cut fell inside the tag): then the head before the tag must be equal;
 * - the two whole artist fields fold equal, or the song's first artist is one of the candidate's artists and every other
 *   one is too or is named in a feat./ft./featuring/with part of the candidate's title ("Drake, WizKid" takes "Drake" with
 *   "One Dance (feat. Wizkid & Kyla)"); a second artist the candidate names nowhere gets no cover; in a cut field the last
 *   one needs only to start a name;
 * - and the folded albums are equal (a cut album: a start), or both durations are known and within 2 s. A compilation needs the
 *   album match, unless the song names no album.
 * Several pass: an album match first, then an album of the artist's own, then the smallest duration gap, then Apple's order. A song with no title or artist,
 * or with neither a duration nor an album, gets nil. */
FOUNDATION_EXPORT NSURL *TMITunesPick(NSArray<NSDictionary *> *candidates,NSDictionary *song);

@interface TMCoverLookup:NSObject
+ (instancetype)shared;
/* http: the transport (tests pass their own; the app's is TMDefaultHTTP). region: the phone's region code. clock:
 * monotonic seconds, for the back-off. */
- (instancetype)initWithHTTP:(TMHTTP)http region:(NSString *(^)(void))region clock:(NSTimeInterval(^)(void))clock;
/* The encoded artwork (JPEG or PNG bytes) for the song, or nil. retryAfter is 0 when the answer is final for this song (a
 * cover, no match in any storefront, a song the rule can never match, an answer that is not a search answer, an ask no
 * longer wanted), otherwise the seconds after which one more try may help: 20 after a network failure, a timeout or a
 * server error, and the back-off's remaining time (60 s from a search's or an artwork's 403 or 429, at least 20) while Apple
 * refuses: during those 60 s no search and no artwork request goes out. Searches (misses included) and artwork are cached for the session, so
 * asking again for the same song costs no request, and an ask that needs a search or an artwork already on its way waits
 * for that answer instead of sending the same request again. A second storefront is asked only when the first answered with
 * no match, never after an error. done runs once, on the main queue. Main queue only. */
- (void)coverForSong:(NSDictionary *)song done:(void(^)(NSData *image,NSTimeInterval retryAfter))done;
/* The same, with searches:NO taking only cached search answers (no search request; the artwork may still be fetched, unless
 * a request for it already failed for this song: a refinement on the same song sends nothing again), and
 * wanted, when given, asked before every request the lookup would send (the search, the second storefront, the artwork):
 * once it says NO the lookup stops there and ends with nil, 0. A request already out is not recalled. */
- (void)coverForSong:(NSDictionary *)song searches:(BOOL)searches wanted:(BOOL(^)(void))wanted done:(void(^)(NSData *image,NSTimeInterval retryAfter))done;
@end
