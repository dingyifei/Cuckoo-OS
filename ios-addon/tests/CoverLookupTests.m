// Album covers for songs from the glasses (C38, CoverLookup.m): the match rule (a wrong cover is worse than none), the text
// folding, the storefront order, the search URL's shape (of the song, only its title and artist) and the headers the lookup
// sets, the answer parser on a synthetic fixture (argv[1], tests/fixtures/itunes), and the lookup's caches, storefront
// fallback, retry hints, back-off, joined requests and its stop when no longer wanted, on a fake transport with a virtual
// clock. No request reaches the network: the only transport is the fake below, and TMDefaultHTTP (MusicHTTP.m is not
// linked) aborts if anything asks for it.
#import <Foundation/Foundation.h>
#import "CoverLookup.h"
#include "media_codec.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)
TMHTTP TMDefaultHTTP(void){return ^(NSURLRequest *r,TMHTTPDone done){fprintf(stderr,"FAIL: the real transport was asked for %s\n",r.URL.host.UTF8String);abort();};}

static NSString *ArtURL(NSString *tag){return [NSString stringWithFormat:@"https://is1-ssl.mzstatic.com/image/thumb/Music/fixture/%@/100x100bb.jpg",tag];}
static NSDictionary *C(NSString *title,NSString *artist,NSString *album,uint32_t ms,NSString *tag){return @{@"title":title,@"artist":artist,@"album":album,@"duration_ms":@(ms),@"art":[NSURL URLWithString:ArtURL(tag)]};}
static NSDictionary *Song(NSString *title,NSString *artist,NSString *album,uint32_t ms,unsigned cut){return @{@"title":title,@"artist":artist,@"album":album,@"duration_ms":@(ms),@"truncated":@(cut)};}
static NSString *Tag(NSURL *u){return u?u.pathComponents[u.pathComponents.count-2]:nil;}   // the fixture's image tag
static NSString *Pick(NSArray *candidates,NSDictionary *song){return Tag(TMITunesPick(candidates,song));}

static void Fold(void){
 CHECK([TMCoverFold(@"Ｍｏｒｎｉｎｇ　Ｓｉｇｎａｌ",NO) isEqual:@"morningsignal"]);   // full width, case, spaces
 // NFKC: half-width katakana with a voiced mark, and a Roman numeral, which width folding alone leaves apart.
 CHECK([TMCoverFold(@"ｶﾞｰﾙ",NO) isEqual:TMCoverFold(@"ガール",NO)]&&[TMCoverFold(@"Morning Signal Ⅱ",NO) isEqual:TMCoverFold(@"Morning Signal II",NO)]);
 CHECK([TMCoverFold(@"Café Déjà-Vu!",NO) isEqual:TMCoverFold(@"cafe deja vu",NO)]);   // diacritics, punctuation
 CHECK([TMCoverFold(@"後來",NO) isEqual:TMCoverFold(@"后来",NO)]&&[TMCoverFold(@"愛情轉移",NO) isEqual:TMCoverFold(@"爱情转移",NO)]);   // Traditional to Simplified
 CHECK([TMCoverArtists(@"周杰倫") isEqual:TMCoverArtists(@"周杰伦")]);   // a tw answer's artist and a Simplified song field
 NSString *plain=TMCoverFold(@"Morning Signal",NO);
 for(NSString *tagged in @[@"Morning Signal (feat. Guest Singer)",@"Morning Signal [Explicit]",@"Morning Signal - Remastered 2011",@"Morning Signal (2011 Remaster)",
                           @"Morning Signal (with Guest Singer)",@"Morning Signal (Ft. Guest) [Explicit]",@"Morning Signal（feat. Guest）",@"Morning Signal 【Explicit】",
                           @"Morning Signal - Digitally Remastered",@"Morning Signal (Remastered 2009 Version)",@"Morning Signal (2011 Remaster, Explicit)",
                           @"Morning Signal (feat. Guest, Other & Third / 2011 Remaster)"])
  CHECK([TMCoverFold(tagged,NO) isEqual:plain]);
 CHECK([TMCoverFold(@"First Album - Single",NO) isEqual:TMCoverFold(@"First Album",NO)]&&[TMCoverFold(@"First Album - EP",NO) isEqual:TMCoverFold(@"First Album",NO)]);
 // Another recording keeps its words: live, acoustic, a version name.
 for(NSString *other in @[@"Morning Signal (Live)",@"Morning Signal - Live",@"Morning Signal (Acoustic)",@"Morning Signal - Radio Edit"])CHECK(![TMCoverFold(other,NO) isEqual:plain]);
 // Also next to a remaster tag in the same part: a part is a tag only when every piece of it is one.
 for(NSString *other in @[@"Morning Signal - Live at Wembley / 2011 Remaster",@"Morning Signal (Live / Remastered)",@"Morning Signal - Demo / Remastered 2009",
                          @"Morning Signal (Instrumental / Remastered)",@"Morning Signal (Remastered Live Version)",@"Morning Signal (feat. Guest / Live)",
                          @"Morning Signal (Live, 2011 Remaster)"])CHECK(![TMCoverFold(other,NO) isEqual:plain]);
 // Release-only remaster shapes are tags; pieces split on ; too. After feat./with, the later pieces are names ("feat. AC/DC").
 for(NSString *tagged in @[@"Morning Signal - Remastered Album Version",@"Morning Signal - 2011 Remastered Album Version",@"Morning Signal - 40th Anniversary Remaster",
                           @"Morning Signal - Stereo Remaster",@"Morning Signal (2009 Stereo Remaster)",@"Morning Signal - Digitally Remastered 99",
                           @"Morning Signal - Remasterizado 2011",@"Morning Signal - Remastered 2002 Bonus Track",@"Morning Signal - Remastered / 2011",
                           @"Morning Signal (2011 Remaster; Explicit)",@"Morning Signal (feat. Guest A / Guest B)",@"Morning Signal (feat. AC/DC)",
                           @"Morning Signal (with Guest A; Guest B)"])
  CHECK([TMCoverFold(tagged,NO) isEqual:plain]);
 // A mono version, a mix, an edit and a single version are other recordings or cuts; a recording word after feat./with keeps
 // the part ("feat. Guest, Live", "with Live Orchestra"); a bare year is no tag; nor is a remaster tag the text only starts.
 for(NSString *other in @[@"Morning Signal - Mono / Remastered",@"Morning Signal - Remastered Single Version",@"Morning Signal - Remastered 2001 Edit",
                          @"Morning Signal - Remastered 2023 Mix",@"Morning Signal (feat. Guest, Live)",@"Morning Signal (with Live Orchestra)",
                          @"Morning Signal (feat. Guest; Acoustic)",@"Morning Signal - 2011",@"Morning Signal - Remastered 201"])
  CHECK(![TMCoverFold(other,NO) isEqual:plain]);
 CHECK([TMCoverFold(@"(feat. Somebody)",NO) length]);   // a title that is only a tag keeps it
 CHECK([TMCoverFold(@"Morning Signal (feat. Guest)",YES) isEqual:@"morningsignalfeatguest"]);
 CHECK([TMCoverFold(@"  ",NO) isEqual:@""]&&[TMCoverFold((id)NSNull.null,NO) isEqual:@""]);
 NSArray *a=TMCoverArtists(@"Example Artist & Guest Singer, Third One feat. Fourth / Fifth、Sixth; Seventh ft. Eighth");
 CHECK([a isEqual:(@[@"exampleartist",@"guestsinger",@"thirdone",@"fourth",@"fifth",@"sixth",@"seventh",@"eighth"])]);
 CHECK([TMCoverArtists(@"Example Artist，Guest Singer；Third＆Fourth") isEqual:(@[@"exampleartist",@"guestsinger",@"third",@"fourth"])]);   // full-width separators
 CHECK([TMCoverArtists(@"Daft Signal") isEqual:@[@"daftsignal"]]&&[TMCoverArtists(@"Featuring Band") isEqual:@[@"featuringband"]]);   // no split inside a word or at the start
 printf("fold: full width and NFKC, diacritics, Traditional/Simplified, release tags dropped, recordings kept (also beside a remaster tag), artists split\n");
}

static void Rule(void){
 NSArray *one=@[C(@"Morning Signal",@"Example Artist",@"First Album",201000,@"a1")];
 // 1. Exact.
 CHECK([Pick(one,Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)) isEqual:@"a1"]);
 // 2. A feat. tag on one side only, either side; the song's first artist is one of the candidate's.
 NSArray *feat=@[C(@"Night Signal (feat. Guest Singer)",@"Example Artist & Guest Singer",@"Night Signal - Single",185000,@"b6")];
 CHECK([Pick(feat,Song(@"Night Signal",@"Example Artist",@"Some Playlist",185500,0)) isEqual:@"b6"]);
 CHECK([Pick(@[C(@"Night Signal",@"Guest Singer & Example Artist",@"Night Signal",185000,@"b7")],Song(@"Night Signal (feat. Guest Singer)",@"Example Artist, Guest Singer",@"",184000,0)) isEqual:@"b7"]);
 CHECK([Pick(feat,Song(@"Night Signal",@"Guest Singer",@"",185000,0)) isEqual:@"b6"]);   // the song's first artist is the candidate's second
 // The song's first artist must be one of the candidate's artists, and every other one too or credited in a feat./with part
 // of the candidate's title. A second artist the candidate names nowhere (only the song's own title has the feat.): no cover.
 // A band name with a separator never matches an artist named after its first piece. The whole field folded equal also counts.
 CHECK(!Pick(@[C(@"Night Signal",@"Example Artist",@"Night Signal",185000,@"b8")],Song(@"Night Signal (feat. Guest Singer)",@"Example Artist, Guest Singer",@"",184000,0)));
 NSArray *credited=@[C(@"Night Signal (feat. Guest Singer & Third One)",@"Example Artist",@"Night Signal",185000,@"b9")];
 CHECK([Pick(credited,Song(@"Night Signal",@"Example Artist, Guest Singer, Third One",@"",184000,0)) isEqual:@"b9"]);
 CHECK([Pick(credited,Song(@"Night Signal (feat. Guest Singer)",@"Example Artist, Guest Singer",@"",184000,0)) isEqual:@"b9"]);
 CHECK([Pick(credited,Song(@"Night Signal",@"Example Artist feat. Guest Singer",@"",184000,0)) isEqual:@"b9"]);
 CHECK([Pick(credited,Song(@"Night Signal",@"Example Artist, Third One, Guest Si",@"",184000,TMN_TRUNC_ARTIST)) isEqual:@"b9"]);
 CHECK([Pick(@[C(@"夜曲 (feat. 後來樂隊)",@"例子歌手",@"",210000,@"b10")],Song(@"夜曲",@"例子歌手/后来乐队",@"",210500,0)) isEqual:@"b10"]);   // Traditional credit
 CHECK(!Pick(credited,Song(@"Night Signal",@"Guest Singer, Example Artist",@"",184000,0)));   // the lead only in the feat. part
 CHECK(!Pick(credited,Song(@"Night Signal",@"Example Artist, Guest Singer, Fourth",@"",184000,0)));   // Fourth is named nowhere
 CHECK(!Pick(@[C(@"Morning Signal (feat. Wind)",@"Earth",@"Other",201000,@"w0")],Song(@"Morning Signal",@"Earth, Wind & Fire",@"First Album",200000,0)));
 for(NSArray *pair in @[@[@"Earth, Wind & Fire",@"Earth"],@[@"Tyler, The Creator",@"Tyler"],@[@"AC/DC",@"AC"]]){
  CHECK(!Pick(@[C(@"Morning Signal",pair[1],@"Other",201000,@"w1")],Song(@"Morning Signal",pair[0],@"First Album",200000,0)));
  CHECK([Pick(@[C(@"Morning Signal",pair[0],@"Other",201000,@"w2")],Song(@"Morning Signal",pair[0],@"First Album",200000,0)) isEqual:@"w2"]);
 }
 CHECK([Pick(@[C(@"Morning Signal",@"ACDC",@"Other",201000,@"w3")],Song(@"Morning Signal",@"AC/DC",@"First Album",200000,0)) isEqual:@"w3"]);   // whole field
 // A cut artist list: the names before the last are whole, the last needs only to start one of the candidate's.
 CHECK([Pick(@[C(@"Morning Signal",@"Example Artist & Guest Singer",@"Other",201000,@"w4")],Song(@"Morning Signal",@"Example Artist, Guest Si",@"First Album",200000,TMN_TRUNC_ARTIST)) isEqual:@"w4"]);
 CHECK(!Pick(@[C(@"Morning Signal",@"Example Artist",@"Other",201000,@"w5")],Song(@"Morning Signal",@"Example Artist, Guest Si",@"First Album",200000,TMN_TRUNC_ARTIST)));
 CHECK(!Pick(@[C(@"Morning Signal",@"Example Artist & Guest Singer",@"Other",201000,@"w6")],Song(@"Morning Signal",@"Exam, Guest Si",@"First Album",200000,TMN_TRUNC_ARTIST)));   // only the last is a start
 // 3. A title the glasses cut (TMN_TRUNC_TITLE): its start is enough; unmarked, only a whole title. A cut inside the tag too.
 CHECK([Pick(one,Song(@"Morning Sig",@"Example Artist",@"First Album",201000,TMN_TRUNC_TITLE)) isEqual:@"a1"]);
 CHECK(!Pick(one,Song(@"Morning Sig",@"Example Artist",@"First Album",201000,0)));
 CHECK([Pick(feat,Song(@"Night Signal (feat. Gue",@"Example Artist",@"",185000,TMN_TRUNC_TITLE)) isEqual:@"b6"]);
 CHECK([Pick(one,Song(@"Morning Signal",@"Exam",@"First Album",201000,TMN_TRUNC_ARTIST)) isEqual:@"a1"]);   // a cut single artist: its start
 CHECK(!Pick(one,Song(@"Morning Signal",@"Exam, Other",@"First Album",201000,TMN_TRUNC_ARTIST)));          // a cut list: its first name is whole
 CHECK([Pick(one,Song(@"Morning Signal",@"Example Artist",@"First Al",0,TMN_TRUNC_ALBUM)) isEqual:@"a1"]);   // a cut album: its start
 // A cut inside a dropped " - " tag leaves the whole head, which must be equal: "Hey" never takes "Hey Jude" or "Hey (Live)".
 // The titles are cut at 96 bytes, as TMN_TITLE_BYTES cuts them.
 NSString *hey=@"Hey - feat. Somebody With A Very Long Name And Another Guest Singer And A Third One Fr";
 CHECK(!Pick(@[C(@"Hey Jude",@"Example Artist",@"Other",200800,@"j1")],Song(hey,@"Example Artist",@"First Album",200000,TMN_TRUNC_TITLE)));
 CHECK(!Pick(@[C(@"Hey (Live)",@"Example Artist",@"Other",201200,@"j2")],Song(hey,@"Example Artist",@"First Album",200000,TMN_TRUNC_TITLE)));
 CHECK(!Pick(@[C(@"Introduction",@"Example Artist",@"Other",200500,@"j3")],Song(@"Intro - feat. Somebody With A Very Long Name And Another Gu",@"Example Artist",@"First Album",200000,TMN_TRUNC_TITLE)));
 CHECK([Pick(@[C(@"Hey",@"Example Artist",@"Other",200800,@"j4")],Song(hey,@"Example Artist",@"First Album",200000,TMN_TRUNC_TITLE)) isEqual:@"j4"]);
 CHECK([Pick(@[C(@"Hey - feat. Somebody With A Very Long Name And Another Guest Singer And A Third One From Somewhere",@"Example Artist",@"Other",200800,@"j5")],
             Song(hey,@"Example Artist",@"First Album",200000,TMN_TRUNC_TITLE)) isEqual:@"j5"]);
 // A cut that ends inside a remaster tag: the start of a whole remaster tag counts as one (only with the cut bit), so the head
 // must be equal. A cut word that could still become another cut's ("Ed" of "Edit") keeps the part.
 for(NSString *cut in @[@"Morning Signal - Remastered 201",@"Morning Signal - Remastered 2009 Versio",@"Morning Signal - Remastere",@"Morning Signal - 2011 Remastered Albu"])
  CHECK([Pick(one,Song(cut,@"Example Artist",@"First Album",201000,TMN_TRUNC_TITLE)) isEqual:@"a1"]);
 CHECK(!Pick(one,Song(@"Morning Signal - Remastered 201",@"Example Artist",@"First Album",201000,0)));
 CHECK(!Pick(one,Song(@"Morning Signal - Remastered 2001 Ed",@"Example Artist",@"First Album",201000,TMN_TRUNC_TITLE)));
 CHECK([Pick(@[C(@"Morning Signal - Remastered 2001 Edit",@"Example Artist",@"Other",201000,@"a2")],Song(@"Morning Signal - Remastered 2001 Ed",@"Example Artist",@"First Album",201000,TMN_TRUNC_TITLE)) isEqual:@"a2"]);
 CHECK(!Pick(@[C(@"Hey Jude",@"Example Artist",@"Other",200800,@"j6")],Song(@"Hey - Remastered 20",@"Example Artist",@"First Album",200000,TMN_TRUNC_TITLE)));
 // A recording word next to a remaster tag keeps the recordings apart, on either side.
 CHECK(!Pick(@[C(@"Song",@"Example Artist",@"Album",200500,@"r1")],Song(@"Song - Live at Wembley / 2011 Remaster",@"Example Artist",@"Live Album",200000,0)));
 CHECK(!Pick(@[C(@"Song (Live / Remastered)",@"Example Artist",@"Live Album",200500,@"r2")],Song(@"Song",@"Example Artist",@"Album",200000,0)));
 CHECK([Pick(@[C(@"Song (Live / Remastered)",@"Example Artist",@"Other",200500,@"r3")],Song(@"Song - Live / Remastered",@"Example Artist",@"Album",200000,0)) isEqual:@"r3"]);
 // The album half: an album that was not cut is compared whole (a start either way is not enough); a cut album must start the
 // candidate's, never the other way round. The durations are 30 s apart, so only the album could pass.
 CHECK(!Pick(@[C(@"Morning Signal",@"Example Artist",@"First Album",231000,@"k1")],Song(@"Morning Signal",@"Example Artist",@"First",201000,0)));
 CHECK(!Pick(@[C(@"Morning Signal",@"Example Artist",@"First",231000,@"k2")],Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)));
 CHECK(!Pick(@[C(@"Morning Signal",@"Example Artist",@"First",231000,@"k3")],Song(@"Morning Signal",@"Example Artist",@"First Albu",201000,TMN_TRUNC_ALBUM)));
 // 4. A full-width and Traditional/Simplified pair.
 CHECK([Pick(@[C(@"后来",@"Example Artist",@"Album",240000,@"c1")],Song(@"後來",@"Ｅｘａｍｐｌｅ　Ａｒｔｉｓｔ",@"",241000,0)) isEqual:@"c1"]);
 // 5. The same title by another artist: no cover.
 CHECK(!Pick(@[C(@"Morning Signal",@"Other Band",@"First Album",201000,@"d1")],Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)));
 // 6. The same title and artist, 30 s longer and another album (another recording): no cover. 2 s is the edge.
 CHECK(!Pick(@[C(@"Morning Signal",@"Example Artist",@"Live at the Hall",231000,@"e1")],Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)));
 CHECK([Pick(@[C(@"Morning Signal",@"Example Artist",@"Other",203000,@"e2")],Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)) isEqual:@"e2"]);
 CHECK(!Pick(@[C(@"Morning Signal",@"Example Artist",@"Other",203001,@"e3")],Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)));
 // 7. An album match with the duration unknown: cover. 8. Duration unknown and no album: none.
 CHECK([Pick(one,Song(@"Morning Signal",@"Example Artist",@"First Album",0,0)) isEqual:@"a1"]);
 CHECK(!Pick(one,Song(@"Morning Signal",@"Example Artist",@"",0,0)));
 CHECK(!Pick(@[C(@"Morning Signal",@"Example Artist",@"Other",0,@"f1")],Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)));   // the candidate's duration unknown
 // 9. Several pass: the album match wins, then the smallest gap, then Apple's order.
 NSArray *two=@[C(@"Morning Signal",@"Example Artist",@"Hits Collection",201000,@"g1"),C(@"Morning Signal",@"Example Artist",@"First Album",202500,@"g2")];
 CHECK([Pick(two,Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)) isEqual:@"g2"]);
 NSArray *gaps=@[C(@"Morning Signal",@"Example Artist",@"A",202000,@"h1"),C(@"Morning Signal",@"Example Artist",@"B",200500,@"h2"),C(@"Morning Signal",@"Example Artist",@"C",201500,@"h3")];
 CHECK([Pick(gaps,Song(@"Morning Signal",@"Example Artist",@"Other",201000,0)) isEqual:@"h2"]);
 NSArray *ties=@[C(@"Morning Signal",@"Example Artist",@"First Album",0,@"i1"),C(@"Morning Signal",@"Example Artist",@"First Album",0,@"i2")];
 CHECK([Pick(ties,Song(@"Morning Signal",@"Example Artist",@"First Album",0,0)) isEqual:@"i1"]);
 // No title or no artist: none. Junk in the list is skipped.
 CHECK(!Pick(one,Song(@"",@"Example Artist",@"First Album",201000,0))&&!Pick(one,Song(@"Morning Signal",@"",@"First Album",201000,0)));
 CHECK([Pick(@[@"junk",@{@"title":@"Morning Signal"},one[0]],Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)) isEqual:@"a1"]);
 printf("rule: exact, feat. either side, the lead in the artist field and the others there or in the feat. part, cut title/artist/album (a whole head after a dropped or cut remaster tag), recordings beside a remaster tag, uncut albums whole, width and script, other artist none, 30 s gap none, album with no duration, ranking\n");
}

static void Parse(const char *dir){
 NSString *root=@(dir);
 NSArray *found=TMITunesCandidates([NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:@"search_answer.json"]]);
 // 10. The music video, the http artwork, the artwork on another host and the result without artwork are left out.
 CHECK(found.count==2&&[Tag(found[0][@"art"]) isEqual:@"a1"]&&[Tag(found[1][@"art"]) isEqual:@"b6"]);
 CHECK([found[0][@"title"] isEqual:@"Morning Signal"]&&[found[0][@"album"] isEqual:@"First Album"]&&[found[0][@"duration_ms"] isEqual:@201000]);
 CHECK([Tag(TMITunesPick(found,Song(@"Morning Signal",@"Example Artist",@"First Album",201400,0))) isEqual:@"a1"]);
 NSArray *empty=TMITunesCandidates([NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:@"search_empty.json"]]);
 CHECK(empty&&!empty.count&&!TMITunesPick(empty,Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0)));
 // A collection of many artists is marked: its album has an artist of its own who is none of the song's. Such a cover is taken only
 // for its own album, or, after the artist's own ones, for a song that names no album.
 NSDictionary *(^album)(NSString *,NSString *,int,NSString *)=^NSDictionary *(NSString *owner,NSString *name,int ms,NSString *tag){
  NSMutableDictionary *r=[@{@"kind":@"song",@"trackName":@"Morning Signal",@"artistName":@"Example Artist & Guest Singer",@"collectionName":name,@"trackTimeMillis":@(ms),@"artworkUrl100":ArtURL(tag)} mutableCopy];
  if(owner)r[@"collectionArtistName"]=owner;return r;};
 NSArray *marked=TMITunesCandidates([NSJSONSerialization dataWithJSONObject:@{@"results":@[album(@"Various Artists",@"Hits 100",201000,@"hits"),album(@"Example Artist",@"First Album",201900,@"own"),album(nil,@"Other Album",202500,@"plain")]} options:0 error:nil]);
 CHECK([[marked valueForKey:@"compilation"] isEqual:(@[@YES,@NO,@NO])]);
 CHECK([Pick(marked,Song(@"Morning Signal",@"Example Artist",@"Unlisted Album",201000,0)) isEqual:@"own"]);   // not the collection, though its length is closer
 CHECK(!Pick(@[marked[0]],Song(@"Morning Signal",@"Example Artist",@"Unlisted Album",201000,0)));
 CHECK([Pick(marked,Song(@"Morning Signal",@"Example Artist",@"Hits 100",201000,0)) isEqual:@"hits"]);
 CHECK([Pick(marked,Song(@"Morning Signal",@"Example Artist",@"",201000,0)) isEqual:@"own"]&&[Pick(@[marked[0]],Song(@"Morning Signal",@"Example Artist",@"",201000,0)) isEqual:@"hits"]);
 CHECK(!TMITunesCandidates([@"<html>busy</html>" dataUsingEncoding:NSUTF8StringEncoding])&&!TMITunesCandidates([@"[1,2]" dataUsingEncoding:NSUTF8StringEncoding])&&
       !TMITunesCandidates([@"{\"results\":7}" dataUsingEncoding:NSUTF8StringEncoding])&&!TMITunesCandidates(NSData.data)&&!TMITunesCandidates(nil));
 for(NSString *bad in @[@"http://is1-ssl.mzstatic.com/a.jpg",@"https://images.example.com/a.jpg",@"https://mzstatic.com.example.net/a.jpg",@"https://is1.mzstatic.com:8443/a.jpg",
                        @"https://user:pass@is1.mzstatic.com/a.jpg",@"https://is1.mzstatic.com/a.jpg#x",@"ftp://is1.mzstatic.com/a.jpg"])CHECK(!TMITunesArtAllowed([NSURL URLWithString:bad]));
 CHECK(TMITunesArtAllowed([NSURL URLWithString:@"https://is1-ssl.mzstatic.com/a.jpg"])&&TMITunesArtAllowed([NSURL URLWithString:@"https://mzstatic.com:443/a.jpg"])&&!TMITunesArtAllowed(nil));
 printf("parse: fixture gives 2 of 6 results; empty, malformed and unsafe artwork give none\n");
}

static void Storefronts(void){
 // 11. By script and the phone's region (or us). cn and kr only from those regions: Han text goes tw then us (cn then tw from
 //     CN), Hangul us alone (kr then us from KR); kana jp, then the region.
 CHECK([TMCoverStorefronts(@"后来",@"Example",@"US") isEqual:(@[@"tw",@"us"])]);
 CHECK([TMCoverStorefronts(@"後來",@"Example",@"TW") isEqual:(@[@"tw",@"us"])]&&[TMCoverStorefronts(@"后来",@"Example",@"HK") isEqual:(@[@"tw",@"us"])]);
 CHECK([TMCoverStorefronts(@"后来",@"Example",@"cn") isEqual:(@[@"cn",@"tw"])]&&[TMCoverStorefronts(@"后来",@"Example",@"KR") isEqual:(@[@"tw",@"us"])]);
 CHECK([TMCoverStorefronts(@"夜に駆ける",@"Example",@"us") isEqual:(@[@"jp",@"us"])]&&[TMCoverStorefronts(@"夜に駆ける",@"Example",@"JP") isEqual:(@[@"jp",@"us"])]);   // kana wins over Han
 CHECK([TMCoverStorefronts(@"Signal",@"방탄",@"jp") isEqual:@[@"us"]]&&[TMCoverStorefronts(@"Signal",@"방탄",@"US") isEqual:@[@"us"]]&&[TMCoverStorefronts(@"后来",@"방탄",@"CN") isEqual:@[@"us"]]);
 CHECK([TMCoverStorefronts(@"Signal",@"방탄",@"KR") isEqual:(@[@"kr",@"us"])]);
 CHECK([TMCoverStorefronts(@"Morning Signal",@"Example",@"DE") isEqual:(@[@"de",@"us"])]);
 CHECK([TMCoverStorefronts(@"Morning Signal",@"Example",@"us") isEqual:@[@"us"]]);
 CHECK([TMCoverStorefronts(@"Morning Signal",@"Example",nil) isEqual:@[@"us"]]&&[TMCoverStorefronts(@"Morning Signal",@"Example",@"USA") isEqual:@[@"us"]]);
 // The katakana middle dot and the prolonged sound mark (full or half width) are not kana: Han text with them is still Han.
 CHECK([TMCoverStorefronts(@"爱你",@"迈克尔・杰克逊",@"US") isEqual:(@[@"tw",@"us"])]&&[TMCoverStorefronts(@"爱你ー",@"Example",@"US") isEqual:(@[@"tw",@"us"])]&&
       [TMCoverStorefronts(@"爱你ｰ",@"Example",@"US") isEqual:(@[@"tw",@"us"])]);
 CHECK([TMCoverStorefronts(@"ラーメン",@"Example",@"US") isEqual:(@[@"jp",@"us"])]&&[TMCoverStorefronts(@"ﾗｰﾒﾝ",@"Example",@"US") isEqual:(@[@"jp",@"us"])]);
 printf("storefronts: Han tw then us (cn only from CN), Hangul us (kr only from KR), kana jp (・ and ー alone are not kana), the region or us, at most two\n");
}

static void Query(void){
 // 12. The search URL holds the term (title and artist) and four fixed values, nothing else.
 NSURL *u=TMITunesSearchURL(@"Morning Signal",@"Example Artist",@"us");NSURLComponents *c=[NSURLComponents componentsWithURL:u resolvingAgainstBaseURL:NO];
 NSMutableArray *names=[NSMutableArray new];NSMutableDictionary *values=[NSMutableDictionary new];for(NSURLQueryItem *i in c.queryItems){[names addObject:i.name];values[i.name]=i.value;}
 CHECK([c.scheme isEqual:@"https"]&&[c.host isEqual:@"itunes.apple.com"]&&[c.path isEqual:@"/search"]&&!c.port&&!c.user&&!c.fragment);
 CHECK([names isEqual:(@[@"term",@"media",@"entity",@"country",@"limit"])]);
 CHECK([values isEqual:(@{@"term":@"Morning Signal Example Artist",@"media":@"music",@"entity":@"song",@"country":@"us",@"limit":@"10"})]);
 // & = + and non-Latin text stay inside the term.
 NSURL *odd=TMITunesSearchURL(@"Rock & Roll = Life + 1",@"后来 Band",@"cn");NSArray *items=[NSURLComponents componentsWithURL:odd resolvingAgainstBaseURL:NO].queryItems;
 CHECK(items.count==5&&[[items[0] value] isEqual:@"Rock & Roll = Life + 1 后来 Band"]&&![odd.query containsString:@"+"]);
 CHECK(!TMITunesSearchURL(@"",@"Example Artist",@"us")&&!TMITunesSearchURL(@"Morning Signal",@" ",@"us")&&!TMITunesSearchURL(@"Morning Signal",@"Example Artist",@"usa")&&!TMITunesSearchURL(@"Morning Signal",@"Example Artist",@"U1"));
 printf("query: term, media, entity, country, limit only\n");
}

// ---- The lookup on a fake transport --------------------------------------------------------------------------------------
static double VNow=5000;
@interface Fake:NSObject
@property NSMutableArray<NSURLRequest *> *requests;
@property NSMutableDictionary<NSString *,NSData *> *search;   // country -> answer body (200), when no status override
@property NSMutableDictionary<NSString *,NSNumber *> *status;  // country, or "image" -> status
@property BOOL failNetwork;
@end
@implementation Fake
- (instancetype)init{if((self=[super init])){_requests=[NSMutableArray new];_search=[NSMutableDictionary new];_status=[NSMutableDictionary new];}return self;}
- (NSArray<NSURLRequest *> *)to:(NSString *)host{return [_requests filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSURLRequest *r,id b){return [r.URL.host isEqual:host];}]];}
@end
static NSString *Country(NSURLRequest *r){for(NSURLQueryItem *i in [NSURLComponents componentsWithURL:r.URL resolvingAgainstBaseURL:NO].queryItems)if([i.name isEqual:@"country"])return i.value;return nil;}
static NSData *ImageBytes(NSURL *u){return [[@"IMG:" stringByAppendingString:u.path] dataUsingEncoding:NSUTF8StringEncoding];}
static TMCoverLookup *Lookup(Fake *f,NSString *region){
 return [[TMCoverLookup alloc]initWithHTTP:^(NSURLRequest *r,TMHTTPDone done){
  [f.requests addObject:r];BOOL search=[r.URL.host isEqual:@"itunes.apple.com"];NSString *key=search?Country(r):@"image";
  NSInteger status=f.status[key]?f.status[key].integerValue:200;NSData *body=search?f.search[key]:ImageBytes(r.URL);
  NSError *error=f.failNetwork?[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]:nil;
  NSHTTPURLResponse *response=error?nil:[[NSHTTPURLResponse alloc]initWithURL:r.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:nil];
  dispatch_async(dispatch_get_main_queue(),^{done(error?nil:body,response,error);});   // as the real client: later, on the main queue
 } region:^NSString *{return region;} clock:^NSTimeInterval{return VNow;}];
}
static NSData *Look(TMCoverLookup *l,NSDictionary *song,NSTimeInterval *retry){
 __block BOOL ready=NO;__block unsigned calls=0;__block NSData *image;__block NSTimeInterval after=-1;
 [l coverForSong:song done:^(NSData *i,NSTimeInterval t){calls++;image=i;after=t;ready=YES;CHECK(NSThread.isMainThread);}];
 NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:5];while(!ready&&limit.timeIntervalSinceNow>0)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
 for(int i=0;i<5;i++)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
 CHECK(ready&&calls==1);if(retry)*retry=after;return image;
}
static NSData *Fixture(const char *dir,NSString *name){NSData *d=[NSData dataWithContentsOfFile:[@(dir) stringByAppendingPathComponent:name]];CHECK(d.length);return d;}
static NSData *HanAnswer(void){
 return [NSJSONSerialization dataWithJSONObject:@{@"resultCount":@1,@"results":@[@{@"wrapperType":@"track",@"kind":@"song",@"trackName":@"后来",@"artistName":@"Example Artist",
  @"collectionName":@"Album",@"trackTimeMillis":@240000,@"artworkUrl100":ArtURL(@"c1")}]} options:0 error:nil];
}
static void Wait(BOOL(^done)(void)){
 NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:5];while(!done()&&limit.timeIntervalSinceNow>0)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
 for(int i=0;i<5;i++)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
 CHECK(done());
}

static void LookupTests(const char *dir){
 NSData *answer=Fixture(dir,@"search_answer.json"),*empty=Fixture(dir,@"search_empty.json");NSTimeInterval retry;
 NSDictionary *morning=Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0);
 // Found in the first storefront: one search, one image. The requests are GETs with no body; the headers the lookup sets are
 // the fixed User-Agent and Accept-Language en, nothing more; no URL holds the album or the duration.
 Fake *f=[Fake new];f.search[@"us"]=answer;TMCoverLookup *l=Lookup(f,@"US");
 NSData *image=Look(l,morning,&retry);
 CHECK([image isEqual:ImageBytes([NSURL URLWithString:ArtURL(@"a1")])]&&retry==0&&f.requests.count==2);
 NSURLRequest *search=f.requests[0],*art=f.requests[1];
 CHECK([search.URL.host isEqual:@"itunes.apple.com"]&&[Country(search) isEqual:@"us"]&&[art.URL.host isEqual:@"is1-ssl.mzstatic.com"]);
 for(NSURLRequest *r in f.requests){
  CHECK([r.HTTPMethod isEqual:@"GET"]&&!r.HTTPBody.length&&[r.allHTTPHeaderFields isEqual:(@{@"User-Agent":@"TurboIO-ios107/1.0",@"Accept-Language":@"en"})]);
  CHECK(![r.URL.absoluteString containsString:@"First"]&&![r.URL.absoluteString containsString:@"201"]);
 }
 // The same song again, and with its duration refined by a second: no request (search and artwork cached).
 CHECK([Look(l,morning,&retry) isEqual:image]&&retry==0);
 CHECK([Look(l,Song(@"Morning Signal",@"Example Artist",@"First Album",201400,0),NULL) isEqual:image]&&f.requests.count==2);
 // A miss is cached too: another title by the same artist is a new search, then none.
 CHECK(!Look(l,Song(@"Unknown Title",@"Example Artist",@"",200000,0),&retry)&&retry==0&&f.requests.count==3);
 CHECK(!Look(l,Song(@"Unknown Title",@"Example Artist",@"",200000,0),&retry)&&retry==0&&f.requests.count==3);
 // The search key holds the artist: the same title by another artist is a new search.
 CHECK(!Look(l,Song(@"Morning Signal",@"Other Band",@"",201000,0),&retry)&&retry==0&&f.requests.count==4);
 printf("lookup: one search and one image, GETs setting only User-Agent and Accept-Language en, no album or duration; hits and misses cached, per artist\n");

 // The duration arrives later: the first ask (duration 0, an album that does not match) finds no cover; the refined ask
 // takes the cached search and fetches only the image.
 f=[Fake new];f.search[@"us"]=answer;l=Lookup(f,@"us");
 CHECK(!Look(l,Song(@"Morning Signal",@"Example Artist",@"Some Playlist",0,0),&retry)&&retry==0&&[f to:@"itunes.apple.com"].count==1);
 CHECK(Look(l,Song(@"Morning Signal",@"Example Artist",@"Some Playlist",201000,0),&retry)&&retry==0&&[f to:@"itunes.apple.com"].count==1&&f.requests.count==2);
 // Never asked: no artist, no title, neither a duration nor an album.
 NSUInteger before=f.requests.count;
 CHECK(!Look(l,Song(@"Morning Signal",@"",@"First Album",201000,0),&retry)&&retry==0);
 CHECK(!Look(l,Song(@"...",@"Example Artist",@"First Album",201000,0),&retry)&&retry==0);
 CHECK(!Look(l,Song(@"Morning Signal",@"Example Artist",@"",0,0),&retry)&&retry==0);
 CHECK(f.requests.count==before);
 printf("lookup: a refined duration re-uses the cached search; songs the rule cannot match are never asked about\n");

 // Han text from a US phone: tw first; no match there, so us next, then the image. An error in the first storefront ends the
 // lookup (retry hint 20 s) without asking the second.
 NSDictionary *han=Song(@"後來",@"Example Artist",@"",241000,0);NSData *hanAnswer=HanAnswer();
 f=[Fake new];f.search[@"tw"]=empty;f.search[@"us"]=hanAnswer;l=Lookup(f,@"us");
 CHECK([Look(l,han,&retry) isEqual:ImageBytes([NSURL URLWithString:ArtURL(@"c1")])]&&retry==0&&f.requests.count==3&&[Country(f.requests[0]) isEqual:@"tw"]&&[Country(f.requests[1]) isEqual:@"us"]);
 f=[Fake new];f.status[@"tw"]=@500;f.search[@"us"]=hanAnswer;l=Lookup(f,@"us");
 CHECK(!Look(l,han,&retry)&&retry==20&&f.requests.count==1);
 f=[Fake new];f.status[@"tw"]=@404;f.search[@"us"]=hanAnswer;l=Lookup(f,@"us");   // a 404 is final: the second storefront is not asked
 CHECK(!Look(l,han,&retry)&&retry==0&&f.requests.count==1);
 // tw credits the artist in Traditional characters, the song's field is Simplified: the same artist, the cover from tw.
 f=[Fake new];l=Lookup(f,@"US");
 f.search[@"tw"]=[NSJSONSerialization dataWithJSONObject:@{@"resultCount":@1,@"results":@[@{@"wrapperType":@"track",@"kind":@"song",@"trackName":@"晴天",@"artistName":@"周杰倫",
  @"collectionName":@"Album",@"trackTimeMillis":@269000,@"artworkUrl100":ArtURL(@"t1")}]} options:0 error:nil];
 CHECK([Look(l,Song(@"晴天",@"周杰伦",@"",269500,0),&retry) isEqual:ImageBytes([NSURL URLWithString:ArtURL(@"t1")])]&&f.requests.count==2&&[Country(f.requests[0]) isEqual:@"tw"]);
 // From a CN phone: cn first, then tw.
 f=[Fake new];f.search[@"cn"]=empty;f.search[@"tw"]=hanAnswer;l=Lookup(f,@"CN");
 CHECK(Look(l,han,&retry)&&f.requests.count==3&&[Country(f.requests[0]) isEqual:@"cn"]&&[Country(f.requests[1]) isEqual:@"tw"]);
 // An empty answer is a cached miss in each storefront: asked again, nothing is sent.
 f=[Fake new];f.search[@"tw"]=empty;f.search[@"us"]=empty;l=Lookup(f,@"us");
 CHECK(!Look(l,han,&retry)&&retry==0&&f.requests.count==2);CHECK(!Look(l,han,&retry)&&retry==0&&f.requests.count==2);
 f=[Fake new];f.failNetwork=YES;l=Lookup(f,@"us");
 CHECK(!Look(l,morning,&retry)&&retry==20&&f.requests.count==1);
 // Not a search answer (a 404, or a 200 that is not JSON): final, and not cached.
 f=[Fake new];f.status[@"us"]=@404;l=Lookup(f,@"us");CHECK(!Look(l,morning,&retry)&&retry==0);CHECK(!Look(l,morning,&retry)&&retry==0&&f.requests.count==2);
 f=[Fake new];f.search[@"us"]=[@"busy" dataUsingEncoding:NSUTF8StringEncoding];l=Lookup(f,@"us");CHECK(!Look(l,morning,&retry)&&retry==0&&f.requests.count==1);
 // The image fails: a server error may help later (20 s), a 404 does not.
 f=[Fake new];f.search[@"us"]=answer;f.status[@"image"]=@503;l=Lookup(f,@"us");CHECK(!Look(l,morning,&retry)&&retry==20&&f.requests.count==2);
 f.status[@"image"]=@404;CHECK(!Look(l,morning,&retry)&&retry==0&&f.requests.count==3);   // the search came from the cache
 printf("lookup: second storefront only after no match, never after an error; retry hints 20 s or final\n");

 // Apple's rate limit (403 or 429): nothing is sent for 60 s, cached answers still serve, the hint is what is left (at least 20).
 for(NSNumber *code in @[@403,@429]){
  f=[Fake new];f.search[@"us"]=answer;l=Lookup(f,@"us");
  CHECK(Look(l,morning,NULL)&&f.requests.count==2);   // cached before the refusal
  f.status[@"us"]=code;CHECK(!Look(l,Song(@"Night Signal",@"Example Artist",@"",185000,0),&retry)&&retry==60&&f.requests.count==3);
  VNow+=30;CHECK(!Look(l,Song(@"Third Signal",@"Example Artist",@"",185000,0),&retry)&&retry==30&&f.requests.count==3);
  VNow+=25;CHECK(!Look(l,Song(@"Third Signal",@"Example Artist",@"",185000,0),&retry)&&retry==20&&f.requests.count==3);
  CHECK(Look(l,morning,&retry)&&retry==0&&f.requests.count==3);   // from the caches
  VNow+=6;[f.status removeAllObjects];CHECK(Look(l,Song(@"Night Signal",@"Example Artist",@"",185000,0),&retry)&&retry==0&&f.requests.count==5);
 }
 // The hold covers the artwork too: a song whose search is cached but whose image is not (asked first without its duration)
 // sends nothing during the 60 s, and gets the time left; after the hold, the image.
 f=[Fake new];f.search[@"us"]=answer;l=Lookup(f,@"us");
 CHECK(!Look(l,Song(@"Morning Signal",@"Example Artist",@"Some Playlist",0,0),&retry)&&retry==0&&f.requests.count==1);
 f.status[@"us"]=@429;CHECK(!Look(l,Song(@"Night Signal",@"Example Artist",@"",185000,0),&retry)&&retry==60&&f.requests.count==2);
 VNow+=10;CHECK(!Look(l,Song(@"Morning Signal",@"Example Artist",@"Some Playlist",201000,0),&retry)&&retry==50&&f.requests.count==2);
 VNow+=51;CHECK(Look(l,Song(@"Morning Signal",@"Example Artist",@"Some Playlist",201000,0),&retry)&&retry==0&&f.requests.count==3&&[f to:@"is1-ssl.mzstatic.com"].count==1);
 // An artwork 403 or 429 starts the same hold: hint 60, then no search and no artwork request until it ends.
 for(NSNumber *code in @[@403,@429]){
  f=[Fake new];f.search[@"us"]=answer;f.status[@"image"]=code;l=Lookup(f,@"us");
  CHECK(!Look(l,morning,&retry)&&retry==60&&f.requests.count==2);
  [f.status removeAllObjects];VNow+=10;
  CHECK(!Look(l,Song(@"Night Signal",@"Example Artist",@"",185000,0),&retry)&&retry==50&&f.requests.count==2);
  CHECK(!Look(l,morning,&retry)&&retry==50&&f.requests.count==2);
  VNow+=51;CHECK(Look(l,morning,&retry)&&retry==0&&f.requests.count==3);
 }
 // The phone's region picks the first storefront for Latin text.
 f=[Fake new];f.search[@"de"]=answer;l=Lookup(f,@"DE");CHECK(Look(l,morning,NULL)&&[Country(f.requests[0]) isEqual:@"de"]);
 // End to end: an instrumental marked "Instrumental / Remastered" 400 ms from the vocal song, and the vocal recording 1.9 s
 // away on another album. The instrumental keeps its words, so the vocal's cover is fetched.
 NSDictionary *(^track)(NSString *,NSString *,int,NSString *)=^NSDictionary *(NSString *title,NSString *album,int ms,NSString *tag){
  return @{@"wrapperType":@"track",@"kind":@"song",@"trackName":title,@"artistName":@"Example Artist",@"collectionName":album,@"trackTimeMillis":@(ms),@"artworkUrl100":ArtURL(tag)};};
 f=[Fake new];f.search[@"us"]=[NSJSONSerialization dataWithJSONObject:@{@"resultCount":@2,@"results":@[track(@"Song (Instrumental / Remastered)",@"Album (Instrumentals)",200400,@"instrumental"),
  track(@"Song",@"Album",201900,@"vocal")]} options:0 error:nil];l=Lookup(f,@"us");
 CHECK([Look(l,Song(@"Song",@"Example Artist",@"Album (Deluxe)",200000,0),&retry) isEqual:ImageBytes([NSURL URLWithString:ArtURL(@"vocal")])]&&[f to:@"is1-ssl.mzstatic.com"].count==1);
 printf("lookup: a search's or an artwork's 403 and 429 hold every search and artwork request for 60 s; the region chooses the storefront\n");
}

// An ask that needs a search or an artwork already on its way waits for that answer; searches:NO takes only cached searches;
// an ask no longer wanted stops before its next request (the second storefront, the artwork), and one never wanted sends none.
static void AskTests(const char *dir){
 NSData *answer=Fixture(dir,@"search_answer.json"),*empty=Fixture(dir,@"search_empty.json");NSDictionary *morning=Song(@"Morning Signal",@"Example Artist",@"First Album",201000,0);
 __block unsigned calls=0;__block NSData *first,*second;__block NSTimeInterval after=-1;NSTimeInterval retry;
 void(^one)(NSData *,NSTimeInterval)=^(NSData *i,NSTimeInterval t){calls++;first=i;after=t;CHECK(NSThread.isMainThread);};
 // Two asks for the same song, the second with its duration refined while the first search is out: one search, one image.
 Fake *f=[Fake new];f.search[@"us"]=answer;TMCoverLookup *l=Lookup(f,@"us");
 [l coverForSong:Song(@"Morning Signal",@"Example Artist",@"Some Playlist",201000,0) done:^(NSData *i,NSTimeInterval t){calls++;first=i;}];
 [l coverForSong:Song(@"Morning Signal",@"Example Artist",@"Some Playlist",201500,0) done:^(NSData *i,NSTimeInterval t){calls++;second=i;}];
 CHECK(f.requests.count==1);Wait(^BOOL{return calls==2;});
 CHECK(first&&[first isEqual:second]&&[f to:@"itunes.apple.com"].count==1&&[f to:@"is1-ssl.mzstatic.com"].count==1);
 // searches:NO: nothing cached, nothing sent; once the search is cached (a miss for a song with no duration), the refined
 // song picks from it and only its image is fetched.
 f=[Fake new];f.search[@"us"]=answer;l=Lookup(f,@"us");calls=0;
 [l coverForSong:morning searches:NO wanted:nil done:one];Wait(^BOOL{return calls==1;});CHECK(!first&&after==0&&f.requests.count==0);
 CHECK(!Look(l,Song(@"Morning Signal",@"Example Artist",@"Some Playlist",0,0),NULL)&&f.requests.count==1);
 calls=0;[l coverForSong:Song(@"Morning Signal",@"Example Artist",@"Some Playlist",201000,0) searches:NO wanted:nil done:one];Wait(^BOOL{return calls==1;});
 CHECK(first&&after==0&&f.requests.count==2&&[f to:@"itunes.apple.com"].count==1);
 // No longer wanted after the first storefront's search went out (no match there): the second storefront is not asked.
 __block BOOL wanted=YES;BOOL(^still)(void)=^BOOL{return wanted;};
 f=[Fake new];f.search[@"tw"]=empty;f.search[@"us"]=HanAnswer();l=Lookup(f,@"us");calls=0;
 [l coverForSong:Song(@"後來",@"Example Artist",@"",241000,0) searches:YES wanted:still done:one];CHECK(f.requests.count==1);
 wanted=NO;Wait(^BOOL{return calls==1;});CHECK(!first&&after==0&&f.requests.count==1);
 // No longer wanted after the search went out (a match): no artwork request.
 f=[Fake new];f.search[@"us"]=answer;l=Lookup(f,@"us");calls=0;wanted=YES;
 [l coverForSong:morning searches:YES wanted:still done:one];CHECK(f.requests.count==1);
 wanted=NO;Wait(^BOOL{return calls==1;});CHECK(!first&&after==0&&f.requests.count==1&&![f to:@"is1-ssl.mzstatic.com"].count);
 // Not wanted from the start: no request at all. Wanted throughout: the cover, as without the check.
 calls=0;[l coverForSong:Song(@"Night Signal",@"Example Artist",@"",185000,0) searches:YES wanted:^BOOL{return NO;} done:one];Wait(^BOOL{return calls==1;});
 CHECK(!first&&after==0&&f.requests.count==1);
 calls=0;wanted=YES;[l coverForSong:morning searches:YES wanted:still done:one];Wait(^BOOL{return calls==1;});CHECK(first&&f.requests.count==2);
 // An artwork that failed for this song, final (404) or not (503, its one retry spent), is not asked again by a cached-only
 // re-pick (a duration refined on the same song); a new lookup (searches:YES) asks again.
 for(NSNumber *code in @[@404,@503]){
  f=[Fake new];f.search[@"us"]=answer;f.status[@"image"]=code;l=Lookup(f,@"us");
  CHECK(!Look(l,morning,&retry)&&retry==(code.intValue==404?0:20)&&f.requests.count==2);
  calls=0;[l coverForSong:Song(@"Morning Signal",@"Example Artist",@"First Album",201500,0) searches:NO wanted:nil done:one];Wait(^BOOL{return calls==1;});
  CHECK(!first&&after==0&&f.requests.count==2);
  [f.status removeAllObjects];calls=0;[l coverForSong:morning searches:YES wanted:nil done:one];Wait(^BOOL{return calls==1;});
  CHECK(first&&after==0&&f.requests.count==3&&[f to:@"is1-ssl.mzstatic.com"].count==2);
 }
 printf("asks: a search and an image already out are joined (1 and 1 for two asks); searches:NO sends no search, nor an artwork that failed; not wanted: no second storefront, no artwork, nothing\n");
}

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2);
 Fold();Rule();Parse(argv[1]);Storefronts();Query();LookupTests(argv[1]);AskTests(argv[1]);
 printf("music-cover-lookup: PASS (%u checks)\n",Checks);
}return 0;}
