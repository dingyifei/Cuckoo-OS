#import "GlassesKnown.h"

static NSString *const Key=@"known.v1";
static BOOL Text(id v){return [v isKindOfClass:NSString.class]&&[v length]>0&&[v length]<=200;}
static BOOL Build(id v){
 if(![v isKindOfClass:NSString.class]||[v length]!=64)return NO;
 NSCharacterSet *other=[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
 return [v rangeOfCharacterFromSet:other].location==NSNotFound;
}
static BOOL Entry(id v){
 return [v isKindOfClass:NSDictionary.class]&&Build(v[@"build"])&&[v[@"time"]isKindOfClass:NSDate.class]&&(!v[@"os"]||Text(v[@"os"]));
}

@implementation TIOGlassesKnown {NSUserDefaults *_defaults;NSMutableDictionary<NSString *,NSString *> *_versions;}
+ (instancetype)shared{
 static TIOGlassesKnown *known;static dispatch_once_t once;
 dispatch_once(&once,^{known=[[TIOGlassesKnown alloc]initWithDefaults:[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.glasses"]];});
 return known;
}
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults{
 if((self=[super init])){_defaults=defaults;_versions=[NSMutableDictionary new];}return self;
}
- (NSMutableDictionary<NSString *,NSDictionary *> *)entries{
 NSMutableDictionary<NSString *,NSDictionary *> *good=[NSMutableDictionary new];NSDictionary *stored=[_defaults dictionaryForKey:Key];
 for(NSString *pair in stored)if(Text(pair)&&Entry(stored[pair]))good[pair]=stored[pair];
 return good;
}
/* nil deletes. */
- (void)store:(NSDictionary *)entry pair:(NSString *)pair{
 NSMutableDictionary<NSString *,NSDictionary *> *all=[self entries];BOOL was=all[pair]!=nil,is=entry!=nil;if(!was&&!is)return;
 if(is)all[pair]=entry;else [all removeObjectForKey:pair];
 [_defaults setObject:all forKey:Key];
 if(was!=is&&_changed)_changed(pair,is);
}
- (BOOL)known:(NSString *)pair{return Text(pair)&&[self entries][pair]!=nil;}

- (void)answered:(NSString *)pair build:(NSString *)build tapped:(BOOL)tapped linkSeen:(BOOL)linkSeen{
 if(!Text(pair)||!Build(build))return;
 if(![build stringByReplacingOccurrencesOfString:@"0" withString:@""].length){[self forget:pair];return;}
 NSDictionary *old=[self entries][pair];if(!old&&!tapped)return;
 /* The same build has the same version, so a refresh keeps it. Another build, or an entry that still waits, takes the noted one. */
 NSString *os=[old[@"build"]isEqual:build]?old[@"os"]:nil;if(!os&&linkSeen)os=_versions[pair];
 NSMutableDictionary *entry=[NSMutableDictionary dictionaryWithDictionary:@{@"build":[build copy],@"time":NSDate.date}];if(os)entry[@"os"]=os;
 [self store:entry pair:pair];
}
- (void)silent:(NSString *)pair tapped:(BOOL)tapped{if(tapped)[self forget:pair];}
- (void)forget:(NSString *)pair{if(Text(pair))[self store:nil pair:pair];}
- (void)forgetAll{
 NSArray<NSString *> *pairs=[self entries].allKeys;[_defaults removeObjectForKey:Key];
 for(NSString *pair in pairs)if(_changed)_changed(pair,NO);
}

- (void)versionRead:(NSString *)version pair:(NSString *)pair{
 if(!Text(version)||!Text(pair))return;
 _versions[pair]=[version copy];_lastVersionPair=[pair copy];
 NSDictionary *entry=[self entries][pair];if(!entry||[entry[@"os"]isEqual:version])return;
 if(entry[@"os"]){[self forget:pair];return;}
 NSMutableDictionary *complete=[entry mutableCopy];complete[@"os"]=[version copy];[self store:complete pair:pair];
}
- (void)linkLost:(NSString *)pair{if(!pair)[_versions removeAllObjects];else if(Text(pair))[_versions removeObjectForKey:pair];}
- (NSString *)versionOf:(NSString *)pair{return Text(pair)?_versions[pair]:nil;}
@end
