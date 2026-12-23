#import "MediaFeed.h"

static BOOL Var(const uint8_t *p,NSUInteger n,NSUInteger *at,uint32_t *v){*v=0;for(unsigned i=0;i<5;i++){if(*at>=n)return NO;uint8_t b=p[(*at)++];if(i==4&&(b&240))return NO;*v|=(uint32_t)(b&127)<<(i*7);if(!(b&128))return YES;}return NO;}
/* The envelope of turbo_music_v1 (MusicBridge.m): PB version 1, type 6, field 3 the JSON {"cmd":...,"payload":{"data":hex}}.
 * The exact bytes tmn_uplink writes are checked first; any other encoding of the same envelope goes through the PB walk. */
BOOL TIOMediaFeedMessage(NSDictionary *e,TMNRecord *record,BOOL *decoded){
 if(decoded)*decoded=NO;
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"payload"]isKindOfClass:NSData.class])return NO;
 NSData *d=m[@"payload"];if(d.length>512)return NO;
 uint8_t raw[32];BOOL hex=tmn_unuplink(d.bytes,d.length,raw);
 if(!hex){
  const uint8_t *p=d.bytes;NSUInteger at=0;uint32_t version=0,type=0;NSData *json=nil;unsigned seen=0;
  while(at<d.length){uint32_t k,n;if(!Var(p,d.length,&at,&k)||k>>3==0||k>>3>6||(seen&(1u<<(k>>3))))return NO;seen|=1u<<(k>>3);if((k&7)==0){if(!Var(p,d.length,&at,&n))return NO;if(k>>3==1)version=n;if(k>>3==2)type=n;}else if((k&7)==2){if(!Var(p,d.length,&at,&n)||n>d.length-at)return NO;if(k>>3==3)json=[d subdataWithRange:NSMakeRange(at,n)];at+=n;}else return NO;}
  if(version!=1||type!=6||!json)return NO;
  id j=[NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
  if(![j isKindOfClass:NSDictionary.class]||![j[@"cmd"]isEqual:@"turbo_media_v1"])return NO;
  // From here the message is ours: a bad payload is dropped, never passed on.
  NSString *h=[j[@"payload"]isKindOfClass:NSDictionary.class]?j[@"payload"][@"data"]:nil;
  if(![h isKindOfClass:NSString.class]||h.length!=64)return YES;
  for(unsigned i=0;i<32;i++){unsigned v=0;for(unsigned k=0;k<2;k++){unichar c=[h characterAtIndex:2*i+k];unsigned n=c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:16;if(n>15)return YES;v=v*16+n;}raw[i]=(uint8_t)v;}
 }
 TMNRecord r;if(!tmn_decode(raw,32,&r))return YES;
 if(record)*record=r;if(decoded)*decoded=YES;return YES;
}

/* Text after joining: the bytes before the first NUL; the longest valid UTF-8 prefix (the glasses send valid UTF-8). */
static NSString *Text(NSData *joined){
 const uint8_t *p=joined.bytes;NSUInteger n=0;while(n<joined.length&&p[n])n++;
 for(NSUInteger k=n;;k--){NSString *s=[[NSString alloc]initWithBytes:p length:k encoding:NSUTF8StringEncoding];if(s)return s;if(!k)return @"";}
}

@interface TIOMediaSet : NSObject
@property(nonatomic) BOOL hasTrack;
@property(nonatomic) TMNRecord track;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *,NSData *> *pages;   // kind << 8 | page -> pages count byte + 16 text bytes
@property(nonatomic) double since;
@property(nonatomic) unsigned queries;
@end
@implementation TIOMediaSet
@end

@implementation TIOMediaFeed {
 double(^_clock)(void);void(^_query)(void);
 NSMutableDictionary<NSNumber *,TIOMediaSet *> *_sets;
 NSDictionary *_track,*_state;uint32_t _current,_wanted;BOOL _hasCurrent,_scheduled;double _asked,_completedAt;
 NSUInteger _setsComplete,_setsDropped,_resendQueries;
}
- (instancetype)initWithClock:(double(^)(void))clock query:(void(^)(void))query{
 if((self=[super init])){_clock=[clock copy];_query=[query copy];_sets=[NSMutableDictionary new];}return self;
}
- (NSDictionary *)track{return _track;}
- (NSDictionary *)state{return _state;}
- (BOOL)stateDue{return _track&&(!_state||![_state[@"generation"] isEqual:_track[@"generation"]])&&_clock()-_completedAt<.4;}
- (NSUInteger)pendingSets{return _sets.count;}
- (uint32_t)wanted{return _wanted;}
- (NSUInteger)setsComplete{return _setsComplete;}
- (NSUInteger)setsDropped{return _setsDropped;}
- (NSUInteger)resendQueries{return _resendQueries;}
- (double)positionMsAt:(double)now{
 if(!_state)return -1;
 double ms=[_state[@"elapsed_ms"]doubleValue];
 if(![_state[@"stopped"]boolValue])ms+=MAX(0,now-[_state[@"at"]doubleValue])*1000*[_state[@"rate"]doubleValue];
 double duration=[_track[@"duration_ms"]doubleValue];
 return MAX(0,duration>0?MIN(duration,ms):ms);
}
- (BOOL)complete:(TIOMediaSet *)s{
 if(!s.hasTrack)return NO;
 TMNRecord t=s.track;
 for(unsigned i=0;i<3;i++)for(unsigned p=0;p<t.text_pages[i];p++){NSData *page=s.pages[@((TMN_TITLE+i)<<8|p)];if(!page||((const uint8_t *)page.bytes)[0]!=t.text_pages[i])return NO;}
 return YES;
}
- (NSString *)field:(unsigned)i of:(TIOMediaSet *)s{
 NSMutableData *joined=[NSMutableData new];
 for(unsigned p=0;p<s.track.text_pages[i];p++)[joined appendBytes:(const uint8_t *)s.pages[@((TMN_TITLE+i)<<8|p)].bytes+1 length:TMN_PAGE_BYTES];
 return Text(joined);
}
- (void)schedule{
 if(_scheduled||!_sets.count)return;_scheduled=YES;__weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.05*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) s=weak;if(!s)return;s->_scheduled=NO;[s tick];[s schedule];
 });
}
// The pending set of a song, made when there is none.
- (TIOMediaSet *)pending:(uint32_t)generation{
 NSNumber *key=@(generation);TIOMediaSet *s=_sets[key];if(s)return s;
 if(_sets.count>=3){NSNumber *oldest=nil;for(NSNumber *k in _sets)if(!oldest||_sets[k].since<_sets[oldest].since)oldest=k;[_sets removeObjectForKey:oldest];_setsDropped++;}
 s=[TIOMediaSet new];s.pages=[NSMutableDictionary new];s.since=_clock();_sets[key]=s;
 if(!_wanted||(int32_t)(generation-_wanted)>0)_wanted=generation;
 return s;
}
- (void)expect:(uint32_t)generation{
 if(!generation||(_hasCurrent&&(int32_t)(generation-_current)<=0))return;
 (void)[self pending:generation];[self schedule];
}
- (BOOL)takeRecord:(const TMNRecord *)r{
 if(!r)return NO;
 double now=_clock();
 if(r->kind==TMN_STATE){
  BOOL stopped=(r->flags&TMN_F_STOPPED)!=0;
  _state=@{@"play":@(r->play),@"playing":@(r->play==TMN_PLAY_PLAYING&&!stopped),@"rate":@(r->rate100/100.0),@"elapsed_ms":@(r->elapsed_ms),
           @"stopped":@(stopped),@"at":@(now),@"generation":@(r->generation)};
  // A state names the glasses' current track generation. With no complete or pending set for it (the phone missed the set,
  // e.g. after a reconnect: the glasses send a set once per generation), ask for a resend, at most every 2 s. A generation
  // behind ours means the glasses counted again from the start (a restart the phone did not see as a link drop).
  if(r->generation&&(!_hasCurrent||r->generation!=_current)&&!_sets[@(r->generation)]){
   if(_hasCurrent&&(int32_t)(r->generation-_current)<0)_hasCurrent=NO;
   _wanted=r->generation;
   if(_asked<=0||now-_asked>=2){_asked=now;_resendQueries++;if(_query)_query();}
  }
  if(_changed)_changed();
  return YES;
 }
 if(r->kind<TMN_TITLE||r->kind>TMN_TRACK)return NO;
 if(_hasCurrent&&(int32_t)(r->generation-_current)<=0)return NO;   // the track we have, or an older one
 TIOMediaSet *s=[self pending:r->generation];
 if(r->kind==TMN_TRACK){s.track=*r;s.hasTrack=YES;}
 else{uint8_t b[1+TMN_PAGE_BYTES];b[0]=r->pages;memcpy(b+1,r->text,TMN_PAGE_BYTES);s.pages[@(r->kind<<8|r->page)]=[NSData dataWithBytes:b length:sizeof b];}
 if(![self complete:s]){[self schedule];return NO;}
 TMNRecord t=s.track;
 _track=@{@"title":[self field:0 of:s],@"artist":[self field:1 of:s],@"album":[self field:2 of:s],@"duration_ms":@(t.duration_ms),
          @"generation":@(t.generation),@"truncated":@(t.truncated)};
 _current=t.generation;_hasCurrent=YES;_completedAt=now;[_sets removeAllObjects];if((int32_t)(_wanted-_current)<=0)_wanted=0;_setsComplete++;
 if(_changed)_changed();
 return YES;
}
- (BOOL)consume:(NSDictionary *)e peer:(NSString *)peer{
 TMNRecord r;BOOL decoded;if(!TIOMediaFeedMessage(e,&r,&decoded))return NO;
 if(decoded&&peer.length&&[e[@"message"][@"deviceId"]isEqual:peer])[self takeRecord:&r];
 return YES;
}
- (void)tick{
 double now=_clock();
 for(NSNumber *key in _sets.allKeys){
  TIOMediaSet *s=_sets[key];if(now-s.since<2)continue;
  if(s.queries>=3){[_sets removeObjectForKey:key];_setsDropped++;continue;}
  s.queries++;s.since=now;_resendQueries++;if(_query)_query();
  break;   // one query asks for the whole current set
 }
}
- (void)clear{
 BOOL had=_track||_state;
 [_sets removeAllObjects];_track=nil;_state=nil;_hasCurrent=NO;_current=_wanted=0;_asked=0;
 if(had&&_changed)_changed();
}
@end
