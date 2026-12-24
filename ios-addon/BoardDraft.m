#import "BoardDraft.h"
#import <CommonCrypto/CommonDigest.h>
#include "board/tb_cfg.h"
#include <string.h>

static NSString *const Local=@"local",*const LastKey=@"board.last",*const TakenKey=@"board.local";   /* TakenKey: the file name of the pair that took the local draft over, until that is written */
static NSData *BuiltIn(void){size_t n=0;const uint8_t *r=tb_strip_default(&n);return [NSData dataWithBytes:r length:n];}
/* The record of a layout; nil when the glasses would refuse it. */
static NSData *Record(const TIOBoardLayout *l,uint32_t generation,unsigned *code,size_t *off){
 uint8_t out[TB_REC_MAX];size_t n=tio_board_encode(l,generation,out,code,off);return n?[NSData dataWithBytes:out length:n]:nil;
}
static BOOL Same(NSData *a,NSData *b){return tio_board_same(a.bytes,a.length,b.bytes,b.length);}
static BOOL Reads(NSData *d,TIOBoardLayout *l){return tio_board_decode(d.bytes,d.length,l,NULL,NULL);}
/* By the pair's id alone: a name that held the app's version too would lose every draft at an update. */
static NSString *FileName(NSString *peer){
 NSData *d=[peer dataUsingEncoding:NSUTF8StringEncoding];unsigned char hash[CC_SHA256_DIGEST_LENGTH];CC_SHA256(d.bytes,(CC_LONG)d.length,hash);
 NSMutableString *s=[NSMutableString new];for(int i=0;i<16;i++)[s appendFormat:@"%02x",hash[i]];return s;
}
static BOOL IsFileName(id s){
 if(![s isKindOfClass:NSString.class]||[s length]!=32)return NO;
 return [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location==NSNotFound;
}
static BOOL Is32(id n){return !n||([n isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)n)!=CFBooleanGetTypeID()&&[n compare:@0]!=NSOrderedAscending&&[n compare:@(UINT32_MAX)]!=NSOrderedDescending&&[n isEqual:@([n unsignedIntValue])]);}
static BOOL IsData(id d){return !d||[d isKindOfClass:NSData.class];}
static BOOL IsPending(id p){
 if(!p)return YES;if(![p isKindOfClass:NSDictionary.class])return NO;
 return ([p[@"kind"] isEqual:@"send"]||[p[@"kind"] isEqual:@"reset"])&&[p[@"bytes"] isKindOfClass:NSData.class]&&p[@"before"]&&Is32(p[@"before"])&&[p[@"at"] isKindOfClass:NSDate.class];
}

@implementation TIOBoardDraft{
 NSURL *_folder;NSUserDefaults *_defaults;
 NSString *_name;              /* of the file that is open: a pair's, or Local */
 TIOBoardLayout _layout;BOOL _has;   /* _has: a draft of this phone's own; without one _layout is the built-in layout */
 NSData *_base;uint32_t _generation,_client,_sends;NSDictionary *_pending;
 BOOL _foreign,_writeFailed,_dirty;NSUInteger _edit;
 NSData *_met;uint32_t _metGeneration;   /* what the user is asked about */
 NSMutableDictionary<NSString *,NSDictionary *> *_unwritten;   /* the contents of files left open by a failed write */
}
- (instancetype)initWithFolder:(NSURL *)folder defaults:(NSUserDefaults *)defaults{
 if((self=[super init])){
  _folder=folder;_defaults=defaults;_unwritten=[NSMutableDictionary new];
  /* The settings can come back from a backup without the files. A pair without a file then has nothing here, and what is arranged before the
   * first connection must be the local draft, for whichever pair comes first. Not while a pair has that one but could not write it yet: it is
   * that pair's own, and opened here it would be changed without it. */
  if(![self exists:Local])[defaults removeObjectForKey:TakenKey];
  id last=[defaults objectForKey:LastKey];if(IsFileName(last)&&([self exists:last]||[defaults objectForKey:TakenKey]))[self openPair:last];else [self open:Local];
 }return self;
}

/* ---- files ---- */
- (NSURL *)file:(NSString *)name{return [_folder URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"plist"]];}
- (BOOL)exists:(NSString *)name{return _unwritten[name]||[NSFileManager.defaultManager fileExistsAtPath:[self file:name].path];}
/* nil: no file, or one that this app can't use; that one is kept beside as .old. v is the file's version. A record that this app can't read is
 * dropped from a file with v 1 without a copy, so an app that writes drafts in a newer kind of record has to raise v, or use another folder. */
- (NSDictionary *)contents:(NSString *)name{
 if(_unwritten[name])return _unwritten[name];
 NSURL *file=[self file:name];NSFileManager *fm=NSFileManager.defaultManager;if(![fm fileExistsAtPath:file.path])return nil;
 NSData *d=[NSData dataWithContentsOfURL:file options:0 error:nil];
 NSDictionary *v=d?[NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:nil]:nil;
 if([v isKindOfClass:NSDictionary.class]&&Is32(v[@"v"])&&[v[@"v"] isEqual:@1]&&Is32(v[@"client"])&&Is32(v[@"sends"])&&Is32(v[@"gen"])&&IsData(v[@"draft"])&&IsData(v[@"base"])&&IsPending(v[@"pending"]))return v;
 NSURL *old=[file.URLByDeletingPathExtension URLByAppendingPathExtension:@"old"];
 [fm removeItemAtURL:old error:nil];[fm moveItemAtURL:file toURL:old error:nil];return nil;
}
- (void)open:(NSString *)name{
 [self use:[self contents:name] as:name];_dirty=_writeFailed=_unwritten[name]!=nil;[_unwritten removeObjectForKey:name];
}
- (void)use:(NSDictionary *)v as:(NSString *)name{
 TIOBoardLayout l;NSData *draft=v[@"draft"],*base=v[@"base"];
 _name=[name copy];_has=draft&&Reads(draft,&l);if(_has)_layout=l;else tio_board_default(&_layout);
 _base=base&&(!base.length||Reads(base,&l))?[base copy]:nil;
 if(!_has&&_base.length)Reads(_base,&_layout);   /* no draft that can be used: what the glasses hold is nearer than the built-in layout */
 _generation=_base?[v[@"gen"] unsignedIntValue]:0;_client=[v[@"client"] unsignedIntValue];_sends=[v[@"sends"] unsignedIntValue];_pending=[v[@"pending"] copy];
 _foreign=NO;_met=nil;_metGeneration=0;
}
/* Writes the contents of one file; nil can't be written. */
- (BOOL)write:(NSDictionary *)v as:(NSString *)name{
 NSFileManager *fm=NSFileManager.defaultManager;NSURL *file=[self file:name];
 NSData *d=v?[NSPropertyListSerialization dataWithPropertyList:v format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil]:nil;
 BOOL ok=d&&[fm createDirectoryAtURL:_folder withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
 /* Out of backups: a second phone made from one would speak under this phone's client number. */
 if(ok){[_folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];ok=[d writeToURL:file options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];}
 if(ok)[fm setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:file.path error:nil];
 if(ok&&[[_defaults objectForKey:TakenKey] isEqual:name])[self dropLocal];
 return ok;
}
/* nil when the draft does not encode, which would be a fault of this app: the file then stays as it is. */
- (NSDictionary *)contents{
 NSMutableDictionary *v=[@{@"v":@1,@"sends":@(_sends)} mutableCopy];
 if(_client)v[@"client"]=@(_client);
 if(_has&&!(v[@"draft"]=Record(&_layout,0,NULL,NULL)))return nil;
 if(_base){v[@"base"]=_base;v[@"gen"]=@(_generation);}
 if(_pending)v[@"pending"]=_pending;
 return v;
}
- (BOOL)write{_dirty=YES;_edit++;BOOL ok=[self write:[self contents] as:_name];_dirty=_writeFailed=!ok;return ok;}
/* What a failed write left of other pairs is tried again too, whatever becomes of the open one: nothing else writes it before that pair is back. */
- (BOOL)flush{
 BOOL ok=!_dirty||[self write];
 for(NSString *name in _unwritten.allKeys){NSDictionary *v=_unwritten[name];if(v&&[self write:v as:name])[_unwritten removeObjectForKey:name];}   /* one that is written can take the local one away */
 return ok;
}

- (void)usePair:(NSString *)peer{
 if(![peer isKindOfClass:NSString.class]||!peer.length)return;
 NSString *name=FileName(peer);[_defaults setObject:name forKey:LastKey];
 if([name isEqual:_name])return;
 if(![_name isEqual:Local])_opened++;
 NSDictionary *left;if(![self flush]&&(left=[self contents]))_unwritten[_name]=left;
 [self openPair:name];
}
/* A pair this phone has no draft for takes over the one arranged before any pair was connected. That one is its own from then on, also while it
 * can't be written: no other pair takes it, and after a new start of the app this pair finds it again. */
- (void)openPair:(NSString *)name{
 id taken=[_defaults objectForKey:TakenKey];
 if([self exists:name]||![self exists:Local]||(taken&&![taken isEqual:name])){[self open:name];return;}
 [_defaults setObject:name forKey:TakenKey];
 NSData *draft=[self contents:Local][@"draft"];
 [self use:draft?@{@"draft":draft}:nil as:name];_dirty=_writeFailed=NO;
 if(_has)[self write];else [self dropLocal];
}
- (void)dropLocal{
 [_unwritten removeObjectForKey:Local];[NSFileManager.defaultManager removeItemAtURL:[self file:Local] error:nil];
 if(![self exists:Local])[_defaults setObject:nil forKey:TakenKey];
}

/* ---- the draft ---- */
- (TIOBoardLayout)draft{return _layout;}
- (void)setDraft:(const TIOBoardLayout *)layout{
 if(_has&&!memcmp(layout,&_layout,sizeof _layout))return;
 _layout=*layout;_has=_dirty=YES;NSUInteger edit=++_edit;__weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{typeof(self) s=weak;if(s&&s->_edit==edit)[s flush];});
}
/* The glasses' layout as last known, as bytes to compare; the built-in one also when it was never read. */
- (NSData *)known{return _base.length?_base:BuiltIn();}
- (BOOL)differs{NSData *d=Record(&_layout,0,NULL,NULL);return !d||!Same(d,[self known]);}
- (BOOL)builtIn{return _base&&!_base.length;}
- (BOOL)foreign{return _foreign;}
- (BOOL)writeFailed{return _writeFailed;}
- (NSData *)base{return _base;}
- (uint32_t)generation{return _generation;}
- (NSDictionary *)pending{return _pending;}
- (uint32_t)client{if(!_client){_client=arc4random_uniform(UINT32_MAX)+1;[self write];}return _client;}

/* ---- the glasses' layout ---- */
- (void)base:(NSData *)layout generation:(uint32_t)generation{_base=[layout copy];_generation=generation;_foreign=NO;_met=nil;}
- (void)take:(NSData *)layout{Reads(layout.length?layout:BuiltIn(),&_layout);_has=YES;}
- (TIOBoardMet)met:(NSData *)layout generation:(uint32_t)generation{
 TIOBoardLayout read;_met=nil;
 if(!layout||(layout.length&&!Reads(layout,&read))){_foreign=YES;return TIOBoardMetKept;}
 _foreign=NO;
 NSData *mine=Record(&_layout,0,NULL,NULL),*theirs=layout.length?layout:BuiltIn(),*known=[self known];
 BOOL lost=!layout.length&&_has&&!(mine&&Same(mine,BuiltIn()))&&!Same(known,BuiltIn());   /* they fell back or were reset: this copy may be the last */
 if(!lost&&(!_has||(mine&&Same(mine,known)))){[self base:layout generation:generation];[self take:layout];[self write];return TIOBoardMetTaken;}
 if(lost||Same(theirs,known)||(mine&&Same(theirs,mine))){[self base:layout generation:generation];[self write];return TIOBoardMetKept;}
 _met=[layout copy];_metGeneration=generation;return TIOBoardMetAsk;
}
- (void)takeGlasses{NSData *g=_met;if(!g)return;[self base:g generation:_metGeneration];[self take:g];[self write];}
- (void)keepPhone{NSData *g=_met;if(!g)return;[self base:g generation:_metGeneration];[self write];}

/* ---- sending ---- */
- (NSData *)nextSend:(unsigned *)code offset:(size_t *)offset{return Record(&_layout,tb_cfg_gen_next(_sends),code,offset);}
- (BOOL)beginPending:(NSString *)kind bytes:(NSData *)bytes before:(uint32_t)generation{
 NSDictionary *pending=_pending;uint32_t sends=_sends;
 _pending=@{@"kind":kind,@"bytes":bytes?[bytes copy]:NSData.data,@"before":@(generation),@"at":NSDate.date};
 if([kind isEqual:@"send"]&&bytes.length>=TB_REC_MIN)_sends=tb_cfg_rd32((const uint8_t *)bytes.bytes+TB_REC_GENERATION);
 if([self write])return YES;
 _pending=pending;_sends=sends;return NO;
}
- (void)endPending{if(!_pending)return;_pending=nil;[self write];}
- (void)saved:(NSData *)bytes generation:(uint32_t)generation{_pending=nil;[self base:bytes generation:generation];[self write];}
- (void)resetTo:(uint32_t)generation{_pending=nil;[self base:NSData.data generation:generation];[self take:NSData.data];[self write];}
@end
