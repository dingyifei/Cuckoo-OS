// TMG24 music from any app on a TMG23 (caps without TD_CAP_PHONE_MEDIA): the app's runtime (MediaRuntime.m, unchanged) says
// unsupported, the source stays unavailable and no TMS: request goes to the glasses, also with the switch stored on and on
// reconnects, where the caps are learned again from a new status (one ask, answered). With bit 15 the same runtime asks, and
// every request it sends is a QUERY. The Music screen has no "Music from any app" switch in any build and the phone never
// sends a SET (C38, owner decision 4). MusicUI.m does not build on the host, so its rules are checked in its source text
// (argv[1]); the no-SET rule scans every addon source outside tests (argv[2], the addon folder). Virtual time
// (MediaRuntimeHarness.h): no waits.
#import "MediaRuntimeHarness.h"
#import "TIOLanguage.h"

static void SectionRule(const char *path){
 NSString *src=[NSString stringWithContentsOfFile:@(path) encoding:NSUTF8StringEncoding error:nil];CHECK(src.length);
 // No switch in any build: no section kind, row, action or footer, none of the switch's own strings, and no build guard
 // that hides the diagnosis from one kind of build.
 NSUInteger absent=0;
 for(NSString *gone in @[@"TMMusicSectionAnyApp",@"any-app-toggle",@"anyAppChanged",@"anyAppFooter",@"TIOMediaSwitchSet",@"@\"music.anyApp\"",
                         @"music.anyApp.footer",@"music.anyApp.failed",@"music.anyApp.queryFailed",@"#if !TIO_WIRE_LOG"])absent+=![src containsString:gone];
 // The feed rows stay, in wire-log builds only.
 BOOL feedRows=[src containsString:@"#if TIO_WIRE_LOG\n    [list addObject:@(TMMusicSectionFeedLog)];\n#endif"];
 printf("no switch in any build: %lu/10 names absent; feed rows wire-log only %d\n",(unsigned long)absent,feedRows);CHECK(absent==10&&feedRows);
 for(NSString *key in @[@"music.anyApp",@"music.anyApp.footer",@"music.anyApp.failed",@"music.anyApp.queryFailed"])CHECK([TIOText(key) isEqual:key]);   // the rows are gone from the strings
 // C38 (owner decision 5): no Spotify section, sign-in or account state on the page, and its strings are gone.
 BOOL noSpotify=![src containsString:@"TMSpotifyAuth"]&&![src containsString:@"TMMusicSectionSpotify"]&&![src containsString:@"TMSpotifySignIn"]&&![src containsString:@"TMMusicSignInPanel"];
 for(NSString *key in @[@"music.spotify",@"music.connect",@"music.clientID",@"hub.row.spotifySignIn",@"music.glasses.idleArtist"])noSpotify&=[TIOText(key) isEqual:key];
 printf("no Spotify on the Music page: %d\n",noSpotify);CHECK(noSpotify);
 // A glasses song is the song row and the status, plus the controls row only while the glasses take remote commands (TMG25:
 // MusicPlayer.m glassesControls, the remote link's probe answered); without a song, the status alone (C38: the glasses' feed is
 // the only song source, so no other song has a row). The play/pause button asks for Play or Pause by what the row shows, never
 // a toggle; each button is enabled by the player (no command out, the iPhone's list), and support changes rebuild the sections.
 BOOL statusOnly=[src containsString:@"case TMMusicSectionNowPlaying: return self.glassesSong ? (self.glassesControls ? 3 : 2) : 1;"]&&
  [src containsString:@"if (!self.glassesSong || (r == 1 && !self.glassesControls)) return 2;"]&&[src containsString:@"r = [self nowPlayingKindOfRow:r];"]&&
  [src containsString:@"- (BOOL)glassesSong { return TMPlayer.shared.glassesSource; }"]&&
  [src containsString:@"- (BOOL)glassesControls { return TMPlayer.shared.glassesControls; }"]&&
  [src containsString:@"0 : [self tableView:self.tableView numberOfRowsInSection:now];"];
 // The row is MusicControlsRow.m's, built once and updated in place: MusicUI.m builds no button of its own, presses go to the
 // player (pressControl:, which = tag - 1; music-glasses-controls and music-controls-row pin the mapping), the 0.5 s refresh
 // updates the row instead of reloading it, and a song or status row is reloaded only when what it shows changed.
 NSRange refreshRange=[src rangeOfString:@"- (void)refreshNowPlayingRows {"],nextMethod=[src rangeOfString:@"\n}\n" options:0 range:NSMakeRange(refreshRange.location,src.length-refreshRange.location)];
 NSString *refreshBody=refreshRange.location==NSNotFound?@"":[src substringWithRange:NSMakeRange(refreshRange.location,nextMethod.location-refreshRange.location)];
 BOOL buttons=![src containsString:@"UIButton buttonWithType"]&&![src containsString:@"controlTapped"]&&
  [src containsString:@"self.controlsRow.pressed = ^(NSInteger which) { [TMPlayer.shared pressControl:which]; };"]&&
  [src containsString:@"enabled:^BOOL(NSInteger which) { return [player controlEnabled:which]; }];"]&&[src containsString:@"[self.controlsRow showPlaying:player.shownPlaying"]&&
  [refreshBody containsString:@"[self updateControlsRow];"]&&[refreshBody containsString:@"if (kind == 1) continue;"]&&
  [refreshBody containsString:@"if (![content isEqual:self.rowContent[@(kind)]])"]&&
  [src containsString:@"if (stack.superview == cell.contentView) return cell;"]&&
  [src containsString:@"self.glassesControls != self.previousGlassesControls"]&&
  [src containsString:@"UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, announce);"];
 printf("TMG25 controls row: built once and updated in place, presses to the player, buttons enabled by the player, support rebuilds, announcements %d\n",buttons);CHECK(buttons);
 // X4 (C38): the diagnosis is on the status line in every build. The Now playing section is always listed (the status row alone
 // without a glasses song), and glasses that cannot feed the page say why: not connected, a firmware without the media bit, or
 // no status read yet (TIOMediaUnsupportedReason, checked against the runtime below).
 BOOL everyBuild=[src containsString:@"\n    NSString *diagnosis = TIOMediaSupported() ? [self liveDiagnosis:TIOMediaSwitchStatus()] : self.glassesSong ? nil : [self unsupportedDiagnosis];\n    return diagnosis ?"]&&
  [src containsString:@"cell.textLabel.text = [self statusText];"]&&
  [src containsString:@"    [list addObject:@(TMMusicSectionNowPlaying)];   /* always:"]&&![src containsString:@"needsFeedStatus"]&&
  [src containsString:@"if ([reason isEqual:@\"notConnected\"]) return TIOText(@\"kit.unavailable.notConnected\");"]&&
  [src containsString:@"if ([reason isEqual:@\"firmware\"]) return TIOText(@\"music.anyApp.refused\");"]&&
  [src containsString:@"if ([reason isEqual:@\"checking\"]) return TIOText(@\"music.anyApp.checking\");"];
 for(NSString *key in @[@"kit.unavailable.notConnected",@"music.anyApp.refused",@"music.anyApp.checking"])everyBuild&=![TIOText(key) isEqual:key];
 NSRange refresh=[src rangeOfString:@"- (void)refreshNowPlayingRows {"],partial=[src rangeOfString:@"[self updateControlsRow];" options:0 range:NSMakeRange(refresh.location,src.length-refresh.location)];
 NSString *beforePartial=[src substringWithRange:NSMakeRange(refresh.location,partial.location-refresh.location)];
 BOOL rebuild=[beforePartial containsString:@"TIOMediaSupported() != self.previousMediaSupported) {\n        [self syncStructureAndReload];\n        return;"]&&
  [beforePartial containsString:@"self.glassesControls != self.previousGlassesControls"];
 printf("X3 a glasses song's controls only with op 3 %d; X4 diagnosis in every build, the status row always, why when unsupported %d; X5 structure reload before partial %d\n",statusOnly,everyBuild,rebuild);
 CHECK(statusOnly);CHECK(everyBuild);CHECK(rebuild);
 // OFF (C38): glasses that answer off say so, after REFUSED and before the lines that need the switch on. Translated.
 CHECK([src containsString:@"\n    else if ([status[@\"known\"] boolValue] && ![status[@\"on\"] boolValue]) return TIOText(@\"music.anyApp.off\");"]);
 NSRange refusedAt=[src rangeOfString:@"TIOText(@\"music.anyApp.refused\")"],offAt=[src rangeOfString:@"TIOText(@\"music.anyApp.off\")"],restartAt=[src rangeOfString:@"TIOText(@\"music.anyApp.restart\")"];
 CHECK(refusedAt.location!=NSNotFound&&offAt.location!=NSNotFound&&restartAt.location!=NSNotFound&&refusedAt.location<offAt.location&&offAt.location<restartAt.location);
 NSString *off=TIOText(@"music.anyApp.off");CHECK(![off isEqual:@"music.anyApp.off"]&&[off containsString:@"任意应用的音乐"]);
 // RESTART no longer speaks of a switch the user turned on.
 NSString *restart=TIOText(@"music.anyApp.restart");CHECK(![restart isEqual:@"music.anyApp.restart"]&&[restart containsString:@"重启"]&&![restart containsString:@"开启"]);
 // A change of support rebuilds the sections while the screen is open.
 CHECK([src containsString:@"TIOMediaSupported() != self.previousMediaSupported"]);
 // The footer: switched on and live WAITING (the boot guard has not decided "on": not yet, or it tripped on this start) says
 // why nothing plays. The line is translated and names the guard's 30 s.
 CHECK([src containsString:@"\n    else if ([status[@\"known\"] boolValue] && [status[@\"on\"] boolValue] && [status[@\"live\"] isEqual:@(TMR_LIVE_WAITING)]) return TIOText(@\"music.anyApp.waiting\")"]);
 // The page reports itself shown and hidden, so the waiting re-ask runs only while it is on screen.
 CHECK([src containsString:@"TIOMediaRefresh();\n    TIOMediaPageVisible(YES);"]);
 CHECK([src containsString:@"TMPlayer.shared.panelVisible = NO;\n    TIOMediaPageVisible(NO);"]);
 NSString *waiting=TIOText(@"music.anyApp.waiting");CHECK(![waiting isEqual:@"music.anyApp.waiting"]&&[waiting containsString:@"30"]);
 // It names the glasses' Dashboard as the phone does (仪表盘), and does not say the guard tripped: the reply cannot tell.
 CHECK([waiting containsString:@"仪表盘"]&&![waiting containsString:@"看板"]);
 // Both lines are matched whole, from the line start: a guard put in front of either condition (`NO && ...`) fails the
 // match (REVIEW-DEVICE2 m5). MusicUI.m does not build on the host, so the footer cannot be called here.
 // TMG24 (101): switched on and live INSTALLED (no link adopted yet, a step waiting for the iPhone, or a Service Changed stop)
 // says so: not running on this link yet (en), 在这次连接上尚未运行 (zh).
 CHECK([src containsString:@"\n    else if ([status[@\"known\"] boolValue] && [status[@\"on\"] boolValue] && [status[@\"live\"] isEqual:@(TMR_LIVE_INSTALLED)]) return TIOText(@\"music.anyApp.notRunning\")"]);
 NSString *notRunning=TIOText(@"music.anyApp.notRunning");CHECK(![notRunning isEqual:@"music.anyApp.notRunning"]&&[notRunning containsString:@"在这次连接上尚未运行"]);   // the test build reads Simplified Chinese
}

// No addon source outside tests sends a SET: TMQ_SET appears only in the shared codec (media_codec.{c,h}, byte-identical with
// the firmware's, whose decoder still takes a SET from older phones), and TIOMediaSwitchSet is gone. The rule also rests on
// the encoder, not only on names (C38 review SW-1): tmq_encode is called at exactly three places, the switch link's query
// (MediaSwitch.m), the wire-log counter read (MediaRuntime.m) and the TMG25 remote link (MediaRemote.m), and every TMQCommand
// built outside the codec, by an initialiser, a compound literal or an op assignment, names its op as TMQ_QUERY or
// TMQ_COUNTERS, or as TMQ_REMOTE in MediaRemote.m only (op 3 is encoded nowhere else): a SET written as the number 1 fails here. A record built by hand, past tmq_encode, would escape both rules, so outside media_codec.c the record's magic
// may not appear in code at all: not as "TMQ1" (a memcpy, strcpy or initialiser source), not as 'T','M','Q','1' and not as its
// bytes 0x54,0x4D,0x51,0x31 or one 32-bit word. Comments are dropped first, so "TMQ1 op 2" in a comment is fine. No source
// needs the magic to read a record today (the codec decodes); one that must would be named here, with the reason. Scan:
// every .m, .mm, .c, .h, .inc and .swift file under the addon folder, minus build/ and tests/ and *Tests.m / *Test.m. Prints
// the counts.
static NSString *Code(NSString *text){   // the text without its comments; string and character literals kept whole
 static NSRegularExpression *parts;static dispatch_once_t once;
 dispatch_once(&once,^{parts=[NSRegularExpression regularExpressionWithPattern:@"(\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*')|//[^\\n]*|/\\*[\\s\\S]*?\\*/" options:0 error:nil];});
 NSMutableString *out=[NSMutableString new];__block NSUInteger at=0;
 [parts enumerateMatchesInString:text options:0 range:NSMakeRange(0,text.length) usingBlock:^(NSTextCheckingResult *m,NSMatchingFlags f,BOOL *stop){
  [out appendString:[text substringWithRange:NSMakeRange(at,m.range.location-at)]];
  [out appendString:[m rangeAtIndex:1].location!=NSNotFound?[text substringWithRange:m.range]:@" "];at=NSMaxRange(m.range);}];
 [out appendString:[text substringFromIndex:at]];return out;
}
static BOOL HasMagic(NSString *code){
 static NSRegularExpression *magic;static dispatch_once_t once;
 dispatch_once(&once,^{magic=[NSRegularExpression regularExpressionWithPattern:@"\"TMQ1|'T'\\s*,\\s*'M'\\s*,\\s*'Q'\\s*,\\s*'1'|0x54\\s*,\\s*0x4d\\s*,\\s*0x51\\s*,\\s*0x31|0x31514d54|0x544d5131"
                                                                     options:NSRegularExpressionCaseInsensitive error:nil];});
 return [magic firstMatchInString:code options:0 range:NSMakeRange(0,code.length)]!=nil;
}
static NSString *OpOf(NSString *inside){   // the op of a TMQCommand initialiser {request, op, on} or {.op=...}, trimmed
 NSTextCheckingResult *d=[[NSRegularExpression regularExpressionWithPattern:@"\\.\\s*op\\s*=\\s*([^,}]+)" options:0 error:nil] firstMatchInString:inside options:0 range:NSMakeRange(0,inside.length)];
 if(d)return [[inside substringWithRange:[d rangeAtIndex:1]] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 NSArray *items=[inside componentsSeparatedByString:@","];
 return items.count>=2?[items[1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]:@"";
}
static NSString *Scanned;   // the file being scanned: TMQ_REMOTE is allowed in MediaRemote.m only
static BOOL QueryOrCounters(NSString *op){return [op isEqual:@"TMQ_QUERY"]||[op isEqual:@"TMQ_COUNTERS"]||([op isEqual:@"TMQ_REMOTE"]&&[Scanned isEqual:@"MediaRemote.m"]);}
// The calls of TIOMediaRemoteSend in code, counted as an identifier whatever the spacing ("TIOMediaRemoteSend (c, o)" and a
// line break before the parenthesis count too; a longer name does not).
static NSUInteger RemoteAsks(NSString *code){
 static NSRegularExpression *re;static dispatch_once_t once;dispatch_once(&once,^{re=[NSRegularExpression regularExpressionWithPattern:@"\\bTIOMediaRemoteSend\\b" options:0 error:nil];});
 return [re numberOfMatchesInString:code options:0 range:NSMakeRange(0,code.length)];
}
// Every change of the op field of TMQCommand `name` in text that is not a plain assignment of QUERY or COUNTERS (REMOTE in
// MediaRemote.m): a compound assignment (+=, -=, |=, <<= and the rest), ++ or -- on either side, or any other value. nil when none.
static NSString *OpChange(NSString *text,NSString *name){
 NSString *n=[NSRegularExpression escapedPatternForString:name];NSRange all=NSMakeRange(0,text.length);
 NSString *field=[NSString stringWithFormat:@"\\b%@\\s*(?:\\.|->)\\s*op\\b",n];
 for(NSString *pattern in @[[field stringByAppendingString:@"\\s*(?:[-+*/%|&^]|<<|>>)=(?!=)"],[field stringByAppendingString:@"\\s*(?:\\+\\+|--)"],
                             [@"(?:\\+\\+|--)\\s*" stringByAppendingString:field]]){
  NSTextCheckingResult *m=[[NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil] firstMatchInString:text options:0 range:all];
  if(m)return [text substringWithRange:m.range];
 }
 NSString *assign=[field stringByAppendingString:@"\\s*=(?!=)\\s*([^;,)}]+)"];
 for(NSTextCheckingResult *a in [[NSRegularExpression regularExpressionWithPattern:assign options:0 error:nil] matchesInString:text options:0 range:all]){
  NSString *op=[[text substringWithRange:[a rangeAtIndex:1]] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if(!QueryOrCounters(op))return op;
 }
 return nil;
}
static void NoSetRule(const char *dir){
 // The hardened patterns' own cases (C38 review lens-keys-row-5): each evasion is found, the plain forms pass.
 Scanned=@"MediaSwitch.m";
 for(NSString *bad in @[@"q.op-=2;",@"q.op += 1;",@"q.op|=TMQ_SET;",@"q->op <<= 1;",@"q.op++;",@"q.op --;",@"++q.op;",@"-- q->op;",@"q.op=TMQ_SET;",@"q.op = 2;"])CHECK(OpChange(bad,@"q")!=nil);
 for(NSString *good in @[@"q.op=TMQ_QUERY;",@"q.op = TMQ_COUNTERS;",@"if(q.op==TMQ_SET)return;",@"x=q.op;",@"q.option=3;",@"qq.op=2;"])CHECK(OpChange(good,@"q")==nil);
 CHECK(RemoteAsks(@"TIOMediaRemoteSend (c, o)")==1&&RemoteAsks(@"TIOMediaRemoteSend\n(c,o)")==1&&RemoteAsks(@"x=TIOMediaRemoteSend;")==1&&RemoteAsks(@"TIOMediaRemoteSendX(c)")==0&&RemoteAsks(@"MyTIOMediaRemoteSend(c)")==0);
 Scanned=nil;
 // The magic check's own cases: a comment naming the record is fine; each written form is found.
 CHECK(!HasMagic(Code(@"/* \"TMQ1\" op 2 */ x=1; // memcpy(out, \"TMQ1\", 4)\nTMQ1 op 2"))&&!HasMagic(Code(@"s=\"//\"; t='\"'; /* \"TMQ1\" */")));
 for(NSString *bad in @[@"memcpy(out, \"TMQ1\", 4);",@"static const char m[4] = {'T','M','Q','1'};",@"uint8_t m[]={0x54,0x4D,0x51,0x31};",@"put32(out,0x31514D54);",
                        @"s=\"//\"; memcpy(o,\"TMQ1\",4);",@"[d appendData:[@\"TMQ1\" dataUsingEncoding:NSASCIIStringEncoding]];"])CHECK(HasMagic(Code(bad)));
 NSString *root=@(dir);NSDirectoryEnumerator *e=[NSFileManager.defaultManager enumeratorAtPath:root];NSUInteger files=0,codec=0,commands=0;
 NSMutableDictionary<NSString *,NSNumber *> *encodes=[NSMutableDictionary new],*relays=[NSMutableDictionary new];
 NSRegularExpression *declared=[NSRegularExpression regularExpressionWithPattern:@"TMQCommand\\s*\\*?\\s*(\\w+)\\s*(=\\s*\\{([^}]*)\\})?" options:0 error:nil],
                     *literal=[NSRegularExpression regularExpressionWithPattern:@"\\(\\s*TMQCommand\\s*\\)\\s*\\{([^}]*)\\}" options:0 error:nil];
 for(NSString *rel in e){
  NSArray *parts=rel.pathComponents;if([parts.firstObject isEqual:@"build"]||[parts.firstObject isEqual:@"tests"]){if(parts.count==1)[e skipDescendants];continue;}
  if(![@[@"m",@"mm",@"c",@"h",@"inc",@"swift"] containsObject:rel.pathExtension]||[rel hasSuffix:@"Tests.m"]||[rel hasSuffix:@"Test.m"])continue;
  NSString *text=[NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:rel] encoding:NSUTF8StringEncoding error:nil];if(!text)continue;
  files++;Scanned=rel;
  if(![rel isEqual:@"media_codec.c"]&&HasMagic(Code(text))){fprintf(stderr,"the TMQ1 magic in the code of %s\n",rel.UTF8String);CHECK(0);}
  if([rel isEqual:@"media_codec.c"]||[rel isEqual:@"media_codec.h"]){codec+=[text containsString:@"TMQ_SET"];continue;}
  if([text containsString:@"TMQ_SET"]||[text containsString:@"TIOMediaSwitchSet"]){fprintf(stderr,"SET reference in %s\n",rel.UTF8String);CHECK(0);}
  // TMG25 op 3 (C38): the remote link is asked only from the player's three places, a lens key (origin lens), the skip that replaces a
  // knob turn the app has no command for (origin lens) and a phone button (origin phone), and Toggle is named in no
  // code outside the codec (the lens and the row ask for Play or Pause explicitly).
  NSString *code=Code(text);NSUInteger asks=RemoteAsks(code);if(asks)relays[rel]=@(asks);
  if([code containsString:@"TMQ_RC_TOGGLE"]){fprintf(stderr,"Toggle named in the code of %s\n",rel.UTF8String);CHECK(0);}
  if([rel isEqual:@"MusicPlayer.m"])CHECK([code containsString:@"TIOMediaRemoteSend(command,TMQ_FROM_LENS)"]&&[code containsString:@"TIOMediaRemoteSend(skip,TMQ_FROM_LENS)"]&&[code containsString:@"TIOMediaRemoteSend(command,TMQ_FROM_PHONE)"]);
  if([code containsString:@"[Remote() send:"]&&![rel isEqual:@"MediaRuntime.m"]){fprintf(stderr,"the remote link driven from %s\n",rel.UTF8String);CHECK(0);}
  NSUInteger calls=[text componentsSeparatedByString:@"tmq_encode("].count-1;if(calls)encodes[rel]=@(calls);
  NSRange all=NSMakeRange(0,text.length);
  for(NSTextCheckingResult *m in [declared matchesInString:text options:0 range:all]){
   NSString *name=[text substringWithRange:[m rangeAtIndex:1]];
   if([m rangeAtIndex:3].location!=NSNotFound){commands++;NSString *op=OpOf([text substringWithRange:[m rangeAtIndex:3]]);if(!QueryOrCounters(op)){fprintf(stderr,"TMQCommand %s in %s built with op %s\n",name.UTF8String,rel.UTF8String,op.UTF8String);CHECK(0);}}
   NSString *change=OpChange(code,name);
   if(change){fprintf(stderr,"TMQCommand %s in %s given op %s\n",name.UTF8String,rel.UTF8String,change.UTF8String);CHECK(0);}
  }
  for(NSTextCheckingResult *m in [literal matchesInString:text options:0 range:all]){
   commands++;NSString *op=OpOf([text substringWithRange:[m rangeAtIndex:1]]);if(!QueryOrCounters(op)){fprintf(stderr,"(TMQCommand) in %s built with op %s\n",rel.UTF8String,op.UTF8String);CHECK(0);}
  }
 }
 printf("no SET outside the shared codec: %lu sources scanned, codec copies naming TMQ_SET %lu; tmq_encode called in %s; TMQCommand built %lu times, each a QUERY or COUNTERS, or a REMOTE in MediaRemote.m; the TMQ1 magic in no code but media_codec.c\n",
  (unsigned long)files,(unsigned long)codec,[[[encodes.allKeys sortedArrayUsingSelector:@selector(compare:)] valueForKey:@"description"] componentsJoinedByString:@","].UTF8String,(unsigned long)commands);
 CHECK(files>100&&codec==2);
 CHECK([encodes isEqual:(@{@"MediaSwitch.m":@1,@"MediaRuntime.m":@1,@"MediaRemote.m":@1})]&&commands==4);
 printf("op 3 asked for in %s (declaration, definition, the lens key, its skip and the phone button); Toggle in no code outside the codec\n",
  [[[relays.allKeys sortedArrayUsingSelector:@selector(compare:)] valueForKey:@"description"] componentsJoinedByString:@","].UTF8String);
 CHECK([relays isEqual:(@{@"MediaRemote.h":@1,@"MediaRuntime.m":@1,@"MusicPlayer.m":@3})]);
}
// Every TMS: request in Sent is a QUERY (op 0, on 0).
static void OnlyQueriesSent(void){
 NSUInteger n=0;for(NSData *d in Sent){uint8_t raw[32];TMQCommand q;if(!tms_uncarrier(d.bytes,d.length,raw,false))continue;CHECK(tmq_decode(raw,32,&q)&&q.op==TMQ_QUERY&&q.on==0);n++;}
 printf("TMS: requests sent %lu, all QUERY\n",(unsigned long)n);CHECK(n>0);
}

// The glasses answer the last TMS: request: switch on, live as given.
static void Answer(uint8_t live){
 NSData *w=Sent.lastObject;uint8_t raw[32];TMQCommand q;CHECK(w&&tms_uncarrier(w.bytes,w.length,raw,false)&&tmq_decode(raw,32,&q));
 TMRReply r={q.request,q.op,1,TMR_OK,live};uint8_t out[32],wire[74];tmr_encode(out,&r);tms_carrier(wire,out,true);
 CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}));Drain();
}

int main(int argc,char **argv){
 @autoreleasepool{
  // C38 keeps no copy of the switch: before the glasses' first reply it reads on, with C37's key missing or NO, and
  // TIOMediaStart removes that key from this app's own defaults once.
  NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;NSString *key=@"TurboMediaAnyAppV1",*domain=NSProcessInfo.processInfo.processName;
  [defaults removeObjectForKey:key];BOOL missing=TIOMediaSwitchOn();
  [defaults setBool:NO forKey:key];BOOL storedOffIgnored=TIOMediaSwitchOn();
  printf("before a reply: key missing reads on %d, C37's stored NO reads on %d\n",missing,storedOffIgnored);CHECK(missing&&storedOffIgnored);
  CHECK([[defaults persistentDomainForName:domain][key] isEqual:@NO]);
  CHECK(argc==3);SectionRule(argv[1]);NoSetRule(argv[2]);
  HarnessStart();
  const uint32_t tmg23=TD_CAPS_TMG20;   // TMG21 to TMG23 added no caps bit
  CHECK(!(tmg23&TD_CAP_PHONE_MEDIA)&&(TD_CAPS_TMG24&TD_CAP_PHONE_MEDIA));
  Device=@"peer-a";Status(tmg23);RefreshCaps=tmg23;
  TIOMediaStart();
  BOOL removed=[defaults persistentDomainForName:domain][key]==nil;printf("C37's stored key removed at start: %d\n",removed);CHECK(removed);

  // TMG23, caps known: unsupported, no source, nothing asked: on start, on the Music screen opening, reading its values.
  CHECK(!TIOMediaSupported());CHECK(TIOMediaSwitchOn());CHECK(!TIOMediaSourceAvailable());
  TIOMediaRefresh();Advance(300);CHECK(Asks.count==0);
  CHECK(TIOMediaNowPlaying()==nil);(void)TIOMediaSwitchStatus();
  // The Music page's status line says why (MusicUI.m unsupportedDiagnosis): a firmware without the media bit.
  CHECK([TIOMediaUnsupportedReason() isEqual:@"firmware"]);
  // That status read before any ask of ours (another screen asked): aged out, it still says the firmware line, not "checking".
  Stale=YES;CHECK(!TIOMediaSupported()&&[TIOMediaUnsupportedReason() isEqual:@"firmware"]);Stale=NO;
  // Reconnects to the same and another peer: 5 s after the new peer the runtime asks for a status (the old one no longer
  // counts); the TMG23 answer ends the asking, keeps it unsupported and sends nothing.
  Reconnect(@"peer-a");CHECK([TIOMediaUnsupportedReason() isEqual:@"checking"]);   // a new link: nothing known of it yet
  Advance(4.9);CHECK(Asks.count==0);Advance(0.1);CHECK(Asks.count==1&&[TIOMediaUnsupportedReason() isEqual:@"firmware"]);Advance(300);CHECK(Asks.count==1);
  Reconnect(@"peer-b");Advance(300);CHECK(Asks.count==2);
  TIOMediaRefresh();Advance(300);CHECK(Asks.count==2);   // a status of this link is known: not asked again
  CHECK(Sent.count==0&&Business15==0&&Requests()==0);
  CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // TMG23 with no answer at first after a reconnect: asked again on the backoff, nothing sent while unknown, nor once the
  // answer arrives (it ends the asking).
  //     The page's why-line: "checking" until the first ask is sent and for its 18 s answer limit; with no answer by then the
  //     firmware line (stock firmware never answers), which later asks going out do not turn back into "checking".
  RefreshCaps=0;Reconnect(@"peer-c");CHECK([TIOMediaUnsupportedReason() isEqual:@"checking"]);
  Advance(5);CHECK(Asks.count==3);
  NSString *checking=TIOMediaUnsupportedReason();TIOProtocolLink was=Link;Link=TIOProtocolLinkDown;NSString *down=TIOMediaUnsupportedReason();Link=was;
  Advance(5);CHECK(Asks.count==4&&[TIOMediaUnsupportedReason() isEqual:@"checking"]);   // the next ask goes out before the first one's limit
  Advance(12.9);NSString *late=TIOMediaUnsupportedReason();Advance(0.1);NSString *unanswered=TIOMediaUnsupportedReason();
  printf("why the page cannot show music: TMG23 firmware, no status yet %s, link down %s, 17.9 s after the ask %s, 18 s after %s\n",
         checking.UTF8String,down.UTF8String,late.UTF8String,unanswered.UTF8String);
  CHECK([checking isEqual:@"checking"]&&[down isEqual:@"notConnected"]&&[late isEqual:@"checking"]&&[unanswered isEqual:@"firmware"]);
  for(int i=0;i<5;i++){Advance(120);CHECK([TIOMediaUnsupportedReason() isEqual:@"firmware"]);}   // glasses that never answer: never back to "checking"
  TIOMediaRefresh();   // the page opening while asking adds no ask
  RefreshCaps=tmg23;unsigned long asks=Asks.count;Advance(130);CHECK(Asks.count==asks+1);Advance(600);CHECK(Asks.count==asks+1);
  // A status that said no keeps its line after it ages out (age alone never brings back "checking") until a new answer.
  CHECK([TIOMediaUnsupportedReason() isEqual:@"firmware"]);Stale=YES;CHECK(!TIOMediaSupported()&&[TIOMediaUnsupportedReason() isEqual:@"firmware"]);
  Advance(600);CHECK([TIOMediaUnsupportedReason() isEqual:@"firmware"]);Stale=NO;
  CHECK(Sent.count==0&&Business15==0&&Requests()==0);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // TMG24 (bit 15): supported, and the same entry point sends a TMS: query on business 15, and (C38, TMG25 controls) the remote
  // link's one probe for this link (TMQ1 op 3, command 0xff): TMG24 drops it without a word.
  Status(TD_CAPS_TMG24);CHECK(TIOMediaSupported()&&TIOMediaUnsupportedReason()==nil);
  TIOMediaRefresh();
  CHECK(Sent.count==1&&RemoteSent.count==1&&Business15==2&&Carries(Sent[0],"TMS:")&&RemoteAt(0).command==TMQ_RC_PROBE&&RemoteAt(0).origin==0);
  uint8_t raw[32];CHECK(tms_uncarrier(Sent[0].bytes,Sent[0].length,raw,false));

  // The Music page's waiting line stays current: while the page is shown and the last answer is on + WAITING, the switch is
  // asked again every 5 s; never while the page is hidden, and not once the answer is something else (here RUNNING).
  Answer(TMR_LIVE_WAITING);CHECK(TIOMediaSwitchOn()&&[TIOMediaSwitchStatus()[@"live"] isEqual:@(TMR_LIVE_WAITING)]);
  NSUInteger r0=Requests();Advance(60);CHECK(Requests()==r0);                     // hidden: nothing
  TIOMediaPageVisible(YES);Advance(4.9);CHECK(Requests()==r0);Advance(0.1);CHECK(Requests()==r0+1);
  Answer(TMR_LIVE_WAITING);Advance(5);CHECK(Requests()==r0+2);
  Answer(TMR_LIVE_WAITING);TIOMediaPageVisible(NO);Advance(60);CHECK(Requests()==r0+2);   // hidden again: nothing
  TIOMediaPageVisible(YES);Advance(5);CHECK(Requests()==r0+3);
  Answer(TMR_LIVE_RUNNING);Advance(60);CHECK(Requests()==r0+3);                   // started: no more asks
  TIOMediaPageVisible(NO);
  TIOMediaRefresh();Answer(TMR_LIVE_REFUSED);NSDictionary *refused=TIOMediaSwitchStatus();
  NSString *ui=[NSString stringWithContentsOfFile:@(argv[1]) encoding:NSUTF8StringEncoding error:nil];
  BOOL refusedOnly=[refused[@"known"] boolValue]&&[refused[@"live"] isEqual:@(TMR_LIVE_REFUSED)]&&![refused[@"notUpdating"] boolValue]&&
   [ui containsString:@"if ([status[@\"known\"] boolValue] && [status[@\"live\"] isEqual:@(TMR_LIVE_REFUSED)]) return TIOText(@\"music.anyApp.refused\");"];
  printf("X2 refused without reconnecting: %d\n",refusedOnly);CHECK(refusedOnly);
  OnlyQueriesSent();
  printf("media-caps-gate: PASS (%u checks)\n",Checks);
 }
 return 0;
}
