#import "MusicBridge.h"
#import "TIOLanguage.h"
#import "TIOGlassesFileTransport.h"
#import "ProtocolContext.h"
#import "music.h"
#import "MusicClock.h"
#import "DisplayDiagnostics.h"
#import <objc/message.h>
static uint32_t Read(const uint8_t *p){return p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static void Put(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static BOOL Var(const uint8_t *p,NSUInteger n,NSUInteger *at,uint32_t *v){*v=0;for(unsigned i=0;i<5;i++){if(*at>=n)return NO;uint8_t b=p[(*at)++];if(i==4&&(b&240))return NO;*v|=(uint32_t)(b&127)<<(i*7);if(!(b&128))return YES;}return NO;}
BOOL TMMusicReply(NSDictionary *e,NSDictionary **out){if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"payload"]isKindOfClass:NSData.class])return NO;NSData *d=m[@"payload"];if(d.length>512)return NO;
 const uint8_t *p=d.bytes;NSUInteger at=0;uint32_t version=0,type=0;NSData *json=nil;unsigned seen=0;
 while(at<d.length){uint32_t k,n;if(!Var(p,d.length,&at,&k)||k>>3==0||k>>3>6||(seen&(1u<<(k>>3))))return NO;seen|=1u<<(k>>3);if((k&7)==0){if(!Var(p,d.length,&at,&n))return NO;if(k>>3==1)version=n;if(k>>3==2)type=n;}else if((k&7)==2){if(!Var(p,d.length,&at,&n)||n>d.length-at)return NO;if(k>>3==3)json=[d subdataWithRange:NSMakeRange(at,n)];at+=n;}else return NO;}
 if(version!=1||type!=6||!json)return NO;id j=[NSJSONSerialization JSONObjectWithData:json options:0 error:nil];if(![j isKindOfClass:NSDictionary.class]||![j[@"cmd"]isEqual:@"turbo_music_v1"]||![j[@"payload"]isKindOfClass:NSDictionary.class])return NO;NSString *hex=j[@"payload"][@"data"];if(![hex isKindOfClass:NSString.class]||hex.length!=64)return NO;uint8_t raw[32];for(unsigned i=0;i<32;i++){unsigned v=0;for(unsigned k=0;k<2;k++){unichar c=[hex characterAtIndex:2*i+k];unsigned n=c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:16;if(n>15)return NO;v=v*16+n;}raw[i]=v;}
 if(memcmp(raw,"TMA1",4)||raw[4]!=1||raw[5]>TM_VIEW_CLOSED||raw[6]>TM_NO_SESSION||(raw[7]&~7)||Read(raw+28)!=tm_crc(raw,28))return NO;
 if(out)*out=@{@"event":@(raw[5]),@"result":@(raw[6]),@"active":@((raw[7]&1)!=0),@"awake":@((raw[7]&2)!=0),@"staticControls":@((raw[7]&4)!=0),@"sid":@(Read(raw+8)),@"generation":@(Read(raw+12)),@"sequence":@(Read(raw+16)),@"request":@(Read(raw+20)),@"position":@(Read(raw+24))};return YES;
}
TMGlassesMusic TMGlassesMusicFor(uint32_t caps,BOOL mediaLatched){return caps||mediaLatched?TMGlassesMusicPresent:TMGlassesMusicUnknown;}
NSString *TMMusicIdleNote(TMGlassesMusic support){return TIOText(support==TMGlassesMusicPresent?@"music.bridge.idle":@"music.bridge.idleUnknown");}
static NSData *Clip(NSString *s,NSUInteger max){if(![s isKindOfClass:NSString.class])s=@"";s=[[s componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet]componentsJoinedByString:@" "];NSMutableData *d=[NSMutableData new];[s enumerateSubstringsInRange:NSMakeRange(0,s.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *a,NSRange r,NSRange all,BOOL *stop){NSData *b=[a dataUsingEncoding:NSUTF8StringEncoding];if(d.length+b.length>max){*stop=YES;return;}[d appendData:b];}];return d;}
@implementation TMMusicBridge{
 TIOGlassesFileTransport *_transport;NSString *_peer,*_task,*_nativeTask,*_note;NSData *_packet,*_cover,*_lyrics;NSArray *_rows;NSMutableArray *_early;
 uint32_t _sid,_gen,_seq,_sendingGen;NSUInteger _coverAt,_lyricsAt,_chunk;unsigned _op;BOOL _ack,_fileDone,_submitted,_active,_needOpen,_needClose,_failed,_refused,_lostSession;
 NSTimeInterval _deadline,_lastClock,_next,_closedAt;NSUInteger _count;NSMutableOrderedSet *_commands;unsigned _busyTries;
 uint32_t _shownGen,_closeGen;BOOL _tripClose,_awake;void(^_then)(void);   // the last OPEN the glasses confirmed in this session (0: none); the generation the next CLOSE names when not _gen; -closeForTrip's CLOSE is due; the last answer said lit; -whenAwake:'s block
}
// An OPEN refused BUSY within this long after our own CLOSE completed: the glasses' music page is still closing (a few hundred
// ms, music_service.c). It is tried again after TMBusyRetryGap, at most TMBusyRetries times. Any other BUSY goes quiet as before.
static const NSTimeInterval TMBusyRetryWindow=2,TMBusyRetryGap=.5;static const unsigned TMBusyRetries=3;
- (instancetype)init{if((self=[super init])){TDPDiagConfigure([NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/display-phone-diagnostics.json"]]);TDPDiagRecord(@"state",@{@"code":@2302});_closedAt=-INFINITY;
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(linkChanged:) name:TIOProtocolLinkDidChangeNotification object:nil];}return self;}
- (NSTimeInterval)now{return _clock?_clock():NSProcessInfo.processInfo.systemUptime;}
- (BOOL)busy{return _packet!=nil;}
- (BOOL)active{return _active;}
- (BOOL)closing{return _active&&_needClose;}
// A failed bridge keeps its uncertain file but no longer sends, so it does not hold the link against navigation.
- (BOOL)fileInFlight{return _packet!=nil&&!_failed;}
- (BOOL)waiting{
 if(_failed||_packet||!_active)return NO;
 return _needClose||_needOpen||_then||TMClockDue(_lastClock,[self now])||_lyricsAt<_lyrics.length||_coverAt<_cover.length;
}
- (BOOL)recover{
 if(!_failed)return YES;
 if(!_peer.length||![_peer isEqual:TIOProtocolDevice()])return NO;
 if(_packet)[_transport cleanup:_task];
 _packet=nil;_task=_nativeTask=nil;_early=nil;_transport=nil;
 _coverAt=_lyricsAt=0;_active=_needOpen=_needClose=_lostSession=NO;_closedAt=-INFINITY;_next=0;
 if(![self setup]){_failed=YES;return NO;}
 _note=nil;return YES;
}
- (void)linkChanged:(NSNotification *)notification{
 TIOProtocolLink link=TIOProtocolLinkState();if(link==TIOProtocolLinkUp)[self recover];if(link!=TIOProtocolLinkDown)return;
 // The glasses close their page when the link is lost. An OPEN that has not gone out is dropped, or it would open the page at the reconnect; the
 // next one sends the lyrics and the cover again. One that is out stays: its answer can still come.
 _then=nil;if(!_needOpen||(_packet&&_op==TM_OPEN&&_sendingGen==_gen))return;
 _needOpen=NO;_lostSession=YES;if(!_needClose)_active=NO;
}
- (void)reopen{if(!_gen||_failed)return;_closeGen=0;_then=nil;_needOpen=_active=YES;_needClose=NO;_busyTries=0;[self pump];}
- (void)changed{_lastClock=0;[self pump];}
- (void)whenAwake:(void(^)(void))then{if(_failed||!_active||_needClose)return;_then=[then copy];[self pump];}
- (NSString *)note{return _note?:TMMusicIdleNote(_glassesMusic?_glassesMusic():TMGlassesMusicUnknown);}
- (BOOL)setup{NSString *peer=TIOProtocolDevice();if(!peer.length){_note=TIOText(@"眼镜未连接");return NO;}if(_transport&&[_peer isEqual:peer])return !_failed;if(self.busy)return NO;
 _peer=[peer copy];_failed=NO;_commands=[NSMutableOrderedSet new];uint64_t last=[[NSUserDefaults.standardUserDefaults objectForKey:@"TurboMusicSIDV1"]unsignedLongLongValue];uint64_t sid=MAX(last+1,(uint64_t)NSDate.date.timeIntervalSince1970);if(sid>UINT32_MAX)return NO;_sid=(uint32_t)sid;_seq=_shownGen=_closeGen=0;[NSUserDefaults.standardUserDefaults setObject:@(sid) forKey:@"TurboMusicSIDV1"];
 NSString *pinned=_peer;NSURL *root=[NSURL fileURLWithPath:[NSHomeDirectory()stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/MusicTMU1"]];
 _transport=[[TIOGlassesFileTransport alloc]initWithRoot:root device:_peer currentDevice:^{return TIOProtocolDevice();} call:^BOOL(NSString *method,NSDictionary *args,void(^done)(id)){
  if(![pinned isEqual:TIOProtocolDevice()])return NO;id plugin=TIOProtocolPlugin(TIOFeature_music);Class cls=NSClassFromString(@"FlutterMethodCall");SEL make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");if(!plugin||![cls respondsToSelector:make]||![plugin respondsToSelector:handle])return NO;
  @try{id c=((id(*)(id,SEL,id,id))objc_msgSend)(cls,make,method,args);((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,c,[done copy]);return YES;}@catch(NSException *e){return NO;}
 } fileName:@"turbo-music.tmu" validator:^BOOL(NSData *d){TMPacket p;return tm_decode(d.bytes,d.length,&p);}];return YES;
}
- (void)assetsCover:(NSData *)cover lyrics:(NSArray *)rows{if(cover.length==TM_COVER_BYTES&&!_cover)_cover=[cover copy];if(rows.count&&!_lyrics){NSMutableData *d=[NSMutableData new];for(NSDictionary *r in rows){NSData *s=Clip(r[@"text"],240);if(!s.length)continue;if(d.length+6+s.length>TM_LYRIC_BYTES)break;uint8_t h[6];Put(h,[r[@"ms"]unsignedIntValue]);h[4]=s.length&255;h[5]=s.length>>8;[d appendBytes:h length:6];[d appendData:s];}_lyrics=d;}}
- (void)openWithCover:(NSData *)cover lyrics:(NSArray *)lyrics{if(![self setup])return;if(++_gen==0){_failed=YES;_note=TIOText(@"会话计数耗尽，请重启");return;}_lostSession=NO;_closeGen=0;_then=nil;_cover=_lyrics=nil;_coverAt=_lyricsAt=0;_needOpen=_active=YES;_needClose=NO;_busyTries=0;[self assetsCover:cover lyrics:lyrics];_note=TIOText(@"请求打开眼镜音乐页");[self pump];}
- (NSData *)state{NSDictionary *s=self.snapshot?self.snapshot():@{};uint8_t b[TM_STATE_BYTES]={0};Put(b,MIN(86400000,[s[@"position"]unsignedIntValue]));Put(b+4,MIN(86400000,[s[@"duration"]unsignedIntValue]));b[8]=[s[@"playing"]boolValue];b[9]=MIN(2,[s[@"mode"]unsignedIntValue]);Put(b+12,[s[@"request"]unsignedIntValue]);NSData *title=Clip(s[@"title"],95),*artist=Clip(s[@"artist"],79);memcpy(b+16,title.bytes,title.length);memcpy(b+112,artist.bytes,artist.length);return [NSData dataWithBytes:b length:sizeof b];}
- (void)fail:(NSString *)reason{_failed=YES;_active=NO;_note=reason;TDPDiagRecord(@"state",@{@"code":@4,@"op":@(_op),@"sid":@(_sid),@"revision":@(_sendingGen),@"packet":@(_seq)});/* Do not delete uncertain in-flight native file. */
 if(_tripClose&&_needClose)[self recover];}   // the trip's CLOSE got no answer either: forget the page, or it would refuse the trip's start for good
- (void)finish{if(!_packet||!_ack||!_fileDone||!_submitted)return;[_transport cleanup:_task];NSTimeInterval now=[self now];
 if(_op==TM_OPEN&&!_refused)_shownGen=_sendingGen;
 BOOL second=_op==TM_CLOSE&&_closeGen;if(second){_closeGen=0;_sendingGen=_gen;}   // both pages it can be were named: whatever the answer, this is the end of the CLOSE
 if(_sendingGen==_gen&&_refused){
  _packet=nil;_task=_nativeTask=nil;_early=nil;_refused=NO;
  // NO_SESSION on a CLOSE that named a song whose OPEN the glasses never got (lost, or not sent yet): the page of the song before
  // it is still up, so a second CLOSE names that one.
  if(_op==TM_CLOSE&&_needClose&&!second&&_shownGen&&_shownGen!=_gen){_closeGen=_shownGen;_next=now+.12;return;}
  // BUSY on an OPEN shortly after our own CLOSE: the page is still closing on the glasses. Keep the OPEN and try it again,
  // unless a CLOSE was asked for meanwhile (close wins).
  if(_op==TM_OPEN&&!_needClose&&now-_closedAt<TMBusyRetryWindow&&_busyTries<TMBusyRetries){
   _busyTries++;_active=_needOpen=YES;_needClose=NO;_next=now+TMBusyRetryGap;
   TDPDiagRecord(@"packet_busy_retry",@{@"op":@(_op),@"sid":@(_sid),@"revision":@(_sendingGen),@"packet":@(_seq),@"chunks":@(_busyTries)});return;
  }
  // NO_SESSION on a packet that was in flight when -reopen asked for the page again: the OPEN is what it needs, so send it.
  if(_op!=TM_OPEN&&_needOpen){
   _active=YES;_needClose=NO;_next=now+.12;
   TDPDiagRecord(@"packet_refused",@{@"op":@(_op),@"sid":@(_sid),@"revision":@(_sendingGen),@"packet":@(_seq)});return;
  }
  // The glasses said no for a reason that is not an error (navigation or another page holds them, or the music page is
  // closed). Go quiet instead of failing: the glasses' own Resume request (TM_RESUME) reopens through -reopen.
  _active=_needOpen=_needClose=NO;_next=now+.12;
  TDPDiagRecord(@"packet_refused",@{@"op":@(_op),@"sid":@(_sid),@"revision":@(_sendingGen),@"packet":@(_seq)});
  _note=_op==TM_OPEN?TIOText(@"music.bridge.busy"):TIOText(@"music.bridge.noSession");return;
 }
 // A packet of an older generation lands here also when refused: only an accepted one resets the count or dates a CLOSE.
 if(!_refused){_busyTries=0;if(_op==TM_CLOSE)_closedAt=now;}_refused=NO;
 // A completed CLOSE ends the session unless an OPEN was asked for while it was in flight (-reopen keeps the generation).
 if(_sendingGen==_gen){if(_op==TM_OPEN)_needOpen=NO;if(_op==TM_COVER)_coverAt+=_chunk;if(_op==TM_LYRICS)_lyricsAt+=_chunk;if(_op==TM_CLOSE){_needClose=NO;if(!_needOpen)_active=NO;}}
 TDPDiagRecord(@"packet_complete",@{@"op":@(_op),@"sid":@(_sid),@"revision":@(_sendingGen),@"packet":@(_seq)});_packet=nil;_task=_nativeTask=nil;_early=nil;_count++;_next=now+.12;_note=[NSString stringWithFormat:TIOText(@"眼镜已确认 %lu 包 · %@"),(unsigned long)_count,_active?TIOText(@"正在同步"):TIOText(@"已关闭画面")];
 if(_op==TM_QUERY&&_sendingGen==_gen&&_then){void(^then)(void)=_then;_then=nil;if(_awake)then();}
}
- (void)send:(unsigned)op data:(NSData *)data offset:(NSUInteger)offset final:(BOOL)final{if(_seq==UINT32_MAX){[self fail:TIOText(@"序号耗尽")];return;}uint32_t gen=op==TM_CLOSE&&_closeGen?_closeGen:_gen;uint8_t b[TM_PACKET_MAX];size_t n=tm_encode(b,sizeof b,op,final,_sid,gen,++_seq,(uint32_t)offset,data.bytes,data.length);if(!n){[self fail:TIOText(@"音乐包编码失败")];return;}
 _packet=[NSData dataWithBytes:b length:n];_task=NSUUID.UUID.UUIDString;_nativeTask=nil;_early=[NSMutableArray new];_ack=_fileDone=_submitted=_refused=NO;_sendingGen=gen;_op=op;_chunk=data.length;_deadline=[self now]+(_tripClose&&op==TM_CLOSE?4:15);NSString *task=_task;__weak typeof(self) weak=self;
 TDPDiagRecord(@"send",@{@"op":@(op),@"sid":@(_sid),@"revision":@(gen),@"packet":@(_seq),@"bytes":@(n)});
 [_transport send:_packet task:task submitted:^(BOOL ok,NSString *native){TMMusicBridge *s=weak;if(!s||![task isEqual:s->_task])return;if(!ok){[s fail:TIOText(@"提交失败，未继续发送。请重连后重试。")];return;}s->_submitted=YES;s->_nativeTask=native;NSArray *early=s->_early;s->_early=nil;for(NSDictionary *e in early)[s consume:e];[s finish];}];
}
- (void)close{_needClose=YES;_then=nil;_needOpen=_tripClose=NO;[self pump];}   // a pending OPEN (or BUSY retry) is dropped: close wins
- (void)closeForTrip{
 if(!_failed){if(!_tripClose||!self.closing)[self close];return;}   // asked again (Reconnect glasses) while this CLOSE is out: it keeps its 4 s
 // What became of the packet is not known, so a page may still be up and would refuse the route. The session goes on with a CLOSE, and the
 // next OPEN starts a new generation. The trip waits 6 s at most (NavigationService.m), so this CLOSE gets 4 s for its answer.
 if(_packet)[_transport cleanup:_task];
 _packet=nil;_task=_nativeTask=nil;_early=nil;_note=nil;_next=0;_closeGen=0;_then=nil;
 _failed=_refused=_needOpen=NO;_active=_needClose=_lostSession=_tripClose=YES;[self pump];
}
- (void)pump{NSTimeInterval now=[self now];NSString *peer=TIOProtocolDevice();if(!peer.length)return;if(_peer&&![_peer isEqual:peer]){[self fail:TIOText(@"眼镜连接已变化，音乐仍可在手机播放")];return;}if(_failed)return;if(_packet){if(now>=_deadline)[self fail:TIOText(@"眼镜未回执：确认 TMU1 固件和蓝牙。传输已停止。")];return;}if(!_active||now<_next||TIOProtocolLinkState()==TIOProtocolLinkDown)return;
 if(self.peerFileInFlight&&self.peerFileInFlight())return;   // navigation owns the file link; music waits
 if(_needClose){[self send:TM_CLOSE data:nil offset:0 final:NO];return;}
 if(_needOpen){if(_lostSession){if(++_gen==0){[self fail:TIOText(@"会话计数耗尽，请重启")];return;}_coverAt=_lyricsAt=0;_lostSession=NO;}
  _lastClock=now;[self send:TM_OPEN data:[self state] offset:0 final:NO];return;}
 if(_then){[self send:TM_QUERY data:nil offset:0 final:NO];return;}
 if(TMClockDue(_lastClock,now)){_lastClock=now;[self send:TM_CLOCK data:[self state] offset:0 final:NO];return;}
 if(_lyricsAt<_lyrics.length){NSUInteger n=MIN(TM_PACKET_MAX-32,_lyrics.length-_lyricsAt);[self send:TM_LYRICS data:[_lyrics subdataWithRange:NSMakeRange(_lyricsAt,n)] offset:_lyricsAt final:_lyricsAt+n==_lyrics.length];return;}
 if(_coverAt<_cover.length){NSUInteger n=MIN(TM_PACKET_MAX-32,_cover.length-_coverAt);[self send:TM_COVER data:[_cover subdataWithRange:NSMakeRange(_coverAt,n)] offset:_coverAt final:_coverAt+n==_cover.length];}
}
/* The back key on a page with other numbers than the newest: the song before, or a page from before the app started again. The owner hears of it
 * once (the glasses send up to three copies), and a page that is on its way does not stay. Once the glasses have confirmed the newest page, the
 * close is older than that page and changes nothing. _active belongs to that test: a page that was confirmed and has closed since is not up. */
- (void)olderPageClosed:(NSDictionary *)q{
 NSNumber *request=q[@"request"];if([_commands containsObject:request])return;
 [_commands addObject:request];if(_commands.count>128)[_commands removeObjectAtIndex:0];
 if(_active&&_shownGen==_gen)return;
 if(_packet&&_op==TM_OPEN)[self close];   // out already, this song's or one before it: a CLOSE follows, and -finish finds the page that it has to name
 else if(_needOpen){_needOpen=_active=NO;_then=nil;_lostSession=YES;_note=TIOText(@"music.bridge.noSession");}   // as after a lost link: the next OPEN sends the lyrics and the cover again
 if(self.command)self.command(q);
}
- (BOOL)consume:(NSDictionary *)e{NSString *type=e[@"eventType"];if([@[@"fileShareSuccess",@"fileShareFailed"]containsObject:type]){if(![e[@"device"]isKindOfClass:NSDictionary.class]||![e[@"device"][@"id"]isEqual:_peer]||![e[@"role"]isEqual:@"sender"])return NO;if(!_nativeTask&&_packet){if(_early.count<8)[_early addObject:e];return NO;}if(![e[@"taskId"]isEqual:_nativeTask])return NO;if([type isEqual:@"fileShareFailed"]){[self fail:TIOText(@"音乐传输失败")];return YES;}if(![e[@"fileName"]isEqual:@"turbo-music.tmu"])return NO;_fileDone=YES;[self finish];return YES;}
 NSDictionary *q;if(!TMMusicReply(e,&q))return NO;BOOL peerMatch=[e[@"message"][@"deviceId"]isEqual:TIOProtocolDevice()];TDPDiagRecord(@"reply_match",@{@"deviceMatch":@(peerMatch),@"eventCode":q[@"event"],@"result":q[@"result"],@"ready":q[@"active"],@"foreground":q[@"awake"],@"sid":q[@"sid"],@"revision":q[@"generation"],@"packet":q[@"sequence"],@"request":q[@"request"]});if(!peerMatch)return YES;
 // A repeated lens request id is dropped, except a RESUME while no session is up and nothing is in flight: the lens retries
 // it with the same id, and a first copy that opened nothing (the player dropped it) must not be final.
 unsigned event=[q[@"event"]unsignedIntValue];if(event){
  BOOL oldSession=[_peer isEqual:e[@"message"][@"deviceId"]]&&[q[@"sid"] unsignedIntValue]!=_sid;
  if(event>=TM_PLAY&&event<=TM_PREV&&(oldSession||(![q[@"active"] boolValue]&&[q[@"awake"] boolValue]))){
   NSMutableDictionary *resume=[q mutableCopy];resume[@"event"]=@(TM_RESUME);q=resume;event=TM_RESUME;
  }
  if(event==TM_RESUME&&_failed&&![self recover])return YES;
  if(![self setup])return YES;
  if(event!=TM_RESUME&&([q[@"sid"]unsignedIntValue]!=_sid||[q[@"generation"]unsignedIntValue]!=_gen)){
   if(event==TM_VIEW_CLOSED&&[q[@"result"]unsignedIntValue]==TM_OK)[self olderPageClosed:q];return YES;}
  NSNumber *key=q[@"request"];if(![_commands containsObject:key]||(event==TM_RESUME&&!_active&&!_packet)){[_commands addObject:key];if(_commands.count>128)[_commands removeObjectAtIndex:0];if(event==TM_VIEW_CLOSED){
   // No CLOCK follows a close, so its NO_SESSION answer no longer sets these. A page that closed by itself (TM_BUSY, TMG27) may have lost its
   // lyrics and cover with the glasses' menu: the next OPEN sends them again, as after NO_SESSION. The back key leaves them there.
   _active=NO;_needOpen=NO;_then=nil;_note=TIOText(@"music.bridge.noSession");if([q[@"result"]unsignedIntValue]==TM_BUSY)_lostSession=YES;}if(self.command)self.command(q);}return YES;}
 if(!_packet||[q[@"sid"]unsignedIntValue]!=_sid||[q[@"generation"]unsignedIntValue]!=_sendingGen||[q[@"sequence"]unsignedIntValue]!=_seq)return YES;
 unsigned result=[q[@"result"]unsignedIntValue];
 if(result!=TM_OK){
  // BUSY and NO_SESSION are states, not faults; only an OPEN has no NO_SESSION. BUSY on anything but an OPEN: the glasses have no menu, so no music
  // page and nothing of the song either (music_service.c tm_message_dispatch; folded or in another app after a restart). BAD, STALE and anything else stay fatal.
  BOOL soft=result==TM_BUSY||(result==TM_NO_SESSION&&_op!=TM_OPEN)||(result==TM_STALE&&_op==TM_CLOSE&&_sendingGen!=_gen);   // STALE there: the glasses did get the newer song
  if(!soft){[self fail:[NSString stringWithFormat:TIOText(@"眼镜拒绝音乐包（%@）"),q[@"result"]]];return YES;}
  if((result==TM_NO_SESSION||_op!=TM_OPEN)&&_sendingGen==_gen)_lostSession=YES;
  _refused=YES;
 }
 _awake=[q[@"active"]boolValue]&&[q[@"awake"]boolValue];_ack=YES;[self finish];return YES;
}
@end
